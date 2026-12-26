import SwiftUI

/// Tab 1: Trang chủ — Strictly aligned with M01 (01-home-camera-chat.png left) & U01–U04, B01, B06.
/// - Header: 2 overlapping 36pt avatars (NO fake online dot!), "An & Bình", single line "313 ngày bên nhau", top-right "..." menu.
/// - Photo first: crisp full-width rounded photo (zero text overlay on photo!). Tap photo -> full-screen viewer.
/// - Below photo: "Bình · 8:12" + Save bookmark icon, serif caption, inline pill "Trả lời Bình…" (or "Nhắn thêm…" if own photo) bound to exact moment.id.
/// - Single clean horizontal action row: Nhớ (heart), Ôm, Hôn, ... (Thêm).
public struct HomeTabView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var selectedCardKey: String = "moment"
    @State private var inlineReplyText = ""
    @State private var inlineReplyMomentId: UUID?
    @State private var inlineReplyError: String?
    @State private var isSendingReply = false
    @State private var fullScreenMoment: MomentItem?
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

    private var activeCardKey: String {
        if visibleCards.contains(selectedCardKey) { return selectedCardKey }
        return visibleCards.first ?? "none"
    }

    private func cardTitle(_ key: String) -> String {
        switch key {
        case "moment": return "Ảnh mới nhất"
        case "mini_map": return "Bản đồ thu nhỏ"
        case "memory": return "Cột mốc"
        case "room": return "Phòng chung"
        default: return "Ảnh mới nhất"
        }
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: UsTwoTheme.spacingMD) {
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
                    }

                    if let banner = env.mutualMissBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "heart.fill")
                                .foregroundStyle(UsTwoTheme.accent)
                            Text(banner)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Spacer()
                            Button { env.mutualMissBanner = nil } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
                            .accessibilityLabel("Đóng thông báo cùng nhớ nhau")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(UsTwoTheme.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM, style: .continuous))
                    }

                    // Header (M01 / U01)
                    headerBar

                    // Optional active partner status line (ONLY when partner shared & unexpired — B01)
                    if let activeStatus = env.activePartnerStatus {
                        partnerStatusLine(activeStatus)
                    }

                    // Main card area (default Photo, or user-selected secondary card, or explicit "Chọn nội dung" if all hidden — U03)
                    if visibleCards.isEmpty {
                        UsTwoEmptyStateView(
                            icon: "rectangle.stack",
                            title: "Bạn đang ẩn tất cả mục Trang chủ",
                            subtitle: "Chọn lại nội dung bạn muốn xem mỗi khi mở UsTwo.",
                            actionTitle: "Chọn nội dung"
                        ) {
                            showCustomizeSheet = true
                        }
                        .usTwoCard()
                    } else if visibleCards.count == 1 {
                        cardView(for: visibleCards[0])
                    } else {
                        TabView(selection: Binding(
                            get: { activeCardKey },
                            set: { selectedCardKey = $0 }
                        )) {
                            ForEach(visibleCards, id: \.self) { card in
                                cardView(for: card)
                                    .tag(card)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                        .frame(minHeight: 490)
                    }

                    // Single clean horizontal Quick-Touch row: Nhớ · Ôm · Hôn · Thêm (M01 / U04)
                    quickTouchRow
                }
                .padding(.horizontal, UsTwoTheme.spacingMD)
                #if USTWO_PREVIEW
                .padding(.top, env.hidePreviewChromeForCapture ? 8 : 44)
                #else
                .padding(.top, 8)
                #endif
                .padding(.bottom, UsTwoTheme.spacingLG)
            }
            .background(UsTwoTheme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                await env.refreshDelta()
            }
            .sheet(isPresented: $showCustomizeSheet) {
                HomeCustomizeSheet()
            }
            .sheet(isPresented: $showStatusSheet) {
                StatusComposerSheet()
            }
            .sheet(isPresented: $showMoreTouches) {
                MoreQuickTouchesSheet()
            }
            .fullScreenCover(item: $fullScreenMoment) { moment in
                MomentFullScreenView(moment: moment)
            }
        }
    }

    // MARK: - M01 Header (36pt overlapping avatars, single day-count line, "..." menu)

    private var headerBar: some View {
        let partnerLabel = env.partnerDisplayLabel
        let selfLabel = env.selfDisplayLabel
        let days = env.couple?.startDate.flatMap {
            CoupleCalendarMath.loveDayCount(
                startDate: $0,
                now: env.clock.now,
                timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
            )
        }

        return HStack(spacing: 12) {
            Button {
                showStatusSheet = true
            } label: {
                HStack(spacing: -10) {
                    AvatarBadgeView(initials: String(selfLabel.prefix(1)), size: 36, accent: UsTwoTheme.accent)
                    AvatarBadgeView(initials: String(partnerLabel.prefix(1)), size: 36, accent: UsTwoTheme.peach)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cập nhật trạng thái của bạn")

            VStack(alignment: .leading, spacing: 2) {
                Text("\(selfLabel) & \(partnerLabel)")
                    .font(.headline)
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)

                if let days {
                    Text("\(days) ngày bên nhau")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(UsTwoTheme.textSecondary)
                } else {
                    Text(env.couple?.relationshipName ?? "Hai đứa mình")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }

            Spacer(minLength: 8)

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
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
            }
            .accessibilityLabel("Menu Trang chủ")
            .accessibilityIdentifier("home_menu_button")
        }
    }

    private func partnerStatusLine(_ status: PartnerStatusDTO) -> some View {
        let text = (status.customText?.isEmpty == false ? status.customText! : status.preset.labelVi)
        let batteryPart: String = {
            guard let bat = status.batteryLevel, bat >= 0 && bat <= 100 else { return "" }
            return " · Pin \(bat)%"
        }()
        return HStack(spacing: 6) {
            Image(systemName: status.preset.symbolName)
                .font(.caption)
                .foregroundStyle(UsTwoTheme.textSecondary)
            Text("\(env.partnerDisplayLabel): \(text)\(batteryPart)")
                .font(.caption)
                .foregroundStyle(UsTwoTheme.textSecondary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Cards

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

    /// M01 Photo First + Below-photo Metadata + Bookmark Save + Inline Reply Field bound to exact moment.id (U02)
    private var latestMomentCard: some View {
        let moment = env.focusedMomentId.flatMap { id in env.moments.first(where: { $0.id == id }) } ?? env.moments.first

        return Group {
            if let moment {
                let isOwnMoment = moment.senderId == env.activeUserId
                let senderName = isOwnMoment ? env.selfDisplayLabel : env.partnerDisplayLabel
                let replyPlaceholder = isOwnMoment ? "Nhắn thêm…" : "Trả lời \(env.partnerDisplayLabel)…"
                let isSaved = env.savedMomentIds.contains(moment.id)

                VStack(alignment: .leading, spacing: 12) {
                    // Clean photo with ZERO text overlay; tap opens full-screen viewer (U02)
                    Button {
                        fullScreenMoment = moment
                    } label: {
                        Color.clear
                            .aspectRatio(0.88, contentMode: .fit)
                            .overlay {
                                MomentImageView(moment: moment)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD, style: .continuous))
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .accessibilityLabel("Ảnh của \(senderName). Chạm để xem lớn.")

                    // Sender · Time + Save bookmark icon (distinct from Nhớ heart!)
                    HStack(alignment: .center) {
                        Text("\(senderName) · \(moment.createdAt.formatted(date: .omitted, time: .shortened))")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        Spacer()
                        Button {
                            env.toggleSaveMoment(moment)
                            UsTwoHaptics.light()
                        } label: {
                            Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                                .font(.body)
                                .foregroundStyle(isSaved ? UsTwoTheme.accent : UsTwoTheme.textPrimary)
                                .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize, alignment: .trailing)
                        }
                        .accessibilityLabel(isSaved ? "Bỏ lưu ảnh" : "Lưu ảnh")
                    }

                    // Editorial serif caption directly below metadata (M01)
                    if let caption = moment.caption, !caption.isEmpty {
                        Text(caption)
                            .font(UsTwoTheme.editorialTitle(21))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Inline reply field directly below caption (binds original moment.id even if new moment arrives — U02/B06)
                    HStack(spacing: 8) {
                        TextField(replyPlaceholder, text: $inlineReplyText)
                            .font(.body)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .onChange(of: inlineReplyText) { _, text in
                                if !text.isEmpty && inlineReplyMomentId == nil {
                                    inlineReplyMomentId = moment.id
                                } else if text.isEmpty {
                                    inlineReplyMomentId = nil
                                }
                            }

                        Button {
                            Task { await sendInlineReply(defaultMoment: moment) }
                        } label: {
                            if isSendingReply {
                                ProgressView()
                                    .frame(width: 36, height: 36)
                            } else {
                                Image(systemName: "paperplane")
                                    .font(.body)
                                    .foregroundStyle(inlineReplyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? UsTwoTheme.textSecondary : UsTwoTheme.accent)
                                    .frame(width: 36, height: 36)
                            }
                        }
                        .disabled(inlineReplyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSendingReply)
                        .accessibilityLabel("Gửi trả lời")
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 6)
                    .frame(minHeight: 46)
                    .background(UsTwoTheme.surfaceElevated)
                    .clipShape(Capsule())

                    if let err = inlineReplyError {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }
            } else {
                UsTwoEmptyStateView(
                    icon: "camera",
                    title: "Gửi ảnh đầu tiên",
                    subtitle: "Chụp một khoảnh khắc nhỏ trong ngày để hiện ngay tại đây.",
                    actionTitle: "Mở máy ảnh"
                ) {
                    env.selectedTab = .capture
                }
                .usTwoCard()
            }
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
                Button("Mở bản đồ") { env.selectedTab = .map }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
            }
            Divider()
            if isAuthorized, let loc {
                Text(loc.placeLabel ?? (loc.precisionLevel == .approximate ? "Vị trí gần đúng" : "Đang chia sẻ vị trí"))
                    .font(.headline)
                if let measured = loc.measuredAt {
                    Text(isFresh ? "Cập nhật lúc \(measured.formatted(date: .omitted, time: .shortened))" : "Lần cuối lúc \(measured.formatted(date: .omitted, time: .shortened))")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                if let dist = LocationPrivacyService.safeDistanceMeters(ownLocation: env.locationService.lastOwnFix, partner: loc, now: env.clock.now) {
                    Text(dist < 1000 ? "Cách nhau khoảng \(Int(dist)) m" : String(format: "Cách nhau khoảng %.1f km", dist / 1000))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                }
            } else {
                Text("\(env.partnerDisplayLabel) chưa chia sẻ vị trí")
                    .font(.body)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            Spacer(minLength: 24)
            UsTwoPrimaryButton("Mở Bản đồ") {
                env.selectedTab = .map
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .usTwoCard()
    }

    private var memoryHighlightCard: some View {
        let start = env.couple?.startDate
        let tz = env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        let days = start.flatMap { CoupleCalendarMath.loveDayCount(startDate: $0, now: env.clock.now, timeZoneIdentifier: tz) }
        let next = days.flatMap { CoupleCalendarMath.nextMilestone(currentDays: $0) }
        let nextAnniv = start.flatMap { CoupleCalendarMath.nextAnniversary(from: $0, now: env.clock.now, timeZoneIdentifier: tz) }

        return VStack(alignment: .leading, spacing: 14) {
            Text("Cột mốc sắp tới")
                .font(UsTwoTheme.editorialTitle(22))
            Divider()
            if let next {
                Text("Còn \(next.daysRemaining) ngày")
                    .font(UsTwoTheme.editorialDisplay(30))
                    .monospacedDigit()
                Text("đến mốc \(next.targetDays) ngày bên nhau")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            } else if let nextAnniv {
                Text("Kỷ niệm năm tiếp theo")
                    .font(.headline)
                Text(nextAnniv.formatted(date: .long, time: .omitted))
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            } else {
                Text("Đặt ngày bắt đầu để tự động tính mốc 100, 365, 1.000 ngày và kỷ niệm hằng năm.")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            Spacer(minLength: 24)
            UsTwoPrimaryButton("Xem Cột mốc") {
                env.navigateToUs(.milestones)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .usTwoCard()
    }

    private var sharedRoomPreviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Phòng chung")
                .font(UsTwoTheme.editorialTitle(22))
            Divider()
            Text("Ghé thăm căn phòng nhỏ, chăm thú cưng và tưới cây cùng \(env.partnerDisplayLabel).")
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textSecondary)
            Spacer(minLength: 24)
            UsTwoPrimaryButton("Mở Phòng chung") {
                env.navigateToUs(.sharedRoom)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .usTwoCard()
    }

    // MARK: - Single Clean Horizontal Quick-Touch Row (M01 / U04)

    private var quickTouchRow: some View {
        VStack(spacing: 0) {
            Divider().padding(.bottom, 8)
            HStack(spacing: 4) {
                quickActionItem(title: "Nhớ", icon: "heart") {
                    Task { await env.sendQuickTouch(kind: "miss") }
                }
                quickActionItem(title: "Ôm", icon: "figure.2.arms.open") {
                    Task { await env.sendQuickTouch(kind: "hug") }
                }
                quickActionItem(title: "Hôn", icon: "mouth") {
                    Task { await env.sendQuickTouch(kind: "kiss") }
                }
                Button {
                    showMoreTouches = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body)
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                }
                .accessibilityLabel("Thêm tương tác")
            }
        }
    }

    private func quickActionItem(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.subheadline)
                Text(title)
                    .font(.subheadline)
            }
            .foregroundStyle(UsTwoTheme.textPrimary)
            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
        }
        .buttonStyle(UsTwoTactileButtonStyle())
    }

    private func sendInlineReply(defaultMoment: MomentItem) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        let trimmed = inlineReplyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Preserve original moment ID the user started replying to (U02 / B06)
        let targetMomentId = inlineReplyMomentId ?? defaultMoment.id
        let replyTargetMsgId = env.messages.first(where: { $0.momentId == targetMomentId })?.id

        isSendingReply = true
        inlineReplyError = nil
        defer { isSendingReply = false }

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
            inlineReplyText = ""
            inlineReplyMomentId = nil
            await env.refreshDelta()
            env.selectedTab = .chat
        case .queuedOffline:
            inlineReplyText = ""
            inlineReplyMomentId = nil
            env.globalBannerMessage = "Đã lưu trả lời để gửi ngay khi có mạng."
        case .failed(let msg):
            inlineReplyError = "Chưa gửi được: \(msg)"
        }
    }
}

/// Reusable authorized moment image loader.
public struct MomentImageView: View {
    @Environment(AppEnvironment.self) private var env
    let moment: MomentItem
    @State private var loadedData: Data?

    public init(moment: MomentItem) {
        self.moment = moment
    }

    public var body: some View {
        Color.clear
            .background(UsTwoTheme.surfaceElevated)
            .overlay {
                if let data = loadedData ?? moment.localThumbnailData ?? env.mediaCache[moment.mediaId],
                   let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .font(.largeTitle)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            .clipped()
            .task(id: moment.mediaId) {
                if loadedData == nil && moment.localThumbnailData == nil {
                    loadedData = await env.loadMediaData(mediaId: moment.mediaId)
                }
            }
    }
}

/// Full-screen photo viewer separating View vs Reply vs Save to Journal (U02 / U28 / B06).
public struct MomentFullScreenView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let moment: MomentItem
    @State private var savedToJournal = false

    public init(moment: MomentItem) {
        self.moment = moment
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer()
                MomentImageView(moment: moment)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Spacer()
                VStack(alignment: .leading, spacing: 10) {
                    let sender = moment.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
                    Text("\(sender) · \(moment.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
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

private struct MoreQuickTouchesSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var customNote = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Gửi ngay") {
                    Button { sendAndClose("heart") } label: { Label("Thả tim", systemImage: "heart") }
                    Button { sendAndClose("poke") } label: { Label("Chọc nhẹ", systemImage: "hand.point.right") }
                    Button { sendAndClose("pat") } label: { Label("Xoa đầu", systemImage: "hand.wave") }
                    Button { sendAndClose("makeup") } label: { Label("Làm hòa nhé", systemImage: "hands.sparkles") }
                }
                Section("Viết lời nhắn") {
                    TextField("Gửi một câu ấm áp cho \(env.partnerDisplayLabel)...", text: $customNote)
                    Button("Gửi lời nhắn") {
                        let note = customNote.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !note.isEmpty else { return }
                        Task {
                            await env.sendQuickTouch(kind: "note", note: note)
                            dismiss()
                        }
                    }
                    .disabled(customNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Section {
                    Button {
                        dismiss()
                        env.navigateToUs(.quickInteractions)
                    } label: {
                        Label("Chạm đồng thời hai máy", systemImage: "hand.tap")
                    }
                }
            }
            .navigationTitle("Thêm tương tác")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
            }
        }
    }

    private func sendAndClose(_ kind: String) {
        Task {
            await env.sendQuickTouch(kind: kind)
            dismiss()
        }
    }
}

private struct HomeCustomizeSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var order: [String] = []
    @State private var hidden: Set<String> = []

    private let labels: [String: String] = [
        "moment": "Ảnh mới nhất",
        "mini_map": "Bản đồ thu nhỏ",
        "memory": "Cột mốc",
        "room": "Phòng chung"
    ]

    var body: some View {
        NavigationStack {
            List {
                Section(footer: Text("Thay đổi này chỉ áp dụng trên máy của bạn, không ảnh hưởng Trang chủ của \(env.partnerDisplayLabel).")) {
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
                Section {
                    Toggle("Ẩn thế giới ảo (Phòng, Thú cưng, Cây)", isOn: Binding(
                        get: { env.viewerOverrides.hideV2World },
                        set: { env.viewerOverrides.hideV2World = $0 }
                    ))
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
