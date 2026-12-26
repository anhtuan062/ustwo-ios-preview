# Hợp đồng thao tác Backend (API.md)

Ứng dụng sử dụng trực tiếp Supabase SDK + PostgreSQL RPC `SECURITY DEFINER` (tất cả đều `SET search_path = public, pg_temp` và kiểm tra `auth.uid()` + `has_active_device_session` + `is_active_couple_member`), cùng 3 Edge Functions cho tác vụ cần bí mật server.

## 1. Bảng hợp đồng RPC chính

| RPC | Actor | Điều kiện | Idempotent / Retry | Lỗi chính | Tác động cache / UI |
|---|---|---|---|---|---|
| `admin_provision_couple` | `service_role` | 2 user khác nhau | Có (không tạo cặp trùng) | `USER_A_AND_B_MUST_DIFFER` | Tạo cặp `pending` |
| `register_or_verify_device` | `authenticated` | JWT hợp lệ | Có | `UNAUTHENTICATED` | Lưu `deviceSessionId` vào Keychain hoặc mở màn hình thay máy |
| `replace_device` | `authenticated` | `p_confirm = true` | Tạo phiên mới, thu hồi phiên cũ nguyên tử | `CONFIRMATION_REQUIRED` | Máy cũ bị ngắt quyền tức thì (AC03) |
| `revoke_device` | `authenticated` | Chủ thiết bị | Có | `DEVICE_SESSION_REQUIRED` | Xóa Keychain, cache, widget snapshot |
| `confirm_pair` | `authenticated` | Thành viên có thiết bị active | Có (xác nhận lặp an toàn) | `NOT_A_COUPLE_MEMBER` | Mở dữ liệu chung khi đủ 2 xác nhận (AC01) |
| `disconnect_pair` | `authenticated` | Thành viên + `p_confirm = true` | Có | `CONFIRMATION_REQUIRED` | Tăng `pair_version`, dừng GPS/thư/push, giữ kỷ niệm cũ (AC13) |
| `update_sharing` | `authenticated` | Active couple member | Có | `USE_START_LIVE_FOR_LIVE_MODE` | Cập nhật `grant_version`; nếu `private` xóa `latest_locations` |
| `start_live` | `authenticated` | Chính chủ; 15/30/60 phút | Tạo phiên mới, giữ `previous_mode` | `INVALID_LIVE_DURATION` | Bắt đầu đếm ngược đến `live_expires_at` (AC09) |
| `stop_sharing` | `authenticated` | Chính chủ | Có (`p_min_grant_version`) | `ACTIVE_DEVICE_SESSION_REQUIRED` | Xóa `latest_locations`, tăng `grant_version` (AC10) |
| `publish_location` | `authenticated` | Active member + `grant_version` mới nhất | Có | Trả `accepted: false` nếu stale/expired | Ghi đè 1 dòng `latest_locations` với `expires_at` hữu hạn |
| `read_partner_location` | `authenticated` | Active couple member | Có (tự hạ `live` hết hạn theo giờ server) | `FORBIDDEN_COUPLE_ACCESS` | Trả `shared: false` nếu hết quyền/hết hạn (AC09-AC11) |
| `reserve_media` | `authenticated` | Active member; MIME & size hợp lệ | Tạo slot `reserved` | `UNSUPPORTED_MIME_TYPE`, `MEDIA_SIZE_OUT_OF_LIMIT` | Trả `media_id` và đường dẫn không chứa PII |
| `finalize_moment` | `authenticated` | Chủ media; không phải one-time | **Có** theo `(sender_id, client_moment_id)` | `INVALID_MEDIA_RESERVATION` | 1 media → 1 moment → 1 message → tối đa 1 outbox (AC05/AC07) |
| `send_message` | `authenticated` | Active couple member | **Có** theo `(sender_id, client_message_id)` | `FORBIDDEN_COUPLE_ACCESS` | Tạo 1 tin; ảnh chat không bao giờ thành moment/widget (AC06) |
| `mark_received` / `mark_read` | `authenticated` | Active member | Có (`COALESCE`) | `FORBIDDEN_MESSAGE_ACCESS` | Tôn trọng `share_read_receipts` |
| `recall_message` | `authenticated` | Chỉ người gửi | Có | `ONLY_SENDER_CAN_RECALL` | Tombstone tin + thu hồi moment/media + cập nhật widget (AC08) |
| `consume_one_time_media` | `authenticated` | Active member; chưa mở; qua `unlock_at` | Nguyên tử (`FOR UPDATE`), lần 2 trả `ALREADY_CONSUMED` | `MEDIA_LOCKED_UNTIL_SCHEDULE` | Edge Function stream trực tiếp, không lưu cache |
| `send_touch` | `authenticated` | Active member; tối đa 6 lần/phút | **Có** theo `(sender_id, client_event_id)` | `TOUCH_RATE_LIMITED` | Ghép 30s "Cùng nhớ nhau" tối đa 1 lần; gom thông báo (AC14) |
| `schedule_letter` / `cancel_letter` / `read_letter` / `redeem_voucher` | `authenticated` | Active member; kiểm tra giờ server | Hủy/đổi nguyên tử (`FOR UPDATE`) | `LETTER_LOCKED_UNTIL_UNLOCK_AT`, `VOUCHER_ALREADY_REDEEMED` | Chặn đọc sớm kể cả khi chỉnh đồng hồ máy (AC12) |
| `deliver_due_items` | `service_role` | Cron worker | **Có** (`FOR UPDATE SKIP LOCKED` + `UNIQUE`) | — | Giao thư/tin đến hạn, hủy nếu đã ngắt cặp (AC12/AC13) |
| `submit_daily_answer` / `reveal_answers` | `authenticated` | Active member | Có | `FORBIDDEN_COUPLE_ACCESS` | Chỉ mở đáp án đối phương khi đủ 2 bài nộp (AC17) |
| `award_coins` / `spend_coins` / `apply_room_action` / `submit_game_move` | `authenticated` | Active member | **Có** theo `idempotency_key` + `FOR UPDATE` ví | `INSUFFICIENT_COINS`, `NOT_YOUR_TURN` | Không âm xu, không nhân đôi thưởng, khóa lựa chọn kín (AC17/AC18) |

## 2. Edge Functions
- `POST /functions/v1/dispatch-notifications` (server/cron): thuê outbox theo lease, kiểm tra lại `couples.status`, `pair_version`, giờ yên tĩnh, tắt loại thông báo và `push_tokens` gắn với `device_sessions.is_active = true`; gửi payload kín đáo tới APNs với backoff giới hạn và vô hiệu hóa token lỗi 410/`BadDeviceToken`.
- `POST /functions/v1/deliver-due-items` (server/cron): gọi `deliver_due_items` và `reap_orphan_media` rồi xóa object mồ côi khỏi bucket `ustwo-media`.
- `POST /functions/v1/media-access` (client với JWT + `x-ustwo-device-session`): kiểm tra quyền bằng JWT người gọi, stream trực tiếp nội dung 1 lần xem (`Cache-Control: no-store`) hoặc cấp URL ký ngắn hạn (mặc định 60 giây).
