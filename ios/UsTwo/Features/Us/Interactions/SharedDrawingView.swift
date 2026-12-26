import SwiftUI
import UIKit

/// U39 / B07 — Bảng vẽ chung
/// - Uses canonical `env.sharedDrawingSessionId` so BOTH phones join the exact same board (fixes random UUID B07!).
/// - Full-bleed paper canvas, bottom color palette with selected ring + Vietnamese accessibility labels,
///   undo own strokes only, reconnect/sync indicator, and save-to-Album opening confirmation.
public struct SharedDrawingView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var strokes: [DrawingStrokeItem] = []
    @State private var activePoints: [NormalizedPoint] = []
    @State private var selectedColorHex = "#953747"
    @State private var lineWidth: Double = 4.0
    @State private var isSyncing = false
    @State private var statusMessage: String?
    @State private var savedToAlbum = false

    private let palette: [(hex: String, name: String)] = [
        ("#953747", "Đỏ rượu"),
        ("#22211F", "Đen than"),
        ("#B87D2A", "Vàng mật"),
        ("#3F7D5C", "Xanh lá"),
        ("#3C6EA5", "Xanh lam"),
        ("#70598F", "Tím trầm")
    ]

    private var sessionId: UUID {
        env.sharedDrawingSessionId
    }

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 12) {
                // Subtle connection/sync header
                HStack {
                    Text(env.syncEngine.isOnline ? "Cùng vẽ với \(env.partnerDisplayLabel)" : "Đang ngoại tuyến — nét vẽ lưu tạm")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Spacer()
                    Button {
                        Task { await refreshStrokes() }
                    } label: {
                        HStack(spacing: 4) {
                            if isSyncing {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption)
                            }
                            Text("Đồng bộ")
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(UsTwoTheme.accent)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)

                // Full-bleed paper drawing canvas
                GeometryReader { geo in
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(UsTwoTheme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(UsTwoTheme.divider, lineWidth: 1)
                            )

                        Canvas { ctx, size in
                            for stroke in strokes where stroke.undoneAt == nil {
                                drawStroke(points: stroke.points, colorHex: stroke.colorHex, width: stroke.lineWidth, in: &ctx, size: size)
                            }
                            if !activePoints.isEmpty {
                                drawStroke(points: activePoints, colorHex: selectedColorHex, width: lineWidth, in: &ctx, size: size)
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let nx = max(0, min(1, value.location.x / max(geo.size.width, 1)))
                                    let ny = max(0, min(1, value.location.y / max(geo.size.height, 1)))
                                    if activePoints.count < 450 {
                                        activePoints.append(NormalizedPoint(x: nx, y: ny))
                                    }
                                }
                                .onEnded { _ in
                                    finishActiveStroke()
                                }
                        )
                    }
                }
                .padding(.horizontal, 16)

                // Color palette with selected ring + accessible Vietnamese names
                HStack(spacing: 14) {
                    ForEach(palette, id: \.hex) { item in
                        Button {
                            selectedColorHex = item.hex
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(colorFromHex(item.hex))
                                    .frame(width: 26, height: 26)
                                if selectedColorHex == item.hex {
                                    Circle()
                                        .stroke(UsTwoTheme.textPrimary, lineWidth: 2)
                                        .frame(width: 34, height: 34)
                                }
                            }
                            .frame(width: 38, height: UsTwoTheme.minTouchSize)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Màu \(item.name)")
                        .accessibilityAddTraits(selectedColorHex == item.hex ? .isSelected : [])
                    }
                }

                // Brush size + Undo own + Save to Album
                HStack(spacing: 12) {
                    Slider(value: $lineWidth, in: 2...14)
                        .tint(UsTwoTheme.accent)
                        .frame(maxWidth: 110)
                        .accessibilityLabel("Độ dày nét vẽ")

                    Button {
                        Task { await undoOwnLastStroke() }
                    } label: {
                        Text("Hoàn tác")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .accessibilityHint("Chỉ hoàn tác nét vẽ gần nhất của bạn")

                    Button {
                        Task { await saveDrawingToAlbum() }
                    } label: {
                        Text("Lưu Album")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .padding(.horizontal, 16)
                            .frame(minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoTheme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .padding(.horizontal, 16)

                if let statusMessage {
                    HStack(spacing: 10) {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.sage)
                        if savedToAlbum {
                            Button("Mở Album") {
                                env.navigateToUs(.albumAndMemoryMap)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                        }
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .navigationTitle("Bảng vẽ chung")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await refreshStrokes()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(2500))
                if !Task.isCancelled && activePoints.isEmpty && !isSyncing {
                    await refreshStrokes()
                }
            }
        }
    }

    private func refreshStrokes() async {
        isSyncing = true
        defer { isSyncing = false }
        if let remote = try? await env.gateway.fetchDrawingStrokes(sessionId: sessionId) {
            mergeStrokes(remote)
        }
    }

    private func drawStroke(points: [NormalizedPoint], colorHex: String, width: Double, in ctx: inout GraphicsContext, size: CGSize) {
        guard let first = points.first else { return }
        var path = Path()
        path.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
        for pt in points.dropFirst() {
            path.addLine(to: CGPoint(x: pt.x * size.width, y: pt.y * size.height))
        }
        ctx.stroke(path, with: .color(colorFromHex(colorHex)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func finishActiveStroke() {
        guard !activePoints.isEmpty, let uid = env.activeUserId else {
            activePoints = []
            return
        }
        let stroke = DrawingStrokeItem(
            id: UUID(),
            seq: Int64(strokes.count + 1),
            clientStrokeId: "stroke-\(UUID().uuidString.lowercased())",
            authorId: uid,
            colorHex: selectedColorHex,
            lineWidth: lineWidth,
            points: activePoints,
            undoneAt: nil
        )
        activePoints = []
        mergeStrokes([stroke])
        Task {
            do {
                _ = try await env.gateway.submitDrawingStroke(sessionId: sessionId, stroke: stroke)
                await refreshStrokes()
            } catch {
                statusMessage = "Chưa đồng bộ được nét vẽ: \(error.localizedDescription)"
            }
        }
    }

    private func mergeStrokes(_ incoming: [DrawingStrokeItem]) {
        var map = Dictionary(uniqueKeysWithValues: strokes.map { ($0.clientStrokeId, $0) })
        for s in incoming { map[s.clientStrokeId] = s }
        strokes = map.values.sorted { $0.seq < $1.seq }
    }

    private func undoOwnLastStroke() async {
        guard let uid = env.activeUserId,
              let idx = strokes.lastIndex(where: { $0.authorId == uid && $0.undoneAt == nil }) else {
            statusMessage = "Không có nét vẽ nào của bạn để hoàn tác."
            savedToAlbum = false
            return
        }
        let target = strokes[idx]
        strokes[idx].undoneAt = env.clock.now
        do {
            try await env.gateway.undoDrawingStroke(strokeId: target.id)
        } catch {
            if let revertIdx = strokes.firstIndex(where: { $0.clientStrokeId == target.clientStrokeId }) {
                strokes[revertIdx].undoneAt = nil
            }
            statusMessage = "Chưa hoàn tác được nét vẽ: \(error.localizedDescription)"
        }
    }

    private func saveDrawingToAlbum() async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 900))
        let img = renderer.image { ctx in
            UIColor(red: 0.988, green: 0.980, blue: 0.969, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 900, height: 900))
            for stroke in strokes where stroke.undoneAt == nil {
                guard let first = stroke.points.first else { continue }
                let bez = UIBezierPath()
                bez.lineWidth = stroke.lineWidth * 2
                bez.lineCapStyle = .round
                bez.move(to: CGPoint(x: first.x * 900, y: first.y * 900))
                for p in stroke.points.dropFirst() {
                    bez.addLine(to: CGPoint(x: p.x * 900, y: p.y * 900))
                }
                UIColor(colorFromHex(stroke.colorHex)).setStroke()
                bez.stroke()
            }
        }
        guard let jpeg = img.jpegData(compressionQuality: 0.88) else { return }
        let name = "drawing_\(UUID().uuidString.lowercased()).jpg"
        _ = try? env.mediaStore.writeProtectedData(jpeg, filename: name)
        let outbox = env.syncEngine.enqueueMoment(
            coupleId: couple.id,
            senderId: uid,
            localMediaFilename: name,
            caption: "Bản vẽ chung của hai đứa",
            allowWidget: false
        )
        let outcome = await env.syncEngine.flushItem(clientId: outbox.clientId, activeSenderId: uid)
        if case .confirmed = outcome {
            await env.refreshDelta()
            savedToAlbum = true
            statusMessage = "Đã lưu bản vẽ vào Album ảnh."
        } else {
            savedToAlbum = false
            statusMessage = "Đã lưu bản vẽ trên máy — sẽ đồng bộ lên Album khi có mạng."
        }
    }

    private func colorFromHex(_ hex: String) -> Color {
        let cleaned = hex.replacingOccurrences(of: "#", with: "")
        guard let val = UInt64(cleaned, radix: 16) else { return UsTwoTheme.accent }
        return Color(
            red: Double((val >> 16) & 0xFF) / 255.0,
            green: Double((val >> 8) & 0xFF) / 255.0,
            blue: Double(val & 0xFF) / 255.0
        )
    }
}
