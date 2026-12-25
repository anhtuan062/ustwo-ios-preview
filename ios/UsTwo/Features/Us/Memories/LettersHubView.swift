import SwiftUI

/// T07 (V1.2 / AC12): Unified Letters Hub covering Love Letters, Open When, Time Capsule, Gift Box,
/// Atomic One-Time Vouchers, Wish Jar, and Reasons I Love You.
/// Future scheduled letters are strictly locked at the PostgreSQL layer before server unlock_at.
public struct LettersHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var letters: [LetterItem] = []
    @State private var selectedLetter: LetterItem?
    @State private var showComposer = false
    @State private var errorMessage: String?

    // Composer fields
    @State private var letterType = "love_letter"
    @State private var title = ""
    @State private var openWhenPrompt = ""
    @State private var bodyText = ""
    @State private var scheduleFuture = false
    @State private var unlockDate = Date().addingTimeInterval(86400)
    @State private var requireBiometric = false
    @State private var isOneTime = false

    private let typeLabels: [(key: String, label: String)] = [
        ("love_letter", "Thư tình"),
        ("open_when", "Mở khi..."),
        ("time_capsule", "Hộp thời gian"),
        ("gift_box", "Hộp quà"),
        ("voucher", "Phiếu quà tặng (đổi 1 lần)"),
        ("wish", "Hũ điều ước"),
        ("love_reason", "Điều yêu ở người ấy")
    ]

    public var body: some View {
        List {
            if let errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(UsTwoTheme.statusDanger)
            }
            if letters.isEmpty {
                UsTwoEmptyStateView(
                    icon: "envelope.heart.fill",
                    title: "Chưa có lá thư nào",
                    subtitle: "Viết thư gửi ngay, hẹn ngày mở trong tương lai, tạo phiếu quà tặng hoặc hũ điều ước.",
                    actionTitle: "Viết thư mới"
                ) { showComposer = true }
            } else {
                ForEach(letters) { item in
                    Button {
                        Task { await openLetter(item) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(typeLabels.first(where: { $0.key == item.letterType })?.label ?? item.letterType)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(UsTwoTheme.accentSoft)
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .clipShape(Capsule())
                                    if item.status == "draft" {
                                        Text("Nháp riêng").font(.caption2).foregroundStyle(.secondary)
                                    } else if item.status == "scheduled", let unlock = item.unlockAt {
                                        Text("Mở lúc \(unlock.formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption2).foregroundStyle(.orange)
                                    }
                                }
                                Text(item.title).font(.headline).foregroundStyle(UsTwoTheme.textPrimary)
                                if let prompt = item.openWhenPrompt, !prompt.isEmpty {
                                    Text("Mở khi: \(prompt)").font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }
                            Spacer()
                            if item.letterType == "voucher" && item.voucherRedeemedAt != nil {
                                Text("Đã đổi").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .swipeActions {
                        if item.senderId == env.activeUserId && (item.status == "draft" || item.status == "scheduled") {
                            Button("Hủy trước hạn", role: .destructive) {
                                Task {
                                    try? await env.gateway.cancelLetter(letterId: item.id)
                                    await reload()
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Thư & Hộp thời gian")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showComposer = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showComposer) { composerSheet }
        .sheet(item: $selectedLetter) { letter in readerSheet(letter) }
        .task { await reload() }
    }

    private var composerSheet: some View {
        NavigationStack {
            Form {
                Picker("Loại nội dung", selection: $letterType) {
                    ForEach(typeLabels, id: \.key) { t in Text(t.label).tag(t.key) }
                }
                TextField("Tiêu đề", text: $title)
                if letterType == "open_when" {
                    TextField("Mở khi... (VD: Khi thấy mệt hoặc buồn)", text: $openWhenPrompt)
                }
                TextEditor(text: $bodyText).frame(minHeight: 150)

                Toggle("Hẹn ngày mở trong tương lai", isOn: $scheduleFuture)
                if scheduleFuture {
                    DatePicker("Ngày giờ mở (khóa trên server)", selection: $unlockDate, in: env.clock.now...)
                }
                Toggle("Yêu cầu Face ID khi mở", isOn: $requireBiometric)
                Toggle("Chỉ xem 1 lần (không lưu lại)", isOn: $isOneTime)
            }
            .navigationTitle("Tạo thư mới")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { showComposer = false } }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button("Lưu nháp") { Task { await saveLetter(asDraft: true) } }
                    Button("Gửi") { Task { await saveLetter(asDraft: false) } }.fontWeight(.semibold)
                }
            }
        }
    }

    private func readerSheet(_ letter: LetterItem) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(letter.title).font(.title2.weight(.bold))
                    if let prompt = letter.openWhenPrompt, !prompt.isEmpty {
                        Text("Mở khi: \(prompt)").font(.subheadline).foregroundStyle(UsTwoTheme.accent)
                    }
                    Text(letter.body).font(.body)

                    if letter.letterType == "voucher" && letter.recipientId == env.activeUserId {
                        if letter.voucherRedeemedAt == nil {
                            UsTwoPrimaryButton("Sử dụng phiếu quà tặng (1 lần duy nhất)", systemImage: "gift.fill") {
                                Task {
                                    do {
                                        try await env.gateway.redeemVoucher(letterId: letter.id)
                                        await reload()
                                        selectedLetter = nil
                                    } catch {
                                        errorMessage = error.localizedDescription
                                    }
                                }
                            }
                        } else {
                            Text("Phiếu này đã được đổi vào \(letter.voucherRedeemedAt!.formatted(date: .abbreviated, time: .shortened)).")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Đọc thư")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Đóng") { selectedLetter = nil } }
            }
        }
    }

    private func reload() async {
        guard let cid = env.couple?.id else { return }
        letters = (try? await env.gateway.fetchLetters(coupleId: cid)) ?? []
    }

    private func saveLetter(asDraft: Bool) async {
        guard let couple = env.couple, let uid = env.activeUserId, !title.isEmpty else { return }
        let draft = LetterItem(
            id: UUID(), senderId: uid, recipientId: couple.partnerId, letterType: letterType,
            status: asDraft ? "draft" : (scheduleFuture ? "scheduled" : "delivered"),
            title: title, openWhenPrompt: openWhenPrompt.isEmpty ? nil : openWhenPrompt,
            body: bodyText, unlockAt: scheduleFuture ? unlockDate : nil,
            displayTimezone: couple.timezone, requireBiometric: requireBiometric,
            isOneTime: isOneTime, openedAt: nil, voucherRedeemedAt: nil, createdAt: env.clock.now
        )
        _ = try? await env.gateway.scheduleLetter(coupleId: couple.id, letter: draft, saveAsDraft: asDraft)
        title = ""
        openWhenPrompt = ""
        bodyText = ""
        showComposer = false
        await reload()
    }

    private func openLetter(_ item: LetterItem) async {
        errorMessage = nil
        if item.requireBiometric {
            let ok = await env.appLock.authenticateSensitiveContent(reason: "Mở lá thư riêng tư \"\(item.title)\"")
            guard ok else { return }
        }
        do {
            let full = try await env.gateway.readLetter(letterId: item.id)
            selectedLetter = full
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
