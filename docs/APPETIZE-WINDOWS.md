# Hướng dẫn chạy thử UsTwo Preview trên Appetize từ Windows 11 (APPETIZE-WINDOWS.md)

## 1. Lấy đúng file `UsTwo-Simulator.app.zip`
Chạy từ thư mục dự án trên Windows 11:
```powershell
./scripts/Build-Preview.ps1
```
Hoặc tải lại một run đã build sẵn (không tốn thêm phút macOS):
```powershell
./scripts/Build-Preview.ps1 -RunId <RUN_ID>
```
- File cần tải lên nằm tại `dist\preview\<run-id>\UsTwo-Simulator.app.zip`.
- **Quan trọng:** Nếu tải qua giao diện web GitHub Actions, GitHub bọc thêm 1 lớp `.zip` bên ngoài (`UsTwo-Appetize-<run-id>.zip`). Chỉ giải nén **1 lớp ngoài** để lấy `UsTwo-Simulator.app.zip`. Nếu bạn nhìn thấy thư mục `UsTwoPreview.app`, bạn đã giải nén quá sâu — **không nén lại trên Windows**.

## 2. Tải lên Appetize.io
1. Mở **https://appetize.io/upload** trên trình duyệt Windows và đăng nhập tài khoản Appetize của bạn.
2. Chọn tệp **`UsTwo-Simulator.app.zip`**.
3. Chọn thiết bị iPhone chạy phiên bản iOS **không thấp hơn iOS 18.0** (minimum deployment target của bản build).
4. Giữ riêng đường dẫn phiên chạy thử và kiểm soát quyền truy cập theo tài khoản Appetize.

## 3. Luồng thử nhanh 2 vai (An ↔ Bình) ngay trên 1 cửa sổ
1. Mở phiên → ứng dụng vào thẳng **Trang chủ** ở vai **An (A)** đã ghép với **Bình (B)**, không cần đăng nhập hay Supabase thật.
2. Chạm nhãn nổi **"Bản thử · An"** ở góc trên phải để mở **Bảng điều khiển Bản thử**:
   - Đổi vai **An ↔ Bình** trong 1 chạm (dữ liệu chung đồng bộ tức thì; nháp & ghi chú riêng tách biệt hoàn toàn).
   - Bật/tắt **Tự phản hồi**, **Mất mạng**, **Chế độ tối**, hoặc tua đồng hồ ảo **+30s / +15p / +2g / +1n** để thử hết hạn trực tiếp GPS và mở khóa thư hẹn giờ.
   - Mở **Mô phỏng WidgetKit / Scriptable / UsTwo Notify** để thử chạm deep link ảnh hoặc ảnh đã thu hồi.
3. Thử luồng chính: vào **Chụp** (hoặc chọn ảnh mẫu) → Gửi khoảnh khắc → đổi sang vai **Bình** → chạm ảnh trên Trang chủ để trả lời → đổi lại **An** kiểm tra tin nhắn mới.

## 4. Xử lý sự cố thường gặp khi upload Appetize
- **Sai cấp ZIP:** Appetize yêu cầu `UsTwoPreview.app/Info.plist` ở cấp đầu tiên (không có thư mục `Payload/` như IPA).
- **Nhầm nền tảng `iphoneos`:** Appetize chỉ chạy binary `IOSSIMULATOR` (`arm64`), đã được `verify-simulator-preview.sh` xác minh tự động.
- **iOS đích quá thấp:** Chọn iPhone chạy iOS 18.0 trở lên trên Appetize.
- **Lưu ý ranh giới kiểm chứng:** Bản Preview chỉ mô phỏng camera/Face ID/GPS nền/Widget/Push trong Simulator — không thay thế việc kiểm thử thật trên 2 iPhone bằng SideStore ([docs/DEVICE-CHECKLIST.md](DEVICE-CHECKLIST.md)).
