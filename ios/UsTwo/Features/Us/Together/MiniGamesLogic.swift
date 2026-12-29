import SwiftUI

// MARK: - Vietnamese Text Normalizer & Hints (Shared across Games + Unit Tests)

public enum GameTextNormalizer {
    public static func normalize(_ text: String) -> String {
        let collapsed = text
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func isMatch(_ lhs: String, _ rhs: String) -> Bool {
        let a = normalize(lhs)
        let b = normalize(rhs)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a == b
    }

    public static func isNearMatch(guess: String, target: String) -> Bool {
        let normGuess = normalize(guess)
        let normTarget = normalize(target)
        guard !normGuess.isEmpty, !normTarget.isEmpty, normGuess != normTarget else { return false }
        let guessTokens = Set(normGuess.split(separator: " ").map(String.init))
        let targetTokens = Set(normTarget.split(separator: " ").map(String.init))
        if !guessTokens.isDisjoint(with: targetTokens) { return true }
        return normGuess.count >= 3 && (normTarget.contains(normGuess) || normGuess.contains(normTarget))
    }

    /// Generates a hangman-style hint for a Vietnamese phrase.
    /// - level 0: word count & underscores (e.g. `"_ _  _ _ _  (2 từ)"`)
    /// - level 1+: reveals the first letter of each word (e.g. `"C_  p_ _  (2 từ)"`)
    public static func wordHint(for word: String, revealFirstLetters: Bool) -> String {
        let tokens = word
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !tokens.isEmpty else { return "" }
        let masked = tokens.map { token -> String in
            let chars = Array(token)
            guard let first = chars.first else { return "" }
            if revealFirstLetters {
                let tail = String(repeating: "_", count: max(0, chars.count - 1))
                return "\(first)\(tail)"
            } else {
                return String(repeating: "_", count: chars.count)
            }
        }.joined(separator: "  ")
        return "\(masked) (\(tokens.count) từ)"
    }
}

// MARK: - Score, Progress & Non-Repeating Selection Helpers

public enum GameScoreHelper {
    public static func userScoreKey(prefix: String, userId: UUID) -> String {
        "\(prefix)_\(userId.uuidString.lowercased())"
    }

    public static func score(
        for userId: UUID?,
        in state: [String: String],
        prefix: String,
        legacyKey: String? = nil
    ) -> Int {
        if let userId, let raw = state[userScoreKey(prefix: prefix, userId: userId)], let val = Int(raw) {
            return val
        }
        if let legacyKey, let raw = state[legacyKey], let val = Int(raw) {
            return val
        }
        return 0
    }

    /// Returns the first day in `1...total` that has not yet been completed, or `nil` when all days are completed.
    public static func nextIncompleteDay(total: Int, completed: Set<Int>) -> Int? {
        guard total > 0 else { return nil }
        for day in 1...total where !completed.contains(day) {
            return day
        }
        return nil
    }

    /// Picks a random item from `pool` excluding `current` whenever `pool` has more than one distinct option.
    public static func nextNonRepeating(from pool: [String], excluding current: String?) -> String {
        guard !pool.isEmpty else { return "" }
        if let current {
            let candidates = pool.filter { $0 != current }
            if let picked = candidates.randomElement() {
                return picked
            }
        }
        return pool.randomElement() ?? pool[0]
    }
}

// MARK: - Smooth Quadratic Bézier Stroke Builder (Shared by Draw&Guess + SharedDrawingView)

public enum SmoothStrokePath {
    public static func path(points: [NormalizedPoint], in size: CGSize) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        let start = CGPoint(x: first.x * size.width, y: first.y * size.height)
        if points.count == 1 {
            path.addEllipse(in: CGRect(x: start.x - 1, y: start.y - 1, width: 2, height: 2))
            return path
        }
        path.move(to: start)
        if points.count == 2 {
            let second = CGPoint(x: points[1].x * size.width, y: points[1].y * size.height)
            path.addLine(to: second)
            return path
        }
        for idx in 1..<points.count {
            let prev = CGPoint(x: points[idx - 1].x * size.width, y: points[idx - 1].y * size.height)
            let curr = CGPoint(x: points[idx].x * size.width, y: points[idx].y * size.height)
            let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
            path.addQuadCurve(to: mid, control: prev)
        }
        if let last = points.last {
            path.addLine(to: CGPoint(x: last.x * size.width, y: last.y * size.height))
        }
        return path
    }
}

// MARK: - Curated Vietnamese Content Bank

public enum GamePromptBank {
    public struct DrawCategory: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let words: [String]
    }

    public static let drawCategories: [DrawCategory] = [
        DrawCategory(id: "food", title: "Đồ ăn & Uống", words: [
            "Cà phê sữa đá", "Bát phở", "Bánh mì", "Trà sữa", "Lẩu nướng", "Bánh sinh nhật",
            "Que kem", "Bánh chưng", "Trà chanh", "Bánh xèo", "Bún đậu", "Quả dưa hấu"
        ]),
        DrawCategory(id: "date", title: "Hẹn hò & Kỷ niệm", words: [
            "Hoàng hôn", "Biển xanh", "Rạp chiếu phim", "Bó hoa hồng", "Nhẫn đôi", "Đèn lồng",
            "Ô che mưa", "Ghế đá công viên", "Bức thư tay", "Bữa tối nến", "Vòng đu quay", "Cắm trại"
        ]),
        DrawCategory(id: "animal", title: "Động vật", words: [
            "Mèo ngủ", "Cún con", "Gấu trúc", "Chim cánh cụt", "Cá heo", "Thỏ trắng",
            "Bướm bay", "Rùa biển", "Cú mèo", "Vịt vàng", "Hươu cao cổ", "Sóc nâu"
        ]),
        DrawCategory(id: "daily", title: "Đời thường", words: [
            "Xe đạp", "Bông hoa", "Tai nghe", "Máy ảnh", "Đám mây", "Cầu vồng",
            "Đồng hồ", "Đôi giày", "Cuốn sách", "Ngôi nhà nhỏ", "Khinh khí cầu", "Cây xương rồng"
        ])
    ]

    public static var allDrawWords: [String] {
        drawCategories.flatMap(\.words)
    }

    public static let knowEachOtherPrompts: [String] = [
        "Món nước thường gọi nhất khi đi quán là gì?",
        "Đi biển hay đi núi để nghỉ cuối tuần?",
        "Khi mệt mỏi, điều gì giúp thấy nhẹ lòng nhanh nhất?",
        "Thể loại phim thích xem cùng nhau nhất?",
        "Nếu có 1 ngày hoàn toàn tự do, muốn đi đâu đầu tiên?",
        "Món ăn khuya không bao giờ từ chối được?",
        "Buổi sáng thích dậy sớm ngắm bình minh hay ngủ nướng?",
        "Mùa nào trong năm khiến người ấy thấy dễ chịu nhất?",
        "Địa điểm du lịch mơ ước muốn hai đứa cùng đi nhất?",
        "Khi giận dỗi, điều gì giúp làm lành nhanh nhất?",
        "Bài hát nghe đi nghe lại gần đây là gì?",
        "Thích nuôi mèo, nuôi chó hay cả hai?",
        "Món quà nhỏ bất ngờ nào sẽ làm người ấy cười ngay lập tức?",
        "Đi ăn thích gọi nhiều món chia nhau hay mỗi người một phần?",
        "Thói quen đáng yêu nhất của đối phương là gì?",
        "Khi đi siêu thị, món đầu tiên hay bỏ vào giỏ là gì?",
        "Cuối tuần lý tưởng: ở nhà nấu ăn hay ra ngoài dạo phố?",
        "Màu sắc yêu thích nhất trên quần áo hoặc đồ dùng?",
        "Trà sữa ít đường, không đường hay ngọt béo?",
        "Thích nhắn tin dài hay gọi điện nghe giọng hơn?",
        "Món tráng miệng tủ sau bữa tối?",
        "Nỗi sợ nhỏ xíu mà chỉ hai đứa mới biết?",
        "Nếu trúng vé máy bay miễn phí, chọn bay đi đâu ngay?",
        "Kiểu thời tiết thích nhất để đi hẹn hò?",
        "Việc nhà nào đối phương làm giỏi hoặc thích làm nhất?",
        "Hương thơm yêu thích (cà phê, mưa, hoa, bánh nướng…)?",
        "Khoảnh khắc trong ngày thích được ôm nhất?",
        "Thích nhận ảnh selfie ngố hay ảnh phong cảnh đời thường?",
        "Nếu mở một quán nhỏ chung, hai đứa sẽ bán gì?",
        "Thứ luôn mang theo trong túi mỗi khi ra đường?",
        "Khi vui quá mức, người ấy thường làm gì đầu tiên?",
        "Kỷ niệm hẹn hò nào khiến cả hai nhớ lâu nhất?",
        "Thích đi xem phim hàng ghế giữa hay hàng ghế cuối?",
        "Món ăn sáng ruột vào ngày đi làm?",
        "Điều nhỏ xíu muốn hai đứa duy trì mỗi tuần?",
        "Một từ mô tả cảm giác khi ở cạnh nhau?"
    ]

    public enum TruthOrDareMood: String, CaseIterable, Identifiable, Sendable {
        case gentle = "gentle"
        case romantic = "romantic"
        case playful = "playful"

        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .gentle: return "Nhẹ nhàng"
            case .romantic: return "Lãng mạn"
            case .playful: return "Hài hước"
            }
        }
    }

    public static let truthsByMood: [TruthOrDareMood: [String]] = [
        .gentle: [
            "Kỷ niệm nào của hai đứa khiến bạn mỉm cười mỗi lần nhớ lại?",
            "Điều nhỏ nhất ở người ấy khiến bạn thấy ấm lòng là gì?",
            "Nếu có một ngày hoàn toàn rảnh, bạn muốn hai đứa làm gì?",
            "Gần đây có điều gì khiến bạn thấy tự hào về người ấy?",
            "Khoảnh khắc bình dị nào bên nhau bạn muốn giữ mãi?",
            "Thói quen nào của hai đứa làm bạn thấy thân thuộc nhất?"
        ],
        .romantic: [
            "Lần đầu tiên bạn nhận ra mình thật sự rung động trước người ấy là khi nào?",
            "Một lời hứa nhỏ bạn muốn thực hiện cùng người ấy trong năm nay là gì?",
            "Ánh mắt hay nụ cười nào của người ấy khiến bạn nhớ nhất?",
            "Bạn thích được người ấy nắm tay ở đâu nhất?",
            "Nếu viết một câu lên tấm ảnh cưới hoặc album 10 năm sau, bạn sẽ viết gì?",
            "Điều gì ở người ấy khiến bạn thấy an tâm khi ở bên?"
        ],
        .playful: [
            "Lần gần nhất bạn lén cười vì sự đáng yêu hoặc ngố của người ấy là lúc nào?",
            "Nếu đổi cơ thể cho nhau 1 ngày, việc đầu tiên bạn làm là gì?",
            "Biệt danh buồn cười nhất bạn từng nghĩ ra cho người ấy?",
            "Tật xấu nhỏ xíu nào của người ấy mà bạn lại thấy dễ thương?",
            "Món ăn nào người ấy nấu hoặc chọn khiến bạn bất ngờ nhất?",
            "Nếu hai đứa tham gia gameshow, ai sẽ là người gánh đội?"
        ]
    ]

    public static let daresByMood: [TruthOrDareMood: [String]] = [
        .gentle: [
            "Gửi một tin nhắn thoại khen người ấy trong 15 giây.",
            "Chụp một tấm ảnh thứ đẹp nhất trước mắt bạn lúc này.",
            "Viết một dòng thư ngắn hẹn mở vào cuối tuần.",
            "Gửi 3 từ mô tả cảm xúc của bạn dành cho người ấy ngay lúc này.",
            "Chọn một bài hát đang đúng tâm trạng và gửi tên bài vào Chat.",
            "Nhắm mắt 10 giây và kể 3 điều bạn biết ơn hôm nay."
        ],
        .romantic: [
            "Gửi một bức ảnh selfie cười thật tươi dành riêng cho người ấy.",
            "Ghi âm câu \"Mình nhớ bạn\" bằng giọng ngọt nhất có thể.",
            "Hẹn ngay một khung giờ cho buổi đi chơi gần nhất trong Lịch chung.",
            "Gửi vào Chat một tấm ảnh cũ của hai đứa mà bạn thích nhất.",
            "Kể lại chi tiết một buổi hẹn hò đáng nhớ trong 3 câu.",
            "Đặt cho buổi hẹn tiếp theo một tên gọi thật lãng mạn."
        ],
        .playful: [
            "Chụp một tấm selfie làm mặt siêu ngố và gửi qua Chat.",
            "Gửi tin nhắn thoại hát một câu ngẫu nhiên không cần đúng nhịp.",
            "Dùng đúng 5 emoji để kể lại ngày hôm nay của bạn.",
            "Vẽ nhanh chân dung người ấy trên Bảng vẽ chung trong 20 giây.",
            "Nói một câu thả thính sến nhất bạn nghĩ ra ngay lúc này.",
            "Bấm Vòng quay hẹn hò 1 lượt và hứa sẽ làm theo kết quả đó!"
        ]
    ]

    public static let challengeTasks30: [String] = [
        "Chụp một tấm ảnh bầu trời hoặc góc bàn hôm nay",
        "Gửi một lời cảm ơn ngắn cho người ấy",
        "Cùng vẽ một nét nhỏ trên Bảng vẽ chung",
        "Gửi lời chúc ngủ ngon bằng tin nhắn thoại",
        "Viết một điều nhỏ bạn thích ở người ấy",
        "Chọn một quán mới cho buổi hẹn cuối tuần",
        "Xem lại một tấm ảnh cũ trong Album chung",
        "Gửi một bức ảnh bữa ăn ngon nhất hôm nay",
        "Chia sẻ một bài hát nghe lúc thư giãn",
        "Chơi 1 ván Cờ caro XO hoặc Kéo búa bao",
        "Viết một lá thư ngắn hẹn mở sau 1 tháng",
        "Nhắc người ấy uống đủ nước giữa ngày",
        "Chụp một khoảnh khắc hoàng hôn hoặc đèn đường",
        "Trả lời Câu hỏi hôm nay trước 21h",
        "Khen một điểm tốt của người ấy trong tuần này",
        "Thêm 1 điểm muốn đến vào Danh sách chung",
        "Gửi một tấm selfie cười thật tươi bất ngờ",
        "Gọi điện kể nhau nghe 1 chuyện vui trong ngày",
        "Cùng quay Vòng quay hẹn hò chọn món ăn tối",
        "Lưu 1 ghim kỷ niệm mới trên Bản đồ kỷ niệm",
        "Chơi 2 vòng Vẽ và đoán xem ai hiểu ý hơn",
        "Viết 3 dòng nhật ký chung về tuần vừa qua",
        "Chụp đôi giày hoặc bước chân trên đường hôm nay",
        "Tạo 1 câu đố kỷ niệm bí mật cho đối phương",
        "Chơi 5 câu Chọn nhanh A hay B cùng nhau",
        "Gửi một tin nhắn chúc buổi sáng sớm hơn thường lệ",
        "Lên kế hoạch cho một buổi đi bộ hoặc cà phê chậm",
        "Cùng xem lại một mốc kỷ niệm đáng nhớ",
        "Gửi 1 đoạn thoại kể điều bạn mong chờ tháng tới",
        "Tự thưởng một buổi hẹn nhỏ ăn mừng hoàn thành thử thách"
    ]

    public struct WheelPreset: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let options: [String]
    }

    public static let wheelPresets: [WheelPreset] = [
        WheelPreset(id: "eat", title: "Ăn gì hôm nay?", options: [
            "Bún bò Huế", "Lẩu nướng", "Sushi", "Phở cuốn", "Pizza", "Cơm tấm"
        ]),
        WheelPreset(id: "date", title: "Cuối tuần đi đâu?", options: [
            "Cà phê Hồ Tây", "Đi dạo công viên", "Xem phim rạp", "Triển lãm ảnh", "Picnic chiều", "Lượn phố đêm"
        ]),
        WheelPreset(id: "movie", title: "Tối nay xem gì?", options: [
            "Phim lãng mạn", "Hoạt hình Ghibli", "Hài nhẹ nhàng", "Trinh thám", "Tài liệu thiên nhiên", "Phim cũ hai đứa thích"
        ]),
        WheelPreset(id: "chore", title: "Việc nhỏ ai làm?", options: [
            "Mình rửa bát", "Bạn rửa bát", "Cùng dọn 10 phút", "Mình pha nước", "Bạn chọn nhạc", "Oẳn tù tì quyết định"
        ])
    ]

    public struct ThisOrThatPair: Identifiable, Sendable {
        public let id: Int
        public let category: String
        public let optionA: String
        public let optionB: String
    }

    public static let thisOrThatPairs: [ThisOrThatPair] = [
        ThisOrThatPair(id: 1, category: "Đồ ăn", optionA: "Phở bò nóng", optionB: "Bún chả nướng"),
        ThisOrThatPair(id: 2, category: "Du lịch", optionA: "Biển xanh nắng vàng", optionB: "Đà Lạt sương mù"),
        ThisOrThatPair(id: 3, category: "Hẹn hò", optionA: "Xem phim ngoài rạp", optionB: "Cuộn chăn xem ở nhà"),
        ThisOrThatPair(id: 4, category: "Đồ uống", optionA: "Cà phê sữa đá", optionB: "Trà sữa trân châu"),
        ThisOrThatPair(id: 5, category: "Thói quen", optionA: "Dậy sớm đón bình minh", optionB: "Thức khuya ngắm sao"),
        ThisOrThatPair(id: 6, category: "Hẹn hò", optionA: "Đi dạo phố đi bộ", optionB: "Ngồi quán nhỏ yên tĩnh"),
        ThisOrThatPair(id: 7, category: "Đồ ăn", optionA: "Lẩu cay nghi ngút", optionB: "Đồ nướng xèo xèo"),
        ThisOrThatPair(id: 8, category: "Thú cưng", optionA: "Nuôi một bé mèo", optionB: "Nuôi một bé cún"),
        ThisOrThatPair(id: 9, category: "Kỷ niệm", optionA: "Chụp ảnh phim hoài cổ", optionB: "Quay video ngắn đời thường"),
        ThisOrThatPair(id: 10, category: "Cuối tuần", optionA: "Cùng đi chợ nấu ăn", optionB: "Khám phá quán mới"),
        ThisOrThatPair(id: 11, category: "Thời tiết", optionA: "Ngày thu se lạnh", optionB: "Ngày nắng trong veo"),
        ThisOrThatPair(id: 12, category: "Đồ ngọt", optionA: "Bánh tiramisu", optionB: "Kem mát lạnh"),
        ThisOrThatPair(id: 13, category: "Du lịch", optionA: "Đi tàu hỏa ngắm cảnh", optionB: "Lái xe tự do dừng nghỉ"),
        ThisOrThatPair(id: 14, category: "Hẹn hò", optionA: "Bữa tối ánh nến", optionB: "Picnic công viên chiều"),
        ThisOrThatPair(id: 15, category: "Giao tiếp", optionA: "Nhắn tin cả ngày", optionB: "Gọi điện tối kể chuyện"),
        ThisOrThatPair(id: 16, category: "Quà tặng", optionA: "Viết thư tay bất ngờ", optionB: "Tặng món đồ hữu ích"),
        ThisOrThatPair(id: 17, category: "Âm nhạc", optionA: "Nhạc acoustic nhẹ", optionB: "Pop vui tươi hát theo"),
        ThisOrThatPair(id: 18, category: "Đồ ăn", optionA: "Bánh mì giòn rụm", optionB: "Xôi sáng nóng hổi"),
        ThisOrThatPair(id: 19, category: "Giải trí", optionA: "Chơi boardgame hai người", optionB: "Cùng ghép tranh 1000 mảnh"),
        ThisOrThatPair(id: 20, category: "Du lịch", optionA: "Homestay gỗ giữa rừng", optionB: "Khách sạn view biển"),
        ThisOrThatPair(id: 21, category: "Hẹn hò", optionA: "Đi bảo tàng / triển lãm", optionB: "Đi công viên giải trí"),
        ThisOrThatPair(id: 22, category: "Đồ uống", optionA: "Trà đào cam sả", optionB: "Matcha latte"),
        ThisOrThatPair(id: 23, category: "Thói quen", optionA: "Lên lịch kỹ trước khi đi", optionB: "Ngẫu hứng thích đâu rẽ đó"),
        ThisOrThatPair(id: 24, category: "Hẹn hò", optionA: "Nắm tay đi dưới mưa nhỏ", optionB: "Ngồi quán nhìn mưa rơi"),
        ThisOrThatPair(id: 25, category: "Đồ ăn", optionA: "Sushi thanh đạm", optionB: "Pizza kéo sợi phô mai"),
        ThisOrThatPair(id: 26, category: "Kỷ niệm", optionA: "In ảnh treo tường", optionB: "Làm album kỹ thuật số"),
        ThisOrThatPair(id: 27, category: "Thư giãn", optionA: "Đọc sách chung phòng", optionB: "Nghe podcast trước khi ngủ"),
        ThisOrThatPair(id: 28, category: "Du lịch", optionA: "Phố cổ Hội An", optionB: "Sapa săn mây"),
        ThisOrThatPair(id: 29, category: "Đồ ăn", optionA: "Ăn vặt vỉa hè", optionB: "Nhà hàng ấm cúng"),
        ThisOrThatPair(id: 30, category: "Hẹn hò", optionA: "Đi cà phê sáng sớm", optionB: "Lượn xe ngắm phố đêm"),
        ThisOrThatPair(id: 31, category: "Mùa lễ", optionA: "Giáng sinh đèn lung linh", optionB: "Tết sum vầy hoa đào"),
        ThisOrThatPair(id: 32, category: "Nhà cửa", optionA: "Ban công đầy cây xanh", optionB: "Góc bếp thật rộng rãi")
    ]
}

// MARK: - Shared Realtime Presence, Patch-Only Atomic Sync, Invite & Live Emote Bar

enum GameLiveSyncHelper {
    static let quickEmotes: [(emoji: String, label: String)] = [
        ("🔥", "Hay quá"),
        ("😂", "Khó nha"),
        ("❤️", "Cố lên"),
        ("😮", "Ồ"),
        ("👏", "Đỉnh"),
        ("👀", "Nhanh nào")
    ]

    /// Sends ONLY the changed keys so Postgres V11 `public_state || p_public_state`
    /// merges atomically without overwriting concurrent partner updates.
    @MainActor
    static func patchState(
        env: AppEnvironment,
        session: GameSessionDTO?,
        updates: [String: String]? = nil,
        nextTurnUserId: UUID? = nil,
        roundNumber: Int? = nil,
        winnerUserId: UUID? = nil,
        status: String? = nil
    ) async throws -> GameSessionDTO? {
        guard let s = session else { return nil }
        return try await env.gateway.updateGameState(
            sessionId: s.id,
            publicState: updates,
            nextTurnUserId: nextTurnUserId,
            roundNumber: roundNumber,
            winnerUserId: winnerUserId,
            status: status
        )
    }

    static func isPartnerInRoom(session: GameSessionDTO?, partnerId: UUID?, now: Date) -> Bool {
        guard let session, let partnerId,
              let raw = session.publicState["ping_\(partnerId.uuidString.lowercased())"],
              let ts = Double(raw) else { return false }
        return abs(now.timeIntervalSince1970 - ts) <= 15.0
    }

    static func latestEmote(
        from session: GameSessionDTO?,
        selfId: UUID?,
        partnerName: String,
        selfName: String
    ) -> (id: String, text: String, isSelf: Bool)? {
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
        return try? await patchState(env: env, session: s, updates: [key: ts])
    }

    @MainActor
    static func sendEmote(
        env: AppEnvironment,
        session: GameSessionDTO?,
        emoji: String,
        label: String
    ) async -> GameSessionDTO? {
        guard let s = session, let uid = env.activeUserId else { return session }
        let ts = "\(Int(env.clock.now.timeIntervalSince1970 * 1000))"
        UsTwoHaptics.light()
        return try? await patchState(env: env, session: s, updates: [
            "emote_ts": ts,
            "emote_sender": uid.uuidString.lowercased(),
            "emote_text": "\(emoji) \(label)",
            "ping_\(uid.uuidString.lowercased())": String(Int(env.clock.now.timeIntervalSince1970))
        ])
    }

    @MainActor
    static func sendChatInvite(env: AppEnvironment, gameTitle: String) async -> Bool {
        guard let couple = env.couple, let uid = env.activeUserId else { return false }
        let body = "Vào chơi \"\(gameTitle)\" cùng mình nhé! 🎲"
        let outbox = env.syncEngine.enqueueMessage(
            coupleId: couple.id,
            senderId: uid,
            kind: "text",
            body: body,
            replyTo: nil
        )
        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        switch outcome {
        case .confirmed, .queuedOffline:
            UsTwoHaptics.success()
            return true
        case .failed:
            return false
        }
    }

    @MainActor
    static func openTopicInChat(env: AppEnvironment, topicKey: String, summary: String) {
        if let cid = env.couple?.id, let uid = env.activeUserId {
            env.replyingToMessage = ChatMessageItem(
                id: UUID(),
                seq: 0,
                clientMessageId: "game-topic:\(topicKey)",
                coupleId: cid,
                senderId: uid,
                kind: "text",
                body: summary,
                mediaId: nil,
                momentId: nil,
                replyToMessageId: nil,
                stickerKey: nil,
                isPinned: false,
                isFavorite: false,
                isOneTime: false,
                disappearAfterSeconds: nil,
                expiresAt: nil,
                scheduledFor: nil,
                editedAt: nil,
                recalledAt: nil,
                reactions: [:],
                deliveryState: .sent,
                createdAt: env.clock.now
            )
        }
        env.selectedTab = .chat
    }
}

struct GameLivePresencePill: View {
    let partnerName: String
    let partnerOnline: Bool
    let liveToast: String?
    var gameTitleForInvite: String? = nil
    var onInvite: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(partnerOnline ? UsTwoTheme.sage : UsTwoPaperPalette.textSecondary.opacity(0.45))
                        .frame(width: 7, height: 7)
                    Text(partnerOnline ? "\(partnerName) đang trong phòng" : "Đang chờ \(partnerName) vào phòng")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(partnerOnline ? UsTwoPaperPalette.textPrimary : UsTwoPaperPalette.textSecondary)
                        .lineLimit(1)
                }

                if !partnerOnline, let onInvite {
                    Button(action: onInvite) {
                        HStack(spacing: 3) {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 9, weight: .semibold))
                            Text("Rủ chơi")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(UsTwoPaperPalette.wineSoft)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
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

struct GameLiveEmoteBar: View {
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
                                .foregroundStyle(UsTwoPaperPalette.textPrimary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(UsTwoPaperPalette.surface)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(UsTwoPaperPalette.divider, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}
