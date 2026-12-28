import Foundation

public enum ProtectedMediaReadError: LocalizedError, Equatable {
    case missing
    case temporarilyUnavailable
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .missing:
            return "Tệp đã bị xóa khỏi thiết bị."
        case .temporarilyUnavailable:
            return "Tệp được bảo vệ cho đến khi thiết bị được mở khóa."
        case .unreadable(let detail):
            return "Không thể đọc tệp trên thiết bị: \(detail)"
        }
    }
}

/// Protected local media cache using FileProtectionType.complete.
/// One-time media is NEVER persisted here; recalled/logged-out caches are purged immediately (AC08/AC13).
public final class ProtectedMediaStore: @unchecked Sendable {
    private let rootDir: URL
    private let fileManager: FileManager

    public init(userNamespace: String = "active", fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.rootDir = appSupport.appendingPathComponent("UsTwoMedia/\(userNamespace)", isDirectory: true)
        try? fileManager.createDirectory(at: rootDir, withIntermediateDirectories: true)
    }

    public func writeProtectedData(_ data: Data, filename: String) throws -> URL {
        try fileManager.createDirectory(at: rootDir, withIntermediateDirectories: true)
        let target = rootDir.appendingPathComponent(filename)
        try data.write(to: target, options: [.atomic, .completeFileProtection])
        return target
    }

    public func readData(filename: String) -> Data? {
        let target = rootDir.appendingPathComponent(filename)
        return try? Data(contentsOf: target)
    }

    public func readProtectedData(filename: String) throws -> Data {
        let target = rootDir.appendingPathComponent(filename)
        guard fileManager.fileExists(atPath: target.path) else {
            throw ProtectedMediaReadError.missing
        }
        do {
            return try Data(contentsOf: target, options: [.mappedIfSafe])
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            throw ProtectedMediaReadError.temporarilyUnavailable
        } catch {
            throw ProtectedMediaReadError.unreadable(error.localizedDescription)
        }
    }

    public func fileURL(filename: String) -> URL? {
        let target = rootDir.appendingPathComponent(filename)
        return fileManager.fileExists(atPath: target.path) ? target : nil
    }

    public func remove(filename: String) {
        let target = rootDir.appendingPathComponent(filename)
        try? fileManager.removeItem(at: target)
    }

    public func purgeAll() {
        try? fileManager.removeItem(at: rootDir)
        try? fileManager.createDirectory(at: rootDir, withIntermediateDirectories: true)
    }
}
