import * as admin from "firebase-admin";
import { onRequest } from "firebase-functions/v2/https";
import { productFor } from "./products";
import { AppleNotice, AppleRenewalInfo, AppleTransaction, decodeAppleNotice } from "./appleVerifier";
import { StoreRefusal } from "./refusal";
import { PurchaseState, appleLedgerId } from "./stores";
import { recomputeEntitlement } from "./ledger";
import { ticketsAfterRefund } from "./playNotifications";

/**
 * Apple's App Store Server Notifications, version 2 (release_scope 25).
 *
 * Apple posts { signedPayload } to this function's URL, set in App Store
 * Connect: the app → App Information → App Store Server Notifications,
 * Production and Sandbox Server URL, Version 2. Public, because Apple calls it
 * without a sign-in; Apple's signature is the check (decodeAppleNotice).
 *
 * - Subscription notices (renewal, plan change, billing retry and grace period,
 *   expiry, refund and its reversal, ...): a notice carries the plan's latest
 *   signed transaction (for a refund, the refunded one) and its renewal info, so
 *   the row is rewritten from them and the tier recomputed, as playNotifications
 *   does with Play's answer. Skipped: a notice Apple signed before the last one
 *   applied to the row (notices can arrive out of order), and one about an
 *   earlier period than the row's (a refunded earlier month doesn't end the
 *   current one).
 * - REFUND of a ticket pack or the scenario pack: as Google's voided purchase
 *   (tickets back down to 0, decision D2; the pack locked again). The row keeps
 *   how many tickets that took, so REFUND_REVERSED gives back exactly that
 *   (Apple asks apps to restore what a reversed refund took away).
 * - TEST, and everything else (ONE_TIME_CHARGE, CONSUMPTION_REQUEST, ...): logged.
 * - A purchase with no ledger row is left alone: StoreKit hands it to the app,
 *   which claims it with validatePurchase.
 *
 * Answers 200 when the notice is applied or ignored, 400 for a payload that
 * Apple's checks refuse, and 500 when our setup, Firestore or Apple's
 * certificate check fails: Apple then sends it again (Production only; Sandbox
 * tries once).
 */
const PURCHASES = "purchases";
const USERS = "users";

/** The parts of the request and answer used here (the function gets Express's). */
export interface NoticeRequest {
  method: string;
  body?: unknown;
}

export interface NoticeResponse {
  status(code: number): { send(body: string): unknown };
}

export interface NoticeDeps {
  /** decodeAppleNotice; the checks hand in notices already decoded. */
  decode: (signedPayload: string) => Promise<AppleNotice>;
  now?: () => number;
}

export type AppleAction =
  | { kind: "test" }
  | { kind: "ignore"; reason: string }
  | { kind: "subscription" }
  | { kind: "refund" }
  | { kind: "refund_reversed" };

/** What a checked notice asks for. Pure, so it can be checked offline. */
export function appleAction(n: AppleNotice): AppleAction {
  if (n.notificationType === "TEST") return { kind: "test" };
  if (!n.transaction) return { kind: "ignore", reason: "no_transaction" };
  const product = productFor(n.transaction.productId);
  if (!product) return { kind: "ignore", reason: "unknown_product" };
  // Every notice about a plan carries its current state: re-read it.
  if (product.kind === "subscription") return { kind: "subscription" };
  if (n.notificationType === "REFUND") return { kind: "refund" };
  if (n.notificationType === "REFUND_REVERSED") return { kind: "refund_reversed" };
  // ONE_TIME_CHARGE (the app claims those purchases), CONSUMPTION_REQUEST, REFUND_DECLINED, ...
  return { kind: "ignore", reason: "not_handled" };
}

/**
 * A plan's state from its latest transaction and renewal info. In the billing
 * grace period the player keeps the plan until the grace period ends; in billing
 * retry without one, the plan stops (Apple: DID_FAIL_TO_RENEW).
 */
export function appleSubscriptionState(
  t: AppleTransaction,
  renewal: AppleRenewalInfo | undefined,
  now: number,
): { state: PurchaseState; expiresAt?: number } {
  if (t.revocationDate !== undefined) return { state: "refunded", expiresAt: t.expiresDate };
  if (t.expiresDate !== undefined && t.expiresDate > now) return { state: "active", expiresAt: t.expiresDate };
  if (renewal?.isInBillingRetryPeriod) {
    const graceEnd = renewal.gracePeriodExpiresDate;
    if (graceEnd !== undefined && graceEnd > now) return { state: "grace", expiresAt: graceEnd };
    return { state: "on_hold", expiresAt: t.expiresDate };
  }
  return { state: "expired", expiresAt: t.expiresDate };
}

/** True when Apple signed this notice before the last one applied to the row. */
export function isOlderNotice(rowSignedDate: unknown, noticeSignedDate: number | undefined): boolean {
  return typeof rowSignedDate === "number" && noticeSignedDate !== undefined && noticeSignedDate < rowSignedDate;
}

/** "DID_RENEW/BILLING_RECOVERY": the notice's type and subtype, for the row and the log. */
export function noticeName(n: AppleNotice): string {
  return n.subtype ? `${n.notificationType}/${n.subtype}` : n.notificationType;
}

export async function handleAppStoreNotification(
  req: NoticeRequest,
  res: NoticeResponse,
  deps: NoticeDeps,
): Promise<void> {
  if (req.method !== "POST") {
    res.status(405).send("POST only");
    return;
  }
  const signedPayload = (req.body as { signedPayload?: unknown } | undefined)?.signedPayload;
  if (typeof signedPayload !== "string" || signedPayload.length === 0) {
    console.warn("appStoreNotifications: no signedPayload");
    res.status(400).send("no signedPayload");
    return;
  }

  let notice: AppleNotice;
  try {
    notice = await deps.decode(signedPayload);
  } catch (err) {
    if (err instanceof StoreRefusal) {
      console.warn(`appStoreNotifications: refused (${err.reason})`);
      res.status(400).send("refused");
      return;
    }
    console.error("appStoreNotifications: the notice could not be checked:", err);
    res.status(500).send("try again");
    return;
  }

  const name = `${noticeName(notice)} (${notice.environment})`;
  const action = appleAction(notice);
  const now = (deps.now ?? Date.now)();
  try {
    switch (action.kind) {
    case "test":
      console.log(`appStoreNotifications: test notice received (${notice.environment})`);
      break;
    case "ignore":
      console.log(`appStoreNotifications: ${name}: ignored (${action.reason})`);
      break;
    case "subscription":
      await onSubscriptionNotice(notice, name, now);
      break;
    case "refund":
      await onRefund(notice, name, now);
      break;
    case "refund_reversed":
      await onRefundReversed(notice, name, now);
      break;
    }
  } catch (err) {
    console.error(`appStoreNotifications: ${name}: not applied`, err);
    res.status(500).send("try again");
    return;
  }
  res.status(200).send("ok");
}

export const appStoreNotifications = onRequest(
  { invoker: "public", region: "us-central1" },
  (req, res) => handleAppStoreNotification(req, res, { decode: decodeAppleNotice }),
);

async function onSubscriptionNotice(n: AppleNotice, name: string, now: number): Promise<void> {
  const t = n.transaction as AppleTransaction;
  const db = admin.firestore();
  const rowRef = db.collection(PURCHASES).doc(appleLedgerId("subscription", t));
  const { state, expiresAt } = appleSubscriptionState(t, n.renewal, now);

  const outcome = await db.runTransaction(async (tx) => {
    const row = (await tx.get(rowRef)).data();
    const uid = row?.uid as string | undefined;
    if (!row || !uid) return { done: "no_row" as const };
    if (isOlderNotice(row.appleNoticeSignedDate, n.signedDate)) return { done: "older" as const, uid };
    // The end of the period the row is on. In the grace period expiresAt is the
    // grace period's end, so the period's own end is kept apart.
    const periodEnd = row.state === "grace" && typeof row.appleExpiresDate === "number" ?
      row.appleExpiresDate :
      row.expiresAt;
    if (typeof periodEnd === "number" && t.expiresDate !== undefined && t.expiresDate < periodEnd) {
      return { done: "earlier_period" as const, uid };
    }
    tx.update(rowRef, withoutUndefined({
      productId: t.productId,
      state,
      expiresAt,
      appleExpiresDate: t.expiresDate,
      transactionId: t.transactionId,
      environment: t.environment,
      test: t.environment !== "Production",
      refundedAt: state === "refunded" ? t.revocationDate : undefined,
      refundReversedAt: row.state === "refunded" && state !== "refunded" ? now : undefined,
      lastAppleNotice: noticeName(n),
      appleNoticeSignedDate: n.signedDate,
      updatedAt: now,
    }));
    return { done: "updated" as const, uid };
  });

  switch (outcome.done) {
  case "no_row":
    console.log(`appStoreNotifications: ${name}: no claimed purchase yet; the app claims it`);
    return;
  case "older":
    console.log(`appStoreNotifications: ${name}: older than the last notice applied for ${outcome.uid}, skipped`);
    return;
  case "earlier_period":
    console.log(`appStoreNotifications: ${name}: about an earlier period of ${outcome.uid}'s plan, skipped`);
    return;
  }
  const tier = await recomputeEntitlement(outcome.uid);
  console.log(`appStoreNotifications: ${name}: ${outcome.uid} ${t.productId} ${state}, tier ${tier}`);
}

async function onRefund(n: AppleNotice, name: string, now: number): Promise<void> {
  const t = n.transaction as AppleTransaction;
  const product = productFor(t.productId);
  if (!product || product.kind === "subscription") return; // plans: onSubscriptionNotice
  const tickets = product.kind === "consumable" ? product.tickets : 0;
  const unlockField = product.kind === "non_consumable" ? product.unlockField : undefined;
  const db = admin.firestore();
  const rowRef = db.collection(PURCHASES).doc(appleLedgerId(product.kind, t));

  const outcome = await db.runTransaction(async (tx) => {
    const row = (await tx.get(rowRef)).data();
    if (!row) return { done: "no_row" as const };
    if (isOlderNotice(row.appleNoticeSignedDate, n.signedDate)) return { done: "older" as const };
    if (row.state === "refunded") return { done: "already" as const };
    const uid = row.uid as string | undefined;
    const userRef = uid ? db.collection(USERS).doc(uid) : undefined;
    const userSnap = userRef ? await tx.get(userRef) : undefined;

    let ticketsTakenBack: number | undefined;
    if (userRef && userSnap?.exists) {
      if (unlockField) {
        tx.update(userRef, { [unlockField]: false });
      } else {
        const current = Number(userSnap.get("ticketCount") ?? 0);
        const after = ticketsAfterRefund(current, Number(row.ticketsGranted ?? tickets));
        ticketsTakenBack = Number.isFinite(current) ? Math.max(0, current - after) : 0;
        tx.update(userRef, { ticketCount: after });
      }
    }
    tx.update(rowRef, withoutUndefined({
      state: "refunded",
      refundedAt: t.revocationDate ?? now,
      ticketsTakenBack,
      lastAppleNotice: noticeName(n),
      appleNoticeSignedDate: n.signedDate,
      updatedAt: now,
    }));
    return { done: "refunded" as const, uid, ticketsTakenBack };
  });

  switch (outcome.done) {
  case "no_row":
    console.log(`appStoreNotifications: ${name}: no claimed purchase; nothing to take back`);
    return;
  case "older":
    console.log(`appStoreNotifications: ${name}: older than the last notice applied to that purchase, skipped`);
    return;
  case "already":
    console.log(`appStoreNotifications: ${name}: already refunded`);
    return;
  }
  const what = unlockField ? "pack locked" : `${outcome.ticketsTakenBack ?? 0} tickets taken back`;
  console.log(`appStoreNotifications: ${name}: ${t.productId} of ${outcome.uid ?? "nobody"} refunded, ${what}`);
}

async function onRefundReversed(n: AppleNotice, name: string, now: number): Promise<void> {
  const t = n.transaction as AppleTransaction;
  const product = productFor(t.productId);
  if (!product || product.kind === "subscription") return; // plans: onSubscriptionNotice
  const unlockField = product.kind === "non_consumable" ? product.unlockField : undefined;
  const db = admin.firestore();
  const rowRef = db.collection(PURCHASES).doc(appleLedgerId(product.kind, t));

  const outcome = await db.runTransaction(async (tx) => {
    const row = (await tx.get(rowRef)).data();
    if (!row) return { done: "no_row" as const };
    if (isOlderNotice(row.appleNoticeSignedDate, n.signedDate)) return { done: "older" as const };
    const noted = withoutUndefined({
      lastAppleNotice: noticeName(n),
      appleNoticeSignedDate: n.signedDate,
      updatedAt: now,
    });
    if (row.state !== "refunded") {
      // Noted, so the refund itself, if it arrives after this, counts as older.
      tx.update(rowRef, noted);
      return { done: "not_refunded" as const };
    }
    const uid = row.uid as string | undefined;
    const userRef = uid ? db.collection(USERS).doc(uid) : undefined;
    const userSnap = userRef ? await tx.get(userRef) : undefined;
    const givenBack = Math.max(0, Number(row.ticketsTakenBack ?? 0) || 0);
    if (userRef && userSnap?.exists) {
      if (unlockField) {
        tx.update(userRef, { [unlockField]: true });
      } else if (givenBack > 0) {
        tx.update(userRef, { ticketCount: admin.firestore.FieldValue.increment(givenBack) });
      }
    }
    tx.update(rowRef, { ...noted, state: "active", refundReversedAt: now, ticketsTakenBack: 0 });
    return { done: "reinstated" as const, uid, givenBack };
  });

  switch (outcome.done) {
  case "no_row":
    console.log(`appStoreNotifications: ${name}: no claimed purchase; nothing to give back`);
    return;
  case "older":
    console.log(`appStoreNotifications: ${name}: older than the last notice applied to that purchase, skipped`);
    return;
  case "not_refunded":
    console.log(`appStoreNotifications: ${name}: not refunded here; noted`);
    return;
  }
  const what = unlockField ? "pack unlocked again" : `${outcome.givenBack} tickets given back`;
  console.log(`appStoreNotifications: ${name}: ${t.productId} of ${outcome.uid ?? "nobody"} reinstated, ${what}`);
}

function withoutUndefined<T extends Record<string, unknown>>(o: T): Partial<T> {
  return Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined)) as Partial<T>;
}
