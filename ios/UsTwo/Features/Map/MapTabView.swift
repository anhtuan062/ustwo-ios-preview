import CoreLocation
import MapKit
import SwiftUI

/// Tab 2: Bản đồ (T04 / AC04 / AC09 / AC10 / AC11)
/// - Shows 2 avatars only when authorized & fresh.
/// - Always shows clear sharing indicator & prominent one-tap "Dừng chia sẻ" button on map.
/// - Supports Private / Smart / Battery Saver / Live (15/30/60m with countdown & early stop).
/// - Partner can only INVITE live sharing, never force-enable.
/// - Opens Apple Maps on explicit user action for directions.
public struct MapTabView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var showModeSheet = false
    @State private var selectedPrecision: LocationPrecision = .approximate

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Map(position: $cameraPosition) {
                    if let own = env.locationService.lastOwnFix {
                        Annotation(env.couple?.selfDisplayName ?? "Bạn", coordinate: own.coordinate) {
                            AvatarBadgeView(initials: String((env.couple?.selfDisplayName ?? "B").prefix(1)), size: 36, accent: UsTwoTheme.accent)
                        }
                    }
                    if let partner = env.locationService.partnerLocation,
                       partner.shared, partner.hasFix,
                       let lat = partner.latitude, let lng = partner.longitude {
                        let partnerName = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
                        Annotation(partnerName, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)) {
                            AvatarBadgeView(initials: String(partnerName.prefix(1)), size: 36, accent: .orange)
                        }
                    }
                }
                .mapStyle(.standard(elevation: .flat))
                .ignoresSafeArea(edges: .top)

                // Prominent sharing indicator + one-tap Stop button right on the map
                VStack(spacing: 8) {
                    HStack {
                        Circle()
                            .fill(env.locationService.sharingMode == .private ? Color.gray : UsTwoTheme.statusOnline)
                            .frame(width: 10, height: 10)
                        Text(sharingIndicatorText)
                            .font(.caption.weight(.semibold))
                        Spacer()
                        if env.locationService.sharingMode != .private {
                            Button("Dừng ngay") {
                                Task { await env.locationService.stopSharingImmediately(revertToPrevious: false) }
                            }
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(UsTwoTheme.statusDanger)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())

                    if env.locationService.pendingOfflineStopSync {
                        Text("Đã dừng trên máy — sẽ đồng bộ lệnh thu hồi ngay khi có mạng.")
                            .font(.caption)
                            .padding(8)
                            .background(UsTwoTheme.statusWarning.opacity(0.9))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .safeAreaInset(edge: .bottom) {
                bottomInfoSheet
            }
            .sheet(isPresented: $showModeSheet) {
                locationModeControlSheet
            }
            .task {
                env.locationService.checkLiveExpiryIfNeeded()
                await env.locationService.refreshPartnerLocation()
            }
        }
    }

    private var sharingIndicatorText: String {
        switch env.locationService.sharingMode {
        case .private:
            return "Đang ở chế độ Riêng tư (không chia sẻ)"
        case .smart:
            return "Đang chia sẻ Thông minh (\(env.locationService.precision.titleVi))"
        case .batterySaver:
            return "Đang chia sẻ Tiết kiệm pin"
        case .live:
            if let exp = env.locationService.liveExpiresAt {
                return "Trực tiếp • tự tắt lúc \(exp.formatted(date: .omitted, time: .shortened))"
            }
            return "Đang chia sẻ Trực tiếp"
        }
    }

    private var bottomInfoSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            if env.locationService.authorizationStatus == .denied || env.locationService.authorizationStatus == .restricted {
                HStack {
                    Image(systemName: "location.slash.fill").foregroundStyle(UsTwoTheme.statusWarning)
                    Text("Chưa cấp quyền Vị trí trên iPhone. Chat vẫn hoạt động bình thường.")
                        .font(.caption)
                    Spacer()
                    Button("Cài đặt") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.caption.weight(.bold))
                }
            }

            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    let partnerName = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
                    Text(partnerName).font(.headline)
                    if let p = env.locationService.partnerLocation, p.shared, p.hasFix {
                        Text(p.placeLabel ?? (p.precisionLevel == .approximate ? "Vị trí gần đúng" : "Vị trí chính xác"))
                            .font(.subheadline)
                        if let measured = p.measuredAt {
                            Text("Vị trí gần nhất lúc \(measured.formatted(date: .omitted, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        if let dist = LocationPrivacyService.safeDistanceMeters(
                            ownLocation: env.locationService.lastOwnFix,
                            partner: p,
                            now: env.clock.now
                        ) {
                            Text(dist < 1000 ? "Cách nhau khoảng \(Int(dist)) m" : String(format: "Cách nhau khoảng %.1f km", dist / 1000))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                    } else {
                        Text("Chưa chia sẻ vị trí")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                Spacer()
                if let p = env.locationService.partnerLocation, p.shared, p.hasFix, let lat = p.latitude, let lng = p.longitude {
                    Button {
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)))
                        item.name = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName
                        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
                    } label: {
                        Label("Chỉ đường", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                }
            }

            HStack(spacing: 10) {
                UsTwoPrimaryButton("Chế độ chia sẻ", systemImage: "location.fill") {
                    selectedPrecision = env.locationService.precision
                    showModeSheet = true
                }
                Button {
                    Task { await env.locationService.refreshPartnerLocation() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                }
                .accessibilityLabel("Làm mới vị trí")
            }
        }
        .padding(16)
        .background(UsTwoTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerLG, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 10, y: -2)
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var locationModeControlSheet: some View {
        NavigationStack {
            Form {
                Section("Độ chính xác khi chia sẻ") {
                    Picker("Độ chính xác", selection: $selectedPrecision) {
                        ForEach(LocationPrecision.allCases, id: \.self) { p in
                            Text(p.titleVi).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Chế độ chia sẻ của bạn") {
                    ForEach([LocationSharingMode.private, .smart, .batterySaver]) { mode in
                        Button {
                            Task {
                                if mode != .private && env.locationService.authorizationStatus == .notDetermined {
                                    env.locationService.requestWhenInUsePermission()
                                }
                                try? await env.locationService.setMode(mode, precision: selectedPrecision)
                                showModeSheet = false
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(mode.titleVi).font(.headline).foregroundStyle(UsTwoTheme.textPrimary)
                                    Text(mode.subtitleVi).font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                Spacer()
                                if env.locationService.sharingMode == mode {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(UsTwoTheme.accent)
                                }
                            }
                        }
                    }
                }

                Section(header: Text("Chia sẻ Trực tiếp (tự tắt khi hết giờ)"), footer: Text("Chỉ chính bạn mới có thể bật hoặc dừng trực tiếp. Khi hết giờ, ứng dụng tự quay về trạng thái trước đó kể cả khi đã đóng.")) {
                    HStack(spacing: 12) {
                        ForEach([15, 30, 60], id: \.self) { mins in
                            Button("\(mins) phút") {
                                Task {
                                    if env.locationService.authorizationStatus == .notDetermined {
                                        env.locationService.requestWhenInUsePermission()
                                    }
                                    try? await env.locationService.startLive(durationMinutes: mins, precision: selectedPrecision)
                                    showModeSheet = false
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(UsTwoTheme.accent)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                        }
                    }
                    if env.locationService.sharingMode == .live {
                        Button("Dừng trực tiếp sớm (về chế độ cũ)", role: .destructive) {
                            Task {
                                await env.locationService.stopSharingImmediately(revertToPrevious: true)
                                showModeSheet = false
                            }
                        }
                    }
                }
            }
            .navigationTitle("Chia sẻ vị trí")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { showModeSheet = false } }
            }
        }
    }
}
