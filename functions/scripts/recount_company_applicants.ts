import * as admin from "firebase-admin";

const TARGET_PROJECT_ID = "talent-bay-d0b92";

// 1. Safety verification: refuse execution if environment conflicts with target project
const envProject =
  process.env.GCLOUD_PROJECT ||
  process.env.GOOGLE_CLOUD_PROJECT ||
  (process.env.FIREBASE_CONFIG ? JSON.parse(process.env.FIREBASE_CONFIG).projectId : undefined);

if (envProject && envProject !== TARGET_PROJECT_ID) {
  console.error(
    `[SECURITY FATAL] Environment project '${envProject}' does not match pinned target '${TARGET_PROJECT_ID}'. Aborting.`
  );
  process.exit(1);
}

// 2. Explicit Firebase Admin initialization pinned to TARGET_PROJECT_ID
if (!admin.apps.length) {
  admin.initializeApp({
    projectId: TARGET_PROJECT_ID,
  });
}

const db = admin.firestore();

// 3. Confirm Firestore instance is pinned to target project
const resolvedProjectId =
  (db as any).projectId ||
  (db as any)._projectId ||
  admin.app().options.projectId;

if (resolvedProjectId !== TARGET_PROJECT_ID) {
  console.error(
    `[SECURITY FATAL] Resolved Firestore project '${resolvedProjectId}' does not match pinned target '${TARGET_PROJECT_ID}'. Aborting.`
  );
  process.exit(1);
}

export interface CompanyRecountAudit {
  companyId: string;
  companyName: string;
  existingStatsTotalApplicants: number | null;
  proposedTotalApplicants: number;
  validApplicationIds: string[];
  legacyApplicationIdsToBackfill: string[];
  hasDiff: boolean;
}

/**
 * Authoritatively audits all companies and calculates the canonical applicant count:
 * - Count includes non-withdrawn, non-invited applications for valid company jobs.
 * - Excludes 'withdrawn' and 'invited' applications.
 * - Excludes orphan applications (missing or deleted job).
 * - Identifies legacy applications missing companyId for backfill.
 */
export async function auditCompanyApplicantCounts(): Promise<CompanyRecountAudit[]> {
  const companiesSnap = await db.collection("companies").get();
  const jobsSnap = await db.collection("jobs").get();
  const appsSnap = await db.collection("job_applications").get();

  // Map job ID to company ID
  const jobToCompanyMap = new Map<string, string>();
  const companyJobsMap = new Map<string, Set<string>>();

  jobsSnap.forEach((jDoc) => {
    const jData = jDoc.data();
    const cId = (jData.companyId as string | undefined)?.trim();
    if (cId) {
      jobToCompanyMap.set(jDoc.id, cId);
      if (!companyJobsMap.has(cId)) {
        companyJobsMap.set(cId, new Set());
      }
      companyJobsMap.get(cId)!.add(jDoc.id);
    }
  });

  const audits: CompanyRecountAudit[] = [];

  for (const cDoc of companiesSnap.docs) {
    const companyId = cDoc.id;
    const cData = cDoc.data() || {};
    const companyName =
      cData.profile?.companyName ||
      cData.companyName ||
      cData.profile?.name ||
      companyId;

    const existingStats = cData.stats || {};
    const existingStatsTotalApplicants: number | null =
      typeof existingStats.totalApplicants === "number"
        ? existingStats.totalApplicants
        : null;

    const companyJobIds = companyJobsMap.get(companyId) || new Set<string>();

    const validAppIds = new Set<string>();
    const legacyAppIdsToBackfill: string[] = [];

    // Inspect all applications
    appsSnap.forEach((aDoc) => {
      const aData = aDoc.data() || {};
      const status = (
        aData.applicationStatus ||
        aData.status ||
        "applied"
      ).toLowerCase();
      const directCompanyId = (
        aData.companyId as string | undefined
      )?.trim();
      const jobId = (aData.jobId as string | undefined)?.trim();

      // Exclude withdrawn and invited
      if (status === "withdrawn" || status === "invited") {
        return;
      }

      // Determine authoritative company for this application via jobId
      if (!jobId || !jobToCompanyMap.has(jobId)) {
        // Orphan application: job does not exist in jobs collection -> exclude
        return;
      }

      const authoritativeCompanyId = jobToCompanyMap.get(jobId)!;

      // Only count if the authoritative job belongs to this company
      if (authoritativeCompanyId === companyId) {
        validAppIds.add(aDoc.id);

        // Check if legacy app missing companyId or has outdated companyId
        if (!directCompanyId || directCompanyId !== companyId) {
          legacyAppIdsToBackfill.push(aDoc.id);
        }
      }
    });

    const proposedCount = validAppIds.size;
    const hasDiff =
      existingStatsTotalApplicants === null ||
      existingStatsTotalApplicants !== proposedCount ||
      legacyAppIdsToBackfill.length > 0;

    audits.push({
      companyId,
      companyName,
      existingStatsTotalApplicants,
      proposedTotalApplicants: proposedCount,
      validApplicationIds: Array.from(validAppIds),
      legacyApplicationIdsToBackfill: legacyAppIdsToBackfill,
      hasDiff,
    });
  }

  return audits;
}

export async function main() {
  const isLive = process.argv.includes("--live");
  const isDryRun = process.argv.includes("--dry-run") || !isLive;

  console.log("===============================================================================");
  console.log(`TALENTBAY: Company Applicant Count Synchronizer`);
  console.log(`Target Project: ${TARGET_PROJECT_ID}`);
  console.log(`Mode:           ${isLive ? "LIVE (WRITES ENABLED)" : "DRY-RUN (READ-ONLY, NO WRITES)"}`);
  console.log("===============================================================================\n");

  const audits = await auditCompanyApplicantCounts();

  console.log(`Examined ${audits.length} company documents across project '${TARGET_PROJECT_ID}':\n`);

  let totalCompaniesNeedingUpdate = 0;
  let totalLegacyAppsNeedingBackfill = 0;

  for (const a of audits) {
    console.log(`-------------------------------------------------------------------------------`);
    console.log(`Company: ${a.companyName} [ID: ${a.companyId}]`);
    console.log(`  - Existing stats.totalApplicants: ${a.existingStatsTotalApplicants !== null ? a.existingStatsTotalApplicants : "MISSING"}`);
    console.log(`  - Proposed stats.totalApplicants: ${a.proposedTotalApplicants}`);
    console.log(`  - Valid non-withdrawn/non-invited Applications: ${a.validApplicationIds.length} (${a.validApplicationIds.join(", ") || "none"})`);
    console.log(`  - Legacy Applications to Backfill companyId:   ${a.legacyApplicationIdsToBackfill.length} (${a.legacyApplicationIdsToBackfill.join(", ") || "none"})`);
    console.log(`  - Status: ${a.hasDiff ? "NEEDS UPDATE" : "SYNCHRONIZED (IN PARITY)"}`);

    if (a.hasDiff) {
      totalCompaniesNeedingUpdate++;
    }
    totalLegacyAppsNeedingBackfill += a.legacyApplicationIdsToBackfill.length;
  }

  console.log("\n===============================================================================");
  console.log("AUDIT SUMMARY");
  console.log("===============================================================================");
  console.log(`Total companies examined:                ${audits.length}`);
  console.log(`Companies needing count/stats update:     ${totalCompaniesNeedingUpdate}`);
  console.log(`Legacy applications needing backfill:    ${totalLegacyAppsNeedingBackfill}`);

  if (isDryRun) {
    console.log("\n>>> DRY RUN COMPLETE: 0 FIRESTORE WRITES PERFORMED.");
    console.log("To apply these changes, rerun with --live after explicit user approval.");
    return;
  }

  // --- LIVE MODE EXECUTION ---
  console.log("\n>>> LIVE MODE: COMMITTING SYNCHRONIZATION AND BACKFILL IN BOUNDED BATCHES...");

  let batch = db.batch();
  let opCount = 0;
  let totalBatches = 0;

  for (const a of audits) {
    // 1. Update company doc
    const companyRef = db.collection("companies").doc(a.companyId);
    batch.set(
      companyRef,
      {
        stats: {
          totalApplicants: a.proposedTotalApplicants,
          lastRecountAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    opCount++;

    if (opCount >= 400) {
      await batch.commit();
      totalBatches++;
      batch = db.batch();
      opCount = 0;
    }

    // 2. Backfill legacy applications
    for (const appId of a.legacyApplicationIdsToBackfill) {
      const appRef = db.collection("job_applications").doc(appId);
      batch.set(
        appRef,
        {
          companyId: a.companyId,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      opCount++;

      if (opCount >= 400) {
        await batch.commit();
        totalBatches++;
        batch = db.batch();
        opCount = 0;
      }
    }
  }

  if (opCount > 0) {
    await batch.commit();
    totalBatches++;
  }

  console.log(`\n===============================================================================`);
  console.log(`SUCCESS: Live synchronization committed ${opCount} writes across ${totalBatches} batch(es).`);
  console.log(`===============================================================================\n`);
}

if (require.main === module) {
  main()
    .then(() => process.exit(0))
    .catch((err) => {
      console.error("[FATAL ERROR]:", err);
      process.exit(1);
    });
}
