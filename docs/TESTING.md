# Chiến lược & Bằng chứng Kiểm thử (TESTING.md)

## 1. Các tầng kiểm thử đã xây dựng
1. **Quét bí mật (`scripts/secret-scan.py`):** Chặn `.env`, `Secrets.xcconfig`, `.p8`, `.p12`, `.mobileprovision`, JWT service_role và Team ID thật.
2. **Kiểm thử Edge Functions & Logic (Node 22 `node --test supabase/tests/test_functions.mjs`):**
   - Kiểm tra MIME magic bytes (JPEG, PNG, HEIC, chặn HTML/script giả mạo ảnh).
   - Giới hạn dung lượng 25 MiB, thời lượng video (60s) và voice (180s).
   - Khung giờ yên tĩnh (trong ngày và qua đêm 23:00–07:00).
   - Lọc PII/tọa độ/Bearer token khỏi chuỗi lỗi trước khi ghi log.
   - Payload APNs kín đáo, backoff retry và vô hiệu hóa token 410/`BadDeviceToken`.
   - Validator cho script `provision-couple.mjs`.
3. **Kiểm thử Hợp đồng Backend, RLS, XcodeGen & Swift (`pytest -v supabase/tests/test_backend_suite.py`):**
   - Mọi bảng `public` đều bật `ENABLE ROW LEVEL SECURITY`; không tồn tại bảng lịch sử GPS.
   - Mọi hàm `SECURITY DEFINER` đều đặt `SET search_path = public, pg_temp` và `REVOKE ALL FROM PUBLIC, anon`.
   - `private_notes` chỉ có policy chủ sở hữu.
   - Tách biệt entitlements & target giữa `UsTwoCore` và `UsTwoFull`; đủ chuỗi quyền tiếng Việt trong `Info.plist`.
   - Kiểm tra cấu trúc toàn bộ mã nguồn Swift (`ios/UsTwo`, `ios/Shared`, `ios/UsTwoWidgets`): 5 tab đúng thứ tự, không chứa `TODO`/`FIXME` hay placeholder, dấu ngoặc cân bằng.
4. **Kiểm thử SQL/RLS trực tiếp trên PostgreSQL thật (`supabase/tests/pgtap/01_ac_rls_and_rpcs.sql`):**
   - Dùng role không phải superuser (`authenticated`, `anon`) với fixture A, B, người lạ C và phiên máy cũ.
   - Kiểm chứng trực tiếp AC01, AC02, AC03, AC05, AC07, AC08, AC09, AC10, AC12, AC13, AC14, AC17, AC18.
   - Chạy tự động qua `pytest` khi cung cấp `USTWO_TEST_PG_DSN` hoặc trên GitHub Actions `.github/workflows/backend-verify.yml`.
5. **iOS Unit & UI Tests (`ios/UsTwoTests/DomainAndPrivacyTests.swift`, `ios/UsTwoUITests/UsTwoJourneyUITests.swift`):**
   - Kiểm thử lịch/múi giờ/29-2 (AC16), cổng 2 lớp Widget (AC05/AC06), hết hạn/xóa snapshot và DeepLink + AppLock (AC08), thích ứng GPS/pin/làm mờ/đo khoảng cách an toàn (AC09-AC11), Dynamic Type & khởi động sạch (AC19).

## 2. Lệnh tái hiện
- Trên Windows 11:
  ```powershell
  .\scripts\verify-all.ps1
  ```
- Trên Windows + Docker Postgres chạy cục bộ:
  ```powershell
  $env:USTWO_TEST_PG_DSN = "postgresql://postgres:postgres@127.0.0.1:54322/postgres"
  .\scripts\verify-all.ps1
  ```
- Trên macOS + Xcode 16:
  ```bash
  bash scripts/build-ios.sh core sim
  bash scripts/build-ios.sh core test
  bash scripts/build-ios.sh full sim
  ```
