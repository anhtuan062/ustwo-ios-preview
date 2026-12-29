# UsTwo · Thiết kế và triển khai 3D cho Cây tình yêu, Thú cưng và Phòng chung

Bạn phụ trách cả tạo hình 3D trong Blender, animation, tích hợp RealityKit và kiểm thử SwiftUI. Hãy triển khai trực tiếp trên repository UsTwo hiện tại. Tự đọc mã, lập kế hoạch ngắn rồi thực hiện. Tôi dùng Windows, Blender và Antigravity, build iOS qua GitHub Actions, cài bằng SideStore trên hai iPhone. Thiết bị ưu tiên là iPhone XS, iOS 18.7.3.

## 1. Kết quả tôi muốn nhìn thấy

Khi vào Phòng chung, tôi nhìn thấy một căn nhà thu nhỏ có chiều sâu, ánh sáng chiếu qua cửa sổ, thú cưng đang nằm cạnh thảm và một chậu cây sát cửa sổ nếu đã đặt các món đó. Chạm vào thú cưng hoặc cây sẽ mở màn riêng với đúng loài, phụ kiện, trạng thái và giai đoạn hiện tại. Sau khi chăm sóc rồi quay lại nhà, thay đổi phải hiện ngay.

Ba màn cùng thuộc một thế giới. Dùng phong cách mô hình thủ công thu nhỏ, hình khối mềm, gỗ sồi sáng, gốm mờ, vải dệt và lá có độ cong. Tỉ lệ dễ thương vừa phải, đường nét rõ ở màn điện thoại. Một chi tiết nhận diện chung là chiếc lá hai thùy nhỏ trên chậu cây, thẻ đeo và một góc khung ảnh. Không lạm dụng trái tim, chữ nổi, tia sáng, gradient cầu vồng hay hiệu ứng lấp lánh. Tạo tài nguyên gốc, không sao chép nhân vật, nhà hoặc vật phẩm có bản quyền. Không dùng ảnh mockup cũ làm mô hình.

Bảng màu đề xuất gồm kem #FCF8F3, nâu espresso #301A16, đỏ rượu #8B1125, xanh lá #64816D, gỗ #BF8758, hồng đất #D88D80 và nắng #F2C083. Cảnh đêm dùng xanh tím trầm và ánh đèn vàng ấm. Màu UI lấy từ UsTwoTheme. Bảo đảm vẫn nhận ra bộ lông, tán cây và mép nội thất trong cảnh tối.

## 2. Khảo sát và phạm vi được phép sửa

Đọc bản mới nhất của các tệp sau trước khi chỉnh. Nếu repository đã đổi tên hoặc cấu trúc, tìm theo symbol tương ứng.

- ios/UsTwo/Features/Us/Together/LoveTreeView.swift, gồm LivingBotanicalTreeScene và WaterDropletShowerView.
- Cùng thư mục có VirtualPetView.swift với IllustratedPetCanvas, SharedRoomView.swift với CozyEditorialRoomCanvas.
- Đọc UsTabView, AppEnvironment, UsTwoTheme, các model, giao thức gateway, SupabaseBackendGateway, PreviewBackendGateway, PreviewWorldStore, ios/project.yml và workflow build. Kiểm tra migrations/RPC nếu repository có cung cấp.
- Xác nhận cây đang có 5 giai đoạn hình ảnh, pet có cat/dog/rabbit và 4 giai đoạn, phòng có 8 mã nội thất cùng 2 mã phụ kiện. Nếu mã mới nhất đã mở rộng danh mục, giữ đầy đủ. Ghi rõ chênh lệch.
- Giữ đường dẫn Hai đứa → Góc vui và các màn hiện hữu. Chỉ nâng cấp ba màn, tài nguyên, thành phần dùng chung trực tiếp liên quan, kiểm thử và cấu hình đóng gói cần thiết. Giữ thay đổi chưa commit. Không viết lại authentication, chat, bản đồ, widget, tab Hôm nay, quy tắc thưởng, schema hoặc signing để phục vụ phần hình ảnh.
- Không xóa bản vẽ SwiftUI hiện tại. Giữ để dự phòng khi thiếu asset, lỗi load hoặc thiết bị gặp vấn đề render. Không hiện đồng thời tranh 2D và mô hình 3D của cùng một vật thể.

## 3. Quy trình tạo hình có thể chạy lại trên Windows

1. Tìm Blender thực tế bằng Get-Command hoặc trong thư mục cài Blender Foundation. Ghi phiên bản, dùng Python đi kèm Blender với bpy. Không giả định máy đã có Blender. Nếu thiếu, viết trọn bộ script và hướng dẫn chạy, tiếp tục những phần không phụ thuộc Blender. Tuyệt đối không tạo file USDZ giả hoặc báo đã render khi chưa chạy.
2. Tạo thư mục tools/ustwo3d/ gồm script PowerShell, entry point Python và module riêng phục vụ vật liệu, cây, pet, nhà, xuất file, kiểm tra hình học và render mẫu. Hỗ trợ một lệnh chạy lại, ví dụ từ thư mục gốc dự án chạy `powershell -File tools/ustwo3d/build.ps1 -Target all`. Viết script khớp với lệnh này. Cho phép truyền đường dẫn Blender có dấu cách. Gọi Blender ở background, dùng --python-exit-code 1, truyền tham số sau --. Không đụng scene đang mở của người dùng.
3. Dùng seed cố định cho hình dáng cành, lá và chi tiết ngẫu nhiên. Lưu nguồn .blend có thể chỉnh sửa hoặc script tái tạo đầy đủ, render duyệt và file runtime riêng biệt. Chỉ đóng gói tài nguyên cần chạy trên iOS. Không đưa .blend, script, video duyệt, EXR hoặc ảnh turntable vào IPA.
4. Hoàn thiện trước một cảnh mẫu với cây trưởng thành, mèo và một góc phòng gồm cửa sổ, sofa, thảm, đèn. Dựng ảnh chính diện, góc 3/4, mặt sau và bản thu nhỏ 375 pt. Kiểm tra rồi tự sửa hình khối, vật liệu, chân tiếp đất và ánh sáng trước khi nhân rộng. Tiếp tục làm đủ các biến thể, không dừng chờ duyệt.
5. Quy ước runtime dùng mét, Y hướng lên ở RealityKit. Blender dùng hệ trục riêng, chuyển đổi đúng một lần khi export. Đặt origin ở điểm tiếp đất, bản lề, khớp quay hoặc tâm móc tường theo loại vật. Kiểm tra trục nhìn trước, scale, normals, UV, trọng số xương và vị trí pivot bằng file đã xuất.
6. Xuất USDZ có texture đóng gói. Dùng vật liệu PBR đơn giản, ưu tiên màu gốc, độ nhám và normal khi thật sự cần. Bake chi tiết procedural không còn đúng khi export. Không bake ánh nắng cố định vào đồ nội thất có thể di chuyển. Kiểm tra asset trên RealityKit vì kết quả trong Blender chưa chứng minh shader, animation và cấu trúc node hoạt động trên iOS.

## 4. Cây tình yêu

Tạo một cây hoa thân gỗ trên bệ đất có rêu, cỏ nhỏ và vài viên đá. Thân có độ thuôn, gốc xòe, đường cong chữ S nhẹ và điểm phân nhánh có sức nặng. Tạo 3–5 cành chính lệch cao độ, cành con nhỏ dần về ngọn. Tán lá phân tầng gần, giữa, xa với khoảng trống để thấy thân từ nhiều hướng. Lá có sống cong, kích thước và sắc xanh biến thiên có kiểm soát. Hoa năm cánh hồng phấn, nhụy vàng, mọc thành cụm ở đầu cành. Tránh dùng thân trụ thẳng nối các quả cầu. Gộp lá theo cụm thay vì tạo hàng nghìn entity riêng lẻ.

| Giai đoạn hiển thị | Tạo hình riêng |
|---|---|
| 1 · Mầm non mới nhú | Hai lá mầm, chồi giữa và một ít đất nứt quanh gốc |
| 2 · Chồi xanh vươn nắng | Thân mảnh, vài nhánh đầu, lá non hơi rủ |
| 3 · Tán lá sum suê | Thân rõ vân, tán nhiều tầng, khe sáng giữa các cụm |
| 4 · Đơm nụ hồng | Cành dài hơn, nụ tập trung ở đầu cành, một số hoa hé |
| 5 trở lên · Cổ thụ nở hoa | Gốc vững, cành xòe rộng, hoa nở đậm nhạt xen lá, vài cánh rơi |

- Giữ logic level, growthPoints, isBlooming, attachedMomentIds và quy tắc hiện hành khi vượt cấp 5. Không đổi mốc tiến độ trên máy chủ. Giữ đặc điểm các cành chính khi lớn lên để người xem nhận ra cùng một cây qua từng giai đoạn.
- Bấm tưới cây cho nước rơi từ vòi xuống đất theo quỹ đạo cong, đất sẫm tạm thời, cành rung nhẹ rồi trở lại nghỉ. Khi lên cấp, giữ gốc cố định, mở cành và nở lá theo thứ tự. Nếu dùng hai mesh khác topology, chuyển giai đoạn có chủ đích, tránh nổ đỉnh hoặc phóng to đồng đều toàn cây.
- Kéo ngang xoay quanh gốc, chụm để zoom trong giới hạn, chạm hai lần đưa về góc đẹp nhất. Chạm tán lá chỉ phát phản hồi hình ảnh. Không tự gọi API tưới.
- Giữ tiến độ, trạng thái tưới từng người, chuỗi ngày, sổ xu và phản hồi lỗi. Dùng waterLoveTree và idempotencyKey hiện hành. Khi alreadyWatered hoặc request lỗi, không phát thưởng lần hai.
- Trong phòng, dùng bản gọn của đúng cây trong chậu theo mã plant_monstera. Giữ level và sắc hoa, dùng tán ít chi tiết hơn. Không sinh thêm một cây khác khi chưa đặt chậu.

## 5. Thú cưng

Thiết kế ba loài thật khác nhau cả về dáng đứng, khuôn mặt và cách di chuyển. Duyệt được từ trước, phía sau và hai bên. Dùng mắt có mí và điểm phản quang nhỏ, mõm nhô có cấu trúc, chân tròn với vùng tiếp đất rõ. Hạn chế tóc sợi, dùng mảng lông và các lọn lớn có chủ đích.

| Mã | Hình dáng | Chuyển động nhận diện |
|---|---|---|
| cat | Mèo mướp cam, ngực kem, tai tam giác, chân mềm, đuôi dài cong | Duỗi người, ve đuôi, dụi đầu, cuộn tròn ngủ |
| dog | Cún vàng mật ong, mõm kem, tai rủ, ngực rộng | Vẫy đuôi từ gốc, nghiêng đầu, chạy bước ngắn, nằm gác cằm |
| rabbit | Thỏ trắng ngà, tai dài lòng hồng, chân sau lớn và đuôi ngắn | Chớp mũi, xoay tai, nhún bằng chân sau, thu chân khi ngủ |

- Tôn trọng đủ 4 giai đoạn pet.stage. Từ bé đến lớn, điều chỉnh tỉ lệ đầu, thân, chân và dáng nghỉ. Dùng chung rig trong từng loài nếu phù hợp. Không làm 12 file nặng giống hệt nhau chỉ khác scale.
- Tạo skeleton có root, thân, cổ, đầu, tai, khớp chân trước/sau và đuôi thích hợp cho từng loài. Đặt điểm gắn phụ kiện HeadSocket và NeckSocket hoặc tương đương. Kiểm tra outfit_hat và outfit_scarf trên cả ba loài, kể cả thỏ khi cụp tai. Không để mũ nổi, khăn xuyên cổ hay xoay lệch lúc ngủ.
- Tạo các hành vi idle, blink, pet, eat, wash, play, sleep, wake và di chuyển ngắn trong phòng. Clip có thể được đóng gói hoặc điều khiển từng phần bằng code theo khả năng RealityKit. Dùng khoảng nghỉ thay đổi tự nhiên. Hơi thở tập trung ở lồng ngực. Chân bám đất, có pha lấy đà, chạm đất và giảm tốc. Không bóp méo toàn thân để giả chuyển động.
- Khi ngủ, mắt nhắm và thân thở chậm. Khi ăn, đầu hạ về phía bát. Khi vuốt, pet nghiêng đầu về điểm chạm. Khi tắm, chỉ có ít bọt và giọt nước. Hành động mới không được xếp hàng vô hạn hoặc làm hỏng tư thế ngủ. Tách hiệu ứng trang trí khỏi thao tác làm thay đổi XP.
- Dùng đúng VirtualPetState gồm species, name, stage, xp, happiness, fullness, cleanliness, isSleeping và equippedOutfit. Giữ đổi tên, chọn loài, phụ kiện, hành động chính theo trạng thái, chỉ số, phản hồi và thưởng chăm sóc hằng ngày. Không thay đổi số điểm hoặc số xu. Nếu lưu thất bại, rollback dữ liệu và tư thế phù hợp. Không coi lần tải lại scene là lần chăm pet.

## 6. Phòng chung và ngôi nhà

Dựng căn nhà mô hình mở mặt trước, nhìn xuyên vào phòng khách. Có mặt sàn, hai bức tường có độ dày, cửa sổ lõm, bậu cửa, đường chân tường, đồ gỗ bo cạnh, đệm có đường may và thảm dệt. Dùng góc nhìn 3/4 từ trên xuống khoảng 25–35 độ, ưu tiên phối cảnh nhẹ. Chọn góc mặc định luôn nhìn được cửa sổ, khu đặt cây và phần lớn sàn. Không để tường che người xem. Phòng là điểm chính, không thêm màn bất động sản riêng.

Buổi sáng có nắng xiên và nhánh hoa giấy ngoài cửa sổ. Buổi chiều có màu mật ong. Buổi tối ánh sáng xanh dịu ngoài trời và ánh đèn ấm trong phòng. Lấy giờ từ env.clock.now với múi giờ cặp đôi. Chỉ cho bật đèn nội thất khi có đèn đã đặt. Dùng bóng tiếp xúc mềm dưới chân đồ. Khi tắt đèn vẫn nhận ra hình khối.

| itemCode | Mô hình và mặt đặt |
|---|---|
| sofa_cream | Sofa kem hai chỗ có gối, đặt sàn |
| bed_linen | Giường gỗ, chăn linen có nếp gấp |
| table_oak | Bàn trà sồi thấp, chân và mép bo tròn |
| bookshelf_mini | Kệ sách nhỏ có vài cuốn sách lệch gáy |
| lamp_warm | Đèn sàn, chụp vải và vùng sáng có thể bật tắt |
| rug_rose | Thảm hồng đất, sát sàn, cho phép kê đồ lên trên |
| plant_monstera | Chậu cây gốm phản ánh LoveTreeState của cặp đôi |
| frame_wall | Khung gỗ treo tường, ảnh thật từ Khoảnh khắc đã chọn |

- Giữ nguyên mã vật phẩm, kho đồ, cửa hàng, giá và quyền sở hữu. Món chưa mua không xuất hiện như món đã sở hữu. Đồ tĩnh có thể gộp theo vật liệu. Mỗi vật di chuyển được có root riêng, collider đơn giản và mã ổn định.
- Chế độ xem cho chạm pet, cây, đèn và khung ảnh. Khi chỉnh sửa, khóa camera, xác định vật được chạm và chiếu tia lên mặt phẳng sàn hoặc tường. Giữ độ lệch điểm cầm để đồ không nhảy. Hiện bóng vị trí dự kiến và dấu hiệu khi vị trí không hợp lệ. Giới hạn theo kích thước đồ, không cho xuyên tường. Thảm được nằm dưới đồ. Không để pet đi xuyên nội thất.
- Giữ định dạng RoomPlacementItem(itemCode, x, y) đang lưu. Thiết kế phép chuyển thuận nghịch từ tọa độ chuẩn hóa cũ sang mặt phẳng 3D và ngược lại. Trong mã tham chiếu x thuộc 0,10–0,90, y của khung ảnh thuộc 0,16–0,50, y của đồ sàn thuộc 0,44–0,88. Xác nhận lại trong repository. Giữ thứ tự trái/phải và độ sâu gần/xa. Không ghi đè bố trí cũ khi vừa mở, thay camera, đổi màn hình hay làm tròn tọa độ.
- Giữ bản nháp khi kéo, hỗ trợ hoàn tác và hủy. Chỉ lưu khi xác nhận theo luồng hiện hữu. Lỗi lưu phải giữ khả năng thử lại, tránh trừ tiền lần hai nếu giao dịch mua đã thành công. Không gửi request từng khung hình.
- Khung ảnh dùng texture từ media người này được phép xem. Đặt ảnh vừa khung, không méo, không lật, có viền và chiều sâu. Tôn trọng ảnh bị thu hồi, hết hạn hoặc bị hạn chế. Kiểm tra hợp đồng framedMomentId khi lưu và đọc lại. Trong bản tham chiếu, saveRoomPlacements nhận ID nhưng fetchRoomState chỉ trả bố trí, sở hữu và catalog. Xác minh backend thật. Nếu đã có trường đọc thì nối lại đầy đủ qua gateway và Preview. Nếu thiếu, ghi rõ giới hạn và đề xuất thay đổi tương thích thay vì tự ghi đè lựa chọn bằng ảnh mới nhất.
- Phân biệt tải lỗi, phòng chưa khởi tạo và phòng mà người dùng đã dọn trống. Không tự đặt lại đồ mẫu khi máy chủ trả bố trí rỗng hợp lệ.

## 7. Tích hợp iOS

- Dùng RealityKit trong SwiftUI, ưu tiên RealityView với camera ảo trên iOS 18. Không khởi tạo ARSession hoặc xin quyền camera cho ba màn này. Không dùng WebView, video lặp hoặc mặt phẳng chứa ảnh render thay cho đối tượng chính.
- Tách việc dựng và cập nhật scene khỏi gateway. Giữ tham chiếu entity ổn định. Load USDZ bất đồng bộ, giữ hierarchy cần tương tác, cache có giới hạn và cập nhật phần thay đổi khi state đổi. Lấy bounds sau khi load để căn camera và chừa khoảng trống cho tai thỏ, ngọn cây, bóng và cử chỉ. Không tạo scene mới theo mỗi lần SwiftUI cập nhật.
- Tạo manifest cho tên file, node tương tác, clip, socket, kích thước và phiên bản. Kiểm tra tên sau export. Không giả định mọi Blender Action sẽ tự xuất thành nhiều clip mà RealityKit đọc được. Kiểm tra clip trên các node thực tế. Nếu cần xuất clip riêng hoặc dùng chuyển động bằng transform trên các node đã tách, kiểm tra trực tiếp kết quả.
- Tái sử dụng cùng logic hiển thị cây và pet cho phòng và màn chi tiết. Chỉ đồng bộ dữ liệu nghiệp vụ. Không lưu vertex, texture hoặc frame animation vào Supabase. Dừng animation, subscription, hiệu ứng và tác vụ tải không còn cần khi rời màn hoặc app vào nền. Ngăn kết quả cũ ghi lên pet mới khi chuyển loài liên tục.
- SwiftUI giữ phần tên, tiến độ, thao tác, cửa hàng và sheet. Màn riêng cho pet và cây dành khoảng nửa màn hình cho mô hình. Phòng ưu tiên diện tích quan sát. Dùng typography và màu hiện tại, tránh nhiều thẻ lồng nhau. Chừa safe area, hỗ trợ VoiceOver, Dynamic Type, Reduce Motion, nút thao tác tương đương khi khó kéo. Không làm mất cuộn dọc hay cử chỉ quay lại.
- Đăng ký tài nguyên một lần trong nguồn cấu hình XcodeGen cho UsTwoCore, UsTwoFull và UsTwoPreview theo cấu trúc thật. Không nhúng vào UsTwoWidgets. Giữ GitHub Actions, Appetize, Preview Mode, SideStore và các cấu hình build hiện tại. Không thêm điều kiện bắt buộc máy build phải có Blender nếu tài nguyên runtime đã xuất.

## 8. Hiệu năng và nghiệm thu

Dùng các mức dưới đây làm mục tiêu ban đầu để đo trên iPhone XS. Đây là ngân sách thiết kế, không phải bảo đảm phần cứng.

- Màn cây hoặc pet khoảng 10.000–30.000 tam giác hiển thị. Phòng gồm cả pet và cây nhỏ nhắm khoảng 40.000–65.000. Texture 512–1024 px khi đủ chi tiết. Dùng mesh đơn giản hơn trong phòng và giới hạn vật liệu, đèn đổ bóng, lớp trong suốt, particle. Không tải sẵn toàn bộ loài, cấp và đồ chưa đặt.
- Nhắm ít nhất 30 FPS ổn định trên máy thật khi tương tác. Nếu quá tải, giảm bóng động, hiệu ứng và mức chi tiết trước. Không tự khóa chất lượng dựa trên Simulator. Đo thời gian mở, bộ nhớ, kích thước IPA tăng thêm và thử mở/đóng mỗi màn 10 lần. Nếu không có thiết bị, ghi chưa đo.
- Viết test cho cấp cây 1–5 và trên 5, ba loài qua bốn giai đoạn, thay phụ kiện, ngủ/thức, nhận thưởng lặp, request lỗi và rollback. Kiểm tra đổi vị trí sàn/tường qua lại, hủy, undo, mở lại phòng trống, ảnh khung được chọn và ảnh bị thu hồi. Kiểm tra pet và cây khớp giữa phòng và màn riêng.
- Dùng Preview tạo tình huống kiểm tra từng loài, từng giai đoạn, sáng/tối, phòng trống, phòng đầy, offline và thiếu asset. Tạo bộ ảnh duyệt trong Blender gồm năm giai đoạn cây, ba loài pet, phụ kiện và phòng ngày/đêm. Xuất thêm ảnh hoặc video từ Simulator khi có thể. Ghi rõ nguồn từng ảnh.
- Từ Windows chạy các kiểm tra sẵn có. Nếu có môi trường và quyền, dùng workflow macOS hiện có để build và test các scheme liên quan. Không tự phát hành ứng dụng. Khi một phần bị chặn, tiếp tục các phần độc lập và báo chính xác phần chưa xác minh.

## 9. Bàn giao

Bàn giao mã SwiftUI/RealityKit đã nối dữ liệu, script Blender, tài nguyên thật đã xuất được, manifest, ảnh duyệt, test và hướng dẫn chạy lại trên Windows. Tạo báo cáo ngắn liệt kê tệp đã thay đổi, số asset, số tam giác và dung lượng đo được, kết quả build, test, ảnh trước/sau và giới hạn. Liệt kê riêng những gì đã chạy trong Blender, trong Simulator và trên iPhone thật. Không báo hoàn thành 3D nếu ứng dụng vẫn chỉ hiện bản 2D dự phòng.

Bắt đầu bằng việc đọc repository và tạo cảnh mẫu. Sau khi tự kiểm tra cảnh mẫu, tiếp tục hoàn thành cả ba màn, không chỉ gửi lại một bản kế hoạch.
