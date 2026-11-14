import * as admin from "firebase-admin";
import { runHistoricalUsageMigration, MigrationSummary } from "../src/historical_usage";

/**
 * CLI Migration Tool: Historical AI Usage Audit & Quota Backfill
 *
 * USAGE:
 *   Dry run (default, 0 writes):
 *     npx ts-node functions/scripts/migrate_historical_ai_usage.ts --dry-run
 *     npx ts-node functions/scripts/migrate_historical_ai_usage.ts
 *
 *   Live migration (commits updates safely):
 *     npx ts-node functions/scripts/migrate_historical_ai_usage.ts --live
 *
 *   Targeted candidate UIDs:
 *     npx ts-node functions/scripts/migrate_historical_ai_usage.ts --uids=uid1,uid2 --dry-run
 *
 * SAFEGUARDS:
 * 1. Default mode is DRY RUN (zero writes to Firestore).
 * 2. Only updates trialAiUsageCount and audit metadata.
 * 3. Never overwrites a higher verified count with a lower value.
 * 4. Strictly preserves trialStartDate, trialExpiryDate, and subscriptionStatus.
 * 5. Completely idempotent: repeated runs produce 0 changes.
 */

const TARGET_PROJECT_ID = "talent-bay-d0b92";

// 1. Refuse execution if environment specifies any other project
if (process.env.GCLOUD_PROJECT && process.env.GCLOUD_PROJECT !== TARGET_PROJECT_ID) {
  console.error(`FATAL SAFETY ABORT: GCLOUD_PROJECT is set to "${process.env.GCLOUD_PROJECT}", but script is locked to "${TARGET_PROJECT_ID}". Refusing to run.`);
  process.exit(1);
}
if (process.env.GOOGLE_CLOUD_PROJECT && process.env.GOOGLE_CLOUD_PROJECT !== TARGET_PROJECT_ID) {
  console.error(`FATAL SAFETY ABORT: GOOGLE_CLOUD_PROJECT is set to "${process.env.GOOGLE_CLOUD_PROJECT}", but script is locked to "${TARGET_PROJECT_ID}". Refusing to run.`);
  process.exit(1);
}

// 2. Explicitly pin project ID in environment for Google Cloud client libraries
process.env.GCLOUD_PROJECT = TARGET_PROJECT_ID;
process.env.GOOGLE_CLOUD_PROJECT = TARGET_PROJECT_ID;

// 3. Initialize Firebase Admin explicitly bound to TARGET_PROJECT_ID
if (!admin.apps.length) {
  admin.initializeApp({
    projectId: TARGET_PROJECT_ID,
  });
}

// 4. Assert Firebase App was initialized with TARGET_PROJECT_ID
const appProjectId = admin.app().options.projectId;
if (appProjectId !== TARGET_PROJECT_ID) {
  console.error(`FATAL SAFETY ABORT: Firebase App options.projectId is "${appProjectId}" but expected "${TARGET_PROJECT_ID}".`);
  process.exit(1);
}

const db = admin.firestore();

// 5. Assert Firestore client instance is explicitly bound to TARGET_PROJECT_ID
const firestoreProjectId = (db as any).projectId || (db as any)._projectId;
if (firestoreProjectId !== TARGET_PROJECT_ID) {
  console.error(`FATAL SAFETY ABORT: Firestore client projectId is "${firestoreProjectId}" but expected "${TARGET_PROJECT_ID}".`);
  process.exit(1);
}

function parseArgs(): { dryRun: boolean; uids?: string[]; limit?: number } {
  const args = process.argv.slice(2);
  const isLive = args.includes("--live");
  const dryRun = !isLive || args.includes("--dry-run");

  let uids: string[] | undefined;
  const uidsArg = args.find((a) => a.startsWith("--uids="));
  if (uidsArg) {
    uids = uidsArg
      .replace("--uids=", "")
      .split(",")
      .map((u) => u.trim())
      .filter((u) => u.length > 0);
  }

  let limit: number | undefined;
  const limitArg = args.find((a) => a.startsWith("--limit="));
  if (limitArg) {
    const val = parseInt(limitArg.replace("--limit=", ""), 10);
    if (!isNaN(val) && val > 0) limit = val;
  }

  return { dryRun, uids, limit };
}

export async function main() {
  const { dryRun, uids, limit } = parseArgs();

  console.log("===============================================================================");
  console.log(`TALENTBAY: Historical AI Usage Migration & Quota Backfill`);
  console.log(`MODE: ${dryRun ? "DRY RUN (Read-Only Safety Inspection)" : "LIVE EXECUTION (Commits Writes)"}`);
  if (uids && uids.length > 0) {
    console.log(`FILTER: Target UIDs [${uids.join(", ")}]`);
  }
  if (limit) {
    console.log(`LIMIT: Max ${limit} candidate(s)`);
  }
  console.log("===============================================================================\n");

  const startTime = Date.now();
  const summary: MigrationSummary = await runHistoricalUsageMigration(db, {
    dryRun,
    candidateUids: uids,
    maxCandidates: limit,
  });
  const durationMs = Date.now() - startTime;

  console.log("--- Candidate Audit Details ---");
  for (const detail of summary.details) {
    const statusLabel = detail.isPaid
      ? "PAID"
      : detail.isTrialActive
      ? "TRIAL"
      : "FREE/EXPIRED";
    const existingStr = detail.existingTrialAiUsageCount !== null ? `${detail.existingTrialAiUsageCount}` : "none";
    const diff = detail.proposedUsageCount - (detail.existingTrialAiUsageCount ?? 0);
    const actionLabel = detail.isPaid
      ? "[PAID BYPASS - UNLIMITED]"
      : detail.isExhausted
      ? "[BLOCK - QUOTA EXHAUSTED (0 left)]"
      : `[ALLOW - ${detail.remainingAttempts} left]`;

    console.log(`• Candidate: ${detail.candidateId} (${statusLabel})`);
    console.log(`  - Sub Status: ${detail.subscriptionStatus} | Plan: ${detail.subscriptionPlanId || "none"}`);
    console.log(`  - Trial Dates: Start=${detail.trialStartDate || "none"} | Expiry=${detail.trialExpiryDate || "none"}`);
    console.log(`  - Assessments: ${detail.assessmentCount} | Career Readiness: ${detail.careerReadinessCount} | Combined: ${detail.combinedHistoricalCount}`);
    console.log(`  - Counter: existing=${existingStr} -> proposed=${detail.proposedUsageCount} (${diff >= 0 ? `+${diff}` : `${diff}`})`);
    console.log(`  - Access Decision: ${detail.accessDecision} ${actionLabel}`);
    if (detail.evidence.length > 0) {
      console.log(`  - Evidence: ${detail.evidence.join("; ")}`);
    }
    console.log("");
  }

  console.log("===============================================================================");
  console.log("MIGRATION AUDIT SUMMARY REPORT");
  console.log("===============================================================================");
  console.log(`Total Candidates Examined:        ${summary.totalExamined}`);
  console.log(`  - Active 7-Day Trial Accounts:  ${summary.activeTrialUsers}`);
  console.log(`  - Valid Paid Subscribers:       ${summary.paidUsers}`);
  console.log(`  - Free / Expired Accounts:      ${summary.freeOrExpiredUsers}`);
  console.log(`-------------------------------------------------------------------------------`);
  console.log(`Counter Baseline Status:`);
  console.log(`  - With Existing Counter:        ${summary.usersWithExistingCounter}`);
  console.log(`  - Missing Counter (Unmigrated): ${summary.usersMissingCounter}`);
  console.log(`  - With Historical Usage (> 0):  ${summary.usersWithHistoricalUsage}`);
  console.log(`-------------------------------------------------------------------------------`);
  console.log(`Proposed Counter Impact:`);
  console.log(`  - Counters That Will Increase:  ${summary.usersCounterWillIncrease}`);
  console.log(`  - Trial Users Reaching Limit 3: ${summary.usersWillBeBlocked} (Will be blocked)`);
  console.log(`  - Trial Users With Remaining:   ${summary.usersRetainingAttempts} (Can generate remaining)`);
  console.log(`  - Ambiguous/Incomplete Data:    ${summary.usersWithIncompleteData}`);
  console.log(`-------------------------------------------------------------------------------`);
  console.log(`Duration: ${durationMs}ms`);

  if (dryRun) {
    console.log(`\n>>> DRY RUN COMPLETE: ZERO WRITES PERFORMED TO FIRESTORE <<<`);
    console.log(`To commit these changes to Firestore, run:`);
    console.log(`  npx ts-node functions/scripts/migrate_historical_ai_usage.ts --live\n`);
  } else {
    console.log(`\n>>> LIVE MIGRATION COMPLETED: Committed updates to ${summary.usersCounterWillIncrease} candidate(s) <<<\n`);
  }
}

if (require.main === module) {
  main()
    .then(() => process.exit(0))
    .catch((err) => {
      console.error("Migration failed with error:", err);
      process.exit(1);
    });
}

