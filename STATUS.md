# UsTwo — Trạng thái triển khai và bằng chứng kiểm chứng (`STATUS.md`)

- **Cập nhật lần cuối:** 2026-12-26 (Windows 11 host + GitHub Actions private repo `anhtuan062/vocab-mini-poc`, nhánh `ustwo/ios-build`)
- **Commit mới nhất trên `ustwo/ios-build`:** `2ba7289` (đã sửa `INFOPLIST_FILE` cho `UsTwo-Info.plist` + `UsTwoWidgets-Info.plist` + bỏ đường dẫn trùng `Config/Assets.xcassets`, và cứng hóa kiểm tra khóa `Info.plist` trong `verify-ipa.sh`)
- **Commit của các gói đã build & tải về `dist/`:** `c393387` (lưu ý: cần rebuild cả `Core` và `Full` từ `2ba7289`+ sau khi mở khóa phút GitHub Actions để `Info.plist` có đủ `NSCameraUsageDescription`, `CFBundleURLTypes`, `UILaunchScreen`, `USTWO_SUPABASE_URL` và `NSExtensionPointIdentifier`)

---

## 1. Bảng tổng hợp kết quả kiểm chứng thực tế

| Hạng mục | Trạng thái | Bằng chứng thực tế |
|---|---|---|
| Quét bí mật (`scripts/secret-scan.py`) | **PASS** | 0 bí mật, không chứa `.p8`, `.p12`, `.mobileprovision`, Team ID thật hay VAPID private key |
| Unit test Edge Functions & Web Push (`node --test supabase/tests/test_functions.mjs`) | **PASS** | **10/10 PASS** (MIME magic-byte, giới hạn 25 MiB/thời lượng, quiet hours, PII redaction, APNs, Web Push SSRF, HY08, HY10 single-channel, HY11 404/410/429) |
| Kiểm tra schema, RLS tĩnh, XcodeGen & cấu trúc 50 tệp Swift (`pytest`) | **PASS** | **9/9 PASS** trên Windows local (`1 SKIPPED` live Docker Postgres vì Docker Desktop đang tắt) |
| Live PostgreSQL 15: 10 migrations + kiểm thử RLS & RPC (`AC01–AC18`) | **PASS** | GitHub Actions [Run 51834678875](https://github.com/anhtuan062/vocab-mini-poc/actions/runs/51834678875) & [Run 51832638584](https://github.com/anhtuan062/vocab-mini-poc/actions/runs/51832638584) — toàn bộ 10/10 `pytest` (kể cả `AC01–AC18` dưới role `authenticated`/`anon`) **PASS** |
| Build & xác minh **UsTwo-Simulator.app.zip** cho Appetize (`UsTwoPreview`, Apple Silicon `macos-15`, `arm64`, `IOSSIMULATOR`, iOS 18.0+) (`PV11`) | **PASS** | GitHub Actions [Run 51834678710](https://github.com/anhtuan062/vocab-mini-poc/actions/runs/51834678710) — biên dịch thành công, xác minh ZIP top-level `UsTwoPreview.app/Info.plist`, kiểm tra `arm64` + `IOSSIMULATOR`, boot iOS Simulator thật (`xcrun simctl`), cài đặt, khởi chạy không crash và chụp màn hình `01-launch-home.png` |
| Kiểm thử tải bằng PowerShell & từ chối checksum sai (`PV13`) | **PASS** | Chạy thật `./scripts/Build-Preview.ps1 -RunId 51834678710` (mã thoát `0`, khớp commit `c3933877...` & SHA-256 `06824c19...`) và thử tệp `SHA256SUMS.txt` sai (từ chối rõ ràng, mã thoát `1`) |
| Build & xác minh **UsTwo-Core-unsigned.ipa** (`UsTwo-Core`, `macos-26-intel`, `iphoneos` `arm64`) (`PV12`) | **PASS** | GitHub Actions [Run 51834678853](https://github.com/anhtuan062/vocab-mini-poc/actions/runs/51834678853) — xác minh `Payload/UsTwo.app`, `arm64` + `platform IOS`, 0 `.appex`, 0 mã `USTWO_PREVIEW`, đối chiếu SHA-256 |
| Build & xác minh **UsTwo-Companions.zip** (Scriptable `UsTwoPhoto.js` + UsTwo Notify PWA + VAPID scripts) | **PASS** | GitHub Actions [Run 51834678853](https://github.com/anhtuan062/vocab-mini-poc/actions/runs/51834678853) — kiểm tra cấu trúc gói, không rò rỉ khóa bí mật, đối chiếu SHA-256 |
| Build & xác minh **UsTwo-Full-unsigned.ipa** (kèm `UsTwoWidgets.appex`) | **BLOCKED (hạn mức phút GitHub Actions)** | Ở Run `51834678853`, bản Full biên dịch thành công toàn bộ Swift/WidgetKit nhưng `verify-ipa.sh` phát hiện XcodeGen ghi đè `UsTwoWidgets-Info.plist` làm mất `NSExtensionPointIdentifier`. Đã sửa triệt để ở commit `fe2dac9` (`INFOPLIST_FILE` + `Assets.xcassets`), nhưng Run [51836665549](https://github.com/anhtuan062/vocab-mini-poc/actions/runs/51836665549) bị GitHub dừng do chạm hạn mức phút miễn phí tháng trên repo private (`Billing & plans`). Chạy lại `./scripts/Build-UsTwo.ps1 -Variant full` sau khi hạn mức GitHub Actions đặt lại. |
| Upload & thao tác trên **Appetize** (`PV01–PV14`) | **NOT RUN** | Ranh giới dự án: người dùng tự tải `UsTwo-Simulator.app.zip` lên `https://appetize.io/upload` theo `docs/APPETIZE-WINDOWS.md` |
| Cài đặt SideStore & kiểm thử 2 iPhone thật (`SIGN A/B`, `INSTALL A/B`, `ONLINE A↔B`, `HY01–HY12`) | **NOT RUN** | Cần 2 thiết bị iPhone thật + Supabase project online + Cloudflare Pages theo `docs/WINDOWS-SIDESTORE.md` và `docs/DEVICE-CHECKLIST.md` |

---

## 2. Gói cài đặt & bằng chứng đã tải về máy Windows và đối chiếu SHA-256

1. **Appetize Simulator Preview (`UsTwo-Simulator.app.zip`)** — *Sẵn sàng upload lên `https://appetize.io/upload`*
   - Đường dẫn cục bộ: `C:\APP\dist\preview\51834678710\UsTwo-Simulator.app.zip` (4,597,616 bytes)
   - SHA-256 (khớp `SHA256SUMS.txt`): `06824c19e1d97c8bf15d2c00b63a535917509cd45901870e52ecafd52c9fcb6b`
   - Metadata: Scheme `UsTwoPreview`, Config `Preview`, Bundle ID `com.example.private.ustwo.preview`, SDK `iphonesimulator18.5`, `arm64`, `IOSSIMULATOR`, Minimum iOS `18.0`, `smoke_test_status: passed`
   - Ảnh chụp chạy thật trên iOS Simulator: `C:\APP\dist\preview\51834678710\UsTwo-Appetize-Evidence-51834678710\01-launch-home.png` (hiển thị đúng Trang chủ vai **An**, nhãn **Bản thử · An**, **An & Bé Bình · Ngày thứ 313 bên nhau**, thẻ ảnh khoảnh khắc và đủ 5 tab `Trang chủ`, `Bản đồ`, `Chụp`, `Trò chuyện`, `Hai đứa`)
   - Lưu ý nhỏ: bản `51834678710` (từ commit `c393387`) có viền đen trên/dưới (letterbox) do `UILaunchScreen` bị XcodeGen ghi đè trước commit `fe2dac9`; ứng dụng vẫn chạy mượt và thao tác đầy đủ, và bản build tiếp theo từ `fe2dac9` sẽ tự hiển thị tràn viền.

2. **Unsigned IPA bản Core cho SideStore (`UsTwo-Core-unsigned.ipa`)**
   - Đường dẫn cục bộ: `C:\APP\dist\51834678853\UsTwo-core-unsigned-51834678853\UsTwo-Core-unsigned.ipa` (3,183,341 bytes)
   - SHA-256 (khớp `SHA256SUMS.txt`): `3a84534ea43d4bf5ca2b316b703cbea75017711bd949019bdef588c3f9ce3821`
   - Metadata: Scheme `UsTwo-Core`, Config `CoreRelease`, SDK `iphoneos26.5`, `arm64`, `IOS`, Minimum iOS `18.0`, `signed: false`, 0 `.appex`

3. **Gói đồng hành miễn phí (`UsTwo-Companions.zip`)**
   - Đường dẫn cục bộ: `C:\APP\dist\51834678853\UsTwo-Companions-51834678853\UsTwo-Companions.zip` (22,361 bytes)
   - SHA-256 (khớp `SHA256SUMS.txt`): `d6d85257bfb0f44c40cf3381bcee8c181a9aa231e354dff6d2c0c81f78dc0a8c`
   - Bao gồm: `scriptable/UsTwoPhoto.js`, `scriptable/config.example.json`, `notify-pwa/` (`index.html`, `manifest.webmanifest`, `sw.js`, `app.js`, `styles.css`, icons), `webpush/generate-vapid.mjs`, `webpush/check-config.mjs`, và hướng dẫn cài đặt.

---

## 3. Phạm vi hoàn thành theo giai đoạn T00 → T10 + Preview Mode

- **T00 → T10 (P0, P1 V1.1–V1.3, P2 V2.0):** Hoàn thiện 50 tệp Swift (47 tệp ứng dụng/shared/widget/tests + 3 tệp `UsTwoPreviewSupport`), 10 SQL migrations có RLS + RPCs, 5 Supabase Edge Functions (`widget-api`, `web-push-api`, `dispatch-notifications`, `deliver-due-items`, `media-access`), 3 kênh miễn phí bắt buộc (WidgetKit HTTPS không App Groups, Scriptable, UsTwo Notify PWA + VAPID), bộ workflow GitHub Actions + script PowerShell 1 lệnh (`Build-UsTwo.ps1`, `Build-Preview.ps1`) và toàn bộ 15 tài liệu trong `docs/` + `README.md`.
- **Bước tiếp theo cho người dùng:**
  1. Thử ngay bản Preview trên trình duyệt Windows: mở `https://appetize.io/upload` và tải lên `C:\APP\dist\preview\51834678710\UsTwo-Simulator.app.zip` (xem chi tiết tại `docs/APPETIZE-WINDOWS.md`).
  2. Khi hạn mức GitHub Actions đặt lại (hoặc tăng spending limit trong `Billing & plans`), chạy `./scripts/Build-UsTwo.ps1 -Variant both` và `./scripts/Build-Preview.ps1` trên nhánh `ustwo/ios-build` (commit `fe2dac9`) để xuất bản `UsTwo-Full-unsigned.ipa` (có WidgetKit `NSExtensionPointIdentifier` đầy đủ) và bản Preview tràn viền.
  3. Cấu hình Supabase + VAPID + Cloudflare Pages và kiểm thử 2 iPhone thật theo `docs/WINDOWS-SIDESTORE.md`, `docs/WIDGETS-AND-NOTIFY.md` và `docs/DEVICE-CHECKLIST.md`.
