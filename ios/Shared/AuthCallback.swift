import Foundation

enum AuthCallback: Equatable, Sendable {
    case recovery(token: String)
    case invitation(id: UUID, token: String, magicLink: Bool)
    case join(id: UUID)

    static func isAuthURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "ustwo" && url.host?.lowercased() == "auth-callback"
    }

    static func parse(_ url: URL) -> Self? {
        guard isAuthURL(url), url.fragment == nil, url.user == nil, url.password == nil, url.port == nil,
              url.path.isEmpty, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              Set(items.map(\.name)).count == items.count else { return nil }
        let values = Dictionary(uniqueKeysWithValues: items.compactMap { item in item.value.map { (item.name, $0) } })
        let token = values["token_hash"].flatMap { value in
            (25...256).contains(value.utf8.count) && value.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
            } ? value : nil
        }
        let id = values["invitation"].flatMap(UUID.init(uuidString:))
        switch values["flow"] {
        case "recovery" where items.count == 2:
            return token.map { .recovery(token: $0) }
        case "invite" where items.count == 4:
            guard let token, let id, let type = values["otp_type"], ["invite", "magiclink"].contains(type) else { return nil }
            return .invitation(id: id, token: token, magicLink: type == "magiclink")
        case "join" where items.count == 2:
            return id.map { .join(id: $0) }
        default:
            return nil
        }
    }
}

enum AuthInput {
    static func emailForLogin(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if value == "1" || value == "2" { return value + "@ustwo.app" }
        return isEmail(value) ? value : nil
    }

    static func isEmail(_ value: String) -> Bool {
        value.utf8.count <= 254 && value.range(of: #"^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$"#, options: .regularExpression) != nil
    }
}
