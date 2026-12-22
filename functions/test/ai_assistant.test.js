const { test, describe } = require("node:test");
const assert = require("node:assert/strict");

const {
  sendAiAssistantMessage,
  getAiAssistantHistory,
  clearAiAssistantHistory,
  createSupportTicket,
  getMySupportTickets,
} = require("../lib/index.js");

const {
  AI_ASSISTANT_COLLECTIONS,
  CANDIDATE_PLAN_CATALOG,
  STANDARD_ISSUE_TYPES,
  classifyAssistantIntent,
  parseJobSearchFilters,
  computeMobileProfileCompletion,
  resolveMobileSavedCvs,
  buildVerifiedSubscriptionSnapshot,
  queryMatchingJobs,
  handleSendAiAssistantMessage,
  handleGetAiAssistantHistory,
  handleClearAiAssistantHistory,
  handleCreateSupportTicket,
  handleGetMySupportTickets,
} = require("../lib/ai_assistant.js");

const { evaluateCandidateEntitlementData } = require("../lib/entitlement.js");

function createMockFirestore(initialCollections = {}) {
  const store = new Map();

  function cloneVal(v) {
    if (v === null || v === undefined) return v;
    if (v instanceof Date) return new Date(v.getTime());
    if (Array.isArray(v)) return v.map(cloneVal);
    if (typeof v === "object") {
      const out = {};
      for (const [k, val] of Object.entries(v)) out[k] = cloneVal(val);
      return out;
    }
    return v;
  }

  for (const [colPath, docsObj] of Object.entries(initialCollections)) {
    const colMap = new Map();
    for (const [docId, docData] of Object.entries(docsObj)) {
      colMap.set(docId, cloneVal(docData));
    }
    store.set(colPath, colMap);
  }

  let autoIdCounter = 1;
  function getColMap(path) {
    if (!store.has(path)) store.set(path, new Map());
    return store.get(path);
  }

  function docRef(colPath, id) {
    return {
      id,
      path: `${colPath}/${id}`,
      collection: (sub) => collectionRef(`${colPath}/${id}/${sub}`),
      async get() {
        const data = getColMap(colPath).get(id);
        return {
          id,
          exists: data !== undefined,
          data: () => (data !== undefined ? cloneVal(data) : undefined),
        };
      },
      async set(data, options = {}) {
        const m = getColMap(colPath);
        if (options && options.merge && m.has(id)) {
          m.set(id, { ...m.get(id), ...cloneVal(data) });
        } else {
          m.set(id, cloneVal(data));
        }
      },
      async update(data) {
        const m = getColMap(colPath);
        m.set(id, { ...(m.get(id) || {}), ...cloneVal(data) });
      },
      async delete() {
        getColMap(colPath).delete(id);
      },
    };
  }

  function buildQuery(colPath, wheres = [], orderSpec = null, limitCount = null) {
    return {
      where(field, op, value) {
        return buildQuery(colPath, [...wheres, { field, op, value }], orderSpec, limitCount);
      },
      orderBy(field, direction = "asc") {
        return buildQuery(colPath, wheres, { field, direction }, limitCount);
      },
      limit(n) {
        return buildQuery(colPath, wheres, orderSpec, n);
      },
      async get() {
        const m = getColMap(colPath);
        let entries = Array.from(m.entries()).map(([id, data]) => ({
          id,
          data: cloneVal(data),
          ref: docRef(colPath, id),
        }));

        for (const w of wheres) {
          if (w.op === "==") {
            entries = entries.filter((e) => e.data[w.field] === w.value);
          }
        }

        if (orderSpec) {
          const { field, direction } = orderSpec;
          entries.sort((a, b) => {
            const va = String(a.data[field] ?? "");
            const vb = String(b.data[field] ?? "");
            return direction === "desc" ? vb.localeCompare(va) : va.localeCompare(vb);
          });
        }

        if (typeof limitCount === "number") {
          entries = entries.slice(0, limitCount);
        }

        const docs = entries.map((e) => ({
          id: e.id,
          ref: e.ref,
          data: () => cloneVal(e.data),
        }));

        return {
          empty: docs.length === 0,
          size: docs.length,
          docs,
          forEach: (cb) => docs.forEach(cb),
        };
      },
    };
  }

  function collectionRef(colPath) {
    return {
      doc(id) {
        const docId = id || `auto_${autoIdCounter++}`;
        return docRef(colPath, docId);
      },
      where(field, op, value) {
        return buildQuery(colPath, [{ field, op, value }]);
      },
      orderBy(field, direction = "asc") {
        return buildQuery(colPath, [], { field, direction });
      },
      limit(n) {
        return buildQuery(colPath, [], null, n);
      },
      async get() {
        return buildQuery(colPath).get();
      },
    };
  }

  return {
    collection: (name) => collectionRef(name),
    batch() {
      const ops = [];
      return {
        set(ref, data, options) {
          ops.push(() => ref.set(data, options));
        },
        update(ref, data) {
          ops.push(() => ref.update(data));
        },
        delete(ref) {
          ops.push(() => ref.delete());
        },
        async commit() {
          for (const op of ops) await op();
        },
      };
    },
    _store: store,
  };
}

describe("TalentBay AI Assistant Cloud Functions", () => {
  test("exports all five AI Assistant & Support callables cleanly", () => {
    assert.ok(sendAiAssistantMessage);
    assert.ok(getAiAssistantHistory);
    assert.ok(clearAiAssistantHistory);
    assert.ok(createSupportTicket);
    assert.ok(getMySupportTickets);
    assert.equal(STANDARD_ISSUE_TYPES.length, 12);
    assert.deepEqual(
      CANDIDATE_PLAN_CATALOG.map((p) => p.priceInr),
      [399, 569, 1079]
    );
  });

  test("parseJobSearchFilters extracts natural language location, skills, workMode, and salary", () => {
    const f1 = parseJobSearchFilters("Show me Flutter developer jobs near Kochi");
    assert.deepEqual(f1.locations, ["kochi"]);
    assert.ok(f1.keywords.includes("flutter"));
    assert.ok(f1.keywords.includes("developer"));

    const f2 = parseJobSearchFilters("Remote full-time React jobs above 8 LPA");
    assert.deepEqual(f2.workModes, ["remote"]);
    assert.deepEqual(f2.employmentTypes, ["full-time"]);
    assert.equal(f2.minSalary, 800000);
    assert.ok(f2.keywords.includes("react"));
  });

  test("rejects unauthenticated callers and non-candidate users", async () => {
    const db = createMockFirestore({
      users: { rec_1: { role: "recruiter" } },
    });

    await assert.rejects(
      () => handleSendAiAssistantMessage({ auth: null, data: { message: "hi" } }, db),
      (err) => err.code === "unauthenticated"
    );

    await assert.rejects(
      () => handleSendAiAssistantMessage({ auth: { uid: "rec_1" }, data: { message: "hi" } }, db),
      (err) => err.code === "permission-denied"
    );

    await assert.rejects(
      () =>
        handleCreateSupportTicket(
          {
            auth: { uid: "rec_1" },
            data: { issueCategory: "Other", description: "help me with error" },
          },
          db
        ),
      (err) => err.code === "permission-denied"
    );
  });

  test("computes accurate 15-factor profile completion and deduplicates saved CVs", () => {
    const completion = computeMobileProfileCompletion({
      firstName: "Asha",
      lastName: "Nair",
      phoneNumber: "+919876543210",
      skills: [{ name: "Flutter" }],
      education: [{ degree: "B.Tech" }],
    });
    assert.equal(completion.totalCount, 15);
    assert.equal(completion.filledCount, 5);
    assert.equal(completion.percentage, 33);

    const missing = computeMobileProfileCompletion(null, false);
    assert.equal(missing.profileExists, false);
    assert.equal(missing.percentage, 0);

    const saved = resolveMobileSavedCvs({
      candidateData: {
        latestGeneratedCv: {
          id: "cv_1",
          targetJobRole: "Flutter Developer",
          updatedAt: "2026-12-18T10:00:00.000Z",
        },
      },
      subcollectionDocs: [
        { id: "latest", data: { id: "cv_1", targetJobRole: "Flutter Developer" } },
        { id: "cv_1", data: { id: "cv_1", targetJobRole: "Flutter Developer", updatedAt: "2026-12-18T10:00:00.000Z" } },
        { id: "cv_2", data: { id: "cv_2", targetJobRole: "Mobile Architect", updatedAt: "2026-12-19T10:00:00.000Z" } },
      ],
    });
    assert.equal(saved.count, 2);
    assert.equal(saved.latestTitle, "Mobile Architect");
  });

  test("does not treat payment success or stale isPremium flag as active Premium without verified expiry", () => {
    const staleClaim = {
      isPremium: true,
      subscriptionStatus: "active",
      subscriptionPlanId: "",
      subscriptionExpiryDate: null,
    };
    const sub = buildVerifiedSubscriptionSnapshot({
      candidateData: staleClaim,
      entitlement: evaluateCandidateEntitlementData(staleClaim),
      paymentReceipts: [
        {
          paymentId: "pay_123",
          planId: "3_months",
          status: "captured",
          amount: 59900,
          verifiedAt: "2026-12-20T09:00:00.000Z",
        },
      ],
    });
    assert.equal(sub.hasActivePaidPremium, false);
    assert.equal(sub.hasInconsistentClaim, true);
    assert.equal(sub.hasUnappliedSuccessfulPayment, true);
  });

  test("filters private/expired jobs and prevents generic noise or substring false matches (Java vs JavaScript)", async () => {
    const futureDate = new Date(Date.now() + 10 * 86400 * 1000).toISOString();
    const pastDate = new Date(Date.now() - 2 * 86400 * 1000).toISOString();

    const db = createMockFirestore({
      jobs: {
        job_java_active: {
          jobId: "job_java_active",
          roleName: "Senior Java Developer",
          companyName: "Backend Co",
          status: "active",
          visibility: "public",
          expiresAt: futureDate,
          skillsRequired: ["Java", "Spring Boot"],
        },
        job_js_only: {
          jobId: "job_js_only",
          roleName: "Senior Frontend Engineer",
          companyName: "Web Co",
          status: "active",
          visibility: "public",
          expiresAt: futureDate,
          skillsRequired: ["JavaScript", "React"],
        },
        job_electrician: {
          jobId: "job_electrician",
          roleName: "Senior Site Engineer",
          companyName: "Power Co",
          status: "active",
          visibility: "public",
          expiresAt: futureDate,
          jobLocation: { city: "Kochi", state: "Kerala", country: "India" },
          skillsRequired: ["Electrical Wiring", "AutoCAD"],
        },
        job_private: {
          jobId: "job_private",
          roleName: "Java Architect",
          companyName: "Hidden Co",
          status: "active",
          visibility: "private",
          expiresAt: futureDate,
          skillsRequired: ["Java"],
        },
        job_expired: {
          jobId: "job_expired",
          roleName: "Java Engineer",
          companyName: "Expired Co",
          status: "active",
          visibility: "public",
          expiresAt: pastDate,
          skillsRequired: ["Java"],
        },
      },
    });

    const javaCandidate = {
      designation: "Senior Software Engineer",
      skills: [{ name: "Java" }],
      jobPreference: {
        role: "Senior Java Developer",
        preferredLocations: ["Kochi"],
      },
    };

    const recommended = await queryMatchingJobs(db, {
      mode: "recommend",
      queryText: "Recommend jobs for me",
      candidateData: javaCandidate,
    });

    assert.equal(recommended.length, 1);
    assert.equal(recommended[0].jobId, "job_java_active");
  });

  test("does not insert unrelated job cards into AI CV, Application, or Subscription replies", async () => {
    const db = createMockFirestore({
      candidates: {
        cand_1: {
          uid: "cand_1",
          firstName: "Asha",
          skills: ["Flutter"],
          latestGeneratedCv: {
            id: "cv_1",
            targetJobRole: "Flutter Developer",
            updatedAt: "2026-12-19T10:00:00.000Z",
          },
        },
      },
      jobs: {
        job_1: {
          jobId: "job_1",
          roleName: "Flutter Developer",
          companyName: "AppCraft",
          status: "active",
          visibility: "public",
          skillsRequired: ["Flutter"],
        },
      },
    });

    const cvRes = await handleSendAiAssistantMessage(
      {
        auth: { uid: "cand_1" },
        data: { message: "How does AI CV work?", quickActionId: "ai_cv_help" },
      },
      db
    );
    assert.equal(cvRes.assistantMessage.intent, "ai_cv_help");
    assert.equal(cvRes.assistantMessage.jobs.length, 0);
    assert.ok(cvRes.assistantMessage.text.includes("1 saved AI CV(s)"));

    const subRes = await handleSendAiAssistantMessage(
      {
        auth: { uid: "cand_1" },
        data: { message: "Show subscription pricing", quickActionId: "subscription_help" },
      },
      db
    );
    assert.equal(subRes.assistantMessage.intent, "subscription_help");
    assert.equal(subRes.assistantMessage.jobs.length, 0);
    assert.ok(subRes.assistantMessage.text.includes("₹399"));
    assert.ok(subRes.assistantMessage.text.includes("₹569"));
    assert.ok(subRes.assistantMessage.text.includes("₹1079"));
    assert.ok(subRes.assistantMessage.text.includes("₹599"));
    assert.ok(subRes.assistantMessage.text.includes("₹999"));
  });

  test("bypasses Gemini for factual intents to eliminate fabrication even when GEMINI_API_KEY is configured", async () => {
    const db = createMockFirestore({
      candidates: {
        cand_fact: {
          uid: "cand_fact",
          firstName: "Asha",
          skills: ["Flutter"],
          latestGeneratedCv: {
            id: "cv_fact_1",
            targetJobRole: "Flutter Engineer",
            updatedAt: "2026-12-19T08:00:00.000Z",
          },
        },
      },
      job_applications: {
        app_fact_1: {
          applicationId: "app_fact_1",
          jobId: "job_fact_1",
          candidateId: "cand_fact",
          applicationStatus: "interviewing",
          appliedAt: "2026-12-15T10:00:00.000Z",
        },
      },
      jobs: {
        job_fact_1: {
          jobId: "job_fact_1",
          roleName: "Flutter Engineer",
          companyName: "VerifiedCo",
          status: "active",
          visibility: "public",
          skillsRequired: ["Flutter"],
        },
      },
    });

    let geminiCallCount = 0;
    const trackingFetch = async () => {
      geminiCallCount += 1;
      return {
        ok: true,
        json: async () => ({
          candidates: [
            {
              content: {
                parts: [
                  {
                    text: JSON.stringify({
                      reply: "Conversational guidance generated by Gemini.",
                      suggestResolutionCheck: false,
                    }),
                  },
                ],
              },
            },
          ],
        }),
      };
    };

    const prevKey = process.env.GEMINI_API_KEY;
    process.env.GEMINI_API_KEY = "test-key";
    try {
      // Factual intents MUST bypass Gemini and return deterministic grounded facts
      const appsRes = await handleSendAiAssistantMessage(
        {
          auth: { uid: "cand_fact" },
          data: { message: "Check my applications", quickActionId: "my_applications" },
        },
        db,
        trackingFetch
      );
      assert.ok(appsRes.assistantMessage.text.includes("1 verified job application"));
      assert.equal(geminiCallCount, 0);

      const completionRes = await handleSendAiAssistantMessage(
        {
          auth: { uid: "cand_fact" },
          data: { message: "What is my profile completion percentage?" },
        },
        db,
        trackingFetch
      );
      assert.ok(completionRes.assistantMessage.text.includes("13% complete"));
      assert.ok(completionRes.assistantMessage.text.includes("1 saved AI CV"));
      assert.equal(geminiCallCount, 0);

      // General conversational career guidance MAY use Gemini
      const convoRes = await handleSendAiAssistantMessage(
        {
          auth: { uid: "cand_fact" },
          data: { message: "How can I perform better in technical interviews?" },
        },
        db,
        trackingFetch
      );
      assert.equal(geminiCallCount, 1);
      assert.equal(convoRes.assistantMessage.text, "Conversational guidance generated by Gemini.");
    } finally {
      if (prevKey === undefined) delete process.env.GEMINI_API_KEY;
      else process.env.GEMINI_API_KEY = prevKey;
    }
  });

  test("tracks strictly caller's own job applications and never leaks another user's applications", async () => {
    const db = createMockFirestore({
      candidates: {
        cand_1: { uid: "cand_1", firstName: "Asha" },
        cand_2: { uid: "cand_2", firstName: "Other" },
      },
      jobs: {
        job_a: { jobId: "job_a", roleName: "QA Analyst", companyName: "AlphaCorp", status: "active" },
        job_b: { jobId: "job_b", roleName: "Secret Role", companyName: "BetaCorp", status: "active" },
      },
      job_applications: {
        app_1: {
          applicationId: "app_1",
          jobId: "job_a",
          candidateId: "cand_1",
          applicationStatus: "shortlisted",
          appliedAt: "2026-12-10T10:00:00.000Z",
        },
        app_2: {
          applicationId: "app_2",
          jobId: "job_b",
          candidateId: "cand_2",
          applicationStatus: "hired",
          appliedAt: "2026-12-11T10:00:00.000Z",
        },
      },
    });

    const res = await handleSendAiAssistantMessage(
      {
        auth: { uid: "cand_1" },
        data: { message: "Check my applications", quickActionId: "my_applications" },
      },
      db
    );

    assert.equal(res.assistantMessage.intent, "application_tracking");
    assert.equal(res.assistantMessage.applications.length, 1);
    assert.equal(res.assistantMessage.applications[0].jobId, "job_a");
    assert.equal(res.assistantMessage.applications[0].status, "shortlisted");
    assert.equal(res.assistantMessage.applications[0].jobTitle, "QA Analyst");
  });

  test("handles missing candidate profile cleanly without inventing facts and persists history", async () => {
    const db = createMockFirestore({
      users: { cand_missing: { role: "candidate" } },
    });

    const res = await handleSendAiAssistantMessage(
      {
        auth: { uid: "cand_missing" },
        data: { message: "Recommend jobs for my profile", quickActionId: "recommended_jobs" },
      },
      db
    );
    assert.ok(
      res.assistantMessage.text.toLowerCase().includes("could not currently be verified")
    );
    assert.equal(res.assistantMessage.jobs.length, 0);

    const history = await handleGetAiAssistantHistory({ auth: { uid: "cand_missing" }, data: {} }, db);
    assert.equal(history.messages.length, 2);

    const cleared = await handleClearAiAssistantHistory({ auth: { uid: "cand_missing" }, data: {} }, db);
    assert.equal(cleared.cleared, true);
    assert.equal(cleared.deletedCount, 2);
  });

  test("validates structured Support Ticket fields, enforces uid/role, and returns admin replies", async () => {
    const db = createMockFirestore({
      candidates: {
        cand_1: { uid: "cand_1", firstName: "Asha", lastName: "Nair" },
        cand_2: { uid: "cand_2", firstName: "Bala" },
      },
      [AI_ASSISTANT_COLLECTIONS.SUPPORT_TICKETS]: {
        other_ticket: {
          ticketId: "other_ticket",
          ticketRef: "TB-20261220-OTHER1",
          uid: "cand_2",
          role: "candidate",
          platform: "Candidate App",
          issueCategory: "Login / Authentication",
          category: "login_authentication",
          description: "Private ticket belonging to cand_2",
          status: "open",
          replies: [],
          createdAt: "2026-12-20T09:00:00.000Z",
          updatedAt: "2026-12-20T09:00:00.000Z",
        },
      },
    });

    // Reject missing/invalid issue category
    await assert.rejects(
      () =>
        handleCreateSupportTicket(
          {
            auth: { uid: "cand_1" },
            data: { issueCategory: "", description: "Valid description text" },
          },
          db
        ),
      (err) => err.code === "invalid-argument"
    );

    // Reject empty/blank description
    await assert.rejects(
      () =>
        handleCreateSupportTicket(
          {
            auth: { uid: "cand_1" },
            data: { issueCategory: "AI Skill Assessment", description: "   " },
          },
          db
        ),
      (err) => err.code === "invalid-argument"
    );

    const created = await handleCreateSupportTicket(
      {
        auth: { uid: "cand_1" },
        data: {
          uid: "spoofed_uid",
          role: "admin",
          issueCategory: "AI Skill Assessment",
          description: "When I open Skill Assessment, the question loader freezes.",
          conversationSummary: "Candidate tried refreshing.",
        },
      },
      db
    );

    assert.equal(created.ticket.uid, "cand_1");
    assert.equal(created.ticket.role, "candidate");
    assert.equal(created.ticket.candidateName, "Asha Nair");
    assert.equal(created.ticket.platform, "Candidate App");
    assert.equal(created.ticket.issueCategory, "AI Skill Assessment");
    assert.equal(created.ticket.category, "ai_skill_assessment");
    assert.equal(created.ticket.status, "open");
    assert.equal(created.ticket.description, "When I open Skill Assessment, the question loader freezes.");
    assert.ok(
      created.ticket.conversationSummary.includes("When I open Skill Assessment, the question loader freezes.")
    );
    assert.ok(created.ticket.conversationSummary.includes("Candidate tried refreshing."));
    assert.match(created.ticket.ticketRef, /^TB-\d{8}-[A-F0-9]{6}$/);

    // Simulate Admin Support reply stored on ticket
    await db
      .collection(AI_ASSISTANT_COLLECTIONS.SUPPORT_TICKETS)
      .doc(created.ticket.ticketId)
      .update({
        status: "in_progress",
        adminReplies: [
          {
            replyId: "adm_1",
            senderRole: "support",
            senderName: "TalentBay Admin",
            message: "We inspected your assessment session and resolved the lock.",
            createdAt: "2026-12-20T12:00:00.000Z",
          },
        ],
      });

    const myTickets = await handleGetMySupportTickets({ auth: { uid: "cand_1" }, data: {} }, db);
    assert.equal(myTickets.tickets.length, 1);
    assert.equal(myTickets.tickets[0].ticketId, created.ticket.ticketId);
    assert.equal(myTickets.tickets[0].status, "in_progress");
    assert.equal(myTickets.tickets[0].replies.length, 1);
    assert.equal(
      myTickets.tickets[0].replies[0].message,
      "We inspected your assessment session and resolved the lock."
    );
  });
});
