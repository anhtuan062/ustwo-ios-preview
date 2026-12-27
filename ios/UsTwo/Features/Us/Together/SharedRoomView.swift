import SwiftUI
import UIKit

/// M12 — Phòng chung / Nhà (V12 Living Interactive Cozy Home Upgrade)
/// - Real-time day/evening/night sunlit window with bougainvillea & toggleable warm lamp light cone.
/// - Renders EVERY placed catalog item at its true draggable (x, y) coordinates (sofa, bed, oak table,
///   bookshelf, warm lamp, rose rug, potted tree reflecting real LoveTree level, wall frame with selectable Moment photo).
/// - Displays the couple's actual live pet (cat/dog/rabbit, sleeping/awake, outfit) right inside the room!
/// - Edit Mode with smooth drag placement, add/remove from inventory, pick framed photo, undo, and categorized Shop.
public struct SharedRoomView: View {
    @Environment(AppEnvironment.self) private var env

    @State private var coinBalance = 120
    @State private var pet = VirtualPetState(
        species: "cat", name: "Mơ", stage: 2, xp: 140,
        happiness: 85, fullness: 75, cleanliness: 85, isSleeping: true, equippedOutfit: nil
    )
    @State private var loveTree = LoveTreeState(level: 1, growthPoints: 30, isBlooming: false, attachedMomentIds: [])
    @State private var placements: [RoomPlacementItem] = [
        RoomPlacementItem(itemCode: "sofa_cream", x: 0.42, y: 0.69),
        RoomPlacementItem(itemCode: "frame_wall", x: 0.80, y: 0.32),
        RoomPlacementItem(itemCode: "plant_monstera", x: 0.84, y: 0.68)
    ]
    @State private var savedPlacementsSnapshot: [RoomPlacementItem] = []
    @State private var ownedCodes: Set<String> = ["bed_linen", "sofa_cream", "table_oak", "frame_wall"]
    @State private var catalog: [RoomCatalogItem] = []
    @State private var selectedFramedMomentId: UUID?

    @State private var isLampOn = true
    @State private var isEditingRoom = false
    @State private var showShop = false
    @State private var showFramePicker = false
    @State private var selectedEditingItemCode: String?
    @State private var feedbackMessage: String?

    private var isEvening: Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        let hr = cal.component(.hour, from: env.clock.now)
        return hr >= 18 || hr < 6
    }

    private var hasLampPlaced: Bool {
        placements.contains(where: { $0.itemCode == "lamp_warm" })
    }

    private var activeFramedMoment: MomentItem? {
        if let sid = selectedFramedMomentId, let found = env.moments.first(where: { $0.id == sid }) {
            return found
        }
        return env.moments.first
    }

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    // Header row: Title + Lamp toggle + Coin pill
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Phòng chung")
                                .font(UsTwoTheme.editorialDisplay(30))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Text(isEvening ? "Buổi tối ấm áp của hai đứa" : "Góc nhỏ ngập nắng của hai đứa")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                        Spacer()

                        if hasLampPlaced && !isEditingRoom {
                            Button {
                                UsTwoHaptics.light()
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    isLampOn.toggle()
                                }
                            } label: {
                                Image(systemName: isLampOn ? "lightbulb.fill" : "lightbulb")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isLampOn ? UsTwoTheme.honey : UsTwoTheme.textSecondary)
                                    .frame(width: 36, height: 36)
                                    .background(UsTwoTheme.surface)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(UsTwoTheme.divider, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(isLampOn ? "Tắt đèn phòng" : "Bật đèn phòng")
                        }

                        Button {
                            UsTwoHaptics.light()
                            showShop = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "circle.inset.filled")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.honey)
                                Text("\(coinBalance) xu")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(UsTwoTheme.surface)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }

                    // Illustrated Cozy Room Scene (Dynamic Furniture + Live Pet + Love Tree + Wall Frame)
                    roomSceneCard

                    // Live Room Summary Strip
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Image(systemName: pet.isSleeping ? "moon.zzz.fill" : "pawprint.fill")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.accent)
                            Text(pet.isSleeping ? "\(pet.name) đang ngủ" : "\(pet.name) đang chơi")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(UsTwoTheme.surface)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))

                        HStack(spacing: 5) {
                            Image(systemName: "leaf.fill")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.sage)
                            Text("Cây cấp \(loveTree.level)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(UsTwoTheme.surface)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 1))

                        Spacer()
                    }

                    if isEditingRoom {
                        editRoomControls
                    } else {
                        // Clean hairline navigation rows: Chăm thú cưng & Tưới cây
                        VStack(spacing: 0) {
                            Divider().overlay(UsTwoTheme.divider)
                            NavigationLink(value: UsRoute.virtualPet) {
                                UsTwoHairlineRow(title: "Chăm \(pet.name)", systemImage: "pawprint")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)

                            NavigationLink(value: UsRoute.loveTree) {
                                UsTwoHairlineRow(title: "Tưới cây tình yêu", systemImage: "leaf")
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(UsTwoTheme.divider)
                        }

                        // Action Bar: Sửa phòng + Cửa hàng + Đổi ảnh tường
                        HStack(spacing: 10) {
                            Button {
                                UsTwoHaptics.light()
                                savedPlacementsSnapshot = placements
                                selectedEditingItemCode = nil
                                isEditingRoom = true
                                feedbackMessage = nil
                            } label: {
                                Label("Sửa phòng", systemImage: "slider.horizontal.3")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(UsTwoTheme.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            Button {
                                UsTwoHaptics.light()
                                showShop = true
                            } label: {
                                Label("Cửa hàng", systemImage: "bag")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.onAccent)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .background(UsTwoTheme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(UsTwoTactileButtonStyle())
                        }
                    }

                    if let feedbackMessage {
                        Text(feedbackMessage)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(UsTwoTheme.sage)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showShop) { shopSheet }
        .sheet(isPresented: $showFramePicker) { framePhotoPickerSheet }
        .task { await loadRoom() }
        .onAppear {
            Task { await refreshLiveCompanions() }
        }
    }

    // MARK: - Living Interactive Room Canvas

    private var roomSceneCard: some View {
        let framePos = placements.first(where: { $0.itemCode == "frame_wall" })
        let sofaPos = placements.first(where: { $0.itemCode == "sofa_cream" })
        let treePos = placements.first(where: { $0.itemCode == "plant_monstera" })

        return GeometryReader { geo in
            ZStack {
                CozyEditorialRoomCanvas(
                    placements: placements,
                    pet: pet,
                    treeLevel: loveTree.level,
                    treeBlooming: loveTree.isBlooming || loveTree.level >= 4,
                    isEvening: isEvening,
                    isLampOn: isLampOn
                )

                // Real framed Moment thumbnail positioned right inside the wall frame
                if let framePos,
                   let moment = activeFramedMoment,
                   let data = moment.localThumbnailData ?? env.mediaCache[moment.mediaId],
                   let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 54)
                        .clipped()
                        .overlay(Rectangle().stroke(Color(red: 0.45, green: 0.34, blue: 0.26), lineWidth: 3))
                        .position(x: geo.size.width * framePos.x, y: geo.size.height * framePos.y)
                        .onTapGesture {
                            if !isEditingRoom {
                                UsTwoHaptics.light()
                                showFramePicker = true
                            }
                        }
                }

                if isEditingRoom {
                    // Draggable placement handles in Edit Mode
                    ForEach($placements) { $item in
                        let isSelected = selectedEditingItemCode == item.itemCode
                        VStack(spacing: 2) {
                            Image(systemName: iconForItem(item.itemCode))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(isSelected ? UsTwoTheme.onAccent : UsTwoTheme.accent)
                                .frame(width: 34, height: 34)
                                .background(isSelected ? UsTwoTheme.accent : UsTwoTheme.surface.opacity(0.95))
                                .clipShape(Circle())
                                .overlay(Circle().stroke(UsTwoTheme.accent, lineWidth: 1.5))
                                .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                            Text(shortItemTitle(item.itemCode))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(UsTwoTheme.surface.opacity(0.92))
                                .clipShape(Capsule())
                        }
                        .position(x: item.x * geo.size.width, y: item.y * geo.size.height)
                        .onTapGesture {
                            UsTwoHaptics.light()
                            selectedEditingItemCode = item.itemCode
                        }
                        .gesture(
                            DragGesture()
                                .onChanged { val in
                                    selectedEditingItemCode = item.itemCode
                                    let minY: Double = (item.itemCode == "frame_wall") ? 0.16 : 0.44
                                    let maxY: Double = (item.itemCode == "frame_wall") ? 0.50 : 0.88
                                    item.x = max(0.10, min(0.90, val.location.x / max(geo.size.width, 1)))
                                    item.y = max(minY, min(maxY, val.location.y / max(geo.size.height, 1)))
                                }
                        )
                    }
                } else {
                    // Tappable hotspot on Pet -> VirtualPetView
                    let petX = (sofaPos?.x ?? 0.42) + 0.04
                    let petY = (sofaPos?.y ?? 0.69) - 0.05
                    Button {
                        UsTwoHaptics.light()
                        env.navigateToUs(.virtualPet)
                    } label: {
                        Color.clear.frame(width: 84, height: 68)
                    }
                    .position(x: geo.size.width * petX, y: geo.size.height * petY)
                    .accessibilityLabel("Chăm \(pet.name)")

                    // Tappable hotspot on Love Tree -> LoveTreeView
                    let tx = treePos?.x ?? 0.84
                    let ty = (treePos?.y ?? 0.68) - 0.06
                    Button {
                        UsTwoHaptics.light()
                        env.navigateToUs(.loveTree)
                    } label: {
                        Color.clear.frame(width: 72, height: 110)
                    }
                    .position(x: geo.size.width * tx, y: geo.size.height * ty)
                    .accessibilityLabel("Tưới cây tình yêu")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(UsTwoTheme.divider, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
        }
        .frame(height: 320)
    }

    // MARK: - Edit Mode Controls

    private var editRoomControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Kéo đồ trong phòng để sắp xếp vị trí.")
                    .font(.caption)
                    .foregroundStyle(UsTwoTheme.textSecondary)
                Spacer()
                if let code = selectedEditingItemCode,
                   placements.contains(where: { $0.itemCode == code }) {
                    Button("Cất \(shortItemTitle(code))") {
                        UsTwoHaptics.light()
                        placements.removeAll { $0.itemCode == code }
                        selectedEditingItemCode = nil
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.statusDanger)
                }
            }

            // Quick Owned Inventory Shelf (1-tap place or hide!)
            let ownedRoomItems = catalog.filter { $0.category != "pet_outfit" && ownedCodes.contains($0.itemCode) }
            if !ownedRoomItems.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(ownedRoomItems) { item in
                            let placed = placements.contains(where: { $0.itemCode == item.itemCode })
                            Button {
                                UsTwoHaptics.light()
                                if placed {
                                    placements.removeAll { $0.itemCode == item.itemCode }
                                    if selectedEditingItemCode == item.itemCode { selectedEditingItemCode = nil }
                                } else {
                                    let pos = defaultPosition(for: item.itemCode)
                                    placements.append(RoomPlacementItem(itemCode: item.itemCode, x: pos.x, y: pos.y))
                                    selectedEditingItemCode = item.itemCode
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: iconForItem(item.itemCode))
                                        .font(.caption2)
                                    Text(item.titleVi)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Image(systemName: placed ? "checkmark.circle.fill" : "plus.circle")
                                        .font(.caption2)
                                }
                                .foregroundStyle(placed ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(placed ? UsTwoTheme.accent : UsTwoTheme.surface)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(placed ? Color.clear : UsTwoTheme.divider, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    showFramePicker = true
                } label: {
                    Label("Đổi ảnh tường", systemImage: "photo")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    showShop = true
                } label: {
                    Label("Cửa hàng", systemImage: "bag")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Button("Hoàn tác") {
                    placements = savedPlacementsSnapshot
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(UsTwoTheme.textSecondary)
                .padding(.horizontal, 14)
                .frame(minHeight: 42)
                .background(UsTwoTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 10) {
                Button("Hủy") {
                    placements = savedPlacementsSnapshot
                    isEditingRoom = false
                    selectedEditingItemCode = nil
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(UsTwoTheme.textSecondary)
                .frame(minWidth: 88, minHeight: 48)
                .background(UsTwoTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                UsTwoPrimaryButton("Lưu phòng") {
                    Task { await saveRoom() }
                }
            }
        }
    }

    // MARK: - Wall Frame Moment Picker Sheet

    private var framePhotoPickerSheet: some View {
        NavigationStack {
            ScrollView {
                let photoMoments = env.moments.filter { $0.recalledAt == nil }
                if photoMoments.isEmpty {
                    UsTwoEmptyStateView(
                        icon: "photo",
                        title: "Chưa có khoảnh khắc nào",
                        subtitle: "Chụp một tấm ảnh khoảnh khắc để treo lên khung tường phòng chung."
                    )
                    .padding(.top, 40)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(photoMoments) { moment in
                            let isChosen = activeFramedMoment?.id == moment.id
                            Button {
                                UsTwoHaptics.light()
                                selectedFramedMomentId = moment.id
                                showFramePicker = false
                                Task { await saveRoom() }
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    Group {
                                        if let data = moment.localThumbnailData ?? env.mediaCache[moment.mediaId],
                                           let img = UIImage(data: data) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                        } else {
                                            UsTwoTheme.surfaceElevated
                                        }
                                    }
                                    .frame(height: 110)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(isChosen ? UsTwoTheme.accent : Color.clear, lineWidth: 2.5)
                                    )

                                    if isChosen {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(UsTwoTheme.accent)
                                            .background(Color.white.clipShape(Circle()))
                                            .padding(6)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .background(UsTwoTheme.background.ignoresSafeArea())
            .navigationTitle("Chọn ảnh treo tường")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Đóng") { showFramePicker = false } }
            }
        }
    }

    // MARK: - Categorized Shop Sheet

    private var shopSheet: some View {
        let roomCatalog = catalog.filter { $0.category != "pet_outfit" }
        let outfitCatalog = catalog.filter { $0.category == "pet_outfit" }

        return NavigationStack {
            List {
                Section(
                    header: Text("Nội thất & Trang trí · Xu hiện có: \(coinBalance) xu"),
                    footer: Text("Xu được tích từ tưới cây, chăm thú cưng và trả lời câu hỏi mỗi ngày. Không dùng tiền thật.")
                ) {
                    ForEach(roomCatalog) { item in
                        shopRow(item: item, isOutfit: false)
                    }
                }

                if !outfitCatalog.isEmpty {
                    Section("Phụ kiện cho \(pet.name)") {
                        ForEach(outfitCatalog) { item in
                            shopRow(item: item, isOutfit: true)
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

    private func shopRow(item: RoomCatalogItem, isOutfit: Bool) -> some View {
        let owned = ownedCodes.contains(item.itemCode)
        let canAfford = coinBalance >= item.priceCoins
        let placed = placements.contains(where: { $0.itemCode == item.itemCode })
        let equipped = isOutfit && pet.equippedOutfit == item.itemCode

        return HStack(spacing: 12) {
            Image(systemName: iconForItem(item.itemCode))
                .font(.body.weight(.semibold))
                .foregroundStyle(UsTwoTheme.accent)
                .frame(width: 34, height: 34)
                .background(UsTwoTheme.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.titleVi)
                    .font(.body.weight(.medium))
                if owned {
                    Text(isOutfit ? (equipped ? "Đang mặc cho \(pet.name)" : "Đã có trong tủ đồ") : (placed ? "Đang đặt trong phòng" : "Đã có trong kho"))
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
                if isOutfit {
                    Button(equipped ? "Đang mặc" : "Mặc ngay") {
                        Task { await equipPetOutfit(item.itemCode) }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(equipped ? UsTwoTheme.textSecondary : UsTwoTheme.accent)
                    .disabled(equipped)
                } else {
                    Button(placed ? "Cất kho" : "Đặt vào") {
                        UsTwoHaptics.light()
                        if placed {
                            placements.removeAll { $0.itemCode == item.itemCode }
                        } else {
                            let pos = defaultPosition(for: item.itemCode)
                            placements.append(RoomPlacementItem(itemCode: item.itemCode, x: pos.x, y: pos.y))
                        }
                        showShop = false
                        Task { await saveRoom() }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(placed ? UsTwoTheme.textSecondary : UsTwoTheme.accent)
                }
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

    private func iconForItem(_ code: String) -> String {
        switch code {
        case "sofa_cream": return "sofa.fill"
        case "bed_linen": return "bed.double.fill"
        case "table_oak": return "table.furniture.fill"
        case "frame_wall": return "photo.artframe"
        case "lamp_warm": return "lamp.floor.fill"
        case "plant_monstera": return "leaf.fill"
        case "rug_rose": return "rectangle.fill"
        case "bookshelf_mini": return "books.vertical.fill"
        case "outfit_scarf": return "tshirt.fill"
        case "outfit_hat": return "graduationcap.fill"
        default: return "sparkles"
        }
    }

    private func defaultPosition(for code: String) -> (x: Double, y: Double) {
        switch code {
        case "sofa_cream": return (0.42, 0.69)
        case "bed_linen": return (0.24, 0.72)
        case "table_oak": return (0.50, 0.82)
        case "frame_wall": return (0.80, 0.32)
        case "lamp_warm": return (0.14, 0.68)
        case "plant_monstera": return (0.84, 0.72)
        case "rug_rose": return (0.48, 0.84)
        case "bookshelf_mini": return (0.14, 0.56)
        default: return (0.50, 0.70)
        }
    }

    private func shortItemTitle(_ code: String) -> String {
        switch code {
        case "sofa_cream": return "Sofa"
        case "bed_linen": return "Giường"
        case "table_oak": return "Bàn trà"
        case "frame_wall": return "Khung ảnh"
        case "lamp_warm": return "Đèn"
        case "plant_monstera": return "Cây"
        case "rug_rose": return "Thảm"
        case "bookshelf_mini": return "Kệ sách"
        default: return code
        }
    }

    // MARK: - Data Actions

    private func loadRoom() async {
        guard let cid = env.couple?.id else { return }
        if let bal = try? await env.gateway.fetchCoinBalance(coupleId: cid) { coinBalance = bal }
        if let loadedPet = try? await env.gateway.fetchPet(coupleId: cid) { pet = loadedPet }
        if let loadedTree = try? await env.gateway.fetchLoveTree(coupleId: cid) { loveTree = loadedTree }
        if let state = try? await env.gateway.fetchRoomState(coupleId: cid) {
            if !state.placements.isEmpty { placements = state.placements }
            if !state.ownedCodes.isEmpty { ownedCodes.formUnion(state.ownedCodes) }
            catalog = state.catalog
        }
        if let latest = activeFramedMoment, latest.localThumbnailData == nil && env.mediaCache[latest.mediaId] == nil {
            _ = await env.loadMediaData(mediaId: latest.mediaId)
        }
    }

    private func refreshLiveCompanions() async {
        guard let cid = env.couple?.id else { return }
        if let loadedPet = try? await env.gateway.fetchPet(coupleId: cid) { pet = loadedPet }
        if let loadedTree = try? await env.gateway.fetchLoveTree(coupleId: cid) { loveTree = loadedTree }
        if let bal = try? await env.gateway.fetchCoinBalance(coupleId: cid) { coinBalance = bal }
    }

    private func saveRoom() async {
        guard let cid = env.couple?.id else { return }
        do {
            try await env.gateway.saveRoomPlacements(coupleId: cid, placements: placements, framedMomentId: activeFramedMoment?.id)
            isEditingRoom = false
            selectedEditingItemCode = nil
            feedbackMessage = "Đã lưu bố trí phòng chung."
            UsTwoHaptics.success()
        } catch {
            feedbackMessage = error.localizedDescription
        }
    }

    private func equipPetOutfit(_ outfitCode: String) async {
        guard let cid = env.couple?.id else { return }
        let prev = pet
        pet.equippedOutfit = outfitCode
        do {
            try await env.gateway.updatePet(coupleId: cid, pet: pet)
            feedbackMessage = "Đã mặc phụ kiện mới cho \(pet.name)."
            UsTwoHaptics.success()
            showShop = false
        } catch {
            pet = prev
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
            if item.category == "pet_outfit" {
                await equipPetOutfit(item.itemCode)
                return
            }
            if !placements.contains(where: { $0.itemCode == item.itemCode }) {
                let pos = defaultPosition(for: item.itemCode)
                placements.append(RoomPlacementItem(itemCode: item.itemCode, x: pos.x, y: pos.y))
                try? await env.gateway.saveRoomPlacements(coupleId: cid, placements: placements, framedMomentId: activeFramedMoment?.id)
            }
            feedbackMessage = "Đã mua và đặt \"\(item.titleVi)\" vào phòng."
            UsTwoHaptics.success()
        } catch {
            feedbackMessage = error.localizedDescription
        }
    }
}

/// Custom warm editorial vector illustration rendering EVERY placed item at its true (x, y) coordinates,
/// real-time day/evening window light, warm lamp glow cone, living Love Tree level, and live Pet species/outfit.
private struct CozyEditorialRoomCanvas: View {
    let placements: [RoomPlacementItem]
    let pet: VirtualPetState
    let treeLevel: Int
    let treeBlooming: Bool
    let isEvening: Bool
    let isLampOn: Bool

    private func pos(of code: String) -> RoomPlacementItem? {
        placements.first(where: { $0.itemCode == code })
    }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let wallH = h * 0.68

            // 1. Wall & Warm Oak Floorboards
            let wallColor = isEvening ? Color(red: 0.87, green: 0.82, blue: 0.76) : Color(red: 0.96, green: 0.93, blue: 0.88)
            let floorColor = isEvening ? Color(red: 0.76, green: 0.68, blue: 0.59) : Color(red: 0.88, green: 0.80, blue: 0.70)
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: wallH)), with: .color(wallColor))
            ctx.fill(Path(CGRect(x: 0, y: wallH, width: w, height: h - wallH)), with: .color(floorColor))

            // Subtle floor plank lines
            for frac in [0.76, 0.84, 0.92] {
                var plank = Path()
                plank.move(to: CGPoint(x: 0, y: h * frac))
                plank.addLine(to: CGPoint(x: w, y: h * frac))
                ctx.stroke(plank, with: .color(Color(red: 0.68, green: 0.58, blue: 0.48).opacity(0.32)), lineWidth: 1)
            }
            var base = Path()
            base.move(to: CGPoint(x: 0, y: wallH))
            base.addLine(to: CGPoint(x: w, y: wallH))
            ctx.stroke(base, with: .color(Color(red: 0.68, green: 0.58, blue: 0.48)), lineWidth: 2)

            // 2. Large Sunlit / Starlit Wooden Window with Bougainvillea
            let winRect = CGRect(x: w * 0.16, y: h * 0.08, width: w * 0.44, height: h * 0.44)
            let skyColor = isEvening ? Color(red: 0.16, green: 0.20, blue: 0.34) : Color(red: 0.88, green: 0.94, blue: 0.96)
            ctx.fill(Path(winRect), with: .color(skyColor))

            if isEvening {
                ctx.fill(Path(ellipseIn: CGRect(x: winRect.maxX - 36, y: winRect.minY + 14, width: 18, height: 18)), with: .color(Color(red: 1.0, green: 0.93, blue: 0.70)))
                ctx.fill(Path(ellipseIn: CGRect(x: winRect.maxX - 31, y: winRect.minY + 12, width: 16, height: 16)), with: .color(skyColor))
                for (sx, sy) in [(0.22, 0.14), (0.31, 0.18), (0.44, 0.13), (0.28, 0.28)] {
                    ctx.fill(Path(ellipseIn: CGRect(x: w * sx, y: h * sy, width: 2.5, height: 2.5)), with: .color(.white.opacity(0.85)))
                }
            } else {
                // Soft warm sunbeam slanting across room floor
                var beam = Path()
                beam.move(to: CGPoint(x: winRect.minX + 12, y: winRect.maxY))
                beam.addLine(to: CGPoint(x: winRect.maxX - 8, y: winRect.maxY))
                beam.addLine(to: CGPoint(x: winRect.maxX + 44, y: h * 0.94))
                beam.addLine(to: CGPoint(x: winRect.minX - 18, y: h * 0.94))
                beam.closeSubpath()
                ctx.fill(beam, with: .color(Color(red: 1.0, green: 0.95, blue: 0.80).opacity(0.24)))
            }

            // Bougainvillea blossoms outside window
            let flowerCoords: [(Double, Double, Double)] = [
                (0.21, 0.14, 11), (0.27, 0.12, 14), (0.34, 0.16, 10),
                (0.47, 0.13, 12), (0.54, 0.18, 11), (0.20, 0.22, 9)
            ]
            for (fx, fy, r) in flowerCoords {
                ctx.fill(
                    Path(ellipseIn: CGRect(x: w * fx - r, y: h * fy - r, width: r * 2, height: r * 1.65)),
                    with: .color(Color(red: 0.78, green: 0.36, blue: 0.44).opacity(isEvening ? 0.55 : 0.82))
                )
            }
            for (lx, ly) in [(0.25, 0.20), (0.40, 0.16), (0.50, 0.22)] {
                ctx.fill(
                    Path(ellipseIn: CGRect(x: w * lx - 10, y: h * ly - 6, width: 20, height: 12)),
                    with: .color(Color(red: 0.38, green: 0.55, blue: 0.38).opacity(isEvening ? 0.55 : 0.78))
                )
            }
            ctx.stroke(Path(winRect), with: .color(Color(red: 0.52, green: 0.40, blue: 0.30)), lineWidth: 4)
            var mullion = Path()
            mullion.move(to: CGPoint(x: winRect.midX, y: winRect.minY))
            mullion.addLine(to: CGPoint(x: winRect.midX, y: winRect.maxY))
            mullion.move(to: CGPoint(x: winRect.minX, y: winRect.midY))
            mullion.addLine(to: CGPoint(x: winRect.maxX, y: winRect.midY))
            ctx.stroke(mullion, with: .color(Color(red: 0.52, green: 0.40, blue: 0.30)), lineWidth: 2.5)

            // 3. Woven Rose Rug (at its placed coordinates)
            if let rug = pos(of: "rug_rose") {
                let rx = w * rug.x
                let ry = h * rug.y
                ctx.fill(
                    Path(ellipseIn: CGRect(x: rx - w * 0.26, y: ry - h * 0.065, width: w * 0.52, height: h * 0.13)),
                    with: .color(Color(red: 0.82, green: 0.65, blue: 0.61).opacity(0.75))
                )
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: rx - w * 0.22, y: ry - h * 0.048, width: w * 0.44, height: h * 0.096)),
                    with: .color(Color.white.opacity(0.35)),
                    lineWidth: 1.2
                )
            }

            // 4. Mini Bookshelf (at its placed coordinates)
            if let shelf = pos(of: "bookshelf_mini") {
                let sx = w * shelf.x
                let sy = h * shelf.y
                let sRect = CGRect(x: sx - 24, y: sy - 42, width: 48, height: 68)
                ctx.fill(Path(roundedRect: sRect, cornerRadius: 5), with: .color(Color(red: 0.54, green: 0.40, blue: 0.30)))
                for row in 0..<3 {
                    let ry = sRect.minY + 8 + CGFloat(row) * 20
                    ctx.fill(Path(CGRect(x: sRect.minX + 4, y: ry, width: sRect.width - 8, height: 15)), with: .color(Color(red: 0.39, green: 0.28, blue: 0.21)))
                    let colors = [Color(red: 0.78, green: 0.36, blue: 0.42), Color(red: 0.42, green: 0.58, blue: 0.45), Color(red: 0.88, green: 0.72, blue: 0.38), Color(red: 0.40, green: 0.54, blue: 0.72)]
                    for b in 0..<4 {
                        ctx.fill(Path(CGRect(x: sRect.minX + 6 + CGFloat(b) * 9, y: ry + 2, width: 7, height: 13)), with: .color(colors[(b + row) % colors.count]))
                    }
                }
            }

            // 5. Wall Photo Frame Backing (at its placed coordinates)
            if let frame = pos(of: "frame_wall") {
                let fx = w * frame.x
                let fy = h * frame.y
                let frameRect = CGRect(x: fx - 24, y: fy - 29, width: 48, height: 58)
                ctx.fill(Path(frameRect), with: .color(Color(red: 0.99, green: 0.97, blue: 0.94)))
                ctx.stroke(Path(frameRect), with: .color(Color(red: 0.48, green: 0.36, blue: 0.28)), lineWidth: 3)
            }

            // 6. Linen Bed (at its placed coordinates)
            if let bed = pos(of: "bed_linen") {
                let bx = w * bed.x
                let by = h * bed.y
                ctx.fill(Path(roundedRect: CGRect(x: bx - 44, y: by - 26, width: 88, height: 22), cornerRadius: 6), with: .color(Color(red: 0.58, green: 0.45, blue: 0.34)))
                ctx.fill(Path(roundedRect: CGRect(x: bx - 46, y: by - 10, width: 92, height: 32), cornerRadius: 8), with: .color(Color(red: 0.95, green: 0.92, blue: 0.88)))
                ctx.fill(Path(roundedRect: CGRect(x: bx - 46, y: by + 2, width: 92, height: 20), cornerRadius: 6), with: .color(Color(red: 0.76, green: 0.56, blue: 0.54)))
                ctx.fill(Path(roundedRect: CGRect(x: bx - 36, y: by - 14, width: 28, height: 12), cornerRadius: 5), with: .color(.white))
                ctx.fill(Path(roundedRect: CGRect(x: bx + 8, y: by - 14, width: 28, height: 12), cornerRadius: 5), with: .color(.white))
            }

            // 7. Cozy Sofa (at its placed coordinates)
            if let sofa = pos(of: "sofa_cream") {
                let sx = w * sofa.x
                let sy = h * sofa.y
                let sofaBack = CGRect(x: sx - w * 0.25, y: sy - h * 0.13, width: w * 0.50, height: h * 0.19)
                ctx.fill(Path(roundedRect: sofaBack, cornerRadius: 12), with: .color(Color(red: 0.46, green: 0.53, blue: 0.43)))
                let sofaSeat = CGRect(x: sx - w * 0.27, y: sy - h * 0.04, width: w * 0.54, height: h * 0.13)
                ctx.fill(Path(roundedRect: sofaSeat, cornerRadius: 10), with: .color(Color(red: 0.54, green: 0.61, blue: 0.49)))
                // Cushions
                ctx.fill(Path(roundedRect: CGRect(x: sofaBack.minX + 10, y: sofaBack.minY + 10, width: 28, height: 24), cornerRadius: 6), with: .color(Color(red: 0.94, green: 0.87, blue: 0.78)))
                for lx in [sofaSeat.minX + 10, sofaSeat.maxX - 16] {
                    ctx.fill(Path(CGRect(x: lx, y: sofaSeat.maxY, width: 6, height: 12)), with: .color(Color(red: 0.45, green: 0.33, blue: 0.24)))
                }
            }

            // 8. Oak Coffee Table (at its placed coordinates)
            if let table = pos(of: "table_oak") {
                let tx = w * table.x
                let ty = h * table.y
                ctx.fill(Path(roundedRect: CGRect(x: tx - 38, y: ty - 8, width: 76, height: 10), cornerRadius: 4), with: .color(Color(red: 0.64, green: 0.48, blue: 0.35)))
                ctx.fill(Path(CGRect(x: tx - 30, y: ty + 2, width: 5, height: 16)), with: .color(Color(red: 0.50, green: 0.36, blue: 0.25)))
                ctx.fill(Path(CGRect(x: tx + 25, y: ty + 2, width: 5, height: 16)), with: .color(Color(red: 0.50, green: 0.36, blue: 0.25)))
                // Tiny twin tea mugs
                ctx.fill(Path(roundedRect: CGRect(x: tx - 14, y: ty - 16, width: 9, height: 8), cornerRadius: 2), with: .color(.white))
                ctx.fill(Path(roundedRect: CGRect(x: tx + 5, y: ty - 16, width: 9, height: 8), cornerRadius: 2), with: .color(Color(red: 0.86, green: 0.65, blue: 0.66)))
            }

            // 9. Live Pet rendered directly in the room (follows sofa or center floor!)
            let petAnchorX = w * ((pos(of: "sofa_cream")?.x ?? 0.42) + 0.04)
            let petAnchorY = h * ((pos(of: "sofa_cream")?.y ?? 0.69) - 0.04)
            let petFur: Color = switch pet.species {
            case "dog": Color(red: 0.80, green: 0.63, blue: 0.44)
            case "rabbit": Color(red: 0.96, green: 0.93, blue: 0.90)
            default: Color(red: 0.88, green: 0.60, blue: 0.36)
            }
            let petRect = CGRect(x: petAnchorX - 24, y: petAnchorY - 14, width: 48, height: 28)
            ctx.fill(Path(ellipseIn: petRect), with: .color(petFur))
            // Species ears
            if pet.species == "rabbit" {
                ctx.fill(Path(ellipseIn: CGRect(x: petRect.minX + 6, y: petRect.minY - 16, width: 7, height: 20)), with: .color(petFur))
                ctx.fill(Path(ellipseIn: CGRect(x: petRect.minX + 16, y: petRect.minY - 16, width: 7, height: 20)), with: .color(petFur))
            } else {
                var lEar = Path()
                lEar.move(to: CGPoint(x: petRect.minX + 5, y: petRect.minY + 6))
                lEar.addLine(to: CGPoint(x: petRect.minX + 10, y: petRect.minY - 7))
                lEar.addLine(to: CGPoint(x: petRect.minX + 17, y: petRect.minY + 4))
                ctx.fill(lEar, with: .color(petFur))
            }
            if pet.equippedOutfit == "outfit_scarf" {
                ctx.fill(Path(roundedRect: CGRect(x: petRect.minX + 4, y: petRect.midY - 2, width: 26, height: 6), cornerRadius: 3), with: .color(UsTwoTheme.accent))
            } else if pet.equippedOutfit == "outfit_hat" {
                ctx.fill(Path(ellipseIn: CGRect(x: petRect.minX + 4, y: petRect.minY - 8, width: 22, height: 8)), with: .color(UsTwoTheme.accent))
            }
            if pet.isSleeping {
                ctx.draw(Text("z Z").font(.system(size: 11, design: .serif)).foregroundStyle(UsTwoTheme.textSecondary), at: CGPoint(x: petRect.maxX + 8, y: petRect.minY - 4))
            }

            // 10. Living Potted Tree (always shown at plant_monstera pos or default right corner, scales with LoveTree level!)
            let treeAnchor = pos(of: "plant_monstera")
            let tx = w * (treeAnchor?.x ?? 0.84)
            let ty = h * (treeAnchor?.y ?? 0.72)
            let potRect = CGRect(x: tx - 19, y: ty - 14, width: 38, height: 32)
            ctx.fill(Path(roundedRect: potRect, cornerRadius: 6), with: .color(Color(red: 0.74, green: 0.46, blue: 0.35)))
            var stem = Path()
            stem.move(to: CGPoint(x: potRect.midX, y: potRect.minY))
            stem.addLine(to: CGPoint(x: potRect.midX, y: potRect.minY - 46))
            ctx.stroke(stem, with: .color(Color(red: 0.45, green: 0.35, blue: 0.27)), lineWidth: 3.5)
            let scale = min(1.25, 0.85 + Double(treeLevel) * 0.08)
            for (dx, dy, rw, rh) in [(-18.0, -28.0, 26.0, 15.0), (14.0, -34.0, 26.0, 15.0), (0.0, -48.0, 30.0, 19.0), (-12.0, -42.0, 22.0, 14.0)] {
                ctx.fill(
                    Path(ellipseIn: CGRect(x: potRect.midX + dx - (rw * scale) / 2, y: potRect.minY + dy, width: rw * scale, height: rh * scale)),
                    with: .color(Color(red: 0.34, green: 0.52, blue: 0.35))
                )
            }
            if treeBlooming {
                for (dx, dy) in [(-12.0, -38.0), (4.0, -44.0), (14.0, -32.0)] {
                    ctx.fill(Path(ellipseIn: CGRect(x: potRect.midX + dx - 3.5, y: potRect.minY + dy - 3.5, width: 7, height: 7)), with: .color(Color(red: 0.96, green: 0.68, blue: 0.74)))
                }
            }

            // 11. Warm Floor Lamp with Optional Glowing Cone (at its placed coordinates)
            if let lamp = pos(of: "lamp_warm") {
                let lx = w * lamp.x
                let ly = h * lamp.y
                if isLampOn {
                    var glow = Path()
                    glow.move(to: CGPoint(x: lx - 12, y: ly - 24))
                    glow.addLine(to: CGPoint(x: lx + 12, y: ly - 24))
                    glow.addLine(to: CGPoint(x: lx + 46, y: ly + 44))
                    glow.addLine(to: CGPoint(x: lx - 46, y: ly + 44))
                    glow.closeSubpath()
                    ctx.fill(glow, with: .color(Color(red: 1.0, green: 0.88, blue: 0.56).opacity(isEvening ? 0.34 : 0.16)))
                }
                ctx.fill(Path(CGRect(x: lx - 2, y: ly - 24, width: 4, height: 58)), with: .color(Color(red: 0.45, green: 0.35, blue: 0.26)))
                ctx.fill(Path(roundedRect: CGRect(x: lx - 14, y: ly - 40, width: 28, height: 18), cornerRadius: 5), with: .color(isLampOn ? Color(red: 0.98, green: 0.89, blue: 0.64) : Color(red: 0.85, green: 0.81, blue: 0.74)))
            }
        }
    }
}
