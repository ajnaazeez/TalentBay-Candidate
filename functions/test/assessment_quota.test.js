const { test, describe, beforeEach } = require("node:test");
const assert = require("node:assert/strict");

const { handleGenerateAssessmentQuestions } = require("../lib/index.js");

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

function createMockGeminiFetch(options = {}) {
  const {
    status = 200,
    ok = true,
    questions = [
      {
        question: "What is Flutter?",
        options: ["UI Toolkit", "Database", "Hardware", "OS"],
        correctAnswerIndex: 0,
      },
      {
        question: "What is Dart?",
        options: ["Programming Language", "Animal", "Food", "Car"],
        correctAnswerIndex: 0,
      },
    ],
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
                  text: JSON.stringify(questions),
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

describe("Assessment Endpoint Quota & Idempotency Integration Tests (generateAssessmentQuestions)", () => {
  let db;
  const uid = "candidate_quota_user_1";
  const uuid1 = "11111111-1111-4111-8111-111111111111";
  const uuid2 = "22222222-2222-4222-8222-222222222222";
  const uuid3 = "33333333-3333-4333-8333-333333333333";
  const uuid4 = "44444444-4444-4444-8444-444444444444";

  const futureTrialDate = new Date(Date.now() + 5 * 24 * 60 * 60 * 1000).toISOString();
  const futurePaidDate = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString();

  beforeEach(() => {
    process.env.GEMINI_API_KEY = "test-gemini-key";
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

  test("1. Trial assessment success consumes exactly one attempt", async () => {
    let invoked = false;
    const mockFetch = createMockGeminiFetch({ onInvoke: () => { invoked = true; } });

    const result = await handleGenerateAssessmentQuestions(
      {
        auth: { uid },
        data: { requestId: uuid1, skill: "Flutter", difficulty: "Medium", count: 2 },
      },
      db,
      mockFetch
    );

    assert.equal(invoked, true);
    assert.ok(result.questions);
    assert.equal(result.questions.length, 2);

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 1);
    assert.deepEqual(candidate.activeReservationIds, []);

    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
    assert.equal(reqDoc.status, "completed");
    assert.equal(reqDoc.isPaid, false);
    assert.equal(reqDoc.hasPayloadDoc, true);
  });

  test("2. Paid assessment success consumes zero trial attempts", async () => {
    db._updateDoc(`candidates/${uid}`, {
      subscriptionPlanId: "1_month",
      subscriptionStatus: "active",
      subscriptionExpiryDate: futurePaidDate,
      trialAiUsageCount: 0,
    });

    let invoked = false;
    const mockFetch = createMockGeminiFetch({ onInvoke: () => { invoked = true; } });

    const result = await handleGenerateAssessmentQuestions(
      {
        auth: { uid },
        data: { requestId: uuid1, skill: "Dart", difficulty: "Hard", count: 2 },
      },
      db,
      mockFetch
    );

    assert.equal(invoked, true);
    assert.equal(result.questions.length, 2);

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0); // Paid user: trial count stays 0!
    assert.deepEqual(candidate.activeReservationIds, []); // Paid does not hold trial slot

    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
    assert.equal(reqDoc.status, "completed");
    assert.equal(reqDoc.isPaid, true);
  });

  test("3. Gemini failure refunds reservation", async () => {
    let invoked = false;
    const mockFetch = createMockGeminiFetch({
      ok: false,
      status: 500,
      textResponse: "Internal Gemini server error",
      onInvoke: () => { invoked = true; },
    });

    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          {
            auth: { uid },
            data: { requestId: uuid1, skill: "Flutter", count: 2 },
          },
          db,
          mockFetch
        );
      },
      (err) => {
        assert.ok(err.message.includes("Failed to generate assessment questions") || err.code);
        return true;
      }
    );

    assert.equal(invoked, true);
    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0); // Usage count NOT incremented
    assert.deepEqual(candidate.activeReservationIds, []); // Slot released

    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
    assert.equal(reqDoc.status, "refunded");
  });

  test("4. Gemini timeout refunds reservation", async () => {
    let invoked = false;
    const mockFetch = createMockGeminiFetch({
      shouldTimeout: true,
      onInvoke: () => { invoked = true; },
    });

    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          {
            auth: { uid },
            data: { requestId: uuid1, skill: "Flutter", count: 2 },
          },
          db,
          mockFetch
        );
      },
      (err) => true
    );

    assert.equal(invoked, true);
    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0);
    assert.deepEqual(candidate.activeReservationIds, []);

    const reqDoc = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
    assert.equal(reqDoc.status, "refunded");
  });

  test("5. Invalid request ID does not invoke Gemini", async () => {
    let invoked = false;
    const mockFetch = createMockGeminiFetch({ onInvoke: () => { invoked = true; } });

    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          {
            auth: { uid },
            data: { requestId: "invalid-not-uuid-4", skill: "Flutter" },
          },
          db,
          mockFetch
        );
      },
      (err) => {
        assert.equal(err.code, "invalid-argument");
        assert.ok(err.message.includes("UUIDv4"));
        return true;
      }
    );

    assert.equal(invoked, false);
  });

  test("6. Missing authentication does not invoke Gemini", async () => {
    let invoked = false;
    const mockFetch = createMockGeminiFetch({ onInvoke: () => { invoked = true; } });

    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          {
            auth: null,
            data: { requestId: uuid1, skill: "Flutter" },
          },
          db,
          mockFetch
        );
      },
      (err) => {
        assert.equal(err.code, "unauthenticated");
        return true;
      }
    );

    assert.equal(invoked, false);
  });

  test("7. Quota exhaustion does not invoke Gemini", async () => {
    db._updateDoc(`candidates/${uid}`, { trialAiUsageCount: 3 });

    let invoked = false;
    const mockFetch = createMockGeminiFetch({ onInvoke: () => { invoked = true; } });

    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          {
            auth: { uid },
            data: { requestId: uuid1, skill: "Flutter" },
          },
          db,
          mockFetch
        );
      },
      (err) => {
        assert.equal(err.code, "permission-denied");
        assert.ok(err.message.includes("trial AI attempts"));
        return true;
      }
    );

    assert.equal(invoked, false);
  });

  test("8. Same active request ID does not invoke Gemini twice", async () => {
    // Manually insert an active in-flight reservation
    db._setDoc(`candidates/${uid}/ai_requests/${uuid1}`, {
      requestId: uuid1,
      feature: "assessment",
      status: "reserved",
      isPaid: false,
      reservationExpiresAt: { toMillis: () => Date.now() + 60000 },
    });
    db._updateDoc(`candidates/${uid}`, { activeReservationIds: [uuid1] });

    let invoked = false;
    const mockFetch = createMockGeminiFetch({ onInvoke: () => { invoked = true; } });

    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          {
            auth: { uid },
            data: { requestId: uuid1, skill: "Flutter" },
          },
          db,
          mockFetch
        );
      },
      (err) => {
        assert.equal(err.code, "unavailable");
        assert.ok(err.message.includes("in progress"));
        return true;
      }
    );

    assert.equal(invoked, false);
  });

  test("9. Completed request replay returns the same stored response without Gemini", async () => {
    const mockFetch1 = createMockGeminiFetch();

    // Call 1: original generation
    const res1 = await handleGenerateAssessmentQuestions(
      {
        auth: { uid },
        data: { requestId: uuid1, skill: "Flutter", count: 2 },
      },
      db,
      mockFetch1
    );

    // Call 2: replay with same requestId
    let invokedCall2 = false;
    const mockFetch2 = createMockGeminiFetch({ onInvoke: () => { invokedCall2 = true; } });

    const res2 = await handleGenerateAssessmentQuestions(
      {
        auth: { uid },
        data: { requestId: uuid1, skill: "Flutter", count: 2 },
      },
      db,
      mockFetch2
    );

    assert.equal(invokedCall2, false); // Gemini was NOT invoked on replay!
    assert.deepEqual(res2.questions, res1.questions); // Same questions replayed

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 1); // Quota consumed is STILL 1
  });

  test("10. Completed request with expired payload does not regenerate", async () => {
    const mockFetch1 = createMockGeminiFetch();

    await handleGenerateAssessmentQuestions(
      {
        auth: { uid },
        data: { requestId: uuid1, skill: "Flutter", count: 2 },
      },
      db,
      mockFetch1
    );

    // Delete payload subdocument to simulate 24-hour TTL deletion
    db.storage.delete(`candidates/${uid}/ai_requests/${uuid1}/payload/response`);

    let invokedCall2 = false;
    const mockFetch2 = createMockGeminiFetch({ onInvoke: () => { invokedCall2 = true; } });

    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          {
            auth: { uid },
            data: { requestId: uuid1, skill: "Flutter", count: 2 },
          },
          db,
          mockFetch2
        );
      },
      (err) => {
        assert.equal(err.code, "deadline-exceeded");
        assert.ok(err.message.includes("expired"));
        return true;
      }
    );

    assert.equal(invokedCall2, false); // Never regenerates!
    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 1); // Quota untouched
  });

  test("11. Late commit after expiry does not return generated questions", async () => {
    // Custom mock fetch that expires the reservation lease in Firestore while generation is in flight
    const mockFetchWithExpiry = async () => {
      // Backdate reservation lease in Firestore to simulate expiration
      const currentReq = db._getDoc(`candidates/${uid}/ai_requests/${uuid1}`).data();
      db._setDoc(`candidates/${uid}/ai_requests/${uuid1}`, {
        ...currentReq,
        reservationExpiresAt: { toMillis: () => Date.now() - 5000 },
      });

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
                    text: JSON.stringify([
                      {
                        question: "Late Question?",
                        options: ["A", "B", "C", "D"],
                        correctAnswerIndex: 0,
                      },
                    ]),
                  },
                ],
              },
              finishReason: "STOP",
            },
          ],
        }),
      };
    };

    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          {
            auth: { uid },
            data: { requestId: uuid1, skill: "Flutter", count: 1 },
          },
          db,
          mockFetchWithExpiry
        );
      },
      (err) => {
        assert.equal(err.code, "deadline-exceeded");
        assert.ok(err.message.includes("reservation lease"));
        return true;
      }
    );

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0); // Quota NOT incremented!
    assert.deepEqual(candidate.activeReservationIds, []); // Slot pruned
  });

  test("12. Assessment response structure remains backward compatible", async () => {
    const mockFetch = createMockGeminiFetch({
      questions: [
        {
          question: "What is an abstract class in Dart?",
          options: ["Cannot be instantiated", "Can be instantiated", "A database", "A widget"],
          correctAnswerIndex: 0,
        },
      ],
    });

    const result = await handleGenerateAssessmentQuestions(
      {
        auth: { uid },
        data: { requestId: uuid1, skill: "Dart", difficulty: "Medium", count: 1 },
      },
      db,
      mockFetch
    );

    assert.ok(Array.isArray(result.questions));
    assert.equal(result.questions.length, 1);
    const q = result.questions[0];
    assert.ok(typeof q.id === "string");
    assert.equal(q.question, "What is an abstract class in Dart?");
    assert.deepEqual(q.options, ["Cannot be instantiated", "Can be instantiated", "A database", "A widget"]);
    assert.equal(q.correctAnswerIndex, 0);
    assert.equal(q.skill, "Dart");
    assert.equal(q.difficulty, "Medium");
  });

  test("13. A failure after generation but before commit does not consume an attempt", async () => {
    // Return empty valid questions list (e.g. malformed JSON items filtered out)
    const mockFetch = createMockGeminiFetch({
      questions: [
        { question: "", options: [] }, // Invalid: empty question & empty options
      ],
    });

    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          {
            auth: { uid },
            data: { requestId: uuid1, skill: "Flutter" },
          },
          db,
          mockFetch
        );
      },
      (err) => true
    );

    const candidate = db._getDoc(`candidates/${uid}`).data();
    assert.equal(candidate.trialAiUsageCount, 0); // No attempt consumed!
    assert.deepEqual(candidate.activeReservationIds, []); // Reservation slot released
  });

  test("14. Different assessment requests share the same trial quota", async () => {
    const mockFetch = createMockGeminiFetch();

    // Attempt 1: UUID 1
    await handleGenerateAssessmentQuestions(
      { auth: { uid }, data: { requestId: uuid1, skill: "Flutter" } },
      db,
      mockFetch
    );
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 1);

    // Attempt 2: UUID 2
    await handleGenerateAssessmentQuestions(
      { auth: { uid }, data: { requestId: uuid2, skill: "Dart" } },
      db,
      mockFetch
    );
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 2);

    // Attempt 3: UUID 3
    await handleGenerateAssessmentQuestions(
      { auth: { uid }, data: { requestId: uuid3, skill: "Firebase" } },
      db,
      mockFetch
    );
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 3);

    // Attempt 4: UUID 4 (Must be blocked by shared quota!)
    let invokedCall4 = false;
    const mockFetch4 = createMockGeminiFetch({ onInvoke: () => { invokedCall4 = true; } });

    await assert.rejects(
      async () => {
        await handleGenerateAssessmentQuestions(
          { auth: { uid }, data: { requestId: uuid4, skill: "Kotlin" } },
          db,
          mockFetch4
        );
      },
      (err) => {
        assert.equal(err.code, "permission-denied");
        assert.ok(err.message.includes("trial AI attempts"));
        return true;
      }
    );

    assert.equal(invokedCall4, false);
    assert.equal(db._getDoc(`candidates/${uid}`).data().trialAiUsageCount, 3);
  });
});

