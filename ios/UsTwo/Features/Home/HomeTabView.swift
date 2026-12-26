import AVKit
import CoreLocation
import PhotosUI
import SwiftUI
import UIKit

/// Tab 1: Hôm nay — Editorial Couple Daily Hub (V10)
/// Inspired by flagship couple apps (Been Together, Paired, SumOne, Cozy Couples) in UsTwo's warm paper palette:
/// - Real-time greeting, clock, date & live weather based on current location.
/// - Hero Couple Card: couple cover / warm linen, overlapping avatars, love day counter + year/month/day breakdown + nearest countdown.
/// - Dual Live Status (2 side-by-side cards: self 1-tap edit & partner live status/battery) + 1-tap "Nhớ bạn" / Chat / Camera strip.
/// - Upcoming Calendar & Special Dates (real calendar events merged with anniversary & birthdays).
/// - Today's Question pulse card (Paired / SumOne style) + compact Latest Moment preview routing straight to Tab 3 (Khoảnh khắc / Locket).
public struct HomeTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase

    @State private var weatherService = HomeWeatherService()
    @State private var upcomingEvents: [CalendarEventItem] = []
    @State private var dailyQuestion: DailyQuestionReveal?
    @State private var showStatusSheet = false
    @State private var showPartnerDetailSheet = false
    @State private var showCoupleEditSheet = false
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var isUpdatingCover = false
    @State private var coverError: String?
    @State private var isSendingMiss = false
    @State private var missToast: String?
    @State private var isLoadingDashboard = false

    private struct CountdownItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let date: Date
        let daysRemaining: Int
        let symbolName: String
        let isSpecial: Bool
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        if !env.syncEngine.isOnline {
                            OfflineStatusBanner(
                                lastSyncedAt: env.syncEngine.lastSyncedAt,
                                pendingCount: env.syncEngine.pendingOutboxCount
                            ) {
                                Task {
                                    await env.syncEngine.flushAllPending(activeSenderId: env.activeUserId)
                                    await env.refreshDelta()
                                    await refreshDashboardData()
                                }
                            }
                        }

                        todayHeaderSection

                        coupleHeroCard

                        dualStatusAndPulseSection

                        if let missToast {
                            HStack(spacing: 8) {
                                Image(systemName: "heart.fill")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.accent)
                                Text(missToast)
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(UsTwoTheme.accentSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .transition(.opacity)
                        }

                        upcomingCalendarCard

                        dailyQuestionCard

                        latestMomentShortcutCard
                    }
                    .padding(.horizontal, 16)
                    #if USTWO_PREVIEW
                    .padding(.top, env.hidePreviewChromeForCapture ? 8 : 42)
                    #else
                    .padding(.top, 8)
                    #endif
                    .padding(.bottom, 28)
                }
                .refreshable {
                    await env.refreshDelta()
                    await refreshDashboardData()
                    await refreshBothWeathers(force: true)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showStatusSheet) {
                StatusComposerSheet()
            }
            .sheet(isPresented: $showPartnerDetailSheet) {
                PartnerQuickDetailSheet()
            }
            .sheet(isPresented: $showCoupleEditSheet) {
                CoupleHeroEditSheet()
            }
            .onChange(of: coverPickerItem) { _, item in
                guard let item else { return }
                Task {
                    isUpdatingCover = true
                    coverError = nil
                    defer { isUpdatingCover = false; coverPickerItem = nil }
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        do {
                            try await env.updateCoupleCoverMedia(imageData: data)
                            UsTwoHaptics.success()
                        } catch {
                            coverError = "Chưa đổi được ảnh bìa: \(error.localizedDescription)"
                        }
                    }
                }
            }
            .task {
                #if !USTWO_PREVIEW
                await env.locationService.ensureDefaultSharingOnMapOpen()
                #endif
                await refreshDashboardData()
                await refreshBothWeathers(force: false)
            }
            .onChange(of: env.locationService.lastOwnFix) { _, newFix in
                guard let coord = newFix?.coordinate else { return }
                Task { await weatherService.refreshIfNeeded(coordinate: coord) }
            }
            .onChange(of: env.locationService.partnerLocation) { _, _ in
                Task { await refreshPartnerWeather(force: false) }
            }
            .onChange(of: env.selectedTab) { _, tab in
                if tab == .home {
                    Task {
                        await refreshDashboardData()
                        await refreshBothWeathers(force: false)
                    }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active && env.selectedTab == .home {
                    Task {
                        await refreshDashboardData()
                        await refreshBothWeathers(force: false)
                    }
                }
            }
        }
    }

    // MARK: - 1. Time, Greeting & Full Date Header

    private var todayHeaderSection: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(timeOfDayGreeting(for: now))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("·")
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Text(formatTimeHHmm(now))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }

                Text(formattedFullDate(for: now))
                    .font(UsTwoTheme.editorialDisplay(26))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 2. Hero Couple Cover, Custom Counter & Nearest Countdown Card

    private var coupleHeroCard: some View {
        let tz = env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        let start = env.couple?.startDate
        let loveDays = start.flatMap { CoupleCalendarMath.loveDayCount(startDate: $0, now: env.clock.now, timeZoneIdentifier: tz) }
        let counterLabel = CoupleCalendarMath.normalizedCounterLabel(env.couple?.dayCounterLabel)
        let breakdown = start.flatMap { formatDurationBreakdown(from: $0, to: env.clock.now, tzId: tz) }
        let nextSpecial = mergedUpcomingDates.first
        let hasCover = env.resolvedCoupleCoverData.flatMap { UIImage(data: $0) } != nil
        let coupleDisplayName = env.couple?.relationshipName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? env.couple!.relationshipName
            : "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)"

        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                if let coverData = env.resolvedCoupleCoverData, let coverImg = UIImage(data: coverData) {
                    Image(uiImage: coverImg)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, minHeight: 212, maxHeight: 244)
                        .clipped()
                        .overlay(
                            LinearGradient(
                                colors: [Color.black.opacity(0.28), Color.black.opacity(0.68)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                } else {
                    LinearGradient(
                        colors: [UsTwoTheme.surface, UsTwoTheme.surfaceElevated],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }

                VStack(spacing: 12) {
                    // Avatars + Tappable Couple Name + Direct Cover Picker & Edit Button
                    HStack(spacing: 10) {
                        HStack(spacing: -12) {
                            AvatarBadgeView(
                                initials: String(env.selfDisplayLabel.prefix(1)),
                                imageData: env.resolvedSelfAvatarData,
                                size: 46,
                                accent: UsTwoTheme.accent,
                                borderColor: hasCover ? .white : UsTwoTheme.surface,
                                borderWidth: 2.5
                            )
                            AvatarBadgeView(
                                initials: String(env.partnerDisplayLabel.prefix(1)),
                                imageData: env.resolvedPartnerAvatarData,
                                size: 46,
                                accent: UsTwoTheme.accent,
                                borderColor: hasCover ? .white : UsTwoTheme.surface,
                                borderWidth: 2.5
                            )
                        }

                        Button {
                            UsTwoHaptics.light()
                            showCoupleEditSheet = true
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(coupleDisplayName)
                                        .font(UsTwoTheme.editorialTitle(18))
                                        .foregroundStyle(hasCover ? .white : UsTwoTheme.textPrimary)
                                        .lineLimit(1)
                                    Image(systemName: "pencil")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(hasCover ? .white.opacity(0.78) : UsTwoTheme.textSecondary)
                                }

                                if let start {
                                    Text("Từ \(formattedShortDayMonthYear(start))")
                                        .font(.caption)
                                        .foregroundStyle(hasCover ? .white.opacity(0.82) : UsTwoTheme.textSecondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 4)

                        // Direct 1-tap Couple Cover Photo Picker right on Tab 1
                        PhotosPicker(selection: $coverPickerItem, matching: .images) {
                            Group {
                                if isUpdatingCover {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(hasCover ? .white : UsTwoTheme.accent)
                                } else {
                                    HStack(spacing: 4) {
                                        Image(systemName: "photo.badge.plus")
                                            .font(.system(size: 13, weight: .semibold))
                                        if !hasCover {
                                            Text("Ảnh bìa")
                                                .font(.caption2.weight(.semibold))
                                        }
                                    }
                                    .foregroundStyle(hasCover ? .white : UsTwoTheme.accent)
                                }
                            }
                            .padding(.horizontal, hasCover ? 0 : 10)
                            .frame(minWidth: 34, minHeight: 34)
                            .background(hasCover ? Color.black.opacity(0.36) : UsTwoTheme.accentSoft)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isUpdatingCover)
                        .accessibilityLabel("Đổi ảnh bìa đôi")
                    }

                    // Customizable Day Counter (tapping edits name, date & custom counter label)
                    Button {
                        UsTwoHaptics.light()
                        showCoupleEditSheet = true
                    } label: {
                        HStack(alignment: .lastTextBaseline, spacing: 8) {
                            if let days = loveDays {
                                Text("\(days)")
                                    .font(UsTwoTheme.editorialDisplay(46))
                                    .monospacedDigit()
                                    .foregroundStyle(hasCover ? .white : UsTwoTheme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(counterLabel)
                                            .font(UsTwoTheme.editorialTitle(18))
                                            .foregroundStyle(hasCover ? .white.opacity(0.96) : UsTwoTheme.textPrimary)
                                            .lineLimit(1)
                                        Image(systemName: "pencil.line")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(hasCover ? .white.opacity(0.7) : UsTwoTheme.textSecondary.opacity(0.8))
                                    }
                                    if let breakdown {
                                        Text(breakdown)
                                            .font(.caption)
                                            .foregroundStyle(hasCover ? .white.opacity(0.8) : UsTwoTheme.textSecondary)
                                    }
                                }
                            } else {
                                HStack(spacing: 6) {
                                    Image(systemName: "calendar.badge.plus")
                                        .foregroundStyle(hasCover ? .white : UsTwoTheme.accent)
                                    Text("Đặt ngày bắt đầu & tên bộ đếm")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(hasCover ? .white : UsTwoTheme.accent)
                                }
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chỉnh sửa bộ đếm ngày \(counterLabel)")

                    // Nearest special countdown pill
                    if let next = nextSpecial {
                        Button {
                            env.navigateToUs(.calendarAndLists)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: next.symbolName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(hasCover ? .white : UsTwoTheme.accent)
                                Text(next.daysRemaining == 0 ? "Hôm nay: \(next.title)" : "Còn \(next.daysRemaining) ngày · \(next.title)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(hasCover ? .white : UsTwoTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(hasCover ? .white.opacity(0.75) : UsTwoTheme.textSecondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(hasCover ? Color.white.opacity(0.18) : UsTwoTheme.background.opacity(0.85))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(hasCover ? Color.white.opacity(0.15) : UsTwoTheme.divider, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.05), radius: 10, y: 4)

            if let coverError {
                Text(coverError)
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.statusDanger)
                    .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - 3. Dual Live Status (Both Partners) + 1-Tap Connection Bar

    private var dualStatusAndPulseSection: some View {
        let ownSt = env.activeOwnStatus
        let partnerSt = env.activePartnerStatus
        let ownText = AppEnvironment.formatStatusDisplay(ownSt) ?? "Đặt trạng thái của bạn"
        let partnerText = AppEnvironment.formatStatusDisplay(partnerSt) ?? "Chưa cập nhật trạng thái"

        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                // Self Status Tile (1-tap edit)
                Button {
                    UsTwoHaptics.light()
                    showStatusSheet = true
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            AvatarBadgeView(
                                initials: String(env.selfDisplayLabel.prefix(1)),
                                imageData: env.resolvedSelfAvatarData,
                                size: 32,
                                accent: UsTwoTheme.accent
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Bạn")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                Text(ownSt != nil ? "Đang hiện" : "Chạm đổi")
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.accent)
                            }
                            Spacer()
                            Image(systemName: "pencil")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }

                        HStack(spacing: 6) {
                            Image(systemName: ownSt?.preset.symbolName ?? "plus.circle")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                            Text(ownText)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ownSt != nil ? UsTwoTheme.textPrimary : UsTwoTheme.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer(minLength: 0)

                        Divider().overlay(UsTwoTheme.divider.opacity(0.8))

                        personWeatherStrip(
                            weather: weatherService.current,
                            placeholder: ownWeatherPlaceholder
                        )
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
                    .background(UsTwoTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(UsTwoTheme.divider, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                // Partner Status Tile (1-tap detail)
                Button {
                    UsTwoHaptics.light()
                    showPartnerDetailSheet = true
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            AvatarBadgeView(
                                initials: String(env.partnerDisplayLabel.prefix(1)),
                                imageData: env.resolvedPartnerAvatarData,
                                size: 32,
                                accent: UsTwoTheme.accent
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(env.partnerDisplayLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .lineLimit(1)
                                if let bat = partnerSt?.batteryLevel, bat >= 0 && bat <= 100 {
                                    Text("Pin \(bat)%\(partnerSt?.isCharging == true ? " ⚡" : "")")
                                        .font(.caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(UsTwoTheme.sage)
                                } else if let updated = partnerSt?.updatedAt {
                                    Text(formatTimeHHmm(updated))
                                        .font(.caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                } else {
                                    Text("Trạng thái")
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }
                            Spacer()
                        }

                        HStack(spacing: 6) {
                            Image(systemName: partnerSt?.preset.symbolName ?? "circle.dashed")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(partnerSt != nil ? UsTwoTheme.sage : UsTwoTheme.textSecondary)
                            Text(partnerText)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(partnerSt != nil ? UsTwoTheme.textPrimary : UsTwoTheme.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer(minLength: 0)

                        Divider().overlay(UsTwoTheme.divider.opacity(0.8))

                        personWeatherStrip(
                            weather: weatherService.partnerCurrent,
                            placeholder: partnerCoordinate != nil ? "Đang lấy thời tiết..." : "Chưa có vị trí"
                        )
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
                    .background(UsTwoTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(UsTwoTheme.divider, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            // Focused 2-action emotional pulse bar (no redundancy with Chat / Khoảnh khắc tabs!)
            HStack(spacing: 8) {
                Button {
                    Task { await triggerMissPartner() }
                } label: {
                    HStack(spacing: 6) {
                        if isSendingMiss {
                            ProgressView()
                                .controlSize(.small)
                                .tint(UsTwoTheme.onAccent)
                        } else {
                            Image(systemName: "heart.fill")
                                .font(.caption.weight(.semibold))
                        }
                        Text(env.todayMissCount > 0 ? "Nhớ bạn (\(env.todayMissCount))" : "Nhớ bạn")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(UsTwoTheme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(UsTwoTheme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(UsTwoTactileButtonStyle())
                .disabled(isSendingMiss)

                Button {
                    UsTwoHaptics.light()
                    env.navigateToUs(.quickInteractions)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "hand.tap")
                            .font(.caption.weight(.semibold))
                        Text("Tương tác nhanh")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(UsTwoTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(UsTwoTheme.divider, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 4. Upcoming Calendar & Special Dates Card

    private var upcomingCalendarCard: some View {
        let items = Array(mergedUpcomingDates.prefix(3))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Lịch & Ngày sắp tới", systemImage: "calendar")
                    .font(UsTwoTheme.editorialTitle(18))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                Spacer()
                Button {
                    UsTwoHaptics.light()
                    env.navigateToUs(.calendarAndLists)
                } label: {
                    HStack(spacing: 2) {
                        Text("Xem lịch")
                            .font(.caption.weight(.semibold))
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(UsTwoTheme.accent)
                }
                .buttonStyle(.plain)
            }

            if items.isEmpty {
                Button {
                    env.navigateToUs(.calendarAndLists)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.title3)
                            .foregroundStyle(UsTwoTheme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Chưa có lịch hẹn sắp tới")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Text("Thêm ngày hẹn hò, sinh nhật hoặc ghi chú chung.")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            } else {
                VStack(spacing: 10) {
                    ForEach(items) { item in
                        Button {
                            env.navigateToUs(.calendarAndLists)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(spacing: 1) {
                                    Text(dayNumber(item.date))
                                        .font(.system(size: 17, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(item.isSpecial ? UsTwoTheme.accent : UsTwoTheme.textPrimary)
                                    Text(shortMonthLabel(item.date))
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                .frame(width: 44, height: 44)
                                .background(item.isSpecial ? UsTwoTheme.accentSoft : UsTwoTheme.surfaceElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                        .lineLimit(1)
                                    Text(item.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                Text(countdownBadgeText(item.daysRemaining))
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(item.daysRemaining <= 3 ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(item.daysRemaining <= 3 ? UsTwoTheme.accent : UsTwoTheme.accentSoft)
                                    .clipShape(Capsule())
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .usTwoCard(cornerRadius: 18, padding: 16)
    }

    // MARK: - 5. Today's Daily Question Card (Paired / SumOne style)

    private var dailyQuestionCard: some View {
        let stateLabel: String = {
            guard let q = dailyQuestion else { return "Mở câu hỏi hôm nay" }
            if q.revealed { return "Cả hai đã mở khóa" }
            if q.selfAnswer != nil { return "Đang chờ \(env.partnerDisplayLabel) trả lời" }
            return "Chạm để trả lời"
        }()

        return Button {
            UsTwoHaptics.light()
            env.navigateToUs(.dailyQuestion)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Câu hỏi hôm nay", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                    Spacer()
                    Text(stateLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(dailyQuestion?.revealed == true ? UsTwoTheme.sage : UsTwoTheme.textSecondary)
                }

                Text(dailyQuestion?.promptVi ?? "Hôm nay có điều nhỏ bé nào khiến hai bạn mỉm cười?")
                    .font(UsTwoTheme.editorialTitle(17))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)

                HStack {
                    Text(dailyQuestion?.selfAnswer == nil ? "Viết câu trả lời của bạn" : "Xem câu trả lời của hai bạn")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                    Image(systemName: "arrow.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(UsTwoTheme.accent)
                    Spacer()
                }
            }
            .usTwoCard(cornerRadius: 18, padding: 16)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 6. Latest Locket Moment Shortcut Card (Routes to Tab 3 Khoảnh khắc)

    private var latestMomentShortcutCard: some View {
        let latest = env.partnerMoments.first ?? env.moments.first

        return Button {
            UsTwoHaptics.light()
            if let latest {
                env.selectedHomeMomentId = latest.id
            }
            env.selectedTab = .capture
        } label: {
            HStack(spacing: 12) {
                if let latest {
                    MomentImageView(moment: latest, contentMode: .fill, autoplayVideo: false)
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    ZStack {
                        UsTwoTheme.accentSoft
                        Image(systemName: "camera.aperture")
                            .font(.title3)
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Khoảnh khắc")
                            .font(UsTwoTheme.editorialTitle(17))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        if env.unseenPartnerMomentCount > 0 {
                            Text("\(env.unseenPartnerMomentCount) mới")
                                .font(.caption2.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(UsTwoTheme.onAccent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(UsTwoTheme.accent)
                                .clipShape(Capsule())
                        }
                    }

                    if let latest {
                        let sender = latest.senderId == env.activeUserId ? "Bạn" : env.partnerDisplayLabel
                        let cleanCap = StyledCaption.parse(latest.caption)?.text
                        Text(cleanCap?.isEmpty == false ? "\(sender): \(cleanCap!)" : "\(sender) · \(formatTimeHHmm(latest.createdAt))")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineLimit(1)
                    } else {
                        Text("Chụp ảnh hoặc quay video 15s chia sẻ ngay")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            .usTwoCard(cornerRadius: 18, padding: 14)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home_unseen_button")
    }

    // MARK: - Data & Calendar Math Helpers

    private var mergedUpcomingDates: [CountdownItem] {
        let tzId = env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tzId) ?? .current
        let todayStart = cal.startOfDay(for: env.clock.now)
        var results: [CountdownItem] = []

        // 1. Next Anniversary (adapts dynamically to the couple's custom counter label)
        if let start = env.couple?.startDate,
           let nextAnniv = CoupleCalendarMath.nextAnniversary(from: start, now: env.clock.now, timeZoneIdentifier: tzId) {
            let days = max(0, cal.dateComponents([.day], from: todayStart, to: cal.startOfDay(for: nextAnniv)).day ?? 0)
            results.append(CountdownItem(
                id: "anniv",
                title: CoupleCalendarMath.anniversaryTitle(for: env.couple?.dayCounterLabel),
                subtitle: "Ngày đặc biệt của hai bạn",
                date: nextAnniv,
                daysRemaining: days,
                symbolName: "heart.fill",
                isSpecial: true
            ))
        }

        // 2. Partner & Self Birthdays
        if let pb = env.couple?.partnerBirthday,
           let nextPB = nextAnnualOccurrence(of: pb, from: todayStart, cal: cal) {
            let days = max(0, cal.dateComponents([.day], from: todayStart, to: cal.startOfDay(for: nextPB)).day ?? 0)
            results.append(CountdownItem(
                id: "partner-bday",
                title: "Sinh nhật \(env.partnerDisplayLabel)",
                subtitle: "Đừng quên chuẩn bị điều bất ngờ",
                date: nextPB,
                daysRemaining: days,
                symbolName: "birthday.cake.fill",
                isSpecial: true
            ))
        }
        if let sb = env.couple?.selfBirthday,
           let nextSB = nextAnnualOccurrence(of: sb, from: todayStart, cal: cal) {
            let days = max(0, cal.dateComponents([.day], from: todayStart, to: cal.startOfDay(for: nextSB)).day ?? 0)
            results.append(CountdownItem(
                id: "self-bday",
                title: "Sinh nhật của bạn",
                subtitle: "Ngày đặc biệt",
                date: nextSB,
                daysRemaining: days,
                symbolName: "gift.fill",
                isSpecial: true
            ))
        }

        // 3. Shared Calendar Events
        for ev in upcomingEvents where ev.startsAt >= todayStart {
            let days = max(0, cal.dateComponents([.day], from: todayStart, to: cal.startOfDay(for: ev.startsAt)).day ?? 0)
            let sub: String = {
                if let place = ev.placeName, !place.isEmpty { return "\(formatTimeHHmm(ev.startsAt)) · \(place)" }
                if let note = ev.notes, !note.isEmpty { return note }
                return formatTimeHHmm(ev.startsAt)
            }()
            results.append(CountdownItem(
                id: "ev-\(ev.id.uuidString)",
                title: ev.title,
                subtitle: sub,
                date: ev.startsAt,
                daysRemaining: days,
                symbolName: "calendar",
                isSpecial: false
            ))
        }

        return results.sorted { $0.daysRemaining < $1.daysRemaining }
    }

    private func nextAnnualOccurrence(of date: Date, from todayStart: Date, cal: Calendar) -> Date? {
        let comps = cal.dateComponents([.month, .day], from: date)
        guard let m = comps.month, let d = comps.day else { return nil }
        let year = cal.component(.year, from: todayStart)
        for offset in 0...1 {
            let y = year + offset
            let day = (m == 2 && d == 29 && !(y % 4 == 0 && (y % 100 != 0 || y % 400 == 0))) ? 28 : d
            if let candidate = cal.date(from: DateComponents(year: y, month: m, day: day)), candidate >= todayStart {
                return candidate
            }
        }
        return nil
    }

    private var partnerCoordinate: CLLocationCoordinate2D? {
        guard let p = env.locationService.partnerLocation,
              LocationPrivacyService.isPartnerFixAuthorized(p, now: env.clock.now),
              let lat = p.latitude, let lng = p.longitude else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    @ViewBuilder
    private func personWeatherStrip(weather: WeatherSnapshot?, placeholder: String) -> some View {
        if let w = weather {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: w.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("\(w.temperatureC)°C")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Text("· \(w.descriptionVi)")
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(1)
                }
                if let place = w.placeName, !place.isEmpty {
                    HStack(spacing: 3) {
                        Image(systemName: "mappin")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        Text(place)
                            .font(.caption2)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
        } else {
            HStack(spacing: 5) {
                Image(systemName: "cloud.sun")
                    .font(.caption2)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                Text(placeholder)
                    .font(.caption2)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .lineLimit(1)
            }
        }
    }

    private var ownWeatherPlaceholder: String {
        switch env.locationService.authorizationStatus {
        case .denied, .restricted:
            return "Chưa cấp quyền vị trí"
        default:
            return "Đang định vị..."
        }
    }

    private func refreshBothWeathers(force: Bool) async {
        // Sequential to avoid Apple CLGeocoder throttling when resolving two places at once
        await weatherService.refreshIfNeeded(
            coordinate: env.locationService.lastOwnFix?.coordinate,
            force: force
        )
        await refreshPartnerWeather(force: force)
    }

    private func refreshPartnerWeather(force: Bool) async {
        await weatherService.refreshPartnerIfNeeded(
            coordinate: partnerCoordinate,
            fallbackPlaceName: env.locationService.partnerLocation?.placeLabel,
            force: force
        )
    }

    private func refreshDashboardData() async {
        guard let cid = env.couple?.id, !isLoadingDashboard else { return }
        isLoadingDashboard = true
        defer { isLoadingDashboard = false }

        async let eventsTask = try? env.gateway.fetchCalendarEvents(coupleId: cid)
        async let questionTask = try? env.gateway.fetchDailyQuestion(coupleId: cid, date: env.clock.now)
        async let partnerLocTask: Void = env.locationService.refreshPartnerLocation()
        if let fetchedEvents = await eventsTask {
            upcomingEvents = fetchedEvents.sorted { $0.startsAt < $1.startsAt }
        }
        if let q = await questionTask {
            dailyQuestion = q
        }
        await partnerLocTask
    }

    private func triggerMissPartner() async {
        guard let cid = env.couple?.id else { return }
        isSendingMiss = true
        defer { isSendingMiss = false }
        UsTwoHaptics.medium()
        do {
            let res = try await env.gateway.sendTouch(
                coupleId: cid,
                clientEventId: "miss-\(UUID().uuidString.lowercased())",
                kind: "miss",
                note: nil
            )
            env.todayMissCount = max(env.todayMissCount + 1, res.todayMissCount)
            withAnimation(UsTwoTheme.quickAnimation) {
                missToast = res.matched
                    ? "Hai bạn vừa cùng nhớ nhau!"
                    : "Đã gửi tín hiệu nhớ \(env.partnerDisplayLabel)."
            }
            UsTwoHaptics.success()
            Task {
                try? await Task.sleep(for: .seconds(3.0))
                withAnimation(.easeOut(duration: 0.25)) {
                    missToast = nil
                }
            }
        } catch {
            withAnimation(UsTwoTheme.quickAnimation) {
                missToast = "Chưa gửi được lúc này: \(error.localizedDescription)"
            }
        }
    }

    private func timeOfDayGreeting(for date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        let hour = cal.component(.hour, from: date)
        switch hour {
        case 5..<11: return "Chào buổi sáng"
        case 11..<14: return "Buổi trưa an lành"
        case 14..<18: return "Buổi chiều nhẹ nhàng"
        case 18..<22: return "Buổi tối ấm áp"
        default: return "Đêm bình yên"
        }
    }

    private func formattedFullDate(for date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "EEEE, d 'tháng' M"
        let raw = fmt.string(from: date)
        return raw.prefix(1).uppercased() + raw.dropFirst()
    }

    private func formattedShortDayMonthYear(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "dd/MM/yyyy"
        return fmt.string(from: date)
    }

    private func formatTimeHHmm(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    private func dayNumber(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "dd"
        return fmt.string(from: date)
    }

    private func shortMonthLabel(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "'Th'M"
        return fmt.string(from: date)
    }

    private func countdownBadgeText(_ days: Int) -> String {
        if days == 0 { return "Hôm nay" }
        if days == 1 { return "Ngày mai" }
        return "Còn \(days) ngày"
    }

    private func formatDurationBreakdown(from start: Date, to now: Date, tzId: String) -> String? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tzId) ?? .current
        let s = cal.startOfDay(for: start)
        let n = cal.startOfDay(for: now)
        guard n >= s else { return nil }
        let comps = cal.dateComponents([.year, .month, .day], from: s, to: n)
        var parts: [String] = []
        if let y = comps.year, y > 0 { parts.append("\(y) năm") }
        if let m = comps.month, m > 0 { parts.append("\(m) tháng") }
        if let d = comps.day, d > 0 || parts.isEmpty { parts.append("\(d) ngày") }
        return parts.joined(separator: " · ")
    }
}

/// Reusable authorized moment photo & video loader with strict mediaId cancellation & stale-result protection (V6 Section 4.2).
public struct MomentImageView: View {
    @Environment(AppEnvironment.self) private var env
    let moment: MomentItem
    let contentMode: ContentMode
    let autoplayVideo: Bool
    let onLoadedChange: ((Bool) -> Void)?
    @State private var loadedData: Data?
    @State private var loadedMediaId: UUID?
    @State private var videoPosterImage: UIImage?
    @State private var cachedVideoURL: URL?
    @State private var isVideoMuted: Bool = true

    public init(
        moment: MomentItem,
        contentMode: ContentMode = .fill,
        autoplayVideo: Bool = false,
        onLoadedChange: ((Bool) -> Void)? = nil
    ) {
        self.moment = moment
        self.contentMode = contentMode
        self.autoplayVideo = autoplayVideo
        self.onLoadedChange = onLoadedChange
    }

    private var activeData: Data? {
        if loadedMediaId == moment.mediaId, let loadedData { return loadedData }
        if let thumb = moment.localThumbnailData { return thumb }
        return env.mediaCache[moment.mediaId]
    }

    private func ensureTempVideoURL(for data: Data) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ustwo_media_\(moment.mediaId.uuidString.lowercased()).mp4")
        if !FileManager.default.fileExists(atPath: url.path) {
            try? data.write(to: url, options: .atomic)
        }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                UsTwoTheme.surfaceElevated

                if let data = activeData {
                    if CameraMediaProcessor.isMP4VideoData(data) {
                        if autoplayVideo, let url = cachedVideoURL ?? ensureTempVideoURL(for: data) {
                            ZStack(alignment: .topLeading) {
                                SquareVideoLoopView(videoURL: url, isMuted: isVideoMuted)
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .clipped()

                                Button {
                                    UsTwoHaptics.light()
                                    isVideoMuted.toggle()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: isVideoMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                            .font(.system(size: 11, weight: .semibold))
                                        Text("Video")
                                            .font(.system(size: 11, weight: .semibold))
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Color.black.opacity(0.54))
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .padding(12)
                            }
                        } else {
                            ZStack {
                                if let poster = videoPosterImage {
                                    Image(uiImage: poster)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: geo.size.width, height: geo.size.height)
                                        .clipped()
                                } else {
                                    Color.black.opacity(0.85)
                                }
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: min(36, geo.size.width * 0.34)))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                            }
                        }
                    } else if let uiImage = UIImage(data: data) {
                        if contentMode == .fit {
                            let containerRatio = geo.size.width / max(geo.size.height, 1)
                            let imageRatio = uiImage.size.width / max(uiImage.size.height, 1)
                            let relativeDiff = abs(imageRatio - containerRatio) / max(containerRatio, 0.01)

                            if relativeDiff <= 0.28 {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .clipped()
                            } else {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .blur(radius: 26)
                                    .scaleEffect(1.08)
                                    .overlay(Color.black.opacity(0.14))
                                    .clipped()

                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: geo.size.width, height: geo.size.height)
                            }
                        } else {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                        }
                    } else {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                } else {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .onAppear {
            if activeData != nil { onLoadedChange?(true) }
        }
        .task(id: moment.mediaId) {
            let expectedId = moment.mediaId
            videoPosterImage = nil
            cachedVideoURL = nil
            let resolved: Data?
            if let existing = moment.localThumbnailData ?? env.mediaCache[expectedId] {
                resolved = existing
            } else {
                loadedData = nil
                loadedMediaId = nil
                onLoadedChange?(false)
                resolved = await env.loadMediaData(mediaId: expectedId)
            }
            guard !Task.isCancelled, expectedId == moment.mediaId else { return }
            loadedMediaId = expectedId
            loadedData = resolved
            if let data = resolved, CameraMediaProcessor.isMP4VideoData(data) {
                cachedVideoURL = ensureTempVideoURL(for: data)
                if !autoplayVideo, let thumbBytes = CameraMediaProcessor.extractVideoThumbnailData(fromMP4Data: data, maxDimension: 320) {
                    videoPosterImage = UIImage(data: thumbBytes)
                }
            }
            onLoadedChange?(resolved != nil)
        }
    }
}

/// Full-screen zoomable photo / native video viewer separating View vs Reply vs Save to Journal (U02 / U28 / V6-07).
public struct MomentFullScreenView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let moment: MomentItem
    @State private var savedToJournal = false
    @State private var zoomScale: CGFloat = 1.0
    @State private var fullScreenPlayer: AVPlayer?

    public init(moment: MomentItem) {
        self.moment = moment
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer()
                if let player = fullScreenPlayer {
                    VideoPlayer(player: player)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onAppear { player.play() }
                        .onDisappear { player.pause() }
                } else {
                    MomentImageView(moment: moment, contentMode: .fit)
                        .scaleEffect(zoomScale)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { val in zoomScale = min(max(1.0, val), 3.0) }
                                .onEnded { _ in withAnimation { if zoomScale < 1.15 { zoomScale = 1.0 } } }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 10) {
                    let sender = moment.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
                    Text("\(sender) · \(moment.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                    if let styled = StyledCaption.parse(moment.caption) {
                        Text(styled.text)
                            .font(styled.fontStyle.swiftUIFont(size: 19))
                            .foregroundStyle(styled.color)
                    }
                    HStack(spacing: 12) {
                        Button {
                            dismiss()
                            env.replyToMoment(moment)
                        } label: {
                            Label("Trả lời", systemImage: "arrowshape.turn.up.left")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                .background(UsTwoTheme.accent)
                                .foregroundStyle(UsTwoTheme.onAccent)
                                .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                        }

                        Button {
                            Task { await saveAsJournal() }
                        } label: {
                            Label(savedToJournal ? "Đã lưu nhật ký" : "Lưu nhật ký", systemImage: savedToJournal ? "checkmark" : "book")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                .background(.white.opacity(0.16))
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                        }
                        .disabled(savedToJournal)
                    }
                }
                .padding(16)
            }
            .background(Color.black.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") {
                        fullScreenPlayer?.pause()
                        dismiss()
                    }
                    .foregroundStyle(.white)
                }
            }
            .task(id: moment.mediaId) {
                var data = moment.localThumbnailData ?? env.mediaCache[moment.mediaId]
                if data == nil {
                    data = await env.loadMediaData(mediaId: moment.mediaId)
                }
                if let data, CameraMediaProcessor.isMP4VideoData(data) {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("ustwo_media_\(moment.mediaId.uuidString.lowercased()).mp4")
                    if !FileManager.default.fileExists(atPath: url.path) {
                        try? data.write(to: url, options: .atomic)
                    }
                    if FileManager.default.fileExists(atPath: url.path) {
                        fullScreenPlayer = AVPlayer(url: url)
                    }
                }
            }
            .onDisappear {
                fullScreenPlayer?.pause()
                fullScreenPlayer = nil
            }
        }
    }

    private func saveAsJournal() async {
        guard let cid = env.couple?.id, let uid = env.activeUserId else { return }
        let cleanCaption = StyledCaption.parse(moment.caption)?.text ?? ""
        let entry = JournalEntryItem(
            id: UUID(), authorId: uid,
            title: cleanCaption.isEmpty ? "Khoảnh khắc đáng nhớ" : cleanCaption,
            entryDate: moment.createdAt, body: cleanCaption,
            mediaId: moment.mediaId, placeName: nil, isReference: true
        )
        try? await env.gateway.saveJournalEntry(coupleId: cid, entry: entry)
        savedToJournal = true
    }
}

/// Authorized Partner Quick Detail Sheet (opened when tapping partner avatar on Home or Moments).
public struct PartnerQuickDetailSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 56,
                            accent: UsTwoTheme.accent
                        )
                        VStack(alignment: .leading, spacing: 4) {
                            Text(env.partnerDisplayLabel)
                                .font(UsTwoTheme.editorialTitle(22))
                            if let displayStatus = AppEnvironment.formatStatusDisplay(env.activePartnerStatus) {
                                Text(displayStatus)
                                    .font(.subheadline)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            } else {
                                Text("Chưa đặt trạng thái hiện tại")
                                    .font(.subheadline)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }

                if let st = env.activePartnerStatus, let bat = st.batteryLevel, bat >= 0 && bat <= 100 {
                    Section("Thông tin được chia sẻ") {
                        Label("Pin hiện tại: \(bat)%\(st.isCharging == true ? " (đang sạc)" : "")", systemImage: st.isCharging == true ? "battery.100.bolt" : "battery.75")
                        if let act = st.activityLabel, !act.isEmpty {
                            Label("Hoạt động: \(act)", systemImage: "figure.walk")
                        }
                    }
                }

                Section {
                    Button {
                        dismiss()
                        env.navigateToUs(.profileHub)
                    } label: {
                        Label("Mở hồ sơ của \(env.partnerDisplayLabel)", systemImage: "person.text.rectangle")
                    }
                    Button {
                        dismiss()
                        env.navigateToUs(.quickInteractions)
                    } label: {
                        Label("Gửi tương tác & Chạm đồng thời", systemImage: "hand.tap")
                    }
                }
            }
            .navigationTitle(env.partnerDisplayLabel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}

/// Streamlined Status Composer (no expiry clutter, no sleep link, real DB delete, shows preset + optional note).
public struct StatusComposerSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var preset: StatusPreset = .free
    @State private var customText = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section("Trạng thái hiện tại của bạn") {
                    Picker("Chọn trạng thái", selection: $preset) {
                        ForEach(StatusPreset.allCases) { p in
                            Label(p.labelVi, systemImage: p.symbolName).tag(p)
                        }
                    }
                    TextField("Ghi chú ngắn thêm (tùy chọn)", text: $customText)
                }

                if env.ownStatus != nil {
                    Section {
                        Button("Xóa trạng thái hiện tại", role: .destructive) {
                            Task { await deleteStatus() }
                        }
                        .disabled(isSaving)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).font(.footnote).foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }
            }
            .navigationTitle("Trạng thái của tôi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        Task { await saveStatus() }
                    }
                    .disabled(isSaving)
                }
            }
            .onAppear {
                if let existing = env.ownStatus {
                    preset = existing.preset
                    customText = existing.customText ?? ""
                }
            }
        }
    }

    private func deleteStatus() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            try await env.clearOwnStatus()
            UsTwoHaptics.success()
            dismiss()
        } catch {
            errorMessage = "Chưa xóa được trạng thái: \(error.localizedDescription)"
        }
    }

    private func saveStatus() async {
        guard let coupleId = env.couple?.id else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        UIDevice.current.isBatteryMonitoringEnabled = true
        let rawBat = UIDevice.current.batteryLevel
        let measuredBattery: Int? = (env.sharingSettings.shareBattery && rawBat >= 0) ? Int(rawBat * 100) : nil
        let trimmedNote = customText.trimmingCharacters(in: .whitespacesAndNewlines)
        let dto = PartnerStatusDTO(
            preset: preset,
            customText: trimmedNote.isEmpty ? nil : trimmedNote,
            moodEmoji: nil,
            expiresAt: nil,
            batteryLevel: measuredBattery,
            isCharging: env.sharingSettings.shareCharging && rawBat >= 0 ? (UIDevice.current.batteryState == .charging) : nil,
            batteryMeasuredAt: measuredBattery != nil ? env.clock.now : nil,
            activityLabel: nil,
            lastActiveAt: env.sharingSettings.shareLastActive ? env.clock.now : nil,
            updatedAt: env.clock.now
        )
        do {
            try await env.gateway.updateOwnStatus(coupleId: coupleId, status: dto)
            env.ownStatus = dto
            UsTwoHaptics.success()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Inline editor for Couple Name, Start Date, and Customizable Counter Label directly from Tab 1 Hero Card.
private struct CoupleHeroEditSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    @State private var coupleName = ""
    @State private var counterLabel = CoupleCalendarMath.defaultCounterLabel
    @State private var hasStartDate = true
    @State private var startDate = Date()
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Tên hiển thị của hai bạn") {
                    TextField("VD: An & Bình", text: $coupleName)
                }

                Section(
                    header: Text("Nhãn bộ đếm ngày"),
                    footer: Text("Hiển thị đồng bộ trên Hôm nay, Lịch chung và Widget (mặc định: \"\(CoupleCalendarMath.defaultCounterLabel)\").")
                ) {
                    TextField("VD: ngày quen nhau", text: $counterLabel)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CoupleCalendarMath.suggestedCounterLabels, id: \.self) { suggestion in
                                let selected = counterLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == suggestion.lowercased()
                                Button {
                                    UsTwoHaptics.light()
                                    counterLabel = suggestion
                                } label: {
                                    Text(suggestion)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(selected ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(selected ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Ngày bắt đầu") {
                    Toggle("Đếm ngày", isOn: $hasStartDate)
                        .tint(UsTwoTheme.accent)
                    if hasStartDate {
                        DatePicker("Ngày bắt đầu", selection: $startDate, displayedComponents: .date)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }
            }
            .navigationTitle("Chỉnh sửa bộ đếm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Đang lưu..." : "Lưu") {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                }
            }
            .onAppear {
                if let couple = env.couple {
                    coupleName = couple.relationshipName
                    counterLabel = couple.dayCounterLabel
                    hasStartDate = couple.startDate != nil
                    startDate = couple.startDate ?? env.clock.now
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        guard let couple = env.couple else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let finalName = coupleName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = finalName.isEmpty ? "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)" : finalName
        let resolvedLabel = CoupleCalendarMath.normalizedCounterLabel(counterLabel)
        let chosenDate = hasStartDate ? startDate : nil

        do {
            try await env.gateway.updateCoupleInfo(
                coupleId: couple.id,
                name: resolvedName,
                startDate: chosenDate,
                timezone: couple.timezone,
                dayCounterLabel: resolvedLabel
            )
            env.couple?.relationshipName = resolvedName
            env.couple?.startDate = chosenDate
            env.couple?.dayCounterLabel = resolvedLabel
            env.updateWidgetSnapshot()
            UsTwoHaptics.success()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
