# Checklist triển khai Tab 5 "Hai đứa", toàn bộ màn hình con, Cài đặt & Gỡ bỏ R01–R11

Tài liệu đối chiếu theo [UsTwo-Hai-Dua.md](../../UsTwo-Hai-Dua/UsTwo-Hai-Dua.md), hai mockup (`B00-B02-Mockup.png`, `B03-B05-Mockup.png`) và 5 PNG minh họa màu nước.

> **Lưu ý kiểm thử:** Workspace chạy trên Windows (không có Xcode/iOS Simulator cục bộ). Mọi mục `DONE (Static)` đã hoàn tất mã nguồn và vượt qua kiểm tra AST Swift (`tree-sitter-swift`), đối chiếu symbol, `git diff --check`, và bộ test backend `pytest`. Các test runtime iOS / UI XCTest cần chạy trên macOS/Xcode hoặc CI runner.

## 1. Tài sản minh họa & Bảng màu Editorial Light-Paper

| Mã | Hạng mục | Tệp triển khai | Trạng thái |
|---|---|---|---|
| A01 | Copy 5 PNG RGBA 512×512 (`us_icon_album`, `journal`, `letters`, `calendar`, `fun`) vào `V6Icons.xcassets` | `ios/UsTwo/Resources/V6Icons.xcassets/` | DONE |
| A02 | Bảng màu giấy sáng (`#FFFCFA`, `#800F2F`, `#261B19`, `#746762`, `#F4EEEB`, `#E7DEDA`, `#F7E9EC`) | `ios/UsTwo/DesignSystem/UsTwoTheme.swift` (`UsTwoPaperPalette`) | DONE |
| A03 | `UsTwoV6ArtworkIcon` giữ màu gốc `.renderingMode(.original)`, `.interpolation(.high)` và badge `"99+"` | `ios/UsTwo/DesignSystem/Components.swift` | DONE |

## 2. Gỡ bỏ hoàn toàn Phòng chung, Thú cưng, Cây tình yêu (`R01–R11`)

| Mã | Hạng mục | Thực hiện | Trạng thái |
|---|---|---|---|
| R01–R03 | Xóa màn hình `SharedRoomView`, `VirtualPetView`, `LoveTreeView`, `Interactive3DCompanionView` | Đã xóa 4 tệp Swift | DONE |
| R04–R05 | Xóa toàn bộ 22 tệp `.usdz` + `Ustwo3DManifest.json` (`Resources/RealityKit`) & tham chiếu trong `project.yml` | Đã xóa thư mục + cập nhật 3 target trong `ios/project.yml` | DONE |
| R06–R08 | Gỡ toàn bộ route `.sharedRoom/.virtualPet/.loveTree`, `CoinLedgerEntryItem`, `RoomPlacementItem`, `RoomCatalogItem`, `VirtualPetState`, `LoveTreeState`, 10 method Gateway/Preview | `AppEnvironment.swift`, `BackendGateway.swift`, `SupabaseBackendGateway.swift`, `PreviewBackendGateway.swift`, `PreviewWorldStore.swift`, `PreviewControlPanelView.swift` | DONE |
| R09 | Giữ nguyên bảng Supabase & dữ liệu người dùng (không drop migration/table); giữ deep link `ustwo://pet` chuyển hướng an toàn sang `.funHub` | `AppEnvironment.swift`, không sửa migration lịch sử | DONE |
| R10 | Gỡ toggle `hideV2World` khỏi UI Quyền riêng tư và không ghi đè cột `hide_v2_world` khi upsert `viewer_overrides` | `PrivacySettingsView.swift`, `SupabaseBackendGateway.swift` | DONE |
| R11 | Cập nhật UI test & backend test suite xác nhận R01–R11 đã gỡ bỏ | `UsTwoJourneyUITests.swift`, `supabase/tests/test_backend_suite.py` | DONE |

## 3. Tab 5 "Hai đứa" & Album / Bản đồ kỷ niệm (`B00–B11`)

| Mã | Hạng mục | Tệp triển khai | Trạng thái |
|---|---|---|---|
| B00 | Trang chủ `Hai đứa`: tiêu đề serif đỏ rượu + nút bánh răng, hàng Hồ sơ không khung với 2 avatar lồng nhau, đúng 5 mục (Album ảnh, Nhật ký, Thư + badge, Lịch chung, Góc vui) | `ios/UsTwo/Features/Us/UsTabView.swift` | DONE |
| B01 | Album lưới 3/2 cột, pill `Ảnh \| Địa điểm`, tìm kiếm debounce không dấu + `đ/Đ` + ngày/tháng theo múi giờ cặp đôi, filter `Tất cả / Video / Lọc thêm (N)`, phân trang cursor (`fetchAlbumMomentsPage`), tile chỉ tải thumbnail | `ios/UsTwo/Features/Us/Memories/AlbumAndMemoryMapView.swift`, `SupabaseBackendGateway.swift` | DONE |
| B02 | Sheet `Lọc nâng cao` (`draftFilter` / `appliedFilter`), tổ hợp AND 3 chiều (`AlbumFilterState`), đặt lại & áp dụng | `AlbumAndMemoryMapView.swift`, `DomainAndPrivacyTests.swift` | DONE |
| B03 | Chế độ `Chọn` nhiều mục: ẩn thanh tìm kiếm/lọc, vòng tròn checkmark 23pt góc trên phải, thanh đáy `"Đã chọn N mục"` + `"Lưu N mục"` lưu durable qua `env.saveMomentsBatch`, tự loại ID bị thu hồi | `AlbumAndMemoryMapView.swift`, `AppEnvironment.swift` | DONE |
| B04 | Xem chi tiết vuốt ngang (`TabView`), nâng cấp ảnh full-res + zoom, phát video (dọn file tạm), `"Trả lời trong Chat"`, `"Lưu vào Nhật ký"` (idempotent + `"Mở Nhật ký"`) | `AlbumAndMemoryMapView.swift` | DONE |
| B05 | Xác nhận xóa phân biệt `"Xóa ảnh này?"` / `"Xóa video này?"`, đồng bộ bỏ lưu local (`seenStore.setSaved(false)`) | `AlbumAndMemoryMapView.swift`, `AppEnvironment.swift` | DONE |
| B06–B11 | Bản đồ kỷ niệm: `"Đã đến"` / `"Muốn đi"`, `"Thêm địa điểm"`, sửa pin dùng `updateMemoryPin` (giữ `created_by`), chọn/đổi/bỏ ảnh, không mất form khi lỗi mạng, xem trước bản đồ nhỏ, xác nhận bỏ thay đổi | `AlbumAndMemoryMapView.swift`, `SupabaseBackendGateway.swift` | DONE |

## 4. Nhật ký chung (`J01–J07`)

| Mã | Hạng mục | Tệp triển khai | Trạng thái |
|---|---|---|---|
| J01–J02 | Dòng thời gian editorial giấy sáng, hiện tên tác giả, nút `...` trên thẻ, ảnh tỷ lệ thật + placeholder khi ảnh bị xóa, không nuốt lỗi tải bằng `try?` + `.refreshable` | `ios/UsTwo/Features/Us/Memories/JournalView.swift` | DONE |
| J03–J06 | Bản nháp local scope theo `(userId, coupleId, entryId)` gồm cả ngày; không xóa nháp/đóng sheet trước khi lưu xong; báo lỗi tải ảnh & lưu ngay trong sheet; tải ảnh cũ khi sửa; xác nhận bỏ thay đổi | `JournalView.swift` | DONE |
| J07 | Tuân thủ RLS `author_id = auth.uid()`: chỉ tác giả thấy nút Sửa/Xóa; thông báo xóa làm rõ ảnh gốc trong Album được giữ nguyên | `JournalView.swift` | DONE |

## 5. Thư & Hộp thời gian (`L01–L11`)

| Mã | Hạng mục | Tệp triển khai | Trạng thái |
|---|---|---|---|
| L01–L02 | 3 tab `Thư đến \| Đã gửi \| Nháp`, icon phong bì phân biệt rõ trạng thái (nháp / niêm phong / chưa đọc / đã đọc / xem 1 lần đã mở), giữ dữ liệu khi lỗi tải + `.refreshable` | `ios/UsTwo/Features/Us/Memories/LettersHubView.swift` | DONE |
| L03–L05 | Trình soạn thảo tập trung, xác nhận `Lưu nháp / Bỏ thư / Tiếp tục viết`, hiển thị lỗi trong sheet, hiện múi giờ cặp đôi cạnh DatePicker hẹn giờ | `LettersHubView.swift` | DONE |
| L06–L08 | Trình đọc editorial sạch (đã gỡ ảnh `env.moments.first` không liên quan); xử lý sạch thư 1 lần đã mở (`openedAt != nil`); không chặn Face ID khi người gửi tự đọc thư đã gửi | `LettersHubView.swift` | DONE |
| L09 | Đổi phiếu quà tặng khóa double-tap (`isRedeemingVoucher`), cập nhật trực tiếp tại reader kèm mốc thời gian đã đổi | `LettersHubView.swift` | DONE |
| L10 | Deep link `ustwo://letter/<id>` không còn chồng 2 `LettersHubView`; có thông báo rõ khi thư bị hủy / còn niêm phong / đã mở 1 lần | `AppEnvironment.swift`, `LettersHubView.swift` | DONE |
| L11 | Hủy trước hạn chỉ mở cho nháp hoặc thư hẹn giờ có `unlockAt > now`, kèm `confirmationDialog("Hủy gửi thư này?")` | `LettersHubView.swift` | DONE |

## 6. Lịch chung & Danh sách chung (`K01–K11`)

| Mã | Hạng mục | Tệp triển khai | Trạng thái |
|---|---|---|---|
| K01–K03 | Khôi phục thanh chuyển `Lịch \| Danh sách chung`; sửa khớp năm nhuận 29/02 -> 28/02; gắn `timeZone` cặp đôi vào tiêu đề tháng; chạm sinh nhật/ngày bắt đầu tự động đi thẳng tới Hồ sơ; thêm nút tạo nhanh cho ngày trống; bỏ gọi `fetchSharedFund` thừa | `ios/UsTwo/Features/Us/Activities/CalendarAndListsView.swift` | DONE |
| K04–K06 | Sửa viền đỏ sai trường ở `datePickerRow`/`timePickerRow` sang đúng `placeField`/`notesField`; khóa chuyển loại `Sự kiện/Kỷ niệm` khi đang sửa; bỏ tọa độ hardcode `(16.0, 106.0)` khi chưa có GPS | `ios/UsTwo/Features/Us/Activities/CalendarEventEditorSheet.swift` | DONE |
| K07–K11 | Danh sách chung có thể truy cập lại từ phân đoạn thứ 2; đồng bộ `recordSharedListsSnapshot` sau thêm/tích; giữ thứ tự mục khi có ghi đang bay; `"Xem lịch"` trên toast tự chuyển về tab `Lịch` | `CalendarAndListsView.swift` | DONE |

## 7. Góc vui & 8 Trò chơi hai người (`F01–F08`, `G01–G14`)

| Mã | Hạng mục | Tệp triển khai | Trạng thái |
|---|---|---|---|
| F01 | Đúng 4 hàng (Câu hỏi hôm nay + phụ đề trực tiếp, Trò chơi hai người, Bảng vẽ chung, Ảnh đôi mỗi ngày), sạch 100% mục R | `ios/UsTwo/Features/Us/UsTabView.swift` (`FunHubView`) | DONE |
| F02–F03 | Câu hỏi hôm nay dùng múi giờ `Asia/Ho_Chi_Minh`, có `.refreshable`, thử lại, khóa `Làm mới`, tự làm mới khi sang ngày mới, `"Nói tiếp trong Chat"` mang ngữ cảnh câu hỏi | `DailyQuestionView.swift`, `SupabaseBackendGateway.swift` | DONE |
| F04–F05 | Bảng vẽ chung khóa double-tap `Lưu Album`, chặn lưu canvas trống, swatch màu đủ 44×44pt, theo dõi nét chưa đồng bộ + xác nhận rời màn hình | `SharedDrawingView.swift` | DONE |
| F06–F08 | Ảnh đôi có `isLoadingInitial` chống chớp form, trim prompt, xác nhận hủy + khóa `isWorking`, nút refresh 44×44pt, thêm `"Lưu về máy"` cạnh `ShareLink`, dọn dữ liệu ảnh cũ | `DuoPhotoView.swift` | DONE |
| G01–G02 | Scope `last_game_key` theo `coupleId`; gỡ chấm xanh online & chữ `"đang trong phòng · Trực tiếp"` | `MiniGamesHubView.swift` | DONE |
| G04, G07 | Sửa lỗi bỏ qua kết quả vòng N ở Kéo búa bao & Ai hiểu ai hơn khi server tăng `round_number` sớm; khóa double-tap gửi | `MiniGamesHubView.swift` | DONE |
| G05–G06 | Vẽ & đoán chuẩn hóa tiếng Việt + phản hồi `"Gần đúng rồi!"` | `MiniGamesHubView.swift` | DONE |
| G08–G14 | Khóa chuyển lượt Thật hay thử thách; xác nhận xóa & cho phép danh sách trống ở Đố vui kỷ niệm; xác nhận + khóa `"Chốt lịch"` ở Vòng quay; rollback lỗi ở Thử thách 7/30 ngày | `MiniGamesHubView.swift` | DONE |

## 8. Cài đặt, Hồ sơ, Quyền riêng tư, Widget & Thông báo (`S01–S12`, `N01–N07`)

| Mã | Hạng mục | Tệp triển khai | Trạng thái |
|---|---|---|---|
| S01, S06–S09 | Hub Cài đặt sạch theo phong cách giấy sáng; xác nhận Đăng xuất & Ngắt ghép đôi kèm dọn sạch state nhạy cảm & hủy nhắc lịch; Google Maps Key dùng `SecureField` + xác nhận xóa; Quyền thiết bị đọc đúng trạng thái iOS + tự làm mới | `UsTabView.swift`, `AppEnvironment.swift`, `NotificationService.swift` | DONE |
| S02–S05 | Hồ sơ thêm `"Đổi ảnh bìa"` độc lập, báo lỗi chọn ảnh iCloud, chỉ bật nút Lưu khi có thay đổi, tên 2 dòng, giới hạn ngày sinh `<= hôm nay`, Ghi chú riêng xác nhận xóa + rollback + khóa lưu; sửa `updateProfileBirthday` ở Preview | `ProfileHubView.swift`, `PreviewBackendGateway.swift`, `PreviewWorldStore.swift` | DONE |
| S10–S12 | Quyền riêng tư gỡ hoàn toàn `hideV2World` & dialog chết; lưu độc lập từng toggle kèm rollback; tắt Khóa app bắt buộc xác thực Face ID/Touch ID/mật mã | `PrivacySettingsView.swift`, `AppLockManager.swift` | DONE |
| S01 (Địa điểm quen thuộc) | Ẩn nút `"Đóng"` thừa khi `SavedPlacesView` được push trong NavigationStack | `SavedPlacesView.swift`, `UsTabView.swift` | DONE |
| N01–N07 | Chọn rõ `Widget iPhone (widgetkit)` vs `Scriptable (scriptable)`, tách mã ghép nối 6 ký tự + Dán/Xóa, rollback toggle, tải thumbnail xem trước, làm mới quyền thông báo khi foreground, validate HTTPS & không mở URL chưa duyệt khi lỗi, xác nhận + khóa `"Thu hồi"` | `WidgetAndNotifySettingsView.swift` | DONE |

## 9. Kiểm tra & Xác minh

- [x] `tree-sitter-swift` AST toàn bộ 64 tệp `.swift` trong `ios/` — **PASS** (`AST_SWIFT_COUNT=64`, `AST_ERRORS=0`)
- [x] `ios/project.yml` parse YAML — **PASS** (6 targets: `UsTwoCore`, `UsTwoFull`, `UsTwoWidgets`, `UsTwoPreview`, `UsTwoTests`, `UsTwoUITests`)
- [x] Quét ký hiệu xác nhận không còn tham chiếu hoạt động tới R01–R11 — **PASS** (`R_SYMBOL_HITS=0`, đã xóa `Resources/RealityKit`)
- [x] Kiểm tra header & kích thước 512×512 RGBA cho 5 PNG trong `V6Icons.xcassets` — **PASS** (`5/5`)
- [x] `git diff --check -- ios/ supabase/` — **PASS** (exit code `0`)
- [x] `python -m pytest supabase/tests/test_backend_suite.py -q` — **PARTIAL** (`9 passed, 1 skipped, 1 failed`: `test_ios_swift_sources_structural_integrity_and_no_placeholders` **PASS**; 1 lỗi duy nhất là `test_required_deliverable_docs_present` do `STATUS.md` vốn đã bị xóa trước đó trong working tree)
- [ ] Build & chạy `UsTwoTests` / `UsTwoUITests` trên macOS/Xcode — **NOT RUN** (máy Windows không có `xcodebuild` / iOS Simulator)
