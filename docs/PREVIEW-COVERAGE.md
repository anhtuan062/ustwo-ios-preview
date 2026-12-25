# Phạm vi bao phủ UsTwo Preview trên Appetize (PREVIEW-COVERAGE.md)

Tất cả các màn hình dưới đây dùng **chính giao diện SwiftUI và logic nghiệp vụ thật** của UsTwo, chỉ thay tầng mạng bằng `PreviewBackendGateway` + `PreviewWorldStore` (actor cục bộ cho cả An & Bình) khi biên dịch với cờ `USTWO_PREVIEW`.

| Nhóm | Route / Màn hình | Cách đi tới | Logic thật dùng lại | Phần mô phỏng (gắn nhãn Mô phỏng) | Test ID |
|---|---|---|---|---|---|
| Khởi tạo & Hồ sơ | `LoginView`, `PairConfirmationView`, `DisconnectedPairView`, `ProfileHubView` (4 mục), `PrivacySettingsView` | Bảng điều khiển → Kịch bản hoặc Tab `Hai đứa` | Xác nhận cặp, tách `isShared` & `private_notes` theo vai, tính ngày yêu | Đăng nhập không cần mật khẩu thật, Face ID / thay thiết bị mô phỏng | PV01, PV04, PV08 |
| Trang chủ | `HomeTabView`, `StatusComposerSheet`, `HomeCustomizeSheet` | Tab 1 (`Trang chủ`) | Pager 4 thẻ, chạm ảnh để trả lời, tùy chỉnh theo từng vai, Nhớ/Ôm/Hôn | Tự phản hồi giả lập khi bật công tắc | PV02, PV03 |
| Bản đồ | `MapTabView` | Tab 2 (`Bản đồ`) | 4 chế độ vị trí, dừng chia sẻ, kiểm tra hết hạn Live theo `FixedClock`, lọc khoảng cách cũ | Tọa độ giả lập của An & Bình trên MapKit | PV06 |
| Chụp & Media | `CaptureTabView` | Tab 3 (`Chụp`) | Chuẩn hóa ảnh, xóa EXIF/GPS, phân tách Khoảnh khắc / Chỉ chat / 1 lần xem | Ảnh mẫu sinh sẵn khi Simulator không có camera thật | PV03, PV04 |
| Trò chuyện | `ChatTabView` | Tab 4 (`Trò chuyện`) | 32+ tin nhắn mẫu, trả lời, reaction, thu hồi, ghim, tìm kiếm, outbox offline & retry không trùng | Bản ghi âm mẫu, lỗi mạng 1 lần / mạng chậm | PV03, PV05 |
| Widget & Thông báo | `WidgetAndNotifySettingsView`, `SimulatedCompanionsSheet` | Tab `Hai đứa` hoặc Bảng điều khiển | Mô hình `WidgetSnapshot`, 2 cổng quyền, deep link `ustwo://`, kiểm tra thu hồi | Khung mô phỏng WidgetKit, Scriptable & Notify trong app | PV04, PV08 |
| Tương tác V1.1 | `QuickInteractionsView`, `SharedDrawingView` | Tab `Hai đứa` → Tương tác | Đếm Nhớ, bảng vẽ theo nét chuẩn hóa, hoàn tác nét mình, lưu album | Chạm đồng thời mô phỏng trên 1 màn hình | PV02 |
| Kỷ niệm & Thư V1.2 | `AlbumAndMemoryMapView`, `JournalView`, `LettersHubView`, `MilestonesView` | Tab `Hai đứa` → Kỷ niệm & Thư | 6 nhật ký, ghim đã đến/dự định, 3 thư (nháp/tương lai +2h/phiếu đổi 1 lần), khóa theo `FixedClock` | Tua đồng hồ ảo +2h để mở thử thư tương lai | PV07 |
| Hoạt động V1.3 | `DuoPhotoView`, `SavedPlacesView`, `DateAndSleepView`, `CalendarAndListsView` | Tab `Hai đứa` → Hoạt động chung | Ghép ảnh đôi trên máy, 5 địa điểm quen, 4 lịch hẹn, danh sách, quỹ thủ công, xuất ảnh tổng kết | Geofence & nhắc cục bộ mô phỏng | PV02 |
| Thế giới chung & Trò chơi V2.0 | `SharedRoomView`, `VirtualPetView`, `LoveTreeView`, `DailyQuestionView`, `MiniGamesHubView` | Tab `Hai đứa` → Thế giới chung | Kéo thả phòng, chăm thú, cây tình yêu, xu chống nhân đôi, Câu hỏi kín & 8 trò chơi (Caro, Kéo Búa Bao...) | Đồng bộ tức thì khi đổi vai An ↔ Bình | PV09, PV10 |

- **Tách biệt bản phát hành (PV12):** Cờ `USTWO_PREVIEW` và thư mục `ios/UsTwoPreviewSupport/` chỉ gắn với target `UsTwoPreview` (`iphonesimulator`). `UsTwoCore` và `UsTwoFull` không bao gồm bất kỳ fixture hay menu Preview nào.
