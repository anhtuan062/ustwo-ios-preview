import SwiftUI

/// T09 (V2.0 / AC18): Love Tree growing with shared activity, blooms on anniversaries,
/// attach chosen moments, and server-idempotent daily virtual coin reward.
public struct LoveTreeView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var tree = LoveTreeState(level: 1, growthPoints: 30, isBlooming: false, attachedMomentIds: [])
    @State private var balance = 100
    @State private var statusMessage: String?

    public var body: some View {
        ScrollView {
            VStack(spacing: UsTwoTheme.spacingMD) {
                VStack(spacing: 12) {
                    Canvas { ctx, size in
                        // Trunk
                        let trunk = Path(roundedRect: CGRect(x: size.width / 2 - 14, y: size.height * 0.55, width: 28, height: size.height * 0.35), cornerRadius: 8)
                        ctx.fill(trunk, with: .color(Color(red: 0.48, green: 0.34, blue: 0.26)))
                        // Canopy scaled by level
                        let r = CGFloat(48 + min(tree.level, 8) * 6)
                        let canopy = Path(ellipseIn: CGRect(x: size.width / 2 - r, y: size.height * 0.55 - r * 1.4, width: r * 2, height: r * 1.7))
                        ctx.fill(canopy, with: .color(Color(red: 0.42, green: 0.65, blue: 0.46)))
                        if tree.isBlooming {
                            for dx in [-26.0, 0.0, 26.0] {
                                let blossom = Path(ellipseIn: CGRect(x: size.width / 2 + dx - 7, y: size.height * 0.35, width: 14, height: 14))
                                ctx.fill(blossom, with: .color(Color(red: 0.89, green: 0.55, blue: 0.60)))
                            }
                        }
                    }
                    .frame(height: 210)

                    Text("Cây tình yêu • Cấp \(tree.level)")
                        .font(.title3.weight(.bold))
                    Text("Điểm phát triển: \(tree.growthPoints) • Số dư xu ảo: \(balance) xu")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    UsTwoPrimaryButton("Tưới cây & nhận 15 xu hôm nay", systemImage: "drop.fill") {
                        Task { await waterTreeToday() }
                    }
                }
                .usTwoCard()

                if let statusMessage {
                    Text(statusMessage).font(.caption).foregroundStyle(UsTwoTheme.accent)
                }
            }
            .padding(16)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Cây tình yêu")
        .task {
            guard let cid = env.couple?.id else { return }
            if let loaded = try? await env.gateway.fetchLoveTree(coupleId: cid) { tree = loaded }
            if let bal = try? await env.gateway.fetchCoinBalance(coupleId: cid) { balance = bal }
        }
    }

    private func waterTreeToday() async {
        guard let cid = env.couple?.id, let uid = env.activeUserId else { return }
        let dayKey = ISO8601DateFormatter().string(from: env.clock.now).prefix(10)
        // Unique idempotency key per user per day prevents double coin award (AC18)
        let idemKey = "tree_water:\(uid.uuidString):\(dayKey)"
        do {
            let newBal = try await env.gateway.awardCoins(coupleId: cid, idempotencyKey: idemKey, amount: 15, reason: "water_love_tree")
            balance = newBal
            tree.growthPoints += 15
            tree.level = max(1, 1 + tree.growthPoints / 100)
            statusMessage = "Đã tưới cây! (Mỗi người nhận thưởng 1 lần/ngày, chống nhân đôi xu ở server)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
