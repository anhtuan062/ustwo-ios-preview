import SwiftUI

/// T08 (V1.3): Shared Calendar, Shared Lists (Eat/Play/Movie/Gift), Manual Shared Fund (NO bank API),
/// and Weekly/Monthly/Yearly Recap with local image preview & export.
public struct CalendarAndListsView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var tab = 0
    @State private var events: [CalendarEventItem] = []
    @State private var listItems: [SharedListItem] = []
    @State private var fundEntries: [SharedFundEntryItem] = []

    @State private var newEventTitle = ""
    @State private var newEventDate = Date().addingTimeInterval(86400)
    @State private var newListCategory = "eat"
    @State private var newListTitle = ""
    @State private var newFundType = "deposit"
    @State private var newFundAmount = ""
    @State private var newFundNote = ""
    @State private var exportedRecapImage: UIImage?

    private var fundBalanceVnd: Int64 {
        fundEntries.reduce(0) { sum, e in
            sum + (e.entryType == "deposit" ? e.amountVnd : -e.amountVnd)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            Picker("Mục", selection: $tab) {
                Text("Lịch").tag(0)
                Text("Danh sách").tag(1)
                Text("Quỹ chung").tag(2)
                Text("Tổng kết").tag(3)
            }
            .pickerStyle(.segmented)
            .padding(12)

            switch tab {
            case 0: calendarSection
            case 1: listsSection
            case 2: fundSection
            default: recapSection
            }
        }
        .navigationTitle("Lịch, Quỹ & Tổng kết")
        .task { await loadAll() }
    }

    private var calendarSection: some View {
        List {
            Section("Thêm lịch hẹn hoặc khoảng rảnh") {
                TextField("Tên lịch hẹn (VD: Ăn tối thứ 7)", text: $newEventTitle)
                DatePicker("Thời gian", selection: $newEventDate)
                Button("Lưu vào lịch chung") {
                    guard let cid = env.couple?.id, !newEventTitle.isEmpty else { return }
                    let ev = CalendarEventItem(
                        id: UUID(), title: newEventTitle, notes: nil, placeName: nil,
                        startsAt: newEventDate, endsAt: newEventDate.addingTimeInterval(7200),
                        eventKind: "date", rsvpStatus: "pending"
                    )
                    events.append(ev)
                    newEventTitle = ""
                    Task { try? await env.gateway.addCalendarEvent(coupleId: cid, event: ev) }
                }
            }
            Section("Lịch sắp tới") {
                ForEach(events) { ev in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ev.title).font(.headline)
                        Text("\(ev.startsAt.formatted(date: .abbreviated, time: .shortened)) • \(ev.rsvpStatus)")
                            .font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
        }
    }

    private var listsSection: some View {
        List {
            Section("Thêm mục mới") {
                Picker("Danh mục", selection: $newListCategory) {
                    Text("Ăn uống").tag("eat")
                    Text("Đi chơi").tag("play")
                    Text("Phim hay").tag("movie")
                    Text("Quà tặng").tag("gift")
                }
                .pickerStyle(.segmented)
                TextField("Tên quán / phim / món quà...", text: $newListTitle)
                Button("Thêm vào danh sách") {
                    guard let cid = env.couple?.id, !newListTitle.isEmpty else { return }
                    let item = SharedListItem(id: UUID(), category: newListCategory, title: newListTitle, note: nil, isCompleted: false)
                    listItems.insert(item, at: 0)
                    newListTitle = ""
                    Task { try? await env.gateway.upsertSharedListItem(coupleId: cid, item: item) }
                }
            }
            Section("Danh sách chung") {
                ForEach($listItems) { $item in
                    Button {
                        item.isCompleted.toggle()
                        if let cid = env.couple?.id {
                            let updated = item
                            Task { try? await env.gateway.upsertSharedListItem(coupleId: cid, item: updated) }
                        }
                    } label: {
                        HStack {
                            Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(item.isCompleted ? UsTwoTheme.statusOnline : UsTwoTheme.textSecondary)
                            Text(item.title)
                                .strikethrough(item.isCompleted)
                                .foregroundStyle(UsTwoTheme.textPrimary)
                            Spacer()
                            Text(item.category).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var fundSection: some View {
        List {
            Section(footer: Text("Quỹ chung chỉ ghi chép thủ công cho hai người, không kết nối tài khoản ngân hàng hay ví điện tử.")) {
                HStack {
                    Text("Số dư quỹ hiện tại").font(.headline)
                    Spacer()
                    Text("\(fundBalanceVnd.formatted()) đ").font(.title3.weight(.bold)).foregroundStyle(UsTwoTheme.accent)
                }
            }
            Section("Ghi chép thu / chi") {
                Picker("Loại", selection: $newFundType) {
                    Text("Đóng quỹ (+)").tag("deposit")
                    Text("Chi tiêu (-)").tag("expense")
                }
                .pickerStyle(.segmented)
                TextField("Số tiền (VND)", text: $newFundAmount).keyboardType(.numberPad)
                TextField("Ghi chú (VD: Cà phê cuối tuần)", text: $newFundNote)
                Button("Ghi nhận") {
                    guard let cid = env.couple?.id, let uid = env.activeUserId,
                          let amt = Int64(newFundAmount), amt > 0 else { return }
                    let entry = SharedFundEntryItem(
                        id: UUID(), recordedBy: uid, entryType: newFundType,
                        amountVnd: amt, category: "Hẹn hò",
                        note: newFundNote.isEmpty ? nil : newFundNote, entryDate: env.clock.now
                    )
                    fundEntries.insert(entry, at: 0)
                    newFundAmount = ""
                    newFundNote = ""
                    Task { try? await env.gateway.addFundEntry(coupleId: cid, entry: entry) }
                }
            }
            Section("Lịch sử ghi chép") {
                ForEach(fundEntries) { e in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(e.note ?? e.category).font(.subheadline.weight(.medium))
                            Text(e.entryDate.formatted(date: .abbreviated, time: .omitted)).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(e.entryType == "deposit" ? "+" : "-")\(e.amountVnd.formatted()) đ")
                            .foregroundStyle(e.entryType == "deposit" ? UsTwoTheme.statusOnline : UsTwoTheme.statusDanger)
                    }
                }
            }
        }
    }

    private var recapSection: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Tổng kết kỷ niệm (Tuần / Tháng / Năm)").font(.headline)
                    Text("Chỉ tổng hợp từ khoảnh khắc, nhật ký và lịch chung được phép. Tạo ảnh thẻ tổng kết trực tiếp trên máy để xem lại trước khi lưu hoặc chia sẻ.")
                        .font(.caption).foregroundStyle(UsTwoTheme.textSecondary)
                    HStack {
                        statPill(title: "Khoảnh khắc", value: "\(env.moments.count)")
                        statPill(title: "Tin nhắn", value: "\(env.messages.count)")
                        statPill(title: "Lịch hẹn", value: "\(events.count)")
                    }
                    UsTwoPrimaryButton("Tạo ảnh tổng kết để xem trước", systemImage: "photo.artframe") {
                        exportedRecapImage = renderRecapCard()
                    }
                }
                .usTwoCard()

                if let img = exportedRecapImage {
                    VStack(spacing: 10) {
                        Text("Xem trước thẻ tổng kết").font(.headline)
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        ShareLink(item: Image(uiImage: img), preview: SharePreview("Tổng kết UsTwo", image: Image(uiImage: img))) {
                            Label("Chia sẻ hoặc lưu ảnh", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(UsTwoTheme.accent)
                    }
                    .usTwoCard()
                }
            }
            .padding(16)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
    }

    private func statPill(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.bold)).foregroundStyle(UsTwoTheme.accent)
            Text(title).font(.caption2).foregroundStyle(UsTwoTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(UsTwoTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func renderRecapCard() -> UIImage {
        let size = CGSize(width: 1080, height: 1350)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor(red: 0.98, green: 0.965, blue: 0.945, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 54, weight: .bold),
                .foregroundColor: UIColor(red: 0.788, green: 0.478, blue: 0.494, alpha: 1)
            ]
            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 36, weight: .medium),
                .foregroundColor: UIColor(red: 0.25, green: 0.22, blue: 0.22, alpha: 1)
            ]
            (env.couple?.relationshipName ?? "UsTwo").draw(at: CGPoint(x: 80, y: 120), withAttributes: titleAttrs)
            "Tổng kết kỷ niệm của hai đứa".draw(at: CGPoint(x: 80, y: 210), withAttributes: bodyAttrs)
            "• \(env.moments.count) khoảnh khắc đã lưu".draw(at: CGPoint(x: 80, y: 340), withAttributes: bodyAttrs)
            "• \(events.count) lịch hẹn & sự kiện chung".draw(at: CGPoint(x: 80, y: 420), withAttributes: bodyAttrs)
            "• \(listItems.filter(\.isCompleted).count) mục trong danh sách đã hoàn thành".draw(at: CGPoint(x: 80, y: 500), withAttributes: bodyAttrs)
        }
    }

    private func loadAll() async {
        guard let cid = env.couple?.id else { return }
        events = (try? await env.gateway.fetchCalendarEvents(coupleId: cid)) ?? []
        listItems = (try? await env.gateway.fetchSharedLists(coupleId: cid)) ?? []
        fundEntries = (try? await env.gateway.fetchSharedFund(coupleId: cid)) ?? []
    }
}
