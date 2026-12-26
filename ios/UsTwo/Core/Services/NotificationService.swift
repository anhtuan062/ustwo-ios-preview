import AVFoundation
import Foundation
import Observation
import UIKit
import UserNotifications

/// Notification & APNs token coordinator (T03 / U41):
/// - Returns real scheduling outcome instead of silently swallowing errors with try?.
/// - Tracks pending wake reminder time & provides explicit cancel.
@MainActor
@Observable
public final class NotificationService: NSObject {
    public private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    public private(set) var apnsTokenHex: String?
    public private(set) var pendingWakeReminderDate: Date?

    private var config: AppConfig
    private let gateway: BackendGatewayProtocol
    private let secureStore: SecureStoreProtocol
    private let wakeReminderId = "ustwo.wake.reminder"

    public init(config: AppConfig, gateway: BackendGatewayProtocol, secureStore: SecureStoreProtocol) {
        self.config = config
        self.gateway = gateway
        self.secureStore = secureStore
        super.init()
        Task { await refreshStatus() }
    }

    public func updateConfig(_ newConfig: AppConfig) {
        self.config = newConfig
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

    /// Schedules local wake reminder ONLY when notification permission is granted and add() succeeds (U41).
    public func scheduleLocalWakeReminder(at date: Date, note: String) async -> Bool {
        await refreshStatus()
        if authorizationStatus == .notDetermined {
            let granted = await requestAuthorization()
            if !granted { return false }
        } else if authorizationStatus != .authorized && authorizationStatus != .provisional {
            return false
        }

        let content = UNMutableNotificationContent()
        content.title = "Chào buổi sáng"
        content.body = note.isEmpty ? "Đến giờ thức dậy rồi!" : note
        content.sound = .default

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let req = UNNotificationRequest(identifier: wakeReminderId, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(req)
            pendingWakeReminderDate = date
            return true
        } catch {
            return false
        }
    }

    public func cancelWakeReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [wakeReminderId])
        pendingWakeReminderDate = nil
    }
}

/// Voice note recorder + real inline message audio player with progress, duration, interruption & lock cleanup (B05 / U18).
@MainActor
@Observable
public final class VoiceAndHapticService: NSObject {
    public private(set) var isRecording = false
    public private(set) var recordedDuration: TimeInterval = 0
    public private(set) var recordedFileURL: URL?
    public private(set) var isPlaying = false
    public private(set) var playingMessageId: UUID?
    public private(set) var playbackProgress: Double = 0
    public private(set) var playbackDuration: TimeInterval = 0
    public private(set) var playbackError: String?
    public private(set) var micDenied = false

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var recordTimer: Timer?
    private var playbackTimer: Timer?

    public func triggerSoftHaptic() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    public func startRecording() async -> Bool {
        stopAllPlayback()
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
            recordTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let rec = self.recorder else { return }
                    if rec.isRecording {
                        self.recordedDuration = rec.currentTime
                    } else if self.isRecording {
                        self.stopRecording()
                    }
                }
            }
            return true
        } catch {
            return false
        }
    }

    public func stopRecording() {
        recordTimer?.invalidate()
        recordTimer = nil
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
        if isPlaying && playingMessageId == nil {
            stopAllPlayback()
            return
        }
        guard let url = recordedFileURL, let data = try? Data(contentsOf: url) else { return }
        playAudioData(data, messageId: nil)
    }

    public func toggleMessagePlayback(messageId: UUID, data: Data) {
        if isPlaying && playingMessageId == messageId {
            stopAllPlayback()
            return
        }
        playAudioData(data, messageId: messageId)
    }

    public func playAudioData(_ data: Data, messageId: UUID?) {
        stopAllPlayback()
        playbackError = nil
        do {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default)
            try? session.setActive(true)
            let audioPlayer = try AVAudioPlayer(data: data)
            audioPlayer.prepareToPlay()
            guard audioPlayer.play() else {
                playbackError = "Không thể phát đoạn thoại này."
                return
            }
            player = audioPlayer
            playingMessageId = messageId
            playbackDuration = max(audioPlayer.duration, 0.5)
            playbackProgress = 0
            isPlaying = true
            playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let p = self.player else { return }
                    if p.isPlaying {
                        self.playbackDuration = max(p.duration, 0.5)
                        self.playbackProgress = min(1.0, p.currentTime / self.playbackDuration)
                    } else {
                        self.stopAllPlayback()
                    }
                }
            }
        } catch {
            playbackError = "Tệp âm thanh không hợp lệ hoặc bị gián đoạn."
            stopAllPlayback()
        }
    }

    public func stopAllPlayback() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        player?.stop()
        player = nil
        isPlaying = false
        playingMessageId = nil
        playbackProgress = 0
    }
}
