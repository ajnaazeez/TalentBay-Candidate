"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.appleAppStoreWebhook = exports.verifyAppleSubscription = exports.APPLE_SUBSCRIPTION_PLANS = exports.APPLE_ROOT_CA_G3_PEM = exports.CANDIDATE_IOS_BUNDLE_ID = void 0;
exports.resolveApplePlanByProductId = resolveApplePlanByProductId;
exports.verifyAppleSignedJws = verifyAppleSignedJws;
exports.isStoreKitJws = isStoreKitJws;
exports.verifyAndExtractStoreKit2Transaction = verifyAndExtractStoreKit2Transaction;
exports.verifyAppleReceiptWithApple = verifyAppleReceiptWithApple;
exports.syncAppleSubscriptionTx = syncAppleSubscriptionTx;
exports.handleVerifyAppleSubscription = handleVerifyAppleSubscription;
exports.handleAppleServerNotification = handleAppleServerNotification;
const crypto = require("crypto");
const admin = require("firebase-admin");
const https_1 = require("firebase-functions/v2/https");
const entitlement_1 = require("./entitlement");
exports.CANDIDATE_IOS_BUNDLE_ID = "com.waqttix.talentbay.candidate";
/**
 * Official Apple Root CA - G3 certificate (serial 0x2DC5FC88D2C54B95, valid until Apr 30 2039).
 * Used to cryptographically verify StoreKit 2 JWS `x5c` chains and App Store Server Notifications v2.
 */
exports.APPLE_ROOT_CA_G3_PEM = `-----BEGIN CERTIFICATE-----
MIICQzCCAcmgAwIBAgIILcX8iNLFS5UwCgYIKoZIzj0EAwMwZzEbMBkGA1UEAwwS
QXBwbGUgUm9vdCBDQSAtIEczMSYwJAYDVQQLDB1BcHBsZSBDZXJ0aWZpY2F0aW9u
IEF1dGhvcml0eTETMBEGA1UECgwKQXBwbGUgSW5jLjELMAkGA1UEBhMCVVMwHhcN
MTQwNDMwMTgxOTA2WhcNMzkwNDMwMTgxOTA2WjBnMRswGQYDVQQDDBJBcHBsZSBS
b290IENBIC0gRzMxJjAkBgNVBAsMHUFwcGxlIENlcnRpZmljYXRpb24gQXV0aG9y
aXR5MRMwEQYDVQQKDApBcHBsZSBJbmMuMQswCQYDVQQGEwJVUzB2MBAGByqGSM49
AgEGBSuBBAAiA2IABJjpLz1AcqTtkyJygRMc3RCV8cWjTnHcFBbZDuWmBSp3ZHtf
TjjTuxxEtX/1H7YyYl3J6YRbTzBPEVoA/VhYDKX1DyxNB0cTddqXl5dvMVztK517
IDvYuVTZXpmkOlEKMaNCMEAwHQYDVR0OBBYEFLuw3qFYM4iapIqZ3r6966/ayySr
MA8GA1UdEwEB/wQFMAMBAf8wDgYDVR0PAQH/BAQDAgEGMAoGCCqGSM49BAMDA2gA
MGUCMQCD6cHEFl4aXTQY2e3v9GwOAEZLuN+yRhHFD/3meoyhpmvOwgPUnPWTxnS4
at+qIxUCMG1mihDK1A3UT82NQz60imOlM27jbdoXt2QfyFMm+YhidDkLF1vLUagM
6BgD56KyKA==
-----END CERTIFICATE-----`;
/**
 * Authoritative server-side mapping between App Store Connect product IDs and TalentBay
 * Candidate subscription plan IDs.
 */
exports.APPLE_SUBSCRIPTION_PLANS = [
    {
        appleProductId: "com.talentbay.candidate.subscription.monthly",
        planId: "1_month",
        planName: "1 Month",
        priceInr: 399,
        durationDays: 30,
    },
    {
        appleProductId: "com.talentbay.candidate.subscription.quarterly",
        planId: "3_months",
        planName: "3 Months",
        priceInr: 599,
        durationDays: 90,
    },
    {
        appleProductId: "com.talentbay.candidate.subscription.halfyearly",
        planId: "6_months",
        planName: "6 Months",
        priceInr: 999,
        durationDays: 180,
    },
];
function resolveApplePlanByProductId(productId) {
    const clean = typeof productId === "string" ? productId.trim().toLowerCase() : "";
    if (!clean) {
        throw new https_1.HttpsError("invalid-argument", "Apple productId is required.");
    }
    const matched = exports.APPLE_SUBSCRIPTION_PLANS.find((p) => p.appleProductId.toLowerCase() === clean);
    if (!matched) {
        throw new https_1.HttpsError("not-found", `Unsupported Apple subscription product ID: ${productId}`);
    }
    return matched;
}
function decodeBase64UrlJson(segment) {
    const jsonStr = Buffer.from(segment, "base64url").toString("utf8");
    return JSON.parse(jsonStr);
}
function derFromBase64Cert(b64) {
    return Buffer.from(b64.replace(/\s+/g, ""), "base64");
}
/**
 * Cryptographically verifies an Apple StoreKit 2 signed JWS (`header.payload.signature`)
 * against the Apple Root CA - G3 (or injected root cert in unit tests).
 */
function verifyAppleSignedJws(jws, options) {
    const trimmed = (jws || "").trim();
    const parts = trimmed.split(".");
    if (parts.length !== 3 || !parts[0] || !parts[1] || !parts[2]) {
        throw new https_1.HttpsError("invalid-argument", "Malformed Apple JWS token.");
    }
    const [headerB64, payloadB64, sigB64] = parts;
    let header;
    try {
        header = decodeBase64UrlJson(headerB64);
    }
    catch (_a) {
        throw new https_1.HttpsError("invalid-argument", "Invalid Apple JWS header.");
    }
    if (header.alg !== "ES256") {
        throw new https_1.HttpsError("permission-denied", `Unsupported Apple JWS signing algorithm: ${String(header.alg || "none")}`);
    }
    const x5c = header.x5c;
    if (!Array.isArray(x5c) || x5c.length < 2 || x5c.length > 5) {
        throw new https_1.HttpsError("permission-denied", "Apple JWS certificate chain (x5c) is missing or invalid.");
    }
    const rootCert = new crypto.X509Certificate((options === null || options === void 0 ? void 0 : options.trustedRootPem) || exports.APPLE_ROOT_CA_G3_PEM);
    const certs = x5c.map((entry) => {
        if (typeof entry !== "string" || !entry.trim()) {
            throw new https_1.HttpsError("permission-denied", "Invalid x5c certificate entry.");
        }
        try {
            return new crypto.X509Certificate(derFromBase64Cert(entry));
        }
        catch (_a) {
            throw new https_1.HttpsError("permission-denied", "Unparseable x5c certificate.");
        }
    });
    // 1. Validate cryptographic certificate chain structure and root pinning first
    const nowMs = ((options === null || options === void 0 ? void 0 : options.now) || new Date()).getTime();
    const rootFromMs = Date.parse(rootCert.validFrom);
    const rootToMs = Date.parse(rootCert.validTo);
    if (!Number.isFinite(rootFromMs) || !Number.isFinite(rootToMs) || nowMs < rootFromMs || nowMs > rootToMs) {
        throw new https_1.HttpsError("permission-denied", "Trusted Apple root certificate is expired or not yet valid.");
    }
    for (let i = 0; i < certs.length; i++) {
        const cert = certs[i];
        const fromMs = Date.parse(cert.validFrom);
        const toMs = Date.parse(cert.validTo);
        if (!Number.isFinite(fromMs) || !Number.isFinite(toMs) || toMs < fromMs) {
            throw new https_1.HttpsError("permission-denied", "Apple signing certificate has invalid validity dates.");
        }
        if (i < certs.length - 1) {
            const issuer = certs[i + 1];
            if (!cert.checkIssued(issuer) || !cert.verify(issuer.publicKey)) {
                throw new https_1.HttpsError("permission-denied", "Apple JWS certificate chain validation failed.");
            }
        }
    }
    const topCert = certs[certs.length - 1];
    const isPinnedRoot = topCert.fingerprint256 === rootCert.fingerprint256;
    const isIssuedByRoot = topCert.checkIssued(rootCert) && topCert.verify(rootCert.publicKey);
    if (!isPinnedRoot && !isIssuedByRoot) {
        throw new https_1.HttpsError("permission-denied", "Apple JWS certificate chain is not anchored to Apple Root CA - G3.");
    }
    // 2. Cryptographically verify JWS ES256 signature against leaf public key before reading payload dates
    const signingInput = Buffer.from(`${headerB64}.${payloadB64}`, "utf8");
    const signatureBuf = Buffer.from(sigB64, "base64url");
    const leafPublicKey = certs[0].publicKey;
    const sigValid = crypto.verify("sha256", signingInput, { key: leafPublicKey, dsaEncoding: "ieee-p1363" }, signatureBuf);
    if (!sigValid) {
        throw new https_1.HttpsError("permission-denied", "Apple JWS cryptographic signature check failed.");
    }
    let payload;
    try {
        payload = decodeBase64UrlJson(payloadB64);
    }
    catch (_b) {
        throw new https_1.HttpsError("invalid-argument", "Invalid Apple JWS payload.");
    }
    // 3. Validate certificate validity window against signing time (for historical Restore Purchases) or now
    const payloadRecord = (payload && typeof payload === "object"
        ? payload
        : {});
    let certCheckMs = nowMs;
    if (options === null || options === void 0 ? void 0 : options.allowHistoricalSigningTime) {
        const rawSignedMs = Number(payloadRecord.signedDate || payloadRecord.purchaseDate || 0);
        if (Number.isFinite(rawSignedMs) && rawSignedMs > 0) {
            if (rawSignedMs > nowMs + 5 * 60 * 1000) {
                throw new https_1.HttpsError("permission-denied", "Apple JWS signing timestamp is in the future.");
            }
            certCheckMs = rawSignedMs;
        }
    }
    for (const cert of certs) {
        const fromMs = Date.parse(cert.validFrom);
        const toMs = Date.parse(cert.validTo);
        if (certCheckMs < fromMs || certCheckMs > toMs) {
            throw new https_1.HttpsError("permission-denied", "Apple signing certificate is expired or not yet valid.");
        }
    }
    return payload;
}
function isStoreKitJws(token) {
    const parts = (token || "").trim().split(".");
    return parts.length === 3 && parts.every((p) => p.length > 0);
}
/**
 * Parses and validates a StoreKit 2 JWS transaction payload into a normalized VerifiedAppleTransaction.
 */
function verifyAndExtractStoreKit2Transaction(params) {
    var _a;
    const expectedBundle = (params.expectedBundleId || exports.CANDIDATE_IOS_BUNDLE_ID).trim();
    const payload = verifyAppleSignedJws(params.signedTransactionJws, {
        trustedRootPem: params.trustedRootPem,
        now: params.now,
        allowHistoricalSigningTime: (_a = params.allowHistoricalSigningTime) !== null && _a !== void 0 ? _a : true,
    });
    const bundleId = String(payload.bundleId || "").trim();
    if (!bundleId || bundleId !== expectedBundle) {
        throw new https_1.HttpsError("permission-denied", `Apple transaction bundleId mismatch (${bundleId || "empty"}).`);
    }
    const productId = String(payload.productId || "").trim();
    if (params.expectedProductId &&
        productId.toLowerCase() !== params.expectedProductId.trim().toLowerCase()) {
        throw new https_1.HttpsError("invalid-argument", `Product ID mismatch: expected ${params.expectedProductId}, got ${productId || "empty"}.`);
    }
    const transactionId = String(payload.transactionId || "").trim();
    const originalTransactionId = String(payload.originalTransactionId || transactionId).trim();
    if (!transactionId || !originalTransactionId) {
        throw new https_1.HttpsError("invalid-argument", "Apple transaction ID is missing.");
    }
    const expiresDateMs = Number(payload.expiresDate || 0);
    const purchaseDateMs = Number(payload.purchaseDate || payload.originalPurchaseDate || 0);
    const revocationDateMs = Number(payload.revocationDate || 0);
    if (!Number.isFinite(expiresDateMs) || expiresDateMs <= 0) {
        throw new https_1.HttpsError("invalid-argument", "Apple subscription transaction is missing expiresDate.");
    }
    return {
        productId,
        bundleId,
        transactionId,
        originalTransactionId,
        purchaseDateMs: Number.isFinite(purchaseDateMs) ? purchaseDateMs : 0,
        expiresDateMs,
        revocationDateMs: Number.isFinite(revocationDateMs) ? revocationDateMs : 0,
        autoRenewStatus: null,
        environment: String(payload.environment || "Production"),
        verificationSource: "storekit2_jws",
    };
}
/**
 * Verifies a legacy StoreKit 1 base64 PKCS7 App Receipt via Apple's /verifyReceipt API
 * (Production first, falling back to Sandbox on status 21007).
 */
async function verifyAppleReceiptWithApple(params) {
    var _a, _b, _c, _d;
    const sharedSecret = ((_b = (_a = params.sharedSecret) !== null && _a !== void 0 ? _a : process.env.APPLE_SHARED_SECRET) !== null && _b !== void 0 ? _b : "").trim();
    if (!sharedSecret) {
        throw new https_1.HttpsError("failed-precondition", "APPLE_SHARED_SECRET is not configured for StoreKit 1 receipt verification.");
    }
    const cleanReceipt = (params.receiptData || "").trim();
    if (!cleanReceipt) {
        throw new https_1.HttpsError("invalid-argument", "Apple receipt data is required.");
    }
    const doFetch = params.fetchImpl || fetch;
    const callEndpoint = async (url) => {
        const res = await doFetch(url, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
                "receipt-data": cleanReceipt,
                password: sharedSecret,
                "exclude-old-transactions": true,
            }),
        });
        if (!res.ok) {
            throw new https_1.HttpsError("unavailable", `Apple verifyReceipt HTTP ${res.status}`);
        }
        return (await res.json());
    };
    let body = await callEndpoint("https://buy.itunes.apple.com/verifyReceipt");
    if (body.status === 21007) {
        body = await callEndpoint("https://sandbox.itunes.apple.com/verifyReceipt");
    }
    // 0 = valid, 21006 = valid receipt whose subscription has expired (still returned with latest_receipt_info)
    if (body.status !== 0 && body.status !== 21006) {
        throw new https_1.HttpsError("permission-denied", `Apple verifyReceipt rejected receipt with status ${String(body.status)}.`);
    }
    const expectedBundle = (params.expectedBundleId || exports.CANDIDATE_IOS_BUNDLE_ID).trim();
    const bundleId = String(((_c = body.receipt) === null || _c === void 0 ? void 0 : _c.bundle_id) || "").trim();
    if (!bundleId || bundleId !== expectedBundle) {
        throw new https_1.HttpsError("permission-denied", `Apple receipt bundle_id mismatch (${bundleId || "empty"}).`);
    }
    const entries = [
        ...(Array.isArray(body.latest_receipt_info) ? body.latest_receipt_info : []),
        ...(Array.isArray((_d = body.receipt) === null || _d === void 0 ? void 0 : _d.in_app) ? body.receipt.in_app : []),
    ];
    const expectedProdLower = params.expectedProductId.trim().toLowerCase();
    const matching = entries.filter((item) => String(item.product_id || "").trim().toLowerCase() === expectedProdLower);
    if (matching.length === 0) {
        throw new https_1.HttpsError("not-found", `No Apple subscription record found in receipt for ${params.expectedProductId}.`);
    }
    const txIdHint = (params.expectedTransactionId || "").trim();
    const sorted = [...matching].sort((a, b) => {
        const aExp = Number(a.expires_date_ms || a.purchase_date_ms || 0);
        const bExp = Number(b.expires_date_ms || b.purchase_date_ms || 0);
        return bExp - aExp;
    });
    let chosen;
    if (txIdHint) {
        const exactMatch = sorted.find((item) => String(item.transaction_id || "").trim() === txIdHint);
        if (!exactMatch) {
            throw new https_1.HttpsError("not-found", `Apple transactionId mismatch: ${txIdHint} not found in verified receipt.`);
        }
        chosen = exactMatch;
    }
    else {
        chosen = sorted[0];
    }
    const transactionId = String(chosen.transaction_id || "").trim();
    const originalTransactionId = String(chosen.original_transaction_id || transactionId).trim();
    const expiresDateMs = Number(chosen.expires_date_ms || 0);
    const purchaseDateMs = Number(chosen.purchase_date_ms || chosen.original_purchase_date_ms || 0);
    const revocationDateMs = Number(chosen.cancellation_date_ms || 0);
    if (!transactionId || !originalTransactionId || !Number.isFinite(expiresDateMs) || expiresDateMs <= 0) {
        throw new https_1.HttpsError("invalid-argument", "Verified Apple receipt is missing subscription transaction metadata.");
    }
    const pendingList = Array.isArray(body.pending_renewal_info)
        ? body.pending_renewal_info
        : [];
    const renewalInfo = pendingList.find((item) => String(item.original_transaction_id || "").trim() === originalTransactionId ||
        String(item.product_id || "").trim().toLowerCase() === expectedProdLower);
    return {
        productId: String(chosen.product_id || params.expectedProductId).trim(),
        bundleId: bundleId || expectedBundle,
        transactionId,
        originalTransactionId,
        purchaseDateMs: Number.isFinite(purchaseDateMs) ? purchaseDateMs : 0,
        expiresDateMs,
        revocationDateMs: Number.isFinite(revocationDateMs) ? revocationDateMs : 0,
        autoRenewStatus: (renewalInfo === null || renewalInfo === void 0 ? void 0 : renewalInfo.auto_renew_status) != null
            ? String(renewalInfo.auto_renew_status)
            : null,
        environment: String(body.environment || "Production"),
        verificationSource: "verify_receipt",
    };
}
/**
 * Atomically binds Apple originalTransactionId -> candidate UID, prevents cross-account sharing,
 * records idempotent audit payment docs, and synchronizes candidates/{uid} and users/{uid}.
 */
async function syncAppleSubscriptionTx(params) {
    const { db, uid, plan, txInfo, now = new Date() } = params;
    const nowMs = now.getTime();
    const appleTxRef = db.collection("apple_transactions").doc(txInfo.originalTransactionId);
    const paymentDocRef = db
        .collection("candidates")
        .doc(uid)
        .collection("payments")
        .doc(`apple_${txInfo.transactionId}`);
    const candidateRef = db.collection("candidates").doc(uid);
    const userRef = db.collection("users").doc(uid);
    return db.runTransaction(async (tx) => {
        const [appleTxSnap, paymentSnap, candidateSnap] = await Promise.all([
            tx.get(appleTxRef),
            tx.get(paymentDocRef),
            tx.get(candidateRef),
        ]);
        if (!candidateSnap.exists) {
            throw new https_1.HttpsError("not-found", "Candidate profile not found.");
        }
        const appleTxData = appleTxSnap.exists
            ? appleTxSnap.data()
            : undefined;
        if ((appleTxData === null || appleTxData === void 0 ? void 0 : appleTxData.uid) && String(appleTxData.uid).trim() !== uid) {
            throw new https_1.HttpsError("already-exists", "This Apple subscription is already linked to another TalentBay account.");
        }
        const candidateData = candidateSnap.data() || {};
        const paymentData = paymentSnap.exists
            ? paymentSnap.data()
            : undefined;
        const serverTime = admin.firestore.FieldValue.serverTimestamp();
        const isRevoked = txInfo.revocationDateMs > 0;
        const isAppleExpired = txInfo.expiresDateMs <= nowMs;
        const existingOrigTx = String(candidateData.appleOriginalTransactionId || "").trim();
        const existingPlanId = String(candidateData.subscriptionPlanId || "").trim().toLowerCase();
        const existingStatus = String(candidateData.subscriptionStatus || "").trim().toLowerCase();
        const existingExpiryMs = (0, entitlement_1.toMillis)(candidateData.subscriptionExpiryDate);
        const isExistingDiscontinuedTrial = existingPlanId === "7_days_trial" ||
            existingPlanId === "free_trial_7d" ||
            existingStatus === "trial";
        const isExistingNonTrialPaid = !isExistingDiscontinuedTrial && existingPlanId.length > 0 && existingExpiryMs > nowMs;
        if (isRevoked || isAppleExpired) {
            const outcome = isRevoked ? "revoked" : "expired";
            tx.set(appleTxRef, {
                uid,
                originalTransactionId: txInfo.originalTransactionId,
                lastTransactionId: txInfo.transactionId,
                productId: plan.appleProductId,
                planId: plan.planId,
                status: "expired",
                environment: txInfo.environment,
                expiryDate: admin.firestore.Timestamp.fromMillis(txInfo.expiresDateMs),
                updatedAt: serverTime,
            }, { merge: true });
            if (isRevoked) {
                tx.set(paymentDocRef, {
                    paymentId: `apple_${txInfo.transactionId}`,
                    transactionId: txInfo.transactionId,
                    originalTransactionId: txInfo.originalTransactionId,
                    planId: plan.planId,
                    productId: plan.appleProductId,
                    status: "revoked",
                    method: "apple_iap",
                    revocationDate: admin.firestore.Timestamp.fromMillis(txInfo.revocationDateMs),
                    updatedAt: serverTime,
                }, { merge: true });
            }
            // Only downgrade the candidate if their active entitlement is bound to this Apple subscription
            // (or they have no separate unexpired non-Apple paid subscription).
            const isSameAppleSubscription = existingOrigTx === txInfo.originalTransactionId ||
                (!existingOrigTx && String(candidateData.appleSubscriptionId || "").trim().length > 0);
            if (isSameAppleSubscription || !isExistingNonTrialPaid) {
                tx.set(candidateRef, {
                    isPremium: false,
                    subscriptionStatus: "expired",
                    lastUpdated: now.toISOString(),
                }, { merge: true });
                tx.set(userRef, {
                    isPremium: false,
                    updatedAt: serverTime,
                }, { merge: true });
            }
            return {
                success: true,
                verified: true,
                subscriptionActive: false,
                outcome,
                planId: plan.planId,
                productId: plan.appleProductId,
                transactionId: txInfo.transactionId,
                originalTransactionId: txInfo.originalTransactionId,
                expiryDate: new Date(txInfo.expiresDateMs).toISOString(),
                subscriptionStatus: "expired",
                alreadyProcessed: false,
            };
        }
        const targetStatus = txInfo.autoRenewStatus === "0" ? "cancelled" : "active";
        // Preserve longer unexpired paid duration from a different provider (e.g. Razorpay),
        // while using Apple's authoritative expiration timestamp for Apple renewals.
        const isDifferentActivePaid = isExistingNonTrialPaid &&
            existingOrigTx !== txInfo.originalTransactionId &&
            existingPlanId !== plan.planId;
        const effectiveExpiryMs = isDifferentActivePaid && existingExpiryMs > txInfo.expiresDateMs
            ? existingExpiryMs
            : txInfo.expiresDateMs;
        const effectiveExpiryIso = new Date(effectiveExpiryMs).toISOString();
        const expiryTimestamp = admin.firestore.Timestamp.fromMillis(effectiveExpiryMs);
        const candidateAlreadySynced = candidateData.isPremium === true &&
            existingPlanId === plan.planId.toLowerCase() &&
            existingStatus === targetStatus &&
            existingExpiryMs >= effectiveExpiryMs &&
            existingOrigTx === txInfo.originalTransactionId;
        if (paymentSnap.exists &&
            (paymentData === null || paymentData === void 0 ? void 0 : paymentData.status) === "success" &&
            (0, entitlement_1.toMillis)(paymentData === null || paymentData === void 0 ? void 0 : paymentData.expiryDate) >= effectiveExpiryMs &&
            candidateAlreadySynced) {
            return {
                success: true,
                verified: true,
                subscriptionActive: true,
                outcome: "already_subscribed",
                planId: plan.planId,
                productId: plan.appleProductId,
                transactionId: txInfo.transactionId,
                originalTransactionId: txInfo.originalTransactionId,
                expiryDate: effectiveExpiryIso,
                subscriptionStatus: targetStatus,
                alreadyProcessed: true,
            };
        }
        tx.set(appleTxRef, {
            uid,
            originalTransactionId: txInfo.originalTransactionId,
            lastTransactionId: txInfo.transactionId,
            productId: plan.appleProductId,
            planId: plan.planId,
            status: targetStatus,
            environment: txInfo.environment,
            expiryDate: expiryTimestamp,
            updatedAt: serverTime,
        }, { merge: true });
        tx.set(paymentDocRef, Object.assign(Object.assign({ paymentId: `apple_${txInfo.transactionId}`, transactionId: txInfo.transactionId, originalTransactionId: txInfo.originalTransactionId, planId: plan.planId, planName: plan.planName, productId: plan.appleProductId, amount: plan.priceInr, currency: "INR", durationDays: plan.durationDays, status: "success", method: "apple_iap", environment: txInfo.environment, verificationSource: txInfo.verificationSource }, (txInfo.purchaseDateMs > 0
            ? { purchaseDate: admin.firestore.Timestamp.fromMillis(txInfo.purchaseDateMs) }
            : {})), { expiryDate: expiryTimestamp, createdAt: (paymentData === null || paymentData === void 0 ? void 0 : paymentData.createdAt) || serverTime, verifiedAt: serverTime }), { merge: true });
        tx.set(candidateRef, {
            isPremium: true,
            subscriptionStatus: targetStatus,
            subscriptionPlanId: plan.planId,
            subscriptionExpiryDate: effectiveExpiryIso,
            appleSubscriptionId: plan.appleProductId,
            appleOriginalTransactionId: txInfo.originalTransactionId,
            appleTransactionId: txInfo.transactionId,
            lastUpdated: now.toISOString(),
        }, { merge: true });
        tx.set(userRef, {
            isPremium: true,
            subscriptionPlanId: plan.planId,
            subscriptionExpiry: expiryTimestamp,
            updatedAt: serverTime,
        }, { merge: true });
        return {
            success: true,
            verified: true,
            subscriptionActive: true,
            outcome: paymentSnap.exists && (paymentData === null || paymentData === void 0 ? void 0 : paymentData.status) === "success" ? "already_subscribed" : "subscribed",
            planId: plan.planId,
            productId: plan.appleProductId,
            transactionId: txInfo.transactionId,
            originalTransactionId: txInfo.originalTransactionId,
            expiryDate: effectiveExpiryIso,
            subscriptionStatus: targetStatus,
            alreadyProcessed: false,
        };
    });
}
async function handleVerifyAppleSubscription(params) {
    const plan = resolveApplePlanByProductId(params.productId);
    const rawToken = (params.verificationData || "").trim();
    if (!rawToken) {
        throw new https_1.HttpsError("invalid-argument", "Apple purchase verificationData is required.");
    }
    let txInfo;
    if (isStoreKitJws(rawToken)) {
        txInfo = verifyAndExtractStoreKit2Transaction({
            signedTransactionJws: rawToken,
            expectedProductId: plan.appleProductId,
            trustedRootPem: params.trustedRootPem,
            now: params.now,
        });
    }
    else {
        txInfo = await verifyAppleReceiptWithApple({
            receiptData: rawToken,
            expectedProductId: plan.appleProductId,
            expectedTransactionId: params.transactionId,
            sharedSecret: params.sharedSecret,
            fetchImpl: params.fetchImpl,
        });
    }
    const db = params.db || admin.firestore();
    return syncAppleSubscriptionTx({
        db,
        uid: params.uid,
        plan,
        txInfo,
        now: params.now,
    });
}
/**
 * Callable: verifyAppleSubscription (us-central1)
 * Verifies an iOS StoreKit 2 JWS or StoreKit 1 receipt and atomically synchronizes
 * the Candidate's Premium entitlement in /candidates/{uid} and /users/{uid}.
 */
exports.verifyAppleSubscription = (0, https_1.onCall)({ region: "us-central1", secrets: ["APPLE_SHARED_SECRET"] }, async (request) => {
    var _a;
    if (!((_a = request.auth) === null || _a === void 0 ? void 0 : _a.uid)) {
        throw new https_1.HttpsError("unauthenticated", "You must be signed in to verify an Apple subscription.");
    }
    const data = request.data;
    return handleVerifyAppleSubscription({
        uid: request.auth.uid,
        productId: String((data === null || data === void 0 ? void 0 : data.productId) || ""),
        transactionId: (data === null || data === void 0 ? void 0 : data.transactionId) ? String(data.transactionId) : null,
        verificationData: String((data === null || data === void 0 ? void 0 : data.verificationData) || ""),
    });
});
async function handleAppleServerNotification(params) {
    var _a, _b;
    const outer = verifyAppleSignedJws(params.signedPayload, {
        trustedRootPem: params.trustedRootPem,
        now: params.now,
        allowHistoricalSigningTime: false,
    });
    const notificationUUID = String(outer.notificationUUID || "").trim();
    const notificationType = String(outer.notificationType || "").trim();
    const subtype = String(outer.subtype || "").trim();
    const data = (outer.data || {});
    const bundleId = String(data.bundleId || "").trim();
    if (!bundleId || bundleId !== exports.CANDIDATE_IOS_BUNDLE_ID) {
        throw new https_1.HttpsError("permission-denied", `ASSN bundleId mismatch: ${bundleId || "empty"}`);
    }
    if (notificationUUID) {
        const eventRef = params.db.collection("apple_webhook_events").doc(notificationUUID);
        const existingEvent = await eventRef.get();
        if (existingEvent.exists) {
            return {
                processed: true,
                notificationUUID,
                notificationType,
                uid: (_a = existingEvent.data()) === null || _a === void 0 ? void 0 : _a.uid,
            };
        }
    }
    const signedTx = String(data.signedTransactionInfo || "").trim();
    if (!signedTx) {
        return { processed: false, notificationUUID, notificationType };
    }
    const txInfo = verifyAndExtractStoreKit2Transaction({
        signedTransactionJws: signedTx,
        trustedRootPem: params.trustedRootPem,
        now: params.now,
        allowHistoricalSigningTime: false,
    });
    if (data.signedRenewalInfo != null && String(data.signedRenewalInfo).trim() !== "") {
        const renewalInfo = verifyAppleSignedJws(String(data.signedRenewalInfo), {
            trustedRootPem: params.trustedRootPem,
            now: params.now,
            allowHistoricalSigningTime: false,
        });
        const renewalOrigTx = String(renewalInfo.originalTransactionId || "").trim();
        if (renewalOrigTx && renewalOrigTx !== txInfo.originalTransactionId) {
            throw new https_1.HttpsError("permission-denied", "ASSN signedRenewalInfo originalTransactionId mismatch.");
        }
        if (renewalInfo.autoRenewStatus != null) {
            txInfo.autoRenewStatus = String(renewalInfo.autoRenewStatus);
        }
    }
    else if (notificationType === "DID_CHANGE_RENEWAL_STATUS" && subtype === "AUTO_RENEW_DISABLED") {
        txInfo.autoRenewStatus = "0";
    }
    const plan = resolveApplePlanByProductId(txInfo.productId);
    const appleTxSnap = await params.db
        .collection("apple_transactions")
        .doc(txInfo.originalTransactionId)
        .get();
    const mappedUid = String(((_b = appleTxSnap.data()) === null || _b === void 0 ? void 0 : _b.uid) || "").trim();
    if (mappedUid) {
        await syncAppleSubscriptionTx({
            db: params.db,
            uid: mappedUid,
            plan,
            txInfo,
            now: params.now,
        });
    }
    if (notificationUUID) {
        await params.db
            .collection("apple_webhook_events")
            .doc(notificationUUID)
            .set({
            notificationUUID,
            notificationType,
            originalTransactionId: txInfo.originalTransactionId,
            uid: mappedUid || null,
            processedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
    }
    return {
        processed: Boolean(mappedUid),
        notificationUUID,
        notificationType,
        uid: mappedUid || undefined,
    };
}
/**
 * HTTPS Webhook: appleAppStoreWebhook (us-central1)
 * Receives App Store Server Notifications v2 (`signedPayload`) for renewals, cancellations, and revocations.
 */
exports.appleAppStoreWebhook = (0, https_1.onRequest)({ region: "us-central1" }, async (req, res) => {
    var _a;
    if (req.method !== "POST") {
        res.status(405).json({ error: "Method Not Allowed" });
        return;
    }
    const signedPayload = String(((_a = req.body) === null || _a === void 0 ? void 0 : _a.signedPayload) || "").trim();
    if (!signedPayload) {
        res.status(400).json({ error: "signedPayload is required" });
        return;
    }
    try {
        const result = await handleAppleServerNotification({
            signedPayload,
            db: admin.firestore(),
        });
        res.status(200).json(Object.assign({ ok: true }, result));
    }
    catch (err) {
        if (err instanceof https_1.HttpsError) {
            const statusCode = err.code === "permission-denied" ? 403 : err.code === "invalid-argument" ? 400 : 500;
            res.status(statusCode).json({ error: err.message });
            return;
        }
        console.error("[appleAppStoreWebhook] Unexpected error:", err);
        res.status(500).json({ error: "Internal Server Error" });
    }
});
//# sourceMappingURL=apple_iap.js.map