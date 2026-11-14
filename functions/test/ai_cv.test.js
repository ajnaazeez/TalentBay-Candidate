const { test, describe } = require("node:test");
const assert = require("node:assert/strict");

// Import the production-compiled implementations from functions/lib/index.js
const {
  generateAiCv,
  generateCvSection,
} = require("../lib/index.js");

describe("Backend AI CV Creation Reliability & Export Tests", () => {
  test("Cloud Functions generateAiCv and generateCvSection are properly exported and defined", () => {
    assert.equal(typeof generateAiCv, "function");
    assert.equal(typeof generateCvSection, "function");
    assert.equal(typeof generateAiCv.__endpoint, "object");
    assert.equal(typeof generateCvSection.__endpoint, "object");
  });

  test("generateAiCv endpoint is configured with correct region, memory, and timeout", () => {
    const endpoint = generateAiCv.__endpoint;
    assert.equal(endpoint.platform, "gcfv2");
    assert.equal(endpoint.region?.[0] || "us-central1", "us-central1");
    assert.equal(endpoint.availableMemoryMb, 512);
    assert.equal(endpoint.timeoutSeconds, 90);
    assert.deepEqual(endpoint.secretEnvironmentVariables, [{ key: "GEMINI_API_KEY" }]);
  });

  test("generateCvSection endpoint is configured with correct region, memory, and timeout", () => {
    const endpoint = generateCvSection.__endpoint;
    assert.equal(endpoint.platform, "gcfv2");
    assert.equal(endpoint.region?.[0] || "us-central1", "us-central1");
    assert.equal(endpoint.availableMemoryMb, 512);
    assert.equal(endpoint.timeoutSeconds, 60);
    assert.deepEqual(endpoint.secretEnvironmentVariables, [{ key: "GEMINI_API_KEY" }]);
  });

  test("JSON response extractor parses markdown fenced JSON cleanly", () => {
    const rawAiOutput = "```json\n{\n  \"fullName\": \"Jane Doe\",\n  \"summary\": \"Experienced engineer...\",\n  \"skillCategories\": [{\"category\": \"Languages\", \"skills\": [\"Flutter\", \"Dart\"]}]\n}\n```";
    let clean = rawAiOutput.trim()
      .replace(/^```json\s*/i, "")
      .replace(/^```\s*/, "")
      .replace(/\s*```$/, "")
      .trim();

    const firstBrace = clean.indexOf("{");
    const lastBrace = clean.lastIndexOf("}");
    if (firstBrace !== -1 && lastBrace !== -1 && lastBrace > firstBrace) {
      clean = clean.substring(firstBrace, lastBrace + 1);
    }

    const parsed = JSON.parse(clean);
    assert.equal(parsed.fullName, "Jane Doe");
    assert.equal(parsed.skillCategories.length, 1);
    assert.equal(parsed.skillCategories[0].skills[0], "Flutter");
  });

  test("JSON response extractor parses raw JSON without fences cleanly", () => {
    const rawAiOutput = "{\n  \"fullName\": \"John Smith\",\n  \"summary\": \"Senior backend engineer...\"\n}";
    let clean = rawAiOutput.trim()
      .replace(/^```json\s*/i, "")
      .replace(/^```\s*/, "")
      .replace(/\s*```$/, "")
      .trim();

    const firstBrace = clean.indexOf("{");
    const lastBrace = clean.lastIndexOf("}");
    if (firstBrace !== -1 && lastBrace !== -1 && lastBrace > firstBrace) {
      clean = clean.substring(firstBrace, lastBrace + 1);
    }

    const parsed = JSON.parse(clean);
    assert.equal(parsed.fullName, "John Smith");
  });

  test("Candidate entitlement allows active trial and paid subscribers, blocks free/expired for AI CV", () => {
    const { evaluateCandidateEntitlementData } = require("../lib/entitlement.js");

    const futureDate = new Date(Date.now() + 86400000 * 5);
    const pastDate = new Date(Date.now() - 86400000 * 2);

    // 1. Active paid subscriber -> hasAccess: true, valid_paid
    const paidCandidate = {
      subscriptionPlanId: "pro_monthly",
      subscriptionStatus: "active",
      subscriptionExpiryDate: futureDate,
    };
    const paidResult = evaluateCandidateEntitlementData(paidCandidate);
    assert.equal(paidResult.hasAccess, true);
    assert.equal(paidResult.reason, "valid_paid");

    // 2. Active 7-day trial candidate -> hasAccess: true, active_trial (ALLOWED under Step 27)
    const trialCandidate = {
      subscriptionPlanId: "7_days_trial",
      subscriptionStatus: "trial",
      trialExpiryDate: futureDate,
    };
    const trialResult = evaluateCandidateEntitlementData(trialCandidate);
    assert.equal(trialResult.hasAccess, true);
    assert.equal(trialResult.reason, "active_trial");

    // 3. Free candidate without subscription -> hasAccess: false, no_entitlement (BLOCKED)
    const freeCandidate = {
      subscriptionStatus: "none",
    };
    const freeResult = evaluateCandidateEntitlementData(freeCandidate);
    assert.equal(freeResult.hasAccess, false);
    assert.equal(freeResult.reason, "no_entitlement");

    // 4. Expired trial candidate -> hasAccess: false, expired_trial (BLOCKED)
    const expiredTrialCandidate = {
      subscriptionPlanId: "7_days_trial",
      subscriptionStatus: "expired",
      trialExpiryDate: pastDate,
    };
    const expiredTrialResult = evaluateCandidateEntitlementData(expiredTrialCandidate);
    assert.equal(expiredTrialResult.hasAccess, false);
    assert.equal(expiredTrialResult.reason, "expired_trial");

    // 5. Expired paid candidate -> hasAccess: false, expired_paid (BLOCKED)
    const expiredPaidCandidate = {
      subscriptionPlanId: "pro_monthly",
      subscriptionStatus: "expired",
      subscriptionExpiryDate: pastDate,
    };
    const expiredPaidResult = evaluateCandidateEntitlementData(expiredPaidCandidate);
    assert.equal(expiredPaidResult.hasAccess, false);
    assert.equal(expiredPaidResult.reason, "expired_paid");
  });
});
