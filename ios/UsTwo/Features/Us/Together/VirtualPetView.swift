import SwiftUI

/// U58 — Thú cưng chung
/// - Custom SwiftUI vector pet illustration reflecting species (cat/dog/rabbit), sleeping/happy/hungry state, and outfit.
/// - One primary contextual CTA + calm secondary actions; rename/species/outfit tucked inside "Sửa" sheet.
/// - Honest rollback if server update fails; strictly never dies or loses progress.
public struct VirtualPetView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var pet = VirtualPetState(
        species: "cat", name: "Mơ", stage: 2, xp: 140,
        happiness: 85, fullness: 75, cleanliness: 85, isSleeping: true, equippedOutfit: nil
    )
    @State private var showEditSheet = false
    @State private var draftName = ""
    @State private var draftSpecies = "cat"
    @State private var draftOutfit: String?
    @State private var feedbackText: String?
    @State private var errorText: String?

    private let speciesOptions = [("cat", "Mèo"), ("dog", "Cún"), ("rabbit", "Thỏ")]
    private let outfits: [(String?, String)] = [
        (nil, "Không phụ kiện"),
        ("outfit_scarf", "Khăn len ấm"),
        ("outfit_hat", "Mũ nồi")
    ]

    private var primaryActionTitle: String {
        if pet.isSleeping { return "Đánh thức \(pet.name)" }
        if pet.fullness < 70 { return "Cho \(pet.name) ăn" }
        if pet.cleanliness < 70 { return "Tắm cho \(pet.name)" }
        return "Vuốt ve \(pet.name)"
    }

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 20) {
                    // Custom illustrated pet stage card
                    VStack(spacing: 14) {
                        IllustratedPetCanvas(
                            species: pet.species,
                            isSleeping: pet.isSleeping,
                            isHungry: pet.fullness < 55,
                            outfit: pet.equippedOutfit
                        )
                        .frame(width: 180, height: 150)

                        VStack(spacing: 4) {
                            Text(pet.name)
                                .font(UsTwoTheme.editorialDisplay(26))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Text(petStatusLine)
                                .font(.subheadline)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }

                        // Subtle calm meters
                        HStack(spacing: 16) {
                            calmMeter(label: "Vui", value: pet.happiness)
                            calmMeter(label: "No", value: pet.fullness)
                            calmMeter(label: "Sạch", value: pet.cleanliness)
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .usTwoCard(cornerRadius: 16, padding: 20)

                    // Single primary contextual CTA
                    UsTwoPrimaryButton(primaryActionTitle) {
                        performPrimaryAction()
                    }

                    // Secondary care strip
                    HStack(spacing: 10) {
                        secondaryButton("Cho ăn", icon: "fork.knife") {
                            applyCare(happiness: 4, fullness: 16, cleanliness: 0, xp: 10, sleeping: false, message: "Đã cho \(pet.name) ăn.")
                        }
                        secondaryButton("Tắm", icon: "drop") {
                            applyCare(happiness: 4, fullness: 0, cleanliness: 18, xp: 10, sleeping: false, message: "\(pet.name) đã sạch sẽ thơm tho.")
                        }
                        secondaryButton("Chơi", icon: "sparkles") {
                            applyCare(happiness: 14, fullness: -3, cleanliness: -2, xp: 15, sleeping: false, message: "Đã chơi cùng \(pet.name).")
                        }
                        secondaryButton(pet.isSleeping ? "Gọi dậy" : "Đi ngủ", icon: "moon") {
                            let nextSleep = !pet.isSleeping
                            applyCare(happiness: 2, fullness: 0, cleanliness: 0, xp: 5, sleeping: nextSleep, message: nextSleep ? "\(pet.name) đã cuộn tròn đi ngủ." : "\(pet.name) đã thức dậy.")
                        }
                    }

                    if let feedbackText {
                        Text(feedbackText)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.sage)
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }

                    Text("\(pet.name) luôn an toàn và không bao giờ mất cấp độ khi hai bạn bận.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
            }
        }
        .navigationTitle("Thú cưng")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Sửa") {
                    draftName = pet.name
                    draftSpecies = pet.species
                    draftOutfit = pet.equippedOutfit
                    showEditSheet = true
                }
                .foregroundStyle(UsTwoTheme.accent)
            }
        }
        .sheet(isPresented: $showEditSheet) { editPetSheet }
        .task {
            if let cid = env.couple?.id, let loaded = try? await env.gateway.fetchPet(coupleId: cid) {
                pet = loaded
            }
        }
    }

    private var petStatusLine: String {
        if pet.isSleeping { return "Đang ngủ · Giai đoạn \(pet.stage)/4" }
        if pet.fullness < 55 { return "Hơi đói · Giai đoạn \(pet.stage)/4" }
        return "Đang vui vẻ · \(pet.xp) XP"
    }

    private func calmMeter(label: String, value: Int) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(UsTwoTheme.textSecondary)
            ProgressView(value: Double(value), total: 100)
                .tint(UsTwoTheme.accent)
            Text("\(value)%")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(UsTwoTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func secondaryButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.subheadline)
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(UsTwoTheme.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(UsTwoTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
        }
        .buttonStyle(UsTwoTactileButtonStyle())
    }

    private var editPetSheet: some View {
        NavigationStack {
            Form {
                Section("Tên & Loài") {
                    TextField("Tên thú cưng", text: $draftName)
                    Picker("Loài", selection: $draftSpecies) {
                        ForEach(speciesOptions, id: \.0) { key, label in Text(label).tag(key) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Trang phục") {
                    Picker("Phụ kiện", selection: $draftOutfit) {
                        ForEach(outfits, id: \.1) { key, label in Text(label).tag(key) }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Tùy chỉnh thú cưng")
            .navigationBarTitleDisplayMode(.inline)
            .usTwoKeyboardDismissToolbar(label: "Xong")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { showEditSheet = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        let cleanedName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanedName.isEmpty else { return }
                        let previous = pet
                        pet.name = String(cleanedName.prefix(40))
                        pet.species = draftSpecies
                        pet.equippedOutfit = draftOutfit
                        showEditSheet = false
                        Task { await persistPet(previous: previous, successMsg: "Đã cập nhật \(pet.name).") }
                    }
                    .fontWeight(.semibold)
                    .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func performPrimaryAction() {
        if pet.isSleeping {
            applyCare(happiness: 6, fullness: 0, cleanliness: 0, xp: 8, sleeping: false, message: "\(pet.name) đã thức dậy!")
        } else if pet.fullness < 70 {
            applyCare(happiness: 5, fullness: 18, cleanliness: 0, xp: 10, sleeping: false, message: "Đã cho \(pet.name) ăn.")
        } else if pet.cleanliness < 70 {
            applyCare(happiness: 4, fullness: 0, cleanliness: 18, xp: 10, sleeping: false, message: "\(pet.name) đã sạch sẽ.")
        } else {
            applyCare(happiness: 12, fullness: 0, cleanliness: 0, xp: 10, sleeping: false, message: "\(pet.name) rất thích được vuốt ve.")
        }
    }

    private func applyCare(happiness: Int, fullness: Int, cleanliness: Int, xp: Int, sleeping: Bool, message: String) {
        let previous = pet
        pet.happiness = max(20, min(100, pet.happiness + happiness))
        pet.fullness = max(20, min(100, pet.fullness + fullness))
        pet.cleanliness = max(20, min(100, pet.cleanliness + cleanliness))
        pet.xp += xp
        pet.stage = min(4, 1 + pet.xp / 100)
        pet.isSleeping = sleeping
        UsTwoHaptics.light()
        Task { await persistPet(previous: previous, successMsg: message) }
    }

    private func persistPet(previous: VirtualPetState, successMsg: String) async {
        guard let cid = env.couple?.id else { return }
        errorText = nil
        do {
            try await env.gateway.updatePet(coupleId: cid, pet: pet)
            feedbackText = successMsg
        } catch {
            pet = previous // Rollback on failure (U58)
            errorText = "Chưa lưu được thay đổi: \(error.localizedDescription)"
        }
    }
}

private struct IllustratedPetCanvas: View {
    let species: String
    let isSleeping: Bool
    let isHungry: Bool
    let outfit: String?

    var body: some View {
        Canvas { ctx, size in
            let cx = size.width / 2
            let cy = size.height * 0.58
            let furColor: Color = switch species {
            case "dog": Color(red: 0.78, green: 0.62, blue: 0.44)
            case "rabbit": Color(red: 0.93, green: 0.90, blue: 0.86)
            default: Color(red: 0.85, green: 0.59, blue: 0.37)
            }
            let ink = UsTwoTheme.textPrimary.opacity(0.8)

            // Cushion
            ctx.fill(
                Path(ellipseIn: CGRect(x: cx - 64, y: cy + 20, width: 128, height: 34)),
                with: .color(UsTwoTheme.surfaceElevated)
            )

            // Body
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 44, y: cy - 12, width: 88, height: 52)), with: .color(furColor))

            // Ears
            if species == "rabbit" {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 26, y: cy - 72, width: 16, height: 42)), with: .color(furColor))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + 10, y: cy - 72, width: 16, height: 42)), with: .color(furColor))
            } else if species == "dog" {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 42, y: cy - 36, width: 18, height: 32)), with: .color(furColor.opacity(0.85)))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + 24, y: cy - 36, width: 18, height: 32)), with: .color(furColor.opacity(0.85)))
            } else {
                var lEar = Path()
                lEar.move(to: CGPoint(x: cx - 28, y: cy - 28))
                lEar.addLine(to: CGPoint(x: cx - 22, y: cy - 52))
                lEar.addLine(to: CGPoint(x: cx - 6, y: cy - 34))
                ctx.fill(lEar, with: .color(furColor))

                var rEar = Path()
                rEar.move(to: CGPoint(x: cx + 28, y: cy - 28))
                rEar.addLine(to: CGPoint(x: cx + 22, y: cy - 52))
                rEar.addLine(to: CGPoint(x: cx + 6, y: cy - 34))
                ctx.fill(rEar, with: .color(furColor))
            }

            // Head
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 32, y: cy - 42, width: 64, height: 54)), with: .color(furColor))

            // Eyes (closed curve if sleeping, gentle dots if awake)
            if isSleeping {
                var lEye = Path()
                lEye.move(to: CGPoint(x: cx - 18, y: cy - 16))
                lEye.addQuadCurve(to: CGPoint(x: cx - 8, y: cy - 16), control: CGPoint(x: cx - 13, y: cy - 12))
                var rEye = Path()
                rEye.move(to: CGPoint(x: cx + 8, y: cy - 16))
                rEye.addQuadCurve(to: CGPoint(x: cx + 18, y: cy - 16), control: CGPoint(x: cx + 13, y: cy - 12))
                ctx.stroke(lEye, with: .color(ink), lineWidth: 1.8)
                ctx.stroke(rEye, with: .color(ink), lineWidth: 1.8)
                ctx.draw(Text("z z").font(.system(size: 13, design: .serif)).foregroundStyle(UsTwoTheme.textSecondary), at: CGPoint(x: cx + 44, y: cy - 40))
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 16, y: cy - 20, width: 6, height: 6)), with: .color(ink))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + 10, y: cy - 20, width: 6, height: 6)), with: .color(ink))
            }

            // Nose & mouth
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 3, y: cy - 11, width: 6, height: 4)), with: .color(UsTwoTheme.accent))
            if isHungry && !isSleeping {
                ctx.draw(Text("•").font(.caption).foregroundStyle(UsTwoTheme.accent), at: CGPoint(x: cx, y: cy - 4))
            }

            // Outfit
            if outfit == "outfit_scarf" {
                ctx.fill(Path(roundedRect: CGRect(x: cx - 26, y: cy + 4, width: 52, height: 11), cornerRadius: 5), with: .color(UsTwoTheme.accent))
            } else if outfit == "outfit_hat" {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 22, y: cy - 52, width: 44, height: 14)), with: .color(UsTwoTheme.accent))
            }
        }
    }
}
