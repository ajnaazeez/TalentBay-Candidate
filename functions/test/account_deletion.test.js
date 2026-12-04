const { test, describe, beforeEach } = require("node:test");
const assert = require("node:assert/strict");

const {
  executeCandidateAccountDeletion,
  extractOwnedStoragePath,
  resolveAccountDeletionRole,
  isStorageNotFoundError,
} = require("../lib/account_deletion.js");

class MockFirestore {
  constructor() {
    this.docs = new Map();
    this.batchCommits = 0;
  }

  _clean(path) {
    return path.replace(/^\/+|\/+$/g, "");
  }

  doc(path) {
    const cleanPath = this._clean(path);
    const self = this;
    return {
      path: cleanPath,
      id: cleanPath.split("/").pop(),
      collection: (sub) => self.collection(`${cleanPath}/${sub}`),
      get: async () => self._getDoc(cleanPath),
      delete: async () => {
        self.docs.delete(cleanPath);
      },
    };
  }

  collection(collPath) {
    const cleanColl = this._clean(collPath);
    const self = this;
    const filters = [];

    const runQuery = async () => {
      const prefix = `${cleanColl}/`;
      const matched = [];
      for (const [docPath, data] of self.docs.entries()) {
        if (!docPath.startsWith(prefix)) continue;
        const remainder = docPath.slice(prefix.length);
        // Only direct children of this collection (exclude deeper subcollections)
        if (remainder.includes("/")) continue;

        let ok = true;
        for (const f of filters) {
          const val = data[f.field];
          if (f.op === "==" && val !== f.value) ok = false;
          if (f.op === "array-contains" && (!Array.isArray(val) || !val.includes(f.value))) {
            ok = false;
          }
        }
        if (ok) {
          matched.push({
            id: remainder,
            ref: self.doc(docPath),
            data: () => ({ ...data }),
          });
        }
      }
      return { docs: matched };
    };

    const queryObj = {
      path: cleanColl,
      doc: (id) => self.doc(`${cleanColl}/${id}`),
      where: (field, op, value) => {
        filters.push({ field, op, value });
        return queryObj;
      },
      get: runQuery,
    };

    return queryObj;
  }

  _getDoc(cleanPath) {
    const exists = this.docs.has(cleanPath);
    const data = exists ? { ...this.docs.get(cleanPath) } : undefined;
    return {
      exists,
      id: cleanPath.split("/").pop(),
      ref: this.doc(cleanPath),
      data: () => (data ? { ...data } : undefined),
    };
  }

  seed(path, data) {
    this.docs.set(this._clean(path), { ...data });
  }

  batch() {
    const self = this;
    const ops = [];
    return {
      delete(ref) {
        ops.push(() => self.docs.delete(ref.path));
      },
      async commit() {
        self.batchCommits++;
        for (const op of ops) op();
      },
    };
  }
}

class MockStorageBucket {
  constructor(initialPaths = []) {
    this.files = new Set(initialPaths);
    this.deletedCalls = [];
  }

  async getFiles({ prefix }) {
    const matched = [];
    for (const name of this.files) {
      if (name.startsWith(prefix)) {
        matched.push({
          name,
          delete: async () => {
            this.deletedCalls.push(name);
            this.files.delete(name);
          },
        });
      }
    }
    return [matched];
  }

  file(name) {
    return {
      name,
      delete: async () => {
        if (!this.files.has(name)) {
          throw new Error(`No such object: ${name}`);
        }
        this.deletedCalls.push(name);
        this.files.delete(name);
      },
    };
  }
}

class MockAuth {
  constructor(initialUids = []) {
    this.users = new Set(initialUids);
    this.deletedUids = [];
  }

  async deleteUser(uid) {
    if (!this.users.has(uid)) {
      const err = new Error("User not found");
      err.code = "auth/user-not-found";
      throw err;
    }
    this.users.delete(uid);
    this.deletedUids.push(uid);
  }
}

describe("Candidate Account Deletion Backend Tests", () => {
  const uid = "cand_abc_123";
  const otherUid = "cand_other_999";
  let db;
  let bucket;
  let auth;

  beforeEach(() => {
    db = new MockFirestore();
    bucket = new MockStorageBucket([
      `candidates/${uid}/profile/profile_${uid}.jpg`,
      `candidates/${uid}/resumes/1700000_resume.pdf`,
      `candidates/${otherUid}/resumes/keep_me.pdf`,
    ]);
    auth = new MockAuth([uid, otherUid]);

    // Target candidate data
    db.seed(`users/${uid}`, { role: "candidate", email: "Cand@Test.com" });
    db.seed(`candidates/${uid}`, {
      uid,
      email: "Cand@Test.com",
      resumeUrl: `https://firebasestorage.googleapis.com/v0/b/talent-bay-d0b92.firebasestorage.app/o/${encodeURIComponent(`candidates/${uid}/resumes/1700000_resume.pdf`)}?alt=media`,
      photoUrl: `https://firebasestorage.googleapis.com/v0/b/talent-bay-d0b92.firebasestorage.app/o/${encodeURIComponent(`candidates/${uid}/profile/profile_${uid}.jpg`)}?alt=media`,
    });
    db.seed(`candidates/${uid}/generated_cvs/latest`, { id: "latest" });
    db.seed(`candidates/${uid}/generated_cvs/cv_1`, { id: "cv_1" });
    db.seed(`candidates/${uid}/ai_requests/req_1`, { feature: "career_readiness" });
    db.seed(`candidates/${uid}/ai_requests/req_1/payload/response`, { score: 85 });
    db.seed(`candidates/${uid}/guidance_cache/role_1`, { role: "Flutter Developer" });
    db.seed(`candidates/${uid}/payments/pay_1`, { plan: "1_month", signature: "sig_1" });
    db.seed(`job_applications/job_1_${uid}`, { candidateId: uid, jobId: "job_1" });
    db.seed(`assessmentResults/res_1`, { candidateId: uid, skill: "Flutter" });
    db.seed(`chats/chat_1`, {
      candidateId: uid,
      recruiterId: "rec_1",
      participantIds: [uid, "rec_1"],
    });
    db.seed(`chats/chat_1/messages/msg_1`, { senderId: uid, text: "Hi" });
    db.seed(`chats/chat_1/messages/msg_2`, { senderId: "rec_1", text: "Hello" });
    db.seed(`notification_candidate/notif_c_1`, { candidateId: uid, title: "Update" });
    db.seed(`notifications/notif_u_1`, { userId: uid, title: "Alert" });
    db.seed(`email_otps/cand@test.com`, { email: "cand@test.com", code: "123456" });

    // Preserved & unrelated records
    db.seed(`candidates/${otherUid}`, { uid: otherUid, email: "other@test.com" });
    db.seed(`candidates/${otherUid}/ai_requests/other_req`, { feature: "cv" });
    db.seed(`candidates/${otherUid}/guidance_cache/other_role`, { role: "QA" });
    db.seed(`candidates/${otherUid}/payments/other_pay`, { plan: "3_months" });
    db.seed(`users/${otherUid}`, { role: "candidate", email: "other@test.com" });
    db.seed(`job_applications/job_1_${otherUid}`, { candidateId: otherUid, jobId: "job_1" });
    db.seed(`jobs/job_1`, { jobId: "job_1", roleName: "Engineer" });
    db.seed(`companies/comp_1`, { companyId: "comp_1" });
    db.seed(`payment_transactions/order_1`, { userId: uid, amount: 39900 });
  });

  test("extractOwnedStoragePath strictly allows only paths under candidates/{uid}/", () => {
    const ownedUrl = `https://firebasestorage.googleapis.com/v0/b/bucket/o/${encodeURIComponent(`candidates/${uid}/resumes/cv.pdf`)}?alt=media`;
    const foreignUrl = `https://firebasestorage.googleapis.com/v0/b/bucket/o/${encodeURIComponent(`candidates/${otherUid}/resumes/cv.pdf`)}?alt=media`;

    assert.equal(
      extractOwnedStoragePath(ownedUrl, uid),
      `candidates/${uid}/resumes/cv.pdf`
    );
    assert.equal(extractOwnedStoragePath(foreignUrl, uid), null);
    assert.equal(extractOwnedStoragePath("company_logos/logo.png", uid), null);
  });

  test("deletes all candidate Firestore docs, subcollections, Storage files, and Auth while preserving unrelated & billing data", async () => {
    const summary = await executeCandidateAccountDeletion({
      db,
      bucket,
      auth,
      userId: uid,
    });

    assert.equal(summary.success, true);
    assert.equal(summary.role, "candidate");
    assert.deepEqual(summary.deletedCounts, {
      generatedCvs: 2,
      aiRequests: 1,
      aiRequestPayloads: 1,
      guidanceCache: 1,
      candidatePayments: 1,
      applications: 1,
      assessments: 1,
      chats: 1,
      messages: 2,
      notifications: 2,
      storageFiles: 2,
    });

    // Candidate records & OTP deleted
    assert.equal(db.docs.has(`users/${uid}`), false);
    assert.equal(db.docs.has(`candidates/${uid}`), false);
    assert.equal(db.docs.has(`candidates/${uid}/generated_cvs/latest`), false);
    assert.equal(db.docs.has(`candidates/${uid}/generated_cvs/cv_1`), false);
    assert.equal(db.docs.has(`candidates/${uid}/ai_requests/req_1`), false);
    assert.equal(db.docs.has(`candidates/${uid}/ai_requests/req_1/payload/response`), false);
    assert.equal(db.docs.has(`candidates/${uid}/guidance_cache/role_1`), false);
    assert.equal(db.docs.has(`candidates/${uid}/payments/pay_1`), false);
    assert.equal(db.docs.has(`job_applications/job_1_${uid}`), false);
    assert.equal(db.docs.has(`assessmentResults/res_1`), false);
    assert.equal(db.docs.has(`chats/chat_1`), false);
    assert.equal(db.docs.has(`chats/chat_1/messages/msg_1`), false);
    assert.equal(db.docs.has(`chats/chat_1/messages/msg_2`), false);
    assert.equal(db.docs.has(`notification_candidate/notif_c_1`), false);
    assert.equal(db.docs.has(`notifications/notif_u_1`), false);
    assert.equal(db.docs.has(`email_otps/cand@test.com`), false);

    // Storage owned files deleted; other users preserved
    assert.equal(bucket.files.has(`candidates/${uid}/profile/profile_${uid}.jpg`), false);
    assert.equal(bucket.files.has(`candidates/${uid}/resumes/1700000_resume.pdf`), false);
    assert.equal(bucket.files.has(`candidates/${otherUid}/resumes/keep_me.pdf`), true);

    // Auth user deleted
    assert.equal(auth.users.has(uid), false);
    assert.equal(auth.users.has(otherUid), true);

    // Statutory payment invoices & unrelated records preserved
    assert.equal(db.docs.has(`payment_transactions/order_1`), true);
    assert.equal(db.docs.has(`jobs/job_1`), true);
    assert.equal(db.docs.has(`companies/comp_1`), true);
    assert.equal(db.docs.has(`candidates/${otherUid}`), true);
    assert.equal(db.docs.has(`candidates/${otherUid}/ai_requests/other_req`), true);
    assert.equal(db.docs.has(`candidates/${otherUid}/guidance_cache/other_role`), true);
    assert.equal(db.docs.has(`candidates/${otherUid}/payments/other_pay`), true);
    assert.equal(db.docs.has(`job_applications/job_1_${otherUid}`), true);
  });

  test("aborts before deleting Firestore or Auth when Storage throws a non-404 error", async () => {
    const failingBucket = {
      async getFiles({ prefix }) {
        return [[{
          name: `${prefix}resumes/1700000_resume.pdf`,
          delete: async () => {
            const err = new Error("Permission denied on bucket object");
            err.code = "storage/unauthorized";
            throw err;
          },
        }]];
      },
      file: bucket.file.bind(bucket),
    };

    await assert.rejects(
      () =>
        executeCandidateAccountDeletion({
          db,
          bucket: failingBucket,
          auth,
          userId: uid,
        }),
      /Failed to delete candidate storage files/
    );

    // Firestore and Auth remain untouched so user can retry
    assert.equal(db.docs.has(`candidates/${uid}`), true);
    assert.equal(db.docs.has(`users/${uid}`), true);
    assert.equal(auth.users.has(uid), true);
  });

  test("ignores confirmed Storage 404/not-found errors and finishes deletion", async () => {
    const staleBucket = {
      async getFiles() {
        return [[]];
      },
      file(name) {
        return {
          name,
          delete: async () => {
            const err = new Error(`No such object: ${name}`);
            err.code = 404;
            throw err;
          },
        };
      },
    };

    assert.equal(isStorageNotFoundError({ code: 404 }), true);
    assert.equal(isStorageNotFoundError({ code: "storage/object-not-found" }), true);
    assert.equal(isStorageNotFoundError({ code: "storage/unauthorized", message: "Denied" }), false);

    const summary = await executeCandidateAccountDeletion({
      db,
      bucket: staleBucket,
      auth,
      userId: uid,
    });

    assert.equal(summary.success, true);
    assert.equal(db.docs.has(`candidates/${uid}`), false);
    assert.equal(auth.users.has(uid), false);
  });

  test("completes safely on retry even after candidate/user Firestore docs were already deleted", async () => {
    let failAuthOnce = true;
    const flakyAuth = {
      async deleteUser(targetUid) {
        if (failAuthOnce) {
          failAuthOnce = false;
          throw new Error("Transient Firebase Auth error");
        }
        return auth.deleteUser(targetUid);
      },
    };

    // First attempt deletes Firestore docs & Storage, then fails at Auth
    await assert.rejects(
      () =>
        executeCandidateAccountDeletion({
          db,
          bucket,
          auth: flakyAuth,
          userId: uid,
          userEmail: "cand@test.com",
        }),
      /Failed to delete authentication user record/
    );
    assert.equal(auth.users.has(uid), true);

    // Role routing must still choose candidate (never recruiter) on retry when docs are gone
    assert.equal(
      resolveAccountDeletionRole({
        userRole: undefined,
        hasRecruiterDoc: false,
        hasCandidateDoc: false,
      }),
      "candidate"
    );

    // Retry succeeds idempotently and removes Auth record
    const retrySummary = await executeCandidateAccountDeletion({
      db,
      bucket,
      auth: flakyAuth,
      userId: uid,
      userEmail: "cand@test.com",
    });

    assert.equal(retrySummary.success, true);
    assert.equal(auth.users.has(uid), false);
  });

  test("resolveAccountDeletionRole routes recruiter and candidate accounts accurately", () => {
    assert.equal(
      resolveAccountDeletionRole({
        userRole: "candidate",
        hasRecruiterDoc: false,
        hasCandidateDoc: true,
      }),
      "candidate"
    );
    assert.equal(
      resolveAccountDeletionRole({
        userRole: "recruiter",
        hasRecruiterDoc: true,
        hasCandidateDoc: false,
      }),
      "recruiter"
    );
    assert.equal(
      resolveAccountDeletionRole({
        userRole: "",
        hasRecruiterDoc: true,
        hasCandidateDoc: false,
      }),
      "recruiter"
    );
    assert.equal(
      resolveAccountDeletionRole({
        userRole: "",
        hasRecruiterDoc: false,
        hasCandidateDoc: false,
      }),
      "candidate"
    );
  });

  test("chunks batch commits cleanly when candidate has > 400 associated records", async () => {
    for (let i = 0; i < 450; i++) {
      db.seed(`assessmentResults/bulk_${i}`, { candidateId: uid, skill: `Skill_${i}` });
    }

    const summary = await executeCandidateAccountDeletion({
      db,
      bucket,
      auth,
      userId: uid,
    });

    assert.equal(summary.deletedCounts.assessments, 451);
    assert.ok(db.batchCommits >= 2, "Expected multiple chunked batch commits");
    assert.equal(db.docs.has(`candidates/${uid}`), false);
  });
});
