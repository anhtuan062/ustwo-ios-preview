import SwiftUI

/// T06 (V1.1): Quick touches (with rate-limit & 30s mutual Miss match), Simultaneous Touch screen,
/// two-way makeup note, and goodnight/goodmorning scheduled nudges.
public struct QuickInteractionsView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isHoldingTouch = false
    @State private var partnerTouchActive = false
    @State private var touchOverlapMatched = false
    @State private var makeupNote = ""
    @State private var goodnightEnabled = false
    @State private var goodnightTime = Calendar.current.date(bySettingHour: 22, minute: 30, second: 0, of: Date()) ?? Date()
    @State private var goodmorningEnabled = false
    @State private var goodmorningTime = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var feedbackText: String?

    private let actions: [(kind: String, label: String, icon: String)] = [
        ("miss", "Nhớ", "heart.fill"),
        ("hug", "Ôm", "figure.2.arms.open"),
        ("kiss", "Hôn", "mouth.fill"),
        ("heart", "Thả tim", "heart.circle.fill"),
        ("poke", "Chọc", "hand.point.up.left.fill"),
        ("pat", "Xoa đầu", "hand.raised.fill"),
        ("makeup", "Làm hòa", "leaf.fill"),
        ("date_invite", "Đi chơi nhé", "sparkles")
    ]

    public var body: some View {
        ScrollView {
            VStack(spacing: UsTwoTheme.spacingMD) {
                // Daily Miss Counter
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Nỗi nhớ hôm nay").font(.headline)
                        Text("Nếu cả hai cùng bấm Nhớ trong vòng 30 giây (theo giờ máy chủ), sự kiện \"Cùng nhớ nhau\" sẽ xuất hiện.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                    Spacer()
                    Text("\(env.todayMissCount)")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(UsTwoTheme.accent)
                }
                .usTwoCard()

                // Quick Touch Grid
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(actions, id: \.kind) { act in
                        Button {
                            Task {
                                await env.sendQuickTouch(kind: act.kind)
                                feedbackText = "Đã gửi \"\(act.label)\""
                            }
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: act.icon).font(.title3)
                                Text(act.label).font(.caption2.weight(.medium)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(UsTwoTheme.surface)
                            .foregroundStyle(UsTwoTheme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                            .overlay(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM).stroke(UsTwoTheme.divider))
                        }
                    }
                }

                if let feedbackText {
                    Text(feedbackText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                }

                // Simultaneous Touch Pad (tracks hold start, release, timeout, overlap)
                VStack(spacing: 12) {
                    Text("Chạm tay đồng thời")
                        .font(.headline)
                    Text("Giữ nút bên dưới khi cả hai cùng mở màn hình. Hiệu ứng chỉ kích hoạt khi hai khoảng nhấn giao nhau.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .multilineTextAlignment(.center)

                    ZStack {
                        Circle()
                            .fill(touchOverlapMatched ? UsTwoTheme.accent : (isHoldingTouch ? UsTwoTheme.accentSoft : UsTwoTheme.surfaceElevated))
                            .frame(width: 132, height: 132)
                            .scaleEffect(isHoldingTouch && !reduceMotion ? 1.08 : 1.0)
                            .animation(.easeInOut(duration: 0.2), value: isHoldingTouch)
                        VStack(spacing: 4) {
                            Image(systemName: touchOverlapMatched ? "heart.fill" : "hand.tap.fill")
                                .font(.title)
                            Text(isHoldingTouch ? "Đang giữ..." : "Giữ để chạm")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(touchOverlapMatched ? .white : UsTwoTheme.accent)
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in
                                if !isHoldingTouch {
                                    isHoldingTouch = true
                                    env.voiceHaptic.triggerSoftHaptic()
                                    if partnerTouchActive { touchOverlapMatched = true }
                                }
                            }
                            .onEnded { _ in
                                isHoldingTouch = false
                                touchOverlapMatched = false
                            }
                    )
                    // Accessible alternative to long-press gesture
                    Button("Chạm nhanh (thay thế giữ tay)") {
                        Task {
                            isHoldingTouch = true
                            env.voiceHaptic.triggerSoftHaptic()
                            try? await Task.sleep(for: .seconds(2))
                            isHoldingTouch = false
                        }
                    }
                    .font(.caption)
                    .frame(minHeight: UsTwoTheme.minTouchSize)
                }
                .frame(maxWidth: .infinity)
                .usTwoCard()

                // Two-way Makeup / Encouragement Note
                VStack(alignment: .leading, spacing: 10) {
                    Text("Lời nhắn làm hòa & động viên").font(.headline)
                    TextField("Viết lời nhắn nhẹ nhàng (không ép trả lời)...", text: $makeupNote)
                        .padding(10)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    HStack {
                        Button("Gửi làm hòa") {
                            Task {
                                await env.sendQuickTouch(kind: "makeup", note: makeupNote)
                                makeupNote = ""
                                feedbackText = "Đã gửi lời làm hòa"
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(UsTwoTheme.accent)

                        Button("Gửi động viên") {
                            Task {
                                await env.sendQuickTouch(kind: "cheer", note: makeupNote)
                                makeupNote = ""
                                feedbackText = "Đã gửi lời động viên"
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .usTwoCard()

                // Goodnight / Goodmorning reminders
                VStack(alignment: .leading, spacing: 12) {
                    Text("Hẹn giờ chúc ngủ ngon & chào buổi sáng").font(.headline)
                    Toggle("Nhắc chúc ngủ ngon", isOn: $goodnightEnabled)
                    if goodnightEnabled {
                        DatePicker("Giờ chúc ngủ ngon", selection: $goodnightTime, displayedComponents: .hourAndMinute)
                    }
                    Toggle("Nhắc chào buổi sáng", isOn: $goodmorningEnabled)
                    if goodmorningEnabled {
                        DatePicker("Giờ chào buổi sáng", selection: $goodmorningTime, displayedComponents: .hourAndMinute)
                    }
                }
                .usTwoCard()
            }
            .padding(16)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Tương tác nhanh")
    }
}
