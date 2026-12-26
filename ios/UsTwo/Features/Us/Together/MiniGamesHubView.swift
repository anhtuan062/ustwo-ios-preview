import SwiftUI

/// U60–U67 / V9 — Trò chơi hai người (All 8 Games Synced 2-Player via Supabase)
/// 1) Cờ caro (strict 2-player turn lock + server cell guard),
/// 2) Kéo búa bao (real server session + blind simultaneous reveal),
/// 3) Vẽ và đoán (strict Drawer vs Guesser roles + live stroke sync),
/// 4) Ai hiểu ai hơn (blind reveal synced between both phones),
/// 5) Thật hay thử thách (turn-enforced synced prompt),
/// 6) Đố vui kỷ niệm (shared authored quiz synced between both phones),
/// 7) Vòng quay ăn gì / đi đâu (shared options + Chốt lịch chung),
/// 8) Thử thách 7 / 30 ngày (synced couple progress).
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
                        gameRow(key: "caro", title: "Cờ caro (XO)", subtitle: "Bàn 9×9 · Mỗi người giữ đúng lượt X / O", icon: "grid") {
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
                        gameRow(key: "tod", title: "Thật hay thử thách", subtitle: "Theo lượt 2 người, luôn có quyền bỏ qua", icon: "bubble.left.and.bubble.right") {
                            TruthOrDareGameView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "quiz", title: "Đố vui kỷ niệm", subtitle: "Soạn câu đố đồng bộ cho người ấy đoán", icon: "questionmark.circle") {
                            AnniversaryQuizView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "wheel", title: "Vòng quay ăn gì / đi đâu", subtitle: "Chọn nhanh rồi chốt thẳng vào Lịch chung", icon: "dial.medium") {
                            DecisionWheelView()
                        }
                        Divider().overlay(UsTwoTheme.divider)
                        gameRow(key: "challenge", title: "Thử thách 7 / 30 ngày", subtitle: "Lưu tiến độ chung mỗi ngày, không áp lực", icon: "checklist") {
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
        case "caro": return "Cờ caro (XO)"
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

// MARK: - 1. Cờ Caro (XO) — Strict 2-Player Turn Enforcement & Live Server Sync

private struct CaroGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var moves: [GameMoveRecord] = []
    @State private var pendingCellIndex: Int?
    @State private var confirmBeforePlace = true
    @State private var isLoading = true
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private var board: [String] {
        var grid = Array(repeating: "", count: 81)
        let xPlayerId = session?.createdBy ?? env.activeUserId
        for m in moves {
            guard let cellStr = m.payload["cell"], let idx = Int(cellStr), idx >= 0 && idx < 81 else { continue }
            let mark = m.payload["mark"] ?? (m.playerId == xPlayerId ? "X" : "O")
            grid[idx] = mark
        }
        return grid
    }

    private var lastMoveIndex: Int? {
        moves.last.flatMap { $0.payload["cell"].flatMap(Int.init) }
    }

    private var myMark: String {
        let xPlayerId = session?.createdBy ?? env.activeUserId
        return (xPlayerId == env.activeUserId) ? "X" : "O"
    }

    private var partnerMark: String {
        myMark == "X" ? "O" : "X"
    }

    private var winnerMark: String? {
        let current = board
        if checkFiveInARow(board: current, mark: "X") { return "X" }
        if checkFiveInARow(board: current, mark: "O") { return "O" }
        return nil
    }

    private var isDraw: Bool {
        winnerMark == nil && !board.contains("")
    }

    private var isMyTurn: Bool {
        guard let session, let uid = env.activeUserId else { return false }
        guard winnerMark == nil && !isDraw else { return false }
        // If no turn recorded yet, creator goes first; otherwise strictly match currentTurnUserId!
        let activeTurnId = session.currentTurnUserId ?? session.createdBy
        return activeTurnId == uid
    }

    private var turnStatusText: String {
        if let w = winnerMark {
            let winnerName = (w == myMark) ? env.selfDisplayLabel : env.partnerDisplayLabel
            return "\(winnerName) (\(w)) thắng!"
        }
        if isDraw { return "Ván cờ hòa!" }
        if isLoading && session == nil { return "Đang tải bàn cờ..." }
        if isMyTurn {
            return "Lượt của bạn (\(myMark))"
        }
        return "Đang chờ \(env.partnerDisplayLabel) (\(partnerMark))..."
    }

    var body: some View {
        let grid = board
        let lastIdx = lastMoveIndex
        let myTurn = isMyTurn

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 14) {
                    // Role assignment pill (clearly shows who is X and who is O)
                    HStack(spacing: 12) {
                        rolePill(name: env.selfDisplayLabel, mark: myMark, active: myTurn)
                        Text("vs")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        rolePill(name: env.partnerDisplayLabel, mark: partnerMark, active: !myTurn && winnerMark == nil && !isDraw)
                    }

                    Text(turnStatusText)
                        .font(UsTwoTheme.editorialTitle(22))
                        .foregroundStyle(winnerMark != nil || myTurn ? UsTwoTheme.accent : UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .padding(.horizontal, 16)
                    }

                    Toggle("Chạm 2 bước để tránh bấm nhầm ô", isOn: $confirmBeforePlace)
                        .font(.caption)
                        .tint(UsTwoTheme.accent)
                        .padding(.horizontal, 16)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 9), spacing: 3) {
                        ForEach(0..<81, id: \.self) { idx in
                            let isPending = pendingCellIndex == idx
                            let isLast = lastIdx == idx
                            let cellVal = grid[idx]
                            let displayMark = cellVal.isEmpty && isPending ? myMark : cellVal

                            Button {
                                handleCellTap(idx)
                            } label: {
                                Text(displayMark)
                                    .font(.subheadline.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(isPending ? UsTwoTheme.accentSoft : UsTwoTheme.surface)
                                    .foregroundStyle(displayMark == "X" ? UsTwoTheme.accent : UsTwoTheme.sage)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(isLast || isPending ? UsTwoTheme.accent : UsTwoTheme.divider, lineWidth: isLast || isPending ? 1.6 : 0.8)
                                    )
                            }
                            .disabled(!myTurn || isSubmitting || !cellVal.isEmpty)
                        }
                    }
                    .padding(.horizontal, 12)
                    .opacity(myTurn || winnerMark != nil || isDraw ? 1.0 : 0.78)

                    if let pending = pendingCellIndex, myTurn {
                        HStack(spacing: 12) {
                            Button("Hủy chọn") { pendingCellIndex = nil }
                                .font(.subheadline)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                                .frame(minHeight: UsTwoTheme.minTouchSize)

                            UsTwoPrimaryButton("Đặt quân \(myMark) tại ô này", isLoading: isSubmitting) {
                                Task { await commitMove(pending) }
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    HStack(spacing: 20) {
                        Button {
                            Task { await syncFromServer() }
                        } label: {
                            Label("Làm mới", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        .frame(minHeight: UsTwoTheme.minTouchSize)

                        Button("Chơi ván mới") {
                            Task { await resetBoard() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                    }
                }
                .padding(.vertical, 14)
            }
        }
        .navigationTitle("Cờ caro (XO)")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await syncFromServer()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(2500))
                if !Task.isCancelled && !isSubmitting {
                    await syncFromServer()
                }
            }
        }
    }

    private func rolePill(name: String, mark: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            Text(mark)
                .font(.caption.weight(.bold))
                .foregroundStyle(mark == "X" ? UsTwoTheme.accent : UsTwoTheme.sage)
            Text(name)
                .font(.caption.weight(active ? .semibold : .regular))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(active ? UsTwoTheme.accentSoft : UsTwoTheme.surface)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(active ? UsTwoTheme.accent : UsTwoTheme.divider, lineWidth: active ? 1.2 : 0.8))
    }

    private func handleCellTap(_ idx: Int) {
        guard isMyTurn, board[idx].isEmpty else { return }
        if confirmBeforePlace {
            if pendingCellIndex == idx {
                Task { await commitMove(idx) }
            } else {
                UsTwoHaptics.light()
                pendingCellIndex = idx
            }
        } else {
            Task { await commitMove(idx) }
        }
    }

    private func syncFromServer() async {
        guard let coupleId = env.couple?.id else { return }
        do {
            let active = try await env.gateway.getOrCreateGameSession(coupleId: coupleId, gameType: "caro")
            let remoteMoves = try await env.gateway.fetchGameMoves(sessionId: active.id, round: 1)
            session = active
            moves = remoteMoves
            if let p = pendingCellIndex, !board[p].isEmpty || !isMyTurn {
                pendingCellIndex = nil
            }
            errorMessage = nil
        } catch {
            if session == nil {
                errorMessage = "Chưa tải được ván cờ: \(error.localizedDescription)"
            }
        }
        isLoading = false
    }

    private func commitMove(_ idx: Int) async {
        guard let activeSession = session, isMyTurn, board[idx].isEmpty else { return }
        isSubmitting = true
        pendingCellIndex = nil
        errorMessage = nil
        defer { isSubmitting = false }

        let nextMoveIndex = (moves.map(\.moveIndex).max() ?? 0) + 1
        do {
            _ = try await env.gateway.submitGameMove(
                sessionId: activeSession.id,
                round: 1,
                moveIndex: nextMoveIndex,
                payload: ["cell": "\(idx)", "mark": myMark]
            )
            UsTwoHaptics.light()
            await syncFromServer()
            if winnerMark != nil {
                UsTwoHaptics.success()
            }
        } catch {
            errorMessage = "Chưa đi được nước này: \(error.localizedDescription)"
            await syncFromServer()
        }
    }

    private func resetBoard() async {
        guard let coupleId = env.couple?.id else { return }
        isSubmitting = true
        pendingCellIndex = nil
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            let fresh = try await env.gateway.resetGameSession(coupleId: coupleId, gameType: "caro")
            session = fresh
            moves = []
            UsTwoHaptics.light()
        } catch {
            errorMessage = "Chưa tạo được ván mới: \(error.localizedDescription)"
        }
    }

    private func checkFiveInARow(board: [String], mark: String) -> Bool {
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

// MARK: - 2. Kéo Búa Bao — Real Server Session & Blind Reveal

private struct RockPaperScissorsGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var round = 1
    @State private var myChoice: String?
    @State private var reveal: GameRoundRevealDTO?
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private let choices = [
        ("scissors", "Kéo", "scissors"),
        ("rock", "Búa", "circle.hexagonpath"),
        ("paper", "Bao", "doc")
    ]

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

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                }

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
                        .disabled(myChoice != nil || isSubmitting || session == nil)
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
                        Text("Đã khóa \"\(labelVi(myChoice))\" · Đang chờ \(env.partnerDisplayLabel) chọn...")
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
        .task {
            await loadSessionAndRound()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(2500))
                if !Task.isCancelled && reveal?.revealed != true {
                    await refreshReveal()
                }
            }
        }
        .onChange(of: round) { _, _ in
            Task { await refreshReveal() }
        }
    }

    private func loadSessionAndRound() async {
        guard let cid = env.couple?.id else { return }
        do {
            let s = try await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "rps")
            session = s
            round = max(1, s.roundNumber)
            await refreshReveal()
        } catch {
            errorMessage = "Chưa kết nối được ván chơi: \(error.localizedDescription)"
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
        guard let s = session else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        myChoice = choice
        do {
            _ = try await env.gateway.submitGameMove(
                sessionId: s.id,
                round: round,
                moveIndex: 1,
                payload: ["choice": choice]
            )
            UsTwoHaptics.light()
            await refreshReveal()
        } catch {
            myChoice = nil
            errorMessage = "Chưa gửi được lựa chọn: \(error.localizedDescription)"
        }
    }

    private func refreshReveal() async {
        guard let s = session else { return }
        if let state = try? await env.gateway.fetchGameRoundReveal(sessionId: s.id, round: round) {
            reveal = state
            if let existing = state.selfPayload?["choice"] {
                myChoice = existing
            }
        }
    }
}

// MARK: - 3. Vẽ và đoán (Strict Drawer vs Guesser Role Synced via Server!)

private struct DrawAndGuessGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var strokeMoves: [GameMoveRecord] = []
    @State private var activePoints: [NormalizedPoint] = []
    @State private var guessInput = ""
    @State private var roundResult: String?
    @State private var isUpdating = false

    private let secretWords = ["Cà phê sữa đá", "Mèo ngủ", "Hoàng hôn", "Xe đạp", "Bát phở", "Bông hoa", "Ô che mưa", "Bánh mì", "Biển xanh"]

    private var currentRound: Int { session?.roundNumber ?? 1 }

    private var isDrawer: Bool {
        guard let session, let uid = env.activeUserId else { return true }
        let drawerId = session.currentTurnUserId ?? session.createdBy
        return drawerId == uid
    }

    private var currentWord: String {
        let saved = session?.publicState["word"] ?? ""
        return saved.isEmpty ? secretWords[(currentRound - 1) % secretWords.count] : saved
    }

    private var isSolved: Bool {
        session?.publicState["solved"] == "true"
    }

    private var decodedStrokes: [[NormalizedPoint]] {
        strokeMoves.compactMap { rec in
            guard let raw = rec.payload["pts"] else { return nil }
            let pts = raw.split(separator: ";").compactMap { pair -> NormalizedPoint? in
                let xy = pair.split(separator: ",")
                guard xy.count == 2, let x = Double(xy[0]), let y = Double(xy[1]) else { return nil }
                return NormalizedPoint(x: x, y: y)
            }
            return pts.isEmpty ? nil : pts
        }
    }

    var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 12) {
                // Role banner (strictly separated: Drawer sees word, Guesser NEVER sees word until solved!)
                HStack {
                    if isDrawer {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Vòng \(currentRound) · Bạn là Người vẽ")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            Text("Từ bí mật: \(currentWord)")
                                .font(UsTwoTheme.editorialTitle(20))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                        Spacer()
                        if strokeMoves.isEmpty && !isSolved {
                            Button("Đổi từ") {
                                Task { await pickAnotherWord() }
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.accent)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Vòng \(currentRound) · Bạn là Người đoán")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                            Text(isSolved ? "Đã đoán đúng: \(currentWord)" : "Nhìn nét vẽ của \(env.partnerDisplayLabel) rồi đoán từ bí mật")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        Spacer()
                        Button {
                            Task { await syncFromServer() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.subheadline)
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                    }
                }
                .padding(.horizontal, 16)

                // Shared Canvas (Drawer draws; Guesser watches live!)
                GeometryReader { geo in
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(UsTwoTheme.surface)
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                        Canvas { ctx, size in
                            for pts in decodedStrokes {
                                draw(points: pts, in: &ctx, size: size)
                            }
                            if !activePoints.isEmpty {
                                draw(points: activePoints, in: &ctx, size: size)
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    guard isDrawer && !isSolved else { return }
                                    let nx = max(0, min(1, val.location.x / max(geo.size.width, 1)))
                                    let ny = max(0, min(1, val.location.y / max(geo.size.height, 1)))
                                    if activePoints.count < 160 {
                                        activePoints.append(NormalizedPoint(x: nx, y: ny))
                                    }
                                }
                                .onEnded { _ in
                                    guard isDrawer && !isSolved && !activePoints.isEmpty else { return }
                                    let captured = activePoints
                                    activePoints = []
                                    Task { await saveStroke(captured) }
                                }
                        )
                    }
                }
                .padding(.horizontal, 16)

                if !isDrawer && !isSolved {
                    HStack(spacing: 10) {
                        TextField("Nhập từ bạn đoán...", text: $guessInput)
                            .font(.body)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(UsTwoTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                        Button("Đoán") {
                            Task { await checkGuess() }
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
                } else if isSolved {
                    Text("Chính xác! Từ bí mật là \"\(currentWord)\". Đổi vai để chơi vòng mới nhé!")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.sage)
                        .padding(.horizontal, 16)
                }

                HStack(spacing: 12) {
                    Spacer()
                    Button("Đổi vai cho vòng \(currentRound + 1)") {
                        Task { await swapRolesForNextRound() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .disabled(isUpdating)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .padding(.top, 8)
        }
        .navigationTitle("Vẽ và đoán")
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Xong")
        .task {
            await syncFromServer()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(2000))
                if !Task.isCancelled && activePoints.isEmpty {
                    await syncFromServer()
                }
            }
        }
    }

    private func syncFromServer() async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "draw_guess") {
            session = s
            if (s.publicState["word"] ?? "").isEmpty {
                let word = secretWords[(s.roundNumber - 1) % secretWords.count]
                if let updated = try? await env.gateway.updateGameState(
                    sessionId: s.id,
                    publicState: ["word": word, "solved": "false"],
                    nextTurnUserId: nil,
                    roundNumber: nil,
                    winnerUserId: nil,
                    status: nil
                ) {
                    session = updated
                }
            }
            if let moves = try? await env.gateway.fetchGameMoves(sessionId: s.id, round: s.roundNumber) {
                strokeMoves = moves
            }
        }
    }

    private func pickAnotherWord() async {
        guard let s = session else { return }
        let idx = (secretWords.firstIndex(of: currentWord) ?? 0) + 1
        let nextWord = secretWords[idx % secretWords.count]
        if let updated = try? await env.gateway.updateGameState(
            sessionId: s.id,
            publicState: ["word": nextWord, "solved": "false"],
            nextTurnUserId: nil,
            roundNumber: nil,
            winnerUserId: nil,
            status: nil
        ) {
            session = updated
        }
    }

    private func saveStroke(_ pts: [NormalizedPoint]) async {
        guard let s = session else { return }
        let encoded = pts.map { String(format: "%.3f,%.3f", $0.x, $0.y) }.joined(separator: ";")
        let nextIdx = (strokeMoves.map(\.moveIndex).max() ?? 0) + 1
        _ = try? await env.gateway.submitGameMove(
            sessionId: s.id,
            round: s.roundNumber,
            moveIndex: nextIdx,
            payload: ["pts": encoded]
        )
        await syncFromServer()
    }

    private func checkGuess() async {
        guard let s = session else { return }
        UsTwoKeyboard.dismiss()
        let normalizedGuess = guessInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedGuess.isEmpty else { return }
        if normalizedGuess == currentWord.lowercased() {
            roundResult = "Chính xác! Từ bí mật là \"\(currentWord)\"."
            UsTwoHaptics.success()
            if let updated = try? await env.gateway.updateGameState(
                sessionId: s.id,
                publicState: ["word": currentWord, "solved": "true"],
                nextTurnUserId: nil,
                roundNumber: nil,
                winnerUserId: env.activeUserId,
                status: nil
            ) {
                session = updated
            }
        } else {
            roundResult = "Chưa đúng rồi — thử đoán lại nhé!"
        }
    }

    private func swapRolesForNextRound() async {
        guard let s = session, let couple = env.couple, let uid = env.activeUserId else { return }
        isUpdating = true
        defer { isUpdating = false }
        let currentDrawer = s.currentTurnUserId ?? s.createdBy ?? uid
        let nextDrawer = (currentDrawer == uid) ? couple.partnerId : uid
        let nextRound = s.roundNumber + 1
        let nextWord = secretWords[(nextRound - 1) % secretWords.count]
        if let updated = try? await env.gateway.updateGameState(
            sessionId: s.id,
            publicState: ["word": nextWord, "solved": "false"],
            nextTurnUserId: nextDrawer,
            roundNumber: nextRound,
            winnerUserId: nil,
            status: nil
        ) {
            session = updated
            strokeMoves = []
            guessInput = ""
            roundResult = nil
            UsTwoHaptics.light()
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

// MARK: - 4. Ai hiểu ai hơn — Real Server Session & Blind Reveal

private struct KnowEachOtherGameView: View {
    @Environment(AppEnvironment.self) private var env
    private let prompts = [
        "Món nước thường gọi nhất khi đi quán là gì?",
        "Đi biển hay đi núi để nghỉ cuối tuần?",
        "Khi mệt mỏi, điều gì giúp thấy nhẹ lòng nhanh nhất?",
        "Bộ phim hoặc thể loại phim thích xem cùng nhau nhất?",
        "Nếu có 1 ngày hoàn toàn tự do, muốn đi đâu đầu tiên?"
    ]
    @State private var session: GameSessionDTO?
    @State private var round = 1
    @State private var guess = ""
    @State private var reveal: GameRoundRevealDTO?
    @State private var submittedLocalNote: String?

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
                                Text("Trả lời của \(env.selfDisplayLabel)")
                                    .font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                                Text(reveal.selfPayload?["guess"] ?? guess)
                                    .font(UsTwoTheme.editorialBody(17))
                            }
                            Divider().overlay(UsTwoTheme.divider)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Trả lời của \(env.partnerDisplayLabel)")
                                    .font(.caption).foregroundStyle(UsTwoTheme.accent)
                                Text(reveal.partnerPayload?["guess"] ?? "")
                                    .font(UsTwoTheme.editorialBody(17))
                            }
                        }
                        .usTwoCard(cornerRadius: 14)
                    } else if let mine = reveal?.selfPayload?["guess"], !mine.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Bạn đã trả lời: \"\(mine)\"")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Text("Đang chờ \(env.partnerDisplayLabel) trả lời câu \(round) để cùng mở đối chiếu...")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        .usTwoCard(cornerRadius: 14)
                    } else {
                        TextField("Nhập câu trả lời của bạn…", text: $guess, axis: .vertical)
                            .font(.body)
                            .padding(.vertical, 8)
                        Divider().overlay(UsTwoTheme.divider)

                        UsTwoPrimaryButton("Gửi câu trả lời") {
                            Task { await submitGuess() }
                        }
                        .disabled(guess.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session == nil)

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
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Ai hiểu ai hơn")
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Xong")
        .task {
            await loadSession()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(3000))
                if !Task.isCancelled {
                    await syncSessionAndReveal()
                }
            }
        }
        .onChange(of: round) { _, _ in
            Task { await refreshReveal() }
        }
    }

    private func loadSession() async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "know_each_other") {
            session = s
            round = max(1, s.roundNumber)
            await refreshReveal()
        }
    }

    private func syncSessionAndReveal() async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "know_each_other") {
            session = s
            // Follow partner if they skipped ahead while we haven't viewed a reveal yet
            if reveal?.revealed != true && s.roundNumber > round {
                round = s.roundNumber
                guess = ""
                submittedLocalNote = nil
            }
        }
        if reveal?.revealed != true {
            await refreshReveal()
        }
    }

    private func refreshReveal() async {
        guard let s = session else { return }
        reveal = try? await env.gateway.fetchGameRoundReveal(sessionId: s.id, round: round)
    }

    private func submitGuess() async {
        guard let s = session else { return }
        UsTwoKeyboard.dismiss()
        let trimmed = guess.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            _ = try await env.gateway.submitGameMove(sessionId: s.id, round: round, moveIndex: 1, payload: ["guess": trimmed])
            await refreshReveal()
            submittedLocalNote = reveal?.revealed == true
                ? nil
                : "Đã gửi — cùng mở khi \(env.partnerDisplayLabel) trả lời."
        } catch {
            submittedLocalNote = "Chưa gửi được: \(error.localizedDescription)"
        }
    }

    private func nextQuestion() {
        let nextRound = round + 1
        round = nextRound
        guess = ""
        reveal = nil
        submittedLocalNote = nil
        if let s = session {
            Task {
                if let updated = try? await env.gateway.updateGameState(
                    sessionId: s.id,
                    publicState: nil,
                    nextTurnUserId: nil,
                    roundNumber: nextRound,
                    winnerUserId: nil,
                    status: nil
                ) {
                    session = updated
                }
            }
        }
    }
}

// MARK: - 5. Thật hay thử thách (Synced 2-Player Turn Enforcement)

private struct TruthOrDareGameView: View {
    @Environment(AppEnvironment.self) private var env
    private let truths = [
        "Kỷ niệm nào của hai đứa khiến bạn mỉm cười mỗi lần nhớ lại?",
        "Điều nhỏ nhất ở người ấy khiến bạn thấy ấm lòng là gì?",
        "Nếu có một ngày hoàn toàn rảnh, bạn muốn hai đứa làm gì?",
        "Lần đầu tiên bạn nhận ra mình thích người ấy là khi nào?"
    ]
    private let dares = [
        "Gửi một tin nhắn thoại khen người ấy trong 15 giây.",
        "Chụp một tấm ảnh thứ đẹp nhất trước mắt bạn lúc này.",
        "Viết một dòng thư ngắn hẹn mở vào cuối tuần.",
        "Gửi một bức ảnh selfie cười thật tươi ngay bây giờ."
    ]
    @State private var session: GameSessionDTO?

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

    var body: some View {
        let activeName = isMyTurn ? env.selfDisplayLabel : env.partnerDisplayLabel
        let nextName = isMyTurn ? env.partnerDisplayLabel : env.selfDisplayLabel

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            VStack(spacing: 22) {
                Text(isMyTurn ? "Lượt của bạn (\(activeName))" : "Đang là lượt của \(activeName)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isMyTurn ? UsTwoTheme.accent : UsTwoTheme.textSecondary)

                Text(currentPrompt)
                    .font(UsTwoTheme.editorialTitle(22))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, minHeight: 130)
                    .usTwoCard(cornerRadius: 16, padding: 20)

                if isMyTurn {
                    HStack(spacing: 12) {
                        UsTwoPrimaryButton("Thật") {
                            Task { await pickPrompt(kind: "truth", text: truths.randomElement() ?? truths[0]) }
                        }
                        Button {
                            Task { await pickPrompt(kind: "dare", text: dares.randomElement() ?? dares[0]) }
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
                            let next = (currentKind == "dare")
                                ? (dares.randomElement() ?? dares[0])
                                : (truths.randomElement() ?? truths[0])
                            Task { await pickPrompt(kind: currentKind ?? "truth", text: next) }
                        }
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)

                        Button("Bỏ qua (không phạt)") {
                            Task { await pickPrompt(kind: "", text: "Đã bỏ qua nhẹ nhàng. Chọn câu khác hoặc chuyển lượt khi sẵn sàng.") }
                        }
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    }

                    Button("Chuyển lượt cho \(nextName)") {
                        Task { await passTurnToPartner() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                } else {
                    Text("Đang chờ \(activeName) chọn và hoàn thành lượt...")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }

                Spacer()
            }
            .padding(20)
        }
        .navigationTitle("Thật hay thử thách")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await syncFromServer()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(3000))
                if !Task.isCancelled { await syncFromServer() }
            }
        }
    }

    private func syncFromServer() async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "truth_or_dare") {
            session = s
        }
    }

    private func pickPrompt(kind: String, text: String) async {
        guard let s = session else { return }
        UsTwoHaptics.light()
        if let updated = try? await env.gateway.updateGameState(
            sessionId: s.id,
            publicState: ["kind": kind, "prompt": text],
            nextTurnUserId: nil,
            roundNumber: nil,
            winnerUserId: nil,
            status: nil
        ) {
            session = updated
        }
    }

    private func passTurnToPartner() async {
        guard let s = session, let couple = env.couple else { return }
        UsTwoHaptics.light()
        if let updated = try? await env.gateway.updateGameState(
            sessionId: s.id,
            publicState: ["kind": "", "prompt": "Đến lượt \(env.partnerDisplayLabel) chọn Thật hoặc Thử thách."],
            nextTurnUserId: couple.partnerId,
            roundNumber: s.roundNumber + 1,
            winnerUserId: nil,
            status: nil
        ) {
            session = updated
        }
    }
}

// MARK: - 6. Đố vui kỷ niệm (Synced Quiz Between Both Phones)

private struct AnniversaryQuizView: View {
    @Environment(AppEnvironment.self) private var env
    struct QuizItem: Identifiable, Codable, Equatable {
        let id: UUID
        let question: String
        let answer: String
    }

    @State private var session: GameSessionDTO?
    @State private var mode = 0 // 0 = Chơi, 1 = Soạn
    @State private var items: [QuizItem] = [
        QuizItem(id: UUID(), question: "Quán cà phê quen của hai đứa ở đâu?", answer: "Hồ Tây"),
        QuizItem(id: UUID(), question: "Món ăn đầu tiên hai đứa đi ăn cùng nhau là gì?", answer: "Lẩu")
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
        .usTwoKeyboardDismissToolbar(label: "Xong")
        .task { await loadFromServer() }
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
                            UsTwoKeyboard.dismiss()
                            showAnswer = true
                        }
                        .disabled(userGuess.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(20)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var authorView: some View {
        Form {
            Section("Thêm câu đố kỷ niệm mới (tự đồng bộ cho người ấy)") {
                TextField("Câu hỏi", text: $draftQ)
                TextField("Đáp án đúng", text: $draftA)
                Button("Thêm vào bộ câu đố") {
                    let q = draftQ.trimmingCharacters(in: .whitespaces)
                    let a = draftA.trimmingCharacters(in: .whitespaces)
                    guard !q.isEmpty, !a.isEmpty else { return }
                    items.insert(QuizItem(id: UUID(), question: q, answer: a), at: 0)
                    draftQ = ""
                    draftA = ""
                    UsTwoKeyboard.dismiss()
                    Task { await saveToServer() }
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
                .onDelete { offsets in
                    items.remove(atOffsets: offsets)
                    Task { await saveToServer() }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func loadFromServer() async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "anniversary_quiz") {
            session = s
            if let raw = s.publicState["quiz_json"], let data = raw.data(using: .utf8),
               let decoded = try? JSONDecoder().decode([QuizItem].self, from: data), !decoded.isEmpty {
                items = decoded
            }
        }
    }

    private func saveToServer() async {
        guard let s = session,
              let data = try? JSONEncoder().encode(items),
              let str = String(data: data, encoding: .utf8) else { return }
        _ = try? await env.gateway.updateGameState(
            sessionId: s.id,
            publicState: ["quiz_json": str],
            nextTurnUserId: nil,
            roundNumber: nil,
            winnerUserId: nil,
            status: nil
        )
    }
}

// MARK: - 7. Vòng quay ăn gì / đi đâu (Synced Options + Chốt Lịch Chung)

private struct DecisionWheelView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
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
        .task { await loadOptions() }
        .sheet(isPresented: $showEditSheet) {
            NavigationStack {
                Form {
                    Section("Thêm lựa chọn (đồng bộ hai máy)") {
                        HStack {
                            TextField("VD: Phở cuốn Ngũ Xã", text: $newOption)
                            Button("Thêm") {
                                let t = newOption.trimmingCharacters(in: .whitespaces)
                                guard !t.isEmpty else { return }
                                options.append(t)
                                newOption = ""
                                Task { await saveOptions() }
                            }
                            .foregroundStyle(UsTwoTheme.accent)
                        }
                    }
                    Section("Danh sách hiện tại (\(options.count))") {
                        ForEach(options, id: \.self) { Text($0) }
                            .onDelete { offsets in
                                options.remove(atOffsets: offsets)
                                Task { await saveOptions() }
                            }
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

    private func loadOptions() async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "wheel") {
            session = s
            if let raw = s.publicState["options_json"], let data = raw.data(using: .utf8),
               let decoded = try? JSONDecoder().decode([String].self, from: data), !decoded.isEmpty {
                options = decoded
            }
        }
    }

    private func saveOptions() async {
        guard let s = session,
              let data = try? JSONEncoder().encode(options),
              let str = String(data: data, encoding: .utf8) else { return }
        _ = try? await env.gateway.updateGameState(
            sessionId: s.id,
            publicState: ["options_json": str],
            nextTurnUserId: nil,
            roundNumber: nil,
            winnerUserId: nil,
            status: nil
        )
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
        do {
            try await env.gateway.addCalendarEvent(coupleId: cid, event: ev)
            scheduledNotice = "Đã thêm \"\(title)\" vào Lịch chung."
            UsTwoHaptics.success()
        } catch {
            scheduledNotice = "Chưa thêm được vào Lịch chung: \(error.localizedDescription)"
        }
    }
}

// MARK: - 8. Thử thách 7 / 30 ngày (Synced Durable Couple Progress)

private struct CoupleChallengeView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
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
                    HStack(spacing: 10) {
                        modePill(days: 7, label: "7 ngày (\(completed7.count)/7)")
                        modePill(days: 30, label: "30 ngày (\(completed30.count)/30)")
                    }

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

                    VStack(alignment: .leading, spacing: 0) {
                        Text("Tiến độ chung · \(activeCompleted.count)/\(modeDays) ngày")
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
        .task { await loadProgress() }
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
        UsTwoHaptics.light()
        if modeDays == 7 {
            if completed7.contains(day) { completed7.remove(day) } else { completed7.insert(day) }
        } else {
            if completed30.contains(day) { completed30.remove(day) } else { completed30.insert(day) }
        }
        Task { await saveProgress() }
    }

    private func loadProgress() async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "challenge_7") {
            session = s
            if let s7 = s.publicState["done_7"] {
                completed7 = Set(s7.split(separator: ",").compactMap { Int($0) })
            }
            if let s30 = s.publicState["done_30"] {
                completed30 = Set(s30.split(separator: ",").compactMap { Int($0) })
            }
        }
    }

    private func saveProgress() async {
        guard let s = session else { return }
        let d7 = completed7.sorted().map(String.init).joined(separator: ",")
        let d30 = completed30.sorted().map(String.init).joined(separator: ",")
        _ = try? await env.gateway.updateGameState(
            sessionId: s.id,
            publicState: ["done_7": d7, "done_30": d30],
            nextTurnUserId: nil,
            roundNumber: nil,
            winnerUserId: nil,
            status: nil
        )
    }
}
