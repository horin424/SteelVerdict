import * as admin from "firebase-admin";
import { onMessagePublished } from "firebase-functions/v2/pubsub";
import { productFor } from "./products";
import { ANDROID_PACKAGE_NAME, StoreRefusal, androidLedgerId, verifyGooglePlay } from "./stores";
import { recomputeEntitlement } from "./ledger";

/**
 * Google Play's real-time developer notifications (A5c, design 05 §4.6).
 *
 * Play publishes to the Pub/Sub topic `play-billing` (Play Console → Monetization
 * setup), content "Subscriptions and voided purchases only". A notice only says
 * that something changed, so a subscription notice re-reads the subscription from
 * Play and recomputes the tier ("re-read and recompute": a missed or repeated
 * notice can't leave a wrong tier behind).
 *
 * - Subscription notice: update the ledger row of that purchase token, mark the
 *   plan it replaced, recompute the holder's tier. The notice names the purchase,
 *   not always the plan; which plan runs now comes from Play's answer. A token
 *   with no claimed row is left alone: the app claims it with validatePurchase at
 *   its next start.
 * - Voided purchase (refund or chargeback): mark the row refunded; a ticket pack
 *   takes its tickets back, down to 0 (decision D2); the scenario pack is locked
 *   again; a subscription recomputes the tier. A second notice changes nothing.
 * - Test notice: logged.
 *
 * Errors that may pass (Play outage, access not yet given) are thrown, so Pub/Sub
 * delivers the notice again; a purchase Play doesn't know is logged and dropped.
 */
const PURCHASES = "purchases";
const USERS = "users";

export type PlayAction =
  | { kind: "ignore"; reason: string }
  | { kind: "test" }
  | { kind: "subscription"; purchaseToken: string; notificationType: number }
  | { kind: "voided"; purchaseToken: string; orderId?: string };

/** What a notice asks for. Pure, so it can be checked offline. */
export function playAction(n: unknown, packageName: string = ANDROID_PACKAGE_NAME): PlayAction {
  if (!n || typeof n !== "object") return { kind: "ignore", reason: "not_json" };
  const msg = n as Record<string, unknown>;
  if (msg.packageName !== packageName) return { kind: "ignore", reason: "other_package" };
  if (msg.testNotification) return { kind: "test" };
  const sub = msg.subscriptionNotification as Record<string, unknown> | undefined;
  if (sub) {
    const purchaseToken = String(sub.purchaseToken ?? "");
    if (!purchaseToken) return { kind: "ignore", reason: "incomplete" };
    return { kind: "subscription", purchaseToken, notificationType: Number(sub.notificationType ?? 0) };
  }
  const voided = msg.voidedPurchaseNotification as Record<string, unknown> | undefined;
  if (voided) {
    const purchaseToken = String(voided.purchaseToken ?? "");
    if (!purchaseToken) return { kind: "ignore", reason: "incomplete" };
    const orderId = voided.orderId ? String(voided.orderId) : undefined;
    return { kind: "voided", purchaseToken, ...(orderId ? { orderId } : {}) };
  }
  // One-time product notices are not asked for (the app claims those itself).
  return { kind: "ignore", reason: "not_handled" };
}

/** Decision D2: a refunded ticket pack takes its tickets back, never below 0. */
export function ticketsAfterRefund(current: number, granted: number): number {
  const c = Number.isFinite(current) ? current : 0;
  const g = Number.isFinite(granted) ? granted : 0;
  return Math.max(0, c - Math.max(0, g));
}

// The region is set on purpose: firebase-tools 15 puts a Pub/Sub function without one in us-east1, and every other
// function of this project runs in us-central1.
export const playNotifications = onMessagePublished({ topic: "play-billing", region: "us-central1", retry: true }, async (event) => {
  let body: unknown;
  try {
    body = event.data.message.json;
  } catch {
    body = undefined;
  }
  const action = playAction(body);
  switch (action.kind) {
  case "ignore":
    console.log(`playNotifications: ignored (${action.reason})`);
    return;
  case "test":
    console.log("playNotifications: test notification received");
    return;
  case "subscription":
    await onSubscriptionNotice(action);
    return;
  case "voided":
    await onVoidedPurchase(action);
    return;
  }
});

async function onSubscriptionNotice(a: Extract<PlayAction, { kind: "subscription" }>): Promise<void> {
  const db = admin.firestore();
  const rowRef = db.collection(PURCHASES).doc(androidLedgerId(a.purchaseToken));
  const before = (await rowRef.get()).data();
  const uid = before?.uid as string | undefined;
  if (!uid) {
    console.log(`playNotifications: type ${a.notificationType}, no claimed purchase yet; the app claims it`);
    return;
  }
  const productId = String(before?.productId);
  const product = productFor(productId);
  if (!product || product.kind !== "subscription") {
    console.warn(`playNotifications: unknown subscription ${productId}`);
    return;
  }

  let verified;
  try {
    verified = await verifyGooglePlay(productId, product, a.purchaseToken);
  } catch (err) {
    if (err instanceof StoreRefusal) {
      console.warn(`playNotifications: ${uid}: Play refused the token (${err.reason})`);
      return;
    }
    throw err;
  }

  const now = Date.now();
  await db.runTransaction(async (tx) => {
    const linkedRef = verified.linkedPurchaseToken
      ? db.collection(PURCHASES).doc(androidLedgerId(verified.linkedPurchaseToken))
      : undefined;
    const [rowSnap, linkedSnap] = await Promise.all([tx.get(rowRef), linkedRef ? tx.get(linkedRef) : Promise.resolve(undefined)]);
    // Moved to another account meanwhile: that claim already wrote the row.
    if (rowSnap.data()?.uid !== uid) return;
    tx.update(rowRef, withoutUndefined({
      productId: verified.productId || productId,
      state: verified.state,
      expiresAt: verified.expiresAt,
      orderId: verified.orderId,
      linkedPurchaseToken: verified.linkedPurchaseToken,
      lastNotificationType: a.notificationType,
      updatedAt: now,
    }));
    const linked = linkedSnap?.data();
    // A refunded purchase stays marked refunded.
    if (linked?.uid === uid && linked.state !== "replaced" && linked.state !== "refunded") {
      tx.update(linkedRef!, { state: "replaced", updatedAt: now });
    }
  });
  const tier = await recomputeEntitlement(uid);
  console.log(`playNotifications: type ${a.notificationType}: ${uid} ${verified.state}, tier ${tier}`);
}

async function onVoidedPurchase(a: Extract<PlayAction, { kind: "voided" }>): Promise<void> {
  const db = admin.firestore();
  const rowRef = db.collection(PURCHASES).doc(androidLedgerId(a.purchaseToken));
  const now = Date.now();
  const outcome = await db.runTransaction(async (tx) => {
    const rowSnap = await tx.get(rowRef);
    if (!rowSnap.exists) return { done: "no_row" as const };
    const row = rowSnap.data()!;
    if (row.state === "refunded") return { done: "already" as const };
    const uid = row.uid as string | undefined;
    const userRef = uid ? db.collection(USERS).doc(uid) : undefined;
    const userSnap = userRef ? await tx.get(userRef) : undefined;

    tx.update(rowRef, withoutUndefined({ state: "refunded", refundedAt: now, voidedOrderId: a.orderId, updatedAt: now }));
    if (userRef && userSnap?.exists) {
      if (row.kind === "consumable") {
        const granted = Number(row.ticketsGranted ?? (productFor(String(row.productId)) as { tickets?: number } | undefined)?.tickets ?? 0);
        tx.update(userRef, { ticketCount: ticketsAfterRefund(Number(userSnap.get("ticketCount") ?? 0), granted) });
      } else if (row.kind === "non_consumable") {
        tx.update(userRef, { scenarioPack1Unlocked: false });
      }
    }
    return { done: "refunded" as const, uid, kind: row.kind as string };
  });

  if (outcome.done !== "refunded") {
    console.log(`playNotifications: voided purchase, ${outcome.done === "no_row" ? "no ledger row" : "already refunded"}`);
    return;
  }
  if (outcome.kind === "subscription" && outcome.uid) await recomputeEntitlement(outcome.uid);
  console.log(`playNotifications: voided ${outcome.kind} of ${outcome.uid ?? "nobody"} marked refunded`);
}

function withoutUndefined<T extends Record<string, unknown>>(o: T): Partial<T> {
  return Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined)) as Partial<T>;
}
