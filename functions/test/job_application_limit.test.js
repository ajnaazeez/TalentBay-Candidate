const { test, describe, beforeEach } = require("node:test");
const assert = require("node:assert/strict");

const {
  calculateWeeklyApplicationQuota,
  executeApplyJobTransaction,
  MAX_WEEKLY_JOB_APPLICATIONS,
  ONE_WEEK_MS,
} = require("../lib/job_applications.js");

// Mock Firestore with Transaction support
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
      throw new Error(`Document ${cleanPath} does not exist for update`);
    }
    const current = this.storage.get(cleanPath);
    this.storage.set(cleanPath, { ...current, ...data });
  }

  async runTransaction(updateFunction) {
    const stagedWrites = [];
    const transaction = {
      get: async (ref) => this._getDoc(ref.path),
      set: (ref, data, options) => {
        stagedWrites.push(() => this._setDoc(ref.path, data, options));
      },
      update: (ref, data) => {
        stagedWrites.push(() => this._updateDoc(ref.path, data));
      },
    };

    const result = await updateFunction(transaction);
    for (const write of stagedWrites) {
      write();
    }
    return result;
  }
}

describe("Job Application Weekly Limit & Quota Unit Tests", () => {
  let db;
  const testCandidateUid = "candidate_test_123";

  beforeEach(() => {
    db = new MockFirestore();
    // Initialize candidate record
    db._setDoc(`candidates/${testCandidateUid}`, {
      uid: testCandidateUid,
      firstName: "Test",
      lastName: "Applicant",
      email: "applicant@test.com",
      phoneNumber: "+919876543210",
      isPremium: false,
      subscriptionStatus: "none",
      hasUsedTrial: false,
      trialAiUsageCount: 0,
    });
  });

  describe("calculateWeeklyApplicationQuota() pure logic", () => {
    test("Fresh candidate has 0 used, 10 remaining, canApply = true", () => {
      const now = { toMillis: () => 1731800000000, toDate: () => new Date(1731800000000) };
      const quota = calculateWeeklyApplicationQuota(undefined, now);
      assert.equal(quota.currentCount, 0);
      assert.equal(quota.remaining, 10);
      assert.equal(quota.canApply, true);
      assert.equal(quota.isNewWindow, true);
    });

    test("Candidate with 4 applications in current active window", () => {
      const nowMillis = 1731800000000;
      const resetAtMillis = nowMillis + 3 * 24 * 60 * 60 * 1000; // 3 days remaining
      const candidateData = {
        weeklyApplicationsCount: 4,
        weeklyApplicationsResetAt: { toMillis: () => resetAtMillis, toDate: () => new Date(resetAtMillis) },
        weeklyApplicationsWindowStart: { toMillis: () => nowMillis - 4 * 24 * 60 * 60 * 1000 },
      };
      const now = { toMillis: () => nowMillis, toDate: () => new Date(nowMillis) };

      const quota = calculateWeeklyApplicationQuota(candidateData, now);
      assert.equal(quota.currentCount, 4);
      assert.equal(quota.remaining, 6);
      assert.equal(quota.canApply, true);
      assert.equal(quota.isNewWindow, false);
    });

    test("Candidate at 10 applications in current active window is blocked (canApply = false)", () => {
      const nowMillis = 1731800000000;
      const resetAtMillis = nowMillis + 2 * 24 * 60 * 60 * 1000;
      const candidateData = {
        weeklyApplicationsCount: 10,
        weeklyApplicationsResetAt: { toMillis: () => resetAtMillis, toDate: () => new Date(resetAtMillis) },
      };
      const now = { toMillis: () => nowMillis, toDate: () => new Date(nowMillis) };

      const quota = calculateWeeklyApplicationQuota(candidateData, now);
      assert.equal(quota.currentCount, 10);
      assert.equal(quota.remaining, 0);
      assert.equal(quota.canApply, false);
    });

    test("Candidate whose 7-day window has expired automatically resets to 0 used", () => {
      const nowMillis = 1731800000000;
      const pastResetAtMillis = nowMillis - 1000; // expired 1s ago
      const candidateData = {
        weeklyApplicationsCount: 10,
        weeklyApplicationsResetAt: { toMillis: () => pastResetAtMillis, toDate: () => new Date(pastResetAtMillis) },
      };
      const now = { toMillis: () => nowMillis, toDate: () => new Date(nowMillis) };

      const quota = calculateWeeklyApplicationQuota(candidateData, now);
      assert.equal(quota.currentCount, 0);
      assert.equal(quota.remaining, 10);
      assert.equal(quota.canApply, true);
      assert.equal(quota.isNewWindow, true);
    });
  });

  describe("executeApplyJobTransaction() Integration Scenarios", () => {
    test("1. Candidate can apply for 10 jobs in a week", async () => {
      for (let i = 1; i <= 10; i++) {
        const jobId = `job_${i}`;
        db._setDoc(`jobs/${jobId}`, {
          jobId,
          roleName: `Role ${i}`,
          companyId: `company_${i}`,
          recruiterId: "recruiter_test",
        });

        const res = await executeApplyJobTransaction(db, testCandidateUid, {
          jobId,
          resumeUrl: "https://talentbay.app/resume.pdf",
        });

        assert.equal(res.success, true);
        assert.equal(res.weeklyApplicationsCount, i);
        assert.equal(res.remainingWeeklyApplications, 10 - i);

        // Verify application document created
        const app = db._getDoc(`job_applications/${jobId}_${testCandidateUid}`);
        assert.equal(app.exists, true);
        assert.equal(app.data().applicationStatus, "applied");
      }

      // Verify candidate record counter in Firestore
      const cand = db._getDoc(`candidates/${testCandidateUid}`);
      assert.equal(cand.data().weeklyApplicationsCount, 10);
    });

    test("2. 11th application in the same week is rejected with resource-exhausted", async () => {
      // First submit 10 applications
      for (let i = 1; i <= 10; i++) {
        const jobId = `job_${i}`;
        db._setDoc(`jobs/${jobId}`, {
          jobId,
          roleName: `Role ${i}`,
          companyId: "company_1",
          recruiterId: "recruiter_1",
        });
        await executeApplyJobTransaction(db, testCandidateUid, { jobId });
      }

      // Setup 11th job
      db._setDoc("jobs/job_11", {
        jobId: "job_11",
        roleName: "Role 11",
        companyId: "company_1",
        recruiterId: "recruiter_1",
      });

      // Attempt 11th application
      await assert.rejects(
        async () => {
          await executeApplyJobTransaction(db, testCandidateUid, { jobId: "job_11" });
        },
        (err) => {
          assert.match(err.message, /Weekly application limit reached \(10\/10\)/);
          return true;
        }
      );

      // Verify 11th application was NOT created
      const app11 = db._getDoc(`job_applications/job_11_${testCandidateUid}`);
      assert.equal(app11.exists, false);

      // Candidate count remains 10
      const cand = db._getDoc(`candidates/${testCandidateUid}`);
      assert.equal(cand.data().weeklyApplicationsCount, 10);
    });

    test("3. Duplicate application is rejected and does NOT consume quota", async () => {
      const jobId = "job_unique";
      db._setDoc(`jobs/${jobId}`, { jobId, roleName: "Software Engineer", companyId: "c1" });

      // First application succeeds
      const res1 = await executeApplyJobTransaction(db, testCandidateUid, { jobId });
      assert.equal(res1.weeklyApplicationsCount, 1);

      // Duplicate application to same job
      await assert.rejects(
        async () => {
          await executeApplyJobTransaction(db, testCandidateUid, { jobId });
        },
        (err) => {
          assert.match(err.message, /already applied/);
          return true;
        }
      );

      // Quota must remain 1, NOT incremented to 2!
      const cand = db._getDoc(`candidates/${testCandidateUid}`);
      assert.equal(cand.data().weeklyApplicationsCount, 1);
    });

    test("4. Non-existent job application fails and does NOT consume quota", async () => {
      await assert.rejects(
        async () => {
          await executeApplyJobTransaction(db, testCandidateUid, { jobId: "non_existent_job" });
        },
        (err) => {
          assert.match(err.message, /does not exist/);
          return true;
        }
      );

      // Candidate count remains untouched (undefined or 0)
      const cand = db._getDoc(`candidates/${testCandidateUid}`);
      assert.equal(cand.data().weeklyApplicationsCount, undefined);
    });

    test("5. Automatic weekly reset allows another 10 applications after 7 days", async () => {
      const pastStart = new Date(Date.now() - 8 * 24 * 60 * 60 * 1000); // 8 days ago
      const pastReset = new Date(Date.now() - 1 * 24 * 60 * 60 * 1000); // expired 1 day ago

      // Candidate reached 10 applications last week
      db._updateDoc(`candidates/${testCandidateUid}`, {
        weeklyApplicationsCount: 10,
        weeklyApplicationsWindowStart: pastStart.toISOString(),
        weeklyApplicationsResetAt: pastReset.toISOString(),
      });

      // Submit application after weekly expiry
      db._setDoc("jobs/new_week_job_1", {
        jobId: "new_week_job_1",
        roleName: "New Week Role",
        companyId: "c_new",
      });

      const res = await executeApplyJobTransaction(db, testCandidateUid, {
        jobId: "new_week_job_1",
      });

      assert.equal(res.success, true);
      // Count has reset to 1 (first application of the new week)
      assert.equal(res.weeklyApplicationsCount, 1);
      assert.equal(res.remainingWeeklyApplications, 9);

      const cand = db._getDoc(`candidates/${testCandidateUid}`);
      assert.equal(cand.data().weeklyApplicationsCount, 1);
    });

    test("6. Candidate's existing subscription, trial, and AI usage fields remain untouched", async () => {
      // Configure candidate with specific trial & AI counts
      db._updateDoc(`candidates/${testCandidateUid}`, {
        isPremium: false,
        subscriptionStatus: "trial",
        subscriptionPlanId: "free_trial_7d",
        hasUsedTrial: true,
        trialStartDate: "2026-11-10T00:00:00.000Z",
        trialExpiryDate: "2026-11-17T00:00:00.000Z",
        trialAiUsageCount: 2,
      });

      db._setDoc("jobs/job_check_fields", {
        jobId: "job_check_fields",
        roleName: "Designer",
        companyId: "c_design",
      });

      await executeApplyJobTransaction(db, testCandidateUid, { jobId: "job_check_fields" });

      const cand = db._getDoc(`candidates/${testCandidateUid}`).data();
      assert.equal(cand.subscriptionStatus, "trial");
      assert.equal(cand.subscriptionPlanId, "free_trial_7d");
      assert.equal(cand.hasUsedTrial, true);
      assert.equal(cand.trialStartDate, "2026-11-10T00:00:00.000Z");
      assert.equal(cand.trialExpiryDate, "2026-11-17T00:00:00.000Z");
      assert.equal(cand.trialAiUsageCount, 2); // strictly unchanged!
      assert.equal(cand.weeklyApplicationsCount, 1);
    });
  });
});
