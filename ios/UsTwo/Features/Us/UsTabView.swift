import AVFoundation
import CoreLocation
import Photos
import SwiftUI
import UIKit
import UserNotifications

/// Tab 5: Hai đứa (B00) — Editorial Scrapbook Hub matching B00-B02-Mockup.png.
/// - Clean light-paper surface (#FFFCFA), wine burgundy serif header (#800F2F) + gear button (Cài đặt).
/// - Borderless profile shortcut row with two overlapping avatars -> Hồ sơ (.profileHub).
/// - Exact 5 full-width hairline rows with 5 bespoke watercolor PNGs:
///   Album ảnh, Nhật ký, Thư (+ unread count badge), Lịch chung, Góc vui.
public struct UsTabView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        @Bindable var bindableEnv = env
        NavigationStack(path: $bindableEnv.usPath) {
            ZStack {
                UsTwoPaperPalette.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // Header: bold serif wine title "Hai đứa" + right gear icon
                        HStack(alignment: .center) {
                            Text("Hai đứa")
                                .font(UsTwoTheme.editorialDisplay(33))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                            Spacer()
                            Button {
                                UsTwoHaptics.light()
                                if env.usPath.last != .settingsHub {
                                    env.usPath.append(.settingsHub)
                                }
                            } label: {
                                Image(systemName: "gearshape")
                                    .font(.system(size: 22, weight: .regular))
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize, alignment: .trailing)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Cài đặt")
                        }
                        .padding(.horizontal, 18)
                        #if USTWO_PREVIEW
                        .padding(.top, env.hidePreviewChromeForCapture ? 6 : 42)
                        #else
                        .padding(.top, 6)
                        #endif
                        .padding(.bottom, 12)

                        // Borderless Profile Row (two overlapping avatars + couple name + "Hồ sơ của hai đứa")
                        NavigationLink(value: UsRoute.profileHub) {
                            HStack(spacing: 14) {
                                HStack(spacing: -12) {
                                    AvatarBadgeView(
                                        initials: String(env.selfDisplayLabel.prefix(1)),
                                        imageData: env.resolvedSelfAvatarData,
                                        size: 58,
                                        accent: UsTwoPaperPalette.wine,
                                        borderColor: UsTwoPaperPalette.background,
                                        borderWidth: 2
                                    )
                                    AvatarBadgeView(
                                        initials: String(env.partnerDisplayLabel.prefix(1)),
                                        imageData: env.resolvedPartnerAvatarData,
                                        size: 58,
                                        accent: UsTwoTheme.sage,
                                        borderColor: UsTwoPaperPalette.background,
                                        borderWidth: 2
                                    )
                                }
                                .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(coupleHeadingTitle)
                                        .font(.system(size: 20, weight: .semibold))
                                        .foregroundStyle(UsTwoPaperPalette.ink)
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text("Hồ sơ của hai đứa")
                                        .font(.system(size: 14, weight: .regular))
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 6)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(UsTwoPaperPalette.secondary.opacity(0.75))
                                    .accessibilityHidden(true)
                            }
                            .padding(.vertical, 10)
                            .frame(minHeight: 78)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 18)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(coupleHeadingTitle), Hồ sơ của hai đứa")

                        // Exact 5 editorial rows separated by hairlines
                        VStack(spacing: 0) {
                            Divider().overlay(UsTwoPaperPalette.divider)

                            NavigationLink(value: UsRoute.albumAndMemoryMap) {
                                UsTwoV6UsRow(
                                    artwork: .album,
                                    title: "Album ảnh",
                                    artworkSize: 96,
                                    artworkColumnWidth: 108,
                                    rowMinHeight: 98,
                                    titleFontSize: 19
                                )
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoPaperPalette.divider)

                            NavigationLink(value: UsRoute.journal) {
                                UsTwoV6UsRow(
                                    artwork: .journal,
                                    title: "Nhật ký",
                                    artworkSize: 96,
                                    artworkColumnWidth: 108,
                                    rowMinHeight: 98,
                                    titleFontSize: 19
                                )
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoPaperPalette.divider)

                            NavigationLink(value: UsRoute.letters) {
                                UsTwoV6UsRow(
                                    artwork: .letters,
                                    title: "Thư",
                                    badgeCount: env.unreadLettersCount,
                                    artworkSize: 96,
                                    artworkColumnWidth: 108,
                                    rowMinHeight: 98,
                                    titleFontSize: 19
                                )
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoPaperPalette.divider)

                            NavigationLink(value: UsRoute.calendarAndLists) {
                                UsTwoV6UsRow(
                                    artwork: .calendar,
                                    title: "Lịch chung",
                                    artworkSize: 96,
                                    artworkColumnWidth: 108,
                                    rowMinHeight: 98,
                                    titleFontSize: 19
                                )
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoPaperPalette.divider)

                            NavigationLink(value: UsRoute.funHub) {
                                UsTwoV6UsRow(
                                    artwork: .fun,
                                    title: "Góc vui",
                                    artworkSize: 96,
                                    artworkColumnWidth: 108,
                                    rowMinHeight: 98,
                                    titleFontSize: 19
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 24)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UsRoute.self) { route in
                destinationView(for: route)
            }
        }
        .preferredColorScheme(.light)
    }

    private var coupleHeadingTitle: String {
        if let name = env.couple?.relationshipName, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            return name
        }
        return "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)"
    }

    // MARK: - Active Route Registry (R01–R11 removed)

    @ViewBuilder
    private func destinationView(for route: UsRoute) -> some View {
        switch route {
        case .albumAndMemoryMap:
            AlbumAndMemoryMapView()
        case .journal:
            JournalView()
        case .letters:
            LettersHubView()
        case .letterDetail(let id):
            LettersHubView()
                .onAppear { env.focusedLetterId = id }
        case .milestones:
            CalendarAndListsView()
        case .sharedDrawing:
            SharedDrawingView()
        case .duoPhoto:
            DuoPhotoView()
        case .savedPlaces:
            SavedPlacesView(showCloseButton: false)
        case .dateAndSleep:
            DateAndSleepView()
        case .calendarAndLists:
            CalendarAndListsView()
        case .dailyQuestion:
            DailyQuestionView()
        case .miniGames:
            MiniGamesHubView()
        case .profileHub:
            ProfileHubView()
        case .widgetAndNotify:
            WidgetAndNotifySettingsView()
        case .privacySettings:
            PrivacySettingsView()
        case .funHub:
            FunHubView()
        case .settingsHub:
            SettingsHubView()
        }
    }
}

/// F01 · Góc vui — Đúng bốn lối vào gọn gàng (Câu hỏi hôm nay, Trò chơi hai người, Bảng vẽ chung, Ảnh đôi mỗi ngày).
public struct FunHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var dailySubtitle = "Cùng trả lời một câu hỏi mới mỗi ngày"

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Divider().overlay(UsTwoPaperPalette.divider)

                    NavigationLink(value: UsRoute.dailyQuestion) {
                        funRow(
                            title: "Câu hỏi hôm nay",
                            subtitle: dailySubtitle,
                            systemImage: "questionmark.bubble"
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(UsTwoPaperPalette.divider)

                    NavigationLink(value: UsRoute.miniGames) {
                        funRow(
                            title: "Trò chơi hai người",
                            subtitle: "Caro, Kéo búa bao, Vẽ và đoán cùng 5 trò khác",
                            systemImage: "gamecontroller"
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(UsTwoPaperPalette.divider)

                    NavigationLink(value: UsRoute.sharedDrawing) {
                        funRow(
                            title: "Bảng vẽ chung",
                            subtitle: "Cùng phác nét trên một khung tranh và lưu vào Album",
                            systemImage: "pencil.and.scribble"
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(UsTwoPaperPalette.divider)

                    NavigationLink(value: UsRoute.duoPhoto) {
                        funRow(
                            title: "Ảnh đôi mỗi ngày",
                            subtitle: "Đặt chủ đề và ghép hai bức ảnh thành khung đôi",
                            systemImage: "rectangle.split.2x1"
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(UsTwoPaperPalette.divider)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .navigationTitle("Góc vui")
        .navigationBarTitleDisplayMode(.large)
        .preferredColorScheme(.light)
        .task {
            guard let cid = env.couple?.id else { return }
            if let q = try? await env.gateway.fetchDailyQuestion(coupleId: cid, date: env.clock.now) {
                if q.revealed {
                    dailySubtitle = "Cả hai đã mở câu trả lời hôm nay"
                } else if q.selfAnswer != nil {
                    dailySubtitle = "Đã có câu trả lời của bạn"
                } else {
                    dailySubtitle = "Cùng trả lời một câu hỏi mới mỗi ngày"
                }
            }
        }
    }

    private func funRow(title: String, subtitle: String, systemImage: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 21, weight: .regular))
                .foregroundStyle(UsTwoPaperPalette.wine)
                .frame(width: 28, alignment: .center)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(UsTwoPaperPalette.ink)
                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(UsTwoPaperPalette.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(UsTwoPaperPalette.secondary.opacity(0.75))
                .accessibilityHidden(true)
        }
        .padding(.vertical, 14)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }
}

/// S01 · Cài đặt — Bố cục sáng, tinh tế theo nhóm (Hồ sơ · Tiện ích · Bảo mật · Thiết bị · Nâng cao · Tài khoản).
public struct SettingsHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showServerSheet = false
    @State private var showGoogleMapsSheet = false
    @State private var showPermissionsSheet = false
    @State private var showSignOutConfirm = false
    @State private var showDisconnectConfirm = false
    @State private var isSigningOut = false
    @State private var isDisconnecting = false
    @State private var accountError: String?

    private var coupleHeadingTitle: String {
        if let name = env.couple?.relationshipName, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            return name
        }
        return "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)"
    }

    private var hasGoogleMapsKey: Bool {
        !env.googleMapsApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    // Đầu trang: Hai chân dung + tên chung + "Hồ sơ, ngày sinh và ảnh bìa" -> S02
                    NavigationLink(value: UsRoute.profileHub) {
                        HStack(spacing: 14) {
                            HStack(spacing: -10) {
                                AvatarBadgeView(
                                    initials: String(env.selfDisplayLabel.prefix(1)),
                                    imageData: env.resolvedSelfAvatarData,
                                    size: 48,
                                    accent: UsTwoPaperPalette.wine,
                                    borderColor: UsTwoPaperPalette.background,
                                    borderWidth: 2
                                )
                                AvatarBadgeView(
                                    initials: String(env.partnerDisplayLabel.prefix(1)),
                                    imageData: env.resolvedPartnerAvatarData,
                                    size: 48,
                                    accent: UsTwoTheme.sage,
                                    borderColor: UsTwoPaperPalette.background,
                                    borderWidth: 2
                                )
                            }
                            .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(coupleHeadingTitle)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(UsTwoPaperPalette.ink)
                                    .lineLimit(2)
                                Text("Hồ sơ, ngày sinh và ảnh bìa")
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(UsTwoPaperPalette.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(UsTwoPaperPalette.secondary.opacity(0.75))
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 12)
                        .frame(minHeight: 68)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            Divider().overlay(UsTwoPaperPalette.divider)
                        }
                    }
                    .buttonStyle(.plain)

                    if let accountError {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Text(accountError)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Spacer()
                            Button("Đóng") { self.accountError = nil }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                        .padding(12)
                        .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // Tiện ích
                    settingsSection("Tiện ích") {
                        NavigationLink(value: UsRoute.widgetAndNotify) {
                            settingsRow(
                                title: "Widget & Thông báo",
                                subtitle: "Màn hình chính và nhắc lịch trên iPhone",
                                systemImage: "square.on.square"
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    // Bảo mật
                    settingsSection("Bảo mật") {
                        NavigationLink(value: UsRoute.privacySettings) {
                            settingsRow(
                                title: "Quyền riêng tư & Khóa \(env.appLock.biometryDisplayName)",
                                subtitle: env.appLock.isLockEnabled ? "Đang bật khóa ứng dụng" : "Biên nhận đã xem, pin và khóa máy",
                                systemImage: "lock.shield"
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    // Thiết bị (S09)
                    settingsSection("Thiết bị") {
                        Button {
                            UsTwoHaptics.light()
                            showPermissionsSheet = true
                        } label: {
                            settingsRow(
                                title: "Quyền trên iPhone",
                                subtitle: "Vị trí, Ảnh, Máy ảnh, Micro và Thông báo",
                                systemImage: "slider.horizontal.3"
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    // Nâng cao (S08 & Máy chủ kết nối)
                    #if !USTWO_PREVIEW
                    settingsSection("Nâng cao") {
                        Button {
                            UsTwoHaptics.light()
                            showGoogleMapsSheet = true
                        } label: {
                            settingsRow(
                                title: "Bản đồ Google Maps",
                                subtitle: hasGoogleMapsKey ? "Đã lưu khóa API trong Keychain" : "Đang dùng bản đồ miễn phí OpenStreetMap",
                                systemImage: "map"
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoPaperPalette.divider)

                        Button {
                            UsTwoHaptics.light()
                            showServerSheet = true
                        } label: {
                            settingsRow(
                                title: "Máy chủ kết nối",
                                subtitle: env.config.supabaseURL?.host() ?? "Chưa cấu hình",
                                systemImage: "server.rack"
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    #endif

                    // Tài khoản (S06 & S07 tách biệt, đặt cuối trang)
                    settingsSection("Tài khoản") {
                        Button {
                            UsTwoHaptics.light()
                            showSignOutConfirm = true
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .font(.system(size: 20, weight: .regular))
                                    .foregroundStyle(UsTwoTheme.statusDanger)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(isSigningOut ? "Đang đăng xuất…" : "Đăng xuất")
                                        .font(.system(size: 16.5, weight: .medium))
                                        .foregroundStyle(UsTwoTheme.statusDanger)
                                    Text("Chỉ thoát khỏi iPhone này, không ngắt kết nối cặp đôi")
                                        .font(.system(size: 13))
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 13)
                            .frame(minHeight: 60)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSigningOut || isDisconnecting)
                        Divider().overlay(UsTwoPaperPalette.divider)

                        Button {
                            UsTwoHaptics.light()
                            showDisconnectConfirm = true
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "heart.slash")
                                    .font(.system(size: 20, weight: .regular))
                                    .foregroundStyle(UsTwoPaperPalette.secondary)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(isDisconnecting ? "Đang ngắt kết nối…" : "Ngắt kết nối cặp đôi")
                                        .font(.system(size: 16.5, weight: .medium))
                                        .foregroundStyle(UsTwoPaperPalette.ink)
                                    Text("Dừng chia sẻ với \(env.partnerDisplayLabel) trên cả hai máy")
                                        .font(.system(size: 13))
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 13)
                            .frame(minHeight: 60)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isSigningOut || isDisconnecting)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
        }
        .navigationTitle("Cài đặt")
        .navigationBarTitleDisplayMode(.large)
        .preferredColorScheme(.light)
        .sheet(isPresented: $showServerSheet) {
            ServerConnectionSheet()
        }
        .sheet(isPresented: $showGoogleMapsSheet) {
            GoogleMapsKeySettingsSheet()
        }
        .sheet(isPresented: $showPermissionsSheet) {
            DevicePermissionsSheet()
        }
        .confirmationDialog("Đăng xuất khỏi iPhone này?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
            Button("Đăng xuất", role: .destructive) {
                guard !isSigningOut else { return }
                isSigningOut = true
                accountError = nil
                Task {
                    await env.signOut()
                    isSigningOut = false
                }
            }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Phiên đăng nhập, bộ nhớ tạm và ảnh widget trên iPhone này sẽ bị xóa. Kết nối cặp đôi với \(env.partnerDisplayLabel) vẫn được giữ nguyên.")
        }
        .confirmationDialog("Ngắt kết nối với \(env.partnerDisplayLabel)?", isPresented: $showDisconnectConfirm, titleVisibility: .visible) {
            Button("Ngắt kết nối", role: .destructive) {
                guard !isDisconnecting else { return }
                isDisconnecting = true
                accountError = nil
                Task {
                    do {
                        try await env.disconnectPair()
                    } catch {
                        accountError = "Chưa thể ngắt kết nối: \(error.localizedDescription)"
                    }
                    isDisconnecting = false
                }
            }
            Button("Giữ kết nối", role: .cancel) {}
        } message: {
            Text("Chia sẻ vị trí, tin nhắn mới, thư hẹn giờ, tiện ích và thông báo giữa hai máy sẽ dừng ngay lập tức. Dữ liệu lịch sử trên máy chủ không bị tự động xóa vĩnh viễn.")
        }
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(UsTwoPaperPalette.secondary)
                .textCase(.uppercase)
            VStack(spacing: 0) {
                Divider().overlay(UsTwoPaperPalette.divider)
                content()
                Divider().overlay(UsTwoPaperPalette.divider)
            }
        }
    }

    private func settingsRow(title: String, subtitle: String? = nil, systemImage: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(UsTwoPaperPalette.ink)
                .frame(width: 26)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16.5, weight: .medium))
                    .foregroundStyle(UsTwoPaperPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(UsTwoPaperPalette.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(UsTwoPaperPalette.secondary.opacity(0.75))
                .accessibilityHidden(true)
        }
        .padding(.vertical, 13)
        .frame(minHeight: subtitle == nil ? 52 : 66)
        .contentShape(Rectangle())
    }
}

/// S08 · Cấu hình khóa Google Maps API (che nội dung, lưu vào Keychain, xác nhận xóa về bản đồ miễn phí).
private struct GoogleMapsKeySettingsSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var draftKey = ""
    @State private var showRemoveConfirm = false
    @State private var errorText: String?

    private var hasExistingKey: Bool {
        !env.googleMapsApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                UsTwoPaperPalette.background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(hasExistingKey
                             ? "Đã lưu khóa Google Maps trong Keychain. Để bảo mật, khóa đã lưu không hiển thị lại."
                             : "Ứng dụng mặc định dùng bản đồ OpenStreetMap miễn phí có nhãn Quần đảo Hoàng Sa và Trường Sa. Bạn có thể nhập khóa Google Maps riêng nếu muốn.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoPaperPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Khóa API mới")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.secondary)
                            SecureField("Nhập khóa Google Maps API…", text: $draftKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(13)
                                .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if let errorText {
                            Text(errorText)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }

                        UsTwoPrimaryButton("Lưu khóa") {
                            let trimmed = draftKey.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard trimmed.count >= 16 else {
                                errorText = "Khóa API có vẻ chưa đầy đủ. Kiểm tra lại rồi thử lưu."
                                return
                            }
                            env.googleMapsApiKey = trimmed
                            UsTwoHaptics.success()
                            dismiss()
                        }

                        if hasExistingKey {
                            Button(role: .destructive) {
                                showRemoveConfirm = true
                            } label: {
                                Text("Xóa khóa và dùng bản đồ miễn phí")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.statusDanger)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Bản đồ Google Maps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
            .confirmationDialog("Xóa khóa Google Maps?", isPresented: $showRemoveConfirm, titleVisibility: .visible) {
                Button("Xóa khóa", role: .destructive) {
                    env.googleMapsApiKey = ""
                    UsTwoHaptics.light()
                    dismiss()
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Ứng dụng sẽ quay về dùng bản đồ OpenStreetMap miễn phí.")
            }
        }
        .preferredColorScheme(.light)
    }
}

/// S09 · Quyền trên iPhone — Hiển thị trung thực trạng thái từng quyền thực sự dùng và tự đọc lại khi quay về ứng dụng.
private struct DevicePermissionsSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var locationStatus: CLAuthorizationStatus = .notDetermined
    @State private var photoStatus: PHAuthorizationStatus = .notDetermined
    @State private var cameraStatus: AVAuthorizationStatus = .notDetermined
    @State private var micStatus: AVAuthorizationStatus = .notDetermined
    @State private var notifyStatus: UNAuthorizationStatus = .notDetermined

    var body: some View {
        NavigationStack {
            ZStack {
                UsTwoPaperPalette.background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("UsTwo chỉ dùng các quyền khi bạn mở đúng tính năng tương ứng. Bạn có thể thay đổi bất cứ lúc nào trong Cài đặt iPhone.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoPaperPalette.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        VStack(spacing: 0) {
                            Divider().overlay(UsTwoPaperPalette.divider)
                            permissionRow(icon: "location", title: "Vị trí", detail: "Bản đồ hai đứa và thời tiết", status: locationLabel)
                            Divider().overlay(UsTwoPaperPalette.divider)
                            permissionRow(icon: "photo.on.rectangle", title: "Thư viện ảnh", detail: "Chọn và lưu ảnh vào Album, Chat, Nhật ký", status: photoLabel)
                            Divider().overlay(UsTwoPaperPalette.divider)
                            permissionRow(icon: "camera", title: "Máy ảnh", detail: "Chụp Khoảnh khắc và chụp ảnh trong Chat", status: avLabel(cameraStatus))
                            Divider().overlay(UsTwoPaperPalette.divider)
                            permissionRow(icon: "mic", title: "Micro", detail: "Tin nhắn thoại và quay video có tiếng", status: avLabel(micStatus))
                            Divider().overlay(UsTwoPaperPalette.divider)
                            permissionRow(icon: "bell", title: "Thông báo", detail: "Nhắc lịch hẹn và ngày kỷ niệm trên máy", status: notifyLabel)
                            Divider().overlay(UsTwoPaperPalette.divider)
                        }

                        UsTwoPrimaryButton("Mở Cài đặt iPhone", systemImage: "gear") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Quyền trên iPhone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
            .task { await refreshStatuses() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await refreshStatuses() }
                }
            }
        }
        .preferredColorScheme(.light)
    }

    private func permissionRow(icon: String, title: String, detail: String, status: (text: String, isGranted: Bool)) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 19))
                .foregroundStyle(UsTwoPaperPalette.wine)
                .frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(UsTwoPaperPalette.ink)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(UsTwoPaperPalette.secondary)
            }
            Spacer(minLength: 8)
            Text(status.text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(status.isGranted ? UsTwoTheme.sage : UsTwoPaperPalette.secondary)
        }
        .padding(.vertical, 12)
        .frame(minHeight: 62)
    }

    private func refreshStatuses() async {
        env.locationService.refreshAuthorizationStatus()
        locationStatus = env.locationService.authorizationStatus
        photoStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
        micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notifyStatus = settings.authorizationStatus
    }

    private var locationLabel: (String, Bool) {
        switch locationStatus {
        case .authorizedAlways: return ("Luôn luôn", true)
        case .authorizedWhenInUse: return ("Khi dùng app", true)
        case .denied: return ("Đã từ chối", false)
        case .restricted: return ("Bị hạn chế", false)
        case .notDetermined: return ("Chưa hỏi", false)
        @unknown default: return ("Chưa rõ", false)
        }
    }

    private var photoLabel: (String, Bool) {
        switch photoStatus {
        case .authorized: return ("Toàn bộ", true)
        case .limited: return ("Giới hạn", true)
        case .denied: return ("Đã từ chối", false)
        case .restricted: return ("Bị hạn chế", false)
        case .notDetermined: return ("Chưa hỏi", false)
        @unknown default: return ("Chưa rõ", false)
        }
    }

    private func avLabel(_ status: AVAuthorizationStatus) -> (String, Bool) {
        switch status {
        case .authorized: return ("Đã cấp", true)
        case .denied: return ("Đã từ chối", false)
        case .restricted: return ("Bị hạn chế", false)
        case .notDetermined: return ("Chưa hỏi", false)
        @unknown default: return ("Chưa rõ", false)
        }
    }

    private var notifyLabel: (String, Bool) {
        switch notifyStatus {
        case .authorized, .provisional, .ephemeral: return ("Đã bật", true)
        case .denied: return ("Đã từ chối", false)
        case .notDetermined: return ("Chưa hỏi", false)
        @unknown default: return ("Chưa rõ", false)
        }
    }
}
