# Kiến trúc hệ thống UsTwo (ARCHITECTURE.md)

## 1. Tổng quan kiến trúc

```text
+-------------------------------------------------------------------+
|                      iOS App (SwiftUI / iOS 18+)                  |
|  5 Tabs: Trang chủ | Bản đồ | Chụp | Trò chuyện | Hai đứa         |
|  - AppEnvironment (@Observable, MainActor single source of truth) |
|  - SwiftData (OutboxItem, PendingLocationRevocation, SyncCursor)  |
|  - KeychainStore (Tokens, DeviceSessionId) + AppLock (Face ID)    |
|  - ProtectedMediaStore (completeFileProtection)                   |
|  - WidgetSnapshotStore (App Group minimal snapshot, NO secrets)   |
+-------------------------------+-----------------------------------+
                                | HTTPS + JWT + x-ustwo-device-session
                                v
+-------------------------------------------------------------------+
|                   Supabase Backend (Private)                      |
|  - Auth (enable_signup = false, exactly 2 provisioned accounts)   |
|  - PostgreSQL + Strict RLS (default deny + active device check)   |
|  - RPCs (SECURITY DEFINER, search_path=public,pg_temp)            |
|  - Private Storage Bucket: ustwo-media (opaque paths, no PII)     |
|  - Edge Functions: dispatch-notifications, deliver-due-items,     |
|                    media-access                                   |
+-------------------------------+-----------------------------------+
                                | ES256 HTTP/2 (Full build only)
                                v
                          Apple APNs
```

## 2. Nguyên tắc thiết kế cốt lõi
- **Tách lớp kiểm thử được:** View SwiftUI chỉ giao tiếp qua `AppEnvironment` và `BackendGatewayProtocol`; thời gian được tiêm qua `ClockProtocol` (`SystemClock` / `FixedClock`), lưu trữ khóa qua `SecureStoreProtocol`.
- **Một nguồn dữ liệu chuẩn:** `AppEnvironment` giữ danh sách chuẩn `moments`, `messages`, `couple`, `sharingSettings`, tránh gọi thẳng backend từ nhiều view hoặc đăng ký Realtime trùng khi chuyển tab (`RealtimeCoordinator.attach` kiểm tra `activeCoupleId`).
- **Đồng bộ chống mất & chống trùng:** Mọi tin nhắn/khoảnh khắc được ghi vào SwiftData (`OutboxItem`) với `client_message_id` cố định trước khi gọi mạng. Khi mất phản hồi sau commit hoặc reconnect, retry trả về đúng bản ghi cũ.

## 3. Vòng đời Vị trí thông minh & Giới hạn chạy nền iOS
- **Tách quyền iOS với sự đồng ý chia sẻ:** Mặc định luôn là `.private`.
- **4 chế độ:** `private` (xóa điểm trên server), `smart` (thích ứng theo vận tốc, pin <20%, pin <10% và Low Power Mode), `battery_saver` (`startMonitoringSignificantLocationChanges`), `live` (15/30/60 phút có `live_expires_at` do máy chủ kiểm tra, tự quay về `previous_mode` ngay cả khi app bị đóng).
- **Thu hồi ngoại tuyến:** Khi bấm "Dừng ngay" lúc mất mạng, máy dừng CoreLocation tức thì, tăng `grant_version` cục bộ và lưu `PendingLocationRevocation`. Khi có mạng lại, `SyncEngine` đẩy lệnh thu hồi TRƯỚC mọi tác vụ khác; server loại bỏ mọi gói tọa độ mang `grant_version` cũ.
- **Giới hạn nền iOS:** iOS có thể tạm dừng ứng dụng nền khi tiết kiệm pin hoặc người dùng đóng cưỡng bức; ứng dụng không dùng vòng lặp timer chạy nền tốn pin và không cam kết cập nhật GPS từng giây.
