import SwiftUI

/// T06 (V1.1 / AC15): Stroke-based shared drawing canvas using normalized coordinates (0...1).
/// - Sends individual strokes with idempotent clientStrokeId (never streams raw bitmaps per drag point).
/// - Supports undo own stroke only, reconnect replay without duplicates, and saving canvas snapshot to Album.
public struct SharedDrawingView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var sessionId = UUID()
    @State private var strokes: [DrawingStrokeItem] = []
    @State private var activePoints: [NormalizedPoint] = []
    @State private var selectedColorHex = "#C97A7E"
    @State private var lineWidth: Double = 4.0
    @State private var statusMessage: String?

    private let palette = ["#C97A7E", "#3B3A38", "#E09F3E", "#4A7C59", "#4B7BEC", "#9B59B6"]

    public var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD, style: .continuous)
                        .fill(UsTwoTheme.surface)
                        .overlay(RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD).stroke(UsTwoTheme.divider))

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

            // Palette & Controls
            HStack(spacing: 12) {
                ForEach(palette, id: \.self) { hex in
                    Circle()
                        .fill(colorFromHex(hex))
                        .frame(width: 28, height: 28)
                        .overlay(Circle().stroke(selectedColorHex == hex ? Color.primary : Color.clear, lineWidth: 2))
                        .onTapGesture { selectedColorHex = hex }
                        .frame(minWidth: 36, minHeight: UsTwoTheme.minTouchSize)
                }
            }

            HStack(spacing: 12) {
                Slider(value: $lineWidth, in: 2...14)
                    .frame(maxWidth: 140)
                Button("Hoàn tác nét của mình") {
                    Task { await undoOwnLastStroke() }
                }
                .buttonStyle(.bordered)
                .frame(minHeight: UsTwoTheme.minTouchSize)

                Button("Lưu vào album") {
                    Task { await saveDrawingToAlbum() }
                }
                .buttonStyle(.borderedProminent)
                .tint(UsTwoTheme.accent)
                .frame(minHeight: UsTwoTheme.minTouchSize)
            }
            .padding(.horizontal, 16)

            if let statusMessage {
                Text(statusMessage).font(.caption).foregroundStyle(UsTwoTheme.accent)
            }
        }
        .padding(.vertical, 12)
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Bảng vẽ chung")
        .task {
            if let remote = try? await env.gateway.fetchDrawingStrokes(sessionId: sessionId) {
                mergeStrokes(remote)
            }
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
            _ = try? await env.gateway.submitDrawingStroke(sessionId: sessionId, stroke: stroke)
        }
    }

    private func mergeStrokes(_ incoming: [DrawingStrokeItem]) {
        var map = Dictionary(uniqueKeysWithValues: strokes.map { ($0.clientStrokeId, $0) })
        for s in incoming { map[s.clientStrokeId] = s }
        strokes = map.values.sorted { $0.seq < $1.seq }
    }

    private func undoOwnLastStroke() async {
        guard let uid = env.activeUserId,
              let idx = strokes.lastIndex(where: { $0.authorId == uid && $0.undoneAt == nil }) else { return }
        let target = strokes[idx]
        strokes[idx].undoneAt = env.clock.now
        try? await env.gateway.undoDrawingStroke(strokeId: target.id)
    }

    private func saveDrawingToAlbum() async {
        guard let couple = env.couple, let uid = env.activeUserId else { return }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 900))
        let img = renderer.image { ctx in
            UIColor(red: 0.98, green: 0.965, blue: 0.945, alpha: 1).setFill()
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
        guard let jpeg = img.jpegData(compressionQuality: 0.85) else { return }
        let name = "drawing_\(UUID().uuidString.lowercased()).jpg"
        _ = try? env.mediaStore.writeProtectedData(jpeg, filename: name)
        _ = env.syncEngine.enqueueMoment(coupleId: couple.id, senderId: uid, localMediaFilename: name, caption: "Bản vẽ chung của hai đứa", allowWidget: false)
        await env.syncEngine.flushAllPending()
        statusMessage = "Đã lưu bản vẽ vào Album chung!"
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
