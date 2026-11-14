const { test, describe, beforeEach } = require("node:test");
const assert = require("node:assert/strict");

const {
  reserveAiRequest,
  commitAiRequest,
  refundAiRequest,
  cleanupExpiredAiRequest,
  getAiRequestRecord,
  isValidUuidV4,
  getFeatureReservationTtlMs,
} = require("../lib/ai_usage.js");

// In-memory mock Firestore implementation with transaction support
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
    const readKeys = new Set();
    const pendingWrites = [];

    const transaction = {
      get: async (ref) => {
        const cleanPath = self._getKey(ref.path);
        readKeys.add(cleanPath);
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

describe("Backend AI Trial Usage Reservation & Quota Lifecycle Unit Tests", () => {
  let db;
  const uid = "cand_test_user_123";
  const validUuid1 = "11111111-1111-4111-8111-111111111111";
  const validUuid2 = "22222222-2222-4222-8222-222222222222";
  const validUuid3 = "33333333-3333-4333-8333-333333333333";
  const validUuid4 = "44444444-4444-4444-8444-444444444444";

  const futureTrialDate = new Date(Date.now() + 5 * 24 * 60 * 60 * 1000).toISOString();
  const pastTrialDate = new Date(Date.now() - 5 * 24 * 60 * 60 * 1000).toISOString();
  const futurePaidDate = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString();

  beforeEach(() => {
    db = new MockFirestore();
    // Default candidate in active 7-day trial with 0 attempts used
    db._setDoc(`candidates/${uid}`, {
      isPremium: true,
      subscriptionPlanId: "free_trial_7d",
      subscriptionStatus: "trial",
      trialExpiryDate: futureTrialDate,
      trialAiUsageCount: 0,
      activeReservationIds: [],
    });
  });

  test("isValidUuidV4() validates standard RFC 4122 UUID v4", () => {
    assert.equal(isValidUuidV4(validUuid1), true);
    assert.equal(isValidUuidV4("not-a-uuid"), false);
    assert.equal(isValidUuidV4("11111111-1111-1111-1111-111111111111"), false); // version 1, not 4
    assert.equal(isValidUuidV4(""), false);
    assert.equal(isValidUuidV4(null), false);
  });

  test("getFeatureReservationTtlMs() returns correct feature-specific lease", () => {
    assert.equal(getFeatureReservationTtlMs("assessment"), 150000); // 150s
    assert.equal(getFeatureReservationTtlMs("career_readiness"), 90000); // 90s
  });

  test("1. First trial reservation succeeds and returns PROCEED_TRIAL", async () => {
    const res = await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    assert.equal(res.action, "PROCEED_TRIAL");
    assert.equal(res.isPaid, false);
    assert.equal(res.remainingAttempts, 2); // 3 - (0 + 1) = 2

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.deepEqual(candidate.activeReservationIds, [validUuid1]);
  });

  test("2. Reservation does not increment completed usage (trialAiUsageCount)", async () => {
    await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0); // Invariant: must stay 0 during reservation
    assert.deepEqual(candidate.activeReservationIds, [validUuid1]);
  });

  test("3. Successful commit increments usage exactly once and removes reservation", async () => {
    await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    const commitRes = await commitAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
      responsePayload: { questions: ["Q1", "Q2"] },
    });

    assert.equal(commitRes.committed, true);
    assert.equal(commitRes.totalUsed, 1);

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 1);
    assert.deepEqual(candidate.activeReservationIds, []); // Slot released

    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${validUuid1}`).data();
    assert.equal(reqDoc.status, "completed");
    assert.equal(reqDoc.hasPayloadDoc, true);
  });

  test("4. Refund releases reservation without consuming usage", async () => {
    await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    const refundRes = await refundAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
      failureReason: "Gemini 503 high demand",
    });

    assert.equal(refundRes.refunded, true);

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0); // Still 0
    assert.deepEqual(candidate.activeReservationIds, []); // Released

    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${validUuid1}`).data();
    assert.equal(reqDoc.status, "refunded");
    assert.equal(reqDoc.failureReason, "Gemini 503 high demand");
  });

  test("5. Expired reservation releases its own slot on next check", async () => {
    // Manually insert an expired reservation
    db._setDoc(`candidates/${uid}/ai_requests/${validUuid1}`, {
      requestId: validUuid1,
      feature: "career_readiness",
      status: "reserved",
      isPaid: false,
      reservationExpiresAt: { toMillis: () => Date.now() - 5000 }, // Expired 5s ago
    });
    db._updateDoc(`candidates/${uid}`, { activeReservationIds: [validUuid1] });

    const cleaned = await cleanupExpiredAiRequest(db, uid, validUuid1);
    assert.equal(cleaned, true);

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.deepEqual(candidate.activeReservationIds, []);
    assert.equal(candidate.trialAiUsageCount, 0);

    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${validUuid1}`).data();
    assert.equal(reqDoc.status, "expired");
  });

  test("6. Active duplicate request ID does not reserve twice (returns IN_PROGRESS)", async () => {
    await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    const dupRes = await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    assert.equal(dupRes.action, "IN_PROGRESS");

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.deepEqual(candidate.activeReservationIds, [validUuid1]); // Still only 1 entry
  });

  test("7. Completed duplicate request ID does not consume another attempt (replays payload)", async () => {
    await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    await commitAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
      responsePayload: { items: [1, 2, 3] },
    });

    // Re-call with same completed ID
    const replayRes = await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    assert.equal(replayRes.action, "REPLAY_PAYLOAD");
    assert.deepEqual(replayRes.payload, { items: [1, 2, 3] });

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 1); // Remains 1 (0 additional quota used)
  });

  test("8. Refunded and expired IDs cannot be reused", async () => {
    // 8a: Refunded
    await reserveAiRequest(db, { uid, requestId: validUuid1, feature: "assessment" });
    await refundAiRequest(db, { uid, requestId: validUuid1, feature: "assessment" });

    const reRefunded = await reserveAiRequest(db, { uid, requestId: validUuid1, feature: "assessment" });
    assert.equal(reRefunded.action, "REJECT_TERMINAL");

    // 8b: Expired
    db._setDoc(`candidates/${uid}/ai_requests/${validUuid2}`, {
      requestId: validUuid2,
      feature: "assessment",
      status: "expired",
      isPaid: false,
    });
    const reExpired = await reserveAiRequest(db, { uid, requestId: validUuid2, feature: "assessment" });
    assert.equal(reExpired.action, "REJECT_TERMINAL");
  });

  test("9. Three completed attempts block another reservation (QUOTA_EXHAUSTED)", async () => {
    db._updateDoc(`candidates/${uid}`, { trialAiUsageCount: 3 });

    const res = await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    assert.equal(res.action, "QUOTA_EXHAUSTED");
    assert.equal(res.remainingAttempts, 0);

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.deepEqual(candidate.activeReservationIds, []);
  });

  test("10. Two completed plus one active reservation block another reservation", async () => {
    db._updateDoc(`candidates/${uid}`, {
      trialAiUsageCount: 2,
      activeReservationIds: [validUuid1],
    });

    const res = await reserveAiRequest(db, {
      uid,
      requestId: validUuid2,
      feature: "career_readiness",
    });

    assert.equal(res.action, "QUOTA_EXHAUSTED");
    assert.equal(res.remainingAttempts, 0);
  });

  test("11. Shared limit: 2 Assessments + 1 Career Readiness consume the 3 attempts cleanly", async () => {
    // Attempt 1: Assessment
    await reserveAiRequest(db, { uid, requestId: validUuid1, feature: "assessment" });
    await commitAiRequest(db, { uid, requestId: validUuid1, feature: "assessment", responsePayload: {} });

    // Attempt 2: Assessment
    await reserveAiRequest(db, { uid, requestId: validUuid2, feature: "assessment" });
    await commitAiRequest(db, { uid, requestId: validUuid2, feature: "assessment", responsePayload: {} });

    // Attempt 3: Career Readiness
    const res3 = await reserveAiRequest(db, { uid, requestId: validUuid3, feature: "career_readiness" });
    assert.equal(res3.action, "PROCEED_TRIAL");
    assert.equal(res3.remainingAttempts, 0);
    await commitAiRequest(db, { uid, requestId: validUuid3, feature: "career_readiness", responsePayload: {} });

    // Attempt 4: Should be blocked!
    const res4 = await reserveAiRequest(db, { uid, requestId: validUuid4, feature: "assessment" });
    assert.equal(res4.action, "QUOTA_EXHAUSTED");

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 3);
  });

  test("12. Paid requests bypass the trial quota", async () => {
    db._updateDoc(`candidates/${uid}`, {
      subscriptionPlanId: "1_month",
      subscriptionStatus: "active",
      subscriptionExpiryDate: futurePaidDate,
      trialAiUsageCount: 3, // Even with 3 trial attempts used
      activeReservationIds: [],
    });

    const res = await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    assert.equal(res.action, "PROCEED_PAID");
    assert.equal(res.isPaid, true);
    assert.equal(res.remainingAttempts, 999);

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 3); // Unchanged
    assert.deepEqual(candidate.activeReservationIds, []); // Paid does not hold trial slot
  });

  test("13. Paid duplicate requests remain idempotent", async () => {
    db._updateDoc(`candidates/${uid}`, {
      subscriptionPlanId: "1_month",
      subscriptionStatus: "active",
      subscriptionExpiryDate: futurePaidDate,
    });

    await reserveAiRequest(db, { uid, requestId: validUuid1, feature: "assessment" });
    await commitAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
      responsePayload: { plan: "paid_result" },
    });

    const replayRes = await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    assert.equal(replayRes.action, "REPLAY_PAYLOAD");
    assert.deepEqual(replayRes.payload, { plan: "paid_result" });
    assert.equal(replayRes.isPaid, true);
  });

  test("14. Free and expired candidates are rejected (UNAUTHORIZED)", async () => {
    db._updateDoc(`candidates/${uid}`, {
      subscriptionPlanId: "free_trial_7d",
      trialExpiryDate: pastTrialDate, // Expired trial
      isPremium: false,
    });

    const res = await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    assert.equal(res.action, "UNAUTHORIZED");
  });

  test("15. Invalid request IDs are rejected immediately", async () => {
    const res = await reserveAiRequest(db, {
      uid,
      requestId: "invalid-not-uuid",
      feature: "assessment",
    });

    assert.equal(res.action, "REJECT_TERMINAL");
  });

  test("16. Late commit after expiry is rejected and slot pruned", async () => {
    await reserveAiRequest(db, { uid, requestId: validUuid1, feature: "assessment" });

    // Simulate expiry: set reservationExpiresAt in past
    db._updateDoc(`candidates/${uid}/ai_requests/${validUuid1}`, {
      reservationExpiresAt: { toMillis: () => Date.now() - 1000 },
    });

    const commitRes = await commitAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
      responsePayload: { late: true },
    });

    assert.equal(commitRes.committed, false);
    assert.equal(commitRes.reason, "reservation_expired");

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0); // Did not increment!
    assert.deepEqual(candidate.activeReservationIds, []); // Pruned
  });

  test("17. One request's refund cannot remove another request's reservation", async () => {
    db._updateDoc(`candidates/${uid}`, {
      activeReservationIds: [validUuid1, validUuid2],
    });
    db._setDoc(`candidates/${uid}/ai_requests/${validUuid1}`, {
      requestId: validUuid1,
      feature: "assessment",
      status: "reserved",
      isPaid: false,
    });
    db._setDoc(`candidates/${uid}/ai_requests/${validUuid2}`, {
      requestId: validUuid2,
      feature: "career_readiness",
      status: "reserved",
      isPaid: false,
    });

    // Refund only validUuid1
    await refundAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.deepEqual(candidate.activeReservationIds, [validUuid2]); // validUuid2 safely retained!
  });

  test("18. Payload expiry handling does not delete the parent identity", async () => {
    await reserveAiRequest(db, { uid, requestId: validUuid1, feature: "assessment" });
    await commitAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
      responsePayload: { session: 123 },
    });

    // Simulate TTL deletion of payload subdocument only
    db.storage.delete(`candidates/${uid}/ai_requests/${validUuid1}/payload/response`);

    const recordRes = await getAiRequestRecord(db, uid, validUuid1);
    assert.ok(recordRes.record);
    assert.equal(recordRes.record.requestId, validUuid1);
    assert.equal(recordRes.record.status, "completed"); // Parent identity remains!
    assert.equal(recordRes.payload, null); // Payload is expired/deleted

    // Calling reserveAiRequest on completed request with deleted payload
    const replayRes = await reserveAiRequest(db, {
      uid,
      requestId: validUuid1,
      feature: "assessment",
    });
    assert.equal(replayRes.action, "COMPLETED_PAYLOAD_EXPIRED"); // Does not regenerate!
  });
});
