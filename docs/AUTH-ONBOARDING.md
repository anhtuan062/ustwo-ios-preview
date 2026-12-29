# Đăng nhập, lời mời và ghép đôi

Tài liệu này ghi cấu hình và phạm vi triển khai Auth trong UsTwo. Nguồn UI và tiêu chí nghiệm thu là [UsTwo-Auth.md](/C:/APP/UsTwo-Auth.md). Màn hình iOS dùng sáu ảnh từ `ios/UsTwo/Resources/AuthArtwork.xcassets`. Bộ ảnh gốc trong `AuthArtwork.xcassets` được giữ để đối chiếu checksum. Các ảnh không được dựng lại từ biểu tượng hệ thống.

## Các trạng thái ứng dụng

`AppAuthRoute` quyết định màn hình gốc. Các trạng thái có màn riêng gồm cấu hình máy chủ, khởi động và thử xác minh lại, đăng nhập, xác minh callback, khôi phục mật khẩu, đăng ký từ lời mời, thiết bị chính cũ, tạo lời mời và đợi email, xác nhận cặp đôi, chờ người kia, từ chối, ngắt cặp, kết nối lại, thành công và thiết lập lần đầu. `RootView` chỉ cho vào tab chính khi phiên được kiểm tra lại, máy là thiết bị chính và cặp đã hoạt động.

Auth callback chỉ chấp nhận `ustwo://auth-callback` với `flow=recovery`, `flow=invite` hoặc `flow=join`. OTP được xác minh bằng Supabase Auth. Link sai, hết hạn, sai host hoặc thuộc tài khoản đang đăng nhập sẽ đi tới trạng thái lỗi tương ứng. Link mời tài khoản đã có chỉ chứa ID lời mời. Người nhận đăng nhập bằng tài khoản đúng, sau đó máy chủ xác nhận email và cấp đúng một ghế. Mật khẩu không có trong URL.

Khôi phục mật khẩu dùng vùng xác thực tạm trong bộ nhớ. App không thay đổi phiên đăng nhập đang hoạt động. Người dùng nhập mật khẩu mới sau khi xác minh OTP. Chỉ sau thao tác cập nhật thành công app mới xóa liên kết tạm và yêu cầu đăng nhập lại.

## Cấp quyền mời

Đăng ký công khai tiếp tục bị tắt. Quản trị viên cấp quyền cho hồ sơ chủ tài khoản hiện có bằng thao tác có đặc quyền ở máy chủ:

```sql
INSERT INTO public.couple_invite_hosts(user_id, enabled)
VALUES ('<UUID hồ sơ chủ>', true)
ON CONFLICT (user_id) DO UPDATE SET enabled = EXCLUDED.enabled;
```

Không tạo UUID người dùng giả. Chủ mời cần đăng nhập, xác minh thiết bị chính rồi mới có thể gửi thư. Lời mời hết hạn sau một giờ, giới hạn gửi lại 60 giây, chỉ có một lời mời đang xử lý cho mỗi chủ. Người nhận hiện hữu giữ nguyên UID. Lời mời và hai ghế cặp được nhận trong transaction. Tạo hồ sơ, claim lại cùng lời mời và xác nhận cùng phiên bản đều được kiểm tra trên server.

Edge Function `auth-invitations` cần các secrets sau. Chỉ SMTP credentials và service role nằm trên server.

```text
INVITE_SMTP_HOST
INVITE_SMTP_PORT
INVITE_SMTP_FROM
INVITE_SMTP_USER       # tùy nhà cung cấp
INVITE_SMTP_PASSWORD   # tùy nhà cung cấp
```

Đặt `INVITE_SMTP_PORT` thành `465` hoặc `587`. Cấu hình email Auth của Supabase cho recovery và template `supabase/templates/recovery.html`. Callback domain phải giữ scheme `ustwo://auth-callback`. Email mời do Edge Function gửi sau khi Auth tạo one-time link bằng Admin API. Email chỉ được báo gửi khi SMTP xác nhận chấp nhận thư và database xác nhận trạng thái lời mời.

## Thiết bị và ghép lại

Một advisory lock theo UID tuần tự hóa đăng ký thiết bị chính. Khi đổi thiết bị, người dùng xác nhận rõ rồi server vô hiệu hóa phiên cũ và push token cùng transaction trước khi cấp ID mới. Hủy màn hình đổi thiết bị không thu hồi iPhone hiện tại. `disconnect_pair` khóa hàng cặp và chỉ tăng `pair_version` trong lần chuyển trạng thái hợp lệ đầu tiên. Các phiên, Widget, Scriptable và Notify của version cũ bị chặn bởi điều kiện version và phiên thiết bị.

Xác nhận ghép đôi dùng RPC có `pair_version`. Server giữ quyết định từ chối, chỉ đặt cặp thành active khi đủ hai xác nhận của cùng vòng. Người dùng có thể mở lại app, tải snapshot và tiếp tục trạng thái chờ. Xác nhận trễ không kích hoạt lại vòng cũ. Cặp được tạo từ lời mời đang pending có thể bị hủy sau khi một thành viên từ chối. Hồ sơ Auth không bị xóa.

## Migration và chạy local

Các migration mới là `20261229000004_private_auth_onboarding.sql` và `20261229000005_notify_delivery.sql`. Đây là migration bổ sung. Chạy trên database test được dựng mới trước khi áp dụng môi trường thật. Migration không xóa hồ sơ hoặc membership hiện có. Tạo bản sao database và lưu định nghĩa RPC cũ trước khi triển khai production.

```powershell
npx supabase start
npx supabase db reset
npx supabase functions serve auth-invitations --env-file supabase/.env.local
```

Tài khoản đã provision tiếp tục đăng nhập bằng email hoặc bí danh `1` và `2`. Không bật `enable_signup` để kiểm thử lời mời. Chạy test trên database riêng vì fixture PostgreSQL dựng lại schema `public`.

## Checklist triển khai

| ID | Mục | Trạng thái cục bộ |
|---|---|---|
| AUTH01 | Sáu tranh, layout SwiftUI responsive, labels và keyboard | Đã nối asset gốc và màn hình |
| AUTH02–03 | Kiểm tra phiên, đổi host, alias và đăng nhập một lần | Đã triển khai và rà lại callback/phiên. Cần Simulator và Auth staging |
| AUTH04–07 | Quyền mời, email, resend/revoke, invite mới và account hiện hữu | Có migration, RPC và test tình huống PostgreSQL. Test tích hợp trực tiếp chưa chạy ở workspace này; cần SMTP staging |
| AUTH08 | OTP khôi phục, callback lạnh, khóa app và đặt lại | Có nguồn XCTest cho route callback; XCTest chưa chạy vì workspace không có Xcode |
| AUTH09 | Thiết bị chính và đổi máy có xác nhận | Có test PostgreSQL đồng thời; test bị bỏ qua vì chưa cấu hình DSN và Docker không khả dụng |
| AUTH10–13 | Xác nhận, từ chối, reconnect, dữ liệu và quyền cặp | Có test migration/RPC PostgreSQL; test tích hợp trực tiếp chưa chạy |
| AUTH14–16 | Face ID, che nội dung, deep link, cleanup và RLS | Kiểm tra hợp đồng nguồn đã chạy; cần PostgreSQL, Xcode và iPhone để xác nhận runtime |

Preview app có các nút mở từng màn trạng thái trong bảng điều khiển Preview. Kịch bản dùng gateway giả và không gửi thư. Core, Full, XCUITest và hành vi callback trên iOS cần Xcode. SMTP, VAPID và callback thật cần cấu hình staging. Chưa gửi thư và chưa thay đổi project Supabase từ workspace này.

## Kiểm thử cục bộ

Lần chạy `scripts/verify-all.ps1` gần nhất: secret scan đạt với 0 bí mật; Node đạt 18/18; Pytest đạt 12, bỏ qua 3 test PostgreSQL trực tiếp vì chưa có `USTWO_TEST_PG_DSN` và Docker Linux không khả dụng. Bộ Pytest dựng lại schema `public`, nên chỉ chạy với database thử riêng. XCTest, XCUITest, kiểm tra kiểu Deno và build Xcode chưa chạy trên máy Windows này.

Build ứng dụng, XCUITest, Face ID, email SMTP và callback trên thiết bị cần Xcode hoặc dịch vụ staging. Chúng chưa được xác nhận trên iPhone trong môi trường Windows hiện tại.
