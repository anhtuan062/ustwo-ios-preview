# Báo cáo tổng kết tái thiết kế UI/UX & Sửa lỗi gốc UsTwo (`FINAL.md`)

- **Ngày hoàn thành triển khai mã nguồn:** 2026-12-26
- **Nhánh Git:** `ustwo/ios-build`
- **Tài liệu chuẩn áp dụng:** `UsTwo-Redesign/UsTwo-Antigravity-Prompt.md`, `UsTwo-UI-Checklist.md`, `UsTwo-Tracking.csv` và 4 ảnh mockup PNG (`M01–M12`).

---

## 1. Đã hoàn thành toàn bộ phạm vi 100% mã nguồn

### 1.1. Sửa tận gốc 7 lỗi hệ thống (`B01–B07`)
- **B01 (Trạng thái hiện diện trung thực):** Xóa bỏ hoàn toàn chấm xanh online giả trên mọi avatar; thêm `activePartnerStatus` tự ẩn trạng thái quá hạn và `hasTrustedPartnerOnlinePresence` chỉ bật khi người kia tự chia sẻ `lastActiveAt` còn mới.
- **B02 (Ảnh đôi 2 vai thật):** Bổ sung `seat1AuthorId`, `seat2AuthorId`, `isReadyToCompose` vào `DuoSessionItem` cùng đầy đủ API phiên 2 người (`fetchActiveDuoSession`, `cancelDuoSession`, `fetchMediaData`); cấm tuyệt đối việc tự nhân đôi 1 ảnh của cùng 1 tác giả để ghép khung đôi.
- **B03 (Vị trí & tọa độ trung thực):** Gom quy tắc độ mới/quyền/chỉ đường về 1 nguồn duy nhất trong `LocationPrivacyService` (`isPartnerFixAuthorized`, `isPartnerFixFresh`, `canOpenDirectDirections`); xác nhận với máy chủ trước khi báo đang chia sẻ; phân biệt lỗi mạng với thu hồi quyền; xóa sạch tọa độ fallback cứng `10.7769/106.7009` khỏi `AlbumAndMemoryMapView` và `SavedPlacesView`, thay bằng tìm địa chỉ (`MKLocalSearch`) + `"Dùng vị trí hiện tại"`.
- **B04 (Outbox & SyncEngine đáng tin cậy):** Bổ sung `OutboxDeliveryOutcome` (`.confirmed`, `.queuedOffline`, `.failed`), fallback hàng đợi bộ nhớ khi không có `ModelContext`, theo dõi đúng `clientId` trong `CaptureTabView` và `ChatTabView` (không báo thành công giả, không nhân bản khi thử lại), cô lập hàng đợi theo `activeSenderId`.
- **B05 (Ảnh, thoại, xem 1 lần & nhắc cục bộ):** Nạp ảnh thật bất đồng bộ (`loadMediaData`), phát thoại thật có tiến độ/thời lượng/dừng khi khóa app (`VoiceAndHapticService`), xác nhận rõ trước khi tiêu thụ ảnh/thư xem 1 lần (`openOneTimeMedia`), và kiểm tra kết quả `Bool` thật của `scheduleLocalWakeReminder` kèm nút hủy nhắc.
- **B06 (Điều hướng định kiểu & Deep Link):** Xây dựng `UsRoute: Hashable` cho đủ 18 điểm đến `R01–R18` + `letterDetail(UUID)`, giữ ngăn xếp `usPath` độc lập và mở đúng đích cho `ustwo://letter/{id}`, `ustwo://daily-question`, `ustwo://pet`, `ustwo://moment/{id}` sau khi mở khóa.
- **B07 (Đồng bộ 2 người ở Bảng vẽ, Chạm cùng lúc & Trò chơi):** Thay `UUID()` cục bộ bằng `env.sharedDrawingSessionId`, đồng bộ chạm đồng thời qua `syncSimultaneousTouch`, tách riêng `DrawAndGuessGameView` khỏi `SharedDrawingView`, và bổ sung `fetchGameRoundReveal` cho Kéo búa bao / Ai hiểu ai hơn.

### 1.2. Tái thiết kế giao diện phẳng chuẩn biên tập (`U01–U67`, `M01–M12`, `R01–R18`)
- **Hệ thống thiết kế:** Áp dụng đúng bảng màu giấy ấm `#FCFAF7 / #22211F / #686360 / #953747` (Sáng) và `#1A1718 / #F5F2EE / #AEA8A4 / #F1A7B2` + chữ `#231417` (Tối); SF Pro cho tác vụ/chat và New York serif cho tiêu đề/nhật ký/thư; bỏ sạch gradient nền, shadow nặng và bento dày.
- **5 Tab chính (`M01–M05`, `M07`):** `Trang chủ`, `Bản đồ`, `Chụp`, `Chat`, `Hai đứa` — giữ toàn bộ 18 điểm đến `R01–R18` qua 5 hàng hairline sạch ở `Hai đứa` (`Album ảnh`, `Nhật ký`, `Thư`, `Lịch chung`, `Góc vui`) và bánh răng `Cài đặt`.
- **Đủ 8 trò chơi (`U60–U67`):** Cờ caro (9×9 + xác nhận ô + hòa), Kéo búa bao (lật đồng thời tiếng Việt), Vẽ và đoán (trò chơi riêng có từ bí mật và đổi vai), Ai hiểu ai hơn (so sánh song song), Thật hay thử thách (không phạt khi bỏ qua), Đố vui kỷ niệm (chế độ `Chơi` giấu đáp án & `Soạn`), Vòng quay (`Chốt lịch` tạo lịch hẹn thật), Thử thách 7/30 ngày (tách tiến độ + xác nhận khi đổi đợt).
- **Companion & Preview (`U52–U56`):** Đồng bộ giao diện phẳng biên tập cho `WidgetKit` (`UsTwoWidgetsBundle.swift`), `Scriptable` (`UsTwoPhoto.js`), `UsTwo Notify PWA` (`web/notify/*` kèm chế độ push-landing gọn) và `PreviewControlPanelView.swift` (thêm chế độ ẩn nút nổi để chụp ảnh sạch).

---

## 2. Bằng chứng kiểm chứng đã thực thi

| Kiểm tra | Kết quả | Chi tiết |
|---|---|---|
| `scripts/secret-scan.py` | **PASS** | 0 bí mật / khóa ký bị rò rỉ |
| `node --test supabase/tests/test_functions.mjs` | **PASS** | 10/10 bài kiểm thử Edge Functions & Web Push |
| `pytest supabase/tests/test_backend_suite.py` | **PASS (9/9, 1 skipped)** | Xác nhận 0 TODO/FIXME/fatalError, cân bằng dấu ngoặc toàn bộ tệp Swift, đúng 5 tab `["Trang chủ", "Bản đồ", "Chụp", "Chat", "Hai đứa"]`, đủ 5 hàng M05 + 18 route `R01–R18`, `allowWidget = false`, `isReadyToCompose`, `sharedDrawingSessionId`, `DrawAndGuessGameView`, 0 tọa độ cứng `10.7769/106.7009`, 0 `bitcoinsign`. (`1 skipped` là live Docker Postgres vì Docker Desktop đang tắt) |
| Biên dịch Xcode / `xcodebuild test` (`UsTwoCore`, `UsTwoFull`, `UsTwoPreview`, `UsTwoUITests`) | **BLOCKED** | Windows 11 không có Xcode; GitHub Actions private repo `anhtuan062/vocab-mini-poc` đang chạm hạn mức phút miễn phí tháng (`Billing & plans`). Đã cập nhật sẵn bước `xcodebuild test` trong `.github/workflows/ios-simulator-preview.yml`. |
| Kiểm thử Appetize (`UsTwo-Simulator.app.zip` bản mới) & 2 iPhone thật (SideStore) | **NOT RUN** | Cần chạy lại workflow CI sau khi mở khóa hạn mức GitHub Actions để tạo gói build mới. |

---

## 3. Việc người dùng cần làm khi có lại hạn mức GitHub Actions

1. Chạy `./scripts/Build-Preview.ps1` trên nhánh `ustwo/ios-build` để biên dịch bản `UsTwo-Simulator.app.zip` mới, chạy tự động `UsTwoJourneyUITests` và tải bộ ảnh chụp `M01–M12` về kiểm tra.
2. Chạy `./scripts/Build-UsTwo.ps1 -Variant both` để xuất bản `UsTwo-Core-unsigned.ipa`, `UsTwo-Full-unsigned.ipa` (có WidgetKit) và `UsTwo-Companions.zip` từ mã nguồn mới.
3. Tải `UsTwo-Simulator.app.zip` mới lên Appetize hoặc cài IPA qua SideStore trên 2 iPhone thật theo `docs/WINDOWS-SIDESTORE.md` và `docs/DEVICE-CHECKLIST.md`.
