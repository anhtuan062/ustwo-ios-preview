import PhotosUI
import SwiftUI
import UIKit

/// Tab 4: Chat — Editorial M03 1-1 Messaging (U16–U20 / B01 / B04 / B05)
/// - Clean top header: Avatar + Name (no fake green online dot, no back arrow, tap name → Chat Info sheet) + Search.
/// - Grouped messages, real inline photo thumbnails + fullscreen viewer, real voice playback with progress/duration,
///   explicit confirmation before consuming one-time media, pin toggle, read-receipt privacy gate, and smart scroll retention.
public struct ChatTabView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.scenePhase) private var scenePhase

    @State private var draftText = ""
    @State private var searchText = ""
    @State private var showSearch = false
    @State private var pinnedOnly = false
    @State private var showPlusSheet = false
    @State private var showStickerBar = false
    @State private var showChatInfoSheet = false
    @State private var selectedPhoto: PhotosPickerItem?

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

    private let builtInStickers = [
        ("hug_bear", "Ôm một cái"),
        ("miss_cloud", "Nhớ nhiều"),
        ("coffee_date", "Đi cà phê nha"),
        ("sleep_moon", "Ngủ ngon nhé"),
        ("cheer_star", "Cố lên"),
        ("sorry_flower", "Làm hòa nhé")
    ]

    private var displayedMessages: [ChatMessageItem] {
        env.messages.filter { msg in
            if pinnedOnly && !msg.isPinned { return false }
            if searchText.isEmpty { return true }
            guard msg.recalledAt == nil else { return false }
            return (msg.body ?? "").localizedCaseInsensitiveContains(searchText)
        }
    }

    private var lastOutgoingId: UUID? {
        displayedMessages.last(where: { $0.senderId == env.activeUserId })?.id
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

                    if showSearch {
                        searchBar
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
                                            title: pinnedOnly ? "Chưa có tin nhắn ghim" : "Bắt đầu cuộc trò chuyện",
                                            subtitle: pinnedOnly
                                                ? "Nhấn giữ một tin nhắn bất kỳ để ghim lại những điều cần nhớ."
                                                : "Nhắn cho \(env.partnerDisplayLabel) một lời chào ấm áp."
                                        )
                                        .padding(.top, 48)
                                    } else {
                                        ForEach(Array(displayedMessages.enumerated()), id: \.element.id) { idx, msg in
                                            let prev = idx > 0 ? displayedMessages[idx - 1] : nil
                                            let showTimeHeader = shouldShowTimeDivider(prev: prev, current: msg)
                                            let groupedWithPrev = isGroupedWithPrevious(prev: prev, current: msg) && !showTimeHeader

                                            if showTimeHeader {
                                                Text(formatSectionTimestamp(msg.createdAt))
                                                    .font(.caption)
                                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                                    .padding(.top, 14)
                                                    .padding(.bottom, 10)
                                            }

                                            messageRow(msg, isLastOutgoing: msg.id == lastOutgoingId)
                                                .padding(.top, groupedWithPrev ? 4 : 10)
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
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                            .onChange(of: displayedMessages.count) { oldCount, newCount in
                                guard newCount > oldCount, let last = displayedMessages.last else { return }
                                if isNearBottom || last.senderId == env.activeUserId {
                                    withAnimation(UsTwoTheme.quickAnimation) {
                                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                                    }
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

                    Divider().overlay(UsTwoTheme.divider)
                    composerArea
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showChatInfoSheet = true
                    } label: {
                        HStack(spacing: 10) {
                            AvatarBadgeView(initials: String(env.partnerDisplayLabel.prefix(1)), size: 32, accent: UsTwoTheme.peach)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(env.partnerDisplayLabel)
                                    .font(.headline)
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                if let status = env.activePartnerStatus {
                                    Text(status.customText ?? status.preset.labelVi)
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Thông tin cuộc trò chuyện với \(env.partnerDisplayLabel)")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        UsTwoHaptics.light()
                        withAnimation(UsTwoTheme.quickAnimation) {
                            showSearch.toggle()
                            if !showSearch {
                                searchText = ""
                                pinnedOnly = false
                            }
                        }
                    } label: {
                        Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                            .font(.body)
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel(showSearch ? "Đóng tìm kiếm" : "Tìm kiếm tin nhắn")
                }
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                Task { await sendChatOnlyPhoto(item: item) }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    env.voiceHaptic.stopAllPlayback()
                } else {
                    Task { await markLatestPartnerMessageReadIfPermitted() }
                }
            }
            .onDisappear {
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

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                TextField("Tìm trong cuộc trò chuyện...", text: $searchText)
                    .font(.subheadline)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(UsTwoTheme.surfaceElevated)
            .clipShape(Capsule())

            Button {
                pinnedOnly.toggle()
            } label: {
                Text("Đã ghim")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(pinnedOnly ? UsTwoTheme.onAccent : UsTwoTheme.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(pinnedOnly ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Message Row (M03)

    private func messageRow(_ msg: ChatMessageItem, isLastOutgoing: Bool) -> some View {
        let isSelf = msg.senderId == env.activeUserId

        return HStack(alignment: .bottom, spacing: 8) {
            if isSelf { Spacer(minLength: 52) }

            VStack(alignment: isSelf ? .trailing : .leading, spacing: 4) {
                if let replyId = msg.replyToMessageId,
                   let target = env.messages.first(where: { $0.id == replyId }) {
                    HStack(spacing: 6) {
                        Rectangle()
                            .fill(UsTwoTheme.accent)
                            .frame(width: 2, height: 14)
                        Text(target.recalledAt != nil ? "Tin nhắn đã thu hồi" : (target.body ?? "Ảnh"))
                            .font(.caption2)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(UsTwoTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                bubbleContainer(msg, isSelf: isSelf)
                    .contextMenu {
                        Button { env.replyingToMessage = msg } label: {
                            Label("Trả lời", systemImage: "arrowshape.turn.up.left")
                        }
                        Button { Task { await react(msg, emoji: "❤️") } } label: {
                            Label("Thả tim", systemImage: "heart")
                        }
                        Button { Task { await togglePin(msg) } } label: {
                            Label(msg.isPinned ? "Bỏ ghim" : "Ghim tin nhắn", systemImage: msg.isPinned ? "pin.slash" : "pin")
                        }
                        if isSelf && msg.recalledAt == nil {
                            Button(role: .destructive) {
                                Task { await recall(msg) }
                            } label: {
                                Label("Thu hồi", systemImage: "arrow.uturn.backward")
                            }
                        }
                    }

                // Reactions & minimal delivery indicator (ONLY on last outgoing or failed, matching M03)
                if !msg.reactions.isEmpty || msg.isPinned || (isSelf && (isLastOutgoing || msg.deliveryState == .failed)) {
                    HStack(spacing: 6) {
                        if msg.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        if !msg.reactions.isEmpty {
                            Text(msg.reactions.values.joined())
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(UsTwoTheme.surface)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                        }
                        if isSelf && (isLastOutgoing || msg.deliveryState == .failed) {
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
                                Text(deliveryLabel(msg.deliveryState))
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                    }
                }
            }

            if !isSelf { Spacer(minLength: 52) }
        }
    }

    @ViewBuilder
    private func bubbleContainer(_ msg: ChatMessageItem, isSelf: Bool) -> some View {
        let isPureMedia = (msg.kind == "photo" || msg.kind == "moment") && msg.recalledAt == nil && !msg.isOneTime && (msg.body?.isEmpty ?? true)

        if isPureMedia, let mediaId = msg.mediaId {
            ChatMediaThumbnailView(mediaId: mediaId) { data in
                fullScreenImageData = data
            }
            .frame(maxWidth: 220)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
        } else {
            bubbleInnerContent(msg, isSelf: isSelf)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.bubbleIncoming)
                .foregroundStyle(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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
        } else if (msg.kind == "photo" || msg.kind == "moment"), let mediaId = msg.mediaId {
            VStack(alignment: .leading, spacing: 8) {
                ChatMediaThumbnailView(mediaId: mediaId) { data in
                    fullScreenImageData = data
                }
                .frame(maxWidth: 210)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                if let body = msg.body, !body.isEmpty {
                    Text(body)
                        .font(.body)
                        .lineSpacing(2)
                }
            }
        } else if msg.kind == "sticker", let key = msg.stickerKey {
            Text(builtInStickers.first(where: { $0.0 == key })?.1 ?? key)
                .font(.body.weight(.medium))
        } else {
            Text(msg.body ?? "")
                .font(.body)
                .lineSpacing(2)
        }
    }

    private func voiceBubbleContent(_ msg: ChatMessageItem, isSelf: Bool) -> some View {
        let isThisPlaying = env.voiceHaptic.isPlaying && env.voiceHaptic.playingMessageId == msg.id
        return HStack(spacing: 10) {
            Button {
                Task { await toggleVoicePlayback(for: msg) }
            } label: {
                Image(systemName: isThisPlaying ? "pause.fill" : "play.fill")
                    .font(.subheadline)
                    .frame(width: 32, height: 32)
                    .background((isSelf ? UsTwoTheme.onAccent : UsTwoTheme.accent).opacity(0.18))
                    .clipShape(Circle())
            }
            .accessibilityLabel(isThisPlaying ? "Tạm dừng tin thoại" : "Phát tin thoại")

            VStack(alignment: .leading, spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill((isSelf ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary).opacity(0.22))
                            .frame(height: 3)
                        Capsule()
                            .fill(isSelf ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                            .frame(width: max(6, geo.size.width * (isThisPlaying ? env.voiceHaptic.playbackProgress : 0)), height: 3)
                    }
                }
                .frame(width: 110, height: 4)

                Text(isThisPlaying ? formatDuration(env.voiceHaptic.playbackDuration) : "Tin nhắn thoại")
                    .font(.caption2)
                    .monospacedDigit()
                    .opacity(0.8)
            }
        }
    }

    // MARK: - Composer Dock (M03)

    private var composerArea: some View {
        VStack(spacing: 8) {
            if let reply = env.replyingToMessage {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(UsTwoTheme.accent)
                        .frame(width: 2, height: 18)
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

            // Explicit scheduled / disappear / one-time pill above composer (U19)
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

            // Clean M03 composer row: [+] [Tin nhắn] [Mic / Send]
            HStack(spacing: 10) {
                Button {
                    UsTwoHaptics.light()
                    showPlusSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(width: 38, height: UsTwoTheme.minTouchSize)
                }
                .accessibilityLabel("Thêm ảnh, sticker hoặc hẹn giờ")

                TextField("Tin nhắn", text: $draftText, axis: .vertical)
                    .font(.body)
                    .lineLimit(1...4)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(UsTwoTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(UsTwoTheme.divider, lineWidth: 1)
                    )

                if draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        UsTwoHaptics.medium()
                        Task { _ = await env.voiceHaptic.startRecording() }
                    } label: {
                        Image(systemName: "mic")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(width: 38, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Ghi tin nhắn thoại")
                } else {
                    Button {
                        UsTwoHaptics.light()
                        Task { await sendTextMessage() }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(width: 34, height: 34)
                            .background(UsTwoTheme.accent)
                            .clipShape(Circle())
                    }
                    .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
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
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label("Gửi ảnh riêng trong Chat", systemImage: "photo")
                            .foregroundStyle(UsTwoTheme.textPrimary)
                    }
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
            .navigationTitle("Thêm vào tin nhắn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { showPlusSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var chatInfoSheet: some View {
        let pinned = env.messages.filter { $0.isPinned && $0.recalledAt == nil }
        return NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        AvatarBadgeView(initials: String(env.partnerDisplayLabel.prefix(1)), size: 46, accent: UsTwoTheme.peach)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(env.partnerDisplayLabel).font(.headline)
                            Text("Không gian nhắn tin riêng giữa hai bạn")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                }

                Section("Tin nhắn đã ghim (\(pinned.count))") {
                    if pinned.isEmpty {
                        Text("Chưa có tin nhắn nào được ghim.")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else {
                        ForEach(pinned) { msg in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(msg.body ?? "Ảnh/Khoảnh khắc")
                                    .font(.subheadline)
                                Text(msg.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                    }
                }

                Section {
                    Button("Mở Album ảnh chung") {
                        showChatInfoSheet = false
                        env.navigateToUs(.albumAndMemoryMap)
                    }
                    Button("Quyền riêng tư & Xác nhận đã xem") {
                        showChatInfoSheet = false
                        env.navigateToUs(.privacySettings)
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
        let cal = Calendar.current
        let timeStr = date.formatted(date: .omitted, time: .shortened)
        if cal.isDate(date, inSameDayAs: env.clock.now) {
            return "Hôm nay · \(timeStr)"
        }
        return "\(date.formatted(date: .abbreviated, time: .omitted)) · \(timeStr)"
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
        case .read: return "Đã xem"
        case .failed: return "Gửi lỗi"
        }
    }

    /// Strict U20 read-receipt gate: only marks read when active, unlocked, enabled in PrivacySettings, and not searching.
    private func markLatestPartnerMessageReadIfPermitted() async {
        guard scenePhase == .active,
              env.appLock.isUnlocked,
              env.selectedTab == .chat,
              env.sharingSettings.shareReadReceipts,
              !showSearch else { return }
        if let lastPartner = env.messages.last(where: { $0.senderId != env.activeUserId }) {
            try? await env.gateway.markMessageRead(messageId: lastPartner.id)
        }
    }

    private func toggleVoicePlayback(for msg: ChatMessageItem) async {
        guard let mediaId = msg.mediaId else { return }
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
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draftText = ""
        let replyId = env.replyingToMessage?.id
        env.replyingToMessage = nil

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
        if case .failed = outcome {
            var updated = optimistic
            updated.deliveryState = .failed
            env.mergeMessages([updated])
        } else {
            await env.refreshDelta()
        }
    }

    private func sendSticker(key: String) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        let outbox = env.syncEngine.enqueueMessage(coupleId: couple.id, senderId: uid, kind: "sticker", body: nil, stickerKey: key)
        _ = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        await env.refreshDelta()
    }

    private func sendChatOnlyPhoto(item: PhotosPickerItem) async {
        guard let couple = env.couple, let uid = env.activeUserId,
              let data = try? await item.loadTransferable(type: Data.self),
              let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: data) else { return }
        let name = "chat_\(UUID().uuidString.lowercased()).jpg"
        _ = try? env.mediaStore.writeProtectedData(processed.fullJpegData, filename: name)
        let outbox = env.syncEngine.enqueueMessage(
            coupleId: couple.id,
            senderId: uid,
            kind: "photo",
            body: nil,
            localMediaFilename: name,
            isOneTime: isOneTimeMode
        )
        isOneTimeMode = false
        selectedPhoto = nil
        showPlusSheet = false
        _ = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        await env.refreshDelta()
    }

    private func sendVoiceNote() async {
        guard let couple = env.couple, let uid = env.activeUserId,
              let url = env.voiceHaptic.recordedFileURL,
              let data = try? Data(contentsOf: url) else { return }
        let name = "voice_\(UUID().uuidString.lowercased()).m4a"
        _ = try? env.mediaStore.writeProtectedData(data, filename: name)
        env.voiceHaptic.cancelRecording()
        let outbox = env.syncEngine.enqueueMessage(coupleId: couple.id, senderId: uid, kind: "voice", body: nil, localMediaFilename: name)
        _ = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        await env.refreshDelta()
    }

    private func recall(_ msg: ChatMessageItem) async {
        try? await env.gateway.recallMessage(messageId: msg.id)
        await env.refreshDelta()
        env.updateWidgetSnapshot()
    }

    private func react(_ msg: ChatMessageItem, emoji: String) async {
        guard let couple = env.couple else { return }
        try? await env.gateway.reactToMessage(coupleId: couple.id, messageId: msg.id, emoji: emoji)
        await env.refreshDelta()
    }

    private func togglePin(_ msg: ChatMessageItem) async {
        try? await env.gateway.togglePinMessage(messageId: msg.id, isPinned: !msg.isPinned)
        await env.refreshDelta()
    }
}

/// Async authorized thumbnail loader for Chat photo/moment bubbles (B05 / U18).
private struct ChatMediaThumbnailView: View {
    @Environment(AppEnvironment.self) private var env
    let mediaId: UUID
    let onTap: (Data) -> Void
    @State private var loadedData: Data?

    var body: some View {
        Group {
            if let data = loadedData ?? env.mediaCache[mediaId], let uiImage = UIImage(data: data) {
                Button {
                    onTap(data)
                } label: {
                    Color.clear
                        .frame(width: 210, height: 220)
                        .overlay {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill()
                        }
                        .clipped()
                }
                .buttonStyle(.plain)
            } else {
                ZStack {
                    UsTwoTheme.surfaceElevated
                    ProgressView()
                        .tint(UsTwoTheme.textSecondary)
                }
                .frame(width: 180, height: 150)
            }
        }
        .task(id: mediaId) {
            if loadedData == nil {
                loadedData = await env.loadMediaData(mediaId: mediaId)
            }
        }
    }
}
