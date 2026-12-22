"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __exportStar = (this && this.__exportStar) || function(m, exports) {
    for (var p in m) if (p !== "default" && !Object.prototype.hasOwnProperty.call(exports, p)) __createBinding(exports, m, p);
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.onJobWritten = exports.onJobApplicationWritten = exports.startCandidateFreeTrial = exports.onCandidateCreated = exports.getCareerReadinessGuidance = exports.loginWithPhoneOtp = exports.syncVerifiedPhone = exports.reconcileMyPayments = exports.confirmRazorpayPayment = exports.verifyEmailOtp = exports.sendEmailOtp = exports.verifyRazorpayPayment = exports.createRazorpayOrder = exports.deleteUserAccount = exports.getRelatedSkills = exports.generateAssessmentQuestions = exports.enhanceText = exports.bulkPostJobs = exports.generateJobDescription = exports.onMessageCreated = void 0;
exports.sanitizeEnhancedText = sanitizeEnhancedText;
exports.sanitizeGeminiJson = sanitizeGeminiJson;
exports.sanitizeAssessmentQuestions = sanitizeAssessmentQuestions;
exports.classifyGeminiError = classifyGeminiError;
exports.calculateRequestTimeout = calculateRequestTimeout;
exports.calculateSafeDelay = calculateSafeDelay;
exports.getCandidateModels = getCandidateModels;
exports.extractCandidateAssessmentContext = extractCandidateAssessmentContext;
exports.inferDomainFromText = inferDomainFromText;
exports.inferAssessmentDomain = inferAssessmentDomain;
exports.buildAssessmentPrompt = buildAssessmentPrompt;
exports.isQuestionRelevantToSkillAndDomain = isQuestionRelevantToSkillAndDomain;
exports.validateAndFilterAssessmentQuestions = validateAndFilterAssessmentQuestions;
exports.buildRelatedSkillsPrompt = buildRelatedSkillsPrompt;
exports.handleGenerateAssessmentQuestions = handleGenerateAssessmentQuestions;
exports.handleGetRelatedSkills = handleGetRelatedSkills;
exports.generateStructuredFallbackGuidance = generateStructuredFallbackGuidance;
exports.handleGetCareerReadinessGuidance = handleGetCareerReadinessGuidance;
exports.executeAuthoritativeRecount = executeAuthoritativeRecount;
exports.recountCompanyApplicants = recountCompanyApplicants;
const crypto = require("crypto");
const nodemailer = require("nodemailer");
const firestore_1 = require("firebase-functions/v2/firestore");
const https_1 = require("firebase-functions/v2/https");
const admin = require("firebase-admin");
const entitlement_1 = require("./entitlement");
const razorpay_helpers_1 = require("./razorpay_helpers");
const ai_usage_1 = require("./ai_usage");
const account_deletion_1 = require("./account_deletion");
admin.initializeApp();
const db = admin.firestore();
async function sendOtpEmail(toEmail, otpCode) {
    const smtpHost = process.env.SMTP_HOST || "smtp.gmail.com";
    const smtpPort = parseInt(process.env.SMTP_PORT || "465");
    const smtpUser = process.env.SMTP_USER || process.env.EMAIL_USER || "";
    const smtpPass = process.env.SMTP_PASS || process.env.EMAIL_PASS || "";
    if (!smtpUser || !smtpPass) {
        console.error(`[sendOtpEmail] SMTP credentials (SMTP_USER/SMTP_PASS) not configured in environment.`);
        return false;
    }
    const transporter = nodemailer.createTransport({
        host: smtpHost,
        port: smtpPort,
        secure: smtpPort === 465,
        auth: {
            user: smtpUser,
            pass: smtpPass,
        },
    });
    const mailOptions = {
        from: `"TalentBay Security" <${smtpUser}>`,
        to: toEmail,
        subject: "Your TalentBay Email Verification Code",
        html: `
      <div style="font-family: Arial, sans-serif; padding: 20px; color: #333;">
        <h2 style="color: #008080;">Verify Your Email Address</h2>
        <p>Thank you for registering with TalentBay Candidate App.</p>
        <p>Your 6-digit email verification code is:</p>
        <div style="font-size: 32px; font-weight: bold; letter-spacing: 5px; color: #008080; margin: 20px 0;">
          ${otpCode}
        </div>
        <p>This code will expire in 10 minutes. If you did not request this, please ignore this email.</p>
        <br/>
        <p>Best regards,<br/>The TalentBay Team</p>
      </div>
    `,
    };
    try {
        await transporter.sendMail(mailOptions);
        console.log(`[sendOtpEmail] Verification email successfully sent to ${toEmail}`);
        return true;
    }
    catch (err) {
        console.error(`[sendOtpEmail] Error sending email to ${toEmail}:`, err);
        return false;
    }
}
exports.onMessageCreated = (0, firestore_1.onDocumentCreated)("chats/{chatId}/messages/{messageId}", async (event) => {
    var _a, _b, _c, _d, _e, _f, _g, _h, _j;
    const snap = event.data;
    if (!snap)
        return;
    const defaultIcon = "https://cdn-icons-png.flaticon.com/512/149/149071.png";
    const newMessage = snap.data();
    const chatId = event.params.chatId;
    const senderId = newMessage.senderId;
    // content might be encrypted, but could be useful if decrypted later. Ignoring for now.
    // const content = newMessage.content;
    try {
        // 1. Get Chat details to find the recipient
        const chatDoc = await db.collection("chats").doc(chatId).get();
        if (!chatDoc.exists) {
            console.log("Chat document not found:", chatId);
            return null;
        }
        const chatData = chatDoc.data();
        // Assuming chat string stores both UIDs or has candidateId and recruiterId
        const candidateId = chatData.candidateId;
        const recruiterId = chatData.recruiterId;
        if (!candidateId || !recruiterId) {
            console.log("Missing participant IDs in chat");
            return null;
        }
        const isSenderRecruiter = senderId === recruiterId;
        const recipientId = isSenderRecruiter ? candidateId : recruiterId;
        // 2. Get sender profile for name and image
        let senderName = "User";
        let senderImageUrl = defaultIcon;
        let jobTitle = "Job";
        if (chatData.jobId) {
            try {
                const jobDoc = await db.collection("jobs").doc(chatData.jobId).get();
                if (jobDoc.exists) {
                    jobTitle = ((_a = jobDoc.data()) === null || _a === void 0 ? void 0 : _a.roleName) || "Job";
                }
            }
            catch (e) { }
        }
        if (isSenderRecruiter) {
            const recruiterDoc = await db.collection("recruiters").doc(senderId).get();
            if (recruiterDoc.exists) {
                senderName = ((_b = recruiterDoc.data()) === null || _b === void 0 ? void 0 : _b.fullName) || "Recruiter";
                senderImageUrl = ((_c = recruiterDoc.data()) === null || _c === void 0 ? void 0 : _c.photoUrl) || defaultIcon;
            }
        }
        else {
            const candidateDoc = await db.collection("candidates").doc(senderId).get();
            if (candidateDoc.exists) {
                senderName = ((_d = candidateDoc.data()) === null || _d === void 0 ? void 0 : _d.firstName)
                    ? `${(_e = candidateDoc.data()) === null || _e === void 0 ? void 0 : _e.firstName} ${(_f = candidateDoc.data()) === null || _f === void 0 ? void 0 : _f.lastName}`.trim()
                    : "Candidate";
                senderImageUrl = ((_g = candidateDoc.data()) === null || _g === void 0 ? void 0 : _g.photoUrl) || defaultIcon;
            }
        }
        // 3. Get recipient FCM Token
        let fcmToken = null;
        if (isSenderRecruiter) {
            // Recipient is candidate
            const candidateDoc = await db.collection("candidates").doc(recipientId).get();
            fcmToken = (_h = candidateDoc.data()) === null || _h === void 0 ? void 0 : _h.fcmToken;
        }
        else {
            // Recipient is recruiter
            const recruiterDoc = await db.collection("recruiters").doc(recipientId).get();
            fcmToken = (_j = recruiterDoc.data()) === null || _j === void 0 ? void 0 : _j.fcmToken;
        }
        // 4. Also write to notification_recruter / notification_candidate if needed
        // (The Flutter app is already listening to these collections)
        if (isSenderRecruiter) {
            // Create for candidate
            await db.collection("notification_candidate").add({
                userId: recipientId,
                type: 'message',
                title: `New Message from ${senderName}`,
                content: 'You have received a new message.',
                timestamp: admin.firestore.FieldValue.serverTimestamp(),
                isRead: false,
                payloadId: chatId,
                jobId: chatData.jobId,
                candidateId: candidateId,
                recruiterId: recruiterId,
            });
        }
        else {
            // Create for recruiter
            await db.collection("notification_recruter").add({
                recruiterId: recipientId,
                type: 'message',
                title: `New Message from ${senderName}`,
                content: 'You have received a new message.',
                timestamp: admin.firestore.FieldValue.serverTimestamp(),
                isRead: false,
                payloadId: chatId,
                jobId: chatData.jobId,
                candidateId: candidateId,
                candidateName: senderName,
                candidateImageUrl: senderImageUrl,
                jobTitle: jobTitle
            });
        }
        if (!fcmToken) {
            console.log(`No FCM token found for user ${recipientId}`);
            return null;
        }
        // 5. Send FCM Push Notification
        const payload = {
            notification: {
                title: `New Message from ${senderName}`,
                body: 'You have received a new message.',
                image: senderImageUrl,
            },
            data: {
                click_action: "FLUTTER_NOTIFICATION_CLICK",
                type: "chat",
                chatId: chatId,
                senderName: senderName,
                otherUserId: senderId,
            },
            token: fcmToken,
        };
        await admin.messaging().send(payload);
        console.log(`Successfully sent notification to ${recipientId}`);
    }
    catch (error) {
        console.error("Error processing notification:", error);
    }
    return null;
});
exports.generateJobDescription = (0, https_1.onCall)({ secrets: ["GEMINI_API_KEY"] }, async (request) => {
    var _a, _b, _c, _d, _e;
    // 1. Authentication Check
    if (!request.auth) {
        throw new https_1.HttpsError("unauthenticated", "The function must be called while authenticated.");
    }
    const userId = request.auth.uid;
    try {
        // 2. Authorization Check (Recruiter only)
        const recruiterDoc = await db.collection("recruiters").doc(userId).get();
        if (!recruiterDoc.exists) {
            throw new https_1.HttpsError("permission-denied", "Only authenticated recruiters are authorized to generate job descriptions.");
        }
        // 3. Payload and Input Validation
        const data = request.data;
        if (!data) {
            throw new https_1.HttpsError("invalid-argument", "Missing request payload.");
        }
        const { role, skills } = data;
        if (!role || typeof role !== "string" || role.trim().length === 0) {
            throw new https_1.HttpsError("invalid-argument", "Role is required and must be a non-empty string.");
        }
        if (role.length > 100) {
            throw new https_1.HttpsError("invalid-argument", "Job role is too long (maximum 100 characters).");
        }
        if (!skills || !Array.isArray(skills)) {
            throw new https_1.HttpsError("invalid-argument", "Skills must be provided as a list.");
        }
        if (skills.length > 20) {
            throw new https_1.HttpsError("invalid-argument", "Too many skills provided (maximum 20).");
        }
        for (let i = 0; i < skills.length; i++) {
            const skill = skills[i];
            if (typeof skill !== "string") {
                throw new https_1.HttpsError("invalid-argument", `Skill at index ${i} must be a string.`);
            }
            if (skill.trim().length === 0) {
                throw new https_1.HttpsError("invalid-argument", `Skill at index ${i} cannot be empty.`);
            }
            if (skill.length > 50) {
                throw new https_1.HttpsError("invalid-argument", `Skill "${skill}" is too long (maximum 50 characters).`);
            }
        }
        // 4. Secure API Key Retrieval
        const apiKey = (process.env.GEMINI_API_KEY || "").trim();
        if (!apiKey) {
            console.error("GEMINI_API_KEY secret is not configured on the backend.");
            throw new https_1.HttpsError("failed-precondition", "AI service is currently misconfigured.");
        }
        // 5. Configurable Model Name (Default to gemini-1.5-flash)
        const model = process.env.GEMINI_MODEL || "gemini-1.5-flash";
        const companyName = String(data.companyName || "").trim();
        const experience = String(data.experience || "").trim();
        const location = String(data.location || "").trim();
        const qualificationLevel = String(data.qualificationLevel || "").trim();
        const qualificationDetails = String(data.qualificationDetails || "").trim();
        const styleVariation = typeof data.styleVariation === "number" ? Math.abs(data.styleVariation) % 5 : 0;
        const styles = [
            "Impact & Mission-Driven: Focus on strategic outcomes, purpose, high-value deliverables, and measurable organizational impact.",
            "Growth & Ownership-Focused: Focus on autonomy, technical ownership, initiative, high agency, and building solutions from end-to-end.",
            "Pragmatic & Craftsmanship-Centered: Focus on technical rigor, clean standards, precision, disciplined execution, and deep problem analysis.",
            "Collaborative & Culture-Centered: Focus on synergy, inclusive cross-functional partnerships, transparent communication, and team dynamics.",
            "Modern Innovation & Agile Execution: Focus on modern tooling, rapid iteration, agility, future-readiness, and modern workflows.",
        ];
        const chosenStyle = styles[styleVariation] || styles[0];
        const companyContext = companyName ? ` at ${companyName}` : "";
        const locContext = location ? ` in ${location}` : "";
        const expContext = experience ? ` Required experience: ${experience}.` : "";
        const qualContext = qualificationLevel
            ? ` Preferred qualification: ${qualificationLevel}${qualificationDetails ? ` (${qualificationDetails})` : ""}.`
            : "";
        const prompt = `You are an expert talent acquisition director crafting a distinct, compelling, and professional job posting.

Job Role: "${role.trim()}"${companyContext}${locContext}
Key Skills: ${skills.map(s => s.trim()).join(', ')}
${expContext}${qualContext}

WRITING STYLE & PERSPECTIVE GUIDELINES:
Strictly adopt this specific style: "${chosenStyle}"

CRITICAL ANTI-REPETITION MANDATES:
1. Under NO circumstances should you start the introduction with cliché phrases such as:
   - "We are looking for an experienced..."
   - "We are seeking a talented/passionate..."
   - "We are hiring a..."
   - "Are you a passionate...?"
   - "In this role, you will be responsible for..."
2. Use a unique, engaging introductory sentence structure that directly embodies the assigned writing style.
3. In the requirements section, avoid repetitive sentences like "Proven experience working as a...". Instead, adapt the experience phrasing to match the required experience level (${experience || "relevant experience"}) and role naturally.
4. Key Responsibilities: Provide 5-6 concrete, role-specific day-to-day responsibilities matching the actual domain of a "${role.trim()}" (e.g. do not give software coding tasks to marketing/sales/finance/clinical roles). Use varied action verbs.
5. Requirements: Provide 5-6 clear qualifications, competencies, and practical skill proficiencies.

Please provide the output in the following JSON format ONLY, without any markdown formatting block:
{
  "description": "A compelling, distinct 3-4 sentence job overview reflecting the assigned style and perspective.",
  "responsibilities": ["Specific Responsibility 1", "Specific Responsibility 2", "Specific Responsibility 3", "Specific Responsibility 4", "Specific Responsibility 5"],
  "requirements": ["Specific Requirement 1", "Specific Requirement 2", "Specific Requirement 3", "Specific Requirement 4", "Specific Requirement 5"]
}`;
        // 6. Invoke Gemini API via standard Fetch
        const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${apiKey}`, {
            method: "POST",
            headers: {
                "Content-Type": "application/json",
            },
            body: JSON.stringify({
                contents: [
                    {
                        parts: [
                            {
                                text: prompt,
                            },
                        ],
                    },
                ],
                generationConfig: {
                    responseMimeType: "application/json",
                    temperature: 0.75,
                },
            }),
        });
        if (!response.ok) {
            const errText = await response.text().catch(() => "");
            console.error(`Gemini API returned status ${response.status}: ${errText}`);
            throw new https_1.HttpsError("internal", "Failed to generate job description from AI service.");
        }
        const responseData = await response.json();
        const responseText = (_e = (_d = (_c = (_b = (_a = responseData === null || responseData === void 0 ? void 0 : responseData.candidates) === null || _a === void 0 ? void 0 : _a[0]) === null || _b === void 0 ? void 0 : _b.content) === null || _c === void 0 ? void 0 : _c.parts) === null || _d === void 0 ? void 0 : _d[0]) === null || _e === void 0 ? void 0 : _e.text;
        if (!responseText || typeof responseText !== "string") {
            console.error("Gemini API response did not contain text content:", JSON.stringify(responseData));
            throw new https_1.HttpsError("internal", "Received invalid output format from AI service.");
        }
        // 7. Parse and Validate Response format
        let cleanJson = responseText.trim();
        if (cleanJson.startsWith("```")) {
            cleanJson = cleanJson
                .replace(/^```json\s*/i, "")
                .replace(/^```\s*/, "")
                .replace(/```$/, "")
                .trim();
        }
        let parsedData;
        try {
            parsedData = JSON.parse(cleanJson);
        }
        catch (e) {
            console.error("Failed to parse Gemini response as JSON. Raw text:", responseText, "Error:", e);
            throw new https_1.HttpsError("internal", "AI generated a malformed response format. Please try again.");
        }
        const description = parsedData.description;
        const responsibilities = parsedData.responsibilities;
        const requirements = parsedData.requirements;
        if (typeof description !== "string" || !description.trim()) {
            console.error("Parsed response missing description field:", parsedData);
            throw new https_1.HttpsError("internal", "AI description was empty or malformed.");
        }
        if (!Array.isArray(responsibilities)) {
            console.error("Parsed response responsibilities field is not an array:", parsedData);
            throw new https_1.HttpsError("internal", "AI responsibilities were empty or malformed.");
        }
        if (!Array.isArray(requirements)) {
            console.error("Parsed response requirements field is not an array:", parsedData);
            throw new https_1.HttpsError("internal", "AI requirements were empty or malformed.");
        }
        return {
            description: description.trim(),
            responsibilities: responsibilities.map((r) => String(r).trim()).filter(Boolean),
            requirements: requirements.map((r) => String(r).trim()).filter(Boolean),
        };
    }
    catch (error) {
        // Avoid leaking internal errors (except HttpsError which is intentional)
        if (error instanceof https_1.HttpsError) {
            throw error;
        }
        console.error("Unhandled error in generateJobDescription:", error);
        throw new https_1.HttpsError("internal", "An error occurred while generating the job description.");
    }
});
exports.bulkPostJobs = (0, https_1.onCall)(async (request) => {
    var _a, _b, _c, _d, _e, _f, _g, _h, _j, _k;
    // 1. Authentication Check
    if (!request.auth) {
        throw new https_1.HttpsError("unauthenticated", "The function must be called while authenticated.");
    }
    const userId = request.auth.uid;
    const { jobs } = request.data;
    if (!jobs || !Array.isArray(jobs)) {
        throw new https_1.HttpsError("invalid-argument", "Jobs list must be provided as an array.");
    }
    try {
        // 2. Role check in users collection
        const userDoc = await db.collection("users").doc(userId).get();
        if (!userDoc.exists || ((_a = userDoc.data()) === null || _a === void 0 ? void 0 : _a.role) !== "recruiter") {
            throw new https_1.HttpsError("permission-denied", "Unauthorized. Only recruiters can perform this action.");
        }
        // 3. Fetch recruiter profile and verify subscription
        const recruiterDoc = await db.collection("recruiters").doc(userId).get();
        if (!recruiterDoc.exists) {
            throw new https_1.HttpsError("permission-denied", "Recruiter profile details not found.");
        }
        const recruiterData = recruiterDoc.data() || {};
        const isSubscribed = recruiterData.isSubscribed || false;
        const companyId = recruiterData.companyId || "";
        if (!isSubscribed) {
            throw new https_1.HttpsError("permission-denied", "Your account is not subscribed. Bulk job posting is disabled.");
        }
        if (!companyId) {
            throw new https_1.HttpsError("failed-precondition", "Recruiter is not linked to any company profile.");
        }
        // 4. Fetch company profile to retrieve name & logo
        const companyDoc = await db.collection("companies").doc(companyId).get();
        let companyName = "";
        let companyLogoUrl = "";
        if (companyDoc.exists) {
            const companyData = companyDoc.data() || {};
            companyName = companyData.companyName || "";
            companyLogoUrl = companyData.logoUrl || companyData.companyLogoUrl || "";
        }
        // 5. Generate and batch write jobs
        const postedAt = admin.firestore.Timestamp.now();
        const expiresAt = admin.firestore.Timestamp.fromDate(new Date(postedAt.toDate().getTime() + 30 * 24 * 60 * 60 * 1000));
        const batch = db.batch();
        let count = 0;
        for (const job of jobs) {
            const jobId = db.collection("jobs").doc().id;
            const jobDocData = {
                jobId: jobId,
                companyId: companyId,
                recruiterId: userId,
                roleId: "custom",
                roleName: job.roleName || "",
                designationId: "custom",
                designationName: job.roleName || "",
                experienceLevel: job.experienceLevel || "Fresher",
                employmentType: job.employmentType || "Full-Time",
                workMode: job.workMode || "Onsite",
                jobLocation: {
                    city: ((_b = job.jobLocation) === null || _b === void 0 ? void 0 : _b.city) || "",
                    state: ((_c = job.jobLocation) === null || _c === void 0 ? void 0 : _c.state) || "",
                    country: ((_d = job.jobLocation) === null || _d === void 0 ? void 0 : _d.country) || "",
                },
                vacancies: parseInt(job.vacancies) || 1,
                officeCount: parseInt(job.officeCount) || 1,
                experienceRequired: {
                    minYears: parseInt((_e = job.experienceRequired) === null || _e === void 0 ? void 0 : _e.minYears) || 0,
                    maxYears: parseInt((_f = job.experienceRequired) === null || _f === void 0 ? void 0 : _f.maxYears) || 0,
                },
                salary: {
                    min: parseFloat((_g = job.salary) === null || _g === void 0 ? void 0 : _g.min) || 0.0,
                    max: parseFloat((_h = job.salary) === null || _h === void 0 ? void 0 : _h.max) || 0.0,
                    currency: ((_j = job.salary) === null || _j === void 0 ? void 0 : _j.currency) || "INR",
                    type: ((_k = job.salary) === null || _k === void 0 ? void 0 : _k.type) || "CTC",
                },
                skillsRequired: Array.isArray(job.skillsRequired) ? job.skillsRequired : [],
                mustHaveSkills: [],
                niceToHaveSkills: [],
                jobDescription: job.jobDescription || "",
                responsibilities: Array.isArray(job.responsibilities) ? job.responsibilities : [],
                requirements: Array.isArray(job.requirements) ? job.requirements : [],
                interviewProcess: [],
                extraQuestions: [],
                status: "active",
                visibility: "public",
                postedAt: postedAt,
                expiresAt: expiresAt,
                companyName: companyName,
                companyLogoUrl: companyLogoUrl,
            };
            const jobRef = db.collection("jobs").doc(jobId);
            batch.set(jobRef, jobDocData);
            count++;
        }
        if (count > 0) {
            await batch.commit();
        }
        return {
            success: true,
            successCount: count,
            message: "Successfully created job posts.",
        };
    }
    catch (error) {
        if (error instanceof https_1.HttpsError) {
            throw error;
        }
        console.error("Unhandled error in bulkPostJobs:", error);
        throw new https_1.HttpsError("internal", `An error occurred while bulk posting: ${error.message}`);
    }
});
function sanitizeEnhancedText(text) {
    if (!text || typeof text !== "string")
        return "";
    let clean = text.trim();
    if (clean.startsWith("```")) {
        clean = clean
            .replace(/^```[a-zA-Z]*\s*/, "")
            .replace(/```$/, "")
            .trim();
    }
    if (clean.startsWith('"') && clean.endsWith('"') && clean.length >= 2) {
        clean = clean.slice(1, -1).trim();
    }
    return clean;
}
exports.enhanceText = (0, https_1.onCall)({ secrets: ["GEMINI_API_KEY"], region: "us-central1", timeoutSeconds: 60 }, async (request) => {
    var _a, _b, _c, _d, _e, _f;
    // 1. Authentication Check
    if (!request.auth) {
        throw new https_1.HttpsError("unauthenticated", "The function must be called while authenticated.");
    }
    const userId = request.auth.uid;
    try {
        // 2. Authorization Check (Candidate verification)
        const candidateDoc = await db.collection("candidates").doc(userId).get();
        const userDoc = await db.collection("users").doc(userId).get();
        const isCandidate = candidateDoc.exists || (userDoc.exists && ((_a = userDoc.data()) === null || _a === void 0 ? void 0 : _a.role) === "candidate");
        if (!isCandidate) {
            throw new https_1.HttpsError("permission-denied", "Candidate profile not found or unauthorized.");
        }
        // 2b. Entitlement Verification (Paid Subscription Required)
        const entitlement = await (0, entitlement_1.verifyCandidateEntitlement)(userId, db);
        if (!entitlement.hasAccess) {
            throw new https_1.HttpsError("permission-denied", "An active subscription is required to enhance profile descriptions.");
        }
        // 3. Payload and Input Validation
        const data = request.data;
        if (!data) {
            throw new https_1.HttpsError("invalid-argument", "Missing request payload.");
        }
        const { text, type, context } = data;
        if (!text || typeof text !== "string" || text.trim().length === 0) {
            throw new https_1.HttpsError("invalid-argument", "Text is required and must be a non-empty string.");
        }
        if (text.length > 4000) {
            throw new https_1.HttpsError("invalid-argument", "Input text is too long (maximum 4000 characters).");
        }
        const title = (context === null || context === void 0 ? void 0 : context.title) && typeof context.title === "string" ? context.title.slice(0, 200).trim() : "";
        const company = (context === null || context === void 0 ? void 0 : context.company) && typeof context.company === "string" ? context.company.slice(0, 200).trim() : "";
        const role = (context === null || context === void 0 ? void 0 : context.role) && typeof context.role === "string" ? context.role.slice(0, 200).trim() : "";
        let prompt = "";
        if (type === "summary") {
            prompt = `Enhance this professional summary/bio for a candidate job profile. Headline: "${title}". Current Description: "${text.trim()}". Make it compelling, professional, and highlight key strengths. Return ONLY the enhanced description text without markdown blocks, commentary, or quotes.`;
        }
        else if (type === "experience") {
            prompt = `Enhance this job description for a candidate resume. Job Title: "${title}", Company: "${company}". Current Description: "${text.trim()}". Make it professional, focusing on achievements and responsibilities. Return ONLY the enhanced description text without markdown blocks, commentary, or quotes.`;
        }
        else if (type === "project") {
            prompt = `Enhance this project description for a candidate portfolio. Title: "${title}", Role: "${role}". Current Description: "${text.trim()}". Make it professional, highlighting technical challenges and outcomes. Return ONLY the enhanced description text without markdown blocks, commentary, or quotes.`;
        }
        else {
            prompt = `Enhance the following professional description for a resume/portfolio profile. Text: "${text.trim()}". Make it concise, professional, and impactful. Return ONLY the enhanced text without markdown blocks, commentary, or quotes.`;
        }
        // 4. Secure API Key Retrieval
        const apiKey = (process.env.GEMINI_API_KEY || "").trim();
        if (!apiKey) {
            console.error("GEMINI_API_KEY secret is not configured on the backend.");
            throw new https_1.HttpsError("failed-precondition", "AI service is currently misconfigured.");
        }
        // 5. Centrally Managed Active Models (Verified against Google API)
        const candidateModels = getCandidateModels(process.env.GEMINI_MODEL);
        let lastErrorText = "";
        for (const modelName of candidateModels) {
            const controller = new AbortController();
            const timeoutId = setTimeout(() => controller.abort(), 20000);
            try {
                const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${modelName}:generateContent?key=${apiKey}`, {
                    method: "POST",
                    headers: {
                        "Content-Type": "application/json",
                    },
                    signal: controller.signal,
                    body: JSON.stringify({
                        contents: [
                            {
                                parts: [
                                    {
                                        text: prompt,
                                    },
                                ],
                            },
                        ],
                        generationConfig: {
                            temperature: 0.7,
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
                        console.warn(`[enhanceText] Model ${modelName} returned HTTP 200 with blocked status: blockReason=${blockReason}, finishReason=${finishReason}`);
                        lastErrorText = `HTTP 200 response blocked (blockReason: ${blockReason || "none"}, finishReason: ${finishReason || "none"})`;
                        continue;
                    }
                    const responseText = (_f = (_e = (_d = candidate === null || candidate === void 0 ? void 0 : candidate.content) === null || _d === void 0 ? void 0 : _d.parts) === null || _e === void 0 ? void 0 : _e[0]) === null || _f === void 0 ? void 0 : _f.text;
                    if (responseText && typeof responseText === "string") {
                        const enhancedText = sanitizeEnhancedText(responseText);
                        if (enhancedText.length > 0) {
                            console.log(`[enhanceText] Successfully generated text using model: ${modelName}`);
                            return {
                                enhancedText,
                            };
                        }
                    }
                }
                else {
                    lastErrorText = await response.text().catch(() => "");
                    console.warn(`[enhanceText] Model ${modelName} returned status ${response.status}: ${lastErrorText}`);
                }
            }
            catch (err) {
                clearTimeout(timeoutId);
                console.warn(`[enhanceText] Exception trying model ${modelName}:`, err);
            }
        }
        console.error("[enhanceText] All candidate Gemini models failed. Last error:", lastErrorText);
        throw new https_1.HttpsError("unavailable", "Failed to generate enhanced text from AI service. Please try again shortly.");
    }
    catch (error) {
        if (error instanceof https_1.HttpsError) {
            throw error;
        }
        console.error("Unhandled error in enhanceText:", error);
        throw new https_1.HttpsError("internal", "An error occurred while enhancing text.");
    }
});
function sanitizeGeminiJson(text) {
    let cleanJson = text.trim();
    cleanJson = cleanJson
        .replace(/^```json\s*/i, "")
        .replace(/^```\s*/, "")
        .replace(/\s*```$/, "")
        .trim();
    const firstBracket = cleanJson.indexOf("[");
    const lastBracket = cleanJson.lastIndexOf("]");
    if (firstBracket !== -1 && lastBracket !== -1 && lastBracket > firstBracket) {
        cleanJson = cleanJson.substring(firstBracket, lastBracket + 1);
    }
    return cleanJson;
}
function sanitizeAssessmentQuestions(parsedList, skill, validatedDifficulty, now = Date.now()) {
    if (!Array.isArray(parsedList) || parsedList.length === 0)
        return [];
    const candidateQuestions = [];
    for (let i = 0; i < parsedList.length; i++) {
        const item = parsedList[i];
        if (!item || typeof item !== "object")
            continue;
        const questionText = typeof item.question === "string" ? item.question.trim() : "";
        const options = Array.isArray(item.options)
            ? item.options.map((opt) => String(opt).trim()).filter(Boolean)
            : [];
        let correctIndex = typeof item.correctAnswerIndex === "number" ? Math.floor(item.correctAnswerIndex) : 0;
        if (!questionText || options.length < 2)
            continue;
        if (correctIndex < 0 || correctIndex >= options.length)
            correctIndex = 0;
        candidateQuestions.push({
            id: `${skill.toLowerCase().replace(/[^a-z0-9]/g, "_")}_ai_${now}_${i}`,
            question: questionText,
            options: options,
            correctAnswerIndex: correctIndex,
            skill: skill.trim(),
            difficulty: validatedDifficulty,
        });
    }
    return candidateQuestions;
}
function classifyGeminiError(status, errorText, retryAfterHeader) {
    let isDailyQuotaExhausted = false;
    let retryDelayMs = 0;
    const hasServiceUnavailable = status === 503 || errorText.includes("503") || errorText.includes("UNAVAILABLE");
    if (status === 429) {
        if (errorText.includes("GenerateRequestsPerDay") ||
            errorText.includes("PerDay") ||
            errorText.includes("generate_content_free_tier_requests")) {
            isDailyQuotaExhausted = true;
        }
        if (retryAfterHeader) {
            const seconds = parseInt(retryAfterHeader, 10);
            if (!isNaN(seconds) && seconds > 0) {
                retryDelayMs = seconds * 1000;
            }
        }
    }
    const isPermanentSkip = (status === 429 && isDailyQuotaExhausted) || (status >= 400 && status < 500 && status !== 429);
    const isTransientError = (status === 429 && !isDailyQuotaExhausted) || status === 503;
    return {
        isTransientError,
        isPermanentSkip,
        isDailyQuotaExhausted,
        retryDelayMs,
        hasServiceUnavailable,
    };
}
function calculateRequestTimeout(remainingBudgetMs, maxPerRequestTimeoutMs = 15000, minUsefulBudgetMs = 5000) {
    if (remainingBudgetMs < minUsefulBudgetMs)
        return 0;
    return Math.min(maxPerRequestTimeoutMs, remainingBudgetMs);
}
function calculateSafeDelay(desiredDelayMs, remainingBudgetMs, minUsefulBudgetMs = 5000) {
    const availableForDelay = remainingBudgetMs - minUsefulBudgetMs;
    if (availableForDelay <= 0)
        return 0;
    return Math.min(desiredDelayMs, availableForDelay);
}
function getCandidateModels(envOverride) {
    return [
        envOverride,
        "gemini-3.5-flash-lite",
        "gemini-flash-latest",
        "gemini-3.6-flash",
    ].filter((m, i, self) => Boolean(m && m.trim().length > 0 && self.indexOf(m) === i));
}
const DOMAIN_LABELS = {
    hr: "Human Resources, Recruitment & People Operations",
    finance: "Finance, Accounting & Financial Operations",
    marketing: "Marketing, Brand & Growth",
    sales: "Sales, Business Development & Client Management",
    operations: "Business Operations, Supply Chain & Process Management",
    management: "Management, Leadership & Workplace Communication",
    technical: "Software Engineering, IT & Technical Systems",
    general: "Professional Domain & Workplace Practice",
};
const HR_DOMAIN_PATTERN = /\b(hr|hrm|hrbp|shrm|hris|payroll|recruitment|recruiting|recruiter|talent\s+acquisition|talent\s+sourcing|candidate\s+sourcing|screening|interviewing|employee\s+relations|human\s+resources|onboarding|offboarding|compensation|benefits\s+administration|people\s+operations|people\s+ops|staffing|employer\s+branding|workforce\s+planning|performance\s+appraisal|labor\s+law|employment\s+law|ats|applicant\s+tracking)\b/i;
const FINANCE_DOMAIN_PATTERN = /\b(finance|accounting|accountant|financial|bookkeeping|audit|auditing|tax|taxation|budgeting|forecasting|treasury|accounts\s+payable|accounts\s+receivable|fp&a|cfa|cpa|ifrs|gaap|banking|investment|corporate\s+finance|reconciliation|balance\s+sheet|ledger)\b/i;
const MARKETING_DOMAIN_PATTERN = /\b(marketing|seo|sem|brand\s+management|content\s+strategy|social\s+media|copywriting|campaign|digital\s+marketing|demand\s+generation|product\s+marketing|public\s+relations|market\s+research|ppc|email\s+marketing|conversion\s+rate|ad\s+spend)\b/i;
const SALES_DOMAIN_PATTERN = /\b(sales|business\s+development|account\s+executive|account\s+management|b2b\s+sales|b2c\s+sales|lead\s+generation|cold\s+calling|crm|pipeline\s+management|quota\s+attainment|closing|negotiation|customer\s+success|key\s+account|prospecting|upselling)\b/i;
const OPERATIONS_DOMAIN_PATTERN = /\b(operations|supply\s+chain|logistics|procurement|inventory|vendor\s+management|process\s+improvement|six\s+sigma|lean|business\s+operations|facilities|sop|resource\s+planning|erp|sla)\b/i;
const MANAGEMENT_DOMAIN_PATTERN = /\b(management|leadership|people\s+management|stakeholder\s+management|change\s+management|program\s+management|project\s+management|product\s+management|strategic\s+planning|conflict\s+resolution|team\s+leadership|communication|presentation|executive|coaching|mentoring)\b/i;
const TECHNICAL_DOMAIN_PATTERN = /\b(software|programming|coding|developer|software\s+engineer(?:ing)?|python|java|javascript|typescript|c\+\+|c#|golang|rust|ruby|php|swift|kotlin|dart|flutter|react(?:\.?js)?|angular|vue(?:\.?js)?|node\.?js|next\.?js|sql|nosql|mongodb|postgresql|mysql|firebase|aws|azure|gcp|docker|kubernetes|ci\/cd|devops|git|linux|html|css|rest\s*api|graphql|microservice|machine\s+learning|deep\s+learning|data\s+science|cybersecurity|cloud\s+computing|data\s+structures|algorithms?|selenium|playwright|qa\s+automation|ui\s+toolkit|database|hardware)\b/i;
const SOFTWARE_CODE_LEAKAGE_PATTERN = /(```|=>|\bfunction\s*\(|\b(?:const|let|var)\s+[a-z_$][\w$]*|\bpublic\s+static\s+void\b|\bselect\s+.+\s+from\b|<\/[a-z]+>|\b(?:javascript|typescript|python|golang|c\+\+|flutter|reactjs|react\.js|angular|vuejs|node\.?js|next\.?js|kubernetes|docker|pull\s+request|merge\s+conflict|git\s+commit|rest\s+api|graphql|sql\s+injection|nosql|microservices?|polymorphism|encapsulation|object-oriented\s+inheritance|class\s+inheritance|linked\s+list|binary\s+tree|hash\s+map|null\s+pointer|stack\s+trace|stack\s+overflow|compiler|jvm|virtual\s+dom|dom\s+manipulation|document\s+object\s+model|http\s+status|api\s+endpoint|json\s+payload|unit\s+test(?:ing)?|ci\/cd|devops|object-oriented|async\/await|mutex|deadlock|big[\s-]o|time\s+complexity|syntax\s+error|source\s+code|codebase|programming\s+language|software\s+engineering|software\s+architecture|debugging\s+code|database\s+schema|foreign\s+key)\b)/i;
const WEB_MARKUP_TERMS_PATTERN = /\b(html|css)\b/i;
const DOMAIN_RELEVANCE_PATTERNS = {
    hr: /\b(hr|human\s+resources|recruit\w*|candidate\w*|talent|hiring|interview\w*|onboard\w*|offboard\w*|employee\w*|payroll|benefit\w*|compensation|salary|appraisal|performance|retention|attrition|turnover|compliance|labor|employment|workforce|policy|policies|leave|attendance|grievance|culture|engagement|diversity|inclusion|training|l&d|hris|ats|sourcing|offer|background\s+check|exit|manager|workplace|staff\w*)\b/i,
    finance: /\b(financ\w*|account\w*|budget\w*|forecast\w*|audit\w*|tax\w*|revenue|expense\w*|profit|margin|cash\s*flow|ledger|balance\s+sheet|reconcil\w*|invoice\w*|payable|receivable|treasury|gaap|ifrs|capital|roi|valuation|compliance|payroll)\b/i,
    marketing: /\b(market\w*|brand\w*|campaign\w*|content|seo|sem|social\s+media|audience|conversion|engagement|copy\w*|funnel|lead\w*|ctr|cpc|roas|impression\w*|analytics|positioning|messaging|channel\w*|email|pr|public\s+relations)\b/i,
    sales: /\b(sales|sell\w*|client\w*|customer\w*|prospect\w*|lead\w*|pipeline|quota|deal\w*|negotiat\w*|objection\w*|closing|account\w*|crm|revenue|pitch|discovery|retention|renewal|upsell\w*|contract\w*|b2b|b2c)\b/i,
    operations: /\b(operat\w*|process\w*|workflow\w*|supply\s+chain|logistic\w*|vendor\w*|procur\w*|inventory|quality|efficiency|bottleneck|kpi\w*|sla|sop|resource\w*|schedul\w*|capacity|lean|six\s+sigma|logistics|fulfillment)\b/i,
    management: /\b(manag\w*|leader\w*|team\w*|stakeholder\w*|communicat\w*|conflict|feedback|delegat\w*|priorit\w*|decision|strategy|strategic|goal\w*|okr|kpi|project|milestone|coaching|alignment|collaboration|negotiat\w*|meeting|present\w*)\b/i,
    technical: /\b(code|coding|program\w*|software|develop\w*|engineer\w*|system\w*|api|database|sql|query|algorithm|data|cloud|server|network|security|test\w*|debug\w*|deploy\w*|framework|library|toolkit|runtime|language|flutter|dart|react|python|java|javascript|typescript|docker|git|architecture|schema|hardware|os)\b/i,
    general: /\w+/,
};
const SKILL_STOPWORDS = new Set([
    "and",
    "the",
    "for",
    "with",
    "skill",
    "skills",
    "basic",
    "basics",
    "advanced",
    "intermediate",
    "fundamentals",
    "principles",
    "concepts",
    "tools",
    "management",
    "operations",
    "general",
]);
function parseCandidateDateMs(raw) {
    if (raw == null)
        return null;
    if (typeof (raw === null || raw === void 0 ? void 0 : raw.toMillis) === "function") {
        const ms = raw.toMillis();
        return Number.isFinite(ms) ? ms : null;
    }
    if (typeof (raw === null || raw === void 0 ? void 0 : raw.toDate) === "function") {
        const d = raw.toDate();
        return d instanceof Date && Number.isFinite(d.getTime()) ? d.getTime() : null;
    }
    if (typeof raw === "number" && Number.isFinite(raw)) {
        return raw;
    }
    if (typeof raw === "string" && raw.trim().length > 0) {
        const ms = Date.parse(raw.trim());
        return Number.isFinite(ms) ? ms : null;
    }
    return null;
}
/**
 * Safely extracts non-sensitive domain and seniority context from candidates/{uid}.
 * Missing or malformed fields gracefully yield empty defaults.
 */
function extractCandidateAssessmentContext(candidateData, selectedSkill) {
    var _a, _b, _c, _d, _e;
    if (!candidateData || typeof candidateData !== "object") {
        return {
            designation: "",
            targetRole: "",
            preferredIndustry: "",
            workExperienceTitles: [],
            experienceLevel: "",
            skillLevel: "",
        };
    }
    const designation = typeof candidateData.designation === "string" ? candidateData.designation.trim() : "";
    const targetRole = typeof ((_a = candidateData.jobPreference) === null || _a === void 0 ? void 0 : _a.role) === "string"
        ? candidateData.jobPreference.role.trim()
        : "";
    const preferredIndustry = typeof ((_b = candidateData.jobPreference) === null || _b === void 0 ? void 0 : _b.preferredIndustry) === "string"
        ? candidateData.jobPreference.preferredIndustry.trim()
        : "";
    const titlesSet = new Set();
    const workExperience = Array.isArray(candidateData.workExperience)
        ? candidateData.workExperience
        : [];
    let totalExperienceMs = 0;
    let hasMeasuredDuration = false;
    const nowMs = Date.now();
    const maxEntryMs = 50 * 365.25 * 24 * 60 * 60 * 1000;
    for (const exp of workExperience) {
        if (!exp || typeof exp !== "object")
            continue;
        const rawTitle = (_d = (_c = exp.jobTitle) !== null && _c !== void 0 ? _c : exp.title) !== null && _d !== void 0 ? _d : exp.role;
        if (typeof rawTitle === "string" && rawTitle.trim().length > 0 && titlesSet.size < 5) {
            titlesSet.add(rawTitle.trim());
        }
        const startMs = parseCandidateDateMs(exp.startDate);
        if (startMs !== null) {
            const endMs = (_e = parseCandidateDateMs(exp.endDate)) !== null && _e !== void 0 ? _e : (exp.isCurrent === true ? nowMs : null);
            if (endMs !== null && endMs >= startMs) {
                totalExperienceMs += Math.min(endMs - startMs, maxEntryMs);
                hasMeasuredDuration = true;
            }
        }
    }
    let experienceLevel = typeof candidateData.experienceLevel === "string"
        ? candidateData.experienceLevel.trim()
        : "";
    if (!experienceLevel && hasMeasuredDuration) {
        const years = totalExperienceMs / (365.25 * 24 * 60 * 60 * 1000);
        if (years < 1) {
            experienceLevel = "Entry-level (<1 year)";
        }
        else if (years < 3) {
            experienceLevel = "Early-career (1-3 years)";
        }
        else if (years < 6) {
            experienceLevel = "Mid-level (3-6 years)";
        }
        else {
            experienceLevel = "Senior (6+ years)";
        }
    }
    else if (!experienceLevel &&
        typeof candidateData.yearsOfExperience === "number" &&
        Number.isFinite(candidateData.yearsOfExperience) &&
        candidateData.yearsOfExperience >= 0) {
        const years = candidateData.yearsOfExperience;
        if (years < 1) {
            experienceLevel = "Entry-level (<1 year)";
        }
        else if (years < 3) {
            experienceLevel = "Early-career (1-3 years)";
        }
        else if (years < 6) {
            experienceLevel = "Mid-level (3-6 years)";
        }
        else {
            experienceLevel = "Senior (6+ years)";
        }
    }
    let skillLevel = "";
    if (selectedSkill && Array.isArray(candidateData.skills)) {
        const normalizedTarget = selectedSkill.trim().toLowerCase();
        for (const entry of candidateData.skills) {
            if (entry && typeof entry === "object" && typeof entry.name === "string") {
                if (entry.name.trim().toLowerCase() === normalizedTarget && typeof entry.level === "string") {
                    skillLevel = entry.level.trim();
                    break;
                }
            }
        }
    }
    return {
        designation,
        targetRole,
        preferredIndustry,
        workExperienceTitles: Array.from(titlesSet),
        experienceLevel,
        skillLevel,
    };
}
function inferDomainFromText(text) {
    const normalized = (text || "").trim();
    if (!normalized)
        return "general";
    // Check HR/non-technical domains before generic tech keywords so roles like
    // "Technical Recruiter" or "HR Analytics" resolve to HR rather than engineering.
    if (HR_DOMAIN_PATTERN.test(normalized))
        return "hr";
    if (FINANCE_DOMAIN_PATTERN.test(normalized))
        return "finance";
    if (MARKETING_DOMAIN_PATTERN.test(normalized))
        return "marketing";
    if (SALES_DOMAIN_PATTERN.test(normalized))
        return "sales";
    if (OPERATIONS_DOMAIN_PATTERN.test(normalized))
        return "operations";
    if (MANAGEMENT_DOMAIN_PATTERN.test(normalized))
        return "management";
    if (TECHNICAL_DOMAIN_PATTERN.test(normalized))
        return "technical";
    return "general";
}
const CROSS_DOMAIN_WORKPLACE_SKILL_PATTERN = /\b(communication|presentation|leadership|conflict\s+resolution|coaching|mentoring|team\s+leadership|stakeholder\s+management|negotiation|analytics|compliance|reporting|documentation|scheduling|time\s+management)\b/i;
function inferAssessmentDomain(skill, context) {
    const profileSummary = [
        context.designation,
        context.targetRole,
        context.preferredIndustry,
        ...context.workExperienceTitles,
    ]
        .filter(Boolean)
        .join(" ");
    const profileDomain = inferDomainFromText(profileSummary);
    // For cross-domain workplace skills (e.g., "Communication", "Compliance", "Leadership"),
    // prefer non-technical candidate domains (HR, Finance, Marketing, Sales, Operations)
    // while keeping them out of coding/software-only framing if the profile is technical.
    if (CROSS_DOMAIN_WORKPLACE_SKILL_PATTERN.test(skill) &&
        !TECHNICAL_DOMAIN_PATTERN.test(skill) &&
        !HR_DOMAIN_PATTERN.test(skill)) {
        if (profileDomain !== "general" && profileDomain !== "technical") {
            return profileDomain;
        }
        return inferDomainFromText(skill) !== "general"
            ? inferDomainFromText(skill)
            : "management";
    }
    // Primary focus is the selected skill itself.
    const skillDomain = inferDomainFromText(skill);
    if (skillDomain !== "general") {
        return skillDomain;
    }
    // Disambiguate unrecognized general skills using the candidate's role and industry.
    return profileDomain;
}
function buildAssessmentPrompt(skill, validatedDifficulty, questionCount, context, resolvedDomain) {
    const trimmedSkill = skill.trim();
    const contextLines = [];
    if (context.designation)
        contextLines.push(`- Current Designation: ${context.designation}`);
    if (context.targetRole)
        contextLines.push(`- Target Job Role: ${context.targetRole}`);
    if (context.preferredIndustry)
        contextLines.push(`- Preferred Industry: ${context.preferredIndustry}`);
    if (context.workExperienceTitles.length > 0) {
        contextLines.push(`- Prior / Current Roles: ${context.workExperienceTitles.join(", ")}`);
    }
    if (context.experienceLevel)
        contextLines.push(`- Overall Experience Level: ${context.experienceLevel}`);
    if (context.skillLevel)
        contextLines.push(`- Self-Reported Skill Level: ${context.skillLevel}`);
    const contextSection = contextLines.length > 0
        ? `\nCandidate Profile Context (use ONLY to adapt domain framing and seniority; keep "${trimmedSkill}" as the primary subject):\n${contextLines.join("\n")}\n`
        : "";
    const domainRule = resolvedDomain === "technical"
        ? `1. Focus strictly on "${trimmedSkill}" with realistic, practical ${DOMAIN_LABELS.technical} scenarios matching the candidate's context and ${validatedDifficulty} difficulty.`
        : `1. Focus strictly on "${trimmedSkill}" within its actual professional domain (${DOMAIN_LABELS[resolvedDomain]}), using realistic workplace scenarios aligned with HR, recruitment, HR operations, finance, marketing, sales, business operations, management, or the relevant non-technical discipline. DO NOT generate programming, source code, software engineering, database, or DevOps questions unless "${trimmedSkill}" itself explicitly requires software or coding.`;
    return `Generate ${questionCount} multiple-choice questions for a "${trimmedSkill}" skill assessment.
Difficulty level: ${validatedDifficulty}.
${contextSection}
Rules:
${domainRule}
2. Every question must directly assess "${trimmedSkill}". Do not drift into unrelated skills or unrelated industries.
3. Ensure all ${questionCount} questions cover distinct topics or scenarios with NO duplicate or near-duplicate questions.
4. Provide exactly 4 distinct, non-empty options per question.
5. Indicate the zero-based index of the correct answer (0, 1, 2, or 3).
6. Provide a concise explanation (1-2 sentences) of why the correct answer is right.
7. Return ONLY a JSON object matching this schema:
{
  "questions": [
    {
      "question": "string",
      "options": ["string", "string", "string", "string"],
      "correctAnswerIndex": number,
      "explanation": "string"
    }
  ]
}
Do not include any markdown formatting like \`\`\`json ... \`\`\`, just the raw JSON object.`;
}
function extractSkillKeywords(skill) {
    return skill
        .toLowerCase()
        .split(/[^a-z0-9+#.]+/)
        .map((t) => t.trim())
        .filter((t) => t.length >= 3 && !SKILL_STOPWORDS.has(t));
}
const UNRELATED_OFFTOPIC_PATTERN = /\b(capital\s+city|solar\s+system|photosynthesis|mitosis|boiling\s+point|chemical\s+formula|periodic\s+table|world\s+war|ancient\s+rome|baking\s+temperature|human\s+anatomy|molecular\s+weight)\b/i;
function isQuestionRelevantToSkillAndDomain(questionText, options, explanation, skill, resolvedDomain) {
    const combined = `${questionText} ${options.join(" ")} ${explanation}`.trim();
    const combinedLower = combined.toLowerCase();
    // Reject AI refusals, prompt echoes, or placeholder text
    if (/\b(as an ai|i cannot generate|cannot fulfill|lorem ipsum|placeholder question|sample question)\b/i.test(combined)) {
        return false;
    }
    const skillTokens = extractSkillKeywords(skill);
    const hasSkillTokenMatch = skillTokens.some((token) => combinedLower.includes(token));
    // Reject blatant off-topic general trivia when it does not overlap the skill
    if (!hasSkillTokenMatch && UNRELATED_OFFTOPIC_PATTERN.test(combined)) {
        return false;
    }
    // Strictly block software engineering / coding leakage for non-technical domains,
    // while allowing legitimate context overlap for tech-recruiting and SEO/email-marketing skills.
    if (resolvedDomain !== "technical") {
        const isTechRecruitingSkill = resolvedDomain === "hr" &&
            /\b(technical\s+recruit\w*|it\s+recruit\w*|it\s+staffing|tech\s+sourc\w*)\b/i.test(skill);
        const isMarkupMarketingSkill = resolvedDomain === "marketing" &&
            /\b(seo|sem|email\s+marketing|html\s+email|web\s+analytics)\b/i.test(skill);
        if (SOFTWARE_CODE_LEAKAGE_PATTERN.test(combined)) {
            if (!(isTechRecruitingSkill && DOMAIN_RELEVANCE_PATTERNS.hr.test(combined))) {
                return false;
            }
        }
        if (!isMarkupMarketingSkill && WEB_MARKUP_TERMS_PATTERN.test(combined)) {
            return false;
        }
    }
    const matchesResolvedDomain = resolvedDomain !== "general" && DOMAIN_RELEVANCE_PATTERNS[resolvedDomain].test(combined);
    // Reject questions that clearly drift into a competing specialist domain
    // without matching the selected skill tokens or the expected domain vocabulary.
    if (!hasSkillTokenMatch && !matchesResolvedDomain) {
        if (resolvedDomain !== "technical" && TECHNICAL_DOMAIN_PATTERN.test(combined)) {
            return false;
        }
        if (resolvedDomain !== "hr" && HR_DOMAIN_PATTERN.test(combined)) {
            return false;
        }
        if (resolvedDomain !== "finance" && FINANCE_DOMAIN_PATTERN.test(combined)) {
            return false;
        }
        if (resolvedDomain !== "marketing" && MARKETING_DOMAIN_PATTERN.test(combined)) {
            return false;
        }
        if (resolvedDomain !== "sales" && SALES_DOMAIN_PATTERN.test(combined)) {
            return false;
        }
    }
    return true;
}
function validateAndFilterAssessmentQuestions(rawQuestions, skill, validatedDifficulty, candidateContext = {
    designation: "",
    targetRole: "",
    preferredIndustry: "",
    workExperienceTitles: [],
    experienceLevel: "",
    skillLevel: "",
}, now = Date.now()) {
    if (!Array.isArray(rawQuestions) || rawQuestions.length === 0)
        return [];
    const resolvedDomain = inferAssessmentDomain(skill, candidateContext);
    const seenQuestionKeys = new Set();
    const validated = [];
    for (let idx = 0; idx < rawQuestions.length; idx++) {
        const q = rawQuestions[idx];
        if (!q || typeof q.question !== "string" || !Array.isArray(q.options)) {
            continue;
        }
        const questionText = q.question.trim();
        if (!questionText)
            continue;
        // Require exact 4 non-empty distinct options
        if (q.options.length !== 4)
            continue;
        const sanitizedOptions = q.options
            .map((opt) => String(opt !== null && opt !== void 0 ? opt : "").trim())
            .filter((opt) => opt.length > 0);
        if (sanitizedOptions.length !== 4)
            continue;
        const distinctOptionKeys = new Set(sanitizedOptions.map((o) => o.toLowerCase()));
        if (distinctOptionKeys.size !== 4)
            continue;
        // Reject duplicate or near-duplicate questions
        const normalizedQuestionKey = questionText
            .toLowerCase()
            .replace(/[^a-z0-9]+/g, " ")
            .trim();
        if (!normalizedQuestionKey || seenQuestionKeys.has(normalizedQuestionKey)) {
            continue;
        }
        const explanation = typeof q.explanation === "string" ? q.explanation.trim() : "";
        if (!isQuestionRelevantToSkillAndDomain(questionText, sanitizedOptions, explanation, skill, resolvedDomain)) {
            continue;
        }
        seenQuestionKeys.add(normalizedQuestionKey);
        let correctIdx = typeof q.correctAnswerIndex === "number" && Number.isFinite(q.correctAnswerIndex)
            ? Math.floor(q.correctAnswerIndex)
            : 0;
        if (correctIdx < 0 || correctIdx >= 4) {
            correctIdx = 0;
        }
        validated.push({
            id: `q_${now}_${validated.length + 1}`,
            question: questionText,
            options: sanitizedOptions,
            correctAnswerIndex: correctIdx,
            explanation,
            skill: skill.trim(),
            difficulty: validatedDifficulty,
        });
    }
    return validated;
}
function buildRelatedSkillsPrompt(cleanedSkills, context, resolvedDomain) {
    const profileLines = [];
    if (context.designation)
        profileLines.push(`Designation: ${context.designation}`);
    if (context.targetRole)
        profileLines.push(`Target Role: ${context.targetRole}`);
    if (context.preferredIndustry)
        profileLines.push(`Preferred Industry: ${context.preferredIndustry}`);
    if (context.workExperienceTitles.length > 0) {
        profileLines.push(`Experience Roles: ${context.workExperienceTitles.join(", ")}`);
    }
    const profileSection = profileLines.length > 0 ? `\nCandidate Profile:\n- ${profileLines.join("\n- ")}\n` : "";
    const domainInstruction = resolvedDomain === "technical"
        ? `Suggest 5 complementary skills aligned with their role, industry, and current technical stack.`
        : `Suggest 5 complementary professional skills strictly aligned with their domain (${DOMAIN_LABELS[resolvedDomain]}), designation, industry, and existing skills. For HR/recruitment/operations/business candidates, recommend relevant HR, recruitment, people operations, compliance, or business skills — DO NOT suggest programming languages, software frameworks, or IT/engineering tools unless clearly part of their existing role or skills.`;
    return `Given this candidate's existing skills: ${cleanedSkills.join(", ")}.
${profileSection}
${domainInstruction}
Do not repeat any skill already listed.

The output must be a valid JSON array of 5 strings.
Example: ["Skill A", "Skill B", "Skill C", "Skill D", "Skill E"]
Do not include any markdown formatting.`;
}
/**
 * Core handler for assessment question generation with shared AI trial quota integration.
 * Exported to allow focused unit testing with mock Firestore and fetch.
 */
async function handleGenerateAssessmentQuestions(request, firestoreDb = db, fetchFn = fetch) {
    var _a, _b, _c, _d, _e;
    // 1. Authentication Check
    if (!request.auth || !request.auth.uid) {
        throw new https_1.HttpsError("unauthenticated", "The function must be called while authenticated.");
    }
    const userId = request.auth.uid;
    // 2. Payload and Input Validation
    const data = request.data;
    if (!data) {
        throw new https_1.HttpsError("invalid-argument", "Missing request payload.");
    }
    const { requestId, skill, difficulty = "Medium", count = 15 } = data;
    // Request ID validation (strict RFC 4122 UUID v4)
    if (!requestId || typeof requestId !== "string" || !(0, ai_usage_1.isValidUuidV4)(requestId)) {
        throw new https_1.HttpsError("invalid-argument", "A valid RFC 4122 UUIDv4 requestId is required for assessment generation.");
    }
    if (!skill || typeof skill !== "string" || skill.trim().length === 0) {
        throw new https_1.HttpsError("invalid-argument", "Skill is required and must be a non-empty string.");
    }
    if (skill.length > 100) {
        throw new https_1.HttpsError("invalid-argument", "Skill name is too long (maximum 100 characters).");
    }
    const validDifficulties = ["Easy", "Medium", "Hard"];
    const validatedDifficulty = validDifficulties.includes(difficulty) ? difficulty : "Medium";
    const questionCount = typeof count === "number" && count >= 1 && count <= 30 ? Math.floor(count) : 15;
    let isReserved = false;
    let isCommitted = false;
    const safeRefund = async (reason) => {
        if (!isReserved || isCommitted)
            return;
        isReserved = false; // Strictly prevent duplicate refund calls
        try {
            await (0, ai_usage_1.refundAiRequest)(firestoreDb, {
                uid: userId,
                requestId,
                feature: "assessment",
                failureReason: reason,
            });
        }
        catch (refundErr) {
            console.error(`[generateAssessmentQuestions] Error during refund for ${requestId}:`, refundErr);
        }
    };
    try {
        // 3. Shared AI Trial Quota Reservation & Idempotency Check
        const reservation = await (0, ai_usage_1.reserveAiRequest)(firestoreDb, {
            uid: userId,
            requestId,
            feature: "assessment",
        });
        switch (reservation.action) {
            case "PROCEED_TRIAL":
            case "PROCEED_PAID":
                isReserved = true;
                break;
            case "REPLAY_PAYLOAD":
                if (reservation.payload && Array.isArray(reservation.payload.questions)) {
                    return reservation.payload;
                }
                if (Array.isArray(reservation.payload)) {
                    return { questions: reservation.payload };
                }
                return reservation.payload || { questions: [] };
            case "IN_PROGRESS":
                throw new https_1.HttpsError("unavailable", reservation.message || "Assessment generation is already in progress for this request. Please try again shortly.");
            case "COMPLETED_PAYLOAD_EXPIRED":
                throw new https_1.HttpsError("deadline-exceeded", reservation.message || "Previous request completed, but response payload has expired. Please submit a new request.");
            case "REJECT_TERMINAL":
            case "EXPIRED_CLEANED":
                throw new https_1.HttpsError("failed-precondition", reservation.message || `Cannot reuse request ID in terminal state: ${requestId}`);
            case "QUOTA_EXHAUSTED":
                throw new https_1.HttpsError("permission-denied", reservation.message || "All 3 trial AI attempts have been used. An active subscription is required to generate skill assessments.");
            case "UNAUTHORIZED":
                throw new https_1.HttpsError("permission-denied", reservation.message || "An active subscription or free trial is required to generate skill assessments.");
            case "NOT_FOUND":
                throw new https_1.HttpsError("permission-denied", "Candidate profile not found or unauthorized.");
            case "REJECT_FEATURE_MISMATCH":
            case "REJECT_SIGNATURE_MISMATCH":
                throw new https_1.HttpsError("invalid-argument", reservation.message || "Request ID cannot be reused across different features or inputs.");
            default:
                throw new https_1.HttpsError("internal", `Unexpected reservation state: ${reservation.action}`);
        }
        // 4. Fetch Candidate Domain & Role Context Safely (non-fatal if missing/unavailable)
        let candidateContext = extractCandidateAssessmentContext(null);
        try {
            const candidateSnapshot = await firestoreDb.collection("candidates").doc(userId).get();
            if (candidateSnapshot && candidateSnapshot.exists) {
                candidateContext = extractCandidateAssessmentContext(candidateSnapshot.data(), skill.trim());
            }
        }
        catch (contextErr) {
            console.warn(`[generateAssessmentQuestions] Non-fatal error fetching candidate context for ${userId}:`, contextErr);
        }
        const resolvedDomain = inferAssessmentDomain(skill.trim(), candidateContext);
        // 5. API Key Verification
        const apiKey = (process.env.GEMINI_API_KEY || "").trim();
        if (!apiKey) {
            throw new https_1.HttpsError("failed-precondition", "AI service is currently misconfigured.");
        }
        // 6. Centrally Managed Active Models
        const candidateModels = getCandidateModels(process.env.GEMINI_MODEL);
        const prompt = buildAssessmentPrompt(skill.trim(), validatedDifficulty, questionCount, candidateContext, resolvedDomain);
        let sanitizedQuestions = [];
        let lastErrorText = "";
        let hasExplicitDailyQuotaExhaustion = false;
        let hasServiceUnavailable = false;
        const startTime = Date.now();
        const MAX_TOTAL_BUDGET_MS = 55000;
        const PER_REQUEST_TIMEOUT_MS = 20000;
        const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
        // 7. Resilient Model Cascade with Budget Control and Transient Retries
        modelLoop: for (const modelName of candidateModels) {
            const remainingBudget = MAX_TOTAL_BUDGET_MS - (Date.now() - startTime);
            if (remainingBudget < 5000) {
                console.warn(`[generateAssessmentQuestions] Remaining execution budget (${remainingBudget}ms) too low. Terminating fallback loop.`);
                break;
            }
            const maxModelRetries = 1;
            for (let attempt = 0; attempt <= maxModelRetries; attempt++) {
                const attemptBudget = MAX_TOTAL_BUDGET_MS - (Date.now() - startTime);
                const requestTimeoutMs = calculateRequestTimeout(attemptBudget, PER_REQUEST_TIMEOUT_MS, 5000);
                if (requestTimeoutMs === 0) {
                    console.warn(`[generateAssessmentQuestions] Execution budget exhausted (${attemptBudget}ms remaining).`);
                    break modelLoop;
                }
                const controller = new AbortController();
                const timeoutId = setTimeout(() => controller.abort(), requestTimeoutMs);
                let attemptValidCount = 0;
                try {
                    const response = await fetchFn(`https://generativelanguage.googleapis.com/v1beta/models/${modelName}:generateContent?key=${apiKey}`, {
                        method: "POST",
                        headers: { "Content-Type": "application/json" },
                        signal: controller.signal,
                        body: JSON.stringify({
                            contents: [{ parts: [{ text: prompt }] }],
                            generationConfig: {
                                temperature: 0.7,
                                responseMimeType: "application/json",
                            },
                        }),
                    });
                    let isBlockedResponse = false;
                    if (response.ok) {
                        const responseData = await response.json();
                        const candidate = (_a = responseData === null || responseData === void 0 ? void 0 : responseData.candidates) === null || _a === void 0 ? void 0 : _a[0];
                        const finishReason = candidate === null || candidate === void 0 ? void 0 : candidate.finishReason;
                        const blockReason = (_b = responseData === null || responseData === void 0 ? void 0 : responseData.promptFeedback) === null || _b === void 0 ? void 0 : _b.blockReason;
                        if (blockReason || (finishReason && finishReason !== "STOP" && finishReason !== "MAX_TOKENS")) {
                            console.warn(`[generateAssessmentQuestions] Model ${modelName} returned HTTP 200 with blocked/non-STOP status: blockReason=${blockReason}, finishReason=${finishReason}`);
                            lastErrorText = `HTTP 200 response blocked (blockReason: ${blockReason || "none"}, finishReason: ${finishReason || "none"})`;
                            isBlockedResponse = true;
                            break;
                        }
                        else {
                            const text = (_e = (_d = (_c = candidate === null || candidate === void 0 ? void 0 : candidate.content) === null || _c === void 0 ? void 0 : _c.parts) === null || _d === void 0 ? void 0 : _d[0]) === null || _e === void 0 ? void 0 : _e.text;
                            if (text && typeof text === "string" && text.trim().length > 0) {
                                let cleanJson = text.trim();
                                cleanJson = cleanJson
                                    .replace(/^```json\s*/i, "")
                                    .replace(/^```\s*/, "")
                                    .replace(/\s*```$/, "")
                                    .trim();
                                const firstBracket = cleanJson.indexOf("[");
                                const firstBrace = cleanJson.indexOf("{");
                                if (firstBracket !== -1 && (firstBrace === -1 || firstBracket < firstBrace)) {
                                    const lastBracket = cleanJson.lastIndexOf("]");
                                    if (lastBracket !== -1 && lastBracket > firstBracket) {
                                        cleanJson = cleanJson.substring(firstBracket, lastBracket + 1);
                                    }
                                }
                                else if (firstBrace !== -1) {
                                    const lastBrace = cleanJson.lastIndexOf("}");
                                    if (lastBrace !== -1 && lastBrace > firstBrace) {
                                        cleanJson = cleanJson.substring(firstBrace, lastBrace + 1);
                                    }
                                }
                                try {
                                    const parsed = JSON.parse(cleanJson);
                                    const rawQuestions = Array.isArray(parsed === null || parsed === void 0 ? void 0 : parsed.questions)
                                        ? parsed.questions
                                        : (Array.isArray(parsed) ? parsed : []);
                                    // Local per-attempt array prevents partial state leakage across retries/models
                                    const attemptQuestions = validateAndFilterAssessmentQuestions(rawQuestions, skill, validatedDifficulty, candidateContext);
                                    attemptValidCount = attemptQuestions.length;
                                    if (attemptQuestions.length >= Math.min(questionCount, 5)) {
                                        sanitizedQuestions = attemptQuestions;
                                        console.log(`[generateAssessmentQuestions] Successfully generated ${sanitizedQuestions.length} validated questions using model: ${modelName} (domain: ${resolvedDomain})`);
                                        break modelLoop;
                                    }
                                    else {
                                        console.warn(`[generateAssessmentQuestions] Model ${modelName} returned ${attemptQuestions.length} valid relevant questions (minimum required: ${Math.min(questionCount, 5)}).`);
                                        lastErrorText = `HTTP 200 returned ${attemptQuestions.length} valid questions matching schema and skill relevance`;
                                    }
                                }
                                catch (jsonErr) {
                                    console.warn(`[generateAssessmentQuestions] Model ${modelName} returned invalid/truncated JSON (finishReason: ${finishReason}): ${jsonErr.message}`);
                                    lastErrorText = `HTTP 200 returned invalid/truncated JSON (finishReason: ${finishReason || "unknown"})`;
                                }
                            }
                            else {
                                console.warn(`[generateAssessmentQuestions] Model ${modelName} returned HTTP 200 but text content was empty or missing.`);
                                lastErrorText = "HTTP 200 returned empty text payload";
                            }
                        }
                    }
                    else {
                        lastErrorText = await response.text().catch(() => "");
                    }
                    const status = response.status;
                    console.warn(`[generateAssessmentQuestions] Model ${modelName} attempt ${attempt + 1} status ${status}: ${lastErrorText.slice(0, 200)}`);
                    const errClassification = classifyGeminiError(status, lastErrorText, response.headers.get("retry-after"));
                    if (errClassification.hasServiceUnavailable) {
                        hasServiceUnavailable = true;
                        console.warn(`[generateAssessmentQuestions] Model ${modelName} returned 503 High Demand. Fast failover to next model.`);
                        break;
                    }
                    if (errClassification.isDailyQuotaExhausted) {
                        hasExplicitDailyQuotaExhaustion = true;
                    }
                    if (errClassification.isPermanentSkip || isBlockedResponse) {
                        console.warn(`[generateAssessmentQuestions] Model ${modelName} encountered non-retryable status ${status}. Skipping model.`);
                        break;
                    }
                    const isTransientError = errClassification.isTransientError ||
                        (response.ok && attemptValidCount < Math.min(questionCount, 5));
                    if (isTransientError && attempt < maxModelRetries) {
                        const backoffMs = errClassification.retryDelayMs > 0
                            ? Math.min(errClassification.retryDelayMs, 2000)
                            : Math.min(Math.pow(2, attempt) * 1000 + Math.floor(Math.random() * 500), 2000);
                        const remainingForDelay = MAX_TOTAL_BUDGET_MS - (Date.now() - startTime);
                        const safeBackoffMs = calculateSafeDelay(backoffMs, remainingForDelay, 5000);
                        if (safeBackoffMs === 0)
                            break modelLoop;
                        console.log(`[generateAssessmentQuestions] Retrying model ${modelName} in ${safeBackoffMs}ms (attempt ${attempt + 1}/${maxModelRetries})...`);
                        await delay(safeBackoffMs);
                        continue;
                    }
                    break;
                }
                catch (e) {
                    lastErrorText = e.message || String(e);
                    console.warn(`[generateAssessmentQuestions] Exception trying model ${modelName} attempt ${attempt + 1}: ${lastErrorText}`);
                    if (e.name === "AbortError" || lastErrorText.includes("aborted")) {
                        console.warn(`[generateAssessmentQuestions] Model ${modelName} timed out after ${requestTimeoutMs}ms. Fast failover to next model.`);
                        break;
                    }
                    if (attempt < maxModelRetries) {
                        const remainingForDelay = MAX_TOTAL_BUDGET_MS - (Date.now() - startTime);
                        const safeCatchDelay = calculateSafeDelay(1000 * (attempt + 1), remainingForDelay, 5000);
                        if (safeCatchDelay === 0)
                            break modelLoop;
                        await delay(safeCatchDelay);
                    }
                }
                finally {
                    clearTimeout(timeoutId);
                }
            }
        }
        // 7. If generation failed across all models, refund and throw appropriate error
        if (sanitizedQuestions.length === 0) {
            await safeRefund(lastErrorText || "all_candidate_models_failed");
            console.error("[generateAssessmentQuestions] All candidate Gemini models failed. Last error:", lastErrorText);
            if (hasExplicitDailyQuotaExhaustion ||
                lastErrorText.includes("RESOURCE_EXHAUSTED") ||
                lastErrorText.includes("QUOTA_EXCEEDED")) {
                throw new https_1.HttpsError("resource-exhausted", "AI assessment generation daily quota exceeded. Please try again tomorrow.");
            }
            if (hasServiceUnavailable || lastErrorText.includes("503") || lastErrorText.includes("High Demand")) {
                throw new https_1.HttpsError("unavailable", "AI assessment generation service is temporarily under high demand. Please try again in a few moments.");
            }
            throw new https_1.HttpsError("internal", "Failed to generate assessment questions from AI service.");
        }
        // 8. Commit the reservation and store response payload for idempotent replay
        const responsePayload = {
            questions: sanitizedQuestions.slice(0, questionCount),
        };
        const commitRes = await (0, ai_usage_1.commitAiRequest)(firestoreDb, {
            uid: userId,
            requestId,
            feature: "assessment",
            responsePayload,
        });
        if (!commitRes.committed) {
            console.warn(`[generateAssessmentQuestions] Commit failed for ${requestId} (${commitRes.reason}). Discarding generated result.`);
            if (commitRes.reason === "reservation_expired") {
                throw new https_1.HttpsError("deadline-exceeded", "Assessment generation took longer than the allotted reservation lease. Please try again.");
            }
            throw new https_1.HttpsError("failed-precondition", `Failed to commit assessment reservation: ${commitRes.reason || "unknown"}`);
        }
        isCommitted = true;
        return responsePayload;
    }
    catch (error) {
        if (isReserved && !isCommitted) {
            await safeRefund((error === null || error === void 0 ? void 0 : error.message) || "unhandled_generation_error");
        }
        if (error instanceof https_1.HttpsError) {
            throw error;
        }
        console.error("Unhandled error in generateAssessmentQuestions:", error);
        throw new https_1.HttpsError("internal", "An error occurred while generating assessment questions.");
    }
}
exports.generateAssessmentQuestions = (0, https_1.onCall)({ secrets: ["GEMINI_API_KEY"], region: "us-central1", timeoutSeconds: 120, memory: "512MiB" }, async (request) => {
    return handleGenerateAssessmentQuestions(request, db, fetch);
});
async function handleGetRelatedSkills(request, firestoreDb = db, fetchFn = fetch) {
    var _a, _b, _c, _d, _e;
    // 1. Authentication Check
    if (!request.auth || !request.auth.uid) {
        throw new https_1.HttpsError("unauthenticated", "The function must be called while authenticated.");
    }
    const userId = request.auth.uid;
    try {
        // 2. Authorization Check & Candidate Profile Context
        const candidateDoc = await firestoreDb.collection("candidates").doc(userId).get();
        if (!candidateDoc.exists) {
            throw new https_1.HttpsError("permission-denied", "Candidate profile not found or unauthorized.");
        }
        const candidateContext = extractCandidateAssessmentContext(candidateDoc.data());
        // 3. Payload and Input Validation
        const data = request.data;
        if (!data) {
            throw new https_1.HttpsError("invalid-argument", "Missing request payload.");
        }
        const { currentSkills } = data;
        if (!currentSkills || !Array.isArray(currentSkills) || currentSkills.length === 0) {
            return { relatedSkills: [] };
        }
        const cleanedSkills = currentSkills
            .filter((s) => typeof s === "string" && s.trim().length > 0)
            .map((s) => s.trim())
            .slice(0, 50);
        if (cleanedSkills.length === 0) {
            return { relatedSkills: [] };
        }
        // 4. Secure API Key Retrieval
        const apiKey = (process.env.GEMINI_API_KEY || "").trim();
        if (!apiKey) {
            console.error("GEMINI_API_KEY secret is not configured on the backend.");
            throw new https_1.HttpsError("failed-precondition", "AI service is currently misconfigured.");
        }
        // 5. Infer Professional Domain from Candidate Profile + Current Skills
        const profileSummary = [
            candidateContext.designation,
            candidateContext.targetRole,
            candidateContext.preferredIndustry,
            ...candidateContext.workExperienceTitles,
        ]
            .filter(Boolean)
            .join(" ");
        const profileDomain = inferDomainFromText(profileSummary);
        const skillsDomain = inferDomainFromText(cleanedSkills.join(" "));
        const resolvedDomain = profileDomain !== "general" ? profileDomain : skillsDomain;
        // 6. Centrally Managed Active Models (Verified against Google API)
        const candidateModels = getCandidateModels(process.env.GEMINI_MODEL);
        const prompt = buildRelatedSkillsPrompt(cleanedSkills, candidateContext, resolvedDomain);
        // 7. Invoke Gemini REST API with fallback
        let responseText = "";
        for (const modelName of candidateModels) {
            try {
                const response = await fetchFn(`https://generativelanguage.googleapis.com/v1beta/models/${modelName}:generateContent?key=${apiKey}`, {
                    method: "POST",
                    headers: {
                        "Content-Type": "application/json",
                    },
                    body: JSON.stringify({
                        contents: [
                            {
                                parts: [
                                    {
                                        text: prompt,
                                    },
                                ],
                            },
                        ],
                        generationConfig: {
                            temperature: 0.7,
                            responseMimeType: "application/json",
                        },
                    }),
                });
                if (response.ok) {
                    const responseData = await response.json();
                    const text = (_e = (_d = (_c = (_b = (_a = responseData === null || responseData === void 0 ? void 0 : responseData.candidates) === null || _a === void 0 ? void 0 : _a[0]) === null || _b === void 0 ? void 0 : _b.content) === null || _c === void 0 ? void 0 : _c.parts) === null || _d === void 0 ? void 0 : _d[0]) === null || _e === void 0 ? void 0 : _e.text;
                    if (text && typeof text === "string") {
                        responseText = text;
                        break;
                    }
                }
            }
            catch (_) { }
        }
        if (!responseText || typeof responseText !== "string") {
            return { relatedSkills: [] };
        }
        // 8. Parse and Domain-Filter Response
        let cleanJson = responseText.trim();
        if (cleanJson.startsWith("```")) {
            cleanJson = cleanJson
                .replace(/^```json\s*/i, "")
                .replace(/^```\s*/, "")
                .replace(/```$/, "")
                .trim();
        }
        let parsedSkills;
        try {
            parsedSkills = JSON.parse(cleanJson);
        }
        catch (e) {
            console.error("Failed to parse related skills JSON:", e);
            return { relatedSkills: [] };
        }
        if (!Array.isArray(parsedSkills)) {
            return { relatedSkills: [] };
        }
        const seenSkills = new Set(cleanedSkills.map((s) => s.toLowerCase()));
        const relatedSkills = [];
        for (const raw of parsedSkills) {
            const candidateSkill = String(raw !== null && raw !== void 0 ? raw : "").trim();
            if (!candidateSkill)
                continue;
            const lower = candidateSkill.toLowerCase();
            if (seenSkills.has(lower))
                continue;
            // Guard non-technical profiles from unexpected programming/engineering skill suggestions
            if (resolvedDomain !== "technical" &&
                (SOFTWARE_CODE_LEAKAGE_PATTERN.test(candidateSkill) ||
                    (inferDomainFromText(candidateSkill) === "technical" &&
                        !HR_DOMAIN_PATTERN.test(candidateSkill)))) {
                continue;
            }
            seenSkills.add(lower);
            relatedSkills.push(candidateSkill);
            if (relatedSkills.length >= 5)
                break;
        }
        return {
            relatedSkills,
        };
    }
    catch (error) {
        if (error instanceof https_1.HttpsError) {
            throw error;
        }
        console.error("Unhandled error in getRelatedSkills:", error);
        return { relatedSkills: [] };
    }
}
exports.getRelatedSkills = (0, https_1.onCall)({ secrets: ["GEMINI_API_KEY"], region: "us-central1" }, async (request) => {
    return handleGetRelatedSkills(request, db, fetch);
});
exports.deleteUserAccount = (0, https_1.onCall)({ region: "us-central1" }, async (request) => {
    var _a, _b, _c, _d;
    // 1. Strict Authentication Check
    if (!request.auth || !request.auth.uid) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in to delete your account.");
    }
    const userId = request.auth.uid;
    console.log(`[deleteUserAccount] Initiating permanent deletion for UID: ${userId}`);
    try {
        // 2. Inspect role & profile docs to route candidate vs recruiter cleanup safely
        const userDocRef = db.collection("users").doc(userId);
        const recruiterRef = db.collection("recruiters").doc(userId);
        const candidateRef = db.collection("candidates").doc(userId);
        const [userDoc, recruiterDoc, candidateDoc] = await Promise.all([
            userDocRef.get(),
            recruiterRef.get(),
            candidateRef.get(),
        ]);
        const targetRole = (0, account_deletion_1.resolveAccountDeletionRole)({
            userRole: (_a = userDoc.data()) === null || _a === void 0 ? void 0 : _a.role,
            hasRecruiterDoc: recruiterDoc.exists,
            hasCandidateDoc: candidateDoc.exists,
        });
        if (targetRole === "candidate") {
            const result = await (0, account_deletion_1.executeCandidateAccountDeletion)({
                db,
                bucket: admin.storage().bucket(),
                auth: admin.auth(),
                userId,
                userEmail: (_b = request.auth.token) === null || _b === void 0 ? void 0 : _b.email,
            });
            console.log(`[deleteUserAccount] Completed candidate deletion for UID ${userId}:`, result.deletedCounts);
            return result;
        }
        const recruiterData = recruiterDoc.exists ? recruiterDoc.data() : null;
        const companyId = recruiterData === null || recruiterData === void 0 ? void 0 : recruiterData.companyId;
        const recruiterPhotoUrl = recruiterData === null || recruiterData === void 0 ? void 0 : recruiterData.photoUrl;
        // 3. Handle Company Data with ownership safety
        if (companyId) {
            const companyRef = db.collection("companies").doc(companyId);
            const companyDoc = await companyRef.get();
            if (companyDoc.exists) {
                const companyData = companyDoc.data();
                const createdBy = (_c = companyData === null || companyData === void 0 ? void 0 : companyData.meta) === null || _c === void 0 ? void 0 : _c.createdBy;
                // Check if other active recruiters belong to this company
                const otherRecruiters = await db
                    .collection("recruiters")
                    .where("companyId", "==", companyId)
                    .get();
                const hasOtherRecruiters = otherRecruiters.docs.some((doc) => doc.id !== userId);
                if (!hasOtherRecruiters && (createdBy === userId || !createdBy)) {
                    // Delete company logo from Storage if hosted in bucket
                    const logoUrl = ((_d = companyData === null || companyData === void 0 ? void 0 : companyData.profile) === null || _d === void 0 ? void 0 : _d.logoUrl) || (companyData === null || companyData === void 0 ? void 0 : companyData.logoUrl);
                    if (logoUrl && typeof logoUrl === "string") {
                        try {
                            const bucket = admin.storage().bucket();
                            const matches = logoUrl.match(/\/o\/([^?]+)/);
                            if (matches && matches[1]) {
                                const decodedPath = decodeURIComponent(matches[1]);
                                await bucket
                                    .file(decodedPath)
                                    .delete()
                                    .catch((e) => {
                                    console.warn(`[deleteUserAccount] Storage delete company logo warning: ${e.message}`);
                                });
                            }
                        }
                        catch (storageErr) {
                            console.warn(`[deleteUserAccount] Could not delete company logo from storage: ${storageErr.message}`);
                        }
                    }
                    // Delete the company document
                    await companyRef.delete();
                    console.log(`[deleteUserAccount] Deleted company document: ${companyId}`);
                }
            }
        }
        // 4. Handle recruiter profile photo in Firebase Storage if any
        if (recruiterPhotoUrl && typeof recruiterPhotoUrl === "string") {
            try {
                const bucket = admin.storage().bucket();
                const matches = recruiterPhotoUrl.match(/\/o\/([^?]+)/);
                if (matches && matches[1]) {
                    const decodedPath = decodeURIComponent(matches[1]);
                    await bucket
                        .file(decodedPath)
                        .delete()
                        .catch((e) => {
                        console.warn(`[deleteUserAccount] Storage delete recruiter photo warning: ${e.message}`);
                    });
                }
            }
            catch (storageErr) {
                console.warn(`[deleteUserAccount] Could not delete recruiter photo from storage: ${storageErr.message}`);
            }
        }
        const batchSize = 400;
        let batch = db.batch();
        let opCount = 0;
        // 5. Delete recruiter notifications (notification_recruter)
        const notifQuery = await db
            .collection("notification_recruter")
            .where("recruiterId", "==", userId)
            .get();
        for (const doc of notifQuery.docs) {
            batch.delete(doc.ref);
            opCount++;
            if (opCount >= batchSize) {
                await batch.commit();
                batch = db.batch();
                opCount = 0;
            }
        }
        console.log(`[deleteUserAccount] Deleted ${notifQuery.docs.length} recruiter notifications`);
        // 6. Handle Jobs & Applications posted by this recruiter
        const jobsQuery = await db
            .collection("jobs")
            .where("recruiterId", "==", userId)
            .get();
        for (const jobDoc of jobsQuery.docs) {
            const jobId = jobDoc.id;
            // Clean up applications for this job
            const appsQuery = await db
                .collection("job_applications")
                .where("jobId", "==", jobId)
                .get();
            for (const appDoc of appsQuery.docs) {
                batch.delete(appDoc.ref);
                opCount++;
                if (opCount >= batchSize) {
                    await batch.commit();
                    batch = db.batch();
                    opCount = 0;
                }
            }
            // Delete the job doc
            batch.delete(jobDoc.ref);
            opCount++;
            if (opCount >= batchSize) {
                await batch.commit();
                batch = db.batch();
                opCount = 0;
            }
        }
        console.log(`[deleteUserAccount] Deleted ${jobsQuery.docs.length} jobs created by recruiter`);
        // 7. Handle Chats & Messages
        const chatsQuery = await db
            .collection("chats")
            .where("recruiterId", "==", userId)
            .get();
        for (const chatDoc of chatsQuery.docs) {
            // Delete messages in subcollection
            const messagesQuery = await chatDoc.ref.collection("messages").get();
            for (const msgDoc of messagesQuery.docs) {
                batch.delete(msgDoc.ref);
                opCount++;
                if (opCount >= batchSize) {
                    await batch.commit();
                    batch = db.batch();
                    opCount = 0;
                }
            }
            // Delete the chat document
            batch.delete(chatDoc.ref);
            opCount++;
            if (opCount >= batchSize) {
                await batch.commit();
                batch = db.batch();
                opCount = 0;
            }
        }
        console.log(`[deleteUserAccount] Deleted ${chatsQuery.docs.length} chat threads`);
        // 8. Delete user role doc and recruiter profile doc
        batch.delete(userDocRef);
        batch.delete(recruiterRef);
        opCount += 2;
        if (opCount > 0) {
            await batch.commit();
        }
        console.log(`[deleteUserAccount] Deleted users/${userId} and recruiters/${userId}`);
        // 9. Delete Firebase Auth User Record
        try {
            await admin.auth().deleteUser(userId);
            console.log(`[deleteUserAccount] Successfully deleted Firebase Auth user: ${userId}`);
        }
        catch (authErr) {
            if (authErr.code !== "auth/user-not-found") {
                console.error(`[deleteUserAccount] Error deleting Firebase Auth user:`, authErr);
                throw new https_1.HttpsError("internal", "Failed to delete authentication user record.");
            }
        }
        return {
            success: true,
            message: "User account and associated recruiter data permanently deleted.",
        };
    }
    catch (error) {
        if (error instanceof https_1.HttpsError) {
            throw error;
        }
        console.error("[deleteUserAccount] Unhandled error:", error);
        throw new https_1.HttpsError("internal", "An error occurred while deleting your account. Please try again.");
    }
});
// ==========================================
// Razorpay Subscription Configuration
// ==========================================
const SUBSCRIPTION_PLANS = [
    {
        id: "7_days_trial",
        name: "7 Days Trial",
        price: 1,
        amountPaise: 100, // 1.00 INR (100 paise)
        durationDays: 7,
    },
    {
        id: "1_month",
        name: "1 Month",
        price: 399,
        amountPaise: 39900, // 399.00 INR (39900 paise)
        durationDays: 30,
    },
    {
        id: "3_months",
        name: "3 Months",
        price: 569,
        amountPaise: 56900, // 569.00 INR (56900 paise)
        durationDays: 90,
    },
    {
        id: "6_months",
        name: "6 Months",
        price: 1079,
        amountPaise: 107900, // 1079.00 INR (107900 paise)
        durationDays: 180,
    },
    // Legacy / Recruiter compatibility plans
    {
        id: "trial_90_days_1_rupee",
        name: "Trial (90 Days)",
        price: 1,
        amountPaise: 100,
        durationDays: 90,
    },
    {
        id: "trial_60_days_1_rupee",
        name: "Trial (60 Days)",
        price: 1,
        amountPaise: 100,
        durationDays: 60,
    },
    {
        id: "monthly_1499",
        name: "Monthly Plan",
        price: 1499,
        amountPaise: 149900,
        durationDays: 30,
    },
    {
        id: "six_months_8549",
        name: "6 Months Plan",
        price: 8549,
        amountPaise: 854900,
        durationDays: 180,
    },
    {
        id: "yearly_17089",
        name: "Yearly Plan",
        price: 17089,
        amountPaise: 1708900,
        durationDays: 365,
    },
];
/**
 * createRazorpayOrder (us-central1)
 * Creates a server-side order with Razorpay.
 */
exports.createRazorpayOrder = (0, https_1.onCall)({ region: "us-central1", secrets: ["RAZORPAY_KEY_SECRET"] }, async (request) => {
    // 1. Strict Authentication Check
    if (!request.auth || !request.auth.uid) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in to create an order.");
    }
    const uid = request.auth.uid;
    const data = request.data;
    const planId = data === null || data === void 0 ? void 0 : data.planId;
    if (!planId) {
        throw new https_1.HttpsError("invalid-argument", "Plan ID is required.");
    }
    const plan = SUBSCRIPTION_PLANS.find((p) => p.id === planId);
    if (!plan) {
        throw new https_1.HttpsError("not-found", `Invalid subscription plan: ${planId}`);
    }
    // 2. Trial Plan Eligibility Verification
    if (plan.id === "trial_90_days_1_rupee" || plan.id === "trial_60_days_1_rupee") {
        const recruiterDoc = await db.collection("recruiters").doc(uid).get();
        if (recruiterDoc.exists) {
            const rData = recruiterDoc.data();
            if ((rData === null || rData === void 0 ? void 0 : rData.subscriptionPlanId) || (rData === null || rData === void 0 ? void 0 : rData.subscriptionTier)) {
                throw new https_1.HttpsError("failed-precondition", "The introductory trial offer is only available for first-time recruiter accounts.");
            }
        }
    }
    else if (plan.id === "7_days_trial" || plan.id === "free_trial_7d") {
        throw new https_1.HttpsError("failed-precondition", "The 7-day free trial has been discontinued. All candidates receive unlimited free job applications.");
    }
    // 3. Razorpay Secrets Validation
    let keyId;
    let keySecret;
    try {
        ({ keyId, keySecret } = (0, razorpay_helpers_1.getRazorpayCredentials)());
    }
    catch (credErr) {
        console.error("[createRazorpayOrder] RAZORPAY_KEY_SECRET is not configured.");
        throw credErr;
    }
    // 4. Create Order via Razorpay REST API
    try {
        const authHeader = (0, razorpay_helpers_1.buildRazorpayAuthHeader)(keyId, keySecret);
        const receipt = `ord_${uid.substring(0, 8)}_${Date.now()}`;
        const response = await fetch("https://api.razorpay.com/v1/orders", {
            method: "POST",
            headers: {
                "Content-Type": "application/json",
                Authorization: authHeader,
            },
            body: JSON.stringify({
                amount: plan.amountPaise,
                currency: "INR",
                receipt: receipt,
                notes: {
                    uid: uid,
                    planId: plan.id,
                    planName: plan.name,
                },
            }),
        });
        if (!response.ok) {
            const errText = await response.text();
            console.error("[createRazorpayOrder] Razorpay API error:", response.status, errText);
            throw new https_1.HttpsError("internal", `Payment gateway order creation failed: ${errText}`);
        }
        const orderData = (await response.json());
        console.log(`[createRazorpayOrder] Created order ${orderData.id} for user ${uid}, amount ${orderData.amount} ${orderData.currency}`);
        await db.collection("payment_transactions").doc(orderData.id).set({
            orderId: orderData.id,
            uid,
            planId: plan.id,
            planName: plan.name,
            amountPaise: plan.amountPaise,
            price: plan.price,
            durationDays: plan.durationDays,
            currency: orderData.currency || "INR",
            receipt: orderData.receipt || receipt,
            status: "created",
            gateway: "razorpay",
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        return {
            orderId: orderData.id,
            id: orderData.id,
            amount: orderData.amount,
            currency: orderData.currency,
            keyId,
        };
    }
    catch (err) {
        if (err instanceof https_1.HttpsError) {
            throw err;
        }
        console.error("[createRazorpayOrder] Unexpected error creating order:", err);
        throw new https_1.HttpsError("internal", "An error occurred while creating your payment order.");
    }
});
/**
 * verifyRazorpayPayment (us-central1)
 * Verifies Razorpay payment signature, verifies payment status with Razorpay API,
 * records payment receipt idempotently, and activates candidate or recruiter subscription using Firebase Admin SDK.
 */
exports.verifyRazorpayPayment = (0, https_1.onCall)({ region: "us-central1", secrets: ["RAZORPAY_KEY_SECRET"] }, async (request) => {
    var _a, _b, _c;
    // 1. Strict Authentication Check
    if (!request.auth || !request.auth.uid) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in to verify payment.");
    }
    const uid = request.auth.uid;
    const data = request.data;
    const paymentId = (_a = data === null || data === void 0 ? void 0 : data.paymentId) === null || _a === void 0 ? void 0 : _a.trim();
    if (!paymentId) {
        throw new https_1.HttpsError("invalid-argument", "Payment ID is required.");
    }
    // 2. Razorpay Secrets Validation
    let keyId;
    let keySecret;
    try {
        ({ keyId, keySecret } = (0, razorpay_helpers_1.getRazorpayCredentials)());
    }
    catch (credErr) {
        console.error("[verifyRazorpayPayment] RAZORPAY_KEY_SECRET is not configured.");
        throw credErr;
    }
    // 3. Signature Verification (constant-time HMAC-SHA256) if signature & orderId provided
    if (data.signature && data.orderId) {
        if (!(0, razorpay_helpers_1.verifyRazorpaySignature)(data.orderId, paymentId, data.signature, keySecret)) {
            console.error("[verifyRazorpayPayment] Signature mismatch for payment", paymentId);
            throw new https_1.HttpsError("invalid-argument", "Payment signature verification failed.");
        }
        console.log(`[verifyRazorpayPayment] Signature verified successfully for payment ${paymentId}`);
    }
    // 4. Fetch Payment Details from Razorpay API (always outside Firestore transactions)
    const authHeader = (0, razorpay_helpers_1.buildRazorpayAuthHeader)(keyId, keySecret);
    let rzpPayment = null;
    try {
        const rzpRes = await fetch(`https://api.razorpay.com/v1/payments/${paymentId}`, {
            method: "GET",
            headers: { Authorization: authHeader },
        });
        if (!rzpRes.ok) {
            const errText = await rzpRes.text();
            console.error("[verifyRazorpayPayment] Razorpay fetch payment error:", rzpRes.status, errText);
            throw new https_1.HttpsError("not-found", "Payment record not found on payment gateway.");
        }
        rzpPayment = await rzpRes.json();
    }
    catch (fetchErr) {
        if (fetchErr instanceof https_1.HttpsError)
            throw fetchErr;
        console.error("[verifyRazorpayPayment] Error fetching payment from Razorpay:", fetchErr);
        throw new https_1.HttpsError("internal", "Could not verify payment with payment gateway.");
    }
    const clientOrderId = (data.orderId || "").trim();
    const gatewayOrderId = (rzpPayment.order_id || "").toString().trim();
    if (clientOrderId && gatewayOrderId && gatewayOrderId !== clientOrderId) {
        throw new https_1.HttpsError("invalid-argument", "Payment does not match this order.");
    }
    const effectiveOrderId = clientOrderId || gatewayOrderId || "";
    // 5. Ownership & Authoritative Plan/Amount Resolution
    let txData = null;
    if (effectiveOrderId) {
        const txDoc = await db.collection("payment_transactions").doc(effectiveOrderId).get();
        if (txDoc.exists) {
            txData = txDoc.data() || null;
        }
        const txUid = txData === null || txData === void 0 ? void 0 : txData.uid;
        if (txUid && txUid !== uid) {
            throw new https_1.HttpsError("permission-denied", "This payment does not belong to your account.");
        }
    }
    if (((_b = rzpPayment.notes) === null || _b === void 0 ? void 0 : _b.uid) && rzpPayment.notes.uid !== uid) {
        throw new https_1.HttpsError("permission-denied", "This payment does not belong to your account.");
    }
    const { plan, expectedAmountPaise } = (0, razorpay_helpers_1.resolveAuthoritativePlan)({
        plans: SUBSCRIPTION_PLANS,
        txData,
        gatewayPayment: rzpPayment,
        clientPlanId: data === null || data === void 0 ? void 0 : data.planId,
    });
    // 6. Verify Currency, Amount, and Status (and capture authorized if needed)
    if (rzpPayment.currency !== "INR") {
        throw new https_1.HttpsError("invalid-argument", `Invalid payment currency: ${rzpPayment.currency}`);
    }
    if (Number(rzpPayment.amount) !== expectedAmountPaise) {
        throw new https_1.HttpsError("invalid-argument", `Payment amount mismatch. Expected: ₹${plan.price} (${expectedAmountPaise} paise), Found: ${rzpPayment.amount} paise.`);
    }
    if (rzpPayment.status === "authorized") {
        try {
            const captureRes = await fetch(`https://api.razorpay.com/v1/payments/${paymentId}/capture`, {
                method: "POST",
                headers: {
                    "Content-Type": "application/json",
                    Authorization: authHeader,
                },
                body: JSON.stringify({
                    amount: expectedAmountPaise,
                    currency: "INR",
                }),
            });
            if (captureRes.ok) {
                rzpPayment = await captureRes.json();
                console.log(`[verifyRazorpayPayment] Captured authorized payment ${paymentId}`);
            }
        }
        catch (capErr) {
            console.warn("[verifyRazorpayPayment] Capture attempt warning:", capErr);
        }
    }
    if (rzpPayment.status !== "captured") {
        throw new https_1.HttpsError("failed-precondition", `Payment is not yet captured (Status: ${rzpPayment.status}). Please wait or complete payment.`);
    }
    // 7. Determine User Role & Execute Transactional Idempotent Activation
    const userDoc = await db.collection("users").doc(uid).get();
    const userRole = (_c = userDoc.data()) === null || _c === void 0 ? void 0 : _c.role;
    const candidateDoc = await db.collection("candidates").doc(uid).get();
    const isCandidate = userRole === "candidate" || candidateDoc.exists;
    if (isCandidate) {
        const activation = await (0, razorpay_helpers_1.activateCandidateSubscriptionTx)({
            db,
            uid,
            plan,
            payment: rzpPayment,
            orderId: effectiveOrderId || null,
            signature: data.signature || null,
        });
        if (activation.alreadyProcessed) {
            console.log(`[verifyRazorpayPayment] Payment ${paymentId} already processed idempotently for candidate.`);
            return Object.assign(Object.assign({ success: true, verified: true, subscriptionActive: true, alreadyProcessed: true }, (activation.expiryDate ? { expiryDate: activation.expiryDate } : {})), { paymentId, planId: plan.id, message: "Payment has already been verified and activated." });
        }
        console.log(`[verifyRazorpayPayment] Successfully activated candidate subscription for user ${uid}, plan ${plan.id}, expiry ${activation.expiryDate}`);
        return {
            success: true,
            verified: true,
            subscriptionActive: true,
            expiryDate: activation.expiryDate,
            planId: plan.id,
            paymentId,
        };
    }
    // Recruiter workflow
    const recruiterActivation = await (0, razorpay_helpers_1.activateRecruiterSubscriptionTx)({
        db,
        uid,
        plan,
        payment: rzpPayment,
        orderId: effectiveOrderId || null,
        signature: data.signature || null,
    });
    if (recruiterActivation.alreadyProcessed) {
        console.log(`[verifyRazorpayPayment] Payment ${paymentId} already processed idempotently for recruiter.`);
        return Object.assign(Object.assign({ success: true, verified: true, alreadyProcessed: true }, (recruiterActivation.expiryDate ? { expiryDate: recruiterActivation.expiryDate } : {})), { message: "Payment has already been verified and activated." });
    }
    console.log(`[verifyRazorpayPayment] Successfully activated recruiter subscription for user ${uid}, plan ${plan.id}, expiry ${recruiterActivation.expiryDate}`);
    return {
        success: true,
        verified: true,
        subscriptionActive: true,
        expiryDate: recruiterActivation.expiryDate,
        planId: plan.id,
        paymentId,
    };
});
exports.sendEmailOtp = (0, https_1.onCall)({ region: "us-central1", secrets: ["SMTP_USER", "SMTP_PASS"] }, async (request) => {
    var _a, _b, _c;
    const data = request.data;
    const email = ((data === null || data === void 0 ? void 0 : data.email) || "").trim().toLowerCase();
    const phoneNumber = ((data === null || data === void 0 ? void 0 : data.phoneNumber) || "").toString().trim();
    if (!email || !email.includes("@")) {
        throw new https_1.HttpsError("invalid-argument", "A valid email address is required.");
    }
    // 1. Check if email already registered in auth or users collection
    try {
        const existingUser = await admin.auth().getUserByEmail(email).catch(() => null);
        if (existingUser) {
            const [userDoc, recruiterDoc] = await Promise.all([
                db.collection("users").doc(existingUser.uid).get(),
                db.collection("recruiters").doc(existingUser.uid).get(),
            ]);
            const isRecruiter = (userDoc.exists && ((_a = userDoc.data()) === null || _a === void 0 ? void 0 : _a.role) === "recruiter") || recruiterDoc.exists;
            if (isRecruiter) {
                throw new https_1.HttpsError("already-exists", "This email is already linked to a Recruiter account. Please use a different email address to register as a Candidate.");
            }
            throw new https_1.HttpsError("already-exists", "An account with this email address already exists. Please log in.");
        }
        const [recruiterByEmail, userByEmail] = await Promise.all([
            db.collection("recruiters").where("email", "==", email).limit(1).get(),
            db.collection("users").where("email", "==", email).limit(1).get(),
        ]);
        if (recruiterByEmail.docs.length > 0 ||
            (userByEmail.docs.length > 0 && ((_b = userByEmail.docs[0].data()) === null || _b === void 0 ? void 0 : _b.role) === "recruiter")) {
            throw new https_1.HttpsError("already-exists", "This email is already linked to a Recruiter account. Please use a different email address to register as a Candidate.");
        }
    }
    catch (err) {
        if (err instanceof https_1.HttpsError)
            throw err;
    }
    // 2. Check if phone number already registered with recruiter account
    if (phoneNumber) {
        try {
            const normalizedPhone = normalizeStoredPhone(phoneNumber);
            const variants = phoneLookupVariants(normalizedPhone);
            let isRecruiterPhone = false;
            if (variants.length > 0) {
                const recDocs = await db.collection("recruiters").where("phoneNumber", "in", variants).limit(1).get();
                if (recDocs.docs.length > 0) {
                    isRecruiterPhone = true;
                }
            }
            if (!isRecruiterPhone) {
                const matches = await findCandidateIdsForPhone(normalizedPhone);
                for (const uid of matches) {
                    const [uDoc, rDoc] = await Promise.all([
                        db.collection("users").doc(uid).get(),
                        db.collection("recruiters").doc(uid).get(),
                    ]);
                    if ((uDoc.exists && ((_c = uDoc.data()) === null || _c === void 0 ? void 0 : _c.role) === "recruiter") || rDoc.exists) {
                        isRecruiterPhone = true;
                        break;
                    }
                }
            }
            if (isRecruiterPhone) {
                throw new https_1.HttpsError("already-exists", "This phone number is already linked to a Recruiter account. Please use a different phone number to register as a Candidate.");
            }
        }
        catch (err) {
            if (err instanceof https_1.HttpsError)
                throw err;
        }
    }
    const otp = Math.floor(100000 + Math.random() * 900000).toString();
    const otpHash = crypto.createHash("sha256").update(`${email}:${otp}`).digest("hex");
    const expiresAt = admin.firestore.Timestamp.fromDate(new Date(Date.now() + 10 * 60 * 1000));
    await db.collection("email_otps").doc(email).set({
        email: email,
        otpHash: otpHash,
        expiresAt: expiresAt,
        attempts: 0,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    console.log(`[sendEmailOtp] Generated OTP for ${email}`);
    const emailSent = await sendOtpEmail(email, otp);
    if (!emailSent) {
        throw new https_1.HttpsError("internal", "Unable to send verification email. Please contact support or try again later.");
    }
    return {
        success: true,
        message: "OTP sent successfully to email.",
    };
});
exports.verifyEmailOtp = (0, https_1.onCall)({ region: "us-central1" }, async (request) => {
    const data = request.data;
    const email = ((data === null || data === void 0 ? void 0 : data.email) || "").trim().toLowerCase();
    const otp = ((data === null || data === void 0 ? void 0 : data.otp) || "").trim();
    if (!email || !otp || otp.length !== 6) {
        throw new https_1.HttpsError("invalid-argument", "Valid email and 6-digit OTP are required.");
    }
    const otpDocRef = db.collection("email_otps").doc(email);
    const otpDoc = await otpDocRef.get();
    if (!otpDoc.exists) {
        throw new https_1.HttpsError("not-found", "No OTP code request found for this email. Please request a new code.");
    }
    const otpData = otpDoc.data();
    const expiresAt = otpData.expiresAt.toDate();
    if (Date.now() > expiresAt.getTime()) {
        await otpDocRef.delete();
        throw new https_1.HttpsError("deadline-exceeded", "OTP has expired. Please request a new code.");
    }
    if (otpData.attempts >= 5) {
        await otpDocRef.delete();
        throw new https_1.HttpsError("resource-exhausted", "Too many failed attempts. Please request a new OTP code.");
    }
    const inputHash = crypto.createHash("sha256").update(`${email}:${otp}`).digest("hex");
    if (inputHash !== otpData.otpHash) {
        await otpDocRef.update({ attempts: admin.firestore.FieldValue.increment(1) });
        throw new https_1.HttpsError("invalid-argument", "Invalid OTP code. Please check and try again.");
    }
    await otpDocRef.delete();
    return {
        success: true,
        verified: true,
        message: "Email successfully verified.",
    };
});
function razorpayAuthHeader(keyId, keySecret) {
    return (0, razorpay_helpers_1.buildRazorpayAuthHeader)(keyId, keySecret);
}
function getRazorpayKeys() {
    try {
        return (0, razorpay_helpers_1.getRazorpayCredentials)();
    }
    catch (_a) {
        throw new https_1.HttpsError("failed-precondition", "Payment gateway is not configured. Please try again later.");
    }
}
async function razorpayRequest(path, method, body) {
    const { keyId, keySecret } = getRazorpayKeys();
    const response = await fetch(`https://api.razorpay.com/v1/${path}`, {
        method,
        headers: Object.assign({ Authorization: razorpayAuthHeader(keyId, keySecret) }, (body ? { "Content-Type": "application/json" } : {})),
        body: body ? JSON.stringify(body) : undefined,
    });
    if (!response.ok) {
        const errText = await response.text();
        console.error(`[razorpayRequest] ${method} ${path} failed:`, response.status, errText);
        throw new https_1.HttpsError("internal", "Could not confirm this payment with the payment gateway.");
    }
    return response.json();
}
async function activateCandidateSubscription(params) {
    return (0, razorpay_helpers_1.activateCandidateSubscriptionTx)({
        db,
        uid: params.uid,
        plan: params.plan,
        payment: params.payment,
        orderId: params.orderId,
        signature: params.signature || null,
    });
}
async function markTransaction(orderId, patch) {
    if (!orderId)
        return;
    await db.collection("payment_transactions").doc(orderId).set(Object.assign(Object.assign({}, patch), { updatedAt: admin.firestore.FieldValue.serverTimestamp() }), { merge: true });
}
/**
 * Backend is the source of truth. A Razorpay success callback is ignored until
 * this function sees a captured payment for an order this user created.
 */
async function settleRazorpayOrder(params) {
    var _a, _b, _c, _d, _e, _f;
    let orderId = (params.orderId || "").trim();
    const paymentId = (params.paymentId || "").trim();
    const txSnap = orderId
        ? await db.collection("payment_transactions").doc(orderId).get()
        : null;
    let tx = (txSnap === null || txSnap === void 0 ? void 0 : txSnap.exists) ? txSnap.data() || null : null;
    if (tx && tx.uid && tx.uid !== params.uid) {
        throw new https_1.HttpsError("permission-denied", "This payment does not belong to your account.");
    }
    let razorpayOrder = null;
    if (orderId) {
        try {
            razorpayOrder = await razorpayRequest(`orders/${orderId}`, "GET");
        }
        catch (err) {
            if (!tx)
                throw err;
            console.warn("[settleRazorpayOrder] Order fetch failed, using stored transaction:", err);
        }
    }
    let notesUid = ((_a = razorpayOrder === null || razorpayOrder === void 0 ? void 0 : razorpayOrder.notes) === null || _a === void 0 ? void 0 : _a.uid) || (tx === null || tx === void 0 ? void 0 : tx.uid);
    if (notesUid && notesUid !== params.uid) {
        throw new https_1.HttpsError("permission-denied", "This payment does not belong to your account.");
    }
    let payments = [];
    if (orderId) {
        const listed = await razorpayRequest(`orders/${orderId}/payments`, "GET");
        payments = Array.isArray(listed === null || listed === void 0 ? void 0 : listed.items) ? listed.items : [];
    }
    let fetchedSinglePayment = null;
    if (paymentId && !payments.some((item) => item.id === paymentId)) {
        try {
            fetchedSinglePayment = await razorpayRequest(`payments/${paymentId}`, "GET");
            if (fetchedSinglePayment) {
                payments.push(fetchedSinglePayment);
                if (!orderId && (fetchedSinglePayment === null || fetchedSinglePayment === void 0 ? void 0 : fetchedSinglePayment.order_id)) {
                    orderId = String(fetchedSinglePayment.order_id);
                    const discoveredTxSnap = await db.collection("payment_transactions").doc(orderId).get();
                    tx = discoveredTxSnap.exists ? discoveredTxSnap.data() || null : null;
                    if (tx && tx.uid && tx.uid !== params.uid) {
                        throw new https_1.HttpsError("permission-denied", "This payment does not belong to your account.");
                    }
                    try {
                        razorpayOrder = await razorpayRequest(`orders/${orderId}`, "GET");
                    }
                    catch (orderErr) {
                        if (!tx) {
                            console.warn("[settleRazorpayOrder] Discovered order fetch warning:", orderErr);
                        }
                    }
                }
            }
        }
        catch (err) {
            if (err instanceof https_1.HttpsError)
                throw err;
            console.warn("[settleRazorpayOrder] Could not fetch payment id:", err);
        }
    }
    notesUid = ((_b = razorpayOrder === null || razorpayOrder === void 0 ? void 0 : razorpayOrder.notes) === null || _b === void 0 ? void 0 : _b.uid) || ((_c = fetchedSinglePayment === null || fetchedSinglePayment === void 0 ? void 0 : fetchedSinglePayment.notes) === null || _c === void 0 ? void 0 : _c.uid) || (tx === null || tx === void 0 ? void 0 : tx.uid);
    if (notesUid && notesUid !== params.uid) {
        throw new https_1.HttpsError("permission-denied", "This payment does not belong to your account.");
    }
    if (params.signature && orderId && paymentId) {
        const { keySecret } = getRazorpayKeys();
        if (!(0, razorpay_helpers_1.verifyRazorpaySignature)(orderId, paymentId, params.signature, keySecret)) {
            throw new https_1.HttpsError("invalid-argument", "Payment signature verification failed.");
        }
    }
    const captured = payments.find((item) => item.status === "captured");
    const authorized = payments.find((item) => item.status === "authorized");
    const refunded = payments.find((item) => item.status === "refunded");
    let payment = captured || authorized || null;
    const { plan, expectedAmountPaise } = (0, razorpay_helpers_1.resolveAuthoritativePlan)({
        plans: SUBSCRIPTION_PLANS,
        txData: tx,
        gatewayOrder: razorpayOrder,
        gatewayPayment: payment || fetchedSinglePayment || payments[0] || null,
        clientPlanId: params.clientPlanId,
    });
    if (payment && payment.status === "authorized") {
        try {
            payment = await razorpayRequest(`payments/${payment.id}/capture`, "POST", {
                amount: expectedAmountPaise,
                currency: "INR",
            });
        }
        catch (captureErr) {
            console.error("[settleRazorpayOrder] Capture failed:", captureErr);
            await markTransaction(orderId, {
                status: "authorized",
                paymentId: payment.id,
                outcome: "refund_pending",
                uid: params.uid,
                planId: plan.id,
            });
            return {
                success: false,
                verified: false,
                subscriptionActive: false,
                outcome: "refund_pending",
                orderId,
                paymentId: payment.id,
                message: `Payment ${payment.id} was authorized but could not be completed. ` +
                    "If the amount was deducted, a refund will be issued within 5–7 working days.",
            };
        }
    }
    if (!payment || payment.status !== "captured") {
        const failed = payments.length > 0 && payments.every((item) => item.status === "failed");
        if (refunded && !captured) {
            await markTransaction(orderId, {
                status: "refunded",
                outcome: "failed",
                uid: params.uid,
                planId: plan.id,
                paymentId: refunded.id,
            });
            return {
                success: false,
                verified: false,
                subscriptionActive: false,
                outcome: "failed",
                orderId,
                paymentId: refunded.id,
                message: `Payment ${refunded.id} was refunded. Your subscription was not charged.`,
            };
        }
        await markTransaction(orderId, {
            status: failed ? "failed" : payments.length === 0 ? "created" : "pending",
            outcome: payments.length === 0 || failed ? "failed" : "pending",
            uid: params.uid,
            planId: plan.id,
            paymentId: ((_d = payments[0]) === null || _d === void 0 ? void 0 : _d.id) || null,
        });
        if (payments.length === 0 || failed) {
            return {
                success: false,
                verified: false,
                subscriptionActive: false,
                outcome: "failed",
                orderId,
                paymentId: ((_e = payments[0]) === null || _e === void 0 ? void 0 : _e.id) || null,
                message: failed
                    ? "Payment failed. No subscription was activated. If any amount was deducted, the bank reverses it automatically."
                    : "Payment was not completed. You have not been charged.",
            };
        }
        return {
            success: false,
            verified: false,
            subscriptionActive: false,
            outcome: "pending",
            orderId,
            paymentId: ((_f = payments[0]) === null || _f === void 0 ? void 0 : _f.id) || null,
            message: "Your payment is still processing. We will activate the subscription when the bank confirms it. You will not be charged twice.",
        };
    }
    if (payment.currency !== "INR" || Number(payment.amount) !== expectedAmountPaise) {
        await markTransaction(orderId, {
            status: "captured",
            outcome: "refund_pending",
            paymentId: payment.id,
            uid: params.uid,
            planId: plan.id,
            gatewayAmount: payment.amount,
        });
        return {
            success: false,
            verified: false,
            subscriptionActive: false,
            outcome: "refund_pending",
            orderId,
            paymentId: payment.id,
            message: `We received payment ${payment.id}, but the amount does not match this plan. ` +
                "The subscription was not activated. A refund will be issued within 5–7 working days.",
        };
    }
    if (payment.order_id && orderId && payment.order_id !== orderId) {
        throw new https_1.HttpsError("invalid-argument", "Payment does not match this order.");
    }
    try {
        const activated = await activateCandidateSubscription({
            uid: params.uid,
            plan,
            payment,
            orderId: orderId || payment.order_id,
            signature: params.signature || null,
        });
        return {
            success: true,
            verified: true,
            subscriptionActive: true,
            outcome: activated.alreadyProcessed ? "already_subscribed" : "subscribed",
            orderId: orderId || payment.order_id,
            paymentId: payment.id,
            planId: plan.id,
            expiryDate: activated.expiryDate,
            message: activated.alreadyProcessed
                ? "This payment is already applied. Your subscription is active."
                : "Payment confirmed. Your subscription is active.",
        };
    }
    catch (activationErr) {
        console.error("[settleRazorpayOrder] Activation failed after capture:", activationErr);
        await markTransaction(orderId || payment.order_id, {
            status: "captured",
            outcome: "refund_pending",
            paymentId: payment.id,
            uid: params.uid,
            planId: plan.id,
        });
        return {
            success: false,
            verified: false,
            subscriptionActive: false,
            outcome: "refund_pending",
            orderId: orderId || payment.order_id,
            paymentId: payment.id,
            message: `Payment ${payment.id} was received, but the subscription could not be activated. ` +
                "A refund will be issued within 5–7 working days if it stays inactive. Keep this transaction ID.",
        };
    }
}
exports.confirmRazorpayPayment = (0, https_1.onCall)({ region: "us-central1", secrets: ["RAZORPAY_KEY_SECRET"] }, async (request) => {
    var _a;
    if (!((_a = request.auth) === null || _a === void 0 ? void 0 : _a.uid)) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in to confirm a payment.");
    }
    const data = request.data;
    if (!(data === null || data === void 0 ? void 0 : data.orderId) && !(data === null || data === void 0 ? void 0 : data.paymentId)) {
        throw new https_1.HttpsError("invalid-argument", "A payment or order ID is required.");
    }
    return settleRazorpayOrder({
        uid: request.auth.uid,
        orderId: data.orderId,
        paymentId: data.paymentId,
        signature: data.signature,
        clientPlanId: data.planId,
    });
});
exports.reconcileMyPayments = (0, https_1.onCall)({ region: "us-central1", secrets: ["RAZORPAY_KEY_SECRET"] }, async (request) => {
    var _a;
    if (!((_a = request.auth) === null || _a === void 0 ? void 0 : _a.uid)) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in.");
    }
    const uid = request.auth.uid;
    const snap = await db.collection("payment_transactions").where("uid", "==", uid).get();
    return (0, razorpay_helpers_1.reconcileUserPaymentTransactions)({
        docs: snap.docs,
        settleOrder: (doc) => settleRazorpayOrder({
            uid,
            orderId: doc.id,
            clientPlanId: doc.data().planId,
        }),
        onError: (docId, err) => {
            console.warn(`[reconcileMyPayments] Could not settle ${docId}:`, err);
        },
    });
});
function normalizeStoredPhone(phone) {
    const trimmed = (phone || "").trim();
    if (!trimmed)
        return "";
    let cleaned = trimmed.replace(/[\s\-()]/g, "");
    if (cleaned.startsWith("+")) {
        const digits = cleaned.slice(1).replace(/\D/g, "");
        return digits ? `+${digits}` : "";
    }
    cleaned = cleaned.replace(/\D/g, "");
    if (!cleaned)
        return "";
    if (cleaned.length === 10)
        return `+91${cleaned}`;
    if (cleaned.length === 11 && cleaned.startsWith("0"))
        return `+91${cleaned.slice(1)}`;
    if (cleaned.length === 12 && cleaned.startsWith("91"))
        return `+${cleaned}`;
    return cleaned.startsWith("+") ? cleaned : `+${cleaned}`;
}
function phoneLookupVariants(phone) {
    const normalized = normalizeStoredPhone(phone);
    const digits = normalized.replace(/\D/g, "");
    const last10 = digits.length >= 10 ? digits.slice(-10) : digits;
    const variants = new Set();
    if (phone.trim())
        variants.add(phone.trim());
    if (normalized)
        variants.add(normalized);
    if (digits)
        variants.add(digits);
    if (last10) {
        variants.add(last10);
        variants.add(`+91${last10}`);
        variants.add(`91${last10}`);
    }
    return Array.from(variants).filter(Boolean).slice(0, 10);
}
async function authUserHasEmail(uid) {
    try {
        const user = await admin.auth().getUser(uid);
        if (user.email)
            return true;
        return (user.providerData || []).some((provider) => provider.providerId === "password" || provider.providerId === "google.com");
    }
    catch (_a) {
        return false;
    }
}
async function isDisposablePhoneUser(uid) {
    try {
        const user = await admin.auth().getUser(uid);
        if (user.email)
            return false;
        const providers = (user.providerData || []).map((provider) => provider.providerId);
        if (providers.some((provider) => provider !== "phone"))
            return false;
        return providers.length === 0 || providers.every((provider) => provider === "phone");
    }
    catch (err) {
        return (err === null || err === void 0 ? void 0 : err.code) === "auth/user-not-found";
    }
}
async function findCandidateIdsForPhone(phoneNumber) {
    const variants = phoneLookupVariants(phoneNumber);
    const ids = new Set();
    if (variants.length > 0) {
        const [byPhone, byUserPhone, byDigits] = await Promise.all([
            db.collection("candidates").where("phoneNumber", "in", variants).limit(10).get(),
            db.collection("users").where("phoneNumber", "in", variants).limit(10).get(),
            phoneNumber.replace(/\D/g, "").length >= 10
                ? db
                    .collection("candidates")
                    .where("phoneDigits", "==", phoneNumber.replace(/\D/g, "").slice(-10))
                    .limit(10)
                    .get()
                    .catch(() => null)
                : Promise.resolve(null),
        ]);
        byPhone.docs.forEach((doc) => ids.add(doc.id));
        byUserPhone.docs.forEach((doc) => ids.add(doc.id));
        byDigits === null || byDigits === void 0 ? void 0 : byDigits.docs.forEach((doc) => ids.add(doc.id));
    }
    try {
        const authUser = await admin.auth().getUserByPhoneNumber(normalizeStoredPhone(phoneNumber));
        ids.add(authUser.uid);
    }
    catch (_a) {
        // Number is not linked on an auth user yet.
    }
    return Array.from(ids);
}
async function choosePrimaryCandidate(ids) {
    const registered = [];
    for (const id of ids) {
        // A phone-only Firebase user is created just by requesting an OTP.
        // That is not an account. Only an email (or Google) account can sign in.
        if (await authUserHasEmail(id))
            registered.push(id);
    }
    if (registered.length === 0)
        return null;
    if (registered.length === 1)
        return registered[0];
    throw new https_1.HttpsError("already-exists", "More than one account uses this mobile number. Sign in with your email and password.");
}
exports.syncVerifiedPhone = (0, https_1.onCall)({ region: "us-central1" }, async (request) => {
    var _a, _b, _c, _d, _e, _f;
    if (!((_a = request.auth) === null || _a === void 0 ? void 0 : _a.uid)) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in to save a mobile number.");
    }
    const uid = request.auth.uid;
    const phoneNumber = normalizeStoredPhone((((_b = request.data) === null || _b === void 0 ? void 0 : _b.phoneNumber) || "").toString());
    if (!phoneNumber || phoneNumber.replace(/\D/g, "").length < 8) {
        throw new https_1.HttpsError("invalid-argument", "Enter a valid mobile number.");
    }
    const userDoc = await db.collection("users").doc(uid).get();
    if (userDoc.exists && ((_c = userDoc.data()) === null || _c === void 0 ? void 0 : _c.role) && ((_d = userDoc.data()) === null || _d === void 0 ? void 0 : _d.role) !== "candidate") {
        throw new https_1.HttpsError("permission-denied", "Only a candidate account can save this mobile number.");
    }
    const matches = await findCandidateIdsForPhone(phoneNumber);
    const otherRealAccounts = [];
    for (const id of matches) {
        if (id === uid)
            continue;
        if (await authUserHasEmail(id))
            otherRealAccounts.push(id);
    }
    if (otherRealAccounts.length > 0) {
        for (const otherId of otherRealAccounts) {
            const [uDoc, rDoc] = await Promise.all([
                db.collection("users").doc(otherId).get(),
                db.collection("recruiters").doc(otherId).get(),
            ]);
            if ((uDoc.exists && ((_e = uDoc.data()) === null || _e === void 0 ? void 0 : _e.role) === "recruiter") || rDoc.exists) {
                throw new https_1.HttpsError("already-exists", "This phone number is already linked to a Recruiter account. Please use a different phone number to register as a Candidate.");
            }
        }
        throw new https_1.HttpsError("already-exists", "This mobile number is already registered to another account. Sign in with that account, or use a different number.");
    }
    let phoneOwner = null;
    try {
        phoneOwner = await admin.auth().getUserByPhoneNumber(phoneNumber);
    }
    catch (_g) {
        phoneOwner = null;
    }
    if (phoneOwner && phoneOwner.uid !== uid) {
        if (!(await isDisposablePhoneUser(phoneOwner.uid))) {
            const [uDoc, rDoc] = await Promise.all([
                db.collection("users").doc(phoneOwner.uid).get(),
                db.collection("recruiters").doc(phoneOwner.uid).get(),
            ]);
            if ((uDoc.exists && ((_f = uDoc.data()) === null || _f === void 0 ? void 0 : _f.role) === "recruiter") || rDoc.exists) {
                throw new https_1.HttpsError("already-exists", "This phone number is already linked to a Recruiter account. Please use a different phone number to register as a Candidate.");
            }
            throw new https_1.HttpsError("already-exists", "This mobile number is already registered to another account.");
        }
    }
    else {
        try {
            await admin.auth().updateUser(uid, { phoneNumber });
        }
        catch (err) {
            console.error("[syncVerifiedPhone] Could not attach phone to auth user:", err);
            throw new https_1.HttpsError("failed-precondition", "The code was verified, but this number could not be attached. Please try again.");
        }
    }
    const digits = phoneNumber.replace(/\D/g, "").slice(-10);
    const payload = { phoneNumber, phoneDigits: digits };
    await db.collection("candidates").doc(uid).set(payload, { merge: true });
    await db.collection("users").doc(uid).set(payload, { merge: true });
    return { success: true, phoneNumber };
});
exports.loginWithPhoneOtp = (0, https_1.onCall)({ region: "us-central1" }, async (request) => {
    var _a;
    const data = request.data;
    const idToken = ((data === null || data === void 0 ? void 0 : data.idToken) || "").trim();
    if (!idToken) {
        throw new https_1.HttpsError("invalid-argument", "ID Token is required.");
    }
    try {
        // 1. Verify the ID token using Admin SDK (decodes RS256 token)
        const decodedToken = await admin.auth().verifyIdToken(idToken);
        const tempUid = decodedToken.uid;
        const phoneNumber = decodedToken.phone_number;
        if (!phoneNumber) {
            throw new https_1.HttpsError("invalid-argument", "ID token does not contain a verified phone number.");
        }
        const normalizedPhone = normalizeStoredPhone(phoneNumber);
        console.log(`[loginWithPhoneOtp] Verified phone number: ${normalizedPhone} for session UID: ${tempUid}`);
        const matches = await findCandidateIdsForPhone(normalizedPhone);
        const primaryUid = await choosePrimaryCandidate(matches);
        const phoneOnlySession = !primaryUid || (primaryUid === tempUid && !(await authUserHasEmail(tempUid)));
        if (phoneOnlySession) {
            throw new https_1.HttpsError("not-found", "No account uses this mobile number yet. Create an account with email, then add this number in Edit Profile.");
        }
        const [userDoc, candidateDoc, recruiterDoc] = await Promise.all([
            db.collection("users").doc(primaryUid).get(),
            db.collection("candidates").doc(primaryUid).get(),
            db.collection("recruiters").doc(primaryUid).get(),
        ]);
        const role = (_a = userDoc.data()) === null || _a === void 0 ? void 0 : _a.role;
        if ((role && role !== "candidate" && !candidateDoc.exists) || recruiterDoc.exists) {
            throw new https_1.HttpsError("permission-denied", "This phone number is already linked to a Recruiter account. Please use a different phone number to register as a Candidate.");
        }
        const digits = normalizedPhone.replace(/\D/g, "").slice(-10);
        if (candidateDoc.exists) {
            await candidateDoc.ref.set({ phoneNumber: normalizedPhone, phoneDigits: digits }, { merge: true });
        }
        if (userDoc.exists) {
            await userDoc.ref.set({ phoneNumber: normalizedPhone, phoneDigits: digits }, { merge: true });
        }
        const customToken = await admin.auth().createCustomToken(primaryUid, {
            loginProvider: "phone_otp",
        });
        console.log(`[loginWithPhoneOtp] Custom token issued for ${primaryUid}`);
        return {
            success: true,
            customToken,
            uid: primaryUid,
        };
    }
    catch (error) {
        if (error instanceof https_1.HttpsError) {
            throw error;
        }
        console.error("[loginWithPhoneOtp] Error verifying phone OTP token:", error);
        throw new https_1.HttpsError("internal", error.message || "Failed to process phone OTP login.");
    }
});
function generateStructuredFallbackGuidance(skillScores, targetJobTitle, targetJobSkills = []) {
    const skills = Object.keys(skillScores);
    const skillsToStrengthen = skills.map((skill) => {
        const score = Math.round(Number(skillScores[skill]) || 0);
        const guidance = score >= 75
            ? "Strong foundation. Focus on advanced patterns, optimization, and system design."
            : score >= 60
                ? "Solid foundation. Practice practical scenarios and hands-on projects to boost your confidence."
                : "Great start. Strengthen core fundamentals and review key practical concepts.";
        return {
            skill,
            score,
            guidance,
            roadmapSteps: [
                {
                    stepNumber: 1,
                    title: "Build the basics",
                    description: "Master core principles and fundamental concepts",
                    actionHeader: "LEARN",
                    actionItems: [
                        `Review core syntax and essential fundamentals of ${skill}`,
                        `Understand key terminology, best practices, and data structures`,
                        `Explore documentation and standard design patterns in ${skill}`,
                    ],
                },
                {
                    stepNumber: 2,
                    title: "Practice hands-on",
                    description: "Build practical projects and realistic mini-applications",
                    actionHeader: "DO",
                    actionItems: [
                        `Build 2-3 focused mini-projects implementing ${skill} features`,
                        `Solve real-world challenges and debug common edge cases`,
                        `Refactor existing code to adhere to clean code standards`,
                    ],
                },
                {
                    stepNumber: 3,
                    title: "Go deeper",
                    description: "Tackle performance, optimization, and edge cases",
                    actionHeader: "FOCUS ON",
                    actionItems: [
                        `Learn performance optimization techniques in ${skill}`,
                        `Study architectural patterns, modularity, and security standards`,
                        `Implement automated unit testing and error handling`,
                    ],
                },
                {
                    stepNumber: 4,
                    title: "Check your progress",
                    description: "Validate your improvement with practical assessments",
                    actionHeader: "CHECK YOUR PROGRESS",
                    actionItems: [
                        `Retake the ${skill} assessment to verify score improvement`,
                        `Showcase your projects in your candidate profile portfolio`,
                    ],
                },
            ],
        };
    });
    const summary = skills.length > 0
        ? `You have demonstrated a solid technical foundation across ${skills.join(", ")}. Targeted hands-on practice will help you reach full career readiness.`
        : "Complete skill assessments to receive tailored learning paths for your career journey.";
    const advice = targetJobTitle && targetJobTitle.trim().length > 0
        ? `To excel as a ${targetJobTitle.trim()}, focus on mastering the key required technologies and building end-to-end projects that highlight both your technical proficiency and problem-solving ability.`
        : "Maintain consistent daily practice across your assessed skills and validate your progress by retaking assessments as you build projects.";
    return {
        overallSummary: summary,
        skillsToStrengthen,
        jobMatchAdvice: advice,
    };
}
/**
 * Core handler for Career Readiness guidance with shared AI trial quota,
 * distributed signature locking, and monotonic cache sequence integration.
 * Exported to allow focused unit testing with mock Firestore and fetch.
 */
async function handleGetCareerReadinessGuidance(request, firestoreDb = db, fetchFn = fetch) {
    var _a, _b, _c, _d, _e;
    // 1. Authentication Check
    if (!request.auth || !request.auth.uid) {
        throw new https_1.HttpsError("unauthenticated", "The function must be called while authenticated.");
    }
    const userId = request.auth.uid;
    // 2. Payload and Input Validation
    const data = request.data;
    if (!data) {
        throw new https_1.HttpsError("invalid-argument", "Missing request payload.");
    }
    const { requestId, skillScores = {}, targetJobTitle = "", targetJobSkills = [], forceRefresh = false } = data;
    if (!requestId || typeof requestId !== "string" || !(0, ai_usage_1.isValidUuidV4)(requestId)) {
        throw new https_1.HttpsError("invalid-argument", "A valid RFC 4122 UUIDv4 requestId is required for career readiness guidance.");
    }
    const normalizedScores = typeof skillScores === "object" && skillScores !== null && !Array.isArray(skillScores)
        ? skillScores
        : {};
    const normalizedTitle = typeof targetJobTitle === "string" ? targetJobTitle.trim() : "";
    const normalizedSkills = Array.isArray(targetJobSkills)
        ? targetJobSkills.filter((s) => typeof s === "string")
        : [];
    const isForceRefresh = Boolean(forceRefresh);
    // 3. Canonical Cache Signature Calculation
    const sortedScores = Object.keys(normalizedScores)
        .sort()
        .reduce((acc, k) => {
        acc[k] = Math.round(Number(normalizedScores[k]) || 0);
        return acc;
    }, {});
    const cacheSignature = crypto
        .createHash("sha256")
        .update(JSON.stringify({
        scores: sortedScores,
        title: normalizedTitle,
        skills: [...normalizedSkills].sort(),
    }))
        .digest("hex");
    // 4. Shared AI Quota Reservation, Cache Readiness & Lock Acquisition
    const reservation = await (0, ai_usage_1.acquireCareerReadinessReservationAndLock)(firestoreDb, {
        uid: userId,
        requestId,
        signature: cacheSignature,
        forceRefresh: isForceRefresh,
    });
    let reservationSeq = undefined;
    let isReserved = false;
    let isCommitted = false;
    switch (reservation.action) {
        case "PROCEED_TRIAL":
        case "PROCEED_PAID":
            isReserved = true;
            reservationSeq = reservation.seq !== undefined ? reservation.seq : undefined;
            break;
        case "RETURN_CACHE":
        case "REPLAY_PAYLOAD":
            return reservation.payload;
        case "WAIT_FOR_LOCK":
            throw new https_1.HttpsError("unavailable", reservation.message || "Career readiness guidance is currently being generated for this profile. Please wait or retry shortly.");
        case "QUOTA_EXHAUSTED":
            throw new https_1.HttpsError("resource-exhausted", reservation.message || "All 3 trial AI attempts have been used. Upgrade to Premium.");
        case "UNAUTHORIZED":
            throw new https_1.HttpsError("permission-denied", reservation.message || "An active subscription or free trial is required.");
        case "NOT_FOUND":
            throw new https_1.HttpsError("permission-denied", reservation.message || "Candidate profile not found or unauthorized.");
        case "IN_PROGRESS":
            throw new https_1.HttpsError("unavailable", reservation.message || "Career readiness guidance is currently being generated for this request. Please wait or retry shortly.");
        case "COMPLETED_PAYLOAD_EXPIRED":
            throw new https_1.HttpsError("deadline-exceeded", reservation.message || "Previous request completed, but response payload has expired. Please submit a new request.");
        case "REJECT_TERMINAL":
        case "EXPIRED_CLEANED":
            throw new https_1.HttpsError("failed-precondition", reservation.message || `Cannot reuse request ID in terminal state: ${requestId}`);
        case "REJECT_FEATURE_MISMATCH":
        case "REJECT_SIGNATURE_MISMATCH":
            throw new https_1.HttpsError("invalid-argument", reservation.message || "Request ID cannot be reused across different features or signatures.");
        default:
            throw new https_1.HttpsError("internal", `Unexpected reservation state: ${reservation.action}`);
    }
    const safeRefund = async (reason) => {
        if (!isReserved || isCommitted)
            return;
        isReserved = false;
        try {
            await (0, ai_usage_1.refundAiRequest)(firestoreDb, {
                uid: userId,
                requestId,
                feature: "career_readiness",
                signature: cacheSignature,
                failureReason: reason,
            });
        }
        catch (refundErr) {
            console.error(`[getCareerReadinessGuidance] Error during refund for ${requestId}:`, refundErr);
        }
    };
    try {
        const apiKey = (process.env.GEMINI_API_KEY || "").trim();
        if (!apiKey) {
            throw new https_1.HttpsError("failed-precondition", "AI service is currently misconfigured.");
        }
        const candidateModels = getCandidateModels(process.env.GEMINI_MODEL);
        const skillsFormatted = Object.entries(normalizedScores)
            .map(([skill, score]) => `- ${skill}: ${score}%`)
            .join("\n");
        let prompt = `Analyze the candidate's technical skill assessment scores and provide supportive, practical, step-by-step career readiness guidance.

Candidate Skill Scores:
${skillsFormatted || "No skills assessed yet."}`;
        if (normalizedTitle && normalizedSkills.length > 0) {
            prompt += `\n\nTarget Job Role: "${normalizedTitle}"\nRequired Job Skills: ${normalizedSkills.join(", ")}`;
        }
        prompt += `\n\nIMPORTANT RULES:
1. Use supportive, encouraging tone. DO NOT use harsh labels like "failed", "poor", "weak", or "bad".
2. Focus on practical improvement steps, key concepts to review, and clear actionable roadmap.
3. The response MUST be a valid raw JSON object matching this structure:
{
  "overallSummary": "A concise supportive summary of current skill readiness and main recommendation.",
  "skillsToStrengthen": [
    {
      "skill": "Skill Name",
      "score": 45,
      "guidance": "Short encouraging 1-line summary for this skill.",
      "roadmapSteps": [
        {
          "stepNumber": 1,
          "title": "Build the basics",
          "description": "Short focus summary",
          "actionHeader": "LEARN",
          "actionItems": [
            "Data modeling concepts",
            "Relationships & schema basics",
            "Basic DAX measures (CALCULATE, RELATED)"
          ]
        },
        {
          "stepNumber": 2,
          "title": "Practice",
          "description": "Short focus summary",
          "actionHeader": "DO",
          "actionItems": [
            "Create a multi-page interactive dashboard",
            "Use open-source datasets for hands-on practice"
          ]
        },
        {
          "stepNumber": 3,
          "title": "Go deeper",
          "description": "Short focus summary",
          "actionHeader": "FOCUS ON",
          "actionItems": [
            "Power Query data cleansing",
            "Schema optimization & query tuning"
          ]
        },
        {
          "stepNumber": 4,
          "title": "Check your progress",
          "description": "Short focus summary",
          "actionHeader": "CHECK YOUR PROGRESS",
          "actionItems": [
            "Retake assessment to verify score improvement"
          ]
        }
      ]
    }
  ],
  "jobMatchAdvice": "Specific advice on preparing for the target job role (or empty string if no target job)."
}
Do NOT wrap output in markdown codeblocks. Return pure valid JSON.`;
        let responseText = "";
        let lastErrorText = "";
        let hasExplicitDailyQuotaExhaustion = false;
        let hasServiceUnavailable = false;
        const startTime = Date.now();
        const MAX_TOTAL_BUDGET_MS = 55000;
        const PER_REQUEST_TIMEOUT_MS = 25000;
        const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
        modelLoop: for (const modelName of candidateModels) {
            const remainingBudget = MAX_TOTAL_BUDGET_MS - (Date.now() - startTime);
            if (remainingBudget < 5000) {
                console.warn(`[getCareerReadinessGuidance] Remaining execution budget (${remainingBudget}ms) too low. Terminating fallback loop.`);
                break;
            }
            const maxModelRetries = 1;
            for (let attempt = 0; attempt <= maxModelRetries; attempt++) {
                const attemptBudget = MAX_TOTAL_BUDGET_MS - (Date.now() - startTime);
                const requestTimeoutMs = calculateRequestTimeout(attemptBudget, PER_REQUEST_TIMEOUT_MS, 5000);
                if (requestTimeoutMs === 0) {
                    console.warn(`[getCareerReadinessGuidance] Execution budget exhausted (${attemptBudget}ms remaining).`);
                    break modelLoop;
                }
                const controller = new AbortController();
                const timeoutId = setTimeout(() => controller.abort(), requestTimeoutMs);
                try {
                    const response = await fetchFn(`https://generativelanguage.googleapis.com/v1beta/models/${modelName}:generateContent?key=${apiKey}`, {
                        method: "POST",
                        headers: { "Content-Type": "application/json" },
                        signal: controller.signal,
                        body: JSON.stringify({
                            contents: [{ parts: [{ text: prompt }] }],
                            generationConfig: {
                                temperature: 0.6,
                                responseMimeType: "application/json",
                            },
                        }),
                    });
                    let isBlockedResponse = false;
                    if (response.ok) {
                        const responseData = await response.json();
                        const candidate = (_a = responseData === null || responseData === void 0 ? void 0 : responseData.candidates) === null || _a === void 0 ? void 0 : _a[0];
                        const finishReason = candidate === null || candidate === void 0 ? void 0 : candidate.finishReason;
                        const blockReason = (_b = responseData === null || responseData === void 0 ? void 0 : responseData.promptFeedback) === null || _b === void 0 ? void 0 : _b.blockReason;
                        if (blockReason || (finishReason && finishReason !== "STOP" && finishReason !== "MAX_TOKENS")) {
                            console.warn(`[getCareerReadinessGuidance] Model ${modelName} returned HTTP 200 with blocked/non-STOP status: blockReason=${blockReason}, finishReason=${finishReason}`);
                            lastErrorText = `HTTP 200 response blocked (blockReason: ${blockReason || "none"}, finishReason: ${finishReason || "none"})`;
                            isBlockedResponse = true;
                            break;
                        }
                        else {
                            const text = (_e = (_d = (_c = candidate === null || candidate === void 0 ? void 0 : candidate.content) === null || _c === void 0 ? void 0 : _c.parts) === null || _d === void 0 ? void 0 : _d[0]) === null || _e === void 0 ? void 0 : _e.text;
                            if (text && typeof text === "string" && text.trim().length > 0) {
                                let cleanJson = text.trim();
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
                                try {
                                    const parsed = JSON.parse(cleanJson);
                                    if (parsed &&
                                        typeof parsed === "object" &&
                                        typeof parsed.overallSummary === "string" &&
                                        Array.isArray(parsed.skillsToStrengthen)) {
                                        responseText = cleanJson;
                                        console.log(`[getCareerReadinessGuidance] Successfully generated & validated content using model: ${modelName}`);
                                        break modelLoop;
                                    }
                                    else {
                                        console.warn(`[getCareerReadinessGuidance] Model ${modelName} returned JSON missing required schema fields.`);
                                        lastErrorText = "HTTP 200 returned JSON missing required schema fields";
                                    }
                                }
                                catch (jsonErr) {
                                    console.warn(`[getCareerReadinessGuidance] Model ${modelName} returned invalid/truncated JSON (finishReason: ${finishReason}): ${jsonErr.message}`);
                                    lastErrorText = `HTTP 200 returned invalid/truncated JSON (finishReason: ${finishReason || "unknown"})`;
                                }
                            }
                            else {
                                console.warn(`[getCareerReadinessGuidance] Model ${modelName} returned HTTP 200 but text content was empty or missing.`);
                                lastErrorText = "HTTP 200 returned empty text payload";
                            }
                        }
                    }
                    else {
                        lastErrorText = await response.text().catch(() => "");
                    }
                    const status = response.status;
                    console.warn(`[getCareerReadinessGuidance] Model ${modelName} attempt ${attempt + 1} status ${status}: ${lastErrorText.slice(0, 200)}`);
                    const errClassification = classifyGeminiError(status, lastErrorText, response.headers.get("retry-after"));
                    if (errClassification.hasServiceUnavailable) {
                        hasServiceUnavailable = true;
                        console.warn(`[getCareerReadinessGuidance] Model ${modelName} returned 503 High Demand. Fast failover to next model.`);
                        break;
                    }
                    if (errClassification.isDailyQuotaExhausted) {
                        hasExplicitDailyQuotaExhaustion = true;
                    }
                    if (errClassification.isPermanentSkip || isBlockedResponse) {
                        console.warn(`[getCareerReadinessGuidance] Model ${modelName} encountered non-retryable status ${status}. Skipping model.`);
                        break;
                    }
                    const isTransientError = errClassification.isTransientError || (response.ok && !responseText);
                    if (isTransientError && attempt < maxModelRetries) {
                        const backoffMs = errClassification.retryDelayMs > 0
                            ? Math.min(errClassification.retryDelayMs, 2000)
                            : Math.min(Math.pow(2, attempt) * 1000 + Math.floor(Math.random() * 500), 2000);
                        const remainingForDelay = MAX_TOTAL_BUDGET_MS - (Date.now() - startTime);
                        const safeBackoffMs = calculateSafeDelay(backoffMs, remainingForDelay, 5000);
                        if (safeBackoffMs === 0)
                            break modelLoop;
                        console.log(`[getCareerReadinessGuidance] Retrying model ${modelName} in ${safeBackoffMs}ms (attempt ${attempt + 1}/${maxModelRetries})...`);
                        await delay(safeBackoffMs);
                        continue;
                    }
                    break;
                }
                catch (e) {
                    lastErrorText = e.message || String(e);
                    console.warn(`[getCareerReadinessGuidance] Exception trying model ${modelName} attempt ${attempt + 1}: ${lastErrorText}`);
                    if (e.name === "AbortError" || lastErrorText.includes("aborted")) {
                        console.warn(`[getCareerReadinessGuidance] Model ${modelName} timed out after ${requestTimeoutMs}ms. Fast failover to next model.`);
                        break;
                    }
                    if (attempt < maxModelRetries) {
                        const remainingForDelay = MAX_TOTAL_BUDGET_MS - (Date.now() - startTime);
                        const safeCatchDelay = calculateSafeDelay(1000 * (attempt + 1), remainingForDelay, 5000);
                        if (safeCatchDelay === 0)
                            break modelLoop;
                        await delay(safeCatchDelay);
                    }
                }
                finally {
                    clearTimeout(timeoutId);
                }
            }
            if (responseText) {
                break;
            }
        }
        if (!responseText) {
            console.warn(`[getCareerReadinessGuidance] Gemini unavailable (dailyQuotaExhausted: ${hasExplicitDailyQuotaExhaustion}, serviceUnavailable: ${hasServiceUnavailable}, lastError: ${lastErrorText.slice(0, 100)}). Generating structured preparation fallback plan.`);
            const fallbackData = generateStructuredFallbackGuidance(normalizedScores, normalizedTitle, normalizedSkills);
            const commitRes = await (0, ai_usage_1.commitAiRequest)(firestoreDb, {
                uid: userId,
                requestId,
                feature: "career_readiness",
                signature: cacheSignature,
                responsePayload: fallbackData,
                seq: reservationSeq,
            });
            if (!commitRes.committed) {
                console.warn(`[getCareerReadinessGuidance] Commit failed for fallback on ${requestId} (${commitRes.reason}).`);
                if (commitRes.reason === "reservation_expired") {
                    throw new https_1.HttpsError("deadline-exceeded", "Career readiness generation took longer than the allotted reservation lease. Please try again.");
                }
                if (commitRes.reason === "lock_superseded") {
                    throw new https_1.HttpsError("unavailable", "Career readiness lock was superseded by a newer request. Please retry.");
                }
                throw new https_1.HttpsError("failed-precondition", `Failed to commit career readiness fallback: ${commitRes.reason || "unknown"}`);
            }
            isCommitted = true;
            return fallbackData;
        }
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
        let parsedData;
        try {
            parsedData = JSON.parse(cleanJson);
        }
        catch (e) {
            console.error("[getCareerReadinessGuidance] JSON parse error. Raw text:", responseText, "Error:", e);
            throw new https_1.HttpsError("internal", "AI generated a malformed response format. Please try again.");
        }
        const commitRes = await (0, ai_usage_1.commitAiRequest)(firestoreDb, {
            uid: userId,
            requestId,
            feature: "career_readiness",
            signature: cacheSignature,
            responsePayload: parsedData,
            seq: reservationSeq,
        });
        if (!commitRes.committed) {
            console.warn(`[getCareerReadinessGuidance] Commit failed for ${requestId} (${commitRes.reason}). Discarding generated result.`);
            if (commitRes.reason === "reservation_expired") {
                throw new https_1.HttpsError("deadline-exceeded", "Career readiness generation took longer than the allotted reservation lease. Please try again.");
            }
            if (commitRes.reason === "lock_superseded") {
                throw new https_1.HttpsError("unavailable", "Career readiness lock was superseded by a newer request. Please retry.");
            }
            throw new https_1.HttpsError("failed-precondition", `Failed to commit career readiness reservation: ${commitRes.reason || "unknown"}`);
        }
        isCommitted = true;
        return parsedData;
    }
    catch (error) {
        if (isReserved && !isCommitted) {
            await safeRefund((error === null || error === void 0 ? void 0 : error.message) || "unhandled_generation_error");
        }
        if (error instanceof https_1.HttpsError) {
            throw error;
        }
        console.error("[getCareerReadinessGuidance] Error:", error);
        throw new https_1.HttpsError("internal", "An error occurred while generating guidance.");
    }
}
exports.getCareerReadinessGuidance = (0, https_1.onCall)({ secrets: ["GEMINI_API_KEY"], region: "us-central1" }, async (request) => {
    return handleGetCareerReadinessGuidance(request, db, fetch);
});
/**
 * onCandidateCreated (us-central1)
 * Triggers when a new candidate profile is created in Firestore.
 * Note: The 7-day free trial is discontinued. All candidates receive unlimited free job applications.
 */
exports.onCandidateCreated = (0, firestore_1.onDocumentCreated)({ document: "candidates/{candidateId}", region: "us-central1" }, async (event) => {
    const candidateId = event.params.candidateId;
    if (!candidateId)
        return;
    console.log(`[onCandidateCreated] Candidate profile initialized: ${candidateId}`);
});
/**
 * startCandidateFreeTrial (us-central1)
 * Legacy callable endpoint for trial initialization.
 * The 7-day free trial has been discontinued across the TalentBay ecosystem.
 */
exports.startCandidateFreeTrial = (0, https_1.onCall)({ region: "us-central1" }, async (request) => {
    if (!request.auth || !request.auth.uid) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in.");
    }
    return {
        success: false,
        message: "The 7-day free trial has been discontinued. All candidates receive unlimited free job applications.",
    };
});
/**
 * Authoritatively collects valid applications for a company across its jobs.
 * - Resolves valid company jobs via jobs.where("companyId", "==", cleanCompanyId).
 * - Inspects directly tagged applications where companyId == cleanCompanyId.
 * - Inspects legacy applications querying by jobId for each valid company job.
 * - Deduplicates application IDs using a Set.
 * - Strictly excludes applications where status is 'withdrawn' or 'invited'.
 * - Excludes orphan applications where jobId does not belong to this company.
 */
async function executeAuthoritativeRecount(firestoreDb, companyId) {
    const cleanCompanyId = companyId.trim();
    // 1. Query all jobs belonging to this company
    const jobsQuery = await firestoreDb
        .collection("jobs")
        .where("companyId", "==", cleanCompanyId)
        .get();
    const validJobIds = new Set();
    jobsQuery.forEach((jDoc) => validJobIds.add(jDoc.id));
    const validAppIds = new Set();
    const legacyAppsToBackfill = [];
    // 2. Query job_applications directly tagged with companyId
    const taggedAppsQuery = await firestoreDb
        .collection("job_applications")
        .where("companyId", "==", cleanCompanyId)
        .get();
    taggedAppsQuery.forEach((doc) => {
        const data = doc.data() || {};
        const status = (data.applicationStatus || data.status || "applied").toLowerCase();
        const jobId = data.jobId;
        // Exclude withdrawn and unaccepted invited
        if (status === "withdrawn" || status === "invited") {
            return;
        }
        // Exclude orphan applications or applications referencing a job not belonging to this company
        if (!jobId || !validJobIds.has(jobId)) {
            return;
        }
        validAppIds.add(doc.id);
    });
    // 3. Query applications for each job to capture legacy applications without companyId
    for (const jobId of validJobIds) {
        const jobAppsQuery = await firestoreDb
            .collection("job_applications")
            .where("jobId", "==", jobId)
            .get();
        jobAppsQuery.forEach((doc) => {
            const data = doc.data() || {};
            const status = (data.applicationStatus || data.status || "applied").toLowerCase();
            // Exclude withdrawn and invited
            if (status === "withdrawn" || status === "invited") {
                return;
            }
            if (!data.companyId) {
                legacyAppsToBackfill.push(doc.ref);
            }
            validAppIds.add(doc.id);
        });
    }
    return {
        count: validAppIds.size,
        validAppIds,
        legacyAppsToBackfill,
    };
}
/**
 * Authoritatively calculates total valid applicants for a company and updates companies/{companyId}.stats.totalApplicants.
 * Implements the Per-Company Sequence Engine:
 * Step A - Acquire sequence ticket (stats.recountSeq atomically incremented).
 * Step B - Authoritative recount (excluding withdrawn/invited/orphans, deduplicating via Set, queueing legacy backfill).
 * Step C - Guarded commit transaction with self-healing re-recount strategy.
 * Canonical field: writes exclusively to stats.totalApplicants. NEVER writes top-level totalApplicants.
 */
async function recountCompanyApplicants(firestoreDb, companyId) {
    if (!companyId || typeof companyId !== "string" || !companyId.trim())
        return 0;
    const cleanCompanyId = companyId.trim();
    const companyRef = firestoreDb.collection("companies").doc(cleanCompanyId);
    // Step A: Acquire sequence ticket
    const ticketSeq = await firestoreDb.runTransaction(async (transaction) => {
        const compDoc = await transaction.get(companyRef);
        if (!compDoc.exists) {
            return null;
        }
        const compData = compDoc.data() || {};
        const currentStats = compData.stats || {};
        const currentRecountSeq = typeof currentStats.recountSeq === "number" ? currentStats.recountSeq : 0;
        const nextSeq = currentRecountSeq + 1;
        transaction.set(companyRef, {
            stats: Object.assign(Object.assign({}, currentStats), { recountSeq: nextSeq }),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
        return nextSeq;
    });
    if (ticketSeq === null) {
        console.warn(`[recountCompanyApplicants] Company ${cleanCompanyId} not found.`);
        return 0;
    }
    // Step B: Authoritative recount
    let recountResult = await executeAuthoritativeRecount(firestoreDb, cleanCompanyId);
    let currentCalculatedCount = recountResult.count;
    let currentTicket = ticketSeq;
    // Backfill missing companyId on legacy application documents
    if (recountResult.legacyAppsToBackfill.length > 0) {
        const batch = firestoreDb.batch();
        for (const ref of recountResult.legacyAppsToBackfill) {
            batch.set(ref, { companyId: cleanCompanyId }, { merge: true });
        }
        await batch.commit().catch((err) => console.warn(`[recountCompanyApplicants] Non-fatal legacy backfill error:`, err));
    }
    // Step C: Guarded commit with self-healing re-recount strategy
    let finalCommittedCount = currentCalculatedCount;
    for (let attempt = 0; attempt < 3; attempt++) {
        const commitResult = await firestoreDb.runTransaction(async (transaction) => {
            const compDoc = await transaction.get(companyRef);
            if (!compDoc.exists) {
                return { status: "not_found" };
            }
            const compData = compDoc.data() || {};
            const stats = compData.stats || {};
            const recountSeq = typeof stats.recountSeq === "number" ? stats.recountSeq : 0;
            const committedSeq = typeof stats.committedSeq === "number" ? stats.committedSeq : 0;
            // Case 1: Sequence matches our ticket perfectly -> commit
            if (recountSeq === currentTicket) {
                transaction.set(companyRef, {
                    stats: Object.assign(Object.assign({}, stats), { totalApplicants: currentCalculatedCount, committedSeq: currentTicket, lastRecountAt: admin.firestore.FieldValue.serverTimestamp() }),
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                }, { merge: true });
                return { status: "committed", count: currentCalculatedCount };
            }
            // Case 2: A newer sequence has already committed -> stale worker drops write
            if (committedSeq >= currentTicket) {
                console.log(`[recountCompanyApplicants] Stale worker dropped for company ${cleanCompanyId}. Target ticket ${currentTicket} <= committedSeq ${committedSeq}`);
                return {
                    status: "stale_dropped",
                    count: typeof stats.totalApplicants === "number" ? stats.totalApplicants : currentCalculatedCount,
                };
            }
            // Case 3: Newer sequence exists (recountSeq > currentTicket) but hasn't committed yet (committedSeq < recountSeq)
            // Worker is superseded by a pending event -> trigger self-healing re-recount
            return { status: "needs_re_recount", latestSeq: recountSeq };
        });
        if (commitResult.status === "committed" || commitResult.status === "stale_dropped") {
            finalCommittedCount = commitResult.count;
            break;
        }
        else if (commitResult.status === "not_found") {
            return 0;
        }
        else if (commitResult.status === "needs_re_recount") {
            // Re-run recount queries outside transaction to capture the newest state
            currentTicket = commitResult.latestSeq;
            recountResult = await executeAuthoritativeRecount(firestoreDb, cleanCompanyId);
            currentCalculatedCount = recountResult.count;
            // Loop to try committing for currentTicket
        }
    }
    console.log(`[recountCompanyApplicants] Company ${cleanCompanyId} applicant count resolved to: ${finalCommittedCount}`);
    return finalCommittedCount;
}
/**
 * onJobApplicationWritten (us-central1)
 * Automatically and reliably maintains `stats.totalApplicants` on companies/{companyId}
 * whenever an application is submitted, updated (e.g. status change or withdrawal), or deleted.
 * Resolves authoritative company through jobs/{jobId}.companyId.
 * Recounts both old and new companies when jobId or companyId changes.
 */
exports.onJobApplicationWritten = (0, firestore_1.onDocumentWritten)({ document: "job_applications/{applicationId}", region: "us-central1" }, async (event) => {
    var _a, _b, _c, _d, _e, _f, _g, _h, _j, _k, _l, _m, _o;
    const beforeData = (_b = (_a = event.data) === null || _a === void 0 ? void 0 : _a.before) === null || _b === void 0 ? void 0 : _b.data();
    const afterData = (_d = (_c = event.data) === null || _c === void 0 ? void 0 : _c.after) === null || _d === void 0 ? void 0 : _d.data();
    const appDoc = (_e = event.data) === null || _e === void 0 ? void 0 : _e.after;
    const companiesToRecount = new Set();
    const beforeCompanyId = (_f = beforeData === null || beforeData === void 0 ? void 0 : beforeData.companyId) === null || _f === void 0 ? void 0 : _f.trim();
    const afterCompanyId = (_g = afterData === null || afterData === void 0 ? void 0 : afterData.companyId) === null || _g === void 0 ? void 0 : _g.trim();
    const beforeJobId = (_h = beforeData === null || beforeData === void 0 ? void 0 : beforeData.jobId) === null || _h === void 0 ? void 0 : _h.trim();
    const afterJobId = (_j = afterData === null || afterData === void 0 ? void 0 : afterData.jobId) === null || _j === void 0 ? void 0 : _j.trim();
    if (beforeCompanyId) {
        companiesToRecount.add(beforeCompanyId);
    }
    if (afterCompanyId) {
        companiesToRecount.add(afterCompanyId);
    }
    // Resolve authoritative companyId from jobs collection for afterJobId
    if (afterJobId) {
        const jobDoc = await db.collection("jobs").doc(afterJobId).get();
        if (jobDoc.exists) {
            const authCompanyId = (_l = (_k = jobDoc.data()) === null || _k === void 0 ? void 0 : _k.companyId) === null || _l === void 0 ? void 0 : _l.trim();
            if (authCompanyId) {
                companiesToRecount.add(authCompanyId);
                // Backfill companyId on application doc if missing or mismatched
                if ((appDoc === null || appDoc === void 0 ? void 0 : appDoc.exists) && afterCompanyId !== authCompanyId) {
                    await appDoc.ref.set({ companyId: authCompanyId }, { merge: true }).catch((err) => {
                        console.warn(`[onJobApplicationWritten] Backfill companyId error:`, err);
                    });
                }
            }
        }
    }
    // If beforeJobId was different, also resolve authoritative company for old job
    if (beforeJobId && beforeJobId !== afterJobId) {
        const oldJobDoc = await db.collection("jobs").doc(beforeJobId).get();
        if (oldJobDoc.exists) {
            const oldAuthCompanyId = (_o = (_m = oldJobDoc.data()) === null || _m === void 0 ? void 0 : _m.companyId) === null || _o === void 0 ? void 0 : _o.trim();
            if (oldAuthCompanyId) {
                companiesToRecount.add(oldAuthCompanyId);
            }
        }
    }
    if (companiesToRecount.size === 0) {
        console.warn(`[onJobApplicationWritten] No company resolved for app ${event.params.applicationId}`);
        return;
    }
    for (const cId of companiesToRecount) {
        await recountCompanyApplicants(db, cId);
    }
});
/**
 * onJobWritten (us-central1)
 * Automatically monitors jobs/{jobId} for:
 * - Job creation (recounts new company).
 * - Job deletion (recounts old company).
 * - Job company reassignment (updates application companyIds and recounts both old and new companies).
 * Ignores normal edits where companyId is unchanged.
 */
exports.onJobWritten = (0, firestore_1.onDocumentWritten)({ document: "jobs/{jobId}", region: "us-central1" }, async (event) => {
    var _a, _b, _c, _d, _e, _f;
    const beforeData = (_b = (_a = event.data) === null || _a === void 0 ? void 0 : _a.before) === null || _b === void 0 ? void 0 : _b.data();
    const afterData = (_d = (_c = event.data) === null || _c === void 0 ? void 0 : _c.after) === null || _d === void 0 ? void 0 : _d.data();
    const jobId = event.params.jobId;
    const oldCompanyId = ((_e = beforeData === null || beforeData === void 0 ? void 0 : beforeData.companyId) === null || _e === void 0 ? void 0 : _e.trim()) || "";
    const newCompanyId = ((_f = afterData === null || afterData === void 0 ? void 0 : afterData.companyId) === null || _f === void 0 ? void 0 : _f.trim()) || "";
    // 1. Normal edits where companyId is unchanged -> do nothing
    if (oldCompanyId === newCompanyId) {
        return;
    }
    // 2. Job Reassignment: moved from oldCompanyId to newCompanyId
    if (oldCompanyId && newCompanyId && oldCompanyId !== newCompanyId) {
        console.log(`[onJobWritten] Job ${jobId} reassigned from ${oldCompanyId} to ${newCompanyId}`);
        // Find applications belonging to that job and update denormalized companyId to newCompanyId
        const appsSnap = await db.collection("job_applications").where("jobId", "==", jobId).get();
        if (!appsSnap.empty) {
            const batch = db.batch();
            appsSnap.forEach((doc) => {
                batch.set(doc.ref, { companyId: newCompanyId }, { merge: true });
            });
            await batch.commit().catch((err) => {
                console.warn(`[onJobWritten] Non-fatal batch update error on reassignment for job ${jobId}:`, err);
            });
        }
        // Recount both old and new companies
        await recountCompanyApplicants(db, oldCompanyId);
        await recountCompanyApplicants(db, newCompanyId);
        return;
    }
    // 3. Job Creation: was created with newCompanyId
    if (!oldCompanyId && newCompanyId) {
        console.log(`[onJobWritten] Job ${jobId} created for company ${newCompanyId}`);
        await recountCompanyApplicants(db, newCompanyId);
        return;
    }
    // 4. Job Deletion: was deleted from oldCompanyId
    if (oldCompanyId && !newCompanyId) {
        console.log(`[onJobWritten] Job ${jobId} deleted from company ${oldCompanyId}`);
        await recountCompanyApplicants(db, oldCompanyId);
        return;
    }
});
__exportStar(require("./ai_assistant"), exports);
__exportStar(require("./ai_cv"), exports);
__exportStar(require("./apple_iap"), exports);
__exportStar(require("./job_applications"), exports);
__exportStar(require("./mentorship"), exports);
__exportStar(require("./candidateAiAssistant"), exports);
//# sourceMappingURL=index.js.map