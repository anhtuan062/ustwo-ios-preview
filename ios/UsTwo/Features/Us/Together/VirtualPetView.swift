import SwiftUI

/// T09 (V2.0): Virtual Pet (cat, dog, rabbit), rename, feed/bathe/play/sleep, outfits & growth stages 1–4.
/// Strictly NEVER dies or loses progress when the couple takes a break.
public struct VirtualPetView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var pet = VirtualPetState(
        species: "cat", name: "Mochi", stage: 1, xp: 20,
        happiness: 85, fullness: 80, cleanliness: 85, isSleeping: false, equippedOutfit: nil
    )
    @State private var statusMessage: String?

    private let speciesOptions = [("cat", "Mèo con 🐱"), ("dog", "Cún con 🐶"), ("rabbit", "Thỏ bông 🐰")]
    private let outfits = [(nil as String?, "Mặc định"), ("outfit_scarf", "Khăn len ấm"), ("outfit_hat", "Mũ nồi xinh")]

    public var body: some View {
        ScrollView {
            VStack(spacing: UsTwoTheme.spacingMD) {
                VStack(spacing: 10) {
                    Text(petEmoji)
                        .font(.system(size: 76))
                    Text("\(pet.name) • Giai đoạn \(pet.stage)/4")
                        .font(.title3.weight(.bold))
                    Text(pet.isSleeping ? "Đang ngủ ngoan 💤" : "Đang vui vẻ chờ hai bạn • Kinh nghiệm: \(pet.xp) XP")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    HStack(spacing: 12) {
                        meterBar(title: "Vui vẻ", value: pet.happiness)
                        meterBar(title: "No bụng", value: pet.fullness)
                        meterBar(title: "Sạch sẽ", value: pet.cleanliness)
                    }
                }
                .frame(maxWidth: .infinity)
                .usTwoCard()

                // Care actions
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    careButton("Cho ăn", icon: "fork.knife") { applyCare(happiness: 4, fullness: 15, cleanliness: 0, xp: 10, sleeping: false) }
                    careButton("Tắm sạch", icon: "sparkles") { applyCare(happiness: 5, fullness: 0, cleanliness: 18, xp: 10, sleeping: false) }
                    careButton("Chơi cùng", icon: "tennisball.fill") { applyCare(happiness: 15, fullness: -3, cleanliness: -2, xp: 15, sleeping: false) }
                    careButton(pet.isSleeping ? "Gọi dậy" : "Cho ngủ", icon: "moon.zzz.fill") {
                        pet.isSleeping.toggle()
                        Task { await persistPet() }
                    }
                }

                // Species, Name & Outfit
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tùy chỉnh bé cưng").font(.headline)
                    TextField("Đặt tên thú cưng", text: $pet.name)
                        .padding(10)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    Picker("Loài", selection: $pet.species) {
                        ForEach(speciesOptions, id: \.0) { key, label in Text(label).tag(key) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Trang phục", selection: $pet.equippedOutfit) {
                        ForEach(outfits, id: \.1) { key, label in Text(label).tag(key) }
                    }
                    UsTwoPrimaryButton("Lưu thay đổi thú cưng") {
                        Task { await persistPet() }
                    }
                    Text("Bé cưng luôn an toàn và không bao giờ chết hay mất cấp độ nếu hai bạn bận không mở app.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                .usTwoCard()

                if let statusMessage {
                    Text(statusMessage).font(.caption).foregroundStyle(UsTwoTheme.accent)
                }
            }
            .padding(16)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Thú cưng chung")
        .task {
            if let cid = env.couple?.id, let loaded = try? await env.gateway.fetchPet(coupleId: cid) {
                pet = loaded
            }
        }
    }

    private var petEmoji: String {
        let base = pet.species == "dog" ? "🐶" : (pet.species == "rabbit" ? "🐰" : "🐱")
        return pet.equippedOutfit == "outfit_hat" ? "🎩\(base)" : (pet.equippedOutfit == "outfit_scarf" ? "🧣\(base)" : base)
    }

    private func meterBar(title: String, value: Int) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(UsTwoTheme.textSecondary)
            ProgressView(value: Double(value), total: 100).tint(UsTwoTheme.accent)
            Text("\(value)%").font(.caption2.monospacedDigit())
        }
    }

    private func careButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(UsTwoTheme.accentSoft)
                .foregroundStyle(UsTwoTheme.accent)
                .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
        }
    }

    private func applyCare(happiness: Int, fullness: Int, cleanliness: Int, xp: Int, sleeping: Bool) {
        pet.happiness = max(20, min(100, pet.happiness + happiness))
        pet.fullness = max(20, min(100, pet.fullness + fullness))
        pet.cleanliness = max(20, min(100, pet.cleanliness + cleanliness))
        pet.xp += xp
        pet.stage = min(4, 1 + pet.xp / 100)
        pet.isSleeping = sleeping
        env.voiceHaptic.triggerSoftHaptic()
        Task { await persistPet() }
    }

    private func persistPet() async {
        guard let cid = env.couple?.id else { return }
        try? await env.gateway.updatePet(coupleId: cid, pet: pet)
        statusMessage = "Đã lưu trạng thái của \(pet.name)."
    }
}
