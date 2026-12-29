import SwiftUI
import UIKit

/// F04–F05 — Bảng vẽ chung
/// - Uses canonical `env.sharedDrawingSessionId` so both devices draw on the same canvas.
/// - 44pt accessible color swatches, double-tap save lock, empty-canvas guard,
///   unsynced-stroke tracking + retry, and confirmation when leaving with unsynced strokes.
public struct SharedDrawingView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var strokes: [DrawingStrokeItem] = []
    @State private var activePoints: [NormalizedPoint] = []
    @State private var unsyncedStrokeIds: Set<String> = []
    @State private var selectedColorHex = "#800F2F"
    @State private var lineWidth: Double = 4.0
    @State private var isSyncing = false
    @State private var isSaving = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var savedToAlbum = false
    @State private var showLeaveConfirm = false

    private let palette: [(hex: String, name: String)] = [
        ("#800F2F", "Đỏ rượu"),
        ("#261B19", "Đen than"),
        ("#B87D2A", "Vàng mật"),
        ("#3F7D5C", "Xanh lá"),
        ("#3C6EA5", "Xanh lam"),
        ("#70598F", "Tím trầm")
    ]

    private var sessionId: UUID {
        env.sharedDrawingSessionId
    }

    private var visibleStrokes: [DrawingStrokeItem] {
        strokes.filter { $0.undoneAt == nil }
    }

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            VStack(spacing: 12) {
                HStack {
                    Text(env.syncEngine.isOnline
                         ? (unsyncedStrokeIds.isEmpty ? "Cùng vẽ với \(env.partnerDisplayLabel)" : "Còn \(unsyncedStrokeIds.count) nét chưa đồng bộ")
                         : "Đang ngoại tuyến — nét vẽ lưu tạm")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.textSecondary)
                    Spacer()
                    Button {
                        Task { await retryUnsyncedAndRefresh() }
                    } label: {
                        HStack(spacing: 4) {
                            if isSyncing {
                                ProgressView().controlSize(.mini).tint(UsTwoPaperPalette.wine)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption)
                            }
                            Text("Đồng bộ")
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .frame(minHeight: 36)
                    }
                    .disabled(isSyncing)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)

                GeometryReader { geo in
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(UsTwoPaperPalette.divider, lineWidth: 1)
                            )

                        Canvas { ctx, size in
                            for stroke in visibleStrokes {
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

                // Color palette with full 44×44 touch targets
                HStack(spacing: 8) {
                    ForEach(palette, id: \.hex) { item in
                        Button {
                            UsTwoHaptics.light()
                            selectedColorHex = item.hex
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(colorFromHex(item.hex))
                                    .frame(width: 26, height: 26)
                                if selectedColorHex == item.hex {
                                    Circle()
                                        .stroke(UsTwoPaperPalette.textPrimary, lineWidth: 2)
                                        .frame(width: 34, height: 34)
                                }
                            }
                            .frame(width: UsTwoTheme.minTouchSize, height: UsTwoTheme.minTouchSize)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Màu \(item.name)")
                        .accessibilityAddTraits(selectedColorHex == item.hex ? .isSelected : [])
                    }
                }

                // Brush size + Undo own + Save to Album
                HStack(spacing: 12) {
                    Slider(value: $lineWidth, in: 2...14)
                        .tint(UsTwoPaperPalette.wine)
                        .frame(maxWidth: 110)
                        .accessibilityLabel("Độ dày nét vẽ")

                    Button {
                        Task { await undoOwnLastStroke() }
                    } label: {
                        Text("Hoàn tác")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoPaperPalette.textPrimary)
                            .padding(.horizontal, 14)
                            .frame(minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoPaperPalette.controlFill)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .accessibilityHint("Chỉ hoàn tác nét vẽ gần nhất của bạn")

                    Button {
                        Task { await saveDrawingToAlbum() }
                    } label: {
                        HStack(spacing: 6) {
                            if isSaving {
                                ProgressView().controlSize(.small).tint(.white)
                            }
                            Text(isSaving ? "Đang lưu…" : "Lưu Album")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: UsTwoTheme.minTouchSize)
                        .background(visibleStrokes.isEmpty ? UsTwoPaperPalette.wine.opacity(0.42) : UsTwoPaperPalette.wine)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(isSaving || visibleStrokes.isEmpty)
                }
                .padding(.horizontal, 16)

                if let errorMessage {
                    HStack(spacing: 10) {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                        Button("Thử lại") {
                            Task { await retryUnsyncedAndRefresh() }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                    }
                    .padding(.horizontal, 16)
                }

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
                            .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 12)
        }
        .navigationTitle("Bảng vẽ chung")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(!unsyncedStrokeIds.isEmpty)
        .toolbar {
            if !unsyncedStrokeIds.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showLeaveConfirm = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("Quay lại")
                        }
                        .foregroundStyle(UsTwoPaperPalette.wine)
                    }
                }
            }
        }
        .confirmationDialog(
            "Rời khỏi Bảng vẽ chung?",
            isPresented: $showLeaveConfirm,
            titleVisibility: .visible
        ) {
            Button("Đồng bộ lại trước") {
                Task { await retryUnsyncedAndRefresh() }
            }
            Button("Vẫn rời khỏi", role: .destructive) {
                dismiss()
            }
            Button("Ở lại", role: .cancel) {}
        } message: {
            Text("Một số nét vẽ mới chưa kịp đồng bộ lên máy chủ.")
        }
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

    private func retryUnsyncedAndRefresh() async {
        errorMessage = nil
        let pending = strokes.filter { unsyncedStrokeIds.contains($0.clientStrokeId) && $0.undoneAt == nil }
        for stroke in pending {
            do {
                _ = try await env.gateway.submitDrawingStroke(sessionId: sessionId, stroke: stroke)
                unsyncedStrokeIds.remove(stroke.clientStrokeId)
            } catch {
                errorMessage = "Chưa đồng bộ được nét vẽ: \(error.localizedDescription)"
            }
        }
        await refreshStrokes()
    }

    private func refreshStrokes() async {
        isSyncing = true
        defer { isSyncing = false }
        do {
            let remote = try await env.gateway.fetchDrawingStrokes(sessionId: sessionId)
            mergeStrokes(remote)
            for s in remote { unsyncedStrokeIds.remove(s.clientStrokeId) }
            if unsyncedStrokeIds.isEmpty { errorMessage = nil }
        } catch {
            if strokes.isEmpty {
                errorMessage = "Chưa tải được bảng vẽ: \(error.localizedDescription)"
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
        unsyncedStrokeIds.insert(stroke.clientStrokeId)
        mergeStrokes([stroke])
        savedToAlbum = false
        Task {
            do {
                _ = try await env.gateway.submitDrawingStroke(sessionId: sessionId, stroke: stroke)
                unsyncedStrokeIds.remove(stroke.clientStrokeId)
                errorMessage = nil
                await refreshStrokes()
            } catch {
                errorMessage = "Chưa đồng bộ được nét vẽ: \(error.localizedDescription)"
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
        unsyncedStrokeIds.remove(target.clientStrokeId)
        do {
            try await env.gateway.undoDrawingStroke(strokeId: target.id)
            errorMessage = nil
        } catch {
            if let revertIdx = strokes.firstIndex(where: { $0.clientStrokeId == target.clientStrokeId }) {
                strokes[revertIdx].undoneAt = nil
            }
            errorMessage = "Chưa hoàn tác được nét vẽ: \(error.localizedDescription)"
        }
    }

    private func saveDrawingToAlbum() async {
        guard !isSaving, !visibleStrokes.isEmpty, let couple = env.couple, let uid = env.activeUserId else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 900))
        let img = renderer.image { ctx in
            UIColor(red: 1.0, green: 0.988, blue: 0.980, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 900, height: 900))
            for stroke in visibleStrokes {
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
        guard let jpeg = img.jpegData(compressionQuality: 0.88) else {
            errorMessage = "Chưa xuất được ảnh bản vẽ."
            return
        }
        let name = "drawing_\(UUID().uuidString.lowercased()).jpg"
        do {
            _ = try env.mediaStore.writeProtectedData(jpeg, filename: name)
        } catch {
            errorMessage = "Chưa lưu được tệp bản vẽ trên máy: \(error.localizedDescription)"
            return
        }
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
            UsTwoHaptics.success()
        } else {
            savedToAlbum = false
            statusMessage = "Đã lưu bản vẽ trên máy — sẽ đồng bộ lên Album khi có mạng."
        }
    }

    private func colorFromHex(_ hex: String) -> Color {
        let cleaned = hex.replacingOccurrences(of: "#", with: "")
        guard let val = UInt64(cleaned, radix: 16) else { return UsTwoPaperPalette.wine }
        return Color(
            red: Double((val >> 16) & 0xFF) / 255.0,
            green: Double((val >> 8) & 0xFF) / 255.0,
            blue: Double(val & 0xFF) / 255.0
        )
    }
}
