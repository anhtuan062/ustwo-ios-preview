# UsTwo — Trạng thái triển khai (STATUS.md)

- **Mốc đang làm:** Đã cập nhật toàn bộ yêu cầu mới từ `UsTwo-Master-Prompt.md` (mục 5.5: WidgetKit không cần App Groups, Scriptable `UsTwoPhoto.js`, UsTwo Notify PWA + Web Push VAPID; mục 9: GitHub Actions `ios-ipa.yml`, `verify-ipa.sh`, `build-companions.sh`, `Build-UsTwo.ps1`, `WINDOWS-SIDESTORE.md`, `WIDGETS-AND-NOTIFY.md`) → chuẩn bị kích hoạt chạy thật GitHub Actions trên nhánh riêng `ustwo/ios-build` để biên dịch & xác minh IPA!
- **Cập nhật lần cuối:** 2026-12-26 (Windows 11 host)

## Những gì đã chạy thật và bằng chứng (Local Windows)
- `.\scripts\verify-all.ps1`:
  - `python scripts/secret-scan.py` → **PASS** (0 bí mật/khóa ký/Team ID thật).
  - `node --test supabase/tests/test_functions.mjs` → **10/10 PASS** (MIME magic-byte, media limits, quiet hours, PII redaction, APNs, Web Push SSRF/endpoint check, HY10 single-channel selector, HY11 404/410/429/5xx & log redaction, HY08 discreet payload & VAPID P-256 generator/config validator).
  - `python -m pytest -v supabase/tests/test_backend_suite.py` → **9 PASSED, 1 SKIPPED** (`test_live_postgresql_migrations_and_rls_ac01_to_ac18` chờ bật Docker Postgres).

## Trạng thái GitHub Actions & Artifact (Mục 9)
- Repo riêng tư: `anhtuan062/vocab-mini-poc` (`PRIVATE`, `gh` đã xác thực với quyền `repo`, `workflow`).
- Đang đẩy nhánh riêng `ustwo/ios-build` (không ghi đè `main`) + tag `ustwo-ios-v2.0.0-rc1` để chạy thực tế `.github/workflows/ios-ipa.yml` trên runner `macos-15` và `ubuntu-latest`.

## Phần chờ thiết bị thật hoặc cấu hình online
- Bật Docker Desktop để chạy live PostgreSQL AC01–AC18 (`USTWO_TEST_PG_DSN`).
- Điền `USTWO_SUPABASE_URL` / `USTWO_SUPABASE_PUBLISHABLE_KEY` thật, deploy Edge Functions & `web/notify/` lên HTTPS (Cloudflare Pages).
- Cài đặt & kiểm chứng thực tế trên 2 iPhone (iPhone XS iOS 18.7.3 và máy thứ 2) theo [docs/DEVICE-CHECKLIST.md](docs/DEVICE-CHECKLIST.md).
