const { test, describe, beforeEach } = require("node:test");
const assert = require("node:assert/strict");

const {
  applyForJob,
  calculateWeeklyApplicationQuota,
  executeApplyJobTransaction,
  MAX_WEEKLY_JOB_APPLICATIONS,
  ONE_WEEK_MS,
} = require("../lib/job_applications.js");
const { onJobApplicationWritten } = require("../lib/index.js");

// Mock Firestore with serialized Transaction support for concurrency tests
class MockFirestore {
  constructor() {
    this.storage = new Map();
    this._txQueue = Promise.resolve();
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

  runTransaction(updateFunction) {
    const run = async () => {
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
    };

    const queued = this._txQueue.then(run, run);
    this._txQueue = queued.catch(() => {});
    return queued;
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
    test("Fresh candidate has 0 used, unlimited remaining (null), canApply = true", () => {
      const now = { toMillis: () => 1731800000000, toDate: () => new Date(1731800000000) };
      const quota = calculateWeeklyApplicationQuota(undefined, now);
      assert.equal(quota.currentCount, 0);
      assert.equal(quota.remaining, null);
      assert.equal(quota.canApply, true);
      assert.equal(quota.isNewWindow, true);
    });

    test("Candidate with 4 applications in current active window has unlimited access", () => {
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
      assert.equal(quota.remaining, null);
      assert.equal(quota.canApply, true);
      assert.equal(quota.isNewWindow, false);
    });

    test("Candidate at 10 or more applications in current active window is NOT blocked (canApply = true)", () => {
      const nowMillis = 1731800000000;
      const resetAtMillis = nowMillis + 2 * 24 * 60 * 60 * 1000;
      const candidateData = {
        weeklyApplicationsCount: 15,
        weeklyApplicationsResetAt: { toMillis: () => resetAtMillis, toDate: () => new Date(resetAtMillis) },
      };
      const now = { toMillis: () => nowMillis, toDate: () => new Date(nowMillis) };

      const quota = calculateWeeklyApplicationQuota(candidateData, now);
      assert.equal(quota.currentCount, 15);
      assert.equal(quota.remaining, null);
      assert.equal(quota.canApply, true);
    });

    test("Candidate whose 7-day tracking window has expired resets analytics count to 0", () => {
      const nowMillis = 1731800000000;
      const pastResetAtMillis = nowMillis - 1000; // expired 1s ago
      const candidateData = {
        weeklyApplicationsCount: 10,
        weeklyApplicationsResetAt: { toMillis: () => pastResetAtMillis, toDate: () => new Date(pastResetAtMillis) },
      };
      const now = { toMillis: () => nowMillis, toDate: () => new Date(nowMillis) };

      const quota = calculateWeeklyApplicationQuota(candidateData, now);
      assert.equal(quota.currentCount, 0);
      assert.equal(quota.remaining, null);
      assert.equal(quota.canApply, true);
      assert.equal(quota.isNewWindow, true);
    });
  });

  describe("executeApplyJobTransaction() Integration Scenarios", () => {
    test("1. Candidate can apply for 15+ jobs in a week without any weekly cap", async () => {
      for (let i = 1; i <= 15; i++) {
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
        assert.equal(res.remainingWeeklyApplications, null);

        // Verify application document created
        const app = db._getDoc(`job_applications/${jobId}_${testCandidateUid}`);
        assert.equal(app.exists, true);
        assert.equal(app.data().applicationStatus, "applied");
      }

      // Verify candidate analytics counter incremented smoothly past 10
      const cand = db._getDoc(`candidates/${testCandidateUid}`);
      assert.equal(cand.data().weeklyApplicationsCount, 15);
    });

    test("2. Candidate already at 10 applications in the same week can still apply to 11th+ job", async () => {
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

      const res11 = await executeApplyJobTransaction(db, testCandidateUid, { jobId: "job_11" });
      assert.equal(res11.success, true);
      assert.equal(res11.weeklyApplicationsCount, 11);

      // Verify 11th application was created
      const app11 = db._getDoc(`job_applications/job_11_${testCandidateUid}`);
      assert.equal(app11.exists, true);

      // Candidate count updated cleanly
      const cand = db._getDoc(`candidates/${testCandidateUid}`);
      assert.equal(cand.data().weeklyApplicationsCount, 11);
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

    test("5. Automatic weekly tracking rollover resets analytics count after 7 days", async () => {
      const pastStart = new Date(Date.now() - 8 * 24 * 60 * 60 * 1000); // 8 days ago
      const pastReset = new Date(Date.now() - 1 * 24 * 60 * 60 * 1000); // expired 1 day ago

      // Candidate had 10 applications last week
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
      // Count has rolled over to 1 (first application of the new tracking window)
      assert.equal(res.weeklyApplicationsCount, 1);
      assert.equal(res.remainingWeeklyApplications, null);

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

    test("7. 1st, 10th, 11th, and 20th applications in the same active week all succeed", async () => {
      assert.equal(MAX_WEEKLY_JOB_APPLICATIONS, null);
      for (let i = 1; i <= 20; i++) {
        const jobId = `unlimited_job_${i}`;
        db._setDoc(`jobs/${jobId}`, {
          jobId,
          roleName: `Engineer ${i}`,
          companyId: `comp_${i}`,
          recruiterId: `rec_${i}`,
          status: "active",
          isActive: true,
        });

        const res = await executeApplyJobTransaction(db, testCandidateUid, { jobId });
        assert.equal(res.success, true);
        assert.equal(res.weeklyApplicationsCount, i);
        assert.equal(res.remainingWeeklyApplications, null);
      }

      assert.equal(db._getDoc(`job_applications/unlimited_job_1_${testCandidateUid}`).exists, true);
      assert.equal(db._getDoc(`job_applications/unlimited_job_10_${testCandidateUid}`).exists, true);
      assert.equal(db._getDoc(`job_applications/unlimited_job_11_${testCandidateUid}`).exists, true);
      assert.equal(db._getDoc(`job_applications/unlimited_job_20_${testCandidateUid}`).exists, true);
    });

    test("8. Legacy candidate doc with count >= 10 and future reset date still allows 11th+ applications", async () => {
      const futureReset = new Date(Date.now() + 5 * 24 * 60 * 60 * 1000).toISOString();
      db._updateDoc(`candidates/${testCandidateUid}`, {
        weeklyApplicationsCount: 10,
        weeklyApplicationsWindowStart: new Date(Date.now() - 2 * 24 * 60 * 60 * 1000).toISOString(),
        weeklyApplicationsResetAt: futureReset,
      });

      db._setDoc("jobs/legacy_11", {
        jobId: "legacy_11",
        roleName: "Backend Developer",
        companyId: "comp_legacy",
        recruiterId: "rec_legacy",
      });

      const res = await executeApplyJobTransaction(db, testCandidateUid, { jobId: "legacy_11" });
      assert.equal(res.success, true);
      assert.equal(res.weeklyApplicationsCount, 11);
      assert.equal(res.remainingWeeklyApplications, null);
      assert.equal(db._getDoc(`job_applications/legacy_11_${testCandidateUid}`).exists, true);
    });

    test("9. Unauthorized/unauthenticated requests to applyForJob callable are rejected", async () => {
      await assert.rejects(
        () => applyForJob.run({ auth: null, data: { jobId: "job_1" } }),
        (err) => {
          assert.equal(err.code, "unauthenticated");
          assert.match(err.message, /must be signed in/i);
          return true;
        }
      );
    });

    test("10. Closed or inactive jobs are rejected cleanly with failed-precondition", async () => {
      db._setDoc("jobs/closed_job", {
        jobId: "closed_job",
        roleName: "Closed Role",
        companyId: "comp_closed",
        status: "closed",
      });
      db._setDoc("jobs/inactive_job", {
        jobId: "inactive_job",
        roleName: "Inactive Role",
        companyId: "comp_inactive",
        isActive: false,
      });

      await assert.rejects(
        () => executeApplyJobTransaction(db, testCandidateUid, { jobId: "closed_job" }),
        (err) => {
          assert.equal(err.code, "failed-precondition");
          return true;
        }
      );
      await assert.rejects(
        () => executeApplyJobTransaction(db, testCandidateUid, { jobId: "inactive_job" }),
        (err) => {
          assert.equal(err.code, "failed-precondition");
          return true;
        }
      );
    });

    test("11. Preserves recruiter visibility fields, trigger exports, and concurrent duplicate protection", async () => {
      assert.equal(typeof onJobApplicationWritten, "function");
      assert.equal(typeof applyForJob, "function");

      db._setDoc("jobs/concurrent_job", {
        jobId: "concurrent_job",
        roleName: "Platform Engineer",
        companyId: "auth_comp_99",
        recruiterId: "auth_rec_77",
        status: "active",
      });

      const results = await Promise.allSettled([
        executeApplyJobTransaction(db, testCandidateUid, {
          jobId: "concurrent_job",
          companyId: "spoofed_company",
          recruiterId: "spoofed_recruiter",
        }),
        executeApplyJobTransaction(db, testCandidateUid, { jobId: "concurrent_job" }),
      ]);

      const fulfilled = results.filter((r) => r.status === "fulfilled");
      const rejected = results.filter((r) => r.status === "rejected");

      assert.equal(fulfilled.length, 1);
      assert.equal(rejected.length, 1);
      assert.equal(rejected[0].reason.code, "already-exists");

      const appDoc = db._getDoc(`job_applications/concurrent_job_${testCandidateUid}`).data();
      assert.equal(appDoc.companyId, "auth_comp_99");
      assert.equal(appDoc.recruiterId, "auth_rec_77");
      assert.equal(appDoc.candidateId, testCandidateUid);
      assert.equal(appDoc.jobId, "concurrent_job");
      assert.equal(appDoc.applicationStatus, "applied");
      assert.ok(appDoc.appliedAt);
      assert.equal(db._getDoc(`candidates/${testCandidateUid}`).data().weeklyApplicationsCount, 1);
    });
  });
});
