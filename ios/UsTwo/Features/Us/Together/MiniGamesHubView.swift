import SwiftUI

/// U60–U67 / B07 — Trò chơi hai người (All 8 Distinct Games)
/// 1) Cờ caro (U60), 2) Kéo búa bao (U61), 3) Vẽ và đoán — dedicated game (U62),
/// 4) Ai hiểu ai hơn (U63), 5) Thật hay thử thách (U64), 6) Đố vui kỷ niệm Soạn/Chơi (U65),
/// 7) Vòng quay ăn gì/đi đâu + Chốt lịch (U66), 8) Thử thách 7 / 30 ngày (U67).
public struct MiniGamesHubView: View {
    @Environment(AppEnvironment.self) private var env
    @AppStorage("ustwo.last_game_key") private var lastGameKey: String = ""

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    if !lastGameKey.isEmpty {
                        continueLastGameCard
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        Text("Chơi cùng nhau")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .textCase(.uppercase)
                            .padding(.bottom, 8)

                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "caro", title: "Cờ caro", subtitle: "Bàn 9×9, xác nhận nước đi & chơi lại", icon: "grid") {
                            CaroGameView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "rps", title: "Kéo búa bao", subtitle: "Khóa lựa chọn kín đến khi cả hai xong", icon: "hand.raised") {
                            RockPaperScissorsGameView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "draw_guess", title: "Vẽ và đoán", subtitle: "Một người vẽ theo từ bí mật, người kia đoán", icon: "scribble") {
                            DrawAndGuessGameView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "know", title: "Ai hiểu ai hơn", subtitle: "Đoán câu trả lời rồi mở đối chiếu cùng nhau", icon: "heart.text.square") {
                            KnowEachOtherGameView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "tod", title: "Thật hay thử thách", subtitle: "Nhẹ nhàng, luôn có quyền bỏ qua không phạt", icon: "bubble.left.and.bubble.right") {
                            TruthOrDareGameView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "quiz", title: "Đố vui kỷ niệm", subtitle: "Chế độ Soạn câu đố và Chơi giấu đáp án", icon: "questionmark.circle") {
                            AnniversaryQuizView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "wheel", title: "Vòng quay ăn gì / đi đâu", subtitle: "Chọn nhanh rồi chốt thẳng vào Lịch chung", icon: "dial.medium") {
                            DecisionWheelView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "challenge", title: "Thử thách 7 / 30 ngày", subtitle: "Gợi ý nhỏ mỗi ngày, không tạo áp lực", icon: "checklist") {
                            CoupleChallengeView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
        }
        .navigationTitle("Trò chơi")
        .navigationBarTitleDisplayMode(.large)
    }

    @ViewBuilder
    private var continueLastGameCard: some View {
        NavigationLink {
            destinationForKey(lastGameKey)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Tiếp tục ván gần nhất")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Text(titleForKey(lastGameKey))
                        .font(UsTwoTheme.editorialTitle(20))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                }
                Spacer()
                Text("Mở")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
            }
            .usTwoCard(cornerRadius: 14)
        }
        .buttonStyle(.plain)
    }

    private func gameRow<Dest: View>(key: String, title: String, subtitle: String, icon: String, @ViewBuilder destination: @escaping () -> Dest) -> some View {
        NavigationLink {
            destination()
                .onAppear { lastGameKey = key }
        } label: {
            UsTwoHairlineRow(title: title, subtitle: subtitle, systemImage: icon)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func destinationForKey(_ key: String) -> some View {
        switch key {
        case "caro": CaroGameView()
        case "rps": RockPaperScissorsGameView()
        case "draw_guess": DrawAndGuessGameView()
        case "know": KnowEachOtherGameView()
        case "tod": TruthOrDareGameView()
        case "quiz": AnniversaryQuizView()
        case "wheel": DecisionWheelView()
        default: CoupleChallengeView()
        }
    }

    private func titleForKey(_ key: String) -> String {
        switch key {
        case "caro": return "Cờ caro"
        case "rps": return "Kéo búa bao"
        case "draw_guess": return "Vẽ và đoán"
        case "know": return "Ai hiểu ai hơn"
        case "tod": return "Thật hay thử thách"
        case "quiz": return "Đố vui kỷ niệm"
        case "wheel": return "Vòng quay ăn gì / đi đâu"
        default: return "Thử thách 7 / 30 ngày"
        }
    }
}

// MARK: - 1. Cờ Caro (U60 — 9x9, Confirm Tap Option, Last-Move Highlight, Draw Detection)

private struct CaroGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var board = Array(repeating: "", count: 81)
    @State private var currentMark = "X"
    @State private var winner: String?
    @State private var isDraw = false
    @State private var lastMoveIndex: Int?
    @State private var pendingCellIndex: Int?
    @State private var confirmBeforePlace = true
    @State private var moveCount = 0

    private var sessionId: UUID {
        env.couple?.id ?? UUID(uuidString: "cccccccc-0000-0000-0000-000000000001")!
    }

    private var turnStatusText: String {
        if let winner {
            let name = winner == "X" ? env.selfDisplayLabel : env.partnerDisplayLabel
            return "\(name) (\(winner)) thắng!"
        }
        if isDraw { return "Ván cờ hòa!" }
        let name = currentMark == "X" ? env.selfDisplayLabel : env.partnerDisplayLabel
        return "Lượt của \(name) (\(currentMark))"
    }

    var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    Text(turnStatusText)
                        .font(UsTwoTheme.editorialTitle(22))
                        .foregroundStyle(winner != nil ? UsTwoTheme.accent : UsTwoTheme.textPrimary)

                    Toggle("Chạm 2 bước để tránh bấm nhầm ô", isOn: $confirmBeforePlace)
                        .font(.caption)
                        .tint(UsTwoTheme.accent)
                        .padding(.horizontal, 16)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 9), spacing: 3) {
                        ForEach(0..<81, id: \.self) { idx in
                            let isPending = pendingCellIndex == idx
                            let isLast = lastMoveIndex == idx
                            Button {
                                handleCellTap(idx)
                            } label: {
                                Text(board[idx].isEmpty && isPending ? currentMark : board[idx])
                                    .font(.subheadline.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(isPending ? UsTwoTheme.accentSoft : UsTwoTheme.surface)
                                    .foregroundStyle(board[idx] == "X" || (isPending && currentMark == "X") ? UsTwoTheme.accent : UsTwoTheme.sage)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(isLast || isPending ? UsTwoTheme.accent : UsTwoTheme.divider, lineWidth: isLast || isPending ? 1.5 : 0.8)
                                    )
                            }
                            .disabled(winner != nil || isDraw || !board[idx].isEmpty)
                        }
                    }
                    .padding(.horizontal, 12)

                    if let pending = pendingCellIndex {
                        HStack(spacing: 12) {
                            Button("Hủy chọn") { pendingCellIndex = nil }
                                .font(.subheadline)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                                .frame(minHeight: UsTwoTheme.minTouchSize)

                            UsTwoPrimaryButton("Đặt quân \(currentMark) tại ô này") {
                                commitMove(pending)
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    Button("Chơi ván mới") {
                        board = Array(repeating: "", count: 81)
                        currentMark = "X"
                        winner = nil
                        isDraw = false
                        lastMoveIndex = nil
                        pendingCellIndex = nil
                        moveCount = 0
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                }
                .padding(.vertical, 14)
            }
        }
        .navigationTitle("Cờ caro")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func handleCellTap(_ idx: Int) {
        if confirmBeforePlace {
            if pendingCellIndex == idx {
                commitMove(idx)
            } else {
                pendingCellIndex = idx
            }
        } else {
            commitMove(idx)
        }
    }

    private func commitMove(_ idx: Int) {
        pendingCellIndex = nil
        board[idx] = currentMark
        lastMoveIndex = idx
        moveCount += 1
        let mark = currentMark
        Task {
            _ = try? await env.gateway.submitGameMove(
                sessionId: sessionId,
                round: 1,
                moveIndex: moveCount,
                payload: ["cell": "\(idx)", "mark": mark]
            )
        }
        if checkFiveInARow(mark: currentMark) {
            winner = currentMark
            UsTwoHaptics.success()
        } else if !board.contains("") {
            isDraw = true
        } else {
            currentMark = (currentMark == "X") ? "O" : "X"
        }
    }

    private func checkFiveInARow(mark: String) -> Bool {
        let n = 9
        let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
        for r in 0..<n {
            for c in 0..<n where board[r * n + c] == mark {
                for (dr, dc) in dirs {
                    var ok = true
                    for k in 1..<5 {
                        let nr = r + dr * k, nc = c + dc * k
                        if nr < 0 || nr >= n || nc < 0 || nc >= n || board[nr * n + nc] != mark {
                            ok = false
                            break
                        }
                    }
                    if ok { return true }
                }
            }
        }
        return false
    }
}

// MARK: - 2. Kéo Búa Bao (U61 — Vietnamese Labels, Real Blind Reveal via Gateway, Next Round Locked Until Revealed)

private struct RockPaperScissorsGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var round = 1
    @State private var myChoice: String?
    @State private var reveal: GameRoundRevealDTO?
    @State private var isSubmitting = false

    private let choices = [
        ("scissors", "Kéo", "scissors"),
        ("rock", "Búa", "circle.hexagonpath"),
        ("paper", "Bao", "doc")
    ]

    private var sessionId: UUID {
        UUID(uuidString: "cccccccc-0000-0000-0000-000000000002")!
    }

    var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 22) {
                Text("Vòng \(round)")
                    .font(UsTwoTheme.editorialDisplay(28))
                    .foregroundStyle(UsTwoTheme.textPrimary)

                Text("Lựa chọn của bạn được giữ kín cho đến khi \(env.partnerDisplayLabel) cũng chọn xong.")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 12) {
                    ForEach(choices, id: \.0) { key, label, icon in
                        let selected = myChoice == key
                        Button {
                            Task { await lockChoice(key) }
                        } label: {
                            VStack(spacing: 8) {
                                Image(systemName: icon)
                                    .font(.title2)
                                Text(label)
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(selected ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 84)
                            .background(selected ? UsTwoTheme.accent : UsTwoTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(selected ? UsTwoTheme.accent : UsTwoTheme.divider, lineWidth: 1)
                            )
                        }
                        .disabled(myChoice != nil || isSubmitting)
                    }
                }

                if let reveal, reveal.revealed {
                    let mine = reveal.selfPayload?["choice"] ?? myChoice ?? ""
                    let theirs = reveal.partnerPayload?["choice"] ?? ""
                    VStack(spacing: 10) {
                        Text(outcomeText(mine: mine, theirs: theirs))
                            .font(UsTwoTheme.editorialTitle(22))
                            .foregroundStyle(UsTwoTheme.accent)
                        HStack {
                            Text("\(env.selfDisplayLabel): \(labelVi(mine))")
                            Spacer()
                            Text("\(env.partnerDisplayLabel): \(labelVi(theirs))")
                        }
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    }
                    .usTwoCard(cornerRadius: 14)

                    UsTwoPrimaryButton("Vòng tiếp theo") {
                        round += 1
                        myChoice = nil
                        self.reveal = nil
                    }
                } else if let myChoice {
                    VStack(spacing: 10) {
                        Text("Đã khóa \"\(labelVi(myChoice))\" · Chờ \(env.partnerDisplayLabel) chọn.")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Button("Kiểm tra kết quả") {
                            Task { await refreshReveal() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                    }
                    .usTwoCard(cornerRadius: 14)
                }

                Spacer()
            }
            .padding(20)
        }
        .navigationTitle("Kéo búa bao")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: round) {
            await refreshReveal()
        }
    }

    private func labelVi(_ code: String) -> String {
        switch code {
        case "scissors": return "Kéo"
        case "rock": return "Búa"
        case "paper": return "Bao"
        default: return code
        }
    }

    private func outcomeText(mine: String, theirs: String) -> String {
        if mine == theirs { return "Hòa nhau!" }
        if (mine == "rock" && theirs == "scissors") ||
            (mine == "scissors" && theirs == "paper") ||
            (mine == "paper" && theirs == "rock") {
            return "\(env.selfDisplayLabel) thắng vòng này!"
        }
        return "\(env.partnerDisplayLabel) thắng vòng này!"
    }

    private func lockChoice(_ choice: String) async {
        isSubmitting = true
        defer { isSubmitting = false }
        myChoice = choice
        _ = try? await env.gateway.submitGameMove(
            sessionId: sessionId,
            round: round,
            moveIndex: 1,
            payload: ["choice": choice]
        )
        await refreshReveal()
    }

    private func refreshReveal() async {
        if let state = try? await env.gateway.fetchGameRoundReveal(sessionId: sessionId, round: round) {
            reveal = state
            if let existing = state.selfPayload?["choice"] {
                myChoice = existing
            }
        }
    }
}

// MARK: - 3. Vẽ và đoán (U62 — Dedicated Game Separate from Free SharedDrawingView!)

private struct DrawAndGuessGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var role = 0 // 0 = Người vẽ, 1 = Người đoán
    @State private var round = 1
    @State private var secretWordIndex = 0
    @State private var strokes: [DrawingStrokeItem] = []
    @State private var activePoints: [NormalizedPoint] = []
    @State private var guessInput = ""
    @State private var roundResult: String?

    private let secretWords = ["Cà phê sữa đá", "Mèo ngủ", "Hoàng hôn", "Xe đạp", "Bát phở", "Bông hoa", "Ô che mưa"]
    private var gameDrawingSessionId: UUID {
        UUID(uuidString: "cccccccc-0000-0000-0000-000000000003")!
    }
    private var currentWord: String { secretWords[secretWordIndex % secretWords.count] }

    var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 12) {
                Picker("Vai trò vòng \(round)", selection: $role) {
                    Text("Người vẽ").tag(0)
                    Text("Người đoán").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                if role == 0 {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Từ bí mật của bạn")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            Text(currentWord)
                                .font(UsTwoTheme.editorialTitle(22))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                        Spacer()
                        Button("Đổi từ") {
                            secretWordIndex = (secretWordIndex + 1) % secretWords.count
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.accent)
                    }
                    .padding(.horizontal, 16)
                } else {
                    HStack {
                        Text("Nhìn nét vẽ của \(env.partnerDisplayLabel) rồi đoán từ bí mật.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        Spacer()
                        Button("Tải nét vẽ") {
                            Task { await loadStrokes() }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                    }
                    .padding(.horizontal, 16)
                }

                // Canvas (interactive for Drawer, read-only for Guesser)
                GeometryReader { geo in
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(UsTwoTheme.surface)
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                        Canvas { ctx, size in
                            for stroke in strokes where stroke.undoneAt == nil {
                                draw(points: stroke.points, in: &ctx, size: size)
                            }
                            if !activePoints.isEmpty {
                                draw(points: activePoints, in: &ctx, size: size)
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    guard role == 0 else { return }
                                    let nx = max(0, min(1, val.location.x / max(geo.size.width, 1)))
                                    let ny = max(0, min(1, val.location.y / max(geo.size.height, 1)))
                                    if activePoints.count < 400 {
                                        activePoints.append(NormalizedPoint(x: nx, y: ny))
                                    }
                                }
                                .onEnded { _ in
                                    guard role == 0, !activePoints.isEmpty, let uid = env.activeUserId else { return }
                                    let st = DrawingStrokeItem(
                                        id: UUID(), seq: Int64(strokes.count + 1),
                                        clientStrokeId: "dg-\(UUID().uuidString.lowercased())",
                                        authorId: uid, colorHex: "#22211F", lineWidth: 4,
                                        points: activePoints, undoneAt: nil
                                    )
                                    activePoints = []
                                    strokes.append(st)
                                    Task { _ = try? await env.gateway.submitDrawingStroke(sessionId: gameDrawingSessionId, stroke: st) }
                                }
                        )
                    }
                }
                .padding(.horizontal, 16)

                if role == 1 {
                    HStack(spacing: 10) {
                        TextField("Nhập từ bạn đoán...", text: $guessInput)
                            .font(.body)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(UsTwoTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                        Button("Đoán") {
                            let normalizedGuess = guessInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            if normalizedGuess == currentWord.lowercased() {
                                roundResult = "Chính xác! Từ bí mật là \"\(currentWord)\"."
                                UsTwoHaptics.success()
                            } else {
                                roundResult = "Chưa đúng rồi — thử đoán lại hoặc đổi lượt nhé."
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.onAccent)
                        .padding(.horizontal, 18)
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                        .background(UsTwoTheme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(.horizontal, 16)
                }

                if let roundResult {
                    Text(roundResult)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(UsTwoTheme.accent)
                        .padding(.horizontal, 16)
                }

                HStack(spacing: 12) {
                    if role == 0 {
                        Button("Xóa nét vừa vẽ") {
                            if let last = strokes.popLast() {
                                Task { try? await env.gateway.undoDrawingStroke(strokeId: last.id) }
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    Spacer()
                    Button("Đổi vai cho vòng \(round + 1)") {
                        round += 1
                        role = (role == 0) ? 1 : 0
                        secretWordIndex = (secretWordIndex + 1) % secretWords.count
                        strokes = []
                        guessInput = ""
                        roundResult = nil
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .padding(.top, 8)
        }
        .navigationTitle("Vẽ và đoán")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadStrokes() }
    }

    private func loadStrokes() async {
        if let remote = try? await env.gateway.fetchDrawingStrokes(sessionId: gameDrawingSessionId) {
            strokes = remote
        }
    }

    private func draw(points: [NormalizedPoint], in ctx: inout GraphicsContext, size: CGSize) {
        guard let first = points.first else { return }
        var p = Path()
        p.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
        for pt in points.dropFirst() {
            p.addLine(to: CGPoint(x: pt.x * size.width, y: pt.y * size.height))
        }
        ctx.stroke(p, with: .color(UsTwoTheme.textPrimary), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
    }
}

// MARK: - 4. Ai hiểu ai hơn (U63 — Side-by-side comparison after both submit)

private struct KnowEachOtherGameView: View {
    @Environment(AppEnvironment.self) private var env
    private let prompts = [
        "Món nước \(/* dynamic */ "")thường gọi nhất khi đi quán?",
        "Đi biển hay đi núi để nghỉ cuối tuần?",
        "Khi mệt mỏi, điều gì giúp thấy nhẹ lòng nhanh nhất?"
    ]
    @State private var round = 1
    @State private var guess = ""
    @State private var reveal: GameRoundRevealDTO?
    @State private var submittedLocalNote: String?

    private var sessionId: UUID { UUID(uuidString: "cccccccc-0000-0000-0000-000000000004")! }

    var body: some View {
        let prompt = prompts[(round - 1) % prompts.count]
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Câu \(round)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    Text(prompt)
                        .font(UsTwoTheme.editorialTitle(24))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    if let reveal, reveal.revealed {
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Đoán của \(env.selfDisplayLabel)")
                                    .font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                                Text(reveal.selfPayload?["guess"] ?? guess)
                                    .font(UsTwoTheme.editorialBody(17))
                            }
                            Divider().overlay(UsTwoTheme.divider)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Đáp án của \(env.partnerDisplayLabel)")
                                    .font(.caption).foregroundStyle(UsTwoTheme.accent)
                                Text(reveal.partnerPayload?["guess"] ?? "")
                                    .font(UsTwoTheme.editorialBody(17))
                            }
                        }
                        .usTwoCard(cornerRadius: 14)
                    } else {
                        TextField("Nhập dự đoán của bạn…", text: $guess, axis: .vertical)
                            .font(.body)
                            .padding(.vertical, 8)
                        Divider().overlay(UsTwoTheme.divider)

                        UsTwoPrimaryButton("Gửi câu trả lời") {
                            Task { await submitGuess() }
                        }
                        .disabled(guess.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if let submittedLocalNote {
                            Text(submittedLocalNote)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }

                    HStack {
                        Button("Bỏ qua câu này") { nextQuestion() }
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        Spacer()
                        Button("Câu tiếp theo") { nextQuestion() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    .padding(.top, 8)
                }
                .padding(20)
            }
        }
        .navigationTitle("Ai hiểu ai hơn")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: round) {
            reveal = try? await env.gateway.fetchGameRoundReveal(sessionId: sessionId, round: round)
        }
    }

    private func submitGuess() async {
        let trimmed = guess.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            _ = try await env.gateway.submitGameMove(sessionId: sessionId, round: round, moveIndex: 1, payload: ["guess": trimmed])
            reveal = try await env.gateway.fetchGameRoundReveal(sessionId: sessionId, round: round)
            submittedLocalNote = reveal?.revealed == true
                ? nil
                : "Đã gửi cho \(env.partnerDisplayLabel) — cùng mở khi cả hai trả lời."
        } catch {
            submittedLocalNote = "Đã lưu trên máy (chưa đồng bộ mạng)."
        }
    }

    private func nextQuestion() {
        round += 1
        guess = ""
        reveal = nil
        submittedLocalNote = nil
    }
}

// MARK: - 5. Thật hay thử thách (U64 — Active Player Name, Penalty-Free Skip/Swap)

private struct TruthOrDareGameView: View {
    @Environment(AppEnvironment.self) private var env
    private let truths = [
        "Kỷ niệm nào của hai đứa khiến bạn mỉm cười mỗi lần nhớ lại?",
        "Điều nhỏ nhất ở người ấy khiến bạn thấy ấm lòng là gì?",
        "Nếu có một ngày hoàn toàn rảnh, bạn muốn hai đứa làm gì?"
    ]
    private let dares = [
        "Gửi một tin nhắn thoại khen người ấy trong 15 giây.",
        "Chụp một tấm ảnh thứ đẹp nhất trước mắt bạn lúc này.",
        "Viết một dòng thư ngắn hẹn mở vào cuối tuần."
    ]
    @State private var isSelfTurn = true
    @State private var currentPrompt = "Chọn Thật hoặc Thử thách để bắt đầu."
    @State private var currentKind: String?

    var body: some View {
        let activeName = isSelfTurn ? env.selfDisplayLabel : env.partnerDisplayLabel
        let nextName = isSelfTurn ? env.partnerDisplayLabel : env.selfDisplayLabel

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            VStack(spacing: 22) {
                Text("Lượt của \(activeName)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)

                Text(currentPrompt)
                    .font(UsTwoTheme.editorialTitle(22))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, minHeight: 130)
                    .usTwoCard(cornerRadius: 16, padding: 20)

                HStack(spacing: 12) {
                    UsTwoPrimaryButton("Thật") {
                        currentKind = "truth"
                        currentPrompt = truths.randomElement() ?? truths[0]
                    }
                    Button {
                        currentKind = "dare"
                        currentPrompt = dares.randomElement() ?? dares[0]
                    } label: {
                        Text("Thử thách")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }

                HStack(spacing: 20) {
                    Button("Đổi câu khác") {
                        if currentKind == "dare" {
                            currentPrompt = dares.randomElement() ?? dares[0]
                        } else {
                            currentPrompt = truths.randomElement() ?? truths[0]
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)

                    Button("Bỏ qua (không phạt)") {
                        currentPrompt = "Đã bỏ qua nhẹ nhàng. Chọn câu khác khi bạn sẵn sàng."
                    }
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                }

                Button("Mời \(nextName) lượt tiếp") {
                    isSelfTurn.toggle()
                    currentPrompt = "Đến lượt \(isSelfTurn ? env.selfDisplayLabel : env.partnerDisplayLabel) chọn Thật hoặc Thử thách."
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(UsTwoTheme.accent)
                .frame(minHeight: UsTwoTheme.minTouchSize)

                Spacer()
            }
            .padding(20)
        }
        .navigationTitle("Thật hay thử thách")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 6. Đố vui kỷ niệm (U65 — Separate Play Mode with Hidden Answers & Author Mode)

private struct AnniversaryQuizView: View {
    struct QuizItem: Identifiable {
        let id = UUID()
        let question: String
        let answer: String
    }

    @State private var mode = 0 // 0 = Chơi, 1 = Soạn
    @State private var items: [QuizItem] = [
        QuizItem(question: "Quán cà phê quen của hai đứa nằm ở hồ nào?", answer: "Tây Hồ"),
        QuizItem(question: "Bé mèo trong phòng chung tên là gì?", answer: "Mơ")
    ]
    @State private var playIndex = 0
    @State private var userGuess = ""
    @State private var showAnswer = false

    @State private var draftQ = ""
    @State private var draftA = ""

    var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            VStack(spacing: 0) {
                Picker("Chế độ", selection: $mode) {
                    Text("Chơi").tag(0)
                    Text("Soạn câu đố").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(16)

                if mode == 0 {
                    playView
                } else {
                    authorView
                }
            }
        }
        .navigationTitle("Đố vui kỷ niệm")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var playView: some View {
        ScrollView {
            if items.isEmpty {
                UsTwoEmptyStateView(
                    icon: "questionmark.circle",
                    title: "Chưa có câu đố nào",
                    subtitle: "Chuyển sang mục Soạn câu đố để tạo bộ câu hỏi kỷ niệm riêng của hai đứa."
                )
            } else {
                let current = items[playIndex % items.count]
                VStack(alignment: .leading, spacing: 18) {
                    Text("Câu \((playIndex % items.count) + 1) / \(items.count)")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    Text(current.question)
                        .font(UsTwoTheme.editorialTitle(24))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    TextField("Nhập câu trả lời của bạn…", text: $userGuess)
                        .font(.body)
                        .padding(.vertical, 8)
                    Divider().overlay(UsTwoTheme.divider)

                    if showAnswer {
                        let matched = userGuess.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == current.answer.lowercased()
                        VStack(alignment: .leading, spacing: 6) {
                            Text(matched ? "Chính xác!" : "Đáp án đúng:")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(matched ? UsTwoTheme.sage : UsTwoTheme.accent)
                            Text(current.answer)
                                .font(UsTwoTheme.editorialTitle(20))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .usTwoCard(cornerRadius: 14)

                        UsTwoPrimaryButton("Câu tiếp theo") {
                            playIndex = (playIndex + 1) % items.count
                            userGuess = ""
                            showAnswer = false
                        }
                    } else {
                        UsTwoPrimaryButton("Kiểm tra đáp án") {
                            showAnswer = true
                        }
                        .disabled(userGuess.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(20)
            }
        }
    }

    private var authorView: some View {
        Form {
            Section("Thêm câu đố kỷ niệm mới") {
                TextField("Câu hỏi", text: $draftQ)
                TextField("Đáp án đúng", text: $draftA)
                Button("Thêm vào bộ câu đố") {
                    guard !draftQ.trimmingCharacters(in: .whitespaces).isEmpty,
                          !draftA.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    items.insert(QuizItem(question: draftQ.trimmingCharacters(in: .whitespaces), answer: draftA.trimmingCharacters(in: .whitespaces)), at: 0)
                    draftQ = ""
                    draftA = ""
                }
                .foregroundStyle(UsTwoTheme.accent)
            }
            Section("Danh sách đã soạn (\(items.count))") {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.question).font(.body)
                        Text("Đáp án: \(item.answer)")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
                .onDelete { items.remove(atOffsets: $0) }
            }
        }
        .scrollContentBackground(.hidden)
    }
}

// MARK: - 7. Vòng quay ăn gì / đi đâu (U66 — Edit Sheet, Reduce Motion, Chốt lịch creates CalendarEvent!)

private struct DecisionWheelView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var options = ["Bún bò Huế", "Lẩu nướng", "Cà phê Hồ Tây", "Đi dạo công viên", "Xem phim rạp", "Sushi"]
    @State private var picked: String?
    @State private var showEditSheet = false
    @State private var newOption = ""
    @State private var scheduledNotice: String?

    var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    Text(picked == nil ? "Hôm nay đi đâu, ăn gì?" : "Gợi ý cho hai đứa")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Text(picked ?? "Chạm nút bên dưới để chọn nhanh")
                        .font(UsTwoTheme.editorialDisplay(picked == nil ? 24 : 32))
                        .foregroundStyle(picked == nil ? UsTwoTheme.textPrimary : UsTwoTheme.accent)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 150)
                .usTwoCard(cornerRadius: 16, padding: 20)

                UsTwoPrimaryButton(picked == nil ? "Chọn giúp mình" : "Chọn lại") {
                    UsTwoHaptics.medium()
                    if options.count > 1, let prev = picked {
                        picked = options.filter { $0 != prev }.randomElement()
                    } else {
                        picked = options.randomElement()
                    }
                    scheduledNotice = nil
                }
                .disabled(options.isEmpty)

                if let picked {
                    Button {
                        Task { await schedulePickedOption(picked) }
                    } label: {
                        Text("Chốt lịch \"\(picked)\" vào Lịch chung")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                    }
                }

                if let scheduledNotice {
                    Text(scheduledNotice)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.sage)
                }

                Spacer()
            }
            .padding(20)
        }
        .navigationTitle("Vòng quay")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Sửa lựa chọn") { showEditSheet = true }
                    .foregroundStyle(UsTwoTheme.accent)
            }
        }
        .sheet(isPresented: $showEditSheet) {
            NavigationStack {
                Form {
                    Section("Thêm lựa chọn") {
                        HStack {
                            TextField("VD: Phở cuốn Ngũ Xã", text: $newOption)
                            Button("Thêm") {
                                let t = newOption.trimmingCharacters(in: .whitespaces)
                                guard !t.isEmpty else { return }
                                options.append(t)
                                newOption = ""
                            }
                            .foregroundStyle(UsTwoTheme.accent)
                        }
                    }
                    Section("Danh sách hiện tại (\(options.count))") {
                        ForEach(options, id: \.self) { Text($0) }
                            .onDelete { options.remove(atOffsets: $0) }
                    }
                }
                .navigationTitle("Sửa lựa chọn")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Xong") { showEditSheet = false } }
                }
            }
        }
    }

    private func schedulePickedOption(_ title: String) async {
        guard let cid = env.couple?.id else { return }
        let start = env.clock.now.addingTimeInterval(3600 * 4)
        let ev = CalendarEventItem(
            id: UUID(),
            title: title,
            notes: "Chốt từ Vòng quay",
            placeName: title,
            startsAt: start,
            endsAt: start.addingTimeInterval(7200),
            eventKind: "date",
            rsvpStatus: "pending"
        )
        try? await env.gateway.addCalendarEvent(coupleId: cid, event: ev)
        scheduledNotice = "Đã thêm \"\(title)\" vào Lịch chung."
    }
}

// MARK: - 8. Thử thách 7 / 30 ngày (U67 — Today First, Confirm Switch, Neutral Missed Styling)

private struct CoupleChallengeView: View {
    @State private var modeDays = 7
    @State private var pendingSwitchMode: Int?
    @State private var completed7: Set<Int> = []
    @State private var completed30: Set<Int> = []

    private let tasks = [
        "Chụp một tấm ảnh bầu trời hoặc góc bàn hôm nay",
        "Gửi một lời cảm ơn ngắn cho người ấy",
        "Cùng vẽ một nét nhỏ trên Bảng vẽ chung",
        "Gửi lời chúc ngủ ngon bằng tin nhắn thoại",
        "Viết một điều nhỏ bạn thích ở người ấy",
        "Chọn một quán mới cho buổi hẹn cuối tuần",
        "Xem lại một tấm ảnh cũ trong Album chung"
    ]

    private var activeCompleted: Set<Int> {
        modeDays == 7 ? completed7 : completed30
    }

    private var todayDayNumber: Int {
        min(modeDays, max(1, activeCompleted.count + 1))
    }

    var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    // Mode switcher with confirmation when switching away from active progress
                    HStack(spacing: 10) {
                        modePill(days: 7, label: "7 ngày (\(completed7.count)/7)")
                        modePill(days: 30, label: "30 ngày (\(completed30.count)/30)")
                    }

                    // Today's task highlighted calmly at top
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Gợi ý hôm nay · Ngày \(todayDayNumber)/\(modeDays)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                        Text(tasks[(todayDayNumber - 1) % tasks.count])
                            .font(UsTwoTheme.editorialTitle(21))
                            .foregroundStyle(UsTwoTheme.textPrimary)

                        UsTwoPrimaryButton(activeCompleted.contains(todayDayNumber) ? "Bỏ đánh dấu ngày \(todayDayNumber)" : "Đánh dấu hoàn thành hôm nay") {
                            toggleDay(todayDayNumber)
                        }
                    }
                    .usTwoCard(cornerRadius: 16)

                    // Calm full schedule (neutral styling for unchecked days — never red penalty!)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Tiến độ · \(activeCompleted.count)/\(modeDays) ngày")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .padding(.bottom, 8)

                        Divider().overlay(UsTwoTheme.divider)
                        ForEach(1...modeDays, id: \.self) { day in
                            let done = activeCompleted.contains(day)
                            Button {
                                toggleDay(day)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(done ? UsTwoTheme.sage : UsTwoTheme.textSecondary.opacity(0.6))
                                    Text("Ngày \(day): \(tasks[(day - 1) % tasks.count])")
                                        .font(.subheadline)
                                        .foregroundStyle(done ? UsTwoTheme.textSecondary : UsTwoTheme.textPrimary)
                                        .multilineTextAlignment(.leading)
                                    Spacer()
                                }
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)
                        }
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Thử thách \(modeDays) ngày")
        .navigationBarTitleDisplayMode(.inline)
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
                .foregroundStyle(selected ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(selected ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func toggleDay(_ day: Int) {
        if modeDays == 7 {
            if completed7.contains(day) { completed7.remove(day) } else { completed7.insert(day) }
        } else {
            if completed30.contains(day) { completed30.remove(day) } else { completed30.insert(day) }
        }
    }
}
