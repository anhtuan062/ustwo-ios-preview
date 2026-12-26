import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// M06 — Album ảnh & Bản đồ kỷ niệm (U27–U29 / B03 / B06)
/// - Exact M06 editorial header: serif "Album ảnh", segmented "Ảnh | Địa điểm", 3-column 2pt-gap grid grouped by month.
/// - Real filters applied BEFORE grouping; distinguishes truly empty vs no-match with "Xóa lọc".
/// - Tap photo opens detail viewer (Reply & Save separate) instead of jumping straight to chat.
/// - Explicit Memory Map pin picker via map search / "Dùng vị trí của tôi" (ZERO hardcoded fallback coordinates!).
public struct AlbumAndMemoryMapView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var selectedSection = 0 // 0 = Ảnh, 1 = Địa điểm
    @State private var activeFilter: AlbumFilter = .all
    @State private var columnCount = 3
    @State private var isSelecting = false
    @State private var selectedIds: Set<UUID> = []
    @State private var activeDetailMoment: MomentItem?

    // Memory Map state
    @State private var pins: [MemoryPinItem] = []
    @State private var showAddPin = false
    @State private var mapFilter: String = "all" // all | visited | planned

    enum AlbumFilter: String, CaseIterable, Identifiable {
        case all = "Tất cả"
        case saved = "Đã lưu"
        case fromPartner = "Từ người ấy"
        case fromSelf = "Của mình"
        case widgetAllowed = "Widget"
        var id: String { rawValue }
    }

    private var filteredMoments: [MomentItem] {
        env.moments.filter { m in
            switch activeFilter {
            case .all: return true
            case .saved: return env.savedMomentIds.contains(m.id)
            case .fromPartner: return m.senderId != env.activeUserId
            case .fromSelf: return m.senderId == env.activeUserId
            case .widgetAllowed: return m.allowWidget
            }
        }
    }

    private var groupedByMonth: [(key: String, title: String, items: [MomentItem])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: filteredMoments) { m -> String in
            let comps = cal.dateComponents([.year, .month], from: m.createdAt)
            return String(format: "%04d-%02d", comps.year ?? 2026, comps.month ?? 1)
        }
        return grouped.keys.sorted(by: >).compactMap { key in
            guard let list = grouped[key], let first = list.first else { return nil }
            let comps = cal.dateComponents([.year, .month], from: first.createdAt)
            let nowYear = cal.component(.year, from: env.clock.now)
            let monthNum = comps.month ?? 1
            let yearNum = comps.year ?? nowYear
            let title = yearNum == nowYear ? "Tháng \(monthNum)" : "Tháng \(monthNum), \(yearNum)"
            return (key: key, title: title, items: list.sorted { $0.createdAt > $1.createdAt })
        }
    }

    private var filteredPins: [MemoryPinItem] {
        pins.filter { mapFilter == "all" || $0.status == mapFilter }
    }

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                // Header: Large serif "Album ảnh" + Segmented "Ảnh | Địa điểm" (M06)
                VStack(alignment: .leading, spacing: 14) {
                    Text("Album ảnh")
                        .font(UsTwoTheme.editorialDisplay(30))
                        .foregroundStyle(UsTwoTheme.textPrimary)

                    Picker("Chế độ xem", selection: $selectedSection) {
                        Text("Ảnh").tag(0)
                        Text("Địa điểm").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 12)

                if selectedSection == 0 {
                    albumPhotosView
                } else {
                    memoryMapView
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if selectedSection == 0 {
                    Button {
                        env.navigateToUs(.duoPhoto)
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(UsTwoTheme.textPrimary)
                    }
                    .accessibilityLabel("Tạo Ảnh đôi mới")

                    Button(isSelecting ? "Xong" : "Chọn") {
                        isSelecting.toggle()
                        if !isSelecting { selectedIds.removeAll() }
                    }
                    .foregroundStyle(UsTwoTheme.accent)
                } else {
                    Button {
                        showAddPin = true
                    } label: {
                        Image(systemName: "mappin.and.ellipse")
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    .accessibilityLabel("Thêm địa điểm kỷ niệm")
                }
            }
        }
        .sheet(item: $activeDetailMoment) { moment in
            AlbumMomentDetailSheet(moment: moment)
        }
        .sheet(isPresented: $showAddPin) {
            MemoryPinPickerSheet(
                ownCoordinate: env.locationService.lastOwnFix?.coordinate
            ) { title, note, status, coord in
                guard let cid = env.couple?.id else { return }
                let pin = MemoryPinItem(
                    id: UUID(),
                    title: title,
                    note: note.isEmpty ? nil : note,
                    status: status,
                    latitude: coord.latitude,
                    longitude: coord.longitude,
                    visitedDate: status == "visited" ? env.clock.now : nil
                )
                pins.append(pin)
                Task { try? await env.gateway.addMemoryPin(coupleId: cid, pin: pin) }
            }
        }
        .task {
            if let cid = env.couple?.id {
                pins = (try? await env.gateway.fetchMemoryPins(coupleId: cid)) ?? []
            }
        }
    }

    // MARK: - Album Photos Grid (M06)

    private var albumPhotosView: some View {
        let gridCols = Array(repeating: GridItem(.flexible(), spacing: UsTwoTheme.gridGap), count: columnCount)

        return VStack(spacing: 0) {
            // Subtle filter row + 2/3-col toggle
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AlbumFilter.allCases) { filter in
                            Button {
                                activeFilter = filter
                            } label: {
                                Text(filter == .fromPartner ? "Từ \(env.partnerDisplayLabel)" : filter.rawValue)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(activeFilter == filter ? UsTwoTheme.onAccent : UsTwoTheme.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(activeFilter == filter ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, 16)
                }

                Button {
                    columnCount = (columnCount == 3) ? 2 : 3
                } label: {
                    Image(systemName: columnCount == 3 ? "square.grid.2x2" : "square.grid.3x3")
                        .font(.subheadline)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                        .frame(width: 36, height: 36)
                }
                .padding(.trailing, 12)
                .accessibilityLabel(columnCount == 3 ? "Chuyển sang lưới 2 cột" : "Chuyển sang lưới 3 cột")
            }
            .padding(.bottom, 10)

            if env.moments.isEmpty {
                Spacer()
                UsTwoEmptyStateView(
                    icon: "photo.on.rectangle",
                    title: "Album đang chờ ảnh đầu tiên",
                    subtitle: "Chỉ những ảnh chọn \"Khoảnh khắc\" mới vào đây. Ảnh gửi riêng trong Chat sẽ không tự lưu vào Album.",
                    actionTitle: "Chụp ảnh ngay"
                ) {
                    env.selectedTab = .capture
                }
                Spacer()
            } else if filteredMoments.isEmpty {
                Spacer()
                UsTwoEmptyStateView(
                    icon: "line.3.horizontal.decrease.circle",
                    title: "Không có ảnh khớp bộ lọc",
                    subtitle: "Chưa có khoảnh khắc nào trong mục \"\(activeFilter.rawValue)\".",
                    actionTitle: "Xóa lọc"
                ) {
                    activeFilter = .all
                }
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(groupedByMonth, id: \.key) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(group.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .padding(.horizontal, 16)

                                LazyVGrid(columns: gridCols, spacing: UsTwoTheme.gridGap) {
                                    ForEach(group.items) { moment in
                                        AlbumGridTile(
                                            moment: moment,
                                            isSelecting: isSelecting,
                                            isSelected: selectedIds.contains(moment.id)
                                        ) {
                                            if isSelecting {
                                                if selectedIds.contains(moment.id) {
                                                    selectedIds.remove(moment.id)
                                                } else {
                                                    selectedIds.insert(moment.id)
                                                }
                                            } else {
                                                activeDetailMoment = moment
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
            }

            if isSelecting && !selectedIds.isEmpty {
                HStack {
                    Text("Đã chọn \(selectedIds.count) ảnh")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textPrimary)
                    Spacer()
                    Button("Lưu vào Đã lưu") {
                        for id in selectedIds { env.savedMomentIds.insert(id) }
                        selectedIds.removeAll()
                        isSelecting = false
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UsTwoTheme.accent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(UsTwoTheme.surface)
                .overlay(alignment: .top) { Divider().overlay(UsTwoTheme.divider) }
            }
        }
    }

    // MARK: - Memory Map View (U29 / B03)

    private var memoryMapView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                filterChip(title: "Tất cả (\(pins.count))", tag: "all")
                filterChip(title: "Đã đến (\(pins.filter { $0.status == "visited" }.count))", tag: "visited")
                filterChip(title: "Dự định (\(pins.filter { $0.status == "planned" }.count))", tag: "planned")
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            Map {
                ForEach(filteredPins) { pin in
                    Marker(
                        pin.title,
                        systemImage: pin.status == "visited" ? "heart.fill" : "bookmark.fill",
                        coordinate: CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
                    )
                    .tint(pin.status == "visited" ? UsTwoTheme.accent : UsTwoTheme.honey)
                }
            }
            .mapStyle(.standard(elevation: .flat))
            .frame(maxHeight: .infinity)

            if pins.isEmpty {
                HStack {
                    Text("Chạm nút ghim góc trên để đánh dấu nơi hai đứa từng đến hoặc muốn đi.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    Spacer()
                    Button("Thêm ghim") { showAddPin = true }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoTheme.accent)
                }
                .padding(14)
                .background(UsTwoTheme.surface)
                .overlay(alignment: .top) { Divider().overlay(UsTwoTheme.divider) }
            }
        }
    }

    private func filterChip(title: String, tag: String) -> some View {
        Button {
            mapFilter = tag
        } label: {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(mapFilter == tag ? UsTwoTheme.onAccent : UsTwoTheme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(mapFilter == tag ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct AlbumGridTile: View {
    @Environment(AppEnvironment.self) private var env
    let moment: MomentItem
    let isSelecting: Bool
    let isSelected: Bool
    let onTap: () -> Void
    @State private var loadedData: Data?

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .topTrailing) {
                GeometryReader { geo in
                    Group {
                        if let data = loadedData ?? moment.localThumbnailData ?? env.mediaCache[moment.mediaId],
                           let uiImage = UIImage(data: data) {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.width)
                                .clipped()
                        } else {
                            ZStack {
                                UsTwoTheme.surfaceElevated
                                Image(systemName: "photo")
                                    .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.6))
                            }
                            .frame(width: geo.size.width, height: geo.size.width)
                        }
                    }
                }
                .aspectRatio(1, contentMode: .fit)

                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.body)
                        .foregroundStyle(isSelected ? UsTwoTheme.accent : .white)
                        .padding(6)
                }
            }
        }
        .buttonStyle(.plain)
        .task(id: moment.mediaId) {
            if loadedData == nil && moment.localThumbnailData == nil {
                loadedData = await env.loadMediaData(mediaId: moment.mediaId)
            }
        }
    }
}

private struct AlbumMomentDetailSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let moment: MomentItem
    @State private var imageData: Data?
    @State private var savedToJournalBanner = false

    var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let data = imageData ?? moment.localThumbnailData ?? env.mediaCache[moment.mediaId],
                           let img = UIImage(data: data) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(UsTwoTheme.surfaceElevated)
                                .frame(height: 280)
                                .overlay { ProgressView() }
                        }

                        let sender = moment.senderId == env.activeUserId ? env.selfDisplayLabel : env.partnerDisplayLabel
                        HStack {
                            Text("\(sender) · \(moment.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            Spacer()
                            Button {
                                env.toggleSaveMoment(moment)
                            } label: {
                                Image(systemName: env.savedMomentIds.contains(moment.id) ? "bookmark.fill" : "bookmark")
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .frame(width: 36, height: 36)
                            }
                        }

                        if let styled = StyledCaption.parse(moment.caption) {
                            Text(styled.text)
                                .font(UsTwoTheme.editorialBody(18))
                                .foregroundStyle(UsTwoTheme.textPrimary)
                        }

                        if savedToJournalBanner {
                            Text("Đã thêm vào Nhật ký chung.")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.sage)
                        }

                        HStack(spacing: 10) {
                            Button {
                                dismiss()
                                env.replyToMoment(moment)
                            } label: {
                                Text("Trả lời trong Chat")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.onAccent)
                                    .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                    .background(UsTwoTheme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }

                            Button {
                                Task { await saveToJournal() }
                            } label: {
                                Text("Lưu vào Nhật ký")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.textPrimary)
                                    .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                                    .background(UsTwoTheme.surfaceElevated)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                        .padding(.top, 6)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Khoảnh khắc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .task {
                if imageData == nil {
                    imageData = await env.loadMediaData(mediaId: moment.mediaId)
                }
            }
        }
    }

    private func saveToJournal() async {
        guard let cid = env.couple?.id, let uid = env.activeUserId else { return }
        let entry = JournalEntryItem(
            id: UUID(),
            authorId: uid,
            title: moment.caption ?? "Khoảnh khắc đáng nhớ",
            entryDate: moment.createdAt,
            body: moment.caption ?? "Lưu từ Album ảnh của hai đứa.",
            mediaId: moment.mediaId,
            placeName: nil,
            isReference: true
        )
        try? await env.gateway.saveJournalEntry(coupleId: cid, entry: entry)
        savedToJournalBanner = true
    }
}

/// Explicit coordinate picker for Memory Map — ZERO hardcoded fallback coordinates (B03 / U29).
private struct MemoryPinPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let ownCoordinate: CLLocationCoordinate2D?
    let onSave: (String, String, String, CLLocationCoordinate2D) -> Void

    @State private var title = ""
    @State private var note = ""
    @State private var status = "visited"
    @State private var searchQuery = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var pickedCoordinate: CLLocationCoordinate2D?
    @State private var pickedAddress: String?
    @State private var searchError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin kỷ niệm") {
                    TextField("Tên địa điểm kỷ niệm", text: $title)
                    TextField("Ghi chú ngắn (tùy chọn)", text: $note)
                    Picker("Trạng thái", selection: $status) {
                        Text("Đã cùng nhau đến").tag("visited")
                        Text("Dự định sẽ đi").tag("planned")
                    }
                    .pickerStyle(.segmented)
                }

                Section(header: Text("Chọn tọa độ trên bản đồ"), footer: Text("Địa điểm kỷ niệm chỉ do bạn chủ động chọn, không tự suy ra từ lịch sử vị trí.")) {
                    HStack {
                        TextField("Tìm tên quán, đường, quận...", text: $searchQuery)
                            .submitLabel(.search)
                            .onSubmit { Task { await performSearch() } }
                        Button("Tìm") { Task { await performSearch() } }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoTheme.accent)
                    }

                    if let ownCoordinate {
                        Button {
                            pickedCoordinate = ownCoordinate
                            pickedAddress = "Vị trí hiện tại của bạn"
                            searchResults = []
                        } label: {
                            Label("Dùng vị trí hiện tại của tôi", systemImage: "location")
                                .foregroundStyle(UsTwoTheme.accent)
                        }
                    }

                    if let searchError {
                        Text(searchError).font(.caption).foregroundStyle(UsTwoTheme.statusDanger)
                    }

                    ForEach(searchResults, id: \.self) { item in
                        Button {
                            pickedCoordinate = item.placemark.coordinate
                            pickedAddress = item.name ?? item.placemark.title
                            if title.isEmpty { title = item.name ?? "" }
                            searchResults = []
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name ?? "Địa điểm").font(.subheadline.weight(.medium)).foregroundStyle(UsTwoTheme.textPrimary)
                                if let sub = item.placemark.title {
                                    Text(sub).font(.caption).foregroundStyle(UsTwoTheme.textSecondary).lineLimit(1)
                                }
                            }
                        }
                    }

                    if let coord = pickedCoordinate {
                        HStack {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(UsTwoTheme.sage)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pickedAddress ?? "Đã chọn tọa độ").font(.subheadline.weight(.medium))
                                Text(String(format: "%.4f, %.4f", coord.latitude, coord.longitude))
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                    } else {
                        Text("Hãy tìm địa điểm hoặc chọn vị trí hiện tại để lưu ghim.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }
                }
            }
            .navigationTitle("Thêm địa điểm kỷ niệm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Hủy") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        guard let coord = pickedCoordinate, !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        onSave(title.trimmingCharacters(in: .whitespaces), note.trimmingCharacters(in: .whitespaces), status, coord)
                        dismiss()
                    }
                    .disabled(pickedCoordinate == nil || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func performSearch() async {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searchError = nil
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = q
        do {
            let resp = try await MKLocalSearch(request: req).start()
            searchResults = Array(resp.mapItems.prefix(5))
            if searchResults.isEmpty {
                searchError = "Không tìm thấy địa điểm khớp từ khóa."
            }
        } catch {
            searchError = "Không tìm được lúc này. Bạn có thể chọn vị trí hiện tại."
        }
    }
}
