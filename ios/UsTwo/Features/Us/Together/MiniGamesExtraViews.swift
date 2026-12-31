import SwiftUI

// MARK: - 5. Thật hay thử thách — 3 Mood Packs + Custom Synced Prompts + Non-Repeating Draw

struct TruthOrDareGameView: View {
    @EnvironmentObject private var env: AppEnvironment
    struct CustomEntry: Identifiable, Codable, Equatable {
        let id: UUID
        let kind: String // "truth" | "dare"
        let text: String
    }

    @State private var session: GameSessionDTO?
    @State private var selectedMood: GamePromptBank.TruthOrDareMood = .gentle
    @State private var customEntries: [CustomEntry] = []
    @State private var isUpdatingTurn = false
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var showAddCustomSheet = false
    @State private var customKind = "truth"
    @State private var customText = ""
    @State private var pingTick = 0

    private var isMyTurn: Bool {
        guard let s = session, let uid = env.activeUserId else { return true }
        return (s.currentTurnUserId ?? s.createdBy) == uid
    }

    private var currentPrompt: String {
        let saved = session?.publicState["prompt"] ?? ""
        if !saved.isEmpty { return saved }
        let name = isMyTurn ? env.selfDisplayLabel : env.partnerDisplayLabel
        return "Đến lượt \(name) chọn Thật hoặc Thử thách."
    }

    private var currentKind: String? {
        let k = session?.publicState["kind"] ?? ""
        return k.isEmpty ? nil : k
    }

    private var activeTruthPool: [String] {
        let base = GamePromptBank.truthsByMood[selectedMood] ?? []
        let extra = customEntries.filter { $0.kind == "truth" }.map(\.text)
        return base + extra
    }

    private var activeDarePool: [String] {
        let base = GamePromptBank.daresByMood[selectedMood] ?? []
        let extra = customEntries.filter { $0.kind == "dare" }.map(\.text)
        return base + extra
    }

    var body: some View {
        let activeName = isMyTurn ? env.selfDisplayLabel : env.partnerDisplayLabel
        let nextName = isMyTurn ? env.partnerDisplayLabel : env.selfDisplayLabel
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    GameLivePresencePill(
                        partnerName: env.partnerDisplayLabel,
                        partnerOnline: partnerInRoom,
                        liveToast: liveToast,
                        gameTitleForInvite: "Thật hay thử thách"
                    ) {
                        Task {
                            let ok = await GameLiveSyncHelper.sendChatInvite(env: env, gameTitle: "Thật hay thử thách")
                            showLiveToast(ok ? "Đã gửi lời mời vào Chat!" : "Chưa gửi được lời mời.")
                        }
                    }

                    // Mood pack selector
                    HStack(spacing: 8) {
                        ForEach(GamePromptBank.TruthOrDareMood.allCases) { mood in
                            let active = selectedMood == mood
                            Button {
                                UsTwoHaptics.light()
                                selectedMood = mood
                            } label: {
                                Text(mood.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(active ? .white : UsTwoPaperPalette.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(active ? UsTwoPaperPalette.wine : UsTwoPaperPalette.controlFill)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack {
                        Text(isMyTurn ? "Lượt của bạn · \(activeName)" : "Đang là lượt của \(activeName)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isMyTurn ? UsTwoPaperPalette.wine : UsTwoPaperPalette.textSecondary)
                        Spacer()
                        if let round = session?.roundNumber {
                            Text("Lượt \(round)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }
                    }

                    VStack(spacing: 10) {
                        if let kind = currentKind {
                            Text(kind == "dare" ? "THỬ THÁCH" : "THẬT LÒNG")
                                .font(.caption2.weight(.bold))
                                .tracking(1.1)
                                .foregroundStyle(kind == "dare" ? UsTwoTheme.honey : UsTwoPaperPalette.wine)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background((kind == "dare" ? UsTwoTheme.honey : UsTwoPaperPalette.wine).opacity(0.14))
                                .clipShape(Capsule())
                        }
                        Text(currentPrompt)
                            .font(UsTwoTheme.editorialTitle(22))
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(5)
                    }
                    .frame(maxWidth: .infinity, minHeight: 146)
                    .usTwoCard(cornerRadius: 16, padding: 20)

                    if isMyTurn {
                        HStack(spacing: 12) {
                            UsTwoPrimaryButton("Thật") {
                                let picked = GameScoreHelper.nextNonRepeating(from: activeTruthPool, excluding: currentPrompt)
                                Task { await pickPrompt(kind: "truth", text: picked) }
                            }
                            Button {
                                let picked = GameScoreHelper.nextNonRepeating(from: activeDarePool, excluding: currentPrompt)
                                Task { await pickPrompt(kind: "dare", text: picked) }
                            } label: {
                                Text("Thử thách")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(UsTwoPaperPalette.controlFill)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }

                        HStack(spacing: 20) {
                            Button("Đổi câu khác") {
                                let pool = (currentKind == "dare") ? activeDarePool : activeTruthPool
                                let next = GameScoreHelper.nextNonRepeating(from: pool, excluding: currentPrompt)
                                Task { await pickPrompt(kind: currentKind ?? "truth", text: next) }
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoPaperPalette.wine)

                            Button("Bỏ qua nhẹ nhàng") {
                                Task { await pickPrompt(kind: "", text: "Đã bỏ qua nhẹ nhàng. Chọn câu khác hoặc chuyển lượt khi sẵn sàng.") }
                            }
                            .font(.subheadline)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }

                        Button {
                            Task { await passTurnToPartner() }
                        } label: {
                            Label("Hoàn thành & chuyển lượt cho \(nextName)", systemImage: "checkmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.sage)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 42)
                                .background(UsTwoTheme.sage.opacity(0.14))
                                .clipShape(Capsule())
                        }
                    } else {
                        Text("Đang chờ \(activeName) chọn và hoàn thành lượt.")
                            .font(.caption)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    }

                    GameLiveEmoteBar { emoji, label in
                        Task {
                            if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: emoji, label: label) {
                                session = updated
                                showLiveToast("Bạn: \(emoji) \(label)")
                            }
                        }
                    }
                    .padding(.horizontal, -20)
                }
                .padding(20)
            }
        }
        .navigationTitle("Thật hay thử thách")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    customText = ""
                    showAddCustomSheet = true
                } label: {
                    Label("Thêm câu", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
        }
        .sheet(isPresented: $showAddCustomSheet) {
            NavigationStack {
                Form {
                    Section("Thêm câu riêng của hai đứa · đồng bộ 2 máy") {
                        UsTwoSegmentedControl(
                            selection: $customKind,
                            options: [
                                UsTwoSegmentedOption("truth", title: "Thật lòng"),
                                UsTwoSegmentedOption("dare", title: "Thử thách")
                            ],
                            compact: true
                        )
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                        TextField("Nhập nội dung…", text: $customText, axis: .vertical)
                            .lineLimit(2...4)
                        Button("Thêm vào bộ câu") {
                            let trimmed = customText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            customEntries.insert(CustomEntry(id: UUID(), kind: customKind, text: trimmed), at: 0)
                            customText = ""
                            UsTwoHaptics.success()
                            Task { await saveCustomEntries() }
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .disabled(customText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !customEntries.isEmpty {
                        Section("Câu hai đứa đã thêm · \(customEntries.count)") {
                            ForEach(customEntries) { item in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.kind == "dare" ? "Thử thách" : "Thật lòng")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(item.kind == "dare" ? UsTwoTheme.honey : UsTwoPaperPalette.wine)
                                    Text(item.text).font(.subheadline)
                                }
                            }
                            .onDelete { offsets in
                                customEntries.remove(atOffsets: offsets)
                                Task { await saveCustomEntries() }
                            }
                        }
                    }
                }
                .navigationTitle("Bộ câu riêng")
                .navigationBarTitleDisplayMode(.inline)
                .usTwoKeyboardDismissToolbar(label: "Ẩn")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Xong") { showAddCustomSheet = false }
                    }
                }
            }
        }
        .task {
            await syncFromServer(isInitial: true)
            if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                session = pinged
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1000))
                guard !Task.isCancelled else { break }
                await syncFromServer(isInitial: false)
                pingTick += 1
                if pingTick % 6 == 0 {
                    if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                        session = pinged
                    }
                }
            }
        }
    }

    private func showLiveToast(_ msg: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { liveToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if liveToast == msg { withAnimation(.easeOut(duration: 0.2)) { liveToast = nil } }
        }
    }

    private func syncFromServer(isInitial: Bool) async {
        guard let cid = env.couple?.id else { return }
        let prevTurn = session?.currentTurnUserId
        let prevPrompt = session?.publicState["prompt"]
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "truth_or_dare") {
            session = s
            if let raw = s.publicState["custom_tod_json"], let data = raw.data(using: .utf8),
               let decoded = try? JSONDecoder().decode([CustomEntry].self, from: data) {
                customEntries = decoded
            }
            if !isInitial && s.currentTurnUserId == env.activeUserId && prevTurn != env.activeUserId {
                UsTwoHaptics.medium()
                showLiveToast("Đến lượt bạn rồi!")
            } else if !isInitial && s.publicState["prompt"] != prevPrompt && !isMyTurn {
                UsTwoHaptics.light()
            }
            if let emote = GameLiveSyncHelper.latestEmote(
                from: s, selfId: env.activeUserId,
                partnerName: env.partnerDisplayLabel, selfName: env.selfDisplayLabel
            ), emote.id != lastSeenEmoteId {
                lastSeenEmoteId = emote.id
                if !isInitial && !emote.isSelf {
                    UsTwoHaptics.light()
                    showLiveToast(emote.text)
                }
            }
        }
    }

    private func saveCustomEntries() async {
        guard let s = session,
              let data = try? JSONEncoder().encode(customEntries),
              let str = String(data: data, encoding: .utf8) else { return }
        if let updated = try? await GameLiveSyncHelper.patchState(env: env, session: s, updates: ["custom_tod_json": str]) {
            session = updated
        }
    }

    private func pickPrompt(kind: String, text: String) async {
        guard let s = session, !isUpdatingTurn else { return }
        isUpdatingTurn = true
        defer { isUpdatingTurn = false }
        UsTwoHaptics.light()
        if let updated = try? await GameLiveSyncHelper.patchState(
            env: env, session: s,
            updates: ["kind": kind, "prompt": text]
        ) {
            session = updated
        }
    }

    private func passTurnToPartner() async {
        guard let s = session, let couple = env.couple, !isUpdatingTurn else { return }
        isUpdatingTurn = true
        defer { isUpdatingTurn = false }
        UsTwoHaptics.success()
        if let updated = try? await GameLiveSyncHelper.patchState(
            env: env, session: s,
            updates: [
                "kind": "",
                "prompt": "Đến lượt \(env.partnerDisplayLabel) chọn Thật hoặc Thử thách."
            ],
            nextTurnUserId: couple.partnerId,
            roundNumber: s.roundNumber + 1
        ) {
            session = updated
        }
    }
}

// MARK: - 6. Đố vui kỷ niệm — Hidden Partner Answers + Diacritic-Free Check + Completion Summary + Presence

struct AnniversaryQuizView: View {
    @EnvironmentObject private var env: AppEnvironment
    struct QuizItem: Identifiable, Codable, Equatable {
        let id: UUID
        let question: String
        let answer: String
        let authorId: UUID?

        init(id: UUID = UUID(), question: String, answer: String, authorId: UUID? = nil) {
            self.id = id
            self.question = question
            self.answer = answer
            self.authorId = authorId
        }
    }

    @State private var session: GameSessionDTO?
    @State private var mode = 0
    @State private var items: [QuizItem] = [
        QuizItem(question: "Quán cà phê quen của hai đứa ở đâu?", answer: "Hồ Tây"),
        QuizItem(question: "Món ăn đầu tiên hai đứa đi ăn cùng nhau là gì?", answer: "Lẩu")
    ]
    @State private var playIndex = 0
    @State private var userGuess = ""
    @State private var showAnswer = false
    @State private var correctCount = 0
    @State private var finishedQuiz = false

    @State private var draftQ = ""
    @State private var draftA = ""
    @State private var pendingDeleteQuizItem: QuizItem?
    @State private var quizSyncError: String?
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var pingTick = 0

    private var selfBestScore: Int {
        GameScoreHelper.score(for: env.activeUserId, in: session?.publicState ?? [:], prefix: "quiz_best")
    }

    private var partnerBestScore: Int {
        GameScoreHelper.score(for: env.couple?.partnerId, in: session?.publicState ?? [:], prefix: "quiz_best")
    }

    var body: some View {
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()
            VStack(spacing: 0) {
                GameLivePresencePill(
                    partnerName: env.partnerDisplayLabel,
                    partnerOnline: partnerInRoom,
                    liveToast: liveToast,
                    gameTitleForInvite: "Đố vui kỷ niệm"
                ) {
                    Task {
                        let ok = await GameLiveSyncHelper.sendChatInvite(env: env, gameTitle: "Đố vui kỷ niệm")
                        showLiveToast(ok ? "Đã gửi lời mời vào Chat!" : "Chưa gửi được lời mời.")
                    }
                }
                .padding(.top, 8)

                UsTwoSegmentedControl(
                    selection: $mode,
                    options: [
                        UsTwoSegmentedOption(0, title: "Chơi · \(correctCount)/\(items.count)"),
                        UsTwoSegmentedOption(1, title: "Soạn câu đố (\(items.count))")
                    ]
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if mode == 0 {
                    playView
                } else {
                    authorView
                }
            }
        }
        .navigationTitle("Đố vui kỷ niệm")
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .task {
            await loadFromServer(isInitial: true)
            if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                session = pinged
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1600))
                guard !Task.isCancelled else { break }
                if mode == 0 {
                    await loadFromServer(isInitial: false)
                }
                pingTick += 1
                if pingTick % 4 == 0 {
                    if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                        session = pinged
                    }
                }
            }
        }
    }

    private var playView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if selfBestScore > 0 || partnerBestScore > 0 {
                    HStack(spacing: 12) {
                        Text("Kỷ lục \(env.selfDisplayLabel): \(selfBestScore)đ")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                        Spacer()
                        Text("Kỷ lục \(env.partnerDisplayLabel): \(partnerBestScore)đ")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.sage)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(UsTwoPaperPalette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoPaperPalette.divider, lineWidth: 0.8))
                }

                if items.isEmpty {
                    UsTwoEmptyStateView(
                        icon: "questionmark.circle",
                        title: "Chưa có câu đố nào",
                        subtitle: "Chuyển sang mục Soạn câu đố để tạo bộ câu hỏi kỷ niệm riêng của hai đứa."
                    )
                } else if finishedQuiz {
                    VStack(spacing: 14) {
                        Image(systemName: "trophy.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(UsTwoTheme.honey)
                        Text("Hoàn thành bộ câu đố!")
                            .font(UsTwoTheme.editorialTitle(24))
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                        Text("Bạn trả lời đúng \(correctCount) / \(items.count) câu.")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        UsTwoPrimaryButton("Chơi lại từ đầu") {
                            playIndex = 0
                            correctCount = 0
                            userGuess = ""
                            showAnswer = false
                            finishedQuiz = false
                            UsTwoHaptics.light()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .usTwoCard(cornerRadius: 18, padding: 22)
                } else {
                    let safeIndex = min(playIndex, items.count - 1)
                    let current = items[safeIndex]
                    let authorLabel: String? = {
                        guard let aid = current.authorId else { return nil }
                        return aid == env.activeUserId ? "Bạn tạo" : "\(env.partnerDisplayLabel) đố bạn"
                    }()

                    HStack {
                        Text("Câu \(safeIndex + 1) / \(items.count)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        Spacer()
                        if let authorLabel {
                            Text(authorLabel)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(UsTwoPaperPalette.wineSoft)
                                .clipShape(Capsule())
                        }
                    }

                    Text(current.question)
                        .font(UsTwoTheme.editorialTitle(24))
                        .foregroundStyle(UsTwoPaperPalette.textPrimary)

                    TextField("Nhập câu trả lời của bạn…", text: $userGuess)
                        .font(.body)
                        .padding(.vertical, 8)
                        .disabled(showAnswer)
                    Divider().overlay(UsTwoPaperPalette.divider)

                    if showAnswer {
                        let matched = GameTextNormalizer.isMatch(userGuess, current.answer)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(matched ? "Chính xác!" : "Đáp án đúng:")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(matched ? UsTwoTheme.sage : UsTwoPaperPalette.wine)
                            Text(current.answer)
                                .font(UsTwoTheme.editorialTitle(20))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .usTwoCard(cornerRadius: 14)

                        let isLast = (safeIndex + 1) >= items.count
                        UsTwoPrimaryButton(isLast ? "Xem kết quả" : "Câu tiếp theo") {
                            if isLast {
                                finishedQuiz = true
                                Task { await recordBestScoreIfHigher() }
                            } else {
                                playIndex = safeIndex + 1
                                userGuess = ""
                                showAnswer = false
                            }
                        }
                    } else {
                        UsTwoPrimaryButton("Kiểm tra đáp án") {
                            UsTwoKeyboard.dismiss()
                            let matched = GameTextNormalizer.isMatch(userGuess, current.answer)
                            if matched {
                                correctCount += 1
                                UsTwoHaptics.success()
                            } else {
                                UsTwoHaptics.light()
                            }
                            showAnswer = true
                        }
                        .disabled(userGuess.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                GameLiveEmoteBar { emoji, label in
                    Task {
                        if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: emoji, label: label) {
                            session = updated
                            showLiveToast("Bạn: \(emoji) \(label)")
                        }
                    }
                }
                .padding(.horizontal, -20)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var authorView: some View {
        Form {
            Section("Tạo câu đố bí mật · đáp án của bạn sẽ ẩn với \(env.partnerDisplayLabel)") {
                if let quizSyncError {
                    Text(quizSyncError)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                }
                TextField("Câu hỏi kỷ niệm", text: $draftQ)
                TextField("Đáp án đúng", text: $draftA)
                Button("Thêm vào bộ câu đố") {
                    let q = draftQ.trimmingCharacters(in: .whitespacesAndNewlines)
                    let a = draftA.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !q.isEmpty, !a.isEmpty else { return }
                    items.insert(QuizItem(question: q, answer: a, authorId: env.activeUserId), at: 0)
                    draftQ = ""
                    draftA = ""
                    finishedQuiz = false
                    playIndex = 0
                    UsTwoKeyboard.dismiss()
                    UsTwoHaptics.light()
                    Task { await saveToServer() }
                }
                .foregroundStyle(UsTwoPaperPalette.wine)
                .disabled(draftQ.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draftA.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section("Danh sách đã soạn · \(items.count)") {
                ForEach(items) { item in
                    let isPartnerSecret = item.authorId != nil && item.authorId != env.activeUserId
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.question).font(.body)
                        if isPartnerSecret {
                            Label("Đáp án bí mật của \(env.partnerDisplayLabel) (ẩn để giữ bất ngờ)", systemImage: "lock.fill")
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        } else {
                            Text("Đáp án: \(item.answer)")
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }
                    }
                }
                .onDelete { offsets in
                    if let first = offsets.first {
                        pendingDeleteQuizItem = items[first]
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .confirmationDialog(
            "Xóa câu đố này?",
            isPresented: Binding(
                get: { pendingDeleteQuizItem != nil },
                set: { if !$0 { pendingDeleteQuizItem = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Xóa câu đố", role: .destructive) {
                if let target = pendingDeleteQuizItem {
                    pendingDeleteQuizItem = nil
                    let backup = items
                    items.removeAll { $0.id == target.id }
                    if playIndex >= items.count { playIndex = 0 }
                    Task { await saveToServer(rollbackOnError: backup) }
                }
            }
            Button("Hủy", role: .cancel) { pendingDeleteQuizItem = nil }
        } message: {
            if let target = pendingDeleteQuizItem {
                Text("\"\(target.question)\" sẽ bị xóa khỏi bộ câu đố chung.")
            }
        }
    }

    private func showLiveToast(_ msg: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { liveToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if liveToast == msg { withAnimation(.easeOut(duration: 0.2)) { liveToast = nil } }
        }
    }

    private func loadFromServer(isInitial: Bool) async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "anniversary_quiz") {
            session = s
            if let raw = s.publicState["quiz_json"], let data = raw.data(using: .utf8),
               let decoded = try? JSONDecoder().decode([QuizItem].self, from: data) {
                items = decoded
            }
            if let emote = GameLiveSyncHelper.latestEmote(
                from: s, selfId: env.activeUserId,
                partnerName: env.partnerDisplayLabel, selfName: env.selfDisplayLabel
            ), emote.id != lastSeenEmoteId {
                lastSeenEmoteId = emote.id
                if !isInitial && !emote.isSelf {
                    UsTwoHaptics.light()
                    showLiveToast(emote.text)
                }
            }
        }
    }

    private func recordBestScoreIfHigher() async {
        guard let s = session, let uid = env.activeUserId else { return }
        guard correctCount > selfBestScore else { return }
        if let updated = try? await GameLiveSyncHelper.patchState(
            env: env, session: s,
            updates: [GameScoreHelper.userScoreKey(prefix: "quiz_best", userId: uid): "\(correctCount)"]
        ) {
            session = updated
        }
    }

    private func saveToServer(rollbackOnError backup: [QuizItem]? = nil) async {
        guard let s = session,
              let data = try? JSONEncoder().encode(items),
              let str = String(data: data, encoding: .utf8) else { return }
        do {
            session = try await GameLiveSyncHelper.patchState(env: env, session: s, updates: ["quiz_json": str])
            quizSyncError = nil
        } catch {
            if let backup { items = backup }
            quizSyncError = "Chưa lưu được bộ câu đố: \(error.localizedDescription)"
        }
    }
}

// MARK: - 7. Vòng quay hẹn hò — Visual Spinning Wheel Canvas + Presets + Date/Time Picker

struct DecisionWheelView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var session: GameSessionDTO?
    @State private var options = GamePromptBank.wheelPresets[0].options
    @State private var picked: String?
    @State private var lastPickerName: String?
    @State private var wheelRotation: Double = 0
    @State private var isSpinning = false
    @State private var showEditSheet = false
    @State private var newOption = ""
    @State private var scheduledNotice: String?
    @State private var showScheduleSheet = false
    @State private var scheduledDate: Date = Date().addingTimeInterval(3600 * 3)
    @State private var isScheduling = false
    @State private var lastSpinTs = ""
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var pingTick = 0

    var body: some View {
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    GameLivePresencePill(
                        partnerName: env.partnerDisplayLabel,
                        partnerOnline: partnerInRoom,
                        liveToast: liveToast,
                        gameTitleForInvite: "Vòng quay hẹn hò"
                    ) {
                        Task {
                            let ok = await GameLiveSyncHelper.sendChatInvite(env: env, gameTitle: "Vòng quay hẹn hò")
                            showLiveToast(ok ? "Đã gửi lời mời vào Chat!" : "Chưa gửi được lời mời.")
                        }
                    }

                    // Quick topic presets
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(GamePromptBank.wheelPresets) { preset in
                                Button {
                                    guard !isSpinning else { return }
                                    UsTwoHaptics.light()
                                    options = preset.options
                                    picked = nil
                                    Task { await saveOptions() }
                                } label: {
                                    Text(preset.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(options == preset.options ? .white : UsTwoPaperPalette.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(options == preset.options ? UsTwoPaperPalette.wine : UsTwoPaperPalette.surface)
                                        .clipShape(Capsule())
                                        .overlay(Capsule().stroke(UsTwoPaperPalette.divider, lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .padding(.horizontal, -20)

                    // Visual Spinning Wheel Graphic with top pointer
                    ZStack(alignment: .top) {
                        SpinningWheelGraphic(options: options, rotationDegrees: wheelRotation)
                            .frame(width: 264, height: 264)
                            .padding(.top, 14)

                        // Top Pointer Triangle
                        WheelPointerTriangle()
                            .fill(UsTwoPaperPalette.wine)
                            .frame(width: 24, height: 22)
                            .shadow(color: Color.black.opacity(0.18), radius: 3, y: 2)
                    }

                    // Result Card
                    VStack(spacing: 4) {
                        Text(isSpinning ? "Đang quay…" : (picked == nil ? "Chạm nút bên dưới để quay chung" : "Kết quả vòng quay"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        if let picked, !isSpinning {
                            Text(picked)
                                .font(UsTwoTheme.editorialDisplay(26))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                                .multilineTextAlignment(.center)
                            if let picker = lastPickerName {
                                Text("Vừa quay bởi \(picker)")
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                    .background(UsTwoPaperPalette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(UsTwoPaperPalette.divider, lineWidth: 0.8))

                    UsTwoPrimaryButton(isSpinning ? "Đang quay…" : (picked == nil ? "Quay ngay" : "Quay lại"), isLoading: isSpinning) {
                        Task { await spinWheelAnimated() }
                    }
                    .disabled(options.isEmpty || isSpinning)

                    if let picked, !isSpinning {
                        Button {
                            scheduledDate = defaultNextDateSlot(from: env.clock.now)
                            showScheduleSheet = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "calendar.badge.plus")
                                Text("Chốt lịch \"\(picked)\" vào Lịch chung")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoPaperPalette.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoPaperPalette.divider, lineWidth: 1))
                        }
                        .disabled(isScheduling)
                    }

                    if let scheduledNotice {
                        Text(scheduledNotice)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.sage)
                    }

                    // Current options preview chips
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Các lựa chọn trên vòng quay (\(options.count))")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            Spacer()
                            Button("Sửa") { showEditSheet = true }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(options, id: \.self) { opt in
                                    Text(opt)
                                        .font(.caption)
                                        .foregroundStyle(opt == picked ? UsTwoPaperPalette.wine : UsTwoPaperPalette.textPrimary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(opt == picked ? UsTwoPaperPalette.wineSoft : UsTwoPaperPalette.surface)
                                        .clipShape(Capsule())
                                        .overlay(Capsule().stroke(UsTwoPaperPalette.divider, lineWidth: 0.7))
                                }
                            }
                        }
                    }

                    GameLiveEmoteBar { emoji, label in
                        Task {
                            if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: emoji, label: label) {
                                session = updated
                                showLiveToast("Bạn: \(emoji) \(label)")
                            }
                        }
                    }
                    .padding(.horizontal, -20)
                }
                .padding(20)
            }
        }
        .navigationTitle("Vòng quay hẹn hò")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Sửa lựa chọn") { showEditSheet = true }
                    .foregroundStyle(UsTwoPaperPalette.wine)
            }
        }
        .sheet(isPresented: $showScheduleSheet) {
            NavigationStack {
                Form {
                    Section("Sự kiện hẹn hò") {
                        Text(picked ?? "")
                            .font(UsTwoTheme.editorialTitle(19))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                        DatePicker("Ngày và giờ", selection: $scheduledDate, in: env.clock.now..., displayedComponents: [.date, .hourAndMinute])
                    }
                }
                .scrollContentBackground(.hidden)
                .navigationTitle("Chốt vào Lịch chung")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Hủy") { showScheduleSheet = false }
                            .foregroundStyle(UsTwoPaperPalette.wine)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Lưu lịch") {
                            if let target = picked {
                                showScheduleSheet = false
                                Task { await schedulePickedOption(target, at: scheduledDate) }
                            }
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(UsTwoPaperPalette.wine)
                    }
                }
                .usTwoModalChrome()
            }
            .presentationDetents([.height(300)])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showEditSheet) {
            NavigationStack {
                Form {
                    Section("Thêm lựa chọn · tự đồng bộ hai máy") {
                        HStack {
                            TextField("VD: Phở cuốn Ngũ Xã", text: $newOption)
                            Button("Thêm") {
                                let t = newOption.trimmingCharacters(in: .whitespaces)
                                guard !t.isEmpty else { return }
                                options.append(t)
                                newOption = ""
                                Task { await saveOptions() }
                            }
                            .fontWeight(.semibold)
                            .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                    }
                    Section("Danh sách hiện tại · \(options.count)") {
                        ForEach(options, id: \.self) { Text($0) }
                            .onDelete { offsets in
                                options.remove(atOffsets: offsets)
                                Task { await saveOptions() }
                            }
                    }
                }
                .scrollContentBackground(.hidden)
                .navigationTitle("Sửa lựa chọn")
                .navigationBarTitleDisplayMode(.inline)
                .usTwoKeyboardDismissToolbar(label: "Ẩn")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Xong") { showEditSheet = false }
                            .fontWeight(.semibold)
                            .foregroundStyle(UsTwoPaperPalette.wine)
                    }
                }
                .usTwoModalChrome()
            }
            .presentationDragIndicator(.visible)
        }
        .task {
            await loadOptions(isInitial: true)
            if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                session = pinged
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1200))
                guard !Task.isCancelled else { break }
                if !isSpinning {
                    await loadOptions(isInitial: false)
                    pingTick += 1
                    if pingTick % 5 == 0 {
                        if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                            session = pinged
                        }
                    }
                }
            }
        }
    }

    private func defaultNextDateSlot(from now: Date) -> Date {
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        if hour < 17 {
            return cal.date(bySettingHour: 19, minute: 0, second: 0, of: now) ?? now.addingTimeInterval(3600 * 3)
        }
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86400)
        return cal.date(bySettingHour: 19, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    private func showLiveToast(_ msg: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { liveToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if liveToast == msg { withAnimation(.easeOut(duration: 0.2)) { liveToast = nil } }
        }
    }

    private func spinWheelAnimated() async {
        guard !options.isEmpty else { return }
        isSpinning = true
        scheduledNotice = nil
        let count = options.count
        let targetIndex: Int = {
            if count > 1, let prev = picked, let prevIdx = options.firstIndex(of: prev) {
                var candidate = Int.random(in: 0..<count)
                if candidate == prevIdx { candidate = (candidate + 1) % count }
                return candidate
            }
            return Int.random(in: 0..<count)
        }()
        let finalChoice = options[targetIndex]

        // Compute exact landing angle so slice `targetIndex` aligns cleanly under top pointer (-90 deg).
        let sliceAngle = 360.0 / Double(count)
        let targetSliceCenter = (Double(targetIndex) + 0.5) * sliceAngle
        let currentMod = wheelRotation.truncatingRemainder(dividingBy: 360.0)
        let desiredMod = (360.0 - targetSliceCenter).truncatingRemainder(dividingBy: 360.0)
        let deltaMod = (desiredMod - currentMod + 360.0).truncatingRemainder(dividingBy: 360.0)
        let fullSpins = Double(Int.random(in: 5...7)) * 360.0
        let finalRotation = wheelRotation + fullSpins + deltaMod

        withAnimation(.timingCurve(0.14, 0.85, 0.22, 1.0, duration: 2.6)) {
            wheelRotation = finalRotation
        }

        // Tactile ticking feedback matching deceleration
        for tick in 0..<12 {
            UsTwoHaptics.light()
            try? await Task.sleep(for: .milliseconds(90 + tick * 20))
        }
        try? await Task.sleep(for: .milliseconds(250))

        picked = finalChoice
        lastPickerName = env.selfDisplayLabel
        isSpinning = false
        UsTwoHaptics.success()

        if let s = session {
            let ts = "\(Int(env.clock.now.timeIntervalSince1970 * 1000))"
            lastSpinTs = ts
            if let updated = try? await GameLiveSyncHelper.patchState(env: env, session: s, updates: [
                "last_picked": finalChoice,
                "last_picker": env.selfDisplayLabel,
                "last_spin_ts": ts
            ]) {
                session = updated
            }
        }
    }

    private func loadOptions(isInitial: Bool) async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "wheel") {
            session = s
            if let raw = s.publicState["options_json"], let data = raw.data(using: .utf8),
               let decoded = try? JSONDecoder().decode([String].self, from: data), !decoded.isEmpty {
                options = decoded
            }
            if let spinTs = s.publicState["last_spin_ts"], !spinTs.isEmpty, spinTs != lastSpinTs {
                lastSpinTs = spinTs
                if let remotePicked = s.publicState["last_picked"], !remotePicked.isEmpty {
                    picked = remotePicked
                    lastPickerName = s.publicState["last_picker"]
                    if !isInitial && lastPickerName != env.selfDisplayLabel {
                        UsTwoHaptics.success()
                        showLiveToast("\(lastPickerName ?? env.partnerDisplayLabel) vừa quay ra \"\(remotePicked)\"!")
                    }
                }
            }
            if let emote = GameLiveSyncHelper.latestEmote(
                from: s, selfId: env.activeUserId,
                partnerName: env.partnerDisplayLabel, selfName: env.selfDisplayLabel
            ), emote.id != lastSeenEmoteId {
                lastSeenEmoteId = emote.id
                if !isInitial && !emote.isSelf {
                    UsTwoHaptics.light()
                    showLiveToast(emote.text)
                }
            }
        }
    }

    private func saveOptions() async {
        guard let s = session,
              let data = try? JSONEncoder().encode(options),
              let str = String(data: data, encoding: .utf8) else { return }
        if let updated = try? await GameLiveSyncHelper.patchState(env: env, session: s, updates: ["options_json": str]) {
            session = updated
        }
    }

    private func schedulePickedOption(_ title: String, at startDate: Date) async {
        guard let cid = env.couple?.id, !isScheduling else { return }
        isScheduling = true
        defer { isScheduling = false }
        let ev = CalendarEventItem(
            id: UUID(),
            title: title,
            notes: "Chốt từ Vòng quay hẹn hò",
            placeName: title,
            startsAt: startDate,
            endsAt: startDate.addingTimeInterval(7200),
            eventKind: "date",
            rsvpStatus: "accepted",
            timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        )
        do {
            try await env.gateway.addCalendarEvent(coupleId: cid, event: ev)
            _ = await env.notificationService.scheduleCalendarEventReminder(event: ev)
            let formatted = startDate.formatted(date: .abbreviated, time: .shortened)
            scheduledNotice = "Đã thêm \"\(title)\" (\(formatted)) vào Lịch chung."
            UsTwoHaptics.success()
        } catch {
            scheduledNotice = "Chưa thêm được vào Lịch chung: \(error.localizedDescription)"
        }
    }
}

private struct SpinningWheelGraphic: View {
    let options: [String]
    let rotationDegrees: Double

    private let sliceColors: [Color] = [
        Color(red: 0.50, green: 0.06, blue: 0.18), // Wine
        Color(red: 0.96, green: 0.91, blue: 0.86), // Warm sand
        Color(red: 0.25, green: 0.49, blue: 0.36), // Sage
        Color(red: 0.94, green: 0.85, blue: 0.72), // Honey cream
        Color(red: 0.72, green: 0.49, blue: 0.16), // Amber
        Color(red: 0.87, green: 0.79, blue: 0.81), // Dusty rose
        Color(red: 0.24, green: 0.43, blue: 0.65), // Slate blue
        Color(red: 0.91, green: 0.89, blue: 0.85)  // Stone paper
    ]

    private func isDarkSlice(_ index: Int) -> Bool {
        let idx = index % sliceColors.count
        return idx == 0 || idx == 2 || idx == 4 || idx == 6
    }

    var body: some View {
        let items = options.isEmpty ? ["Thêm lựa chọn"] : options
        let count = items.count
        let sliceDeg = 360.0 / Double(count)

        ZStack {
            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 - 4

                for i in 0..<count {
                    let startDeg = -90.0 + Double(i) * sliceDeg
                    let endDeg = startDeg + sliceDeg
                    var slice = Path()
                    slice.move(to: center)
                    slice.addArc(
                        center: center,
                        radius: radius,
                        startAngle: .degrees(startDeg),
                        endAngle: .degrees(endDeg),
                        clockwise: false
                    )
                    slice.closeSubpath()

                    ctx.fill(slice, with: .color(sliceColors[i % sliceColors.count]))
                    ctx.stroke(slice, with: .color(Color.white.opacity(0.85)), lineWidth: 1.5)

                    // Draw concise readable label radially
                    let midRad = (startDeg + sliceDeg / 2.0) * .pi / 180.0
                    let labelRadius = radius * 0.62
                    let lx = center.x + cos(midRad) * labelRadius
                    let ly = center.y + sin(midRad) * labelRadius
                    let rawText = items[i]
                    let clipped = rawText.count > 13 ? String(rawText.prefix(12)) + "…" : rawText
                    let textColor: Color = isDarkSlice(i) ? .white : UsTwoPaperPalette.textPrimary
                    let resolved = ctx.resolve(
                        Text(clipped)
                            .font(.system(size: count > 7 ? 10 : 11.5, weight: .semibold))
                            .foregroundStyle(textColor)
                    )
                    ctx.drawLayer { layer in
                        layer.translateBy(x: lx, y: ly)
                        layer.rotate(by: .radians(midRad))
                        layer.draw(resolved, at: .zero, anchor: .center)
                    }
                }

                // Outer rim ring
                let rimRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                ctx.stroke(Path(ellipseIn: rimRect), with: .color(UsTwoPaperPalette.wine.opacity(0.35)), lineWidth: 3)
            }
            .rotationEffect(.degrees(rotationDegrees))

            // Center medallion
            Circle()
                .fill(UsTwoPaperPalette.surface)
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(UsTwoPaperPalette.wine, lineWidth: 2.5))
                .overlay(
                    Image(systemName: "heart.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                )
                .shadow(color: Color.black.opacity(0.12), radius: 4, y: 2)
        }
    }
}

private struct WheelPointerTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - 8. Thử thách 7 / 30 ngày — 30 Unique Tasks + Per-Partner Checkmarks + Completion Celebration

struct CoupleChallengeView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var session: GameSessionDTO?
    @State private var modeDays = 7
    @State private var pendingSwitchMode: Int?
    @State private var completed7: Set<Int> = []
    @State private var completed30: Set<Int> = []
    @State private var selfCompleted7: Set<Int> = []
    @State private var selfCompleted30: Set<Int> = []
    @State private var partnerCompleted7: Set<Int> = []
    @State private var partnerCompleted30: Set<Int> = []
    @State private var challengeError: String?
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var showResetCycleConfirm = false
    @State private var pingTick = 0

    private var activeCompleted: Set<Int> { modeDays == 7 ? completed7 : completed30 }
    private var activeSelfCompleted: Set<Int> { modeDays == 7 ? selfCompleted7 : selfCompleted30 }
    private var activePartnerCompleted: Set<Int> { modeDays == 7 ? partnerCompleted7 : partnerCompleted30 }

    private var nextIncompleteDay: Int? {
        GameScoreHelper.nextIncompleteDay(total: modeDays, completed: activeCompleted)
    }

    var body: some View {
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)
        let progressFrac = Double(activeCompleted.count) / Double(max(1, modeDays))

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Spacer()
                        GameLivePresencePill(
                            partnerName: env.partnerDisplayLabel,
                            partnerOnline: partnerInRoom,
                            liveToast: liveToast,
                            gameTitleForInvite: "Thử thách \(modeDays) ngày"
                        ) {
                            Task {
                                let ok = await GameLiveSyncHelper.sendChatInvite(env: env, gameTitle: "Thử thách \(modeDays) ngày")
                                showLiveToast(ok ? "Đã gửi lời mời vào Chat!" : "Chưa gửi được lời mời.")
                            }
                        }
                        Spacer()
                    }

                    UsTwoSegmentedControl(
                        selection: Binding(
                            get: { modeDays },
                            set: { days in
                                guard days != modeDays else { return }
                                if !activeCompleted.isEmpty {
                                    pendingSwitchMode = days
                                } else {
                                    modeDays = days
                                }
                            }
                        ),
                        options: [
                            UsTwoSegmentedOption(7, title: "7 ngày · \(completed7.count)/7"),
                            UsTwoSegmentedOption(30, title: "30 ngày · \(completed30.count)/30")
                        ]
                    )

                    // Progress bar
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Tiến độ chu kỳ \(modeDays) ngày")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            Spacer()
                            Text("\(Int((progressFrac * 100).rounded()))%")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(UsTwoPaperPalette.controlFill)
                                Capsule().fill(UsTwoPaperPalette.wine)
                                    .frame(width: max(6, geo.size.width * progressFrac))
                            }
                        }
                        .frame(height: 8)
                    }

                    if let challengeError {
                        Text(challengeError)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }

                    if let dayNum = nextIncompleteDay {
                        let taskText = GamePromptBank.challengeTasks30[(dayNum - 1) % GamePromptBank.challengeTasks30.count]
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Gợi ý tiếp theo · Ngày \(dayNum)/\(modeDays)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                            Text(taskText)
                                .font(UsTwoTheme.editorialTitle(21))
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)

                            UsTwoPrimaryButton("Đánh dấu hoàn thành Ngày \(dayNum)") {
                                toggleDay(dayNum)
                            }
                        }
                        .usTwoCard(cornerRadius: 16)
                    } else {
                        // All days completed celebration card
                        VStack(spacing: 12) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 34))
                                .foregroundStyle(UsTwoTheme.honey)
                            Text("Chúc mừng hai đứa đã hoàn thành \(modeDays)/\(modeDays) ngày!")
                                .font(UsTwoTheme.editorialTitle(21))
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                                .multilineTextAlignment(.center)
                            UsTwoPrimaryButton("Bắt đầu chu kỳ mới") {
                                showResetCycleConfirm = true
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .usTwoCard(cornerRadius: 16, padding: 18)
                    }

                    GameLiveEmoteBar { emoji, label in
                        Task {
                            if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: emoji, label: label) {
                                session = updated
                                showLiveToast("Bạn: \(emoji) \(label)")
                            }
                        }
                    }
                    .padding(.horizontal, -20)

                    VStack(alignment: .leading, spacing: 0) {
                        Text("Danh sách \(modeDays) nhiệm vụ riêng biệt")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            .padding(.bottom, 8)

                        Divider().overlay(UsTwoPaperPalette.divider)
                        ForEach(1...modeDays, id: \.self) { day in
                            let done = activeCompleted.contains(day)
                            let selfDone = activeSelfCompleted.contains(day)
                            let partnerDone = activePartnerCompleted.contains(day)
                            let taskText = GamePromptBank.challengeTasks30[(day - 1) % GamePromptBank.challengeTasks30.count]
                            Button {
                                toggleDay(day)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(done ? UsTwoTheme.sage : UsTwoPaperPalette.textSecondary.opacity(0.6))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Ngày \(day): \(taskText)")
                                            .font(.subheadline)
                                            .foregroundStyle(done ? UsTwoPaperPalette.textSecondary : UsTwoPaperPalette.textPrimary)
                                            .multilineTextAlignment(.leading)
                                        if selfDone || partnerDone {
                                            HStack(spacing: 6) {
                                                if selfDone {
                                                    Text(env.selfDisplayLabel)
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(UsTwoPaperPalette.wine)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(UsTwoPaperPalette.wineSoft)
                                                        .clipShape(Capsule())
                                                }
                                                if partnerDone {
                                                    Text(env.partnerDisplayLabel)
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(UsTwoTheme.sage)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(UsTwoTheme.sage.opacity(0.14))
                                                        .clipShape(Capsule())
                                                }
                                            }
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoPaperPalette.divider)
                        }
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Thử thách \(modeDays) ngày")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Bắt đầu lại chu kỳ \(modeDays) ngày?", isPresented: $showResetCycleConfirm, titleVisibility: .visible) {
            Button("Đặt lại chu kỳ \(modeDays) ngày", role: .destructive) {
                Task { await resetCurrentCycle() }
            }
            Button("Hủy", role: .cancel) {}
        }
        .task {
            await loadProgress(isInitial: true)
            if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                session = pinged
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1800))
                guard !Task.isCancelled else { break }
                await loadProgress(isInitial: false)
                pingTick += 1
                if pingTick % 4 == 0 {
                    if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                        session = pinged
                    }
                }
            }
        }
        .alert(
            "Chuyển sang chế độ \(pendingSwitchMode ?? 7) ngày?",
            isPresented: Binding(
                get: { pendingSwitchMode != nil },
                set: { if !$0 { pendingSwitchMode = nil } }
            )
        ) {
            Button("Ở lại", role: .cancel) { pendingSwitchMode = nil }
            Button("Chuyển") {
                if let next = pendingSwitchMode {
                    modeDays = next
                    pendingSwitchMode = nil
                }
            }
        } message: {
            Text("Tiến độ hiện tại vẫn được giữ riêng cho từng chế độ.")
        }
    }

    private func showLiveToast(_ msg: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { liveToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if liveToast == msg { withAnimation(.easeOut(duration: 0.2)) { liveToast = nil } }
        }
    }

    private func modePill(days: Int, label: String) -> some View {
        let selected = modeDays == days
        return Button {
            guard days != modeDays else { return }
            if !activeCompleted.isEmpty {
                pendingSwitchMode = days
            } else {
                modeDays = days
            }
        } label: {
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(selected ? .white : UsTwoPaperPalette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(selected ? UsTwoPaperPalette.wine : UsTwoPaperPalette.controlFill)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func toggleDay(_ day: Int) {
        let backup7 = completed7, backup30 = completed30
        let backupS7 = selfCompleted7, backupS30 = selfCompleted30
        UsTwoHaptics.success()
        if modeDays == 7 {
            if selfCompleted7.contains(day) {
                selfCompleted7.remove(day)
                if !partnerCompleted7.contains(day) { completed7.remove(day) }
            } else {
                selfCompleted7.insert(day)
                completed7.insert(day)
            }
        } else {
            if selfCompleted30.contains(day) {
                selfCompleted30.remove(day)
                if !partnerCompleted30.contains(day) { completed30.remove(day) }
            } else {
                selfCompleted30.insert(day)
                completed30.insert(day)
            }
        }
        Task { await saveProgress(backup7: backup7, backup30: backup30, backupS7: backupS7, backupS30: backupS30) }
    }

    private func resetCurrentCycle() async {
        guard let s = session, let uid = env.activeUserId else { return }
        let uSuffix = uid.uuidString.lowercased()
        let pSuffix = env.couple?.partnerId.uuidString.lowercased()
        var patch: [String: String] = [:]
        if modeDays == 7 {
            completed7 = []
            selfCompleted7 = []
            partnerCompleted7 = []
            patch["done_7"] = ""
            patch["done_7_\(uSuffix)"] = ""
            if let pSuffix { patch["done_7_\(pSuffix)"] = "" }
        } else {
            completed30 = []
            selfCompleted30 = []
            partnerCompleted30 = []
            patch["done_30"] = ""
            patch["done_30_\(uSuffix)"] = ""
            if let pSuffix { patch["done_30_\(pSuffix)"] = "" }
        }
        if let updated = try? await GameLiveSyncHelper.patchState(env: env, session: s, updates: patch) {
            session = updated
            showLiveToast("Đã bắt đầu chu kỳ \(modeDays) ngày mới!")
        }
    }

    private func parseDaySet(_ raw: String?) -> Set<Int> {
        guard let raw, !raw.isEmpty else { return [] }
        return Set(raw.split(separator: ",").compactMap { Int($0) })
    }

    private func loadProgress(isInitial: Bool) async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "challenge_7") {
            session = s
            let prevCount = completed7.count + completed30.count
            let legacy7 = parseDaySet(s.publicState["done_7"])
            let legacy30 = parseDaySet(s.publicState["done_30"])
            let uKey = env.activeUserId?.uuidString.lowercased()
            let pKey = env.couple?.partnerId.uuidString.lowercased()

            let s7 = uKey.map { parseDaySet(s.publicState["done_7_\($0)"]) } ?? []
            let s30 = uKey.map { parseDaySet(s.publicState["done_30_\($0)"]) } ?? []
            let p7 = pKey.map { parseDaySet(s.publicState["done_7_\($0)"]) } ?? []
            let p30 = pKey.map { parseDaySet(s.publicState["done_30_\($0)"]) } ?? []

            selfCompleted7 = s7.isEmpty && p7.isEmpty ? legacy7 : s7
            selfCompleted30 = s30.isEmpty && p30.isEmpty ? legacy30 : s30
            partnerCompleted7 = p7
            partnerCompleted30 = p30
            completed7 = legacy7.union(s7).union(p7)
            completed30 = legacy30.union(s30).union(p30)

            if !isInitial && (completed7.count + completed30.count) > prevCount {
                UsTwoHaptics.light()
                showLiveToast("Tiến độ thử thách vừa được cập nhật!")
            }
            if let emote = GameLiveSyncHelper.latestEmote(
                from: s, selfId: env.activeUserId,
                partnerName: env.partnerDisplayLabel, selfName: env.selfDisplayLabel
            ), emote.id != lastSeenEmoteId {
                lastSeenEmoteId = emote.id
                if !isInitial && !emote.isSelf {
                    UsTwoHaptics.light()
                    showLiveToast(emote.text)
                }
            }
        }
    }

    private func saveProgress(backup7: Set<Int>, backup30: Set<Int>, backupS7: Set<Int>, backupS30: Set<Int>) async {
        guard let s = session, let uid = env.activeUserId else { return }
        let uKey = uid.uuidString.lowercased()
        let patch: [String: String] = [
            "done_7": completed7.sorted().map(String.init).joined(separator: ","),
            "done_30": completed30.sorted().map(String.init).joined(separator: ","),
            "done_7_\(uKey)": selfCompleted7.sorted().map(String.init).joined(separator: ","),
            "done_30_\(uKey)": selfCompleted30.sorted().map(String.init).joined(separator: ",")
        ]
        do {
            session = try await GameLiveSyncHelper.patchState(env: env, session: s, updates: patch)
            challengeError = nil
        } catch {
            completed7 = backup7
            completed30 = backup30
            selfCompleted7 = backupS7
            selfCompleted30 = backupS30
            challengeError = "Chưa lưu được tiến độ thử thách: \(error.localizedDescription)"
        }
    }
}

// MARK: - 9. (MỚI) Chọn nhanh A hay B (This or That) — Backed by `challenge_30` (Zero Migration!)

struct ThisOrThatGameView: View {
    @EnvironmentObject private var env: AppEnvironment
    @State private var session: GameSessionDTO?
    @State private var round = 1
    @State private var isSubmitting = false
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var showResetConfirm = false
    @State private var pingTick = 0

    private var currentPair: GamePromptBank.ThisOrThatPair {
        let pairs = GamePromptBank.thisOrThatPairs
        return pairs[(max(1, round) - 1) % pairs.count]
    }

    private var selfChoice: String? {
        guard let uid = env.activeUserId else { return nil }
        let raw = session?.publicState["tot_r\(round)_\(uid.uuidString.lowercased())"] ?? ""
        return raw.isEmpty ? nil : raw
    }

    private var partnerChoice: String? {
        guard let pid = env.couple?.partnerId else { return nil }
        let raw = session?.publicState["tot_r\(round)_\(pid.uuidString.lowercased())"] ?? ""
        return raw.isEmpty ? nil : raw
    }

    private var bothChosen: Bool { selfChoice != nil && partnerChoice != nil }

    private var matchCount: Int { Int(session?.publicState["tot_match"] ?? "0") ?? 0 }
    private var totalCount: Int { Int(session?.publicState["tot_total"] ?? "0") ?? 0 }

    var body: some View {
        let pair = currentPair
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)
        let compatPct = totalCount > 0 ? Int((Double(matchCount) / Double(totalCount) * 100.0).rounded()) : 0

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    GameLivePresencePill(
                        partnerName: env.partnerDisplayLabel,
                        partnerOnline: partnerInRoom,
                        liveToast: liveToast,
                        gameTitleForInvite: "Chọn nhanh A / B"
                    ) {
                        Task {
                            let ok = await GameLiveSyncHelper.sendChatInvite(env: env, gameTitle: "Chọn nhanh A / B")
                            showLiveToast(ok ? "Đã gửi lời mời vào Chat!" : "Chưa gửi được lời mời.")
                        }
                    }

                    // Compatibility Header
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Câu \(round) · \(pair.category)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            Text("Hai đứa chọn cùng lúc nhé")
                                .font(UsTwoTheme.editorialTitle(20))
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                        }
                        Spacer()
                        if totalCount > 0 {
                            VStack(alignment: .trailing, spacing: 1) {
                                Text("\(compatPct)%")
                                    .font(UsTwoTheme.editorialDisplay(22))
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                Text("Hợp \(matchCount)/\(totalCount)")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(UsTwoPaperPalette.wineSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }

                    // Option A vs Option B Cards
                    VStack(spacing: 12) {
                        optionCard(code: "A", title: pair.optionA)
                        Text("HAY LÀ")
                            .font(.caption2.weight(.bold))
                            .tracking(1.4)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        optionCard(code: "B", title: pair.optionB)
                    }

                    if bothChosen, let mine = selfChoice, let theirs = partnerChoice {
                        let matched = (mine == theirs)
                        VStack(spacing: 10) {
                            Label(
                                matched ? "Trùng khớp 100%! Hai đứa cùng chọn \"\(mine == "A" ? pair.optionA : pair.optionB)\"" : "Khác ý nhẹ — thú vị đấy!",
                                systemImage: matched ? "sparkles" : "arrow.triangle.branch"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(matched ? UsTwoTheme.sage : UsTwoPaperPalette.wine)
                            .multilineTextAlignment(.center)

                            HStack(spacing: 10) {
                                UsTwoSecondaryButton("Bàn tiếp", systemImage: "bubble.left", minHeight: 50) {
                                    GameLiveSyncHelper.openTopicInChat(
                                        env: env,
                                        topicKey: "tot-\(round)",
                                        summary: "Chọn nhanh A/B: \"\(pair.optionA)\" hay \"\(pair.optionB)\""
                                    )
                                }

                                UsTwoPrimaryButton("Câu tiếp theo") {
                                    Task { await advanceRound() }
                                }
                            }
                        }
                        .usTwoCard(cornerRadius: 16)
                    } else if let mine = selfChoice {
                        Text("Bạn đã chọn \"\(mine == "A" ? pair.optionA : pair.optionB)\" · Đang chờ \(env.partnerDisplayLabel) chọn…")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .usTwoCard(cornerRadius: 14)
                    }

                    GameLiveEmoteBar { emoji, label in
                        Task {
                            if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: emoji, label: label) {
                                session = updated
                                showLiveToast("Bạn: \(emoji) \(label)")
                            }
                        }
                    }
                    .padding(.horizontal, -20)

                    if totalCount > 0 {
                        Button("Đặt lại tỉ lệ hợp nhau") {
                            showResetConfirm = true
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Chọn nhanh A / B")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Đặt lại phiên Chọn nhanh A / B?", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("Bắt đầu lại từ câu 1", role: .destructive) {
                Task { await resetAll() }
            }
            Button("Hủy", role: .cancel) {}
        }
        .task {
            await syncFromServer(isInitial: true)
            if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                session = pinged
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { break }
                await syncFromServer(isInitial: false)
                pingTick += 1
                if pingTick % 6 == 0 {
                    if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                        session = pinged
                    }
                }
            }
        }
    }

    private func optionCard(code: String, title: String) -> some View {
        let isSelfPick = selfChoice == code
        let isPartnerPick = bothChosen && partnerChoice == code
        return Button {
            Task { await pickOption(code) }
        } label: {
            HStack(spacing: 12) {
                Text(code)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isSelfPick ? UsTwoPaperPalette.wine : UsTwoPaperPalette.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(isSelfPick ? Color.white : UsTwoPaperPalette.controlFill)
                    .clipShape(Circle())

                Text(title)
                    .font(UsTwoTheme.editorialTitle(19))
                    .foregroundStyle(isSelfPick ? .white : UsTwoPaperPalette.textPrimary)
                    .multilineTextAlignment(.leading)

                Spacer()

                if isPartnerPick {
                    Text(env.partnerDisplayLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isSelfPick ? UsTwoPaperPalette.wine : .white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(isSelfPick ? Color.white : UsTwoTheme.sage)
                        .clipShape(Capsule())
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(isSelfPick ? UsTwoPaperPalette.wine : UsTwoPaperPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isPartnerPick ? UsTwoTheme.sage : (isSelfPick ? UsTwoPaperPalette.wine : UsTwoPaperPalette.divider), lineWidth: isPartnerPick || isSelfPick ? 1.8 : 0.9)
            )
        }
        .buttonStyle(.plain)
        .disabled(selfChoice != nil || isSubmitting || session == nil)
    }

    private func showLiveToast(_ msg: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { liveToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if liveToast == msg { withAnimation(.easeOut(duration: 0.2)) { liveToast = nil } }
        }
    }

    private func syncFromServer(isInitial: Bool) async {
        guard let cid = env.couple?.id else { return }
        let wasBoth = bothChosen
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "challenge_30") {
            let isNewSession = session != nil && session?.id != s.id
            session = s
            if isNewSession {
                round = 1
                showLiveToast("Bắt đầu bộ câu mới!")
                return
            }
            if isInitial {
                round = max(1, s.roundNumber)
            } else if !bothChosen && selfChoice == nil && s.roundNumber > round {
                round = s.roundNumber
                showLiveToast("Sang câu \(round)!")
            }
            if !wasBoth && bothChosen && !isInitial {
                UsTwoHaptics.success()
                await recordScoreIfNeeded()
            }
            if let emote = GameLiveSyncHelper.latestEmote(
                from: s, selfId: env.activeUserId,
                partnerName: env.partnerDisplayLabel, selfName: env.selfDisplayLabel
            ), emote.id != lastSeenEmoteId {
                lastSeenEmoteId = emote.id
                if !isInitial && !emote.isSelf {
                    UsTwoHaptics.light()
                    showLiveToast(emote.text)
                }
            }
        }
    }

    private func pickOption(_ code: String) async {
        guard let s = session, let uid = env.activeUserId, selfChoice == nil, !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        UsTwoHaptics.medium()
        let key = "tot_r\(round)_\(uid.uuidString.lowercased())"
        if let updated = try? await GameLiveSyncHelper.patchState(env: env, session: s, updates: [key: code]) {
            session = updated
            if bothChosen {
                UsTwoHaptics.success()
                await recordScoreIfNeeded()
            }
        }
    }

    private func recordScoreIfNeeded() async {
        guard let s = session, let mine = selfChoice, let theirs = partnerChoice else { return }
        let scoredKey = "tot_scored_r\(round)"
        guard s.publicState[scoredKey] != "1" else { return }
        let nextTotal = totalCount + 1
        let nextMatch = matchCount + (mine == theirs ? 1 : 0)
        if let updated = try? await GameLiveSyncHelper.patchState(env: env, session: s, updates: [
            scoredKey: "1",
            "tot_total": "\(nextTotal)",
            "tot_match": "\(nextMatch)"
        ]) {
            session = updated
        }
    }

    private func advanceRound() async {
        guard let s = session else { return }
        let nextRound = max(round + 1, s.roundNumber + 1)
        round = nextRound
        UsTwoHaptics.light()
        if let updated = try? await GameLiveSyncHelper.patchState(env: env, session: s, roundNumber: nextRound) {
            session = updated
        }
    }

    private func resetAll() async {
        guard let cid = env.couple?.id else { return }
        if let fresh = try? await env.gateway.resetGameSession(coupleId: cid, gameType: "challenge_30") {
            session = fresh
            round = 1
            UsTwoHaptics.light()
            showLiveToast("Đã bắt đầu lại từ câu 1!")
        }
    }
}
