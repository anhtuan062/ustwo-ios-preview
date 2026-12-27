import RealityKit
import SwiftUI
import UIKit
import simd

/// A small, fully virtual RealityKit diorama that can be inspected from every side.
/// The current scenes are built from native meshes so they work without downloading assets.
enum Interactive3DScene: Equatable {
    case pet(species: String, isSleeping: Bool, isHungry: Bool, isBlinking: Bool, isHappy: Bool, outfit: String?, stage: Int)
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

    @State private var sceneRoot = Entity()
    @State private var renderedScene: Interactive3DScene?
    @State private var yaw: Float = -0.32
    @State private var pitch: Float = -0.12
    @State private var zoom: Float = 1
    @State private var dragStartYaw: Float = -0.32
    @State private var dragStartPitch: Float = -0.12
    @State private var zoomAtPinchStart: Float = 1
    @State private var isDragging = false
    @State private var isPinching = false

    var body: some View {
        ZStack {
            RealityView { content in
                content.camera = .virtual
                syncScene()
                content.add(sceneRoot)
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
                    Text("Kéo để xoay · Chụm để thu phóng")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color(red: 0.31, green: 0.27, blue: 0.23))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .allowsHitTesting(true)
        }
        .onChange(of: scene) { _, _ in syncScene() }
        .accessibilityHint("Kéo để xem mô hình từ nhiều góc. Chụm hai ngón tay để thu phóng.")
        .accessibilityAction { onTap?() }
    }

    private func syncScene() {
        guard renderedScene != scene else { return }
        for child in Array(sceneRoot.children) { child.removeFromParent() }
        sceneRoot.addChild(Companion3DSceneBuilder.build(scene))
        renderedScene = scene
        applyCameraOrbit()
    }

    private func applyCameraOrbit() {
        let horizontal = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        let vertical = simd_quatf(angle: pitch, axis: SIMD3<Float>(1, 0, 0))
        sceneRoot.orientation = horizontal * vertical
        sceneRoot.scale = SIMD3<Float>(repeating: zoom)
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
    static func build(_ scene: Interactive3DScene) -> Entity {
        let root = Entity()
        addLighting(to: root)
        switch scene {
        case let .pet(species, isSleeping, isHungry, isBlinking, isHappy, outfit, stage):
            buildPet(
                in: root,
                species: species,
                sleeping: isSleeping || isBlinking,
                hungry: isHungry,
                happy: isHappy,
                outfit: outfit,
                stage: stage
            )
        case let .tree(level, isBlooming):
            buildTree(in: root, level: level, blooming: isBlooming)
        case let .room(placements, petSpecies, petSleeping, petOutfit, treeLevel, treeBlooming, isEvening, isLampOn):
            buildRoom(
                in: root,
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
        return root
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
        let entity = ModelEntity(mesh: .generateBox(size: size), materials: [material(color)])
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
    ) {
        let wall = isEvening
            ? UIColor(red: 0.42, green: 0.39, blue: 0.46, alpha: 1)
            : UIColor(red: 0.91, green: 0.86, blue: 0.78, alpha: 1)
        let wood = UIColor(red: 0.59, green: 0.42, blue: 0.29, alpha: 1)
        box(SIMD3<Float>(1.25, 0.035, 1.05), color: UIColor(red: 0.70, green: 0.52, blue: 0.37, alpha: 1), at: SIMD3<Float>(0, -0.34, 0.02), in: parent)
        box(SIMD3<Float>(1.25, 0.72, 0.035), color: wall, at: SIMD3<Float>(0, 0.02, -0.50), in: parent)
        box(SIMD3<Float>(0.035, 0.72, 1.05), color: wall.withAlphaComponent(0.82), at: SIMD3<Float>(-0.61, 0.02, 0.02), in: parent)
        box(SIMD3<Float>(1.20, 0.035, 0.035), color: wood, at: SIMD3<Float>(0, -0.30, -0.47), in: parent)

        // Recessed window on the back wall with a crossbar and a soft sky panel.
        box(SIMD3<Float>(0.39, 0.30, 0.018), color: UIColor(red: 0.34, green: 0.48, blue: 0.59, alpha: 1), at: SIMD3<Float>(-0.27, 0.20, -0.475), in: parent)
        box(SIMD3<Float>(0.025, 0.31, 0.025), color: wood, at: SIMD3<Float>(-0.27, 0.20, -0.45), in: parent)
        box(SIMD3<Float>(0.40, 0.025, 0.025), color: wood, at: SIMD3<Float>(-0.27, 0.20, -0.45), in: parent)

        for item in placements {
            let x = Float((item.x - 0.5) * 0.92)
            let z = Float((item.y - 0.66) * 0.72)
            switch item.itemCode {
            case "sofa_cream":
                buildSofa(in: parent, at: SIMD3<Float>(x, -0.18, z))
                let pet = Entity()
                pet.position = SIMD3<Float>(x, 0.04, z + 0.10)
                parent.addChild(pet)
                buildPet(in: pet, species: petSpecies, sleeping: petSleeping, hungry: false, outfit: petOutfit, stage: 2)
            case "frame_wall":
                let wallY = Float((0.50 - item.y) * 0.60)
                box(SIMD3<Float>(0.19, 0.23, 0.035), color: wood, at: SIMD3<Float>(x, wallY, -0.465), in: parent)
                box(SIMD3<Float>(0.15, 0.19, 0.012), color: UIColor(red: 0.76, green: 0.66, blue: 0.52, alpha: 1), at: SIMD3<Float>(x, wallY, -0.442), in: parent)
            case "plant_monstera":
                let plant = Entity()
                plant.position = SIMD3<Float>(x, 0.05, z)
                parent.addChild(plant)
                buildTree(in: plant, level: treeLevel, blooming: treeBlooming)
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
                for row in [Float(-0.21), Float(-0.13), Float(-0.05)] {
                    box(SIMD3<Float>(0.17, 0.012, 0.09), color: UIColor(red: 0.76, green: 0.59, blue: 0.42, alpha: 1), at: SIMD3<Float>(x, row, z + 0.055), in: parent)
                }
            case "lamp_warm":
                cylinder(height: 0.22, radius: 0.012, color: wood, at: SIMD3<Float>(x, -0.18, z), in: parent)
                sphere(SIMD3<Float>(0.09, 0.075, 0.09), color: isLampOn ? UIColor(red: 1, green: 0.81, blue: 0.47, alpha: 1) : UIColor(red: 0.72, green: 0.65, blue: 0.54, alpha: 1), at: SIMD3<Float>(x, -0.04, z), in: parent)
            default:
                break
            }
        }

        if !placements.contains(where: { $0.itemCode == "plant_monstera" }) {
            let plant = Entity()
            plant.position = SIMD3<Float>(0.39, 0.05, 0.18)
            parent.addChild(plant)
            buildTree(in: plant, level: treeLevel, blooming: treeBlooming)
        }
        if !placements.contains(where: { $0.itemCode == "sofa_cream" }) {
            let pet = Entity()
            pet.position = SIMD3<Float>(0, 0.04, 0.08)
            parent.addChild(pet)
            buildPet(in: pet, species: petSpecies, sleeping: petSleeping, hungry: false, outfit: petOutfit, stage: 2)
        }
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
