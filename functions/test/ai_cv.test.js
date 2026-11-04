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
});
