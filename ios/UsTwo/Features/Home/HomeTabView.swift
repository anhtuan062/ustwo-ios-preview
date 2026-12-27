import AVFoundation
import AVKit
import CoreLocation
import Photos
import PhotosUI
import SwiftUI
import UIKit

/// Tab 1: Hôm nay — Editorial Couple Daily Hub (V10)
/// Inspired by flagship couple apps (Been Together, Paired, SumOne, Cozy Couples) in UsTwo's warm paper palette:
/// - Real-time greeting, clock, date, and shared couple day counter.
/// - Hero Couple Card: couple cover / warm linen, love day counter + year/month/day breakdown + nearest countdown.
/// - Upcoming Calendar & Special Dates (real calendar events merged with anniversary & birthdays).
/// - Compact Latest Moment preview routing to Tab 3 (Khoảnh khắc / Locket).
public struct HomeTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase

    @ScaledMetric(relativeTo: .title2) private var homeDateFontSize: CGFloat = 25
    @ScaledMetric(relativeTo: .largeTitle) private var heroCounterFontSize: CGFloat = 42
    @ScaledMetric(relativeTo: .caption) private var heroCounterLabelFontSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption2) private var heroDurationFontSize: CGFloat = 10.5
    @ScaledMetric(relativeTo: .body) private var heroCoverHeight: CGFloat = 252
    @ScaledMetric(relativeTo: .body) private var heroCounterCardHeight: CGFloat = 170
    @ScaledMetric(relativeTo: .caption) private var heroWeatherTemperatureFontSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption2) private var heroWeatherDetailFontSize: CGFloat = 10.5
    @ScaledMetric(relativeTo: .body) private var heroClusterScale: CGFloat = 1
    @ScaledMetric(relativeTo: .title2) private var calendarTitleFontSize: CGFloat = 22
    @ScaledMetric(relativeTo: .caption) private var calendarDayFontSize: CGFloat = 16
    @ScaledMetric(relativeTo: .caption2) private var calendarWeekdayFontSize: CGFloat = 11
    @ScaledMetric(relativeTo: .body) private var calendarWeekScale: CGFloat = 1

    @State private var weatherService = HomeWeatherService()
    @State private var upcomingEvents: [CalendarEventItem] = []
    @State private var showCoupleEditSheet = false
    @State private var showQuickAddEventSheet = false
    @State private var quickAddDefaultsToAnniversary = false
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var isUpdatingCover = false
    @State private var coverError: String?
    @State private var homeToast: String?
    @State private var isLoadingDashboard = false
    @State private var calendarLoadError: String?
    @State private var isRefreshingOwnWeather = false
    @State private var isRefreshingPartnerWeather = false

    // Home calendar and sheet state
    @State private var displayedMonth: Date = Date()
    @State private var selectedCalendarDate: Date = Date()
    @State private var showHomeMonthPicker = false
    @State private var editingCalendarEvent: CalendarEventItem?
    @State private var pendingDeleteCalendarEvent: CalendarEventItem?
    @State private var selectedCalendarEvent: CalendarEventItem?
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
            .sheet(item: $selectedCalendarEvent, onDismiss: handleCalendarDetailDismissal) { event in
                HomeCalendarEventDetailSheet(
                    event: event,
                    timeZone: env.couple?.timezone ?? "Asia/Ho_Chi_Minh",
                    onEdit: {
                        pendingCalendarEventEdit = event
                        selectedCalendarEvent = nil
                    },
                    onDelete: {
                        pendingCalendarEventDelete = event
                        selectedCalendarEvent = nil
                    }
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
                #if !USTWO_PREVIEW
                await env.locationService.ensureDefaultSharingOnMapOpen()
                #endif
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
                Spacer(minLength: 8)
                Button {
                    UsTwoHaptics.light()
                    env.navigateToUs(.widgetAndNotify)
                } label: {
                    Image(systemName: "bell.badge")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(width: 44, height: 44)
                        .background(UsTwoTheme.surface, in: Circle())
                        .overlay(Circle().stroke(UsTwoTheme.divider, lineWidth: 1))
                        .contentShape(Circle())
                    }
                .buttonStyle(.plain)
                .accessibilityLabel("Mở cài đặt Widget và thông báo")
                .accessibilityHint("Chuyển đến cài đặt thông báo hiện có")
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
                .frame(maxWidth: .infinity)
                .frame(height: heroCoverHeight)
                .clipped()
                .overlay {
                    LinearGradient(
                        colors: [Color.black.opacity(0.10), Color.black.opacity(0.23), Color.black.opacity(0.48)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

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
                    .allowsHitTesting(false)

                HStack(alignment: .center, spacing: 5) {
                    homeCoverPortrait(
                        imageData: env.resolvedSelfAvatarData,
                        initials: String(env.selfDisplayLabel.prefix(1)),
                        accent: UsTwoTheme.accent,
                        accessibilityLabel: "Ảnh đại diện của bạn"
                    )
                    .rotationEffect(.degrees(-5))
                    .offset(y: 8)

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
                    .offset(y: 8)
                }
                .padding(.horizontal, 7)
                .frame(height: heroCoverHeight)

                PhotosPicker(selection: $coverPickerItem, matching: .images) {
                    Group {
                        if isUpdatingCover {
                            ProgressView().tint(UsTwoTheme.accent)
                        } else {
                            Image(systemName: "camera")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.82), lineWidth: 1))
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(10)
                .accessibilityLabel(isUpdatingCover ? "Đang cập nhật ảnh bìa" : "Đổi ảnh bìa chung")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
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

            HStack(spacing: 0) {
                homeWeatherColumn(
                    title: "Bạn",
                    weather: weatherService.current,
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
                    weather: weatherService.partnerCurrent,
                    isRefreshing: isRefreshingPartnerWeather,
                    placeholder: partnerWeatherPlaceholder
                )
            }
            .padding(.horizontal, 4)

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

            if let coverError {
                Text(coverError)
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.statusDanger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func homeCoverPortrait(imageData: Data?, initials: String, accent: Color, accessibilityLabel: String) -> some View {
        Group {
            if let imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    accent.opacity(0.15)
                    Text(initials.uppercased())
                        .font(.system(size: 26, weight: .medium, design: .serif))
                        .foregroundStyle(UsTwoTheme.accent)
                }
            }
        }
        .frame(width: 70, height: 91)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .padding(5)
        .background(Color(red: 0.99, green: 0.97, blue: 0.92))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(.white.opacity(0.94), lineWidth: 1))
        .shadow(color: .black.opacity(0.24), radius: 7, y: 4)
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
                    Text("\(weather.temperatureC)°C")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                }
                .foregroundStyle(UsTwoTheme.textPrimary)
                Text(weather.descriptionVi)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)
                if let place = weather.placeName?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
                    Text(place)
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(1)
                }
                Text("Cập nhật \(weatherFreshnessText(weather.fetchedAt))")
                    .font(.system(size: 9.5, weight: .regular))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .lineLimit(1)
            } else if isRefreshing {
                HStack(spacing: 7) {
                    ProgressView().tint(.white).scaleEffect(0.75)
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
        isRefreshingOwnWeather = true
        defer { isRefreshingOwnWeather = false }
        await weatherService.refreshIfNeeded(coordinate: coordinate, force: force)
    }

    private func refreshPartnerWeather(force: Bool) async {
        isRefreshingPartnerWeather = true
        defer { isRefreshingPartnerWeather = false }
        await weatherService.refreshPartnerIfNeeded(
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

    private func homeMonthGridDays(for month: Date) -> [Date?] {
        let cal = homeGregorianCal
        guard let interval = cal.dateInterval(of: .month, for: month),
              let dayRange = cal.range(of: .day, in: .month, for: month) else { return [] }
        let leadingBlanks = (cal.component(.weekday, from: interval.start) - cal.firstWeekday + 7) % 7
        let cellCount = ((leadingBlanks + dayRange.count + 6) / 7) * 7
        return (0..<cellCount).map { index in
            guard index >= leadingBlanks else { return nil }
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

    private var homeCalendarActivities: [CountdownItem] {
        let cal = homeGregorianCal
        let todayStart = cal.startOfDay(for: env.clock.now)
        var activities: [CountdownItem] = []

        for event in upcomingEvents {
            let displayDate: Date
            if event.eventKind == "anniversary" {
                guard let nextDate = nextAnnualOccurrence(of: event.startsAt, from: todayStart, cal: cal) else { continue }
                displayDate = nextDate
            } else {
                guard event.startsAt >= env.clock.now else { continue }
                displayDate = event.startsAt
            }

            let days = max(0, cal.dateComponents([.day], from: todayStart, to: cal.startOfDay(for: displayDate)).day ?? 0)
            let detail = event.eventKind == "anniversary" ? "Kỷ niệm hằng năm" : (event.placeName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
            activities.append(CountdownItem(
                id: "home-event-\(event.id.uuidString)",
                title: event.title,
                subtitle: detail,
                date: displayDate,
                daysRemaining: days,
                symbolName: event.eventKind == "anniversary" ? "heart.fill" : "calendar",
                isSpecial: event.eventKind == "anniversary",
                eventId: event.id
            ))
        }

        return Array(activities.sorted { $0.date < $1.date }.prefix(3))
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
            } else if let next = homeCalendarActivities.first {
                Button {
                    if let eventId = next.eventId,
                       let event = upcomingEvents.first(where: { $0.id == eventId }) {
                        selectedCalendarEvent = event
                    } else {
                        selectHomeCalendarDate(next.date)
                    }
                } label: {
                    homeUpcomingActivityCard(next)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(homeActivityStatusLabel(next)), \(next.title). Chạm để xem ngày này trong lịch hai đứa.")
            } else {
                Button {
                    selectHomeCalendarDate(env.clock.now)
                    quickAddDefaultsToAnniversary = false
                    showQuickAddEventSheet = true
                } label: {
                    homeEmptyTodayCard
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hôm nay chưa có hẹn. Thêm cuộc hẹn.")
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
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(UsTwoTheme.accent)
                        .frame(width: 5, height: 5)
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

                if !activity.isSpecial,
                   !activity.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Label(activity.subtitle, systemImage: "mappin")
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)
            homeUpcomingArtwork(symbol: homeActivityArtworkSymbol(activity), isEmpty: false)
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

    private var homeEmptyTodayCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("Hôm nay")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                }
                Text("Tối nay chưa có hẹn")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)
                Label("Thêm cuộc hẹn", systemImage: "plus")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(UsTwoTheme.accent)
            }

            Spacer(minLength: 4)
            homeUpcomingArtwork(symbol: "calendar", isEmpty: true)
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

    private func homeUpcomingArtwork(symbol: String, isEmpty: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(isEmpty ? UsTwoTheme.surface.opacity(colorScheme == .dark ? 0.45 : 0.72) : homeAgendaArtworkBackground)
            Image(systemName: symbol)
                .font(.system(size: symbol == "cup.and.saucer.fill" ? 29 : 25, weight: .regular))
                .symbolRenderingMode(.palette)
                .foregroundStyle(colorScheme == .dark ? Color(red: 0.94, green: 0.79, blue: 0.72) : Color(red: 0.62, green: 0.34, blue: 0.24))
            if symbol == "cup.and.saucer.fill" {
                Image(systemName: "sparkle")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(UsTwoTheme.accent.opacity(0.75))
                    .offset(x: 17, y: -16)
            }
        }
        .frame(width: 58, height: 58)
        .accessibilityHidden(true)
    }

    private var homeAgendaCardBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.20, green: 0.15, blue: 0.16)
            : Color(red: 0.96, green: 0.91, blue: 0.86)
    }

    private var homeAgendaCardBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.06) : Color(red: 0.75, green: 0.61, blue: 0.51).opacity(0.18)
    }

    private var homeAgendaArtworkBackground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.045)
            : Color(red: 1.0, green: 0.97, blue: 0.93).opacity(0.82)
    }

    private func homeActivityArtworkSymbol(_ activity: CountdownItem) -> String {
        if activity.isSpecial { return "heart.fill" }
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
        if activity.daysRemaining == 0 {
            return "Hôm nay · \(time)"
        }
        if activity.daysRemaining == 1 { return "Ngày mai · \(time)" }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = homeGregorianCal.timeZone
        formatter.dateFormat = "EEE, dd/MM · HH:mm"
        return formatter.string(from: activity.date)
    }

    private func selectHomeCalendarDate(_ date: Date) {
        UsTwoHaptics.light()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            selectedCalendarDate = date
            displayedMonth = date
        }
    }

    private var homeCalendarActivitiesCard: some View {
        let cal = homeGregorianCal
        let week = homeWeekDays(containing: selectedCalendarDate)
        let weekdays = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]
        let holidayTint = Color(red: 0.72, green: 0.43, blue: 0.08)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Lịch hai đứa")
                    .font(UsTwoTheme.editorialTitle(calendarTitleFontSize))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                Spacer(minLength: 8)
                Button {
                    UsTwoHaptics.light()
                    showHomeMonthPicker = true
                } label: {
                    HStack(spacing: 5) {
                        Text(homeMonthTitle(displayedMonth))
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chọn ngày trong tháng \(homeMonthTitle(displayedMonth))")
            }

            HStack(spacing: 5) {
                ForEach(Array(week.enumerated()), id: \.offset) { index, date in
                    let isSelected = cal.isDate(date, inSameDayAs: selectedCalendarDate)
                    let isToday = cal.isDate(date, inSameDayAs: env.clock.now)
                    let dayEvents = calendarEvents(on: date)
                    let hasSpecial = !specialMarkers(on: date).isEmpty
                        || dayEvents.contains { $0.eventKind == "anniversary" }
                    let hasRegularEvent = dayEvents.contains { $0.eventKind != "anniversary" }
                    let hasHoliday = !holidays(on: date).isEmpty

                    Button {
                        selectHomeCalendarDate(date)
                    } label: {
                        VStack(spacing: 2) {
                            Text(weekdays[index])
                                .font(.system(size: calendarWeekdayFontSize, weight: .medium))
                                .foregroundStyle(isSelected ? UsTwoTheme.onAccent : UsTwoTheme.textSecondary)
                            Text("\(cal.component(.day, from: date))")
                                .font(.system(size: calendarDayFontSize, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? UsTwoTheme.onAccent : (isToday ? UsTwoTheme.accent : UsTwoTheme.textPrimary))
                            HStack(spacing: 3) {
                                if hasSpecial {
                                    Circle()
                                        .fill(isSelected ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                                        .frame(width: 4, height: 4)
                                }
                                if hasRegularEvent {
                                    Circle()
                                        .fill(isSelected ? UsTwoTheme.onAccent : UsTwoTheme.sage)
                                        .frame(width: 4, height: 4)
                                }
                                if hasHoliday {
                                    Circle()
                                        .fill(isSelected ? UsTwoTheme.onAccent : holidayTint)
                                        .frame(width: 4, height: 4)
                                }
                            }
                            .frame(height: 5)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 58 * calendarWeekScale)
                        .background(isSelected ? UsTwoTheme.accent : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
                        .overlay {
                            if isToday && !isSelected {
                                RoundedRectangle(cornerRadius: 23, style: .continuous)
                                    .stroke(UsTwoTheme.accent.opacity(0.70), lineWidth: 1)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(homeCalendarDayAccessibilityLabel(date, isToday: isToday, isSelected: isSelected))
                    .accessibilityHint("Chọn ngày này để xem dấu mốc, ngày lễ và sự kiện bên dưới")
                    .frame(maxWidth: .infinity, minHeight: 58 * calendarWeekScale)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Bảy ngày trong tuần")


            homeSelectedDayDetails(holidayTint: holidayTint)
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
                    Text(lunarLabel(for: selectedCalendarDate))
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                Spacer(minLength: 4)
                Button {
                    UsTwoHaptics.light()
                    quickAddDefaultsToAnniversary = false
                    showQuickAddEventSheet = true
                } label: {
                    Label("Ghi chú", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 36)
                        .background(UsTwoTheme.accentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Thêm ghi chú cho \(homeSelectedDateTitle(selectedCalendarDate))")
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
                    }
                    .padding(.vertical, 3)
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
                        Button {
                            UsTwoHaptics.light()
                            quickAddDefaultsToAnniversary = false
                            showQuickAddEventSheet = true
                        } label: {
                            Text("Lên lịch")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(holidayTint)
                                .padding(.horizontal, 9)
                                .frame(minHeight: 32)
                                .background(Color(red: 0.96, green: 0.78, blue: 0.34).opacity(0.20), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Lên lịch vào ngày \(homeSelectedDateTitle(selectedCalendarDate))")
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
                    if let notes = event.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let place = event.placeName, !place.isEmpty {
                        Label(place, systemImage: "mappin")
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
        .contextMenu {
            Button {
                UsTwoHaptics.light()
                editingCalendarEvent = event
            } label: {
                Label("Chỉnh sửa", systemImage: "pencil")
            }

            Button(role: .destructive) {
                UsTwoHaptics.light()
                pendingDeleteCalendarEvent = event
            } label: {
                Label("Xóa", systemImage: "trash")
            }
        }
        .accessibilityLabel("\(event.title), \(isAnniversary ? "kỷ niệm hằng năm" : formatTimeHHmm(event.startsAt)). Mở chi tiết sự kiện.")
        .accessibilityHint("Nhấn giữ để chỉnh sửa hoặc xóa mục lịch này.")
        .accessibilityAction(named: Text("Chỉnh sửa")) {
            UsTwoHaptics.light()
            editingCalendarEvent = event
        }
        .accessibilityAction(named: Text("Xóa")) {
            UsTwoHaptics.light()
            pendingDeleteCalendarEvent = event
        }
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
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { displayedMonth = previous }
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
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { displayedMonth = next }
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .bold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Tháng sau")
                }
                .foregroundStyle(UsTwoTheme.accent)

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
                            let hasSpecial = !specialMarkers(on: date).isEmpty || dayEvents.contains { $0.eventKind == "anniversary" }
                            let hasRegular = dayEvents.contains { $0.eventKind != "anniversary" }
                            let hasHoliday = !holidays(on: date).isEmpty

                            Button {
                                UsTwoHaptics.light()
                                selectedCalendarDate = date
                                displayedMonth = date
                                showHomeMonthPicker = false
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(cal.component(.day, from: date))")
                                        .font(.system(size: 15, weight: isSelected ? .bold : .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(isSelected ? UsTwoTheme.onAccent : (isToday ? UsTwoTheme.accent : UsTwoTheme.textPrimary))
                                    HStack(spacing: 3) {
                                        if hasSpecial { Circle().fill(isSelected ? UsTwoTheme.onAccent : UsTwoTheme.accent).frame(width: 4, height: 4) }
                                        if hasRegular { Circle().fill(isSelected ? UsTwoTheme.onAccent : UsTwoTheme.sage).frame(width: 4, height: 4) }
                                        if hasHoliday { Circle().fill(isSelected ? UsTwoTheme.onAccent : holidayTint).frame(width: 4, height: 4) }
                                    }
                                    .frame(height: 5)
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

                HStack(spacing: 12) {
                    monthPickerLegendDot(color: UsTwoTheme.accent, title: "Ngày đặc biệt")
                    monthPickerLegendDot(color: UsTwoTheme.sage, title: "Hoạt động")
                    monthPickerLegendDot(color: holidayTint, title: "Ngày lễ")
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
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func monthPickerLegendDot(color: Color, title: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(title).foregroundStyle(UsTwoTheme.textSecondary)
        }
    }

    // MARK: - 5. Latest Locket Moment Shortcut Card (Routes to Tab 3 Khoảnh khắc)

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

    private func refreshDashboardData() async {
        guard let cid = env.couple?.id, !isLoadingDashboard else { return }
        isLoadingDashboard = true
        defer { isLoadingDashboard = false }

        async let eventsTask = env.gateway.fetchCalendarEvents(coupleId: cid)
        async let partnerLocTask: Void = env.locationService.refreshPartnerLocation()
        do {
            let fetchedEvents = try await eventsTask
            upcomingEvents = fetchedEvents.sorted { $0.startsAt < $1.startsAt }
            await env.notificationService.syncCalendarEventReminders(upcomingEvents)
            calendarLoadError = nil
        } catch {
            calendarLoadError = error.localizedDescription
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
        withAnimation(UsTwoTheme.quickAnimation) { homeToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if homeToast == msg {
                withAnimation(.easeOut(duration: 0.25)) { homeToast = nil }
            }
        }
    }

    private func deleteCalendarEvent(_ ev: CalendarEventItem) async {
        do {
            try await env.gateway.deleteCalendarEvent(id: ev.id)
            upcomingEvents.removeAll { $0.id == ev.id }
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
            upcomingEvents = backup
            withAnimation(UsTwoTheme.quickAnimation) {
                homeToast = "Chưa xóa được sự kiện: \(error.localizedDescription)"
            }
        }
    }

    private func handleCalendarDetailDismissal() {
        if let event = pendingCalendarEventEdit {
            pendingCalendarEventEdit = nil
            editingCalendarEvent = event
        }
        if let event = pendingCalendarEventDelete {
            pendingCalendarEventDelete = nil
            pendingDeleteCalendarEvent = event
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

    func leftConnectorPoint(in rect: CGRect, progress: CGFloat) -> CGPoint {
        point(on: leftCurve(in: rect), progress: progress)
    }

    func rightConnectorPoint(in rect: CGRect, progress: CGFloat) -> CGPoint {
        point(on: rightCurve(in: rect), progress: progress)
    }

    private func leftCurve(in rect: CGRect) -> (start: CGPoint, control1: CGPoint, control2: CGPoint, end: CGPoint) {
        (
            CGPoint(x: max(8, rect.width * 0.12), y: rect.height * 0.53),
            CGPoint(x: rect.width * 0.35, y: rect.height * 0.56),
            CGPoint(x: rect.width * 0.39, y: rect.height * 0.24),
            CGPoint(x: rect.width * 0.5 - 19, y: rect.height * 0.20)
        )
    }

    private func rightCurve(in rect: CGRect) -> (start: CGPoint, control1: CGPoint, control2: CGPoint, end: CGPoint) {
        (
            CGPoint(x: min(rect.width - 8, rect.width * 0.88), y: rect.height * 0.53),
            CGPoint(x: rect.width * 0.65, y: rect.height * 0.56),
            CGPoint(x: rect.width * 0.61, y: rect.height * 0.24),
            CGPoint(x: rect.width * 0.5 + 19, y: rect.height * 0.20)
        )
    }

    private func point(
        on curve: (start: CGPoint, control1: CGPoint, control2: CGPoint, end: CGPoint),
        progress: CGFloat
    ) -> CGPoint {
        let t = min(1, max(0, progress))
        let inverse = 1 - t
        let inverseSquared = inverse * inverse
        let tSquared = t * t
        let startWeight = inverseSquared * inverse
        let control1Weight = 3 * inverseSquared * t
        let control2Weight = 3 * inverse * tSquared
        let endWeight = tSquared * t
        return CGPoint(
            x: startWeight * curve.start.x
                + control1Weight * curve.control1.x
                + control2Weight * curve.control2.x
                + endWeight * curve.end.x,
            y: startWeight * curve.start.y
                + control1Weight * curve.control1.y
                + control2Weight * curve.control2.y
                + endWeight * curve.end.y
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
private struct HomeCalendarEventDetailSheet: View {
    @Environment(\.dismiss) private var dismiss

    let event: CalendarEventItem
    let timeZone: String
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var isAnniversary: Bool { event.eventKind == "anniversary" }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = TimeZone(identifier: timeZone) ?? .current
        formatter.dateFormat = "EEEE, d MMMM yyyy"
        return formatter.string(from: event.startsAt)
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.timeZone = TimeZone(identifier: timeZone) ?? .current
        formatter.dateFormat = "HH:mm"
        let start = formatter.string(from: event.startsAt)
        guard !isAnniversary, event.endsAt > event.startsAt else { return isAnniversary ? "Lặp lại hằng năm" : start }
        return "\(start) – \(formatter.string(from: event.endsAt))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 8) {
                        Image(systemName: isAnniversary ? "heart.fill" : "calendar")
                            .foregroundStyle(UsTwoTheme.accent)
                        Text(isAnniversary ? "Ngày kỷ niệm" : "Lịch hai đứa")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                    }

                    Text(event.title)
                        .font(UsTwoTheme.editorialTitle(28))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)

                    VStack(alignment: .leading, spacing: 12) {
                        Label(dateText, systemImage: "calendar")
                        Label(timeText, systemImage: "clock")
                        if let place = event.placeName?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty {
                            Label(place, systemImage: "mappin.and.ellipse")
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .font(.body)
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(UsTwoTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    if let notes = event.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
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
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(UsTwoTheme.background)
            .navigationTitle("Chi tiết sự kiện")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom) {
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
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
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
    @State private var draftEventID = UUID()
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
                    draftEventID = UUID()
                    isAnniversary = defaultIsAnniversary
                    startsAt = initialDate
                }
            }
            .environment(\.calendar, eventCalendar)
            .environment(\.timeZone, eventCalendar.timeZone)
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
        let oldDuration = editingEvent.map { $0.endsAt.timeIntervalSince($0.startsAt) } ?? 3600
        let duration = oldDuration > 0 ? oldDuration : 3600
        let ev = CalendarEventItem(
            id: editingEvent?.id ?? draftEventID,
            title: trimmedTitle,
            notes: note.isEmpty ? nil : note,
            placeName: place.isEmpty ? nil : place,
            startsAt: startsAt,
            endsAt: startsAt.addingTimeInterval(duration),
            eventKind: isAnniversary
                ? "anniversary"
                : (editingEvent?.eventKind == "anniversary" ? "date" : (editingEvent?.eventKind ?? "date")),
            rsvpStatus: editingEvent?.rsvpStatus ?? "accepted",
            timeZoneIdentifier: editingEvent?.timeZoneIdentifier ?? env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        )
        do {
            if editingEvent == nil {
                try await env.gateway.addCalendarEvent(coupleId: cid, event: ev)
            } else {
                try await env.gateway.updateCalendarEvent(coupleId: cid, event: ev)
            }
            let reminderScheduled = await env.notificationService.scheduleCalendarEventReminder(event: ev)
            onCreated(ev, reminderScheduled)
            UsTwoHaptics.success()
            dismiss()
        } catch {
            errorMessage = "Chưa lưu được sự kiện: \(error.localizedDescription)"
        }
    }

    private var eventCalendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: editingEvent?.timeZoneIdentifier ?? env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        value.locale = Locale(identifier: "vi_VN")
        value.firstWeekday = 2
        return value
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
                Section {
                    if let cover = env.resolvedCoupleCoverData.flatMap(UIImage.init(data:)) {
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 112)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .accessibilityLabel("Ảnh bìa chung")
                    }

                    HStack(spacing: 12) {
                        AvatarBadgeView(
                            initials: String(env.selfDisplayLabel.prefix(1)),
                            imageData: env.resolvedSelfAvatarData,
                            size: 44,
                            accent: UsTwoTheme.accent,
                            borderColor: UsTwoTheme.background,
                            borderWidth: 2
                        )
                        Image(systemName: "heart.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 44,
                            accent: UsTwoTheme.sage,
                            borderColor: UsTwoTheme.background,
                            borderWidth: 2
                        )
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Hai thành viên")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Text("Ảnh cá nhân chỉnh trong Hồ sơ")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                } header: {
                    Text("Thông tin hai đứa")
                } footer: {
                    Text("Ảnh đại diện chỉ người sở hữu mới có thể thay đổi.")
                }

                Section("Tên cặp đôi") {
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
            .navigationTitle("Thông tin hai đứa")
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
