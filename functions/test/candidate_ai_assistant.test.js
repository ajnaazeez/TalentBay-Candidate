const { test, describe } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const {
  CANDIDATE_SUBSCRIPTION_PLANS,
  UNVERIFIED_DATA_MESSAGE,
  buildAuthoritativeCandidateReply,
  buildVerifiedSubscriptionSummary,
  computeAuthoritativeProfileCompletion,
  detectCandidateIntent,
  doesSkillMatchJobSkill,
  extractCandidateSkills,
  matchJobsForCandidateAi,
  parseCandidateJobSearchCriteria,
  resolveVerifiedSavedCvs,
} = require("../lib/candidateAiAssistant.js");

describe("Candidate AI Assistant Backend Accuracy, Grounding & Regression Tests", () => {
  test("detectCandidateIntent routes all test scenario questions cleanly without mixing intents", () => {
    assert.equal(detectCandidateIntent("Find jobs based on my skills and preferences."), "job_recommendation");
    assert.equal(detectCandidateIntent("Show recommended jobs and explain why they match."), "job_recommendation");
    assert.equal(detectCandidateIntent("Find Flutter developer jobs in Kerala"), "job_search");
    assert.equal(detectCandidateIntent("Show my submitted applications and their current progress."), "application_assistance");
    assert.equal(detectCandidateIntent("What is the current status of my applications?"), "application_assistance");
    assert.equal(detectCandidateIntent("Explain my current subscription and billing expiry."), "subscription_support");
    assert.equal(detectCandidateIntent("What Premium plans are available?"), "subscription_support");
    assert.equal(detectCandidateIntent("Explain Free vs Premium AI CV features."), "ai_cv_assistance");
    assert.equal(detectCandidateIntent("How many CVs have I actually saved?"), "ai_cv_assistance");
    assert.equal(detectCandidateIntent("What is my actual profile completion percentage?"), "profile_completion");
    assert.equal(detectCandidateIntent("How should I prepare for interviews and Skill Assessments?"), "career_guidance");
    assert.equal(detectCandidateIntent("I got an OTP login error and need help"), "technical_support");
  });

  test("Strict skill & role boundary matching blocks irrelevant jobs (PCB Designer, Electrician, Regional Manager)", () => {
    // Short skill tokens ("AI", "R", "C") must never substring-match unrelated words
    assert.equal(doesSkillMatchJobSkill("AI", "Electrical Maintenance"), false);
    assert.equal(doesSkillMatchJobSkill("R", "Senior PCB Designer"), false);
    assert.equal(doesSkillMatchJobSkill("R", "Regional Manager"), false);
    assert.equal(doesSkillMatchJobSkill("Flutter", "Flutter"), true);
    assert.equal(doesSkillMatchJobSkill("React.js", "React Developer"), true);

    const jobDocs = [
      {
        id: "job_pcb",
        data: {
          roleName: "Senior PCB Designer",
          companyName: "ElectroBoard",
          status: "active",
          visibility: "public",
          workMode: "Onsite",
          jobLocation: { city: "Kochi", state: "Kerala", country: "India" },
          skillsRequired: ["Altium Designer", "PCB Layout", "Schematics"],
          experienceRequired: { minYears: 4, maxYears: 8 },
        },
      },
      {
        id: "job_elec",
        data: {
          roleName: "Electrician",
          companyName: "PowerGrid Services",
          status: "active",
          visibility: "public",
          workMode: "Onsite",
          jobLocation: { city: "Kochi", state: "Kerala", country: "India" },
          skillsRequired: ["Wiring", "Maintenance", "Industrial Safety"],
          experienceRequired: { minYears: 2, maxYears: 5 },
        },
      },
      {
        id: "job_mgr",
        data: {
          roleName: "Regional Manager",
          companyName: "RetailOps",
          status: "active",
          visibility: "public",
          workMode: "Hybrid",
          jobLocation: { city: "Bengaluru", state: "Karnataka", country: "India" },
          skillsRequired: ["Sales Operations", "Territory Growth"],
          experienceRequired: { minYears: 6, maxYears: 10 },
        },
      },
      {
        id: "job_expired_flutter",
        data: {
          roleName: "Flutter Developer",
          companyName: "Expired Tech",
          status: "active",
          visibility: "public",
          expiresAt: "2020-01-01T00:00:00.000Z",
          skillsRequired: ["Flutter", "Dart"],
        },
      },
      {
        id: "job_flutter_valid",
        data: {
          roleName: "Flutter Mobile Engineer",
          companyName: "AppCraft Kochi",
          status: "active",
          visibility: "public",
          workMode: "Hybrid",
          jobLocation: { city: "Kochi", state: "Kerala", country: "India" },
          skillsRequired: ["Flutter", "Dart", "Firebase"],
          experienceRequired: { minYears: 1, maxYears: 3 },
        },
      },
    ];

    const recommendations = matchJobsForCandidateAi({
      jobDocs,
      candidateSkills: ["Flutter", "Dart", "AI", "R"],
      candidateExperienceYears: 2,
      candidatePreferredRole: "Senior Software Engineer",
      candidatePreferredWorkMode: "Hybrid",
      candidateCity: "Kochi",
      candidateState: "Kerala",
      mode: "recommend",
      nowMs: Date.parse("2026-12-20T00:00:00.000Z"),
    });

    // Must ONLY return job_flutter_valid — strictly rejecting PCB Designer, Electrician, Regional Manager, and expired jobs
    assert.deepEqual(recommendations.map((r) => r.jobId), ["job_flutter_valid"]);
    assert.ok(recommendations[0].reason.includes("Matches your verified skills: Flutter, Dart"));

    // Sparse/empty candidate profile must NOT receive random fallback unrelated jobs
    const emptyProfileRecs = matchJobsForCandidateAi({
      jobDocs,
      candidateSkills: [],
      candidatePreferredRole: "",
      candidateCity: "Kochi",
      mode: "recommend",
      nowMs: Date.parse("2026-12-20T00:00:00.000Z"),
    });
    assert.equal(emptyProfileRecs.length, 0);

    // Search query must never match filler words inside job descriptions
    const fillerCriteria = parseCandidateJobSearchCriteria("Find jobs based on my skills and preferences");
    const searchNoSkills = matchJobsForCandidateAi({
      jobDocs,
      candidateSkills: ["Flutter"],
      criteria: fillerCriteria,
      mode: "search",
      nowMs: Date.parse("2026-12-20T00:00:00.000Z"),
    });
    assert.equal(searchNoSkills.length, 0);
  });

  test("computeAuthoritativeProfileCompletion accurately computes 15 factors ignoring stale/ratio stored values", () => {
    const partialCandidate = {
      firstName: "Asha",
      lastName: "Menon",
      phoneNumber: "+919876543210",
      bio: "Flutter Engineer",
      skills: [{ name: "Flutter" }],
      education: [{ degree: "B.Tech" }],
      // Stale/wrong stored field (as ratio 0.8 or outdated 0)
      profileCompletionPercentage: 0.8,
    };

    const summary = computeAuthoritativeProfileCompletion(partialCandidate, true);
    assert.equal(summary.filledCount, 6);
    assert.equal(summary.totalCount, 15);
    assert.equal(summary.percentage, 40);
    assert.ok(summary.missingFields.includes("Resume Document"));
    assert.ok(summary.missingFields.includes("Job Preferences"));

    const missingDoc = computeAuthoritativeProfileCompletion(null, false);
    assert.equal(missingDoc.profileExists, false);
    assert.equal(missingDoc.percentage, 0);
  });

  test("resolveVerifiedSavedCvs deduplicates root latestGeneratedCv and subcollection 'latest' pointer cleanly", () => {
    // Case A: CV exists on root + subcollection doc + 'latest' pointer doc -> count must be 1 (NOT 2 or 3!)
    const oneSaved = resolveVerifiedSavedCvs({
      candidateData: {
        latestGeneratedCv: {
          id: "cv_101",
          targetJobRole: "Flutter Developer",
          updatedAt: "2026-12-18T10:00:00.000Z",
        },
      },
      subcollectionDocs: [
        { id: "cv_101", data: { targetJobRole: "Flutter Developer", updatedAt: "2026-12-18T10:00:00.000Z" } },
        { id: "latest", data: { targetJobRole: "Flutter Developer", updatedAt: "2026-12-18T10:00:00.000Z" } },
      ],
    });
    assert.equal(oneSaved.count, 1);
    assert.equal(oneSaved.latestTitle, "Flutter Developer");

    // Case B: Saved only on root doc when subcollection is empty -> count must be 1 (NOT 0!)
    const rootOnly = resolveVerifiedSavedCvs({
      candidateData: {
        latestGeneratedCv: { id: "cv_202", targetJobRole: "Backend Engineer", updatedAt: "2026-12-19T00:00:00.000Z" },
      },
      subcollectionDocs: [],
    });
    assert.equal(rootOnly.count, 1);
    assert.equal(rootOnly.latestTitle, "Backend Engineer");

    // Case C: Zero saved CVs
    const noneSaved = resolveVerifiedSavedCvs({ candidateData: {}, subcollectionDocs: [] });
    assert.equal(noneSaved.count, 0);
    assert.equal(noneSaved.latestTitle, null);
  });

  test("buildVerifiedSubscriptionSummary never treats payment success alone or corrupted flags as active Premium", () => {
    const expiredWithPaymentReceipt = buildVerifiedSubscriptionSummary({
      candidateData: {
        isPremium: false,
        subscriptionStatus: "expired",
        subscriptionPlanId: "1_month",
        subscriptionExpiryDate: "2025-01-01T00:00:00.000Z",
      },
      paymentReceipts: [
        {
          paymentId: "pay_real123",
          planId: "1_month",
          status: "success",
          amount: 399,
          verifiedAt: "2024-12-01T00:00:00.000Z",
        },
      ],
    });

    assert.equal(expiredWithPaymentReceipt.hasActivePaidPremium, false);
    assert.equal(expiredWithPaymentReceipt.hasSuccessfulPaymentWithoutEntitlement, true);

    const inconsistentClaim = buildVerifiedSubscriptionSummary({
      candidateData: {
        isPremium: true,
        subscriptionStatus: "active",
        // Missing planId and expiryDate!
      },
      paymentReceipts: [],
    });
    assert.equal(inconsistentClaim.hasActivePaidPremium, false);
    assert.equal(inconsistentClaim.hasInconsistentClaim, true);

    const replyForInconsistent = buildAuthoritativeCandidateReply({
      intent: "subscription_support",
      candidateName: "Asha",
      candidateDocExists: true,
      profileCompletion: computeAuthoritativeProfileCompletion({}, true),
      candidateSkills: [],
      candidatePreferredRole: "",
      hasResume: false,
      savedCvSummary: { count: 0, latestTitle: null, latestUpdatedAt: null, titles: [] },
      subscriptionSummary: inconsistentClaim,
      matchedJobs: [],
      applications: [],
      applicationsByStatus: {},
    });
    assert.ok(replyForInconsistent.reply.includes(UNVERIFIED_DATA_MESSAGE));
    assert.ok(!replyForInconsistent.reply.includes("Active Paid Premium"));
  });

  test("Repeated identical questions return identical deterministic answers without fabricating or mixing data", () => {
    const profileComp = computeAuthoritativeProfileCompletion(
      { firstName: "Ravi", skills: [{ name: "Flutter" }] },
      true
    );
    const sub = buildVerifiedSubscriptionSummary({
      candidateData: {
        isPremium: false,
        subscriptionStatus: "none",
      },
      paymentReceipts: [],
    });
    const baseInput = {
      candidateName: "Ravi",
      candidateDocExists: true,
      profileCompletion: profileComp,
      candidateSkills: ["Flutter"],
      candidatePreferredRole: "Flutter Developer",
      hasResume: false,
      savedCvSummary: { count: 0, latestTitle: null, latestUpdatedAt: null, titles: [] },
      subscriptionSummary: sub,
      matchedJobs: [],
      applications: [
        {
          applicationId: "job1_u1",
          jobId: "job1",
          jobTitle: "Flutter Engineer",
          companyName: "Kochi Apps",
          status: "shortlisted",
          appliedAt: "2026-12-10T10:00:00.000Z",
          jobPath: "/jobs/job1",
        },
      ],
      applicationsByStatus: { shortlisted: 1 },
    };

    for (const intent of [
      "profile_completion",
      "application_assistance",
      "ai_cv_assistance",
      "subscription_support",
      "job_recommendation",
    ]) {
      const first = buildAuthoritativeCandidateReply({ ...baseInput, intent });
      const second = buildAuthoritativeCandidateReply({ ...baseInput, intent });
      assert.equal(first.reply, second.reply);
    }

    // Missing candidate doc triggers exact unverified message
    const missingDocReply = buildAuthoritativeCandidateReply({
      ...baseInput,
      candidateDocExists: false,
      intent: "profile_completion",
    });
    assert.equal(missingDocReply.reply, UNVERIFIED_DATA_MESSAGE);

    // Non-job intents never trigger unrelated job matches inside candidateAiAssistant
    const src = fs.readFileSync(
      path.join(__dirname, "../src/candidateAiAssistant.ts"),
      "utf8"
    );
    assert.match(src, /if \(intent === "job_search" \|\| intent === "job_recommendation"\)/);
    assert.match(src, /if \(!AUTHORITATIVE_DATA_INTENTS\.has\(intent\) && candidateDocExists\)/);
  });

  test("extractCandidateSkills and support ticket backend schema remain intact", () => {
    assert.deepEqual(
      extractCandidateSkills({ skills: ["Flutter", { name: "Dart" }, { name: "flutter" }] }),
      ["Flutter", "Dart"]
    );
    assert.deepEqual(
      CANDIDATE_SUBSCRIPTION_PLANS.map((p) => ({ id: p.id, price: p.price })),
      [
        { id: "1_month", price: 399 },
        { id: "3_months", price: 569 },
        { id: "6_months", price: 1079 },
      ]
    );

    const src = fs.readFileSync(
      path.join(__dirname, "../src/candidateAiAssistant.ts"),
      "utf8"
    );
    assert.match(src, /Issue type \/ category is required/);
    assert.match(src, /Issue description is required/);
    assert.match(src, /description: effectiveDescription/);
    assert.match(src, /conversationSummary: storedConversationSummary/);
    assert.match(src, /replies:\s*\[\]/);
  });
});
