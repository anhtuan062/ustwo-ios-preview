# UsTwo · Nhóm 09 · Prompt Antigravity triển khai Thông báo và Web Push

Bạn là kỹ sư iOS SwiftUI, PWA, Supabase/PostgreSQL và kiểm thử. Hãy sửa trực tiếp repository UsTwo đang mở. Đọc toàn bộ tài liệu và hai mockup, kiểm tra code thật, triển khai UI, logic, backend, test, tài nguyên và tài liệu vận hành. Không dừng ở kế hoạch, không chỉ dựng preview, không đợi tôi chia nhỏ nhiệm vụ. Báo cáo bằng tiếng Việt.

## 1. Kết quả cần đạt

Hai iPhone có thể dùng UsTwo cài qua SideStore, mỗi người đăng nhập tài khoản riêng. Nhắc lịch cục bộ hoạt động độc lập. Tin nhắn và sự kiện từ người kia được chuyển qua Web Push tới UsTwo Notify đã thêm vào Màn hình chính, kể cả khi native app không mở, trong điều kiện hệ thống cho phép. Chạm thông báo vào trang trung gian, bấm “Mở UsTwo” tới đúng nội dung được phép. Ưu tiên ít thao tác, luôn có ghép thủ công. Không yêu cầu Apple Developer trả phí cho đường Web Push, không hứa thời gian giao tin, không giả định hosting hoặc quota là vô hạn.

Giữ Windows, GitHub Actions, Simulator/Appetize, iPhone XS iOS 18.7.3, Core/Full/Preview, signing và entitlements hiện có. Không thêm APNs bắt buộc, App Groups hay dịch vụ trả phí. Không phá đường APNs tùy chọn đang có. Không thay tab, quyền chia sẻ Bản đồ, WidgetKit, Scriptable hoặc luồng gửi Khoảnh khắc. Không khôi phục trạng thái cá nhân, tương tác nhanh, chụp đáp C18, Phòng chung, Thú cưng hay Cây. Không tạo hộp thư thông báo mới.

Đọc hướng dẫn dự án, git status/diff và nhánh thực. Các phát hiện bên dưới đến từ hai bản tham chiếu, một bản iOS/Supabase và một bản web cũ hơn. Kiểm chứng lại, giữ bản sửa đã có, không chép đè dự án bằng nguồn cũ. Nếu thiếu web/notify, tạo bản chạy độc lập đầy đủ. Không push, deploy, gửi tới thiết bị thật, chạy migration production hay thay bí mật nếu chưa được cho phép. Dùng fixture, môi trường test, mock push transport khi cần. Không để thiếu Mac chặn phần web, Edge và test ngoài iOS.

## 2. Mockup và tài nguyên bắt buộc

- Mockup-01-Setup.png gồm N03 trong app, N04 trên Safari và N04 trong web app đã cài. Mockup-02-Delivery.png gồm trạng thái kết nối, màn hình khóa minh họa và trang trung gian mở tin. Không nhúng nguyên mockup, không vẽ Safari, Dynamic Island, hộp cấp quyền, màn hình khóa hoặc thanh điều hướng giả. Banner, cách nhóm, tên app và thời điểm hiện do iOS quyết định.
- art/notify-bell.png dùng cho N03 và màn xin phép. art/notify-connected.png chỉ hiện khi đã kiểm tra kết nối. art/notify-invitation.png cho hướng dẫn cài. art/notify-letter.png cho trang mở tin. Bốn ảnh 512 × 512 RGBA có alpha, giữ màu nguyên gốc, aspect fit, không thêm viền hay nền. Đưa ảnh cần dùng vào đúng target SwiftUI và chép tài nguyên web vào đường dẫn được publish. Ảnh trang trí dùng alt rỗng hoặc accessibilityHidden.
- art/notify-icon.png là master 1024 × 1024 nền đỏ rượu kín, không bo góc trước. Ba bản xuất trong web/notify/icons gồm apple-touch-icon.png 180 px, icon-192.png và icon-512.png. Kiểm tra đường dẫn HTML, manifest và service worker. Đây chỉ là icon PWA, không thay icon ứng dụng UsTwo chính.
- Nền #FFFCFA, nhấn #800F2F, chữ #261B19, phụ #746762, nền phụ #F4EEEB, divider #E7DEDA, xanh xác nhận dùng kèm dấu tích. Tiêu đề serif iOS hoặc Georgia hỗ trợ dấu, thân system-ui. Chỉ giao diện sáng. Hạn chế khung, gradient, shadow, emoji. Lề ngang 16–20 pt, web 20–24 CSS px, nhịp 8/12/16/24. Hàng ≥52 pt, vùng bấm ≥44, CTA 48–54 bo 14, chữ 16–17 semibold. Tiêu đề 26–32, mô tả 15–17. Dynamic Type, VoiceOver, focus rõ, Reduce Motion, safe area và bàn phím. Web có viewport-fit=cover, min-height 100dvh với fallback, cho cuộn, không khóa zoom. Kiểm tra 320, 375, 390 và 430 px, chữ 200%. Phản hồi nhấn 120 ms, chuyển trạng thái 180 ms, không tự rung hoặc tự phát âm thanh trên web.

## 3. Bản đồ nguồn và lỗi cần xác minh

| Vị trí | Việc cần sửa và chứng minh |
|---|---|
| ios/UsTwo/Features/Us/Profile/WidgetAndNotifySettingsView.swift | Kiểm tra notifyPushSection, launchPreApprovedNotify, pairingPurpose, notifySiteURL, previewBinding và danh sách grants. URL mặc định đang gắn một host cụ thể. Tách URL PWA và API theo môi trường |
| ios/UsTwo/App/AppEnvironment.swift, ios/Shared/DeepLink.swift | Đối chiếu .pair, .widgetSettings, .chat, .moment, .letter, .map, .dailyQuestion, mở app lạnh và sau xác thực. Không tự duyệt grant từ link bên ngoài |
| ios/UsTwo/Core/Services/NotificationService.swift | Nhắc lịch, lịch đã lên lịch, xử lý foreground, action khi chạm và giới hạn quyền của hệ thống |
| web/notify/index.html, app.js, styles.css | iOS tham chiếu truyền #api, pid, sec nhưng client cũ chủ yếu đọc ?open và ghép tay. Thiết kế lại bàn giao an toàn ở mục 5. Không lưu client_secret hoặc bearer trong localStorage như bản cũ |
| web/notify/sw.js | Cache manifest.webmanifest nhưng thiếu tệp ở gói tham chiếu. Cache.addAll có thể làm cài đặt thất bại. URL mở từ origin làm mất thư mục con. Logic activate có thể xóa cache của web app khác |
| supabase/functions/widget-api, web-push-api | Kiểm tra purpose notify, phiên, ghép, thu hồi, trạng thái, đăng ký PushSubscription và preferences. Bản tham chiếu có PUT ghi mặc định lên trường thiếu, một số nhánh bỏ qua lỗi DB |
| supabase/functions/dispatch-notifications, deliver-due-items, _shared/webpush.ts | Kiểm tra sự kiện, lease, loại bị tắt, giờ yên lặng, preview, retry, dedup và kết quả. Đang có nhánh đánh dấu sent khi không có kênh hoặc khi insert ledger lỗi |
| supabase/migrations | Đối chiếu schema thực, RLS, RPC, trigger, job định kỳ, grants, phiên thiết bị và ràng buộc uniqueness. Không chỉ sửa frontend |

## 4. N03, N05, N06, N07 trong app iOS

**N03** mở từ Hai đứa → Cài đặt → Widget & Thông báo. Giữ segmented control, chọn Thông báo khi nhận link Notify. Back một cấp. Hàng “Nhắc lịch trên iPhone” có lịch nét mảnh và chú thích “Lịch hẹn, sinh nhật và kỷ niệm”. Dùng UNUserNotificationCenter để đọc trạng thái thật khi hiện màn và quay lại foreground. Chưa hỏi thì chạm mới xin quyền. Đã từ chối hiện “Mở Cài đặt iPhone”. Khi đã cấp, toggle chỉ điều khiển lựa chọn trong app. Xử lý trạng thái hạn chế theo API. Không dùng toggle để giả lập thu hồi quyền hệ thống.

Khối UsTwo Notify có chuông rộng 76–90 pt bên phải, tiêu đề đỏ, mô tả “Nhận tin nhắn và khoảnh khắc khi đóng ứng dụng.” CTA “Kết nối UsTwo Notify”. Đang mở khóa nút, hết thời gian cho thử lại. Sau kết nối chuyển thành “Kiểm tra kết nối” và cho mở quản lý. Không báo đã bật chỉ vì được cấp mã hoặc mở Safari.

Dưới CTA có Xem trước tin nhắn, Loại thông báo, Giờ yên lặng, Thiết bị đã kết nối và Cài đặt nâng cao. Hai hàng loại và giờ là bổ sung ngoài mockup. Cho cuộn trên XS. Mỗi thay đổi có trạng thái lưu độc lập, thất bại trả về giá trị đã xác nhận và cho retry. Không để phản hồi cũ ghi đè thao tác mới.

**N05** sheet nâng cao có URL trang Notify HTTPS từ cấu hình hợp lệ, trở về mặc định, hướng dẫn, nhập/dán mã sáu ký tự một ô hỗ trợ VoiceOver, kiểm tra theo định dạng server, duyệt mã đúng purpose notify. Phân biệt sai, hết hạn, đã dùng, mã Widget, offline và mất phiên. Hủy giữ các kết nối hiện tại. Không yêu cầu người dùng thường nhập Supabase URL, VAPID hoặc khóa bí mật.

**N06** nhóm riêng grant notify. Hiện nhãn thiết bị, lần hoạt động gần nhất nếu có, trạng thái đăng ký xác minh được. Phân biệt đã liên kết, chưa đăng ký, cần bật lại, đã ngắt. Không suy ra thiết bị hiện tại chỉ từ tên iPhone. Thu hồi một thiết bị có xác nhận “Ngừng nhận trên [tên]?”, khóa nút theo ID, hiển thị lỗi khi API không thành công. Không ngắt cặp, không thu hồi WidgetKit hoặc Scriptable của cùng tài khoản.

**N07** giữ nhắc trước 15 phút khi đủ thời gian, đúng giờ, sinh nhật, kỷ niệm lặp và các nhắc cục bộ còn hiệu lực. Dùng ID ổn định theo cặp, sự kiện, lần lặp và loại nhắc. Tạo/sửa/xóa/tắt từng nhóm phải đối soát pending requests, không removeAll bừa bãi. Kiểm tra giao ngày, năm nhuận, đổi múi giờ. Không gửi trùng cùng một lần nhắc qua local và Web Push. Nêu rõ phạm vi giờ yên lặng theo kênh. Nếu áp dụng cho nhắc local, lập lại lịch khi cấu hình thay đổi.

## 5. N04 · Ghép thiết bị và PWA

### Bàn giao từ native

- Phân biệt Safari thông thường với web app được mở từ Màn hình chính. Không giả định cookie, fragment, sessionStorage hoặc localStorage tự đi từ Safari sang PWA. Không tiêu mã ở Safari rồi giả định bản đã cài cũng có token.
- Ưu tiên đường ghép ít chạm từ PWA đã cài. PWA khởi tạo POST widget-api/pair/start với purpose notify và nhãn thiết bị. Giữ pairing_id và client_secret tại client tạo yêu cầu, có hạn và xóa khi hoàn thành. Mở ustwo://pair?purpose=notify&code=<CODE> bằng thao tác người dùng. Trong app kiểm tra phiên, khóa và cặp, hiển thị loại Notify, mã, quyền và thiết bị để người dùng bấm Duyệt hoặc Hủy. Không phê duyệt âm thầm theo URL.
- App dùng gateway duyệt mã với expectedPurpose notify hoặc /pair/approve đúng hợp đồng, không gọi cả hai. Quay về PWA thì kiểm tra /pair/claim với ID và bí mật tạm, hỗ trợ visibilitychange và nút “Tôi đã duyệt”. Xử lý pending, hết hạn, mất mạng, mã dùng rồi, thu hồi. Không tạo nhiều mã hoặc polling vô hạn. Đảm bảo claim nguyên tử và không cấp nhầm loại.
- Thay cách truyền client_secret qua URL #sec. Nếu giữ đường ghép nhanh từ native, chỉ dùng vé một lần thời hạn ngắn ràng buộc đúng phiên và đích đã xác minh, có xác nhận rõ, không trao bearer qua URL. Nếu không bảo đảm chuyển ngữ cảnh, đi thẳng qua luồng PWA khởi tạo và duyệt bằng một lần chạm. Link cũ không tin cậy phải bỏ tham số nhạy cảm khỏi lịch sử và yêu cầu ghép lại an toàn. Không log URL này.
- Luôn giữ phương án dự phòng: hiển thị mã và thời hạn từ server trong PWA, cho người dùng nhập tại N05 rồi quay lại PWA. Khi ghép thất bại không yêu cầu cài lại, không buộc đăng nhập mật khẩu Supabase trên trang web. Dùng phiên web cùng origin với cookie Secure, HttpOnly nếu có backend phù hợp. Với hosting tĩnh, chọn cách lưu tối thiểu theo khả năng thật, hạn chế scope, XSS, TTL và quyền thu hồi. Không tuyên bố IndexedDB miễn nhiễm XSS. Nếu phiên tạm mất, cho cấp mã mới.

### Màn hình và tương tác

1. Safari chưa cài. Đầu trang icon phong thư 48–56 px và UsTwo Notify, giữa là notify-invitation rộng khoảng 220 px. Tiêu đề “Thêm vào Màn hình chính”. Ba bước Chạm Chia sẻ → Chọn Thêm vào Màn hình chính → Mở biểu tượng UsTwo Notify. Trên máy nhỏ thu tranh trước khi giảm chữ. Không vẽ nút cài giả. Có hướng dẫn khi thiếu mục cài.
2. Standalone chưa ghép. Hiện “Liên kết với UsTwo”, nút mở app để duyệt và “Dùng mã ghép thủ công”. Sau claim thành công mới hiện dấu tích “Đã liên kết với UsTwo”. Khi đã ghép, đưa tùy chọn ghép lại xuống phần trợ giúp.
3. Bật thông báo. Chuông vàng khoảng 180–220 px, tiêu đề “Bật thông báo”, mô tả ngắn và CTA. Kiểm tra hỗ trợ Service Worker, Notification, PushManager và HTTPS. Chuẩn bị service worker và VAPID public key trước khi cho bấm. Yêu cầu quyền trực tiếp từ thao tác bấm, không gọi khi vừa tải. Phân biệt default, denied, granted. Khi bị từ chối hướng dẫn mở Cài đặt thông báo cho UsTwo Notify, không hỏi liên tục.
4. Khi được phép, kiểm tra getSubscription, tái dùng subscription hợp lệ hoặc subscribe với userVisibleOnly và applicationServerKey đúng. Gửi endpoint và keys đúng API. Nếu backend lưu lỗi, cho “Thử đăng ký lại”, tái sử dụng subscription phù hợp. Khi xoay VAPID key, đối soát khóa và hướng dẫn tái đăng ký có kiểm soát. Không tạo trùng hoặc tự chiếm endpoint của tài khoản khác.
5. Màn thành công có notify-connected và ba hàng kiểm tra độc lập “Liên kết UsTwo”, “Quyền thông báo”, “Đăng ký Web Push”. Chỉ hiện “Đã bật thông báo” khi cả ba hợp lệ và server xác nhận subscription của đúng thiết bị. Gửi thông báo thử, Quản lý thiết bị, Ngắt liên kết. Thử chỉ gửi tới chính thiết bị, chống nhấn nhanh. Tách “Đã xếp hàng”, “Dịch vụ đã nhận yêu cầu”, “Chưa gửi được”. Không coi HTTP 200 là iPhone đã hiện banner.
6. Trang mở tin dùng notify-letter, tiêu đề an toàn theo loại, CTA “Mở UsTwo” và “Để sau”. Không buộc ghép lại trước khi mở app nếu chỉ cần điều hướng an toàn. Không tự bật native từ worker. Nếu thiếu app có hướng dẫn mở lại sau cài. “Để sau” về trạng thái Notify và không đánh dấu đã xem.

## 6. Web, manifest, service worker và điều hướng

- Bổ sung hoặc sửa manifest.webmanifest với tên UsTwo Notify, id ổn định, start_url và scope tương đối đúng thư mục triển khai, display standalone, theme/background màu kem, icon 192 và 512. HTML có link manifest, apple-touch-icon 180, lang vi và viewport. Kiểm tra file thực trong artifact sau publish, MIME, HTTPS và response 200 không trả HTML thay JS. Không yêu cầu đặt website ở gốc domain.
- Dùng đường dẫn tương đối theo document.baseURI và self.registration.scope. Test cả / và /ustwo-ios-preview/ hoặc subpath thật. Sửa cách dựng target bằng self.location.origin hiện có thể về /index.html sai. Khi click chỉ focus/navigate cửa sổ trong đúng scope, await thao tác, nếu không có thì openWindow tới trang trung gian. Không chuyển hướng cửa sổ khác trên cùng host.
- Chỉ cache shell tĩnh theo danh sách và phiên bản riêng. Chia tài nguyên bắt buộc với tranh tùy chọn để một file thiếu không làm hỏng install. Khi activate chỉ xóa cache cũ có prefix UsTwo Notify. Không cache API, token, nội dung Chat, mã ghép, link riêng hoặc trang có tham số người dùng. Offline mở được hướng dẫn và báo mất mạng. Không hiển thị trạng thái đăng ký giả từ shell cũ.
- Worker push dùng event.waitUntil với showNotification, có thông báo kín đáo nếu payload lỗi. Không push im lặng để làm mới Widget. Tag ổn định theo sự kiện và người nhận, tránh gộp mọi tin do cùng một tag. Không phụ thuộc nút tùy chỉnh của hệ điều hành. Dữ liệu thông báo chỉ gồm trường được phép, tham chiếu tối thiểu, không chèn HTML.
- Chỉ chấp nhận route, tham số và kiểu ID đã liệt kê trong bộ định tuyến thật. Không cho payload hoặc ?open tự do mở mọi URL ustwo://, đặc biệt pair, hành động ghi hoặc URL bên ngoài. Ưu tiên ref mờ, kiểm tra lại quyền tại app. URL không hợp lệ về ustwo://home. Chạm thông báo không tự gửi tin, không tự mở thư một lần, không tự đánh dấu đã xem. App xử lý cold start, Face ID, phiên hết hạn, mất mạng, ID chưa tải hoặc đã thu hồi. Hủy callback phiên cũ khi đổi cặp.

## 7. Loại thông báo và quyền riêng tư

Giữ mặc định kín đáo. Cho bật/tắt từng nhóm thật và “Giờ yên lặng” có giờ bắt đầu/kết thúc, múi giờ hiển thị, xử lý qua nửa đêm theo khoảng [bắt đầu, kết thúc). Dùng cờ bật riêng để tránh mơ hồ khi hai giờ bằng nhau. Tôn trọng chính sách bỏ qua hiện hành, không gửi dồn tin cũ sau khoảng tắt. Không thêm toggle không có tác dụng. Xác minh loại sự kiện thực và nơi tạo outbox, bổ sung hợp đồng tương thích nếu thiếu. Không giả định các event mẫu đã tồn tại.

| Nhóm | Bản kín đáo | Đích hợp lệ sau khi người dùng mở |
|---|---|---|
| Tin nhắn, tin thoại | Bạn có tin nhắn mới | ustwo://chat?messageId=<UUID> hoặc Chat nếu không còn ID |
| Khoảnh khắc | Có khoảnh khắc mới | ustwo://moment/<UUID> đúng mục, gồm video |
| Thư và quà | Có một lá thư đã đến giờ mở | ustwo://letter/<UUID> qua kiểm tra khóa, thời hạn và quyền |
| Đến hoặc rời địa điểm | Có cập nhật địa điểm quen thuộc | ustwo://map nếu đủ quyền |
| Lịch và kỷ niệm | Bạn có lịch hẹn sắp tới | Mở đúng ngày/sự kiện. Nếu thiếu route, bổ sung typed route cùng parser và test, chưa hỗ trợ thì về Hôm nay |
| Góc vui, Ảnh đôi và trò chơi | Bạn có lời mời mới | Tới đúng phiên, câu hỏi dùng ustwo://daily-question. Nếu thiếu route phiên, bổ sung có kiểm tra hoặc về Góc vui |
| Thử trên thiết bị | UsTwo Notify đã nhận thông báo thử | Trang quản lý kết nối, không gửi cho người kia |

Khi người nhận bật preview rõ ràng, cho dùng tên và loại tin nếu chính sách cho phép, ví dụ “An đã gửi một tin nhắn thoại”. Bản tham chiếu buildDiscreetWebPushPayload cấm nội dung Chat, GPS, URL media và token. Giữ giới hạn này. Nếu không có hợp đồng cho phép gửi trích đoạn thì đổi nhãn “Xem trước tin nhắn” thành “Hiện tên người gửi” kèm mô tả, không hứa hiển thị toàn văn. Không tự gửi caption, ảnh, địa chỉ nhà, tọa độ hoặc thông tin riêng của thư. Các ví dụ chi tiết như “An đã về đến nhà” chỉ dùng trong app sau kiểm tra quyền nếu chưa có đồng thuận riêng cho màn hình khóa. Khi không đọc được tùy chọn, ưu tiên kín đáo. Không bật lại notify_status.

## 8. API, lưu tùy chọn và gửi tin

1. Đối chiếu widget-api/pair/start, approve, claim, revoke và web-push-api gồm GET /vapid-public-key, POST /subscribe, POST /unsubscribe, POST /test-self, GET /status, PUT /preferences. Dùng đúng schema thật. Kiểm tra gateway Edge nhận được scoped grant purpose notify. Không dùng token WidgetKit/Scriptable thay Notify. Không vô hiệu xác thực hàng loạt. Kiểm tra grant còn hiệu lực, phiên máy, thành viên cặp, couple_id, pair_version, người nhận và endpoint trước khi ghi hoặc gửi.
2. Dùng thư viện Web Push chuẩn hiện có. VAPID private key, service role và thông tin ký chỉ ở server, public key từ endpoint đúng môi trường. Xác minh tên biến trong repo. Không đưa khóa vào app hay log. Chỉ nhận PushSubscription hợp lệ, HTTPS của dịch vụ push được hỗ trợ. Kiểm tra quyền sở hữu trước upsert endpoint. Không để thay đổi client chuyển subscription của tài khoản khác.
3. Khi cập nhật notification_preferences và sharing_settings, định nghĩa nguồn chuẩn cho muted_types, notify_messages, notify_moments, notify_letters, notify_places, notify_milestones, loại bổ sung, notifyPreview và quiet_hours. Không ghi đè trường không gửi bằng true/false mặc định. Validate boolean, giờ, múi giờ và loại. Dùng update từng phần hoặc RPC nguyên tử. Mọi nhánh kiểm tra error và số dòng bị tác động, kể cả unsubscribe và preferences. Không dựng success khi thao tác chưa xác nhận.
4. Rà đường tạo sự kiện từ message, voice, moment, letter_due, duo_invite, place_event, anniversary và game tới notification_outbox. Ở bước gửi, áp dụng cả nhóm đã tắt, preferred_channel, giờ yên lặng, trạng thái ghép, grant, session, điều kiện quyền và tài nguyên bị thu hồi. Không chỉ kiểm tra muted_types. Không gửi cho người tạo khi đích là người kia. Không phát lại nội dung bị xóa do retry. Kiểm tra cả nguồn kích hoạt tức thời và cơ chế xử lý lại khi mất kết nối, không phụ thuộc người nhận mở app.
5. Với lease_notification_outbox, notification_deliveries và dispatch-notifications, không gắn sent cho NO_ACTIVE_CHANNEL hoặc mọi lỗi insert ledger. Phân biệt vi phạm unique đã gửi thành công, tác vụ còn lease, lỗi tạm thời và lỗi DB. Dùng trạng thái thực được schema hỗ trợ, migration bổ sung khi cần. Chống gửi trùng Web Push và APNs cho cùng sự kiện. Theo dõi riêng từng subscription nếu nhiều thiết bị để retry đúng đích thất bại, không lặp trên đích đã thành công. Không hứa exactly-once qua mạng. Tránh tiết lộ dữ liệu hàng đợi cho caller.
6. Với endpoint hết hiệu lực 404/410 của push provider, vô hiệu đúng subscription. Với 429 tôn trọng Retry-After, lỗi mạng/5xx backoff có jitter và giới hạn. Không xóa grant vì lỗi VAPID server. Kiểm tra timeout và lease hết hạn. Nút Gửi thử phải kiểm tra đúng event thử, không suy ra thành công từ batch có tin khác đã gửi. Chống spam và báo rõ lý do khi bị chặn.
7. Phân biệt tắt một loại, tắt toàn bộ Web Push, ngắt liên kết PWA và ngắt cặp. Khi hủy, đối soát PushSubscription.unsubscribe và trạng thái server. Nếu chỉ hủy cục bộ được, thông báo phần chưa thành công và cho thu hồi từ N06. Khi đăng xuất, đổi phiên, ngắt cặp hoặc thu hồi, ngừng giao đúng phạm vi, dọn thông tin, đóng thông báo cũ khi có thể. Không cam kết thu hồi banner đã được hệ điều hành giao.
8. Giữ RLS, kiểm soát origin và CORS theo môi trường, CSP phù hợp hosting, không script bên thứ ba thu thập dữ liệu. Không log nội dung cá nhân, endpoint, keys, mã ghép, secret hoặc link nhạy cảm. Viết migration bổ sung có kế hoạch rollback nếu cần, không sửa lịch sử migration đã dùng. Mọi thay đổi schema phải chạy được với client cũ hoặc có phương án nâng cấp rõ ràng.

## 9. Kiểm thử và kết quả phải bàn giao

Viết unit, integration, kiểm thử UI và checklist thủ công. Dùng clock giả, fixture hai người A/B, mock provider và môi trường test cô lập. Ghi kết quả theo ID, không đánh dấu đạt bằng ảnh minh họa.

| ID | Điều kiện nghiệm thu |
|---|---|
| NT01 | N03 phản ánh quyền local thật, Web Push tắt vẫn nhận nhắc lịch khi được phép và ngược lại |
| NT02 | Nhắc trước 15 phút, sự kiện sát giờ, sửa, xóa, lặp năm, giao ngày, không tạo trùng |
| NT03 | HTML, manifest, icon, tranh và worker đều tải được tại root và thư mục con. Cache app khác không bị xóa |
| NT04 | Safari chưa cài, PWA vừa cài không có storage của Safari, ghép nhanh và ghép tay đều có đường hoàn tất |
| NT05 | Mã hết hạn, sai loại, từ chối, mở link lạnh, hai lần claim, link lạ không tự cấp quyền |
| NT06 | Chỉ hỏi quyền sau khi bấm, xử lý default/denied/granted, thiếu Push API, thiếu VAPID, mất mạng |
| NT07 | Có subscription cũ, đăng ký lại sau lỗi mạng, không phát sinh bản ghi trùng, không chuyển endpoint sai chủ |
| NT08 | Gửi thử đúng thiết bị, queued khác accepted, lỗi cấp quyền và mất kết nối không báo thành công |
| NT09 | Đóng UsTwo và PWA trên máy B, máy A gửi chat, voice, ảnh, video. Ghi nhận thực tế từng lần trên thiết bị, thử chiều ngược lại |
| NT10 | Tin đến khi đang mở app, bật cả hai kênh, retry và nhấn nhanh không phát trùng cùng sự kiện |
| NT11 | Kiểm từng công tắc, preview tắt, không có text Chat hay tọa độ trong payload. Sửa một trường không đổi các trường khác |
| NT12 | Giờ yên lặng 22:00–07:00, tại 21:59, 22:00, 00:00, 06:59, 07:00 và thay đổi múi giờ |
| NT13 | Chạm banner mở đúng bridge ở subpath, bấm Mở UsTwo đúng ID, Để sau không đánh dấu đã đọc, app đang khóa và đã hết phiên |
| NT14 | Push payload thiếu trường, ID lạ, URL không hợp lệ, tài nguyên đã thu hồi, thư khóa không tự tiêu lượt |
| NT15 | Một đích lỗi 410, một đích thành công, 429, 5xx, lease hết hạn, lỗi ledger, không kênh và cấu hình sai |
| NT16 | Thu hồi một máy, ngắt cặp, đổi tài khoản, đăng xuất, thiết bị cũ không nhận tin mới. Widget và Scriptable độc lập |
| NT17 | So sáu cảnh với mockup, XS, máy lớn, tiếng Việt dài, VoiceOver, chữ lớn, mạng chậm, bàn phím và offline |

Bàn giao code native, PWA hoạt động được, manifest, worker, icons, tài nguyên, Edge Functions, migration nếu cần, test và hướng dẫn tiếng Việt. Viết tài liệu triển khai HTTPS theo host thực, base path, scope, biến môi trường không chứa bí mật, VAPID, lịch chạy dispatcher, cách cài từ Safari và ghép riêng cho cả hai máy, cách thu hồi và bảng chẩn đoán lỗi.

Thực hiện lần lượt kiểm kê → luồng quyền và giao thức → Edge và hàng đợi → UI native và PWA → kiểm thử → hướng dẫn. Chạy git diff --check, kiểm tra JS, manifest, tài nguyên và build/test khả dụng theo repo. Nếu môi trường Windows thiếu Xcode, chuẩn bị lệnh/CI macOS theo scheme thật. Không coi Preview, Appetize hay trình duyệt desktop là bằng chứng đã giao Web Push trên iOS. Báo cáo file sửa, lỗi xác nhận và cách sửa, trạng thái NT01–NT17, bằng chứng, khác biệt so với mockup và phần cần thử trên iPhone. Không tự gửi thông báo đến người dùng thật.

Đối chiếu tài liệu nền khi triển khai:

- [Apple · Sending web push notifications in web apps and browsers](https://developer.apple.com/documentation/usernotifications/sending-web-push-notifications-in-web-apps-and-browsers)
- [WebKit · Web Push for Web Apps on iOS and iPadOS](https://webkit.org/blog/13878/)

Bắt đầu triển khai ngay, tiếp tục các phần độc lập nếu có bước bị chặn.
