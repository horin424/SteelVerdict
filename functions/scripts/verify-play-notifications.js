/**
 * Offline verification of Google Play's notices (playNotifications, A5c): which
 * notice asks for what, and how many tickets a refunded pack leaves (D2). The
 * Firestore side (row updates, the tier, the refund itself) is in
 * verify-purchases.js, against the emulators.
 *
 * Run: npm run verify:playnotif
 */
const { playAction, ticketsAfterRefund } = require("../lib/purchase/playNotifications");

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
  { kind: "subscription", purchaseToken: "tok", productId: "strategy_game_sub_500_monthly", notificationType: 2 });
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
