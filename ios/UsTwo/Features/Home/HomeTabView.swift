import SwiftUI

/// Tab 1: Trang chủ — Warm Editorial Keepsake redesign
/// - Editorial Couple Header with overlapping framed avatars, serif title & Love Day pill.
/// - Magazine Polaroid Hero Carousel (Moment, Mini Map, Milestone Ring, Shared Room) + custom pill indicator.
/// - Dual-Presence Status Card (mood, battery indicator, quick status composer).
/// - Sculpted 4-tile Tactile Quick-Touch Dock (Nhớ, Ôm, Hôn, Thêm) with haptics & spring feedback.
public struct HomeTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedCardIndex = 0
    @State private var showCustomizeSheet = false
    @State private var showStatusSheet = false
    @State private var showMoreTouches = false

    private var visibleCards: [String] {
        let base = env.viewerOverrides.homeCardOrder.isEmpty
            ? ["moment", "mini_map", "memory", "room"]
            : env.viewerOverrides.homeCardOrder
        return base.filter { card in
            if env.viewerOverrides.hiddenHomeCards.contains(card) { return false }
            if card == "room" && env.viewerOverrides.hideV2World { return false }
            return true
        }
    }

    private func cardLabel(for key: String) -> String {
        switch key {
        case "moment": return "Khoảnh khắc"
        case "mini_map": return "Bản đồ"
        case "memory": return "Cột mốc"
        case "room": return "Phòng chung"
        default: return "Khoảnh khắc"
        }
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                UsTwoAmbientBackground()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: UsTwoTheme.spacingMD) {
                        if !env.syncEngine.isOnline {
                            OfflineStatusBanner(
                                lastSyncedAt: env.syncEngine.lastSyncedAt,
                                pendingCount: env.syncEngine.pendingOutboxCount
                            ) {
                                Task { await env.syncEngine.flushAllPending(); await env.refreshDelta() }
                            }
                        }

                        if let banner = env.mutualMissBanner {
                            mutualBannerView(banner)
                        }

                        headerBar

                        VStack(spacing: 12) {
                            TabView(selection: $selectedCardIndex) {
                                ForEach(Array(visibleCards.enumerated()), id: \.offset) { idx, card in
                                    cardView(for: card)
                                        .tag(idx)
                                        .padding(.horizontal, 2)
                                }
                            }
                            .tabViewStyle(.page(indexDisplayMode: .never))
                            .frame(height: 392)

                            carouselIndicatorBar
                        }

                        statusStrip

                        quickActionSection
                    }
                    .padding(.horizontal, UsTwoTheme.spacingMD)
                    .padding(.top, 6)
                    .padding(.bottom, UsTwoTheme.spacingXL)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        UsTwoHaptics.light()
                        showCustomizeSheet = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(width: 36, height: 36)
                            .background(UsTwoTheme.surface)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(UsTwoTheme.divider, lineWidth: 1))
                            .shadow(color: UsTwoTheme.cardShadow, radius: 6, y: 2)
                    }
                    .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
                    .accessibilityLabel("Tùy chỉnh Trang chủ")
                }
            }
            .refreshable {
                await env.refreshDelta()
            }
            .sheet(isPresented: $showCustomizeSheet) {
                HomeCustomizeSheet()
            }
            .sheet(isPresented: $showStatusSheet) {
                StatusComposerSheet()
            }
            .confirmationDialog("Thêm tương tác", isPresented: $showMoreTouches) {
                Button("Thả tim") { Task { await env.sendQuickTouch(kind: "heart") } }
                Button("Chọc nhẹ") { Task { await env.sendQuickTouch(kind: "poke") } }
                Button("Xoa đầu") { Task { await env.sendQuickTouch(kind: "pat") } }
                Button("Làm hòa") { Task { await env.sendQuickTouch(kind: "makeup") } }
                Button("Rủ đi chơi") { Task { await env.sendQuickTouch(kind: "date_invite") } }
                Button("Hủy", role: .cancel) {}
            }
        }
    }

    private func mutualBannerView(_ banner: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
            Text(banner)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            Spacer()
            Button {
                env.mutualMissBanner = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
            .accessibilityLabel("Đóng thông báo")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(UsTwoTheme.accentGradient)
        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous))
        .shadow(color: UsTwoTheme.accent.opacity(0.30), radius: 10, y: 4)
    }

    private var headerBar: some View {
        let partnerLabel = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
        let selfLabel = env.couple?.selfDisplayName ?? "Bạn"
        let days = env.couple?.startDate.flatMap {
            CoupleCalendarMath.loveDayCount(
                startDate: $0,
                now: env.clock.now,
                timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
            )
        }

        return HStack(spacing: 12) {
            HStack(spacing: -12) {
                AvatarBadgeView(initials: String(selfLabel.prefix(1)), size: 46, accent: UsTwoTheme.accent)
                AvatarBadgeView(initials: String(partnerLabel.prefix(1)), size: 46, accent: UsTwoTheme.peach, showOnlineDot: true)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("\(selfLabel) & \(partnerLabel)")
                    .font(UsTwoTheme.editorialTitle(21))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)

                if let days {
                    HStack(spacing: 5) {
                        Image(systemName: "heart.fill")
                            .font(.caption2)
                            .foregroundStyle(UsTwoTheme.accent)
                        Text("Ngày thứ \(days) bên nhau")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                } else {
                    Text(env.couple?.relationshipName ?? "Hai đứa mình")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }

            Spacer()

            if let days {
                VStack(spacing: 0) {
                    Text("\(days)")
                        .font(.system(.headline, design: .serif, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("NGÀY")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(UsTwoTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                .shadow(color: UsTwoTheme.cardShadow, radius: 8, y: 3)
            }
        }
        .padding(.top, 2)
    }

    private var carouselIndicatorBar: some View {
        HStack(spacing: 8) {
            ForEach(Array(visibleCards.enumerated()), id: \.offset) { idx, card in
                let isSelected = idx == selectedCardIndex
                Button {
                    UsTwoHaptics.light()
                    if reduceMotion {
                        selectedCardIndex = idx
                    } else {
                        withAnimation(UsTwoTheme.tactileSpring) { selectedCardIndex = idx }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Capsule()
                            .fill(isSelected ? UsTwoTheme.accent : UsTwoTheme.textSecondary.opacity(0.28))
                            .frame(width: isSelected ? 20 : 6, height: 6)
                        if isSelected {
                            Text(cardLabel(for: card))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                    }
                    .padding(.horizontal, isSelected ? 10 : 4)
                    .padding(.vertical, 6)
                    .background(isSelected ? UsTwoTheme.accentSoft : .clear)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Thẻ \(cardLabel(for: card))")
            }
        }
    }

    @ViewBuilder
    private func cardView(for card: String) -> some View {
        switch card {
        case "moment":
            latestMomentCard
        case "mini_map":
            miniMapCard
        case "memory":
            memoryHighlightCard
        case "room":
            sharedRoomPreviewCard
        default:
            latestMomentCard
        }
    }

    private var latestMomentCard: some View {
        let moment = env.focusedMomentId.flatMap { id in env.moments.first(where: { $0.id == id }) } ?? env.moments.first
        let partnerLabel = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
        let selfLabel = env.couple?.selfDisplayName ?? "Bạn"

        return Group {
            if let moment {
                let senderLabel = (moment.senderId == env.activeUserId) ? selfLabel : partnerLabel
                Button {
                    UsTwoHaptics.light()
                    env.replyToMoment(moment)
                } label: {
                    ZStack {
                        if let data = moment.localThumbnailData, let img = UIImage(data: data) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            LinearGradient(
                                colors: [UsTwoTheme.accent.opacity(0.25), UsTwoTheme.peach.opacity(0.20)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            VStack(spacing: 10) {
                                Image(systemName: "photo.fill")
                                    .font(.system(size: 42))
                                    .foregroundStyle(UsTwoTheme.accent)
                                Text(moment.caption ?? "Khoảnh khắc mới nhất")
                                    .font(UsTwoTheme.editorialTitle(20))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal)
                            }
                        }

                        // Dark bottom scrim guarantees >= 7:1 contrast for caption & CTA
                        UsTwoTheme.photoBottomScrim

                        VStack {
                            // Top floating sender & time chip
                            HStack {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(moment.senderId == env.activeUserId ? UsTwoTheme.accent : UsTwoTheme.peach)
                                        .frame(width: 8, height: 8)
                                    Text(senderLabel)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.white)
                                    Text("•")
                                        .foregroundStyle(.white.opacity(0.7))
                                    Text(moment.createdAt.formatted(date: .omitted, time: .shortened))
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(.white.opacity(0.88))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(.black.opacity(0.38))
                                .clipShape(Capsule())

                                Spacer()

                                if moment.allowWidget {
                                    Image(systemName: "sparkles")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(7)
                                        .background(.black.opacity(0.34))
                                        .clipShape(Circle())
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(14)

                            Spacer()

                            // Bottom editorial caption + frosted reply CTA
                            HStack(alignment: .bottom, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    if let caption = moment.caption, !caption.isEmpty {
                                        Text(caption)
                                            .font(UsTwoTheme.editorialTitle(20))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Text(moment.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.82))
                                }
                                Spacer(minLength: 8)
                                HStack(spacing: 5) {
                                    Image(systemName: "arrowshape.turn.up.left.fill")
                                        .font(.caption2.weight(.bold))
                                    Text("Trả lời")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(.white.opacity(0.22))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(.white.opacity(0.38), lineWidth: 1))
                            }
                            .padding(16)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerLG, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: UsTwoTheme.cornerLG, style: .continuous)
                            .stroke(.white.opacity(0.35), lineWidth: 1)
                    )
                    .shadow(color: UsTwoTheme.cardShadow, radius: 18, x: 0, y: 10)
                }
                .buttonStyle(UsTwoTactileButtonStyle())
                .accessibilityLabel("Khoảnh khắc mới nhất của \(senderLabel). Chạm để trả lời trong trò chuyện.")
            } else {
                UsTwoEmptyStateView(
                    icon: "camera.aperture",
                    title: "Gửi khoảnh khắc đầu tiên",
                    subtitle: "Chụp một tấm ảnh nhỏ trong ngày để xuất hiện ngay trên Trang chủ của cả hai.",
                    actionTitle: "Mở máy ảnh"
                ) {
                    env.selectedTab = .capture
                }
                .frame(maxHeight: .infinity)
                .usTwoCard(cornerRadius: UsTwoTheme.cornerLG)
            }
        }
    }

    private var miniMapCard: some View {
        let partnerName = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                UsTwoIconBadge(systemName: "location.fill", tint: UsTwoTheme.sage, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("BẢN ĐỒ THU NHỎ")
                        .font(UsTwoTheme.sectionEyebrow)
                        .tracking(1.0)
                        .foregroundStyle(UsTwoTheme.sage)
                    Text("Vị trí của \(partnerName)")
                        .font(UsTwoTheme.editorialTitle(20))
                }
                Spacer()
            }

            // Styled soft radar visual preview
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [UsTwoTheme.sage.opacity(0.14), UsTwoTheme.surfaceElevated],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Circle()
                    .stroke(UsTwoTheme.sage.opacity(0.22), lineWidth: 1.5)
                    .frame(width: 140, height: 140)
                Circle()
                    .stroke(UsTwoTheme.sage.opacity(0.35), lineWidth: 1.5)
                    .frame(width: 84, height: 84)
                VStack(spacing: 8) {
                    AvatarBadgeView(initials: String(partnerName.prefix(1)), size: 44, accent: UsTwoTheme.peach, showOnlineDot: true)
                    if let loc = env.locationService.partnerLocation, loc.shared, loc.hasFix {
                        Text(loc.placeLabel ?? "Vị trí \(loc.precisionLevel?.titleVi.lowercased() ?? "gần đúng")")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(UsTwoTheme.surface)
                            .clipShape(Capsule())
                            .shadow(color: UsTwoTheme.cardShadow, radius: 4, y: 2)
                    } else {
                        Text("Chưa chia sẻ vị trí")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                if let loc = env.locationService.partnerLocation, loc.shared, let measured = loc.measuredAt {
                    Label("Cập nhật \(measured.formatted(date: .omitted, time: .shortened))", systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                } else {
                    Text("Chủ động bật hoặc dừng bất kỳ lúc nào")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                Spacer()
                Button {
                    UsTwoHaptics.light()
                    env.selectedTab = .map
                } label: {
                    Label("Mở bản đồ", systemImage: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(UsTwoTheme.sage)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(UsTwoTactileButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .usTwoCard(cornerRadius: UsTwoTheme.cornerLG)
    }

    private var memoryHighlightCard: some View {
        let start = env.couple?.startDate
        let days = start.flatMap {
            CoupleCalendarMath.loveDayCount(startDate: $0, now: env.clock.now, timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh")
        }
        let next = days.flatMap { CoupleCalendarMath.nextMilestone(currentDays: $0) }
        let progress: Double = {
            guard let days, let target = next?.targetDays, target > 0 else { return 0.25 }
            return min(1.0, max(0.08, Double(days) / Double(target)))
        }()

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                UsTwoIconBadge(systemName: "sparkles.rectangle.stack.fill", tint: UsTwoTheme.honey, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("KỶ NIỆM & CỘT MỐC")
                        .font(UsTwoTheme.sectionEyebrow)
                        .tracking(1.0)
                        .foregroundStyle(UsTwoTheme.honey)
                    Text("Chặng đường hai đứa")
                        .font(UsTwoTheme.editorialTitle(20))
                }
                Spacer()
            }

            HStack(spacing: 18) {
                ZStack {
                    Circle()
                        .stroke(UsTwoTheme.honey.opacity(0.18), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            LinearGradient(colors: [UsTwoTheme.accent, UsTwoTheme.honey], startPoint: .topLeading, endPoint: .bottomTrailing),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 1) {
                        Text("\(next?.daysRemaining ?? 0)")
                            .font(UsTwoTheme.editorialDisplay(28))
                            .monospacedDigit()
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text("ngày nữa")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .frame(width: 112, height: 112)

                VStack(alignment: .leading, spacing: 6) {
                    if let next {
                        Text("Mốc \(next.targetDays) ngày")
                            .font(UsTwoTheme.editorialTitle(20))
                        Text("Đã lưu \(env.moments.count) khoảnh khắc cùng nhau trong album chung.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineSpacing(2)
                    } else {
                        Text("Đặt ngày bắt đầu")
                            .font(UsTwoTheme.editorialTitle(18))
                        Text("Nhập ngày bắt đầu trong Hai đứa để tự động đếm mốc 100, 365, 1.000 ngày.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
            .frame(maxHeight: .infinity)

            UsTwoPrimaryButton("Mở Nhật ký & Album", systemImage: "book.pages.fill") {
                env.selectedTab = .us
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .usTwoCard(cornerRadius: UsTwoTheme.cornerLG)
    }

    private var sharedRoomPreviewCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                UsTwoIconBadge(systemName: "sofa.fill", tint: UsTwoTheme.plum, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("THẾ GIỚI CHUNG")
                        .font(UsTwoTheme.sectionEyebrow)
                        .tracking(1.0)
                        .foregroundStyle(UsTwoTheme.plum)
                    Text("Góc nhỏ của hai đứa")
                        .font(UsTwoTheme.editorialTitle(20))
                }
                Spacer()
            }

            HStack(spacing: 10) {
                worldMiniPill(icon: "sofa.fill", label: "Phòng chung", tint: UsTwoTheme.plum)
                worldMiniPill(icon: "pawprint.fill", label: "Thú cưng", tint: UsTwoTheme.peach)
                worldMiniPill(icon: "leaf.fill", label: "Cây yêu", tint: UsTwoTheme.sage)
            }
            .frame(maxHeight: .infinity)

            Text("Trang trí phòng, chăm thú cưng, tưới cây tình yêu và chơi các trò chơi mini cùng nhau.")
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textSecondary)
                .lineSpacing(3)

            UsTwoPrimaryButton("Vào thế giới chung", systemImage: "sparkles") {
                env.selectedTab = .us
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .usTwoCard(cornerRadius: UsTwoTheme.cornerLG)
    }

    private func worldMiniPill(icon: String, label: String, tint: Color) -> some View {
        VStack(spacing: 8) {
            UsTwoIconBadge(systemName: icon, tint: tint, size: 44)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(tint.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var statusStrip: some View {
        let partnerName = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
        return HStack(spacing: 12) {
            UsTwoIconBadge(
                systemName: env.partnerStatus?.preset.symbolName ?? "sparkle",
                tint: UsTwoTheme.peach,
                size: 40
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(partnerName)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    if let bat = env.partnerStatus?.batteryLevel {
                        HStack(spacing: 3) {
                            Image(systemName: bat <= 20 ? "battery.25" : "battery.75")
                                .font(.caption2)
                            Text("\(bat)%")
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(bat <= 20 ? UsTwoTheme.statusDanger : UsTwoTheme.sage)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((bat <= 20 ? UsTwoTheme.statusDanger : UsTwoTheme.sage).opacity(0.12))
                        .clipShape(Capsule())
                    }
                }
                if let ps = env.partnerStatus {
                    HStack(spacing: 5) {
                        if let emoji = ps.moodEmoji { Text(emoji) }
                        Text(ps.customText?.isEmpty == false ? ps.customText! : ps.preset.labelVi)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(1)
                    }
                } else {
                    Text("Chưa cập nhật trạng thái")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            Spacer(minLength: 6)
            Button {
                UsTwoHaptics.light()
                showStatusSheet = true
            } label: {
                Text(env.ownStatus?.preset.labelVi ?? "Trạng thái")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(UsTwoTheme.accentSoft)
                    .clipShape(Capsule())
            }
            .buttonStyle(UsTwoTactileButtonStyle())
            .frame(minHeight: UsTwoTheme.minTouchSize)
        }
        .usTwoCard(cornerRadius: 20, padding: 14)
    }

    private var quickActionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("CHẠM NHANH GỬI NGƯỜI ẤY")
                .font(UsTwoTheme.sectionEyebrow)
                .tracking(1.0)
                .foregroundStyle(UsTwoTheme.textSecondary)
                .padding(.leading, 4)

            HStack(spacing: 10) {
                quickTile(
                    title: "Nhớ",
                    icon: "heart.fill",
                    tint: UsTwoTheme.accent,
                    badge: env.todayMissCount > 0 ? "\(env.todayMissCount)" : nil
                ) {
                    UsTwoHaptics.medium()
                    Task { await env.sendQuickTouch(kind: "miss") }
                }
                quickTile(title: "Ôm", icon: "figure.2.arms.open", tint: UsTwoTheme.peach) {
                    UsTwoHaptics.light()
                    Task { await env.sendQuickTouch(kind: "hug") }
                }
                quickTile(title: "Hôn", icon: "mouth.fill", tint: UsTwoTheme.plum) {
                    UsTwoHaptics.light()
                    Task { await env.sendQuickTouch(kind: "kiss") }
                }
                quickTile(title: "Thêm", icon: "sparkles", tint: UsTwoTheme.honey) {
                    UsTwoHaptics.light()
                    showMoreTouches = true
                }
            }
        }
    }

    private func quickTile(title: String, icon: String, tint: Color, badge: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack(alignment: .topTrailing) {
                    Circle()
                        .fill(tint.opacity(0.16))
                        .frame(width: 42, height: 42)
                        .overlay(
                            Image(systemName: icon)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(tint)
                        )
                    if let badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(tint)
                            .clipShape(Capsule())
                            .offset(x: 6, y: -4)
                    }
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
            }
            .frame(maxWidth: .infinity, minHeight: 82)
            .background(UsTwoTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
            .shadow(color: UsTwoTheme.cardShadow, radius: 10, x: 0, y: 4)
        }
        .buttonStyle(UsTwoTactileButtonStyle())
    }
}

private struct StatusComposerSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var preset: StatusPreset = .free
    @State private var customText = ""
    @State private var moodEmoji = "😊"
    @State private var expiresHours = 2

    var body: some View {
        NavigationStack {
            Form {
                Section("Trạng thái nhanh") {
                    Picker("Chọn trạng thái", selection: $preset) {
                        ForEach(StatusPreset.allCases) { p in
                            Label(p.labelVi, systemImage: p.symbolName).tag(p)
                        }
                    }
                    TextField("Lời nhắn ngắn (tùy chọn)", text: $customText)
                    TextField("Biểu tượng cảm xúc", text: $moodEmoji)
                }
                Section("Thời hạn hiển thị") {
                    Picker("Tự ẩn sau", selection: $expiresHours) {
                        Text("1 giờ").tag(1)
                        Text("2 giờ (mặc định)").tag(2)
                        Text("4 giờ").tag(4)
                        Text("8 giờ").tag(8)
                    }
                }
            }
            .navigationTitle("Trạng thái của bạn")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        Task {
                            guard let coupleId = env.couple?.id else { return }
                            let dto = PartnerStatusDTO(
                                preset: preset,
                                customText: customText.isEmpty ? nil : customText,
                                moodEmoji: moodEmoji.isEmpty ? nil : moodEmoji,
                                expiresAt: env.clock.now.addingTimeInterval(Double(expiresHours * 3600)),
                                batteryLevel: env.sharingSettings.shareBattery ? Int(max(0, UIDevice.current.batteryLevel * 100)) : nil,
                                isCharging: env.sharingSettings.shareCharging ? (UIDevice.current.batteryState == .charging) : nil,
                                batteryMeasuredAt: env.sharingSettings.shareBattery ? env.clock.now : nil,
                                activityLabel: nil,
                                lastActiveAt: env.sharingSettings.shareLastActive ? env.clock.now : nil,
                                updatedAt: env.clock.now
                            )
                            env.ownStatus = dto
                            try? await env.gateway.updateOwnStatus(coupleId: coupleId, status: dto)
                            UsTwoHaptics.success()
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

private struct HomeCustomizeSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var order: [String] = []
    @State private var hidden: Set<String> = []

    private let labels: [String: String] = [
        "moment": "Ảnh khoảnh khắc mới nhất",
        "mini_map": "Bản đồ thu nhỏ",
        "memory": "Kỷ niệm & Cột mốc",
        "room": "Căn phòng chung (V2.0)"
    ]

    var body: some View {
        NavigationStack {
            List {
                Section(footer: Text("Thay đổi này chỉ áp dụng trên máy của bạn, không ảnh hưởng Trang chủ của người ấy.")) {
                    ForEach(order, id: \.self) { card in
                        Toggle(labels[card] ?? card, isOn: Binding(
                            get: { !hidden.contains(card) },
                            set: { show in
                                if show { hidden.remove(card) } else { hidden.insert(card) }
                            }
                        ))
                    }
                    .onMove { src, dst in order.move(fromOffsets: src, toOffset: dst) }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Tùy chỉnh Trang chủ")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        env.viewerOverrides.homeCardOrder = order
                        env.viewerOverrides.hiddenHomeCards = Array(hidden)
                        if let cid = env.couple?.id {
                            Task { try? await env.gateway.saveViewerOverrides(coupleId: cid, overrides: env.viewerOverrides) }
                        }
                        UsTwoHaptics.success()
                        dismiss()
                    }
                }
            }
            .onAppear {
                order = env.viewerOverrides.homeCardOrder
                hidden = Set(env.viewerOverrides.hiddenHomeCards)
            }
        }
    }
}
