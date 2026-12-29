import SwiftUI

/// V12 — Trò chơi hai người Realtime & Tương tác trực tiếp
/// - 9 trò chơi đồng bộ nguyên tử qua Supabase `update_game_state` (chỉ patch key thay đổi).
/// - Giao diện sáng giấy (UsTwoPaperPalette), trạng thái trực tiếp trên từng thẻ, chỉ báo online thật
///   kèm nút "Rủ chơi", và bảng điểm chuẩn theo `userId`.
public struct MiniGamesHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var lastGameKey: String = ""
    @State private var liveBadges: [String: (text: String, highlighted: Bool)] = [:]

    private var lastGameStorageKey: String {
        "ustwo.last_game_key.\(env.couple?.id.uuidString ?? "local")"
    }

    private struct GameCardMeta: Identifiable {
        let id: String
        let gameType: String
        let title: String
        let subtitle: String
        let icon: String
        let defaultBadge: String
        let tint: Color
    }

    private let games: [GameCardMeta] = [
        GameCardMeta(id: "caro", gameType: "caro", title: "Cờ caro XO", subtitle: "Bàn 9×9 · Theo lượt", icon: "grid", defaultBadge: "Theo lượt", tint: UsTwoPaperPalette.wine),
        GameCardMeta(id: "rps", gameType: "rps", title: "Kéo búa bao", subtitle: "Mở kín cùng lúc", icon: "hand.raised.fill", defaultBadge: "Cùng mở", tint: UsTwoTheme.sage),
        GameCardMeta(id: "draw_guess", gameType: "draw_guess", title: "Vẽ và đoán", subtitle: "48 từ · Nét mượt", icon: "scribble.variable", defaultBadge: "Tương tác", tint: UsTwoTheme.honey),
        GameCardMeta(id: "this_or_that", gameType: "challenge_30", title: "Chọn nhanh A / B", subtitle: "Đo độ hợp nhau", icon: "arrow.left.arrow.right.circle.fill", defaultBadge: "Mới", tint: UsTwoPaperPalette.wine),
        GameCardMeta(id: "know", gameType: "know_each_other", title: "Ai hiểu ai hơn", subtitle: "36 câu · Đối chiếu", icon: "heart.text.square.fill", defaultBadge: "Cùng mở", tint: UsTwoTheme.sage),
        GameCardMeta(id: "tod", gameType: "truth_or_dare", title: "Thật hay thử thách", subtitle: "3 mức độ · Tự thêm", icon: "bubble.left.and.bubble.right.fill", defaultBadge: "Theo lượt", tint: UsTwoTheme.honey),
        GameCardMeta(id: "quiz", gameType: "anniversary_quiz", title: "Đố vui kỷ niệm", subtitle: "Đáp án bí mật", icon: "questionmark.circle.fill", defaultBadge: "Kỷ niệm", tint: UsTwoPaperPalette.wine),
        GameCardMeta(id: "wheel", gameType: "wheel", title: "Vòng quay hẹn hò", subtitle: "Bánh xe & chốt lịch", icon: "dial.medium.fill", defaultBadge: "Quay chung", tint: UsTwoTheme.sage),
        GameCardMeta(id: "challenge", gameType: "challenge_7", title: "Thử thách 7 · 30 ngày", subtitle: "30 nhiệm vụ riêng", icon: "checklist", defaultBadge: "Đồng hành", tint: UsTwoTheme.honey)
    ]

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    if !lastGameKey.isEmpty {
                        continueLastGameCard
                    }

                    Text("Chơi cùng \(env.partnerDisplayLabel)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        .textCase(.uppercase)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(games) { game in
                            let liveBadge = liveBadges[game.id]
                            let badgeText = liveBadge?.text ?? game.defaultBadge
                            let isUrgent = liveBadge?.highlighted == true
                            NavigationLink {
                                destinationForKey(game.id)
                                    .onAppear {
                                        lastGameKey = game.id
                                        UserDefaults.standard.set(game.id, forKey: lastGameStorageKey)
                                    }
                            } label: {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(alignment: .center, spacing: 6) {
                                        Image(systemName: game.icon)
                                            .font(.title3.weight(.semibold))
                                            .foregroundStyle(game.tint)
                                            .frame(width: 38, height: 38)
                                            .background(game.tint.opacity(0.13))
                                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                        Spacer(minLength: 4)
                                        Text(badgeText)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(isUrgent ? .white : game.tint)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(isUrgent ? UsTwoPaperPalette.wine : game.tint.opacity(0.12))
                                            .clipShape(Capsule())
                                            .lineLimit(1)
                                    }

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(game.title)
                                            .font(UsTwoTheme.editorialTitle(16.5))
                                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                                            .lineLimit(1)
                                        Text(game.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .background(UsTwoPaperPalette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(isUrgent ? UsTwoPaperPalette.wine.opacity(0.35) : UsTwoPaperPalette.divider, lineWidth: isUrgent ? 1.2 : 0.9)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .navigationTitle("Trò chơi")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            lastGameKey = UserDefaults.standard.string(forKey: lastGameStorageKey) ?? ""
        }
        .task {
            await loadLiveHubStatuses()
        }
    }

    private func loadLiveHubStatuses() async {
        guard let cid = env.couple?.id, let uid = env.activeUserId else { return }
        let partnerId = env.couple?.partnerId
        let gateway = env.gateway
        let now = env.clock.now
        let gameList = games
        await withTaskGroup(of: (String, (String, Bool)?).self) { group in
            for game in gameList {
                let gameId = game.id
                let gameType = game.gameType
                group.addTask {
                    guard let s = try? await gateway.getOrCreateGameSession(coupleId: cid, gameType: gameType) else {
                        return (gameId, nil)
                    }
                    let partnerHere = GameLiveSyncHelper.isPartnerInRoom(session: s, partnerId: partnerId, now: now)
                    if partnerHere {
                        return (gameId, ("Đang trong phòng", true))
                    }
                    switch gameId {
                    case "caro":
                        let turnId = s.currentTurnUserId ?? s.createdBy
                        let won = s.publicState["caro_won"] == "1"
                        if !won && turnId == uid {
                            return (game.id, ("Đến lượt bạn", true))
                        }
                        let myS = GameScoreHelper.score(for: uid, in: s.publicState, prefix: "caro_score", legacyKey: s.createdBy == uid ? "score_x" : "score_o")
                        let pS = GameScoreHelper.score(for: partnerId, in: s.publicState, prefix: "caro_score", legacyKey: s.createdBy == uid ? "score_o" : "score_x")
                        if myS + pS > 0 { return (game.id, ("\(myS)–\(pS)", false)) }
                    case "rps":
                        let myS = GameScoreHelper.score(for: uid, in: s.publicState, prefix: "rps_score")
                        let pS = GameScoreHelper.score(for: partnerId, in: s.publicState, prefix: "rps_score")
                        if myS + pS > 0 { return (game.id, ("\(myS)–\(pS)", false)) }
                    case "draw_guess":
                        let turnId = s.currentTurnUserId ?? s.createdBy
                        if s.publicState["solved"] != "true" {
                            return (game.id, (turnId == uid ? "Bạn vẽ" : "Bạn đoán", turnId == uid))
                        }
                    case "this_or_that":
                        let total = Int(s.publicState["tot_total"] ?? "0") ?? 0
                        let match = Int(s.publicState["tot_match"] ?? "0") ?? 0
                        if total > 0 {
                            let pct = Int((Double(match) / Double(total) * 100.0).rounded())
                            return (game.id, ("Hợp \(pct)%", false))
                        }
                    case "tod":
                        let turnId = s.currentTurnUserId ?? s.createdBy
                        if turnId == uid { return (game.id, ("Đến lượt bạn", true)) }
                    case "challenge":
                        let done7 = Set((s.publicState["done_7"] ?? "").split(separator: ",").compactMap { Int($0) })
                        if !done7.isEmpty { return (game.id, ("\(done7.count)/7 ngày", false)) }
                    default:
                        break
                    }
                    return (game.id, nil)
                }
            }
            var updated: [String: (String, Bool)] = [:]
            for await (id, badge) in group {
                if let badge { updated[id] = badge }
            }
            liveBadges = updated
        }
    }

    @ViewBuilder
    private var continueLastGameCard: some View {
        NavigationLink {
            destinationForKey(lastGameKey)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(UsTwoPaperPalette.wine)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tiếp tục ván gần nhất")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    Text(titleForKey(lastGameKey))
                        .font(UsTwoTheme.editorialTitle(19))
                        .foregroundStyle(UsTwoPaperPalette.textPrimary)
                }
                Spacer()
                Text("Vào ngay")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(UsTwoPaperPalette.wine)
                    .clipShape(Capsule())
            }
            .padding(14)
            .background(UsTwoPaperPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(UsTwoPaperPalette.divider, lineWidth: 0.9))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func destinationForKey(_ key: String) -> some View {
        switch key {
        case "caro": CaroGameView()
        case "rps": RockPaperScissorsGameView()
        case "draw_guess": DrawAndGuessGameView()
        case "this_or_that": ThisOrThatGameView()
        case "know": KnowEachOtherGameView()
        case "tod": TruthOrDareGameView()
        case "quiz": AnniversaryQuizView()
        case "wheel": DecisionWheelView()
        default: CoupleChallengeView()
        }
    }

    private func titleForKey(_ key: String) -> String {
        games.first(where: { $0.id == key })?.title ?? "Trò chơi"
    }
}

// MARK: - 1. Cờ Caro XO — Per-User Score + Win Line Overlay + Reset Score + Atomic Sync

struct CaroGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var moves: [GameMoveRecord] = []
    @State private var pendingCellIndex: Int?
    @State private var confirmBeforePlace = true
    @State private var isLoading = true
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var lastSeenMoveCount = 0
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var hasScoredCurrentWin = false
    @State private var showResetScoreConfirm = false
    @State private var pingTick = 0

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

    private var partnerMark: String { myMark == "X" ? "O" : "X" }

    private var selfScore: Int {
        GameScoreHelper.score(
            for: env.activeUserId,
            in: session?.publicState ?? [:],
            prefix: "caro_score",
            legacyKey: myMark == "X" ? "score_x" : "score_o"
        )
    }

    private var partnerScore: Int {
        GameScoreHelper.score(
            for: env.couple?.partnerId,
            in: session?.publicState ?? [:],
            prefix: "caro_score",
            legacyKey: partnerMark == "X" ? "score_x" : "score_o"
        )
    }

    private var winningLine: (mark: String, orderedCells: [Int])? {
        let current = board
        if let xCells = findFiveInARow(board: current, mark: "X") { return ("X", xCells) }
        if let oCells = findFiveInARow(board: current, mark: "O") { return ("O", oCells) }
        return nil
    }

    private var winnerMark: String? { winningLine?.mark }

    private var isDraw: Bool { winnerMark == nil && !board.contains("") }

    private var isBoardLocked: Bool {
        winnerMark != nil || isDraw || session?.publicState["caro_won"] == "1"
    }

    private var isMyTurn: Bool {
        guard let session, let uid = env.activeUserId else { return false }
        guard !isBoardLocked else { return false }
        let activeTurnId = session.currentTurnUserId ?? session.createdBy
        return activeTurnId == uid
    }

    private var turnStatusText: String {
        if let w = winnerMark {
            let winnerName = (w == myMark) ? env.selfDisplayLabel : env.partnerDisplayLabel
            return "\(winnerName) thắng ván này!"
        }
        if isDraw { return "Ván cờ hòa!" }
        if isLoading && session == nil { return "Đang tải bàn cờ…" }
        return isMyTurn ? "Lượt của bạn · Quân \(myMark)" : "Chờ \(env.partnerDisplayLabel) đi quân \(partnerMark)"
    }

    var body: some View {
        let grid = board
        let lastIdx = lastMoveIndex
        let myTurn = isMyTurn
        let winOrdered = winningLine?.orderedCells ?? []
        let winCells = Set(winOrdered)
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    GameLivePresencePill(
                        partnerName: env.partnerDisplayLabel,
                        partnerOnline: partnerInRoom,
                        liveToast: liveToast,
                        gameTitleForInvite: "Cờ caro XO"
                    ) {
                        Task {
                            let ok = await GameLiveSyncHelper.sendChatInvite(env: env, gameTitle: "Cờ caro XO")
                            showLiveToast(ok ? "Đã gửi lời mời vào Chat!" : "Chưa gửi được lời mời.")
                        }
                    }

                    // Live Scoreboard & Turn Indicator
                    HStack(spacing: 10) {
                        roleScorePill(name: env.selfDisplayLabel, mark: myMark, score: selfScore, active: myTurn)
                        Text("vs")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        roleScorePill(name: env.partnerDisplayLabel, mark: partnerMark, score: partnerScore, active: !myTurn && !isBoardLocked)
                    }
                    .padding(.horizontal, 14)

                    Text(turnStatusText)
                        .font(UsTwoTheme.editorialTitle(21))
                        .foregroundStyle(winnerMark != nil || myTurn ? UsTwoPaperPalette.wine : UsTwoPaperPalette.textSecondary)
                        .multilineTextAlignment(.center)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .padding(.horizontal, 16)
                    }

                    Toggle("Chạm 2 bước tránh bấm nhầm ô", isOn: $confirmBeforePlace)
                        .font(.caption)
                        .tint(UsTwoPaperPalette.wine)
                        .padding(.horizontal, 16)

                    // 9x9 Board with Last-Move dot & Animated Winning Strike-Through Line
                    ZStack {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 9), spacing: 3) {
                            ForEach(0..<81, id: \.self) { idx in
                                let isPending = pendingCellIndex == idx
                                let isLast = lastIdx == idx
                                let isWinCell = winCells.contains(idx)
                                let cellVal = grid[idx]
                                let displayMark = cellVal.isEmpty && isPending ? myMark : cellVal

                                Button {
                                    handleCellTap(idx)
                                } label: {
                                    ZStack(alignment: .topTrailing) {
                                        Text(displayMark)
                                            .font(.subheadline.weight(.bold))
                                            .frame(maxWidth: .infinity, minHeight: 36)
                                            .background(
                                                isWinCell ? UsTwoPaperPalette.wine :
                                                (isPending ? UsTwoPaperPalette.wineSoft : UsTwoPaperPalette.surface)
                                            )
                                            .foregroundStyle(
                                                isWinCell ? Color.white :
                                                (displayMark == "X" ? UsTwoPaperPalette.wine : UsTwoTheme.sage)
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .stroke(
                                                        isWinCell || isLast || isPending ? UsTwoPaperPalette.wine : UsTwoPaperPalette.divider,
                                                        lineWidth: isWinCell || isLast || isPending ? 1.8 : 0.8
                                                    )
                                            )

                                        if isLast && !isWinCell && !cellVal.isEmpty {
                                            Circle()
                                                .fill(UsTwoPaperPalette.wine)
                                                .frame(width: 5.5, height: 5.5)
                                                .padding(3)
                                        }
                                    }
                                }
                                .disabled(!myTurn || isSubmitting || !cellVal.isEmpty)
                            }
                        }

                        if winOrdered.count >= 2, let firstIdx = winOrdered.first, let lastWinIdx = winOrdered.last {
                            GeometryReader { geo in
                                let cellW = (geo.size.width - 24) / 9.0
                                let cellH = (geo.size.height - 24) / 9.0
                                let r1 = CGFloat(firstIdx / 9), c1 = CGFloat(firstIdx % 9)
                                let r2 = CGFloat(lastWinIdx / 9), c2 = CGFloat(lastWinIdx % 9)
                                let p1 = CGPoint(x: c1 * (cellW + 3) + cellW * 0.5, y: r1 * (cellH + 3) + cellH * 0.5)
                                let p2 = CGPoint(x: c2 * (cellW + 3) + cellW * 0.5, y: r2 * (cellH + 3) + cellH * 0.5)
                                Path { path in
                                    path.move(to: p1)
                                    path.addLine(to: p2)
                                }
                                .stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                            }
                            .allowsHitTesting(false)
                        }
                    }
                    .padding(.horizontal, 12)
                    .opacity(myTurn || isBoardLocked ? 1.0 : 0.84)

                    if let pending = pendingCellIndex, myTurn {
                        HStack(spacing: 12) {
                            Button("Hủy chọn") { pendingCellIndex = nil }
                                .font(.subheadline)
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                                .frame(minHeight: UsTwoTheme.minTouchSize)

                            UsTwoPrimaryButton("Đặt quân \(myMark) tại ô này", isLoading: isSubmitting) {
                                Task { await commitMove(pending) }
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    GameLiveEmoteBar { emoji, label in
                        Task {
                            if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: emoji, label: label) {
                                session = updated
                                showLiveToast("Bạn: \(emoji) \(label)")
                            }
                        }
                    }
                    .padding(.top, 2)

                    HStack(spacing: 12) {
                        if !myTurn && !isBoardLocked {
                            Button {
                                Task {
                                    if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: "👋", label: "Tới lượt bạn đó!") {
                                        session = updated
                                        showLiveToast("Đã nhắc lượt \(env.partnerDisplayLabel)!")
                                    }
                                }
                            } label: {
                                Label("Nhắc lượt", systemImage: "hand.wave.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                            }
                            .frame(minHeight: 40)
                        }

                        Button("Chơi ván mới") {
                            Task { await resetBoard(resetScores: false) }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.textPrimary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background(UsTwoPaperPalette.controlFill)
                        .clipShape(Capsule())

                        if selfScore + partnerScore > 0 {
                            Button("Đặt lại tỉ số") {
                                showResetScoreConfirm = true
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .navigationTitle("Cờ caro XO")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Đặt lại tỉ số về 0–0?", isPresented: $showResetScoreConfirm, titleVisibility: .visible) {
            Button("Đặt lại tỉ số & ván mới", role: .destructive) {
                Task { await resetBoard(resetScores: true) }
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
                if !isSubmitting {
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
    }

    private func roleScorePill(name: String, mark: String, score: Int, active: Bool) -> some View {
        HStack(spacing: 6) {
            Text(mark)
                .font(.caption.weight(.bold))
                .foregroundStyle(mark == "X" ? UsTwoPaperPalette.wine : UsTwoTheme.sage)
            Text(name)
                .font(.caption.weight(active ? .semibold : .regular))
                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                .lineLimit(1)
            Text("\(score)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(active ? Color.white : UsTwoPaperPalette.textSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(active ? UsTwoPaperPalette.wine : UsTwoPaperPalette.controlFill)
                .clipShape(Capsule())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(active ? UsTwoPaperPalette.wineSoft : UsTwoPaperPalette.surface)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(active ? UsTwoPaperPalette.wine : UsTwoPaperPalette.divider, lineWidth: active ? 1.3 : 0.8))
    }

    private func showLiveToast(_ msg: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            liveToast = msg
        }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if liveToast == msg {
                withAnimation(.easeOut(duration: 0.2)) { liveToast = nil }
            }
        }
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

    private func syncFromServer(isInitial: Bool) async {
        guard let coupleId = env.couple?.id else { return }
        do {
            let active = try await env.gateway.getOrCreateGameSession(coupleId: coupleId, gameType: "caro")
            let remoteMoves = try await env.gateway.fetchGameMoves(sessionId: active.id, round: 1)

            if !isInitial && remoteMoves.count > lastSeenMoveCount,
               let newest = remoteMoves.last, newest.playerId != env.activeUserId {
                UsTwoHaptics.medium()
                showLiveToast("\(env.partnerDisplayLabel) vừa đi nước \(partnerMark)!")
            }
            if !isInitial && remoteMoves.isEmpty && lastSeenMoveCount > 0 {
                hasScoredCurrentWin = false
                showLiveToast("Bắt đầu ván cờ mới!")
            }
            if let emote = GameLiveSyncHelper.latestEmote(
                from: active,
                selfId: env.activeUserId,
                partnerName: env.partnerDisplayLabel,
                selfName: env.selfDisplayLabel
            ), emote.id != lastSeenEmoteId {
                lastSeenEmoteId = emote.id
                if !isInitial && !emote.isSelf {
                    UsTwoHaptics.light()
                    showLiveToast(emote.text)
                }
            }

            session = active
            moves = remoteMoves
            lastSeenMoveCount = remoteMoves.count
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
            await syncFromServer(isInitial: false)
            if winnerMark != nil, !hasScoredCurrentWin, let s = session, let uid = env.activeUserId {
                hasScoredCurrentWin = true
                UsTwoHaptics.success()
                var patch: [String: String] = [
                    GameScoreHelper.userScoreKey(prefix: "caro_score", userId: uid): "\(selfScore + 1)",
                    "caro_won": "1"
                ]
                if let pid = env.couple?.partnerId {
                    patch[GameScoreHelper.userScoreKey(prefix: "caro_score", userId: pid)] = "\(partnerScore)"
                }
                if let updated = try? await GameLiveSyncHelper.patchState(
                    env: env,
                    session: s,
                    updates: patch,
                    winnerUserId: uid
                ) {
                    session = updated
                }
            }
        } catch {
            errorMessage = "Chưa đi được nước này: \(error.localizedDescription)"
            await syncFromServer(isInitial: false)
        }
    }

    private func resetBoard(resetScores: Bool) async {
        guard let coupleId = env.couple?.id, let uid = env.activeUserId else { return }
        isSubmitting = true
        pendingCellIndex = nil
        errorMessage = nil
        let keepSelf = resetScores ? 0 : selfScore
        let keepPartner = resetScores ? 0 : partnerScore
        defer { isSubmitting = false }
        do {
            let fresh = try await env.gateway.resetGameSession(coupleId: coupleId, gameType: "caro")
            var scorePatch: [String: String] = [
                GameScoreHelper.userScoreKey(prefix: "caro_score", userId: uid): "\(keepSelf)",
                "caro_won": "0"
            ]
            if let pid = env.couple?.partnerId {
                scorePatch[GameScoreHelper.userScoreKey(prefix: "caro_score", userId: pid)] = "\(keepPartner)"
            }
            let saved = (try? await GameLiveSyncHelper.patchState(env: env, session: fresh, updates: scorePatch)) ?? fresh
            session = saved
            moves = []
            lastSeenMoveCount = 0
            hasScoredCurrentWin = false
            UsTwoHaptics.light()
            if resetScores { showLiveToast("Đã đặt lại tỉ số 0–0!") }
        } catch {
            errorMessage = "Chưa tạo được ván mới: \(error.localizedDescription)"
        }
    }

    private func findFiveInARow(board: [String], mark: String) -> [Int]? {
        let n = 9
        let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
        for r in 0..<n {
            for c in 0..<n where board[r * n + c] == mark {
                for (dr, dc) in dirs {
                    var cells: [Int] = [r * n + c]
                    for k in 1..<5 {
                        let nr = r + dr * k, nc = c + dc * k
                        if nr < 0 || nr >= n || nc < 0 || nc >= n || board[nr * n + nc] != mark {
                            break
                        }
                        cells.append(nr * n + nc)
                    }
                    if cells.count == 5 { return cells }
                }
            }
        }
        return nil
    }
}

// MARK: - 2. Kéo Búa Bao — Atomic Sync + Recent History + Reset Score + Showdown Cards

struct RockPaperScissorsGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var round = 1
    @State private var myChoice: String?
    @State private var reveal: GameRoundRevealDTO?
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var showResetConfirm = false
    @State private var pingTick = 0

    private let choices = [
        ("scissors", "Kéo", "✌️", "scissors"),
        ("rock", "Búa", "✊", "circle.hexagonpath"),
        ("paper", "Bao", "✋", "doc.fill")
    ]

    private var selfScore: Int {
        GameScoreHelper.score(for: env.activeUserId, in: session?.publicState ?? [:], prefix: "rps_score")
    }

    private var partnerScore: Int {
        GameScoreHelper.score(for: env.couple?.partnerId, in: session?.publicState ?? [:], prefix: "rps_score")
    }

    private var recentHistory: [String] {
        let raw = session?.publicState["rps_history"] ?? ""
        guard !raw.isEmpty else { return [] }
        return raw.split(separator: "|").map(String.init).suffix(5)
    }

    var body: some View {
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    GameLivePresencePill(
                        partnerName: env.partnerDisplayLabel,
                        partnerOnline: partnerInRoom,
                        liveToast: liveToast,
                        gameTitleForInvite: "Kéo búa bao"
                    ) {
                        Task {
                            let ok = await GameLiveSyncHelper.sendChatInvite(env: env, gameTitle: "Kéo búa bao")
                            showLiveToast(ok ? "Đã gửi lời mời vào Chat!" : "Chưa gửi được lời mời.")
                        }
                    }

                    // Live Scoreboard
                    HStack(spacing: 16) {
                        VStack(spacing: 2) {
                            Text(env.selfDisplayLabel).font(.caption).foregroundStyle(UsTwoPaperPalette.textSecondary)
                            Text("\(selfScore)").font(UsTwoTheme.editorialDisplay(26)).monospacedDigit().foregroundStyle(UsTwoPaperPalette.wine)
                        }
                        .frame(maxWidth: .infinity)
                        Text("Vòng \(round)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(UsTwoPaperPalette.controlFill)
                            .clipShape(Capsule())
                        VStack(spacing: 2) {
                            Text(env.partnerDisplayLabel).font(.caption).foregroundStyle(UsTwoPaperPalette.textSecondary)
                            Text("\(partnerScore)").font(UsTwoTheme.editorialDisplay(26)).monospacedDigit().foregroundStyle(UsTwoTheme.sage)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .usTwoCard(cornerRadius: 16, padding: 14)

                    Text("Lựa chọn của bạn được giữ kín cho đến khi \(env.partnerDisplayLabel) cũng chọn xong.")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        .multilineTextAlignment(.center)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }

                    HStack(spacing: 12) {
                        ForEach(choices, id: \.0) { key, label, emoji, _ in
                            let selected = myChoice == key
                            Button {
                                Task { await lockChoice(key) }
                            } label: {
                                VStack(spacing: 6) {
                                    Text(emoji)
                                        .font(.system(size: 32))
                                    Text(label)
                                        .font(.subheadline.weight(.semibold))
                                }
                                .foregroundStyle(selected ? Color.white : UsTwoPaperPalette.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: 92)
                                .background(selected ? UsTwoPaperPalette.wine : UsTwoPaperPalette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(selected ? UsTwoPaperPalette.wine : UsTwoPaperPalette.divider, lineWidth: 1.2)
                                )
                                .scaleEffect(selected ? 1.03 : 1.0)
                            }
                            .disabled(myChoice != nil || isSubmitting || session == nil)
                        }
                    }

                    if let reveal, reveal.revealed {
                        let mine = reveal.selfPayload?["choice"] ?? myChoice ?? ""
                        let theirs = reveal.partnerPayload?["choice"] ?? ""
                        VStack(spacing: 14) {
                            Text(outcomeText(mine: mine, theirs: theirs))
                                .font(UsTwoTheme.editorialTitle(22))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                            HStack(spacing: 16) {
                                VStack(spacing: 4) {
                                    Text(emojiFor(mine)).font(.system(size: 40))
                                    Text(env.selfDisplayLabel).font(.caption).foregroundStyle(UsTwoPaperPalette.textSecondary)
                                    Text(shortName(mine)).font(.subheadline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                                Text("VS").font(.caption.weight(.bold)).foregroundStyle(UsTwoPaperPalette.textSecondary)
                                VStack(spacing: 4) {
                                    Text(emojiFor(theirs)).font(.system(size: 40))
                                    Text(env.partnerDisplayLabel).font(.caption).foregroundStyle(UsTwoPaperPalette.textSecondary)
                                    Text(shortName(theirs)).font(.subheadline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .usTwoCard(cornerRadius: 16)

                        UsTwoPrimaryButton("Vòng tiếp theo") {
                            Task { await advanceToNextRound() }
                        }
                    } else if let myChoice {
                        VStack(spacing: 10) {
                            Text("Đã khóa \(labelVi(myChoice)) · Đang chờ \(env.partnerDisplayLabel) chọn")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                            Button {
                                Task {
                                    if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: "⚡", label: "Mình chọn xong rồi đó!") {
                                        session = updated
                                        showLiveToast("Đã nhắc \(env.partnerDisplayLabel) chọn!")
                                    }
                                }
                            } label: {
                                Label("Nhắc \(env.partnerDisplayLabel) chọn", systemImage: "hand.wave.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                            }
                        }
                        .usTwoCard(cornerRadius: 14)
                    }

                    if !recentHistory.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Các vòng gần nhất")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(recentHistory.enumerated()), id: \.offset) { _, entry in
                                        Text(entry)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(UsTwoPaperPalette.surface)
                                            .clipShape(Capsule())
                                            .overlay(Capsule().stroke(UsTwoPaperPalette.divider, lineWidth: 0.8))
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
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

                    if selfScore + partnerScore > 0 || round > 1 {
                        Button("Đặt lại tỉ số & chơi mới") {
                            showResetConfirm = true
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle("Kéo búa bao")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Đặt lại tỉ số về 0–0?", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("Đặt lại & chơi từ vòng 1", role: .destructive) {
                Task { await resetMatch() }
            }
            Button("Hủy", role: .cancel) {}
        }
        .task {
            await loadSessionAndRound(isInitial: true)
            if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                session = pinged
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { break }
                await syncLiveLoop()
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

    private func loadSessionAndRound(isInitial: Bool) async {
        guard let cid = env.couple?.id else { return }
        do {
            let s = try await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "rps")
            session = s
            round = max(1, s.roundNumber)
            await refreshReveal(isInitial: isInitial)
        } catch {
            errorMessage = "Chưa kết nối được ván chơi: \(error.localizedDescription)"
        }
    }

    private func syncLiveLoop() async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "rps") {
            let isNewSession = session != nil && session?.id != s.id
            session = s
            if isNewSession {
                round = max(1, s.roundNumber)
                myChoice = nil
                reveal = nil
                showLiveToast("Bắt đầu loạt trận mới!")
                return
            }
            if reveal?.revealed != true {
                await refreshReveal(isInitial: false)
            }
            if reveal?.revealed != true && myChoice == nil && s.roundNumber > round {
                round = s.roundNumber
                myChoice = nil
                reveal = nil
                showLiveToast("Chuyển sang vòng \(round)!")
            }
            if let emote = GameLiveSyncHelper.latestEmote(
                from: s, selfId: env.activeUserId,
                partnerName: env.partnerDisplayLabel, selfName: env.selfDisplayLabel
            ), emote.id != lastSeenEmoteId {
                lastSeenEmoteId = emote.id
                if !emote.isSelf {
                    UsTwoHaptics.light()
                    showLiveToast(emote.text)
                }
            }
        }
    }

    private func advanceToNextRound() async {
        guard let s = session else { return }
        let nextRound = max(round + 1, s.roundNumber)
        round = nextRound
        myChoice = nil
        reveal = nil
        if nextRound > s.roundNumber,
           let updated = try? await GameLiveSyncHelper.patchState(env: env, session: s, roundNumber: nextRound) {
            session = updated
        }
        UsTwoHaptics.light()
    }

    private func resetMatch() async {
        guard let cid = env.couple?.id else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        if let fresh = try? await env.gateway.resetGameSession(coupleId: cid, gameType: "rps") {
            session = fresh
            round = 1
            myChoice = nil
            reveal = nil
            UsTwoHaptics.light()
            showLiveToast("Đã đặt lại tỉ số 0–0!")
        }
    }

    private func emojiFor(_ code: String) -> String {
        switch code {
        case "scissors": return "✌️"
        case "rock": return "✊"
        case "paper": return "✋"
        default: return "❓"
        }
    }

    private func shortName(_ code: String) -> String {
        switch code {
        case "scissors": return "Kéo"
        case "rock": return "Búa"
        case "paper": return "Bao"
        default: return code
        }
    }

    private func labelVi(_ code: String) -> String {
        "\(shortName(code)) \(emojiFor(code))"
    }

    private func didSelfWin(mine: String, theirs: String) -> Bool {
        (mine == "rock" && theirs == "scissors") ||
        (mine == "scissors" && theirs == "paper") ||
        (mine == "paper" && theirs == "rock")
    }

    private func outcomeText(mine: String, theirs: String) -> String {
        if mine == theirs { return "Hòa nhau!" }
        return didSelfWin(mine: mine, theirs: theirs)
            ? "\(env.selfDisplayLabel) thắng vòng này!"
            : "\(env.partnerDisplayLabel) thắng vòng này!"
    }

    private func lockChoice(_ choice: String) async {
        guard let s = session else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        myChoice = choice
        do {
            _ = try await env.gateway.submitGameMove(sessionId: s.id, round: round, moveIndex: 1, payload: ["choice": choice])
            UsTwoHaptics.medium()
            await refreshReveal(isInitial: false)
        } catch {
            myChoice = nil
            errorMessage = "Chưa gửi được lựa chọn: \(error.localizedDescription)"
        }
    }

    private func refreshReveal(isInitial: Bool) async {
        guard let s = session else { return }
        let wasRevealed = reveal?.revealed == true
        if let state = try? await env.gateway.fetchGameRoundReveal(sessionId: s.id, round: round) {
            reveal = state
            if let existing = state.selfPayload?["choice"] {
                myChoice = existing
            }
            if !wasRevealed && state.revealed && !isInitial {
                UsTwoHaptics.success()
                let mine = state.selfPayload?["choice"] ?? ""
                let theirs = state.partnerPayload?["choice"] ?? ""
                let scoredKey = "rps_scored_r\(round)"
                if s.publicState[scoredKey] != "1", let uid = env.activeUserId {
                    var patch: [String: String] = [scoredKey: "1"]
                    var winnerId: UUID? = nil
                    if didSelfWin(mine: mine, theirs: theirs) {
                        patch[GameScoreHelper.userScoreKey(prefix: "rps_score", userId: uid)] = "\(selfScore + 1)"
                        winnerId = uid
                    }
                    let summaryItem = "V\(round): \(emojiFor(mine))–\(emojiFor(theirs))"
                    let existingHist = (s.publicState["rps_history"] ?? "")
                        .split(separator: "|").map(String.init)
                    if !existingHist.contains(where: { $0.hasPrefix("V\(round):") }) {
                        patch["rps_history"] = (existingHist + [summaryItem]).suffix(8).joined(separator: "|")
                    }
                    if let updated = try? await GameLiveSyncHelper.patchState(
                        env: env,
                        session: s,
                        updates: patch,
                        winnerUserId: winnerId
                    ) {
                        session = updated
                    }
                }
            }
        }
    }
}

// MARK: - 3. Vẽ và đoán — 48 Words + Custom Word + Undo/Clear + Brush Size + Hints + Scoreboard

struct DrawAndGuessGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var strokeMoves: [GameMoveRecord] = []
    @State private var activePoints: [NormalizedPoint] = []
    @State private var selectedInkHex = "301A16"
    @State private var brushWidth: Double = 4.5
    @State private var guessInput = ""
    @State private var roundResult: String?
    @State private var lastObservedRound = 1
    @State private var isUpdating = false
    @State private var lastSeenEmoteId = ""
    @State private var lastSeenGuessTs = ""
    @State private var liveToast: String?
    @State private var showCustomWordSheet = false
    @State private var customWordDraft = ""
    @State private var selectedCategoryId = "all"
    @State private var pingTick = 0

    private let inkSwatches: [(hex: String, name: String, color: Color)] = [
        ("301A16", "Đen than", Color(red: 0.19, green: 0.10, blue: 0.09)),
        ("8B1125", "Đỏ rượu", Color(red: 0.55, green: 0.07, blue: 0.15)),
        ("4A6B53", "Xanh lá", Color(red: 0.29, green: 0.42, blue: 0.33)),
        ("3C6EA5", "Xanh lam", Color(red: 0.24, green: 0.43, blue: 0.65)),
        ("C48A34", "Vàng mật", Color(red: 0.77, green: 0.54, blue: 0.20)),
        ("70598F", "Tím trầm", Color(red: 0.44, green: 0.35, blue: 0.56))
    ]

    private let brushSizes: [(label: String, width: Double)] = [
        ("Mảnh", 3.0),
        ("Vừa", 5.0),
        ("Đậm", 9.0)
    ]

    private var currentRound: Int { session?.roundNumber ?? 1 }

    private var isDrawer: Bool {
        guard let session, let uid = env.activeUserId else { return true }
        return (session.currentTurnUserId ?? session.createdBy) == uid
    }

    private var currentWord: String {
        let saved = session?.publicState["word"] ?? ""
        let all = GamePromptBank.allDrawWords
        return saved.isEmpty ? all[(currentRound - 1) % all.count] : saved
    }

    private var isSolved: Bool { session?.publicState["solved"] == "true" }

    private var hintLevel: Int { Int(session?.publicState["hint_level"] ?? "0") ?? 0 }

    private var clearedUpToMoveIndex: Int {
        Int(session?.publicState["clear_idx_r\(currentRound)"] ?? "0") ?? 0
    }

    private var hiddenMoveIndices: Set<Int> {
        let raw = session?.publicState["undone_r\(currentRound)"] ?? ""
        return Set(raw.split(separator: ",").compactMap { Int($0) })
    }

    private var visibleStrokeMoves: [GameMoveRecord] {
        let minIdx = clearedUpToMoveIndex
        let undone = hiddenMoveIndices
        return strokeMoves.filter { $0.moveIndex > minIdx && !undone.contains($0.moveIndex) }
    }

    private var selfScore: Int {
        GameScoreHelper.score(for: env.activeUserId, in: session?.publicState ?? [:], prefix: "draw_score")
    }

    private var partnerScore: Int {
        GameScoreHelper.score(for: env.couple?.partnerId, in: session?.publicState ?? [:], prefix: "draw_score")
    }

    private var lastLiveGuessText: String? {
        let g = session?.publicState["last_guess"] ?? ""
        return g.isEmpty ? nil : g
    }

    private var decodedStrokes: [(pts: [NormalizedPoint], color: Color, width: CGFloat)] {
        visibleStrokeMoves.compactMap { rec in
            guard let raw = rec.payload["pts"] else { return nil }
            let pts = raw.split(separator: ";").compactMap { pair -> NormalizedPoint? in
                let xy = pair.split(separator: ",")
                guard xy.count == 2, let x = Double(xy[0]), let y = Double(xy[1]) else { return nil }
                return NormalizedPoint(x: x, y: y)
            }
            guard !pts.isEmpty else { return nil }
            let hex = rec.payload["col"] ?? "301A16"
            let color = inkSwatches.first(where: { $0.hex == hex })?.color ?? UsTwoPaperPalette.textPrimary
            let w = CGFloat(Double(rec.payload["w"] ?? "4.5") ?? 4.5)
            return (pts: pts, color: color, width: w)
        }
    }

    var body: some View {
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)
        let activeInkColor = inkSwatches.first(where: { $0.hex == selectedInkHex })?.color ?? UsTwoPaperPalette.textPrimary

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    GameLivePresencePill(
                        partnerName: env.partnerDisplayLabel,
                        partnerOnline: partnerInRoom,
                        liveToast: liveToast,
                        gameTitleForInvite: "Vẽ và đoán"
                    ) {
                        Task {
                            let ok = await GameLiveSyncHelper.sendChatInvite(env: env, gameTitle: "Vẽ và đoán")
                            showLiveToast(ok ? "Đã gửi lời mời vào Chat!" : "Chưa gửi được lời mời.")
                        }
                    }

                    // Compact 2-player scoreboard
                    HStack(spacing: 10) {
                        scoreChip(label: env.selfDisplayLabel, score: selfScore, tint: UsTwoPaperPalette.wine)
                        Text("Vòng \(currentRound)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        scoreChip(label: env.partnerDisplayLabel, score: partnerScore, tint: UsTwoTheme.sage)
                    }
                    .padding(.horizontal, 16)

                    // Role Header + Word / Hint
                    HStack(alignment: .center, spacing: 8) {
                        if isDrawer {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Bạn vẽ · \(visibleStrokeMoves.count) nét")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                                Text("Từ bí mật: \(currentWord)")
                                    .font(UsTwoTheme.editorialTitle(19))
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                            }
                            Spacer()
                            if !isSolved {
                                if visibleStrokeMoves.isEmpty {
                                    Menu {
                                        Button("Đổi từ ngẫu nhiên") { Task { await pickAnotherWord() } }
                                        Button("Tự nhập từ bí mật…") {
                                            customWordDraft = ""
                                            showCustomWordSheet = true
                                        }
                                        Divider()
                                        ForEach(GamePromptBank.drawCategories) { cat in
                                            Button("Chủ đề: \(cat.title)") {
                                                selectedCategoryId = cat.id
                                                Task { await pickAnotherWord(categoryId: cat.id) }
                                            }
                                        }
                                    } label: {
                                        Label("Đổi từ", systemImage: "shuffle")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(UsTwoPaperPalette.wine)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(UsTwoPaperPalette.wineSoft)
                                            .clipShape(Capsule())
                                    }
                                } else {
                                    Button {
                                        Task { await revealNextHint() }
                                    } label: {
                                        Label(hintLevel == 0 ? "Gợi ý số chữ" : "Mở chữ cái đầu", systemImage: "lightbulb.fill")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.honey)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(UsTwoTheme.honey.opacity(0.15))
                                            .clipShape(Capsule())
                                    }
                                    .disabled(hintLevel >= 2)
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Bạn đoán · \(env.partnerDisplayLabel) đang vẽ")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                if isSolved {
                                    Text("Chính xác: \(currentWord)")
                                        .font(UsTwoTheme.editorialTitle(18))
                                        .foregroundStyle(UsTwoTheme.sage)
                                } else {
                                    Text(GameTextNormalizer.wordHint(for: currentWord, revealFirstLetters: hintLevel >= 2))
                                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                        .foregroundStyle(UsTwoPaperPalette.textPrimary)
                                }
                            }
                            Spacer()
                        }
                    }
                    .padding(.horizontal, 16)

                    // Fixed-height Keyboard-Safe Smooth Canvas
                    GeometryReader { geo in
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(UsTwoPaperPalette.divider, lineWidth: 1))

                            Canvas { ctx, size in
                                for stroke in decodedStrokes {
                                    let p = SmoothStrokePath.path(points: stroke.pts, in: size)
                                    ctx.stroke(p, with: .color(stroke.color), style: StrokeStyle(lineWidth: stroke.width, lineCap: .round, lineJoin: .round))
                                }
                                if !activePoints.isEmpty {
                                    let p = SmoothStrokePath.path(points: activePoints, in: size)
                                    ctx.stroke(p, with: .color(activeInkColor), style: StrokeStyle(lineWidth: CGFloat(brushWidth), lineCap: .round, lineJoin: .round))
                                }
                            }
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { val in
                                        guard isDrawer && !isSolved else { return }
                                        let nx = max(0, min(1, val.location.x / max(geo.size.width, 1)))
                                        let ny = max(0, min(1, val.location.y / max(geo.size.height, 1)))
                                        if activePoints.count < 240 {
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

                            if isDrawer, let lastGuess = lastLiveGuessText, !isSolved {
                                Text("\(env.partnerDisplayLabel) đoán: \"\(lastGuess)\"")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(UsTwoPaperPalette.wineSoft.opacity(0.95))
                                    .clipShape(Capsule())
                                    .padding(10)
                            }
                        }
                    }
                    .frame(height: 296)
                    .padding(.horizontal, 16)

                    // Drawer Toolbar: 6 colors + brush size + Undo + Clear
                    if isDrawer && !isSolved {
                        VStack(spacing: 10) {
                            HStack(spacing: 10) {
                                ForEach(inkSwatches, id: \.hex) { swatch in
                                    Button {
                                        UsTwoHaptics.light()
                                        selectedInkHex = swatch.hex
                                    } label: {
                                        Circle()
                                            .fill(swatch.color)
                                            .frame(width: 26, height: 26)
                                            .overlay(
                                                Circle().stroke(selectedInkHex == swatch.hex ? UsTwoPaperPalette.wine : Color.clear, lineWidth: 2.2)
                                                    .padding(-3)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Màu \(swatch.name)")
                                }
                                Spacer()
                                Button {
                                    Task { await undoLastStroke() }
                                } label: {
                                    Image(systemName: "arrow.uturn.backward")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(visibleStrokeMoves.isEmpty ? UsTwoPaperPalette.textSecondary.opacity(0.4) : UsTwoPaperPalette.textPrimary)
                                        .frame(width: 34, height: 34)
                                        .background(UsTwoPaperPalette.controlFill)
                                        .clipShape(Circle())
                                }
                                .disabled(visibleStrokeMoves.isEmpty)
                                .accessibilityLabel("Hoàn tác nét vẽ")

                                Button {
                                    Task { await clearCanvas() }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(visibleStrokeMoves.isEmpty ? UsTwoPaperPalette.textSecondary.opacity(0.4) : UsTwoTheme.statusDanger)
                                        .frame(width: 34, height: 34)
                                        .background(UsTwoPaperPalette.controlFill)
                                        .clipShape(Circle())
                                }
                                .disabled(visibleStrokeMoves.isEmpty)
                                .accessibilityLabel("Xóa toàn bộ nét vẽ")
                            }

                            HStack(spacing: 8) {
                                ForEach(brushSizes, id: \.label) { preset in
                                    let active = abs(brushWidth - preset.width) < 0.6
                                    Button {
                                        UsTwoHaptics.light()
                                        brushWidth = preset.width
                                    } label: {
                                        HStack(spacing: 5) {
                                            Circle()
                                                .fill(active ? Color.white : activeInkColor)
                                                .frame(width: preset.width + 3, height: preset.width + 3)
                                            Text(preset.label)
                                                .font(.caption.weight(.semibold))
                                        }
                                        .foregroundStyle(active ? Color.white : UsTwoPaperPalette.textPrimary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(active ? UsTwoPaperPalette.wine : UsTwoPaperPalette.controlFill)
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }

                                Spacer()

                                Button {
                                    Task {
                                        if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: "🔥", label: "Gần đúng rồi!") {
                                            session = updated
                                            showLiveToast("Đã báo gần đúng!")
                                        }
                                    }
                                } label: {
                                    Text("Gần đúng!")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoPaperPalette.wine)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(UsTwoPaperPalette.wineSoft)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    if !isDrawer && !isSolved {
                        HStack(spacing: 10) {
                            TextField("Nhập từ bạn đoán…", text: $guessInput)
                                .font(.body)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(UsTwoPaperPalette.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoPaperPalette.divider, lineWidth: 1))
                                .submitLabel(.send)
                                .onSubmit { Task { await checkGuess() } }

                            Button("Đoán") { Task { await checkGuess() } }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .frame(minHeight: UsTwoTheme.minTouchSize)
                                .background(UsTwoPaperPalette.wine)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .padding(.horizontal, 16)
                    }

                    if let roundResult {
                        Text(roundResult)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .padding(.horizontal, 16)
                    } else if isSolved {
                        Text("Chính xác! Từ bí mật là \"\(currentWord)\". Đổi vai để chơi vòng tiếp nhé!")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.sage)
                            .padding(.horizontal, 16)
                    }

                    GameLiveEmoteBar { emoji, label in
                        Task {
                            if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: emoji, label: label) {
                                session = updated
                                showLiveToast("Bạn: \(emoji) \(label)")
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        Button("Đổi vai cho vòng \(currentRound + 1)") {
                            Task { await swapRolesForNextRound() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .disabled(isUpdating)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                .padding(.top, 8)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Vẽ và đoán")
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .sheet(isPresented: $showCustomWordSheet) {
            NavigationStack {
                Form {
                    Section("Nhập từ bí mật cho \(env.partnerDisplayLabel) đoán") {
                        TextField("VD: Quán quen Hồ Tây", text: $customWordDraft)
                    }
                }
                .navigationTitle("Từ bí mật riêng")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Hủy") { showCustomWordSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Chọn từ này") {
                            let trimmed = customWordDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            showCustomWordSheet = false
                            Task { await setCustomWord(trimmed) }
                        }
                        .disabled(customWordDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.height(220)])
        }
        .task {
            await syncFromServer(isInitial: true)
            if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                session = pinged
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { break }
                if activePoints.isEmpty {
                    await syncFromServer(isInitial: false)
                    pingTick += 1
                    if pingTick % 8 == 0 {
                        if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                            session = pinged
                        }
                    }
                }
            }
        }
    }

    private func scoreChip(label: String, score: Int, tint: Color) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                .lineLimit(1)
            Text("\(score)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(tint)
                .clipShape(Capsule())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(UsTwoPaperPalette.surface)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(UsTwoPaperPalette.divider, lineWidth: 0.8))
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
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "draw_guess") {
            let wasSolved = session?.publicState["solved"] == "true"
            let roundChanged = !isInitial && s.roundNumber != lastObservedRound
            session = s
            lastObservedRound = s.roundNumber
            if roundChanged {
                roundResult = nil
                guessInput = ""
                showLiveToast("Sang vòng \(s.roundNumber)!")
            }
            if (s.publicState["word"] ?? "").isEmpty {
                let all = GamePromptBank.allDrawWords
                let word = all[(s.roundNumber - 1) % all.count]
                if let updated = try? await GameLiveSyncHelper.patchState(
                    env: env, session: s,
                    updates: ["word": word, "solved": "false", "last_guess": "", "hint_level": "0"]
                ) {
                    session = updated
                }
            }
            if !wasSolved && s.publicState["solved"] == "true" && !isInitial {
                UsTwoHaptics.success()
                showLiveToast("Đã đoán đúng \"\(currentWord)\"!")
            }
            if let gTs = s.publicState["last_guess_ts"], !gTs.isEmpty, gTs != lastSeenGuessTs {
                lastSeenGuessTs = gTs
                if !isInitial && isDrawer, let g = s.publicState["last_guess"], !g.isEmpty {
                    UsTwoHaptics.light()
                    showLiveToast("\(env.partnerDisplayLabel) đoán: \"\(g)\"")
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
            if let moves = try? await env.gateway.fetchGameMoves(sessionId: s.id, round: s.roundNumber) {
                strokeMoves = moves
            }
        }
    }

    private func pickAnotherWord(categoryId: String? = nil) async {
        guard let s = session else { return }
        let pool: [String] = {
            let cid = categoryId ?? selectedCategoryId
            if let cat = GamePromptBank.drawCategories.first(where: { $0.id == cid }) {
                return cat.words
            }
            return GamePromptBank.allDrawWords
        }()
        let nextWord = GameScoreHelper.nextNonRepeating(from: pool, excluding: currentWord)
        if let updated = try? await GameLiveSyncHelper.patchState(
            env: env, session: s,
            updates: ["word": nextWord, "solved": "false", "last_guess": "", "hint_level": "0"]
        ) {
            session = updated
            UsTwoHaptics.light()
        }
    }

    private func setCustomWord(_ word: String) async {
        guard let s = session else { return }
        if let updated = try? await GameLiveSyncHelper.patchState(
            env: env, session: s,
            updates: ["word": word, "solved": "false", "last_guess": "", "hint_level": "0"]
        ) {
            session = updated
            UsTwoHaptics.success()
            showLiveToast("Đã đặt từ bí mật mới!")
        }
    }

    private func revealNextHint() async {
        guard let s = session else { return }
        let nextLevel = min(2, hintLevel + 1)
        if let updated = try? await GameLiveSyncHelper.patchState(
            env: env, session: s,
            updates: ["hint_level": "\(nextLevel)"]
        ) {
            session = updated
            UsTwoHaptics.light()
            showLiveToast(nextLevel >= 2 ? "Đã mở gợi ý chữ cái đầu!" : "Đã hiện gợi ý số chữ!")
        }
    }

    private func undoLastStroke() async {
        guard let s = session, let last = visibleStrokeMoves.last else { return }
        var undone = hiddenMoveIndices
        undone.insert(last.moveIndex)
        let joined = undone.sorted().map(String.init).joined(separator: ",")
        UsTwoHaptics.light()
        if let updated = try? await GameLiveSyncHelper.patchState(
            env: env, session: s,
            updates: ["undone_r\(currentRound)": joined]
        ) {
            session = updated
        }
    }

    private func clearCanvas() async {
        guard let s = session, let maxIdx = strokeMoves.map(\.moveIndex).max() else { return }
        UsTwoHaptics.light()
        if let updated = try? await GameLiveSyncHelper.patchState(
            env: env, session: s,
            updates: ["clear_idx_r\(currentRound)": "\(maxIdx)"]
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
            payload: ["pts": encoded, "col": selectedInkHex, "w": String(format: "%.1f", brushWidth)]
        )
        await syncFromServer(isInitial: false)
    }

    private func checkGuess() async {
        guard let s = session else { return }
        UsTwoKeyboard.dismiss()
        let rawGuess = guessInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawGuess.isEmpty else { return }
        let ts = "\(Int(env.clock.now.timeIntervalSince1970 * 1000))"
        if GameTextNormalizer.isMatch(rawGuess, currentWord) {
            roundResult = "Chính xác! Từ bí mật là \"\(currentWord)\"."
            UsTwoHaptics.success()
            var patch: [String: String] = [
                "word": currentWord,
                "solved": "true",
                "last_guess": rawGuess,
                "last_guess_ts": ts
            ]
            let scoredKey = "draw_scored_r\(currentRound)"
            if s.publicState[scoredKey] != "1", let uid = env.activeUserId {
                patch[scoredKey] = "1"
                patch[GameScoreHelper.userScoreKey(prefix: "draw_score", userId: uid)] = "\(selfScore + 1)"
            }
            if let updated = try? await GameLiveSyncHelper.patchState(
                env: env, session: s, updates: patch, winnerUserId: env.activeUserId
            ) {
                session = updated
            }
        } else {
            let near = GameTextNormalizer.isNearMatch(guess: rawGuess, target: currentWord)
            roundResult = near ? "Gần đúng rồi! Thử đoán thêm chút nữa nhé." : "Chưa đúng rồi — thử đoán lại nhé!"
            UsTwoHaptics.light()
            if let updated = try? await GameLiveSyncHelper.patchState(
                env: env, session: s,
                updates: ["last_guess": rawGuess, "last_guess_ts": ts]
            ) {
                session = updated
            }
        }
        guessInput = ""
    }

    private func swapRolesForNextRound() async {
        guard let s = session, let couple = env.couple, let uid = env.activeUserId else { return }
        isUpdating = true
        defer { isUpdating = false }
        let currentDrawer = s.currentTurnUserId ?? s.createdBy ?? uid
        let nextDrawer = (currentDrawer == uid) ? couple.partnerId : uid
        let nextRound = s.roundNumber + 1
        let nextWord = GameScoreHelper.nextNonRepeating(from: GamePromptBank.allDrawWords, excluding: currentWord)
        if let updated = try? await GameLiveSyncHelper.patchState(
            env: env,
            session: s,
            updates: [
                "word": nextWord,
                "solved": "false",
                "last_guess": "",
                "last_guess_ts": "",
                "hint_level": "0"
            ],
            nextTurnUserId: nextDrawer,
            roundNumber: nextRound
        ) {
            session = updated
            lastObservedRound = nextRound
            strokeMoves = []
            guessInput = ""
            roundResult = nil
            UsTwoHaptics.light()
        }
    }
}

// MARK: - 4. Ai hiểu ai hơn — 36 Prompts + Diacritic-Free Match + Compatibility Score + Chat Link

struct KnowEachOtherGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var round = 1
    @State private var guess = ""
    @State private var reveal: GameRoundRevealDTO?
    @State private var isSubmitting = false
    @State private var submittedLocalNote: String?
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var pingTick = 0

    private var matchCount: Int { Int(session?.publicState["know_match"] ?? "0") ?? 0 }
    private var totalRevealed: Int { Int(session?.publicState["know_total"] ?? "0") ?? 0 }

    private var promptIndex: Int {
        if let raw = session?.publicState["prompt_idx_r\(round)"], let idx = Int(raw) {
            return idx % GamePromptBank.knowEachOtherPrompts.count
        }
        return (round - 1) % GamePromptBank.knowEachOtherPrompts.count
    }

    private var currentPrompt: String {
        GamePromptBank.knowEachOtherPrompts[promptIndex]
    }

    var body: some View {
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)
        let compatPct: Int = totalRevealed > 0 ? Int((Double(matchCount) / Double(totalRevealed) * 100.0).rounded()) : 0

        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Spacer()
                        GameLivePresencePill(
                            partnerName: env.partnerDisplayLabel,
                            partnerOnline: partnerInRoom,
                            liveToast: liveToast,
                            gameTitleForInvite: "Ai hiểu ai hơn"
                        ) {
                            Task {
                                let ok = await GameLiveSyncHelper.sendChatInvite(env: env, gameTitle: "Ai hiểu ai hơn")
                                showLiveToast(ok ? "Đã gửi lời mời vào Chat!" : "Chưa gửi được lời mời.")
                            }
                        }
                        Spacer()
                    }

                    HStack {
                        Text("Câu \(round) · \(GamePromptBank.knowEachOtherPrompts.count) chủ đề")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        Spacer()
                        if totalRevealed > 0 {
                            Label("Hợp nhau \(compatPct)% (\(matchCount)/\(totalRevealed))", systemImage: "heart.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(UsTwoPaperPalette.wineSoft)
                                .clipShape(Capsule())
                        }
                    }

                    Text(currentPrompt)
                        .font(UsTwoTheme.editorialTitle(23))
                        .foregroundStyle(UsTwoPaperPalette.textPrimary)

                    if let reveal, reveal.revealed {
                        let mine = reveal.selfPayload?["guess"] ?? guess
                        let theirs = reveal.partnerPayload?["guess"] ?? ""
                        let matched = GameTextNormalizer.isMatch(mine, theirs)

                        VStack(alignment: .leading, spacing: 12) {
                            if matched {
                                Label("Tâm đầu ý hợp!", systemImage: "sparkles")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(UsTwoTheme.sage)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Trả lời của \(env.selfDisplayLabel)")
                                    .font(.caption).foregroundStyle(UsTwoPaperPalette.textSecondary)
                                Text(mine).font(UsTwoTheme.editorialBody(17))
                            }
                            Divider().overlay(UsTwoPaperPalette.divider)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Trả lời của \(env.partnerDisplayLabel)")
                                    .font(.caption).foregroundStyle(UsTwoPaperPalette.wine)
                                Text(theirs).font(UsTwoTheme.editorialBody(17))
                            }
                        }
                        .usTwoCard(cornerRadius: 14)

                        HStack(spacing: 10) {
                            Button {
                                GameLiveSyncHelper.openTopicInChat(
                                    env: env,
                                    topicKey: "know-\(round)",
                                    summary: "Ai hiểu ai hơn: \"\(currentPrompt)\""
                                )
                            } label: {
                                Label("Nói tiếp trong Chat", systemImage: "bubble.left.and.bubble.right")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(UsTwoPaperPalette.wineSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            UsTwoPrimaryButton("Câu tiếp theo") {
                                nextQuestion()
                            }
                        }
                    } else if let mine = reveal?.selfPayload?["guess"], !mine.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Bạn đã trả lời: \"\(mine)\"")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                            Text("Đang chờ \(env.partnerDisplayLabel) trả lời câu \(round) để mở đối chiếu trực tiếp.")
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }
                        .usTwoCard(cornerRadius: 14)
                    } else {
                        TextField("Nhập câu trả lời của bạn…", text: $guess, axis: .vertical)
                            .font(.body)
                            .padding(.vertical, 8)
                        Divider().overlay(UsTwoPaperPalette.divider)

                        UsTwoPrimaryButton("Gửi câu trả lời", isLoading: isSubmitting) {
                            Task { await submitGuess() }
                        }
                        .disabled(isSubmitting || guess.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session == nil)

                        if let submittedLocalNote {
                            Text(submittedLocalNote)
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.textSecondary)
                        }

                        HStack {
                            Button("Đổi câu hỏi khác") {
                                Task { await shuffleCurrentPrompt() }
                            }
                            .font(.subheadline)
                            .foregroundStyle(UsTwoPaperPalette.textSecondary)
                            Spacer()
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
        .navigationTitle("Ai hiểu ai hơn")
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .task {
            await loadSession()
            if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                session = pinged
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1000))
                guard !Task.isCancelled else { break }
                await syncSessionAndReveal()
                pingTick += 1
                if pingTick % 6 == 0 {
                    if let pinged = await GameLiveSyncHelper.sendPresencePing(env: env, session: session) {
                        session = pinged
                    }
                }
            }
        }
        .onChange(of: round) { _, _ in
            Task { await refreshReveal() }
        }
    }

    private func showLiveToast(_ msg: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { liveToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if liveToast == msg { withAnimation(.easeOut(duration: 0.2)) { liveToast = nil } }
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
        let wasRevealed = reveal?.revealed == true
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "know_each_other") {
            session = s
            if reveal?.revealed != true {
                await refreshReveal()
                if !wasRevealed && reveal?.revealed == true {
                    UsTwoHaptics.success()
                    showLiveToast("Cả hai đã mở câu trả lời!")
                    await recordRevealScoreIfNeeded()
                }
            }
            let hasOwnGuess = !(reveal?.selfPayload?["guess"] ?? "").isEmpty
            if reveal?.revealed != true && !hasOwnGuess && s.roundNumber > round {
                round = s.roundNumber
                guess = ""
                submittedLocalNote = nil
                showLiveToast("Chuyển sang câu \(round)!")
            }
            if let emote = GameLiveSyncHelper.latestEmote(
                from: s, selfId: env.activeUserId,
                partnerName: env.partnerDisplayLabel, selfName: env.selfDisplayLabel
            ), emote.id != lastSeenEmoteId {
                lastSeenEmoteId = emote.id
                if !emote.isSelf {
                    UsTwoHaptics.light()
                    showLiveToast(emote.text)
                }
            }
        }
    }

    private func recordRevealScoreIfNeeded() async {
        guard let s = session, let reveal, reveal.revealed else { return }
        let scoredKey = "know_scored_r\(round)"
        guard s.publicState[scoredKey] != "1" else { return }
        let mine = reveal.selfPayload?["guess"] ?? ""
        let theirs = reveal.partnerPayload?["guess"] ?? ""
        let matched = GameTextNormalizer.isMatch(mine, theirs)
        let nextTotal = totalRevealed + 1
        let nextMatch = matchCount + (matched ? 1 : 0)
        if let updated = try? await GameLiveSyncHelper.patchState(env: env, session: s, updates: [
            scoredKey: "1",
            "know_total": "\(nextTotal)",
            "know_match": "\(nextMatch)"
        ]) {
            session = updated
        }
    }

    private func refreshReveal() async {
        guard let s = session else { return }
        reveal = try? await env.gateway.fetchGameRoundReveal(sessionId: s.id, round: round)
    }

    private func submitGuess() async {
        guard let s = session, !isSubmitting else { return }
        UsTwoKeyboard.dismiss()
        let trimmed = guess.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            _ = try await env.gateway.submitGameMove(sessionId: s.id, round: round, moveIndex: 1, payload: ["guess": trimmed])
            UsTwoHaptics.medium()
            await refreshReveal()
            if reveal?.revealed == true {
                submittedLocalNote = nil
                await recordRevealScoreIfNeeded()
            } else {
                submittedLocalNote = "Đã gửi — cùng mở ngay khi \(env.partnerDisplayLabel) trả lời."
            }
        } catch {
            submittedLocalNote = "Chưa gửi được: \(error.localizedDescription)"
        }
    }

    private func shuffleCurrentPrompt() async {
        guard let s = session else { return }
        let total = GamePromptBank.knowEachOtherPrompts.count
        let nextIdx = (promptIndex + Int.random(in: 1..<total)) % total
        UsTwoHaptics.light()
        if let updated = try? await GameLiveSyncHelper.patchState(
            env: env, session: s,
            updates: ["prompt_idx_r\(round)": "\(nextIdx)"]
        ) {
            session = updated
        }
    }

    private func nextQuestion() {
        let nextRound = max(round + 1, session?.roundNumber ?? (round + 1))
        round = nextRound
        guess = ""
        reveal = nil
        submittedLocalNote = nil
        if let s = session, nextRound > s.roundNumber {
            Task {
                if let updated = try? await GameLiveSyncHelper.patchState(env: env, session: s, roundNumber: nextRound) {
                    session = updated
                }
            }
        }
    }
}
