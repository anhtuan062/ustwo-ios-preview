import PhotosUI
import SwiftUI
import UIKit

/// Hồ sơ — Giao diện gọn nhẹ, tập trung vào ảnh bìa, ảnh đại diện và ngày sinh hai bạn.
/// Phần thông tin hai đứa (tên hiển thị, ngày bắt đầu, nhãn bộ đếm) hiển thị tóm tắt
/// kèm lối tắt về trang Hôm nay để chỉnh sửa tại một nơi duy nhất.
public struct ProfileHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var isUploadingMedia = false
    @State private var isSavingBirthday = false

    // Self birthday state (syncs directly into Lịch chung)
    @State private var hasSelfBirthday = false
    @State private var selfBirthday = Calendar.current.date(byAdding: .year, value: -22, to: Date()) ?? Date()

    @State private var statusBanner: String?
    @State private var errorBanner: String?

    private var coupleDisplayName: String {
        let raw = env.couple?.relationshipName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)" : raw
    }

    private var coupleLoveDays: Int? {
        guard let start = env.couple?.startDate else { return nil }
        let tz = env.couple?.timezone ?? "Asia/Ho_Chi_Minh"
        return CoupleCalendarMath.loveDayCount(startDate: start, now: env.clock.now, timeZoneIdentifier: tz)
    }

    private var coupleCounterLabel: String {
        CoupleCalendarMath.normalizedCounterLabel(env.couple?.dayCounterLabel)
    }

    private var isBirthdayDirty: Bool {
        let existing = env.couple?.selfBirthday
        if hasSelfBirthday != (existing != nil) { return true }
        guard hasSelfBirthday, let existing else { return false }
        return !Calendar.current.isDate(selfBirthday, inSameDayAs: existing)
    }

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    if let errorBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                            Text(errorBanner)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 6)
                            Button("Đóng") { self.errorBanner = nil }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                        .padding(12)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(UsTwoTheme.statusDanger.opacity(0.3), lineWidth: 1)
                        }
                    }

                    if let statusBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.sage)
                            Text(statusBanner)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(UsTwoPaperPalette.ink)
                            Spacer()
                        }
                        .padding(12)
                        .background(UsTwoTheme.sage.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    profileHeroCard
                    birthdayCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .refreshable {
                await env.refreshCoupleSummary()
                syncFromCouple()
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Hồ sơ")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(UsTwoPaperPalette.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .preferredColorScheme(.light)
        .onChange(of: avatarPickerItem) { _, item in
            guard let item else { return }
            Task { await handlePickedAvatar(item) }
        }
        .onChange(of: coverPickerItem) { _, item in
            guard let item else { return }
            Task { await handlePickedCover(item) }
        }
        .onAppear { syncFromCouple() }
    }

    // MARK: - 1. Editorial Hero & Summary Card (Unobstructed Cover Photo)

    private var profileHeroCard: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                GeometryReader { geo in
                    Group {
                        if let coverData = env.resolvedCoupleCoverData, let uiImg = UIImage(data: coverData) {
                            Image(uiImage: uiImg)
                                .resizable()
                                .scaledToFill()
                        } else {
                            LinearGradient(
                                colors: [
                                    Color(red: 0.96, green: 0.92, blue: 0.90),
                                    Color(red: 0.92, green: 0.85, blue: 0.84)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .overlay {
                                VStack(spacing: 6) {
                                    Image(systemName: "photo.on.rectangle.angled")
                                        .font(.title3)
                                    Text("Chưa có ảnh bìa chung")
                                        .font(.caption.weight(.medium))
                                }
                                .foregroundStyle(UsTwoPaperPalette.secondary)
                            }
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                }
                .frame(maxWidth: .infinity)
                .frame(height: 196)
                .clipped()

                PhotosPicker(selection: $coverPickerItem, matching: .images) {
                    HStack(spacing: 5) {
                        if isUploadingMedia {
                            ProgressView().controlSize(.mini).tint(.white)
                        } else {
                            Image(systemName: "photo")
                                .font(.caption2.weight(.semibold))
                        }
                        Text("Đổi ảnh bìa")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.45), in: Capsule())
                }
                .disabled(isUploadingMedia)
                .padding(12)
                .accessibilityLabel("Đổi ảnh bìa của hai đứa")
            }
            .frame(maxWidth: .infinity)
            .frame(height: 196)
            .clipped()

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 14) {
                    HStack(spacing: -14) {
                        PhotosPicker(selection: $avatarPickerItem, matching: .images) {
                            ZStack(alignment: .bottomTrailing) {
                                AvatarBadgeView(
                                    initials: String(env.selfDisplayLabel.prefix(1)),
                                    imageData: env.resolvedSelfAvatarData,
                                    size: 58,
                                    accent: UsTwoPaperPalette.wine,
                                    borderColor: .white,
                                    borderWidth: 2.5
                                )
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 21, height: 21)
                                    .background(UsTwoPaperPalette.wine)
                                    .clipShape(Circle())
                                    .overlay {
                                        Circle().stroke(Color.white, lineWidth: 1.8)
                                    }
                            }
                        }
                        .disabled(isUploadingMedia)
                        .accessibilityLabel("Đổi ảnh đại diện của bạn")
                        .zIndex(2)

                        AvatarBadgeView(
                            initials: String(env.partnerDisplayLabel.prefix(1)),
                            imageData: env.resolvedPartnerAvatarData,
                            size: 58,
                            accent: UsTwoTheme.sage,
                            borderColor: .white,
                            borderWidth: 2.5
                        )
                        .zIndex(1)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(coupleDisplayName)
                            .font(UsTwoTheme.editorialDisplay(22))
                            .foregroundStyle(UsTwoPaperPalette.ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)

                        if let days = coupleLoveDays {
                            HStack(spacing: 5) {
                                Image(systemName: "heart.fill")
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                Text("\(days) \(coupleCounterLabel)")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(UsTwoPaperPalette.wineSoft)
                            .clipShape(Capsule())
                        }

                        if let start = env.couple?.startDate {
                            Text("Bắt đầu từ \(formattedStartDate(start))")
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.secondary)
                        }
                    }

                    Spacer(minLength: 0)
                }

                Divider()
                    .overlay(UsTwoPaperPalette.divider)

                HStack(spacing: 12) {
                    PhotosPicker(selection: $avatarPickerItem, matching: .images) {
                        HStack(spacing: 5) {
                            Image(systemName: "person.crop.circle")
                                .font(.caption.weight(.semibold))
                            Text("Đổi ảnh của bạn")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(UsTwoPaperPalette.ink)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .disabled(isUploadingMedia)

                    Button {
                        UsTwoHaptics.light()
                        env.selectedTab = .home
                    } label: {
                        HStack(spacing: 4) {
                            Text("Sửa ở Hôm nay")
                                .font(.caption.weight(.semibold))
                            Image(systemName: "arrow.up.right")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(UsTwoPaperPalette.wineSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Chuyển sang tab Hôm nay để chỉnh sửa tên hai đứa, ngày bắt đầu và nhãn đếm ngày")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(UsTwoPaperPalette.divider, lineWidth: 1)
        }
    }

    // MARK: - 2. Ngày sinh hai bạn

    private var birthdayCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Ngày sinh")
                    .font(UsTwoTheme.editorialTitle(19))
                    .foregroundStyle(UsTwoPaperPalette.ink)
                Spacer()
                Text("Đồng bộ Lịch chung")
                    .font(.caption)
                    .foregroundStyle(UsTwoPaperPalette.secondary)
            }

            Toggle("Ngày sinh", isOn: $hasSelfBirthday)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(UsTwoPaperPalette.ink)
                .tint(UsTwoPaperPalette.wine)

            if hasSelfBirthday {
                DatePicker(
                    "Chọn ngày sinh",
                    selection: $selfBirthday,
                    in: ...env.clock.now,
                    displayedComponents: .date
                )
                .font(.subheadline)
                .foregroundStyle(UsTwoPaperPalette.secondary)
                .tint(UsTwoPaperPalette.wine)
            }

            if isBirthdayDirty || isSavingBirthday {
                Button {
                    Task { await saveSelfBirthday() }
                } label: {
                    HStack(spacing: 6) {
                        if isSavingBirthday {
                            ProgressView().controlSize(.small).tint(.white)
                        }
                        Text(isSavingBirthday ? "Đang lưu…" : "Lưu ngày sinh")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(UsTwoPaperPalette.wine, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(isSavingBirthday)
            }

            Divider().overlay(UsTwoPaperPalette.divider)

            HStack(spacing: 12) {
                AvatarBadgeView(
                    initials: String(env.partnerDisplayLabel.prefix(1)),
                    imageData: env.resolvedPartnerAvatarData,
                    size: 36,
                    accent: UsTwoTheme.sage
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sinh nhật \(env.partnerDisplayLabel)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoPaperPalette.ink)
                    Text(env.couple?.partnerBirthday.map(formattedBirthday) ?? "Chưa cập nhật")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.secondary)
                }
                Spacer()
                if env.couple?.partnerBirthday != nil {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.sage)
                }
            }
        }
        .padding(16)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(UsTwoPaperPalette.divider, lineWidth: 1)
        }
    }

    // MARK: - Formatting & Actions

    private func formattedStartDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "d 'tháng' M, yyyy"
        return fmt.string(from: date)
    }

    private func formattedBirthday(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.dateFormat = "d 'tháng' M, yyyy"
        return fmt.string(from: date)
    }

    private func handlePickedAvatar(_ item: PhotosPickerItem) async {
        isUploadingMedia = true
        defer { isUploadingMedia = false; avatarPickerItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  UIImage(data: data) != nil else {
                errorBanner = "Không đọc được ảnh đại diện từ thư viện (có thể ảnh chưa tải xong từ iCloud)."
                return
            }
            try await env.updateSelfAvatarMedia(imageData: data)
            showTransientStatus("Đã cập nhật ảnh đại diện.")
            errorBanner = nil
            UsTwoHaptics.success()
        } catch {
            errorBanner = "Chưa cập nhật được ảnh đại diện: \(error.localizedDescription)"
        }
    }

    private func handlePickedCover(_ item: PhotosPickerItem) async {
        isUploadingMedia = true
        defer { isUploadingMedia = false; coverPickerItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  UIImage(data: data) != nil else {
                errorBanner = "Không đọc được ảnh bìa từ thư viện (có thể ảnh chưa tải xong từ iCloud)."
                return
            }
            try await env.updateCoupleCoverMedia(imageData: data)
            showTransientStatus("Đã cập nhật ảnh bìa của hai đứa.")
            errorBanner = nil
            UsTwoHaptics.success()
        } catch {
            errorBanner = "Chưa cập nhật được ảnh bìa: \(error.localizedDescription)"
        }
    }

    private func showTransientStatus(_ msg: String) {
        withAnimation(UsTwoTheme.quickAnimation) {
            statusBanner = msg
        }
        Task {
            try? await Task.sleep(for: .seconds(3.0))
            if statusBanner == msg {
                withAnimation(.easeOut(duration: 0.25)) {
                    statusBanner = nil
                }
            }
        }
    }

    private func syncFromCouple() {
        guard let couple = env.couple else { return }
        errorBanner = nil
        hasSelfBirthday = couple.selfBirthday != nil
        if let bday = couple.selfBirthday { selfBirthday = bday }
    }

    private func saveSelfBirthday() async {
        UsTwoKeyboard.dismiss()
        guard !isSavingBirthday else { return }
        isSavingBirthday = true
        defer { isSavingBirthday = false }
        let chosen = hasSelfBirthday ? selfBirthday : nil
        do {
            try await env.updateSelfBirthday(chosen)
            showTransientStatus(chosen != nil ? "Đã lưu ngày sinh và thêm vào Lịch chung." : "Đã xóa ngày sinh.")
            errorBanner = nil
            UsTwoHaptics.success()
        } catch {
            errorBanner = "Chưa lưu được ngày sinh: \(error.localizedDescription)"
        }
    }
}
