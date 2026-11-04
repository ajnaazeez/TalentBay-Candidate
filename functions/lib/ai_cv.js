"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.generateCvSection = exports.generateAiCv = void 0;
const admin = require("firebase-admin");
const https_1 = require("firebase-functions/v2/https");
const entitlement_1 = require("./entitlement");
/**
 * ============================================================================
 * AI CV CREATION (ATS-FRIENDLY)
 * ============================================================================
 * Generates structured, ATS-compliant resumes tailored to candidates' verified
 * background and target career objectives without fabricating facts.
 */
// Subscription Gating for AI CV Creation:
// Enforces verified active paid Premium subscription. Free trials are strictly excluded.
function getCandidateModels(envOverride) {
    return [
        envOverride,
        "gemini-2.5-flash-lite",
        "gemini-flash-latest",
        "gemini-2.0-flash",
    ].filter((m, i, self) => Boolean(m && m.trim().length > 0 && self.indexOf(m) === i));
}
exports.generateAiCv = (0, https_1.onCall)({ secrets: ["GEMINI_API_KEY"], region: "us-central1", timeoutSeconds: 90, memory: "512MiB" }, async (request) => {
    var _a, _b, _c, _d, _e, _f;
    // 1. Authentication Check
    if (!request.auth) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in to generate an AI CV.");
    }
    const userId = request.auth.uid;
    const db = admin.firestore();
    try {
        // 2. Authorization Check (Candidate verification)
        const candidateDoc = await db.collection("candidates").doc(userId).get();
        const userDoc = await db.collection("users").doc(userId).get();
        const isCandidate = candidateDoc.exists || (userDoc.exists && ((_a = userDoc.data()) === null || _a === void 0 ? void 0 : _a.role) === "candidate");
        if (!isCandidate) {
            throw new https_1.HttpsError("permission-denied", "Candidate profile not found or unauthorized.");
        }
        // 2b. Entitlement Verification (Paid Subscription required for AI CV)
        // Free and trial users must NOT be allowed to generate AI CVs.
        const entitlement = await (0, entitlement_1.verifyCandidateEntitlement)(userId, db);
        if (!entitlement.hasAccess || entitlement.reason !== "valid_paid") {
            throw new https_1.HttpsError("permission-denied", "An active Premium subscription is required to generate AI CVs. Free trial does not include this feature.");
        }
        // 3. Payload Validation
        const data = request.data;
        if (!data || !data.candidateProfile) {
            throw new https_1.HttpsError("invalid-argument", "Missing candidateProfile payload.");
        }
        const p = data.candidateProfile;
        const fullName = (p.fullName || "").trim() || "Candidate";
        const email = (p.email || "").trim();
        const phone = (p.phone || p.phoneNumber || "").trim();
        const location = (p.location || "").trim();
        const targetJobRole = (p.targetJobRole || p.designation || "").trim();
        const targetIndustry = (p.targetIndustry || "").trim();
        const bio = (p.bio || "").trim();
        const aboutMe = (p.aboutMe || "").trim();
        const skills = Array.isArray(p.skills) ? p.skills : [];
        const workExperience = Array.isArray(p.workExperience) ? p.workExperience : [];
        const internships = Array.isArray(p.internships) ? p.internships : [];
        const education = Array.isArray(p.education) ? p.education : [];
        const projects = Array.isArray(p.projects) ? p.projects : [];
        const certifications = Array.isArray(p.certifications) ? p.certifications : [];
        const achievements = Array.isArray(p.achievements)
            ? p.achievements
            : p.achievements
                ? [p.achievements]
                : [];
        const languages = p.languages || {};
        // 4. Secure API Key Retrieval
        const apiKey = (process.env.GEMINI_API_KEY || "").trim();
        if (!apiKey) {
            throw new https_1.HttpsError("failed-precondition", "AI service is currently misconfigured.");
        }
        const candidateModels = getCandidateModels(process.env.GEMINI_MODEL);
        // 5. Construct ATS Optimization Prompt
        const prompt = `You are a certified professional resume writer and ATS (Applicant Tracking System) specialist.
Generate a structured, professional, ATS-optimized CV for the following candidate.

CRITICAL ATS REQUIREMENTS & RULES:
1. ATS-FRIENDLY & MACHINE-READABLE: The generated content must follow standard ATS best practices:
   - Clear, standard section headers.
   - High-impact professional action verbs (e.g., Developed, Engineered, Optimized, Spearheaded, Implemented, Streamlined, Orchestrated, Designed).
   - Crisp bullet points focusing on responsibilities, methodologies, tools, and technical delivery.
2. ABSOLUTE HONESTY - NEVER FABRICATE:
   - DO NOT invent skills, employers, qualifications, certifications, metrics, or degrees not provided.
   - Refine and elevate the candidate's ACTUAL responsibilities, achievements, and technical scope professionally.
3. SKILLS CATEGORIZATION:
   - Group the candidate's actual skills into logical ATS categories (e.g., "Languages & Frameworks", "Developer Tools & Libraries", "Databases & Cloud", "Core Competencies").
4. WORK EXPERIENCE & INTERNSHIPS:
   - Format each role into 2-4 professional bullet points starting with strong action verbs.
   - Highlight technologies used and deliverables.
5. PROJECTS:
   - Format each project with its role, tech stack, and 2-3 bullet points describing problem, implementation, and features.
6. PROFESSIONAL SUMMARY:
   - 3-4 sentence impactful professional summary highlighting target role (${targetJobRole || "Software Professional"}), core competencies, and background.

CANDIDATE DATA:
- Full Name: ${fullName}
- Email: ${email}
- Phone: ${phone}
- Location: ${location}
- Target Role: ${targetJobRole || "Not specified"}
- Target Industry: ${targetIndustry || "Not specified"}
- Professional Headline / Bio: ${bio || "Not specified"}
- About Me / Existing Summary: ${aboutMe || "Not specified"}
- Skills Provided: ${skills.map((s) => (typeof s === "string" ? s : s.name)).filter(Boolean).join(", ") || "None"}
- Work Experience: ${JSON.stringify(workExperience)}
- Internship Experience: ${JSON.stringify(internships)}
- Education: ${JSON.stringify(education)}
- Projects: ${JSON.stringify(projects)}
- Certifications: ${JSON.stringify(certifications)}
- Achievements: ${JSON.stringify(achievements)}
- Languages: ${JSON.stringify(languages)}

OUTPUT FORMAT:
Return ONLY a valid JSON object matching this schema without markdown fences:
{
  "fullName": "${fullName}",
  "email": "${email}",
  "phone": "${phone}",
  "location": "${location}",
  "targetJobRole": "${targetJobRole || ""}",
  "summary": "Impactful ATS professional summary...",
  "skillCategories": [
    {
      "category": "Category Name (e.g. Languages & Frameworks)",
      "skills": ["Skill1", "Skill2"]
    }
  ],
  "workExperience": [
    {
      "id": "item_id",
      "jobTitle": "Job Title",
      "companyName": "Company Name",
      "employmentType": "Full-time",
      "startDate": "YYYY-MM",
      "endDate": "YYYY-MM or Present",
      "isCurrent": true,
      "bulletPoints": [
        "Action verb + what was done + technologies used + outcome"
      ]
    }
  ],
  "internships": [
    {
      "id": "item_id",
      "jobTitle": "Intern Role",
      "companyName": "Company Name",
      "startDate": "YYYY-MM",
      "endDate": "YYYY-MM",
      "isCurrent": false,
      "bulletPoints": [
        "Action verb + what was done + technologies used"
      ]
    }
  ],
  "projects": [
    {
      "id": "item_id",
      "title": "Project Title",
      "role": "Role",
      "technologies": ["Tech1", "Tech2"],
      "link": "https://...",
      "bulletPoints": [
        "Technical achievement / feature bullet point"
      ]
    }
  ],
  "education": [
    {
      "id": "item_id",
      "degree": "Degree",
      "institution": "Institution",
      "fieldOfStudy": "Field",
      "startYear": 2020,
      "endYear": 2024,
      "grade": "Grade/CGPA if provided"
    }
  ],
  "certifications": [
    {
      "name": "Certification Name",
      "organization": "Issuing Org",
      "issueDate": "YYYY-MM",
      "credentialUrl": ""
    }
  ],
  "achievements": [
    "Achievement point..."
  ],
  "languages": [
    {
      "name": "Language",
      "proficiency": "Native / Fluent / Intermediate"
    }
  ]
}`;
        let lastErrorText = "";
        for (const modelName of candidateModels) {
            const controller = new AbortController();
            const timeoutId = setTimeout(() => controller.abort(), 35000);
            try {
                const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${modelName}:generateContent?key=${apiKey}`, {
                    method: "POST",
                    headers: { "Content-Type": "application/json" },
                    signal: controller.signal,
                    body: JSON.stringify({
                        contents: [{ parts: [{ text: prompt }] }],
                        generationConfig: {
                            temperature: 0.5,
                            responseMimeType: "application/json",
                        },
                    }),
                });
                clearTimeout(timeoutId);
                if (response.ok) {
                    const responseData = await response.json();
                    const candidate = (_b = responseData === null || responseData === void 0 ? void 0 : responseData.candidates) === null || _b === void 0 ? void 0 : _b[0];
                    const finishReason = candidate === null || candidate === void 0 ? void 0 : candidate.finishReason;
                    const blockReason = (_c = responseData === null || responseData === void 0 ? void 0 : responseData.promptFeedback) === null || _c === void 0 ? void 0 : _c.blockReason;
                    if (blockReason || (finishReason && finishReason !== "STOP" && finishReason !== "MAX_TOKENS")) {
                        console.warn(`[generateAiCv] Model ${modelName} returned blocked/non-STOP status: blockReason=${blockReason}, finishReason=${finishReason}`);
                        lastErrorText = `HTTP 200 response blocked (blockReason: ${blockReason || "none"}, finishReason: ${finishReason || "none"})`;
                        continue;
                    }
                    const responseText = (_f = (_e = (_d = candidate === null || candidate === void 0 ? void 0 : candidate.content) === null || _d === void 0 ? void 0 : _d.parts) === null || _e === void 0 ? void 0 : _e[0]) === null || _f === void 0 ? void 0 : _f.text;
                    if (responseText && typeof responseText === "string") {
                        let cleanJson = responseText.trim();
                        cleanJson = cleanJson
                            .replace(/^```json\s*/i, "")
                            .replace(/^```\s*/, "")
                            .replace(/\s*```$/, "")
                            .trim();
                        const firstBrace = cleanJson.indexOf("{");
                        const lastBrace = cleanJson.lastIndexOf("}");
                        if (firstBrace !== -1 && lastBrace !== -1 && lastBrace > firstBrace) {
                            cleanJson = cleanJson.substring(firstBrace, lastBrace + 1);
                        }
                        const parsedCv = JSON.parse(cleanJson);
                        console.log(`[generateAiCv] Successfully generated ATS CV for candidate ${userId} with model ${modelName}`);
                        return {
                            success: true,
                            cvData: parsedCv,
                        };
                    }
                }
                else {
                    lastErrorText = await response.text().catch(() => "");
                    console.warn(`[generateAiCv] Model ${modelName} returned status ${response.status}: ${lastErrorText}`);
                }
            }
            catch (err) {
                clearTimeout(timeoutId);
                console.warn(`[generateAiCv] Exception trying model ${modelName}:`, err);
            }
        }
        console.error("[generateAiCv] All Gemini models failed. Last error:", lastErrorText);
        throw new https_1.HttpsError("unavailable", "AI CV generation is currently unavailable. Please try again shortly.");
    }
    catch (error) {
        if (error instanceof https_1.HttpsError) {
            throw error;
        }
        console.error("Unhandled error in generateAiCv:", error);
        throw new https_1.HttpsError("internal", error.message || "An error occurred while generating the CV.");
    }
});
exports.generateCvSection = (0, https_1.onCall)({ secrets: ["GEMINI_API_KEY"], region: "us-central1", timeoutSeconds: 60, memory: "512MiB" }, async (request) => {
    var _a, _b, _c, _d;
    if (!request.auth) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in to regenerate a CV section.");
    }
    const userId = request.auth.uid;
    const db = admin.firestore();
    try {
        // Entitlement Verification (Paid Subscription required for regenerating sections)
        const entitlement = await (0, entitlement_1.verifyCandidateEntitlement)(userId, db);
        if (!entitlement.hasAccess || entitlement.reason !== "valid_paid") {
            throw new https_1.HttpsError("permission-denied", "An active Premium subscription is required to regenerate CV sections. Free trial does not include this feature.");
        }
        const data = request.data;
        if (!data || !data.section) {
            throw new https_1.HttpsError("invalid-argument", "Missing section in request payload.");
        }
        const { section, sectionData, targetJobRole } = data;
        const apiKey = (process.env.GEMINI_API_KEY || "").trim();
        if (!apiKey) {
            throw new https_1.HttpsError("failed-precondition", "AI service misconfigured.");
        }
        let prompt = "";
        if (section === "summary") {
            prompt = `As an ATS resume specialist, write a compelling, 3-4 sentence ATS-optimized professional summary for a candidate targeting the role "${targetJobRole || "Software Professional"}".
Context / Skills / Experience: ${JSON.stringify(sectionData || {})}
Rules: Do NOT invent experience or skills. Use strong action-oriented language. Return JSON: { "summary": "..." }`;
        }
        else if (section === "experience" || section === "internship") {
            prompt = `As an ATS resume specialist, generate 3-4 high-impact, ATS-optimized bullet points for this work experience entry:
Role: "${(sectionData === null || sectionData === void 0 ? void 0 : sectionData.jobTitle) || ""}", Company: "${(sectionData === null || sectionData === void 0 ? void 0 : sectionData.companyName) || ""}".
Details: "${(sectionData === null || sectionData === void 0 ? void 0 : sectionData.description) || ""}".
Rules: Start each bullet with a strong action verb (Developed, Architected, Spearheaded, Automated). Emphasize technologies and deliverables. Do not invent metrics or facts. Return JSON: { "bulletPoints": ["...", "..."] }`;
        }
        else if (section === "project") {
            prompt = `As an ATS resume specialist, generate 2-3 technical, high-impact bullet points for this project:
Title: "${(sectionData === null || sectionData === void 0 ? void 0 : sectionData.title) || ""}", Role: "${(sectionData === null || sectionData === void 0 ? void 0 : sectionData.role) || ""}", Tech Stack: "${((sectionData === null || sectionData === void 0 ? void 0 : sectionData.technologies) || []).join(", ")}".
Description: "${(sectionData === null || sectionData === void 0 ? void 0 : sectionData.description) || ""}".
Rules: Highlight architecture, implementation, and features without fabricating facts. Return JSON: { "bulletPoints": ["...", "..."] }`;
        }
        else if (section === "skills") {
            prompt = `As an ATS resume specialist, categorize the following list of skills into clean ATS categories (e.g. Languages & Frameworks, Developer Tools, Databases & Cloud):
Skills: ${JSON.stringify((sectionData === null || sectionData === void 0 ? void 0 : sectionData.skills) || [])}
Target Role: "${targetJobRole || ""}"
Return JSON: { "skillCategories": [ { "category": "...", "skills": ["..."] } ] }`;
        }
        else {
            throw new https_1.HttpsError("invalid-argument", `Unsupported section: ${section}`);
        }
        const candidateModels = getCandidateModels(process.env.GEMINI_MODEL);
        let lastErrorText = "";
        for (const modelName of candidateModels) {
            const controller = new AbortController();
            const timeoutId = setTimeout(() => controller.abort(), 20000);
            try {
                const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${modelName}:generateContent?key=${apiKey}`, {
                    method: "POST",
                    headers: { "Content-Type": "application/json" },
                    signal: controller.signal,
                    body: JSON.stringify({
                        contents: [{ parts: [{ text: prompt }] }],
                        generationConfig: {
                            temperature: 0.5,
                            responseMimeType: "application/json",
                        },
                    }),
                });
                clearTimeout(timeoutId);
                if (response.ok) {
                    const responseData = await response.json();
                    const candidate = (_a = responseData === null || responseData === void 0 ? void 0 : responseData.candidates) === null || _a === void 0 ? void 0 : _a[0];
                    const responseText = (_d = (_c = (_b = candidate === null || candidate === void 0 ? void 0 : candidate.content) === null || _b === void 0 ? void 0 : _b.parts) === null || _c === void 0 ? void 0 : _c[0]) === null || _d === void 0 ? void 0 : _d.text;
                    if (responseText && typeof responseText === "string") {
                        let cleanJson = responseText.trim()
                            .replace(/^```json\s*/i, "")
                            .replace(/^```\s*/, "")
                            .replace(/\s*```$/, "")
                            .trim();
                        const firstBrace = cleanJson.indexOf("{");
                        const lastBrace = cleanJson.lastIndexOf("}");
                        if (firstBrace !== -1 && lastBrace !== -1 && lastBrace > firstBrace) {
                            cleanJson = cleanJson.substring(firstBrace, lastBrace + 1);
                        }
                        const parsed = JSON.parse(cleanJson);
                        return { success: true, data: parsed };
                    }
                }
                else {
                    lastErrorText = await response.text().catch(() => "");
                }
            }
            catch (err) {
                clearTimeout(timeoutId);
            }
        }
        throw new https_1.HttpsError("unavailable", "Failed to regenerate section. Last error: " + lastErrorText);
    }
    catch (error) {
        if (error instanceof https_1.HttpsError)
            throw error;
        throw new https_1.HttpsError("internal", error.message || "Error regenerating section.");
    }
});
//# sourceMappingURL=ai_cv.js.map