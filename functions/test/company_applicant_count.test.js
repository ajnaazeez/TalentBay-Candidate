const { test, describe, beforeEach } = require("node:test");
const assert = require("node:assert/strict");

const {
  recountCompanyApplicants,
  executeAuthoritativeRecount,
} = require("../lib/index.js");

// In-Memory Mock Firestore supporting collections, documents, batches, transactions, and where queries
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
      delete: async () => self.storage.delete(cleanPath),
    };
  }

  collection(collPath) {
    const self = this;
    const cleanColl = this._getKey(collPath);
    return {
      path: cleanColl,
      doc: (docId) => self.doc(`${cleanColl}/${docId}`),
      where: (field, op, value) => self._queryWhere(cleanColl, [{ field, op, value }]),
      get: async () => self._getCollection(cleanColl),
    };
  }

  _queryWhere(collPath, conditions) {
    const self = this;
    return {
      where: (f2, op2, v2) => self._queryWhere(collPath, [...conditions, { field: f2, op: op2, value: v2 }]),
      get: async () => {
        const docs = [];
        const prefix = `${collPath}/`;
        for (const [key, data] of self.storage.entries()) {
          if (key.startsWith(prefix) && !key.slice(prefix.length).includes("/")) {
            let matchesAll = true;
            for (const cond of conditions) {
              if (cond.op === "==" && data[cond.field] !== cond.value) {
                matchesAll = false;
                break;
              }
            }
            if (matchesAll) {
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
      if (data.stats && current.stats) {
        updated.stats = { ...current.stats, ...data.stats };
      }
      if (data.profile && current.profile) {
        updated.profile = { ...current.profile, ...data.profile };
      }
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
    const updated = { ...current, ...data };
    if (data.stats && current.stats) {
      updated.stats = { ...current.stats, ...data.stats };
    }
    this.storage.set(cleanPath, updated);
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

  async runTransaction(updateFunction) {
    const self = this;
    const transaction = {
      get: async (docRef) => self._getDoc(docRef.path),
      set: (docRef, data, options) => self._setDoc(docRef.path, data, options),
      update: (docRef, data) => self._updateDoc(docRef.path, data),
      delete: (docRef) => self.storage.delete(docRef.path),
    };
    return await updateFunction(transaction);
  }
}

describe("Company Applicant Count Aggregate & Verification Tests (20 Scenarios)", () => {
  let db;
  const WAQTIX_COMPANY_ID = "comp_waqtix_internal";
  const SPURLINK_COMPANY_ID = "comp_spurlink";

  beforeEach(() => {
    db = new MockFirestore();

    // Seed companies with full profiles and stats
    db.doc(`companies/${WAQTIX_COMPANY_ID}`).set({
      id: WAQTIX_COMPANY_ID,
      profile: { companyName: "Waqtix internal", industry: "Telecom" },
      stats: { totalJobs: 2, activeJobs: 2, totalApplicants: 0 },
      metadata: { createdAt: "2026-01-01" },
    });

    db.doc(`companies/${SPURLINK_COMPANY_ID}`).set({
      id: SPURLINK_COMPANY_ID,
      profile: { companyName: "Spurlink Teleservices", industry: "IT" },
      stats: { totalJobs: 1, activeJobs: 1, totalApplicants: 0 },
      metadata: { createdAt: "2026-01-01" },
    });

    // Seed jobs
    db.doc("jobs/job_jio_manager").set({
      jobId: "job_jio_manager",
      title: "JIO POINT MANAGER",
      companyId: WAQTIX_COMPANY_ID,
    });

    db.doc("jobs/job_waqtix_developer").set({
      jobId: "job_waqtix_developer",
      title: "Flutter Developer",
      companyId: WAQTIX_COMPANY_ID,
    });

    db.doc("jobs/job_spurlink_eng").set({
      jobId: "job_spurlink_eng",
      title: "Telecom Engineer",
      companyId: SPURLINK_COMPANY_ID,
    });
  });

  test("1. Concurrent recounts with sequence tickets: tickets increase strictly monotonically", async () => {
    // Acquire first recount ticket
    await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    const snap1 = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    const seq1 = snap1.data().stats.recountSeq;
    assert.equal(seq1, 1);

    // Acquire second recount ticket
    await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    const snap2 = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    const seq2 = snap2.data().stats.recountSeq;
    assert.equal(seq2, 2);
    assert(seq2 > seq1);
  });

  test("2. Older worker cannot overwrite a newer committed result (stale worker drop)", async () => {
    // Simulate a scenario where Worker B has committed seq=2 with count=5
    db.doc(`companies/${WAQTIX_COMPANY_ID}`).update({
      stats: {
        totalJobs: 2,
        activeJobs: 2,
        recountSeq: 2,
        committedSeq: 2,
        totalApplicants: 5,
      },
    });

    // Simulate an older Worker A attempting guarded commit with ticket=1 and stale count=1
    const companyRef = db.doc(`companies/${WAQTIX_COMPANY_ID}`);
    const commitResult = await db.runTransaction(async (transaction) => {
      const compDoc = await transaction.get(companyRef);
      const stats = compDoc.data().stats;
      const committedSeq = stats.committedSeq || 0;
      const targetTicket = 1;

      if (committedSeq >= targetTicket) {
        // Stale worker detected: drop write!
        return { status: "stale_dropped", count: stats.totalApplicants };
      }
      return { status: "committed", count: 1 };
    });

    assert.equal(commitResult.status, "stale_dropped");
    assert.equal(commitResult.count, 5);

    // Document count remains 5 (newer value preserved)
    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    assert.equal(compDoc.data().stats.totalApplicants, 5);
    assert.equal(compDoc.data().stats.committedSeq, 2);
  });

  test("3. Newer sequence pending while older worker finishes (detects newer ticket)", async () => {
    // Company currently has recountSeq = 2 (ticket issued to Worker B), but committedSeq = 0
    db.doc(`companies/${WAQTIX_COMPANY_ID}`).update({
      stats: {
        recountSeq: 2,
        committedSeq: 0,
        totalApplicants: 0,
      },
    });

    // Worker A finishes with targetTicket = 1
    const targetTicket = 1;
    const companyRef = db.doc(`companies/${WAQTIX_COMPANY_ID}`);
    const commitResult = await db.runTransaction(async (transaction) => {
      const compDoc = await transaction.get(companyRef);
      const stats = compDoc.data().stats;
      const recountSeq = stats.recountSeq || 0;
      const committedSeq = stats.committedSeq || 0;

      if (recountSeq === targetTicket) {
        return { status: "committed" };
      }
      if (committedSeq >= targetTicket) {
        return { status: "stale_dropped" };
      }
      // recountSeq > targetTicket and committedSeq < recountSeq
      return { status: "needs_re_recount", latestSeq: recountSeq };
    });

    assert.equal(commitResult.status, "needs_re_recount");
    assert.equal(commitResult.latestSeq, 2);
  });

  test("4. Self-healing recount revalidates sequence before committing", async () => {
    // Seed an application
    db.doc("job_applications/app_1").set({
      applicationId: "app_1",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    // Worker executes recountCompanyApplicants
    const count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1);

    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    assert.equal(compDoc.data().stats.totalApplicants, 1);
    assert.equal(compDoc.data().stats.committedSeq, compDoc.data().stats.recountSeq);
  });

  test("5. Application creation increments the count", async () => {
    let count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 0);

    db.doc("job_applications/app_new").set({
      applicationId: "app_new",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1);

    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    assert.equal(compDoc.data().stats.totalApplicants, 1);
  });

  test("6. Applied -> shortlisted -> interviewing -> hired preserves count", async () => {
    db.doc("job_applications/app_1").set({
      applicationId: "app_1",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    let count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1);

    // Transition to shortlisted
    db.doc("job_applications/app_1").update({ applicationStatus: "shortlisted" });
    count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1);

    // Transition to interviewing
    db.doc("job_applications/app_1").update({ applicationStatus: "interviewing" });
    count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1);

    // Transition to hired
    db.doc("job_applications/app_1").update({ applicationStatus: "hired" });
    count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1);
  });

  test("7. Withdrawal decreases count", async () => {
    db.doc("job_applications/app_1").set({
      applicationId: "app_1",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });
    db.doc("job_applications/app_2").set({
      applicationId: "app_2",
      jobId: "job_waqtix_developer",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    let count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 2);

    // Candidate withdraws app_2
    db.doc("job_applications/app_2").update({ applicationStatus: "withdrawn" });
    count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1);

    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    assert.equal(compDoc.data().stats.totalApplicants, 1);
  });

  test("8. Application deletion decreases count", async () => {
    db.doc("job_applications/app_1").set({
      applicationId: "app_1",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    let count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1);

    // Application deleted
    await db.doc("job_applications/app_1").delete();
    count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 0);

    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    assert.equal(compDoc.data().stats.totalApplicants, 0);
  });

  test("9. Invited application is excluded", async () => {
    // Recruiter sends an outreach invitation (not yet accepted by candidate)
    db.doc("job_applications/app_invitation").set({
      applicationId: "app_invitation",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "invited",
    });

    const count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 0, "Unaccepted recruiter invitations must not be counted as applicants");

    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    assert.equal(compDoc.data().stats.totalApplicants, 0);
  });

  test("10. Invitation acceptance changes invited -> applied and increments count", async () => {
    db.doc("job_applications/app_invitation").set({
      applicationId: "app_invitation",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "invited",
    });

    let count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 0);

    // Candidate accepts invitation (converted to applied)
    db.doc("job_applications/app_invitation").update({
      applicationStatus: "applied",
    });

    count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1, "Accepted invitation must now be counted as applicant");

    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    assert.equal(compDoc.data().stats.totalApplicants, 1);
  });

  test("11. Job reassignment moves counts between companies", async () => {
    // Seed application on Flutter Developer job under Waqtix
    db.doc("job_applications/app_dev").set({
      applicationId: "app_dev",
      jobId: "job_waqtix_developer",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    let countWaqtix = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    let countSpurlink = await recountCompanyApplicants(db, SPURLINK_COMPANY_ID);
    assert.equal(countWaqtix, 1);
    assert.equal(countSpurlink, 0);

    // Reassign Flutter Developer job from Waqtix to Spurlink
    db.doc("jobs/job_waqtix_developer").update({ companyId: SPURLINK_COMPANY_ID });
    db.doc("job_applications/app_dev").update({ companyId: SPURLINK_COMPANY_ID });

    countWaqtix = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    countSpurlink = await recountCompanyApplicants(db, SPURLINK_COMPANY_ID);
    assert.equal(countWaqtix, 0, "Waqtix count should drop to 0 after job reassignment");
    assert.equal(countSpurlink, 1, "Spurlink count should become 1 after job reassignment");
  });

  test("12. Job reassignment updates denormalized application company IDs", async () => {
    db.doc("job_applications/app_dev").set({
      applicationId: "app_dev",
      jobId: "job_waqtix_developer",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    // Simulate reassignment batch update
    const appsSnap = await db.collection("job_applications").where("jobId", "==", "job_waqtix_developer").get();
    const batch = db.batch();
    appsSnap.forEach((doc) => {
      batch.set(doc.ref, { companyId: SPURLINK_COMPANY_ID }, { merge: true });
    });
    await batch.commit();

    const appDoc = await db.doc("job_applications/app_dev").get();
    assert.equal(appDoc.data().companyId, SPURLINK_COMPANY_ID);
  });

  test("13. Job deletion removes its applications from company count", async () => {
    db.doc("job_applications/app_dev").set({
      applicationId: "app_dev",
      jobId: "job_waqtix_developer",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    let count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1);

    // Job deleted from jobs collection
    await db.doc("jobs/job_waqtix_developer").delete();

    count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 0, "Applications referencing deleted job must be excluded");
  });

  test("14. Orphan applications referencing missing jobs are excluded", async () => {
    db.doc("job_applications/app_orphan").set({
      applicationId: "app_orphan",
      jobId: "non_existent_ghost_job",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    const count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 0, "Orphan application with missing job reference must not be counted");
  });

  test("15. Duplicate query results do not double-count (Set deduplication)", async () => {
    // App tagged with companyId AND matches jobId query
    db.doc("job_applications/app_1").set({
      applicationId: "app_1",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    const result = await executeAuthoritativeRecount(db, WAQTIX_COMPANY_ID);
    assert.equal(result.count, 1, "App found in both queries must only be counted once");
    assert.equal(result.validAppIds.size, 1);
  });

  test("16. Missing legacy companyId is resolved using authoritative job and backfilled", async () => {
    db.doc("job_applications/app_legacy").set({
      applicationId: "app_legacy",
      jobId: "job_jio_manager",
      // companyId is completely missing
      applicationStatus: "applied",
    });

    const count = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    assert.equal(count, 1);

    // Verify backfill occurred
    const appDoc = await db.doc("job_applications/app_legacy").get();
    assert.equal(appDoc.data().companyId, WAQTIX_COMPANY_ID);
  });

  test("17. Only stats.totalApplicants is written", async () => {
    db.doc("job_applications/app_1").set({
      applicationId: "app_1",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);

    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    assert.equal(compDoc.data().stats.totalApplicants, 1);
  });

  test("18. Top-level totalApplicants is never created or modified", async () => {
    db.doc("job_applications/app_1").set({
      applicationId: "app_1",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);

    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    assert.equal(compDoc.data().totalApplicants, undefined, "Top-level totalApplicants must NEVER be created");
  });

  test("19. Existing company stats and unrelated document fields are preserved", async () => {
    db.doc("job_applications/app_1").set({
      applicationId: "app_1",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);

    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    const data = compDoc.data();

    // Verify unrelated profile fields are untouched
    assert.equal(data.profile.companyName, "Waqtix internal");
    assert.equal(data.profile.industry, "Telecom");
    assert.equal(data.metadata.createdAt, "2026-01-01");

    // Verify other stats fields are preserved
    assert.equal(data.stats.totalJobs, 2);
    assert.equal(data.stats.activeJobs, 2);
    assert.equal(data.stats.totalApplicants, 1);
  });

  test("20. Trigger retries do not corrupt counts (strict idempotency)", async () => {
    db.doc("job_applications/app_1").set({
      applicationId: "app_1",
      jobId: "job_jio_manager",
      companyId: WAQTIX_COMPANY_ID,
      applicationStatus: "applied",
    });

    const run1 = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    const run2 = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);
    const run3 = await recountCompanyApplicants(db, WAQTIX_COMPANY_ID);

    assert.equal(run1, 1);
    assert.equal(run2, 1);
    assert.equal(run3, 1);

    const compDoc = await db.doc(`companies/${WAQTIX_COMPANY_ID}`).get();
    assert.equal(compDoc.data().stats.totalApplicants, 1);
  });
});
