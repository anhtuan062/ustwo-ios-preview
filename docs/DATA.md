# Mô hình dữ liệu & Bất biến cơ sở dữ liệu (DATA.md)

## 1. Sơ đồ quan hệ thực thể (ERD rút gọn)

```text
auth.users (2 tài khoản cố định)
   │ 1:1
   ▼
profiles ──┬──< couple_members (seat IN 1,2; UNIQUE(couple_id, seat); UNIQUE(user_id)) >── couples (status, pair_version, start_date, timezone)
           ├──< device_sessions (UNIQUE(user_id) WHERE is_active AND revoked_at IS NULL) ──< push_tokens
           ├──  sharing_settings (1:1)
           ├──< profile_fields (is_shared tách biệt chủ sở hữu & đối phương)
           ├──  viewer_overrides (1:1 chỉ chủ sở hữu đọc)
           ├──< private_notes (chỉ chủ sở hữu đọc — không có policy đối phương)
           ├──  statuses (1:1)
           ├──  location_grants (grant_version đơn điệu, live_expires_at, previous_mode)
           ├──  latest_locations (DUY NHẤT 1 điểm/người, có expires_at; KHÔNG có bảng lịch sử GPS)
           └──< saved_places

couples ───┬──< media (status: reserved|ready|recalled|deleted, is_one_time, unlock_at)
           ├──< moments (UNIQUE(sender_id, client_moment_id), UNIQUE(media_id), allow_widget)
           ├──< messages (seq IDENTITY, UNIQUE(sender_id, client_message_id), recalled_at, scheduled_for)
           │       ├──< message_receipts (received_at, read_at, is_favorite)
           │       └──< message_reactions
           ├──< touch_events (UNIQUE(sender_id, client_event_id)) ── miss_matches (30s)
           ├──< drawing_sessions ──< drawing_strokes (UNIQUE(author_id, client_stroke_id))
           ├──< journal_entries (trigger cấm lưu media/tin 1 lần xem)
           ├──< albums ──< album_items
           ├──< memory_pins (chỉ ghim chủ động, visited|planned)
           ├──< letters (RLS khóa nội dung trước unlock_at) ── scheduled_deliveries (UNIQUE(letter_id))
           ├──< duo_sessions, date_sessions, sleep_logs, calendar_events, shared_lists, shared_fund_entries
           ├──  coin_wallets (balance >= 0) ──< coin_ledger (UNIQUE(couple_id, idempotency_key))
           ├──  rooms, room_inventory, pets, love_trees
           ├──< daily_answers (RLS chỉ cho đọc dòng của mình; mở khóa qua RPC reveal_answers)
           ├──< game_sessions ──< game_moves (is_secret khóa trước revealed_at)
           └──< notification_outbox (UNIQUE(recipient_id, dedup_key)) ──< delivery_attempts
```

## 2. Ràng buộc, chỉ mục và chính sách lưu/xóa
- **Chống trùng tại DB:** `UNIQUE(sender_id, client_message_id)`, `UNIQUE(sender_id, client_moment_id)`, `UNIQUE(sender_id, client_event_id)`, `UNIQUE(author_id, client_stroke_id)`, `UNIQUE(couple_id, idempotency_key)` trên `coin_ledger`, `UNIQUE(recipient_id, dedup_key)` trên `notification_outbox`, `UNIQUE(letter_id)` trên `scheduled_deliveries`.
- **Chỉ mục hiệu năng:** `(couple_id, created_at DESC, seq DESC)` cho phân trang cursor tin nhắn; `(couple_id, created_at DESC, id DESC)` cho moments; partial index cho `notification_outbox`, `scheduled_deliveries` và `media(status='reserved')`.
- **Chính sách lưu & xóa:**
  - `disconnect_pair` tăng `pair_version`, khóa toàn bộ quyền đọc/ghi chung, xóa `latest_locations`, hủy thư/push đang chờ nhưng **không xóa vĩnh viễn** ảnh/nhật ký cũ.
  - `recall_message` xóa nội dung văn bản, đánh dấu tombstone `recalled_at`, thu hồi `moment` và đánh dấu `media.status = 'recalled'`.
  - Media mồ côi (`status = 'reserved'` quá 30 phút) được `reap_orphan_media` dọn định kỳ và xóa file qua Storage API.
