# Checklist kiểm thử trên hai iPhone thật & CI (DEVICE-CHECKLIST.md)

> Ghi kết quả **độc lập cho Máy A và Máy B** (không suy ra B đạt chỉ vì A đạt). Tách bạch rõ `PASS` (đã chạy có bằng chứng), `FAIL`, `BLOCKED` và `NOT RUN`.

## 1. Trạng thái tổng hợp đường cài đặt Windows → GitHub Actions → SideStore

| Giai đoạn | Trạng thái | Bằng chứng / Ghi chú |
|---|---|---|
| BUILD (GitHub Actions macOS + Linux) | Chờ chạy CI | Xem [STATUS.md](../STATUS.md) cho Run URL & commit SHA mới nhất |
| PACKAGE (Core IPA, Full IPA, Companions) | Chờ chạy CI | Xác minh bởi `verify-ipa.sh` & `build-companions.sh` |
| DOWNLOAD & SHA-256 trên Windows | NOT RUN | Chạy `./scripts/Build-UsTwo.ps1 -Variant both` |
| SIGN A / INSTALL A (iPhone XS iOS 18.7.3) | NOT RUN | Ký lại bằng SideStore với Apple Account A |
| SIGN B / INSTALL B (iPhone #2) | NOT RUN | Ký lại bằng SideStore với Apple Account B |
| ONLINE A ↔ B (Wi-Fi & 4G/5G) | NOT RUN | Cần Supabase project HTTPS thật |
| REFRESH A / B (chu kỳ 7 ngày) | NOT RUN | Kiểm tra giữ phiên & dữ liệu cục bộ |
| WIDGETKIT / SCRIPTABLE / WEB PUSH (A & B) | NOT RUN | Kiểm tra độc lập trên từng máy |

## 2. Tiêu chí CI01–CI06

| Mã | Mô tả | Trạng thái | Ghi chú |
|---|---|---|---|
| CI01 | Workflow `ios-ipa.yml` chạy Release cho `iphoneos` đúng SHA, không có chứng chỉ cá nhân | NOT RUN / BLOCKED | Xem `STATUS.md` |
| CI02 | Artifact tải được, IPA đạt `verify-ipa.sh` (`arm64` + `platform IOS`), Core 0 `.appex`, Full có WidgetKit `.appex`, Companions không có bí mật | NOT RUN / BLOCKED | Xem `STATUS.md` |
| CI03 | `Build-UsTwo.ps1` chọn đúng run theo `request_id` và đối chiếu `SHA256SUMS.txt` | NOT RUN | Cần run CI thực |
| CI04 | Máy A & Máy B tự ký lại IPA qua SideStore, mở app và đăng nhập A/B độc lập | A: NOT RUN / B: NOT RUN | Chờ 2 iPhone |
| CI05 | A và B ở 2 mạng khác nhau gửi/nhận ảnh & chat qua backend HTTPS thật, thử mất mạng nối lại | A: NOT RUN / B: NOT RUN | Chờ Supabase online |
| CI06 | Refresh 7 ngày & cài đè bản mới giữ phiên/dữ liệu; kiểm tra GPS nền, WidgetKit, Scriptable, Web Push | A: NOT RUN / B: NOT RUN | Chờ 2 iPhone |

## 3. Nghiệm thu 3 thành phần miễn phí HY01–HY12

| Mã | Tình huống | Tự động (Local/CI) | Máy A (iPhone XS) | Máy B (iPhone #2) |
|---|---|---|---|---|
| HY01 | Full ký qua SideStore giữ WidgetKit, hiện ảnh không cần App Groups/APNs | Static PASS (`UsTwo-Full.entitlements`) | NOT RUN | NOT RUN |
| HY02 | A dùng Full + WidgetKit, B dùng Core + Scriptable qua cùng backend | Static PASS (`widget-api`) | NOT RUN | NOT RUN |
| HY03 | Scriptable ghép, hủy quyền rồi kết nối lại không cần sửa code JS | Static PASS (`UsTwoPhoto.js`) | NOT RUN | NOT RUN |
| HY04 | Mã ghép hết hạn / dùng lại / sai mục đích (`notify` gọi `/widget/latest`) bị từ chối | SQL/Edge PASS (static + tests) | NOT RUN | NOT RUN |
| HY05 | Ảnh chat / 1 lần xem / thu hồi bị chặn ở `/latest`, `/thumb` và trước `304` | Edge/SQL PASS (static + tests) | NOT RUN | NOT RUN |
| HY06 | Widget mất mạng / backend 204, 401, 429 hiển thị kín đáo, không spam retry | Code PASS | NOT RUN | NOT RUN |
| HY07 | Safari thường vs PWA Màn hình chính, từ chối rồi cấp lại quyền thông báo | PWA Audit PASS | NOT RUN | NOT RUN |
| HY08 | A gửi tin & ảnh khi B đóng IPA + khóa màn hình → nhận **UsTwo Notify** kín đáo | Node WebPush PASS | NOT RUN | NOT RUN |
| HY09 | B chạm thông báo khi IPA khóa Face ID / hết hạn → trang cầu nối mở đúng nội dung | PWA + DeepLink PASS | NOT RUN | NOT RUN |
| HY10 | 1 ảnh kèm tin chat / phát lại event / bật nhiều kênh → tối đa 1 kênh gửi duy nhất | Node `selectDeliveryChannel` PASS | NOT RUN | NOT RUN |
| HY11 | Endpoint 404/410 hủy đăng ký, 429 theo `Retry-After`, 5xx backoff, không log khóa | Node `classifyWebPushResponse` PASS | NOT RUN | NOT RUN |
| HY12 | Đổi iPhone / đăng xuất / ngắt cặp → cascade thu hồi `widget_grants` & `web_push_subscriptions` | Migration 10 trigger PASS | NOT RUN | NOT RUN |

## 4. Nghiệm thu ứng dụng trên hai iPhone (AC01–AC20) & Đo pin thực tế

| Mã | Hạng mục kiểm thử thực tế | Máy A | Máy B |
|---|---|---|---|
| D01 (AC01–03) | Xác nhận 2 phía, người lạ bị chặn, thay iPhone thu hồi phiên cũ | NOT RUN | NOT RUN |
| D02 (AC04–08) | Tắt GPS/mic vẫn chat được; gửi khoảnh khắc → widget → trả lời; ảnh chat không vào widget; thu hồi ảnh & Face ID deep link | NOT RUN | NOT RUN |
| D03 (AC09–11) | Trực tiếp 15/30/60p tự về chế độ cũ; dừng ngoại tuyến; GPS cũ/gần đúng | NOT RUN | NOT RUN |
| D04 (AC12–18) | Thư tương lai khóa server; ngắt cặp hủy chờ; 30s Cùng nhớ nhau; Ảnh đôi; 29/2; Câu hỏi kín & Kéo Búa Bao; mua đồ bằng xu | NOT RUN | NOT RUN |
| D05 (AC19–20) | iPhone XS 375×812 pt, Chế độ tối, Chữ lớn, bàn phím tiếng Việt, cài đè giữ dữ liệu | NOT RUN | NOT RUN |

- **Số đo thật (không lấy từ Simulator):** Độ trễ chat: ___ ms | Tải ảnh: ___ s | GPS Thông minh / Trực tiếp: ___ s / ___ s | Pin 30 phút (trước → sau): A ___%→___% ; B ___%→___%.
