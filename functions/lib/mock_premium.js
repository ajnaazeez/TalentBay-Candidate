"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.isMockPremiumAllowed = isMockPremiumAllowed;
exports.isMockPremiumActive = isMockPremiumActive;
exports.handleSetMockPremiumAccess = handleSetMockPremiumAccess;
const https_1 = require("firebase-functions/v2/https");
/**
 * Developer Mock Premium has been completely removed across the TalentBay ecosystem.
 * All functions permanently return false or reject.
 */
function isMockPremiumAllowed(_candidateData, _uid) {
    return false;
}
function isMockPremiumActive(_candidateData, _uid) {
    return false;
}
async function handleSetMockPremiumAccess(_request, _db) {
    throw new https_1.HttpsError("failed-precondition", "Developer Mock Premium has been completely removed across the TalentBay ecosystem.");
}
//# sourceMappingURL=mock_premium.js.map