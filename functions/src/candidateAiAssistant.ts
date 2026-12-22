import * as admin from "firebase-admin";
import { FieldValue } from "firebase-admin/firestore";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { evaluateCandidateEntitlementData, parseEntitlementDate } from "./entitlement";

export type CandidateAiIntent =
  | "job_search"
  | "job_recommendation"
  | "application_assistance"
  | "ai_cv_assistance"
  | "subscription_support"
  | "profile_completion"
  | "career_guidance"
  | "technical_support"
  | "general";

export const UNVERIFIED_DATA_MESSAGE =
  "I couldn't verify this information from your account data. Please check your profile or contact support.";

export interface CandidateAiJobResult {
  jobId: string;
  title: string;
  companyName: string;
  location: string;
  employmentType: string;
  workMode: string;
  experienceLabel: string;
  salaryLabel: string;
  skills: string[];
  matchedSkills: string[];
  matchScore: number;
  reason: string;
  jobPath: string;
}

export interface CandidateAiApplicationItem {
  applicationId: string;
  jobId: string;
  jobTitle: string;
  companyName: string;
  status: string;
  appliedAt: string | null;
  jobPath: string;
}

export interface CandidateAiSuggestedRoute {
  label: string;
  path: string;
}

export interface CandidateAiRequestData {
  message?: string;
  history?: Array<{ role?: string; text?: string }>;
}

export interface CandidatePlanInfo {
  id: string;
  name: string;
  price: number;
  durationDays: number;
  description: string;
  highlights: string[];
}

export interface VerifiedPaymentReceipt {
  paymentId: string;
  planId: string;
  status: string;
  amount: number;
  verifiedAt: string | null;
}

export interface ProfileCompletionSummary {
  percentage: number;
  filledCount: number;
  totalCount: number;
  missingFields: string[];
  profileExists: boolean;
}

export interface SavedCvSummary {
  count: number;
  latestTitle: string | null;
  latestUpdatedAt: string | null;
  titles: string[];
}

export interface VerifiedSubscriptionSummary {
  hasActivePaidPremium: boolean;
  reason: string;
  subscriptionStatus: string;
  subscriptionPlanId: string | null;
  expiresAtIso: string | null;
  hasInconsistentClaim: boolean;
  hasSuccessfulPaymentWithoutEntitlement: boolean;
  latestPayments: VerifiedPaymentReceipt[];
}

export const CANDIDATE_SUBSCRIPTION_PLANS: readonly CandidatePlanInfo[] = [
  {
    id: "1_month",
    name: "1 Month",
    price: 399,
    durationDays: 30,
    description: "Monthly Premium Platform Fee (30 Days)",
    highlights: [
      "Apply to unlimited jobs in 1-Click",
      "Direct recruiter chat & interview messaging",
      "Unlimited AI skill assessments & badges",
      "Clean unwatermarked AI resume generation & download",
      "Career Readiness roadmap & 1-on-1 Mentorship",
      "Cancel anytime",
    ],
  },
  {
    id: "3_months",
    name: "3 Months",
    price: 569,
    durationDays: 90,
    description: "Quarterly Premium Platform Fee (90 Days) — Recommended",
    highlights: [
      "All 1-Month Premium features included",
      "Extended 90-day recruiter visibility",
      "Priority applicant badge on recruiter portals",
    ],
  },
  {
    id: "6_months",
    name: "6 Months",
    price: 1079,
    durationDays: 180,
    description: "Half-Yearly Premium Platform Fee (180 Days) — Best Value",
    highlights: [
      "All Quarterly Premium features included",
      "Full 6 months of uninterrupted access",
      "Best monthly value",
    ],
  },
];

const KNOWN_SKILLS = [
  "flutter", "dart", "react", "reactjs", "react.js", "typescript", "javascript",
  "node", "nodejs", "node.js", "python", "java", "spring", "firebase", "aws",
  "azure", "gcp", "docker", "kubernetes", "sql", "postgresql", "mysql", "mongodb",
  "graphql", "next.js", "nextjs", "angular", "vue", "tailwind", "css", "html",
  "c++", "c#", ".net", "go", "golang", "rust", "kotlin", "swift", "android", "ios",
  "figma", "ui/ux", "product management", "marketing", "seo", "sales", "hr",
  "recruiting", "excel", "data analysis", "machine learning", "devops",
  "ci/cd", "qa", "testing", "accounting", "finance", "pcb", "electrical",
];

const KNOWN_LOCATIONS = [
  "kerala", "kochi", "cochin", "trivandrum", "thiruvananthapuram", "kozhikode",
  "calicut", "thrissur", "ernakulam", "bengaluru", "bangalore", "chennai",
  "hyderabad", "mumbai", "pune", "delhi", "noida", "gurgaon", "gurugram",
  "kolkata", "ahmedabad", "jaipur", "indore", "coimbatore", "india",
];

const SEARCH_STOP_WORDS = new Set([
  "find", "search", "show", "me", "for", "jobs", "job", "openings", "opening",
  "vacancies", "vacancy", "role", "roles", "position", "positions", "in", "at",
  "with", "and", "or", "the", "a", "an", "of", "to", "from", "under", "above",
  "near", "around", "looking", "want", "please", "can", "you", "get", "give",
  "list", "recommend", "recommended", "best", "matching", "match", "matches",
  "explain", "why", "each", "my", "profile", "based", "on", "preferences",
  "skills", "skill", "experience", "exp", "years", "year", "yr", "yrs", "work",
  "mode", "type", "salary", "pay", "package", "per", "month", "annum", "lpa",
  "current", "suitable", "tailored", "are", "how", "what",
]);

/**
 * Generic seniority/rank modifiers stripped when checking whether a job title genuinely
 * shares specialization with a candidate's target role (prevents "Senior Software Engineer"
 * matching "Senior PCB Designer" or "Regional Manager").
 */
const GENERIC_ROLE_WORDS = new Set([
  "senior", "junior", "associate", "assistant", "lead", "principal", "staff",
  "chief", "head", "manager", "director", "executive", "officer", "coordinator",
  "specialist", "analyst", "consultant", "trainee", "intern", "regional", "area",
  "general", "team", "member", "developer", "engineer", "designer", "architect",
]);

function getAssistantModels(envOverride?: string | null): string[] {
  return [
    envOverride,
    "gemini-2.5-flash-lite",
    "gemini-flash-latest",
    "gemini-2.0-flash",
  ].filter(
    (m, i, self): m is string => Boolean(m && m.trim().length > 0 && self.indexOf(m) === i)
  );
}

/**
 * Classifies candidate messages into non-overlapping grounded assistant intents.
 */
export function detectCandidateIntent(message: string): CandidateAiIntent {
  const q = message.toLowerCase();

  if (
    q.includes("bug") ||
    q.includes("error") ||
    q.includes("issue") ||
    q.includes("not working") ||
    q.includes("doesn't work") ||
    q.includes("failed") ||
    q.includes("problem") ||
    q.includes("troubleshoot") ||
    q.includes("report") ||
    q.includes("ticket") ||
    q.includes("otp") ||
    q.includes("cannot login") ||
    q.includes("can't login") ||
    q.includes("verification")
  ) {
    return "technical_support";
  }

  if (
    q.includes("profile completion") ||
    q.includes("completion percentage") ||
    q.includes("complete my profile") ||
    q.includes("profile %") ||
    (q.includes("missing") && q.includes("profile"))
  ) {
    return "profile_completion";
  }

  if (
    q.includes("subscription") ||
    q.includes("plan") ||
    q.includes("pricing") ||
    q.includes("price") ||
    q.includes("platform fee") ||
    q.includes("razorpay") ||
    q.includes("payment") ||
    q.includes("billing") ||
    q.includes("expiry") ||
    q.includes("expire") ||
    q.includes("upgrade") ||
    (q.includes("premium") &&
      !q.includes("ai cv") &&
      !q.includes("resume") &&
      !q.includes("cv ") &&
      !q.endsWith(" cv")) ||
    q.includes("invoice") ||
    q.includes("cancel")
  ) {
    return "subscription_support";
  }

  if (
    q.includes("ai cv") ||
    q.includes("resume") ||
    q.includes("cvs") ||
    q.includes("cv ") ||
    q.endsWith(" cv") ||
    q.includes("cv?") ||
    q.includes("watermark") ||
    q.includes("ats")
  ) {
    return "ai_cv_assistance";
  }

  if (
    q.includes("application") ||
    q.includes("applied") ||
    q.includes("shortlist") ||
    q.includes("status") ||
    q.includes("invitation") ||
    q.includes("hired") ||
    q.includes("rejected") ||
    q.includes("screening")
  ) {
    return "application_assistance";
  }

  if (
    q.includes("career readiness") ||
    q.includes("career guidance") ||
    q.includes("interview prep") ||
    q.includes("prepare for interview") ||
    q.includes("skill assessment") ||
    q.includes("assessments") ||
    q.includes("skills to improve") ||
    q.includes("roadmap") ||
    q.includes("mentorship")
  ) {
    return "career_guidance";
  }

  if (
    q.includes("recommended jobs") ||
    q.includes("recommend jobs") ||
    q.includes("recommend") ||
    q.includes("based on my skills") ||
    q.includes("based on my profile") ||
    q.includes("find jobs for me") ||
    q.includes("jobs for me") ||
    q.includes("match my profile") ||
    q.includes("why they match") ||
    q.includes("suitable jobs") ||
    q.includes("right opportunity")
  ) {
    return "job_recommendation";
  }

  if (
    q.includes("find ") ||
    q.includes("search ") ||
    q.includes("jobs") ||
    q.includes("job") ||
    q.includes("developer") ||
    q.includes("engineer") ||
    q.includes("designer") ||
    q.includes("internship") ||
    q.includes("remote") ||
    q.includes("hybrid") ||
    q.includes("full-time") ||
    q.includes("part-time") ||
    q.includes("contract") ||
    q.includes("fresher")
  ) {
    return "job_search";
  }

  return "general";
}

export interface ParsedJobSearchCriteria {
  skills: string[];
  locations: string[];
  workMode: string | null;
  employmentType: string | null;
  maxExperienceFilter: number | null;
  minSalaryFilter: number | null;
  keywords: string[];
}

export function parseCandidateJobSearchCriteria(message: string): ParsedJobSearchCriteria {
  const lower = message.toLowerCase();

  const skills: string[] = [];
  for (const known of KNOWN_SKILLS) {
    const escaped = known.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const rx = new RegExp(`(^|[^a-z0-9])${escaped}([^a-z0-9]|$)`, "i");
    if (rx.test(lower)) {
      skills.push(known);
    }
  }

  const locations = new Set<string>();
  for (const loc of KNOWN_LOCATIONS) {
    const rx = new RegExp(`(^|[^a-z])${loc}([^a-z]|$)`, "i");
    if (rx.test(lower)) {
      locations.add(loc);
    }
  }
  const locPhraseMatch = lower.match(
    /\bin\s+([a-z][a-z\s]{1,25}?)(?=\s+(?:with|for|under|above|at|remote|hybrid|onsite|full|part|contract|intern|\d|$)|$)/i
  );
  if (locPhraseMatch && locPhraseMatch[1]) {
    const candidateLoc = locPhraseMatch[1].trim();
    if (
      candidateLoc &&
      candidateLoc !== "remote" &&
      candidateLoc !== "hybrid" &&
      !SEARCH_STOP_WORDS.has(candidateLoc)
    ) {
      locations.add(candidateLoc);
    }
  }

  let workMode: string | null = null;
  if (/\bremote\b/i.test(lower)) workMode = "remote";
  else if (/\bhybrid\b/i.test(lower)) workMode = "hybrid";
  else if (/\bon[-\s]?site\b/i.test(lower)) workMode = "onsite";

  let employmentType: string | null = null;
  if (/\binternship\b|\bintern\b/i.test(lower)) employmentType = "internship";
  else if (/\bfull[-\s]?time\b/i.test(lower)) employmentType = "full-time";
  else if (/\bpart[-\s]?time\b/i.test(lower)) employmentType = "part-time";
  else if (/\bcontract\b|\bfreelance\b/i.test(lower)) employmentType = "contract";

  let maxExperienceFilter: number | null = null;
  if (/\bfresher\b|\bentry[\s-]level\b|\b0\s*years?\b/i.test(lower)) {
    maxExperienceFilter = 1;
  } else {
    const expMatch = lower.match(/(\d+(?:\.\d+)?)\s*\+?\s*(?:years?|yrs?)/i);
    if (expMatch) {
      maxExperienceFilter = Number(expMatch[1]);
    }
  }

  let minSalaryFilter: number | null = null;
  const lpaMatch = lower.match(/(\d+(?:\.\d+)?)\s*lpa\b/i);
  if (lpaMatch) {
    minSalaryFilter = Math.round(Number(lpaMatch[1]) * 100000);
  } else {
    const rupeeMatch = lower.match(/(?:salary|above|min|minimum|₹|rs\.?)\s*(\d{4,7})/i);
    if (rupeeMatch) {
      minSalaryFilter = Number(rupeeMatch[1]);
    }
  }

  const tokens = lower
    .replace(/[^a-z0-9+#.\s-]/g, " ")
    .split(/\s+/)
    .map((t) => t.trim())
    .filter(
      (t) =>
        t.length >= 2 &&
        !SEARCH_STOP_WORDS.has(t) &&
        !GENERIC_ROLE_WORDS.has(t) &&
        !locations.has(t) &&
        !/^\d+$/.test(t)
    );

  return {
    skills: Array.from(new Set(skills)),
    locations: Array.from(locations),
    workMode,
    employmentType,
    maxExperienceFilter,
    minSalaryFilter,
    keywords: Array.from(new Set(tokens)).slice(0, 12),
  };
}

function normalizeToken(val: string): string {
  return val
    .toLowerCase()
    .trim()
    .replace(/\.js\b/g, "")
    .replace(/[._\-/\\]+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

/**
 * Token-safe skill equality / boundary matching:
 * - Short skills (<= 2 chars like c, r, go, ui, ai, qa, hr) require exact normalized match
 *   or exact standalone word boundary, never arbitrary substrings inside unrelated words.
 * - Longer skills match exact or full-word boundaries (e.g. "flutter" matches "flutter developer",
 *   "react" matches "react.js", never "pcb" or "electrical").
 */
export function doesSkillMatchJobSkill(candidateSkill: string, jobSkillOrText: string): boolean {
  const normCand = normalizeToken(candidateSkill);
  const normJob = normalizeToken(jobSkillOrText);
  if (!normCand || !normJob) return false;
  if (normCand === normJob) return true;

  if (normCand.length <= 2 || normJob.length <= 2) {
    const candParts = normCand.split(" ");
    const jobParts = normJob.split(" ");
    return candParts.some((c) => c.length > 0 && jobParts.includes(c) && (c === normCand || c === normJob));
  }

  const escapedCand = normCand.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const escapedJob = normJob.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const candInJob = new RegExp(`(^| )${escapedCand}( |$)`, "i").test(normJob);
  const jobInCand = new RegExp(`(^| )${escapedJob}( |$)`, "i").test(normCand);
  return candInJob || jobInCand;
}

export function extractRoleSpecializationTokens(roleText: string): string[] {
  return normalizeToken(roleText)
    .split(" ")
    .filter((w) => w.length >= 3 && !GENERIC_ROLE_WORDS.has(w) && !SEARCH_STOP_WORDS.has(w));
}

export function extractCandidateSkills(candidateData: Record<string, unknown>): string[] {
  if (!Array.isArray(candidateData.skills)) return [];
  const out: string[] = [];
  const seen = new Set<string>();
  for (const item of candidateData.skills) {
    const name =
      typeof item === "string"
        ? item.trim()
        : item && typeof item === "object" && typeof (item as Record<string, unknown>).name === "string"
        ? String((item as Record<string, unknown>).name).trim()
        : "";
    if (!name) continue;
    const key = name.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(name);
  }
  return out;
}

/**
 * Authoritative 15-factor Profile Completion calculation matching frontend profileCompletion.ts.
 * Never trusts stale or 0..1 ratio stored values.
 */
export function computeAuthoritativeProfileCompletion(
  candidateData: Record<string, unknown> | null | undefined,
  profileExists = true
): ProfileCompletionSummary {
  if (!profileExists || !candidateData) {
    return {
      percentage: 0,
      filledCount: 0,
      totalCount: 15,
      missingFields: [],
      profileExists: false,
    };
  }

  const isFilled = (v: unknown): boolean =>
    v !== undefined && v !== null && String(v).trim().length > 0;
  const loc = (candidateData.currentLocation as Record<string, unknown> | undefined) || {};
  const jobPref = (candidateData.jobPreference as Record<string, unknown> | undefined) || {};

  const factors: Array<{ label: string; completed: boolean }> = [
    { label: "First Name", completed: isFilled(candidateData.firstName) },
    { label: "Last Name", completed: isFilled(candidateData.lastName) },
    { label: "Phone Number", completed: isFilled(candidateData.phoneNumber) },
    { label: "Profile Photo", completed: isFilled(candidateData.photoUrl) },
    { label: "Date of Birth", completed: Boolean(candidateData.dob) },
    { label: "Gender", completed: isFilled(candidateData.gender) },
    { label: "Current Location", completed: isFilled(loc.city) || isFilled(loc.country) },
    { label: "Nationality", completed: isFilled(candidateData.nationality) },
    { label: "CV Headline", completed: isFilled(candidateData.bio) },
    { label: "About Me", completed: isFilled(candidateData.aboutMe) },
    { label: "Skills", completed: Array.isArray(candidateData.skills) && candidateData.skills.length > 0 },
    { label: "Work Experience", completed: Array.isArray(candidateData.workExperience) && candidateData.workExperience.length > 0 },
    { label: "Education", completed: Array.isArray(candidateData.education) && candidateData.education.length > 0 },
    { label: "Job Preferences", completed: isFilled(jobPref.role) },
    { label: "Resume Document", completed: isFilled(candidateData.resumeUrl) },
  ];

  const totalCount = factors.length;
  const filledCount = factors.filter((f) => f.completed).length;
  const missingFields = factors.filter((f) => !f.completed).map((f) => f.label);
  const percentage = Math.round((filledCount / totalCount) * 100);

  return {
    percentage,
    filledCount,
    totalCount,
    missingFields,
    profileExists: true,
  };
}

/**
 * Resolves verified saved CVs accurately across BOTH primary `candidates/{uid}.latestGeneratedCv`
 * and subcollection `candidates/{uid}/generated_cvs/*`, excluding the `'latest'` pointer doc
 * to prevent double-counting or under-counting.
 */
export function resolveVerifiedSavedCvs(params: {
  candidateData: Record<string, unknown>;
  subcollectionDocs: Array<{ id: string; data: Record<string, unknown> }>;
}): SavedCvSummary {
  const { candidateData, subcollectionDocs } = params;
  const uniqueById = new Map<string, { title: string; updatedAt: string | null }>();

  for (const docItem of subcollectionDocs) {
    if (docItem.id === "latest") continue;
    const role = String(docItem.data.targetJobRole || docItem.data.title || "AI Resume").trim();
    const updatedAt = formatDateIso(docItem.data.updatedAt || docItem.data.createdAt);
    uniqueById.set(docItem.id, { title: role || "AI Resume", updatedAt });
  }

  const latestCv = candidateData.latestGeneratedCv;
  if (latestCv && typeof latestCv === "object" && !Array.isArray(latestCv)) {
    const cvObj = latestCv as Record<string, unknown>;
    const cvId = String(cvObj.id || "latest_root").trim();
    if (!uniqueById.has(cvId)) {
      const role = String(cvObj.targetJobRole || cvObj.title || "AI Resume").trim();
      const updatedAt = formatDateIso(cvObj.updatedAt || cvObj.createdAt);
      uniqueById.set(cvId, { title: role || "AI Resume", updatedAt });
    }
  }

  const entries = Array.from(uniqueById.values()).sort((a, b) =>
    (b.updatedAt || "").localeCompare(a.updatedAt || "")
  );

  return {
    count: entries.length,
    latestTitle: entries[0]?.title || null,
    latestUpdatedAt: entries[0]?.updatedAt || null,
    titles: entries.map((e) => e.title),
  };
}

/**
 * Evaluates authoritative subscription entitlement plus verified payment receipts.
 * Enforces: Payment success alone is NEVER proof of active Premium entitlement.
 */
export function buildVerifiedSubscriptionSummary(params: {
  candidateData: Record<string, unknown> | null | undefined;
  paymentReceipts: VerifiedPaymentReceipt[];
}): VerifiedSubscriptionSummary {
  const { candidateData, paymentReceipts } = params;
  const entitlement = evaluateCandidateEntitlementData(candidateData);
  const rawStatus = String(candidateData?.subscriptionStatus || "").trim().toLowerCase();
  const rawIsPremium = Boolean(candidateData?.isPremium);
  const planId =
    typeof candidateData?.subscriptionPlanId === "string" && candidateData.subscriptionPlanId.trim()
      ? candidateData.subscriptionPlanId.trim()
      : null;

  // Detect corrupted or unverified claim (e.g. isPremium=true or status='active' without valid plan/expiry)
  const hasInconsistentClaim =
    !entitlement.hasAccess &&
    (rawIsPremium === true || rawStatus === "active") &&
    entitlement.reason === "no_entitlement";

  const sortedPayments = [...paymentReceipts].sort((a, b) =>
    (b.verifiedAt || "").localeCompare(a.verifiedAt || "")
  );

  const hasSuccessfulPaymentWithoutEntitlement =
    !entitlement.hasAccess &&
    sortedPayments.some((p) => {
      const st = p.status.toLowerCase();
      return st === "success" || st === "captured";
    });

  return {
    hasActivePaidPremium: entitlement.hasAccess && entitlement.reason === "valid_paid",
    reason: entitlement.reason,
    subscriptionStatus: entitlement.subscriptionStatus,
    subscriptionPlanId: planId,
    expiresAtIso: entitlement.expiresAt ? entitlement.expiresAt.toISOString() : null,
    hasInconsistentClaim,
    hasSuccessfulPaymentWithoutEntitlement,
    latestPayments: sortedPayments.slice(0, 5),
  };
}

function formatJobLocation(jd: Record<string, unknown>): string {
  const parts: string[] = [];
  if (Array.isArray(jd.locations)) {
    for (const loc of jd.locations) {
      if (typeof loc === "string" && loc.trim()) parts.push(loc.trim());
    }
  }
  const jobLoc = jd.jobLocation as Record<string, unknown> | undefined;
  if (jobLoc && typeof jobLoc === "object") {
    const cityState = [jobLoc.city, jobLoc.state, jobLoc.country]
      .filter((v): v is string => typeof v === "string" && v.trim().length > 0)
      .join(", ");
    if (cityState && !parts.some((p) => p.toLowerCase() === cityState.toLowerCase())) {
      parts.push(cityState);
    }
  }
  const topCity = [jd.city, jd.state, jd.country]
    .filter((v): v is string => typeof v === "string" && v.trim().length > 0)
    .join(", ");
  if (parts.length === 0 && topCity) parts.push(topCity);
  return parts.slice(0, 3).join(" • ") || String(jd.workMode || "Location flexible");
}

function formatJobSalary(jd: Record<string, unknown>): string {
  const salaryObj = (jd.salary as Record<string, unknown> | undefined) || {};
  const min = Number(salaryObj.min ?? jd.minSalary ?? 0) || 0;
  const max = Number(salaryObj.max ?? jd.maxSalary ?? 0) || 0;
  const currency = String(salaryObj.currency || jd.salaryCurrency || "INR");
  const period = String(salaryObj.type || jd.salaryPeriod || "CTC");
  if (min <= 0 && max <= 0) return "Disclosed in job details";
  if (min > 0 && max > min) {
    return `${currency} ${min.toLocaleString("en-IN")} – ${max.toLocaleString("en-IN")} (${period})`;
  }
  return `${currency} ${(max || min).toLocaleString("en-IN")} (${period})`;
}

function formatExperienceLabel(jd: Record<string, unknown>): {
  minExp: number;
  maxExp: number;
  label: string;
} {
  const expObj = (jd.experienceRequired as Record<string, unknown> | undefined) || {};
  const minExp = Math.max(0, Number(expObj.minYears ?? jd.minExperienceYears ?? 0) || 0);
  const maxExp = Math.max(minExp, Number(expObj.maxYears ?? jd.maxExperienceYears ?? minExp) || 0);
  const label =
    minExp === 0 && maxExp === 0
      ? "Fresher / Any"
      : maxExp > minExp
      ? `${minExp}–${maxExp} yrs`
      : `${minExp}+ yrs`;
  return { minExp, maxExp, label };
}

/**
 * Strictly evaluates and ranks real active, non-expired public Firestore jobs.
 * Never invents jobs, never uses generic seniority/noise overlap as a match,
 * and never falls back to returning unrelated jobs (like PCB Designer or Electrician).
 */
export function matchJobsForCandidateAi(params: {
  jobDocs: Array<{ id: string; data: Record<string, unknown> }>;
  companyNamesById?: Map<string, string>;
  candidateSkills: string[];
  candidateExperienceYears?: number | null;
  candidatePreferredRole?: string;
  candidatePreferredLocations?: string[];
  candidatePreferredWorkMode?: string;
  candidateCity?: string;
  candidateState?: string;
  criteria?: ParsedJobSearchCriteria;
  mode: "search" | "recommend";
  limit?: number;
  nowMs?: number;
}): CandidateAiJobResult[] {
  const {
    jobDocs,
    companyNamesById,
    candidateSkills,
    candidateExperienceYears = null,
    candidatePreferredRole = "",
    candidatePreferredLocations = [],
    candidatePreferredWorkMode = "",
    candidateCity = "",
    candidateState = "",
    criteria,
    mode,
    limit = 5,
    nowMs = Date.now(),
  } = params;

  const prefRoleSpecs = extractRoleSpecializationTokens(candidatePreferredRole);
  const lowerPrefWorkMode = candidatePreferredWorkMode.toLowerCase().trim();
  const candLocationTerms = [
    ...candidatePreferredLocations,
    candidateCity,
    candidateState,
  ]
    .map((l) => l.trim().toLowerCase())
    .filter(Boolean);

  const results: CandidateAiJobResult[] = [];

  for (const docItem of jobDocs) {
    const jd = docItem.data;
    const status = String(jd.status || "active").toLowerCase().trim();
    const visibility = String(jd.visibility || "public").toLowerCase().trim();
    if (status !== "active" || visibility === "private" || jd.isActive === false) {
      continue;
    }

    const expiresIso = formatDateIso(jd.expiresAt);
    if (expiresIso) {
      const expMs = new Date(expiresIso).getTime();
      if (!Number.isNaN(expMs) && expMs <= nowMs) {
        continue;
      }
    }

    const title = String(jd.roleName || jd.title || "Open Role").trim();
    const companyId = String(jd.companyId || "").trim();
    const companyName =
      String(jd.companyName || "").trim() ||
      (companyId && companyNamesById?.get(companyId)) ||
      "Hiring Company";

    const rawSkills = [
      ...(Array.isArray(jd.mustHaveSkills) ? jd.mustHaveSkills : []),
      ...(Array.isArray(jd.skillsRequired) ? jd.skillsRequired : []),
      ...(Array.isArray(jd.skills) ? jd.skills : []),
    ]
      .filter((s): s is string => typeof s === "string" && s.trim().length > 0)
      .map((s) => s.trim());

    const uniqueJobSkills = Array.from(new Set(rawSkills));
    const titleTokens = extractRoleSpecializationTokens(title);
    const workMode = String(jd.workMode || "Remote").trim();
    const employmentType = String(jd.employmentType || "Full-Time").trim();
    const location = formatJobLocation(jd);
    const salaryLabel = formatJobSalary(jd);
    const { minExp, label: experienceLabel } = formatExperienceLabel(jd);
    const locationHaystack = `${location} ${workMode}`.toLowerCase();

    const reasons: string[] = [];
    let score = 0;
    const matchedSkills: string[] = [];

    if (mode === "search" && criteria) {
      if (criteria.workMode && workMode.toLowerCase() !== criteria.workMode) {
        continue;
      }
      if (
        criteria.employmentType &&
        !employmentType.toLowerCase().includes(criteria.employmentType.replace("-", "")) &&
        !employmentType.toLowerCase().includes(criteria.employmentType)
      ) {
        continue;
      }
      if (criteria.locations.length > 0) {
        const locOk = criteria.locations.some((loc) => locationHaystack.includes(loc));
        if (!locOk) continue;
        reasons.push(`Located in ${location}`);
        score += 25;
      }
      if (criteria.maxExperienceFilter !== null && minExp > criteria.maxExperienceFilter) {
        continue;
      }
      if (criteria.minSalaryFilter !== null) {
        const salaryObj = (jd.salary as Record<string, unknown> | undefined) || {};
        const maxSal = Number(salaryObj.max ?? jd.maxSalary ?? salaryObj.min ?? jd.minSalary ?? 0) || 0;
        if (maxSal > 0 && maxSal < criteria.minSalaryFilter) continue;
      }

      if (criteria.skills.length > 0) {
        for (const searchedSkill of criteria.skills) {
          const foundSkill = uniqueJobSkills.find((js) => doesSkillMatchJobSkill(searchedSkill, js));
          const inTitle = doesSkillMatchJobSkill(searchedSkill, title);
          if (foundSkill && !matchedSkills.includes(foundSkill)) {
            matchedSkills.push(foundSkill);
          } else if (!foundSkill && inTitle && !matchedSkills.includes(searchedSkill)) {
            matchedSkills.push(searchedSkill);
          }
        }
        if (matchedSkills.length === 0) {
          continue;
        }
        score += matchedSkills.length * 25;
        reasons.unshift(`Matches searched skills: ${matchedSkills.slice(0, 4).join(", ")}`);
      } else if (criteria.keywords.length > 0) {
        const roleOrSkillHits = criteria.keywords.filter(
          (kw) =>
            titleTokens.some((tt) => tt === kw || tt.includes(kw)) ||
            uniqueJobSkills.some((js) => doesSkillMatchJobSkill(kw, js))
        );
        if (roleOrSkillHits.length === 0) {
          continue;
        }
        score += roleOrSkillHits.length * 20;
        reasons.unshift(`Matches role keywords: ${roleOrSkillHits.slice(0, 4).join(", ")}`);
      } else if (!criteria.locations.length && !criteria.workMode && !criteria.employmentType) {
        continue;
      }

      if (criteria.workMode) score += 15;
      if (criteria.employmentType) score += 10;

      for (const cs of candidateSkills) {
        const foundSkill = uniqueJobSkills.find((js) => doesSkillMatchJobSkill(cs, js));
        if (foundSkill && !matchedSkills.includes(foundSkill)) {
          matchedSkills.push(foundSkill);
          score += 5;
        }
      }
    } else {
      // Personalized recommendation mode: strictly require actual skill OR target-role specialization match
      for (const js of uniqueJobSkills) {
        if (candidateSkills.some((cs) => doesSkillMatchJobSkill(cs, js))) {
          if (!matchedSkills.includes(js)) matchedSkills.push(js);
        }
      }

      if (matchedSkills.length > 0) {
        const denom = Math.max(1, Math.min(uniqueJobSkills.length || matchedSkills.length, 4));
        score += Math.round((Math.min(matchedSkills.length, denom) / denom) * 60);
        reasons.push(`Matches your verified skills: ${matchedSkills.slice(0, 4).join(", ")}`);
      }

      const matchedRoleSpecs = prefRoleSpecs.filter(
        (spec) =>
          titleTokens.some((tt) => tt === spec) ||
          uniqueJobSkills.some((js) => doesSkillMatchJobSkill(spec, js))
      );

      if (matchedRoleSpecs.length > 0) {
        score += 25;
        reasons.push(`Aligns with your target role (${candidatePreferredRole})`);
      }

      // Reject unrelated jobs immediately (never recommend purely because of city/Remote)
      if (matchedSkills.length === 0 && matchedRoleSpecs.length === 0) {
        continue;
      }

      // Exclude jobs whose minimum required experience exceeds verified candidate experience
      if (candidateExperienceYears !== null && minExp > candidateExperienceYears + 1) {
        continue;
      }

      if (lowerPrefWorkMode && workMode.toLowerCase() === lowerPrefWorkMode) {
        score += 10;
        reasons.push(`Matches your preferred ${workMode} work mode`);
      }

      if (candLocationTerms.some((loc) => locationHaystack.includes(loc))) {
        score += 10;
        reasons.push(`Matches your preferred location (${location})`);
      }
    }

    const normalizedScore = Math.min(99, Math.max(40, score));
    results.push({
      jobId: docItem.id,
      title,
      companyName,
      location,
      employmentType,
      workMode,
      experienceLabel,
      salaryLabel,
      skills: uniqueJobSkills.slice(0, 8),
      matchedSkills,
      matchScore: normalizedScore,
      reason: reasons.join(" • "),
      jobPath: `/jobs/${docItem.id}`,
    });
  }

  return results
    .sort((a, b) => b.matchScore - a.matchScore || b.matchedSkills.length - a.matchedSkills.length)
    .slice(0, limit);
}

/**
 * Verifies Firebase Auth UID corresponds to an existing Candidate account.
 */
async function verifyCandidateActor(
  db: admin.firestore.Firestore,
  uid: string
): Promise<{
  candidateData: Record<string, unknown>;
  userData: Record<string, unknown>;
  candidateDocExists: boolean;
}> {
  const [candSnap, userSnap] = await Promise.all([
    db.collection("candidates").doc(uid).get(),
    db.collection("users").doc(uid).get(),
  ]);

  const userData = userSnap.exists ? (userSnap.data() as Record<string, unknown>) : {};
  const role = String(userData.role || "").trim().toLowerCase();

  if (!candSnap.exists && role !== "candidate") {
    throw new HttpsError(
      "permission-denied",
      "Only authenticated candidates can access the Candidate AI Assistant."
    );
  }
  if (role && role !== "candidate") {
    throw new HttpsError(
      "permission-denied",
      "Access restricted to Candidate accounts."
    );
  }

  return {
    candidateData: candSnap.exists ? (candSnap.data() as Record<string, unknown>) : {},
    userData,
    candidateDocExists: candSnap.exists,
  };
}

function formatDateIso(val: unknown): string | null {
  if (!val) return null;
  if (
    typeof val === "object" &&
    val !== null &&
    "toDate" in val &&
    typeof (val as { toDate: () => Date }).toDate === "function"
  ) {
    return (val as { toDate: () => Date }).toDate().toISOString();
  }
  const d = parseEntitlementDate(val);
  return d ? d.toISOString() : null;
}

function buildSuggestedRoutes(params: {
  intent: CandidateAiIntent;
  hasAccess: boolean;
}): CandidateAiSuggestedRoute[] {
  const { intent, hasAccess } = params;
  switch (intent) {
    case "job_search":
    case "job_recommendation":
      return [
        { label: "Browse All Jobs", path: "/jobs" },
        { label: "Update Job Preferences", path: "/profile" },
      ];
    case "application_assistance":
      return [
        { label: "Open My Applications", path: "/applications" },
        { label: "Browse More Jobs", path: "/jobs" },
      ];
    case "ai_cv_assistance":
      return [
        { label: "Open AI Resume Builder", path: "/profile/resume-builder" },
        { label: "Complete Candidate Profile", path: "/profile" },
      ];
    case "profile_completion":
      return [
        { label: "Complete My Profile", path: "/profile" },
        { label: "Open AI Resume Builder", path: "/profile/resume-builder" },
      ];
    case "subscription_support":
      return [
        { label: hasAccess ? "Manage Platform Fee Plan" : "Upgrade to Premium", path: "/subscription" },
        { label: "Recover Payment in Settings", path: "/settings" },
      ];
    case "career_guidance":
      return [
        { label: "AI Skill Assessments", path: "/assessments" },
        { label: "Career Readiness Roadmap", path: "/career-readiness" },
        ...(hasAccess ? [{ label: "1-on-1 Mentorship", path: "/mentorship" }] : []),
      ];
    case "technical_support":
      return [
        { label: "Account Settings", path: "/settings" },
        { label: "Help & Support FAQ", path: "/support" },
      ];
    default:
      return [
        { label: "Browse Jobs", path: "/jobs" },
        { label: "My Applications", path: "/applications" },
        { label: "AI Resume Builder", path: "/profile/resume-builder" },
      ];
  }
}

/**
 * Deterministic, 100%-data-grounded response generator for all factual intents.
 * Guarantees consistent repeated responses and prevents fabricated jobs, dates, payment IDs,
 * subscription status, CV counts, or percentages.
 */
export function buildAuthoritativeCandidateReply(params: {
  intent: CandidateAiIntent;
  candidateName: string;
  candidateDocExists: boolean;
  profileCompletion: ProfileCompletionSummary;
  candidateSkills: string[];
  candidatePreferredRole: string;
  hasResume: boolean;
  savedCvSummary: SavedCvSummary;
  subscriptionSummary: VerifiedSubscriptionSummary;
  matchedJobs: CandidateAiJobResult[];
  applications: CandidateAiApplicationItem[];
  applicationsByStatus: Record<string, number>;
}): { reply: string; canOfferTicket: boolean } {
  const {
    intent,
    candidateName,
    candidateDocExists,
    profileCompletion,
    candidateSkills,
    candidatePreferredRole,
    hasResume,
    savedCvSummary,
    subscriptionSummary,
    matchedJobs,
    applications,
    applicationsByStatus,
  } = params;

  if (intent === "profile_completion") {
    if (!candidateDocExists || !profileCompletion.profileExists) {
      return { reply: UNVERIFIED_DATA_MESSAGE, canOfferTicket: false };
    }
    const missingText =
      profileCompletion.missingFields.length > 0
        ? `Missing fields to complete (${profileCompletion.missingFields.length}): ${profileCompletion.missingFields.join(", ")}.`
        : "All 15 profile factors are complete!";
    return {
      reply: `Your verified TalentBay profile completion is **${profileCompletion.percentage}%** (**${profileCompletion.filledCount} of ${profileCompletion.totalCount}** sections completed).\n\n${missingText}`,
      canOfferTicket: false,
    };
  }

  if (intent === "job_search") {
    if (matchedJobs.length === 0) {
      return {
        reply:
          "I searched live active TalentBay job listings and did not find an exact match for those criteria right now. Try adjusting your skills, location, or experience filter, or browse all open jobs on **Browse Jobs**.",
        canOfferTicket: false,
      };
    }
    const listText = matchedJobs
      .slice(0, 5)
      .map(
        (j, idx) =>
          `${idx + 1}. **${j.title}** at **${j.companyName}** (${j.location} • ${j.employmentType} • ${j.experienceLabel}) — ${j.reason}`
      )
      .join("\n");
    return {
      reply: `Here are active TalentBay jobs matching your search:\n\n${listText}\n\nClick **View Job** on any listing below to inspect details and apply directly.`,
      canOfferTicket: false,
    };
  }

  if (intent === "job_recommendation") {
    if (!candidateDocExists) {
      return { reply: UNVERIFIED_DATA_MESSAGE, canOfferTicket: false };
    }
    if (candidateSkills.length === 0 && !candidatePreferredRole.trim()) {
      return {
        reply:
          "I couldn't find skills or a preferred job role on your verified profile yet, so I haven't listed unrelated jobs. Add your skills and preferred role in **My Profile** to unlock personalized job recommendations.",
        canOfferTicket: false,
      };
    }
    if (matchedJobs.length === 0) {
      return {
        reply: `I checked active TalentBay openings against your verified profile (${candidateSkills.join(", ") || candidatePreferredRole}) and found no current jobs matching your skills or target role. Keep your skills updated in **My Profile** or check **Browse Jobs** for newly posted openings.`,
        canOfferTicket: false,
      };
    }
    const listText = matchedJobs
      .slice(0, 5)
      .map(
        (j, idx) =>
          `${idx + 1}. **${j.title}** at **${j.companyName}** (${j.matchScore}% match • ${j.location}) — ${j.reason}`
      )
      .join("\n");
    return {
      reply: `Based on your verified profile (${candidateSkills.slice(0, 6).join(", ") || candidatePreferredRole}), here are your matching TalentBay job recommendations:\n\n${listText}`,
      canOfferTicket: false,
    };
  }

  if (intent === "application_assistance") {
    if (!candidateDocExists) {
      return { reply: UNVERIFIED_DATA_MESSAGE, canOfferTicket: false };
    }
    if (applications.length === 0) {
      return {
        reply:
          "You currently have **0** submitted job applications in your account.\n\nApplying on TalentBay is completely free with unlimited job applications. Open **Browse Jobs** whenever you're ready to apply.",
        canOfferTicket: false,
      };
    }
    const statusSummary = Object.entries(applicationsByStatus)
      .map(([k, v]) => `${k}: ${v}`)
      .join(", ");
    const latestLines = applications
      .slice(0, 6)
      .map((a, i) => `${i + 1}. **${a.jobTitle}** (${a.companyName}) — Status: **${a.status}**`)
      .join("\n");
    return {
      reply: `You currently have **${applications.length}** submitted application(s) (${statusSummary}).\n\n**Verified Applications:**\n${latestLines}\n\nNote: When a recruiter moves your application to Shortlisted or Interviewing, direct encrypted messages become available under **Messages**.`,
      canOfferTicket: false,
    };
  }

  if (intent === "ai_cv_assistance") {
    if (!candidateDocExists) {
      return { reply: UNVERIFIED_DATA_MESSAGE, canOfferTicket: false };
    }
    const savedDetail =
      savedCvSummary.count > 0 && savedCvSummary.latestTitle
        ? ` (${savedCvSummary.count} saved — latest: **${savedCvSummary.latestTitle}**${savedCvSummary.latestUpdatedAt ? `, updated ${savedCvSummary.latestUpdatedAt.slice(0, 10)}` : ""})`
        : "";
    return {
      reply: `Your verified profile completion is **${profileCompletion.percentage}%** (${profileCompletion.filledCount}/${profileCompletion.totalCount} sections), you currently have **${savedCvSummary.count}** saved AI CV(s)${savedDetail}, and ${hasResume ? "an uploaded resume document is on file" : "no uploaded PDF resume is currently attached"}.\n\n• **Generate & Edit:** Open **AI Resume Builder** (/profile/resume-builder) to generate an ATS-friendly CV strictly from your verified profile details.\n• **Free Plan:** Allows generating and previewing ATS CVs with a TalentBay watermark.\n• **Premium Plan (${subscriptionSummary.hasActivePaidPremium ? "Active" : "Not Active"}):** Unlocks clean unwatermarked PDF downloads and saving multiple AI CVs to your profile.`,
      canOfferTicket: false,
    };
  }

  if (intent === "subscription_support") {
    if (!candidateDocExists || subscriptionSummary.hasInconsistentClaim) {
      return {
        reply: `${UNVERIFIED_DATA_MESSAGE}\n\n**Available Candidate Platform Fee Plans:**\n${CANDIDATE_SUBSCRIPTION_PLANS.map(
          (p) => `• **${p.name}**: ₹${p.price} (${p.durationDays} Days)`
        ).join("\n")}`,
        canOfferTicket: true,
      };
    }

    const expiryLine = subscriptionSummary.expiresAtIso
      ? ` (Expires: ${subscriptionSummary.expiresAtIso.slice(0, 10)})`
      : "";
    const statusLine = subscriptionSummary.hasActivePaidPremium
      ? `Active Paid Premium (${subscriptionSummary.subscriptionPlanId || subscriptionSummary.subscriptionStatus})${expiryLine}`
      : `Inactive / Free (${subscriptionSummary.subscriptionStatus}${expiryLine})`;

    let paymentNote = "";
    if (subscriptionSummary.latestPayments.length > 0) {
      const latest = subscriptionSummary.latestPayments[0];
      paymentNote = `\n**Latest Verified Payment Record:** \`${latest.paymentId}\` (${latest.planId || "plan"}, status: ${latest.status}${latest.verifiedAt ? `, ${latest.verifiedAt.slice(0, 10)}` : ""}).`;
      if (subscriptionSummary.hasSuccessfulPaymentWithoutEntitlement) {
        paymentNote +=
          "\nNote: A payment record exists, but your **active Premium entitlement could not be confirmed as active** (it may be expired or still pending synchronization). Use **Settings → Recover Payment** or contact support.";
      }
    } else {
      paymentNote = "\n**Verified Payment History:** No verified payment receipts found on your account.";
    }

    const plansLines = CANDIDATE_SUBSCRIPTION_PLANS.map(
      (p) => `• **${p.name}**: ₹${p.price} (${p.durationDays} Days) — ${p.description}`
    ).join("\n");

    return {
      reply: `**Authoritative Subscription Status:** ${statusLine}${paymentNote}\n\n**Available Candidate Platform Fee Plans:**\n${plansLines}\n\nNever share passwords, OTPs, or card details here. For debited payments without activation, use **Settings → Recover Payment** with your \`pay_...\` ID.`,
      canOfferTicket: !subscriptionSummary.hasActivePaidPremium,
    };
  }

  if (intent === "career_guidance") {
    const accessLine = subscriptionSummary.hasActivePaidPremium
      ? "Your **Paid Premium** access is verified active, so **AI Skill Assessments**, **Career Readiness**, and **1-on-1 Mentorship** are unlocked."
      : "**AI Skill Assessments**, **Career Readiness**, and **1-on-1 Mentorship** require an active paid Premium plan.";
    return {
      reply: `Here is how to strengthen your career readiness based on your verified profile (${candidateSkills.slice(0, 5).join(", ") || "no skills listed yet"}):\n\n1. Compare target job requirements against your listed skills in **My Profile**.\n2. Take **AI Skill Assessments** to earn verified skill badges.\n3. Use **Career Readiness** for role-aligned preparation steps and interview practice.\n\n${accessLine}`,
      canOfferTicket: false,
    };
  }

  if (intent === "technical_support") {
    return {
      reply:
        "I can help troubleshoot Registration & Login, Email/Phone OTP Verification, Profile Completion, AI Resume/CV Generation, Job Search & Applications, Chat & Notifications, Mentorship, AI Assessments, and Razorpay Subscription/Payment issues.\n\nPlease use the **Report an Issue** form below to submit your Issue Type and detailed Issue Description to our support team.",
      canOfferTicket: true,
    };
  }

  return {
    reply: candidateDocExists
      ? `Hi ${candidateName}! I'm connected to your verified TalentBay account (**${profileCompletion.percentage}%** profile complete, **${applications.length}** application(s), **${subscriptionSummary.hasActivePaidPremium ? "Paid Premium Active" : "Free Plan"}**).\n\nAsk me to search jobs by skill/location, recommend jobs for your profile, check application status, explain AI CV & subscription plans, or report an issue.`
      : UNVERIFIED_DATA_MESSAGE,
    canOfferTicket: false,
  };
}

function parseExplicitExperienceYears(data: Record<string, unknown>): number | null {
  const raw = data.totalExperienceYears ?? data.experienceYears;
  if (typeof raw === "number" && Number.isFinite(raw) && raw >= 0) {
    return Math.round(raw * 10) / 10;
  }
  if (typeof raw === "string" && raw.trim()) {
    const parsed = Number(raw);
    if (Number.isFinite(parsed) && parsed >= 0) {
      return Math.round(parsed * 10) / 10;
    }
  }
  return null;
}

const AUTHORITATIVE_DATA_INTENTS = new Set<CandidateAiIntent>([
  "job_search",
  "job_recommendation",
  "application_assistance",
  "ai_cv_assistance",
  "subscription_support",
  "profile_completion",
]);

/**
 * Callable Function: candidateAiAssistant (us-central1)
 */
export const candidateAiAssistant = onCall(
  {
    region: "us-central1",
    cors: true,
    secrets: ["GEMINI_API_KEY"],
    timeoutSeconds: 60,
  },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError(
        "unauthenticated",
        "You must be signed in as a Candidate to use TalentBay AI Assistant."
      );
    }

    const db = admin.firestore();
    const { candidateData, candidateDocExists } = await verifyCandidateActor(db, uid);

    const payload = (request.data || {}) as CandidateAiRequestData;
    const message = String(payload.message || "").trim();
    if (!message) {
      throw new HttpsError("invalid-argument", "Message cannot be empty.");
    }
    if (message.length > 1500) {
      throw new HttpsError("invalid-argument", "Message is too long (maximum 1500 characters).");
    }

    const history = Array.isArray(payload.history)
      ? payload.history
          .slice(-8)
          .map((h) => ({
            role: h?.role === "assistant" ? "assistant" : "user",
            text: String(h?.text || "").trim().slice(0, 800),
          }))
          .filter((h) => h.text.length > 0)
      : [];

    const intent = detectCandidateIntent(message);
    const criteria = parseCandidateJobSearchCriteria(message);

    // 1. Authenticated Candidate Self Context (never reads other candidates)
    const firstName = String(candidateData.firstName || "").trim();
    const lastName = String(candidateData.lastName || "").trim();
    const candidateName = [firstName, lastName].filter(Boolean).join(" ") || "Candidate";
    const candidateSkills = extractCandidateSkills(candidateData);
    const candidateExperienceYears = parseExplicitExperienceYears(candidateData);
    const jobPref = (candidateData.jobPreference as Record<string, unknown> | undefined) || {};
    const currentLoc = (candidateData.currentLocation as Record<string, unknown> | undefined) || {};
    const profileCompletion = computeAuthoritativeProfileCompletion(candidateData, candidateDocExists);

    const [appsSnap, savedCvsSnap, assessmentsSnap, paymentsSnap] = await Promise.all([
      db.collection("job_applications").where("candidateId", "==", uid).limit(200).get(),
      db.collection("candidates").doc(uid).collection("generated_cvs").limit(25).get(),
      db.collection("assessmentResults").where("candidateId", "==", uid).limit(50).get(),
      db.collection("candidates").doc(uid).collection("payments").limit(20).get(),
    ]);

    const savedCvSummary = resolveVerifiedSavedCvs({
      candidateData,
      subcollectionDocs: savedCvsSnap.docs.map((d) => ({
        id: d.id,
        data: d.data() as Record<string, unknown>,
      })),
    });

    const paymentReceipts: VerifiedPaymentReceipt[] = paymentsSnap.docs.map((p) => {
      const pd = p.data();
      return {
        paymentId: String(pd.paymentId || p.id),
        planId: String(pd.planId || ""),
        status: String(pd.status || ""),
        amount: Number(pd.amount || 0),
        verifiedAt: formatDateIso(pd.verifiedAt || pd.createdAt),
      };
    });

    const subscriptionSummary = buildVerifiedSubscriptionSummary({
      candidateData,
      paymentReceipts,
    });

    // Enrich missing company names on applications
    const rawAppCompanyIds = Array.from(
      new Set(
        appsSnap.docs
          .filter((d) => !d.data().companyName && typeof d.data().companyId === "string" && d.data().companyId.trim())
          .map((d) => String(d.data().companyId).trim())
      )
    ).slice(0, 25);

    const appCompanyNames = new Map<string, string>();
    if (rawAppCompanyIds.length > 0) {
      const compSnaps = await db.getAll(...rawAppCompanyIds.map((id) => db.collection("companies").doc(id)));
      compSnaps.forEach((snap) => {
        if (snap.exists) {
          const cd = snap.data() || {};
          const prof = (cd.profile as Record<string, unknown> | undefined) || {};
          const name = String(prof.companyName || cd.companyName || "").trim();
          if (name) appCompanyNames.set(snap.id, name);
        }
      });
    }

    const applicationsByStatus: Record<string, number> = {};
    const applications: CandidateAiApplicationItem[] = appsSnap.docs
      .map((d) => {
        const ad = d.data();
        const st = String(ad.applicationStatus || "applied");
        applicationsByStatus[st] = (applicationsByStatus[st] || 0) + 1;
        const compId = String(ad.companyId || "").trim();
        const companyName =
          String(ad.companyName || "").trim() ||
          (compId && appCompanyNames.get(compId)) ||
          "Employer";
        return {
          applicationId: d.id,
          jobId: String(ad.jobId || ""),
          jobTitle: String(ad.jobTitle || "Job Role"),
          companyName,
          status: st,
          appliedAt: formatDateIso(ad.appliedAt),
          jobPath: ad.jobId ? `/jobs/${String(ad.jobId)}` : "/applications",
        };
      })
      .sort((a, b) => (b.appliedAt || "").localeCompare(a.appliedAt || ""));

    // 2. Fetch live active jobs ONLY for job_search or job_recommendation (prevents mixing jobs into unrelated intents)
    let matchedJobs: CandidateAiJobResult[] = [];
    if (intent === "job_search" || intent === "job_recommendation") {
      // Single-field equality query requires zero composite indexes (matches jobService.getJobs)
      const jobsSnap = await db.collection("jobs").where("status", "==", "active").limit(250).get();
      const jobDocs: Array<{ id: string; data: Record<string, unknown> }> = jobsSnap.docs.map(
        (jd) => ({ id: jd.id, data: jd.data() as Record<string, unknown> })
      );

      const companyIds = Array.from(
        new Set(
          jobDocs
            .filter((j) => !j.data.companyName && typeof j.data.companyId === "string" && j.data.companyId.trim())
            .map((j) => String(j.data.companyId).trim())
        )
      ).slice(0, 50);

      const companyNamesById = new Map<string, string>();
      if (companyIds.length > 0) {
        const compRefs = companyIds.map((id) => db.collection("companies").doc(id));
        const compSnaps = await db.getAll(...compRefs);
        compSnaps.forEach((snap) => {
          if (snap.exists) {
            const cd = snap.data() || {};
            const prof = (cd.profile as Record<string, unknown> | undefined) || {};
            const name = String(prof.companyName || cd.companyName || "").trim();
            if (name) companyNamesById.set(snap.id, name);
          }
        });
      }

      matchedJobs = matchJobsForCandidateAi({
        jobDocs,
        companyNamesById,
        candidateSkills,
        candidateExperienceYears,
        candidatePreferredRole: String(jobPref.role || candidateData.designation || ""),
        candidatePreferredLocations: Array.isArray(jobPref.preferredLocations)
          ? jobPref.preferredLocations.filter((x): x is string => typeof x === "string")
          : [],
        candidatePreferredWorkMode: String(jobPref.workMode || ""),
        candidateCity: String(currentLoc.city || ""),
        candidateState: String(currentLoc.state || ""),
        criteria,
        mode: intent === "job_recommendation" ? "recommend" : "search",
        limit: 5,
      });
    }

    // 3. Authoritative deterministic reply for factual account/data intents; grounded Gemini for general/career/support
    const deterministic = buildAuthoritativeCandidateReply({
      intent,
      candidateName,
      candidateDocExists,
      profileCompletion,
      candidateSkills,
      candidatePreferredRole: String(jobPref.role || candidateData.designation || ""),
      hasResume: Boolean(candidateData.resumeUrl),
      savedCvSummary,
      subscriptionSummary,
      matchedJobs,
      applications,
      applicationsByStatus,
    });

    let finalReply = deterministic.reply;
    const canOfferTicket = deterministic.canOfferTicket;

    if (!AUTHORITATIVE_DATA_INTENTS.has(intent) && candidateDocExists) {
      const apiKey = (process.env.GEMINI_API_KEY || "").trim();
      const candidateModels = getAssistantModels(process.env.GEMINI_MODEL);

      if (apiKey) {
        const groundedContext = {
          candidate: {
            candidateName,
            headline: String(candidateData.designation || candidateData.bio || ""),
            skills: candidateSkills.slice(0, 20),
            profileCompletionPercentage: profileCompletion.percentage,
            missingProfileFields: profileCompletion.missingFields,
            savedCvsCount: savedCvSummary.count,
            openToMentorship: Boolean(candidateData.openToMentorship),
          },
          subscription: {
            hasActivePaidPremium: subscriptionSummary.hasActivePaidPremium,
            subscriptionStatus: subscriptionSummary.subscriptionStatus,
            subscriptionPlanId: subscriptionSummary.subscriptionPlanId,
            expiryDate: subscriptionSummary.expiresAtIso,
          },
          assessments: {
            completedAssessmentsCount: assessmentsSnap.size,
            hasAccess: subscriptionSummary.hasActivePaidPremium,
          },
          applicationsTotal: applications.length,
        };

        const systemInstruction = `You are TalentBay AI Assistant, the helpful career and technical support assistant for the TalentBay Candidate Website.
STRICT RULES:
1. Base every factual claim strictly on the VERIFIED DATABASE CONTEXT JSON below. NEVER invent job listings, company names, payment IDs, expiry dates, CV counts, profile percentages, application counts, or candidate skills.
2. If specific account data is missing or unverified, say verbatim: "${UNVERIFIED_DATA_MESSAGE}"
3. Never list random job openings when answering career guidance, troubleshooting, or general questions.
4. Never ask for passwords, OTPs, card numbers, CVV, UPI PINs, or private credentials.
5. Respect Premium access restrictions (Assessments, Career Readiness, Mentorship, clean AI CV downloads require Active Paid Premium).
6. Keep responses clear, complete, and never cut off mid-sentence.

VERIFIED DATABASE CONTEXT:
${JSON.stringify(groundedContext)}`;

        const contents = [
          ...history.map((h) => ({
            role: h.role === "assistant" ? "model" : "user",
            parts: [{ text: h.text }],
          })),
          { role: "user", parts: [{ text: message }] },
        ];

        for (const modelName of candidateModels) {
          const controller = new AbortController();
          const timeoutId = setTimeout(() => controller.abort(), 12000);
          try {
            const response = await fetch(
              `https://generativelanguage.googleapis.com/v1beta/models/${modelName}:generateContent?key=${apiKey}`,
              {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                signal: controller.signal,
                body: JSON.stringify({
                  systemInstruction: { parts: [{ text: systemInstruction }] },
                  contents,
                  generationConfig: {
                    temperature: 0.1,
                    maxOutputTokens: 1200,
                  },
                }),
              }
            );
            clearTimeout(timeoutId);

            if (response.ok) {
              const data: any = await response.json();
              const finishReason = data?.candidates?.[0]?.finishReason;
              const text = data?.candidates?.[0]?.content?.parts?.[0]?.text;
              if (
                typeof text === "string" &&
                text.trim().length > 0 &&
                finishReason !== "MAX_TOKENS"
              ) {
                finalReply = text.trim();
                break;
              }
            } else {
              console.warn(
                `[candidateAiAssistant] Model ${modelName} returned HTTP ${response.status}`
              );
            }
          } catch (err) {
            clearTimeout(timeoutId);
            console.warn(`[candidateAiAssistant] Model ${modelName} error:`, err);
          }
        }
      }
    }

    return {
      reply: finalReply,
      intent,
      jobs: matchedJobs,
      applications:
        intent === "application_assistance" ? applications.slice(0, 6) : undefined,
      suggestedRoutes: buildSuggestedRoutes({
        intent,
        hasAccess: subscriptionSummary.hasActivePaidPremium,
      }),
      hasAccess: subscriptionSummary.hasActivePaidPremium,
      canOfferTicket,
    };
  }
);

/**
 * Callable Function: createCandidateSupportTicket (us-central1)
 * Validates Issue Type and Issue Description and writes to shared /support_tickets
 * preserving compatibility with Admin Support Dashboard & ticket reply history.
 */
export const createCandidateSupportTicket = onCall(
  {
    region: "us-central1",
    cors: true,
  },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError(
        "unauthenticated",
        "You must be signed in to submit a support ticket."
      );
    }

    const db = admin.firestore();
    const { candidateData } = await verifyCandidateActor(db, uid);

    const data = request.data || {};
    const issueCategory = String(data.issueCategory || "").trim().slice(0, 80);
    if (!issueCategory) {
      throw new HttpsError("invalid-argument", "Issue type / category is required.");
    }

    const description = String(data.description ?? "").trim().slice(0, 2000);
    const rawSummary = String(data.conversationSummary || "").trim().slice(0, 3000);
    const effectiveDescription = description || rawSummary;
    if (!effectiveDescription) {
      throw new HttpsError(
        "invalid-argument",
        "Issue description is required to create a support ticket."
      );
    }

    const storedConversationSummary =
      rawSummary && description && rawSummary !== description
        ? `${description}\n\n${rawSummary}`.slice(0, 3000)
        : effectiveDescription;

    const now = new Date();
    const datePart = now.toISOString().slice(0, 10).replace(/-/g, "");
    const randPart = Math.random().toString(36).substring(2, 8).toUpperCase();
    const ticketRef = `TB-SUP-${datePart}-${randPart}`;

    const candidateName = [candidateData.firstName, candidateData.lastName]
      .filter((x): x is string => typeof x === "string" && x.trim().length > 0)
      .join(" ")
      .trim();

    const docRef = db.collection("support_tickets").doc();
    await docRef.set({
      ticketId: docRef.id,
      ticketRef,
      uid,
      role: "candidate",
      candidateName: candidateName || null,
      platform: "candidate_web",
      issueCategory,
      category: issueCategory,
      subject: issueCategory,
      description: effectiveDescription,
      conversationSummary: storedConversationSummary,
      status: "open",
      replies: [],
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    return {
      ticketId: docRef.id,
      ticketRef,
      status: "open",
      issueCategory,
      description: effectiveDescription,
      role: "candidate",
      platform: "candidate_web",
      createdAt: now.toISOString(),
    };
  }
);

/**
 * Callable Function: getCandidateSupportTickets (us-central1)
 * Returns support tickets belonging strictly to the authenticated candidate UID.
 */
export const getCandidateSupportTickets = onCall(
  {
    region: "us-central1",
    cors: true,
  },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError(
        "unauthenticated",
        "You must be signed in to view your support tickets."
      );
    }

    const db = admin.firestore();
    await verifyCandidateActor(db, uid);

    const snap = await db
      .collection("support_tickets")
      .where("uid", "==", uid)
      .limit(20)
      .get();

    const tickets = snap.docs
      .map((d) => {
        const td = d.data();
        const createdIso = formatDateIso(td.createdAt);
        return {
          ticketId: d.id,
          ticketRef: String(td.ticketRef || d.id),
          issueCategory: String(td.issueCategory || td.category || "General"),
          description: String(td.description || ""),
          conversationSummary: String(td.conversationSummary || td.description || ""),
          status: String(td.status || "open"),
          platform: String(td.platform || "candidate_web"),
          replies: Array.isArray(td.replies)
            ? td.replies
                .filter((r): r is Record<string, unknown> => typeof r === "object" && r !== null)
                .map((r, idx) => ({
                  replyId: String(r.replyId || `reply_${idx}`),
                  senderRole: String(r.senderRole || "support"),
                  senderName: String(r.senderName || "TalentBay Support"),
                  message: String(r.message || ""),
                  createdAt: typeof r.createdAt === "string" ? r.createdAt : null,
                }))
            : [],
          createdAt: createdIso,
        };
      })
      .sort((a, b) => (b.createdAt || "").localeCompare(a.createdAt || ""));

    return { tickets };
  }
);
