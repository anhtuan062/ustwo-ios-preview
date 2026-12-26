import SwiftUI

/// U59 — Cây tình yêu & Sổ xu
/// - Botanical window-sill vector tree illustration, honest daily watering status,
///   awards coins ONLY after server confirmation, tap coin balance for ledger history (NO Bitcoin symbol!).
public struct LoveTreeView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var tree = LoveTreeState(level: 1, growthPoints: 30, isBlooming: false, attachedMomentIds: [])
    @State private var balance = 120
    @State private var ledger: [CoinLedgerEntryItem] = []
    @State private var wateredToday = false
    @State private var showLedgerSheet = false
    @State private var isWatering = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    // Botanical window-sill tree card
                    VStack(spacing: 14) {
                        BotanicalTreeCanvas(level: tree.level, isBlooming: tree.isBlooming)
                            .frame(height: 220)

                        Text("Cây cấp \(tree.level)")
                            .font(UsTwoTheme.editorialDisplay(26))
                            .foregroundStyle(UsTwoTheme.textPrimary)

                        Text("Điểm phát triển: \(tree.growthPoints)")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)

                        // Tappable coin pill -> Coin Ledger sheet (NO Bitcoin icon!)
                        Button {
                            showLedgerSheet = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "circle.inset.filled")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.honey)
                                Text("\(balance) xu chung")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Xem lịch sử thu chi xu chung")
                    }
                    .frame(maxWidth: .infinity)
                    .usTwoCard(cornerRadius: 16, padding: 20)

                    UsTwoPrimaryButton(
                        wateredToday ? "Hôm nay bạn đã tưới cây" : "Tưới cây hôm nay (+15 xu)",
                        systemImage: "drop",
                        isLoading: isWatering
                    ) {
                        Task { await waterTreeToday() }
                    }
                    .disabled(wateredToday || isWatering)

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.sage)
                            .multilineTextAlignment(.center)
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .multilineTextAlignment(.center)
                    }

                    Text("Mỗi người có thể tưới cây và nhận xu thưởng 1 lần mỗi ngày. Xu chỉ dùng để trang trí phòng chung.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
            }
        }
        .navigationTitle("Cây tình yêu")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLedgerSheet) { ledgerSheet }
        .task { await loadState() }
    }

    private var ledgerSheet: some View {
        NavigationStack {
            List {
                Section("Số dư hiện tại: \(balance) xu") {
                    if ledger.isEmpty {
                        Text("Chưa có giao dịch xu nào.")
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else {
                        ForEach(ledger) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(reasonLabelVi(entry.reason))
                                        .font(.body)
                                    Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                Spacer()
                                Text("\(entry.delta >= 0 ? "+" : "")\(entry.delta) xu")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(entry.delta >= 0 ? UsTwoTheme.sage : UsTwoTheme.textPrimary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Lịch sử xu chung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Đóng") { showLedgerSheet = false } }
            }
        }
    }

    private func reasonLabelVi(_ code: String) -> String {
        switch code {
        case "water_love_tree": return "Tưới cây tình yêu"
        case "daily_question": return "Trả lời Câu hỏi hôm nay"
        default:
            if code.hasPrefix("buy:") { return "Mua đồ trang trí phòng" }
            return code
        }
    }

    private var coupleCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        return cal
    }

    private func localDayKey(for date: Date) -> String {
        let comps = coupleCalendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    private func loadState() async {
        guard let cid = env.couple?.id else { return }
        if let loaded = try? await env.gateway.fetchLoveTree(coupleId: cid) { tree = loaded }
        if let bal = try? await env.gateway.fetchCoinBalance(coupleId: cid) { balance = bal }
        if let items = try? await env.gateway.fetchCoinLedger(coupleId: cid) {
            ledger = items
            let cal = coupleCalendar
            let uid = env.activeUserId
            wateredToday = items.contains { entry in
                entry.reason == "water_love_tree"
                    && cal.isDate(entry.createdAt, inSameDayAs: env.clock.now)
                    && (entry.actorId == nil || entry.actorId == uid)
            }
        }
    }

    private func waterTreeToday() async {
        guard let cid = env.couple?.id, let uid = env.activeUserId else { return }
        isWatering = true
        errorMessage = nil
        defer { isWatering = false }

        let dayKey = localDayKey(for: env.clock.now)
        let idemKey = "tree_water:\(uid.uuidString):\(dayKey)"
        do {
            let res = try await env.gateway.waterLoveTree(coupleId: cid, idempotencyKey: idemKey)
            balance = res.balance
            tree = res.tree
            wateredToday = true
            statusMessage = res.alreadyWatered
                ? "Hôm nay bạn đã tưới cây và nhận xu rồi."
                : "Đã tưới cây (+15 điểm phát triển & +15 xu chung)."
            if let items = try? await env.gateway.fetchCoinLedger(coupleId: cid) { ledger = items }
            UsTwoHaptics.success()
        } catch {
            errorMessage = "Chưa kết nối được máy chủ: \(error.localizedDescription)"
        }
    }
}

private struct BotanicalTreeCanvas: View {
    let level: Int
    let isBlooming: Bool

    var body: some View {
        Canvas { ctx, size in
            let cx = size.width / 2
            let sillY = size.height * 0.86

            // Window sill line
            var sill = Path()
            sill.move(to: CGPoint(x: size.width * 0.12, y: sillY))
            sill.addLine(to: CGPoint(x: size.width * 0.88, y: sillY))
            ctx.stroke(sill, with: .color(UsTwoTheme.divider), lineWidth: 2)

            // Terracotta pot
            let potRect = CGRect(x: cx - 32, y: sillY - 46, width: 64, height: 46)
            ctx.fill(Path(roundedRect: potRect, cornerRadius: 8), with: .color(Color(red: 0.74, green: 0.46, blue: 0.35)))
            ctx.fill(Path(roundedRect: CGRect(x: cx - 36, y: sillY - 52, width: 72, height: 10), cornerRadius: 4), with: .color(Color(red: 0.68, green: 0.41, blue: 0.31)))

            // Trunk & branches
            var trunk = Path()
            trunk.move(to: CGPoint(x: cx, y: sillY - 50))
            trunk.addLine(to: CGPoint(x: cx, y: size.height * 0.34))
            trunk.move(to: CGPoint(x: cx, y: size.height * 0.50))
            trunk.addLine(to: CGPoint(x: cx - 28, y: size.height * 0.38))
            trunk.move(to: CGPoint(x: cx, y: size.height * 0.46))
            trunk.addLine(to: CGPoint(x: cx + 28, y: size.height * 0.36))
            ctx.stroke(trunk, with: .color(Color(red: 0.44, green: 0.34, blue: 0.26)), style: StrokeStyle(lineWidth: 5, lineCap: .round))

            // Layered botanical leaves scaled by level
            let scale = min(1.3, 0.9 + Double(level) * 0.08)
            let leafClusters: [(Double, Double, Double, Double, Color)] = [
                (-30, 0.34, 44, 28, Color(red: 0.36, green: 0.53, blue: 0.37)),
                (30, 0.33, 44, 28, Color(red: 0.40, green: 0.57, blue: 0.41)),
                (0, 0.24, 58, 36, Color(red: 0.33, green: 0.49, blue: 0.35)),
                (-16, 0.40, 36, 22, Color(red: 0.44, green: 0.60, blue: 0.44)),
                (18, 0.40, 36, 22, Color(red: 0.38, green: 0.55, blue: 0.39))
            ]
            for (dx, yr, w, h, col) in leafClusters {
                let lw = w * scale
                let lh = h * scale
                ctx.fill(
                    Path(ellipseIn: CGRect(x: cx + dx - lw / 2, y: size.height * yr - lh / 2, width: lw, height: lh)),
                    with: .color(col)
                )
            }

            if isBlooming {
                for (dx, yr) in [(-24.0, 0.30), (6.0, 0.22), (26.0, 0.32)] {
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: cx + dx - 5, y: size.height * yr - 5, width: 10, height: 10)),
                        with: .color(UsTwoTheme.accent)
                    )
                }
            }
        }
    }
}
