import AVFoundation
import AVKit
import CoreLocation
import MapKit
import PhotosUI
import SwiftUI
import UIKit

// MARK: - Testable Album Filter & Search Logic (B01 / B02)

public struct AlbumFilterState: Equatable, Sendable {
    public enum SenderFilter: String, Equatable, Sendable {
        case any
        case fromSelf
        case fromPartner
    }

    public var videoOnly: Bool
    public var sender: SenderFilter
    public var widgetOnly: Bool

    public init(videoOnly: Bool = false, sender: SenderFilter = .any, widgetOnly: Bool = false) {
        self.videoOnly = videoOnly
        self.sender = sender
        self.widgetOnly = widgetOnly
    }

    public static let `default` = AlbumFilterState()

    public var isDefault: Bool {
        !videoOnly && sender == .any && !widgetOnly
    }

    public var secondaryActiveCount: Int {
        (sender != .any ? 1 : 0) + (widgetOnly ? 1 : 0)
    }

    public func matches(_ moment: MomentItem, activeUserId: UUID?) -> Bool {
        guard moment.recalledAt == nil else { return false }
        if videoOnly && !moment.isVideoMedia { return false }
        switch sender {
        case .any:
            break
        case .fromSelf:
            guard let activeUserId else { return false }
            if moment.senderId != activeUserId { return false }
        case .fromPartner:
            guard let activeUserId else { return false }
            if moment.senderId == activeUserId { return false }
        }
        if widgetOnly && !moment.allowWidget { return false }
        return true
    }
}

public enum AlbumDateQuery: Equatable, Sendable {
    case none
    case dayMonth(day: Int, month: Int)
    case fullDate(day: Int, month: Int, year: Int)
    case monthYear(month: Int, year: Int)
    case monthOnly(month: Int)
    case yearOnly(year: Int)
    case invalid(String)
}

public enum AlbumSearchMatcher {
    public static func normalizeVietnamese(_ input: String) -> String {
        let mapped = input
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
        return mapped
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    public static func parseDateQuery(_ raw: String) -> AlbumDateQuery {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }
        let normalized = normalizeVietnamese(trimmed)

        // Pure 4-digit year (e.g. "2026")
        if let year = Int(normalized), normalized.count == 4, (1900...2100).contains(year) {
            return .yearOnly(year: year)
        }

        // ISO yyyy-MM-dd
        let dashParts = normalized.split(separator: "-", omittingEmptySubsequences: false)
        if dashParts.count == 3,
           dashParts[0].count == 4,
           let y = Int(dashParts[0]), let m = Int(dashParts[1]), let d = Int(dashParts[2]) {
            return validateFullDate(day: d, month: m, year: y)
        }

        // Slash formats: d/M, dd/MM, M/yyyy, d/M/yyyy, dd/MM/yyyy
        let slashParts = normalized.split(separator: "/", omittingEmptySubsequences: false)
        if slashParts.count == 2, slashParts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) {
            let p0 = Int(slashParts[0]) ?? 0
            let p1 = Int(slashParts[1]) ?? 0
            if slashParts[1].count == 4 {
                guard (1...12).contains(p0), (1900...2100).contains(p1) else {
                    return .invalid("Tháng/năm không hợp lệ (ví dụ: 12/2026).")
                }
                return .monthYear(month: p0, year: p1)
            } else {
                guard (1...12).contains(p1), isValidDayMonth(day: p0, month: p1, year: nil) else {
                    return .invalid("Ngày/tháng không hợp lệ (ví dụ: 24/12).")
                }
                return .dayMonth(day: p0, month: p1)
            }
        }
        if slashParts.count == 3, slashParts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) {
            let d = Int(slashParts[0]) ?? 0
            let m = Int(slashParts[1]) ?? 0
            let y = Int(slashParts[2]) ?? 0
            guard slashParts[2].count == 4 else {
                return .invalid("Nhập đủ 4 chữ số năm (ví dụ: 24/12/2026).")
            }
            return validateFullDate(day: d, month: m, year: y)
        }

        // Vietnamese "thang M" or "thang M yyyy"
        let words = normalized.split(separator: " ")
        if words.first == "thang", (2...3).contains(words.count), let m = Int(words[1]) {
            guard (1...12).contains(m) else {
                return .invalid("Tháng chỉ từ 1 đến 12.")
            }
            if words.count == 3 {
                guard words[2].count == 4, let y = Int(words[2]), (1900...2100).contains(y) else {
                    return .invalid("Năm không hợp lệ (ví dụ: tháng 12 2026).")
                }
                return .monthYear(month: m, year: y)
            }
            return .monthOnly(month: m)
        }

        return .none
    }

    private static func validateFullDate(day: Int, month: Int, year: Int) -> AlbumDateQuery {
        guard (1900...2100).contains(year), (1...12).contains(month),
              isValidDayMonth(day: day, month: month, year: year) else {
            return .invalid("Ngày \(day)/\(month)/\(year) không tồn tại trên lịch.")
        }
        return .fullDate(day: day, month: month, year: year)
    }

    private static func isValidDayMonth(day: Int, month: Int, year: Int?) -> Bool {
        guard (1...12).contains(month), day >= 1 else { return false }
        let maxDay: Int
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: maxDay = 31
        case 4, 6, 9, 11: maxDay = 30
        case 2:
            if let year {
                maxDay = CoupleCalendarMath.isLeapYear(year) ? 29 : 28
            } else {
                maxDay = 29
            }
        default: maxDay = 0
        }
        return day <= maxDay
    }

    public static func matches(
        moment: MomentItem,
        rawQuery: String,
        activeUserId: UUID?,
        selfDisplayName: String,
        partnerDisplayName: String,
        timeZone: TimeZone
    ) -> Bool {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let dateQuery = parseDateQuery(trimmed)
        switch dateQuery {
        case .invalid:
            return false
        case .yearOnly(let year):
            return cal.component(.year, from: moment.createdAt) == year
        case .monthOnly(let month):
            return cal.component(.month, from: moment.createdAt) == month
        case .monthYear(let month, let year):
            let c = cal.dateComponents([.year, .month], from: moment.createdAt)
            return c.year == year && c.month == month
        case .dayMonth(let day, let month):
            let c = cal.dateComponents([.month, .day], from: moment.createdAt)
            return c.month == month && c.day == day
        case .fullDate(let day, let month, let year):
            guard let dayStart = cal.date(from: DateComponents(year: year, month: month, day: day)),
                  let nextDay = cal.date(byAdding: .day, value: 1, to: dayStart) else { return false }
            return moment.createdAt >= dayStart && moment.createdAt < nextDay
        case .none:
            break
        }

        let needle = normalizeVietnamese(trimmed)
        guard !needle.isEmpty else { return true }

        let captionText = StyledCaption.parse(moment.caption)?.text ?? moment.caption ?? ""
        let isSelf = (activeUserId != nil && moment.senderId == activeUserId)
        let senderAliases = isSelf
            ? ["cua minh", selfDisplayName]
            : ["tu nguoi ay", "nguoi ay", partnerDisplayName, "tu \(partnerDisplayName)"]

        let haystack = ([captionText] + senderAliases).map(normalizeVietnamese)
        return haystack.contains { $0.contains(needle) }
    }
}

// MARK: - B01–B11 · Album ảnh & Bản đồ kỷ niệm

public struct AlbumAndMemoryMapView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSection = 0 // 0 = Ảnh, 1 = Địa điểm
    @State private var appliedFilter = AlbumFilterState.default
    @State private var showFilterSheet = false
    @State private var searchText = ""
    @State private var debouncedSearchText = ""
    @State private var searchDebounceTask: Task<Void, Never>?
    @State private var columnCount = 3
    @State private var isSelecting = false
    @State private var selectedIds: Set<UUID> = []
    @State private var activeDetailMomentId: UUID?
    @State private var batchSaveBanner: String?

    // Paginated Album history (both couple members, independent of tab 3's 60-item cap)
    @State private var albumPages: [MomentItem] = []
    @State private var hasMoreAlbumPages = false
    @State private var isInitialLoadingAlbum = false
    @State private var isLoadingMoreAlbum = false
    @State private var albumLoadError: String?
    @State private var albumNextPageError: String?

    // Memory Map state (B06–B11)
    @State private var pins: [MemoryPinItem] = []
    @State private var pinPhotoDataById: [UUID: Data] = [:]
    @State private var activeDetailPin: MemoryPinItem?
    @State private var highlightedPinId: UUID?
    @State private var showAddPin = false
    @State private var mapFilter: String = "all" // all | visited | planned
    @State private var pinLoadError: String?
    @State private var isLoadingPins = false

    private var coupleTimeZone: TimeZone {
        TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
    }

    /// Combines paginated Album items with live `env.moments` & `env.partnerMoments`, preserving media metadata.
    private var allActiveMoments: [MomentItem] {
        var byId: [UUID: MomentItem] = [:]
        for m in albumPages where m.recalledAt == nil {
            byId[m.id] = m
        }
        for m in env.moments where m.recalledAt == nil {
            byId[m.id] = m.mergingMediaMetadata(from: byId[m.id])
        }
        for m in env.partnerMoments where m.recalledAt == nil {
            byId[m.id] = m.mergingMediaMetadata(from: byId[m.id])
        }
        return byId.values.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString > $1.id.uuidString
        }
    }

    private var invalidDateHint: String? {
        if case .invalid(let msg) = AlbumSearchMatcher.parseDateQuery(debouncedSearchText) {
            return msg
        }
        return nil
    }

    private var filteredMoments: [MomentItem] {
        allActiveMoments.filter { m in
            guard appliedFilter.matches(m, activeUserId: env.activeUserId) else { return false }
            return AlbumSearchMatcher.matches(
                moment: m,
                rawQuery: debouncedSearchText,
                activeUserId: env.activeUserId,
                selfDisplayName: env.selfDisplayLabel,
                partnerDisplayName: env.partnerDisplayLabel,
                timeZone: coupleTimeZone
            )
        }
    }

    private var groupedByMonth: [(key: String, title: String, items: [MomentItem])] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = coupleTimeZone
        let nowYear = cal.component(.year, from: env.clock.now)
        let grouped = Dictionary(grouping: filteredMoments) { m -> String in
            let comps = cal.dateComponents([.year, .month], from: m.createdAt)
            return String(format: "%04d-%02d", comps.year ?? nowYear, comps.month ?? 1)
        }
        return grouped.keys.sorted(by: >).compactMap { key in
            guard let list = grouped[key], let first = list.first else { return nil }
            let comps = cal.dateComponents([.year, .month], from: first.createdAt)
            let monthNum = comps.month ?? 1
            let yearNum = comps.year ?? nowYear
            let title = yearNum == nowYear ? "Tháng \(monthNum)" : "Tháng \(monthNum), \(yearNum)"
            let sorted = list.sorted {
                if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
                return $0.id.uuidString > $1.id.uuidString
            }
            return (key: key, title: title, items: sorted)
        }
    }

    private var filteredPins: [MemoryPinItem] {
        pins.filter { mapFilter == "all" || $0.status == mapFilter }
    }

    public var body: some View {
        ZStack {
            UsTwoPaperPalette.background.ignoresSafeArea()

            VStack(spacing: 0) {
                albumHeaderBar

                if !isSelecting {
                    albumSectionSwitcher
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                }

                if selectedSection == 0 {
                    albumPhotosView
                } else {
                    memoryMapView
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .preferredColorScheme(.light)
        .sheet(isPresented: $showFilterSheet) {
            AlbumFilterSheet(
                partnerName: env.partnerDisplayLabel,
                appliedFilter: appliedFilter,
                onApply: { next in
                    appliedFilter = next
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(24)
            .presentationBackground(UsTwoPaperPalette.background)
        }
        .sheet(isPresented: Binding(
            get: { activeDetailMomentId != nil },
            set: { if !$0 { activeDetailMomentId = nil } }
        )) {
            if let initialId = activeDetailMomentId, !filteredMoments.isEmpty {
                AlbumMomentDetailSheet(
                    moments: filteredMoments,
                    initialMomentId: initialId,
                    onDeletedMoment: { deletedId in
                        albumPages.removeAll { $0.id == deletedId }
                        selectedIds.remove(deletedId)
                    }
                )
                .presentationDragIndicator(.visible)
                .presentationBackground(UsTwoPaperPalette.background)
            }
        }
        .sheet(item: $activeDetailPin) { pin in
            MemoryPinDetailSheet(
                pin: pin,
                initialPhotoData: pinPhotoDataById[pin.id],
                availableMoments: allActiveMoments,
                onPhotoUpdated: { updatedMediaId, updatedData in
                    if let idx = pins.firstIndex(where: { $0.id == pin.id }) {
                        pins[idx].mediaId = updatedMediaId
                    }
                    if let updatedData {
                        pinPhotoDataById[pin.id] = updatedData
                    } else {
                        pinPhotoDataById.removeValue(forKey: pin.id)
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
                    if highlightedPinId == pin.id { highlightedPinId = nil }
                }
            )
        }
        .sheet(isPresented: $showAddPin) {
            MemoryPinPickerSheet(
                ownCoordinate: env.locationService.lastOwnFix?.coordinate,
                availableMoments: allActiveMoments
            ) { createdPin, localPhotoData in
                pins.insert(createdPin, at: 0)
                if let localPhotoData {
                    pinPhotoDataById[createdPin.id] = localPhotoData
                }
                highlightedPinId = createdPin.id
            }
        }
        .onChange(of: searchText) { _, newValue in
            searchDebounceTask?.cancel()
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                debouncedSearchText = ""
                return
            }
            searchDebounceTask = Task {
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled else { return }
                debouncedSearchText = newValue
            }
        }
        .onChange(of: allActiveMoments.map(\.id)) { _, activeIds in
            let valid = Set(activeIds)
            if !selectedIds.isEmpty {
                selectedIds = selectedIds.intersection(valid)
            }
            if let openId = activeDetailMomentId, !valid.contains(openId) {
                activeDetailMomentId = nil
            }
        }
        .task(id: env.couple?.id) {
            await loadInitialAlbumPage()
            await reloadMemoryPinsAndPhotos()
        }
    }

    // MARK: - Editorial Header (Matches B01 & B03 mockups)

    private var albumHeaderBar: some View {
        HStack(spacing: 8) {
            Button {
                UsTwoHaptics.light()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(UsTwoPaperPalette.wine)
                    .frame(width: 40, height: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quay lại")

            Text("Album ảnh")
                .font(UsTwoTheme.editorialDisplay(28))
                .foregroundStyle(UsTwoPaperPalette.wine)
                .lineLimit(1)
                .minimumScaleFactor(0.82)

            Spacer(minLength: 4)

            if selectedSection == 0 {
                if !isSelecting {
                    Button {
                        UsTwoHaptics.light()
                        env.navigateToUs(.duoPhoto)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .frame(width: 40, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Tạo ảnh đôi")
                }

                Button {
                    UsTwoHaptics.light()
                    withAnimation(UsTwoTheme.quickAnimation) {
                        isSelecting.toggle()
                        if !isSelecting { selectedIds.removeAll() }
                    }
                } label: {
                    Text(isSelecting ? "Xong" : "Chọn")
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    UsTwoHaptics.light()
                    showAddPin = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .frame(width: 44, height: 44, alignment: .trailing)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Thêm địa điểm kỷ niệm")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    private var albumSectionSwitcher: some View {
        HStack(spacing: 4) {
            sectionSegmentButton(title: "Ảnh", tag: 0)
            sectionSegmentButton(title: "Địa điểm", tag: 1)
        }
        .padding(3)
        .background(UsTwoPaperPalette.controlSurface, in: Capsule())
    }

    private func sectionSegmentButton(title: String, tag: Int) -> some View {
        let active = selectedSection == tag
        return Button {
            UsTwoHaptics.light()
            withAnimation(UsTwoTheme.quickAnimation) {
                selectedSection = tag
                if tag == 1 {
                    isSelecting = false
                    selectedIds.removeAll()
                }
            }
        } label: {
            Text(title)
                .font(.system(size: 15, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? .white : UsTwoPaperPalette.ink)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(active ? UsTwoPaperPalette.wine : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: - B01 / B03 · Album Photos Grid

    private var albumPhotosView: some View {
        let gridCols = Array(repeating: GridItem(.flexible(), spacing: 3.5), count: columnCount)

        return VStack(spacing: 0) {
            if !env.syncEngine.isOnline {
                HStack(spacing: 8) {
                    Image(systemName: "wifi.slash")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.statusWarning)
                    Text("Đang xem nội dung đã tải")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(UsTwoPaperPalette.secondary)
                    Spacer()
                    Button("Thử lại") {
                        Task { await loadInitialAlbumPage() }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoPaperPalette.wine)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }

            if let batchSaveBanner {
                HStack(spacing: 8) {
                    Image(systemName: "bookmark.fill")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.wine)
                    Text(batchSaveBanner)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(UsTwoPaperPalette.ink)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(UsTwoPaperPalette.wineSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }

            if !isSelecting {
                VStack(spacing: 10) {
                    // Search bar
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(UsTwoPaperPalette.secondary)
                        TextField("Tìm chú thích, ngày tháng", text: $searchText)
                            .font(.system(size: 15))
                            .foregroundStyle(UsTwoPaperPalette.ink)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .accessibilityLabel("Tìm chú thích, ngày tháng")
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                                debouncedSearchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(UsTwoPaperPalette.secondary.opacity(0.75))
                                    .frame(width: 32, height: 32)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Xóa từ khóa tìm kiếm")
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 16)

                    if let invalidDateHint {
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusWarning)
                            Text(invalidDateHint)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusWarning)
                            Spacer()
                        }
                        .padding(.horizontal, 18)
                    }

                    // Filter row: Tất cả · Video | [grid toggle] [Lọc thêm]
                    HStack(spacing: 8) {
                        Button {
                            UsTwoHaptics.light()
                            appliedFilter = .default
                        } label: {
                            Text("Tất cả")
                                .font(.system(size: 13.5, weight: appliedFilter.isDefault ? .semibold : .medium))
                                .foregroundStyle(appliedFilter.isDefault ? .white : UsTwoPaperPalette.ink)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 34)
                                .background(appliedFilter.isDefault ? UsTwoPaperPalette.wine : UsTwoPaperPalette.controlSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(appliedFilter.isDefault ? .isSelected : [])

                        Button {
                            UsTwoHaptics.light()
                            appliedFilter.videoOnly.toggle()
                        } label: {
                            Text("Video")
                                .font(.system(size: 13.5, weight: appliedFilter.videoOnly ? .semibold : .medium))
                                .foregroundStyle(appliedFilter.videoOnly ? .white : UsTwoPaperPalette.ink)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 34)
                                .background(appliedFilter.videoOnly ? UsTwoPaperPalette.wine : UsTwoPaperPalette.controlSurface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(appliedFilter.videoOnly ? .isSelected : [])

                        Spacer(minLength: 4)

                        Button {
                            UsTwoHaptics.light()
                            withAnimation(UsTwoTheme.quickAnimation) {
                                columnCount = (columnCount == 3) ? 2 : 3
                            }
                        } label: {
                            Image(systemName: columnCount == 3 ? "square.grid.2x2" : "square.grid.3x3")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(UsTwoPaperPalette.secondary)
                                .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(columnCount == 3 ? "Chuyển sang lưới 2 cột" : "Chuyển sang lưới 3 cột")

                        let extraCount = appliedFilter.secondaryActiveCount
                        Button {
                            UsTwoHaptics.light()
                            showFilterSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 14, weight: .medium))
                                Text(extraCount > 0 ? "Lọc thêm (\(extraCount))" : "Lọc thêm")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .frame(minHeight: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(extraCount > 0 ? "Lọc thêm, đang bật \(extraCount) bộ lọc" : "Lọc thêm")
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 12)
            }

            if isInitialLoadingAlbum && allActiveMoments.isEmpty {
                albumSkeletonView(gridCols: gridCols)
            } else if let albumLoadError, allActiveMoments.isEmpty {
                Spacer()
                UsTwoEmptyStateView(
                    icon: "wifi.exclamationmark",
                    title: "Chưa tải được Album",
                    subtitle: albumLoadError,
                    actionTitle: "Thử lại"
                ) {
                    Task { await loadInitialAlbumPage() }
                }
                Spacer()
            } else if allActiveMoments.isEmpty {
                Spacer()
                UsTwoEmptyStateView(
                    icon: "photo.on.rectangle",
                    artworkKind: .album,
                    title: "Album đang chờ ảnh đầu tiên",
                    subtitle: "Ảnh và video đăng ở Khoảnh khắc sẽ tự lưu tại đây theo từng tháng.",
                    actionTitle: "Mở Khoảnh khắc"
                ) {
                    env.selectedTab = .capture
                }
                Spacer()
            } else if filteredMoments.isEmpty {
                Spacer()
                VStack(spacing: 14) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(UsTwoPaperPalette.secondary)
                    Text("Không tìm thấy ảnh hoặc video phù hợp")
                        .font(UsTwoTheme.editorialTitle(20))
                        .foregroundStyle(UsTwoPaperPalette.ink)
                        .multilineTextAlignment(.center)
                    if let invalidDateHint {
                        Text(invalidDateHint)
                            .font(.subheadline)
                            .foregroundStyle(UsTwoPaperPalette.secondary)
                            .multilineTextAlignment(.center)
                    }
                    HStack(spacing: 10) {
                        if !debouncedSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button("Xóa từ khóa") {
                                searchText = ""
                                debouncedSearchText = ""
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(UsTwoPaperPalette.wineSoft, in: Capsule())
                        }
                        if !appliedFilter.isDefault {
                            Button("Xóa bộ lọc") {
                                appliedFilter = .default
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(UsTwoPaperPalette.wine, in: Capsule())
                        }
                    }
                    if hasMoreAlbumPages {
                        Button(isLoadingMoreAlbum ? "Đang tìm ở trang cũ hơn…" : "Tìm thêm trong ảnh cũ hơn") {
                            Task { await loadNextAlbumPage() }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .disabled(isLoadingMoreAlbum)
                    }
                }
                .padding(.horizontal, 24)
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(groupedByMonth, id: \.key) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(group.title)
                                        .font(UsTwoTheme.editorialTitle(22))
                                        .foregroundStyle(UsTwoPaperPalette.wine)
                                    Spacer()
                                    Text(hasMoreAlbumPages ? "Đã tải \(group.items.count) mục" : "\(group.items.count) mục")
                                        .font(.system(size: 13.5, weight: .regular))
                                        .monospacedDigit()
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                }
                                .padding(.horizontal, 16)

                                LazyVGrid(columns: gridCols, spacing: 3.5) {
                                    ForEach(group.items) { moment in
                                        AlbumGridTile(
                                            moment: moment,
                                            isSelecting: isSelecting,
                                            isSelected: selectedIds.contains(moment.id)
                                        ) {
                                            if isSelecting {
                                                UsTwoHaptics.light()
                                                if selectedIds.contains(moment.id) {
                                                    selectedIds.remove(moment.id)
                                                } else {
                                                    selectedIds.insert(moment.id)
                                                }
                                            } else {
                                                activeDetailMomentId = moment.id
                                            }
                                        }
                                        .onAppear {
                                            if moment.id == allActiveMoments.last?.id,
                                               hasMoreAlbumPages,
                                               !isLoadingMoreAlbum,
                                               albumNextPageError == nil {
                                                Task { await loadNextAlbumPage() }
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, 14)
                            }
                        }

                        if isLoadingMoreAlbum {
                            ProgressView()
                                .tint(UsTwoPaperPalette.wine)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        } else if let albumNextPageError {
                            VStack(spacing: 6) {
                                Text("Chưa tải được thêm")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(UsTwoPaperPalette.secondary)
                                Text(albumNextPageError)
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoPaperPalette.secondary)
                                    .lineLimit(2)
                                Button("Thử lại") {
                                    Task { await loadNextAlbumPage() }
                                }
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                                .frame(minHeight: 44)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                        }
                    }
                    .padding(.bottom, isSelecting ? 16 : 28)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable {
                    await loadInitialAlbumPage()
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isSelecting && selectedSection == 0 {
                HStack(spacing: 12) {
                    Text("Đã chọn \(selectedIds.count) mục")
                        .font(.system(size: 16, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(UsTwoPaperPalette.ink)
                    Spacer()
                    Button {
                        let count = selectedIds.count
                        guard count > 0 else { return }
                        env.saveMomentsBatch(selectedIds)
                        UsTwoHaptics.success()
                        selectedIds.removeAll()
                        isSelecting = false
                        let msg = "Đã lưu \(count) mục vào Đã lưu."
                        withAnimation(UsTwoTheme.quickAnimation) { batchSaveBanner = msg }
                        Task {
                            try? await Task.sleep(for: .seconds(3))
                            if batchSaveBanner == msg {
                                withAnimation(.easeOut(duration: 0.2)) { batchSaveBanner = nil }
                            }
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "bookmark")
                                .font(.system(size: 14, weight: .semibold))
                            Text(selectedIds.isEmpty ? "Lưu mục" : "Lưu \(selectedIds.count) mục")
                                .font(.system(size: 15.5, weight: .semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 44)
                        .background(UsTwoPaperPalette.wine, in: Capsule())
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .disabled(selectedIds.isEmpty)
                    .opacity(selectedIds.isEmpty ? 0.45 : 1.0)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(UsTwoPaperPalette.background)
                .overlay(alignment: .top) { Divider().overlay(UsTwoPaperPalette.divider) }
            }
        }
    }

    private func albumSkeletonView(gridCols: [GridItem]) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(UsTwoPaperPalette.controlSurface)
                    .frame(width: 110, height: 22)
                    .padding(.horizontal, 16)
                LazyVGrid(columns: gridCols, spacing: 3.5) {
                    ForEach(0..<6, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(UsTwoPaperPalette.controlSurface)
                            .aspectRatio(1, contentMode: .fit)
                    }
                }
                .padding(.horizontal, 14)
            }
            .padding(.top, 6)
        }
        .redacted(reason: .placeholder)
    }

    private func loadInitialAlbumPage() async {
        guard let cid = env.couple?.id else { return }
        if allActiveMoments.isEmpty { isInitialLoadingAlbum = true }
        albumLoadError = nil
        albumNextPageError = nil
        defer { isInitialLoadingAlbum = false }
        do {
            let page = try await env.gateway.fetchAlbumMomentsPage(
                coupleId: cid,
                beforeCreatedAt: nil,
                beforeId: nil,
                limit: 60
            )
            guard env.couple?.id == cid else { return }
            albumPages = page.items.filter { $0.recalledAt == nil }
            hasMoreAlbumPages = page.hasMore
        } catch {
            if allActiveMoments.isEmpty {
                albumLoadError = error.localizedDescription
            }
        }
    }

    private func loadNextAlbumPage() async {
        guard let cid = env.couple?.id, !isLoadingMoreAlbum, hasMoreAlbumPages,
              let cursor = albumPages.last ?? allActiveMoments.last else { return }
        isLoadingMoreAlbum = true
        albumNextPageError = nil
        defer { isLoadingMoreAlbum = false }
        do {
            let page = try await env.gateway.fetchAlbumMomentsPage(
                coupleId: cid,
                beforeCreatedAt: cursor.createdAt,
                beforeId: cursor.id,
                limit: 60
            )
            guard env.couple?.id == cid else { return }
            var existing = Set(albumPages.map(\.id))
            for item in page.items where item.recalledAt == nil && !existing.contains(item.id) {
                albumPages.append(item)
                existing.insert(item.id)
            }
            hasMoreAlbumPages = page.hasMore
        } catch {
            albumNextPageError = error.localizedDescription
        }
    }

    // MARK: - B06 · Memory Map View (Independent of Tracking Map)

    private var memoryMapView: some View {
        VStack(spacing: 0) {
            if let pinLoadError {
                HStack(spacing: 8) {
                    Text(pinLoadError)
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.statusDanger)
                    Spacer()
                    Button("Thử lại") {
                        Task { await reloadMemoryPinsAndPhotos() }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UsTwoPaperPalette.wine)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }

            HStack(spacing: 8) {
                mapFilterChip(title: "Tất cả (\(pins.count))", tag: "all")
                mapFilterChip(title: "Đã đến (\(pins.filter { $0.status == "visited" }.count))", tag: "visited")
                mapFilterChip(title: "Muốn đi (\(pins.filter { $0.status == "planned" }.count))", tag: "planned")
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
                    .tint(pin.status == "visited" ? UsTwoPaperPalette.wine : UsTwoTheme.honey)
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
                    highlightedPinId = found.id
                    activeDetailPin = found
                }
            }
            .frame(maxHeight: .infinity)
            #endif

            if isLoadingPins && pins.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().tint(UsTwoPaperPalette.wine)
                    Text("Đang tải địa điểm kỷ niệm…")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.secondary)
                    Spacer()
                }
                .padding(14)
                .background(UsTwoPaperPalette.background)
                .overlay(alignment: .top) { Divider().overlay(UsTwoPaperPalette.divider) }
            } else if filteredPins.isEmpty {
                HStack(spacing: 10) {
                    Text(pins.isEmpty
                         ? "Đánh dấu những nơi hai bạn đã đến hoặc muốn đi cùng nhau."
                         : "Chưa có địa điểm nào trong mục này.")
                        .font(.caption)
                        .foregroundStyle(UsTwoPaperPalette.secondary)
                    Spacer()
                    Button("Thêm địa điểm") { showAddPin = true }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                        .frame(minHeight: 40)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(UsTwoPaperPalette.background)
                .overlay(alignment: .top) { Divider().overlay(UsTwoPaperPalette.divider) }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(filteredPins) { pin in
                                let isHighlighted = highlightedPinId == pin.id
                                Button {
                                    UsTwoHaptics.light()
                                    highlightedPinId = pin.id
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
                                                    UsTwoPaperPalette.wineSoft
                                                    Image(systemName: pin.status == "visited" ? "heart.fill" : "bookmark.fill")
                                                        .font(.subheadline)
                                                        .foregroundStyle(pin.status == "visited" ? UsTwoPaperPalette.wine : UsTwoTheme.honey)
                                                }
                                            }
                                        }
                                        .frame(width: 50, height: 50)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(pin.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(UsTwoPaperPalette.ink)
                                                .lineLimit(1)
                                            Text(pin.status == "visited" ? "Đã đến" : "Muốn đi")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(pin.status == "visited" ? UsTwoPaperPalette.wine : UsTwoTheme.honey)
                                            if let date = pin.visitedDate {
                                                Text(date.formatted(date: .abbreviated, time: .omitted))
                                                    .font(.caption2)
                                                    .foregroundStyle(UsTwoPaperPalette.secondary)
                                            }
                                        }
                                        .frame(maxWidth: 148, alignment: .leading)
                                    }
                                    .padding(8)
                                    .background(UsTwoTheme.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(isHighlighted ? UsTwoPaperPalette.wine : UsTwoPaperPalette.divider, lineWidth: isHighlighted ? 1.5 : 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .id(pin.id)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                    .onChange(of: highlightedPinId) { _, target in
                        guard let target else { return }
                        withAnimation(UsTwoTheme.quickAnimation) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }
                .background(UsTwoPaperPalette.background)
                .overlay(alignment: .top) { Divider().overlay(UsTwoPaperPalette.divider) }
            }
        }
    }

    private func reloadMemoryPinsAndPhotos() async {
        guard let cid = env.couple?.id else { return }
        isLoadingPins = true
        pinLoadError = nil
        defer { isLoadingPins = false }
        do {
            let fetched = try await env.gateway.fetchMemoryPins(coupleId: cid)
            guard env.couple?.id == cid else { return }
            pins = fetched
            for pin in fetched {
                guard let mid = pin.mediaId, pinPhotoDataById[pin.id] == nil else { continue }
                if let thumbData = await env.loadMediaThumbnailData(mediaId: mid) {
                    pinPhotoDataById[pin.id] = thumbData
                } else if let data = await env.loadMediaData(mediaId: mid),
                          let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: data, maxDimension: 220, quality: 0.72) {
                    pinPhotoDataById[pin.id] = processed.thumbnailJpegData
                }
            }
        } catch {
            pinLoadError = "Chưa tải được địa điểm kỷ niệm: \(error.localizedDescription)"
        }
    }

    private func mapFilterChip(title: String, tag: String) -> some View {
        let active = mapFilter == tag
        return Button {
            UsTwoHaptics.light()
            mapFilter = tag
        } label: {
            Text(title)
                .font(.caption.weight(active ? .semibold : .medium))
                .foregroundStyle(active ? .white : UsTwoPaperPalette.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(active ? UsTwoPaperPalette.wine : UsTwoPaperPalette.controlSurface, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - B02 · Lọc Album Sheet

private struct AlbumFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let partnerName: String
    let appliedFilter: AlbumFilterState
    let onApply: (AlbumFilterState) -> Void

    @State private var draft: AlbumFilterState

    init(partnerName: String, appliedFilter: AlbumFilterState, onApply: @escaping (AlbumFilterState) -> Void) {
        self.partnerName = partnerName
        self.appliedFilter = appliedFilter
        self.onApply = onApply
        _draft = State(initialValue: appliedFilter)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Lọc Album")
                    .font(UsTwoTheme.editorialTitle(24))
                    .foregroundStyle(UsTwoPaperPalette.wine)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(UsTwoPaperPalette.ink)
                        .frame(width: 44, height: 44, alignment: .trailing)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Đóng bộ lọc")
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 8)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    filterRow(icon: "square.3.layers.3d", title: "Tất cả", isSelected: draft.isDefault) {
                        draft = .default
                    }
                    Divider().overlay(UsTwoPaperPalette.divider)

                    filterRow(icon: "video", title: "Video", isSelected: draft.videoOnly) {
                        draft.videoOnly.toggle()
                    }
                    Divider().overlay(UsTwoPaperPalette.divider)

                    filterRow(icon: "person", title: "Từ \(partnerName)", isSelected: draft.sender == .fromPartner) {
                        draft.sender = (draft.sender == .fromPartner) ? .any : .fromPartner
                    }
                    Divider().overlay(UsTwoPaperPalette.divider)

                    filterRow(icon: "person", title: "Của mình", isSelected: draft.sender == .fromSelf) {
                        draft.sender = (draft.sender == .fromSelf) ? .any : .fromSelf
                    }
                    Divider().overlay(UsTwoPaperPalette.divider)

                    filterRow(icon: "square.grid.2x2", title: "Cho phép hiển thị trên Widget", isSelected: draft.widgetOnly) {
                        draft.widgetOnly.toggle()
                    }
                }
                .padding(.horizontal, 20)
            }

            VStack(spacing: 10) {
                Divider().overlay(UsTwoPaperPalette.divider)
                HStack(spacing: 12) {
                    Button {
                        UsTwoHaptics.light()
                        draft = .default
                    } label: {
                        Text("Đặt lại bộ lọc")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(UsTwoPaperPalette.wineSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        UsTwoHaptics.light()
                        onApply(draft)
                        dismiss()
                    } label: {
                        Text("Áp dụng")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(UsTwoPaperPalette.wine, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .background(UsTwoPaperPalette.background)
        }
        .background(UsTwoPaperPalette.background.ignoresSafeArea())
        .preferredColorScheme(.light)
    }

    private func filterRow(icon: String, title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            UsTwoHaptics.light()
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(UsTwoPaperPalette.ink)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 16.5, weight: .medium))
                    .foregroundStyle(UsTwoPaperPalette.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(UsTwoPaperPalette.wine)
                }
            }
            .padding(.vertical, 13)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - B01 / B03 · Grid Tile (Thumbnail-only on scroll, zero MP4 downloads!)

private struct AlbumGridTile: View {
    @Environment(AppEnvironment.self) private var env
    let moment: MomentItem
    let isSelecting: Bool
    let isSelected: Bool
    let onTap: () -> Void

    @State private var thumbnailImage: UIImage?
    @State private var loadFailed = false
    @State private var retryToken = 0

    private var isVideo: Bool { moment.isVideoMedia }

    private var formattedDuration: String? {
        guard let seconds = moment.durationSeconds, seconds.isFinite, seconds > 0 else { return nil }
        let total = max(1, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onTap) {
                GeometryReader { geo in
                    ZStack(alignment: .bottomTrailing) {
                        if let thumbnailImage {
                            Image(uiImage: thumbnailImage)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.width)
                                .clipped()
                        } else if loadFailed {
                            ZStack {
                                UsTwoPaperPalette.controlSurface
                                VStack(spacing: 4) {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(UsTwoPaperPalette.wine)
                                    Text("Thử lại")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(UsTwoPaperPalette.wine)
                                }
                            }
                            .frame(width: geo.size.width, height: geo.size.width)
                            .onTapGesture {
                                retryToken += 1
                            }
                        } else {
                            UsTwoPaperPalette.controlSurface
                                .frame(width: geo.size.width, height: geo.size.width)
                        }

                        if isVideo {
                            HStack(spacing: 3) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                if let formattedDuration {
                                    Text(formattedDuration)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .monospacedDigit()
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.62), in: Capsule())
                            .padding(6)
                        }
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(loadFailed && !isSelecting)

            if isSelecting {
                ZStack {
                    Circle()
                        .fill(isSelected ? UsTwoPaperPalette.wine : Color.black.opacity(0.28))
                        .frame(width: 23, height: 23)
                    Circle()
                        .stroke(.white, lineWidth: 1.6)
                        .frame(width: 23, height: 23)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .padding(7)
                .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(isVideo ? "Video khoảnh khắc" : "Ảnh khoảnh khắc")
        .accessibilityAddTraits(isSelecting && isSelected ? .isSelected : [])
        .task(id: "\(moment.mediaId.uuidString)-\(retryToken)") {
            loadFailed = false
            // Always prefer lightweight thumbnail (JPEG poster for videos); never download full MP4 during grid scroll.
            if let existing = moment.localThumbnailData ?? env.mediaThumbnailCache[moment.mediaId],
               !CameraMediaProcessor.isMP4VideoData(existing),
               let img = UIImage(data: existing) {
                thumbnailImage = img
                return
            }
            if let thumbData = await env.loadMediaThumbnailData(mediaId: moment.mediaId) {
                guard !Task.isCancelled else { return }
                if !CameraMediaProcessor.isMP4VideoData(thumbData), let img = UIImage(data: thumbData) {
                    thumbnailImage = img
                    return
                }
            }
            if !isVideo, let cachedPhoto = env.mediaCache[moment.mediaId], let img = UIImage(data: cachedPhoto) {
                thumbnailImage = img
                return
            }
            if !Task.isCancelled && thumbnailImage == nil {
                loadFailed = true
            }
        }
    }
}

// MARK: - B04–B05 · Album Moment Detail Sheet (Matches B03-B05-Mockup.png)

private struct AlbumMomentDetailSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    let moments: [MomentItem]
    let initialMomentId: UUID
    let onDeletedMoment: (UUID) -> Void

    @State private var currentMomentId: UUID
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var isSavingToJournal = false
    @State private var savedJournalMomentIds: Set<UUID> = []
    @State private var journalEntryIdByMoment: [UUID: UUID] = [:]
    @State private var actionError: String?

    init(moments: [MomentItem], initialMomentId: UUID, onDeletedMoment: @escaping (UUID) -> Void) {
        self.moments = moments
        self.initialMomentId = initialMomentId
        self.onDeletedMoment = onDeletedMoment
        _currentMomentId = State(initialValue: initialMomentId)
    }

    private var currentMoment: MomentItem? {
        moments.first(where: { $0.id == currentMomentId }) ?? moments.first
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header: Đóng · Khoảnh khắc (serif wine) · Trash (author only)
            HStack {
                Button("Đóng") {
                    dismiss()
                }
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundStyle(UsTwoPaperPalette.wine)
                .frame(minWidth: 56, minHeight: 44, alignment: .leading)

                Spacer()

                Text("Khoảnh khắc")
                    .font(UsTwoTheme.editorialTitle(22))
                    .foregroundStyle(UsTwoPaperPalette.wine)

                Spacer()

                if let moment = currentMoment, moment.senderId == env.activeUserId {
                    Button {
                        UsTwoHaptics.light()
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 18, weight: .regular))
                            .foregroundStyle(UsTwoPaperPalette.wine)
                            .frame(width: 56, height: 44, alignment: .trailing)
                    }
                    .buttonStyle(.plain)
                    .disabled(isDeleting)
                    .accessibilityLabel(moment.isVideoMedia ? "Xóa video khỏi Album" : "Xóa ảnh khỏi Album")
                } else {
                    Color.clear.frame(width: 56, height: 44)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 4)

            if let moment = currentMoment {
                TabView(selection: $currentMomentId) {
                    ForEach(moments) { item in
                        AlbumDetailMediaPage(
                            moment: item,
                            isActive: item.id == currentMomentId && scenePhase == .active && env.appLock.isUnlocked
                        )
                        .tag(item.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(maxHeight: 420)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        // Author avatar, name, date, bookmark
                        let isSelf = moment.senderId == env.activeUserId
                        let senderName = isSelf ? env.selfDisplayLabel : env.partnerDisplayLabel
                        let senderAvatar = isSelf ? env.resolvedSelfAvatarData : env.resolvedPartnerAvatarData

                        HStack(spacing: 12) {
                            AvatarBadgeView(
                                initials: String(senderName.prefix(1)),
                                imageData: senderAvatar,
                                size: 42,
                                accent: isSelf ? UsTwoPaperPalette.wine : UsTwoTheme.sage,
                                borderColor: UsTwoPaperPalette.divider,
                                borderWidth: 1
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(senderName)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(UsTwoPaperPalette.ink)
                                Text(formattedMomentDate(moment.createdAt))
                                    .font(.system(size: 13))
                                    .foregroundStyle(UsTwoPaperPalette.secondary)
                            }
                            Spacer()
                            Button {
                                UsTwoHaptics.light()
                                env.toggleSaveMoment(moment)
                            } label: {
                                Image(systemName: env.savedMomentIds.contains(moment.id) ? "bookmark.fill" : "bookmark")
                                    .font(.system(size: 20, weight: .regular))
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                    .frame(width: 44, height: 44, alignment: .trailing)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(env.savedMomentIds.contains(moment.id) ? "Bỏ đánh dấu đã lưu" : "Lưu vào Đã lưu")
                        }

                        if let styled = StyledCaption.parse(moment.caption) {
                            let isStyledTag = moment.caption?.hasPrefix("[style:") == true
                            let hexUpper = styled.colorHex.uppercased()
                            let isLightInk = hexUpper == "#FFFFFF" || hexUpper == "#FCEBD5" || hexUpper == "#FFFDF9"
                            Text(styled.text)
                                .font(styled.fontStyle.swiftUIFont(size: 17))
                                .foregroundStyle((isStyledTag && !isLightInk) ? styled.color : UsTwoPaperPalette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if let actionError {
                            Text(actionError)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }

                        if savedJournalMomentIds.contains(moment.id) {
                            HStack {
                                Text("Đã lưu vào Nhật ký chung.")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(UsTwoTheme.sage)
                                Spacer()
                                Button("Mở Nhật ký") {
                                    dismiss()
                                    env.navigateToUs(.journal)
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(UsTwoPaperPalette.wine)
                            }
                        }

                        VStack(spacing: 0) {
                            Divider().overlay(UsTwoPaperPalette.divider)

                            Button {
                                UsTwoHaptics.light()
                                dismiss()
                                env.replyToMoment(moment)
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "bubble.left")
                                        .font(.system(size: 19, weight: .regular))
                                        .foregroundStyle(UsTwoPaperPalette.wine)
                                        .frame(width: 26)
                                    Text("Trả lời trong Chat")
                                        .font(.system(size: 16.5, weight: .medium))
                                        .foregroundStyle(UsTwoPaperPalette.ink)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(UsTwoPaperPalette.secondary.opacity(0.75))
                                }
                                .padding(.vertical, 14)
                                .frame(minHeight: 54)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Divider().overlay(UsTwoPaperPalette.divider)

                            Button {
                                Task { await saveToJournal(moment) }
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: savedJournalMomentIds.contains(moment.id) ? "checkmark.circle" : "book.closed")
                                        .font(.system(size: 19, weight: .regular))
                                        .foregroundStyle(UsTwoPaperPalette.wine)
                                        .frame(width: 26)
                                    Text(isSavingToJournal
                                         ? "Đang lưu vào Nhật ký…"
                                         : (savedJournalMomentIds.contains(moment.id) ? "Đã lưu vào Nhật ký" : "Lưu vào Nhật ký"))
                                        .font(.system(size: 16.5, weight: .medium))
                                        .foregroundStyle(UsTwoPaperPalette.ink)
                                    Spacer()
                                    if isSavingToJournal {
                                        ProgressView().tint(UsTwoPaperPalette.wine)
                                    } else {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(UsTwoPaperPalette.secondary.opacity(0.75))
                                    }
                                }
                                .padding(.vertical, 14)
                                .frame(minHeight: 54)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isSavingToJournal)

                            Divider().overlay(UsTwoPaperPalette.divider)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
                }
                .confirmationDialog(
                    moment.isVideoMedia ? "Xóa video này?" : "Xóa ảnh này?",
                    isPresented: $showDeleteConfirm,
                    titleVisibility: .visible
                ) {
                    Button(moment.isVideoMedia ? "Xóa video" : "Xóa ảnh", role: .destructive) {
                        let targetMoment = moment
                        Task {
                            isDeleting = true
                            actionError = nil
                            defer { isDeleting = false }
                            do {
                                try await env.deleteMoment(targetMoment)
                                onDeletedMoment(targetMoment.id)
                                UsTwoHaptics.success()
                                dismiss()
                            } catch {
                                actionError = "Chưa xóa được khoảnh khắc: \(error.localizedDescription)"
                            }
                        }
                    }
                    Button("Hủy", role: .cancel) {}
                } message: {
                    Text(moment.isVideoMedia
                         ? "Video sẽ bị gỡ khỏi Album, Khoảnh khắc và Widget của cả hai."
                         : "Ảnh sẽ bị gỡ khỏi Album, Khoảnh khắc và Widget của cả hai.")
                }
            }
        }
        .background(UsTwoPaperPalette.background.ignoresSafeArea())
        .preferredColorScheme(.light)
        .onChange(of: currentMomentId) { _, _ in
            actionError = nil
        }
    }

    private func formattedMomentDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "vi_VN")
        fmt.timeZone = TimeZone(identifier: env.couple?.timezone ?? "Asia/Ho_Chi_Minh") ?? .current
        fmt.dateFormat = "d 'tháng' M · HH:mm"
        return fmt.string(from: date)
    }

    private func saveToJournal(_ moment: MomentItem) async {
        guard !isSavingToJournal, let cid = env.couple?.id, let uid = env.activeUserId else { return }
        if savedJournalMomentIds.contains(moment.id) {
            dismiss()
            env.navigateToUs(.journal)
            return
        }
        isSavingToJournal = true
        actionError = nil
        defer { isSavingToJournal = false }

        let entryId = journalEntryIdByMoment[moment.id] ?? UUID()
        journalEntryIdByMoment[moment.id] = entryId
        let cleanCaption = StyledCaption.parse(moment.caption)?.text
        let entry = JournalEntryItem(
            id: entryId,
            authorId: uid,
            title: (cleanCaption?.isEmpty == false) ? cleanCaption! : "Khoảnh khắc đáng nhớ",
            entryDate: moment.createdAt,
            body: (cleanCaption?.isEmpty == false) ? cleanCaption! : "Lưu từ Album ảnh của hai đứa.",
            mediaId: moment.mediaId,
            placeName: nil,
            isReference: true
        )
        do {
            try await env.gateway.saveJournalEntry(coupleId: cid, entry: entry)
            savedJournalMomentIds.insert(moment.id)
            UsTwoHaptics.success()
        } catch {
            actionError = "Chưa lưu được vào Nhật ký: \(error.localizedDescription)"
        }
    }
}

private struct AlbumDetailMediaPage: View {
    @Environment(AppEnvironment.self) private var env
    let moment: MomentItem
    let isActive: Bool

    @State private var fullImage: UIImage?
    @State private var previewImage: UIImage?
    @State private var videoPlayer: AVPlayer?
    @State private var ownedTempURL: URL?
    @State private var isLoadingFull = false
    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoomScale: CGFloat = 1.0

    var body: some View {
        ZStack {
            if let player = videoPlayer {
                VideoPlayer(player: player)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 16)
            } else if let img = fullImage ?? previewImage {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .scaleEffect(zoomScale)
                    .frame(maxWidth: .infinity, maxHeight: 400)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 16)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                zoomScale = min(max(1.0, lastZoomScale * value), 4.0)
                            }
                            .onEnded { _ in
                                lastZoomScale = zoomScale
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(UsTwoTheme.quickAnimation) {
                            zoomScale = zoomScale > 1.1 ? 1.0 : 2.2
                            lastZoomScale = zoomScale
                        }
                    }
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(UsTwoPaperPalette.controlSurface)
                    .frame(height: 320)
                    .padding(.horizontal, 16)
                    .overlay {
                        ProgressView().tint(UsTwoPaperPalette.wine)
                    }
            }

            if isLoadingFull && videoPlayer == nil && fullImage == nil && previewImage != nil {
                ProgressView()
                    .tint(.white)
                    .padding(8)
                    .background(.black.opacity(0.45), in: Circle())
            }
        }
        .onChange(of: isActive) { _, active in
            if active {
                videoPlayer?.play()
            } else {
                videoPlayer?.pause()
            }
        }
        .task(id: moment.mediaId) {
            let expectedMediaId = moment.mediaId
            zoomScale = 1.0
            lastZoomScale = 1.0
            if let thumb = moment.localThumbnailData ?? env.mediaThumbnailCache[expectedMediaId],
               !CameraMediaProcessor.isMP4VideoData(thumb) {
                previewImage = UIImage(data: thumb)
            }
            isLoadingFull = true
            defer { isLoadingFull = false }

            // Always request full-resolution media (photos upgrade from thumbnail; videos with JPEG posters fetch MP4!)
            let fullData = await env.loadFullResolutionMomentMediaData(mediaId: expectedMediaId)
            guard !Task.isCancelled, expectedMediaId == moment.mediaId else { return }
            if let data = fullData {
                if moment.isVideoMedia || CameraMediaProcessor.isMP4VideoData(data) {
                    let temp = FileManager.default.temporaryDirectory
                        .appendingPathComponent("ustwo_album_vid_\(UUID().uuidString.lowercased()).mp4")
                    if (try? data.write(to: temp, options: [.atomic, .completeFileProtection])) != nil {
                        ownedTempURL = temp
                        let session = AVAudioSession.sharedInstance()
                        try? session.setCategory(.playback, mode: .moviePlayback)
                        try? session.setActive(true)
                        let p = AVPlayer(url: temp)
                        videoPlayer = p
                        if isActive { p.play() }
                    }
                } else if let img = UIImage(data: data) {
                    fullImage = img
                }
            }
        }
        .onDisappear {
            videoPlayer?.pause()
            videoPlayer = nil
            if let ownedTempURL {
                try? FileManager.default.removeItem(at: ownedTempURL)
                self.ownedTempURL = nil
            }
        }
    }
}

// MARK: - B08–B11 · Memory Pin Detail Sheet

private struct MemoryPinDetailSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let pin: MemoryPinItem
    let initialPhotoData: Data?
    let availableMoments: [MomentItem]
    let onPhotoUpdated: (UUID?, Data?) -> Void
    let onPinUpdated: (MemoryPinItem) -> Void
    let onDeleted: () -> Void

    @State private var fullPhotoData: Data?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showAlbumPhotoStrip = false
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
                UsTwoPaperPalette.background.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        if let data = fullPhotoData ?? initialPhotoData, let img = UIImage(data: data) {
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .frame(height: 270)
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
                                    .fill(UsTwoPaperPalette.controlSurface)
                                    .frame(height: 170)
                                VStack(spacing: 8) {
                                    Image(systemName: "photo.on.rectangle.angled")
                                        .font(.title2)
                                        .foregroundStyle(UsTwoPaperPalette.wine)
                                    Text("Chưa có ảnh kỷ niệm tại đây")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            PhotosPicker(selection: $pickerItem, matching: .images) {
                                HStack(spacing: 6) {
                                    if isUploading {
                                        ProgressView().tint(UsTwoPaperPalette.wine)
                                    } else {
                                        Image(systemName: "photo")
                                    }
                                    Text(isUploading ? "Đang tải…" : "Từ thư viện")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .foregroundStyle(UsTwoPaperPalette.wine)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(UsTwoPaperPalette.wineSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .disabled(isUploading)

                            if !availableMoments.isEmpty {
                                Button {
                                    UsTwoHaptics.light()
                                    withAnimation(UsTwoTheme.quickAnimation) { showAlbumPhotoStrip.toggle() }
                                } label: {
                                    Label("Từ Album", systemImage: "square.grid.2x2")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(UsTwoPaperPalette.ink)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(isUploading)
                            }
                        }

                        if currentPin.mediaId != nil {
                            Button {
                                Task { await clearPinPhoto() }
                            } label: {
                                Text("Bỏ ảnh khỏi địa điểm này")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.secondary)
                            }
                            .buttonStyle(.plain)
                            .disabled(isUploading)
                        }

                        if showAlbumPhotoStrip {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(availableMoments.filter { !$0.isVideoMedia }.prefix(16))) { m in
                                        Button {
                                            Task { await attachAlbumPhoto(mediaId: m.mediaId) }
                                        } label: {
                                            MomentImageView(moment: m, contentMode: .fill, autoplayVideo: false)
                                                .frame(width: 60, height: 60)
                                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                        .stroke(currentPin.mediaId == m.mediaId ? UsTwoPaperPalette.wine : .clear, lineWidth: 2)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        }

                        if isEditingMeta {
                            VStack(alignment: .leading, spacing: 10) {
                                TextField("Tên địa điểm kỷ niệm", text: $editTitle)
                                    .font(.body.weight(.semibold))
                                    .padding(11)
                                    .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                TextField("Ghi chú kỷ niệm", text: $editNote, axis: .vertical)
                                    .lineLimit(2...4)
                                    .padding(11)
                                    .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                Picker("Trạng thái", selection: $editStatus) {
                                    Text("Đã đến").tag("visited")
                                    Text("Muốn đi").tag("planned")
                                }
                                .pickerStyle(.segmented)

                                HStack(spacing: 10) {
                                    Button("Hủy") {
                                        isEditingMeta = false
                                    }
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(UsTwoPaperPalette.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(UsTwoPaperPalette.controlSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                    Button(isSavingMeta ? "Đang lưu…" : "Lưu thay đổi") {
                                        Task { await saveEditedMeta() }
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(UsTwoPaperPalette.wine, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .disabled(isSavingMeta || editTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                }
                            }
                            .usTwoCard(cornerRadius: 16, padding: 14)
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(currentPin.title)
                                        .font(UsTwoTheme.editorialTitle(24))
                                        .foregroundStyle(UsTwoPaperPalette.ink)
                                    Spacer()
                                    Text(currentPin.status == "visited" ? "Đã đến" : "Muốn đi")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(currentPin.status == "visited" ? UsTwoPaperPalette.wine : UsTwoTheme.honey)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(UsTwoPaperPalette.controlSurface, in: Capsule())
                                }

                                if let date = currentPin.visitedDate {
                                    Text("Ngày lưu: \(date.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption)
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                }

                                if let note = currentPin.note, !note.isEmpty {
                                    Text(note)
                                        .font(.body)
                                        .foregroundStyle(UsTwoPaperPalette.ink)
                                        .padding(.top, 4)
                                }
                            }
                        }

                        UsTwoPrimaryButton("Chỉ đường") {
                            openInGoogleMaps(lat: currentPin.latitude, lng: currentPin.longitude)
                        }
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Địa điểm kỷ niệm")
            .navigationBarTitleDisplayMode(.inline)
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
            .preferredColorScheme(.light)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(UsTwoPaperPalette.wine)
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
                            .foregroundStyle(UsTwoPaperPalette.wine)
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
            .confirmationDialog("Xóa địa điểm \"\(currentPin.title)\"?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Xóa địa điểm", role: .destructive) {
                    Task { await deletePin() }
                }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text("\"\(currentPin.title)\" sẽ bị gỡ khỏi Bản đồ kỷ niệm. Ảnh gốc trong Album không bị xóa.")
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task { await uploadNewPinPhoto(item: item) }
            }
            .task {
                if let mid = currentPin.mediaId {
                    fullPhotoData = await env.loadMediaData(mediaId: mid)
                }
            }
        }
    }

    private func attachAlbumPhoto(mediaId: UUID) async {
        isUploading = true
        errorMessage = nil
        defer { isUploading = false }
        do {
            try await env.gateway.updateMemoryPinMedia(pinId: currentPin.id, mediaId: mediaId)
            var next = currentPin
            next.mediaId = mediaId
            displayPin = next
            let thumb = await env.loadMediaThumbnailData(mediaId: mediaId)
            fullPhotoData = await env.loadMediaData(mediaId: mediaId) ?? thumb
            onPhotoUpdated(mediaId, thumb ?? fullPhotoData)
            showAlbumPhotoStrip = false
            UsTwoHaptics.success()
        } catch {
            errorMessage = "Chưa cập nhật được ảnh: \(error.localizedDescription)"
        }
    }

    private func clearPinPhoto() async {
        isUploading = true
        errorMessage = nil
        defer { isUploading = false }
        do {
            try await env.gateway.updateMemoryPinMedia(pinId: currentPin.id, mediaId: nil)
            var next = currentPin
            next.mediaId = nil
            displayPin = next
            fullPhotoData = nil
            onPhotoUpdated(nil, nil)
            UsTwoHaptics.light()
        } catch {
            errorMessage = "Chưa bỏ được ảnh: \(error.localizedDescription)"
        }
    }

    private func uploadNewPinPhoto(item: PhotosPickerItem) async {
        guard let coupleId = env.couple?.id else { return }
        isUploading = true
        errorMessage = nil
        defer { isUploading = false; pickerItem = nil }
        guard let raw = try? await item.loadTransferable(type: Data.self),
              let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: raw) else {
            errorMessage = "Không đọc được ảnh này (có thể ảnh iCloud chưa tải về)."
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
            try await env.gateway.updateMemoryPinMedia(pinId: currentPin.id, mediaId: mediaId)
            env.mediaCache[mediaId] = processed.fullJpegData
            env.mediaThumbnailCache[mediaId] = processed.thumbnailJpegData
            var next = currentPin
            next.mediaId = mediaId
            displayPin = next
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
            try await env.gateway.updateMemoryPin(coupleId: cid, pin: updated)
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
            try await env.gateway.deleteMemoryPin(id: currentPin.id)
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

// MARK: - B07 / B11 · Add Memory Pin Sheet (Preserves form on error, mini map preview, no fake coords)

private struct MemoryPinPickerSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let ownCoordinate: CLLocationCoordinate2D?
    let availableMoments: [MomentItem]
    let onSaved: (MemoryPinItem, Data?) -> Void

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

    @State private var photoPickerItem: PhotosPickerItem?
    @State private var pickedLibraryData: Data?
    @State private var pickedExistingMomentMediaId: UUID?
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var showDiscardConfirm = false

    private var hasUnsavedInput: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || pickedCoordinate != nil
            || pickedLibraryData != nil
            || pickedExistingMomentMediaId != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Thông tin địa điểm") {
                    TextField("Tên địa điểm kỷ niệm", text: $title)
                    TextField("Ghi chú ngắn (tùy chọn)", text: $note)
                    Picker("Trạng thái", selection: $status) {
                        Text("Đã đến").tag("visited")
                        Text("Muốn đi").tag("planned")
                    }
                    .pickerStyle(.segmented)
                }

                Section("Ảnh kỷ niệm tại đây (tùy chọn)") {
                    PhotosPicker(selection: $photoPickerItem, matching: .images) {
                        HStack(spacing: 12) {
                            if let data = pickedLibraryData, let img = UIImage(data: data) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else if let mid = pickedExistingMomentMediaId,
                                      let data = env.mediaThumbnailCache[mid] ?? env.mediaCache[mid],
                                      let img = UIImage(data: data) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(UsTwoPaperPalette.wineSoft)
                                        .frame(width: 56, height: 56)
                                    Image(systemName: "photo.badge.plus")
                                        .foregroundStyle(UsTwoPaperPalette.wine)
                                }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pickedLibraryData != nil || pickedExistingMomentMediaId != nil ? "Đổi ảnh kỷ niệm" : "Chọn ảnh từ thư viện iPhone")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(UsTwoPaperPalette.wine)
                                Text("Ảnh sẽ hiển thị trên ghim Bản đồ kỷ niệm")
                                    .font(.caption)
                                    .foregroundStyle(UsTwoPaperPalette.secondary)
                            }
                        }
                    }

                    if pickedLibraryData != nil || pickedExistingMomentMediaId != nil {
                        Button("Bỏ ảnh đã chọn") {
                            pickedLibraryData = nil
                            pickedExistingMomentMediaId = nil
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(UsTwoPaperPalette.secondary)
                    }

                    let photoMoments = availableMoments.filter { !$0.isVideoMedia }
                    if !photoMoments.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Hoặc chọn nhanh từ Album")
                                .font(.caption)
                                .foregroundStyle(UsTwoPaperPalette.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(photoMoments.prefix(12))) { m in
                                        let selected = pickedExistingMomentMediaId == m.mediaId && pickedLibraryData == nil
                                        Button {
                                            pickedLibraryData = nil
                                            pickedExistingMomentMediaId = m.mediaId
                                        } label: {
                                            MomentImageView(moment: m, contentMode: .fill, autoplayVideo: false)
                                                .frame(width: 52, height: 52)
                                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                        .stroke(selected ? UsTwoPaperPalette.wine : Color.clear, lineWidth: 2.5)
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
                        TextField("Tìm tên quán, đường, quận…", text: $searchQuery)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                        if isSearching {
                            ProgressView().controlSize(.small)
                        } else if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(UsTwoPaperPalette.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if searchResults.isEmpty && searchError == nil && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
                        Text("Gợi ý sẽ hiện khi bạn nhập ít nhất 2 ký tự.")
                            .font(.caption)
                            .foregroundStyle(UsTwoPaperPalette.secondary)
                    }

                    if let coord = ownCoordinate ?? env.locationService.lastOwnFix?.coordinate {
                        Button {
                            pickedCoordinate = coord
                            pickedAddress = "Vị trí hiện tại của bạn"
                            searchResults = []
                        } label: {
                            Label("Dùng vị trí hiện tại của tôi", systemImage: "location")
                                .foregroundStyle(UsTwoPaperPalette.wine)
                        }
                    } else if env.locationService.authorizationStatus == .notDetermined {
                        Button {
                            env.locationService.requestWhenInUsePermission()
                        } label: {
                            Label("Bật vị trí để chọn nhanh tọa độ hiện tại", systemImage: "location.circle")
                                .foregroundStyle(UsTwoPaperPalette.wine)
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
                                Text(item.name ?? "Địa điểm")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(UsTwoPaperPalette.ink)
                                if let sub = item.placemark.title {
                                    Text(sub)
                                        .font(.caption)
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }

                    if let coord = pickedCoordinate {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(UsTwoTheme.sage)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pickedAddress ?? "Đã chọn tọa độ").font(.subheadline.weight(.medium))
                                    Text(String(format: "%.4f, %.4f", coord.latitude, coord.longitude))
                                        .font(.caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(UsTwoPaperPalette.secondary)
                                }
                            }
                            Map(initialPosition: .region(MKCoordinateRegion(
                                center: coord,
                                span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                            ))) {
                                Marker(title.isEmpty ? "Địa điểm đã chọn" : title, coordinate: coord)
                                    .tint(UsTwoPaperPalette.wine)
                            }
                            .frame(height: 130)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .allowsHitTesting(false)
                        }
                    } else {
                        Text("Hãy tìm địa điểm hoặc chọn vị trí hiện tại để lưu ghim.")
                            .font(.caption)
                            .foregroundStyle(UsTwoPaperPalette.secondary)
                    }
                }
            }
            .navigationTitle("Thêm địa điểm")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(hasUnsavedInput || isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") {
                        if hasUnsavedInput {
                            showDiscardConfirm = true
                        } else {
                            dismiss()
                        }
                    }
                    .foregroundStyle(UsTwoPaperPalette.wine)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Đang lưu…" : "Lưu") {
                        Task { await commitPin() }
                    }
                    .foregroundStyle(UsTwoPaperPalette.wine)
                    .disabled(isSaving || pickedCoordinate == nil || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("Bỏ địa điểm đang nhập?", isPresented: $showDiscardConfirm, titleVisibility: .visible) {
                Button("Bỏ thay đổi", role: .destructive) { dismiss() }
                Button("Tiếp tục sửa", role: .cancel) {}
            }
            .onChange(of: photoPickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        pickedLibraryData = data
                        pickedExistingMomentMediaId = nil
                        saveError = nil
                    } else {
                        saveError = "Không đọc được ảnh từ thư viện (kiểm tra tải iCloud)."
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
            .usTwoKeyboardDismissToolbar(label: "Ẩn")
        }
        .preferredColorScheme(.light)
    }

    private func commitPin() async {
        guard let coord = pickedCoordinate, let coupleId = env.couple?.id else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        isSaving = true
        saveError = nil
        defer { isSaving = false }

        var finalMediaId: UUID? = pickedExistingMomentMediaId
        var thumbData: Data? = pickedExistingMomentMediaId.flatMap { env.mediaThumbnailCache[$0] ?? env.mediaCache[$0] }

        if let raw = pickedLibraryData {
            guard let processed = CameraMediaProcessor.sanitizeAndCompress(imageData: raw) else {
                saveError = "Không thể xử lý ảnh đã chọn. Hãy chọn ảnh khác."
                return
            }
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
                env.mediaThumbnailCache[uploadedId] = processed.thumbnailJpegData
                thumbData = processed.thumbnailJpegData
            } catch {
                saveError = "Chưa tải được ảnh lên máy chủ: \(error.localizedDescription)"
                return
            }
        }

        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let pin = MemoryPinItem(
            id: UUID(),
            title: trimmedTitle,
            note: trimmedNote.isEmpty ? nil : trimmedNote,
            status: status,
            latitude: coord.latitude,
            longitude: coord.longitude,
            visitedDate: status == "visited" ? env.clock.now : nil,
            mediaId: finalMediaId
        )

        do {
            try await env.gateway.addMemoryPin(coupleId: coupleId, pin: pin)
            UsTwoHaptics.success()
            onSaved(pin, thumbData)
            dismiss()
        } catch {
            // Keep the user's form intact on network error so they can retry without re-typing.
            saveError = "Chưa lưu được địa điểm: \(error.localizedDescription)"
        }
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
