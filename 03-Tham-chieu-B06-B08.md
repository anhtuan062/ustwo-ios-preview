# Antigravity · UsTwo iOS · B06–B08 · Bản đồ kỷ niệm nhiều ảnh

Hãy trực tiếp sửa dự án SwiftUI và Supabase trong workspace, thêm migration, test và preview. Đọc toàn bộ yêu cầu rồi thực hiện đến khi có kết quả kiểm chứng. Không dừng ở kế hoạch. Giữ thay đổi chưa commit của người dùng, không tự deploy production, không dùng dữ liệu thật để test.

Mở 01-Goc.png để xem bố cục ban đầu, 02-Nhieu-Anh.png là mẫu ưu tiên khi khác biệt. Ba cột trái, giữa, phải lần lượt là B06, B07, B08. Dựng thành control SwiftUI và bản đồ thật. Không nhúng screenshot, chép địa chỉ mẫu hay dùng tọa độ trên hình làm dữ liệu thực. Phần chữ dưới đây quyết định hành vi kể cả khi hình không thể hiện.

## 1. Khảo sát và giới hạn thay đổi

- Đối chiếu nhánh hiện tại với các mốc dưới đây. Nếu file đã đổi tên, tìm theo symbol. Ghi lại chênh lệch và chỉ sửa lỗi còn tồn tại. Tái sử dụng UsTwoTheme, gateway, cache, coordinator, auth, haptic và cơ chế đồng bộ của app.
- Tìm ios/UsTwo/Features/Us/Memories/AlbumAndMemoryMapView.swift, MemoryPinItem, VietnamMemoryPinsWebMapView, BackendGateway và các implementation thật, mock, preview. Đọc ios/UsTwo/Core/Network/SupabaseBackendGateway.swift phần fetchMemoryPins, addMemoryPin, updateMemoryPinMedia, deleteMemoryPin, reserveAndUploadMedia. Kiểm tra migration kết thúc 000006, 000013, 000016–000018 và mọi thay đổi mới hơn, RLS, storage, tác vụ dọn media, realtime.
- Giữ lối Hai đứa → Album ảnh → Địa điểm, B01–B05, Đã lưu nếu đã có, dấu + ở Ảnh vẫn mở Ảnh đôi. Trong Địa điểm dấu + mở B07. Tích hợp chỉnh sửa B09, gỡ ghim B10 và chọn ảnh B11 vào cùng luồng. Giữ các deep link hiện có.
- Tách khỏi bản đồ theo dõi, geofence, địa điểm quen thuộc, quyền chia sẻ vị trí. Không đổi policy vị trí, không tự ghi vị trí hai người. Không khôi phục trạng thái cá nhân, phòng chung, pet, cây, chụp đáp hoặc gửi sang Chat. Không tạo Moment mới khi thêm ảnh vào ghim. Chỉ giao diện sáng.
- Mỗi địa điểm có 0–10 ảnh dùng chung, 1 ảnh bìa nếu có ảnh. 10 là mức đề xuất cấu hình tập trung, tính cả bìa, không phải giới hạn của mockup. Nếu dữ liệu cũ nhiều hơn, tuyệt đối không cắt bớt. Hai thành viên đang ghép đôi đều có thể bổ sung ảnh sau khi lưu.

## 2. Ngôn ngữ hình ảnh

Mốc 375 × 812 pt iPhone XS, co giãn trên máy nhỏ và lớn. Nền #FFFCFA, nhấn #800F2F, chữ #261B19, phụ #746762, input #F4EEEB, kẻ #E7DEDA. Ưu tiên token tương ứng hiện có. Serif hệ thống hỗ trợ tiếng Việt 29–33 pt semibold cho tiêu đề, sheet 18–20 pt, SF Pro 16–17 pt nội dung, 13–14 pt metadata. Lề ngang 16 pt, nhịp 4/8/12/16/24, góc ảnh 10–14, nút chính cao 50–52, vùng chạm ít nhất 44 × 44. Giữ safe area, không vẽ thanh hệ thống giả. Không có khung lồng nhau hoặc gradient trang trí. Dùng nền mờ cục bộ dưới chữ trên ảnh để bảo đảm tương phản.

Dùng Dynamic Type, VoiceOver, thứ tự focus hợp lý, thông báo lỗi có chữ. Cỡ chữ lớn cho xuống dòng và chuyển metadata xuống hàng sau. Mọi thao tác kéo có phương án bằng nút. Chuyển chọn 160 ms ease-out, đổi ảnh 180–220 ms, camera bản đồ 280–350 ms, sheet theo hệ thống. Reduce Motion dùng đổi tức thời hoặc fade. Haptic nhẹ khi chọn ghim, success chỉ sau commit, tránh rung lặp khi cuộn.

## 3. B06 · Bản đồ và danh sách

1. Back và + ở hai đầu, tiêu đề “Album ảnh”. Segmented “Ảnh / Địa điểm” cao 36–38 pt, mục chọn đỏ rượu chữ trắng. Nhớ bộ lọc, vị trí cuộn và camera khi quay lại.
2. Bản đồ rộng tràn ngang, khoảng 36–41% chiều cao khả dụng, ưu tiên để thấy ít nhất hai dòng ở cỡ chữ chuẩn. Bản production giữ provider hiện tại nếu hoạt động. Preview dùng MapKit hoặc fixture offline. Không để màn trắng khi thiếu key, mạng lỗi hoặc web map chưa sẵn sàng. Vẫn cho xem và mở danh sách. Giữ attribution của provider.
3. Ghim ảnh bìa 42–48 pt, viền trắng, đuôi nhỏ. Ghim chọn viền đỏ rượu. Ghim không ảnh dùng biểu tượng bookmark hoặc map pin. Tọa độ trùng hoặc nhiều ghim gần nhau thì gom cụm có số lượng. Chạm cụm zoom tới nhóm, nếu cùng vị trí ở mức zoom cuối mở danh sách nhóm. Không gửi ảnh gốc, URL riêng tư hoặc toàn bộ thư viện vào web map. Chỉ dùng thumbnail bìa đã thu nhỏ. Truyền payload qua encoder an toàn. Validate ID callback trong tập đang hiển thị.
4. Dưới map là ba tab gạch chân “Tất cả / Đã đến / Muốn đi”. Giá trị all chỉ dùng phía UI, visited và planned giữ nguyên ở backend. Lọc đồng thời marker, cụm và danh sách. Bỏ chọn ghim khi nó ra khỏi bộ lọc. Giữ thông tin số lượng trong nhãn truy cập.
5. Thay dải thẻ ngang bằng danh sách dọc. Mỗi dòng cao tối thiểu 72 pt, ảnh bìa 56–60 pt, tên đậm, ngày đến nếu có và biểu tượng photo.on.rectangle kèm “4 ảnh”, nhãn trạng thái và chevron. Không lấy ngày tạo thay ngày đến. Ghim planned chưa có ngày chỉ hiện metadata phù hợp. Giữ thứ tự created_at giảm dần và id để phân trang ổn định.
6. Chạm ghim lần đầu chọn và cuộn dòng vào vùng nhìn thấy. Chạm lại hoặc chạm dòng mở B08 sau khi đồng bộ selection và camera. Khi vuốt danh sách dừng có thể cập nhật highlight, không tự mở sheet, không giật camera khi đang kéo bản đồ. Chặn vòng lặp scroll–selection. Kéo danh sách xuống khi ở đầu để mở rộng map, có nút thu/phóng cho VoiceOver. Giữ bộ lọc khi thu về.
7. Tải lần đầu dùng placeholder bản đồ và ba hàng skeleton. Chưa có dữ liệu hiện “Chưa có địa điểm nào” và “Thêm địa điểm”. Lọc trống cho “Xem tất cả”. Lỗi tải giữ dữ liệu gần nhất của đúng cặp, kèm “Chưa cập nhật được địa điểm” và “Thử lại”. Không biến lỗi thành danh sách rỗng.

## 4. B07 · Thêm địa điểm và B09 chỉnh sửa

- Mở sheet lớn có drag handle, toolbar cố định “Hủy / Thêm địa điểm / Lưu”. Nội dung cuộn tránh bàn phím. Hủy hoặc vuốt đóng khi đã sửa phải hỏi “Bỏ thay đổi?” với “Tiếp tục sửa” và “Bỏ thay đổi”. Chặn đóng khi commit chưa rõ kết quả, có phục hồi khi timeout.
- Đầu sheet là ảnh xem trước rộng cao 126–154 pt, crop aspectFill không bóp ảnh. Khi trống cho “Thêm ảnh” và “Có thể thêm sau”. Khi đã chọn, hiện nhãn “Ảnh bìa” đúng trên ảnh bìa. Dải thumbnail và + hoạt động như mục 6.
- “Tên địa điểm” bắt buộc 1–100 ký tự sau trim khoảng trắng và xuống dòng. Gợi ý tên khi chọn kết quả nếu ô trống, không ghi đè tên tự nhập. “Đã đến / Muốn đi” có dấu chọn. Đã đến mở “Ngày đến” mặc định hôm nay theo clock, cho chọn quá khứ, không chọn tương lai. Muốn đi ẩn ngày, ghi NULL. Giữ ngày nháp khi đổi qua lại trước lúc lưu. Ghi chú nhiều dòng tối đa 500 ký tự, đếm gần giới hạn, chuẩn hóa Unicode và xử lý lỗi DB ngay dưới ô. Chuỗi rỗng ghi NULL khi xóa ghi chú.
- “Vị trí” có ô tìm kiếm, nút xóa, “Dùng vị trí hiện tại”, bản đồ nhỏ cao 110–155 pt và tọa độ. Tìm từ 2 ký tự với debounce 350 ms, hủy request cũ, kiểm tra query và generation trước khi áp kết quả hoặc lỗi. Chọn kết quả đóng gợi ý, không để onChange do tự điền xóa tọa độ. Khi người dùng gõ địa chỉ khác, vô hiệu tọa độ cũ cho tới khi chọn lại. Không có kết quả cho phép chọn trên bản đồ.
- Dùng vị trí hiện tại chỉ khi bấm, theo quyền hiện có. Nếu bị từ chối cho tìm tay và mở Cài đặt khi phù hợp. Cho chạm hoặc kéo ghim để tinh chỉnh, reverse geocode sau khi thả, hủy kết quả quá hạn. Nếu không lấy được địa chỉ thì hiển thị tọa độ hợp lệ và cho lưu. Không ghi nhầm địa chỉ cũ. Kiểm tra số hữu hạn và miền vĩ độ ±90, kinh độ ±180. Không lấy tâm mặc định làm lựa chọn.
- Lưu chỉ bật khi dữ liệu hợp lệ, đang có phiên và cặp hợp lệ, không còn ảnh đang đọc hoặc lỗi chưa giải quyết. Tên và tọa độ là bắt buộc, ảnh và ghi chú tùy chọn. Bấm Lưu kiểm tra lại rồi chạy một tác vụ, chỉ đóng khi server xác nhận. Nếu bộ lọc che ghim mới, chuyển sang Tất cả và chọn ghim. B09 dùng lại form với tiêu đề “Sửa địa điểm”, nạp toàn bộ dữ liệu hiện có, không tải lại ảnh cũ khi chỉ sửa tên.

## 5. B08 · Chi tiết địa điểm

- Mở bằng pinId, lấy dữ liệu mới nhất từ store theo ID. Ảnh lớn tràn ngang cao khoảng 30–36% màn hình, ưu tiên bìa lúc mở. Back và ellipsis trên nền mờ ở hai góc theo safe area. Hiện bộ đếm “1/4” khi có nhiều ảnh. Không có ảnh thì thay bằng vùng thêm ảnh thấp, không lặp bản đồ. Ảnh tải lỗi có nút thử lại, không tự loại khỏi gallery.
- Dưới ảnh là dải thumbnail đồng bộ trang, rồi tên serif, nhãn “Đã đến” xanh olive hoặc “Muốn đi” màu nâu, ngày nếu có, ghi chú đầy đủ, bản đồ nhỏ, địa chỉ và nút “Chỉ đường” neo dưới bằng safeAreaInset. Không che dòng cuối. Ghi chú rỗng ẩn cả khoảng trống. Nội dung dài cuộn tự nhiên.
- Bấm Chỉ đường dùng tọa độ đã lưu. Giữ hỗ trợ Google Maps như hiện có, fallback Apple Maps khi không mở được, báo lỗi nếu cả hai thất bại. Không yêu cầu GPS chỉ để mở đích đến.
- Nếu planned có hành động “Đánh dấu đã đến”, mở chọn ngày rồi xác nhận, bảo toàn gallery, ghi chú và tọa độ. Sau thành công cập nhật cả B06, kể cả khi bị lọc ra.
- Menu “…” gồm “Thêm ảnh”, “Quản lý ảnh”, “Sửa địa điểm”, “Gỡ địa điểm”. B10 hỏi “Gỡ Hồ Tây khỏi bản đồ?” thay bằng tên thật, mô tả “Các ảnh gốc trong Album và thư viện iPhone vẫn được giữ lại.” Nút Hủy và Gỡ. Chỉ quay lại sau khi xóa thành công. Khi đối phương đã gỡ, dừng lưu và báo rõ, không tái tạo pin.

## 6. Gallery dùng chung B07/B08/B09/B11

| Thao tác | Kết quả phải có |
|---|---|
| Chạm + | Chọn “Album của hai đứa”, “Thư viện iPhone” hoặc Hủy. Cho chọn nhiều và thêm tiếp qua nhiều lượt. B08 mở trình bổ sung với bản nháp và nút Lưu, không bắt nhập lại tên, địa chỉ. |
| Album chung | Phân trang toàn bộ ảnh được phép, không dừng ở 12 mục đầu. Chỉ chọn ảnh tĩnh hợp lệ cùng cặp, chưa xóa, đã mở khóa, không phải ảnh xem một lần hay video. Tái sử dụng mediaId. Hiện dấu chọn và thứ tự. |
| Thư viện iPhone | PhotosPicker lọc ảnh, giữ thứ tự, giới hạn theo số chỗ còn lại, tải iCloud có tiến trình từng ảnh. Hủy không làm mất ảnh cũ. Không xin quyền toàn thư viện nếu không cần. |
| Chọn xong | Nối cuối theo thứ tự chọn, không theo thứ tự mạng trả về. Ghim đã có bìa giữ nguyên bìa. Khi thêm lần đầu, ảnh đầu làm bìa. Loại trùng theo mediaId hoặc định danh nguồn khả dụng trong bản nháp. Không so bằng tên file. |
| Chạm ảnh nhỏ hoặc vuốt ảnh lớn | Cập nhật trang, viền chọn và cuộn thumbnail vào khung. Ảnh đang xem độc lập với ảnh bìa. Không ghi DB khi duyệt. |
| Chạm ảnh lớn ở B08 | Mở trình xem toàn màn hình tại đúng ảnh, vuốt ngang, pinch hoặc chạm đôi để zoom, vuốt xuống đóng khi zoom 1×. Khôi phục đúng trang. Nút Đóng luôn truy cập được. |
| Nhấn giữ hoặc Quản lý ảnh | “Đặt làm ảnh bìa”, “Di chuyển sang trái/phải”, “Gỡ khỏi địa điểm”. Có kéo thả sắp xếp. Chọn bìa đưa ảnh đó lên đầu, giữ thứ tự tương đối các ảnh còn lại. Nếu kéo bìa khỏi vị trí đầu, yêu cầu xác nhận thay bìa hoặc giữ bìa cố định và chỉ cho sắp xếp ảnh phụ. Ưu tiên giữ cố định. |
| Gỡ ảnh | Gỡ liên kết trong bản nháp, cho Hoàn tác trước khi lưu. Gỡ bìa thì ảnh tiếp theo làm bìa. Gỡ hết vẫn giữ ghim. Không xóa file gốc hoặc ảnh ở địa điểm khác. |
| Đạt giới hạn | Hiện “Đã đủ 10 ảnh”, không cho thêm quá mức, không tự bỏ ảnh. Sắp xếp, đổi bìa và gỡ vẫn dùng được. |
| Một ảnh lỗi | Hiện lý do cạnh thumbnail và nút Thử lại hoặc Gỡ. Giữ phần tải thành công, không mặc định lưu thiếu ảnh. |

Thumbnail vuông khoảng 58–68 pt, gap 6–8, viền chọn 2 pt đỏ rượu, bo 9 pt, dải cuộn ngang với ô + luôn dễ tiếp cận. VoiceOver ví dụ “Ảnh 2 trên 4, đang xem” và “Ảnh 1 trên 4, ảnh bìa”. Quản lý bằng ID ổn định, không dùng chỉ số làm identity. Khi ảnh đang xem bị xóa từ xa, chọn ảnh kế bên hoặc chuyển sang trạng thái trống.

## 7. Sửa các điểm có rủi ro trong source tham chiếu

| Mốc kiểm tra | Cách sửa và kiểm chứng |
|---|---|
| AlbumAndMemoryMapView.swift khoảng 185–240 và commitPin khoảng 1381 | onSave rồi dismiss trước khi biết kết quả ghi pin. Dùng async throws trả snapshot đã lưu. Không mất draft nếu lỗi. Chặn double tap và dùng cùng operationId khi retry. |
| reloadMemoryPinsAndPhotos khoảng 558 | Bỏ hành vi try? rồi thay bằng []; tách lỗi, empty, loading và stale. Không cache bìa chỉ theo pin.id. Dùng coupleId + mediaId + kích cỡ hoặc revision. Đổi bìa phải đổi ngay trên cả marker và dòng. |
| Form khoảng 1251, 1363 và 1390 | Bỏ prefix(12) làm giới hạn chọn, thay lựa chọn đơn bằng collection có thứ tự. Lỗi decode/compress phải hiện rõ. Hủy task cũ không cho kết quả muộn ghi đè. |
| uploadNewPinPhoto và saveEditedMeta khoảng 1089–1145 | Ảnh mới không được thay toàn bộ gallery. Tránh bản sao pin cũ ghi đè mediaId sau khi sửa tên. Khi chuyển sang planned phải gửi NULL thật cho ngày. |
| Gateway khoảng 1205–1252 và policy memory_pins_active_member | Upsert gán created_by bằng người đang sửa có thể đổi tác giả. Tách create/update, giữ nguyên tác giả và couple_id. Kiểm tra row được sửa/xóa thật, không coi 0 row là thành công. |
| update_memory_pin_media và trg_finalize_memory_pin_media | Đường cũ chỉ xử lý media_id. Bảo đảm từng ảnh phụ upload xong được finalize đúng, người kia đọc được và không bị tác vụ dọn ảnh reserved thu hồi. |

## 8. Hợp đồng Supabase và thứ tự triển khai

Các tên mới dưới đây là đề xuất. Đối chiếu schema thật trước khi tạo. Không sửa migration đã chạy, không dùng service_role trong client. Viết migration bổ sung và hướng dẫn rollout, rollback.

1. Giữ memory_pins.media_id làm bìa tương thích. Thêm address_text nullable nếu thiếu, revision tăng đơn điệu và updated_at nếu cần. Kiểm tra visited_date đã chuyển sang timestamptz trong migration 13. Với ngày chỉ có lịch, dùng quy ước múi giờ chung của cặp. Nếu cần thêm visited_day DATE làm nguồn ngày lịch, backfill theo múi giờ đã dùng khi ghi, bảo toàn timestamp gốc, ghi song song cho client cũ. Test ngày cũ quanh nửa đêm. Không tự đặt hôm nay cho bản ghi cũ thiếu ngày.
2. Tạo memory_pin_photos với pin_id UUID FK memory_pins ON DELETE CASCADE, media_id UUID FK media, position số nguyên không âm, added_by, created_at. Khóa chính (pin_id, media_id), unique (pin_id, position) có thể hoãn trong transaction đổi thứ tự, index media_id. Xác định couple qua pin. Không cascade xóa media gốc. Chốt cách xử lý việc xóa media từ Album theo quy tắc lưu giữ hiện có, đảm bảo không làm hỏng FK, không hồi sinh nội dung bị thu hồi.
3. Backfill media_id hợp lệ thành position 0 một lần, idempotent, không nhân đôi hoặc reset thứ tự khi chạy lại. Ghi báo cáo cho bản ghi bất thường, không tự xóa dữ liệu. Invariant sau commit là position liên tục từ 0, position 0 đúng bằng bìa, không ảnh thì media_id NULL. Đọc ghim cũ chưa migrate bằng fallback nếu gallery chưa tồn tại. Phân biệt chưa tải với danh sách rỗng có chủ đích.
4. Thêm RPC giao dịch lưu pin, nhận pinId ổn định, expectedRevision, operationId, metadata, danh sách mediaId theo thứ tự bìa trước. Có thể tách lệnh append để thêm ảnh từ B08. Kiểm tra thành viên đang hoạt động, quyền theo pin thật, lock bản ghi, kiểm tra revision, validate độ dài, ngày, tọa độ, số ảnh, uniqueness, loại ảnh và cùng cặp ở server. Chỉ nhận media sẵn sàng được phép đọc hoặc reservation của chính người gọi đã upload hoàn chỉnh, xác minh bằng luồng tin cậy hiện có. Không cho gắn ảnh riêng tư ngoài Album chỉ bằng UUID. Ghi metadata, diff liên kết, giữ added_by của ảnh cũ, cập nhật bìa, finalize mọi reservation hợp lệ, tăng revision một lần, trả snapshot chuẩn. Nếu lỗi rollback DB. Retry cùng operationId và cùng payload không tạo thêm pin, ảnh hay revision. Xử lý cả trường hợp mất phản hồi ngay sau commit.
5. RLS cho bảng mới và Storage giới hạn theo thành viên active và quyền media. Chặn ghi trực tiếp phá invariant, kể cả update trên bảng cha. Không nới WITH CHECK để cho sửa tác giả. Nếu dùng SECURITY DEFINER phải cố định search_path, schema-qualified, kiểm tra auth.uid và membership trong function, giới hạn EXECUTE, test anon và người ngoài cặp. Rà soát API cũ update_memory_pin_media và direct upsert. Client cũ đổi bìa hợp lệ phải bảo toàn ảnh phụ hoặc từ chối rõ khi không tương thích. Không để hai trigger gọi đệ quy. Nếu chặn direct write phải có thứ tự nâng cấp hai máy và fallback đọc trước khi cutover.
6. Storage và SQL là hai bước. Giảm kích thước, sửa orientation và bỏ metadata riêng tư qua CameraMediaProcessor, tạo thumbnail, giới hạn 2 tác vụ lớn song song, tránh giữ nguyên 10 ảnh gốc trong RAM. Dùng lại reservation còn hợp lệ khi retry. Nếu hủy hay commit lỗi, chỉ dọn upload mới không còn tham chiếu qua cơ chế backend có thời gian chờ. Không xóa file Album chung. Kiểm tra reaper, quyền tải thumbnail và bản đầy đủ cho người kia.
7. B06 tải metadata, count và bìa theo lô, tránh N+1 tải ảnh gốc. B08 tải danh sách có thứ tự, prefetch lân cận. Cập nhật protocol, DTO, mock và preview đồng bộ. Phân biệt trường bỏ qua với explicit null khi xóa note, address, ngày hay bìa. Khi schema chưa sẵn sàng vẫn cho đọc dữ liệu cũ, báo rõ nếu không thể ghi nhiều ảnh. Không âm thầm lưu một ảnh.
8. Đồng bộ hai iPhone theo couple qua cơ chế hiện có. Nếu dùng Supabase Realtime, kiểm tra publication, RLS, sự kiện xóa, hủy subscription khi thoát hoặc đổi cặp. Sau sự kiện tải lại snapshot theo revision, gộp event cùng lượt commit, đồng bộ khi foreground và reconnect. Bỏ phản hồi cũ. Khi cả hai chỉ thêm ảnh có thể hợp nhất phần nối chưa trùng nếu còn chỗ. Khi đổi bìa, xóa hay sửa cùng trường, giữ draft và cho xem bản mới trước khi áp lại. Không tự ghi đè. Khi logout hoặc ngắt cặp hủy request, xóa cache nhạy cảm và đóng viewer.

## 9. Kiểm thử và bàn giao bắt buộc

Tạo fixture Hồ Tây ngày 14/12/2026, ghi chú “Lần đầu hai đứa đạp xe hết một vòng hồ.” Bốn ảnh khác nhau theo mẫu. Dùng ảnh test được phép, không upload dữ liệu cá nhân. Thêm planned, pin không ảnh, ghim trùng tọa độ, tiêu đề dài, lỗi mạng và ảnh hỏng. Preview/Appetize chạy độc lập bằng dữ liệu giả.

| ID | Kịch bản | Điều kiện đạt |
|---|---|---|
| 01 | Nâng cấp pin 0 và 1 ảnh, chạy lại backfill | Không mất dữ liệu, không nhân đôi, ngày không lệch |
| 02 | Tạo Hồ Tây từ hai nguồn, upload lệch thứ tự | Cả hai máy thấy 4 ảnh đúng thứ tự, bìa và số lượng giống nhau sau mở lại |
| 03 | B thêm 2 ảnh vào ghim của A rồi sửa tên | 6 ảnh, tác giả vẫn A, ảnh cũ không bị đổi |
| 04 | Vuốt đến ảnh 3, zoom, đóng, đổi bìa và sắp xếp | Vuốt không đổi bìa, lưu thay đổi cập nhật marker, dòng và chi tiết |
| 05 | Gỡ bìa, gỡ hết, xóa ghim dùng chung media với ghim khác | Chọn bìa kế tiếp đúng, không mất ảnh nguồn |
| 06 | 9 + 1, 10 + 1, ảnh trùng, hủy, ảnh iCloud lỗi | Giới hạn nhất quán, không mất draft, không lưu thiếu |
| 07 | Ảnh thứ 3 tải lỗi, DB lỗi, timeout sau commit, bấm Lưu hai lần | Retry riêng phần lỗi, đúng một pin, không ảnh rác lâu dài |
| 08 | Hai máy cùng thêm, cùng đổi bìa hoặc một bên xóa | Không mất cập nhật, không hồi sinh ghim, báo xung đột |
| 09 | Từ chối GPS, gõ nhanh, chọn rồi sửa địa chỉ, kéo ghim | Lưu đúng tọa độ cuối, không dùng tọa độ cũ, chỉ đường đúng |
| 10 | Đã đến → Muốn đi → Đã đến, ngày quá khứ và tương lai | NULL đúng lúc, giữ ngày hợp lệ sau reload, lọc chính xác |
| 11 | Lọc, chạm cụm, chạm ghim, trở về từ B08, mất mạng | Map và list đồng bộ, không giật, phân biệt lỗi và trống |
| 12 | Người lạ, đã ngắt cặp, media khác cặp, xem một lần, khóa, video | Server từ chối, không lộ ảnh qua cache, link hoặc subscription |
| 13 | iPhone XS, cỡ chữ lớn, VoiceOver, Reduce Motion, bàn phím | Không cắt CTA, điều khiển được gallery không cần kéo |
| 14 | Client cũ, RPC cũ, thay bìa, reaper sau upload | Không mất ảnh phụ, không thu hồi nhầm, hướng dẫn nâng cấp rõ nếu cần |

Chạy test Swift, test migration/RLS trên DB test và UI test theo tooling repo. Windows không có Mac thì dùng workflow macOS GitHub Actions hiện hữu cho Simulator, Preview/Appetize và IPA theo cấu hình SideStore. Không đổi entitlement, signing hoặc secrets không liên quan. Không tự phát hành. So sánh screenshot ba màn ở 375 × 812 với 02-Nhieu-Anh.png. Nếu không chạy được ghi BLOCKED và lý do, không khai PASS.

Bàn giao danh sách file sửa, lỗi xác nhận và cách tái hiện trước/sau, migration và rollback bảo toàn gallery, quy trình cập nhật hai máy, ảnh chụp thực tế, kết quả 01–14 và phần còn thiếu. Chỉ đánh dấu hoàn tất khi đã chứng minh thêm nhiều ảnh vào pin cũ và ghim mới, người kia xem được, không mất bìa sau sửa metadata.
