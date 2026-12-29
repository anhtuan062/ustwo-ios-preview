# UsTwo • Prompt triển khai toàn bộ ứng dụng iOS

> **Cách dùng.** Mở thư mục dự án trong Codex, Claude Code hoặc một coding agent có quyền đọc, ghi và chạy lệnh. Đặt tệp này vào thư mục gốc. Gửi yêu cầu “Đọc toàn bộ UsTwo-Master-Prompt.md và thực thi từ mục 1 đến mục 12. Bắt đầu sửa mã nguồn ngay, tự build IPA bằng GitHub Actions theo mục 9, triển khai cả ba thành phần của mục 5.5 và theo dõi tiến độ trong STATUS.md.” Có thể dán nguyên tài liệu vào agent. Prompt đã bao gồm yêu cầu sản phẩm, không phụ thuộc lịch sử trò chuyện.

## 1. Nhiệm vụ của bạn

Bạn phụ trách phát triển iOS, backend, UX và kiểm thử cho **UsTwo**, ứng dụng tiếng Việt chỉ dành cho một cặp đôi, cài riêng trên hai iPhone. Hãy tạo sản phẩm chạy được trong repository đang mở, gồm ứng dụng native, WidgetKit, script Scriptable dự phòng, PWA UsTwo Notify, dịch vụ Web Push, backend, migration, công cụ thiết lập, kiểm thử và tài liệu vận hành. Viết mã trực tiếp, chạy thử trong phạm vi môi trường cho phép, xử lý lỗi và lưu bằng chứng.

- Hãy đọc quy định của repository, kiểm tra trạng thái Git, công nghệ, mã hiện có và tài liệu. Nếu dự án trống, khởi tạo ngay. Nếu đã có code, giữ công việc người dùng, tái sử dụng phần đúng và sửa phần thiếu. Không xóa hoặc ghi đè thay đổi ngoài phạm vi.
- Không dừng sau khi nêu kế hoạch, làm màn hình mẫu, hoàn tất đăng nhập hoặc hoàn tất P0. Thứ tự là P0 → P1 → P2. Phải viết mã cho cả ba, kể cả các tính năng ở bản 2.0. Phân biệt việc đã viết mã, đã chạy tự động và đã xác nhận trên máy thật.
- Tự quyết các chi tiết thông thường theo tiêu chí ít thao tác, dễ hiểu, tiết kiệm pin, ít chi phí, ít phụ thuộc. Không tổ chức vấn đáp tính năng. Ghi quyết định có ảnh hưởng vào docs/DECISIONS.md. Nếu có UsTwo-Spec.md, dùng để đối chiếu. Yêu cầu hiện tại của chủ dự án được ưu tiên.
- Không mua gói dịch vụ, đăng ký hội viên, công khai mã, phát hành lên App Store, dùng tài khoản thật hoặc thay đổi dữ liệu production khi chưa được phép. Dùng backend local, tài khoản và ảnh thử cho phát triển. Không yêu cầu gửi mật khẩu, khóa ký hay token qua chat.
- Máy Windows không có Xcode là điều đã biết. Dùng runner macOS của GitHub Actions cho phần đó. Nếu thiếu quyền GitHub, quyền Apple, hai iPhone, Supabase hay APNs, hãy ghi chính xác phần bị chặn, tiếp tục mọi hạng mục độc lập, chuẩn bị lệnh kiểm chứng và hướng dẫn ngắn cho phần còn lại. Không dùng dữ liệu giả trong cấu hình dùng thật. Giữ app chính native. PWA đồng hành chỉ nhận thông báo. Thiếu APNs native không chặn Web Push, Scriptable hoặc việc build WidgetKit.
- Khi sắp hết phiên, cập nhật STATUS.md để phiên tiếp theo tiếp tục đúng chỗ. Không tuyên bố đã hoàn thành toàn bộ khi còn tính năng thiếu.

## 2. Kết quả người dùng cần

Hai người đã liên kết có thể mở ứng dụng, xem ảnh mới nhất, biết đối phương có rảnh không, xem vị trí nếu được chia sẻ, nhắn tin và gửi ảnh trong vài thao tác. Không có danh sách bạn bè, nhóm chat, quảng cáo, thanh toán, bảng tin công cộng hoặc dịch vụ AI bắt buộc.

**Luồng dùng thử đầu tiên phải chạy xuyên suốt.** A và B đăng nhập riêng → xác nhận ghép đôi → A chụp ảnh và gửi → B nhận ảnh, chạm ảnh trên widget hoặc trong ứng dụng → B trả lời → A thấy đúng câu trả lời. Tắt mạng ở một máy và thử lại. Một lần gửi chỉ tạo một tin, một ảnh trong album và tối đa một sự kiện thông báo logic.

**Bối cảnh thiết bị.** Chủ dự án dùng Windows 11 và có thể dùng WSL2. Máy mục tiêu có iPhone XS chạy iOS 18.7.3. Đặt deployment target iOS 18.0 và kiểm tra thiết bị thứ hai khi có. Không yêu cầu Mac cá nhân. Tự động build IPA trên GitHub Actions bằng runner macOS do GitHub cung cấp, tải artifact về Windows và hướng dẫn từng người ký lại bằng SideStore. Xem mục 9 ngay khi bắt đầu. Ưu tiên thử miễn phí trước, không cam kết IPA cài vĩnh viễn hoặc widget/GPS cập nhật đúng từng giây.

## 3. Kiến trúc và cấu trúc bàn giao

Dùng phương án dưới đây khi khởi tạo mới. Nếu repository có lựa chọn tương đương đã vận hành tốt, giữ lại và giải thích cách đáp ứng yêu cầu.

| Thành phần | Phương án |
|---|---|
| iOS | Swift, SwiftUI, Swift Concurrency, Observation. Dùng UIKit ở nơi API native yêu cầu |
| Lưu cục bộ | SwiftData cho cache và hàng đợi, Keychain cho thông tin xác thực, tệp được bảo vệ cho media |
| Camera và âm thanh | AVFoundation, PhotosPicker, ImageIO, AVAudioSession |
| Bản đồ | MapKit và Core Location. Mở Apple Maps khi cần chỉ đường |
| Widget | WidgetKit tự tải thumbnail qua HTTPS và Scriptable dự phòng. App Groups chỉ là tối ưu khi được hỗ trợ |
| Dữ liệu giữa hai máy | Supabase Auth, PostgreSQL, Realtime và private Storage. Dùng SDK Swift chính thức |
| Tác vụ máy chủ | SQL/RPC cho giao dịch, Edge Functions cho phần cần bí mật, scheduler cho thư hẹn giờ và dọn tệp |
| Thông báo | UsTwo Notify trên Màn hình chính, Service Worker và Web Push với VAPID. APNs native tùy chọn khi đủ quyền |
| Kiểm thử | Swift Testing hoặc XCTest, XCUITest, SQL/pgTAP hoặc test tích hợp tương đương, test worker |

Tạo dự án mở được bằng Xcode hoặc cấu hình XcodeGen kèm lệnh sinh project lặp lại được. Cung cấp shared schemes cho ứng dụng, widget, unit test và UI test. Khóa phiên bản phụ thuộc tương thích. Không để hướng dẫn kiểu “tự tạo project rồi chép từng file”.

Cấu trúc gợi ý, có thể điều chỉnh theo repo:

```text
ios/UsTwo/                  App, Core, DesignSystem, Features
ios/UsTwoWidgets/           Widget extension
ios/Shared/                 Widget snapshot, deep links, kiểu dữ liệu dùng chung
scriptable/UsTwoPhoto.js    Widget ảnh dự phòng chạy trên Scriptable
web/notify/                 UsTwo Notify, web manifest, icon, service worker và trang chuyển tiếp
scripts/webpush/            Thiết lập VAPID và kiểm tra cấu hình, không lưu key thật
ios/UsTwoTests/             Domain, repository, đồng bộ, quyền riêng tư
ios/UsTwoUITests/           Hành trình trên giao diện
ios/Config/                 xcconfig mẫu, plist, entitlements theo cấu hình
supabase/migrations/        Schema, RLS, hàm, trigger, index, tác vụ định kỳ
supabase/functions/         Push, kiểm tra media, giao việc theo lịch
supabase/tests/             Phân quyền và nghiệp vụ nhiều phiên
scripts/                    Bootstrap local, test, build và kiểm tra cấu hình
docs/                       Kiến trúc, cài đặt, thử trên hai máy, quyền riêng tư
README.md
STATUS.md
```

Tách View, trạng thái màn hình, nghiệp vụ và truy cập dữ liệu ở nơi có lợi cho kiểm thử. Không gọi thẳng backend từ nhiều SwiftUI view. Tiêm clock, dịch vụ vị trí, thông báo và kho dữ liệu để test thời gian, lỗi, quyền và mất mạng. Một nguồn dữ liệu chuẩn cho từng đối tượng. Cập nhật UI trên MainActor, tránh tác vụ tải lại hoặc đăng ký Realtime trùng khi đổi tab. Không thêm microservice hoặc framework lớn chỉ để dùng một hiệu ứng.

## 4. Thiết kế UX và điều hướng

Dùng đúng **năm tab** theo thứ tự sau. Không có tab quản trị hoặc nút mở chức năng chưa làm xong.

| Tab | Nội dung và thao tác |
|---|---|
| Trang chủ | Ảnh lớn là mặc định. Vuốt ngang giữa ảnh, bản đồ thu nhỏ, kỷ niệm và phòng chung khi đã bật. Chạm ảnh để trả lời |
| Bản đồ | Hai avatar khi đủ quyền, địa danh gần đúng, mốc cập nhật, khoảng cách và bảng thông tin kéo lên |
| Chụp | Mở thẳng camera nếu được phép. Chụp → xem trước → gửi. Không chọn người nhận |
| Trò chuyện | Mở thẳng cuộc hội thoại duy nhất, nhảy đến tin chưa đọc và về tin mới nhất |
| Hai đứa | Album, nhật ký, thư, lịch, hồ sơ, tùy chỉnh, riêng tư và các tiện ích mở rộng |

- Đầu Trang chủ có hai avatar nhỏ, biệt danh và số ngày yêu nếu đã nhập. Nội dung chính chiếm khoảng nửa màn hình. Phía dưới là dòng trạng thái ngắn và ba hành động Nhớ, Ôm, Hôn. Các hành động khác nằm trong “Thêm”. Tùy chọn đổi nội dung đầu tiên, ẩn, hiện, sắp xếp từng phần chỉ ảnh hưởng người đang dùng.
- Chưa có ảnh thì hiển thị “Gửi ảnh đầu tiên”. Chưa có vị trí thì hiển thị “Chưa chia sẻ vị trí”. Mất mạng thì hiển thị thời điểm dữ liệu cuối, không giả vờ đang trực tuyến. Không dùng số 0 thay cho dữ liệu thiếu.
- Giao diện ấm, ảnh thật làm trọng tâm, nền kem nhạt và màu nhấn hồng đất, dùng màu hệ thống cho trạng thái và chế độ tối. SF Symbols, font hệ thống, token khoảng cách và kiểu chữ nhất quán. Tránh nền gradient dày, hàng loạt thẻ KPI, viền phát sáng, chữ nhỏ hoặc quá nhiều trái tim.
- Kiểm tra kích thước 375 × 812 pt, máy lớn, bàn phím tiếng Việt, safe area, Dynamic Type, VoiceOver, Reduce Motion, nút chạm tối thiểu 44 × 44 pt. Cung cấp phản hồi khi gửi, chờ, lỗi, thử lại, trống, thiếu quyền. Có cách thay thế cho thao tác chỉ dựa vào vuốt hoặc nhấn giữ.
- Xin quyền đúng lúc dùng tính năng, giải thích ngắn gọn bằng tiếng Việt. Không ép bật GPS, ảnh, mic, Face ID hoặc thông báo để vào chat. Viết chuỗi quyền trong Info.plist tương ứng với API thực sự sử dụng.

## 5. P0 • Phiên bản 1.0 dùng hằng ngày

### 5.1. Tài khoản, thiết bị và hồ sơ

- Đúng hai tài khoản tạo bằng script phía quản trị, tắt tự đăng ký. Tạo sẵn cặp ở trạng thái chờ. Mỗi người đăng nhập email/mật khẩu riêng, chọn tên và xác nhận đúng người. Chỉ trả dữ liệu chung sau hai xác nhận. Xử lý người đăng nhập trước, xác nhận lặp, từ chối và khôi phục tài khoản.
- Duy trì phiên trong Keychain, làm mới phiên an toàn, có tùy chọn khóa ứng dụng bằng Face ID và xác thực dự phòng của hệ thống. Che nội dung trong app switcher, chờ mở khóa trước khi điều hướng từ widget hay thông báo.
- Mỗi người có một iPhone chính. WidgetKit, Scriptable và Notify dùng quyền phụ tách biệt, gắn với phiên chính và có thể thu hồi riêng. Đăng nhập máy mới cần xác minh lại và xác nhận thay thế. Máy chủ đổi phiên hợp lệ một cách nguyên tử, thu hồi phiên và push token cũ. Phiên cũ không đọc/ghi được kể cả JWT chưa hết hạn. Khi nhận thông báo thu hồi hoặc lỗi quyền, hủy subscription, hàng đợi và cache nhạy cảm. Không hứa xóa ngay trên máy đang ngoại tuyến.
- Bốn phần hồ sơ gồm Tôi, Người ấy, Hai đứa và Ghi chú riêng. Tên, avatar, ngày sinh, sở thích, size, món ăn, quà mong muốn, trường bổ sung và dữ liệu cá nhân khác đều cho phép bỏ qua. Chỉ đưa trường đã cho phép vào hồ sơ đối phương. Tùy chỉnh riêng cách xưng hô, biệt danh, màu và ảnh hiển thị cho người kia. Ghi chú riêng chỉ chủ sở hữu được đọc, kể cả qua API, tìm kiếm, export và Realtime.
- Hồ sơ chung có tên mối quan hệ, ảnh bìa, ngày bắt đầu và múi giờ dùng tính ngày. Mặc định Asia/Ho_Chi_Minh. Tính theo ngày lịch, ngày bắt đầu là ngày 1. Kiểm tra đổi múi giờ và ngày nhuận.
- Có màn hình quản lý quyền, thiết bị, đăng xuất, khôi phục mật khẩu và ngắt kết nối với xác nhận rõ hậu quả. Ngắt kết nối chặn truy cập chung, gửi tin, định vị, lịch giao thư và push cũ. Tránh tự xóa vĩnh viễn dữ liệu khi người dùng chỉ muốn dừng vị trí. Nêu chính sách lưu và xóa trong tài liệu.

### 5.2. Vị trí thông minh và trạng thái

Tách quyền iOS với quyền gửi dữ liệu cho người kia. Mặc định chưa chia sẻ. Mỗi người kiểm soát riêng vị trí, độ chính xác, pin, đang sạc, hoạt động và lần hoạt động gần nhất. Không suy ra người kia đang ngủ hoặc cố tình không trả lời.

| Chế độ | Xử lý |
|---|---|
| Riêng tư | Dừng nguồn cập nhật dùng để chia sẻ, xóa điểm chờ, thu hồi quyền xem và xóa điểm hiện tại trên máy chủ khi có mạng |
| Thông minh | Mặc định sau khi đồng ý. Điều chỉnh theo chuyển động, độ chính xác, thời gian, pin và khả năng chạy nền |
| Tiết kiệm | Ưu tiên thay đổi đáng kể. Tránh giữ GPS chính xác cao khi đứng yên |
| Trực tiếp | Người chia sẻ tự bật 15, 30 hoặc 60 phút, có đếm ngược, dừng sớm, tự về trạng thái trước kể cả tắt |

- Thử các mục tiêu 10–30 phút khi đứng yên, 30–60 giây đi bộ, 10–30 giây đi xe, 3–5 giây cho phiên trực tiếp khi được phép. Đây là chỉ tiêu đo, không phải cam kết. Dùng dịch vụ vị trí phù hợp thay vì vòng lặp timer giữ ứng dụng chạy nền. Giảm tải khi pin dưới 20%, ưu tiên tiết kiệm dưới 10%. Tôn trọng Low Power Mode, độ chính xác giảm và quyền thay đổi trong Settings.
- Luôn có chỉ báo chia sẻ, nút dừng dễ thấy ngay trên bản đồ. B chỉ có thể mời A chia sẻ trực tiếp. Không cho B bật, gia hạn hay bật lại thay A. Dùng thời gian máy chủ và thời điểm kết thúc để kiểm tra phiên ngay cả khi app đã đóng.
- Lưu duy nhất điểm mới nhất được phép, gồm thời gian đo, thời gian nhận, sai số, phiên bản quyền và hạn xem. Không lưu đường di chuyển, không đưa tọa độ vào log, công cụ phân tích, push, widget hoặc hàng đợi lịch sử. Chế độ gần đúng phải giảm độ chính xác trước khi gửi.
- Khi dừng ngoại tuyến, dừng ngay trên máy, bỏ điểm chờ, ghi lệnh thu hồi bền vững. Hiển thị việc đồng bộ đang chờ. Khi nối lại, xử lý thu hồi trước, bỏ gói cũ theo phiên bản quyền. Máy chủ từ chối điểm lỗi thời, điểm của thiết bị cũ hoặc phiên trực tiếp hết hạn. Đặt hạn xem hữu hạn, không phụ thuộc một job dọn dữ liệu chạy đúng giờ.
- Điểm cũ phải có nhãn “Vị trí gần nhất lúc …”. Khi hết quyền hoặc hết hạn xem, ẩn điểm. Chỉ tính khoảng cách khi cả hai điểm đủ mới. Không báo đến nơi dựa trên dữ liệu cũ hay sai số cao. Tốc độ và hướng chỉ hiện khi hợp lệ và được chia sẻ. Nếu không đủ quyền chỉ đường, mở Apple Maps bằng hành động của người dùng.
- Trạng thái chọn nhanh Đang học, Đang bận, Đang về, Đang rảnh, Đang ngủ hoặc tự viết. Tâm trạng và lời nhắn có thể đặt hạn, mặc định 2 giờ. Cho sửa hoặc xóa ngay. Thông tin pin có thời điểm đo, ngừng chia sẻ thì ẩn.

### 5.3. Chụp và chia sẻ ảnh

- Camera trước/sau, flash nếu có, hẹn giờ, đổi ống kính khả dụng, xem trước, chụp lại, chọn ảnh từ PhotosPicker, caption, vẽ và sticker. Dừng phiên camera khi rời tab hoặc chuyển nền. Hỗ trợ ảnh xoay, kích thước lớn, HEIC, thiếu bộ nhớ và tải thất bại.
- Ba kết quả gửi rõ ràng. “Gửi khoảnh khắc” đưa vào album chung và chat. Công tắc “Cho phép hiện trên widget” chỉ áp dụng với khoảnh khắc được phép. “Chỉ gửi trong chat” không đưa vào album hoặc widget. Ảnh riêng trong chat không tự thành ảnh công khai ngoài màn hình ứng dụng khi trả lời, thu hồi hoặc thử gửi lại.
- Chuẩn hóa hướng, xóa GPS và metadata nhạy cảm, tạo thumbnail, nén ở mức hợp lý. Xử lý cả video ngắn và ảnh kèm âm thanh. Tải vào bucket riêng, xác thực tệp trước khi hoàn tất. Dùng một media ID cho mọi tham chiếu, có tiến trình, hủy, thử lại và dọn upload dở. Không tự lưu ảnh vào Photos nếu chưa chọn.
- Người nhận mở ảnh, thả cảm xúc, trả lời đúng ảnh, xem mốc thời gian và xem album theo ngày. Thu hồi nội dung phải xử lý các tham chiếu, ảnh nhỏ, hàng đợi, album và widget đúng quyền.

### 5.4. Trò chuyện

- Một hội thoại. Gửi văn bản, emoji, ảnh, video ngắn, voice message có nghe lại/hủy, sticker và GIF từ tài nguyên được phép. Trả lời, reaction, sửa, thu hồi tin mình gửi, ghim, đánh dấu yêu thích riêng, tìm kiếm và phân trang lịch sử. Không tải toàn bộ media khi mở chat.
- Phân biệt đang chờ, đang gửi, máy chủ đã nhận, thiết bị nhận đã xác nhận, đã xem và gửi lỗi. Chỉ ghi đã xem khi nội dung thực sự mở và người dùng cho phép. Trạng thái đang nhập tự hết hạn. Không dùng push làm bằng chứng đã đọc.
- Ghi hàng đợi bền vững trước khi gửi. Dùng client_message_id cố định theo người gửi khi retry. Hiển thị tạm tại máy, hợp nhất với phản hồi máy chủ và Realtime. Bù dữ liệu bằng truy vấn có cursor sau khi reconnect, khi mở lại app hoặc khi mất sự kiện. Thử mất phản hồi ngay sau commit.
- Tôn trọng quyền sửa/xóa, đồng bộ trạng thái đã thu hồi về máy còn lại. Không để nội dung cũ xuất hiện trong trích dẫn, tìm kiếm hoặc thumbnail. Tránh gửi tin của phiên cũ sau khi đổi tài khoản.

### 5.5. WidgetKit, Scriptable và UsTwo Notify • Bắt buộc ở P0

Triển khai và bàn giao **cả ba** ngay cả khi một đường đã chạy tốt. Mỗi người chỉ cần thiết lập một loại widget và bật thông báo một lần trên máy mình. Trong Hai đứa → Cài đặt → Widget và thông báo, hiển thị ba trạng thái riêng, hướng dẫn theo bản cài, nút thử, lần kết nối gần nhất và nút thu hồi. Phân biệt “đã đăng ký”, “máy chủ đã gửi” và “đã thấy trên iPhone”. Không tự nhận biết widget hiển thị nếu chỉ có bằng chứng backend trả ảnh.

| Đường sử dụng | Cách hoạt động | Khi gặp giới hạn |
|---|---|---|
| Full + WidgetKit | Extension lấy ảnh thu nhỏ qua HTTPS, hỗ trợ cỡ nhỏ/vừa, chạm để trả lời | Nếu không ký được, extension bị bỏ hoặc không xuất hiện, hướng dẫn dùng Scriptable |
| Core hoặc Full + Scriptable | Chạy script cài riêng trong Scriptable, dùng cùng API widget | Chỉ cần thêm một widget. Nếu script chưa ghép, hiện nút thiết lập |
| Cả hai bản + UsTwo Notify | Web app độc lập trên Màn hình chính nhận Web Push qua VAPID | Nếu từ chối quyền hoặc chưa cài, chat trong IPA vẫn hoạt động và tải bù khi mở |
| APNs native | Chỉ bật nếu chứng thực, entitlement và thử nghiệm thành công | Không phải điều kiện của ba đường trên. Không gửi song song cùng một sự kiện |

#### 5.5.1. API và quyền dành riêng cho widget

- Tạo một dịch vụ lấy ảnh dùng chung cho WidgetKit và Scriptable, có migration, kiểm thử và cấu hình mẫu. Máy chủ tự suy ra người xem, người gửi và cặp từ quyền đã cấp. Không tin user ID hoặc couple ID do widget truyền. Không chia sẻ mật khẩu, phiên Supabase chính, URL công khai, service role hoặc quyền đọc album.
- Cài đặt trên cùng iPhone mà không phải quét mã QR bằng chính máy đó. Khi widget chưa có quyền, cho nó tạo yêu cầu ghép thiết bị với một bí mật ngẫu nhiên chỉ lưu cục bộ và một mã xác nhận ngắn, dùng một lần, hết hạn sau 5 phút. Mở UsTwo bằng một lần chạm hoặc nhập mã trong Cài đặt. Người đã đăng nhập kiểm tra loại widget, tên thiết bị và chủ động duyệt. Widget dùng bí mật ban đầu để hoàn tất khi chạy lại. Mã hiển thị riêng lẻ không đổi được quyền. Hạn chế thử sai, chống dùng lại và xử lý trường hợp hết hạn ngay trong UI.
- Gợi ý hợp đồng gồm POST /widget/pair/start, POST /widget/pair/approve, POST /widget/pair/claim, GET /widget/latest và POST /widget/revoke. Endpoint approve/revoke yêu cầu phiên native hợp lệ. Sau khi claim, cấp quyền chỉ đọc cho đúng widget và phiên thiết bị, có hạn và thu hồi được. Truyền bằng Authorization header qua HTTPS. Lưu ở Keychain riêng của extension hoặc Scriptable. Không ghi mã bí mật vào deep link, tham số widget, mã nguồn, log hay analytics.
- GET /widget/latest chỉ trả ảnh gần nhất **của người kia** đã chủ động cho phép và người nhận đã bật hiển thị. Trả JSON tối thiểu gồm tham chiếu mờ, phiên bản, thời gian, hạn hiển thị và đường dẫn thumbnail cùng dịch vụ, có thể thêm caption nếu đã cho phép. Yêu cầu xác thực lại khi đọc thumbnail. Ảnh đã bỏ EXIF, kích thước phù hợp widget. Không trả URL ảnh gốc. Không dùng ảnh chat, ảnh xem một lần, ảnh bị thu hồi, nháp, thư khóa hoặc nội dung của cặp cũ. Không lộ tọa độ.
- Phân biệt 200 có dữ liệu, 204 chưa có ảnh, 304 còn mới nếu hỗ trợ ETag, 401/403 mất quyền, 429 cần đợi và lỗi mạng. Kiểm tra lại quyền trước khi trả 304. Dùng dữ liệu cache còn hạn khi mất mạng nếu người dùng cho phép. Hết hạn, mất quyền hoặc không còn ảnh thì chuyển sang trạng thái kín, không tự chọn ảnh cũ ngoài danh sách được phép.
- Khi thay máy, đăng xuất, thu hồi chia sẻ hoặc ngắt ghép, chặn truy cập tiếp theo ngay ở backend. Xóa cache và yêu cầu tải lại trên client khi nhận được thay đổi. Có nút gỡ từng widget và hướng dẫn xóa widget khỏi màn hình. Nêu rõ iOS có thể giữ bản hiển thị cũ đến lượt làm mới, nhất là khi ngoại tuyến. Khóa Face ID trong app không che ảnh đã cho hiển thị trên widget.

#### 5.5.2. WidgetKit trên bản Full dành cho SideStore

- Viết Widget Extension thật dùng SwiftUI, WidgetKit, TimelineProvider và URLSession. Bản Full mặc định phải build không cần App Groups, shared Keychain hay APNs native. Provider tự tải dữ liệu trong lượt tạo timeline, dùng bộ nhớ riêng của extension. App Group chỉ là tối ưu tùy chọn nếu đã ký và kiểm chứng hai target cùng truy cập được. Không giả định app chính đọc được sandbox của extension.
- Tạo placeholder và ảnh mẫu không chứa dữ liệu riêng. Khi chưa ghép, đưa ra thao tác Kết nối. Bảo đảm có cách chạy lại sau khi duyệt, ví dụ nút làm mới trong widget qua App Intent khi hỗ trợ. Giới hạn thời gian tải, dung lượng, số lần thử và giải mã ảnh. Không giữ socket hay vòng lặp nền.
- Hiển thị ảnh theo kiểu lấp đầy khung, cắt hợp lý, tùy chọn chú thích ngắn, thời điểm ảnh và trạng thái chưa đồng bộ. Lập lịch dự kiến làm mới và một entry kín khi cache hết hạn. Yêu cầu WidgetCenter reload khi app đang chạy và nội dung đã đổi nếu thích hợp. iOS quyết định lúc chạy. Không hứa thay ảnh tức thì. Web Push của PWA không đánh thức IPA hoặc buộc WidgetKit tải ảnh.
- Chạm widget mở tuyến ustwo://moment/<opaque-id>. Đăng ký scheme cho bản cài, chỉ chấp nhận đường dẫn cho phép, xác thực và kiểm tra lại quyền trước khi tải. Mở đúng khoảnh khắc kèm nút Trả lời. Nếu ảnh bị thu hồi, quay về Trang chủ an toàn. Không đặt dữ liệu riêng hoặc thông tin đăng nhập vào URL.

#### 5.5.3. Scriptable dự phòng chạy độc lập với extension

- Viết tệp scriptable/UsTwoPhoto.js thực sự chạy trong Scriptable trên iPhone. Kèm hướng dẫn tiếng Việt và tệp mẫu cấu hình endpoint HTTPS. Không yêu cầu sửa JavaScript để nhập bí mật. Lần chạy trong app Scriptable có menu Kết nối, Thử tải ảnh, Cấu hình hiển thị, Hủy liên kết. Dùng cùng quy trình duyệt bên trên với quyền độc lập.
- Dùng ListWidget, Request, Keychain, Script.setWidget và Script.complete theo API chính thức. Tự nhận kích cỡ nhỏ/vừa, tải thumbnail đã xác thực, xử lý lỗi rõ ràng, mở cùng deep link. refreshAfterDate là đề nghị với iOS. Cung cấp tùy chọn làm mới thủ công khi nền tảng hỗ trợ. Không mở hộp thoại khi script đang chạy trong widget.
- Chỉ lưu quyền tối thiểu trong Keychain, không ghi token vào file đồng bộ iCloud. Không tải rồi thực thi script từ xa. Dữ liệu nhạy cảm không để trong log hoặc file script. Giải thích Scriptable là app bên thứ ba có quyền xem dữ liệu widget đã cấp. Mặc định chỉ hiển thị ảnh, các tùy chọn caption, số ngày yêu, tâm trạng, khoảng cách gần đúng cần quyền riêng tương ứng. Không trả tọa độ gốc.
- Có hướng dẫn trên từng iPhone để cài Scriptable, nhập script, chạy lần đầu, duyệt trong UsTwo, chạy lại, thêm widget Scriptable, chọn UsTwoPhoto rồi kiểm tra ảnh và thao tác chạm. Cho phép A dùng WidgetKit và B dùng Scriptable cùng lúc trên hai điện thoại.

#### 5.5.4. UsTwo Notify • Web Push không yêu cầu gói Apple Developer trả phí

- Tạo ứng dụng web nhỏ độc lập trong web/notify/ với trang tiếng Việt, manifest có id và scope ổn định, start_url, display standalone, icon thường và apple-touch-icon, service worker cùng origin, hướng dẫn cài và trang mở nội dung. Dùng HTTPS với tên miền ổn định. Không phụ thuộc URL preview thay đổi theo commit. Chỉ cache tệp giao diện tĩnh, không cache phản hồi xác thực hay nội dung chat.
- Mỗi máy mở URL bằng Safari → Chia sẻ → Thêm vào Màn hình chính → mở **UsTwo Notify từ biểu tượng vừa thêm**. Kiểm tra chế độ chạy và hỗ trợ Service Worker, Push API, Notifications API. Hiện nút “Bật thông báo” sau khi sẵn sàng. Nếu chưa cài hoặc quyền bị từ chối thì hướng dẫn cụ thể, không lặp lại hộp thoại.
- Liên kết PWA với đúng người và thiết bị bằng quy trình duyệt một lần từ UsTwo, mục đích notify riêng biệt với widget. PWA chỉ có quyền quản lý thông báo của chính nó. Không tạo phiên iPhone chính thứ hai, không đăng xuất IPA và không cấp quyền đọc chat. Có nút ngắt liên kết ở cả hai giao diện.
- Chuẩn bị service worker và VAPID public key trước khi người dùng bấm. Yêu cầu quyền trong thao tác trực tiếp của người dùng, gọi PushManager.subscribe với userVisibleOnly: true và applicationServerKey đúng chuẩn. Kiểm tra getSubscription để dùng lại hoặc cập nhật đăng ký. Hỗ trợ tắt, bật lại, quyền bị thu hồi, subscription thay đổi và đăng ký lại khi mở PWA.
- Service worker xử lý push bằng event.waitUntil và registration.showNotification cho mỗi sự kiện Web Push nhận được. Có thông báo mặc định an toàn nếu payload thiếu dữ liệu. Không gửi silent push, không lạm dụng Web Push để chạy GPS hoặc refresh widget. Khi người dùng chạm thông báo, notificationclick focus hoặc mở trang cùng origin có nút “Mở UsTwo”. Sau cú chạm chủ động, thử deep link đến đúng chat, ảnh hoặc thư. Có hướng dẫn nếu chưa cài IPA, hết hạn chữ ký hoặc iOS không mở scheme. Không giả định chạm thông báo luôn mở được native trực tiếp.
- Mặc định tiêu đề UsTwo và nội dung kín như “Bạn có tin nhắn mới” hoặc “Có ảnh mới”. Cho người dùng chọn loại tin, ảnh, tương tác, thư đến hạn, kỷ niệm, tâm trạng và báo đến nơi đã đồng ý. Không gửi tọa độ, đường dẫn ảnh, nội dung riêng tư hoặc token trong payload. Chỉ gửi tham chiếu mờ. Tôn trọng giờ yên tĩnh ở máy chủ trước khi gửi. iOS và Focus quyết định cách hiển thị cuối cùng.
- PWA không có quyền truy cập app chính. Không coi việc nhận web push là bằng chứng tin đã đọc. Nếu IPA tạm không mở được, trang Notify vẫn thông báo trạng thái và hướng dẫn gia hạn. Không hứa nhận mọi thông báo hoặc giao đúng thời điểm.

#### 5.5.5. Máy chủ Web Push và vận hành miễn phí

- Cài dịch vụ Web Push chuẩn bằng thư viện được duy trì và tương thích runtime đã chọn. Ưu tiên Supabase Edge Functions nếu thư viện chạy được. Nếu không, dùng worker/serverless tương thích trong hạn mức miễn phí. Tạo lệnh sinh VAPID một lần bằng thư viện chuẩn, mẫu VAPID_SUBJECT, VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY và NOTIFY_ORIGIN. Khóa riêng chỉ ở môi trường server. Không sinh lại khóa mỗi deploy. Có quy trình đổi khóa và đăng ký lại.
- Viết API đăng ký/cập nhật, hủy, gửi thử đến chính người dùng, quản lý ưu tiên và xem trạng thái. Lưu endpoint, p256dh và auth của PushSubscription ở nơi chỉ dịch vụ máy chủ đọc được. Liên kết với user, thiết bị, phiên, phiên bản ghép cặp và thời điểm vô hiệu. Hạn chế tốc độ, chống CSRF khi dùng cookie, kiểm tra origin, xác thực quyền và endpoint push HTTPS hợp lệ. Không để máy chủ gửi tới URL tùy ý. Che endpoint và key trong log.
- Dùng chung notification_outbox. Sau khi giao dịch chat/ảnh commit, chọn đúng người kia, loại trùng theo logical_event_id, người nhận và thiết bị. Một ảnh kèm bản ghi chat chỉ phát một thông báo. Nếu Native APNs đã được kiểm chứng và người dùng chọn, ưu tiên một kênh duy nhất, không phát kép. Kiểm tra lại cặp, phiên, quyền, giờ yên tĩnh và hạn trước khi gửi. Khi ngắt liên kết, hủy tác vụ cũ và vô hiệu hóa subscription. Giải thích giới hạn với thông báo đã chuyển cho dịch vụ push.
- Tách trạng thái đã xếp hàng, dịch vụ push chấp nhận, bị lỗi và người dùng đã mở. Loại đăng ký bị trả 404/410, xử lý 429 theo Retry-After và 5xx với backoff hữu hạn. Ghi lỗi cấu hình 401/403 và tránh lặp vô hạn. Dùng TTL, tag và khóa chống trùng phù hợp. Không suy diễn 2xx đồng nghĩa đã hiển thị trên iPhone.
- Cung cấp bản build tĩnh và hướng dẫn triển khai trên một dịch vụ HTTPS có gói miễn phí phù hợp, ví dụ Cloudflare Pages, kèm cấu hình backend, giới hạn, cách thử và gỡ. Không bắt buộc mua domain, dùng máy Windows chạy liên tục hoặc mua Apple Developer. Không tự mở dịch vụ trả phí. Nếu thiếu quyền deploy, tạo gói sẵn triển khai, lệnh thực thi, ghi trạng thái BLOCKED cho phần chưa chạy và tiếp tục test local.

## 6. P1 • Tương tác và kỷ niệm

Các mục dưới đây đều phải có luồng tạo, lưu, nhận và sử dụng thật trên hai máy nếu là nội dung chung. Dùng lại hạ tầng media, chat, đồng bộ và kiểm soát quyền của P0. Đặt tiện ích ít dùng trong Hai đứa, không thêm tab.

### 6.1. V1.1 • Tương tác nhanh

- Nhớ, Ôm, Hôn, Tim, Chọc, Xoa đầu, Làm hòa và lời mời đi chơi. Có hoạt ảnh gốc, rung nhẹ tùy chọn khi app đang mở, giới hạn tần suất để tránh làm phiền. Nếu app đang đóng, dùng push khi đủ điều kiện. Không hứa điều khiển rung từ xa tùy ý.
- Đếm nỗi nhớ theo ngày. Hai lần Nhớ từ hai người trong 30 giây theo thời gian máy chủ tạo một sự kiện “Cùng nhớ nhau”. Ghép mỗi lần tối đa một lần, không nhân đôi khi reconnect.
- Chạm đồng thời khi cả hai cùng mở màn hình. Theo dõi sự kiện bắt đầu, nhả tay, timeout và mất kết nối. Chỉ chạy hiệu ứng chung khi hai khoảng nhấn thực sự giao nhau.
- Bảng vẽ chung theo nét có ID, người vẽ, thứ tự, màu, độ rộng và điểm chuẩn hóa. Hỗ trợ làm lại khi nối mạng, hoàn tác nét của mình, lưu bản vẽ vào album, gửi lời nhắn viết tay. Tránh truyền cả ảnh ở mỗi lần di chuyển.
- Làm hòa hai chiều, lời nhắn động viên, hẹn giờ chúc ngủ ngon và chào buổi sáng. Cho phép tắt theo loại. Không ép đối phương trả lời.

### 6.2. V1.2 • Nhật ký và thư

- Nhật ký chung dạng dòng thời gian. Tạo, sửa, xóa mục có tiêu đề, ngày, nội dung, ảnh và địa điểm tùy chọn. Tạo từ ảnh hoặc tin nhắn được phép lưu. Phân biệt tham chiếu với bản sao, tôn trọng thu hồi. Ảnh, thư hoặc tin “chỉ xem một lần” không được tự lưu vào nhật ký.
- Album theo tháng, chuyến đi, địa điểm, ảnh đôi, yêu thích và album tự tạo. Bản đồ kỷ niệm chỉ dùng ghim được chủ động lưu. Địa điểm dự định và đã đến có ký hiệu riêng. Không suy diễn lịch sử từ GPS nền.
- Sinh nhật, kỷ niệm, đếm ngược, cột mốc 100/200/365/500/1.000 ngày, ngày này năm trước và kỷ niệm ngẫu nhiên. Tránh thông báo lặp và xử lý 29/2 theo quy tắc được ghi rõ.
- Thư tình có nháp riêng, gửi ngay, hẹn ngày mở, “Mở khi…”, hộp thời gian, hộp quà, phiếu quà tặng, hũ điều ước và danh sách điều yêu ở người ấy. Dùng chung mô hình thư với giao diện theo loại. Phiếu chỉ đổi một lần trong giao dịch nguyên tử. “Mở khi buồn” do người nhận chủ động chọn.
- Với thư hẹn giờ, nội dung và file đính kèm phải bị chặn tại backend trước hạn, kể cả qua API trực tiếp, URL tệp, tìm kiếm, Realtime và push. Cho người gửi sửa/hủy trước hạn. Kiểm tra lại ghép đôi khi đến hạn. Lưu thời điểm theo UTC, trình bày theo múi giờ đã chọn. Job chạy lặp không gửi trùng. Trễ thông báo không làm thư bị khóa sau giờ mở.
- Tin hẹn giờ, tự biến mất, nội dung cần xác thực cục bộ và ảnh một lần xem. Nếu một lần xem, cấp quyền truy cập nguyên tử và không lưu vào widget/album/cache lâu dài. Mô tả rõ giới hạn ảnh chụp màn hình, bản sao ngoài ứng dụng và file đã tải. Không quảng cáo tính năng bảo mật tuyệt đối.

### 6.3. V1.3 • Hoạt động chung

- Ảnh đôi và khoảnh khắc mỗi ngày. A mời, B đồng ý hoặc bỏ qua, mỗi người chụp một ảnh. Chỉ ghép khi đủ hai ảnh trong phiên hợp lệ. Lưu múi giờ, xử lý phiên hết hạn, hủy, upload muộn và retry. Tự ghép khung đôi trên thiết bị, không gửi dữ liệu cho dịch vụ AI.
- Địa điểm quen thuộc và thông báo đến/rời nơi. Chính người mang máy bật cho từng nơi, từng kiểu sự kiện. Hỗ trợ lời nhắn theo địa điểm, gỡ quyền, kiểm soát sai số, thời gian lưu lại và khoảng chống lặp. Dừng chia sẻ phải dừng gửi các sự kiện liên quan. Không biến geofence thành lịch sử di chuyển.
- Khi ở cạnh nhau, hai người cùng xác nhận bắt đầu buổi hẹn, có thể dừng, chụp ảnh và chọn lưu kỷ niệm. Chế độ ngủ là tự khai báo, cho gửi lời chúc, đặt nhắc giờ thức cục bộ và ghi nhận giờ thức. Không mặc định theo dõi sức khỏe.
- Lịch chung, lời mời hẹn, phản hồi, điều chỉnh thời gian, khoảng rảnh do hai người nhập, danh sách ăn/chơi/phim/quà và quỹ chung ghi chép thủ công. Không kết nối tài khoản ngân hàng. Tổng hợp theo tuần/tháng/năm từ dữ liệu được phép. Xuất ảnh hoặc video ngắn bằng tài sản của hai người, không cần nhạc. Cho xem lại trước khi lưu hoặc chia sẻ.
- Widget bổ sung theo khả năng từng loại gồm đếm ngày, khoảng cách gần đúng, tâm trạng, pin, Nhớ, lời nhắn, đếm ngược và kỷ niệm. Màn hình khóa mặc định kín. Hành động tương tác phải kiểm tra quyền tại thời điểm chạy. Nếu thiếu entitlement, mở đúng màn hình trong app.

## 7. P2 • V2.0 thế giới chung

Phát triển sau khi đã triển khai P0 và P1. Cho phép ẩn cả nhóm. Nghiệm thu từng tính năng bằng trạng thái lưu bền và tương tác qua hai phiên thật hoặc hai client tích hợp.

- **Căn phòng.** Dùng SwiftUI Canvas hoặc SpriteKit, hình vector gốc, hai nhân vật, bàn, giường, sofa, khung ảnh do người dùng chọn và đồ trang trí. Chọn/mua bằng xu ảo, đặt, di chuyển, lưu, đồng bộ. Hoạt ảnh bám theo trạng thái người dùng chia sẻ. Giảm chuyển động và dừng render khi không hiển thị.
- **Thú cưng.** Chọn mèo, chó hoặc thỏ, đặt tên, cho ăn, tắm, chơi, ngủ, thay trang phục và mở khóa giai đoạn trưởng thành. Widget thú cưng khi hỗ trợ. Không chết hoặc mất tiến độ do nghỉ dùng.
- **Cây tình yêu.** Phát triển theo hoạt động chung, ra hoa vào dịp kỷ niệm. Có thể gắn ảnh được chọn. Sổ xu có khóa duy nhất theo sự kiện thưởng. Giao dịch mua kiểm tra số dư ở máy chủ. Không tiền thật.
- **Câu hỏi trong ngày.** Kho câu hỏi tiếng Việt tự biên soạn. Mỗi người chỉ thấy câu trả lời của mình đến khi cả hai nộp. Backend thực thi điều kiện mở, không tải trước đáp án người kia rồi che bằng UI.
- **Trò chơi.** Cờ caro, kéo búa bao, ai hiểu ai hơn, vẽ và đoán, thật hay thử thách có quyền bỏ qua, đố vui kỷ niệm tự soạn, vòng quay ăn gì/đi đâu và thử thách 7 hoặc 30 ngày. Dùng chung phòng chơi hai người. Phân biệt lượt, kiểm tra nước đi, khóa lựa chọn kín đến khi cả hai chọn, khôi phục khi mất mạng, chơi lại, thoát và xử lý người kia ngoại tuyến. Dùng nội dung, nhân vật và hình ảnh gốc.

## 8. Hợp đồng backend, dữ liệu và quyền riêng tư

### 8.1. Migration và mô hình dữ liệu

Viết migration có thể dựng từ cơ sở dữ liệu sạch. Các nhóm bảng sau là gợi ý trách nhiệm, không yêu cầu tạo bảng thừa. Ghi ERD, khóa, index, cascade, chính sách lưu và quyền trong docs/DATA.md.

| Nhóm | Dữ liệu và bất biến |
|---|---|
| Identity | profiles, couples, couple_members, device_sessions, push_tokens. Hai vị trí thành viên cố định, một phiên chính mỗi người, khóa duy nhất và xác nhận hai phía |
| Widgets | companion_pairings, widget_grants. Tách loại tiện ích, quyền, mã ghép dùng một lần, thời hạn và trạng thái thu hồi |
| Web Push | web_push_subscriptions, notification_preferences, notification_deliveries. Duy nhất theo endpoint đã đăng ký, gắn đúng thiết bị và phiên. Không cho client đọc bảng thông tin gửi |
| Privacy | sharing_settings, profile_fields, viewer_overrides, private_notes. Phân tách dữ liệu chủ sở hữu với projection được chia sẻ |
| Presence | statuses, location_grants, latest_locations, saved_places. Một điểm mỗi người, thời hạn và phiên bản quyền, không lưu bảng lịch sử GPS |
| Conversation | messages, receipts, reactions, media, moments, attachments. ID phía client để chống lặp, thứ tự ổn định theo máy chủ, tombstone khi thu hồi |
| Interaction | touch_events, drawing_sessions, strokes, duo_sessions. Phân biệt tín hiệu tạm thời và kết quả cần lưu |
| Memories | journal_entries, albums, album_items, memory_pins, letters, scheduled_deliveries, calendar_events, list_items |
| Together | rooms, inventory, pets, trees, coin_ledger, daily_answers, game_sessions, game_moves |
| Operations | notification_outbox, delivery_attempts, giới hạn tần suất, dọn tải dở. Tránh lưu bản sao nội dung riêng trong log |

- Ràng buộc dữ liệu tại DB, không chỉ tại client. Tối thiểu có unique theo người gửi và client ID, thành viên và ghế trong cặp, token hoạt động, sự kiện thưởng, lần giao thư. Dùng chỉ mục cho truy vấn theo cặp/thời gian và tác vụ đến hạn. Phân trang bằng cursor có khóa phụ khi trùng thời gian.
- Cặp bị ngắt và cặp được xác nhận lại có phiên bản liên kết riêng. Lệnh cũ không được làm sống lại quyền GPS, thư hay thông báo của phiên trước. Xử lý ghi đồng thời bằng transaction, khóa hoặc so sánh version phù hợp.
- Lập bảng hợp đồng thao tác trong docs/API.md. Với mỗi thao tác ghi actor, điều kiện, request/response mẫu đã bỏ dữ liệu riêng, lỗi, khả năng retry, idempotency và tác động tới cache. Tránh thêm lớp REST trùng chức năng nếu RPC và SDK đủ dùng.

### 8.2. Thao tác quan trọng cần thực thi và kiểm thử

1. confirm_pair, replace_device, revoke_device, disconnect_pair. Kiểm tra danh tính, phiên, ghép đôi, thu hồi và vô hiệu hóa hàng chờ liên quan.
2. update_sharing, start_live, stop_sharing, publish_location, read_partner_location. Kiểm tra chủ sở hữu, phiên bản quyền, thời gian đo, hết hạn và độ chính xác được phép. Không cho đọc thẳng bảng gốc để bỏ lọc.
3. reserve_media, finalize_moment, send_message, mark_received, mark_read, recall_message. Upload và giao dịch DB là hai bước. Chỉ công bố tham chiếu tới file hợp lệ. Retry trả về cùng kết quả. Có tác vụ dọn media mồ côi an toàn.
4. schedule_letter, cancel_letter, read_letter, deliver_due_items. Xử lý hủy đồng thời với worker, khóa quyền tệp trước giờ mở, chống xử lý trùng, giao chậm và thu hồi quyền.
5. submit_daily_answer, reveal_answers, apply_room_action, submit_game_move, spend_coins. Kiểm tra điều kiện ở máy chủ. Không tin điểm, số dư, ID chủ sở hữu hoặc thời gian mở do client tự khai.

### 8.3. Phân quyền, sự kiện và media

- Bật Row Level Security và giới hạn GRANT cho bảng, view, RPC, Storage và kênh Realtime. Mặc định từ chối. Dùng danh tính đã xác thực và kiểm tra phiên thiết bị còn hoạt động ở server cho dữ liệu nhạy cảm. Kiểm tra quyền cả đọc lẫn ghi. Không dùng user metadata do client sửa được để cấp quyền.
- Khi cần SECURITY DEFINER, giới hạn execute, đặt search_path an toàn, ghi đầy đủ schema và kiểm tra người gọi trong hàm. Không cho người dùng tự thêm thành viên, chuyển quyền sở hữu hoặc tự mở cờ đã xác nhận của người kia.
- Ứng dụng chỉ dùng URL dự án và publishable key theo cấu hình. Bí mật quản trị, khóa VAPID riêng và khóa APNs chỉ ở môi trường máy chủ hoặc kho bí mật triển khai tương ứng. Tuyệt đối không đưa vào job build ứng dụng, script widget hoặc gói web tĩnh. Không commit .env, .p8, .p12, provisioning profile, token hay tài khoản thật. Tạo mẫu cấu hình có kiểm tra lỗi, hướng dẫn thiết lập và quét bí mật trước bàn giao.
- Tệp luôn ở bucket riêng. Quyền đọc file phải đúng bằng quyền đọc nội dung gốc. Ưu tiên đọc xác thực có kiểm tra quyền. Nếu dùng URL ký ngắn hạn, ghi rõ khoảng truy cập còn lại sau thu hồi. Với nội dung chỉ xem một lần hoặc cần thu hồi tức thời, dùng cổng đọc xác thực phù hợp. Không đặt email hay tọa độ trong đường dẫn.
- Kiểm tra MIME thực, kích thước, thời lượng, quyền và tần suất upload. Ghi giới hạn mặc định có thể cấu hình. Xóa tệp qua Storage API khi không còn tham chiếu hợp lệ. Tách thumbnail khỏi bản gốc và áp dụng cùng chính sách.
- Realtime chỉ phát sự kiện đúng phạm vi. Với dữ liệu nhạy cảm, ưu tiên báo có thay đổi rồi tải lại qua API đã kiểm quyền. Realtime bị gián đoạn không làm mất dữ liệu. Xử lý client đang mở socket khi ngắt ghép hoặc thay thiết bị.
- Tạo sự kiện thông báo trong cùng giao dịch với thay đổi nghiệp vụ. Worker lấy công việc theo lease, kiểm tra quyền lần cuối, bỏ qua sự kiện hết hạn hoặc đã giao, backoff có giới hạn và ghi lỗi đã loại dữ liệu cá nhân. Chống trùng ở server và UI. Không hứa hệ thống vận chuyển bên ngoài giao đúng một lần.
- Hạn chế cache theo người dùng, khóa tệp, xóa bản tạm, bỏ dữ liệu nhạy cảm khỏi log/crash report. Ghi rõ dữ liệu nào lưu ở máy chủ. Không tuyên bố mã hóa đầu cuối nếu chưa xây dựng và kiểm chứng. Không đưa khóa người dùng vào tài liệu.

## 9. Windows 11 → GitHub Actions → IPA → SideStore trên hai iPhone

**Đây là đường triển khai chính, bắt buộc thực hiện.** Người dùng không có máy Mac. GitHub Actions dùng runner macOS để tạo hai lựa chọn từ cùng commit. Ưu tiên thử **UsTwo-Full-unsigned.ipa** có WidgetKit, không yêu cầu APNs native hoặc App Groups. Nếu SideStore không giữ được extension, dùng **UsTwo-Core-unsigned.ipa** cùng Scriptable. Cả hai bản đều hỗ trợ ghép với UsTwo Notify. Mỗi người chỉ cần một bản IPA trên iPhone của mình và có thể chọn khác nhau. Dùng chung một tệp cho hai máy khi chọn cùng variant. Không đưa Apple Account hay chứng chỉ cá nhân vào GitHub.

### 9.1. Những việc AI phải tự làm

1. Kiểm tra Git remote, nhánh mặc định, quyền ghi mã và workflow, trạng thái GitHub Actions, quota và cấu hình dự án. Dùng kết nối GitHub đã có hoặc GitHub CLI đã xác thực. Chỉ thao tác trong repo riêng của dự án đã được cho phép. Nếu chưa có repo hoặc chưa được phép đưa mã lên GitHub, chuẩn bị hoàn chỉnh các file local, báo chính xác thao tác xác thực hoặc cấp quyền còn thiếu. Không tự chuyển repo thành public hay tắt bảo vệ nhánh.
2. Tạo và kiểm tra các file bên dưới. Khi có quyền, đưa thay đổi lên nhánh dự án bằng quy trình của repo. Không đẩy thẳng nhánh được bảo vệ. Nếu workflow mới chưa có trên nhánh mặc định, hoàn tất quy trình PR được phép hoặc dùng trigger push dành cho nhánh build đã cấu hình. Không chờ vô hạn một lần dispatch sẽ không chạy.
3. Kích hoạt build Core thật ngay khi có app tối thiểu ở T00, thử Full từ T03 và build cả hai variant cùng gói Scriptable, Notify khi hoàn thiện ở T10. Ghi rõ bản đầu là thử nghiệm. Theo dõi đúng run đến khi kết thúc. Đọc log, sửa nguyên nhân lỗi, kiểm tra lại, build lại trong hạn mức. Không lặp vô hạn hoặc kích hoạt hai run cho cùng một thay đổi.
4. Tải artifact của **đúng commit** về, kiểm tra từng IPA và gói đồng hành, trả đường dẫn local nếu có, URL của run riêng tư, tên artifact, SHA commit, SHA-256 của IPA và hướng dẫn ngắn cho hai máy. Nếu không có quyền chạy Actions, để trạng thái BLOCKED và cung cấp một lệnh Windows có thể chạy sau khi kết nối. Không coi việc tạo YAML là đã build.
5. Không tự đăng nhập Apple Account, xin OTP, thao tác xác nhận tin cậy, cài VPN, tự ký trên máy người dùng hoặc khẳng định đã cài lên hai iPhone. Người sở hữu từng máy thực hiện các bước đó. Ghi kết quả riêng cho A và B.

**File bắt buộc trong repo**

| Đường dẫn | Chức năng |
|---|---|
| .github/workflows/ios-ipa.yml | Chạy tự động khi đẩy tag ustwo-ios-* và hỗ trợ workflow_dispatch với lựa chọn core, full hoặc both. Mặc định both khi chạy cho bản bàn giao |
| scripts/ci/build-ipa.sh | Build Release cho iphoneos và đóng gói app đúng variant |
| scripts/ci/verify-ipa.sh | Kiểm tra cấu trúc, Mach-O, plist, extension, file nhạy cảm và checksum |
| scripts/Build-UsTwo.ps1 | Từ Windows kích hoạt, theo dõi, tải xuống, giải nén artifact và kiểm tra IPA |
| docs/WINDOWS-SIDESTORE.md | Hướng dẫn tiếng Việt từ lúc dùng Windows đến lúc nhắn tin qua hai iPhone, kèm cập nhật và xử lý lỗi |
| scripts/ci/build-companions.sh | Trên Linux, build và test PWA, script Scriptable, tạo artifact UsTwo-Companions và checksum |
| docs/WIDGETS-AND-NOTIFY.md | Cài WidgetKit hoặc Scriptable và bật Web Push trên từng iPhone từ Windows |
| docs/DEVICE-CHECKLIST.md | Kết quả riêng theo thiết bị, bản IPA, phiên bản iOS và lần ký |

### 9.2. Workflow GitHub Actions

- Chọn nhãn runner macOS chuẩn có Xcode và SDK hỗ trợ deployment target iOS 18, xác minh runner tại thời điểm thực hiện. Ghi phiên bản Xcode, SDK, Swift, tool tạo project, commit và variant vào job summary. Ghim phiên bản dependency và actions được hỗ trợ, ưu tiên commit SHA đã kiểm chứng. Không tự đoán SHA. Dùng quyền tối thiểu contents: read, không bật pull_request_target để chạy mã lạ, không ghi token ra log.
- Hạn chế chi phí bằng workflow_dispatch, tag có chủ đích và nếu cần một nhánh build riêng. Không chạy macOS cho mọi commit tài liệu. Đặt timeout, concurrency theo ref/variant, cache SwiftPM theo lockfile và Xcode. Repository private có hạn mức tính toán. Không tự mua thêm phút, nâng gói hoặc bật trả phí vượt hạn mức.
- Tách job test và đóng gói khi hữu ích. Chạy kiểm tra logic và test Simulator trên runtime có sẵn, ghi rõ test nào chưa chạy. Kiểm tra backend có thể chạy trên Linux. Không biến test lỗi thành PASS. Nếu Full lỗi, giữ artifact Core đã được xác minh và báo lỗi Full riêng. Không coi Full biên dịch thành công là bằng chứng SideStore ký được widget hoặc APNs hoạt động.
- Khi chọn both, đặt fail-fast: false hoặc tách job để lỗi một variant không làm mất kết quả khác. Job Linux chạy test backend Web Push với endpoint mô phỏng an toàn, kiểm tra manifest, scope, service worker, script dự phòng và quét khóa riêng. Artifact UsTwo-Companions chứa UsTwoPhoto.js, site tĩnh đã build, hướng dẫn và checksum, không chứa khóa bí mật, endpoint đăng ký cá nhân hay cấu hình quản trị. Đính kèm cùng commit và build ID với IPA. Xuất artifact không đồng nghĩa đã deploy PWA.
- Resolve dependency, sinh project nếu cần, liệt kê schemes, kiểm tra build settings. Dùng -workspace hoặc -project đúng với repo. Dùng shared scheme Core/Full, -configuration Release, -sdk iphoneos, -destination 'generic/platform=iOS', DerivedData riêng theo variant, CODE_SIGNING_ALLOWED=NO và CODE_SIGNING_REQUIRED=NO. Dùng xcodebuild build hoặc archive không ký. Không dựa vào -exportArchive cần signing profile cho đường unsigned.
- Tìm đúng .app trong TARGET_BUILD_DIR + FULL_PRODUCT_NAME của app chính hoặc Products/Applications của archive vừa build. Không lấy .app đầu tiên từ DerivedData. Sao chép nguyên bundle cùng framework, resource, executable và symlink cần thiết vào thư mục tạm sạch Payload/UsTwo.app. Nén từ thư mục cha của Payload bằng công cụ giữ quyền thực thi. Không bọc thêm thư mục và không đổi đuôi .app hoặc .xcarchive thành IPA.
- Mẫu lệnh phía runner bên dưới chỉ minh họa trường hợp Xcode project. Thay tên theo kết quả kiểm tra repo, tích hợp vào script có xử lý lỗi, không để biến chưa gán. Không yêu cầu chủ dự án chạy Bash này trên Windows.

```bash
set -euo pipefail
xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
# Xác định APP_PATH từ build settings đúng target. STAGE là thư mục tạm mới.
# IPA_PATH là đường dẫn tuyệt đối mới, nằm ngoài STAGE.
test -f "$APP_PATH/Info.plist"
mkdir -p "$STAGE/Payload"
ditto "$APP_PATH" "$STAGE/Payload/UsTwo.app"
(cd "$STAGE" && /usr/bin/zip -qry "$IPA_PATH" Payload)
unzip -t "$IPA_PATH"
```

- Sau khi giải nén kiểm chứng, yêu cầu đúng một ứng dụng ở Payload/UsTwo.app, Info.plist hợp lệ, bundle ID ổn định, CFBundleExecutable tồn tại và thực thi được, MinimumOSVersion phù hợp, nền tảng iPhoneOS. Dùng lipo và vtool/otool kiểm tra arm64 **và** platform iOS của app, framework nhúng, extension. Chỉ nhìn arm64 không phân biệt được Simulator. Kiểm tra rò rỉ file .env, khóa ký, pairing file, cấu hình quản trị, dữ liệu cá nhân. Không loại nhầm resource cần thiết.
- Kiểm tra riêng Full có widget .appex đúng trong PlugIns, extension point WidgetKit, định danh hợp lệ, phiên bản phù hợp và executable iOS. Kiểm tra cấu hình build không yêu cầu APNs hoặc App Groups ở đường miễn phí. Core không chứa .appex. Ghi tách biệt kết quả kiểm tra bundle trước ký với khả năng SideStore giữ extension sau ký.
- Tạo UsTwo-Core-unsigned.ipa hoặc UsTwo-Full-unsigned.ipa, SHA256SUMS.txt và build-info.json gồm phiên bản, số build tăng dần, variant, commit, SDK, deployment target, unsigned và kết quả kiểm tra. Tính SHA-256 của chính IPA trước upload. Dùng actions/upload-artifact, tên artifact có variant và run ID, báo lỗi nếu không có tệp, lưu mặc định 7 ngày hoặc ngắn hơn theo chính sách repo. Không upload cả workspace, DerivedData hoặc log chứa bí mật. Không phát hành GitHub Release công khai.
- Thời gian lưu artifact trên GitHub và hạn chữ ký do SideStore cấp là hai mốc độc lập. Artifact hết hạn không làm app đã ký ngừng chạy. Refresh ứng dụng không yêu cầu build lại nếu mã không đổi.

### 9.3. Phân biệt Core và Full

- **Core** ưu tiên cài ổn trên hai máy. Không nhúng .appex, không phụ thuộc App Groups, APNs, iCloud, shared Keychain access group hay entitlement không được cấp. Giữ đăng nhập, chat, camera, bản đồ, trạng thái, album, tương tác và tính năng còn lại dùng được với quyền thực tế. Dùng Keychain mặc định. Cung cấp màn hình ghép Scriptable và UsTwo Notify. Hỗ trợ widget ảnh ngoài app qua Scriptable dù Core không chứa extension. Đồng bộ Realtime khi app hoạt động và tải bù khi mở lại. Không dùng thông báo cục bộ để giả lập push từ người kia.
- **Full** nhúng WidgetKit với đường lấy ảnh trực tiếp đã mô tả ở mục 5.5. Không yêu cầu paid capability. Giữ riêng cấu hình tùy chọn cho APNs native hoặc App Groups nếu sau này được cấp. Khi SideStore hỏi loại bỏ extension, hướng dẫn giữ extension để thử WidgetKit. Nếu đã bỏ, đánh dấu WidgetKit không khả dụng trên bản đó và chuyển sang Scriptable. Thử ký, cài, hiển thị ảnh và chạm mở app độc lập. Web Push hoạt động độc lập với Ad Hoc.
- Không dùng thủ thuật giữ nền liên tục. Đo thực tế GPS khi khóa màn hình, thiếu quyền, hết pin, mất mạng và người dùng đóng hẳn ứng dụng. Không hứa GPS hoặc tin nhắn luôn cập nhật ở nền.
- Bundle ID nguồn ổn định qua các lần cập nhật cùng variant. Không gắn SHA hoặc số build vào ID. Nếu tách ID Core và Full, mô tả đây là hai lượt cài khác nhau và có thể chiếm thêm hạn mức. Không đặt điều kiện đăng nhập UsTwo dựa trên Team ID, Apple Account hay App Group chung giữa hai máy.

### 9.4. Một lệnh build trên Windows

Tạo script thực thi được với giao diện sau, tự phát hiện remote khi không truyền -Repo và dùng nhánh mặc định khi không truyền -Ref. Kiểm tra PowerShell, gh auth status, quyền Actions và tình trạng workflow. Không yêu cầu PAT nằm trong repo. Nếu chưa đăng nhập, hướng dẫn đăng nhập GitHub CLI qua trình duyệt.

```powershell
./scripts/Build-UsTwo.ps1 -Variant both
```

- Khi có quyền, AI tự chạy lệnh tương đương. Dùng gh workflow run hoặc API để dispatch với request ID duy nhất đưa vào run-name. Dùng ID trả về nếu có hoặc truy vấn đúng workflow, ref, SHA và request ID. Không lấy run mới nhất tùy ý. Đợi có giới hạn, dùng gh run watch với mã thoát, gh run view khi lỗi và gh run download với run ID chính xác.
- Với both, lấy từng artifact Full, Core và Companions vào thư mục con riêng, xác minh từng manifest, giữ phần đã đạt ngay cả khi job khác lỗi và báo riêng phần thiếu. Tải đúng artifact về dist/<run-id>/, giải nén lớp ZIP ngoài nếu tải từ web. Giữ nguyên đuôi .ipa. Dùng Get-FileHash -Algorithm SHA256 đối chiếu đúng tên file và SHA trong manifest trước khi in đường dẫn tuyệt đối và link run. Không dùng checksum của ZIP bên ngoài thay cho IPA. Khi lỗi, trả mã khác 0, nêu bước lỗi và phương án sửa.
- Thêm cách dùng giao diện GitHub nếu chưa có CLI. Vào Actions → workflow iOS → Run workflow → both → chọn run → Artifacts. Tài khoản tải artifact repo riêng cần có quyền đọc. Chủ repo có thể tải một lần rồi chuyển riêng tệp .ipa cho cả hai máy. Người thứ hai không cần quyền đọc mã nguồn, mật khẩu GitHub hay Apple Account của người thứ nhất.

### 9.5. Cấu hình online cho hai thiết bị

Dùng cùng một Supabase project truy cập được qua HTTPS trên Wi-Fi và mạng di động. Cả hai dùng IPA cùng phiên bản giao thức, có thể dùng Full hoặc Core độc lập, đăng nhập hai tài khoản UsTwo khác nhau. Không hardcode localhost, địa chỉ mạng riêng của máy Windows hoặc URL tạm của CI vào bản dùng thực. Chỉ nhúng endpoint và publishable key dành cho client, cấu hình RLS và Storage trước khi dùng dữ liệu thật. Không bao giờ đưa service role, thông tin đăng nhập A/B, khóa APNs, chứng chỉ Apple hoặc pairing file vào IPA hay artifact.

Khi chưa có backend, vẫn cho tạo gói thử cài có màn hình báo rõ thiếu cấu hình. Không bật mock cho bản dùng thật. Chặn nhãn “sẵn sàng dùng online” cho đến khi có cấu hình hợp lệ, migration và kiểm thử hai tài khoản. Không tự thay đổi production. Ghi rõ thay cấu hình có cần build lại hay không.

### 9.6. Hướng dẫn chủ máy cài riêng cho A và B

Viết tài liệu cho người chỉ dùng Windows. Đối chiếu tài liệu SideStore chính thức khi thực hiện. Ghi hai cột A/B trong checklist, không suy ra B thành công chỉ vì A thành công.

1. Kiểm tra phiên bản iOS từng máy phù hợp deployment target, mã khóa, Wi-Fi, dung lượng và hạn mức app. Nếu đã có SideStore hoạt động, bỏ qua bước thiết lập ban đầu. Có thể dùng chung một PC Windows, cắm lần lượt từng iPhone.
2. Theo hướng dẫn SideStore hiện hành, chuẩn bị iTunes hoặc driver Apple phù hợp và iloader trên Windows, LocalDevVPN trên từng iPhone. Kết nối USB, xác nhận tin cậy, chọn đúng máy và cài SideStore Stable. Mỗi người tự đăng nhập Apple Account riêng trên thiết bị và công cụ tin cậy theo tài liệu. Không trao đổi mật khẩu, OTP hoặc tệp ghép nối.
3. Trên iOS 18, hoàn thành bước tin cậy nhà phát triển, khởi động lại và bật Developer Mode theo yêu cầu của hệ thống. Kết nối Wi-Fi, bật LocalDevVPN, mở SideStore bằng cùng Apple Account đã dùng trong iloader cho chính máy đó. Refresh SideStore lần đầu trong My Apps. Nếu pairing hỏng, làm theo hướng dẫn chính thức cho đúng máy.
4. Lưu bản Full đã kiểm tra vào ứng dụng Tệp để thử WidgetKit. Nếu không tương thích thì chọn Core và Scriptable. Không cần cài cả hai IPA trên một máy. Vào SideStore → My Apps → dấu + → chọn IPA. Đợi SideStore ký và cài. Không chọn file ZIP của GitHub. Không cần biên dịch lại riêng cho B khi hai máy đáp ứng cùng yêu cầu iOS.
5. Mở UsTwo, đăng nhập A/B riêng và xác nhận liên kết. Thử A gửi ảnh, B trả lời, đổi chiều và thử chuyển Wi-Fi sang mạng di động. Thêm WidgetKit nếu extension được giữ. Nếu không, cài Scriptable theo mục 5.5.3. Dù dùng loại widget nào, mở URL Notify trong Safari, thêm vào Màn hình chính và bật Web Push theo mục 5.5.4. Thử gửi khi IPA bên nhận đã đóng. Kiểm tra việc dừng chia sẻ vị trí.
6. Với Apple Account miễn phí, kiểm tra hạn 7 ngày trên từng máy. Bật tự refresh theo hỗ trợ thực tế, kiểm tra trước hạn và dùng My Apps để refresh cả SideStore lẫn UsTwo với Wi-Fi và LocalDevVPN nếu cần. Không cam kết tự gia hạn luôn thành công. Theo dõi giới hạn 3 app gồm SideStore và 10 App ID mỗi 7 ngày. Extension có thể cần thêm App ID.
7. Khi có bản mới, lưu IPA mới và thử cài đè bằng cùng Apple Account và bundle ID ổn định. Kiểm tra đồng bộ, đăng nhập, dữ liệu local và quyền sau cập nhật. Không xóa bản cũ trước khi xác nhận dữ liệu đã đồng bộ. Tài liệu cần có cách xử lý khi ký hết hạn, pairing lỗi, thiếu App ID, không tải được artifact hoặc extension không tương thích.

### 9.7. Tiêu chí kiểm chứng riêng cho bản cài

| Mã | Phải ghi nhận |
|---|---|
| CI01 | Workflow có run ID, SHA commit đúng, build Release cho iPhone thật. Không có chứng chỉ cá nhân trong CI |
| CI02 | Artifact tải được, IPA vượt kiểm tra cấu trúc, platform iOS và SHA-256. Core không chứa extension, Full chứa WidgetKit, gói Companions không có bí mật |
| CI03 | Script Windows lấy đúng run trong cả trường hợp có hai build chạy gần nhau. Lỗi build hoặc checksum sai được báo thất bại |
| CI04 | A và B ký lại tệp IPA tương ứng trên từng máy, mở được app và đăng nhập riêng. Ghi kết quả độc lập |
| CI05 | Hai máy ở hai mạng khác nhau vẫn gửi nhận được ảnh và chat qua backend thật. Thử nối lại khi một máy mất mạng |
| CI06 | Refresh và cập nhật bản mới trên mỗi máy. Kiểm tra phiên, dữ liệu, quyền vị trí, thời gian chạy nền, WidgetKit, Scriptable và Web Push theo từng đường cài |

Báo cáo riêng các trạng thái BUILD, PACKAGE, DOWNLOAD, SIGN A/B, INSTALL A/B, ONLINE A↔B, REFRESH A/B và WIDGETKIT / SCRIPTABLE / WEB PUSH trên từng máy. Chỉ đánh dấu PASS khi có bằng chứng. Nếu chỉ mới tạo workflow, không cung cấp link tải giả hoặc ghi cài đặt thành công.

## 10. Trình tự thực hiện và duy trì tiến độ

Bắt đầu bằng kiểm tra repository rồi ghi STATUS.md ngắn. Tiếp theo thực hiện liên tục các mốc sau. Mỗi mốc có mã nguồn chạy được, migration khi cần, test, lệnh tái hiện và ghi nhận kết quả.

| Mã | Công việc | Bằng chứng cần có |
|---|---|---|
| T00 | Kiểm kê môi trường, khởi tạo, cấu hình ký và thử quyền | Workflow GitHub Actions Core/Full và Linux cho Companions, run thử, kiểm tra IPA và checklist hai máy theo mục 9 |
| T01 | Backend local, xác thực, ghép đôi, thiết bị, quyền | Dựng từ sạch, A/B xác nhận, phiên cũ và người lạ bị từ chối |
| T02 | Khung năm tab, hồ sơ, camera → album → chat | Một lần gửi tạo một media, B trả lời đúng ảnh |
| T03 | WidgetKit, Scriptable, Notify, Web Push, deep link và đồng bộ | Thực thi đủ mục 5.5 và các ca HY01–HY12. Kiểm tra liên kết phụ không thay phiên chính |
| T04 | GPS, pin, trạng thái, bản đồ | Test quyền, chuyển chế độ, hết hạn, dừng ngoại tuyến |
| T05 | Hoàn thiện chat, media và P0 | Báo cáo test P0, lỗi và giới hạn trên thiết bị |
| T06 | Tương tác V1.1 | Test hai người, gom sự kiện, kết nối lại |
| T07 | Nhật ký, kỷ niệm và thư V1.2 | Test thư chưa mở, hủy, đến hạn, thu hồi |
| T08 | Ảnh đôi, địa điểm, lịch, widget, tổng kết V1.3 | Luồng đồng bộ hai tài khoản và báo cáo quyền |
| T09 | Phòng, thú, cây, trò chơi V2.0 | Lưu qua lần mở lại, đồng bộ, chống nhân đôi xu và lộ đáp án |
| T10 | Rà soát, kiểm thử hồi quy và bàn giao | IPA Full, Core và gói Companions từ đúng commit, checksum, link run, kết quả CI01–CI06 và HY01–HY12, hướng dẫn Windows và phần còn chờ |

Mỗi chức năng trong mục 5–7 cần một dòng trong docs/TRACEABILITY.md gồm ID, yêu cầu, màn hình, mã nguồn, backend, test ID và kết quả. Không bỏ sót chức năng nhỏ khi hoàn thành mốc lớn. Đánh dấu riêng trạng thái triển khai và trạng thái kiểm chứng.

**Mẫu STATUS.md tối thiểu**

```markdown
# UsTwo
- Mốc đang làm
- Những gì đã chạy thật và bằng chứng
- Các quyết định kỹ thuật mới
- Test thất bại, nguyên nhân, cách tái hiện
- Phần chờ thiết bị hoặc thông tin cấu hình
- File đang thay đổi và tác vụ tiếp theo có thể làm ngay
```

## 11. Kiểm thử và điều kiện nghiệm thu

Viết test tự động cho logic, quyền DB, Storage, worker, đồng bộ và các hành trình UI ổn định. Có fixture A/B riêng, phiên thiết bị cũ, người C ngoài cặp chỉ dùng ở môi trường test và client chưa đăng nhập. Chạy kiểm tra quyền với vai trò người dùng thật trong bộ test, không dùng khóa quản trị để chứng minh RLS. Dùng clock có thể điều khiển cho test thời gian. Bổ sung test cho từng lỗi sửa được.

| ID | Kịch bản | Điều kiện đạt |
|---|---|---|
| AC01 | A xác nhận, B chưa xác nhận. C hoặc anonymous thử đọc | Không có dữ liệu chung hay tệp bị lộ |
| AC02 | B truy cập ghi chú và trường riêng của A qua từng đường đọc | Không lấy được qua REST, RPC, Realtime, Storage hoặc tìm kiếm |
| AC03 | Đổi iPhone, giữ JWT và socket cũ | Phiên cũ không lấy dữ liệu mới, không ghi và không nhận push mới |
| AC04 | Cả hai từ chối GPS, một máy tắt mic hoặc camera | Chat văn bản hoạt động, có cách mở Settings khi cần |
| AC05 | A chụp, B mở widget rồi trả lời | Đúng ảnh, đúng tin nhắn, không tạo album trùng |
| AC06 | Ảnh chỉ gửi chat, B bật widget | Không có ảnh hay thumbnail đó trong snapshot |
| AC07 | Upload lỗi, mất phản hồi sau commit, reconnect nhiều lần | Chỉ còn một tin, thứ tự ổn định, dọn được tệp dở |
| AC08 | Ảnh bị thu hồi, mở deep link cũ sau Face ID | Không hiện lại nội dung, không crash |
| AC09 | A bật trực tiếp từ riêng tư, B thử kéo dài | B không đổi được. Đúng hạn tự về riêng tư dù A đóng ứng dụng |
| AC10 | Dừng chia sẻ khi mất mạng, gói cũ tới sau | Không có tọa độ gửi bù sau thu hồi, thời hạn xem hoạt động |
| AC11 | GPS cũ, pin hết hạn, vị trí gần đúng | Không báo đang di chuyển, khoảng cách giả hoặc sự kiện đến nơi sai |
| AC12 | Thư tương lai bị truy cập sớm, đồng hồ máy chỉnh trước | Server chặn cả nội dung và file. Job lặp không tạo bản giao thứ hai |
| AC13 | Ngắt cặp khi có thư và push đang chờ | Không giao dữ liệu mới cho người kia, khóa quyền dùng lại |
| AC14 | Hai lần bấm Nhớ liên tiếp và reconnect | Đếm đúng, không phát dồn thông báo |
| AC15 | Ảnh đôi hết hạn, bảng vẽ nối lại | Không ghép nhầm phiên, không trùng nét |
| AC16 | Đổi múi giờ, giao ngày, năm nhuận | Số ngày, lịch, sự kiện và tổng kết đúng quy tắc |
| AC17 | A trả lời trước hoặc chọn kéo búa bao trước | B không đọc được lựa chọn kín trước khi đủ điều kiện |
| AC18 | Hai máy mua đồ cùng lúc và gửi lại cùng lệnh | Không âm xu, không nhân đôi thưởng hoặc đồ |
| AC19 | Chế độ tối, chữ lớn, iPhone XS, bàn phím tiếng Việt | Không che nút gửi, không cắt thông tin chính, điều hướng được |
| AC20 | Cài mới, ký lại, khởi động lại và đăng nhập sau thay máy | Khôi phục nội dung đã đồng bộ, không lẫn dữ liệu của hai người |

### 11.1. Nghiệm thu riêng cho ba thành phần miễn phí

Mỗi ca ghi môi trường, bước thực hiện, kỳ vọng và kết quả quan sát. Chạy test tự động với dữ liệu giả được kiểm soát, sau đó thử các bước tích hợp thật trên A và B. Trạng thái máy thật tách riêng khỏi mock hoặc Simulator.

| ID | Tình huống | Điều kiện đạt |
|---|---|---|
| HY01 | Full được ký lại qua SideStore và giữ extension | Thêm được widget nhỏ/vừa, hiện ảnh hợp lệ khi không có App Groups và APNs native |
| HY02 | Máy A dùng Full với WidgetKit, B dùng Core với Scriptable | Gửi hai chiều qua cùng backend. Ghi thời gian làm mới thực tế và mở đúng ảnh khi chạm |
| HY03 | Cài Scriptable dự phòng, hủy quyền rồi kết nối lại | Hoạt động độc lập, không cần sửa script để gắn token, quyền cũ không còn đọc được |
| HY04 | Mã ghép hết hạn, bị dùng lại hoặc dùng sai mục đích | Bị từ chối. Mã Notify không thể dùng để đọc ảnh. Phiên IPA chính không bị thay thế |
| HY05 | Ảnh chỉ chat, ảnh xem một lần hoặc bị thu hồi, yêu cầu thumbnail cũ | Không lộ ảnh qua API, cache mới hay trả 304 sai. Đo độ trễ xóa ảnh hiển thị cũ của hệ điều hành |
| HY06 | Widget mất mạng, backend chậm, trả 204/401/429 | Hiển thị phù hợp, không lặp tải dồn dập hoặc giữ ảnh quá hạn trong cache do ứng dụng quản lý |
| HY07 | Safari thường, PWA từ Màn hình chính, từ chối rồi cấp lại quyền | Có hướng dẫn đúng, một đăng ký hợp lệ trên mỗi máy, không khóa sử dụng IPA |
| HY08 | A gửi tin rồi ảnh khi B đã đóng IPA và PWA không mở, màn hình khóa | Kiểm tra thông báo hiện dưới tên UsTwo Notify, không lộ nội dung. Đổi chiều và thử Wi-Fi/di động. Ghi quyền, Focus, thời gian và kết quả thật |
| HY09 | B chạm thông báo, IPA đang khóa hoặc không khả dụng | Trang trung gian cho mở đúng nội dung sau xác thực, có phương án dự phòng khi IPA hết hạn. Push không tự đánh dấu đã xem |
| HY10 | Phát lại cùng event, ảnh đồng thời tạo tin chat, bật nhiều kênh | Một sự kiện logic, chỉ chọn một kênh gửi. Không gửi song song APNs và Web Push cho cùng sự kiện |
| HY11 | Giả lập endpoint hết hạn, giới hạn tốc độ và lỗi server | Hủy endpoint 404/410, backoff 429/5xx, không ghi khóa vào log. Tách đã gửi với đã nhận |
| HY12 | Đổi iPhone, tắt thông báo, đăng xuất hoặc ngắt cặp khi có việc chờ | Kiểm tra đúng phạm vi thu hồi. Không gửi mới tới endpoint cũ, không giao việc cũ cho máy mới, xóa quyền widget bị thu hồi |

Các tình huống trên là mức tối thiểu. Bổ sung kiểm tra ranh giới 15/30/60 phút, trạng thái quá hạn, retry đồng thời, upload sai loại, xóa media nhiều tham chiếu, session hết hạn, mất quyền thông báo và lỗi migration. Khi thiếu thiết bị, lưu kịch bản thử thủ công với bước làm và kết quả mong đợi, để trạng thái NOT RUN. Mọi kết quả PASS phải gắn lệnh hoặc biên bản quan sát thật. Trạng thái FAIL, BLOCKED và NOT RUN phải tách biệt.

## 12. Bàn giao và lệnh bắt đầu

Repository cuối cùng phải chứa đầy đủ app, WidgetKit, UsTwoPhoto.js, UsTwo Notify, bộ gửi Web Push, project có thể sinh lại, backend, cấu hình mẫu, migration, công cụ tạo hai tài khoản, test, tài sản gốc và tài liệu tiếng Việt. Không để nút bấm vô tác dụng, TODO thay cho nghiệp vụ, endpoint giả hoặc dữ liệu demo bật trong bản Release.

- README.md trình bày lộ trình ngắn nhất từ clone sạch đến gửi được bức ảnh đầu tiên trên hai máy. Ghi đúng lệnh đã tạo, thư mục chạy, biến môi trường và cách kiểm tra kết quả.
- docs/SETUP.md và docs/WINDOWS-SIDESTORE.md hướng dẫn backend local và riêng tư, thiết lập Apple, ký lại, cài Core/Full, cập nhật app, thay máy và khắc phục lỗi thường gặp.
- docs/WIDGETS-AND-NOTIFY.md gồm hai phần. Phần cho người triển khai có lệnh build, cấu hình VAPID, triển khai HTTPS trong hạn mức miễn phí, kiểm tra và thu hồi. Phần cho từng người dùng chỉ gồm chọn loại widget, bật thông báo, thử tin nhắn và xử lý lỗi. Tách rõ URL triển khai thật với URL mẫu.
- docs/ARCHITECTURE.md, docs/DATA.md, docs/API.md, docs/PRIVACY.md, docs/DECISIONS.md giải thích cấu trúc, giới hạn chữ ký và chạy nền, vòng đời GPS, quyền, backup, xóa dữ liệu, dung lượng và chi phí có thể phát sinh.
- docs/TRACEABILITY.md, docs/TESTING.md, docs/DEVICE-CHECKLIST.md và STATUS.md phản ánh trung thực phần đã làm, lệnh chạy, lỗi và những bước cần máy thật. Giao IPA Full và Core chưa ký, gói Companions, tình trạng triển khai HTTPS, đường dẫn thực, link run, checksum, số build, điều kiện còn thiếu cho từng thiết bị. Nếu không tạo được IPA, báo lỗi cụ thể và trạng thái CI.
- Báo cáo cuối bằng tiếng Việt, ngắn gọn, gồm tính năng chạy được theo phiên bản, lệnh chạy đầu tiên, số test đã chạy và kết quả, giới hạn và việc còn thiếu. Không chỉ dẫn chủ dự án tự viết tiếp phần code mà bạn có thể hoàn thành.

**Tài liệu chính thức để kiểm tra khi chọn SDK và cấu hình**

- GitHub • [Runner macOS và hạn mức](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) · [Kích hoạt workflow](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow) · [Tải artifact](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)
- SideStore • [Chuẩn bị trên Windows và iPhone](https://docs.sidestore.io/docs/installation/prerequisites) · [Cài đặt](https://docs.sidestore.io/docs/installation/install.html) · [Gia hạn và giới hạn](https://docs.sidestore.io/docs/faq)
- Apple • [Tài khoản và ký miễn phí](https://developer.apple.com/help/account/basics/about-your-developer-account/) · [Quyền theo loại tài khoản](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) · [Ad Hoc](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile/)
- Apple • [App Groups](https://developer.apple.com/documentation/xcode/configuring-app-groups) · [WidgetKit](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date) · [APNs](https://developer.apple.com/documentation/usernotifications/registering-your-app-with-apns) · [Core Location](https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background)
- Apple và WebKit • [Widget tải ảnh qua mạng](https://developer.apple.com/documentation/widgetkit/making-network-requests-in-a-widget-extension) · [Web Push trên iOS](https://webkit.org/blog/13878/web-push-for-web-apps-on-ios-and-ipados/) · [Gửi Web Push](https://developer.apple.com/documentation/usernotifications/sending-web-push-notifications-in-web-apps-and-browsers)
- Scriptable • [ListWidget](https://scriptable.app/docs/reference/listwidget/) · [Request](https://scriptable.app/docs/reference/request/) · [Keychain](https://scriptable.app/docs/reference/keychain/)
- MDN • [Push API](https://developer.mozilla.org/en-US/docs/Web/API/Push_API) · [PushManager.subscribe](https://developer.mozilla.org/en-US/docs/Web/API/PushManager/subscribe)
- Supabase • [User sessions](https://supabase.com/docs/guides/auth/sessions) · [RLS](https://supabase.com/docs/guides/database/postgres/row-level-security) · [Storage](https://supabase.com/docs/guides/storage/buckets/fundamentals)

**Bắt đầu thực hiện ngay.** Đọc repo, kiểm tra môi trường, lập STATUS.md, triển khai T00 và chuyển tiếp liên tục đến T10. Không dừng tại việc tạo YAML. Khi repo, quyền và hạn mức cho phép, tự kích hoạt Actions, theo dõi, sửa lỗi, tải và xác minh cả hai IPA và gói Companions theo mục 9. Không bỏ qua Scriptable khi WidgetKit đã chạy, không bỏ Web Push khi có APNs native. Khi tiếp tục phiên sau, đọc STATUS.md và bảng đối chiếu, kiểm tra mã nguồn thật, làm tiếp phần còn thiếu, chạy lại kiểm thử liên quan. Chỉ báo hoàn tất những gì có bằng chứng.
