import SwiftUI
import UIKit

/// U59 — Cây tình yêu & Sổ xu (V12 Living Botanical Upgrade)
/// - Living animated botanical tree with 5 growth stages, day/evening sky ambiance,
///   real water-droplet shower animation, both-partner daily watering status & streak,
///   level progress bar, server-enforced coin ledger (no Bitcoin icon), and hanging memory photos.
public struct LoveTreeView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var tree = LoveTreeState(level: 1, growthPoints: 30, isBlooming: false, attachedMomentIds: [])
    @State private var balance = 120
    @State private var ledger: [CoinLedgerEntryItem] = []
    @State private var wateredToday = false
    @State private var partnerWateredToday = false
    @State private var wateringStreakDays = 0
    @State private var showLedgerSheet = false
    @State private var isWatering = false
    @State private var waterShowerActive = false
    @State private var swayPhase = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    private var stageTitle: String {
        switch tree.level {
        case ...1: return "Mầm non mới nhú"
        case 2: return "Chồi xanh vươn nắng"
        case 3: return "Tán lá sum suê"
        case 4: return "Đơm nụ hồng"
        default: return "Cổ thụ nở hoa"
        }
    }

    private var levelProgress: Double {
        let rem = tree.growthPoints % 100
        return Double(rem) / 100.0
    }

    private var pointsToNextLevel: Int {
        100 - (tree.growthPoints % 100)
    }

    private var isEvening: Bool {
        let hr = coupleCalendar.component(.hour, from: env.clock.now)
        return hr >= 18 || hr < 6
    }

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    // Top status bar: Streak + Coin Wallet Pill
                    HStack(spacing: 10) {
                        HStack(spacing: 5) {
                            Image(systemName: "flame.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(UsTwoTheme.honey)
                            Text(wateringStreakDays > 0 ? "Chuỗi \(wateringStreakDays) ngày" : "Bắt đầu chăm cây")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(UsTwoTheme.textPrimary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(UsTwoTheme.surface)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))

                        Spacer()

                        // Tappable coin pill -> Coin Ledger sheet
                        Button {
                            UsTwoHaptics.light()
                            showLedgerSheet = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "circle.inset.filled")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.honey)
                                Text("\(balance) xu")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(UsTwoTheme.surface)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Xem lịch sử thu chi xu chung")
                    }

                    // Living Sunlit / Starlit Botanical Tree Stage Card
                    VStack(spacing: 14) {
                        ZStack {
                            LivingBotanicalTreeScene(
                                level: tree.level,
                                isBlooming: tree.isBlooming || tree.level >= 4,
                                isEvening: isEvening,
                                sway: swayPhase && !reduceMotion,
                                showWaterDrops: waterShowerActive && !reduceMotion
                            )
                            .frame(height: 256)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }

                        VStack(spacing: 6) {
                            HStack(spacing: 8) {
                                Text("Cấp \(tree.level)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(UsTwoTheme.onAccent)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3.5)
                                    .background(UsTwoTheme.accent)
                                    .clipShape(Capsule())

                                Text(stageTitle)
                                    .font(UsTwoTheme.editorialTitle(22))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                            }

                            // Smooth XP progress bar to next level
                            VStack(spacing: 4) {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(UsTwoTheme.surfaceElevated)
                                        Capsule()
                                            .fill(
                                                LinearGradient(
                                                    colors: [UsTwoTheme.sage, UsTwoTheme.accent],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                )
                                            )
                                            .frame(width: max(12, geo.size.width * levelProgress))
                                    }
                                }
                                .frame(height: 8)

                                HStack {
                                    Text("\(tree.growthPoints) điểm phát triển")
                                        .font(.caption2.weight(.medium))
                                        .monospacedDigit()
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                    Spacer()
                                    Text("Còn \(pointsToNextLevel) điểm lên cấp \(tree.level + 1)")
                                        .font(.caption2.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(UsTwoTheme.accent)
                                }
                            }
                            .padding(.top, 4)
                        }

                        // Both-Partner Daily Watering Ritual Status
                        HStack(spacing: 10) {
                            partnerWaterBadge(name: "Bạn", done: wateredToday)
                            partnerWaterBadge(name: env.partnerDisplayLabel, done: partnerWateredToday)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .usTwoCard(cornerRadius: 20, padding: 16)

                    // Primary Watering CTA
                    UsTwoPrimaryButton(
                        wateredToday ? "Hôm nay bạn đã tưới cây" : "Tưới cây hôm nay (+15 xu)",
                        systemImage: wateredToday ? "checkmark.circle.fill" : "drop.fill",
                        isLoading: isWatering
                    ) {
                        Task { await waterTreeToday() }
                    }
                    .disabled(wateredToday || isWatering)

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(UsTwoTheme.sage)
                            .multilineTextAlignment(.center)
                    }
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .multilineTextAlignment(.center)
                    }

                    // Hanging Couple Memories Strip (linked directly to shared Moments)
                    let memoryMoments = Array(env.moments.prefix(4))
                    if !memoryMoments.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("Kỷ niệm treo dưới tán cây", systemImage: "photo.on.rectangle.angled")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                Spacer()
                                Button("Khoảnh khắc ›") {
                                    env.selectedTab = .capture
                                }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                                .buttonStyle(.plain)
                            }

                            HStack(spacing: 10) {
                                ForEach(memoryMoments) { moment in
                                    Button {
                                        env.focusedMomentId = moment.id
                                        env.selectedTab = .capture
                                    } label: {
                                        VStack(spacing: 4) {
                                            Group {
                                                if let data = moment.localThumbnailData ?? env.mediaCache[moment.mediaId],
                                                   let img = UIImage(data: data) {
                                                    Image(uiImage: img)
                                                        .resizable()
                                                        .scaledToFill()
                                                } else {
                                                    UsTwoTheme.surfaceElevated
                                                        .overlay(
                                                            Image(systemName: "heart.fill")
                                                                .font(.caption)
                                                                .foregroundStyle(UsTwoTheme.accent.opacity(0.6))
                                                        )
                                                }
                                            }
                                            .frame(width: 66, height: 66)
                                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .stroke(Color.white, lineWidth: 2)
                                            )
                                            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)

                                            Text(moment.createdAt.formatted(.dateTime.day().month()))
                                                .font(.system(size: 10, weight: .medium))
                                                .monospacedDigit()
                                                .foregroundStyle(UsTwoTheme.textSecondary)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        .usTwoCard(cornerRadius: 18, padding: 14)
                    }

                    Text("Mỗi người tưới cây 1 lần mỗi ngày để nhận +15 xu chung và cùng nuôi cây trổ hoa. Xu dùng để mua đồ trang trí phòng chung.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(18)
            }
        }
        .navigationTitle("Cây tình yêu")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLedgerSheet) { ledgerSheet }
        .task {
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                    swayPhase = true
                }
            }
            await loadState()
        }
    }

    private func partnerWaterBadge(name: String, done: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: done ? "checkmark.circle.fill" : "drop")
                .font(.caption.weight(.semibold))
                .foregroundStyle(done ? UsTwoTheme.sage : UsTwoTheme.textSecondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .lineLimit(1)
                Text(done ? "Đã tưới hôm nay" : "Chưa tưới")
                    .font(.caption2)
                    .foregroundStyle(done ? UsTwoTheme.sage : UsTwoTheme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(done ? UsTwoTheme.sage.opacity(0.12) : UsTwoTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
        case "pet_care_daily": return "Chăm sóc thú cưng hôm nay"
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
            recomputeWateringStats(from: items)
        }
        // Preload thumbnails for hanging memories
        for moment in env.moments.prefix(4) where moment.localThumbnailData == nil && env.mediaCache[moment.mediaId] == nil {
            _ = await env.loadMediaData(mediaId: moment.mediaId)
        }
    }

    private func recomputeWateringStats(from items: [CoinLedgerEntryItem]) {
        let cal = coupleCalendar
        let uid = env.activeUserId
        let waterEntries = items.filter { $0.reason == "water_love_tree" }
        wateredToday = waterEntries.contains { entry in
            cal.isDate(entry.createdAt, inSameDayAs: env.clock.now)
                && (entry.actorId == nil || entry.actorId == uid)
        }
        partnerWateredToday = waterEntries.contains { entry in
            cal.isDate(entry.createdAt, inSameDayAs: env.clock.now)
                && entry.actorId != nil && entry.actorId != uid
        }

        // Compute consecutive days watered by either partner
        let uniqueDays = Set(waterEntries.map { cal.startOfDay(for: $0.createdAt) })
        var streak = 0
        var cursor = cal.startOfDay(for: env.clock.now)
        if !uniqueDays.contains(cursor), let yesterday = cal.date(byAdding: .day, value: -1, to: cursor) {
            cursor = yesterday
        }
        while uniqueDays.contains(cursor) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        wateringStreakDays = streak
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
            if let items = try? await env.gateway.fetchCoinLedger(coupleId: cid) {
                ledger = items
                recomputeWateringStats(from: items)
            }
            UsTwoHaptics.success()
            waterShowerActive = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.1))
                waterShowerActive = false
            }
        } catch {
            errorMessage = "Chưa kết nối được máy chủ: \(error.localizedDescription)"
        }
    }
}

private struct LivingBotanicalTreeScene: View {
    let level: Int
    let isBlooming: Bool
    let isEvening: Bool
    let sway: Bool
    let showWaterDrops: Bool

    var body: some View {
        ZStack {
            // Sky & Window Ambiance
            LinearGradient(
                colors: isEvening
                    ? [Color(red: 0.14, green: 0.18, blue: 0.30), Color(red: 0.28, green: 0.24, blue: 0.34), Color(red: 0.94, green: 0.89, blue: 0.82)]
                    : [Color(red: 0.87, green: 0.93, blue: 0.96), Color(red: 0.98, green: 0.94, blue: 0.86), Color(red: 0.95, green: 0.90, blue: 0.84)],
                startPoint: .top,
                endPoint: .bottom
            )

            Canvas { ctx, size in
                let cx = size.width / 2
                let sillY = size.height * 0.85

                // Sun or Crescent Moon + Stars
                if isEvening {
                    ctx.fill(Path(ellipseIn: CGRect(x: size.width * 0.76, y: size.height * 0.11, width: 26, height: 26)), with: .color(Color(red: 1.0, green: 0.93, blue: 0.70)))
                    ctx.fill(Path(ellipseIn: CGRect(x: size.width * 0.785, y: size.height * 0.095, width: 24, height: 24)), with: .color(Color(red: 0.16, green: 0.20, blue: 0.32)))
                    for (sx, sy) in [(0.16, 0.14), (0.28, 0.09), (0.62, 0.12), (0.86, 0.25), (0.12, 0.28)] {
                        ctx.fill(Path(ellipseIn: CGRect(x: size.width * sx, y: size.height * sy, width: 3.5, height: 3.5)), with: .color(.white.opacity(0.85)))
                    }
                } else {
                    ctx.fill(Path(ellipseIn: CGRect(x: size.width * 0.74, y: size.height * 0.08, width: 42, height: 42)), with: .color(Color(red: 1.0, green: 0.88, blue: 0.56).opacity(0.45)))
                    ctx.fill(Path(ellipseIn: CGRect(x: size.width * 0.765, y: size.height * 0.105, width: 24, height: 24)), with: .color(Color(red: 1.0, green: 0.85, blue: 0.45)))
                }

                // Wooden window sill
                ctx.fill(Path(CGRect(x: 0, y: sillY, width: size.width, height: size.height - sillY)), with: .color(Color(red: 0.86, green: 0.78, blue: 0.68)))
                var sillLine = Path()
                sillLine.move(to: CGPoint(x: 0, y: sillY))
                sillLine.addLine(to: CGPoint(x: size.width, y: sillY))
                ctx.stroke(sillLine, with: .color(Color(red: 0.70, green: 0.59, blue: 0.48)), lineWidth: 2)

                // Soft pot shadow
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 44, y: sillY - 5, width: 88, height: 12)), with: .color(Color.black.opacity(0.12)))

                // Terracotta pot with rim & highlight
                var potPath = Path()
                potPath.move(to: CGPoint(x: cx - 34, y: sillY - 48))
                potPath.addLine(to: CGPoint(x: cx + 34, y: sillY - 48))
                potPath.addLine(to: CGPoint(x: cx + 26, y: sillY))
                potPath.addLine(to: CGPoint(x: cx - 26, y: sillY))
                potPath.closeSubpath()
                ctx.fill(potPath, with: .color(Color(red: 0.76, green: 0.44, blue: 0.32)))
                ctx.fill(Path(roundedRect: CGRect(x: cx - 39, y: sillY - 56, width: 78, height: 12), cornerRadius: 5), with: .color(Color(red: 0.69, green: 0.38, blue: 0.27)))
                // Soil ellipse
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 30, y: sillY - 56, width: 60, height: 8)), with: .color(Color(red: 0.35, green: 0.24, blue: 0.17)))

                let swayOffset: Double = sway ? 4.0 : -4.0

                // Organic trunk & branches scaled by level
                let trunkTopY = level <= 1 ? size.height * 0.52 : size.height * 0.32
                var trunk = Path()
                trunk.move(to: CGPoint(x: cx, y: sillY - 52))
                trunk.addQuadCurve(to: CGPoint(x: cx + swayOffset * 0.35, y: trunkTopY), control: CGPoint(x: cx - 6, y: size.height * 0.56))

                if level >= 2 {
                    trunk.move(to: CGPoint(x: cx - 1, y: size.height * 0.52))
                    trunk.addQuadCurve(to: CGPoint(x: cx - 34 + swayOffset * 0.6, y: size.height * 0.38), control: CGPoint(x: cx - 18, y: size.height * 0.46))
                    trunk.move(to: CGPoint(x: cx + 1, y: size.height * 0.48))
                    trunk.addQuadCurve(to: CGPoint(x: cx + 34 + swayOffset * 0.6, y: size.height * 0.35), control: CGPoint(x: cx + 18, y: size.height * 0.43))
                }
                if level >= 3 {
                    trunk.move(to: CGPoint(x: cx, y: size.height * 0.40))
                    trunk.addQuadCurve(to: CGPoint(x: cx - 22 + swayOffset * 0.8, y: size.height * 0.25), control: CGPoint(x: cx - 12, y: size.height * 0.32))
                    trunk.move(to: CGPoint(x: cx, y: size.height * 0.38))
                    trunk.addQuadCurve(to: CGPoint(x: cx + 22 + swayOffset * 0.8, y: size.height * 0.24), control: CGPoint(x: cx + 12, y: size.height * 0.30))
                }
                ctx.stroke(trunk, with: .color(Color(red: 0.42, green: 0.30, blue: 0.22)), style: StrokeStyle(lineWidth: level >= 3 ? 6.5 : 4.5, lineCap: .round))

                // Layered Canopy Leaves
                let leafScale = min(1.28, 0.78 + Double(level) * 0.11)
                let clusters: [(Double, Double, Double, Double, Color)] = level <= 1
                    ? [
                        (-14, 0.50, 28, 18, Color(red: 0.37, green: 0.58, blue: 0.36)),
                        (14, 0.48, 28, 18, Color(red: 0.44, green: 0.66, blue: 0.42)),
                        (0, 0.43, 30, 22, Color(red: 0.32, green: 0.52, blue: 0.33))
                    ]
                    : [
                        (-38, 0.36, 48, 34, Color(red: 0.29, green: 0.47, blue: 0.31)),
                        (38, 0.35, 48, 34, Color(red: 0.33, green: 0.51, blue: 0.35)),
                        (-22, 0.25, 52, 36, Color(red: 0.35, green: 0.55, blue: 0.36)),
                        (24, 0.24, 52, 36, Color(red: 0.39, green: 0.59, blue: 0.40)),
                        (0, 0.19, 62, 42, Color(red: 0.31, green: 0.50, blue: 0.33)),
                        (-16, 0.41, 40, 26, Color(red: 0.43, green: 0.62, blue: 0.43)),
                        (18, 0.40, 40, 26, Color(red: 0.37, green: 0.56, blue: 0.38))
                    ]

                for (dx, yr, w, h, col) in clusters {
                    let lw = w * leafScale
                    let lh = h * leafScale
                    let xPos = cx + dx + swayOffset - lw / 2
                    let yPos = size.height * yr - lh / 2
                    ctx.fill(Path(ellipseIn: CGRect(x: xPos, y: yPos, width: lw, height: lh)), with: .color(col))
                }

                // Blossoms & Evening Fairy Lights
                if isBlooming {
                    let blossoms: [(Double, Double)] = [
                        (-34, 0.33), (-16, 0.22), (8, 0.18), (30, 0.27), (22, 0.39), (-8, 0.34)
                    ]
                    for (dx, yr) in blossoms {
                        let bx = cx + dx + swayOffset
                        let by = size.height * yr
                        ctx.fill(Path(ellipseIn: CGRect(x: bx - 6, y: by - 6, width: 12, height: 12)), with: .color(Color(red: 0.96, green: 0.68, blue: 0.74)))
                        ctx.fill(Path(ellipseIn: CGRect(x: bx - 2.5, y: by - 2.5, width: 5, height: 5)), with: .color(Color(red: 1.0, green: 0.92, blue: 0.68)))
                    }
                }

                if isEvening && level >= 2 {
                    let lights: [(Double, Double)] = [(-26, 0.28), (0, 0.25), (26, 0.30), (-12, 0.38), (16, 0.36)]
                    for (dx, yr) in lights {
                        let lx = cx + dx + swayOffset
                        let ly = size.height * yr
                        ctx.fill(Path(ellipseIn: CGRect(x: lx - 7, y: ly - 7, width: 14, height: 14)), with: .color(Color(red: 1.0, green: 0.88, blue: 0.52).opacity(0.32)))
                        ctx.fill(Path(ellipseIn: CGRect(x: lx - 2.5, y: ly - 2.5, width: 5, height: 5)), with: .color(Color(red: 1.0, green: 0.95, blue: 0.74)))
                    }
                }
            }

            if showWaterDrops {
                WaterDropletShowerView()
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct WaterDropletShowerView: View {
    @State private var fall = false
    private let drops: [(x: CGFloat, delay: Double)] = [
        (-52, 0.0), (-26, 0.15), (0, 0.08), (28, 0.22), (50, 0.12), (-14, 0.32), (18, 0.38)
    ]

    var body: some View {
        ZStack {
            ForEach(Array(drops.enumerated()), id: \.offset) { _, d in
                Image(systemName: "drop.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(red: 0.36, green: 0.72, blue: 0.94))
                    .offset(x: d.x, y: fall ? 70 : -85)
                    .opacity(fall ? 0.0 : 0.92)
                    .animation(.easeIn(duration: 0.9).repeatCount(2, autoreverses: false).delay(d.delay), value: fall)
            }
        }
        .onAppear { fall = true }
    }
}
