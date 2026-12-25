import AVFoundation
import Foundation
import Observation
import UIKit
import UserNotifications

/// Notification & APNs token coordinator (T03):
/// - Requests permission only when user opts in (never forces at login).
/// - Registers APNs only in Full builds with valid entitlement; degrades gracefully in Core builds.
/// - Schedules local notifications for device-known events (wake alarm, anniversary milestone).
@MainActor
@Observable
public final class NotificationService: NSObject {
    public private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    public private(set) var apnsTokenHex: String?

    private let config: AppConfig
    private let gateway: BackendGatewayProtocol
    private let secureStore: SecureStoreProtocol

    public init(config: AppConfig, gateway: BackendGatewayProtocol, secureStore: SecureStoreProtocol) {
        self.config = config
        self.gateway = gateway
        self.secureStore = secureStore
        super.init()
        Task { await refreshStatus() }
    }

    public func refreshStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    public func requestAuthorization() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await refreshStatus()
        if granted && config.apnsEnabled {
            UIApplication.shared.registerForRemoteNotifications()
        }
        return granted
    }

    public func handleRegisteredDeviceToken(_ tokenData: Data) {
        let hex = tokenData.map { String(format: "%02x", $0) }.joined()
        self.apnsTokenHex = hex
        guard let sessionIdStr = secureStore.getString(forKey: KeychainStore.Key.deviceSessionId),
              let sessionId = UUID(uuidString: sessionIdStr) else { return }
        Task {
            try? await gateway.registerPushToken(
                deviceSessionId: sessionId,
                environment: config.apnsEnvironment,
                token: hex
            )
        }
    }

    public func scheduleLocalWakeReminder(at date: Date, note: String) async {
        let content = UNMutableNotificationContent()
        content.title = "Chào buổi sáng"
        content.body = note.isEmpty ? "Đến giờ thức dậy rồi!" : note
        content.sound = .default

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let req = UNNotificationRequest(identifier: "ustwo.wake.\(Int(date.timeIntervalSince1970))", content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(req)
    }
}

/// Voice note recorder/player & light tactile feedback helper (AVAudioSession).
@MainActor
@Observable
public final class VoiceAndHapticService: NSObject {
    public private(set) var isRecording = false
    public private(set) var recordedDuration: TimeInterval = 0
    public private(set) var recordedFileURL: URL?
    public private(set) var isPlaying = false
    public private(set) var micDenied = false

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?

    public func triggerSoftHaptic() {
        let generator = UIImpactFeedbackGenerator(style: .soft)
        generator.impactOccurred()
    }

    public func startRecording() async -> Bool {
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else {
            micDenied = true
            return false
        }
        micDenied = false

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 24000,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]
            recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder?.record(forDuration: 180)
            recordedFileURL = url
            recordedDuration = 0
            isRecording = true
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.recordedDuration = self?.recorder?.currentTime ?? 0
                }
            }
            return true
        } catch {
            return false
        }
    }

    public func stopRecording() {
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        isRecording = false
    }

    public func cancelRecording() {
        stopRecording()
        if let url = recordedFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        recordedFileURL = nil
        recordedDuration = 0
    }

    public func togglePreviewPlayback() {
        if isPlaying {
            player?.stop()
            isPlaying = false
            return
        }
        guard let url = recordedFileURL else { return }
        do {
            player = try AVAudioPlayer(contentsOf: url)
            player?.play()
            isPlaying = true
        } catch {
            isPlaying = false
        }
    }
}
