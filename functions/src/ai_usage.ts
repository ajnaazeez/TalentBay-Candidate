import * as admin from "firebase-admin";
import { evaluateCandidateEntitlementData, toMillis } from "./entitlement";
import { auditCandidateHistoricalAiUsage } from "./historical_usage";

export const UUIDV4_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
export const MAX_TRIAL_AI_ATTEMPTS = 3;
export const PAYLOAD_TTL_MS = 24 * 60 * 60 * 1000; // 24 hours

export type AiFeature = "assessment" | "career_readiness";
export type AiRequestStatus = "reserved" | "completed" | "refunded" | "expired";

export interface AiRequestRecord {
  requestId: string;
  feature: AiFeature;
  signature?: string | null;
  status: AiRequestStatus;
  isPaid: boolean;
  isCacheHit?: boolean;
  hasPayloadDoc: boolean;
  reservationExpiresAt?: admin.firestore.Timestamp | null;
  createdAt: admin.firestore.Timestamp;
  completedAt?: admin.firestore.Timestamp | null;
  refundedAt?: admin.firestore.Timestamp | null;
  expiredAt?: admin.firestore.Timestamp | null;
  failureReason?: string | null;
}

export interface ReservationParams {
  uid: string;
  requestId: string;
  feature: AiFeature;
  signature?: string;
}

export type ReservationAction =
  | "PROCEED_TRIAL"
  | "PROCEED_PAID"
  | "RETURN_CACHE"
  | "WAIT_FOR_LOCK"
  | "REPLAY_PAYLOAD"
  | "COMPLETED_PAYLOAD_EXPIRED"
  | "IN_PROGRESS"
  | "EXPIRED_CLEANED"
  | "REJECT_TERMINAL"
  | "REJECT_FEATURE_MISMATCH"
  | "REJECT_SIGNATURE_MISMATCH"
  | "QUOTA_EXHAUSTED"
  | "UNAUTHORIZED"
  | "NOT_FOUND";

export interface ReservationResult {
  action: ReservationAction;
  isPaid?: boolean;
  remainingAttempts?: number;
  payload?: any;
  message?: string;
  seq?: number;
}

export interface CareerReadinessReservationParams {
  uid: string;
  requestId: string;
  signature: string;
  forceRefresh?: boolean;
}

export interface CareerReadinessReservationResult {
  action: ReservationAction;
  isPaid?: boolean;
  remainingAttempts?: number;
  payload?: any;
  seq?: number;
  message?: string;
}

export interface RecordCacheHitParams {
  uid: string;
  requestId: string;
  signature: string;
}

export interface RecordCacheHitResult {
  recorded: boolean;
  action:
    | "RETURN_CACHE"
    | "REJECT_TERMINAL"
    | "REJECT_FEATURE_MISMATCH"
    | "REJECT_SIGNATURE_MISMATCH"
    | "UNAUTHORIZED"
    | "NOT_FOUND";
  isPaid?: boolean;
  guidance?: any;
  message?: string;
}

export interface CommitParams {
  uid: string;
  requestId: string;
  feature: AiFeature;
  signature?: string;
  responsePayload?: any;
  isCacheHit?: boolean;
  seq?: number;
}

export interface CommitResult {
  committed: boolean;
  reason?: string;
  totalUsed?: number;
}

export interface RefundParams {
  uid: string;
  requestId: string;
  feature: AiFeature;
  failureReason?: string;
  signature?: string;
}

export interface RefundResult {
  refunded: boolean;
  reason?: string;
}

/**
 * Validates whether the given string is a strictly compliant RFC 4122 UUID v4.
 */
export function isValidUuidV4(requestId: string): boolean {
  if (typeof requestId !== "string") return false;
  return UUIDV4_REGEX.test(requestId.trim());
}

/**
 * Returns the feature-specific reservation TTL in milliseconds:
 * - Assessment: 150 seconds (150,000 ms)
 * - Career Readiness: 90 seconds (90,000 ms)
 */
export function getFeatureReservationTtlMs(feature: AiFeature): number {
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
export function validateRequestBinding(
  req: AiRequestRecord,
  feature: AiFeature,
  signature?: string
): ReservationResult | null {
  // Guard 1: Feature Mismatch
  if (req.feature !== feature) {
    return {
      action: "REJECT_FEATURE_MISMATCH",
      message: `Cannot reuse requestId: originally bound to '${req.feature}', received '${feature}'`,
    };
  }

  // Guard 2: Signature Validation
  if (req.feature === "career_readiness") {
    const storedSig = req.signature?.trim() || null;
    const incomingSig = signature?.trim() || null;

    if (storedSig != null) {
      if (incomingSig == null || storedSig !== incomingSig) {
        return {
          action: "REJECT_SIGNATURE_MISMATCH",
          message: "Cannot reuse requestId: signature mismatch or omitted signature for career readiness",
        };
      }
    } else {
      if (incomingSig != null) {
        return {
          action: "REJECT_SIGNATURE_MISMATCH",
          message: "Cannot reuse requestId: stored request has no signature but signature was supplied",
        };
      }
    }
  } else {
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
export async function reserveAiRequest(
  db: FirebaseFirestore.Firestore,
  params: ReservationParams
): Promise<ReservationResult> {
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
      const req = requestDoc.data() as AiRequestRecord;

      const mismatch = validateRequestBinding(req, feature, signature);
      if (mismatch) {
        return mismatch;
      }

      // Status: completed
      if (req.status === "completed") {
        if (payloadDoc.exists && payloadDoc.data()?.payload != null) {
          const expireAt = toMillis(payloadDoc.data()?.expireAt);
          if (expireAt === 0 || expireAt > now) {
            return {
              action: "REPLAY_PAYLOAD",
              payload: payloadDoc.data()?.payload,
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
        const resExpiry = toMillis(req.reservationExpiresAt);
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

        const activeIds: string[] = Array.isArray(candidateData.activeReservationIds)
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
    const entitlement = evaluateCandidateEntitlementData(candidateData);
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
      let currentCount: number;
      let auditedOnTheFly = false;
      if (typeof candidateData.trialAiUsageCount === "number") {
        currentCount = candidateData.trialAiUsageCount;
      } else {
        // Fallback: Candidate missing trialAiUsageCount -> Audit historical usage on-the-fly!
        const audit = await auditCandidateHistoricalAiUsage(db, uid, candidateData);
        currentCount = audit.proposedUsageCount;
        auditedOnTheFly = true;
      }

      const activeIds: string[] = Array.isArray(candidateData.activeReservationIds)
        ? candidateData.activeReservationIds
        : [];

      // Check quota invariant: completed + active < 3
      if (currentCount + activeIds.length >= MAX_TRIAL_AI_ATTEMPTS) {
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
          message: `All ${MAX_TRIAL_AI_ATTEMPTS} trial AI attempts have been used. Upgrade to Premium.`,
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

      const candidateUpdate: Record<string, any> = {
        activeReservationIds: [...activeIds, requestId],
        lastUpdated: new Date().toISOString(),
      };
      if (auditedOnTheFly) {
        candidateUpdate.trialAiUsageCount = currentCount;
      }

      transaction.update(candidateRef, candidateUpdate);

      const remaining = MAX_TRIAL_AI_ATTEMPTS - (currentCount + activeIds.length + 1);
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
export async function recordCacheHitAiRequest(
  db: FirebaseFirestore.Firestore,
  params: RecordCacheHitParams
): Promise<RecordCacheHitResult> {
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
    const entitlement = evaluateCandidateEntitlementData(candidateData);
    if (!entitlement.hasAccess) {
      return { recorded: false, action: "UNAUTHORIZED", message: "An active subscription or free trial is required." };
    }
    const isPaid = entitlement.reason === "valid_paid";

    const cachedGuidance = cacheDoc.exists && cacheDoc.data()?.status === "ready" ? cacheDoc.data()?.guidance : null;

    // 2. EVALUATE EXISTING REQUEST (IDEMPOTENCY & BINDING)
    if (requestDoc.exists) {
      const req = requestDoc.data() as AiRequestRecord;
      const mismatch = validateRequestBinding(req, "career_readiness", cleanSig);
      if (mismatch) {
        return { recorded: false, action: mismatch.action as any, message: mismatch.message };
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
export async function acquireCareerReadinessReservationAndLock(
  db: FirebaseFirestore.Firestore,
  params: CareerReadinessReservationParams
): Promise<CareerReadinessReservationResult> {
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
      const req = requestDoc.data() as AiRequestRecord;
      const mismatch = validateRequestBinding(req, "career_readiness", cleanSig);
      if (mismatch) {
        return mismatch as CareerReadinessReservationResult;
      }

      // Completed request
      if (req.status === "completed") {
        if (req.isCacheHit) {
          // Cache-hit identity: authoritative source is signature cache
          if (cacheDoc.exists && cacheDoc.data()?.guidance != null) {
            return {
              action: "RETURN_CACHE",
              isPaid: req.isPaid,
              payload: cacheDoc.data()?.guidance,
              message: "Replaying completed cache hit from signature cache.",
            };
          }
          return {
            action: "COMPLETED_PAYLOAD_EXPIRED",
            isPaid: req.isPaid,
            message: "Previous cache-hit request completed, but guidance cache has expired or been removed.",
          };
        } else {
          // Generated response: check transient payload subdocument
          if (payloadDoc.exists && payloadDoc.data()?.payload != null) {
            const expireAt = toMillis(payloadDoc.data()?.expireAt);
            if (expireAt === 0 || expireAt > now) {
              return {
                action: "REPLAY_PAYLOAD",
                payload: payloadDoc.data()?.payload,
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
        const resExpiry = toMillis(req.reservationExpiresAt);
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

        const activeIds: string[] = Array.isArray(candidateData.activeReservationIds)
          ? candidateData.activeReservationIds
          : [];
        if (activeIds.includes(requestId)) {
          transaction.update(candidateRef, {
            activeReservationIds: activeIds.filter((id) => id !== requestId),
            lastUpdated: new Date().toISOString(),
          });
        }

        // Clear lock on cache document if owned by this expired request
        if (cacheDoc.exists && cacheDoc.data()?.lockOwner === requestId) {
          const cacheData = cacheDoc.data();
          transaction.update(cacheRef, {
            lockOwner: null,
            lockExpiresAt: null,
            status: cacheData?.guidance != null ? "ready" : "unlocked",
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
    const entitlement = evaluateCandidateEntitlementData(candidateData);
    if (!entitlement.hasAccess) {
      return {
        action: "UNAUTHORIZED",
        message: "An active subscription or free trial is required.",
      };
    }
    const isPaid = entitlement.reason === "valid_paid";

    // 4. CHECK READY CACHE (ZERO QUOTA CACHE HIT) BEFORE QUOTA REJECTION
    const hasReadyCache = cacheDoc.exists && cacheDoc.data()?.status === "ready" && cacheDoc.data()?.guidance != null;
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
        payload: cacheDoc.data()?.guidance,
        message: "Returning cached career readiness guidance.",
      };
    }

    // 5. NEW GENERATION NEEDED: CHECK ACTIVE DISTRIBUTED LOCK
    const lockOwner = cacheDoc.exists ? cacheDoc.data()?.lockOwner : null;
    const lockExpiresAt = cacheDoc.exists ? toMillis(cacheDoc.data()?.lockExpiresAt) : 0;
    const isLocked = lockOwner != null && lockOwner !== requestId && lockExpiresAt > now;

    if (isLocked) {
      return {
        action: "WAIT_FOR_LOCK",
        message: "Career readiness guidance is currently being generated for this profile. Please wait or retry shortly.",
      };
    }

    // 6. CHECK TRIAL QUOTA (Paid users bypass)
    let currentCount: number;
    let auditedOnTheFly = false;
    if (typeof candidateData.trialAiUsageCount === "number") {
      currentCount = candidateData.trialAiUsageCount;
    } else {
      // Fallback: Candidate missing trialAiUsageCount -> Audit historical usage on-the-fly!
      const audit = await auditCandidateHistoricalAiUsage(db, uid, candidateData);
      currentCount = audit.proposedUsageCount;
      auditedOnTheFly = true;
    }

    const activeIds: string[] = Array.isArray(candidateData.activeReservationIds)
      ? candidateData.activeReservationIds
      : [];

    if (!isPaid) {
      if (currentCount + activeIds.length >= MAX_TRIAL_AI_ATTEMPTS) {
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
          message: `All ${MAX_TRIAL_AI_ATTEMPTS} trial AI attempts have been used. Upgrade to Premium.`,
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
    transaction.set(cacheRef, {
      ...cacheExistingData,
      signature: cleanSig,
      status: "locked",
      lockOwner: requestId,
      lockExpiresAt: leaseExpiry,
      seq: newSeq,
      updatedAt: nowTs,
    });

    // Update candidate document
    if (isPaid) {
      const paidUpdate: Record<string, any> = {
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
    } else {
      const trialUpdate: Record<string, any> = {
        activeReservationIds: [...activeIds, requestId],
        careerGuidanceSeq: newSeq,
        lastUpdated: new Date().toISOString(),
      };
      if (auditedOnTheFly) {
        trialUpdate.trialAiUsageCount = currentCount;
      }
      transaction.update(candidateRef, trialUpdate);
      const remaining = MAX_TRIAL_AI_ATTEMPTS - (currentCount + activeIds.length + 1);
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
export async function commitAiRequest(
  db: FirebaseFirestore.Firestore,
  params: CommitParams
): Promise<CommitResult> {
  const { uid, requestId, feature, signature, responsePayload, isCacheHit, seq } = params;

  if (!isValidUuidV4(requestId)) {
    return { committed: false, reason: "invalid_uuid" };
  }

  const cleanSig = signature?.trim() || null;
  const isCareer = feature === "career_readiness" && cleanSig != null;

  const candidateRef = db.collection("candidates").doc(uid);
  const requestRef = candidateRef.collection("ai_requests").doc(requestId);
  const payloadRef = requestRef.collection("payload").doc("response");

  const sigCacheRef = isCareer ? candidateRef.collection("guidance_cache").doc(cleanSig) : null;
  const latestCacheRef = isCareer ? candidateRef.collection("guidance_cache").doc("latest") : null;

  return await db.runTransaction(async (transaction) => {
    // 1. ALL READS FIRST
    const readPromises: Promise<any>[] = [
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

    const req = requestDoc.data() as AiRequestRecord;
    const now = Date.now();

    // Invariant 1: Request must be currently reserved
    if (req.status !== "reserved") {
      return { committed: false, reason: `request_not_reserved_status_${req.status}` };
    }

    // Invariant 2: Reservation must not be expired
    const resExpiry = toMillis(req.reservationExpiresAt);
    if (resExpiry > 0 && resExpiry <= now) {
      // Transition to expired and prune
      transaction.update(requestRef, {
        status: "expired",
        expiredAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      const activeIds: string[] = Array.isArray(candidateDoc.data()?.activeReservationIds)
        ? candidateDoc.data()?.activeReservationIds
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

      const lockOwner = sigCacheDoc.data()?.lockOwner;

      if (lockOwner !== requestId) {
        return {
          committed: false,
          reason: lockOwner != null ? "lock_superseded" : "lock_not_owned",
        };
      }
    }

    // Invariant 5: For trial users, requestId must be in activeReservationIds
    const candidateData = candidateDoc.data() || {};
    const activeIds: string[] = Array.isArray(candidateData.activeReservationIds)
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
      isCacheHit: isCacheHit ?? false,
    });

    // Write transient payload subdocument with 24h TTL if payload exists and not a cache hit
    if (hasPayload && !isCacheHit) {
      const payloadExpiry = admin.firestore.Timestamp.fromMillis(now + PAYLOAD_TTL_MS);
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
      const reqSeq = typeof seq === "number" ? seq : (sigCacheDoc?.exists ? sigCacheDoc.data()?.seq : null);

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
        : (latestCacheDoc && latestCacheDoc.exists ? (latestCacheDoc.data()?.seq || 0) : 0);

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
    } else {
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
export async function refundAiRequest(
  db: FirebaseFirestore.Firestore,
  params: RefundParams
): Promise<RefundResult> {
  const { uid, requestId, feature, failureReason, signature } = params;

  if (!isValidUuidV4(requestId)) {
    return { refunded: false, reason: "invalid_uuid" };
  }

  const cleanSig = signature?.trim() || null;
  const isCareer = feature === "career_readiness" && cleanSig != null;

  const candidateRef = db.collection("candidates").doc(uid);
  const requestRef = candidateRef.collection("ai_requests").doc(requestId);
  const sigCacheRef = isCareer ? candidateRef.collection("guidance_cache").doc(cleanSig) : null;

  return await db.runTransaction(async (transaction) => {
    // 1. ALL READS FIRST
    const readPromises: Promise<any>[] = [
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

    const req = requestDoc.data() as AiRequestRecord;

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
    const activeIds: string[] = Array.isArray(candidateData.activeReservationIds)
      ? candidateData.activeReservationIds
      : [];

    // Atomically remove only current requestId; trialAiUsageCount is UNTOUCHED
    transaction.update(candidateRef, {
      activeReservationIds: activeIds.filter((id) => id !== requestId),
      lastUpdated: new Date().toISOString(),
    });

    // Clear lock only if this request currently owns it
    if (sigCacheRef && sigCacheDoc && sigCacheDoc.exists) {
      if (sigCacheDoc.data()?.lockOwner === requestId) {
        const cacheData = sigCacheDoc.data();
        transaction.update(sigCacheRef, {
          lockOwner: null,
          lockExpiresAt: null,
          status: cacheData?.guidance != null ? "ready" : "unlocked",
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
export async function cleanupExpiredAiRequest(
  db: FirebaseFirestore.Firestore,
  uid: string,
  requestId: string
): Promise<boolean> {
  if (!isValidUuidV4(requestId)) return false;

  const candidateRef = db.collection("candidates").doc(uid);
  const requestRef = candidateRef.collection("ai_requests").doc(requestId);

  return await db.runTransaction(async (transaction) => {
    // 1. ALL READS FIRST
    const [candidateDoc, requestDoc] = await Promise.all([
      transaction.get(candidateRef),
      transaction.get(requestRef),
    ]);

    if (!candidateDoc.exists || !requestDoc.exists) return false;

    const req = requestDoc.data() as AiRequestRecord;
    const now = Date.now();

    if (req.status === "reserved" && toMillis(req.reservationExpiresAt) <= now) {
      let sigCacheDoc: FirebaseFirestore.DocumentSnapshot | null = null;
      let sigCacheRef: FirebaseFirestore.DocumentReference | null = null;

      if (req.feature === "career_readiness" && req.signature) {
        sigCacheRef = candidateRef.collection("guidance_cache").doc(req.signature);
        sigCacheDoc = await transaction.get(sigCacheRef);
      }

      // 2. ALL WRITES AFTER READS
      transaction.update(requestRef, {
        status: "expired",
        expiredAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      const activeIds: string[] = Array.isArray(candidateDoc.data()?.activeReservationIds)
        ? candidateDoc.data()?.activeReservationIds
        : [];

      transaction.update(candidateRef, {
        activeReservationIds: activeIds.filter((id) => id !== requestId),
        lastUpdated: new Date().toISOString(),
      });

      if (sigCacheRef && sigCacheDoc && sigCacheDoc.exists) {
        if (sigCacheDoc.data()?.lockOwner === requestId) {
          const cacheData = sigCacheDoc.data();
          transaction.update(sigCacheRef, {
            lockOwner: null,
            lockExpiresAt: null,
            status: cacheData?.guidance != null ? "ready" : "unlocked",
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
export async function getAiRequestRecord(
  db: FirebaseFirestore.Firestore,
  uid: string,
  requestId: string
): Promise<{ record: AiRequestRecord | null; payload: any | null }> {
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

  const record = requestDoc.data() as AiRequestRecord;
  let payload: any = null;

  if (payloadDoc.exists) {
    const payloadData = payloadDoc.data();
    const expireAt = toMillis(payloadData?.expireAt);
    if (expireAt === 0 || expireAt > Date.now()) {
      payload = payloadData?.payload ?? null;
    }
  }

  return { record, payload };
}

