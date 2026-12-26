# Hướng dẫn Windows 11 → GitHub Actions → IPA → SideStore (WINDOWS-SIDESTORE.md)

Tài liệu dành cho người chỉ dùng **Windows 11** (không cần máy Mac, không cần mua gói Apple Developer trả phí) để tạo file `.ipa`, tải về máy tính và cài đặt riêng lên **hai iPhone** (bao gồm iPhone XS chạy iOS 18.7.3).

## 1. Tạo và tải IPA từ Windows bằng một lệnh
Đảm bảo đã cài GitHub CLI (`gh`) và đăng nhập tài khoản có quyền chạy Actions trên repo riêng (`gh auth login --web`). Không lưu PAT vào repository.

```powershell
./scripts/Build-UsTwo.ps1 -Variant both
```

Script tự động:
1. Kích hoạt workflow `.github/workflows/ios-ipa.yml` với `request_id` duy nhất.
2. Theo dõi đúng run theo `request_id` (không lấy nhầm run khác khi có 2 build gần nhau).
3. Tải đủ 3 artifact về `dist\<run-id>\`:
   - `UsTwo-Full-unsigned.ipa` (có nhúng WidgetKit chạy qua HTTPS, **không** yêu cầu App Groups hay APNs trả phí).
   - `UsTwo-Core-unsigned.ipa` (không nhúng extension, cài ổn định nhất nếu SideStore bỏ extension — dùng kèm Scriptable).
   - `UsTwo-Companions.zip` (gồm `scriptable/UsTwoPhoto.js`, site tĩnh `notify-pwa/` và hướng dẫn).
4. Đối chiếu `Get-FileHash -Algorithm SHA256` của từng file với `SHA256SUMS.txt`.

> **Cách tải qua trình duyệt (nếu không dùng CLI):** Vào GitHub → tab **Actions** → chọn **UsTwo iOS Unsigned IPA & Companions** → **Run workflow** → chọn `both` → tải các artifact ở cuối run → giải nén lớp `.zip` bên ngoài để lấy đúng tệp `.ipa` (không đổi đuôi file). Chủ repo có thể tải 1 lần rồi gửi riêng file `.ipa` cho người thứ hai (người kia không cần quyền truy cập GitHub hay Apple Account của bạn).

## 2. Chuẩn bị SideStore trên từng iPhone (thực hiện độc lập cho máy A và máy B)
Có thể dùng chung một PC Windows, cắm cáp lần lượt từng iPhone. Mỗi người dùng **Apple Account miễn phí của riêng mình** — không trao đổi mật khẩu, OTP hoặc file pairing.

1. **Kiểm tra điều kiện máy:** iOS 18.0+, đã đặt mật mã màn hình, còn trống dung lượng, kết nối Wi-Fi, và còn slot trong giới hạn tài khoản miễn phí (**tối đa 3 app cài cùng lúc kể cả SideStore**, và **10 App ID mỗi 7 ngày**; bản Full có WidgetKit dùng 2 App ID).
2. **Cài SideStore lần đầu (bỏ qua nếu máy đã có SideStore):**
   - Trên Windows: cài iTunes bản từ website Apple (không phải Microsoft Store) và công cụ **iloader** theo tài liệu chính thức của SideStore (`docs.sidestore.io`).
   - Trên iPhone: cài **LocalDevVPN** từ App Store.
   - Cắm cáp USB, bấm **Tin cậy máy tính này**, cài SideStore Stable bằng iloader cho đúng máy.
3. **Bật chế độ nhà phát triển trên iOS 18:**
   - Vào **Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị** → Tin cậy Apple Account của bạn.
   - Vào **Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển (Developer Mode)** → Bật và khởi động lại iPhone.
   - Bật Wi-Fi, bật **LocalDevVPN**, mở **SideStore**, đăng nhập đúng Apple Account vừa dùng và bấm **Refresh** SideStore trong mục **My Apps**.

## 3. Cài UsTwo vào iPhone A và B
1. Chép `UsTwo-Full-unsigned.ipa` vào ứng dụng **Tệp (Files)** trên iPhone (qua iCloud Drive, cáp USB hoặc AirDrop/gửi nội bộ). *Chọn tệp `.ipa`, KHÔNG chọn tệp `.zip` tải từ GitHub.*
2. Mở **SideStore → My Apps → dấu `+`** → chọn `UsTwo-Full-unsigned.ipa`.
3. Khi SideStore hỏi về app extension:
   - Chọn **Giữ extension (Keep App Extensions)** để thử WidgetKit.
   - Nếu gặp lỗi hết App ID hoặc SideStore không ký được extension, chuyển sang cài `UsTwo-Core-unsigned.ipa` và dùng Widget dự phòng bằng **Scriptable** (xem [docs/WIDGETS-AND-NOTIFY.md](WIDGETS-AND-NOTIFY.md)).
4. Mở UsTwo, đăng nhập tài khoản A trên máy A và B trên máy B → xác nhận ghép đôi → thử gửi ảnh hai chiều trên Wi-Fi và 4G/5G.
5. Thiết lập **UsTwo Notify** (Web Push) trên cả hai máy theo [docs/WIDGETS-AND-NOTIFY.md](WIDGETS-AND-NOTIFY.md) để nhận thông báo khi đóng ứng dụng.

## 4. Gia hạn 7 ngày, cập nhật phiên bản và xử lý lỗi
- **Gia hạn 7 ngày (Apple Account miễn phí):** Chữ ký có hiệu lực 7 ngày (độc lập với thời hạn lưu 7 ngày của artifact GitHub — không cần build lại để gia hạn). Mở Wi-Fi + LocalDevVPN → vào **SideStore → My Apps** → bấm **Refresh All** ít nhất 1 lần mỗi 5–6 ngày. Không cam kết tự gia hạn nền luôn thành công.
- **Cập nhật phiên bản mới:** Tải `.ipa` mới có cùng variant (`Full` hoặc `Core`), cài đè qua SideStore bằng cùng Apple Account để giữ nguyên Bundle ID, phiên đăng nhập và dữ liệu cục bộ. Không xóa bản cũ trước khi chắc chắn dữ liệu đã đồng bộ.
- **Lỗi thường gặp:**
  - *Hết hạn 7 ngày / App văng ngay khi mở:* Bật LocalDevVPN + Wi-Fi → Refresh trong SideStore; nếu đã quá hạn hẳn, cài đè lại file `.ipa` cũ hoặc mới.
  - *Pairing file hỏng:* Tạo lại pairing file theo hướng dẫn SideStore trên Windows cho riêng máy bị lỗi.
  - *Vượt quá 10 App ID:* Chờ đủ chu kỳ 7 ngày của Apple hoặc chuyển từ `Full` (2 App ID) sang `Core` (1 App ID) + Scriptable.
  - *Báo "Chưa cấu hình kết nối UsTwo":* File IPA chưa được build kèm `USTWO_SUPABASE_URL` / `USTWO_SUPABASE_PUBLISHABLE_KEY` thật (cần cập nhật biến cấu hình trước khi build bản dùng online).
