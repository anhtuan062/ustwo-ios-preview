import MapKit
import SwiftUI

/// T07 (V1.2): Album (by month, trips, places, duo, favorites) & Explicit Memory Map (visited vs planned pins; NEVER inferred from background GPS).
public struct AlbumAndMemoryMapView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var selectedSection = 0
    @State private var albumFilter = "Tất cả"
    @State private var pins: [MemoryPinItem] = []
    @State private var showAddPin = false
    @State private var newPinTitle = ""
    @State private var newPinNote = ""
    @State private var newPinStatus = "visited"

    private let filters = ["Tất cả", "Theo tháng", "Chuyến đi", "Ảnh đôi", "Yêu thích"]

    public var body: some View {
        VStack(spacing: 0) {
            Picker("Chế độ xem", selection: $selectedSection) {
                Text("Album ảnh").tag(0)
                Text("Bản đồ kỷ niệm").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(12)

            if selectedSection == 0 {
                albumGridView
            } else {
                memoryMapView
            }
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Album & Bản đồ kỷ niệm")
        .toolbar {
            if selectedSection == 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAddPin = true } label: {
                        Label("Ghim nơi", systemImage: "mappin.and.ellipse")
                    }
                }
            }
        }
        .sheet(isPresented: $showAddPin) {
            NavigationStack {
                Form {
                    TextField("Tên địa điểm kỷ niệm", text: $newPinTitle)
                    TextField("Ghi chú ngắn", text: $newPinNote)
                    Picker("Trạng thái", selection: $newPinStatus) {
                        Text("Đã cùng nhau đến").tag("visited")
                        Text("Dự định sẽ đi").tag("planned")
                    }
                    .pickerStyle(.segmented)
                }
                .navigationTitle("Thêm ghim kỷ niệm")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Hủy") { showAddPin = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Lưu") {
                            guard let cid = env.couple?.id, !newPinTitle.isEmpty else { return }
                            let coord = env.locationService.lastOwnFix?.coordinate ?? CLLocationCoordinate2D(latitude: 10.7769, longitude: 106.7009)
                            let pin = MemoryPinItem(id: UUID(), title: newPinTitle, note: newPinNote.isEmpty ? nil : newPinNote, status: newPinStatus, latitude: coord.latitude, longitude: coord.longitude, visitedDate: newPinStatus == "visited" ? env.clock.now : nil)
                            pins.append(pin)
                            Task { try? await env.gateway.addMemoryPin(coupleId: cid, pin: pin) }
                            newPinTitle = ""
                            newPinNote = ""
                            showAddPin = false
                        }
                    }
                }
            }
        }
        .task {
            if let cid = env.couple?.id {
                pins = (try? await env.gateway.fetchMemoryPins(coupleId: cid)) ?? []
            }
        }
    }

    private var albumGridView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(filters, id: \.self) { f in
                            Button(f) { albumFilter = f }
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(albumFilter == f ? UsTwoTheme.accent : UsTwoTheme.surface)
                                .foregroundStyle(albumFilter == f ? .white : UsTwoTheme.textPrimary)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 16)
                }

                if env.moments.isEmpty {
                    UsTwoEmptyStateView(
                        icon: "photo.on.rectangle",
                        title: "Album đang chờ những khoảnh khắc đầu tiên",
                        subtitle: "Chỉ những ảnh bạn chọn \"Gửi khoảnh khắc\" mới xuất hiện ở đây. Ảnh gửi riêng trong chat sẽ không tự vào album."
                    )
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(env.moments) { moment in
                            VStack(alignment: .leading, spacing: 6) {
                                RoundedRectangle(cornerRadius: 14)
                                    .fill(UsTwoTheme.surfaceElevated)
                                    .frame(height: 150)
                                    .overlay {
                                        if let data = moment.localThumbnailData, let img = UIImage(data: data) {
                                            Image(uiImage: img).resizable().scaledToFill().clipShape(RoundedRectangle(cornerRadius: 14))
                                        } else {
                                            Image(systemName: "photo.fill").font(.title).foregroundStyle(UsTwoTheme.accent)
                                        }
                                    }
                                Text(moment.caption ?? "Khoảnh khắc").font(.subheadline.weight(.medium)).lineLimit(1)
                                Text(moment.createdAt.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption2)
                                    .foregroundStyle(UsTwoTheme.textSecondary)
                            }
                            .onTapGesture { env.replyToMoment(moment) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 20)
        }
    }

    private var memoryMapView: some View {
        VStack(spacing: 0) {
            Map {
                ForEach(pins) { pin in
                    Marker(
                        pin.title,
                        systemImage: pin.status == "visited" ? "heart.fill" : "star.fill",
                        coordinate: CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
                    )
                    .tint(pin.status == "visited" ? UsTwoTheme.accent : .orange)
                }
            }
            .frame(maxHeight: .infinity)

            HStack {
                Label("Đã đến (\(pins.filter { $0.status == "visited" }.count))", systemImage: "heart.fill")
                    .foregroundStyle(UsTwoTheme.accent)
                Spacer()
                Label("Dự định (\(pins.filter { $0.status == "planned" }.count))", systemImage: "star.fill")
                    .foregroundStyle(.orange)
            }
            .font(.caption.weight(.semibold))
            .padding(14)
            .background(UsTwoTheme.surface)
        }
    }
}
