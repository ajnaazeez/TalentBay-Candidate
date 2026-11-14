"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.PAYLOAD_TTL_MS = exports.MAX_TRIAL_AI_ATTEMPTS = exports.UUIDV4_REGEX = void 0;
exports.isValidUuidV4 = isValidUuidV4;
exports.getFeatureReservationTtlMs = getFeatureReservationTtlMs;
exports.validateRequestBinding = validateRequestBinding;
exports.reserveAiRequest = reserveAiRequest;
exports.recordCacheHitAiRequest = recordCacheHitAiRequest;
exports.acquireCareerReadinessReservationAndLock = acquireCareerReadinessReservationAndLock;
exports.commitAiRequest = commitAiRequest;
exports.refundAiRequest = refundAiRequest;
exports.cleanupExpiredAiRequest = cleanupExpiredAiRequest;
exports.getAiRequestRecord = getAiRequestRecord;
const admin = require("firebase-admin");
const entitlement_1 = require("./entitlement");
const historical_usage_1 = require("./historical_usage");
exports.UUIDV4_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
exports.MAX_TRIAL_AI_ATTEMPTS = 3;
exports.PAYLOAD_TTL_MS = 24 * 60 * 60 * 1000; // 24 hours
/**
 * Validates whether the given string is a strictly compliant RFC 4122 UUID v4.
 */
function isValidUuidV4(requestId) {
    if (typeof requestId !== "string")
        return false;
    return exports.UUIDV4_REGEX.test(requestId.trim());
}
/**
 * Returns the feature-specific reservation TTL in milliseconds:
 * - Assessment: 150 seconds (150,000 ms)
 * - Career Readiness: 90 seconds (90,000 ms)
 */
function getFeatureReservationTtlMs(feature) {
    switch (feature) {
        case "assessment":
            return 150000;
        case "career_readiness":
            return 90000;
        default:
            return 90000;
    }
}
/**
 * Validates request identity binding and bidirectional signatures.
 * Returns null if valid; returns a rejection ReservationResult if mismatched.
 */
function validateRequestBinding(req, feature, signature) {
    var _a;
    // Guard 1: Feature Mismatch
    if (req.feature !== feature) {
        return {
            action: "REJECT_FEATURE_MISMATCH",
            message: `Cannot reuse requestId: originally bound to '${req.feature}', received '${feature}'`,
        };
    }
    // Guard 2: Signature Validation
    if (req.feature === "career_readiness") {
        const storedSig = ((_a = req.signature) === null || _a === void 0 ? void 0 : _a.trim()) || null;
        const incomingSig = (signature === null || signature === void 0 ? void 0 : signature.trim()) || null;
        if (storedSig != null) {
            if (incomingSig == null || storedSig !== incomingSig) {
                return {
                    action: "REJECT_SIGNATURE_MISMATCH",
                    message: "Cannot reuse requestId: signature mismatch or omitted signature for career readiness",
                };
            }
        }
        else {
            if (incomingSig != null) {
                return {
                    action: "REJECT_SIGNATURE_MISMATCH",
                    message: "Cannot reuse requestId: stored request has no signature but signature was supplied",
                };
            }
        }
    }
    else {
        // Assessment: preserves existing behavior (signature optional, but if both exist they must match)
        if (signature && req.signature && req.signature !== signature) {
            return {
                action: "REJECT_SIGNATURE_MISMATCH",
                message: "Cannot reuse requestId with different input parameters or signature",
            };
        }
    }
    return null;
}
/**
 * Atomically checks entitlement, validates existing request state/idempotency,
 * and leases a reservation slot if authorized (Assessment-focused, backward compatible).
 */
async function reserveAiRequest(db, params) {
    const { uid, requestId, feature, signature } = params;
    if (!isValidUuidV4(requestId)) {
        return {
            action: "REJECT_TERMINAL",
            message: "Invalid requestId: must be a valid RFC 4122 UUIDv4",
        };
    }
    const candidateRef = db.collection("candidates").doc(uid);
    const requestRef = candidateRef.collection("ai_requests").doc(requestId);
    const payloadRef = requestRef.collection("payload").doc("response");
    return await db.runTransaction(async (transaction) => {
        var _a, _b, _c;
        // 1. ALL READS FIRST
        const [candidateDoc, requestDoc, payloadDoc] = await Promise.all([
            transaction.get(candidateRef),
            transaction.get(requestRef),
            transaction.get(payloadRef),
        ]);
        if (!candidateDoc.exists) {
            return { action: "NOT_FOUND", message: "Candidate profile not found." };
        }
        const candidateData = candidateDoc.data() || {};
        const now = Date.now();
        // 2. EVALUATE EXISTING REQUEST (IDEMPOTENCY & BINDING)
        if (requestDoc.exists) {
            const req = requestDoc.data();
            const mismatch = validateRequestBinding(req, feature, signature);
            if (mismatch) {
                return mismatch;
            }
            // Status: completed
            if (req.status === "completed") {
                if (payloadDoc.exists && ((_a = payloadDoc.data()) === null || _a === void 0 ? void 0 : _a.payload) != null) {
                    const expireAt = (0, entitlement_1.toMillis)((_b = payloadDoc.data()) === null || _b === void 0 ? void 0 : _b.expireAt);
                    if (expireAt === 0 || expireAt > now) {
                        return {
                            action: "REPLAY_PAYLOAD",
                            payload: (_c = payloadDoc.data()) === null || _c === void 0 ? void 0 : _c.payload,
                            isPaid: req.isPaid,
                            message: "Replaying stored response from previous completed request.",
                        };
                    }
                }
                return {
                    action: "COMPLETED_PAYLOAD_EXPIRED",
                    isPaid: req.isPaid,
                    message: "Previous request completed, but response payload has expired.",
                };
            }
            // Status: refunded or expired (terminal)
            if (req.status === "refunded" || req.status === "expired") {
                return {
                    action: "REJECT_TERMINAL",
                    message: `Cannot reuse requestId in terminal state: ${req.status}`,
                };
            }
            // Status: reserved
            if (req.status === "reserved") {
                const resExpiry = (0, entitlement_1.toMillis)(req.reservationExpiresAt);
                if (resExpiry > now) {
                    return {
                        action: "IN_PROGRESS",
                        isPaid: req.isPaid,
                        message: "Request is currently in progress.",
                    };
                }
                // Reservation expired while still marked 'reserved' -> Prune & transition
                transaction.update(requestRef, {
                    status: "expired",
                    expiredAt: admin.firestore.FieldValue.serverTimestamp(),
                });
                const activeIds = Array.isArray(candidateData.activeReservationIds)
                    ? candidateData.activeReservationIds
                    : [];
                if (activeIds.includes(requestId)) {
                    transaction.update(candidateRef, {
                        activeReservationIds: activeIds.filter((id) => id !== requestId),
                        lastUpdated: new Date().toISOString(),
                    });
                }
                return {
                    action: "EXPIRED_CLEANED",
                    message: "Previous reservation expired and has been cleaned up. Please submit a new request.",
                };
            }
        }
        // 3. NEW REQUEST: EVALUATE ENTITLEMENT
        const entitlement = (0, entitlement_1.evaluateCandidateEntitlementData)(candidateData);
        if (!entitlement.hasAccess) {
            return {
                action: "UNAUTHORIZED",
                message: "An active subscription or free trial is required.",
            };
        }
        const ttlMs = getFeatureReservationTtlMs(feature);
        const leaseExpiry = admin.firestore.Timestamp.fromMillis(now + ttlMs);
        const nowTs = admin.firestore.Timestamp.now();
        // 4. PAID USER BYPASS (Identity preserved, trial quota untouched)
        if (entitlement.reason === "valid_paid") {
            transaction.set(requestRef, {
                requestId,
                feature,
                signature: signature || null,
                status: "reserved",
                isPaid: true,
                hasPayloadDoc: false,
                reservationExpiresAt: leaseExpiry,
                createdAt: nowTs,
            });
            return {
                action: "PROCEED_PAID",
                isPaid: true,
                remainingAttempts: 999,
            };
        }
        // 5. ACTIVE TRIAL USER: ENFORCE SHARED 3-ATTEMPT QUOTA
        if (entitlement.reason === "active_trial") {
            let currentCount;
            let auditedOnTheFly = false;
            if (typeof candidateData.trialAiUsageCount === "number") {
                currentCount = candidateData.trialAiUsageCount;
            }
            else {
                // Fallback: Candidate missing trialAiUsageCount -> Audit historical usage on-the-fly!
                const audit = await (0, historical_usage_1.auditCandidateHistoricalAiUsage)(db, uid, candidateData);
                currentCount = audit.proposedUsageCount;
                auditedOnTheFly = true;
            }
            const activeIds = Array.isArray(candidateData.activeReservationIds)
                ? candidateData.activeReservationIds
                : [];
            // Check quota invariant: completed + active < 3
            if (currentCount + activeIds.length >= exports.MAX_TRIAL_AI_ATTEMPTS) {
                if (auditedOnTheFly) {
                    transaction.update(candidateRef, {
                        trialAiUsageCount: currentCount,
                        lastUpdated: new Date().toISOString(),
                    });
                }
                return {
                    action: "QUOTA_EXHAUSTED",
                    isPaid: false,
                    remainingAttempts: 0,
                    message: `All ${exports.MAX_TRIAL_AI_ATTEMPTS} trial AI attempts have been used. Upgrade to Premium.`,
                };
            }
            // Atomically reserve attempt (do NOT increment trialAiUsageCount yet!)
            transaction.set(requestRef, {
                requestId,
                feature,
                signature: signature || null,
                status: "reserved",
                isPaid: false,
                hasPayloadDoc: false,
                reservationExpiresAt: leaseExpiry,
                createdAt: nowTs,
            });
            const candidateUpdate = {
                activeReservationIds: [...activeIds, requestId],
                lastUpdated: new Date().toISOString(),
            };
            if (auditedOnTheFly) {
                candidateUpdate.trialAiUsageCount = currentCount;
            }
            transaction.update(candidateRef, candidateUpdate);
            const remaining = exports.MAX_TRIAL_AI_ATTEMPTS - (currentCount + activeIds.length + 1);
            return {
                action: "PROCEED_TRIAL",
                isPaid: false,
                remainingAttempts: remaining,
            };
        }
        return {
            action: "UNAUTHORIZED",
            message: "Candidate has no active trial or subscription entitlement.",
        };
    });
}
/**
 * Dedicated helper to register a completed Career Readiness cache-hit request identity.
 * - Creates a permanent completed request record with isCacheHit: true.
 * - Does not create a transient payload document (signature cache is authoritative source).
 * - Consumes zero trial quota and works even when trial usage is already 3/3.
 */
async function recordCacheHitAiRequest(db, params) {
    const { uid, requestId, signature } = params;
    if (!isValidUuidV4(requestId)) {
        return {
            recorded: false,
            action: "REJECT_TERMINAL",
            message: "Invalid requestId: must be a valid RFC 4122 UUIDv4",
        };
    }
    if (!signature || typeof signature !== "string" || !signature.trim()) {
        return {
            recorded: false,
            action: "REJECT_SIGNATURE_MISMATCH",
            message: "Signature is required for career readiness",
        };
    }
    const cleanSig = signature.trim();
    const candidateRef = db.collection("candidates").doc(uid);
    const requestRef = candidateRef.collection("ai_requests").doc(requestId);
    const cacheRef = candidateRef.collection("guidance_cache").doc(cleanSig);
    return await db.runTransaction(async (transaction) => {
        var _a, _b;
        // 1. ALL READS FIRST
        const [candidateDoc, requestDoc, cacheDoc] = await Promise.all([
            transaction.get(candidateRef),
            transaction.get(requestRef),
            transaction.get(cacheRef),
        ]);
        if (!candidateDoc.exists) {
            return { recorded: false, action: "NOT_FOUND", message: "Candidate profile not found." };
        }
        const candidateData = candidateDoc.data() || {};
        const entitlement = (0, entitlement_1.evaluateCandidateEntitlementData)(candidateData);
        if (!entitlement.hasAccess) {
            return { recorded: false, action: "UNAUTHORIZED", message: "An active subscription or free trial is required." };
        }
        const isPaid = entitlement.reason === "valid_paid";
        const cachedGuidance = cacheDoc.exists && ((_a = cacheDoc.data()) === null || _a === void 0 ? void 0 : _a.status) === "ready" ? (_b = cacheDoc.data()) === null || _b === void 0 ? void 0 : _b.guidance : null;
        // 2. EVALUATE EXISTING REQUEST (IDEMPOTENCY & BINDING)
        if (requestDoc.exists) {
            const req = requestDoc.data();
            const mismatch = validateRequestBinding(req, "career_readiness", cleanSig);
            if (mismatch) {
                return { recorded: false, action: mismatch.action, message: mismatch.message };
            }
            if (req.status === "completed") {
                return {
                    recorded: true,
                    action: "RETURN_CACHE",
                    isPaid: req.isPaid,
                    guidance: cachedGuidance,
                    message: "Replaying completed cache hit from signature cache.",
                };
            }
            return {
                recorded: false,
                action: "REJECT_TERMINAL",
                message: `Cannot register cache hit for requestId in state: ${req.status}`,
            };
        }
        // 3. NEW REQUEST: CREATE PERMANENT COMPLETED CACHE-HIT IDENTITY
        const nowTs = admin.firestore.Timestamp.now();
        transaction.set(requestRef, {
            requestId,
            feature: "career_readiness",
            signature: cleanSig,
            status: "completed",
            isPaid,
            isCacheHit: true,
            hasPayloadDoc: false, // Authoritative source is signature cache
            completedAt: nowTs,
            createdAt: nowTs,
        });
        // Zero quota used: activeReservationIds and trialAiUsageCount are NOT modified
        return {
            recorded: true,
            action: "RETURN_CACHE",
            isPaid,
            guidance: cachedGuidance,
            message: "Successfully recorded cache-hit request identity.",
        };
    });
}
/**
 * Atomically coordinates Career Readiness reservation, cache readiness,
 * generation lock, and monotonic sequence ordering in a single transaction.
 */
async function acquireCareerReadinessReservationAndLock(db, params) {
    const { uid, requestId, signature, forceRefresh = false } = params;
    if (!isValidUuidV4(requestId)) {
        return {
            action: "REJECT_TERMINAL",
            message: "Invalid requestId: must be a valid RFC 4122 UUIDv4",
        };
    }
    if (!signature || typeof signature !== "string" || !signature.trim()) {
        return {
            action: "REJECT_SIGNATURE_MISMATCH",
            message: "Signature is required for career readiness",
        };
    }
    const cleanSig = signature.trim();
    const candidateRef = db.collection("candidates").doc(uid);
    const requestRef = candidateRef.collection("ai_requests").doc(requestId);
    const payloadRef = requestRef.collection("payload").doc("response");
    const cacheRef = candidateRef.collection("guidance_cache").doc(cleanSig);
    return await db.runTransaction(async (transaction) => {
        var _a, _b, _c, _d, _e, _f, _g, _h, _j, _k, _l;
        // 1. ALL READS FIRST
        const [candidateDoc, requestDoc, payloadDoc, cacheDoc] = await Promise.all([
            transaction.get(candidateRef),
            transaction.get(requestRef),
            transaction.get(payloadRef),
            transaction.get(cacheRef),
        ]);
        if (!candidateDoc.exists) {
            return { action: "NOT_FOUND", message: "Candidate profile not found." };
        }
        const candidateData = candidateDoc.data() || {};
        const now = Date.now();
        // 2. EVALUATE EXISTING REQUEST (IDEMPOTENCY & BINDING)
        if (requestDoc.exists) {
            const req = requestDoc.data();
            const mismatch = validateRequestBinding(req, "career_readiness", cleanSig);
            if (mismatch) {
                return mismatch;
            }
            // Completed request
            if (req.status === "completed") {
                if (req.isCacheHit) {
                    // Cache-hit identity: authoritative source is signature cache
                    if (cacheDoc.exists && ((_a = cacheDoc.data()) === null || _a === void 0 ? void 0 : _a.guidance) != null) {
                        return {
                            action: "RETURN_CACHE",
                            isPaid: req.isPaid,
                            payload: (_b = cacheDoc.data()) === null || _b === void 0 ? void 0 : _b.guidance,
                            message: "Replaying completed cache hit from signature cache.",
                        };
                    }
                    return {
                        action: "COMPLETED_PAYLOAD_EXPIRED",
                        isPaid: req.isPaid,
                        message: "Previous cache-hit request completed, but guidance cache has expired or been removed.",
                    };
                }
                else {
                    // Generated response: check transient payload subdocument
                    if (payloadDoc.exists && ((_c = payloadDoc.data()) === null || _c === void 0 ? void 0 : _c.payload) != null) {
                        const expireAt = (0, entitlement_1.toMillis)((_d = payloadDoc.data()) === null || _d === void 0 ? void 0 : _d.expireAt);
                        if (expireAt === 0 || expireAt > now) {
                            return {
                                action: "REPLAY_PAYLOAD",
                                payload: (_e = payloadDoc.data()) === null || _e === void 0 ? void 0 : _e.payload,
                                isPaid: req.isPaid,
                                message: "Replaying stored response from previous completed request.",
                            };
                        }
                    }
                    return {
                        action: "COMPLETED_PAYLOAD_EXPIRED",
                        isPaid: req.isPaid,
                        message: "Previous request completed, but response payload has expired.",
                    };
                }
            }
            // Terminal: refunded or expired
            if (req.status === "refunded" || req.status === "expired") {
                return {
                    action: "REJECT_TERMINAL",
                    message: `Cannot reuse requestId in terminal state: ${req.status}`,
                };
            }
            // Reserved
            if (req.status === "reserved") {
                const resExpiry = (0, entitlement_1.toMillis)(req.reservationExpiresAt);
                if (resExpiry > now) {
                    return {
                        action: "IN_PROGRESS",
                        isPaid: req.isPaid,
                        message: "Request is currently in progress.",
                    };
                }
                // Reservation expired while still marked 'reserved' -> Prune & transition
                transaction.update(requestRef, {
                    status: "expired",
                    expiredAt: admin.firestore.FieldValue.serverTimestamp(),
                });
                const activeIds = Array.isArray(candidateData.activeReservationIds)
                    ? candidateData.activeReservationIds
                    : [];
                if (activeIds.includes(requestId)) {
                    transaction.update(candidateRef, {
                        activeReservationIds: activeIds.filter((id) => id !== requestId),
                        lastUpdated: new Date().toISOString(),
                    });
                }
                // Clear lock on cache document if owned by this expired request
                if (cacheDoc.exists && ((_f = cacheDoc.data()) === null || _f === void 0 ? void 0 : _f.lockOwner) === requestId) {
                    const cacheData = cacheDoc.data();
                    transaction.update(cacheRef, {
                        lockOwner: null,
                        lockExpiresAt: null,
                        status: (cacheData === null || cacheData === void 0 ? void 0 : cacheData.guidance) != null ? "ready" : "unlocked",
                        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                    });
                }
                return {
                    action: "EXPIRED_CLEANED",
                    message: "Previous reservation expired and has been cleaned up. Please submit a new request.",
                };
            }
        }
        // 3. NEW REQUEST: EVALUATE ENTITLEMENT
        const entitlement = (0, entitlement_1.evaluateCandidateEntitlementData)(candidateData);
        if (!entitlement.hasAccess) {
            return {
                action: "UNAUTHORIZED",
                message: "An active subscription or free trial is required.",
            };
        }
        const isPaid = entitlement.reason === "valid_paid";
        // 4. CHECK READY CACHE (ZERO QUOTA CACHE HIT) BEFORE QUOTA REJECTION
        const hasReadyCache = cacheDoc.exists && ((_g = cacheDoc.data()) === null || _g === void 0 ? void 0 : _g.status) === "ready" && ((_h = cacheDoc.data()) === null || _h === void 0 ? void 0 : _h.guidance) != null;
        if (hasReadyCache && !forceRefresh) {
            const nowTs = admin.firestore.Timestamp.now();
            // Record permanent completed cache-hit identity without consuming quota or holding reservation slot
            transaction.set(requestRef, {
                requestId,
                feature: "career_readiness",
                signature: cleanSig,
                status: "completed",
                isPaid,
                isCacheHit: true,
                hasPayloadDoc: false,
                completedAt: nowTs,
                createdAt: nowTs,
            });
            return {
                action: "RETURN_CACHE",
                isPaid,
                payload: (_j = cacheDoc.data()) === null || _j === void 0 ? void 0 : _j.guidance,
                message: "Returning cached career readiness guidance.",
            };
        }
        // 5. NEW GENERATION NEEDED: CHECK ACTIVE DISTRIBUTED LOCK
        const lockOwner = cacheDoc.exists ? (_k = cacheDoc.data()) === null || _k === void 0 ? void 0 : _k.lockOwner : null;
        const lockExpiresAt = cacheDoc.exists ? (0, entitlement_1.toMillis)((_l = cacheDoc.data()) === null || _l === void 0 ? void 0 : _l.lockExpiresAt) : 0;
        const isLocked = lockOwner != null && lockOwner !== requestId && lockExpiresAt > now;
        if (isLocked) {
            return {
                action: "WAIT_FOR_LOCK",
                message: "Career readiness guidance is currently being generated for this profile. Please wait or retry shortly.",
            };
        }
        // 6. CHECK TRIAL QUOTA (Paid users bypass)
        let currentCount;
        let auditedOnTheFly = false;
        if (typeof candidateData.trialAiUsageCount === "number") {
            currentCount = candidateData.trialAiUsageCount;
        }
        else {
            // Fallback: Candidate missing trialAiUsageCount -> Audit historical usage on-the-fly!
            const audit = await (0, historical_usage_1.auditCandidateHistoricalAiUsage)(db, uid, candidateData);
            currentCount = audit.proposedUsageCount;
            auditedOnTheFly = true;
        }
        const activeIds = Array.isArray(candidateData.activeReservationIds)
            ? candidateData.activeReservationIds
            : [];
        if (!isPaid) {
            if (currentCount + activeIds.length >= exports.MAX_TRIAL_AI_ATTEMPTS) {
                if (auditedOnTheFly) {
                    transaction.update(candidateRef, {
                        trialAiUsageCount: currentCount,
                        lastUpdated: new Date().toISOString(),
                    });
                }
                return {
                    action: "QUOTA_EXHAUSTED",
                    isPaid: false,
                    remainingAttempts: 0,
                    message: `All ${exports.MAX_TRIAL_AI_ATTEMPTS} trial AI attempts have been used. Upgrade to Premium.`,
                };
            }
        }
        // 7. ACQUIRE LOCK & RESERVE ATOMICALLY
        const currentSeq = typeof candidateData.careerGuidanceSeq === "number" ? candidateData.careerGuidanceSeq : 0;
        const newSeq = currentSeq + 1;
        const ttlMs = getFeatureReservationTtlMs("career_readiness"); // 90000ms
        const leaseExpiry = admin.firestore.Timestamp.fromMillis(now + ttlMs);
        const nowTs = admin.firestore.Timestamp.now();
        // Write permanent request document
        transaction.set(requestRef, {
            requestId,
            feature: "career_readiness",
            signature: cleanSig,
            status: "reserved",
            isPaid,
            isCacheHit: false,
            hasPayloadDoc: false,
            reservationExpiresAt: leaseExpiry,
            createdAt: nowTs,
        });
        // Acquire lock on signature cache document
        const cacheExistingData = cacheDoc.exists ? cacheDoc.data() : {};
        transaction.set(cacheRef, Object.assign(Object.assign({}, cacheExistingData), { signature: cleanSig, status: "locked", lockOwner: requestId, lockExpiresAt: leaseExpiry, seq: newSeq, updatedAt: nowTs }));
        // Update candidate document
        if (isPaid) {
            const paidUpdate = {
                careerGuidanceSeq: newSeq,
                lastUpdated: new Date().toISOString(),
            };
            if (auditedOnTheFly) {
                paidUpdate.trialAiUsageCount = currentCount;
            }
            transaction.update(candidateRef, paidUpdate);
            return {
                action: "PROCEED_PAID",
                isPaid: true,
                remainingAttempts: 999,
                seq: newSeq,
            };
        }
        else {
            const trialUpdate = {
                activeReservationIds: [...activeIds, requestId],
                careerGuidanceSeq: newSeq,
                lastUpdated: new Date().toISOString(),
            };
            if (auditedOnTheFly) {
                trialUpdate.trialAiUsageCount = currentCount;
            }
            transaction.update(candidateRef, trialUpdate);
            const remaining = exports.MAX_TRIAL_AI_ATTEMPTS - (currentCount + activeIds.length + 1);
            return {
                action: "PROCEED_TRIAL",
                isPaid: false,
                remainingAttempts: remaining,
                seq: newSeq,
            };
        }
    });
}
/**
 * Atomically commits a successful generation:
 * - Updates parent identity document to 'completed'.
 * - Writes transient payload document at /payload/response with 24h TTL (for generated responses).
 * - For career readiness: writes signature cache and updates latest mirror if monotonic seq is >= latestCommittedSeq.
 * - Increments trialAiUsageCount exactly once for trial candidates (never on cache hit).
 * - Removes requestId from activeReservationIds.
 */
async function commitAiRequest(db, params) {
    const { uid, requestId, feature, signature, responsePayload, isCacheHit, seq } = params;
    if (!isValidUuidV4(requestId)) {
        return { committed: false, reason: "invalid_uuid" };
    }
    const cleanSig = (signature === null || signature === void 0 ? void 0 : signature.trim()) || null;
    const isCareer = feature === "career_readiness" && cleanSig != null;
    const candidateRef = db.collection("candidates").doc(uid);
    const requestRef = candidateRef.collection("ai_requests").doc(requestId);
    const payloadRef = requestRef.collection("payload").doc("response");
    const sigCacheRef = isCareer ? candidateRef.collection("guidance_cache").doc(cleanSig) : null;
    const latestCacheRef = isCareer ? candidateRef.collection("guidance_cache").doc("latest") : null;
    return await db.runTransaction(async (transaction) => {
        var _a, _b, _c, _d, _e;
        // 1. ALL READS FIRST
        const readPromises = [
            transaction.get(candidateRef),
            transaction.get(requestRef),
        ];
        if (sigCacheRef && latestCacheRef) {
            readPromises.push(transaction.get(sigCacheRef));
            readPromises.push(transaction.get(latestCacheRef));
        }
        const [candidateDoc, requestDoc, sigCacheDoc, latestCacheDoc] = await Promise.all(readPromises);
        if (!candidateDoc.exists) {
            return { committed: false, reason: "candidate_not_found" };
        }
        if (!requestDoc.exists) {
            return { committed: false, reason: "request_not_found" };
        }
        const req = requestDoc.data();
        const now = Date.now();
        // Invariant 1: Request must be currently reserved
        if (req.status !== "reserved") {
            return { committed: false, reason: `request_not_reserved_status_${req.status}` };
        }
        // Invariant 2: Reservation must not be expired
        const resExpiry = (0, entitlement_1.toMillis)(req.reservationExpiresAt);
        if (resExpiry > 0 && resExpiry <= now) {
            // Transition to expired and prune
            transaction.update(requestRef, {
                status: "expired",
                expiredAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            const activeIds = Array.isArray((_a = candidateDoc.data()) === null || _a === void 0 ? void 0 : _a.activeReservationIds)
                ? (_b = candidateDoc.data()) === null || _b === void 0 ? void 0 : _b.activeReservationIds
                : [];
            if (activeIds.includes(requestId)) {
                transaction.update(candidateRef, {
                    activeReservationIds: activeIds.filter((id) => id !== requestId),
                    lastUpdated: new Date().toISOString(),
                });
            }
            return { committed: false, reason: "reservation_expired" };
        }
        // Invariant 3: Feature and signature match
        if (req.feature !== feature) {
            return { committed: false, reason: "feature_mismatch" };
        }
        const mismatch = validateRequestBinding(req, feature, cleanSig || undefined);
        if (mismatch) {
            return { committed: false, reason: mismatch.action.toLowerCase() };
        }
        // Invariant 4: For career readiness with signature, enforce mandatory lock ownership
        if (isCareer) {
            if (!sigCacheDoc || !sigCacheDoc.exists) {
                return { committed: false, reason: "lock_missing" };
            }
            const lockOwner = (_c = sigCacheDoc.data()) === null || _c === void 0 ? void 0 : _c.lockOwner;
            if (lockOwner !== requestId) {
                return {
                    committed: false,
                    reason: lockOwner != null ? "lock_superseded" : "lock_not_owned",
                };
            }
        }
        // Invariant 5: For trial users, requestId must be in activeReservationIds
        const candidateData = candidateDoc.data() || {};
        const activeIds = Array.isArray(candidateData.activeReservationIds)
            ? candidateData.activeReservationIds
            : [];
        if (!req.isPaid && !activeIds.includes(requestId)) {
            return { committed: false, reason: "reservation_id_missing_from_active_pool" };
        }
        // 2. ALL WRITES AFTER READS
        const hasPayload = responsePayload != null;
        // Update parent identity document (permanent status: completed)
        transaction.update(requestRef, {
            status: "completed",
            completedAt: admin.firestore.FieldValue.serverTimestamp(),
            hasPayloadDoc: hasPayload && !isCacheHit,
            isCacheHit: isCacheHit !== null && isCacheHit !== void 0 ? isCacheHit : false,
        });
        // Write transient payload subdocument with 24h TTL if payload exists and not a cache hit
        if (hasPayload && !isCacheHit) {
            const payloadExpiry = admin.firestore.Timestamp.fromMillis(now + exports.PAYLOAD_TTL_MS);
            transaction.set(payloadRef, {
                requestId,
                feature,
                payload: responsePayload,
                createdAt: admin.firestore.FieldValue.serverTimestamp(),
                expireAt: payloadExpiry,
            });
        }
        // Update signature cache and latest mirror for Career Readiness
        if (sigCacheRef && latestCacheRef && cleanSig) {
            const nowTs = admin.firestore.FieldValue.serverTimestamp();
            const reqSeq = typeof seq === "number" ? seq : ((sigCacheDoc === null || sigCacheDoc === void 0 ? void 0 : sigCacheDoc.exists) ? (_d = sigCacheDoc.data()) === null || _d === void 0 ? void 0 : _d.seq : null);
            // Commit signature-specific cache document
            transaction.set(sigCacheRef, {
                signature: cleanSig,
                status: "ready",
                guidance: responsePayload,
                lockOwner: null,
                lockExpiresAt: null,
                seq: reqSeq,
                cachedAt: nowTs,
                updatedAt: nowTs,
            });
            // Monotonic sequence protection for guidance_cache/latest
            const latestCommittedSeq = typeof candidateData.latestCommittedGuidanceSeq === "number"
                ? candidateData.latestCommittedGuidanceSeq
                : (latestCacheDoc && latestCacheDoc.exists ? (((_e = latestCacheDoc.data()) === null || _e === void 0 ? void 0 : _e.seq) || 0) : 0);
            if (reqSeq != null && reqSeq >= latestCommittedSeq) {
                transaction.set(latestCacheRef, {
                    signature: cleanSig,
                    guidance: responsePayload,
                    seq: reqSeq,
                    updatedAt: nowTs,
                });
                transaction.update(candidateRef, {
                    latestCommittedGuidanceSeq: reqSeq,
                });
            }
        }
        // Update candidate quota: Trial new generation increments quota; Paid or Cache-Hit does NOT
        if (!req.isPaid && !isCacheHit) {
            const currentCount = typeof candidateData.trialAiUsageCount === "number" ? candidateData.trialAiUsageCount : 0;
            transaction.update(candidateRef, {
                activeReservationIds: activeIds.filter((id) => id !== requestId),
                trialAiUsageCount: currentCount + 1,
                lastAiUsageAt: admin.firestore.FieldValue.serverTimestamp(),
                lastUpdated: new Date().toISOString(),
            });
            return { committed: true, totalUsed: currentCount + 1 };
        }
        else {
            // Paid user or Cache Hit: trialAiUsageCount is NOT incremented
            transaction.update(candidateRef, {
                activeReservationIds: activeIds.filter((id) => id !== requestId),
                lastAiUsageAt: admin.firestore.FieldValue.serverTimestamp(),
                lastUpdated: new Date().toISOString(),
            });
            return { committed: true, totalUsed: candidateData.trialAiUsageCount || 0 };
        }
    });
}
/**
 * Atomically refunds a failed or aborted generation request:
 * - Updates request record to 'refunded'.
 * - Releases signature cache lock if owned by this request.
 * - Removes requestId from activeReservationIds.
 * - Never increments or decrements trialAiUsageCount.
 */
async function refundAiRequest(db, params) {
    const { uid, requestId, feature, failureReason, signature } = params;
    if (!isValidUuidV4(requestId)) {
        return { refunded: false, reason: "invalid_uuid" };
    }
    const cleanSig = (signature === null || signature === void 0 ? void 0 : signature.trim()) || null;
    const isCareer = feature === "career_readiness" && cleanSig != null;
    const candidateRef = db.collection("candidates").doc(uid);
    const requestRef = candidateRef.collection("ai_requests").doc(requestId);
    const sigCacheRef = isCareer ? candidateRef.collection("guidance_cache").doc(cleanSig) : null;
    return await db.runTransaction(async (transaction) => {
        var _a;
        // 1. ALL READS FIRST
        const readPromises = [
            transaction.get(candidateRef),
            transaction.get(requestRef),
        ];
        if (sigCacheRef) {
            readPromises.push(transaction.get(sigCacheRef));
        }
        const [candidateDoc, requestDoc, sigCacheDoc] = await Promise.all(readPromises);
        if (!candidateDoc.exists || !requestDoc.exists) {
            return { refunded: false, reason: "not_found" };
        }
        const req = requestDoc.data();
        if (req.status !== "reserved") {
            return { refunded: false, reason: `not_reserved_status_${req.status}` };
        }
        if (req.feature !== feature) {
            return { refunded: false, reason: "feature_mismatch" };
        }
        // 2. ALL WRITES AFTER READS
        transaction.update(requestRef, {
            status: "refunded",
            refundedAt: admin.firestore.FieldValue.serverTimestamp(),
            failureReason: failureReason || "unspecified_failure",
        });
        const candidateData = candidateDoc.data() || {};
        const activeIds = Array.isArray(candidateData.activeReservationIds)
            ? candidateData.activeReservationIds
            : [];
        // Atomically remove only current requestId; trialAiUsageCount is UNTOUCHED
        transaction.update(candidateRef, {
            activeReservationIds: activeIds.filter((id) => id !== requestId),
            lastUpdated: new Date().toISOString(),
        });
        // Clear lock only if this request currently owns it
        if (sigCacheRef && sigCacheDoc && sigCacheDoc.exists) {
            if (((_a = sigCacheDoc.data()) === null || _a === void 0 ? void 0 : _a.lockOwner) === requestId) {
                const cacheData = sigCacheDoc.data();
                transaction.update(sigCacheRef, {
                    lockOwner: null,
                    lockExpiresAt: null,
                    status: (cacheData === null || cacheData === void 0 ? void 0 : cacheData.guidance) != null ? "ready" : "unlocked",
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                });
            }
        }
        return { refunded: true };
    });
}
/**
 * Explicitly cleans up an expired reservation, releases the slot,
 * and clears any signature cache lock if owned by this request.
 */
async function cleanupExpiredAiRequest(db, uid, requestId) {
    if (!isValidUuidV4(requestId))
        return false;
    const candidateRef = db.collection("candidates").doc(uid);
    const requestRef = candidateRef.collection("ai_requests").doc(requestId);
    return await db.runTransaction(async (transaction) => {
        var _a, _b, _c;
        // 1. ALL READS FIRST
        const [candidateDoc, requestDoc] = await Promise.all([
            transaction.get(candidateRef),
            transaction.get(requestRef),
        ]);
        if (!candidateDoc.exists || !requestDoc.exists)
            return false;
        const req = requestDoc.data();
        const now = Date.now();
        if (req.status === "reserved" && (0, entitlement_1.toMillis)(req.reservationExpiresAt) <= now) {
            let sigCacheDoc = null;
            let sigCacheRef = null;
            if (req.feature === "career_readiness" && req.signature) {
                sigCacheRef = candidateRef.collection("guidance_cache").doc(req.signature);
                sigCacheDoc = await transaction.get(sigCacheRef);
            }
            // 2. ALL WRITES AFTER READS
            transaction.update(requestRef, {
                status: "expired",
                expiredAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            const activeIds = Array.isArray((_a = candidateDoc.data()) === null || _a === void 0 ? void 0 : _a.activeReservationIds)
                ? (_b = candidateDoc.data()) === null || _b === void 0 ? void 0 : _b.activeReservationIds
                : [];
            transaction.update(candidateRef, {
                activeReservationIds: activeIds.filter((id) => id !== requestId),
                lastUpdated: new Date().toISOString(),
            });
            if (sigCacheRef && sigCacheDoc && sigCacheDoc.exists) {
                if (((_c = sigCacheDoc.data()) === null || _c === void 0 ? void 0 : _c.lockOwner) === requestId) {
                    const cacheData = sigCacheDoc.data();
                    transaction.update(sigCacheRef, {
                        lockOwner: null,
                        lockExpiresAt: null,
                        status: (cacheData === null || cacheData === void 0 ? void 0 : cacheData.guidance) != null ? "ready" : "unlocked",
                        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                    });
                }
            }
            return true;
        }
        return false;
    });
}
/**
 * Reads an existing request identity and its payload subdocument (if not expired).
 */
async function getAiRequestRecord(db, uid, requestId) {
    var _a;
    if (!isValidUuidV4(requestId)) {
        return { record: null, payload: null };
    }
    const candidateRef = db.collection("candidates").doc(uid);
    const requestRef = candidateRef.collection("ai_requests").doc(requestId);
    const payloadRef = requestRef.collection("payload").doc("response");
    const [requestDoc, payloadDoc] = await Promise.all([
        requestRef.get(),
        payloadRef.get(),
    ]);
    if (!requestDoc.exists) {
        return { record: null, payload: null };
    }
    const record = requestDoc.data();
    let payload = null;
    if (payloadDoc.exists) {
        const payloadData = payloadDoc.data();
        const expireAt = (0, entitlement_1.toMillis)(payloadData === null || payloadData === void 0 ? void 0 : payloadData.expireAt);
        if (expireAt === 0 || expireAt > Date.now()) {
            payload = (_a = payloadData === null || payloadData === void 0 ? void 0 : payloadData.payload) !== null && _a !== void 0 ? _a : null;
        }
    }
    return { record, payload };
}
//# sourceMappingURL=ai_usage.js.map