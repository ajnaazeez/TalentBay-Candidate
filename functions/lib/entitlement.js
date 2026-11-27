"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.parseEntitlementDate = parseEntitlementDate;
exports.toMillis = toMillis;
exports.evaluateCandidateEntitlementData = evaluateCandidateEntitlementData;
exports.verifyCandidateEntitlement = verifyCandidateEntitlement;
exports.grantInitialTrial = grantInitialTrial;
/**
 * Safely parses Date from a Firestore Timestamp or an ISO-8601 string.
 */
function parseEntitlementDate(val) {
    if (!val)
        return null;
    if (val instanceof Date)
        return val;
    if (val.toDate && typeof val.toDate === "function")
        return val.toDate();
    if (typeof val === "string") {
        const d = new Date(val);
        return isNaN(d.getTime()) ? null : d;
    }
    return null;
}
/**
 * Safely converts various timestamp/date representations used in this codebase to epoch milliseconds.
 * Returns 0 for null, undefined, unparseable strings, NaN, non-finite, or non-positive numbers.
 * Never throws an exception.
 */
function toMillis(val) {
    if (val == null)
        return 0;
    if (typeof val === "number") {
        return isNaN(val) || !isFinite(val) || val <= 0 ? 0 : Math.floor(val);
    }
    if (val instanceof Date) {
        const t = val.getTime();
        return isNaN(t) || t <= 0 ? 0 : t;
    }
    if (typeof val.toMillis === "function") {
        try {
            const t = val.toMillis();
            return typeof t === "number" && !isNaN(t) && isFinite(t) && t > 0 ? Math.floor(t) : 0;
        }
        catch (_a) {
            return 0;
        }
    }
    if (typeof val.toDate === "function") {
        try {
            const d = val.toDate();
            if (d instanceof Date) {
                const t = d.getTime();
                return isNaN(t) || t <= 0 ? 0 : t;
            }
        }
        catch (_b) {
            return 0;
        }
    }
    // Serialized Firestore Timestamp object { _seconds, _nanoseconds } or { seconds, nanoseconds }
    if (val && typeof val === "object") {
        const sec = typeof val._seconds === "number" ? val._seconds : (typeof val.seconds === "number" ? val.seconds : null);
        const nano = typeof val._nanoseconds === "number" ? val._nanoseconds : (typeof val.nanoseconds === "number" ? val.nanoseconds : 0);
        if (sec != null && !isNaN(sec) && isFinite(sec) && sec > 0) {
            return Math.floor(sec * 1000 + (nano || 0) / 1000000);
        }
    }
    if (typeof val === "string") {
        const s = val.trim();
        if (!s)
            return 0;
        const d = new Date(s);
        const t = d.getTime();
        return isNaN(t) || t <= 0 ? 0 : t;
    }
    return 0;
}
/**
 * Authoritative pure entitlement evaluator for candidate accounts.
 * Evaluates in-memory candidate document data without Firestore I/O or mutation.
 * Preserves existing precedence, status mappings, and plan-ID logic identically.
 */
function evaluateCandidateEntitlementData(data) {
    if (!data) {
        return {
            hasAccess: false,
            reason: "no_entitlement",
            subscriptionStatus: "none",
            expiresAt: null,
        };
    }
    const now = new Date();
    const paidExpiry = parseEntitlementDate(data.subscriptionExpiryDate);
    const trialExpiry = parseEntitlementDate(data.trialExpiryDate);
    const planId = (data.subscriptionPlanId || "").toString();
    const isPaidPlan = planId.length > 0 && planId !== "7_days_trial" && planId !== "free_trial_7d";
    // 1. PRECEDENCE 1: Active Paid Subscription (Highest priority - never shortened)
    // Cancelled subscriptions retain access until their unexpired paidExpiry date.
    if (isPaidPlan && paidExpiry && paidExpiry > now) {
        return {
            hasAccess: true,
            reason: "valid_paid",
            subscriptionStatus: data.subscriptionStatus || "active",
            expiresAt: paidExpiry,
        };
    }
    // 2. PRECEDENCE 2: Expired Paid Subscription
    if (isPaidPlan && paidExpiry && paidExpiry <= now) {
        return {
            hasAccess: false,
            reason: "expired_paid",
            subscriptionStatus: "expired",
            expiresAt: paidExpiry,
        };
    }
    // 3. 7-Day Free Trial Discontinued: Trial dates/plans never grant premium access
    if (trialExpiry) {
        return {
            hasAccess: false,
            reason: "expired_trial",
            subscriptionStatus: "expired",
            expiresAt: trialExpiry,
        };
    }
    return {
        hasAccess: false,
        reason: "no_entitlement",
        subscriptionStatus: data.subscriptionStatus || "none",
        expiresAt: null,
    };
}
/**
 * Authoritative server-side entitlement evaluation for candidate accounts.
 * Distinguishes between paid subscriptions and 7-day Firebase trials.
 * Delegates in-memory evaluation to evaluateCandidateEntitlementData() and lazily
 * synchronizes expired status to Firestore.
 */
async function verifyCandidateEntitlement(uid, db) {
    const candidateRef = db.collection("candidates").doc(uid);
    const candidateDoc = await candidateRef.get();
    if (!candidateDoc.exists) {
        return {
            hasAccess: false,
            reason: "no_entitlement",
            subscriptionStatus: "none",
            expiresAt: null,
        };
    }
    const data = candidateDoc.data() || {};
    const result = evaluateCandidateEntitlementData(data);
    const now = new Date();
    // Lazily synchronize Firestore so future reads reflect expired status
    if (result.reason === "expired_trial") {
        if (data.isPremium === true || data.subscriptionStatus === "trial") {
            try {
                await candidateRef.update({
                    isPremium: false,
                    subscriptionStatus: "expired",
                    lastUpdated: now.toISOString(),
                });
                const userRef = db.collection("users").doc(uid);
                await userRef.update({ isPremium: false }).catch(() => { });
            }
            catch (err) {
                console.warn(`[verifyCandidateEntitlement] Failed lazy update for expired trial ${uid}:`, err);
            }
        }
    }
    else if (result.reason === "expired_paid") {
        if (data.isPremium === true) {
            try {
                await candidateRef.update({
                    isPremium: false,
                    subscriptionStatus: "expired",
                    lastUpdated: now.toISOString(),
                });
                const userRef = db.collection("users").doc(uid);
                await userRef.update({ isPremium: false }).catch(() => { });
            }
            catch (err) {
                console.warn(`[verifyCandidateEntitlement] Failed lazy update for expired subscription ${uid}:`, err);
            }
        }
    }
    return result;
}
/**
 * Atomically grants an initial 7-day free trial to an eligible candidate.
 * NOTE: The 7-day free trial system is discontinued. This function is deactivated and returns a safe no-op.
 */
async function grantInitialTrial(uid, db) {
    // Free trial system is discontinued across all platforms.
    return { granted: false, reason: "trial_system_discontinued" };
}
//# sourceMappingURL=entitlement.js.map