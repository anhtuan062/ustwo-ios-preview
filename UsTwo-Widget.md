# UsTwo · Nhóm 08 · Prompt tổng triển khai WidgetKit và Scriptable

Bạn là kỹ sư iOS phụ trách SwiftUI, WidgetKit, App Intents, Scriptable JavaScript và Supabase. Hãy trực tiếp sửa repository UsTwo đang mở, tích hợp dữ liệu thật, viết kiểm thử hồi quy, chạy mọi bước khả dụng và báo cáo bằng tiếng Việt. Không dừng ở phân tích, bản kế hoạch, mock hay Preview. Đọc toàn bộ tài liệu, tự chia lượt thực hiện và tiếp tục đến khi hoàn thành. Không cần tôi giao lại từng phần.

## 1. Phạm vi và tài liệu

- Xem Widget-01-Photo-Video.png. Hàng trên là ảnh, hàng dưới là poster video. Cột trái Small, cột phải Medium. Xem Widget-02-Empty-Pairing.png. Hàng trên là chưa có ảnh nhưng còn thông tin được phép, hàng dưới là tạo mã và duyệt mã. Đây là các tình huống của cùng một Widget. Cả hai kích thước đều phải xử lý tất cả các tình huống.
- Bản Full giữ extension UsTwoWidgets với kind UsTwoMomentWidget, AppIntentConfiguration, .systemSmall và .systemMedium. Bản Core không ép nhúng extension. Scriptable là lựa chọn riêng cho cả Core và Full, chạy được độc lập sau khi cấp quyền. Mỗi iPhone đăng nhập tài khoản của chính mình, mỗi loại Widget có quyền riêng. Không tạo Large, Lock Screen, Live Activity, thêm entitlement trả phí, phụ thuộc bắt buộc vào App Groups, APNs, iCloud hoặc chia sẻ Keychain giữa ứng dụng và extension.
- Giữ iPhone XS, Windows, GitHub Actions, SideStore, Simulator, Appetize và Preview Mode. Không tự thay bundle ID, team, signing hay deployment target. Kiểm tra tài liệu SDK tương ứng và bản Scriptable thực trước khi dùng API. Không hứa cập nhật tức thì, phát video tại Widget, tự mở ứng dụng khi chạy nền hoặc ký được trên mọi tài khoản.
- Chỉ giao diện sáng theo mockup. Không thêm trạng thái cá nhân, online, đang ngủ, tự suy đoán di chuyển, tương tác nhanh, Phòng chung, Thú cưng, Cây tình yêu hoặc chụp đáp C18. Giữ nguyên quyền và logic chia sẻ vị trí của Bản đồ. Tùy chọn ẩn thông tin trên Widget chỉ tác động Widget. Không đưa ảnh Chat, thư, ghi chú riêng hoặc ảnh một lần lên Widget.
- Không chèn nguyên ảnh mẫu, nền lá cây, khung máy hay chữ “UsTwo” ở dưới từng Widget vào nội dung. Phần đó do màn hình chính hiển thị. Không hardcode tên, khoảng cách, số ngày, mã minh họa, địa chỉ máy chủ hoặc ảnh cá nhân trong production.
- Đọc hướng dẫn repo, git status, diff, cấu hình build và hợp đồng server trước khi sửa. Bảo toàn công việc người dùng, không tự phát hành, push, thay cấu hình Supabase production hay xóa dữ liệu. Khi cấu trúc khác bản tham chiếu, tìm symbol tương đương, xác nhận lỗi còn tồn tại rồi sửa tại nguồn. Nếu đã sửa, giữ và viết test.

## 2. Bản đồ mã nguồn cần đối chiếu

| Khu vực | Đầu mối |
|---|---|
| Native | ios/UsTwoWidgets/UsTwoWidgetsBundle.swift gồm ExtensionKeychain, UsTwoWidgetConfigIntent, RefreshUsTwoWidgetIntent, StartWidgetPairingIntent, WidgetHTTPSClient, WidgetLatestResponse, WidgetFetchOutcome, UsTwoWidgetEntry, UsTwoAppIntentProvider, MomentPhotoWidget, UnifiedUsTwoWidgetView |
| Tích hợp app | ios/Shared/DeepLink.swift, WidgetSnapshot.swift, ios/UsTwo/App/AppEnvironment.swift, Features/Us/Profile/WidgetAndNotifySettingsView.swift, BackendGateway, SupabaseBackendGateway, xử lý cold start và khóa app |
| Build | ios/project.yml, Info.plist và entitlements từng target, cấu hình server, workflows Core/Full/Preview. Kiểm tra resource membership của extension |
| Scriptable | scriptable/UsTwoPhoto.js, docs/WIDGETS-AND-NOTIFY.md. Có bản tham chiếu cũ dùng ListWidget và Keychain. Nếu nhánh hiện tại thiếu script, tạo tệp hoàn chỉnh tại đường dẫn này. Không để lại hai script cạnh tranh |
| Backend | supabase/functions/widget-api/index.ts, _shared, cấu hình Edge, migrations về sharing_settings, media, moments, location_grants, latest_locations, companion_pairings, widget_grants, moment_views và mọi bản vá sau đó |

Tách DTO, ánh xạ trạng thái, logic thời gian, client và view nếu tệp quá lớn. Giữ phần dùng chung giữa app và extension độc lập với UIApplication. Không đưa SDK hoặc dịch vụ nặng của app vào extension chỉ để lấy một tên hay ảnh. Chia sẻ cùng bộ fixture JSON đã loại dữ liệu riêng giữa Swift, JavaScript và Edge.

## 3. Quy chuẩn UI và dữ liệu

Nền kem #FFFCFA, đỏ rượu #800F2F, chữ #261B19, phụ #746762, bề mặt phụ #F4EEEB. Dùng serif hệ thống hỗ trợ dấu cho tên và bộ đếm, sans hệ thống cho phần còn lại. Scriptable dùng font gần nhất có thật, fallback sạch khi không có serif. Ưu tiên đúng thứ bậc hơn việc ép một font. Không dùng thẻ lồng nhau, viền dày, emoji trang trí, glow hay bóng tự vẽ ngoài khung. Giữ mép và bo góc hệ thống. Kiểm tra khi hệ thống đổi màu, tăng tương phản hoặc che nội dung riêng tư. Không dùng thanh trạng thái giả.

Dùng kích thước thực do hệ thống cấp, không hardcode theo pixel mockup. Đặt padding một lần khi contentMarginsDisabled. Kiểm tra clip, chữ dài, emoji, tiếng Việt, kích thước chữ lớn, hình dọc/ngang, ảnh sáng/tối. Nút làm mới có nhãn “Làm mới Widget”, vùng bấm rộng tối đa có thể, mục tiêu 44 pt, không che tên và không đè link lân cận. VoiceOver đọc đúng nội dung được phép, không đọc trường bị ẩn.

### W04 · Small có nội dung

- Ảnh mới nhất đủ quyền của người kia phủ toàn bộ ô, scaledToFill, căn hợp lý theo vùng an toàn. Dải tối trong suốt từ khoảng giữa xuống đáy, đủ tương phản với ảnh trắng. Không thêm khung trắng.
- Trên phải là arrow.clockwise màu trắng trong vòng tối mờ khoảng 26–30 pt cho WidgetKit. Trên trái chỉ có nhãn play.fill và “Video” khi media_kind là video. Luôn dùng poster tĩnh, tuyệt đối không tải MP4 hay dựng AVPlayer trong Widget.
- Dưới trái lề 10–12 pt. Tên người gửi serif semibold 16–19 pt, một dòng. Chú thích 12–14 pt tối đa hai dòng, ưu tiên một dòng nếu hẹp. Không có chú thích thì thu gọn. Tách tiền tố định dạng caption bằng logic thật. Không hiển thị JSON hay placeholder rỗng.
- Không nhồi địa điểm, khoảng cách, số ngày và tên vào cùng một ảnh nhỏ. Thông tin bổ sung ưu tiên ở Medium. Nếu cần giữ lựa chọn hiển thị cũ, đặt trong cấu hình gọn.
- Chạm nền mở đúng moment_id. Khi mở video, phát trong trình xem Khoảnh khắc sau khi xác thực. Không chuyển qua Chat.

### W06 · Medium có nội dung

- HStack nền kem, padding 9–12 pt. Khối trái khoảng 52–54%, ảnh phải còn lại gần vuông bo 15–19 pt, lề giữa 8–12 pt. Kích thước ảnh theo chiều cao thực, co khi thiếu chỗ. Không thêm đường dọc.
- Hàng đầu trái tên 19–23 pt serif đỏ, một dòng, nút refresh riêng sát bên phải cột chữ. Hàng giữa icon ghim đỏ và tên địa điểm 13–15 pt. Dòng dưới căn thẳng tên địa điểm, “Cách bạn 2,4 km” màu phụ 12–13 pt. Khi vị trí còn hợp lệ nhưng cũ, ưu tiên thời gian cập nhật thay khoảng cách. Thiếu dữ liệu thì thu gọn khoảng trống.
- Dưới trái heart.fill nhỏ và nhãn đếm thật 14–17 pt serif semibold. Dùng love_days_count, day_counter_label và cùng quy ước múi giờ với Hôm nay. Không cộng thêm 1 tùy tiện. Không gắn cứng “ngày yêu”. Thiếu ngày bắt đầu dùng tên chung nếu được phép, nếu không thì bỏ.
- Khối phải ảnh hoặc poster có caption trắng 11–13 pt, tối đa hai dòng và lớp tối chỉ ở đáy khi cần. Nhãn Video trên trái. Không lặp tên người gửi trong ảnh. Không để caption che phần lớn ảnh.
- Ảnh mở đúng khoảnh khắc. Khối địa điểm mở Bản đồ nếu được phép. Dùng Link riêng ở Medium nếu SDK hỗ trợ, tách Button khỏi Link. Không đặt hai widgetURL xung đột. Nếu không hỗ trợ nhiều vùng, ưu tiên mở đúng ảnh và ghi giới hạn.

### Cải tiến bổ sung so với hai ảnh

1. Badge “+3” nghĩa là còn ba khoảnh khắc khác chưa xem ngoài mục đang hiển thị. Tính từ tập đủ quyền cùng viewer, couple, pair_version, cùng quy tắc truy vấn với latest, trừ đúng ID hiện tại nếu nó thuộc tập chưa xem. Không tính ảnh Chat, ẩn, đã gỡ, hẹn giờ, chưa đến hạn hoặc một lần. Ẩn khi 0, thiếu dữ liệu hoặc không được phép. Trên 99 dùng “99+”. Đặt ở góc trên trái ảnh thường hoặc cạnh Video nếu đủ chỗ, ưu tiên nhãn Video và nút refresh nếu chật. Không lấy số chưa đọc Chat. Chỉ trả tổng, không trả danh sách đã xem. Widget hiển thị, tải và refresh không gọi mark_moment_seen. Chỉ ghi đã xem trong app theo tiêu chí hiện tại. Giữ luồng cuộn xem các mục cũ trong Khoảnh khắc.
2. Tên địa điểm ưu tiên nhãn đã nhận diện và được phép chia sẻ như “Ở nhà”, “Trường học”, “Công ty”. Dùng cùng nguồn với M04–M07. Không suy ra tên nhà chỉ từ tốc độ, không dùng tên địa điểm của nhầm người. Không hiện tọa độ thô. Phân biệt vị trí hiện tại của người ấy với nơi chụp ảnh.
3. Tính độ mới từ thời điểm đo thực, thời hạn cấp quyền, expires_at, độ chính xác và quy tắc hiện có. Chỉ tính khoảng cách nếu cả hai điểm còn hiệu lực và đủ mới. Đề xuất dùng thời điểm tuyệt đối “Cập nhật 17:42” khi số phút không thể cập nhật đáng tin. Khi hết hạn bỏ nhãn vị trí, thời gian và khoảng cách, không giữ “Ở nhà” từ cache. Phân biệt “Chưa cập nhật vị trí” với trường bị người dùng chủ động ẩn. Trường ẩn không có dòng giải thích làm lộ dữ liệu.
4. Cài đặt N01 cho phép ẩn chú thích, vị trí và khoảng cách. Ghi rõ phạm vi “Chỉ trên Widget”. Ẩn vị trí thì không lộ khoảng cách hay liên kết vị trí. Cho ẩn khoảng cách riêng khi vẫn hiện tên nơi. Đọc đúng allow_widget_photos, allow_caption, allow_extras và cấu hình đang có, xác minh ý nghĩa từng trường trước khi dùng. Nếu thiếu, thêm tùy chọn tương thích ngược và migration tối thiểu. Quyền chặt nhất thắng. Server không trả trường không được phép. Cài đặt cục bộ chỉ có thể ẩn thêm. Không thay cài đặt chia sẻ trong tab Bản đồ.

## 4. W01–W03 · Cấu hình và ghép lần đầu

- W01 giữ tên UsTwo và kind để không mất Widget đã thêm. Placeholder và snapshot cho gallery dùng dữ liệu giả an toàn, không tạo mã, không ghép, không lấy ảnh cá nhân. Kiểm tra Small/Medium ở bản Full. Bản Core hiển thị hướng dẫn Scriptable rõ ràng.
- W02 ưu tiên cấu hình đã xác thực của instance, tiếp theo cấu hình build hợp lệ. Bỏ fallback trỏ cứng đến một dự án Supabase bất kỳ. Chấp nhận HTTPS hợp lệ dạng URL gốc hoặc kết thúc bằng /functions/v1/widget-api, chuẩn hóa một lần. Chặn URL có thông tin đăng nhập, query/fragment ngoài hợp đồng và endpoint không hợp lệ. Không chuyển Authorization khi redirect sang origin khác. Nếu thiếu server, hiển thị “Thiết lập Widget” mở ustwo://widget-settings, không tự đoán host.
- Dữ liệu Keychain phải tách theo nguồn server đã chuẩn hóa, loại companion và ngữ cảnh tài khoản/thiết bị phù hợp. Không dùng private token cũ sau đổi host. Kiểm tra custom_server_url và grant_token hiện lưu toàn cục, tránh hai Widget ghi đè nhau. Nếu không hỗ trợ nhiều server đồng thời, ràng buộc rõ một server mỗi cấu hình và không âm thầm chuyển quyền. Đổi host phải ghép lại khi không có phiên hợp lệ đúng host. Không nhập token thủ công.
- W03 chưa ghép dùng biểu tượng liên kết nét mảnh, tiêu đề “Kết nối UsTwo”, nút “Tạo mã”. Tạo khi người dùng yêu cầu, không tạo mã liên tục khi timeline chạy. Nếu còn mã đang chờ, giữ mã đến expires_at trừ khi người dùng chọn tạo lại. Đang chờ hiện “Ghép Widget”, mã sáu ký tự monospace dễ đọc, “Chạm để duyệt trong UsTwo”. Small thu gọn nhưng đủ sáu ký tự. Không gắn mã minh họa cố định. Hết hạn bỏ mã và link cũ, cho “Tạo mã mới”.
- Giao thức dưới base /functions/v1/widget-api. Xác nhận lại payload trên nhánh trước khi đổi. POST /pair/start với purpose widgetkit hoặc scriptable và device_label. Nhận pairing_id, short_code, client_secret, expires_at. Chỉ companion khởi tạo giữ secret trong Keychain. Link chỉ có purpose và short_code. Không đưa secret, bearer, tọa độ hoặc thông tin đăng nhập vào URL, log hay file chia sẻ.
- Trong app đã xác thực, vào Hai đứa → Cài đặt → Widget & Thông báo. N02 cho chọn Widget iPhone hoặc Scriptable để duyệt đúng loại. Link điền sẵn loại và mã nhưng **phải có xác nhận của người dùng trước khi cấp quyền Widget**. Bản tham chiếu AppEnvironment gọi approveCompanionPairing ngay khi nhận URL. Sửa nhánh Widget để link ngoài không tự cấp quyền. Hiện loại thiết bị, mã và phạm vi truy cập, nút “Cho phép” và “Hủy”. Bảo vệ khi app đang khóa, hết phiên hoặc người dùng chưa ghép cặp. Không làm hỏng purpose notify.
- Giữ luồng gateway approveCompanionPairing với expectedPurpose bắt buộc hoặc POST /pair/approve theo API thật, không gọi cả hai. Kiểm tra approve_companion_pairing với phiên người dùng, x-ustwo-device-session theo hợp đồng. Phân biệt mã sai, hết hạn, sai mục đích, đã dùng, bị khóa, hủy và lỗi mạng. Báo “Đã duyệt, hãy làm mới Widget” trước khi companion thực sự claim thành công.
- POST /pair/claim với pairing_id và client_secret. 202 chờ duyệt, giữ phiên. 200 lưu access_token theo đúng companion rồi xóa bí mật tạm. 403/410 xử lý theo mã lỗi và thời hạn. Timeout không sinh mã mới. Kiểm tra cạnh tranh từ hai widget cùng lúc, chỉ một giao dịch claim cho mỗi mã và không tạo hai grant. Nếu thiếu bảo đảm nguyên tử, dùng transaction/RPC phù hợp và test đồng thời.
- N06 hiển thị thiết bị theo loại, tên, thời điểm lần cuối nếu có, trạng thái và thu hồi từng quyền. Kiểm tra POST /revoke của companion và RPC thu hồi theo ID trong app. Không dùng nhầm endpoint khiến thu hồi thiết bị khác hoặc Notify. Phân biệt xóa quyền cục bộ với xác nhận thu hồi trên server.

## 5. W05, W07, W08 · Trạng thái thiếu dữ liệu

| Trạng thái | Hiển thị và hành động |
|---|---|
| Đã ghép nhưng chưa có khoảnh khắc hợp lệ | Minh họa hai khung ảnh giấy chồng nhẹ, tim đỏ nhỏ và “Chưa có ảnh mới”. Có thể dựng bằng Shape/Canvas ở Swift và DrawContext trên Scriptable. Không lấy ảnh mẫu làm ảnh của người dùng |
| Small chưa có ảnh | Tên, refresh, địa điểm nếu được phép, minh họa và một dòng nhắc. Nếu thiếu chỗ ưu tiên tên và thông điệp |
| Medium chưa có ảnh | Giữ thông tin được phép bên trái. Bên phải nền hồng kem rất nhạt và minh họa. Không để trống ô trắng |
| Có moment_id hợp lệ nhưng thiếu poster | “Chạm để xem ảnh” hoặc “Chạm để phát video”, giữ đúng link khi vẫn có quyền. Không báo chưa có ảnh. Không cố tải video gốc |
| HTTP 204 hoặc ảnh bị tắt | Xóa nội dung cũ, chỉ dùng thông tin còn được server cho phép. 204 không có metadata thì hiện trung tính, không phục hồi localSnap |
| Mất mạng, lỗi decode hoặc 5xx | “Chưa thể cập nhật” và hành động thử lại. Không coi là bị ngắt cặp, không hiện chi tiết lỗi kỹ thuật |
| Hết quyền hoặc ngắt cặp | Về kết nối lại, không còn ảnh, caption, tên, số ngày, vị trí, khoảng cách, mã cũ hoặc link riêng tư |
| 429 | “Đang chờ làm mới”, tôn trọng Retry-After và backoff. Không gọi lặp khi nhấn nhanh |

Thumbnail 404 chỉ là thiếu ảnh xem trước nếu metadata vẫn được phép. Thumbnail 403 có thể là mục bị gỡ, phải ẩn mục đó và xác minh quyền trước khi giữ link. Không xóa mọi grant vì một thumbnail không còn khả dụng. Lỗi xác thực grant phải xóa dữ liệu tương ứng. Tách rõ lỗi tài nguyên, mất mạng và quyền bị thu hồi.

## 6. W09 · Timeline, App Intents và đường dẫn

- Dùng TimelineProvider thật. Mốc 20 phút ở bản cũ là thời điểm đề nghị hệ thống nạp lại, không phải cam kết. Không dùng timer chạy nền hoặc polling dày. Lập entry thay đổi vào các mốc cần thiết trong thời hạn dữ liệu, gồm hết mã, vị trí cũ/hết hạn, ảnh hết hạn, đổi ngày theo timezone của cặp và hết grant. Nếu thiếu quyền thì loại dữ liệu tương ứng ngay ở entry hiện tại. Sắp xếp entry theo thời gian, bỏ mốc quá khứ hoặc trùng. Tạo entry trung tính cuối cùng cho cả nhánh có ảnh lẫn không ảnh.
- Sửa entry hết hạn hiện chỉ bỏ ảnh nhưng giữ thông tin cá nhân. Không dùng toán tử fallback lấy lại địa điểm, tên hoặc caption từ localSnap khi server đã ẩn, trả null hoặc hết quyền. Đảm bảo WidgetSnapshot cũ không làm rò dữ liệu giữa hai tài khoản hoặc cặp. Cấu hình không có App Groups phải chạy được qua HTTPS riêng.
- RefreshUsTwoWidgetIntent yêu cầu tải lại đúng kind nếu phù hợp. StartWidgetPairingIntent cần dùng chính endpoint của instance, tránh forceNew với overrideServerURL nil khiến sai máy chủ. Truyền định danh cấu hình hợp lệ, không truyền token qua parameter. Chống bấm đúp, giới hạn request đồng thời. Chỉ một hành động khi bấm refresh, không mở app ngoài ý muốn.
- Khi app thay đổi quyền, duyệt mã, đánh dấu đã xem, xóa khoảnh khắc, đổi hồ sơ hoặc ngắt cặp, cập nhật snapshot và yêu cầu reload tại thiết bị có khả năng. Thiết bị còn lại đọc lại quyền khi chạy. Đừng khẳng định xóa ngay hình đã render trên màn hình từ xa. Trình bày rõ giới hạn cache và lịch chạy của iOS, đặc biệt với Scriptable.

| Vùng | Đích hoặc hành động |
|---|---|
| Small có ID hợp lệ, kể cả thiếu thumbnail do lỗi tạm thời | ustwo://moment/<uuid> |
| Medium ảnh hoặc poster | ustwo://moment/<uuid> |
| Medium khối địa điểm được phép | ustwo://map |
| Nền không có ID và không cần kết nối | ustwo://home |
| Thiếu cấu hình hoặc quản lý quyền | ustwo://widget-settings |
| Mã chờ duyệt WidgetKit | ustwo://pair?purpose=widgetkit&code=<CODE> |
| Mã chờ duyệt Scriptable | ustwo://pair?purpose=scriptable&code=<CODE> |
| Làm mới và tạo mã native | AppIntent riêng, không phải deep link |

Dùng UsTwoDeepLink và URLComponents, UUID hợp lệ, mã đúng định dạng. Không mở thẳng URL tùy ý trả từ backend. Test app tắt, chạy nền, đang khóa, chưa đăng nhập, chưa tải danh sách và ID nằm ngoài trang đầu. Nếu phải fetchMomentById, xác thực lại cặp, người gửi, quyền, thu hồi và hạn trước khi chuyển selectedTab, focusedMomentId. Không cho kết quả cũ mở sai ảnh sau khi đổi phiên. Không còn quyền thì thông báo gọn và quay về đích an toàn. Sửa chênh lệch Small hiện rơi về home khi thumbnail thiếu dù còn ID, đồng thời không giữ ID cho mục bị cấm.

## 7. W10 · Scriptable hoàn chỉnh

1. Bàn giao scriptable/UsTwoPhoto.js thực thi độc lập, một tệp có thể nhập vào Scriptable. Giữ phần metadata ở đầu. Không phụ thuộc npm, server Node, DOM, file bí mật hay sửa biến JS bằng tay. Cập nhật bản hiện tại nếu có. Không dùng dữ liệu giả khi chạy Widget thật.
2. Chia hàm cấu hình, Keychain, API, ánh xạ state, renderSmall, renderMedium, buildEmpty, buildPairing, buildError và menu. config.runsInWidget chỉ tải dữ liệu có timeout, dựng ListWidget, Script.setWidget và kết thúc đúng một lần kể cả lỗi. Không Alert, Safari.open hoặc tự bật app trong nhánh nền. Dựa vào config.widgetFamily, kích thước không hỗ trợ trả hướng dẫn gọn. Khi chạy thủ công cho preview cả presentSmall và presentMedium.
3. Menu tiếng Việt gồm Kết nối/đổi máy chủ, xem mã hoặc tạo lại, kiểm tra sau duyệt, xem thử Small, xem thử Medium, hiển thị chú thích/vị trí/khoảng cách theo quyền, làm mới và hủy liên kết. Cập nhật mô tả quyền cho đúng nếu script đọc tên, khoảng cách hoặc số ngày. Hiện host được xác nhận, không hiện token. Sau tạo mã mở đúng link purpose=scriptable khi người dùng bấm. Không mở ustwo://home chung chung.
4. Nhánh Small phủ ảnh, thêm dải tối bằng công cụ vẽ/gradient được hỗ trợ, chữ trắng ở đáy. Medium dùng hai stack ngang, ảnh bo góc, chữ và khoảng cách bám mục 3. Chữ khi không có nền ảnh phải đổi sang màu tối. Kiểm tra preview thật trong Scriptable. Nếu không thể vẽ chính xác một chi tiết, chọn bản thay thế gọn và mô tả sai khác.
5. Dùng w.url cho đích chính, stack.url ở Medium khi được hỗ trợ. Scriptable không dùng AppIntent của extension. Không vẽ nút giả. Nếu có đường chạy script bằng URL được hỗ trợ, dùng thao tác người dùng rõ ràng và chỉ cho phép action nội bộ đã liệt kê, không mang token, không nhận host từ tham số URL. Nếu không có, bỏ nút refresh riêng và cung cấp “Làm mới” trong menu. Nếu một vùng chạm duy nhất, ưu tiên ảnh rồi cấu hình hoặc home theo trạng thái.
6. Giữ khóa cũ chỉ khi xác minh cùng endpoint và đúng phiên. Dữ liệu nhạy cảm lưu Keychain. Không ghi token, mã, bí mật ghép, metadata riêng hay ảnh vào thư mục đồng bộ iCloud. Nếu không có cache an toàn thì không dùng cache ảnh bền. refreshAfterDate là gợi ý, đặt phù hợp thời hạn dữ liệu. Scriptable không có chuỗi TimelineEntry giống WidgetKit, không hứa tự ẩn đúng giây khi iOS chưa chạy lại. Cân nhắc mặc định kín đáo cho thông tin vị trí trên thiết bị chưa xác nhận lựa chọn.
7. Sửa lỗi logic cũ gửi If-None-Match mà không giữ đủ ảnh và metadata cho 304. Cách đơn giản là bỏ conditional request nếu không có cache an toàn. Nếu vẫn dùng ETag, chỉ gửi khi cache khớp host, grant, phiên, quyền, thời hạn và đủ dữ liệu. 304 không phải offline. Khi thiếu cache hợp lệ thử lại một lần không điều kiện, không lặp. JSON 200 có moment_id null là trạng thái không ảnh hợp lệ. Không tạo request thumbnail khi path rỗng. Kiểm tra status và Content-Type trước khi hiển thị.
8. Hủy liên kết phải kiểm tra response thực tế. Nếu không xác nhận được thu hồi server, xóa/ẩn thông tin cục bộ theo lựa chọn người dùng và hướng dẫn thu hồi từ N06. Không báo đã thu hồi server khi chỉ xóa Keychain. Khi đăng nhập hoặc server thay đổi, tuyệt đối không gửi token cũ tới host mới.

## 8. Edge Function, dữ liệu và bảo mật

- Giữ GET /latest và GET /thumb/:momentId tương thích bản cũ. Kiểm tra thật cách gateway xác thực grant ở Edge, config JWT và phiên người dùng khi duyệt. Không vô hiệu bảo vệ toàn dự án để xử lý một lỗi 401. Không đưa service role, mật khẩu, refresh token app hoặc JWT người dùng vào Widget. Dùng scoped grant của companion tương ứng.
- Dùng chung một quy tắc kiểm tra quyền cho latest, thumb và đếm chưa xem. Kiểm tra grant còn hạn, đúng loại, thiết bị nếu hợp đồng có, user là thành viên cặp đang hoạt động, đúng pair_version, người gửi đúng người kia, sharing_settings.allow_widget_photos, moments.allow_widget, recalled_at null, media.status ready, không is_one_time, không khóa thời gian unlock_at tương lai và không hết hạn. Bản tham chiếu latest đọc unlock_at nhưng chưa thấy lọc thời điểm, thumb chưa kiểm tra lại tùy chọn nhận ảnh. Đối chiếu cả RLS/RPC và sửa vào nhánh server đang chạy. Lỗi DB khi kiểm tra quyền phải từ chối an toàn, không mặc định cho xem.
- Lọc đủ điều kiện trước khi chọn ảnh mới nhất và trước khi đếm. Sắp xếp created_at và id ổn định. Dùng moment_views của chính grant.user_id theo couple_id và pair_version để tính additional_unseen_count, trả số nguyên không âm hoặc bỏ trường khi không được phép. Không trả danh tính hoặc lịch sử xem của người khác. Kiểm tra chỉ mục trước khi bổ sung.
- Hợp đồng tham chiếu gồm moment_id, media_kind, sender_name, partner_name, caption, partner_location_label, approximate_distance_text, partner_location_updated_at, love_days_count, day_counter_label, couple_name, created_at, expires_at, thumbnail_path, deep_link và version. Đối chiếu tên thật. Trường bổ sung đề xuất gồm additional_unseen_count, location_expires_at và mốc stale nếu cần. Dùng optional để giải mã bản cũ. Không lấy trường nil làm tín hiệu tự bật quyền. Không chuyển tọa độ, trạng thái cá nhân, lời nhắn tương tác hoặc mật khẩu sang client.
- Giảm truy vấn và payload partner_status_text, latest_touch_* và thông tin pin không sử dụng cho thiết kế mới. Kiểm tra consumer trước khi bỏ trường dùng chung. Không hiển thị “Đang di chuyển” thay địa danh. Nếu ẩn vị trí thì loại khỏi JSON, ảnh chụp cache và VoiceOver. expires_at có hiệu lực phải xét hạn grant, hạn nội dung và quyền, không mặc định giữ sáu giờ cho mọi trường. Kiểm tra thời gian đo của cả hai bên.
- Chỉ tải thumbnail hoặc poster được phép qua đường dẫn nội bộ đã kiểm tra. Không nhận URL ảnh bên ngoài từ payload rồi gắn Authorization. Không gửi raw MP4 hoặc tự nhận mọi blob là JPEG. Kiểm tra nhánh ảnh đang fallback storage_path, không trả file gốc chưa loại EXIF. Ưu tiên thumbnail đã loại siêu dữ liệu. Nếu thiếu thì dùng placeholder hoặc tạo thumbnail an toàn phía server nếu pipeline đã hỗ trợ. Giới hạn byte và kích thước giải mã, tránh decode ảnh full-resolution trong extension. Không đưa ảnh nhạy cảm vào cache công khai.
- Xác thực trước khi xét 304. Nếu giữ ETag phải thay đổi khi ảnh, quyền, trường hiển thị, nhãn, số ngày, số chưa xem hoặc mức độ mới thay đổi. Không chứa tên, địa điểm hoặc ký tự không hợp lệ trong header. Không kéo dài hạn từ 304 ngoài hợp đồng thực. Xóa cache tương ứng khi 204, revoked, đổi tài khoản, thay endpoint hoặc ngắt cặp.
- Kiểm tra collision mã, giới hạn tần suất và tiêu mã một lần. Không log pairing_id, mã ghép, client_secret, token, URL cá nhân hay dữ liệu vị trí. Bảo toàn RLS, bucket riêng, đường Web Push và notify. Nếu cần migration thì viết bổ sung tương thích và rollback, kiểm thử bằng dữ liệu giả hoặc môi trường test được phép.

## 9. Kiểm thử và điều kiện bàn giao

Viết test tự động phù hợp repo và matrix kiểm tra thủ công trên iPhone. Có fake clock, API spy, fixture ảnh/video có poster và hai người dùng A/B. Test UI cho Small và Medium cả hai runtime. Không tính preview giả là đã kiểm chứng Widget thật.

| ID | Điều kiện đạt |
|---|---|
| W01 | Full có extension và hai size đúng kind, Core không phụ thuộc extension, gallery không tạo mã hay lộ dữ liệu thật |
| W02 | URL trống, root và endpoint đầy đủ, sai scheme, đổi host và hai cấu hình không gửi nhầm token |
| W03 | Hai máy tự ghép, đúng loại, sai loại, 202, hủy, mã hết hạn, tạo lại, hai claim cùng lúc, duyệt từ link không tự cấp quyền |
| W04 | Ảnh Small, caption dài, tên dài, poster video, ảnh sáng, badge 0/3/100, mở đúng ID |
| W05 | Không có ảnh, 204, thiếu thumbnail, không có metadata. Không dùng lại dữ liệu bị cấm |
| W06 | Medium chạm ảnh và địa điểm đúng đích, refresh không mở app, nhãn ngày tùy chỉnh, giao ngày, chưa có ngày bắt đầu |
| W07 | Medium trống vẫn giữ dữ liệu được phép, video thiếu poster mở được khi còn quyền, không tải file gốc |
| W08 | Offline, lỗi decode, 304 có/không cache, 401, 403 grant và 403 một ảnh, 404, 429, 5xx, hết TTL, cả nhánh noPhoto |
| W09 | Không tạo mã hoặc reload liên tục khi nhấn nhanh. Timeline loại đúng trường ở từng hạn, không làm lộ lại localSnap |
| W10 | Scriptable cài mới, nâng cấp, menu và hai preview, chạy nền không Alert, hủy liên kết online/offline, báo đúng giới hạn |
| PRIV | A ẩn caption/vị trí/khoảng cách, B bỏ allow_widget hoặc xóa ảnh, kiểm tra cả latest, thumb và badge. Ảnh Chat, một lần, chưa tới giờ, cặp khác không xuất hiện |
| LIVE | Hai vị trí cùng mới, một phía cũ, hết hạn, sai độ chính xác, nhãn Nhà/Trường, không có tọa độ thô hay thay đổi quyền Map |
| SEEN | B mở đúng ảnh, số mục khác chưa xem chỉ cập nhật khi logic app đánh dấu. Widget refresh không đánh dấu đã xem |
| SESSION | Đổi tài khoản, ghép lại cặp mới, đăng xuất, revoke một thiết bị, Notify và thiết bị còn lại không bị thay đổi ngoài chính sách |
| ROUTE | Cold start, khóa app, ID chưa nạp, ảnh bị thu hồi, deep link không hợp lệ, không tạo tin Chat hoặc chụp đáp |

Thực hiện theo thứ tự kiểm kê → hợp đồng và test dữ liệu → sửa Edge → WidgetKit → Scriptable → N01/N02/N06 và deep link → kiểm thử tích hợp và bàn giao. Không để công việc phụ thuộc Mac chặn các bước khác trên Windows.

Bàn giao đầy đủ code và script, asset dùng thật, migration nếu cần, test và hướng dẫn tiếng Việt trong docs/WIDGETS-AND-NOTIFY.md. Hướng dẫn riêng cài Full bằng SideStore, kiểm tra extension có được giữ sau ký, thêm Small/Medium, ghép, đổi máy chủ, thu hồi và xử lý khi không thấy Widget. Cung cấp quy trình Core + Scriptable không yêu cầu Mac hay sửa token. Ghi cách thử bằng hai iPhone, bật/tắt quyền hiển thị, và điểm khác giữa Preview, Simulator và thiết bị thật.

Chạy git diff --check, test Swift/JS/Edge khả dụng và build theo scheme thực. Nếu máy hiện tại không có Xcode, kiểm tra cấu hình CI macOS đang có và chuẩn bị lệnh phù hợp, không tự push. So sánh ảnh chụp thật với hai mockup khi có thể. Báo cáo file thay đổi, lỗi xác nhận được, cách sửa, bằng chứng từng ID đạt/lỗi/chưa chạy, khác biệt Scriptable, giới hạn làm mới, bước triển khai còn thiếu. Không báo đã ký, cài, deploy hoặc test trên máy thật khi chưa có bằng chứng. Bắt đầu triển khai ngay.
