import SwiftUI
import UIKit

/// Tab 1: Trang chủ — UsTwo V6 (mockups/01-Trang-chu.png & Section 4.1–4.3, U01–U05, V6-01..V6-09)
/// - Compact header: Serif "Hôm nay" (or "Hôm qua" / date + return-to-today), "N ảnh chưa xem ›" (#8B1125), "..." menu.
/// - Single partner photo frame aligned with thumbnail strip, zero text overlaid on photo.
/// - Author row: real avatar (40pt, tap -> partner info with authorized battery), "Bình · 08:20", unexpired status, bookmark toggle.
/// - Serif caption directly below author row (collapses cleanly if empty).
/// - Horizontal chronological film-strip timeline (oldest left -> newest right) with unseen red dots, selection ring, cursor pagination >60.
/// - Bottom reply pill ("Trả lời Bình…", reaction smiley, send) + burgundy circular reply-camera button.
/// - ZERO quickTouchRow on Home (moved cleanly to Hai đứa -> Góc vui -> Tương tác).
public struct HomeTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedCardKey: String = "moment"
    @State private var primaryImageLoadedMomentId: UUID?
    @State private var primaryVisibleFraction: Double = 1.0
    @State private var visibilityGate = MomentVisibilityGate(requiredSeconds: 1.0)
    @State private var seenTickerTask: Task<Void, Never>?

    @State private var replyTargetMomentId: UUID?
    @State private var inlineReplyError: String?
    @State private var isSendingReply = false
    @State private var reactionToast: String?
    @State private var showReactionPicker = false
    @State private var showCaptionExpanded = false

    @State private var fullScreenMoment: MomentItem?
    @State private var showCustomizeSheet = false
    @State private var showStatusSheet = false
    @State private var showPartnerDetailSheet = false

    private let reactionChoices = ["❤️", "🥰", "😂", "😮", "🥺", "☕️"]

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

    private var activeCardKey: String {
        if visibleCards.contains(selectedCardKey) { return selectedCardKey }
        return visibleCards.first ?? "none"
    }

    /// Chronological partner timeline (oldest left -> newest right) for the bottom film-strip.
    private var chronologicalPartnerMoments: [MomentItem] {
        env.partnerMoments.reversed()
    }

    /// Currently focused partner moment (preserves selection across tab switches & incoming photos).
    private var selectedMoment: MomentItem? {
        if let id = env.selectedHomeMomentId,
           let match = env.partnerMoments.first(where: { $0.id == id }) {
            return match
        }
        return env.partnerMoments.first
    }

    private var isAnySheetObscuring: Bool {
        showCustomizeSheet || showStatusSheet || showPartnerDetailSheet || showReactionPicker
    }

    private func cardTitle(_ key: String) -> String {
        switch key {
        case "moment": return "Hôm nay"
        case "mini_map": return "Bản đồ thu nhỏ"
        case "memory": return "Cột mốc"
        case "room": return "Phòng chung"
        default: return "Hôm nay"
        }
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    if !env.syncEngine.isOnline {
                        OfflineStatusBanner(
                            lastSyncedAt: env.syncEngine.lastSyncedAt,
                            pendingCount: env.syncEngine.pendingOutboxCount
                        ) {
                            Task {
                                await env.syncEngine.flushAllPending(activeSenderId: env.activeUserId)
                                await env.refreshDelta()
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 6)
                    }

                    // V6 Header Bar: "Hôm nay" | "2 ảnh chưa xem ›" | "..."
                    v6HeaderBar
                        .padding(.horizontal, 14)
                        #if USTWO_PREVIEW
                        .padding(.top, env.hidePreviewChromeForCapture ? 6 : 42)
                        #else
                        .padding(.top, 6)
                        #endif
                        .padding(.bottom, 8)

                    if visibleCards.isEmpty {
                        Spacer()
                        UsTwoEmptyStateView(
                            icon: "rectangle.stack",
                            artworkKind: .album,
                            title: "Bạn đang ẩn tất cả mục Trang chủ",
                            subtitle: "Chọn lại nội dung bạn muốn xem mỗi khi mở UsTwo.",
                            actionTitle: "Chọn nội dung"
                        ) {
                            showCustomizeSheet = true
                        }
                        .padding(.horizontal, 16)
                        Spacer()
                    } else if activeCardKey == "moment" {
                        homeMomentStreamContent
                    } else {
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 14) {
                                secondaryCardView(for: activeCardKey)
                            }
                            .padding(.horizontal, 14)
                            .padding(.top, 8)
                            .padding(.bottom, 24)
                        }
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showCustomizeSheet) {
                HomeCustomizeSheet()
            }
            .sheet(isPresented: $showStatusSheet) {
                StatusComposerSheet()
            }
            .sheet(isPresented: $showPartnerDetailSheet) {
                PartnerQuickDetailSheet()
            }
            .fullScreenCover(item: $fullScreenMoment) { moment in
                MomentFullScreenView(moment: moment)
            }
            .onAppear {
                if env.selectedHomeMomentId == nil {
                    env.selectedHomeMomentId = env.partnerMoments.first?.id
                }
                restartSeenQualificationLoop()
            }
            .onDisappear {
                stopSeenQualificationLoop()
            }
            .onChange(of: env.selectedHomeMomentId) { _, newId in
                showCaptionExpanded = false
                if let newId,
                   let match = env.partnerMoments.first(where: { $0.id == newId }),
                   (match.localThumbnailData != nil || env.mediaCache[match.mediaId] != nil) {
                    primaryImageLoadedMomentId = newId
                } else if primaryImageLoadedMomentId != newId {
                    primaryImageLoadedMomentId = nil
                }
                visibilityGate.reset()
                restartSeenQualificationLoop()
            }
            .onChange(of: env.selectedTab) { _, tab in
                if tab == .home {
                    restartSeenQualificationLoop()
                } else {
                    stopSeenQualificationLoop()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    restartSeenQualificationLoop()
                } else {
                    stopSeenQualificationLoop()
                }
            }
            .onChange(of: env.appLock.isUnlocked) { _, unlocked in
                if unlocked {
                    restartSeenQualificationLoop()
                } else {
                    stopSeenQualificationLoop()
                }
            }
            .onChange(of: isAnySheetObscuring) { _, obscured in
                if obscured {
                    visibilityGate.reset()
                }
            }
        }
    }

    // MARK: - V6 Header Bar (01-Trang-chu.png)

    private var v6HeaderBar: some View {
        let dayHeader = formattedDayHeading(for: selectedMoment?.createdAt)
        let isViewingOlderDay = dayHeader != "Hôm nay"

        return HStack(alignment: .center, spacing: 8) {
            Text(dayHeader)
                .font(UsTwoTheme.editorialDisplay(31))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            if isViewingOlderDay, let latest = env.partnerMoments.first {
                Button {
                    UsTwoHaptics.light()
                    selectMoment(latest.id)
                } label: {
                    Text("Về hôm nay")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(UsTwoTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(UsTwoTheme.accentSoft)
                        .clipShape(Capsule())
                }
                .accessibilityLabel("Quay về ảnh mới nhất hôm nay")
            }

            Spacer(minLength: 4)

            // "2 ảnh chưa xem ›" — hidden when 0 (V6 Section 4.1)
            if activeCardKey == "moment", env.unseenPartnerMomentCount > 0 {
                Button {
                    UsTwoHaptics.light()
                    Task {
                        if let targetId = await env.jumpToOldestUnseenPartnerMoment() {
                            selectMoment(targetId)
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("\(env.unseenPartnerMomentCount) ảnh chưa xem")
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home_unseen_button")
                .accessibilityLabel("\(env.unseenPartnerMomentCount) ảnh chưa xem")
            }

            Menu {
                if visibleCards.count > 1 {
                    Section("Chuyển nhanh") {
                        ForEach(visibleCards, id: \.self) { card in
                            Button {
                                selectedCardKey = card
                            } label: {
                                if activeCardKey == card {
                                    Label(cardTitle(card), systemImage: "checkmark")
                                } else {
                                    Text(cardTitle(card))
                                }
                            }
                        }
                    }
                }
                Section {
                    Button {
                        showStatusSheet = true
                    } label: {
                        Label("Trạng thái của tôi", systemImage: "face.smiling")
                    }
                    Button {
                        showCustomizeSheet = true
                    } label: {
                        Label("Tùy chỉnh Trang chủ", systemImage: "slider.horizontal.3")
                    }
                    Button {
                        env.navigateToUs(.settingsHub)
                    } label: {
                        Label("Cài đặt", systemImage: "gearshape")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize, alignment: .trailing)
            }
            .accessibilityLabel("Menu Trang chủ")
            .accessibilityIdentifier("home_menu_button")
        }
    }

    // MARK: - Main Partner Moment Stream (01-Trang-chu.png)

    @ViewBuilder
    private var homeMomentStreamContent: some View {
        if let moment = selectedMoment {
            GeometryReader { outerGeo in
                let availableW = max(280, outerGeo.size.width - 28)
                // Fit hero photo cleanly on 375x812 iPhone XS (~335-350pt) while adapting gracefully on larger screens
                let heroHeight = min(max(availableW * 0.94, 260), max(280, outerGeo.size.height * 0.50))

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        if env.pendingIncomingPartnerCountBanner > 0, let newest = env.partnerMoments.first {
                            Button {
                                env.pendingIncomingPartnerCountBanner = 0
                                selectMoment(newest.id)
                            } label: {
                                HStack(spacing: 6) {
                                    Circle().fill(UsTwoTheme.accent).frame(width: 7, height: 7)
                                    Text("Có \(env.pendingIncomingPartnerCountBanner) ảnh mới từ \(env.partnerDisplayLabel) · Xem ngay")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.accent)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(UsTwoTheme.accentSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }

                        // 1. Hero Partner Photo (aligned edge-to-edge with thumbnail strip, ZERO text overlay)
                        heroPhotoCard(moment: moment, width: availableW, height: heroHeight, viewportFrame: outerGeo.frame(in: .global))

                        // 2. Author Row: Real Avatar + "Bình · 08:20" + Unexpired Status + Bookmark
                        authorRow(for: moment)

                        // 3. Left-aligned Serif Caption (collapses space when empty)
                        if let caption = moment.caption, !caption.isEmpty {
                            Text(caption)
                                .font(UsTwoTheme.editorialTitle(22))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .lineLimit(showCaptionExpanded ? nil : 2)
                                .fixedSize(horizontal: false, vertical: true)
                                .onTapGesture {
                                    withAnimation(reduceMotion ? .none : UsTwoTheme.quickAnimation) {
                                        showCaptionExpanded.toggle()
                                    }
                                }
                        }

                        if let reactionToast {
                            Text(reactionToast)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(UsTwoTheme.accent)
                                .transition(.opacity)
                        }

                        // 4. Horizontal Film-Strip Timeline (oldest left -> newest right)
                        timelineStrip(selectedId: moment.id, containerWidth: availableW)
                            .padding(.top, 2)

                        if showReactionPicker {
                            inlineReactionBar(for: moment)
                                .transition(.opacity)
                        }

                        if let inlineReplyError {
                            Text(inlineReplyError)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                }
                .refreshable {
                    await env.refreshDelta()
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    // 5. Bottom Reply Pill + Burgundy Circular Reply-Camera Button (01-Trang-chu.png)
                    replyComposerBar(for: moment)
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                        .padding(.bottom, 10)
                        .background(UsTwoTheme.background)
                }
            }
        } else {
            // Distinct empty states (V6-09): own-only vs never had photos vs offline
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    let hasOwnOnly = !env.moments.isEmpty && env.partnerMoments.isEmpty
                    UsTwoEmptyStateView(
                        icon: "camera",
                        artworkKind: .album,
                        title: hasOwnOnly
                            ? "Chưa có ảnh mới từ \(env.partnerDisplayLabel)"
                            : "Gửi khoảnh khắc đầu tiên",
                        subtitle: hasOwnOnly
                            ? "Ảnh của bạn đã được lưu gọn trong Album ảnh. Chụp thêm một bức ảnh để chia sẻ nhé."
                            : "Khi \(env.partnerDisplayLabel) gửi ảnh, khoảnh khắc sẽ hiện ngay tại đây theo dòng thời gian.",
                        actionTitle: "Mở máy ảnh"
                    ) {
                        env.cameraReplyContext = nil
                        env.selectedTab = .capture
                    }
                    .padding(.top, 48)
                }
                .padding(.horizontal, 20)
            }
            .refreshable {
                await env.refreshDelta()
            }
        }
    }

    private func heroPhotoCard(moment: MomentItem, width: CGFloat, height: CGFloat, viewportFrame: CGRect) -> some View {
        MomentImageView(moment: moment) { loaded in
            if loaded {
                primaryImageLoadedMomentId = moment.id
            } else if primaryImageLoadedMomentId == moment.id {
                primaryImageLoadedMomentId = nil
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD, style: .continuous))
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        updateVisibleFraction(frame: geo.frame(in: .global), viewportFrame: viewportFrame)
                    }
                    .onChange(of: geo.frame(in: .global).minY) { _, _ in
                        updateVisibleFraction(frame: geo.frame(in: .global), viewportFrame: viewportFrame)
                    }
            }
        )
        .highPriorityGesture(
            TapGesture(count: 2).onEnded {
                // Double tap -> heart reaction on linked message (NEVER opens viewer, NEVER sends QuickTouch)
                UsTwoHaptics.light()
                Task { await sendMomentReaction("❤️", for: moment) }
            }
        )
        .onTapGesture(count: 1) {
            // Single tap -> full-screen zoomable viewer
            fullScreenMoment = moment
        }
        .onLongPressGesture(minimumDuration: 0.45) {
            UsTwoHaptics.light()
            withAnimation(reduceMotion ? .none : UsTwoTheme.quickAnimation) {
                showReactionPicker = true
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 28, coordinateSpace: .local)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) * 1.25 else { return }
                    if value.translation.width < -35 {
                        stepMoment(delta: 1) // swipe left -> newer
                    } else if value.translation.width > 35 {
                        stepMoment(delta: -1) // swipe right -> older
                    }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("home_hero_photo")
        .accessibilityLabel("Ảnh của \(env.partnerDisplayLabel) lúc \(formatTimeHHmm(moment.createdAt)). \(moment.caption ?? "")")
        .accessibilityHint("Chạm một lần để xem lớn, chạm hai lần để thả tim.")
        .accessibilityAction(named: "Xem ảnh lớn") {
            fullScreenMoment = moment
        }
        .accessibilityAction(named: "Thả tim ảnh này") {
            Task { await sendMomentReaction("❤️", for: moment) }
        }
        .accessibilityAction(named: "Chọn cảm xúc") {
            showReactionPicker = true
        }
    }

    private func authorRow(for moment: MomentItem) -> some View {
        let isSaved = env.savedMomentIds.contains(moment.id)
        let partnerName = env.partnerDisplayLabel
        let statusLine = recentPartnerStatusSubtitle(for: moment)

        return HStack(alignment: .center, spacing: 10) {
            Button {
                showPartnerDetailSheet = true
            } label: {
                AvatarBadgeView(
                    initials: String(partnerName.prefix(1)),
                    imageData: env.resolvedPartnerAvatarData,
                    size: 40,
                    accent: UsTwoTheme.accent,
                    borderColor: UsTwoTheme.divider,
                    borderWidth: 1
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thông tin của \(partnerName)")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(partnerName)
                        .font(.system(size: 16, weight: .bold, design: .serif))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1)
                    Text("· \(formatTimeHHmm(moment.createdAt))")
                        .font(.system(size: 15, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }

                if let statusLine {
                    Text(statusLine)
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Button {
                env.toggleSaveMoment(moment)
                UsTwoHaptics.light()
            } label: {
                Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(isSaved ? UsTwoTheme.accent : UsTwoTheme.textPrimary)
                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize, alignment: .trailing)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home_bookmark_button")
            .accessibilityLabel(isSaved ? "Bỏ lưu ảnh" : "Lưu ảnh")
        }
    }

    private func timelineStrip(selectedId: UUID, containerWidth: CGFloat) -> some View {
        let items = chronologicalPartnerMoments
        // Exactly ~5 visible square thumbnails across 347pt on iPhone XS (62pt tile + 8pt spacing)
        let tileSize = min(66, max(58, floor((containerWidth - 32) / 5.0)))

        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    if env.hasMorePartnerMoments {
                        Button {
                            Task { _ = await env.loadMorePartnerMoments() }
                        } label: {
                            VStack(spacing: 5) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(UsTwoTheme.surfaceElevated)
                                        .frame(width: tileSize, height: tileSize)
                                    if env.isLoadingPartnerMomentsPage {
                                        ProgressView()
                                    } else {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .font(.subheadline)
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                }
                                Text("Cũ hơn")
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            Task { _ = await env.loadMorePartnerMoments() }
                        }
                    }

                    ForEach(items) { item in
                        let isSelected = item.id == selectedId
                        let isUnseen = !env.seenMomentIds.contains(item.id)

                        Button {
                            UsTwoHaptics.light()
                            selectMoment(item.id)
                        } label: {
                            VStack(spacing: 5) {
                                ZStack(alignment: .topTrailing) {
                                    // Selection outer burgundy ring with crisp thin paper gap (01-Trang-chu.png)
                                    MomentImageView(moment: item)
                                        .frame(width: tileSize, height: tileSize)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .padding(isSelected ? 2.5 : 0)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                                .stroke(isSelected ? UsTwoTheme.accent : Color.clear, lineWidth: 2)
                                        )

                                    if isUnseen && !isSelected {
                                        Circle()
                                            .fill(UsTwoTheme.accent)
                                            .frame(width: 11, height: 11)
                                            .overlay(Circle().stroke(UsTwoTheme.background, lineWidth: 2))
                                            .offset(x: 2, y: -2)
                                            .accessibilityLabel("Chưa xem")
                                    }
                                }
                                .frame(width: tileSize + 5, height: tileSize + 5)

                                Text(formatTimeHHmm(item.createdAt))
                                    .font(.system(size: 12, weight: isSelected ? .bold : .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(isSelected ? UsTwoTheme.accent : UsTwoTheme.textSecondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                        .accessibilityIdentifier("timeline_thumb_\(formatTimeHHmm(item.createdAt))")
                        .accessibilityLabel("Ảnh lúc \(formatTimeHHmm(item.createdAt))\(isUnseen ? ", chưa xem" : "")\(isSelected ? ", đang chọn" : "")")
                    }
                }
                .padding(.vertical, 2)
            }
            .onAppear {
                proxy.scrollTo(selectedId, anchor: .trailing)
            }
            .onChange(of: selectedId) { _, newId in
                withAnimation(reduceMotion ? .none : UsTwoTheme.quickAnimation) {
                    proxy.scrollTo(newId, anchor: .center)
                }
            }
        }
    }

    private func inlineReactionBar(for moment: MomentItem) -> some View {
        HStack(spacing: 8) {
            ForEach(reactionChoices, id: \.self) { emoji in
                Button {
                    showReactionPicker = false
                    UsTwoHaptics.light()
                    Task { await sendMomentReaction(emoji, for: moment) }
                } label: {
                    Text(emoji)
                        .font(.title3)
                        .frame(width: 40, height: 40)
                        .background(UsTwoTheme.surface)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(UsTwoTheme.divider, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Thả cảm xúc \(emoji)")
            }
            Spacer()
            Button {
                showReactionPicker = false
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("Đóng bảng cảm xúc")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(UsTwoTheme.surfaceElevated)
        .clipShape(Capsule())
    }

    private func replyComposerBar(for moment: MomentItem) -> some View {
        let draftBinding = Binding<String>(
            get: { env.draftRepliesByMomentId[moment.id] ?? "" },
            set: { newVal in
                env.draftRepliesByMomentId[moment.id] = newVal
                if !newVal.isEmpty && replyTargetMomentId == nil {
                    replyTargetMomentId = moment.id
                } else if newVal.isEmpty && replyTargetMomentId == moment.id {
                    replyTargetMomentId = nil
                }
            }
        )
        let currentDraft = draftBinding.wrappedValue
        let canSend = !currentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSendingReply

        return HStack(alignment: .bottom, spacing: 10) {
            HStack(alignment: .center, spacing: 4) {
                TextField("Trả lời \(env.partnerDisplayLabel)...", text: draftBinding, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.system(size: 16))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .padding(.vertical, 10)
                    .accessibilityIdentifier("home_reply_textfield")

                Button {
                    UsTwoHaptics.light()
                    withAnimation(reduceMotion ? .none : UsTwoTheme.quickAnimation) {
                        showReactionPicker.toggle()
                    }
                } label: {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(showReactionPicker ? UsTwoTheme.accent : UsTwoTheme.textPrimary.opacity(0.75))
                        .frame(width: 38, height: 42)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home_reaction_button")
                .accessibilityLabel("Thả cảm xúc vào ảnh này")

                Button {
                    Task { await sendInlineReply(for: moment) }
                } label: {
                    if isSendingReply {
                        ProgressView()
                            .frame(width: 36, height: 42)
                    } else {
                        Image(systemName: "paperplane")
                            .font(.system(size: 19, weight: .regular))
                            .foregroundStyle(canSend ? UsTwoTheme.accent : UsTwoTheme.textPrimary.opacity(0.65))
                            .frame(width: 36, height: 42)
                    }
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityIdentifier("home_send_reply_button")
                .accessibilityLabel("Gửi trả lời ảnh")
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .background(UsTwoTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(UsTwoTheme.divider.opacity(1.4), lineWidth: 1)
            )

            // Burgundy circular Reply-Camera button (01-Trang-chu.png)
            Button {
                UsTwoHaptics.light()
                env.openCameraReply(for: moment)
            } label: {
                Image(systemName: "camera")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(UsTwoTheme.onAccent)
                    .frame(width: 44, height: 44)
                    .background(UsTwoTheme.accent)
                    .clipShape(Circle())
            }
            .buttonStyle(UsTwoTactileButtonStyle())
            .accessibilityIdentifier("home_reply_camera_button")
            .accessibilityLabel("Chụp ảnh đáp lại khoảnh khắc này")
        }
    }

    // MARK: - Secondary Home Cards (Preserved via "..." menu — U03)

    @ViewBuilder
    private func secondaryCardView(for card: String) -> some View {
        switch card {
        case "mini_map":
            miniMapCard
        case "memory":
            memoryHighlightCard
        case "room":
            sharedRoomPreviewCard
        default:
            EmptyView()
        }
    }

    private var miniMapCard: some View {
        let loc = env.locationService.partnerLocation
        let isAuthorized = LocationPrivacyService.isPartnerFixAuthorized(loc, now: env.clock.now)
        let isFresh = LocationPrivacyService.isPartnerFixFresh(loc, now: env.clock.now)

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Bản đồ thu nhỏ")
                    .font(UsTwoTheme.editorialTitle(22))
                Spacer()
                Button("Về ảnh hôm nay") { selectedCardKey = "moment" }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
            }
            Divider()
            if isAuthorized, let loc {
                Text(loc.placeLabel ?? (loc.precisionLevel == .approximate ? "Vị trí gần đúng" : "Đang chia sẻ vị trí"))
                    .font(.headline)
                if let measured = loc.measuredAt {
                    Text(isFresh ? "Cập nhật lúc \(formatTimeHHmm(measured))" : "Lần cuối lúc \(formatTimeHHmm(measured))")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                if let dist = LocationPrivacyService.safeDistanceMeters(ownLocation: env.locationService.lastOwnFix, partner: loc, now: env.clock.now) {
                    Text(dist < 1000 ? "Khoảng \(Int(dist)) m" : String(format: "Khoảng %.1f km", dist / 1000).replacingOccurrences(of: ".", with: ","))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                }
            } else {
                Text("\(env.partnerDisplayLabel) chưa chia sẻ vị trí")
                    .font(.body)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            UsTwoPrimaryButton("Mở Bản đồ") {
                env.selectedTab = .map
            }
        }
        .usTwoCard()
    }

    private var memoryHighlightCard: some View {
        let start = env.couple?.startDate
        let tz = env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        let days = start.flatMap { CoupleCalendarMath.loveDayCount(startDate: $0, now: env.clock.now, timeZoneIdentifier: tz) }
        let next = days.flatMap { CoupleCalendarMath.nextMilestone(currentDays: $0) }

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Cột mốc sắp tới")
                    .font(UsTwoTheme.editorialTitle(22))
                Spacer()
                Button("Về ảnh hôm nay") { selectedCardKey = "moment" }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
            }
            Divider()
            if let next {
                Text("Còn \(next.daysRemaining) ngày")
                    .font(UsTwoTheme.editorialDisplay(30))
                    .monospacedDigit()
                Text("đến mốc \(next.targetDays) ngày bên nhau")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            } else {
                Text("Đặt ngày bắt đầu để theo dõi các mốc 100, 365, 1.000 ngày và kỷ niệm hằng năm.")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            UsTwoPrimaryButton("Xem Cột mốc") {
                env.navigateToUs(.milestones)
            }
        }
        .usTwoCard()
    }

    private var sharedRoomPreviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Phòng chung")
                    .font(UsTwoTheme.editorialTitle(22))
                Spacer()
                Button("Về ảnh hôm nay") { selectedCardKey = "moment" }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
            }
            Divider()
            Text("Ghé thăm căn phòng nhỏ, chăm thú cưng và tưới cây cùng \(env.partnerDisplayLabel).")
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textSecondary)
            UsTwoPrimaryButton("Mở Phòng chung") {
                env.navigateToUs(.sharedRoom)
            }
        }
        .usTwoCard()
    }

    // MARK: - Seen Qualification Loop (1.0s Continuous >=60% Visibility — V6-02 / V6-03 / V6-04)

    private func updateVisibleFraction(frame: CGRect, viewportFrame: CGRect) {
        guard frame.height > 1, viewportFrame.height > 1 else {
            primaryVisibleFraction = 0
            return
        }
        let visibleTop = max(frame.minY, viewportFrame.minY)
        let visibleBottom = min(frame.maxY, viewportFrame.maxY)
        let visibleH = max(0, visibleBottom - visibleTop)
        primaryVisibleFraction = min(1.0, visibleH / frame.height)
    }

    private func restartSeenQualificationLoop() {
        seenTickerTask?.cancel()
        seenTickerTask = Task { @MainActor in
            while !Task.isCancelled {
                evaluateVisibilityNow()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func stopSeenQualificationLoop() {
        seenTickerTask?.cancel()
        seenTickerTask = nil
        visibilityGate.reset()
    }

    @MainActor
    private func evaluateVisibilityNow() {
        guard env.selectedTab == .home, activeCardKey == "moment" else {
            visibilityGate.reset()
            return
        }
        let target = selectedMoment
        let isLoaded = target != nil && primaryImageLoadedMomentId == target?.id
        if let qualifiedId = visibilityGate.evaluate(
            momentId: target?.id,
            imageLoaded: isLoaded,
            isPrimaryOrFullScreen: true,
            appActive: scenePhase == .active,
            isUnlocked: env.appLock.isUnlocked,
            isObscuredBySheet: isAnySheetObscuring,
            visibleFraction: primaryVisibleFraction,
            now: Date()
        ) {
            if !env.seenMomentIds.contains(qualifiedId) {
                Task { await env.commitMomentSeen(qualifiedId) }
            }
        }
    }

    // MARK: - Helpers & Actions

    private func selectMoment(_ id: UUID) {
        env.selectedHomeMomentId = id
        env.focusedMomentId = id
        inlineReplyError = nil
        showReactionPicker = false
    }

    private func stepMoment(delta: Int) {
        let items = chronologicalPartnerMoments
        guard let current = selectedMoment,
              let idx = items.firstIndex(where: { $0.id == current.id }) else { return }
        let nextIdx = idx + delta
        guard items.indices.contains(nextIdx) else { return }
        UsTwoHaptics.light()
        selectMoment(items[nextIdx].id)
    }

    private func formattedDayHeading(for date: Date?) -> String {
        guard let date else { return "Hôm nay" }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        let now = env.clock.now
        if cal.isDate(date, inSameDayAs: now) {
            return "Hôm nay"
        }
        if let yesterday = cal.date(byAdding: .day, value: -1, to: now),
           cal.isDate(date, inSameDayAs: yesterday) {
            return "Hôm qua"
        }
        let day = cal.component(.day, from: date)
        let month = cal.component(.month, from: date)
        return "\(day) tháng \(month)"
    }

    private func formatTimeHHmm(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: date)
    }

    /// Shows partner's live status subtitle ONLY when unexpired AND viewing today's moment (never misattributes current status to an old photo!).
    private func recentPartnerStatusSubtitle(for moment: MomentItem) -> String? {
        guard let st = env.activePartnerStatus else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        guard cal.isDate(moment.createdAt, inSameDayAs: env.clock.now) else { return nil }
        let txt = (st.customText?.isEmpty == false ? st.customText! : st.preset.labelVi)
        return txt
    }

    private func sendMomentReaction(_ emoji: String, for moment: MomentItem) async {
        guard let couple = env.couple else { return }
        guard let linkedMsgId = await env.resolveLinkedMessageId(for: moment) else {
            inlineReplyError = "Không tìm thấy tin nhắn liên kết cho ảnh này."
            return
        }
        do {
            try await env.gateway.reactToMessage(coupleId: couple.id, messageId: linkedMsgId, emoji: emoji)
            await env.refreshDelta()
            withAnimation {
                reactionToast = "Đã thả \(emoji) vào ảnh của \(env.partnerDisplayLabel)"
            }
            try? await Task.sleep(for: .seconds(2))
            withAnimation { reactionToast = nil }
        } catch {
            inlineReplyError = "Chưa gửi được cảm xúc: \(error.localizedDescription)"
        }
    }

    private func sendInlineReply(for moment: MomentItem) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        let targetId = replyTargetMomentId ?? moment.id
        let rawDraft = env.draftRepliesByMomentId[targetId] ?? env.draftRepliesByMomentId[moment.id] ?? ""
        let trimmed = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Guard against recalled target moment (V6 Section 4.3 / V6-06)
        guard let targetMoment = env.partnerMoments.first(where: { $0.id == targetId && $0.recalledAt == nil }) else {
            inlineReplyError = "Ảnh này đã bị thu hồi — nội dung bạn viết vẫn được giữ lại."
            return
        }

        isSendingReply = true
        inlineReplyError = nil
        defer { isSendingReply = false }

        // Resolve real messages.moment_id (even outside latest Chat page — NEVER send replyTo: nil for a moment reply!)
        guard let replyTargetMsgId = await env.resolveLinkedMessageId(for: targetMoment) else {
            inlineReplyError = "Chưa tìm được tin gốc của ảnh (kiểm tra mạng rồi thử lại). Chữ bạn viết vẫn được giữ."
            return
        }

        let outbox = env.syncEngine.enqueueMessage(
            coupleId: couple.id,
            senderId: uid,
            kind: "text",
            body: trimmed,
            replyTo: replyTargetMsgId
        )
        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        switch outcome {
        case .confirmed:
            UsTwoHaptics.success()
            env.draftRepliesByMomentId.removeValue(forKey: targetId)
            replyTargetMomentId = nil
            await env.refreshDelta()
            env.focusedMessageId = replyTargetMsgId
            env.selectedTab = .chat
        case .queuedOffline:
            env.draftRepliesByMomentId.removeValue(forKey: targetId)
            replyTargetMomentId = nil
            env.globalBannerMessage = "Đã lưu trả lời vào hàng đợi — sẽ tự gửi đúng ảnh khi có mạng."
        case .failed(let msg):
            inlineReplyError = "Chưa gửi được: \(msg)"
        }
    }
}

/// Reusable authorized moment image loader with strict mediaId cancellation & stale-result protection (V6 Section 4.2).
public struct MomentImageView: View {
    @Environment(AppEnvironment.self) private var env
    let moment: MomentItem
    let onLoadedChange: ((Bool) -> Void)?
    @State private var loadedData: Data?
    @State private var loadedMediaId: UUID?

    public init(moment: MomentItem, onLoadedChange: ((Bool) -> Void)? = nil) {
        self.moment = moment
        self.onLoadedChange = onLoadedChange
    }

    private var activeData: Data? {
        if loadedMediaId == moment.mediaId, let loadedData { return loadedData }
        if let thumb = moment.localThumbnailData { return thumb }
        return env.mediaCache[moment.mediaId]
    }

    public var body: some View {
        Color.clear
            .background(UsTwoTheme.surfaceElevated)
            .overlay {
                if let data = activeData, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            .clipped()
            .onAppear {
                if activeData != nil { onLoadedChange?(true) }
            }
            .task(id: moment.mediaId) {
                let expectedId = moment.mediaId
                if let existing = moment.localThumbnailData ?? env.mediaCache[expectedId] {
                    loadedMediaId = expectedId
                    loadedData = existing
                    onLoadedChange?(true)
                    return
                }
                loadedData = nil
                loadedMediaId = nil
                onLoadedChange?(false)
                let fetched = await env.loadMediaData(mediaId: expectedId)
                guard !Task.isCancelled, expectedId == moment.mediaId else { return }
                loadedMediaId = expectedId
                loadedData = fetched
                onLoadedChange?(fetched != nil)
            }
    }
}

/// Full-screen zoomable photo viewer separating View vs Reply vs Save to Journal (U02 / U28 / V6-07).
public struct MomentFullScreenView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let moment: MomentItem
    @State private var savedToJournal = false
    @State private var zoomScale: CGFloat = 1.0

    public init(moment: MomentItem) {
        self.moment = moment
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer()
                MomentImageView(moment: moment)
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(zoomScale)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { val in zoomScale = min(max(1.0, val), 3.0) }
                            .onEnded { _ in withAnimation { if zoomScale < 1.15 { zoomScale = 1.0 } } }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Spacer()
                VStack(alignment: .leading, spacing: 10) {
                    let sender = moment.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
                    Text("\(sender) · \(moment.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                    if let caption = moment.caption, !caption.isEmpty {
                        Text(caption)
                            .font(UsTwoTheme.editorialTitle(19))
                            .foregroundStyle(.white)
                    }
                    HStack(spacing: 12) {
                        Button {
                            dismiss()
                            env.replyToMoment(moment)
                        } label: {
                            Label("Trả lời", systemImage: "arrowshape.turn.up.left")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                .background(UsTwoTheme.accent)
                                .foregroundStyle(UsTwoTheme.onAccent)
                                .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                        }

                        Button {
                            Task { await saveAsJournal() }
                        } label: {
                            Label(savedToJournal ? "Đã lưu nhật ký" : "Lưu nhật ký", systemImage: savedToJournal ? "checkmark" : "book")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                .background(.white.opacity(0.16))
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                        }
                        .disabled(savedToJournal)
                    }
                }
                .padding(16)
            }
            .background(Color.black.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(.white)
                }
            }
        }
    }

    private func saveAsJournal() async {
        guard let cid = env.couple?.id, let uid = env.activeUserId else { return }
        let entry = JournalEntryItem(
            id: UUID(), authorId: uid,
            title: moment.caption?.isEmpty == false ? moment.caption! : "Khoảnh khắc đáng nhớ",
            entryDate: moment.createdAt, body: moment.caption ?? "",
            mediaId: moment.mediaId, placeName: nil, isReference: true
        )
        try? await env.gateway.saveJournalEntry(coupleId: cid, entry: entry)
        savedToJournal = true
    }
}

/// Authorized Partner Quick Detail Sheet (opened when tapping partner avatar on Home — V6 Section 4.1 / U04).
/// Preserves authorized battery visibility without cluttering the Home header!
private struct PartnerQuickDetailSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 56,
                            accent: UsTwoTheme.accent
                        )
                        VStack(alignment: .leading, spacing: 4) {
                            Text(env.partnerDisplayLabel)
                                .font(UsTwoTheme.editorialTitle(22))
                            if let st = env.activePartnerStatus {
                                Text(st.customText?.isEmpty == false ? st.customText! : st.preset.labelVi)
                                    .font(.subheadline)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            } else {
                                Text("Chưa đặt trạng thái hiện tại")
                                    .font(.subheadline)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }

                if let st = env.activePartnerStatus, let bat = st.batteryLevel, bat >= 0 && bat <= 100 {
                    Section("Thông tin được chia sẻ") {
                        Label("Pin hiện tại: \(bat)%\(st.isCharging == true ? " (đang sạc)" : "")", systemImage: st.isCharging == true ? "battery.100.bolt" : "battery.75")
                        if let act = st.activityLabel, !act.isEmpty {
                            Label("Hoạt động: \(act)", systemImage: "figure.walk")
                        }
                    }
                }

                Section {
                    Button {
                        dismiss()
                        env.navigateToUs(.profileHub)
                    } label: {
                        Label("Mở hồ sơ của \(env.partnerDisplayLabel)", systemImage: "person.text.rectangle")
                    }
                    Button {
                        dismiss()
                        env.navigateToUs(.quickInteractions)
                    } label: {
                        Label("Gửi tương tác & Chạm đồng thời", systemImage: "hand.tap")
                    }
                }
            }
            .navigationTitle(env.partnerDisplayLabel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }
}

/// Pre-filled Status Composer + Clear option + Sleep reminder entry (U04 / U41 / R09).
public struct StatusComposerSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var preset: StatusPreset = .free
    @State private var customText = ""
    @State private var expiresHours = 2
    @State private var errorMessage: String?

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section("Trạng thái hiện tại của bạn") {
                    Picker("Chọn trạng thái", selection: $preset) {
                        ForEach(StatusPreset.allCases) { p in
                            Label(p.labelVi, systemImage: p.symbolName).tag(p)
                        }
                    }
                    TextField("Lời nhắn ngắn (tùy chọn)", text: $customText)
                }
                Section("Thời hạn hiển thị") {
                    Picker("Tự ẩn sau", selection: $expiresHours) {
                        Text("1 giờ").tag(1)
                        Text("2 giờ").tag(2)
                        Text("4 giờ").tag(4)
                        Text("8 giờ").tag(8)
                    }
                }
                Section("Giờ ngủ & Thức dậy") {
                    NavigationLink { DateAndSleepView(initialMode: .sleep) } label: {
                        Label("Chúc ngủ ngon & Nhắc giờ thức", systemImage: "moon.stars")
                    }
                }
                if env.ownStatus != nil {
                    Section {
                        Button("Xóa trạng thái hiện tại", role: .destructive) {
                            env.ownStatus = nil
                            dismiss()
                        }
                    }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage).font(.footnote).foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }
            }
            .navigationTitle("Trạng thái của tôi")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        Task { await saveStatus() }
                    }
                }
            }
            .onAppear {
                if let existing = env.ownStatus {
                    preset = existing.preset
                    customText = existing.customText ?? ""
                }
            }
        }
    }

    private func saveStatus() async {
        guard let coupleId = env.couple?.id else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let rawBat = UIDevice.current.batteryLevel
        let measuredBattery: Int? = (env.sharingSettings.shareBattery && rawBat >= 0) ? Int(rawBat * 100) : nil
        let dto = PartnerStatusDTO(
            preset: preset,
            customText: customText.trimmingCharacters(in: .whitespaces).isEmpty ? nil : customText.trimmingCharacters(in: .whitespaces),
            moodEmoji: nil,
            expiresAt: env.clock.now.addingTimeInterval(Double(expiresHours * 3600)),
            batteryLevel: measuredBattery,
            isCharging: env.sharingSettings.shareCharging && rawBat >= 0 ? (UIDevice.current.batteryState == .charging) : nil,
            batteryMeasuredAt: measuredBattery != nil ? env.clock.now : nil,
            activityLabel: nil,
            lastActiveAt: env.sharingSettings.shareLastActive ? env.clock.now : nil,
            updatedAt: env.clock.now
        )
        do {
            try await env.gateway.updateOwnStatus(coupleId: coupleId, status: dto)
            env.ownStatus = dto
            UsTwoHaptics.success()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct HomeCustomizeSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var order: [String] = []
    @State private var hidden: Set<String> = []
    @State private var hideV2World = false
    @State private var isSaving = false

    private func titleFor(_ key: String) -> String {
        switch key {
        case "moment": return "Ảnh mới nhất (Hôm nay)"
        case "mini_map": return "Bản đồ thu nhỏ"
        case "memory": return "Cột mốc"
        case "room": return "Phòng chung"
        default: return key
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section(header: Text("Mục trên Trang chủ"), footer: Text("Sắp xếp thứ tự hoặc ẩn bớt mục bạn không dùng.")) {
                    ForEach(order, id: \.self) { key in
                        Toggle(titleFor(key), isOn: Binding(
                            get: { !hidden.contains(key) },
                            set: { show in
                                if show { hidden.remove(key) } else { hidden.insert(key) }
                            }
                        ))
                        .tint(UsTwoTheme.accent)
                    }
                    .onMove { from, to in
                        order.move(fromOffsets: from, toOffset: to)
                    }
                }
                Section("Thế giới chung") {
                    Toggle("Ẩn Phòng chung, Thú cưng và Cây", isOn: $hideV2World)
                        .tint(UsTwoTheme.accent)
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Tùy chỉnh Trang chủ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                }
            }
            .onAppear {
                order = env.viewerOverrides.homeCardOrder.isEmpty
                    ? ["moment", "mini_map", "memory", "room"]
                    : env.viewerOverrides.homeCardOrder
                hidden = Set(env.viewerOverrides.hiddenHomeCards)
                hideV2World = env.viewerOverrides.hideV2World
            }
        }
    }

    private func save() async {
        guard let cid = env.couple?.id else { return }
        isSaving = true
        defer { isSaving = false }
        var updated = env.viewerOverrides
        updated.homeCardOrder = order
        updated.hiddenHomeCards = Array(hidden)
        updated.hideV2World = hideV2World
        try? await env.gateway.saveViewerOverrides(coupleId: cid, overrides: updated)
        env.viewerOverrides = updated
        dismiss()
    }
}
