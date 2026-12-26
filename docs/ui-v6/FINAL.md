# UsTwo V6 — Báo cáo bàn giao hoàn thiện (`FINAL.md`)

- **Ngày cập nhật:** 2026-12-26
- **Nhánh Git:** `ustwo/ios-build` (commit mã nguồn V6: `48192b0`, snapshot public zero-secret: `9ac4e4443f31113df26b140ee7cc48c29521e220`)
- **Tài liệu chuẩn áp dụng:** `UsTwo-V6/UsTwo-V6-Antigravity-Prompt.md`, `UsTwo-V6/UsTwo-V6.pdf`, `UsTwo-V6/UsTwo-V6-Tracking.csv`, `UsTwo-V6/mockups/01–05.png`

---

## 1. Tổng hợp phạm vi đã triển khai & mức độ kiểm chứng (Mục 10)

| Hạng mục | Đã triển khai trong mã nguồn | Đã kiểm chứng tự động / ảnh Simulator thật (`PASS`) | Còn lại (`NOT RUN` / `BLOCKED` do thiếu phần cứng / dịch vụ ngoài) |
|---|---:|---:|---|
| **5 tab chính đối chiếu trực tiếp với 5 PNG mockup V6 (`M01–M05`)** | **5/5** | **5/5** (đã chụp & soi trực tiếp 16 PNG từ `Run #51929812010`) | MapKit vector tiles cần mạng thật trên iPhone / Appetize; chưa chụp trên iPhone XS vật lý |
| **12 mốc đối chiếu giao diện (`M01–M12`)** | **12/12** | **12/12** (`V6-M01`..`V6-M12` PNG thật) | VoiceOver trực tiếp & iPhone XS 375pt vật lý |
| **67 hạng mục chức năng (`U01–U67`)** | **67/67** | **31/67** kiểm chứng trực tiếp qua Unit Tests (`10/10`), Node/Pytest (`19/19`) & XCUITests (`4/4` + 16 ảnh) | **36/67** đã triển khai đầy đủ theo V6 nhưng cần kiểm thử tương tác thủ công / 2 iPhone thật / Supabase live (xem chi tiết từng dòng trong `docs/ui-v6/UsTwo-V6-Tracking.csv`) |
| **18 tuyến điều hướng (`R01–R18`)** | **18/18** | **18/18** tuyến được xác nhận cấu trúc bằng `pytest`; **10/18** tuyến đã đi qua thực tế & chụp ảnh trong `UsTwoJourneyUITests` | **8/18** tuyến còn lại cần mở thủ công trên Appetize / iPhone thật |
| **8 trò chơi trong Góc vui (`U60–U67`)** | **8/8** | Đã giữ nguyên vẹn 8 trò chơi (`MiniGamesView.swift`) & kiểm tra compile release `Core`/`Full`/`Preview` | Test chơi 2 vai trực tiếp trên 2 máy (`V6-19`): `NOT RUN` |
| **22 kịch bản kiểm thử V6 (`V6-01`..`V6-22`)** | **22/22** (code & migration hỗ trợ đủ) | **5/22 PASS đầy đủ** (`V6-01`, `V6-02`, `V6-03`, `V6-04` logic gate, `V6-15` deep link parser + lock); **8/22 PASS phần Simulator/Unit** (`V6-07`, `V6-10`, `V6-12`, `V6-13`, `V6-14`, `V6-17`, `V6-21`, `V6-22`) | **9/22** (`V6-05`, `V6-06`, `V6-08`, `V6-09`, `V6-11`, `V6-16`, `V6-18`, `V6-19`, `V6-20`) có mã nguồn/kịch bản đầy đủ (`longHistory125`, `find_message_by_moment`, `touch_presence`...) nhưng cần chạy kiểm thử E2E/2 máy thật/live Postgres (`NOT RUN` / `BLOCKED`) |

---

## 2. Lỗi hợp đồng & kiến trúc Mục 7 đã phát hiện và sửa tận gốc

1. **`touch_events.kind` thiếu `'note'` và `syncSimultaneousTouch` gọi sai `sendTouch(..., kind: "simultaneous")`:**
   - Tạo migration tương thích ngược `supabase/migrations/20261227000011_v6_seen_touch_and_avatars.sql` bổ sung `'note'` vào `touch_events_kind_check`, tạo bảng `touch_presence` + RPC `set_touch_presence` (TTL 15 giây, RLS theo thành viên cặp), cập nhật `SupabaseBackendGateway` và `QuickInteractionsView` (kiểm tra 1..200 ký tự, giữ nháp khi lỗi).
2. **`PreviewBackendGateway.sendTouch` trước đây luôn trả khớp giả cho `"miss"`:**
   - Thay bằng đối chiếu cửa sổ 30 giây thực dựa trên `clock.now` giữa 2 vai trong `PreviewWorldStore` (`29s` khớp, `31s` không khớp).
3. **`AppEnvironment.routeDeepLink` từng đưa `ustwo://touch/{kind}` về Home và bỏ qua `messageId` của `ustwo://chat?messageId=`:**
   - Sửa định tuyến `.touch` về `Hai đứa → Góc vui → Tương tác` (`usPath = [.funHub, .quickInteractions]`) và `.chat(messageId)` đặt `focusedMessageId` + cuộn tới đúng tin trong `ChatTabView`.
4. **Trả lời ảnh trên Home từng chỉ tìm tin gốc trong `env.messages` hiện tải:**
   - Bổ sung RPC `find_message_by_moment` và `resolveLinkedMessageId(for:)` để luôn gắn đúng `messages.moment_id` ngay cả khi tin gốc nằm ngoài trang Chat hiện tại; chặn gửi khi ảnh gốc vừa bị thu hồi và giữ nguyên chữ người dùng đang gõ.
5. **Trạng thái đã xem riêng từng người (`moment_views`) & đồng bộ ngược offline-to-online:**
   - Bổ sung bảng `moment_views` (RLS chỉ chủ sở hữu thấy hàng của mình), RPC `mark_moment_seen`, `fetch_unseen_partner_moments_count`, `fetch_partner_moments_page` phân trang cursor `(created_at, id)` vượt mốc 60 ảnh, `MomentSeenStore` cô lập theo `(viewerId, coupleId, pairVersion)`, và đồng bộ ngược những ảnh đã xem khi offline ngay khi có mạng trở lại.
6. **Ảnh bìa `Hai đứa` & ảnh đại diện độc lập (`couples.cover_media_id`, `profiles.avatar_media_id`):**
   - Tách hoàn toàn ảnh bìa khỏi `moments.first`; cho phép đổi trực tiếp bằng `PhotosPicker` tại `UsTabView` và `ProfileHubView`.
7. **Tài nguyên minh họa riêng cho Tab 5 và cô lập tài nguyên Preview:**
   - 5 icon màu nước vẽ riêng (`us_icon_album`, `us_icon_journal`, `us_icon_letters`, `us_icon_calendar`, `us_icon_fun`) đóng gói trong `ios/UsTwo/Resources/V6Icons.xcassets` (Core + Full + Preview).
   - 9 ảnh đời thường/chân dung Hà Nội đặt riêng trong `ios/UsTwoPreviewSupport/PreviewAssets.xcassets` (chỉ compile vào `UsTwoPreview`; kiểm chứng kích thước IPA Core 5.00 MB / Full 5.13 MB so với Preview 9.09 MB).

---

## 3. Lệnh đã chạy, CI Runs và Artifact đã tải về + đối chiếu SHA-256

### Kiểm chứng cục bộ (Windows 11)
- `.\scripts\verify-all.ps1` → **PASS** (`scripts/secret-scan.py`: 0 secrets; `node --test supabase/tests/test_functions.mjs`: **10/10 PASS**; `pytest -v supabase/tests/test_backend_suite.py`: **9/9 PASS**, `1 SKIPPED` live Docker Postgres do Docker Desktop chưa bật).

### Build & kiểm chứng thật trên GitHub Actions (`anhtuan062/ustwo-ios-preview`, zero-secret)
1. **iOS Simulator Preview + Unit Tests + UI Tests (`v6-final`):**
   - Run: [https://github.com/anhtuan062/ustwo-ios-preview/actions/runs/51929812010](https://github.com/anhtuan062/ustwo-ios-preview/actions/runs/51929812010) (**PASS**, 19m38s, `macos-15`, Xcode 16.4, `iphonesimulator18.5`)
   - `UsTwoTests`: **10/10 PASS** | `UsTwoJourneyUITests`: **4/4 PASS** | Smoke test khởi chạy: **PASS**
   - `UsTwo-Simulator.app.zip`: `C:\APP\dist\preview-v6\51929812010\appetize\UsTwo-Simulator.app.zip` (9,088,316 bytes)
     - SHA-256 khớp: `b8ae30b999771d3361cd6324ff06d217ed95902028383168055bcea7f22230ca`
   - 16 ảnh PNG Simulator thật (`1206×2622`): `C:\APP\dist\preview-v6\51929812010\evidence\screenshots\`
2. **Unsigned Release IPAs (`Core`, `Full` + WidgetKit) & Companions (`v6-final`):**
   - Run: [https://github.com/anhtuan062/ustwo-ios-preview/actions/runs/51929815230](https://github.com/anhtuan062/ustwo-ios-preview/actions/runs/51929815230) (**PASS**)
   - `UsTwo-Core-unsigned.ipa`: `C:\APP\dist\v6-ipa\51929815230\UsTwo-core-unsigned-51929815230\UsTwo-Core-unsigned.ipa` (5,003,294 bytes)
     - SHA-256 khớp: `dc55a167bd334019819a461b41bc3d9cfb2bda8f410a9aaa4ee7c8d28ce2acf3`
   - `UsTwo-Full-unsigned.ipa`: `C:\APP\dist\v6-ipa\51929815230\UsTwo-full-unsigned-51929815230\UsTwo-Full-unsigned.ipa` (5,129,863 bytes)
     - SHA-256 khớp: `b17af484446436490abe138d0421350bba1f7e15d199abc4ea90f529bb61e1c1`
   - `UsTwo-Companions.zip`: `C:\APP\dist\v6-ipa\51929815230\UsTwo-Companions-51929815230\UsTwo-Companions.zip` (23,229 bytes)
     - SHA-256 khớp: `e597b659c68b7d421eabbaaba983d4f4dbbaf62a09c5bf9e115b73b6ea53e1d7`

---

## 4. Hướng dẫn kiểm chứng phần còn lại trên Appetize & 2 iPhone thật

1. **Dùng thử tương tác trên Windows (Appetize):** Tải `C:\APP\dist\preview-v6\51929812010\appetize\UsTwo-Simulator.app.zip` lên [appetize.io/upload](https://appetize.io/upload) (chọn iOS 18, iPhone 16 Pro / iPhone XS), mở bảng điều khiển Preview để thử đủ kịch bản `longHistory125`, đổi vai An/Bình, mất mạng, tua giờ, 8 trò chơi.
2. **Áp dụng migration SQL V6 lên Supabase thật:** Chạy `supabase db push` để áp dụng `20261227000011_v6_seen_touch_and_avatars.sql` và chạy lại `pytest supabase/tests/test_backend_suite.py` khi Docker Desktop mở để kiểm chứng live PostgreSQL RLS.
3. **Cài trên 2 iPhone thật qua SideStore:** Dùng `UsTwo-Core-unsigned.ipa` (Apple ID miễn phí + Scriptable + Notify PWA) hoặc `UsTwo-Full-unsigned.ipa` (kèm WidgetKit) theo `docs/WINDOWS-SIDESTORE.md` và nghiệm thu checklist 2 máy thật tại `docs/DEVICE-CHECKLIST.md` (Face ID, GPS nền, APNs/Web Push, VoiceOver trên iPhone XS iOS 18.7.3).
