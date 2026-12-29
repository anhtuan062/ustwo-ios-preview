import SwiftUI

/// V11 — Trò chơi hai người Realtime & Tương tác trực tiếp
/// - Cả 8 trò chơi đều đồng bộ thời gian thực giữa 2 máy kèm chỉ báo đối phương trong phòng,
///   thanh cảm xúc thả trực tiếp (🔥 😂 ❤️ 😮 👏 👀), bảng điểm và phản hồi rung tức thì.
public struct MiniGamesHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var lastGameKey: String = ""

    private var lastGameStorageKey: String {
        "ustwo.last_game_key.\(env.couple?.id.uuidString ?? "local")"
    }

    private struct GameCardMeta: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let badge: String
        let tint: Color
    }

    private let games: [GameCardMeta] = [
        GameCardMeta(id: "caro", title: "Cờ caro XO", subtitle: "Bàn 9×9 · Theo lượt", icon: "grid", badge: "Trực tiếp", tint: UsTwoTheme.accent),
        GameCardMeta(id: "rps", title: "Kéo búa bao", subtitle: "Mở kín cùng lúc", icon: "hand.raised.fill", badge: "Trực tiếp", tint: UsTwoTheme.sage),
        GameCardMeta(id: "draw_guess", title: "Vẽ và đoán", subtitle: "Nét vẽ hiện ngay", icon: "scribble.variable", badge: "Tương tác", tint: UsTwoTheme.honey),
        GameCardMeta(id: "know", title: "Ai hiểu ai hơn", subtitle: "Đoán ý đối chiếu", icon: "heart.text.square.fill", badge: "Cùng mở", tint: UsTwoTheme.accent),
        GameCardMeta(id: "tod", title: "Thật hay thử thách", subtitle: "Theo lượt 2 người", icon: "bubble.left.and.bubble.right.fill", badge: "Vui nhộn", tint: UsTwoTheme.sage),
        GameCardMeta(id: "quiz", title: "Đố vui kỷ niệm", subtitle: "Tự soạn đồng bộ", icon: "questionmark.circle.fill", badge: "Kỷ niệm", tint: UsTwoTheme.honey),
        GameCardMeta(id: "wheel", title: "Vòng quay hẹn hò", subtitle: "Quay chung & chốt lịch", icon: "dial.medium.fill", badge: "Trực tiếp", tint: UsTwoTheme.accent),
        GameCardMeta(id: "challenge", title: "Thử thách 7 · 30 ngày", subtitle: "Đánh dấu mỗi ngày", icon: "checklist", badge: "Đồng hành", tint: UsTwoTheme.sage)
    ]

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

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
                            NavigationLink {
                                destinationForKey(game.id)
                                    .onAppear {
                                        lastGameKey = game.id
                                        UserDefaults.standard.set(game.id, forKey: lastGameStorageKey)
                                    }
                            } label: {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Image(systemName: game.icon)
                                            .font(.title3.weight(.semibold))
                                            .foregroundStyle(game.tint)
                                            .frame(width: 38, height: 38)
                                            .background(game.tint.opacity(0.14))
                                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                        Spacer()
                                        Text(game.badge)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(game.tint)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(game.tint.opacity(0.12))
                                            .clipShape(Capsule())
                                    }

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(game.title)
                                            .font(UsTwoTheme.editorialTitle(16.5))
                                            .foregroundStyle(UsTwoTheme.textPrimary)
                                            .lineLimit(1)
                                        Text(game.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .usTwoCard(cornerRadius: 16, padding: 14)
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
    }

    @ViewBuilder
    private var continueLastGameCard: some View {
        NavigationLink {
            destinationForKey(lastGameKey)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(UsTwoTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tiếp tục ván gần nhất")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Text(titleForKey(lastGameKey))
                        .font(UsTwoTheme.editorialTitle(19))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                }
                Spacer()
                Text("Vào ngay")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.onAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(UsTwoTheme.accent)
                    .clipShape(Capsule())
            }
            .usTwoCard(cornerRadius: 16, padding: 14)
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
        games.first(where: { $0.id == key })?.title ?? "Trò chơi"
    }
}

// MARK: - Shared Realtime Presence, Live Emote Reactions & Helpers

private enum GameLiveSyncHelper {
    static let quickEmotes: [(emoji: String, label: String)] = [
        ("🔥", "Hay quá"),
        ("😂", "Khó nha"),
        ("❤️", "Cố lên"),
        ("😮", "Ồ"),
        ("👏", "Đỉnh"),
        ("👀", "Nhanh nào")
    ]

    static func mergedState(from session: GameSessionDTO?, updates: [String: String]) -> [String: String] {
        var dict = session?.publicState ?? [:]
        for (k, v) in updates {
            dict[k] = v
        }
        return dict
    }

    static func isPartnerInRoom(session: GameSessionDTO?, partnerId: UUID?, now: Date) -> Bool {
        guard let session, let partnerId,
              let raw = session.publicState["ping_\(partnerId.uuidString.lowercased())"],
              let ts = Double(raw) else { return false }
        return abs(now.timeIntervalSince1970 - ts) <= 14.0
    }

    static func latestEmote(from session: GameSessionDTO?, selfId: UUID?, partnerName: String, selfName: String) -> (id: String, text: String, isSelf: Bool)? {
        guard let session,
              let ts = session.publicState["emote_ts"], !ts.isEmpty,
              let text = session.publicState["emote_text"], !text.isEmpty else { return nil }
        let sender = session.publicState["emote_sender"] ?? ""
        let isSelf = (selfId?.uuidString.lowercased() == sender.lowercased())
        let who = isSelf ? selfName : partnerName
        return (id: ts, text: "\(who): \(text)", isSelf: isSelf)
    }

    @MainActor
    static func sendPresencePing(env: AppEnvironment, session: GameSessionDTO?) async -> GameSessionDTO? {
        guard let s = session, let uid = env.activeUserId else { return session }
        let key = "ping_\(uid.uuidString.lowercased())"
        let ts = String(Int(env.clock.now.timeIntervalSince1970))
        let merged = mergedState(from: s, updates: [key: ts])
        return try? await env.gateway.updateGameState(
            sessionId: s.id,
            publicState: merged,
            nextTurnUserId: nil,
            roundNumber: nil,
            winnerUserId: nil,
            status: nil
        )
    }

    @MainActor
    static func sendEmote(env: AppEnvironment, session: GameSessionDTO?, emoji: String, label: String) async -> GameSessionDTO? {
        guard let s = session, let uid = env.activeUserId else { return session }
        let ts = "\(Int(env.clock.now.timeIntervalSince1970 * 1000))"
        let merged = mergedState(from: s, updates: [
            "emote_ts": ts,
            "emote_sender": uid.uuidString.lowercased(),
            "emote_text": "\(emoji) \(label)",
            "ping_\(uid.uuidString.lowercased())": String(Int(env.clock.now.timeIntervalSince1970))
        ])
        UsTwoHaptics.light()
        return try? await env.gateway.updateGameState(
            sessionId: s.id,
            publicState: merged,
            nextTurnUserId: nil,
            roundNumber: nil,
            winnerUserId: nil,
            status: nil
        )
    }
}

private struct GameLivePresencePill: View {
    let partnerName: String
    let partnerOnline: Bool
    let liveToast: String?

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
                Text("Đồng bộ trực tiếp cùng \(partnerName)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(UsTwoPaperPalette.textSecondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(UsTwoPaperPalette.controlFill)
            .clipShape(Capsule())

            if let liveToast {
                Text(liveToast)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6)
                    .background(UsTwoPaperPalette.wine)
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.10), radius: 5, y: 2)
                    .transition(.scale(scale: 0.88).combined(with: .opacity))
            }
        }
    }
}

private struct GameLiveEmoteBar: View {
    let onSend: (String, String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(GameLiveSyncHelper.quickEmotes, id: \.emoji) { item in
                    Button {
                        onSend(item.emoji, item.label)
                    } label: {
                        HStack(spacing: 4) {
                            Text(item.emoji)
                                .font(.system(size: 14))
                            Text(item.label)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(UsTwoTheme.surface)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - 1. Cờ Caro XO — Realtime 0.9s + Winning Line Highlight + Live Scoreboard + Emotes

private struct CaroGameView: View {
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

    private var scoreX: Int { Int(session?.publicState["score_x"] ?? "0") ?? 0 }
    private var scoreO: Int { Int(session?.publicState["score_o"] ?? "0") ?? 0 }

    private var winningLine: (mark: String, cells: Set<Int>)? {
        let current = board
        if let xCells = findFiveInARow(board: current, mark: "X") { return ("X", xCells) }
        if let oCells = findFiveInARow(board: current, mark: "O") { return ("O", oCells) }
        return nil
    }

    private var winnerMark: String? { winningLine?.mark }

    private var isDraw: Bool { winnerMark == nil && !board.contains("") }

    private var isMyTurn: Bool {
        guard let session, let uid = env.activeUserId else { return false }
        guard winnerMark == nil && !isDraw else { return false }
        let activeTurnId = session.currentTurnUserId ?? session.createdBy
        return activeTurnId == uid
    }

    private var turnStatusText: String {
        if let w = winnerMark {
            let winnerName = (w == myMark) ? env.selfDisplayLabel : env.partnerDisplayLabel
            return "\(winnerName) thắng ván này!"
        }
        if isDraw { return "Ván cờ hòa!" }
        if isLoading && session == nil { return "Đang tải bàn cờ" }
        return isMyTurn ? "Lượt của bạn · Quân \(myMark)" : "Chờ \(env.partnerDisplayLabel) đi quân \(partnerMark)"
    }

    var body: some View {
        let grid = board
        let lastIdx = lastMoveIndex
        let myTurn = isMyTurn
        let winCells = winningLine?.cells ?? []
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    GameLivePresencePill(partnerName: env.partnerDisplayLabel, partnerOnline: partnerInRoom, liveToast: liveToast)

                    // Live Scoreboard & Turn Indicator
                    HStack(spacing: 10) {
                        roleScorePill(name: env.selfDisplayLabel, mark: myMark, score: myMark == "X" ? scoreX : scoreO, active: myTurn)
                        Text("vs")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        roleScorePill(name: env.partnerDisplayLabel, mark: partnerMark, score: partnerMark == "X" ? scoreX : scoreO, active: !myTurn && winnerMark == nil && !isDraw)
                    }
                    .padding(.horizontal, 14)

                    Text(turnStatusText)
                        .font(UsTwoTheme.editorialTitle(21))
                        .foregroundStyle(winnerMark != nil || myTurn ? UsTwoTheme.accent : UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .padding(.horizontal, 16)
                    }

                    Toggle("Chạm 2 bước tránh bấm nhầm ô", isOn: $confirmBeforePlace)
                        .font(.caption)
                        .tint(UsTwoTheme.accent)
                        .padding(.horizontal, 16)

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
                                Text(displayMark)
                                    .font(.subheadline.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(
                                        isWinCell ? UsTwoTheme.accent :
                                        (isPending ? UsTwoTheme.accentSoft : UsTwoTheme.surface)
                                    )
                                    .foregroundStyle(
                                        isWinCell ? UsTwoTheme.onAccent :
                                        (displayMark == "X" ? UsTwoTheme.accent : UsTwoTheme.sage)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(isWinCell || isLast || isPending ? UsTwoTheme.accent : UsTwoTheme.divider, lineWidth: isWinCell || isLast || isPending ? 1.8 : 0.8)
                                    )
                            }
                            .disabled(!myTurn || isSubmitting || !cellVal.isEmpty)
                        }
                    }
                    .padding(.horizontal, 12)
                    .opacity(myTurn || winnerMark != nil || isDraw ? 1.0 : 0.82)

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

                    // Live Interactive Reaction Bar
                    GameLiveEmoteBar { emoji, label in
                        Task {
                            if let updated = await GameLiveSyncHelper.sendEmote(env: env, session: session, emoji: emoji, label: label) {
                                session = updated
                                showLiveToast("Bạn: \(emoji) \(label)")
                            }
                        }
                    }
                    .padding(.top, 2)

                    HStack(spacing: 16) {
                        if !myTurn && winnerMark == nil && !isDraw {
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
                                    .foregroundStyle(UsTwoTheme.accent)
                            }
                            .frame(minHeight: 40)
                        }

                        Button("Chơi ván mới") {
                            Task { await resetBoard() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(Capsule())
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .navigationTitle("Cờ caro XO")
        .navigationBarTitleDisplayMode(.inline)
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
                .foregroundStyle(mark == "X" ? UsTwoTheme.accent : UsTwoTheme.sage)
            Text(name)
                .font(.caption.weight(active ? .semibold : .regular))
                .foregroundStyle(UsTwoTheme.textPrimary)
                .lineLimit(1)
            Text("\(score)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(active ? UsTwoTheme.onAccent : UsTwoTheme.textSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(active ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                .clipShape(Capsule())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(active ? UsTwoTheme.accentSoft : UsTwoTheme.surface)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(active ? UsTwoTheme.accent : UsTwoTheme.divider, lineWidth: active ? 1.3 : 0.8))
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
            if let w = winnerMark, !hasScoredCurrentWin, let s = session {
                hasScoredCurrentWin = true
                UsTwoHaptics.success()
                let nextX = scoreX + (w == "X" ? 1 : 0)
                let nextO = scoreO + (w == "O" ? 1 : 0)
                let merged = GameLiveSyncHelper.mergedState(from: s, updates: [
                    "score_x": "\(nextX)",
                    "score_o": "\(nextO)"
                ])
                if let updated = try? await env.gateway.updateGameState(
                    sessionId: s.id,
                    publicState: merged,
                    nextTurnUserId: nil,
                    roundNumber: nil,
                    winnerUserId: env.activeUserId,
                    status: nil
                ) {
                    session = updated
                }
            }
        } catch {
            errorMessage = "Chưa đi được nước này: \(error.localizedDescription)"
            await syncFromServer(isInitial: false)
        }
    }

    private func resetBoard() async {
        guard let coupleId = env.couple?.id else { return }
        isSubmitting = true
        pendingCellIndex = nil
        errorMessage = nil
        let keepScoreX = "\(scoreX)"
        let keepScoreO = "\(scoreO)"
        defer { isSubmitting = false }
        do {
            let fresh = try await env.gateway.resetGameSession(coupleId: coupleId, gameType: "caro")
            let restored = GameLiveSyncHelper.mergedState(from: fresh, updates: [
                "score_x": keepScoreX,
                "score_o": keepScoreO
            ])
            let saved = (try? await env.gateway.updateGameState(
                sessionId: fresh.id,
                publicState: restored,
                nextTurnUserId: nil,
                roundNumber: nil,
                winnerUserId: nil,
                status: nil
            )) ?? fresh
            session = saved
            moves = []
            lastSeenMoveCount = 0
            hasScoredCurrentWin = false
            UsTwoHaptics.light()
        } catch {
            errorMessage = "Chưa tạo được ván mới: \(error.localizedDescription)"
        }
    }

    private func findFiveInARow(board: [String], mark: String) -> Set<Int>? {
        let n = 9
        let dirs = [(1, 0), (0, 1), (1, 1), (1, -1)]
        for r in 0..<n {
            for c in 0..<n where board[r * n + c] == mark {
                for (dr, dc) in dirs {
                    var cells: Set<Int> = [r * n + c]
                    for k in 1..<5 {
                        let nr = r + dr * k, nc = c + dc * k
                        if nr < 0 || nr >= n || nc < 0 || nc >= n || board[nr * n + nc] != mark {
                            break
                        }
                        cells.insert(nr * n + nc)
                    }
                    if cells.count == 5 { return cells }
                }
            }
        }
        return nil
    }
}

// MARK: - 2. Kéo Búa Bao — Realtime 0.9s + Synced Round & Scoreboard + Live Emotes

private struct RockPaperScissorsGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var round = 1
    @State private var myChoice: String?
    @State private var reveal: GameRoundRevealDTO?
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var pingTick = 0

    private let choices = [
        ("scissors", "Kéo", "scissors"),
        ("rock", "Búa", "circle.hexagonpath"),
        ("paper", "Bao", "doc.fill")
    ]

    private var selfScore: Int {
        guard let uid = env.activeUserId else { return 0 }
        return Int(session?.publicState["rps_score_\(uid.uuidString.lowercased())"] ?? "0") ?? 0
    }

    private var partnerScore: Int {
        guard let pid = env.couple?.partnerId else { return 0 }
        return Int(session?.publicState["rps_score_\(pid.uuidString.lowercased())"] ?? "0") ?? 0
    }

    var body: some View {
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    GameLivePresencePill(partnerName: env.partnerDisplayLabel, partnerOnline: partnerInRoom, liveToast: liveToast)

                    // Live Scoreboard
                    HStack(spacing: 16) {
                        VStack(spacing: 2) {
                            Text(env.selfDisplayLabel).font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                            Text("\(selfScore)").font(UsTwoTheme.editorialDisplay(26)).monospacedDigit().foregroundStyle(UsTwoTheme.accent)
                        }
                        .frame(maxWidth: .infinity)
                        Text("Vòng \(round)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(Capsule())
                        VStack(spacing: 2) {
                            Text(env.partnerDisplayLabel).font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                            Text("\(partnerScore)").font(UsTwoTheme.editorialDisplay(26)).monospacedDigit().foregroundStyle(UsTwoTheme.sage)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .usTwoCard(cornerRadius: 16, padding: 14)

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
                                .frame(maxWidth: .infinity, minHeight: 88)
                                .background(selected ? UsTwoTheme.accent : UsTwoTheme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(selected ? UsTwoTheme.accent : UsTwoTheme.divider, lineWidth: 1.2)
                                )
                                .scaleEffect(selected ? 1.03 : 1.0)
                            }
                            .disabled(myChoice != nil || isSubmitting || session == nil)
                        }
                    }

                    if let reveal, reveal.revealed {
                        let mine = reveal.selfPayload?["choice"] ?? myChoice ?? ""
                        let theirs = reveal.partnerPayload?["choice"] ?? ""
                        VStack(spacing: 12) {
                            Text(outcomeText(mine: mine, theirs: theirs))
                                .font(UsTwoTheme.editorialTitle(22))
                                .foregroundStyle(UsTwoTheme.accent)
                            HStack {
                                VStack(spacing: 2) {
                                    Text(env.selfDisplayLabel).font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                                    Text(labelVi(mine)).font(.headline)
                                }
                                Spacer()
                                Text("VS").font(.caption.weight(.bold)).foregroundStyle(UsTwoTheme.textSecondary)
                                Spacer()
                                VStack(spacing: 2) {
                                    Text(env.partnerDisplayLabel).font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                                    Text(labelVi(theirs)).font(.headline)
                                }
                            }
                            .padding(.horizontal, 12)
                        }
                        .usTwoCard(cornerRadius: 16)

                        UsTwoPrimaryButton("Vòng tiếp theo") {
                            Task { await advanceToNextRound() }
                        }
                    } else if let myChoice {
                        VStack(spacing: 10) {
                            Text("Đã khóa \(labelVi(myChoice)) · Đang chờ \(env.partnerDisplayLabel) chọn")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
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
                                    .foregroundStyle(UsTwoTheme.accent)
                            }
                        }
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
                }
                .padding(20)
            }
        }
        .navigationTitle("Kéo búa bao")
        .navigationBarTitleDisplayMode(.inline)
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
            session = s
            // G04: Server increments round_number as soon as 2nd player submits.
            // Check current round's reveal FIRST so player 1 never misses the reveal result!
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
           let updated = try? await env.gateway.updateGameState(
               sessionId: s.id, publicState: nil, nextTurnUserId: nil, roundNumber: nextRound, winnerUserId: nil, status: nil
           ) {
            session = updated
        }
        UsTwoHaptics.light()
    }

    private func labelVi(_ code: String) -> String {
        switch code {
        case "scissors": return "Kéo ✌️"
        case "rock": return "Búa ✊"
        case "paper": return "Bao ✋"
        default: return code
        }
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
                if didSelfWin(mine: mine, theirs: theirs), let uid = env.activeUserId {
                    let scoredKey = "rps_scored_r\(round)"
                    if s.publicState[scoredKey] != "1" {
                        let scoreKey = "rps_score_\(uid.uuidString.lowercased())"
                        let nextScore = selfScore + 1
                        let merged = GameLiveSyncHelper.mergedState(from: s, updates: [
                            scoreKey: "\(nextScore)",
                            scoredKey: "1"
                        ])
                        if let updated = try? await env.gateway.updateGameState(
                            sessionId: s.id, publicState: merged, nextTurnUserId: nil, roundNumber: nil, winnerUserId: uid, status: nil
                        ) {
                            session = updated
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 3. Vẽ và đoán — Realtime 0.7s Strokes + 4 Ink Colors + Live Guesses + Hints

private struct DrawAndGuessGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var strokeMoves: [GameMoveRecord] = []
    @State private var activePoints: [NormalizedPoint] = []
    @State private var selectedInkHex = "301A16"
    @State private var brushWidth: Double = 4.0
    @State private var guessInput = ""
    @State private var roundResult: String?
    @State private var isUpdating = false
    @State private var lastSeenEmoteId = ""
    @State private var lastSeenGuessTs = ""
    @State private var liveToast: String?
    @State private var pingTick = 0

    private let inkSwatches: [(hex: String, color: Color)] = [
        ("301A16", Color(red: 0.19, green: 0.10, blue: 0.09)),
        ("8B1125", Color(red: 0.55, green: 0.07, blue: 0.15)),
        ("4A6B53", Color(red: 0.29, green: 0.42, blue: 0.33)),
        ("C48A34", Color(red: 0.77, green: 0.54, blue: 0.20))
    ]

    private let secretWords = ["Cà phê sữa đá", "Mèo ngủ", "Hoàng hôn", "Xe đạp", "Bát phở", "Bông hoa", "Ô che mưa", "Bánh mì", "Biển xanh", "Trà sữa"]

    private var currentRound: Int { session?.roundNumber ?? 1 }

    private var isDrawer: Bool {
        guard let session, let uid = env.activeUserId else { return true }
        return (session.currentTurnUserId ?? session.createdBy) == uid
    }

    private var currentWord: String {
        let saved = session?.publicState["word"] ?? ""
        return saved.isEmpty ? secretWords[(currentRound - 1) % secretWords.count] : saved
    }

    private var isSolved: Bool { session?.publicState["solved"] == "true" }

    private var lastLiveGuessText: String? {
        let g = session?.publicState["last_guess"] ?? ""
        return g.isEmpty ? nil : g
    }

    private var decodedStrokes: [(pts: [NormalizedPoint], color: Color, width: CGFloat)] {
        strokeMoves.compactMap { rec in
            guard let raw = rec.payload["pts"] else { return nil }
            let pts = raw.split(separator: ";").compactMap { pair -> NormalizedPoint? in
                let xy = pair.split(separator: ",")
                guard xy.count == 2, let x = Double(xy[0]), let y = Double(xy[1]) else { return nil }
                return NormalizedPoint(x: x, y: y)
            }
            guard !pts.isEmpty else { return nil }
            let hex = rec.payload["col"] ?? "301A16"
            let color = inkSwatches.first(where: { $0.hex == hex })?.color ?? UsTwoTheme.textPrimary
            let w = CGFloat(Double(rec.payload["w"] ?? "4.0") ?? 4.0)
            return (pts: pts, color: color, width: w)
        }
    }

    var body: some View {
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)
        let activeInkColor = inkSwatches.first(where: { $0.hex == selectedInkHex })?.color ?? UsTwoTheme.textPrimary

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 10) {
                GameLivePresencePill(partnerName: env.partnerDisplayLabel, partnerOnline: partnerInRoom, liveToast: liveToast)

                HStack {
                    if isDrawer {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Vòng \(currentRound) · Bạn vẽ")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            Text("Từ bí mật: \(currentWord)")
                                .font(UsTwoTheme.editorialTitle(19))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                        Spacer()
                        if strokeMoves.isEmpty && !isSolved {
                            Button("Đổi từ") { Task { await pickAnotherWord() } }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(UsTwoTheme.accentSoft)
                                .clipShape(Capsule())
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Vòng \(currentRound) · Bạn đoán")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                            Text(isSolved ? "Chính xác: \(currentWord)" : "Đang xem \(env.partnerDisplayLabel) vẽ trực tiếp")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        Spacer()
                    }
                }
                .padding(.horizontal, 16)

                // Live Canvas
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(UsTwoTheme.surface)
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                        Canvas { ctx, size in
                            for stroke in decodedStrokes {
                                draw(points: stroke.pts, color: stroke.color, width: stroke.width, in: &ctx, size: size)
                            }
                            if !activePoints.isEmpty {
                                draw(points: activePoints, color: activeInkColor, width: CGFloat(brushWidth), in: &ctx, size: size)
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

                        if isDrawer, let lastGuess = lastLiveGuessText, !isSolved {
                            Text("\(env.partnerDisplayLabel) đoán: \"\(lastGuess)\"")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(UsTwoTheme.accentSoft.opacity(0.95))
                                .clipShape(Capsule())
                                .padding(10)
                        }
                    }
                }
                .padding(.horizontal, 16)

                // Ink & Hint Controls for Drawer
                if isDrawer && !isSolved {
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
                                        Circle().stroke(selectedInkHex == swatch.hex ? UsTwoTheme.accent : Color.clear, lineWidth: 2.5)
                                            .padding(-3)
                                    )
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
                                .foregroundStyle(UsTwoTheme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(UsTwoTheme.accentSoft)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 18)
                }

                if !isDrawer && !isSolved {
                    HStack(spacing: 10) {
                        TextField("Nhập từ bạn đoán", text: $guessInput)
                            .font(.body)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(UsTwoTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                        Button("Đoán") { Task { await checkGuess() } }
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
                    .foregroundStyle(UsTwoTheme.accent)
                    .disabled(isUpdating)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }
            .padding(.top, 6)
        }
        .navigationTitle("Vẽ và đoán")
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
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
            session = s
            if (s.publicState["word"] ?? "").isEmpty {
                let word = secretWords[(s.roundNumber - 1) % secretWords.count]
                let merged = GameLiveSyncHelper.mergedState(from: s, updates: ["word": word, "solved": "false", "last_guess": ""])
                if let updated = try? await env.gateway.updateGameState(
                    sessionId: s.id, publicState: merged, nextTurnUserId: nil, roundNumber: nil, winnerUserId: nil, status: nil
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

    private func pickAnotherWord() async {
        guard let s = session else { return }
        let idx = (secretWords.firstIndex(of: currentWord) ?? 0) + 1
        let nextWord = secretWords[idx % secretWords.count]
        let merged = GameLiveSyncHelper.mergedState(from: s, updates: ["word": nextWord, "solved": "false", "last_guess": ""])
        if let updated = try? await env.gateway.updateGameState(
            sessionId: s.id, publicState: merged, nextTurnUserId: nil, roundNumber: nil, winnerUserId: nil, status: nil
        ) {
            session = updated
            UsTwoHaptics.light()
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

    private func normalizeGuess(_ text: String) -> String {
        text
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func checkGuess() async {
        guard let s = session else { return }
        UsTwoKeyboard.dismiss()
        let rawGuess = guessInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawGuess.isEmpty else { return }
        let ts = "\(Int(env.clock.now.timeIntervalSince1970 * 1000))"
        let normGuess = normalizeGuess(rawGuess)
        let normTarget = normalizeGuess(currentWord)
        if normGuess == normTarget {
            roundResult = "Chính xác! Từ bí mật là \"\(currentWord)\"."
            UsTwoHaptics.success()
            let merged = GameLiveSyncHelper.mergedState(from: s, updates: [
                "word": currentWord, "solved": "true", "last_guess": rawGuess, "last_guess_ts": ts
            ])
            if let updated = try? await env.gateway.updateGameState(
                sessionId: s.id, publicState: merged, nextTurnUserId: nil, roundNumber: nil, winnerUserId: env.activeUserId, status: nil
            ) {
                session = updated
            }
        } else {
            let guessTokens = Set(normGuess.split(separator: " ").map(String.init))
            let targetTokens = Set(normTarget.split(separator: " ").map(String.init))
            let isNearMatch = !guessTokens.isDisjoint(with: targetTokens)
                || (normGuess.count >= 3 && (normTarget.contains(normGuess) || normGuess.contains(normTarget)))
            roundResult = isNearMatch ? "Gần đúng rồi! Thử đoán thêm chút nữa nhé." : "Chưa đúng rồi — thử đoán lại nhé!"
            UsTwoHaptics.light()
            let merged = GameLiveSyncHelper.mergedState(from: s, updates: [
                "last_guess": rawGuess, "last_guess_ts": ts
            ])
            if let updated = try? await env.gateway.updateGameState(
                sessionId: s.id, publicState: merged, nextTurnUserId: nil, roundNumber: nil, winnerUserId: nil, status: nil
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
        let nextWord = secretWords[(nextRound - 1) % secretWords.count]
        let merged = GameLiveSyncHelper.mergedState(from: s, updates: [
            "word": nextWord, "solved": "false", "last_guess": "", "last_guess_ts": ""
        ])
        if let updated = try? await env.gateway.updateGameState(
            sessionId: s.id, publicState: merged, nextTurnUserId: nextDrawer, roundNumber: nextRound, winnerUserId: nil, status: nil
        ) {
            session = updated
            strokeMoves = []
            guessInput = ""
            roundResult = nil
            UsTwoHaptics.light()
        }
    }

    private func draw(points: [NormalizedPoint], color: Color, width: CGFloat, in ctx: inout GraphicsContext, size: CGSize) {
        guard let first = points.first else { return }
        var p = Path()
        p.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
        for pt in points.dropFirst() {
            p.addLine(to: CGPoint(x: pt.x * size.width, y: pt.y * size.height))
        }
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

// MARK: - 4. Ai hiểu ai hơn — Realtime 1.0s + Blind Reveal + Live Emotes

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
    @State private var isSubmitting = false
    @State private var submittedLocalNote: String?
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var pingTick = 0

    var body: some View {
        let prompt = prompts[(round - 1) % prompts.count]
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Spacer()
                        GameLivePresencePill(partnerName: env.partnerDisplayLabel, partnerOnline: partnerInRoom, liveToast: liveToast)
                        Spacer()
                    }

                    Text("Câu \(round)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    Text(prompt)
                        .font(UsTwoTheme.editorialTitle(23))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    if let reveal, reveal.revealed {
                        let mine = reveal.selfPayload?["guess"] ?? guess
                        let theirs = reveal.partnerPayload?["guess"] ?? ""
                        let exactMatch = !mine.isEmpty && mine.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == theirs.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

                        VStack(alignment: .leading, spacing: 12) {
                            if exactMatch {
                                Label("Tâm đầu ý hợp!", systemImage: "sparkles")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(UsTwoTheme.sage)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Trả lời của \(env.selfDisplayLabel)")
                                    .font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                                Text(mine).font(UsTwoTheme.editorialBody(17))
                            }
                            Divider().overlay(UsTwoTheme.divider)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Trả lời của \(env.partnerDisplayLabel)")
                                    .font(.caption).foregroundStyle(UsTwoTheme.accent)
                                Text(theirs).font(UsTwoTheme.editorialBody(17))
                            }
                        }
                        .usTwoCard(cornerRadius: 14)
                    } else if let mine = reveal?.selfPayload?["guess"], !mine.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Bạn đã trả lời: \"\(mine)\"")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Text("Đang chờ \(env.partnerDisplayLabel) trả lời câu \(round) để mở đối chiếu trực tiếp.")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        .usTwoCard(cornerRadius: 14)
                    } else {
                        TextField("Nhập câu trả lời của bạn", text: $guess, axis: .vertical)
                            .font(.body)
                            .padding(.vertical, 8)
                        Divider().overlay(UsTwoTheme.divider)

                        UsTwoPrimaryButton("Gửi câu trả lời", isLoading: isSubmitting) {
                            Task { await submitGuess() }
                        }
                        .disabled(isSubmitting || guess.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || session == nil)

                        if let submittedLocalNote {
                            Text(submittedLocalNote)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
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

                    HStack {
                        Button("Bỏ qua câu này") { nextQuestion() }
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        Spacer()
                        Button("Câu tiếp theo") { nextQuestion() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    .padding(.top, 4)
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
            // G07: Fetch reveal for current `round` FIRST before jumping to s.roundNumber
            // so the 1st player sees the revealed answers before tapping "Câu tiếp theo".
            if reveal?.revealed != true {
                await refreshReveal()
                if !wasRevealed && reveal?.revealed == true {
                    UsTwoHaptics.success()
                    showLiveToast("Cả hai đã mở câu trả lời!")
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
            submittedLocalNote = reveal?.revealed == true ? nil : "Đã gửi — cùng mở ngay khi \(env.partnerDisplayLabel) trả lời."
        } catch {
            submittedLocalNote = "Chưa gửi được: \(error.localizedDescription)"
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
                if let updated = try? await env.gateway.updateGameState(
                    sessionId: s.id, publicState: nil, nextTurnUserId: nil, roundNumber: nextRound, winnerUserId: nil, status: nil
                ) {
                    session = updated
                }
            }
        }
    }
}

// MARK: - 5. Thật hay thử thách — Realtime 1.0s + Interactive Complete & Emotes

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
    @State private var isUpdatingTurn = false
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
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

    var body: some View {
        let activeName = isMyTurn ? env.selfDisplayLabel : env.partnerDisplayLabel
        let nextName = isMyTurn ? env.partnerDisplayLabel : env.selfDisplayLabel
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    GameLivePresencePill(partnerName: env.partnerDisplayLabel, partnerOnline: partnerInRoom, liveToast: liveToast)

                    Text(isMyTurn ? "Lượt của bạn · \(activeName)" : "Đang là lượt của \(activeName)")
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

                            Button("Bỏ qua nhẹ nhàng") {
                                Task { await pickPrompt(kind: "", text: "Đã bỏ qua nhẹ nhàng. Chọn câu khác hoặc chuyển lượt khi sẵn sàng.") }
                            }
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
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
                            .foregroundStyle(UsTwoTheme.textSecondary)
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

    private func pickPrompt(kind: String, text: String) async {
        guard let s = session, !isUpdatingTurn else { return }
        isUpdatingTurn = true
        defer { isUpdatingTurn = false }
        UsTwoHaptics.light()
        let merged = GameLiveSyncHelper.mergedState(from: s, updates: ["kind": kind, "prompt": text])
        if let updated = try? await env.gateway.updateGameState(
            sessionId: s.id, publicState: merged, nextTurnUserId: nil, roundNumber: nil, winnerUserId: nil, status: nil
        ) {
            session = updated
        }
    }

    private func passTurnToPartner() async {
        guard let s = session, let couple = env.couple, !isUpdatingTurn else { return }
        isUpdatingTurn = true
        defer { isUpdatingTurn = false }
        UsTwoHaptics.success()
        let merged = GameLiveSyncHelper.mergedState(from: s, updates: [
            "kind": "",
            "prompt": "Đến lượt \(env.partnerDisplayLabel) chọn Thật hoặc Thử thách."
        ])
        if let updated = try? await env.gateway.updateGameState(
            sessionId: s.id, publicState: merged, nextTurnUserId: couple.partnerId, roundNumber: s.roundNumber + 1, winnerUserId: nil, status: nil
        ) {
            session = updated
        }
    }
}

// MARK: - 6. Đố vui kỷ niệm — Realtime 1.5s Sync + Live Score

private struct AnniversaryQuizView: View {
    @Environment(AppEnvironment.self) private var env
    struct QuizItem: Identifiable, Codable, Equatable {
        let id: UUID
        let question: String
        let answer: String
    }

    @State private var session: GameSessionDTO?
    @State private var mode = 0
    @State private var items: [QuizItem] = [
        QuizItem(id: UUID(), question: "Quán cà phê quen của hai đứa ở đâu?", answer: "Hồ Tây"),
        QuizItem(id: UUID(), question: "Món ăn đầu tiên hai đứa đi ăn cùng nhau là gì?", answer: "Lẩu")
    ]
    @State private var playIndex = 0
    @State private var userGuess = ""
    @State private var showAnswer = false
    @State private var correctCount = 0

    @State private var draftQ = ""
    @State private var draftA = ""
    @State private var pendingDeleteQuizItem: QuizItem?
    @State private var quizSyncError: String?

    var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            VStack(spacing: 0) {
                Picker("Chế độ", selection: $mode) {
                    Text("Chơi · Đúng \(correctCount)").tag(0)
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
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .task {
            await loadFromServer()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1800))
                if !Task.isCancelled && mode == 0 {
                    await loadFromServer()
                }
            }
        }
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

                    TextField("Nhập câu trả lời của bạn", text: $userGuess)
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
                            let matched = userGuess.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == current.answer.lowercased()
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
                .padding(20)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var authorView: some View {
        Form {
            Section("Thêm câu đố mới · tự đồng bộ hai máy") {
                if let quizSyncError {
                    Text(quizSyncError)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                }
                TextField("Câu hỏi", text: $draftQ)
                TextField("Đáp án đúng", text: $draftA)
                Button("Thêm vào bộ câu đố") {
                    let q = draftQ.trimmingCharacters(in: .whitespacesAndNewlines)
                    let a = draftA.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !q.isEmpty, !a.isEmpty else { return }
                    items.insert(QuizItem(id: UUID(), question: q, answer: a), at: 0)
                    draftQ = ""
                    draftA = ""
                    UsTwoKeyboard.dismiss()
                    UsTwoHaptics.light()
                    Task { await saveToServer() }
                }
                .foregroundStyle(UsTwoTheme.accent)
            }
            Section("Danh sách đã soạn · \(items.count)") {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.question).font(.body)
                        Text("Đáp án: \(item.answer)")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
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

    private func loadFromServer() async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "anniversary_quiz") {
            session = s
            if let raw = s.publicState["quiz_json"], let data = raw.data(using: .utf8),
               let decoded = try? JSONDecoder().decode([QuizItem].self, from: data) {
                items = decoded
            }
        }
    }

    private func saveToServer(rollbackOnError backup: [QuizItem]? = nil) async {
        guard let s = session,
              let data = try? JSONEncoder().encode(items),
              let str = String(data: data, encoding: .utf8) else { return }
        let merged = GameLiveSyncHelper.mergedState(from: s, updates: ["quiz_json": str])
        do {
            session = try await env.gateway.updateGameState(
                sessionId: s.id, publicState: merged, nextTurnUserId: nil, roundNumber: nil, winnerUserId: nil, status: nil
            )
            quizSyncError = nil
        } catch {
            if let backup { items = backup }
            quizSyncError = "Chưa lưu được bộ câu đố: \(error.localizedDescription)"
        }
    }
}

// MARK: - 7. Vòng quay hẹn hò — Animated Spin + Realtime Synced Result + Local Reminder

private struct DecisionWheelView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var options = ["Bún bò Huế", "Lẩu nướng", "Cà phê Hồ Tây", "Đi dạo công viên", "Xem phim rạp", "Sushi"]
    @State private var picked: String?
    @State private var lastPickerName: String?
    @State private var isSpinning = false
    @State private var showEditSheet = false
    @State private var newOption = ""
    @State private var scheduledNotice: String?
    @State private var pendingScheduleTitle: String?
    @State private var isScheduling = false
    @State private var lastSpinTs = ""
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?
    @State private var pingTick = 0

    var body: some View {
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    GameLivePresencePill(partnerName: env.partnerDisplayLabel, partnerOnline: partnerInRoom, liveToast: liveToast)

                    VStack(spacing: 10) {
                        Text(isSpinning ? "Đang quay" : (picked == nil ? "Hôm nay đi đâu, ăn gì?" : "Kết quả vòng quay"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        Text(picked ?? "Chạm nút bên dưới để quay chung")
                            .font(UsTwoTheme.editorialDisplay(picked == nil ? 23 : 30))
                            .foregroundStyle(picked == nil ? UsTwoTheme.textPrimary : UsTwoTheme.accent)
                            .multilineTextAlignment(.center)
                            .scaleEffect(isSpinning ? 1.06 : 1.0)
                            .animation(.easeInOut(duration: 0.1), value: picked)
                        if let picker = lastPickerName, !isSpinning {
                            Text("Vừa quay bởi \(picker)")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 154)
                    .usTwoCard(cornerRadius: 18, padding: 20)

                    UsTwoPrimaryButton(isSpinning ? "Đang quay" : (picked == nil ? "Quay ngay" : "Quay lại"), isLoading: isSpinning) {
                        Task { await spinWheelAnimated() }
                    }
                    .disabled(options.isEmpty || isSpinning)

                    if let picked, !isSpinning {
                        Button {
                            pendingScheduleTitle = picked
                        } label: {
                            HStack(spacing: 6) {
                                if isScheduling { ProgressView().controlSize(.small).tint(UsTwoTheme.accent) }
                                Text(isScheduling ? "Đang thêm vào lịch…" : "Chốt lịch \"\(picked)\" vào Lịch chung")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoTheme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                        }
                        .disabled(isScheduling)
                    }

                    if let scheduledNotice {
                        Text(scheduledNotice)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.sage)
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
        .confirmationDialog(
            "Chốt vào Lịch chung?",
            isPresented: Binding(
                get: { pendingScheduleTitle != nil },
                set: { if !$0 { pendingScheduleTitle = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Thêm vào Lịch chung") {
                if let target = pendingScheduleTitle {
                    pendingScheduleTitle = nil
                    Task { await schedulePickedOption(target) }
                }
            }
            Button("Hủy", role: .cancel) { pendingScheduleTitle = nil }
        } message: {
            if let target = pendingScheduleTitle {
                Text("Sẽ tạo sự kiện \"\(target)\" trong Lịch chung sau 4 giờ nữa kèm nhắc nhở.")
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Sửa lựa chọn") { showEditSheet = true }
                    .foregroundStyle(UsTwoTheme.accent)
            }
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
                            .foregroundStyle(UsTwoTheme.accent)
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
                .navigationTitle("Sửa lựa chọn")
                .navigationBarTitleDisplayMode(.inline)
                .usTwoKeyboardDismissToolbar(label: "Ẩn")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Xong") { showEditSheet = false } }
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

    private func spinWheelAnimated() async {
        guard !options.isEmpty else { return }
        isSpinning = true
        scheduledNotice = nil
        let pool = options
        let finalChoice: String = {
            if pool.count > 1, let prev = picked {
                return pool.filter { $0 != prev }.randomElement() ?? pool[0]
            }
            return pool.randomElement() ?? pool[0]
        }()

        for step in 0..<10 {
            picked = pool[step % pool.count]
            UsTwoHaptics.light()
            try? await Task.sleep(for: .milliseconds(70 + step * 18))
        }
        picked = finalChoice
        lastPickerName = env.selfDisplayLabel
        isSpinning = false
        UsTwoHaptics.success()

        if let s = session {
            let ts = "\(Int(env.clock.now.timeIntervalSince1970 * 1000))"
            lastSpinTs = ts
            let merged = GameLiveSyncHelper.mergedState(from: s, updates: [
                "last_picked": finalChoice,
                "last_picker": env.selfDisplayLabel,
                "last_spin_ts": ts
            ])
            if let updated = try? await env.gateway.updateGameState(
                sessionId: s.id, publicState: merged, nextTurnUserId: nil, roundNumber: nil, winnerUserId: nil, status: nil
            ) {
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
        let merged = GameLiveSyncHelper.mergedState(from: s, updates: ["options_json": str])
        _ = try? await env.gateway.updateGameState(
            sessionId: s.id, publicState: merged, nextTurnUserId: nil, roundNumber: nil, winnerUserId: nil, status: nil
        )
    }

    private func schedulePickedOption(_ title: String) async {
        guard let cid = env.couple?.id, !isScheduling else { return }
        isScheduling = true
        defer { isScheduling = false }
        let start = env.clock.now.addingTimeInterval(3600 * 4)
        let ev = CalendarEventItem(
            id: UUID(),
            title: title,
            notes: "Chốt từ Vòng quay hẹn hò",
            placeName: title,
            startsAt: start,
            endsAt: start.addingTimeInterval(7200),
            eventKind: "date",
            rsvpStatus: "accepted",
            timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        )
        do {
            try await env.gateway.addCalendarEvent(coupleId: cid, event: ev)
            _ = await env.notificationService.scheduleCalendarEventReminder(event: ev)
            scheduledNotice = "Đã thêm \"\(title)\" vào Lịch chung và hẹn thông báo nhắc."
            UsTwoHaptics.success()
        } catch {
            scheduledNotice = "Chưa thêm được vào Lịch chung: \(error.localizedDescription)"
        }
    }
}

// MARK: - 8. Thử thách 7 / 30 ngày — Realtime 1.8s Sync + Live Emotes

private struct CoupleChallengeView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var session: GameSessionDTO?
    @State private var modeDays = 7
    @State private var pendingSwitchMode: Int?
    @State private var completed7: Set<Int> = []
    @State private var completed30: Set<Int> = []
    @State private var challengeError: String?
    @State private var lastSeenEmoteId = ""
    @State private var liveToast: String?

    private let tasks = [
        "Chụp một tấm ảnh bầu trời hoặc góc bàn hôm nay",
        "Gửi một lời cảm ơn ngắn cho người ấy",
        "Cùng vẽ một nét nhỏ trên Bảng vẽ chung",
        "Gửi lời chúc ngủ ngon bằng tin nhắn thoại",
        "Viết một điều nhỏ bạn thích ở người ấy",
        "Chọn một quán mới cho buổi hẹn cuối tuần",
        "Xem lại một tấm ảnh cũ trong Album chung"
    ]

    private var activeCompleted: Set<Int> { modeDays == 7 ? completed7 : completed30 }

    private var todayDayNumber: Int { min(modeDays, max(1, activeCompleted.count + 1)) }

    var body: some View {
        let partnerInRoom = GameLiveSyncHelper.isPartnerInRoom(session: session, partnerId: env.couple?.partnerId, now: env.clock.now)

        ZStack {
            UsTwoTheme.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Spacer()
                        GameLivePresencePill(partnerName: env.partnerDisplayLabel, partnerOnline: partnerInRoom, liveToast: liveToast)
                        Spacer()
                    }

                    HStack(spacing: 10) {
                        modePill(days: 7, label: "7 ngày · \(completed7.count)/7")
                        modePill(days: 30, label: "30 ngày · \(completed30.count)/30")
                    }

                    if let challengeError {
                        Text(challengeError)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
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
        .task {
            await loadProgress(isInitial: true)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1800))
                if !Task.isCancelled {
                    await loadProgress(isInitial: false)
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
                .foregroundStyle(selected ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(selected ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func toggleDay(_ day: Int) {
        let backup7 = completed7
        let backup30 = completed30
        UsTwoHaptics.success()
        if modeDays == 7 {
            if completed7.contains(day) { completed7.remove(day) } else { completed7.insert(day) }
        } else {
            if completed30.contains(day) { completed30.remove(day) } else { completed30.insert(day) }
        }
        Task { await saveProgress(backup7: backup7, backup30: backup30) }
    }

    private func loadProgress(isInitial: Bool) async {
        guard let cid = env.couple?.id else { return }
        if let s = try? await env.gateway.getOrCreateGameSession(coupleId: cid, gameType: "challenge_7") {
            session = s
            let prevCount = completed7.count + completed30.count
            if let s7 = s.publicState["done_7"] {
                completed7 = Set(s7.split(separator: ",").compactMap { Int($0) })
            }
            if let s30 = s.publicState["done_30"] {
                completed30 = Set(s30.split(separator: ",").compactMap { Int($0) })
            }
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

    private func saveProgress(backup7: Set<Int>, backup30: Set<Int>) async {
        guard let s = session else { return }
        let d7 = completed7.sorted().map(String.init).joined(separator: ",")
        let d30 = completed30.sorted().map(String.init).joined(separator: ",")
        let merged = GameLiveSyncHelper.mergedState(from: s, updates: ["done_7": d7, "done_30": d30])
        do {
            session = try await env.gateway.updateGameState(
                sessionId: s.id, publicState: merged, nextTurnUserId: nil, roundNumber: nil, winnerUserId: nil, status: nil
            )
            challengeError = nil
        } catch {
            completed7 = backup7
            completed30 = backup30
            challengeError = "Chưa lưu được tiến độ thử thách: \(error.localizedDescription)"
        }
    }
}
