import PhotosUI
import SwiftUI
import UIKit

/// V11 Editorial Hồ sơ — Ảnh bìa, Avatar đôi, Bộ đếm ngày tùy chỉnh, Ngày sinh & Ghi chú riêng.
public struct ProfileHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var privateNotes: [PrivateNoteItem] = []
    @State private var showPrivateNotesSheet = false
    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var isUploadingMedia = false
    @State private var isSavingCouple = false
    @State private var isSavingBirthday = false

    // Self birthday state (syncs directly into Lịch chung)
    @State private var hasSelfBirthday = false
    @State private var selfBirthday = Calendar.current.date(byAdding: .year, value: -22, to: Date()) ?? Date()

    // Couple edit state
    @State private var coupleName = ""
    @State private var dayCounterLabel = CoupleCalendarMath.defaultCounterLabel
    @State private var hasStartDate = false
    @State private var startDate = Date()
    @State private var timezone = "Asia/Ho_Chi_Minh"

    @State private var statusBanner: String?
    @State private var errorBanner: String?

    private var previewLoveDays: Int? {
        guard hasStartDate else { return nil }
        return CoupleCalendarMath.loveDayCount(startDate: startDate, now: env.clock.now, timeZoneIdentifier: timezone)
    }

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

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
                            Spacer()
                            Button("Thử lại") { Task { await loadAll() } }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                        .padding(12)
                        .background(UsTwoTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(UsTwoTheme.statusDanger.opacity(0.3), lineWidth: 1))
                    }

                    if let statusBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.sage)
                            Text(statusBanner)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Spacer()
                        }
                        .padding(12)
                        .background(UsTwoTheme.sage.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    profileHeroCard

                    coupleInfoCard

                    birthdayCard

                    privateNotesCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("Hồ sơ")
        .navigationBarTitleDisplayMode(.inline)
        .usTwoKeyboardDismissToolbar(label: "Xong")
        .sheet(isPresented: $showPrivateNotesSheet) {
            PrivateNotesVaultSheet(notes: $privateNotes)
        }
        .onChange(of: avatarPickerItem) { _, item in
            guard let item else { return }
            Task {
                isUploadingMedia = true
                defer { isUploadingMedia = false; avatarPickerItem = nil }
                if let data = try? await item.loadTransferable(type: Data.self) {
                    do {
                        try await env.updateSelfAvatarMedia(imageData: data)
                        showTransientStatus("Đã cập nhật ảnh đại diện.")
                        errorBanner = nil
                        UsTwoHaptics.success()
                    } catch {
                        errorBanner = error.localizedDescription
                    }
                }
            }
        }
        .onChange(of: coverPickerItem) { _, item in
            guard let item else { return }
            Task {
                isUploadingMedia = true
                defer { isUploadingMedia = false; coverPickerItem = nil }
                if let data = try? await item.loadTransferable(type: Data.self) {
                    do {
                        try await env.updateCoupleCoverMedia(imageData: data)
                        showTransientStatus("Đã cập nhật ảnh bìa của hai đứa.")
                        errorBanner = nil
                        UsTwoHaptics.success()
                    } catch {
                        errorBanner = error.localizedDescription
                    }
                }
            }
        }
        .task { await loadAll() }
    }

    // MARK: - 1. Editorial Couple Cover & Twin Avatar Hero Card

    private var profileHeroCard: some View {
        let displayCoupleName = coupleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)"
            : coupleName
        let displayLabel = CoupleCalendarMath.normalizedCounterLabel(dayCounterLabel)

        return VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let coverData = env.resolvedCoupleCoverData, let uiImg = UIImage(data: coverData) {
                        Image(uiImage: uiImg)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: [
                                Color(red: 0.42, green: 0.14, blue: 0.19),
                                Color(red: 0.25, green: 0.11, blue: 0.13)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
                .frame(height: 152)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(
                    LinearGradient(
                        colors: [Color.black.opacity(0.18), Color.clear, Color.black.opacity(0.45)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                PhotosPicker(selection: $coverPickerItem, matching: .images) {
                    HStack(spacing: 5) {
                        if isUploadingMedia {
                            ProgressView().controlSize(.mini).tint(.white)
                        } else {
                            Image(systemName: "photo.on.rectangle")
                                .font(.caption2.weight(.semibold))
                        }
                        Text("Đổi ảnh bìa")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.48))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.24), lineWidth: 0.8))
                }
                .disabled(isUploadingMedia)
                .padding(12)
            }

            VStack(spacing: 10) {
                // Overlapping Twin Avatars with 1-tap Self Avatar Picker
                HStack(spacing: -14) {
                    PhotosPicker(selection: $avatarPickerItem, matching: .images) {
                        ZStack(alignment: .bottomTrailing) {
                            AvatarBadgeView(
                                initials: String(env.selfDisplayLabel.prefix(1)),
                                imageData: env.resolvedSelfAvatarData,
                                size: 74,
                                accent: UsTwoTheme.accent,
                                borderColor: UsTwoTheme.surface,
                                borderWidth: 3.5
                            )
                            Image(systemName: "camera.fill")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(UsTwoTheme.accent)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(UsTwoTheme.surface, lineWidth: 2))
                        }
                    }
                    .disabled(isUploadingMedia)
                    .accessibilityLabel("Đổi ảnh đại diện của bạn")
                    .zIndex(2)

                    AvatarBadgeView(
                        initials: String(env.partnerDisplayLabel.prefix(1)),
                        imageData: env.resolvedPartnerAvatarData,
                        size: 74,
                        accent: UsTwoTheme.sage,
                        borderColor: UsTwoTheme.surface,
                        borderWidth: 3.5
                    )
                    .zIndex(1)
                }
                .offset(y: -36)
                .padding(.bottom, -32)

                Text(displayCoupleName)
                    .font(UsTwoTheme.editorialDisplay(25))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 8) {
                    if let days = previewLoveDays {
                        HStack(spacing: 4) {
                            Image(systemName: "heart.fill")
                                .font(.caption2)
                                .foregroundStyle(UsTwoTheme.accent)
                            Text("\(days) \(displayLabel)")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(UsTwoTheme.accentSoft)
                        .clipShape(Capsule())
                    }

                    Text("\(env.selfDisplayLabel) · \(env.partnerDisplayLabel)")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(UsTwoTheme.surfaceElevated)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
            .background(UsTwoTheme.surface)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(UsTwoTheme.divider, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.05), radius: 10, y: 4)
    }

    // MARK: - 2. Thông tin hai đứa Card

    private var coupleInfoCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "heart.text.square.fill")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.accent)
                Text("Thông tin hai đứa")
                    .font(UsTwoTheme.editorialTitle(19))
                    .foregroundStyle(UsTwoTheme.textPrimary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Tên hiển thị")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                TextField("VD: An & Bình", text: $coupleName)
                    .font(.body)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(UsTwoTheme.background)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Nhãn bộ đếm ngày")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
                TextField("VD: ngày quen nhau", text: $dayCounterLabel)
                    .font(.body)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(UsTwoTheme.background)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(CoupleCalendarMath.suggestedCounterLabels, id: \.self) { suggestion in
                            let selected = dayCounterLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == suggestion.lowercased()
                            Button {
                                UsTwoHaptics.light()
                                dayCounterLabel = suggestion
                            } label: {
                                Text(suggestion)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(selected ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(selected ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Divider().overlay(UsTwoTheme.divider)

            Toggle("Đếm từ ngày bắt đầu", isOn: $hasStartDate)
                .font(.subheadline.weight(.medium))
                .tint(UsTwoTheme.accent)

            if hasStartDate {
                DatePicker("Ngày bắt đầu", selection: $startDate, displayedComponents: .date)
                    .font(.subheadline)
                    .tint(UsTwoTheme.accent)
            }

            UsTwoPrimaryButton("Lưu thông tin hai đứa", isLoading: isSavingCouple) {
                Task { await saveCoupleProfile() }
            }
        }
        .usTwoCard(cornerRadius: 18, padding: 16)
    }

    // MARK: - 3. Sinh nhật hai bạn Card

    private var birthdayCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "birthday.cake.fill")
                    .font(.subheadline)
                    .foregroundStyle(UsTwoTheme.accent)
                Text("Ngày sinh")
                    .font(UsTwoTheme.editorialTitle(19))
                    .foregroundStyle(UsTwoTheme.textPrimary)
                Spacer()
                Text("Tự thêm vào Lịch chung")
                    .font(.caption2)
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }

            Toggle("Đặt ngày sinh của bạn", isOn: $hasSelfBirthday)
                .font(.subheadline.weight(.medium))
                .tint(UsTwoTheme.accent)

            if hasSelfBirthday {
                DatePicker("Ngày sinh của \(env.selfDisplayLabel)", selection: $selfBirthday, displayedComponents: .date)
                    .font(.subheadline)
                    .tint(UsTwoTheme.accent)
            }

            Button {
                Task { await saveSelfBirthday() }
            } label: {
                HStack(spacing: 6) {
                    if isSavingBirthday {
                        ProgressView().controlSize(.small).tint(UsTwoTheme.accent)
                    }
                    Text("Lưu ngày sinh")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(UsTwoTheme.accent)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(UsTwoTheme.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .disabled(isSavingBirthday)

            Divider().overlay(UsTwoTheme.divider)

            HStack(spacing: 10) {
                AvatarBadgeView(
                    initials: String(env.partnerDisplayLabel.prefix(1)),
                    imageData: env.resolvedPartnerAvatarData,
                    size: 32,
                    accent: UsTwoTheme.sage
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sinh nhật \(env.partnerDisplayLabel)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Text(env.couple?.partnerBirthday?.formatted(date: .long, time: .omitted) ?? "Chưa cập nhật")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
                Spacer()
                if env.couple?.partnerBirthday != nil {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.sage)
                }
            }
        }
        .usTwoCard(cornerRadius: 18, padding: 16)
    }

    // MARK: - 4. Ghi chú riêng Card

    private var privateNotesCard: some View {
        Button {
            UsTwoHaptics.light()
            showPrivateNotesSheet = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(UsTwoTheme.accentSoft)
                        .frame(width: 46, height: 46)
                    Image(systemName: "lock.fill")
                        .font(.title3)
                        .foregroundStyle(UsTwoTheme.accent)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Ghi chú riêng")
                        .font(UsTwoTheme.editorialTitle(18))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Text("Chỉ mình bạn thấy · \(privateNotes.count) ghi chú")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(UsTwoTheme.textSecondary)
            }
            .usTwoCard(cornerRadius: 18, padding: 15)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Data Actions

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

    private func loadAll() async {
        guard let couple = env.couple else { return }
        errorBanner = nil
        coupleName = couple.relationshipName
        dayCounterLabel = couple.dayCounterLabel
        hasStartDate = couple.startDate != nil
        startDate = couple.startDate ?? env.clock.now
        hasSelfBirthday = couple.selfBirthday != nil
        if let bday = couple.selfBirthday { selfBirthday = bday }
        timezone = couple.timezone

        do {
            privateNotes = try await env.gateway.fetchPrivateNotes()
        } catch {
            errorBanner = "Chưa tải đủ dữ liệu hồ sơ: \(error.localizedDescription)"
        }
    }

    private func saveSelfBirthday() async {
        UsTwoKeyboard.dismiss()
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

    private func saveCoupleProfile() async {
        UsTwoKeyboard.dismiss()
        guard let cid = env.couple?.id else { return }
        isSavingCouple = true
        defer { isSavingCouple = false }
        let chosenDate = hasStartDate ? startDate : nil
        let trimmed = coupleName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "\(env.selfDisplayLabel) & \(env.partnerDisplayLabel)" : trimmed
        let resolvedLabel = CoupleCalendarMath.normalizedCounterLabel(dayCounterLabel)
        do {
            try await env.gateway.updateCoupleInfo(
                coupleId: cid,
                name: finalName,
                startDate: chosenDate,
                timezone: timezone,
                dayCounterLabel: resolvedLabel
            )
            env.couple?.relationshipName = finalName
            env.couple?.startDate = chosenDate
            env.couple?.dayCounterLabel = resolvedLabel
            env.couple?.timezone = timezone
            dayCounterLabel = resolvedLabel
            env.updateWidgetSnapshot()
            showTransientStatus("Đã lưu thông tin hai đứa.")
            errorBanner = nil
            UsTwoHaptics.success()
        } catch {
            errorBanner = error.localizedDescription
        }
    }
}

/// Separate Private Notes sheet ("Chỉ mình bạn thấy", full Add, Edit & Delete).
private struct PrivateNotesVaultSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Binding var notes: [PrivateNoteItem]

    @State private var editingNoteId: UUID?
    @State private var newTitle = ""
    @State private var newBody = ""
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(
                    header: Text(editingNoteId == nil ? "Thêm ghi chú riêng" : "Chỉnh sửa ghi chú"),
                    footer: Text("Ghi chú tại đây luôn giữ riêng cho tài khoản của bạn. \(env.partnerDisplayLabel) không thể xem hay tìm thấy.")
                ) {
                    TextField("Tiêu đề ghi chú", text: $newTitle)
                    TextField("Nội dung ghi chú", text: $newBody, axis: .vertical)
                        .lineLimit(2...5)
                    if let saveError {
                        Text(saveError).font(.caption).foregroundStyle(UsTwoTheme.statusDanger)
                    }
                    HStack {
                        Button(editingNoteId == nil ? "Lưu ghi chú riêng" : "Cập nhật ghi chú") {
                            Task { await saveNote() }
                        }
                        .foregroundStyle(UsTwoTheme.accent)
                        .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)

                        if editingNoteId != nil {
                            Spacer()
                            Button("Hủy sửa") {
                                editingNoteId = nil
                                newTitle = ""
                                newBody = ""
                                saveError = nil
                            }
                            .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                }

                Section("Ghi chú riêng của bạn · \(notes.count)") {
                    if notes.isEmpty {
                        Text("Chưa có ghi chú riêng nào.")
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else {
                        ForEach(notes) { note in
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(note.title).font(.headline)
                                    if !note.body.isEmpty {
                                        Text(note.body).font(.subheadline).foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                }
                                Spacer()
                                Button {
                                    UsTwoHaptics.light()
                                    editingNoteId = note.id
                                    newTitle = note.title
                                    newBody = note.body
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.accent)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Sửa \(note.title)")

                                Button {
                                    UsTwoHaptics.light()
                                    deleteNote(note)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.statusDanger)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Xóa \(note.title)")
                            }
                            .padding(.vertical, 2)
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                deleteNote(notes[idx])
                            }
                        }
                    }
                }
            }
            .navigationTitle("Ghi chú riêng")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } }
            }
        }
    }

    private func deleteNote(_ note: PrivateNoteItem) {
        if editingNoteId == note.id {
            editingNoteId = nil
            newTitle = ""
            newBody = ""
        }
        notes.removeAll { $0.id == note.id }
        Task { try? await env.gateway.deletePrivateNote(id: note.id) }
    }

    private func saveNote() async {
        guard let uid = env.activeUserId else { return }
        let note = PrivateNoteItem(
            id: editingNoteId ?? UUID(),
            ownerId: uid,
            title: newTitle.trimmingCharacters(in: .whitespaces),
            body: newBody.trimmingCharacters(in: .whitespacesAndNewlines),
            updatedAt: env.clock.now
        )
        do {
            try await env.gateway.savePrivateNote(note)
            if let idx = notes.firstIndex(where: { $0.id == note.id }) {
                notes[idx] = note
            } else {
                notes.insert(note, at: 0)
            }
            editingNoteId = nil
            newTitle = ""
            newBody = ""
            saveError = nil
            UsTwoHaptics.light()
        } catch {
            saveError = "Chưa lưu được ghi chú: \(error.localizedDescription)"
        }
    }
}
