import SwiftUI
import UIKit

/// Tab 5: Hai đứa — Clean Archive & Shared Utilities Hub (V10)
/// - Couple cover photo & customizable day counter now live exclusively on Tab 1 (Hôm nay) to eliminate duplication.
/// - Compact top profile bar (avatars + couple name -> Hồ sơ) + top-right gear (Cài đặt).
/// - Exact 5 hairline rows with bespoke painterly editorial illustrations:
///   Album ảnh, Nhật ký, Thư (+ unread badge), Lịch chung, Góc vui.
public struct UsTabView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        @Bindable var bindableEnv = env
        NavigationStack(path: $bindableEnv.usPath) {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // Top bar: Large serif "Hai đứa" + gear icon
                        HStack(alignment: .center) {
                            Text("Hai đứa")
                                .font(UsTwoTheme.editorialDisplay(32))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Spacer()
                            Button {
                                UsTwoHaptics.light()
                                env.usPath.append(.settingsHub)
                            } label: {
                                Image(systemName: "gearshape")
                                    .font(.system(size: 22, weight: .regular))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize, alignment: .trailing)
                            }
                            .accessibilityLabel("Cài đặt")
                        }
                        .padding(.horizontal, 18)
                        #if USTWO_PREVIEW
                        .padding(.top, env.hidePreviewChromeForCapture ? 4 : 42)
                        #else
                        .padding(.top, 4)
                        #endif
                        .padding(.bottom, 10)

                        // Compact Profile Shortcut Bar (no duplicate cover photo or counter!)
                        NavigationLink(value: UsRoute.profileHub) {
                            HStack(spacing: 12) {
                                HStack(spacing: -10) {
                                    AvatarBadgeView(
                                        initials: String(env.selfDisplayLabel.prefix(1)),
                                        imageData: env.resolvedSelfAvatarData,
                                        size: 40,
                                        accent: UsTwoTheme.accent,
                                        borderColor: UsTwoTheme.surface,
                                        borderWidth: 2
                                    )
                                    AvatarBadgeView(
                                        initials: String(env.partnerDisplayLabel.prefix(1)),
                                        imageData: env.resolvedPartnerAvatarData,
                                        size: 40,
                                        accent: UsTwoTheme.sage,
                                        borderColor: UsTwoTheme.surface,
                                        borderWidth: 2
                                    )
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(coupleHeadingTitle)
                                        .font(UsTwoTheme.editorialTitle(19))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                        .lineLimit(1)
                                    Text("Hồ sơ, ngày sinh & ghi chú riêng")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            .usTwoCard(cornerRadius: 16, padding: 14)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 14)

                        // Exact 5 editorial rows with bespoke painterly artwork icons
                        VStack(spacing: 0) {
                            NavigationLink(value: UsRoute.albumAndMemoryMap) {
                                UsTwoV6UsRow(artwork: .album, title: "Album ảnh")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.journal) {
                                UsTwoV6UsRow(artwork: .journal, title: "Nhật ký")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.letters) {
                                UsTwoV6UsRow(artwork: .letters, title: "Thư", badgeCount: env.unreadLettersCount)
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.calendarAndLists) {
                                UsTwoV6UsRow(artwork: .calendar, title: "Lịch chung")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.funHub) {
                                UsTwoV6UsRow(artwork: .fun, title: "Góc vui")
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 28)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UsRoute.self) { route in
                destinationView(for: route)
            }
        }
    }

    private var coupleHeadingTitle: String {
        if let name = env.couple?.relationshipName, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            return name
        }
        return "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)"
    }

    // MARK: - Typed Route Registry (All 18 Destinations R01–R18)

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
        case .quickInteractions:
            QuickInteractionsView()
        case .sharedDrawing:
            SharedDrawingView()
        case .duoPhoto:
            DuoPhotoView()
        case .savedPlaces:
            SavedPlacesView()
        case .dateAndSleep:
            DateAndSleepView()
        case .calendarAndLists:
            CalendarAndListsView()
        case .sharedRoom:
            SharedRoomView()
        case .virtualPet:
            VirtualPetView()
        case .loveTree:
            LoveTreeView()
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

/// Góc vui — Tối gọn các mục giải trí và tương tác của hai đứa.
public struct FunHubView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    sectionGroup(title: "Chơi cùng nhau") {
                        NavigationLink(value: UsRoute.dailyQuestion) {
                            UsTwoHairlineRow(title: "Câu hỏi hôm nay", systemImage: "questionmark.bubble")
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        NavigationLink(value: UsRoute.miniGames) {
                            UsTwoHairlineRow(title: "Trò chơi hai người", systemImage: "gamecontroller")
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        NavigationLink(value: UsRoute.sharedDrawing) {
                            UsTwoHairlineRow(title: "Bảng vẽ chung", systemImage: "pencil.and.scribble")
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        NavigationLink(value: UsRoute.duoPhoto) {
                            UsTwoHairlineRow(title: "Ảnh đôi mỗi ngày", systemImage: "rectangle.split.2x1")
                        }
                        .buttonStyle(.plain)
                    }

                    sectionGroup(title: "Kết nối & Thư giãn") {
                        NavigationLink(value: UsRoute.quickInteractions) {
                            UsTwoHairlineRow(title: "Tương tác nhanh", systemImage: "hand.tap")
                        }
                        .buttonStyle(.plain)

                        if !env.viewerOverrides.hideV2World {
                            Divider().overlay(UsTwoTheme.divider)
                            NavigationLink(value: UsRoute.sharedRoom) {
                                UsTwoHairlineRow(title: "Phòng chung", systemImage: "house")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.virtualPet) {
                                UsTwoHairlineRow(title: "Thú cưng", systemImage: "pawprint")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.loveTree) {
                                UsTwoHairlineRow(title: "Cây tình yêu", systemImage: "leaf")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
        }
        .navigationTitle("Góc vui")
        .navigationBarTitleDisplayMode(.large)
    }

    private func sectionGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textSecondary)
                .textCase(.uppercase)
            VStack(spacing: 0) {
                Divider().overlay(UsTwoTheme.divider)
                content()
                Divider().overlay(UsTwoTheme.divider)
            }
        }
    }
}

/// Cài đặt — Tối gọn, phân nhóm rõ ràng, truy cập Đăng xuất ngay không cần đi sâu nhiều lớp.
public struct SettingsHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showServerSheet = false
    @State private var showMapsKeySheet = false
    @State private var showSignOutConfirm = false
    @State private var showDisconnectConfirm = false
    @State private var mapsKeyInput = ""

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    // Quick Profile Card
                    NavigationLink(value: UsRoute.profileHub) {
                        HStack(spacing: 14) {
                            AvatarBadgeView(
                                initials: String(env.selfDisplayLabel.prefix(1)),
                                imageData: env.resolvedSelfAvatarData,
                                size: 52,
                                accent: UsTwoTheme.accent
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                Text(env.selfDisplayLabel)
                                    .font(UsTwoTheme.editorialTitle(20))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Text("Hồ sơ, ngày sinh & ảnh bìa")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        .usTwoCard(cornerRadius: 16, padding: 14)
                    }
                    .buttonStyle(.plain)

                    // Group 1: App Preferences
                    settingsGroup("Ứng dụng") {
                        NavigationLink(value: UsRoute.widgetAndNotify) {
                            UsTwoHairlineRow(
                                title: "Widget & Thông báo",
                                systemImage: "square.on.square"
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        NavigationLink(value: UsRoute.privacySettings) {
                            UsTwoHairlineRow(
                                title: "Quyền riêng tư & Khóa Face ID",
                                systemImage: "lock.shield"
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    // Group 2: Map & Server
                    #if !USTWO_PREVIEW
                    settingsGroup("Kết nối & Bản đồ") {
                        Button {
                            mapsKeyInput = env.googleMapsApiKey
                            showMapsKeySheet = true
                        } label: {
                            UsTwoHairlineRow(
                                title: "Bản đồ Google Maps",
                                subtitle: env.googleMapsApiKey.isEmpty ? "Đang dùng bản đồ Việt Nam miễn phí" : "Đã gắn Google Maps API Key",
                                systemImage: "map"
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        Button {
                            showServerSheet = true
                        } label: {
                            UsTwoHairlineRow(
                                title: "Máy chủ kết nối",
                                subtitle: env.config.supabaseURL?.host() ?? "Chưa cấu hình",
                                systemImage: "server.rack"
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    #endif

                    // Group 3: Account & Device
                    settingsGroup("Tài khoản") {
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            UsTwoHairlineRow(
                                title: "Cài đặt quyền trên iPhone",
                                systemImage: "gear"
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        Button {
                            showSignOutConfirm = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .font(.body)
                                    .foregroundStyle(UsTwoTheme.statusDanger)
                                    .frame(width: 24)
                                Text("Đăng xuất")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.statusDanger)
                                Spacer()
                            }
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        Button {
                            showDisconnectConfirm = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "heart.slash")
                                    .font(.body)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .frame(width: 24)
                                Text("Ngắt kết nối cặp đôi")
                                    .font(.body)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                Spacer()
                            }
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
        }
        .navigationTitle("Cài đặt")
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: $showServerSheet) {
            ServerConnectionSheet()
        }
        .sheet(isPresented: $showMapsKeySheet) {
            NavigationStack {
                Form {
                    Section(
                        header: Text("Google Maps JavaScript API Key (tùy chọn)"),
                        footer: Text("Nếu bỏ trống, tab Bản đồ vẫn chạy miễn phí bằng bản đồ đường phố Việt Nam (OSM) có sẵn Quần đảo Hoàng Sa & Trường Sa và nút Chỉ đường mở Google Maps.")
                    ) {
                        TextField("AIzaSy...", text: $mapsKeyInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.footnote.monospaced())
                    }
                    Section {
                        Button("Lưu") {
                            env.googleMapsApiKey = mapsKeyInput
                            showMapsKeySheet = false
                        }
                        .foregroundStyle(UsTwoTheme.accent)
                        if !env.googleMapsApiKey.isEmpty {
                            Button("Xóa khóa (dùng bản đồ miễn phí)", role: .destructive) {
                                env.googleMapsApiKey = ""
                                mapsKeyInput = ""
                                showMapsKeySheet = false
                            }
                        }
                    }
                }
                .navigationTitle("Bản đồ Google Maps")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Đóng") { showMapsKeySheet = false }
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .confirmationDialog("Đăng xuất tài khoản?", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
            Button("Đăng xuất", role: .destructive) {
                Task { await env.signOut() }
            }
            Button("Hủy", role: .cancel) {}
        }
        .confirmationDialog("Ngắt kết nối cặp đôi?", isPresented: $showDisconnectConfirm, titleVisibility: .visible) {
            Button("Xác nhận ngắt kết nối", role: .destructive) {
                Task { try? await env.disconnectPair() }
            }
            Button("Giữ kết nối", role: .cancel) {}
        }
    }

    private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textSecondary)
                .textCase(.uppercase)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                content()
            }
            .padding(.horizontal, 14)
            .background(UsTwoTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
        }
    }
}
