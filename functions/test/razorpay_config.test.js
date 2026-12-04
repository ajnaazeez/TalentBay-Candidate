const { test, describe } = require("node:test");
const assert = require("node:assert/strict");

const {
  createRazorpayOrder,
  verifyRazorpayPayment,
  confirmRazorpayPayment,
  reconcileMyPayments,
} = require("../lib/index.js");

const {
  DEFAULT_RAZORPAY_KEY_ID,
  getRazorpayCredentials,
  buildRazorpayAuthHeader,
  computeRazorpaySignature,
  verifyRazorpaySignature,
  computeStackedExpiryDate,
  resolveAuthoritativePlan,
  activateCandidateSubscriptionTx,
  activateRecruiterSubscriptionTx,
  selectTransactionsForReconciliation,
  reconcileUserPaymentTransactions,
} = require("../lib/razorpay_helpers.js");

const TEST_PLANS = [
  { id: "7_days_trial", name: "7 Days Trial", price: 1, amountPaise: 100, durationDays: 7 },
  { id: "1_month", name: "1 Month", price: 399, amountPaise: 39900, durationDays: 30 },
  { id: "3_months", name: "3 Months", price: 569, amountPaise: 56900, durationDays: 90 },
  { id: "6_months", name: "6 Months", price: 1079, amountPaise: 107900, durationDays: 180 },
  { id: "trial_90_days_1_rupee", name: "Trial (90 Days)", price: 1, amountPaise: 100, durationDays: 90 },
  { id: "monthly_1499", name: "Monthly Plan", price: 1499, amountPaise: 149900, durationDays: 30 },
];

class MockRazorpayFirestore {
  constructor() {
    this.storage = new Map();
    this._txChain = Promise.resolve();
  }

  _clean(p) {
    return p.replace(/^\/+|\/+$/g, "");
  }

  doc(docPath) {
    const cleanPath = this._clean(docPath);
    const self = this;
    return {
      path: cleanPath,
      id: cleanPath.split("/").pop(),
      collection: (sub) => self.collection(`${cleanPath}/${sub}`),
    };
  }

  collection(collPath) {
    const cleanColl = this._clean(collPath);
    return {
      path: cleanColl,
      doc: (id) => this.doc(`${cleanColl}/${id}`),
    };
  }

  _getDoc(path) {
    const clean = this._clean(path);
    const exists = this.storage.has(clean);
    const data = exists ? { ...this.storage.get(clean) } : undefined;
    return {
      exists,
      id: clean.split("/").pop(),
      data: () => (data ? { ...data } : undefined),
    };
  }

  _setDoc(path, data, options = {}) {
    const clean = this._clean(path);
    const prev = this.storage.get(clean) || {};
    this.storage.set(clean, options.merge ? { ...prev, ...data } : { ...data });
  }

  async runTransaction(fn) {
    // Serialize simulated transactions to model Firestore serializability while enforcing read-before-write
    const prev = this._txChain;
    let release;
    this._txChain = new Promise((res) => {
      release = res;
    });
    await prev;
    try {
      let wrote = false;
      const staged = [];
      const tx = {
        get: async (ref) => {
          if (wrote) {
            throw new Error("Firestore transaction violation: read performed after write.");
          }
          await Promise.resolve();
          return this._getDoc(ref.path);
        },
        set: (ref, data, options) => {
          wrote = true;
          staged.push(() => this._setDoc(ref.path, data, options));
        },
      };
      const result = await fn(tx);
      for (const apply of staged) apply();
      return result;
    } finally {
      release();
    }
  }
}

describe("Razorpay Backend Configuration & Signature Verification Tests", () => {
  test("All Razorpay Cloud Functions bind RAZORPAY_KEY_SECRET from Secret Manager", () => {
    const fns = [
      { name: "createRazorpayOrder", fn: createRazorpayOrder },
      { name: "verifyRazorpayPayment", fn: verifyRazorpayPayment },
      { name: "confirmRazorpayPayment", fn: confirmRazorpayPayment },
      { name: "reconcileMyPayments", fn: reconcileMyPayments },
    ];

    for (const { name, fn } of fns) {
      assert.equal(typeof fn, "function", `${name} must be exported`);
      const endpoint = fn.__endpoint;
      assert.ok(endpoint, `${name} must expose __endpoint metadata`);
      assert.equal(endpoint.platform, "gcfv2", `${name} must use v2`);
      assert.equal(endpoint.region?.[0] || "us-central1", "us-central1");
      assert.deepEqual(
        endpoint.secretEnvironmentVariables,
        [{ key: "RAZORPAY_KEY_SECRET" }],
        `${name} must bind RAZORPAY_KEY_SECRET`
      );
    }
  });

  test("getRazorpayCredentials() resolves default live Key ID and throws if secret missing", () => {
    const prevKeyId = process.env.RAZORPAY_KEY_ID;
    const prevSecret = process.env.RAZORPAY_KEY_SECRET;
    try {
      delete process.env.RAZORPAY_KEY_ID;
      delete process.env.RAZORPAY_KEY_SECRET;
      assert.throws(() => getRazorpayCredentials(), /RAZORPAY_KEY_SECRET is not configured/);

      process.env.RAZORPAY_KEY_SECRET = "dummy_test_secret_value";
      const creds = getRazorpayCredentials();
      assert.equal(creds.keyId, DEFAULT_RAZORPAY_KEY_ID);
      assert.equal(creds.keyId, "rzp_live_TdPCKnpedQNEW6");
      assert.equal(creds.keySecret, "dummy_test_secret_value");
    } finally {
      if (prevKeyId === undefined) delete process.env.RAZORPAY_KEY_ID;
      else process.env.RAZORPAY_KEY_ID = prevKeyId;
      if (prevSecret === undefined) delete process.env.RAZORPAY_KEY_SECRET;
      else process.env.RAZORPAY_KEY_SECRET = prevSecret;
    }
  });

  test("buildRazorpayAuthHeader() formats valid HTTP Basic authentication", () => {
    const header = buildRazorpayAuthHeader("rzp_live_example", "secret_example");
    assert.ok(header.startsWith("Basic "));
    const decoded = Buffer.from(header.slice("Basic ".length), "base64").toString("utf8");
    assert.equal(decoded, "rzp_live_example:secret_example");
  });

  test("verifyRazorpaySignature() validates genuine HMAC-SHA256 signatures and rejects invalid ones", () => {
    const secret = "unit_test_secret_key";
    const orderId = "order_Test123456";
    const paymentId = "pay_Test987654";
    const validSig = computeRazorpaySignature(orderId, paymentId, secret);

    assert.equal(verifyRazorpaySignature(orderId, paymentId, validSig, secret), true);
    assert.equal(verifyRazorpaySignature(orderId, paymentId, validSig.replace(/.$/, validSig.endsWith("0") ? "1" : "0"), secret), false);
    assert.equal(verifyRazorpaySignature("order_Other", paymentId, validSig, secret), false);
    assert.equal(verifyRazorpaySignature(orderId, "pay_Other", validSig, secret), false);
    assert.equal(verifyRazorpaySignature(orderId, paymentId, "short", secret), false);
    assert.equal(verifyRazorpaySignature("", paymentId, validSig, secret), false);
    assert.equal(verifyRazorpaySignature(orderId, paymentId, validSig, ""), false);
  });

  test("computeStackedExpiryDate() stacks active and cancelled paid plans while ignoring discontinued trials", () => {
    const now = new Date("2026-12-01T00:00:00.000Z");
    const dayMs = 24 * 60 * 60 * 1000;

    // 1. Active paid candidate with 10 days remaining renewing 1_month (30 days) -> 40 days
    const activeExpiry = new Date(now.getTime() + 10 * dayMs).toISOString();
    const stackedActive = computeStackedExpiryDate({
      now,
      durationDays: 30,
      existingProfileData: {
        subscriptionPlanId: "1_month",
        subscriptionStatus: "active",
        subscriptionExpiryDate: activeExpiry,
      },
    });
    assert.equal(stackedActive.getTime(), now.getTime() + 40 * dayMs);

    // 2. Cancelled paid candidate with 5 days remaining renewing 1_month -> 35 days
    const cancelledExpiry = new Date(now.getTime() + 5 * dayMs).toISOString();
    const stackedCancelled = computeStackedExpiryDate({
      now,
      durationDays: 30,
      existingProfileData: {
        subscriptionPlanId: "3_months",
        subscriptionStatus: "cancelled",
        subscriptionExpiryDate: cancelledExpiry,
      },
    });
    assert.equal(stackedCancelled.getTime(), now.getTime() + 35 * dayMs);

    // 3. Expired paid candidate (-5 days) -> now + 30 days
    const expiredExpiry = new Date(now.getTime() - 5 * dayMs).toISOString();
    const freshAfterExpiry = computeStackedExpiryDate({
      now,
      durationDays: 30,
      existingProfileData: {
        subscriptionPlanId: "1_month",
        subscriptionStatus: "expired",
        subscriptionExpiryDate: expiredExpiry,
      },
    });
    assert.equal(freshAfterExpiry.getTime(), now.getTime() + 30 * dayMs);

    // 4. Discontinued trial (7_days_trial / free_trial_7d / status trial) with future expiry must NOT contribute days
    for (const trialProfile of [
      { subscriptionPlanId: "7_days_trial", subscriptionStatus: "active", subscriptionExpiryDate: activeExpiry },
      { subscriptionPlanId: "free_trial_7d", subscriptionStatus: "trial", subscriptionExpiryDate: activeExpiry },
      { subscriptionPlanId: "", subscriptionStatus: "trial", subscriptionExpiryDate: activeExpiry },
    ]) {
      const noTrialStack = computeStackedExpiryDate({
        now,
        durationDays: 30,
        existingProfileData: trialProfile,
      });
      assert.equal(noTrialStack.getTime(), now.getTime() + 30 * dayMs);
    }

    // 5. Recruiter paid intro trial (allowPaidIntroTrial: true) stacks Timestamp expiry
    const recruiterStacked = computeStackedExpiryDate({
      now,
      durationDays: 30,
      allowPaidIntroTrial: true,
      existingProfileData: {
        subscriptionPlanId: "trial_90_days_1_rupee",
        subscriptionStatus: "active",
        subscriptionExpiry: { toMillis: () => now.getTime() + 12 * dayMs },
      },
    });
    assert.equal(recruiterStacked.getTime(), now.getTime() + 42 * dayMs);
  });

  test("activateCandidateSubscriptionTx() prevents double extension on concurrent duplicate calls and stacks renewals", async () => {
    const db = new MockRazorpayFirestore();
    const uid = "cand_concurrent_1";
    const now = new Date("2026-12-01T00:00:00.000Z");
    const dayMs = 24 * 60 * 60 * 1000;

    // Seed candidate with 10 active paid days left
    db._setDoc(`candidates/${uid}`, {
      isPremium: true,
      subscriptionStatus: "active",
      subscriptionPlanId: "1_month",
      subscriptionExpiryDate: new Date(now.getTime() + 10 * dayMs).toISOString(),
    });

    const plan = TEST_PLANS.find((p) => p.id === "1_month");
    const payment = { id: "pay_dup_123", status: "captured", method: "upi" };

    const [r1, r2] = await Promise.all([
      activateCandidateSubscriptionTx({ db, uid, plan, payment, orderId: "order_dup_123", now }),
      activateCandidateSubscriptionTx({ db, uid, plan, payment, orderId: "order_dup_123", now }),
    ]);

    const expectedExpiry = new Date(now.getTime() + 40 * dayMs).toISOString();
    assert.equal(r1.expiryDate, expectedExpiry);
    assert.equal(r2.expiryDate, expectedExpiry);
    assert.equal([r1.alreadyProcessed, r2.alreadyProcessed].filter(Boolean).length, 1);

    const candidateDoc = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidateDoc.subscriptionExpiryDate, expectedExpiry);
    assert.equal(candidateDoc.isPremium, true);
    assert.equal(candidateDoc.razorpayPaymentId, "pay_dup_123");

    const txDoc = db._getDoc("payment_transactions/order_dup_123").data();
    assert.equal(txDoc.status, "captured");
    assert.equal(txDoc.outcome, "subscribed");
  });

  test("activateRecruiterSubscriptionTx() preserves recruiter flow, stacks active expiry, and handles concurrent duplicates", async () => {
    const db = new MockRazorpayFirestore();
    const uid = "rec_concurrent_1";
    const now = new Date("2026-12-01T00:00:00.000Z");
    const dayMs = 24 * 60 * 60 * 1000;

    db._setDoc(`recruiters/${uid}`, {
      isSubscribed: true,
      subscriptionPlanId: "trial_90_days_1_rupee",
      subscriptionExpiry: { toMillis: () => now.getTime() + 15 * dayMs },
    });

    const plan = TEST_PLANS.find((p) => p.id === "monthly_1499");
    const payment = { id: "pay_rec_123", status: "captured", method: "card" };

    const [r1, r2] = await Promise.all([
      activateRecruiterSubscriptionTx({ db, uid, plan, payment, orderId: "order_rec_123", now }),
      activateRecruiterSubscriptionTx({ db, uid, plan, payment, orderId: "order_rec_123", now }),
    ]);

    const expectedExpiry = new Date(now.getTime() + 45 * dayMs).toISOString();
    assert.equal(r1.expiryDate, expectedExpiry);
    assert.equal(r2.expiryDate, expectedExpiry);
    assert.equal([r1.alreadyProcessed, r2.alreadyProcessed].filter(Boolean).length, 1);

    const recruiterDoc = db._getDoc(`recruiters/${uid}`).data();
    assert.equal(recruiterDoc.isSubscribed, true);
    assert.equal(recruiterDoc.subscriptionPlanId, "monthly_1499");
    assert.equal(recruiterDoc.isSubscriptionCancelled, false);
  });

  test("resolveAuthoritativePlan() prefers server payment_transactions and notes over clientPlanId", () => {
    // Wrong client planId overridden by payment_transactions
    const fromTx = resolveAuthoritativePlan({
      plans: TEST_PLANS,
      txData: { planId: "3_months", amountPaise: 56900 },
      gatewayPayment: { notes: { planId: "1_month" } },
      clientPlanId: "1_month",
    });
    assert.equal(fromTx.authoritativePlanId, "3_months");
    assert.equal(fromTx.expectedAmountPaise, 56900);

    // Gateway order/payment notes win over clientPlanId when txData is unavailable
    const fromNotes = resolveAuthoritativePlan({
      plans: TEST_PLANS,
      txData: null,
      gatewayPayment: { notes: { planId: "6_months" } },
      clientPlanId: "1_month",
    });
    assert.equal(fromNotes.authoritativePlanId, "6_months");
    assert.equal(fromNotes.expectedAmountPaise, 107900);

    // Stored amount mismatch rejects tampering/corruption
    assert.throws(
      () =>
        resolveAuthoritativePlan({
          plans: TEST_PLANS,
          txData: { planId: "3_months", amountPaise: 100 },
          clientPlanId: "1_month",
        }),
      /Stored transaction amount mismatch/
    );
  });

  test("selectTransactionsForReconciliation() & reconcileUserPaymentTransactions() prioritize newest unsettled and preserve activation message", async () => {
    const docs = [];
    // Add 18 older settled/failed records that previously could crowd out limit(15)
    for (let i = 1; i <= 18; i++) {
      docs.push({
        id: `order_old_settled_${String(i).padStart(2, "0")}`,
        data: () => ({ status: "captured", outcome: "subscribed", createdAt: 1000 + i }),
      });
    }
    // Add an older pending and a newer unsettled transaction beyond position 15
    docs.push({
      id: "order_older_pending",
      data: () => ({ status: "pending", outcome: "pending", createdAt: 2000, updatedAt: 2000 }),
    });
    docs.push({
      id: "order_newest_captured_unreconciled",
      data: () => ({ status: "created", createdAt: 5000, updatedAt: 5500 }),
    });

    const selected = selectTransactionsForReconciliation(docs, 15);
    assert.deepEqual(
      selected.map((d) => d.id),
      ["order_newest_captured_unreconciled", "order_older_pending"]
    );

    // Ensure activation message is NOT overwritten by subsequent pending row
    const summary = await reconcileUserPaymentTransactions({
      docs,
      settleOrder: async (doc) => {
        if (doc.id === "order_newest_captured_unreconciled") {
          return {
            subscriptionActive: true,
            outcome: "subscribed",
            message: "Payment confirmed. Your subscription is active.",
          };
        }
        return {
          subscriptionActive: false,
          outcome: "pending",
          message: "Your payment is still processing.",
        };
      },
    });

    assert.equal(summary.success, true);
    assert.equal(summary.subscriptionActivated, true);
    assert.equal(summary.needsAttention, true);
    assert.equal(summary.message, "Payment confirmed. Your subscription is active.");
  });
});
