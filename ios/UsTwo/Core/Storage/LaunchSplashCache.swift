import Foundation
import UIKit

/// Lightweight non-sensitive identity metadata persisted locally so cold launch can
/// immediately render the Couple Avatar Splash and seed Frame 1 of the Home screen.
/// Automatically cleared on sign-out, session revocation, disconnect, or when App Lock is enabled.
public struct CachedSplashIdentity: Codable, Equatable, Sendable {
    public let coupleId: UUID
    public let coupleName: String
    public let selfName: String
    public let partnerName: String
    public let selfAvatarMediaId: UUID?
    public let partnerAvatarMediaId: UUID?
    public let coverMediaId: UUID?

    public init(
        coupleId: UUID,
        coupleName: String,
        selfName: String,
        partnerName: String,
        selfAvatarMediaId: UUID?,
        partnerAvatarMediaId: UUID?,
        coverMediaId: UUID?
    ) {
        self.coupleId = coupleId
        self.coupleName = coupleName
        self.selfName = selfName
        self.partnerName = partnerName
        self.selfAvatarMediaId = selfAvatarMediaId
        self.partnerAvatarMediaId = partnerAvatarMediaId
        self.coverMediaId = coverMediaId
    }
}

/// Disk-backed launch splash cache stored in `Application Support/UsTwoSplashCache`
/// (excluded from iCloud/iTunes backup, protected until first unlock).
public final class LaunchSplashCache: @unchecked Sendable {
    private let lock = NSLock()
    private let fileManager: FileManager
    private let rootDir: URL

    private enum Filename {
        static let metadata = "identity.json"
        static let selfAvatar = "self_avatar.jpg"
        static let partnerAvatar = "partner_avatar.jpg"
        static let cover = "couple_cover.jpg"
    }

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.rootDir = appSupport.appendingPathComponent("UsTwoSplashCache", isDirectory: true)
        ensureDirectoryExcludedFromBackup()
    }

    public func loadIdentity() -> CachedSplashIdentity? {
        lock.lock()
        defer { lock.unlock() }
        let url = rootDir.appendingPathComponent(Filename.metadata)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CachedSplashIdentity.self, from: data)
    }

    public func loadSelfAvatarData() -> Data? {
        readBinary(filename: Filename.selfAvatar)
    }

    public func loadPartnerAvatarData() -> Data? {
        readBinary(filename: Filename.partnerAvatar)
    }

    public func loadCoverData() -> Data? {
        readBinary(filename: Filename.cover)
    }

    public func save(
        coupleId: UUID,
        coupleName: String,
        selfName: String,
        partnerName: String,
        selfAvatarMediaId: UUID?,
        partnerAvatarMediaId: UUID?,
        coverMediaId: UUID?,
        selfAvatarData: Data?,
        partnerAvatarData: Data?,
        coverData: Data?
    ) {
        let downscaledSelf = selfAvatarData.flatMap { Self.downscaleJPEG($0, maxDimension: 320, quality: 0.84) }
        let downscaledPartner = partnerAvatarData.flatMap { Self.downscaleJPEG($0, maxDimension: 320, quality: 0.84) }
        let downscaledCover = coverData.flatMap { Self.downscaleJPEG($0, maxDimension: 1080, quality: 0.84) }

        let identity = CachedSplashIdentity(
            coupleId: coupleId,
            coupleName: coupleName,
            selfName: selfName,
            partnerName: partnerName,
            selfAvatarMediaId: downscaledSelf != nil ? selfAvatarMediaId : nil,
            partnerAvatarMediaId: downscaledPartner != nil ? partnerAvatarMediaId : nil,
            coverMediaId: downscaledCover != nil ? coverMediaId : nil
        )

        lock.lock()
        defer { lock.unlock() }
        ensureDirectoryExcludedFromBackupLocked()

        if let encoded = try? JSONEncoder().encode(identity) {
            writeBinaryLocked(encoded, filename: Filename.metadata)
        }
        syncBinaryLocked(downscaledSelf, filename: Filename.selfAvatar)
        syncBinaryLocked(downscaledPartner, filename: Filename.partnerAvatar)
        syncBinaryLocked(downscaledCover, filename: Filename.cover)
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        try? fileManager.removeItem(at: rootDir)
    }

    // MARK: - Private Helpers

    private func readBinary(filename: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        let url = rootDir.appendingPathComponent(filename)
        return try? Data(contentsOf: url)
    }

    private func syncBinaryLocked(_ data: Data?, filename: String) {
        if let data {
            writeBinaryLocked(data, filename: filename)
        } else {
            let url = rootDir.appendingPathComponent(filename)
            try? fileManager.removeItem(at: url)
        }
    }

    private func writeBinaryLocked(_ data: Data, filename: String) {
        let url = rootDir.appendingPathComponent(filename)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func ensureDirectoryExcludedFromBackup() {
        lock.lock()
        defer { lock.unlock() }
        ensureDirectoryExcludedFromBackupLocked()
    }

    private func ensureDirectoryExcludedFromBackupLocked() {
        var dirURL = rootDir
        try? fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dirURL.setResourceValues(values)
    }

    private static func downscaleJPEG(_ data: Data, maxDimension: CGFloat, quality: CGFloat) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let longest = max(size.width, size.height)
        if longest <= maxDimension, data.count <= 240_000 {
            return data
        }
        let scale = min(1.0, maxDimension / longest)
        let targetSize = CGSize(
            width: max(1, (size.width * scale).rounded()),
            height: max(1, (size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return rendered.jpegData(compressionQuality: quality) ?? data
    }
}
