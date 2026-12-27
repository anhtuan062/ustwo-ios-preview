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
    @State private var focusTarget: VietnamWebMapView.FocusTarget = .both
    @State private var isSatellite = false
    @State private var showSavedPlacesOnMap = true
    @State private var savedPlaces: [SavedPlaceItem] = []
    @State private var showSavedPlaces = false
    @State private var isBottomCardCollapsed = false
    @State private var isRefreshingNow = false

    // Real Vietnamese address cache for partner coordinate (refreshes when moved > 100m)
    @State private var resolvedPartnerAddress: String?
    @State private var lastGeocodedPartnerLocation: CLLocation?

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                mapCanvas

                // Top floating focus bar (Bạn · Cả 2 · Người ấy) + permission/error banners
                VStack(spacing: 8) {
                    focusTargetSwitcherBar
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

                // Trailing compact map tools (satellite, saved places pin toggle, manage places, refresh)
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            mapUtilityButton(
                                icon: isSatellite ? "map.fill" : "globe.asia.australia.fill",
                                label: isSatellite ? "Chuyển bản đồ đường phố" : "Chuyển bản đồ vệ tinh",
                                active: isSatellite
                            ) {
                                isSatellite.toggle()
                            }
                            mapUtilityButton(
                                icon: showSavedPlacesOnMap ? "mappin.circle.fill" : "mappin.slash",
                                label: showSavedPlacesOnMap ? "Ẩn địa điểm quen trên bản đồ" : "Hiện địa điểm quen trên bản đồ",
                                active: showSavedPlacesOnMap && !savedPlaces.isEmpty
                            ) {
                                showSavedPlacesOnMap.toggle()
                            }
                            mapUtilityButton(icon: "mappin.and.ellipse", label: "Quản lý địa điểm quen thuộc") {
                                showSavedPlaces = true
                            }
                            mapUtilityButton(
                                icon: isRefreshingNow ? "hourglass" : "arrow.clockwise",
                                label: "Làm mới vị trí ngay"
                            ) {
                                Task { await refreshMapLive(recenter: false) }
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
            .sheet(isPresented: $showSavedPlaces, onDismiss: {
                Task { await loadSavedPlaces() }
            }) {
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
                    env.locationService.requestAlwaysPermission()
                }
                #endif
                recenterOnVisiblePins(target: focusTarget)
            }
            .onChange(of: env.locationService.lastOwnFix) { oldFix, newFix in
                if oldFix == nil && newFix != nil {
                    recenterOnVisiblePins(target: .both)
                }
            }
            .onChange(of: env.locationService.partnerLocation) { _, newLoc in
                Task { await resolvePartnerAddressIfNeeded(for: newLoc) }
            }
            .task(id: env.selectedTab) {
                guard env.selectedTab == .map else { return }
                env.locationService.checkLiveExpiryIfNeeded()
                await seedPreviewOwnFixIfNeeded()
                // Eagerly ensure both self & partner avatar photos are cached so pins render real avatars immediately
                if let selfAvatarId = env.couple?.selfAvatarMediaId {
                    _ = await env.loadMediaData(mediaId: selfAvatarId)
                }
                if let partnerAvatarId = env.resolvedPartnerAvatarMediaId {
                    _ = await env.loadMediaData(mediaId: partnerAvatarId)
                }
                #if !USTWO_PREVIEW
                await env.locationService.ensureDefaultSharingOnMapOpen()
                #endif
                await loadSavedPlaces()
                await refreshMapLive(recenter: !hasCenteredInitially)
                hasCenteredInitially = true

                // Realtime 15-second live polling loop while Map tab stays active
                while !Task.isCancelled && env.selectedTab == .map {
                    try? await Task.sleep(for: .seconds(15))
                    guard !Task.isCancelled && env.selectedTab == .map else { break }
                    env.locationService.checkLiveExpiryIfNeeded()
                    await env.locationService.refreshPartnerLocation()
                    await resolvePartnerAddressIfNeeded(for: env.locationService.partnerLocation)
                }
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
                avatarBase64: Self.compactAvatarBase64(from: env.resolvedSelfAvatarData),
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
                avatarBase64: Self.compactAvatarBase64(from: env.resolvedPartnerAvatarData),
                accuracyRadiusMeters: p.precisionLevel == .approximate ? max(320, p.accuracyMeters ?? 400) : nil
            )
        }()

        let safeDistMeters = LocationPrivacyService.safeDistanceMeters(
            ownLocation: env.locationService.lastOwnFix,
            partner: partner,
            now: now
        )
        let distBadgeText = safeDistMeters.map { formatVietnameseDistance($0) }
        let placePayloads = savedPlaces.map {
            VietnamWebMapView.SavedPlacePayload(
                id: $0.id.uuidString,
                name: $0.name,
                lat: $0.latitude,
                lng: $0.longitude,
                radiusMeters: $0.radiusMeters
            )
        }

        VietnamWebMapView(
            googleMapsApiKey: env.googleMapsApiKey,
            ownPin: ownPin,
            partnerPin: partnerPin,
            savedPlaces: placePayloads,
            showSavedPlaces: showSavedPlacesOnMap,
            isSatellite: isSatellite,
            distanceLabel: distBadgeText,
            focusTarget: focusTarget,
            recenterToken: recenterToken
        )
        .ignoresSafeArea(edges: .top)
        #endif
    }

    private static func compactAvatarBase64(from data: Data?) -> String? {
        guard let data, let img = UIImage(data: data) else { return nil }
        let target: CGFloat = 96
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: target, height: target))
        let scaled = renderer.image { _ in
            let ratio = max(target / max(img.size.width, 1), target / max(img.size.height, 1))
            let drawW = img.size.width * ratio
            let drawH = img.size.height * ratio
            img.draw(in: CGRect(x: (target - drawW) / 2, y: (target - drawH) / 2, width: drawW, height: drawH))
        }
        return scaled.jpegData(compressionQuality: 0.78)?.base64EncodedString()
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

    // MARK: - Top Floating Status Pill (Only shows if permission needed; otherwise clean continuous map)

    @ViewBuilder
    private var topStatusPill: some View {
        let auth = env.locationService.authorizationStatus
        let needsPermission = (auth == .notDetermined || auth == .denied || auth == .restricted)
        let needsAlwaysUpgrade = (auth == .authorizedWhenInUse)
        if needsPermission || needsAlwaysUpgrade {
            HStack(spacing: 10) {
                Image(systemName: needsAlwaysUpgrade ? "location.circle.fill" : "location")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .accessibilityHidden(true)

                Text(needsAlwaysUpgrade ? "Bật Luôn luôn để cập nhật ngầm khi đóng app" : "Cần quyền vị trí để chia sẻ liên tục")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                Spacer(minLength: 6)

                Rectangle()
                    .fill(UsTwoTheme.divider)
                    .frame(width: 1, height: 20)

                Button {
                    UsTwoHaptics.medium()
                    if auth == .notDetermined {
                        env.locationService.requestAlwaysPermission()
                    } else if needsAlwaysUpgrade && !env.locationService.hasPromptedAlwaysUpgrade {
                        env.locationService.requestAlwaysPermission()
                    } else if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text(needsAlwaysUpgrade ? "Cài đặt" : "Cho phép")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 34)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(UsTwoTheme.surface.opacity(0.97))
            .clipShape(Capsule())
            .shadow(color: Color.black.opacity(0.08), radius: 10, y: 3)
            .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 0.7))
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

    // MARK: - Top Floating Focus Switcher (Bạn · Cả 2 · Người ấy)

    private var focusTargetSwitcherBar: some View {
        HStack(spacing: 4) {
            focusPillButton(title: "Bạn", target: .own, avatarData: env.resolvedSelfAvatarData, initials: String(env.selfDisplayLabel.prefix(1)))
            focusPillButton(title: "Cả 2", target: .both, avatarData: nil, initials: nil)
            focusPillButton(title: env.partnerDisplayLabel, target: .partner, avatarData: env.resolvedPartnerAvatarData, initials: String(env.partnerDisplayLabel.prefix(1)))
        }
        .padding(4)
        .background(UsTwoTheme.surface.opacity(0.96))
        .clipShape(Capsule())
        .shadow(color: Color.black.opacity(0.10), radius: 10, y: 3)
        .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 0.7))
    }

    private func focusPillButton(
        title: String,
        target: VietnamWebMapView.FocusTarget,
        avatarData: Data?,
        initials: String?
    ) -> some View {
        let selected = focusTarget == target
        return Button {
            UsTwoHaptics.light()
            recenterOnVisiblePins(target: target)
        } label: {
            HStack(spacing: 5) {
                if let initials {
                    AvatarBadgeView(
                        initials: initials,
                        imageData: avatarData,
                        size: 20,
                        accent: target == .partner ? UsTwoTheme.accent : UsTwoTheme.sage,
                        borderColor: selected ? .white : UsTwoTheme.divider,
                        borderWidth: 1
                    )
                } else {
                    Image(systemName: "scope")
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? UsTwoTheme.accent : Color.clear)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func mapUtilityButton(icon: String, label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            UsTwoHaptics.light()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(active ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                .background(active ? UsTwoTheme.accent : UsTwoTheme.surface.opacity(0.97))
                .clipShape(Circle())
                .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
                .overlay(Circle().stroke(active ? Color.clear : UsTwoTheme.divider, lineWidth: 0.6))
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

            // Partner identity, live status/battery, real address & speed/ETA meta chips
            let partnerSt = env.activePartnerStatus
            let statusText = AppEnvironment.formatStatusDisplay(partnerSt)
            let movementLabel = partnerMovementLabel(partner: partner, authorized: hasAuthorizedFix, fresh: isFresh)
            let etaLabel = safeDist.map { formatEstimatedTravelTime($0) }

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 14) {
                    AvatarBadgeView(
                        initials: String(partnerName.prefix(1)),
                        imageData: env.resolvedPartnerAvatarData,
                        size: 54,
                        accent: UsTwoTheme.accent,
                        borderColor: UsTwoTheme.accent.opacity(0.35),
                        borderWidth: 1.5
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(partnerName)
                                .font(UsTwoTheme.editorialTitle(22))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .lineLimit(1)

                            if let statusText {
                                Text(statusText)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(UsTwoTheme.accentSoft)
                                    .clipShape(Capsule())
                                    .lineLimit(1)
                            }

                            if let bat = partnerSt?.batteryLevel, bat >= 0 && bat <= 100 {
                                Text("\(bat)%\(partnerSt?.isCharging == true ? "⚡" : "")")
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoTheme.sage)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(UsTwoTheme.surfaceElevated)
                                    .clipShape(Capsule())
                            }
                        }

                        Text(partnerPlaceLine(partner: partner, authorized: hasAuthorizedFix))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(UsTwoTheme.textPrimary.opacity(0.88))
                            .lineLimit(2)

                        if let metaLine = partnerFreshnessAndDistance(partner: partner, authorized: hasAuthorizedFix, fresh: isFresh, dist: safeDist, now: now) {
                            Text(metaLine)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(UsTwoTheme.textSecondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)
                }

                // Speed / Movement + Travel ETA pill strip
                if movementLabel != nil || etaLabel != nil {
                    HStack(spacing: 8) {
                        if let movementLabel {
                            HStack(spacing: 4) {
                                Image(systemName: movementLabel.symbol)
                                    .font(.caption2.weight(.semibold))
                                Text(movementLabel.text)
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(Capsule())
                        }
                        if let etaLabel {
                            HStack(spacing: 4) {
                                Image(systemName: "scooter")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                Text(etaLabel)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(UsTwoTheme.accentSoft)
                            .clipShape(Capsule())
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, isBottomCardCollapsed ? 14 : 14)

            if !isBottomCardCollapsed {
                let auth = env.locationService.authorizationStatus
                let needsPermission = (auth == .notDetermined || auth == .denied || auth == .restricted)
                let partnerCoords: (Double, Double)? = {
                    if let p = partner, let lat = p.latitude, let lng = p.longitude {
                        return (lat, lng)
                    }
                    return nil
                }()

                VStack(spacing: 8) {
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
                            UsTwoHaptics.light()
                            if let (lat, lng) = partnerCoords {
                                openDirectionsInGoogleMaps(lat: lat, lng: lng)
                            } else {
                                Task { await env.locationService.refreshPartnerLocation() }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: partnerCoords != nil ? "arrow.turn.up.right" : "arrow.clockwise")
                                    .font(.system(size: 15, weight: .semibold))
                                Text(partnerCoords != nil ? "Chỉ đường (Google Maps)" : "Cập nhật vị trí của \(partnerName)")
                                    .font(.system(size: 15.5, weight: .semibold))
                            }
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(UsTwoTheme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(UsTwoTactileButtonStyle())
                        .accessibilityHint(partnerCoords != nil ? "Mở Google Maps chỉ đường đến \(partnerName)" : "Tải lại tọa độ mới nhất của \(partnerName)")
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

    private func loadSavedPlaces() async {
        if let fetched = try? await env.gateway.fetchSavedPlaces() {
            savedPlaces = fetched
        }
    }

    private func refreshMapLive(recenter: Bool) async {
        guard !isRefreshingNow else { return }
        isRefreshingNow = true
        defer { isRefreshingNow = false }
        await env.locationService.refreshPartnerLocation()
        await resolvePartnerAddressIfNeeded(for: env.locationService.partnerLocation)
        if recenter {
            recenterOnVisiblePins(target: focusTarget)
        }
    }

    private func resolvePartnerAddressIfNeeded(for partner: PartnerLocationDTO?) async {
        guard let p = partner,
              LocationPrivacyService.isPartnerFixAuthorized(p, now: env.clock.now),
              let lat = p.latitude, let lng = p.longitude else {
            resolvedPartnerAddress = nil
            lastGeocodedPartnerLocation = nil
            return
        }
        let loc = CLLocation(latitude: lat, longitude: lng)
        if let prev = lastGeocodedPartnerLocation, prev.distance(from: loc) < 100, resolvedPartnerAddress != nil {
            return
        }
        let geocoder = CLGeocoder()
        let viLocale = Locale(identifier: "vi_VN")
        if let placemarks = try? await geocoder.reverseGeocodeLocation(loc, preferredLocale: viLocale),
           let pm = placemarks.first {
            let street: String? = {
                let parts = [pm.subThoroughfare, pm.thoroughfare].compactMap { s -> String? in
                    guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
                    return t
                }
                return parts.isEmpty ? nil : parts.joined(separator: " ")
            }()
            let area = pm.subAdministrativeArea ?? pm.subLocality
            let city = pm.locality ?? pm.administrativeArea
            var segs: [String] = []
            if let street { segs.append(street) }
            if let area, !segs.contains(where: { $0.localizedCaseInsensitiveContains(area) }) { segs.append(area) }
            if let city, !segs.contains(where: { $0.localizedCaseInsensitiveContains(city) }) { segs.append(city) }
            if !segs.isEmpty {
                resolvedPartnerAddress = segs.joined(separator: ", ")
                lastGeocodedPartnerLocation = loc
            }
        }
    }

    private func matchedSavedPlaceName(for partner: PartnerLocationDTO) -> String? {
        guard let lat = partner.latitude, let lng = partner.longitude else { return nil }
        let pLoc = CLLocation(latitude: lat, longitude: lng)
        for place in savedPlaces {
            let target = CLLocation(latitude: place.latitude, longitude: place.longitude)
            if pLoc.distance(from: target) <= max(60, place.radiusMeters) {
                return place.name
            }
        }
        return nil
    }

    private func partnerPlaceLine(partner: PartnerLocationDTO?, authorized: Bool) -> String {
        guard authorized, let p = partner else {
            return "Chưa chia sẻ vị trí"
        }
        if let savedName = matchedSavedPlaceName(for: p) {
            if let addr = resolvedPartnerAddress {
                return "Đang ở \(savedName) · \(addr)"
            }
            return "Đang ở \(savedName)"
        }
        if let addr = resolvedPartnerAddress, !addr.isEmpty {
            return addr
        }
        return p.placeLabel ?? (p.precisionLevel == .approximate ? "Khu vực gần đúng" : "Đang định vị địa chỉ...")
    }

    private func partnerMovementLabel(partner: PartnerLocationDTO?, authorized: Bool, fresh: Bool) -> (symbol: String, text: String)? {
        guard authorized, fresh, let p = partner else { return nil }
        guard let speed = p.speedMps, speed >= 0 else {
            return ("figure.stand", "Đang dừng")
        }
        if speed < 0.6 {
            return ("figure.stand", "Đang dừng")
        } else if speed < 2.8 {
            return ("figure.walk", "Đang đi bộ")
        } else {
            let kmh = max(10, Int((speed * 3.6).rounded()))
            return ("car.fill", "Đang di chuyển ~\(kmh) km/h")
        }
    }

    private func formatEstimatedTravelTime(_ meters: Double) -> String {
        if meters < 450 {
            let mins = max(1, Int((meters / 75.0).rounded()))
            return "~\(mins) phút đi bộ"
        }
        // ~25 km/h (~417 m/min) realistic Vietnamese urban motorbike/car speed
        let mins = max(2, Int((meters / 417.0).rounded()))
        if mins >= 60 {
            let h = mins / 60
            let rem = mins % 60
            return rem > 0 ? "~\(h)g \(rem)p đi xe" : "~\(h) giờ đi xe"
        }
        return "~\(mins) phút đi xe"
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
            parts.append("Cách \(formatVietnameseDistance(dist))")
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

    private func recenterOnVisiblePins(target: VietnamWebMapView.FocusTarget = .both) {
        focusTarget = target
        recenterToken += 1
        var coords: [CLLocationCoordinate2D] = []
        if let own = env.locationService.lastOwnFix {
            if target == .own {
                cameraPosition = .region(MKCoordinateRegion(
                    center: own.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                ))
                return
            }
            coords.append(own.coordinate)
        }
        if let p = env.locationService.partnerLocation,
           LocationPrivacyService.isPartnerFixAuthorized(p, now: env.clock.now),
           let lat = p.latitude, let lng = p.longitude {
            let pCoord = CLLocationCoordinate2D(latitude: lat, longitude: lng)
            if target == .partner {
                cameraPosition = .region(MKCoordinateRegion(
                    center: pCoord,
                    span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                ))
                return
            }
            coords.append(pCoord)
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
