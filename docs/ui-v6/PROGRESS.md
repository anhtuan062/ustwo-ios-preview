# UsTwo V6 — Nhật ký tiến độ triển khai (`PROGRESS.md`)

- **Nhánh làm việc:** `ustwo/ios-build`
- **Commit nền (baseline):** `d62ad27`
- **Mục tiêu:** Triển khai đầy đủ UsTwo V6 (5 tab theo `UsTwo-V6/mockups/01–05`, toàn bộ màn hình con `U01–U67` & `R01–R18`, tài nguyên nghệ thuật riêng cho tab Hai đứa & bộ ảnh Preview đời thường, sửa tận gốc lỗi hợp đồng Mục 7, kiểm chứng unit/SQL/UI test và soi ảnh iOS Simulator thật).

| Chặng | Nội dung | Trạng thái | Ghi chú & Bằng chứng |
|---|---|---|---|
| Chặng 1 | Đọc tài liệu V6, soi 5 ảnh PNG mẫu, lập `FEATURE-PARITY.md` & `UsTwo-V6-Tracking.csv`, tạo tài nguyên minh họa + ảnh Preview | ĐANG LÀM | Đã đọc trọn bộ Prompt, PDF 6 trang, Tracking CSV, soi đủ 5 PNG 852×1846; phát hiện đầy đủ lỗi Mục 7 (`touch_events.kind`, `syncSimultaneousTouch`, `routeDeepLink`, thiếu `avatar_media_id`/`cover_media_id` trên DTO, thiếu `moment_views`). Đang tạo bộ 5 icon nghệ thuật & ảnh Preview. |
| Chặng 2 | Migration SQL tương thích ngược (`000011`), mở rộng `BackendGateway` / `SupabaseBackendGateway` / `PreviewBackendGateway` / `PreviewWorldStore` / `AppEnvironment`, Theme V6 & `Components.swift` | CHƯA LÀM | — |
| Chặng 3 | Triển khai dọc `HomeTabView` V6 (dòng ảnh đối phương, phân trang cursor >60, trạng thái seen 1 giây ≥60%, dải thumbnail ngang, reaction, chụp đáp, xóa `quickTouchRow`) | CHƯA LÀM | — |
| Chặng 4 | Triển khai 4 tab còn lại V6 (`MapTabView`, `CaptureTabView`, `ChatTabView`, `UsTabView`) | CHƯA LÀM | — |
| Chặng 5 | Đồng bộ toàn bộ màn con (`U01–U67`, `R01–R18`), Companions (`WidgetKit`, `Scriptable`, `Notify PWA`), Unit Tests (`V6-01..V6-21`) & XCUITests V6 | CHƯA LÀM | — |
| Chặng 6 | Chạy `verify-all.ps1` + build macOS-15 (Xcode 16.4), chạy tests & trích xuất ảnh Simulator thật, so sánh trực tiếp với 5 PNG mẫu & sửa sai lệch | CHƯA LÀM | — |
| Chặng 7 | Cập nhật `UsTwo-V6-Tracking.csv`, `VISUAL-QA.md`, `FINAL.md`, `STATUS.md` và bàn giao | CHƯA LÀM | — |
