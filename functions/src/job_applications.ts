import * as admin from "firebase-admin";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { toMillis } from "./entitlement";

export const MAX_WEEKLY_JOB_APPLICATIONS = 10;
export const ONE_WEEK_MS = 7 * 24 * 60 * 60 * 1000; // 7 days in milliseconds

export interface ApplyJobRequestData {
  jobId: string;
  candidateName?: string;
  jobTitle?: string;
  companyId?: string;
  recruiterId?: string;
  resumeUrl?: string;
  coverLetter?: string;
  candidateEmail?: string;
  candidatePhone?: string;
  candidateAvatarUrl?: string;
  matchScore?: number;
  source?: string;
}

export interface ApplyJobResponse {
  success: boolean;
  applicationId: string;
  weeklyApplicationsCount: number;
  remainingWeeklyApplications: number;
  weeklyApplicationsResetAt: string;
}

/**
 * Pure helper function to compute the candidate's effective weekly application quota
 * and determine whether an automatic weekly reset has occurred.
 * Does not perform I/O, purely deterministic and concurrency-safe.
 */
export function calculateWeeklyApplicationQuota(
  candidateData: FirebaseFirestore.DocumentData | undefined | null,
  nowTimestamp: admin.firestore.Timestamp
): {
  currentCount: number;
  windowStart: admin.firestore.Timestamp;
  resetAt: admin.firestore.Timestamp;
  isNewWindow: boolean;
  remaining: number;
  canApply: boolean;
} {
  const nowMillis = nowTimestamp.toMillis();
  const rawResetAt = candidateData?.weeklyApplicationsResetAt;
  const resetAtMillis = toMillis(rawResetAt);

  // If candidate has an active weekly window that has NOT yet expired:
  if (resetAtMillis > 0 && nowMillis < resetAtMillis) {
    const rawCount = typeof candidateData?.weeklyApplicationsCount === "number"
      ? candidateData.weeklyApplicationsCount
      : 0;
    const currentCount = Math.max(0, rawCount);

    let windowStart = candidateData?.weeklyApplicationsWindowStart instanceof admin.firestore.Timestamp
      ? candidateData.weeklyApplicationsWindowStart
      : null;

    if (!windowStart) {
      const windowStartMillis = toMillis(candidateData?.weeklyApplicationsWindowStart);
      windowStart = windowStartMillis > 0
        ? admin.firestore.Timestamp.fromMillis(windowStartMillis)
        : admin.firestore.Timestamp.fromMillis(Math.max(0, resetAtMillis - ONE_WEEK_MS));
    }

    const resetAt = rawResetAt instanceof admin.firestore.Timestamp
      ? rawResetAt
      : admin.firestore.Timestamp.fromMillis(resetAtMillis);

    const remaining = Math.max(0, MAX_WEEKLY_JOB_APPLICATIONS - currentCount);

    return {
      currentCount,
      windowStart,
      resetAt,
      isNewWindow: false,
      remaining,
      canApply: currentCount < MAX_WEEKLY_JOB_APPLICATIONS,
    };
  }

  // Otherwise: window has expired or has never been initialized.
  // Automatically reset counter to 0 and establish a fresh 7-day rolling window.
  const windowStart = nowTimestamp;
  const resetAt = admin.firestore.Timestamp.fromMillis(nowMillis + ONE_WEEK_MS);

  return {
    currentCount: 0,
    windowStart,
    resetAt,
    isNewWindow: true,
    remaining: MAX_WEEKLY_JOB_APPLICATIONS,
    canApply: true,
  };
}

/**
 * Executes the atomic transaction to submit a job application.
 * Extracted as a pure testable function receiving a Firestore instance.
 */
export async function executeApplyJobTransaction(
  db: FirebaseFirestore.Firestore,
  uid: string,
  params: ApplyJobRequestData
): Promise<ApplyJobResponse> {
  const jobId = (params.jobId || "").toString().trim();
  if (!jobId) {
    throw new HttpsError("invalid-argument", "Job ID is required.");
  }

  return await db.runTransaction(async (transaction) => {
    const candidateRef = db.collection("candidates").doc(uid);
    const candidateSnap = await transaction.get(candidateRef);
    if (!candidateSnap.exists) {
      throw new HttpsError("not-found", "Candidate profile not found.");
    }
    const candidateData = candidateSnap.data() || {};

    const applicationId = `${jobId}_${uid}`;
    const appRef = db.collection("job_applications").doc(applicationId);
    const appSnap = await transaction.get(appRef);

    // 1. Strict Duplicate Check
    // Failed and duplicate applications MUST NOT consume the candidate's weekly limit!
    if (appSnap.exists) {
      const existingStatus = (appSnap.data()?.applicationStatus || "").toString().toLowerCase();
      // If the candidate was invited by a recruiter, allowing them to accept and apply
      if (existingStatus !== "invited") {
        throw new HttpsError("already-exists", "You have already applied to this job.");
      }
    }

    // 2. Fetch authoritative job details
    const jobRef = db.collection("jobs").doc(jobId);
    const jobSnap = await transaction.get(jobRef);
    if (!jobSnap.exists) {
      throw new HttpsError("not-found", "The specified job does not exist.");
    }
    const jobData = jobSnap.data() || {};
    const authoritativeCompanyId = (jobData.companyId || params.companyId || "").toString().trim();
    const authoritativeRecruiterId = (jobData.recruiterId || params.recruiterId || "").toString().trim();

    // 3. Evaluate weekly application window and limit
    const now = admin.firestore.Timestamp.now();
    const quota = calculateWeeklyApplicationQuota(candidateData, now);

    if (!quota.canApply) {
      const resetDate = quota.resetAt.toDate();
      const formattedDate = resetDate.toLocaleDateString(undefined, {
        weekday: "short",
        month: "short",
        day: "numeric",
        hour: "2-digit",
        minute: "2-digit",
      });
      throw new HttpsError(
        "resource-exhausted",
        `Weekly application limit reached (${MAX_WEEKLY_JOB_APPLICATIONS}/${MAX_WEEKLY_JOB_APPLICATIONS}). Resets on ${formattedDate}.`
      );
    }

    // 4. Prepare application document
    const isInvitedConversion = appSnap.exists && (appSnap.data()?.applicationStatus || "").toString().toLowerCase() === "invited";
    const candidateFullName = (
      candidateData.firstName
        ? `${candidateData.firstName} ${candidateData.lastName || ""}`.trim()
        : (params.candidateName || "Applicant")
    );

    const applicationPayload: Record<string, any> = {
      applicationId,
      jobId,
      candidateId: uid,
      companyId: authoritativeCompanyId,
      recruiterId: authoritativeRecruiterId,
      candidateName: candidateFullName,
      jobTitle: jobData.roleName || jobData.title || params.jobTitle || "Job Role",
      resumeUrl: params.resumeUrl || candidateData.resumeUrl || "",
      coverLetter: params.coverLetter || "",
      applicationStatus: "applied",
      appliedAt: now,
      source: params.source || "portal",
      candidateEmail: candidateData.email || params.candidateEmail || "",
      candidatePhone: candidateData.phoneNumber || params.candidatePhone || "",
      candidateAvatarUrl: candidateData.photoUrl || params.candidateAvatarUrl || "",
      aiMatchScore: params.matchScore || 0,
      matchScore: params.matchScore || 0,
    };

    if (isInvitedConversion) {
      transaction.set(appRef, applicationPayload, { merge: true });
    } else {
      transaction.set(appRef, applicationPayload);
    }

    // 5. Atomically increment candidate weekly counter and update window timestamps
    const nextCount = quota.currentCount + 1;
    transaction.update(candidateRef, {
      weeklyApplicationsCount: nextCount,
      weeklyApplicationsWindowStart: quota.windowStart,
      weeklyApplicationsResetAt: quota.resetAt,
      lastApplicationAt: now,
      lastUpdated: now.toDate().toISOString(),
    });

    return {
      success: true,
      applicationId,
      weeklyApplicationsCount: nextCount,
      remainingWeeklyApplications: MAX_WEEKLY_JOB_APPLICATIONS - nextCount,
      weeklyApplicationsResetAt: quota.resetAt.toDate().toISOString(),
    };
  });
}

/**
 * Cloud Function Callable: applyForJob (us-central1)
 * Enforces strict 10 applications per week limit per candidate, concurrency-safe atomic transactions,
 * automatic 7-day rolling window resets, and duplicate prevention.
 */
export const applyForJob = onCall(
  { region: "us-central1" },
  async (request) => {
    if (!request.auth || !request.auth.uid) {
      throw new HttpsError("unauthenticated", "You must be signed in to apply for a job.");
    }

    const db = admin.firestore();
    return await executeApplyJobTransaction(db, request.auth.uid, request.data || {});
  }
);

/**
 * Cloud Function Callable: acceptJobInvitation (us-central1)
 * Allows candidates to accept recruiter invitations without subscription or 7-day trial restrictions.
 */
export const acceptJobInvitation = onCall(
  { region: "us-central1" },
  async (request) => {
    if (!request.auth || !request.auth.uid) {
      throw new HttpsError("unauthenticated", "You must be signed in to accept an invitation.");
    }

    const uid = request.auth.uid;
    const applicationId = (request.data?.applicationId || "").toString().trim();
    if (!applicationId) {
      throw new HttpsError("invalid-argument", "Application ID is required.");
    }

    const db = admin.firestore();
    return await db.runTransaction(async (transaction) => {
      const appRef = db.collection("job_applications").doc(applicationId);
      const appSnap = await transaction.get(appRef);
      if (!appSnap.exists) {
        throw new HttpsError("not-found", "Invitation document not found.");
      }
      const data = appSnap.data() || {};
      if (data.candidateId !== uid) {
        throw new HttpsError("permission-denied", "Unauthorized invitation acceptance.");
      }

      const now = admin.firestore.Timestamp.now();
      transaction.update(appRef, {
        applicationStatus: "applied",
        appliedAt: now,
      });

      return {
        success: true,
        applicationId,
      };
    });
  }
);
