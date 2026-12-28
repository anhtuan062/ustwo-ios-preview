import Foundation

/// Pure session rules shared by the Chat media composer and its regression tests.
enum ChatMediaDraftPolicy {
    static let maximumCaptionUnicodeScalars = 4_000

    static func isCaptionWithinLimit(_ caption: String) -> Bool {
        caption.unicodeScalars.count <= maximumCaptionUnicodeScalars
    }

    static func keepsOneTimePrivacy(isVideo: Bool, replacingExistingMedia: Bool, previousValue: Bool) -> Bool {
        !isVideo && replacingExistingMedia && previousValue
    }

    static func isDirty(caption: String, oneTime: Bool, videoRangeChanged: Bool) -> Bool {
        !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || oneTime || videoRangeChanged
    }

    static func mayCommit(
        requestId: UUID,
        currentRequestId: UUID,
        coupleId: UUID,
        currentCoupleId: UUID?,
        senderId: UUID,
        currentSenderId: UUID?
    ) -> Bool {
        requestId == currentRequestId && coupleId == currentCoupleId && senderId == currentSenderId
    }
}
