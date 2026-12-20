import * as fs from "fs";
import * as path from "path";
import {
  Environment,
  JWSRenewalInfoDecodedPayload,
  JWSTransactionDecodedPayload,
  SignedDataVerifier,
  VerificationException,
  VerificationStatus,
} from "@apple/app-store-server-library";
import { APPLE_APP_ID, APPLE_BUNDLE_ID } from "../utils/config";
import { StoreRefusal } from "./refusal";

/** The fields of a StoreKit 2 signed transaction that the server uses. */
export interface AppleTransaction {
  productId: string;
  transactionId: string;
  originalTransactionId: string;
  /** Subscriptions: end of the paid period, ms. */
  expiresDate?: number;
  /** Set when Apple refunded or revoked the transaction, ms. */
  revocationDate?: number;
  /** The account ID the app attached (purchaseAccountId). */
  appAccountToken?: string;
  /** "Production" or "Sandbox" (TestFlight and App Review use Sandbox). */
  environment: string;
}

/** The fields of a subscription's renewal info that the server uses. */
export interface AppleRenewalInfo {
  /** The plan it renews to (another plan after a downgrade). */
  autoRenewProductId?: string;
  /** True while Apple retries a renewal that failed, with or without a grace period. */
  isInBillingRetryPeriod?: boolean;
  /** End of the billing grace period, ms: the player keeps the plan until then. */
  gracePeriodExpiresDate?: number;
}

/** An App Store Server Notification (version 2), once Apple's library has checked it. */
export interface AppleNotice {
  /** "DID_RENEW", "EXPIRED", "REFUND", "TEST", ... */
  notificationType: string;
  /** "BILLING_RECOVERY", "VOLUNTARY", "UPGRADE", ... */
  subtype?: string;
  notificationUUID?: string;
  /** When Apple signed the notice, ms: puts notices that arrive out of order back in order. */
  signedDate?: number;
  /** "Production" or "Sandbox". */
  environment: string;
  /** The purchase the notice is about, checked like the app's (missing in TEST and a few others). */
  transaction?: AppleTransaction;
  /** Subscriptions: what happens at the next renewal. */
  renewal?: AppleRenewalInfo;
}

/**
 * Apple's root certificates: public, from https://www.apple.com/certificateauthority/
 * (see certs/README.md). A signed transaction passes only if its certificate chain
 * ends in one of them.
 */
const CERTS_DIR = path.join(__dirname, "..", "..", "certs");

export interface Verifiers {
  /** Missing until APPLE_APP_ID is set: Apple requires it for Production. */
  production?: SignedDataVerifier;
  sandbox: SignedDataVerifier;
}

let verifiers: Verifiers | undefined;

/** Built on first use, because the params can only be read once the function runs. */
function getVerifiers(): Verifiers {
  if (verifiers) return verifiers;
  const roots = fs.readdirSync(CERTS_DIR)
    .filter((name) => name.endsWith(".cer"))
    .map((name) => fs.readFileSync(path.join(CERTS_DIR, name)));
  if (roots.length === 0) throw new Error(`No Apple root certificates in ${CERTS_DIR}.`);
  const bundleId = APPLE_BUNDLE_ID.value();
  const appAppleId = Number(APPLE_APP_ID.value()) || undefined;
  // true: also ask Apple whether a certificate in the chain was revoked (OCSP).
  verifiers = {
    production: appAppleId === undefined ?
      undefined :
      new SignedDataVerifier(roots, true, Environment.PRODUCTION, bundleId, appAppleId),
    sandbox: new SignedDataVerifier(roots, true, Environment.SANDBOX, bundleId),
  };
  return verifiers;
}

/**
 * Decodes the signed transaction (JWS) that StoreKit 2 gave the app, once Apple's
 * library has checked it: the certificate chain up to Apple's root, the signature,
 * the bundle ID and the environment. Production is tried first. TestFlight and App
 * Review buy in Sandbox, so a transaction for the other environment is checked again
 * there. The library checks the environment last, so that second check only happens
 * for a transaction whose signature is already good.
 *
 * Throws StoreRefusal("invalid_signature") for a transaction that fails the checks.
 * Anything that could be our own setup, or Apple being unreachable, throws a plain
 * Error instead, so the app keeps the purchase open and tries again: a refused
 * purchase is finished in the app, and a buyer must never lose one to a wrong
 * setting.
 */
export async function decodeAppleTransaction(jws: string): Promise<AppleTransaction> {
  return decodeWith(getVerifiers(), jws);
}

/** decodeAppleTransaction with the verifiers given; scripts/verify-apple.js passes its own. */
export async function decodeWith({ production, sandbox }: Verifiers, jws: string): Promise<AppleTransaction> {
  let t: JWSTransactionDecodedPayload;
  try {
    if (production === undefined) {
      t = await sandbox.verifyAndDecodeTransaction(jws);
    } else {
      try {
        t = await production.verifyAndDecodeTransaction(jws);
      } catch (err) {
        if (statusOf(err) !== VerificationStatus.INVALID_ENVIRONMENT) throw err;
        t = await sandbox.verifyAndDecodeTransaction(jws);
      }
    }
  } catch (err) {
    throw failure(err, production !== undefined);
  }
  return toAppleTransaction(t);
}

/** The fields the server uses, from a transaction Apple's library has checked. */
function toAppleTransaction(t: JWSTransactionDecodedPayload): AppleTransaction {
  if (!t.productId || !t.transactionId || !t.originalTransactionId) {
    throw new StoreRefusal("invalid_transaction");
  }
  return {
    productId: t.productId,
    transactionId: t.transactionId,
    originalTransactionId: t.originalTransactionId,
    expiresDate: t.expiresDate,
    revocationDate: t.revocationDate,
    appAccountToken: t.appAccountToken,
    environment: String(t.environment),
  };
}

/**
 * Decodes an App Store Server Notification (version 2): the signedPayload Apple
 * posts to appStoreNotifications. Apple's library checks it as it checks a
 * transaction (the certificate chain up to Apple's root, the signature, the
 * bundle ID, the environment, and in Production the App Apple ID), then the
 * transaction and renewal info inside it the same way.
 *
 * The environment the payload names picks the verifier. Reading it before the
 * check is safe: a payload changed after Apple signed it fails the check. Trying
 * Production first, as decodeWith does, doesn't work for notices: a Sandbox
 * notice has no App Apple ID, so Production refuses it as another app's.
 *
 * Fails like decodeAppleTransaction: StoreRefusal for a payload the checks
 * refuse; a plain Error for our own setup or Apple being unreachable, so the
 * notice is answered with an error and Apple sends it again.
 */
export async function decodeAppleNotice(signedPayload: string): Promise<AppleNotice> {
  return decodeNoticeWith(getVerifiers(), signedPayload);
}

/** decodeAppleNotice with the verifiers given; scripts/verify-apple-notifications.js passes its own. */
export async function decodeNoticeWith(
  { production, sandbox }: Verifiers,
  signedPayload: string,
): Promise<AppleNotice> {
  const named = namedEnvironment(signedPayload);
  // Sandbox (TestFlight, App Review), and anything else, such as Xcode's local
  // tests, which the Sandbox verifier then refuses.
  const verifier = named === Environment.PRODUCTION ? production : sandbox;
  if (verifier === undefined) {
    console.error("A Production notice arrived, but APPLE_APP_ID is not set.");
    throw new Error("Production notices can't be checked yet.");
  }
  try {
    const n = await verifier.verifyAndDecodeNotification(signedPayload);
    const signedTransaction = n.data?.signedTransactionInfo;
    const signedRenewal = n.data?.signedRenewalInfo;
    return {
      notificationType: String(n.notificationType ?? ""),
      subtype: n.subtype === undefined ? undefined : String(n.subtype),
      notificationUUID: n.notificationUUID,
      signedDate: n.signedDate,
      environment: String(n.data?.environment ?? named ?? ""),
      transaction: signedTransaction ?
        toAppleTransaction(await verifier.verifyAndDecodeTransaction(signedTransaction)) :
        undefined,
      renewal: signedRenewal ?
        toAppleRenewalInfo(await verifier.verifyAndDecodeRenewalInfo(signedRenewal)) :
        undefined,
    };
  } catch (err) {
    throw noticeFailure(err);
  }
}

/** The environment a notice names, read before the check (see decodeNoticeWith). */
function namedEnvironment(signedPayload: string): string | undefined {
  let payload: Record<string, { environment?: unknown } | undefined> | null;
  try {
    payload = JSON.parse(Buffer.from(signedPayload.split(".")[1] ?? "", "base64url").toString("utf8"));
  } catch {
    throw new StoreRefusal("invalid_signature");
  }
  const named = payload?.data?.environment ?? payload?.summary?.environment ?? payload?.appData?.environment;
  return typeof named === "string" ? named : undefined;
}

function toAppleRenewalInfo(r: JWSRenewalInfoDecodedPayload): AppleRenewalInfo {
  return {
    autoRenewProductId: r.autoRenewProductId,
    isInBillingRetryPeriod: r.isInBillingRetryPeriod,
    gracePeriodExpiresDate: r.gracePeriodExpiresDate,
  };
}

/** What a failed notice check means: refused, or an error answer so that Apple tries again. */
function noticeFailure(err: unknown): Error {
  if (err instanceof StoreRefusal) return err;
  if (statusOf(err) === VerificationStatus.INVALID_APP_IDENTIFIER) {
    // Signed by Apple, but for another app: APPLE_BUNDLE_ID or (Production) APPLE_APP_ID is wrong.
    console.error("Apple notice for another app than APPLE_BUNDLE_ID / APPLE_APP_ID; check the settings.");
    return new Error("The Apple notice is for another app.");
  }
  return failure(err, true);
}

function statusOf(err: unknown): VerificationStatus | undefined {
  return err instanceof VerificationException ? err.status : undefined;
}

/** What a failed check means for the purchase: refused, or try again later. */
function failure(err: unknown, productionChecked: boolean): Error {
  const status = statusOf(err);
  switch (status) {
  case undefined:
    return err instanceof Error ? err : new Error(String(err));
  case VerificationStatus.RETRYABLE_VERIFICATION_FAILURE:
    return new Error("Apple's certificate status check could not be reached.");
  case VerificationStatus.INVALID_APP_IDENTIFIER:
    // Signed by Apple, but for another bundle ID: most likely APPLE_BUNDLE_ID is wrong.
    console.error("Apple transaction for another bundle ID than APPLE_BUNDLE_ID; check the setting.");
    return new Error("The Apple transaction is for another app.");
  case VerificationStatus.INVALID_ENVIRONMENT:
    if (!productionChecked) {
      // Signed by Apple for Production, which can't be checked until APPLE_APP_ID is set.
      console.error("A Production purchase arrived, but APPLE_APP_ID is not set.");
      return new Error("Production purchases can't be checked yet.");
    }
    break;
  }
  console.warn(`Apple transaction refused: ${VerificationStatus[status]}`);
  return new StoreRefusal("invalid_signature");
}
