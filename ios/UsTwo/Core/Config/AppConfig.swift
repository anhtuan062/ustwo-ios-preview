import Foundation

/// Runtime configuration read from Info.plist (populated via Core.xcconfig / Full.xcconfig + Secrets.xcconfig).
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
