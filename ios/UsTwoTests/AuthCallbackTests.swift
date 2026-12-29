import Foundation
import XCTest
@testable import UsTwo

final class AuthCallbackTests: XCTestCase {
    func testRecoveryInvitationAndExistingAccountCallbacks() {
        let token = String(repeating: "a", count: 40)
        let invitation = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")!

        XCTAssertEqual(
            AuthCallback.parse(URL(string: "ustwo://auth-callback?flow=recovery&token_hash=\(token)")!),
            .recovery(token: token)
        )
        XCTAssertEqual(
            AuthCallback.parse(URL(string: "ustwo://auth-callback?flow=invite&invitation=\(invitation)&otp_type=invite&token_hash=\(token)")!),
            .invitation(id: invitation, token: token, magicLink: false)
        )
        XCTAssertEqual(
            AuthCallback.parse(URL(string: "ustwo://auth-callback?flow=join&invitation=\(invitation)")!),
            .join(id: invitation)
        )
        XCTAssertNil(AuthCallback.parse(URL(string: "https://auth-callback?flow=recovery&token_hash=\(token)")!))
        XCTAssertNil(AuthCallback.parse(URL(string: "ustwo://auth-callback?flow=recovery&token_hash=\(token)&extra=x")!))
        XCTAssertNil(AuthCallback.parse(URL(string: "ustwo://auth-callback?flow=invite&invitation=\(invitation)&otp_type=magiclink&token_hash=\(token)&extra=x")!))
        XCTAssertNil(AuthCallback.parse(URL(string: "ustwo://auth-callback?flow=join&invitation=\(invitation)#fragment")!))
        XCTAssertNil(AuthCallback.parse(URL(string: "ustwo://auth-callback?flow=recovery&flow=join")!))
    }

    func testLegacyNumericAliasesRequireExactInputAndValidEmail() {
        XCTAssertEqual(AuthInput.emailForLogin("1"), "1@ustwo.app")
        XCTAssertEqual(AuthInput.emailForLogin("2"), "2@ustwo.app")
        XCTAssertEqual(AuthInput.emailForLogin(" person@example.test "), "person@example.test")
        XCTAssertNil(AuthInput.emailForLogin("3"))
        XCTAssertNil(AuthInput.emailForLogin("person@"))
    }
}
