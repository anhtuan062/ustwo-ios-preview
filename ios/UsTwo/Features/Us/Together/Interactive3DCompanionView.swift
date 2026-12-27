import RealityKit
import SwiftUI
import UIKit
import simd

/// A RealityKit diorama using bundled USDZ models with a procedural fallback for every scene.
/// Pet, tree, and room assets load asynchronously so scene changes don't stall the main actor.
enum Interactive3DScene: Equatable {
    case pet(species: String, isSleeping: Bool, isHungry: Bool, isHappy: Bool, outfit: String?, stage: Int)
    case tree(level: Int, isBlooming: Bool)
    case room(
        placements: [RoomPlacementItem],
        petSpecies: String,
        petSleeping: Bool,
        petOutfit: String?,
        treeLevel: Int,
        treeBlooming: Bool,
        isEvening: Bool,
        isLampOn: Bool
    )
}

@MainActor
struct Interactive3DCompanionView: View {
    let scene: Interactive3DScene
    var onTap: (() -> Void)? = nil
    var onOrbitChange: ((Bool) -> Void)? = nil

    @State private var sceneRoot = Entity()
    @State private var orbitRoot = Entity()
    @State private var renderedScene: Interactive3DScene?
    @State private var sceneBuildGeneration = 0
    @State private var yaw: Float = -0.32
    @State private var pitch: Float = -0.12
    @State private var zoom: Float = 1
    @State private var dragStartYaw: Float = -0.32
    @State private var dragStartPitch: Float = -0.12
    @State private var zoomAtPinchStart: Float = 1
    @State private var isDragging = false
    @State private var isPinching = false
    @State private var isAtDefaultAngle = true

    var body: some View {
        ZStack {
            RealityView { content in
                content.camera = .virtual
                content.add(sceneRoot)
                await syncScene()
            }
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { value in
                        if !isDragging {
                            dragStartYaw = yaw
                            dragStartPitch = pitch
                            isDragging = true
                        }
                        yaw = dragStartYaw + Float(value.translation.width) * 0.010
                        pitch = min(1.10, max(-1.10, dragStartPitch - Float(value.translation.height) * 0.008))
                        applyCameraOrbit()
                    }
                    .onEnded { _ in isDragging = false }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        if !isPinching {
                            zoomAtPinchStart = zoom
                            isPinching = true
                        }
                        zoom = min(1.55, max(0.78, zoomAtPinchStart * Float(value.magnification)))
                        applyCameraOrbit()
                    }
                    .onEnded { _ in
                        zoomAtPinchStart = zoom
                        isPinching = false
                    }
            )
            .simultaneousGesture(
                TapGesture().onEnded { onTap?() }
            )
            .contentShape(Rectangle())

            VStack {
                HStack {
                    Spacer()
                    Button(action: resetView) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(red: 0.30, green: 0.25, blue: 0.21))
                            .frame(width: 36, height: 36)
                            .background(.regularMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Đặt lại góc nhìn 3D")
                }
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "hand.draw")
                    Text("Kéo để xoay · Chụm hai ngón để phóng")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color(red: 0.31, green: 0.27, blue: 0.23))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)
            }
            .padding(10)
        }
        .onChange(of: scene) { _, _ in
            Task { await syncScene() }
        }
        .onAppear { onOrbitChange?(isAtDefaultAngle) }
        .accessibilityHint("Kéo để xem mô hình từ nhiều góc. Chụm hai ngón tay để phóng to hoặc thu nhỏ.")
        .accessibilityAction { onTap?() }
    }

    private func syncScene() async {
        sceneBuildGeneration += 1
        let generation = sceneBuildGeneration
        let requestedScene = scene
        guard renderedScene != requestedScene else { return }
        let builtScene = await Companion3DSceneBuilder.build(requestedScene)
        guard generation == sceneBuildGeneration else { return }
        for child in Array(sceneRoot.children) { child.removeFromParent() }
        sceneRoot.addChild(builtScene.world)
        orbitRoot = builtScene.model
        renderedScene = requestedScene
        applyCameraOrbit()
    }

    private func applyCameraOrbit() {
        let horizontal = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        let vertical = simd_quatf(angle: pitch, axis: SIMD3<Float>(1, 0, 0))
        orbitRoot.orientation = horizontal * vertical
        orbitRoot.scale = SIMD3<Float>(repeating: zoom)
        let atDefault = abs(yaw + 0.32) < 0.015 && abs(pitch + 0.12) < 0.015 && abs(zoom - 1) < 0.02
        if atDefault != isAtDefaultAngle {
            isAtDefaultAngle = atDefault
            onOrbitChange?(atDefault)
        }
    }

    private func resetView() {
        yaw = -0.32
        pitch = -0.12
        zoom = 1
        zoomAtPinchStart = 1
        applyCameraOrbit()
    }
}

@MainActor
private enum Companion3DSceneBuilder {
    static func build(_ scene: Interactive3DScene) async -> (world: Entity, model: Entity) {
        let world = Entity()
        addLighting(to: world)
        let model = Entity()
        switch scene {
        case let .pet(species, isSleeping, isHungry, isHappy, outfit, stage):
            await addPetModel(
                in: model,
                species: species,
                sleeping: isSleeping,
                hungry: isHungry,
                happy: isHappy,
                outfit: outfit,
                stage: stage,
                sizeMultiplier: 1
            )
        case let .tree(level, isBlooming):
            await addTreeModel(in: model, level: level, blooming: isBlooming)
        case let .room(placements, petSpecies, petSleeping, petOutfit, treeLevel, treeBlooming, isEvening, isLampOn):
            await buildRoom(
                in: model,
                placements: placements,
                petSpecies: petSpecies,
                petSleeping: petSleeping,
                petOutfit: petOutfit,
                treeLevel: treeLevel,
                treeBlooming: treeBlooming,
                isEvening: isEvening,
                isLampOn: isLampOn
            )
        }
        world.addChild(model)
        return (world, model)
    }

    private static func addPetModel(
        in parent: Entity,
        species: String,
        sleeping: Bool,
        hungry: Bool,
        happy: Bool,
        outfit: String?,
        stage: Int,
        sizeMultiplier: Float
    ) async {
        let speciesName: String
        switch species {
        case "dog": speciesName = "Dog"
        case "rabbit": speciesName = "Rabbit"
        default: speciesName = "Cat"
        }
        let assetName = "UstwoPet\(speciesName)\(sleeping ? "Sleep" : "Awake")"
        if let asset = try? await Entity(named: assetName, in: .main) {
            let clampedStage = min(4, max(1, stage))
            let size = (0.82 + Float(clampedStage - 1) * 0.035) * sizeMultiplier
            asset.scale = SIMD3<Float>(repeating: size)
            asset.position.y = -0.35 * (1 - size)
            addPetAccessories(to: asset, hungry: hungry, happy: happy, outfit: outfit)
            if happy { addPetCelebration(in: asset) }
            parent.addChild(asset)
            return
        }
        buildPet(in: parent, species: species, sleeping: sleeping, hungry: hungry, happy: happy, outfit: outfit, stage: stage)
        if happy { addPetCelebration(in: parent) }
    }

    private static func addPetCelebration(in parent: Entity) {
        let rose = UIColor(red: 0.96, green: 0.43, blue: 0.54, alpha: 1)
        let honey = UIColor(red: 1.0, green: 0.77, blue: 0.34, alpha: 1)
        for (index, point) in [
            SIMD3<Float>(-0.33, 0.48, 0.10),
            SIMD3<Float>(0.33, 0.52, 0.08),
            SIMD3<Float>(0.02, 0.62, -0.03)
        ].enumerated() {
            let tint = index == 1 ? honey : rose
            sphere(SIMD3<Float>(0.018, 0.018, 0.018), color: tint, at: point, in: parent)
            let vertical = box(SIMD3<Float>(0.008, 0.055, 0.008), color: tint, at: point, in: parent)
            vertical.orientation = simd_quatf(angle: .pi / 4, axis: SIMD3<Float>(0, 0, 1))
            let horizontal = box(SIMD3<Float>(0.055, 0.008, 0.008), color: tint, at: point, in: parent)
            horizontal.orientation = simd_quatf(angle: .pi / 4, axis: SIMD3<Float>(0, 0, 1))
        }
    }

    private static func addPetAccessories(to parent: Entity, hungry: Bool, happy: Bool, outfit: String?) {
        let blush = UIColor(red: 0.96, green: 0.48, blue: 0.50, alpha: hungry || happy ? 0.78 : 0.22)
        for side in [Float(-1), Float(1)] {
            sphere(SIMD3<Float>(0.041, 0.027, 0.012), color: blush, at: SIMD3<Float>(side * 0.18, 0.124, 0.236), in: parent)
        }
        if outfit == "outfit_scarf" {
            cylinder(height: 0.045, radius: 0.14, color: UIColor(red: 0.77, green: 0.28, blue: 0.32, alpha: 1), at: SIMD3<Float>(0, 0.005, 0), in: parent)
            box(SIMD3<Float>(0.055, 0.12, 0.035), color: UIColor(red: 0.83, green: 0.34, blue: 0.37, alpha: 1), at: SIMD3<Float>(0.10, -0.045, 0.13), in: parent)
        } else if outfit == "outfit_hat" {
            sphere(SIMD3<Float>(0.15, 0.055, 0.12), color: UIColor(red: 0.57, green: 0.35, blue: 0.40, alpha: 1), at: SIMD3<Float>(0, 0.43, 0), in: parent)
            sphere(SIMD3<Float>(0.035, 0.035, 0.035), color: UIColor(red: 0.98, green: 0.91, blue: 0.80, alpha: 1), at: SIMD3<Float>(0.07, 0.47, 0.025), in: parent)
        }
    }

    private static func addTreeModel(in parent: Entity, level: Int, blooming: Bool, sizeMultiplier: Float = 1) async {
        if let asset = try? await Entity(named: "UstwoLoveTree", in: .main) {
            let clampedLevel = min(4, max(1, level))
            let size = min(1.06, 0.84 + Float(clampedLevel) * 0.055) * sizeMultiplier
            asset.scale = SIMD3<Float>(repeating: size)
            asset.position.y = -0.37 * (1 - size)
            if blooming || clampedLevel >= 4 {
                addTreeFlowers(to: asset)
            }
            addTreeCanopyAccents(to: asset)
            parent.addChild(asset)
            return
        }
        let fallback = Entity()
        fallback.scale = SIMD3<Float>(repeating: sizeMultiplier)
        fallback.position.y = -0.37 * (1 - sizeMultiplier)
        parent.addChild(fallback)
        buildTree(in: fallback, level: level, blooming: blooming)
        if blooming || level >= 4 { addTreeFlowers(to: fallback) }
        addTreeCanopyAccents(to: fallback)
    }

    private static func addTreeFlowers(to parent: Entity) {
        let petals = UIColor(red: 0.93, green: 0.58, blue: 0.63, alpha: 1)
        let centers = UIColor(red: 1, green: 0.84, blue: 0.47, alpha: 1)
        let points = [
            SIMD3<Float>(-0.16, 0.23, 0.08), SIMD3<Float>(0.12, 0.31, 0.08),
            SIMD3<Float>(0.02, 0.17, 0.13), SIMD3<Float>(0.17, 0.24, 0.08)
        ]
        let offsets = [
            SIMD3<Float>(0.024, 0, 0), SIMD3<Float>(0.008, 0.022, 0),
            SIMD3<Float>(-0.019, 0.014, 0), SIMD3<Float>(-0.019, -0.014, 0),
            SIMD3<Float>(0.008, -0.022, 0)
        ]
        for point in points {
            for offset in offsets {
                sphere(SIMD3<Float>(0.018, 0.013, 0.010), color: petals, at: point + offset, in: parent)
            }
            sphere(SIMD3<Float>(0.011, 0.011, 0.011), color: centers, at: point + SIMD3<Float>(0, 0, 0.018), in: parent)
        }
    }

    private static func addTreeCanopyAccents(to parent: Entity) {
        let veins = UIColor(red: 0.13, green: 0.31, blue: 0.18, alpha: 0.78)
        let leafDetails: [(SIMD3<Float>, Float)] = [
            (SIMD3<Float>(-0.23, 0.24, 0.09), -0.72),
            (SIMD3<Float>(-0.15, 0.37, 0.10), -0.38),
            (SIMD3<Float>(-0.02, 0.41, 0.10), -0.10),
            (SIMD3<Float>(0.13, 0.37, 0.10), 0.34),
            (SIMD3<Float>(0.23, 0.25, 0.09), 0.68),
            (SIMD3<Float>(0.12, 0.15, 0.11), 0.50),
            (SIMD3<Float>(-0.12, 0.15, 0.11), -0.50)
        ]
        let greens = [
            UIColor(red: 0.30, green: 0.61, blue: 0.34, alpha: 1),
            UIColor(red: 0.43, green: 0.70, blue: 0.40, alpha: 1),
            UIColor(red: 0.24, green: 0.52, blue: 0.29, alpha: 1)
        ]
        for (index, detail) in leafDetails.enumerated() {
            let leaf = sphere(
                SIMD3<Float>(0.072, 0.036, 0.018),
                color: greens[index % greens.count],
                at: detail.0,
                in: parent
            )
            leaf.orientation = simd_quatf(angle: detail.1, axis: SIMD3<Float>(0, 0, 1))
            let vein = box(
                SIMD3<Float>(0.004, 0.052, 0.003),
                color: veins,
                at: detail.0,
                in: parent
            )
            vein.orientation = simd_quatf(angle: detail.1, axis: SIMD3<Float>(0, 0, 1))
        }
    }

    private static func addLighting(to parent: Entity) {
        let key = DirectionalLight()
        key.light.intensity = 1_900
        key.orientation = simd_quatf(angle: -.pi / 3, axis: SIMD3<Float>(1, 0, 0))
        key.position = SIMD3<Float>(-0.6, 1.1, 1.4)
        parent.addChild(key)

        let fill = DirectionalLight()
        fill.light.intensity = 650
        fill.orientation = simd_quatf(angle: .pi / 4, axis: SIMD3<Float>(0, 1, 0))
        parent.addChild(fill)

        let rim = DirectionalLight()
        rim.light.intensity = 420
        rim.orientation = simd_quatf(angle: .pi / 2.8, axis: SIMD3<Float>(1, 0, 0))
        parent.addChild(rim)
    }

    private static func material(_ color: UIColor) -> SimpleMaterial {
        SimpleMaterial(color: color, isMetallic: false)
    }

    @discardableResult
    private static func box(
        _ size: SIMD3<Float>,
        color: UIColor,
        at position: SIMD3<Float>,
        in parent: Entity
    ) -> ModelEntity {
        let cornerRadius = min(0.035, min(size.x, min(size.y, size.z)) * 0.18)
        let entity = ModelEntity(mesh: .generateBox(size: size, cornerRadius: cornerRadius), materials: [material(color)])
        entity.position = position
        parent.addChild(entity)
        return entity
    }

    @discardableResult
    private static func sphere(
        _ scale: SIMD3<Float>,
        color: UIColor,
        at position: SIMD3<Float>,
        in parent: Entity
    ) -> ModelEntity {
        let entity = ModelEntity(mesh: .generateSphere(radius: 1), materials: [material(color)])
        entity.scale = scale
        entity.position = position
        parent.addChild(entity)
        return entity
    }

    @discardableResult
    private static func cylinder(
        height: Float,
        radius: Float,
        color: UIColor,
        at position: SIMD3<Float>,
        in parent: Entity
    ) -> ModelEntity {
        let entity = ModelEntity(mesh: .generateCylinder(height: height, radius: radius), materials: [material(color)])
        entity.position = position
        parent.addChild(entity)
        return entity
    }

    private static func buildPet(
        in parent: Entity,
        species: String,
        sleeping: Bool,
        hungry: Bool,
        happy: Bool = false,
        outfit: String?,
        stage: Int
    ) {
        let fur: UIColor
        let shadow: UIColor
        switch species {
        case "dog":
            fur = UIColor(red: 0.78, green: 0.57, blue: 0.36, alpha: 1)
            shadow = UIColor(red: 0.56, green: 0.37, blue: 0.23, alpha: 1)
        case "rabbit":
            fur = UIColor(red: 0.94, green: 0.91, blue: 0.87, alpha: 1)
            shadow = UIColor(red: 0.78, green: 0.72, blue: 0.67, alpha: 1)
        default:
            fur = UIColor(red: 0.86, green: 0.55, blue: 0.31, alpha: 1)
            shadow = UIColor(red: 0.65, green: 0.37, blue: 0.20, alpha: 1)
        }
        let cream = UIColor(red: 0.98, green: 0.91, blue: 0.80, alpha: 1)
        let size = min(1.08, 0.90 + Float(max(1, stage)) * 0.045)

        sphere(SIMD3<Float>(0.30, 0.075, 0.19), color: UIColor(red: 0.72, green: 0.58, blue: 0.49, alpha: 1), at: SIMD3<Float>(0, -0.29, 0), in: parent)
        sphere(SIMD3<Float>(0.25, 0.055, 0.16), color: cream, at: SIMD3<Float>(0, -0.27, 0.01), in: parent)
        sphere(SIMD3<Float>(0.22 * size, 0.16 * size, 0.18), color: fur, at: SIMD3<Float>(0, -0.08, 0), in: parent)
        sphere(SIMD3<Float>(0.115, 0.095, 0.12), color: UIColor(white: 1, alpha: 0.72), at: SIMD3<Float>(0, -0.10, 0.13), in: parent)
        sphere(SIMD3<Float>(0.075, 0.065, 0.085), color: shadow, at: SIMD3<Float>(-0.25, -0.12, -0.015), in: parent)

        // Paws, tail, ears, and cheeks give the character a rounded toy silhouette.
        for side in [Float(-1), Float(1)] {
            sphere(SIMD3<Float>(0.065, 0.055, 0.075), color: fur, at: SIMD3<Float>(side * 0.14, -0.20, 0.09), in: parent)
        }
        if species == "rabbit" {
            sphere(SIMD3<Float>(0.045, 0.17, 0.055), color: fur, at: SIMD3<Float>(-0.095, 0.33, 0), in: parent)
            sphere(SIMD3<Float>(0.045, 0.17, 0.055), color: fur, at: SIMD3<Float>(0.095, 0.33, 0), in: parent)
            sphere(SIMD3<Float>(0.018, 0.115, 0.012), color: UIColor(red: 0.94, green: 0.63, blue: 0.66, alpha: 1), at: SIMD3<Float>(-0.095, 0.34, 0.05), in: parent)
            sphere(SIMD3<Float>(0.018, 0.115, 0.012), color: UIColor(red: 0.94, green: 0.63, blue: 0.66, alpha: 1), at: SIMD3<Float>(0.095, 0.34, 0.05), in: parent)
        } else if species == "dog" {
            sphere(SIMD3<Float>(0.08, 0.13, 0.075), color: shadow, at: SIMD3<Float>(-0.18, 0.19, 0.015), in: parent)
            sphere(SIMD3<Float>(0.08, 0.13, 0.075), color: shadow, at: SIMD3<Float>(0.18, 0.19, 0.015), in: parent)
        } else {
            sphere(SIMD3<Float>(0.09, 0.11, 0.08), color: fur, at: SIMD3<Float>(-0.17, 0.25, 0), in: parent)
            sphere(SIMD3<Float>(0.09, 0.11, 0.08), color: fur, at: SIMD3<Float>(0.17, 0.25, 0), in: parent)
            sphere(SIMD3<Float>(0.04, 0.055, 0.025), color: UIColor(red: 0.94, green: 0.62, blue: 0.65, alpha: 1), at: SIMD3<Float>(-0.17, 0.25, 0.065), in: parent)
            sphere(SIMD3<Float>(0.04, 0.055, 0.025), color: UIColor(red: 0.94, green: 0.62, blue: 0.65, alpha: 1), at: SIMD3<Float>(0.17, 0.25, 0.065), in: parent)
        }
        sphere(SIMD3<Float>(0.18 * size, 0.16 * size, 0.15), color: fur, at: SIMD3<Float>(0, 0.16, 0), in: parent)

        let eye = UIColor(red: 0.19, green: 0.15, blue: 0.13, alpha: 1)
        for side in [Float(-1), Float(1)] {
            if sleeping {
                box(SIMD3<Float>(0.045, 0.008, 0.008), color: eye, at: SIMD3<Float>(side * 0.075, 0.17, 0.141), in: parent)
            } else {
                sphere(SIMD3<Float>(0.022, 0.027, 0.016), color: eye, at: SIMD3<Float>(side * 0.075, 0.17, 0.14), in: parent)
                sphere(SIMD3<Float>(0.007, 0.009, 0.006), color: .white, at: SIMD3<Float>(side * 0.081, 0.18, 0.153), in: parent)
            }
            sphere(SIMD3<Float>(0.035, 0.022, 0.012), color: UIColor(red: 0.95, green: 0.61, blue: 0.58, alpha: hungry || happy ? 0.78 : 0.38), at: SIMD3<Float>(side * 0.12, 0.10, 0.14), in: parent)
        }
        sphere(SIMD3<Float>(0.025, 0.018, 0.018), color: UIColor(red: 0.36, green: 0.22, blue: 0.20, alpha: 1), at: SIMD3<Float>(0, 0.115, 0.16), in: parent)
        if species != "rabbit" && species != "dog" {
            let whisker = UIColor(red: 0.40, green: 0.30, blue: 0.25, alpha: 0.74)
            for side in [Float(-1), Float(1)] {
                box(SIMD3<Float>(0.065, 0.004, 0.004), color: whisker, at: SIMD3<Float>(side * 0.19, 0.105, 0.148), in: parent)
                box(SIMD3<Float>(0.055, 0.004, 0.004), color: whisker, at: SIMD3<Float>(side * 0.185, 0.085, 0.148), in: parent)
            }
        }

        if outfit == "outfit_scarf" {
            cylinder(height: 0.045, radius: 0.14, color: UIColor(red: 0.77, green: 0.28, blue: 0.32, alpha: 1), at: SIMD3<Float>(0, 0.005, 0), in: parent)
            box(SIMD3<Float>(0.055, 0.12, 0.035), color: UIColor(red: 0.83, green: 0.34, blue: 0.37, alpha: 1), at: SIMD3<Float>(0.10, -0.045, 0.13), in: parent)
        } else if outfit == "outfit_hat" {
            sphere(SIMD3<Float>(0.15, 0.055, 0.12), color: UIColor(red: 0.57, green: 0.35, blue: 0.40, alpha: 1), at: SIMD3<Float>(0, 0.31, 0), in: parent)
            sphere(SIMD3<Float>(0.035, 0.035, 0.035), color: cream, at: SIMD3<Float>(0.07, 0.35, 0.025), in: parent)
        }
    }

    private static func buildTree(in parent: Entity, level: Int, blooming: Bool) {
        let terra = UIColor(red: 0.70, green: 0.37, blue: 0.27, alpha: 1)
        let soil = UIColor(red: 0.28, green: 0.19, blue: 0.14, alpha: 1)
        let green = UIColor(red: 0.24, green: 0.48, blue: 0.31, alpha: 1)
        let lightGreen = UIColor(red: 0.40, green: 0.64, blue: 0.39, alpha: 1)
        let trunk = UIColor(red: 0.42, green: 0.27, blue: 0.18, alpha: 1)
        let growth = min(1.0, max(0.55, 0.63 + Float(level) * 0.08))

        cylinder(height: 0.16, radius: 0.15, color: terra, at: SIMD3<Float>(0, -0.29, 0), in: parent)
        cylinder(height: 0.025, radius: 0.165, color: UIColor(red: 0.78, green: 0.44, blue: 0.31, alpha: 1), at: SIMD3<Float>(0, -0.205, 0), in: parent)
        cylinder(height: 0.012, radius: 0.12, color: soil, at: SIMD3<Float>(0, -0.19, 0), in: parent)
        cylinder(height: 0.37 * growth, radius: 0.035, color: trunk, at: SIMD3<Float>(0, -0.015 + 0.18 * growth, 0), in: parent)
        let leftBranch = cylinder(height: 0.20 * growth, radius: 0.018, color: trunk, at: SIMD3<Float>(-0.07, 0.12 * growth, 0), in: parent)
        leftBranch.orientation = simd_quatf(angle: -.pi / 3.2, axis: SIMD3<Float>(0, 0, 1))
        let rightBranch = cylinder(height: 0.18 * growth, radius: 0.016, color: trunk, at: SIMD3<Float>(0.07, 0.15 * growth, 0), in: parent)
        rightBranch.orientation = simd_quatf(angle: .pi / 3.4, axis: SIMD3<Float>(0, 0, 1))

        let canopyY: Float = level <= 1 ? 0.20 : 0.28
        sphere(SIMD3<Float>(0.19 * growth, 0.22 * growth, 0.17 * growth), color: green, at: SIMD3<Float>(0, canopyY, 0), in: parent)
        let clusters: [(Float, Float, Float)] = [
            (-0.14, 0.18, 0.01), (0.13, 0.18, 0.02), (-0.07, 0.32, -0.01),
            (0.08, 0.34, 0.02), (0, 0.12, 0.09), (0.18, 0.26, -0.02), (-0.18, 0.28, -0.02)
        ]
        for (index, point) in clusters.enumerated() {
            let offset: Float = Float(max(1, level)) * 0.012
            sphere(
                SIMD3<Float>(0.095 * growth, 0.09 * growth, 0.085 * growth),
                color: index.isMultiple(of: 2) ? lightGreen : green,
                at: SIMD3<Float>(point.0, point.1 + offset, point.2),
                in: parent
            )
        }
        if blooming || level >= 4 {
            let pink = UIColor(red: 0.93, green: 0.58, blue: 0.63, alpha: 1)
            let flowers: [(Float, Float, Float)] = [(-0.13, 0.25, 0.10), (0.10, 0.34, 0.08), (0.02, 0.15, 0.14), (0.17, 0.23, 0.08)]
            for (x, y, z) in flowers {
                sphere(SIMD3<Float>(0.032, 0.032, 0.03), color: pink, at: SIMD3<Float>(x, y, z), in: parent)
                sphere(SIMD3<Float>(0.012, 0.012, 0.012), color: UIColor(red: 1, green: 0.84, blue: 0.47, alpha: 1), at: SIMD3<Float>(x, y, z + 0.025), in: parent)
            }
        }
    }

    private static func buildRoom(
        in parent: Entity,
        placements: [RoomPlacementItem],
        petSpecies: String,
        petSleeping: Bool,
        petOutfit: String?,
        treeLevel: Int,
        treeBlooming: Bool,
        isEvening: Bool,
        isLampOn: Bool
    ) async {
        let shellName = isEvening ? "UstwoRoomShellEvening" : "UstwoRoomShellDay"
        if let shell = try? await Entity(named: shellName, in: .main) {
            parent.addChild(shell)
        } else {
            buildRoomShell(in: parent, isEvening: isEvening)
        }
        let wood = UIColor(red: 0.59, green: 0.42, blue: 0.29, alpha: 1)

        for item in placements {
            let x = Float((item.x - 0.5) * 1.08)
            let z = Float((item.y - 0.66) * 1.65)
            switch item.itemCode {
            case "sofa_cream":
                buildSofa(in: parent, at: SIMD3<Float>(x, -0.18, z))
                let pet = Entity()
                pet.position = SIMD3<Float>(x, 0.04, z + 0.10)
                parent.addChild(pet)
                await addPetModel(in: pet, species: petSpecies, sleeping: petSleeping, hungry: false, happy: false, outfit: petOutfit, stage: 2, sizeMultiplier: 0.58)
            case "frame_wall":
                let wallY = Float((0.50 - item.y) * 0.60)
                box(SIMD3<Float>(0.19, 0.23, 0.035), color: wood, at: SIMD3<Float>(x, wallY, -0.465), in: parent)
                box(SIMD3<Float>(0.15, 0.19, 0.012), color: UIColor(red: 0.76, green: 0.66, blue: 0.52, alpha: 1), at: SIMD3<Float>(x, wallY, -0.442), in: parent)
            case "plant_monstera":
                let plant = Entity()
                plant.position = SIMD3<Float>(x, 0.05, z)
                parent.addChild(plant)
                await addTreeModel(in: plant, level: treeLevel, blooming: treeBlooming, sizeMultiplier: 0.50)
            case "rug_rose":
                let rug = sphere(SIMD3<Float>(0.35, 0.025, 0.23), color: UIColor(red: 0.77, green: 0.50, blue: 0.48, alpha: 1), at: SIMD3<Float>(x, -0.315, z), in: parent)
                rug.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0))
            case "bed_linen":
                box(SIMD3<Float>(0.42, 0.11, 0.30), color: UIColor(red: 0.76, green: 0.55, blue: 0.52, alpha: 1), at: SIMD3<Float>(x, -0.23, z), in: parent)
                box(SIMD3<Float>(0.44, 0.045, 0.32), color: UIColor(red: 0.94, green: 0.89, blue: 0.82, alpha: 1), at: SIMD3<Float>(x, -0.15, z), in: parent)
            case "table_oak":
                box(SIMD3<Float>(0.33, 0.035, 0.22), color: wood, at: SIMD3<Float>(x, -0.08, z), in: parent)
                for lx in [Float(-0.12), Float(0.12)] {
                    for lz in [Float(-0.075), Float(0.075)] {
                        box(SIMD3<Float>(0.025, 0.18, 0.025), color: wood, at: SIMD3<Float>(x + lx, -0.19, z + lz), in: parent)
                    }
                }
            case "bookshelf_mini":
                box(SIMD3<Float>(0.20, 0.31, 0.10), color: wood, at: SIMD3<Float>(x, -0.13, z), in: parent)
                let bookColors = [
                    UIColor(red: 0.75, green: 0.35, blue: 0.38, alpha: 1),
                    UIColor(red: 0.39, green: 0.55, blue: 0.47, alpha: 1),
                    UIColor(red: 0.80, green: 0.66, blue: 0.42, alpha: 1)
                ]
                for (rowIndex, row) in [Float(-0.21), Float(-0.13), Float(-0.05)].enumerated() {
                    box(SIMD3<Float>(0.17, 0.012, 0.09), color: UIColor(red: 0.76, green: 0.59, blue: 0.42, alpha: 1), at: SIMD3<Float>(x, row, z + 0.055), in: parent)
                    for slot in 0..<3 {
                        let bookHeight = 0.045 + Float((slot + rowIndex) % 2) * 0.012
                        box(
                            SIMD3<Float>(0.026, bookHeight, 0.045),
                            color: bookColors[(slot + rowIndex) % bookColors.count],
                            at: SIMD3<Float>(x + Float(slot - 1) * 0.043, row + bookHeight * 0.5 + 0.008, z + 0.052),
                            in: parent
                        )
                    }
                }
            case "lamp_warm":
                cylinder(height: 0.018, radius: 0.065, color: wood, at: SIMD3<Float>(x, -0.285, z), in: parent)
                cylinder(height: 0.22, radius: 0.012, color: wood, at: SIMD3<Float>(x, -0.18, z), in: parent)
                sphere(SIMD3<Float>(0.09, 0.075, 0.09), color: isLampOn ? UIColor(red: 1, green: 0.81, blue: 0.47, alpha: 1) : UIColor(red: 0.72, green: 0.65, blue: 0.54, alpha: 1), at: SIMD3<Float>(x, -0.04, z), in: parent)
            default:
                break
            }
        }

        if !placements.contains(where: { $0.itemCode == "plant_monstera" }) {
            let plant = Entity()
            plant.position = SIMD3<Float>(0.41, 0.05, -0.13)
            parent.addChild(plant)
            await addTreeModel(in: plant, level: treeLevel, blooming: treeBlooming, sizeMultiplier: 0.50)
        }
        if !placements.contains(where: { $0.itemCode == "sofa_cream" }) {
            let pet = Entity()
            pet.position = SIMD3<Float>(0, 0.04, 0.08)
            parent.addChild(pet)
            await addPetModel(in: pet, species: petSpecies, sleeping: petSleeping, hungry: false, happy: false, outfit: petOutfit, stage: 2, sizeMultiplier: 0.58)
        }
    }

    private static func buildRoomShell(in parent: Entity, isEvening: Bool) {
        let wall = isEvening
            ? UIColor(red: 0.42, green: 0.39, blue: 0.46, alpha: 1)
            : UIColor(red: 0.91, green: 0.86, blue: 0.78, alpha: 1)
        let wood = UIColor(red: 0.59, green: 0.42, blue: 0.29, alpha: 1)
        box(SIMD3<Float>(1.25, 0.035, 1.05), color: UIColor(red: 0.70, green: 0.52, blue: 0.37, alpha: 1), at: SIMD3<Float>(0, -0.34, 0.02), in: parent)
        for index in -2...2 {
            box(SIMD3<Float>(1.20, 0.004, 0.006), color: UIColor(red: 0.54, green: 0.38, blue: 0.27, alpha: 1), at: SIMD3<Float>(0, -0.320, Float(index) * 0.17), in: parent)
        }
        box(SIMD3<Float>(1.25, 0.72, 0.035), color: wall, at: SIMD3<Float>(0, 0.02, -0.50), in: parent)
        box(SIMD3<Float>(0.035, 0.72, 1.05), color: wall.withAlphaComponent(0.82), at: SIMD3<Float>(-0.61, 0.02, 0.02), in: parent)
        box(SIMD3<Float>(1.20, 0.055, 0.035), color: wood, at: SIMD3<Float>(0, -0.285, -0.465), in: parent)
        let windowSky = isEvening
            ? UIColor(red: 0.22, green: 0.29, blue: 0.42, alpha: 1)
            : UIColor(red: 0.49, green: 0.69, blue: 0.78, alpha: 1)
        box(SIMD3<Float>(0.39, 0.30, 0.018), color: windowSky, at: SIMD3<Float>(-0.27, 0.20, -0.475), in: parent)
        box(SIMD3<Float>(0.025, 0.31, 0.025), color: wood, at: SIMD3<Float>(-0.27, 0.20, -0.45), in: parent)
        box(SIMD3<Float>(0.40, 0.025, 0.025), color: wood, at: SIMD3<Float>(-0.27, 0.20, -0.45), in: parent)
        let curtain = UIColor(red: 0.78, green: 0.52, blue: 0.48, alpha: 1)
        box(SIMD3<Float>(0.055, 0.34, 0.028), color: curtain, at: SIMD3<Float>(-0.50, 0.20, -0.445), in: parent)
        box(SIMD3<Float>(0.055, 0.34, 0.028), color: curtain, at: SIMD3<Float>(-0.04, 0.20, -0.445), in: parent)
    }

    private static func buildSofa(in parent: Entity, at origin: SIMD3<Float>) {
        let green = UIColor(red: 0.34, green: 0.45, blue: 0.34, alpha: 1)
        box(SIMD3<Float>(0.54, 0.20, 0.18), color: green.withAlphaComponent(0.88), at: origin + SIMD3<Float>(0, 0.08, -0.035), in: parent)
        box(SIMD3<Float>(0.62, 0.12, 0.23), color: UIColor(red: 0.43, green: 0.55, blue: 0.40, alpha: 1), at: origin + SIMD3<Float>(0, -0.04, 0.015), in: parent)
        box(SIMD3<Float>(0.08, 0.22, 0.23), color: green, at: origin + SIMD3<Float>(-0.27, 0.03, 0.01), in: parent)
        box(SIMD3<Float>(0.08, 0.22, 0.23), color: green, at: origin + SIMD3<Float>(0.27, 0.03, 0.01), in: parent)
        box(SIMD3<Float>(0.17, 0.13, 0.035), color: UIColor(red: 0.91, green: 0.81, blue: 0.69, alpha: 1), at: origin + SIMD3<Float>(-0.13, 0.10, 0.07), in: parent)
    }
}
