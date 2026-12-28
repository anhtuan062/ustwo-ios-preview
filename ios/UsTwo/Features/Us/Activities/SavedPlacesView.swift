import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Owner-only saved places list and editor. The partner receives only an authorized matched label.
public struct SavedPlacesView: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    public init(initialEditPlaceID: UUID? = nil) {
        self.initialEditPlaceID = initialEditPlaceID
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
        .onChange(of: savedPlacesScopeKey) { _, newScopeKey in
            handleSavedPlacesScopeChange(newScopeKey)
        }
        .onChange(of: places) { _, newPlaces in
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

        SavedPlacesOverviewMap(places: places, selectedPlaceID: selectedPlaceID) { id in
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
                    onTap: { openEditor(place) },
                    onDelete: { requestDelete(place) }
                )
                .id(place.id)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) { requestDelete(place) } label: {
                        Label("Xóa", systemImage: "trash")
                    }
                    .disabled(deletingIDs.contains(place.id))
                }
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
            Button("Đóng") { dismiss() }
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(MapDesignTokens.primary)
                .frame(minWidth: 52, minHeight: 44, alignment: .leading)
                .accessibilityLabel("Đóng địa điểm quen thuộc")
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
                addressByID[id] = address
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
    let onDelete: () -> Void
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
        .accessibilityHint("Chạm để chỉnh sửa. Vuốt sang trái để xóa.")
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
        if contains(value, ["nha", "can ho", "home", "apartment"]) { return "house" }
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
    let onSelect: (UUID) -> Void
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasFittedInitialPlaces = false

    var body: some View {
        Map(position: $cameraPosition, interactionModes: [.pan, .zoom]) {
            ForEach(places) { place in
                let coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
                MapCircle(center: coordinate, radius: place.radiusMeters)
                    .foregroundStyle(MapDesignTokens.primary.opacity(0.12))
                    .stroke(MapDesignTokens.primary.opacity(0.75), lineWidth: 1.2)
                Annotation(place.name, coordinate: coordinate, anchor: .bottom) {
                    Button { onSelect(place.id) } label: {
                        Image(systemName: selectedPlaceID == place.id ? "mappin.circle.fill" : "mappin.circle")
                            .font(.system(size: selectedPlaceID == place.id ? 33 : 29, weight: .medium))
                            .foregroundStyle(MapDesignTokens.primary)
                            .background(.white, in: Circle())
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                            .scaleEffect(selectedPlaceID == place.id ? 1.08 : 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Chọn ghim \(place.name)")
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
        .onAppear { fitAllPlaces() }
        .onChange(of: selectedPlaceID) { _, id in
            guard let id, let place = places.first(where: { $0.id == id }) else { return }
            cameraPosition = .region(Self.region(center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), radius: place.radiusMeters))
        }
        .accessibilityElement(children: .contain)
    }

    private func fitAllPlaces() {
        guard !hasFittedInitialPlaces, !places.isEmpty else { return }
        hasFittedInitialPlaces = true
        let coordinates = places.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        let minLatitude = coordinates.map(\.latitude).min() ?? 21.0
        let maxLatitude = coordinates.map(\.latitude).max() ?? minLatitude
        let minLongitude = coordinates.map(\.longitude).min() ?? 105.0
        let maxLongitude = coordinates.map(\.longitude).max() ?? minLongitude
        let center = CLLocationCoordinate2D(latitude: (minLatitude + maxLatitude) / 2, longitude: (minLongitude + maxLongitude) / 2)
        let maxRadius = places.map(\.radiusMeters).max() ?? 150
        if places.count == 1 {
            cameraPosition = .region(Self.region(center: center, radius: maxRadius))
        } else {
            let latitudeDelta = max(0.008, (maxLatitude - minLatitude) * 1.45 + maxRadius * 2 / 111_000)
            let longitudeScale = max(0.25, abs(cos(center.latitude * .pi / 180)))
            let longitudeDelta = max(0.008, (maxLongitude - minLongitude) * 1.45 + maxRadius * 2 / (111_000 * longitudeScale))
            cameraPosition = .region(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)))
        }
    }

    private static func region(center: CLLocationCoordinate2D, radius: Double) -> MKCoordinateRegion {
        let latitudeDelta = max(0.006, radius * 3.2 / 111_000)
        let longitudeDelta = max(0.006, latitudeDelta / max(0.25, abs(cos(center.latitude * .pi / 180))))
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta))
    }
}

private struct SavedPlaceEditorSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedField: EditorField?
    let existing: SavedPlaceItem?
    let draftID: UUID
    let onSave: (SavedPlaceItem, Bool) async throws -> Void
    let onDelete: () async -> Bool

    @State private var name: String
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var radius: Double
    @State private var address: String?
    @State private var isChangingLocation = false
    @State private var searchQuery = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchRequestID = UUID()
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

                VStack(alignment: .leading, spacing: 8) {
                    Text("Tên địa điểm")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(MapDesignTokens.text)
                    TextField("Ví dụ: Nhà, Công ty, Trường học", text: $name)
                        .font(.system(size: 17))
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled(false)
                        .focused($focusedField, equals: .name)
                        .padding(.horizontal, 15)
                        .frame(minHeight: 53)
                        .background(MapDesignTokens.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(MapDesignTokens.divider, lineWidth: 1))
                        .accessibilityLabel("Tên địa điểm")
                    if nameLength > 80 {
                        validationText("Tên địa điểm không được vượt quá 80 ký tự.")
                    } else if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && focusedField == nil && isEditing {
                        validationText("Bạn chưa nhập tên địa điểm.")
                    }
                }

                if isEditing && !isChangingLocation {
                    locationSummary
                } else {
                    searchSection
                }

                SavedPlaceRadiusMap(coordinate: coordinate, title: trimmedName.isEmpty ? "Địa điểm" : trimmedName, radius: radius) { selectedCoordinate in
                    coordinate = selectedCoordinate
                    address = nil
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

                if let coordinate {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(address ?? "Đang xác định địa chỉ…")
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
                } else {
                    Text("Tìm địa chỉ hoặc dùng vị trí hiện tại để chọn địa điểm.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(MapDesignTokens.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                radiusControl
                Text("Khi bạn ở trong phạm vi này, người ấy có thể thấy tên địa điểm trên bản đồ.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(MapDesignTokens.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, -8)

                if let saveError { validationText(saveError) }
                if let locationError { validationText(locationError) }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .background(MapDesignTokens.surface.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 10) {
                if isEditing {
                    Button { showDeleteConfirmation = true } label: {
                        HStack(spacing: 7) {
                            if isDeletingExisting {
                                ProgressView().tint(.red)
                            } else {
                                Image(systemName: "trash")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            Text(isDeletingExisting ? "Đang xóa…" : "Xóa")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.red)
                        .frame(minWidth: 82, minHeight: 54)
                        .padding(.horizontal, 9)
                        .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(UsTwoTactileButtonStyle())
                    .disabled(isDeletingExisting || isSaving)
                    .accessibilityLabel(isDeletingExisting ? "Đang xóa địa điểm" : "Xóa địa điểm")
                }

                Button { Task { await saveDraft() } } label: {
                    HStack(spacing: 9) {
                        if isSaving { ProgressView().tint(.white) }
                        Text(isSaving ? "Đang lưu…" : (isEditing ? "Lưu thay đổi" : "Lưu địa điểm"))
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(canSave ? MapDesignTokens.primary : MapDesignTokens.primary.opacity(0.48), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(UsTwoTactileButtonStyle())
                .disabled(!canSave)
                .accessibilityLabel(isSaving ? "Đang lưu địa điểm" : (isEditing ? "Lưu thay đổi" : "Lưu địa điểm"))
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(MapDesignTokens.surface)
        }
        .background(SheetDismissAttemptProbe(isDirty: isDirty) { showDiscardPrompt = true }.frame(width: 0, height: 0))
        .alert("Bỏ thay đổi?", isPresented: $showDiscardPrompt) {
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
        .onChange(of: coordinateKey) { _, _ in
            saveError = nil
        }
        .onChange(of: searchQuery) { _, _ in
            searchRequestID = UUID()
            searchResults = []
            searchError = nil
            isSearching = false
        }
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
            Text(address ?? "Đang xác định địa chỉ…")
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
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(MapDesignTokens.secondary)
                            .frame(width: 40, height: 44)
                    }
                    .accessibilityLabel("Xóa nội dung tìm kiếm")
                }
                Rectangle().fill(MapDesignTokens.divider).frame(width: 1, height: 28)
                Button { runSearch() } label: {
                    Group {
                        if isSearching { ProgressView().tint(MapDesignTokens.primary) }
                        else { Text("Tìm").font(.system(size: 16, weight: .semibold)) }
                    }
                    .foregroundStyle(MapDesignTokens.primary)
                    .frame(minWidth: 58, minHeight: 50)
                }
                .disabled(searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
                .accessibilityLabel("Tìm địa chỉ")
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
            if !searchResults.isEmpty {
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

    private func runSearch() {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchResults = []
            searchError = nil
            return
        }
        let requestID = UUID()
        searchRequestID = requestID
        isSearching = true
        searchError = nil
        Task { @MainActor in
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            if let coordinate {
                let region = MKCoordinateRegion(center: coordinate, span: MKCoordinateSpan(latitudeDelta: 0.18, longitudeDelta: 0.18))
                request.region = region
            }
            do {
                let response = try await MKLocalSearch(request: request).start()
                guard searchRequestID == requestID, query == searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                searchResults = Array(response.mapItems.prefix(5))
                if searchResults.isEmpty { searchError = "Không tìm thấy địa chỉ phù hợp." }
            } catch {
                guard searchRequestID == requestID else { return }
                searchResults = []
                searchError = "Chưa thể tìm địa chỉ. Kiểm tra kết nối rồi thử lại."
            }
            if searchRequestID == requestID { isSearching = false }
        }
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
        address = await SavedPlaceAddressLookup.reverseGeocode(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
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
        Task { @MainActor in
            let result = await SavedPlaceAddressLookup.reverseGeocode(latitude: coordinate.latitude, longitude: coordinate.longitude)
            guard locationKey == key, self.coordinateKey == key else { return }
            address = result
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
            .foregroundStyle(Color.red)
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
    let title: String
    let radius: Double
    let onCoordinateSelected: (CLLocationCoordinate2D) -> Void
    @State private var cameraPosition: MapCameraPosition
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var lastCoordinateKey: String

    init(coordinate: CLLocationCoordinate2D?, title: String, radius: Double, onCoordinateSelected: @escaping (CLLocationCoordinate2D) -> Void) {
        self.coordinate = coordinate
        self.title = title
        self.radius = radius
        self.onCoordinateSelected = onCoordinateSelected
        let key = coordinate.map { "\($0.latitude),\($0.longitude)" } ?? "none"
        _lastCoordinateKey = State(initialValue: key)
        _cameraPosition = State(initialValue: coordinate.map { .region(Self.region(center: $0, radius: radius)) } ?? .automatic)
    }

    private var coordinateKey: String { coordinate.map { "\($0.latitude),\($0.longitude)" } ?? "none" }

    var body: some View {
        Group {
            if let coordinate {
                MapReader { proxy in
                    Map(position: $cameraPosition, interactionModes: [.pan, .zoom]) {
                        MapCircle(center: coordinate, radius: radius)
                            .foregroundStyle(MapDesignTokens.primary.opacity(0.12))
                            .stroke(MapDesignTokens.primary.opacity(0.75), lineWidth: 1.3)
                        Annotation(title, coordinate: coordinate, anchor: .bottom) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 34, weight: .medium))
                                .foregroundStyle(MapDesignTokens.primary)
                                .background(.white, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                .accessibilityLabel("Ghim \(title)")
                        }
                    }
                    .mapStyle(.standard(elevation: .flat, emphasis: .muted))
                    .simultaneousGesture(SpatialTapGesture().onEnded { value in
                        guard let selected = proxy.convert(value.location, from: .local),
                              selected.latitude.isFinite, (-90...90).contains(selected.latitude),
                              selected.longitude.isFinite, (-180...180).contains(selected.longitude) else { return }
                        onCoordinateSelected(selected)
                    })
                    .onMapCameraChange(frequency: .onEnd) { context in visibleRegion = context.region }
                    .onChange(of: coordinateKey) { _, newKey in
                        guard newKey != lastCoordinateKey else { return }
                        lastCoordinateKey = newKey
                        cameraPosition = .region(Self.region(center: coordinate, radius: radius))
                    }
                    .onChange(of: radius) { _, newRadius in
                        let required = Self.region(center: coordinate, radius: newRadius)
                        if let visibleRegion,
                           visibleRegion.span.latitudeDelta >= required.span.latitudeDelta,
                           visibleRegion.span.longitudeDelta >= required.span.longitudeDelta { return }
                        cameraPosition = .region(required)
                    }
                }
            } else {
                MapReader { proxy in
                    Map(position: $cameraPosition, interactionModes: [.pan, .zoom])
                        .mapStyle(.standard(elevation: .flat, emphasis: .muted))
                        .simultaneousGesture(SpatialTapGesture().onEnded { value in
                            guard let selected = proxy.convert(value.location, from: .local),
                                  selected.latitude.isFinite, (-90...90).contains(selected.latitude),
                                  selected.longitude.isFinite, (-180...180).contains(selected.longitude) else { return }
                            onCoordinateSelected(selected)
                        })
                        .overlay(alignment: .bottom) {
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
            }
        }
        .clipped()
    }

    private static func region(center: CLLocationCoordinate2D, radius: Double) -> MKCoordinateRegion {
        let latitudeDelta = max(0.006, radius * 3.2 / 111_000)
        let longitudeDelta = max(0.006, latitudeDelta / max(0.25, abs(cos(center.latitude * .pi / 180))))
        return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta))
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
