# Hướng dẫn build và cài đặt UsTwo lên hai iPhone (IOS-INSTALL.md)

## 1. Bảng so sánh cấu hình Core và Full

| Tính năng | `UsTwo-Core` (Thử miễn phí / Personal Team) | `UsTwo-Full` (Apple Developer / Ad Hoc) | Entitlement bắt buộc |
|---|---|---|---|
| Đăng nhập, ghép đôi, đổi máy, Face ID | Đầy đủ | Đầy đủ | Keychain mặc định, Face ID Info.plist |
| Chat 1-1, ảnh, voice, sticker, thu hồi, tìm kiếm | Đầy đủ | Đầy đủ | Camera, Mic, Photos |
| Camera, PhotosPicker, Album, Nhật ký, Thư | Đầy đủ | Đầy đủ | Camera, Photos |
| Bản đồ, 4 chế độ GPS, địa điểm quen thuộc | Đầy đủ (nền phụ thuộc cấp quyền iOS) | Đầy đủ | Location + `UIBackgroundModes: location` |
| Tương tác V1.1, Hoạt động V1.3, Thế giới chung V2.0 | Đầy đủ | Đầy đủ | Không |
| Widget màn hình chính & màn hình khóa (`UsTwoWidgets`) | Không nhúng extension (Core không tạo lỗi ký App Group) | Đầy đủ | App Group chung giữa App và Widget |
| Thông báo đẩy APNs khi đóng ứng dụng | Không bật APNs (tự đồng bộ khi mở app + nhắc cục bộ) | Đầy đủ | `aps-environment` + `remote-notification` |

> **Lưu ý:** Core là cấu hình dự phòng để thử miễn phí. Không được đánh dấu Full đạt nếu chưa kiểm chứng thực tế App Group, WidgetKit và APNs trên máy thật.

## 2. Bước chuẩn bị trên macOS (hoặc runner macOS riêng tư)
1. Cài Xcode 16+ và XcodeGen (`brew install xcodegen`).
2. Sao chép `ios/Config/Secrets.xcconfig.example` thành `ios/Config/Secrets.xcconfig` và điền:
   - `USTWO_BUNDLE_ID_PREFIX` (ví dụ `com.tenrieng.private`, không commit file này).
   - `USTWO_DEVELOPMENT_TEAM` (Team ID từ Apple account).
   - `USTWO_SUPABASE_URL` (dùng `/$()/` thay cho `//` theo cú pháp xcconfig).
   - `USTWO_SUPABASE_PUBLISHABLE_KEY`.
3. Chạy `bash scripts/generate-xcode-project.sh` để tạo `ios/UsTwo.xcodeproj`.

## 3. Phương án 1 — Thử miễn phí với Personal Team (iPhone XS iOS 18.7.3)
- Chọn scheme **`UsTwo-Core`**, cắm cáp USB từng iPhone vào máy Mac, chọn Automatic Signing với Apple ID cá nhân.
- **Giới hạn chính thức của Apple:** Chứng chỉ Personal Team có hiệu lực **7 ngày**, không cấp quyền Push Notifications (APNs) và hạn chế App Group/extension.
- **Khi hết hạn 7 ngày:** Cắm cáp build lại cùng `PRODUCT_BUNDLE_IDENTIFIER` và cùng Apple ID — dữ liệu SwiftData và Keychain được giữ nguyên, không mất phiên đăng nhập.
- **Nếu dùng SideStore / công cụ ký lại trên Windows:** Ghi nhận rủi ro rằng công cụ ký lại có thể đổi Bundle ID hoặc bỏ Widget extension; cần kiểm tra lại Keychain và App Group sau mỗi lần ký lại, và không cam kết IPA cài vĩnh viễn.

## 4. Phương án 2 — Cài bản Full qua Ad Hoc (Apple Developer Program)
1. Đăng ký UDID của đúng 2 iPhone trên Apple Developer Portal.
2. Tạo App ID cho `<prefix>.ustwo` (bật App Groups + Push Notifications) và `<prefix>.ustwo.widgets` (bật cùng App Group `group.<prefix>.ustwo`).
3. Tạo Ad Hoc Provisioning Profile cho cả hai target (hiệu lực 1 năm).
4. Sao chép `ios/Config/ExportOptions-AdHoc.plist.example` thành `ios/Config/ExportOptions.plist` và điền `teamID`.
5. Chạy lệnh archive & export đã kiểm chứng tương thích Xcode 16:
   ```bash
   bash scripts/build-ios.sh full archive
   ```
6. Cài file `.ipa` đã ký lên đúng hai iPhone đã đăng ký UDID (qua Apple Configurator / Xcode Devices).

## 5. Thay iPhone mới & khắc phục lỗi thường gặp
- **Đổi sang iPhone mới:** Cài app, đăng nhập email/mật khẩu → màn hình **Chuyển sang iPhone này?** sẽ xuất hiện → xác nhận để máy chủ thu hồi nguyên tử phiên và APNs token của máy cũ.
- **Lỗi "Chưa cấu hình kết nối UsTwo":** Kiểm tra `ios/Config/Secrets.xcconfig` và chạy lại `scripts/generate-xcode-project.sh`.
- **Lỗi Widget không cập nhật ngay từng giây:** WidgetKit do iOS điều phối ngân sách làm mới; ứng dụng gọi `WidgetCenter.shared.reloadAllTimelines()` khi dữ liệu đổi nhưng không cam kết cập nhật theo từng giây.
