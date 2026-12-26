import SwiftUI
import UIKit

/// Tab 5: Hai đứa — Editorial M05 Couple Hub (U21–U26 / R01–R18)
/// - Matches M05 faithfully: Serif "Hai đứa" + top-right gear (Cài đặt), clean couple cover photo,
///   centered serif "An & Bình" + tappable "X ngày bên nhau" (Milestones), and 5 hairline rows:
///   Album ảnh, Nhật ký, Thư, Lịch chung, Góc vui.
/// - Preserves 100% of all 18 feature destinations (R01–R18) via typed UsRoute navigation.
public struct UsTabView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        @Bindable var bindableEnv = env
        NavigationStack(path: $bindableEnv.usPath) {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // Top bar: Large serif "Hai đứa" + gear icon (M05)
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
                                    .font(.system(size: 21, weight: .regular))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                            }
                            .accessibilityLabel("Cài đặt")
                        }
                        .padding(.horizontal, 20)
                        #if USTWO_PREVIEW
                        .padding(.top, env.hidePreviewChromeForCapture ? 10 : 42)
                        #else
                        .padding(.top, 10)
                        #endif
                        .padding(.bottom, 16)

                        // Wide couple cover photo (M05 — clean, zero text overlaid on photo)
                        coupleCoverPhoto
                            .padding(.horizontal, 20)

                        // Centered couple title + tappable love day count → Milestones (R04)
                        VStack(spacing: 6) {
                            Text("\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)")
                                .font(UsTwoTheme.editorialTitle(24))
                                .foregroundStyle(UsTwoTheme.textPrimary)

                            Button {
                                env.usPath.append(.milestones)
                            } label: {
                                Text(loveDaysLabel)
                                    .font(.subheadline)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .frame(minHeight: 30)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Mở Cột mốc ngày kỷ niệm")
                        }
                        .padding(.top, 18)
                        .padding(.bottom, 22)

                        // Exact 5 editorial hairline rows (M05)
                        VStack(spacing: 0) {
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.albumAndMemoryMap) {
                                UsTwoHairlineRow(title: "Album ảnh", systemImage: "photo.on.rectangle")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.journal) {
                                UsTwoHairlineRow(title: "Nhật ký", systemImage: "book.closed")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.letters) {
                                UsTwoHairlineRow(
                                    title: "Thư",
                                    systemImage: "envelope",
                                    badgeText: env.unreadLettersCount > 0 ? "\(env.unreadLettersCount)" : nil
                                )
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.calendarAndLists) {
                                UsTwoHairlineRow(title: "Lịch chung", systemImage: "calendar")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.funHub) {
                                UsTwoHairlineRow(title: "Góc vui", systemImage: "sparkles")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 32)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UsRoute.self) { route in
                destinationView(for: route)
            }
        }
    }

    // MARK: - Cover Photo & Love Days

    private var coupleCoverPhoto: some View {
        let coverData = env.moments.first.flatMap { $0.localThumbnailData ?? env.mediaCache[$0.mediaId] }

        return Group {
            if let coverData, let uiImage = UIImage(data: coverData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 200)
                    .clipped()
            } else {
                ZStack {
                    UsTwoTheme.surfaceElevated
                    VStack(spacing: 8) {
                        Image(systemName: "photo")
                            .font(.title2)
                            .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.7))
                        Text("Chụp bức ảnh đầu tiên của hai đứa")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 200)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(UsTwoTheme.divider, lineWidth: 1)
        )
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

/// Góc vui — Editorial sub-hub linking Câu hỏi ngày (M11), Phòng chung (M12), Thú cưng, Cây, Trò chơi, Chạm đồng thời, Bảng vẽ, Ảnh đôi, Buổi hẹn & Ngủ.
public struct FunHubView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    if !env.viewerOverrides.hideV2World {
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
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.miniGames) {
                                UsTwoHairlineRow(
                                    title: "Trò chơi hai người",
                                    subtitle: "Caro, Kéo búa bao, Vẽ đoán, Đố vui & Vòng quay",
                                    systemImage: "gamecontroller"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    sectionGroup(title: "Tương tác & Hẹn hò") {
                        NavigationLink(value: UsRoute.quickInteractions) {
                            UsTwoHairlineRow(
                                title: "Chạm đồng thời",
                                subtitle: "Giữ tay cùng lúc và gửi tín hiệu nhanh",
                                systemImage: "hand.tap"
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(UsTwoTheme.divider)

                        NavigationLink(value: UsRoute.sharedDrawing) {
                            UsTwoHairlineRow(
                                title: "Bảng vẽ chung",
                                subtitle: "Cùng vẽ tự do và gửi thành ảnh kỷ niệm",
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

/// Cài đặt — Editorial settings hub accessed from gear icon in Hai đứa (M05 → M09 / R08 / R16–R18).
public struct SettingsHubView: View {
    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Divider().overlay(UsTwoTheme.divider)

                    NavigationLink(value: UsRoute.profileHub) {
                        UsTwoHairlineRow(
                            title: "Hồ sơ & Ghi chú riêng",
                            subtitle: "Thông tin hai đứa và ghi chú chỉ mình bạn thấy",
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
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
            }
        }
        .navigationTitle("Cài đặt")
        .navigationBarTitleDisplayMode(.large)
    }
}
