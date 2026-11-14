const { test, describe, beforeEach } = require("node:test");
const assert = require("node:assert/strict");

const {
  auditCandidateHistoricalAiUsage,
  runHistoricalUsageMigration,
  MAX_TRIAL_AI_ATTEMPTS,
} = require("../lib/historical_usage.js");
const { reserveAiRequest } = require("../lib/ai_usage.js");

// In-Memory Mock Firestore supporting collections, subcollections, transactions, batches, and queries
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
      where: (field, op, value) => self._queryWhere(cleanColl, field, op, value),
      limit: (n) => self._queryLimit(cleanColl, n),
      get: async () => self._getCollection(cleanColl),
    };
  }

  _queryWhere(collPath, field, op, value) {
    const self = this;
    return {
      where: (f2, op2, v2) => self._queryWhereMultiple(collPath, [{ field, op, value }, { field: f2, op: op2, value: v2 }]),
      limit: (n) => self._queryLimitWithFilter(collPath, [{ field, op, value }], n),
      get: async () => {
        const docs = [];
        const prefix = `${collPath}/`;
        for (const [key, data] of self.storage.entries()) {
          if (key.startsWith(prefix) && !key.slice(prefix.length).includes("/")) {
            let match = false;
            if (op === "==") match = data[field] === value;
            if (match) {
              docs.push({
                id: key.split("/").pop(),
                ref: self.doc(key),
                data: () => ({ ...data }),
              });
            }
          }
        }
        return {
          empty: docs.length === 0,
          size: docs.length,
          docs,
          forEach: (cb) => docs.forEach(cb),
        };
      },
    };
  }

  _queryLimit(collPath, n) {
    const self = this;
    return {
      get: async () => {
        const snap = await self._getCollection(collPath);
        const sliced = snap.docs.slice(0, n);
        return {
          empty: sliced.length === 0,
          size: sliced.length,
          docs: sliced,
          forEach: (cb) => sliced.forEach(cb),
        };
      },
    };
  }

  _getCollection(cleanColl) {
    const docs = [];
    const prefix = `${cleanColl}/`;
    for (const [key, data] of this.storage.entries()) {
      if (key.startsWith(prefix) && !key.slice(prefix.length).includes("/")) {
        docs.push({
          id: key.split("/").pop(),
          ref: this.doc(key),
          data: () => ({ ...data }),
        });
      }
    }
    return {
      empty: docs.length === 0,
      size: docs.length,
      docs,
      forEach: (cb) => docs.forEach(cb),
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
      throw new Error(`Document ${cleanPath} not found for update`);
    }
    const current = this.storage.get(cleanPath);
    this.storage.set(cleanPath, { ...current, ...data });
  }

  batch() {
    const operations = [];
    const self = this;
    return {
      set: (docRef, data, options) => {
        operations.push(() => self._setDoc(docRef.path, data, options));
      },
      update: (docRef, data) => {
        operations.push(() => self._updateDoc(docRef.path, data));
      },
      delete: (docRef) => {
        operations.push(() => self.storage.delete(docRef.path));
      },
      commit: async () => {
        for (const op of operations) op();
      },
    };
  }

  async runTransaction(updateFn) {
    const self = this;
    const reads = [];
    const writes = [];
    let hasWritten = false;

    const tx = {
      get: async (docRef) => {
        if (hasWritten) {
          throw new Error("Firestore transactions require all reads to be executed before all writes");
        }
        return self._getDoc(docRef.path);
      },
      set: (docRef, data, options) => {
        hasWritten = true;
        writes.push(() => self._setDoc(docRef.path, data, options));
      },
      update: (docRef, data) => {
        hasWritten = true;
        writes.push(() => self._updateDoc(docRef.path, data));
      },
      delete: (docRef) => {
        hasWritten = true;
        writes.push(() => self.storage.delete(docRef.path));
      },
    };

    const result = await updateFn(tx);
    for (const write of writes) write();
    return result;
  }
}

describe("Historical AI Usage Audit & Migration Verification", () => {
  let db;
  const now = Date.now();
  const futureExpiry = new Date(now + 6 * 24 * 60 * 60 * 1000).toISOString();
  const pastStartDate = new Date(now - 1 * 24 * 60 * 60 * 1000).toISOString();

  beforeEach(() => {
    db = new MockFirestore();
  });

  function createCandidate(uid, overrides = {}) {
    db.doc(`candidates/${uid}`).set({
      uid,
      email: `${uid}@test.com`,
      firstName: "Test",
      lastName: "User",
      isPremium: true,
      subscriptionStatus: "trial",
      subscriptionPlanId: "free_trial_7d",
      hasUsedTrial: true,
      trialStartDate: pastStartDate,
      trialExpiryDate: futureExpiry,
      ...overrides,
    });
  }

  function addAssessmentResult(uid, resultId, skill = "Flutter", difficulty = "Medium") {
    db.doc(`assessmentResults/${resultId}`).set({
      id: resultId,
      candidateId: uid,
      skill,
      difficulty,
      score: 8,
      totalQuestions: 10,
      completedAt: new Date(now - 3600000).toISOString(),
      proficiencyLevel: "Intermediate",
    });
  }

  function addGuidanceCache(uid, signature = "latest") {
    db.doc(`candidates/${uid}/guidance_cache/${signature}`).set({
      signature: signature === "latest" ? "sig_abc" : signature,
      status: "ready",
      guidance: { overallSummary: "Great potential", strengths: ["Flutter"] },
      cachedAt: new Date(now - 3600000).toISOString(),
    });
  }

  test("1. Scenario 1: Historical Assessment 3 times -> Blocked (0 remaining)", async () => {
    const uid = "user_assess_3";
    createCandidate(uid); // Missing trialAiUsageCount
    addAssessmentResult(uid, "res_1", "Flutter", "Easy");
    addAssessmentResult(uid, "res_2", "Dart", "Medium");
    addAssessmentResult(uid, "res_3", "Firebase", "Hard");

    const audit = await auditCandidateHistoricalAiUsage(db, uid);
    assert.equal(audit.assessmentCount, 3);
    assert.equal(audit.careerReadinessCount, 0);
    assert.equal(audit.combinedHistoricalCount, 3);
    assert.equal(audit.proposedUsageCount, 3);
    assert.equal(audit.remainingAttempts, 0);
    assert.equal(audit.isExhausted, true);
    assert.equal(audit.accessDecision, "BLOCK_QUOTA_EXHAUSTED");
  });

  test("2. Scenario 2: Historical Career Readiness 3 times -> Blocked (0 remaining)", async () => {
    const uid = "user_career_3";
    createCandidate(uid);
    // Distinct signature caches
    addGuidanceCache(uid, "latest");
    addGuidanceCache(uid, "sig_111");
    addGuidanceCache(uid, "sig_222");
    addGuidanceCache(uid, "sig_333");

    const audit = await auditCandidateHistoricalAiUsage(db, uid);
    assert.equal(audit.assessmentCount, 0);
    assert.equal(audit.careerReadinessCount, 3);
    assert.equal(audit.combinedHistoricalCount, 3);
    assert.equal(audit.proposedUsageCount, 3);
    assert.equal(audit.remainingAttempts, 0);
    assert.equal(audit.isExhausted, true);
    assert.equal(audit.accessDecision, "BLOCK_QUOTA_EXHAUSTED");
  });

  test("3. Scenario 3: Assessment 2 + Career Readiness 1 -> Blocked (0 remaining, 3/3 reached)", async () => {
    const uid = "user_assess2_career1";
    createCandidate(uid);
    addAssessmentResult(uid, "res_1", "React", "Medium");
    addAssessmentResult(uid, "res_2", "Node.js", "Hard");
    addGuidanceCache(uid, "latest");

    const audit = await auditCandidateHistoricalAiUsage(db, uid);
    assert.equal(audit.assessmentCount, 2);
    assert.equal(audit.careerReadinessCount, 1);
    assert.equal(audit.combinedHistoricalCount, 3);
    assert.equal(audit.proposedUsageCount, 3);
    assert.equal(audit.remainingAttempts, 0);
    assert.equal(audit.isExhausted, true);
    assert.equal(audit.accessDecision, "BLOCK_QUOTA_EXHAUSTED");
  });

  test("4. Scenario 4: Assessment 2 + Career Readiness 0 -> Allowed (1 remaining)", async () => {
    const uid = "user_assess2_career0";
    createCandidate(uid);
    addAssessmentResult(uid, "res_1", "Python", "Easy");
    addAssessmentResult(uid, "res_2", "Django", "Medium");

    const audit = await auditCandidateHistoricalAiUsage(db, uid);
    assert.equal(audit.assessmentCount, 2);
    assert.equal(audit.careerReadinessCount, 0);
    assert.equal(audit.combinedHistoricalCount, 2);
    assert.equal(audit.proposedUsageCount, 2);
    assert.equal(audit.remainingAttempts, 1);
    assert.equal(audit.isExhausted, false);
    assert.equal(audit.accessDecision, "ALLOW_TRIAL");
  });

  test("5. Scenario 5: Assessment 1 + Career Readiness 1 -> Allowed (1 remaining)", async () => {
    const uid = "user_assess1_career1";
    createCandidate(uid);
    addAssessmentResult(uid, "res_1", "Go", "Medium");
    addGuidanceCache(uid, "latest");

    const audit = await auditCandidateHistoricalAiUsage(db, uid);
    assert.equal(audit.assessmentCount, 1);
    assert.equal(audit.careerReadinessCount, 1);
    assert.equal(audit.combinedHistoricalCount, 2);
    assert.equal(audit.proposedUsageCount, 2);
    assert.equal(audit.remainingAttempts, 1);
    assert.equal(audit.isExhausted, false);
    assert.equal(audit.accessDecision, "ALLOW_TRIAL");
  });

  test("6. Scenario 6: Paid subscriber with historical usage 3 -> Unlimited access (trial limit bypassed)", async () => {
    const uid = "user_paid_usage3";
    createCandidate(uid, {
      isPremium: true,
      subscriptionStatus: "active",
      subscriptionPlanId: "1_month_plan",
      subscriptionExpiryDate: new Date(now + 30 * 24 * 60 * 60 * 1000).toISOString(),
    });
    addAssessmentResult(uid, "res_1", "Java", "Hard");
    addAssessmentResult(uid, "res_2", "Spring", "Medium");
    addGuidanceCache(uid, "latest");

    const audit = await auditCandidateHistoricalAiUsage(db, uid);
    assert.equal(audit.isPaid, true);
    assert.equal(audit.isTrialActive, false);
    assert.equal(audit.combinedHistoricalCount, 3);
    assert.equal(audit.proposedUsageCount, 3);
    assert.equal(audit.remainingAttempts, 999);
    assert.equal(audit.isExhausted, false);
    assert.equal(audit.accessDecision, "ALLOW_PAID_BYPASS");
  });

  test("7. Safety: Dry run executes full audit without making any writes", async () => {
    const uid = "user_dry_run_test";
    createCandidate(uid);
    addAssessmentResult(uid, "res_1", "Swift", "Medium");

    const summary = await runHistoricalUsageMigration(db, { dryRun: true, candidateUids: [uid] });
    assert.equal(summary.dryRun, true);
    assert.equal(summary.totalExamined, 1);
    assert.equal(summary.usersCounterWillIncrease, 1);

    // Verify candidate doc was NOT touched
    const candidateDoc = await db.doc(`candidates/${uid}`).get();
    assert.equal(candidateDoc.data().trialAiUsageCount, undefined);
  });

  test("8. Live Migration: Commits verified counter and preserves all trial and subscription fields", async () => {
    const uid = "user_live_migration_test";
    createCandidate(uid);
    addAssessmentResult(uid, "res_1", "Kotlin", "Medium");
    addAssessmentResult(uid, "res_2", "Android", "Hard");

    const summary = await runHistoricalUsageMigration(db, { dryRun: false, candidateUids: [uid] });
    assert.equal(summary.dryRun, false);
    assert.equal(summary.usersCounterWillIncrease, 1);

    // Verify candidate doc was updated with exact proposed count
    const candidateDoc = await db.doc(`candidates/${uid}`).get();
    const data = candidateDoc.data();
    assert.equal(data.trialAiUsageCount, 2);
    // Preserved fields:
    assert.equal(data.trialStartDate, pastStartDate);
    assert.equal(data.trialExpiryDate, futureExpiry);
    assert.equal(data.subscriptionStatus, "trial");
    assert.equal(data.subscriptionPlanId, "free_trial_7d");
    assert.equal(data.hasUsedTrial, true);
    assert.equal(data.isPremium, true);
    // Migration metadata audit trail:
    assert.ok(data.historicalAiUsageMigration);
    assert.equal(data.historicalAiUsageMigration.migratedCount, 2);
  });

  test("9. Idempotency: Re-running live migration on already migrated users produces 0 changes", async () => {
    const uid = "user_idempotency_test";
    createCandidate(uid, { trialAiUsageCount: 2 });
    addAssessmentResult(uid, "res_1", "Docker", "Medium");
    addAssessmentResult(uid, "res_2", "K8s", "Hard");

    const summary = await runHistoricalUsageMigration(db, { dryRun: false, candidateUids: [uid] });
    assert.equal(summary.usersCounterWillIncrease, 0);

    const candidateDoc = await db.doc(`candidates/${uid}`).get();
    assert.equal(candidateDoc.data().trialAiUsageCount, 2);
  });

  test("10. Non-overwriting: A verified higher counter is never decreased by lower historical records", async () => {
    const uid = "user_higher_counter";
    // Candidate has verified count of 3, but only 1 historical assessment record exists
    createCandidate(uid, { trialAiUsageCount: 3 });
    addAssessmentResult(uid, "res_1", "Rust", "Hard");

    const audit = await auditCandidateHistoricalAiUsage(db, uid);
    assert.equal(audit.combinedHistoricalCount, 1);
    assert.equal(audit.existingTrialAiUsageCount, 3);
    assert.equal(audit.proposedUsageCount, 3); // Preserved at 3!
    assert.equal(audit.isExhausted, true);
  });

  test("11. Real-time Fallback: Unmigrated candidate calling reserveAiRequest is blocked if historical usage >= 3", async () => {
    const uid = "user_unmigrated_realtime";
    createCandidate(uid); // Missing trialAiUsageCount
    addAssessmentResult(uid, "res_1", "SQL", "Easy");
    addAssessmentResult(uid, "res_2", "NoSQL", "Medium");
    addGuidanceCache(uid, "latest"); // 2 + 1 = 3 uses!

    // Attempting to reserve a new assessment attempt:
    const reqId = "99999999-9999-4999-8999-999999999999";
    const res = await reserveAiRequest(db, {
      uid,
      requestId: reqId,
      feature: "assessment",
    });

    assert.equal(res.action, "QUOTA_EXHAUSTED");
    assert.equal(res.remainingAttempts, 0);
    assert.equal(res.isPaid, false);

    // Verify candidate doc received backfilled counter of 3 atomically
    const candidateDoc = await db.doc(`candidates/${uid}`).get();
    assert.equal(candidateDoc.data().trialAiUsageCount, 3);
  });

  test("12. Real-time Fallback: Unmigrated candidate with 1 use is allowed with 1 fewer remaining", async () => {
    const uid = "user_unmigrated_allow";
    createCandidate(uid); // Missing trialAiUsageCount
    addAssessmentResult(uid, "res_1", "TypeScript", "Medium"); // 1 historical use

    const reqId = "88888888-8888-4888-8888-888888888888";
    const res = await reserveAiRequest(db, {
      uid,
      requestId: reqId,
      feature: "assessment",
    });

    assert.equal(res.action, "PROCEED_TRIAL");
    // 1 historical used + 1 reserved now = 2 in use -> 1 attempt remaining
    assert.equal(res.remainingAttempts, 1);
    assert.equal(res.isPaid, false);

    // Verify candidate doc received backfilled counter of 1 atomically
    const candidateDoc = await db.doc(`candidates/${uid}`).get();
    assert.equal(candidateDoc.data().trialAiUsageCount, 1);
  });
});

