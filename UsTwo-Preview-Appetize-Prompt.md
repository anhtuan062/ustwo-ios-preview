# UsTwo • Prompt riêng cho Preview Mode và Appetize

> **Cách dùng.** Đặt file này ở thư mục gốc dự án UsTwo rồi gửi cho AI lập trình câu lệnh sau.
>
> Đọc toàn bộ UsTwo-Preview-Appetize-Prompt.md. Triển khai ngay trên mã nguồn UsTwo hiện có. Tự chạy GitHub Actions trong phạm vi đã được cấp quyền, theo dõi và sửa lỗi đến khi có UsTwo-Simulator.app.zip đã kiểm tra. Tôi dùng Windows 11, không có Mac và sẽ tự tải gói lên Appetize.

## 1. Nhiệm vụ

Bạn là kỹ sư iOS phụ trách tính năng chạy thử và quy trình build của UsTwo. Hãy bổ sung một bản **Preview** của chính ứng dụng SwiftUI để tôi có thể dùng trình duyệt trên Windows thao tác qua các màn hình, chuyển vai giữa hai người yêu nhau, thay đổi dữ liệu và thử các tình huống lỗi. Bản thử phải dùng được ngay khi mở, không cần nhập tài khoản thật, chạy Supabase, cắm iPhone hay cài SideStore.

Đây là nhiệm vụ bổ sung độc lập với việc tạo IPA. Giữ nguyên kế hoạch ứng dụng chính, các bản Core/Full, WidgetKit, Scriptable, UsTwo Notify và workflow IPA hiện có. Nếu có UsTwo-Master-Prompt.md, STATUS.md và docs/TRACEABILITY.md, đọc chúng cùng quy định repo trước khi sửa. Nếu tài liệu vắng mặt, dùng yêu cầu trong file này và mã nguồn thực tế. Không cần vấn đáp lại các quyết định sản phẩm.

- Kiểm tra cấu trúc Git, thay đổi chưa commit, target, scheme, SDK, package, XcodeGen, CI và cách khởi tạo dịch vụ. Tận dụng code hiện tại, không ghi đè thay đổi của người dùng. Viết code và chạy kiểm thử ngay sau khi kiểm kê.
- Dùng lại các màn hình, điều hướng, ViewModel và quy tắc nghiệp vụ thật. Chỉ thay nguồn dữ liệu và dịch vụ hệ thống ở nơi cần thiết. Không tạo trang HTML giả iPhone, bộ ảnh có điểm bấm hoặc một bản SwiftUI rời không theo ứng dụng chính. SwiftUI #Preview có thể bổ sung khi hữu ích nhưng không đủ để chạy cả app trên Appetize.
- Bao phủ mọi màn hình đang có. Với tính năng chưa hoàn thiện, xây dựng luồng tương tác cục bộ dùng chung giao diện thật nếu khả thi. Đánh dấu rõ phần còn thiếu, cập nhật khi tích hợp tính năng mới. Không tính màn hình trống, nút vô tác dụng hoặc dữ liệu tĩnh bất biến là hoàn thành.
- Mục tiêu cuối là **UsTwo-Simulator.app.zip**. Đây là gói Simulator để tải lên Appetize. Không đóng gói theo cấu trúc Payload của IPA. Không yêu cầu máy Mac của người dùng, chứng chỉ Apple, UDID hay khóa Appetize cho bước build.

## 2. Tách bản thử khỏi dữ liệu thật

1. Tạo shared scheme **UsTwoPreview**, cấu hình **Preview** và bundle ID riêng ổn định, ví dụ com.example.ustwo.preview được điều chỉnh theo namespace repo. Tên dưới icon là **UsTwo Preview**. Khi dùng XcodeGen, khai báo trong nguồn sinh project. Đảm bảo scheme được commit hoặc sinh tự động trên CI.
2. Kích hoạt Preview bằng cờ biên dịch USTWO_PREVIEW riêng, giới hạn iphonesimulator. Không dùng riêng DEBUG để quyết định chế độ. Tách Mock Services, fixture, tài nguyên demo và bộ điều khiển khỏi target phát hành. Nếu phát hiện cờ Preview trong Core/Full cho iphoneos, CI phải lỗi. Không có công tắc bí mật chuyển app thật sang mock hoặc ngược lại.
3. Dùng dependency injection ở điểm khởi tạo ứng dụng. Tái sử dụng interface có sẵn. Tách dịch vụ xác thực, hồ sơ, chat, media, vị trí, đồng hồ, thông báo và quyền nếu code hiện tại đang gọi trực tiếp từ View. Preview không khởi tạo Supabase thật, APNs, dịch vụ Web Push, analytics, trình tải ảnh riêng tư hoặc worker production, kể cả trong singleton, tác vụ nền và deep link.
4. Dùng một kho trạng thái cục bộ nhất quán cho A và B, ví dụ actor cùng luồng sự kiện AsyncStream. Mỗi vai nhận đúng dữ liệu được phép. Cùng một tin hoặc ảnh phải cập nhật chat, album, widget mô phỏng và số chưa đọc theo cùng ID. Tách dữ liệu riêng, con trỏ đã đọc, tuỳ chọn và phiên hiển thị từng vai.
5. Dữ liệu mẫu có seed cố định, ID ổn định, đồng hồ ảo có thể tăng tốc. Tính ngày tương đối từ thời điểm mở demo. Cung cấp reset nguyên tử, hủy timer và tác vụ cũ, xóa cache demo và nạp lại fixture. Giữ dữ liệu khi chuyển tab hoặc đổi vai trong cùng phiên. Hai phiên trình duyệt Appetize độc lập không tự trao đổi dữ liệu.
6. Chỉ dùng dữ liệu hư cấu và tài sản mẫu gốc hoặc có giấy phép phù hợp, đóng gói sẵn để chạy offline. Không lấy ảnh cá nhân, tin nhắn, GPS thật, URL bucket, thông tin đăng nhập hoặc file cấu hình thật. Dùng bản đồ mẫu tự vẽ nếu thiếu dịch vụ bản đồ. Không yêu cầu cấp quyền thật mới vào được màn hình.

## 3. Trải nghiệm khi mở bản Preview

Mở thẳng Trang chủ ở vai **An (A)** đã ghép với **Bình (B)**. Hai hồ sơ có avatar khác nhau, biệt danh, trạng thái, mức pin, địa điểm giả lập, ngày yêu và sở thích. Hiện nhãn nhỏ “Bản thử · An” có thể bấm. Không thêm tab thứ sáu. Từ mọi luồng chính phải có đường quay lại bảng điều khiển trong tối đa hai thao tác.

**Bảng điều khiển bản thử** gồm:

- **Đổi vai An/Bình** trong một chạm, giữ nguyên dữ liệu và đóng màn hình riêng của vai cũ. Không cho vai B nhìn thấy nháp hoặc ghi chú riêng của A.
- **Tự phản hồi** bật/tắt. Mặc định tắt để thử thủ công hai chiều. Khi bật, người kia phản hồi có độ trễ giả lập ngắn, không gọi AI hay API ngoài. Không tự trả lời trùng sau đổi vai.
- **Đi đến màn hình** theo danh sách route của ứng dụng. Mỗi route mở với dữ liệu hợp lệ, vẫn kiểm tra quyền. Bao gồm cả onboarding, cài đặt, quyền và luồng lỗi ít gặp. Vẫn truy cập được các luồng qua điều hướng thường ngày.
- **Kịch bản** gồm đã ghép, lần đầu, chờ xác nhận, chưa có ảnh, nhiều tin nhắn, mất mạng riêng từng vai, mạng chậm, gửi lỗi một lần, bị từ chối quyền, GPS cũ, pin yếu, ngắt ghép và chế độ tối.
- **Thời gian** gồm +30 giây, +15 phút, +2 giờ, +1 ngày và đặt lại. Dùng chung clock cho tin hẹn giờ, thư, phiên vị trí, trạng thái và phần thưởng. Không đổi đồng hồ hệ điều hành.
- **Khôi phục dữ liệu mẫu** có xác nhận. Có nút quay lại trạng thái đã ghép nếu đang ở onboarding. Không buộc khởi động lại ứng dụng để thử lại.

Tạo tối thiểu 30 tin nhắn với nội dung tiếng Việt tự nhiên, 10 ảnh mẫu khác nhau, 3 bản ghi âm hoặc âm thanh mẫu do dự án tạo, 5 địa điểm giả, 6 kỷ niệm, 3 thư ở trạng thái khác nhau, 4 sự kiện lịch, một phòng, thú cưng và một ván chơi dở. Nội dung mô phỏng đủ đa dạng để thử cuộn dài, chữ dài, ảnh dọc/ngang, không có ảnh và lỗi tải.

## 4. Phạm vi giao diện phải thao tác được

| Nhóm | Kịch bản kiểm tra trên Appetize |
|---|---|
| Khởi tạo và hồ sơ | Đăng nhập thử không cần mật khẩu thật, xác nhận cặp A/B, sửa hồ sơ, đổi avatar, ghi chú riêng, quyền chia sẻ, khóa và thay thiết bị mô phỏng |
| Trang chủ | Vuốt ảnh, bản đồ, kỷ niệm, phòng chung. Chạm ảnh để trả lời. Đổi tâm trạng, chỉnh trang chủ và gửi Nhớ, Ôm, Hôn |
| Bản đồ | Hai avatar di chuyển trên tuyến giả, khoảng cách, pin, lần cập nhật. Mời chia sẻ, chấp nhận, từ chối, 15/30/60 phút, dừng ngoại tuyến và hết hạn |
| Chụp | Máy ảnh thử dùng ảnh/video mẫu làm đầu vào. Đổi camera giả, chụp lại, chú thích, vẽ, sticker, gửi ảnh vào chat hoặc album, cho phép hoặc cấm hiện widget |
| Chat | Gửi và nhận, trả lời, reaction, ghi âm thử, sửa, thu hồi, ghim, tìm kiếm, xem ảnh, đánh dấu đã đọc, hàng đợi offline và retry không trùng |
| Widget và thông báo | Dùng lại mô hình snapshot và nội dung thông báo. Có màn hình mô phỏng WidgetKit, Scriptable và Notify, bấm mở đúng ảnh hoặc tin. Cho thử ghép, từ chối, thu hồi và ảnh chỉ gửi trong chat |
| Tương tác | Nhớ cùng lúc, chạm đồng thời, bảng vẽ, làm hòa, ảnh đôi. Có nút mô phỏng người kia đang nhấn để thử đồng thời trên một màn hình |
| Hai đứa | Album, nhật ký, ghim kỷ niệm, đếm ngày, lịch chung, lời mời, danh sách mong muốn, ghi chép quỹ và tổng kết |
| Thư và quà | Nháp riêng, gửi ngay, hẹn giờ, hủy trước hạn, mở thư theo dịp, hộp thời gian, phiếu quà chỉ dùng một lần |
| Thế giới chung | Trang trí phòng, chăm thú, trồng cây, ghi xu, mua vật phẩm, đồng bộ khi đổi vai |
| Trò chơi | Câu hỏi ngày, caro, kéo búa bao, đố vui, vẽ đoán, thử thách và vòng quay. Không lộ lựa chọn kín trước khi cả hai trả lời |

Liệt kê cả các màn hình con thực tế ngoài bảng trong docs/PREVIEW-COVERAGE.md. Mỗi dòng ghi route, cách đi tới, dữ liệu đầu vào, thao tác, kết quả mong đợi, phần dùng logic thật, phần mô phỏng và test liên quan. Ghi rõ nếu hạng mục phụ thuộc tính năng chưa tồn tại.

Với camera, Face ID, GPS nền, push, màn hình khóa, widget ngoài Home Screen và Scriptable, chỉ mô phỏng luồng trong app nếu dịch vụ không khả dụng. Gắn nhãn “Mô phỏng”. Không suy ra tính năng đã hoạt động trên iPhone hay Web Push, WidgetKit và Scriptable đã được kiểm chứng thật. Giữ bảng kiểm hai iPhone của dự án chính.

## 5. GitHub Actions tự động build iOS Simulator

Tạo workflow riêng **.github/workflows/ios-simulator-preview.yml** cùng scripts/ci/build-simulator-preview.sh, scripts/ci/verify-simulator-preview.sh và scripts/Build-Preview.ps1. Giữ workflow IPA và Companions hiện có. Đặt artifact, thư mục build và concurrency riêng.

- Cho phép workflow_dispatch, tự build khi push nhánh preview/appetize hoặc tag ustwo-preview-*. Không chạy cho mọi thay đổi tài liệu. Có timeout và hủy lượt cũ cùng nhánh khi có thay đổi mới. Quyền tối thiểu contents: read. Không mở repo công khai, không tự mua phút chạy hoặc truy cập secrets của production.
- Chọn runner macOS Apple Silicon tiêu chuẩn được GitHub hỗ trợ. Kiểm tra kiến trúc máy, Xcode, SDK, runtime và iPhone khả dụng bằng xcodebuild, xcrun simctl. Không hardcode UDID, tên iPhone hoặc một phiên bản Xcode chưa xác minh. Ưu tiên iOS 18 nếu có, nếu không chọn bản mới hơn tương thích, ghi lại runtime đã dùng. Giữ deployment target iOS 18.0 nếu dự án cho phép.
- Khôi phục dependency theo lockfile. Sinh project khi cần. Kiểm tra shared scheme, chọn đúng -project hoặc -workspace. Dùng xcodebuild với -scheme UsTwoPreview, -configuration Preview, -sdk iphonesimulator, -destination 'generic/platform=iOS Simulator' và DerivedData riêng. Ưu tiên arm64 Simulator, không loại arm64 trong cấu hình Swift Package hoặc Pods. Không dùng SDK iphoneos, profile hoặc chứng chỉ thiết bị thật. Giữ cơ chế ký cục bộ mặc định cần thiết cho Simulator.
- Lấy TARGET_BUILD_DIR và FULL_PRODUCT_NAME từ build settings đúng target, đúng configuration và SDK. Không chọn file .app đầu tiên tìm được. Xác minh Info.plist, bundle ID Preview, executable, deployment target, asset, fixture và framework. Kiểm tra arm64 bằng lipo và platform IOSSIMULATOR bằng vtool hoặc otool cho executable và binary nhúng. Chỉ thấy arm64 chưa đủ. Không để app test runner, thư mục DerivedData, khóa thật hoặc IPA lẫn vào gói.
- Đóng gói duy nhất thư mục ứng dụng ở cấp đầu ZIP, ví dụ UsTwoPreview.app/Info.plist. Tệp kết quả phải có tên **UsTwo-Simulator.app.zip**. Bảo toàn symlink và quyền thực thi. Không nén thêm thư mục cha, không đặt trong Payload. Ví dụ định hướng dưới đây cần được tích hợp trong script đã xác định APP_PATH và OUT_DIR tuyệt đối, thư mục đầu ra mới và sạch:

```bash
set -euo pipefail
test -f "$APP_PATH/Info.plist"
mkdir -p "$OUT_DIR"
ARCHIVE="$OUT_DIR/UsTwo-Simulator.app.zip"
test ! -e "$ARCHIVE"
(
  cd "$(dirname "$APP_PATH")"
  /usr/bin/zip -qry "$ARCHIVE" "$(basename "$APP_PATH")"
)
unzip -t "$ARCHIVE"
(cd "$OUT_DIR" && shasum -a 256 UsTwo-Simulator.app.zip > SHA256SUMS.txt)
```

- Giải nén lại gói vừa tạo vào thư mục sạch. Kiểm tra cấu trúc và chạy thử **chính .app đã giải nén** bằng simctl bootstatus, install và launch trên một iPhone Simulator tương thích. Kiểm tra không crash và xác nhận có màn hình sẵn sàng bằng UI test hoặc tín hiệu kiểm chứng tương đương. Chỉ có PID chưa đủ. Chạy XCUITest cho hành trình chính. Tách kết quả chạy Simulator của GitHub khỏi kết quả Appetize.
- Xuất artifact **UsTwo-Appetize-<run-id>** gồm UsTwo-Simulator.app.zip, SHA256SUMS.txt, build-info.json và hướng dẫn upload ngắn. Metadata ghi SHA commit, scheme, bundle ID, Xcode, SDK, kiến trúc, minimum iOS và trạng thái smoke test. Để ZIP ứng dụng nguyên vẹn bên trong artifact của GitHub. Artifact kiểm thử riêng chứa ảnh chụp ít nhất năm tab, log lỗi đã lọc bí mật và kết quả test. Lưu 7 ngày hoặc theo giới hạn repo.
- Nếu build xong nhưng thử chạy lỗi, vẫn giữ bằng chứng chẩn đoán, báo FAIL hoặc BLOCKED đúng thực tế và sửa tiếp. Không gắn nhãn sẵn sàng cho Appetize khi kiểm tra gói chưa đạt. Không báo PASS trên Appetize trước khi có phiên chạy thật.

## 6. Từ Windows đến bản tải lên Appetize

Viết script PowerShell thật để người dùng chạy một lệnh từ thư mục dự án:

```powershell
./scripts/Build-Preview.ps1
```

Script phải kiểm tra gh auth status, suy ra repo và ref, xác minh workflow có trên nhánh mặc định để dispatch, tạo request ID để tìm đúng run, theo dõi với timeout và tải đúng artifact theo run ID và commit. Hỗ trợ -RunId để tải lại bản đã build mà không mất thêm phút macOS. Không lấy tùy ý run mới nhất. Khi lỗi, in bước hỏng và liên kết log. Kiểm tra mã thoát của lệnh ngoài.

Dùng gh run download hoặc giải nén lớp artifact bên ngoài nếu tải từ giao diện GitHub. So sánh Get-FileHash SHA256 với SHA256SUMS.txt của **ZIP ứng dụng**, không so với ZIP ngoài. In ra đường dẫn tuyệt đối tới dist/preview/<run-id>/UsTwo-Simulator.app.zip, kết quả kiểm tra, link run và link trang upload. Không giải nén hoặc nén lại .app trên Windows.

**Trách nhiệm của AI.** Nếu repo riêng, quyền ghi và chạy Actions, hạn mức và quy trình dự án đã cho phép, tự thực thi thay đổi trên nhánh được phép, kích hoạt một lần build thật, theo dõi, sửa nguyên nhân lỗi, build lại khi cần và tải artifact. Không đẩy lên nhánh bảo vệ, không tạo repo công khai hoặc tự phát hành. Nếu đang thiếu quyền, hoàn tất code, script và kiểm tra khả dụng, nêu điều kiện cụ thể để chạy tiếp. Không chuyển việc viết workflow cho người dùng.

**Ranh giới Appetize.** Người dùng sẽ tự upload. Không tự gửi app ra dịch vụ ngoài, không cần API token Appetize, không tự tạo liên kết chia sẻ. Tạo docs/APPETIZE-WINDOWS.md hướng dẫn:

1. Lấy đúng UsTwo-Simulator.app.zip từ script hoặc Actions → run → Artifacts. Nếu tải bằng trình duyệt GitHub, chỉ giải nén lớp ngoài. Nếu thấy thư mục .app thì đã giải nén quá sâu.
2. Mở https://appetize.io/upload trên Windows, đăng nhập khi dịch vụ yêu cầu, chọn đúng ZIP ứng dụng rồi tải lên. Dùng phiên bản iOS khả dụng không thấp hơn minimum của build. Giữ riêng đường dẫn chạy, kiểm tra quyền truy cập và hạn mức tài khoản.
3. Mở phiên, chờ Trang chủ hiện vai An. Chọn Chụp → ảnh mẫu → Gửi → đổi vai Bình → mở ảnh → Trả lời → đổi vai An. Kiểm tra tin mới. Thử các tình huống riêng tư và lỗi mạng rồi đặt lại dữ liệu.
4. Khi app không chạy, phân biệt sai cấp ZIP, build nhầm iPhoneOS, framework sai platform, iOS đích quá thấp, thiếu tài nguyên và crash lúc khởi động. Nêu cách lấy log đã lọc thông tin nhạy cảm để xử lý.

## 7. Nghiệm thu, chống hồi quy và bàn giao

| ID | Phép thử bắt buộc | Kết quả cần đạt |
|---|---|---|
| PV01 | Mở lần đầu khi chặn mạng | Vào được Trang chủ, không đòi khóa hay tài khoản thật |
| PV02 | Chuyển qua năm tab, mở màn hình con và quay về | Giao diện thao tác được, giữ trạng thái hợp lý, có đường thoát |
| PV03 | An gửi ảnh, Bình trả lời, An xem | Đúng ảnh, đúng người, một bản ghi và số chưa đọc phù hợp |
| PV04 | An gửi ảnh chỉ chat, tạo nháp và ghi chú riêng | Widget không hiển thị ảnh đó, Bình không xem được nháp hoặc ghi chú |
| PV05 | Ngắt mạng, gửi, thử lại, nối mạng | Hàng đợi và trạng thái lỗi đúng, không gửi trùng |
| PV06 | Tắt vị trí, chuyển vai, tua thời gian | Không thấy điểm đã thu hồi, phiên trực tiếp tự hết hạn |
| PV07 | Gửi thư tương lai, chuyển vai, tua qua hạn | Chưa tới hạn không mở được, tới hạn mở đúng một lần theo quy tắc |
| PV08 | Tắt quyền, thử thông báo, ảnh bị thu hồi và liên kết hỏng | Chỉ hiện nội dung hợp lệ, có thể trở lại ứng dụng an toàn |
| PV09 | Thử phòng, thú, xu, trò chơi và đáp án kín | Hai vai thống nhất tiến độ, không nhân đôi xu hoặc lộ đáp án sớm |
| PV10 | Reset trong khi chờ trả lời tự động | Trở về seed ban đầu, không còn sự kiện cũ chạy muộn |
| PV11 | Build sạch, giải nén ZIP và chạy Simulator | Đạt kiểm tra platform, cấu trúc, khởi động và tương tác cơ bản |
| PV12 | Kiểm tra Core/Full và cấu hình Preview | IPA thật không có menu, fixture hoặc cờ Preview. Bản thử không gọi backend thật |
| PV13 | Tải bằng PowerShell và thử checksum sai | Đúng commit, đúng đường dẫn, từ chối file sai và trả mã lỗi |
| PV14 | Chạy trên Appetize sau khi chủ dự án tải lên | Ghi riêng kết quả thật, để NOT RUN nếu chưa có phiên xác minh |

Viết unit test cho trạng thái, quyền, đồng hồ và retry. Tạo XCUITest hoặc kiểm thử tương đương cho điều hướng và luồng hai vai. Kiểm tra màn hình nhỏ, bàn phím tiếng Việt, chế độ tối, chữ lớn. Không kiểm thử bằng cách chụp ảnh tĩnh rồi đánh dấu toàn bộ luồng đạt.

Cập nhật STATUS.md và docs/PREVIEW-COVERAGE.md. Trong báo cáo cuối, nêu đường dẫn ZIP chính xác để tải lên, SHA-256, commit, URL workflow run, ảnh màn hình, kết quả từng nhóm test, màn hình còn thiếu và phần chỉ mô phỏng. Nếu có giới hạn môi trường, phân biệt rõ đã viết mã, đã build, đã chạy trên Simulator và đã chạy trên Appetize.

**Tài liệu đối chiếu khi thực hiện**

- [Appetize • Chuẩn gói iOS Simulator](https://docs.appetize.io/platform/app-management/uploading-apps/ios)
- [Appetize • Upload ứng dụng](https://docs.appetize.io/platform/app-management/uploading-apps) · [Quyền chia sẻ](https://docs.appetize.io/platform/sharing-apps)
- [GitHub • Runner macOS](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) · [Kích hoạt workflow](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow) · [Tải artifact](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)

**Bắt đầu ngay.** Kiểm tra mã nguồn, triển khai Preview xuyên suốt từ giao diện tới dữ liệu, thiết lập CI, tự kiểm chứng và bàn giao ZIP trong phạm vi môi trường cho phép. Không dừng ở bản kế hoạch hay bản YAML chưa chạy.
