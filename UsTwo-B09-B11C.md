# Antigravity · UsTwo · Sửa địa điểm và quản lý ảnh B09–B11C

Hãy trực tiếp triển khai trên nhánh hiện tại của ứng dụng iOS SwiftUI và Supabase. Sửa lỗi còn tái hiện, cập nhật migration nếu cần, hoàn thiện Preview Mode, chạy kiểm thử và bàn giao bằng chứng. Không kết thúc ở bước phân tích hoặc dựng UI tĩnh. Giữ thay đổi của người dùng, không tự deploy production hay dùng dữ liệu cá nhân để kiểm thử.

## 1. Tài liệu và nguyên tắc tích hợp

- Mở 01-B09-B11.png theo thứ tự trái sang phải là Sửa địa điểm, Xác nhận gỡ, Chọn ảnh. Mở 02-B11A-B11C.png theo thứ tự Quản lý ảnh, Xem toàn màn hình, Lưu thay đổi khi một ảnh lỗi. Dựng control thật, không nhúng ảnh mockup vào app.
- Đọc 03-Tham-chieu-B06-B08.md nếu có. Chỉ dùng để đối chiếu luồng, hợp đồng dữ liệu và giao diện đã chốt. Không chạy lại toàn bộ công việc B06–B08. Nếu phần nhiều ảnh chưa có, triển khai đủ nền tảng dùng chung để sáu màn chạy thật. Nếu đã có, mở rộng đúng model, gateway, migration và store hiện hữu. Không sinh thêm bảng, RPC hoặc màn hình trùng chức năng.
- Kiểm tra AlbumAndMemoryMapView.swift trong ios/UsTwo/Features/Us/Memories, MemoryPinItem, SupabaseBackendGateway.swift, BackendGateway, mock, preview, cache, map bridge, schema, storage policies, RPC và reaper. Đọc các migration liên quan memory_pins, media, update_memory_pin_media và finalize_attached_media_on_write. File có thể đã tách, hãy tìm theo symbol. Phân biệt lỗi còn tái hiện, đã sửa và chưa kiểm chứng.
- Chỉ thay đổi phạm vi địa điểm kỷ niệm. Giữ nguyên chính sách chia sẻ vị trí và luồng M04–M07, tab Ảnh, các mục đã lưu, widget, chat, camera và deep link hiện tại. Không tự tạo Moment hoặc tin nhắn khi gắn ảnh. “Đã đến / Muốn đi” là thuộc tính chuyến đi, không phải trạng thái cá nhân.
- Hai thành viên đang ghép đôi có thể cùng quản lý ghim. Mỗi ghim có 0–10 ảnh tính cả bìa theo cấu hình chung. Không cắt dữ liệu cũ vượt giới hạn. Khi có ảnh, vị trí 0 là bìa. Đặt bìa mới đưa ảnh đó lên đầu, bảo toàn thứ tự tương đối của phần còn lại.

## 2. Điều hướng và bản nháp

| Nguồn | Thao tác | Đích và kết quả |
|---|---|---|
| B08 chi tiết | … → Sửa địa điểm | B09 nạp snapshot mới nhất theo pinId |
| B08 | … → Gỡ địa điểm | Alert B10 nằm trên B08 |
| B07/B09 | + hoặc Quản lý ảnh | B11 hoặc B11A, trả kết quả về bản nháp |
| B08 | + hoặc … → Quản lý ảnh | Mở B11 hoặc B11A trực tiếp, tạo phiên sửa ảnh giữ nguyên metadata |
| B11A | Thêm ảnh | B11 mở trên phiên quản lý, quay lại đúng vị trí |
| B08/B09/B11A | Chạm ảnh lớn hoặc ảnh trong danh sách quản lý | B11B mở theo ID ảnh, đóng về đúng nơi |
| B07/B09 | Lưu | Kiểm tra dữ liệu, mở B11C nếu có tải ảnh, trả kết quả sau commit |
| B11/B11A mở trực tiếp từ B08 | Thêm N ảnh hoặc Xong | Ghi thay đổi ảnh qua cùng pipeline, đóng về B08 khi thành công |

Một phiên sửa có snapshot gốc bất biến, revision, ID cặp và tài khoản, danh sách ảnh có thứ tự, trường đã thay đổi, ID ảnh đang xem, tác vụ đang chạy. Mỗi ảnh có localID ổn định xuyên suốt lúc nhận mediaId. Không dùng vị trí mảng làm identity. Phân biệt gallery chưa tải với gallery rỗng. Không cho lưu mảng rỗng chỉ vì tải thất bại.

Màn con lấy checkpoint khi mở. Hủy chỉ hoàn tác phần sửa trong màn đó. Xong ở màn con cập nhật bản nháp cha. Chỉ lớp sở hữu phiên mới commit. Ví dụ B09 đã sửa tên, B11A đã đổi bìa, B11 chọn hai ảnh rồi Hủy thì tên và bìa vừa chỉnh vẫn còn. Hủy B09 sau đó phải khôi phục bản trên server. Không tự ghi dữ liệu trong onDisappear. Dùng một router điều khiển sheet, alert và fullScreenCover để tránh hiện hai modal cùng lúc.

## 3. Phong cách và khả năng sử dụng

Mốc iPhone XS 375 × 812 pt. Light only. Ưu tiên UsTwoTheme, nền #FFFCFA, màu chính #800F2F, chữ #261B19, phụ #746762, vùng nhập #F4EEEB, kẻ #E7DEDA. Nút gỡ dùng destructive của iOS. Tiêu đề serif có dấu tiếng Việt 28–32 pt, tiêu đề sheet 18–20 pt, nội dung SF Pro 16–17 pt, phụ 13–14 pt. Lề 16, nhịp 4/8/12/16/24, góc ảnh 10–12, CTA 50–52, vùng chạm tối thiểu 44 pt. Giữ safe area, footer tránh bàn phím, không vẽ lại thanh hệ thống. Hỗ trợ Dynamic Type, VoiceOver, tăng tương phản, Reduce Motion. Sheet và alert hệ thống, đổi lựa chọn 150 ms, đổi bìa 200 ms, kéo thả spring nhẹ, rung lúc thả và chỉ báo thành công sau xác nhận máy chủ.

## 4. B09 · Sửa địa điểm

- Sheet lớn có thanh kéo, Hủy / Sửa địa điểm / Lưu cố định. Khi tải hiện skeleton ảnh bìa, dải ảnh và các trường, lỗi cho thử lại. Không điền mặc định thay nội dung chưa tải.
- Ảnh bìa panorama cao khoảng 125 pt, nhãn “Ảnh bìa” trên nền mờ. Tiếp theo “4/10 ảnh” và “Quản lý ảnh”, dải thumbnail 60–68 pt, viền chọn 2 pt và ô +. Chạm thumbnail để xem, không đổi bìa. Khi xem ảnh phụ không gắn nhãn bìa lên ảnh đó. Không ảnh cho “Thêm ảnh”, vẫn lưu được. Đủ 10 ảnh thì ẩn + và giải thích giới hạn.
- Tên bắt buộc 1–100 ký tự sau trim. Hai lựa chọn Đã đến và Muốn đi tương ứng visited, planned. Ngày đến cho phép quá khứ đến hôm nay theo lịch của cặp. Chuyển sang planned ẩn ngày và gửi NULL, đổi lại trước khi lưu khôi phục ngày nháp. Giữ ngày cũ chưa biết nếu chỉ sửa ảnh. Ghi chú nhiều dòng tối đa 500 ký tự, xóa hết gửi NULL. Đồng bộ giới hạn với DB và xử lý dấu tiếng Việt.
- Nạp địa chỉ và tọa độ có sẵn. Tìm từ hai ký tự, debounce 350 ms, hủy request cũ và bỏ kết quả về muộn. Chọn gợi ý không tự xóa tọa độ. Khi gõ địa chỉ thay thế phải chọn lại vị trí hoặc hoàn tác. Dùng vị trí hiện tại khi bấm, nếu thiếu quyền vẫn chọn tay được. Cho kéo ghim, reverse geocode, hiển thị tọa độ khi không có địa chỉ. Không thay tọa độ thật bằng tâm bản đồ. Vĩ độ và kinh độ hữu hạn trong miền hợp lệ.
- Lưu chỉ bật khi thay đổi hợp lệ, phiên còn hiệu lực và chưa lưu. Lỗi ở trường nào hiện tại trường đó, cuộn tới lỗi đầu. Hủy hoặc kéo đóng khi có thay đổi hỏi “Bỏ thay đổi?” với “Tiếp tục sửa” và “Bỏ thay đổi”. Lỗi mạng giữ nguyên bản nháp. Sau thành công B08 cập nhật ảnh, ngày, ghi chú và chỉ đường. B06 cập nhật marker, dòng, bộ lọc và số ảnh, giữ camera và vị trí cuộn nếu còn phù hợp.

## 5. B10 · Gỡ địa điểm

Hiện alert hệ thống trên B08 làm mờ. Tiêu đề lấy tên mới nhất “Gỡ Hồ Tây khỏi bản đồ?”. Nội dung “Ảnh gốc trong Album và thư viện iPhone vẫn được giữ lại.” Hủy mặc định an toàn. Gỡ màu đỏ chỉ xóa ghim và liên kết của ghim cho cả hai người. Phân biệt rõ với “Gỡ khỏi địa điểm” của một ảnh.

Sau xác nhận, khóa thao tác lặp, hiện “Đang gỡ…” trên B08. Kiểm tra membership, pinId và expectedRevision trong giao dịch. Nếu đối phương vừa thêm ảnh hoặc đổi tên, tải lại rồi yêu cầu xác nhận mới. Nếu đã bị gỡ, báo “Địa điểm này đã được gỡ” và trở về B06. Nếu mất quyền thì đóng nội dung riêng tư, không suy luận là đã xóa. Nếu lỗi mạng giữ B08 và cho thử lại. Chỉ báo thành công khi server xác nhận đúng ID. Sau đó gỡ marker, selection, liên kết và cache riêng của ghim trên cả hai máy. Không xóa media gốc hoặc cache đang được nội dung khác sử dụng.

## 6. B11 · Chọn thêm ảnh

- Sheet “Thêm ảnh”, Hủy, segmented Album chung / iPhone. Album chung lưới 3 cột, gap 4–6 pt, nhóm ngày theo lịch chung, mới trước, phân trang ổn định không dừng ở 12 ảnh. Lazy load thumbnail. Chỉ nhận ảnh cùng cặp, đã sẵn sàng và được phép xem, không ảnh một lần, nội dung bị thu hồi, khóa, video hoặc ảnh riêng ngoài Album. Ảnh đã gắn đánh dấu “Đã thêm” và khóa chọn lại.
- iPhone mở PhotosPicker hệ thống lọc ảnh, không giả lập lưới Photos hoặc xin quyền rộng. Hủy picker trả lại lựa chọn trước đó. Giữ lựa chọn qua đổi nguồn, hỗ trợ nhiều lượt, không tự bật lại picker khi quay về. Ảnh iCloud đang lấy có trạng thái chờ, hủy và thử lại. Nếu không đọc được ảnh, cho chọn lại hoặc gỡ khỏi lựa chọn.
- Chạm để đánh số theo thứ tự chọn. Bỏ chọn đánh lại số liên tục. Không trùng mediaId hoặc localIdentifier khả dụng. Lựa chọn mới nối sau ảnh cũ, giữ bìa. Footer cố định “Đã chọn 2 ảnh” và “6/10 ảnh” khi có 4 ảnh cũ. Nút “Thêm 2 ảnh” thay theo số thực, khóa khi chưa chọn. Tính dung lượng từ bản nháp hiện tại, không cộng lại ảnh đã gỡ. Đủ chỗ thì vẫn cho bỏ chọn. Không âm thầm bỏ ảnh vượt giới hạn.
- Rỗng cho “Album chưa có ảnh” và “Chọn từ iPhone”. Mất mạng giữ lựa chọn, hiện Thử lại ở phần lỗi. Nếu đối phương vừa thêm ảnh làm vượt giới hạn, giữ lựa chọn để người dùng tự giảm.

## 7. B11A · Quản lý ảnh

Hủy / Quản lý ảnh / Xong, tên địa điểm, số ảnh và bìa lớn. Bìa đứng đầu cố định, có menu xem và gỡ. Mỗi ảnh phụ có thumbnail 76–86 pt, “Ảnh 2”, “Đặt làm ảnh bìa”, menu … và tay nắm kéo. Menu có Xem ảnh, Di chuyển lên/xuống, Gỡ khỏi địa điểm. Không để gesture kéo chiếm nút bấm. Đổi bìa làm ảnh cũ thành ảnh phụ, không tạo bản sao. Kéo chỉ đổi thứ tự các ảnh phụ, có VoiceOver actions tương đương. Nút “Thêm ảnh” mở B11.

Gỡ ảnh chỉ sửa bản nháp, có Hoàn tác khôi phục đúng vị trí và bìa. Gỡ bìa đôn ảnh kế tiếp. Gỡ ảnh cuối vẫn giữ địa điểm. Khi không còn ảnh hiển thị “Thêm ảnh đầu tiên”. Với ghim chưa đặt tên dùng “Địa điểm mới”. Hủy trả lại checkpoint, Xong theo quy tắc mục 2.

## 8. B11B · Xem toàn màn hình

Mở trang theo ID, ví dụ ảnh 3/4. Ưu tiên aspectFit toàn ảnh, nền trung tính phía sau, không crop ép ảnh đứng hoặc ngang. X, bộ đếm, menu … trên nền mờ có tương phản, dải ảnh nhỏ bên dưới tự cuộn theo trang. Chạm một lần ẩn/hiện điều khiển, chạm đôi zoom rồi reset, pinch và pan. Chỉ chuyển trang hoặc vuốt xuống đóng khi ở mức zoom gốc. X luôn có đường truy cập bằng VoiceOver. Giữ đúng trang khi đóng. Duyệt ảnh không ghi DB.

Chỉ hiển thị thao tác sửa khi có phiên sửa hợp lệ. Từ B08 mở quản lý qua menu thay vì tự đổi bìa ngay. Dùng thumbnail trước, tải bản đầy đủ trang hiện tại và tối đa hai trang lân cận. Hủy tác vụ cũ khi đổi ảnh. Lỗi có “Thử lại”, vẫn vuốt được. Nếu ảnh đang xem bị gỡ, chuyển ảnh kế tiếp, nếu hết thì đóng viewer. Không để ảnh đã thu hồi tồn tại trên màn.

## 9. B11C · Tiến trình và khôi phục khi lỗi

- Tiêu đề “Lưu thay đổi”, tên địa điểm, số ảnh đang thêm. Mỗi dòng có thumbnail, số thứ tự dự kiến, trạng thái và thao tác riêng. Dùng các bước Chờ → Đang lấy ảnh → Đang xử lý → Đang tải lên → Đã tải lên. Ảnh Album có mediaId hợp lệ chỉ kiểm tra liên kết, không upload lại. Khi tất cả sẵn sàng chuyển “Đang lưu địa điểm…”. Chỉ hiện phần trăm khi đo được byte thực.
- Ví dụ 4 ảnh cũ + 2 ảnh iPhone mới. Ảnh 5 đã tải lên, ảnh 6 mất kết nối. Hiện “4 ảnh cũ vẫn được giữ nguyên”, “Thử lại” ở ảnh 6, “Thử lại 1 ảnh” và “Quay lại chỉnh sửa”. Không gọi commit thiếu ảnh 6. Hai nút thử lại dùng chung tác vụ, không chạy trùng. Quay lại giữ ảnh 5 đã upload và bản nháp. Nếu người dùng chủ động bỏ ảnh lỗi, lưu lại danh sách đã chỉnh. Ảnh 5 chỉ xuất hiện trên máy kia sau khi giao dịch thành công.
- Đọc và nén ngoài main thread, tối đa 2 tác vụ ảnh lớn đồng thời. Dùng CameraMediaProcessor hoặc pipeline hiện hữu, sửa orientation, loại EXIF nhạy cảm, tạo JPEG và thumbnail. Không giữ 10 bản gốc trong RAM. Giữ thứ tự lựa chọn độc lập thời gian hoàn tất.
- Trong gateway tham chiếu, reserveAndUploadMedia gọi reserve_media rồi upload file chính và thumbnail vào ustwo-media với upsert false, cuối cùng mới trả UUID. Tạo checkpoint ngay khi reserve thành công, lưu mediaId và trạng thái từng file trước bước tiếp. Khi thumbnail lỗi chỉ upload phần thiếu sau xác minh. Timeout không đồng nghĩa thất bại. Đối chiếu object đã tồn tại qua luồng backend đáng tin cậy, không tự ghi đè, không coi mọi lỗi trùng đường dẫn là thành công. Reservation hết hạn mới cấp lại. Giữ API gọi cũ của các module khác qua adapter.
- Phân biệt lỗi ảnh, lỗi ghi DB và chưa rõ kết quả. Lỗi DB sau khi tất cả ảnh đã lên hiển thị “Thử lưu lại”, không tải ảnh lần hai. Khóa đóng khi đang commit, đặt timeout hữu hạn và cho “Kiểm tra kết quả” khi chưa rõ, đối chiếu operationId trước khi thử lại. Trước commit cho dừng và quay về sửa. Khi app bị nền hoặc khởi động lại, lưu checkpoint tối thiểu theo tài khoản và cặp trong vùng dữ liệu được bảo vệ, không lưu token hay log ảnh. Nếu file tạm hết hạn, yêu cầu chọn lại đúng ảnh. Hủy bản nháp thì dọn tệp tạm, chỉ thu hồi reservation mới không được tham chiếu sau khi kiểm tra server.

## 10. Sửa lỗi và đồng bộ dữ liệu

Các mốc sau thuộc bản source tham chiếu, phải đọc nhánh thật trước khi sửa.

| Điểm cần kiểm tra | Đích cần đạt |
|---|---|
| AlbumAndMemoryMapView.swift khoảng 875–1157, pin, displayPin, fullPhotoData và uploadNewPinPhoto | Một store chuẩn theo pinId. Loại bỏ việc upload ảnh đơn ghi đè bìa rồi sửa tên bằng snapshot cũ. Guard kết quả async theo đúng photoID, revision, couple và generation. |
| saveEditedMeta, addMemoryPin dùng upsert với created_by của người đang sửa | Tách insert và update. Không đổi tác giả hoặc cặp khi đối phương sửa. Gửi explicit NULL cho note, address hoặc visited_date cần xóa, giữ nguyên trường không sửa. |
| deleteMemoryPin dùng delete theo id | Xác nhận kết quả server, không báo thành công giả khi 0 dòng do RLS, xử lý xung đột và request lặp. |
| commitPin gọi onSave rồi dismiss, nhánh đọc ảnh dùng try?, env.moments.prefix(12) | Chờ async throws thành công trước khi đóng, báo lỗi decode và upload từng mục, bỏ giới hạn 12. |
| reloadMemoryPinsAndPhotos, pinPhotoDataById, fetchMediaData | Không đổi lỗi thành danh sách trống, cache theo coupleId + mediaId + kích thước. Chỉ tải thumbnail cho lưới và ghim. Đổi bìa làm mới cả WebMap và Preview. |

### Supabase

1. Nếu thiếu mô hình nhiều ảnh, thêm migration mới tương thích B06–B08. Dùng memory_pin_photos(pin_id, media_id, position, added_by, created_at), FK ghim cascade xóa liên kết, khóa chính ghim + media, unique ghim + position có thể hoãn để sắp xếp, index media_id. Giữ memory_pins.media_id đồng bộ bìa hoặc NULL. Backfill bìa cũ một lần, không nhân bản. Bảo toàn timestamp cũ, dùng ngày lịch ổn định khi đổi múi giờ. Không sửa migration lịch sử.
2. RPC giao dịch nhận pinId, expectedRevision, operationId ổn định cho cùng yêu cầu, metadata thay đổi và thứ tự mediaId. Kiểm tra auth.uid, pin thật, thành viên active, quyền ảnh ở server. Chặn ngoài cặp, ảnh một lần, video, ảnh bị khóa hoặc không thuộc nguồn được phép. Xác minh object upload hoàn tất trước khi chuyển reservation hợp lệ của người gọi thành ready cho từng ảnh phụ, không chỉ bìa. Kiểm tra giới hạn, không trùng, thứ tự liên tục. Khóa dòng, kiểm tra revision, diff liên kết giữ added_by, cập nhật bìa, tăng revision một lần và trả snapshot. Giao dịch lỗi rollback toàn bộ DB. Storage dọn riêng. Retry cùng operationId và payload trả lại kết quả trước đó, không tạo ảnh lặp. Bản nháp đã đổi dùng operationId mới sau khi đối chiếu lần cũ.
3. Bật RLS cho bảng mới, kiểm tra Storage và RPC cũ update_memory_pin_media, chặn ghi trực tiếp phá tính nhất quán. Nếu dùng SECURITY DEFINER giới hạn quyền gọi, search_path cố định, kiểm tra quyền trong hàm. Không đưa service_role vào app. Kiểm tra reaper không dọn ảnh phụ hợp lệ. Xóa ghim không xóa media gốc. Có kế hoạch nâng cấp hai máy và rollback bảo toàn ảnh nếu client cũ chỉ hiểu một bìa.
4. Dùng cơ chế đồng bộ hiện hữu, kiểm tra subscription bản ghi cha và sự kiện xóa. Re-fetch sau reconnect, foreground hoặc event mới, bỏ phản hồi cũ. Khi chỉ nối ảnh có thể hợp nhất hai lượt thêm không trùng nếu còn chỗ. Nếu xung đột đổi bìa, gỡ ảnh hoặc cùng sửa nội dung thì giữ bản nháp và cho xem bản mới trước khi áp lại. Không tự hồi sinh ghim đã bị xóa. Đăng xuất, ngắt cặp hoặc đổi tài khoản phải dừng tác vụ, xóa cache và checkpoint nhạy cảm, đóng viewer. Không gán phản hồi của cặp cũ sang cặp mới.

## 11. Nghiệm thu

Dùng fixture hai tài khoản cùng cặp và một tài khoản ngoài cặp. Hồ Tây ngày 14/12/2026, ảnh xe đạp, cà phê, hai người đi bộ, hoàng hôn. Ảnh mới là nắm tay và cửa sổ quán. Dùng dữ liệu thử được phép. Cấu hình Preview/Appetize cho cả thành công, rỗng, lỗi và xung đột, không truy cập production.

| ID | Kịch bản và tiêu chí |
|---|---|
| 01 | Sửa tên trên máy B sau khi A đổi bìa, tác giả, bìa và ảnh phụ vẫn đúng sau reload. |
| 02 | Ngày quá khứ, chuyển planned, xóa ghi chú, địa chỉ tìm liên tục và GPS bị từ chối. Không giữ ngày hoặc tọa độ sai. |
| 03 | Hủy theo từng cấp B11 → B11A → B09. Mỗi cấp khôi phục đúng checkpoint, không ghi server sớm. |
| 04 | Chọn từ hai nguồn, hai lượt, ảnh ngoài 12 mục đầu, bỏ chọn, trùng, 9+1, 10+1. Thứ tự và số đếm chính xác. |
| 05 | 0, 1, 4, 10 ảnh. Đặt bìa, kéo, gỡ, hoàn tác, gỡ hết. B06 và B08 khớp sau lưu. |
| 06 | Viewer mở ảnh 3, zoom, vuốt, đóng. Ảnh bị gỡ từ xa không gây crash hay hiển thị lại ảnh cũ. |
| 07 | Ảnh 5 thành công, 6 rớt mạng. Thử lại chỉ ảnh 6. Hai máy thấy 6 ảnh sau commit, không có trạng thái trung gian 5 ảnh. |
| 08 | File chính xong, thumbnail lỗi. Retry không tạo thêm reservation hợp lệ thứ hai và không tải trùng file chính. |
| 09 | DB từ chối, timeout sau commit, bấm Lưu hai lần, khởi động lại. Không mất draft hay ghi hai revision cho cùng yêu cầu. |
| 10 | B10 hủy, gỡ thành công, 0 dòng, mất quyền, ghim khác dùng chung media. Ảnh nguồn vẫn truy cập đúng quyền. |
| 11 | Hai máy thêm đồng thời, đổi bìa xung đột, một máy xóa khi máy kia sửa. Không mất cập nhật âm thầm. |
| 12 | Thử anon, ngoài cặp, đã ngắt cặp, media khóa hoặc một lần, RPC cũ và Storage. Truy cập trái quyền bị từ chối. |
| 13 | Nâng cấp ghim cũ không ảnh và một ảnh, chạy lại backfill, chạy reaper, mở lại app. Không mất ảnh, không sai ngày. |
| 14 | iPhone XS, chữ lớn, VoiceOver, Reduce Motion, ảnh iCloud lỗi, bàn phím, thiếu mạng. Không che CTA, mọi thao tác có đường thay thế. |

Chạy Swift tests, migration/RLS trên DB test, UI tests và build theo workflow hiện có. Windows không có Mac thì sử dụng GitHub Actions macOS hiện có cho Simulator/Appetize và IPA SideStore khi có quyền, không thay đổi signing hoặc secrets ngoài phạm vi. Không tự phát hành. Phân biệt test giả lập và test thật trên hai máy.

Bàn giao danh sách file, lỗi xác nhận và bản sửa, migration cùng thứ tự triển khai/rollback, screenshot sáu màn, log build và bảng 01–14 với PASS/FAIL/BLOCKED kèm bằng chứng. Thiếu quyền hoặc môi trường thì ghi lý do chính xác, tiếp tục các phần độc lập. Không khai hoàn tất khi mới dựng Preview.
