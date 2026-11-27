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
exports.handleGenerateAssessmentQuestions = handleGenerateAssessmentQuestions;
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
const ai_usage_1 = require("./ai_usage");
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
        const prompt = `Generate a job description for the role of "${role.trim()}".
Key skills involved: ${skills.map(s => s.trim()).join(', ')}.

Please provide the output in the following JSON format ONLY, without any markdown formatting block:
{
  "description": "A compelling 3-4 sentence job description.",
  "responsibilities": ["Responsibility 1", "Responsibility 2", "Responsibility 3", "Responsibility 4", "Responsibility 5", "Responsibility 6"],
  "requirements": ["Requirement 1", "Requirement 2", "Requirement 3", "Requirement 4", "Requirement 5", "Requirement 6"]
}
Make the tone professional and exciting.`;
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
        // 4. API Key Verification
        const apiKey = (process.env.GEMINI_API_KEY || "").trim();
        if (!apiKey) {
            throw new https_1.HttpsError("failed-precondition", "AI service is currently misconfigured.");
        }
        // 5. Centrally Managed Active Models
        const candidateModels = getCandidateModels(process.env.GEMINI_MODEL);
        const prompt = `Generate ${questionCount} multiple-choice questions for a "${skill.trim()}" assessment.
Difficulty level: ${validatedDifficulty}.

Rules:
1. Provide realistic practical questions relevant to real-world software engineering scenarios.
2. Provide exactly 4 distinct options per question.
3. Indicate the zero-based index of the correct answer (0, 1, 2, or 3).
4. Provide a concise explanation (1-2 sentences) of why the correct answer is right.
5. Return ONLY a JSON object matching this schema:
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
        let sanitizedQuestions = [];
        let lastErrorText = "";
        let hasExplicitDailyQuotaExhaustion = false;
        let hasServiceUnavailable = false;
        const startTime = Date.now();
        const MAX_TOTAL_BUDGET_MS = 55000;
        const PER_REQUEST_TIMEOUT_MS = 20000;
        const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
        // 6. Resilient Model Cascade with Budget Control and Transient Retries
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
                                    sanitizedQuestions = rawQuestions
                                        .map((q, idx) => {
                                        if (!q || typeof q.question !== "string" || !Array.isArray(q.options) || q.options.length < 2) {
                                            return null;
                                        }
                                        const sanitizedOptions = q.options.map((opt) => String(opt || "").trim()).filter(Boolean);
                                        if (sanitizedOptions.length < 2)
                                            return null;
                                        let correctIdx = typeof q.correctAnswerIndex === "number" ? Math.floor(q.correctAnswerIndex) : 0;
                                        if (correctIdx < 0 || correctIdx >= sanitizedOptions.length) {
                                            correctIdx = 0;
                                        }
                                        return {
                                            id: `q_${Date.now()}_${idx + 1}`,
                                            question: q.question.trim(),
                                            options: sanitizedOptions,
                                            correctAnswerIndex: correctIdx,
                                            explanation: typeof q.explanation === "string" ? q.explanation.trim() : "",
                                            skill: skill.trim(),
                                            difficulty: validatedDifficulty,
                                        };
                                    })
                                        .filter(Boolean);
                                    if (sanitizedQuestions.length >= Math.min(questionCount, 5)) {
                                        console.log(`[generateAssessmentQuestions] Successfully generated ${sanitizedQuestions.length} questions using model: ${modelName}`);
                                        break modelLoop;
                                    }
                                    else {
                                        console.warn(`[generateAssessmentQuestions] Model ${modelName} returned ${sanitizedQuestions.length} valid sanitized questions.`);
                                        lastErrorText = `HTTP 200 returned ${sanitizedQuestions.length} valid questions matching schema`;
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
                    const isTransientError = errClassification.isTransientError || (response.ok && sanitizedQuestions.length === 0);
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
exports.getRelatedSkills = (0, https_1.onCall)({ secrets: ["GEMINI_API_KEY"], region: "us-central1" }, async (request) => {
    var _a, _b, _c, _d, _e;
    // 1. Authentication Check
    if (!request.auth) {
        throw new https_1.HttpsError("unauthenticated", "The function must be called while authenticated.");
    }
    const userId = request.auth.uid;
    try {
        // 2. Authorization Check (Candidate verification)
        const candidateDoc = await db.collection("candidates").doc(userId).get();
        if (!candidateDoc.exists) {
            throw new https_1.HttpsError("permission-denied", "Candidate profile not found or unauthorized.");
        }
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
        // 5. Centrally Managed Active Models (Verified against Google API)
        const candidateModels = getCandidateModels(process.env.GEMINI_MODEL);
        const prompt = `Given the following list of technical skills: ${cleanedSkills.join(", ")}.
Suggest 5 related technical skills that this candidate would benefit from learning or might already know.

The output must be a valid JSON array of strings.
Example: ["Skill A", "Skill B", "Skill C"]
Do not include any markdown formatting.`;
        // 6. Invoke Gemini REST API with fallback
        let responseText = "";
        for (const modelName of candidateModels) {
            try {
                const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${modelName}:generateContent?key=${apiKey}`, {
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
        if (!responseText) {
            return { relatedSkills: [] };
        }
        if (!responseText || typeof responseText !== "string") {
            return { relatedSkills: [] };
        }
        // 7. Parse and Filter Response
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
        const lowerExisting = new Set(cleanedSkills.map((s) => s.toLowerCase()));
        const relatedSkills = parsedSkills
            .map((s) => String(s).trim())
            .filter((s) => s.length > 0 && !lowerExisting.has(s.toLowerCase()))
            .slice(0, 5);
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
});
exports.deleteUserAccount = (0, https_1.onCall)({ region: "us-central1" }, async (request) => {
    var _a, _b;
    // 1. Strict Authentication Check
    if (!request.auth || !request.auth.uid) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in to delete your account.");
    }
    const userId = request.auth.uid;
    console.log(`[deleteUserAccount] Initiating permanent deletion for UID: ${userId}`);
    try {
        // 2. Fetch recruiter profile to inspect company and personal assets
        const recruiterRef = db.collection("recruiters").doc(userId);
        const recruiterDoc = await recruiterRef.get();
        const recruiterData = recruiterDoc.exists ? recruiterDoc.data() : null;
        const companyId = recruiterData === null || recruiterData === void 0 ? void 0 : recruiterData.companyId;
        const recruiterPhotoUrl = recruiterData === null || recruiterData === void 0 ? void 0 : recruiterData.photoUrl;
        // 3. Handle Company Data with ownership safety
        if (companyId) {
            const companyRef = db.collection("companies").doc(companyId);
            const companyDoc = await companyRef.get();
            if (companyDoc.exists) {
                const companyData = companyDoc.data();
                const createdBy = (_a = companyData === null || companyData === void 0 ? void 0 : companyData.meta) === null || _a === void 0 ? void 0 : _a.createdBy;
                // Check if other active recruiters belong to this company
                const otherRecruiters = await db
                    .collection("recruiters")
                    .where("companyId", "==", companyId)
                    .get();
                const hasOtherRecruiters = otherRecruiters.docs.some((doc) => doc.id !== userId);
                if (!hasOtherRecruiters && (createdBy === userId || !createdBy)) {
                    // Delete company logo from Storage if hosted in bucket
                    const logoUrl = ((_b = companyData === null || companyData === void 0 ? void 0 : companyData.profile) === null || _b === void 0 ? void 0 : _b.logoUrl) || (companyData === null || companyData === void 0 ? void 0 : companyData.logoUrl);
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
        const userDocRef = db.collection("users").doc(userId);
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
exports.createRazorpayOrder = (0, https_1.onCall)({ region: "us-central1" }, async (request) => {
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
        throw new https_1.HttpsError("failed-precondition", "The 7-day free trial has been discontinued. All candidates receive 10 free job applications per week.");
    }
    // 3. Razorpay Secrets Validation
    const keyId = process.env.RAZORPAY_KEY_ID || "rzp_live_TdPCKnpedQNEW6";
    const keySecret = process.env.RAZORPAY_KEY_SECRET;
    if (!keySecret) {
        console.error("[createRazorpayOrder] RAZORPAY_KEY_SECRET is not configured.");
        throw new https_1.HttpsError("failed-precondition", "RAZORPAY_KEY_SECRET is not configured.");
    }
    // 4. Create Order via Razorpay REST API
    try {
        const authHeader = "Basic " + Buffer.from(`${keyId}:${keySecret}`).toString("base64");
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
    var _a, _b, _c, _d;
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
    const planId = data === null || data === void 0 ? void 0 : data.planId;
    if (!planId) {
        throw new https_1.HttpsError("invalid-argument", "Plan ID is required.");
    }
    const plan = SUBSCRIPTION_PLANS.find((p) => p.id === planId);
    if (!plan) {
        throw new https_1.HttpsError("not-found", `Invalid subscription plan: ${planId}`);
    }
    // 2. Razorpay Secrets Validation
    const keyId = process.env.RAZORPAY_KEY_ID || "rzp_live_TdPCKnpedQNEW6";
    const keySecret = process.env.RAZORPAY_KEY_SECRET;
    if (!keySecret) {
        console.error("[verifyRazorpayPayment] RAZORPAY_KEY_SECRET is not configured.");
        throw new https_1.HttpsError("failed-precondition", "RAZORPAY_KEY_SECRET is not configured.");
    }
    // 3. Signature Verification (HMAC-SHA256) if signature & orderId provided
    if (data.signature && data.orderId) {
        const generatedSignature = crypto
            .createHmac("sha256", keySecret)
            .update(`${data.orderId}|${paymentId}`)
            .digest("hex");
        if (generatedSignature !== data.signature) {
            console.error("[verifyRazorpayPayment] Signature mismatch:", {
                received: data.signature,
                generated: generatedSignature,
            });
            throw new https_1.HttpsError("invalid-argument", "Payment signature verification failed.");
        }
        console.log(`[verifyRazorpayPayment] Signature verified successfully for payment ${paymentId}`);
    }
    // 4. Fetch and Verify Payment Details from Razorpay API
    const authHeader = "Basic " + Buffer.from(`${keyId}:${keySecret}`).toString("base64");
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
    // 5. Verify Amount, Currency, and Status
    if (rzpPayment.currency !== "INR") {
        throw new https_1.HttpsError("invalid-argument", `Invalid payment currency: ${rzpPayment.currency}`);
    }
    if (Number(rzpPayment.amount) !== plan.amountPaise) {
        throw new https_1.HttpsError("invalid-argument", `Payment amount mismatch. Expected: ₹${plan.price} (${plan.amountPaise} paise), Found: ${rzpPayment.amount} paise.`);
    }
    // Handle payment status: if authorized, capture it server-side if needed; if captured, good.
    if (rzpPayment.status === "authorized") {
        try {
            const captureRes = await fetch(`https://api.razorpay.com/v1/payments/${paymentId}/capture`, {
                method: "POST",
                headers: {
                    "Content-Type": "application/json",
                    Authorization: authHeader,
                },
                body: JSON.stringify({
                    amount: plan.amountPaise,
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
    // 6. Check user type (Candidate vs Recruiter)
    const userDoc = await db.collection("users").doc(uid).get();
    const userRole = (_b = userDoc.data()) === null || _b === void 0 ? void 0 : _b.role;
    const candidateDoc = await db.collection("candidates").doc(uid).get();
    const isCandidate = userRole === "candidate" || candidateDoc.exists;
    // 7. Calculate Expiry Date & Perform Admin SDK Writes
    const now = new Date();
    const expiryDate = new Date(now.getTime() + plan.durationDays * 24 * 60 * 60 * 1000);
    const expiryTimestamp = admin.firestore.Timestamp.fromDate(expiryDate);
    const serverTime = admin.firestore.FieldValue.serverTimestamp();
    const batch = db.batch();
    if (isCandidate) {
        // 7a. Idempotency Check on /candidates/{uid}/payments/{paymentId}
        const paymentDocRef = db
            .collection("candidates")
            .doc(uid)
            .collection("payments")
            .doc(paymentId);
        const existingPayment = await paymentDocRef.get();
        if (existingPayment.exists && ((_c = existingPayment.data()) === null || _c === void 0 ? void 0 : _c.status) === "success") {
            console.log(`[verifyRazorpayPayment] Payment ${paymentId} already processed idempotently for candidate.`);
            return {
                success: true,
                verified: true,
                alreadyProcessed: true,
                message: "Payment has already been verified and activated.",
            };
        }
        // Write payment receipt under candidates
        batch.set(paymentDocRef, {
            paymentId: paymentId,
            orderId: data.orderId || rzpPayment.order_id || null,
            signature: data.signature || null,
            planId: plan.id,
            planName: plan.name,
            amount: plan.price,
            amountPaise: plan.amountPaise,
            currency: "INR",
            durationDays: plan.durationDays,
            status: "success",
            method: rzpPayment.method || "razorpay",
            email: rzpPayment.email || null,
            contact: rzpPayment.contact || null,
            createdAt: serverTime,
            verifiedAt: serverTime,
            expiryDate: expiryTimestamp,
        }, { merge: true });
        // Update canonical candidate profile in /candidates/{uid}
        const candidateRef = db.collection("candidates").doc(uid);
        const candidateUpdate = {
            isPremium: true,
            subscriptionStatus: "active",
            subscriptionExpiryDate: expiryDate.toISOString(),
            subscriptionPlanId: plan.id,
            razorpaySubscriptionId: paymentId,
            razorpayPaymentId: paymentId,
            razorpayOrderId: data.orderId || rzpPayment.order_id || null,
            lastUpdated: now.toISOString(),
        };
        if (plan.id === "7_days_trial") {
            candidateUpdate.hasUsedTrial = true;
        }
        batch.set(candidateRef, candidateUpdate, { merge: true });
        // Update /users/{uid}
        const userRef = db.collection("users").doc(uid);
        batch.set(userRef, {
            isPremium: true,
            subscriptionPlanId: plan.id,
            subscriptionExpiry: expiryTimestamp,
            updatedAt: serverTime,
        }, { merge: true });
        await batch.commit();
        console.log(`[verifyRazorpayPayment] Successfully activated candidate subscription for user ${uid}, plan ${plan.id}, expiry ${expiryDate.toISOString()}`);
    }
    else {
        // Recruiter workflow
        const paymentDocRef = db
            .collection("recruiters")
            .doc(uid)
            .collection("payments")
            .doc(paymentId);
        const existingPayment = await paymentDocRef.get();
        if (existingPayment.exists && ((_d = existingPayment.data()) === null || _d === void 0 ? void 0 : _d.status) === "success") {
            console.log(`[verifyRazorpayPayment] Payment ${paymentId} already processed idempotently for recruiter.`);
            return {
                success: true,
                verified: true,
                alreadyProcessed: true,
                message: "Payment has already been verified and activated.",
            };
        }
        batch.set(paymentDocRef, {
            paymentId: paymentId,
            orderId: data.orderId || rzpPayment.order_id || null,
            signature: data.signature || null,
            planId: plan.id,
            planName: plan.name,
            amount: plan.price,
            amountPaise: plan.amountPaise,
            currency: "INR",
            durationDays: plan.durationDays,
            status: "success",
            method: rzpPayment.method || "razorpay",
            email: rzpPayment.email || null,
            contact: rzpPayment.contact || null,
            createdAt: serverTime,
            verifiedAt: serverTime,
            expiryDate: expiryTimestamp,
        }, { merge: true });
        const recruiterRef = db.collection("recruiters").doc(uid);
        batch.set(recruiterRef, {
            isSubscribed: true,
            subscriptionPlanId: plan.id,
            subscriptionTier: plan.id,
            subscriptionExpiry: expiryTimestamp,
            subscriptionStartDate: serverTime,
            subscriptionDate: serverTime,
            isSubscriptionCancelled: false,
            razorpaySubscriptionId: paymentId,
            paymentId: paymentId,
            razorpayPaymentId: paymentId,
            razorpayOrderId: data.orderId || rzpPayment.order_id || null,
            paymentRef: paymentId,
            subscriptionAmount: plan.price,
            subscriptionAmountPaise: plan.amountPaise,
            updatedAt: serverTime,
            lastPayment: {
                paymentId: paymentId,
                orderId: data.orderId || rzpPayment.order_id || null,
                planId: plan.id,
                planName: plan.name,
                amount: plan.price,
                amountPaise: plan.amountPaise,
                currency: "INR",
                durationDays: plan.durationDays,
                status: "success",
                verifiedAt: serverTime,
                expiryDate: expiryTimestamp,
            },
        }, { merge: true });
        const userRef = db.collection("users").doc(uid);
        batch.set(userRef, {
            isSubscribed: true,
            subscriptionPlanId: plan.id,
            subscriptionExpiry: expiryTimestamp,
            updatedAt: serverTime,
        }, { merge: true });
        await batch.commit();
        console.log(`[verifyRazorpayPayment] Successfully activated recruiter subscription for user ${uid}, plan ${plan.id}, expiry ${expiryDate.toISOString()}`);
    }
    return {
        success: true,
        verified: true,
        expiryDate: expiryDate.toISOString(),
        planId: plan.id,
        paymentId: paymentId,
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
    return "Basic " + Buffer.from(`${keyId}:${keySecret}`).toString("base64");
}
function getRazorpayKeys() {
    const keyId = process.env.RAZORPAY_KEY_ID || "rzp_live_TdPCKnpedQNEW6";
    const keySecret = process.env.RAZORPAY_KEY_SECRET || "";
    if (!keySecret) {
        throw new https_1.HttpsError("failed-precondition", "Payment gateway is not configured. Please try again later.");
    }
    return { keyId, keySecret };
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
    var _a, _b;
    const { uid, plan, payment, orderId, signature } = params;
    const paymentId = String(payment.id);
    const paymentDocRef = db.collection("candidates").doc(uid).collection("payments").doc(paymentId);
    const existingPayment = await paymentDocRef.get();
    if (existingPayment.exists && ((_a = existingPayment.data()) === null || _a === void 0 ? void 0 : _a.status) === "success") {
        const existingExpiry = (_b = existingPayment.data()) === null || _b === void 0 ? void 0 : _b.expiryDate;
        let expiryDate = "";
        if (existingExpiry === null || existingExpiry === void 0 ? void 0 : existingExpiry.toDate) {
            expiryDate = existingExpiry.toDate().toISOString();
        }
        return { expiryDate, alreadyProcessed: true };
    }
    const now = new Date();
    const expiryDate = new Date(now.getTime() + plan.durationDays * 24 * 60 * 60 * 1000);
    const expiryTimestamp = admin.firestore.Timestamp.fromDate(expiryDate);
    const serverTime = admin.firestore.FieldValue.serverTimestamp();
    const batch = db.batch();
    batch.set(paymentDocRef, {
        paymentId,
        orderId,
        signature: signature || null,
        planId: plan.id,
        planName: plan.name,
        amount: plan.price,
        amountPaise: plan.amountPaise,
        currency: "INR",
        durationDays: plan.durationDays,
        status: "success",
        method: payment.method || "razorpay",
        email: payment.email || null,
        contact: payment.contact || null,
        gatewayStatus: payment.status || "captured",
        createdAt: serverTime,
        verifiedAt: serverTime,
        expiryDate: expiryTimestamp,
    }, { merge: true });
    const candidateUpdate = {
        isPremium: true,
        subscriptionStatus: "active",
        subscriptionExpiryDate: expiryDate.toISOString(),
        subscriptionPlanId: plan.id,
        razorpaySubscriptionId: paymentId,
        razorpayPaymentId: paymentId,
        razorpayOrderId: orderId,
        lastUpdated: now.toISOString(),
    };
    if (plan.id === "7_days_trial") {
        candidateUpdate.hasUsedTrial = true;
    }
    batch.set(db.collection("candidates").doc(uid), candidateUpdate, { merge: true });
    batch.set(db.collection("users").doc(uid), {
        isPremium: true,
        subscriptionPlanId: plan.id,
        subscriptionExpiry: expiryTimestamp,
        updatedAt: serverTime,
    }, { merge: true });
    batch.set(db.collection("payment_transactions").doc(orderId), {
        status: "captured",
        paymentId,
        outcome: "subscribed",
        uid,
        planId: plan.id,
        updatedAt: serverTime,
        subscriptionExpiry: expiryTimestamp,
    }, { merge: true });
    await batch.commit();
    return { expiryDate: expiryDate.toISOString(), alreadyProcessed: false };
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
    var _a, _b, _c, _d, _e;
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
    const notesUid = ((_a = razorpayOrder === null || razorpayOrder === void 0 ? void 0 : razorpayOrder.notes) === null || _a === void 0 ? void 0 : _a.uid) || (tx === null || tx === void 0 ? void 0 : tx.uid);
    if (notesUid && notesUid !== params.uid) {
        throw new https_1.HttpsError("permission-denied", "This payment does not belong to your account.");
    }
    const planId = ((tx === null || tx === void 0 ? void 0 : tx.planId) || ((_b = razorpayOrder === null || razorpayOrder === void 0 ? void 0 : razorpayOrder.notes) === null || _b === void 0 ? void 0 : _b.planId) || params.clientPlanId || "").toString();
    const plan = SUBSCRIPTION_PLANS.find((item) => item.id === planId);
    if (!plan) {
        throw new https_1.HttpsError("not-found", "We could not match this payment to a subscription plan.");
    }
    if (params.signature && orderId && paymentId) {
        const { keySecret } = getRazorpayKeys();
        const generatedSignature = crypto
            .createHmac("sha256", keySecret)
            .update(`${orderId}|${paymentId}`)
            .digest("hex");
        if (generatedSignature !== params.signature) {
            throw new https_1.HttpsError("invalid-argument", "Payment signature verification failed.");
        }
    }
    let payments = [];
    if (orderId) {
        const listed = await razorpayRequest(`orders/${orderId}/payments`, "GET");
        payments = Array.isArray(listed === null || listed === void 0 ? void 0 : listed.items) ? listed.items : [];
    }
    if (paymentId && !payments.some((item) => item.id === paymentId)) {
        try {
            const single = await razorpayRequest(`payments/${paymentId}`, "GET");
            if (single)
                payments.push(single);
            if (!orderId && (single === null || single === void 0 ? void 0 : single.order_id))
                orderId = String(single.order_id);
        }
        catch (err) {
            console.warn("[settleRazorpayOrder] Could not fetch payment id:", err);
        }
    }
    const captured = payments.find((item) => item.status === "captured");
    const authorized = payments.find((item) => item.status === "authorized");
    const refunded = payments.find((item) => item.status === "refunded");
    let payment = captured || authorized || null;
    if (payment && payment.status === "authorized") {
        try {
            payment = await razorpayRequest(`payments/${payment.id}/capture`, "POST", {
                amount: plan.amountPaise,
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
            paymentId: ((_c = payments[0]) === null || _c === void 0 ? void 0 : _c.id) || null,
        });
        if (payments.length === 0 || failed) {
            return {
                success: false,
                verified: false,
                subscriptionActive: false,
                outcome: "failed",
                orderId,
                paymentId: ((_d = payments[0]) === null || _d === void 0 ? void 0 : _d.id) || null,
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
            paymentId: ((_e = payments[0]) === null || _e === void 0 ? void 0 : _e.id) || null,
            message: "Your payment is still processing. We will activate the subscription when the bank confirms it. You will not be charged twice.",
        };
    }
    if (payment.currency !== "INR" || Number(payment.amount) !== plan.amountPaise) {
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
    const snap = await db.collection("payment_transactions").where("uid", "==", uid).limit(15).get();
    let subscriptionActivated = false;
    let needsAttention = false;
    let message = "";
    for (const doc of snap.docs) {
        const status = doc.data().status;
        const outcome = doc.data().outcome;
        if (status === "captured" && outcome === "subscribed")
            continue;
        if (status === "failed" || status === "refunded")
            continue;
        try {
            const result = await settleRazorpayOrder({
                uid,
                orderId: doc.id,
                clientPlanId: doc.data().planId,
            });
            if (result.subscriptionActive === true) {
                subscriptionActivated = true;
                message = String(result.message || "");
            }
            else if (result.outcome === "refund_pending" || result.outcome === "pending") {
                needsAttention = true;
                message = String(result.message || message);
            }
        }
        catch (err) {
            console.warn(`[reconcileMyPayments] Could not settle ${doc.id}:`, err);
        }
    }
    return {
        success: true,
        subscriptionActivated,
        needsAttention,
        message,
    };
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
 * Note: The 7-day free trial is discontinued. All candidates receive 10 free job applications per week.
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
        message: "The 7-day free trial has been discontinued. All candidates receive 10 free job applications per week.",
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
__exportStar(require("./ai_cv"), exports);
__exportStar(require("./job_applications"), exports);
//# sourceMappingURL=index.js.map