import CoreLocation
import SwiftUI

/// T08 (V1.3): Familiar Saved Places (owner-controlled arrival/departure alerts, dwell/accuracy/cooldown guards; NOT GPS history).
public struct SavedPlacesView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var places: [SavedPlaceItem] = []
    @State private var showAdd = false
    @State private var name = ""
    @State private var radius: Double = 150
    @State private var notifyArrive = true
    @State private var notifyDepart = false
    @State private var arriveNote = "Mình vừa tới nơi an toàn rồi nè"
    @State private var departNote = "Mình chuẩn bị rời đi"

    public var body: some View {
        List {
            Section(footer: Text("Chỉ người mang máy mới bật/tắt thông báo đến hoặc rời từng nơi. Khi dừng chia sẻ vị trí, mọi thông báo địa điểm cũng tự dừng theo.")) {
                if places.isEmpty {
                    Text("Chưa có địa điểm quen thuộc (Nhà, Trường, Công ty...).")
                        .foregroundStyle(UsTwoTheme.textSecondary)
                } else {
                    ForEach(places) { place in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(place.name).font(.headline)
                            Text("Bán kính \(Int(place.radiusMeters))m • \(place.notifyOnArrive ? "Báo khi đến" : "Tắt báo đến") • \(place.notifyOnDepart ? "Báo khi rời" : "Tắt báo rời")")
                                .font(.caption)
                                .foregroundStyle(UsTwoTheme.textSecondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Địa điểm quen thuộc")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showAdd) {
            NavigationStack {
                Form {
                    TextField("Tên nơi (VD: Nhà, Văn phòng)", text: $name)
                    Stepper("Bán kính: \(Int(radius)) m", value: $radius, in: 100...500, step: 50)
                    Toggle("Thông báo cho người ấy khi mình đến", isOn: $notifyArrive)
                    if notifyArrive { TextField("Lời nhắn khi đến", text: $arriveNote) }
                    Toggle("Thông báo cho người ấy khi mình rời đi", isOn: $notifyDepart)
                    if notifyDepart { TextField("Lời nhắn khi rời đi", text: $departNote) }
                }
                .navigationTitle("Thêm địa điểm quen thuộc")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Hủy") { showAdd = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Lưu") {
                            guard let cid = env.couple?.id, !name.isEmpty else { return }
                            let coord = env.locationService.lastOwnFix?.coordinate ?? CLLocationCoordinate2D(latitude: 10.7769, longitude: 106.7009)
                            let item = SavedPlaceItem(
                                id: UUID(), name: name, latitude: coord.latitude, longitude: coord.longitude,
                                radiusMeters: radius, notifyOnArrive: notifyArrive, notifyOnDepart: notifyDepart,
                                arriveNote: arriveNote, departNote: departNote
                            )
                            places.append(item)
                            Task { try? await env.gateway.savePlace(coupleId: cid, place: item) }
                            name = ""
                            showAdd = false
                        }
                    }
                }
            }
        }
        .task {
            places = (try? await env.gateway.fetchSavedPlaces()) ?? []
        }
    }
}
