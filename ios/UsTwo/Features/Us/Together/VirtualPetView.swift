import SwiftUI

/// U58 — Thú cưng chung (V12 Living Interactive Pet Upgrade)
/// - Expressive animated vector pet (Cat / Dog / Rabbit) with breathing, blinking, blush,
///   tap-to-pet heart burst, speech bubble, soap bubbles/treat/sparkle care animations,
///   stage XP progress, daily +10 bonus coin reward (server idempotent), and honest rollback on failure.
public struct VirtualPetView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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

    // Live animation & interactive effect state
    @State private var breathe = false
    @State private var isBlinking = false
    @State private var petHop = false
    @State private var speechBubble: String?
    @State private var activeEffectSymbol: String?
    @State private var effectBurstTrigger = 0
    @State private var dailyBonusAwarded = false

    private let speciesOptions = [("cat", "Mèo"), ("dog", "Cún"), ("rabbit", "Thỏ")]
    private let outfits: [(String?, String)] = [
        (nil, "Không phụ kiện"),
        ("outfit_scarf", "Khăn len ấm"),
        ("outfit_hat", "Mũ nồi")
    ]

    private var stageTitle: String {
        switch pet.stage {
        case ...1: return "Bé sơ sinh"
        case 2: return "Bé tinh nghịch"
        case 3: return "Bạn nhỏ thân thiết"
        default: return "Tri kỷ của hai đứa"
        }
    }

    private var xpProgress: Double {
        if pet.stage >= 4 { return 1.0 }
        return Double(pet.xp % 100) / 100.0
    }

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
                VStack(spacing: 18) {
                    // Interactive Living Pet Stage Card
                    VStack(spacing: 12) {
                        ZStack {
                            // Ambient backdrop changes smoothly between cozy moonlight (sleeping) and warm sunlit room
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: pet.isSleeping
                                            ? [Color(red: 0.16, green: 0.19, blue: 0.29), Color(red: 0.25, green: 0.24, blue: 0.34)]
                                            : [Color(red: 0.99, green: 0.95, blue: 0.89), Color(red: 0.95, green: 0.89, blue: 0.82)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(height: 252)

                            Canvas { ctx, size in
                                let w = size.width
                                let h = size.height
                                if pet.isSleeping {
                                    ctx.fill(Path(ellipseIn: CGRect(x: w * 0.79, y: h * 0.10, width: 30, height: 30)), with: .color(Color(red: 1.0, green: 0.90, blue: 0.68).opacity(0.92)))
                                    ctx.fill(Path(ellipseIn: CGRect(x: w * 0.815, y: h * 0.085, width: 28, height: 28)), with: .color(Color(red: 0.22, green: 0.23, blue: 0.34)))
                                    for (sx, sy, r) in [(0.18, 0.20, 2.0), (0.32, 0.12, 1.5), (0.66, 0.26, 1.8), (0.88, 0.34, 1.4), (0.12, 0.42, 1.5)] {
                                        ctx.fill(Path(ellipseIn: CGRect(x: w * sx, y: h * sy, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.76)))
                                    }
                                } else {
                                    let sun = CGRect(x: w * 0.78, y: h * 0.11, width: 34, height: 34)
                                    ctx.fill(Path(ellipseIn: sun.insetBy(dx: -9, dy: -9)), with: .color(Color(red: 1.0, green: 0.80, blue: 0.44).opacity(0.20)))
                                    ctx.fill(Path(ellipseIn: sun), with: .color(Color(red: 1.0, green: 0.82, blue: 0.43).opacity(0.86)))

                                    var cloud = Path()
                                    cloud.addEllipse(in: CGRect(x: w * 0.12, y: h * 0.18, width: 28, height: 14))
                                    cloud.addEllipse(in: CGRect(x: w * 0.15, y: h * 0.13, width: 18, height: 18))
                                    cloud.addEllipse(in: CGRect(x: w * 0.20, y: h * 0.16, width: 24, height: 15))
                                    ctx.fill(cloud, with: .color(.white.opacity(0.48)))
                                }

                                var stageLine = Path()
                                stageLine.move(to: CGPoint(x: w * 0.08, y: h * 0.82))
                                stageLine.addQuadCurve(to: CGPoint(x: w * 0.92, y: h * 0.82), control: CGPoint(x: w * 0.50, y: h * 0.74))
                                ctx.stroke(stageLine, with: .color(Color.white.opacity(pet.isSleeping ? 0.10 : 0.48)), lineWidth: 1.2)
                            }
                            .frame(height: 252)
                            .allowsHitTesting(false)

                            VStack(spacing: 4) {
                                // Speech bubble reacts to tap & care
                                if let speechBubble {
                                    Text(speechBubble)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(UsTwoTheme.surface)
                                        .clipShape(Capsule())
                                        .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
                                        .transition(.scale.combined(with: .opacity))
                                } else {
                                    Color.clear.frame(height: 26)
                                }

                                Interactive3DCompanionView(
                                    scene: .pet(
                                        species: pet.species,
                                        isSleeping: pet.isSleeping,
                                        isHungry: pet.fullness < 55,
                                        isHappy: speechBubble != nil,
                                        outfit: pet.equippedOutfit,
                                        stage: pet.stage
                                    ),
                                    onTap: handleDirectPetTap,
                                    fallbackView: AnyView(IllustratedPetCanvas(
                                        species: pet.species,
                                        isSleeping: pet.isSleeping,
                                        isHungry: pet.fullness < 55,
                                        isBlinking: false,
                                        isHappyBlush: speechBubble != nil,
                                        outfit: pet.equippedOutfit,
                                        breathe: breathe
                                    ))
                                )
                                .frame(width: 220, height: 180)
                                .scaleEffect(
                                    pet.isSleeping
                                        ? (breathe ? 1.012 : 0.988)
                                        : (petHop ? 1.035 : (breathe ? 1.005 : 0.995))
                                )
                                .offset(y: pet.isSleeping ? (breathe ? -1.5 : 1.5) : (petHop ? -7 : 0))
                                .animation(.spring(response: 0.28, dampingFraction: 0.48), value: petHop)
                                .accessibilityLabel("Thú cưng 3D của \(pet.name). Kéo để xoay, chụm để thu phóng, chạm để vuốt ve.")
                            }

                            if let symbol = activeEffectSymbol {
                                PetCareParticleBurst(symbol: symbol, trigger: effectBurstTrigger)
                                    .allowsHitTesting(false)
                            }
                        }

                        VStack(spacing: 4) {
                            HStack(spacing: 7) {
                                Text(pet.name)
                                    .font(UsTwoTheme.editorialDisplay(26))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Text(stageTitle)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3.5)
                                    .background(UsTwoTheme.accentSoft)
                                    .clipShape(Capsule())
                            }
                            Text(petStatusLine)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }

                        // Stage XP bar
                        VStack(spacing: 3) {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(UsTwoTheme.surfaceElevated)
                                    Capsule()
                                        .fill(UsTwoTheme.accent)
                                        .frame(width: max(10, geo.size.width * xpProgress))
                                }
                            }
                            .frame(height: 6)
                            HStack {
                                Text("Giai đoạn \(pet.stage)/4")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                Spacer()
                                Text("\(pet.xp) XP")
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoTheme.accent)
                            }
                        }

                        // Calm colored status meters
                        HStack(spacing: 14) {
                            calmMeter(label: "Vui vẻ", value: pet.happiness, tint: UsTwoTheme.accent)
                            calmMeter(label: "No bụng", value: pet.fullness, tint: UsTwoTheme.honey)
                            calmMeter(label: "Sạch sẽ", value: pet.cleanliness, tint: UsTwoTheme.sage)
                        }
                        .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity)
                    .usTwoCard(cornerRadius: 20, padding: 16)

                    // Single primary contextual CTA
                    UsTwoPrimaryButton(primaryActionTitle, systemImage: pet.isSleeping ? "sun.max.fill" : "heart.fill") {
                        performPrimaryAction()
                    }

                    // Secondary care strip
                    HStack(spacing: 10) {
                        secondaryButton("Cho ăn", icon: "fork.knife") {
                            triggerEffect(symbol: "birthday.cake.fill", speech: hungryReply)
                            applyCare(happiness: 4, fullness: 16, cleanliness: 0, xp: 10, sleeping: false, message: "Đã cho \(pet.name) ăn no nê.")
                        }
                        secondaryButton("Tắm", icon: "drop.fill") {
                            triggerEffect(symbol: "bubbles.and.sparkles.fill", speech: "Thơm tho quá đi!")
                            applyCare(happiness: 4, fullness: 0, cleanliness: 18, xp: 10, sleeping: false, message: "\(pet.name) đã sạch sẽ thơm tho.")
                        }
                        secondaryButton("Chơi", icon: "sparkles") {
                            triggerEffect(symbol: "star.fill", speech: "Chơi nữa nha!")
                            applyCare(happiness: 14, fullness: -3, cleanliness: -2, xp: 15, sleeping: false, message: "Đã chơi cùng \(pet.name).")
                        }
                        secondaryButton(pet.isSleeping ? "Gọi dậy" : "Đi ngủ", icon: pet.isSleeping ? "sun.max" : "moon.stars") {
                            let nextSleep = !pet.isSleeping
                            triggerEffect(symbol: nextSleep ? "moon.zzz.fill" : "sun.max.fill", speech: nextSleep ? "Chúc hai bạn ngủ ngon..." : "Chào buổi sáng!")
                            applyCare(happiness: 2, fullness: 0, cleanliness: 0, xp: 5, sleeping: nextSleep, message: nextSleep ? "\(pet.name) đã cuộn tròn đi ngủ." : "\(pet.name) đã thức dậy.")
                        }
                    }

                    if let feedbackText {
                        Text(feedbackText)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(UsTwoTheme.sage)
                            .multilineTextAlignment(.center)
                    }
                    if let errorText {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                            .multilineTextAlignment(.center)
                    }

                    Text("Chạm trực tiếp vào \(pet.name) để vuốt ve. Chăm bé mỗi ngày nhận thêm +10 xu chung. \(pet.name) luôn an toàn khi hai bạn bận.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(18)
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
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true)) {
                    breathe = true
                }
            }
            if let cid = env.couple?.id, let loaded = try? await env.gateway.fetchPet(coupleId: cid) {
                pet = loaded
            }
            // Natural subtle blink loop while awake
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.8))
                if !Task.isCancelled && !pet.isSleeping && !reduceMotion {
                    isBlinking = true
                    try? await Task.sleep(for: .milliseconds(160))
                    isBlinking = false
                }
            }
        }
    }

    private var cuddleReply: String {
        switch pet.species {
        case "dog": return "Gâu gâu, thích được xoa đầu quá!"
        case "rabbit": return "Hí hí, êm quá đi!"
        default: return "Meo meo, nhớ hai bạn lắm!"
        }
    }

    private var hungryReply: String {
        switch pet.species {
        case "dog": return "Ngon tuyệt, cảm ơn bạn!"
        case "rabbit": return "Cà rốt giòn rụm!"
        default: return "Pate ngon quá meo!"
        }
    }

    private var petStatusLine: String {
        if pet.isSleeping { return "Đang cuộn tròn ngủ ngon" }
        if pet.fullness < 55 { return "Bụng hơi đói rồi nè" }
        if pet.cleanliness < 55 { return "Cần tắm cho thơm tho" }
        return "Đang rất vui vẻ bên hai bạn"
    }

    private func calmMeter(label: String, value: Int, tint: Color) -> some View {
        VStack(spacing: 4) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(UsTwoTheme.textSecondary)
            ProgressView(value: Double(value), total: 100)
                .tint(tint)
            Text("\(value)%")
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(UsTwoTheme.textPrimary)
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
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(UsTwoTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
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

    private func handleDirectPetTap() {
        if pet.isSleeping {
            triggerEffect(symbol: "moon.zzz.fill", speech: "Khò khò...")
            UsTwoHaptics.light()
        } else {
            triggerEffect(symbol: "heart.fill", speech: cuddleReply)
            applyCare(happiness: 8, fullness: 0, cleanliness: 0, xp: 6, sleeping: false, message: "\(pet.name) rất thích được bạn vuốt ve.")
        }
    }

    private func triggerEffect(symbol: String, speech: String) {
        activeEffectSymbol = symbol
        effectBurstTrigger += 1
        petHop = true
        withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
            speechBubble = speech
        }
        let currentTrigger = effectBurstTrigger
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.42))
            if effectBurstTrigger == currentTrigger {
                petHop = false
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            withAnimation(.easeOut(duration: 0.25)) {
                if speechBubble == speech {
                    speechBubble = nil
                }
            }
        }
    }

    private func performPrimaryAction() {
        if pet.isSleeping {
            triggerEffect(symbol: "sun.max.fill", speech: "Chào hai bạn!")
            applyCare(happiness: 6, fullness: 0, cleanliness: 0, xp: 8, sleeping: false, message: "\(pet.name) đã thức dậy!")
        } else if pet.fullness < 70 {
            triggerEffect(symbol: "birthday.cake.fill", speech: hungryReply)
            applyCare(happiness: 5, fullness: 18, cleanliness: 0, xp: 10, sleeping: false, message: "Đã cho \(pet.name) ăn.")
        } else if pet.cleanliness < 70 {
            triggerEffect(symbol: "bubbles.and.sparkles.fill", speech: "Mát quá đi!")
            applyCare(happiness: 4, fullness: 0, cleanliness: 18, xp: 10, sleeping: false, message: "\(pet.name) đã sạch sẽ.")
        } else {
            triggerEffect(symbol: "heart.fill", speech: cuddleReply)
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
            var finalMessage = successMsg
            if !dailyBonusAwarded, let uid = env.activeUserId {
                var cal = Calendar(identifier: .gregorian)
                cal.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
                let comps = cal.dateComponents([.year, .month, .day], from: env.clock.now)
                let dayKey = String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
                let idemKey = "pet_care:\(uid.uuidString):\(dayKey)"
                if (try? await env.gateway.awardCoins(coupleId: cid, idempotencyKey: idemKey, amount: 10, reason: "pet_care_daily")) != nil {
                    dailyBonusAwarded = true
                    finalMessage = "\(successMsg) (+10 xu chăm bé)"
                }
            }
            feedbackText = finalMessage
        } catch {
            pet = previous // Rollback on failure (U58)
            errorText = "Chưa lưu được thay đổi: \(error.localizedDescription)"
        }
    }
}

private struct PetCareParticleBurst: View {
    let symbol: String
    let trigger: Int
    @State private var rise = false

    var body: some View {
        ZStack {
            ForEach(0..<5, id: \.self) { idx in
                Image(systemName: symbol)
                    .font(.system(size: CGFloat(14 + idx * 2)))
                    .foregroundStyle(UsTwoTheme.accent)
                    .offset(
                        x: CGFloat([-52, -22, 4, 28, 54][idx]),
                        y: rise ? -76 - CGFloat(idx * 8) : 14
                    )
                    .opacity(rise ? 0.0 : 0.95)
                    .animation(.easeOut(duration: 1.05).delay(Double(idx) * 0.07), value: rise)
            }
        }
        .id(trigger)
        .onAppear { rise = true }
    }
}

private struct IllustratedPetCanvas: View {
    let species: String
    let isSleeping: Bool
    let isHungry: Bool
    let isBlinking: Bool
    let isHappyBlush: Bool
    let outfit: String?
    let breathe: Bool

    var body: some View {
        Canvas { ctx, size in
            let cx = size.width / 2
            let cy = size.height * 0.58
            let furColor: Color = switch species {
            case "dog": Color(red: 0.80, green: 0.63, blue: 0.44)
            case "rabbit": Color(red: 0.96, green: 0.93, blue: 0.90)
            default: Color(red: 0.88, green: 0.60, blue: 0.36)
            }
            let furShade: Color = switch species {
            case "dog": Color(red: 0.65, green: 0.48, blue: 0.32)
            case "rabbit": Color(red: 0.87, green: 0.82, blue: 0.78)
            default: Color(red: 0.72, green: 0.44, blue: 0.24)
            }
            let innerEar = Color(red: 0.95, green: 0.74, blue: 0.76)
            let ink = UsTwoTheme.textPrimary.opacity(0.84)
            let breathOffset: Double = breathe ? -2.2 : 1.0

            // Cozy plush cushion
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 72, y: cy + 20, width: 144, height: 36)), with: .color(Color(red: 0.82, green: 0.73, blue: 0.65).opacity(0.75)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 64, y: cy + 22, width: 128, height: 28)), with: .color(Color(red: 0.94, green: 0.88, blue: 0.82)))
            var cushionSeam = Path()
            cushionSeam.move(to: CGPoint(x: cx - 52, y: cy + 36))
            cushionSeam.addQuadCurve(to: CGPoint(x: cx + 52, y: cy + 36), control: CGPoint(x: cx, y: cy + 50))
            ctx.stroke(cushionSeam, with: .color(Color(red: 0.70, green: 0.59, blue: 0.51).opacity(0.42)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            for px in [-38.0, -26.0, 26.0, 38.0] {
                ctx.fill(Path(ellipseIn: CGRect(x: cx + px - 1.2, y: cy + 35, width: 2.4, height: 2.4)), with: .color(Color(red: 0.67, green: 0.55, blue: 0.46).opacity(0.48)))
            }

            // Tail
            if species == "rabbit" {
                ctx.fill(Path(ellipseIn: CGRect(x: cx + 38, y: cy + 4 + breathOffset, width: 18, height: 18)), with: .color(.white))
            } else {
                var tail = Path()
                tail.move(to: CGPoint(x: cx + 38, y: cy + 16 + breathOffset))
                tail.addQuadCurve(
                    to: CGPoint(x: cx + 62, y: cy - 6 + (breathe ? -4 : 4)),
                    control: CGPoint(x: cx + 60, y: cy + 18)
                )
                ctx.stroke(tail, with: .color(furShade), style: StrokeStyle(lineWidth: 9, lineCap: .round))
            }

            // Rounded body + soft belly patch
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 48, y: cy - 12 + breathOffset, width: 96, height: 54)), with: .color(furColor))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 26, y: cy + 4 + breathOffset, width: 52, height: 30)), with: .color(Color.white.opacity(0.45)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 30, y: cy - 8 + breathOffset, width: 34, height: 8)), with: .color(Color.white.opacity(0.18)))

            // Little paws
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 28, y: cy + 28, width: 20, height: 12)), with: .color(furColor))
            ctx.fill(Path(ellipseIn: CGRect(x: cx + 8, y: cy + 28, width: 20, height: 12)), with: .color(furColor))

            // Ears
            if species == "rabbit" {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 26, y: cy - 76 + breathOffset, width: 17, height: 46)), with: .color(furColor))
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 22, y: cy - 68 + breathOffset, width: 9, height: 30)), with: .color(innerEar))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + 9, y: cy - 76 + breathOffset, width: 17, height: 46)), with: .color(furColor))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + 13, y: cy - 68 + breathOffset, width: 9, height: 30)), with: .color(innerEar))
            } else if species == "dog" {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 46, y: cy - 36 + breathOffset, width: 20, height: 36)), with: .color(furShade))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + 26, y: cy - 36 + breathOffset, width: 20, height: 36)), with: .color(furShade))
            } else {
                var lEar = Path()
                lEar.move(to: CGPoint(x: cx - 30, y: cy - 26 + breathOffset))
                lEar.addLine(to: CGPoint(x: cx - 24, y: cy - 56 + breathOffset))
                lEar.addLine(to: CGPoint(x: cx - 5, y: cy - 35 + breathOffset))
                ctx.fill(lEar, with: .color(furColor))

                var lIn = Path()
                lIn.move(to: CGPoint(x: cx - 25, y: cy - 31 + breathOffset))
                lIn.addLine(to: CGPoint(x: cx - 22, y: cy - 48 + breathOffset))
                lIn.addLine(to: CGPoint(x: cx - 11, y: cy - 36 + breathOffset))
                ctx.fill(lIn, with: .color(innerEar))

                var rEar = Path()
                rEar.move(to: CGPoint(x: cx + 30, y: cy - 26 + breathOffset))
                rEar.addLine(to: CGPoint(x: cx + 24, y: cy - 56 + breathOffset))
                rEar.addLine(to: CGPoint(x: cx + 5, y: cy - 35 + breathOffset))
                ctx.fill(rEar, with: .color(furColor))

                var rIn = Path()
                rIn.move(to: CGPoint(x: cx + 25, y: cy - 31 + breathOffset))
                rIn.addLine(to: CGPoint(x: cx + 22, y: cy - 48 + breathOffset))
                rIn.addLine(to: CGPoint(x: cx + 11, y: cy - 36 + breathOffset))
                ctx.fill(rIn, with: .color(innerEar))
            }

            // Head
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 34, y: cy - 44 + breathOffset, width: 68, height: 56)), with: .color(furColor))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 22, y: cy - 39 + breathOffset, width: 28, height: 8)), with: .color(Color.white.opacity(0.20)))

            if species == "dog" {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 14, y: cy - 14 + breathOffset, width: 28, height: 18)), with: .color(Color(red: 0.95, green: 0.84, blue: 0.69)))
            }

            // Cat forehead stripes
            if species == "cat" {
                for sx in [-8.0, 0.0, 8.0] {
                    ctx.fill(Path(roundedRect: CGRect(x: cx + sx - 2, y: cy - 41 + breathOffset, width: 4, height: 10), cornerRadius: 2), with: .color(furShade.opacity(0.65)))
                }
            }

            // Rosy cheeks
            let blushOpacity = isHappyBlush ? 0.65 : 0.35
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 26, y: cy - 12 + breathOffset, width: 12, height: 7)), with: .color(Color(red: 0.95, green: 0.56, blue: 0.60).opacity(blushOpacity)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx + 14, y: cy - 12 + breathOffset, width: 12, height: 7)), with: .color(Color(red: 0.95, green: 0.56, blue: 0.60).opacity(blushOpacity)))

            // Eyes (closed when sleeping or blinking, bright catchlights when awake)
            if isSleeping || isBlinking {
                var lEye = Path()
                lEye.move(to: CGPoint(x: cx - 19, y: cy - 16 + breathOffset))
                lEye.addQuadCurve(to: CGPoint(x: cx - 8, y: cy - 16 + breathOffset), control: CGPoint(x: cx - 13.5, y: cy - 11 + breathOffset))
                var rEye = Path()
                rEye.move(to: CGPoint(x: cx + 8, y: cy - 16 + breathOffset))
                rEye.addQuadCurve(to: CGPoint(x: cx + 19, y: cy - 16 + breathOffset), control: CGPoint(x: cx + 13.5, y: cy - 11 + breathOffset))
                ctx.stroke(lEye, with: .color(ink), lineWidth: 2)
                ctx.stroke(rEye, with: .color(ink), lineWidth: 2)
                if isSleeping {
                    ctx.draw(Text("z Z").font(.system(size: 14, weight: .semibold, design: .serif)).foregroundStyle(Color.white.opacity(0.82)), at: CGPoint(x: cx + 44, y: cy - 44 + breathOffset))
                }
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 18, y: cy - 22 + breathOffset, width: 8, height: 8)), with: .color(ink))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + 10, y: cy - 22 + breathOffset, width: 8, height: 8)), with: .color(ink))
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 16, y: cy - 20.5 + breathOffset, width: 2.5, height: 2.5)), with: .color(.white))
                ctx.fill(Path(ellipseIn: CGRect(x: cx + 12, y: cy - 20.5 + breathOffset, width: 2.5, height: 2.5)), with: .color(.white))
            }

            if species == "cat" && !isSleeping {
                var whiskers = Path()
                whiskers.move(to: CGPoint(x: cx - 20, y: cy - 9 + breathOffset))
                whiskers.addLine(to: CGPoint(x: cx - 38, y: cy - 13 + breathOffset))
                whiskers.move(to: CGPoint(x: cx - 20, y: cy - 5 + breathOffset))
                whiskers.addLine(to: CGPoint(x: cx - 37, y: cy - 2 + breathOffset))
                whiskers.move(to: CGPoint(x: cx + 20, y: cy - 9 + breathOffset))
                whiskers.addLine(to: CGPoint(x: cx + 38, y: cy - 13 + breathOffset))
                whiskers.move(to: CGPoint(x: cx + 20, y: cy - 5 + breathOffset))
                whiskers.addLine(to: CGPoint(x: cx + 37, y: cy - 2 + breathOffset))
                ctx.stroke(whiskers, with: .color(furShade.opacity(0.76)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }

            // Nose & cute mouth
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 3.5, y: cy - 11 + breathOffset, width: 7, height: 5)), with: .color(UsTwoTheme.accent))
            if !isSleeping {
                var mouth = Path()
                mouth.move(to: CGPoint(x: cx - 6, y: cy - 5 + breathOffset))
                mouth.addQuadCurve(to: CGPoint(x: cx, y: cy - 6 + breathOffset), control: CGPoint(x: cx - 3, y: cy - 2 + breathOffset))
                mouth.addQuadCurve(to: CGPoint(x: cx + 6, y: cy - 5 + breathOffset), control: CGPoint(x: cx + 3, y: cy - 2 + breathOffset))
                ctx.stroke(mouth, with: .color(ink), lineWidth: 1.5)
                if species == "rabbit" {
                    ctx.fill(Path(roundedRect: CGRect(x: cx - 5, y: cy - 2 + breathOffset, width: 4, height: 6), cornerRadius: 1.2), with: .color(.white))
                    ctx.fill(Path(roundedRect: CGRect(x: cx + 1, y: cy - 2 + breathOffset, width: 4, height: 6), cornerRadius: 1.2), with: .color(.white))
                }
            }
            if isHungry && !isSleeping {
                ctx.draw(Text("•").font(.caption).foregroundStyle(UsTwoTheme.accent), at: CGPoint(x: cx, y: cy - 1 + breathOffset))
            }

            // Outfit
            if outfit == "outfit_scarf" {
                ctx.fill(Path(roundedRect: CGRect(x: cx - 28, y: cy + 3 + breathOffset, width: 56, height: 12), cornerRadius: 6), with: .color(UsTwoTheme.accent))
                ctx.fill(Path(roundedRect: CGRect(x: cx + 10, y: cy + 10 + breathOffset, width: 11, height: 18), cornerRadius: 4), with: .color(UsTwoTheme.accent.opacity(0.92)))
            } else if outfit == "outfit_hat" {
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 24, y: cy - 54 + breathOffset, width: 48, height: 16)), with: .color(UsTwoTheme.accent))
                ctx.fill(Path(roundedRect: CGRect(x: cx - 2, y: cy - 60 + breathOffset, width: 4, height: 8), cornerRadius: 2), with: .color(UsTwoTheme.accent))
            }
        }
    }
}
