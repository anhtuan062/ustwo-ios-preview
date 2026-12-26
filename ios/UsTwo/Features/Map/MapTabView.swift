import CoreLocation
import MapKit
import SwiftUI

/// Tab 2: Bản đồ — Elevated Couple Radar UI (T04 / AC04 / AC09 / AC10 / AC11)
/// - Pulsing halo avatar pins, frosted glass live indicator pill with prominent one-tap "Dừng ngay".
/// - Floating rounded bottom presence sheet with distance pill, freshness timestamp, Apple Maps CTA & mode controls.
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
                        let ownName = env.couple?.selfDisplayName ?? "Bạn"
                        Annotation(ownName, coordinate: own.coordinate) {
                            mapPinView(
                                initials: String(ownName.prefix(1)),
                                accent: UsTwoTheme.accent,
                                isLive: env.locationService.sharingMode == .live
                            )
                        }
                    }
                    if let partner = env.locationService.partnerLocation,
                       partner.shared, partner.hasFix,
                       let lat = partner.latitude, let lng = partner.longitude {
                        let partnerName = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
                        Annotation(partnerName, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)) {
                            mapPinView(
                                initials: String(partnerName.prefix(1)),
                                accent: UsTwoTheme.peach,
                                isLive: partner.mode == .live
                            )
                        }
                    }
                }
                .mapStyle(.standard(elevation: .flat))
                .ignoresSafeArea(edges: .top)

                // Floating Frosted Top Status Pill + Safety Stop Button
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(env.locationService.sharingMode == .private ? Color.gray : UsTwoTheme.statusOnline)
                            .frame(width: 10, height: 10)
                            .overlay(
                                Circle()
                                    .stroke((env.locationService.sharingMode == .private ? Color.gray : UsTwoTheme.statusOnline).opacity(0.35), lineWidth: 4)
                            )
                        Text(sharingIndicatorText)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if env.locationService.sharingMode != .private {
                            Button {
                                UsTwoHaptics.medium()
                                Task { await env.locationService.stopSharingImmediately(revertToPrevious: false) }
                            } label: {
                                Text("Dừng ngay")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(UsTwoTheme.statusDanger)
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(UsTwoTactileButtonStyle())
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.35), lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)

                    if env.locationService.pendingOfflineStopSync {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text("Đã dừng trên máy — sẽ đồng bộ lệnh thu hồi ngay khi có mạng.")
                                .font(.caption.weight(.medium))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(UsTwoTheme.statusWarning)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(.horizontal, 16)
                #if USTWO_PREVIEW
                .padding(.top, 46)
                #else
                .padding(.top, 8)
                #endif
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

    private func mapPinView(initials: String, accent: Color, isLive: Bool) -> some View {
        ZStack {
            if isLive {
                Circle()
                    .fill(accent.opacity(0.22))
                    .frame(width: 60, height: 60)
            }
            Circle()
                .fill(accent.opacity(0.15))
                .frame(width: 48, height: 48)
            AvatarBadgeView(initials: initials, size: 38, accent: accent, showOnlineDot: isLive)
        }
    }

    private var sharingIndicatorText: String {
        switch env.locationService.sharingMode {
        case .private:
            return "Chế độ Riêng tư (không chia sẻ)"
        case .smart:
            return "Thông minh • \(env.locationService.precision.titleVi)"
        case .batterySaver:
            return "Tiết kiệm pin"
        case .live:
            if let exp = env.locationService.liveExpiresAt {
                return "Trực tiếp • tắt lúc \(exp.formatted(date: .omitted, time: .shortened))"
            }
            return "Đang chia sẻ Trực tiếp"
        }
    }

    private var bottomInfoSheet: some View {
        let partnerName = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Spacer()
                Capsule()
                    .fill(UsTwoTheme.textSecondary.opacity(0.28))
                    .frame(width: 38, height: 4)
                Spacer()
            }

            if env.locationService.authorizationStatus == .denied || env.locationService.authorizationStatus == .restricted {
                HStack(spacing: 10) {
                    UsTwoIconBadge(systemName: "location.slash.fill", tint: UsTwoTheme.statusWarning, size: 32)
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
                .padding(10)
                .background(UsTwoTheme.statusWarning.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            HStack(spacing: 12) {
                AvatarBadgeView(
                    initials: String(partnerName.prefix(1)),
                    size: 46,
                    accent: UsTwoTheme.peach,
                    showOnlineDot: env.locationService.partnerLocation?.shared == true
                )
                VStack(alignment: .leading, spacing: 3) {
                    Text(partnerName)
                        .font(UsTwoTheme.editorialTitle(19))
                    if let p = env.locationService.partnerLocation, p.shared, p.hasFix {
                        Text(p.placeLabel ?? (p.precisionLevel == .approximate ? "Vị trí gần đúng" : "Vị trí chính xác"))
                            .font(.subheadline.weight(.medium))
                        HStack(spacing: 8) {
                            if let dist = LocationPrivacyService.safeDistanceMeters(
                                ownLocation: env.locationService.lastOwnFix,
                                partner: p,
                                now: env.clock.now
                            ) {
                                Text(dist < 1000 ? "\(Int(dist)) m" : String(format: "%.1f km", dist / 1000))
                                    .font(.caption2.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(UsTwoTheme.accentSoft)
                                    .clipShape(Capsule())
                            }
                            if let measured = p.measuredAt {
                                Text("Lúc \(measured.formatted(date: .omitted, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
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
                        UsTwoHaptics.light()
                        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)))
                        item.name = partnerName
                        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
                    } label: {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.headline)
                            .foregroundStyle(UsTwoTheme.sage)
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                            .background(UsTwoTheme.sage.opacity(0.14))
                            .clipShape(Circle())
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .accessibilityLabel("Chỉ đường bằng Apple Maps")
                }
            }

            HStack(spacing: 10) {
                UsTwoPrimaryButton("Chế độ chia sẻ", systemImage: "location.fill") {
                    selectedPrecision = env.locationService.precision
                    showModeSheet = true
                }
                Button {
                    UsTwoHaptics.light()
                    Task { await env.locationService.refreshPartnerLocation() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.headline)
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(width: 50, height: 50)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(Circle())
                }
                .buttonStyle(UsTwoTactileButtonStyle())
                .accessibilityLabel("Làm mới vị trí")
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(UsTwoTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerLG, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UsTwoTheme.cornerLG, style: .continuous)
                .stroke(UsTwoTheme.divider, lineWidth: 1)
        )
        .shadow(color: UsTwoTheme.cardShadow, radius: 18, x: 0, y: -4)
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
                                UsTwoHaptics.success()
                                showModeSheet = false
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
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
                                    UsTwoHaptics.success()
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
