# UsTwo · Nhóm 01 — Đề xuất thiết kế Hôm nay

## Phạm vi và kiểm kê source

Đã đối chiếu `HomeTabView`, `RootView`, `UsTabView`, `CalendarAndListsView`, `AppEnvironment`, `BackendGateway`, `SupabaseBackendGateway`, `HomeWeatherService`, `LocationPrivacyService`, `NotificationService` và migration `20261226000007_v13_activities.sql`.

| Màn/luồng | Hiện có trong ứng dụng | Thiết kế trong board |
|---|---|---|
| Hôm nay có dữ liệu | `HomeTabView`: header, ảnh cặp đôi/bộ đếm, thời tiết/vị trí hai người, hoạt động gần nhất, tuần lịch, khoảnh khắc | `Home · Có lịch hẹn` |
| Hôm nay trống | Home có card “Tối nay chưa có hẹn”; khoảnh khắc trống có lối sang tab Chụp | `Home · Chưa có hẹn/khoảnh khắc` |
| Chọn tháng/ngày | Nút tháng mở sheet chọn tháng; chọn ngày đóng sheet và cập nhật phần chi tiết ngày ngay trên Home | `Lịch · Chọn ngày` |
| Lịch đầy đủ | `Hai đứa → Lịch chung` (`UsRoute.calendarAndLists`) | Giữ làm đích “Mở lịch đầy đủ” khi người dùng cần tháng/lịch mở rộng |
| Thêm/sửa sự kiện | `QuickAddCalendarEventSheet`, có tiêu đề, loại ghi chú/kỷ niệm, ngày/giờ, địa điểm, ghi chú; lưu qua gateway; lỗi nằm trong form | `Sự kiện · Thêm/chỉnh sửa` |
| Chi tiết sự kiện chỉ đọc | Chưa có sheet riêng trên Home; mục lịch hiện nhấn giữ để sửa/xóa, xóa có xác nhận | Sheet chi tiết được duyệt; dùng model và thao tác hiện có |
| Thông tin cặp đôi | Chạm bộ đếm mở `CoupleHeroEditSheet` (tên cặp đôi, nhãn bộ đếm, ngày bắt đầu). Hồ sơ và ảnh đại diện nằm ở `Hai đứa → Hồ sơ` | `Hai đứa · Thông tin` và `Chỉnh sửa` |
| Thông báo | Header Home hiện là “Đổi bìa”, chưa tìm thấy notification inbox. Có `Hai đứa → Cài đặt → Widget & Thông báo` | Chuông chỉ dẫn đến trang cài đặt hiện có; không giả lập một hộp thư thông báo |

Không có trạng thái hiện diện/hoạt động nào được đưa vào thiết kế. Màn mockup chỉ dùng giao diện sáng. Ví dụ nhiệt độ, địa điểm và ảnh trong board được đánh dấu là dữ liệu/ảnh mẫu, không phải dữ liệu của tài khoản.

## Hướng thiết kế

- Nền giấy ivory `#FCF8F3`, chữ espresso `#301A16`, phụ `#685F5B`, điểm nhấn burgundy `#8B1125`; lấy từ `UsTwoTheme`.
- Serif New York cho tiêu đề và con số; SF cho điều khiển, metadata và tab. Giữ khoảng cách theo nhịp 4/8/12/16/24 pt.
- Lề màn hình 16 pt. Tách đầu trang khỏi ảnh; ảnh là một vùng editorial chung, không kéo phủ cả trang.
- Hero minh họa rộng, có hai ảnh người trong cùng một khung cảnh và số ngày nằm giữa. Không hiện tên hiển thị dưới avatar ở Home, theo yêu cầu trước đó; hai cột thời tiết dùng “Bạn” và “Người ấy”.
- Thời tiết và vị trí ở nền giấy phẳng, chia hai cột bằng hairline. Khoảng cách là dòng phụ, chỉ xuất hiện khi phép đo đủ mới và được cấp quyền.
- Chỉ sự kiện gần nhất dùng nền màu rất nhẹ. Lịch tuần và khoảnh khắc dùng khoảng trắng, không bọc thành một chuỗi card lớn.
- Trên iPhone 375 × 812 pt, nội dung cuộn tự nhiên dưới tab bar. Tab bar giữ năm route hiện có và nhãn chữ.

## Bố cục mockup

### 1. Hôm nay có lịch hẹn

1. Safe area; ngày hiện tại nhỏ ở dòng trên, “Hôm nay” serif lớn bên trái, chuông bên phải.
2. Ảnh bìa chung khoảng 343 × 190 pt, bo 22 pt. Ảnh phong cảnh là artwork minh họa; nút đổi bìa là icon ảnh ở góc ảnh, không lấn header. Hai ảnh chân dung cân hai bên; bộ đếm đặt trên giấy ivory ở giữa.
3. Hai cột thông tin “Bạn”/“Người ấy”, mỗi cột có biểu tượng thời tiết, nhiệt độ đậm, mô tả và khu vực gần đúng. Dưới là giờ cập nhật nhỏ. Không có chấm online, pin hay trạng thái hoạt động.
4. Dòng khoảng cách có icon vị trí và hai hairline; ẩn khi thiếu phép đo hợp lệ.
5. Một hàng sự kiện “Hẹn cà phê · 18:30”, icon ly, địa điểm phụ và chevron. Chạm mở chi tiết sự kiện theo đề xuất route.
6. “Lịch hai đứa” và “Tháng 12” mở sheet chọn tháng. Một hàng T2…CN, ngày chọn nền burgundy, dấu lịch hiển thị theo loại.
7. Một hàng “Khoảnh khắc mới · 3 chưa xem” có thumbnail thật nếu tải được và chevron.
8. Tab Hôm nay, Bản đồ, Khoảnh khắc, Chat, Hai đứa.

### 2. Hôm nay trống

Giữ nguyên header, hero, thời tiết và lịch. Hàng lịch hẹn đổi thành “Tối nay chưa có hẹn” với icon đồng hồ và CTA “Thêm cuộc hẹn”. Hàng khoảnh khắc dùng camera aperture và câu ngắn “Chưa có khoảnh khắc mới”; không chừa khoảng trống lớn. Nếu cả hai cùng trống, giữ cùng thứ tự và chiều cao để màn hình không nhảy.

### 3. Chọn ngày và chi tiết ngày

Nút tháng mở sheet lớn ngay trên Home. Sheet có nút tháng trước/sau 44 × 44 pt, tên tháng/năm, lưới 7 cột, ba loại dấu riêng và vùng chú giải. Chọn ngày đóng sheet về Home; phần chi tiết ngày dưới hàng tuần hiển thị ngày âm lịch, lịch hẹn, kỷ niệm, sinh nhật và lễ Việt Nam đang có. Ngày trống có câu ngắn và nút thêm ghi chú cho đúng ngày. VoiceOver đọc thứ/ngày, đang chọn/hôm nay, tên dấu đặc biệt/lễ và số hoạt động; không chỉ dựa màu. Chữ lớn làm viên ngày và vùng chi tiết tăng chiều cao, vùng chạm giữ tối thiểu 44 × 44 pt. Không đổi tab.

### 4. Chi tiết, thêm và chỉnh sửa sự kiện

Trang chi tiết đề xuất dùng sheet hệ thống: tên sự kiện, ngày/giờ, địa điểm, ghi chú; toolbar “Đóng”, “Sửa”, menu “Xóa”. Xóa mở xác nhận đang có. Form thêm/sửa dùng các trường hiện có, một cột, bàn phím phù hợp; tiêu đề bắt buộc, địa điểm/ghi chú tùy chọn; nút “Lưu” khóa khi tiêu đề rỗng hoặc đang lưu. Lỗi nằm ngay trong form. Không thêm khách mời, chia sẻ công khai hoặc loại dữ liệu mới.

### 5. Thông tin hai người

Sheet có handle, tiêu đề “Thông tin hai đứa”, preview ảnh bìa và các dòng thông tin. `relationship_name`, `start_date`, `day_counter_label` là trường cặp đôi hiện sửa được ở sheet bộ đếm; chúng dùng chung và RLS giới hạn thành viên active. Dòng “Tên cặp đôi” là `relationship_name`, không phải tên riêng của từng người. Avatar riêng chỉ người sở hữu cập nhật qua `update_profile_avatar`; ảnh người kia là chỉ đọc. Tên riêng đọc từ `profiles.display_name`; source chỉ nhận cập nhật tên qua `confirm_pair` lúc xác nhận ghép đôi, chưa có form đổi tên riêng sau khi đã ghép. Lưu trường chung cần nói rõ sẽ đồng bộ trên Home, Lịch chung và Widget.

## Bảng tương tác

| Thành phần | Thao tác | Kết quả | Điều hướng hoặc dữ liệu |
|---|---|---|---|
| Chuông | Chạm | Mở cài đặt thông báo hiện có | `MainTab.us` → `UsRoute.widgetAndNotify`; chưa có inbox route |
| Nút ảnh bìa | Chạm | Mở PhotosPicker; khi lưu lỗi hiện thông báo cạnh ảnh | `AppEnvironment.updateCoupleCoverMedia`; `couples.cover_media_id` và media store hiện có |
| Bộ đếm ngày | Chạm | Mở form tên cặp đôi, nhãn đếm, ngày bắt đầu | `CoupleHeroEditSheet` → `updateCoupleInfo` |
| Avatar/nhãn thời tiết hai người | Đọc/chạm | Thông tin; avatar riêng chỉ sửa từ hồ sơ của chính người đó, Home không mở luồng đổi avatar | `profiles.avatar_media_id`, `latest_locations` qua location service; nhiệt độ từ Open‑Meteo |
| Khu vực | Chạm | Không có action riêng trong mock; không tiết lộ tọa độ | Dùng khu vực reverse-geocode hiện có; quyền theo `LocationPrivacyService` |
| Khoảng cách | Đọc/chạm | Chỉ hiện số khi `safeDistanceMeters` trả phép đo hợp lệ | Không tạo action/nguồn dữ liệu mới |
| Sự kiện gần nhất | Chạm | Mở sheet chi tiết đề xuất; từ đó sửa hoặc xóa | `calendar_events`; detail sheet là route cần duyệt |
| Thêm cuộc hẹn | Chạm | Form mới, mặc định ngày đang chọn | `QuickAddCalendarEventSheet` → `addCalendarEvent` (upsert) |
| Ngày trong tuần | Chạm | Chọn ngày và cập nhật phần chi tiết inline | `selectedCalendarDate`, timezone của cặp đôi |
| Tháng + chevron | Chạm | Mở month picker sheet trên Home | `showHomeMonthPicker`; tháng trước/sau, chọn ngày rồi đóng sheet |
| Hẹn trong chi tiết ngày | Nhấn giữ | Menu sửa/xóa như hiện tại; xóa có xác nhận | `editingCalendarEvent`, `pendingDeleteCalendarEvent`, gateway |
| Khoảnh khắc mới | Chạm | Sang tab Khoảnh khắc và focus item mới nhất nếu có | `MainTab.capture`, `selectedHomeMomentId`; `moments` và RPC unseen count |
| Tab bar | Chạm | Chuyển tab gốc | Giữ `MainFiveTabView` và năm tag hiện có |
| Thử lại | Kéo refresh hoặc chạm banner offline | Đồng bộ outbox và tải lại dashboard | `syncEngine.flushAllPending`, `refreshDelta`, `fetchCalendarEvents` |
| Lưu sự kiện | Chạm | Lưu, xếp lịch nhắc nếu quyền cho phép, đóng sheet | `calendar_events`; `UNUserNotificationCenter` |
| Xóa sự kiện | Chạm rồi xác nhận | Xóa và hủy nhắc; lỗi khôi phục hàng | `deleteCalendarEvent`; RLS `calendar_events_member` |
| Lưu thông tin cặp đôi | Chạm | Thành viên active ghi trường chung, cập nhật bộ đếm/widget, báo lỗi nếu thất bại | RLS `couples_update_active_member`; `relationship_name`, `start_date`, `timezone`, `day_counter_label` |

Các hàng thời tiết, địa điểm và khoảng cách là dữ kiện đọc được, không giả thành nút nếu source hiện chưa có route cho chúng.

## Nguồn dữ liệu đã xác minh

| Nội dung | Nguồn/cơ chế trong source |
|---|---|
| Tên cặp đôi, ngày bắt đầu, nhãn đếm, timezone, ảnh bìa | `SupabaseBackendGateway.fetchCoupleSummary()` đọc `couples`; chỉnh sửa dùng `updateCoupleInfo()` cập nhật bảng `couples`. Ảnh bìa đi qua `AppEnvironment.updateCoupleCoverMedia()` và media service hiện có. |
| Tên riêng, avatar, sinh nhật | `profiles.display_name`, `avatar_media_id`, `birthday` qua `fetchCoupleSummary()`. `update_profile_avatar` chỉ ghi avatar của `auth.uid()`; `confirm_pair` nhận tên riêng khi xác nhận ghép đôi. Không có form đổi tên riêng sau khi ghép trong route hiện tại. |
| Lịch | `calendar_events` (title, notes, place_name, starts_at, ends_at, event_kind, rsvp_status). RLS migration cho phép thành viên active của cặp đọc/ghi/xóa. |
| Khoảnh khắc và số chưa xem | Bảng `moments`; `fetch_partner_moments_page` và `fetch_unseen_partner_moments_count`; ảnh/video tải qua media loader được cấp quyền. |
| Thời tiết | `HomeWeatherService` gọi Open‑Meteo bằng tọa độ GPS đã được cấp; khu vực do Core Location reverse geocode. Không phải dữ liệu Supabase. |
| Vị trí và khoảng cách | Vị trí của người kia đọc qua `read_partner_location` với grant/freshness; vị trí của mình từ Core Location và sync service. `safeDistanceMeters` kiểm tra quyền và thời điểm trước khi hiện. |
| Nhắc lịch | Nhắc cục bộ qua `UNUserNotificationCenter`; nếu không được cấp quyền, form hiện thông báo sau lưu. |

## Trạng thái biên cần có trong UI

| Trạng thái | Cách trình bày |
|---|---|
| Đang tải | Skeleton mảnh đúng kích thước ở hero/weather/event; giữ vị trí lịch/tab để không giật bố cục. |
| Không có sự kiện | Card đồng hồ “Tối nay chưa có hẹn” + “Thêm cuộc hẹn”; lịch chọn ngày có empty copy riêng. |
| Không có khoảnh khắc mới | Thumbnail camera nhỏ, câu ngắn và lối sang Khoảnh khắc; không hiển thị số 0 nổi bật. |
| Chưa có ảnh bìa/avatar | Artwork giấy/khung ảnh trung tính có nhãn “Thêm ảnh”; không dùng ảnh giả làm ảnh thật. |
| Weather chưa tải/lỗi | “Chưa lấy được thời tiết” hoặc trạng thái đang định vị; giữ vị trí/khu vực nếu thiếu tọa độ. Không tạo nhiệt độ dự phòng. |
| Vị trí của mình chưa cấp quyền | Nêu “Chưa bật vị trí”; CTA chỉ sang route quyền riêng tư hiện có sau khi được map chính xác. |
| Người kia chưa chia sẻ vị trí | “Chưa chia sẻ vị trí”; bỏ thời tiết và khoảng cách của người kia. Không dự đoán khu vực. |
| Khoảng cách không có | Ẩn dòng khoảng cách; không hiện 0 km hoặc “đang ở gần”. |
| Offline/dữ liệu cũ | Giữ `OfflineStatusBanner` hiện có; phân biệt cache cũ với lỗi tải mới và có nút thử lại. |
| Phiên hết hạn | Giữ route auth hiện có; không phủ lên Home bằng form lỗi giả. |
| Lưu thất bại | Giữ nội dung form; báo dưới trường hoặc trong banner form, cho thử lại. |
| Chưa cấp quyền thông báo | Sự kiện vẫn được lưu; sau lưu nói rõ nhắc cục bộ chưa bật và hướng người dùng tới `Hai đứa → Cài đặt → Widget & Thông báo`. |
| Tên/địa điểm dài | Cho tiêu đề tối đa 2 dòng ở detail; khu vực ở Home tối đa 2 dòng, không làm tràn cột. |
| Reduce Motion | Bỏ pulse/di chuyển; chuyển cảnh sheet ngắn theo tùy chọn hệ thống. |

## Quyết định triển khai

1. Header nối chuông đến trang `Widget & Thông báo` đang tồn tại; không tạo inbox mới.
2. Sheet chi tiết sự kiện được mở ngay từ lịch Home và thẻ cuộc hẹn gần nhất; sửa/xóa dùng form, xác nhận và gateway hiện có.
3. Dữ liệu mẫu trên mockup là để minh họa layout. Khi implementation, chỉ render dữ liệu thực hoặc trạng thái thiếu dữ liệu.
4. Board là thiết kế sáng; không thay cấu hình Dark Mode của ứng dụng trong vòng thiết kế này.
