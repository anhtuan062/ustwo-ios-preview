import SwiftUI

/// Tab 5: Hai đứa — Editorial Bento Hub (replaces plain Settings List while preserving all 18 feature routes).
public struct UsTabView: View {
    @Environment(AppEnvironment.self) private var env

    private let twoColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    public var body: some View {
        NavigationStack {
            ZStack {
                UsTwoAmbientBackground()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: UsTwoTheme.spacingLG) {
                        coupleHeroCard
                        memoriesBentoSection
                        interactionsCardSection
                        activitiesCardSection

                        if !env.viewerOverrides.hideV2World {
                            togetherWorldBentoSection
                        }

                        profileAndPrivacySection
                    }
                    .padding(.horizontal, UsTwoTheme.spacingMD)
                    .padding(.top, 8)
                    .padding(.bottom, UsTwoTheme.spacingXL)
                }
            }
            .navigationTitle("Hai đứa")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var coupleHeroCard: some View {
        let selfName = env.couple?.selfDisplayName ?? "Bạn"
        let partnerName = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
        let days = env.couple?.startDate.flatMap {
            CoupleCalendarMath.loveDayCount(
                startDate: $0,
                now: env.clock.now,
                timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
            )
        }

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                HStack(spacing: -14) {
                    AvatarBadgeView(initials: String(selfName.prefix(1)), size: 54, accent: UsTwoTheme.accent)
                    AvatarBadgeView(initials: String(partnerName.prefix(1)), size: 54, accent: UsTwoTheme.peach, showOnlineDot: true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("KHÔNG GIAN CỦA HAI ĐỨA")
                        .font(UsTwoTheme.sectionEyebrow)
                        .tracking(1.0)
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("\(selfName) & \(partnerName)")
                        .font(UsTwoTheme.editorialTitle(22))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1)
                }
                Spacer()
            }

            HStack(spacing: 10) {
                heroMetric(value: days.map { "\($0)" } ?? "—", label: "Ngày yêu", tint: UsTwoTheme.accent)
                heroMetric(value: "\(env.moments.count)", label: "Khoảnh khắc", tint: UsTwoTheme.peach)
                heroMetric(value: "\(env.messages.count)", label: "Tin nhắn", tint: UsTwoTheme.plum)
            }
        }
        .padding(18)
        .background(UsTwoTheme.warmHeroGradient)
        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerLG, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UsTwoTheme.cornerLG, style: .continuous)
                .stroke(UsTwoTheme.accent.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: UsTwoTheme.cardShadow, radius: 16, x: 0, y: 8)
    }

    private func heroMetric(value: String, label: String, tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(UsTwoTheme.editorialTitle(20))
                .monospacedDigit()
                .foregroundStyle(tint)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(UsTwoTheme.surface.opacity(0.88))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var memoriesBentoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            UsTwoSectionHeader(eyebrow: "LƯU GIỮ", title: "Kỷ niệm & Thư")
            LazyVGrid(columns: twoColumns, spacing: 12) {
                NavigationLink { AlbumAndMemoryMapView() } label: {
                    bentoTile(title: "Album & Bản đồ", subtitle: "Ảnh và ghim nơi đã qua", icon: "photo.stack.fill", tint: UsTwoTheme.accent)
                }
                NavigationLink { JournalView() } label: {
                    bentoTile(title: "Nhật ký chung", subtitle: "Ghi chép chuyện hai đứa", icon: "book.pages.fill", tint: UsTwoTheme.honey)
                }
                NavigationLink { LettersHubView() } label: {
                    bentoTile(title: "Thư & Phiếu quà", subtitle: "Hẹn giờ & hộp thời gian", icon: "envelope.open.fill", tint: UsTwoTheme.peach)
                }
                NavigationLink { MilestonesView() } label: {
                    bentoTile(title: "Cột mốc", subtitle: "Đếm ngược ngày kỷ niệm", icon: "calendar.badge.clock", tint: UsTwoTheme.plum)
                }
            }
        }
    }

    private var interactionsCardSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            UsTwoSectionHeader(eyebrow: "KẾT NỐI", title: "Tương tác nhanh")
            VStack(spacing: 0) {
                NavigationLink { QuickInteractionsView() } label: {
                    hubRow(title: "Chạm đồng thời, Nhớ & Chúc ngủ ngon", subtitle: "Gửi tín hiệu tức thì", icon: "hand.tap.fill", tint: UsTwoTheme.accent)
                }
                Divider().padding(.leading, 64)
                NavigationLink { SharedDrawingView() } label: {
                    hubRow(title: "Bảng vẽ chung", subtitle: "Phác họa & gửi làm ảnh kỷ niệm", icon: "pencil.and.scribble", tint: UsTwoTheme.plum)
                }
            }
            .usTwoCard(cornerRadius: 22, padding: 6)
        }
    }

    private var activitiesCardSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            UsTwoSectionHeader(eyebrow: "HẰNG NGÀY", title: "Hoạt động chung")
            VStack(spacing: 0) {
                NavigationLink { DuoPhotoView() } label: {
                    hubRow(title: "Ảnh đôi mỗi ngày", subtitle: "Ghép ảnh hai máy trên thiết bị", icon: "rectangle.split.2x1.fill", tint: UsTwoTheme.peach)
                }
                Divider().padding(.leading, 64)
                NavigationLink { SavedPlacesView() } label: {
                    hubRow(title: "Địa điểm quen thuộc", subtitle: "Quán quen, nhà & nơi hẹn", icon: "mappin.and.ellipse", tint: UsTwoTheme.sage)
                }
                Divider().padding(.leading, 64)
                NavigationLink { DateAndSleepView() } label: {
                    hubRow(title: "Buổi hẹn & Chế độ ngủ", subtitle: "Gợi ý hẹn hò & giờ nghỉ ngơi", icon: "moon.stars.fill", tint: UsTwoTheme.plum)
                }
                Divider().padding(.leading, 64)
                NavigationLink { CalendarAndListsView() } label: {
                    hubRow(title: "Lịch chung, Danh sách, Quỹ & Tổng kết", subtitle: "Mọi kế hoạch trong một nơi", icon: "list.bullet.rectangle.portrait.fill", tint: UsTwoTheme.honey)
                }
            }
            .usTwoCard(cornerRadius: 22, padding: 6)
        }
    }

    private var togetherWorldBentoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            UsTwoSectionHeader(eyebrow: "THẾ GIỚI CHUNG", title: "Góc nhỏ & Trò chơi")
            LazyVGrid(columns: twoColumns, spacing: 12) {
                NavigationLink { SharedRoomView() } label: {
                    bentoTile(title: "Căn phòng chung", subtitle: "Trang trí nội thất", icon: "sofa.fill", tint: UsTwoTheme.plum)
                }
                NavigationLink { VirtualPetView() } label: {
                    bentoTile(title: "Thú cưng chung", subtitle: "Cho ăn & chăm sóc bé", icon: "pawprint.fill", tint: UsTwoTheme.peach)
                }
                NavigationLink { LoveTreeView() } label: {
                    bentoTile(title: "Cây tình yêu & Xu", subtitle: "Tưới cây và xem sổ xu", icon: "leaf.fill", tint: UsTwoTheme.sage)
                }
                NavigationLink { DailyQuestionView() } label: {
                    bentoTile(title: "Câu hỏi ngày", subtitle: "Đáp án kín cho đến khi cả hai trả lời", icon: "questionmark.bubble.fill", tint: UsTwoTheme.honey)
                }
            }
            NavigationLink { MiniGamesHubView() } label: {
                HStack(spacing: 14) {
                    UsTwoIconBadge(systemName: "gamecontroller.fill", tint: UsTwoTheme.accent, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Trò chơi hai người")
                            .font(.headline)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text("Caro, Kéo Búa Bao, Đố vui, Vẽ đoán & Vòng quay")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                .usTwoCard(cornerRadius: 22, padding: 14)
            }
        }
    }

    private var profileAndPrivacySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            UsTwoSectionHeader(eyebrow: "CÀI ĐẶT & AN TOÀN", title: "Hồ sơ & Quyền riêng tư")
            VStack(spacing: 0) {
                NavigationLink { ProfileHubView() } label: {
                    hubRow(title: "Hồ sơ & Ghi chú riêng", subtitle: "Tôi, Người ấy, Hai đứa & Riêng tư", icon: "person.2.fill", tint: UsTwoTheme.accent)
                }
                Divider().padding(.leading, 64)
                NavigationLink { WidgetAndNotifySettingsView() } label: {
                    hubRow(title: "Widget & Thông báo", subtitle: "WidgetKit, Scriptable & UsTwo Notify", icon: "bell.badge.fill", tint: UsTwoTheme.honey)
                }
                Divider().padding(.leading, 64)
                NavigationLink { PrivacySettingsView() } label: {
                    hubRow(title: "Quyền riêng tư, Thiết bị & Khóa", subtitle: "Face ID, thu hồi phiên & quyền chia sẻ", icon: "lock.shield.fill", tint: UsTwoTheme.sage)
                }
            }
            .usTwoCard(cornerRadius: 22, padding: 6)
        }
    }

    private func bentoTile(title: String, subtitle: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                UsTwoIconBadge(systemName: icon, tint: tint, size: 40)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.6))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .usTwoCard(cornerRadius: 22, padding: 14)
    }

    private func hubRow(title: String, subtitle: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            UsTwoIconBadge(systemName: icon, tint: tint, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .multilineTextAlignment(.leading)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.55))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }
}
