import * as admin from "firebase-admin";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { parseEntitlementDate, verifyCandidateEntitlement } from "./entitlement";

export const MENTORSHIP_COLLECTIONS = {
  MENTORS: "mentors",
  MENTOR_REQUESTS: "mentor_requests",
  MENTOR_CHATS: "mentor_chats",
  CANDIDATE_MENTORSHIP_PROFILES: "candidate_mentorship_profiles",
  CANDIDATES: "candidates",
  NOTIFICATIONS: "notifications",
  NOTIFICATION_RECRUTER: "notification_recruter",
  NOTIFICATION_CANDIDATE: "notification_candidate",
} as const;

export type MentorshipRequestStatus = "pending" | "accepted" | "declined" | "cancelled";
export type MentorshipInitiator = "candidate" | "mentor";

export interface PublicMentorProfile {
  uid: string;
  fullName: string;
  jobTitle: string;
  company: string;
  experienceYears: number;
  expertiseAreas: string[];
  languages: string[];
  bio: string;
  avatarUrl: string | null;
  linkedInUrl: string | null;
  isAvailable: boolean;
  isEligible: boolean;
  updatedAt: string | null;
}

export interface SafeCandidateMentorshipProfile {
  uid: string;
  displayName: string;
  headline: string;
  skills: string[];
  experienceSummary: string;
  openToMentorship: boolean;
  mentorshipGoals: string;
  guidanceAreas: string[];
  updatedAt: string;
}

export function buildMentorRequestId(mentorId: string, candidateId: string): string {
  return `req_m:${mentorId.trim()}:c:${candidateId.trim()}`;
}

export function buildMentorChatId(requestId: string): string {
  return `mchat_${requestId.trim()}`;
}

export function isMentorPairBlocked(
  chatData: Record<string, unknown> | undefined | null
): boolean {
  if (!chatData) return false;
  if (chatData.isBlocked === true) return true;
  return Array.isArray(chatData.blockedBy) && chatData.blockedBy.length > 0;
}

function toIsoStringOrNull(val: unknown): string | null {
  if (!val) return null;
  if (typeof val === "string") {
    const trimmed = val.trim();
    return trimmed.length > 0 ? trimmed : null;
  }
  const d = parseEntitlementDate(val);
  return d ? d.toISOString() : null;
}

function normalizeStringList(val: unknown, maxItems: number, maxItemLength = 80): string[] {
  if (!Array.isArray(val)) return [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const item of val) {
    if (typeof item !== "string") continue;
    const trimmed = item.trim().slice(0, maxItemLength);
    if (!trimmed) continue;
    const key = trimmed.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(trimmed);
    if (out.length >= maxItems) break;
  }
  return out;
}

/**
 * Authoritative mentor subscription check against /mentors/{mentorId}/private/account.
 * Requires `isSubscribed === true` and an unexpired `subscriptionExpiry`.
 */
export function isMentorSubscriptionActive(
  privateData: Record<string, unknown> | undefined | null,
  now: Date = new Date()
): boolean {
  if (!privateData) return false;
  if (privateData.isSubscribed !== true) return false;

  const expiry = parseEntitlementDate(privateData.subscriptionExpiry);
  if (!expiry) return false;

  return expiry.getTime() > now.getTime();
}

/**
 * Strips any accidental sensitive/private keys and normalizes a public /mentors/{uid} document.
 */
export function sanitizePublicMentorProfile(
  mentorId: string,
  data: Record<string, unknown> | undefined | null,
  options?: { isEligible?: boolean }
): PublicMentorProfile {
  const safe = data || {};
  const rawExp = Number(safe.experienceYears);
  const experienceYears = Number.isFinite(rawExp) && rawExp >= 0 ? Math.min(60, Math.floor(rawExp)) : 0;

  return {
    uid: mentorId,
    fullName: typeof safe.fullName === "string" && safe.fullName.trim() ? safe.fullName.trim() : "TalentBay Mentor",
    jobTitle: typeof safe.jobTitle === "string" ? safe.jobTitle.trim() : "",
    company: typeof safe.company === "string" ? safe.company.trim() : "",
    experienceYears,
    expertiseAreas: normalizeStringList(safe.expertiseAreas, 15, 60),
    languages: normalizeStringList(safe.languages, 10, 40),
    bio: typeof safe.bio === "string" ? safe.bio.trim().slice(0, 1200) : "",
    avatarUrl:
      typeof safe.avatarUrl === "string" && safe.avatarUrl.trim()
        ? safe.avatarUrl.trim()
        : typeof safe.photoUrl === "string" && safe.photoUrl.trim()
        ? safe.photoUrl.trim()
        : null,
    linkedInUrl:
      typeof safe.linkedInUrl === "string" && safe.linkedInUrl.trim()
        ? safe.linkedInUrl.trim()
        : null,
    isAvailable: safe.isAvailable === true,
    isEligible: options?.isEligible ?? false,
    updatedAt: toIsoStringOrNull(safe.updatedAt ?? safe.createdAt),
  };
}

/**
 * Computes a privacy-preserving candidate display name. Never exposes email or phone number.
 */
export function buildSafeCandidateDisplayName(
  candidateData: Record<string, unknown> | undefined | null
): string {
  if (!candidateData) return "TalentBay Candidate";
  const first = typeof candidateData.firstName === "string" ? candidateData.firstName.trim() : "";
  const last = typeof candidateData.lastName === "string" ? candidateData.lastName.trim() : "";
  const full = [first, last].filter(Boolean).join(" ").trim();
  if (full) return full;

  const displayName = typeof candidateData.displayName === "string" ? candidateData.displayName.trim() : "";
  if (displayName && !displayName.includes("@")) return displayName;

  return "TalentBay Candidate";
}

function extractCandidateSkillNames(candidateData: Record<string, unknown> | undefined | null): string[] {
  if (!candidateData || !Array.isArray(candidateData.skills)) return [];
  const names: string[] = [];
  for (const item of candidateData.skills) {
    if (typeof item === "string" && item.trim()) {
      names.push(item.trim());
    } else if (item && typeof item === "object" && typeof (item as Record<string, unknown>).name === "string") {
      const n = String((item as Record<string, unknown>).name).trim();
      if (n) names.push(n);
    }
    if (names.length >= 15) break;
  }
  return normalizeStringList(names, 15, 50);
}

function buildSafeExperienceSummary(candidateData: Record<string, unknown> | undefined | null): string {
  if (!candidateData) return "";
  const parts: string[] = [];
  if (Array.isArray(candidateData.workExperience) && candidateData.workExperience.length > 0) {
    const count = candidateData.workExperience.length;
    parts.push(`${count} ${count === 1 ? "role" : "roles"}`);
  }
  const loc = candidateData.currentLocation as Record<string, unknown> | undefined;
  const city = loc && typeof loc.city === "string" ? loc.city.trim() : "";
  if (city) parts.push(city);
  return parts.join(" • ");
}

/**
 * Projects a candidate's public mentorship discovery document.
 * Strictly excludes email, phoneNumber, phoneDigits, resumeUrl, dob, latestGeneratedCv, and billing metadata.
 */
export function sanitizeCandidateMentorshipProfile(
  uid: string,
  candidateData: Record<string, unknown> | undefined | null,
  overrides?: {
    openToMentorship?: boolean;
    mentorshipGoals?: string;
    guidanceAreas?: string[];
  },
  now: Date = new Date()
): SafeCandidateMentorshipProfile {
  const safe = candidateData || {};
  const openToMentorship =
    overrides?.openToMentorship !== undefined
      ? Boolean(overrides.openToMentorship)
      : safe.openToMentorship === true;
  const rawGoals =
    overrides?.mentorshipGoals !== undefined ? overrides.mentorshipGoals : safe.mentorshipGoals;
  const mentorshipGoals =
    openToMentorship && typeof rawGoals === "string" ? rawGoals.trim().slice(0, 600) : "";
  const guidanceAreas = openToMentorship
    ? normalizeStringList(
        overrides?.guidanceAreas !== undefined ? overrides.guidanceAreas : safe.guidanceAreas,
        10,
        60
      )
    : [];

  return {
    uid,
    displayName: buildSafeCandidateDisplayName(safe),
    headline:
      typeof safe.designation === "string" && safe.designation.trim()
        ? safe.designation.trim().slice(0, 120)
        : "Job Seeker",
    skills: extractCandidateSkillNames(safe),
    experienceSummary: buildSafeExperienceSummary(safe),
    openToMentorship,
    mentorshipGoals,
    guidanceAreas,
    updatedAt: now.toISOString(),
  };
}

export function validateRequestInitiation(params: {
  actorUid: string;
  mentorId: string;
  candidateId: string;
  initiatorRole: MentorshipInitiator;
  existingRequest?: Record<string, unknown> | null;
}): void {
  const { actorUid, mentorId, candidateId, initiatorRole, existingRequest } = params;

  if (!mentorId.trim() || !candidateId.trim()) {
    throw new HttpsError("invalid-argument", "Both mentorId and candidateId are required.");
  }
  if (mentorId.trim() === candidateId.trim()) {
    throw new HttpsError("invalid-argument", "You cannot send a mentorship request to yourself.");
  }
  if (initiatorRole === "candidate" && actorUid !== candidateId) {
    throw new HttpsError("permission-denied", "Candidates can only send mentorship requests for themselves.");
  }
  if (initiatorRole === "mentor" && actorUid !== mentorId) {
    throw new HttpsError("permission-denied", "Mentors can only send mentorship requests for themselves.");
  }

  if (existingRequest) {
    const status = String(existingRequest.status || "").toLowerCase();
    if (status === "pending") {
      throw new HttpsError("already-exists", "A mentorship request is already pending for this mentor.");
    }
    if (status === "accepted") {
      throw new HttpsError("already-exists", "This mentorship request has already been accepted.");
    }
  }
}

export function validateRequestTransition(params: {
  actorUid: string;
  existingRequest: Record<string, unknown>;
  nextStatus: MentorshipRequestStatus;
}): void {
  const { actorUid, existingRequest, nextStatus } = params;
  const currentStatus = String(existingRequest.status || "").toLowerCase();
  const mentorId = String(existingRequest.mentorId || "");
  const candidateId = String(existingRequest.candidateId || "");
  const initiatedBy: MentorshipInitiator =
    existingRequest.initiatedBy === "candidate" ? "candidate" : "mentor";

  if (currentStatus !== "pending") {
    throw new HttpsError(
      "failed-precondition",
      `Cannot change mentorship request from '${currentStatus}' to '${nextStatus}'.`
    );
  }

  if (nextStatus === "accepted" || nextStatus === "declined") {
    const requiredResponder = initiatedBy === "candidate" ? mentorId : candidateId;
    if (actorUid !== requiredResponder) {
      throw new HttpsError(
        "permission-denied",
        "Only the recipient of the mentorship request can accept or decline it."
      );
    }
    return;
  }

  if (nextStatus === "cancelled") {
    const requiredInitiator = initiatedBy === "candidate" ? candidateId : mentorId;
    if (actorUid !== requiredInitiator) {
      throw new HttpsError(
        "permission-denied",
        "Only the sender of the mentorship request can cancel it."
      );
    }
    return;
  }

  throw new HttpsError("invalid-argument", "Invalid target request status.");
}

/**
 * getAvailableMentors (us-central1)
 * Authoritatively lists public mentors who are BOTH available (`isAvailable == true`)
 * AND hold an active paid mentor subscription in `/mentors/{uid}/private/account`.
 */
export const getAvailableMentors = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication required to discover mentors.");
  }

  const db = admin.firestore();
  const mentorsSnap = await db
    .collection(MENTORSHIP_COLLECTIONS.MENTORS)
    .where("isAvailable", "==", true)
    .limit(100)
    .get();

  if (mentorsSnap.empty) {
    return { mentors: [], total: 0 };
  }

  const now = new Date();
  const privateAccountRefs = mentorsSnap.docs.map((doc) =>
    doc.ref.collection("private").doc("account")
  );
  const privateSnapshots = await db.getAll(...privateAccountRefs);

  const eligibleMentors: PublicMentorProfile[] = [];
  mentorsSnap.docs.forEach((doc, idx) => {
    const privateData = privateSnapshots[idx]?.data();
    if (isMentorSubscriptionActive(privateData, now)) {
      eligibleMentors.push(
        sanitizePublicMentorProfile(doc.id, doc.data(), { isEligible: true })
      );
    }
  });

  eligibleMentors.sort((a, b) => a.fullName.localeCompare(b.fullName));

  return {
    mentors: eligibleMentors,
    total: eligibleMentors.length,
  };
});

/**
 * updateCandidateMentorshipProfile (us-central1)
 * Updates candidate's `openToMentorship`, `mentorshipGoals`, and `guidanceAreas`
 * and synchronizes safe public discovery projection `/candidate_mentorship_profiles/{uid}`.
 * Turning `openToMentorship` ON requires active paid Premium entitlement.
 */
export const updateCandidateMentorshipProfile = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }

  const uid = request.auth.uid;
  const openToMentorship = Boolean(request.data?.openToMentorship);
  const mentorshipGoals =
    typeof request.data?.mentorshipGoals === "string"
      ? request.data.mentorshipGoals.trim().slice(0, 600)
      : "";
  const guidanceAreas = normalizeStringList(request.data?.guidanceAreas, 10, 60);

  const db = admin.firestore();

  if (openToMentorship) {
    const entitlement = await verifyCandidateEntitlement(uid, db);
    if (!entitlement.hasAccess || entitlement.reason !== "valid_paid") {
      throw new HttpsError(
        "permission-denied",
        "An active Premium subscription is required to opt in to mentorship discovery."
      );
    }
  }

  const candidateRef = db.collection(MENTORSHIP_COLLECTIONS.CANDIDATES).doc(uid);
  const candidateSnap = await candidateRef.get();
  if (!candidateSnap.exists) {
    throw new HttpsError("not-found", "Candidate profile not found.");
  }

  const now = new Date();
  const safeProjection = sanitizeCandidateMentorshipProfile(
    uid,
    candidateSnap.data(),
    { openToMentorship, mentorshipGoals, guidanceAreas },
    now
  );

  const batch = db.batch();
  batch.set(
    candidateRef,
    {
      openToMentorship,
      mentorshipGoals,
      guidanceAreas,
      lastUpdated: now.toISOString(),
    },
    { merge: true }
  );

  const projectionRef = db
    .collection(MENTORSHIP_COLLECTIONS.CANDIDATE_MENTORSHIP_PROFILES)
    .doc(uid);
  batch.set(projectionRef, {
    ...safeProjection,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  await batch.commit();

  return {
    success: true,
    profile: safeProjection,
  };
});

/**
 * submitMentorshipRequest (us-central1)
 * Atomically validates eligibility, mentor availability/subscription, duplicate prevention,
 * and creates `/mentor_requests/req_m:{mentorId}:c:{candidateId}`.
 */
export const submitMentorshipRequest = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }

  const actorUid = request.auth.uid;
  const initiatedBy: MentorshipInitiator =
    request.data?.initiatedBy === "mentor" ? "mentor" : "candidate";
  const mentorId = String(
    initiatedBy === "mentor" ? request.data?.mentorId || actorUid : request.data?.mentorId || ""
  ).trim();
  const candidateId = String(
    initiatedBy === "candidate" ? request.data?.candidateId || actorUid : request.data?.candidateId || ""
  ).trim();
  const message =
    typeof request.data?.message === "string"
      ? request.data.message.trim().slice(0, 1000)
      : "";
  const requestedGoals =
    typeof request.data?.mentorshipGoals === "string"
      ? request.data.mentorshipGoals.trim().slice(0, 600)
      : "";
  const requestedGuidanceAreas = normalizeStringList(request.data?.guidanceAreas, 10, 60);

  const db = admin.firestore();

  if (initiatedBy === "candidate") {
    const entitlement = await verifyCandidateEntitlement(candidateId, db);
    if (!entitlement.hasAccess || entitlement.reason !== "valid_paid") {
      throw new HttpsError(
        "permission-denied",
        "Active Premium subscription required to send mentorship requests."
      );
    }
  }

  const requestId = buildMentorRequestId(mentorId, candidateId);
  const requestRef = db.collection(MENTORSHIP_COLLECTIONS.MENTOR_REQUESTS).doc(requestId);
  const chatRef = db
    .collection(MENTORSHIP_COLLECTIONS.MENTOR_CHATS)
    .doc(buildMentorChatId(requestId));
  const mentorRef = db.collection(MENTORSHIP_COLLECTIONS.MENTORS).doc(mentorId);
  const mentorPrivateRef = mentorRef.collection("private").doc("account");
  const candidateRef = db.collection(MENTORSHIP_COLLECTIONS.CANDIDATES).doc(candidateId);

  await db.runTransaction(async (tx) => {
    const [existingReqSnap, existingChatSnap, mentorSnap, mentorPrivateSnap, candidateSnap] = await Promise.all([
      tx.get(requestRef),
      tx.get(chatRef),
      tx.get(mentorRef),
      tx.get(mentorPrivateRef),
      tx.get(candidateRef),
    ]);

    if (isMentorPairBlocked(existingChatSnap.exists ? existingChatSnap.data() : null)) {
      throw new HttpsError(
        "permission-denied",
        "Mentorship requests are unavailable because this conversation is blocked."
      );
    }

    validateRequestInitiation({
      actorUid,
      mentorId,
      candidateId,
      initiatorRole: initiatedBy,
      existingRequest: existingReqSnap.exists ? existingReqSnap.data() : null,
    });

    if (!mentorSnap.exists) {
      throw new HttpsError("not-found", "Selected mentor does not exist.");
    }
    const mentorData = mentorSnap.data() || {};
    if (initiatedBy === "candidate" && mentorData.isAvailable !== true) {
      throw new HttpsError(
        "failed-precondition",
        "This mentor is currently unavailable for new requests."
      );
    }
    if (!isMentorSubscriptionActive(mentorPrivateSnap.data())) {
      throw new HttpsError(
        "failed-precondition",
        "This mentor does not have an active mentorship subscription."
      );
    }
    if (!candidateSnap.exists) {
      throw new HttpsError("not-found", "Candidate profile not found.");
    }

    const candidateData = candidateSnap.data() || {};
    const safeCandidate = sanitizeCandidateMentorshipProfile(candidateId, candidateData);
    const safeMentor = sanitizePublicMentorProfile(mentorId, mentorData, { isEligible: true });

    tx.set(requestRef, {
      requestId,
      mentorId,
      candidateId,
      initiatedBy,
      status: "pending",
      message,
      mentorshipGoals: requestedGoals || safeCandidate.mentorshipGoals,
      guidanceAreas:
        requestedGuidanceAreas.length > 0 ? requestedGuidanceAreas : safeCandidate.guidanceAreas,
      candidateName: safeCandidate.displayName,
      candidateHeadline: safeCandidate.headline,
      candidateSkills: safeCandidate.skills.slice(0, 8),
      mentorName: safeMentor.fullName,
      mentorHeadline: [safeMentor.jobTitle, safeMentor.company].filter(Boolean).join(" • "),
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      respondedAt: null,
    });
  });

  return {
    success: true,
    requestId,
    status: "pending",
  };
});

/**
 * respondMentorshipRequest (us-central1)
 * Atomically enforces recipient/initiator permissions for accepting, declining, or cancelling
 * a mentorship request. On accept, provisions /mentor_chats/mchat_{requestId} and updates approvedMentors.
 */
export const respondMentorshipRequest = onCall({ region: "us-central1" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication required.");
  }

  const actorUid = request.auth.uid;
  const requestId = String(request.data?.requestId || "").trim();
  const rawStatus = String(request.data?.status || "").trim().toLowerCase();
  const nextStatus = (rawStatus === "rejected" ? "declined" : rawStatus) as MentorshipRequestStatus;

  if (!requestId || !["accepted", "declined", "cancelled"].includes(nextStatus)) {
    throw new HttpsError("invalid-argument", "Valid requestId and status are required.");
  }

  const db = admin.firestore();
  const requestRef = db.collection(MENTORSHIP_COLLECTIONS.MENTOR_REQUESTS).doc(requestId);
  const chatId = buildMentorChatId(requestId);
  const chatRef = db.collection(MENTORSHIP_COLLECTIONS.MENTOR_CHATS).doc(chatId);

  let resolvedMentorId = "";
  let resolvedCandidateId = "";

  await db.runTransaction(async (tx) => {
    const reqSnap = await tx.get(requestRef);
    if (!reqSnap.exists) {
      throw new HttpsError("not-found", "Mentorship request not found.");
    }
    const existing = reqSnap.data()!;
    validateRequestTransition({ actorUid, existingRequest: existing, nextStatus });

    resolvedMentorId = String(existing.mentorId || "");
    resolvedCandidateId = String(existing.candidateId || "");

    const mentorRef = db.collection(MENTORSHIP_COLLECTIONS.MENTORS).doc(resolvedMentorId);
    const mentorPrivateRef = mentorRef.collection("private").doc("account");
    const candidateRef = db.collection(MENTORSHIP_COLLECTIONS.CANDIDATES).doc(resolvedCandidateId);

    if (nextStatus === "accepted") {
      const [mentorPrivateSnap, existingChatSnap, mentorSnap, candidateSnap] = await Promise.all([
        tx.get(mentorPrivateRef),
        tx.get(chatRef),
        tx.get(mentorRef),
        tx.get(candidateRef),
      ]);

      if (isMentorPairBlocked(existingChatSnap.exists ? existingChatSnap.data() : null)) {
        throw new HttpsError(
          "permission-denied",
          "Cannot accept mentorship request while this conversation is blocked."
        );
      }

      if (!isMentorSubscriptionActive(mentorPrivateSnap.data())) {
        throw new HttpsError(
          "failed-precondition",
          "Mentor subscription must be active to accept mentorship requests."
        );
      }

      const mentorData = mentorSnap.data() || {};
      const candidateData = candidateSnap.data() || {};
      const mentorName =
        String(existing.mentorName || mentorData.fullName || "TalentBay Mentor").trim();
      const mentorHeadline = String(
        existing.mentorHeadline ||
          [mentorData.jobTitle, mentorData.company].filter(Boolean).join(" • ")
      ).trim();
      const candidateName = String(
        existing.candidateName || buildSafeCandidateDisplayName(candidateData)
      ).trim();
      const candidateHeadline = String(
        existing.candidateHeadline || candidateData.designation || "Job Seeker"
      ).trim();

      if (!existingChatSnap.exists) {
        tx.set(chatRef, {
          chatId,
          requestId,
          mentorId: resolvedMentorId,
          candidateId: resolvedCandidateId,
          participantIds: [resolvedMentorId, resolvedCandidateId],
          mentorName,
          mentorHeadline,
          candidateName,
          candidateHeadline,
          lastMessage: "",
          lastMessageTime: admin.firestore.FieldValue.serverTimestamp(),
          lastMessageSenderId: "",
          unreadCountMentor: 0,
          unreadCountCandidate: 0,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }

      if (candidateSnap.exists) {
        tx.set(
          candidateRef,
          {
            approvedMentors: admin.firestore.FieldValue.arrayUnion(resolvedMentorId),
          },
          { merge: true }
        );
      }
    }

    tx.update(requestRef, {
      status: nextStatus,
      respondedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  });

  return {
    success: true,
    requestId,
    status: nextStatus,
    chatId: nextStatus === "accepted" ? chatId : null,
  };
});

/**
 * Pure notification descriptor builder used by `onMentorRequestWritten` and unit tests.
 */
export function buildMentorRequestNotificationPayload(params: {
  requestId: string;
  beforeStatus: string | null;
  afterData: Record<string, unknown>;
}): {
  recipientRole: "mentor" | "candidate";
  recipientId: string;
  type: "mentorship_request" | "mentorship_accepted" | "mentorship_declined";
  title: string;
  body: string;
  chatId: string;
} | null {
  const { requestId, beforeStatus, afterData } = params;
  const status = String(afterData.status || "").toLowerCase();
  const mentorId = String(afterData.mentorId || "").trim();
  const candidateId = String(afterData.candidateId || "").trim();
  const initiatedBy: MentorshipInitiator =
    afterData.initiatedBy === "candidate" ? "candidate" : "mentor";
  const mentorName = String(afterData.mentorName || "A mentor").trim();
  const candidateName = String(afterData.candidateName || "A candidate").trim();
  const chatId = buildMentorChatId(requestId);

  if (!mentorId || !candidateId) return null;

  // Avoid duplicate notification on idempotent metadata edits when status didn't change
  if (beforeStatus === status) return null;

  if (status === "pending") {
    if (initiatedBy === "candidate") {
      return {
        recipientRole: "mentor",
        recipientId: mentorId,
        type: "mentorship_request",
        title: "New Mentorship Request",
        body: `${candidateName} sent you a mentorship request.`,
        chatId,
      };
    }
    return {
      recipientRole: "candidate",
      recipientId: candidateId,
      type: "mentorship_request",
      title: "New Mentorship Invitation",
      body: `${mentorName} invited you to connect for mentorship.`,
      chatId,
    };
  }

  if (status === "accepted" && beforeStatus === "pending") {
    if (initiatedBy === "candidate") {
      return {
        recipientRole: "candidate",
        recipientId: candidateId,
        type: "mentorship_accepted",
        title: "Mentorship Request Accepted",
        body: `${mentorName} accepted your mentorship request. You can start chatting now.`,
        chatId,
      };
    }
    return {
      recipientRole: "mentor",
      recipientId: mentorId,
      type: "mentorship_accepted",
      title: "Mentorship Invitation Accepted",
      body: `${candidateName} accepted your mentorship request.`,
      chatId,
    };
  }

  if (status === "declined" && beforeStatus === "pending") {
    if (initiatedBy === "candidate") {
      return {
        recipientRole: "candidate",
        recipientId: candidateId,
        type: "mentorship_declined",
        title: "Mentorship Request Update",
        body: `${mentorName} is unable to take on this mentorship request right now.`,
        chatId,
      };
    }
    return {
      recipientRole: "mentor",
      recipientId: mentorId,
      type: "mentorship_declined",
      title: "Mentorship Invitation Declined",
      body: `${candidateName} declined your mentorship request.`,
      chatId,
    };
  }

  return null;
}

/**
 * onMentorRequestWritten (us-central1)
 * Synchronizes accepted /mentor_chats/{chatId} + approvedMentors and emits notifications
 * for both direct Firestore writes (Recruiter Web) and callable writes.
 */
export const onMentorRequestWritten = onDocumentWritten(
  { document: "mentor_requests/{requestId}", region: "us-central1" },
  async (event) => {
    const afterSnap = event.data?.after;
    if (!afterSnap || !afterSnap.exists) return;

    const beforeData = event.data?.before?.exists ? event.data.before.data() : null;
    const beforeStatus = beforeData ? String(beforeData.status || "").toLowerCase() : null;
    const afterData = afterSnap.data() || {};
    const requestId = event.params.requestId;
    const afterStatus = String(afterData.status || "").toLowerCase();
    const mentorId = String(afterData.mentorId || "").trim();
    const candidateId = String(afterData.candidateId || "").trim();

    if (!mentorId || !candidateId) return;

    const db = admin.firestore();

    // Ensure chat thread & approvedMentors exist whenever request becomes accepted
    if (afterStatus === "accepted" && beforeStatus !== "accepted") {
      const chatId = buildMentorChatId(requestId);
      const chatRef = db.collection(MENTORSHIP_COLLECTIONS.MENTOR_CHATS).doc(chatId);
      const chatSnap = await chatRef.get();
      if (!chatSnap.exists) {
        const [mentorSnap, candidateSnap] = await Promise.all([
          db.collection(MENTORSHIP_COLLECTIONS.MENTORS).doc(mentorId).get(),
          db.collection(MENTORSHIP_COLLECTIONS.CANDIDATES).doc(candidateId).get(),
        ]);
        const mentorData = mentorSnap.data() || {};
        const candidateData = candidateSnap.data() || {};
        await chatRef.set(
          {
            chatId,
            requestId,
            mentorId,
            candidateId,
            participantIds: [mentorId, candidateId],
            mentorName: String(afterData.mentorName || mentorData.fullName || "TalentBay Mentor"),
            mentorHeadline: String(
              afterData.mentorHeadline ||
                [mentorData.jobTitle, mentorData.company].filter(Boolean).join(" • ")
            ),
            candidateName: String(
              afterData.candidateName || buildSafeCandidateDisplayName(candidateData)
            ),
            candidateHeadline: String(
              afterData.candidateHeadline || candidateData.designation || "Job Seeker"
            ),
            lastMessage: "",
            lastMessageTime: admin.firestore.FieldValue.serverTimestamp(),
            lastMessageSenderId: "",
            unreadCountMentor: 0,
            unreadCountCandidate: 0,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      }

      await db
        .collection(MENTORSHIP_COLLECTIONS.CANDIDATES)
        .doc(candidateId)
        .set(
          { approvedMentors: admin.firestore.FieldValue.arrayUnion(mentorId) },
          { merge: true }
        )
        .catch((err) => {
          console.warn(`[onMentorRequestWritten] Could not sync approvedMentors:`, err);
        });
    }

    const notification = buildMentorRequestNotificationPayload({
      requestId,
      beforeStatus,
      afterData,
    });
    if (!notification) return;

    try {
      if (notification.recipientRole === "candidate") {
        await db.collection(MENTORSHIP_COLLECTIONS.NOTIFICATIONS).add({
          userId: notification.recipientId,
          recipientRole: "candidate",
          type: notification.type,
          title: notification.title,
          message: notification.body,
          body: notification.body,
          payloadId: requestId,
          requestId,
          mentorId,
          chatId: notification.chatId,
          isRead: false,
          read: false,
          timestamp: admin.firestore.FieldValue.serverTimestamp(),
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });

        await db.collection(MENTORSHIP_COLLECTIONS.NOTIFICATION_CANDIDATE).add({
          candidateId: notification.recipientId,
          type: notification.type,
          title: notification.title,
          content: notification.body,
          timestamp: admin.firestore.FieldValue.serverTimestamp(),
          isRead: false,
          payloadId: requestId,
          requestId,
          mentorId,
          chatId: notification.chatId,
        });

        const candSnap = await db
          .collection(MENTORSHIP_COLLECTIONS.CANDIDATES)
          .doc(notification.recipientId)
          .get();
        const tokens = Array.isArray(candSnap.data()?.fcmTokens)
          ? (candSnap.data()?.fcmTokens as unknown[])
              .filter((t): t is string => typeof t === "string" && t.trim().length > 0)
          : [];
        if (tokens.length > 0) {
          await admin.messaging().sendEachForMulticast({
            tokens: tokens.slice(0, 10),
            notification: {
              title: notification.title,
              body: notification.body,
            },
            data: {
              click_action: "FLUTTER_NOTIFICATION_CLICK",
              type: notification.type,
              requestId,
              mentorId,
              chatId: notification.chatId,
            },
          });
        }
      } else {
        await db.collection(MENTORSHIP_COLLECTIONS.NOTIFICATION_RECRUTER).add({
          recruiterId: notification.recipientId,
          recipientRole: "mentor",
          type: notification.type,
          title: notification.title,
          content: notification.body,
          timestamp: admin.firestore.FieldValue.serverTimestamp(),
          isRead: false,
          payloadId: requestId,
          requestId,
          candidateId,
          candidateName: String(afterData.candidateName || "TalentBay Candidate"),
          chatId: notification.chatId,
        });

        await db.collection(MENTORSHIP_COLLECTIONS.NOTIFICATIONS).add({
          userId: notification.recipientId,
          recipientRole: "mentor",
          type: notification.type,
          title: notification.title,
          message: notification.body,
          body: notification.body,
          payloadId: requestId,
          requestId,
          candidateId,
          chatId: notification.chatId,
          isRead: false,
          read: false,
          timestamp: admin.firestore.FieldValue.serverTimestamp(),
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
    } catch (err) {
      console.error(`[onMentorRequestWritten] Notification dispatch warning:`, err);
    }
  }
);
