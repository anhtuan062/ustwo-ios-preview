import CoreLocation
import MapKit
import SwiftUI

/// Tab 2: Bản đồ — UsTwo V6 (mockups/02-Ban-do.png & Section 5.1, U06–U10, V6-10)
/// - Full-bleed flat MapKit extending to top edge.
/// - Clean floating white top pill: location arrow + "Đang chia sẻ · Còn 12 phút" | "Dừng" (#8B1125).
/// - Circular photo avatar pins with white border, downward tip, soft burgundy halo, "Bạn" & partner labels.
/// - Trailing circular recenter button + two-detent bottom sheet with real working handle,
///   partner photo avatar, serif name, place + freshness + distance, and side-by-side solid "Chỉ đường" & blush "Chia sẻ vị trí".
public struct MapTabView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasCenteredInitially = false
    @State private var recenterToken = 0
    @State private var showModeSheet = false
    @State private var showSavedPlaces = false
    @State private var isBottomCardCollapsed = false
    @State private var selectedPrecision: LocationPrecision = .precise
    @State private var modeSheetError: String?
    @State private var isUpdatingMode = false

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                mapCanvas

                // Top floating status pill + offline/error banners (02-Ban-do.png)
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
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.circle")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Text(fetchErr)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Spacer()
                            Button("Thử lại") {
                                Task { await env.locationService.refreshPartnerLocation() }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(UsTwoTheme.surface.opacity(0.96))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                    }
                }
                .padding(.horizontal, 14)
                #if USTWO_PREVIEW
                .padding(.top, env.hidePreviewChromeForCapture ? 8 : 44)
                #else
                .padding(.top, 8)
                #endif

                // Trailing compact map tools (recenter matches 02-Ban-do.png; saved places & refresh cleanly accessible)
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            mapUtilityButton(icon: "mappin.and.ellipse", label: "Địa điểm quen thuộc") {
                                showSavedPlaces = true
                            }
                            mapUtilityButton(icon: "scope", label: "Căn giữa hai người") {
                                recenterOnVisiblePins()
                            }
                        }
                        .padding(.trailing, 14)
                        .padding(.bottom, 14)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomPartnerSheet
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
            .onAppear {
                #if !USTWO_PREVIEW
                if env.locationService.authorizationStatus == .notDetermined {
                    env.locationService.requestWhenInUsePermission()
                }
                #endif
                recenterOnVisiblePins()
            }
            .onChange(of: env.locationService.lastOwnFix) { oldFix, newFix in
                if oldFix == nil && newFix != nil {
                    recenterOnVisiblePins()
                }
            }
            .task(id: env.selectedTab) {
                guard env.selectedTab == .map else { return }
                env.locationService.checkLiveExpiryIfNeeded()
                await seedPreviewOwnFixIfNeeded()
                #if !USTWO_PREVIEW
                await env.locationService.ensureDefaultSharingOnMapOpen()
                #endif
                await env.locationService.refreshPartnerLocation()
                recenterOnVisiblePins()
                hasCenteredInitially = true
            }
        }
    }

    private func seedPreviewOwnFixIfNeeded() async {
        #if USTWO_PREVIEW
        if let gw = env.gateway as? PreviewBackendGateway {
            let role = await gw.store.activeRole
            if let own = await gw.store.locationByRole[role] {
                let loc = CLLocation(
                    coordinate: CLLocationCoordinate2D(latitude: own.lat, longitude: own.lng),
                    altitude: 0,
                    horizontalAccuracy: own.acc,
                    verticalAccuracy: own.acc,
                    timestamp: own.measuredAt
                )
                env.locationService.seedPreviewOwnFix(
                    location: loc,
                    liveExpiresAt: own.mode == .live ? own.liveExp : nil
                )
            }
        }
        #endif
    }

    // MARK: - Map Canvas (Google Maps / OSM Vietnam with Quần đảo Hoàng Sa & Trường Sa)

    @ViewBuilder
    private var mapCanvas: some View {
        let now = env.clock.now
        let partner = env.locationService.partnerLocation
        let showPartnerPin = LocationPrivacyService.isPartnerFixAuthorized(partner, now: now)
        let ownName = env.selfDisplayLabel
        let partnerName = env.partnerDisplayLabel

        #if USTWO_PREVIEW
        Map(position: $cameraPosition) {
            Annotation("Quần đảo Hoàng Sa (Việt Nam)", coordinate: CLLocationCoordinate2D(latitude: 16.5333, longitude: 111.6167)) {
                vietnamIslandTag("Quần đảo Hoàng Sa (Việt Nam)")
            }
            Annotation("Quần đảo Trường Sa (Việt Nam)", coordinate: CLLocationCoordinate2D(latitude: 10.7233, longitude: 115.8265)) {
                vietnamIslandTag("Quần đảo Trường Sa (Việt Nam)")
            }
            if let own = env.locationService.lastOwnFix {
                Annotation("", coordinate: own.coordinate, anchor: .bottom) {
                    v6AvatarMapPin(
                        initials: String(ownName.prefix(1)),
                        imageData: env.resolvedSelfAvatarData,
                        label: "Bạn"
                    )
                }
            }

            if showPartnerPin, let p = partner, let lat = p.latitude, let lng = p.longitude {
                let coord = CLLocationCoordinate2D(latitude: lat, longitude: lng)
                if p.precisionLevel == .approximate {
                    MapCircle(center: coord, radius: max(320, p.accuracyMeters ?? 400))
                        .foregroundStyle(UsTwoTheme.accent.opacity(0.08))
                        .stroke(UsTwoTheme.accent.opacity(0.32), lineWidth: 1)
                }
                Annotation("", coordinate: coord, anchor: .bottom) {
                    v6AvatarMapPin(
                        initials: String(partnerName.prefix(1)),
                        imageData: env.resolvedPartnerAvatarData,
                        label: partnerName
                    )
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
        .ignoresSafeArea(edges: .top)
        #else
        let ownPin: VietnamWebMapView.PinPayload? = env.locationService.lastOwnFix.map {
            VietnamWebMapView.PinPayload(
                lat: $0.coordinate.latitude,
                lng: $0.coordinate.longitude,
                label: "Bạn",
                initials: String(ownName.prefix(1)),
                avatarBase64: env.resolvedSelfAvatarData?.base64EncodedString(),
                accuracyRadiusMeters: nil
            )
        }
        let partnerPin: VietnamWebMapView.PinPayload? = {
            guard showPartnerPin, let p = partner, let lat = p.latitude, let lng = p.longitude else { return nil }
            return VietnamWebMapView.PinPayload(
                lat: lat,
                lng: lng,
                label: partnerName,
                initials: String(partnerName.prefix(1)),
                avatarBase64: env.resolvedPartnerAvatarData?.base64EncodedString(),
                accuracyRadiusMeters: p.precisionLevel == .approximate ? max(320, p.accuracyMeters ?? 400) : nil
            )
        }()

        VietnamWebMapView(
            googleMapsApiKey: env.googleMapsApiKey,
            ownPin: ownPin,
            partnerPin: partnerPin,
            recenterToken: recenterToken
        )
        .ignoresSafeArea(edges: .top)
        #endif
    }

    private func vietnamIslandTag(_ title: String) -> some View {
        Text(title)
            .font(.caption2.weight(.bold))
            .foregroundStyle(UsTwoTheme.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(UsTwoTheme.surface.opacity(0.95))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(UsTwoTheme.accent.opacity(0.35), lineWidth: 1))
    }

    /// V6 Circular photo avatar pin with white ring, pointer tip, soft burgundy halo & pill label (02-Ban-do.png)
    private func v6AvatarMapPin(initials: String, imageData: Data?, label: String) -> some View {
        VStack(spacing: 2) {
            ZStack(alignment: .bottom) {
                // Soft burgundy accuracy halo
                Circle()
                    .fill(UsTwoTheme.accent.opacity(0.18))
                    .frame(width: 66, height: 66)
                    .offset(y: 12)

                VStack(spacing: -2) {
                    AvatarBadgeView(
                        initials: initials,
                        imageData: imageData,
                        size: 50,
                        accent: UsTwoTheme.accent,
                        borderColor: .white,
                        borderWidth: 3
                    )
                    .shadow(color: Color.black.opacity(0.14), radius: 5, y: 2)

                    MapPinTipTriangle()
                        .fill(.white)
                        .frame(width: 14, height: 8)
                }
            }

            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(UsTwoTheme.surface.opacity(0.96))
                .clipShape(Capsule())
                .shadow(color: Color.black.opacity(0.08), radius: 3, y: 1)
        }
    }

    // MARK: - Top Floating Status Pill (02-Ban-do.png)

    private var topStatusPill: some View {
        let auth = env.locationService.authorizationStatus
        let needsPermission = (auth == .notDetermined || auth == .denied || auth == .restricted)
        let isSharing = env.locationService.sharingMode != .private && !needsPermission
        return HStack(spacing: 10) {
            Image(systemName: isSharing ? "location.fill" : "location")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isSharing ? UsTwoTheme.accent : UsTwoTheme.textSecondary)
                .accessibilityHidden(true)

            Text(needsPermission ? "Cần quyền vị trí để chia sẻ" : topPillStatusText)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 6)

            if needsPermission {
                Rectangle()
                    .fill(UsTwoTheme.divider)
                    .frame(width: 1, height: 20)

                Button {
                    UsTwoHaptics.medium()
                    if auth == .notDetermined {
                        env.locationService.requestWhenInUsePermission()
                    } else if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Cho phép")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 34)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(UsTwoTheme.surface.opacity(0.97))
        .clipShape(Capsule())
        .shadow(color: Color.black.opacity(0.08), radius: 10, y: 3)
        .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 0.7))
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
                return "Đang chia sẻ · Còn \(mins) phút"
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
        .background(UsTwoTheme.surface.opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
    }

    private func mapUtilityButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            UsTwoHaptics.light()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                .background(UsTwoTheme.surface.opacity(0.97))
                .clipShape(Circle())
                .shadow(color: Color.black.opacity(0.10), radius: 8, y: 2)
                .overlay(Circle().stroke(UsTwoTheme.divider, lineWidth: 0.6))
        }
        .buttonStyle(UsTwoTactileButtonStyle())
        .accessibilityLabel(label)
    }

    // MARK: - V6 Two-Detent Bottom Partner Sheet (02-Ban-do.png)

    private var bottomPartnerSheet: some View {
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
            // Working grabber handle (taps & vertical drag toggle expanded/collapsed detent!)
            Button {
                withAnimation(UsTwoTheme.quickAnimation) {
                    isBottomCardCollapsed.toggle()
                }
            } label: {
                HStack {
                    Spacer()
                    Capsule()
                        .fill(UsTwoTheme.textSecondary.opacity(0.32))
                        .frame(width: 36, height: 4)
                    Spacer()
                }
                .padding(.top, 10)
                .padding(.bottom, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isBottomCardCollapsed ? "Mở rộng bảng vị trí" : "Thu gọn bảng vị trí")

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
                .padding(.bottom, 8)
            }

            // Partner identity & place/freshness/distance
            HStack(alignment: .center, spacing: 14) {
                AvatarBadgeView(
                    initials: String(partnerName.prefix(1)),
                    imageData: env.resolvedPartnerAvatarData,
                    size: 56,
                    accent: UsTwoTheme.accent,
                    borderColor: UsTwoTheme.divider,
                    borderWidth: 1
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(partnerName)
                        .font(UsTwoTheme.editorialTitle(23))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1)

                    Text(partnerPlaceLine(partner: partner, authorized: hasAuthorizedFix))
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(1)

                    if let metaLine = partnerFreshnessAndDistance(partner: partner, authorized: hasAuthorizedFix, fresh: isFresh, dist: safeDist, now: now) {
                        Text(metaLine)
                            .font(.system(size: 13.5, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, isBottomCardCollapsed ? 14 : 16)

            if !isBottomCardCollapsed {
                let auth = env.locationService.authorizationStatus
                let needsPermission = (auth == .notDetermined || auth == .denied || auth == .restricted)

                HStack(spacing: 10) {
                    if needsPermission {
                        Button {
                            UsTwoHaptics.medium()
                            if auth == .notDetermined {
                                env.locationService.requestWhenInUsePermission()
                            } else if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "location.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                Text(auth == .notDetermined ? "Cho phép truy cập vị trí" : "Bật quyền vị trí trong Cài đặt")
                                    .font(.system(size: 15.5, weight: .semibold))
                            }
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(UsTwoTheme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(UsTwoTactileButtonStyle())
                    } else {
                        Button {
                            guard canDirect, let p = partner, let lat = p.latitude, let lng = p.longitude else { return }
                            UsTwoHaptics.light()
                            openDirectionsInGoogleMaps(lat: lat, lng: lng)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.turn.up.right")
                                    .font(.system(size: 15, weight: .semibold))
                                Text("Chỉ đường (Google Maps)")
                                    .font(.system(size: 15.5, weight: .semibold))
                            }
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(canDirect ? UsTwoTheme.accent : UsTwoTheme.textSecondary.opacity(0.35))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(UsTwoTactileButtonStyle())
                        .disabled(!canDirect)
                        .accessibilityHint(canDirect ? "Mở Google Maps chỉ đường đến \(partnerName)" : "Cần vị trí mới và chính xác để chỉ đường")

                        Button {
                            UsTwoHaptics.light()
                            selectedPrecision = env.locationService.precision
                            modeSheetError = nil
                            showModeSheet = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(width: 46, height: 46)
                                .background(UsTwoTheme.accentSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(UsTwoTactileButtonStyle())
                        .accessibilityLabel("Tùy chỉnh độ chính xác vị trí")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
        }
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 22, style: .continuous)
                .fill(UsTwoTheme.background)
                .shadow(color: Color.black.opacity(0.08), radius: 12, y: -3)
        )
        .gesture(
            DragGesture(minimumDistance: 16)
                .onEnded { val in
                    withAnimation(UsTwoTheme.quickAnimation) {
                        if val.translation.height > 25 {
                            isBottomCardCollapsed = true
                        } else if val.translation.height < -25 {
                            isBottomCardCollapsed = false
                        }
                    }
                }
        )
    }

    private func partnerPlaceLine(partner: PartnerLocationDTO?, authorized: Bool) -> String {
        guard authorized, let p = partner else {
            return "Chưa chia sẻ vị trí"
        }
        return p.placeLabel ?? (p.precisionLevel == .approximate ? "Khu vực gần đúng" : "Vị trí hiện tại")
    }

    private func partnerFreshnessAndDistance(partner: PartnerLocationDTO?, authorized: Bool, fresh: Bool, dist: Double?, now: Date) -> String? {
        guard authorized, let p = partner else { return nil }
        var parts: [String] = []
        if let measured = p.measuredAt {
            if !fresh {
                parts.append("Cập nhật lúc \(measured.formatted(date: .omitted, time: .shortened))")
            } else {
                let mins = Int(max(0, now.timeIntervalSince(measured) / 60))
                parts.append(mins < 1 ? "Vừa xong" : "\(mins) phút trước")
            }
        }
        if let dist {
            parts.append("Khoảng \(formatVietnameseDistance(dist))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func formatVietnameseDistance(_ meters: Double) -> String {
        if meters < 1000 {
            return "\(Int(meters.rounded())) m"
        }
        let km = String(format: "%.1f", meters / 1000.0).replacingOccurrences(of: ".", with: ",")
        return "\(km) km"
    }

    private func openDirectionsInGoogleMaps(lat: Double, lng: Double) {
        if let appURL = URL(string: "comgooglemaps://?daddr=\(lat),\(lng)&directionsmode=driving"),
           UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
        } else if let webURL = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(lat),\(lng)") {
            UIApplication.shared.open(webURL)
        }
    }

    private func recenterOnVisiblePins() {
        recenterToken += 1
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
            latitudeDelta: max(0.018, (maxLat - minLat) * 2.5),
            longitudeDelta: max(0.018, (maxLng - minLng) * 2.5)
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

private struct MapPinTipTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
