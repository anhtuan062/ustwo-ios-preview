# UsTwo V6 — Báo cáo QA hình ảnh đối chiếu trực tiếp (`VISUAL-QA.md`)

- **Thiết bị & môi trường chụp:** iOS Simulator iPhone 16 Pro (`1206×2622`, `iphonesimulator18.5`, iOS 18.5, Xcode 16.4, `macos-15` Apple Silicon arm64, UDID `364BE462-64FB-4DF8-8207-68405537E436`)
- **CI Run chuẩn cuối:** [Run #51929812010](https://github.com/anhtuan062/ustwo-ios-preview/actions/runs/51929812010) (commit `48192b0` / snapshot `9ac4e4443f31113df26b140ee7cc48c29521e220`)
- **Thư mục bằng chứng ảnh gốc tải về:** `C:\APP\dist\preview-v6\51929812010\evidence\screenshots\` (16 tệp PNG độc nhất)

---

## 1. Đối chiếu trực tiếp 5 tab chính với 5 ảnh PNG mockup V6

| ID | Màn hình | Mockup chuẩn | Ảnh iOS Simulator thật (`Run #51929812010`) | Kết quả đối chiếu & Sai lệch đã sửa |
|---|---|---|---|---|
| **M01** | **Trang chủ** | `UsTwo-V6/mockups/01-Trang-chu.png` | `V6-M01-Home-2Unread-Light-An.png` | **ĐẠT (khớp rất sát):** Nền `#FCF8F3`, đầu trang `"Hôm nay"` + `"2 ảnh chưa xem >"` (`#8B1125`) + `...`, khung ảnh cà phê sữa đá không phủ chữ, hàng tác giả avatar thật của Bình + `"Bình · 08:20"` + `"Đang ở quán cà phê"` + bookmark, caption serif `"Cà phê sáng nè"`, dải 5 ảnh theo thứ tự thời gian (`08:05`, `08:08`, `08:12` chấm đỏ, `08:16` chấm đỏ, `08:20` viền chọn burgundy), ô `"Trả lời Bình..."` + mặt cười + gửi + nút tròn máy ảnh burgundy, TabBar icon viền nét. Không còn hàng `Nhớ/Ôm/Hôn`. *(Đã sửa ở vòng 1→2: tách `MomentSeenStore` theo phiên Preview + đồng bộ ngược offline-to-online để bộ đếm giảm chính xác `3 → 2 → 1 → ẩn` sau đúng 1 giây.)* |
| **M04** | **Bản đồ** | `UsTwo-V6/mockups/02-Ban-do.png` | `V6-M04-Map-Light.png` | **ĐẠT (cấu trúc & dữ liệu khớp; 1 giới hạn môi trường CI):** Bản đồ tràn cạnh trên (đã ẩn navigation bar trắng ở vòng 2), thanh trạng thái nổi `"Đang chia sẻ · Còn 12 phút | Dừng"`, đủ 2 ghim avatar tròn viền trắng + mũi nhọn + quầng burgundy mờ + nhãn `"Bạn"` & `"Bình"` đúng tọa độ Ba Đình/Trúc Bạch, 2 nút công cụ tròn bên phải (Địa điểm quen + Căn giữa), bảng kéo hai nấc dưới đáy có thanh kéo thật, avatar Bình, `"Gần Trúc Bạch"`, `"2 phút trước · Khoảng 1,2 km"`, 2 nút ngang `"Chỉ đường"` (`#8B1125`) & `"Chia sẻ vị trí"` (`#F6E7E6`). **Lưu ý trung thực:** Headless CI Simulator không tải được vector tile đường phố từ Apple Maps nên nền bản đồ hiển thị lưới MapKit nhạt; trên iPhone thật và Appetize có mạng, MapKit hiển thị đầy đủ đường phố Hồ Tây/Trúc Bạch. |
| **M02** | **Chụp** | `UsTwo-V6/mockups/03-Chup.png` | `V6-M02-Camera.png` | **ĐẠT (khớp rất sát):** Nền đen tuyệt đối `#000000`, hàng trên Flash / `"Ảnh"` (menu lưới + Ảnh đôi) / Hẹn giờ, khung ngắm bo góc `18pt` hiển thị chú mèo cam Hà Nội kèm lưới 3×3 mảnh và nút `1×` (chuyển thật `1×/2×`), hàng điều khiển ảnh gần nhất / nút chụp tròn hai vòng trắng / đổi camera, TabBar nền đen tách biệt rõ với icon không chọn màu xám bạc dễ đọc. |
| **M03** | **Chat** | `UsTwo-V6/mockups/04-Chat.png` | `V6-M03-Chat-Light.png` | **ĐẠT (khớp rất sát):** Thanh đầu cố định avatar thật của Bình + serif `"Bình"` + `"Đang ở quán cà phê"` + Tìm kiếm + `...` (không nút Back), thẻ ảnh + caption liền khối `"Cà phê sáng nè"`, thẻ trích dẫn màu hồng phớt `#F6E7E6` gắn liền khối ngay trên bong bóng trả lời burgundy `"Quán hôm trước hả em?"`, cụm bong bóng đến `#F2E7DC` (`"Dạ, vẫn bàn cạnh cửa sổ"` + tin thoại sóng âm nhiều thanh + nút Play espresso + `0:08`), bong bóng đi burgundy `"Đợi anh 10 phút nha"` + `"Đã xem"`, thanh soạn `(+)` + khung trắng `"Tin nhắn"` có mặt cười bên trong + nút tròn Mic burgundy. |
| **M05** | **Hai đứa** | `UsTwo-V6/mockups/05-Hai-dua.png` | `V6-M05-Us-Light.png` | **ĐẠT (khớp rất sát sau vòng 2):** Đầu trang serif `"Hai đứa"` + bánh răng, ảnh bìa hoàng hôn Hồ Tây độc lập (không bị ghi đè bởi `moments.first`, chạm để đổi), tên `"An & Bình"` căn giữa, tim mảnh + `"313 ngày bên nhau >"` mở Cột mốc, đủ **trọn vẹn cả 5 dòng** (`Album ảnh`, `Nhật ký`, `Thư` có badge `2`, `Lịch chung`, `Góc vui`) với **5 icon minh họa màu nước vẽ riêng** nằm hoàn toàn phía trên TabBar, không bị cắt chú mèo cam ở dòng 5. *(Đã sửa từ vòng 1→2: điều chỉnh tỷ lệ bìa `1.64 → 1.78` và chiều cao dòng `72pt → 60pt`.)* |

---

## 2. Kiểm tra màn hình con, Chế độ tối & Chữ lớn (11 ảnh bổ sung)

| Ảnh Simulator (`Run #51929812010`) | Hạng mục | Nhận xét thực tế |
|---|---|---|
| `V6-M06-Album.png` | Album ảnh (`U27–U29`) | Lưới 3 cột ảnh Hà Nội sắc nét cách đều `2pt`, chuyển đổi `Ảnh / Địa điểm`, bộ lọc `Tất cả / Đã lưu / Từ Bình / Của mình / Widget`, nền `#FCF8F3` đồng bộ V6. |
| `V6-M07-SendPhoto.png` | Gửi ảnh (`U14–U15`) | Ảnh xem trước vuông bo góc tràn viền (đã bỏ viền trắng hai bên ở vòng 2), `"Thêm chú thích..."`, chọn `Khoảnh khắc / Chỉ trong chat`, công tắc `"Hiện trên widget"` mặc định TẮT, nút burgundy `"Gửi cho Bình"`. |
| `V6-M08-Letters.png` | Hộp thư (`U32`) | Phân tách `Thư đến / Đã gửi / Nháp`, chấm burgundy chưa đọc, tiêu đề serif gọn sạch, không lộ nội dung khóa. |
| `V6-M08-LetterReader.png` | Đọc thư (`U34`) | Giao diện giấy thư ấm áp `#FCF8F3`, ngày viết, lời chào nghiêng `"Gửi An,"`, nội dung dễ đọc, chữ ký thật `"Bình"`, nút `"→ Viết thư đáp"`. |
| `V6-M09-WidgetSettings.png` | Ảnh trên widget (`U52–U53`) | Chuyển đổi `Ảnh trên widget / Báo khi có tin`, ô xem trước vuông bo góc, công tắc riêng tư, phân biệt rõ Widget iPhone (Full) và Scriptable (Core + Full). |
| `V6-M10-Journal.png` | Nhật ký (`U30–U31`) | Chuyển đổi `Dòng thời gian / Cột mốc`, thẻ kỷ niệm ảnh ngang + tiêu đề serif + ngày + địa điểm gọn sạch. |
| `V6-M11-DailyQuestion.png` | Câu hỏi hôm nay (`U36`) | Minh họa hai cốc trà tối giản, câu hỏi serif căn giữa, ô nhập và nút burgundy `"Gửi câu trả lời"`, không lộ đáp án khi chưa đủ hai bên. |
| `V6-M12-SharedRoom.png` | Phòng chung (`U57–U59`) | Căn phòng minh họa có cửa sổ hoa giấy, ghế sofa, mèo Mơ đang ngủ, cây xanh, khung ảnh thật trên tường, 2 hàng `Chăm Mơ / Tưới cây` và nút `Sửa phòng`. |
| `V6-R05-QuickInteractions.png` | Tương tác & Chạm đồng thời (`U37–U38`, `R05`) | Đã gom toàn bộ tương tác (`Chạm đồng thời`, nút giữ + chạm nhanh 3s thay thế, lưới 8 tương tác `Nhớ/Ôm/Hôn/Thả tim/Chọc/Xoa đầu/Làm hòa/Đi chơi`, bộ đếm `Nỗi nhớ hôm nay`, và ô `Lời nhắn ngắn, làm hòa & động viên` tới 200 ký tự) gọn trong `Góc vui`. |
| `V6-M01-Home-Dark-Binh.png` | Dark Mode + Đổi vai Bình (`U56`, `V6-22`) | Nền tối `#1A1718`, điểm nhấn hồng phấn `#F1A7B2`, chỉ hiện ảnh của An gửi cho Bình (`Hôm qua`, 2 ảnh `08:22` chưa xem + `09:22` đã xem, `"1 ảnh chưa xem >"`). **Sai lệch nhỏ còn lại:** Khi cùng hiển thị đồng thời `"Hôm qua"` + chip `"Về hôm nay"` + `"1 ảnh chưa xem >"` trên 1 hàng hẹp, chữ `"Hôm qua"` bị rút gọn thành `"Hôm..."`. Ghi nhận để tinh chỉnh đặt chip `"Về hôm nay"` gọn hơn hoặc giảm cỡ tiêu đề khi xem ngày cũ ở đợt bảo trì kế tiếp. |
| `V6-DynamicType-AccessibilityLarge.png` | Dynamic Type chữ lớn (`AccessibilityLarge`) | Bố cục Trang chủ giữ nguyên thứ bậc, không đè chữ, ảnh + dải 5 ảnh + ô trả lời + TabBar đều đọc rõ và chạm được. |

---

## 3. Hạng mục QA hình ảnh chưa chạy (trung thực)

- **iPhone XS thật (375×812, iOS 18.7.3) & VoiceOver trực tiếp:** `NOT RUN` (máy chủ Windows 11 không có thiết bị iPhone XS nối USB).
- **MapKit tải tile đường phố sống & GPS thật / Face ID / APNs / SideStore:** `NOT RUN` (cần chạy trên 2 iPhone thật hoặc kiểm tra bản Preview trên Appetize).
