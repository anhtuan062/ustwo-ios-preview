import SwiftUI

/// U37 / U38 / B07 — Tương tác nhanh & Chạm đồng thời
/// - Real two-role simultaneous touch presence synced via gateway.syncSimultaneousTouch (handles hold, release, timeout, offline).
/// - Accessible short-tap alternative for users who cannot long-press.
/// - Clean flat editorial touch buttons & makeup/encouragement notes.
public struct QuickInteractionsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isHoldingTouch = false
    @State private var partnerTouchActive = false
    @State private var touchOverlapMatched = false
    @State private var touchSyncTask: Task<Void, Never>?
    @State private var touchStatusHint: String?

    @State private var makeupNote = ""
    @State private var feedbackText: String?

    private let actions: [(kind: String, label: String, icon: String)] = [
        ("miss", "Nhớ", "heart"),
        ("hug", "Ôm", "figure.2.arms.open"),
        ("kiss", "Hôn", "sparkles"),
        ("heart", "Thả tim", "heart.circle"),
        ("poke", "Chọc", "hand.point.up.left"),
        ("pat", "Xoa đầu", "hand.raised"),
        ("makeup", "Làm hòa", "leaf"),
        ("date_invite", "Đi chơi", "calendar")
    ]

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    // Simultaneous Touch Pad (U38 / B07)
                    VStack(spacing: 14) {
                        Text("Chạm đồng thời")
                            .font(UsTwoTheme.editorialTitle(22))
                            .foregroundStyle(UsTwoTheme.textPrimary)

                        Text(touchStateSubtitle)
                            .font(.subheadline)
                            .foregroundStyle(touchOverlapMatched ? UsTwoTheme.accent : UsTwoTheme.textSecondary)
                            .multilineTextAlignment(.center)

                        ZStack {
                            Circle()
                                .fill(touchCircleFill)
                                .frame(width: 140, height: 140)
                                .overlay(
                                    Circle()
                                        .stroke(touchOverlapMatched ? UsTwoTheme.accent : UsTwoTheme.divider, lineWidth: 1.5)
                                )
                                .scaleEffect(isHoldingTouch && !reduceMotion ? 1.05 : 1.0)
                                .animation(reduceMotion ? .none : UsTwoTheme.quickAnimation, value: isHoldingTouch)

                            VStack(spacing: 6) {
                                Image(systemName: touchOverlapMatched ? "heart.fill" : "hand.tap")
                                    .font(.title2)
                                Text(touchCircleLabel)
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(touchOverlapMatched ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { _ in
                                    if !isHoldingTouch {
                                        startHoldingTouch()
                                    }
                                }
                                .onEnded { _ in
                                    stopHoldingTouch()
                                }
                        )
                        .accessibilityLabel("Vùng chạm đồng thời")
                        .accessibilityValue(touchStateSubtitle)

                        Button("Chạm nhanh 3 giây (thay thế giữ tay)") {
                            triggerAccessibleShortHold()
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(UsTwoTheme.accent)
                        .frame(minHeight: UsTwoTheme.minTouchSize)

                        if let touchStatusHint {
                            Text(touchStatusHint)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .usTwoCard(cornerRadius: 16, padding: 20)

                    // Daily Miss Counter + Quick Signals (U37)
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Nỗi nhớ hôm nay")
                                    .font(UsTwoTheme.editorialTitle(20))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Text("Cùng bấm Nhớ trong 30 giây sẽ khớp \"Cùng nhớ nhau\".")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            Spacer()
                            Text("\(env.todayMissCount)")
                                .font(UsTwoTheme.editorialDisplay(30))
                                .monospacedDigit()
                                .foregroundStyle(UsTwoTheme.accent)
                        }

                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                            spacing: 8
                        ) {
                            ForEach(actions, id: \.kind) { act in
                                Button {
                                    Task {
                                        await env.sendQuickTouch(kind: act.kind)
                                        feedbackText = "Đã gửi \"\(act.label)\" cho \(env.partnerDisplayLabel)."
                                    }
                                } label: {
                                    VStack(spacing: 6) {
                                        Image(systemName: act.icon)
                                            .font(.subheadline)
                                        Text(act.label)
                                            .font(.caption2.weight(.medium))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: 58)
                                    .background(UsTwoTheme.surfaceElevated)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(UsTwoTactileButtonStyle())
                            }
                        }

                        if let feedbackText {
                            Text(feedbackText)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.sage)
                        }
                    }
                    .usTwoCard(cornerRadius: 16)

                    // Makeup, Encouragement & Short Warm Note (kind: makeup / cheer / note — V6 Section 7.1)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Lời nhắn ngắn, làm hòa & động viên")
                            .font(UsTwoTheme.editorialTitle(20))
                            .foregroundStyle(UsTwoTheme.textPrimary)

                        TextField("Viết lời nhắn ngắn (tối đa 200 ký tự)...", text: $makeupNote)
                            .font(.body)
                            .padding(.vertical, 6)
                        Divider().overlay(UsTwoTheme.divider)

                        HStack(spacing: 8) {
                            Button("Lời nhắn") {
                                Task { await sendNoteTouch(kind: "note", successLabel: "Đã gửi lời nhắn ngắn.") }
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.onAccent)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoTheme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .disabled(makeupNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            Button("Làm hòa") {
                                Task { await sendNoteTouch(kind: "makeup", successLabel: "Đã gửi lời làm hòa.") }
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                            Button("Động viên") {
                                Task { await sendNoteTouch(kind: "cheer", successLabel: "Đã gửi lời động viên.") }
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .usTwoCard(cornerRadius: 16)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Chạm đồng thời")
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Xong")
        .onDisappear {
            stopHoldingTouch()
        }
        .task {
            await pollPartnerTouchOnce()
        }
    }

    private var touchCircleFill: Color {
        if touchOverlapMatched { return UsTwoTheme.accent }
        if isHoldingTouch { return UsTwoTheme.accentSoft }
        return UsTwoTheme.surfaceElevated
    }

    private var touchCircleLabel: String {
        if touchOverlapMatched { return "Đã chạm nhau" }
        if isHoldingTouch { return "Đang giữ..." }
        return "Giữ để chạm"
    }

    private var touchStateSubtitle: String {
        if !env.syncEngine.isOnline {
            return "Đang ngoại tuyến — cần có mạng để chạm đồng thời."
        }
        if touchOverlapMatched {
            return "Bạn và \(env.partnerDisplayLabel) đang chạm nhau!"
        }
        if isHoldingTouch {
            return "Đang chờ \(env.partnerDisplayLabel) cùng chạm..."
        }
        if partnerTouchActive {
            return "\(env.partnerDisplayLabel) đang giữ tay — chạm ngay để khớp!"
        }
        return "Giữ tay khi cả hai cùng mở màn hình này."
    }

    private func startHoldingTouch() {
        isHoldingTouch = true
        touchStatusHint = nil
        env.voiceHaptic.triggerSoftHaptic()
        touchSyncTask?.cancel()
        touchSyncTask = Task {
            guard let cid = env.couple?.id else { return }
            // Sync immediately, then poll every 1s for up to 15s (auto-timeout safety)
            for _ in 0..<15 {
                if Task.isCancelled || !isHoldingTouch { break }
                do {
                    let presence = try await env.gateway.syncSimultaneousTouch(coupleId: cid, holding: true)
                    partnerTouchActive = presence.partnerHolding
                    let newlyMatched = presence.matched && !touchOverlapMatched
                    touchOverlapMatched = presence.matched
                    if newlyMatched { UsTwoHaptics.success() }
                } catch {
                    touchStatusHint = "Không đồng bộ được trạng thái chạm."
                }
                try? await Task.sleep(for: .seconds(1))
            }
            if isHoldingTouch && !Task.isCancelled {
                stopHoldingTouch()
                touchStatusHint = "Đã hết thời gian giữ 15 giây."
            }
        }
    }

    private func stopHoldingTouch() {
        let wasHolding = isHoldingTouch
        isHoldingTouch = false
        touchOverlapMatched = false
        touchSyncTask?.cancel()
        touchSyncTask = nil
        if wasHolding, let cid = env.couple?.id {
            Task {
                _ = try? await env.gateway.syncSimultaneousTouch(coupleId: cid, holding: false)
            }
        }
    }

    private func triggerAccessibleShortHold() {
        startHoldingTouch()
        Task {
            try? await Task.sleep(for: .seconds(3))
            if isHoldingTouch {
                stopHoldingTouch()
            }
        }
    }

    private func pollPartnerTouchOnce() async {
        guard let cid = env.couple?.id else { return }
        if let res = try? await env.gateway.syncSimultaneousTouch(coupleId: cid, holding: false) {
            partnerTouchActive = res.partnerHolding
        }
    }

    private func sendNoteTouch(kind: String, successLabel: String) async {
        guard let cid = env.couple?.id else { return }
        let trimmed = makeupNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == "note" && trimmed.isEmpty {
            feedbackText = "Vui lòng nhập lời nhắn trước khi gửi."
            return
        }
        if trimmed.count > 200 {
            feedbackText = "Lời nhắn tối đa 200 ký tự (hiện tại \(trimmed.count) ký tự)."
            return
        }
        do {
            _ = try await env.gateway.sendTouch(
                coupleId: cid,
                clientEventId: "touch-\(UUID().uuidString.lowercased())",
                kind: kind,
                note: trimmed.isEmpty ? nil : trimmed
            )
            env.voiceHaptic.triggerSoftHaptic()
            makeupNote = ""
            feedbackText = successLabel
        } catch {
            // Preserve draft on error!
            feedbackText = "Chưa gửi được: \(error.localizedDescription)"
        }
    }
}
