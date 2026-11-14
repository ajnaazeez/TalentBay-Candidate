const { test, describe, beforeEach } = require("node:test");
const assert = require("node:assert/strict");

const {
  handleGetCareerReadinessGuidance,
  handleGenerateAssessmentQuestions,
} = require("../lib/index.js");

const {
  commitAiRequest,
  acquireCareerReadinessReservationAndLock,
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
    for (const write of pendingWrites) {
      write();
    }
    return result;
  }
}

// Mock fetch factory for Career Readiness Gemini responses
function createMockCareerGeminiFetch(options = {}) {
  const {
    status = 200,
    ok = true,
    guidance = {
      overallSummary: "Strong technical foundation with clear pathways to senior roles.",
      skillsToStrengthen: [
        {
          skill: "Flutter",
          score: 85,
          guidance: "Excellent state management skills.",
          roadmapSteps: [
            {
              stepNumber: 1,
              title: "Architecture",
              description: "Deep dive into clean architecture",
              actionHeader: "LEARN",
              actionItems: ["Review BLoC pattern", "Implement repository pattern"],
            },
          ],
        },
      ],
      jobMatchAdvice: "Well matched for Mobile Lead roles.",
    },
    shouldTimeout = false,
    textResponse = null,
    onInvoke = null,
  } = options;

  return async (url, fetchOptions) => {
    if (onInvoke) onInvoke();
    if (shouldTimeout) {
      const err = new Error("The operation was aborted");
      err.name = "AbortError";
      throw err;
    }
    if (!ok) {
      return {
        ok: false,
        status,
        headers: new Map(),
        text: async () => textResponse || "Error from Gemini API",
      };
    }
    return {
      ok: true,
      status: 200,
      headers: new Map(),
      json: async () => ({
        candidates: [
          {
            content: {
              parts: [
                {
                  text: textResponse !== null ? textResponse : JSON.stringify(guidance),
                },
              ],
            },
            finishReason: "STOP",
          },
        ],
      }),
    };
  };
}

describe("Career Readiness Endpoint & Quota Integration Tests (handleGetCareerReadinessGuidance)", () => {
  let db;
  const uid = "career_user_1";
  const uuid1 = "11111111-1111-4111-8111-111111111111";
  const uuid2 = "22222222-2222-4222-8222-222222222222";
  const uuid3 = "33333333-3333-4333-8333-333333333333";
  const uuid4 = "44444444-4444-4444-8444-444444444444";
  const sigA = "a".repeat(64);
  const sigB = "b".repeat(64);

  const futureTrialDate = new Date(Date.now() + 5 * 24 * 60 * 60 * 1000).toISOString();
  const futurePaidDate = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString();

  beforeEach(() => {
    process.env.GEMINI_API_KEY = "test-gemini-key";
    db = new MockFirestore();
    db._setDoc(`candidates/${uid}`, {
      isPremium: true,
      subscriptionPlanId: "free_trial_7d",
      subscriptionStatus: "active",
      trialExpiryDate: futureTrialDate,
      trialAiUsageCount: 0,
      activeReservationIds: [],
      careerGuidanceSeq: 0,
      latestCommittedGuidanceSeq: 0,
    });
  });

  // 1. Mandatory Lock - Missing signature cache doc
  test("1. Mandatory Lock: Missing cache doc rejects commit with lock_missing (zero writes)", async () => {
    // Manually reserve without creating cache doc
    db._setDoc(`candidates/${uid}/ai_requests/${uuid1}`, {
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      status: "reserved",
      isPaid: false,
      reservationExpiresAt: { toMillis: () => Date.now() + 90000 },
    });
    db._updateDoc(`candidates/${uid}`, { activeReservationIds: [uuid1] });

    const commitRes = await commitAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      responsePayload: { summary: "Test" },
    });

    assert.equal(commitRes.committed, false);
    assert.equal(commitRes.reason, "lock_missing");

    // Zero writes verified
    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0);
    assert.deepEqual(candidate.activeReservationIds, [uuid1]);
    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
    assert.equal(reqDoc.status, "reserved");
    assert.equal(db._getDoc(`candidates/${uid}/guidance_cache/${sigA}`).exists, false);
    assert.equal(db._getDoc(`candidates/${uid}/guidance_cache/latest`).exists, false);
  });

  // 2. Mandatory Lock - Null lockOwner
  test("2. Mandatory Lock: Null lockOwner rejects commit with lock_not_owned (zero writes)", async () => {
    db._setDoc(`candidates/${uid}/ai_requests/${uuid1}`, {
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      status: "reserved",
      isPaid: false,
      reservationExpiresAt: { toMillis: () => Date.now() + 90000 },
    });
    db._setDoc(`candidates/${uid}/guidance_cache/${sigA}`, {
      signature: sigA,
      lockOwner: null,
      lockExpiresAt: null,
    });
    db._updateDoc(`candidates/${uid}`, { activeReservationIds: [uuid1] });

    const commitRes = await commitAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      responsePayload: { summary: "Test" },
    });

    assert.equal(commitRes.committed, false);
    assert.equal(commitRes.reason, "lock_not_owned");

    // Zero writes verified
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 0);
    assert.equal(db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data().status, "reserved");
  });

  // 3. Mandatory Lock - Superseded lockOwner
  test("3. Mandatory Lock: Superseded lockOwner rejects commit with lock_superseded (zero writes)", async () => {
    db._setDoc(`candidates/${uid}/ai_requests/${uuid1}`, {
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      status: "reserved",
      isPaid: false,
      reservationExpiresAt: { toMillis: () => Date.now() + 90000 },
    });
    db._setDoc(`candidates/${uid}/guidance_cache/${sigA}`, {
      signature: sigA,
      lockOwner: uuid2, // Owned by another request!
      lockExpiresAt: { toMillis: () => Date.now() + 90000 },
    });
    db._updateDoc(`candidates/${uid}`, { activeReservationIds: [uuid1] });

    const commitRes = await commitAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      responsePayload: { summary: "Test" },
    });

    assert.equal(commitRes.committed, false);
    assert.equal(commitRes.reason, "lock_superseded");

    // Zero writes verified
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 0);
    assert.equal(db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data().status, "reserved");
  });

  // 4. Mandatory Lock - Exact owner permits commit
  test("4. Mandatory Lock: Exact lockOwner permits commit successfully", async () => {
    const res = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });
    assert.equal(res.action, "PROCEED_TRIAL");

    const commitRes = await commitAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      responsePayload: { overallSummary: "Success" },
      seq: res.seq,
    });

    assert.equal(commitRes.committed, true);
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 1);
    assert.deepEqual(db._getDoc(`candidates/${uid}`).data().activeReservationIds, []);

    const cacheDoc = db._getDoc(`candidates/${uid}/guidance_cache/${sigA}`).data();
    assert.equal(cacheDoc.status, "ready");
    assert.equal(cacheDoc.lockOwner, null);
    assert.deepEqual(cacheDoc.guidance, { overallSummary: "Success" });
  });

  // 5. Cache hit at exhausted quota
  test("5. Cache hit at exhausted quota (3/3 attempts) returns cached guidance with zero quota consumed", async () => {
    db._updateDoc(`candidates/${uid}`, { trialAiUsageCount: 3 });

    // Seed ready cache for skillScores: { Flutter: 80 }
    const crypto = require("crypto");
    const sig = crypto.createHash("sha256").update(JSON.stringify({ scores: { Flutter: 80 }, title: "", skills: [] })).digest("hex");
    db._setDoc(`candidates/${uid}/guidance_cache/${sig}`, {
      signature: sig,
      status: "ready",
      guidance: { overallSummary: "Cached Guidance" },
      seq: 1,
    });

    let geminiInvoked = false;
    const mockFetch = createMockCareerGeminiFetch({ onInvoke: () => { geminiInvoked = true; } });

    const result = await handleGetCareerReadinessGuidance(
      { auth: { uid }, data: { requestId: uuid1, skillScores: { Flutter: 80 } } },
      db,
      mockFetch
    );

    assert.equal(geminiInvoked, false);
    assert.deepEqual(result, { overallSummary: "Cached Guidance" });
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 3); // Still 3!
    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
    assert.equal(reqDoc.status, "completed");
    assert.equal(reqDoc.isCacheHit, true);
  });

  // 6. Trial generation quota consumption
  test("6. Trial career readiness generation consumes one shared attempt and clears reservation slot", async () => {
    db._updateDoc(`candidates/${uid}`, { trialAiUsageCount: 1 });

    let geminiInvoked = false;
    const mockFetch = createMockCareerGeminiFetch({ onInvoke: () => { geminiInvoked = true; } });

    const result = await handleGetCareerReadinessGuidance(
      { auth: { uid }, data: { requestId: uuid1, skillScores: { Dart: 90 } } },
      db,
      mockFetch
    );

    assert.equal(geminiInvoked, true);
    assert.ok(result.overallSummary);
    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 2);
    assert.deepEqual(candidate.activeReservationIds, []);
  });

  // 7. Paid generation isolation
  test("7. Paid career readiness generation consumes zero trial attempts", async () => {
    db._updateDoc(`candidates/${uid}`, {
      subscriptionPlanId: "1_month",
      subscriptionStatus: "active",
      subscriptionExpiryDate: futurePaidDate,
      trialAiUsageCount: 0,
    });

    const mockFetch = createMockCareerGeminiFetch();
    const result = await handleGetCareerReadinessGuidance(
      { auth: { uid }, data: { requestId: uuid1, skillScores: { Dart: 90 } } },
      db,
      mockFetch
    );

    assert.ok(result.overallSummary);
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 0); // Untouched!
    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
    assert.equal(reqDoc.status, "completed");
    assert.equal(reqDoc.isPaid, true);
  });

  // 8. Same request ID replay
  test("8. Same request ID replay returns completed result without invoking Gemini or quota", async () => {
    let invokeCount = 0;
    const mockFetch = createMockCareerGeminiFetch({ onInvoke: () => { invokeCount++; } });

    // First call generates
    const res1 = await handleGetCareerReadinessGuidance(
      { auth: { uid }, data: { requestId: uuid1, skillScores: { Go: 75 } } },
      db,
      mockFetch
    );
    assert.equal(invokeCount, 1);
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 1);

    // Second call with same requestId replays
    const res2 = await handleGetCareerReadinessGuidance(
      { auth: { uid }, data: { requestId: uuid1, skillScores: { Go: 75 } } },
      db,
      mockFetch
    );
    assert.equal(invokeCount, 1); // No new Gemini call!
    assert.deepEqual(res1, res2);
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 1); // Still 1!
  });

  // 9. Same-signature concurrent request
  test("9. Same-signature concurrent request returns unavailable (WAIT_FOR_LOCK)", async () => {
    const crypto = require("crypto");
    const sig = crypto.createHash("sha256").update(JSON.stringify({ scores: { Python: 85 }, title: "", skills: [] })).digest("hex");

    // Pre-lock sig by uuid1
    db._setDoc(`candidates/${uid}/guidance_cache/${sig}`, {
      signature: sig,
      status: "locked",
      lockOwner: uuid1,
      lockExpiresAt: { toMillis: () => Date.now() + 90000 },
      seq: 1,
    });

    let geminiInvoked = false;
    const mockFetch = createMockCareerGeminiFetch({ onInvoke: () => { geminiInvoked = true; } });

    await assert.rejects(
      async () => {
        await handleGetCareerReadinessGuidance(
          { auth: { uid }, data: { requestId: uuid2, skillScores: { Python: 85 } } },
          db,
          mockFetch
        );
      },
      (err) => {
        assert.equal(err.code, "unavailable");
        assert.ok(err.message.includes("currently being generated"));
        return true;
      }
    );

    assert.equal(geminiInvoked, false);
  });

  // 10. Different signatures concurrency
  test("10. Different signatures can acquire independent locks and generate concurrently", async () => {
    const mockFetch = createMockCareerGeminiFetch();

    // Call 1 with Skill A
    const resA = await handleGetCareerReadinessGuidance(
      { auth: { uid }, data: { requestId: uuid1, skillScores: { Swift: 80 } } },
      db,
      mockFetch
    );
    assert.ok(resA);

    // Call 2 with Skill B
    const resB = await handleGetCareerReadinessGuidance(
      { auth: { uid }, data: { requestId: uuid2, skillScores: { Kotlin: 80 } } },
      db,
      mockFetch
    );
    assert.ok(resB);

    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 2);
  });

  // 11. Force refresh bypass
  test("11. Force refresh bypasses ready cache, acquires a new lock, and increments monotonic sequence", async () => {
    let invokeCount = 0;
    const mockFetch = createMockCareerGeminiFetch({ onInvoke: () => { invokeCount++; } });

    // Initial call
    await handleGetCareerReadinessGuidance(
      { auth: { uid }, data: { requestId: uuid1, skillScores: { React: 70 } } },
      db,
      mockFetch
    );
    assert.equal(invokeCount, 1);
    assert.equal(db._getDoc(`candidates/${uid}`).data().careerGuidanceSeq, 1);

    // Force refresh with new requestId
    await handleGetCareerReadinessGuidance(
      { auth: { uid }, data: { requestId: uuid2, skillScores: { React: 70 }, forceRefresh: true } },
      db,
      mockFetch
    );
    assert.equal(invokeCount, 2); // Bypassed cache and generated fresh!
    assert.equal(db._getDoc(`candidates/${uid}`).data().careerGuidanceSeq, 2); // Monotonic sequence incremented!
  });

  // 12. Gemini failure and safe refund
  test("12. Gemini failure without fallback refunds reservation, clears lock, and does not consume quota", async () => {
    // Missing API key causes an immediate unhandled exception inside generation block
    delete process.env.GEMINI_API_KEY;

    await assert.rejects(
      async () => {
        await handleGetCareerReadinessGuidance(
          { auth: { uid }, data: { requestId: uuid1, skillScores: { Rust: 60 } } },
          db,
          () => {}
        );
      },
      (err) => {
        assert.equal(err.code, "failed-precondition");
        return true;
      }
    );

    // Reservation was refunded
    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0); // No quota consumed!
    assert.deepEqual(candidate.activeReservationIds, []);
    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
    assert.equal(reqDoc.status, "refunded");
  });

  // 13. Structured fallback accounting
  test("13. Structured fallback guidance succeeds, commits to cache, clears lock, and accounts for 1 trial attempt", async () => {
    // Mock fetch returns HTTP 500 across all retries, triggering fallback loop
    const failingFetch = createMockCareerGeminiFetch({ ok: false, status: 500, textResponse: "Gemini server error" });

    const result = await handleGetCareerReadinessGuidance(
      {
        auth: { uid },
        data: {
          requestId: uuid1,
          skillScores: { SQL: 65 },
          targetJobTitle: "Data Analyst",
          targetJobSkills: ["SQL", "Tableau"],
        },
      },
      db,
      failingFetch
    );

    assert.ok(result.overallSummary);
    assert.ok(Array.isArray(result.skillsToStrengthen));
    assert.ok(result.jobMatchAdvice);

    // Committed cleanly to candidate quota and signature cache
    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 1);
    assert.deepEqual(candidate.activeReservationIds, []);

    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
    assert.equal(reqDoc.status, "completed");

    const crypto = require("crypto");
    const sig = crypto.createHash("sha256").update(JSON.stringify({ scores: { SQL: 65 }, title: "Data Analyst", skills: ["SQL", "Tableau"] })).digest("hex");
    const cacheDoc = db._getDoc(`candidates/${uid}/guidance_cache/${sig}`).data();
    assert.equal(cacheDoc.status, "ready");
    assert.equal(cacheDoc.lockOwner, null);
    assert.deepEqual(cacheDoc.guidance, result);
  });

  // 14. Expired reservation lease
  test("14. Expired reservation lease rejects commit with deadline-exceeded", async () => {
    // Acquire reservation
    const res = await acquireCareerReadinessReservationAndLock(db, {
      uid,
      requestId: uuid1,
      signature: sigA,
    });
    assert.equal(res.action, "PROCEED_TRIAL");

    // Fast-forward request reservation expiry to past
    db._updateDoc(`candidates/${uid}/ai_requests/${uuid1}`, {
      reservationExpiresAt: { toMillis: () => Date.now() - 1000 },
    });

    const commitRes = await commitAiRequest(db, {
      uid,
      requestId: uuid1,
      feature: "career_readiness",
      signature: sigA,
      responsePayload: { test: true },
      seq: res.seq,
    });

    assert.equal(commitRes.committed, false);
    assert.equal(commitRes.reason, "reservation_expired");
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 0);
  });

  // 15. Response structure compatibility
  test("15. Response structure preserves exact schema compatibility expected by Flutter and Web", async () => {
    const mockFetch = createMockCareerGeminiFetch();
    const result = await handleGetCareerReadinessGuidance(
      {
        auth: { uid },
        data: {
          requestId: uuid1,
          skillScores: { Flutter: 85 },
          targetJobTitle: "Mobile Lead",
          targetJobSkills: ["Flutter"],
        },
      },
      db,
      mockFetch
    );

    assert.equal(typeof result.overallSummary, "string");
    assert.ok(Array.isArray(result.skillsToStrengthen));
    assert.equal(typeof result.jobMatchAdvice, "string");

    const skillItem = result.skillsToStrengthen[0];
    assert.equal(skillItem.skill, "Flutter");
    assert.equal(typeof skillItem.score, "number");
    assert.equal(typeof skillItem.guidance, "string");
    assert.ok(Array.isArray(skillItem.roadmapSteps));

    const step = skillItem.roadmapSteps[0];
    assert.equal(typeof step.stepNumber, "number");
    assert.equal(typeof step.title, "string");
    assert.equal(typeof step.description, "string");
    assert.equal(typeof step.actionHeader, "string");
    assert.ok(Array.isArray(step.actionItems));
  });

  // 16. Assessment regression: Shared quota 2 Assessments + 1 Career Guidance = 3 total
  test("16. Assessment regression: 2 assessments + 1 Career Readiness = 3 attempts; next request is rejected", async () => {
    // Helper to mock assessment questions
    const mockAssessmentFetch = async () => ({
      ok: true,
      status: 200,
      headers: new Map(),
      json: async () => ({
        candidates: [{
          content: { parts: [{ text: JSON.stringify([{ question: "Q?", options: ["A", "B"], correctAnswerIndex: 0 }]) }] },
          finishReason: "STOP",
        }],
      }),
    });

    const mockCareerFetch = createMockCareerGeminiFetch();

    // Attempt 1: Assessment 1
    await handleGenerateAssessmentQuestions(
      { auth: { uid }, data: { requestId: uuid1, skill: "Flutter" } },
      db,
      mockAssessmentFetch
    );
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 1);

    // Attempt 2: Assessment 2
    await handleGenerateAssessmentQuestions(
      { auth: { uid }, data: { requestId: uuid2, skill: "Dart" } },
      db,
      mockAssessmentFetch
    );
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 2);

    // Attempt 3: Career Readiness 1
    await handleGetCareerReadinessGuidance(
      { auth: { uid }, data: { requestId: uuid3, skillScores: { Flutter: 90 } } },
      db,
      mockCareerFetch
    );
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 3);

    // Attempt 4: Assessment 3 must be blocked!
    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          { auth: { uid }, data: { requestId: uuid4, skill: "Python" } },
          db,
          mockAssessmentFetch
        );
      },
      (err) => {
        assert.equal(err.code, "permission-denied");
        assert.ok(err.message.includes("trial AI attempts"));
        return true;
      }
    );

    // Attempt 5: Career Readiness 2 must also be blocked!
    await assert.rejects(
      async () => {
        await handleGetCareerReadinessGuidance(
          { auth: { uid }, data: { requestId: uuid4, skillScores: { Python: 70 } } },
          db,
          mockCareerFetch
        );
      },
      (err) => {
        assert.equal(err.code, "resource-exhausted");
        assert.ok(err.message.includes("trial AI attempts have been used"));
        return true;
      }
    );

    // Total quota remains exactly 3
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 3);
  });
});

