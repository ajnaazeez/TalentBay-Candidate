const { test, describe, beforeEach, afterEach } = require("node:test");
const assert = require("node:assert/strict");

const {
  reserveAiRequest,
  acquireCareerReadinessReservationAndLock,
  recordCareerReadinessCacheHit,
} = require("../lib/ai_usage.js");
const {
  isMockPremiumAllowed,
  isMockPremiumActive,
  handleSetMockPremiumAccess,
} = require("../lib/mock_premium.js");
const { verifyCandidateEntitlement } = require("../lib/entitlement.js");

class MockFirestore {
  constructor() {
    this.storage = new Map();
  }

  _getKey(docPath) {
    return docPath.replace(/^\/+|\/+$/g, "");
  }

  doc(docPath) {
    const self = this;
    const cleanPath = this._getKey(docPath);
    return {
      path: cleanPath,
      id: cleanPath.split("/").pop(),
      collection: (subName) => self.collection(`${cleanPath}/${subName}`),
      get: async () => self._getDoc(cleanPath),
      set: async (data, options) => self._setDoc(cleanPath, data, options),
      update: async (data) => self._updateDoc(cleanPath, data),
    };
  }

  collection(collPath) {
    const self = this;
    const cleanColl = this._getKey(collPath);
    return {
      path: cleanColl,
      doc: (docId) => self.doc(`${cleanColl}/${docId}`),
    };
  }

  _getDoc(cleanPath) {
    const exists = this.storage.has(cleanPath);
    const data = exists ? { ...this.storage.get(cleanPath) } : undefined;
    return {
      exists,
      id: cleanPath.split("/").pop(),
      ref: this.doc(cleanPath),
      data: () => (data ? { ...data } : undefined),
    };
  }

  _setDoc(cleanPath, data, options = {}) {
    const current = this.storage.get(cleanPath) || {};
    let updated;
    if (options.merge) {
      updated = { ...current, ...data };
    } else {
      updated = { ...data };
    }
    this.storage.set(cleanPath, updated);
  }

  _updateDoc(cleanPath, data) {
    if (!this.storage.has(cleanPath)) {
      throw new Error(`Document ${cleanPath} does not exist to update.`);
    }
    const current = this.storage.get(cleanPath);
    const updated = { ...current, ...data };
    this.storage.set(cleanPath, updated);
  }

  async runTransaction(updateFunction) {
    const self = this;
    const pendingWrites = [];

    const transaction = {
      get: async (ref) => {
        const cleanPath = self._getKey(ref.path);
        return self._getDoc(cleanPath);
      },
      set: (ref, data, options = {}) => {
        const cleanPath = self._getKey(ref.path);
        pendingWrites.push(() => self._setDoc(cleanPath, data, options));
      },
      update: (ref, data) => {
        const cleanPath = self._getKey(ref.path);
        pendingWrites.push(() => self._updateDoc(cleanPath, data));
      },
      delete: (ref) => {
        const cleanPath = self._getKey(ref.path);
        pendingWrites.push(() => self.storage.delete(cleanPath));
      },
    };

    const result = await updateFunction(transaction);
    for (const writeOp of pendingWrites) {
      writeOp();
    }
    return result;
  }
}

describe("Premium-Only AI Access & Mock Premium Verification Tests", () => {
  let db;
  const testUid = "candidate_mock_tester_1";
  const validUuid1 = "11111111-1111-4111-8111-111111111111";
  const validUuid2 = "22222222-2222-4222-8222-222222222222";
  const validUuid3 = "33333333-3333-4333-8333-333333333333";
  const sigA = "abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890";

  const originalNodeEnv = process.env.NODE_ENV;
  const originalAllowMock = process.env.ALLOW_MOCK_PREMIUM;

  beforeEach(() => {
    db = new MockFirestore();
    delete process.env.ALLOW_MOCK_PREMIUM;
    process.env.NODE_ENV = "test";
  });

  afterEach(() => {
    process.env.NODE_ENV = originalNodeEnv;
    if (originalAllowMock !== undefined) {
      process.env.ALLOW_MOCK_PREMIUM = originalAllowMock;
    } else {
      delete process.env.ALLOW_MOCK_PREMIUM;
    }
  });

  test("1. Free candidate is strictly blocked from AI Skill Assessment", async () => {
    db._setDoc(`candidates/${testUid}`, {
      email: "candidate@regular.com",
      isPremium: false,
      subscriptionStatus: "none",
    });

    const res = await reserveAiRequest(db, {
      uid: testUid,
      requestId: validUuid1,
      feature: "assessment",
    });

    assert.equal(res.action, "UNAUTHORIZED");
    assert.match(res.message, /Premium Required/i);
    assert.match(res.message, /active Premium subscription/i);
  });

  test("2. Active 7-Day Trial candidate is strictly blocked from AI Skill Assessment", async () => {
    db._setDoc(`candidates/${testUid}`, {
      email: "candidate@regular.com",
      isPremium: true,
      subscriptionPlanId: "free_trial_7d",
      subscriptionStatus: "trial",
      trialExpiryDate: new Date(Date.now() + 5 * 86400000).toISOString(),
      trialAiUsageCount: 0,
    });

    const res = await reserveAiRequest(db, {
      uid: testUid,
      requestId: validUuid1,
      feature: "assessment",
    });

    assert.equal(res.action, "UNAUTHORIZED");
    assert.match(res.message, /Premium Required/i);
  });

  test("3. Free candidate is strictly blocked from Career Readiness", async () => {
    db._setDoc(`candidates/${testUid}`, {
      email: "candidate@regular.com",
      isPremium: false,
      subscriptionStatus: "none",
    });

    const res = await acquireCareerReadinessReservationAndLock(db, {
      uid: testUid,
      requestId: validUuid1,
      signature: sigA,
      forceRefresh: false,
    });

    assert.equal(res.action, "UNAUTHORIZED");
    assert.match(res.message, /Premium Required/i);
  });

  test("4. Active 7-Day Trial candidate is strictly blocked from Career Readiness", async () => {
    db._setDoc(`candidates/${testUid}`, {
      email: "candidate@regular.com",
      isPremium: true,
      subscriptionPlanId: "free_trial_7d",
      subscriptionStatus: "trial",
      trialExpiryDate: new Date(Date.now() + 5 * 86400000).toISOString(),
    });

    const res = await acquireCareerReadinessReservationAndLock(db, {
      uid: testUid,
      requestId: validUuid1,
      signature: sigA,
      forceRefresh: false,
    });

    assert.equal(res.action, "UNAUTHORIZED");
    assert.match(res.message, /Premium Required/i);
  });

  test("5. Paid subscriber receives full access to AI Skill Assessment", async () => {
    db._setDoc(`candidates/${testUid}`, {
      email: "paid@regular.com",
      isPremium: true,
      subscriptionPlanId: "premium_monthly",
      subscriptionStatus: "active",
      subscriptionExpiryDate: new Date(Date.now() + 30 * 86400000).toISOString(),
    });

    const res = await reserveAiRequest(db, {
      uid: testUid,
      requestId: validUuid1,
      feature: "assessment",
    });

    assert.equal(res.action, "PROCEED_PAID");
    assert.equal(res.isPaid, true);
    assert.equal(res.remainingAttempts, 999);
  });

  test("6. Paid subscriber receives full access to Career Readiness", async () => {
    db._setDoc(`candidates/${testUid}`, {
      email: "paid@regular.com",
      isPremium: true,
      subscriptionPlanId: "premium_monthly",
      subscriptionStatus: "active",
      subscriptionExpiryDate: new Date(Date.now() + 30 * 86400000).toISOString(),
    });

    const res = await acquireCareerReadinessReservationAndLock(db, {
      uid: testUid,
      requestId: validUuid1,
      signature: sigA,
      forceRefresh: false,
    });

    assert.equal(res.action, "PROCEED_PAID");
    assert.equal(res.isPaid, true);
    assert.equal(res.remainingAttempts, 999);
  });

  test("7. Mock Premium is completely removed and does not unlock Assessment or Career Readiness", async () => {
    // Non-paid user with legacy mockPremiumEnabled flag and tester flag
    db._setDoc(`candidates/${testUid}`, {
      email: "tester@waqtixllp.com",
      isPremium: false,
      subscriptionStatus: "none",
      mockPremiumEnabled: true,
      isAuthorizedTester: true,
    });

    const assessmentRes = await reserveAiRequest(db, {
      uid: testUid,
      requestId: validUuid1,
      feature: "assessment",
    });
    assert.equal(assessmentRes.action, "UNAUTHORIZED");

    const crRes = await acquireCareerReadinessReservationAndLock(db, {
      uid: testUid,
      requestId: validUuid2,
      signature: sigA,
      forceRefresh: false,
    });
    assert.equal(crRes.action, "UNAUTHORIZED");
  });

  test("8. Mock premium helper functions permanently return false", async () => {
    const candidateData = {
      email: "tester@waqtixllp.com",
      mockPremiumEnabled: true,
      isAuthorizedTester: true,
    };

    assert.equal(isMockPremiumAllowed(candidateData, testUid), false);
    assert.equal(isMockPremiumActive(candidateData, testUid), false);
  });

  test("9. handleSetMockPremiumAccess throws failed-precondition error (decommissioned)", async () => {
    await assert.rejects(
      async () => handleSetMockPremiumAccess({ auth: { uid: testUid }, data: { enabled: true } }, db),
      (err) => err.code === "failed-precondition"
    );
  });

  test("10. Cancelled paid subscription retains access until already-paid expiry date", async () => {
    const cancelledUid = "cand_cancelled_sub";
    db._setDoc(`candidates/${cancelledUid}`, {
      email: "cancelled@example.com",
      isPremium: true,
      subscriptionStatus: "cancelled",
      subscriptionPlanId: "1_month",
      subscriptionExpiryDate: new Date(Date.now() + 15 * 86400000).toISOString(),
    });

    const entitlement = await verifyCandidateEntitlement(cancelledUid, db);
    assert.equal(entitlement.hasAccess, true);
    assert.equal(entitlement.reason, "valid_paid");

    const res = await reserveAiRequest(db, {
      uid: cancelledUid,
      requestId: validUuid1,
      feature: "assessment",
    });
    assert.equal(res.action, "PROCEED_PAID");
    assert.equal(res.isPaid, true);
  });

  test("11. Cancelled paid subscription after expiry is strictly blocked", async () => {
    const expiredCancelledUid = "cand_exp_cancelled_sub";
    db._setDoc(`candidates/${expiredCancelledUid}`, {
      email: "exp_cancelled@example.com",
      isPremium: false,
      subscriptionStatus: "cancelled",
      subscriptionPlanId: "1_month",
      subscriptionExpiryDate: new Date(Date.now() - 2 * 86400000).toISOString(),
    });

    const entitlement = await verifyCandidateEntitlement(expiredCancelledUid, db);
    assert.equal(entitlement.hasAccess, false);
    assert.equal(entitlement.reason, "expired_paid");

    const res = await reserveAiRequest(db, {
      uid: expiredCancelledUid,
      requestId: validUuid1,
      feature: "assessment",
    });
    assert.equal(res.action, "UNAUTHORIZED");
  });

  test("12. Discontinued trial accounts do not receive paid entitlement", async () => {
    const trialUid = "trial_cv_user";
    db._setDoc(`candidates/${trialUid}`, {
      email: "trial@cv.com",
      isPremium: true,
      subscriptionPlanId: "free_trial_7d",
      subscriptionStatus: "trial",
      trialExpiryDate: new Date(Date.now() + 5 * 86400000).toISOString(),
    });

    const entitlement = await verifyCandidateEntitlement(trialUid, db);
    assert.equal(entitlement.hasAccess, false);
    assert.equal(entitlement.reason, "expired_trial");
  });
});
