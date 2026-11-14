"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.parseEntitlementDate = parseEntitlementDate;
exports.toMillis = toMillis;
exports.evaluateCandidateEntitlementData = evaluateCandidateEntitlementData;
exports.verifyCandidateEntitlement = verifyCandidateEntitlement;
exports.grantInitialTrial = grantInitialTrial;
const admin = require("firebase-admin");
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
    if (isPaidPlan && paidExpiry && paidExpiry > now && data.subscriptionStatus !== "cancelled") {
        return {
            hasAccess: true,
            reason: "valid_paid",
            subscriptionStatus: data.subscriptionStatus || "active",
            expiresAt: paidExpiry,
        };
    }
    // 2. PRECEDENCE 2: Active 7-Day Firebase Trial
    if (trialExpiry && trialExpiry > now) {
        return {
            hasAccess: true,
            reason: "active_trial",
            subscriptionStatus: "trial",
            expiresAt: trialExpiry,
        };
    }
    // 3. PRECEDENCE 3: Expired Trial
    if (!isPaidPlan && trialExpiry && trialExpiry <= now) {
        return {
            hasAccess: false,
            reason: "expired_trial",
            subscriptionStatus: "expired",
            expiresAt: trialExpiry,
        };
    }
    // 4. PRECEDENCE 4: Expired Paid Subscription
    if (isPaidPlan && paidExpiry && paidExpiry <= now) {
        return {
            hasAccess: false,
            reason: "expired_paid",
            subscriptionStatus: "expired",
            expiresAt: paidExpiry,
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
 * Concurrency-safe and idempotent: duplicate invocations will NEVER restart or extend the trial.
 * Does NOT overwrite existing valid paid subscriptions.
 */
async function grantInitialTrial(uid, db) {
    const candidateRef = db.collection("candidates").doc(uid);
    const userRef = db.collection("users").doc(uid);
    return await db.runTransaction(async (transaction) => {
        const doc = await transaction.get(candidateRef);
        if (!doc.exists) {
            return { granted: false, reason: "candidate_not_found" };
        }
        const data = doc.data() || {};
        // Invariant 1: If trial was already used, never grant another trial
        if (data.hasUsedTrial === true) {
            return { granted: false, reason: "already_used_trial" };
        }
        // Invariant 2: If trial start or expiry date exists, never overwrite or extend
        if (data.trialStartDate != null || data.trialExpiryDate != null) {
            return { granted: false, reason: "trial_already_initialized" };
        }
        // Invariant 3: Never overwrite an existing active paid subscription
        const planId = (data.subscriptionPlanId || "").toString();
        const isPaidPlan = planId.length > 0 && planId !== "7_days_trial" && planId !== "free_trial_7d";
        const paidExpiry = parseEntitlementDate(data.subscriptionExpiryDate);
        if (isPaidPlan && paidExpiry && paidExpiry > new Date()) {
            return { granted: false, reason: "active_paid_subscription_exists" };
        }
        // Server-side trusted timestamp calculation
        const now = admin.firestore.Timestamp.now();
        const sevenDaysMillis = 7 * 24 * 60 * 60 * 1000;
        const expiry = admin.firestore.Timestamp.fromMillis(now.toMillis() + sevenDaysMillis);
        transaction.update(candidateRef, {
            hasUsedTrial: true,
            trialStartDate: now,
            trialExpiryDate: expiry,
            isPremium: true,
            subscriptionStatus: "trial",
            subscriptionPlanId: "free_trial_7d",
            lastUpdated: now.toDate().toISOString(),
        });
        transaction.set(userRef, {
            isPremium: true,
            subscriptionPlanId: "free_trial_7d",
        }, { merge: true });
        return { granted: true, reason: "trial_granted" };
    });
}
//# sourceMappingURL=entitlement.js.map