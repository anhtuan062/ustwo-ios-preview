# UsTwo · Prompt tổng triển khai tab Hai đứa và Cài đặt

Bạn là Principal iOS Engineer kiêm Product Designer phụ trách SwiftUI, Supabase và kiểm thử. Làm trực tiếp trong repository UsTwo đang mở. Đọc hết tài liệu trước khi sửa, lập danh sách công việc theo mã màn, sau đó triển khai liên tục đến khi hoàn tất phần khả thi. Không dừng ở bản kế hoạch, không chỉ dựng mock, không yêu cầu tôi giao lại từng nhóm. Phản hồi bằng tiếng Việt. Nếu phiên làm việc dài, duy trì tài liệu tiến độ trong repo, ghi file, test và phần còn lại để tiếp tục đúng chỗ.

## A. Quyết định sản phẩm có hiệu lực cao nhất

1. Thiết kế và tích hợp lại trọn tab thứ năm “Hai đứa”, toàn bộ màn con đang hoạt động, hồ sơ, Cài đặt, Widget & Thông báo, quyền riêng tư và mọi luồng mở từ nơi khác vào tab. Phụ lục cuối tệp là danh sách đối chiếu từ nguồn tham chiếu. Bổ sung màn thực tế ở nhánh mới nếu có. Một mã có thể là trạng thái, menu, alert, bàn phím, sheet hoặc điểm vào, không nhất thiết là một màn hình mới.
2. **Loại bỏ hoàn toàn khỏi ứng dụng Phòng chung, Thú cưng, Cây tình yêu và toàn bộ tính năng phụ thuộc riêng của chúng, R01–R11.** Không chỉ tắt bằng cờ, không đưa trở lại trong Cài đặt, không để ô trống, nút mờ hoặc dòng “sắp ra mắt”. Không xóa dữ liệu máy chủ của người dùng. Xem mục C.
3. Giữ nguyên năm tab Hôm nay, Bản đồ, Khoảnh khắc, Chat, Hai đứa. Không làm lại các tab còn lại. Chỉ sửa điểm nối, thành phần dùng chung hoặc tham chiếu cũ cần thiết. Không thêm trạng thái cá nhân, tự báo ngủ/bận, đèn online, thanh tương tác nhanh, dark mode, camera chụp đáp C18 hoặc luồng tự gửi ảnh Khoảnh khắc sang Chat. Không đổi quy tắc hoặc quyền chia sẻ vị trí hiện tại. Trạng thái tác vụ, lượt chơi, thư chưa đọc và biên nhận tin nhắn vẫn giữ.
4. Dùng B00-B02-Mockup.png và B03-B05-Mockup.png trong gói làm chuẩn thị giác. Dùng năm tranh PNG có sẵn, không tự sinh lại. Với màn chưa có ảnh, áp dụng thiết kế trong tài liệu này. Không sao chép ảnh mẫu làm giao diện, không đưa tên An, Minh hoặc dữ liệu minh họa vào production. Giữ ngôn ngữ tiếng Việt tự nhiên, có dấu.
5. Đọc quy ước repo, git status/diff, ios/project.yml, cấu hình target, migrations và gateway hiện có. Không ghi đè công việc người khác, không tự push, phát hành hoặc chạy lệnh phá dữ liệu. Không thay app ID, signing, entitlement, deployment target, quy trình Windows + GitHub Actions, Core/Full, SideStore, Preview Mode hay Appetize. Nếu B00–B05 hoặc K01–K11 đã triển khai đúng, giữ lại và bổ sung phần thiếu, tránh tạo bản song song.

## B. Điều hướng và thiết kế dùng chung

- Dùng NavigationStack hiện tại của UsTabView và env.usPath. Giữ mỗi tab một lịch sử. Back một lần về nơi gọi, khôi phục bộ lọc, cuộn, ngày chọn và bản nháp. Nếu vào từ Hôm nay, Camera, Chat, URL hoặc thông báo, giữ đúng ngữ cảnh nguồn. Chỉ mở đích sau đăng nhập, ghép cặp, mở khóa và kiểm tra quyền đối tượng. Chặn push lặp, đóng sheet trước khi chuyển tab. Mục đã mất chỉ hiện phản hồi gọn rồi quay về danh sách hợp lệ.
- B00 có đúng 5 hàng. Album ảnh → Ảnh hoặc Địa điểm kỷ niệm. Nhật ký → danh sách và trình viết. Thư → Đến, Đã gửi, Nháp. Lịch chung → Lịch và Danh sách. Góc vui → đúng bốn chức năng ở mục G. Chạm hai avatar tới Hồ sơ. Bánh răng tới Cài đặt. Không tạo đường dẫn hồ sơ hoặc trình soạn thứ hai chỉ vì có nhiều điểm vào.
- Kiểm tra mọi case thực tế trong AppEnvironment.swift và destinationView(for:). Bảo toàn .letterDetail(id), .milestones trỏ lịch, .savedPlaces, .dateAndSleep nếu còn dùng, .sharedDrawing, .duoPhoto, .dailyQuestion, .miniGames, .profileHub, .widgetAndNotify, .privacySettings, .funHub, .settingsHub cùng các route danh sách. Không tự khôi phục tính năng ẩn X01–X08 thành hàng chính. Nếu nhánh hiện tại đã nối chức năng đó, giữ và đồng bộ thiết kế, trừ các tính năng đã bỏ rõ ràng.
- Phong cách sáng, yên tĩnh như sổ lưu niệm. Nền #FFFCFA, đỏ rượu #800F2F, chữ #261B19, phụ #746762, vùng nhập #F4EEEB, phân cách #E7DEDA. Ưu tiên UsTwoTheme. Lỗi dùng token danger, phân biệt cảnh báo với màu nhấn. Không lạm dụng pill, gradient, bóng lớn, biểu tượng tim, khung trắng lồng nhau hay bảng thống kê. Tranh màu nước ở B00, bên trong ưu tiên ảnh thật và SF Symbols nét mảnh.
- Lề 16–18 pt, nhịp 4/8/12/16/24/32. Tiêu đề gốc serif 32–34 pt, màn con 26–30 pt, đề mục 20–22 pt. Dòng nội dung hệ thống 16–17 pt, phụ 13–15 pt, caption 12–13 pt. Hàng thường cao tối thiểu 52 pt, hàng phụ đề 66 pt. Nút chính cao tối thiểu 48 pt, bo 14 pt. Ô nhập bo 12 pt, nội dung ảnh bo 14–18 pt. Mỗi vùng bấm ít nhất 44 × 44 pt. Dùng Dynamic Type, ưu tiên xuống dòng khi cỡ chữ lớn, không co nhãn tới mức khó đọc. Dùng kích thước khả dụng, kiểm trên XS 375 × 812 pt.
- Điều hướng push cho danh sách và cài đặt, sheet cho lọc/chọn/chỉnh, toàn màn cho vẽ và trò chơi cần diện tích. Không đặt tab bar nổi trong sheet. Sheet dài cho kéo mở lớn, có nút đóng và xử lý dữ liệu chưa lưu khi vuốt xuống. Dùng safeAreaInset cho thanh hành động, giữ nút tránh bàn phím. Chỉ một modal hoạt động tại một thời điểm.
- Chạm phản hồi 100–140 ms, đổi bộ lọc 160–180 ms, chuyển ảnh 180–220 ms, push/sheet hệ thống. Haptic nhẹ một lần khi chọn hoặc hoàn tất, không rung theo cuộn hay timer. Tôn trọng Reduce Motion, VoiceOver, thứ tự focus, tăng tương phản. Không dùng màu làm tín hiệu duy nhất.
- Mỗi màn có trạng thái tải ban đầu tương ứng bố cục, rỗng với một hành động, lỗi có Thử lại đúng phần, offline dùng dữ liệu được phép, đang ghi khóa đúng nút, thành công gọn, hết phiên, mất quyền, đối tượng bị người kia sửa/xóa, tên dài và nội dung trống. Không thay dữ liệu có sẵn bằng spinner toàn màn mỗi lần refresh. Không biến lỗi mạng thành danh sách trống. Dùng phản hồi T16 nếu dùng chung được.
- Mỗi form có Hủy/Đóng và Lưu/Gửi rõ ràng. Trim khi kiểm tra, tôn trọng giới hạn thực của backend, báo lỗi dưới trường, tập trung vào lỗi đầu tiên. Không gửi khi đang dùng bộ gõ chưa chốt. Đổi màn có sửa dở phải giữ nháp thích hợp hoặc hỏi trước khi bỏ. Thao tác không đảo ngược dùng xác nhận cụ thể, nêu đối tượng và tác động, có Hủy rõ ràng.

## C. Gỡ R01–R11 từ giao diện đến bản build

1. Tìm toàn repo gồm app, extension, mock, preview, test, URL, notification, localization, project generator và scripts. Rà SharedRoomView, VirtualPetView, LoveTreeView, Interactive3DCompanionView, sharedRoom, virtualPet, loveTree, .pet, hideV2World, hide_v2_world, room_inventory, framedMomentId, pet_care_daily, thao tác tưới, xu, model USDZ và tên tiếng Việt. Dùng tìm theo symbol, không xóa hàng loạt từ khóa chung tree, room, game, pet.
2. Xóa nhóm “Kết nối & Thư giãn” phụ thuộc ba tính năng trong FunHubView nếu rỗng, divider dư, liên kết nhanh, badge, cửa hàng, mua/đặt nội thất, ảnh tường, chăm thú, đồ mặc, tưới cây, cấp độ, XP, số dư và lịch sử xu chỉ dành cho nhóm này, các overlay, nhắc lịch, bản tin, hướng dẫn và preview tương ứng. Bỏ công tắc “Ẩn góc Phòng chung & Thú cưng” trong PrivacySettingsView. Không thay bằng công tắc khác. Không bỏ gấu minh họa Góc vui, sticker, ảnh mèo hay cây cối trong ảnh cá nhân.
3. Bỏ đích hoạt động .sharedRoom, .virtualPet, .loveTree trong UsRoute và registry. Sửa nhánh .pet trong AppEnvironment từng mở [.funHub, .sharedRoom, .virtualPet]. URL cũ hoặc push cũ đã qua điều kiện truy cập chuyển một lần về Góc vui, không phát sinh request R. Đường dẫn lưu trên máy phải được lọc trước khi phục hồi. Giữ parser tương thích tối thiểu nếu cần. Không làm lỗi decode toàn bộ đường dẫn khi gặp enum cũ.
4. Gỡ view, service và tài nguyên chỉ dành cho R khỏi source và target. Kiểm tra thư mục Resources/RealityKit, 9 USDZ của bản tham chiếu, tải model, âm thanh riêng, AppIntent, timer, task nền, đăng ký realtime, local notification đã lên lịch, file tạm và fixture. Chỉ bỏ import/framework hoặc asset không còn consumer. Không xóa ảnh Khoảnh khắc từng được chọn làm ảnh tường. Không hủy thông báo lịch, thư, game hoặc chat.
5. Truy vết BackendGateway, SupabaseBackendGateway, mock và các lớp đồng bộ. Gỡ mã gọi, protocol và DTO chỉ phục vụ nhóm đã bỏ, kể cả fetchRoomState, saveRoomPlacements, wallet, ledger, awardCoins, spendCoins khi xác minh không dùng chung. Nếu một tính năng giữ lại từng phát xu, tách phần thưởng phụ khỏi nghiệp vụ chính. Không để hoàn thành trò chơi, câu hỏi, gửi thư hoặc đồng bộ hồ sơ phụ thuộc dịch vụ R.
6. Giữ tương thích dữ liệu cũ. Không DROP/TRUNCATE, xóa lịch sử migration, xóa dữ liệu Supabase/Storage hay sửa quyền rộng hơn. Migration 20261226000008_v20_together_world.sql chứa cả daily_questions, daily_answers, game_sessions, game_moves cần giữ. Không xóa toàn file. Nếu viewer_overrides vẫn có hide_v2_world, bỏ phụ thuộc giao diện và tránh ghi đè giá trị cũ khi sửa trường khác. Tách xử lý job server chỉ dành cho R trong đề xuất migration có rollback nếu thực sự cần, kiểm tra client cũ, không tự triển khai lên server thật.
7. Nghiệm thu ở cài mới và nâng cấp với hideV2World cả true/false. Hai bản đều không hiển thị R, không tải asset 3D riêng, không gọi dịch vụ R khi vào tab, foreground, đồng bộ hoặc nhận link cũ. Kiểm tra cả Preview và bản Release, báo cáo tham chiếu còn lại có lý do.

## D. Album và bản đồ kỷ niệm

Đọc phụ lục B00–B02 cuối tài liệu để áp dụng chi tiết bố cục, 5 PNG, bộ lọc, metadata và test. Các quy tắc sau nối tiếp cùng một AlbumAndMemoryMapView.

### B03 · Chọn nhiều

Giữ hàng tháng, 2/3 cột, vị trí và điều kiện lọc từ B01. Header “Album ảnh” và “Xong”. Thu gọn điều khiển gây thay đổi tập đang chọn. Nhấn ô để đảo lựa chọn theo moment.id, vòng tròn 22–24 pt góc trên phải, đỏ có dấu tích khi chọn, không che thời lượng. Thanh dưới “Đã chọn 3 mục” và nút bookmark “Lưu 3 mục”. Khi 0 mục vô hiệu nút. Xong thoát lựa chọn, không tự lưu. Không thêm xóa hàng loạt. Đây là đánh dấu trong Đã lưu của app, không xin quyền Photos.

Sửa chỗ chỉ insert vào savedMomentIds. Tạo hành động đặt trạng thái đã lưu theo ID dùng chung với toggleSaveMoment, gọi seenStore.setSaved đúng viewerId, coupleId, pairVersion theo hợp đồng hiện tại. Đặt true cho cả lô, không toggle gây bỏ lưu mục đã có. Loại mục thu hồi, bảo toàn lựa chọn khi nạp trang, lưu lại được sau mở app. Nếu lưu lỗi, giữ các mục thất bại để thử lại, không báo thành công giả.

### B04–B05 · Xem và xóa

- Sheet lớn có Đóng, tiêu đề “Khoảnh khắc”, thùng rác chỉ cho người đăng. Nội dung fit theo tỷ lệ, không cắt ảnh cao. Dưới ảnh là avatar, tên, ngày giờ, bookmark, caption giữ styled text, hai hàng “Trả lời trong Chat” và “Lưu vào Nhật ký”. Đáp bằng chữ chỉ mở trình soạn có ngữ cảnh, không tự gửi hoặc đính kèm lại file. Tôn trọng draft Chat.
- Swipe ngang theo thứ tự tập B01 đã lọc. Double tap hoặc pinch ảnh để phóng, pan khi zoom, vuốt xuống đóng khi zoom về 1× và nội dung đã ở đầu. Không cướp thao tác seek video. Mỗi lần đổi trang cập nhật đồng thời tác giả, quyền xóa, bookmark và thao tác theo ID mới. Giữ nguyên vị trí khi về lưới. Hỗ trợ điều hướng không cần gesture qua VoiceOver.
- Sửa nhánh lấy localThumbnailData rồi bỏ qua bản gốc. Hiện preview nhanh và yêu cầu bản chất lượng đầy đủ khi cần. Dùng media_kind và mime_type, video có poster JPEG vẫn mở player. Chỉ một player, có play/pause/seek, dừng khi đổi trang/khóa máy, thu hồi file tạm do viewer sở hữu sau khi giải phóng, không xóa cache dùng chung. Bỏ callback cũ đến muộn.
- Lưu Nhật ký dùng mediaId tham chiếu hợp lệ, ngày gốc, caption sạch, tiêu đề dự phòng “Khoảnh khắc đáng nhớ”. Khóa gửi kép, dùng định danh ổn định khi retry và đối soát nếu mất xác nhận. Nếu đã thêm từ cùng thao tác thì cho mở trang đã tạo. Không cấm hai trang độc lập tình cờ dùng cùng một ảnh.
- B05 là confirmationDialog riêng theo loại “Xóa ảnh này?” hoặc “Xóa video này?”. Nêu rõ sẽ gỡ khỏi Album, Khoảnh khắc và Widget của cả hai. Kiểm tra RPC xóa thực tế và ảnh hưởng đến tin liên quan, Nhật ký tham chiếu, ghim trước khi chốt câu cảnh báo. Ghi rõ tác động khác nếu có, không hứa xóa vĩnh viễn bản sao ngoài app. Nút đỏ theo loại và Hủy. Khóa đúng ID tại thời điểm xác nhận. Server kiểm tra người đăng và cặp. Chờ thành công mới cập nhật lưới, saved IDs, viewer, reaction, bản ghi liên quan, snapshot và thông báo đồng bộ. Lỗi giữ màn và cho thử lại.

### B06–B11 · Địa điểm

- B06 dùng cùng segmented control Ảnh/Địa điểm. Bản đồ có ghim ảnh, bên dưới là danh sách vuốt được với tên, ngày, ảnh, nhãn “Đã đến” hoặc “Muốn đi”. Giữ mapping giá trị visited/planned. Ba bộ lọc Tất cả, Đã đến, Muốn đi. Chạm ghim đồng bộ dòng và ngược lại. Rỗng có “Thêm địa điểm”. Không trộn với bản đồ theo dõi hoặc vùng Nhà, Trường, Công ty M04–M07.
- B07 nút + mở sheet gồm tên, trạng thái chuyến đi, ghi chú, ảnh, tìm địa chỉ từ hai ký tự, dùng vị trí hiện tại theo quyền, tọa độ đã chọn và bản đồ nhỏ để kiểm tra. Hủy truy vấn cũ khi gõ. Không dùng tọa độ mẫu khi chưa chọn. Không bắt buộc GPS để nhập thủ công. Chỉ cho lưu khi đáp ứng ràng buộc dữ liệu.
- B08 xem ảnh, tên, ngày, ghi chú, nhãn và mở chỉ đường đúng tọa độ. B09 sửa trên dữ liệu cũ, cho thay ảnh, giữ dữ liệu không sửa. B10 gỡ ghim có xác nhận theo tên và không xóa ảnh nguồn. B11 chọn từ Album hoặc PhotosPicker ở các lối được hỗ trợ, hủy giữ ảnh cũ, xử lý iCloud, ảnh lỗi, cấp quyền giới hạn. Không chọn media một lần. Khi mất mạng giữ form và báo lỗi theo mục.

## E. Nhật ký và Thư

### J01–J07 · Nhật ký chung

J01 tiêu đề “Nhật ký”, nút viết ở góc phải. Dòng thời gian theo ngày, ưu tiên tiêu đề, 2 dòng trích, ảnh thu nhỏ nếu có, tên tác giả và địa điểm. Trang không ảnh vẫn cân đối. Trống “Viết trang đầu tiên”. J02 mở bài đọc, ảnh đúng tỷ lệ, ngày/địa điểm, nội dung dễ đọc, tùy chọn ở menu. Hiện placeholder lịch sự nếu media tham chiếu đã gỡ, giữ phần chữ còn quyền.

J03 trình soạn có tiêu đề, ngày, địa điểm tùy chọn, ảnh và thân bài, Hủy/Lưu. Giữ nháp cục bộ tách theo tài khoản, cặp và trang. Chỉ xóa nháp sau thành công hoặc chủ động bỏ. J04 menu nhấn giữ và nút … tương đương. J05 dùng lại form, phân biệt thêm và cập nhật, không đổi tác giả hay ID, cảnh báo xung đột nếu bản gốc thay đổi. J06 xác nhận xóa nêu tên trang và tác động, bảo vệ ảnh nguồn. J07 chọn, thay, bỏ ảnh, tiến trình tải, retry không mất chữ. Kiểm tra quyền sửa/xóa theo chính sách thực ở server. Không áp quy tắc riêng của Album cho Nhật ký nếu backend khác.

### L01–L11 · Thư và quà

- L01–L03 ba đoạn Đến, Đã gửi, Nháp. Biểu tượng phong bì phân biệt niêm phong, chưa đọc, đã mở, đang hẹn. Hiện tiêu đề và thời gian được phép. Không rò phần xem trước của thư khóa qua badge, thông báo, log hay snapshot. Nháp hiển thị lần sửa và cho viết tiếp. Nút viết thư dễ tìm.
- L04 soạn mới, đáp và sửa nháp. Tiêu đề, nội dung, gợi ý mở, tóm tắt tùy chọn theo loại. Hủy có lựa chọn lưu nháp, bỏ hoặc tiếp tục. L05 sheet tùy chọn giữ đủ Thư tình, Mở khi, Hộp thời gian, Hộp quà, Phiếu quà tặng, Hũ điều ước và Điều yêu ở nhau. Chỉ hiện trường của loại đang chọn, không mất nháp khi chuyển. Giờ mở hiển thị múi giờ, Face ID, xem một lần theo khả năng thật. Phân biệt gửi ngay, hẹn gửi và thời điểm được phép mở.
- L06 hiển thị niêm phong, gợi ý hoặc thời gian cần chờ. Kiểm tra máy chủ trước khi lấy nội dung. Xác thực thất bại hay hủy không tiêu lượt. L07 hỏi xác nhận một lần, chống hai máy mở đồng thời, dựa vào cơ chế nguyên tử máy chủ. Không tự tiêu lượt khi vào danh sách hoặc nhận URL. L08 đọc như thư trên nền sáng, đầu trang người gửi và ngày, thân chữ 17–19 pt, cuối trang “Viết thư đáp”. Không lưu nội dung một lần vào cache lâu dài.
- L09 hiển thị phiếu, điều kiện và nút đổi một lần, khóa khi gửi, sau thành công hiện thời điểm đổi. L10 dùng focusedLetterId đúng một lần, không tạo hai hộp thư lồng nhau. L11 xác nhận riêng “Hủy gửi thư này?” cho thư còn đủ điều kiện, kiểm tra lại thời hạn máy chủ trước khi hủy. Đồng bộ badge B00 theo kết quả thật.

## F. K01–K11 · Lịch chung và danh sách

- Giữ thiết kế lịch đã chốt nếu đã hiện diện. K01 thanh chuyển Lịch / Danh sách chung, tháng trước/sau, về hôm nay, lưới theo tháng, ngày chọn khác ngày hiện tại, ngày âm và lễ Việt Nam, chú giải, sinh nhật và ngày bắt đầu. Chỉ đánh dấu vừa đủ, chi tiết để bên dưới. K02 hiện ngày đã chọn, ghi chú, kỷ niệm lặp năm, đếm ngược, sắp tới/đã qua, rỗng có hành động thêm. Ngày sinh tự sinh dẫn tới hồ sơ theo quyền, không sửa như sự kiện thường.
- K03 thêm ghi chú có tên, thời gian, địa điểm. K04 thêm kỷ niệm có mẫu tên, ngày, lặp năm, giữ đường từ Hôm nay. K05 chỉnh sửa giữ ID, loại, người tạo, lựa chọn nhắc và phản hồi. K06 xác nhận xóa ghi chú hay kỷ niệm theo tên, làm rõ phạm vi lặp thực sự hỗ trợ. Thay lịch phải cập nhật thông báo cũ theo ID, không nhân đôi. Test giao tháng, giao năm, năm nhuận và đổi múi giờ.
- K07 nhóm Tất cả, Ăn uống, Đi chơi, Phim hay, Quà tặng. Nhập nhanh, hoàn tất, hoàn tác, rỗng theo nhóm. K08 chọn phân loại trước khi thêm. K09 tạo sự kiện điền sẵn từ mục, không mất mục gốc. K10 đổi tên, nhóm, ghi chú. K11 xác nhận xóa đích danh. Giữ trạng thái và thứ tự khi đồng bộ hai máy, thao tác lỗi có hoàn tác.
- Phân biệt Quỹ chung bằng VND nếu đang hoạt động ở một nhánh với xu ảo của R. Không xóa dữ liệu quỹ vì bỏ xu. Giữ .milestones về lịch theo hợp đồng. Không thêm mục ngủ, trạng thái, quỹ, tổng kết hoặc cột mốc cũ vào menu nếu chưa có đường vào.

## G. F01–F08 và G01–G14 · Góc vui

**F01 chỉ có bốn lối vào.** Dùng một danh sách gọn với tiêu đề “Góc vui”, bốn hàng cách nhau bằng đường mảnh, icon riêng, tên, một dòng mô tả hữu ích và chevron. Nếu có dữ liệu thật, dòng phụ có thể là “Đã có câu trả lời của bạn” hoặc “Tiếp tục ván Caro”. Không tạo hàng thứ năm, banner xu, cửa hàng hay thông tin hoạt động của người kia. Gấu bông và xúc xắc là minh họa tĩnh của hàng Góc vui ở B00.

- F02 Câu hỏi hôm nay có minh họa hai cốc nếu asset hiện có, câu hỏi làm trọng tâm, vùng trả lời nhiều dòng và Gửi. F03 đã gửi, chờ, làm mới, đủ hai người mới mở theo quyền, hiển thị câu trả lời song song theo chiều dọc trên XS và hành động nói tiếp trong Chat. Không đọc đáp án còn khóa bằng client. Xử lý qua ngày và mất mạng.
- F04 Bảng vẽ chung dùng canvas chiếm phần chính, thanh màu, độ dày, hoàn tác, lưu. Đồng bộ theo nét và định danh, không ghi đè nét người kia khi hoàn tác. Xác nhận trước khi bỏ bản vẽ chưa lưu. F05 là kết quả lưu bản vẽ vào Album, có nút mở đúng mục và thử lại an toàn.
- F06 Ảnh đôi mỗi ngày là điểm đến của dấu + Album trong bản kiểm kê hiện tại. Mở từ Góc vui, Album và menu Camera nếu nhánh còn hỗ trợ. Dùng cùng một phiên. Đặt chủ đề, gửi mời. F07 hiển thị phần ảnh của mình, chờ người kia, làm mới, chọn ảnh, hủy, hết hạn và tạo lại. F08 ghép đúng hai ảnh theo hướng và tỷ lệ, lưu hoặc mở share sheet khi người dùng yêu cầu. Không tự chuyển sang Chat. Không nhầm F05 lưu tranh với F06 Ảnh đôi.
- G01 mở Trò chơi hai người, có Tiếp tục khi ván còn hiệu lực và đủ tám trò. G02 hiện lượt, kết quả và phản ứng ngắn trong phạm vi ván hiện tại. Không hiển thị chấm online hoặc trạng thái cá nhân. Phân biệt đang chờ, đến lượt, mất mạng, gửi nước đi, kết thúc và đồng bộ lại. Kiểm tra quyền thành viên và lượt ở server. Chống gửi lặp, không cho kết quả API cũ ghi đè vòng mới.

| Trò | Thiết kế và hành vi |
|---|---|
| G03 Caro XO | Bàn 9 × 9 vừa chiều rộng, ô đang chọn khác ô đã chốt, xác nhận/hủy, nhắc lượt, điểm, kết quả, ván mới. Hỗ trợ phóng hoặc điều hướng trợ năng khi ô nhỏ |
| G04 Kéo búa bao | Ba lựa chọn, khóa lựa chọn, chờ, nhắc, mở kết quả sau khi cả hai chốt, vòng tiếp |
| G05–G06 Vẽ và đoán | Phân vai rõ. Người vẽ có từ bí mật và đổi từ, người đoán có ô nhập và phản hồi gần đúng/đúng. Kết thúc đổi vai, không lộ đáp án qua payload không được phép |
| G07 Ai hiểu ai hơn | Câu hỏi, gửi, bỏ qua, chờ, so sánh hai câu, câu tiếp theo |
| G08 Thật hay thử thách | Chọn loại, đổi câu, từ chối, hoàn thành, chuyển lượt. Không phạt khi bỏ qua |
| G09–G10 Đố vui kỷ niệm | Phân biệt chơi và soạn, trống có Tạo câu đố, kiểm tra đáp án, điểm, câu tiếp, thêm và xác nhận xóa câu |
| G11–G12 Vòng quay hẹn hò | Kết quả chung cho cả hai máy, hiện người quay, quay lại, sửa danh sách, thêm/xóa lựa chọn. Chỉ ghi lịch khi bấm xác nhận, không nhân đôi |
| G13–G14 Thử thách | 7 hoặc 30 ngày, gợi ý, ngày đã hoàn tất, đánh dấu/bỏ. Hỏi trước khi đổi chế độ, bảo toàn tiến độ riêng mỗi kỳ |

Giữ luật, số vòng, cơ chế tính điểm và khu vực chơi hiện hành. Không viết lại backend game chỉ để đổi UI. Trò chơi phải hoạt động khi toàn bộ dịch vụ Phòng/Thú/Cây vắng mặt.

## H. S01–S12 · Hồ sơ và Cài đặt

### S01 · Cấu trúc trang

Header có Back và “Cài đặt”. Dùng các nhóm danh sách phân cách nhẹ. Mỗi dòng có icon 20–22 pt, tiêu đề, mô tả thật khi cần, giá trị bên phải hoặc chevron. Không dùng cả chevron và toggle cho cùng hành động. Đặt thao tác tài khoản cuối trang, không để Ngắt kết nối sát một công tắc hay dùng.

| Vị trí | Nội dung | Điểm đến |
|---|---|---|
| Đầu trang | Hai chân dung, tên chung và “Hồ sơ, ngày sinh và ảnh bìa” | S02, cùng điểm đến với B00 |
| Tiện ích | Widget & Thông báo | N01–N07 |
| Bảo mật | Quyền riêng tư & Khóa Face ID, tên đổi theo khả năng máy | S10 |
| Thiết bị | Quyền trên iPhone | S09 |
| Nâng cao | Bản đồ Google Maps và Máy chủ kết nối | S08 và thông tin host, tôn trọng điều kiện build |
| Tài khoản | Đăng xuất, Ngắt kết nối cặp đôi | S06 và S07, tách hai xác nhận |

### S02–S05 · Hồ sơ và ghi chú

- S02 có ảnh bìa chung và hai chân dung ở khu vực chỉnh hồ sơ. Tên chung, nhãn số ngày, ngày bắt đầu và số ngày xem trước dùng cùng công thức Hôm nay. Giữ các trường hiện có của hai người và tùy chỉnh riêng theo quyền, không cập nhật hồ sơ người kia ngoài phạm vi cho phép. Khóa Lưu khi chưa thay đổi, có lỗi hoặc đang ghi. Cập nhật B00, Hôm nay, lịch và Widget theo dữ liệu đã ghi thành công.
- S03 phân biệt rõ “Đổi ảnh bìa” và “Đổi ảnh của mình”. Hai picker có state độc lập, xem trước theo tỷ lệ đích, hủy khôi phục ảnh cũ. Tải iCloud, lỗi decode, quyền giới hạn, mất mạng và retry chỉ ở trường liên quan. Không thay ảnh đang dùng bằng ô trống khi upload lỗi.
- S04 ngày sinh của mình có bật, chọn, bỏ và lưu, hiển thị ngày người ấy nếu được phép. Không mặc định ngày hôm nay là ngày sinh đã lưu. Cập nhật lịch theo ID, không tạo hai mục lặp khi bấm lưu lại.
- S05 ghi chú riêng tách rõ bằng nhãn “Chỉ mình bạn xem được”. Danh sách, số lượng, thêm, chỉnh, hủy, xác nhận xóa và lỗi giữ bản nhập. Chỉ chủ sở hữu đọc/ghi ở server. Không lọt sang hồ sơ chung, Notify, Widget, tìm kiếm chung, preview switcher hoặc cache của tài khoản khác.

### S06–S12 · Quyền và hành động nhạy cảm

- S06 “Đăng xuất khỏi iPhone này?” mô tả tác động đúng với phiên hiện hành. Hủy giữ nguyên, xác nhận kết thúc phiên theo cơ chế thật. Dừng task, subscription, media, loại thông tin hiển thị riêng tư, làm sạch snapshot và cache theo chính sách. Không tự ngắt cặp. Xử lý dữ liệu chưa đồng bộ trước khi loại bỏ.
- S07 “Ngắt kết nối với [tên]?” nêu rõ các thay đổi chia sẻ và quyền hai bên sau khi đọc RPC, chính sách giữ dữ liệu và thu hồi grant thực tế. Nút an toàn “Giữ kết nối”, nút đỏ “Ngắt kết nối”. Chống bấm lặp, xác minh kết quả nếu timeout. Sau thành công dừng mọi chia sẻ của cặp cũ, xóa nội dung cặp khỏi UI, hủy callback cũ, đưa về luồng ghép hợp lệ. Không giả định dữ liệu bị xóa vĩnh viễn.
- S08 chỉ trong build phù hợp. Trường khóa che nội dung, Lưu, Hủy và xác nhận xóa khóa để về bản đồ miễn phí. Không log khóa, không hiển thị nguyên khóa sau lưu. Mục Máy chủ chỉ hiển thị host được phép, không biến thành trình chỉnh URL nếu mã nguồn chỉ đọc.
- S09 giải thích quyền thực sự dùng, phân biệt chưa hỏi, hạn chế, từ chối, đã cấp hoặc giới hạn. Mở Cài đặt iOS theo API app hiện có và đọc lại khi foreground. Không yêu cầu một loạt quyền chỉ vì mở trang. Không thay luồng chia sẻ vị trí.
- S10 giữ biên nhận “Đã xem”, phần trăm pin và đang sạc dùng binding đúng các giá trị, khóa Face ID/mật mã thiết bị. Không còn hideV2World hay thiết lập trạng thái cá nhân. Xác thực thật trước thao tác giảm bảo vệ theo chính sách app. Tách lỗi xác thực, người dùng hủy, máy không hỗ trợ và lỗi đồng bộ. Khi lưu thất bại phục hồi giá trị đã xác nhận, không ghi đè toggle khác vừa sửa. Giữ khả năng mở khóa an toàn sau khi bật.
- S11/S12 nếu chỉ là dialog chết hoặc lặp thì hợp nhất với S06/S07 thành một bộ xử lý và thông điệp thống nhất. Không tạo hai nút đăng xuất hoặc ngắt cặp mới trên cùng đường dẫn. Nếu có điểm mở đang dùng, giữ và gọi cùng logic.

## I. N01–N07 · Widget và Thông báo

Giữ đường vào .widgetAndNotify. Hai khối Widget iPhone và Thông báo. Có thể đẩy cấu hình nâng cao xuống sheet riêng. Tách quyền hệ thống, cấu hình dịch vụ và quyền thiết bị. Hiện đúng tính năng của build thực, không thêm quyền trả phí để buộc bản SideStore hoạt động.

1. N01 xem trước Widget bằng dữ liệu được phép, công tắc dùng ảnh người ấy theo chính sách hiện có, mô tả kích hoạt Core/Full, nút làm mới và thiết bị đã ghép. Tôn trọng WidgetKit Small/Medium hiện có và Scriptable dự phòng. Không hứa Large hay Lock Screen nếu không có target. Không thay thiết kế extension độc lập trong phạm vi này.
2. N02 mã thủ công sáu ký tự theo định dạng server, paste, xóa, hết hạn, sai mã, sai loại, đã dùng, duyệt thành công. Kiểm tra purpose widgetkit hay scriptable thật ở từng nhánh. Không dán nhãn Scriptable cho một thao tác chỉ cấp WidgetKit. Không tự chuyển loại mã. Giữ luồng gọi app bằng link.
3. N03 nhắc lịch cục bộ tách khỏi Web Push. Trạng thái chưa xin, đã cấp, từ chối, vào Cài đặt và đọc lại. Giữ tùy chọn xem trước nội dung và cách dùng UsTwo Notify khi app đóng. Không gợi ý trạng thái hoạt động.
4. N04 kết nối Notify theo luồng xin mã, duyệt, mở URL bên ngoài được phép, quay lại và kiểm tra kết quả. N05 cấu hình URL hợp lệ và mã thủ công purpose notify. Không coi mở trình duyệt là ghép thành công, không log mã hoặc URL chứa token. Thiếu cấu hình có hướng dẫn rõ, không giả lập dịch vụ thành công.
5. N06 tách danh sách grant của WidgetKit/Scriptable và Notify. Tên thiết bị, loại, lần hoạt động cuối nếu có, quyền còn hiệu lực, xác nhận thu hồi đúng một thiết bị. Lỗi giữ trạng thái đúng theo server, không vô tình thu hồi toàn bộ. Che thông tin nhạy cảm khi khóa, đổi tài khoản hoặc ngắt cặp.
6. N07 giữ nhắc lịch trước 15 phút khi đủ thời gian, đúng giờ và kỷ niệm lặp theo quy tắc hiện có. Sửa/xóa sự kiện phải cập nhật/hủy đúng lịch. Không hủy toàn bộ notification để gỡ R. Không thêm N08/N09 Phím tắt trạng thái hoặc tự suy đoán trở lại.
7. Hồi quy W01–W10 ở điểm nối hiện có gồm gallery, cấu hình, ghép, Small và Medium có/không ảnh, offline, làm mới, link, Scriptable. Không tự viết lại website Notify hoặc script ngoài repo. Nếu thiếu file thật, ghi rõ phần chưa xác minh.

## J. Kết nối và bảo toàn dữ liệu

Trước khi triển khai, lập bảng từng màn → View/route → nguồn đọc/ghi thật → điều kiện quyền → kết quả và lỗi. Cập nhật bảng sau sửa. Đọc migration theo thứ tự kể cả bản vá, không suy ra API từ tiêu đề giao diện. Dưới đây là đầu mối cần kiểm tra, không phải yêu cầu mỗi view tự truy vấn.

| Nhóm | Nguồn tham chiếu |
|---|---|
| B | moments, media, memory_pins, seenStore, RPC xóa và snapshot. Không tự chuyển Album đang đọc moments sang albums/album_items chỉ vì thấy tên bảng |
| J/L | journal_entries, letters, scheduled_deliveries, media và các hàm mở, hủy, đổi quà hiện có |
| K/F | calendar_events, shared_lists, duo_sessions, daily_questions, daily_answers và luồng lưu bản vẽ thực tế |
| G | game_sessions, game_moves và migration merge game state |
| S | profile_fields, viewer_overrides, private_notes, sharing_settings, liên kết người dùng/cặp, bảo vệ thiết bị cục bộ |
| N | companion_pairings, widget_grants, web_push_subscriptions, notification_preferences, notification_deliveries và các endpoint đang dùng |

Dùng gateway thật, mock cho Preview/test. Tách state ngắn hạn của form khỏi dữ liệu được đồng bộ. Đọc prefix/cursor đúng API, tránh gọi lại theo mỗi render, hủy task cũ khi đổi phiên, kiểm tra ID trước khi cập nhật. Dùng RLS và quyền ở server, không public bucket, không đưa service role vào iOS. Tách người xem, cặp và phiên ghép trong cache. Các tác vụ ghi phải có cách chống submit lặp, xác nhận kết quả và retry đúng đối tượng. Không báo đã lưu nếu chưa có xác nhận hoặc trạng thái chờ đồng bộ tin cậy. Khi API thiếu, ghi rõ và triển khai phần độc lập, không tạo nút giả. Chỉ thêm migration tương thích khi chứng minh cần thiết, kèm test và rollback.

## K. Kế hoạch thực thi và nghiệm thu

Làm tuần tự các lượt dưới đây trong cùng nhiệm vụ, tự tiếp tục sau mỗi lượt. Không đợi tôi xác nhận từng màn.

1. Lập inventory từ nhánh hiện tại, rà deep link và phạm vi R. Tách phụ thuộc và gỡ R. Kiểm tra đường vào cũ và build.
2. Hoàn thiện theme, B00–B11, kiểm tra Album từ mọi điểm vào và sửa lưu nhiều, video, dữ liệu cũ.
3. Hoàn thiện J, L, K và điểm nối lịch, hồ sơ, thông báo.
4. Hoàn thiện F, G và kiểm thử hai vai, mất kết nối và đồng bộ lại.
5. Hoàn thiện S, N, xác minh bảo mật và hồi quy Widget. Chạy kiểm chứng toàn bộ và cập nhật tài liệu.

Mỗi mã trong phụ lục phải có dòng trong checklist với đường vào, hành động, kết quả mong đợi, file đã thay đổi, trạng thái đạt/lỗi/chưa chạy/đã gộp/đã bỏ và bằng chứng. Bổ sung các case sau ngoài test riêng B00–B02.

| ID kiểm thử | Điều kiện nghiệm thu |
|---|---|
| REMOVE | Cài mới và nâng cấp, link .pet, restore path cũ, cờ true/false, foreground và Preview đều không mở/tải R. Không build USDZ chỉ dùng cho R. Không mất tính năng game hay câu hỏi |
| NAV | 5 hàng B00 và 2 lối hồ sơ/cài đặt, URL thư khi khóa, Back, mất quyền và khởi động lạnh đúng đích, không đẩy lặp |
| ALBUM | Lưu lô có mục đã lưu, mở lại app vẫn còn, người kia không bị thay đổi. Video poster JPEG, swipe/zoom, thử xóa ảnh người khác, xóa lỗi và thu hồi trong lúc xem |
| PIN | Thêm, sửa, bỏ chọn ảnh, từ chối GPS, xóa ghim giữ ảnh, không đổi bản đồ theo dõi |
| JOURNAL | Hủy form giữ nháp, chỉnh ảnh, lưu từ Album hai lần khi mạng chậm, xung đột sửa/xóa, không tạo trang trùng do retry |
| LETTER | Thư chưa tới giờ, Face ID bị hủy, hai máy mở cùng lúc, link cũ, thu hồi, đổi phiếu hai lần, hủy trước hạn sát giờ |
| CALENDAR | Ngày sinh, năm nhuận, chuyển tháng, sửa và hủy nhắc, tạo lịch từ danh sách giữ bản gốc |
| FUN | Bốn lối hoạt động, câu trả lời chờ cả hai, đồng thời vẽ, lưu tranh, phiên ảnh đôi thiếu một người, hết hạn và hoàn tất |
| GAMES | Chạy từng trò bằng hai vai A/B, đổi lượt, gửi lặp, reconnect, kết quả chung, giữ tiến độ 7/30 ngày, không phụ thuộc xu |
| PROFILE | Hai picker độc lập, lỗi upload, sinh nhật bị bỏ, ghi chú chỉ chủ sở hữu, dữ liệu cá nhân không sang phiên khác |
| SETTINGS | Toggle ghi lỗi, khóa app, hủy xác thực, đăng xuất so với ngắt cặp, không còn switch R, host/khóa không lộ |
| NOTIFY | Mã sai purpose, hết hạn, URL sai, không có extension, off/on quyền, thu hồi đúng một grant, snapshot người cũ biến mất |
| UI | XS và máy lớn, tên tiếng Việt dài, cỡ chữ lớn, VoiceOver, Reduce Motion, bàn phím, offline, Preview không truy cập production |

Dùng test unit, UI, gateway spy, fixture hai người và môi trường test phù hợp. Chạy git diff --check và các lệnh thực tế trong repo. Khi có macOS, chạy Xcode theo scheme hiện tại và chụp từng luồng chính. Nếu chỉ Windows, kiểm tra tĩnh, test khả dụng và dùng cấu hình GitHub Actions có sẵn trong phạm vi được phép. Không coi Preview hay mockup là bằng chứng hoạt động trên máy thật. Không tuyên bố đã build nếu chưa có log.

Bàn giao thay đổi trong repository, checklist và ảnh chụp thực tế nếu chạy được. Tóm tắt file sửa, lỗi xác minh, phần đã gỡ, tính năng đã gộp và nơi thay thế, dữ liệu đã giữ, test đã chạy cùng kết quả và giới hạn. Không tự dừng vì một module không build được nếu còn phần độc lập có thể hoàn thiện.

## Phụ lục 1 · Chi tiết chuẩn B00–B02

Quy tắc sau là một phần của nhiệm vụ tổng. Áp dụng trong lượt Album, không kết thúc công việc sau phụ lục này.

Mở B00-B02-Mockup.png. Từ trái qua phải là tab B00 Hai đứa, B01 Album ảnh và B02 bảng lọc phủ lên B01. Ảnh chốt bố cục, nét vẽ, màu và thứ bậc chữ. Các quy tắc dưới đây ưu tiên khi ảnh tĩnh không mô tả được hành vi. Dùng SwiftUI native. Không chèn nguyên mockup vào app, không dựng khung iPhone, Dynamic Island, nhãn mã màn, thanh trạng thái giả hoặc số đếm mẫu trong production.

Đọc quy ước repo, git status/diff, ios/project.yml và workflow hiện hành. Không ghi đè thay đổi cá nhân. Tìm các symbol tương ứng nếu nhánh đã đổi. Đối chiếu và sửa lỗi còn tồn tại, giữ bản sửa đã có và thêm test hồi quy. Không chỉnh thiết kế các nhóm ngoài phạm vi. Giữ deployment target, Preview Mode, Core/Full, Appetize, GitHub Actions, SideStore và signing hiện tại. Không đẩy code, triển khai migration lên production hay xóa dữ liệu thật.

| Tệp trong ios/UsTwo | Việc phải kiểm tra |
|---|---|
| Features/Us/UsTabView.swift | UsTabView, env.usPath, coupleHeadingTitle, destinationView, unreadLettersCount, hai avatar và 5 NavigationLink |
| DesignSystem/Components.swift | UsTwoV6ArtworkKind, UsTwoV6ArtworkIcon, UsTwoV6UsRow. Bản tham chiếu dùng hình 46 pt, hàng tối thiểu 60 pt. Xem nơi dùng chung trước khi đổi |
| Resources/V6Icons.xcassets | Năm bộ ảnh đang tồn tại. Giữ tên và target membership |
| Features/Us/Memories/AlbumAndMemoryMapView.swift | AlbumAndMemoryMapView, AlbumFilter, filteredMoments, groupedByMonth, AlbumGridTile, columnCount, selectedSection, selectedIds, activeDetailMoment, các sheet bản đồ |
| Core/Network/BackendGateway.swift và SupabaseBackendGateway.swift | MomentItem, fetchMoments(coupleId:limit:), fetchPartnerMomentsPage, các đường tải metadata, thumbnail và media gốc |
| AppEnvironment, cache, đồng bộ, Supabase migrations | Nguồn env.moments và giới hạn tải, recall, RLS, quyền media, thời gian, dữ liệu mẫu và xóa cache khi đổi phiên |

### 2. Tích hợp tranh thật

Trong gói ZIP, thư mục ios/UsTwo/Resources/V6Icons.xcassets/ chứa đúng năm PNG thay thế trong các thư mục .imageset tương ứng. Chỉ chép từng PNG vào bộ ảnh đang dùng. Không thay cả catalog hoặc xóa Contents.json. Trong bản tham chiếu, tên file trùng tên imageset và PNG nằm ở slot universal 3x. Kiểm tra lại trên nhánh thực, không tạo tên asset trùng trong catalog khác. Nếu catalog đã di chuyển, ánh xạ đúng theo enum.

| Hàng | PNG 512 × 512 RGBA | Enum | Đích |
|---|---|---|---|
| Album ảnh | us_icon_album.png | .album | .albumAndMemoryMap |
| Nhật ký | us_icon_journal.png | .journal | .journal |
| Thư | us_icon_letters.png | .letters | .letters |
| Lịch chung | us_icon_calendar.png | .calendar | .calendarAndLists |
| Góc vui | us_icon_fun.png | .fun | .funHub |

Dùng .renderingMode(.original), .resizable(), .interpolation(.high), .scaledToFit(). Không tint, không mask, không bo khung vuông, không nền phụ, không dùng emoji hay SF Symbols thay tranh. Giữ fallback hiện có khi thiếu tệp nhưng phải báo lỗi trong test nếu UIImage(named:) trả nil. Ảnh trang trí ẩn với VoiceOver. Bảo đảm alpha thực, không nền caro và không cắt đầu bút, vòng lịch hoặc xúc xắc. Kiểm tra màn khác đang dùng chung bộ tranh. Nếu thay đổi kích thước chỉ dành cho B00, truyền tham số cục bộ.

### 3. Quy chuẩn chung

Chỉ giao diện sáng. Dùng UsTwoTheme trước khi bổ sung token. Nền #FFFCFA, đỏ rượu #800F2F, chữ #261B19, phụ #746762, nền điều khiển #F4EEEB, separator mảnh #E7DEDA. Tiêu đề dùng serif hiện có hỗ trợ dấu tiếng Việt, nội dung SF Pro. Không làm bảng thống kê, card lồng nhau, gradient, bóng nặng, thanh trạng thái cá nhân, online hoặc tương tác nhanh. Giữ safe area, tab bar hệ thống và điều hướng đang có.

Mục tiêu iPhone XS 375 × 812 pt. Dùng kích thước khả dụng và Dynamic Type, không nhân tỷ lệ từ ảnh chụp. Vùng chạm tối thiểu 44 × 44 pt. VoiceOver đọc tiêu đề, trạng thái chọn và số đếm. Dấu chọn và nhãn phải đủ để nhận biết ngoài màu. Ưu tiên thao tác gốc iOS, phản hồi nhấn nhẹ 100–140 ms, thay đổi kết quả 150–180 ms. Tôn trọng Reduce Motion, giảm chuyển động và không nháy lại toàn lưới.

### 4. B00 · Hai đứa

#### Bố cục từ trên xuống

1. Header lề ngang 18 pt, tiêu đề “Hai đứa” serif đậm 32–34 pt màu rượu. Bánh răng gearshape 21–23 pt bên phải, nhãn “Cài đặt”, tới .settingsHub. Chỉ một tiêu đề, không thêm nút quay lại ở tab gốc.
2. Hàng hồ sơ không viền, nền chung. Hai ảnh tròn 54–62 pt, chồng 10–14 pt, viền 2 pt màu nền. Ảnh thật từ resolvedSelfAvatarData và resolvedPartnerAvatarData, thiếu ảnh thì initials có dấu. Tên riêng của mối quan hệ nếu không trống, nếu thiếu dùng selfDisplayLabel và partnerDisplayLabel ghép bằng &. Tên 19–21 pt semibold, phụ “Hồ sơ của hai đứa” 14 pt. Chevron phải. Cả hàng mở .profileHub. Tên dài cho hai dòng, không đẩy mất chevron. Giữ ngày sinh và ghi chú ở trang hồ sơ. Không lặp bìa hoặc ngày yêu của Hôm nay.
3. Năm hàng theo đúng thứ tự mục 2, mỗi hàng là một NavigationLink toàn chiều rộng. Cột hình cố định khoảng 100–116 pt, khung hình vuông khoảng 96–108 pt có sẵn khoảng trống alpha, căn giữa theo chiều cao. Hàng khoảng 96–108 pt trên XS, co hợp lý trên máy thấp, cho phép cuộn. Chữ 18–20 pt semibold căn cùng trục. Chevron 13–15 pt bên phải. Ngăn bằng đường mảnh, không bọc từng hàng trong card.
4. Hàng Thư dùng env.unreadLettersCount, chỉ hiện số dương, capsule đỏ chữ trắng 12–13 pt, 99+ khi hơn 99 và VoiceOver đọc số thực. Đọc thư thành công cập nhật theo store hiện có. Bấm hàng mở danh sách thư, không tự đánh dấu đã đọc.
5. Giữ đúng Hôm nay, Bản đồ, Khoảnh khắc, Chat, Hai đứa. Tab cuối tim đặc đỏ. Không thêm TabView hoặc NavigationStack lồng. Tôn trọng env.usPath, back swipe và các URL mở thư, album, hồ sơ.

### Dữ liệu và tình huống biên

Tái sử dụng dữ liệu hồ sơ và thư của phiên hiện hành. Không thêm request khi mỗi hàng xuất hiện. Mất mạng vẫn mở được các đích có cache hợp lệ, cập nhật khi kết nối lại. Chưa nạp xong chỉ dùng placeholder cho avatar và tên, không khóa menu. Khi đổi tài khoản hoặc ngắt cặp, hủy tác vụ và bỏ dữ liệu phiên trước.

### 5. B01 · Album ảnh

#### Bố cục và thao tác

| Vùng | Quy cách và kết quả |
|---|---|
| Navigation | Back trái, “Album ảnh” serif 27–30 pt, dấu + và “Chọn” bên phải. Tránh trùng toolbar với header cũ. Nếu cỡ chữ lớn, chuyển tiêu đề xuống hàng riêng |
| Dấu + | Trong Ảnh mở đúng Ảnh đôi F06 như hiện tại, nhãn VoiceOver “Tạo ảnh đôi”. Trong Địa điểm giữ thao tác thêm ghim B07. Không đổi thành mở camera Chat |
| Chọn | Vào B03, đổi thành Xong. Chạm ô khi chọn chỉ đổi selectedIds. Giữ chức năng lưu vào Đã lưu, không coi đó là lưu ra thư viện iOS |
| Ảnh và Địa điểm | Hai đoạn bằng nhau cao 34–38 pt, nền trung tính, mục chọn đỏ chữ trắng. Ảnh là lưới ảnh và video. Địa điểm mở B06 giữ nguyên bộ lọc ghim riêng, không đổi quyền chia sẻ vị trí |
| Tìm kiếm | Cao khoảng 40 pt, lề 14–16 pt, magnifyingglass, “Tìm chú thích, ngày tháng”, xóa chữ khi có nội dung. Xóa chữ không đổi bộ lọc. Vuốt để thu bàn phím |
| Lọc | Tất cả, Video bên trái dạng viên, Lọc thêm với slider.horizontal.3 bên phải. Giữ nút chuyển 2/3 cột của nguồn bằng icon lưới cạnh Lọc thêm. Nếu thiếu chiều rộng, chuyển tùy chọn lưới xuống B02, không mất chức năng |
| Tháng | Tiêu đề serif đỏ 21–24 pt, phải “9 mục” theo kết quả thực. Năm hiện tại “Tháng 12”, năm khác “Tháng 12, 2025”. Không gộp cùng tháng khác năm |
| Lưới | LazyVGrid 3 cột mặc định hoặc 2 theo lựa chọn, khoảng 3–4 pt, lề 12–16 pt. Ô vuông bo 8–10 pt, scaledToFill chỉ cho thumbnail. Video có play trắng và thời lượng m:ss trên nền đen mờ góc dưới phải. Thiếu thời lượng chỉ dùng icon |
| Chạm ô thường | Mở B04 theo moment.id, giữ ảnh gốc đúng tỷ lệ khi xem, giữ nguyên quyền tác giả và hành động có sẵn. Khi đóng, quay đúng tháng và vị trí. Không tự gửi nội dung sang Chat |

Giữ trạng thái tìm kiếm, cột và bộ lọc khi xem chi tiết hoặc chuyển Địa điểm rồi trở lại. Khi đang chọn nhiều, không cho thao tác hàng loạt lên các ID ẩn mà người dùng không biết. Ưu tiên yêu cầu Xong trước khi đổi tập kết quả, luôn loại ID đã thu hồi. Không xóa lựa chọn chỉ vì tải thêm trang. Dùng tổng “mục” cho tập có cả video. Tôn trọng nguồn mở B01 từ T11/F06, back về đúng nơi gọi.

### Tìm kiếm và sắp xếp

- Tìm chú thích không phân biệt hoa thường, dấu tiếng Việt, xử lý đ/Đ và khoảng trắng. Giữ tìm “của mình”, “từ người ấy”, bổ sung tên hiển thị thật. Không log câu tìm kiếm.
- Giữ tháng/năm, “tháng 12 2026”, “12/2026”, “2026”. Bổ sung d/M, dd/MM, d/M/yyyy, dd/MM/yyyy và yyyy-MM-dd. Với d/M không có năm, tìm ngày và tháng qua mọi năm trong Album. Phân tích chuỗi ngày trọn vẹn, không dùng contains khiến 2/2026 khớp 12/2026. Không tự biến 31/02 thành ngày tháng 3. Với ngày không hợp lệ hiện hướng dẫn sửa.
- Tính ngày và tháng theo cùng múi giờ hiển thị của app. Lọc theo khoảng từ đầu ngày đến trước đầu ngày tiếp theo khi có năm. Không cộng cố định 86400 giây. Không hardcode năm 2026. Dùng thời điểm createdAt thực.
- Áp dụng quyền và loại bản ghi không còn hợp lệ trước, sau đó lọc, tìm, sắp xếp createdAt giảm dần và id ổn định khi trùng giờ, rồi nhóm theo tháng. Số lượng từng tháng khớp kết quả. Không nhận kết quả tìm cũ khi người dùng đã gõ tiếp. Debounce khoảng 250 ms cho truy vấn tốn chi phí.
- Nếu tải từng trang, không gọi số đang có là tổng toàn tháng khi chưa biết. Hiển thị “Đã tải 9 mục” hoặc số tổng từ truy vấn được phép. Tìm kiếm phải tiếp cận cả bản ghi cũ, không kết luận rỗng từ trang đầu.

### 6. B02 · Lọc Album

Thay Menu cũ bằng .sheet gốc iOS. Nền kem, drag indicator, góc trên khoảng 24 pt, tiêu đề “Lọc Album” serif đỏ 24 pt và nút x bên phải. Chiều cao theo nội dung khoảng 50–60% màn hình, cho mở lớn và cuộn khi chữ lớn. Sheet phủ cả tab bar, không để tab bar bên dưới nhận chạm. Ảnh mẫu vẫn vẽ thanh tab ở đáy, cần sửa điểm này khi triển khai.

Giữ năm dòng và cách trình bày của ảnh, icon nét 18–20 pt bên trái, tên 16–17 pt, dấu tích đỏ bên phải, chiều cao tối thiểu 48 pt. Để hỗ trợ lọc kết hợp, thêm nút “Áp dụng” nổi bật cạnh hoặc dưới “Đặt lại bộ lọc” ở đáy. Đây là điều chỉnh có chủ đích so với ảnh.

| Điều khiển | Quy tắc |
|---|---|
| Tất cả trong sheet | Xóa cả ba tiêu chí nháp, chỉ có dấu tích khi không còn tiêu chí. Không xóa từ khóa |
| Video | Bật hoặc tắt giới hạn chỉ video, kết hợp được với người gửi và Widget |
| Từ An | Dùng tên người ấy thực tế, mặc định “Từ người ấy”. Chọn sẽ bỏ Của mình, chạm lại bỏ giới hạn người gửi |
| Của mình | Loại trừ Từ An, chạm lại để trở về cả hai |
| Cho phép hiển thị trên Widget | Chỉ lọc theo allowWidget == true. Không thay đổi quyền, không sửa dữ liệu, không tự ghim lên Widget |
| Đặt lại bộ lọc | Đưa bản nháp về mặc định, giữ từ khóa và số cột. Chỉ ghi nhận khi Áp dụng |
| Áp dụng | Ghi một lần, đóng bảng và cập nhật cả chips, số đếm, lưới. Nếu cùng điều kiện giữ vị trí cuộn |
| X, vuốt xuống, hủy | Bỏ nháp, giữ bộ lọc đã áp dụng, từ khóa và vị trí trước khi mở |

Thay enum một lựa chọn bằng kiểu giá trị có ba chiều độc lập, ví dụ videoOnly Bool, sender any/self/partner, widgetOnly Bool. Dùng appliedFilter và draftFilter. Các chiều kết hợp bằng AND. Ví dụ bật Video + Từ An + Widget chỉ trả video do An gửi có allowWidget. Không cho hai lựa chọn người gửi cùng bật. Không biến lỗi thiếu activeUserId thành tất cả đều của người ấy.

Ngoài sheet, “Tất cả” xóa toàn bộ bộ lọc ngay, giữ từ khóa. “Video” đổi videoOnly, giữ hai chiều kia. “Lọc thêm” hiện số tiêu chí phụ khi có, ví dụ “Lọc thêm (2)”, có nhãn VoiceOver mô tả đầy đủ. Không tô Tất cả khi còn tiêu chí. Khi mở lại sheet phải phản ánh chính xác điều kiện đang áp dụng. Chỉ reset khi người dùng chủ động hoặc đổi phiên/cặp.

### 7. Sửa dữ liệu và hiệu năng

1. **Video bị bỏ sót.** Bản tham chiếu kiểm tra isMP4VideoData trên localThumbnailData hoặc mediaCache. Poster JPEG của video luôn có thể bị coi là ảnh, thiếu cache cũng bị bỏ qua. Dùng media.media_kind làm nguồn chính, mime_type làm dự phòng nếu thiếu loại, duration_seconds cho nhãn. Không dò MP4 từ poster, không tải video để phân loại. Dùng cùng quy tắc cho bộ lọc, biểu tượng và trình xem.
2. **DTO thiếu metadata.** Kiểm tra bảng moments với id, couple_id, sender_id, media_id, caption, allow_widget, recalled_at, created_at và quan hệ media qua media_id. Kiểm chứng khóa ngoại, tên cột, quyền đọc trước khi đổi truy vấn. Dùng embed được cấp quyền hoặc một truy vấn theo lô ID mỗi trang. Bổ sung trường optional cho MomentItem hoặc projection Album riêng, cập nhật initializer, Codable, mock, preview và đường refresh. Bản cache cũ vẫn giải mã được. Thiếu metadata thì hiện trạng thái đang xác định hoặc lỗi tải lại, không kết luận không có video nếu chưa đủ dữ liệu.
3. **Giới hạn lịch sử.** Kiểm tra fetchMoments(limit:) và dữ liệu thực trong env.moments. Không dùng fetchPartnerMomentsPage nguyên trạng cho Album hai người. Nếu nguồn đang bị cắt, dùng truy vấn phân trang cho cả hai, theo cặp và cursor (created_at, id) giảm dần, ổn định, không trùng. Đặt điều kiện tìm kiếm và bộ lọc trước giới hạn truy vấn khi có thể. Nếu lọc trên client, tiếp tục đọc trang metadata có giới hạn tới khi đủ kết quả hoặc hết, có thể hủy. Không tải toàn bộ file gốc. Không làm biến mất tin mới khỏi tab Khoảnh khắc do dùng chung store với trang Album đã lọc.
4. **Tải và cache.** Ưu tiên thumbnail_path có quyền hoặc preview local, giảm kích thước theo ô. Gộp request trùng, hủy tác vụ ngoài màn hình khi phù hợp, kiểm tra ID và phiên sau await. Khi cuộn lưới không tải MP4 gốc. Không tạo AVPlayer mỗi ô. Tái sử dụng loader T18 nếu tương thích và vẫn phân quyền đúng. Cập nhật phần thay đổi qua cơ chế đồng bộ hiện có, tránh subscription trùng. Không tự đánh dấu đã xem chỉ vì tải thumbnail.
5. **Riêng tư.** Chỉ đọc dữ liệu cặp hiện tại được server cấp quyền. Không hiển thị tin Chat riêng, ảnh một lần, nội dung thu hồi hoặc chưa được phép xem qua Album. Không mở rộng RLS, không public bucket, không dùng service role trên máy. Không để cache của cặp cũ lọt sang phiên mới. Không ghi token, đường dẫn ký hoặc nội dung riêng tư vào log. Lọc không có thao tác ghi Supabase. Chỉ viết migration khi thực sự cần, kèm kiểm thử quyền và rollback.

### 8. Trạng thái và phản hồi

| Tình huống | Phản hồi |
|---|---|
| Đang tải lần đầu | Skeleton tiêu đề tháng và 6 ô theo số cột, không hiện rỗng quá sớm |
| Album chưa có nội dung | “Album đang chờ ảnh đầu tiên”, nút “Mở Khoảnh khắc” đi tới tab hiện có |
| Không khớp | “Không tìm thấy ảnh hoặc video phù hợp”, cho xóa từ khóa hoặc xóa bộ lọc độc lập |
| Lỗi trang tiếp theo | Giữ các ô đã có, footer “Chưa tải được thêm” và Thử lại đúng cursor |
| Lỗi một ô | Giữ khung, nút Thử lại đúng media, không mở B04 khi nhấn thử lại |
| Mất mạng | Giữ cache được phép, báo “Đang xem nội dung đã tải”. Nếu chưa có cache, cho Thử lại. Không khẳng định kết quả đã đầy đủ |
| Thu hồi khi đang chọn hoặc đang xem | Gỡ ô và ID, cập nhật số đếm, đóng nội dung không còn quyền, thông báo gọn |
| Hết phiên hoặc đổi cặp | Hủy request, xóa nội dung nhạy cảm khỏi UI, về luồng xác thực hiện có |

### 9. Kiểm thử bắt buộc

Dùng fixture cục bộ hoặc môi trường test, không dùng dữ liệu thật. Preview phải có đủ ba cảnh sát ảnh, thêm bản chữ lớn, offline, album rỗng và một bộ lọc kết hợp. Dùng unit test cho bộ lọc và ngày, spy gateway cho số lượt tải, UI test cho điều hướng. Không ghi đạt cho test chưa chạy.

| ID | Tình huống và kết quả phải kiểm chứng |
|---|---|
| B00-01 | Cả 5 UIImage(named:) nạp thành công, không tint, không nền trắng, không dùng fallback. So trên nền sáng và màu đối chiếu |
| B00-02 | Hai avatar thiếu/đủ, tên dài, badge 0/2/105. Cả năm hàng, hồ sơ và bánh răng mở đúng đích, back đúng một cấp |
| B00-03 | Kiểm tra XS 375 × 812 pt và máy lớn, chữ phóng to, VoiceOver, safe area, tab cuối được chọn |
| B01-01 | Lưới 2 và 3 cột, tháng khác năm, hai ID cùng thời điểm, phân trang không mất hoặc nhân đôi |
| B01-02 | Tìm “ca phe” khớp “Cà phê”, tên người gửi, d/M, 29/02/2024, 31/02, 2/2026 không khớp 12/2026, gần nửa đêm đúng múi giờ |
| B01-03 | Video poster JPEG, cache lạnh và video thiếu thời lượng đều lọc đúng khi có media_kind. 0 tải MP4 để lọc hoặc cuộn |
| B01-04 | Trang đầu không khớp, trang sau có kết quả của cả hai người. Không hiện rỗng giả hay bỏ bản ghi của mình |
| B01-05 | B03 chọn nhiều, B04 chi tiết, B06 địa điểm, B07 thêm ghim và F06 ảnh đôi mở đúng. Không mất vị trí khi quay lại |
| B01-06 | Lỗi mạng, file hỏng, thu hồi, đổi cặp và callback cũ. Không hiển thị nội dung trái quyền hoặc loading vô hạn |
| B02-01 | Test đủ 12 tổ hợp 2 trạng thái video × 3 người gửi × 2 trạng thái Widget cùng từ khóa. Kết quả, badge và số tháng khớp |
| B02-02 | Mở, sửa, X hoặc kéo đóng không đổi kết quả. Áp dụng rồi mở lại giữ đúng lựa chọn. Đặt lại không xóa từ khóa |
| B02-03 | Khi sheet mở không thể đổi tab bên dưới. Chạm Widget không ghi DB. Bộ lọc B06 độc lập với B02 |


## Phụ lục 2 · Danh sách kiểm tra theo mã nguồn tham chiếu

Đây là dữ liệu kiểm kê trước khi sửa. Số dòng có thể dịch chuyển. Mô tả ở cột cuối ghi nhận hành vi cũ cần đối chiếu, không phải chỉ thị khôi phục lỗi hay tính năng bị bỏ. Ưu tiên mục A–K. R là danh sách loại bỏ. W, M, X và N08–N09 chỉ để kiểm tra tương thích theo phạm vi đã nêu. Không tạo các màn ẩn mới.


| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| M04 | Địa điểm quen thuộc | SavedPlacesView:9 | Danh sách tên/bán kính hoặc rỗng, sửa và xóa. Cũng có đích .savedPlaces. |
| M05 | Thêm địa điểm | SavedPlacesView:85 | Tìm địa chỉ, kết quả, vị trí hiện tại, bán kính, tùy chọn báo đến/rời và lời nhắn cho từng sự kiện. |
| M06 | Sửa địa điểm | SavedPlacesView:94 | SavedPlaceEditorSheet dòng 141 nạp dữ liệu, lưu hoặc hủy. Kiểm tra khi thiếu tọa độ. |
| M07 | Xóa địa điểm quen | SavedPlacesView:Xóa | Giữ thao tác xóa. Chưa thấy hộp xác nhận riêng tại đây, đề xuất hoàn tác. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| B00 | Hai đứa | UsTabView:9 | NavigationStack, hồ sơ, bánh răng, Album, Nhật ký, Thư và số chưa đọc, Lịch chung và Góc vui. |
| B01 | Album theo tháng | AlbumAndMemoryMapView:14 | Ảnh, video, tìm theo chú thích và thời gian, lưới tháng, số mục, trống và lối sang Khoảnh khắc. Dấu cộng ở đây mở Ảnh đôi. |
| B02 | Lọc Album | AlbumAndMemoryMapView:283 | Theo người gửi, mục cho phép Widget, bộ lọc video, đặt lại. |
| B03 | Chọn nhiều ảnh | AlbumAndMemoryMapView:168 | Số đã chọn, lưu vào Đã lưu, Xong, thoát lựa chọn. Không đồng nhất Đã lưu với bản sao vào Thư viện iOS. |
| B04 | Chi tiết ảnh Album | AlbumAndMemoryMapView:681 | Ảnh hoặc video, tác giả, đánh dấu lưu, trả lời qua Chat, lưu Nhật ký, xóa nếu là người gửi. |
| B05 | Xóa từ Album | AlbumAndMemoryMapView:808 | Cảnh báo ảnh hưởng cả hai người ở ba bề mặt, hủy hoặc xóa. |
| B06 | Bản đồ kỷ niệm | AlbumAndMemoryMapView:429 | Địa điểm đã đến hoặc dự định, bản đồ ghim ảnh và danh sách, lọc, chưa có ghim, lỗi lưu. Độc lập với bản đồ theo dõi. |
| B07 | Thêm ghim | AlbumAndMemoryMapView:1172 | Tên, ghi chú, đã đến/dự định, chọn ảnh trên máy hoặc Album, tìm tọa độ từ hai ký tự, vị trí hiện tại, chưa chọn, lưu. |
| B08 | Xem địa điểm | AlbumAndMemoryMapView:875 | Ảnh, tên, trạng thái, ghi chú, ngày, chỉ đường, sửa hoặc xóa. |
| B09 | Sửa ghim | AlbumAndMemoryMapView:934 | Đổi ảnh, tên, ghi chú và trạng thái. Dùng cùng sheet với chi tiết. |
| B10 | Xóa địa điểm kỷ niệm | AlbumAndMemoryMapView:1069 | Xác nhận xóa ghim, hủy. Phân biệt với xóa ảnh khỏi Album. |
| B11 | Ảnh cho ghim | AlbumAndMemoryMapView:1210 | Hai điểm mở PhotosPicker dòng 1210 và 934. Khi tạo còn có dải chọn từ Album trong ứng dụng. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| J01 | Nhật ký chung | JournalView:8 | Danh sách thẻ, trống và viết trang đầu tiên, lỗi và thử lại. |
| J02 | Đọc một trang | JournalView:83 | Nội dung, ảnh, thông tin ngày và nơi, đóng. |
| J03 | Viết nhật ký | JournalView:82 | Tiêu đề, ngày, địa điểm, ảnh tùy chọn, nội dung, nháp cục bộ, trạng thái lưu hoặc đóng. |
| J04 | Tác vụ nhật ký | JournalView:136 | Nhấn giữ thẻ, sửa hoặc xóa. |
| J05 | Sửa một trang | JournalView:82 | Nạp nội dung cũ vào composer, thay hoặc bỏ ảnh, lưu cập nhật. |
| J06 | Xóa trang vĩnh viễn | JournalView:84 | Tên trang, xóa hoặc hủy. |
| J07 | Chọn và bỏ ảnh nhật ký | JournalView:239 | Thư viện, đóng, bỏ ảnh, hiển thị ảnh đã tải qua JournalPhotoView. Không dùng ảnh chỉ xem một lần. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| L01 | Thư đến | LettersHubView:10 | Thư của mình nhận, trạng thái đã mở, chưa mở, còn niêm phong hoặc trống, viết thư. |
| L02 | Thư đã gửi | LettersHubView:66 | Theo dõi thư gửi và hẹn giờ. Hủy trước hạn là tác vụ riêng trên mục đủ điều kiện. |
| L03 | Bản nháp | LettersHubView:67 | Mở lại để soạn tiếp hoặc bắt đầu thư mới. |
| L04 | Viết, đáp hoặc sửa nháp | LettersHubView:144 | Tiêu đề, nội dung, “Mở khi…”, ghi tóm tắt tùy chọn, hủy, lưu nháp, gửi ngay hoặc hẹn. |
| L05 | Tùy chọn thư | LettersHubView:458 | Thư tình, Mở khi, Hộp thời gian, Hộp quà, Phiếu quà tặng, Hũ điều ước, Điều yêu ở nhau. Giờ mở, Face ID, xem một lần. |
| L06 | Thư khóa và xác thực | LettersHubView:Đang niêm phong | Chưa tới giờ, gợi ý mở, xác thực hệ thống, từ chối hoặc không còn khả dụng. |
| L07 | Mở thư một lần | LettersHubView:146 | Xác nhận trước khi tiêu lượt, hủy hoặc mở. |
| L08 | Đọc thư | LettersHubView:145 | Đọc nội dung, viết thư đáp, đóng. Kiểm tra quyền đọc theo vai và giờ trước khi hiện nội dung. |
| L09 | Phiếu quà tặng | LettersHubView:Đổi phiếu quà tặng | Đổi một lần và xem thời gian đã đổi, lỗi hoặc không đủ điều kiện. |
| L10 | Thư theo ID | UsTabView:151 | .letterDetail(id) dựng lại LettersHubView, nhận focusedLetterId, dẫn đến trình đọc hoặc thông báo. Kiểm tra nút quay về tránh lặp hộp thư. |
| L11 | Hủy thư trước hạn | LettersHubView:Hủy trước hạn | Tách thao tác hủy thư đã lên lịch khỏi đóng trình soạn. Không thấy confirmationDialog riêng tại đây. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| K01 | Lịch và ghi chú | CalendarAndListsView:9 | Tháng trước/sau, chọn ngày, ngày lễ Việt Nam, âm lịch, ngày bắt đầu và sinh nhật. Chú giải, ngày đặc biệt, sắp tới, đã qua. |
| K02 | Lịch ngày và kỷ niệm | CalendarAndListsView:342 | Danh sách ngày chọn, ghi chú, ngày quan trọng, hằng năm và đếm ngược, trống. Phân biệt mục tự sinh với mục được phép sửa. |
| K03 | Tạo ghi chú lịch | CalendarAndListsView:884 | Đặt tên, thời gian, địa điểm, lưu, hủy, xác thực dữ liệu. |
| K04 | Thêm kỷ niệm | CalendarAndListsView:898 | Mẫu tên, ngày lặp hằng năm, lưu. Khác vị trí mở và cách trình bày so với H09. |
| K05 | Sửa sự kiện | CalendarAndListsView:884 | Dùng chung form thêm với dữ liệu cũ. Giữ loại và trạng thái phản hồi. |
| K06 | Xóa ghi chú hoặc ngày đặc biệt | CalendarAndListsView:142 | Xóa hoặc hủy theo sự kiện. |
| K07 | Danh sách chung | CalendarAndListsView:1067 | Tất cả, ăn uống, đi chơi, phim hay, quà tặng, rỗng, nhập nhanh, hoàn tất và hoàn tác. |
| K08 | Phân loại mục mới | CalendarAndListsView:1193 | Chọn một trong bốn nhóm trước khi nhập và thêm. |
| K09 | Tạo lịch từ danh sách | CalendarAndListsView:Tạo lịch hẹn từ | Điền sẵn tên vào biểu mẫu lịch. Bảo toàn mục gốc. |
| K10 | Sửa mục danh sách | CalendarAndListsView:1008 | Tên, nhóm, ghi chú, lưu hoặc hủy. |
| K11 | Xóa mục danh sách | CalendarAndListsView:162 | Tên mục, xóa hoặc hủy. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| F01 | Góc vui | UsTabView:191 | Câu hỏi, trò chơi, bảng vẽ, ảnh đôi. Phòng, thú và cây cùng phụ thuộc hideV2World. |
| F02 | Câu hỏi hôm nay | DailyQuestionView:7 | Đang tải, lỗi, minh họa hai cốc, câu hỏi, nhập và gửi. |
| F03 | Đợi và cùng mở | DailyQuestionView:Chờ  | Đã gửi, chờ, làm mới, xem hai câu trả lời khi đủ, nói tiếp trong Chat. |
| F04 | Bảng vẽ chung | SharedDrawingView:8 | Canvas, đồng bộ, màu, độ dày, hoàn tác, lưu vào Album. |
| F05 | Lưu bản vẽ | SharedDrawingView:Mở Album | Phản hồi lưu và lối mở Album sau khi lưu. |
| F06 | Ảnh đôi mỗi ngày | DuoPhotoView:9 | Đặt chủ đề, mời, chờ. Ba điểm vào từ Góc vui, Album và menu camera. |
| F07 | Phiên ảnh đôi | DuoPhotoView:159 | Làm mới, chọn ảnh của mình, ảnh mẫu Preview, chờ phần còn lại, hủy, hết hạn, tạo lại. |
| F08 | Khung đôi hoàn tất | DuoPhotoView:Khung ảnh đôi | Đủ hai ảnh, ghép trên thiết bị, lưu hoặc chia sẻ qua giao diện hệ thống. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| G01 | Danh mục trò chơi | MiniGamesHubView:6 | Tiếp tục ván gần nhất hoặc chọn một trong tám trò qua NavigationLink. |
| G02 | Hiện diện và biểu cảm | MiniGamesHubView:225 | GameLivePresencePill, GameLiveEmoteBar dòng 269, toast, lượt, đồng bộ hai máy. Kiểm tra theo từng trò hỗ trợ. |
| G03 | Cờ caro XO | MiniGamesHubView:302 | Bàn 9×9, chọn và xác nhận ô hoặc hủy, nhắc lượt, điểm, kết quả, ván mới. |
| G04 | Kéo búa bao | MiniGamesHubView:717 | Chọn kín, khóa, đợi hoặc nhắc, mở kết quả và vòng sau. |
| G05 | Vẽ và đoán | MiniGamesHubView:1029 | Vai vẽ, từ bí mật, đổi từ, nét vẽ và phản hồi khi có người đoán. |
| G06 | Vai đoán | MiniGamesHubView:Nhập từ bạn đoán | Nhập dự đoán, gần đúng, chính xác, đổi vai và vòng tiếp theo. |
| G07 | Ai hiểu ai hơn | MiniGamesHubView:1441 | Câu hỏi, gửi, bỏ qua, chờ, đối chiếu hai câu trả lời và câu tiếp. |
| G08 | Thật hay thử thách | MiniGamesHubView:1671 | Chọn loại, đổi câu, từ chối nhẹ nhàng, hoàn thành và chuyển lượt, đợi. |
| G09 | Đố vui kỷ niệm | MiniGamesHubView:1876 | Chơi, chưa có câu, kiểm tra đáp án, điểm đúng, chuyển câu. |
| G10 | Soạn câu đố | MiniGamesHubView:Thêm câu đố mới | Câu hỏi, đáp án, thêm và xóa trong danh sách đồng bộ. |
| G11 | Vòng quay hẹn hò | MiniGamesHubView:2052 | Quay, kết quả, ai đã quay, quay lại, chốt lịch bằng hành động ghi sự kiện. |
| G12 | Sửa vòng quay | MiniGamesHubView:2160 | Thêm và xóa lựa chọn, đồng bộ, Xong. |
| G13 | Thử thách 7 hoặc 30 ngày | MiniGamesHubView:2307 | Chọn chế độ, gợi ý, đánh dấu hoặc bỏ, xem ngày và tiến độ riêng từng kỳ. |
| G14 | Đổi thời lượng | MiniGamesHubView:2416 | Ở lại hoặc chuyển. Giữ tiến độ của từng chế độ. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| R01 | Phòng chung | SharedRoomView:10 | Cảnh 3D, đèn nếu đã đặt, chạm và xoay, ảnh tường, tiền xu, tóm tắt thú/cây, vào chăm, chỉnh phòng hoặc mua đồ. |
| R02 | Sắp xếp phòng | SharedRoomView:361 | Canvas bố trí 2D, chọn đồ, đặt/cất, kéo và xử lý va chạm, đổi ảnh, hoàn tác, hủy, lưu. |
| R03 | Cửa hàng phòng chung | SharedRoomView:552 | Nội thất, phụ kiện thú, số dư, đã sở hữu, thiếu xu, mặc ngay, đặt hoặc cất, mua, thông báo kết quả. |
| R04 | Chọn ảnh tường | SharedRoomView:477 | Chọn từ khoảnh khắc, trạng thái chưa có ảnh, đóng. |
| R05 | Thú cưng | VirtualPetView:7 | Cảnh thú, tên, giai đoạn, XP, chỉ số, hành động gợi ý, vuốt ve, ăn, tắm, chơi, ngủ và gọi dậy. |
| R06 | Tùy chỉnh thú | VirtualPetView:266 | Tên, loài mèo/cún/thỏ, phụ kiện và trang phục, lưu/đóng. |
| R07 | Thú phản ứng | VirtualPetView:112 | Bóng thoại, hạt, ngủ, thức, đói hoặc bẩn, thành công và lỗi. Duy trì Reduce Motion. |
| R08 | Cây tình yêu | LoveTreeView:7 | Cấp, xu, chuỗi, điểm, tiến độ, từng người tưới, còn lượt/đã tưới, nước và rung lá. |
| R09 | Lịch sử xu chung | LoveTreeView:225 | Số dư, giao dịch cộng/trừ, rỗng, đóng. |
| R10 | Khung RealityKit | Interactive3DCompanionView:25 | Kéo xoay, chụm zoom, chạm cảnh. Chín tệp USDZ gồm 6 thú tỉnh/ngủ, cây, phòng ngày/tối. Giữ phương án dựng hình thay thế khi thiếu tài nguyên. |
| R11 | Bộ điều khiển nổi của cảnh 3D | Interactive3DCompanionView:49 | Video thấy mũi tên cong và hướng dẫn thao tác. Tệp RealityKit xác nhận kéo/chụm/chạm. Chưa đối chiếu được nút cong trong nguồn, chưa gán chắc chức năng. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| S01 | Cài đặt | UsTabView:270 | Hồ sơ, Widget và Thông báo, Riêng tư, cấu hình kỹ thuật, quyền trên iPhone, đăng xuất và ngắt cặp. Một số mục chỉ ngoài Preview. |
| S02 | Hồ sơ | ProfileHubView:6 | Ảnh bìa, hai chân dung, tên chung, số ngày, nhãn, ngày bắt đầu, lưu, lỗi và phản hồi kết quả. |
| S03 | Đổi ảnh hồ sơ | ProfileHubView:170 | Hai bộ chọn riêng cho bìa chung và avatar cá nhân dòng 195. Tiến trình tải lên và lỗi. |
| S04 | Sinh nhật | ProfileHubView:365 | Bật, chọn hoặc bỏ ngày của mình, lưu và xem ngày người kia khi có. Đồng bộ vào lịch. |
| S05 | Ghi chú riêng | ProfileHubView:539 | Chỉ chủ sở hữu, trống, đếm, thêm, chỉnh, hủy sửa, xóa và báo lỗi lưu. Không thấy xác nhận xóa riêng. |
| S06 | Đăng xuất | UsTabView:457 | Hủy hoặc kết thúc phiên, xóa dữ liệu tạm và xử lý snapshot. |
| S07 | Ngắt cặp | UsTabView:463 | Giữ kết nối hoặc xác nhận. Cần nêu tác động đến cả hai trước khi ngắt. |
| S08 | Khóa Google Maps | UsTabView:420 | Nhập, lưu, xóa để về bản đồ miễn phí hoặc đóng. Chỉ hiện ngoài Preview. |
| S09 | Quyền trên iPhone | UsTabView:360 | Mở Cài đặt iOS. Tách trạng thái đã từ chối, chưa hỏi, bị hạn chế và quay lại ứng dụng. |
| S10 | Quyền riêng tư và khóa | PrivacySettingsView:7 | Đã xem, gộp pin với sạc, ẩn thế giới chung, khóa máy, lỗi đồng bộ và thử lại. |
| S11 | Đăng xuất tại Riêng tư | PrivacySettingsView:84 | Dialog còn khai báo, chưa thấy nút bật cờ tại màn này. Điểm dùng chính là S06. |
| S12 | Ngắt cặp tại Riêng tư | PrivacySettingsView:92 | Dialog còn khai báo, chưa thấy nút bật cờ tại màn này. Điểm dùng chính là S07. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| N01 | Widget iPhone | WidgetAndNotifySettingsView:5 | Xem trước, cho phép ảnh đối phương, hướng dẫn Core/Full, kích hoạt, làm mới và thiết bị đã ghép. |
| N02 | Duyệt mã thủ công | WidgetAndNotifySettingsView:195 | Mã sáu ký tự. Nhãn nhắc Scriptable nhưng mục đích truyền từ thẻ này là widgetkit. Kiểm tra lỗi sai loại. |
| N03 | Thông báo | WidgetAndNotifySettingsView:213 | Quyền nhắc lịch trên máy, bật hoặc vào Cài đặt. Hướng dẫn Notify khi đóng app, xem trước nội dung. |
| N04 | Kết nối UsTwo Notify | WidgetAndNotifySettingsView:444 | Xin mã, duyệt trước, chuyển trang bên ngoài hoặc dự phòng qua URL. Không có giao diện web đích trong hai gói. |
| N05 | Cấu hình Notify | WidgetAndNotifySettingsView:305 | URL trang, mã thủ công purpose notify, duyệt, phản hồi thành công/lỗi. |
| N06 | Danh sách thiết bị và thu hồi | WidgetAndNotifySettingsView:389 | Nhóm widgetkit/scriptable và notify riêng, nhãn thiết bị, lần cuối, trạng thái, thu hồi từng quyền. |
| N07 | Thông báo trên máy | NotificationService:42 | Quyền, lịch hẹn trước 15 phút nếu đủ thời gian, đúng giờ, kỷ niệm năm, nhắc thức dậy. Không có hộp thư thông báo riêng trong app. |
| N08 | Trạng thái qua Phím tắt | UsTwoStatusShortcuts:64 | AppIntent rảnh, ngủ, học, làm, bận, đang về, đang đi. Chờ áp dụng khi cần. Đây là giao diện hệ thống. |
| N09 | Tự suy đoán trạng thái | AutoStatusService:155 | Cấu hình cục bộ mặc định bật nếu chưa có giá trị. Không thấy công tắc tương ứng trong Features. Đề xuất lựa chọn chủ động, hiện nguồn và thời hạn. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| W01 | Thư viện tiện ích | UsTwoWidgetsBundle:530 | Một kind UsTwoMomentWidget, bản Full. Placeholder và snapshot tại provider dòng 395. Bản Core không nhúng extension. |
| W02 | Sửa tiện ích | UsTwoWidgetsBundle:71 | Trường serverURL trong cấu hình widget. Thiếu URL và không có nguồn thay thế thì hiển thị hướng dẫn, chạm mở N01. |
| W03 | Ghép lần đầu | UsTwoWidgetsBundle:593 | Chưa có mã, lỗi hoặc đang chờ. Kích hoạt tạo mã, cập nhật kiểm tra lại, chạm nền có mã để duyệt trong app. |
| W04 | Small có nội dung | UsTwoWidgetsBundle:668 | Cần cả momentId và ảnh thu nhỏ. Ưu tiên hình, nhận biết video, chữ phủ, làm mới, chạm nền sang C01. |
| W05 | Small không hiện được ảnh | UsTwoWidgetsBundle:769 | Thiếu ảnh hoặc ID, lời nhắc dự phòng, làm mới, chạm nền về H01 kể cả khi có ID mà thiếu ảnh. |
| W06 | Medium có nội dung | UsTwoWidgetsBundle:825 | Tên, chia sẻ vị trí và khoảng cách nếu có, số ngày và nhãn, ảnh hoặc poster video kèm lời nhắn, nút làm mới. Toàn nền theo ID. |
| W07 | Medium thiếu ảnh | UsTwoWidgetsBundle:931 | Có thể còn ID dù thiếu thumbnail. Nhãn chưa có ảnh/chạm phát, tên chung thay bộ đếm khi thiếu ngày, đích theo ID. |
| W08 | Hết hạn, lỗi hoặc mất kết nối | UsTwoWidgetsBundle:318 | Mất mạng, không đọc được, 204, 401/403 xóa ghép và xin lại, 429, lỗi khác. Entry hết hạn bỏ ảnh, kiểm tra cả dữ liệu chữ còn lại. |
| W09 | Làm mới và tạo mã | UsTwoWidgetsBundle:87 | RefreshUsTwoWidgetIntent yêu cầu tải lại timeline. StartWidgetPairingIntent dòng 97 yêu cầu mã mới. Cả hai không phải link vào app. |
| W10 | Scriptable | WidgetAndNotifySettingsView:422 | Có loại quyền, endpoint và bộ phân tích link. Thiếu script thực thi, chưa thể xác định size, bố cục, vùng chạm và lịch chạy thực. |

| Mã | Thành phần | Vị trí tham chiếu | Hành vi cần đối chiếu |
|---|---|---|---|
| X01 | Buổi hẹn | DateAndSleepView:6 | Bắt đầu, đặt tên, chuyển sang Khoảnh khắc, kết thúc, tóm tắt, lưu Nhật ký. Không thấy nơi đẩy route trong tab chính. |
| X02 | Chế độ ngủ | DateAndSleepView:160 | Lời chúc, đặt/hủy nhắc, thiếu quyền, báo thức dậy. Tách khỏi suy đoán trạng thái N09. |
| X03 | Cột mốc cũ | MilestonesView:7 | Bộ đếm, năm tiếp theo, danh sách mốc, thiếu ngày vào Hồ sơ, kỷ niệm ngẫu nhiên. Route thực trỏ K01 thay vì view này. |
| X04 | Chi tiết mốc | MilestonesView:178 | Ngày đạt, đã qua hoặc sắp tới, đóng. |
| X05 | Quỹ chung | CalendarAndListsView:1248 | Số dư VND và lịch sử thủ công. Bộ chuyển mục hiện không hiển thị quỹ. |
| X06 | Thêm thu và ghi chi | CalendarAndListsView:1336 | Hai chế độ nhập số tiền, ghi chú, kiểm tra, lưu/hủy. Sheet vẫn đăng ký tại dòng 182. |
| X07 | Tổng kết | CalendarAndListsView:1383 | Tuần, tháng, năm, ẩn địa điểm, thống kê, dựng ảnh xem trước, chia sẻ/lưu. Không thấy nhánh render trong body. |
| X08 | Tương tác màn hình cũ | ScreenTouchCatalog:4 | 12 loại gồm nhớ, ôm, hôn, chọc, xoa đầu, ngủ ngon, chào sáng, mời hẹn, tim, lời nhắn, làm hòa, động viên. Link về H01, không thêm lại thanh tương tác nhanh. |

Bắt đầu thực hiện ngay từ mục A. Hoàn tất toàn bộ các lượt ở mục K, không dừng sau riêng tab gốc hay Album.
