# Đánh giá chất lượng trực quan & Đối chiếu Mockup (`VISUAL-QA.md`)

- **Ngày đánh giá:** 2026-12-26
- **Phạm vi:** 12 màn mockup chính thức (`M01–M12`), Dark Mode, Dynamic Type, Anti-AI Design Audit và Companion (`WidgetKit`, `Scriptable`, `UsTwo Notify`).
- **Lưu ý tính trung thực của kiểm chứng:** Máy chủ làm việc là Windows 11 không có Xcode/macOS cục bộ và GitHub Actions private repo `anhtuan062/vocab-mini-poc` hiện đang chạm hạn mức phút miễn phí tháng. Do đó cột **Kiểm tra cấu trúc & mã nguồn** đã thực hiện đầy đủ (`PASS`), còn cột **Ảnh chụp thực tế từ iOS Simulator** được ghi trung thực là `BLOCKED (chờ rebuild CI macOS)` — không sử dụng ảnh của bản cũ tiền-redesign làm bằng chứng cho bản mới.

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

## 2. Đối chiếu chi tiết 12 Mockup (`M01–M12`)

| ID | Màn hình | Mockup gốc | Triển khai mã nguồn | Ảnh Simulator bản mới |
|---|---|---|---|---|
| `M01` | Trang chủ | `01-home-camera-chat.png` (trái) | `HomeTabView.swift`: 2 avatar 36pt chồng nhẹ, `"An & Bình"` + 1 dòng `"313 ngày bên nhau"`, menu `...`, ảnh sạch không đè chữ, tên + giờ + bookmark, chú thích serif, ô pill `"Trả lời Bình…"` / `"Nhắn thêm…"`, 1 hàng ngang `Nhớ · Ôm · Hôn · ...` | `BLOCKED` (chờ CI macOS) |
| `M02` | Chụp (Camera) | `01-home-camera-chat.png` (giữa) | `CaptureTabView.swift`: Nền đen `#000000`, thanh trên Flash / `"Ảnh"` / Timer, khung ngắm 4:5 có lưới 1/3 mảnh, thanh dưới ảnh gần nhất + nút chụp tròn trắng đồng tâm 78pt + đổi cam | `BLOCKED` (chờ CI macOS) |
| `M03` | Chat | `01-home-camera-chat.png` (phải) | `ChatTabView.swift`: Đầu hội thoại Avatar + tên (không nút back, không chấm xanh giả) + kính lúp, gom tin & giờ theo quãng, thumbnail ảnh thực, bong bóng `#EFEBE6` / `#953747`, `"Đã gửi"` ở tin ra cuối nhóm, thanh soạn `[+] [Tin nhắn] [Mic/Gửi]` | `BLOCKED` (chờ CI macOS) |
| `M04` | Bản đồ | `02-map-us-album.png` (trái) | `MapTabView.swift`: MapKit phẳng, pill nổi `"Đang chia sẻ · X phút   Dừng"`, pin avatar kèm nhãn địa điểm, thẻ đáy Avatar + tên + địa điểm & độ mới + `"1,2 km"` + gạch mảnh + `Chỉ đường \| Chia sẻ vị trí` | `BLOCKED` (chờ CI macOS) |
| `M05` | Hai đứa | `02-map-us-album.png` (giữa) | `UsTabView.swift`: Tiêu đề serif lớn `"Hai đứa"` + bánh răng `Cài đặt`, ảnh bìa cặp đôi sạch, serif `"An & Bình"` + `"313 ngày bên nhau"` (chạm mở Cột mốc), đúng 5 hàng hairline (`Album ảnh`, `Nhật ký`, `Thư`, `Lịch chung`, `Góc vui`) | `BLOCKED` (chờ CI macOS) |
| `M06` | Album ảnh | `02-map-us-album.png` (phải) | `AlbumAndMemoryMapView.swift`: Serif `"Album ảnh"`, `+` (Ảnh đôi) & `"Chọn"`, phân đoạn `Ảnh \| Địa điểm`, lọc thực trước khi gom nhóm tháng (`"Tháng 12"`), lưới 3 cột cách 2pt (đổi sang 2 cột khi cần) | `BLOCKED` (chờ CI macOS) |
| `M07` | Gửi ảnh | `03-send-letter-widget.png` (trái) | `CaptureTabView.swift`: `Chụp lại \| Gửi ảnh \| Xoay 90°`, ảnh xem trước sạch, chú thích gạch chân + bút chì, phân đoạn `Khoảnh khắc \| Chỉ trong chat`, công tắc `Hiện trên widget` **mặc định TẮT**, nút `"Gửi cho Bình"` cố định đáy | `BLOCKED` (chờ CI macOS) |
| `M08` | Đọc thư | `03-send-letter-widget.png` (giữa) | `LettersHubView.swift`: Ảnh đầu thư (chỉ ảnh được phép), ngày `"12 tháng 12"`, lời chào serif nghiêng `"Gửi An,"`, thân thư serif thoáng dòng, chữ ký nghiêng căn phải, nút cuối trang `"→ Viết thư đáp"` | `BLOCKED` (chờ CI macOS) |
| `M09` | Ảnh trên widget | `03-send-letter-widget.png` (phải) | `WidgetAndNotifySettingsView.swift`: Phân đoạn tác vụ `Ảnh trên widget \| Báo khi có tin`, xem trước vuông bo góc + `"Xem trước"`, công tắc `"Hiện ảnh của Bình"`, chọn `Widget iPhone` / `Scriptable`, `"Hướng dẫn cài đặt >"` | `BLOCKED` (chờ CI macOS) |
| `M10` | Nhật ký | `04-journal-question-room.png` (trái) | `JournalView.swift`: Serif `"Nhật ký"` + nút viết góc trên, chuyển `Dòng thời gian \| Cột mốc`, ngày `"12 tháng 12"`, ảnh tùy chọn, tiêu đề serif `"Quán cũ, bàn cũ"`, 2 dòng dẫn + pin địa điểm | `BLOCKED` (chờ CI macOS) |
| `M11` | Câu hỏi hôm nay | `04-journal-question-room.png` (giữa) | `DailyQuestionView.swift`: Minh họa nét mảnh hai tách cà phê, câu hỏi serif căn giữa, ô nhập gạch đáy, chú thích `"Cùng mở khi cả hai đã trả lời."`, nút `"Gửi câu trả lời"` `#953747` | `BLOCKED` (chờ CI macOS) |
| `M12` | Phòng chung | `04-journal-question-room.png` (phải) | `SharedRoomView.swift`: Serif `"Phòng chung"`, minh họa vector ấm (cửa sổ hoa giấy, ghế sofa xanh rêu, mèo `Mơ` ngủ, cây chậu đất nung, khung ảnh tường), chú thích `"Mơ đang ngủ"`, 2 hàng `Chăm Mơ >` & `Tưới cây >`, nút đáy `"Sửa phòng"` | `BLOCKED` (chờ CI macOS) |

---

## 3. Kiểm tra quy tắc chống giao diện cảm giác AI (Anti-AI Audit)

| Quy tắc | Kết quả kiểm tra mã nguồn |
|---|---|
| Không gradient trang trí trên nền / nút / bong bóng chat | **PASS** — Đã xóa `warmHeroGradient`, `accentGradient`, radial blob trên cả iOS và `web/notify/styles.css`. |
| Không bóng đổ nặng trên thẻ | **PASS** — Mọi thẻ dùng mặt phẳng + viền mảnh 1pt `UsTwoTheme.divider`. |
| Không chấm xanh online giả trên avatar | **PASS** — Đã xóa hoàn toàn tham số `showOnlineDot` khỏi `AvatarBadgeView`. |
| Không thẻ thống kê bento dày đặc ở `Hai đứa` | **PASS** — `UsTabView.swift` chỉ còn 1 ảnh bìa + tên + số ngày + đúng 5 hàng hairline. |
| Không icon Bitcoin (`bitcoinsign`) cho xu ảo | **PASS** — `test_backend_suite.py` xác nhận 0 xuất hiện `bitcoinsign` trong toàn bộ `ios/UsTwo/Features/`. |
| Không tọa độ fallback cứng `10.7769 / 106.7009` | **PASS** — `test_backend_suite.py` xác nhận 0 xuất hiện trong toàn bộ `ios/UsTwo/Features/`. |
| `allowWidget` mặc định TẮT ở màn gửi ảnh (`M07`) | **PASS** — `CaptureTabView.swift` khởi tạo `@State private var allowWidget = false`. |
| Vùng chạm tối thiểu `44×44 pt` và hỗ trợ `accessibilityReduceMotion` | **PASS (mã nguồn)** — Áp dụng `UsTwoTheme.minTouchSize = 44` và kiểm tra `@Environment(\.accessibilityReduceMotion)` tại `UsTwoTactileButtonStyle`, `QuickInteractionsView`, `DecisionWheelView`. |

---

## 4. Kế hoạch nghiệm thu ảnh chụp thực tế khi mở lại CI macOS

Workflow `.github/workflows/ios-simulator-preview.yml` đã được bổ sung bước chạy `xcodebuild test -scheme UsTwoPreview` thực thi `UsTwoJourneyUITests`, tự động chụp và đính kèm ảnh PNG cho `M01–M12` và `DynamicType-AccessibilityLarge` vào artifact `UsTwo-Appetize-Evidence-<run_id>`. Ngay khi hạn mức GitHub Actions đặt lại, chạy `./scripts/Build-Preview.ps1` sẽ tự động sinh gói `UsTwo-Simulator.app.zip` mới kèm bộ ảnh chụp xác minh thực tế.
