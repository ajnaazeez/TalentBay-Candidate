import * as admin from "firebase-admin";
import * as crypto from "crypto";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import {
  verifyCandidateEntitlement,
  parseEntitlementDate,
  EntitlementResult,
} from "./entitlement";

export const AI_ASSISTANT_COLLECTIONS = {
  THREADS: "ai_assistant_threads",
  MESSAGES: "messages",
  SUPPORT_TICKETS: "support_tickets",
  CANDIDATES: "candidates",
  USERS: "users",
  JOBS: "jobs",
  COMPANIES: "companies",
  JOB_APPLICATIONS: "job_applications",
  ASSESSMENT_RESULTS: "assessmentResults",
  MENTOR_REQUESTS: "mentor_requests",
} as const;

export const AI_ASSISTANT_WELCOME_MESSAGE =
  "Hi! I'm your TalentBay AI Assistant. How can I help with your career today?";

export interface CandidatePlanCatalogItem {
  id: string;
  name: string;
  priceInr: number;
  durationDays: number;
  offer: string | null;
}

export const CANDIDATE_PLAN_CATALOG: readonly CandidatePlanCatalogItem[] = [
  {
    id: "1_month",
    name: "1 Month",
    priceInr: 399,
    durationDays: 30,
    offer: null,
  },
  {
    id: "3_months",
    name: "3 Months",
    priceInr: 569,
    durationDays: 90,
    offer: "5% OFF",
  },
  {
    id: "6_months",
    name: "6 Months",
    priceInr: 1079,
    durationDays: 180,
    offer: "10% OFF",
  },
];

export const APPLE_IOS_PLAN_CATALOG: readonly CandidatePlanCatalogItem[] = [
  {
    id: "1_month",
    name: "1 Month",
    priceInr: 399,
    durationDays: 30,
    offer: null,
  },
  {
    id: "3_months",
    name: "3 Months",
    priceInr: 599,
    durationDays: 90,
    offer: "5% OFF",
  },
  {
    id: "6_months",
    name: "6 Months",
    priceInr: 999,
    durationDays: 180,
    offer: "10% OFF",
  },
];

export type AssistantIntent =
  | "job_discovery"
  | "recommendations"
  | "application_tracking"
  | "ai_cv_help"
  | "career_guidance"
  | "subscription_help"
  | "technical_support"
  | "general";

export interface StandardizedIssueType {
  key: string;
  label: string;
}

export const STANDARD_ISSUE_TYPES: readonly StandardizedIssueType[] = [
  { key: "login_authentication", label: "Login / Authentication" },
  { key: "profile", label: "Profile" },
  { key: "job_search_recommendations", label: "Job Search / Recommendations" },
  { key: "job_application", label: "Job Application" },
  { key: "ai_assistant", label: "AI Assistant" },
  { key: "ai_cv", label: "AI CV" },
  { key: "subscription_payment", label: "Subscription / Payment" },
  { key: "ai_skill_assessment", label: "AI Skill Assessment" },
  { key: "mentorship", label: "Mentorship" },
  { key: "chat_messaging", label: "Chat / Messaging" },
  { key: "technical_app_error", label: "Technical / App Error" },
  { key: "other", label: "Other" },
];

const LEGACY_CATEGORY_TO_KEY: Record<string, string> = {
  login_registration: "login_authentication",
  otp_verification: "login_authentication",
  profile_editing: "profile",
  cv_generation: "ai_cv",
  job_applications: "job_application",
  chat_notifications: "chat_messaging",
  ai_assessment: "ai_skill_assessment",
  career_readiness: "ai_skill_assessment",
  technical_issue: "technical_app_error",
};

export const ALLOWED_TICKET_CATEGORIES: ReadonlySet<string> = new Set([
  ...STANDARD_ISSUE_TYPES.map((t) => t.key),
  ...Object.keys(LEGACY_CATEGORY_TO_KEY),
]);

export function resolveStandardIssueType(rawInput: unknown): StandardizedIssueType | null {
  const cleaned = normalizeString(rawInput, 100);
  if (!cleaned) return null;
  const lower = cleaned.toLowerCase();

  for (const item of STANDARD_ISSUE_TYPES) {
    if (item.key === lower || item.label.toLowerCase() === lower) {
      return item;
    }
  }

  const mappedKey = LEGACY_CATEGORY_TO_KEY[lower];
  if (mappedKey) {
    return STANDARD_ISSUE_TYPES.find((t) => t.key === mappedKey) || null;
  }
  return null;
}

export interface AssistantJobCard {
  jobId: string;
  title: string;
  companyName: string;
  location: string;
  employmentType: string;
  workMode: string;
  experienceRange: string;
  salarySummary: string;
  skills: string[];
  matchReasons: string[];
}

export interface AssistantApplicationSummary {
  applicationId: string;
  jobId: string;
  jobTitle: string;
  companyName: string;
  status: string;
  appliedAt: string | null;
}

export interface AssistantActionLink {
  type:
    | "route"
    | "subscription"
    | "activity_tab"
    | "create_ticket"
    | "my_tickets"
    | "job_details";
  label: string;
  route?: string;
  jobId?: string;
}

export interface AssistantMessageRecord {
  messageId: string;
  sender: "user" | "assistant";
  text: string;
  intent: AssistantIntent;
  createdAt: string;
  jobs: AssistantJobCard[];
  applications: AssistantApplicationSummary[];
  actions: AssistantActionLink[];
  suggestResolutionCheck: boolean;
  suggestedTicketCategory?: string;
}

export interface SupportTicketReply {
  replyId: string;
  senderRole: "support" | "candidate";
  senderName: string;
  message: string;
  createdAt: string;
}

export interface SupportTicketRecord {
  ticketId: string;
  ticketRef: string;
  uid: string;
  role: "candidate";
  candidateName: string | null;
  platform: string;
  issueCategory: string;
  category: string;
  subject: string;
  description: string;
  conversationSummary: string;
  status: "open" | "in_progress" | "resolved" | "closed";
  replies: SupportTicketReply[];
  createdAt: string;
  updatedAt: string;
}

export interface JobSearchFilters {
  keywords: string[];
  locations: string[];
  employmentTypes: string[];
  workModes: string[];
  minSalary?: number;
  maxExperienceYears?: number;
}

export interface AuthoritativeProfileCompletion {
  percentage: number;
  filledCount: number;
  totalCount: number;
  missingFields: string[];
  profileExists: boolean;
}

export interface VerifiedSavedCvSummary {
  count: number;
  latestTitle: string | null;
  latestUpdatedAt: string | null;
}

export interface CandidateAssessmentSummary {
  totalCompleted: number;
  recentResults: Array<{
    skill: string;
    score: number;
    difficulty: string;
    completedAt: string | null;
  }>;
}

export interface CandidateMentorshipSummary {
  openToMentorship: boolean;
  guidanceAreas: string[];
  requestsCount: number;
  acceptedRequestsCount: number;
}

export interface VerifiedPaymentRecord {
  paymentId: string;
  planId: string;
  status: string;
  amount: number;
  verifiedAt: string | null;
}

export interface VerifiedSubscriptionSnapshot {
  hasActivePaidPremium: boolean;
  reason: EntitlementResult["reason"];
  subscriptionStatus: string;
  subscriptionPlanId: string | null;
  expiresAtIso: string | null;
  hasInconsistentClaim: boolean;
  hasUnappliedSuccessfulPayment: boolean;
  latestPayments: VerifiedPaymentRecord[];
}

const MAX_MESSAGE_LENGTH = 1500;
const MAX_HISTORY_LIMIT = 50;
const MAX_TICKET_TEXT_LENGTH = 2000;
const MAX_TICKET_SUMMARY_LENGTH = 3000;

function getAssistantModels(envOverride?: string | null): string[] {
  return [
    envOverride,
    "gemini-2.5-flash-lite",
    "gemini-flash-latest",
    "gemini-2.0-flash",
  ].filter(
    (m, i, self): m is string =>
      Boolean(m && m.trim().length > 0 && self.indexOf(m) === i)
  );
}

function normalizeString(val: unknown, maxLen = 200): string {
  if (typeof val !== "string") return "";
  return val.trim().slice(0, maxLen);
}

function toIsoOrNull(val: unknown): string | null {
  if (!val) return null;
  if (typeof val === "string") {
    const parsed = new Date(val);
    return isNaN(parsed.getTime()) ? null : parsed.toISOString();
  }
  if (val && typeof val === "object" && !Array.isArray(val)) {
    const obj = val as Record<string, unknown>;
    if (typeof obj.toDate === "function") {
      const d = (obj.toDate as () => Date)();
      return d instanceof Date && !isNaN(d.getTime()) ? d.toISOString() : null;
    }
    const sec =
      typeof obj._seconds === "number"
        ? obj._seconds
        : typeof obj.seconds === "number"
        ? obj.seconds
        : null;
    if (sec !== null && Number.isFinite(sec)) {
      return new Date(sec * 1000).toISOString();
    }
  }
  const parsed = parseEntitlementDate(val);
  return parsed ? parsed.toISOString() : null;
}

export function extractMobileCandidateSkills(candidateData: Record<string, any>): string[] {
  const skills: string[] = [];
  const rawSkills = Array.isArray(candidateData.skills) ? candidateData.skills : [];
  for (const item of rawSkills) {
    if (typeof item === "string" && item.trim()) {
      skills.push(item.trim());
    } else if (item && typeof item === "object") {
      const name = normalizeString(item.name || item.skill || item.title, 80);
      if (name) skills.push(name);
    }
  }
  return Array.from(new Set(skills));
}

function extractCandidateExperienceYears(candidateData: Record<string, any>): number {
  const workExp = Array.isArray(candidateData.workExperience)
    ? candidateData.workExperience
    : [];
  if (workExp.length === 0) return 0;

  let totalMonths = 0;
  const now = new Date();
  for (const exp of workExp) {
    if (!exp || typeof exp !== "object") continue;
    const start = parseEntitlementDate(exp.startDate) || parseEntitlementDate(exp.from);
    const isCurrent = exp.isCurrent === true || exp.currentlyWorking === true;
    const end = isCurrent
      ? now
      : parseEntitlementDate(exp.endDate) || parseEntitlementDate(exp.to) || now;
    if (start && end && end > start) {
      totalMonths += (end.getTime() - start.getTime()) / (1000 * 60 * 60 * 24 * 30.4375);
    }
  }
  return Math.max(0, Math.round(totalMonths / 12));
}

function extractCandidateEducation(candidateData: Record<string, any>): string[] {
  const edu = Array.isArray(candidateData.education) ? candidateData.education : [];
  const list: string[] = [];
  for (const item of edu) {
    if (!item || typeof item !== "object") continue;
    const degree = normalizeString(item.degree || item.course || item.title, 100);
    const field = normalizeString(item.fieldOfStudy || item.specialization, 100);
    const combined = [degree, field].filter(Boolean).join(" - ");
    if (combined) list.push(combined);
  }
  return list;
}

/**
 * Authoritative 15-factor Profile Completion calculation matching Flutter ProfileCompletionCalculator.
 */
export function computeMobileProfileCompletion(
  candidateData: Record<string, any> | null | undefined,
  profileExists = true
): AuthoritativeProfileCompletion {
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

  const factors = [
    { label: "First Name", ok: isFilled(candidateData.firstName) },
    { label: "Last Name", ok: isFilled(candidateData.lastName) },
    { label: "Phone Number", ok: isFilled(candidateData.phoneNumber) },
    { label: "Profile Photo", ok: isFilled(candidateData.photoUrl) },
    { label: "Date of Birth", ok: Boolean(candidateData.dob) },
    { label: "Gender", ok: isFilled(candidateData.gender) },
    { label: "Current Location", ok: isFilled(loc.city) || isFilled(loc.country) },
    { label: "Nationality", ok: isFilled(candidateData.nationality) },
    { label: "CV Headline", ok: isFilled(candidateData.bio) },
    { label: "About Me", ok: isFilled(candidateData.aboutMe) },
    { label: "Skills", ok: Array.isArray(candidateData.skills) && candidateData.skills.length > 0 },
    {
      label: "Work Experience",
      ok: Array.isArray(candidateData.workExperience) && candidateData.workExperience.length > 0,
    },
    {
      label: "Education",
      ok: Array.isArray(candidateData.education) && candidateData.education.length > 0,
    },
    { label: "Job Preferences", ok: isFilled(jobPref.role) },
    { label: "Resume Document", ok: isFilled(candidateData.resumeUrl) },
  ];

  const totalCount = factors.length;
  const filledCount = factors.filter((f) => f.ok).length;
  const missingFields = factors.filter((f) => !f.ok).map((f) => f.label);

  return {
    percentage: Math.round((filledCount / totalCount) * 100),
    filledCount,
    totalCount,
    missingFields,
    profileExists: true,
  };
}

/**
 * Resolves saved AI CVs across both `candidates/{uid}.latestGeneratedCv`
 * and `candidates/{uid}/generated_cvs/*`, ignoring the `'latest'` alias document.
 */
export function resolveMobileSavedCvs(params: {
  candidateData: Record<string, any>;
  subcollectionDocs: Array<{ id: string; data: Record<string, any> }>;
}): VerifiedSavedCvSummary {
  const uniqueById = new Map<string, { title: string; updatedAt: string | null }>();

  for (const docItem of params.subcollectionDocs) {
    if (docItem.id === "latest") continue;
    const title =
      normalizeString(docItem.data.targetJobRole || docItem.data.title, 120) ||
      "AI Resume";
    const updatedAt = toIsoOrNull(docItem.data.updatedAt || docItem.data.createdAt);
    uniqueById.set(docItem.id, { title, updatedAt });
  }

  const latestCv = params.candidateData.latestGeneratedCv;
  if (latestCv && typeof latestCv === "object" && !Array.isArray(latestCv)) {
    const cvObj = latestCv as Record<string, any>;
    const cvId = normalizeString(cvObj.id, 120) || "latest_root";
    if (!uniqueById.has(cvId)) {
      const title =
        normalizeString(cvObj.targetJobRole || cvObj.title, 120) || "AI Resume";
      const updatedAt = toIsoOrNull(cvObj.updatedAt || cvObj.createdAt);
      uniqueById.set(cvId, { title, updatedAt });
    }
  }

  const entries = Array.from(uniqueById.values()).sort((a, b) =>
    (b.updatedAt || "").localeCompare(a.updatedAt || "")
  );

  return {
    count: entries.length,
    latestTitle: entries[0]?.title || null,
    latestUpdatedAt: entries[0]?.updatedAt || null,
  };
}

/**
 * Verifies authentication and ensures caller belongs to a valid Candidate account.
 */
async function requireAuthenticatedCandidate(
  request: { auth?: { uid: string } | null },
  firestoreDb: FirebaseFirestore.Firestore
): Promise<{ uid: string; candidateExists: boolean; candidateData: Record<string, any> }> {
  if (!request.auth || !request.auth.uid) {
    throw new HttpsError(
      "unauthenticated",
      "You must be signed in to use TalentBay AI Assistant."
    );
  }

  const uid = request.auth.uid;
  const [candidateDoc, userDoc] = await Promise.all([
    firestoreDb.collection(AI_ASSISTANT_COLLECTIONS.CANDIDATES).doc(uid).get(),
    firestoreDb.collection(AI_ASSISTANT_COLLECTIONS.USERS).doc(uid).get(),
  ]);

  const userRole = normalizeString(userDoc.data()?.role, 40).toLowerCase();
  if (userRole && userRole !== "candidate") {
    throw new HttpsError(
      "permission-denied",
      "Only Candidate accounts can access this assistant."
    );
  }
  if (!candidateDoc.exists && userRole !== "candidate") {
    throw new HttpsError(
      "permission-denied",
      "Candidate profile not found or unauthorized."
    );
  }

  return {
    uid,
    candidateExists: candidateDoc.exists,
    candidateData: (candidateDoc.data() || {}) as Record<string, any>,
  };
}

/**
 * Classifies user message intent deterministically using clear keyword rules.
 */
export function classifyAssistantIntent(
  message: string,
  quickActionId?: string | null
): AssistantIntent {
  const action = normalizeString(quickActionId, 60).toLowerCase();
  if (action === "find_jobs") return "job_discovery";
  if (action === "recommended_jobs") return "recommendations";
  if (action === "my_applications" || action === "application_status") {
    return "application_tracking";
  }
  if (action === "ai_cv_help") return "ai_cv_help";
  if (action === "career_guidance") return "career_guidance";
  if (action === "subscription_help") return "subscription_help";
  if (action === "report_issue") return "technical_support";

  const text = message.toLowerCase();
  if (
    /\b(bug|error|crash|not working|fail|failed|issue|problem|support|ticket|stuck|otp|login|cannot log|can't log|freeze|glitch)\b/.test(
      text
    )
  ) {
    return "technical_support";
  }
  if (
    /\b(subscription|premium|plan|pricing|payment|razorpay|apple|restore purchase|refund|upgrade|billing|expiry|expired|expire)\b/.test(
      text
    )
  ) {
    return "subscription_help";
  }
  if (
    /\b(application|applications|applied|shortlisted|interviewing|hired|rejected|status of my|track my)\b/.test(
      text
    )
  ) {
    return "application_tracking";
  }
  if (/\b(cv|resume|ats|watermark|generate cv|download cv|saved cv)\b/.test(text)) {
    return "ai_cv_help";
  }
  if (
    /\b(recommend|recommended|suited for me|match my profile|for my profile|best jobs for me)\b/.test(
      text
    )
  ) {
    return "recommendations";
  }
  if (
    /\b(career|guidance|skill|skills|interview|interviews|interview prep|prepare|roadmap|assessment|readiness|mentor|mentorship)\b/.test(
      text
    ) &&
    !/\b(job|jobs|opening|openings|vacancy|vacancies|hiring)\b/.test(text)
  ) {
    return "career_guidance";
  }
  if (
    /\b(job|jobs|opening|openings|vacancy|vacancies|hiring|developer|engineer|designer|manager|analyst|intern|internship|remote|hybrid|salary|lpa)\b/.test(
      text
    )
  ) {
    return "job_discovery";
  }
  return "general";
}

export function detectSupportCategoryKey(message: string): string {
  const text = message.toLowerCase();
  if (/\b(otp|verification code|sms|phone verify|login|sign in|register|signup|password)\b/.test(text)) {
    return "login_authentication";
  }
  if (/\b(profile|edit profile|experience|education|project|save)\b/.test(text)) {
    return "profile";
  }
  if (/\b(cv|resume|pdf|watermark)\b/.test(text)) {
    return "ai_cv";
  }
  if (/\b(apply|application)\b/.test(text)) {
    return "job_application";
  }
  if (/\b(job|recommend|search)\b/.test(text)) {
    return "job_search_recommendations";
  }
  if (/\b(chat|message|notification|push|unread|block)\b/.test(text)) {
    return "chat_messaging";
  }
  if (/\b(mentor|mentorship)\b/.test(text)) {
    return "mentorship";
  }
  if (/\b(assessment|quiz|score|readiness|roadmap|preparation plan)\b/.test(text)) {
    return "ai_skill_assessment";
  }
  if (/\b(subscription|premium|payment|razorpay|apple|restore|plan)\b/.test(text)) {
    return "subscription_payment";
  }
  if (/\b(assistant|chatbot|bot)\b/.test(text)) {
    return "ai_assistant";
  }
  if (/\b(crash|bug|freeze|slow|loading|error|glitch)\b/.test(text)) {
    return "technical_app_error";
  }
  return "other";
}

const GENERIC_ROLE_WORDS = new Set([
  "senior",
  "sr",
  "junior",
  "jr",
  "lead",
  "principal",
  "staff",
  "associate",
  "trainee",
  "fresher",
  "intern",
  "executive",
  "specialist",
  "coordinator",
  "assistant",
  "manager",
  "developer",
  "engineer",
  "architect",
  "consultant",
  "analyst",
  "designer",
]);

function extractRoleSpecializationTokens(roleText: string): string[] {
  return roleText
    .toLowerCase()
    .replace(/[^a-z0-9+#.\s-]/g, " ")
    .split(/\s+/)
    .map((t) => t.trim())
    .filter((t) => t.length >= 2 && !GENERIC_ROLE_WORDS.has(t));
}

function escapeRegex(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function containsWholeSkillToken(haystackLower: string, skillLower: string): boolean {
  if (!haystackLower || !skillLower) return false;
  if (haystackLower === skillLower) return true;
  const rx = new RegExp(
    `(^|[^a-z0-9+#.])${escapeRegex(skillLower)}($|[^a-z0-9+#.])`,
    "i"
  );
  return rx.test(haystackLower);
}

function doesSkillMatchJobSkill(candidateSkill: string, jobSkillOrTitle: string): boolean {
  const cs = candidateSkill.trim().toLowerCase();
  const js = jobSkillOrTitle.trim().toLowerCase();
  if (!cs || !js) return false;
  if (cs === js) return true;
  // Exact bounded token match prevents "java" from matching "javascript" or "c" matching "css"
  return containsWholeSkillToken(js, cs) || containsWholeSkillToken(cs, js);
}

const STOP_WORDS = new Set([
  "show",
  "me",
  "find",
  "search",
  "looking",
  "for",
  "jobs",
  "job",
  "openings",
  "opening",
  "vacancies",
  "near",
  "in",
  "at",
  "with",
  "and",
  "or",
  "the",
  "a",
  "an",
  "to",
  "please",
  "any",
  "available",
  "get",
  "list",
  "roles",
  "role",
  "positions",
  "position",
  "work",
  "want",
  "need",
  "my",
  "recommended",
  "recommend",
  "open",
  "hiring",
  "active",
  "suitable",
  "based",
  "on",
  "profile",
]);

/**
 * Extracts structured filters from a natural-language job query.
 */
export function parseJobSearchFilters(query: string): JobSearchFilters {
  const lower = query.toLowerCase();
  const employmentTypes: string[] = [];
  const workModes: string[] = [];
  const locations: string[] = [];

  if (/\bfull[\s-]?time\b/.test(lower)) employmentTypes.push("full-time");
  if (/\bpart[\s-]?time\b/.test(lower)) employmentTypes.push("part-time");
  if (/\bcontract\b/.test(lower)) employmentTypes.push("contract");
  if (/\bintern(ship)?\b/.test(lower)) employmentTypes.push("internship");

  if (/\bremote\b/.test(lower)) workModes.push("remote");
  if (/\bhybrid\b/.test(lower)) workModes.push("hybrid");
  if (/\bon[\s-]?site\b|\bonsite\b/.test(lower)) workModes.push("onsite");

  const locRegex =
    /\b(?:in|near|at|around)\s+([a-z][a-z\s]{1,30}?)(?=\s+(?:with|for|paying|above|under|over|remote|hybrid|full|part|contract|salary|experience)|[,.!?]|$)/gi;
  let match: RegExpExecArray | null;
  while ((match = locRegex.exec(lower)) !== null) {
    const loc = match[1].trim();
    if (
      loc.length >= 2 &&
      !["india", "the", "a", "my", "this", "remote", "hybrid"].includes(loc)
    ) {
      locations.push(loc);
    }
  }

  let minSalary: number | undefined;
  const lpaMatch = lower.match(/\b(\d+(?:\.\d+)?)\s*(?:lpa|lakhs?)\b/);
  if (lpaMatch) {
    minSalary = Math.round(parseFloat(lpaMatch[1]) * 100000);
  } else {
    const kMatch = lower.match(/\b(\d+)\s*k\b/);
    if (kMatch) {
      minSalary = parseInt(kMatch[1], 10) * 1000;
    }
  }

  let maxExperienceYears: number | undefined;
  const expMatch = lower.match(/\b(\d+)\+?\s*(?:years?|yrs?)\b/);
  if (expMatch) {
    maxExperienceYears = parseInt(expMatch[1], 10);
  } else if (/\bfresher\b|\bentry[\s-]?level\b/.test(lower)) {
    maxExperienceYears = 1;
  }

  const cleanedTokens = lower
    .replace(/[^a-z0-9+#.\s-]/g, " ")
    .split(/\s+/)
    .map((t) => t.trim())
    .filter((t) => t.length >= 2 && !STOP_WORDS.has(t));

  const excluded = new Set([
    ...employmentTypes,
    ...workModes,
    ...locations.flatMap((l) => l.split(/\s+/)),
  ]);
  const keywords = Array.from(
    new Set(cleanedTokens.filter((t) => !excluded.has(t)))
  ).slice(0, 10);

  return {
    keywords,
    locations,
    employmentTypes,
    workModes,
    minSalary,
    maxExperienceYears,
  };
}

function formatSalarySummary(salary: Record<string, any> | undefined): string {
  if (!salary || typeof salary !== "object") return "Not specified";
  const min = Number(salary.min || 0);
  const max = Number(salary.max || 0);
  const currency = normalizeString(salary.currency, 10) || "INR";
  const type = normalizeString(salary.type, 20) || "CTC";
  if (min <= 0 && max <= 0) return "Not specified";
  const fmt = (v: number) => {
    if (currency === "INR" && v >= 100000) {
      return `${(v / 100000).toFixed(v % 100000 === 0 ? 0 : 1)} LPA`;
    }
    return `${currency} ${v.toLocaleString("en-US")}`;
  };
  if (min > 0 && max > min) {
    return `${fmt(min)} - ${fmt(max)} (${type})`;
  }
  return `${fmt(max || min)} (${type})`;
}

function formatJobLocation(jobData: Record<string, any>): string {
  const locObj = (jobData.jobLocation || {}) as Record<string, any>;
  const city = normalizeString(locObj.city, 80);
  const state = normalizeString(locObj.state, 80);
  const country = normalizeString(locObj.country, 80);
  const arr = Array.isArray(jobData.locations)
    ? jobData.locations.map((x) => normalizeString(x, 80)).filter(Boolean)
    : [];
  const primary = [city, state, country].filter(Boolean).join(", ");
  if (primary) return primary;
  if (arr.length > 0) return arr.join(", ");
  return normalizeString(jobData.workMode, 40) || "Location flexible";
}

function collectJobSkills(jobData: Record<string, any>): string[] {
  const all = [
    ...(Array.isArray(jobData.skillsRequired) ? jobData.skillsRequired : []),
    ...(Array.isArray(jobData.mustHaveSkills) ? jobData.mustHaveSkills : []),
    ...(Array.isArray(jobData.niceToHaveSkills) ? jobData.niceToHaveSkills : []),
    ...(Array.isArray(jobData.skills) ? jobData.skills : []),
  ];
  return Array.from(
    new Set(
      all
        .map((s) => (typeof s === "string" ? s.trim() : ""))
        .filter((s) => s.length > 0)
    )
  );
}

async function resolveCompanyNamesMap(
  firestoreDb: FirebaseFirestore.Firestore,
  companyIds: string[]
): Promise<Map<string, string>> {
  const map = new Map<string, string>();
  const uniqueIds = Array.from(
    new Set(companyIds.map((id) => id.trim()).filter(Boolean))
  ).slice(0, 30);

  await Promise.all(
    uniqueIds.map(async (cid) => {
      try {
        const doc = await firestoreDb
          .collection(AI_ASSISTANT_COLLECTIONS.COMPANIES)
          .doc(cid)
          .get();
        if (doc.exists) {
          const data = doc.data() || {};
          const name =
            normalizeString(data.profile?.companyName, 120) ||
            normalizeString(data.companyName, 120);
          if (name) map.set(cid, name);
        }
      } catch {
        // Non-fatal: falls back to job doc companyName or Hiring Company
      }
    })
  );
  return map;
}

/**
 * Queries strictly active, non-expired, public Firestore jobs matching search filters or candidate profile.
 * Never invents jobs or fake numeric match scores, and never falls back to unrelated industries/roles.
 */
export async function queryMatchingJobs(
  firestoreDb: FirebaseFirestore.Firestore,
  options: {
    mode: "search" | "recommend";
    queryText: string;
    candidateData: Record<string, any>;
    limit?: number;
    nowMs?: number;
  }
): Promise<AssistantJobCard[]> {
  const limit = Math.min(Math.max(options.limit || 5, 1), 8);
  const nowMs = options.nowMs ?? Date.now();
  const snap = await firestoreDb
    .collection(AI_ASSISTANT_COLLECTIONS.JOBS)
    .where("status", "==", "active")
    .limit(80)
    .get();

  if (snap.empty) return [];

  const filters = parseJobSearchFilters(options.queryText);
  const specializedSearchKeywords = filters.keywords.filter(
    (kw) => !GENERIC_ROLE_WORDS.has(kw)
  );
  const searchTerms =
    specializedSearchKeywords.length > 0
      ? specializedSearchKeywords
      : filters.keywords;

  const candidateSkills = extractMobileCandidateSkills(options.candidateData);
  const candidateDesignation = normalizeString(
    options.candidateData.designation,
    100
  );
  const prefRole = normalizeString(
    options.candidateData.jobPreference?.role,
    100
  );
  const roleSpecializations = Array.from(
    new Set([
      ...extractRoleSpecializationTokens(prefRole),
      ...extractRoleSpecializationTokens(candidateDesignation),
    ])
  );
  const prefWorkMode = normalizeString(
    options.candidateData.jobPreference?.workMode,
    40
  ).toLowerCase();
  const prefEmployment = normalizeString(
    options.candidateData.jobPreference?.employmentType,
    40
  ).toLowerCase();
  const prefLocations: string[] = [
    ...(Array.isArray(options.candidateData.jobPreference?.preferredLocations)
      ? options.candidateData.jobPreference.preferredLocations
      : []),
    options.candidateData.currentLocation?.city,
    options.candidateData.currentLocation?.state,
  ]
    .map((l: unknown) => normalizeString(l, 80).toLowerCase())
    .filter(Boolean);
  const candidateExpYears = extractCandidateExperienceYears(options.candidateData);

  const scored: Array<{
    jobId: string;
    data: Record<string, any>;
    score: number;
    reasons: string[];
  }> = [];

  for (const doc of snap.docs) {
    const data = doc.data() || {};
    const status = normalizeString(data.status || "active", 40).toLowerCase();
    const visibility = normalizeString(data.visibility || "public", 40).toLowerCase();
    if (status !== "active" || visibility === "private" || data.isActive === false) {
      continue;
    }

    const expiresIso = toIsoOrNull(data.expiresAt);
    if (expiresIso) {
      const expMs = new Date(expiresIso).getTime();
      if (!Number.isNaN(expMs) && expMs <= nowMs) {
        continue;
      }
    }

    const jobId = normalizeString(data.jobId, 120) || doc.id;
    const title =
      normalizeString(data.roleName, 120) ||
      normalizeString(data.designationName, 120) ||
      "Role";
    const titleLower = title.toLowerCase();
    const descLower = normalizeString(data.jobDescription, 1000).toLowerCase();
    const empTypeLower = normalizeString(data.employmentType, 40).toLowerCase();
    const workModeLower = normalizeString(data.workMode, 40).toLowerCase();
    const locString = formatJobLocation(data);
    const locLower = `${locString} ${workModeLower}`.toLowerCase();
    const skills = collectJobSkills(data);
    const minExp = Number(data.experienceRequired?.minYears || 0);
    const maxExp = Number(data.experienceRequired?.maxYears || 0);
    const salaryMax = Number(data.salary?.max || data.salary?.min || 0);

    const reasons: string[] = [];
    let score = 0;

    if (options.mode === "search") {
      if (
        filters.employmentTypes.length > 0 &&
        !filters.employmentTypes.some((t) => empTypeLower.includes(t))
      ) {
        continue;
      }
      if (
        filters.workModes.length > 0 &&
        !filters.workModes.some((m) => workModeLower.includes(m))
      ) {
        continue;
      }
      if (
        filters.locations.length > 0 &&
        !filters.locations.some((loc) => locLower.includes(loc))
      ) {
        continue;
      }
      if (filters.minSalary && salaryMax > 0 && salaryMax < filters.minSalary) {
        continue;
      }
      if (
        typeof filters.maxExperienceYears === "number" &&
        minExp > filters.maxExperienceYears
      ) {
        continue;
      }

      let matchedKeywords = 0;
      const matchedTermLabels: string[] = [];
      for (const kw of searchTerms) {
        const inTitle = containsWholeSkillToken(titleLower, kw);
        const inSkills = skills.some((s) => doesSkillMatchJobSkill(kw, s));
        const inDesc = containsWholeSkillToken(descLower, kw);
        if (inTitle || inSkills || inDesc) {
          matchedKeywords += 1;
          matchedTermLabels.push(kw);
          score += inTitle ? 5 : inSkills ? 4 : 2;
        }
      }

      if (searchTerms.length > 0 && matchedKeywords === 0) {
        continue;
      }

      if (matchedTermLabels.length > 0) {
        reasons.push(`Matches search: ${matchedTermLabels.slice(0, 3).join(", ")}`);
      }
      if (filters.locations.length > 0) {
        reasons.push(`Located in ${locString}`);
      }
      if (filters.employmentTypes.length > 0 && data.employmentType) {
        reasons.push(`${data.employmentType}`);
      }
      if (filters.workModes.length > 0 && data.workMode) {
        reasons.push(`${data.workMode} work mode`);
      }
      if (reasons.length === 0) {
        reasons.push("Active hiring role on TalentBay");
      }
      score += 1;
    } else {
      // Recommendation mode: require genuine skill or role-specialization alignment
      const matchedSkills = skills.filter((js) =>
        candidateSkills.some((cs) => doesSkillMatchJobSkill(cs, js))
      );
      const roleSpecMatches = roleSpecializations.filter(
        (tok) =>
          containsWholeSkillToken(titleLower, tok) ||
          skills.some((js) => containsWholeSkillToken(js.toLowerCase(), tok))
      );

      if (matchedSkills.length === 0 && roleSpecMatches.length === 0) {
        continue;
      }

      if (matchedSkills.length > 0) {
        score += matchedSkills.length * 6;
        reasons.push(`Matches your skills: ${matchedSkills.slice(0, 3).join(", ")}`);
      }

      if (roleSpecMatches.length > 0) {
        score += roleSpecMatches.length * 5;
        reasons.push(
          `Aligns with your target role (${prefRole || candidateDesignation})`
        );
      }

      if (
        prefLocations.length > 0 &&
        prefLocations.some((pl) => locLower.includes(pl))
      ) {
        score += 2;
        reasons.push(`Matches preferred location (${locString})`);
      }

      if (prefWorkMode && workModeLower === prefWorkMode) {
        score += 2;
        reasons.push(`Matches your ${data.workMode} work preference`);
      }

      if (prefEmployment && empTypeLower === prefEmployment) {
        score += 1;
      }

      if (
        candidateExpYears > 0 &&
        minExp <= candidateExpYears &&
        (maxExp === 0 || candidateExpYears <= maxExp + 2)
      ) {
        score += 2;
        reasons.push(
          `Fits your ~${candidateExpYears} yr${candidateExpYears === 1 ? "" : "s"} of experience`
        );
      }
    }

    scored.push({ jobId, data, score, reasons });
  }

  scored.sort((a, b) => b.score - a.score);
  const top = scored.slice(0, limit);
  const companyMap = await resolveCompanyNamesMap(
    firestoreDb,
    top.map((item) => normalizeString(item.data.companyId, 120))
  );

  return top.map(({ jobId, data, reasons }) => {
    const cid = normalizeString(data.companyId, 120);
    const companyName =
      normalizeString(data.companyName, 120) ||
      companyMap.get(cid) ||
      "Hiring Company";
    const minExp = Number(data.experienceRequired?.minYears || 0);
    const maxExp = Number(data.experienceRequired?.maxYears || 0);
    const experienceRange =
      maxExp > 0
        ? `${minExp}-${maxExp} yrs`
        : minExp > 0
        ? `${minExp}+ yrs`
        : normalizeString(data.experienceLevel, 40) || "Any experience";

    return {
      jobId,
      title:
        normalizeString(data.roleName, 120) ||
        normalizeString(data.designationName, 120) ||
        "Open Position",
      companyName,
      location: formatJobLocation(data),
      employmentType: normalizeString(data.employmentType, 40) || "Full-Time",
      workMode: normalizeString(data.workMode, 40) || "Onsite",
      experienceRange,
      salarySummary: formatSalarySummary(data.salary),
      skills: collectJobSkills(data).slice(0, 6),
      matchReasons: reasons.slice(0, 3),
    };
  });
}

/**
 * Fetches authenticated candidate's own applications from `job_applications`.
 */
export async function queryCandidateApplications(
  firestoreDb: FirebaseFirestore.Firestore,
  uid: string,
  limit = 20
): Promise<{
  totalCount: number;
  byStatus: Record<string, number>;
  recent: AssistantApplicationSummary[];
}> {
  const appsSnap = await firestoreDb
    .collection(AI_ASSISTANT_COLLECTIONS.JOB_APPLICATIONS)
    .where("candidateId", "==", uid)
    .limit(50)
    .get();

  if (appsSnap.empty) {
    return { totalCount: 0, byStatus: {}, recent: [] };
  }

  const byStatus: Record<string, number> = {};
  const apps = appsSnap.docs.map((doc) => {
    const data = doc.data() || {};
    const statusKey = normalizeString(data.applicationStatus, 40).toLowerCase() || "applied";
    byStatus[statusKey] = (byStatus[statusKey] || 0) + 1;
    return {
      id: doc.id,
      data,
    };
  });

  apps.sort((a, b) => {
    const ta = toIsoOrNull(a.data.appliedAt) || "";
    const tb = toIsoOrNull(b.data.appliedAt) || "";
    return tb.localeCompare(ta);
  });

  const limited = apps.slice(0, Math.min(limit, 15));
  const jobIds = Array.from(
    new Set(
      limited
        .map((a) => normalizeString(a.data.jobId, 120))
        .filter(Boolean)
    )
  );

  const jobMap = new Map<string, { title: string; companyId: string; companyName: string }>();
  await Promise.all(
    jobIds.map(async (jid) => {
      try {
        const jDoc = await firestoreDb
          .collection(AI_ASSISTANT_COLLECTIONS.JOBS)
          .doc(jid)
          .get();
        if (jDoc.exists) {
          const jData = jDoc.data() || {};
          jobMap.set(jid, {
            title:
              normalizeString(jData.roleName, 120) ||
              normalizeString(jData.designationName, 120) ||
              "Job Application",
            companyId: normalizeString(jData.companyId, 120),
            companyName: normalizeString(jData.companyName, 120),
          });
        }
      } catch {
        // Ignore single job lookup error
      }
    })
  );

  const companyMap = await resolveCompanyNamesMap(
    firestoreDb,
    Array.from(jobMap.values()).map((v) => v.companyId)
  );

  const recent = limited.map(({ id, data }) => {
    const jobId = normalizeString(data.jobId, 120);
    const jobInfo = jobMap.get(jobId);
    const cid = jobInfo?.companyId || normalizeString(data.companyId, 120);
    const companyName =
      normalizeString(data.companyName, 120) ||
      jobInfo?.companyName ||
      companyMap.get(cid) ||
      "Company";

    return {
      applicationId: normalizeString(data.applicationId, 120) || id,
      jobId,
      jobTitle:
        normalizeString(data.jobTitle, 120) || jobInfo?.title || "Job Role",
      companyName,
      status: normalizeString(data.applicationStatus, 40) || "applied",
      appliedAt: toIsoOrNull(data.appliedAt),
    };
  });

  return {
    totalCount: apps.length,
    byStatus,
    recent,
  };
}

async function queryCandidateAssessments(
  firestoreDb: FirebaseFirestore.Firestore,
  uid: string
): Promise<CandidateAssessmentSummary> {
  try {
    const snap = await firestoreDb
      .collection(AI_ASSISTANT_COLLECTIONS.ASSESSMENT_RESULTS)
      .where("candidateId", "==", uid)
      .limit(20)
      .get();

    if (snap.empty) {
      return { totalCompleted: 0, recentResults: [] };
    }

    const parsed = snap.docs
      .map((doc) => {
        const d = doc.data() || {};
        return {
          skill: normalizeString(d.skill, 80) || "Skill Assessment",
          score: typeof d.score === "number" ? Math.round(d.score) : 0,
          difficulty: normalizeString(d.difficulty, 40) || "standard",
          completedAt: toIsoOrNull(d.completedAt),
        };
      })
      .sort((a, b) => (b.completedAt || "").localeCompare(a.completedAt || ""));

    return {
      totalCompleted: parsed.length,
      recentResults: parsed.slice(0, 6),
    };
  } catch {
    return { totalCompleted: 0, recentResults: [] };
  }
}

async function queryCandidateMentorshipSummary(
  firestoreDb: FirebaseFirestore.Firestore,
  uid: string,
  candidateData: Record<string, any>
): Promise<CandidateMentorshipSummary> {
  const openToMentorship = candidateData.openToMentorship === true;
  const guidanceAreas = Array.isArray(candidateData.guidanceAreas)
    ? candidateData.guidanceAreas
        .map((g) => normalizeString(g, 80))
        .filter(Boolean)
    : [];

  try {
    const reqSnap = await firestoreDb
      .collection(AI_ASSISTANT_COLLECTIONS.MENTOR_REQUESTS)
      .where("candidateId", "==", uid)
      .limit(25)
      .get();

    let acceptedCount = 0;
    reqSnap.docs.forEach((doc) => {
      if (normalizeString(doc.data()?.status, 40).toLowerCase() === "accepted") {
        acceptedCount += 1;
      }
    });

    return {
      openToMentorship,
      guidanceAreas,
      requestsCount: reqSnap.size,
      acceptedRequestsCount: acceptedCount,
    };
  } catch {
    return {
      openToMentorship,
      guidanceAreas,
      requestsCount: 0,
      acceptedRequestsCount: 0,
    };
  }
}

async function queryCandidatePayments(
  firestoreDb: FirebaseFirestore.Firestore,
  uid: string
): Promise<VerifiedPaymentRecord[]> {
  try {
    const snap = await firestoreDb
      .collection(AI_ASSISTANT_COLLECTIONS.CANDIDATES)
      .doc(uid)
      .collection("payments")
      .limit(5)
      .get();
    return snap.docs
      .map((doc) => {
        const d = doc.data() || {};
        return {
          paymentId: normalizeString(d.paymentId, 120) || doc.id,
          planId: normalizeString(d.planId, 40),
          status: normalizeString(d.status, 40),
          amount: Number(d.amount || 0),
          verifiedAt: toIsoOrNull(d.verifiedAt || d.createdAt),
        };
      })
      .sort((a, b) => (b.verifiedAt || "").localeCompare(a.verifiedAt || ""));
  } catch {
    return [];
  }
}

export function buildVerifiedSubscriptionSnapshot(params: {
  candidateData: Record<string, any> | null | undefined;
  entitlement: EntitlementResult;
  paymentReceipts: VerifiedPaymentRecord[];
}): VerifiedSubscriptionSnapshot {
  const { candidateData, entitlement, paymentReceipts } = params;
  const rawIsPremium = candidateData?.isPremium === true;
  const rawStatus = normalizeString(candidateData?.subscriptionStatus, 40).toLowerCase();
  const planId = normalizeString(candidateData?.subscriptionPlanId, 40) || null;
  const hasActivePaidPremium =
    entitlement.hasAccess && entitlement.reason === "valid_paid";

  const hasInconsistentClaim =
    !hasActivePaidPremium &&
    (rawIsPremium || rawStatus === "active") &&
    entitlement.reason === "no_entitlement";

  const hasUnappliedSuccessfulPayment =
    !hasActivePaidPremium &&
    paymentReceipts.some((p) => {
      const st = p.status.toLowerCase();
      return st === "success" || st === "captured";
    });

  return {
    hasActivePaidPremium,
    reason: entitlement.reason,
    subscriptionStatus: entitlement.subscriptionStatus,
    subscriptionPlanId: planId,
    expiresAtIso: entitlement.expiresAt ? entitlement.expiresAt.toISOString() : null,
    hasInconsistentClaim,
    hasUnappliedSuccessfulPayment,
    latestPayments: paymentReceipts.slice(0, 5),
  };
}

function formatSubscriptionText(sub: VerifiedSubscriptionSnapshot): string {
  if (sub.hasActivePaidPremium) {
    return `Active Paid Premium (Plan: ${sub.subscriptionPlanId || "active"}${
      sub.expiresAtIso ? `, valid until ${sub.expiresAtIso.slice(0, 10)}` : ""
    })`;
  }
  if (sub.reason === "expired_paid" || sub.reason === "expired_trial") {
    return `Inactive — previous plan expired${
      sub.expiresAtIso ? ` on ${sub.expiresAtIso.slice(0, 10)}` : ""
    }`;
  }
  if (sub.hasInconsistentClaim || sub.hasUnappliedSuccessfulPayment) {
    return "Cannot currently verify an active Premium entitlement even though a payment or status marker exists — use Reconcile/Restore Purchases or submit a Support Ticket.";
  }
  return "Free account (no active paid Premium subscription)";
}

/**
 * Deterministic fallback builder grounded strictly in real Firestore data.
 */
function buildDeterministicAssistantReply(params: {
  intent: AssistantIntent;
  userMessage: string;
  candidateExists: boolean;
  candidateData: Record<string, any>;
  profileCompletion: AuthoritativeProfileCompletion;
  savedCvs: VerifiedSavedCvSummary;
  assessments: CandidateAssessmentSummary;
  mentorship: CandidateMentorshipSummary;
  subscription: VerifiedSubscriptionSnapshot;
  jobs: AssistantJobCard[];
  applicationSummary: {
    totalCount: number;
    byStatus: Record<string, number>;
    recent: AssistantApplicationSummary[];
  };
}): {
  text: string;
  actions: AssistantActionLink[];
  suggestResolutionCheck: boolean;
  suggestedTicketCategory?: string;
} {
  const {
    intent,
    userMessage,
    candidateExists,
    candidateData,
    profileCompletion,
    savedCvs,
    assessments,
    mentorship,
    subscription,
    jobs,
    applicationSummary,
  } = params;

  const firstName = normalizeString(candidateData.firstName, 60) || "there";
  const skills = extractMobileCandidateSkills(candidateData);
  const edu = extractCandidateEducation(candidateData);
  const targetRole = normalizeString(
    candidateData.jobPreference?.role || candidateData.designation,
    100
  );
  const hasPremium = subscription.hasActivePaidPremium;

  switch (intent) {
    case "job_discovery": {
      if (jobs.length === 0) {
        return {
          text:
            "I couldn't verify any active public openings matching those exact filters right now. Try adjusting your location or skill keywords, or open Recommended Jobs to match against your profile.",
          actions: [{ type: "route", label: "Explore Jobs", route: "/home" }],
          suggestResolutionCheck: false,
        };
      }
      return {
        text: `Here ${jobs.length === 1 ? "is 1 active TalentBay job" : `are ${jobs.length} active TalentBay jobs`} matching your search:`,
        actions: [],
        suggestResolutionCheck: false,
      };
    }

    case "recommendations": {
      if (!candidateExists) {
        return {
          text:
            "Your candidate profile record could not currently be verified. Complete your Profile first so recommendations match your real skills and role preferences.",
          actions: [{ type: "route", label: "Complete Profile", route: "/profile" }],
          suggestResolutionCheck: false,
        };
      }
      if (jobs.length === 0) {
        return {
          text:
            skills.length === 0 && !targetRole
              ? `Your profile is currently ${profileCompletion.percentage}% complete and has no skills or target role listed yet. Add them in Profile so I can match relevant TalentBay jobs.`
              : `No active public jobs currently match your verified skills (${skills.slice(0, 5).join(", ") || targetRole}). I won't suggest unrelated openings—check back soon or search by broader keywords.`,
          actions: [{ type: "route", label: "Update Profile", route: "/profile" }],
          suggestResolutionCheck: false,
        };
      }
      return {
        text: `Based on your verified profile (${[
          targetRole ? `target role: ${targetRole}` : "",
          skills.length > 0 ? `skills: ${skills.slice(0, 4).join(", ")}` : "",
        ]
          .filter(Boolean)
          .join("; ")}), here are matching active openings:`,
        actions: [],
        suggestResolutionCheck: false,
      };
    }

    case "application_tracking": {
      if (applicationSummary.totalCount === 0) {
        return {
          text:
            "You currently have 0 submitted job applications on record. You can apply to any active opening in TalentBay for free.",
          actions: [{ type: "activity_tab", label: "Open Activity Tab" }],
          suggestResolutionCheck: false,
        };
      }
      const breakdown = Object.entries(applicationSummary.byStatus)
        .map(([k, v]) => `${v} ${k}`)
        .join(", ");
      return {
        text: `You have ${applicationSummary.totalCount} verified job application(s) (${breakdown}). Tap any item below to open the job details or check Activity.`,
        actions: [{ type: "activity_tab", label: "Open Activity Tab" }],
        suggestResolutionCheck: false,
      };
    }

    case "ai_cv_help": {
      const missingText =
        profileCompletion.missingFields.length > 0
          ? `Missing profile items (${profileCompletion.percentage}% complete): ${profileCompletion.missingFields.slice(0, 5).join(", ")}.`
          : `Your profile is ${profileCompletion.percentage}% complete with all 15 sections ready.`;
      return {
        text:
          `Verified CV Status: Profile ${profileCompletion.percentage}% complete, ${savedCvs.count} saved AI CV(s)${
            savedCvs.latestTitle ? ` (latest: ${savedCvs.latestTitle})` : ""
          }, and ${candidateData.resumeUrl ? "an uploaded resume document is on file" : "no uploaded resume document on file"}.\n\n` +
          `• All verified candidates can generate an ATS-optimized CV in AI CV Creation.\n` +
          `• Free accounts: Preview is watermarked; clean unwatermarked PDF download and saving require active Paid Premium (${hasPremium ? "Your Premium is Active" : "Currently Free"}).\n` +
          `• ${missingText}`,
        actions: [
          { type: "route", label: "Open AI CV Creation", route: "/ai-cv-creation" },
          { type: "route", label: "Edit Profile", route: "/profile" },
          ...(hasPremium
            ? []
            : [{ type: "subscription" as const, label: "View Premium Plans" }]),
        ],
        suggestResolutionCheck: false,
      };
    }

    case "career_guidance": {
      const accessLine = hasPremium
        ? "Your verified Paid Premium plan grants access to AI Skill Assessments, Career Readiness roadmaps, and 1-on-1 Mentorship."
        : "AI Skill Assessments, Career Readiness roadmaps, and 1-on-1 Mentorship require an active Paid Premium plan.";
      return {
        text:
          `Hi ${firstName}, here is guidance grounded in your verified records:\n` +
          `• Profile Completion: ${profileCompletion.percentage}% (${skills.length} skill(s), ${edu.length} education entry/entries).\n` +
          `• Completed Skill Assessments: ${assessments.totalCompleted}.\n` +
          `• Mentorship Opt-In: ${mentorship.openToMentorship ? "Enabled" : "Off"} (${mentorship.requestsCount} request(s), ${mentorship.acceptedRequestsCount} accepted).\n` +
          `• Applications Submitted: ${applicationSummary.totalCount}.\n\n` +
          `${accessLine}`,
        actions: [
          { type: "route", label: "Open Career Readiness", route: "/career-readiness" },
          { type: "route", label: "1-on-1 Mentorship", route: "/mentorship" },
          ...(hasPremium
            ? []
            : [{ type: "subscription" as const, label: "View Premium Plans" }]),
        ],
        suggestResolutionCheck: false,
      };
    }

    case "subscription_help": {
      const razorpayLines = CANDIDATE_PLAN_CATALOG.map(
        (p) => `• ${p.name}: ₹${p.priceInr} (${p.durationDays} days${p.offer ? `, ${p.offer}` : ""})`
      ).join("\n");
      const appleLines = APPLE_IOS_PLAN_CATALOG.map(
        (p) => `• ${p.name}: ₹${p.priceInr} (${p.durationDays} days)`
      ).join("\n");
      const statusText = formatSubscriptionText(subscription);
      const reconcileNote = subscription.hasUnappliedSuccessfulPayment
        ? "\n\nNote: A payment record exists on your account without active Premium entitlement. Use Recover/Restore Purchases or submit a Subscription / Payment support ticket—do not retry duplicate payments blindly."
        : "";
      return {
        text:
          `Verified Subscription Status: ${statusText}\n\n` +
          `Razorpay Plans (Android & Web):\n${razorpayLines}\n\n` +
          `Apple App Store Plans (iOS):\n${appleLines}\n\n` +
          `Premium unlocks AI Skill Assessments, Career Readiness roadmaps, unwatermarked AI CV downloads/saving, and 1-on-1 Mentorship. Applying for jobs is free.\n` +
          `Never share OTPs, passwords, or payment card details in chat.${reconcileNote}`,
        actions: [
          { type: "subscription", label: "Open Platform Fee Plans" },
          { type: "create_ticket", label: "Report Billing Issue" },
        ],
        suggestResolutionCheck: !hasPremium,
        suggestedTicketCategory: "Subscription / Payment",
      };
    }

    case "technical_support": {
      const key = detectSupportCategoryKey(userMessage);
      const issueType = STANDARD_ISSUE_TYPES.find((t) => t.key === key) || STANDARD_ISSUE_TYPES[11];
      return {
        text:
          `I can help with that (${issueType.label}):\n` +
          `1. Confirm your internet connection and verify you are signed in to the intended account.\n` +
          `2. Close and reopen the affected screen or try pulling to refresh.\n` +
          `3. If OTP verification fails, wait 60 seconds and verify your country code before requesting a new code.\n\n` +
          `Did this solve your problem? If not, use Report an Issue below to send a structured ticket directly to our support team.`,
        actions: [
          { type: "create_ticket", label: "Open Report an Issue Form" },
          { type: "my_tickets", label: "My Support Tickets" },
        ],
        suggestResolutionCheck: true,
        suggestedTicketCategory: issueType.label,
      };
    }

    default: {
      if (!candidateExists) {
        return {
          text:
            "Hi! Some of your candidate profile details could not currently be verified. Complete your Profile or let me know if you want to search TalentBay jobs, check applications, or report a technical issue.",
          actions: [{ type: "route", label: "Open Profile", route: "/profile" }],
          suggestResolutionCheck: false,
        };
      }
      return {
        text:
          `Hi ${firstName}! Your profile is currently ${profileCompletion.percentage}% complete with ${applicationSummary.totalCount} application(s) and ${savedCvs.count} saved AI CV(s). I can help you find active jobs, get profile-matched recommendations, track applications, check AI CV & subscription rules, or submit a support ticket.`,
        actions: [],
        suggestResolutionCheck: false,
      };
    }
  }
}

async function generateGeminiReply(params: {
  apiKey: string;
  userMessage: string;
  intent: AssistantIntent;
  candidateExists: boolean;
  candidateData: Record<string, any>;
  profileCompletion: AuthoritativeProfileCompletion;
  savedCvs: VerifiedSavedCvSummary;
  assessments: CandidateAssessmentSummary;
  mentorship: CandidateMentorshipSummary;
  subscription: VerifiedSubscriptionSnapshot;
  jobs: AssistantJobCard[];
  applicationSummary: {
    totalCount: number;
    byStatus: Record<string, number>;
    recent: AssistantApplicationSummary[];
  };
  recentHistory: Array<{ sender: string; text: string }>;
  fetchFn: typeof fetch;
}): Promise<{ text: string; suggestResolutionCheck?: boolean } | null> {
  const {
    apiKey,
    userMessage,
    intent,
    candidateExists,
    candidateData,
    profileCompletion,
    savedCvs,
    assessments,
    mentorship,
    subscription,
    jobs,
    applicationSummary,
    recentHistory,
    fetchFn,
  } = params;

  if (!apiKey) return null;

  const candidateContext = {
    profileExists: candidateExists,
    firstName: normalizeString(candidateData.firstName, 60) || null,
    designation: normalizeString(candidateData.designation, 100) || null,
    targetRole: normalizeString(candidateData.jobPreference?.role, 100) || null,
    preferredIndustry: normalizeString(candidateData.jobPreference?.preferredIndustry, 80) || null,
    workMode: normalizeString(candidateData.jobPreference?.workMode, 40) || null,
    preferredLocations: Array.isArray(candidateData.jobPreference?.preferredLocations)
      ? candidateData.jobPreference.preferredLocations
      : [],
    skills: extractMobileCandidateSkills(candidateData).slice(0, 20),
    education: extractCandidateEducation(candidateData).slice(0, 5),
    experienceYears: extractCandidateExperienceYears(candidateData),
    hasUploadedResume: Boolean(candidateData.resumeUrl),
    profileCompletion,
  };

  const compactJobs = jobs.map((j) => ({
    jobId: j.jobId,
    title: j.title,
    companyName: j.companyName,
    location: j.location,
    employmentType: j.employmentType,
    workMode: j.workMode,
    salarySummary: j.salarySummary,
    matchReasons: j.matchReasons,
  }));

  const systemPrompt = `You are the TalentBay AI Assistant inside the TalentBay Candidate Mobile App.
STRICT RULES:
1. Base EVERY factual statement exclusively on the VERIFIED CONTEXT JSON below. NEVER invent candidate details, application counts, statuses, saved CVs, assessment scores, payment receipts, expiry dates, prices, or statistics.
2. If data needed to answer is missing or profileExists is false, explicitly state that it cannot currently be verified from available records.
3. NEVER treat payment receipts or client flags as active Premium unless subscription.hasActivePaidPremium is true.
4. NEVER insert or mention job recommendations when the user asks about AI CV, Subscriptions, Applications, or Technical Support (matchingJobs will be empty unless the intent is job_discovery or recommendations).
5. When listing jobs in matchingJobs, explain ONLY the verified matchReasons. Never invent match percentages.
6. Respect real feature rules:
   - Free accounts can apply to jobs and generate watermarked AI CV previews.
   - Active Paid Premium unlocks clean unwatermarked AI CV downloads & saving, AI Skill Assessments, Career Readiness roadmaps, and 1-on-1 Mentorship (the 7-day free trial is discontinued).
   - Plans: Razorpay backend (Android & Web) charges 1 Month ₹399, 3 Months ₹569, 6 Months ₹1079; Apple App Store (iOS) lists 1 Month ₹399, 3 Months ₹599, 6 Months ₹999.
7. Never ask for OTPs, passwords, PINs, or payment card numbers.
8. Return ONLY a raw valid JSON object:
{
  "reply": "string (concise, mobile-friendly, under 180 words)",
  "suggestResolutionCheck": boolean
}`;

  const promptPayload = {
    intent,
    userMessage,
    recentHistory: recentHistory.slice(-6),
    candidate: candidateContext,
    savedCvs,
    assessments,
    mentorship,
    subscription: {
      ...subscription,
      statusSummary: formatSubscriptionText(subscription),
      availablePlans: CANDIDATE_PLAN_CATALOG,
    },
    applications: applicationSummary,
    matchingJobs: compactJobs,
  };

  const models = getAssistantModels(process.env.GEMINI_MODEL);

  for (const modelName of models) {
    try {
      const response = await fetchFn(
        `https://generativelanguage.googleapis.com/v1beta/models/${modelName}:generateContent`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": apiKey,
          },
          body: JSON.stringify({
            systemInstruction: { parts: [{ text: systemPrompt }] },
            contents: [{ parts: [{ text: JSON.stringify(promptPayload) }] }],
            generationConfig: {
              temperature: 0.25,
              maxOutputTokens: 650,
              responseMimeType: "application/json",
            },
          }),
        }
      );

      if (!response.ok) {
        continue;
      }

      const raw = (await response.json()) as any;
      const candidateText = raw?.candidates?.[0]?.content?.parts?.[0]?.text;
      if (typeof candidateText !== "string" || !candidateText.trim()) {
        continue;
      }

      const cleaned = candidateText
        .replace(/^```(?:json)?\s*/i, "")
        .replace(/```\s*$/i, "")
        .trim();
      const parsed = JSON.parse(cleaned);
      if (typeof parsed?.reply === "string" && parsed.reply.trim().length > 0) {
        return {
          text: parsed.reply.trim().slice(0, 2000),
          suggestResolutionCheck:
            typeof parsed.suggestResolutionCheck === "boolean"
              ? parsed.suggestResolutionCheck
              : undefined,
        };
      }
    } catch {
      // Try next fallback model or deterministic grounded builder
    }
  }

  return null;
}

const FACTUAL_DETERMINISTIC_INTENTS: ReadonlySet<AssistantIntent> = new Set([
  "job_discovery",
  "recommendations",
  "application_tracking",
  "ai_cv_help",
  "subscription_help",
]);

/**
 * Returns true when an inquiry depends on factual account/job/billing records so
 * verified deterministic backend logic handles it without Gemini hallucination risk.
 */
export function shouldUseDeterministicOnlyReply(
  intent: AssistantIntent,
  rawMessage: string
): boolean {
  if (FACTUAL_DETERMINISTIC_INTENTS.has(intent)) {
    return true;
  }
  const text = rawMessage.toLowerCase();
  return /\b(profile completion|how complete|my profile|saved cv|how many cv|assessment score|assessment count|my assessments|my applications|subscription status|expiry|expire|plan price|pricing|mentorship status)\b/.test(
    text
  );
}

function defaultActionsForIntent(
  intent: AssistantIntent,
  hasPremium: boolean
): AssistantActionLink[] {
  if (intent === "application_tracking") {
    return [{ type: "activity_tab", label: "Open Activity Tab" }];
  }
  if (intent === "ai_cv_help") {
    return [
      { type: "route", label: "Open AI CV Creation", route: "/ai-cv-creation" },
      ...(hasPremium
        ? []
        : [{ type: "subscription" as const, label: "View Premium Plans" }]),
    ];
  }
  if (intent === "career_guidance") {
    return [
      { type: "route", label: "Career Readiness", route: "/career-readiness" },
      { type: "route", label: "Mentorship", route: "/mentorship" },
    ];
  }
  if (intent === "subscription_help") {
    return [
      { type: "subscription", label: "Open Platform Fee Plans" },
      { type: "create_ticket", label: "Report Billing Issue" },
    ];
  }
  if (intent === "technical_support") {
    return [
      { type: "create_ticket", label: "Open Report an Issue Form" },
      { type: "my_tickets", label: "My Support Tickets" },
    ];
  }
  return [];
}

/**
 * Generates a readable unique support ticket reference like TB-20261220-4F9A1C.
 */
export function buildSupportTicketRef(now: Date = new Date()): string {
  const yyyy = now.getUTCFullYear();
  const mm = String(now.getUTCMonth() + 1).padStart(2, "0");
  const dd = String(now.getUTCDate()).padStart(2, "0");
  const suffix = crypto.randomBytes(3).toString("hex").toUpperCase();
  return `TB-${yyyy}${mm}${dd}-${suffix}`;
}

export async function handleSendAiAssistantMessage(
  request: { auth?: { uid: string } | null; data?: any },
  firestoreDb: FirebaseFirestore.Firestore = admin.firestore(),
  fetchFn: typeof fetch = fetch
): Promise<{
  userMessage: AssistantMessageRecord;
  assistantMessage: AssistantMessageRecord;
}> {
  const { uid, candidateExists, candidateData } = await requireAuthenticatedCandidate(
    request,
    firestoreDb
  );

  const data = request.data || {};
  const rawMessage = normalizeString(data.message, MAX_MESSAGE_LENGTH);
  if (!rawMessage) {
    throw new HttpsError(
      "invalid-argument",
      "Message is required and must be a non-empty string."
    );
  }
  const quickActionId = normalizeString(data.quickActionId, 60) || null;
  const intent = classifyAssistantIntent(rawMessage, quickActionId);

  const [
    entitlement,
    applicationSummary,
    savedCvsSnap,
    assessments,
    mentorship,
    paymentReceipts,
  ] = await Promise.all([
    verifyCandidateEntitlement(uid, firestoreDb),
    queryCandidateApplications(firestoreDb, uid, 15),
    firestoreDb
      .collection(AI_ASSISTANT_COLLECTIONS.CANDIDATES)
      .doc(uid)
      .collection("generated_cvs")
      .limit(10)
      .get()
      .catch(() => null),
    queryCandidateAssessments(firestoreDb, uid),
    queryCandidateMentorshipSummary(firestoreDb, uid, candidateData),
    intent === "subscription_help"
      ? queryCandidatePayments(firestoreDb, uid)
      : Promise.resolve([] as VerifiedPaymentRecord[]),
  ]);

  const profileCompletion = computeMobileProfileCompletion(
    candidateData,
    candidateExists
  );
  const savedCvs = resolveMobileSavedCvs({
    candidateData,
    subcollectionDocs: savedCvsSnap
      ? savedCvsSnap.docs.map((d) => ({ id: d.id, data: d.data() || {} }))
      : [],
  });
  const subscription = buildVerifiedSubscriptionSnapshot({
    candidateData,
    entitlement,
    paymentReceipts,
  });

  // Never query or insert job cards into unrelated topics (CV, subscription, apps, technical support)
  let jobs: AssistantJobCard[] = [];
  if (intent === "job_discovery") {
    jobs = await queryMatchingJobs(firestoreDb, {
      mode: "search",
      queryText: rawMessage,
      candidateData,
      limit: 5,
    });
  } else if (intent === "recommendations") {
    jobs = await queryMatchingJobs(firestoreDb, {
      mode: "recommend",
      queryText: rawMessage,
      candidateData,
      limit: 5,
    });
  }

  const messagesCol = firestoreDb
    .collection(AI_ASSISTANT_COLLECTIONS.THREADS)
    .doc(uid)
    .collection(AI_ASSISTANT_COLLECTIONS.MESSAGES);

  const recentSnap = await messagesCol
    .orderBy("createdAt", "desc")
    .limit(6)
    .get()
    .catch(() => null);
  const recentHistory = recentSnap
    ? recentSnap.docs
        .map((d) => d.data())
        .reverse()
        .map((m) => ({
          sender: normalizeString(m.sender, 20) || "user",
          text: normalizeString(m.text, 500),
        }))
    : [];

  const deterministic = buildDeterministicAssistantReply({
    intent,
    userMessage: rawMessage,
    candidateExists,
    candidateData,
    profileCompletion,
    savedCvs,
    assessments,
    mentorship,
    subscription,
    jobs,
    applicationSummary,
  });

  const deterministicOnly = shouldUseDeterministicOnlyReply(intent, rawMessage);
  const apiKey = (process.env.GEMINI_API_KEY || "").trim();
  const aiResult = deterministicOnly
    ? null
    : await generateGeminiReply({
        apiKey,
        userMessage: rawMessage,
        intent,
        candidateExists,
        candidateData,
        profileCompletion,
        savedCvs,
        assessments,
        mentorship,
        subscription,
        jobs,
        applicationSummary,
        recentHistory,
        fetchFn,
      });

  const now = new Date();
  const userCreatedAt = now.toISOString();
  const assistantCreatedAt = new Date(now.getTime() + 1).toISOString();

  const userDocRef = messagesCol.doc();
  const assistantDocRef = messagesCol.doc();

  const userMessageRecord: AssistantMessageRecord = {
    messageId: userDocRef.id,
    sender: "user",
    text: rawMessage,
    intent,
    createdAt: userCreatedAt,
    jobs: [],
    applications: [],
    actions: [],
    suggestResolutionCheck: false,
  };

  const suggestResolutionCheck =
    intent === "technical_support" ||
    Boolean(deterministic.suggestResolutionCheck) ||
    Boolean(aiResult?.suggestResolutionCheck);

  const actions =
    deterministic.actions.length > 0
      ? deterministic.actions
      : defaultActionsForIntent(intent, subscription.hasActivePaidPremium);

  const assistantMessageRecord: AssistantMessageRecord = {
    messageId: assistantDocRef.id,
    sender: "assistant",
    text: aiResult?.text || deterministic.text,
    intent,
    createdAt: assistantCreatedAt,
    jobs,
    applications:
      intent === "application_tracking" ? applicationSummary.recent : [],
    actions,
    suggestResolutionCheck,
    ...(suggestResolutionCheck
      ? {
          suggestedTicketCategory:
            deterministic.suggestedTicketCategory ||
            (STANDARD_ISSUE_TYPES.find((t) => t.key === detectSupportCategoryKey(rawMessage))?.label ??
              "Other"),
        }
      : {}),
  };

  const batch = firestoreDb.batch();
  batch.set(
    firestoreDb.collection(AI_ASSISTANT_COLLECTIONS.THREADS).doc(uid),
    {
      uid,
      role: "candidate",
      platform: normalizeString(data.platform, 40) || "Candidate App",
      updatedAt: assistantCreatedAt,
    },
    { merge: true }
  );
  batch.set(userDocRef, userMessageRecord);
  batch.set(assistantDocRef, assistantMessageRecord);
  await batch.commit();

  return {
    userMessage: userMessageRecord,
    assistantMessage: assistantMessageRecord,
  };
}

export async function handleGetAiAssistantHistory(
  request: { auth?: { uid: string } | null; data?: any },
  firestoreDb: FirebaseFirestore.Firestore = admin.firestore()
): Promise<{ messages: AssistantMessageRecord[] }> {
  const { uid } = await requireAuthenticatedCandidate(request, firestoreDb);
  const rawLimit = Number(request.data?.limit || 30);
  const limit = Number.isFinite(rawLimit)
    ? Math.min(Math.max(Math.floor(rawLimit), 1), MAX_HISTORY_LIMIT)
    : 30;

  const snap = await firestoreDb
    .collection(AI_ASSISTANT_COLLECTIONS.THREADS)
    .doc(uid)
    .collection(AI_ASSISTANT_COLLECTIONS.MESSAGES)
    .orderBy("createdAt", "desc")
    .limit(limit)
    .get();

  const messages = snap.docs
    .map((doc) => doc.data() as AssistantMessageRecord)
    .reverse();

  return { messages };
}

export async function handleClearAiAssistantHistory(
  request: { auth?: { uid: string } | null; data?: any },
  firestoreDb: FirebaseFirestore.Firestore = admin.firestore()
): Promise<{ cleared: boolean; deletedCount: number }> {
  const { uid } = await requireAuthenticatedCandidate(request, firestoreDb);
  const col = firestoreDb
    .collection(AI_ASSISTANT_COLLECTIONS.THREADS)
    .doc(uid)
    .collection(AI_ASSISTANT_COLLECTIONS.MESSAGES);
  const snap = await col.get();

  if (snap.empty) {
    return { cleared: true, deletedCount: 0 };
  }

  let deletedCount = 0;
  for (let i = 0; i < snap.docs.length; i += 400) {
    const batch = firestoreDb.batch();
    const chunk = snap.docs.slice(i, i + 400);
    for (const doc of chunk) {
      batch.delete(doc.ref);
      deletedCount += 1;
    }
    await batch.commit();
  }

  return { cleared: true, deletedCount };
}

export async function handleCreateSupportTicket(
  request: { auth?: { uid: string } | null; data?: any },
  firestoreDb: FirebaseFirestore.Firestore = admin.firestore()
): Promise<{ ticket: SupportTicketRecord }> {
  const { uid, candidateData } = await requireAuthenticatedCandidate(
    request,
    firestoreDb
  );
  const data = request.data || {};

  const resolvedIssue = resolveStandardIssueType(
    data.issueCategory ?? data.category
  );
  if (!resolvedIssue) {
    throw new HttpsError(
      "invalid-argument",
      "Please select a valid Issue Type."
    );
  }

  const description = normalizeString(data.description, MAX_TICKET_TEXT_LENGTH);
  if (!description || description.length < 5) {
    throw new HttpsError(
      "invalid-argument",
      "Issue description is required (at least 5 characters)."
    );
  }

  const subject =
    normalizeString(data.subject, 160) || resolvedIssue.label;

  let rawChatSummary = normalizeString(
    data.conversationSummary,
    MAX_TICKET_SUMMARY_LENGTH
  );

  if (!rawChatSummary) {
    const recentSnap = await firestoreDb
      .collection(AI_ASSISTANT_COLLECTIONS.THREADS)
      .doc(uid)
      .collection(AI_ASSISTANT_COLLECTIONS.MESSAGES)
      .orderBy("createdAt", "desc")
      .limit(6)
      .get()
      .catch(() => null);

    if (recentSnap && !recentSnap.empty) {
      rawChatSummary = recentSnap.docs
        .map((d) => d.data())
        .reverse()
        .map(
          (m) =>
            `${m.sender === "user" ? "Candidate" : "Assistant"}: ${normalizeString(m.text, 240)}`
        )
        .join("\n")
        .slice(0, MAX_TICKET_SUMMARY_LENGTH);
    }
  }

  // Always preserve the complete issue description inside conversationSummary so
  // Admin Support Dashboard sees the actual submitted problem even when chat history exists.
  const conversationSummary =
    rawChatSummary && rawChatSummary !== description
      ? `Issue Description:\n${description}\n\nRecent Chat Context:\n${rawChatSummary}`.slice(
          0,
          MAX_TICKET_SUMMARY_LENGTH
        )
      : description;

  const candidateName = [
    normalizeString(candidateData.firstName, 60),
    normalizeString(candidateData.lastName, 60),
  ]
    .filter(Boolean)
    .join(" ")
    .trim();

  const now = new Date();
  const createdAt = now.toISOString();
  const docRef = firestoreDb
    .collection(AI_ASSISTANT_COLLECTIONS.SUPPORT_TICKETS)
    .doc();

  const ticket: SupportTicketRecord = {
    ticketId: docRef.id,
    ticketRef: buildSupportTicketRef(now),
    uid,
    role: "candidate",
    candidateName: candidateName || null,
    platform: "Candidate App",
    issueCategory: resolvedIssue.label,
    category: resolvedIssue.key,
    subject,
    description,
    conversationSummary,
    status: "open",
    replies: [],
    createdAt,
    updatedAt: createdAt,
  };

  await docRef.set(ticket);

  return { ticket };
}

function normalizeTicketReplies(rawReplies: unknown, adminReplies?: unknown): SupportTicketReply[] {
  const combined: any[] = [
    ...(Array.isArray(rawReplies) ? rawReplies : []),
    ...(Array.isArray(adminReplies) ? adminReplies : []),
  ];
  const seenIds = new Set<string>();
  const out: SupportTicketReply[] = [];

  for (let i = 0; i < combined.length; i++) {
    const r = combined[i];
    if (!r || typeof r !== "object") continue;
    const message = normalizeString(r.message || r.text || r.reply, 2000);
    if (!message) continue;
    const replyId = normalizeString(r.replyId || r.id, 120) || `reply_${i}`;
    if (seenIds.has(replyId)) continue;
    seenIds.add(replyId);
    const senderRole =
      normalizeString(r.senderRole, 20).toLowerCase() === "candidate"
        ? "candidate"
        : "support";
    out.push({
      replyId,
      senderRole,
      senderName:
        normalizeString(r.senderName || r.adminName, 80) || "TalentBay Support",
      message,
      createdAt: toIsoOrNull(r.createdAt) || new Date().toISOString(),
    });
  }

  return out;
}

export async function handleGetMySupportTickets(
  request: { auth?: { uid: string } | null; data?: any },
  firestoreDb: FirebaseFirestore.Firestore = admin.firestore()
): Promise<{ tickets: SupportTicketRecord[] }> {
  const { uid } = await requireAuthenticatedCandidate(request, firestoreDb);

  const snap = await firestoreDb
    .collection(AI_ASSISTANT_COLLECTIONS.SUPPORT_TICKETS)
    .where("uid", "==", uid)
    .limit(25)
    .get();

  const tickets = snap.docs
    .map((doc) => {
      const td = doc.data() || {};
      const resolved = resolveStandardIssueType(td.issueCategory ?? td.category);
      const issueCategory =
        normalizeString(td.issueCategory, 100) ||
        resolved?.label ||
        normalizeString(td.category, 100) ||
        "Other";
      const createdIso = toIsoOrNull(td.createdAt) || new Date().toISOString();
      const updatedIso = toIsoOrNull(td.updatedAt) || createdIso;
      return {
        ticketId: normalizeString(td.ticketId, 120) || doc.id,
        ticketRef: normalizeString(td.ticketRef, 80) || doc.id,
        uid: normalizeString(td.uid, 120) || uid,
        role: "candidate" as const,
        candidateName: normalizeString(td.candidateName, 120) || null,
        platform: normalizeString(td.platform, 40) || "Candidate App",
        issueCategory,
        category: resolved?.key || normalizeString(td.category, 80) || "other",
        subject: normalizeString(td.subject, 160) || issueCategory,
        description: normalizeString(td.description, MAX_TICKET_TEXT_LENGTH),
        conversationSummary: normalizeString(
          td.conversationSummary,
          MAX_TICKET_SUMMARY_LENGTH
        ),
        status: (normalizeString(td.status, 30) || "open") as SupportTicketRecord["status"],
        replies: normalizeTicketReplies(td.replies, td.adminReplies),
        createdAt: createdIso,
        updatedAt: updatedIso,
      };
    })
    .sort((a, b) => (b.createdAt || "").localeCompare(a.createdAt || ""));

  return { tickets };
}

export const sendAiAssistantMessage = onCall(
  { secrets: ["GEMINI_API_KEY"], region: "us-central1", timeoutSeconds: 60 },
  async (request) => handleSendAiAssistantMessage(request)
);

export const getAiAssistantHistory = onCall(
  { region: "us-central1" },
  async (request) => handleGetAiAssistantHistory(request)
);

export const clearAiAssistantHistory = onCall(
  { region: "us-central1" },
  async (request) => handleClearAiAssistantHistory(request)
);

export const createSupportTicket = onCall(
  { region: "us-central1" },
  async (request) => handleCreateSupportTicket(request)
);

export const getMySupportTickets = onCall(
  { region: "us-central1" },
  async (request) => handleGetMySupportTickets(request)
);
