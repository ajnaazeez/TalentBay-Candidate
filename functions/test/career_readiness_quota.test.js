const { test, describe, beforeEach } = require("node:test");
const assert = require("node:assert/strict");

const {
  acquireCareerReadinessReservationAndLock,
  recordCacheHitAiRequest,
  reserveAiRequest,
  commitAiRequest,
  refundAiRequest,
  cleanupExpiredAiRequest,
  getAiRequestRecord,
  isValidUuidV4,
  getFeatureReservationTtlMs,
} = require("../lib/ai_usage.js");

// In-memory MockFirestore implementation with transaction support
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

describe("Career Readiness AI Usage & Distributed Lock Infrastructure Tests", () => {
  let db;
  const uid = "cand_cr_user_999";
  const uuid1 = "11111111-1111-4111-8111-111111111111";
  const uuid2 = "22222222-2222-4222-8222-222222222222";
  const uuid3 = "33333333-3333-4333-8333-333333333333";
  const uuid4 = "44444444-4444-4444-8444-444444444444";

  const sigA = "abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890";
  const sigB = "9876543210fedcba9876543210fedcba9876543210fedcba9876543210fedcba";

  const futureTrialDate = new Date(Date.now() + 5 * 24 * 60 * 60 * 1000).toISOString();
  const futurePaidDate = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString();

  beforeEach(() => {
    db = new MockFirestore();
    // Default candidate has active paid premium so locking/caching can be tested
    db._setDoc(`candidates/${uid}`, {
      isPremium: true,
      subscriptionPlanId: "premium_monthly",
      subscriptionStatus: "active",
      subscriptionExpiryDate: futurePaidDate,
      trialAiUsageCount: 0,
      activeReservationIds: [],
      careerGuidanceSeq: 0,
      latestCommittedGuidanceSeq: 0,
    });
  });

  test("1. Cache hit at 3/3 quota returns RETURN_CACHE", async () => {
    // Quota exhausted (3/3 attempts completed)
    db._updateDoc(`candidates/${uid}`, { trialAiUsageCount: 3 });

    // Seed ready cache at guidance_cache/{sigA}
    db._setDoc(`candidates/${uid}/guidance_cache/${sigA}`, {
      signature: sigA,
      status: "ready",
      guidance: { overallSummary: "Ready Guidance" },
      seq: 1,
    });

    const res = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
      forceRefresh: false,
    });

    assert.equal(res.action, "RETURN_CACHE");
    assert.deepEqual(res.payload, { overallSummary: "Ready Guidance" });

    // Invariant: Quota remained 3, zero slots occupied
    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 3);
    assert.deepEqual(candidate.activeReservationIds, []);
  });

  test("2. Cache hit does not change quota or active reservation IDs", async () => {
    db._updateDoc(`candidates/${uid}`, { trialAiUsageCount: 1 });

    db._setDoc(`candidates/${uid}/guidance_cache/${sigA}`, {
      signature: sigA,
      status: "ready",
      guidance: { overallSummary: "Ready Guidance 2" },
      seq: 1,
    });

    const res = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
      forceRefresh: false,
    });

    assert.equal(res.action, "RETURN_CACHE");

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 1); // Quota untouched
    assert.deepEqual(candidate.activeReservationIds, []); // Slot untouched

    // Permanent identity recorded
    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
    assert.equal(reqDoc.status, "completed");
    assert.equal(reqDoc.isCacheHit, true);
    assert.equal(reqDoc.hasPayloadDoc, false);
  });

  test("3. Cache-hit identity retry returns the cache-hit outcome using the signature cache, not a payload replay", async () => {
    db._setDoc(`candidates/${uid}/guidance_cache/${sigA}`, {
      signature: sigA,
      status: "ready",
      guidance: { roadmap: ["Step 1", "Step 2"] },
      seq: 1,
    });

    // Call 1: records cache hit
    const res1 = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });
    assert.equal(res1.action, "RETURN_CACHE");

    // Call 2: retry with same requestId
    const res2 = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });
    assert.equal(res2.action, "RETURN_CACHE");
    assert.deepEqual(res2.payload, { roadmap: ["Step 1", "Step 2"] });

    // Verify payload subdoc was never created
    const payloadDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}/payload/response`);
    assert.equal(payloadDoc.exists, false);

    // Also verify standalone recordCacheHitAiRequest behaves identically on retry
    const res3 = await recordCacheHitAiRequest(db, { uid, requestId: uuid1, signature: sigA });
    assert.equal(res3.action, "RETURN_CACHE");
    assert.deepEqual(res3.guidance, { roadmap: ["Step 1", "Step 2"] });
  });

  test("4. Missing signature on retry is rejected", async () => {
    // First reserve with sigA
    await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });

    // Retry with missing signature (e.g. empty string or undefined)
    const retryEmpty = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: "",
    });
    assert.equal(retryEmpty.action, "REJECT_SIGNATURE_MISMATCH");

    // Retry via reserveAiRequest without signature
    const retryOmitted = await reserveAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "career_readiness",
    });
    assert.equal(retryOmitted.action, "REJECT_SIGNATURE_MISMATCH");
  });

  test("5. Signature mismatch is rejected", async () => {
    await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });

    // Retry with different signature (sigB)
    const retryMismatch = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigB,
    });
    assert.equal(retryMismatch.action, "REJECT_SIGNATURE_MISMATCH");
  });

  test("6. Feature mismatch is rejected", async () => {
    // Reserve as Assessment
    await reserveAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "assessment",
    });

    // Attempt to reuse same requestId for Career Readiness
    const retryMismatch = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });
    assert.equal(retryMismatch.action, "REJECT_FEATURE_MISMATCH");
  });

  test("7. Same-signature concurrent request returns WAIT_FOR_LOCK", async () => {
    // Request 1 acquires lock
    const res1 = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });
    assert.equal(res1.action, "PROCEED_PAID");
    assert.equal(res1.seq, 1);

    // Request 2 (different ID, same signature) arrives while Request 1 is generating
    const res2 = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid2,
      signature: sigA,
    });
    assert.equal(res2.action, "WAIT_FOR_LOCK");
  });

  test("8. Different signatures can acquire independent locks", async () => {
    // Request 1 locks sigA
    const res1 = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });
    assert.equal(res1.action, "PROCEED_PAID");
    assert.equal(res1.seq, 1);

    // Request 2 locks sigB (independent signature)
    const res2 = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid2,
      signature: sigB,
    });
    assert.equal(res2.action, "PROCEED_PAID");
    assert.equal(res2.seq, 2);

    const lockA = db._getDoc(`candidates/${uid}/guidance_cache/${sigA}`).data();
    assert.equal(lockA.lockOwner, uuid1);

    const lockB = db._getDoc(`candidates/${uid}/guidance_cache/${sigB}`).data();
    assert.equal(lockB.lockOwner, uuid2);
  });

  test("9. Force refresh bypasses ready cache", async () => {
    // Ready cache exists
    db._setDoc(`candidates/${uid}/guidance_cache/${sigA}`, {
      signature: sigA,
      status: "ready",
      guidance: { old: true },
      seq: 1,
    });

    const res = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
      forceRefresh: true, // Bypass ready cache!
    });

    assert.equal(res.action, "PROCEED_PAID");
    assert.equal(res.seq, 1);

    const lockA = db._getDoc(`candidates/${uid}/guidance_cache/${sigA}`).data();
    assert.equal(lockA.status, "locked");
    assert.equal(lockA.lockOwner, uuid1);
  });

  test("10. Force refresh respects an active lock", async () => {
    // Request 1 is actively generating
    await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });

    // Request 2 arrives with forceRefresh = true
    const res2 = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid2,
      signature: sigA,
      forceRefresh: true, // Must NOT break active lock!
    });

    assert.equal(res2.action, "WAIT_FOR_LOCK");
  });

  test("11. Expired lock recovery works", async () => {
    // Seed an expired lock on sigA (expired 10s ago)
    db._setDoc(`candidates/${uid}/guidance_cache/${sigA}`, {
      signature: sigA,
      status: "locked",
      lockOwner: uuid1,
      lockExpiresAt: { toMillis: () => Date.now() - 10000 },
      seq: 1,
    });

    // Request 2 arrives
    const res2 = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid2,
      signature: sigA,
    });

    assert.equal(res2.action, "PROCEED_PAID");
    assert.equal(res2.seq, 1);

    const lockA = db._getDoc(`candidates/${uid}/guidance_cache/${sigA}`).data();
    assert.equal(lockA.lockOwner, uuid2); // Broken and acquired by uuid2
  });

  test("12. Old request refund cannot clear a newer lock", async () => {
    // Request 1 acquired lock on sigA
    await acquireCareerReadinessReservationAndLock(db, { uid, requestId: uuid1, signature: sigA });

    // Simulate expiry of Request 1 lock and acquisition by Request 2
    db._setDoc(`candidates/${uid}/guidance_cache/${sigA}`, {
      signature: sigA,
      status: "locked",
      lockOwner: uuid2, // Newer lock owner
      lockExpiresAt: { toMillis: () => Date.now() + 60000 },
      seq: 2,
    });

    // Late refund from Request 1
    const refundRes = await refundAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      failureReason: "Gemini timeout",
    });

    assert.equal(refundRes.refunded, true);

    // Invariant: Lock on sigA is STILL owned by uuid2!
    const lockA = db._getDoc(`candidates/${uid}/guidance_cache/${sigA}`).data();
    assert.equal(lockA.lockOwner, uuid2);
  });

  test("13. Old request late commit cannot overwrite a newer result", async () => {
    // Sequence 1 reservation
    await acquireCareerReadinessReservationAndLock(db, { uid, requestId: uuid1, signature: sigA });

    // Newer Sequence 2 commits to sigB and updates latest
    db._updateDoc(`candidates/${uid}`, { latestCommittedGuidanceSeq: 2 });
    db._setDoc(`candidates/${uid}/guidance_cache/latest`, {
      signature: sigB,
      guidance: { latest: "Newer Guidance" },
      seq: 2,
    });

    // Request 1 commits late with seq: 1
    const commitRes = await commitAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      seq: 1,
      responsePayload: { old: "Old Guidance" },
    });

    assert.equal(commitRes.committed, true);

    // sigA cache doc is committed with seq: 1
    const cacheA = db._getDoc(`candidates/${uid}/guidance_cache/${sigA}`).data();
    assert.deepEqual(cacheA.guidance, { old: "Old Guidance" });

    // Invariant: latest mirror was NOT overwritten by seq 1!
    const latestCache = db._getDoc(`candidates/${uid}/guidance_cache/latest`).data();
    assert.deepEqual(latestCache.guidance, { latest: "Newer Guidance" });
    assert.equal(latestCache.seq, 2);
  });

  test("14. Sequence increments monotonically", async () => {
    const res1 = await acquireCareerReadinessReservationAndLock(db, { uid, requestId: uuid1, signature: sigA });
    assert.equal(res1.seq, 1);

    const res2 = await acquireCareerReadinessReservationAndLock(db, { uid, requestId: uuid2, signature: sigB });
    assert.equal(res2.seq, 2);

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.careerGuidanceSeq, 2);
  });

  test("15. Paid requests do not consume trial quota", async () => {
    db._updateDoc(`candidates/${uid}`, {
      subscriptionPlanId: "1_month",
      subscriptionStatus: "active",
      subscriptionExpiryDate: futurePaidDate,
      trialAiUsageCount: 0,
    });

    const res = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });

    assert.equal(res.action, "PROCEED_PAID");
    assert.equal(res.isPaid, true);
    assert.equal(res.remainingAttempts, 999);

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0); // Untouched
    assert.deepEqual(candidate.activeReservationIds, []); // Untouched

    // Commit paid request
    await commitAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      seq: res.seq,
      responsePayload: { paid: true },
    });

    const candidateAfter = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidateAfter.trialAiUsageCount, 0); // Still 0!
  });

  test("16. Assessment quota regression tests pass", async () => {
    // 16a: Assessment reserves cleanly for paid candidate
    const res = await reserveAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "assessment",
    });

    assert.equal(res.action, "PROCEED_PAID");
    assert.equal(res.isPaid, true);

    // 16b: Assessment commits cleanly
    const commitRes = await commitAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "assessment",
      responsePayload: { questions: ["Q1"] },
    });

    assert.equal(commitRes.committed, true);

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0); // Paid: untouched
    assert.equal(candidate.careerGuidanceSeq, 0); // Assessment does not increment career guidance sequence!

    // 16c: Trial candidate is blocked from Career Readiness
    const trialUid = "trial_user_blocked";
    db._setDoc(`candidates/${trialUid}`, {
      isPremium: true,
      subscriptionPlanId: "free_trial_7d",
      subscriptionStatus: "trial",
      trialExpiryDate: futureTrialDate,
    });
    const trialRes = await acquireCareerReadinessReservationAndLock(db, {
      uid: trialUid,
      requestId: uuid2,
      signature: sigA,
    });
    assert.equal(trialRes.action, "UNAUTHORIZED");
  });

  test("17. Generated response payload expiry remains terminal and cannot trigger regeneration", async () => {
    // New generation for sigA
    const res = await acquireCareerReadinessReservationAndLock(db, { uid, requestId: uuid1, signature: sigA });
    assert.equal(res.action, "PROCEED_PAID");

    await commitAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      seq: res.seq,
      responsePayload: { summary: "Complete" },
    });

    // Delete payload subdocument to simulate 24-hour TTL deletion
    db.storage.delete(`candidates/${uid}/ai_requests/${uuid1}/payload/response`);

    // Re-calling with same requestId
    const retryRes = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });

    assert.equal(retryRes.action, "COMPLETED_PAYLOAD_EXPIRED");

    // Invariant: no new reservation created
    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0);
  });
});

