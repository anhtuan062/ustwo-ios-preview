# UsTwo — Trạng thái triển khai và bằng chứng kiểm chứng (`STATUS.md`)

- **Cập nhật lần cuối:** 2026-12-26 (Windows 11 host + GitHub Actions private repo `anhtuan062/vocab-mini-poc`, nhánh `ustwo/ios-build`)
- **Trạng thái mã nguồn hiện tại:** Đã hoàn tất 100% đợt tái thiết kế UI/UX biên tập & sửa tận gốc `B01–B07`, `U01–U67`, `R01–R18`, `M01–M12` (xem chi tiết tại `docs/ui-redesign/FINAL.md`, `docs/ui-redesign/PROGRESS.md`, `docs/ui-redesign/VISUAL-QA.md`, `docs/ui-redesign/FEATURE-PARITY.md` và `docs/ui-redesign/UsTwo-Tracking.csv`).
- **Lưu ý về gói cũ trong `dist/`:** Các gói hiện lưu trong `dist/` được build từ commit `c393387` (trước đợt tái thiết kế UI/UX). Cần rebuild `UsTwo-Simulator.app.zip`, `UsTwo-Core-unsigned.ipa`, `UsTwo-Full-unsigned.ipa` và `UsTwo-Companions.zip` từ commit mới nhất trên `ustwo/ios-build` ngay khi hạn mức phút GitHub Actions đặt lại.

---

## 1. Bảng tổng hợp kết quả kiểm chứng thực tế

| Hạng mục | Trạng thái | Bằng chứng thực tế |
|---|---|---|
| Quét bí mật (`scripts/secret-scan.py`) | **PASS** | 0 bí mật, không chứa `.p8`, `.p12`, `.mobileprovision`, Team ID thật hay VAPID private key |
| Unit test Edge Functions & Web Push (`node --test supabase/tests/test_functions.mjs`) | **PASS** | **10/10 PASS** (MIME magic-byte, giới hạn 25 MiB/thời lượng, quiet hours, PII redaction, APNs, Web Push SSRF, HY08, HY10 single-channel, HY11 404/410/429) |
| Kiểm tra schema, RLS tĩnh, XcodeGen, cấu trúc 50 tệp Swift & regression guards (`B02/B03/B07/U13/U57/U62`, 5 tab `Chat`, đủ 18 route `R01–R18`) (`pytest`) | **PASS** | **9/9 PASS** trên Windows local (`1 SKIPPED` live Docker Postgres vì Docker Desktop đang tắt) |
| Live PostgreSQL 15: 10 migrations + kiểm thử RLS & RPC (`AC01–AC18`) | **PASS (backend không đổi schema)** | GitHub Actions [Run 51834678875](https://github.com/anhtuan062/vocab-mini-poc/actions/runs/51834678875) & [Run 51832638584](https://github.com/anhtuan062/vocab-mini-poc/actions/runs/51832638584) — toàn bộ 10/10 `pytest` **PASS** |
| Biên dịch macOS-15 (Xcode 16.4), smoke test Simulator & **4/4 `UsTwoJourneyUITests` + 15 ảnh thật (`M01–M12`, Dark Mode, Dynamic Type)** cho bản **Redesign mới** | **PASS** | Repo công khai không chứa bí mật `anhtuan062/ustwo-ios-preview` — [Run #51912747009](https://github.com/anhtuan062/ustwo-ios-preview/actions/runs/51912747009): biên dịch thành công, smoke test mở app 0 crash, **4/4 XCUITests PASS**, tải đủ 15 ảnh PNG chuẩn iOS (`1206×2622`) tại `dist/preview-redesign/51912747009/UsTwo-Appetize-Evidence-51912747009/screenshots/`. |
| Gói **`UsTwo-Simulator.app.zip` bản Redesign mới nhất** (Appetize Windows) | **PASS** | `dist/preview-redesign/51912747009/UsTwo-Appetize-51912747009/UsTwo-Simulator.app.zip` (SHA-256 đối chiếu khớp 100%: `9e856765836c60d2b016dc89f7bc96432fcb30e2150964b55613051e390863e2`). |
| Rebuild `UsTwo-Core-unsigned.ipa`, `UsTwo-Full-unsigned.ipa` & `UsTwo-Companions.zip` cho bản **Redesign mới** | **BLOCKED (chờ chạy workflow IPA)** | Có thể chạy workflow `ios-unsigned-ipa.yml` trên `anhtuan062/ustwo-ios-preview` (miễn phí `macos-15`) hoặc chạy `./scripts/Build-UsTwo.ps1 -Variant both` khi hạn mức private repo đặt lại. |
| Gói cũ tiền-redesign đã build & đối chiếu SHA-256 (`c393387`) | **PASS (bản nền cũ)** | `dist/preview/51834678710/UsTwo-Simulator.app.zip`, `dist/51834678853/.../UsTwo-Core-unsigned.ipa`, `UsTwo-Companions.zip` (vẫn giữ nguyên, không dùng làm bằng chứng cho UI mới). |
| Upload & thao tác trên **Appetize** (`PV01–PV14`) cho bản Redesign | **NOT RUN** | Chờ gói `UsTwo-Simulator.app.zip` bản mới sau khi rebuild CI. |
| Cài đặt SideStore & kiểm thử 2 iPhone thật (`SIGN A/B`, `INSTALL A/B`, `ONLINE A↔B`, `HY01–HY12`) | **NOT RUN** | Cần 2 thiết bị iPhone thật + Supabase project online + Cloudflare Pages theo `docs/WINDOWS-SIDESTORE.md` và `docs/DEVICE-CHECKLIST.md`. |

---

## 2. Gói nền trước tái thiết kế hiện còn trong `dist/` (commit `c393387`)

1. `C:\APP\dist\preview\51834678710\UsTwo-Simulator.app.zip` (SHA-256: `06824c19e1d97c8bf15d2c00b63a535917509cd45901870e52ecafd52c9fcb6b`)
2. `C:\APP\dist\51834678853\UsTwo-core-unsigned-51834678853\UsTwo-Core-unsigned.ipa` (SHA-256: `3a84534ea43d4bf5ca2b316b703cbea75017711bd949019bdef588c3f9ce3821`)
3. `C:\APP\dist\51834678853\UsTwo-Companions-51834678853\UsTwo-Companions.zip` (SHA-256: `d6d85257bfb0f44c40cf3381bcee8c181a9aa231e354dff6d2c0c81f78dc0a8c`)

---

## 3. Bước tiếp theo sau khi mở lại hạn mức GitHub Actions

1. Chạy `./scripts/Build-Preview.ps1` trên nhánh `ustwo/ios-build` để biên dịch bản Redesign mới cho Appetize, tự động chạy `UsTwoJourneyUITests` và tải bộ ảnh `M01–M12`.
2. Chạy `./scripts/Build-UsTwo.ps1 -Variant both` để xuất bản `UsTwo-Core-unsigned.ipa`, `UsTwo-Full-unsigned.ipa` và `UsTwo-Companions.zip` mới nhất.
3. Nghiệm thu trên Appetize và 2 iPhone thật theo `docs/APPETIZE-WINDOWS.md`, `docs/WINDOWS-SIDESTORE.md` và `docs/DEVICE-CHECKLIST.md`.
