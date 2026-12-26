import PhotosUI
import SwiftUI
import UIKit

/// Tab 4: Chat — UsTwo V6 1-1 Messaging (mockups/04-Chat.png & Section 5.3, U16–U20, V6-13, V6-15)
/// - Fixed top header: real partner avatar, serif name, unexpired status, search & "..." menu (zero Back button, zero fake online dot).
/// - Warm paper canvas (#FCF8F3), beige incoming (#F2E7DC) & wine-burgundy outgoing (#8B1125) grouped bubbles with last-in-group tail.
/// - Unified photo+caption bubble, seamlessly attached blush quote card above reply bubble (tap jumps to original!),
///   espresso circular play button + waveform voice bubble + duration, honest "Đã xem" receipt.
/// - Composer: outlined (+) circle, white capsule "Tin nhắn" with smiley inside, solid burgundy circular Mic/Send button.
public struct ChatTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase

    @State private var draftText = ""
    @State private var searchText = ""
    @State private var showSearch = false
    @State private var searchMatchIndex = 0
    @State private var highlightedMessageId: UUID?
    @State private var pinnedBannerIndex = 0
    @State private var scrollTargetId: UUID?
    @State private var actionOverlayMessage: ChatMessageItem?
    @State private var showPlusSheet = false
    @State private var showStickerBar = false
    @State private var showChatInfoSheet = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var pendingPhotoData: Data?
    @State private var pendingPhotoCaption = ""
    @State private var isSendingPhoto = false

    @State private var disappearSeconds: Int? = nil
    @State private var scheduledDate: Date? = nil
    @State private var isOneTimeMode = false

    @State private var fullScreenImageData: Data?
    @State private var pendingOneTimeMessage: ChatMessageItem?
    @State private var openedOneTimeImageData: Data?
    @State private var consumedOneTimeLocalIds: Set<UUID> = []
    @State private var oneTimeError: String?

    @State private var isNearBottom = true
    @State private var hasUnreadBelow = false
    @State private var hasScrolledInitially = false
    @FocusState private var isComposerFocused: Bool
    @FocusState private var isSearchFocused: Bool

    private func dismissChatKeyboard() {
        isComposerFocused = false
        isSearchFocused = false
        UsTwoKeyboard.dismiss()
    }

    private let builtInStickers = [
        ("hug_bear", "Ôm một cái"),
        ("miss_cloud", "Nhớ nhiều"),
        ("coffee_date", "Đi cà phê nha"),
        ("sleep_moon", "Ngủ ngon nhé"),
        ("cheer_star", "Cố lên"),
        ("sorry_flower", "Làm hòa nhé")
    ]

    private let quickReactionEmojis = ["❤️", "🥰", "😂", "😮", "😢", "👍"]

    private var activePinnedMessages: [ChatMessageItem] {
        env.messages.filter { $0.isPinned && $0.recalledAt == nil }
    }

    private var searchMatchIds: [UUID] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return env.messages.compactMap { msg in
            guard msg.recalledAt == nil else { return nil }
            let body = msg.body ?? ""
            return body.localizedCaseInsensitiveContains(query) ? msg.id : nil
        }
    }

    private var displayedMessages: [ChatMessageItem] {
        env.messages
    }

    private var lastOutgoingId: UUID? {
        displayedMessages.last(where: { $0.senderId == env.activeUserId })?.id
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    // V6 Fixed Top Conversation Header (04-Chat.png)
                    v6ChatHeader
                    Divider().overlay(UsTwoTheme.divider)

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

                    if showSearch {
                        searchBar
                    } else if !activePinnedMessages.isEmpty {
                        pinnedMessagesBanner
                    }

                    if let oneTimeError {
                        HStack {
                            Text(oneTimeError)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Spacer()
                            Button("Đóng") { self.oneTimeError = nil }
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }

                    ZStack(alignment: .bottom) {
                        ScrollViewReader { proxy in
                            ScrollView(showsIndicators: false) {
                                LazyVStack(spacing: 0) {
                                    if displayedMessages.isEmpty {
                                        UsTwoEmptyStateView(
                                            icon: "bubble.left",
                                            title: "Bắt đầu cuộc trò chuyện",
                                            subtitle: "Nhắn cho \(env.partnerDisplayLabel) một lời chào ấm áp."
                                        )
                                        .padding(.top, 48)
                                    } else {
                                        ForEach(Array(displayedMessages.enumerated()), id: \.element.id) { idx, msg in
                                            let prev = idx > 0 ? displayedMessages[idx - 1] : nil
                                            let next = idx + 1 < displayedMessages.count ? displayedMessages[idx + 1] : nil
                                            let showTimeHeader = shouldShowTimeDivider(prev: prev, current: msg)
                                            let groupedWithPrev = isGroupedWithPrevious(prev: prev, current: msg) && !showTimeHeader
                                            let isLastInSenderGroup = next == nil
                                                || next!.senderId != msg.senderId
                                                || shouldShowTimeDivider(prev: msg, current: next!)

                                            if showTimeHeader {
                                                Text(formatSectionTimestamp(msg.createdAt))
                                                    .font(.system(size: 13))
                                                    .monospacedDigit()
                                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                                    .padding(.top, 14)
                                                    .padding(.bottom, 10)
                                            }

                                            messageRow(
                                                msg,
                                                isLastOutgoing: msg.id == lastOutgoingId,
                                                isLastInGroup: isLastInSenderGroup,
                                                isHighlighted: highlightedMessageId == msg.id,
                                                onTapQuote: { targetId in
                                                    jumpAndHighlight(targetId, proxy: proxy)
                                                }
                                            )
                                            .padding(.top, groupedWithPrev ? 4 : 11)
                                            .id(msg.id)
                                        }
                                    }

                                    Color.clear
                                        .frame(height: 1)
                                        .id("chat_bottom_anchor")
                                        .onAppear {
                                            isNearBottom = true
                                            hasUnreadBelow = false
                                        }
                                        .onDisappear {
                                            isNearBottom = false
                                        }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                            }
                            .scrollDismissesKeyboard(.interactively)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if isComposerFocused || isSearchFocused {
                                    dismissChatKeyboard()
                                }
                            }
                            .onAppear {
                                if let focused = env.focusedMessageId, displayedMessages.contains(where: { $0.id == focused }) {
                                    proxy.scrollTo(focused, anchor: .center)
                                    env.focusedMessageId = nil
                                    hasScrolledInitially = true
                                } else if !hasScrolledInitially && !displayedMessages.isEmpty {
                                    proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                    hasScrolledInitially = true
                                }
                            }
                            .onChange(of: env.focusedMessageId) { _, targetId in
                                guard let targetId else { return }
                                if displayedMessages.contains(where: { $0.id == targetId }) {
                                    jumpAndHighlight(targetId, proxy: proxy)
                                    env.focusedMessageId = nil
                                }
                            }
                            .onChange(of: scrollTargetId) { _, targetId in
                                guard let targetId else { return }
                                jumpAndHighlight(targetId, proxy: proxy)
                                scrollTargetId = nil
                            }
                            .onChange(of: searchText) { _, _ in
                                let matches = searchMatchIds
                                if let latest = matches.last {
                                    searchMatchIndex = matches.count - 1
                                    jumpAndHighlight(latest, proxy: proxy)
                                } else {
                                    searchMatchIndex = 0
                                    highlightedMessageId = nil
                                }
                            }
                            .onChange(of: displayedMessages.count) { oldCount, newCount in
                                guard newCount > oldCount, let last = displayedMessages.last else { return }
                                if !hasScrolledInitially || isNearBottom || last.senderId == env.activeUserId {
                                    withAnimation(UsTwoTheme.quickAnimation) {
                                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                    }
                                    hasScrolledInitially = true
                                    hasUnreadBelow = false
                                } else {
                                    hasUnreadBelow = true
                                }
                                Task { await markLatestPartnerMessageReadIfPermitted() }
                            }
                            .overlay(alignment: .bottom) {
                                if hasUnreadBelow {
                                    Button {
                                        withAnimation(UsTwoTheme.quickAnimation) {
                                            proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                        }
                                        hasUnreadBelow = false
                                    } label: {
                                        Label("Tin mới", systemImage: "arrow.down")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.onAccent)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(UsTwoTheme.accent)
                                            .clipShape(Capsule())
                                    }
                                    .padding(.bottom, 10)
                                }
                            }
                        }
                    }

                    composerArea
                }

                if let overlayMsg = actionOverlayMessage {
                    messageActionOverlay(for: overlayMsg)
                        .transition(.opacity)
                        .zIndex(50)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                Task { await prepareSelectedChatPhoto(item: item) }
            }
            .sheet(isPresented: Binding(
                get: { pendingPhotoData != nil },
                set: { if !$0 { pendingPhotoData = nil; pendingPhotoCaption = "" } }
            )) {
                chatPhotoComposerSheet
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    env.voiceHaptic.stopAllPlayback()
                } else {
                    Task { await markLatestPartnerMessageReadIfPermitted() }
                }
            }
            .onDisappear {
                dismissChatKeyboard()
                env.voiceHaptic.stopAllPlayback()
            }
            .sheet(isPresented: $showPlusSheet) {
                composerOptionsSheet
            }
            .sheet(isPresented: $showChatInfoSheet) {
                chatInfoSheet
            }
            .fullScreenCover(isPresented: Binding(
                get: { fullScreenImageData != nil },
                set: { if !$0 { fullScreenImageData = nil } }
            )) {
                if let data = fullScreenImageData, let img = UIImage(data: data) {
                    simplePhotoLightbox(image: img, isOneTime: false) {
                        fullScreenImageData = nil
                    }
                }
            }
            .fullScreenCover(isPresented: Binding(
                get: { openedOneTimeImageData != nil },
                set: { if !$0 { openedOneTimeImageData = nil } }
            )) {
                if let data = openedOneTimeImageData, let img = UIImage(data: data) {
                    simplePhotoLightbox(image: img, isOneTime: true) {
                        openedOneTimeImageData = nil
                    }
                }
            }
            .alert(
                "Mở ảnh chỉ xem 1 lần?",
                isPresented: Binding(
                    get: { pendingOneTimeMessage != nil },
                    set: { if !$0 { pendingOneTimeMessage = nil } }
                )
            ) {
                Button("Hủy", role: .cancel) { pendingOneTimeMessage = nil }
                Button("Mở ngay") {
                    if let target = pendingOneTimeMessage {
                        pendingOneTimeMessage = nil
                        Task { await consumeOneTimeMedia(target) }
                    }
                }
            } message: {
                Text("Ảnh sẽ không thể mở lại sau khi bạn đóng.")
            }
            .task {
                await env.refreshDelta()
                await markLatestPartnerMessageReadIfPermitted()
            }
        }
    }

    // MARK: - V6 Fixed Chat Header (Meta/TikTok-style clean info + search)

    private var v6ChatHeader: some View {
        HStack(spacing: 11) {
            Button {
                dismissChatKeyboard()
                showChatInfoSheet = true
            } label: {
                HStack(spacing: 10) {
                    AvatarBadgeView(
                        initials: String(env.partnerDisplayLabel.prefix(1)),
                        imageData: env.resolvedPartnerAvatarData,
                        size: 40,
                        accent: UsTwoTheme.accent,
                        borderColor: UsTwoTheme.divider,
                        borderWidth: 1
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(env.partnerDisplayLabel)
                            .font(UsTwoTheme.editorialTitle(19))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(1)
                        if let statusText = AppEnvironment.formatStatusDisplay(env.activePartnerStatus) {
                            Text(statusText)
                                .font(.system(size: 13))
                                .foregroundStyle(UsTwoTheme.accent)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Thông tin cuộc trò chuyện với \(env.partnerDisplayLabel)")

            Spacer(minLength: 6)

            Button {
                UsTwoHaptics.light()
                withAnimation(UsTwoTheme.quickAnimation) {
                    showSearch.toggle()
                    if showSearch {
                        isSearchFocused = true
                    } else {
                        searchText = ""
                        searchMatchIndex = 0
                        highlightedMessageId = nil
                        isSearchFocused = false
                    }
                }
            } label: {
                Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
            }
            .accessibilityLabel(showSearch ? "Đóng tìm kiếm" : "Tìm kiếm tin nhắn")

            Button {
                UsTwoHaptics.light()
                dismissChatKeyboard()
                showChatInfoSheet = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize, alignment: .trailing)
            }
            .accessibilityLabel("Thông tin hội thoại")
        }
        .padding(.horizontal, 14)
        #if USTWO_PREVIEW
        .padding(.top, env.hidePreviewChromeForCapture ? 6 : 42)
        #else
        .padding(.top, 6)
        #endif
        .padding(.bottom, 8)
    }

    // MARK: - Top Pinned Message Banner (Messenger / Zalo / Telegram style)

    private var pinnedMessagesBanner: some View {
        let pinned = activePinnedMessages
        let safeIdx = pinned.isEmpty ? 0 : (pinnedBannerIndex % pinned.count)
        let current = pinned[safeIdx]
        let senderLabel = current.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
        let snippet: String = {
            if let body = current.body, !body.isEmpty { return body }
            if current.kind == "voice" { return "Tin nhắn thoại" }
            if current.kind == "sticker" { return "Nhãn dán" }
            return "Ảnh"
        }()

        return HStack(spacing: 10) {
            Button {
                UsTwoHaptics.light()
                scrollTargetId = current.id
                if pinned.count > 1 {
                    pinnedBannerIndex = (safeIdx + 1) % pinned.count
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(width: 28, height: 28)
                        .background(UsTwoTheme.accentSoft)
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Tin nhắn đã ghim")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                            if pinned.count > 1 {
                                Text("\(safeIdx + 1)/\(pinned.count)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                        Text("\(senderLabel): \(snippet)")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                UsTwoHaptics.light()
                showChatInfoSheet = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .frame(width: 34, height: 34)
            }
            .accessibilityLabel("Xem tất cả tin nhắn đã ghim")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(UsTwoTheme.surface)
        .overlay(alignment: .bottom) {
            Divider().overlay(UsTwoTheme.divider)
        }
    }

    // MARK: - In-Place Search Bar (Meta/TikTok style with match counter & up/down jump)

    private var searchBar: some View {
        let matches = searchMatchIds
        let hasQuery = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                TextField("Tìm trong cuộc trò chuyện...", text: $searchText)
                    .font(.subheadline)
                    .focused($isSearchFocused)
                    .submitLabel(.search)
                    .onSubmit { isSearchFocused = false }
                if hasQuery {
                    Text(matches.isEmpty ? "0" : "\(min(searchMatchIndex + 1, matches.count))/\(matches.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Button {
                        searchText = ""
                        highlightedMessageId = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(UsTwoTheme.surfaceElevated)
            .clipShape(Capsule())

            if !matches.isEmpty {
                Button {
                    let prevIdx = (searchMatchIndex - 1 + matches.count) % matches.count
                    searchMatchIndex = prevIdx
                    scrollTargetId = matches[prevIdx]
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(width: 32, height: 32)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(Circle())
                }
                .accessibilityLabel("Kết quả trước")

                Button {
                    let nextIdx = (searchMatchIndex + 1) % matches.count
                    searchMatchIndex = nextIdx
                    scrollTargetId = matches[nextIdx]
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(width: 32, height: 32)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(Circle())
                }
                .accessibilityLabel("Kết quả tiếp theo")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(UsTwoTheme.background)
        .overlay(alignment: .bottom) {
            Divider().overlay(UsTwoTheme.divider)
        }
    }

    private func jumpAndHighlight(_ id: UUID, proxy: ScrollViewProxy) {
        withAnimation(UsTwoTheme.quickAnimation) {
            proxy.scrollTo(id, anchor: .center)
            highlightedMessageId = id
        }
        Task {
            try? await Task.sleep(for: .milliseconds(1600))
            if highlightedMessageId == id {
                withAnimation(.easeOut(duration: 0.3)) {
                    highlightedMessageId = nil
                }
            }
        }
    }

    // MARK: - V6 Message Row with Physical Swipe-Right-to-Reply & Messenger/IG Reaction Overlay

    private func messageRow(
        _ msg: ChatMessageItem,
        isLastOutgoing: Bool,
        isLastInGroup: Bool,
        isHighlighted: Bool,
        onTapQuote: @escaping (UUID) -> Void
    ) -> some View {
        let isSelf = msg.senderId == env.activeUserId
        let isRecalled = msg.recalledAt != nil
        let replyTarget: ChatMessageItem? = msg.replyToMessageId.flatMap { rid in
            env.messages.first(where: { $0.id == rid })
        }

        return SwipeToReplyRow(isEnabled: !isRecalled, onTriggerReply: {
            env.replyingToMessage = msg
            isComposerFocused = true
        }) {
            HStack(alignment: .bottom, spacing: 8) {
                if isSelf { Spacer(minLength: 48) }

                VStack(alignment: isSelf ? .trailing : .leading, spacing: 4) {
                    Group {
                        if let target = replyTarget {
                            VStack(alignment: .leading, spacing: 0) {
                                Button {
                                    onTapQuote(target.id)
                                } label: {
                                    attachedQuoteHeader(target: target)
                                }
                                .buttonStyle(.plain)

                                bubbleInnerContent(msg, isSelf: isSelf)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                                    .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                            }
                            .frame(maxWidth: 252, alignment: .leading)
                            .clipShape(
                                UnevenRoundedRectangle(
                                    topLeadingRadius: 16,
                                    bottomLeadingRadius: isSelf ? 18 : (isLastInGroup ? 4 : 18),
                                    bottomTrailingRadius: isSelf ? (isLastInGroup ? 4 : 18) : 18,
                                    topTrailingRadius: 16,
                                    style: .continuous
                                )
                            )
                        } else {
                            bubbleContainer(msg, isSelf: isSelf, isLastInGroup: isLastInGroup)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(UsTwoTheme.accent, lineWidth: isHighlighted ? 2.5 : 0)
                    )
                    .onLongPressGesture(minimumDuration: 0.32) {
                        guard !isRecalled else { return }
                        UsTwoHaptics.medium()
                        dismissChatKeyboard()
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            actionOverlayMessage = msg
                        }
                    }

                    // Reactions / Pin (NEVER shown on recalled messages!) / Honest delivery status on last outgoing
                    let showPin = !isRecalled && msg.isPinned
                    let showReactions = !isRecalled && !msg.reactions.isEmpty
                    let showDelivery = isSelf && (isLastOutgoing || msg.deliveryState == .failed)

                    if showPin || showReactions || showDelivery {
                        HStack(spacing: 6) {
                            if showPin {
                                Label("Đã ghim", systemImage: "pin.fill")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(UsTwoTheme.accentSoft)
                                    .clipShape(Capsule())
                            }
                            if showReactions {
                                Text(msg.reactions.values.joined(separator: " "))
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(UsTwoTheme.surface)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                            }
                            if showDelivery {
                                if msg.deliveryState == .failed {
                                    Button("Chưa gửi · Thử lại") {
                                        Task {
                                            await env.syncEngine.flushAllPending(activeSenderId: env.activeUserId)
                                            await env.refreshDelta()
                                        }
                                    }
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.statusDanger)
                                } else {
                                    let label = deliveryLabel(msg.deliveryState)
                                    if !label.isEmpty {
                                        Text(label)
                                            .font(.system(size: 12))
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                }
                            }
                        }
                    }
                }

                if !isSelf { Spacer(minLength: 48) }
            }
        }
    }

    // MARK: - Messenger/Instagram/TikTok Horizontal Reaction Bar + Action Sheet Overlay

    private func messageActionOverlay(for msg: ChatMessageItem) -> some View {
        let isSelf = msg.senderId == env.activeUserId
        let ownEmoji = env.activeUserId.flatMap { msg.reactions[$0] }
        let previewText: String = {
            if let body = msg.body, !body.isEmpty { return body }
            if msg.kind == "voice" { return "Tin nhắn thoại" }
            if msg.kind == "sticker" { return "Nhãn dán" }
            if msg.isOneTime { return "Ảnh chỉ xem 1 lần" }
            return "Ảnh"
        }()

        return ZStack {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeOut(duration: 0.18)) {
                        actionOverlayMessage = nil
                    }
                }

            VStack(spacing: 14) {
                // 1. Horizontal Quick-Reaction Pill Bar (single clean row like Messenger/IG/TikTok)
                HStack(spacing: 6) {
                    ForEach(quickReactionEmojis, id: \.self) { emoji in
                        let selected = ownEmoji == emoji
                        Button {
                            withAnimation(.easeOut(duration: 0.16)) {
                                actionOverlayMessage = nil
                            }
                            Task { await react(msg, emoji: emoji) }
                        } label: {
                            Text(emoji)
                                .font(.system(size: 27))
                                .frame(width: 44, height: 44)
                                .background(selected ? UsTwoTheme.accentSoft : Color.clear)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(UsTwoTheme.surface)
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)

                // 2. Selected message preview
                Text(previewText)
                    .font(.subheadline)
                    .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                    .lineLimit(3)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .frame(maxWidth: 280)

                // 3. Clean Action Menu Card
                VStack(spacing: 0) {
                    overlayActionButton(title: "Trả lời", icon: "arrowshape.turn.up.left") {
                        actionOverlayMessage = nil
                        env.replyingToMessage = msg
                        isComposerFocused = true
                    }
                    Divider().overlay(UsTwoTheme.divider)

                    overlayActionButton(
                        title: msg.isPinned ? "Bỏ ghim tin nhắn" : "Ghim lên đầu hội thoại",
                        icon: msg.isPinned ? "pin.slash" : "pin"
                    ) {
                        actionOverlayMessage = nil
                        Task { await togglePin(msg) }
                    }

                    if let body = msg.body, !body.isEmpty {
                        Divider().overlay(UsTwoTheme.divider)
                        overlayActionButton(title: "Sao chép", icon: "doc.on.doc") {
                            UIPasteboard.general.string = body
                            UsTwoHaptics.light()
                            actionOverlayMessage = nil
                        }
                    }

                    if isSelf && msg.recalledAt == nil {
                        Divider().overlay(UsTwoTheme.divider)
                        overlayActionButton(title: "Thu hồi tin nhắn", icon: "arrow.uturn.backward", isDestructive: true) {
                            actionOverlayMessage = nil
                            Task { await recall(msg) }
                        }
                    }
                }
                .background(UsTwoTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .frame(maxWidth: 260)
                .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
            }
            .padding(.horizontal, 24)
        }
    }

    private func overlayActionButton(title: String, icon: String, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(.body)
                    .foregroundStyle(isDestructive ? UsTwoTheme.statusDanger : UsTwoTheme.textPrimary)
                Spacer()
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(isDestructive ? UsTwoTheme.statusDanger : UsTwoTheme.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func attachedQuoteHeader(target: ChatMessageItem) -> some View {
        let senderLabel = target.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
        let snippet: String = {
            if target.recalledAt != nil { return "Tin nhắn đã thu hồi" }
            if target.isOneTime { return "Ảnh chỉ xem 1 lần" }
            if let body = target.body, !body.isEmpty { return body }
            return target.kind == "voice" ? "Tin nhắn thoại" : "Ảnh"
        }()

        return HStack(spacing: 9) {
            Capsule()
                .fill(UsTwoTheme.accent)
                .frame(width: 2.5, height: 38)

            // Never leak thumbnail for recalled or one-time media!
            if target.recalledAt == nil && !target.isOneTime, let mediaId = target.mediaId {
                ChatMediaThumbnailView(mediaId: mediaId, width: 42, height: 42) { _ in }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(senderLabel)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)
                Text(snippet)
                    .font(.system(size: 13))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(UsTwoTheme.quoteSurface)
    }

    @ViewBuilder
    private func bubbleContainer(_ msg: ChatMessageItem, isSelf: Bool, isLastInGroup: Bool) -> some View {
        let isPhotoCard = (msg.kind == "photo" || msg.kind == "moment") && msg.recalledAt == nil && !msg.isOneTime

        if isPhotoCard, let mediaId = msg.mediaId {
            // Photo and caption separated cleanly so long-pressing or tapping text NEVER hijacks into lightbox!
            VStack(alignment: .leading, spacing: 0) {
                ChatMediaThumbnailView(mediaId: mediaId, width: 256, height: 228) { data in
                    fullScreenImageData = data
                }
                if let body = msg.body, !body.isEmpty {
                    Text(body)
                        .font(.system(size: 16))
                        .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(width: 256, alignment: .leading)
                        .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if isComposerFocused { dismissChatKeyboard() }
                        }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            bubbleInnerContent(msg, isSelf: isSelf)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18,
                        bottomLeadingRadius: isSelf ? 18 : (isLastInGroup ? 4 : 18),
                        bottomTrailingRadius: isSelf ? (isLastInGroup ? 4 : 18) : 18,
                        topTrailingRadius: 18,
                        style: .continuous
                    )
                )
        }
    }

    @ViewBuilder
    private func bubbleInnerContent(_ msg: ChatMessageItem, isSelf: Bool) -> some View {
        if msg.recalledAt != nil {
            Text("Tin nhắn đã được thu hồi")
                .font(.subheadline)
                .italic()
                .opacity(0.75)
        } else if msg.isOneTime {
            let consumed = consumedOneTimeLocalIds.contains(msg.id)
            Button {
                guard !consumed else { return }
                pendingOneTimeMessage = msg
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: consumed ? "checkmark.circle" : "1.circle")
                        .font(.body)
                    Text(consumed ? "Đã xem (chỉ xem 1 lần)" : "Ảnh chỉ xem 1 lần")
                        .font(.subheadline.weight(.medium))
                }
            }
            .disabled(consumed)
        } else if msg.kind == "voice" {
            voiceBubbleContent(msg, isSelf: isSelf)
        } else if msg.kind == "sticker", let key = msg.stickerKey {
            Text(builtInStickers.first(where: { $0.0 == key })?.1 ?? key)
                .font(.body.weight(.medium))
        } else {
            Text(msg.body ?? "")
                .font(.system(size: 16))
                .lineSpacing(2)
        }
    }

    /// Expressive V6 voice bubble with dark-espresso play button + multi-bar waveform + duration (04-Chat.png)
    private func voiceBubbleContent(_ msg: ChatMessageItem, isSelf: Bool) -> some View {
        let isThisPlaying = env.voiceHaptic.isPlaying && env.voiceHaptic.playingMessageId == msg.id
        let progress = isThisPlaying ? env.voiceHaptic.playbackProgress : 0.0
        let barHeights: [CGFloat] = [4, 7, 12, 8, 17, 22, 14, 19, 11, 16, 23, 18, 12, 9, 15, 21, 13, 17, 10, 7, 4]
        let durationLabel: String = {
            if isThisPlaying { return formatDuration(env.voiceHaptic.playbackDuration) }
            if let raw = msg.body, !raw.isEmpty { return raw }
            return "0:08"
        }()

        return HStack(spacing: 10) {
            Button {
                Task { await toggleVoicePlayback(for: msg) }
            } label: {
                Image(systemName: isThisPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isSelf ? UsTwoTheme.accent : UsTwoTheme.surface)
                    .frame(width: 30, height: 30)
                    .background(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                    .clipShape(Circle())
            }
            .accessibilityLabel(isThisPlaying ? "Tạm dừng tin thoại" : "Phát tin thoại")

            HStack(spacing: 2.5) {
                ForEach(Array(barHeights.enumerated()), id: \.offset) { idx, h in
                    let frac = Double(idx) / Double(barHeights.count)
                    let filled = isThisPlaying ? (frac <= progress) : true
                    Capsule()
                        .fill((isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary).opacity(filled ? 0.85 : 0.30))
                        .frame(width: 2.5, height: h)
                }
            }
            .frame(height: 24)

            Text(durationLabel)
                .font(.system(size: 13, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(isSelf ? UsTwoTheme.onAccent.opacity(0.9) : UsTwoTheme.textPrimary)
        }
    }

    // MARK: - V6 Composer Dock (04-Chat.png)

    private var composerArea: some View {
        VStack(spacing: 6) {
            if let reply = env.replyingToMessage {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(UsTwoTheme.accent)
                        .frame(width: 2.5, height: 18)
                    Text("Trả lời: \(reply.body ?? "Khoảnh khắc")")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    Button { env.replyingToMessage = nil } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .frame(width: 28, height: 28)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
            }

            if scheduledDate != nil || disappearSeconds != nil || isOneTimeMode {
                HStack(spacing: 8) {
                    if let date = scheduledDate {
                        Text("Gửi lúc \(date.formatted(date: .omitted, time: .shortened))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    if let sec = disappearSeconds {
                        Text("Tự hủy \(sec >= 3600 ? "\(sec / 3600) giờ" : "\(sec / 60) phút")")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    if isOneTimeMode {
                        Text("Ảnh xem 1 lần")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    Spacer()
                    Button("Xóa") {
                        scheduledDate = nil
                        disappearSeconds = nil
                        isOneTimeMode = false
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
            }

            if showStickerBar {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(builtInStickers, id: \.0) { key, label in
                            Button {
                                UsTwoHaptics.light()
                                showStickerBar = false
                                Task { await sendSticker(key: key) }
                            } label: {
                                Text(label)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(UsTwoTheme.surface)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 4)
            }

            if env.voiceHaptic.isRecording || env.voiceHaptic.recordedFileURL != nil {
                HStack(spacing: 12) {
                    Circle()
                        .fill(UsTwoTheme.statusDanger)
                        .frame(width: 8, height: 8)
                    Text(String(format: "%.1fs", env.voiceHaptic.recordedDuration))
                        .font(.subheadline.monospacedDigit())
                    Spacer()
                    if env.voiceHaptic.isRecording {
                        Button("Dừng") { env.voiceHaptic.stopRecording() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    } else {
                        Button(env.voiceHaptic.isPlaying ? "Dừng nghe" : "Nghe lại") {
                            env.voiceHaptic.togglePreviewPlayback()
                        }
                        .font(.subheadline)
                        Button("Gửi") { Task { await sendVoiceNote() } }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    Button("Hủy") { env.voiceHaptic.cancelRecording() }
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }

            // V6 Composer Row (04-Chat.png): Outlined (+) circle | White pill "Tin nhắn" + smiley | Burgundy circular Mic/Send
            HStack(alignment: .bottom, spacing: 10) {
                Button {
                    UsTwoHaptics.light()
                    dismissChatKeyboard()
                    showPlusSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(width: 32, height: 32)
                        .overlay(Circle().stroke(UsTwoTheme.textPrimary.opacity(0.65), lineWidth: 1.3))
                        .frame(width: 36, height: UsTwoTheme.minTouchSize)
                }
                .accessibilityLabel("Thêm tùy chọn gửi")

                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Image(systemName: "photo")
                        .font(.system(size: 19, weight: .regular))
                        .foregroundStyle(UsTwoTheme.textPrimary.opacity(0.85))
                        .frame(width: 34, height: UsTwoTheme.minTouchSize)
                }
                .accessibilityLabel("Chọn ảnh kèm lời nhắn")

                HStack(alignment: .center, spacing: 6) {
                    TextField("Tin nhắn", text: $draftText, axis: .vertical)
                        .font(.system(size: 16))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1...4)
                        .padding(.vertical, 9)
                        .focused($isComposerFocused)

                    Button {
                        UsTwoHaptics.light()
                        dismissChatKeyboard()
                        withAnimation(UsTwoTheme.quickAnimation) {
                            showStickerBar.toggle()
                        }
                    } label: {
                        Image(systemName: "face.smiling")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(showStickerBar ? UsTwoTheme.accent : UsTwoTheme.textPrimary.opacity(0.72))
                            .frame(width: 34, height: 38)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chọn nhãn dán")
                }
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .background(UsTwoTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(UsTwoTheme.divider.opacity(1.3), lineWidth: 1)
                )

                if draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        UsTwoHaptics.medium()
                        dismissChatKeyboard()
                        Task { _ = await env.voiceHaptic.startRecording() }
                    } label: {
                        Image(systemName: "mic")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(width: 44, height: 44)
                            .background(UsTwoTheme.accent)
                            .clipShape(Circle())
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .accessibilityLabel("Ghi tin nhắn thoại")
                } else {
                    Button {
                        UsTwoHaptics.light()
                        Task { await sendTextMessage() }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(width: 44, height: 44)
                            .background(UsTwoTheme.accent)
                            .clipShape(Circle())
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .accessibilityLabel("Gửi tin nhắn")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(UsTwoTheme.background)
        }
    }

    // MARK: - Sheets & Lightbox

    private var composerOptionsSheet: some View {
        NavigationStack {
            List {
                Section("Nội dung") {
                    Button {
                        showPlusSheet = false
                        showStickerBar.toggle()
                    } label: {
                        Label("Chọn nhãn dán nhanh", systemImage: "face.smiling")
                            .foregroundStyle(UsTwoTheme.textPrimary)
                    }
                }

                Section("Tùy chọn gửi tin") {
                    Toggle("Ảnh tiếp theo chỉ xem 1 lần", isOn: $isOneTimeMode)
                        .tint(UsTwoTheme.accent)

                    Picker("Tin tự biến mất", selection: $disappearSeconds) {
                        Text("Không tự hủy").tag(Int?.none)
                        Text("5 phút").tag(Int?.some(300))
                        Text("1 giờ").tag(Int?.some(3600))
                        Text("24 giờ").tag(Int?.some(86400))
                    }

                    Toggle("Hẹn giờ gửi", isOn: Binding(
                        get: { scheduledDate != nil },
                        set: { scheduledDate = $0 ? env.clock.now.addingTimeInterval(3600) : nil }
                    ))
                    .tint(UsTwoTheme.accent)

                    if let date = scheduledDate {
                        DatePicker("Thời điểm gửi", selection: Binding(
                            get: { date },
                            set: { scheduledDate = $0 }
                        ), in: env.clock.now...)
                    }
                }
            }
            .navigationTitle("Tùy chọn gửi tin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showPlusSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var chatInfoSheet: some View {
        let pinned = activePinnedMessages
        return NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 52,
                            accent: UsTwoTheme.accent
                        )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(env.partnerDisplayLabel).font(UsTwoTheme.editorialTitle(20))
                            if let statusText = AppEnvironment.formatStatusDisplay(env.activePartnerStatus) {
                                Text(statusText)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.accent)
                            } else {
                                Text("Không gian nhắn tin riêng giữa hai bạn")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                    }
                }

                Section("Thao tác nhanh") {
                    Button {
                        showChatInfoSheet = false
                        showSearch = true
                        isSearchFocused = true
                    } label: {
                        Label("Tìm kiếm trong cuộc trò chuyện", systemImage: "magnifyingglass")
                    }
                    Button {
                        showChatInfoSheet = false
                        env.navigateToUs(.albumAndMemoryMap)
                    } label: {
                        Label("Album ảnh chung", systemImage: "photo.on.rectangle")
                    }
                    Button {
                        showChatInfoSheet = false
                        env.navigateToUs(.privacySettings)
                    } label: {
                        Label("Quyền riêng tư & Xác nhận đã xem", systemImage: "lock.shield")
                    }
                }

                Section("Tin nhắn đã ghim (\(pinned.count))") {
                    if pinned.isEmpty {
                        Text("Nhấn giữ một tin nhắn bất kỳ để ghim lên đầu hội thoại.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else {
                        ForEach(pinned) { msg in
                            HStack(spacing: 10) {
                                Button {
                                    showChatInfoSheet = false
                                    scrollTargetId = msg.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(msg.body ?? (msg.kind == "voice" ? "Tin nhắn thoại" : "Ảnh"))
                                            .font(.subheadline)
                                            .foregroundStyle(UsTwoTheme.textPrimary)
                                            .lineLimit(2)
                                        Text(msg.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Task { await togglePin(msg) }
                                } label: {
                                    Text("Bỏ ghim")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.statusDanger)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Thông tin trò chuyện")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { showChatInfoSheet = false }
                }
            }
        }
    }

    private func simplePhotoLightbox(image: UIImage, isOneTime: Bool, onClose: @escaping () -> Void) -> some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            VStack {
                HStack {
                    if isOneTime {
                        Text("Ảnh chỉ xem 1 lần")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer()
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Đóng ảnh")
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                Spacer()
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                Spacer()
            }
        }
    }

    // MARK: - Helpers & Actions

    private func shouldShowTimeDivider(prev: ChatMessageItem?, current: ChatMessageItem) -> Bool {
        guard let prev else { return true }
        return current.createdAt.timeIntervalSince(prev.createdAt) >= 900
    }

    private func isGroupedWithPrevious(prev: ChatMessageItem?, current: ChatMessageItem) -> Bool {
        guard let prev else { return false }
        return prev.senderId == current.senderId && current.createdAt.timeIntervalSince(prev.createdAt) < 300
    }

    private func formatSectionTimestamp(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "HH:mm"
        let timeStr = fmt.string(from: date)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = fmt.timeZone
        if cal.isDate(date, inSameDayAs: env.clock.now) {
            return "Hôm nay, \(timeStr)"
        }
        return "\(date.formatted(date: .abbreviated, time: .omitted)), \(timeStr)"
    }

    private func formatDuration(_ sec: TimeInterval) -> String {
        let total = max(0, Int(sec.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func deliveryLabel(_ state: MessageDeliveryState) -> String {
        switch state {
        case .pending: return "Đang chờ"
        case .sending: return "Đang gửi"
        case .sent: return "Đã gửi"
        case .delivered: return "Đã nhận"
        case .read: return env.sharingSettings.shareReadReceipts ? "Đã xem" : "Đã gửi"
        case .failed: return "Gửi lỗi"
        }
    }

    /// Strict U20 read-receipt gate: only marks read when active, unlocked, enabled in PrivacySettings, near bottom, and not searching.
    private func markLatestPartnerMessageReadIfPermitted() async {
        guard scenePhase == .active,
              env.appLock.isUnlocked,
              env.selectedTab == .chat,
              env.sharingSettings.shareReadReceipts,
              isNearBottom,
              !showSearch else { return }
        if let lastPartner = env.messages.last(where: { $0.senderId != env.activeUserId }) {
            try? await env.gateway.markMessageRead(messageId: lastPartner.id)
        }
    }

    private func toggleVoicePlayback(for msg: ChatMessageItem) async {
        guard let mediaId = msg.mediaId else {
            // Preview sample voice without audio blob toggles clean simulated playback hint
            UsTwoHaptics.light()
            return
        }
        if let data = await env.loadMediaData(mediaId: mediaId) {
            env.voiceHaptic.toggleMessagePlayback(messageId: msg.id, data: data)
        } else {
            oneTimeError = "Không tải được đoạn thoại này."
        }
    }

    private func consumeOneTimeMedia(_ msg: ChatMessageItem) async {
        oneTimeError = nil
        do {
            let data = try await env.gateway.openOneTimeMedia(messageId: msg.id)
            consumedOneTimeLocalIds.insert(msg.id)
            openedOneTimeImageData = data
        } catch {
            oneTimeError = error.localizedDescription
        }
    }

    private func sendTextMessage() async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        let rawText = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawText.isEmpty else { return }
        draftText = ""
        let replyMsg = env.replyingToMessage
        env.replyingToMessage = nil

        // Synthetic moment references ("moment-ref:...") have no row in public.messages -> avoid FK violation
        let isSyntheticMomentRef = replyMsg?.clientMessageId.hasPrefix("moment-ref:") == true
        let replyId: UUID? = isSyntheticMomentRef ? nil : replyMsg?.id
        let text: String = {
            guard isSyntheticMomentRef, let ref = replyMsg else { return rawText }
            let cleanTitle = StyledCaption.parse(ref.body)?.text ?? ref.body ?? "Khoảnh khắc"
            if cleanTitle != "Khoảnh khắc" && !cleanTitle.isEmpty {
                return "Trả lời khoảnh khắc \"\(cleanTitle)\": \(rawText)"
            }
            return "Trả lời khoảnh khắc: \(rawText)"
        }()

        let outbox = env.syncEngine.enqueueMessage(
            coupleId: couple.id,
            senderId: uid,
            kind: "text",
            body: text,
            replyTo: replyId,
            disappearSeconds: disappearSeconds,
            scheduledFor: scheduledDate
        )
        let optimistic = ChatMessageItem(
            id: UUID(), seq: env.lastSeq + 1, clientMessageId: outbox.clientId, coupleId: couple.id,
            senderId: uid, kind: "text", body: text, mediaId: nil, momentId: nil,
            replyToMessageId: replyId, stickerKey: nil, isPinned: false, isFavorite: false,
            isOneTime: false, disappearAfterSeconds: disappearSeconds, expiresAt: nil,
            scheduledFor: scheduledDate, editedAt: nil, recalledAt: nil, reactions: [:],
            deliveryState: .pending, createdAt: env.clock.now
        )
        env.mergeMessages([optimistic])
        disappearSeconds = nil
        scheduledDate = nil

        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .failed(let reason) = outcome {
            var updated = optimistic
            updated.deliveryState = .failed
            env.mergeMessages([updated])
            oneTimeError = "Chưa gửi được tin nhắn: \(reason)"
        } else {
            await env.refreshDelta()
        }
    }

    private func sendSticker(key: String) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        oneTimeError = nil
        let outbox = env.syncEngine.enqueueMessage(coupleId: couple.id, senderId: uid, kind: "sticker", body: nil, stickerKey: key)
        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .failed(let reason) = outcome {
            oneTimeError = "Chưa gửi được nhãn dán: \(reason)"
        } else {
            await env.refreshDelta()
        }
    }

    private var chatPhotoComposerSheet: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        if let data = pendingPhotoData, let img = UIImage(data: data) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 340)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        VStack(spacing: 6) {
                            TextField("Thêm lời nhắn kèm ảnh (tùy chọn)…", text: $pendingPhotoCaption, axis: .vertical)
                                .lineLimit(1...4)
                                .font(.body)
                                .padding(.vertical, 8)
                            Divider().overlay(UsTwoTheme.divider)
                        }

                        Toggle("Chỉ xem 1 lần", isOn: $isOneTimeMode)
                            .tint(UsTwoTheme.accent)

                        UsTwoPrimaryButton("Gửi ảnh", isLoading: isSendingPhoto) {
                            Task { await sendPendingChatPhoto() }
                        }
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Gửi ảnh trong Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") {
                        pendingPhotoData = nil
                        pendingPhotoCaption = ""
                    }
                }
            }
            .usTwoKeyboardDismissToolbar(label: "Xong")
        }
    }

    private func prepareSelectedChatPhoto(item: PhotosPickerItem) async {
        showPlusSheet = false
        defer { selectedPhoto = nil }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        pendingPhotoCaption = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingPhotoData = data
    }

    private func sendPendingChatPhoto() async {
        guard let couple = env.couple, let uid = env.activeUserId,
              let rawData = pendingPhotoData,
              let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: rawData) else { return }
        isSendingPhoto = true
        oneTimeError = nil
        defer { isSendingPhoto = false }

        let trimmed = pendingPhotoCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        let replyMsg = env.replyingToMessage
        let replyId: UUID? = (replyMsg?.clientMessageId.hasPrefix("moment-ref:") == true) ? nil : replyMsg?.id
        let name = "chat_\(UUID().uuidString.lowercased()).jpg"
        _ = try? env.mediaStore.writeProtectedData(processed.fullJpegData, filename: name)
        let outbox = env.syncEngine.enqueueMessage(
            coupleId: couple.id,
            senderId: uid,
            kind: "photo",
            body: trimmed.isEmpty ? nil : trimmed,
            localMediaFilename: name,
            replyTo: replyId,
            isOneTime: isOneTimeMode
        )
        isOneTimeMode = false
        pendingPhotoData = nil
        pendingPhotoCaption = ""
        draftText = ""
        env.replyingToMessage = nil
        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .failed(let reason) = outcome {
            oneTimeError = "Chưa gửi được ảnh: \(reason)"
        } else {
            await env.refreshDelta()
        }
    }

    private func sendVoiceNote() async {
        guard let couple = env.couple, let uid = env.activeUserId,
              let url = env.voiceHaptic.recordedFileURL,
              let data = try? Data(contentsOf: url) else { return }
        oneTimeError = nil
        let name = "voice_\(UUID().uuidString.lowercased()).m4a"
        _ = try? env.mediaStore.writeProtectedData(data, filename: name)
        env.voiceHaptic.cancelRecording()
        let outbox = env.syncEngine.enqueueMessage(coupleId: couple.id, senderId: uid, kind: "voice", body: nil, localMediaFilename: name)
        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .failed(let reason) = outcome {
            oneTimeError = "Chưa gửi được tin nhắn thoại: \(reason)"
        } else {
            await env.refreshDelta()
        }
    }

    private func recall(_ msg: ChatMessageItem) async {
        oneTimeError = nil
        if let idx = env.messages.firstIndex(where: { $0.id == msg.id }) {
            env.messages[idx].recalledAt = env.clock.now
            env.messages[idx].body = nil
            env.messages[idx].isPinned = false
            env.messages[idx].reactions = [:]
        }
        do {
            try await env.gateway.recallMessage(messageId: msg.id)
            UsTwoHaptics.success()
            await env.refreshDelta()
            env.updateWidgetSnapshot()
        } catch {
            oneTimeError = "Chưa thu hồi được: \(error.localizedDescription)"
            await env.refreshDelta()
        }
    }

    private func react(_ msg: ChatMessageItem, emoji: String) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        oneTimeError = nil
        if let idx = env.messages.firstIndex(where: { $0.id == msg.id }) {
            env.messages[idx].reactions[uid] = emoji
        }
        do {
            try await env.gateway.reactToMessage(coupleId: couple.id, messageId: msg.id, emoji: emoji)
            UsTwoHaptics.light()
            await env.refreshDelta()
        } catch {
            oneTimeError = "Chưa thả cảm xúc được: \(error.localizedDescription)"
            await env.refreshDelta()
        }
    }

    private func togglePin(_ msg: ChatMessageItem) async {
        oneTimeError = nil
        let nextState = !msg.isPinned
        if let idx = env.messages.firstIndex(where: { $0.id == msg.id }) {
            env.messages[idx].isPinned = nextState
        }
        do {
            try await env.gateway.togglePinMessage(messageId: msg.id, isPinned: nextState)
            UsTwoHaptics.light()
            await env.refreshDelta()
        } catch {
            oneTimeError = "Chưa ghim được tin nhắn: \(error.localizedDescription)"
            await env.refreshDelta()
        }
    }
}

/// Interactive swipe-right-to-reply wrapper: physically slides the bubble right and reveals a reply icon with haptic cue.
private struct SwipeToReplyRow<Content: View>: View {
    let isEnabled: Bool
    let onTriggerReply: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var dragX: CGFloat = 0
    @State private var didFireHaptic = false
    private let triggerThreshold: CGFloat = 44
    private let maxDrag: CGFloat = 62

    var body: some View {
        ZStack(alignment: .leading) {
            if dragX > 4 {
                let progress = min(1.0, dragX / triggerThreshold)
                Image(systemName: "arrowshape.turn.up.left.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(progress >= 1.0 ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                    .frame(width: 30, height: 30)
                    .background(progress >= 1.0 ? UsTwoTheme.accent : UsTwoTheme.accentSoft)
                    .clipShape(Circle())
                    .scaleEffect(0.65 + 0.35 * progress)
                    .opacity(Double(progress))
                    .padding(.leading, 4)
            }

            content()
                .offset(x: dragX)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 14, coordinateSpace: .local)
                .onChanged { value in
                    guard isEnabled else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard dx > 0, dx > abs(dy) * 1.25 else { return }
                    let clamped = min(maxDrag, dx * 0.72)
                    dragX = clamped
                    if clamped >= triggerThreshold && !didFireHaptic {
                        didFireHaptic = true
                        UsTwoHaptics.light()
                    }
                }
                .onEnded { _ in
                    let shouldTrigger = dragX >= triggerThreshold
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                        dragX = 0
                    }
                    didFireHaptic = false
                    if shouldTrigger && isEnabled {
                        onTriggerReply()
                    }
                }
        )
    }
}
private struct ChatMediaThumbnailView: View {
    @Environment(AppEnvironment.self) private var env
    let mediaId: UUID
    let width: CGFloat
    let height: CGFloat
    let onTap: (Data) -> Void
    @State private var loadedData: Data?

    init(mediaId: UUID, width: CGFloat = 210, height: CGFloat = 220, onTap: @escaping (Data) -> Void) {
        self.mediaId = mediaId
        self.width = width
        self.height = height
        self.onTap = onTap
    }

    var body: some View {
        Group {
            if let data = loadedData ?? env.mediaCache[mediaId], let uiImage = UIImage(data: data) {
                Color.clear
                    .frame(width: width, height: height)
                    .overlay {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onTap(data)
                    }
            } else {
                ZStack {
                    UsTwoTheme.surfaceElevated
                    ProgressView()
                        .tint(UsTwoTheme.textSecondary)
                }
                .frame(width: width, height: height)
            }
        }
        .task(id: mediaId) {
            if loadedData == nil {
                loadedData = await env.loadMediaData(mediaId: mediaId)
            }
        }
    }
}
