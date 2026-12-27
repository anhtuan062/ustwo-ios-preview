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
    @State private var placements: [RoomPlacementItem] = []
    @State private var savedPlacementsSnapshot: [RoomPlacementItem] = []
    @State private var roomLoadError: String?
    @State private var dragOrigins: [String: CGPoint] = [:]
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
        let availableMoments = env.moments.filter { $0.recalledAt == nil }
        if let sid = selectedFramedMomentId, let found = availableMoments.first(where: { $0.id == sid }) {
            return found
        }
        return availableMoments.first
    }

    private var activeFramedPhotoData: Data? {
        guard let moment = activeFramedMoment else { return nil }
        return moment.localThumbnailData ?? env.mediaCache[moment.mediaId]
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
                    if let roomLoadError {
                        HStack(spacing: 10) {
                            Text("Không tải được dữ liệu phòng: \(roomLoadError)")
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Spacer(minLength: 0)
                            Button("Thử lại") { Task { await loadRoom() } }
                                .font(.footnote.weight(.semibold))
                        }
                    }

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
        return GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: isEvening
                        ? [Color(red: 0.20, green: 0.22, blue: 0.31), Color(red: 0.46, green: 0.39, blue: 0.36)]
                        : [Color(red: 0.88, green: 0.93, blue: 0.94), Color(red: 0.82, green: 0.75, blue: 0.66)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                Interactive3DCompanionView(
                    scene: .room(
                        placements: placements,
                        petSpecies: pet.species,
                        petSleeping: pet.isSleeping,
                        petStage: pet.stage,
                        petHungry: pet.fullness < 55,
                        petHappy: pet.happiness >= 70 && !pet.isSleeping,
                        petOutfit: pet.equippedOutfit,
                        treeLevel: loveTree.level,
                        treeBlooming: loveTree.isBlooming || loveTree.level >= 4,
                        isEvening: isEvening,
                        isLampOn: isLampOn,
                        framedPhotoData: activeFramedPhotoData
                    ),
                    fallbackView: AnyView(CozyEditorialRoomCanvas(
                        placements: placements,
                        pet: pet,
                        treeLevel: loveTree.level,
                        treeBlooming: loveTree.isBlooming || loveTree.level >= 4,
                        isEvening: isEvening,
                        isLampOn: isLampOn
                    ))
                )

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
                                    if dragOrigins[item.itemCode] == nil {
                                        dragOrigins[item.itemCode] = CGPoint(x: CGFloat(item.x), y: CGFloat(item.y))
                                    }
                                    guard let origin = dragOrigins[item.itemCode] else { return }
                                    let proposed = clampedPlacement(
                                        for: item.itemCode,
                                        x: Double(origin.x) + Double(val.translation.width / max(geo.size.width, 1)),
                                        y: Double(origin.y) + Double(val.translation.height / max(geo.size.height, 1))
                                    )
                                    if canPlace(item.itemCode, at: proposed, among: placements, excluding: item.itemCode) {
                                        item.x = proposed.x
                                        item.y = proposed.y
                                    }
                                }
                                .onEnded { _ in dragOrigins[item.itemCode] = nil }
                        )
                    }
                } else if placements.contains(where: { $0.itemCode == "frame_wall" }) {
                    Button {
                        UsTwoHaptics.light()
                        showFramePicker = true
                    } label: {
                        Label("Ảnh tường", systemImage: "photo")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(.regularMaterial, in: Capsule())
                            .overlay(Capsule().stroke(UsTwoTheme.divider, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Đổi ảnh trong khung tường")
                    .position(x: geo.size.width - 55, y: geo.size.height - 27)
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
                                let closeEditor = !isEditingRoom
                                selectedFramedMomentId = moment.id
                                if !placements.contains(where: { $0.itemCode == "frame_wall" }) {
                                    let position = defaultPosition(for: "frame_wall")
                                    placements.append(RoomPlacementItem(itemCode: "frame_wall", x: position.x, y: position.y))
                                }
                                showFramePicker = false
                                Task {
                                    if moment.localThumbnailData == nil && env.mediaCache[moment.mediaId] == nil {
                                        _ = await env.loadMediaData(mediaId: moment.mediaId)
                                    }
                                    await saveRoom(closeEditor: closeEditor)
                                }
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
        let preferred: (x: Double, y: Double)
        switch code {
        case "sofa_cream": preferred = (0.30, 0.68)
        case "bed_linen": preferred = (0.76, 0.68)
        case "table_oak": preferred = (0.54, 0.88)
        case "frame_wall": preferred = (0.82, 0.30)
        case "lamp_warm": preferred = (0.16, 0.84)
        case "plant_monstera": preferred = (0.86, 0.50)
        case "rug_rose": preferred = (0.50, 0.76)
        case "bookshelf_mini": preferred = (0.15, 0.55)
        default: preferred = (0.50, 0.70)
        }
        return nearestOpenPosition(for: code, around: preferred, among: placements)
    }

    private func footprint(for code: String) -> (width: Double, height: Double)? {
        switch code {
        case "sofa_cream": return (0.48, 0.13)
        case "bed_linen": return (0.36, 0.16)
        case "table_oak": return (0.25, 0.10)
        case "frame_wall": return (0.15, 0.18)
        case "lamp_warm": return (0.13, 0.10)
        case "plant_monstera": return (0.22, 0.18)
        case "bookshelf_mini": return (0.16, 0.08)
        case "rug_rose": return nil // Rugs intentionally sit under furniture.
        default: return (0.18, 0.18)
        }
    }

    private func clampedPlacement(for code: String, x: Double, y: Double) -> (x: Double, y: Double) {
        let size = footprint(for: code) ?? (0.08, 0.08)
        let halfWidth = size.width / 2 + 0.02
        let halfHeight = size.height / 2 + 0.02
        let minY = code == "frame_wall" ? 0.16 : 0.50
        let maxY = code == "frame_wall" ? 0.46 : 0.88
        return (
            min(0.96 - halfWidth, max(0.04 + halfWidth, x)),
            min(maxY, max(minY, y))
        )
    }

    private func canPlace(
        _ code: String,
        at position: (x: Double, y: Double),
        among existing: [RoomPlacementItem],
        excluding excludedCode: String? = nil
    ) -> Bool {
        guard let size = footprint(for: code) else { return true }
        for other in existing where other.itemCode != excludedCode {
            if (code == "frame_wall") != (other.itemCode == "frame_wall") { continue }
            guard let otherSize = footprint(for: other.itemCode) else { continue }
            let overlapsX = abs(position.x - other.x) < (size.width + otherSize.width) / 2 + 0.006
            let overlapsY = abs(position.y - other.y) < (size.height + otherSize.height) / 2 + 0.006
            if overlapsX && overlapsY { return false }
        }
        return true
    }

    private func nearestOpenPosition(
        for code: String,
        around preferred: (x: Double, y: Double),
        among existing: [RoomPlacementItem]
    ) -> (x: Double, y: Double) {
        let origin = clampedPlacement(for: code, x: preferred.x, y: preferred.y)
        var candidates = [origin]
        let yRange: ClosedRange<Double> = code == "frame_wall" ? 0.18...0.44 : 0.52...0.88
        for x in stride(from: 0.14, through: 0.86, by: 0.08) {
            for y in stride(from: yRange.lowerBound, through: yRange.upperBound, by: 0.08) {
                candidates.append(clampedPlacement(for: code, x: x, y: y))
            }
        }
        return candidates
            .sorted {
                pow($0.x - origin.x, 2) + pow($0.y - origin.y, 2)
                    < pow($1.x - origin.x, 2) + pow($1.y - origin.y, 2)
            }
            .first(where: { canPlace(code, at: $0, among: existing) }) ?? origin
    }

    private func resolveOverlappingPlacements(_ source: [RoomPlacementItem]) -> [RoomPlacementItem] {
        var seenCodes = Set<String>()
        let uniqueSource = source.filter { seenCodes.insert($0.itemCode).inserted }
        let priority: [String: Int] = [
            "plant_monstera": 0, "sofa_cream": 1, "bed_linen": 2,
            "bookshelf_mini": 3, "table_oak": 4, "lamp_warm": 5,
            "rug_rose": 6, "frame_wall": 7
        ]
        let ordered = uniqueSource.sorted {
            (priority[$0.itemCode] ?? 8) < (priority[$1.itemCode] ?? 8)
        }
        var resolved: [RoomPlacementItem] = []
        for var item in ordered {
            if item.itemCode == "rug_rose",
               abs(item.x - 0.50) < 0.01,
               abs(item.y - 0.84) < 0.01 {
                item.x = 0.50
                item.y = 0.76
            }
            let preferred = clampedPlacement(for: item.itemCode, x: item.x, y: item.y)
            let position = nearestOpenPosition(for: item.itemCode, around: preferred, among: resolved)
            item.x = position.x
            item.y = position.y
            resolved.append(item)
        }
        let byCode = Dictionary(uniqueKeysWithValues: resolved.map { ($0.itemCode, $0) })
        return uniqueSource.compactMap { byCode[$0.itemCode] }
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
        roomLoadError = nil
        let state: (placements: [RoomPlacementItem], framedMomentId: UUID?, ownedCodes: Set<String>, catalog: [RoomCatalogItem], isInitialized: Bool)
        do {
            state = try await env.gateway.fetchRoomState(coupleId: cid)
        } catch {
            roomLoadError = error.localizedDescription
            return
        }
        let starter: [RoomPlacementItem] = [
            RoomPlacementItem(itemCode: "sofa_cream", x: 0.30, y: 0.68),
            RoomPlacementItem(itemCode: "frame_wall", x: 0.82, y: 0.30),
            RoomPlacementItem(itemCode: "plant_monstera", x: 0.86, y: 0.50)
        ]
        let source = state.isInitialized ? state.placements : starter
        let arranged = resolveOverlappingPlacements(source)
        placements = arranged
        selectedFramedMomentId = state.framedMomentId
        savedPlacementsSnapshot = arranged
        if state.isInitialized && arranged != state.placements {
            feedbackMessage = "Đã tách các món đang chồng lấn. Lưu phòng để đồng bộ bố trí mới."
        }
        if !state.ownedCodes.isEmpty { ownedCodes.formUnion(state.ownedCodes) }
        catalog = state.catalog
        if !state.isInitialized {
            do {
                try await env.gateway.saveRoomPlacements(coupleId: cid, placements: arranged, framedMomentId: state.framedMomentId)
                savedPlacementsSnapshot = arranged
            } catch {
                feedbackMessage = "Phòng chưa đồng bộ được: \(error.localizedDescription)"
            }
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

    private func saveRoom(closeEditor: Bool = true) async {
        guard let cid = env.couple?.id else { return }
        do {
            try await env.gateway.saveRoomPlacements(coupleId: cid, placements: placements, framedMomentId: activeFramedMoment?.id)
            savedPlacementsSnapshot = placements
            if closeEditor {
                isEditingRoom = false
                selectedEditingItemCode = nil
            }
            feedbackMessage = activeFramedMoment == nil
                ? "Đã lưu bố trí phòng chung."
                : "Đã lưu bố trí và ảnh khung tường."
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
            let wallH = h * 0.50

            // 1. Wall & Warm Oak Floorboards
            let wallColor = isEvening ? Color(red: 0.87, green: 0.82, blue: 0.76) : Color(red: 0.96, green: 0.93, blue: 0.88)
            let floorColor = isEvening ? Color(red: 0.76, green: 0.68, blue: 0.59) : Color(red: 0.88, green: 0.80, blue: 0.70)
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: wallH)), with: .color(wallColor))
            ctx.fill(Path(CGRect(x: 0, y: wallH, width: w, height: h - wallH)), with: .color(floorColor))
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w * 0.16, height: wallH)), with: .color(Color.white.opacity(isEvening ? 0.025 : 0.16)))
            ctx.fill(Path(CGRect(x: w * 0.82, y: wallH, width: w * 0.18, height: h - wallH)), with: .color(Color(red: 0.43, green: 0.31, blue: 0.23).opacity(0.055)))

            // Floorboards recede toward the skirting so the room reads as a small interior.
            for frac in [0.76, 0.84, 0.92] {
                var plank = Path()
                plank.move(to: CGPoint(x: 0, y: h * frac))
                plank.addLine(to: CGPoint(x: w, y: h * frac))
                ctx.stroke(plank, with: .color(Color(red: 0.68, green: 0.58, blue: 0.48).opacity(0.32)), lineWidth: 1)
            }
            for idx in 1...6 {
                let topX = w * CGFloat(idx) / 7
                var boardSeam = Path()
                boardSeam.move(to: CGPoint(x: topX, y: wallH + 8))
                boardSeam.addLine(to: CGPoint(x: topX - w * 0.035, y: h))
                ctx.stroke(boardSeam, with: .color(Color(red: 0.65, green: 0.54, blue: 0.43).opacity(0.18)), lineWidth: 0.8)
            }
            var base = Path()
            base.move(to: CGPoint(x: 0, y: wallH))
            base.addLine(to: CGPoint(x: w, y: wallH))
            ctx.stroke(base, with: .color(Color(red: 0.68, green: 0.58, blue: 0.48)), lineWidth: 2)
            var baseHighlight = Path()
            baseHighlight.move(to: CGPoint(x: 0, y: wallH + 3))
            baseHighlight.addLine(to: CGPoint(x: w, y: wallH + 3))
            ctx.stroke(baseHighlight, with: .color(Color.white.opacity(0.26)), lineWidth: 1)

            // 2. Large Sunlit / Starlit Wooden Window with Bougainvillea
            let winRect = CGRect(x: w * 0.16, y: h * 0.08, width: w * 0.44, height: h * 0.44)
            let skyColor = isEvening ? Color(red: 0.16, green: 0.20, blue: 0.34) : Color(red: 0.88, green: 0.94, blue: 0.96)
            ctx.fill(Path(winRect), with: .color(skyColor))

            var outsideHill = Path()
            outsideHill.move(to: CGPoint(x: winRect.minX, y: winRect.minY + winRect.height * 0.70))
            outsideHill.addCurve(
                to: CGPoint(x: winRect.maxX, y: winRect.minY + winRect.height * 0.64),
                control1: CGPoint(x: winRect.minX + winRect.width * 0.28, y: winRect.minY + winRect.height * 0.52),
                control2: CGPoint(x: winRect.minX + winRect.width * 0.68, y: winRect.minY + winRect.height * 0.82)
            )
            outsideHill.addLine(to: CGPoint(x: winRect.maxX, y: winRect.maxY))
            outsideHill.addLine(to: CGPoint(x: winRect.minX, y: winRect.maxY))
            outsideHill.closeSubpath()
            ctx.fill(outsideHill, with: .color(isEvening ? Color(red: 0.22, green: 0.30, blue: 0.38) : Color(red: 0.61, green: 0.75, blue: 0.64)))

            if !isEvening {
                var cloud = Path()
                cloud.addEllipse(in: CGRect(x: winRect.minX + 10, y: winRect.minY + 22, width: 35, height: 13))
                cloud.addEllipse(in: CGRect(x: winRect.minX + 18, y: winRect.minY + 16, width: 20, height: 19))
                cloud.addEllipse(in: CGRect(x: winRect.minX + 34, y: winRect.minY + 20, width: 26, height: 14))
                ctx.fill(cloud, with: .color(.white.opacity(0.48)))
            }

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

            // Soft linen curtains frame the window without covering the view.
            var leftCurtain = Path()
            leftCurtain.move(to: CGPoint(x: winRect.minX - 8, y: winRect.minY - 4))
            leftCurtain.addQuadCurve(to: CGPoint(x: winRect.minX + 12, y: winRect.maxY + 12), control: CGPoint(x: winRect.minX + 9, y: winRect.minY + 34))
            leftCurtain.addQuadCurve(to: CGPoint(x: winRect.minX - 8, y: winRect.maxY - 2), control: CGPoint(x: winRect.minX + 2, y: winRect.minY + 35))
            leftCurtain.closeSubpath()
            ctx.fill(leftCurtain, with: .color(Color(red: 0.92, green: 0.84, blue: 0.73).opacity(0.92)))
            var rightCurtain = Path()
            rightCurtain.move(to: CGPoint(x: winRect.maxX - 12, y: winRect.minY - 4))
            rightCurtain.addQuadCurve(to: CGPoint(x: winRect.maxX + 8, y: winRect.maxY - 2), control: CGPoint(x: winRect.maxX - 2, y: winRect.minY + 40))
            rightCurtain.addQuadCurve(to: CGPoint(x: winRect.maxX - 12, y: winRect.maxY + 12), control: CGPoint(x: winRect.maxX - 9, y: winRect.minY + 34))
            rightCurtain.closeSubpath()
            ctx.fill(rightCurtain, with: .color(Color(red: 0.92, green: 0.84, blue: 0.73).opacity(0.92)))
            for foldX in [winRect.minX - 1, winRect.minX + 5, winRect.maxX - 5, winRect.maxX + 1] {
                var fold = Path()
                fold.move(to: CGPoint(x: foldX, y: winRect.minY + 4))
                fold.addQuadCurve(to: CGPoint(x: foldX + (foldX < winRect.midX ? 2 : -2), y: winRect.maxY - 4), control: CGPoint(x: foldX + (foldX < winRect.midX ? 5 : -5), y: winRect.midY))
                ctx.stroke(fold, with: .color(Color.white.opacity(0.32)), lineWidth: 1)
            }
            ctx.stroke(Path(winRect), with: .color(Color(red: 0.52, green: 0.40, blue: 0.30)), lineWidth: 4)
            ctx.stroke(Path(winRect.insetBy(dx: 4, dy: 4)), with: .color(Color.white.opacity(0.35)), lineWidth: 1)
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
                for stripe in [-0.025, 0.0, 0.025] {
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: rx - w * 0.16, y: ry + h * stripe - h * 0.018, width: w * 0.32, height: h * 0.036)),
                        with: .color(Color(red: 0.61, green: 0.43, blue: 0.42).opacity(0.24)),
                        lineWidth: 1
                    )
                }
            }

            // 4. Mini Bookshelf (at its placed coordinates)
            if let shelf = pos(of: "bookshelf_mini") {
                let sx = w * shelf.x
                let sy = h * shelf.y
                let sRect = CGRect(x: sx - 24, y: sy - 42, width: 48, height: 68)
                ctx.fill(Path(roundedRect: sRect.offsetBy(dx: 4, dy: 5), cornerRadius: 5), with: .color(Color.black.opacity(0.14)))
                ctx.fill(Path(roundedRect: sRect, cornerRadius: 5), with: .color(Color(red: 0.54, green: 0.40, blue: 0.30)))
                for row in 0..<3 {
                    let ry = sRect.minY + 8 + CGFloat(row) * 20
                    ctx.fill(Path(CGRect(x: sRect.minX + 4, y: ry, width: sRect.width - 8, height: 15)), with: .color(Color(red: 0.39, green: 0.28, blue: 0.21)))
                    let colors = [Color(red: 0.78, green: 0.36, blue: 0.42), Color(red: 0.42, green: 0.58, blue: 0.45), Color(red: 0.88, green: 0.72, blue: 0.38), Color(red: 0.40, green: 0.54, blue: 0.72)]
                    for b in 0..<4 {
                        ctx.fill(Path(CGRect(x: sRect.minX + 6 + CGFloat(b) * 9, y: ry + 2, width: 7, height: 13)), with: .color(colors[(b + row) % colors.count]))
                    }
                    ctx.stroke(Path(CGRect(x: sRect.minX + 4, y: ry + 15, width: sRect.width - 8, height: 2)), with: .color(Color(red: 0.75, green: 0.59, blue: 0.43)), lineWidth: 1)
                }
                ctx.stroke(Path(roundedRect: sRect.insetBy(dx: 1.5, dy: 1.5), cornerRadius: 4), with: .color(Color.white.opacity(0.23)), lineWidth: 1)
            }

            // 5. Wall Photo Frame Backing (at its placed coordinates)
            if let frame = pos(of: "frame_wall") {
                let fx = w * frame.x
                let fy = h * frame.y
                let frameRect = CGRect(x: fx - 24, y: fy - 29, width: 48, height: 58)
                ctx.fill(Path(frameRect.offsetBy(dx: 3, dy: 4)), with: .color(Color.black.opacity(0.13)))
                ctx.fill(Path(frameRect), with: .color(Color(red: 0.99, green: 0.97, blue: 0.94)))
                ctx.stroke(Path(frameRect), with: .color(Color(red: 0.48, green: 0.36, blue: 0.28)), lineWidth: 3)
                ctx.stroke(Path(frameRect.insetBy(dx: 4, dy: 4)), with: .color(Color(red: 0.80, green: 0.72, blue: 0.61)), lineWidth: 1)
            }

            // 6. Linen Bed (at its placed coordinates)
            if let bed = pos(of: "bed_linen") {
                let bx = w * bed.x
                let by = h * bed.y
                ctx.fill(Path(ellipseIn: CGRect(x: bx - 48, y: by + 14, width: 96, height: 17)), with: .color(Color.black.opacity(0.12)))
                ctx.fill(Path(roundedRect: CGRect(x: bx - 44, y: by - 26, width: 88, height: 22), cornerRadius: 6), with: .color(Color(red: 0.58, green: 0.45, blue: 0.34)))
                ctx.fill(Path(roundedRect: CGRect(x: bx - 46, y: by - 10, width: 92, height: 32), cornerRadius: 8), with: .color(Color(red: 0.95, green: 0.92, blue: 0.88)))
                ctx.fill(Path(roundedRect: CGRect(x: bx - 46, y: by + 2, width: 92, height: 20), cornerRadius: 6), with: .color(Color(red: 0.76, green: 0.56, blue: 0.54)))
                ctx.fill(Path(roundedRect: CGRect(x: bx - 36, y: by - 14, width: 28, height: 12), cornerRadius: 5), with: .color(.white))
                ctx.fill(Path(roundedRect: CGRect(x: bx + 8, y: by - 14, width: 28, height: 12), cornerRadius: 5), with: .color(.white))
                for offset in [-28.0, -18.0, -8.0, 2.0, 12.0, 22.0, 32.0] {
                    var quilt = Path()
                    quilt.move(to: CGPoint(x: bx + offset, y: by + 5))
                    quilt.addLine(to: CGPoint(x: bx + offset + 5, y: by + 20))
                    ctx.stroke(quilt, with: .color(Color.white.opacity(0.26)), lineWidth: 1)
                }
            }

            // 7. Cozy Sofa (at its placed coordinates)
            if let sofa = pos(of: "sofa_cream") {
                let sx = w * sofa.x
                let sy = h * sofa.y
                let sofaBack = CGRect(x: sx - w * 0.25, y: sy - h * 0.13, width: w * 0.50, height: h * 0.19)
                let sofaShadow = CGRect(x: sx - w * 0.29, y: sy + h * 0.06, width: w * 0.58, height: h * 0.06)
                ctx.fill(Path(ellipseIn: sofaShadow), with: .color(Color.black.opacity(0.13)))
                ctx.fill(Path(roundedRect: sofaBack, cornerRadius: 12), with: .color(Color(red: 0.46, green: 0.53, blue: 0.43)))
                ctx.fill(Path(roundedRect: CGRect(x: sofaBack.minX - 5, y: sofaBack.minY + 17, width: 15, height: sofaBack.height - 7), cornerRadius: 7), with: .color(Color(red: 0.41, green: 0.48, blue: 0.38)))
                ctx.fill(Path(roundedRect: CGRect(x: sofaBack.maxX - 10, y: sofaBack.minY + 17, width: 15, height: sofaBack.height - 7), cornerRadius: 7), with: .color(Color(red: 0.41, green: 0.48, blue: 0.38)))
                let sofaSeat = CGRect(x: sx - w * 0.27, y: sy - h * 0.04, width: w * 0.54, height: h * 0.13)
                ctx.fill(Path(roundedRect: sofaSeat, cornerRadius: 10), with: .color(Color(red: 0.54, green: 0.61, blue: 0.49)))
                // Cushions
                ctx.fill(Path(roundedRect: CGRect(x: sofaBack.minX + 10, y: sofaBack.minY + 10, width: 28, height: 24), cornerRadius: 6), with: .color(Color(red: 0.94, green: 0.87, blue: 0.78)))
                ctx.stroke(Path(roundedRect: CGRect(x: sofaBack.minX + 13, y: sofaBack.minY + 13, width: 22, height: 18), cornerRadius: 5), with: .color(Color.white.opacity(0.42)), lineWidth: 1)
                var seatSeam = Path()
                seatSeam.move(to: CGPoint(x: sofaSeat.midX, y: sofaSeat.minY + 4))
                seatSeam.addLine(to: CGPoint(x: sofaSeat.midX, y: sofaSeat.maxY - 3))
                ctx.stroke(seatSeam, with: .color(Color.white.opacity(0.22)), lineWidth: 1)
                for lx in [sofaSeat.minX + 10, sofaSeat.maxX - 16] {
                    ctx.fill(Path(CGRect(x: lx, y: sofaSeat.maxY, width: 6, height: 12)), with: .color(Color(red: 0.45, green: 0.33, blue: 0.24)))
                }
            }

            // 8. Oak Coffee Table (at its placed coordinates)
            if let table = pos(of: "table_oak") {
                let tx = w * table.x
                let ty = h * table.y
                ctx.fill(Path(ellipseIn: CGRect(x: tx - 44, y: ty + 14, width: 88, height: 14)), with: .color(Color.black.opacity(0.12)))
                ctx.fill(Path(roundedRect: CGRect(x: tx - 38, y: ty - 8, width: 76, height: 10), cornerRadius: 4), with: .color(Color(red: 0.64, green: 0.48, blue: 0.35)))
                ctx.stroke(Path(roundedRect: CGRect(x: tx - 34, y: ty - 6, width: 68, height: 3), cornerRadius: 2), with: .color(Color(red: 0.89, green: 0.73, blue: 0.55).opacity(0.75)), lineWidth: 1)
                ctx.fill(Path(CGRect(x: tx - 30, y: ty + 2, width: 5, height: 16)), with: .color(Color(red: 0.50, green: 0.36, blue: 0.25)))
                ctx.fill(Path(CGRect(x: tx + 25, y: ty + 2, width: 5, height: 16)), with: .color(Color(red: 0.50, green: 0.36, blue: 0.25)))
                // Tiny twin tea mugs
                ctx.fill(Path(roundedRect: CGRect(x: tx - 14, y: ty - 16, width: 9, height: 8), cornerRadius: 2), with: .color(.white))
                ctx.fill(Path(roundedRect: CGRect(x: tx + 5, y: ty - 16, width: 9, height: 8), cornerRadius: 2), with: .color(Color(red: 0.86, green: 0.65, blue: 0.66)))
                ctx.stroke(Path(ellipseIn: CGRect(x: tx - 7, y: ty - 14, width: 5, height: 5)), with: .color(Color.white.opacity(0.9)), lineWidth: 1)
                ctx.stroke(Path(ellipseIn: CGRect(x: tx + 12, y: ty - 14, width: 5, height: 5)), with: .color(Color(red: 0.86, green: 0.65, blue: 0.66)), lineWidth: 1)
                var steam = Path()
                steam.move(to: CGPoint(x: tx - 9, y: ty - 18))
                steam.addQuadCurve(to: CGPoint(x: tx - 8, y: ty - 27), control: CGPoint(x: tx - 12, y: ty - 23))
                steam.move(to: CGPoint(x: tx + 9, y: ty - 18))
                steam.addQuadCurve(to: CGPoint(x: tx + 10, y: ty - 26), control: CGPoint(x: tx + 6, y: ty - 22))
                ctx.stroke(steam, with: .color(Color.white.opacity(0.76)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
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
            ctx.fill(Path(ellipseIn: CGRect(x: petRect.minX - 3, y: petRect.maxY - 1, width: petRect.width + 12, height: 11)), with: .color(Color.black.opacity(0.13)))
            ctx.fill(Path(ellipseIn: petRect), with: .color(petFur))
            ctx.fill(Path(ellipseIn: CGRect(x: petRect.minX + 12, y: petRect.minY + 7, width: 24, height: 15)), with: .color(Color.white.opacity(0.32)))

            let petHead = CGRect(x: petRect.minX + 3, y: petRect.minY - 17, width: 29, height: 27)
            // Species-specific ears and a small face make the room companion readable at a glance.
            if pet.species == "rabbit" {
                ctx.fill(Path(ellipseIn: CGRect(x: petHead.minX + 5, y: petHead.minY - 18, width: 7, height: 25)), with: .color(petFur))
                ctx.fill(Path(ellipseIn: CGRect(x: petHead.minX + 7, y: petHead.minY - 14, width: 3, height: 18)), with: .color(Color(red: 0.94, green: 0.66, blue: 0.69)))
                ctx.fill(Path(ellipseIn: CGRect(x: petHead.minX + 17, y: petHead.minY - 18, width: 7, height: 25)), with: .color(petFur))
                ctx.fill(Path(ellipseIn: CGRect(x: petHead.minX + 19, y: petHead.minY - 14, width: 3, height: 18)), with: .color(Color(red: 0.94, green: 0.66, blue: 0.69)))
            } else if pet.species == "dog" {
                ctx.fill(Path(ellipseIn: CGRect(x: petHead.minX - 2, y: petHead.minY + 3, width: 8, height: 16)), with: .color(Color(red: 0.62, green: 0.43, blue: 0.30)))
                ctx.fill(Path(ellipseIn: CGRect(x: petHead.maxX - 6, y: petHead.minY + 3, width: 8, height: 16)), with: .color(Color(red: 0.62, green: 0.43, blue: 0.30)))
            } else {
                var lEar = Path()
                lEar.move(to: CGPoint(x: petHead.minX + 2, y: petHead.minY + 13))
                lEar.addLine(to: CGPoint(x: petHead.minX + 6, y: petHead.minY - 2))
                lEar.addLine(to: CGPoint(x: petHead.minX + 14, y: petHead.minY + 8))
                lEar.closeSubpath()
                ctx.fill(lEar, with: .color(petFur))
                var rEar = Path()
                rEar.move(to: CGPoint(x: petHead.maxX - 14, y: petHead.minY + 8))
                rEar.addLine(to: CGPoint(x: petHead.maxX - 6, y: petHead.minY - 2))
                rEar.addLine(to: CGPoint(x: petHead.maxX - 2, y: petHead.minY + 13))
                rEar.closeSubpath()
                ctx.fill(rEar, with: .color(petFur))
            }
            ctx.fill(Path(ellipseIn: petHead), with: .color(petFur))
            if pet.isSleeping {
                var sleepingEyes = Path()
                sleepingEyes.move(to: CGPoint(x: petHead.minX + 7, y: petHead.midY + 1))
                sleepingEyes.addQuadCurve(to: CGPoint(x: petHead.minX + 12, y: petHead.midY + 1), control: CGPoint(x: petHead.minX + 9.5, y: petHead.midY + 4))
                sleepingEyes.move(to: CGPoint(x: petHead.minX + 18, y: petHead.midY + 1))
                sleepingEyes.addQuadCurve(to: CGPoint(x: petHead.minX + 23, y: petHead.midY + 1), control: CGPoint(x: petHead.minX + 20.5, y: petHead.midY + 4))
                ctx.stroke(sleepingEyes, with: .color(Color(red: 0.35, green: 0.27, blue: 0.25)), lineWidth: 1.3)
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: petHead.minX + 8, y: petHead.midY - 1, width: 3.3, height: 4.2)), with: .color(Color(red: 0.28, green: 0.24, blue: 0.22)))
                ctx.fill(Path(ellipseIn: CGRect(x: petHead.minX + 19, y: petHead.midY - 1, width: 3.3, height: 4.2)), with: .color(Color(red: 0.28, green: 0.24, blue: 0.22)))
                ctx.fill(Path(ellipseIn: CGRect(x: petHead.minX + 3, y: petHead.midY + 2, width: 5, height: 3)), with: .color(Color(red: 0.95, green: 0.57, blue: 0.62).opacity(0.7)))
                ctx.fill(Path(ellipseIn: CGRect(x: petHead.maxX - 8, y: petHead.midY + 2, width: 5, height: 3)), with: .color(Color(red: 0.95, green: 0.57, blue: 0.62).opacity(0.7)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: petHead.midX - 1.8, y: petHead.midY + 5, width: 3.6, height: 2.7)), with: .color(UsTwoTheme.accent))
            ctx.fill(Path(ellipseIn: CGRect(x: petHead.minX + 6, y: petHead.minY + 3, width: 8, height: 3)), with: .color(Color.white.opacity(0.22)))
            if pet.equippedOutfit == "outfit_scarf" {
                ctx.fill(Path(roundedRect: CGRect(x: petRect.minX + 4, y: petRect.midY - 2, width: 26, height: 6), cornerRadius: 3), with: .color(UsTwoTheme.accent))
                ctx.fill(Path(ellipseIn: CGRect(x: petRect.midX - 2, y: petRect.midY - 1, width: 5, height: 5)), with: .color(UsTwoTheme.accentSoft))
            } else if pet.equippedOutfit == "outfit_hat" {
                ctx.fill(Path(ellipseIn: CGRect(x: petRect.minX + 4, y: petRect.minY - 8, width: 22, height: 8)), with: .color(UsTwoTheme.accent))
                ctx.fill(Path(ellipseIn: CGRect(x: petRect.minX + 8, y: petRect.minY - 11, width: 14, height: 7)), with: .color(UsTwoTheme.accent.opacity(0.82)))
            }
            if pet.isSleeping {
                ctx.draw(Text("z Z").font(.system(size: 11, design: .serif)).foregroundStyle(UsTwoTheme.textSecondary), at: CGPoint(x: petRect.maxX + 8, y: petRect.minY - 4))
            }

            // 10. Living Potted Tree (always shown at plant_monstera pos or default right corner, scales with LoveTree level!)
            let treeAnchor = pos(of: "plant_monstera")
            let tx = w * (treeAnchor?.x ?? 0.84)
            let ty = h * (treeAnchor?.y ?? 0.72)
            let potRect = CGRect(x: tx - 19, y: ty - 14, width: 38, height: 32)
            ctx.fill(Path(ellipseIn: CGRect(x: tx - 22, y: ty + 14, width: 44, height: 12)), with: .color(Color.black.opacity(0.12)))
            ctx.fill(Path(roundedRect: potRect, cornerRadius: 6), with: .color(Color(red: 0.74, green: 0.46, blue: 0.35)))
            ctx.fill(Path(roundedRect: CGRect(x: potRect.minX - 2, y: potRect.minY - 4, width: potRect.width + 4, height: 7), cornerRadius: 3), with: .color(Color(red: 0.83, green: 0.56, blue: 0.42)))
            var stem = Path()
            stem.move(to: CGPoint(x: potRect.midX, y: potRect.minY))
            stem.addLine(to: CGPoint(x: potRect.midX, y: potRect.minY - 46))
            ctx.stroke(stem, with: .color(Color(red: 0.45, green: 0.35, blue: 0.27)), lineWidth: 3.5)
            let scale = min(1.25, 0.85 + Double(treeLevel) * 0.08)
            for (dx, dy, rw, rh) in [(-18.0, -28.0, 26.0, 15.0), (14.0, -34.0, 26.0, 15.0), (0.0, -48.0, 30.0, 19.0), (-12.0, -42.0, 22.0, 14.0)] {
                let leafRect = CGRect(x: potRect.midX + dx - (rw * scale) / 2, y: potRect.minY + dy, width: rw * scale, height: rh * scale)
                ctx.fill(Path(ellipseIn: leafRect), with: .color(Color(red: 0.34, green: 0.52, blue: 0.35)))
                var leafVein = Path()
                leafVein.move(to: CGPoint(x: leafRect.midX, y: leafRect.maxY - 2))
                leafVein.addLine(to: CGPoint(x: leafRect.midX + dx * 0.28, y: leafRect.minY + 2))
                ctx.stroke(leafVein, with: .color(Color.white.opacity(0.25)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
            }
            if treeBlooming {
                for (dx, dy) in [(-12.0, -38.0), (4.0, -44.0), (14.0, -32.0)] {
                    let bx = potRect.midX + dx
                    let by = potRect.minY + dy
                    for (px, py) in [(-2.0, 0.0), (2.0, 0.0), (0.0, -2.0), (0.0, 2.0)] {
                        ctx.fill(Path(ellipseIn: CGRect(x: bx + px - 2, y: by + py - 2, width: 4, height: 4)), with: .color(Color(red: 0.96, green: 0.68, blue: 0.74)))
                    }
                    ctx.fill(Path(ellipseIn: CGRect(x: bx - 1.3, y: by - 1.3, width: 2.6, height: 2.6)), with: .color(Color(red: 1.0, green: 0.91, blue: 0.66)))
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
