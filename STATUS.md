# UsTwo — Trạng thái triển khai và bằng chứng kiểm chứng (`STATUS.md`)

- **Cập nhật lần cuối:** 2026-12-26 (Windows 11 host + GitHub Actions `anhtuan062/ustwo-ios-preview` zero-secret mirror, nhánh cục bộ `ustwo/ios-build`)
- **Trạng thái mã nguồn hiện tại:** Đã hoàn tất triển khai đầy đủ **UsTwo V6** (5 tab theo `UsTwo-V6/mockups/01–05`, toàn bộ `U01–U67`, `R01–R18`, 8 trò chơi, 5 icon màu nước riêng cho Tab 5, bộ ảnh đời thường Hà Nội cô lập cho Preview, migration `20261227000011_v6_seen_touch_and_avatars.sql`, sửa toàn bộ lỗi hợp đồng Mục 7). Xem hồ sơ đầy đủ tại `docs/ui-v6/FINAL.md`, `docs/ui-v6/VISUAL-QA.md`, `docs/ui-v6/PROGRESS.md`, `docs/ui-v6/FEATURE-PARITY.md` và `docs/ui-v6/UsTwo-V6-Tracking.csv`.

---

## 1. Bảng tổng hợp kết quả kiểm chứng thực tế (UsTwo V6)

| Hạng mục | Trạng thái | Bằng chứng thực tế |
|---|---|---|
| Quét bí mật (`scripts/secret-scan.py`) | **PASS** | 0 bí mật, không chứa `.p8`, `.p12`, `.mobileprovision`, Team ID thật hay VAPID private key |
| Unit test Edge Functions & Web Push (`node --test supabase/tests/test_functions.mjs`) | **PASS** | **10/10 PASS** |
| Kiểm tra schema, RLS tĩnh (gồm migration V6 `000011`), XcodeGen, cô lập `PreviewAssets.xcassets`, không còn `quickTouchRow` trên Home (`pytest`) | **PASS** | **9/9 PASS** (`1 SKIPPED` live Docker Postgres vì Docker Desktop đang tắt) |
| Biên dịch `macos-15` (Xcode 16.4, `iphonesimulator18.5`), smoke test, **10/10 `UsTwoTests`** & **4/4 `UsTwoJourneyUITests` (16 ảnh thật V6)** | **PASS** | [Run #51929812010](https://github.com/anhtuan062/ustwo-ios-preview/actions/runs/51929812010) (commit `48192b0` / snapshot `9ac4e44`): 0 lỗi, 10/10 Unit Tests PASS, 4/4 XCUITests PASS (`V6-01/02/03`, `M01–M12`, `R05`, Dark Mode, Dynamic Type). Ảnh thật tại `dist/preview-v6/51929812010/evidence/screenshots/`. |
| Gói **`UsTwo-Simulator.app.zip` bản V6** (chạy thử trên Appetize Windows) | **PASS** | `dist/preview-v6/51929812010/appetize/UsTwo-Simulator.app.zip` (9.09 MB; SHA-256 khớp: `b8ae30b999771d3361cd6324ff06d217ed95902028383168055bcea7f22230ca`) |
| Gói **`UsTwo-Core-unsigned.ipa`, `UsTwo-Full-unsigned.ipa` & `UsTwo-Companions.zip` bản V6** | **PASS** | [Run #51929815230](https://github.com/anhtuan062/ustwo-ios-preview/actions/runs/51929815230): cả 3 job PASS, đã tải về `dist/v6-ipa/51929815230/` và khớp SHA-256 100% (`Core` 5.00 MB, `Full` 5.13 MB, `Companions` 23 KB; không rò rỉ tài nguyên Preview). |
| Live PostgreSQL 15 cho migration mới `000011` (`moment_views`, `touch_presence`) | **BLOCKED (Docker cục bộ tắt)** | 10 migration nền đã PASS trên live PG ở [Run #51834678875](https://github.com/anhtuan062/vocab-mini-poc/actions/runs/51834678875); migration `000011` đã qua kiểm tra tĩnh RLS & `SECURITY DEFINER`, cần chạy `pytest` với Docker Postgres đang bật hoặc `supabase db push`. |
| Upload & thao tác thủ công trên **Appetize** (`PV01–PV14`) cho bản V6 | **NOT RUN** | Gói `UsTwo-Simulator.app.zip` bản V6 đã sẵn sàng để tải lên Appetize. |
| Cài đặt SideStore & kiểm thử 2 iPhone thật (`iPhone XS iOS 18.7.3`, Face ID, GPS thật, APNs/Web Push, VoiceOver) | **NOT RUN** | Cần 2 thiết bị iPhone thật + Supabase project online + Cloudflare Pages theo `docs/WINDOWS-SIDESTORE.md` và `docs/DEVICE-CHECKLIST.md`. |

---

## 2. Gói bản V6 mới nhất đã tải về và xác thực SHA-256 trên Windows

1. **Appetize Simulator Preview V6:**
   - `C:\APP\dist\preview-v6\51929812010\appetize\UsTwo-Simulator.app.zip`
   - SHA-256: `b8ae30b999771d3361cd6324ff06d217ed95902028383168055bcea7f22230ca`
2. **Core Unsigned IPA V6 (SideStore Apple ID miễn phí):**
   - `C:\APP\dist\v6-ipa\51929815230\UsTwo-core-unsigned-51929815230\UsTwo-Core-unsigned.ipa`
   - SHA-256: `dc55a167bd334019819a461b41bc3d9cfb2bda8f410a9aaa4ee7c8d28ce2acf3`
3. **Full Unsigned IPA V6 (kèm WidgetKit):**
   - `C:\APP\dist\v6-ipa\51929815230\UsTwo-full-unsigned-51929815230\UsTwo-Full-unsigned.ipa`
   - SHA-256: `b17af484446436490abe138d0421350bba1f7e15d199abc4ea90f529bb61e1c1`
4. **Companions V6 (Scriptable + UsTwo Notify PWA):**
   - `C:\APP\dist\v6-ipa\51929815230\UsTwo-Companions-51929815230\UsTwo-Companions.zip`
   - SHA-256: `e597b659c68b7d421eabbaaba983d4f4dbbaf62a09c5bf9e115b73b6ea53e1d7`
5. **16 ảnh chụp iOS Simulator thật V6:**
   - `C:\APP\dist\preview-v6\51929812010\evidence\screenshots\`
