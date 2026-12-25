import PhotosUI
import SwiftUI

/// Tab 4: Trò chuyện (T02 / T05 / AC04 / AC06 / AC07 / AC08 / AC19)
/// - Opens directly into the single 1-1 conversation (no friend list or groups).
/// - Text, emoji, photo (chat-only), voice message (record/replay/cancel), stickers, reply, reactions, recall, pin, search, scheduled/disappearing/one-time options.
/// - Safe for Vietnamese keyboard & 375x812pt iPhone XS viewport (AC19).
public struct ChatTabView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var draftText = ""
    @State private var searchText = ""
    @State private var showSearch = false
    @State private var showStickerPicker = false
    @State private var showComposerOptions = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var disappearSeconds: Int? = nil
    @State private var scheduledDate: Date? = nil
    @State private var isOneTimeMode = false
    @State private var pinnedOnly = false

    private let builtInStickers = [
        ("hug_bear", "🐻‍❄️ Ôm một cái"),
        ("miss_cloud", "☁️ Nhớ nhiều lắm"),
        ("coffee_date", "☕️ Đi cà phê nha"),
        ("sleep_moon", "🌙 Ngủ ngon nhé"),
        ("cheer_star", "🌟 Cố lên nào"),
        ("sorry_flower", "🌷 Làm hòa nhé")
    ]

    private var displayedMessages: [ChatMessageItem] {
        env.messages.filter { msg in
            if pinnedOnly && !msg.isPinned { return false }
            if searchText.isEmpty { return true }
            guard msg.recalledAt == nil else { return false }
            return (msg.body ?? "").localizedCaseInsensitiveContains(searchText)
        }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !env.syncEngine.isOnline {
                    OfflineStatusBanner(
                        lastSyncedAt: env.syncEngine.lastSyncedAt,
                        pendingCount: env.syncEngine.pendingOutboxCount
                    ) {
                        Task { await env.syncEngine.flushAllPending(); await env.refreshDelta() }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                }

                if showSearch {
                    TextField("Tìm tin nhắn...", text: $searchText)
                        .padding(10)
                        .background(UsTwoTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            if displayedMessages.isEmpty {
                                UsTwoEmptyStateView(
                                    icon: "bubble.left.and.heart.fill",
                                    title: "Bắt đầu cuộc trò chuyện",
                                    subtitle: "Nhắn gì đó thật ấm áp cho người ấy. Tin nhắn văn bản luôn hoạt động kể cả khi bạn tắt GPS hay micro."
                                )
                                .padding(.top, 40)
                            } else {
                                ForEach(displayedMessages) { msg in
                                    messageBubble(msg)
                                        .id(msg.id)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                    }
                    .onChange(of: displayedMessages.count) { _, _ in
                        if let last = displayedMessages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                Divider()
                composerArea
            }
            .background(UsTwoTheme.background.ignoresSafeArea())
            .navigationTitle(env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Trò chuyện")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { pinnedOnly.toggle() } label: {
                        Image(systemName: pinnedOnly ? "pin.fill" : "pin")
                    }
                    .accessibilityLabel("Lọc tin đã ghim")

                    Button { showSearch.toggle() } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("Tìm kiếm tin nhắn")
                }
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                Task { await sendChatOnlyPhoto(item: item) }
            }
            .sheet(isPresented: $showComposerOptions) {
                composerOptionsSheet
            }
            .task {
                await env.refreshDelta()
                // Mark latest partner message as read ONLY when user opens chat
                if let lastPartner = env.messages.last(where: { $0.senderId != env.activeUserId }) {
                    try? await env.gateway.markMessageRead(messageId: lastPartner.id)
                }
            }
        }
    }

    private func messageBubble(_ msg: ChatMessageItem) -> some View {
        let isSelf = msg.senderId == env.activeUserId

        return HStack {
            if isSelf { Spacer(minLength: 48) }
            VStack(alignment: isSelf ? .trailing : .leading, spacing: 4) {
                if let replyId = msg.replyToMessageId,
                   let target = env.messages.first(where: { $0.id == replyId }) {
                    Text("Trả lời: \(target.recalledAt != nil ? "Tin nhắn đã thu hồi" : (target.body ?? "Ảnh/Khoảnh khắc"))")
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Group {
                    if msg.recalledAt != nil {
                        Text("Tin nhắn đã được thu hồi")
                            .italic()
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else if msg.isOneTime {
                        Label("Nội dung chỉ xem 1 lần", systemImage: "1.circle.fill")
                    } else if msg.kind == "sticker", let key = msg.stickerKey {
                        Text(builtInStickers.first(where: { $0.0 == key })?.1 ?? key)
                            .font(.title3)
                    } else if msg.kind == "voice" {
                        Label("Tin nhắn thoại", systemImage: "waveform")
                    } else if msg.kind == "moment" {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Khoảnh khắc", systemImage: "camera.aperture")
                                .font(.caption.weight(.semibold))
                            if let b = msg.body, !b.isEmpty { Text(b) }
                        }
                    } else {
                        Text(msg.body ?? (msg.kind == "photo" ? "📷 Ảnh trong chat" : ""))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(isSelf ? UsTwoTheme.accent : UsTwoTheme.surface)
                .foregroundStyle(isSelf ? .white : UsTwoTheme.textPrimary)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contextMenu {
                    Button { env.replyingToMessage = msg } label: { Label("Trả lời", systemImage: "arrowshape.turn.up.left") }
                    Button { Task { await react(msg, emoji: "❤️") } } label: { Label("Thả tim ❤️", systemImage: "heart") }
                    Button { Task { await react(msg, emoji: "🥰") } } label: { Label("Yêu thích 🥰", systemImage: "face.smiling") }
                    if isSelf && msg.recalledAt == nil {
                        Button(role: .destructive) {
                            Task { await recall(msg) }
                        } label: {
                            Label("Thu hồi tin nhắn", systemImage: "arrow.uturn.backward")
                        }
                    }
                }

                HStack(spacing: 6) {
                    Text(msg.createdAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    if isSelf {
                        Text(deliveryLabel(msg.deliveryState))
                            .font(.caption2)
                            .foregroundStyle(msg.deliveryState == .failed ? UsTwoTheme.statusDanger : UsTwoTheme.textSecondary)
                    }
                    if !msg.reactions.isEmpty {
                        Text(msg.reactions.values.joined())
                            .font(.caption2)
                    }
                }
            }
            if !isSelf { Spacer(minLength: 48) }
        }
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

    private var composerArea: some View {
        VStack(spacing: 8) {
            if let reply = env.replyingToMessage {
                HStack {
                    Text("Đang trả lời: \(reply.body ?? "Khoảnh khắc")")
                        .font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Button { env.replyingToMessage = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
            }

            if showStickerPicker {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(builtInStickers, id: \.0) { key, label in
                            Button(label) {
                                Task { await sendSticker(key: key) }
                                showStickerPicker = false
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }

            if env.voiceHaptic.isRecording || env.voiceHaptic.recordedFileURL != nil {
                HStack(spacing: 12) {
                    Image(systemName: env.voiceHaptic.isRecording ? "mic.fill" : "waveform")
                        .foregroundStyle(UsTwoTheme.statusDanger)
                    Text(String(format: "%.1fs", env.voiceHaptic.recordedDuration))
                        .font(.subheadline.monospacedDigit())
                    Spacer()
                    if env.voiceHaptic.isRecording {
                        Button("Dừng") { env.voiceHaptic.stopRecording() }
                    } else {
                        Button(env.voiceHaptic.isPlaying ? "Tạm dừng" : "Nghe lại") {
                            env.voiceHaptic.togglePreviewPlayback()
                        }
                        Button("Gửi thoại") { Task { await sendVoiceNote() } }
                            .fontWeight(.semibold)
                    }
                    Button("Hủy", role: .destructive) { env.voiceHaptic.cancelRecording() }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(UsTwoTheme.surfaceElevated)
            }

            HStack(spacing: 8) {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Image(systemName: "photo")
                        .frame(width: 36, height: UsTwoTheme.minTouchSize)
                }
                .accessibilityLabel("Gửi ảnh chỉ trong chat")

                Button { showStickerPicker.toggle() } label: {
                    Image(systemName: "face.smiling")
                        .frame(width: 34, height: UsTwoTheme.minTouchSize)
                }
                .accessibilityLabel("Sticker")

                Button { showComposerOptions = true } label: {
                    Image(systemName: (disappearSeconds != nil || scheduledDate != nil || isOneTimeMode) ? "timer.circle.fill" : "plus.circle")
                        .frame(width: 34, height: UsTwoTheme.minTouchSize)
                }
                .accessibilityLabel("Tùy chọn hẹn giờ và tự hủy")

                TextField("Nhắn cho người ấy...", text: $draftText, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(UsTwoTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                if draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        Task { _ = await env.voiceHaptic.startRecording() }
                    } label: {
                        Image(systemName: "mic.fill")
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Ghi tin nhắn thoại")
                } else {
                    Button {
                        Task { await sendTextMessage() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                    }
                    .accessibilityLabel("Gửi tin nhắn")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(UsTwoTheme.background)
        }
    }

    private var composerOptionsSheet: some View {
        NavigationStack {
            Form {
                Section("Tin tự biến mất") {
                    Picker("Thời gian tự hủy", selection: $disappearSeconds) {
                        Text("Không tự hủy").tag(Int?.none)
                        Text("5 phút").tag(Int?.some(300))
                        Text("1 giờ").tag(Int?.some(3600))
                        Text("24 giờ").tag(Int?.some(86400))
                    }
                }
                Section("Tin nhắn hẹn giờ") {
                    Toggle("Hẹn giờ gửi (+1 giờ)", isOn: Binding(
                        get: { scheduledDate != nil },
                        set: { scheduledDate = $0 ? env.clock.now.addingTimeInterval(3600) : nil }
                    ))
                    if let date = scheduledDate {
                        DatePicker("Thời điểm gửi", selection: Binding(
                            get: { date },
                            set: { scheduledDate = $0 }
                        ), in: env.clock.now...)
                    }
                }
                Section("Ảnh chỉ xem 1 lần") {
                    Toggle("Bật chế độ xem 1 lần cho ảnh tiếp theo", isOn: $isOneTimeMode)
                }
            }
            .navigationTitle("Tùy chọn gửi tin")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Xong") { showComposerOptions = false } }
            }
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
        // Optimistic local bubble merged cleanly with server response via clientMessageId (AC07)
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

        await env.syncEngine.flushAllPending()
        await env.refreshDelta()
    }

    private func sendSticker(key: String) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        _ = env.syncEngine.enqueueMessage(coupleId: couple.id, senderId: uid, kind: "sticker", body: nil, stickerKey: key)
        await env.syncEngine.flushAllPending()
        await env.refreshDelta()
    }

    private func sendChatOnlyPhoto(item: PhotosPickerItem) async {
        guard let couple = env.couple, let uid = env.activeUserId,
              let data = try? await item.loadTransferable(type: Data.self),
              let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: data) else { return }
        let name = "chat_\(UUID().uuidString.lowercased()).jpg"
        _ = try? env.mediaStore.writeProtectedData(processed.fullJpegData, filename: name)
        _ = env.syncEngine.enqueueMessage(coupleId: couple.id, senderId: uid, kind: "photo", body: nil, localMediaFilename: name, isOneTime: isOneTimeMode)
        isOneTimeMode = false
        selectedPhoto = nil
        await env.syncEngine.flushAllPending()
        await env.refreshDelta()
    }

    private func sendVoiceNote() async {
        guard let couple = env.couple, let uid = env.activeUserId,
              let url = env.voiceHaptic.recordedFileURL,
              let data = try? Data(contentsOf: url) else { return }
        let name = "voice_\(UUID().uuidString.lowercased()).m4a"
        _ = try? env.mediaStore.writeProtectedData(data, filename: name)
        env.voiceHaptic.cancelRecording()
        _ = env.syncEngine.enqueueMessage(coupleId: couple.id, senderId: uid, kind: "voice", body: nil, localMediaFilename: name)
        await env.syncEngine.flushAllPending()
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
}
