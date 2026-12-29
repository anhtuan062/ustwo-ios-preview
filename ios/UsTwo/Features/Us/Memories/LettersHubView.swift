import SwiftUI
import UIKit

/// L01–L11 — Thư & Hộp thời gian
/// - Segmented tabs: Thư đến | Đã gửi | Nháp (NEVER previews locked body, distinct envelope states).
/// - Focused editorial composer with Tùy chọn sheet, couple timezone indicator, discard/save-draft confirm, and in-sheet errors.
/// - Clean editorial reader without unrelated moment photos; handles already-opened one-time letters cleanly.
/// - Voucher redeem locks double-tap and updates reader in place; L11 cancel requires confirmation and only when unlockAt > now.
public struct LettersHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var letters: [LetterItem] = []
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var activeTab = 0 // 0 = Thư đến, 1 = Đã gửi, 2 = Nháp
    @State private var selectedLetter: LetterItem?
    @State private var pendingOneTimeLetter: LetterItem?
    @State private var pendingCancelLetter: LetterItem?
    @State private var showComposer = false
    @State private var showComposerOptions = false
    @State private var showComposerDiscardDialog = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var composerError: String?
    @State private var readerError: String?
    @State private var isRedeemingVoucher = false
    @State private var isCancellingLetter = false

    // Composer fields
    @State private var editingDraftId: UUID?
    @State private var letterType = "love_letter"
    @State private var title = ""
    @State private var openWhenPrompt = ""
    @State private var bodyText = ""
    @State private var scheduleFuture = false
    @State private var unlockDate = Date().addingTimeInterval(86400)
    @State private var requireBiometric = false
    @State private var isOneTime = false
    @State private var isSaving = false

    private let typeLabels: [(key: String, label: String)] = [
        ("love_letter", "Thư tình"),
        ("open_when", "Mở khi..."),
        ("time_capsule", "Hộp thời gian"),
        ("gift_box", "Hộp quà"),
        ("voucher", "Phiếu quà tặng"),
        ("wish", "Hũ điều ước"),
        ("love_reason", "Điều yêu ở nhau")
    ]

    private var coupleTimeZoneId: String {
        env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
    }

    private var filteredLetters: [LetterItem] {
        switch activeTab {
        case 0:
            return letters.filter { $0.recipientId == env.activeUserId && $0.status != "draft" && $0.status != "cancelled" }
        case 1:
            return letters.filter { $0.senderId == env.activeUserId && $0.status != "draft" && $0.status != "cancelled" }
        default:
            return letters.filter { $0.senderId == env.activeUserId && $0.status == "draft" }
        }
    }

    private var hasUnsavedComposerContent: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !openWhenPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Thư")
                        .font(.system(size: 32, weight: .bold, design: .serif))
                        .foregroundStyle(UsTwoPaperPalette.wine)

                    Picker("Hộp thư", selection: $activeTab) {
                        Text("Thư đến").tag(0)
                        Text("Đã gửi").tag(1)
                        Text("Nháp").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 12)

                if let errorMessage {
                    HStack(spacing: 10) {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button("Thử lại") {
                            Task { await reload() }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }

                if let infoMessage {
                    Text(infoMessage)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.sage)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }

                if isLoading && !hasLoaded {
                    Spacer()
                    ProgressView("Đang tải hộp thư…")
                        .tint(UsTwoPaperPalette.wine)
                    Spacer()
                } else if filteredLetters.isEmpty {
                    Spacer()
                    UsTwoEmptyStateView(
                        icon: "envelope",
                        title: emptyTitle,
                        subtitle: emptySubtitle,
                        actionTitle: "Viết thư mới"
                    ) {
                        openFreshComposer()
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(filteredLetters) { item in
                            letterRow(item)
                                .listRowBackground(UsTwoPaperPalette.background)
                                .listRowSeparatorTint(UsTwoPaperPalette.divider)
                                .swipeActions(edge: .trailing) {
                                    if canCancelBeforeUnlock(item) {
                                        Button("Hủy trước hạn", role: .destructive) {
                                            pendingCancelLetter = item
                                        }
                                    }
                                }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .refreshable {
                        await reload()
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    openFreshComposer()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
                .accessibilityLabel("Viết thư mới")
            }
        }
        .sheet(isPresented: $showComposer) { composerSheet }
        .sheet(item: $selectedLetter) { letter in editorialReaderSheet(letter) }
        .alert(
            "Mở thư chỉ xem 1 lần?",
            isPresented: Binding(
                get: { pendingOneTimeLetter != nil },
                set: { if !$0 { pendingOneTimeLetter = nil } }
            )
        ) {
            Button("Hủy", role: .cancel) { pendingOneTimeLetter = nil }
            Button("Mở thư") {
                if let target = pendingOneTimeLetter {
                    pendingOneTimeLetter = nil
                    Task { await executeOpenLetter(target) }
                }
            }
        } message: {
            Text("Lá thư này chỉ mở được một lần duy nhất và sẽ không thể xem lại sau khi đóng.")
        }
        .confirmationDialog(
            "Hủy gửi thư này?",
            isPresented: Binding(
                get: { pendingCancelLetter != nil },
                set: { if !$0 { pendingCancelLetter = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Hủy lá thư", role: .destructive) {
                if let target = pendingCancelLetter {
                    pendingCancelLetter = nil
                    Task { await performCancelLetter(target) }
                }
            }
            Button("Giữ lại", role: .cancel) { pendingCancelLetter = nil }
        } message: {
            if let target = pendingCancelLetter {
                Text(target.status == "draft"
                    ? "Bản nháp \"\(target.title)\" sẽ bị xóa vĩnh viễn."
                    : "Thư hẹn giờ \"\(target.title)\" sẽ bị hủy trước khi đến giờ mở và người nhận sẽ không thấy.")
            }
        }
        .task {
            await reload()
            await consumeFocusedLetterIfNeeded()
        }
        .onChange(of: env.focusedLetterId) { _, _ in
            Task { await consumeFocusedLetterIfNeeded() }
        }
        .onChange(of: env.realtime.refreshSequence) { _, _ in
            guard !isSaving, !isCancellingLetter, !isRedeemingVoucher else { return }
            Task { await reload() }
        }
    }

    private func canCancelBeforeUnlock(_ item: LetterItem) -> Bool {
        guard item.senderId == env.activeUserId else { return false }
        if item.status == "draft" { return true }
        if item.status == "scheduled", let unlockAt = item.unlockAt {
            return unlockAt > env.clock.now
        }
        return false
    }

    private var emptyTitle: String {
        switch activeTab {
        case 0: return "Chưa có thư đến"
        case 1: return "Chưa gửi lá thư nào"
        default: return "Chưa có bản nháp"
        }
    }

    private var emptySubtitle: String {
        switch activeTab {
        case 0: return "Khi \(env.partnerDisplayLabel) gửi thư hoặc phiếu quà tặng, thư sẽ xuất hiện ở đây."
        case 1: return "Viết một lá thư gửi ngay hoặc hẹn ngày mở trong tương lai."
        default: return "Các bản nháp bạn lưu riêng trước khi gửi sẽ nằm tại đây."
        }
    }

    // MARK: - Letter List Row (Zero Locked Body Leakage + Distinct Envelope Icons)

    private func letterRow(_ item: LetterItem) -> some View {
        let isLockedFuture = item.status == "scheduled" && (item.unlockAt ?? .distantPast) > env.clock.now
        let isOneTimeConsumed = item.isOneTime && item.openedAt != nil
        let typeName = typeLabels.first(where: { $0.key == item.letterType })?.label ?? "Thư"
        let isUnread = item.recipientId == env.activeUserId && item.openedAt == nil && item.status != "draft"
        let envelopeSymbol: String = {
            if item.status == "draft" { return "doc.text" }
            if isLockedFuture { return "lock.fill" }
            if isOneTimeConsumed { return "flame" }
            if isUnread { return "envelope.badge" }
            return "envelope.open"
        }()

        return Button {
            errorMessage = nil
            infoMessage = nil
            if item.status == "draft" {
                editDraft(item)
            } else if isLockedFuture, let unlock = item.unlockAt {
                infoMessage = "Thư đang được niêm phong đến \(unlock.formatted(date: .abbreviated, time: .shortened))."
            } else if isOneTimeConsumed && item.recipientId == env.activeUserId {
                infoMessage = "Thư chỉ xem 1 lần này đã được mở vào \(item.openedAt?.formatted(date: .abbreviated, time: .shortened) ?? "trước đó")."
            } else if item.isOneTime && item.recipientId == env.activeUserId {
                pendingOneTimeLetter = item
            } else {
                Task { await executeOpenLetter(item) }
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: envelopeSymbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isUnread ? UsTwoPaperPalette.wine : UsTwoPaperPalette.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(isUnread ? UsTwoPaperPalette.wineSoft : UsTwoPaperPalette.controlFill)
                    .clipShape(Circle())
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(typeName)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                        if isLockedFuture, let unlock = item.unlockAt {
                            Text("· Mở lúc \(unlock.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        } else if isOneTimeConsumed {
                            Text("· Đã mở (1 lần)")
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        } else if item.isOneTime {
                            Text("· Xem 1 lần")
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }
                    }

                    Text(item.title)
                        .font(UsTwoTheme.editorialTitle(19))
                        .foregroundStyle(isOneTimeConsumed ? UsTwoPaperPalette.textSecondary : UsTwoPaperPalette.textPrimary)

                    if let prompt = item.openWhenPrompt, !prompt.isEmpty {
                        Text("Mở khi: \(prompt)")
                            .font(.caption)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    } else if isLockedFuture {
                        Text("Đang niêm phong đến giờ mở.")
                            .font(.caption)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    } else if isOneTimeConsumed {
                        Text("Nội dung đã tự hủy sau lần xem duy nhất.")
                            .font(.caption)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    } else if item.letterType == "voucher", let redeemed = item.voucherRedeemedAt {
                        Text("Đã đổi vào \(redeemed.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    }
                }

                Spacer()

                if item.requireBiometric && !isLockedFuture {
                    Image(systemName: "faceid")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                }
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Editorial Letter Reader (L06–L09)

    private func editorialReaderSheet(_ letter: LetterItem) -> some View {
        let senderName = letter.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
        let recipientName = letter.recipientId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel

        return NavigationStack {
            ZStack {
                UsTwoPaperPalette.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        if let readerError {
                            Text(readerError)
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }

                        Text(formatVietnameseDate(letter.createdAt))
                            .font(.caption)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)

                        Text("Gửi \(recipientName),")
                            .font(.system(size: 28, weight: .regular, design: .serif))
                            .italic()
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)

                        if let prompt = letter.openWhenPrompt, !prompt.isEmpty {
                            Text("Mở khi: \(prompt)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        }

                        if letter.isOneTime {
                            Label("Thư chỉ xem 1 lần — đóng lại sẽ không thể mở lại.", systemImage: "flame")
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.wine)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(UsTwoPaperPalette.wineSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        Text(letter.body)
                            .font(UsTwoTheme.editorialBody(18))
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                            .lineSpacing(7)

                        HStack {
                            Spacer()
                            Text(senderName)
                                .font(.system(size: 20, weight: .regular, design: .serif))
                                .italic()
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                        }
                        .padding(.top, 8)

                        // L09 Voucher redemption block (locked against double-tap, updates in place)
                        if letter.letterType == "voucher" && letter.recipientId == env.activeUserId {
                            Divider().overlay(UsTwoPaperPalette.divider)
                            if let redeemed = letter.voucherRedeemedAt {
                                Label(
                                    "Phiếu quà tặng đã được đổi vào \(redeemed.formatted(date: .abbreviated, time: .shortened)).",
                                    systemImage: "checkmark.seal.fill"
                                )
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(UsTwoTheme.sage)
                            } else {
                                UsTwoPrimaryButton(
                                    "Đổi phiếu quà tặng (1 lần)",
                                    systemImage: "gift",
                                    isLoading: isRedeemingVoucher
                                ) {
                                    Task { await performRedeemVoucher(letter) }
                                }
                                .disabled(isRedeemingVoucher)
                            }
                        }

                        // Reply action
                        if letter.senderId != env.activeUserId {
                            Divider().overlay(UsTwoPaperPalette.divider)
                                .padding(.top, 6)
                            Button {
                                selectedLetter = nil
                                openFreshComposer(replyTitle: "Đáp thư: \(letter.title)")
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.right")
                                        .font(.subheadline)
                                    Text("Viết thư đáp")
                                        .font(.body.weight(.medium))
                                }
                                .foregroundStyle(UsTwoPaperPalette.wine)
                                .frame(minHeight: UsTwoTheme.minTouchSize)
                            }
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle("Thư")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đóng") {
                        readerError = nil
                        selectedLetter = nil
                    }
                    .foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
        }
    }

    // MARK: - Focused Editorial Composer (L03–L05)

    private var composerSheet: some View {
        NavigationStack {
            ZStack {
                UsTwoPaperPalette.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    if let composerError {
                        Text(composerError)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.top, 10)
                    }

                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            TextField("Tiêu đề lá thư", text: $title)
                                .font(UsTwoTheme.editorialTitle(24))
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)

                            Divider().overlay(UsTwoPaperPalette.divider)

                            if letterType == "open_when" {
                                TextField("Mở khi... (VD: Khi thấy mệt hoặc nhớ nhau)", text: $openWhenPrompt)
                                    .font(.subheadline)
                                Divider().overlay(UsTwoPaperPalette.divider)
                            }

                            ZStack(alignment: .topLeading) {
                                if bodyText.isEmpty {
                                    Text("Viết điều bạn muốn gửi cho \(env.partnerDisplayLabel)...")
                                        .font(UsTwoTheme.editorialBody(17))
                                        .foregroundStyle(UsTwoPaperPalette.textSecondary.opacity(0.6))
                                        .padding(.top, 8)
                                        .padding(.leading, 4)
                                }
                                TextEditor(text: $bodyText)
                                    .font(UsTwoTheme.editorialBody(17))
                                    .scrollContentBackground(.hidden)
                                    .frame(minHeight: 240)
                            }

                            HStack(spacing: 8) {
                                Text(typeLabels.first(where: { $0.key == letterType })?.label ?? "Thư tình")
                                if scheduleFuture {
                                    Text("· Hẹn \(unlockDate.formatted(date: .abbreviated, time: .shortened)) (\(coupleTimeZoneId))")
                                }
                                if requireBiometric { Text("· \(env.appLock.biometryDisplayName)") }
                                if isOneTime { Text("· Xem 1 lần") }
                            }
                            .font(.caption)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }
                        .padding(20)
                    }

                    Divider().overlay(UsTwoPaperPalette.divider)

                    HStack(spacing: 12) {
                        Button("Lưu nháp") {
                            Task { await saveLetter(asDraft: true) }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoPaperPalette.textPrimary)
                        .frame(minWidth: 92, minHeight: 48)
                        .background(UsTwoPaperPalette.controlFill)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .disabled(isSaving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        UsTwoPrimaryButton(
                            scheduleFuture
                                ? "Hẹn \(unlockDate.formatted(date: .abbreviated, time: .shortened))"
                                : "Gửi ngay",
                            isLoading: isSaving
                        ) {
                            Task { await saveLetter(asDraft: false) }
                        }
                        .disabled(
                            isSaving
                                || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(UsTwoPaperPalette.background)
                }
            }
            .navigationTitle("Viết thư")
            .navigationBarTitleDisplayMode(.inline)
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
            .interactiveDismissDisabled(isSaving || hasUnsavedComposerContent)
            .confirmationDialog(
                "Bỏ lá thư đang viết?",
                isPresented: $showComposerDiscardDialog,
                titleVisibility: .visible
            ) {
                if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Lưu nháp") {
                        Task { await saveLetter(asDraft: true) }
                    }
                }
                Button("Bỏ thư", role: .destructive) {
                    composerError = nil
                    showComposer = false
                }
                Button("Tiếp tục viết", role: .cancel) {}
            } message: {
                Text("Nội dung bạn đang viết chưa được gửi đi.")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") {
                        guard !isSaving else { return }
                        if hasUnsavedComposerContent {
                            showComposerDiscardDialog = true
                        } else {
                            composerError = nil
                            showComposer = false
                        }
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Tùy chọn") { showComposerOptions = true }
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
            .sheet(isPresented: $showComposerOptions) {
                NavigationStack {
                    Form {
                        Section("Loại thư") {
                            Picker("Loại", selection: $letterType) {
                                ForEach(typeLabels, id: \.key) { t in Text(t.label).tag(t.key) }
                            }
                        }
                        Section(
                            header: Text("Thời điểm mở"),
                            footer: Text("Thư hẹn giờ được khóa trên máy chủ đến đúng giờ mở theo múi giờ \(coupleTimeZoneId).")
                        ) {
                            Toggle("Hẹn ngày mở trong tương lai", isOn: $scheduleFuture)
                                .tint(UsTwoPaperPalette.wine)
                            if scheduleFuture {
                                DatePicker("Giờ mở", selection: $unlockDate, in: env.clock.now...)
                                HStack {
                                    Text("Múi giờ cặp đôi")
                                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                                    Spacer()
                                    Text(coupleTimeZoneId)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                                }
                            }
                        }
                        Section("Bảo vệ") {
                            Toggle("Yêu cầu \(env.appLock.biometryDisplayName) khi mở", isOn: $requireBiometric)
                                .tint(UsTwoPaperPalette.wine)
                            Toggle("Chỉ xem 1 lần", isOn: $isOneTime)
                                .tint(UsTwoPaperPalette.wine)
                        }
                    }
                    .navigationTitle("Tùy chọn thư")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Xong") { showComposerOptions = false }
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - Actions

    private func openFreshComposer(replyTitle: String = "") {
        editingDraftId = nil
        letterType = "love_letter"
        title = replyTitle
        openWhenPrompt = ""
        bodyText = ""
        scheduleFuture = false
        unlockDate = env.clock.now.addingTimeInterval(86400)
        requireBiometric = false
        isOneTime = false
        composerError = nil
        showComposer = true
    }

    private func editDraft(_ draft: LetterItem) {
        editingDraftId = draft.id
        letterType = draft.letterType
        title = draft.title
        openWhenPrompt = draft.openWhenPrompt ?? ""
        bodyText = draft.body
        scheduleFuture = draft.unlockAt != nil
        unlockDate = draft.unlockAt ?? env.clock.now.addingTimeInterval(86400)
        requireBiometric = draft.requireBiometric
        isOneTime = draft.isOneTime
        composerError = nil
        showComposer = true
    }

    private func reload() async {
        guard let cid = env.couple?.id else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await env.gateway.fetchLetters(coupleId: cid)
            letters = fetched
            hasLoaded = true
            errorMessage = nil
            env.unreadLettersCount = fetched.filter {
                $0.recipientId == env.activeUserId && $0.openedAt == nil && $0.status != "draft" && $0.status != "cancelled"
            }.count
        } catch {
            errorMessage = "Chưa tải được hộp thư: \(error.localizedDescription)"
        }
    }

    private func consumeFocusedLetterIfNeeded() async {
        guard let targetId = env.focusedLetterId else { return }
        if !hasLoaded || !letters.contains(where: { $0.id == targetId }) {
            await reload()
        }
        guard env.focusedLetterId == targetId else { return }
        env.focusedLetterId = nil
        guard let item = letters.first(where: { $0.id == targetId }) else {
            infoMessage = "Không tìm thấy lá thư hoặc thư đã bị hủy."
            return
        }
        let isLockedFuture = item.status == "scheduled" && (item.unlockAt ?? .distantPast) > env.clock.now
        if isLockedFuture, let unlock = item.unlockAt {
            infoMessage = "Thư \"\(item.title)\" sẽ mở vào \(unlock.formatted(date: .abbreviated, time: .shortened))."
            return
        }
        if item.isOneTime && item.openedAt != nil && item.recipientId == env.activeUserId {
            infoMessage = "Thư chỉ xem 1 lần \"\(item.title)\" đã được mở trước đó."
            return
        }
        if item.isOneTime && item.recipientId == env.activeUserId {
            pendingOneTimeLetter = item
        } else {
            await executeOpenLetter(item)
        }
    }

    private func saveLetter(asDraft: Bool) async {
        guard let couple = env.couple, let uid = env.activeUserId, !isSaving else { return }
        if !asDraft && scheduleFuture && unlockDate <= env.clock.now {
            composerError = "Thời điểm hẹn mở phải ở trong tương lai. Hãy chọn lại ngày giờ."
            return
        }
        isSaving = true
        composerError = nil
        defer { isSaving = false }

        let draft = LetterItem(
            id: UUID(),
            senderId: uid,
            recipientId: couple.partnerId,
            letterType: letterType,
            status: asDraft ? "draft" : (scheduleFuture ? "scheduled" : "delivered"),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            openWhenPrompt: openWhenPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : openWhenPrompt.trimmingCharacters(in: .whitespacesAndNewlines),
            body: bodyText,
            unlockAt: scheduleFuture ? unlockDate : nil,
            displayTimezone: couple.timezone,
            requireBiometric: requireBiometric,
            isOneTime: isOneTime,
            openedAt: nil,
            voucherRedeemedAt: nil,
            createdAt: env.clock.now
        )
        do {
            _ = try await env.gateway.scheduleLetter(coupleId: couple.id, letter: draft, saveAsDraft: asDraft)
            if let oldDraftId = editingDraftId {
                do {
                    try await env.gateway.cancelLetter(letterId: oldDraftId)
                } catch {
                    errorMessage = "Đã lưu thư mới nhưng chưa xóa được bản nháp cũ."
                }
                editingDraftId = nil
            }
            showComposer = false
            infoMessage = asDraft ? "Đã lưu bản nháp." : (scheduleFuture ? "Đã hẹn giờ gửi thư." : "Đã gửi thư cho \(env.partnerDisplayLabel).")
            await reload()
            UsTwoHaptics.success()
        } catch {
            composerError = "Chưa thể lưu thư: \(error.localizedDescription)"
        }
    }

    private func performCancelLetter(_ item: LetterItem) async {
        guard !isCancellingLetter else { return }
        isCancellingLetter = true
        defer { isCancellingLetter = false }
        do {
            try await env.gateway.cancelLetter(letterId: item.id)
            infoMessage = item.status == "draft" ? "Đã xóa bản nháp." : "Đã hủy lá thư trước hạn."
            errorMessage = nil
            await reload()
            UsTwoHaptics.light()
        } catch {
            errorMessage = "Chưa hủy được thư: \(error.localizedDescription)"
        }
    }

    private func performRedeemVoucher(_ letter: LetterItem) async {
        guard !isRedeemingVoucher else { return }
        isRedeemingVoucher = true
        readerError = nil
        defer { isRedeemingVoucher = false }
        do {
            try await env.gateway.redeemVoucher(letterId: letter.id)
            await reload()
            if let refreshed = letters.first(where: { $0.id == letter.id }) {
                selectedLetter = LetterItem(
                    id: refreshed.id,
                    senderId: refreshed.senderId,
                    recipientId: refreshed.recipientId,
                    letterType: refreshed.letterType,
                    status: refreshed.status,
                    title: refreshed.title,
                    openWhenPrompt: refreshed.openWhenPrompt,
                    body: letter.body,
                    unlockAt: refreshed.unlockAt,
                    displayTimezone: refreshed.displayTimezone,
                    requireBiometric: refreshed.requireBiometric,
                    isOneTime: refreshed.isOneTime,
                    openedAt: refreshed.openedAt ?? letter.openedAt,
                    voucherRedeemedAt: refreshed.voucherRedeemedAt ?? env.clock.now,
                    createdAt: refreshed.createdAt
                )
            }
            infoMessage = "Đã sử dụng phiếu quà tặng thành công."
            UsTwoHaptics.success()
        } catch {
            readerError = "Chưa đổi được phiếu quà tặng: \(error.localizedDescription)"
        }
    }

    private func executeOpenLetter(_ item: LetterItem) async {
        errorMessage = nil
        readerError = nil
        if item.requireBiometric && item.recipientId == env.activeUserId {
            let ok = await env.appLock.authenticateSensitiveContent(reason: "Mở lá thư \"\(item.title)\"")
            guard ok else {
                errorMessage = "Chưa xác thực được \(env.appLock.biometryDisplayName) để mở lá thư này."
                return
            }
        }
        do {
            let full = try await env.gateway.readLetter(letterId: item.id)
            selectedLetter = full
            await reload()
        } catch {
            errorMessage = "Chưa mở được thư: \(error.localizedDescription)"
        }
    }

    private func formatVietnameseDate(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.day, .month, .year], from: date)
        let d = comps.day ?? 1
        let m = comps.month ?? 1
        let y = comps.year ?? 2026
        let currentYear = Calendar.current.component(.year, from: env.clock.now)
        return y == currentYear ? "\(d) tháng \(m)" : "\(d) tháng \(m), \(y)"
    }
}
