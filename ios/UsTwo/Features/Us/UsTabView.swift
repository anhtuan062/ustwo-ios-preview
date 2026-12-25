import SwiftUI

/// Tab 5: Hai đứa — Organized hub for Memories (Album/Journal/Letters/Milestones),
/// Quick Interactions & Drawing (V1.1), Shared Activities (V1.3), Together World (V2.0, toggleable),
/// Profile (4 sections), and Privacy & Devices. No extra tabs added.
public struct UsTabView: View {
    @Environment(AppEnvironment.self) private var env

    public var body: some View {
        NavigationStack {
            List {
                Section("Kỷ niệm & Thư") {
                    NavigationLink { AlbumAndMemoryMapView() } label: {
                        Label("Album & Bản đồ kỷ niệm", systemImage: "photo.stack.fill")
                    }
                    NavigationLink { JournalView() } label: {
                        Label("Nhật ký chung", systemImage: "book.pages.fill")
                    }
                    NavigationLink { LettersHubView() } label: {
                        Label("Thư tình, Hộp thời gian & Phiếu quà tặng", systemImage: "envelope.open.fill")
                    }
                    NavigationLink { MilestonesView() } label: {
                        Label("Cột mốc & Đếm ngược", systemImage: "calendar.badge.clock")
                    }
                }

                Section("Tương tác nhanh") {
                    NavigationLink { QuickInteractionsView() } label: {
                        Label("Chạm đồng thời, Nhớ & Chúc ngủ ngon", systemImage: "hand.tap.fill")
                    }
                    NavigationLink { SharedDrawingView() } label: {
                        Label("Bảng vẽ chung", systemImage: "pencil.and.scribble")
                    }
                }

                Section("Hoạt động chung") {
                    NavigationLink { DuoPhotoView() } label: {
                        Label("Ảnh đôi mỗi ngày", systemImage: "rectangle.split.2x1.fill")
                    }
                    NavigationLink { SavedPlacesView() } label: {
                        Label("Địa điểm quen thuộc", systemImage: "mappin.and.ellipse")
                    }
                    NavigationLink { DateAndSleepView() } label: {
                        Label("Buổi hẹn & Chế độ ngủ", systemImage: "moon.stars.fill")
                    }
                    NavigationLink { CalendarAndListsView() } label: {
                        Label("Lịch chung, Danh sách, Quỹ & Tổng kết", systemImage: "list.bullet.rectangle.portrait.fill")
                    }
                }

                if !env.viewerOverrides.hideV2World {
                    Section("Thế giới chung (V2.0)") {
                        NavigationLink { SharedRoomView() } label: {
                            Label("Căn phòng của hai đứa", systemImage: "sofa.fill")
                        }
                        NavigationLink { VirtualPetView() } label: {
                            Label("Thú cưng chung", systemImage: "pawprint.fill")
                        }
                        NavigationLink { LoveTreeView() } label: {
                            Label("Cây tình yêu & Sổ xu", systemImage: "leaf.fill")
                        }
                        NavigationLink { DailyQuestionView() } label: {
                            Label("Câu hỏi trong ngày", systemImage: "questionmark.bubble.fill")
                        }
                        NavigationLink { MiniGamesHubView() } label: {
                            Label("Trò chơi hai người", systemImage: "gamecontroller.fill")
                        }
                    }
                }

                Section("Hồ sơ & Quyền riêng tư") {
                    NavigationLink { ProfileHubView() } label: {
                        Label("Hồ sơ (Tôi, Người ấy, Hai đứa, Ghi chú riêng)", systemImage: "person.2.fill")
                    }
                    NavigationLink { WidgetAndNotifySettingsView() } label: {
                        Label("Widget & Thông báo (WidgetKit, Scriptable, Notify)", systemImage: "bell.badge.fill")
                    }
                    NavigationLink { PrivacySettingsView() } label: {
                        Label("Quyền riêng tư, Thiết bị & Khóa ứng dụng", systemImage: "lock.shield.fill")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Hai đứa")
        }
    }
}
