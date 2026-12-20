/**
 * Offline verification of appStoreNotifications (release_scope 25): the server
 * takes only notices that Apple signed, and maps each one to the right change.
 *
 * Apple posts { signedPayload } (a JWS) to the function. appleVerifier.ts hands
 * it to Apple's own library, which checks the certificate chain up to Apple's
 * root certificate in functions/certs, and then the signed transaction and
 * renewal info inside it the same way. As scripts/verify-apple.js does, this
 * script makes a fake chain and signs notices with it:
 *
 * - Against Apple's real root, every one of them is refused (answer 400).
 * - Against verifiers that trust the fake root (online checks off), the same
 *   notices pass. That tests the rest: the verifier picked by the environment
 *   the notice names (a Sandbox notice has no App Apple ID), the decoded
 *   fields, the transaction inside checked as well, and which failures are
 *   refused (400) and which Apple should send again (500).
 * - The pure parts: what each notice asks for, a plan's state from its
 *   transaction and renewal info, and the function's answers.
 *
 * The ledger changes are checked against the Firestore emulator in
 * scripts/verify-apple-notifications-db.js.
 *
 * No emulator, no credentials and no network.
 *
 * Run: npm run build && npm run verify:applenotif
 */
process.env.APPLE_BUNDLE_ID = "app.steelverdict.game";
process.env.APPLE_APP_ID = "1234567890";

const rs = require("jsrsasign");
const {
  Environment, SignedDataVerifier, VerificationException, VerificationStatus,
} = require("@apple/app-store-server-library");
const { decodeAppleNotice, decodeNoticeWith } = require("../lib/purchase/appleVerifier");
const {
  appleAction, appleSubscriptionState, isOlderNotice, noticeName, handleAppStoreNotification, appStoreNotifications,
} = require("../lib/purchase/appStoreNotifications");
const { StoreRefusal } = require("../lib/purchase/refusal");

const BUNDLE = process.env.APPLE_BUNDLE_ID;
const APP_ID = 1234567890;
const ACCOUNT = "6c038dfe-22ce-5098-b65d-42d915deaa7a"; // purchaseAccountId("test-uid-123")
const DAY = 24 * 3600 * 1000;
const GENERAL = "strategy_game_sub_1000_monthly";
const TICKETS_30 = "strategy_game_tickets_30";
const PACK = "strategy_game_scenario_pack_1";
const NOW = Date.now();

// The function logs what it does; keep it for the checks, print only the results.
const say = console.log.bind(console);
const logged = [];
console.log = console.warn = console.error = (...parts) => logged.push(parts.map(String).join(" "));

let fail = 0;
function check(name, actual, expected) {
  if (JSON.stringify(actual) === JSON.stringify(expected)) {
    say(`  ok   ${name}`);
  } else {
    fail++;
    say(`  FAIL ${name} - expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
  }
}

// ------------------------------------------------------------ fake chains
function makeCert(subject, issuer, publicKey, signingKey, extensions) {
  return new rs.KJUR.asn1.x509.Certificate({
    version: 3,
    serial: { int: Math.floor(Math.random() * 1e9) },
    issuer: { str: issuer },
    subject: { str: subject },
    notbefore: "200101000000Z",
    notafter: "491231235959Z",
    sbjpubkey: publicKey,
    ext: extensions,
    sigalg: "SHA256withECDSA",
    cakey: signingKey,
  }).getEncodedHex();
}

/** Root, intermediate and leaf, with the marker extensions Apple's library looks for. */
function makeChain(name) {
  const rootKey = rs.KEYUTIL.generateKeypair("EC", "secp256r1");
  const interKey = rs.KEYUTIL.generateKeypair("EC", "secp256r1");
  const leafKey = rs.KEYUTIL.generateKeypair("EC", "secp256r1");
  const ROOT = `/C=US/O=Not Apple/CN=${name} Root CA`;
  const INTER = `/C=US/O=Not Apple/CN=${name} WWDR CA`;
  const CA = { extname: "basicConstraints", critical: true, cA: true };
  const rootHex = makeCert(ROOT, ROOT, rootKey.pubKeyObj, rootKey.prvKeyObj, [CA]);
  const interHex = makeCert(INTER, ROOT, interKey.pubKeyObj, rootKey.prvKeyObj,
    [CA, { extname: "1.2.840.113635.100.6.2.1", extn: "0500" }]);
  const leafHex = makeCert(`/C=US/O=Not Apple/CN=${name} App Store Signing`, INTER, leafKey.pubKeyObj,
    interKey.prvKeyObj, [{ extname: "1.2.840.113635.100.6.11.1", extn: "0500" }]);
  return { rootHex, leafKey, x5c: [leafHex, interHex, rootHex].map((hex) => rs.hextob64(hex)) };
}
const fake = makeChain("Fake");
const stranger = makeChain("Stranger"); // trusted by nobody

function signWith(chain, payload) {
  return rs.KJUR.jws.JWS.sign("ES256", JSON.stringify({ alg: "ES256", x5c: chain.x5c }),
    JSON.stringify(payload), chain.leafKey.prvKeyObj);
}

/** A signed transaction (by default the General plan, renewed); `fields` override. */
function transaction(fields = {}, chain = fake) {
  return signWith(chain, {
    transactionId: "2000000000000021",
    originalTransactionId: "2000000000000020",
    bundleId: BUNDLE,
    productId: GENERAL,
    purchaseDate: NOW - DAY,
    originalPurchaseDate: NOW - 40 * DAY,
    expiresDate: NOW + 29 * DAY,
    signedDate: NOW,
    environment: "Sandbox",
    type: "Auto-Renewable Subscription",
    inAppOwnershipType: "PURCHASED",
    quantity: 1,
    appAccountToken: ACCOUNT,
    ...fields,
  });
}

function renewal(fields = {}) {
  return signWith(fake, {
    originalTransactionId: "2000000000000020",
    productId: GENERAL,
    autoRenewProductId: GENERAL,
    autoRenewStatus: 1,
    isInBillingRetryPeriod: false,
    signedDate: NOW,
    environment: "Sandbox",
    ...fields,
  });
}

/**
 * A version 2 notice signed by the fake chain. Production notices carry the
 * App Apple ID, Sandbox ones don't. `data` overrides fields of its data object
 * (undefined removes one).
 */
function notice(type, { subtype, environment = "Sandbox", data = {}, signedDate = NOW } = {}) {
  const d = {
    environment,
    bundleId: BUNDLE,
    bundleVersion: "8",
    ...(environment === "Production" ? { appAppleId: APP_ID } : {}),
    ...data,
  };
  for (const key of Object.keys(d)) if (d[key] === undefined) delete d[key];
  return signWith(fake, {
    notificationType: type,
    ...(subtype ? { subtype } : {}),
    notificationUUID: "0b9c2f6e-5a61-4c39-9d7e-3f1a2b4c5d6e",
    version: "2.0",
    signedDate,
    data: d,
  });
}

/** Verifiers like appleVerifier.ts builds, but trusting the fake root, with no online checks. */
function trustingFakeRoot({ production }) {
  const roots = [Buffer.from(fake.rootHex, "hex")];
  return {
    production: production ?
      new SignedDataVerifier(roots, false, Environment.PRODUCTION, BUNDLE, APP_ID) :
      undefined,
    sandbox: new SignedDataVerifier(roots, false, Environment.SANDBOX, BUNDLE),
  };
}
const both = trustingFakeRoot({ production: true });
const sandboxOnly = trustingFakeRoot({ production: false });

async function outcome(decoding) {
  try {
    const n = await decoding;
    return `accepted ${n.environment}`;
  } catch (err) {
    return err instanceof StoreRefusal ? `refused ${err.reason}` : "try again";
  }
}

async function statusOf(promise) {
  try {
    await promise;
    return "accepted";
  } catch (err) {
    return err instanceof VerificationException ? VerificationStatus[err.status] : String(err);
  }
}

// ---------------------------------------------------------- the function
function answer() {
  const res = { code: 0, body: "" };
  res.status = (code) => {
    res.code = code;
    return { send: (body) => { res.body = body; } };
  };
  return res;
}
async function post(body, decode, method = "POST") {
  const res = answer();
  await handleAppStoreNotification({ method, body }, res, { decode });
  return `${res.code} ${res.body}`;
}
const viaFakeRoot = (verifiers) => (signedPayload) => decodeNoticeWith(verifiers, signedPayload);

/** A decoded notice, for the pure checks. */
const decoded = (notificationType, productId, extra = {}) => ({
  notificationType,
  environment: "Sandbox",
  transaction: productId ? {
    productId, transactionId: "1", originalTransactionId: "1", environment: "Sandbox",
  } : undefined,
  ...extra,
});

(async () => {
  say("Against Apple's real root certificate (functions/certs)");
  check("not a signed notice at all: refused",
    await outcome(decodeAppleNotice("not-a-jws")), "refused invalid_signature");
  check("a well-formed Sandbox notice signed by a fake chain: refused",
    await outcome(decodeAppleNotice(notice("DID_RENEW", { data: { signedTransactionInfo: transaction() } }))),
    "refused invalid_signature");
  check("the same, Production: refused",
    await outcome(decodeAppleNotice(notice("DID_RENEW", {
      environment: "Production", data: { signedTransactionInfo: transaction({ environment: "Production" }) },
    }))),
    "refused invalid_signature");
  check("the function answers it with 400 (Apple doesn't send it again)",
    await post({ signedPayload: notice("TEST") }, decodeAppleNotice), "400 refused");

  say("Against verifiers that trust the fake root (the control)");
  const renewed = notice("DID_RENEW", {
    subtype: "BILLING_RECOVERY",
    data: { signedTransactionInfo: transaction(), signedRenewalInfo: renewal() },
  });
  check("a Sandbox notice (TestFlight, App Review; no App Apple ID): accepted",
    await outcome(decodeNoticeWith(both, renewed)), "accepted Sandbox");
  check("why the environment the notice names picks the verifier: Production's refuses it as another app's",
    await statusOf(both.production.verifyAndDecodeNotification(renewed)), "INVALID_APP_IDENTIFIER");
  check("a Production notice: accepted",
    await outcome(decodeNoticeWith(both, notice("DID_RENEW", {
      environment: "Production", data: { signedTransactionInfo: transaction({ environment: "Production" }) },
    }))),
    "accepted Production");
  check("the decoded fields are the signed ones", await decodeNoticeWith(both, renewed), {
    notificationType: "DID_RENEW",
    subtype: "BILLING_RECOVERY",
    notificationUUID: "0b9c2f6e-5a61-4c39-9d7e-3f1a2b4c5d6e",
    signedDate: NOW,
    environment: "Sandbox",
    transaction: {
      productId: GENERAL,
      transactionId: "2000000000000021",
      originalTransactionId: "2000000000000020",
      expiresDate: NOW + 29 * DAY,
      appAccountToken: ACCOUNT,
      environment: "Sandbox",
    },
    renewal: { autoRenewProductId: GENERAL, isInBillingRetryPeriod: false },
  });
  const grace = await decodeNoticeWith(both, notice("DID_FAIL_TO_RENEW", {
    subtype: "GRACE_PERIOD",
    data: {
      signedTransactionInfo: transaction({ expiresDate: NOW - DAY }),
      signedRenewalInfo: renewal({ isInBillingRetryPeriod: true, gracePeriodExpiresDate: NOW + 5 * DAY }),
    },
  }));
  check("a refund's revocation date and the grace period's end come through",
    [grace.renewal, (await decodeNoticeWith(both, notice("REFUND", {
      data: { signedTransactionInfo: transaction({ revocationDate: NOW - 1000, revocationReason: 0 }) },
    }))).transaction.revocationDate],
    [{ autoRenewProductId: GENERAL, isInBillingRetryPeriod: true, gracePeriodExpiresDate: NOW + 5 * DAY }, NOW - 1000]);
  check("a TEST notice: accepted, nothing inside",
    await decodeNoticeWith(both, notice("TEST")).then((n) => [n.notificationType, n.transaction, n.renewal]),
    ["TEST", undefined, undefined]);
  const extension = signWith(fake, {
    notificationType: "RENEWAL_EXTENSION",
    subtype: "SUMMARY",
    notificationUUID: "0b9c2f6e-5a61-4c39-9d7e-3f1a2b4c5d6f",
    version: "2.0",
    signedDate: NOW,
    summary: {
      requestIdentifier: "5f0c3c3e-0000-4000-8000-000000000002", environment: "Sandbox", bundleId: BUNDLE,
      productId: GENERAL, storefrontCountryCodes: ["JPN"], succeededCount: 1, failedCount: 0,
    },
  });
  check("a notice with a summary instead of data (RENEWAL_EXTENSION): accepted, no transaction",
    await decodeNoticeWith(both, extension).then((n) => [n.environment, n.transaction]), ["Sandbox", undefined]);

  const [header, payload, signature] = renewed.split(".");
  const moved = JSON.parse(rs.b64utoutf8(payload));
  moved.data = { ...moved.data, environment: "Production", appAppleId: APP_ID };
  check("a signed notice with its environment changed: refused",
    await outcome(decodeNoticeWith(both, `${header}.${rs.utf8tob64u(JSON.stringify(moved))}.${signature}`)),
    "refused invalid_signature");
  check("a notice whose transaction another chain signed: refused (the transaction is checked too)",
    await outcome(decodeNoticeWith(both, notice("DID_RENEW", {
      data: { signedTransactionInfo: transaction({}, stranger) },
    }))),
    "refused invalid_signature");
  check("a Sandbox notice carrying a Production transaction: refused",
    await outcome(decodeNoticeWith(both, notice("DID_RENEW", {
      data: { signedTransactionInfo: transaction({ environment: "Production" }) },
    }))),
    "refused invalid_signature");
  check("an Xcode test notice: refused",
    await outcome(decodeNoticeWith(both, notice("TEST", { environment: "Xcode" }))), "refused invalid_signature");
  check("a payload that isn't a JWS: refused",
    await outcome(decodeNoticeWith(both, "eyJhbGciOiJFUzI1NiJ9.bm90IGpzb24.c2ln")), "refused invalid_signature");

  say("Setup problems: Apple sends the notice again (answer 500)");
  logged.length = 0;
  check("another bundle ID (most likely a wrong APPLE_BUNDLE_ID): try again",
    await outcome(decodeNoticeWith(both, notice("TEST", { data: { bundleId: "com.example.other" } }))), "try again");
  check("... and the log names APPLE_BUNDLE_ID", logged.some((m) => m.includes("APPLE_BUNDLE_ID")), true);
  logged.length = 0;
  check("a Production notice for another App Apple ID: try again",
    await outcome(decodeNoticeWith(both, notice("TEST", { environment: "Production", data: { appAppleId: 42 } }))),
    "try again");
  check("... and the log names APPLE_APP_ID", logged.some((m) => m.includes("APPLE_APP_ID")), true);
  logged.length = 0;
  check("a Production notice while APPLE_APP_ID is not set: try again",
    await outcome(decodeNoticeWith(sandboxOnly, notice("TEST", { environment: "Production" }))), "try again");
  check("... and the log names APPLE_APP_ID", logged.some((m) => m.includes("APPLE_APP_ID")), true);
  check("... and the function answers 500",
    await post({ signedPayload: notice("TEST", { environment: "Production" }) }, viaFakeRoot(sandboxOnly)),
    "500 try again");
  check("a Sandbox notice while APPLE_APP_ID is not set: accepted",
    await outcome(decodeNoticeWith(sandboxOnly, renewed)), "accepted Sandbox");

  say("What each notice asks for");
  check("TEST: a test", appleAction(decoded("TEST")), { kind: "test" });
  check("every plan notice: re-read the plan (renewal, change, expiry, refund, ...)",
    ["SUBSCRIBED", "DID_RENEW", "DID_CHANGE_RENEWAL_PREF", "DID_CHANGE_RENEWAL_STATUS", "DID_FAIL_TO_RENEW",
      "GRACE_PERIOD_EXPIRED", "EXPIRED", "REFUND", "REFUND_REVERSED", "REVOKE", "RENEWAL_EXTENDED"]
      .map((type) => appleAction(decoded(type, GENERAL)).kind),
    Array(11).fill("subscription"));
  check("a ticket pack's REFUND and REFUND_REVERSED",
    [appleAction(decoded("REFUND", TICKETS_30)), appleAction(decoded("REFUND_REVERSED", TICKETS_30))],
    [{ kind: "refund" }, { kind: "refund_reversed" }]);
  check("the scenario pack's REFUND and REFUND_REVERSED",
    [appleAction(decoded("REFUND", PACK)), appleAction(decoded("REFUND_REVERSED", PACK))],
    [{ kind: "refund" }, { kind: "refund_reversed" }]);
  check("a ticket pack's purchase, refund request, declined refund: noted only (the app claims purchases)",
    ["ONE_TIME_CHARGE", "CONSUMPTION_REQUEST", "REFUND_DECLINED"].map((type) => appleAction(decoded(type, TICKETS_30))),
    Array(3).fill({ kind: "ignore", reason: "not_handled" }));
  check("a product this game doesn't sell: ignored",
    appleAction(decoded("REFUND", "com.example.coins")), { kind: "ignore", reason: "unknown_product" });
  check("no transaction (a summary): ignored",
    appleAction(decoded("RENEWAL_EXTENSION")), { kind: "ignore", reason: "no_transaction" });
  check("the name kept on the row and in the log",
    [noticeName(decoded("DID_RENEW", GENERAL, { subtype: "BILLING_RECOVERY" })), noticeName(decoded("TEST"))],
    ["DID_RENEW/BILLING_RECOVERY", "TEST"]);

  say("A plan's state from its latest transaction and renewal info");
  const plan = (fields) => ({ productId: GENERAL, transactionId: "1", originalTransactionId: "1", environment: "Sandbox", ...fields });
  check("paid until later: active until then",
    appleSubscriptionState(plan({ expiresDate: NOW + DAY }), undefined, NOW), { state: "active", expiresAt: NOW + DAY });
  check("ended, no renewal pending: expired",
    appleSubscriptionState(plan({ expiresDate: NOW - DAY }), { isInBillingRetryPeriod: false }, NOW),
    { state: "expired", expiresAt: NOW - DAY });
  check("ended, payment retried, in the grace period: kept until the grace period ends",
    appleSubscriptionState(plan({ expiresDate: NOW - DAY }),
      { isInBillingRetryPeriod: true, gracePeriodExpiresDate: NOW + 5 * DAY }, NOW),
    { state: "grace", expiresAt: NOW + 5 * DAY });
  check("ended, payment retried, grace period over: on hold (no plan)",
    appleSubscriptionState(plan({ expiresDate: NOW - DAY }),
      { isInBillingRetryPeriod: true, gracePeriodExpiresDate: NOW - 1000 }, NOW),
    { state: "on_hold", expiresAt: NOW - DAY });
  check("ended, payment retried, no grace period: on hold",
    appleSubscriptionState(plan({ expiresDate: NOW - DAY }), { isInBillingRetryPeriod: true }, NOW),
    { state: "on_hold", expiresAt: NOW - DAY });
  check("refunded, even inside its paid period: refunded",
    appleSubscriptionState(plan({ expiresDate: NOW + DAY, revocationDate: NOW - 1000 }), undefined, NOW),
    { state: "refunded", expiresAt: NOW + DAY });
  check("a notice signed before the last one applied is older; same time or later, or none yet, isn't",
    [isOlderNotice(10, 5), isOlderNotice(10, 10), isOlderNotice(10, 11), isOlderNotice(undefined, 5),
      isOlderNotice(10, undefined)],
    [true, false, false, false, false]);

  say("The function's answers");
  check("public, in us-central1 (Apple calls it without signing in)",
    [appStoreNotifications.__endpoint?.httpsTrigger?.invoker, appStoreNotifications.__endpoint?.region],
    [["public"], ["us-central1"]]);
  const never = async () => {
    throw new Error("not expected to be called");
  };
  check("GET: 405", await post(undefined, never, "GET"), "405 POST only");
  check("no body, or no signedPayload: 400",
    [await post(undefined, never), await post({}, never), await post({ signedPayload: 42 }, never), await post({ signedPayload: "" }, never)],
    Array(4).fill("400 no signedPayload"));
  check("a payload Apple's checks refuse: 400",
    await post({ signedPayload: "x" }, async () => {
      throw new StoreRefusal("invalid_signature");
    }), "400 refused");
  check("the check itself failing (Apple's revocation check unreachable, say): 500",
    await post({ signedPayload: "x" }, never), "500 try again");
  check("a TEST notice: 200", await post({ signedPayload: notice("TEST") }, viaFakeRoot(both)), "200 ok");
  check("a ticket pack bought (ONE_TIME_CHARGE): 200, nothing written",
    await post({
      signedPayload: notice("ONE_TIME_CHARGE", {
        data: { signedTransactionInfo: transaction({ productId: TICKETS_30, type: "Consumable", expiresDate: undefined }) },
      }),
    }, viaFakeRoot(both)),
    "200 ok");
  check("a plan notice while Firestore can't be reached (none here): 500, Apple sends it again",
    await post({ signedPayload: renewed }, viaFakeRoot(both)), "500 try again");
  check("nothing in the log holds the signed payload",
    logged.some((m) => m.includes(renewed.slice(0, 40)) || m.includes(renewed.slice(-40))), false);

  say(fail ? `\n${fail} check(s) FAILED\n` : "\nall checks passed\n");
  process.exit(fail ? 1 : 0);
})();
