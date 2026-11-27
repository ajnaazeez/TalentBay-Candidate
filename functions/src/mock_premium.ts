import { HttpsError } from "firebase-functions/v2/https";

/**
 * Developer Mock Premium has been completely removed across the TalentBay ecosystem.
 * All functions permanently return false or reject.
 */
export function isMockPremiumAllowed(
  _candidateData: FirebaseFirestore.DocumentData | null | undefined,
  _uid: string
): boolean {
  return false;
}

export function isMockPremiumActive(
  _candidateData: FirebaseFirestore.DocumentData | null | undefined,
  _uid: string
): boolean {
  return false;
}

export async function handleSetMockPremiumAccess(
  _request: { auth?: { uid: string } | null; data?: any },
  _db?: FirebaseFirestore.Firestore
): Promise<{ success: boolean; mockPremiumEnabled: boolean; message: string }> {
  throw new HttpsError(
    "failed-precondition",
    "Developer Mock Premium has been completely removed across the TalentBay ecosystem."
  );
}
