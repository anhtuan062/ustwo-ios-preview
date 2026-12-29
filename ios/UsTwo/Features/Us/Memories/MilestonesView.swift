import SwiftUI
import UIKit

/// U31 — Cột mốc & Kỷ niệm
/// - Editorial serif day counter, missing startDate action to Profile, graceful post-1000-day next anniversary (Feb 29 rule),
///   tappable milestone detail sheet with optional local reminder, and photo-first Random Memory.
public struct MilestonesView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var randomMoment: MomentItem?
    @State private var selectedMilestoneDays: Int?
    @State private var showAnniversaryMedia = false
    @State private var reminderStatus: String?

    public var body: some View {
        let tz = env.couple?.timezone ?? "Asia/Ho_Chi_Minh"

        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 24) {
                if let start = env.couple?.startDate,
                   let days = CoupleCalendarMath.loveDayCount(startDate: start, now: env.clock.now, timeZoneIdentifier: tz) {

                    // Hero serif counter
                    VStack(spacing: 6) {
                        Text("\(days)")
                            .font(UsTwoTheme.editorialDisplay(54))
                            .monospacedDigit()
                            .foregroundStyle(UsTwoTheme.accent)
                        Text(CoupleCalendarMath.normalizedCounterLabel(env.couple?.dayCounterLabel))
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        if let nextAnniv = CoupleCalendarMath.nextAnniversary(from: start, now: env.clock.now, timeZoneIdentifier: tz) {
                            Text("Kỷ niệm năm tiếp theo · \(nextAnniv.formatted(date: .long, time: .omitted))")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                                .padding(.top, 4)
                        }
                        Button {
                            selectedMilestoneDays = days
                            reminderStatus = nil
                        } label: {
                            Label("Ảnh và video cho ngày thứ \(days)", systemImage: "photo.on.rectangle.angled")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .usTwoCard(cornerRadius: 16)

                    // Next upcoming highlight (handles >1000 days gracefully)
                    if let next = CoupleCalendarMath.nextMilestone(currentDays: days) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Cột mốc sắp tới")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                Text("Mốc \(next.targetDays) ngày")
                                    .font(UsTwoTheme.editorialTitle(20))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                            }
                            Spacer()
                            Text("Còn \(next.daysRemaining) ngày")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                        .usTwoCard(cornerRadius: 14)
                    } else if let nextAnniv = CoupleCalendarMath.nextAnniversary(from: start, now: env.clock.now, timeZoneIdentifier: tz) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Đã vượt qua mọi mốc nghìn ngày")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                Text("Kỷ niệm năm tiếp theo")
                                    .font(UsTwoTheme.editorialTitle(20))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                            }
                            Spacer()
                            Text(nextAnniv.formatted(date: .abbreviated, time: .omitted))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                        .usTwoCard(cornerRadius: 14)
                    }

                    // Milestone rows
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Các cột mốc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .textCase(.uppercase)
                            .padding(.bottom, 8)

                        Divider().overlay(UsTwoTheme.divider)
                        ForEach(CoupleCalendarMath.milestones, id: \.self) { m in
                            let reached = days >= m
                            Button {
                                selectedMilestoneDays = m
                                reminderStatus = nil
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: reached ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(reached ? UsTwoTheme.sage : UsTwoTheme.textSecondary.opacity(0.6))
                                    Text("Mốc \(m) ngày")
                                        .font(.body)
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    Spacer()
                                    Text(reached ? "Đã đạt" : "Còn \(m - days) ngày")
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.6))
                                }
                                .padding(.vertical, 14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)
                        }
                    }
                } else {
                    UsTwoEmptyStateView(
                        icon: "calendar.badge.plus",
                        title: "Chưa đặt ngày bắt đầu",
                        subtitle: "Đặt ngày bắt đầu của hai bạn để đếm ngày và theo dõi các cột mốc.",
                        actionTitle: "Đặt ngày trong Hồ sơ"
                    ) {
                        env.navigateToUs(.profileHub)
                    }
                    .usTwoCard(cornerRadius: 16)
                }

                // Random Memory
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Kỷ niệm ngẫu nhiên")
                            .font(UsTwoTheme.editorialTitle(20))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Spacer()
                        Button("Xem ảnh khác") {
                            if env.moments.count > 1 {
                                let others = env.moments.filter { $0.id != randomMoment?.id }
                                randomMoment = others.randomElement()
                            } else {
                                randomMoment = env.moments.first
                            }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.accent)
                    }

                    if let m = randomMoment ?? env.moments.first {
                        if let data = m.localThumbnailData ?? env.mediaCache[m.mediaId],
                           let img = UIImage(data: data) {
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .frame(height: 190)
                                .overlay {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                }
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        Text(StyledCaption.parse(m.caption)?.text ?? "Một khoảnh khắc đáng nhớ")
                            .font(UsTwoTheme.editorialBody(17))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text(m.createdAt.formatted(date: .long, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else {
                        Text("Chưa có khoảnh khắc nào trong album.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .usTwoCard(cornerRadius: 16)
            }
            .padding(20)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Cột mốc")
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: Binding(
            get: { selectedMilestoneDays != nil },
            set: { if !$0 { selectedMilestoneDays = nil } }
        )) {
            if let milestone = selectedMilestoneDays, let start = env.couple?.startDate {
                milestoneDetailSheet(milestoneDays: milestone, startDate: start)
            }
        }
    }

    private func milestoneDetailSheet(milestoneDays: Int, startDate: Date) -> some View {
        let targetDate = Calendar.current.date(byAdding: .day, value: max(0, milestoneDays - 1), to: startDate) ?? startDate
        let isFuture = targetDate > env.clock.now

        return NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Mốc \(milestoneDays) ngày")
                    .font(UsTwoTheme.editorialDisplay(28))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                Text("Ngày đạt mốc: \(targetDate.formatted(date: .long, time: .omitted))")
                    .font(.body)
                    .foregroundStyle(UsTwoTheme.textSecondary)

                if isFuture {
                    UsTwoPrimaryButton("Đặt nhắc cục bộ ngày \(targetDate.formatted(date: .abbreviated, time: .omitted))", systemImage: "bell") {
                        Task {
                            let reminderDate = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: targetDate) ?? targetDate
                            let ok = await env.notificationService.scheduleLocalWakeReminder(
                                at: reminderDate,
                                note: "Hôm nay là mốc \(milestoneDays) ngày của hai đứa!"
                            )
                            reminderStatus = ok
                                ? "Đã đặt nhắc trên iPhone vào sáng ngày đạt mốc."
                                : "Chưa bật quyền Thông báo trên iPhone để đặt nhắc."
                        }
                    }
                } else {
                    Text("Hai đứa đã đi qua cột mốc đáng nhớ này rồi.")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.sage)
                }

                Button {
                    showAnniversaryMedia = true
                } label: {
                    Label("Ảnh và video ngày thứ \(milestoneDays)", systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .tint(UsTwoTheme.accent)

                if let reminderStatus {
                    Text(reminderStatus)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }

                Spacer()
            }
            .padding(20)
            .background(UsTwoTheme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { selectedMilestoneDays = nil }
                }
            }
        }
        .presentationDetents([.medium])
        .sheet(isPresented: $showAnniversaryMedia) {
            AnniversaryMediaGallerySheet(
                eventId: nil,
                counterDay: milestoneDays,
                title: "Ngày \(milestoneDays) của hai bạn"
            )
        }
    }
}
