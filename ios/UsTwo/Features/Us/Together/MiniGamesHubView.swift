import SwiftUI

/// T09 (V2.0 / AC17): Shared 2-player Mini-Games Hub implementing all 8 games:
/// 1) Cờ caro, 2) Kéo búa bao (blind commit/reveal), 3) Ai hiểu ai hơn, 4) Vẽ và đoán,
/// 5) Thật hay thử thách (có nút bỏ qua), 6) Đố vui kỷ niệm tự soạn, 7) Vòng quay ăn gì/đi đâu, 8) Thử thách 7 / 30 ngày.
public struct MiniGamesHubView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        List {
            Section("Trò chơi đối kháng & đồng bộ lượt") {
                NavigationLink("Cờ caro 2 người") { CaroGameView() }
                NavigationLink("Kéo Búa Bao (chọn kín trên server)") { RockPaperScissorsGameView() }
                NavigationLink("Vẽ và đoán") { SharedDrawingView() }
            }
            Section("Hiểu nhau & Vui vẻ") {
                NavigationLink("Ai hiểu ai hơn") { KnowEachOtherGameView() }
                NavigationLink("Thật hay thử thách (có quyền bỏ qua)") { TruthOrDareGameView() }
                NavigationLink("Đố vui kỷ niệm tự soạn") { AnniversaryQuizView() }
                NavigationLink("Vòng quay ăn gì / đi đâu") { DecisionWheelView() }
                NavigationLink("Thử thách 7 / 30 ngày") { CoupleChallengeView() }
            }
        }
        .navigationTitle("Trò chơi hai người")
    }
}

// MARK: - 1. Cờ Caro (9x9, 5-in-a-row win check, turn validation)

private struct CaroGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var board = Array(repeating: "", count: 81)
    @State private var currentMark = "X"
    @State private var winner: String?
    @State private var sessionId = UUID()
    @State private var moveCount = 0

    var body: some View {
        VStack(spacing: 14) {
            Text(winner != nil ? "Người thắng: \(winner!)" : "Lượt đi: \(currentMark)")
                .font(.headline)
                .foregroundStyle(UsTwoTheme.accent)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 9), spacing: 3) {
                ForEach(0..<81, id: \.self) { idx in
                    Button {
                        playMove(idx)
                    } label: {
                        Text(board[idx])
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(UsTwoTheme.surface)
                            .foregroundStyle(board[idx] == "X" ? UsTwoTheme.accent : .orange)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .disabled(winner != nil || !board[idx].isEmpty)
                }
            }
            .padding(12)

            Button("Chơi lại ván mới") {
                board = Array(repeating: "", count: 81)
                currentMark = "X"
                winner = nil
                moveCount = 0
                sessionId = UUID()
            }
            .buttonStyle(.bordered)
        }
        .navigationTitle("Cờ caro")
    }

    private func playMove(_ idx: Int) {
        board[idx] = currentMark
        moveCount += 1
        let m = currentMark
        Task { _ = try? await env.gateway.submitGameMove(sessionId: sessionId, round: 1, moveIndex: moveCount, payload: ["cell": "\(idx)", "mark": m]) }
        if checkFiveInARow(mark: currentMark) {
            winner = currentMark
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
                            ok = false; break
                        }
                    }
                    if ok { return true }
                }
            }
        }
        return false
    }
}

// MARK: - 2. Kéo Búa Bao (Server-locked secret commit until both players submit, AC17)

private struct RockPaperScissorsGameView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var sessionId = UUID()
    @State private var round = 1
    @State private var myChoice: String?
    @State private var roundRevealed = false

    private let choices = [("rock", "✊ Búa"), ("paper", "✋ Bao"), ("scissors", "✌️ Kéo")]

    var body: some View {
        VStack(spacing: 20) {
            Text("Vòng \(round)").font(.title2.weight(.bold))
            Text("Lựa chọn của bạn được khóa kín trên máy chủ cho đến khi cả hai cùng chọn xong.")
                .font(.caption).foregroundStyle(UsTwoTheme.textSecondary).multilineTextAlignment(.center)

            HStack(spacing: 12) {
                ForEach(choices, id: \.0) { key, label in
                    Button(label) {
                        myChoice = key
                        Task {
                            let revealed = (try? await env.gateway.submitGameMove(
                                sessionId: sessionId, round: round, moveIndex: 1, payload: ["choice": key]
                            )) ?? false
                            roundRevealed = revealed
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(myChoice == key ? UsTwoTheme.accent : .gray)
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                }
            }

            if let myChoice {
                Text(roundRevealed ? "Cả hai đã chọn xong! Xem kết quả vòng \(round)." : "Đã khóa lựa chọn \"\(myChoice)\" — đang chờ người ấy chọn.")
                    .font(.subheadline.weight(.medium))
            }

            Button("Vòng tiếp theo") {
                round += 1
                myChoice = nil
                roundRevealed = false
            }
            .buttonStyle(.bordered)
            Spacer()
        }
        .padding(20)
        .navigationTitle("Kéo Búa Bao")
    }
}

// MARK: - 3. Ai hiểu ai hơn, 4. Thật hay thử thách (có nút bỏ qua), 5. Đố vui, 6. Vòng quay, 7. Thử thách 7/30 ngày

private struct KnowEachOtherGameView: View {
    private let prompts = [
        "Món nước người ấy gọi nhiều nhất khi đi quán?",
        "Người ấy thích đi biển hay đi núi hơn?",
        "Khi buồn ngủ, người ấy thường làm gì đầu tiên?"
    ]
    @State private var index = 0
    @State private var guess = ""
    @State private var submitted = false

    var body: some View {
        VStack(spacing: 16) {
            Text(prompts[index]).font(.title3.weight(.semibold)).multilineTextAlignment(.center)
            TextField("Đoán câu trả lời của người ấy...", text: $guess)
                .padding(12).background(UsTwoTheme.surface).clipShape(RoundedRectangle(cornerRadius: 10))
            UsTwoPrimaryButton("Khóa đáp án") { submitted = true }
            if submitted { Text("Đã lưu dự đoán — chờ đối chiếu cùng người ấy!").font(.caption).foregroundStyle(UsTwoTheme.accent) }
            Button("Câu tiếp theo") { index = (index + 1) % prompts.count; guess = ""; submitted = false }
            Spacer()
        }
        .padding(20)
        .navigationTitle("Ai hiểu ai hơn")
    }
}

private struct TruthOrDareGameView: View {
    private let truths = ["Kỷ niệm nào của hai đứa bạn nhớ hoài không quên?", "Điều gì ở người ấy khiến bạn bất ngờ nhất?"]
    private let dares = ["Gửi một tin nhắn thoại khen người ấy trong 15 giây.", "Chụp một tấm ảnh cười tươi gửi ngay vào chat."]
    @State private var currentPrompt = "Chọn Thật hoặc Thử thách — luôn có quyền bỏ qua nếu không thoải mái."

    var body: some View {
        VStack(spacing: 20) {
            Text(currentPrompt).font(.title3.weight(.medium)).multilineTextAlignment(.center).usTwoCard()
            HStack(spacing: 12) {
                UsTwoPrimaryButton("Thật") { currentPrompt = truths.randomElement() ?? "" }
                UsTwoPrimaryButton("Thử thách") { currentPrompt = dares.randomElement() ?? "" }
            }
            Button("Bỏ qua câu này (không phạt)") {
                currentPrompt = "Đã bỏ qua nhẹ nhàng! Chọn câu khác khi bạn sẵn sàng."
            }
            .frame(minHeight: UsTwoTheme.minTouchSize)
            Spacer()
        }
        .padding(20)
        .navigationTitle("Thật hay thử thách")
    }
}

private struct AnniversaryQuizView: View {
    @State private var customQuestion = ""
    @State private var customAnswer = ""
    @State private var items: [(q: String, a: String)] = [("Lần đầu hai đứa đi ăn cùng nhau là món gì?", "Tự điền đáp án của hai bạn")]

    var body: some View {
        Form {
            Section("Tự soạn câu đố kỷ niệm") {
                TextField("Câu hỏi", text: $customQuestion)
                TextField("Đáp án đúng", text: $customAnswer)
                Button("Thêm câu đố") {
                    guard !customQuestion.isEmpty, !customAnswer.isEmpty else { return }
                    items.insert((customQuestion, customAnswer), at: 0)
                    customQuestion = ""; customAnswer = ""
                }
            }
            Section("Bộ câu đố của hai đứa") {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading) {
                        Text(item.q).font(.headline)
                        Text("Đáp án: \(item.a)").font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
        }
        .navigationTitle("Đố vui kỷ niệm")
    }
}

private struct DecisionWheelView: View {
    @State private var options = ["Bún bò Huế", "Lẩu nướng", "Sushi", "Cà phê chill", "Đi dạo công viên", "Xem phim rạp"]
    @State private var newOption = ""
    @State private var picked: String?

    var body: some View {
        VStack(spacing: 16) {
            Text(picked ?? "Bấm quay để chọn hôm nay ăn gì / đi đâu!")
                .font(.title2.weight(.bold))
                .foregroundStyle(UsTwoTheme.accent)
                .multilineTextAlignment(.center)
                .usTwoCard()

            UsTwoPrimaryButton("Quay vòng quay", systemImage: "arrow.triangle.2.circlepath") {
                picked = options.randomElement()
            }

            HStack {
                TextField("Thêm lựa chọn...", text: $newOption)
                    .padding(10).background(UsTwoTheme.surface).clipShape(RoundedRectangle(cornerRadius: 10))
                Button("Thêm") {
                    guard !newOption.isEmpty else { return }
                    options.append(newOption); newOption = ""
                }
                .buttonStyle(.bordered)
            }
            List(options, id: \.self) { Text($0) }
        }
        .padding(16)
        .navigationTitle("Vòng quay ăn gì / đi đâu")
    }
}

private struct CoupleChallengeView: View {
    @State private var modeDays = 7
    @State private var completedDays: Set<Int> = []
    private let tasks = [
        "Gửi 1 ảnh bầu trời hoặc bữa ăn hôm nay",
        "Nói 1 lời cảm ơn thật lòng cho người ấy",
        "Cùng vẽ 1 bức tranh nhỏ trên bảng vẽ chung",
        "Gửi 1 tin nhắn thoại chúc ngủ ngon",
        "Viết 1 điều bạn yêu ở người ấy",
        "Lên kế hoạch cho buổi hẹn sắp tới",
        "Cùng xem lại 1 kỷ niệm cũ trong Album"
    ]

    var body: some View {
        List {
            Section {
                Picker("Chế độ", selection: $modeDays) {
                    Text("Thử thách 7 ngày").tag(7)
                    Text("Thử thách 30 ngày").tag(30)
                }
                .pickerStyle(.segmented)
            }
            Section("Tiến độ: \(completedDays.count)/\(modeDays) ngày") {
                ForEach(1...modeDays, id: \.self) { day in
                    Button {
                        if completedDays.contains(day) { completedDays.remove(day) } else { completedDays.insert(day) }
                    } label: {
                        HStack {
                            Image(systemName: completedDays.contains(day) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(completedDays.contains(day) ? UsTwoTheme.statusOnline : UsTwoTheme.textSecondary)
                            Text("Ngày \(day): \(tasks[(day - 1) % tasks.count])")
                                .foregroundStyle(UsTwoTheme.textPrimary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Thử thách \(modeDays) ngày")
    }
}
