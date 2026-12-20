const { test, describe } = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { execFileSync } = require("node:child_process");

const {
  verifyAppleSubscription,
  appleAppStoreWebhook,
} = require("../lib/index.js");

const {
  CANDIDATE_IOS_BUNDLE_ID,
  APPLE_SUBSCRIPTION_PLANS,
  resolveApplePlanByProductId,
  verifyAppleSignedJws,
  verifyAndExtractStoreKit2Transaction,
  verifyAppleReceiptWithApple,
  syncAppleSubscriptionTx,
  handleVerifyAppleSubscription,
  handleAppleServerNotification,
} = require("../lib/apple_iap.js");

const { evaluateCandidateEntitlementData } = require("../lib/entitlement.js");
const { reserveAiRequest } = require("../lib/ai_usage.js");

const OPENSSL_BIN = fs.existsSync("C:\\Program Files\\Git\\usr\\bin\\openssl.exe")
  ? "C:\\Program Files\\Git\\usr\\bin\\openssl.exe"
  : "openssl";

function createTestCertChain() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "tb-apple-iap-"));
  try {
    const extCfg = path.join(dir, "ext.cnf");
    fs.writeFileSync(
      extCfg,
      [
        "[ca_ext]",
        "basicConstraints=critical,CA:TRUE",
        "keyUsage=critical,keyCertSign,cRLSign",
        "[leaf_ext]",
        "basicConstraints=critical,CA:FALSE",
        "keyUsage=critical,digitalSignature",
      ].join("\n")
    );

    const genEcKey = (file) => {
      execFileSync(OPENSSL_BIN, ["ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", file]);
    };

    const rootKey = path.join(dir, "root.key");
    const rootCert = path.join(dir, "root.pem");
    const interKey = path.join(dir, "inter.key");
    const interCsr = path.join(dir, "inter.csr");
    const interCert = path.join(dir, "inter.pem");
    const leafKey = path.join(dir, "leaf.key");
    const leafCsr = path.join(dir, "leaf.csr");
    const leafCert = path.join(dir, "leaf.pem");

    genEcKey(rootKey);
    execFileSync(OPENSSL_BIN, [
      "req", "-x509", "-new", "-key", rootKey, "-sha256", "-days", "30",
      "-subj", "/CN=Test Apple Root CA - G3/O=Apple Inc./C=US",
      "-extensions", "ca_ext", "-config", extCfg,
      "-out", rootCert,
    ]);

    genEcKey(interKey);
    execFileSync(OPENSSL_BIN, [
      "req", "-new", "-key", interKey,
      "-subj", "/CN=Test Apple WWDR/O=Apple Inc./C=US",
      "-out", interCsr,
    ]);
    execFileSync(OPENSSL_BIN, [
      "x509", "-req", "-in", interCsr, "-CA", rootCert, "-CAkey", rootKey,
      "-CAcreateserial", "-out", interCert, "-days", "30", "-sha256",
      "-extfile", extCfg, "-extensions", "ca_ext",
    ]);

    genEcKey(leafKey);
    execFileSync(OPENSSL_BIN, [
      "req", "-new", "-key", leafKey,
      "-subj", "/CN=Test Mac App Store/O=Apple Inc./C=US",
      "-out", leafCsr,
    ]);
    execFileSync(OPENSSL_BIN, [
      "x509", "-req", "-in", leafCsr, "-CA", interCert, "-CAkey", interKey,
      "-CAcreateserial", "-out", leafCert, "-days", "30", "-sha256",
      "-extfile", extCfg, "-extensions", "leaf_ext",
    ]);

    const pemToDerB64 = (pemPath) =>
      new crypto.X509Certificate(fs.readFileSync(pemPath)).raw.toString("base64");

    return {
      rootPem: fs.readFileSync(rootCert, "utf8"),
      leafPrivateKeyPem: fs.readFileSync(leafKey, "utf8"),
      x5c: [pemToDerB64(leafCert), pemToDerB64(interCert)],
    };
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

function signEs256Jws(payload, chain) {
  const headerB64 = Buffer.from(JSON.stringify({ alg: "ES256", x5c: chain.x5c })).toString("base64url");
  const payloadB64 = Buffer.from(JSON.stringify(payload)).toString("base64url");
  const signingInput = Buffer.from(`${headerB64}.${payloadB64}`, "utf8");
  const sig = crypto.sign("sha256", signingInput, {
    key: chain.leafPrivateKeyPem,
    dsaEncoding: "ieee-p1363",
  });
  return `${headerB64}.${payloadB64}.${sig.toString("base64url")}`;
}

class MockFirestore {
  constructor() {
    this.storage = new Map();
    this._txChain = Promise.resolve();
  }

  _clean(p) {
    return p.replace(/^\/+|\/+$/g, "");
  }

  doc(docPath) {
    const cleanPath = this._clean(docPath);
    const self = this;
    return {
      path: cleanPath,
      id: cleanPath.split("/").pop(),
      collection: (sub) => self.collection(`${cleanPath}/${sub}`),
      async get() {
        const data = self.storage.get(cleanPath);
        return {
          exists: data !== undefined,
          id: cleanPath.split("/").pop(),
          data: () => (data !== undefined ? structuredClone(data) : undefined),
        };
      },
      async set(val, opts) {
        const current = self.storage.get(cleanPath) || {};
        self.storage.set(cleanPath, opts?.merge ? { ...current, ...structuredClone(val) } : structuredClone(val));
      },
      async update(val) {
        const current = self.storage.get(cleanPath);
        if (current === undefined) throw new Error(`Doc not found: ${cleanPath}`);
        self.storage.set(cleanPath, { ...current, ...structuredClone(val) });
      },
    };
  }

  collection(colPath) {
    const cleanCol = this._clean(colPath);
    return {
      doc: (id) => this.doc(`${cleanCol}/${id}`),
    };
  }

  async runTransaction(fn) {
    const run = this._txChain.then(async () => {
      const staged = new Map();
      const tx = {
        get: async (ref) => {
          if (staged.has(ref.path)) {
            const val = staged.get(ref.path);
            return { exists: true, id: ref.id, data: () => structuredClone(val) };
          }
          return ref.get();
        },
        set: (ref, val, opts) => {
          const base = staged.has(ref.path)
            ? staged.get(ref.path)
            : this.storage.get(ref.path) || {};
          staged.set(ref.path, opts?.merge ? { ...base, ...structuredClone(val) } : structuredClone(val));
        },
        update: (ref, val) => {
          const base = staged.has(ref.path)
            ? staged.get(ref.path)
            : this.storage.get(ref.path);
          if (base === undefined) throw new Error(`Missing doc in tx.update: ${ref.path}`);
          staged.set(ref.path, { ...base, ...structuredClone(val) });
        },
      };
      const result = await fn(tx);
      for (const [k, v] of staged.entries()) {
        this.storage.set(k, v);
      }
      return result;
    });
    this._txChain = run.catch(() => {});
    return run;
  }
}

describe("Apple IAP Verification & Entitlement Sync Tests", () => {
  test("Cloud Functions verifyAppleSubscription and appleAppStoreWebhook are exported", () => {
    assert.equal(typeof verifyAppleSubscription, "function");
    assert.equal(typeof appleAppStoreWebhook, "function");
  });

  test("maps all Apple product IDs correctly, mapping ₹599 quarterly to 3_months and never 7_days_trial", () => {
    assert.equal(APPLE_SUBSCRIPTION_PLANS.length, 3);
    const quarterly = resolveApplePlanByProductId("com.talentbay.candidate.subscription.quarterly");
    assert.equal(quarterly.planId, "3_months");
    assert.equal(quarterly.priceInr, 599);
    assert.equal(quarterly.durationDays, 90);

    const monthly = resolveApplePlanByProductId("com.talentbay.candidate.subscription.monthly");
    assert.equal(monthly.planId, "1_month");
    assert.notEqual(monthly.planId, "7_days_trial");

    const halfYearly = resolveApplePlanByProductId("com.talentbay.candidate.subscription.halfyearly");
    assert.equal(halfYearly.planId, "6_months");

    assert.throws(() => resolveApplePlanByProductId("com.unknown.product"), /Unsupported Apple subscription/);
  });

  test("cryptographically verifies StoreKit 2 JWS chain, rejects rogue root CAs and tampered payloads", () => {
    const trusted = createTestCertChain();
    const rogue = createTestCertChain();
    const futureMs = Date.now() + 90 * 24 * 60 * 60 * 1000;

    const jws = signEs256Jws(
      {
        bundleId: CANDIDATE_IOS_BUNDLE_ID,
        productId: "com.talentbay.candidate.subscription.quarterly",
        transactionId: "2000001001",
        originalTransactionId: "2000001000",
        purchaseDate: Date.now() - 1000,
        expiresDate: futureMs,
        environment: "Production",
      },
      trusted
    );

    const parsed = verifyAndExtractStoreKit2Transaction({
      signedTransactionJws: jws,
      expectedProductId: "com.talentbay.candidate.subscription.quarterly",
      trustedRootPem: trusted.rootPem,
    });
    assert.equal(parsed.transactionId, "2000001001");
    assert.equal(parsed.originalTransactionId, "2000001000");
    assert.equal(parsed.expiresDateMs, futureMs);

    // Rogue root CA must fail
    assert.throws(
      () => verifyAppleSignedJws(jws, { trustedRootPem: rogue.rootPem }),
      /not anchored to Apple Root CA/
    );

    // Tampered payload must fail signature check
    const parts = jws.split(".");
    const tamperedPayload = Buffer.from(
      JSON.stringify({
        bundleId: CANDIDATE_IOS_BUNDLE_ID,
        productId: "com.talentbay.candidate.subscription.halfyearly",
        transactionId: "2000001001",
        originalTransactionId: "2000001000",
        expiresDate: futureMs + 100000,
      })
    ).toString("base64url");
    assert.throws(
      () => verifyAppleSignedJws(`${parts[0]}.${tamperedPayload}.${parts[2]}`, { trustedRootPem: trusted.rootPem }),
      /signature check failed/
    );

    // Bundle ID mismatch must fail
    const wrongBundleJws = signEs256Jws(
      {
        bundleId: "com.attacker.otherapp",
        productId: "com.talentbay.candidate.subscription.quarterly",
        transactionId: "2000001002",
        originalTransactionId: "2000001002",
        expiresDate: futureMs,
      },
      trusted
    );
    assert.throws(
      () => verifyAndExtractStoreKit2Transaction({ signedTransactionJws: wrongBundleJws, trustedRootPem: trusted.rootPem }),
      /bundleId mismatch/
    );
  });

  test("verifies StoreKit 1 verifyReceipt with 21007 sandbox fallback and fails closed without APPLE_SHARED_SECRET", async () => {
    await assert.rejects(
      () =>
        verifyAppleReceiptWithApple({
          receiptData: "base64-receipt",
          expectedProductId: "com.talentbay.candidate.subscription.quarterly",
          sharedSecret: "",
        }),
      /APPLE_SHARED_SECRET is not configured/
    );

    const calledUrls = [];
    const futureMs = Date.now() + 90 * 24 * 60 * 60 * 1000;
    const tx = await verifyAppleReceiptWithApple({
      receiptData: "base64-sandbox-receipt",
      expectedProductId: "com.talentbay.candidate.subscription.quarterly",
      sharedSecret: "test_shared_secret",
      fetchImpl: async (url) => {
        calledUrls.push(url);
        if (url.includes("buy.itunes.apple.com")) {
          return { ok: true, json: async () => ({ status: 21007 }) };
        }
        return {
          ok: true,
          json: async () => ({
            status: 0,
            environment: "Sandbox",
            receipt: { bundle_id: CANDIDATE_IOS_BUNDLE_ID, in_app: [] },
            latest_receipt_info: [
              {
                product_id: "com.talentbay.candidate.subscription.quarterly",
                transaction_id: "tx_sk1_999",
                original_transaction_id: "orig_sk1_100",
                purchase_date_ms: String(Date.now() - 5000),
                expires_date_ms: String(futureMs),
              },
            ],
            pending_renewal_info: [
              { original_transaction_id: "orig_sk1_100", auto_renew_status: "1" },
            ],
          }),
        };
      },
    });

    assert.equal(calledUrls.length, 2);
    assert.equal(calledUrls[1].includes("sandbox.itunes.apple.com"), true);
    assert.equal(tx.transactionId, "tx_sk1_999");
    assert.equal(tx.originalTransactionId, "orig_sk1_100");
    assert.equal(tx.expiresDateMs, futureMs);
    assert.equal(tx.autoRenewStatus, "1");
  });

  test("syncs ₹599 3 Months Apple purchase atomically, grants AI Assessment access despite legacy trial fields, enforces idempotency and single-account binding", async () => {
    const trusted = createTestCertChain();
    const db = new MockFirestore();
    const now = new Date();
    const expiresMs = now.getTime() + 90 * 24 * 60 * 60 * 1000;
    const expectedExpiryIso = new Date(expiresMs).toISOString();

    // Seed candidate with historical expired 7-day trial fields
    await db.collection("candidates").doc("cand_ios_1").set({
      uid: "cand_ios_1",
      email: "ios@example.com",
      isPremium: false,
      subscriptionStatus: "expired",
      hasUsedTrial: true,
      trialStartDate: "2026-01-01T00:00:00.000Z",
      trialExpiryDate: "2026-01-08T00:00:00.000Z",
      trialAiUsageCount: 3,
    });
    await db.collection("candidates").doc("cand_ios_2").set({
      uid: "cand_ios_2",
      email: "other@example.com",
      isPremium: false,
      subscriptionStatus: "none",
    });

    const jws = signEs256Jws(
      {
        bundleId: CANDIDATE_IOS_BUNDLE_ID,
        productId: "com.talentbay.candidate.subscription.quarterly",
        transactionId: "apple_tx_599_1",
        originalTransactionId: "apple_orig_599_1",
        purchaseDate: now.getTime(),
        expiresDate: expiresMs,
        environment: "Sandbox",
      },
      trusted
    );

    const res1 = await handleVerifyAppleSubscription({
      uid: "cand_ios_1",
      productId: "com.talentbay.candidate.subscription.quarterly",
      transactionId: "apple_tx_599_1",
      verificationData: jws,
      db,
      trustedRootPem: trusted.rootPem,
      now,
    });

    assert.equal(res1.verified, true);
    assert.equal(res1.subscriptionActive, true);
    assert.equal(res1.planId, "3_months");
    assert.equal(res1.outcome, "subscribed");

    const candDoc = (await db.collection("candidates").doc("cand_ios_1").get()).data();
    assert.equal(candDoc.isPremium, true);
    assert.equal(candDoc.subscriptionStatus, "active");
    assert.equal(candDoc.subscriptionPlanId, "3_months");
    assert.equal(candDoc.subscriptionExpiryDate, expectedExpiryIso);
    assert.equal(candDoc.appleSubscriptionId, "com.talentbay.candidate.subscription.quarterly");
    assert.equal(candDoc.appleOriginalTransactionId, "apple_orig_599_1");
    assert.equal(candDoc.hasUsedTrial, true); // Historical trial preserved

    const userDoc = (await db.collection("users").doc("cand_ios_1").get()).data();
    assert.equal(userDoc.isPremium, true);
    assert.equal(userDoc.subscriptionPlanId, "3_months");

    // Backend entitlement + AI Skill Assessment reservation must recognize active paid access
    const ent = evaluateCandidateEntitlementData(candDoc);
    assert.equal(ent.hasAccess, true);
    assert.equal(ent.reason, "valid_paid");

    const aiRes = await reserveAiRequest(db, {
      uid: "cand_ios_1",
      requestId: "11111111-1111-4111-8111-111111111111",
      feature: "assessment",
    });
    assert.equal(aiRes.action, "PROCEED_PAID");

    // Duplicate retry must be idempotent
    const resDup = await handleVerifyAppleSubscription({
      uid: "cand_ios_1",
      productId: "com.talentbay.candidate.subscription.quarterly",
      verificationData: jws,
      db,
      trustedRootPem: trusted.rootPem,
      now,
    });
    assert.equal(resDup.alreadyProcessed, true);
    assert.equal(resDup.outcome, "already_subscribed");

    // Another candidate trying to restore/claim the same Apple subscription must be rejected
    await assert.rejects(
      () =>
        handleVerifyAppleSubscription({
          uid: "cand_ios_2",
          productId: "com.talentbay.candidate.subscription.quarterly",
          verificationData: jws,
          db,
          trustedRootPem: trusted.rootPem,
          now,
        }),
      /already linked to another TalentBay account/
    );

    // ASSN v2 webhook: cancellation keeps active access until expiry with status="cancelled", then EXPIRED revokes
    const cancelTxJws = signEs256Jws(
      {
        bundleId: CANDIDATE_IOS_BUNDLE_ID,
        productId: "com.talentbay.candidate.subscription.quarterly",
        transactionId: "apple_tx_599_1",
        originalTransactionId: "apple_orig_599_1",
        purchaseDate: now.getTime(),
        expiresDate: expiresMs,
        environment: "Sandbox",
      },
      trusted
    );
    const renewalInfoJws = signEs256Jws(
      { originalTransactionId: "apple_orig_599_1", autoRenewStatus: 0 },
      trusted
    );
    const cancelWebhookJws = signEs256Jws(
      {
        notificationUUID: "notif-cancel-1",
        notificationType: "DID_CHANGE_RENEWAL_STATUS",
        data: {
          bundleId: CANDIDATE_IOS_BUNDLE_ID,
          signedTransactionInfo: cancelTxJws,
          signedRenewalInfo: renewalInfoJws,
        },
      },
      trusted
    );

    const whCancel = await handleAppleServerNotification({
      signedPayload: cancelWebhookJws,
      db,
      trustedRootPem: trusted.rootPem,
      now,
    });
    assert.equal(whCancel.processed, true);
    assert.equal(whCancel.uid, "cand_ios_1");
    const cancelledDoc = (await db.collection("candidates").doc("cand_ios_1").get()).data();
    assert.equal(cancelledDoc.subscriptionStatus, "cancelled");
    assert.equal(evaluateCandidateEntitlementData(cancelledDoc).hasAccess, true);

    // Renewal webhook extends expiry
    const renewedExpiryMs = expiresMs + 90 * 24 * 60 * 60 * 1000;
    const expectedRenewedIso = new Date(renewedExpiryMs).toISOString();
    const renewTxJws = signEs256Jws(
      {
        bundleId: CANDIDATE_IOS_BUNDLE_ID,
        productId: "com.talentbay.candidate.subscription.quarterly",
        transactionId: "apple_tx_599_2",
        originalTransactionId: "apple_orig_599_1",
        purchaseDate: expiresMs,
        expiresDate: renewedExpiryMs,
        environment: "Sandbox",
      },
      trusted
    );
    const renewWebhookJws = signEs256Jws(
      {
        notificationUUID: "notif-renew-2",
        notificationType: "DID_RENEW",
        data: {
          bundleId: CANDIDATE_IOS_BUNDLE_ID,
          signedTransactionInfo: renewTxJws,
        },
      },
      trusted
    );
    await handleAppleServerNotification({
      signedPayload: renewWebhookJws,
      db,
      trustedRootPem: trusted.rootPem,
      now,
    });
    const renewedDoc = (await db.collection("candidates").doc("cand_ios_1").get()).data();
    assert.equal(renewedDoc.subscriptionStatus, "active");
    assert.equal(renewedDoc.subscriptionExpiryDate, expectedRenewedIso);

    // Duplicate notificationUUID must be idempotent without re-processing
    const dupWebhookRes = await handleAppleServerNotification({
      signedPayload: renewWebhookJws,
      db,
      trustedRootPem: trusted.rootPem,
      now,
    });
    assert.equal(dupWebhookRes.processed, true);
    assert.equal(dupWebhookRes.notificationUUID, "notif-renew-2");
    assert.equal(dupWebhookRes.uid, "cand_ios_1");
  });

  test("rejects missing bundle_id, transactionId mismatch, and invalid/expired StoreKit 1 receipts (21006 & non-zero)", async () => {
    const db = new MockFirestore();
    await db.collection("candidates").doc("cand_sk1").set({
      uid: "cand_sk1",
      email: "sk1@example.com",
      isPremium: true,
      subscriptionStatus: "active",
      subscriptionPlanId: "3_months",
      subscriptionExpiryDate: new Date(Date.now() + 86400000).toISOString(),
      appleOriginalTransactionId: "orig_sk1_exp",
    });

    // 1. Missing/empty bundle_id must fail closed
    await assert.rejects(
      () =>
        verifyAppleReceiptWithApple({
          receiptData: "base64-receipt",
          expectedProductId: "com.talentbay.candidate.subscription.quarterly",
          sharedSecret: "secret",
          fetchImpl: async () => ({
            ok: true,
            json: async () => ({
              status: 0,
              receipt: { bundle_id: "", in_app: [] },
              latest_receipt_info: [
                {
                  product_id: "com.talentbay.candidate.subscription.quarterly",
                  transaction_id: "tx_1",
                  original_transaction_id: "orig_1",
                  expires_date_ms: String(Date.now() + 86400000),
                },
              ],
            }),
          }),
        }),
      /bundle_id mismatch/
    );

    // 2. Explicit expectedTransactionId mismatch must reject instead of falling back to sorted[0]
    await assert.rejects(
      () =>
        verifyAppleReceiptWithApple({
          receiptData: "base64-receipt",
          expectedProductId: "com.talentbay.candidate.subscription.quarterly",
          expectedTransactionId: "tx_does_not_exist",
          sharedSecret: "secret",
          fetchImpl: async () => ({
            ok: true,
            json: async () => ({
              status: 0,
              receipt: { bundle_id: CANDIDATE_IOS_BUNDLE_ID, in_app: [] },
              latest_receipt_info: [
                {
                  product_id: "com.talentbay.candidate.subscription.quarterly",
                  transaction_id: "tx_real_other",
                  original_transaction_id: "orig_1",
                  expires_date_ms: String(Date.now() + 86400000),
                },
              ],
            }),
          }),
        }),
      /transactionId mismatch/
    );

    // 3. Invalid receipt status (e.g. 21002 malformed) must be rejected
    await assert.rejects(
      () =>
        verifyAppleReceiptWithApple({
          receiptData: "malformed-receipt",
          expectedProductId: "com.talentbay.candidate.subscription.quarterly",
          sharedSecret: "secret",
          fetchImpl: async () => ({ ok: true, json: async () => ({ status: 21002 }) }),
        }),
      /rejected receipt with status 21002/
    );

    // 4. Expired StoreKit 1 receipt (status 21006) syncs expired state and revokes active access
    const pastExpiryMs = Date.now() - 24 * 60 * 60 * 1000;
    const expRes = await handleVerifyAppleSubscription({
      uid: "cand_sk1",
      productId: "com.talentbay.candidate.subscription.quarterly",
      transactionId: "tx_sk1_exp",
      verificationData: "base64-expired-receipt",
      db,
      sharedSecret: "secret",
      fetchImpl: async () => ({
        ok: true,
        json: async () => ({
          status: 21006,
          environment: "Production",
          receipt: { bundle_id: CANDIDATE_IOS_BUNDLE_ID, in_app: [] },
          latest_receipt_info: [
            {
              product_id: "com.talentbay.candidate.subscription.quarterly",
              transaction_id: "tx_sk1_exp",
              original_transaction_id: "orig_sk1_exp",
              purchase_date_ms: String(pastExpiryMs - 90 * 86400000),
              expires_date_ms: String(pastExpiryMs),
            },
          ],
        }),
      }),
    });
    assert.equal(expRes.verified, true);
    assert.equal(expRes.subscriptionActive, false);
    assert.equal(expRes.outcome, "expired");
    const updatedSk1 = (await db.collection("candidates").doc("cand_sk1").get()).data();
    assert.equal(updatedSk1.isPremium, false);
    assert.equal(updatedSk1.subscriptionStatus, "expired");
  });

  test("rejects ASSN v2 webhooks with invalid or tampered signedRenewalInfo without mutating entitlements", async () => {
    const trusted = createTestCertChain();
    const rogue = createTestCertChain();
    const db = new MockFirestore();
    const now = new Date();
    const futureMs = now.getTime() + 90 * 24 * 60 * 60 * 1000;

    await db.collection("candidates").doc("cand_wh_1").set({
      uid: "cand_wh_1",
      isPremium: true,
      subscriptionStatus: "cancelled",
      subscriptionPlanId: "3_months",
      subscriptionExpiryDate: new Date(futureMs).toISOString(),
      appleOriginalTransactionId: "orig_wh_1",
    });
    await db.collection("apple_transactions").doc("orig_wh_1").set({
      uid: "cand_wh_1",
      originalTransactionId: "orig_wh_1",
      status: "cancelled",
    });

    const txJws = signEs256Jws(
      {
        bundleId: CANDIDATE_IOS_BUNDLE_ID,
        productId: "com.talentbay.candidate.subscription.quarterly",
        transactionId: "tx_wh_1",
        originalTransactionId: "orig_wh_1",
        purchaseDate: now.getTime(),
        expiresDate: futureMs,
      },
      trusted
    );
    const rogueRenewalJws = signEs256Jws(
      { originalTransactionId: "orig_wh_1", autoRenewStatus: 0 },
      rogue
    );
    const webhookJws = signEs256Jws(
      {
        notificationUUID: "notif-rogue-renewal-1",
        notificationType: "DID_CHANGE_RENEWAL_STATUS",
        data: {
          bundleId: CANDIDATE_IOS_BUNDLE_ID,
          signedTransactionInfo: txJws,
          signedRenewalInfo: rogueRenewalJws,
        },
      },
      trusted
    );

    await assert.rejects(
      () =>
        handleAppleServerNotification({
          signedPayload: webhookJws,
          db,
          trustedRootPem: trusted.rootPem,
          now,
        }),
      /not anchored to Apple Root CA/
    );

    // Webhook event must NOT be marked processed and candidate must NOT be flipped to active
    const eventDoc = await db.collection("apple_webhook_events").doc("notif-rogue-renewal-1").get();
    assert.equal(eventDoc.exists, false);
    const candDoc = (await db.collection("candidates").doc("cand_wh_1").get()).data();
    assert.equal(candDoc.subscriptionStatus, "cancelled");
  });

  test("handles Restore Purchases for an active StoreKit 2 JWS whose leaf cert expired after valid signing time while still verifying signature & expiry", async () => {
    const trusted = createTestCertChain();
    const db = new MockFirestore();
    await db.collection("candidates").doc("cand_restore_1").set({
      uid: "cand_restore_1",
      isPremium: false,
      subscriptionStatus: "expired",
    });

    // Simulate Restore Purchases run 45 days after purchase (test leaf cert is valid for 30 days)
    const purchaseMs = Date.now();
    const restoreNow = new Date(purchaseMs + 45 * 24 * 60 * 60 * 1000);
    const activeExpiryMs = purchaseMs + 180 * 24 * 60 * 60 * 1000;

    // Extend test root validity comparison cleanly: test chain certs are valid for 30 days,
    // so check directly that historical JWS signed at purchaseMs passes at purchaseMs + 45d when root is valid
    // by using verifyAndExtractStoreKit2Transaction against an expired leaf at restoreNow?
    // Since test rootCert also has 30d validTo, simulate historical leaf expiry within root's validity:
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "tb-apple-hist-"));
    try {
      const extCfg = path.join(dir, "ext.cnf");
      fs.writeFileSync(
        extCfg,
        "[ca_ext]\nbasicConstraints=critical,CA:TRUE\nkeyUsage=critical,keyCertSign,cRLSign\n[leaf_ext]\nbasicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\n"
      );
      const genEcKey = (file) =>
        execFileSync(OPENSSL_BIN, ["ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", file]);

      const rootKey = path.join(dir, "root.key");
      const rootCert = path.join(dir, "root.pem");
      const leafKey = path.join(dir, "leaf.key");
      const leafCsr = path.join(dir, "leaf.csr");
      const leafCert = path.join(dir, "leaf.pem");

      genEcKey(rootKey);
      execFileSync(OPENSSL_BIN, [
        "req", "-x509", "-new", "-key", rootKey, "-sha256", "-days", "365",
        "-subj", "/CN=Test Apple Root Long/O=Apple Inc./C=US",
        "-extensions", "ca_ext", "-config", extCfg, "-out", rootCert,
      ]);
      genEcKey(leafKey);
      execFileSync(OPENSSL_BIN, [
        "req", "-new", "-key", leafKey,
        "-subj", "/CN=Test Short Leaf/O=Apple Inc./C=US", "-out", leafCsr,
      ]);
      // Short 1-day leaf cert
      execFileSync(OPENSSL_BIN, [
        "x509", "-req", "-in", leafCsr, "-CA", rootCert, "-CAkey", rootKey,
        "-CAcreateserial", "-out", leafCert, "-days", "1", "-sha256",
        "-extfile", extCfg, "-extensions", "leaf_ext",
      ]);

      const chain = {
        rootPem: fs.readFileSync(rootCert, "utf8"),
        leafPrivateKeyPem: fs.readFileSync(leafKey, "utf8"),
        x5c: [
          new crypto.X509Certificate(fs.readFileSync(leafCert)).raw.toString("base64"),
          new crypto.X509Certificate(fs.readFileSync(rootCert)).raw.toString("base64"),
        ],
      };

      const historicalJws = signEs256Jws(
        {
          bundleId: CANDIDATE_IOS_BUNDLE_ID,
          productId: "com.talentbay.candidate.subscription.halfyearly",
          transactionId: "tx_hist_1",
          originalTransactionId: "orig_hist_1",
          signedDate: purchaseMs,
          purchaseDate: purchaseMs,
          expiresDate: activeExpiryMs,
        },
        chain
      );

      const tenDaysLater = new Date(purchaseMs + 10 * 24 * 60 * 60 * 1000);
      const restoreRes = await handleVerifyAppleSubscription({
        uid: "cand_restore_1",
        productId: "com.talentbay.candidate.subscription.halfyearly",
        transactionId: "tx_hist_1",
        verificationData: historicalJws,
        db,
        trustedRootPem: chain.rootPem,
        now: tenDaysLater,
      });

      assert.equal(restoreRes.verified, true);
      assert.equal(restoreRes.subscriptionActive, true);
      assert.equal(restoreRes.planId, "6_months");

      // Same JWS used as an ASSN v2 live webhook must STILL fail because webhooks require live cert validity
      assert.throws(
        () =>
          verifyAppleSignedJws(historicalJws, {
            trustedRootPem: chain.rootPem,
            now: tenDaysLater,
            allowHistoricalSigningTime: false,
          }),
        /expired or not yet valid/
      );
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  test("firestore.rules protects appleOriginalTransactionId and appleTransactionId and apple_iap binds APPLE_SHARED_SECRET", () => {
    const candidateRulesPath = path.resolve("C:/Projects/TalentBay-Candidate-main/firestore.rules");
    const rulesPath = fs.existsSync(candidateRulesPath)
      ? candidateRulesPath
      : path.join(__dirname, "../../firestore.rules");
    const rulesSrc = fs.readFileSync(rulesPath, "utf8");
    const candidatesSectionStart = rulesSrc.indexOf("match /candidates/{candidateId}");
    const candidatesSectionEnd = rulesSrc.indexOf("/* ================= Assessment Results");
    const candidatesRules = rulesSrc.slice(candidatesSectionStart, candidatesSectionEnd);
    assert.match(candidatesRules, /!\('appleSubscriptionId' in request\.resource\.data\)/);
    assert.match(candidatesRules, /!\('appleOriginalTransactionId' in request\.resource\.data\)/);
    assert.match(candidatesRules, /!\('appleTransactionId' in request\.resource\.data\)/);
    assert.match(candidatesRules, /'appleSubscriptionId',\s*'appleOriginalTransactionId',\s*'appleTransactionId'/);

    const appleIapSrc = fs.readFileSync(path.join(__dirname, "../src/apple_iap.ts"), "utf8");
    assert.match(appleIapSrc, /secrets:\s*\["APPLE_SHARED_SECRET"\]/);
  });
});
