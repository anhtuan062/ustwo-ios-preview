# UsTwo Design System v2.0 — "Warm Editorial Keepsake"

Thiết kế giao diện mới cho UsTwo được xây dựng theo quy chuẩn của `ui-ux-pro-max`, `ui-ux-design` và `design-system`, tối ưu riêng cho **iOS 18 SwiftUI** (iPhone XS 375×812pt trở lên, Light & Dark mode, Dynamic Type, Reduced Motion).

---

## 1. Triết lý thẩm mỹ

- **Warm Editorial Keepsake:** kết hợp cảm giác **cuốn sổ lưu giữ kỷ niệm sang trọng** (nền giấy ngà ấm, chữ tiêu đề serif *New York*, ảnh Polaroid tràn viền có scrim tối bảo đảm độ tương phản ≥7:1) với **trải nghiệm xúc giác hiện đại của iOS 18** (nút chạm nhún nhẹ theo spring 280ms, haptic feedback, thẻ Bento có chiều sâu bóng đổ ấm, bong bóng chat bất đối xứng).
- **Kỷ luật biểu tượng & tương phản (`pro-rules.md`):**
  - Toàn bộ biểu tượng cấu trúc dùng **SF Symbols** đồng nhất (không dùng emoji thay cho icon điều hướng/cài đặt).
  - Mọi vùng chạm tương tác đạt tối thiểu **44×44pt**.
  - Màu chữ chính/phụ đạt độ tương phản **≥4.5:1** trên cả Light Mode và Dark Mode.
  - Luôn kiểm tra `@Environment(\.accessibilityReduceMotion)` cho mọi hiệu ứng scale/chuyển cảnh.

---

## 2. Token màu sắc & phân cấp bề mặt (`UsTwoTheme.swift`)

| Token | Light Mode | Dark Mode | Vai trò |
|---|---|---|---|
| `background` | `#FBF7F2` (Warm Pearl Linen) | `#151114` (Deep Velvet Plum) | Nền chính kết hợp `UsTwoAmbientBackground` |
| `surface` | `#FFFEFC` (Crisp Warm Paper) | `#231E22` (Elevated Plum Card) | Thẻ nội dung, sheet, bong bóng người ấy |
| `surfaceElevated` | `#F4EEE7` (Soft Sand) | `#312A2F` (Raised Pill Surface) | Ô nhập liệu, pill phụ, trạng thái mặc định |
| `accent` | `#C45B6B` (Editorial Rose, 4.6:1 trên trắng) | `#EC7E8D` (Luminous Rose) | CTA chính, tab đang chọn, bong bóng chat của mình |
| `accentDeep` | `#A84154` (Deep Berry Rose) | `#D05D6F` | Đuôi gradient nút chính & bong bóng chat |
| `peach` | `#D87951` (Warm Terracotta) | `#F19E77` | Avatar người ấy, nút Ôm, thẻ Thư & Ảnh đôi |
| `sage` | `#46916E` (Botanical Sage) | `#73C9A0` | Bản đồ, trạng thái trực tuyến, Cây tình yêu |
| `honey` | `#C98B2A` (Warm Honey) | `#F1C065` | Cột mốc, Nhật ký, Câu hỏi ngày, cảnh báo ngoại tuyến |
| `plum` | `#7C60A9` (Twilight Plum) | `#B596E5` | Phòng chung, Hôn, Bảng vẽ & Chế độ ngủ |

---

## 3. Hệ thống chữ, khoảng cách, bo góc & chuyển động

- **Typography:**
  - Tiêu đề cảm xúc / tên cặp đôi / số ngày yêu / chú thích hero: **System Serif (`New York`)** (`UsTwoTheme.editorialTitle`, `UsTwoTheme.editorialDisplay`).
  - Nội dung hội thoại, nhãn điều khiển, bảng chọn: **SF Pro** kết hợp `.monospacedDigit()` cho số ngày, pin, giờ, khoảng cách và đồng hồ đếm ngược.
  - Nhãn phân mục trên đầu section (*eyebrow*): `.caption2.weight(.bold)` giãn chữ `tracking(1.0)`.
- **Spacing & Radius (nhịp 4/8pt):** `spacingXS=6`, `spacingSM=10`, `spacingMD=16`, `spacingLG=24`, `spacingXL=32`; `cornerSM=14`, `cornerMD=22`, `cornerLG=28`.
- **Chuyển động & Xúc giác:** `UsTwoTactileButtonStyle` (scale `0.965`, spring `0.28s / 0.72`, tắt scale khi bật Reduce Motion) + `UsTwoHaptics` (`.light`, `.medium`, `.success`).

---

## 4. Các màn hình đã thiết kế lại

1. **Tab 1 — `HomeTabView`:** Header ghép đôi có vòng avatar + chấm trực tuyến + ô đếm số ngày yêu; thẻ **Polaroid Magazine Hero** tràn viền kèm chip người gửi/giờ trên ảnh, scrim tối 3 điểm dừng và nút `Trả lời` dạng glass; thanh chỉ báo carousel dạng capsule hoạt họa; thẻ Bản đồ thu nhỏ dạng radar, thẻ Cột mốc có vòng tròn tiến độ `Circle().trim`, thẻ Thế giới chung; thanh Trạng thái kèm badge pin; cụm 4 nút chạm nhanh (`Nhớ`, `Ôm`, `Hôn`, `Thêm`) có badge đếm nổi và haptic.
2. **Tab 2 — `MapTabView`:** Ghim avatar có vòng hào quang radar khi bật Trực tiếp; thanh trạng thái nổi dạng `.ultraThinMaterial` kèm nút **Dừng ngay** đỏ rõ ràng; bottom sheet bo tròn `28pt` có tay nắm kéo, badge khoảng cách và nút Apple Maps.
3. **Tab 3 — `CaptureTabView`:** Khung ngắm bo góc `32pt` kèm nút Flash & Hẹn giờ nổi dạng glass ngay trên khung ảnh; studio fallback đẹp mắt khi chưa bật máy ảnh (kèm nút chụp ảnh mẫu riêng trong `USTWO_PREVIEW`); nút chụp hai vòng tròn có gradient; màn xem lại dạng Polaroid và 2 thẻ chọn điểm đến trực quan (**Gửi khoảnh khắc** vs **Chỉ trong chat**).
4. **Tab 4 — `ChatTabView`:** Header hiển thị avatar + trạng thái sống của người ấy; bong bóng chat bất đối xứng (gradient hồng cho mình, giấy ngà có viền mảnh cho người ấy), thanh trích dẫn trả lời có vạch dọc màu hồng, thanh sóng âm trực quan cho tin thoại, thẻ khoảnh khắc inline và thanh nhập liệu nổi dạng capsule.
5. **Tab 5 — `UsTabView`:** Chuyển từ `List` cài đặt đơn điệu sang **Editorial Bento Hub** có thẻ Hero tổng quan (Ngày yêu / Khoảnh khắc / Tin nhắn), lưới Bento 2 cột cho **Kỷ niệm & Thư** và **Thế giới chung (V2.0)**, và nhóm thẻ chuẩn Apple Health cho **Tương tác nhanh**, **Hoạt động chung**, **Hồ sơ & Quyền riêng tư** (giữ nguyên đủ 18 `NavigationLink`).
6. **Xác thực, Khóa ứng dụng & Ảnh mẫu Preview (`AuthViews.swift`, `RootView.swift`, `PreviewWorldStore.swift`):** Thẻ kính trên nền `UsTwoAmbientBackground` và bộ sinh 10 tranh phong cảnh CoreGraphics nhiều lớp (hoàng hôn, sông đêm, đồi thông, biển sương, ánh bokeh) thay cho hình tròn phẳng cũ.
