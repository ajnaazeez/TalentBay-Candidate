import * as crypto from "crypto";
import * as admin from "firebase-admin";
import { HttpsError } from "firebase-functions/v2/https";
import { toMillis } from "./entitlement";

export const DEFAULT_RAZORPAY_KEY_ID = "rzp_live_TdPCKnpedQNEW6";

export interface RazorpayPlanConfig {
  readonly id: string;
  readonly name: string;
  readonly price: number;
  readonly amountPaise: number;
  readonly durationDays: number;
}

/**
 * Reads Razorpay API credentials from environment / Secret Manager.
 * Never throws or exposes the secret in responses or logs.
 */
export function getRazorpayCredentials(): { keyId: string; keySecret: string } {
  const keyId = (process.env.RAZORPAY_KEY_ID || DEFAULT_RAZORPAY_KEY_ID).trim();
  const keySecret = (process.env.RAZORPAY_KEY_SECRET || "").trim();
  if (!keySecret) {
    throw new HttpsError(
      "failed-precondition",
      "RAZORPAY_KEY_SECRET is not configured."
    );
  }
  return { keyId, keySecret };
}

/**
 * Generates Basic auth header for Razorpay REST API requests.
 */
export function buildRazorpayAuthHeader(keyId: string, keySecret: string): string {
  return "Basic " + Buffer.from(`${keyId}:${keySecret}`).toString("base64");
}

/**
 * Computes HMAC-SHA256 checkout signature for `order_id|payment_id`.
 */
export function computeRazorpaySignature(
  orderId: string,
  paymentId: string,
  keySecret: string
): string {
  return crypto
    .createHmac("sha256", keySecret)
    .update(`${orderId}|${paymentId}`)
    .digest("hex");
}

/**
 * Performs constant-time verification of a Razorpay checkout signature.
 */
export function verifyRazorpaySignature(
  orderId: string,
  paymentId: string,
  signature: string,
  keySecret: string
): boolean {
  const cleanOrderId = (orderId || "").trim();
  const cleanPaymentId = (paymentId || "").trim();
  const cleanSig = (signature || "").trim();
  if (!cleanOrderId || !cleanPaymentId || !cleanSig || !keySecret) {
    return false;
  }

  const expected = computeRazorpaySignature(cleanOrderId, cleanPaymentId, keySecret);
  if (cleanSig.length !== expected.length) {
    return false;
  }

  return crypto.timingSafeEqual(
    Buffer.from(cleanSig, "utf8"),
    Buffer.from(expected, "utf8")
  );
}

/**
 * Computes the renewed subscription expiry date by stacking `durationDays` on top
 * of an existing active paid subscription expiry, while ignoring discontinued trials.
 */
export function computeStackedExpiryDate(params: {
  now: Date;
  durationDays: number;
  existingProfileData?: Record<string, unknown> | null;
  allowPaidIntroTrial?: boolean;
}): Date {
  const { now, durationDays, existingProfileData, allowPaidIntroTrial = false } = params;
  const nowMs = now.getTime();
  let baseMs = nowMs;

  if (existingProfileData) {
    const existingPlanId = String(existingProfileData.subscriptionPlanId || "")
      .trim()
      .toLowerCase();
    const existingStatus = String(existingProfileData.subscriptionStatus || "")
      .trim()
      .toLowerCase();
    const isDiscontinuedTrial =
      existingPlanId === "7_days_trial" ||
      existingPlanId === "free_trial_7d" ||
      (!allowPaidIntroTrial && existingStatus === "trial");

    if (!isDiscontinuedTrial) {
      const existingExpiryMs = Math.max(
        toMillis(existingProfileData.subscriptionExpiryDate),
        toMillis(existingProfileData.subscriptionExpiry)
      );
      if (existingExpiryMs > baseMs) {
        baseMs = existingExpiryMs;
      }
    }
  }

  return new Date(baseMs + durationDays * 24 * 60 * 60 * 1000);
}

/**
 * Resolves the subscription plan using server-side transaction and Razorpay order/payment
 * records as the source of truth, falling back to clientPlanId only when absent.
 */
export function resolveAuthoritativePlan<T extends RazorpayPlanConfig>(params: {
  plans: readonly T[];
  txData?: Record<string, unknown> | null;
  gatewayOrder?: Record<string, any> | null;
  gatewayPayment?: Record<string, any> | null;
  clientPlanId?: string;
}): { plan: T; expectedAmountPaise: number; authoritativePlanId: string } {
  const { plans, txData, gatewayOrder, gatewayPayment, clientPlanId } = params;

  const serverPlanId = String(
    txData?.planId ||
      gatewayOrder?.notes?.planId ||
      gatewayPayment?.notes?.planId ||
      ""
  ).trim();
  const resolvedPlanId = serverPlanId || String(clientPlanId || "").trim();

  if (!resolvedPlanId) {
    throw new HttpsError("invalid-argument", "Plan ID is required.");
  }

  const plan = plans.find((item) => item.id === resolvedPlanId);
  if (!plan) {
    throw new HttpsError("not-found", `Invalid subscription plan: ${resolvedPlanId}`);
  }

  const txAmountPaise = txData?.amountPaise != null ? Number(txData.amountPaise) : null;
  if (
    txAmountPaise !== null &&
    (!Number.isFinite(txAmountPaise) || txAmountPaise !== plan.amountPaise)
  ) {
    throw new HttpsError(
      "invalid-argument",
      `Stored transaction amount mismatch for plan ${plan.id}.`
    );
  }

  return {
    plan,
    expectedAmountPaise: txAmountPaise ?? plan.amountPaise,
    authoritativePlanId: plan.id,
  };
}

function buildPaymentReceiptFields(params: {
  paymentId: string;
  orderId?: string | null;
  signature?: string | null;
  plan: RazorpayPlanConfig;
  payment: Record<string, any>;
  serverTime: FirebaseFirestore.FieldValue;
  expiryTimestamp: FirebaseFirestore.Timestamp;
  includeGatewayStatus?: boolean;
}): Record<string, unknown> {
  const {
    paymentId,
    orderId,
    signature,
    plan,
    payment,
    serverTime,
    expiryTimestamp,
    includeGatewayStatus = false,
  } = params;

  return {
    paymentId,
    orderId: orderId || null,
    signature: signature || null,
    planId: plan.id,
    planName: plan.name,
    amount: plan.price,
    amountPaise: plan.amountPaise,
    currency: "INR",
    durationDays: plan.durationDays,
    status: "success",
    method: payment.method || "razorpay",
    email: payment.email || null,
    contact: payment.contact || null,
    ...(includeGatewayStatus ? { gatewayStatus: payment.status || "captured" } : {}),
    createdAt: serverTime,
    verifiedAt: serverTime,
    expiryDate: expiryTimestamp,
  };
}

function extractExistingExpiryIso(
  existingPaymentData: Record<string, unknown> | undefined,
  existingProfileData: Record<string, unknown> | undefined
): { expiryMs: number; expiryIso: string } {
  const expiryMs =
    toMillis(existingPaymentData?.expiryDate) ||
    toMillis(existingProfileData?.subscriptionExpiryDate) ||
    toMillis(existingProfileData?.subscriptionExpiry);
  return {
    expiryMs,
    expiryIso: expiryMs > 0 ? new Date(expiryMs).toISOString() : "",
  };
}

/**
 * Atomically verifies idempotency, stacks onto active paid candidate expiry, and records
 * the candidate payment receipt, profile activation, user mirror, and transaction status.
 */
export async function activateCandidateSubscriptionTx(params: {
  db: FirebaseFirestore.Firestore;
  uid: string;
  plan: RazorpayPlanConfig;
  payment: Record<string, any>;
  orderId?: string | null;
  signature?: string | null;
  now?: Date;
}): Promise<{ expiryDate: string; alreadyProcessed: boolean }> {
  const { db, uid, plan, payment, orderId, signature, now = new Date() } = params;
  const paymentId = String(payment.id);
  const cleanOrderId = (orderId || "").trim();

  const paymentDocRef = db
    .collection("candidates")
    .doc(uid)
    .collection("payments")
    .doc(paymentId);
  const candidateRef = db.collection("candidates").doc(uid);
  const userRef = db.collection("users").doc(uid);
  const txRef = cleanOrderId ? db.collection("payment_transactions").doc(cleanOrderId) : null;

  return db.runTransaction(async (tx) => {
    const existingPaymentSnap = await tx.get(paymentDocRef);
    const candidateSnap = await tx.get(candidateRef);

    const existingPaymentData = existingPaymentSnap.exists
      ? (existingPaymentSnap.data() as Record<string, unknown>)
      : undefined;
    const candidateData = candidateSnap.exists
      ? (candidateSnap.data() as Record<string, unknown>)
      : undefined;

    const serverTime = admin.firestore.FieldValue.serverTimestamp();

    if (existingPaymentSnap.exists && existingPaymentData?.status === "success") {
      const { expiryMs, expiryIso } = extractExistingExpiryIso(existingPaymentData, candidateData);
      if (txRef) {
        tx.set(
          txRef,
          {
            status: "captured",
            paymentId,
            outcome: "subscribed",
            uid,
            planId: plan.id,
            updatedAt: serverTime,
            ...(expiryMs > 0
              ? { subscriptionExpiry: admin.firestore.Timestamp.fromMillis(expiryMs) }
              : {}),
          },
          { merge: true }
        );
      }
      return { expiryDate: expiryIso, alreadyProcessed: true };
    }

    const expiryDate = computeStackedExpiryDate({
      now,
      durationDays: plan.durationDays,
      existingProfileData: candidateData,
      allowPaidIntroTrial: false,
    });
    const expiryTimestamp = admin.firestore.Timestamp.fromDate(expiryDate);

    tx.set(
      paymentDocRef,
      buildPaymentReceiptFields({
        paymentId,
        orderId: cleanOrderId || null,
        signature,
        plan,
        payment,
        serverTime,
        expiryTimestamp,
        includeGatewayStatus: true,
      }),
      { merge: true }
    );

    const candidateUpdate: Record<string, unknown> = {
      isPremium: true,
      subscriptionStatus: "active",
      subscriptionExpiryDate: expiryDate.toISOString(),
      subscriptionPlanId: plan.id,
      razorpaySubscriptionId: paymentId,
      razorpayPaymentId: paymentId,
      razorpayOrderId: cleanOrderId || null,
      lastUpdated: now.toISOString(),
    };
    if (plan.id === "7_days_trial") {
      candidateUpdate.hasUsedTrial = true;
    }
    tx.set(candidateRef, candidateUpdate, { merge: true });

    tx.set(
      userRef,
      {
        isPremium: true,
        subscriptionPlanId: plan.id,
        subscriptionExpiry: expiryTimestamp,
        updatedAt: serverTime,
      },
      { merge: true }
    );

    if (txRef) {
      tx.set(
        txRef,
        {
          status: "captured",
          paymentId,
          outcome: "subscribed",
          uid,
          planId: plan.id,
          updatedAt: serverTime,
          subscriptionExpiry: expiryTimestamp,
        },
        { merge: true }
      );
    }

    return { expiryDate: expiryDate.toISOString(), alreadyProcessed: false };
  });
}

/**
 * Atomically verifies idempotency, stacks onto active paid recruiter expiry, and records
 * the recruiter payment receipt, profile activation, and user mirror.
 */
export async function activateRecruiterSubscriptionTx(params: {
  db: FirebaseFirestore.Firestore;
  uid: string;
  plan: RazorpayPlanConfig;
  payment: Record<string, any>;
  orderId?: string | null;
  signature?: string | null;
  now?: Date;
}): Promise<{ expiryDate: string; alreadyProcessed: boolean }> {
  const { db, uid, plan, payment, orderId, signature, now = new Date() } = params;
  const paymentId = String(payment.id);
  const cleanOrderId = (orderId || payment.order_id || "").toString().trim();

  const paymentDocRef = db
    .collection("recruiters")
    .doc(uid)
    .collection("payments")
    .doc(paymentId);
  const recruiterRef = db.collection("recruiters").doc(uid);
  const userRef = db.collection("users").doc(uid);
  const txRef = cleanOrderId ? db.collection("payment_transactions").doc(cleanOrderId) : null;

  return db.runTransaction(async (tx) => {
    const existingPaymentSnap = await tx.get(paymentDocRef);
    const recruiterSnap = await tx.get(recruiterRef);

    const existingPaymentData = existingPaymentSnap.exists
      ? (existingPaymentSnap.data() as Record<string, unknown>)
      : undefined;
    const recruiterData = recruiterSnap.exists
      ? (recruiterSnap.data() as Record<string, unknown>)
      : undefined;

    const serverTime = admin.firestore.FieldValue.serverTimestamp();

    if (existingPaymentSnap.exists && existingPaymentData?.status === "success") {
      const { expiryMs, expiryIso } = extractExistingExpiryIso(existingPaymentData, recruiterData);
      if (txRef) {
        tx.set(
          txRef,
          {
            status: "captured",
            paymentId,
            outcome: "subscribed",
            uid,
            planId: plan.id,
            updatedAt: serverTime,
            ...(expiryMs > 0
              ? { subscriptionExpiry: admin.firestore.Timestamp.fromMillis(expiryMs) }
              : {}),
          },
          { merge: true }
        );
      }
      return { expiryDate: expiryIso, alreadyProcessed: true };
    }

    const expiryDate = computeStackedExpiryDate({
      now,
      durationDays: plan.durationDays,
      existingProfileData: recruiterData,
      allowPaidIntroTrial: true,
    });
    const expiryTimestamp = admin.firestore.Timestamp.fromDate(expiryDate);

    tx.set(
      paymentDocRef,
      buildPaymentReceiptFields({
        paymentId,
        orderId: cleanOrderId || null,
        signature,
        plan,
        payment,
        serverTime,
        expiryTimestamp,
        includeGatewayStatus: false,
      }),
      { merge: true }
    );

    tx.set(
      recruiterRef,
      {
        isSubscribed: true,
        subscriptionPlanId: plan.id,
        subscriptionTier: plan.id,
        subscriptionExpiry: expiryTimestamp,
        subscriptionStartDate: serverTime,
        subscriptionDate: serverTime,
        isSubscriptionCancelled: false,
        razorpaySubscriptionId: paymentId,
        paymentId,
        razorpayPaymentId: paymentId,
        razorpayOrderId: cleanOrderId || null,
        paymentRef: paymentId,
        subscriptionAmount: plan.price,
        subscriptionAmountPaise: plan.amountPaise,
        updatedAt: serverTime,
        lastPayment: {
          paymentId,
          orderId: cleanOrderId || null,
          planId: plan.id,
          planName: plan.name,
          amount: plan.price,
          amountPaise: plan.amountPaise,
          currency: "INR",
          durationDays: plan.durationDays,
          status: "success",
          verifiedAt: serverTime,
          expiryDate: expiryTimestamp,
        },
      },
      { merge: true }
    );

    tx.set(
      userRef,
      {
        isSubscribed: true,
        subscriptionPlanId: plan.id,
        subscriptionExpiry: expiryTimestamp,
        updatedAt: serverTime,
      },
      { merge: true }
    );

    if (txRef) {
      tx.set(
        txRef,
        {
          status: "captured",
          paymentId,
          outcome: "subscribed",
          uid,
          planId: plan.id,
          updatedAt: serverTime,
          subscriptionExpiry: expiryTimestamp,
        },
        { merge: true }
      );
    }

    return { expiryDate: expiryDate.toISOString(), alreadyProcessed: false };
  });
}

export interface ReconcileTxCandidateDoc {
  id: string;
  data: () => Record<string, any>;
}

/**
 * Sorts a user's payment transactions newest-first (by updatedAt/createdAt) and filters
 * up to `maxCount` unsettled transactions for reconciliation without needing composite indexes.
 */
export function selectTransactionsForReconciliation<T extends ReconcileTxCandidateDoc>(
  docs: readonly T[],
  maxCount = 15
): T[] {
  const unsettled = docs.filter((doc) => {
    const d = doc.data() || {};
    const status = d.status;
    const outcome = d.outcome;
    if (status === "captured" && outcome === "subscribed") return false;
    if (status === "failed" || status === "refunded") return false;
    return true;
  });

  unsettled.sort((a, b) => {
    const aData = a.data() || {};
    const bData = b.data() || {};
    const aTime = Math.max(toMillis(aData.updatedAt), toMillis(aData.createdAt));
    const bTime = Math.max(toMillis(bData.updatedAt), toMillis(bData.createdAt));
    return bTime - aTime;
  });

  return unsettled.slice(0, maxCount);
}

/**
 * Runs reconciliation across a user's unsettled transactions, preserving activation messaging
 * whenever at least one payment activated the subscription.
 */
export async function reconcileUserPaymentTransactions<T extends ReconcileTxCandidateDoc>(params: {
  docs: readonly T[];
  settleOrder: (doc: T) => Promise<Record<string, unknown>>;
  maxCount?: number;
  onError?: (docId: string, err: unknown) => void;
}): Promise<{
  success: true;
  subscriptionActivated: boolean;
  needsAttention: boolean;
  message: string;
}> {
  const { docs, settleOrder, maxCount = 15, onError } = params;
  const candidates = selectTransactionsForReconciliation(docs, maxCount);

  let subscriptionActivated = false;
  let needsAttention = false;
  let activatedMessage = "";
  let attentionMessage = "";

  for (const doc of candidates) {
    try {
      const result = await settleOrder(doc);
      if (result.subscriptionActive === true) {
        subscriptionActivated = true;
        if (!activatedMessage && result.message) {
          activatedMessage = String(result.message);
        }
      } else if (result.outcome === "refund_pending" || result.outcome === "pending") {
        needsAttention = true;
        if (!attentionMessage && result.message) {
          attentionMessage = String(result.message);
        }
      }
    } catch (err) {
      onError?.(doc.id, err);
    }
  }

  return {
    success: true,
    subscriptionActivated,
    needsAttention,
    message: subscriptionActivated ? activatedMessage : attentionMessage,
  };
}
