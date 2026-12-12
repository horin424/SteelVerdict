/**
 * Offline verification of Google Play's notices (playNotifications, A5c): which
 * notice asks for what, which plan a subscription is on, and how many tickets a
 * refunded pack leaves (D2). The Firestore side (row updates, the tier, the
 * refund itself) is in verify-purchases.js, against the emulators.
 *
 * Run: npm run verify:playnotif
 */
const { playAction, ticketsAfterRefund } = require("../lib/purchase/playNotifications");
const { currentPlanItem } = require("../lib/purchase/stores");

let fail = 0;
function check(name, actual, expected) {
  if (JSON.stringify(actual) === JSON.stringify(expected)) {
    console.log(`  ok   ${name}`);
  } else {
    fail++;
    console.log(`  FAIL ${name} - expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
  }
}

const PKG = "app.steelverdict.game";

console.log("\nwhich notice asks for what\n");
check("not JSON", playAction(undefined), { kind: "ignore", reason: "not_json" });
check("another app's notice", playAction({ packageName: "jp.other.app", testNotification: {} }),
  { kind: "ignore", reason: "other_package" });
check("Play's test notice", playAction({ packageName: PKG, testNotification: { version: "1.0" } }), { kind: "test" });
check("a renewal",
  playAction({ packageName: PKG, subscriptionNotification: { notificationType: 2, purchaseToken: "tok", subscriptionId: "strategy_game_sub_500_monthly" } }),
  { kind: "subscription", purchaseToken: "tok", notificationType: 2 });
check("a cancellation that names no product (as after a switch to a lower plan)",
  playAction({ packageName: PKG, subscriptionNotification: { version: "1.0", notificationType: 3, purchaseToken: "tok" } }),
  { kind: "subscription", purchaseToken: "tok", notificationType: 3 });
check("a subscription notice without a token",
  playAction({ packageName: PKG, subscriptionNotification: { notificationType: 3, subscriptionId: "strategy_game_sub_500_monthly" } }),
  { kind: "ignore", reason: "incomplete" });
check("a refund (voided purchase)",
  playAction({ packageName: PKG, voidedPurchaseNotification: { purchaseToken: "tok2", orderId: "GPA.1", productType: 2 } }),
  { kind: "voided", purchaseToken: "tok2", orderId: "GPA.1" });
check("a voided notice without a token",
  playAction({ packageName: PKG, voidedPurchaseNotification: { orderId: "GPA.1" } }),
  { kind: "ignore", reason: "incomplete" });
check("a one-time product notice (not asked for)",
  playAction({ packageName: PKG, oneTimeProductNotification: { notificationType: 1, purchaseToken: "t", sku: "x" } }),
  { kind: "ignore", reason: "not_handled" });

console.log("\nwhich plan a subscription is on (switch to a lower plan, D1)\n");
const plan = (...items) => currentPlanItem(items)?.productId;
const ends = (productId, expiryTime) => ({ productId, expiryTime });
check("one plan", plan(ends("general", "2027-01-12T08:31:52Z")), "general");
check("before the next renewal: the current plan", plan(
  { ...ends("general", "2027-01-12T08:31:52Z"), deferredItemReplacement: { productId: "commander" } },
  { productId: "commander" }), "general");
check("the same, the lower plan listed first", plan(
  { productId: "commander" }, ends("general", "2027-01-12T08:31:52Z")), "general");
check("after the renewal: the lower plan", plan(
  ends("general", "2027-01-12T08:31:52Z"), ends("commander", "2027-02-12T08:31:52.123456789Z")), "commander");
check("a payment still pending, no end date yet", plan({ productId: "general" }), "general");
check("no plan in Play's answer", plan(), undefined);

console.log("\ntickets after a refunded pack (D2)\n");
check("10 of 25 taken back", ticketsAfterRefund(25, 10), 15);
check("never below 0", ticketsAfterRefund(4, 10), 0);
check("a missing count counts as 0", ticketsAfterRefund(undefined, 10), 0);
check("a bad grant takes nothing", ticketsAfterRefund(7, -3), 7);

if (fail) {
  console.log(`\n${fail} check(s) failed.`);
  process.exit(1);
}
console.log("\nAll Play notice checks passed.");
