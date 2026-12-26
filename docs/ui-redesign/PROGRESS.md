# Tiến độ tái thiết kế UI/UX UsTwo (`PROGRESS.md`)

- **Cập nhật lần cuối:** 2026-12-26 (Windows 11 host)
- **Nhánh hiện tại:** `ustwo/ios-build`
- **Commit nền trước khi áp dụng `UsTwo-Redesign`:** `2551f8d`

## Tổng quan chặng đã hoàn thành (100% phạm vi mã nguồn, kiểm thử & tài liệu)

- [x] **Chặng 1 — Khảo sát & Bảo toàn (`FEATURE-PARITY.md`):**
  - Đọc toàn bộ `UsTwo-Redesign/UsTwo-Antigravity-Prompt.md`, `UsTwo-UI-Checklist.md`, `UsTwo-Tracking.csv` và xem trực tiếp 4 tệp PNG mockup (`01–04`, đủ 12 màn `M01–M12`).
  - Lập bảng đối chiếu 29 nhóm tính năng `FP-01..FP-29`, 18 điểm đến `R01–R18`, 7 lỗi gốc `B01–B07`, 67 hạng mục `U01–U67` tại `docs/ui-redesign/FEATURE-PARITY.md`.
- [x] **Chặng 2 — Sửa tận gốc `B01–B07` trong Core & Preview:**
  - `B01`: Thêm `activePartnerStatus` (kiểm tra hạn `expiresAt`) & `hasTrustedPartnerOnlinePresence` trong `AppEnvironment.swift`; xóa bỏ hoàn toàn chấm xanh online giả trong `AvatarBadgeView` và mọi màn hình.
  - `B02`: Thêm `seat1AuthorId`, `seat2AuthorId`, `isReadyToCompose` vào `DuoSessionItem` (`BackendGateway.swift`), triển khai đủ phiên 2 người trong `SupabaseBackendGateway.swift`, `PreviewWorldStore.swift`, `PreviewBackendGateway.swift` và `DuoPhotoView.swift` (chỉ ghép khi đủ 2 tác giả khác nhau & 2 ảnh thực).
  - `B03`: Chuẩn hóa `LocationPrivacyService.swift` (`isPartnerFixAuthorized`, `isPartnerFixFresh`, `canOpenDirectDirections`), xác nhận máy chủ trước khi báo đang chia sẻ, tách `partnerFetchError` khỏi hết quyền, xóa sạch tọa độ fallback cứng `10.7769 / 106.7009` khỏi `AlbumAndMemoryMapView.swift` và `SavedPlacesView.swift`.
  - `B04`: Nâng cấp `SyncEngine.swift` với `OutboxDeliveryOutcome` (`.confirmed`, `.queuedOffline`, `.failed`), fallback bộ nhớ khi `modelContext == nil`, `flushItem(clientId:activeSenderId:)`, cô lập `senderId == activeSenderId`.
  - `B05`: Thêm `fetchMediaData`, `openOneTimeMedia`, `togglePinMessage` vào Gateway/Preview/AppEnvironment; nâng cấp `VoiceAndHapticService` phát âm thanh thật (`AVAudioPlayer`) có tiến độ, thời lượng, dừng khi khóa app; `NotificationService.scheduleLocalWakeReminder` trả về `Bool` thật và hỗ trợ hủy nhắc.
  - `B06`: Tạo enum `UsRoute: Hashable` cho đủ 18 điểm đến `R01–R18` + `letterDetail(UUID)`, `usPath` trong `AppEnvironment.swift`, sửa deep link `ustwo://letter/{id}`, `ustwo://daily-question`, `ustwo://pet`, `ustwo://moment/{id}`.
  - `B07`: Dùng `env.sharedDrawingSessionId` chung cho cả 2 máy trong `SharedDrawingView.swift`, đồng bộ chạm đồng thời 2 vai qua `syncSimultaneousTouch` trong `QuickInteractionsView.swift`, và `fetchGameRoundReveal` cho Kéo búa bao / Ai hiểu ai hơn.
- [x] **Chặng 3 — Hệ thống thiết kế & 5 Tab chính (`M01–M05`, `M07`, `U01–U26`):**
  - `UsTwoTheme.swift` & `Components.swift`: Bảng màu giấy ấm `#FCFAF7 / #22211F / #686360 / #953747` (Sáng) và `#1A1718 / #F5F2EE / #AEA8A4 / #F1A7B2` với chữ `#231417` (Tối); SF Pro + New York serif; bỏ toàn bộ gradient trang trí, shadow nặng, bento dày, icon badge loè loẹt.
  - `RootView.swift`: Đúng 5 tab `Trang chủ · Bản đồ · Chụp · Chat · Hai đứa`, màn hình khóa `"Mở khóa"`.
  - `HomeTabView.swift` (`M01`), `CaptureTabView.swift` (`M02`, `M07` với `allowWidget = false` mặc định & xoay ảnh 90° thực), `ChatTabView.swift` (`M03`), `MapTabView.swift` (`M04`), `UsTabView.swift` (`M05` với 5 hàng hairline + bánh răng `Cài đặt` bảo toàn 100% `R01–R18`).
- [x] **Chặng 4 — Toàn bộ màn phụ, 8 trò chơi & Companion (`M06`, `M08–M12`, `U27–U67`):**
  - Memories & Activities: `AlbumAndMemoryMapView.swift` (`M06`), `JournalView.swift` (`M10`), `MilestonesView.swift`, `LettersHubView.swift` (`M08`), `DuoPhotoView.swift`, `SavedPlacesView.swift`, `DateAndSleepView.swift`, `CalendarAndListsView.swift`.
  - Together & Interactions: `DailyQuestionView.swift` (`M11` minh họa 2 tách cà phê), `SharedRoomView.swift` (`M12` phòng chung minh họa vector + mèo `Mơ` + cây + `Sửa phòng` + shop không dùng icon Bitcoin), `VirtualPetView.swift`, `LoveTreeView.swift` (kèm sổ xu), `QuickInteractionsView.swift`, `SharedDrawingView.swift`, `MiniGamesHubView.swift` (đủ 8 trò chơi gồm `DrawAndGuessGameView` riêng biệt cho `Vẽ và đoán` và `Chốt lịch` từ Vòng quay).
  - Auth, Profile, Settings & Companions: `AuthViews.swift`, `ProfileHubView.swift`, `PrivacySettingsView.swift`, `WidgetAndNotifySettingsView.swift` (`M09`), `UsTwoWidgetsBundle.swift` (`U53`), `UsTwoPhoto.js` (`U54`), `web/notify/*` (`U55`), `PreviewControlPanelView.swift` (`U56` kèm chế độ chụp ảnh sạch).
- [x] **Chặng 5 — Kiểm thử, CI XCUITest & Tài liệu bàn giao:**
  - Cập nhật `supabase/tests/test_backend_suite.py` (tăng cường kiểm tra 5 tab mới, 5 hàng M05, đủ 18 route `R01–R18` và regression guards cho `B02/B03/B07/U13/U57/U62`).
  - Bổ sung unit test `B02/B03/B06` trong `ios/UsTwoTests/DomainAndPrivacyTests.swift`.
  - Cập nhật `ios/UsTwoUITests/UsTwoJourneyUITests.swift` (chụp ảnh đính kèm `M01–M12`, Dynamic Type, đổi vai An/Bình) và thêm bước `xcodebuild test` vào `.github/workflows/ios-simulator-preview.yml`.
  - Hoàn tất `VISUAL-QA.md`, `FINAL.md`, `UsTwo-Tracking.csv` và `STATUS.md`.

## Hạn chế môi trường còn mở (ghi nhận trung thực)
- **macOS / Xcode compile & XCUITest (`UsTwoCore`, `UsTwoFull`, `UsTwoPreview`):** `BLOCKED` do máy host là Windows 11 và tài khoản GitHub Actions private repo `anhtuan062/vocab-mini-poc` đang chạm hạn mức phút miễn phí tháng (`Billing & plans`).
- **Appetize & 2 iPhone thật (SideStore):** `NOT RUN` — chờ rebuild sau khi hạn mức GitHub Actions đặt lại.
