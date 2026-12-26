import SwiftUI

/// U40 / U41 — Buổi hẹn & Chế độ ngủ (Self-Reported, NO passive HealthKit tracking)
/// - Cleanly separates Date Mode (invite / active / finished → review before saving to Journal)
///   and Sleep Mode (goodnight wish + real checked local wake reminder with cancel & permission prompt).
public struct DateAndSleepView: View {
    public enum Mode: Int, CaseIterable, Identifiable {
        case date = 0
        case sleep = 1
        public var id: Int { rawValue }
    }

    @Environment(AppEnvironment.self) private var env
    @State private var selectedMode: Mode

    // Date Mode state
    @State private var dateTitle = "Buổi hẹn cuối tuần"
    @State private var isDateActive = false
    @State private var dateStartedAt: Date?
    @State private var finishedDateNote: String?

    // Sleep Mode state
    @State private var isSleeping = false
    @State private var goodnightWish = "Chúc ngủ ngon nhé."
    @State private var wakeTime = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: Date().addingTimeInterval(86400)) ?? Date()
    @State private var wakePermissionDenied = false
    @State private var statusBanner: String?
    @State private var errorBanner: String?

    public init(initialMode: Mode = .date) {
        _selectedMode = State(initialValue: initialMode)
    }

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                Picker("Chế độ", selection: $selectedMode) {
                    Text("Buổi hẹn").tag(Mode.date)
                    Text("Chế độ ngủ").tag(Mode.sleep)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        if selectedMode == .date {
                            dateSection
                        } else {
                            sleepSection
                        }

                        if let errorBanner {
                            Text(errorBanner)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }
                        if let statusBanner {
                            Text(statusBanner)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.sage)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .navigationTitle(selectedMode == .date ? "Buổi hẹn" : "Chế độ ngủ")
        .navigationBarTitleDisplayMode(.large)
        .usTwoKeyboardDismissToolbar(label: "Xong")
    }

    // MARK: - U40 Mutual Date Mode

    private var dateSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Khi hai đứa ở cạnh nhau")
                .font(UsTwoTheme.editorialTitle(22))
                .foregroundStyle(UsTwoTheme.textPrimary)

            Text("Đánh dấu lúc hai bạn bắt đầu buổi hẹn để gom ảnh và ghi nhanh vào Nhật ký khi kết thúc.")
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textSecondary)

            TextField("Tên buổi hẹn", text: $dateTitle)
                .font(.body)
                .padding(.vertical, 8)
            Divider().overlay(UsTwoTheme.divider)

            if isDateActive, let started = dateStartedAt {
                HStack {
                    Circle().fill(UsTwoTheme.sage).frame(width: 8, height: 8)
                    Text("Đang hẹn hò từ \(started.formatted(date: .omitted, time: .shortened))")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                }

                HStack(spacing: 10) {
                    Button {
                        env.selectedTab = .capture
                    } label: {
                        Text("Chụp ảnh")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Button {
                        finishDateSession(started: started)
                    } label: {
                        Text("Kết thúc buổi hẹn")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoTheme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            } else {
                UsTwoPrimaryButton("Bắt đầu buổi hẹn cùng \(env.partnerDisplayLabel)") {
                    isDateActive = true
                    dateStartedAt = env.clock.now
                    finishedDateNote = nil
                    statusBanner = "Đã bắt đầu buổi hẹn."
                }
            }

            if let summary = finishedDateNote {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Tóm tắt buổi hẹn")
                        .font(.subheadline.weight(.semibold))
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Button("Lưu vào Nhật ký chung") {
                        Task { await saveFinishedDateToJournal(summary: summary) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(UsTwoTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .usTwoCard(cornerRadius: 16)
    }

    // MARK: - U41 Self-Reported Sleep Mode

    private var sleepSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Nghỉ ngơi & Lời chúc ngủ ngon")
                .font(UsTwoTheme.editorialTitle(22))
                .foregroundStyle(UsTwoTheme.textPrimary)

            Text("Bạn tự chọn khi đi ngủ. UsTwo không theo dõi dữ liệu sức khỏe hay tự đoán giấc ngủ.")
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textSecondary)

            TextField("Lời chúc ngủ ngon gửi \(env.partnerDisplayLabel)", text: $goodnightWish)
                .font(.body)
                .padding(.vertical, 8)
            Divider().overlay(UsTwoTheme.divider)

            DatePicker("Nhắc tôi thức dậy lúc", selection: $wakeTime, displayedComponents: .hourAndMinute)
                .font(.body)

            if let pendingWake = env.notificationService.pendingWakeReminderDate {
                HStack {
                    Text("Đã đặt nhắc trên máy lúc \(pendingWake.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.sage)
                    Spacer()
                    Button("Hủy nhắc") {
                        env.notificationService.cancelWakeReminder()
                        statusBanner = "Đã hủy nhắc thức dậy."
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.statusDanger)
                }
            }

            if wakePermissionDenied {
                HStack(spacing: 10) {
                    Text("Chưa cấp quyền Thông báo nên chưa thể đặt nhắc thức dậy.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.statusWarning)
                    Spacer()
                    Button("Cài đặt") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                }
                .padding(10)
                .background(UsTwoTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if !isSleeping {
                UsTwoPrimaryButton("Chúc ngủ ngon & Nhắc tôi lúc \(wakeTime.formatted(date: .omitted, time: .shortened))") {
                    Task { await startSleepingAndScheduleWake() }
                }
            } else {
                UsTwoPrimaryButton("Chào buổi sáng — Đã thức dậy") {
                    Task { await wakeUpNow() }
                }
            }
        }
        .usTwoCard(cornerRadius: 16)
    }

    // MARK: - Actions

    private func finishDateSession(started: Date) {
        isDateActive = false
        let end = env.clock.now
        finishedDateNote = "\(dateTitle) · Từ \(started.formatted(date: .omitted, time: .shortened)) đến \(end.formatted(date: .omitted, time: .shortened))."
        statusBanner = "Đã kết thúc buổi hẹn. Bạn có thể xem lại trước khi lưu vào Nhật ký."
    }

    private func saveFinishedDateToJournal(summary: String) async {
        guard let cid = env.couple?.id, let uid = env.activeUserId else { return }
        let entry = JournalEntryItem(
            id: UUID(),
            authorId: uid,
            title: dateTitle,
            entryDate: env.clock.now,
            body: summary,
            mediaId: nil,
            placeName: nil,
            isReference: false
        )
        do {
            try await env.gateway.saveJournalEntry(coupleId: cid, entry: entry)
            finishedDateNote = nil
            errorBanner = nil
            statusBanner = "Đã lưu buổi hẹn vào Nhật ký chung."
            UsTwoHaptics.success()
        } catch {
            errorBanner = "Chưa lưu được buổi hẹn vào Nhật ký: \(error.localizedDescription)"
        }
    }

    private func startSleepingAndScheduleWake() async {
        isSleeping = true
        wakePermissionDenied = false
        await env.sendQuickTouch(kind: "goodnight", note: goodnightWish)
        let scheduled = await env.notificationService.scheduleLocalWakeReminder(
            at: wakeTime,
            note: "Chào buổi sáng, nhớ nhắn \(env.partnerDisplayLabel) nhé!"
        )
        if scheduled {
            statusBanner = "Đã gửi lời chúc ngủ ngon và đặt nhắc cục bộ lúc \(wakeTime.formatted(date: .omitted, time: .shortened))."
        } else {
            wakePermissionDenied = true
            statusBanner = "Đã gửi lời chúc ngủ ngon (chưa đặt được nhắc do thiếu quyền Thông báo)."
        }
    }

    private func wakeUpNow() async {
        isSleeping = false
        env.notificationService.cancelWakeReminder()
        await env.sendQuickTouch(kind: "goodmorning", note: "Chào buổi sáng!")
        statusBanner = "Đã gửi lời chào buổi sáng cho \(env.partnerDisplayLabel)."
    }
}
