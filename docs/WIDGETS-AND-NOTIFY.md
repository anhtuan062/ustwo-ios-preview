# Hướng dẫn WidgetKit, Scriptable và UsTwo Notify Web Push (WIDGETS-AND-NOTIFY.md)

Tài liệu gồm **2 phần**: Phần A cho người triển khai hệ thống (chạy một lần), và Phần B cho người dùng trên từng iPhone A và B.

---

## Phần A • Dành cho người triển khai (miễn phí, không cần Apple Developer)

> **Phân biệt URL mẫu và URL thật:** Mọi URL dạng `https://YOUR-PROJECT.supabase.co` hoặc `https://your-ustwo-notify.pages.dev` dưới đây là **URL mẫu**. Không deploy hay sử dụng URL preview thay đổi theo từng commit.

### A1. Sinh cặp khóa VAPID một lần
Chạy trên Windows/Linux bằng Node 22 (không cần cài gói ngoài, không commit khóa riêng lên Git):
```powershell
node scripts/webpush/generate-vapid.mjs
```
Lưu kết quả vào **Supabase Edge Function Secrets** (tuyệt đối không đưa `VAPID_PRIVATE_KEY` vào app iOS, Scriptable hay gói web tĩnh):
```bash
npx supabase secrets set \
  VAPID_SUBJECT="mailto:your-admin@example.com" \
  VAPID_PUBLIC_KEY="<khóa công khai vừa sinh>" \
  VAPID_PRIVATE_KEY="<khóa riêng vừa sinh>" \
  NOTIFY_ORIGIN="https://<ten-mien-on-dinh>.pages.dev"
```
Kiểm tra cấu hình trước khi deploy:
```powershell
node scripts/webpush/check-config.mjs
```

### A2. Deploy Migration & 5 Edge Functions lên Supabase
```bash
npx supabase db push
npx supabase functions deploy widget-api
npx supabase functions deploy web-push-api
npx supabase functions deploy dispatch-notifications
npx supabase functions deploy deliver-due-items
npx supabase functions deploy media-access
```

### A3. Triển khai gói tĩnh UsTwo Notify lên HTTPS miễn phí (ví dụ Cloudflare Pages)
Gói web tĩnh nằm tại `web/notify/` (và được đóng gói sẵn trong artifact `UsTwo-Companions.zip` ở thư mục `notify-pwa/`).
1. Tạo project **Cloudflare Pages** (Direct Upload hoặc kết nối nhánh riêng tư), trỏ thư mục xuất ra là `web/notify` → nhận tên miền HTTPS cố định `https://<du-an>.pages.dev`.
2. Đảm bảo `NOTIFY_ORIGIN` trong Supabase Secrets trùng khớp chính xác với tên miền này.
3. **Đổi khóa VAPID (khi cần thu hồi khóa cũ):** Sinh cặp khóa mới bằng `generate-vapid.mjs`, cập nhật Supabase Secrets, vô hiệu hóa các dòng cũ trong `web_push_subscriptions` và hướng dẫn A/B mở UsTwo Notify bấm **Bật thông báo** lại.

---

## Phần B • Dành cho từng người dùng (iPhone A và iPhone B)

Mỗi người chỉ cần chọn **1 loại widget** (WidgetKit nếu cài bản Full giữ extension, hoặc Scriptable nếu dùng bản Core/dự phòng) và bật **UsTwo Notify** một lần trên máy mình. A có thể dùng WidgetKit trong khi B dùng Scriptable bình thường.

### B1. Bật Widget ảnh bằng WidgetKit (trên bản Full)
1. Nhấn giữ màn hình chính iPhone → dấu `+` → tìm **UsTwo** → thêm **Khoảnh khắc UsTwo** (cỡ nhỏ hoặc vừa).
2. Bấm **Lấy mã kết nối** ngay trên widget để nhận mã 6 ký tự (hết hạn sau 5 phút).
3. Mở **UsTwo → Hai đứa → Widget & Thông báo** → chọn **WidgetKit** → nhập mã 6 ký tự → bấm **Duyệt liên kết này**.
4. Quay lại màn hình chính và bấm **Đã duyệt • Tải ảnh** trên widget. Chạm vào ảnh sẽ mở thẳng khoảnh khắc đó trong UsTwo kèm nút trả lời.

### B2. Bật Widget ảnh dự phòng bằng Scriptable (Core hoặc Full)
1. Tải ứng dụng **Scriptable** (miễn phí) từ App Store.
2. Nhập tệp `scriptable/UsTwoPhoto.js` (từ `UsTwo-Companions.zip`) vào Scriptable. *Không cần sửa code JavaScript.*
3. Bấm chạy `UsTwoPhoto` trong app Scriptable → chọn **1. Kết nối / Nhập URL máy chủ** → dán URL Supabase HTTPS của hai bạn → nhận mã ghép 6 ký tự.
4. Mở **UsTwo → Hai đứa → Widget & Thông báo** → chọn **Scriptable dự phòng** → nhập mã và duyệt.
5. Quay lại Scriptable chạy **2. Thử tải ảnh mới nhất** để xác nhận.
6. Ra màn hình chính iPhone → thêm widget **Scriptable** (nhỏ hoặc vừa) → giữ widget → **Sửa tiện ích** → chọn Script `UsTwoPhoto` và chọn **When Interacting: Run Script** hoặc mở link `ustwo://`.
7. *Lưu ý quyền riêng tư:* Scriptable là ứng dụng bên thứ ba và chỉ được cấp quyền đọc ảnh widget (lưu trong Keychain cục bộ, không ghi token ra iCloud Drive); không đọc được tin nhắn chat hay ghi chú riêng.

### B3. Bật thông báo UsTwo Notify (Web Push — không cần gói Apple trả phí)
1. Mở URL HTTPS cố định của **UsTwo Notify** bằng **Safari** trên iPhone.
2. Chạm **Chia sẻ** → **Thêm vào Màn hình chính** → **Thêm**.
3. Đóng Safari và mở **UsTwo Notify từ biểu tượng ngoài Màn hình chính**.
4. Dán URL Supabase HTTPS → bấm **Lưu địa chỉ máy chủ**.
5. Bấm **Tạo mã ghép 6 ký tự** → mở **UsTwo → Hai đứa → Widget & Thông báo** → chọn **UsTwo Notify** → nhập mã và duyệt.
6. Quay lại UsTwo Notify → bấm **Tôi đã duyệt trong UsTwo** → bấm **Bật thông báo** → chọn **Cho phép** trên hộp thoại iOS.
7. Bấm **Gửi thông báo thử**, thoát ra màn hình khóa để kiểm tra thông báo kín đáo dưới tên **UsTwo Notify**.
8. Khi chạm thông báo, trang chuyển tiếp sẽ hiện nút **Mở ứng dụng UsTwo** để đi tới đúng chat/ảnh/thư (nếu IPA hết hạn 7 ngày, trang sẽ nhắc bạn gia hạn trong SideStore).

### B4. Thu hồi quyền
- Trong **UsTwo → Hai đứa → Widget & Thông báo**, mỗi đường (WidgetKit / Scriptable / UsTwo Notify) đều có nút **Thu hồi** riêng biệt; khi đổi iPhone hoặc ngắt kết nối cặp đôi, máy chủ tự động thu hồi toàn bộ quyền phụ và subscription cũ.
