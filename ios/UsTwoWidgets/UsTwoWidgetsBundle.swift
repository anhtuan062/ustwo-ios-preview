import AppIntents
import SwiftUI
import UIKit
import WidgetKit

@available(iOS 17.0, *)
struct UsTwoWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Cấu hình Widget UsTwo"
    static let description = IntentDescription("Máy chủ UsTwo và trường được hiển thị trên tiện ích này.")

    @Parameter(title: "Địa chỉ máy chủ (HTTPS)") var serverURL: String?
    @Parameter(title: "Hiện chú thích", default: true) var showsCaption: Bool
    @Parameter(title: "Hiện vị trí", default: true) var showsLocation: Bool
    @Parameter(title: "Hiện khoảng cách", default: true) var showsDistance: Bool

    var endpoint: URL? {
        if let serverURL, !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return WidgetContract.endpoint(serverURL)
        }
        return WidgetContract.endpoint(Bundle.main.object(forInfoDictionaryKey: "USTWO_SUPABASE_URL") as? String)
    }

    var visibility: WidgetVisibility {
        WidgetVisibility(caption: showsCaption, location: showsLocation, distance: showsDistance)
    }
}

struct RefreshUsTwoWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "Làm mới Widget"
    static let openAppWhenRun = false
    @Parameter(title: "Máy chủ Widget") var endpoint: String?

    init() {}
    init(endpoint: URL?) { self.endpoint = endpoint?.absoluteString }

    func perform() async throws -> some IntentResult {
        if await WidgetHTTPSClient.shared.requestReload(WidgetContract.endpoint(endpoint)) {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetContract.kind)
        }
        return .result()
    }
}

struct StartWidgetPairingIntent: AppIntent {
    static let title: LocalizedStringResource = "Tạo mã ghép Widget"
    static let openAppWhenRun = false
    @Parameter(title: "Máy chủ Widget") var endpoint: String?
    @Parameter(title: "Tạo lại mã đang chờ", default: false) var replace: Bool

    init() {}
    init(endpoint: URL?, replace: Bool = false) {
        self.endpoint = endpoint?.absoluteString
        self.replace = replace
    }

    func perform() async throws -> some IntentResult {
        if await WidgetHTTPSClient.shared.start(WidgetContract.endpoint(endpoint), replace: replace) {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetContract.kind)
        }
        return .result()
    }
}

struct UsTwoWidgetEntry: TimelineEntry {
    let date: Date
    let endpoint: URL?
    let state: State

    enum State {
        case gallery
        case needsServer
        case unpaired(expired: Bool)
        case pending(code: String)
        case content(WidgetPresentation, UIImage?)
        case empty
        case unavailable
        case waiting
    }

    var url: URL {
        switch state {
        case .gallery, .empty: return UsTwoDeepLink.home.url
        case .needsServer, .unpaired, .unavailable, .waiting: return UsTwoDeepLink.widgetSettings.url
        case .pending(let code): return UsTwoDeepLink.pair(purpose: "widgetkit", code: code).url
        case .content(let content, _): return content.momentID.map { UsTwoDeepLink.moment(id: $0).url } ?? UsTwoDeepLink.home.url
        }
    }
}

@available(iOS 17.0, *)
struct UsTwoAppIntentProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> UsTwoWidgetEntry {
        UsTwoWidgetEntry(date: Date(), endpoint: nil, state: .gallery)
    }

    func snapshot(for configuration: UsTwoWidgetConfigIntent, in context: Context) async -> UsTwoWidgetEntry {
        placeholder(in: context)
    }

    func timeline(for configuration: UsTwoWidgetConfigIntent, in context: Context) async -> Timeline<UsTwoWidgetEntry> {
        let endpoint = configuration.endpoint
        let outcome = await WidgetHTTPSClient.shared.load(endpoint)
        let now = Date()
        var refresh = now.addingTimeInterval(20 * 60)
        var entries: [UsTwoWidgetEntry] = []
        func append(_ state: UsTwoWidgetEntry.State, at date: Date? = nil) {
            entries.append(UsTwoWidgetEntry(date: date ?? now, endpoint: endpoint, state: state))
        }

        switch outcome {
        case .needsServer: append(.needsServer)
        case .unpaired(let expired): append(.unpaired(expired: expired))
        case .pending(let code, let until):
            if until > now {
                append(.pending(code: code))
                append(.unpaired(expired: true), at: until)
                refresh = min(refresh, until)
            } else {
                append(.unpaired(expired: true))
            }
        case .empty: append(.empty)
        case .unavailable: append(.unavailable)
        case .waiting(let until):
            append(.waiting)
            append(.unavailable, at: max(until, now.addingTimeInterval(1)))
            refresh = max(until, now.addingTimeInterval(1))
        case .content(let metadata, let image):
            let dates = [now] + Set(metadata.transitions.filter { $0 > now }).sorted()
            for date in dates {
                if let grantExpiry = metadata.grant_expires_at, date >= grantExpiry {
                    append(.unpaired(expired: true), at: date)
                } else if let item = metadata.presentation(at: date, visibility: configuration.visibility) {
                    append(.content(item, image), at: date)
                } else {
                    append(.empty, at: date)
                }
            }
            if let transition = dates.dropFirst().first { refresh = min(refresh, transition) }
        }
        switch outcome {
        case .needsServer, .unpaired: return Timeline(entries: entries, policy: .never)
        default: return Timeline(entries: entries, policy: .after(refresh))
        }
    }
}

@available(iOS 17.0, *)
struct MomentPhotoWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetContract.kind, intent: UsTwoWidgetConfigIntent.self, provider: UsTwoAppIntentProvider()) { entry in
            UnifiedUsTwoWidgetView(entry: entry)
        }
        .configurationDisplayName("UsTwo")
        .description("Khoảnh khắc mới nhất của người ấy trên Màn hình chính.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct UsTwoLegacyProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsTwoWidgetEntry {
        UsTwoWidgetEntry(date: Date(), endpoint: nil, state: .gallery)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsTwoWidgetEntry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsTwoWidgetEntry>) -> Void) {
        Task {
            let endpoint = WidgetContract.endpoint(Bundle.main.object(forInfoDictionaryKey: "USTWO_SUPABASE_URL") as? String)
            let outcome = await WidgetHTTPSClient.shared.load(endpoint)
            let now = Date()
            let visibility = WidgetVisibility(caption: true, location: true, distance: true)
            var refresh = now.addingTimeInterval(20 * 60)
            var entries: [UsTwoWidgetEntry] = []
            func append(_ state: UsTwoWidgetEntry.State, at date: Date? = nil) {
                entries.append(UsTwoWidgetEntry(date: date ?? now, endpoint: endpoint, state: state))
            }

            switch outcome {
            case .needsServer: append(.needsServer)
            case .unpaired(let expired): append(.unpaired(expired: expired))
            case .pending(let code, let until):
                if until > now {
                    append(.pending(code: code))
                    append(.unpaired(expired: true), at: until)
                    refresh = min(refresh, until)
                } else {
                    append(.unpaired(expired: true))
                }
            case .empty: append(.empty)
            case .unavailable: append(.unavailable)
            case .waiting(let until):
                append(.waiting)
                append(.unavailable, at: max(until, now.addingTimeInterval(1)))
                refresh = max(until, now.addingTimeInterval(1))
            case .content(let metadata, let image):
                let dates = [now] + Set(metadata.transitions.filter { $0 > now }).sorted()
                for date in dates {
                    if let grantExpiry = metadata.grant_expires_at, date >= grantExpiry {
                        append(.unpaired(expired: true), at: date)
                    } else if let item = metadata.presentation(at: date, visibility: visibility) {
                        append(.content(item, image), at: date)
                    } else {
                        append(.empty, at: date)
                    }
                }
                if let transition = dates.dropFirst().first { refresh = min(refresh, transition) }
            }
            switch outcome {
            case .needsServer, .unpaired:
                completion(Timeline(entries: entries, policy: .never))
            default:
                completion(Timeline(entries: entries, policy: .after(refresh)))
            }
        }
    }
}

struct LegacyMomentPhotoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetContract.kind, provider: UsTwoLegacyProvider()) { entry in
            UnifiedUsTwoWidgetView(entry: entry)
        }
        .configurationDisplayName("UsTwo")
        .description("Khoảnh khắc mới nhất của người ấy trên Màn hình chính.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@available(iOS 17.0, *)
struct UsTwoWidgetsBundle17: WidgetBundle {
    var body: some Widget {
        MomentPhotoWidget()
    }
}

struct UsTwoWidgetsBundle16: WidgetBundle {
    var body: some Widget {
        LegacyMomentPhotoWidget()
    }
}

@main
enum UsTwoWidgetsEntryPoint {
    static func main() {
        if #available(iOS 17.0, *) {
            UsTwoWidgetsBundle17.main()
        } else {
            UsTwoWidgetsBundle16.main()
        }
    }
}
