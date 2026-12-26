import CoreLocation
import MapKit
import SwiftUI

/// U10 / U46 / B03 — Địa điểm quen thuộc
/// - ZERO hardcoded fallback coordinates! Uses explicit MKLocalSearch / own GPS + mini-map circle preview.
/// - Clear paused banner when location sharing is turned off.
/// - Supports adding, editing, toggling arrive/depart notifications, and deleting places.
public struct SavedPlacesView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var places: [SavedPlaceItem] = []
    @State private var editingPlace: SavedPlaceItem?
    @State private var showAddSheet = false
    @State private var errorMessage: String?

    public var body: some View {
        ZStack {
            UsTwoTheme.background.ignoresSafeArea()

            List {
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.statusDanger)
                    }
                }

                Section(
                    header: Text("Địa điểm của bạn"),
                    footer: Text("Chỉ mình bạn bật/tắt thông báo đến hoặc rời cho từng nơi. Không lưu lịch sử di chuyển.")
                ) {
                    if places.isEmpty {
                        Text("Chưa có địa điểm quen thuộc (Nhà, Trường, Công ty...).")
                            .font(.subheadline)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(places) { place in
                            Button {
                                editingPlace = place
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        Text(place.name)
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(UsTwoTheme.textPrimary)
                                        Spacer()
                                        Text("\(Int(place.radiusMeters)) m")
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(UsTwoTheme.textSecondary)
                                    }
                                    Text(summaryLine(for: place))
                                        .font(.caption)
                                        .foregroundStyle(UsTwoTheme.textSecondary)
                                }
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button("Xóa", role: .destructive) {
                                    Task { await deletePlace(place) }
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Địa điểm quen thuộc")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(UsTwoTheme.accent)
                }
                .accessibilityLabel("Thêm địa điểm quen thuộc")
            }
        }
        .sheet(isPresented: $showAddSheet) {
            SavedPlaceEditorSheet(
                existing: nil,
                partnerName: env.partnerDisplayLabel,
                ownCoordinate: env.locationService.lastOwnFix?.coordinate
            ) { saved in
                Task { await persistPlace(saved) }
            }
        }
        .sheet(item: $editingPlace) { place in
            SavedPlaceEditorSheet(
                existing: place,
                partnerName: env.partnerDisplayLabel,
                ownCoordinate: env.locationService.lastOwnFix?.coordinate
            ) { saved in
                Task { await persistPlace(saved) }
            }
        }
        .task {
            places = (try? await env.gateway.fetchSavedPlaces()) ?? []
        }
    }

    private func summaryLine(for place: SavedPlaceItem) -> String {
        let p = env.partnerDisplayLabel
        let arrive = place.notifyOnArrive ? "Báo \(p) khi đến" : "Tắt báo đến"
        let depart = place.notifyOnDepart ? "Báo \(p) khi rời" : "Tắt báo rời"
        return "\(arrive) · \(depart)"
    }

    private func persistPlace(_ item: SavedPlaceItem) async {
        guard let cid = env.couple?.id else { return }
        do {
            try await env.gateway.savePlace(coupleId: cid, place: item)
            if let idx = places.firstIndex(where: { $0.id == item.id }) {
                places[idx] = item
            } else {
                places.append(item)
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deletePlace(_ place: SavedPlaceItem) async {
        do {
            try await env.gateway.deleteSavedPlace(id: place.id)
            places.removeAll { $0.id == place.id }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct SavedPlaceEditorSheet: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.dismiss) private var dismiss
    let existing: SavedPlaceItem?
    let partnerName: String
    let ownCoordinate: CLLocationCoordinate2D?
    let onSave: (SavedPlaceItem) -> Void

    @State private var name = ""
    @State private var radius: Double = 150
    @State private var notifyArrive = true
    @State private var notifyDepart = false
    @State private var arriveNote = "Mình vừa tới nơi an toàn rồi"
    @State private var departNote = "Mình chuẩn bị rời đi"

    @State private var searchQuery = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var pickedCoord: CLLocationCoordinate2D?
    @State private var pickedAddress: String?
    @State private var searchError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Tên địa điểm") {
                    TextField("VD: Nhà, Công ty, Trường học", text: $name)
                }

                Section(header: Text("Vị trí & Bán kính")) {
                    HStack {
                        TextField("Tìm địa chỉ hoặc tên nơi...", text: $searchQuery)
                            .submitLabel(.search)
                            .onSubmit { Task { await runSearch() } }
                        Button("Tìm") { Task { await runSearch() } }
                            .foregroundStyle(UsTwoTheme.accent)
                    }

                    if let ownCoordinate {
                        Button {
                            pickedCoord = ownCoordinate
                            pickedAddress = "Vị trí hiện tại của tôi"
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
                            pickedCoord = item.placemark.coordinate
                            pickedAddress = item.name ?? item.placemark.title
                            if name.isEmpty { name = item.name ?? "" }
                            searchResults = []
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name ?? "Địa điểm").font(.subheadline.weight(.medium)).foregroundStyle(UsTwoTheme.textPrimary)
                                if let title = item.placemark.title {
                                    Text(title).font(.caption).foregroundStyle(UsTwoTheme.textSecondary).lineLimit(1)
                                }
                            }
                        }
                    }

                    if let coord = pickedCoord {
                        #if USTWO_PREVIEW
                        Map(initialPosition: .region(MKCoordinateRegion(
                            center: coord,
                            span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                        ))) {
                            Marker(name.isEmpty ? "Địa điểm" : name, coordinate: coord)
                                .tint(UsTwoTheme.accent)
                            MapCircle(center: coord, radius: radius)
                                .foregroundStyle(UsTwoTheme.accent.opacity(0.12))
                                .stroke(UsTwoTheme.accent.opacity(0.45), lineWidth: 1)
                        }
                        .frame(height: 160)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                        #else
                        VietnamMemoryPinsWebMapView(
                            googleMapsApiKey: env.googleMapsApiKey,
                            pins: [
                                VietnamMemoryPinsWebMapView.MemoryPinPayload(
                                    id: existing?.id ?? UUID(),
                                    lat: coord.latitude,
                                    lng: coord.longitude,
                                    title: name.isEmpty ? "Địa điểm" : name,
                                    status: "visited",
                                    photoBase64: nil
                                )
                            ],
                            onSelectPin: { _ in }
                        )
                        .frame(height: 170)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                        #endif

                        if let pickedAddress {
                            Text(pickedAddress)
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    } else {
                        Text("Chưa chọn tọa độ. Tìm địa chỉ hoặc dùng vị trí hiện tại để tiếp tục.")
                            .font(.caption)
                            .foregroundStyle(UsTwoTheme.textSecondary)
                    }

                    Stepper("Bán kính nhận diện: \(Int(radius)) m", value: $radius, in: 100...500, step: 50)
                }

                Section("Thông báo cho \(partnerName)") {
                    Toggle("Báo \(partnerName) khi tôi đến", isOn: $notifyArrive)
                        .tint(UsTwoTheme.accent)
                    if notifyArrive {
                        TextField("Lời nhắn khi đến", text: $arriveNote)
                    }
                    Toggle("Báo \(partnerName) khi tôi rời đi", isOn: $notifyDepart)
                        .tint(UsTwoTheme.accent)
                    if notifyDepart {
                        TextField("Lời nhắn khi rời đi", text: $departNote)
                    }
                }
            }
            .navigationTitle(existing == nil ? "Thêm địa điểm" : "Sửa địa điểm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        guard let coord = pickedCoord, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        let item = SavedPlaceItem(
                            id: existing?.id ?? UUID(),
                            name: name.trimmingCharacters(in: .whitespaces),
                            latitude: coord.latitude,
                            longitude: coord.longitude,
                            radiusMeters: radius,
                            notifyOnArrive: notifyArrive,
                            notifyOnDepart: notifyDepart,
                            arriveNote: arriveNote,
                            departNote: departNote
                        )
                        onSave(item)
                        dismiss()
                    }
                    .disabled(pickedCoord == nil || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let e = existing {
                    name = e.name
                    radius = e.radiusMeters
                    notifyArrive = e.notifyOnArrive
                    notifyDepart = e.notifyOnDepart
                    arriveNote = e.arriveNote ?? arriveNote
                    departNote = e.departNote ?? departNote
                    pickedCoord = CLLocationCoordinate2D(latitude: e.latitude, longitude: e.longitude)
                    pickedAddress = String(format: "%.4f, %.4f", e.latitude, e.longitude)
                }
            }
        }
    }

    private func runSearch() async {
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
            searchError = "Không tìm được lúc này."
        }
    }
}
