import Foundation

public enum LocationRevocationContract {
    public static func matchesAcknowledgement(
        pendingCoupleId: UUID?,
        pendingGrantVersion: Int64?,
        acknowledgedCoupleId: UUID,
        acknowledgedGrantVersion: Int64
    ) -> Bool {
        guard pendingCoupleId == acknowledgedCoupleId,
              let pendingGrantVersion else { return false }
        return acknowledgedGrantVersion >= pendingGrantVersion
    }
}
