import PhotosUI
import SwiftUI
import UIKit

/// U50 / V6 — Hồ sơ, Avatar, Ảnh bìa & Ghi chú riêng
/// - Clean 3-tab structure: Tôi | <Partner> | Hai đứa + dedicated locked entry for "Ghi chú riêng" ("Chỉ mình bạn thấy", zero "RLS" jargon).
/// - Supports real avatar & independent couple cover updates persisted via profiles.avatar_media_id & couples.cover_media_id.
public struct ProfileHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var selectedSegment = 0
    @State private var ownFields: [ProfileFieldItem] = []
    @State private var partnerFields: [ProfileFieldItem] = []
    @State private var privateNotes: [PrivateNoteItem] = []
    @State private var showPrivateNotesSheet = false
    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var isUploadingMedia = false

    // Couple edit state
    @State private var coupleName = ""
    @State private var hasStartDate = false
    @State private var startDate = Date()
    @State private var timezone = "Asia/Ho_Chi_Minh"

    // Viewer override state
    @State private var partnerNickname = ""
    @State private var selfPronoun = ""
    @State private var partnerPronoun = ""

    // Add field state
    @State private var newFieldLabel = ""
    @State private var newFieldValue = ""
    @State private var newFieldShared = false

    @State private var statusBanner: String?
    @State private var errorBanner: String?

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                Picker("Hồ sơ", selection: $selectedSegment) {
                    Text("Tôi").tag(0)
                    Text(env.partnerDisplayLabel).tag(1)
                    Text("Hai đứa").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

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
                    .padding(.bottom, 6)
                }

                if let statusBanner {
                    Text(statusBanner)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.sage)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 6)
                }

                Form {
                    switch selectedSegment {
                    case 0: selfSection
                    case 1: partnerSection
                    default: coupleSection
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle("Hồ sơ")
        .navigationBarTitleDisplayMode(.large)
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
                    } catch {
                        errorBanner = error.localizedDescription
                    }
                }
            }
        }
        .task { await loadAll() }
    }

    // MARK: - Tab 1: Tôi

    @ViewBuilder
    private var selfSection: some View {
        Section("Ảnh đại diện của tôi") {
            HStack(spacing: 14) {
                AvatarBadgeView(
                    initials: String(env.selfDisplayLabel.prefix(1)),
                    imageData: env.resolvedSelfAvatarData,
                    size: 56,
                    accent: UsTwoTheme.accent
                )
                VStack(alignment: .leading, spacing: 3) {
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
        }

        Section {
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

            NavigationLink {
                DateAndSleepView(initialMode: .sleep)
            } label: {
                Label("Chế độ ngủ & Nhắc thức dậy", systemImage: "moon")
            }
        }

        Section("Thông tin cá nhân") {
            ForEach($ownFields) { $field in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(field.fieldLabel).font(.subheadline.weight(.semibold))
                        Spacer()
                        Toggle("Chia sẻ", isOn: $field.isShared)
                            .labelsHidden()
                            .tint(UsTwoTheme.accent)
                            .onChange(of: field.isShared) { _, _ in
                                Task { await persistField(field) }
                            }
                    }
                    TextField("Nhập thông tin (có thể bỏ trống)", text: $field.fieldValue)
                        .onSubmit { Task { await persistField(field) } }
                    Text(field.isShared ? "\(env.partnerDisplayLabel) thấy" : "Chỉ mình tôi")
                        .font(.caption2)
                        .foregroundStyle(field.isShared ? UsTwoTheme.sage : UsTwoTheme.textSecondary)
                }
            }
        }

        Section("Thêm mục mới (Size áo, Món thích, Quà mong muốn...)") {
            TextField("Tên mục", text: $newFieldLabel)
            TextField("Nội dung", text: $newFieldValue)
            Toggle("Cho phép \(env.partnerDisplayLabel) thấy", isOn: $newFieldShared)
                .tint(UsTwoTheme.accent)
            Button("Lưu mục mới") {
                let label = newFieldLabel.trimmingCharacters(in: .whitespaces)
                guard !label.isEmpty else { return }
                let item = ProfileFieldItem(
                    id: UUID(),
                    fieldKey: label.lowercased().replacingOccurrences(of: " ", with: "_"),
                    fieldLabel: label,
                    fieldValue: newFieldValue.trimmingCharacters(in: .whitespaces),
                    isShared: newFieldShared
                )
                ownFields.append(item)
                newFieldLabel = ""
                newFieldValue = ""
                Task { await persistField(item) }
            }
            .foregroundStyle(UsTwoTheme.accent)
            .disabled(newFieldLabel.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    // MARK: - Tab 2: Partner

    @ViewBuilder
    private var partnerSection: some View {
        Section("Cách gọi riêng trên máy bạn") {
            TextField("Biệt danh gọi \(env.couple?.partnerDisplayName ?? "người ấy")", text: $partnerNickname)
            TextField("Cách xưng của bạn (VD: Anh / Em)", text: $selfPronoun)
            TextField("Cách gọi người ấy (VD: Em / Anh)", text: $partnerPronoun)
            Button("Lưu cách gọi") {
                Task { await saveViewerOverrides() }
            }
            .foregroundStyle(UsTwoTheme.accent)
        }

        Section("Thông tin \(env.partnerDisplayLabel) đã chia sẻ") {
            if partnerFields.isEmpty {
                Text("\(env.partnerDisplayLabel) chưa chia sẻ mục thông tin nào.")
                    .foregroundStyle(UsTwoTheme.textSecondary)
            } else {
                ForEach(partnerFields) { f in
                    HStack {
                        Text(f.fieldLabel)
                        Spacer()
                        Text(f.fieldValue).foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: Hai đứa

    @ViewBuilder
    private var coupleSection: some View {
        Section("Ảnh bìa tab Hai đứa") {
            PhotosPicker(selection: $coverPickerItem, matching: .images) {
                HStack(spacing: 12) {
                    Image(systemName: "photo.on.rectangle")
                        .foregroundStyle(UsTwoTheme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isUploadingMedia ? "Đang cập nhật ảnh bìa..." : "Đổi ảnh bìa chung")
                            .font(.body.weight(.medium))
                            .foregroundStyle(UsTwoTheme.textPrimary)
                        Text("Ảnh bìa giữ cố định, không tự đổi khi có ảnh mới trên Trang chủ.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
            .disabled(isUploadingMedia)
        }

        Section("Hồ sơ chung của hai đứa") {
            TextField("Tên cặp đôi", text: $coupleName)
            Toggle("Đặt ngày bắt đầu (Ngày 1)", isOn: $hasStartDate)
                .tint(UsTwoTheme.accent)
            if hasStartDate {
                DatePicker("Ngày bắt đầu", selection: $startDate, displayedComponents: .date)
            }
            Picker("Múi giờ tính ngày", selection: $timezone) {
                Text("Việt Nam (Asia/Ho_Chi_Minh)").tag("Asia/Ho_Chi_Minh")
                Text("Tokyo (Asia/Tokyo)").tag("Asia/Tokyo")
                Text("UTC").tag("UTC")
                Text("Los Angeles (America/Los_Angeles)").tag("America/Los_Angeles")
            }
            Button("Lưu hồ sơ chung") {
                Task { await saveCoupleProfile() }
            }
            .foregroundStyle(UsTwoTheme.accent)
        }
    }

    // MARK: - Data Actions

    private func loadAll() async {
        guard let couple = env.couple else { return }
        errorBanner = nil
        coupleName = couple.relationshipName
        hasStartDate = couple.startDate != nil
        startDate = couple.startDate ?? env.clock.now
        timezone = couple.timezone
        partnerNickname = env.viewerOverrides.partnerNickname ?? ""
        selfPronoun = env.viewerOverrides.selfPronoun ?? ""
        partnerPronoun = env.viewerOverrides.partnerPronoun ?? ""

        do {
            ownFields = try await env.gateway.fetchOwnProfileFields()
            partnerFields = try await env.gateway.fetchPartnerSharedFields(coupleId: couple.id)
            privateNotes = try await env.gateway.fetchPrivateNotes()
        } catch {
            errorBanner = "Chưa tải đủ dữ liệu hồ sơ: \(error.localizedDescription)"
        }
    }

    private func persistField(_ field: ProfileFieldItem) async {
        guard let cid = env.couple?.id else { return }
        do {
            try await env.gateway.upsertProfileField(coupleId: cid, field: field)
            errorBanner = nil
            statusBanner = "Đã lưu \"\(field.fieldLabel)\"."
        } catch {
            errorBanner = "Chưa lưu được \"\(field.fieldLabel)\": \(error.localizedDescription)"
        }
    }

    private func saveViewerOverrides() async {
        guard let cid = env.couple?.id else { return }
        env.viewerOverrides.partnerNickname = partnerNickname.trimmingCharacters(in: .whitespaces).isEmpty ? nil : partnerNickname.trimmingCharacters(in: .whitespaces)
        env.viewerOverrides.selfPronoun = selfPronoun.trimmingCharacters(in: .whitespaces).isEmpty ? nil : selfPronoun.trimmingCharacters(in: .whitespaces)
        env.viewerOverrides.partnerPronoun = partnerPronoun.trimmingCharacters(in: .whitespaces).isEmpty ? nil : partnerPronoun.trimmingCharacters(in: .whitespaces)
        do {
            try await env.gateway.saveViewerOverrides(coupleId: cid, overrides: env.viewerOverrides)
            statusBanner = "Đã lưu cách hiển thị."
            errorBanner = nil
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    private func saveCoupleProfile() async {
        guard let cid = env.couple?.id else { return }
        let chosenDate = hasStartDate ? startDate : nil
        do {
            try await env.gateway.updateCoupleInfo(coupleId: cid, name: coupleName, startDate: chosenDate, timezone: timezone)
            env.couple?.relationshipName = coupleName
            env.couple?.startDate = chosenDate
            env.couple?.timezone = timezone
            env.updateWidgetSnapshot()
            statusBanner = "Đã lưu hồ sơ chung."
            errorBanner = nil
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
