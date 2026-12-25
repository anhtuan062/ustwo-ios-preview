import SwiftUI

/// Tab 1: Trang chủ
/// - Header: 2 small avatars, nicknames, love day count (if set).
/// - Main horizontal pager (~half screen): Latest Moment (default), Mini Map, Memory, Shared Room (when enabled).
/// - Tap photo to reply directly to that moment.
/// - Status line + 3 quick actions (Nhớ, Ôm, Hôn) + "Thêm".
/// - Per-user Home card visibility & order customization (affects ONLY current viewer).
public struct HomeTabView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var selectedCardIndex = 0
    @State private var showCustomizeSheet = false
    @State private var showStatusSheet = false
    @State private var showMoreTouches = false

    private var visibleCards: [String] {
        let base = env.viewerOverrides.homeCardOrder.isEmpty ? ["moment", "mini_map", "memory", "room"] : env.viewerOverrides.homeCardOrder
        return base.filter { card in
            if env.viewerOverrides.hiddenHomeCards.contains(card) { return false }
            if card == "room" && env.viewerOverrides.hideV2World { return false }
            return true
        }
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: UsTwoTheme.spacingMD) {
                    if !env.syncEngine.isOnline {
                        OfflineStatusBanner(
                            lastSyncedAt: env.syncEngine.lastSyncedAt,
                            pendingCount: env.syncEngine.pendingOutboxCount
                        ) {
                            Task { await env.syncEngine.flushAllPending(); await env.refreshDelta() }
                        }
                    }

                    if let banner = env.mutualMissBanner {
                        HStack {
                            Image(systemName: "sparkles")
                            Text(banner).font(.subheadline.weight(.semibold))
                            Spacer()
                            Button { env.mutualMissBanner = nil } label: {
                                Image(systemName: "xmark.circle.fill")
                            }
                        }
                        .padding(12)
                        .background(UsTwoTheme.accentSoft)
                        .foregroundStyle(UsTwoTheme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                    }

                    // Header: 2 avatars, nicknames, love days
                    headerBar

                    // Main horizontal pager (~half screen height)
                    TabView(selection: $selectedCardIndex) {
                        ForEach(Array(visibleCards.enumerated()), id: \.offset) { idx, card in
                            cardView(for: card)
                                .tag(idx)
                                .padding(.horizontal, 2)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .automatic))
                    .frame(height: 360)

                    // Status strip (partner & self quick edit)
                    statusStrip

                    // 3 primary quick actions (Nhớ, Ôm, Hôn) + "Thêm"
                    quickActionRow
                }
                .padding(.horizontal, UsTwoTheme.spacingMD)
                .padding(.bottom, UsTwoTheme.spacingLG)
            }
            .background(UsTwoTheme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showCustomizeSheet = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .accessibilityLabel("Tùy chỉnh Trang chủ")
                    }
                    .frame(minWidth: UsTwoTheme.minTouchSize, minHeight: UsTwoTheme.minTouchSize)
                }
            }
            .refreshable {
                await env.refreshDelta()
            }
            .sheet(isPresented: $showCustomizeSheet) {
                HomeCustomizeSheet()
            }
            .sheet(isPresented: $showStatusSheet) {
                StatusComposerSheet()
            }
            .confirmationDialog("Thêm tương tác", isPresented: $showMoreTouches) {
                Button("Thả tim") { Task { await env.sendQuickTouch(kind: "heart") } }
                Button("Chọc nhẹ") { Task { await env.sendQuickTouch(kind: "poke") } }
                Button("Xoa đầu") { Task { await env.sendQuickTouch(kind: "pat") } }
                Button("Làm hòa") { Task { await env.sendQuickTouch(kind: "makeup") } }
                Button("Rủ đi chơi") { Task { await env.sendQuickTouch(kind: "date_invite") } }
                Button("Hủy", role: .cancel) {}
            }
        }
    }

    private var headerBar: some View {
        let partnerLabel = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
        let selfLabel = env.couple?.selfDisplayName ?? "Bạn"
        let days = env.couple?.startDate.flatMap {
            CoupleCalendarMath.loveDayCount(startDate: $0, now: env.clock.now, timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh")
        }

        return HStack(spacing: 12) {
            HStack(spacing: -10) {
                AvatarBadgeView(initials: String(selfLabel.prefix(1)), size: 38, accent: UsTwoTheme.accent)
                AvatarBadgeView(initials: String(partnerLabel.prefix(1)), size: 38, accent: .orange)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(selfLabel) & \(partnerLabel)")
                    .font(.headline)
                    .lineLimit(1)
                if let days {
                    Text("Ngày thứ \(days) bên nhau")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                } else {
                    Text(env.couple?.relationshipName ?? "Hai đứa mình")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            Spacer()
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func cardView(for card: String) -> some View {
        switch card {
        case "moment":
            latestMomentCard
        case "mini_map":
            miniMapCard
        case "memory":
            memoryHighlightCard
        case "room":
            sharedRoomPreviewCard
        default:
            latestMomentCard
        }
    }

    private var latestMomentCard: some View {
        let moment = env.focusedMomentId.flatMap { id in env.moments.first(where: { $0.id == id }) } ?? env.moments.first

        return Group {
            if let moment {
                VStack(alignment: .leading, spacing: 10) {
                    ZStack(alignment: .bottomLeading) {
                        RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD, style: .continuous)
                            .fill(UsTwoTheme.surfaceElevated)
                            .overlay {
                                if let data = moment.localThumbnailData, let img = UIImage(data: data) {
                                    Image(uiImage: img).resizable().scaledToFill()
                                } else {
                                    VStack(spacing: 8) {
                                        Image(systemName: "photo.fill")
                                            .font(.system(size: 40))
                                            .foregroundStyle(UsTwoTheme.accent)
                                        Text(moment.caption ?? "Khoảnh khắc mới nhất")
                                            .font(.headline)
                                            .multilineTextAlignment(.center)
                                            .padding(.horizontal)
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerMD, style: .continuous))

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                if let caption = moment.caption, !caption.isEmpty {
                                    Text(caption).font(.subheadline.weight(.semibold))
                                }
                                Text(moment.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Label("Chạm để trả lời", systemImage: "arrowshape.turn.up.left.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(.ultraThinMaterial)
                                .clipShape(Capsule())
                        }
                        .padding(12)
                        .background(.ultraThinMaterial.opacity(0.85))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        env.replyToMoment(moment)
                    }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Khoảnh khắc mới nhất. Chạm để trả lời trong trò chuyện.")
                }
            } else {
                UsTwoEmptyStateView(
                    icon: "camera.aperture",
                    title: "Gửi ảnh đầu tiên",
                    subtitle: "Chụp một khoảnh khắc nhỏ trong ngày để hiện ngay tại đây.",
                    actionTitle: "Mở máy ảnh"
                ) {
                    env.selectedTab = .capture
                }
                .frame(maxHeight: .infinity)
                .usTwoCard()
            }
        }
    }

    private var miniMapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Vị trí thu nhỏ", systemImage: "location.circle.fill")
                    .font(.headline)
                    .foregroundStyle(UsTwoTheme.accent)
                Spacer()
                Button("Mở bản đồ") { env.selectedTab = .map }
                    .font(.subheadline.weight(.semibold))
            }
            if let loc = env.locationService.partnerLocation, loc.shared, loc.hasFix {
                Text(loc.placeLabel ?? "Đã chia sẻ vị trí (\(loc.precisionLevel?.titleVi ?? "Gần đúng"))")
                    .font(.title3.weight(.semibold))
                if let measured = loc.measuredAt {
                    Text("Vị trí gần nhất lúc \(measured.formatted(date: .omitted, time: .shortened))")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            } else {
                Text("Chưa chia sẻ vị trí")
                    .font(.title3.weight(.semibold))
                Text("Mỗi người tự chủ động bật hoặc dừng bất kỳ lúc nào trong tab Bản đồ.")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .usTwoCard()
    }

    private var memoryHighlightCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Kỷ niệm & Cột mốc", systemImage: "sparkles.rectangle.stack.fill")
                .font(.headline)
                .foregroundStyle(UsTwoTheme.accent)
            if let start = env.couple?.startDate,
               let days = CoupleCalendarMath.loveDayCount(startDate: start, now: env.clock.now, timeZoneIdentifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh"),
               let next = CoupleCalendarMath.nextMilestone(currentDays: days) {
                Text("Còn \(next.daysRemaining) ngày đến mốc \(next.targetDays) ngày")
                    .font(.title3.weight(.semibold))
            } else {
                Text("Nhập ngày bắt đầu trong Hai đứa để tự động đếm mốc 100, 365, 1.000 ngày.")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            Spacer()
            Button("Xem nhật ký & album") { env.selectedTab = .us }
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .usTwoCard()
    }

    private var sharedRoomPreviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Căn phòng chung", systemImage: "sofa.fill")
                .font(.headline)
                .foregroundStyle(UsTwoTheme.accent)
            Text("Trang trí phòng, chăm thú cưng và tưới cây tình yêu cùng nhau.")
                .font(.subheadline)
                .foregroundStyle(UsTwoTheme.textSecondary)
            Spacer()
            Button("Vào phòng chung") { env.selectedTab = .us }
                .buttonStyle(.borderedProminent)
                .tint(UsTwoTheme.accent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .usTwoCard()
    }

    private var statusStrip: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                let partnerName = env.viewerOverrides.partnerNickname ?? env.couple?.partnerDisplayName ?? "Người ấy"
                Text(partnerName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                if let ps = env.partnerStatus {
                    HStack(spacing: 6) {
                        if let emoji = ps.moodEmoji { Text(emoji) }
                        Text(ps.customText?.isEmpty == false ? ps.customText! : ps.preset.labelVi)
                            .font(.subheadline.weight(.medium))
                        if let bat = ps.batteryLevel {
                            Text("• \(bat)%")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                } else {
                    Text("Chưa cập nhật trạng thái")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            Spacer()
            Button {
                showStatusSheet = true
            } label: {
                Label(env.ownStatus?.preset.labelVi ?? "Đặt trạng thái", systemImage: "face.smiling")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(UsTwoTheme.surfaceElevated)
                    .clipShape(Capsule())
            }
            .frame(minHeight: UsTwoTheme.minTouchSize)
        }
        .usTwoCard()
    }

    private var quickActionRow: some View {
        HStack(spacing: 10) {
            quickButton(title: "Nhớ", icon: "heart.fill", badge: env.todayMissCount > 0 ? "\(env.todayMissCount)" : nil) {
                Task { await env.sendQuickTouch(kind: "miss") }
            }
            quickButton(title: "Ôm", icon: "figure.2.arms.open") {
                Task { await env.sendQuickTouch(kind: "hug") }
            }
            quickButton(title: "Hôn", icon: "mouth.fill") {
                Task { await env.sendQuickTouch(kind: "kiss") }
            }
            Button {
                showMoreTouches = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "ellipsis.circle.fill").font(.title3)
                    Text("Thêm").font(.caption.weight(.medium))
                }
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(UsTwoTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
                .overlay(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM).stroke(UsTwoTheme.divider))
            }
        }
    }

    private func quickButton(title: String, icon: String, badge: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: icon).font(.title3)
                    if let badge {
                        Text(badge).font(.caption2.bold())
                    }
                }
                Text(title).font(.caption.weight(.semibold))
            }
            .foregroundStyle(UsTwoTheme.accent)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(UsTwoTheme.accentSoft)
            .clipShape(RoundedRectangle(cornerRadius: UsTwoTheme.cornerSM))
        }
    }
}

private struct StatusComposerSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var preset: StatusPreset = .free
    @State private var customText = ""
    @State private var moodEmoji = "😊"
    @State private var expiresHours = 2

    var body: some View {
        NavigationStack {
            Form {
                Section("Trạng thái nhanh") {
                    Picker("Chọn trạng thái", selection: $preset) {
                        ForEach(StatusPreset.allCases) { p in
                            Label(p.labelVi, systemImage: p.symbolName).tag(p)
                        }
                    }
                    TextField("Lời nhắn ngắn (tùy chọn)", text: $customText)
                    TextField("Biểu tượng cảm xúc", text: $moodEmoji)
                }
                Section("Thời hạn hiển thị") {
                    Picker("Tự ẩn sau", selection: $expiresHours) {
                        Text("1 giờ").tag(1)
                        Text("2 giờ (mặc định)").tag(2)
                        Text("4 giờ").tag(4)
                        Text("8 giờ").tag(8)
                    }
                }
            }
            .navigationTitle("Trạng thái của bạn")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        Task {
                            guard let coupleId = env.couple?.id else { return }
                            let dto = PartnerStatusDTO(
                                preset: preset,
                                customText: customText.isEmpty ? nil : customText,
                                moodEmoji: moodEmoji.isEmpty ? nil : moodEmoji,
                                expiresAt: env.clock.now.addingTimeInterval(Double(expiresHours * 3600)),
                                batteryLevel: env.sharingSettings.shareBattery ? Int(max(0, UIDevice.current.batteryLevel * 100)) : nil,
                                isCharging: env.sharingSettings.shareCharging ? (UIDevice.current.batteryState == .charging) : nil,
                                batteryMeasuredAt: env.sharingSettings.shareBattery ? env.clock.now : nil,
                                activityLabel: nil,
                                lastActiveAt: env.sharingSettings.shareLastActive ? env.clock.now : nil,
                                updatedAt: env.clock.now
                            )
                            env.ownStatus = dto
                            try? await env.gateway.updateOwnStatus(coupleId: coupleId, status: dto)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

private struct HomeCustomizeSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @State private var order: [String] = []
    @State private var hidden: Set<String> = []

    private let labels: [String: String] = [
        "moment": "Ảnh khoảnh khắc mới nhất",
        "mini_map": "Bản đồ thu nhỏ",
        "memory": "Kỷ niệm & Cột mốc",
        "room": "Căn phòng chung (V2.0)"
    ]

    var body: some View {
        NavigationStack {
            List {
                Section(footer: Text("Thay đổi này chỉ áp dụng trên máy của bạn, không ảnh hưởng Trang chủ của người ấy.")) {
                    ForEach(order, id: \.self) { card in
                        Toggle(labels[card] ?? card, isOn: Binding(
                            get: { !hidden.contains(card) },
                            set: { show in
                                if show { hidden.remove(card) } else { hidden.insert(card) }
                            }
                        ))
                    }
                    .onMove { src, dst in order.move(fromOffsets: src, toOffset: dst) }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Tùy chỉnh Trang chủ")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        env.viewerOverrides.homeCardOrder = order
                        env.viewerOverrides.hiddenHomeCards = Array(hidden)
                        if let cid = env.couple?.id {
                            Task { try? await env.gateway.saveViewerOverrides(coupleId: cid, overrides: env.viewerOverrides) }
                        }
                        dismiss()
                    }
                }
            }
            .onAppear {
                order = env.viewerOverrides.homeCardOrder
                hidden = Set(env.viewerOverrides.hiddenHomeCards)
            }
        }
    }
}
