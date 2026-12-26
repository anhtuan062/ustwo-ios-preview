import SwiftUI
import UIKit

/// M12 — Phòng chung (U57)
/// - Exact M12 cozy editorial room: serif "Phòng chung", custom warm vector illustration
///   (sunlit window with bougainvillea, olive sofa, sleeping cat Mơ, potted tree, wall frame),
///   tappable hotspots + accessible hairline rows ("Chăm Mơ >", "Tưới cây >"),
///   and bottom "Sửa phòng" mode with placement drag, undo/reset, and Shop (custom coin icon, NO Bitcoin icon!).
public struct SharedRoomView: View {
    @Environment(AppEnvironment.self) private var env

    @State private var coinBalance = 120
    @State private var petName = "Mơ"
    @State private var petSleeping = true
    @State private var placements: [RoomPlacementItem] = [
        RoomPlacementItem(itemCode: "sofa_cream", x: 0.40, y: 0.67),
        RoomPlacementItem(itemCode: "plant_monstera", x: 0.80, y: 0.63),
        RoomPlacementItem(itemCode: "frame_wall", x: 0.80, y: 0.34)
    ]
    @State private var savedPlacementsSnapshot: [RoomPlacementItem] = []
    @State private var ownedCodes: Set<String> = ["bed_linen", "sofa_cream", "table_oak", "frame_wall", "plant_monstera"]
    @State private var catalog: [RoomCatalogItem] = []

    @State private var isEditingRoom = false
    @State private var showShop = false
    @State private var feedbackMessage: String?

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    // Top title row matching M12
                    HStack(alignment: .firstTextBaseline) {
                        Text("Phòng chung")
                            .font(UsTwoTheme.editorialDisplay(30))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Spacer()
                        if isEditingRoom {
                            HStack(spacing: 4) {
                                Image(systemName: "circle.inset.filled")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.honey)
                                Text("\(coinBalance) xu")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                            }
                        }
                    }

                    // Illustrated Cozy Room Scene (M12)
                    roomSceneCard

                    // Pet status caption centered below illustration (M12)
                    Text(petSleeping ? "\(petName) đang ngủ" : "\(petName) đang thức chơi trong phòng")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .center)

                    if isEditingRoom {
                        editRoomControls
                    } else {
                        // Two clean hairline rows matching M12: Chăm Mơ > · Tưới cây >
                        VStack(spacing: 0) {
                            Divider().overlay(UsTwoTheme.divider)
                            NavigationLink(value: UsRoute.virtualPet) {
                                UsTwoHairlineRow(title: "Chăm \(petName)", systemImage: "pawprint")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.loveTree) {
                                UsTwoHairlineRow(title: "Tưới cây", systemImage: "leaf")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)
                        }

                        // Bottom centered "Sửa phòng" button (M12)
                        HStack {
                            Spacer()
                            Button {
                                savedPlacementsSnapshot = placements
                                isEditingRoom = true
                                feedbackMessage = nil
                            } label: {
                                Text("Sửa phòng")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .padding(.horizontal, 20)
                                    .frame(minHeight: UsTwoTheme.minTouchSize)
                            }
                            Spacer()
                        }
                        .padding(.top, 8)
                    }

                    if let feedbackMessage {
                        Text(feedbackMessage)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.sage)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showShop) { shopSheet }
        .task { await loadRoom() }
    }

    // MARK: - Cozy Illustrated Room Canvas (M12)

    private var roomSceneCard: some View {
        GeometryReader { geo in
            ZStack {
                CozyEditorialRoomCanvas(
                    petSleeping: petSleeping,
                    hasLamp: placements.contains(where: { $0.itemCode == "lamp_warm" }),
                    hasBookshelf: placements.contains(where: { $0.itemCode == "bookshelf_mini" }),
                    hasRug: placements.contains(where: { $0.itemCode == "rug_rose" })
                )

                // Framed moment thumbnail on right wall if available
                if let latest = env.moments.first,
                   let data = latest.localThumbnailData ?? env.mediaCache[latest.mediaId],
                   let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 54)
                        .clipped()
                        .overlay(Rectangle().stroke(Color(red: 0.45, green: 0.34, blue: 0.26), lineWidth: 3))
                        .position(x: geo.size.width * 0.80, y: geo.size.height * 0.34)
                }

                if isEditingRoom {
                    // Draggable placement handles in Edit Mode only
                    ForEach($placements) { $item in
                        VStack(spacing: 2) {
                            Image(systemName: iconForItem(item.itemCode))
                                .font(.subheadline)
                                .foregroundStyle(UsTwoTheme.accent)
                                .frame(width: 36, height: 36)
                                .background(UsTwoTheme.surface.opacity(0.95))
                                .clipShape(Circle())
                                .overlay(Circle().stroke(UsTwoTheme.accent, lineWidth: 1.5))
                        }
                        .position(x: item.x * geo.size.width, y: item.y * geo.size.height)
                        .gesture(
                            DragGesture()
                                .onChanged { val in
                                    item.x = max(0.10, min(0.90, val.location.x / max(geo.size.width, 1)))
                                    item.y = max(0.22, min(0.88, val.location.y / max(geo.size.height, 1)))
                                }
                        )
                    }
                } else {
                    // Accessible tappable hotspots on the pet & potted tree
                    Button {
                        env.navigateToUs(.virtualPet)
                    } label: {
                        Color.clear.frame(width: 84, height: 64)
                    }
                    .position(x: geo.size.width * 0.46, y: geo.size.height * 0.72)
                    .accessibilityLabel("Chăm \(petName)")

                    Button {
                        env.navigateToUs(.loveTree)
                    } label: {
                        Color.clear.frame(width: 72, height: 110)
                    }
                    .position(x: geo.size.width * 0.82, y: geo.size.height * 0.68)
                    .accessibilityLabel("Tưới cây tình yêu")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(UsTwoTheme.divider, lineWidth: 1)
            )
        }
        .frame(height: 300)
    }

    // MARK: - Edit Mode Controls

    private var editRoomControls: some View {
        VStack(spacing: 12) {
            Text("Kéo các điểm đánh dấu trong phòng để đổi vị trí đồ đạc.")
                .font(.caption)
                .foregroundStyle(UsTwoTheme.textSecondary)

            HStack(spacing: 10) {
                Button("Cửa hàng") { showShop = true }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                    .background(UsTwoTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button("Hoàn tác") {
                    placements = savedPlacementsSnapshot
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(UsTwoTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                .background(UsTwoTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 10) {
                Button("Hủy") {
                    placements = savedPlacementsSnapshot
                    isEditingRoom = false
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(UsTwoTheme.textSecondary)
                .frame(minWidth: 88, minHeight: 50)
                .background(UsTwoTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                UsTwoPrimaryButton("Lưu phòng") {
                    Task { await saveRoom() }
                }
            }
        }
    }

    // MARK: - Shop Sheet (Clear Owned vs Buy + Balance After Purchase)

    private var shopSheet: some View {
        NavigationStack {
            List {
                Section(
                    header: Text("Xu chung hiện có: \(coinBalance) xu"),
                    footer: Text("Xu được tích từ các hoạt động chung như tưới cây. Không sử dụng tiền thật.")
                ) {
                    ForEach(catalog) { item in
                        let owned = ownedCodes.contains(item.itemCode)
                        let canAfford = coinBalance >= item.priceCoins
                        HStack(spacing: 12) {
                            Image(systemName: iconForItem(item.itemCode))
                                .font(.body)
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .frame(width: 28)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.titleVi)
                                    .font(.body.weight(.medium))
                                if owned {
                                    Text("Đã có trong kho")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.sage)
                                } else {
                                    Text("\(item.priceCoins) xu · Sau mua còn \(max(0, coinBalance - item.priceCoins)) xu")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }

                            Spacer()

                            if owned {
                                let placed = placements.contains(where: { $0.itemCode == item.itemCode })
                                Button(placed ? "Đang đặt" : "Đặt vào phòng") {
                                    if !placed {
                                        placements.append(RoomPlacementItem(itemCode: item.itemCode, x: 0.5, y: 0.65))
                                    }
                                    showShop = false
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(placed ? UsTwoTheme.textSecondary : UsTwoTheme.accent)
                                .disabled(placed)
                            } else {
                                Button("Mua") {
                                    Task { await purchaseItem(item) }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.onAccent)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(canAfford ? UsTwoTheme.accent : UsTwoTheme.textSecondary.opacity(0.35))
                                .clipShape(Capsule())
                                .disabled(!canAfford)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Cửa hàng phòng chung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Đóng") { showShop = false } }
            }
        }
    }

    private func iconForItem(_ code: String) -> String {
        switch code {
        case "sofa_cream": return "sofa"
        case "bed_linen": return "bed.double"
        case "table_oak": return "table.furniture"
        case "frame_wall": return "photo"
        case "lamp_warm": return "lamp.table"
        case "plant_monstera": return "leaf"
        case "rug_rose": return "rectangle"
        case "bookshelf_mini": return "books.vertical"
        default: return "sparkles"
        }
    }

    // MARK: - Data Actions

    private func loadRoom() async {
        guard let cid = env.couple?.id else { return }
        if let bal = try? await env.gateway.fetchCoinBalance(coupleId: cid) { coinBalance = bal }
        if let pet = try? await env.gateway.fetchPet(coupleId: cid) {
            petName = pet.name
            petSleeping = pet.isSleeping
        }
        if let state = try? await env.gateway.fetchRoomState(coupleId: cid) {
            if !state.placements.isEmpty { placements = state.placements }
            if !state.ownedCodes.isEmpty { ownedCodes.formUnion(state.ownedCodes) }
            catalog = state.catalog
        }
    }

    private func saveRoom() async {
        guard let cid = env.couple?.id else { return }
        do {
            try await env.gateway.saveRoomPlacements(coupleId: cid, placements: placements, framedMomentId: env.moments.first?.id)
            isEditingRoom = false
            feedbackMessage = "Đã lưu bố trí phòng chung."
        } catch {
            feedbackMessage = error.localizedDescription
        }
    }

    private func purchaseItem(_ item: RoomCatalogItem) async {
        guard let cid = env.couple?.id else { return }
        let idemKey = "buy:\(item.itemCode):\(cid.uuidString)"
        do {
            let newBal = try await env.gateway.spendCoins(coupleId: cid, idempotencyKey: idemKey, itemCode: item.itemCode)
            coinBalance = newBal
            ownedCodes.insert(item.itemCode)
            if !placements.contains(where: { $0.itemCode == item.itemCode }) {
                placements.append(RoomPlacementItem(itemCode: item.itemCode, x: 0.30, y: 0.62))
            }
            feedbackMessage = "Đã mua và đặt \"\(item.titleVi)\" vào phòng."
        } catch {
            feedbackMessage = error.localizedDescription
        }
    }
}

/// Custom warm editorial vector illustration matching M12 (window with bougainvillea, olive sofa, sleeping cat, potted tree).
private struct CozyEditorialRoomCanvas: View {
    let petSleeping: Bool
    let hasLamp: Bool
    let hasBookshelf: Bool
    let hasRug: Bool

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let wallH = h * 0.70

            // Warm cream plaster wall & light oak floorboards
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: wallH)), with: .color(Color(red: 0.96, green: 0.93, blue: 0.88)))
            ctx.fill(Path(CGRect(x: 0, y: wallH, width: w, height: h - wallH)), with: .color(Color(red: 0.88, green: 0.80, blue: 0.70)))
            // Baseboard line
            var base = Path()
            base.move(to: CGPoint(x: 0, y: wallH))
            base.addLine(to: CGPoint(x: w, y: wallH))
            ctx.stroke(base, with: .color(Color(red: 0.72, green: 0.63, blue: 0.54)), lineWidth: 1.5)

            // Large wooden sunlit window on left-center
            let winRect = CGRect(x: w * 0.14, y: h * 0.10, width: w * 0.44, height: h * 0.46)
            ctx.fill(Path(winRect), with: .color(Color(red: 0.94, green: 0.96, blue: 0.95)))
            // Bougainvillea blossoms & vines outside window
            let flowerCoords: [(Double, Double, Double)] = [
                (0.20, 0.16, 12), (0.26, 0.14, 15), (0.32, 0.18, 11),
                (0.45, 0.15, 13), (0.52, 0.20, 12), (0.19, 0.24, 10)
            ]
            for (fx, fy, r) in flowerCoords {
                ctx.fill(
                    Path(ellipseIn: CGRect(x: w * fx - r, y: h * fy - r, width: r * 2, height: r * 1.7)),
                    with: .color(Color(red: 0.78, green: 0.36, blue: 0.44).opacity(0.75))
                )
            }
            for (lx, ly) in [(0.24, 0.22), (0.38, 0.18), (0.48, 0.24)] {
                ctx.fill(
                    Path(ellipseIn: CGRect(x: w * lx - 10, y: h * ly - 6, width: 20, height: 12)),
                    with: .color(Color(red: 0.42, green: 0.57, blue: 0.41).opacity(0.75))
                )
            }
            // Window mullions
            ctx.stroke(Path(winRect), with: .color(Color(red: 0.52, green: 0.40, blue: 0.30)), lineWidth: 4)
            var mullion = Path()
            mullion.move(to: CGPoint(x: winRect.midX, y: winRect.minY))
            mullion.addLine(to: CGPoint(x: winRect.midX, y: winRect.maxY))
            mullion.move(to: CGPoint(x: winRect.minX, y: winRect.midY))
            mullion.addLine(to: CGPoint(x: winRect.maxX, y: winRect.midY))
            ctx.stroke(mullion, with: .color(Color(red: 0.52, green: 0.40, blue: 0.30)), lineWidth: 2.5)

            // Optional woven rug
            if hasRug {
                ctx.fill(
                    Path(ellipseIn: CGRect(x: w * 0.18, y: h * 0.78, width: w * 0.52, height: h * 0.14)),
                    with: .color(Color(red: 0.80, green: 0.67, blue: 0.62).opacity(0.65))
                )
            }

            // Sage-olive cozy sofa
            let sofaBack = CGRect(x: w * 0.12, y: h * 0.55, width: w * 0.54, height: h * 0.22)
            ctx.fill(Path(roundedRect: sofaBack, cornerRadius: 12), with: .color(Color(red: 0.47, green: 0.53, blue: 0.43)))
            let sofaSeat = CGRect(x: w * 0.10, y: h * 0.65, width: w * 0.58, height: h * 0.14)
            ctx.fill(Path(roundedRect: sofaSeat, cornerRadius: 10), with: .color(Color(red: 0.54, green: 0.60, blue: 0.49)))
            // Sofa wooden legs
            for lx in [w * 0.14, w * 0.62] {
                ctx.fill(Path(CGRect(x: lx, y: h * 0.79, width: 6, height: 14)), with: .color(Color(red: 0.45, green: 0.33, blue: 0.24)))
            }

            // Sleeping / awake ginger cat Mơ curled on the sofa
            let catRect = CGRect(x: w * 0.38, y: h * 0.61, width: 48, height: 28)
            ctx.fill(Path(ellipseIn: catRect), with: .color(Color(red: 0.85, green: 0.59, blue: 0.37)))
            // Ears
            var leftEar = Path()
            leftEar.move(to: CGPoint(x: catRect.minX + 6, y: catRect.minY + 6))
            leftEar.addLine(to: CGPoint(x: catRect.minX + 10, y: catRect.minY - 6))
            leftEar.addLine(to: CGPoint(x: catRect.minX + 16, y: catRect.minY + 4))
            ctx.fill(leftEar, with: .color(Color(red: 0.85, green: 0.59, blue: 0.37)))
            if petSleeping {
                ctx.draw(Text("z").font(.system(size: 11, design: .serif)).foregroundStyle(UsTwoTheme.textSecondary), at: CGPoint(x: catRect.maxX + 6, y: catRect.minY - 2))
            }

            // Terracotta potted indoor tree on right
            let potRect = CGRect(x: w * 0.74, y: h * 0.69, width: 38, height: 32)
            ctx.fill(Path(roundedRect: potRect, cornerRadius: 6), with: .color(Color(red: 0.74, green: 0.46, blue: 0.35)))
            var stem = Path()
            stem.move(to: CGPoint(x: potRect.midX, y: potRect.minY))
            stem.addLine(to: CGPoint(x: potRect.midX, y: h * 0.48))
            ctx.stroke(stem, with: .color(Color(red: 0.45, green: 0.35, blue: 0.27)), lineWidth: 3)
            for (dx, dy, rw, rh) in [(-18.0, -4.0, 26.0, 15.0), (14.0, -10.0, 26.0, 15.0), (0.0, -24.0, 28.0, 18.0), (-12.0, -18.0, 22.0, 14.0)] {
                ctx.fill(
                    Path(ellipseIn: CGRect(x: potRect.midX + dx - rw / 2, y: h * 0.55 + dy, width: rw, height: rh)),
                    with: .color(Color(red: 0.36, green: 0.51, blue: 0.36))
                )
            }

            // Optional warm lamp
            if hasLamp {
                ctx.fill(Path(CGRect(x: w * 0.05, y: h * 0.50, width: 4, height: h * 0.28)), with: .color(Color(red: 0.45, green: 0.35, blue: 0.26)))
                ctx.fill(Path(roundedRect: CGRect(x: w * 0.02, y: h * 0.44, width: 24, height: 16), cornerRadius: 4), with: .color(Color(red: 0.94, green: 0.85, blue: 0.64)))
            }

            // Wall photo frame backing on right
            let frameRect = CGRect(x: w * 0.80 - 24, y: h * 0.34 - 29, width: 48, height: 58)
            ctx.fill(Path(frameRect), with: .color(Color(red: 0.99, green: 0.97, blue: 0.94)))
            ctx.stroke(Path(frameRect), with: .color(Color(red: 0.48, green: 0.36, blue: 0.28)), lineWidth: 3)
        }
    }
}
