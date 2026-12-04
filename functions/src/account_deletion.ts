import { HttpsError } from "firebase-functions/v2/https";

const BATCH_LIMIT = 400;

export interface CandidateDeletionSummary {
  success: boolean;
  role: "candidate";
  message: string;
  deletedCounts: {
    generatedCvs: number;
    aiRequests: number;
    aiRequestPayloads: number;
    guidanceCache: number;
    candidatePayments: number;
    applications: number;
    assessments: number;
    chats: number;
    messages: number;
    notifications: number;
    storageFiles: number;
  };
}

/**
 * Resolves whether `deleteUserAccount` should execute candidate or recruiter
 * deletion. Candidate retries after partial doc deletion must NEVER fall
 * through into recruiter/company cleanup when no recruiter profile exists.
 */
export function resolveAccountDeletionRole(params: {
  userRole?: unknown;
  hasRecruiterDoc: boolean;
  hasCandidateDoc: boolean;
}): "candidate" | "recruiter" {
  const normalizedRole = (params.userRole || "").toString().trim().toLowerCase();
  if (normalizedRole === "candidate" || (params.hasCandidateDoc && !params.hasRecruiterDoc)) {
    return "candidate";
  }
  if (normalizedRole === "recruiter" || params.hasRecruiterDoc) {
    return "recruiter";
  }
  return "candidate";
}

/**
 * Returns true strictly for confirmed "object/path not found" Storage errors.
 * Permission, network, timeout, and service errors return false so deletion aborts
 * instead of silently leaving Storage files behind.
 */
export function isStorageNotFoundError(err: any): boolean {
  if (!err) {
    return false;
  }
  const code = err.code;
  const status = err.status;
  if (
    code === 404 ||
    code === "404" ||
    code === "storage/object-not-found" ||
    code === "ENOENT" ||
    status === 404
  ) {
    return true;
  }
  const msg = typeof err.message === "string" ? err.message : "";
  return /no such object|not found/i.test(msg);
}

/**
 * Extracts a Firebase Storage object path from a download URL or gs:// path
 * ONLY if it strictly belongs to `candidates/{userId}/`.
 */
export function extractOwnedStoragePath(
  fileUrl: unknown,
  userId: string
): string | null {
  if (typeof fileUrl !== "string" || !fileUrl.trim() || !userId.trim()) {
    return null;
  }

  const trimmed = fileUrl.trim();
  const requiredPrefix = `candidates/${userId}/`;

  if (trimmed.startsWith(requiredPrefix)) {
    return trimmed;
  }

  const objectMatch = trimmed.match(/\/o\/([^?]+)/);
  if (objectMatch && objectMatch[1]) {
    try {
      const decoded = decodeURIComponent(objectMatch[1]);
      if (decoded.startsWith(requiredPrefix)) {
        return decoded;
      }
    } catch {
      return null;
    }
  }

  return null;
}

/**
 * Executes complete, idempotent server-side deletion of a candidate account
 * and all candidate-owned Firestore collections, subcollections, Storage files,
 * and Firebase Auth user record.
 *
 * Statutory billing records in `payment_transactions` and shared employer data
 * (`jobs`, `companies`, `recruiters`) are preserved.
 */
export async function executeCandidateAccountDeletion(params: {
  db: any;
  bucket: any;
  auth: any;
  userId: string;
  userEmail?: string;
}): Promise<CandidateDeletionSummary> {
  const { db, bucket, auth, userId, userEmail } = params;
  if (!userId || !userId.trim()) {
    throw new HttpsError("invalid-argument", "User ID is required for account deletion.");
  }

  const candidateRef = db.collection("candidates").doc(userId);
  const userRef = db.collection("users").doc(userId);
  const [candidateSnap, userSnap] = await Promise.all([
    candidateRef.get(),
    userRef.get(),
  ]);

  const candidateData = candidateSnap.exists ? candidateSnap.data() || {} : {};
  const userData = userSnap.exists ? userSnap.data() || {} : {};

  // 1. Delete candidate-owned files in Firebase Storage under candidates/{userId}/
  // Any non-404 Storage error must abort before Firestore or Firebase Auth deletion.
  let deletedStorageCount = 0;
  const deletedPaths = new Set<string>();
  const prefix = `candidates/${userId}/`;

  if (bucket) {
    if (typeof bucket.getFiles === "function") {
      let files: any[] = [];
      try {
        [files] = await bucket.getFiles({ prefix });
      } catch (listErr: any) {
        if (!isStorageNotFoundError(listErr)) {
          console.error(
            `[deleteCandidateAccount] Failed to list Storage files (${prefix}):`,
            listErr
          );
          throw new HttpsError(
            "internal",
            "Failed to delete candidate storage files. Please try again."
          );
        }
      }

      for (const file of files || []) {
        try {
          await file.delete();
          if (file.name) {
            deletedPaths.add(file.name);
          }
          deletedStorageCount++;
        } catch (fileErr: any) {
          if (!isStorageNotFoundError(fileErr)) {
            console.error(
              `[deleteCandidateAccount] Storage file delete failed (${file?.name}):`,
              fileErr
            );
            throw new HttpsError(
              "internal",
              "Failed to delete candidate storage files. Please try again."
            );
          }
        }
      }
    } else if (typeof bucket.deleteFiles === "function") {
      try {
        await bucket.deleteFiles({ prefix, force: true });
      } catch (prefixErr: any) {
        if (!isStorageNotFoundError(prefixErr)) {
          console.error(
            `[deleteCandidateAccount] Storage prefix cleanup failed (${prefix}):`,
            prefixErr
          );
          throw new HttpsError(
            "internal",
            "Failed to delete candidate storage files. Please try again."
          );
        }
      }
    }

    // Fallback: remove explicit owned URLs if not already removed by prefix listing
    const explicitUrls = [candidateData.resumeUrl, candidateData.photoUrl, userData.photoURL];
    for (const rawUrl of explicitUrls) {
      const ownedPath = extractOwnedStoragePath(rawUrl, userId);
      if (ownedPath && !deletedPaths.has(ownedPath) && typeof bucket.file === "function") {
        try {
          await bucket.file(ownedPath).delete();
          deletedPaths.add(ownedPath);
          deletedStorageCount++;
        } catch (explicitErr: any) {
          if (!isStorageNotFoundError(explicitErr)) {
            console.error(
              `[deleteCandidateAccount] Explicit storage delete failed (${ownedPath}):`,
              explicitErr
            );
            throw new HttpsError(
              "internal",
              "Failed to delete candidate storage files. Please try again."
            );
          }
        }
      }
    }
  }

  // Chunked batch helper to stay safely under Firestore's 500-op batch limit
  let batch = db.batch();
  let opCount = 0;

  const queueDelete = async (docRef: any) => {
    batch.delete(docRef);
    opCount++;
    if (opCount >= BATCH_LIMIT) {
      await batch.commit();
      batch = db.batch();
      opCount = 0;
    }
  };

  // 2. Delete candidate-owned subcollections under candidates/{userId}/
  // (`generated_cvs`, `ai_requests` + nested `payload`, `guidance_cache`, `payments`)
  // Note: root `payment_transactions` is intentionally preserved as statutory billing archive.
  const [generatedCvsSnap, aiRequestsSnap, guidanceCacheSnap, candidatePaymentsSnap] =
    await Promise.all([
      candidateRef.collection("generated_cvs").get(),
      candidateRef.collection("ai_requests").get(),
      candidateRef.collection("guidance_cache").get(),
      candidateRef.collection("payments").get(),
    ]);

  for (const cvDoc of generatedCvsSnap.docs || []) {
    await queueDelete(cvDoc.ref);
  }

  let deletedAiRequestPayloads = 0;
  for (const reqDoc of aiRequestsSnap.docs || []) {
    const payloadSnap = await reqDoc.ref.collection("payload").get();
    for (const payloadDoc of payloadSnap.docs || []) {
      await queueDelete(payloadDoc.ref);
      deletedAiRequestPayloads++;
    }
    await queueDelete(reqDoc.ref);
  }

  for (const cacheDoc of guidanceCacheSnap.docs || []) {
    await queueDelete(cacheDoc.ref);
  }

  for (const paymentDoc of candidatePaymentsSnap.docs || []) {
    await queueDelete(paymentDoc.ref);
  }

  // 3. Delete candidate job applications (triggers onJobApplicationWritten for company stats)
  const applicationsSnap = await db
    .collection("job_applications")
    .where("candidateId", "==", userId)
    .get();
  for (const appDoc of applicationsSnap.docs || []) {
    await queueDelete(appDoc.ref);
  }

  // 4. Delete candidate skill assessment results
  const assessmentsSnap = await db
    .collection("assessmentResults")
    .where("candidateId", "==", userId)
    .get();
  for (const resDoc of assessmentsSnap.docs || []) {
    await queueDelete(resDoc.ref);
  }

  // 5. Delete candidate chats & nested messages subcollections
  const [chatsByCandidateSnap, chatsByParticipantSnap] = await Promise.all([
    db.collection("chats").where("candidateId", "==", userId).get(),
    db.collection("chats").where("participantIds", "array-contains", userId).get(),
  ]);

  const uniqueChats = new Map<string, any>();
  for (const chatDoc of chatsByCandidateSnap.docs || []) {
    uniqueChats.set(chatDoc.ref?.path || chatDoc.id, chatDoc);
  }
  for (const chatDoc of chatsByParticipantSnap.docs || []) {
    const cData = typeof chatDoc.data === "function" ? chatDoc.data() || {} : {};
    if (cData.candidateId === userId) {
      uniqueChats.set(chatDoc.ref?.path || chatDoc.id, chatDoc);
    }
  }

  let deletedMessagesCount = 0;
  for (const chatDoc of uniqueChats.values()) {
    const messagesSnap = await chatDoc.ref.collection("messages").get();
    for (const msgDoc of messagesSnap.docs || []) {
      await queueDelete(msgDoc.ref);
      deletedMessagesCount++;
    }
    await queueDelete(chatDoc.ref);
  }

  // 6. Delete candidate notifications across both notification collections
  const [candNotifSnap, userNotifSnap] = await Promise.all([
    db.collection("notification_candidate").where("candidateId", "==", userId).get(),
    db.collection("notifications").where("userId", "==", userId).get(),
  ]);

  const seenNotifPaths = new Set<string>();
  for (const notifDoc of [...(candNotifSnap.docs || []), ...(userNotifSnap.docs || [])]) {
    const path = notifDoc.ref?.path || notifDoc.id;
    if (!seenNotifPaths.has(path)) {
      seenNotifPaths.add(path);
      await queueDelete(notifDoc.ref);
    }
  }

  // 7. Delete transient OTP verification document if present for candidate's email
  const rawEmail = (candidateData.email || userData.email || userEmail || "")
    .toString()
    .trim()
    .toLowerCase();
  if (rawEmail) {
    const otpRef = db.collection("email_otps").doc(rawEmail);
    const otpSnap = await otpRef.get();
    if (otpSnap.exists) {
      await queueDelete(otpRef);
    }
  }

  // 8. Delete core candidate & user metadata docs
  if (candidateSnap.exists) {
    await queueDelete(candidateRef);
  }
  if (userSnap.exists) {
    await queueDelete(userRef);
  }

  if (opCount > 0) {
    await batch.commit();
  }

  // 9. Finally delete Firebase Auth user record
  try {
    await auth.deleteUser(userId);
  } catch (authErr: any) {
    if (authErr?.code !== "auth/user-not-found") {
      console.error("[deleteCandidateAccount] Error deleting Firebase Auth user:", authErr);
      throw new HttpsError("internal", "Failed to delete authentication user record.");
    }
  }

  return {
    success: true,
    role: "candidate",
    message: "Candidate account and associated personal data permanently deleted.",
    deletedCounts: {
      generatedCvs: (generatedCvsSnap.docs || []).length,
      aiRequests: (aiRequestsSnap.docs || []).length,
      aiRequestPayloads: deletedAiRequestPayloads,
      guidanceCache: (guidanceCacheSnap.docs || []).length,
      candidatePayments: (candidatePaymentsSnap.docs || []).length,
      applications: (applicationsSnap.docs || []).length,
      assessments: (assessmentsSnap.docs || []).length,
      chats: uniqueChats.size,
      messages: deletedMessagesCount,
      notifications: seenNotifPaths.size,
      storageFiles: deletedStorageCount,
    },
  };
}
