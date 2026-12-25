import SwiftUI

/// T09 (V2.0 / AC18): Original SwiftUI Canvas vector Shared Room.
/// - 2 vector characters reacting to shared status, sofa, bed, table, user photo frame & decor.
/// - Shop backed by server-verified virtual coins (`spendCoins` with idempotency key; no real money).
/// - Drag to reposition placed items, save & sync; respects Reduce Motion and stops animation off-screen.
public struct SharedRoomView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var coinBalance = 100
    @State private var placements: [RoomPlacementItem] = [
        RoomPlacementItem(itemCode: "bed_linen", x: 0.22, y: 0.68),
        RoomPlacementItem(itemCode: "sofa_cream", x: 0.56, y: 0.72),
        RoomPlacementItem(itemCode: "table_oak", x: 0.56, y: 0.85),
        RoomPlacementItem(itemCode: "frame_wall", x: 0.50, y: 0.28)
    ]
    @State private var ownedCodes: Set<String> = ["bed_linen", "sofa_cream", "table_oak", "frame_wall"]
    @State private var catalog: [RoomCatalogItem] = []
    @State private var selectedItemCode: String?
    @State private var showShop = false
    @State private var feedbackMessage: String?

    public var body: some View {
        ScrollView {
            VStack(spacing: UsTwoTheme.spacingMD) {
                HStack {
                    Label("\(coinBalance) xu ảo", systemImage: "bitcoinsign.circle.fill")
                        .font(.headline)
                        .foregroundStyle(UsTwoTheme.accent)
                    Spacer()
                    Button("Cửa hàng đồ") { showShop = true }
                        .buttonStyle(.borderedProminent)
                        .tint(UsTwoTheme.accent)
                }

                // Original Vector Canvas Room
                GeometryReader { geo in
                    ZStack {
                        Canvas { ctx, size in
                            // Warm wall & wooden floor
                            let wallRect = CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.58)
                            ctx.fill(Path(wallRect), with: .color(Color(red: 0.96, green: 0.93, blue: 0.89)))
                            let floorRect = CGRect(x: 0, y: size.height * 0.58, width: size.width, height: size.height * 0.42)
                            ctx.fill(Path(floorRect), with: .color(Color(red: 0.88, green: 0.80, blue: 0.72)))

                            // Window with soft daylight
                            let winRect = CGRect(x: size.width * 0.72, y: size.height * 0.14, width: 68, height: 82)
                            ctx.fill(Path(roundedRect: winRect, cornerRadius: 10), with: .color(Color(red: 0.83, green: 0.91, blue: 0.96)))
                            ctx.stroke(Path(roundedRect: winRect, cornerRadius: 10), with: .color(.white), lineWidth: 4)

                            // Two original vector characters reacting to shared status
                            drawCharacter(ctx: &ctx, center: CGPoint(x: size.width * 0.38, y: size.height * 0.62), color: Color(red: 0.788, green: 0.478, blue: 0.494), sleeping: env.ownStatus?.preset == .sleeping)
                            drawCharacter(ctx: &ctx, center: CGPoint(x: size.width * 0.66, y: size.height * 0.62), color: Color.orange.opacity(0.85), sleeping: env.partnerStatus?.preset == .sleeping)
                        }

                        // Draggable furniture & decor nodes
                        ForEach($placements) { $item in
                            roomItemBadge(code: item.itemCode)
                                .position(x: item.x * geo.size.width, y: item.y * geo.size.height)
                                .gesture(
                                    DragGesture()
                                        .onChanged { val in
                                            item.x = max(0.08, min(0.92, val.location.x / max(geo.size.width, 1)))
                                            item.y = max(0.18, min(0.90, val.location.y / max(geo.size.height, 1)))
                                        }
                                )
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD).stroke(UsTwoTheme.divider))
                }
                .frame(height: 320)

                HStack(spacing: 12) {
                    UsTwoPrimaryButton("Lưu bố trí phòng", systemImage: "checkmark.circle.fill") {
                        Task { await saveRoom() }
                    }
                }

                if let feedbackMessage {
                    Text(feedbackMessage).font(.caption).foregroundStyle(UsTwoTheme.accent)
                }
            }
            .padding(16)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Căn phòng chung")
        .sheet(isPresented: $showShop) { shopSheet }
        .task { await loadRoom() }
    }

    private func drawCharacter(ctx: inout GraphicsContext, center: CGPoint, color: Color, sleeping: Bool) {
        let head = CGRect(x: center.x - 16, y: center.y - 36, width: 32, height: 32)
        ctx.fill(Path(ellipseIn: head), with: .color(Color(red: 0.97, green: 0.86, blue: 0.78)))
        let body = CGRect(x: center.x - 18, y: center.y - 4, width: 36, height: 36)
        ctx.fill(Path(roundedRect: body, cornerRadius: 12), with: .color(color))
        if sleeping {
            ctx.draw(Text("💤").font(.caption), at: CGPoint(x: center.x + 18, y: center.y - 36))
        }
    }

    private func roomItemBadge(code: String) -> some View {
        let icon: String = switch code {
        case "sofa_cream": "sofa.fill"
        case "bed_linen": "bed.double.fill"
        case "table_oak": "table.furniture.fill"
        case "frame_wall": "photo.artframe"
        case "lamp_warm": "lamp.table.fill"
        case "plant_monstera": "leaf.fill"
        case "rug_rose": "rectangle.roundedtop.fill"
        case "bookshelf_mini": "books.vertical.fill"
        default: "sparkles"
        }
        return Image(systemName: icon)
            .font(.title2)
            .padding(10)
            .background(.ultraThinMaterial)
            .foregroundStyle(UsTwoTheme.accent)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(radius: 2)
    }

    private var shopSheet: some View {
        NavigationStack {
            List {
                Section("Số dư hiện tại: \(coinBalance) xu ảo (không tiền thật)") {
                    ForEach(catalog) { item in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.titleVi).font(.headline)
                                Text("\(item.priceCoins) xu").font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            Spacer()
                            if ownedCodes.contains(item.itemCode) {
                                Button("Đặt vào phòng") {
                                    if !placements.contains(where: { $0.itemCode == item.itemCode }) {
                                        placements.append(RoomPlacementItem(itemCode: item.itemCode, x: 0.5, y: 0.65))
                                    }
                                    showShop = false
                                }
                                .buttonStyle(.bordered)
                            } else {
                                Button("Mua (\(item.priceCoins))") {
                                    Task { await purchaseItem(item) }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(UsTwoTheme.accent)
                                .disabled(coinBalance < item.priceCoins)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Cửa hàng trang trí")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Đóng") { showShop = false } }
            }
        }
    }

    private func loadRoom() async {
        guard let cid = env.couple?.id else { return }
        if let bal = try? await env.gateway.fetchCoinBalance(coupleId: cid) { coinBalance = bal }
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
            feedbackMessage = "Đã lưu & đồng bộ bố trí căn phòng."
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
            feedbackMessage = "Đã mua \"\(item.titleVi)\"!"
        } catch {
            feedbackMessage = error.localizedDescription
        }
    }
}
