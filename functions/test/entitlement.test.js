const { test, describe } = require("node:test");
const assert = require("node:assert/strict");

// Import the production-compiled implementations from functions/lib/entitlement.js
const {
  evaluateCandidateEntitlementData,
  toMillis,
  parseEntitlementDate,
} = require("../lib/entitlement.js");

describe("Backend Entitlement Foundation Unit Tests", () => {
  describe("toMillis() safe timestamp conversion", () => {
    test("handles valid numbers", () => {
      assert.equal(toMillis(1731150000000), 1731150000000);
      assert.equal(toMillis(1731150000123.45), 1731150000123);
    });

    test("handles JavaScript Date instances", () => {
      const d = new Date("2026-11-09T10:00:00.000Z");
      assert.equal(toMillis(d), d.getTime());
    });

    test("handles Firestore Timestamp objects with toMillis()", () => {
      const mockTimestamp = {
        toMillis: () => 1731150000000,
      };
      assert.equal(toMillis(mockTimestamp), 1731150000000);
    });

    test("handles Firestore Timestamp objects with toDate()", () => {
      const d = new Date("2026-12-01T00:00:00.000Z");
      const mockTimestamp = {
        toDate: () => d,
      };
      assert.equal(toMillis(mockTimestamp), d.getTime());
    });

    test("handles ISO-8601 date strings", () => {
      const iso = "2026-11-09T12:00:00.000Z";
      assert.equal(toMillis(iso), new Date(iso).getTime());
    });

    test("safely returns 0 for null, undefined, and non-date types without throwing", () => {
      assert.equal(toMillis(null), 0);
      assert.equal(toMillis(undefined), 0);
      assert.equal(toMillis({}), 0);
      assert.equal(toMillis([]), 0);
      assert.equal(toMillis(true), 0);
      assert.equal(toMillis(false), 0);
    });

    test("safely returns 0 for NaN, negative, and non-finite numbers", () => {
      assert.equal(toMillis(NaN), 0);
      assert.equal(toMillis(Infinity), 0);
      assert.equal(toMillis(-Infinity), 0);
      assert.equal(toMillis(-1000), 0);
      assert.equal(toMillis(0), 0);
    });

    test("safely returns 0 for invalid date strings", () => {
      assert.equal(toMillis("invalid-date-string"), 0);
      assert.equal(toMillis(""), 0);
      assert.equal(toMillis("   "), 0);
    });
  });

  describe("evaluateCandidateEntitlementData() pure evaluator", () => {
    const futureDate = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString();
    const pastDate = new Date(Date.now() - 7 * 24 * 60 * 60 * 1000).toISOString();

    test("null or undefined data returns no_entitlement", () => {
      const resNull = evaluateCandidateEntitlementData(null);
      assert.equal(resNull.hasAccess, false);
      assert.equal(resNull.reason, "no_entitlement");
      assert.equal(resNull.subscriptionStatus, "none");
      assert.equal(resNull.expiresAt, null);

      const resUndef = evaluateCandidateEntitlementData(undefined);
      assert.equal(resUndef.hasAccess, false);
      assert.equal(resUndef.reason, "no_entitlement");
    });

    test("1. Active paid subscription returns valid_paid", () => {
      const data = {
        subscriptionPlanId: "1_month",
        subscriptionExpiryDate: futureDate,
        subscriptionStatus: "active",
        isPremium: true,
      };
      const res = evaluateCandidateEntitlementData(data);
      assert.equal(res.hasAccess, true);
      assert.equal(res.reason, "valid_paid");
      assert.equal(res.subscriptionStatus, "active");
      assert.ok(res.expiresAt instanceof Date);
      assert.ok(res.expiresAt > new Date());
    });

    test("2. Expired paid subscription returns expired_paid", () => {
      const data = {
        subscriptionPlanId: "1_month",
        subscriptionExpiryDate: pastDate,
        subscriptionStatus: "active",
        isPremium: true,
      };
      const res = evaluateCandidateEntitlementData(data);
      assert.equal(res.hasAccess, false);
      assert.equal(res.reason, "expired_paid");
      assert.equal(res.subscriptionStatus, "expired");
      assert.ok(res.expiresAt instanceof Date);
    });

    test("3. Discontinued 7-day trial returns no access (hasAccess: false)", () => {
      const data = {
        subscriptionPlanId: "free_trial_7d",
        trialExpiryDate: futureDate,
        subscriptionStatus: "trial",
        isPremium: true,
      };
      const res = evaluateCandidateEntitlementData(data);
      assert.equal(res.hasAccess, false);
      assert.equal(res.reason, "expired_trial");
      assert.equal(res.subscriptionStatus, "expired");
      assert.ok(res.expiresAt instanceof Date);
    });

    test("4. Expired trial returns expired_trial", () => {
      const data = {
        subscriptionPlanId: "free_trial_7d",
        trialExpiryDate: pastDate,
        subscriptionStatus: "trial",
        isPremium: true,
      };
      const res = evaluateCandidateEntitlementData(data);
      assert.equal(res.hasAccess, false);
      assert.equal(res.reason, "expired_trial");
      assert.equal(res.subscriptionStatus, "expired");
      assert.ok(res.expiresAt instanceof Date);
    });

    test("5. Cancelled paid subscription with unexpired paid date retains valid_paid access until expiry", () => {
      const data = {
        subscriptionPlanId: "1_month",
        subscriptionExpiryDate: futureDate,
        subscriptionStatus: "cancelled",
        isPremium: true,
      };
      const res = evaluateCandidateEntitlementData(data);
      assert.equal(res.hasAccess, true);
      assert.equal(res.reason, "valid_paid");
      assert.equal(res.subscriptionStatus, "cancelled");
      assert.ok(res.expiresAt instanceof Date);
    });

    test("5b. Cancelled paid subscription with expired paid date is blocked", () => {
      const data = {
        subscriptionPlanId: "1_month",
        subscriptionExpiryDate: pastDate,
        subscriptionStatus: "cancelled",
        isPremium: false,
      };
      const res = evaluateCandidateEntitlementData(data);
      assert.equal(res.hasAccess, false);
      assert.equal(res.reason, "expired_paid");
      assert.equal(res.subscriptionStatus, "expired");
      assert.ok(res.expiresAt instanceof Date);
    });

    test("6. Missing subscription plan ID returns no_entitlement", () => {
      const data = {
        subscriptionPlanId: "",
        isPremium: false,
        subscriptionStatus: "none",
      };
      const res = evaluateCandidateEntitlementData(data);
      assert.equal(res.hasAccess, false);
      assert.equal(res.reason, "no_entitlement");
      assert.equal(res.subscriptionStatus, "none");
    });

    test("7. Legacy trial plan IDs ('7_days_trial' and 'free_trial_7d') do not grant paid access", () => {
      const data1 = {
        subscriptionPlanId: "7_days_trial",
        trialExpiryDate: futureDate,
        subscriptionStatus: "trial",
        isPremium: true,
      };
      const res1 = evaluateCandidateEntitlementData(data1);
      assert.equal(res1.hasAccess, false);
      assert.equal(res1.reason, "expired_trial");

      const data2 = {
        subscriptionPlanId: "free_trial_7d",
        trialExpiryDate: futureDate,
        subscriptionStatus: "trial",
        isPremium: true,
      };
      const res2 = evaluateCandidateEntitlementData(data2);
      assert.equal(res2.hasAccess, false);
      assert.equal(res2.reason, "expired_trial");
    });

    test("8. Invalid expiry date returns no_entitlement without throwing", () => {
      const data = {
        subscriptionPlanId: "1_month",
        subscriptionExpiryDate: "invalid-date-format",
        subscriptionStatus: "active",
      };
      const res = evaluateCandidateEntitlementData(data);
      assert.equal(res.hasAccess, false);
      assert.equal(res.reason, "no_entitlement");
    });

    test("9. Paid subscription with expired previous trial returns valid_paid (paid precedence)", () => {
      const data = {
        subscriptionPlanId: "3_months",
        subscriptionExpiryDate: futureDate,
        trialExpiryDate: pastDate,
        subscriptionStatus: "active",
        isPremium: true,
      };
      const res = evaluateCandidateEntitlementData(data);
      assert.equal(res.hasAccess, true);
      assert.equal(res.reason, "valid_paid");
      assert.equal(res.subscriptionStatus, "active");
    });

    test("10. Trial with cancelled status does not grant access", () => {
      const data = {
        subscriptionPlanId: "free_trial_7d",
        trialExpiryDate: futureDate,
        subscriptionStatus: "cancelled",
        isPremium: true,
      };
      const res = evaluateCandidateEntitlementData(data);
      assert.equal(res.hasAccess, false);
      assert.equal(res.reason, "expired_trial");
    });

    test("does not mutate the supplied candidate data", () => {
      const original = Object.freeze({
        subscriptionPlanId: "1_month",
        subscriptionExpiryDate: futureDate,
        subscriptionStatus: "active",
        isPremium: true,
      });
      const res = evaluateCandidateEntitlementData(original);
      assert.equal(res.hasAccess, true);
      assert.equal(original.subscriptionPlanId, "1_month");
    });
  });
});

