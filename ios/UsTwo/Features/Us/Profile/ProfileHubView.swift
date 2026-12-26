import PhotosUI
import SwiftUI
import UIKit

/// U50 / V8 — Hồ sơ tinh gọn: Ảnh đại diện, Ngày sinh, Thông tin hai đứa & Ghi chú riêng.
/// - Loại bỏ hoàn toàn phần Cách gọi riêng và Thông tin chia sẻ rườm rà.
/// - Nhãn bộ đếm ngày tùy chỉnh (mặc định "ngày quen nhau") đồng bộ khắp app & Widget.
public struct ProfileHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var privateNotes: [PrivateNoteItem] = []
    @State private var showPrivateNotesSheet = false
    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var isUploadingMedia = false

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

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                if let errorBanner {
                    HStack {
                        Text(errorBanner)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                        Spacer()
                        Button("Thử lại") { Task { await loadAll() } }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                }

                if let statusBanner {
                    Text(statusBanner)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.sage)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                }

                Form {
                    // 1. Cá nhân & Ngày sinh
                    Section("Tôi") {
                        HStack(spacing: 14) {
                            AvatarBadgeView(
                                initials: String(env.selfDisplayLabel.prefix(1)),
                                imageData: env.resolvedSelfAvatarData,
                                size: 56,
                                accent: UsTwoTheme.accent
                            )
                            VStack(alignment: .leading, spacing: 4) {
                                Text(env.selfDisplayLabel)
                                    .font(.headline)
                                PhotosPicker(selection: $avatarPickerItem, matching: .images) {
                                    Text(isUploadingMedia ? "Đang cập nhật..." : "Đổi ảnh đại diện")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.accent)
                                }
                                .disabled(isUploadingMedia)
                            }
                        }
                        .padding(.vertical, 4)

                        Toggle("Đặt ngày sinh", isOn: $hasSelfBirthday)
                            .tint(UsTwoTheme.accent)
                        if hasSelfBirthday {
                            DatePicker("Ngày sinh của tôi", selection: $selfBirthday, displayedComponents: .date)
                        }
                        Button("Lưu ngày sinh") {
                            Task { await saveSelfBirthday() }
                        }
                        .foregroundStyle(UsTwoTheme.accent)

                        if let partnerBday = env.couple?.partnerBirthday {
                            HStack {
                                Label("Sinh nhật \(env.partnerDisplayLabel)", systemImage: "birthday.cake")
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                Spacer()
                                Text(partnerBday.formatted(date: .abbreviated, time: .omitted))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                    }

                    // 2. Hai đứa (Nhãn bộ đếm tùy chỉnh, mặc định "ngày quen nhau")
                    Section("Hai đứa") {
                        TextField("Tên hiển thị (VD: An & Bình)", text: $coupleName)

                        TextField("Nhãn bộ đếm (VD: ngày quen nhau)", text: $dayCounterLabel)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(CoupleCalendarMath.suggestedCounterLabels, id: \.self) { suggestion in
                                    let selected = dayCounterLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == suggestion.lowercased()
                                    Button {
                                        UsTwoHaptics.light()
                                        dayCounterLabel = suggestion
                                    } label: {
                                        Text(suggestion)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(selected ? UsTwoTheme.onAccent : UsTwoTheme.textPrimary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(selected ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }

                        Toggle("Đặt ngày bắt đầu", isOn: $hasStartDate)
                            .tint(UsTwoTheme.accent)
                        if hasStartDate {
                            DatePicker("Ngày bắt đầu", selection: $startDate, displayedComponents: .date)
                        }

                        Button("Lưu thông tin hai đứa") {
                            Task { await saveCoupleProfile() }
                        }
                        .foregroundStyle(UsTwoTheme.accent)

                        PhotosPicker(selection: $coverPickerItem, matching: .images) {
                            HStack(spacing: 10) {
                                Image(systemName: "photo.on.rectangle")
                                    .foregroundStyle(UsTwoTheme.accent)
                                Text(isUploadingMedia ? "Đang cập nhật ảnh bìa..." : "Đổi ảnh bìa (hiển thị ở Hôm nay)")
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                            }
                        }
                        .disabled(isUploadingMedia)
                    }

                    // 3. Ghi chú riêng
                    Section("Riêng tư") {
                        Button {
                            showPrivateNotesSheet = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "lock")
                                    .foregroundStyle(UsTwoTheme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Ghi chú riêng")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    Text("Chỉ mình bạn thấy · \(privateNotes.count) ghi chú")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .navigationTitle("Hồ sơ")
        .navigationBarTitleDisplayMode(.large)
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
                        statusBanner = "Đã cập nhật ảnh đại diện."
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
                        statusBanner = "Đã cập nhật ảnh bìa của hai đứa."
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

    // MARK: - Data Actions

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
        let chosen = hasSelfBirthday ? selfBirthday : nil
        do {
            try await env.updateSelfBirthday(chosen)
            statusBanner = chosen != nil ? "Đã lưu ngày sinh và tự động thêm vào Lịch chung." : "Đã xóa ngày sinh."
            errorBanner = nil
            UsTwoHaptics.success()
        } catch {
            errorBanner = "Chưa lưu được ngày sinh: \(error.localizedDescription)"
        }
    }

    private func saveCoupleProfile() async {
        UsTwoKeyboard.dismiss()
        guard let cid = env.couple?.id else { return }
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
            statusBanner = "Đã lưu thông tin hai đứa."
            errorBanner = nil
            UsTwoHaptics.success()
        } catch {
            errorBanner = error.localizedDescription
        }
    }
}

/// Separate Private Notes sheet ("Chỉ mình bạn thấy", zero database jargon).
private struct PrivateNotesVaultSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Binding var notes: [PrivateNoteItem]

    @State private var newTitle = ""
    @State private var newBody = ""
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(footer: Text("Ghi chú tại đây luôn giữ riêng cho tài khoản của bạn. \(env.partnerDisplayLabel) không thể xem hay tìm thấy.")) {
                    TextField("Tiêu đề (VD: Ý tưởng quà sinh nhật)", text: $newTitle)
                    TextField("Nội dung ghi chú...", text: $newBody, axis: .vertical)
                    if let saveError {
                        Text(saveError).font(.caption).foregroundStyle(UsTwoTheme.statusDanger)
                    }
                    Button("Lưu ghi chú riêng") {
                        Task { await addNote() }
                    }
                    .foregroundStyle(UsTwoTheme.accent)
                    .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Section("Ghi chú riêng của bạn (\(notes.count))") {
                    if notes.isEmpty {
                        Text("Chưa có ghi chú riêng nào.")
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    } else {
                        ForEach(notes) { note in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(note.title).font(.headline)
                                if !note.body.isEmpty {
                                    Text(note.body).font(.subheadline).foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                let id = notes[idx].id
                                Task { try? await env.gateway.deletePrivateNote(id: id) }
                            }
                            notes.remove(atOffsets: offsets)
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

    private func addNote() async {
        guard let uid = env.activeUserId else { return }
        let note = PrivateNoteItem(
            id: UUID(),
            ownerId: uid,
            title: newTitle.trimmingCharacters(in: .whitespaces),
            body: newBody.trimmingCharacters(in: .whitespacesAndNewlines),
            updatedAt: env.clock.now
        )
        do {
            try await env.gateway.savePrivateNote(note)
            notes.insert(note, at: 0)
            newTitle = ""
            newBody = ""
            saveError = nil
        } catch {
            saveError = "Chưa lưu được ghi chú: \(error.localizedDescription)"
        }
    }
}
