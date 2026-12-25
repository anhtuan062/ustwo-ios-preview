import SwiftUI

/// T08 (V1.3): Mutual Date Session confirmation + Self-Reported Sleep Mode with local wake reminder (no passive health tracking).
public struct DateAndSleepView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var dateTitle = "Buổi hẹn cuối tuần"
    @State private var isDateActive = false
    @State private var dateStartedAt: Date?

    @State private var isSleeping = false
    @State private var goodnightWish = "Chúc người ấy ngủ thật ngon nhé!"
    @State private var wakeTime = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: Date().addingTimeInterval(86400)) ?? Date()
    @State private var statusBanner: String?

    public var body: some View {
        ScrollView {
            VStack(spacing: UsTwoTheme.spacingMD) {
                // Mutual Date Session
                VStack(alignment: .leading, spacing: 12) {
                    Label("Buổi hẹn khi ở cạnh nhau", systemImage: "heart.circle.fill")
                        .font(.headline)
                        .foregroundStyle(UsTwoTheme.accent)
                    TextField("Tên buổi hẹn", text: $dateTitle)
                        .padding(10)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    if isDateActive, let started = dateStartedAt {
                        Text("Đang diễn ra từ \(started.formatted(date: .omitted, time: .shortened))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.statusOnline)
                        HStack {
                            Button("Chụp ảnh kỷ niệm") { env.selectedTab = .capture }
                                .buttonStyle(.bordered)
                            Button("Kết thúc & lưu nhật ký") {
                                isDateActive = false
                                if let cid = env.couple?.id, let uid = env.activeUserId {
                                    let entry = JournalEntryItem(
                                        id: UUID(), authorId: uid, title: dateTitle, entryDate: env.clock.now,
                                        body: "Buổi hẹn của hai đứa kéo dài từ \(started.formatted(date: .omitted, time: .shortened)) đến \(env.clock.now.formatted(date: .omitted, time: .shortened)).",
                                        mediaId: nil, placeName: nil, isReference: false
                                    )
                                    Task { try? await env.gateway.saveJournalEntry(coupleId: cid, entry: entry) }
                                }
                                statusBanner = "Đã kết thúc buổi hẹn và lưu vào Nhật ký chung."
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(UsTwoTheme.accent)
                        }
                    } else {
                        UsTwoPrimaryButton("Bắt đầu buổi hẹn cùng nhau", systemImage: "sparkles") {
                            isDateActive = true
                            dateStartedAt = env.clock.now
                            statusBanner = "Đã bắt đầu buổi hẹn!"
                        }
                    }
                }
                .usTwoCard()

                // Self-Reported Sleep Mode (NO passive HealthKit tracking)
                VStack(alignment: .leading, spacing: 12) {
                    Label("Chế độ ngủ (tự khai báo)", systemImage: "moon.zzz.fill")
                        .font(.headline)
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("UsTwo không tự theo dõi sức khỏe hay suy đoán giấc ngủ. Bạn tự chọn khi đi ngủ và đặt nhắc thức dậy cục bộ trên máy.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    TextField("Lời chúc ngủ ngon gửi người ấy", text: $goodnightWish)
                        .padding(10)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    DatePicker("Nhắc giờ thức dậy (cục bộ)", selection: $wakeTime, displayedComponents: .hourAndMinute)

                    if !isSleeping {
                        UsTwoPrimaryButton("Báo mình đi ngủ & đặt nhắc thức", systemImage: "bed.double.fill") {
                            isSleeping = true
                            Task {
                                await env.sendQuickTouch(kind: "goodnight", note: goodnightWish)
                                await env.notificationService.scheduleLocalWakeReminder(at: wakeTime, note: "Chào buổi sáng, nhớ nhắn người ấy nhé!")
                                statusBanner = "Đã chuyển trạng thái Đang ngủ và đặt nhắc cục bộ."
                            }
                        }
                    } else {
                        UsTwoPrimaryButton("Chào buổi sáng — Đã thức dậy!", systemImage: "sun.max.fill") {
                            isSleeping = false
                            Task {
                                await env.sendQuickTouch(kind: "goodmorning", note: "Mình vừa thức dậy rồi nè!")
                                statusBanner = "Đã ghi nhận giờ thức và gửi lời chào buổi sáng."
                            }
                        }
                    }
                }
                .usTwoCard()

                if let statusBanner {
                    Text(statusBanner).font(.footnote.weight(.medium)).foregroundStyle(UsTwoTheme.accent)
                }
            }
            .padding(16)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Buổi hẹn & Chế độ ngủ")
    }
}
