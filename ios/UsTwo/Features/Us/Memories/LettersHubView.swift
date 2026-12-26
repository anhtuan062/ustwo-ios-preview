import SwiftUI
import UIKit

/// M08 — Thư & Hộp thời gian (U32–U34 / B06)
/// - Clean segmented tabs: Thư đến | Đã gửi | Nháp (NEVER previews locked body!).
/// - Focused composer with Tùy chọn sheet + explicit CTA ("Gửi ngay" / "Hẹn <date>").
/// - Faithful M08 editorial reader: optional authorized header photo, date, italic serif greeting,
///   readable serif body, right-aligned signature, voucher redeem with date, and "→ Viết thư đáp".
/// - Explicit confirmation alert BEFORE opening a one-time letter; consumes env.focusedLetterId deep link.
public struct LettersHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var letters: [LetterItem] = []
    @State private var activeTab = 0 // 0 = Thư đến, 1 = Đã gửi, 2 = Nháp
    @State private var selectedLetter: LetterItem?
    @State private var pendingOneTimeLetter: LetterItem?
    @State private var showComposer = false
    @State private var showComposerOptions = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?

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

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Thư")
                        .font(UsTwoTheme.editorialDisplay(30))
                        .foregroundStyle(UsTwoTheme.textPrimary)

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
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }

                if let infoMessage {
                    Text(infoMessage)
                        .font(.footnote)
                        .foregroundStyle(UsTwoTheme.sage)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }

                if filteredLetters.isEmpty {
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
                                .listRowBackground(UsTwoTheme.background)
                                .listRowSeparatorTint(UsTwoTheme.divider)
                                .swipeActions(edge: .trailing) {
                                    if item.senderId == env.activeUserId && (item.status == "draft" || item.status == "scheduled") {
                                        Button("Hủy trước hạn", role: .destructive) {
                                            Task {
                                                do {
                                                    try await env.gateway.cancelLetter(letterId: item.id)
                                                    infoMessage = "Đã hủy lá thư trước hạn."
                                                    errorMessage = nil
                                                    await reload()
                                                } catch {
                                                    errorMessage = "Chưa hủy được thư: \(error.localizedDescription)"
                                                }
                                            }
                                        }
                                    }
                                }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Xong")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    openFreshComposer()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .foregroundStyle(UsTwoTheme.textPrimary)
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
        .task {
            await reload()
            await consumeFocusedLetterIfNeeded()
        }
        .onChange(of: env.focusedLetterId) { _, _ in
            Task { await consumeFocusedLetterIfNeeded() }
        }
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

    // MARK: - Letter List Row (Zero Locked Body Leakage)

    private func letterRow(_ item: LetterItem) -> some View {
        let isLockedFuture = item.status == "scheduled" && (item.unlockAt ?? .distantPast) > env.clock.now
        let typeName = typeLabels.first(where: { $0.key == item.letterType })?.label ?? "Thư"
        let isUnread = item.recipientId == env.activeUserId && item.openedAt == nil && item.status != "draft"

        return Button {
            if item.status == "draft" {
                editDraft(item)
            } else if item.isOneTime && item.recipientId == env.activeUserId {
                pendingOneTimeLetter = item
            } else {
                Task { await executeOpenLetter(item) }
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        if isUnread {
                            Circle()
                                .fill(UsTwoTheme.accent)
                                .frame(width: 7, height: 7)
                        }
                        Text(typeName)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(UsTwoTheme.accent)
                        if isLockedFuture, let unlock = item.unlockAt {
                            Text("· Mở lúc \(unlock.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        } else if item.isOneTime {
                            Text("· Xem 1 lần")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }

                    Text(item.title)
                        .font(UsTwoTheme.editorialTitle(19))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    if let prompt = item.openWhenPrompt, !prompt.isEmpty {
                        Text("Mở khi: \(prompt)")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else if isLockedFuture {
                        Text("Đang niêm phong đến giờ mở.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else if item.letterType == "voucher", let redeemed = item.voucherRedeemedAt {
                        Text("Đã đổi vào \(redeemed.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }

                Spacer()

                if isLockedFuture || item.requireBiometric {
                    Image(systemName: "lock")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    // MARK: - M08 Editorial Letter Reader

    private func editorialReaderSheet(_ letter: LetterItem) -> some View {
        let senderName = letter.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
        let recipientName = letter.recipientId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
        let latestAuthorizedPhoto = env.moments.first.flatMap { $0.localThumbnailData ?? env.mediaCache[$0.mediaId] }

        return NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        if let photoData = latestAuthorizedPhoto, let img = UIImage(data: photoData), !letter.isOneTime {
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .frame(height: 180)
                                .overlay {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                }
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }

                        Text(formatVietnameseDate(letter.createdAt))
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)

                        Text("Gửi \(recipientName),")
                            .font(.system(size: 28, weight: .regular, design: .serif))
                            .italic()
                            .foregroundStyle(UsTwoTheme.textPrimary)

                        if let prompt = letter.openWhenPrompt, !prompt.isEmpty {
                            Text("Mở khi: \(prompt)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(UsTwoTheme.accent)
                        }

                        Text(letter.body)
                            .font(UsTwoTheme.editorialBody(18))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .lineSpacing(7)

                        // Right-aligned italic serif signature (M08)
                        HStack {
                            Spacer()
                            Text(senderName)
                                .font(.system(size: 20, weight: .regular, design: .serif))
                                .italic()
                                .foregroundStyle(UsTwoTheme.textPrimary)
                        }
                        .padding(.top, 8)

                        // Voucher redemption block
                        if letter.letterType == "voucher" && letter.recipientId == env.activeUserId {
                            Divider().overlay(UsTwoTheme.divider)
                            if let redeemed = letter.voucherRedeemedAt {
                                Text("Phiếu quà tặng này đã được đổi vào \(redeemed.formatted(date: .abbreviated, time: .shortened)).")
                                    .font(.footnote)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            } else {
                                UsTwoPrimaryButton("Đổi phiếu quà tặng (1 lần)", systemImage: "gift") {
                                    Task {
                                        do {
                                            try await env.gateway.redeemVoucher(letterId: letter.id)
                                            await reload()
                                            selectedLetter = nil
                                            infoMessage = "Đã sử dụng phiếu quà tặng thành công."
                                        } catch {
                                            errorMessage = error.localizedDescription
                                        }
                                    }
                                }
                            }
                        }

                        // Bottom M08 reply action: → Viết thư đáp
                        if letter.senderId != env.activeUserId {
                            Divider().overlay(UsTwoTheme.divider)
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
                                .foregroundStyle(UsTwoTheme.accent)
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
                    Button("Đóng") { selectedLetter = nil }
                }
            }
        }
    }

    // MARK: - Focused Editorial Composer (U33)

    private var composerSheet: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            TextField("Tiêu đề lá thư", text: $title)
                                .font(UsTwoTheme.editorialTitle(24))
                                .foregroundStyle(UsTwoTheme.textPrimary)

                            Divider().overlay(UsTwoTheme.divider)

                            if letterType == "open_when" {
                                TextField("Mở khi... (VD: Khi thấy mệt hoặc nhớ nhau)", text: $openWhenPrompt)
                                    .font(.subheadline)
                                Divider().overlay(UsTwoTheme.divider)
                            }

                            ZStack(alignment: .topLeading) {
                                if bodyText.isEmpty {
                                    Text("Viết điều bạn muốn gửi cho \(env.partnerDisplayLabel)...")
                                        .font(UsTwoTheme.editorialBody(17))
                                        .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.6))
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
                                    Text("· Hẹn \(unlockDate.formatted(date: .abbreviated, time: .shortened))")
                                }
                                if requireBiometric { Text("· Face ID") }
                                if isOneTime { Text("· Xem 1 lần") }
                            }
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        .padding(20)
                    }

                    Divider().overlay(UsTwoTheme.divider)

                    HStack(spacing: 12) {
                        Button("Lưu nháp") {
                            Task { await saveLetter(asDraft: true) }
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(minWidth: 92, minHeight: 48)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .disabled(isSaving || title.trimmingCharacters(in: .whitespaces).isEmpty)

                        UsTwoPrimaryButton(
                            scheduleFuture
                                ? "Hẹn \(unlockDate.formatted(date: .abbreviated, time: .shortened))"
                                : "Gửi ngay",
                            isLoading: isSaving
                        ) {
                            Task { await saveLetter(asDraft: false) }
                        }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(UsTwoTheme.background)
                }
            }
            .navigationTitle("Viết thư")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { showComposer = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Tùy chọn") { showComposerOptions = true }
                        .foregroundStyle(UsTwoTheme.accent)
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
                        Section(header: Text("Thời điểm mở"), footer: Text("Thư hẹn giờ được khóa trên máy chủ đến đúng giờ mở.")) {
                            Toggle("Hẹn ngày mở trong tương lai", isOn: $scheduleFuture)
                                .tint(UsTwoTheme.accent)
                            if scheduleFuture {
                                DatePicker("Giờ mở", selection: $unlockDate, in: env.clock.now...)
                            }
                        }
                        Section("Bảo vệ") {
                            Toggle("Yêu cầu Face ID khi mở", isOn: $requireBiometric)
                                .tint(UsTwoTheme.accent)
                            Toggle("Chỉ xem 1 lần", isOn: $isOneTime)
                                .tint(UsTwoTheme.accent)
                        }
                    }
                    .navigationTitle("Tùy chọn thư")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Xong") { showComposerOptions = false }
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
        showComposer = true
    }

    private func reload() async {
        guard let cid = env.couple?.id else { return }
        letters = (try? await env.gateway.fetchLetters(coupleId: cid)) ?? []
        env.unreadLettersCount = letters.filter {
            $0.recipientId == env.activeUserId && $0.openedAt == nil && $0.status != "draft" && $0.status != "cancelled"
        }.count
    }

    private func consumeFocusedLetterIfNeeded() async {
        guard let targetId = env.focusedLetterId else { return }
        env.focusedLetterId = nil
        if let item = letters.first(where: { $0.id == targetId }) {
            if item.isOneTime && item.recipientId == env.activeUserId {
                pendingOneTimeLetter = item
            } else {
                await executeOpenLetter(item)
            }
        }
    }

    private func saveLetter(asDraft: Bool) async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let draft = LetterItem(
            id: UUID(),
            senderId: uid,
            recipientId: couple.partnerId,
            letterType: letterType,
            status: asDraft ? "draft" : (scheduleFuture ? "scheduled" : "delivered"),
            title: title.trimmingCharacters(in: .whitespaces),
            openWhenPrompt: openWhenPrompt.isEmpty ? nil : openWhenPrompt,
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
                try? await env.gateway.cancelLetter(letterId: oldDraftId)
                editingDraftId = nil
            }
            showComposer = false
            infoMessage = asDraft ? "Đã lưu bản nháp." : (scheduleFuture ? "Đã hẹn giờ gửi thư." : "Đã gửi thư cho \(env.partnerDisplayLabel).")
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func executeOpenLetter(_ item: LetterItem) async {
        errorMessage = nil
        if item.requireBiometric {
            let ok = await env.appLock.authenticateSensitiveContent(reason: "Mở lá thư \"\(item.title)\"")
            guard ok else { return }
        }
        do {
            let full = try await env.gateway.readLetter(letterId: item.id)
            selectedLetter = full
            await reload()
        } catch {
            errorMessage = error.localizedDescription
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
