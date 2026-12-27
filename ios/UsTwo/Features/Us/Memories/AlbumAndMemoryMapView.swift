import AVFoundation
import AVKit
import CoreLocation
import MapKit
import PhotosUI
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
    @State private var searchText = ""
    @State private var columnCount = 3
    @State private var isSelecting = false
    @State private var selectedIds: Set<UUID> = []
    @State private var activeDetailMoment: MomentItem?

    // Memory Map state
    @State private var pins: [MemoryPinItem] = []
    @State private var pinPhotoDataById: [UUID: Data] = [:]
    @State private var activeDetailPin: MemoryPinItem?
    @State private var showAddPin = false
    @State private var mapFilter: String = "all" // all | visited | planned
    @State private var pinSaveError: String?

    enum AlbumFilter: String, Identifiable {
        case all = "Tất cả"
        case videos = "Video"
        case fromPartner = "Từ người ấy"
        case fromSelf = "Của mình"
        case widgetAllowed = "Widget"
        var id: String { rawValue }
    }

    private var filteredMoments: [MomentItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return env.moments.filter { m in
            let matchesFilter: Bool
            switch activeFilter {
            case .all: matchesFilter = true
            case .videos:
                if let data = m.localThumbnailData ?? env.mediaCache[m.mediaId] {
                    matchesFilter = CameraMediaProcessor.isMP4VideoData(data)
                } else {
                    matchesFilter = false
                }
            case .fromPartner: matchesFilter = m.senderId != env.activeUserId
            case .fromSelf: matchesFilter = m.senderId == env.activeUserId
            case .widgetAllowed: matchesFilter = m.allowWidget
            }
            guard matchesFilter, !query.isEmpty else { return matchesFilter }

            let components = Calendar.current.dateComponents([.month, .year], from: m.createdAt)
            let month = components.month ?? 0
            let year = components.year ?? 0
            let senderLabel = m.senderId == env.activeUserId ? "của mình" : "từ người ấy"
            let searchableValues = [
                m.caption ?? "",
                senderLabel,
                "tháng \(month) \(year)",
                "\(month)/\(year)",
                String(year)
            ]
            return searchableValues.contains {
                $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    private var secondaryFilterTitle: String {
        switch activeFilter {
        case .fromPartner: return "Người ấy"
        case .fromSelf: return "Của mình"
        case .widgetAllowed: return "Widget"
        case .all, .videos: return "Lọc thêm"
        }
    }

    private var isSecondaryAlbumFilterActive: Bool {
        switch activeFilter {
        case .fromPartner, .fromSelf, .widgetAllowed: return true
        case .all, .videos: return false
        }
    }

    private func albumFilterChip(title: String, filter: AlbumFilter) -> some View {
        Button {
            activeFilter = filter
        } label: {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(activeFilter == filter ? UsTwoTheme.onAccent : UsTwoTheme.textSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(activeFilter == filter ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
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
        .sheet(item: $activeDetailPin) { pin in
            MemoryPinDetailSheet(
                pin: pin,
                initialPhotoData: pinPhotoDataById[pin.id],
                onPhotoUpdated: { updatedMediaId, updatedData in
                    if let idx = pins.firstIndex(where: { $0.id == pin.id }) {
                        pins[idx].mediaId = updatedMediaId
                    }
                    if let updatedData {
                        pinPhotoDataById[pin.id] = updatedData
                    }
                },
                onPinUpdated: { updatedPin in
                    if let idx = pins.firstIndex(where: { $0.id == updatedPin.id }) {
                        pins[idx] = updatedPin
                    }
                },
                onDeleted: {
                    pins.removeAll { $0.id == pin.id }
                    pinPhotoDataById.removeValue(forKey: pin.id)
                }
            )
        }
        .sheet(isPresented: $showAddPin) {
            MemoryPinPickerSheet(
                ownCoordinate: env.locationService.lastOwnFix?.coordinate
            ) { title, note, status, coord, mediaId, localPhotoData in
                guard let cid = env.couple?.id else { return }
                let pin = MemoryPinItem(
                    id: UUID(),
                    title: title,
                    note: note.isEmpty ? nil : note,
                    status: status,
                    latitude: coord.latitude,
                    longitude: coord.longitude,
                    visitedDate: status == "visited" ? env.clock.now : nil,
                    mediaId: mediaId
                )
                pins.insert(pin, at: 0)
                if let localPhotoData {
                    pinPhotoDataById[pin.id] = localPhotoData
                }
                pinSaveError = nil
                Task {
                    do {
                        try await env.gateway.addMemoryPin(coupleId: cid, pin: pin)
                    } catch {
                        pins.removeAll { $0.id == pin.id }
                        pinPhotoDataById.removeValue(forKey: pin.id)
                        pinSaveError = "Chưa lưu được ghim kỷ niệm: \(error.localizedDescription)"
                    }
                }
            }
        }
        .task {
            await reloadMemoryPinsAndPhotos()
        }
    }

    // MARK: - Album Photos Grid (M06)

    private var albumPhotosView: some View {
        let gridCols = Array(repeating: GridItem(.flexible(), spacing: UsTwoTheme.gridGap), count: columnCount)

        return VStack(spacing: 0) {
            VStack(spacing: 9) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(UsTwoTheme.textSecondary)
                    TextField("Tìm chú thích, tháng, năm", text: $searchText)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Tìm ảnh theo chú thích, tháng hoặc năm")
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.75))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Xóa nội dung tìm kiếm")
                    }
                }
                .padding(.horizontal, 11)
                .frame(height: 39)
                .background(UsTwoTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 16)

                HStack(spacing: 7) {
                    albumFilterChip(title: "Tất cả", filter: .all)
                    albumFilterChip(title: "Video", filter: .videos)

                    Menu {
                        Button {
                            activeFilter = .fromSelf
                        } label: {
                            if activeFilter == .fromSelf { Label("Ảnh của mình", systemImage: "checkmark") }
                            else { Text("Ảnh của mình") }
                        }
                        Button {
                            activeFilter = .fromPartner
                        } label: {
                            if activeFilter == .fromPartner { Label("Ảnh từ người ấy", systemImage: "checkmark") }
                            else { Text("Ảnh từ người ấy") }
                        }
                        Button {
                            activeFilter = .widgetAllowed
                        } label: {
                            if activeFilter == .widgetAllowed { Label("Cho phép Widget", systemImage: "checkmark") }
                            else { Text("Cho phép Widget") }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.3")
                            Text(secondaryFilterTitle)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isSecondaryAlbumFilterActive ? UsTwoTheme.onAccent : UsTwoTheme.textSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(isSecondaryAlbumFilterActive ? UsTwoTheme.accent : UsTwoTheme.surfaceElevated)
                        .clipShape(Capsule())
                    }
                    .accessibilityLabel("Lọc ảnh theo người gửi hoặc Widget")

                    Spacer(minLength: 0)

                    Button {
                        columnCount = (columnCount == 3) ? 2 : 3
                    } label: {
                        Image(systemName: columnCount == 3 ? "square.grid.2x2" : "square.grid.3x3")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .frame(width: 34, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(columnCount == 3 ? "Chuyển sang lưới 2 cột" : "Chuyển sang lưới 3 cột")
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 9)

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
                    title: searchText.isEmpty ? "Không có ảnh khớp bộ lọc" : "Không tìm thấy khoảnh khắc",
                    subtitle: searchText.isEmpty
                        ? "Thử chọn một bộ lọc khác."
                        : "Không có ảnh phù hợp với “\(searchText)”.",
                    actionTitle: searchText.isEmpty ? "Xóa lọc" : "Xóa tìm kiếm"
                ) {
                    if searchText.isEmpty {
                        activeFilter = .all
                    } else {
                        searchText = ""
                    }
                }
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(groupedByMonth, id: \.key) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(group.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                    Spacer()
                                    Text("\(group.items.count) khoảnh khắc")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(UsTwoTheme.textSecondary.opacity(0.8))
                                }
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

    // MARK: - Memory Map View (Unified Vietnam / Google Maps + Couple Photo Pins)

    private var memoryMapView: some View {
        VStack(spacing: 0) {
            if let pinSaveError {
                HStack {
                    Text(pinSaveError)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                    Spacer()
                    Button("Đóng") { self.pinSaveError = nil }
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }

            HStack(spacing: 8) {
                filterChip(title: "Tất cả (\(pins.count))", tag: "all")
                filterChip(title: "Đã đến (\(pins.filter { $0.status == "visited" }.count))", tag: "visited")
                filterChip(title: "Dự định (\(pins.filter { $0.status == "planned" }.count))", tag: "planned")
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            #if USTWO_PREVIEW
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
            #else
            let payloads = filteredPins.map { pin in
                VietnamMemoryPinsWebMapView.MemoryPinPayload(
                    id: pin.id,
                    lat: pin.latitude,
                    lng: pin.longitude,
                    title: pin.title,
                    status: pin.status,
                    photoBase64: pinPhotoDataById[pin.id]?.base64EncodedString()
                )
            }
            VietnamMemoryPinsWebMapView(
                googleMapsApiKey: env.googleMapsApiKey,
                pins: payloads
            ) { tappedId in
                if let found = pins.first(where: { $0.id == tappedId }) {
                    UsTwoHaptics.light()
                    activeDetailPin = found
                }
            }
            .frame(maxHeight: .infinity)
            #endif

            // Bottom photo-card strip of pinned couple places
            if filteredPins.isEmpty {
                HStack {
                    Text("Chạm nút ghim góc trên để đánh dấu địa điểm kèm ảnh kỷ niệm của hai đứa.")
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
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(filteredPins) { pin in
                            Button {
                                UsTwoHaptics.light()
                                activeDetailPin = pin
                            } label: {
                                HStack(spacing: 10) {
                                    Group {
                                        if let data = pinPhotoDataById[pin.id], let img = UIImage(data: data) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                        } else {
                                            ZStack {
                                                UsTwoTheme.accentSoft
                                                Image(systemName: pin.status == "visited" ? "heart.fill" : "bookmark.fill")
                                                    .font(.subheadline)
                                                    .foregroundStyle(pin.status == "visited" ? UsTwoTheme.accent : UsTwoTheme.honey)
                                            }
                                        }
                                    }
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(pin.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.textPrimary)
                                            .lineLimit(1)
                                        Text(pin.note?.isEmpty == false ? pin.note! : (pin.status == "visited" ? "Đã cùng nhau đến" : "Dự định sẽ đi"))
                                            .font(.caption)
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: 140, alignment: .leading)
                                }
                                .padding(8)
                                .background(UsTwoTheme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .background(UsTwoTheme.background)
                .overlay(alignment: .top) { Divider().overlay(UsTwoTheme.divider) }
            }
        }
    }

    private func reloadMemoryPinsAndPhotos() async {
        guard let cid = env.couple?.id else { return }
        let fetched = (try? await env.gateway.fetchMemoryPins(coupleId: cid)) ?? []
        pins = fetched
        for pin in fetched {
            guard let mid = pin.mediaId, pinPhotoDataById[pin.id] == nil else { continue }
            if let data = await env.loadMediaData(mediaId: mid) {
                // Compress small thumbnail for snappy WebView marker rendering
                if let img = UIImage(data: data),
                   let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: data, maxDimension: 220, quality: 0.72) {
                    pinPhotoDataById[pin.id] = processed.thumbnailJpegData
                    _ = img
                } else {
                    pinPhotoDataById[pin.id] = data
                }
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
    @State private var videoPoster: UIImage?
    @State private var isVideo = false

    private var activeData: Data? {
        loadedData ?? moment.localThumbnailData ?? env.mediaCache[moment.mediaId]
    }

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .topTrailing) {
                GeometryReader { geo in
                    ZStack(alignment: .bottomLeading) {
                        if isVideo {
                            if let poster = videoPoster {
                                Image(uiImage: poster)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.width)
                                    .clipped()
                            } else {
                                Color.black.opacity(0.84)
                                    .frame(width: geo.size.width, height: geo.size.width)
                            }
                            HStack(spacing: 3) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("Video")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.62))
                            .clipShape(Capsule())
                            .padding(6)
                        } else if let data = activeData, let uiImage = UIImage(data: data) {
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
            var resolved = moment.localThumbnailData ?? env.mediaCache[moment.mediaId]
            if resolved == nil {
                resolved = await env.loadMediaData(mediaId: moment.mediaId)
            }
            loadedData = resolved
            if let data = resolved, CameraMediaProcessor.isMP4VideoData(data) {
                isVideo = true
                if let thumb = CameraMediaProcessor.extractVideoThumbnailData(fromMP4Data: data, maxDimension: 360) {
                    videoPoster = UIImage(data: thumb)
                }
            } else {
                isVideo = false
                videoPoster = nil
            }
        }
    }
}

private struct AlbumMomentDetailSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let moment: MomentItem
    @State private var imageData: Data?
    @State private var videoPlayer: AVPlayer?
    @State private var savedToJournalBanner = false
    @State private var saveError: String?
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false

    var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let player = videoPlayer {
                            VideoPlayer(player: player)
                                .aspectRatio(1, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .onAppear {
                                    let session = AVAudioSession.sharedInstance()
                                    try? session.setCategory(.playback, mode: .moviePlayback)
                                    try? session.setActive(true)
                                    player.play()
                                }
                                .onDisappear { player.pause() }
                                .onAppear { player.play() }
                                .onDisappear { player.pause() }
                        } else if let data = imageData ?? moment.localThumbnailData ?? env.mediaCache[moment.mediaId],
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

                        if let saveError {
                            Text(saveError)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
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
                if moment.senderId == env.activeUserId {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            UsTwoHaptics.light()
                            showDeleteConfirm = true
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }
                        .disabled(isDeleting)
                        .accessibilityLabel("Xóa ảnh khỏi Album")
                    }
                }
            }
            .confirmationDialog("Xóa khoảnh khắc này?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Xóa vĩnh viễn", role: .destructive) {
                    Task {
                        isDeleting = true
                        defer { isDeleting = false }
                        do {
                            try await env.deleteMoment(moment)
                            UsTwoHaptics.success()
                            dismiss()
                        } catch {
                            saveError = "Chưa xóa được khoảnh khắc: \(error.localizedDescription)"
                        }
                    }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("Ảnh này sẽ bị gỡ khỏi Album, Khoảnh khắc và Widget của cả hai.")
            }
            .task(id: moment.mediaId) {
                var data = moment.localThumbnailData ?? env.mediaCache[moment.mediaId]
                if data == nil {
                    data = await env.loadMediaData(mediaId: moment.mediaId)
                }
                imageData = data
                if let data, CameraMediaProcessor.isMP4VideoData(data) {
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("ustwo_media_\(moment.mediaId.uuidString.lowercased()).mp4")
                    if !FileManager.default.fileExists(atPath: url.path) {
                        try? data.write(to: url, options: .atomic)
                    }
                    if FileManager.default.fileExists(atPath: url.path) {
                        videoPlayer = AVPlayer(url: url)
                    }
                }
            }
            .onDisappear {
                videoPlayer?.pause()
                videoPlayer = nil
            }
        }
    }

    private func saveToJournal() async {
        guard let cid = env.couple?.id, let uid = env.activeUserId else { return }
        let cleanCaption = StyledCaption.parse(moment.caption)?.text
        let entry = JournalEntryItem(
            id: UUID(),
            authorId: uid,
            title: cleanCaption ?? "Khoảnh khắc đáng nhớ",
            entryDate: moment.createdAt,
            body: cleanCaption ?? "Lưu từ Album ảnh của hai đứa.",
            mediaId: moment.mediaId,
            placeName: nil,
            isReference: true
        )
        do {
            try await env.gateway.saveJournalEntry(coupleId: cid, entry: entry)
            saveError = nil
            savedToJournalBanner = true
            UsTwoHaptics.success()
        } catch {
            saveError = "Chưa lưu được vào Nhật ký: \(error.localizedDescription)"
        }
    }
}

/// Memory Pin Detail Sheet: displays full photo of the couple at this place, allows adding/changing photo, and Google Maps directions.
private struct MemoryPinDetailSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let pin: MemoryPinItem
    let initialPhotoData: Data?
    let onPhotoUpdated: (UUID?, Data?) -> Void
    let onPinUpdated: (MemoryPinItem) -> Void
    let onDeleted: () -> Void

    @State private var fullPhotoData: Data?
    @State private var pickerItem: PhotosPickerItem?
    @State private var isUploading = false
    @State private var isDeleting = false
    @State private var showDeleteConfirm = false
    @State private var isEditingMeta = false
    @State private var editTitle = ""
    @State private var editNote = ""
    @State private var editStatus = "visited"
    @State private var isSavingMeta = false
    @State private var displayPin: MemoryPinItem?
    @State private var errorMessage: String?

    private var currentPin: MemoryPinItem {
        displayPin ?? pin
    }

    var body: some View {
        NavigationStack {
            ZStack {
                UsTwoTheme.background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        if let data = fullPhotoData ?? initialPhotoData, let img = UIImage(data: data) {
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .frame(height: 280)
                                .overlay {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                }
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else {
                            ZStack {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(UsTwoTheme.surfaceElevated)
                                    .frame(height: 180)
                                VStack(spacing: 8) {
                                    Image(systemName: "photo.on.rectangle.angled")
                                        .font(.title2)
                                        .foregroundStyle(UsTwoTheme.accent)
                                    Text("Chưa có ảnh kỷ niệm của hai đứa tại đây")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                            }
                        }

                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            HStack(spacing: 8) {
                                if isUploading {
                                    ProgressView().tint(UsTwoTheme.accent)
                                } else {
                                    Image(systemName: "camera.fill")
                                }
                                Text(isUploading ? "Đang tải ảnh lên..." : ((fullPhotoData ?? initialPhotoData) != nil ? "Đổi ảnh kỷ niệm tại đây" : "Thêm ảnh hai đứa tại đây"))
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(UsTwoTheme.accent)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(UsTwoTheme.accentSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .disabled(isUploading)

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }

                        if isEditingMeta {
                            VStack(alignment: .leading, spacing: 10) {
                                TextField("Tên địa điểm kỷ niệm", text: $editTitle)
                                    .font(.body.weight(.semibold))
                                    .padding(10)
                                    .background(UsTwoTheme.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                                TextField("Ghi chú kỷ niệm", text: $editNote, axis: .vertical)
                                    .lineLimit(2...4)
                                    .padding(10)
                                    .background(UsTwoTheme.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(UsTwoTheme.divider, lineWidth: 1))

                                Picker("Trạng thái", selection: $editStatus) {
                                    Text("Đã cùng nhau đến").tag("visited")
                                    Text("Dự định sẽ đi").tag("planned")
                                }
                                .pickerStyle(.segmented)

                                HStack(spacing: 10) {
                                    Button("Hủy") {
                                        isEditingMeta = false
                                    }
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(UsTwoTheme.surfaceElevated)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                    Button(isSavingMeta ? "Đang lưu" : "Lưu thay đổi") {
                                        Task { await saveEditedMeta() }
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.onAccent)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(UsTwoTheme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .disabled(isSavingMeta || editTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                                }
                            }
                            .usTwoCard(cornerRadius: 14, padding: 14)
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(currentPin.title)
                                        .font(UsTwoTheme.editorialTitle(24))
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                    Spacer()
                                    Text(currentPin.status == "visited" ? "Đã đến" : "Dự định")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(currentPin.status == "visited" ? UsTwoTheme.accent : UsTwoTheme.honey)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(UsTwoTheme.surfaceElevated)
                                        .clipShape(Capsule())
                                }

                                if let date = currentPin.visitedDate {
                                    Text("Ngày lưu: \(date.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }

                                if let note = currentPin.note, !note.isEmpty {
                                    Text(note)
                                        .font(.body)
                                        .foregroundStyle(UsTwoTheme.textPrimary)
                                        .padding(.top, 4)
                                }
                            }
                        }

                        UsTwoPrimaryButton("Chỉ đường (Google Maps)") {
                            openInGoogleMaps(lat: pin.latitude, lng: pin.longitude)
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Địa điểm kỷ niệm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        UsTwoHaptics.light()
                        editTitle = currentPin.title
                        editNote = currentPin.note ?? ""
                        editStatus = currentPin.status
                        isEditingMeta.toggle()
                    } label: {
                        Image(systemName: "pencil")
                            .foregroundStyle(UsTwoTheme.accent)
                    }
                    .accessibilityLabel("Sửa địa điểm kỷ niệm")

                    Button {
                        UsTwoHaptics.light()
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                    .disabled(isDeleting)
                    .accessibilityLabel("Xóa địa điểm kỷ niệm")
                }
            }
            .confirmationDialog("Xóa địa điểm kỷ niệm này?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Xóa", role: .destructive) {
                    Task { await deletePin() }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("\"\(pin.title)\" sẽ bị xóa khỏi Bản đồ kỷ niệm.")
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task { await uploadNewPinPhoto(item: item) }
            }
            .task {
                if let mid = pin.mediaId {
                    fullPhotoData = await env.loadMediaData(mediaId: mid)
                }
            }
        }
    }

    private func uploadNewPinPhoto(item: PhotosPickerItem) async {
        guard let coupleId = env.couple?.id else { return }
        isUploading = true
        errorMessage = nil
        defer { isUploading = false; pickerItem = nil }
        guard let raw = try? await item.loadTransferable(type: Data.self),
              let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: raw) else {
            errorMessage = "Không đọc được ảnh này."
            return
        }
        do {
            let mediaId = try await env.gateway.reserveAndUploadMedia(
                coupleId: coupleId,
                kind: "photo",
                mimeType: "image/jpeg",
                data: processed.fullJpegData,
                thumbnailData: processed.thumbnailJpegData,
                durationSeconds: nil,
                isOneTime: false,
                unlockAt: nil
            )
            try await env.gateway.updateMemoryPinMedia(pinId: pin.id, mediaId: mediaId)
            env.mediaCache[mediaId] = processed.fullJpegData
            fullPhotoData = processed.fullJpegData
            onPhotoUpdated(mediaId, processed.thumbnailJpegData)
            UsTwoHaptics.success()
        } catch {
            errorMessage = "Chưa lưu được ảnh: \(error.localizedDescription)"
        }
    }

    private func saveEditedMeta() async {
        guard let cid = env.couple?.id else { return }
        let trimmedTitle = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        isSavingMeta = true
        errorMessage = nil
        defer { isSavingMeta = false }

        let trimmedNote = editNote.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = currentPin
        updated.title = trimmedTitle
        updated.note = trimmedNote.isEmpty ? nil : trimmedNote
        updated.status = editStatus
        if editStatus == "visited" && updated.visitedDate == nil {
            updated.visitedDate = env.clock.now
        }
        do {
            try await env.gateway.addMemoryPin(coupleId: cid, pin: updated)
            displayPin = updated
            onPinUpdated(updated)
            isEditingMeta = false
            UsTwoHaptics.success()
        } catch {
            errorMessage = "Chưa lưu được thay đổi: \(error.localizedDescription)"
        }
    }

    private func deletePin() async {
        isDeleting = true
        errorMessage = nil
        defer { isDeleting = false }
        do {
            try await env.gateway.deleteMemoryPin(id: pin.id)
            onDeleted()
            UsTwoHaptics.success()
            dismiss()
        } catch {
            errorMessage = "Chưa xóa được địa điểm: \(error.localizedDescription)"
        }
    }

    private func openInGoogleMaps(lat: Double, lng: Double) {
        if let appURL = URL(string: "comgooglemaps://?daddr=\(lat),\(lng)&directionsmode=driving"),
           UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
        } else if let webURL = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(lat),\(lng)") {
            UIApplication.shared.open(webURL)
        }
    }
}

/// Explicit coordinate + couple photo picker for Memory Map — ZERO hardcoded fallback coordinates (B03 / U29).
private struct MemoryPinPickerSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let ownCoordinate: CLLocationCoordinate2D?
    let onSave: (String, String, String, CLLocationCoordinate2D, UUID?, Data?) -> Void

    @State private var title = ""
    @State private var note = ""
    @State private var status = "visited"
    @State private var searchQuery = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var searchTask: Task<Void, Never>?
    @State private var isSearching = false
    @State private var pickedCoordinate: CLLocationCoordinate2D?
    @State private var pickedAddress: String?
    @State private var searchError: String?

    // Couple photo at this place (from Library OR existing Album moment)
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var pickedLibraryData: Data?
    @State private var pickedExistingMomentMediaId: UUID?
    @State private var isSaving = false
    @State private var saveError: String?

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

                Section("Ảnh kỷ niệm của hai đứa tại đây") {
                    PhotosPicker(selection: $photoPickerItem, matching: .images) {
                        HStack(spacing: 12) {
                            if let data = pickedLibraryData, let img = UIImage(data: data) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else if let mid = pickedExistingMomentMediaId, let data = env.mediaCache[mid], let img = UIImage(data: data) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(UsTwoTheme.accentSoft)
                                        .frame(width: 56, height: 56)
                                    Image(systemName: "photo.badge.plus")
                                        .foregroundStyle(UsTwoTheme.accent)
                                }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pickedLibraryData != nil || pickedExistingMomentMediaId != nil ? "Đổi ảnh kỷ niệm" : "Chọn ảnh từ thư viện iPhone")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoTheme.accent)
                                Text("Ảnh sẽ hiển thị ngay trên bản đồ địa điểm")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                        }
                    }

                    if !env.moments.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Hoặc chọn nhanh từ Album chung")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(env.moments.prefix(12))) { m in
                                        let selected = pickedExistingMomentMediaId == m.mediaId && pickedLibraryData == nil
                                        Button {
                                            pickedLibraryData = nil
                                            pickedExistingMomentMediaId = m.mediaId
                                        } label: {
                                            MomentImageView(moment: m)
                                                .frame(width: 52, height: 52)
                                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                        .stroke(selected ? UsTwoTheme.accent : Color.clear, lineWidth: 2.5)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }

                Section(header: Text("Chọn tọa độ trên bản đồ"), footer: Text("Địa điểm kỷ niệm chỉ do bạn chủ động chọn, không tự suy ra từ lịch sử vị trí.")) {
                    HStack {
                        TextField("Tìm tên quán, đường, quận...", text: $searchQuery)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .accessibilityLabel("Nhập địa điểm để xem gợi ý")
                        if isSearching {
                            ProgressView()
                                .controlSize(.small)
                        } else if !searchQuery.isEmpty {
                            Button {
                                searchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Xóa địa điểm đang tìm")
                        }
                    }
                    if searchResults.isEmpty && searchError == nil && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
                        Text("Gợi ý sẽ hiện khi bạn nhập ít nhất 2 ký tự.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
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
                    if let saveError {
                        Text(saveError).font(.caption).foregroundStyle(UsTwoTheme.statusDanger)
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
                    Button(isSaving ? "Đang lưu..." : "Lưu") {
                        Task { await commitPin() }
                    }
                    .disabled(isSaving || pickedCoordinate == nil || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onChange(of: photoPickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        pickedLibraryData = data
                        pickedExistingMomentMediaId = nil
                    }
                    photoPickerItem = nil
                }
            }
            .onChange(of: searchQuery) { _, query in
                schedulePlaceSearch(for: query)
            }
            .onDisappear {
                searchTask?.cancel()
            }
        }
    }

    private func commitPin() async {
        guard let coord = pickedCoordinate else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        guard !trimmedTitle.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }

        var finalMediaId: UUID? = pickedExistingMomentMediaId
        var thumbData: Data? = pickedExistingMomentMediaId.flatMap { env.mediaCache[$0] }

        if let raw = pickedLibraryData,
           let coupleId = env.couple?.id,
           let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: raw) {
            do {
                let uploadedId = try await env.gateway.reserveAndUploadMedia(
                    coupleId: coupleId,
                    kind: "photo",
                    mimeType: "image/jpeg",
                    data: processed.fullJpegData,
                    thumbnailData: processed.thumbnailJpegData,
                    durationSeconds: nil,
                    isOneTime: false,
                    unlockAt: nil
                )
                finalMediaId = uploadedId
                env.mediaCache[uploadedId] = processed.fullJpegData
                thumbData = processed.thumbnailJpegData
                saveError = nil
            } catch {
                saveError = "Chưa tải được ảnh lên máy chủ: \(error.localizedDescription)"
                return
            }
        }

        onSave(trimmedTitle, note.trimmingCharacters(in: .whitespaces), status, coord, finalMediaId, thumbData)
        dismiss()
    }

    private func schedulePlaceSearch(for rawQuery: String) {
        searchTask?.cancel()
        searchResults = []
        searchError = nil
        pickedCoordinate = nil
        pickedAddress = nil

        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            isSearching = false
            return
        }

        isSearching = true
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled,
                  query == searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            await performSearch(query)
        }
    }

    private func performSearch(_ query: String) async {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = query
        do {
            let resp = try await MKLocalSearch(request: req).start()
            guard !Task.isCancelled,
                  query == searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            searchResults = Array(resp.mapItems.prefix(5))
            if searchResults.isEmpty {
                searchError = "Không tìm thấy địa điểm khớp từ khóa."
            }
        } catch {
            guard !Task.isCancelled,
                  query == searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            searchError = "Không tìm được lúc này. Bạn có thể chọn vị trí hiện tại."
        }
        isSearching = false
    }
}
