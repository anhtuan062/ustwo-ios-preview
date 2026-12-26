# Hướng dẫn thiết lập Backend UsTwo (SETUP.md)

## 1. Yêu cầu môi trường (Windows 11 / WSL2 / macOS)
- **Windows 11:** Node.js 22+, Python 3.10+, Docker Desktop (WSL2 backend).
- **Supabase CLI:** chạy qua `npx supabase` hoặc cài cục bộ.
- **Không bật tự đăng ký công khai:** `supabase/config.toml` đã khóa `enable_signup = false` và `enable_anonymous_sign_ins = false`.

## 2. Chạy Backend Local để phát triển & kiểm thử
```powershell
Copy-Item supabase\.env.example supabase\.env
npx supabase start
npx supabase db reset
```
Lệnh `db reset` chạy tuần tự 9 migration trong `supabase/migrations/` trên cơ sở dữ liệu sạch và tạo bucket riêng tư `ustwo-media`.

## 3. Tạo đúng hai tài khoản A và B
Điền thông tin A/B (không dùng mật khẩu yếu hoặc mật khẩu thật khi test local) và chạy:
```powershell
$env:SUPABASE_URL = "http://127.0.0.1:54321"
$env:SUPABASE_SERVICE_ROLE_KEY = "<lấy từ output của npx supabase start>"
$env:USTWO_USER_A_EMAIL = "person-a@example.test"
$env:USTWO_USER_A_PASSWORD = "StrongTestPasswordA1!"
$env:USTWO_USER_B_EMAIL = "person-b@example.test"
$env:USTWO_USER_B_PASSWORD = "StrongTestPasswordB2!"
node scripts/provision-couple.mjs
```
Script gọi RPC `admin_provision_couple` (chỉ cấp quyền `service_role`) tạo 2 ghế cố định (`seat = 1`, `seat = 2`) ở trạng thái `pending`. Dữ liệu chung chỉ mở sau khi cả A và B tự xác nhận trong ứng dụng.

## 4. Triển khai Supabase riêng tư (chi phí thấp / Free Tier)
1. Tạo 1 project Supabase mới (khuyến nghị vùng Singapore gần Việt Nam).
2. Trong Dashboard → Authentication → Providers → Email: tắt **Allow new users to sign up**.
3. Đẩy migration: `npx supabase link --project-ref <REF>` → `npx supabase db push`.
4. Deploy 3 Edge Functions:
   ```bash
   npx supabase functions deploy dispatch-notifications
   npx supabase functions deploy deliver-due-items
   npx supabase functions deploy media-access
   ```
5. Đặt secrets phía server (KHÔNG đưa vào repo hay app iOS):
   ```bash
   npx supabase secrets set APNS_TEAM_ID=... APNS_KEY_ID=... APNS_BUNDLE_ID=... APNS_PRIVATE_KEY_P8_BASE64=... APNS_USE_SANDBOX=false
   ```
6. Cấu hình lịch chạy định kỳ (pg_cron / Supabase Cron):
   - Mỗi 1 phút gọi `deliver-due-items` (giao thư/tin hẹn giờ đến hạn và dọn media mồ côi > 30 phút).
   - Mỗi 1 phút (hoặc webhook trigger trên `notification_outbox`) gọi `dispatch-notifications`.

## 5. Ước tính dung lượng và chi phí
- Với 2 người dùng thật (~10–20 ảnh nén ~300 KB/ngày ≈ 150 MB/tháng), gói miễn phí của Supabase (500 MB DB, 1 GB Storage) đủ dùng trong nhiều tháng đầu trước khi cần dọn ảnh cũ hoặc nâng cấp gói nhỏ.
- Không sử dụng dịch vụ AI trả phí hay dịch vụ bản đồ tính phí (dùng MapKit gốc miễn phí trên iOS).
