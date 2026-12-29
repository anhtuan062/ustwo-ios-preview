# Widget màn hình chính và UsTwo Notify

Mỗi iPhone đăng nhập tài khoản của chính mình. Widget iPhone, Scriptable và UsTwo Notify có quyền riêng. Cỡ Nhỏ và Vừa dùng chung quyền trên cùng bản cài và cùng máy chủ. Hai máy có thể dùng hai loại Widget khác nhau, hoặc cùng dùng một loại.

## 1. Full qua SideStore miễn phí

1. Dùng IPA Full từ workflow **UsTwo iOS Unsigned IPA & Companions** của đúng phiên bản cần cài. Trong IPA, kiểm tra có `Payload/UsTwo.app/PlugIns/UsTwoWidgets.appex/Info.plist`. Bản Core có thể cài thay Full nếu cần dùng Scriptable.
2. Thêm IPA vào SideStore. Nếu SideStore hỏi về các extension, chọn tùy chọn giữ `UsTwoWidgets`. Mở UsTwo một lần sau khi cài và đăng nhập. Full dùng HTTPS với Keychain riêng cho extension, nên không yêu cầu App Groups, APNs hay tài khoản Developer trả phí.
3. Nhấn giữ Màn hình chính, chọn **Sửa → Thêm tiện ích**, tìm **UsTwo** rồi chọn cỡ Nhỏ hoặc Vừa. Ảnh xem trước trong thư viện Widget dùng dữ liệu minh họa.
4. Nếu thấy **Thiết lập Widget**, mở **Hai đứa → Cài đặt → Widget & Thông báo** và sao chép địa chỉ máy chủ. Nhấn giữ Widget, chọn **Sửa tiện ích**, dán URL HTTPS của đúng máy chủ. Dùng URL gốc hoặc URL kết thúc bằng `/functions/v1/widget-api`. Nếu app đã đổi máy chủ, sửa địa chỉ trên từng Widget cần chuyển.
5. Bấm **Tạo mã**, rồi chạm vào mã **Ghép Widget**. Mã có sáu ký tự, hết hạn sau khoảng năm phút. Mở khóa UsTwo nếu được yêu cầu. Kiểm tra loại **Widget iPhone**, mã và phạm vi, chọn việc cấp thêm số ngày, vị trí và khoảng cách nếu muốn, rồi bấm **Cho phép**. Có thể nhập mã thủ công tại **Widget & Thông báo → Nhập mã ghép**.
6. Quay lại Màn hình chính và bấm **Làm mới Widget**. Nếu mã hết hạn, bấm **Tạo mã mới**. Dùng **Tạo lại mã** để hủy mã đang chờ và yêu cầu mã thay thế. Chạm ảnh hoặc poster để mở đúng mục trong Khoảnh khắc. Cỡ Vừa có vùng mở Bản đồ riêng khi vị trí được phép.

Nếu nâng cấp từ Widget lưu quyền dùng chung cho mọi máy chủ, tạo và duyệt mã một lần cho máy chủ đang dùng.

Nếu thư viện Widget không có UsTwo, xác nhận đang dùng **Full** và IPA nguồn chứa extension. Sau khi ký lại, kiểm tra mục App IDs của SideStore nếu phiên bản SideStore hiển thị ID riêng của extension. Mở UsTwo và thử thêm cả hai cỡ từ thư viện Widget để xác nhận iOS đã đăng ký extension sau cài. Kiểm tra hạn ứng dụng và hạn App ID trong SideStore. SideStore miễn phí có giới hạn ứng dụng và App ID. Nếu vẫn không thấy UsTwo, dùng Core hoặc Full cùng Scriptable theo mục 2. [Hướng dẫn Windows và SideStore](WINDOWS-SIDESTORE.md) · [FAQ SideStore](https://docs.sidestore.io/docs/faq.html)

## 2. Core hoặc Full cùng Scriptable

1. Cài **Scriptable** từ App Store. Nhập `scriptable/UsTwoPhoto.js` trong gói companion hoặc dán toàn bộ tệp vào script mới tên **UsTwoPhoto**. Không cần Mac, sửa biến JS hay nhập token.
2. Chạy **UsTwoPhoto → Kết nối / đổi máy chủ**. Dán địa chỉ HTTPS lấy từ **Hai đứa → Cài đặt → Widget & Thông báo**. Scriptable hiện địa chỉ đã lưu. Trên phiên bản nâng cấp, địa chỉ cũ hợp lệ được giữ và quyền cũ chưa gắn nguồn sẽ cần ghép lại.
3. Chạm **Duyệt trong UsTwo** hoặc nhập mã thủ công, chọn đúng **Scriptable**. Xác nhận phạm vi rồi bấm **Cho phép**. Trở lại Scriptable và chọn **Kiểm tra sau duyệt**. Nếu vẫn có mã chờ, kiểm tra mã và loại trên hai màn hình. Dùng menu **Xem mã ghép hoặc tạo mã** và **Tạo lại mã đang chờ** khi cần.
4. Chọn **Xem thử Small** và **Xem thử Medium** trong Scriptable. Sau đó thêm tiện ích **Scriptable** cỡ Nhỏ hoặc Vừa trên Màn hình chính và chọn script **UsTwoPhoto** trong **Sửa tiện ích**.
5. Chạm ảnh để mở Khoảnh khắc. Cỡ Vừa có đích Bản đồ riêng trên phiên bản Scriptable hỗ trợ các vùng chạm. Cỡ Nhỏ ưu tiên một vùng chạm mở Khoảnh khắc. Nếu runtime có điều khiển làm mới, cỡ Vừa dùng nút của Scriptable. Menu **Làm mới** kiểm tra dữ liệu ngay trong Scriptable. Nút và menu đều chịu lịch hiển thị của iOS. [API ListWidget và lịch làm mới](https://scriptable.app/docs/reference/listwidget/) · [Vùng chạm và điều khiển WidgetStack](https://scriptable.app/docs/reference/widgetstack/)

Scriptable mặc định ẩn vị trí và khoảng cách trên máy chưa chọn các mục này. Bật hoặc tắt tại **Hiển thị chú thích, vị trí, khoảng cách**. Trên cỡ Vừa, hình giữ kích thước gần vuông theo kích thước màn hình thiết bị và nút làm mới có thể hiện chữ thay biểu tượng. Ảnh được cắt phủ và dùng dải tối ở đáy. Poster video là ảnh tĩnh trong cả hai runtime.

## 3. Hiển thị, đổi máy chủ và thu hồi

- **Chỉ trên Widget** có bốn lựa chọn. **Hiện ảnh của người ấy** điều khiển ảnh nhận trên Widget của tài khoản này. Với chú thích, vị trí và khoảng cách, lựa chọn ẩn của một trong hai người được áp dụng trước khi dữ liệu được trả về. Ẩn vị trí cũng ẩn khoảng cách và đích Bản đồ. Có thể giữ vị trí và ẩn riêng khoảng cách. Cài đặt trong Scriptable hoặc **Sửa tiện ích** của Widget iPhone chỉ ẩn thêm trên thiết bị. Quyền chia sẻ của tab Bản đồ được chỉnh tại Bản đồ.
- Số `+3` là ba khoảnh khắc đủ quyền chưa xem ngoài mục đang hiển thị. Mở Khoảnh khắc và xem đủ điều kiện mới ghi nhận đã xem. Với video thiếu poster, thao tác chạm vẫn vào trình xem trong app nếu mục còn quyền.
- Mỗi cấu hình Widget iPhone dùng đúng một máy chủ. Quyền được lưu riêng theo URL chuẩn hóa, loại Widget và phiên thiết bị đã duyệt. Đổi sang máy chủ chưa ghép sẽ cần mã mới. Hai Widget cùng loại trên cùng máy và cùng URL có thể dùng chung quyền thiết bị. Trước khi ngừng dùng một máy chủ, thu hồi quyền bên máy chủ đó trong UsTwo.
- Danh sách ở **Widget & Thông báo** hiển thị loại, tên thiết bị, trạng thái và lần dùng gần nhất nếu có. **Thu hồi** trên đúng dòng sẽ chặn lần đọc tiếp theo bằng quyền đó. Để đổi phạm vi đã duyệt cho một Widget cũ, thu hồi dòng đó rồi ghép lại. Các quyền trên thiết bị kia và quyền Notify vẫn có thể hoạt động khi bạn thu hồi riêng một Widget.
- **Hủy liên kết** trong menu Scriptable xóa quyền cục bộ. Nếu máy chủ không xác nhận, dùng trang **Widget & Thông báo** của đúng tài khoản và máy chủ để thu hồi. Khi đổi tài khoản, nên đăng xuất lúc có mạng để UsTwo thu hồi phiên thiết bị cũ trên server. Nếu đã đăng xuất khi mất mạng, gỡ Widget khỏi Màn hình chính và kiểm tra quyền cũ khi có thể truy cập lại tài khoản.
- iOS quyết định lịch làm mới. WidgetKit đề nghị làm mới khoảng 20 phút, hoặc tại mốc dữ liệu cần thay đổi, và dựng trước các entry bỏ thông tin hết hạn. Scriptable chỉ có `refreshAfterDate` nên ảnh đã render có thể còn hiện cho đến lần chạy sau. Thu hồi từ máy kia không thể xóa ngay ảnh iOS đã render. Nếu cần ẩn ngay trên máy đang cầm, gỡ tiện ích.

## 4. Triển khai backend được phép

Kiểm tra trên staging trước khi áp dụng cho dữ liệu thật. Cập nhật migration `20261229000003_widget_privacy_and_pairing.sql` trước rồi cập nhật `widget-api`. Cấu hình relay chỉ tắt kiểm tra JWT mặc định cho `widget-api`. Duyệt mã vẫn xác thực JWT người dùng và phiên thiết bị. `/latest`, `/thumb` và `/revoke` xác thực quyền companion. Các ảnh được phục vụ từ bucket riêng qua đường thumbnail, loại EXIF và giới hạn kích thước.

```bash
npx supabase db push
npx supabase functions deploy widget-api
npx supabase functions deploy dispatch-notifications
```

`dispatch-notifications` gắn nguồn Notify vào liên kết Khoảnh khắc để app mới dùng quyền xem trong ứng dụng cho liên kết thông báo. Khi cập nhật gói PWA, đưa cả `web/notify` lên cùng origin HTTPS đang dùng. Nếu cài mới backend đầy đủ, triển khai thêm `web-push-api`, `deliver-due-items` và `media-access`.

Rollback ít gián đoạn nhất là quay về bản client trước, giữ backend và schema bổ sung để các đường dẫn cũ vẫn có kiểm tra quyền. Nếu cần rollback cả migration ở staging, chụp định nghĩa của hai RPC được thay trước khi áp dụng và lưu riêng theo bản phát hành.

```sql
SELECT pg_get_functiondef('public.approve_companion_pairing(text,text)'::regprocedure);
SELECT pg_get_functiondef('public.revoke_companion_grant(uuid)'::regprocedure);
```

Để quay về schema trước, khôi phục hai định nghĩa đó trước khi bỏ overload ba tham số. Bỏ tiếp `can_open_widget_moment`, `widget_visibility`, `read_widget_content`, `revoke_widget_token`, `claim_widget_pairing`, `start_widget_pairing` rồi các hàm phụ `eligible_widget_moments`, `widget_current_fix`, `widget_location_distance`, `widget_rate_allowed` và bảng `widget_rate_limits`. Giữ các cột tùy chọn nếu cần bảo toàn lựa chọn hiển thị đã lưu. Đi đôi với phiên bản Edge tương ứng. Rollback toàn phần sẽ đưa chính sách Widget cũ trở lại, nên giữ Widget chưa ghép trong thời gian rollback.

## 5. UsTwo Notify

UsTwo Notify dùng Web Push trên iOS và được cấu hình riêng với Widget.

1. Tạo VAPID một lần bằng `node scripts/webpush/generate-vapid.mjs`. Lưu `VAPID_SUBJECT`, `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY` và `NOTIFY_ORIGIN` trong Supabase Edge Function Secrets. Giữ khóa riêng ngoài app, script và frontend. Dùng `node scripts/webpush/check-config.mjs` để kiểm tra.
2. Phục vụ `web/notify/` qua HTTPS ổn định. `NOTIFY_ORIGIN` trùng origin của PWA. Trên iPhone mở URL bằng Safari, bấm **Chia sẻ → Thêm vào Màn hình chính**, rồi mở từ biểu tượng vừa thêm.
3. Nhập URL Supabase và lưu. Tạo mã, chọn luồng **UsTwo Notify** trong ứng dụng, hoặc sử dụng liên kết duyệt sẵn từ tab **Thông báo**. Quay lại PWA, xác nhận đã duyệt, bấm **Bật thông báo** và chọn **Cho phép** trên iOS.
4. Gửi thông báo thử. Khi chạm thông báo, dùng nút **Mở ứng dụng UsTwo** để vào nội dung cần thiết. Sau khi thay VAPID quản trị viên cần vô hiệu hóa subscription dùng khóa cũ và hướng dẫn cả hai máy bật lại.

## 6. Kiểm thử trên hai iPhone

Chuẩn bị A và B với tài khoản riêng trên cùng staging. Chạy một lượt A Full + WidgetKit, B Core + Scriptable, rồi đổi vai trò hoặc thử cả hai runtime trên mỗi máy. Chụp cỡ Nhỏ và Vừa với ảnh dọc, ảnh ngang, ảnh nền sáng và poster video. So sánh với hai mockup trong tài liệu gốc. Kiểm tra cả tiếng Việt dài, emoji, cỡ chữ lớn, màn hình tăng tương phản và biểu tượng khi hệ thống đổi màu.

| ID | Kiểm tra tự động | Việc cần xác nhận trên thiết bị hoặc Simulator |
|---|---|---|
| W01 | Cấu hình XcodeGen, plist và target Core/Full | Cài Full đã giữ extension và thêm hai cỡ. Mở gallery khi chưa ghép |
| W02 | URL gốc/đầy đủ, URL lỗi, cách ly Keychain khi đổi host trong Scriptable và test hợp đồng Swift | Hai instance Widget iPhone khác host. Sửa host rồi ghép đúng dự án |
| W03 | SQL ghép sai loại, hết hạn, hủy, hai claim. Edge 202, collision. XCUITest xác nhận/hủy được khai báo | Duyệt từ Widget khi app tắt hoặc đang khóa. Kiểm tra cả hai máy và cả hai loại |
| W04 | Ảnh JPEG, poster progressive, caption tiếng Việt, badge và route trong fixture | Chụp ảnh Nhỏ với chữ dài, ảnh sáng, caption trống và badge 0/3/100 |
| W05 | 200 với ID null, 204, loại dữ liệu khi hết TTL, không dùng lại cache | Tắt ảnh sau khi đã có ảnh. Chụp Nhỏ trống và Nhỏ thiếu thumbnail |
| W06 | Mô hình đổi ngày, nhãn tùy chỉnh và URL Bản đồ khi có quyền | Chạm riêng về ảnh và Bản đồ. Bấm refresh rồi xác nhận app vẫn đóng |
| W07 | Poster mất và tranh chấp thu hồi giữa lúc tải. Medium trống trong test Scriptable | Chạm video thiếu poster để phát trong UsTwo |
| W08 | Offline, JSON lỗi, 304 không cache, 401, 403 grant/ảnh, 404, 429, 5xx và TTL | Làm mất mạng, thu hồi một Widget và gây 429 trên staging |
| W09 | Hết vị trí, khoảng cách, đổi ngày, TTL và không tạo mã từ lần chạy nền | Quan sát các mốc WidgetKit và bấm refresh liên tục. iOS có thể dời lịch |
| W10 | Scriptable runtime giả kiểm tra hai layout, hai menu preview, đường dẫn ghép, Keychain và hủy offline/online | Nhập script, chạy preview thật và thêm cỡ Nhỏ/Vừa. Thử bản nâng cấp |
| PRIV | SQL xét quyền trước khi chọn, đếm và tải. JPEG loại EXIF. Trường cấm bị loại | A tắt từng trường, B xóa ảnh hoặc tắt quyền. Quan sát cả hai máy sau làm mới |
| LIVE | Hai điểm mới, điểm cũ, hết hạn, sai độ chính xác, saved place đúng người và Map giữ nguyên | Bật chia sẻ đủ quyền, đứng ở nơi đã lưu. Xác minh hết hạn và không hiện khoảng cách |
| SEEN | SQL đếm sau ghi đã xem. Render không gọi ghi đã xem | Mở ảnh cũ bằng Widget, cuộn tiếp trong Khoảnh khắc và kiểm tra số mới |
| SESSION | SQL chặn grant hết hạn, chỉ thu hồi grant đúng loại, Notify riêng | Đổi tài khoản, ngắt/ghép lại, hết hạn hoặc thu hồi một thiết bị. Kiểm tra máy kia |
| ROUTE | Parser kiểm UUID/mã/loại, SQL xác nhận lại quyền ảnh. Test xác nhận ghép trên Preview được khai báo | Thử cold start, khóa app, ảnh ngoài trang đầu, ảnh đã thu hồi và hai lần chạm liên tiếp |

### Lệnh kiểm tra

```powershell
node --test supabase/tests/test_functions.mjs supabase/tests/test_widgets.mjs
npx deno check supabase/functions/widget-api/index.ts supabase/functions/auth-invitations/index.ts supabase/functions/web-push-api/index.ts supabase/functions/dispatch-notifications/index.ts supabase/functions/deliver-due-items/index.ts
# USTWO_TEST_PG_DSN phải trỏ đến database thử cô lập. Bộ test xóa và dựng lại schema public.
python -m pytest -q supabase/tests/test_backend_suite.py
git diff --check
```

Trên Mac với Xcode và XcodeGen, chạy scheme thực và test app Preview.

```bash
bash scripts/build-ios.sh full sim
bash scripts/build-ios.sh core sim
bash scripts/build-ios.sh core test
cd ios
xcodebuild -project UsTwo.xcodeproj -scheme UsTwoPreview \
  -destination 'platform=iOS Simulator,name=iPhone 16' \
  -only-testing:UsTwoUITests/UsTwoJourneyUITests/testWidgetLinkRequiresExplicitApprovalAndSupportsCancel test
```

Canvas Xcode của `WidgetPreviews.swift` có Small/Medium, ảnh, poster, thiếu poster, không ảnh và hai bước ghép. Preview Mode của app mở các màn Auth, trạng thái Notify, cài đặt và điều hướng bằng backend giả. Simulator có thể kiểm tra WidgetKit và bố cục, còn từ chối quyền, ký SideStore, vòng đời làm mới, push thật và Scriptable cần iPhone thật. [WidgetKit trên thiết bị](https://developer.apple.com/documentation/widgetkit/) · [Xcode Widget Previews](https://developer.apple.com/documentation/widgetkit/previewing-widgets-and-live-activities-in-xcode)

### Kết quả cục bộ

- Lần chạy `scripts/verify-all.ps1` gần nhất: secret scan đạt với 0 bí mật; Node đạt 18/18; Pytest đạt 12, bỏ qua 3 test PostgreSQL trực tiếp vì chưa có `USTWO_TEST_PG_DSN` và Docker Linux không khả dụng. Bộ Node gồm các test hợp đồng và API giả cho Scriptable.
- XCTest và kiểm tra kiểu Deno có trong dự án nhưng chưa chạy ở workspace Windows này vì không có Swift/Xcode hoặc Deno. Các test PostgreSQL migration/RLS có trong source nhưng chưa chạy trực tiếp.
- Build Core/Full bằng Xcode, XCUITest, cài SideStore, so sánh ảnh Small/Medium, Face ID, quyền thông báo, SMTP staging và push trên iPhone thật cần môi trường Apple hoặc cấu hình staging. Chưa xác nhận các bước này trên thiết bị.
