import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Map-first M01–M03: live map, privacy-safe avatar markers, location details and permission/error states.
public struct MapTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 14.0583, longitude: 108.2772),
            span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 12)
        )
    )
    @State private var hasCenteredInitially = false
    @State private var hasUserSelectedFocus = false
    @State private var initialOwnPinWasCentered = false
    @State private var initialPartnerPinWasCentered = false
    @State private var recenterToken = 0
    @State private var focusTarget: VietnamWebMapView.FocusTarget = .both
    @State private var isSatellite = false
    @State private var showSavedPlacesOnMap = true
    @State private var showSavedPlaces = false
    @State private var isBottomCardCollapsed = true
    @State private var isRefreshingNow = false
    @State private var isExploringMap = false
    @State private var isMapUnavailable = false
    @State private var mapReloadToken = 0
    @State private var showRestrictedHelp = false
    @State private var selfAvatarBase64: String?
    @State private var partnerAvatarBase64: String?
    @State private var addressRequestID = UUID()

    // Real Vietnamese address cache for partner coordinate (refreshes when moved > 100m)
    @State private var resolvedPartnerAddress: String?
    @State private var lastGeocodedPartnerLocation: CLLocation?
    @ScaledMetric(relativeTo: .title2) private var panelTitleSize: CGFloat = 23
    @ScaledMetric(relativeTo: .body) private var panelBodySize: CGFloat = 15
    @ScaledMetric(relativeTo: .caption) private var panelCaptionSize: CGFloat = 12.5
    @ScaledMetric(relativeTo: .body) private var panelRowSize: CGFloat = 15.5
    @ScaledMetric(relativeTo: .body) private var selectorTextSize: CGFloat = 15

    private var savedPlacesScopeKey: String {
        "\(env.activeUserId?.uuidString ?? "none")/\(env.couple?.id.uuidString ?? "none")"
    }

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                mapCanvas
                VStack(spacing: 0) {
                    focusTargetSwitcherBar
                    Spacer()
                }
                .padding(.horizontal, 16)
                #if USTWO_PREVIEW
                .padding(.top, env.hidePreviewChromeForCapture ? 8 : 44)
                #else
                .padding(.top, 8)
                #endif

                mapUtilityToolbar
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 72)
                    .padding(.trailing, 14)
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
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(MapDesignTokens.surface)
                .preferredColorScheme(.light)
            }
            .onChange(of: env.locationService.lastOwnFix) { _, _ in
                centerInitiallyWhenPossible()
                if hasUserSelectedFocus && focusTarget == .own && permittedOwnFix != nil {
                    recenterOnVisiblePins(target: .own)
                }
                if env.selectedTab == .map && scenePhase == .active { Task { await refreshWeatherSnapshots() } }
            }
            .onChange(of: env.locationService.partnerLocation) { _, newLoc in
                guard env.selectedTab == .map && scenePhase == .active else { return }
                centerInitiallyWhenPossible()
                if hasUserSelectedFocus && focusTarget == .partner,
                   LocationPrivacyService.isPartnerFixAuthorized(newLoc, now: env.clock.now) {
                    recenterOnVisiblePins(target: .partner)
                }
                Task {
                    await resolvePartnerAddressIfNeeded(for: newLoc)
                    await refreshWeatherSnapshots()
                }
            }
            .onChange(of: savedPlacesScopeKey) { _, _ in
                env.savedPlaces = []
                resolvedPartnerAddress = nil
                lastGeocodedPartnerLocation = nil
                guard env.authRoute == .ready else { return }
                Task { await loadSavedPlaces() }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                env.locationService.refreshAuthorizationStatus()
                env.locationService.checkLiveExpiryIfNeeded()
            }
            .task(id: env.selectedTab == .map && scenePhase == .active) {
                guard env.selectedTab == .map, scenePhase == .active else { return }
                env.locationService.checkLiveExpiryIfNeeded()
                await seedPreviewOwnFixIfNeeded()
                if let selfAvatarId = env.couple?.selfAvatarMediaId {
                    _ = await env.loadMediaData(mediaId: selfAvatarId)
                }
                if let partnerAvatarId = env.resolvedPartnerAvatarMediaId {
                    _ = await env.loadMediaData(mediaId: partnerAvatarId)
                }
                selfAvatarBase64 = Self.compactAvatarBase64(from: env.resolvedSelfAvatarData)
                partnerAvatarBase64 = Self.compactAvatarBase64(from: env.resolvedPartnerAvatarData)
                #if !USTWO_PREVIEW
                await env.locationService.ensureDefaultSharingOnMapOpen()
                #endif
                await loadSavedPlaces()
                await refreshMapLive(recenter: false)
                await refreshWeatherSnapshots()
                centerInitiallyWhenPossible()

                while !Task.isCancelled && env.selectedTab == .map && scenePhase == .active {
                    do { try await Task.sleep(for: .seconds(15)) } catch { break }
                    guard !Task.isCancelled, env.selectedTab == .map, scenePhase == .active else { break }
                    env.locationService.checkLiveExpiryIfNeeded()
                    await env.locationService.refreshPartnerLocation()
                    await resolvePartnerAddressIfNeeded(for: env.locationService.partnerLocation)
                }
            }
            .task(id: env.resolvedSelfAvatarData) {
                selfAvatarBase64 = Self.compactAvatarBase64(from: env.resolvedSelfAvatarData)
            }
            .task(id: env.resolvedPartnerAvatarData) {
                partnerAvatarBase64 = Self.compactAvatarBase64(from: env.resolvedPartnerAvatarData)
            }
            .alert("Quyền vị trí bị hạn chế", isPresented: $showRestrictedHelp) {
                Button("Đóng", role: .cancel) { }
            } message: {
                Text("Thiết bị hiện không cho phép UsTwo truy cập vị trí. Hãy kiểm tra Thời gian sử dụng hoặc hồ sơ quản lý thiết bị.")
            }
        }
        .preferredColorScheme(.light)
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
            if showSavedPlacesOnMap {
                ForEach(env.savedPlaces) { place in
                    let coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
                    MapCircle(center: coordinate, radius: place.radiusMeters)
                        .foregroundStyle(MapDesignTokens.primary.opacity(0.12))
                        .stroke(MapDesignTokens.primary.opacity(0.75), lineWidth: 1.2)
                    Annotation(place.name, coordinate: coordinate) {
                        Label(place.name, systemImage: "mappin.circle.fill")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(.white.opacity(0.96), in: Capsule())
                    }
                }
            }
            if let own = permittedOwnFix {
                Annotation("", coordinate: own.coordinate, anchor: .bottom) {
                    Button { selectFocus(.own, fromAnnotation: true) } label: {
                        v6AvatarMapPin(initials: String(ownName.prefix(1)), imageData: env.resolvedSelfAvatarData, label: "Bạn", selected: focusTarget == .own)
                    }
                    .buttonStyle(.plain)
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
                    Button { selectFocus(.partner, fromAnnotation: true) } label: {
                        v6AvatarMapPin(initials: String(partnerName.prefix(1)), imageData: env.resolvedPartnerAvatarData, label: partnerName, selected: focusTarget == .partner)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .mapStyle(isSatellite ? .imagery(elevation: .flat) : .standard(elevation: .flat, emphasis: .muted))
        .ignoresSafeArea(edges: .top)
        #else
        let ownPin: VietnamWebMapView.PinPayload? = permittedOwnFix.map {
            VietnamWebMapView.PinPayload(
                lat: $0.coordinate.latitude,
                lng: $0.coordinate.longitude,
                label: "Bạn",
                initials: String(ownName.prefix(1)),
                avatarBase64: selfAvatarBase64,
                accuracyRadiusMeters: nil,
                isSelected: focusTarget == .own
            )
        }
        let partnerPin: VietnamWebMapView.PinPayload? = {
            guard showPartnerPin, let p = partner, let lat = p.latitude, let lng = p.longitude else { return nil }
            return VietnamWebMapView.PinPayload(
                lat: lat,
                lng: lng,
                label: partnerName,
                initials: String(partnerName.prefix(1)),
                avatarBase64: partnerAvatarBase64,
                accuracyRadiusMeters: p.precisionLevel == .approximate ? max(320, p.accuracyMeters ?? 400) : nil,
                isSelected: focusTarget == .partner
            )
        }()
        let placePayloads = env.savedPlaces.map {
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
            focusTarget: focusTarget,
            recenterToken: recenterToken,
            reloadToken: mapReloadToken,
            visibleBottomInset: isBottomCardCollapsed ? 118 : 410,
            onPinSelected: { target in selectFocus(target, fromAnnotation: true) },
            onMapInteraction: { isExploringMap = true },
            onMapTap: {
                isExploringMap = true
                if !isBottomCardCollapsed { setPanelCollapsed(true) }
            },
            onRendererUnavailable: { isMapUnavailable = $0 }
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

    /// Circular avatar with a geographic pin tip and a quiet selection ring.
    private func v6AvatarMapPin(initials: String, imageData: Data?, label: String, selected: Bool) -> some View {
        VStack(spacing: 2) {
            AvatarBadgeView(
                initials: initials,
                imageData: imageData,
                size: selected ? 56 : 50,
                accent: MapDesignTokens.primary,
                borderColor: .white,
                borderWidth: 3
            )
            .overlay(Circle().stroke(selected ? MapDesignTokens.primary : .clear, lineWidth: 2).padding(-3))
            .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
            MapPinTipTriangle().fill(.white).frame(width: 13, height: 7).padding(.top, -2)

            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(MapDesignTokens.text)
                .padding(.horizontal, 10)
                .padding(.vertical, 3.5)
                .background(MapDesignTokens.surface.opacity(0.98))
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.09), radius: 3, y: 1)
                .lineLimit(1)
        }
        .scaleEffect(selected ? 1.04 : 1)
        .animation(.easeInOut(duration: 0.2), value: selected)
    }

    private var focusTargetSwitcherBar: some View {
        HStack(spacing: 3) {
            focusPillButton(title: "Bạn", target: .own)
            focusPillButton(title: "Cả hai", target: .both)
            focusPillButton(title: env.partnerDisplayLabel, target: .partner)
        }
        .padding(4)
        .frame(maxWidth: 320, minHeight: 48)
        .background(MapDesignTokens.surface.opacity(0.98), in: Capsule())
        .overlay(Capsule().stroke(MapDesignTokens.divider.opacity(0.55), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.10), radius: 10, y: 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Hiển thị bản đồ")
    }

    private func focusPillButton(title: String, target: VietnamWebMapView.FocusTarget) -> some View {
        let selected = focusTarget == target
        return Button {
            selectFocus(target)
        } label: {
            Text(title)
                .font(.system(size: selectorTextSize, weight: selected ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .foregroundStyle(selected ? .white : MapDesignTokens.text)
                .frame(maxWidth: .infinity, minHeight: 40)
                .padding(.horizontal, 5)
                .background(selected ? MapDesignTokens.primary : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var mapUtilityToolbar: some View {
        VStack(spacing: 0) {
            mapUtilityItem(icon: "square.3.layers.3d", label: isSatellite ? "Bản đồ vệ tinh" : "Bản đồ đường phố", active: isSatellite) {
                isSatellite.toggle()
            }
            toolbarDivider
            mapUtilityItem(icon: showSavedPlacesOnMap ? "mappin" : "mappin.slash", label: showSavedPlacesOnMap ? "Ẩn địa điểm quen thuộc" : "Hiện địa điểm quen thuộc", active: showSavedPlacesOnMap) {
                showSavedPlacesOnMap.toggle()
            }
            toolbarDivider
            mapUtilityItem(icon: "bookmark", label: "Quản lý địa điểm quen thuộc") {
                showSavedPlaces = true
            }
            toolbarDivider
            mapUtilityItem(icon: "arrow.clockwise", label: "Làm mới vị trí", showsProgress: isRefreshingNow) {
                Task { await refreshMapLive(recenter: false) }
            }
        }
        .padding(.vertical, 3)
        .frame(width: 48)
        .background(MapDesignTokens.surface.opacity(0.98), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(MapDesignTokens.divider.opacity(0.6), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
        .accessibilityLabel("Công cụ bản đồ")
    }

    private var toolbarDivider: some View {
        Rectangle().fill(MapDesignTokens.divider).frame(width: 30, height: 0.7).accessibilityHidden(true)
    }

    private func mapUtilityItem(
        icon: String,
        label: String,
        active: Bool = false,
        showsProgress: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            guard !showsProgress else { return }
            UsTwoHaptics.light()
            action()
        } label: {
            Group {
                if showsProgress {
                    ProgressView().tint(MapDesignTokens.primary)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(active ? MapDesignTokens.primary : MapDesignTokens.text)
                }
            }
            .frame(width: 46, height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(showsProgress)
        .accessibilityLabel(label)
    }

    private var bottomPartnerSheet: some View {
        let auth = displayAuthorizationStatus
        let isOwn = focusTarget == .own
        let now = env.clock.now
        let partner = env.locationService.partnerLocation
        let partnerAuthorized = LocationPrivacyService.isPartnerFixAuthorized(partner, now: now)
        let partnerFresh = LocationPrivacyService.isPartnerFixFresh(partner, now: now)
        let distance = LocationPrivacyService.safeDistanceMeters(
            ownLocation: permittedOwnFix,
            partner: partner,
            now: now
        )
        let canRoute = !isOwn && LocationPrivacyService.canOpenDirectDirections(partner: partner, now: now)
        let ownPermissionMissing = auth == .notDetermined || auth == .denied || auth == .restricted
        let name = isOwn ? "Bạn" : env.partnerDisplayLabel
        let avatar = isOwn ? env.resolvedSelfAvatarData : env.resolvedPartnerAvatarData
        let initials = String((isOwn ? env.selfDisplayLabel : env.partnerDisplayLabel).prefix(1))

        return VStack(spacing: 0) {
            panelHandle
            if env.locationService.pendingOfflineStopSync {
                inlineNotice(icon: "wifi.slash", text: "Đã dừng trên máy; sẽ đồng bộ thu hồi khi có mạng.")
                    .padding(.horizontal, 18)
            }
            if ownPermissionMissing && (isOwn || !partnerAuthorized) {
                permissionPanel(for: auth)
            } else if !isOwn && !partnerAuthorized {
                unavailablePartnerPanel(name: name)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        togglePanel()
                    } label: {
                        HStack(spacing: 12) {
                            AvatarBadgeView(
                                initials: initials,
                                imageData: avatar,
                                size: 54,
                                accent: MapDesignTokens.primary,
                                borderColor: .white,
                                borderWidth: 2
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                Text(name)
                                    .font(.system(size: panelTitleSize, weight: .bold, design: .serif))
                                    .foregroundStyle(MapDesignTokens.text)
                                    .lineLimit(1)
                                Text(isOwn ? ownPlaceLine : partnerPlaceLine(partner: partner, authorized: partnerAuthorized))
                                    .font(.system(size: panelBodySize, weight: .regular))
                                    .foregroundStyle(MapDesignTokens.text)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Text(isOwn ? ownFreshnessLine : partnerFreshnessLine(partner: partner, authorized: partnerAuthorized, fresh: partnerFresh, distance: distance, now: now))
                                    .font(.system(size: panelCaptionSize, weight: .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(MapDesignTokens.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 3)
                            Image(systemName: isBottomCardCollapsed ? "chevron.up" : "chevron.down")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(MapDesignTokens.secondary)
                                .frame(width: 44, height: 48)
                                .contentShape(Rectangle())
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, isBottomCardCollapsed ? 12 : 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(isBottomCardCollapsed ? "Mở thông tin chi tiết" : "Thu gọn thông tin")

                    if !isBottomCardCollapsed {
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 0) {
                                if let error = env.locationService.partnerFetchError, !isOwn {
                                    retryNotice(text: "Không thể cập nhật vị trí", detail: error)
                                }
                                if auth == .authorizedWhenInUse {
                                    HStack(spacing: 7) {
                                        Image(systemName: "location.circle")
                                        Text("Bật quyền Luôn luôn để cập nhật vị trí khi ứng dụng chạy nền.")
                                        Spacer(minLength: 4)
                                        Button("Cài đặt") { openSettings() }
                                            .fontWeight(.semibold)
                                            .foregroundStyle(MapDesignTokens.primary)
                                    }
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(MapDesignTokens.secondary)
                                    .padding(.vertical, 9)
                                }
                                if !isOwn, let distance {
                                    infoRow(icon: "location", title: "Khoảng cách", value: formatVietnameseDistance(distance))
                                    let eta = estimatedTravel(distance)
                                    infoRow(icon: eta.mode == "walk" ? "figure.walk" : "car", title: eta.mode == "walk" ? "Ước tính đi bộ" : "Ước tính đi xe", value: eta.text)
                                }
                                if let address = expandedAddressLine(isOwn: isOwn, partner: partner, authorized: partnerAuthorized) {
                                    infoRow(icon: "mappin.and.ellipse", title: "Địa chỉ", value: address)
                                }
                                if let weather = panelWeather(isOwn: isOwn) {
                                    infoRow(icon: weather.symbolName, title: "Thời tiết", value: "\(weather.temperatureC)° · \(weather.descriptionVi)")
                                }
                                if !isOwn, let battery = partnerBatteryDescription {
                                    infoRow(icon: battery.isCharging ? "battery.100percent.bolt" : "battery.75percent", title: "Pin", value: battery.text)
                                }
                                if permittedOwnFix == nil && !ownPermissionMissing {
                                    inlineNotice(icon: "location.circle", text: "Đang xác định vị trí của bạn. Vị trí sẽ xuất hiện khi có tín hiệu GPS.")
                                    Button("Thử lại") { env.locationService.requestLocationRefresh() }
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(MapDesignTokens.primary)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                if canRoute {
                                    Button {
                                        openDirectionsToCurrentPartner()
                                    } label: {
                                        Label("Chỉ đường", systemImage: "arrow.turn.up.right")
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity, minHeight: 54)
                                            .background(MapDesignTokens.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    }
                                    .buttonStyle(UsTwoTactileButtonStyle())
                                    .padding(.top, 15)
                                    .accessibilityHint("Mở chỉ đường đến vị trí đã chia sẻ gần nhất của \(env.partnerDisplayLabel)")
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.bottom, 15)
                        }
                        .frame(maxHeight: 365)
                    }
                }
            }
            if auth == .authorizedWhenInUse || (ownPermissionMissing && !isOwn && partnerAuthorized) {
                compactPermissionNotice(for: auth)
                    .padding(.horizontal, 18)
            }
            if isMapUnavailable {
                HStack(spacing: 8) {
                    Image(systemName: "map.fill").foregroundStyle(MapDesignTokens.primary)
                    Text("Bản đồ chưa tải được")
                        .font(.system(size: 13.5))
                        .foregroundStyle(MapDesignTokens.secondary)
                    Spacer(minLength: 4)
                    Button("Tải lại") { mapReloadToken += 1 }
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(MapDesignTokens.primary)
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
            }
        }
        .padding(.bottom, 5)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 24, style: .continuous)
                .fill(MapDesignTokens.surface)
                .shadow(color: .black.opacity(0.11), radius: 14, y: -3)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(MapDesignTokens.divider.opacity(0.65)).frame(height: 0.6).padding(.top, 0.5).allowsHitTesting(false)
        }
    }

    private var panelHandle: some View {
        Button { togglePanel() } label: {
            Capsule()
                .fill(Color.gray.opacity(0.34))
                .frame(width: 38, height: 5)
                .frame(maxWidth: .infinity, minHeight: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(DragGesture(minimumDistance: 14).onEnded { value in
            if value.translation.height < -24 { setPanelCollapsed(false) }
            if value.translation.height > 24 { setPanelCollapsed(true) }
        })
        .accessibilityLabel(isBottomCardCollapsed ? "Mở rộng bảng thông tin vị trí" : "Thu gọn bảng thông tin vị trí")
    }

    @ViewBuilder
    private func permissionPanel(for status: CLAuthorizationStatus) -> some View {
        let isRestricted = status == .restricted
        VStack(spacing: 6) {
            Image(systemName: isRestricted ? "location.slash.circle" : "location.slash")
                .font(.system(size: 36, weight: .regular))
                .foregroundStyle(MapDesignTokens.secondary)
                .padding(.top, 2)
                .accessibilityHidden(true)
            Text(status == .notDetermined ? "Cho phép truy cập vị trí" : (isRestricted ? "Vị trí đang bị hạn chế" : "Chưa bật vị trí"))
                .font(.system(size: panelTitleSize, weight: .semibold))
                .foregroundStyle(MapDesignTokens.text)
                .multilineTextAlignment(.center)
            Text(status == .notDetermined
                 ? "UsTwo cần vị trí của bạn để hiển thị khoảng cách giữa hai đứa."
                 : (isRestricted ? "Thiết bị hiện không cho phép UsTwo truy cập vị trí." : "Bật vị trí để xem khoảng cách giữa hai đứa."))
                .font(.system(size: panelBodySize))
                .foregroundStyle(MapDesignTokens.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button {
                UsTwoHaptics.medium()
                if status == .notDetermined {
                    env.locationService.requestWhenInUsePermission()
                } else if isRestricted {
                    showRestrictedHelp = true
                } else {
                    openSettings()
                }
            } label: {
                Text(status == .notDetermined ? "Cho phép truy cập" : (isRestricted ? "Xem hướng dẫn" : "Mở Cài đặt"))
                    .font(.system(size: panelBodySize + 1, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(MapDesignTokens.primary, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(UsTwoTactileButtonStyle())
            .padding(.horizontal, 18)
            .padding(.top, 9)
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity)
    }

    private func unavailablePartnerPanel(name: String) -> some View {
        let hasError = env.locationService.partnerFetchError != nil
        return VStack(spacing: 7) {
            Image(systemName: hasError ? "wifi.exclamationmark" : "location.magnifyingglass")
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(MapDesignTokens.secondary)
                .padding(.top, 2)
            Text(hasError ? "Không thể cập nhật vị trí" : "Chưa có vị trí của \(name)")
                .font(.system(size: panelTitleSize - 2, weight: .semibold))
                .foregroundStyle(MapDesignTokens.text)
                .multilineTextAlignment(.center)
            Text(hasError ? "Thông tin sẽ được thử tải lại khi kết nối ổn định." : "Thông tin sẽ được cập nhật khi có dữ liệu mới.")
                .font(.system(size: panelBodySize - 0.5))
                .foregroundStyle(MapDesignTokens.secondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await refreshMapLive(recenter: false) }
            } label: {
                Text("Thử lại")
                    .font(.system(size: panelBodySize + 1, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(MapDesignTokens.primary, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(UsTwoTactileButtonStyle())
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity)
    }

    private func compactPermissionNotice(for status: CLAuthorizationStatus) -> some View {
        let isWhenInUse = status == .authorizedWhenInUse
        return HStack(spacing: 8) {
            Image(systemName: isWhenInUse ? "location.circle" : (status == .restricted ? "location.slash.circle" : "location.slash"))
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(MapDesignTokens.primary)
                .accessibilityHidden(true)
            Text(isWhenInUse
                 ? "Vị trí cập nhật khi mở ứng dụng."
                 : (status == .notDetermined ? "Cho phép vị trí để xem khoảng cách." : "Bật vị trí để xem khoảng cách."))
                .font(.system(size: panelCaptionSize + 1, weight: .regular))
                .foregroundStyle(MapDesignTokens.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 3)
            Button(isWhenInUse ? "Cài đặt" : (status == .notDetermined ? "Cho phép" : (status == .restricted ? "Hướng dẫn" : "Cài đặt"))) {
                if status == .notDetermined { env.locationService.requestWhenInUsePermission() }
                else if status == .restricted { showRestrictedHelp = true }
                else { openSettings() }
            }
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(MapDesignTokens.primary)
            .frame(minHeight: 44)
        }
        .accessibilityElement(children: .contain)
    }

    private func infoRow(icon: String, title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(MapDesignTokens.text)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: panelRowSize, weight: .regular))
                .foregroundStyle(MapDesignTokens.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Text(value)
                .font(.system(size: panelRowSize, weight: .medium))
                .foregroundStyle(MapDesignTokens.text)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 49)
        .overlay(alignment: .bottom) { Rectangle().fill(MapDesignTokens.divider).frame(height: 0.7) }
        .accessibilityElement(children: .combine)
    }

    private func inlineNotice(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(MapDesignTokens.secondary)
            Text(text).font(.system(size: 13.5)).foregroundStyle(MapDesignTokens.secondary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    private func retryNotice(text: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(MapDesignTokens.primary)
            VStack(alignment: .leading, spacing: 2) {
                Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(MapDesignTokens.text)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(MapDesignTokens.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Button("Thử lại") { Task { await refreshMapLive(recenter: false) } }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(MapDesignTokens.primary)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
    }

    private func loadSavedPlaces() async {
        guard let coupleId = env.couple?.id else { return }
        do {
            env.savedPlaces = try await env.gateway.fetchSavedPlaces(coupleId: coupleId)
        } catch {
            // Keep the last successful owner-scoped pin snapshot while offline.
        }
    }

    private func refreshMapLive(recenter: Bool) async {
        guard !isRefreshingNow else { return }
        isRefreshingNow = true
        defer { isRefreshingNow = false }
        env.locationService.requestLocationRefresh()
        await env.locationService.refreshPartnerLocation()
        await resolvePartnerAddressIfNeeded(for: env.locationService.partnerLocation)
        await refreshWeatherSnapshots()
        if recenter && !isExploringMap { recenterOnVisiblePins(target: focusTarget) }
    }

    private func resolvePartnerAddressIfNeeded(for partner: PartnerLocationDTO?) async {
        guard let p = partner,
              LocationPrivacyService.isPartnerFixAuthorized(p, now: env.clock.now),
              let lat = p.latitude, let lng = p.longitude else {
            addressRequestID = UUID()
            resolvedPartnerAddress = nil
            lastGeocodedPartnerLocation = nil
            return
        }
        guard p.precisionLevel != .approximate else {
            addressRequestID = UUID()
            resolvedPartnerAddress = nil
            lastGeocodedPartnerLocation = nil
            return
        }
        let loc = CLLocation(latitude: lat, longitude: lng)
        if let prev = lastGeocodedPartnerLocation, prev.distance(from: loc) < 100, resolvedPartnerAddress != nil {
            return
        }
        let requestID = UUID()
        addressRequestID = requestID
        if lastGeocodedPartnerLocation.map({ $0.distance(from: loc) >= 100 }) ?? true {
            resolvedPartnerAddress = nil
        }
        let geocoder = CLGeocoder()
        let viLocale = Locale(identifier: "vi_VN")
        if let placemarks = try? await geocoder.reverseGeocodeLocation(loc, preferredLocale: viLocale),
           let pm = placemarks.first,
           addressRequestID == requestID,
           let latest = env.locationService.partnerLocation,
           let latestLat = latest.latitude, let latestLng = latest.longitude,
           CLLocation(latitude: latestLat, longitude: latestLng).distance(from: loc) < 100,
           LocationPrivacyService.isPartnerFixAuthorized(latest, now: env.clock.now) {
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

    private func partnerPlaceLine(partner: PartnerLocationDTO?, authorized: Bool) -> String {
        guard authorized, let p = partner else {
            return "Chưa có dữ liệu vị trí"
        }
        guard LocationPrivacyService.isPartnerFixFresh(p, now: env.clock.now) else {
            return "Chưa có vị trí mới"
        }
        if p.precisionLevel == .precise,
           let matchedName = p.matchedPlaceName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !matchedName.isEmpty {
            return matchedName
        }
        if p.precisionLevel == .approximate { return "Khu vực gần đúng" }
        if let addr = resolvedPartnerAddress, !addr.isEmpty {
            return addr
        }
        return p.placeLabel ?? (p.precisionLevel == .approximate ? "Khu vực gần đúng" : "Đang tìm địa chỉ…")
    }

    private var permittedOwnFix: CLLocation? {
        #if USTWO_PREVIEW
        return env.locationService.lastOwnFix
        #else
        guard env.locationService.authorizationStatus == .authorizedAlways
                || env.locationService.authorizationStatus == .authorizedWhenInUse else { return nil }
        guard let fix = env.locationService.lastOwnFix else { return nil }
        let age = env.clock.now.timeIntervalSince(fix.timestamp)
        guard age >= -60, age <= LocationPrivacyService.maxFreshAgeSeconds,
              fix.coordinate.latitude.isFinite, fix.coordinate.longitude.isFinite,
              (-90...90).contains(fix.coordinate.latitude), (-180...180).contains(fix.coordinate.longitude) else { return nil }
        return fix
        #endif
    }

    private var displayAuthorizationStatus: CLAuthorizationStatus {
        #if USTWO_PREVIEW
        return env.locationService.lastOwnFix == nil ? env.locationService.authorizationStatus : .authorizedAlways
        #else
        return env.locationService.authorizationStatus
        #endif
    }

    private var ownPlaceLine: String {
        if let ownMatch = matchedOwnSavedPlaceName { return ownMatch }
        guard let weather = panelWeather(isOwn: true) else { return "Vị trí của bạn" }
        return weather.placeName ?? "Vị trí của bạn"
    }

    private var matchedOwnSavedPlaceName: String? {
        guard let fix = permittedOwnFix else { return nil }
        return SavedPlaceMatcher.match(
            latitude: fix.coordinate.latitude,
            longitude: fix.coordinate.longitude,
            accuracyMeters: fix.horizontalAccuracy,
            measuredAt: fix.timestamp,
            precisionLevel: .precise,
            now: env.clock.now,
            places: env.savedPlaces
        )
    }

    private func expandedAddressLine(isOwn: Bool, partner: PartnerLocationDTO?, authorized: Bool) -> String? {
        if isOwn {
            guard matchedOwnSavedPlaceName != nil else { return nil }
            return panelWeather(isOwn: true)?.placeName
        }
        guard let partner, authorized,
              LocationPrivacyService.isPartnerFixFresh(partner, now: env.clock.now),
              partner.precisionLevel == .precise,
              let matchedName = partner.matchedPlaceName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !matchedName.isEmpty else { return nil }
        let address = resolvedPartnerAddress ?? partner.placeLabel
        guard let address, !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              address.localizedCaseInsensitiveCompare(matchedName) != .orderedSame else { return nil }
        return address
    }

    private func panelWeather(isOwn: Bool) -> WeatherSnapshot? {
        let snapshot = isOwn ? env.weatherService.current : env.weatherService.partnerCurrent
        guard let snapshot else { return nil }
        #if USTWO_PREVIEW
        return snapshot
        #else
        let coordinate: CLLocationCoordinate2D?
        if isOwn {
            coordinate = permittedOwnFix?.coordinate
        } else if let partner = env.locationService.partnerLocation,
                  LocationPrivacyService.isPartnerFixAuthorized(partner, now: env.clock.now),
                  let latitude = partner.latitude, let longitude = partner.longitude {
            coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        } else {
            coordinate = nil
        }
        guard let coordinate, let latitude = snapshot.latitude, let longitude = snapshot.longitude else { return nil }
        let location = CLLocation(latitude: latitude, longitude: longitude)
        let current = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return current.distance(from: location) <= 3_000 ? snapshot : nil
        #endif
    }

    private var ownFreshnessLine: String {
        guard let fix = permittedOwnFix else { return "Chưa có tín hiệu GPS" }
        return "Vị trí cập nhật \(relativeMeasurementTime(fix.timestamp, now: env.clock.now))"
    }

    private func partnerFreshnessLine(
        partner: PartnerLocationDTO?,
        authorized: Bool,
        fresh: Bool,
        distance: Double?,
        now: Date
    ) -> String {
        guard authorized, let measured = partner?.measuredAt else { return "Thời điểm GPS chưa rõ" }
        let update = fresh ? "Vị trí cập nhật \(relativeMeasurementTime(measured, now: now))" : "Vị trí đo lúc \(measured.formatted(date: .omitted, time: .shortened))"
        guard fresh, let distance else { return update }
        return "Vị trí cập nhật \(relativeMeasurementTime(measured, now: now)) · Cách \(formatVietnameseDistance(distance))"
    }

    private func relativeMeasurementTime(_ date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        guard seconds >= -60 else { return "thời gian không hợp lệ" }
        if seconds < 60 { return "vừa xong" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) phút trước" }
        let hours = minutes / 60
        return hours < 24 ? "\(hours) giờ trước" : date.formatted(date: .abbreviated, time: .shortened)
    }

    private func estimatedTravel(_ meters: Double) -> (mode: String, text: String) {
        if meters < 450 {
            let mins = max(1, Int((meters / 75.0).rounded()))
            return ("walk", "\(mins) phút")
        }
        let mins = max(2, Int((meters / 417.0).rounded()))
        if mins >= 60 {
            let h = mins / 60
            let rem = mins % 60
            return ("drive", rem > 0 ? "\(h) giờ \(rem) phút" : "\(h) giờ")
        }
        return ("drive", "\(mins) phút")
    }

    private var partnerBatteryDescription: (text: String, isCharging: Bool)? {
        guard let status = env.partnerStatus,
              let level = status.batteryLevel, (0...100).contains(level),
              let measured = status.batteryMeasuredAt else { return nil }
        let age = env.clock.now.timeIntervalSince(measured)
        guard age >= -60, age <= 30 * 60 else { return nil }
        let charging = status.isCharging
        return ("\(level)%" + (charging == true ? " · Đang sạc" : ""), charging == true)
    }

    private func formatVietnameseDistance(_ meters: Double) -> String {
        if meters < 1000 {
            return "\(Int(meters.rounded())) m"
        }
        let km = String(format: "%.1f", meters / 1000.0).replacingOccurrences(of: ".", with: ",")
        return "\(km) km"
    }

    private func openDirectionsInGoogleMaps(lat: Double, lng: Double) {
        let destination = CLLocationCoordinate2D(latitude: lat, longitude: lng)
        guard lat.isFinite, lng.isFinite, (-90...90).contains(lat), (-180...180).contains(lng) else { return }
        guard let partner = env.locationService.partnerLocation,
              LocationPrivacyService.canOpenDirectDirections(partner: partner, now: env.clock.now),
              partner.latitude == destination.latitude, partner.longitude == destination.longitude else { return }
        if let appURL = URL(string: "comgooglemaps://?daddr=\(lat),\(lng)&directionsmode=driving"),
           UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
        } else if let webURL = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(lat),\(lng)") {
            UIApplication.shared.open(webURL)
        }
    }

    private func openDirectionsToCurrentPartner() {
        guard let partner = env.locationService.partnerLocation,
              LocationPrivacyService.canOpenDirectDirections(partner: partner, now: env.clock.now),
              let lat = partner.latitude, let lng = partner.longitude else { return }
        openDirectionsInGoogleMaps(lat: lat, lng: lng)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func refreshWeatherSnapshots() async {
        let ownCoordinate = permittedOwnFix?.coordinate
        await env.weatherService.refreshIfNeeded(coordinate: ownCoordinate)
        let partner = env.locationService.partnerLocation
        let partnerCoordinate: CLLocationCoordinate2D? = {
            guard LocationPrivacyService.isPartnerFixAuthorized(partner, now: env.clock.now),
                  let latitude = partner?.latitude, let longitude = partner?.longitude else { return nil }
            return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }()
        await env.weatherService.refreshPartnerIfNeeded(
            coordinate: partnerCoordinate,
            fallbackPlaceName: partner?.placeLabel
        )
    }

    private func centerInitiallyWhenPossible() {
        guard !isExploringMap else { return }
        let hasOwn = permittedOwnFix != nil
        let hasPartner = LocationPrivacyService.isPartnerFixAuthorized(env.locationService.partnerLocation, now: env.clock.now)
        guard hasOwn || hasPartner else { return }
        if !hasCenteredInitially {
            recenterOnVisiblePins(target: hasUserSelectedFocus ? focusTarget : .both)
            hasCenteredInitially = true
            initialOwnPinWasCentered = hasOwn
            initialPartnerPinWasCentered = hasPartner
        } else if focusTarget == .both
                    && ((hasOwn && !initialOwnPinWasCentered) || (hasPartner && !initialPartnerPinWasCentered)) {
            recenterOnVisiblePins(target: .both)
            initialOwnPinWasCentered = initialOwnPinWasCentered || hasOwn
            initialPartnerPinWasCentered = initialPartnerPinWasCentered || hasPartner
        }
    }

    private func selectFocus(_ target: VietnamWebMapView.FocusTarget, fromAnnotation: Bool = false) {
        UsTwoHaptics.light()
        hasUserSelectedFocus = true
        focusTarget = target
        isExploringMap = false
        if target == .partner || fromAnnotation { setPanelCollapsed(false) }
        recenterOnVisiblePins(target: target)
        if target == .own {
            Task { await env.weatherService.refreshIfNeeded(coordinate: permittedOwnFix?.coordinate) }
        } else if target == .partner || target == .both {
            Task { await refreshWeatherSnapshots() }
        }
    }

    private func togglePanel() {
        setPanelCollapsed(!isBottomCardCollapsed)
    }

    private func setPanelCollapsed(_ collapsed: Bool) {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        if reduceMotion {
            isBottomCardCollapsed = collapsed
        } else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.88)) { isBottomCardCollapsed = collapsed }
        }
        UsTwoHaptics.light()
    }

    private func recenterOnVisiblePins(target: VietnamWebMapView.FocusTarget = .both) {
        let validPartner = env.locationService.partnerLocation.flatMap { partner -> CLLocationCoordinate2D? in
            guard LocationPrivacyService.isPartnerFixAuthorized(partner, now: env.clock.now),
                  let latitude = partner.latitude, let longitude = partner.longitude else { return nil }
            return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
        if target == .own && permittedOwnFix == nil { return }
        if target == .partner && validPartner == nil { return }
        focusTarget = target
        recenterToken += 1
        isExploringMap = false
        var coords: [CLLocationCoordinate2D] = []
        if let own = permittedOwnFix {
            if target == .own {
                cameraPosition = .region(MKCoordinateRegion(
                    center: own.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                ))
                return
            }
            coords.append(own.coordinate)
        }
        if let pCoord = validPartner {
            if target == .partner {
                cameraPosition = .region(MKCoordinateRegion(
                    center: pCoord,
                    span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                ))
                return
            }
            coords.append(pCoord)
        }
        guard !coords.isEmpty else { return }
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

enum MapDesignTokens {
    static let surface = Color(red: 1.0, green: 0.988, blue: 0.980) // #FFFCFA
    static let primary = Color(red: 0.502, green: 0.059, blue: 0.184) // #800F2F
    static let primarySoft = Color(red: 0.976, green: 0.914, blue: 0.929) // #F9E9ED
    static let text = Color(red: 0.129, green: 0.106, blue: 0.114) // #211B1D
    static let secondary = Color(red: 0.443, green: 0.412, blue: 0.420) // #71696B
    static let divider = Color(red: 0.918, green: 0.890, blue: 0.886) // #EAE3E2
}
