# UsTwo • Ứng dụng iOS riêng tư cho một cặp đôi

**UsTwo** là ứng dụng iOS native tiếng Việt thiết kế riêng cho đúng hai người (cài riêng trên hai iPhone), không có danh sách bạn bè, nhóm chat, quảng cáo, thanh toán hay AI bắt buộc.

## Lộ trình nhanh nhất từ clone sạch đến gửi bức ảnh đầu tiên

### Bước 1 — Kiểm tra cục bộ trên Windows 11 (không cần Mac)
Chạy bộ kiểm tra bí mật, hợp đồng SQL/RLS, cấu hình XcodeGen/plist và kiểm thử logic Edge Functions:

```powershell
.\scripts\verify-all.ps1
```

### Bước 2 — Dựng backend Supabase local (Windows + Docker Desktop / WSL2)
1. Bật **Docker Desktop**.
2. Sao chép mẫu biến môi trường (không commit file `.env`):
   ```powershell
   Copy-Item supabase\.env.example supabase\.env
   ```
3. Khởi chạy Supabase local và áp dụng toàn bộ 9 migration từ sạch:
   ```powershell
   npx supabase start
   npx supabase db reset
   ```
4. Tạo đúng 2 tài khoản A & B và 1 cặp đôi ở trạng thái chờ xác nhận (đăng ký công khai bị tắt):
   ```powershell
   # Điền SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, email và mật khẩu A/B rồi chạy:
   node scripts/provision-couple.mjs
   ```
5. Chạy bộ kiểm thử RLS & RPC trực tiếp trên PostgreSQL thật (AC01–AC18):
   ```powershell
   $env:USTWO_TEST_PG_DSN = "postgresql://postgres:postgres@127.0.0.1:54322/postgres"
   python -m pytest -v supabase/tests/test_backend_suite.py
   ```

### Bước 3 — Build IPA không cần máy Mac (Windows 11 → GitHub Actions → SideStore)
Chạy một lệnh duy nhất từ Windows 11 để GitHub Actions (runner macOS + Linux) tự động build `UsTwo-Full-unsigned.ipa` (có WidgetKit qua HTTPS, không cần App Groups/APNs), `UsTwo-Core-unsigned.ipa` và gói `UsTwo-Companions.zip` (`scriptable/UsTwoPhoto.js` + PWA `web/notify/`), tải về `dist\<run-id>\` và kiểm tra SHA-256:

```powershell
./scripts/Build-UsTwo.ps1 -Variant both
```

Sau đó cài từng máy A và B bằng **SideStore** (Apple Account miễn phí, không cần Mac), rồi bật **WidgetKit / Scriptable** và **UsTwo Notify (Web Push)** theo:
- [docs/WINDOWS-SIDESTORE.md](docs/WINDOWS-SIDESTORE.md) — Toàn bộ quy trình Windows 11 → GitHub Actions → SideStore trên hai iPhone.
- [docs/WIDGETS-AND-NOTIFY.md](docs/WIDGETS-AND-NOTIFY.md) — Cài đặt WidgetKit, Scriptable dự phòng và UsTwo Notify Web Push miễn phí.
- [docs/AUTH-ONBOARDING.md](docs/AUTH-ONBOARDING.md) — Auth, lời mời riêng, ghép đôi, đổi iPhone chính và callback khôi phục mật khẩu.

**Luồng thử đầu tiên:** A đăng nhập → xác nhận ghép đôi → B đăng nhập → xác nhận ghép đôi → A vào tab **Chụp** chụp ảnh và chọn **Gửi khoảnh khắc** → B nhận thông báo **UsTwo Notify**, thấy ảnh trên WidgetKit/Scriptable hoặc **Trang chủ**, chạm ảnh để trả lời → A nhận đúng phản hồi trong **Trò chuyện**.

## Tài liệu chi tiết
- [docs/SETUP.md](docs/SETUP.md) — Thiết lập Supabase local/riêng tư, provisioning 2 tài khoản, Edge Functions và lịch chạy.
- [docs/IOS-INSTALL.md](docs/IOS-INSTALL.md) — Cài Core vs Full, Personal Team, SideStore, Ad Hoc, ký lại và thay iPhone.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — Kiến trúc iOS + Supabase, vòng đời GPS, giới hạn nền và chi phí.
- [docs/DATA.md](docs/DATA.md) — Mô hình dữ liệu (ERD), ràng buộc DB, index, chính sách lưu/xóa.
- [docs/API.md](docs/API.md) — Hợp đồng RPC & Edge Functions, idempotency và xử lý lỗi.
- [docs/PRIVACY.md](docs/PRIVACY.md) — Quyền riêng tư, RLS, media riêng tư, giới hạn bảo mật thực tế.
- [docs/DECISIONS.md](docs/DECISIONS.md) — Nhật ký quyết định kỹ thuật.
- [docs/TESTING.md](docs/TESTING.md) — Chiến lược kiểm thử, lệnh chạy và kết quả thực tế.
- [docs/DEVICE-CHECKLIST.md](docs/DEVICE-CHECKLIST.md) — Kịch bản kiểm tra thủ công trên 2 iPhone thật (iPhone XS iOS 18.7.3).
- [docs/TRACEABILITY.md](docs/TRACEABILITY.md) — Bảng đối chiếu đầy đủ P0/P1/P2 và AC01–AC20.
- [STATUS.md](STATUS.md) — Tiến độ từng mốc T00–T10, bằng chứng chạy thật và các phần chờ môi trường/thiết bị.
