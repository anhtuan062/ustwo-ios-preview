import AVFoundation
import AVKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct ChatPickedVideoTransferable: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copyURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo_chat_pick_\(UUID().uuidString.lowercased()).mov")
            try? FileManager.default.removeItem(at: copyURL)
            try FileManager.default.copyItem(at: received.file, to: copyURL)
            return Self(url: copyURL)
        }
    }
}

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
    @State private var pendingVideoURL: URL?
    @State private var pendingVideoData: Data?
    @State private var pendingPhotoCaption = ""
    @State private var isSendingPhoto = false
    @State private var isProcessingChatVideo = false

    @State private var expandedTimestampMessageId: UUID?
    @State private var showExpandedComposerActions = false
    @State private var doubleTapHeartMessageId: UUID?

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
    @State private var scrollToBottomTrigger = 0
    @State private var chatScrollPosition = ScrollPosition(edge: .bottom)
    @State private var isSendingVoice = false
    @State private var copyToastText: String?
    @FocusState private var isComposerFocused: Bool
    @FocusState private var isSearchFocused: Bool

    private func showTransientToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) {
            copyToastText = text
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1600))
            if copyToastText == text {
                withAnimation(.easeIn(duration: 0.2)) {
                    copyToastText = nil
                }
            }
        }
    }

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

                    ZStack(alignment: .bottomTrailing) {
                        ScrollViewReader { proxy in
                            ScrollView(showsIndicators: false) {
                                VStack(spacing: 0) {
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
                                    }

                                    // Non-lazy bottom anchor so ScrollViewReader can ALWAYS reach the bottom reliably!
                                    Color.clear
                                        .frame(height: 6)
                                        .id("chat_bottom_anchor")
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                            }
                            .scrollPosition($chatScrollPosition)
                            .defaultScrollAnchor(.bottom)
                            .scrollDismissesKeyboard(.interactively)
                            .onScrollGeometryChange(for: Bool.self) { geo in
                                let distanceFromBottom = geo.contentSize.height - geo.visibleRect.maxY
                                return distanceFromBottom <= 100
                            } action: { _, nearBottom in
                                withAnimation(.easeOut(duration: 0.16)) {
                                    isNearBottom = nearBottom
                                }
                                if nearBottom {
                                    hasUnreadBelow = false
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if isComposerFocused || isSearchFocused {
                                    dismissChatKeyboard()
                                }
                            }
                            .onAppear {
                                Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(60))
                                    if let focused = env.focusedMessageId, displayedMessages.contains(where: { $0.id == focused }) {
                                        proxy.scrollTo(focused, anchor: .center)
                                        env.focusedMessageId = nil
                                        hasScrolledInitially = true
                                    } else if !displayedMessages.isEmpty {
                                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                        isNearBottom = true
                                        hasUnreadBelow = false
                                        hasScrolledInitially = true
                                    }
                                }
                            }
                            .onChange(of: env.selectedTab) { _, tab in
                                guard tab == .chat else { return }
                                Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(60))
                                    if let focused = env.focusedMessageId, displayedMessages.contains(where: { $0.id == focused }) {
                                        jumpAndHighlight(focused, proxy: proxy)
                                        env.focusedMessageId = nil
                                    } else if !displayedMessages.isEmpty {
                                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                        isNearBottom = true
                                        hasUnreadBelow = false
                                    }
                                }
                            }
                            .onChange(of: scrollToBottomTrigger) { _, _ in
                                Task { @MainActor in
                                    withAnimation(.easeOut(duration: 0.25)) {
                                        chatScrollPosition.scrollTo(edge: .bottom)
                                    }
                                    try? await Task.sleep(for: .milliseconds(60))
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                    }
                                    hasUnreadBelow = false
                                }
                            }
                            .onChange(of: isComposerFocused) { _, focused in
                                if focused {
                                    showExpandedComposerActions = false
                                    if isNearBottom && !displayedMessages.isEmpty {
                                        Task { @MainActor in
                                            try? await Task.sleep(for: .milliseconds(160))
                                            withAnimation(UsTwoTheme.quickAnimation) {
                                                proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                            }
                                        }
                                    }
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
                            .onChange(of: displayedMessages.last?.id) { _, newLastId in
                                guard newLastId != nil, let last = displayedMessages.last else { return }
                                if !hasScrolledInitially || isNearBottom || last.senderId == env.activeUserId {
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(40))
                                        withAnimation(UsTwoTheme.quickAnimation) {
                                            proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                        }
                                        isNearBottom = true
                                        hasScrolledInitially = true
                                        hasUnreadBelow = false
                                    }
                                } else {
                                    hasUnreadBelow = true
                                }
                                Task { await markLatestPartnerMessageReadIfPermitted() }
                            }
                        }

                        // Sibling floating scroll-to-bottom button (never hijacked by ScrollView tap gesture!)
                        if !isNearBottom || hasUnreadBelow {
                            Button {
                                UsTwoHaptics.light()
                                scrollToBottomTrigger += 1
                            } label: {
                                HStack(spacing: 5) {
                                    if hasUnreadBelow {
                                        Text("Tin mới")
                                            .font(.caption.weight(.semibold))
                                    }
                                    Image(systemName: "arrow.down")
                                        .font(.system(size: 13.5, weight: .bold))
                                }
                                .foregroundStyle(hasUnreadBelow ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                .padding(.horizontal, hasUnreadBelow ? 13 : 11)
                                .padding(.vertical, 10)
                                .background(hasUnreadBelow ? UsTwoTheme.accent : UsTwoTheme.surface)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(hasUnreadBelow ? Color.clear : UsTwoTheme.divider, lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, 14)
                            .padding(.bottom, 12)
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                            .accessibilityLabel("Cuộn xuống tin nhắn mới nhất")
                        }
                    }

                    composerArea
                }
                .blur(radius: actionOverlayMessage != nil ? 12 : 0)
                .scaleEffect(actionOverlayMessage != nil ? 0.985 : 1.0)
                .animation(.easeOut(duration: 0.2), value: actionOverlayMessage?.id)
                .allowsHitTesting(actionOverlayMessage == nil)

                if let toast = copyToastText {
                    VStack {
                        Spacer()
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.onAccent)
                            Text(toast)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.onAccent)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(UsTwoTheme.textPrimary.opacity(0.92))
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                        .padding(.bottom, 84)
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(45)
                }

                if let overlayMsg = actionOverlayMessage {
                    messageActionOverlay(for: overlayMsg)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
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
                get: { pendingPhotoData != nil || pendingVideoURL != nil },
                set: {
                    if !$0 {
                        if let u = pendingVideoURL { try? FileManager.default.removeItem(at: u) }
                        pendingPhotoData = nil
                        pendingVideoURL = nil
                        pendingVideoData = nil
                        pendingPhotoCaption = ""
                    }
                }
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
                if let data = fullScreenImageData {
                    if CameraMediaProcessor.isMP4VideoData(data) {
                        ChatFullScreenVideoView(mp4Data: data) {
                            fullScreenImageData = nil
                        }
                    } else if let img = UIImage(data: data) {
                        simplePhotoLightbox(image: img, isOneTime: false) {
                            fullScreenImageData = nil
                        }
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
        let showPin = !isRecalled && msg.isPinned
        let showReactions = !isRecalled && !msg.reactions.isEmpty
        let showDelivery = isSelf && (isLastOutgoing || msg.deliveryState == .failed)
        let showExpandedTime = expandedTimestampMessageId == msg.id

        return SwipeToReplyRow(isEnabled: !isRecalled, isSelf: isSelf, onTriggerReply: {
            env.replyingToMessage = msg
            isComposerFocused = true
        }) {
            HStack(alignment: .bottom, spacing: 7) {
                if isSelf {
                    Spacer(minLength: 48)
                } else {
                    // Meta Messenger / Instagram DM partner mini-avatar on the last incoming bubble of a group
                    if isLastInGroup {
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 26,
                            accent: UsTwoTheme.accent,
                            borderColor: UsTwoTheme.divider,
                            borderWidth: 0.8
                        )
                        .padding(.bottom, showReactions ? 10 : 2)
                    } else {
                        Color.clear.frame(width: 26, height: 1)
                    }
                }

                VStack(alignment: isSelf ? .trailing : .leading, spacing: 3) {
                    ZStack(alignment: isSelf ? .bottomLeading : .bottomTrailing) {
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
                        .overlay {
                            if doubleTapHeartMessageId == msg.id {
                                Text("❤️")
                                    .font(.system(size: 36))
                                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                                    .allowsHitTesting(false)
                            }
                        }
                        .onTapGesture(count: 2) {
                            guard !isRecalled else { return }
                            UsTwoHaptics.light()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.65)) {
                                doubleTapHeartMessageId = msg.id
                            }
                            Task {
                                await react(msg, emoji: "❤️")
                                try? await Task.sleep(for: .milliseconds(650))
                                if doubleTapHeartMessageId == msg.id {
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        doubleTapHeartMessageId = nil
                                    }
                                }
                            }
                        }
                        .onTapGesture(count: 1) {
                            if isComposerFocused {
                                dismissChatKeyboard()
                            } else {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    expandedTimestampMessageId = (expandedTimestampMessageId == msg.id) ? nil : msg.id
                                }
                            }
                        }
                        .onLongPressGesture(minimumDuration: 0.30) {
                            guard !isRecalled else { return }
                            UsTwoHaptics.medium()
                            dismissChatKeyboard()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                actionOverlayMessage = msg
                            }
                        }

                        // Meta-style overlapping reaction pill tucked neatly on bottom corner of bubble
                        if showReactions {
                            let emojis = Array(msg.reactions.values)
                            HStack(spacing: 2) {
                                Text(emojis.joined(separator: ""))
                                    .font(.system(size: 13))
                                if emojis.count > 1 {
                                    Text("\(emojis.count)")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(UsTwoTheme.surface)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(UsTwoTheme.background, lineWidth: 2))
                            .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                            .offset(x: isSelf ? -6 : 6, y: 11)
                            .allowsHitTesting(false)
                        }
                    }
                    .padding(.bottom, showReactions ? 10 : 0)

                    if showExpandedTime {
                        Text(msg.createdAt.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .padding(.horizontal, 4)
                            .transition(.opacity)
                    }

                    // Pin badge & Meta-style Delivery / Mini-Avatar Read Receipt on last outgoing
                    if showPin || showDelivery {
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
                                } else if msg.deliveryState == .read && env.sharingSettings.shareReadReceipts {
                                    HStack(spacing: 4) {
                                        AvatarBadgeView(
                                            initials: String(env.partnerDisplayLabel.prefix(1)),
                                            imageData: env.resolvedPartnerAvatarData,
                                            size: 15,
                                            accent: UsTwoTheme.accent
                                        )
                                        Text("Đã xem")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                } else {
                                    let label = deliveryLabel(msg.deliveryState)
                                    if !label.isEmpty {
                                        Text(label)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                }
                            }
                        }
                        .padding(.top, 1)
                    }
                }

                if !isSelf { Spacer(minLength: 48) }
            }
        }
    }

    // MARK: - Meta Messenger / Instagram DM Spotlight Long-Press Overlay

    private func messageActionOverlay(for msg: ChatMessageItem) -> some View {
        let isSelf = msg.senderId == env.activeUserId
        let ownEmoji = env.activeUserId.flatMap { msg.reactions[$0] }
        let horizontalAlign: HorizontalAlignment = isSelf ? .trailing : .leading
        let replyTarget: ChatMessageItem? = msg.replyToMessageId.flatMap { rid in
            env.messages.first(where: { $0.id == rid })
        }

        return ZStack {
            // Full-screen frosted blur + dark veil completely hiding background messages, header & composer
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.46))
                .ignoresSafeArea()

            GeometryReader { geo in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        Spacer(minLength: 24)

                        VStack(alignment: horizontalAlign, spacing: 12) {
                            // 1. Floating Horizontal Reaction Bar directly above the spotlighted message
                            HStack(spacing: 4) {
                                ForEach(quickReactionEmojis, id: \.self) { emoji in
                                    let selected = ownEmoji == emoji
                                    Button {
                                        UsTwoHaptics.light()
                                        withAnimation(.easeOut(duration: 0.16)) {
                                            actionOverlayMessage = nil
                                        }
                                        Task { await react(msg, emoji: emoji) }
                                    } label: {
                                        Text(emoji)
                                            .font(.system(size: 28))
                                            .frame(width: 44, height: 44)
                                            .background(selected ? UsTwoTheme.accentSoft : Color.clear)
                                            .clipShape(Circle())
                                            .scaleEffect(selected ? 1.12 : 1.0)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(UsTwoTheme.surface)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.8))
                            .shadow(color: .black.opacity(0.24), radius: 16, y: 6)

                            // 2. Spotlighted Real Message Bubble / Photo in crisp focus aligned to sender side
                            VStack(alignment: horizontalAlign, spacing: 4) {
                                Group {
                                    if let target = replyTarget {
                                        VStack(alignment: .leading, spacing: 0) {
                                            attachedQuoteHeader(target: target)
                                            bubbleInnerContent(msg, isSelf: isSelf)
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 10)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                                                .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                        }
                                        .frame(maxWidth: 268, alignment: .leading)
                                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    } else {
                                        bubbleContainer(msg, isSelf: isSelf, isLastInGroup: true)
                                    }
                                }
                                .allowsHitTesting(false)
                                .shadow(color: .black.opacity(0.30), radius: 20, y: 8)

                                Text(msg.createdAt.formatted(date: .omitted, time: .shortened))
                                    .font(.caption2.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.82))
                                    .padding(.horizontal, 6)
                            }

                            // 3. Compact Meta-Style Action Menu Card aligned under the spotlighted message
                            VStack(spacing: 0) {
                                overlayActionButton(title: "Trả lời", icon: "arrowshape.turn.up.left") {
                                    actionOverlayMessage = nil
                                    env.replyingToMessage = msg
                                    isComposerFocused = true
                                }
                                Divider().overlay(UsTwoTheme.divider)

                                overlayActionButton(
                                    title: msg.isPinned ? "Bỏ ghim" : "Ghim tin nhắn",
                                    icon: msg.isPinned ? "pin.slash" : "pin"
                                ) {
                                    actionOverlayMessage = nil
                                    Task { await togglePin(msg) }
                                }

                                if let body = msg.body, !body.isEmpty {
                                    Divider().overlay(UsTwoTheme.divider)
                                    overlayActionButton(title: "Sao chép", icon: "doc.on.doc") {
                                        UIPasteboard.general.string = body
                                        UsTwoHaptics.success()
                                        actionOverlayMessage = nil
                                        showTransientToast("Đã sao chép tin nhắn")
                                    }
                                }

                                if isSelf && msg.recalledAt == nil {
                                    Divider().overlay(UsTwoTheme.divider)
                                    overlayActionButton(title: "Thu hồi", icon: "arrow.uturn.backward", isDestructive: true) {
                                        actionOverlayMessage = nil
                                        Task { await recall(msg) }
                                    }
                                }
                            }
                            .background(UsTwoTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 0.7))
                            .frame(width: 236)
                            .shadow(color: .black.opacity(0.24), radius: 18, y: 8)
                        }
                        .frame(maxWidth: .infinity, alignment: isSelf ? .trailing : .leading)
                        .padding(.horizontal, 18)

                        Spacer(minLength: 24)
                    }
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.18)) {
                            actionOverlayMessage = nil
                        }
                    }
                }
            }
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
        let isPhotoCard = (msg.kind == "photo" || msg.kind == "moment" || msg.kind == "video") && msg.recalledAt == nil && !msg.isOneTime
        let isPureEmojiText = msg.kind == "text" && msg.recalledAt == nil && !msg.isOneTime && isPureShortEmoji(msg.body)

        if isPhotoCard, let mediaId = msg.mediaId {
            // Photo/Video and caption separated cleanly so long-pressing or tapping text NEVER hijacks into lightbox!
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
        } else if isPureEmojiText, let body = msg.body {
            // Meta Messenger / Instagram DM expressive jumbo emoji (borderless)
            Text(body.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(size: 40))
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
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

    private func isPureShortEmoji(_ text: String?) -> Bool {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty, trimmed.count <= 3 else { return false }
        return trimmed.allSatisfy { char in
            char.unicodeScalars.contains { scalar in
                scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && scalar.value > 0x238C)
            }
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

    /// Meta Messenger / Instagram DM voice message bubble with crisp play circle, dynamic waveform & countdown
    private func voiceBubbleContent(_ msg: ChatMessageItem, isSelf: Bool) -> some View {
        let isThisPlaying = env.voiceHaptic.isPlaying && env.voiceHaptic.playingMessageId == msg.id
        let progress = isThisPlaying ? env.voiceHaptic.playbackProgress : 0.0
        let barHeights: [CGFloat] = [5, 9, 15, 10, 19, 23, 14, 20, 11, 17, 24, 18, 12, 9, 16, 22, 13, 18, 11, 15, 9, 6]
        let durationLabel: String = {
            if isThisPlaying {
                let remaining = max(0, env.voiceHaptic.playbackDuration * (1.0 - progress))
                return formatDuration(remaining)
            }
            if let cached = env.voiceHaptic.cachedDurations[msg.id], cached > 0 {
                return formatDuration(max(1, cached.rounded()))
            }
            if let raw = msg.body?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                return raw
            }
            if let mid = msg.mediaId,
               let data = env.mediaCache[mid],
               let measured = VoiceAndHapticService.audioDuration(for: data) {
                return formatDuration(max(1, measured.rounded()))
            }
            return "--:--"
        }()

        return HStack(spacing: 10) {
            Button {
                UsTwoHaptics.light()
                Task { await toggleVoicePlayback(for: msg) }
            } label: {
                Image(systemName: isThisPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(isSelf ? UsTwoTheme.accent : UsTwoTheme.surface)
                    .frame(width: 34, height: 34)
                    .background(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                    .clipShape(Circle())
                    .shadow(color: .black.opacity(0.10), radius: 3, y: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isThisPlaying ? "Tạm dừng tin thoại" : "Phát tin thoại")

            HStack(spacing: 2.5) {
                ForEach(Array(barHeights.enumerated()), id: \.offset) { idx, h in
                    let frac = Double(idx + 1) / Double(barHeights.count)
                    let active = isThisPlaying ? (frac <= progress) : true
                    Capsule()
                        .fill((isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary).opacity(active ? 0.92 : 0.28))
                        .frame(width: 2.8, height: h)
                }
            }
            .frame(height: 24)

            Text(durationLabel)
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isSelf ? UsTwoTheme.onAccent.opacity(0.92) : UsTwoTheme.textPrimary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background((isSelf ? Color.white.opacity(0.16) : UsTwoTheme.surface.opacity(0.75)))
                .clipShape(Capsule())
        }
        .frame(minWidth: 196)
        .task(id: msg.mediaId) {
            let hasBody = !(msg.body?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            guard !hasBody,
                  env.voiceHaptic.cachedDurations[msg.id] == nil,
                  let mid = msg.mediaId else { return }
            if let cached = env.mediaCache[mid] {
                env.voiceHaptic.cacheDuration(for: msg.id, data: cached)
            } else if let fetched = await env.loadMediaData(mediaId: mid) {
                env.voiceHaptic.cacheDuration(for: msg.id, data: fetched)
            }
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

            // Meta Messenger / Instagram DM Voice Recording & Preview Dock (replaces text input cleanly)
            if env.voiceHaptic.isRecording || env.voiceHaptic.recordedFileURL != nil {
                metaVoiceRecordingDock
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
            // Meta Messenger / Instagram DM Composer Row (collapsible left tools + Mic inside pill + Quick Heart / Send)
            let isTyping = !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let collapseTools = (isTyping || isComposerFocused) && !showExpandedComposerActions

            HStack(alignment: .bottom, spacing: 8) {
                if collapseTools {
                    Button {
                        UsTwoHaptics.light()
                        withAnimation(UsTwoTheme.quickAnimation) {
                            showExpandedComposerActions = true
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: 34, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Mở rộng công cụ gửi")
                } else {
                    Button {
                        UsTwoHaptics.light()
                        dismissChatKeyboard()
                        showPlusSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: 32, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Thêm tùy chọn gửi")

                    Button {
                        UsTwoHaptics.light()
                        dismissChatKeyboard()
                        env.cameraReplyContext = nil
                        env.pendingOpenCameraSheet = true
                        env.selectedTab = .capture
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: 32, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Mở máy ảnh")

                    PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos])) {
                        if isProcessingChatVideo {
                            ProgressView()
                                .tint(UsTwoTheme.accent)
                                .frame(width: 32, height: UsTwoTheme.minTouchSize)
                        } else {
                            Image(systemName: "photo.fill")
                                .font(.system(size: 19))
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(width: 32, height: UsTwoTheme.minTouchSize)
                        }
                    }
                    .disabled(isProcessingChatVideo)
                    .accessibilityLabel("Chọn ảnh hoặc video kèm lời nhắn")
                }

                HStack(alignment: .center, spacing: 4) {
                    TextField("Nhắn tin", text: $draftText, axis: .vertical)
                        .font(.system(size: 16))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .lineLimit(1...4)
                        .padding(.vertical, 9)
                        .focused($isComposerFocused)

                    if !isTyping {
                        Button {
                            UsTwoHaptics.medium()
                            dismissChatKeyboard()
                            Task { _ = await env.voiceHaptic.startRecording() }
                        } label: {
                            Image(systemName: "mic")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(UsTwoTheme.textPrimary.opacity(0.75))
                                .frame(width: 32, height: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ghi tin nhắn thoại")
                    }

                    Button {
                        UsTwoHaptics.light()
                        dismissChatKeyboard()
                        withAnimation(UsTwoTheme.quickAnimation) {
                            showStickerBar.toggle()
                        }
                    } label: {
                        Image(systemName: "face.smiling")
                            .font(.system(size: 19, weight: .regular))
                            .foregroundStyle(showStickerBar ? UsTwoTheme.accent : UsTwoTheme.textPrimary.opacity(0.72))
                            .frame(width: 32, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chọn nhãn dán")
                }
                .padding(.leading, 14)
                .padding(.trailing, 6)
                .background(UsTwoTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(UsTwoTheme.divider.opacity(1.3), lineWidth: 1)
                )

                if !isTyping {
                    Button {
                        UsTwoHaptics.medium()
                        Task { await sendQuickHeart() }
                    } label: {
                        Text("❤️")
                            .font(.system(size: 24))
                            .frame(width: 42, height: 42)
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .accessibilityLabel("Gửi nhanh trái tim")
                } else {
                    Button {
                        UsTwoHaptics.light()
                        Task { await sendTextMessage() }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(width: 40, height: 40)
                            .background(UsTwoTheme.accent)
                            .clipShape(Circle())
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .accessibilityLabel("Gửi tin nhắn")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(UsTwoTheme.background)
            }
        }
    }

    /// Meta Messenger / Instagram DM Voice Recording & Preview Bar (Trash + Live Waveform Pill + 1-Tap Send)
    private var metaVoiceRecordingDock: some View {
        let isRec = env.voiceHaptic.isRecording
        let isPaused = env.voiceHaptic.isRecordingPaused
        let isPreviewPlaying = env.voiceHaptic.isPlaying && env.voiceHaptic.playingMessageId == nil
        let samples = env.voiceHaptic.waveformSamples
        let barCount = 26
        let displayBars: [CGFloat] = {
            if samples.isEmpty {
                return Array(repeating: CGFloat(0.22), count: barCount)
            }
            let slice = Array(samples.suffix(barCount))
            if slice.count < barCount {
                return Array(repeating: CGFloat(0.18), count: barCount - slice.count) + slice
            }
            return slice
        }()

        return HStack(spacing: 10) {
            // Left: Circular Trash button to cancel immediately
            Button {
                UsTwoHaptics.light()
                withAnimation(.easeOut(duration: 0.18)) {
                    env.voiceHaptic.cancelRecording()
                }
            } label: {
                Image(systemName: "trash.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(UsTwoTheme.statusDanger)
                    .frame(width: 40, height: 40)
                    .background(UsTwoTheme.statusDanger.opacity(0.12))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hủy ghi âm")

            // Center: Meta-style Solid Pill (Recording) or Preview Capsule (Stopped)
            HStack(spacing: 10) {
                if isRec {
                    // Stop button (switches to preview)
                    Button {
                        UsTwoHaptics.light()
                        env.voiceHaptic.stopRecording()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: 30, height: 30)
                            .background(Color.white)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dừng ghi âm để nghe lại")
                } else {
                    // Play / Pause preview button
                    Button {
                        UsTwoHaptics.light()
                        env.voiceHaptic.togglePreviewPlayback()
                    } label: {
                        Image(systemName: isPreviewPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(width: 30, height: 30)
                            .background(UsTwoTheme.accent)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isPreviewPlaying ? "Tạm dừng nghe lại" : "Nghe lại bản ghi")
                }

                // Live Animated Waveform Bars
                HStack(spacing: 2.5) {
                    ForEach(Array(displayBars.enumerated()), id: \.offset) { idx, level in
                        let frac = Double(idx + 1) / Double(barCount)
                        let played = !isRec && isPreviewPlaying ? (frac <= env.voiceHaptic.playbackProgress) : true
                        Capsule()
                            .fill(
                                isRec
                                    ? Color.white.opacity(isPaused ? 0.45 : 0.92)
                                    : UsTwoTheme.accent.opacity(played ? 0.9 : 0.28)
                            )
                            .frame(width: 2.6, height: max(4, level * 22))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .animation(.easeOut(duration: 0.08), value: samples.count)

                // Crisp Monospaced Duration Pill
                Text(formatDuration(env.voiceHaptic.recordedDuration))
                    .font(.system(size: 12.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(isRec ? UsTwoTheme.accent : UsTwoTheme.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(isRec ? Color.white : UsTwoTheme.surface)
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 8)
            .frame(height: 44)
            .background(isRec ? UsTwoTheme.accent : UsTwoTheme.accentSoft)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(isRec ? Color.clear : UsTwoTheme.accent.opacity(0.28), lineWidth: 1)
            )

            // Right: 1-Tap Send Button (auto-stops if still recording & sends immediately like Messenger!)
            Button {
                guard !isSendingVoice else { return }
                UsTwoHaptics.medium()
                isSendingVoice = true
                Task {
                    if env.voiceHaptic.isRecording {
                        env.voiceHaptic.stopRecording()
                        try? await Task.sleep(for: .milliseconds(80))
                    }
                    await sendVoiceNote()
                    isSendingVoice = false
                }
            } label: {
                Group {
                    if isSendingVoice {
                        ProgressView().tint(UsTwoTheme.onAccent).controlSize(.small)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                    }
                }
                .frame(width: 40, height: 40)
                .background(UsTwoTheme.accent)
                .clipShape(Circle())
            }
            .buttonStyle(UsTwoTactileButtonStyle())
            .disabled(isSendingVoice)
            .accessibilityLabel("Gửi tin nhắn thoại")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(UsTwoTheme.background)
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
        let sharedMedia = env.messages.filter {
            ($0.kind == "photo" || $0.kind == "video" || $0.kind == "moment")
                && $0.recalledAt == nil && !$0.isOneTime && $0.mediaId != nil
        }.reversed()

        return NavigationStack {
            List {
                // Meta Messenger-style centered profile + 3 circular quick actions
                Section {
                    VStack(spacing: 12) {
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 72,
                            accent: UsTwoTheme.accent,
                            borderColor: UsTwoTheme.divider,
                            borderWidth: 1.5
                        )
                        VStack(spacing: 3) {
                            Text(env.partnerDisplayLabel)
                                .font(UsTwoTheme.editorialTitle(22))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            if let statusText = AppEnvironment.formatStatusDisplay(env.activePartnerStatus) {
                                Text(statusText)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.accent)
                            }
                        }

                        HStack(spacing: 26) {
                            metaInfoQuickAction(icon: "magnifyingglass", title: "Tìm kiếm") {
                                showChatInfoSheet = false
                                showSearch = true
                                isSearchFocused = true
                            }
                            metaInfoQuickAction(icon: "photo.on.rectangle", title: "Album") {
                                showChatInfoSheet = false
                                env.navigateToUs(.albumAndMemoryMap)
                            }
                            metaInfoQuickAction(icon: "lock.shield", title: "Riêng tư") {
                                showChatInfoSheet = false
                                env.navigateToUs(.privacySettings)
                            }
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }

                if !sharedMedia.isEmpty {
                    Section("Ảnh & Video trong cuộc trò chuyện (\(sharedMedia.count))") {
                        let cols = [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)]
                        LazyVGrid(columns: cols, spacing: 4) {
                            ForEach(Array(sharedMedia.prefix(12))) { item in
                                if let mid = item.mediaId {
                                    ChatMediaThumbnailView(mediaId: mid, width: 104, height: 104) { data in
                                        showChatInfoSheet = false
                                        fullScreenImageData = data
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                        }
                        .padding(.vertical, 4)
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

    private func metaInfoQuickAction(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(UsTwoTheme.surfaceElevated)
                    .clipShape(Circle())
                Text(title)
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func sendQuickHeart() async {
        draftText = "❤️"
        await sendTextMessage()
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
        let isVideo = pendingVideoURL != nil
        return NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        if let vidURL = pendingVideoURL {
                            SquareVideoLoopView(videoURL: vidURL, isMuted: false)
                                .aspectRatio(1, contentMode: .fit)
                                .frame(maxHeight: 340)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else if let data = pendingPhotoData, let img = UIImage(data: data) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 340)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        VStack(spacing: 6) {
                            TextField(isVideo ? "Thêm lời nhắn kèm video (tùy chọn)…" : "Thêm lời nhắn kèm ảnh (tùy chọn)…", text: $pendingPhotoCaption, axis: .vertical)
                                .lineLimit(1...4)
                                .font(.body)
                                .padding(.vertical, 8)
                            Divider().overlay(UsTwoTheme.divider)
                        }

                        if !isVideo {
                            Toggle("Chỉ xem 1 lần", isOn: $isOneTimeMode)
                                .tint(UsTwoTheme.accent)
                        }

                        UsTwoPrimaryButton(isVideo ? "Gửi video" : "Gửi ảnh", isLoading: isSendingPhoto) {
                            Task { await sendPendingChatPhoto() }
                        }
                    }
                    .padding(18)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(isVideo ? "Gửi video trong Chat" : "Gửi ảnh trong Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") {
                        if let u = pendingVideoURL { try? FileManager.default.removeItem(at: u) }
                        pendingPhotoData = nil
                        pendingVideoURL = nil
                        pendingVideoData = nil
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
        let isVideoItem = item.supportedContentTypes.contains { $0.conforms(to: .movie) || $0.conforms(to: .video) }
        if isVideoItem {
            isProcessingChatVideo = true
            oneTimeError = nil
            defer { isProcessingChatVideo = false }
            if let picked = try? await item.loadTransferable(type: ChatPickedVideoTransferable.self),
               let processed = await CameraMediaProcessor.processVideo(inputURL: picked.url, maxDurationSeconds: 15.0) {
                try? FileManager.default.removeItem(at: picked.url)
                let previewURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ustwo_chat_prev_\(UUID().uuidString.lowercased()).mp4")
                try? processed.mp4Data.write(to: previewURL, options: .atomic)
                pendingPhotoCaption = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
                pendingVideoURL = previewURL
                pendingVideoData = processed.mp4Data
                pendingPhotoData = nil
            } else {
                oneTimeError = "Không thể xử lý video (tối đa 15 giây, dưới 25 MB)."
            }
            return
        }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        pendingPhotoCaption = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingVideoURL = nil
        pendingVideoData = nil
        pendingPhotoData = data
    }

    private func sendPendingChatPhoto() async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        isSendingPhoto = true
        oneTimeError = nil
        defer { isSendingPhoto = false }

        let trimmed = pendingPhotoCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        let replyMsg = env.replyingToMessage
        let replyId: UUID? = (replyMsg?.clientMessageId.hasPrefix("moment-ref:") == true) ? nil : replyMsg?.id

        let outbox: OutboxItem
        if let mp4Data = pendingVideoData {
            let name = "chat_\(UUID().uuidString.lowercased()).mp4"
            _ = try? env.mediaStore.writeProtectedData(mp4Data, filename: name)
            outbox = env.syncEngine.enqueueMessage(
                coupleId: couple.id,
                senderId: uid,
                kind: "video",
                body: trimmed.isEmpty ? nil : trimmed,
                localMediaFilename: name,
                replyTo: replyId,
                isOneTime: false
            )
        } else if let rawData = pendingPhotoData,
                  let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: rawData) {
            let name = "chat_\(UUID().uuidString.lowercased()).jpg"
            _ = try? env.mediaStore.writeProtectedData(processed.fullJpegData, filename: name)
            outbox = env.syncEngine.enqueueMessage(
                coupleId: couple.id,
                senderId: uid,
                kind: "photo",
                body: trimmed.isEmpty ? nil : trimmed,
                localMediaFilename: name,
                replyTo: replyId,
                isOneTime: isOneTimeMode
            )
        } else {
            return
        }

        isOneTimeMode = false
        if let u = pendingVideoURL { try? FileManager.default.removeItem(at: u) }
        pendingPhotoData = nil
        pendingVideoURL = nil
        pendingVideoData = nil
        pendingPhotoCaption = ""
        draftText = ""
        env.replyingToMessage = nil
        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .failed(let reason) = outcome {
            oneTimeError = "Chưa gửi được media: \(reason)"
        } else {
            await env.refreshDelta()
        }
    }

    private func sendVoiceNote() async {
        guard let couple = env.couple, let uid = env.activeUserId,
              let url = env.voiceHaptic.recordedFileURL,
              let data = try? Data(contentsOf: url) else { return }
        oneTimeError = nil
        let actualSeconds = VoiceAndHapticService.audioDuration(for: data) ?? env.voiceHaptic.recordedDuration
        let durationBody = formatDuration(max(1, actualSeconds.rounded()))
        let name = "voice_\(UUID().uuidString.lowercased()).m4a"
        _ = try? env.mediaStore.writeProtectedData(data, filename: name)
        env.voiceHaptic.cancelRecording()
        let outbox = env.syncEngine.enqueueMessage(coupleId: couple.id, senderId: uid, kind: "voice", body: durationBody, localMediaFilename: name)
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

/// Interactive Messenger/IG-style swipe-to-reply wrapper:
/// - Incoming messages (left): swipe RIGHT into center -> reply icon reveals on the left.
/// - Own messages (right): swipe LEFT into center -> reply icon reveals on the right.
private struct SwipeToReplyRow<Content: View>: View {
    let isEnabled: Bool
    let isSelf: Bool
    let onTriggerReply: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var dragAmount: CGFloat = 0
    @State private var didFireHaptic = false
    private let triggerThreshold: CGFloat = 44
    private let maxDrag: CGFloat = 62

    var body: some View {
        ZStack(alignment: isSelf ? .trailing : .leading) {
            if dragAmount > 4 {
                let progress = min(1.0, dragAmount / triggerThreshold)
                Image(systemName: "arrowshape.turn.up.left.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(progress >= 1.0 ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                    .frame(width: 30, height: 30)
                    .background(progress >= 1.0 ? UsTwoTheme.accent : UsTwoTheme.accentSoft)
                    .clipShape(Circle())
                    .scaleEffect(0.65 + 0.35 * progress)
                    .opacity(Double(progress))
                    .padding(isSelf ? .trailing : .leading, 4)
            }

            content()
                .offset(x: isSelf ? -dragAmount : dragAmount)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 14, coordinateSpace: .local)
                .onChanged { value in
                    guard isEnabled else { return }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    let directionalDx = isSelf ? -dx : dx
                    guard directionalDx > 0, directionalDx > abs(dy) * 1.25 else { return }
                    let clamped = min(maxDrag, directionalDx * 0.72)
                    dragAmount = clamped
                    if clamped >= triggerThreshold && !didFireHaptic {
                        didFireHaptic = true
                        UsTwoHaptics.light()
                    }
                }
                .onEnded { _ in
                    let shouldTrigger = dragAmount >= triggerThreshold
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                        dragAmount = 0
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
    @State private var videoPoster: UIImage?

    init(mediaId: UUID, width: CGFloat = 210, height: CGFloat = 220, onTap: @escaping (Data) -> Void) {
        self.mediaId = mediaId
        self.width = width
        self.height = height
        self.onTap = onTap
    }

    var body: some View {
        Group {
            if let data = loadedData ?? env.mediaCache[mediaId] {
                if CameraMediaProcessor.isMP4VideoData(data) {
                    ZStack {
                        if let poster = videoPoster {
                            Image(uiImage: poster)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Color.black.opacity(0.85)
                        }
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: min(44, width * 0.25)))
                            .foregroundStyle(.white.opacity(0.94))
                            .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                    }
                    .frame(width: width, height: height)
                    .clipped()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onTap(data)
                    }
                } else if let uiImage = UIImage(data: data) {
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
                        Image(systemName: "photo")
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    .frame(width: width, height: height)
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
            let resolved: Data?
            if let existing = loadedData ?? env.mediaCache[mediaId] {
                resolved = existing
            } else {
                resolved = await env.loadMediaData(mediaId: mediaId)
            }
            loadedData = resolved
            if let data = resolved, CameraMediaProcessor.isMP4VideoData(data),
               let thumbBytes = CameraMediaProcessor.extractVideoThumbnailData(fromMP4Data: data, maxDimension: 360) {
                videoPoster = UIImage(data: thumbBytes)
            }
        }
    }
}

private struct ChatFullScreenVideoView: View {
    let mp4Data: Data
    let onClose: () -> Void
    @State private var player: AVPlayer?
    @State private var tempURL: URL?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            } else {
                ProgressView().tint(.white)
            }
            Button {
                player?.pause()
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(18)
            }
        }
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("ustwo_chat_vid_\(UUID().uuidString.lowercased()).mp4")
            try? mp4Data.write(to: url, options: .atomic)
            tempURL = url
            let p = AVPlayer(url: url)
            player = p
            p.play()
        }
        .onDisappear {
            player?.pause()
            player = nil
            if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
        }
    }
}
