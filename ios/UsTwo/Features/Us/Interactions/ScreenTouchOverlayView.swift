import SwiftUI
import UIKit

/// Full-screen partner interaction takeover overlay (NoteIt / Widgetable / Digital Touch style).
/// Displays when partner sends a screen touch or floating sticky note, with kind-specific animation,
/// tailored haptic rhythm, and 1-tap reply back onto partner's screen.
public struct PartnerScreenTouchOverlay: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let touch: TouchEventItem
    let onDismiss: () -> Void
    let onOpenNoteReply: () -> Void

    @State private var appeared = false
    @State private var pulseCycle = false
    @State private var shakeOffset: CGFloat = 0
    @State private var isSendingReply = false
    @State private var replySentConfirmation: String?

    private var descriptor: ScreenTouchDescriptor {
        ScreenTouchDescriptor.descriptor(for: touch.kind)
    }

    private var isMutualMiss: Bool {
        touch.kind == "miss" && touch.matchedWithId != nil
    }

    private var hasStickyNote: Bool {
        let trimmed = touch.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !trimmed.isEmpty || touch.kind == "note"
    }

    private var accentColor: Color {
        Color(hexString: descriptor.accentHex) ?? UsTwoTheme.accent
    }

    public var body: some View {
        ZStack {
            // Soft blurred dark backdrop
            Color.black.opacity(appeared ? 0.56 : 0.0)
                .ignoresSafeArea()
                .onTapGesture {
                    dismissOverlay()
                }

            // Ambient radial light burst behind card
            Circle()
                .fill(
                    RadialGradient(
                        colors: [accentColor.opacity(0.45), accentColor.opacity(0.0)],
                        center: .center,
                        startRadius: 20,
                        endRadius: 210
                    )
                )
                .frame(width: 420, height: 420)
                .scaleEffect(pulseCycle && !reduceMotion ? 1.15 : 0.92)
                .allowsHitTesting(false)

            // Expanding rings for heartbeat / hug / poke
            if !reduceMotion && !hasStickyNote {
                ForEach(0..<3, id: \.self) { idx in
                    Circle()
                        .stroke(Color.white.opacity(pulseCycle ? 0.04 : 0.34), lineWidth: 2)
                        .frame(width: CGFloat(130 + idx * 54), height: CGFloat(130 + idx * 54))
                        .scaleEffect(pulseCycle ? 1.32 : 0.85)
                        .animation(
                            .easeOut(duration: 1.65)
                                .repeatForever(autoreverses: false)
                                .delay(Double(idx) * 0.32),
                            value: pulseCycle
                        )
                }
                .allowsHitTesting(false)
            }

            // Floating mini hearts/sparkles for kiss, miss, heart
            if !reduceMotion && (touch.kind == "miss" || touch.kind == "kiss" || touch.kind == "heart") {
                FloatingTouchParticlesView(
                    symbol: touch.kind == "kiss" ? "sparkles" : "heart.fill",
                    tint: Color(red: 1.0, green: 0.84, blue: 0.86)
                )
                .allowsHitTesting(false)
            }

            // Main Editorial Takeover Card / NoteIt Paper Card
            VStack(spacing: 16) {
                HStack {
                    HStack(spacing: 8) {
                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 36,
                            accent: accentColor,
                            borderColor: UsTwoTheme.surface,
                            borderWidth: 2
                        )
                        VStack(alignment: .leading, spacing: 1) {
                            Text(env.partnerDisplayLabel)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Text(relativeTimeLabel(touch.createdAt))
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                    Spacer()
                    Button {
                        dismissOverlay()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .frame(width: 30, height: 30)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Đóng")
                }

                if isMutualMiss {
                    Text("Cùng nhớ nhau")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(UsTwoTheme.accent)
                        .clipShape(Capsule())
                }

                // Animated focal emblem
                ZStack {
                    Circle()
                        .fill(accentColor.opacity(0.14))
                        .frame(width: hasStickyNote ? 64 : 92, height: hasStickyNote ? 64 : 92)
                        .scaleEffect(pulseCycle && !reduceMotion ? 1.12 : 0.96)
                    Image(systemName: descriptor.symbolName)
                        .font(.system(size: hasStickyNote ? 28 : 40, weight: .semibold))
                        .foregroundStyle(accentColor)
                        .scaleEffect(pulseCycle && !reduceMotion ? 1.14 : 0.94)
                }
                .animation(
                    reduceMotion ? .none : .easeInOut(duration: 0.72).repeatForever(autoreverses: true),
                    value: pulseCycle
                )

                Text(isMutualMiss
                     ? "Bạn và \(env.partnerDisplayLabel) vừa cùng nhớ nhau!"
                     : "\(env.partnerDisplayLabel) \(descriptor.incomingHeadline)")
                    .font(UsTwoTheme.editorialTitle(hasStickyNote ? 18 : 22))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if let rawNote = touch.note?.trimmingCharacters(in: .whitespacesAndNewlines), !rawNote.isEmpty {
                    VStack(spacing: 6) {
                        Text("“\(rawNote)”")
                            .font(UsTwoTheme.editorialDisplay(23))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 18)
                    .background(Color(red: 0.99, green: 0.96, blue: 0.88))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(accentColor.opacity(0.28), lineWidth: 1)
                    )
                }

                if let replySentConfirmation {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.sage)
                        Text(replySentConfirmation)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.sage)
                    }
                    .transition(.opacity)
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await sendQuickBack() }
                    } label: {
                        HStack(spacing: 6) {
                            if isSendingReply {
                                ProgressView().controlSize(.small).tint(.white)
                            } else {
                                Image(systemName: "heart.fill")
                                    .font(.caption.weight(.bold))
                            }
                            Text(descriptor.replyLabel)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .disabled(isSendingReply)

                    Button {
                        dismissOverlay()
                        onOpenNoteReply()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "note.text.badge.plus")
                                .font(.caption.weight(.semibold))
                            Text("Viết lại")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(UsTwoTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .frame(maxWidth: 342)
            .background(UsTwoTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(accentColor.opacity(0.24), lineWidth: 1.2)
            )
            .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
            .rotationEffect(.degrees(appeared ? 0 : (hasStickyNote ? -2.2 : 0)))
            .scaleEffect(appeared ? 1.0 : 0.86)
            .opacity(appeared ? 1.0 : 0.0)
            .offset(x: shakeOffset)
            .padding(.horizontal, 20)
        }
        .task(id: touch.id) {
            withAnimation(reduceMotion ? .none : .spring(response: 0.42, dampingFraction: 0.78)) {
                appeared = true
            }
            if !reduceMotion {
                pulseCycle = true
            }
            await playHapticPattern(for: touch.kind)
            if touch.kind == "poke" && !reduceMotion {
                await playPokeShake()
            }
            let autoDismissSeconds: Double = hasStickyNote ? 14 : 8
            try? await Task.sleep(for: .seconds(autoDismissSeconds))
            if !Task.isCancelled && replySentConfirmation == nil {
                dismissOverlay()
            }
        }
    }

    private func sendQuickBack() async {
        isSendingReply = true
        defer { isSendingReply = false }
        await env.sendQuickTouch(kind: descriptor.replyKind)
        UsTwoHaptics.success()
        withAnimation(.easeInOut(duration: 0.2)) {
            replySentConfirmation = "Đã gửi lại lên màn hình \(env.partnerDisplayLabel)."
        }
        try? await Task.sleep(for: .milliseconds(900))
        dismissOverlay()
    }

    private func dismissOverlay() {
        withAnimation(.easeOut(duration: 0.2)) {
            appeared = false
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            onDismiss()
        }
    }

    private func playPokeShake() async {
        let offsets: [CGFloat] = [-10, 10, -7, 7, -3, 0]
        for dx in offsets {
            withAnimation(.easeInOut(duration: 0.055)) {
                shakeOffset = dx
            }
            try? await Task.sleep(for: .milliseconds(60))
        }
    }

    private func playHapticPattern(for kind: String) async {
        switch kind {
        case "miss", "heart":
            // Heartbeat rhythm: ba-dum, pause, ba-dum
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            try? await Task.sleep(for: .milliseconds(140))
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            try? await Task.sleep(for: .milliseconds(360))
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            try? await Task.sleep(for: .milliseconds(140))
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        case "poke":
            for _ in 0..<3 {
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                try? await Task.sleep(for: .milliseconds(110))
            }
        case "hug":
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            try? await Task.sleep(for: .milliseconds(220))
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        default:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func relativeTimeLabel(_ date: Date) -> String {
        let secs = Int(max(0, env.clock.now.timeIntervalSince(date)))
        if secs < 45 { return "Vừa gửi" }
        let mins = secs / 60
        if mins < 60 { return "\(mins) phút trước" }
        let hrs = mins / 60
        return "\(hrs) giờ trước"
    }
}

private struct FloatingTouchParticlesView: View {
    let symbol: String
    let tint: Color
    @State private var animate = false

    private let seeds: [(x: CGFloat, delay: Double, size: CGFloat)] = [
        (-110, 0.0, 18),
        (-55, 0.25, 14),
        (0, 0.12, 22),
        (60, 0.35, 16),
        (115, 0.18, 19),
        (-80, 0.55, 15),
        (82, 0.48, 17)
    ]

    var body: some View {
        ZStack {
            ForEach(Array(seeds.enumerated()), id: \.offset) { _, s in
                Image(systemName: symbol)
                    .font(.system(size: s.size, weight: .semibold))
                    .foregroundStyle(tint)
                    .offset(x: s.x, y: animate ? -210 : 140)
                    .opacity(animate ? 0.0 : 0.88)
                    .animation(
                        .easeOut(duration: 2.3)
                            .repeatForever(autoreverses: false)
                            .delay(s.delay),
                        value: animate
                    )
            }
        }
        .onAppear { animate = true }
    }
}

// MARK: - In-Place 2-Tab Composer Sheet (Screen Effects + NoteIt Floating Note)

public struct ScreenTouchComposerSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: Int
    @State private var noteText = ""
    @State private var isSending = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?

    public init(initialTab: Int = 0) {
        _selectedTab = State(initialValue: initialTab)
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        Picker("Chế độ", selection: $selectedTab) {
                            Text("Hiệu ứng màn hình").tag(0)
                            Text("Giấy nhớ nổi").tag(1)
                        }
                        .pickerStyle(.segmented)

                        if let feedbackMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.sage)
                                Text(feedbackMessage)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Spacer()
                            }
                            .padding(11)
                            .background(UsTwoTheme.sage.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }

                        if selectedTab == 0 {
                            effectsGridSection
                        } else {
                            floatingNoteSection
                        }

                        // Compact link to live simultaneous touch
                        Button {
                            dismiss()
                            env.navigateToUs(.quickInteractions)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "hand.tap.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(UsTwoTheme.accent)
                                    .frame(width: 34, height: 34)
                                    .background(UsTwoTheme.accentSoft)
                                    .clipShape(Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Chạm đồng thời")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    Text("Hai bạn giữ tay cùng lúc để cảm nhận nhịp chạm")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            .usTwoCard(cornerRadius: 16, padding: 14)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Gửi lên màn hình")
            .navigationBarTitleDisplayMode(.inline)
            .usTwoKeyboardDismissToolbar(label: "Xong")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }

    private var effectsGridSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Chạm 1 lần để bật hiệu ứng kèm rung trên màn hình của \(env.partnerDisplayLabel) và cập nhật Widget.")
                .font(.caption)
                .foregroundStyle(UsTwoTheme.textSecondary)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: 10
            ) {
                ForEach(ScreenTouchDescriptor.composerEffects) { item in
                    let tint = Color(hexString: item.accentHex) ?? UsTwoTheme.accent
                    Button {
                        Task { await sendEffect(item) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.symbolName)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(tint)
                                .frame(width: 40, height: 40)
                                .background(tint.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .lineLimit(1)
                                Text(item.widgetTitle)
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(UsTwoTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(UsTwoTheme.divider, lineWidth: 1)
                        )
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .disabled(isSending)
                }
            }
        }
    }

    private var floatingNoteSection: some View {
        let trimmed = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 12) {
            // Live NoteIt Sticky Card Preview
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "note.text")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                    Text("Giấy nhớ nổi trên màn hình \(env.partnerDisplayLabel)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Spacer()
                    Text("\(noteText.count)/80")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(noteText.count > 80 ? UsTwoTheme.statusDanger : UsTwoTheme.textSecondary)
                }

                Text(trimmed.isEmpty ? "Nhập lời nhắn ngắn sẽ bật nổi lên màn hình và Widget..." : "“\(trimmed)”")
                    .font(UsTwoTheme.editorialDisplay(21))
                    .foregroundStyle(trimmed.isEmpty ? UsTwoTheme.textSecondary.opacity(0.7) : UsTwoTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .padding(.vertical, 6)
            }
            .padding(16)
            .background(Color(red: 0.99, green: 0.96, blue: 0.89))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(UsTwoTheme.accent.opacity(0.24), lineWidth: 1)
            )

            TextField("Viết lời nhắn ngắn tối đa 80 ký tự", text: $noteText, axis: .vertical)
                .lineLimit(2...3)
                .font(.body)
                .padding(12)
                .background(UsTwoTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                .onChange(of: noteText) { _, newValue in
                    if newValue.count > 80 {
                        noteText = String(newValue.prefix(80))
                    }
                }

            // Quick preset chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(ScreenTouchDescriptor.quickNotePresets, id: \.self) { preset in
                        Button {
                            UsTwoHaptics.light()
                            noteText = preset
                        } label: {
                            Text(preset)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(UsTwoTheme.surfaceElevated)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            UsTwoPrimaryButton("Dán lên màn hình \(env.partnerDisplayLabel)", systemImage: "paperplane.fill", isLoading: isSending) {
                Task { await sendFloatingNote() }
            }
            .disabled(trimmed.isEmpty || isSending)
        }
    }

    private func sendEffect(_ item: ScreenTouchDescriptor) async {
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        let ok = await env.sendQuickTouchAndReport(kind: item.kind, note: nil)
        if ok {
            UsTwoHaptics.success()
            feedbackMessage = "Đã gửi \"\(item.title)\" lên màn hình \(env.partnerDisplayLabel)."
        } else {
            errorMessage = "Chưa gửi được lúc này, thử lại sau ít giây."
        }
    }

    private func sendFloatingNote() async {
        let trimmed = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        let ok = await env.sendQuickTouchAndReport(kind: "note", note: trimmed)
        if ok {
            UsTwoHaptics.success()
            noteText = ""
            feedbackMessage = "Đã dán giấy nhớ lên màn hình và Widget của \(env.partnerDisplayLabel)."
            try? await Task.sleep(for: .milliseconds(850))
            dismiss()
        } else {
            errorMessage = "Chưa gửi được giấy nhớ lúc này."
        }
    }
}

private extension Color {
    init?(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
