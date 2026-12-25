import SwiftUI

/// 4-section Profile Hub (Section 5.1 / AC02):
/// 1) Tôi (editable optional fields with per-field isShared toggle)
/// 2) Người ấy (shows ONLY partner's shared fields + per-viewer nickname/pronoun overrides)
/// 3) Hai đứa (relationship name, start date, timezone Asia/Ho_Chi_Minh, Day 1 math)
/// 4) Ghi chú riêng (STRICT owner-only private notes; NEVER accessible to partner)
public struct ProfileHubView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var selectedSegment = 0
    @State private var ownFields: [ProfileFieldItem] = []
    @State private var partnerFields: [ProfileFieldItem] = []
    @State private var privateNotes: [PrivateNoteItem] = []

    // Couple edit state
    @State private var coupleName = ""
    @State private var hasStartDate = false
    @State private var startDate = Date()
    @State private var timezone = "Asia/Ho_Chi_Minh"

    // Viewer override state
    @State private var partnerNickname = ""
    @State private var selfPronoun = ""
    @State private var partnerPronoun = ""

    // New private note sheet
    @State private var newNoteTitle = ""
    @State private var newNoteBody = ""
    @State private var newFieldLabel = ""
    @State private var newFieldValue = ""
    @State private var newFieldShared = false

    public var body: some View {
        VStack(spacing: 0) {
            Picker("Mục hồ sơ", selection: $selectedSegment) {
                Text("Tôi").tag(0)
                Text("Người ấy").tag(1)
                Text("Hai đứa").tag(2)
                Text("Ghi chú riêng").tag(3)
            }
            .pickerStyle(.segmented)
            .padding(12)

            Form {
                switch selectedSegment {
                case 0:
                    selfSection
                case 1:
                    partnerSection
                case 2:
                    coupleSection
                default:
                    privateNotesSection
                }
            }
        }
        .navigationTitle("Hồ sơ")
        .task { await loadAll() }
    }

    @ViewBuilder
    private var selfSection: some View {
        Section("Thông tin của bạn (tùy chọn chia sẻ từng mục)") {
            ForEach($ownFields) { $field in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(field.fieldLabel).font(.headline)
                        Spacer()
                        Toggle("Chia sẻ", isOn: $field.isShared)
                            .labelsHidden()
                            .onChange(of: field.isShared) { _, _ in
                                if let cid = env.couple?.id {
                                    Task { try? await env.gateway.upsertProfileField(coupleId: cid, field: field) }
                                }
                            }
                    }
                    TextField("Nhập thông tin (có thể bỏ trống)", text: $field.fieldValue)
                        .onSubmit {
                            if let cid = env.couple?.id {
                                Task { try? await env.gateway.upsertProfileField(coupleId: cid, field: field) }
                            }
                        }
                    Text(field.isShared ? "Người ấy có thể xem mục này" : "Chỉ mình bạn thấy")
                        .font(.caption2)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
        }
        Section("Thêm mục mới (Size áo, Món thích, Quà mong muốn...)") {
            TextField("Tên mục", text: $newFieldLabel)
            TextField("Nội dung", text: $newFieldValue)
            Toggle("Cho phép người ấy xem", isOn: $newFieldShared)
            Button("Lưu mục") {
                guard let cid = env.couple?.id, !newFieldLabel.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                let item = ProfileFieldItem(
                    id: UUID(),
                    fieldKey: newFieldLabel.lowercased().replacingOccurrences(of: " ", with: "_"),
                    fieldLabel: newFieldLabel,
                    fieldValue: newFieldValue,
                    isShared: newFieldShared
                )
                ownFields.append(item)
                newFieldLabel = ""
                newFieldValue = ""
                Task { try? await env.gateway.upsertProfileField(coupleId: cid, field: item) }
            }
        }
    }

    @ViewBuilder
    private var partnerSection: some View {
        Section("Cách hiển thị riêng trên máy bạn") {
            TextField("Biệt danh gọi người ấy", text: $partnerNickname)
            TextField("Cách xưng của bạn (VD: Anh / Em)", text: $selfPronoun)
            TextField("Cách gọi người ấy (VD: Em / Anh)", text: $partnerPronoun)
            Button("Lưu tùy chỉnh hiển thị") {
                guard let cid = env.couple?.id else { return }
                env.viewerOverrides.partnerNickname = partnerNickname.isEmpty ? nil : partnerNickname
                env.viewerOverrides.selfPronoun = selfPronoun.isEmpty ? nil : selfPronoun
                env.viewerOverrides.partnerPronoun = partnerPronoun.isEmpty ? nil : partnerPronoun
                Task { try? await env.gateway.saveViewerOverrides(coupleId: cid, overrides: env.viewerOverrides) }
            }
        }
        Section("Thông tin người ấy đã cho phép chia sẻ") {
            if partnerFields.isEmpty {
                Text("Người ấy chưa chia sẻ thêm mục hồ sơ nào.")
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

    @ViewBuilder
    private var coupleSection: some View {
        Section("Hồ sơ chung của hai đứa") {
            TextField("Tên mối quan hệ", text: $coupleName)
            Toggle("Đặt ngày bắt đầu (Ngày 1)", isOn: $hasStartDate)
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
                guard let cid = env.couple?.id else { return }
                let chosenDate = hasStartDate ? startDate : nil
                env.couple?.relationshipName = coupleName
                env.couple?.startDate = chosenDate
                env.couple?.timezone = timezone
                Task {
                    try? await env.gateway.updateCoupleInfo(coupleId: cid, name: coupleName, startDate: chosenDate, timezone: timezone)
                    env.updateWidgetSnapshot()
                }
            }
        }
    }

    @ViewBuilder
    private var privateNotesSection: some View {
        Section(footer: Text("Ghi chú riêng được khóa ở tầng cơ sở dữ liệu (RLS). Người ấy không thể đọc qua ứng dụng, API, tìm kiếm hay Realtime.")) {
            TextField("Tiêu đề ghi chú riêng", text: $newNoteTitle)
            TextField("Nội dung (ví dụ: ý tưởng quà tặng bất ngờ)", text: $newNoteBody, axis: .vertical)
            Button("Lưu ghi chú riêng") {
                guard let uid = env.activeUserId, !newNoteTitle.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                let note = PrivateNoteItem(id: UUID(), ownerId: uid, title: newNoteTitle, body: newNoteBody, updatedAt: env.clock.now)
                privateNotes.insert(note, at: 0)
                newNoteTitle = ""
                newNoteBody = ""
                Task { try? await env.gateway.savePrivateNote(note) }
            }
        }
        Section("Danh sách ghi chú riêng của bạn") {
            ForEach(privateNotes) { note in
                VStack(alignment: .leading, spacing: 4) {
                    Text(note.title).font(.headline)
                    Text(note.body).font(.subheadline).foregroundStyle(UsTwoTheme.textSecondary)
                }
            }
            .onDelete { offsets in
                for idx in offsets {
                    let id = privateNotes[idx].id
                    Task { try? await env.gateway.deletePrivateNote(id: id) }
                }
                privateNotes.remove(atOffsets: offsets)
            }
        }
    }

    private func loadAll() async {
        guard let couple = env.couple else { return }
        coupleName = couple.relationshipName
        hasStartDate = couple.startDate != nil
        startDate = couple.startDate ?? env.clock.now
        timezone = couple.timezone
        partnerNickname = env.viewerOverrides.partnerNickname ?? ""
        selfPronoun = env.viewerOverrides.selfPronoun ?? ""
        partnerPronoun = env.viewerOverrides.partnerPronoun ?? ""

        ownFields = (try? await env.gateway.fetchOwnProfileFields()) ?? []
        partnerFields = (try? await env.gateway.fetchPartnerSharedFields(coupleId: couple.id)) ?? []
        privateNotes = (try? await env.gateway.fetchPrivateNotes()) ?? []
    }
}
