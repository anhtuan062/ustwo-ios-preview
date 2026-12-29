# Quyền riêng tư, Bảo mật và Giới hạn thực tế (PRIVACY.md)

## 1. Dữ liệu lưu ở đâu?
- **Trên máy chủ Supabase riêng của bạn:** Tài khoản A/B, trạng thái ghép đôi, phiên thiết bị, tin nhắn, khoảnh khắc, bản ghi Nhật ký/Thư cũ (nếu có), cài đặt chia sẻ, điểm vị trí **mới nhất duy nhất** (khi bật chia sẻ, có hạn xem hữu hạn), dữ liệu Thế giới chung V2.0 và file media trong bucket riêng tư `ustwo-media`. Màn hình Nhật ký và Thư đã được gỡ khỏi ứng dụng; dữ liệu lịch sử và schema phía máy chủ chưa bị xóa.
- **Trên iPhone cục bộ:** Token phiên trong Keychain (`ThisDeviceOnly`), hàng đợi gửi ngoại tuyến trong SwiftData, ảnh tạm được bảo vệ (`FileProtectionType.complete`) và snapshot tối thiểu cho Widget trong App Group (chỉ ở bản Full).

## 2. Cam kết bảo vệ riêng tư đã triển khai ở mã nguồn
- **Không mã hóa đầu cuối (E2EE) giả tạo:** UsTwo bảo vệ dữ liệu bằng HTTPS/TLS, xác thực phiên thiết bị, RLS từ chối mặc định, bucket riêng tư và tách biệt ghi chú riêng/thư hẹn giờ tại PostgreSQL. Tài liệu này **không tuyên bố** ứng dụng có E2EE vì chưa xây dựng và kiểm chứng giao thức khóa E2EE hai đầu.
- **Ghi chú riêng & trường hồ sơ kín (AC02):** `private_notes` chỉ có một chính sách RLS duy nhất cho `owner_id = auth.uid()`; không xuất hiện trong API đối phương, tìm kiếm hay export.
- **Vị trí không lưu lịch sử:** Không có bảng lịch sử GPS. Chế độ gần đúng làm mờ tọa độ ~500m ngay trên máy trước khi gửi và kiểm tra lại tại máy chủ. Không đưa tọa độ vào log, push notification hay widget snapshot.
- **Ảnh chụp & Metadata:** `CameraMediaProcessor` chuẩn hóa hướng và xóa hoàn toàn EXIF/GPS/TIFF trước khi tải lên. Ảnh "Chỉ gửi trong chat" không bao giờ vào Album hoặc Widget.
- **Widget kín đáo:** Cần đồng thời `senderAllowedWidget && receiverEnabledWidget`. Khi đăng xuất, thu hồi ảnh, tắt hiển thị hoặc ngắt cặp, snapshot và thumbnail cục bộ bị xóa ngay lập tức.

## 3. Giới hạn thực tế cần người dùng biết rõ
- **Ảnh chụp màn hình / bản sao ngoài ứng dụng:** Với nội dung "chỉ xem 1 lần" hoặc tin tự hủy, hệ điều hành iOS không thể ngăn tuyệt đối việc chụp màn hình hoặc chụp lại bằng thiết bị khác; file đã tải ra ngoài (nếu người dùng tự chia sẻ) không thể bị thu hồi từ xa.
- **Ảnh đã dựng sẵn trên WidgetKit:** WidgetKit lưu snapshot hình ảnh tạm thời của hệ điều hành; khi ảnh bị thu hồi, ứng dụng xóa file snapshot và gọi `WidgetCenter.shared.reloadAllTimelines()`, nhưng thời điểm hệ điều hành vẽ lại khung hình phụ thuộc iOS.
- **Xóa dữ liệu trên máy đang ngoại tuyến:** Khi thay iPhone mới, máy cũ bị chặn truy cập máy chủ ngay lập tức (`ACTIVE_DEVICE_SESSION_REQUIRED`), còn cache cục bộ trên máy cũ chỉ tự dọn khi máy cũ mở lại ứng dụng và nhận phản hồi thu hồi (không hứa xóa từ xa khi máy đang tắt mạng).
- **Signed URL ngắn hạn:** Với media thường (không phải 1 lần xem), URL ký ngắn hạn tồn tại mặc định 60 giây sau khi cấp; với media 1 lần xem, `media-access` stream trực tiếp không dùng URL tái sử dụng được.
- **Quy tắc năm nhuận 29/2 (AC16):** Kỷ niệm ngày 29/2 được tính vào ngày **28/2** trong các năm không nhuận và đúng **29/2** trong năm nhuận theo múi giờ cặp đôi đã chọn (mặc định `Asia/Ho_Chi_Minh`).
