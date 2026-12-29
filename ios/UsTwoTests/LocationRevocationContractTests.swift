import XCTest
@testable import UsTwo

final class LocationRevocationContractTests: XCTestCase {
    func testAcknowledgementClearsOnlyTheMatchingCoupleAndGrantVersion() {
        let coupleId = UUID()
        let otherCoupleId = UUID()

        XCTAssertTrue(LocationRevocationContract.matchesAcknowledgement(
            pendingCoupleId: coupleId,
            pendingGrantVersion: 7,
            acknowledgedCoupleId: coupleId,
            acknowledgedGrantVersion: 7
        ))
        XCTAssertTrue(LocationRevocationContract.matchesAcknowledgement(
            pendingCoupleId: coupleId,
            pendingGrantVersion: 7,
            acknowledgedCoupleId: coupleId,
            acknowledgedGrantVersion: 8
        ))
        XCTAssertFalse(LocationRevocationContract.matchesAcknowledgement(
            pendingCoupleId: coupleId,
            pendingGrantVersion: 7,
            acknowledgedCoupleId: otherCoupleId,
            acknowledgedGrantVersion: 8
        ))
        XCTAssertFalse(LocationRevocationContract.matchesAcknowledgement(
            pendingCoupleId: coupleId,
            pendingGrantVersion: 7,
            acknowledgedCoupleId: coupleId,
            acknowledgedGrantVersion: 6
        ))
        XCTAssertFalse(LocationRevocationContract.matchesAcknowledgement(
            pendingCoupleId: coupleId,
            pendingGrantVersion: nil,
            acknowledgedCoupleId: coupleId,
            acknowledgedGrantVersion: 7
        ))
    }
}
