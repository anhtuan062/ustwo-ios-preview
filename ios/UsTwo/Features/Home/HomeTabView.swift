import AVFoundation
import AVKit
import CoreLocation
import Photos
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var weatherService = HomeWeatherService()
    @State private var upcomingEvents: [CalendarEventItem] = []
    @State private var dailyQuestion: DailyQuestionReveal?
    @State private var showStatusSheet = false
    @State private var showPartnerDetailSheet = false
    @State private var showCoupleEditSheet = false
    @State private var showQuickAddEventSheet = false
    @State private var quickAddDefaultsToAnniversary = false
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var isUpdatingCover = false
    @State private var coverError: String?
    @State private var isSendingMiss = false
    @State private var missToast: String?
    @State private var isLoadingDashboard = false

    // V11 Interactive Hero Animation & Month Calendar state
    @State private var heroPulseActive = false
    @State private var heartBurstTrigger = 0
    @State private var displayedMonth: Date = Date()
    @State private var selectedCalendarDate: Date = Date()
    @State private var editingCalendarEvent: CalendarEventItem?
    @State private var pendingDeleteCalendarEvent: CalendarEventItem?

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

                        if let recentTouch = env.latestRecentPartnerTouch(withinSeconds: 2 * 3600) {
                            let desc = ScreenTouchDescriptor.descriptor(for: recentTouch.kind)
                            let trimmedNote = recentTouch.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            Button {
                                UsTwoHaptics.light()
                                env.incomingScreenTouch = recentTouch
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: desc.symbolName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(width: 34, height: 34)
                                        .background(UsTwoTheme.accentSoft)
                                        .clipShape(Circle())
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(trimmedNote.isEmpty
                                             ? "\(env.partnerDisplayLabel) \(desc.incomingHeadline)"
                                             : "\(env.partnerDisplayLabel) dán giấy nhớ lên màn hình")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.textPrimary)
                                            .lineLimit(1)
                                        Text(trimmedNote.isEmpty ? "Chạm để xem lại hiệu ứng" : "“\(trimmedNote)”")
                                            .font(.caption2)
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Text("Xem lại")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(UsTwoTheme.accentSoft)
                                        .clipShape(Capsule())
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(Color(red: 0.99, green: 0.96, blue: 0.89))
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(UsTwoTheme.accent.opacity(0.24), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }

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

                        homeMonthCalendarCard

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
            .sheet(isPresented: $showQuickAddEventSheet) {
                QuickAddCalendarEventSheet(
                    initialDate: selectedCalendarDate,
                    editingEvent: nil,
                    defaultIsAnniversary: quickAddDefaultsToAnniversary
                ) { created, reminderScheduled in
                    handleSavedCalendarEvent(created, isEdit: false, reminderScheduled: reminderScheduled)
                }
            }
            .sheet(item: $editingCalendarEvent) { target in
                QuickAddCalendarEventSheet(
                    initialDate: target.startsAt,
                    editingEvent: target,
                    defaultIsAnniversary: target.eventKind == "anniversary"
                ) { updated, reminderScheduled in
                    handleSavedCalendarEvent(updated, isEdit: true, reminderScheduled: reminderScheduled)
                }
            }
            .confirmationDialog(
                "Xóa ghi chú lịch này?",
                isPresented: Binding(
                    get: { pendingDeleteCalendarEvent != nil },
                    set: { if !$0 { pendingDeleteCalendarEvent = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Xóa", role: .destructive) {
                    if let ev = pendingDeleteCalendarEvent {
                        pendingDeleteCalendarEvent = nil
                        Task { await deleteCalendarEvent(ev) }
                    }
                }
                Button("Hủy", role: .cancel) { pendingDeleteCalendarEvent = nil }
            } message: {
                if let ev = pendingDeleteCalendarEvent {
                    Text("\"\(ev.title)\" sẽ bị xóa khỏi lịch chung và hủy nhắc nhở.")
                }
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
                displayedMonth = env.clock.now
                selectedCalendarDate = env.clock.now
                if !reduceMotion {
                    withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                        heroPulseActive = true
                    }
                }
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

    // MARK: - 1. Time, Greeting, Date & 1-Tap Cover Picker Header

    private var todayHeaderSection: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            HStack(alignment: .bottom, spacing: 10) {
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
                        .font(UsTwoTheme.editorialDisplay(25))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }

                Spacer(minLength: 4)

                PhotosPicker(selection: $coverPickerItem, matching: .images) {
                    HStack(spacing: 5) {
                        if isUpdatingCover {
                            ProgressView()
                                .controlSize(.small)
                                .tint(UsTwoTheme.accent)
                        } else {
                            Image(systemName: "photo.badge.plus")
                                .font(.caption.weight(.semibold))
                            Text("Đổi bìa")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(UsTwoTheme.surface)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isUpdatingCover)
                .accessibilityLabel("Đổi ảnh bìa đôi")
            }
        }
    }

    // MARK: - 2. V11 Symmetric 2-Avatar Couple Hero (Cover + Day Counter + Live Status + GPS Weather + Subtle Effects)

    private var coupleHeroCard: some View {
        let tz = env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        let start = env.couple?.startDate
        let loveDays = start.flatMap { CoupleCalendarMath.loveDayCount(startDate: $0, now: env.clock.now, timeZoneIdentifier: tz) }
        let counterLabel = CoupleCalendarMath.normalizedCounterLabel(env.couple?.dayCounterLabel)
        let breakdown = start.flatMap { formatDurationBreakdown(from: $0, to: env.clock.now, tzId: tz) }
        let coupleDisplayName = env.couple?.relationshipName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? env.couple!.relationshipName
            : "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)"

        let ownSt = env.activeOwnStatus
        let partnerSt = env.activePartnerStatus
        let ownStatusText = AppEnvironment.formatStatusDisplay(ownSt) ?? "Đặt trạng thái"
        let partnerStatusText = AppEnvironment.formatStatusDisplay(partnerSt) ?? "Chưa đặt"

        let distText: String? = {
            guard let meters = LocationPrivacyService.safeDistanceMeters(
                ownLocation: env.locationService.lastOwnFix,
                partner: env.locationService.partnerLocation,
                now: env.clock.now
            ) else { return nil }
            return meters < 1000 ? "Cách ~\(Int(meters)) m" : String(format: "Cách ~%.1f km", meters / 1000.0)
        }()

        return VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 14) {
                    // Top Row: Couple Name Pill + Real Distance (or Start Date) Pill
                    HStack(spacing: 8) {
                        Button {
                            UsTwoHaptics.light()
                            showCoupleEditSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Text(coupleDisplayName)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Image(systemName: "pencil")
                                    .font(.system(size: 10, weight: .semibold))
                                    .opacity(0.8)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                            .background(Color.black.opacity(0.32))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 4)

                        if let distText {
                            HStack(spacing: 4) {
                                Image(systemName: "location.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(distText)
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(.white.opacity(0.95))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(Color.black.opacity(0.32))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.20), lineWidth: 0.8))
                        } else if let start {
                            Text("Từ \(formattedShortDayMonthYear(start))")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white.opacity(0.88))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5.5)
                                .background(Color.black.opacity(0.28))
                                .clipShape(Capsule())
                        }
                    }

                    // Center Stage: Symmetric 2 Avatars (Left & Right) + Day Counter (Middle)
                    HStack(alignment: .top, spacing: 6) {
                        // LEFT COLUMN: Self Avatar + 1-Tap Status + Live GPS Weather
                        Button {
                            UsTwoHaptics.light()
                            showStatusSheet = true
                        } label: {
                            VStack(spacing: 6) {
                                ZStack(alignment: .bottomTrailing) {
                                    // Breathing glow halo when status active
                                    Circle()
                                        .stroke(
                                            LinearGradient(
                                                colors: [Color(red: 1.0, green: 0.82, blue: 0.78), Color.white.opacity(0.9)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: 2.5
                                        )
                                        .frame(width: 66, height: 66)
                                        .scaleEffect(ownSt != nil && heroPulseActive ? 1.08 : 1.0)
                                        .opacity(ownSt != nil && heroPulseActive ? 0.55 : 0.92)

                                    AvatarBadgeView(
                                        initials: String(env.selfDisplayLabel.prefix(1)),
                                        imageData: env.resolvedSelfAvatarData,
                                        size: 60,
                                        accent: UsTwoTheme.accent,
                                        borderColor: .white.opacity(0.9),
                                        borderWidth: 2
                                    )
                                    .frame(width: 66, height: 66)

                                    Image(systemName: "pencil")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(width: 20, height: 20)
                                        .background(Color.white)
                                        .clipShape(Circle())
                                        .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
                                }

                                Text("Bạn")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)

                                // 1-Tap Status Glass Pill
                                HStack(spacing: 3.5) {
                                    Image(systemName: ownSt?.preset.symbolName ?? "plus.circle")
                                        .font(.system(size: 10, weight: .semibold))
                                    Text(ownStatusText)
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.76)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.20))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 0.8))

                                heroWeatherBadge(
                                    weather: weatherService.current,
                                    placeholder: ownWeatherPlaceholder
                                )
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Trạng thái của bạn: \(ownStatusText)")

                        // CENTER COLUMN: Animated Heartbeat Bridge + Big Editorial Day Counter
                        Button {
                            UsTwoHaptics.light()
                            showCoupleEditSheet = true
                        } label: {
                            VStack(spacing: 4) {
                                HStack(spacing: 4) {
                                    Rectangle()
                                        .fill(
                                            LinearGradient(
                                                colors: [.white.opacity(0.1), .white.opacity(0.85)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(height: 1.2)
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.76))
                                        .scaleEffect(heroPulseActive ? 1.18 : 0.94)
                                        .shadow(color: Color(red: 1.0, green: 0.55, blue: 0.65).opacity(0.65), radius: 6)
                                    Rectangle()
                                        .fill(
                                            LinearGradient(
                                                colors: [.white.opacity(0.85), .white.opacity(0.1)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(height: 1.2)
                                }
                                .padding(.top, 18)
                                .padding(.bottom, 2)

                                if let days = loveDays {
                                    Text("\(days)")
                                        .font(UsTwoTheme.editorialDisplay(40))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                        .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.72)

                                    Text(counterLabel)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color(red: 1.0, green: 0.93, blue: 0.84))
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)

                                    if let breakdown {
                                        Text(breakdown)
                                            .font(.caption2)
                                            .foregroundStyle(.white.opacity(0.78))
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                    }
                                } else {
                                    Image(systemName: "calendar.badge.plus")
                                        .font(.title2)
                                        .foregroundStyle(.white)
                                        .padding(.top, 4)
                                    Text("Đặt ngày\nbắt đầu")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white.opacity(0.95))
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .frame(width: 84)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Chỉnh sửa bộ đếm ngày \(counterLabel)")

                        // RIGHT COLUMN: Partner Avatar + Live Status + Battery + Live GPS Weather
                        Button {
                            UsTwoHaptics.light()
                            showPartnerDetailSheet = true
                        } label: {
                            VStack(spacing: 6) {
                                ZStack(alignment: .bottomTrailing) {
                                    Circle()
                                        .stroke(
                                            LinearGradient(
                                                colors: [Color(red: 0.68, green: 0.90, blue: 0.78), Color.white.opacity(0.9)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: 2.5
                                        )
                                        .frame(width: 66, height: 66)
                                        .scaleEffect(partnerSt != nil && heroPulseActive ? 1.08 : 1.0)
                                        .opacity(partnerSt != nil && heroPulseActive ? 0.55 : 0.92)

                                    AvatarBadgeView(
                                        initials: String(env.partnerDisplayLabel.prefix(1)),
                                        imageData: env.resolvedPartnerAvatarData,
                                        size: 60,
                                        accent: UsTwoTheme.sage,
                                        borderColor: .white.opacity(0.9),
                                        borderWidth: 2
                                    )
                                    .frame(width: 66, height: 66)

                                    if let bat = partnerSt?.batteryLevel, bat >= 0 && bat <= 100 {
                                        Text("\(bat)%\(partnerSt?.isCharging == true ? "⚡" : "")")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .monospacedDigit()
                                            .foregroundStyle(Color(red: 0.78, green: 0.96, blue: 0.85))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.black.opacity(0.70))
                                            .clipShape(Capsule())
                                            .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 0.7))
                                    }
                                }

                                Text(env.partnerDisplayLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)

                                // Partner Live Status Glass Pill
                                HStack(spacing: 3.5) {
                                    Image(systemName: partnerSt?.preset.symbolName ?? "circle.dashed")
                                        .font(.system(size: 10, weight: .semibold))
                                    Text(partnerStatusText)
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.76)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.20))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 0.8))

                                heroWeatherBadge(
                                    weather: weatherService.partnerCurrent,
                                    placeholder: partnerCoordinate != nil ? "Đang định vị" : "Chưa có vị trí"
                                )
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Trạng thái của \(env.partnerDisplayLabel): \(partnerStatusText)")
                    }

                    // Bottom Glass Action Bar inside Hero (Heartbeat + Send to Partner Screen)
                    HStack(spacing: 8) {
                        Button {
                            heartBurstTrigger += 1
                            Task { await triggerMissPartner() }
                        } label: {
                            HStack(spacing: 6) {
                                if isSendingMiss {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "heart.fill")
                                        .font(.caption.weight(.semibold))
                                }
                                Text(env.todayMissCount > 0 ? "Nhịp tim (\(env.todayMissCount))" : "Nhịp tim")
                                    .font(.footnote.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(UsTwoTheme.accent.opacity(0.92))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.white.opacity(0.20), lineWidth: 0.8)
                            )
                        }
                        .buttonStyle(UsTwoTactileButtonStyle())
                        .disabled(isSendingMiss)

                        Button {
                            UsTwoHaptics.light()
                            env.openScreenTouchComposer(initialTab: 0)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                    .font(.caption.weight(.semibold))
                                Text("Gửi lên màn hình")
                                    .font(.footnote.weight(.semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.86)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(Color.white.opacity(0.20))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.white.opacity(0.26), lineWidth: 0.8)
                            )
                        }
                        .buttonStyle(.plain)
                    }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 288)
            .background {
                Color.clear
                    .overlay {
                        if let coverData = env.resolvedCoupleCoverData, let coverImg = UIImage(data: coverData) {
                            Image(uiImage: coverImg)
                                .resizable()
                                .scaledToFill()
                        } else {
                            LinearGradient(
                                colors: [
                                    Color(red: 0.45, green: 0.14, blue: 0.20),
                                    Color(red: 0.30, green: 0.14, blue: 0.19),
                                    Color(red: 0.19, green: 0.11, blue: 0.14)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        }
                    }
                    .clipped()
                    .overlay {
                        if env.resolvedCoupleCoverData != nil {
                            LinearGradient(
                                colors: [
                                    Color.black.opacity(0.28),
                                    Color.black.opacity(0.44),
                                    Color.black.opacity(0.70)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                    }
                    .overlay {
                        // Subtle Ambient Bokeh Glow Spots (respects Reduce Motion)
                        GeometryReader { geo in
                            ZStack {
                                Circle()
                                    .fill(Color(red: 1.0, green: 0.87, blue: 0.72).opacity(heroPulseActive ? 0.36 : 0.14))
                                    .frame(width: 9, height: 9)
                                    .blur(radius: 1.2)
                                    .position(x: geo.size.width * 0.18, y: heroPulseActive ? 38 : 46)
                                Circle()
                                    .fill(Color(red: 1.0, green: 0.82, blue: 0.86).opacity(heroPulseActive ? 0.42 : 0.18))
                                    .frame(width: 7, height: 7)
                                    .blur(radius: 0.8)
                                    .position(x: geo.size.width * 0.82, y: heroPulseActive ? 54 : 44)
                                Circle()
                                    .fill(Color(red: 1.0, green: 0.90, blue: 0.76).opacity(heroPulseActive ? 0.30 : 0.12))
                                    .frame(width: 8, height: 8)
                                    .blur(radius: 1.5)
                                    .position(x: geo.size.width * 0.48, y: heroPulseActive ? 24 : 32)
                            }
                        }
                        .allowsHitTesting(false)
                    }
            }
            .overlay {
                // Floating Heart Burst overlay on "Nhớ bạn"
                HeroHeartBurstOverlay(trigger: heartBurstTrigger)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.white.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.10), radius: 14, y: 6)

            if let coverError {
                Text(coverError)
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.statusDanger)
                    .padding(.horizontal, 4)
            }
        }
    }

    @ViewBuilder
    private func heroWeatherBadge(weather: WeatherSnapshot?, placeholder: String) -> some View {
        if let w = weather {
            VStack(spacing: 1) {
                HStack(spacing: 3) {
                    Image(systemName: w.symbolName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color(red: 1.0, green: 0.90, blue: 0.72))
                    Text("\(w.temperatureC)°C")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
                Text(w.placeName ?? w.descriptionVi)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.80))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        } else {
            Text(placeholder)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    // MARK: - 3. V11 Interactive Month Calendar Card (Full Month + Dots + Selected Day Details + Quick Add)

    private struct HomeCalendarSpecial: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let symbolName: String
    }

    private var homeGregorianCal: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday first
        cal.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        return cal
    }

    private func holidays(on day: Date) -> [VietnameseHoliday] {
        VietnameseCalendarHolidays.holidays(on: day, timeZone: homeGregorianCal.timeZone)
    }

    private func lunarLabel(for day: Date) -> String {
        VietnameseCalendarHolidays.lunarDate(for: day, timeZone: homeGregorianCal.timeZone).shortLabel
    }

    private func specialMarkers(on day: Date) -> [HomeCalendarSpecial] {
        let cal = homeGregorianCal
        let dComp = cal.dateComponents([.month, .day], from: day)
        var out: [HomeCalendarSpecial] = []
        if let start = env.couple?.startDate {
            let sComp = cal.dateComponents([.month, .day], from: start)
            if sComp.month == dComp.month && sComp.day == dComp.day {
                out.append(HomeCalendarSpecial(
                    id: "anniv",
                    title: CoupleCalendarMath.anniversaryTitle(for: env.couple?.dayCounterLabel),
                    subtitle: "Ngày đặc biệt của hai bạn",
                    symbolName: "heart.fill"
                ))
            }
        }
        if let pb = env.couple?.partnerBirthday {
            let pComp = cal.dateComponents([.month, .day], from: pb)
            if pComp.month == dComp.month && pComp.day == dComp.day {
                out.append(HomeCalendarSpecial(
                    id: "partner-bday",
                    title: "Sinh nhật \(env.partnerDisplayLabel)",
                    subtitle: "Tự động từ Hồ sơ",
                    symbolName: "birthday.cake.fill"
                ))
            }
        }
        if let sb = env.couple?.selfBirthday {
            let sComp = cal.dateComponents([.month, .day], from: sb)
            if sComp.month == dComp.month && sComp.day == dComp.day {
                out.append(HomeCalendarSpecial(
                    id: "self-bday",
                    title: "Sinh nhật của bạn",
                    subtitle: "Tự động từ Hồ sơ",
                    symbolName: "gift.fill"
                ))
            }
        }
        return out
    }

    private func calendarEvents(on day: Date) -> [CalendarEventItem] {
        let cal = homeGregorianCal
        let targetMD = cal.dateComponents([.month, .day], from: day)
        return upcomingEvents.filter { ev in
            if ev.eventKind == "anniversary" {
                let evMD = cal.dateComponents([.month, .day], from: ev.startsAt)
                return evMD.month == targetMD.month && evMD.day == targetMD.day
            }
            return cal.isDate(ev.startsAt, inSameDayAs: day)
        }
        .sorted { lhs, rhs in
            if (lhs.eventKind == "anniversary") != (rhs.eventKind == "anniversary") {
                return lhs.eventKind == "anniversary"
            }
            return lhs.startsAt < rhs.startsAt
        }
    }

    private func daysUntilNextAnnual(of origin: Date) -> Int {
        let cal = homeGregorianCal
        let today = cal.startOfDay(for: env.clock.now)
        let md = cal.dateComponents([.month, .day], from: origin)
        let year = cal.component(.year, from: today)
        var comps = DateComponents(year: year, month: md.month, day: md.day)
        if let candidate = cal.date(from: comps), candidate >= today {
            return max(0, cal.dateComponents([.day], from: today, to: candidate).day ?? 0)
        }
        comps.year = year + 1
        if let nextYear = cal.date(from: comps) {
            return max(0, cal.dateComponents([.day], from: today, to: nextYear).day ?? 0)
        }
        return 0
    }

    private func annualAnniversarySummary(for ev: CalendarEventItem) -> String {
        let cal = homeGregorianCal
        let today = cal.startOfDay(for: env.clock.now)
        let origin = cal.startOfDay(for: ev.startsAt)
        var parts: [String] = [formattedShortDayMonthYear(ev.startsAt)]
        if origin <= today {
            let days = (cal.dateComponents([.day], from: origin, to: today).day ?? 0) + 1
            parts.append("Đã qua \(days) ngày")
        }
        return parts.joined(separator: " · ")
    }

    private func annualCountdownBadge(for origin: Date) -> String {
        let left = daysUntilNextAnnual(of: origin)
        if left == 0 { return "Hôm nay" }
        if left == 1 { return "Ngày mai" }
        return "Còn \(left) ngày"
    }

    private func homeMonthGridDays(for monthDate: Date) -> [Date?] {
        let cal = homeGregorianCal
        guard let monthInterval = cal.dateInterval(of: .month, for: monthDate),
              let dayRange = cal.range(of: .day, in: .month, for: monthDate) else { return [] }
        let firstDay = monthInterval.start
        let weekday = cal.component(.weekday, from: firstDay)
        let leadingBlanks = (weekday + 5) % 7
        var cells: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for dayNum in dayRange {
            if let date = cal.date(byAdding: .day, value: dayNum - 1, to: firstDay) {
                cells.append(date)
            }
        }
        return cells
    }

    private func homeMonthTitle(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.dateFormat = "'Tháng' M, yyyy"
        return fmt.string(from: date)
    }

    private var homeMonthCalendarCard: some View {
        let cal = homeGregorianCal
        let cells = homeMonthGridDays(for: displayedMonth)
        let weekdays = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
        let daySpecials = specialMarkers(on: selectedCalendarDate)
        let dayHolidays = holidays(on: selectedCalendarDate)
        let dayEvents = calendarEvents(on: selectedCalendarDate)
        let holidayTint = Color(red: 0.72, green: 0.43, blue: 0.08)

        return VStack(alignment: .leading, spacing: 12) {
            // Month navigation header
            HStack(spacing: 8) {
                Button {
                    UsTwoHaptics.light()
                    if let prev = cal.date(byAdding: .month, value: -1, to: displayedMonth) {
                        displayedMonth = prev
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(width: 30, height: 30)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Text(homeMonthTitle(displayedMonth))
                    .font(UsTwoTheme.editorialTitle(18))
                    .foregroundStyle(UsTwoTheme.textPrimary)

                Button {
                    UsTwoHaptics.light()
                    if let next = cal.date(byAdding: .month, value: 1, to: displayedMonth) {
                        displayedMonth = next
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(width: 30, height: 30)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    UsTwoHaptics.light()
                    displayedMonth = env.clock.now
                    selectedCalendarDate = env.clock.now
                } label: {
                    Text("Hôm nay")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(UsTwoTheme.accentSoft)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            // Weekday header row
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(weekdays, id: \.self) { label in
                    Text(label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                }
            }

            // Month Day Cells (Editorial rounded cards with icons & short event tags)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 5) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, optDate in
                    if let date = optDate {
                        let isSelected = cal.isDate(date, inSameDayAs: selectedCalendarDate)
                        let isToday = cal.isDate(date, inSameDayAs: env.clock.now)
                        let cellSpecials = specialMarkers(on: date)
                        let cellHolidays = holidays(on: date)
                        let cellEvents = calendarEvents(on: date)
                        let hasAnnivEvent = cellEvents.contains { $0.eventKind == "anniversary" }
                        let hasUpcoming = cellEvents.contains { $0.eventKind != "anniversary" && $0.startsAt > env.clock.now }
                        let hasHoliday = !cellHolidays.isEmpty
                        let hasAny = !cellSpecials.isEmpty || !cellEvents.isEmpty || hasHoliday

                        let cellBg: Color = {
                            if isSelected { return UsTwoTheme.accent }
                            if isToday { return UsTwoTheme.accentSoft }
                            if !cellSpecials.isEmpty || hasAnnivEvent { return UsTwoTheme.accentSoft.opacity(0.65) }
                            if hasUpcoming { return UsTwoTheme.sage.opacity(0.14) }
                            if hasHoliday { return Color(red: 0.96, green: 0.78, blue: 0.34).opacity(0.18) }
                            if !cellEvents.isEmpty { return UsTwoTheme.surfaceElevated }
                            return Color.clear
                        }()

                        Button {
                            UsTwoHaptics.light()
                            selectedCalendarDate = date
                        } label: {
                            VStack(spacing: 2) {
                                HStack(spacing: 1.5) {
                                    Text("\(cal.component(.day, from: date))")
                                        .font(.system(size: 13, weight: (isSelected || isToday || hasAny) ? .bold : .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(
                                            isSelected ? UsTwoTheme.onAccent :
                                            (isToday ? UsTwoTheme.accent : (hasHoliday && cellSpecials.isEmpty && cellEvents.isEmpty ? holidayTint : UsTwoTheme.textPrimary))
                                        )
                                    if let firstSp = cellSpecials.first {
                                        Image(systemName: firstSp.symbolName)
                                            .font(.system(size: 7.5, weight: .bold))
                                            .foregroundStyle(isSelected ? Color(red: 1.0, green: 0.90, blue: 0.72) : UsTwoTheme.accent)
                                    } else if hasAnnivEvent {
                                        Image(systemName: "heart.fill")
                                            .font(.system(size: 7.5, weight: .bold))
                                            .foregroundStyle(isSelected ? Color(red: 1.0, green: 0.90, blue: 0.72) : UsTwoTheme.accent)
                                    } else if let firstHol = cellHolidays.first {
                                        Image(systemName: firstHol.symbolName)
                                            .font(.system(size: 7.0, weight: .bold))
                                            .foregroundStyle(isSelected ? Color(red: 1.0, green: 0.90, blue: 0.72) : holidayTint)
                                    }
                                }

                                if let firstEv = cellEvents.first {
                                    let isAnniv = firstEv.eventKind == "anniversary"
                                    let evUpcoming = isAnniv || firstEv.startsAt > env.clock.now
                                    let shortTitle = firstEv.title.trimmingCharacters(in: .whitespacesAndNewlines)
                                    Text(shortTitle.count <= 7 ? shortTitle : String(shortTitle.prefix(6)))
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(
                                            isSelected ? UsTwoTheme.onAccent :
                                            (isAnniv ? UsTwoTheme.accent :
                                             (evUpcoming ? UsTwoTheme.sage : UsTwoTheme.textSecondary))
                                        )
                                        .lineLimit(1)
                                        .padding(.horizontal, 3)
                                        .padding(.vertical, 1)
                                        .background(
                                            isSelected ? Color.white.opacity(0.18) :
                                            (evUpcoming ? UsTwoTheme.surface.opacity(0.88) : UsTwoTheme.background.opacity(0.75))
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                } else if let firstSp = cellSpecials.first {
                                    Text(firstSp.id == "anniv" ? "Kỷ niệm" : "Sinh nhật")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(isSelected ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                                        .lineLimit(1)
                                } else if let firstHol = cellHolidays.first {
                                    Text(firstHol.shortTag)
                                        .font(.system(size: 8.0, weight: .semibold))
                                        .foregroundStyle(isSelected ? UsTwoTheme.onAccent : holidayTint)
                                        .lineLimit(1)
                                } else {
                                    Color.clear.frame(height: 12)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .padding(.horizontal, 2)
                            .background(cellBg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(
                                        isToday && !isSelected ? UsTwoTheme.accent.opacity(0.6) :
                                        (hasAny && !isSelected ? UsTwoTheme.divider : Color.clear),
                                        lineWidth: isToday && !isSelected ? 1.2 : 0.6
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(height: 46)
                    }
                }
            }

            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("Đặc biệt")
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                HStack(spacing: 4) {
                    Circle().fill(holidayTint).frame(width: 6, height: 6)
                    Text("Lễ VN")
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                HStack(spacing: 4) {
                    Circle().fill(UsTwoTheme.sage).frame(width: 6, height: 6)
                    Text("Sắp tới")
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                HStack(spacing: 4) {
                    Circle().fill(UsTwoTheme.textSecondary.opacity(0.45)).frame(width: 6, height: 6)
                    Text("Đã qua")
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                Spacer()
            }

            Divider().overlay(UsTwoTheme.divider)

            // Selected Day Events & Quick Add
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(formattedFullDate(for: selectedCalendarDate))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text(lunarLabel(for: selectedCalendarDate))
                            .font(.caption2)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    Spacer()
                    Button {
                        UsTwoHaptics.light()
                        quickAddDefaultsToAnniversary = false
                        showQuickAddEventSheet = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.caption2.weight(.bold))
                            Text("Thêm")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(UsTwoTheme.accent)
                    }
                    .buttonStyle(.plain)
                }

                if daySpecials.isEmpty && dayHolidays.isEmpty && dayEvents.isEmpty {
                    HStack {
                        Text("Chưa có lịch hay ghi chú nào trong ngày này.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        Spacer()
                        Button {
                            UsTwoHaptics.light()
                            env.navigateToUs(.calendarAndLists)
                        } label: {
                            Text("Lịch chung ›")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    VStack(spacing: 6) {
                        ForEach(daySpecials) { sp in
                            HStack(spacing: 10) {
                                Image(systemName: sp.symbolName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .frame(width: 28, height: 28)
                                    .background(UsTwoTheme.accentSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(sp.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    Text(sp.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                Spacer()
                            }
                            .padding(8)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }

                        ForEach(dayHolidays) { hol in
                            HStack(spacing: 10) {
                                Image(systemName: hol.symbolName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(holidayTint)
                                    .frame(width: 28, height: 28)
                                    .background(Color(red: 0.96, green: 0.78, blue: 0.34).opacity(0.24))
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(hol.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    Text(hol.subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                Spacer()
                                Button {
                                    UsTwoHaptics.light()
                                    quickAddDefaultsToAnniversary = false
                                    showQuickAddEventSheet = true
                                } label: {
                                    Text("Lên lịch")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(holidayTint)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color(red: 0.96, green: 0.78, blue: 0.34).opacity(0.20))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(8)
                            .background(Color(red: 0.99, green: 0.96, blue: 0.89))
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }

                        ForEach(dayEvents) { ev in
                            let isAnniv = ev.eventKind == "anniversary"
                            let isPast = !isAnniv && ev.startsAt <= env.clock.now
                            HStack(spacing: 8) {
                                Button {
                                    UsTwoHaptics.light()
                                    editingCalendarEvent = ev
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: isAnniv ? "heart.fill" : "calendar")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(isAnniv ? UsTwoTheme.accent : (isPast ? UsTwoTheme.textSecondary : UsTwoTheme.sage))
                                            .frame(width: 28, height: 28)
                                            .background(isAnniv ? UsTwoTheme.accentSoft : UsTwoTheme.surface)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        VStack(alignment: .leading, spacing: 1) {
                                            HStack(spacing: 6) {
                                                Text(ev.title)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(isPast ? UsTwoTheme.textSecondary : UsTwoTheme.textPrimary)
                                                    .lineLimit(1)
                                                if isAnniv {
                                                    Text("Hằng năm")
                                                        .font(.system(size: 9.5, weight: .semibold))
                                                        .foregroundStyle(UsTwoTheme.accent)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1.5)
                                                        .background(UsTwoTheme.accentSoft)
                                                        .clipShape(Capsule())
                                                } else if isPast {
                                                    Text("Đã qua")
                                                        .font(.system(size: 9.5, weight: .semibold))
                                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1.5)
                                                        .background(UsTwoTheme.surface)
                                                        .clipShape(Capsule())
                                                }
                                            }
                                            let sub: String = {
                                                if isAnniv {
                                                    return [annualAnniversarySummary(for: ev), ev.placeName, ev.notes]
                                                        .compactMap { s -> String? in
                                                            guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
                                                            return t
                                                        }
                                                        .joined(separator: " · ")
                                                }
                                                return [formatTimeHHmm(ev.startsAt), ev.placeName, ev.notes]
                                                    .compactMap { s -> String? in
                                                        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
                                                        return t
                                                    }
                                                    .joined(separator: " · ")
                                            }()
                                            Text(sub)
                                                .font(.caption2)
                                                .foregroundStyle(UsTwoTheme.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    UsTwoHaptics.light()
                                    editingCalendarEvent = ev
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(width: 26, height: 28)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Sửa \(ev.title)")

                                Button {
                                    UsTwoHaptics.light()
                                    pendingDeleteCalendarEvent = ev
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.statusDanger)
                                        .frame(width: 26, height: 28)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Xóa \(ev.title)")
                            }
                            .padding(8)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                    }
                }
            }

            // Annual Anniversaries Strip (Quick add + countdown + elapsed days)
            let annualAnniversaries = upcomingEvents
                .filter { $0.eventKind == "anniversary" }
                .sorted { daysUntilNextAnnual(of: $0.startsAt) < daysUntilNextAnnual(of: $1.startsAt) }

            Divider().overlay(UsTwoTheme.divider)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Các ngày kỷ niệm", systemImage: "heart.text.square")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Spacer()
                    Button {
                        UsTwoHaptics.light()
                        quickAddDefaultsToAnniversary = true
                        showQuickAddEventSheet = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.caption2.weight(.bold))
                            Text("Thêm kỷ niệm")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(UsTwoTheme.accent)
                    }
                    .buttonStyle(.plain)
                }

                if annualAnniversaries.isEmpty {
                    Text("Lưu thêm ngày tỏ tình, ngày chính thức yêu hay chuyến đi đầu tiên để tự đếm ngày và nhắc mỗi năm.")
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                } else {
                    VStack(spacing: 6) {
                        ForEach(annualAnniversaries) { ev in
                            HStack(spacing: 8) {
                                Button {
                                    UsTwoHaptics.light()
                                    editingCalendarEvent = ev
                                } label: {
                                    HStack(spacing: 9) {
                                        Image(systemName: "heart.fill")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(UsTwoTheme.accent)
                                            .frame(width: 26, height: 26)
                                            .background(UsTwoTheme.accentSoft)
                                            .clipShape(Circle())
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(ev.title)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(UsTwoTheme.textPrimary)
                                                .lineLimit(1)
                                            Text(annualAnniversarySummary(for: ev))
                                                .font(.caption2)
                                                .foregroundStyle(UsTwoTheme.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text(annualCountdownBadge(for: ev.startsAt))
                                            .font(.caption2.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(UsTwoTheme.accent)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3.5)
                                            .background(UsTwoTheme.accentSoft)
                                            .clipShape(Capsule())
                                    }
                                }
                                .buttonStyle(.plain)

                                Button {
                                    UsTwoHaptics.light()
                                    pendingDeleteCalendarEvent = ev
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.statusDanger)
                                        .frame(width: 24, height: 26)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Xóa \(ev.title)")
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                    }
                }
            }
        }
        .usTwoCard(cornerRadius: 20, padding: 15)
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

        // 3. Shared Calendar Events (strictly upcoming relative to current time)
        for ev in upcomingEvents where ev.startsAt > env.clock.now {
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
            return "Chưa bật vị trí"
        default:
            return "Đang định vị"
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
            await env.notificationService.syncCalendarEventReminders(upcomingEvents)
        }
        if let q = await questionTask {
            dailyQuestion = q
        }
        await partnerLocTask
    }

    private func handleSavedCalendarEvent(_ ev: CalendarEventItem, isEdit: Bool, reminderScheduled: Bool) {
        if let idx = upcomingEvents.firstIndex(where: { $0.id == ev.id }) {
            upcomingEvents[idx] = ev
        } else {
            upcomingEvents.append(ev)
        }
        upcomingEvents.sort { $0.startsAt < $1.startsAt }
        selectedCalendarDate = ev.startsAt
        displayedMonth = ev.startsAt

        let msg: String
        if ev.eventKind == "anniversary" {
            msg = reminderScheduled
                ? "Đã lưu ngày kỷ niệm và bật nhắc tự động mỗi năm."
                : "Đã lưu ngày kỷ niệm lặp hằng năm lên lịch."
        } else if reminderScheduled {
            msg = isEdit
                ? "Đã cập nhật lịch và hẹn nhắc lúc \(formatTimeHHmm(ev.startsAt))."
                : "Đã lưu lịch và hẹn thông báo nhắc lúc \(formatTimeHHmm(ev.startsAt))."
        } else if ev.startsAt > env.clock.now {
            msg = "Đã lưu lịch. Hãy bật quyền Thông báo trong Cài đặt iPhone để nhận nhắc nhở."
        } else {
            msg = isEdit ? "Đã cập nhật ghi chú lịch." : "Đã lưu ghi chú lên lịch chung."
        }
        withAnimation(UsTwoTheme.quickAnimation) { missToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if missToast == msg {
                withAnimation(.easeOut(duration: 0.25)) { missToast = nil }
            }
        }
    }

    private func deleteCalendarEvent(_ ev: CalendarEventItem) async {
        let backup = upcomingEvents
        upcomingEvents.removeAll { $0.id == ev.id }
        env.notificationService.cancelCalendarEventReminder(eventId: ev.id)
        do {
            try await env.gateway.deleteCalendarEvent(id: ev.id)
            UsTwoHaptics.light()
            withAnimation(UsTwoTheme.quickAnimation) {
                missToast = "Đã xóa \"\(ev.title)\"."
            }
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                if missToast == "Đã xóa \"\(ev.title)\"." {
                    withAnimation(.easeOut(duration: 0.25)) { missToast = nil }
                }
            }
        } catch {
            upcomingEvents = backup
            withAnimation(UsTwoTheme.quickAnimation) {
                missToast = "Chưa xóa được sự kiện: \(error.localizedDescription)"
            }
        }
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
            if res.matched, let partnerId = env.couple?.partnerId {
                env.incomingScreenTouch = TouchEventItem(
                    id: UUID(),
                    senderId: partnerId,
                    kind: "miss",
                    note: nil,
                    matchedWithId: UUID(),
                    createdAt: env.clock.now
                )
            }
            withAnimation(UsTwoTheme.quickAnimation) {
                missToast = res.matched
                    ? "Hai bạn vừa cùng nhớ nhau!"
                    : "Đã gửi nhịp tim lên màn hình \(env.partnerDisplayLabel)."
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
        let y = comps.year ?? 0
        let m = comps.month ?? 0
        let d = comps.day ?? 0
        // Only show breakdown when >= 1 month so it never repeats or conflicts with inclusive day count
        guard y > 0 || m > 0 else { return nil }
        var parts: [String] = []
        if y > 0 { parts.append("\(y) năm") }
        if m > 0 { parts.append("\(m) tháng") }
        if d > 0 { parts.append("\(d) ngày") }
        return parts.joined(separator: " · ")
    }
}

/// Reusable authorized moment photo & video loader with strict mediaId cancellation & stale-result protection (V6 Section 4.2).
public struct MomentImageView: View {
    @Environment(AppEnvironment.self) private var env
    let moment: MomentItem
    let contentMode: ContentMode
    let autoplayVideo: Bool
    let isVideoActive: Bool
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
        isVideoActive: Bool = true,
        onLoadedChange: ((Bool) -> Void)? = nil
    ) {
        self.moment = moment
        self.contentMode = contentMode
        self.autoplayVideo = autoplayVideo
        self.isVideoActive = isVideoActive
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
                        let resolvedVideoURL = (loadedMediaId == moment.mediaId ? cachedVideoURL : nil) ?? ensureTempVideoURL(for: data)
                        if autoplayVideo, let url = resolvedVideoURL {
                            ZStack(alignment: .topLeading) {
                                SquareVideoLoopView(videoURL: url, isMuted: isVideoMuted, isPlayingActive: isVideoActive)
                                    .id(url)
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
    @State private var savedToPhotos = false
    @State private var isSavingToPhotos = false
    @State private var savePhotosNotice: String?
    @State private var zoomScale: CGFloat = 1.0
    @State private var fullScreenPlayer: AVPlayer?
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var deleteError: String?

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
                        .onAppear {
                            let session = AVAudioSession.sharedInstance()
                            try? session.setCategory(.playback, mode: .moviePlayback)
                            try? session.setActive(true)
                            player.play()
                        }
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
                    if let savePhotosNotice {
                        Text(savePhotosNotice)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(savedToPhotos ? Color(red: 0.72, green: 0.94, blue: 0.78) : UsTwoTheme.statusDanger)
                    }
                    if let deleteError {
                        Text(deleteError)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                    HStack(spacing: 10) {
                        Button {
                            dismiss()
                            env.replyToMoment(moment)
                        } label: {
                            Label("Trả lời", systemImage: "arrowshape.turn.up.left")
                                .font(.footnote.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                .background(UsTwoTheme.accent)
                                .foregroundStyle(UsTwoTheme.onAccent)
                                .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                        }

                        Button {
                            Task { await saveAsJournal() }
                        } label: {
                            Label(savedToJournal ? "Đã lưu" : "Nhật ký", systemImage: savedToJournal ? "checkmark" : "book")
                                .font(.footnote.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                .background(.white.opacity(0.16))
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                        }
                        .disabled(savedToJournal)

                        Button {
                            Task { await saveToPhotoLibrary() }
                        } label: {
                            Group {
                                if isSavingToPhotos {
                                    ProgressView().tint(.white).controlSize(.small)
                                } else {
                                    Label(savedToPhotos ? "Đã lưu" : "Lưu máy", systemImage: savedToPhotos ? "checkmark" : "arrow.down.to.line")
                                        .font(.footnote.weight(.semibold))
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                            .background(.white.opacity(0.16))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                        }
                        .disabled(isSavingToPhotos || savedToPhotos)
                    }
                }
                .padding(16)
            }
            .background(Color.black.ignoresSafeArea())
            .toolbar {
                if moment.senderId == env.activeUserId {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            UsTwoHaptics.light()
                            showDeleteConfirm = true
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                        .disabled(isDeleting)
                        .accessibilityLabel("Xóa khoảnh khắc")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") {
                        fullScreenPlayer?.pause()
                        dismiss()
                    }
                    .foregroundStyle(.white)
                }
            }
            .confirmationDialog("Xóa khoảnh khắc này?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Xóa vĩnh viễn", role: .destructive) {
                    Task { await deleteOwnMoment() }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Ảnh hoặc video này sẽ biến mất khỏi Khoảnh khắc, Album và Widget của cả hai.")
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

    private func saveToPhotoLibrary() async {
        isSavingToPhotos = true
        savePhotosNotice = nil
        defer { isSavingToPhotos = false }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            savePhotosNotice = "Hãy cấp quyền Thêm vào Thư viện ảnh trong Cài đặt iPhone."
            return
        }

        var data = moment.localThumbnailData ?? env.mediaCache[moment.mediaId]
        if data == nil {
            data = await env.loadMediaData(mediaId: moment.mediaId)
        }
        guard let mediaBytes = data, !mediaBytes.isEmpty else {
            savePhotosNotice = "Chưa tải được dữ liệu để lưu."
            return
        }

        let isVideo = CameraMediaProcessor.isMP4VideoData(mediaBytes)
        do {
            if isVideo {
                let tmpURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ustwo_save_\(UUID().uuidString.lowercased()).mp4")
                try mediaBytes.write(to: tmpURL, options: .atomic)
                defer { try? FileManager.default.removeItem(at: tmpURL) }
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: tmpURL)
                }
            } else if let img = UIImage(data: mediaBytes) {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: img)
                }
            } else {
                savePhotosNotice = "Định dạng ảnh không hợp lệ."
                return
            }
            savedToPhotos = true
            savePhotosNotice = isVideo ? "Đã lưu video vào Thư viện ảnh." : "Đã lưu ảnh vào Thư viện ảnh."
            UsTwoHaptics.success()
        } catch {
            savePhotosNotice = "Không lưu được vào Thư viện ảnh: \(error.localizedDescription)"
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

    private func deleteOwnMoment() async {
        isDeleting = true
        deleteError = nil
        defer { isDeleting = false }
        do {
            try await env.deleteMoment(moment)
            fullScreenPlayer?.pause()
            UsTwoHaptics.success()
            dismiss()
        } catch {
            deleteError = "Chưa xóa được khoảnh khắc: \(error.localizedDescription)"
        }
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

/// Streamlined 1-Tap Status Composer + Smart Auto-Status Controls (V12).
public struct StatusComposerSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var preset: StatusPreset = .free
    @State private var customText = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var pinFeedback: String?

    private struct QuickChoice: Identifiable {
        let id: String
        let label: String
        let symbol: String
        let preset: StatusPreset
        let customText: String?
    }

    private var quickChoices: [QuickChoice] {
        [
            QuickChoice(id: "free", label: "Đang rảnh", symbol: "sun.max", preset: .free, customText: nil),
            QuickChoice(id: "working", label: "Đang làm", symbol: "laptopcomputer", preset: .custom, customText: "Đang làm"),
            QuickChoice(id: "studying", label: "Đang học", symbol: "book.closed", preset: .studying, customText: nil),
            QuickChoice(id: "busy", label: "Đang bận", symbol: "briefcase", preset: .busy, customText: nil),
            QuickChoice(id: "heading_home", label: "Đang về", symbol: "figure.walk", preset: .headingHome, customText: nil),
            QuickChoice(id: "commuting", label: "Đang đi", symbol: "car.fill", preset: .custom, customText: "Đang đi"),
            QuickChoice(id: "sleeping", label: "Đang ngủ", symbol: "moon.zzz", preset: .sleeping, customText: nil)
        ]
    }

    public init() {}

    public var body: some View {
        @Bindable var auto = env.autoStatus
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Chọn nhanh trạng thái")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(quickChoices) { choice in
                                let isSelected: Bool = {
                                    guard let own = env.ownStatus else { return false }
                                    if choice.preset == .custom {
                                        return own.preset == .custom && own.customText == choice.customText
                                    }
                                    return own.preset == choice.preset
                                }()
                                Button {
                                    preset = choice.preset
                                    customText = choice.customText ?? ""
                                    Task { await saveStatus(chosenPreset: choice.preset, customNote: choice.customText) }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: choice.symbol)
                                            .font(.subheadline.weight(.semibold))
                                        Text(choice.label)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .foregroundStyle(isSelected ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 13)
                                    .background(isSelected ? UsTwoTheme.accent : UsTwoTheme.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(isSelected ? Color.clear : UsTwoTheme.divider, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(isSaving)
                            }
                        }
                    }

                    // Smart Auto-Status Section
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(isOn: $auto.isEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Tự động cập nhật trạng thái")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Text("Tự nhận diện ngủ, rảnh, đang đi, đang về, chỗ làm & chỗ học.")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                        .tint(UsTwoTheme.accent)

                        if auto.isEnabled {
                            if let until = auto.manualOverrideUntil, until > env.clock.now {
                                HStack(spacing: 8) {
                                    Image(systemName: "pause.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.accent)
                                    Text("Tạm giữ trạng thái chọn tay đến \(until.formatted(date: .omitted, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    Spacer()
                                    Button("Bật lại ngay") {
                                        UsTwoHaptics.light()
                                        auto.clearManualOverride()
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                }
                                .padding(10)
                                .background(UsTwoTheme.accentSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else if let detected = auto.lastDetectedStatus {
                                HStack(spacing: 6) {
                                    Image(systemName: "sparkles")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.sage)
                                    Text("Nhận diện gần nhất: \(detected.displayLabel) · \(detected.reasonVi)")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }

                            Divider().overlay(UsTwoTheme.divider)

                            // Sleep & Free duration selectors
                            HStack {
                                Text("Đang ngủ khi không dùng máy")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Spacer()
                                Picker("Ngủ", selection: $auto.inactivitySleepMinutes) {
                                    Text("30 phút").tag(30)
                                    Text("45 phút").tag(45)
                                    Text("60 phút").tag(60)
                                }
                                .pickerStyle(.menu)
                                .tint(UsTwoTheme.accent)
                            }

                            HStack {
                                Text("Đang rảnh khi dùng máy liên tục")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Spacer()
                                Picker("Rảnh", selection: $auto.activeUsageFreeMinutes) {
                                    Text("5 phút").tag(5)
                                    Text("8 phút").tag(8)
                                    Text("15 phút").tag(15)
                                }
                                .pickerStyle(.menu)
                                .tint(UsTwoTheme.accent)
                            }

                            HStack {
                                Text("Nơi ở ban ngày tự học là")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Spacer()
                                Picker("Ban ngày", selection: $auto.daytimeRole) {
                                    ForEach(AutoDaytimeRole.allCases) { role in
                                        Text(role.labelVi).tag(role)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 170)
                            }

                            Divider().overlay(UsTwoTheme.divider)

                            // Auto-learned Home / Work / School status + 1-tap Pin Current Location
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Vị trí nhận diện tự động")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                    Spacer()
                                    if auto.learnedHome != nil || auto.learnedWork != nil || auto.learnedSchool != nil {
                                        Button("Học lại") {
                                            UsTwoHaptics.light()
                                            auto.resetLearnedPlaces()
                                            pinFeedback = "Đã đặt lại vị trí tự học."
                                        }
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.statusDanger)
                                    }
                                }

                                autoAnchorRow(
                                    title: "Nhà",
                                    icon: "house.fill",
                                    sourceLabel: auto.resolvedHomeAnchor?.sourceLabel
                                ) {
                                    guard let loc = env.locationService.lastOwnFix else {
                                        pinFeedback = "Chưa lấy được vị trí GPS hiện tại."
                                        return
                                    }
                                    auto.pinCurrentLocationAsHome(loc)
                                    UsTwoHaptics.success()
                                    pinFeedback = "Đã ghim vị trí hiện tại làm Nhà."
                                }

                                autoAnchorRow(
                                    title: "Chỗ làm",
                                    icon: "building.2.fill",
                                    sourceLabel: auto.resolvedWorkAnchor?.sourceLabel
                                ) {
                                    guard let loc = env.locationService.lastOwnFix else {
                                        pinFeedback = "Chưa lấy được vị trí GPS hiện tại."
                                        return
                                    }
                                    auto.pinCurrentLocationAsWork(loc)
                                    UsTwoHaptics.success()
                                    pinFeedback = "Đã ghim vị trí hiện tại làm Chỗ làm."
                                }

                                autoAnchorRow(
                                    title: "Chỗ học",
                                    icon: "graduationcap.fill",
                                    sourceLabel: auto.resolvedSchoolAnchor?.sourceLabel
                                ) {
                                    guard let loc = env.locationService.lastOwnFix else {
                                        pinFeedback = "Chưa lấy được vị trí GPS hiện tại."
                                        return
                                    }
                                    auto.pinCurrentLocationAsSchool(loc)
                                    UsTwoHaptics.success()
                                    pinFeedback = "Đã ghim vị trí hiện tại làm Chỗ học."
                                }

                                if let pinFeedback {
                                    Text(pinFeedback)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(UsTwoTheme.sage)
                                }

                                Text("Mẹo: mở ứng dụng Phím tắt → Tự động hóa → chọn \"Đặt trạng thái UsTwo\" để đổi ngay khi bật Chế độ Ngủ hoặc tắt báo thức sáng.")
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                    }
                    .usTwoCard(cornerRadius: 16, padding: 14)

                    // Optional custom-only entry (only when user specifically wants to type custom text)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Hoặc tự viết trạng thái riêng")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)

                        HStack(spacing: 8) {
                            TextField("VD: Đang uống trà sữa", text: $customText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(UsTwoTheme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                            Button {
                                let trimmed = customText.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !trimmed.isEmpty else { return }
                                preset = .custom
                                Task { await saveStatus(chosenPreset: .custom, customNote: trimmed) }
                            } label: {
                                Text("Đặt")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.onAccent)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(customText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? UsTwoTheme.textSecondary.opacity(0.4) : UsTwoTheme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(isSaving || customText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }

                    if env.ownStatus != nil {
                        Button(role: .destructive) {
                            Task { await deleteStatus() }
                        } label: {
                            Text("Xóa trạng thái hiện tại")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(UsTwoTheme.statusDanger.opacity(0.12))
                                .foregroundStyle(UsTwoTheme.statusDanger)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isSaving)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }
                .padding(18)
            }
            .background(UsTwoTheme.background.ignoresSafeArea())
            .navigationTitle("Trạng thái của bạn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
            }
            .onAppear {
                if let existing = env.ownStatus {
                    preset = existing.preset
                    customText = existing.preset == .custom ? (existing.customText ?? "") : ""
                }
            }
        }
        .presentationDetents([.large])
    }

    private func autoAnchorRow(
        title: String,
        icon: String,
        sourceLabel: String?,
        onPinCurrent: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(sourceLabel != nil ? UsTwoTheme.sage : UsTwoTheme.textSecondary)
                .frame(width: 26, height: 26)
                .background(sourceLabel != nil ? UsTwoTheme.sage.opacity(0.14) : UsTwoTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                Text(sourceLabel ?? "Đang tự học theo thói quen đi lại")
                    .font(.caption2)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            Spacer()
            Button("Ghim tại đây") {
                onPinCurrent()
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(UsTwoTheme.accent)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(UsTwoTheme.accentSoft)
            .clipShape(Capsule())
            .buttonStyle(.plain)
        }
    }

    private func deleteStatus() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            try await env.clearOwnStatus()
            env.autoStatus.syncCurrentServerStatus(nil)
            env.autoStatus.recordManualOverride(now: env.clock.now)
            UsTwoHaptics.success()
            dismiss()
        } catch {
            errorMessage = "Chưa xóa được trạng thái: \(error.localizedDescription)"
        }
    }

    private func saveStatus(chosenPreset: StatusPreset, customNote: String?) async {
        guard let coupleId = env.couple?.id else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        UIDevice.current.isBatteryMonitoringEnabled = true
        let rawBat = UIDevice.current.batteryLevel
        let measuredBattery: Int? = (env.sharingSettings.shareBattery && rawBat >= 0) ? Int(rawBat * 100) : nil
        // Never attach stale short note to quick presets
        let finalNote: String? = (chosenPreset == .custom) ? customNote : nil
        let dto = PartnerStatusDTO(
            preset: chosenPreset,
            customText: finalNote,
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
            env.autoStatus.syncCurrentServerStatus(dto)
            env.autoStatus.recordManualOverride(now: env.clock.now)
            UsTwoHaptics.success()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Subtle floating hearts animation triggered on the Hero card when tapping "Nhớ bạn".
private struct HeroHeartBurstOverlay: View {
    let trigger: Int
    @State private var visible = false
    @State private var risen = false

    var body: some View {
        ZStack {
            if visible {
                ForEach(0..<4, id: \.self) { idx in
                    Image(systemName: "heart.fill")
                        .font(.system(size: CGFloat(14 + idx * 3)))
                        .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.78))
                        .offset(
                            x: CGFloat([-28, 22, -10, 32][idx]),
                            y: risen ? -82 - CGFloat(idx * 10) : 12
                        )
                        .opacity(risen ? 0.0 : 0.95)
                        .animation(.easeOut(duration: 0.95).delay(Double(idx) * 0.07), value: risen)
                }
            }
        }
        .onChange(of: trigger) { _, _ in
            risen = false
            visible = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(25))
                risen = true
                try? await Task.sleep(for: .milliseconds(1200))
                visible = false
                risen = false
            }
        }
    }
}

/// Inline Quick-Add Calendar Event & Annual Anniversary sheet launched right from Tab 1's Month Calendar.
private struct QuickAddCalendarEventSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    let initialDate: Date
    let editingEvent: CalendarEventItem?
    let defaultIsAnniversary: Bool
    let onCreated: (CalendarEventItem, Bool) -> Void

    @State private var isAnniversary = false
    @State private var title = ""
    @State private var placeName = ""
    @State private var notes = ""
    @State private var startsAt = Date()
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let anniversarySuggestions = [
        "Ngày chính thức yêu",
        "Lần đầu gặp nhau",
        "Ngày tỏ tình",
        "Chuyến đi đầu tiên",
        "Ngày cầu hôn"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Loại sự kiện") {
                    Picker("Loại", selection: $isAnniversary) {
                        Text("Ghi chú lịch").tag(false)
                        Text("Ngày kỷ niệm").tag(true)
                    }
                    .pickerStyle(.segmented)
                }

                Section(
                    header: Text(isAnniversary ? "Thông tin ngày kỷ niệm" : (editingEvent == nil ? "Sự kiện hoặc ghi chú mới" : "Chỉnh sửa sự kiện")),
                    footer: Text(isAnniversary
                        ? "Tự động lặp lại mỗi năm trên lịch, tự đếm số ngày đã qua và nhắc vào 9:00 sáng hằng năm."
                        : "Hiển thị trên lịch chung và nhắc trước 15 phút.")
                ) {
                    TextField(isAnniversary ? "VD: Ngày chính thức yêu" : "Tiêu đề sự kiện", text: $title)

                    if isAnniversary {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(anniversarySuggestions, id: \.self) { chip in
                                    Button(chip) {
                                        UsTwoHaptics.light()
                                        title = chip
                                    }
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(title == chip ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(title == chip ? UsTwoTheme.accent : UsTwoTheme.accentSoft)
                                    .clipShape(Capsule())
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        DatePicker("Ngày kỷ niệm", selection: $startsAt, displayedComponents: .date)
                    } else {
                        DatePicker("Thời gian", selection: $startsAt, displayedComponents: [.date, .hourAndMinute])
                    }

                    TextField("Địa điểm", text: $placeName)
                    TextField("Ghi chú", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).font(.footnote).foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }
            }
            .navigationTitle(editingEvent == nil ? (isAnniversary ? "Thêm ngày kỷ niệm" : "Thêm sự kiện") : "Chỉnh sửa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Đang lưu" : "Lưu") {
                        Task { await save() }
                    }
                    .disabled(isSaving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let existing = editingEvent {
                    isAnniversary = (existing.eventKind == "anniversary")
                    title = existing.title
                    placeName = existing.placeName ?? ""
                    notes = existing.notes ?? ""
                    startsAt = existing.startsAt
                } else {
                    isAnniversary = defaultIsAnniversary
                    startsAt = initialDate
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() async {
        guard let cid = env.couple?.id else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let place = placeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let ev = CalendarEventItem(
            id: editingEvent?.id ?? UUID(),
            title: trimmedTitle,
            notes: note.isEmpty ? nil : note,
            placeName: place.isEmpty ? nil : place,
            startsAt: startsAt,
            endsAt: startsAt.addingTimeInterval(3600),
            eventKind: isAnniversary ? "anniversary" : "date",
            rsvpStatus: editingEvent?.rsvpStatus ?? "accepted"
        )
        do {
            try await env.gateway.addCalendarEvent(coupleId: cid, event: ev)
            env.notificationService.cancelCalendarEventReminder(eventId: ev.id)
            let reminderScheduled = await env.notificationService.scheduleCalendarEventReminder(event: ev)
            onCreated(ev, reminderScheduled)
            UsTwoHaptics.success()
            dismiss()
        } catch {
            errorMessage = "Chưa lưu được sự kiện: \(error.localizedDescription)"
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
