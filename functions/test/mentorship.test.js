const { test, describe } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const {
  buildMentorRequestId,
  buildMentorChatId,
  isMentorPairBlocked,
  isMentorSubscriptionActive,
  sanitizePublicMentorProfile,
  buildSafeCandidateDisplayName,
  sanitizeCandidateMentorshipProfile,
  validateRequestInitiation,
  validateRequestTransition,
  buildMentorRequestNotificationPayload,
} = require("../lib/mentorship.js");

describe("Mentorship Backend Logic & Security Unit Tests", () => {
  describe("Deterministic IDs", () => {
    test("builds matching request and chat IDs across Candidate and Recruiter apps", () => {
      const reqId = buildMentorRequestId("mentor_1", "cand_2");
      assert.equal(reqId, "req_m:mentor_1:c:cand_2");
      assert.equal(buildMentorChatId(reqId), "mchat_req_m:mentor_1:c:cand_2");
    });
  });

  describe("Mentor Subscription Eligibility Verification", () => {
    const now = new Date("2026-12-05T00:00:00.000Z");

    test("returns true ONLY when isSubscribed is true and expiry is in the future", () => {
      assert.equal(
        isMentorSubscriptionActive(
          { isSubscribed: true, subscriptionExpiry: "2026-12-20T00:00:00.000Z" },
          now
        ),
        true
      );
      assert.equal(
        isMentorSubscriptionActive(
          { isSubscribed: true, subscriptionExpiry: new Date("2027-01-01T00:00:00.000Z") },
          now
        ),
        true
      );
    });

    test("returns false for unsubscribed, missing expiry, or expired mentors", () => {
      assert.equal(isMentorSubscriptionActive(null, now), false);
      assert.equal(isMentorSubscriptionActive({ isSubscribed: false }, now), false);
      assert.equal(isMentorSubscriptionActive({ isSubscribed: true }, now), false);
      assert.equal(
        isMentorSubscriptionActive(
          { isSubscribed: true, subscriptionExpiry: "2026-12-01T00:00:00.000Z" },
          now
        ),
        false
      );
    });
  });

  describe("Privacy & Safe Public Projections", () => {
    test("sanitizePublicMentorProfile excludes email, phone, and billing fields", () => {
      const sanitized = sanitizePublicMentorProfile(
        "m_123",
        {
          fullName: "Anita Rao",
          jobTitle: "Staff Engineer",
          company: "TalentBay Labs",
          experienceYears: 12,
          expertiseAreas: ["System Design", "Flutter", "flutter"],
          languages: ["English", "Hindi"],
          bio: "Helping engineers scale.",
          avatarUrl: "https://cdn.example.com/a.jpg",
          isAvailable: true,
          email: "private@mentor.com",
          phoneNumber: "+919999999999",
          razorpayPaymentId: "pay_secret",
        },
        { isEligible: true }
      );

      assert.equal(sanitized.uid, "m_123");
      assert.equal(sanitized.fullName, "Anita Rao");
      assert.deepEqual(sanitized.expertiseAreas, ["System Design", "Flutter"]);
      assert.equal(sanitized.isEligible, true);
      assert.equal("email" in sanitized, false);
      assert.equal("phoneNumber" in sanitized, false);
      assert.equal("razorpayPaymentId" in sanitized, false);
    });

    test("sanitizeCandidateMentorshipProfile excludes email, phone, resume, and billing", () => {
      const safeName = buildSafeCandidateDisplayName({
        firstName: "Arjun",
        lastName: "Menon",
        email: "arjun@private.com",
      });
      assert.equal(safeName, "Arjun Menon");

      assert.equal(
        buildSafeCandidateDisplayName({ email: "only@email.com", displayName: "only@email.com" }),
        "TalentBay Candidate"
      );

      const projection = sanitizeCandidateMentorshipProfile("c_123", {
        firstName: "Arjun",
        lastName: "Menon",
        designation: "Backend Developer",
        email: "arjun@private.com",
        phoneNumber: "+919876543210",
        phoneDigits: "9876543210",
        resumeUrl: "https://storage/resume.pdf",
        latestGeneratedCv: { secret: true },
        isPremium: true,
        openToMentorship: true,
        mentorshipGoals: "Prepare for senior backend roles.",
        guidanceAreas: ["System Design", "Interview Prep"],
        skills: [{ name: "Node.js" }, { name: "TypeScript" }],
        workExperience: [{ companyName: "A" }],
        currentLocation: { city: "Bengaluru" },
      });

      assert.equal(projection.displayName, "Arjun Menon");
      assert.equal(projection.headline, "Backend Developer");
      assert.deepEqual(projection.skills, ["Node.js", "TypeScript"]);
      assert.equal(projection.experienceSummary, "1 role • Bengaluru");
      assert.equal(projection.openToMentorship, true);
      assert.equal("email" in projection, false);
      assert.equal("phoneNumber" in projection, false);
      assert.equal("resumeUrl" in projection, false);
      assert.equal("latestGeneratedCv" in projection, false);
    });

    test("opted-out candidate projection clears goals and guidanceAreas", () => {
      const projection = sanitizeCandidateMentorshipProfile(
        "c_123",
        { firstName: "Arjun" },
        { openToMentorship: false, mentorshipGoals: "Hidden", guidanceAreas: ["Interview Prep"] }
      );
      assert.equal(projection.openToMentorship, false);
      assert.equal(projection.mentorshipGoals, "");
      assert.deepEqual(projection.guidanceAreas, []);
    });
  });

  describe("Request Initiation & Transition Authorization", () => {
    test("rejects self-mentorship, impersonation, and duplicate pending/accepted requests", () => {
      assert.throws(
        () =>
          validateRequestInitiation({
            actorUid: "u1",
            mentorId: "u1",
            candidateId: "u1",
            initiatorRole: "candidate",
          }),
        /cannot send a mentorship request to yourself/
      );

      assert.throws(
        () =>
          validateRequestInitiation({
            actorUid: "attacker",
            mentorId: "m1",
            candidateId: "c1",
            initiatorRole: "candidate",
          }),
        /only send mentorship requests for themselves/
      );

      assert.throws(
        () =>
          validateRequestInitiation({
            actorUid: "c1",
            mentorId: "m1",
            candidateId: "c1",
            initiatorRole: "candidate",
            existingRequest: { status: "pending" },
          }),
        /already pending/
      );

      assert.throws(
        () =>
          validateRequestInitiation({
            actorUid: "c1",
            mentorId: "m1",
            candidateId: "c1",
            initiatorRole: "candidate",
            existingRequest: { status: "accepted" },
          }),
        /already been accepted/
      );

      // Re-opening after declined or cancelled is permitted
      assert.doesNotThrow(() =>
        validateRequestInitiation({
          actorUid: "c1",
          mentorId: "m1",
          candidateId: "c1",
          initiatorRole: "candidate",
          existingRequest: { status: "cancelled" },
        })
      );
    });

    test("candidate-initiated request can ONLY be accepted/declined by mentor, cancelled by candidate", () => {
      const candidateReq = {
        mentorId: "m1",
        candidateId: "c1",
        initiatedBy: "candidate",
        status: "pending",
      };

      // Candidate cannot self-accept
      assert.throws(
        () =>
          validateRequestTransition({
            actorUid: "c1",
            existingRequest: candidateReq,
            nextStatus: "accepted",
          }),
        /Only the recipient/
      );

      // Mentor cannot cancel a candidate's request (must decline instead)
      assert.throws(
        () =>
          validateRequestTransition({
            actorUid: "m1",
            existingRequest: candidateReq,
            nextStatus: "cancelled",
          }),
        /Only the sender/
      );

      assert.doesNotThrow(() =>
        validateRequestTransition({
          actorUid: "m1",
          existingRequest: candidateReq,
          nextStatus: "accepted",
        })
      );

      assert.doesNotThrow(() =>
        validateRequestTransition({
          actorUid: "c1",
          existingRequest: candidateReq,
          nextStatus: "cancelled",
        })
      );
    });

    test("mentor-initiated request preserves reverse authorization and blocks invalid transitions", () => {
      const mentorReq = {
        mentorId: "m1",
        candidateId: "c1",
        initiatedBy: "mentor",
        status: "pending",
      };

      assert.doesNotThrow(() =>
        validateRequestTransition({
          actorUid: "c1",
          existingRequest: mentorReq,
          nextStatus: "accepted",
        })
      );

      assert.doesNotThrow(() =>
        validateRequestTransition({
          actorUid: "m1",
          existingRequest: mentorReq,
          nextStatus: "cancelled",
        })
      );

      // Accepted requests cannot transition again
      assert.throws(
        () =>
          validateRequestTransition({
            actorUid: "c1",
            existingRequest: { ...mentorReq, status: "accepted" },
            nextStatus: "declined",
          }),
        /Cannot change mentorship request from 'accepted'/
      );
    });
  });

  describe("Notification Payloads", () => {
    test("emits correct mentor & candidate notification payloads across lifecycle", () => {
      const incomingToMentor = buildMentorRequestNotificationPayload({
        requestId: "req_m:m1:c:c1",
        beforeStatus: null,
        afterData: {
          mentorId: "m1",
          candidateId: "c1",
          initiatedBy: "candidate",
          status: "pending",
          candidateName: "Arjun Menon",
          mentorName: "Anita Rao",
        },
      });
      assert.equal(incomingToMentor.recipientRole, "mentor");
      assert.equal(incomingToMentor.recipientId, "m1");
      assert.equal(incomingToMentor.type, "mentorship_request");

      const acceptedToCandidate = buildMentorRequestNotificationPayload({
        requestId: "req_m:m1:c:c1",
        beforeStatus: "pending",
        afterData: {
          mentorId: "m1",
          candidateId: "c1",
          initiatedBy: "candidate",
          status: "accepted",
          candidateName: "Arjun Menon",
          mentorName: "Anita Rao",
        },
      });
      assert.equal(acceptedToCandidate.recipientRole, "candidate");
      assert.equal(acceptedToCandidate.recipientId, "c1");
      assert.equal(acceptedToCandidate.type, "mentorship_accepted");

      // No duplicate notification when status unchanged
      const noOp = buildMentorRequestNotificationPayload({
        requestId: "req_m:m1:c:c1",
        beforeStatus: "pending",
        afterData: {
          mentorId: "m1",
          candidateId: "c1",
          initiatedBy: "candidate",
          status: "pending",
        },
      });
      assert.equal(noOp, null);
    });
  });

  describe("Firestore Rules Structural Invariants", () => {
    test("firestore.rules protects approvedMentors, openToMentorship gate, and isolated /mentor_chats", () => {
      const candidateRulesPath = path.resolve(
        __dirname,
        "../../../TalentBay-Candidate-main/firestore.rules"
      );
      const fallbackPath = path.resolve(__dirname, "../../firestore.rules");
      const targetPath = fs.existsSync(candidateRulesPath) ? candidateRulesPath : fallbackPath;
      const rules = fs.readFileSync(targetPath, "utf8");
      assert.match(rules, /match \/candidate_mentorship_profiles\/\{candidateId\}/);
      assert.match(rules, /'approvedMentors'/);
      assert.match(rules, /isInitiatedByCandidate\(data\)/);
      assert.match(rules, /data\.status == 'accepted'/);
      assert.match(rules, /match \/mentor_chats\/\{chatId\}/);
      assert.match(rules, /isBlockedChatDoc/);
      assert.match(rules, /isMentorPairBlocked/);
      assert.match(rules, /isMentorChatBlockedDoc/);
      assert.match(rules, /'rejected'/);
    });
  });

  describe("Mentor Pair Block Detection", () => {
    test("detects blocked pairs via isBlocked flag or non-empty blockedBy array", () => {
      assert.equal(isMentorPairBlocked(null), false);
      assert.equal(isMentorPairBlocked({}), false);
      assert.equal(isMentorPairBlocked({ isBlocked: false, blockedBy: [] }), false);
      assert.equal(isMentorPairBlocked({ isBlocked: true, blockedBy: [] }), true);
      assert.equal(isMentorPairBlocked({ isBlocked: false, blockedBy: ["cand_1"] }), true);
    });
  });
});
