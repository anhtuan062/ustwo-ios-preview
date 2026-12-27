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
    private let calendarReminderPrefix = "ustwo.cal."

    public init(config: AppConfig, gateway: BackendGatewayProtocol, secureStore: SecureStoreProtocol) {
        self.config = config
        self.gateway = gateway
        self.secureStore = secureStore
        super.init()
        UNUserNotificationCenter.current().delegate = self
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

    // MARK: - Calendar Note & Event Local Notifications

    /// Schedules local iOS reminders (15 min before + exact start time) for a calendar note/event.
    @discardableResult
    public func scheduleCalendarEventReminder(event: CalendarEventItem) async -> Bool {
        // Replace old pending reminders after a successful event update, even if the
        // user has since revoked notification permission.
        cancelCalendarEventReminder(eventId: event.id)
        await refreshStatus()
        if authorizationStatus == .notDetermined {
            let granted = await requestAuthorization()
            if !granted { return false }
        } else if authorizationStatus != .authorized && authorizationStatus != .provisional {
            return false
        }
        let center = UNUserNotificationCenter.current()
        var eventCalendar = Calendar(identifier: .gregorian)
        eventCalendar.timeZone = TimeZone(identifier: event.timeZoneIdentifier ?? "Asia/Ho_Chi_Minh") ?? .current
        let detailParts = [event.placeName, event.notes]
            .compactMap { raw -> String? in
                guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
                return trimmed
            }
        let bodySummary = detailParts.isEmpty ? "Đến ngày đặc biệt của hai bạn rồi." : detailParts.joined(separator: " · ")

        // Annual recurring anniversary reminder (09:00 every year on that month/day)
        if event.eventKind == "anniversary" {
            let md = eventCalendar.dateComponents([.month, .day], from: event.startsAt)
            var yearlyComps = DateComponents()
            yearlyComps.calendar = eventCalendar
            yearlyComps.timeZone = eventCalendar.timeZone
            yearlyComps.month = md.month
            yearlyComps.day = md.day
            yearlyComps.hour = 9
            yearlyComps.minute = 0

            let yearlyContent = UNMutableNotificationContent()
            yearlyContent.title = "Kỷ niệm: \(event.title)"
            yearlyContent.body = bodySummary
            yearlyContent.sound = .default

            let yearlyReq = UNNotificationRequest(
                identifier: "\(calendarReminderPrefix)\(event.id.uuidString).yearly",
                content: yearlyContent,
                trigger: UNCalendarNotificationTrigger(dateMatching: yearlyComps, repeats: true)
            )
            return (try? await center.add(yearlyReq)) != nil
        }

        let now = Date()
        guard event.startsAt > now.addingTimeInterval(5) else {
            return false
        }

        var scheduledCount = 0
        let eventBody = detailParts.isEmpty ? "Đến lịch chung của hai bạn rồi." : detailParts.joined(separator: " · ")

        let preDate = event.startsAt.addingTimeInterval(-15 * 60)
        if preDate > now.addingTimeInterval(30) {
            let preContent = UNMutableNotificationContent()
            preContent.title = "Sắp đến: \(event.title)"
            preContent.body = detailParts.isEmpty ? "Còn 15 phút nữa là đến giờ." : "Còn 15 phút · \(eventBody)"
            preContent.sound = .default
            var preComps = eventCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: preDate)
            preComps.calendar = eventCalendar
            preComps.timeZone = eventCalendar.timeZone
            let preReq = UNNotificationRequest(
                identifier: "\(calendarReminderPrefix)\(event.id.uuidString).pre15",
                content: preContent,
                trigger: UNCalendarNotificationTrigger(dateMatching: preComps, repeats: false)
            )
            if (try? await center.add(preReq)) != nil {
                scheduledCount += 1
            }
        }

        let atContent = UNMutableNotificationContent()
        atContent.title = event.title
        atContent.body = eventBody
        atContent.sound = .default
        var atComps = eventCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: event.startsAt)
        atComps.calendar = eventCalendar
        atComps.timeZone = eventCalendar.timeZone
        let atReq = UNNotificationRequest(
            identifier: "\(calendarReminderPrefix)\(event.id.uuidString).at",
            content: atContent,
            trigger: UNCalendarNotificationTrigger(dateMatching: atComps, repeats: false)
        )
        if (try? await center.add(atReq)) != nil {
            scheduledCount += 1
        }
        return scheduledCount > 0
    }

    public func cancelCalendarEventReminder(eventId: UUID) {
        let ids = [
            "\(calendarReminderPrefix)\(eventId.uuidString).pre15",
            "\(calendarReminderPrefix)\(eventId.uuidString).at",
            "\(calendarReminderPrefix)\(eventId.uuidString).yearly"
        ]
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Reconciles local reminders for all upcoming shared calendar events and annual anniversaries.
    public func syncCalendarEventReminders(_ events: [CalendarEventItem]) async {
        await refreshStatus()
        guard authorizationStatus == .authorized || authorizationStatus == .provisional else { return }

        let center = UNUserNotificationCenter.current()
        let now = Date()
        let upcoming = events
            .filter { $0.eventKind == "anniversary" || $0.startsAt > now.addingTimeInterval(5) }
            .sorted { $0.startsAt < $1.startsAt }
            .prefix(25)
        let activeIds = Set(upcoming.map { $0.id.uuidString })

        let pending = await center.pendingNotificationRequests()
        let staleIds = pending
            .map(\.identifier)
            .filter { id in
                guard id.hasPrefix(calendarReminderPrefix) else { return false }
                let trimmed = String(id.dropFirst(calendarReminderPrefix.count))
                let uuidPart = trimmed.split(separator: ".").first.map(String.init) ?? ""
                return !activeIds.contains(uuidPart)
            }
        if !staleIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: staleIds)
        }

        for ev in upcoming {
            _ = await scheduleCalendarEventReminder(event: ev)
        }
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

/// Voice note recorder + real inline message audio player with progress, duration, interruption & lock cleanup (B05 / U18).
@MainActor
@Observable
public final class VoiceAndHapticService: NSObject {
    public private(set) var isRecording = false
    public private(set) var isRecordingPaused = false
    public private(set) var recordedDuration: TimeInterval = 0
    public private(set) var recordedFileURL: URL?
    public private(set) var waveformSamples: [CGFloat] = []
    public private(set) var isPlaying = false
    public private(set) var playingMessageId: UUID?
    public private(set) var playbackProgress: Double = 0
    public private(set) var playbackDuration: TimeInterval = 0
    public private(set) var playbackError: String?
    public private(set) var micDenied = false
    public private(set) var cachedDurations: [UUID: TimeInterval] = [:]

    public static func audioDuration(for data: Data) -> TimeInterval? {
        guard !data.isEmpty, let player = try? AVAudioPlayer(data: data), player.duration > 0 else {
            return nil
        }
        return player.duration
    }

    public func cacheDuration(for messageId: UUID, data: Data) {
        if let dur = Self.audioDuration(for: data) {
            cachedDurations[messageId] = dur
        }
    }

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
            recorder?.isMeteringEnabled = true
            recorder?.record(forDuration: 180)
            recordedFileURL = url
            recordedDuration = 0
            waveformSamples = []
            isRecording = true
            isRecordingPaused = false
            recordTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let rec = self.recorder else { return }
                    if self.isRecordingPaused { return }
                    if rec.isRecording {
                        self.recordedDuration = rec.currentTime
                        rec.updateMeters()
                        let db = rec.averagePower(forChannel: 0)
                        // Map -55 dB .. -4 dB smoothly into 0.14 .. 1.0
                        let normalized = max(0.14, min(1.0, CGFloat((db + 55.0) / 51.0)))
                        self.waveformSamples.append(normalized)
                        if self.waveformSamples.count > 48 {
                            self.waveformSamples.removeFirst(self.waveformSamples.count - 48)
                        }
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

    public func togglePauseRecording() {
        guard isRecording, let rec = recorder else { return }
        if isRecordingPaused {
            rec.record()
            isRecordingPaused = false
        } else {
            rec.pause()
            isRecordingPaused = true
        }
    }

    public func stopRecording() {
        recordTimer?.invalidate()
        recordTimer = nil
        recorder?.stop()
        if let url = recordedFileURL,
           let p = try? AVAudioPlayer(contentsOf: url),
           p.duration > 0 {
            recordedDuration = p.duration
        }
        isRecording = false
        isRecordingPaused = false
    }

    public func cancelRecording() {
        stopRecording()
        if let url = recordedFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        recordedFileURL = nil
        recordedDuration = 0
        waveformSamples = []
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
            if let mid = messageId, audioPlayer.duration > 0 {
                cachedDurations[mid] = audioPlayer.duration
            }
            playbackProgress = 0
            isPlaying = true
            playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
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
