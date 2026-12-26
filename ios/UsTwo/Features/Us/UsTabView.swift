import PhotosUI
import SwiftUI
import UIKit

/// Tab 5: Hai đứa — UsTwo V6 Editorial Couple Hub (mockups/05-Hai-dua.png & Section 5.4, U21–U26, R01–R18)
/// - Large serif "Hai đứa" + top-right gear (Cài đặt).
/// - Wide ~60% height/width rounded couple cover photo (INDEPENDENT of moments.first; editable & persisted via couples.cover_media_id!).
/// - Centered bold serif "An & Bình" + thin heart + burgundy "313 ngày bên nhau ›" tapping to Milestones.
/// - Exact 5 hairline rows with 5 bespoke painterly editorial illustrations:
///   Album ảnh, Nhật ký, Thư (+ unread badge), Lịch chung, Góc vui.
public struct UsTabView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var isUpdatingCover = false
    @State private var coverError: String?

    public var body: some View {
        @Bindable var bindableEnv = env
        NavigationStack(path: $bindableEnv.usPath) {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // Top bar: Large serif "Hai đứa" + gear icon (05-Hai-dua.png)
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
                        .padding(.bottom, 8)

                        // Independent couple cover photo (~60% aspect ratio, ZERO text overlay — 05-Hai-dua.png)
                        coupleCoverPhoto
                            .padding(.horizontal, 18)

                        if let coverError {
                            Text(coverError)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                                .padding(.top, 6)
                        }

                        // Centered couple title + thin heart + burgundy love day count -> Milestones (05-Hai-dua.png)
                        VStack(spacing: 4) {
                            Text(coupleHeadingTitle)
                                .font(UsTwoTheme.editorialDisplay(26))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .multilineTextAlignment(.center)

                            Button {
                                UsTwoHaptics.light()
                                env.usPath.append(.milestones)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "heart")
                                        .font(.system(size: 14, weight: .medium))
                                    Text(loveDaysLabel)
                                        .font(.system(size: 15, weight: .medium))
                                        .monospacedDigit()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(minHeight: 30)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Mở Cột mốc ngày kỷ niệm")
                        }
                        .padding(.top, 10)
                        .padding(.bottom, 10)

                        // Exact 5 editorial rows with bespoke painterly artwork icons (05-Hai-dua.png)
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
                            coverError = error.localizedDescription
                        }
                    }
                }
            }
        }
    }

    // MARK: - Independent Couple Cover Photo (NEVER auto-overwritten by moments.first!)

    private var coupleHeadingTitle: String {
        if let name = env.couple?.relationshipName, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            return name
        }
        return "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)"
    }

    private var coupleCoverPhoto: some View {
        let coverData = env.resolvedCoupleCoverData

        return PhotosPicker(selection: $coverPickerItem, matching: .images) {
            Color.clear
                .aspectRatio(1.78, contentMode: .fit)
                .background(UsTwoTheme.surfaceElevated)
                .overlay {
                    if let coverData, let uiImage = UIImage(data: coverData) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        VStack(spacing: 8) {
                            UsTwoV6ArtworkIcon(kind: .album, size: 46)
                            Text("Chạm để chọn ảnh bìa của hai đứa")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                }
                .overlay {
                    if isUpdatingCover {
                        Color.black.opacity(0.35)
                        ProgressView().tint(.white)
                    }
                }
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ảnh bìa của hai đứa. Chạm để đổi ảnh bìa.")
    }

    private var loveDaysLabel: String {
        guard let start = env.couple?.startDate,
              let days = CoupleCalendarMath.loveDayCount(
                  startDate: start,
                  now: env.clock.now,
                  timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
              ) else {
            return "Đặt ngày bắt đầu"
        }
        return "\(days) ngày bên nhau"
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
            MilestonesView()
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

/// Góc vui — Editorial sub-hub linking Câu hỏi hôm nay, Trò chơi (8 games), Tương tác & Chạm đồng thời (R05),
/// Bảng vẽ chung (R06), Phòng chung (R11–R13), Ảnh đôi (R07) & Buổi hẹn (R09).
public struct FunHubView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    sectionGroup(title: "Góc nhỏ của hai đứa") {
                        NavigationLink(value: UsRoute.dailyQuestion) {
                            UsTwoHairlineRow(
                                title: "Câu hỏi hôm nay",
                                subtitle: "Cùng mở khi cả hai đã trả lời",
                                systemImage: "questionmark.bubble"
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        NavigationLink(value: UsRoute.miniGames) {
                            UsTwoHairlineRow(
                                title: "Trò chơi hai người",
                                subtitle: "Caro, Kéo búa bao, Vẽ đoán, Đố vui & Vòng quay",
                                systemImage: "gamecontroller"
                            )
                        }
                        .buttonStyle(.plain)

                        if !env.viewerOverrides.hideV2World {
                            Divider().overlay(UsTwoTheme.divider)
                            NavigationLink(value: UsRoute.sharedRoom) {
                                UsTwoHairlineRow(
                                    title: "Phòng chung",
                                    subtitle: "Thú cưng, cây và góc nhỏ trang trí",
                                    systemImage: "house"
                                )
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.virtualPet) {
                                UsTwoHairlineRow(
                                    title: "Thú cưng",
                                    subtitle: "Cho ăn và chăm sóc cùng nhau",
                                    systemImage: "pawprint"
                                )
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.loveTree) {
                                UsTwoHairlineRow(
                                    title: "Cây tình yêu",
                                    subtitle: "Tưới cây mỗi ngày và xem xu chung",
                                    systemImage: "leaf"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    sectionGroup(title: "Tương tác & Cùng làm") {
                        NavigationLink(value: UsRoute.quickInteractions) {
                            UsTwoHairlineRow(
                                title: "Tương tác & Chạm đồng thời",
                                subtitle: "Nhớ, Ôm, Hôn, lời nhắn và giữ tay cùng lúc",
                                systemImage: "hand.tap"
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        NavigationLink(value: UsRoute.sharedDrawing) {
                            UsTwoHairlineRow(
                                title: "Bảng vẽ chung",
                                subtitle: "Cùng vẽ tự do và lưu vào album ảnh",
                                systemImage: "pencil.and.scribble"
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        NavigationLink(value: UsRoute.duoPhoto) {
                            UsTwoHairlineRow(
                                title: "Ảnh đôi mỗi ngày",
                                subtitle: "Mỗi người một nửa khung hình",
                                systemImage: "rectangle.split.2x1"
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        NavigationLink(value: UsRoute.dateAndSleep) {
                            UsTwoHairlineRow(
                                title: "Buổi hẹn & Chế độ ngủ",
                                subtitle: "Kế hoạch hẹn hò và lời chúc ngủ ngon",
                                systemImage: "moon.stars"
                            )
                        }
                        .buttonStyle(.plain)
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

/// Cài đặt — Editorial settings hub accessed from gear icon in Hai đứa (05-Hai-dua.png -> R08 / R16–R18).
public struct SettingsHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var showServerSheet = false

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Divider().overlay(UsTwoTheme.divider)

                    NavigationLink(value: UsRoute.profileHub) {
                        UsTwoHairlineRow(
                            title: "Hồ sơ & Ghi chú riêng",
                            subtitle: "Ảnh đại diện, ảnh bìa, thông tin hai đứa và ghi chú riêng",
                            systemImage: "person.2"
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(UsTwoTheme.divider)

                    NavigationLink(value: UsRoute.widgetAndNotify) {
                        UsTwoHairlineRow(
                            title: "Ảnh trên widget & Thông báo",
                            subtitle: "Widget iPhone, Scriptable và UsTwo Notify",
                            systemImage: "square.on.square"
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(UsTwoTheme.divider)

                    NavigationLink(value: UsRoute.savedPlaces) {
                        UsTwoHairlineRow(
                            title: "Địa điểm quen thuộc",
                            subtitle: "Nhà, quán quen và thông báo đến/rời",
                            systemImage: "mappin.and.ellipse"
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(UsTwoTheme.divider)

                    NavigationLink(value: UsRoute.privacySettings) {
                        UsTwoHairlineRow(
                            title: "Quyền riêng tư & Thiết bị",
                            subtitle: "Khóa Face ID, trạng thái chia sẻ và phiên đăng nhập",
                            systemImage: "lock.shield"
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(UsTwoTheme.divider)

                    #if !USTWO_PREVIEW
                    Button {
                        showServerSheet = true
                    } label: {
                        UsTwoHairlineRow(
                            title: "Máy chủ kết nối",
                            subtitle: env.config.supabaseURL?.host() ?? "Chưa cấu hình máy chủ Supabase",
                            systemImage: "server.rack"
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(UsTwoTheme.divider)
                    #endif
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
            }
        }
        .navigationTitle("Cài đặt")
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: $showServerSheet) {
            ServerConnectionSheet()
        }
    }
}
