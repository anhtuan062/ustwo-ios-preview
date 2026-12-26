# Đánh giá chất lượng trực quan & Đối chiếu Mockup (`VISUAL-QA.md`)

- **Ngày đánh giá:** 2026-12-26
- **Phạm vi:** 12 màn mockup chính thức (`M01–M12`), Màn đọc thư (`M08-LetterReader`), Dark Mode (`M01-Home-Dark-Binh`), Dynamic Type (`AccessibilityLarge`), Anti-AI Design Audit và Companion (`WidgetKit`, `Scriptable`, `UsTwo Notify`).
- **Bằng chứng iOS Simulator thật:** Biên dịch Xcode 16.4 trên Apple Silicon `macos-15` ([Run #51912747009](https://github.com/anhtuan062/ustwo-ios-preview/actions/runs/51912747009)), chạy thành công **4/4 `UsTwoJourneyUITests` PASS**, xuất trực tiếp 15 ảnh PNG chuẩn iOS (`1206×2622 px`) tại `dist/preview-redesign/51912747009/UsTwo-Appetize-Evidence-51912747009/screenshots/` và gói `UsTwo-Simulator.app.zip` (SHA-256: `9e856765836c60d2b016dc89f7bc96432fcb30e2150964b55613051e390863e2`).
- **Lỗi thực tế đã phát hiện và sửa tận gốc qua vòng soi ảnh Simulator thật (Run #51908999567 → #51912747009):**
  1. Tràn khung ngang ảnh ở `HomeTabView.swift` (`MomentImageView` dùng `.scaledToFill()` trong `ZStack` đẩy lệch mép trái văn bản) → bọc chuẩn bằng `Color.clear.overlay { Image(...).resizable().scaledToFill() }.clipped()` trên toàn bộ khung ảnh (`Home`, `Us`, `Capture`, `Chat`, `Letters`, `DuoPhoto`).
  2. Crash `AVCapturePhotoOutput` không có kết nối video trên Simulator ở `LiveCameraController` → kiểm tra phần cứng camera trước khi gọi `capturePhoto` và hiển thị khung ngắm mô phỏng sạch trong `USTWO_PREVIEW`.
  3. `Dark Mode` chưa áp lên `RootView` vì `.preferredColorScheme` trước đó chỉ gắn trên overlay → chuyển `forceDarkMode` lên `AppEnvironment` và áp trực tiếp tại `RootView`.
  4. `MapTabView` chưa tự căn giữa pin khi mở tab → gọi `recenterOnVisiblePins()` sau khi nạp vị trí đối phương.

---

## 1. Kiểm tra hệ thống màu sắc & độ tương phản (WCAG AA)

| Token | Light Mode | Dark Mode | Mục đích & Đánh giá |
|---|---|---|---|
| `background` | `#FCFAF7` | `#1A1718` | Nền giấy ấm tĩnh, không blob/gradient nền |
| `surface` | `#FFFFFF` | `#252122` | Thẻ phẳng với viền mảnh `1pt` (`divider`), không bóng đổ nặng |
| `surfaceElevated` | `#F2EEE9` | `#302B2C` | Ô nhập/chip phụ trung tính |
| `textPrimary` | `#22211F` | `#F5F2EE` | Tương phản > 14:1 trên nền chính |
| `textSecondary` | `#686360` | `#AEA8A4` | Tương phản > 5.4:1 trên nền chính |
| `accent` / `onAccent` | `#953747` / `#FFFFFF` | `#F1A7B2` / `#231417` | Tương phản > 6.5:1 (Light) và > 8.9:1 (Dark) |
| `bubbleIncoming` | `#EFEBE6` | `#302B2C` | Bong bóng chat người ấy tách biệt rõ với `#953747` |

---

## 2. Đối chiếu chi tiết 12 Mockup (`M01–M12`) trên ảnh iOS Simulator thật

| ID | Màn hình | Mockup gốc | Triển khai mã nguồn | Ảnh Simulator bản mới (Run #51912747009) |
|---|---|---|---|---|
| `M01` | Trang chủ | `01-home-camera-chat.png` (trái) | `HomeTabView.swift`: 2 avatar 36pt chồng nhẹ, `"An & Bé Bình"` + 1 dòng `"313 ngày bên nhau"`, menu `...`, ảnh sạch không đè chữ, tên + giờ + bookmark, chú thích serif, ô pill `"Trả lời Bé Bình…"` / `"Nhắn thêm…"`, 1 hàng ngang `Nhớ · Ôm · Hôn · ...` | **PASS** (`M01-Home-Light.png`, `M01-Home-Dark-Binh.png`, `DynamicType-AccessibilityLarge.png`) |
| `M02` | Chụp (Camera) | `01-home-camera-chat.png` (giữa) | `CaptureTabView.swift`: Nền đen `#000000`, thanh trên Flash / `"Ảnh"` / Timer, khung ngắm 4:5 có lưới 1/3 mảnh, thanh dưới ảnh gần nhất + nút chụp tròn trắng đồng tâm 78pt + đổi cam | **PASS** (`M02-Camera.png`) |
| `M03` | Chat | `01-home-camera-chat.png` (phải) | `ChatTabView.swift`: Đầu hội thoại Avatar + tên + trạng thái (không nút back, không chấm xanh giả) + kính lúp, gom tin & giờ theo quãng, bong bóng `#EFEBE6` / `#953747`, trình phát tin thoại, thanh soạn `[+] [Tin nhắn] [Mic/Gửi]` | **PASS** (`M03-Chat-Light.png`) |
| `M04` | Bản đồ | `02-map-us-album.png` (trái) | `MapTabView.swift`: MapKit phẳng, pill nổi `"Đang chia sẻ · Thông minh   Dừng"`, pin avatar `B` kèm nhãn `"Gần Công viên Tao Đàn"` & vòng tròn riêng tư gần đúng, thẻ đáy Avatar + tên + địa điểm & độ mới + `Chỉ đường \| Chia sẻ vị trí` | **PASS** (`M04-Map-Light.png`) |
| `M05` | Hai đứa | `02-map-us-album.png` (giữa) | `UsTabView.swift`: Tiêu đề serif lớn `"Hai đứa"` + bánh răng `Cài đặt`, ảnh bìa cặp đôi sạch, serif `"An & Bé Bình"` + `"313 ngày bên nhau"` (chạm mở Cột mốc), đúng 5 hàng hairline (`Album ảnh`, `Nhật ký`, `Thư [2]`, `Lịch chung`, `Góc vui`) | **PASS** (`M05-Us-Light.png`) |
| `M06` | Album ảnh | `02-map-us-album.png` (phải) | `AlbumAndMemoryMapView.swift`: Serif `"Album ảnh"`, `+` (Ảnh đôi) & `"Chọn"`, phân đoạn `Ảnh \| Địa điểm`, lọc thực trước khi gom nhóm tháng (`"Tháng 12"`), lưới 3 cột cách 2pt | **PASS** (`M06-Album.png`) |
| `M07` | Gửi ảnh | `03-send-letter-widget.png` (trái) | `CaptureTabView.swift`: `Chụp lại \| Gửi ảnh \| Xoay 90°`, ảnh xem trước sạch, chú thích gạch chân + bút chì, phân đoạn `Khoảnh khắc \| Chỉ trong chat`, công tắc `Hiện trên widget` **mặc định TẮT**, nút `"Gửi cho Bé Bình"` cố định đáy | **PASS** (`M07-SendPhoto.png`) |
| `M08` | Đọc thư | `03-send-letter-widget.png` (giữa) | `LettersHubView.swift`: Hộp thư đến (`M08-Letters.png`) + màn đọc thư tạp chí (`M08-LetterReader.png`) với ảnh đầu thư sạch, ngày `"26 tháng 12"`, lời chào serif nghiêng `"Gửi An,"`, thân thư serif thoáng dòng, chữ ký nghiêng `"Bé Bình"`, nút `"→ Viết thư đáp"` | **PASS** (`M08-Letters.png`, `M08-LetterReader.png`) |
| `M09` | Ảnh trên widget | `03-send-letter-widget.png` (phải) | `WidgetAndNotifySettingsView.swift`: Phân đoạn `Ảnh trên widget \| Báo khi có tin`, xem trước vuông bo góc + `"Xem trước"`, công tắc `"Hiện ảnh của Bé Bình"`, chọn `Widget iPhone` / `Scriptable`, `"Hướng dẫn cài đặt >"` | **PASS** (`M09-WidgetSettings.png`) |
| `M10` | Nhật ký | `04-journal-question-room.png` (trái) | `JournalView.swift`: Serif `"Nhật ký"` + nút viết góc trên, chuyển `Dòng thời gian \| Cột mốc`, ngày `"12 tháng 12"`, ảnh bo góc sạch, tiêu đề serif, 2 dòng dẫn + pin địa điểm | **PASS** (`M10-Journal.png`) |
| `M11` | Câu hỏi hôm nay | `04-journal-question-room.png` (giữa) | `DailyQuestionView.swift`: Minh họa nét mảnh hai tách cà phê, câu hỏi serif căn giữa, ô nhập gạch đáy, chú thích `"Cùng mở khi cả hai đã trả lời."`, nút `"Gửi câu trả lời"` `#953747` | **PASS** (`M11-DailyQuestion.png`) |
| `M12` | Phòng chung | `04-journal-question-room.png` (phải) | `SharedRoomView.swift`: Serif `"Phòng chung"`, minh họa vector ấm (cửa sổ hoa giấy, ghế sofa xanh rêu, mèo `Mơ` ngủ, cây chậu đất nung, khung ảnh tường), chú thích `"Mơ đang ngủ"`, 2 hàng `Chăm Mơ >` & `Tưới cây >`, nút đáy `"Sửa phòng"` | **PASS** (`M12-SharedRoom.png`) |

---

## 3. Kiểm tra quy tắc chống giao diện cảm giác AI (Anti-AI Audit)

| Quy tắc | Kết quả kiểm tra (mã nguồn + ảnh iOS Simulator thật) |
|---|---|
| Không gradient trang trí trên nền / nút / bong bóng chat | **PASS** — Xác nhận trực tiếp trên cả 15 ảnh Simulator thật và mã nguồn. |
| Không bóng đổ nặng trên thẻ | **PASS** — Thẻ phẳng viền `1pt` `UsTwoTheme.divider` sạch sẽ trên cả Light & Dark Mode. |
| Không chấm xanh online giả trên avatar | **PASS** — Đã xóa hoàn toàn `showOnlineDot` khỏi `AvatarBadgeView`; xác nhận trên `M01`, `M03`, `M04`. |
| Không thẻ thống kê bento dày đặc ở `Hai đứa` | **PASS** — `M05-Us-Light.png` hiển thị đúng ảnh bìa + tên + số ngày + 5 hàng hairline. |
| Không icon Bitcoin (`bitcoinsign`) cho xu ảo | **PASS** — `test_backend_suite.py` xác nhận 0 xuất hiện `bitcoinsign` trong toàn bộ `ios/UsTwo/Features/`. |
| Không tọa độ fallback cứng `10.7769 / 106.7009` | **PASS** — `test_backend_suite.py` xác nhận 0 xuất hiện trong toàn bộ `ios/UsTwo/Features/`. |
| `allowWidget` mặc định TẮT ở màn gửi ảnh (`M07`) | **PASS** — Xác nhận trực quan công tắc `Hiện trên widget` ở trạng thái TẮT trên `M07-SendPhoto.png`. |
| Vùng chạm tối thiểu `44×44 pt`, Dark Mode & `DynamicType-AccessibilityLarge` | **PASS** — Xác nhận trên `M01-Home-Dark-Binh.png` và `DynamicType-AccessibilityLarge.png`. |
