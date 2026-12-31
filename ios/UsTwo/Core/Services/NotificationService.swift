import AVFoundation
import Combine
import Foundation
import UIKit
import UserNotifications

/// Notification & APNs token coordinator (T03 / U41):
/// - Returns real scheduling outcome instead of silently swallowing errors with try?.
/// - Tracks pending wake reminder time & provides explicit cancel.
@MainActor
public final class NotificationService: NSObject, ObservableObject {
    @Published public private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published public private(set) var apnsTokenHex: String?
    @Published public private(set) var pendingWakeReminderDate: Date?

    private var config: AppConfig
    private let gateway: BackendGatewayProtocol
    private let secureStore: SecureStoreProtocol
    private let wakeReminderId = "ustwo.wake.reminder"
    private let calendarReminderPrefix = "ustwo.cal."
    private var calendarScope: String?
    @Published private var localReminderChoice = true
    private var scheduleRevision: UInt64 = 0
    var onOpenLink: ((URL) -> Void)?

    var canScheduleLocalReminders: Bool {
        authorizationStatus == .authorized || authorizationStatus == .provisional || authorizationStatus == .ephemeral
    }

    var localRemindersEnabled: Bool { localReminderChoice }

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
        if (authorizationStatus == .authorized || authorizationStatus == .provisional) && config.apnsEnabled {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    public func requestAuthorization() async -> Bool {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await refreshStatus()
        if granted && config.apnsEnabled {
            UIApplication.shared.registerForRemoteNotifications()
        }
        return granted
    }

    public func reregisterCachedPushTokenIfNeeded() {
        if (authorizationStatus == .authorized || authorizationStatus == .provisional) && config.apnsEnabled {
            UIApplication.shared.registerForRemoteNotifications()
        }
        guard let hex = apnsTokenHex,
              let sessionIdStr = secureStore.getString(forKey: KeychainStore.Key.deviceSessionId),
              let sessionId = UUID(uuidString: sessionIdStr) else { return }
        Task {
            try? await gateway.registerPushToken(
                deviceSessionId: sessionId,
                environment: config.apnsEnvironment,
                token: hex
            )
        }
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

    // MARK: - Calendar reminders

    func configureCalendar(user: UUID, couple: UUID, version: Int) {
        let scope = "\(user.uuidString).\(couple.uuidString).\(version)"
        if calendarScope != scope { scheduleRevision &+= 1 }
        calendarScope = scope
        localReminderChoice = (UserDefaults.standard.object(forKey: "ustwo.local-reminders.\(user.uuidString)") as? Bool) ?? true
    }

    func setLocalRemindersEnabled(_ enabled: Bool) {
        localReminderChoice = enabled
        if let user = secureStore.getString(forKey: KeychainStore.Key.userId) {
            UserDefaults.standard.set(enabled, forKey: "ustwo.local-reminders.\(user.uppercased())")
        }
        if !enabled { cancelAllCalendarReminders() }
    }

    @discardableResult
    public func scheduleCalendarEventReminder(event: CalendarEventItem) async -> Bool {
        await reconcileCalendar([event], replaceAll: false)
    }

    public func syncCalendarEventReminders(_ events: [CalendarEventItem]) async {
        _ = await reconcileCalendar(events, replaceAll: true)
    }

    private func reconcileCalendar(_ events: [CalendarEventItem], replaceAll: Bool) async -> Bool {
        scheduleRevision &+= 1
        let revision = scheduleRevision
        await refreshStatus()
        guard revision == scheduleRevision, let scope = calendarScope else { return false }
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        guard revision == scheduleRevision else { return false }
        let managed = pending.filter { request in
            request.identifier.hasPrefix(calendarReminderPrefix) && (replaceAll || events.contains {
                request.identifier.contains("." + $0.id.uuidString + ".")
            })
        }
        guard canScheduleLocalReminders, localRemindersEnabled else {
            center.removePendingNotificationRequests(withIdentifiers: managed.map(\.identifier))
            return false
        }
        let planned = events.filter { $0.rsvpStatus != "declined" }.flatMap { event in
            CalendarReminderDates.upcoming(start: event.startsAt, kind: event.eventKind,
                timezone: event.timeZoneIdentifier, now: Date()).map { (event, $0) }
        }.sorted { $0.1.date < $1.1.date }.prefix(50)
        var wanted: Set<String> = []
        let known = Dictionary(uniqueKeysWithValues: managed.map { ($0.identifier, $0) })
        var successful = false
        for (event, occurrence) in planned {
            guard revision == scheduleRevision else { return false }
            let id = "\(calendarReminderPrefix)\(scope).\(event.id.uuidString).\(Int(occurrence.date.timeIntervalSince1970)).\(occurrence.kind)"
            guard wanted.insert(id).inserted else { continue }
            let title = occurrence.kind == "pre15" ? "Sắp đến: \(event.title)" : event.title
            let body = occurrence.kind == "pre15" ? "Còn 15 phút đến lịch của hai bạn." : "Mở UsTwo để xem lịch."
            if let existing = known[id], existing.content.title == title, existing.content.body == body {
                successful = true
                continue
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let eventId = event.eventKind == "birthday" ? nil : event.id
            content.userInfo = ["deep_link": UsTwoDeepLink.calendar(eventId: eventId).url.absoluteString]
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: occurrence.date)
            parts.timeZone = calendar.timeZone
            let request = UNNotificationRequest(identifier: id, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            do {
                try await center.add(request)
                guard revision == scheduleRevision else {
                    if calendarScope != scope || !localRemindersEnabled {
                        center.removePendingNotificationRequests(withIdentifiers: [id])
                    }
                    return false
                }
                successful = true
            } catch { /* leave the prior matching ID intact for a later reconciliation */ }
        }
        if revision == scheduleRevision {
            center.removePendingNotificationRequests(withIdentifiers: managed.map(\.identifier).filter { !wanted.contains($0) })
        }
        return successful
    }

    public func cancelCalendarEventReminder(eventId: UUID) {
        scheduleRevision &+= 1
        let needle = "." + eventId.uuidString + "."
        let prefix = calendarReminderPrefix
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            center.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier).filter {
                $0.hasPrefix(prefix) && $0.contains(needle)
            })
        }
    }

    public func cancelAllCalendarReminders() {
        scheduleRevision &+= 1
        let prefix = calendarReminderPrefix
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            center.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier).filter { $0.hasPrefix(prefix) })
        }
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let raw = response.notification.request.content.userInfo["deep_link"] as? String,
              let url = URL(string: raw), let route = UsTwoDeepLink.parse(url) else { return }
        switch route {
        case .chat, .moment, .notificationMoment, .letter, .map, .calendar, .dailyQuestion, .fun, .home:
            await MainActor.run { onOpenLink?(url) }
        default: break
        }
    }

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

/// Voice note recorder + real inline message audio player with progress, duration, interruption & lock cleanup (B05 / U18).
@MainActor
public final class VoiceAndHapticService: NSObject, ObservableObject {
    @Published public private(set) var draftState: VoiceDraftState = .idle
    @Published public private(set) var recordedDuration: TimeInterval = 0
    @Published public private(set) var recordedFileURL: URL?
    @Published public private(set) var waveformSamples: [CGFloat] = []
    @Published public private(set) var isPlaying = false
    @Published public private(set) var playingMessageId: UUID?
    @Published public private(set) var playbackProgress: Double = 0
    @Published public private(set) var playbackDuration: TimeInterval = 0
    @Published public private(set) var previewPlaybackPosition: TimeInterval = 0
    @Published public private(set) var playbackError: String?
    @Published public private(set) var recordingError: String?
    @Published public private(set) var micDenied = false
    @Published public private(set) var cachedDurations: [UUID: TimeInterval] = [:]
    @Published public private(set) var isPreviewScrubbing = false

    public var isRecording: Bool { draftState == .recording }
    public var isRecordingPaused: Bool { draftState == .recordingPaused }
    public var isRequestingPermission: Bool { draftState == .requestingPermission }
    public var isFinalizingRecording: Bool { draftState == .finalizing }
    public var isPreviewPlaying: Bool { draftState == .previewPlaying }
    public var previewDuration: TimeInterval { recordedDuration }
    public var hasRecordingSession: Bool {
        switch draftState {
        case .requestingPermission, .recording, .recordingPaused, .finalizing:
            return true
        case .idle, .previewReady, .previewPlaying, .previewPaused, .saving, .queued, .failed:
            return false
        }
    }

    public static func audioDuration(for data: Data) -> TimeInterval? {
        guard !data.isEmpty, let player = try? AVAudioPlayer(data: data), player.duration > 0 else {
            return nil
        }
        return player.duration
    }

    public static func audioDuration(for url: URL) async -> TimeInterval? {
        do {
            let asset = AVURLAsset(url: url)
            let loadedDuration = try await asset.load(.duration)
            let duration = loadedDuration.seconds
            guard duration.isFinite, duration > 0 else { return nil }
            return duration
        } catch {
            return nil
        }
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
    private var pendingPermissionToken: UUID?
    private var activeRecordingSessionId: UUID?
    private var finalizationTask: Task<Bool, Never>?
    private var playbackSessionId: UUID?
    private var wasPlayingBeforeScrub = false
    private var fallbackDraftDuration: TimeInterval = 0
    private var fallbackDraftWaveform: [CGFloat] = []
    private var audioObserverTokens: [NSObjectProtocol] = []

    public override init() {
        super.init()
        installAudioSessionObservers()
    }

    public func triggerSoftHaptic() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    public func startRecording() async -> Bool {
        guard !hasRecordingSession else { return false }
        stopAllPlayback()
        recordingError = nil
        micDenied = false
        let permissionToken = UUID()
        pendingPermissionToken = permissionToken
        draftState = .requestingPermission

        let granted: Bool = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            if #available(iOS 17.0, *) {
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            } else {
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        }
        guard pendingPermissionToken == permissionToken else { return false }
        pendingPermissionToken = nil
        guard granted else {
            micDenied = true
            draftState = recordedFileURL == nil ? .idle : .previewReady
            return false
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo-voice-\(UUID().uuidString.lowercased()).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 24000,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]
            let newRecorder = try AVAudioRecorder(url: url, settings: settings)
            newRecorder.isMeteringEnabled = true
            guard newRecorder.record(forDuration: VoiceRecordingPolicy.maximumDuration) else {
                try? FileManager.default.removeItem(at: url)
                throw VoiceRecordingError.couldNotStart
            }
            recorder = newRecorder
            activeRecordingURL = url
            activeRecordingSessionId = UUID()
            fallbackDraftDuration = recordedDuration
            fallbackDraftWaveform = waveformSamples
            waveformSamples = []
            recordedDuration = 0
            draftState = .recording
            if let sessionId = activeRecordingSessionId { startRecordingMeterTimer(sessionId: sessionId) }
            return true
        } catch {
            recordingError = error.localizedDescription
            recordedDuration = fallbackDraftDuration
            waveformSamples = fallbackDraftWaveform
            draftState = recordedFileURL == nil ? .idle : .previewReady
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            return false
        }
    }

    public func cancelPendingRecordingRequest() {
        guard pendingPermissionToken != nil else { return }
        pendingPermissionToken = nil
        draftState = recordedFileURL == nil ? .idle : .previewReady
    }

    public func togglePauseRecording() {
        guard let rec = recorder else {
#if USTWO_PREVIEW
            guard activeRecordingURL != nil else { return }
            if isRecording {
                recordTimer?.invalidate()
                recordTimer = nil
                draftState = .recordingPaused
            } else if isRecordingPaused {
                draftState = .recording
                startPreviewRecordingClock()
            }
#endif
            return
        }
        if isRecordingPaused {
            let remaining = VoiceRecordingPolicy.maximumDuration - recordedDuration
            guard remaining > 0, rec.record(forDuration: remaining) else {
                recordingError = VoiceRecordingError.couldNotResume.localizedDescription
                Task { _ = await finishRecording() }
                return
            }
            draftState = .recording
            if let sessionId = activeRecordingSessionId { startRecordingMeterTimer(sessionId: sessionId) }
        } else {
            guard isRecording else { return }
            recordedDuration = min(VoiceRecordingPolicy.maximumDuration, rec.currentTime)
            rec.pause()
            draftState = .recordingPaused
        }
    }

    private func startRecordingMeterTimer(sessionId: UUID) {
        recordTimer?.invalidate()
        recordTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeRecordingSessionId == sessionId,
                      self.draftState == .recording, let rec = self.recorder else { return }
                guard rec.isRecording else {
                    Task { _ = await self.finishRecording() }
                    return
                }
                self.recordedDuration = min(VoiceRecordingPolicy.maximumDuration, rec.currentTime)
                rec.updateMeters()
                let db = rec.averagePower(forChannel: 0)
                let normalized = max(0.10, min(1.0, CGFloat((db + 58.0) / 54.0)))
                self.waveformSamples.append(normalized)
                if self.waveformSamples.count > 64 {
                    self.waveformSamples.removeFirst(self.waveformSamples.count - 64)
                }
            }
        }
    }

    @discardableResult
    public func finishRecording() async -> Bool {
        if let finalizationTask { return await finalizationTask.value }
        guard hasRecordingSession else { return recordedFileURL != nil }
        guard draftState == .recording || draftState == .recordingPaused else { return false }
        let task = Task { @MainActor in await self.finalizeRecordingOnce() }
        finalizationTask = task
        let result = await task.value
        finalizationTask = nil
        return result
    }

    private func finalizeRecordingOnce() async -> Bool {
        let newURL = activeRecordingURL
        let sessionId = activeRecordingSessionId
        draftState = .finalizing
        recordTimer?.invalidate()
        recordTimer = nil
        recorder?.stop()
        recorder = nil
        activeRecordingURL = nil
        activeRecordingSessionId = nil

        guard let newURL, sessionId != nil else {
            recordingError = VoiceRecordingError.missingRecording.localizedDescription
            draftState = recordedFileURL == nil ? .idle : .previewReady
            return false
        }

        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: newURL.path)
            let byteCount = (attributes[.size] as? NSNumber)?.intValue ?? 0
            guard byteCount > 0 else { throw VoiceRecordingError.emptyRecording }
            guard let actualDuration = await Self.audioDuration(for: newURL) else {
                throw VoiceRecordingError.invalidDuration
            }
            guard VoiceRecordingPolicy.isValidDuration(actualDuration) else {
                throw VoiceRecordingError.invalidDuration
            }

            let decoded = try await Task.detached(priority: .utility) {
                try VoiceWaveformAnalyzer.envelope(url: newURL, barCount: 64)
            }.value

            guard recordedFileURL != newURL || FileManager.default.fileExists(atPath: newURL.path) else {
                throw VoiceRecordingError.missingRecording
            }
            let previousURL = recordedFileURL
            recordedFileURL = newURL
            recordedDuration = actualDuration
            previewPlaybackPosition = 0
            playbackDuration = actualDuration
            playbackProgress = 0
            waveformSamples = decoded
            draftState = .previewReady
            recordingError = nil
            fallbackDraftDuration = 0
            fallbackDraftWaveform = []
            if let previousURL, previousURL != newURL { try? FileManager.default.removeItem(at: previousURL) }
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            return true
        } catch {
            try? FileManager.default.removeItem(at: newURL)
            recordingError = error.localizedDescription
            recordedDuration = fallbackDraftDuration
            waveformSamples = fallbackDraftWaveform
            draftState = recordedFileURL == nil ? .idle : .previewReady
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            return false
        }
    }

    /// Compatibility entry point; callers that need the finished file should await finishRecording().
    public func stopRecording() {
        Task { _ = await finishRecording() }
    }

    public func cancelRecording() {
        pendingPermissionToken = nil
        let hadActiveRecording = activeRecordingURL != nil || recorder != nil
        recordTimer?.invalidate()
        recordTimer = nil
        recorder?.stop()
        recorder = nil
        if let activeRecordingURL { try? FileManager.default.removeItem(at: activeRecordingURL) }
        activeRecordingURL = nil
        activeRecordingSessionId = nil
        draftState = recordedFileURL == nil ? .idle : .previewReady
        if hadActiveRecording {
            recordedDuration = fallbackDraftDuration
            waveformSamples = fallbackDraftWaveform
        } else if recordedFileURL == nil {
            recordedDuration = 0
            waveformSamples = []
        }
        fallbackDraftDuration = 0
        fallbackDraftWaveform = []
    }

    public func discardVoiceDraft() {
        cancelRecording()
        if let recordedFileURL { try? FileManager.default.removeItem(at: recordedFileURL) }
        recordedFileURL = nil
        recordedDuration = 0
        waveformSamples = []
        previewPlaybackPosition = 0
        playbackDuration = 0
        playbackProgress = 0
        draftState = .idle
    }

    public func releaseDraftAfterEnqueue() {
        stopAllPlayback()
        recordTimer?.invalidate()
        recordTimer = nil
        if let activeRecordingURL { try? FileManager.default.removeItem(at: activeRecordingURL) }
        if let recordedFileURL { try? FileManager.default.removeItem(at: recordedFileURL) }
        recorder = nil
        activeRecordingURL = nil
        activeRecordingSessionId = nil
        recordedFileURL = nil
        recordedDuration = 0
        waveformSamples = []
        playbackDuration = 0
        previewPlaybackPosition = 0
        playbackProgress = 0
        draftState = .idle
    }

    public func togglePreviewPlayback() {
        guard recordedFileURL != nil else { return }
        if playingMessageId != nil {
            stopAllPlayback()
        }
        if isPreviewPlaying, let player {
            player.pause()
            previewPlaybackPosition = player.currentTime
            playbackProgress = min(1, previewPlaybackPosition / max(0.001, playbackDuration))
            isPlaying = false
            draftState = .previewPaused
            invalidatePlaybackTimer()
            return
        }
        do {
            try activatePlaybackSession()
            if player == nil || playingMessageId != nil {
                guard let url = recordedFileURL else { return }
                player = try AVAudioPlayer(contentsOf: url)
                player?.prepareToPlay()
                player?.currentTime = min(recordedDuration, max(0, previewPlaybackPosition))
            }
            guard let player else { return }
            playbackDuration = player.duration
            if player.currentTime >= player.duration { player.currentTime = 0 }
            guard player.play() else {
                playbackError = "Không thể phát đoạn thoại này."
                return
            }
            playingMessageId = nil
            isPlaying = true
            draftState = .previewPlaying
            startPlaybackTimer()
        } catch {
            playbackError = "Tệp âm thanh không hợp lệ hoặc bị gián đoạn."
            isPlaying = false
            draftState = .previewReady
        }
    }

    public func beginPreviewScrubbing() {
        guard recordedFileURL != nil else { return }
        wasPlayingBeforeScrub = isPreviewPlaying
        if isPreviewPlaying {
            player?.pause()
            isPlaying = false
            draftState = .previewPaused
            invalidatePlaybackTimer()
        }
        isPreviewScrubbing = true
    }

    public func seekPreview(progress: Double) {
        guard recordedFileURL != nil else { return }
        let clamped = min(1, max(0, progress))
        let duration = max(0, playbackDuration > 0 ? playbackDuration : recordedDuration)
        previewPlaybackPosition = duration * clamped
        playbackProgress = clamped
        if player == nil, let url = recordedFileURL {
            player = try? AVAudioPlayer(contentsOf: url)
            player?.prepareToPlay()
        }
        player?.currentTime = previewPlaybackPosition
    }

    public func endPreviewScrubbing() {
        guard isPreviewScrubbing else { return }
        isPreviewScrubbing = false
        let shouldResume = wasPlayingBeforeScrub
        wasPlayingBeforeScrub = false
        if shouldResume, let player {
            if player.currentTime >= player.duration { player.currentTime = 0 }
            if player.play() {
                isPlaying = true
                draftState = .previewPlaying
                startPlaybackTimer()
            }
        }
    }

    public func toggleMessagePlayback(messageId: UUID, data: Data) {
        guard !hasRecordingSession else {
            playbackError = "Hãy dừng ghi âm trước khi phát tin thoại khác."
            return
        }
        if playingMessageId == messageId, let player {
            if isPlaying {
                player.pause()
                playbackProgress = min(1, player.currentTime / max(0.001, playbackDuration))
                isPlaying = false
                invalidatePlaybackTimer()
            } else {
                if player.currentTime >= player.duration { player.currentTime = 0 }
                if player.play() {
                    isPlaying = true
                    startPlaybackTimer()
                }
            }
            return
        }
        playAudioData(data, messageId: messageId)
    }

    public func playAudioData(_ data: Data, messageId: UUID?) {
        guard !hasRecordingSession else {
            playbackError = "Hãy dừng ghi âm trước khi phát tin thoại khác."
            return
        }
        stopAllPlayback()
        playbackError = nil
        do {
            try activatePlaybackSession()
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
            startPlaybackTimer()
        } catch {
            playbackError = "Tệp âm thanh không hợp lệ hoặc bị gián đoạn."
            stopAllPlayback()
        }
    }

    public func stopAllPlayback() {
        let stoppingMessage = playingMessageId != nil
        let preservingRecordingSession = hasRecordingSession && draftState != .requestingPermission
        if !stoppingMessage, recordedFileURL != nil {
            player?.pause()
            previewPlaybackPosition = player?.currentTime ?? previewPlaybackPosition
            playbackProgress = min(1, previewPlaybackPosition / max(0.001, playbackDuration))
            if draftState == .previewPlaying { draftState = .previewPaused }
        } else {
            player?.stop()
            player = nil
        }
        invalidatePlaybackTimer()
        isPlaying = false
        if stoppingMessage { playbackProgress = 0 }
        playingMessageId = nil
        if recordedFileURL == nil || stoppingMessage { playbackProgress = 0 }
        if !preservingRecordingSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    private var activeRecordingURL: URL?

#if USTWO_PREVIEW
    public func configurePreviewRecording(fileURL: URL) {
        stopAllPlayback()
        recordTimer?.invalidate()
        recorder = nil
        recordedFileURL = nil
        activeRecordingURL = fileURL
        activeRecordingSessionId = UUID()
        let player = try? AVAudioPlayer(contentsOf: fileURL)
        recordedDuration = player?.duration ?? 12
        waveformSamples = (try? VoiceWaveformAnalyzer.envelope(url: fileURL, barCount: 64)) ?? []
        draftState = .recording
        startPreviewRecordingClock()
    }

    public func configurePreviewDraft(fileURL: URL, position: TimeInterval, isPlaying: Bool) {
        stopAllPlayback()
        recordTimer?.invalidate()
        recorder = nil
        activeRecordingURL = nil
        activeRecordingSessionId = nil
        recordedFileURL = fileURL
        player = try? AVAudioPlayer(contentsOf: fileURL)
        player?.prepareToPlay()
        recordedDuration = player?.duration ?? 12
        playbackDuration = recordedDuration
        waveformSamples = (try? VoiceWaveformAnalyzer.envelope(url: fileURL, barCount: 64)) ?? []
        previewPlaybackPosition = min(recordedDuration, max(0, position))
        playbackProgress = recordedDuration > 0 ? previewPlaybackPosition / recordedDuration : 0
        player?.currentTime = previewPlaybackPosition
        draftState = .previewPaused
        if isPlaying { togglePreviewPlayback() }
    }

    private func startPreviewRecordingClock() {
        recordTimer?.invalidate()
        recordTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.draftState == .recording, self.activeRecordingURL != nil else { return }
                self.recordedDuration = min(VoiceRecordingPolicy.maximumDuration, self.recordedDuration + 0.08)
                if let first = self.waveformSamples.first {
                    self.waveformSamples.append(first)
                    if self.waveformSamples.count > 64 { self.waveformSamples.removeFirst() }
                }
                if self.recordedDuration >= VoiceRecordingPolicy.maximumDuration {
                    Task { _ = await self.finishRecording() }
                }
            }
        }
    }
#endif

    private func startPlaybackTimer() {
        invalidatePlaybackTimer()
        let sessionId = UUID()
        playbackSessionId = sessionId
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.playbackSessionId == sessionId, let player = self.player else { return }
                if player.isPlaying {
                    self.playbackDuration = max(player.duration, 0.001)
                    self.playbackProgress = min(1, player.currentTime / self.playbackDuration)
                    if self.playingMessageId == nil { self.previewPlaybackPosition = player.currentTime }
                } else if self.isPlaying {
                    self.isPlaying = false
                    if self.playingMessageId == nil {
                        self.previewPlaybackPosition = player.duration
                        self.playbackProgress = 1
                        self.draftState = .previewReady
                    } else {
                        self.player?.stop()
                        self.player = nil
                        self.playingMessageId = nil
                        self.playbackProgress = 0
                    }
                    try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
                    self.invalidatePlaybackTimer()
                }
            }
        }
    }

    private func invalidatePlaybackTimer() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        playbackSessionId = nil
    }

    private func activatePlaybackSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [])
        try session.setActive(true)
    }

    private func installAudioSessionObservers() {
        audioObserverTokens.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in self?.handleAudioInterruption(notification) }
        })
        audioObserverTokens.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in self?.handleAudioRouteChange(notification) }
        })
    }

    private func handleAudioInterruption(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
        stopAllPlayback()
        if hasRecordingSession && (draftState == .recording || draftState == .recordingPaused) {
            Task { _ = await finishRecording() }
        }
    }

    private func handleAudioRouteChange(_ notification: Notification) {
        guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
        stopAllPlayback()
        if hasRecordingSession && draftState == .recording {
            Task { _ = await finishRecording() }
        }
    }
}

public enum VoiceDraftState: Equatable {
    case idle
    case requestingPermission
    case recording
    case recordingPaused
    case finalizing
    case previewReady
    case previewPlaying
    case previewPaused
    case saving
    case queued
    case failed(String)
}

public enum VoiceRecordingError: LocalizedError {
    case couldNotStart
    case couldNotResume
    case missingRecording
    case emptyRecording
    case invalidDuration

    public var errorDescription: String? {
        switch self {
        case .couldNotStart: return "Không thể bắt đầu ghi âm."
        case .couldNotResume: return "Không thể tiếp tục bản ghi hiện tại."
        case .missingRecording: return "Không tìm thấy tệp ghi âm trên thiết bị."
        case .emptyRecording: return "Bản ghi đang rỗng."
        case .invalidDuration: return "Thời lượng bản ghi không hợp lệ."
        }
    }
}

public enum VoiceRecordingPolicy {
    public static let maximumDuration: TimeInterval = 180

    public static func isValidDuration(_ duration: TimeInterval) -> Bool {
        duration.isFinite && duration > 0 && duration <= maximumDuration
    }
}

public enum VoiceWaveformAnalyzer {
    public static func resample(_ samples: [CGFloat], count: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        guard !samples.isEmpty else { return Array(repeating: 0.1, count: count) }
        if samples.count == count { return samples }
        return (0..<count).map { index in
            let start = index * samples.count / count
            let end = max(start + 1, (index + 1) * samples.count / count)
            let slice = samples[start..<min(end, samples.count)]
            return slice.max() ?? 0.1
        }
    }

    public static func envelope(url: URL, barCount: Int) throws -> [CGFloat] {
        guard barCount > 0 else { return [] }
        let file = try AVAudioFile(forReading: url)
        let totalFrames = file.length
        guard totalFrames > 0 else { throw VoiceRecordingError.emptyRecording }
        let format = file.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192) else {
            throw VoiceRecordingError.emptyRecording
        }
        var energy = Array(repeating: Double.zero, count: barCount)
        var counts = Array(repeating: Int.zero, count: barCount)
        var processed: Int64 = 0

        while processed < totalFrames {
            let remaining = totalFrames - processed
            let framesToRead = AVAudioFrameCount(min(Int64(buffer.frameCapacity), remaining))
            try file.read(into: buffer, frameCount: framesToRead)
            let frameCount = Int(buffer.frameLength)
            guard frameCount > 0, let channel = buffer.floatChannelData?.pointee else {
                throw VoiceRecordingError.emptyRecording
            }
            for frame in 0..<frameCount {
                let absoluteFrame = processed + Int64(frame)
                let bucket = min(barCount - 1, Int(Double(absoluteFrame) / Double(totalFrames) * Double(barCount)))
                let value = Double(channel[frame])
                energy[bucket] += value * value
                counts[bucket] += 1
            }
            processed += Int64(frameCount)
        }

        return (0..<barCount).map { index in
            let rms = counts[index] > 0 ? sqrt(energy[index] / Double(counts[index])) : 0
            return CGFloat(min(1, max(0.10, rms * 2.8)))
        }
    }
}
