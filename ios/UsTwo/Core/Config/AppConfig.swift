import Foundation

public enum ServerConfigValidationError: LocalizedError, Equatable {
    case invalidURL
    case insecureScheme
    case missingPublishableKey
    case secretKeyRejected

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Địa chỉ Project URL không hợp lệ (ví dụ: https://xxxxx.supabase.co)."
        case .insecureScheme:
            return "Project URL phải bắt đầu bằng https:// (chỉ cho phép http:// với 127.0.0.1 khi phát triển cục bộ)."
        case .missingPublishableKey:
            return "Vui lòng nhập Publishable / anon key của dự án Supabase."
        case .secretKeyRejected:
            return "Không được dùng Service Role / Secret key trong ứng dụng iPhone. Hãy dùng Publishable hoặc anon key."
        }
    }
}

/// Runtime configuration read from Info.plist (populated via Core.xcconfig / Full.xcconfig + Secrets.xcconfig)
/// with optional per-device Keychain override so users on SideStore can configure or switch servers without rebuilding IPA.
/// Never falls back to fake demo data in Release builds.
public struct AppConfig: Sendable {
    public let supabaseURL: URL?
    public let supabasePublishableKey: String
    public let buildFlavor: BuildFlavor
    public let appGroupIdentifier: String?
    public let apnsEnvironment: String
    public let widgetsEnabled: Bool
    public let apnsEnabled: Bool

    public var isConfigured: Bool {
        guard let url = supabaseURL else { return false }
        let key = supabasePublishableKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.contains("YOUR_"), !url.absoluteString.contains("YOUR-") else {
            return false
        }
        return true
    }

    /// Validates user-entered Supabase Project URL & Publishable/anon key (rejects service_role / sb_secret_ keys!).
    public static func validateRuntimeInput(urlString: String, publishableKey: String) throws -> (url: URL, key: String) {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let trimmedKey = publishableKey.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedURL.isEmpty, let url = URL(string: trimmedURL), let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty else {
            throw ServerConfigValidationError.invalidURL
        }
        let isLocalhost = host == "127.0.0.1" || host == "localhost"
        guard scheme == "https" || (scheme == "http" && isLocalhost) else {
            throw ServerConfigValidationError.insecureScheme
        }
        guard !trimmedKey.isEmpty, !trimmedKey.contains("YOUR_") else {
            throw ServerConfigValidationError.missingPublishableKey
        }
        // Reject Supabase secret / service_role keys pasted by mistake
        if trimmedKey.hasPrefix("sb_secret_") || jwtContainsServiceRole(trimmedKey) {
            throw ServerConfigValidationError.secretKeyRejected
        }
        return (url, trimmedKey)
    }

    private static func jwtContainsServiceRole(_ token: String) -> Bool {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return false }
        var base64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64.append("=") }
        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let role = json["role"] as? String else {
            return false
        }
        return role.lowercased() == "service_role"
    }

    /// Applies device-local Keychain server override if present, preserving build flavor & capabilities.
    public func applyingRuntimeOverride(from secureStore: SecureStoreProtocol) -> AppConfig {
        guard let rawURL = secureStore.getString(forKey: KeychainStore.Key.customSupabaseURL),
              let rawKey = secureStore.getString(forKey: KeychainStore.Key.customSupabasePublishableKey),
              let validated = try? Self.validateRuntimeInput(urlString: rawURL, publishableKey: rawKey) else {
            return self
        }
        return AppConfig(
            supabaseURL: validated.url,
            supabasePublishableKey: validated.key,
            buildFlavor: buildFlavor,
            appGroupIdentifier: appGroupIdentifier,
            apnsEnvironment: apnsEnvironment,
            widgetsEnabled: widgetsEnabled,
            apnsEnabled: apnsEnabled
        )
    }

    public static func hasRuntimeOverride(in secureStore: SecureStoreProtocol) -> Bool {
        guard let rawURL = secureStore.getString(forKey: KeychainStore.Key.customSupabaseURL),
              let rawKey = secureStore.getString(forKey: KeychainStore.Key.customSupabasePublishableKey) else {
            return false
        }
        return (try? validateRuntimeInput(urlString: rawURL, publishableKey: rawKey)) != nil
    }

    public static func fromBundle(_ bundle: Bundle = .main) -> AppConfig {
        let info = bundle.infoDictionary ?? [:]
        let rawURL = (info["USTWO_SUPABASE_URL"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let key = (info["USTWO_SUPABASE_PUBLISHABLE_KEY"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let flavorRaw = (info["USTWO_BUILD_FLAVOR"] as? String ?? "core").lowercased()
        let flavor: BuildFlavor = flavorRaw == "full" ? .full : .core
        let widgetsFlag = (info["USTWO_ENABLE_WIDGETS"] as? String ?? "NO").uppercased() == "YES"
        let apnsFlag = (info["USTWO_ENABLE_APNS"] as? String ?? "NO").uppercased() == "YES"
        let appGroupFlag = (info["USTWO_ENABLE_APP_GROUP"] as? String ?? "NO").uppercased() == "YES"
        let groupId = appGroupFlag ? (info["USTWO_APP_GROUP_ID"] as? String) : nil
        let apnsEnv = (info["USTWO_APNS_ENVIRONMENT"] as? String) ?? "development"

        return AppConfig(
            supabaseURL: URL(string: rawURL),
            supabasePublishableKey: key,
            buildFlavor: flavor,
            appGroupIdentifier: groupId,
            apnsEnvironment: apnsEnv,
            widgetsEnabled: flavor == .full && widgetsFlag,
            apnsEnabled: flavor == .full && apnsFlag
        )
    }
}
