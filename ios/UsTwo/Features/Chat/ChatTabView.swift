import PhotosUI
import SwiftUI

/// Tab 4: Trò chuyện — Intimate Tactile Messaging redesign (T02 / T05 / AC04 / AC06 / AC07 / AC08 / AC19)
/// - Asymmetric gradient self bubbles & warm ivory partner bubbles with quoted reply bar & floating reactions.
/// - Rich inline Moment cards, stylized voice waveform pills, frosted floating pill composer dock.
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
            ZStack {
                UsTwoAmbientBackground()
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
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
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
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(UsTwoTheme.surface)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }

                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(spacing: 12) {
                                if displayedMessages.isEmpty {
                                    UsTwoEmptyStateView(
                                        icon: "bubble.left.and.heart.fill",
                                        title: "Bắt đầu cuộc trò chuyện",
                                        subtitle: "Nhắn điều gì đó thật ấm áp cho người ấy. Tin nhắn văn bản luôn hoạt động kể cả khi bạn tắt GPS hay micro."
                                    )
                                    .padding(.top, 44)
                                } else {
                                    ForEach(displayedMessages) { msg in
                                        messageBubble(msg)
                                            .id(msg.id)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                        }
                        .onChange(of: displayedMessages.count) { _, _ in
                            if let last = displayedMessages.last {
                                withAnimation(UsTwoTheme.gentleSpring) { proxy.scrollTo(last.id, anchor: .bottom) }
                            }
                        }
                    }

                    composerArea
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    let partnerName = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Trò chuyện"
                    HStack(spacing: 8) {
                        AvatarBadgeView(initials: String(partnerName.prefix(1)), size: 30, accent: UsTwoTheme.peach, showOnlineDot: true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(partnerName)
                                .font(.subheadline.weight(.bold))
                            Text(env.partnerStatus?.preset.labelVi ?? "Không gian 1-1")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        UsTwoHaptics.light()
                        pinnedOnly.toggle()
                    } label: {
                        Image(systemName: pinnedOnly ? "pin.fill" : "pin")
                            .foregroundStyle(pinnedOnly ? UsTwoTheme.accent : UsTwoTheme.textPrimary)
                    }
                    .accessibilityLabel("Lọc tin đã ghim")

                    Button {
                        UsTwoHaptics.light()
                        withAnimation(UsTwoTheme.tactileSpring) { showSearch.toggle() }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(showSearch ? UsTwoTheme.accent : UsTwoTheme.textPrimary)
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
                if let lastPartner = env.messages.last(where: { $0.senderId != env.activeUserId }) {
                    try? await env.gateway.markMessageRead(messageId: lastPartner.id)
                }
            }
        }
    }

    private func messageBubble(_ msg: ChatMessageItem) -> some View {
        let isSelf = msg.senderId == env.activeUserId
        let bubbleShape = UnevenRoundedRectangle(
            topLeadingRadius: 20,
            bottomLeadingRadius: isSelf ? 20 : 6,
            bottomTrailingRadius: isSelf ? 6 : 20,
            topTrailingRadius: 20,
            style: .continuous
        )

        return HStack(alignment: .bottom, spacing: 8) {
            if isSelf { Spacer(minLength: 48) }

            VStack(alignment: isSelf ? .trailing : .leading, spacing: 4) {
                if let replyId = msg.replyToMessageId,
                   let target = env.messages.first(where: { $0.id == replyId }) {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(UsTwoTheme.accent)
                            .frame(width: 3, height: 18)
                        Text(target.recalledAt != nil ? "Tin nhắn đã thu hồi" : (target.body ?? "Ảnh/Khoảnh khắc"))
                            .font(.caption2)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(UsTwoTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                ZStack(alignment: isSelf ? .bottomLeading : .bottomTrailing) {
                    bubbleContent(for: msg, isSelf: isSelf)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background {
                            if isSelf {
                                bubbleShape.fill(UsTwoTheme.accentGradient)
                            } else {
                                bubbleShape.fill(UsTwoTheme.surface)
                            }
                        }
                        .foregroundStyle(isSelf ? .white : UsTwoTheme.textPrimary)
                        .overlay {
                            if !isSelf {
                                bubbleShape.stroke(UsTwoTheme.divider, lineWidth: 1)
                            }
                        }
                        .shadow(
                            color: isSelf ? UsTwoTheme.accent.opacity(0.20) : UsTwoTheme.cardShadow,
                            radius: 8,
                            x: 0,
                            y: 3
                        )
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
                }

                HStack(spacing: 6) {
                    if msg.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    Text(msg.createdAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    if isSelf {
                        Text(deliveryLabel(msg.deliveryState))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(msg.deliveryState == .failed ? UsTwoTheme.statusDanger : UsTwoTheme.textSecondary)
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
                }
            }

            if !isSelf { Spacer(minLength: 48) }
        }
    }

    @ViewBuilder
    private func bubbleContent(for msg: ChatMessageItem, isSelf: Bool) -> some View {
        if msg.recalledAt != nil {
            Text("Tin nhắn đã được thu hồi")
                .font(.subheadline)
                .italic()
                .foregroundStyle(isSelf ? .white.opacity(0.75) : UsTwoTheme.textSecondary)
        } else if msg.isOneTime {
            Label("Nội dung chỉ xem 1 lần", systemImage: "1.circle.fill")
                .font(.subheadline.weight(.medium))
        } else if msg.kind == "sticker", let key = msg.stickerKey {
            Text(builtInStickers.first(where: { $0.0 == key })?.1 ?? key)
                .font(.title3)
        } else if msg.kind == "voice" {
            HStack(spacing: 8) {
                Image(systemName: "play.circle.fill")
                    .font(.title3)
                HStack(spacing: 3) {
                    ForEach([8, 14, 20, 12, 18, 10, 16, 8], id: \.self) { h in
                        Capsule()
                            .fill(isSelf ? .white.opacity(0.85) : UsTwoTheme.accent)
                            .frame(width: 3, height: CGFloat(h))
                    }
                }
                Text("Thoại")
                    .font(.caption.weight(.semibold))
            }
        } else if msg.kind == "moment" {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "camera.aperture")
                        .font(.caption2.weight(.bold))
                    Text("KHOẢNH KHẮC")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                }
                .opacity(0.85)
                if let b = msg.body, !b.isEmpty {
                    Text(b).font(.subheadline.weight(.medium))
                }
            }
        } else {
            Text(msg.body ?? (msg.kind == "photo" ? "Ảnh riêng trong trò chuyện" : ""))
                .font(.body)
                .lineSpacing(2)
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
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(UsTwoTheme.accent)
                        .frame(width: 3, height: 22)
                    Text("Trả lời: \(reply.body ?? "Khoảnh khắc")")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Button { env.replyingToMessage = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    .frame(minWidth: 32, minHeight: 32)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(UsTwoTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 12)
            }

            if showStickerPicker {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(builtInStickers, id: \.0) { key, label in
                            Button {
                                UsTwoHaptics.light()
                                Task { await sendSticker(key: key) }
                                showStickerPicker = false
                            } label: {
                                Text(label)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(UsTwoTheme.surface)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                            }
                            .buttonStyle(UsTwoTactileButtonStyle())
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }

            if env.voiceHaptic.isRecording || env.voiceHaptic.recordedFileURL != nil {
                HStack(spacing: 12) {
                    Circle()
                        .fill(UsTwoTheme.statusDanger)
                        .frame(width: 10, height: 10)
                    Text(String(format: "%.1fs", env.voiceHaptic.recordedDuration))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    Spacer()
                    if env.voiceHaptic.isRecording {
                        Button("Dừng") { env.voiceHaptic.stopRecording() }
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(UsTwoTheme.statusDanger.opacity(0.14))
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .clipShape(Capsule())
                    } else {
                        Button(env.voiceHaptic.isPlaying ? "Tạm dừng" : "Nghe lại") {
                            env.voiceHaptic.togglePreviewPlayback()
                        }
                        .font(.caption.weight(.semibold))
                        Button("Gửi thoại") { Task { await sendVoiceNote() } }
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(UsTwoTheme.accent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                    Button("Hủy", role: .destructive) { env.voiceHaptic.cancelRecording() }
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(UsTwoTheme.surface)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(UsTwoTheme.statusDanger.opacity(0.3), lineWidth: 1))
                .padding(.horizontal, 12)
            }

            // Floating Frosted Capsule Composer
            HStack(spacing: 6) {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Image(systemName: "photo.fill")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .frame(width: 36, height: UsTwoTheme.minTouchSize)
                }
                .accessibilityLabel("Gửi ảnh chỉ trong chat")

                Button {
                    UsTwoHaptics.light()
                    withAnimation(UsTwoTheme.tactileSpring) { showStickerPicker.toggle() }
                } label: {
                    Image(systemName: "face.smiling")
                        .font(.subheadline)
                        .foregroundStyle(showStickerPicker ? UsTwoTheme.accent : UsTwoTheme.textSecondary)
                        .frame(width: 34, height: UsTwoTheme.minTouchSize)
                }
                .accessibilityLabel("Sticker")

                Button {
                    UsTwoHaptics.light()
                    showComposerOptions = true
                } label: {
                    Image(systemName: (disappearSeconds != nil || scheduledDate != nil || isOneTimeMode) ? "timer.circle.fill" : "plus.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle((disappearSeconds != nil || scheduledDate != nil || isOneTimeMode) ? UsTwoTheme.accent : UsTwoTheme.textSecondary)
                        .frame(width: 34, height: UsTwoTheme.minTouchSize)
                }
                .accessibilityLabel("Tùy chọn hẹn giờ và tự hủy")

                TextField("Nhắn cho người ấy...", text: $draftText, axis: .vertical)
                    .font(.subheadline)
                    .lineLimit(1...4)
                    .padding(.vertical, 8)

                if draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        UsTwoHaptics.medium()
                        Task { _ = await env.voiceHaptic.startRecording() }
                    } label: {
                        Image(systemName: "mic.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(width: 38, height: 38)
                            .background(UsTwoTheme.accentSoft)
                            .clipShape(Circle())
                    }
                    .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
                    .accessibilityLabel("Ghi tin nhắn thoại")
                } else {
                    Button {
                        UsTwoHaptics.light()
                        Task { await sendTextMessage() }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(UsTwoTheme.accentGradient)
                            .clipShape(Circle())
                            .shadow(color: UsTwoTheme.accent.opacity(0.32), radius: 6, y: 2)
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
                    .accessibilityLabel("Gửi tin nhắn")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(UsTwoTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
            .shadow(color: UsTwoTheme.cardShadow, radius: 12, y: 4)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .padding(.top, 4)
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
