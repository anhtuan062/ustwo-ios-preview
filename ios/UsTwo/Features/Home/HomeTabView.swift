import AVFoundation
import AVKit
import CoreFoundation
import CoreLocation
import CryptoKit
import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UIKit

private enum CoupleCoverImageLayout {
    static let aspectRatio: CGFloat = 1.36
    static let outputSize = CGSize(width: 1_360, height: 1_000)
}

/// Tab 1: Hôm nay — Editorial Couple Daily Hub (V10)
/// Inspired by flagship couple apps (Been Together, Paired, SumOne, Cozy Couples) in UsTwo's warm paper palette:
/// - Real-time greeting, clock, date, and shared couple day counter.
/// - Hero Couple Card: couple cover / warm linen, love day counter + year/month/day breakdown + nearest countdown.
/// - Upcoming Calendar & Special Dates (real calendar events merged with anniversary & birthdays).
/// - Compact Latest Moment preview routing to Tab 3 (Khoảnh khắc / Locket).
public struct HomeTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @ScaledMetric(relativeTo: .title2) private var homeDateFontSize: CGFloat = 25
    @ScaledMetric(relativeTo: .largeTitle) private var heroCounterFontSize: CGFloat = 42
    @ScaledMetric(relativeTo: .caption) private var heroCounterLabelFontSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption2) private var heroDurationFontSize: CGFloat = 10.5
    @ScaledMetric(relativeTo: .body) private var heroCoverHeight: CGFloat = 295
    @ScaledMetric(relativeTo: .body) private var heroCounterCardHeight: CGFloat = 152
    @ScaledMetric(relativeTo: .title2) private var calendarTitleFontSize: CGFloat = 22
    @ScaledMetric(relativeTo: .caption) private var calendarDayFontSize: CGFloat = 16
    @ScaledMetric(relativeTo: .caption2) private var calendarWeekdayFontSize: CGFloat = 11

    @State private var upcomingEvents: [CalendarEventItem] = []
    @State private var showCoupleEditSheet = false
    @State private var showQuickAddEventSheet = false
    @State private var quickAddDefaultsToAnniversary = false
    @State private var quickAddEventDraftID = UUID()
    @State private var homeToast: String?
    @State private var isLoadingDashboard = false
    @State private var calendarLoadError: String?
    @State private var dashboardRequestID: UUID?
    @State private var dashboardDataContextKey: String?
    @State private var calendarEditorContextKey: String?
    @State private var ownWeatherRefreshCount = 0
    @State private var partnerWeatherRefreshCount = 0
    @State private var lastObservedHomeDay: Date?

    private var isRefreshingOwnWeather: Bool { ownWeatherRefreshCount > 0 }
    private var isRefreshingPartnerWeather: Bool { partnerWeatherRefreshCount > 0 }
    private var homeContextKey: String {
        "\(env.couple?.id.uuidString ?? "none")|\(env.activeUserId?.uuidString ?? "none")"
    }
    private var homeDayTaskID: String { "\(homeContextKey)|\(env.selectedTab == .home)" }

    // Home calendar and sheet state
    @State private var displayedMonth: Date = Date()
    @State private var selectedCalendarDate: Date = Date()
    @State private var monthJumpDate: Date = Date()
    @State private var showHomeMonthPicker = false
    @State private var showDateJumpPicker = false
    @State private var editingCalendarEvent: CalendarEventItem?
    @State private var pendingDeleteCalendarEvent: CalendarEventItem?
    @State private var selectedCalendarEvent: CalendarEventItem?
    @State private var selectedCalendarEventOccurrenceDate: Date?
    @State private var selectedCalendarSpecial: HomeCalendarSpecial?
    @State private var pendingCalendarEventEdit: CalendarEventItem?
    @State private var pendingCalendarEventDelete: CalendarEventItem?

    private struct CountdownItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let date: Date
        let daysRemaining: Int
        let symbolName: String
        let isSpecial: Bool
        var eventId: UUID? = nil
        var subtitleSymbol: String? = nil
        var isInProgress: Bool = false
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
                                    await refreshBothWeathers(force: false)
                                }
                            }
                        }

                        todayHeaderSection

                        coupleHeroCard

                        if let homeToast {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.accent)
                                Text(homeToast)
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

                        homeUpcomingActivitiesSection

                        homeCalendarActivitiesCard
                        homeMiniCalendarWeekStrip
                        homeSelectedDayDetails(holidayTint: Color(red: 0.72, green: 0.43, blue: 0.08))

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
            .sheet(isPresented: $showCoupleEditSheet) {
                CoupleHeroEditSheet()
            }
            .sheet(isPresented: $showHomeMonthPicker) {
                homeMonthPickerSheet
            }
            .sheet(isPresented: $showQuickAddEventSheet) {
                CalendarEventEditorSheet(
                    eventID: quickAddEventDraftID,
                    defaultDate: selectedCalendarDate,
                    timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh",
                    now: env.clock.now,
                    isAnniversary: quickAddDefaultsToAnniversary,
                    onSave: { event in try await persistCalendarEvent(event, isEdit: false) },
                    onSaved: { event, reminderScheduled in
                        handleSavedCalendarEvent(event, isEdit: false, reminderScheduled: reminderScheduled)
                    }
                )
            }
            .sheet(item: $editingCalendarEvent) { target in
                CalendarEventEditorSheet(
                    eventID: target.id,
                    defaultDate: target.startsAt,
                    timeZoneIdentifier: target.timeZoneIdentifier ?? env.couple?.timezone ?? "Asia/Ho_Chi_Minh",
                    now: env.clock.now,
                    initialEvent: target,
                    onSave: { event in try await persistCalendarEvent(event, isEdit: true) },
                    onSaved: { event, reminderScheduled in
                        handleSavedCalendarEvent(event, isEdit: true, reminderScheduled: reminderScheduled)
                    }
                )
            }
            .sheet(item: $selectedCalendarEvent, onDismiss: handleCalendarDetailDismissal) { event in
                HomeCalendarEventDetailSheet(
                    event: event,
                    timeZone: env.couple?.timezone ?? "Asia/Ho_Chi_Minh",
                    occurrenceDate: selectedCalendarEventOccurrenceDate,
                    onEdit: {
                        pendingCalendarEventEdit = event
                        selectedCalendarEvent = nil
                        selectedCalendarEventOccurrenceDate = nil
                    },
                    onDelete: {
                        pendingCalendarEventDelete = event
                        selectedCalendarEvent = nil
                        selectedCalendarEventOccurrenceDate = nil
                    }
                )
            }
            .sheet(item: $selectedCalendarSpecial) { special in
                HomeCalendarEventDetailSheet(
                    title: special.title,
                    subtitle: special.subtitle,
                    date: special.date,
                    timeZone: env.couple?.timezone ?? "Asia/Ho_Chi_Minh",
                    counterDay: special.id == "anniv" ? 1 : nil
                )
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
            .task {
                displayedMonth = env.clock.now
                selectedCalendarDate = env.clock.now
                monthJumpDate = env.clock.now
                lastObservedHomeDay = homeGregorianCal.startOfDay(for: env.clock.now)
                await refreshDashboardData()
                await refreshBothWeathers(force: false)
            }
            .onChange(of: env.locationService.lastOwnFix) { _, newFix in
                Task { await refreshOwnWeather(coordinate: newFix?.coordinate) }
            }
            .onChange(of: env.locationService.partnerLocation) { _, _ in
                Task { await refreshPartnerWeather(force: false) }
            }
            .onChange(of: env.selectedTab) { _, tab in
                if tab == .home {
                    syncHomeCalendarDayIfNeeded()
                    Task {
                        await refreshDashboardData()
                        await refreshBothWeathers(force: false)
                    }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    syncHomeCalendarDayIfNeeded()
                }
                if phase == .active && env.selectedTab == .home {
                    Task {
                        await refreshDashboardData()
                        await refreshBothWeathers(force: false)
                    }
                }
            }
            .onChange(of: homeContextKey) { _, _ in
                resetHomeContextState()
                if env.couple != nil {
                    Task { await refreshDashboardData() }
                }
            }
            .onChange(of: env.calendarEventsSnapshot) { _, snapshot in
                guard let snapshot else { return }
                let sorted = snapshot.sorted { $0.startsAt < $1.startsAt }
                if sorted != upcomingEvents {
                    upcomingEvents = sorted
                    dashboardDataContextKey = homeContextKey
                }
            }
            .onChange(of: env.realtime.refreshSequence) { _, _ in
                guard env.selectedTab == .home, scenePhase == .active else { return }
                Task { await refreshDashboardData() }
            }
            .task(id: homeDayTaskID) {
                guard env.selectedTab == .home else { return }
                syncHomeCalendarDayIfNeeded()
                while !Task.isCancelled {
                    let calendar = homeGregorianCal
                    let now = env.clock.now
                    guard let nextDay = calendar.date(
                        byAdding: .day,
                        value: 1,
                        to: calendar.startOfDay(for: now)
                    ) else { return }
                    let secondsUntilNextDay = max(1, nextDay.timeIntervalSince(now))
                    do {
                        try await Task.sleep(for: .seconds(secondsUntilNextDay))
                    } catch {
                        return
                    }
                    guard !Task.isCancelled else { return }
                    syncHomeCalendarDayIfNeeded()
                }
            }
        }
        .environment(\.colorScheme, .light)
    }

    // MARK: - 1. Time, Greeting, Date & 1-Tap Cover Picker Header

    private var todayHeaderSection: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(formattedFullDate(for: now))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(1)
                    Text("Hôm nay")
                        .font(UsTwoTheme.editorialDisplay(homeDateFontSize))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.system(size: 14, weight: .semibold))
                    Text(formattedCurrentTime(for: now))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(UsTwoTheme.accent)
                .padding(.horizontal, 11)
                .frame(minHeight: 38)
                .background(UsTwoTheme.accentSoft, in: Capsule())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Thời gian hiện tại, \(formattedCurrentTime(for: now))")
            }
        }
    }

    // MARK: - 2. Couple Hero (Cover + Day Counter + Subtle Effects)

    private var coupleHeroCard: some View {
        let tz = env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        let start = env.couple?.startDate
        let loveDays = start.flatMap { CoupleCalendarMath.loveDayCount(startDate: $0, now: env.clock.now, timeZoneIdentifier: tz) }
        let counterLabel = CoupleCalendarMath.normalizedCounterLabel(env.couple?.dayCounterLabel)
        let breakdown = start.flatMap { formatDurationBreakdown(from: $0, to: env.clock.now, tzId: tz) }
        let coverImage = env.resolvedCoupleCoverData.flatMap(UIImage.init(data:))
        let safeDistance = LocationPrivacyService.safeDistanceMeters(
            ownLocation: env.locationService.lastOwnFix,
            partner: env.locationService.partnerLocation,
            now: env.clock.now
        )

        return VStack(spacing: 10) {
            ZStack {
                GeometryReader { geometry in
                    ZStack {
                        Group {
                            if let coverImage {
                                Image(uiImage: coverImage)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                LinearGradient(
                                    colors: [UsTwoTheme.surfaceElevated, Color(red: 0.94, green: 0.88, blue: 0.80)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                VStack(spacing: 8) {
                                    Image(systemName: "photo.on.rectangle.angled")
                                        .font(.system(size: 24, weight: .regular))
                                    Text("Ảnh bìa chung")
                                        .font(.subheadline.weight(.medium))
                                }
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .overlay {
                            LinearGradient(
                                colors: [Color.black.opacity(0.10), Color.black.opacity(0.23), Color.black.opacity(0.48)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                    }
                }
                .allowsHitTesting(false)

                HeroHeartConnectorShape()
                    .stroke(
                        LinearGradient(
                            colors: [.white.opacity(0.22), Color(red: 1.0, green: 0.71, blue: 0.74).opacity(0.96), .white.opacity(0.42)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                    )
                    .shadow(color: Color(red: 0.74, green: 0.25, blue: 0.35).opacity(0.42), radius: 4)
                    .padding(.horizontal, 2)
                    .offset(y: heroCoverHeight * 0.24)
                    .allowsHitTesting(false)

                HStack(alignment: .center, spacing: 5) {
                    homeCoverPortrait(
                        imageData: env.resolvedSelfAvatarData,
                        initials: String(env.selfDisplayLabel.prefix(1)),
                        accent: UsTwoTheme.accent,
                        accessibilityLabel: "Ảnh đại diện của bạn"
                    )
                    .rotationEffect(.degrees(-5))

                    Button {
                        UsTwoHaptics.light()
                        showCoupleEditSheet = true
                    } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Color(red: 0.55, green: 0.07, blue: 0.15))
                            if let loveDays {
                                Text("\(loveDays)")
                                    .font(UsTwoTheme.editorialDisplay(heroCounterFontSize))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(red: 1.0, green: 0.96, blue: 0.91))
                                    .shadow(color: .black.opacity(0.55), radius: 4, y: 2)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.65)
                                Text(counterLabel)
                                    .font(.system(size: heroCounterLabelFontSize, weight: .semibold))
                                    .foregroundStyle(Color(red: 1.0, green: 0.96, blue: 0.91))
                                    .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                if let breakdown {
                                    Text(breakdown)
                                        .font(.system(size: heroDurationFontSize - 1, weight: .medium))
                                        .foregroundStyle(Color.white.opacity(0.94))
                                        .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                }
                            } else {
                                Text("Đặt ngày bắt đầu")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color(red: 1.0, green: 0.96, blue: 0.91))
                                    .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .frame(width: 142, height: heroCounterCardHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(loveDays.map { "\($0) ngày, \(counterLabel). Chỉnh sửa thông tin hai đứa." } ?? "Đặt ngày bắt đầu")
                    .accessibilityHint("Mở thông tin chung của hai bạn")

                    homeCoverPortrait(
                        imageData: env.resolvedPartnerAvatarData,
                        initials: String(env.partnerDisplayLabel.prefix(1)),
                        accent: UsTwoTheme.sage,
                        accessibilityLabel: "Ảnh đại diện người ấy"
                    )
                    .rotationEffect(.degrees(5))
                }
                .padding(.horizontal, 7)
                .frame(height: heroCoverHeight)
                .offset(y: heroCoverHeight * 0.24)
            }
            .frame(maxWidth: .infinity)
            .frame(height: heroCoverHeight)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color(red: 0.79, green: 0.66, blue: 0.54).opacity(0.24), lineWidth: 1)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(.white.opacity(0.18), lineWidth: 0.8)
                    .padding(3)
                    .allowsHitTesting(false)
            }
            .shadow(color: Color(red: 0.45, green: 0.29, blue: 0.20).opacity(0.09), radius: 14, y: 6)

            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let _ = timeline.date
                HStack(spacing: 0) {
                    homeWeatherColumn(
                        title: "Bạn",
                        weather: env.weatherService.current,
                        isRefreshing: isRefreshingOwnWeather,
                        placeholder: ownWeatherPlaceholder
                    )
                    Rectangle()
                        .fill(UsTwoTheme.divider)
                        .frame(width: 1, height: 48)
                        .padding(.horizontal, 12)
                        .accessibilityHidden(true)
                    homeWeatherColumn(
                        title: "Người ấy",
                        weather: env.weatherService.partnerCurrent,
                        isRefreshing: isRefreshingPartnerWeather,
                        placeholder: partnerWeatherPlaceholder
                    )
                }
                .padding(.horizontal, 4)
            }

            if let safeDistance {
                HStack(spacing: 7) {
                    Rectangle().fill(UsTwoTheme.divider).frame(height: 1)
                    Label(safeDistance < 1000 ? "Cách ~\(Int(safeDistance)) m" : String(format: "Cách ~%.1f km", safeDistance / 1000), systemImage: "location")
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .fixedSize()
                    Rectangle().fill(UsTwoTheme.divider).frame(height: 1)
                }
                .accessibilityLabel(safeDistance < 1000 ? "Khoảng cách an toàn, \(Int(safeDistance)) mét" : String(format: "Khoảng cách an toàn, %.1f ki lô mét", safeDistance / 1000))
            }

        }
    }

    private func homeCoverPortrait(imageData: Data?, initials: String, accent: Color, accessibilityLabel: String) -> some View {
        Group {
            if let imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 64, height: 84)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                ZStack {
                    accent.opacity(0.15)
                    Text(initials.uppercased())
                        .font(.system(size: 23, weight: .medium, design: .serif))
                        .foregroundStyle(UsTwoTheme.accent)
                }
            }
        }
        .frame(width: 64, height: 84)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .padding(5)
        .background(Color(red: 0.99, green: 0.97, blue: 0.92), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.98), accent.opacity(0.66), .white.opacity(0.74)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.25
                )
        }
        .overlay(alignment: .topTrailing) {
            Image(systemName: "sparkle")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: accent.opacity(0.9), radius: 4)
                .offset(x: -6, y: 6)
                .accessibilityHidden(true)
        }
        .shadow(color: accent.opacity(0.28), radius: 9, y: 3)
        .shadow(color: .black.opacity(0.18), radius: 5, y: 3)
        .accessibilityElement()
        .accessibilityLabel(accessibilityLabel)
    }

    private var partnerCoordinate: CLLocationCoordinate2D? {
        guard let partner = env.locationService.partnerLocation,
              LocationPrivacyService.isPartnerFixAuthorized(partner, now: env.clock.now),
              let latitude = partner.latitude,
              let longitude = partner.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    private var partnerWeatherPlaceholder: String {
        partnerCoordinate == nil ? "Chưa chia sẻ vị trí" : "Chưa có dữ liệu thời tiết"
    }

    @ViewBuilder
    private func homeWeatherColumn(title: String, weather: WeatherSnapshot?, isRefreshing: Bool, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.accent)
            if let weather {
                HStack(spacing: 5) {
                    Image(systemName: weather.symbolName)
                        .font(.system(size: 13, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .animation(.easeInOut(duration: 0.35), value: weather.symbolName)
                    Text("\(weather.temperatureC)°C")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .foregroundStyle(UsTwoTheme.textPrimary)
                Text(weather.descriptionVi)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.35), value: weather.descriptionVi)
                if let place = weather.placeName?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
                    HStack(spacing: 3) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 9, weight: .semibold))
                        Text(place)
                            .font(.caption2)
                            .lineLimit(1)
                    }
                    .foregroundStyle(UsTwoTheme.textSecondary)
                }
                Text("Cập nhật \(weatherFreshnessText(weather.fetchedAt))")
                    .font(.system(size: 9.5, weight: .regular))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .lineLimit(1)
            } else if isRefreshing {
                HStack(spacing: 7) {
                    ProgressView().tint(UsTwoTheme.accent).scaleEffect(0.75)
                    Text("Đang tải thời tiết")
                        .font(.caption2)
                }
                .foregroundStyle(UsTwoTheme.textSecondary)
                .frame(minHeight: 43, alignment: .leading)
            } else {
                Text(placeholder)
                    .font(.caption2)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 43, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(weather.map {
            "\((title)), \($0.descriptionVi), \($0.temperatureC) độ C" + (($0.placeName?.isEmpty == false) ? ", \($0.placeName!)" : "") + ", cập nhật \(weatherFreshnessText($0.fetchedAt))"
        } ?? "\(title), \(isRefreshing ? "đang tải thời tiết" : placeholder)")
    }

    private func weatherFreshnessText(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: env.clock.now)
    }

    private var ownWeatherPlaceholder: String {
        switch env.locationService.authorizationStatus {
        case .denied, .restricted:
            return "Chưa bật vị trí"
        default:
            return env.locationService.lastOwnFix == nil ? "Đang chờ vị trí" : "Chưa có dữ liệu thời tiết"
        }
    }

    private func refreshBothWeathers(force: Bool) async {
        await refreshOwnWeather(coordinate: env.locationService.lastOwnFix?.coordinate, force: force)
        await refreshPartnerWeather(force: force)
    }

    private func refreshOwnWeather(coordinate: CLLocationCoordinate2D?, force: Bool = false) async {
        ownWeatherRefreshCount += 1
        defer { ownWeatherRefreshCount = max(0, ownWeatherRefreshCount - 1) }
        await env.weatherService.refreshIfNeeded(coordinate: coordinate, force: force)
    }

    private func refreshPartnerWeather(force: Bool) async {
        partnerWeatherRefreshCount += 1
        defer { partnerWeatherRefreshCount = max(0, partnerWeatherRefreshCount - 1) }
        await env.weatherService.refreshPartnerIfNeeded(
            coordinate: partnerCoordinate,
            fallbackPlaceName: env.locationService.partnerLocation?.placeLabel,
            force: force
        )
    }
    // MARK: - 3. V11 Interactive Month Calendar Card (Full Month + Dots + Selected Day Details + Quick Add)

    private struct HomeCalendarSpecial: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let symbolName: String
        let date: Date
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

    private func matchesAnnualDay(origin: Date, targetDay: Date, cal: Calendar) -> Bool {
        guard cal.startOfDay(for: targetDay) >= cal.startOfDay(for: origin) else { return false }
        let originMD = cal.dateComponents([.month, .day], from: origin)
        let targetYMD = cal.dateComponents([.year, .month, .day], from: targetDay)
        guard let oMonth = originMD.month, let oDay = originMD.day,
              let tYear = targetYMD.year, let tMonth = targetYMD.month, let tDay = targetYMD.day else {
            return false
        }
        if oMonth == 2 && oDay == 29 && !CoupleCalendarMath.isLeapYear(tYear) {
            return tMonth == 2 && tDay == 28
        }
        return oMonth == tMonth && oDay == tDay
    }

    private func specialMarkers(on day: Date) -> [HomeCalendarSpecial] {
        let cal = homeGregorianCal
        var out: [HomeCalendarSpecial] = []
        if let start = env.couple?.startDate {
            if matchesAnnualDay(origin: start, targetDay: day, cal: cal) {
                out.append(HomeCalendarSpecial(
                    id: "anniv",
                    title: CoupleCalendarMath.anniversaryTitle(for: env.couple?.dayCounterLabel),
                    subtitle: "Ngày đặc biệt của hai bạn",
                    symbolName: "heart.fill",
                    date: day
                ))
            }
        }
        if let pb = env.couple?.partnerBirthday {
            if matchesAnnualDay(origin: pb, targetDay: day, cal: cal) {
                out.append(HomeCalendarSpecial(
                    id: "partner-bday",
                    title: "Sinh nhật \(env.partnerDisplayLabel)",
                    subtitle: "Tự động từ Hồ sơ",
                    symbolName: "heart.fill",
                    date: day
                ))
            }
        }
        if let sb = env.couple?.selfBirthday {
            if matchesAnnualDay(origin: sb, targetDay: day, cal: cal) {
                out.append(HomeCalendarSpecial(
                    id: "self-bday",
                    title: "Sinh nhật của bạn",
                    subtitle: "Tự động từ Hồ sơ",
                    symbolName: "heart.fill",
                    date: day
                ))
            }
        }
        return out
    }

    private func calendarEvents(on day: Date) -> [CalendarEventItem] {
        let cal = homeGregorianCal
        return upcomingEvents.filter { ev in
            if ev.eventKind == "anniversary" {
                return matchesAnnualDay(origin: ev.startsAt, targetDay: day, cal: cal)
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

    private func homeWeekDays(containing date: Date) -> [Date] {
        let cal = homeGregorianCal
        let day = cal.startOfDay(for: date)
        let weekday = cal.component(.weekday, from: day)
        let mondayOffset = (weekday + 5) % 7
        let monday = cal.date(byAdding: .day, value: -mondayOffset, to: day) ?? day
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
    }

    private func homeMonthTitle(_ date: Date) -> String {
        let cal = homeGregorianCal
        let month = cal.component(.month, from: date)
        let year = cal.component(.year, from: date)
        let currentYear = cal.component(.year, from: env.clock.now)
        return year == currentYear ? "Tháng \(month)" : "Tháng \(month), \(year)"
    }

    private func homeDateLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = homeGregorianCal.timeZone
        formatter.dateFormat = "d MMM yyyy"
        return formatter.string(from: date)
    }

    private func homeMonthGridDays(for month: Date) -> [Date?] {
        let cal = homeGregorianCal
        guard let interval = cal.dateInterval(of: .month, for: month),
              let dayRange = cal.range(of: .day, in: .month, for: month) else { return [] }
        let leadingBlanks = (cal.component(.weekday, from: interval.start) - cal.firstWeekday + 7) % 7
        let cellCount = ((leadingBlanks + dayRange.count + 6) / 7) * 7
        return (0..<cellCount).map { index in
            guard index >= leadingBlanks, index < leadingBlanks + dayRange.count else { return nil }
            return cal.date(byAdding: .day, value: index - leadingBlanks, to: interval.start)
        }
    }

    private func homeCalendarDayAccessibilityLabel(_ date: Date, isToday: Bool, isSelected: Bool) -> String {
        let cal = homeGregorianCal
        let weekdays = ["Chủ Nhật", "Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy"]
        let weekday = weekdays[cal.component(.weekday, from: date) - 1]
        var parts = ["\(weekday), ngày \(cal.component(.day, from: date))"]
        if isSelected { parts.append("đang chọn") }
        if isToday { parts.append("hôm nay") }

        let dayEvents = calendarEvents(on: date)
        let specials = Set(
            specialMarkers(on: date).map { $0.title }
                + dayEvents.filter { $0.eventKind == "anniversary" }.map { $0.title }
        ).sorted()
        if !specials.isEmpty { parts.append(specials.joined(separator: " và ")) }

        let regularCount = dayEvents.filter { $0.eventKind != "anniversary" }.count
        if regularCount == 1 {
            parts.append("1 hoạt động trong lịch")
        } else if regularCount > 1 {
            parts.append("\(regularCount) hoạt động trong lịch")
        }

        let dayHolidays = holidays(on: date)
        if !dayHolidays.isEmpty {
            let names = dayHolidays.map { $0.title }.joined(separator: ", ")
            parts.append("Ngày lễ Việt Nam: \(names)")
        }
        return parts.joined(separator: ", ")
    }

    private var nearestUpcomingHomeHighlight: CountdownItem? {
        let cal = homeGregorianCal
        let todayStart = cal.startOfDay(for: env.clock.now)
        var candidates = mergedUpcomingDates

        // The holiday catalog includes both solar and Vietnamese lunar dates.
        // Look one year ahead so the empty agenda always has a real next milestone.
        for offset in 0...366 {
            guard let day = cal.date(byAdding: .day, value: offset, to: todayStart) else { continue }
            let dayHolidays = holidays(on: day)
            guard !dayHolidays.isEmpty else { continue }

            let days = max(0, cal.dateComponents([.day], from: todayStart, to: day).day ?? 0)
            for holiday in dayHolidays {
                candidates.append(CountdownItem(
                    id: "home-holiday-\(holiday.id)-\(cal.component(.year, from: day))",
                    title: holiday.title,
                    subtitle: holiday.subtitle,
                    date: day,
                    daysRemaining: days,
                    symbolName: holiday.symbolName,
                    isSpecial: true
                ))
            }
            break
        }

        return candidates.min { lhs, rhs in
            let lhsDay = cal.startOfDay(for: lhs.date)
            let rhsDay = cal.startOfDay(for: rhs.date)
            if lhsDay != rhsDay { return lhsDay < rhsDay }
            if (lhs.eventId != nil) != (rhs.eventId != nil) { return lhs.eventId != nil }
            return lhs.date < rhs.date
        }
    }

    private var homeUpcomingActivitiesSection: some View {
        Group {
            if isLoadingDashboard && upcomingEvents.isEmpty {
                homeAgendaStatusCard(
                    title: "Đang tải lịch",
                    detail: "Đang cập nhật các cuộc hẹn gần nhất.",
                    symbol: "calendar"
                )
                .accessibilityElement(children: .combine)
            } else if calendarLoadError != nil && upcomingEvents.isEmpty {
                Button {
                    Task { await refreshDashboardData() }
                } label: {
                    homeAgendaStatusCard(
                        title: "Chưa tải được lịch",
                        detail: "Chạm để thử lại.",
                        symbol: "arrow.clockwise"
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chưa tải được lịch. Chạm để thử lại.")
            } else if let next = nearestUpcomingHomeHighlight {
                Button {
                    if let eventId = next.eventId,
                       let event = upcomingEvents.first(where: { $0.id == eventId }) {
                        selectedCalendarEventOccurrenceDate = next.date
                        selectedCalendarEvent = event
                    } else {
                        selectHomeCalendarDate(next.date)
                    }
                } label: {
                    homeUpcomingActivityCard(next)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(homeActivityStatusLabel(next)), đến \(next.title). Chạm để xem ngày này trong lịch hai đứa.")
            } else {
                Button {
                    selectHomeCalendarDate(env.clock.now)
                    presentQuickAddCalendarEvent()
                } label: {
                    homeAgendaStatusCard(
                        title: "Chưa có mốc sắp tới",
                        detail: "Thêm một cuộc hẹn cho hai bạn.",
                        symbol: "calendar.badge.plus"
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chưa có mốc sắp tới. Chạm để thêm cuộc hẹn.")
            }
        }
    }

    private func homeAgendaStatusCard(title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(UsTwoTheme.accent)
                .frame(width: 46, height: 46)
                .background(UsTwoTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .background(homeAgendaCardBackground, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(homeAgendaCardBorder, lineWidth: 1))
    }

    private func homeUpcomingActivityCard(_ activity: CountdownItem) -> some View {
        HStack(spacing: 12) {
            homeUpcomingArtwork(symbol: homeActivityArtworkSymbol(activity))
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                    Text(homeActivityStatusLabel(activity))
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(UsTwoTheme.accent)
                        .lineLimit(1)
                }

                Text(activity.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)

                if !activity.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let subIcon = activity.subtitleSymbol ?? (activity.isSpecial ? "calendar" : "clock")
                    Label(activity.subtitle, systemImage: subIcon)
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.78))
                .frame(width: 18, height: 44)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
        .background(homeAgendaCardBackground, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(homeAgendaCardBorder, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
    }

    private func homeUpcomingArtwork(symbol: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(homeAgendaArtworkBackground)
            Image(systemName: symbol)
                .font(.system(size: symbol == "cup.and.saucer.fill" ? 29 : 25, weight: .regular))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color(red: 0.62, green: 0.34, blue: 0.24))
        }
        .frame(width: 46, height: 46)
        .accessibilityHidden(true)
    }

    private var homeAgendaCardBackground: Color {
        Color(red: 0.96, green: 0.91, blue: 0.86)
    }

    private var homeAgendaCardBorder: Color {
        Color(red: 0.75, green: 0.61, blue: 0.51).opacity(0.18)
    }

    private var homeAgendaArtworkBackground: Color {
        Color(red: 1.0, green: 0.97, blue: 0.93).opacity(0.82)
    }

    private func homeActivityArtworkSymbol(_ activity: CountdownItem) -> String {
        if activity.isSpecial { return activity.symbolName }
        let title = activity.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
        if title.contains("ca phe") || title.contains("coffee") || title.contains("cafe") || title.contains("tra ") {
            return "cup.and.saucer.fill"
        }
        if title.contains("phim") { return "film.fill" }
        if title.contains("an ") || title.contains("bua") || title.contains("nha hang") { return "fork.knife" }
        return "calendar"
    }

    private func homeActivityStatusLabel(_ activity: CountdownItem) -> String {
        if activity.isSpecial {
            if activity.daysRemaining == 0 { return "Hôm nay" }
            if activity.daysRemaining == 1 { return "Ngày mai" }
            return "Còn \(activity.daysRemaining) ngày"
        }

        let time = formatTimeHHmm(activity.date)
        if activity.isInProgress {
            return "Đang diễn ra · \(time)"
        }
        if activity.daysRemaining == 0 {
            return "Hôm nay · \(time)"
        }
        if activity.daysRemaining == 1 { return "Ngày mai · \(time)" }

        return "Còn \(activity.daysRemaining) ngày"

    }

    private func selectHomeCalendarDate(_ date: Date) {
        UsTwoHaptics.light()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            selectedCalendarDate = date
            displayedMonth = date
            monthJumpDate = date
        }
    }

    private var homeCalendarActivitiesCard: some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                UsTwoHaptics.light()
                env.navigateToUs(.calendarAndLists)
            } label: {
                Text("Lịch hai đứa")
                    .font(UsTwoTheme.editorialTitle(calendarTitleFontSize))
                    .foregroundStyle(UsTwoTheme.textPrimary)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Mở lịch chung")

            Spacer(minLength: 4)

            if !homeGregorianCal.isDate(selectedCalendarDate, inSameDayAs: env.clock.now) {
                Button {
                    selectHomeCalendarDate(env.clock.now)
                } label: {
                    Text("Hôm nay")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 30)
                        .background(UsTwoTheme.accentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Quay về hôm nay")
            }

            Button {
                UsTwoHaptics.light()
                monthJumpDate = selectedCalendarDate
                showHomeMonthPicker = true
            } label: {
                HStack(spacing: 7) {
                    Text(homeMonthTitle(selectedCalendarDate))
                        .font(.system(size: 14, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(UsTwoTheme.accent)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Mở lịch tháng \(homeMonthTitle(selectedCalendarDate))")

            Button {
                UsTwoHaptics.light()
                presentQuickAddCalendarEvent()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(width: 44, height: 44)
                    .background(UsTwoTheme.accentSoft, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thêm sự kiện hoặc ngày kỷ niệm")
        }
    }

    private var homeMiniCalendarWeekStrip: some View {
        let cal = homeGregorianCal
        let weekdayLabels = ["CN", "T2", "T3", "T4", "T5", "T6", "T7"]
        let holidayTint = Color(red: 0.72, green: 0.43, blue: 0.08)

        return HStack(spacing: 2) {
            ForEach(homeWeekDays(containing: selectedCalendarDate), id: \.self) { date in
                let isSelected = cal.isDate(date, inSameDayAs: selectedCalendarDate)
                let isToday = cal.isDate(date, inSameDayAs: env.clock.now)
                let dayEvents = calendarEvents(on: date)
                let hasAnniversary = !specialMarkers(on: date).isEmpty || dayEvents.contains { $0.eventKind == "anniversary" }
                let hasRegularEvent = dayEvents.contains { $0.eventKind != "anniversary" }
                let hasHoliday = !holidays(on: date).isEmpty
                let weekdayIndex = cal.component(.weekday, from: date) - 1

                Button {
                    selectHomeCalendarDate(date)
                } label: {
                    VStack(spacing: 3) {
                        Text(weekdayLabels[weekdayIndex])
                            .font(.system(size: calendarWeekdayFontSize, weight: .medium))
                            .foregroundStyle(isSelected ? UsTwoTheme.onAccent : UsTwoTheme.textSecondary)
                        Text("\(cal.component(.day, from: date))")
                            .font(.system(size: calendarDayFontSize, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? UsTwoTheme.onAccent : (isToday ? UsTwoTheme.accent : UsTwoTheme.textPrimary))
                        HStack(spacing: 2) {
                            if hasAnniversary { homeCalendarMarkerIcon("heart.fill", tint: UsTwoTheme.accent, isSelected: isSelected) }
                            if hasRegularEvent { homeCalendarMarkerIcon("calendar", tint: UsTwoTheme.sage, isSelected: isSelected) }
                            if hasHoliday { homeCalendarMarkerIcon("sparkles", tint: holidayTint, isSelected: isSelected) }
                        }
                        .frame(height: 9)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(isSelected ? UsTwoTheme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
                    .overlay {
                        if isToday && !isSelected {
                            RoundedRectangle(cornerRadius: 23, style: .continuous)
                                .stroke(UsTwoTheme.accent.opacity(0.72), lineWidth: 1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(homeCalendarDayAccessibilityLabel(date, isToday: isToday, isSelected: isSelected))
                .accessibilityHint("Hiện thông tin lịch của ngày này")
            }
        }
        .padding(.top, 2)
    }

    private func homeSelectedDayDetails(holidayTint: Color) -> some View {
        let daySpecials = specialMarkers(on: selectedCalendarDate)
        let dayHolidays = holidays(on: selectedCalendarDate)
        let dayEvents = calendarEvents(on: selectedCalendarDate)
        let isEmpty = daySpecials.isEmpty && dayHolidays.isEmpty && dayEvents.isEmpty

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: "calendar.day.timeline.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(width: 32, height: 32)
                    .background(UsTwoTheme.accentSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(homeSelectedDateTitle(selectedCalendarDate))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                    Text(lunarLabel(for: selectedCalendarDate))
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }

            if isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "sparkle")
                        .foregroundStyle(UsTwoTheme.sage)
                    Text("Ngày này chưa có sự kiện hay dấu mốc đặc biệt.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 3)
            } else {
                ForEach(daySpecials) { special in
                    Button {
                        UsTwoHaptics.light()
                        selectedCalendarSpecial = special
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: special.symbolName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(width: 29, height: 29)
                                .background(UsTwoTheme.accentSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(special.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Text(special.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.75))
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(special.title), \(special.subtitle). Mở chi tiết.")
                }

                ForEach(dayHolidays) { holiday in
                    HStack(spacing: 9) {
                        Image(systemName: holiday.symbolName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(holidayTint)
                            .frame(width: 29, height: 29)
                            .background(Color(red: 0.96, green: 0.78, blue: 0.34).opacity(0.20), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(holiday.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Text(holiday.subtitle)
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        Spacer(minLength: 4)
                    }
                    .padding(.vertical, 3)
                }

                ForEach(dayEvents) { event in
                    homeSelectedDayEventRow(event)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(UsTwoTheme.divider, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chi tiết lịch ngày \(homeSelectedDateTitle(selectedCalendarDate))")
    }

    private func homeSelectedDayEventRow(_ event: CalendarEventItem) -> some View {
        let isAnniversary = event.eventKind == "anniversary"

        return Button {
            UsTwoHaptics.light()
            selectedCalendarEventOccurrenceDate = isAnniversary ? selectedCalendarDate : nil
            selectedCalendarEvent = event
        } label: {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: isAnniversary ? "heart.fill" : "calendar")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isAnniversary ? UsTwoTheme.accent : UsTwoTheme.sage)
                    .frame(width: 29, height: 29)
                    .background(isAnniversary ? UsTwoTheme.accentSoft : UsTwoTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(event.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(2)
                    if isAnniversary {
                        Text("Kỷ niệm lặp lại hằng năm")
                            .font(.caption2)
                            .foregroundStyle(UsTwoTheme.accent)
                    } else {
                        Text(formatTimeHHmm(event.startsAt))
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    if let notes = event.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                        Text(notes)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let place = event.placeName?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
                        Label(place, systemImage: "mappin.and.ellipse")
                            .font(.caption2)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.75))
                    .padding(.top, 7)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(event.title), \(isAnniversary ? "kỷ niệm hằng năm" : formatTimeHHmm(event.startsAt)). Mở chi tiết sự kiện.")
        .accessibilityHint("Chạm để xem chi tiết, chỉnh sửa hoặc xóa sự kiện.")
    }

    private func homeSelectedDateTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = homeGregorianCal.timeZone
        formatter.dateFormat = "EEEE, d MMMM yyyy"
        return formatter.string(from: date)
    }

    private var homeMonthPickerSheet: some View {
        let cal = homeGregorianCal
        let weekdays = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
        let holidayTint = Color(red: 0.72, green: 0.43, blue: 0.08)

        return NavigationStack {
            VStack(spacing: 16) {
                HStack {
                    Button {
                        UsTwoHaptics.light()
                        if let previous = cal.date(byAdding: .month, value: -1, to: displayedMonth) {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                                displayedMonth = previous
                                monthJumpDate = previous
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .bold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Tháng trước")

                    Spacer()
                    Text(homeMonthTitle(displayedMonth))
                        .font(UsTwoTheme.editorialTitle(20))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Spacer()

                    Button {
                        UsTwoHaptics.light()
                        if let next = cal.date(byAdding: .month, value: 1, to: displayedMonth) {
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                                displayedMonth = next
                                monthJumpDate = next
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .bold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Tháng sau")
                }
                .foregroundStyle(UsTwoTheme.accent)

                HStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("Đi tới ngày")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Spacer(minLength: 4)
                    Button {
                        showDateJumpPicker = true
                    } label: {
                        HStack(spacing: 6) {
                            Text(homeDateLabel(monthJumpDate))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chọn ngày bất kỳ, hiện tại \(homeDateLabel(monthJumpDate))")
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 5) {
                    ForEach(weekdays.indices, id: \.self) { index in
                        Text(weekdays[index])
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 24)
                    }

                    ForEach(Array(homeMonthGridDays(for: displayedMonth).enumerated()), id: \.offset) { _, date in
                        if let date {
                            let isSelected = cal.isDate(date, inSameDayAs: selectedCalendarDate)
                            let isToday = cal.isDate(date, inSameDayAs: env.clock.now)
                            let dayEvents = calendarEvents(on: date)
                            let dateSpecials = specialMarkers(on: date)
                            let hasAnniversary = !dateSpecials.isEmpty || dayEvents.contains { $0.eventKind == "anniversary" }
                            let hasRegular = dayEvents.contains { $0.eventKind != "anniversary" }
                            let hasHoliday = !holidays(on: date).isEmpty

                            Button {
                                UsTwoHaptics.light()
                                selectedCalendarDate = date
                                displayedMonth = date
                                monthJumpDate = date
                                showHomeMonthPicker = false
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(cal.component(.day, from: date))")
                                        .font(.system(size: 15, weight: isSelected ? .bold : .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(isSelected ? UsTwoTheme.onAccent : (isToday ? UsTwoTheme.accent : UsTwoTheme.textPrimary))
                                    HStack(spacing: 2) {
                                        if hasAnniversary { homeCalendarMarkerIcon("heart.fill", tint: UsTwoTheme.accent, isSelected: isSelected) }
                                        if hasRegular { homeCalendarMarkerIcon("calendar", tint: UsTwoTheme.sage, isSelected: isSelected) }
                                        if hasHoliday { homeCalendarMarkerIcon("sparkles", tint: holidayTint, isSelected: isSelected) }
                                    }
                                    .frame(height: 9)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(isSelected ? UsTwoTheme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                                .overlay {
                                    if isToday && !isSelected {
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .stroke(UsTwoTheme.accent.opacity(0.72), lineWidth: 1)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(homeCalendarDayAccessibilityLabel(date, isToday: isToday, isSelected: isSelected))
                            .accessibilityHint("Chọn ngày này và quay lại Màn hình chính")
                        } else {
                            Color.clear.frame(height: 44)
                                .accessibilityHidden(true)
                        }
                    }
                }

                HStack(spacing: 10) {
                    monthPickerLegendIcon(symbol: "heart.fill", color: UsTwoTheme.accent, title: "Kỷ niệm")
                    monthPickerLegendIcon(symbol: "calendar", color: UsTwoTheme.sage, title: "Sự kiện")
                    monthPickerLegendIcon(symbol: "sparkles", color: holidayTint, title: "Lễ")
                }
                .font(.caption2)
                .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .navigationTitle("Chọn ngày")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { showHomeMonthPicker = false }
                        .fontWeight(.semibold)
                }
            }
        }
        .sheet(isPresented: $showDateJumpPicker) {
            NavigationStack {
                VStack(spacing: 12) {
                    DatePicker("Ngày cần mở", selection: $monthJumpDate, displayedComponents: .date)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .tint(UsTwoTheme.accent)
                        .environment(\.calendar, cal)
                        .environment(\.timeZone, cal.timeZone)
                        .onChange(of: monthJumpDate) { _, date in
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                                selectedCalendarDate = date
                                displayedMonth = date
                            }
                        }
                    Text("Chọn nhanh ngày, tháng và năm")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                .padding(.horizontal, 16)
                .navigationTitle("Đi tới ngày")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Xong") { showDateJumpPicker = false }
                            .fontWeight(.semibold)
                    }
                }
            }
            .presentationDetents([.height(360)])
            .presentationDragIndicator(.visible)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func monthPickerLegendIcon(symbol: String, color: Color, title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(UsTwoTheme.textSecondary)
        }
    }

    private func homeCalendarMarkerIcon(_ symbol: String, tint: Color, isSelected: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(isSelected ? UsTwoTheme.onAccent : tint)
            .accessibilityHidden(true)
    }

    // MARK: - 5. Latest Locket Moment Shortcut Card (Routes to Tab 3 Khoảnh khắc)

    private var latestMomentShortcutCard: some View {
        let activePartner = env.partnerMoments.filter { $0.recalledAt == nil }
        let activeAll = env.moments.filter { $0.recalledAt == nil }
        let latest = activePartner.first ?? activeAll.first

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

        // 3. Shared Calendar Events (recurring anniversaries + strictly upcoming scheduled events)
        for ev in upcomingEvents {
            if ev.eventKind == "anniversary" {
                guard let nextAnniv = nextAnnualOccurrence(of: ev.startsAt, from: todayStart, cal: cal) else { continue }
                let days = max(0, cal.dateComponents([.day], from: todayStart, to: cal.startOfDay(for: nextAnniv)).day ?? 0)
                let sub = (ev.notes?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? ev.notes!.trimmingCharacters(in: .whitespacesAndNewlines)
                    : "Kỷ niệm lặp hằng năm"
                results.append(CountdownItem(
                    id: "ev-\(ev.id.uuidString)",
                    title: ev.title,
                    subtitle: sub,
                    date: nextAnniv,
                    daysRemaining: days,
                    symbolName: "heart.fill",
                    isSpecial: true,
                    eventId: ev.id
                ))
                continue
            }
            let effectiveEnd = ev.endsAt ?? ev.startsAt
            guard effectiveEnd > env.clock.now else { continue }
            let isInProgress = ev.startsAt <= env.clock.now && effectiveEnd > env.clock.now
            let days = max(0, cal.dateComponents([.day], from: todayStart, to: cal.startOfDay(for: ev.startsAt)).day ?? 0)
            let place = ev.placeName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let note = ev.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
            let sub: String
            let subSymbol: String
            if let place, !place.isEmpty {
                sub = "\(formatTimeHHmm(ev.startsAt)) · \(place)"
                subSymbol = "mappin.and.ellipse"
            } else if let note, !note.isEmpty {
                sub = note
                subSymbol = "note.text"
            } else {
                sub = formatTimeHHmm(ev.startsAt)
                subSymbol = "clock"
            }
            results.append(CountdownItem(
                id: "ev-\(ev.id.uuidString)",
                title: ev.title,
                subtitle: sub,
                date: ev.startsAt,
                daysRemaining: days,
                symbolName: "calendar",
                isSpecial: false,
                eventId: ev.id,
                subtitleSymbol: subSymbol,
                isInProgress: isInProgress
            ))
        }

        return results.sorted { $0.daysRemaining < $1.daysRemaining }
    }

    private func nextAnnualOccurrence(of date: Date, from todayStart: Date, cal: Calendar) -> Date? {
        CoupleCalendarMath.nextAnniversary(
            from: date,
            now: todayStart,
            timeZoneIdentifier: cal.timeZone.identifier
        )
    }

    private func refreshDashboardData() async {
        guard let cid = env.couple?.id else {
            upcomingEvents = []
            calendarLoadError = nil
            dashboardDataContextKey = nil
            return
        }
        guard !isLoadingDashboard else { return }
        let contextKey = homeContextKey
        let requestID = UUID()
        isLoadingDashboard = true
        dashboardRequestID = requestID
        defer {
            if dashboardRequestID == requestID {
                isLoadingDashboard = false
                dashboardRequestID = nil
            }
        }

        if upcomingEvents.isEmpty,
           let cached = env.calendarEventsSnapshot,
           !cached.isEmpty {
            upcomingEvents = cached.sorted { $0.startsAt < $1.startsAt }
            dashboardDataContextKey = contextKey
        }

        async let eventsTask = env.gateway.fetchCalendarEvents(coupleId: cid)
        async let partnerLocTask: Void = env.locationService.refreshPartnerLocation()
        do {
            let fetchedEvents = try await eventsTask
            guard isCurrentDashboardRequest(requestID, contextKey: contextKey) else { return }
            let sorted = fetchedEvents.sorted { $0.startsAt < $1.startsAt }
            upcomingEvents = sorted
            env.calendarEventsSnapshot = sorted
            dashboardDataContextKey = contextKey
            env.autoStatus.updateCalendarEvents(sorted)
            await env.notificationService.syncCalendarEventReminders(env.calendarEventsForLocalReminders(sorted))
            guard isCurrentDashboardRequest(requestID, contextKey: contextKey) else { return }
            calendarLoadError = nil
        } catch {
            guard isCurrentDashboardRequest(requestID, contextKey: contextKey) else { return }
            if dashboardDataContextKey == contextKey {
                if let cached = env.calendarEventsSnapshot {
                    upcomingEvents = cached.sorted { $0.startsAt < $1.startsAt }
                }
                calendarLoadError = nil
            } else {
                calendarLoadError = error.localizedDescription
            }
        }
        await partnerLocTask
    }

    private func isCurrentDashboardRequest(_ requestID: UUID, contextKey: String) -> Bool {
        !Task.isCancelled && dashboardRequestID == requestID && homeContextKey == contextKey
    }

    private func resetHomeContextState() {
        dashboardRequestID = nil
        isLoadingDashboard = false
        dashboardDataContextKey = nil
        calendarEditorContextKey = nil
        upcomingEvents = []
        calendarLoadError = nil
        homeToast = nil
        selectedCalendarEvent = nil
        selectedCalendarEventOccurrenceDate = nil
        selectedCalendarSpecial = nil
        editingCalendarEvent = nil
        pendingDeleteCalendarEvent = nil
        pendingCalendarEventEdit = nil
        pendingCalendarEventDelete = nil
        showCoupleEditSheet = false
        showQuickAddEventSheet = false
        showHomeMonthPicker = false
        showDateJumpPicker = false
        displayedMonth = env.clock.now
        selectedCalendarDate = env.clock.now
        monthJumpDate = env.clock.now
        lastObservedHomeDay = homeGregorianCal.startOfDay(for: env.clock.now)
    }

    private func syncHomeCalendarDayIfNeeded() {
        let calendar = homeGregorianCal
        let today = calendar.startOfDay(for: env.clock.now)
        guard let previousDay = lastObservedHomeDay else {
            lastObservedHomeDay = today
            return
        }
        guard !calendar.isDate(previousDay, inSameDayAs: today) else { return }

        let wasFollowingToday = calendar.isDate(selectedCalendarDate, inSameDayAs: previousDay)
            && calendar.isDate(displayedMonth, equalTo: previousDay, toGranularity: .month)
        let monthJumpFollowedToday = calendar.isDate(monthJumpDate, inSameDayAs: previousDay)
        lastObservedHomeDay = today
        guard wasFollowingToday else { return }

        selectedCalendarDate = today
        displayedMonth = today
        if monthJumpFollowedToday { monthJumpDate = today }
    }

    private func presentQuickAddCalendarEvent(defaultIsAnniversary: Bool = false) {
        quickAddEventDraftID = UUID()
        quickAddDefaultsToAnniversary = defaultIsAnniversary
        calendarEditorContextKey = homeContextKey
        showQuickAddEventSheet = true
    }

    private func persistCalendarEvent(_ event: CalendarEventItem, isEdit: Bool) async throws -> Bool {
        let contextKey = calendarEditorContextKey ?? homeContextKey
        guard contextKey == homeContextKey, let coupleID = env.couple?.id else {
            throw BackendError.forbidden("Không tìm thấy cặp đôi hiện tại.")
        }
        if isEdit {
            try await env.gateway.updateCalendarEvent(coupleId: coupleID, event: event)
        } else {
            try await env.gateway.addCalendarEvent(coupleId: coupleID, event: event)
        }
        guard contextKey == homeContextKey else {
            throw BackendError.forbidden("Cặp đôi đã thay đổi. Hãy mở lại lịch rồi thử lại.")
        }
        let reminderScheduled = await env.notificationService.scheduleCalendarEventReminder(event: event)
        guard contextKey == homeContextKey else {
            throw BackendError.forbidden("Cặp đôi đã thay đổi. Hãy mở lại lịch rồi thử lại.")
        }
        return reminderScheduled
    }

    private func handleSavedCalendarEvent(_ ev: CalendarEventItem, isEdit: Bool, reminderScheduled: Bool) {
        guard calendarEditorContextKey == homeContextKey else { return }
        if let idx = upcomingEvents.firstIndex(where: { $0.id == ev.id }) {
            upcomingEvents[idx] = ev
        } else {
            upcomingEvents.append(ev)
        }
        upcomingEvents.sort { $0.startsAt < $1.startsAt }
        env.calendarEventsSnapshot = upcomingEvents
        dashboardDataContextKey = homeContextKey
        calendarEditorContextKey = nil
        env.autoStatus.updateCalendarEvents(upcomingEvents)
        let focusDate: Date = {
            if ev.eventKind == "anniversary" {
                let cal = homeGregorianCal
                return nextAnnualOccurrence(of: ev.startsAt, from: cal.startOfDay(for: env.clock.now), cal: cal) ?? ev.startsAt
            }
            return ev.startsAt
        }()
        selectedCalendarDate = focusDate
        displayedMonth = focusDate
        monthJumpDate = focusDate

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
        withAnimation(UsTwoTheme.quickAnimation) { homeToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if homeToast == msg {
                withAnimation(.easeOut(duration: 0.25)) { homeToast = nil }
            }
        }
    }

    private func deleteCalendarEvent(_ ev: CalendarEventItem) async {
        let contextKey = homeContextKey
        do {
            try await env.gateway.deleteCalendarEvent(id: ev.id)
            guard homeContextKey == contextKey else { return }
            upcomingEvents.removeAll { $0.id == ev.id }
            env.calendarEventsSnapshot = upcomingEvents
            dashboardDataContextKey = contextKey
            env.autoStatus.updateCalendarEvents(upcomingEvents)
            env.notificationService.cancelCalendarEventReminder(eventId: ev.id)
            UsTwoHaptics.light()
            withAnimation(UsTwoTheme.quickAnimation) {
                homeToast = "Đã xóa \"\(ev.title)\"."
            }
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                if homeToast == "Đã xóa \"\(ev.title)\"." {
                    withAnimation(.easeOut(duration: 0.25)) { homeToast = nil }
                }
            }
        } catch {
            guard homeContextKey == contextKey else { return }
            withAnimation(UsTwoTheme.quickAnimation) {
                homeToast = "Chưa xóa được sự kiện: \(error.localizedDescription)"
            }
        }
    }

    private func handleCalendarDetailDismissal() {
        selectedCalendarEventOccurrenceDate = nil
        if let event = pendingCalendarEventEdit {
            pendingCalendarEventEdit = nil
            calendarEditorContextKey = homeContextKey
            editingCalendarEvent = event
        }
        if let event = pendingCalendarEventDelete {
            pendingCalendarEventDelete = nil
            pendingDeleteCalendarEvent = event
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

    private func formattedCurrentTime(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func formatTimeHHmm(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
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

private struct HeroHeartConnectorShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let left = leftCurve(in: rect)
        path.move(to: left.start)
        path.addCurve(
            to: left.end,
            control1: left.control1,
            control2: left.control2
        )

        let right = rightCurve(in: rect)
        path.move(to: right.start)
        path.addCurve(
            to: right.end,
            control1: right.control1,
            control2: right.control2
        )
        return path
    }

    private func leftCurve(in rect: CGRect) -> (start: CGPoint, control1: CGPoint, control2: CGPoint, end: CGPoint) {
        (
            CGPoint(x: max(8, rect.width * 0.18), y: rect.height * 0.50),
            CGPoint(x: rect.width * 0.36, y: rect.height * 0.58),
            CGPoint(x: rect.width * 0.40, y: rect.height * 0.38),
            CGPoint(x: rect.width * 0.5 - 11, y: rect.height * 0.32)
        )
    }

    private func rightCurve(in rect: CGRect) -> (start: CGPoint, control1: CGPoint, control2: CGPoint, end: CGPoint) {
        (
            CGPoint(x: min(rect.width - 8, rect.width * 0.82), y: rect.height * 0.50),
            CGPoint(x: rect.width * 0.64, y: rect.height * 0.58),
            CGPoint(x: rect.width * 0.60, y: rect.height * 0.38),
            CGPoint(x: rect.width * 0.5 + 11, y: rect.height * 0.32)
        )
    }
}

/// Reusable authorized moment photo & video loader with strict mediaId cancellation & stale-result protection (V6 Section 4.2).
public struct MomentImageView: View {
    @Environment(AppEnvironment.self) private var env
    let moment: MomentItem
    let contentMode: ContentMode
    let autoplayVideo: Bool
    let isVideoActive: Bool
    let requiresFullResolutionForLoad: Bool
    let allowsRemoteLoad: Bool
    let onLoadedChange: ((Bool) -> Void)?
    @State private var loadedData: Data?
    @State private var loadedMediaId: UUID?
    @State private var videoPosterImage: UIImage?
    @State private var cachedVideoURL: URL?
    @State private var isVideoMuted: Bool = true
    @State private var isMediaLoading = false
    @State private var mediaLoadFailed = false
    @State private var retryAttempt = 0

    public init(
        moment: MomentItem,
        contentMode: ContentMode = .fill,
        autoplayVideo: Bool = false,
        isVideoActive: Bool = true,
        requiresFullResolutionForLoad: Bool = false,
        allowsRemoteLoad: Bool = true,
        onLoadedChange: ((Bool) -> Void)? = nil
    ) {
        self.moment = moment
        self.contentMode = contentMode
        self.autoplayVideo = autoplayVideo
        self.isVideoActive = isVideoActive
        self.requiresFullResolutionForLoad = requiresFullResolutionForLoad
        self.allowsRemoteLoad = allowsRemoteLoad
        self.onLoadedChange = onLoadedChange
    }

    private var activeData: Data? {
        if loadedMediaId == moment.mediaId, let loadedData { return loadedData }
        if let thumb = moment.localThumbnailData { return thumb }
        if let thumb = env.mediaThumbnailCache[moment.mediaId] { return thumb }
        return env.mediaCache[moment.mediaId]
    }

    nonisolated private static func writeTempVideoURL(mediaId: UUID, data: Data) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ustwo_media_\(mediaId.uuidString.lowercased()).mp4")
        if !FileManager.default.fileExists(atPath: url.path) {
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
        }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                UsTwoTheme.surfaceElevated

                if let data = activeData {
                    if CameraMediaProcessor.isMP4VideoData(data) {
                        let resolvedVideoURL = (loadedMediaId == moment.mediaId ? cachedVideoURL : nil)
                        if autoplayVideo, let url = resolvedVideoURL {
                            ZStack(alignment: .topLeading) {
                                SquareVideoLoopView(
                                    videoURL: url,
                                    isMuted: isVideoMuted,
                                    isPlayingActive: isVideoActive,
                                    onFirstFrameReady: {
                                        if requiresFullResolutionForLoad { onLoadedChange?(true) }
                                    }
                                )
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
                                } else if isMediaLoading {
                                    UsTwoTheme.surfaceElevated
                                        .overlay { ProgressView().tint(UsTwoTheme.accent) }
                                } else {
                                    UsTwoTheme.surfaceElevated
                                        .overlay {
                                            Label("Video", systemImage: "video.fill")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(UsTwoTheme.textSecondary)
                                        }
                                }
                                if videoPosterImage != nil {
                                    Image(systemName: "play.circle.fill")
                                        .font(.system(size: min(36, geo.size.width * 0.34)))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                                }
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
                            ZStack {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .clipped()
                                if moment.isVideoMedia && !autoplayVideo {
                                    Image(systemName: "play.circle.fill")
                                        .font(.system(size: min(32, max(18, geo.size.width * 0.34))))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                                }
                            }
                        }
                    } else {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                } else {
                    if isMediaLoading {
                        ProgressView().tint(UsTwoTheme.textSecondary)
                    } else {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }

                if mediaLoadFailed {
                    if geo.size.width >= 140 {
                        VStack {
                            Spacer()
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("Không tải được khoảnh khắc")
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Button("Thử lại") {
                                    UsTwoHaptics.light()
                                    retryAttempt &+= 1
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(Color.black.opacity(0.68))
                            .clipShape(Capsule())
                            .padding(10)
                        }
                    } else {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .onAppear {
            if requiresFullResolutionForLoad {
                if loadedMediaId == moment.mediaId,
                   let loadedData,
                   !CameraMediaProcessor.isMP4VideoData(loadedData),
                   UIImage(data: loadedData) != nil {
                    onLoadedChange?(true)
                }
            } else if activeData != nil {
                onLoadedChange?(true)
            }
        }
        .task(id: "\(moment.mediaId.uuidString)-\(retryAttempt)") {
            let expectedId = moment.mediaId
            videoPosterImage = nil
            cachedVideoURL = nil
            loadedData = nil
            loadedMediaId = nil
            isMediaLoading = true
            mediaLoadFailed = false
            onLoadedChange?(false)
            if !allowsRemoteLoad {
                loadedMediaId = expectedId
                if let cached = moment.localThumbnailData ?? env.mediaThumbnailCache[expectedId] ?? env.mediaCache[expectedId] {
                    loadedData = cached
                    if CameraMediaProcessor.isMP4VideoData(cached) {
                        let writtenURL = await Task.detached(priority: .utility) {
                            Self.writeTempVideoURL(mediaId: expectedId, data: cached)
                        }.value
                        guard !Task.isCancelled, expectedId == moment.mediaId else { return }
                        cachedVideoURL = writtenURL
                    }
                }
                isMediaLoading = false
                return
            }
            let resolved: Data?
            if requiresFullResolutionForLoad {
                resolved = await env.loadFullResolutionMomentMediaData(mediaId: expectedId)
            } else if let existing = moment.localThumbnailData ?? env.mediaThumbnailCache[expectedId] ?? env.mediaCache[expectedId] {
                resolved = existing
            } else {
                resolved = await env.loadMediaThumbnailData(mediaId: expectedId)
            }
            guard !Task.isCancelled, expectedId == moment.mediaId else { return }
            loadedMediaId = expectedId
            loadedData = resolved
            if let data = resolved, CameraMediaProcessor.isMP4VideoData(data) {
                let writtenURL = await Task.detached(priority: .utility) {
                    Self.writeTempVideoURL(mediaId: expectedId, data: data)
                }.value
                guard !Task.isCancelled, expectedId == moment.mediaId else { return }
                cachedVideoURL = writtenURL
                if !autoplayVideo {
                    let posterData = await Task.detached(priority: .utility) {
                        CameraMediaProcessor.extractVideoThumbnailData(fromMP4Data: data, maxDimension: 420)
                    }.value
                    guard !Task.isCancelled, expectedId == moment.mediaId else { return }
                    if let posterData {
                        videoPosterImage = UIImage(data: posterData)
                    }
                }
            }
            isMediaLoading = false
            let hasRenderableMedia: Bool = {
                guard let data = resolved else { return false }
                if CameraMediaProcessor.isMP4VideoData(data) {
                    return autoplayVideo ? (cachedVideoURL != nil) : (videoPosterImage != nil)
                }
                return UIImage(data: data) != nil
            }()
            mediaLoadFailed = !hasRenderableMedia
            if requiresFullResolutionForLoad, autoplayVideo, let data = resolved, CameraMediaProcessor.isMP4VideoData(data) {
                // The hero reports ready only after AVPlayerLayer displays a decoded frame.
            } else {
                onLoadedChange?(hasRenderableMedia)
            }
        }
    }
}

/// Full-screen zoomable photo / native video viewer separating View vs Reply vs Save to Journal (U02 / U28 / V6-07).
public struct MomentFullScreenView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var videoSession: MomentVideoPlaybackSession
    let moment: MomentItem
    let navigationMoments: [MomentItem]
    let onMomentChange: ((MomentItem) -> Void)?
    @State private var activeMomentId: UUID?
    @State private var savedToJournal = false
    @State private var isSavingToJournal = false
    @State private var savedToPhotos = false
    @State private var isSavingToPhotos = false
    @State private var actionNotice: String?
    @State private var zoomScale: CGFloat = 1.0
    @State private var zoomOffset: CGSize = .zero
    @State private var pinchBaseScale: CGFloat = 1.0
    @State private var fullResolutionData: Data?
    @State private var mediaLoadFailed = false
    @State private var retryRevision = 0
    @State private var displayedFrameMomentId: UUID?
    @State private var isVideoScrubbing = false
    @State private var videoScrubValue: Double = 0
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var deleteError: String?
    @State private var isChromeVisible = true

    public init(
        moment: MomentItem,
        navigationMoments: [MomentItem] = [],
        onMomentChange: ((MomentItem) -> Void)? = nil,
        videoSession: MomentVideoPlaybackSession
    ) {
        self.moment = moment
        self.navigationMoments = navigationMoments
        self.onMomentChange = onMomentChange
        self.videoSession = videoSession
    }

    private var videoOwner: String { "viewer:\(moment.id.uuidString)" }
    private var displayedFrameToken: String { displayedFrameMomentId?.uuidString ?? String() }
    private var isVideoMoment: Bool {
        if moment.mediaKind?.lowercased() == "video" { return true }
        if let data = fullResolutionData, CameraMediaProcessor.isMP4VideoData(data) { return true }
        return false
    }

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                if isChromeVisible {
                HStack(spacing: 10) {
                    let isMine = moment.senderId == env.activeUserId
                    AvatarBadgeView(
                        initials: String((isMine ? env.selfDisplayLabel : env.partnerDisplayLabel).prefix(1)),
                        imageData: isMine ? env.resolvedSelfAvatarData : env.resolvedPartnerAvatarData,
                        size: 40,
                        accent: UsTwoTheme.sage,
                        borderColor: UsTwoTheme.divider,
                        borderWidth: 1
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isMine ? env.selfDisplayLabel : env.partnerDisplayLabel)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text(moment.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    Spacer()
                    if isMine {
                        Button {
                            showDeleteConfirm = true
                        } label: {
                            Image(systemName: "trash")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(width: 44, height: 44)
                        }
                        .disabled(isDeleting)
                        .accessibilityLabel("Thu hồi khoảnh khắc")
                    }
                    Button {
                        videoSession.setSurfaceActive(false, owner: videoOwner)
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Đóng khoảnh khắc")
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .transition(.opacity)
                }

                Spacer(minLength: 8)
                ZStack {
                    if isVideoMoment,
                       videoSession.momentId == moment.id,
                       let player = videoSession.player,
                       videoSession.loadState != .failed {
                        GeometryReader { proxy in
                            ZStack(alignment: .bottom) {
                                MomentPlayerLayerView(player: player, gravity: .aspectFit) {
                                    displayedFrameMomentId = moment.id
                                }
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .contentShape(Rectangle())
                                .simultaneousGesture(
                                    SpatialTapGesture(count: 1)
                                        .onEnded { _ in
                                            withAnimation(UsTwoTheme.quickAnimation) { isChromeVisible.toggle() }
                                        }
                                )
                                .simultaneousGesture(
                                    DragGesture(minimumDistance: 45)
                                        .onEnded { value in
                                            guard !isVideoScrubbing else { return }
                                            if abs(value.translation.width) > abs(value.translation.height) * 1.25 {
                                                stepMoment(direction: value.translation.width < 0 ? 1 : -1)
                                            } else if value.translation.height > 110 {
                                                dismiss()
                                            }
                                        }
                                )

                                if videoSession.isBuffering {
                                    ProgressView()
                                        .tint(.white)
                                        .padding(8)
                                        .background(Color.black.opacity(0.4), in: Circle())
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .allowsHitTesting(false)
                                }

                                if isChromeVisible {
                                HStack(spacing: 10) {
                                    Button {
                                        videoSession.togglePlayback()
                                    } label: {
                                        Image(systemName: videoSession.wantsPlayback ? "pause.fill" : "play.fill")
                                            .font(.system(size: 18, weight: .semibold))
                                            .frame(width: 42, height: 42)
                                    }
                                    .accessibilityLabel(videoSession.wantsPlayback ? "Tạm dừng video" : "Phát video")

                                    Text("\(viewerVideoTime(videoSession.currentTime)) / \(viewerVideoTime(videoSession.duration))")
                                        .font(.caption.monospacedDigit().weight(.medium))
                                        .fixedSize()

                                    Slider(
                                        value: $videoScrubValue,
                                        in: 0...max(videoSession.duration, 0.1),
                                        onEditingChanged: { editing in
                                            isVideoScrubbing = editing
                                            if editing { videoSession.beginScrubbing() }
                                            else { videoSession.endScrubbing(at: videoScrubValue) }
                                        }
                                    )
                                    .tint(.white)
                                    .disabled(videoSession.duration <= 0)
                                    .accessibilityLabel("Tua video")
                                    .accessibilityValue("\(Int(videoScrubValue.rounded())) trên \(Int(max(videoSession.duration, 0).rounded())) giây")
                                    .accessibilityAdjustableAction { direction in
                                        let step: Double = direction == .increment ? 1 : -1
                                        videoSession.seek(
                                            to: min(max(videoSession.currentTime + step, 0), max(videoSession.duration, 0)),
                                            resumePlayback: videoSession.wantsPlayback
                                        )
                                    }

                                    Button {
                                        videoSession.setMuted(!videoSession.isMuted)
                                    } label: {
                                        Image(systemName: videoSession.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                            .font(.system(size: 17, weight: .semibold))
                                            .frame(width: 42, height: 42)
                                    }
                                    .disabled(!videoSession.hasAudioTrack)
                                    .accessibilityLabel(videoSession.isMuted ? "Bật tiếng" : "Tắt tiếng")
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .background(.black.opacity(0.58), in: Capsule())
                                .padding(12)
                                .transition(.opacity)
                                .onAppear {
                                    if !isVideoScrubbing { videoScrubValue = videoSession.currentTime }
                                }
                                .onChange(of: videoScrubValue) { _, value in
                                    if isVideoScrubbing { videoScrubValue = value; videoSession.updateScrubbing(to: value) }
                                }
                                }
                            }
                            .onChange(of: videoSession.currentTime) { _, value in
                                if !isVideoScrubbing { videoScrubValue = value }
                            }
                            .frame(width: proxy.size.width, height: proxy.size.height)
                        }
                        .accessibilityElement(children: .contain)
                    } else if isVideoMoment,
                              mediaLoadFailed || (videoSession.momentId == moment.id && videoSession.loadState == .failed) {
                        ZStack {
                            MomentImageView(moment: moment, contentMode: .fit, autoplayVideo: false)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .blur(radius: 9)
                                .overlay(Color.black.opacity(0.44))
                            VStack(spacing: 12) {
                                Image(systemName: "video.slash")
                                    .font(.system(size: 42))
                                Text(env.syncEngine.isOnline ? "Chưa tải được video" : "Bạn đang ngoại tuyến")
                                    .font(.headline.weight(.semibold))
                                Button {
                                    mediaLoadFailed = false
                                    videoSession.invalidate(momentId: moment.id)
                                    retryRevision &+= 1
                                } label: {
                                    Label("Thử lại", systemImage: "arrow.clockwise")
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 18)
                                        .frame(minHeight: 44)
                                        .background(UsTwoTheme.surfaceElevated, in: Capsule())
                                        .foregroundStyle(UsTwoTheme.accent)
                                }
                            }
                            .foregroundStyle(.white)
                        }
                    } else if let data = fullResolutionData, let image = UIImage(data: data) {
                        GeometryReader { proxy in
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .onAppear { displayedFrameMomentId = moment.id }
                                .scaleEffect(zoomScale)
                                .offset(zoomOffset)
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .contentShape(Rectangle())
                                .gesture(
                                    MagnificationGesture()
                                        .onChanged { value in zoomScale = min(max(1, pinchBaseScale * value), 3) }
                                        .onEnded { _ in
                                            pinchBaseScale = zoomScale
                                            if zoomScale <= 1.05 { zoomScale = 1; pinchBaseScale = 1; zoomOffset = .zero }
                                        }
                                )
                                .simultaneousGesture(
                                    DragGesture(minimumDistance: 20)
                                        .onEnded { value in
                                            if zoomScale > 1.05 {
                                                let limitX = max(0, proxy.size.width * (zoomScale - 1) / 2)
                                                let limitY = max(0, proxy.size.height * (zoomScale - 1) / 2)
                                                zoomOffset = CGSize(
                                                    width: min(max(zoomOffset.width + value.translation.width, -limitX), limitX),
                                                    height: min(max(zoomOffset.height + value.translation.height, -limitY), limitY)
                                                )
                                            } else if abs(value.translation.width) > abs(value.translation.height) * 1.25 {
                                                stepMoment(direction: value.translation.width < 0 ? 1 : -1)
                                            } else if value.translation.height > 110 {
                                                dismiss()
                                            }
                                        }
                                )
                                .gesture(
                                    TapGesture(count: 2)
                                        .exclusively(before: TapGesture(count: 1))
                                        .onEnded { result in
                                            switch result {
                                            case .first(_):
                                                withAnimation(UsTwoTheme.quickAnimation) {
                                                    if zoomScale > 1.05 {
                                                        zoomScale = 1
                                                        pinchBaseScale = 1
                                                        zoomOffset = .zero
                                                    } else {
                                                        zoomScale = 2
                                                        pinchBaseScale = 2
                                                    }
                                                }
                                            case .second(_):
                                                withAnimation(UsTwoTheme.quickAnimation) { isChromeVisible.toggle() }
                                            }
                                        }
                                )
                        }
                    } else if !mediaLoadFailed && actionNotice == nil {
                        ZStack {
                            MomentImageView(moment: moment, contentMode: .fit, autoplayVideo: false)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .opacity(0.72)
                                .allowsHitTesting(false)
                            ProgressView("Đang tải ảnh gốc…")
                                .tint(UsTwoTheme.accent)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                                .padding(12)
                                .background(UsTwoTheme.surfaceElevated.opacity(0.94), in: Capsule())
                        }
                    } else {
                        Text(actionNotice ?? "Không tải được khoảnh khắc.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(24)
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 45)
                        .onEnded { value in
                            guard !isVideoMoment, !isVideoScrubbing, zoomScale <= 1.05, fullResolutionData == nil else { return }
                            if abs(value.translation.width) > abs(value.translation.height) * 1.25 {
                                stepMoment(direction: value.translation.width < 0 ? 1 : -1)
                            } else if value.translation.height > 110 {
                                dismiss()
                            }
                        }
                )
                .padding(.horizontal, 10)

                Spacer(minLength: 8)
                if isChromeVisible {
                VStack(alignment: .leading, spacing: 12) {
                    if let styled = StyledCaption.parse(moment.caption) {
                        let isStyledTag = moment.caption?.hasPrefix("[style:") == true
                        let hexUpper = styled.colorHex.uppercased()
                        let isLightInk = hexUpper == "#FFFFFF" || hexUpper == "#FCEBD5" || hexUpper == "#FFFDF9"
                        Text(styled.text)
                            .font(styled.fontStyle.swiftUIFont(size: 20))
                            .foregroundStyle((isStyledTag && !isLightInk) ? styled.color : UsTwoTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let actionNotice {
                        Text(actionNotice)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    if let deleteError {
                        Text(deleteError)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                    HStack(spacing: 8) {
                        viewerAction("Trả lời", icon: "arrowshape.turn.up.left") {
                            Task {
                                videoSession.setSurfaceActive(false, owner: videoOwner)
                                guard let messageId = await env.resolveLinkedMessageId(for: moment) else {
                                    env.replyToMoment(moment)
                                    dismiss()
                                    return
                                }
                                let cleanCaption = StyledCaption.parse(moment.caption)?.text
                                env.replyingToMessage = env.messages.first(where: { $0.id == messageId })
                                    ?? ChatMessageItem(
                                        id: messageId,
                                        seq: 0,
                                        clientMessageId: "moment-linked:\(moment.id.uuidString.lowercased())",
                                        coupleId: moment.coupleId,
                                        senderId: moment.senderId,
                                        kind: isVideoMoment ? "video" : "moment",
                                        body: cleanCaption?.isEmpty == false ? cleanCaption : (isVideoMoment ? "Video khoảnh khắc" : "Khoảnh khắc"),
                                        mediaId: moment.mediaId,
                                        momentId: moment.id,
                                        replyToMessageId: nil,
                                        stickerKey: nil,
                                        isPinned: false,
                                        isFavorite: false,
                                        isOneTime: false,
                                        disappearAfterSeconds: nil,
                                        expiresAt: nil,
                                        scheduledFor: nil,
                                        editedAt: nil,
                                        recalledAt: nil,
                                        reactions: [:],
                                        deliveryState: .sent,
                                        createdAt: moment.createdAt
                                    )
                                env.focusedMessageId = messageId
                                env.selectedTab = .chat
                                dismiss()
                            }
                        }
                        viewerAction(isSavingToJournal ? "Đang lưu" : (savedToJournal ? "Đã lưu" : "Nhật ký"), icon: savedToJournal ? "checkmark" : "book") {
                            Task { await saveAsJournal() }
                        }
                        .disabled(savedToJournal || isSavingToJournal)
                        viewerAction(isSavingToPhotos ? "Đang lưu" : (savedToPhotos ? "Đã lưu" : "Lưu máy"), icon: savedToPhotos ? "checkmark" : "arrow.down.to.line") {
                            Task { await saveToPhotoLibrary() }
                        }
                        .disabled(isSavingToPhotos || savedToPhotos)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .transition(.opacity)
                }
            }
        }
        .task(id: "\(moment.mediaId.uuidString)-\(retryRevision)") {
            let alreadyReadyVideo = isVideoMoment
                && videoSession.momentId == moment.id
                && videoSession.mediaId == moment.mediaId
                && videoSession.loadState == .ready
            videoSession.setSurfaceActive(false, owner: videoOwner)
            activeMomentId = moment.id
            fullResolutionData = nil
            mediaLoadFailed = false
            if !alreadyReadyVideo {
                displayedFrameMomentId = nil
            }
            zoomScale = 1
            pinchBaseScale = 1
            zoomOffset = .zero
            savedToJournal = false
            isSavingToJournal = false
            savedToPhotos = false
            isSavingToPhotos = false
            showDeleteConfirm = false
            isDeleting = false
            deleteError = nil
            actionNotice = nil
            let data = await env.loadFullResolutionMomentMediaData(mediaId: moment.mediaId)
            guard !Task.isCancelled else { return }
            fullResolutionData = data
            let resolvedIsVideo = moment.mediaKind?.lowercased() == "video"
                || (data.map(CameraMediaProcessor.isMP4VideoData) == true)
            if resolvedIsVideo {
                guard let data, CameraMediaProcessor.isMP4VideoData(data) else {
                    if data != nil { env.purgeMomentMediaCache(mediaId: moment.mediaId) }
                    mediaLoadFailed = true
                    return
                }
                do {
                    try await videoSession.prepare(momentId: moment.id, mediaId: moment.mediaId, videoData: data, durationSeconds: moment.durationSeconds)
                    guard !Task.isCancelled, videoSession.momentId == moment.id else { return }
                    videoScrubValue = videoSession.currentTime
                    videoSession.setSurfaceActive(scenePhase == .active && env.appLock.isUnlocked, owner: videoOwner)
                    videoSession.resumeForFullScreen()
                } catch {
                    if !Task.isCancelled { mediaLoadFailed = true }
                }
            } else if data == nil || (data.flatMap(UIImage.init(data:)) == nil) {
                actionNotice = "Không tải được khoảnh khắc. Hãy thử lại khi có mạng."
            }
        }
        .task(id: "viewer-\(moment.id.uuidString)-\(videoSession.loadState)-\(displayedFrameToken)") {
            guard isVideoMoment,
                  videoSession.momentId == moment.id,
                  videoSession.loadState == .ready,
                  displayedFrameMomentId != moment.id else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled,
                  videoSession.momentId == moment.id,
                  videoSession.loadState == .ready,
                  displayedFrameMomentId != moment.id else { return }
            mediaLoadFailed = true
            videoSession.setSurfaceActive(false, owner: videoOwner)
        }
        .task(id: "seen-\(moment.id.uuidString)-\(displayedFrameToken)-\(scenePhase == .active)-\(env.appLock.isUnlocked)-\(isSavingToPhotos)-\(showDeleteConfirm)-\(isDeleting)") {
            guard displayedFrameMomentId == moment.id,
                  activeMomentId == moment.id,
                  moment.senderId != env.activeUserId,
                  scenePhase == .active,
                  env.appLock.isUnlocked,
                  !isSavingToPhotos,
                  !showDeleteConfirm,
                  !isDeleting else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled,
                  displayedFrameMomentId == moment.id,
                  activeMomentId == moment.id,
                  scenePhase == .active,
                  env.appLock.isUnlocked,
                  !isSavingToPhotos,
                  !showDeleteConfirm,
                  !isDeleting else { return }
            await env.commitMomentSeen(moment.id)
        }
        .onDisappear {
            videoSession.setSurfaceActive(false, owner: videoOwner)
        }
        .onChange(of: scenePhase) { _, phase in
            videoSession.setSurfaceActive(phase == .active && env.appLock.isUnlocked, owner: videoOwner)
        }
        .onChange(of: env.appLock.isUnlocked) { _, unlocked in
            videoSession.setSurfaceActive(unlocked && scenePhase == .active, owner: videoOwner)
        }
        .confirmationDialog("Thu hồi khoảnh khắc?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Thu hồi", role: .destructive) { Task { await deleteOwnMoment() } }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text(isVideoMoment
                ? "Video này sẽ không còn xuất hiện trong Khoảnh khắc và Album của hai bạn."
                : "Ảnh này sẽ không còn xuất hiện trong Khoảnh khắc và Album của hai bạn.")
        }
        .preferredColorScheme(.light)
    }

    private func viewerAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(UsTwoTheme.accent)
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func stepMoment(direction: Int) {
        guard !showDeleteConfirm, !isDeleting, !isSavingToJournal, !isSavingToPhotos,
              !navigationMoments.isEmpty,
              let index = navigationMoments.firstIndex(where: { $0.id == moment.id }) else { return }
        let next = index + direction
        guard navigationMoments.indices.contains(next) else { return }
        UsTwoHaptics.light()
        videoSession.setSurfaceActive(false, owner: videoOwner)
        onMomentChange?(navigationMoments[next])
    }

    private func viewerVideoTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        return String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }

    private func saveToPhotoLibrary() async {
        let targetId = moment.id
        let targetMediaId = moment.mediaId
        isSavingToPhotos = true
        actionNotice = nil
        defer {
            if activeMomentId == targetId { isSavingToPhotos = false }
        }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard activeMomentId == targetId, !Task.isCancelled else { return }
        guard status == .authorized || status == .limited else {
            setActionNotice("Hãy cấp quyền Thêm vào Thư viện ảnh trong Cài đặt iPhone.", for: targetId)
            return
        }

        let data: Data?
        if let fullResolutionData {
            data = fullResolutionData
        } else {
            data = await env.loadFullResolutionMomentMediaData(mediaId: targetMediaId)
        }
        guard activeMomentId == targetId, !Task.isCancelled else { return }
        guard let mediaBytes = data, !mediaBytes.isEmpty else {
            setActionNotice("Chưa tải được dữ liệu gốc để lưu.", for: targetId)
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
                setActionNotice("Định dạng ảnh không hợp lệ.", for: targetId)
                return
            }
            if activeMomentId == targetId {
                savedToPhotos = true
                actionNotice = isVideo ? "Đã lưu video vào Thư viện ảnh." : "Đã lưu ảnh vào Thư viện ảnh."
                UsTwoHaptics.success()
            }
        } catch {
            setActionNotice("Không lưu được vào Thư viện ảnh: \(error.localizedDescription)", for: targetId)
        }
    }

    private func saveAsJournal() async {
        guard !savedToJournal, !isSavingToJournal,
              let cid = env.couple?.id, let uid = env.activeUserId else { return }
        let targetId = moment.id
        isSavingToJournal = true
        defer {
            if activeMomentId == targetId { isSavingToJournal = false }
        }
        let cleanCaption = StyledCaption.parse(moment.caption)?.text ?? ""
        let entry = JournalEntryItem(
            id: journalReferenceId(coupleId: cid, authorId: uid, momentId: moment.id), authorId: uid,
            title: cleanCaption.isEmpty ? "Khoảnh khắc đáng nhớ" : cleanCaption,
            entryDate: moment.createdAt, body: cleanCaption,
            mediaId: moment.mediaId, placeName: nil, isReference: true
        )
        do {
            try await env.gateway.saveJournalEntry(coupleId: cid, entry: entry)
            if activeMomentId == targetId {
                savedToJournal = true
                actionNotice = "Đã lưu vào Nhật ký."
            }
        } catch {
            setActionNotice("Chưa lưu được vào Nhật ký: \(error.localizedDescription)", for: targetId)
        }
    }

    private func setActionNotice(_ message: String, for targetId: UUID) {
        guard activeMomentId == targetId else { return }
        actionNotice = message
    }

    private func journalReferenceId(coupleId: UUID, authorId: UUID, momentId: UUID) -> UUID {
        var bytes = Array(SHA256.hash(data: Data("\(coupleId.uuidString)|\(authorId.uuidString)|\(momentId.uuidString)".utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    private func deleteOwnMoment() async {
        let targetId = moment.id
        isDeleting = true
        deleteError = nil
        defer { if activeMomentId == targetId { isDeleting = false } }
        do {
            try await env.deleteMoment(moment)
            videoSession.setSurfaceActive(false, owner: videoOwner)
            UsTwoHaptics.success()
            if activeMomentId == targetId { dismiss() }
        } catch {
            if activeMomentId == targetId {
                deleteError = "Chưa thu hồi được khoảnh khắc: \(error.localizedDescription)"
            }
        }
    }
}

/// Unified shared-calendar detail sheet for scheduled events and recurring anniversaries.
struct HomeCalendarEventDetailSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    let title: String
    let subtitle: String?
    let startsAt: Date
    let endsAt: Date?
    let placeName: String?
    let notes: String?
    let isAnniversary: Bool
    let anniversaryEventId: UUID?
    let anniversaryCounterDay: Int?
    let timeZone: String
    let occurrenceDate: Date?
    let onEdit: (() -> Void)?
    let onDelete: (() -> Void)?
    @State private var showAnniversaryMedia = false

    init(
        event: CalendarEventItem,
        timeZone: String,
        occurrenceDate: Date? = nil,
        onEdit: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        title = event.title
        subtitle = nil
        startsAt = event.startsAt
        endsAt = event.endsAt
        placeName = event.placeName
        notes = event.notes
        isAnniversary = event.eventKind == "anniversary"
        anniversaryEventId = event.eventKind == "anniversary" ? event.id : nil
        anniversaryCounterDay = nil
        self.timeZone = timeZone
        self.occurrenceDate = occurrenceDate
        self.onEdit = onEdit
        self.onDelete = onDelete
    }

    init(title: String, subtitle: String, date: Date, timeZone: String, counterDay: Int? = nil) {
        self.title = title
        self.subtitle = subtitle
        startsAt = date
        endsAt = nil
        placeName = nil
        notes = nil
        isAnniversary = true
        anniversaryEventId = nil
        anniversaryCounterDay = counterDay
        self.timeZone = timeZone
        occurrenceDate = nil
        onEdit = nil
        onDelete = nil
    }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = TimeZone(identifier: timeZone) ?? .current
        formatter.dateFormat = "EEEE, d MMMM yyyy"
        return formatter.string(from: occurrenceDate ?? startsAt)
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = TimeZone(identifier: timeZone) ?? .current
        formatter.dateFormat = "HH:mm"
        let start = formatter.string(from: startsAt)
        guard let endsAt, endsAt > startsAt else { return start }
        return "\(start) – \(formatter.string(from: endsAt))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(title)
                        .font(UsTwoTheme.editorialTitle(28))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)

                    VStack(alignment: .leading, spacing: 12) {
                        Label(dateText, systemImage: "calendar")
                        if isAnniversary {
                            Label("Lặp lại hằng năm", systemImage: "repeat")
                            if anniversaryEventId != nil {
                                Label("Nhắc hằng năm lúc 9:00", systemImage: "bell")
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            } else {
                                Label("Mốc đặc biệt của hai bạn", systemImage: "sparkles")
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        } else {
                            Label(timeText, systemImage: "clock")
                            Label("Nhắc trước 15 phút & đúng giờ", systemImage: "bell")
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        if let place = placeName?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Label(place, systemImage: "mappin.and.ellipse")
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 6)
                                if let encoded = place.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                                   let mapsURL = URL(string: "https://maps.apple.com/?q=\(encoded)") {
                                    Button {
                                        UIApplication.shared.open(mapsURL)
                                    } label: {
                                        Label("Chỉ đường", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.accent)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(UsTwoTheme.accentSoft, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .font(.body)
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }

                    if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("Ghi chú")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            Text(notes)
                                .font(.body)
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 2)
                    }

                    if isAnniversary && (anniversaryEventId != nil || anniversaryCounterDay != nil) {
                        Button {
                            showAnniversaryMedia = true
                        } label: {
                            Label("Ảnh và video kỷ niệm", systemImage: "photo.on.rectangle.angled")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 50)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(UsTwoTheme.accent)
                    }

                    Button {
                        let summary = isAnniversary
                            ? "Kỷ niệm: \"\(title)\" (\(dateText))"
                            : "Lịch hẹn: \"\(title)\" · \(dateText), \(timeText)"
                        dismiss()
                        GameLiveSyncHelper.openTopicInChat(
                            env: env,
                            topicKey: "cal-\(anniversaryEventId?.uuidString.lowercased() ?? String(Int(startsAt.timeIntervalSince1970)))",
                            summary: summary
                        )
                    } label: {
                        Label("Nhắn vào Chat để bàn thêm", systemImage: "bubble.left.and.bubble.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(UsTwoTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(UsTwoTheme.background)
            .navigationTitle(isAnniversary ? "Chi tiết kỷ niệm" : "Chi tiết sự kiện")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let onEdit, let onDelete {
                    HStack(spacing: 12) {
                        Button(role: .destructive, action: onDelete) {
                            Label("Xóa", systemImage: "trash")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 48)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(UsTwoTheme.statusDanger)

                        Button(action: onEdit) {
                            Label("Chỉnh sửa", systemImage: "pencil")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 48)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(UsTwoTheme.accent)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                    .background(.regularMaterial)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showAnniversaryMedia) {
            AnniversaryMediaGallerySheet(
                eventId: anniversaryEventId,
                counterDay: anniversaryCounterDay,
                title: "Ảnh & video kỷ niệm"
            )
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
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var pendingCoverImage: UIImage?
    @State private var showCoverCropEditor = false
    @State private var isUpdatingCover = false
    @State private var coverError: String?
    @FocusState private var focusedField: EditorField?

    private enum EditorField: Hashable {
        case coupleName
        case counterLabel
    }

    private var coupleCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        return calendar
    }

    var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        couplePreviewCard
                        coupleInfoRowsCard

                        if let coverError {
                            Label(coverError, systemImage: "exclamationmark.circle.fill")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(UsTwoTheme.statusDanger)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(UsTwoTheme.statusDanger.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        if let errorMessage {
                            Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(UsTwoTheme.statusDanger)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(UsTwoTheme.statusDanger.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 20)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                saveBar
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    Text("Thông tin hai đứa")
                        .font(UsTwoTheme.editorialTitle(18))
                        .foregroundStyle(UsTwoTheme.textPrimary)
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
            .onChange(of: coverPickerItem) { _, item in
                guard let item else { return }
                Task { @MainActor in
                    coverError = nil
                    defer { coverPickerItem = nil }
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self),
                              let image = Self.downsampledCoverImage(from: data) else {
                            coverError = "Không đọc được ảnh này. Hãy thử chọn ảnh khác."
                            return
                        }
                        pendingCoverImage = image
                        showCoverCropEditor = true
                    } catch {
                        coverError = "Không mở được ảnh: \(error.localizedDescription)"
                    }
                }
            }
            .sheet(isPresented: $showCoverCropEditor, onDismiss: { pendingCoverImage = nil }) {
                if let pendingCoverImage {
                    CoverCropEditorSheet(image: pendingCoverImage) { croppedData in
                        Task { await saveCover(imageData: croppedData) }
                    }
                }
            }
        }
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var couplePreviewCard: some View {
        let cover = env.resolvedCoupleCoverData.flatMap(UIImage.init(data:))

        return ZStack(alignment: .bottomLeading) {
            GeometryReader { geometry in
                Group {
                    if let cover {
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [UsTwoTheme.surfaceElevated, UsTwoTheme.accent.opacity(0.48)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            }
            .allowsHitTesting(false)

            LinearGradient(
                colors: [.clear, .black.opacity(0.58)],
                startPoint: .center,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            HStack(spacing: 12) {
                HStack(spacing: -9) {
                    AvatarBadgeView(
                        initials: String(env.selfDisplayLabel.prefix(1)),
                        imageData: env.resolvedSelfAvatarData,
                        size: 44,
                        accent: UsTwoTheme.accent,
                        borderColor: UsTwoTheme.background,
                        borderWidth: 2
                    )
                    AvatarBadgeView(
                        initials: String(env.partnerDisplayLabel.prefix(1)),
                        imageData: env.resolvedPartnerAvatarData,
                        size: 44,
                        accent: UsTwoTheme.sage,
                        borderColor: UsTwoTheme.background,
                        borderWidth: 2
                    )
                }
                Spacer(minLength: 0)
                PhotosPicker(selection: $coverPickerItem, matching: .images) {
                    HStack(spacing: 7) {
                        if isUpdatingCover {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(isUpdatingCover ? "Đang lưu" : "Đổi ảnh bìa")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 42)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isUpdatingCover)
                .accessibilityLabel(isUpdatingCover ? "Đang lưu ảnh bìa" : "Đổi ảnh bìa")
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 252)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.55), lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.1), radius: 12, y: 5)
    }

    private var coupleInfoRowsCard: some View {
        editorCard {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    compactRowIcon("person.2.fill")
                    Text("Tên hai đứa")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    TextField("Tên hai đứa", text: $coupleName)
                        .font(.subheadline)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .focused($focusedField, equals: .coupleName)
                        .onSubmit { focusedField = nil }
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 138)
                        .accessibilityLabel("Tên hai đứa")
                }
                .frame(minHeight: 54)

                if hasStartDate {
                    compactRowDivider

                    HStack(spacing: 10) {
                        compactRowIcon("calendar")
                        Text("Ngày")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        DatePicker("Ngày bắt đầu", selection: $startDate, in: ...env.clock.now, displayedComponents: .date)
                            .labelsHidden()
                            .datePickerStyle(.compact)
                            .environment(\.calendar, coupleCalendar)
                            .environment(\.timeZone, coupleCalendar.timeZone)
                            .accessibilityLabel("Ngày bắt đầu")
                    }
                    .frame(minHeight: 54)
                }

                compactRowDivider

                HStack(spacing: 10) {
                    compactRowIcon("tag")
                    Text("Nhãn bộ đếm")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    TextField("ngày quen nhau", text: $counterLabel)
                        .font(.subheadline)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.done)
                        .focused($focusedField, equals: .counterLabel)
                        .onSubmit { focusedField = nil }
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 146)
                        .accessibilityLabel("Nhãn bộ đếm")
                }
                .frame(minHeight: 54)

                if focusedField == .counterLabel {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CoupleCalendarMath.suggestedCounterLabels, id: \.self) { suggestion in
                                let selected = counterLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == suggestion.lowercased()
                                Button {
                                    UsTwoHaptics.light()
                                    counterLabel = suggestion
                                    focusedField = nil
                                } label: {
                                    Text(suggestion)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(selected ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 38)
                                        .background(selected ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                compactRowDivider

                HStack(spacing: 10) {
                    compactRowIcon("stopwatch")
                    Text("Đếm ngày")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Spacer()
                    Toggle("Đếm ngày", isOn: $hasStartDate)
                        .labelsHidden()
                        .fixedSize()
                        .tint(UsTwoTheme.accent)
                }
                .frame(minHeight: 54)
            }
        }
    }

    private var compactRowDivider: some View {
        UsTwoTheme.divider
            .frame(height: 1)
            .padding(.leading, 46)
    }

    private func compactRowIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(UsTwoTheme.textSecondary)
            .frame(width: 36, height: 36)
            .accessibilityHidden(true)
    }

    private var saveBar: some View {
        Button {
            focusedField = nil
            Task { await save() }
        } label: {
            HStack(spacing: 9) {
                if isSaving {
                    ProgressView()
                        .tint(UsTwoTheme.onAccent)
                } else {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.bold))
                }
                Text(isSaving ? "Đang lưu..." : "Lưu thay đổi")
                    .font(UsTwoTheme.editorialTitle(17))
            }
            .foregroundStyle(UsTwoTheme.onAccent)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 54)
            .background(UsTwoTheme.accent, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isSaving || isUpdatingCover)
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background {
            UsTwoTheme.background
                .overlay(alignment: .top) { UsTwoTheme.divider.frame(height: 1) }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func editorCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .background(UsTwoTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(UsTwoTheme.divider.opacity(0.75), lineWidth: 1)
            }
    }

    private static func downsampledCoverImage(from data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2_400
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    private func saveCover(imageData: Data) async {
        isUpdatingCover = true
        coverError = nil
        defer { isUpdatingCover = false }

        do {
            try await env.updateCoupleCoverMedia(imageData: imageData)
            UsTwoHaptics.success()
        } catch {
            coverError = "Chưa đổi được ảnh bìa: \(error.localizedDescription)"
        }
    }

    private func save() async {
        guard let couple = env.couple else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let finalName = coupleName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = finalName.isEmpty ? "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)" : finalName
        let resolvedLabel = CoupleCalendarMath.normalizedCounterLabel(counterLabel)
        let chosenDate = hasStartDate ? min(startDate, env.clock.now) : nil

        do {
            try await env.gateway.updateCoupleInfo(
                coupleId: couple.id,
                name: resolvedName,
                startDate: chosenDate,
                timezone: couple.timezone,
                dayCounterLabel: resolvedLabel
            )
            guard env.couple?.id == couple.id else { return }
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

private struct CoverCropEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let image: UIImage
    let onSave: (Data) -> Void

    @State private var zoom: CGFloat = 1
    @State private var committedZoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var dragOrigin: CGSize = .zero
    @State private var isDragging = false
    @State private var viewportSize: CGSize = .zero
    @State private var cropError: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Kéo ảnh để căn · Chụm hoặc kéo thanh để phóng to")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                cropCanvas

                HStack(spacing: 12) {
                    Image(systemName: "minus.magnifyingglass")
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .accessibilityHidden(true)
                    Slider(value: zoomBinding, in: 1...4)
                        .tint(UsTwoTheme.accent)
                        .accessibilityLabel("Thu phóng ảnh bìa")
                    Image(systemName: "plus.magnifyingglass")
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .accessibilityHidden(true)
                }

                Button("Đặt lại khung") {
                    zoom = 1
                    committedZoom = 1
                    offset = .zero
                    UsTwoHaptics.light()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UsTwoTheme.accent)
                .frame(minHeight: 44)

                if let cropError {
                    Text(cropError)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .background(UsTwoTheme.background.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button {
                    guard let data = renderedCropData() else {
                        cropError = "Không tạo được ảnh bìa. Hãy căn lại rồi thử lần nữa."
                        return
                    }
                    UsTwoHaptics.light()
                    onSave(data)
                    dismiss()
                } label: {
                    Text("Dùng ảnh này")
                        .font(UsTwoTheme.editorialTitle(17))
                        .foregroundStyle(UsTwoTheme.onAccent)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 54)
                        .background(UsTwoTheme.accent, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .background {
                    UsTwoTheme.background
                        .overlay(alignment: .top) { UsTwoTheme.divider.frame(height: 1) }
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            .navigationTitle("Căn ảnh bìa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var cropCanvas: some View {
        GeometryReader { geometry in
            let viewport = geometry.size
            let fittedSize = fittedImageSize(in: viewport)

            ZStack {
                Color.black

                Image(uiImage: image)
                    .resizable()
                    .frame(width: fittedSize.width, height: fittedSize.height)
                    .scaleEffect(zoom)
                    .offset(offset)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                if !isDragging {
                                    dragOrigin = offset
                                    isDragging = true
                                }
                                offset = clampedOffset(
                                    CGSize(
                                        width: dragOrigin.width + value.translation.width,
                                        height: dragOrigin.height + value.translation.height
                                    ),
                                    zoom: zoom,
                                    viewport: viewport
                                )
                            }
                            .onEnded { value in
                                offset = clampedOffset(
                                    CGSize(
                                        width: dragOrigin.width + value.translation.width,
                                        height: dragOrigin.height + value.translation.height
                                    ),
                                    zoom: zoom,
                                    viewport: viewport
                                )
                                isDragging = false
                            }
                    )
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { value in
                                zoom = min(max(committedZoom * value, 1), 4)
                                offset = clampedOffset(offset, zoom: zoom, viewport: viewport)
                            }
                            .onEnded { value in
                                committedZoom = min(max(committedZoom * value, 1), 4)
                                zoom = committedZoom
                                offset = clampedOffset(offset, zoom: zoom, viewport: viewport)
                            }
                    )

                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .stroke(.white.opacity(0.92), lineWidth: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(width: viewport.width, height: viewport.height)
            .clipped()
            .onAppear { viewportSize = viewport }
            .onChange(of: geometry.size) { _, newSize in
                viewportSize = newSize
                offset = clampedOffset(offset, zoom: zoom, viewport: newSize)
            }
        }
        .aspectRatio(CoupleCoverImageLayout.aspectRatio, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(UsTwoTheme.divider, lineWidth: 1)
        }
        .accessibilityLabel("Khung căn ảnh bìa")
    }

    private var zoomBinding: Binding<Double> {
        Binding(
            get: { Double(zoom) },
            set: { value in
                zoom = CGFloat(value)
                committedZoom = zoom
                offset = clampedOffset(offset, zoom: zoom, viewport: viewportSize)
            }
        )
    }

    private func fittedImageSize(in viewport: CGSize) -> CGSize {
        guard viewport.width > 0, viewport.height > 0, image.size.width > 0, image.size.height > 0 else { return .zero }
        let fitScale = max(viewport.width / image.size.width, viewport.height / image.size.height)
        return CGSize(width: image.size.width * fitScale, height: image.size.height * fitScale)
    }

    private func clampedOffset(_ candidate: CGSize, zoom: CGFloat, viewport: CGSize) -> CGSize {
        guard viewport.width > 0, viewport.height > 0 else { return .zero }
        let fittedSize = fittedImageSize(in: viewport)
        let maxX = max((fittedSize.width * zoom - viewport.width) / 2, 0)
        let maxY = max((fittedSize.height * zoom - viewport.height) / 2, 0)
        return CGSize(
            width: min(max(candidate.width, -maxX), maxX),
            height: min(max(candidate.height, -maxY), maxY)
        )
    }

    private func renderedCropData() -> Data? {
        guard viewportSize.width > 0, viewportSize.height > 0 else { return nil }
        let fittedSize = fittedImageSize(in: viewportSize)
        let renderedWidth = fittedSize.width * zoom
        let renderedHeight = fittedSize.height * zoom
        let pointRect = CGRect(
            x: (viewportSize.width - renderedWidth) / 2 + offset.width,
            y: (viewportSize.height - renderedHeight) / 2 + offset.height,
            width: renderedWidth,
            height: renderedHeight
        )
        let outputSize = CoupleCoverImageLayout.outputSize
        let scaleX = outputSize.width / viewportSize.width
        let scaleY = outputSize.height / viewportSize.height
        let outputRect = CGRect(
            x: pointRect.minX * scaleX,
            y: pointRect.minY * scaleY,
            width: pointRect.width * scaleX,
            height: pointRect.height * scaleY
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: outputSize, format: format)
        let croppedImage = renderer.image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: outputSize))
            image.draw(in: outputRect)
        }
        return croppedImage.jpegData(compressionQuality: 0.9)
    }
}
