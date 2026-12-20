/**
 * Checks appStoreNotifications against the Firestore and Auth emulators: the
 * ledger rows and the players' plans, tickets and scenario pack after each kind
 * of Apple notice (release_scope 25).
 *
 * Each purchase is claimed first through the real validatePurchase, so the rows
 * are the ones the app's claims write. Apple's side is faked: the app's decoded
 * transactions, and the notices, which reach the function already decoded (the
 * signature checks are in verify-apple.js and verify-apple-notifications.js).
 * Firestore transactions and the tier recompute are the emulator's own. A
 * notice can carry its own "now", so that a plan's end can pass.
 *
 * Needs both emulators (demo-steelverdict), as for verify-purchases.js:
 *   java -jar cloud-firestore-emulator-v1.19.8.jar --host 127.0.0.1 --port 8080
 *     --project_id demo-steelverdict --rules firestore.rules --single_project_mode true
 *   firebase emulators:start --only auth --project demo-steelverdict
 * Then: npm run build && npm run verify:applenotif-db
 */
process.env.FIRESTORE_EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST || "127.0.0.1:8080";
process.env.FIREBASE_AUTH_EMULATOR_HOST = process.env.FIREBASE_AUTH_EMULATOR_HOST || "127.0.0.1:9099";
process.env.GCLOUD_PROJECT = "demo-steelverdict";
process.env.APPLE_BUNDLE_ID = "app.steelverdict.game";

const admin = require("firebase-admin");
admin.initializeApp({ projectId: "demo-steelverdict" });
const ft = require("firebase-functions-test")({ projectId: "demo-steelverdict" });

// ----------------------------------------------------------------- Apple
const apple = new Map(); // what the app sends -> the decoded transaction
const { StoreRefusal } = require("../lib/purchase/refusal");
require("../lib/purchase/appleVerifier").decodeAppleTransaction = async (jws) => {
  if (!apple.has(jws)) throw new StoreRefusal("invalid_signature");
  return apple.get(jws);
};

const { purchaseAccountId } = require("../lib/purchase/accountId");
const { validatePurchase } = require("../lib/purchase/validatePurchase");
const { handleAppStoreNotification } = require("../lib/purchase/appStoreNotifications");
const wrapped = ft.wrap(validatePurchase);
const db = admin.firestore();

// The function's own log, printed only when a check fails.
const say = console.log.bind(console);
const logged = [];
console.log = console.warn = console.error = (...parts) => logged.push(parts.map(String).join(" "));

// --------------------------------------------------------------- helpers
const DAY = 24 * 3600 * 1000;
const HOUR = 3600 * 1000;
const COMMANDER = "strategy_game_sub_500_monthly";
const GENERAL = "strategy_game_sub_1000_monthly";
const TOP = "strategy_game_sub_3000_monthly"; // with the boss
const TICKETS_10 = "strategy_game_tickets_10";
const TICKETS_30 = "strategy_game_tickets_30";
const PACK = "strategy_game_scenario_pack_1";
const START = Date.now();

let lastId = 3000000000000000;
const nextId = () => String(++lastId);

/** A new purchase: its first transaction. Later ones of a plan: renewalOf. */
function purchase(uid, productId, fields = {}) {
  const id = nextId();
  return {
    productId, transactionId: id, originalTransactionId: id, appAccountToken: purchaseAccountId(uid),
    environment: "Sandbox", ...fields,
  };
}
function renewalOf(t, fields = {}) {
  return { ...t, transactionId: nextId(), ...fields };
}

async function claim(uid, t) {
  const jws = `jws-${t.transactionId}-${apple.size}`;
  apple.set(jws, t);
  try {
    return await wrapped({ auth: { uid, token: {} }, data: { platform: "ios", productId: t.productId, receiptData: jws } });
  } catch (e) {
    return { error: e.code || e.message };
  }
}

let clock = START; // Apple's signing time: each notice is signed after the one before
/** Posts a notice (already decoded) to the function; returns its answer. */
async function notify(type, t, { subtype, renewal, signedDate, at } = {}) {
  const notice = {
    notificationType: type, subtype, environment: "Sandbox", signedDate: signedDate ?? (clock += 1000),
    transaction: t, renewal,
  };
  let answer = "";
  const res = { status: (code) => ({ send: (body) => { answer = `${code} ${body}`; } }) };
  await handleAppStoreNotification({ method: "POST", body: { signedPayload: "decoded below" } }, res, {
    decode: async () => notice,
    ...(at ? { now: () => at } : {}),
  });
  return answer;
}

const user = async (uid) => (await db.collection("users").doc(uid).get()).data();
const tierOf = async (uid) => (await user(uid))?.subscriptionTier;
const planRow = async (t) => (await db.collection("purchases").doc(`ios_${t.originalTransactionId}`).get()).data();
const packRow = async (t) => (await db.collection("purchases").doc(`ios_${t.transactionId}`).get()).data();
const pick = (o, ...keys) => Object.fromEntries(keys.map((k) => [k, o?.[k]]));

let fail = 0;
function check(name, actual, expected) {
  if (JSON.stringify(actual) === JSON.stringify(expected)) {
    say(`  ok   ${name}`);
  } else {
    fail++;
    say(`  FAIL ${name} - expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
    say(`       log: ${logged.slice(-3).join(" || ")}`);
  }
}

async function resetEmulators() {
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/demo-steelverdict/databases/(default)/documents`, { method: "DELETE" });
  await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/demo-steelverdict/accounts`, { method: "DELETE" });
}
async function makeUser(uid) {
  await admin.auth().createUser({ uid, email: `${uid}@example.test`, password: "emulator-only-1" });
  await db.collection("users").doc(uid).set({
    displayName: "", ticketCount: 3, subscriptionTier: "free", isBossEnabled: false, lastLoginAt: 1,
  });
}

// ----------------------------------------------------------------- cases
(async () => {
  await resetEmulators();
  const players = ["alice", "bob", "carol", "dave", "erin", "frank", "gina", "hank", "ivan", "judy", "kim", "leo"];
  for (const uid of players) await makeUser(uid);

  say("\nA plan cancelled in the App Store ends on the server (the gap in 25)");
  const a0 = purchase("alice", GENERAL, { expiresDate: START + 30 * DAY });
  check("alice buys General in the app",
    pick(await claim("alice", a0), "status", "tier"), { status: "granted", tier: "sub1000" });
  check("she turns off renewal: 200, General runs to its end",
    [await notify("DID_CHANGE_RENEWAL_STATUS", a0, { subtype: "AUTO_RENEW_DISABLED", renewal: { autoRenewProductId: GENERAL } }),
      (await planRow(a0)).state, await tierOf("alice")],
    ["200 ok", "active", "sub1000"]);
  check("the end passes, Apple sends EXPIRED: back to free",
    [await notify("EXPIRED", a0, { subtype: "VOLUNTARY", at: a0.expiresDate + HOUR }),
      pick(await planRow(a0), "state", "expiresAt", "lastAppleNotice"), await tierOf("alice")],
    ["200 ok", { state: "expired", expiresAt: a0.expiresDate, lastAppleNotice: "EXPIRED/VOLUNTARY" }, "free"]);
  const a1 = renewalOf(a0, { expiresDate: a0.expiresDate + 40 * DAY });
  check("she subscribes again outside the app (RESUBSCRIBE): General again, without the app sending anything",
    [await notify("SUBSCRIBED", a1, { subtype: "RESUBSCRIBE", at: a0.expiresDate + 10 * DAY }),
      pick(await planRow(a1), "state", "expiresAt", "transactionId"), await tierOf("alice")],
    ["200 ok", { state: "active", expiresAt: a1.expiresDate, transactionId: a1.transactionId }, "sub1000"]);

  say("\nRenewals, and notices that arrive late");
  const b0 = purchase("bob", COMMANDER, { expiresDate: START + DAY });
  await claim("bob", b0);
  const b1 = renewalOf(b0, { expiresDate: START + 31 * DAY });
  const beforeRenewal = clock + 500; // signed before the renewal notice below
  check("renewed (DID_RENEW): the new end, on the row and the player",
    [await notify("DID_RENEW", b1), pick(await planRow(b0), "state", "expiresAt", "transactionId"),
      pick(await user("bob"), "subscriptionTier", "subscriptionExpiresAt")],
    ["200 ok", { state: "active", expiresAt: b1.expiresDate, transactionId: b1.transactionId },
      { subscriptionTier: "sub500", subscriptionExpiresAt: b1.expiresDate }]);
  check("an older notice arriving after it (signed before the renewal): skipped",
    [await notify("EXPIRED", b0, { subtype: "VOLUNTARY", signedDate: beforeRenewal, at: b0.expiresDate + HOUR }),
      (await planRow(b0)).state, await tierOf("bob")],
    ["200 ok", "active", "sub500"]);
  check("a refund of the month before: skipped, the current month runs on",
    [await notify("REFUND", { ...b0, revocationDate: START + 2 * DAY }), (await planRow(b0)).state, await tierOf("bob")],
    ["200 ok", "active", "sub500"]);

  say("\nPlan changes");
  const c0 = purchase("carol", COMMANDER, { expiresDate: START + 20 * DAY });
  await claim("carol", c0);
  const c1 = renewalOf(c0, { productId: TOP, expiresDate: START + 30 * DAY });
  check("upgrade (takes effect at once): the top plan, with the boss",
    [await notify("DID_CHANGE_RENEWAL_PREF", c1, { subtype: "UPGRADE" }), (await planRow(c0)).productId,
      pick(await user("carol"), "subscriptionTier", "isBossEnabled")],
    ["200 ok", TOP, { subscriptionTier: "sub3000", isBossEnabled: true }]);
  check("downgrade (from the next renewal): the top plan runs to its end",
    [await notify("DID_CHANGE_RENEWAL_PREF", c1, { subtype: "DOWNGRADE", renewal: { autoRenewProductId: COMMANDER } }),
      (await planRow(c0)).productId, await tierOf("carol")],
    ["200 ok", TOP, "sub3000"]);
  const c2 = renewalOf(c1, { productId: COMMANDER, expiresDate: c1.expiresDate + 30 * DAY });
  check("the renewal into the lower plan: Commander, no boss",
    [await notify("DID_RENEW", c2, { at: c1.expiresDate + HOUR }), (await planRow(c0)).productId,
      pick(await user("carol"), "subscriptionTier", "isBossEnabled")],
    ["200 ok", COMMANDER, { subscriptionTier: "sub500", isBossEnabled: false }]);

  say("\nPayment problems");
  const d0 = purchase("dave", GENERAL, { expiresDate: START + 2 * DAY });
  await claim("dave", d0);
  const d0Grace = d0.expiresDate + 16 * DAY;
  check("renewal failed, in the grace period: General kept until it ends",
    [await notify("DID_FAIL_TO_RENEW", d0, {
      subtype: "GRACE_PERIOD", at: d0.expiresDate + HOUR,
      renewal: { autoRenewProductId: GENERAL, isInBillingRetryPeriod: true, gracePeriodExpiresDate: d0Grace },
    }), pick(await planRow(d0), "state", "expiresAt", "appleExpiresDate"), await tierOf("dave")],
    ["200 ok", { state: "grace", expiresAt: d0Grace, appleExpiresDate: d0.expiresDate }, "sub1000"]);
  const d1 = renewalOf(d0, { expiresDate: d0.expiresDate + 30 * DAY });
  check("the payment goes through (BILLING_RECOVERY): active to the new end",
    [await notify("DID_RENEW", d1, { subtype: "BILLING_RECOVERY", at: d0.expiresDate + 3 * DAY }),
      pick(await planRow(d0), "state", "expiresAt"), await tierOf("dave")],
    ["200 ok", { state: "active", expiresAt: d1.expiresDate }, "sub1000"]);

  const e0 = purchase("erin", GENERAL, { expiresDate: START + 2 * DAY });
  await claim("erin", e0);
  const e0Grace = e0.expiresDate + 16 * DAY;
  await notify("DID_FAIL_TO_RENEW", e0, {
    subtype: "GRACE_PERIOD", at: e0.expiresDate + HOUR,
    renewal: { autoRenewProductId: GENERAL, isInBillingRetryPeriod: true, gracePeriodExpiresDate: e0Grace },
  });
  check("the grace period ends unpaid (GRACE_PERIOD_EXPIRED): on hold, back to free",
    [await notify("GRACE_PERIOD_EXPIRED", e0, {
      at: e0Grace + HOUR,
      renewal: { autoRenewProductId: GENERAL, isInBillingRetryPeriod: true, gracePeriodExpiresDate: e0Grace },
    }), (await planRow(e0)).state, await tierOf("erin")],
    ["200 ok", "on_hold", "free"]);
  check("Apple stops retrying (EXPIRED/BILLING_RETRY): expired",
    [await notify("EXPIRED", e0, {
      subtype: "BILLING_RETRY", at: e0.expiresDate + 61 * DAY, renewal: { isInBillingRetryPeriod: false },
    }), (await planRow(e0)).state, await tierOf("erin")],
    ["200 ok", "expired", "free"]);

  say("\nA refunded plan, and the refund taken back");
  const f0 = purchase("frank", TOP, { expiresDate: START + 30 * DAY });
  await claim("frank", f0);
  check("refunded (REFUND): free, no boss",
    [await notify("REFUND", { ...f0, revocationDate: START + HOUR }),
      pick(await planRow(f0), "state", "refundedAt"), pick(await user("frank"), "subscriptionTier", "isBossEnabled")],
    ["200 ok", { state: "refunded", refundedAt: START + HOUR }, { subscriptionTier: "free", isBossEnabled: false }]);
  check("the refund reversed (REFUND_REVERSED): the top plan again",
    [await notify("REFUND_REVERSED", f0), (await planRow(f0)).state, typeof (await planRow(f0)).refundReversedAt,
      await tierOf("frank")],
    ["200 ok", "active", "number", "sub3000"]);

  say("\nTicket packs");
  const g0 = purchase("gina", TICKETS_30);
  await claim("gina", g0);
  await db.collection("users").doc("gina").update({ ticketCount: 13 }); // 20 of the 33 used
  const ginaRefund = clock + 1000;
  check("30 tickets refunded, 20 already used: down to 0 (D2), 13 taken back",
    [await notify("REFUND", { ...g0, revocationDate: START + HOUR }, { signedDate: ginaRefund }),
      (await user("gina")).ticketCount, pick(await packRow(g0), "state", "ticketsTakenBack")],
    ["200 ok", 0, { state: "refunded", ticketsTakenBack: 13 }]);
  clock = ginaRefund;
  check("Apple sends the same refund again: nothing more taken",
    [await notify("REFUND", { ...g0, revocationDate: START + HOUR }, { signedDate: ginaRefund }),
      (await user("gina")).ticketCount],
    ["200 ok", 0]);
  check("the refund reversed: exactly those 13 back",
    [await notify("REFUND_REVERSED", g0), (await user("gina")).ticketCount, pick(await packRow(g0), "state", "ticketsTakenBack")],
    ["200 ok", 13, { state: "active", ticketsTakenBack: 0 }]);
  check("the reversal again: nothing more given",
    [await notify("REFUND_REVERSED", g0), (await user("gina")).ticketCount], ["200 ok", 13]);
  check("the app sends that pack again: still counted once",
    [(await claim("gina", g0)).status, (await user("gina")).ticketCount], ["already_granted", 13]);

  const h0 = purchase("hank", TICKETS_10);
  await claim("hank", h0);
  check("10 tickets refunded, none used: 13 back to 3",
    [await notify("REFUND", { ...h0, revocationDate: START + HOUR }), (await user("hank")).ticketCount],
    ["200 ok", 3]);

  const j0 = purchase("judy", TICKETS_10);
  await claim("judy", j0);
  const refundSigned = clock + 1000;
  const reversalSigned = clock + 2000;
  clock = reversalSigned;
  check("out of order: the reversal arrives before its refund, then the refund (signed earlier) is skipped",
    [await notify("REFUND_REVERSED", j0, { signedDate: reversalSigned }),
      await notify("REFUND", { ...j0, revocationDate: START + HOUR }, { signedDate: refundSigned }),
      (await user("judy")).ticketCount, (await packRow(j0)).state],
    ["200 ok", "200 ok", 13, "active"]);

  const k0 = purchase("kim", TICKETS_10);
  await claim("kim", k0);
  await db.collection("users").doc("kim").delete(); // the account was deleted since
  check("a refund after the account was deleted: the row is marked, nothing else written",
    [await notify("REFUND", { ...k0, revocationDate: START + HOUR }), (await packRow(k0)).state, await user("kim")],
    ["200 ok", "refunded", undefined]);

  say("\nThe scenario pack");
  const i0 = purchase("ivan", PACK);
  await claim("ivan", i0);
  check("refunded: locked again",
    [await notify("REFUND", { ...i0, revocationDate: START + HOUR }), (await user("ivan")).scenarioPack1Unlocked,
      (await planRow(i0)).state],
    ["200 ok", false, "refunded"]);
  check("the app sends it again, now marked refunded by Apple: refused, stays locked",
    [pick(await claim("ivan", { ...i0, revocationDate: START + HOUR }), "status", "reason"),
      (await user("ivan")).scenarioPack1Unlocked],
    [{ status: "refused", reason: "refunded" }, false]);
  check("the refund reversed: unlocked again",
    [await notify("REFUND_REVERSED", i0), (await user("ivan")).scenarioPack1Unlocked, (await planRow(i0)).state],
    ["200 ok", true, "active"]);

  say("\nPurchases the server doesn't know (yet)");
  const n0 = purchase("nobody", GENERAL, { expiresDate: START + 30 * DAY });
  check("a renewal of a plan never claimed: 200, no row made (the app claims it)",
    [await notify("DID_RENEW", n0), (await db.collection("purchases").doc(`ios_${n0.originalTransactionId}`).get()).exists],
    ["200 ok", false]);
  const l0 = purchase("leo", GENERAL, { expiresDate: START + 30 * DAY });
  await claim("leo", l0);
  await db.collection("users").doc("leo").delete();
  check("a plan whose player was deleted ends: 200, the row closed",
    [await notify("EXPIRED", l0, { subtype: "VOLUNTARY", at: l0.expiresDate + HOUR }), (await planRow(l0)).state],
    ["200 ok", "expired"]);

  ft.cleanup();
  say(fail ? `\n${fail} check(s) FAILED\n` : "\nall checks passed\n");
  process.exit(fail ? 1 : 0);
})().catch((e) => {
  say(e);
  say(`log: ${logged.slice(-5).join(" || ")}`);
  process.exit(1);
});
