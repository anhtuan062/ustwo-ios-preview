import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Owner-only saved places list and editor. The partner receives only an authorized matched label.
public struct SavedPlacesView: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("ustwo.map.preferredStyle") private var mapStylePreference = "standard"
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 31
    @State private var isLoading = true
    @State private var hasLoaded = false
    @State private var loadError: String?
    @State private var editorRoute: SavedPlaceEditorRoute?
    @State private var deleteTarget: SavedPlaceItem?
    @State private var isDeleteConfirmationPresented = false
    @State private var deletingIDs: Set<UUID> = []
    @State private var selectedPlaceID: UUID?
    @State private var highlightedPlaceID: UUID?
    @State private var addressByID: [UUID: String] = [:]
    @State private var addressKeyByID: [UUID: String] = [:]
    @State private var resolvingAddressIDs: Set<UUID> = []
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var lastSavedPlacesScopeKey: String?
    @State private var didOpenInitialEdit = false

    private let initialEditPlaceID: UUID?
    private let showCloseButton: Bool

    public init(initialEditPlaceID: UUID? = nil, showCloseButton: Bool = true) {
        self.initialEditPlaceID = initialEditPlaceID
        self.showCloseButton = showCloseButton
    }

    private var places: [SavedPlaceItem] { env.savedPlaces }
    private var savedPlacesScopeKey: String {
        "\(env.activeUserId?.uuidString ?? "none")/\(env.couple?.id.uuidString ?? "none")"
    }

    public var body: some View {
        ScrollViewReader { scrollProxy in
            rootScrollView(scrollProxy: scrollProxy)
        }
    }

    private func rootScrollView(scrollProxy: ScrollViewProxy) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.top, 8)
                titleView
                placesContent(scrollProxy: scrollProxy)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 20)
        }
        .background(MapDesignTokens.surface.ignoresSafeArea())
        .refreshable { await loadPlaces() }
        .onAppear(perform: loadInitialPlaces)
        .usTwoOnChange(of: savedPlacesScopeKey) { _, newScopeKey in
            handleSavedPlacesScopeChange(newScopeKey)
        }
        .usTwoOnChange(of: places) { _, newPlaces in
            handlePlacesChange(newPlaces)
        }
        .sheet(item: $editorRoute) { route in
            SavedPlaceEditorSheet(
                existing: route.existing,
                draftID: route.id,
                onSave: { item, isEditing in
                    try await persistPlace(item, isEditing: isEditing)
                },
                onDelete: {
                    guard let place = route.existing else { return false }
                    return await deletePlace(place)
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationBackground(MapDesignTokens.surface)
            .preferredColorScheme(.light)
        }
        .confirmationDialog("Xóa địa điểm?", isPresented: $isDeleteConfirmationPresented, titleVisibility: .visible) {
            Button("Xóa địa điểm", role: .destructive) {
                guard let target = deleteTarget else { return }
                Task { await deletePlace(target) }
            }
            Button("Hủy", role: .cancel) { deleteTarget = nil }
        } message: {
            if let deleteTarget {
                Text("“\(deleteTarget.name)” sẽ bị xóa khỏi danh sách của bạn. Tên địa điểm này sẽ không còn hiển thị trên bản đồ khi bạn ở đây.")
            }
        }
        .overlay(alignment: .bottom) { toastOverlay }
        .preferredColorScheme(.light)
    }

    private var titleView: some View {
        Text("Địa điểm quen thuộc")
            .font(.system(size: titleSize, weight: .bold, design: .serif))
            .foregroundStyle(MapDesignTokens.text)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
            .padding(.bottom, 20)
    }

    @ViewBuilder
    private func placesContent(scrollProxy: ScrollViewProxy) -> some View {
        if let loadError, places.isEmpty {
            loadFailure(loadError)
        } else if isLoading && places.isEmpty {
            ProgressView("Đang tải địa điểm…")
                .frame(maxWidth: .infinity, minHeight: 160)
                .tint(MapDesignTokens.primary)
        } else if places.isEmpty {
            emptyState
        } else {
            savedPlacesContent(scrollProxy: scrollProxy)
        }
    }

    @ViewBuilder
    private func savedPlacesContent(scrollProxy: ScrollViewProxy) -> some View {
        if let loadError {
            HStack(spacing: 9) {
                Image(systemName: "wifi.exclamationmark")
                Text(loadError).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Thử lại") { Task { await loadPlaces() } }
                    .fontWeight(.semibold)
            }
            .font(.system(size: 13.5))
            .foregroundStyle(MapDesignTokens.secondary)
            .padding(.bottom, 12)
        }

        SavedPlacesOverviewMap(
            places: places,
            selectedPlaceID: selectedPlaceID,
            googleMapsApiKey: "",
            isSatellite: mapStylePreference == "satellite"
        ) { id in
            selectPlace(id, scrollProxy: scrollProxy)
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityLabel("Bản đồ các địa điểm quen thuộc của bạn")
        .padding(.bottom, 16)

        savedPlaceRows
        footer
            .padding(.top, 14)
            .padding(.bottom, 28)
    }

    private var savedPlaceRows: some View {
        LazyVStack(spacing: 0) {
            ForEach(places) { place in
                SavedPlaceRow(
                    place: place,
                    address: addressText(for: place),
                    isHighlighted: highlightedPlaceID == place.id,
                    isDeleting: deletingIDs.contains(place.id),
                    onTap: { openEditor(place) }
                )
                .id(place.id)
            }
        }
    }

    @ViewBuilder
    private var toastOverlay: some View {
        if let toastMessage {
            Text(toastMessage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(MapDesignTokens.text, in: Capsule())
                .padding(.bottom, 16)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func loadInitialPlaces() {
        lastSavedPlacesScopeKey = savedPlacesScopeKey
        Task {
            await loadPlaces()
            openInitialEditorIfAvailable(in: places)
        }
    }

    private func handleSavedPlacesScopeChange(_ newScopeKey: String) {
        guard lastSavedPlacesScopeKey != newScopeKey else { return }
        lastSavedPlacesScopeKey = newScopeKey
        env.savedPlaces = []
        addressByID = [:]
        addressKeyByID = [:]
        resolvingAddressIDs = []
        selectedPlaceID = nil
        highlightedPlaceID = nil
        hasLoaded = false
        isLoading = env.authRoute == .ready
        loadError = nil
        guard env.authRoute == .ready else { return }
        Task { await loadPlaces() }
    }

    private func handlePlacesChange(_ newPlaces: [SavedPlaceItem]) {
        resolveAddresses(for: newPlaces)
        if let selectedPlaceID, !newPlaces.contains(where: { $0.id == selectedPlaceID }) {
            self.selectedPlaceID = nil
        }
        openInitialEditorIfAvailable(in: newPlaces)
    }

    private var header: some View {
        HStack {
            if showCloseButton {
                Button("Đóng") { dismiss() }
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(MapDesignTokens.primary)
                    .frame(minWidth: 52, minHeight: 44, alignment: .leading)
                    .accessibilityLabel("Đóng địa điểm quen thuộc")
            }
            Spacer()
            Button { editorRoute = SavedPlaceEditorRoute(existing: nil) } label: {
                Image(systemName: "plus")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(MapDesignTokens.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(UsTwoTactileButtonStyle())
            .accessibilityLabel("Thêm địa điểm quen thuộc")
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: "lock")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(MapDesignTokens.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text("Chỉ bạn có thể sửa các địa điểm này.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(MapDesignTokens.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(MapDesignTokens.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text("Khi bạn ở một nơi đã lưu, người ấy có thể thấy tên địa điểm trên bản đồ.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(MapDesignTokens.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 37, weight: .regular))
                .foregroundStyle(MapDesignTokens.primary)
                .padding(.bottom, 2)
            Text("Chưa có địa điểm quen thuộc")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(MapDesignTokens.text)
                .multilineTextAlignment(.center)
            Text("Lưu nhà, trường học hoặc những nơi bạn thường đến.")
                .font(.system(size: 14))
                .foregroundStyle(MapDesignTokens.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button { editorRoute = SavedPlaceEditorRoute(existing: nil) } label: {
                Text("Thêm địa điểm")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(MapDesignTokens.primary, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(UsTwoTactileButtonStyle())
            .padding(.top, 4)
            .accessibilityHint("Mở biểu mẫu thêm địa điểm quen thuộc")
        }
        .padding(.top, 46)
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity)
    }

    private func loadFailure(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 30))
                .foregroundStyle(MapDesignTokens.secondary)
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(MapDesignTokens.secondary)
                .multilineTextAlignment(.center)
            Button("Thử lại") { Task { await loadPlaces() } }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MapDesignTokens.primary)
                .frame(minWidth: 100, minHeight: 44)
        }
        .frame(maxWidth: .infinity, minHeight: 190)
    }

    private func loadPlaces() async {
        guard let coupleID = env.couple?.id else {
            isLoading = false
            loadError = "Không thể tải địa điểm lúc này. Vui lòng đăng nhập lại."
            return
        }
        if !hasLoaded { isLoading = true }
        do {
            let fetched = try await env.gateway.fetchSavedPlaces(coupleId: coupleID)
            guard env.couple?.id == coupleID else { return }
            env.savedPlaces = fetched
            env.locationService.updateOwnSavedPlaces(fetched, republishIfChanged: true)
            hasLoaded = true
            loadError = nil
            isLoading = false
            resolveAddresses(for: fetched)
        } catch {
            isLoading = false
            loadError = hasLoaded ? "Chưa làm mới được danh sách. Dữ liệu đang hiển thị được giữ lại." : "Chưa tải được địa điểm. Kiểm tra kết nối rồi thử lại."
        }
    }

    private func resolveAddresses(for items: [SavedPlaceItem]) {
        for place in items {
            let key = Self.addressKey(for: place)
            guard addressKeyByID[place.id] != key else { continue }
            addressKeyByID[place.id] = key
            addressByID[place.id] = nil
            resolvingAddressIDs.insert(place.id)
            let id = place.id
            let latitude = place.latitude
            let longitude = place.longitude
            Task { @MainActor in
                let address = await SavedPlaceAddressLookup.reverseGeocode(latitude: latitude, longitude: longitude)
                guard addressKeyByID[id] == key else { return }
                if let address {
                    addressByID[id] = address
                } else {
                    addressKeyByID.removeValue(forKey: id)
                }
                resolvingAddressIDs.remove(id)
            }
        }
    }

    private func addressText(for place: SavedPlaceItem) -> String {
        if resolvingAddressIDs.contains(place.id) { return "Đang xác định địa chỉ…" }
        return addressByID[place.id] ?? "Chưa có thông tin địa chỉ"
    }

    private static func addressKey(for place: SavedPlaceItem) -> String {
        "\(place.id.uuidString):\(place.latitude):\(place.longitude)"
    }

    private func openEditor(_ place: SavedPlaceItem) {
        UsTwoHaptics.light()
        editorRoute = SavedPlaceEditorRoute(existing: place)
    }

    private func openInitialEditorIfAvailable(in items: [SavedPlaceItem]) {
        guard !didOpenInitialEdit,
              let initialEditPlaceID,
              let place = items.first(where: { $0.id == initialEditPlaceID }) else { return }
        didOpenInitialEdit = true
        editorRoute = SavedPlaceEditorRoute(existing: place)
    }

    private func selectPlace(_ id: UUID, scrollProxy: ScrollViewProxy) {
        UsTwoHaptics.light()
        selectedPlaceID = id
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            scrollProxy.scrollTo(id, anchor: .center)
            highlightedPlaceID = id
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            if highlightedPlaceID == id { highlightedPlaceID = nil }
        }
    }

    private func requestDelete(_ place: SavedPlaceItem) {
        guard !deletingIDs.contains(place.id) else { return }
        deleteTarget = place
        isDeleteConfirmationPresented = true
    }

    private func persistPlace(_ item: SavedPlaceItem, isEditing: Bool) async throws {
        guard env.authRoute == .ready, let coupleID = env.couple?.id else {
            throw BackendError.unauthenticated
        }
        if isEditing {
            try await env.gateway.updateSavedPlace(coupleId: coupleID, place: item)
        } else {
            try await env.gateway.createSavedPlace(coupleId: coupleID, place: item)
        }
        guard env.couple?.id == coupleID else { return }
        if let index = env.savedPlaces.firstIndex(where: { $0.id == item.id }) {
            env.savedPlaces[index] = item
        } else {
            env.savedPlaces.append(item)
        }
        env.locationService.updateOwnSavedPlaces(env.savedPlaces, republishIfChanged: true)
        resolveAddresses(for: env.savedPlaces)
        showToast(isEditing ? "Đã lưu thay đổi" : "Đã lưu địa điểm")
    }

    @discardableResult
    private func deletePlace(_ place: SavedPlaceItem) async -> Bool {
        guard !deletingIDs.contains(place.id), let coupleID = env.couple?.id else { return false }
        deletingIDs.insert(place.id)
        defer { deletingIDs.remove(place.id) }
        do {
            try await env.gateway.deleteSavedPlace(coupleId: coupleID, id: place.id)
            guard env.couple?.id == coupleID else { return false }
            env.savedPlaces.removeAll { $0.id == place.id }
            env.locationService.updateOwnSavedPlaces(env.savedPlaces, republishIfChanged: true)
            addressByID.removeValue(forKey: place.id)
            addressKeyByID.removeValue(forKey: place.id)
            resolvingAddressIDs.remove(place.id)
            if selectedPlaceID == place.id { selectedPlaceID = nil }
            deleteTarget = nil
            showToast("Đã xóa địa điểm")
            return true
        } catch {
            loadError = "Chưa thể xóa địa điểm. Kiểm tra kết nối rồi thử lại."
            return false
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        if reduceMotion {
            toastMessage = message
        } else {
            withAnimation(.easeOut(duration: 0.2)) { toastMessage = message }
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            if reduceMotion { toastMessage = nil }
            else { withAnimation(.easeIn(duration: 0.18)) { toastMessage = nil } }
        }
    }
}

private struct SavedPlaceEditorRoute: Identifiable {
    let id: UUID
    let existing: SavedPlaceItem?

    init(existing: SavedPlaceItem?) {
        self.existing = existing
        self.id = existing?.id ?? UUID()
    }
}

private struct SavedPlaceRow: View {
    let place: SavedPlaceItem
    let address: String
    let isHighlighted: Bool
    let isDeleting: Bool
    let onTap: () -> Void
    @ScaledMetric(relativeTo: .body) private var titleSize: CGFloat = 17

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 13) {
                Image(systemName: SavedPlaceIconResolver.symbol(for: place.name))
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(MapDesignTokens.primary)
                    .frame(width: 48, height: 48)
                    .background(MapDesignTokens.primarySoft, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name)
                        .font(.system(size: titleSize, weight: .semibold))
                        .foregroundStyle(MapDesignTokens.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(address)
                        .font(.system(size: 14))
                        .foregroundStyle(MapDesignTokens.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                Text("\(Int(place.radiusMeters)) m")
                    .font(.system(size: 15, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(MapDesignTokens.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MapDesignTokens.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 74)
            .padding(.horizontal, 1)
            .background(isHighlighted ? MapDesignTokens.primarySoft.opacity(0.8) : .clear)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Rectangle().fill(MapDesignTokens.divider).frame(height: 0.7) }
        }
        .buttonStyle(UsTwoTactileButtonStyle())
        .disabled(isDeleting)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(place.name), \(address), bán kính \(Int(place.radiusMeters)) mét")
        .accessibilityHint("Chạm để xem, chỉnh sửa hoặc xóa.")
    }
}

enum SavedPlaceIconResolver {
    static func symbol(for name: String) -> String {
        let value = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
        if contains(value, ["nha hang", "quan an", "restaurant", "food"]) { return "fork.knife" }
        if contains(value, ["truong", "dai hoc", "school", "university", "campus"]) { return "graduationcap" }
        if contains(value, ["thu vien", "library"]) { return "books.vertical" }
        if contains(value, ["cong ty", "van phong", "co quan", "office", "work"]) { return "briefcase" }
        if contains(value, ["ca phe", "cafe", "coffee"]) { return "cup.and.saucer" }
        if contains(value, ["benh vien", "hospital", "clinic"]) { return "cross.case" }
        if contains(value, ["cong vien", "park"]) { return "leaf" }
        if contains(value, ["sieu thi", "market", "grocery"]) { return "cart" }
        if contains(value, ["gym", "the hinh", "fitness"]) { return "dumbbell" }
        if contains(value, ["phong tro", "nha tro", "tro", "ktx", "ky tuc xa", "nha", "can ho", "home", "apartment"]) { return "house" }
        return "mappin"
    }

    private static func contains(_ value: String, _ keywords: [String]) -> Bool {
        keywords.contains { value.localizedStandardContains($0) }
    }
}

enum SavedPlaceAddressLookup {
    static func reverseGeocode(latitude: Double, longitude: Double) async -> String? {
        guard latitude.isFinite, (-90...90).contains(latitude), longitude.isFinite, (-180...180).contains(longitude) else { return nil }
        let location = CLLocation(latitude: latitude, longitude: longitude)
        let geocoder = CLGeocoder()
        guard let placemark = try? await geocoder.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "vi_VN")).first else { return nil }
        let street = [placemark.subThoroughfare, placemark.thoroughfare]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let district = placemark.subLocality ?? placemark.subAdministrativeArea
        let city = placemark.locality ?? placemark.administrativeArea
        var components: [String] = []
        if !street.isEmpty { components.append(street) }
        if let district, !district.isEmpty, !components.contains(where: { $0.localizedCaseInsensitiveContains(district) }) { components.append(district) }
        if let city, !city.isEmpty, !components.contains(where: { $0.localizedCaseInsensitiveContains(city) }) { components.append(city) }
        return components.isEmpty ? nil : components.joined(separator: ", ")
    }
}

private struct SavedPlacesOverviewMap: View {
    let places: [SavedPlaceItem]
    let selectedPlaceID: UUID?
    let googleMapsApiKey: String
    let isSatellite: Bool
    let onSelect: (UUID) -> Void

    private var recenterToken: Int {
        let placeKey = places.map { "\($0.id.uuidString):\($0.latitude):\($0.longitude):\($0.radiusMeters)" }.joined(separator: "|")
        return "\(selectedPlaceID?.uuidString ?? "all")|\(placeKey)".hashValue
    }

    var body: some View {
        VietnamWebMapView(
            googleMapsApiKey: googleMapsApiKey,
            ownPin: nil,
            partnerPin: nil,
            savedPlaces: places.map {
                VietnamWebMapView.SavedPlacePayload(
                    id: $0.id.uuidString,
                    name: $0.name,
                    lat: $0.latitude,
                    lng: $0.longitude,
                    radiusMeters: $0.radiusMeters,
                    symbolName: SavedPlaceIconResolver.symbol(for: $0.name),
                    isSelected: selectedPlaceID == $0.id
                )
            },
            showAllSavedPlaceRadii: true,
            fitSavedPlaces: true,
            isSatellite: isSatellite,
            selectedSavedPlaceID: selectedPlaceID?.uuidString,
            recenterToken: recenterToken,
            visibleBottomInset: 0,
            onSavedPlaceSelected: { rawID in
                guard let id = UUID(uuidString: rawID) else { return }
                onSelect(id)
            }
        )
        .accessibilityElement(children: .contain)
    }
}

private struct SavedPlaceEditorSheet: View {
    @EnvironmentObject private var env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("ustwo.map.preferredStyle") private var mapStylePreference = "standard"
    @FocusState private var focusedField: EditorField?
    let existing: SavedPlaceItem?
    let draftID: UUID
    let onSave: (SavedPlaceItem, Bool) async throws -> Void
    let onDelete: () async -> Bool

    @State private var name: String
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var radius: Double
    @State private var address: String?
    @State private var isResolvingAddress = false
    @State private var isChangingLocation = false
    @State private var searchQuery = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchRequestID = UUID()
    @State private var searchTask: Task<Void, Never>?
    @State private var isLocating = false
    @State private var locationError: String?
    @State private var saveError: String?
    @State private var isSaving = false
    @State private var isDeletingExisting = false
    @State private var radiusWasChanged = false
    @State private var showDiscardPrompt = false
    @State private var showDeleteConfirmation = false
    @State private var showLocationSettingsPrompt = false
    @State private var locationKey = ""

    private enum EditorField: Hashable { case name, search }
    private let originalName: String
    private let originalLatitude: Double?
    private let originalLongitude: Double?
    private let originalRadius: Double

    init(
        existing: SavedPlaceItem?,
        draftID: UUID,
        onSave: @escaping (SavedPlaceItem, Bool) async throws -> Void,
        onDelete: @escaping () async -> Bool
    ) {
        self.existing = existing
        self.draftID = draftID
        self.onSave = onSave
        self.onDelete = onDelete
        let initialName = existing?.name ?? ""
        let initialRadius = existing?.radiusMeters ?? 150
        originalName = initialName
        originalLatitude = existing?.latitude
        originalLongitude = existing?.longitude
        originalRadius = initialRadius
        _name = State(initialValue: initialName)
        _radius = State(initialValue: initialRadius)
        _coordinate = State(initialValue: existing.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) })
    }

    private var isEditing: Bool { existing != nil }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var nameLength: Int { trimmedName.unicodeScalars.count }
    private var isNameValid: Bool { (1...80).contains(nameLength) }
    private var hasValidCoordinate: Bool {
        guard let coordinate else { return false }
        return coordinate.latitude.isFinite && (-90...90).contains(coordinate.latitude)
            && coordinate.longitude.isFinite && (-180...180).contains(coordinate.longitude)
    }
    private var isRadiusValid: Bool {
        guard radius.isFinite else { return false }
        if isEditing && !radiusWasChanged { return (50...1000).contains(radius) }
        return (100...500).contains(radius) && Int(radius) % 50 == 0
    }
    private var isDirty: Bool {
        if !isEditing {
            return !trimmedName.isEmpty || coordinate != nil || radius != 150 || !searchQuery.isEmpty
        }
        guard let coordinate else { return true }
        return name != originalName || coordinate.latitude != originalLatitude || coordinate.longitude != originalLongitude || radius != originalRadius
    }
    private var canSave: Bool { isNameValid && hasValidCoordinate && isRadiusValid && !isSaving && env.authRoute == .ready && env.couple?.id != nil }
    private var coordinateKey: String {
        guard let coordinate else { return "none" }
        return "\(coordinate.latitude),\(coordinate.longitude)"
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button("Hủy") { cancelEditing() }
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(MapDesignTokens.primary)
                        .frame(minWidth: 52, minHeight: 44, alignment: .leading)
                    Spacer()
                }
                Text(isEditing ? "Sửa địa điểm" : "Thêm địa điểm")
                    .font(.system(size: 31, weight: .bold, design: .serif))
                    .foregroundStyle(MapDesignTokens.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 2)
                Text(isEditing
                     ? "Cập nhật vị trí và phạm vi nhận diện."
                     : "Chọn một nơi quen thuộc để người ấy dễ nhận ra trên bản đồ.")
                    .font(.system(size: 14.5))
                    .foregroundStyle(MapDesignTokens.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, -10)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Tên địa điểm")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(MapDesignTokens.text)
                    TextField("Ví dụ: Nhà, Công ty, Trường học", text: $name)
                        .font(.body)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled(false)
                        .focused($focusedField, equals: .name)
                        .usTwoInputField(isFocused: focusedField == .name, isError: nameLength > 80, minHeight: 50)
                        .accessibilityLabel("Tên địa điểm")
                    if nameLength > 80 {
                        validationText("Tên địa điểm không được vượt quá 80 ký tự.")
                    } else if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && focusedField == nil && isEditing {
                        validationText("Bạn chưa nhập tên địa điểm.")
                    }
                    Text("\(nameLength)/80 ký tự")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(nameLength > 80 ? UsTwoTheme.statusDanger : MapDesignTokens.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(MapDesignTokens.primarySoft.opacity(0.36), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(MapDesignTokens.divider.opacity(0.8), lineWidth: 0.8))

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: isEditing && !isChangingLocation ? "mappin.and.ellipse" : "magnifyingglass")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(MapDesignTokens.primary)
                        Text(isEditing && !isChangingLocation ? "Vị trí đã lưu" : "Chọn vị trí")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(MapDesignTokens.text)
                    }
                    if isEditing && !isChangingLocation {
                        locationSummary
                    } else {
                        searchSection
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(MapDesignTokens.primarySoft.opacity(0.36), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(MapDesignTokens.divider.opacity(0.8), lineWidth: 0.8))

                HStack(spacing: 8) {
                    Image(systemName: "map")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(MapDesignTokens.primary)
                    Text("Ghim vị trí chính xác")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(MapDesignTokens.text)
                }
                .padding(.horizontal, 2)

                SavedPlaceRadiusMap(
                    coordinate: coordinate,
                    initialCenter: env.locationService.lastOwnFix?.coordinate,
                    title: trimmedName.isEmpty ? "Địa điểm" : trimmedName,
                    radius: radius,
                    googleMapsApiKey: "",
                    isSatellite: mapStylePreference == "satellite"
                ) { selectedCoordinate in
                    focusedField = nil
                    UsTwoKeyboard.dismiss()
                    coordinate = selectedCoordinate
                    address = nil
                    isResolvingAddress = false
                    locationKey = ""
                    isChangingLocation = false
                    searchQuery = ""
                    searchResults = []
                    searchError = nil
                    locationError = nil
                    if let coordinate { resolveSelectedAddress(for: coordinate) }
                    UsTwoHaptics.light()
                }
                    .frame(height: 228)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityLabel("Bản đồ xem trước và vòng bán kính nhận diện")
                    .accessibilityHint("Chạm vào bản đồ để chọn vị trí")
                    .padding(7)
                    .background(MapDesignTokens.primarySoft.opacity(0.36), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(MapDesignTokens.divider.opacity(0.8), lineWidth: 0.8))

                if let coordinate {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(address ?? (isResolvingAddress ? "Đang xác định địa chỉ…" : "Chưa xác định được địa chỉ"))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(MapDesignTokens.text)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if address == nil {
                            Text("Đã chọn vị trí trên bản đồ")
                                .font(.system(size: 13.5))
                                .foregroundStyle(MapDesignTokens.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .onAppear { resolveSelectedAddress(for: coordinate) }
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(MapDesignTokens.surface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(MapDesignTokens.divider, lineWidth: 0.8))
                } else {
                    Text("Tìm địa chỉ hoặc dùng vị trí hiện tại để chọn địa điểm.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(MapDesignTokens.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                radiusControl
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(MapDesignTokens.primarySoft.opacity(0.36), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(MapDesignTokens.divider.opacity(0.8), lineWidth: 0.8))
                Text("Khi bạn ở trong phạm vi này, người ấy có thể thấy tên địa điểm trên bản đồ.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(MapDesignTokens.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(MapDesignTokens.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                if let saveError { validationText(saveError) }
                if let locationError { validationText(locationError) }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .background(MapDesignTokens.surface.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .usTwoKeyboardDismissToolbar(label: "Ẩn")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                if isEditing {
                    Button { showDeleteConfirmation = true } label: {
                        HStack(spacing: 7) {
                            if isDeletingExisting {
                                ProgressView().tint(UsTwoTheme.statusDanger)
                            } else {
                                Image(systemName: "trash")
                                    .font(.subheadline.weight(.semibold))
                            }
                            Text(isDeletingExisting ? "Đang xóa…" : "Xóa")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(UsTwoTheme.statusDanger)
                        .frame(minWidth: 86, minHeight: 50)
                        .padding(.horizontal, 10)
                        .background(UsTwoTheme.statusDanger.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(UsTwoTheme.statusDanger.opacity(0.28), lineWidth: 1)
                        }
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .disabled(isDeletingExisting || isSaving)
                    .accessibilityLabel(isDeletingExisting ? "Đang xóa địa điểm" : "Xóa địa điểm")
                }

                Button { Task { await saveDraft() } } label: {
                    HStack(spacing: 9) {
                        if isSaving { ProgressView().tint(UsTwoTheme.onAccent) }
                        Text(isSaving ? "Đang lưu…" : (isEditing ? "Lưu thay đổi" : "Lưu địa điểm"))
                            .font(.body.weight(.semibold))
                    }
                    .foregroundStyle(UsTwoTheme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(canSave ? MapDesignTokens.primary : MapDesignTokens.primary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(UsTwoTactileButtonStyle())
                .disabled(!canSave)
                .accessibilityLabel(isSaving ? "Đang lưu địa điểm" : (isEditing ? "Lưu thay đổi" : "Lưu địa điểm"))
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(MapDesignTokens.surface)
            .overlay(alignment: .top) { Divider().overlay(MapDesignTokens.divider) }
        }
        .background(SheetDismissAttemptProbe(isDirty: isDirty) { showDiscardPrompt = true }.frame(width: 0, height: 0))
        .confirmationDialog("Bỏ thay đổi?", isPresented: $showDiscardPrompt, titleVisibility: .visible) {
            Button("Tiếp tục chỉnh sửa", role: .cancel) { }
            Button("Bỏ thay đổi", role: .destructive) { dismiss() }
        } message: {
            Text("Những chỉnh sửa của bạn chưa được lưu.")
        }
        .confirmationDialog("Xóa địa điểm này?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("Xóa địa điểm", role: .destructive) { deleteExistingPlace() }
            Button("Hủy", role: .cancel) { }
        } message: {
            if let existing {
                Text("\(existing.name) sẽ bị xóa khỏi danh sách địa điểm quen thuộc của bạn.")
            }
        }
        .alert("Chưa bật vị trí", isPresented: $showLocationSettingsPrompt) {
            Button("Hủy", role: .cancel) { }
            Button("Mở Cài đặt") { openSettings() }
        } message: {
            Text("Bạn vẫn có thể tìm địa chỉ thủ công. Bật quyền vị trí nếu muốn dùng tọa độ hiện tại.")
        }
        .usTwoOnChange(of: coordinateKey) { _, _ in
            saveError = nil
        }
        .usTwoOnChange(of: searchQuery) { _, _ in queueLiveSearch() }
        .onDisappear { searchTask?.cancel() }
        .preferredColorScheme(.light)
        .onAppear {
            if let coordinate { resolveSelectedAddress(for: coordinate) }
        }
    }

    private var locationSummary: some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 20))
                .foregroundStyle(MapDesignTokens.primary)
                .accessibilityHidden(true)
            Text(address ?? (isResolvingAddress ? "Đang xác định địa chỉ…" : "Chưa xác định được địa chỉ"))
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(MapDesignTokens.text)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Đổi") {
                isChangingLocation = true
                searchQuery = ""
                searchResults = []
                locationError = nil
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(MapDesignTokens.primary)
            .frame(minWidth: 48, minHeight: 44)
        }
        .accessibilityElement(children: .contain)
    }

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(MapDesignTokens.secondary)
                    .padding(.leading, 13)
                    .accessibilityHidden(true)
                TextField("Tìm địa chỉ", text: $searchQuery)
                    .font(.system(size: 17))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($focusedField, equals: .search)
                    .padding(.horizontal, 11)
                    .frame(height: 50)
                    .onSubmit { runSearch() }
                    .accessibilityLabel("Tìm địa chỉ")
                if isSearching {
                    ProgressView()
                        .controlSize(.small)
                        .tint(MapDesignTokens.primary)
                        .padding(.horizontal, 8)
                        .accessibilityLabel("Đang tìm địa điểm")
                }
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(MapDesignTokens.secondary)
                            .frame(width: 40, height: 44)
                    }
                    .accessibilityLabel("Xóa nội dung tìm kiếm")
                }
            }
            .background(MapDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(MapDesignTokens.divider, lineWidth: 1))

            Button { Task { await useCurrentLocation() } } label: {
                HStack(spacing: 10) {
                    if isLocating { ProgressView().tint(MapDesignTokens.primary) }
                    else { Image(systemName: "location.north.line") }
                    Text(isLocating ? "Đang xác định vị trí…" : "Dùng vị trí hiện tại")
                }
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(MapDesignTokens.primary)
                .frame(minHeight: 44, alignment: .leading)
            }
            .disabled(isLocating)

            if let searchError { validationText(searchError) }
            if searchResults.isEmpty && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 && !isSearching && searchError == nil {
                Text("Chưa có kết quả phù hợp.")
                    .font(.caption)
                    .foregroundStyle(MapDesignTokens.secondary)
                    .padding(.horizontal, 2)
            }
            if !searchResults.isEmpty {
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(Array(searchResults.enumerated()), id: \.offset) { _, item in
                            Button { chooseSearchResult(item) } label: {
                                HStack(alignment: .top, spacing: 11) {
                                    Image(systemName: "mappin")
                                        .font(.system(size: 16))
                                        .foregroundStyle(MapDesignTokens.primary)
                                        .frame(width: 18)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name ?? item.placemark.name ?? "Địa điểm")
                                            .font(.system(size: 15.5, weight: .medium))
                                            .foregroundStyle(MapDesignTokens.text)
                                            .lineLimit(1)
                                        Text(item.placemark.title ?? "Địa chỉ không khả dụng")
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(MapDesignTokens.secondary)
                                            .lineLimit(2)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                                .contentShape(Rectangle())
                                .overlay(alignment: .bottom) { Rectangle().fill(MapDesignTokens.divider).frame(height: 0.7) }
                            }
                            .buttonStyle(UsTwoTactileButtonStyle())
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .frame(maxHeight: 300)
                .padding(.horizontal, 12)
                .background(MapDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(MapDesignTokens.divider, lineWidth: 1))
            }

            if isEditing && isChangingLocation {
                Button("Hủy đổi vị trí") {
                    isChangingLocation = false
                    searchQuery = ""
                    searchResults = []
                    searchError = nil
                    locationError = nil
                    UsTwoKeyboard.dismiss()
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(MapDesignTokens.secondary)
                .frame(minHeight: 42, alignment: .leading)
            }
        }
    }

    private var radiusControl: some View {
        VStack(spacing: 0) {
            Rectangle().fill(MapDesignTokens.divider).frame(height: 0.8)
            HStack(spacing: 10) {
                Text("Bán kính nhận diện")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(MapDesignTokens.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
                Spacer(minLength: 2)
                Text("\(Int(radius)) m")
                    .font(.system(size: 16, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(MapDesignTokens.text)
                    .frame(minWidth: 64, alignment: .trailing)
                    .accessibilityLabel("Bán kính hiện tại \(Int(radius)) mét")
                HStack(spacing: 0) {
                    Button { adjustRadius(direction: -1) } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 44, height: 42)
                    }
                    .disabled(radius <= 100)
                    .accessibilityLabel("Giảm bán kính 50 mét")
                    Rectangle().fill(MapDesignTokens.divider).frame(width: 1, height: 27)
                    Button { adjustRadius(direction: 1) } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 44, height: 42)
                    }
                    .disabled(radius >= 500)
                    .accessibilityLabel("Tăng bán kính 50 mét")
                }
                .foregroundStyle(MapDesignTokens.text)
                .background(MapDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(MapDesignTokens.divider, lineWidth: 1))
            }
            .frame(minHeight: 54)
            Rectangle().fill(MapDesignTokens.divider).frame(height: 0.8)
        }
        .accessibilityElement(children: .contain)
    }

    private func adjustRadius(direction: Int) {
        let current = radius
        let next: Double
        if current < 100 { next = 100 }
        else if current > 500 { next = 500 }
        else if direction > 0 { next = min(500, ceil(current / 50) * 50 + (current.truncatingRemainder(dividingBy: 50) == 0 ? 50 : 0)) }
        else { next = max(100, floor(current / 50) * 50 - (current.truncatingRemainder(dividingBy: 50) == 0 ? 50 : 0)) }
        radius = next
        radiusWasChanged = true
        UsTwoHaptics.light()
    }

    private func queueLiveSearch() {
        searchTask?.cancel()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestID = UUID()
        searchRequestID = requestID
        searchError = nil
        searchResults = []
        guard query.count >= 2 else {
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, searchRequestID == requestID else { return }
            await performSearch(query, requestID: requestID)
        }
    }

    private func runSearch() {
        searchTask?.cancel()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            searchResults = []
            searchError = query.isEmpty ? nil : "Nhập ít nhất 2 ký tự để tìm địa điểm."
            isSearching = false
            return
        }
        let requestID = UUID()
        searchRequestID = requestID
        isSearching = true
        searchError = nil
        searchTask = Task { @MainActor in await performSearch(query, requestID: requestID) }
    }

    private func performSearch(_ query: String, requestID: UUID) async {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = [.address, .pointOfInterest]
        let center = coordinate ?? env.locationService.lastOwnFix?.coordinate
            ?? CLLocationCoordinate2D(latitude: 16.0, longitude: 106.0)
        request.region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 0.18, longitudeDelta: 0.18))
        do {
            let response = try await MKLocalSearch(request: request).start()
            guard !Task.isCancelled,
                  searchRequestID == requestID,
                  query == searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            searchResults = Array(response.mapItems.prefix(8))
            if searchResults.isEmpty { searchError = "Không tìm thấy địa điểm phù hợp." }
        } catch {
            guard !Task.isCancelled, searchRequestID == requestID else { return }
            searchResults = []
            searchError = "Chưa thể tìm địa chỉ. Kiểm tra kết nối rồi thử lại."
        }
        if searchRequestID == requestID { isSearching = false }
    }

    private func chooseSearchResult(_ item: MKMapItem) {
        let newCoordinate = item.placemark.coordinate
        guard newCoordinate.latitude.isFinite, (-90...90).contains(newCoordinate.latitude), newCoordinate.longitude.isFinite, (-180...180).contains(newCoordinate.longitude) else {
            searchError = "Vị trí trong kết quả tìm kiếm không hợp lệ."
            return
        }
        coordinate = newCoordinate
        address = item.placemark.title ?? item.name
        if trimmedName.isEmpty, let suggestedName = item.name?.trimmingCharacters(in: .whitespacesAndNewlines), !suggestedName.isEmpty {
            name = suggestedName
        }
        searchResults = []
        searchQuery = ""
        searchError = nil
        locationError = nil
        isChangingLocation = false
        UsTwoKeyboard.dismiss()
        UsTwoHaptics.light()
    }

    private func useCurrentLocation() async {
        guard canUseCurrentLocation else {
            showLocationSettingsPrompt = true
            return
        }
        isLocating = true
        locationError = nil
        defer { isLocating = false }

        var fix = validCurrentFix(env.locationService.lastOwnFix)
        if fix == nil {
            env.locationService.requestLocationRefresh()
            for _ in 0..<20 {
                if Task.isCancelled { return }
                try? await Task.sleep(for: .milliseconds(250))
                fix = validCurrentFix(env.locationService.lastOwnFix)
                if fix != nil { break }
            }
        }
        guard let fix else {
            locationError = "Chưa lấy được vị trí đủ chính xác. Bạn vẫn có thể tìm địa chỉ thủ công."
            return
        }
        coordinate = fix.coordinate
        let fixedKey = "\(fix.coordinate.latitude),\(fix.coordinate.longitude)"
        locationKey = fixedKey
        isResolvingAddress = true
        let resolved = await SavedPlaceAddressLookup.reverseGeocode(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
        if locationKey == fixedKey {
            address = resolved
            isResolvingAddress = false
        }
        isChangingLocation = false
        searchQuery = ""
        searchResults = []
        UsTwoKeyboard.dismiss()
        UsTwoHaptics.light()
    }

    private var canUseCurrentLocation: Bool {
        #if USTWO_PREVIEW
        return env.locationService.lastOwnFix != nil
            || env.locationService.authorizationStatus == .authorizedAlways
            || env.locationService.authorizationStatus == .authorizedWhenInUse
        #else
        return env.locationService.authorizationStatus == .authorizedAlways
            || env.locationService.authorizationStatus == .authorizedWhenInUse
        #endif
    }

    private func validCurrentFix(_ fix: CLLocation?) -> CLLocation? {
        guard let fix,
              fix.coordinate.latitude.isFinite, (-90...90).contains(fix.coordinate.latitude),
              fix.coordinate.longitude.isFinite, (-180...180).contains(fix.coordinate.longitude),
              fix.horizontalAccuracy.isFinite, fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= 300 else { return nil }
        let age = env.clock.now.timeIntervalSince(fix.timestamp)
        guard age >= -60 && age <= LocationPrivacyService.maxFreshAgeSeconds else { return nil }
        return fix
    }

    private func resolveSelectedAddress(for coordinate: CLLocationCoordinate2D) {
        let key = "\(coordinate.latitude),\(coordinate.longitude)"
        guard locationKey != key, address == nil else { return }
        locationKey = key
        isResolvingAddress = true
        Task { @MainActor in
            let result = await SavedPlaceAddressLookup.reverseGeocode(latitude: coordinate.latitude, longitude: coordinate.longitude)
            guard locationKey == key, self.coordinateKey == key else { return }
            address = result
            isResolvingAddress = false
        }
    }

    private func cancelEditing() {
        UsTwoKeyboard.dismiss()
        if isDirty { showDiscardPrompt = true } else { dismiss() }
    }

    private func deleteExistingPlace() {
        guard existing != nil, !isDeletingExisting, !isSaving else { return }
        isDeletingExisting = true
        saveError = nil
        Task { @MainActor in
            let wasDeleted = await onDelete()
            isDeletingExisting = false
            if wasDeleted {
                dismiss()
            } else {
                saveError = "Chưa xóa được địa điểm. Kiểm tra kết nối rồi thử lại."
            }
        }
    }

    private func saveDraft() async {
        guard canSave, let coordinate else { return }
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        let item = SavedPlaceItem(
            id: draftID,
            name: trimmedName,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            radiusMeters: radius,
            notifyOnArrive: existing?.notifyOnArrive ?? false,
            notifyOnDepart: existing?.notifyOnDepart ?? false,
            arriveNote: existing?.arriveNote,
            departNote: existing?.departNote
        )
        do {
            try await onSave(item, isEditing)
            UsTwoHaptics.success()
            dismiss()
        } catch {
            saveError = isEditing ? "Chưa lưu được thay đổi. Nội dung của bạn vẫn được giữ lại." : "Chưa lưu được địa điểm. Nội dung của bạn vẫn được giữ lại."
        }
    }

    private func validationText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13.5))
            .foregroundStyle(UsTwoTheme.statusDanger)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(text)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

private struct SavedPlaceRadiusMap: View {
    let coordinate: CLLocationCoordinate2D?
    let initialCenter: CLLocationCoordinate2D?
    let title: String
    let radius: Double
    let googleMapsApiKey: String
    let isSatellite: Bool
    let onCoordinateSelected: (CLLocationCoordinate2D) -> Void

    private var coordinateKey: String { coordinate.map { "\($0.latitude),\($0.longitude)" } ?? "none" }
    private var recenterToken: Int { coordinateKey.hashValue }

    var body: some View {
        VietnamWebMapView(
            googleMapsApiKey: googleMapsApiKey,
            ownPin: nil,
            partnerPin: nil,
            savedPlaces: coordinate.map {
                [VietnamWebMapView.SavedPlacePayload(
                    id: "editor",
                    name: title,
                    lat: $0.latitude,
                    lng: $0.longitude,
                    radiusMeters: radius,
                    symbolName: SavedPlaceIconResolver.symbol(for: title),
                    isSelected: true
                )]
            } ?? [],
            fitSavedPlaces: coordinate != nil,
            isSatellite: isSatellite,
            selectedSavedPlaceID: coordinate == nil ? nil : "editor",
            initialCameraCenter: coordinate ?? initialCenter,
            initialCameraZoom: 15,
            recenterToken: recenterToken,
            visibleBottomInset: 0,
            onMapCoordinateSelected: { latitude, longitude in
                onCoordinateSelected(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
            }
        )
        .overlay(alignment: .bottom) {
            if coordinate == nil {
                Label("Chạm bản đồ để đặt ghim", systemImage: "hand.tap")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(MapDesignTokens.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(MapDesignTokens.surface.opacity(0.96), in: Capsule())
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .clipped()
    }
}

private struct SheetDismissAttemptProbe: UIViewControllerRepresentable {
    let isDirty: Bool
    let onAttempt: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(isDirty: isDirty, onAttempt: onAttempt) }

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        context.coordinator.isDirty = isDirty
        context.coordinator.onAttempt = onAttempt
        DispatchQueue.main.async {
            var current: UIViewController? = controller
            while let candidate = current {
                if let presentation = candidate.presentationController {
                    presentation.delegate = context.coordinator
                    break
                }
                current = candidate.parent
            }
        }
    }

    final class Coordinator: NSObject, UIAdaptivePresentationControllerDelegate {
        var isDirty: Bool
        var onAttempt: () -> Void

        init(isDirty: Bool, onAttempt: @escaping () -> Void) {
            self.isDirty = isDirty
            self.onAttempt = onAttempt
        }

        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool { !isDirty }
        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) { onAttempt() }
    }
}
