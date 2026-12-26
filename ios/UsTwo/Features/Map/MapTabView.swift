import CoreLocation
import MapKit
import SwiftUI

/// Tab 2: Bản đồ — Editorial M04 Map (U06–U09 / B03)
/// - Single canonical LocationPrivacyService freshness/consent/accuracy gate for pin, distance & directions.
/// - Flat floating top status pill with immediate one-tap "Dừng" button.
/// - Collapsible bottom sheet (real toggle button, zero fake drag handle), approximate radius circle, recenter & saved places shortcut.
public struct MapTabView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var showModeSheet = false
    @State private var showSavedPlaces = false
    @State private var isBottomCardCollapsed = false
    @State private var selectedPrecision: LocationPrecision = .approximate
    @State private var modeSheetError: String?
    @State private var isUpdatingMode = false

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                mapCanvas

                // Top floating status pill + offline/error banners (M04)
                VStack(spacing: 8) {
                    topStatusPill

                    if env.locationService.pendingOfflineStopSync {
                        inlineMapBanner(
                            icon: "wifi.slash",
                            text: "Đã dừng trên máy — sẽ đồng bộ thu hồi khi có mạng.",
                            tint: UsTwoTheme.statusWarning
                        )
                    }

                    if let fetchErr = env.locationService.partnerFetchError {
                        inlineMapBanner(
                            icon: "exclamationmark.circle",
                            text: fetchErr,
                            tint: UsTwoTheme.textSecondary
                        )
                    }
                }
                .padding(.horizontal, 16)
                #if USTWO_PREVIEW
                .padding(.top, env.hidePreviewChromeForCapture ? 10 : 46)
                #else
                .padding(.top, 10)
                #endif

                // Trailing compact map tools (recenter, saved places, refresh)
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            mapUtilityButton(icon: "scope", label: "Căn giữa hai người") {
                                recenterOnVisiblePins()
                            }
                            mapUtilityButton(icon: "mappin.and.ellipse", label: "Địa điểm quen thuộc") {
                                showSavedPlaces = true
                            }
                            mapUtilityButton(icon: "arrow.clockwise", label: "Làm mới vị trí") {
                                Task { await env.locationService.refreshPartnerLocation() }
                            }
                        }
                        .padding(.trailing, 14)
                        .padding(.bottom, 12)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomPartnerCard
            }
            .sheet(isPresented: $showModeSheet) {
                locationModeControlSheet
            }
            .sheet(isPresented: $showSavedPlaces) {
                NavigationStack {
                    SavedPlacesView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Đóng") { showSavedPlaces = false }
                            }
                        }
                }
            }
            .task {
                env.locationService.checkLiveExpiryIfNeeded()
                await env.locationService.refreshPartnerLocation()
                recenterOnVisiblePins()
            }
        }
    }

    // MARK: - Map Canvas

    private var mapCanvas: some View {
        let now = env.clock.now
        let partner = env.locationService.partnerLocation
        let showPartnerPin = LocationPrivacyService.isPartnerFixAuthorized(partner, now: now)
        let ownName = env.selfDisplayLabel
        let partnerName = env.partnerDisplayLabel

        return Map(position: $cameraPosition) {
            if let own = env.locationService.lastOwnFix {
                Annotation("", coordinate: own.coordinate, anchor: .bottom) {
                    editorialMapPin(
                        initials: String(ownName.prefix(1)),
                        label: ownName,
                        accent: UsTwoTheme.accent
                    )
                }
            }

            if showPartnerPin, let p = partner, let lat = p.latitude, let lng = p.longitude {
                let coord = CLLocationCoordinate2D(latitude: lat, longitude: lng)
                if p.precisionLevel == .approximate {
                    MapCircle(center: coord, radius: max(320, p.accuracyMeters ?? 400))
                        .foregroundStyle(UsTwoTheme.accent.opacity(0.08))
                        .stroke(UsTwoTheme.accent.opacity(0.35), lineWidth: 1)
                }
                Annotation("", coordinate: coord, anchor: .bottom) {
                    editorialMapPin(
                        initials: String(partnerName.prefix(1)),
                        label: p.placeLabel ?? partnerName,
                        accent: UsTwoTheme.peach
                    )
                }
            }
        }
        .mapStyle(.standard(elevation: .flat))
        .ignoresSafeArea(edges: .top)
    }

    private func editorialMapPin(initials: String, label: String, accent: Color) -> some View {
        VStack(spacing: 4) {
            AvatarBadgeView(initials: initials, size: 36, accent: accent)
                .overlay(Circle().stroke(UsTwoTheme.surface, lineWidth: 2))
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(UsTwoTheme.surface.opacity(0.95))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
        }
    }

    // MARK: - Top Floating Status Pill (M04)

    private var topStatusPill: some View {
        let isSharing = env.locationService.sharingMode != .private
        return HStack(spacing: 10) {
            Circle()
                .fill(isSharing ? UsTwoTheme.sage : UsTwoTheme.textSecondary.opacity(0.5))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)

            Text(topPillStatusText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 6)

            if isSharing {
                Button {
                    UsTwoHaptics.medium()
                    Task { await env.locationService.stopSharingImmediately(revertToPrevious: false) }
                } label: {
                    Text("Dừng")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 34)
                }
                .accessibilityLabel("Dừng chia sẻ vị trí ngay")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(UsTwoTheme.surface.opacity(0.96))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
    }

    private var topPillStatusText: String {
        switch env.locationService.sharingMode {
        case .private:
            return "Không chia sẻ vị trí"
        case .smart:
            return "Đang chia sẻ · Thông minh"
        case .batterySaver:
            return "Đang chia sẻ · Tiết kiệm pin"
        case .live:
            if let exp = env.locationService.liveExpiresAt {
                let mins = max(1, Int(ceil(exp.timeIntervalSince(env.clock.now) / 60)))
                return "Đang chia sẻ · \(mins) phút"
            }
            return "Đang chia sẻ trực tiếp"
        }
    }

    private func inlineMapBanner(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.caption)
                .foregroundStyle(UsTwoTheme.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(UsTwoTheme.surface.opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
    }

    private func mapUtilityButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            UsTwoHaptics.light()
            action()
        } label: {
            Image(systemName: icon)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                .background(UsTwoTheme.surface.opacity(0.95))
                .clipShape(Circle())
                .overlay(Circle().stroke(UsTwoTheme.divider, lineWidth: 1))
        }
        .buttonStyle(UsTwoTactileButtonStyle())
        .accessibilityLabel(label)
    }

    // MARK: - Bottom Sheet Card (M04)

    private var bottomPartnerCard: some View {
        let now = env.clock.now
        let partner = env.locationService.partnerLocation
        let partnerName = env.partnerDisplayLabel
        let hasAuthorizedFix = LocationPrivacyService.isPartnerFixAuthorized(partner, now: now)
        let isFresh = LocationPrivacyService.isPartnerFixFresh(partner, now: now)
        let canDirect = LocationPrivacyService.canOpenDirectDirections(partner: partner, now: now)
        let safeDist = LocationPrivacyService.safeDistanceMeters(
            ownLocation: env.locationService.lastOwnFix,
            partner: partner,
            now: now
        )

        return VStack(alignment: .leading, spacing: 0) {
            if env.locationService.authorizationStatus == .denied || env.locationService.authorizationStatus == .restricted {
                HStack(spacing: 10) {
                    Image(systemName: "location.slash")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.statusWarning)
                    Text("Chưa bật quyền Vị trí. Chat vẫn hoạt động bình thường.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Spacer()
                    Button("Cài đặt") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                Divider().overlay(UsTwoTheme.divider)
            }

            // Partner summary row + real collapse/expand button
            HStack(spacing: 12) {
                AvatarBadgeView(initials: String(partnerName.prefix(1)), size: 42, accent: UsTwoTheme.peach)

                VStack(alignment: .leading, spacing: 3) {
                    Text(partnerName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    Text(partnerSubtitle(partner: partner, authorized: hasAuthorizedFix, fresh: isFresh, now: now))
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                if let dist = safeDist {
                    Text(formatVietnameseDistance(dist))
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }

                Button {
                    withAnimation(UsTwoTheme.quickAnimation) {
                        isBottomCardCollapsed.toggle()
                    }
                } label: {
                    Image(systemName: isBottomCardCollapsed ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .frame(width: 34, height: 34)
                }
                .accessibilityLabel(isBottomCardCollapsed ? "Mở rộng thẻ vị trí" : "Thu gọn thẻ vị trí")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            if !isBottomCardCollapsed {
                Divider().overlay(UsTwoTheme.divider)

                // Exact M04 two-action footer: Chỉ đường | Chia sẻ vị trí
                HStack(spacing: 0) {
                    Button {
                        guard canDirect, let p = partner, let lat = p.latitude, let lng = p.longitude else { return }
                        UsTwoHaptics.light()
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)))
                        item.name = p.placeLabel ?? partnerName
                        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.triangle.turn.up.right.diamond")
                                .font(.subheadline)
                            Text("Chỉ đường")
                                .font(.subheadline.weight(.medium))
                        }
                        .foregroundStyle(canDirect ? UsTwoTheme.textPrimary : UsTwoTheme.textSecondary.opacity(0.45))
                        .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                    }
                    .disabled(!canDirect)
                    .accessibilityHint(canDirect ? "Mở Apple Maps đến vị trí của \(partnerName)" : "Cần vị trí mới và chính xác để chỉ đường")

                    Rectangle()
                        .fill(UsTwoTheme.divider)
                        .frame(width: 1, height: 22)

                    Button {
                        UsTwoHaptics.light()
                        selectedPrecision = env.locationService.precision
                        modeSheetError = nil
                        showModeSheet = true
                    } label: {
                        Text("Chia sẻ vị trí")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .background(UsTwoTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerLG, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UsTwoTheme.cornerLG, style: .continuous)
                .stroke(UsTwoTheme.divider, lineWidth: 1)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func partnerSubtitle(partner: PartnerLocationDTO?, authorized: Bool, fresh: Bool, now: Date) -> String {
        guard authorized, let p = partner else {
            return "Chưa chia sẻ vị trí"
        }
        let place = p.placeLabel ?? (p.precisionLevel == .approximate ? "Khu vực gần đúng" : "Vị trí hiện tại")
        guard let measured = p.measuredAt else { return place }
        if !fresh {
            return "\(place) · cập nhật lúc \(measured.formatted(date: .omitted, time: .shortened))"
        }
        let mins = Int(max(0, now.timeIntervalSince(measured) / 60))
        if mins < 1 {
            return "\(place) · vừa xong"
        }
        return "\(place) · \(mins) phút trước"
    }

    private func formatVietnameseDistance(_ meters: Double) -> String {
        if meters < 1000 {
            return "\(Int(meters.rounded())) m"
        }
        let km = String(format: "%.1f", meters / 1000.0).replacingOccurrences(of: ".", with: ",")
        return "\(km) km"
    }

    private func recenterOnVisiblePins() {
        var coords: [CLLocationCoordinate2D] = []
        if let own = env.locationService.lastOwnFix {
            coords.append(own.coordinate)
        }
        if let p = env.locationService.partnerLocation,
           LocationPrivacyService.isPartnerFixAuthorized(p, now: env.clock.now),
           let lat = p.latitude, let lng = p.longitude {
            coords.append(CLLocationCoordinate2D(latitude: lat, longitude: lng))
        }
        guard !coords.isEmpty else {
            cameraPosition = .automatic
            return
        }
        if coords.count == 1 {
            cameraPosition = .region(MKCoordinateRegion(
                center: coords[0],
                span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)
            ))
            return
        }
        let minLat = coords.map(\.latitude).min()!
        let maxLat = coords.map(\.latitude).max()!
        let minLng = coords.map(\.longitude).min()!
        let maxLng = coords.map(\.longitude).max()!
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.012, (maxLat - minLat) * 1.8),
            longitudeDelta: max(0.012, (maxLng - minLng) * 1.8)
        )
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }

    // MARK: - Server-Confirmed Sharing Mode Sheet (U08 / B03)

    private var locationModeControlSheet: some View {
        NavigationStack {
            Form {
                if let modeSheetError {
                    Section {
                        Text(modeSheetError)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }

                Section("Độ chính xác") {
                    Picker("Độ chính xác", selection: $selectedPrecision) {
                        ForEach(LocationPrecision.allCases, id: \.self) { p in
                            Text(p.titleVi).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(selectedPrecision == .approximate
                         ? "Làm tròn khu vực (~500m), không gửi địa chỉ chính xác."
                         : "Gửi tọa độ GPS hiện tại để \(env.partnerDisplayLabel) có thể chỉ đường.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }

                Section(
                    header: Text("Chia sẻ trực tiếp (tự tắt khi hết giờ)"),
                    footer: Text("Chỉ mình bạn có thể bật hoặc tắt. Khi hết giờ, ứng dụng tự quay về chế độ trước đó.")
                ) {
                    HStack(spacing: 10) {
                        ForEach([15, 30, 60], id: \.self) { mins in
                            Button("\(mins) phút") {
                                Task { await applyLiveMode(minutes: mins) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(UsTwoTheme.accent)
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .disabled(isUpdatingMode)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                        }
                    }

                    if env.locationService.sharingMode == .live {
                        Button("Dừng trực tiếp sớm", role: .destructive) {
                            Task {
                                await env.locationService.stopSharingImmediately(revertToPrevious: true)
                                showModeSheet = false
                            }
                        }
                    }
                }

                Section(
                    header: Text("Chia sẻ liên tục"),
                    footer: Text("Chế độ Thông minh và Tiết kiệm pin duy trì đến khi bạn tự tắt.")
                ) {
                    ForEach([LocationSharingMode.private, .smart, .batterySaver]) { mode in
                        Button {
                            Task { await applyStandardMode(mode) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(mode.titleVi)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    Text(mode == .private ? "Không gửi vị trí" : "\(mode.subtitleVi) · Đến khi mình tắt")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                Spacer()
                                if isUpdatingMode {
                                    ProgressView()
                                } else if env.locationService.sharingMode == mode {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.accent)
                                }
                            }
                        }
                        .disabled(isUpdatingMode)
                    }
                }
            }
            .navigationTitle("Chia sẻ vị trí")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { showModeSheet = false }
                }
            }
        }
    }

    private func applyStandardMode(_ mode: LocationSharingMode) async {
        isUpdatingMode = true
        modeSheetError = nil
        defer { isUpdatingMode = false }

        if mode != .private && env.locationService.authorizationStatus == .notDetermined {
            env.locationService.requestWhenInUsePermission()
        }
        do {
            try await env.locationService.setMode(mode, precision: selectedPrecision)
            UsTwoHaptics.success()
            showModeSheet = false
        } catch {
            modeSheetError = "Chưa cập nhật được lên máy chủ: \(error.localizedDescription). Chế độ cũ vẫn giữ nguyên."
        }
    }

    private func applyLiveMode(minutes: Int) async {
        isUpdatingMode = true
        modeSheetError = nil
        defer { isUpdatingMode = false }

        if env.locationService.authorizationStatus == .notDetermined {
            env.locationService.requestWhenInUsePermission()
        }
        do {
            try await env.locationService.startLive(durationMinutes: minutes, precision: selectedPrecision)
            UsTwoHaptics.success()
            showModeSheet = false
        } catch {
            modeSheetError = "Chưa bật được chia sẻ trực tiếp: \(error.localizedDescription)."
        }
    }
}
