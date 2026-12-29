# UsTwo iOS · Nhóm 10 · Đăng nhập, đăng ký riêng và ghép đôi

Bạn là kỹ sư iOS SwiftUI, Supabase Auth/PostgreSQL/Edge Functions kiêm Product Designer. Đọc hết yêu cầu, hai mockup và code thật rồi trực tiếp triển khai, tích hợp, viết test và chạy kiểm chứng khả dụng. Làm liên tục từ A01 đến A16 kể cả các màn mới A05B, A06B và A08A–E. Không dừng ở kế hoạch hay Preview. Phản hồi và tài liệu bằng tiếng Việt.

## 1. Phạm vi và quyết định sản phẩm

- UsTwo là app riêng cho đúng hai người trên hai iPhone. Giữ hai tài khoản đã cấp, đăng nhập bằng bí danh 1, 2 hoặc email. Giữ cơ chế một iPhone chính mỗi tài khoản, hai người xác nhận độc lập, một người không thuộc hai cặp. Không bắt người đang dùng ghép lại hay tạo lại tài khoản.
- Thêm đăng ký theo lời mời qua email cho vị trí còn trống. Không bật sign-up công khai. Không cho người lạ trở thành người đầu tiên chỉ vì mở app trước. Cài mới dùng tài khoản khởi tạo đã được chủ dự án cấp qua công cụ quản trị hoặc quy trình provisioning hiện hành. Nếu đã đủ hai thành viên, ẩn chức năng mời người thứ ba. Không dùng mã sáu ký tự của WidgetKit, Scriptable hoặc Notify để ghép đôi.
- Mở lời mời xác minh đích và tài khoản. Người mới đặt mật khẩu, người đã có tài khoản đăng nhập đúng email rồi nhận lời mời. Cả hai phải bấm xác nhận riêng. Gửi lời mời không tính là xác nhận. Chưa có đủ hai xác nhận thì không mở dữ liệu chung, vị trí, Chat hay Widget.
- Giữ giao diện sáng. Không khôi phục thanh trạng thái cá nhân, tương tác nhanh, Phòng chung, Thú cưng, Cây, C18 hay tự gửi ảnh sang Chat. Không thay chính sách chia sẻ vị trí đã chốt, không bỏ qua quyền iOS. Tôn trọng các màn Hôm nay, Bản đồ, Khoảnh khắc, Chat, Hai đứa và các luồng Widget/Notify đang có.
- Giữ môi trường Windows + GitHub Actions, SideStore, Appetize, Preview Mode, iPhone XS 375 × 812 pt, iOS 18.7.3. Không đổi bundle ID, deployment target, signing, entitlement hay thêm dịch vụ trả phí để ép tính năng chạy. Không tự push, deploy, gửi email tới người thật, đổi tài khoản thật hoặc chạy migration production. Sử dụng fixture và môi trường test. Đọc quy ước repo, git status, diff và project.yml, giữ thay đổi của người dùng.

## 2. Đối chiếu trước khi sửa

| Đầu mối tham chiếu | Việc phải làm |
|---|---|
| ios/UsTwo/Features/Auth/AuthViews.swift | ConfigurationMissingView, ServerConnectionFormBody, ServerConnectionSheet, LoginView, DeviceReplacementView, PairConfirmationView và DisconnectedPairView. Tách view/file khi cần, không tạo hai hệ thống auth song song |
| ios/UsTwo/App/AppEnvironment.swift | AppAuthRoute, restore, signIn, verifyDeviceAndLoadCouple, confirmDeviceReplacement, confirmPair, disconnectPair, loadCoupleAndBootstrap, handleIncomingURL, cleanupSensitiveLocalState, pending deep link |
| UsTwoApp.swift, RootView.swift, ios/Shared/DeepLink.swift | Cold start, .onOpenURL, appLock, scenePhase, che đa nhiệm, xử lý callback ưu tiên trước link nội dung |
| Core/Network/BackendGateway.swift, SupabaseBackendGateway.swift | Protocol, DTO, adapter Auth đúng phiên bản SDK, restore session, reset, thay máy, lấy thành viên và quyền RLS. Cập nhật mock/Preview/test doubles |
| supabase/config.toml, ios/Config/UsTwo-Info.plist, cấu hình môi trường | Bản tham chiếu tắt enable_signup, redirect ustwo://auth-callback. Đối chiếu URL Types, allowlist thật, email template, SMTP và target |
| supabase/migrations/20261226000001_core_identity_and_rls.sql và migration mới hơn | profiles, couples, couple_members, device_sessions, admin_provision_couple, register_or_verify_device, replace_device, revoke_device, confirm_pair, disconnect_pair và các policy. Không drop constraint hai ghế |
| Code liên quan | ProfileHubView, lịch chung, store Keychain, AppLock, realtime, outbox, WidgetSnapshot, widget_grants và Notify. Không cache chéo người dùng |

Các tên trên là mốc của nguồn tham chiếu. Nếu code mới khác, rà symbol và call site thật. Ghi bảng phát hiện → đã sửa từ trước/còn tồn tại → file thay đổi → test chứng minh. Các màn đăng ký, mời và thiết lập lần đầu là tính năng mới.

## 3. Thiết kế và bộ tranh

Hai ảnh đối chiếu trong gói gồm Mockup-01-Auth.png cho A05, A05B, A06 và Mockup-02-Pairing.png cho A08A, A08B, A08C. Sáu màn này là chuẩn thị giác. Các màn còn lại dùng quy tắc dưới đây. Không vẽ khung điện thoại, Dynamic Island, tên mã màn, đồng hồ hay avatar mẫu trong app.

Thư mục AuthArtwork.xcassets chứa 6 imageset có Contents.json. Kiểm tra target membership. Gộp vào asset catalog hiện hành hoặc đăng ký catalog riêng đúng một lần cho Core, Full, Preview. Không chép đè nguyên Assets.xcassets và không thêm tranh vào Widget. Tên asset không có đuôi .png.

| Asset | Đích | Cách đặt |
|---|---|---|
| auth-swallows | A05, A08D | Đôi chim trên cành hoa bên dưới wordmark, dùng lại khi ghép thành công |
| auth-invitation | A05B | Phong thư và nhành lá, phía trên Tạo tài khoản |
| auth-recovery | A06, A06B | Chim mang thư, đặt trên tiêu đề, giữ trọn đuôi ruy băng |
| auth-invite-partner | A08A | Chim đậu trên phong thư, trên tiêu đề Mời người ấy |
| auth-blossoms | A08B | Hai nhánh hoa nền trong suốt bao ngoài hai avatar thật. Tách hai avatar và tim nhỏ bằng SwiftUI, không ghép ảnh mặt vào PNG |
| auth-waiting | A08C | Chim đơn nhìn khoảng trống trên cành, phía trên Đang chờ… |

- Ảnh master 512 × 512 RGBA, có khoảng trống alpha trên dưới để bảo toàn nét vẽ. Dùng original, resizable, interpolation high và giữ tỷ lệ. Đặt ảnh vuông theo chiều rộng trong vùng minh họa chữ nhật, chỉ crop phần alpha trống phía trên/dưới. Có thể tạo bản runtime đã trim trong lúc build. Không để khung vuông chiếm quá nhiều chiều cao, không cắt đuôi chim hoặc hoa. Kiểm tra ảnh trên nền sáng, ẩn với VoiceOver khi trang trí.
- Nền #FFFCFA, đỏ rượu #800F2F, chữ chính #261B19, phụ #746762, trường dịu #F6EFEB, divider #E7DEDA. Dùng UsTwoTheme, semantic error/success. Serif đậm cho UsTwo 40–48 pt, tiêu đề 28–34 pt, SF Pro 16–17 pt cho thân và giá trị, nhãn 14–16 pt medium, phụ 13–15 pt. Lề 20–24 pt, khoảng dọc 8/12/16/24. Input 46–52 pt, bo 12–14 pt, viền mảnh, focus đỏ. CTA 50–54 pt bo 14, chữ trắng semibold. Không card lồng, viền gradient, nền trái tim hoặc nút mạng xã hội.
- Dùng ScrollView, safe area và FocusState. Bàn phím hiện thì thu tranh trước, duy trì nhãn, giá trị, lỗi và nút. Không lấy tỷ lệ ảnh mockup làm chiều cao cố định. Hỗ trợ Dynamic Type, VoiceOver, tăng tương phản, Reduce Motion, autofill, giao diện khi tên Việt dài, thiết bị nhỏ và bàn phím phần cứng. Vùng bấm ít nhất 44 pt. Chuyển màn push hệ thống, thay trạng thái fade 160–200 ms, nhấn nút 100–140 ms, haptic thành công một lần khi server xác nhận.

## 4. Điều hướng gốc và quản lý phiên

Biểu diễn bằng state machine có một nơi quyết định route. Có thể dùng enum lồng để giữ tương thích. Cần phân biệt trạng thái đang khởi động, thiếu cấu hình, chưa đăng nhập, đang xử lý callback, phiên khôi phục mật khẩu, hoàn tất lời mời, xác minh thiết bị, thay máy, chủ tài khoản chưa có người kia, đã gửi mời, đã có hai thành viên chưa xác nhận, chờ, bị từ chối, ghép thành công, thiết lập, đã ngắt, sẵn sàng và lỗi có thể thử lại. Khóa ứng dụng là lớp bảo vệ độc lập.

- A01 dùng LaunchScreen đơn giản cùng màu nền. A02 chờ restore có nhận diện gọn, không delay giả, không nhấp nháy Login hoặc Hôm nay. Chỉ hydrate giao diện riêng sau xác minh phiên, thiết bị, đúng couple_id, pair_version và mở khóa. Dừng restore cũ nếu callback hoặc thay phiên mới đến. Phân biệt offline, token invalid, server lỗi và hết hạn grant thiết bị. Không signOut chỉ vì timeout.
- Xử lý callback Auth qua nhánh riêng trước UsTwoDeepLink.parse. Link lạ không tự nhảy Hôm nay. Đảm bảo cold start, mở từ background, app đang khóa, mở lặp, callback đến giữa restore, sai môi trường hoặc tài khoản khác. Chỉ tiếp tục khi đã xác thực đúng ngữ cảnh. Không ghi URL nhạy cảm vào log, UserDefaults, analytics hay ảnh debug. Chỉ giữ yêu cầu tạm tối thiểu cần thiết, hủy khi hết hạn/đổi host/đăng xuất.
- Phân biệt callback đặt lại mật khẩu, nhận lời mời Auth và link nội dung. Không tin role, email, userId, tên người mời hay type chỉ vì query tự khai. Dùng sự kiện, phiên và API xác minh của SDK đúng phiên bản. Không để signedIn sau recovery đẩy nhầm vào A10. Một link được tiêu đúng một lần. Với app đang có phiên của người khác, không tự ghi đè phiên, hiển thị cách đổi tài khoản an toàn.
- A10 chỉ hiện sau cặp active và đủ điều kiện. Đưa về Hôm nay hoặc link hợp lệ đang đợi. Không bootstrap, mở subscription hoặc push cùng đích hai lần khi polling, realtime, foreground và callback cùng kết thúc. Đảm bảo luồng active cũ bỏ qua onboarding.

## 5. A03–A06B · Đăng nhập, tạo tài khoản, khôi phục

### A03–A04 · Kết nối máy chủ

Có cấu hình build hợp lệ thì bỏ qua A03. Khi thiếu thật, giải thích ngắn, nhập Project URL HTTPS và publishable/anon key, kiểm tra, lưu Keychain rồi về đăng nhập. Không nhận service role. A04 là sheet bánh răng từ Login hoặc Cài đặt theo điều kiện target. Cho kiểm tra, thay, xóa tùy chỉnh về mặc định và hủy. Khi thay host, cảnh báo phiên sẽ kết thúc, hủy request cũ, dọn trạng thái riêng tư, không mang token/ảnh/nháp qua host mới. Không tự mở cấu hình kỹ thuật chỉ vì mạng chậm. Giữ Preview tách biệt.

### A05 · Đăng nhập

Từ trên xuống có bánh răng góc phải, UsTwo, auth-swallows rộng khoảng 300–330 pt, “Góc nhỏ của hai đứa”, nhãn “Tài khoản hoặc email”, placeholder “1, 2 hoặc email”, “Mật khẩu” và eye, “Quên mật khẩu?”, CTA “Đăng nhập”, dòng “Có lời mời? Đăng ký”.

- Giữ logic ánh xạ bí danh 1/2 của dự án. Kiểm tra bí danh không trỏ nhầm tài khoản mới và không dùng bí danh làm bằng chứng sở hữu. Trim định danh, giữ nguyên mật khẩu, không áp policy mật khẩu mới lên đăng nhập cũ. Dùng username/password autofill, Return chuyển ô hoặc submit, không đổi focus hay xóa giá trị khi hiện mật khẩu. Ẩn lại khi vào nền.
- Không gửi request rỗng, khóa submit khi đang xử lý, xử lý double tap và lỗi mạng. Báo gọn “Tài khoản hoặc mật khẩu chưa đúng” khi sai thông tin. Không lộ email thật qua lỗi. Nhấn Đăng ký có lời mời hợp lệ vào A05B. Không có thì hướng dẫn “Mở lời mời trong email để tạo tài khoản”, có quay lại. Không mở form đăng ký đại trà.
- Sau đăng nhập kiểm tra thiết bị. Chỉ người khởi tạo đủ quyền chưa được gán cặp mới vào A08A. Người đã có cặp đi theo trạng thái thật. Không đồng nhất lỗi truy vấn, thiếu quyền RLS, thiếu cấu hình và chưa có cặp.

### A05B · Tạo tài khoản theo lời mời

Back, auth-invitation khoảng 180–220 pt, “Tạo tài khoản”, “Bạn đã mở lời mời của Minh.”, email đích chỉ đọc khi đã xác minh, tên hiển thị, hai ô mật khẩu, nút tạo và liên kết đăng nhập. Dùng tên thật từ kết quả được phép, chỉ dùng thông điệp chung nếu chưa xác minh. Không cho thay email đích. Nếu đã có tài khoản, đi qua đăng nhập mà không đặt lại mật khẩu hay tạo UID thứ hai.

- Kiểm tra display_name sau trim theo DB thực, tham chiếu 1–60 ký tự. Mật khẩu mới và nhập lại trùng khớp, bám policy Supabase đang chạy và hiển thị yêu cầu thật. Hỗ trợ iCloud Keychain tạo mật khẩu, textContentType newPassword, hai nút eye độc lập, không lưu vào bản nháp. Lỗi nằm dưới trường, focus lỗi đầu.
- Nếu Supabase đã tạo identity qua admin invite thì hoàn tất mật khẩu qua API cập nhật người dùng với phiên invite hợp lệ, không gọi signUp lần hai. Xác minh email, đăng ký thiết bị, cập nhật hồ sơ và nhận vị trí còn trống bằng backend. Không dùng tên hiển thị để quyết định danh tính. Nếu Auth thành công nhưng ghi hồ sơ/ghép lỗi, khôi phục tiếp từ bước còn thiếu và không hỏi tạo tài khoản lại. Không ép nhập lại tên ở A08B, chỉ điền sẵn để sửa.

### A06–A06B · Quên và đặt lại mật khẩu

- A06 là màn riêng theo mockup, dùng lại sendPasswordReset. Back, auth-recovery rộng 250–310 pt, tiêu đề, email, “Gửi liên kết” và “Quay lại đăng nhập”. Điền sẵn email phù hợp, không lộ email đằng sau bí danh. Nếu nguồn dùng alias cho recovery vẫn giữ đường gọi đó khi địa chỉ nhận thư đã cấu hình thật. Nếu tài khoản cũ dùng email nội bộ không nhận thư, ghi rõ giới hạn và quy trình quản trị riêng, không hứa gửi thành công.
- Sau gửi trả thông điệp đồng nhất “Nếu email hợp lệ, bạn sẽ nhận được hướng dẫn đặt lại mật khẩu.” Hỗ trợ gửi lại theo hạn thực, đổi địa chỉ và quay về. Phân biệt lỗi mạng, giới hạn tần suất, link hết hạn hoặc đã dùng.
- Kiểm tra redirect ustwo://auth-callback do gateway tạo. Kiểm tra URL scheme, Supabase allowlist, email template và cấu hình client trên thiết bị. A06B chỉ mở sau sự kiện recovery đã xác minh. Hiện hai ô mật khẩu mới, CTA “Cập nhật mật khẩu”, hủy và xin liên kết mới khi hết hạn. Không hiển thị dữ liệu cặp trong phiên tạm. Sau thành công dọn phiên tạm, áp dụng chính sách thu hồi phiên đúng hợp đồng, đưa về đăng nhập và thông báo gọn. Test cả mở link trên máy khác, nếu SDK yêu cầu trạng thái trên máy khởi tạo thì hướng dẫn quay lại máy đó hoặc xin link mới. Không tự bỏ kiểm tra.

## 6. A07–A09 · Hai thiết bị và ghép đôi

### A07 · Đổi iPhone chính

Chỉ mở khi register_or_verify_device trả replacement_required. Tiêu đề “Chuyển sang iPhone này?”, tên máy cũ, lần hoạt động cuối nếu có, cảnh báo mất quyền trên máy cũ. Nút “Đặt làm iPhone chính” và “Hủy và đăng xuất”. Không tự thay máy khi đăng nhập lại hoặc bấm link. Khi xác nhận, gọi replace_device một lần với identifier ổn định, lưu session mới, xác minh lại trước khi mở nội dung. Hủy trên máy mới không được revoke nhầm phiên đang hoạt động ở máy cũ. Kiểm tra hai máy cùng đăng nhập, stale session, retry sau timeout và cleanup Widget/Notify đúng thiết bị. Không tự tạo identifier ngẫu nhiên mới cho mỗi lần retry nếu Keychain tạm không đọc được.

### A08A · Mời người ấy

UsTwo, auth-invite-partner rộng khoảng 270–310 pt, “Mời người ấy”, lời chào theo tên, ô “Email của người ấy”, nút “Gửi lời mời”, dòng khóa “Chỉ email này có thể dùng lời mời.” và Đăng xuất. Kiểm tra email, không tự mời, không tạo lời mời cho ghế đã đầy. Server kiểm tra lại mọi điều kiện. Phân biệt gửi yêu cầu với người kia đã nhận hoặc đã tham gia.

Sau gửi chuyển sang chờ nhận lời mời, hiển thị email che bớt, thời hạn, “Gửi lại”, “Thu hồi lời mời” và “Đổi email”. Hỏi trước khi thay địa chỉ, vô hiệu hóa lời mời cũ nếu thao tác thành công. Không lộ việc email đã có tài khoản qua lỗi gửi. Chờ nhận lời mời khác chờ hai người xác nhận. Không tạo cặp active chỉ vì email được mở.

### A08B · Xác nhận đúng người

Hiện UsTwo, hai avatar tròn riêng 80–100 pt tùy chiều rộng, tên dưới mỗi ảnh, trái tim nhỏ ở giữa và auth-blossoms ở lớp nền. Đặt avatar thật vào phần giữa, tránh che hoa và chữ. Thiếu ảnh dùng initials, không ép người dùng cấp quyền Photos. Bên trái là mình, phải là người kia. Câu hỏi “Ghép đôi với Minh?”, nhắc kiểm tra đúng người, ô tên mình, dòng “Cả hai cần xác nhận để bắt đầu.”, nút “Xác nhận ghép đôi”, “Không phải người này” và “Đăng xuất”.

Xác nhận cập nhật đúng dòng của auth.uid() trong couple_members bằng RPC có kiểm tra phiên thiết bị và phiên bản ghép. Không cho client xác nhận thay đối phương. Hành động từ chối cần hỏi lại, chuyển sang trạng thái đã từ chối, dừng chờ cả hai bên và cung cấp lối thoát có thể dùng. Không tự xóa tài khoản, tự ghép người khác hoặc biến hành động từ chối thành ngắt cặp đang active.

### A08C · Chờ xác nhận

UsTwo, auth-waiting, “Đang chờ Minh”, “Bạn đã xác nhận ghép đôi.” Hai dòng với avatar, tên và dấu tích xanh “Đã xác nhận” hoặc đồng hồ “Đang chờ”. Chỉ hiển thị trạng thái của hành động ghép, không online hay lần hoạt động của người kia. Có “Kiểm tra lại” và Đăng xuất.

Ưu tiên Realtime khi policy hỗ trợ hoặc polling nhẹ có backoff trong lúc màn đang mở. Subscribe đúng phạm vi, lấy lại nguồn chuẩn khi foreground, reconnect hoặc người dùng bấm kiểm tra. Không dùng lặp thao tác đăng ký thiết bị thay cho refresh trạng thái ghép. Một request đang chạy cho cùng phiên, hủy khi rời màn, đổi user, đổi cặp hay vào nền. Tránh vòng reconnect vô hạn. Khi bị từ chối, thu hồi, mất mạng hoặc chờ lâu phải thông báo rõ và còn nút thao tác. Sau khi cả hai đồng ý, cả hai máy tự chuyển một lần. Bảo vệ khi app bị đóng giữa bước xác nhận và tải lại.

### A08D và A08E · Thành công và thiết lập chung

- A08D dùng lại đôi chim én, hai avatar và “Hai bạn đã kết nối”, nút “Thiết lập cùng nhau”. Chỉ hiện sau khi backend xác nhận active. Không bắt người đã có cặp xem màn này mỗi lần đăng nhập. Tránh splash chặn thao tác hoặc animation kéo dài.
- A08E dùng form hồ sơ có sẵn từ S02–S04. Chọn avatar của mình, tên chung, ngày bắt đầu yêu, nhãn bộ đếm, ảnh bìa tùy chọn nếu nguồn đã hỗ trợ. Không tự ghi đè avatar của người kia. Giữ ngày chưa biết là nil. Tên chung bám constraint hiện tại, tham chiếu 1–80 ký tự. Dùng CoupleCalendarMath và múi giờ cặp cho preview. Không tự tính ngày bằng 24 giờ cố định. CTA “Lưu và bắt đầu”, “Để sau” cho thông tin tùy chọn. Cả hai cùng sửa phải cập nhật theo trường và phát hiện xung đột. Dùng lại picker, giữ form khi tải ảnh lỗi.
- Lưu xong đồng bộ Hôm nay, Hai đứa, lịch, Widget theo quyền. Không tự cấp lại grant cũ. Trạng thái hoàn thành hướng dẫn gắn với user và cặp phù hợp. Bỏ qua thiết lập thẩm mỹ không bỏ qua kiểm tra quyền bắt buộc.

### A09 · Đã ngắt cặp và kết nối lại

Giữ “Kết nối cặp đôi đang tạm ngắt”, mô tả tác động theo backend, nút “Yêu cầu kết nối lại” và Đăng xuất. Không hứa lịch sử được xem ngay chỉ vì chưa bị xóa. Tách yêu cầu kết nối lại của cùng hai tài khoản khỏi mời mới. Khi mới một bên xác nhận, reload vẫn phải thấy đang chờ và cho bên kia đồng ý/từ chối. Khi cả hai đồng ý, xác minh phiên bản ghép mới và dọn trạng thái cũ. Không khôi phục token, grant, tác vụ gửi hay vị trí cũ. Không cấp quyền dữ liệu cũ cho thành viên khác.

## 7. Backend và các lỗi bắt buộc xử lý

1. Nguồn tham chiếu dùng admin_provision_couple cho hai user đã có, chưa có đường mời từ tài khoản chưa ghép. Giữ hàm quản trị cho trường hợp cũ. Bổ sung luồng khởi tạo nhất quán cho một chủ tài khoản được quản trị cấp quyền mời. Quyền đó lưu phía máy chủ, không dùng email hardcode hoặc metadata mà người dùng tự sửa. Cung cấp runbook tạo chủ tài khoản mới bằng quản trị, xác minh đã có profile và được phép mời. Người được mời không tự trở thành chủ dự án.
2. AppEnvironment.loadCoupleAndBootstrap và fetchCoupleSummary bản cũ chọn couples.limit(1), không có cặp thì throw forbidden, nên chưa thể mở đúng màn mời. Lấy membership của user hiện tại và đúng cặp theo contract thật. Dùng kết quả có kiểu cho chưa ghép, có lời mời, chờ, active, disconnected và lỗi. Không lấy hồ sơ toàn bộ hệ thống. Rà RLS pending/disconnected để cho đọc vừa đủ tên và ảnh được phép mà không mở dữ liệu chung. Nếu cần RPC chỉ trả projection tối thiểu cho onboarding.
3. Thiết kế bảng lời mời nếu chưa có, ví dụ couple_invitations. Trường đề xuất gồm ID, inviter, email chuẩn hóa bảo vệ theo RLS, liên kết user nhận đã xác minh khi có, trạng thái, thời điểm tạo/hết hạn/nhận/thu hồi, phiên bản hoặc ID giao dịch. Không lộ email cho bên ngoài, không lưu token thô vào log. Không tạo thành viên giả hay UUID giả để lấp ghế. Có thể chỉ tạo couple và hai membership trong một giao dịch khi người nhận đủ điều kiện, trước đó lời mời nằm độc lập. Không sửa cặp cũ tự động.
4. Edge Function được xác thực hoặc API server tin cậy thực hiện gửi lại, thu hồi, nhận và truy vấn trạng thái. Tái sử dụng Supabase Auth admin invite phù hợp phiên bản hoặc cơ chế mời riêng có kiểm tra email đã xác minh. Không nhúng service role, SMTP secret hoặc quyền admin vào iOS. Kiểm tra thực tế cấu hình enable_signup=false, template và callback trên staging. Giữ đăng ký công khai tắt. Nếu tài khoản đã tồn tại, dùng thư mời liên kết tài khoản rồi yêu cầu xác thực đúng email, không gọi admin invite liên tiếp cho cùng UID hoặc tự reset mật khẩu. Nếu tạo Auth thành công nhưng mail hoặc claim lỗi, hỗ trợ tiếp tục an toàn.
5. Một lời mời đang hiệu lực cho ghế trống. Đề xuất TTL 24 giờ hoặc ngắn hơn nếu liên kết Auth có hạn ngắn hơn, hiển thị hạn thực. Gửi lại có giới hạn theo máy chủ, ví dụ 60 giây giữa hai lần, thay token cũ và tránh gửi lặp khi mất ACK. Nhận lời mời cần kiểm tra lại email đã xác minh và tài khoản hiện hành, chủ mời còn quyền, hạn, trạng thái thu hồi, chưa thuộc cặp khác và còn ghế. GET hay bot xem trước thư không được tự nhận ghế. Đảm bảo thao tác nhận/thu hồi cạnh tranh có đúng một kết quả. Không xóa user thật chỉ vì thư hết hạn. Tách thời hạn link Auth khỏi quyền nhận ghế.
6. Giữ constraint UNIQUE(user_id), UNIQUE(couple_id,seat) và seat 1/2. Giao dịch có khóa phù hợp, kiểm tra hai ID khác nhau, chống bấm kép, không hai cặp do retry. Không để authenticated gọi trực tiếp hàm quản trị. Bảo vệ RLS, quyền gọi RPC, device_session và phạm vi couple/version. Kiểm tra cả gateway thật và mock. Migration bổ sung, có hướng dẫn rollback, không drop dữ liệu hiện hành.
7. Bản tham chiếu confirm_pair có khóa hàng nhưng khi từ chối trả rejected_by_self, gateway có thể bỏ kết quả và chỉ đọc lại summary không chứa rejected_at. Lưu trạng thái từ chối đúng ngữ cảnh. Không cho xác nhận trễ của lời mời cũ tiếp tục sau thu hồi. Nếu yêu cầu bị từ chối sau khi đã cấp hai ghế, phân biệt cặp được cấp sẵn và cặp pending mới. Cho hủy quy trình pending theo chính sách có kiểm tra, không xóa dữ liệu của cặp từng active.
8. Rà confirm_pair và disconnect_pair. Bản tham chiếu tăng pair_version lúc ngắt và có thể tăng lại khi kết nối. Không đổi quy ước một cách tùy ý. Kiểm tra tất cả consumer và bảo đảm mỗi lần chuyển trạng thái hợp lệ chỉ áp dụng một lần. Khi disconnected mà một bên mới xác nhận, không để loadCoupleAndBootstrap trả về màn ngắt ban đầu sau restart. Chặn trạng thái active nếu chưa có 2 xác nhận hợp lệ cùng vòng. Kiểm tra đồng thời từ chối và chấp nhận.
9. Server quyết định trạng thái. Kiểm tra refresh từ background, Realtime không khả dụng, phiên thiết bị bị thay, nhận event trễ, câu trả lời từ host cũ. Không để env.confirmPair trả thành công im lặng khi thiếu coupleId. Không giữ pending link sau đổi người. Cache, Widget, Scriptable, Notify, hàng đợi, nhắc và dữ liệu cục bộ tách user, couple, pair_version.
10. Ghi rõ thao tác vận hành bên ngoài cần cấu hình như địa chỉ callback, domain gửi thư, SMTP, template mời/khôi phục, rate limit và secrets. Kiểm tra đúng SDK đã ghim, API cho invite/recovery có thể khác phiên bản. Không giả định PKCE của một flow dùng được cho mọi link. Dùng API chuẩn của Supabase. Tham khảo [Supabase Auth users](https://supabase.com/docs/guides/auth/users) và [Swift password recovery](https://supabase.com/docs/reference/swift/auth-resetpasswordforemail). Không ghi bí mật hoặc email thật vào tài liệu.

## 8. A11–A16 và trạng thái biên

- A11 khóa ứng dụng dùng Face ID/mật mã thiết bị theo chính sách hiện có sau khi đã có phiên hợp lệ. Đây là mở khóa cục bộ, không thay đăng nhập server hoặc vượt qua xác nhận máy mới. Hủy vẫn khóa, có Thử lại và đăng xuất an toàn. Không đòi Face ID liên tiếp khi chính hộp thoại hệ thống làm scene inactive. Hết phiên khi mở khóa phải về đăng nhập.
- A12 khi inactive/background che nội dung riêng trước snapshot đa nhiệm, dừng phát âm thanh/ghi nhạy cảm theo policy, ẩn mật khẩu, không để lộ email hoặc link khôi phục. Khi trở lại chỉ bỏ lớp che sau kiểm tra cần thiết.
- A13 lỗi trường đặt sát ô. Alert cho thay máy, từ chối, thu hồi, bỏ form. Toast thành công ngắn không lộ token. Không để alert cũ đè lên callback hoặc xếp chồng sheet.
- A14 offline giữ nội dung nhập không nhạy cảm theo phiên, cho thử lại đúng tác vụ, không báo đã gửi thư hoặc đã ghép nếu không có bằng chứng. Không đưa mật khẩu, mã xác minh hay thao tác ghép vào hàng đợi gửi nền. A15 toolbar Xong không che các nút. A16 chỉ xin quyền đúng lúc, giải thích và quay lại từ Cài đặt đọc lại trạng thái thật. Dùng quy trình quyền Map hiện có sau ghép. Không xin camera, mic, ảnh, vị trí và thông báo đồng loạt lúc đăng nhập.

## 9. Kiểm thử nghiệm thu

Tạo fixture Preview cho từng vai Minh/An và cả 6 khung ảnh. Bổ sung trạng thái tải, consent, lỗi, mất mạng, hết hạn, máy mới, chờ, từ chối, reconnect, chưa có avatar và tên dài. Preview không gửi email hoặc kết nối production. Viết test reducer/router, UI, gateway spy, integration SQL/RLS và Edge với tài khoản thử. Có đồng hồ giả, hai client và trường hợp trả về sai thứ tự.

| ID | Điều kiện đạt |
|---|---|
| AUTH01 | Core, Full, Preview có 6 ảnh đúng màu và alpha, XS, máy lớn, chữ lớn, VoiceOver, bàn phím và mật khẩu tự điền |
| AUTH02 | Cold start đủ/thiếu cấu hình, restore session, timeout, đổi host không dùng lại phiên cũ |
| AUTH03 | Bí danh 1, 2, email hợp lệ, mật khẩu sai, nhập rỗng, bấm hai lần, tài khoản cũ active không lặp onboarding |
| AUTH04 | Người lạ không thể đăng ký đại trà. Chủ đã cấp quyền mời được. Cặp đã đủ hai không mời thêm |
| AUTH05 | A mời B mới, B mở email, tạo mật khẩu, tên, nhận ghế và hai bên xác nhận. Cả hai tự cập nhật |
| AUTH06 | B đã có tài khoản không tạo UID mới. Sai email, tự mời, mời trùng, user thuộc cặp khác và người thứ ba đều bị chặn |
| AUTH07 | Gửi lại, thu hồi, hết hạn, mất ACK và hai lần nhận đồng thời không tạo hai cặp. Email lỗi không hiển thị thành công giả |
| AUTH08 | Recovery mở khi app tắt/đang chạy/đang khóa, link cũ, sai phiên, đổi mật khẩu và đăng nhập lại. Không lọt vào Hôm nay trước khi hoàn tất |
| AUTH09 | Chuyển iPhone, hủy trên máy mới giữ máy cũ. Xác nhận thay máy chặn máy cũ. Hai request song song chỉ còn một máy chính |
| AUTH10 | Xác nhận một bên, đóng mở lại, foreground, retry, chờ lâu và từ chối. Không hiển thị sai người hoặc cho xem dữ liệu khi pending |
| AUTH11 | Cả hai xác nhận cùng lúc, chỉ một lần active và bootstrap. Callback cũ bị bỏ. Không đăng ký realtime trùng |
| AUTH12 | A08E lưu ảnh, hủy, bỏ qua, hai máy sửa song song, ngày chưa đặt và đồng bộ ngày đúng múi giờ |
| AUTH13 | Ngắt cặp, yêu cầu kết nối lại, mở lại app khi một người chờ. Phiên bản và quyền cũ không sống lại |
| AUTH14 | Face ID hủy/thử lại, mật mã, nền, che đa nhiệm, hết phiên, deep link Widget/Notify tới đúng mục sau khi đủ quyền |
| AUTH15 | Kiểm tra RLS với người ngoài, máy bị thu hồi và cặp pending, quyền admin chỉ trên server. Không có mật khẩu/URL Auth trong log |
| AUTH16 | Đăng xuất và đổi tài khoản, không còn ảnh riêng, bản nháp, vị trí, thông báo hay thao tác chờ của tài khoản trước |

## 10. Bàn giao

Thứ tự đề nghị: kiểm kê và test lỗi → hợp đồng Auth và migration → router/khôi phục → đăng nhập và mời → ghép và đổi máy → khóa, deep link và liên thông → kiểm thử. Tự tiếp tục đến hết. Nếu một bước cần dịch vụ ngoài, hoàn thành phần độc lập trước, không dựng nút giả.

Bàn giao code SwiftUI, asset catalog, Edge Function và migration khi cần, template email tiếng Việt, test, bảng từng route đọc/ghi gì, checklist thiết lập đúng hai iPhone và tài liệu chuyển từ tài khoản cũ. Chạy git diff --check, kiểm tra tài nguyên, test khả dụng, dùng scheme thật theo project.yml. Nếu Windows không có Xcode, chuẩn bị bước CI macOS hiện có và ghi rõ phần cần chạy. Không tuyên bố đã ký, deploy, nhận email hoặc chạy trên iPhone nếu chưa có bằng chứng. Báo cáo bằng tiếng Việt các file thay đổi, lỗi đã xác nhận, phần mới, ảnh chụp thực tế nếu có và kết quả AUTH01–AUTH16 đạt/lỗi/chưa chạy. Bắt đầu triển khai ngay.
