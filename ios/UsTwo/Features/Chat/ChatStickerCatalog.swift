import Foundation

public struct ChatStickerDescriptor: Identifiable, Equatable, Sendable {
    public let key: String
    public let title: String
    public let assetName: String

    public var id: String { key }

    public init(key: String, title: String, assetName: String) {
        self.key = key
        self.title = title
        self.assetName = assetName
    }
}

/// The only source of sticker keys and artwork names used by the Chat client.
/// Server data may select one of these stable keys, but never supplies an asset name.
public enum ChatStickerCatalog {
    public static let all: [ChatStickerDescriptor] = [
        .init(key: "hug_bear", title: "Ôm một cái", assetName: "hug_bear"),
        .init(key: "miss_cloud", title: "Nhớ nhiều", assetName: "miss_cloud"),
        .init(key: "coffee_date", title: "Đi cà phê nha", assetName: "coffee_date"),
        .init(key: "sleep_moon", title: "Ngủ ngon nhé", assetName: "sleep_moon"),
        .init(key: "cheer_star", title: "Cố lên", assetName: "cheer_star"),
        .init(key: "sorry_flower", title: "Làm hòa nhé", assetName: "sorry_flower")
    ]

    private static let byKey = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })

    public static func sticker(forKey key: String?) -> ChatStickerDescriptor? {
        guard let key else { return nil }
        return byKey[key]
    }

    public static var keys: [String] { all.map(\.key) }
}
