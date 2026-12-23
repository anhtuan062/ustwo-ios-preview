# Lexora MVP 1

Lexora là sổ tay tiếng Anh–Việt riêng tư, chạy iOS native bằng SwiftUI và SwiftData. Bản này chỉ có ghi nhanh, thư viện, nghĩa, câu, ví dụ, phát âm, ảnh và bổ sung nội dung theo yêu cầu. Không có AI Tutor, chatbot, flashcard, điểm hay lịch học.

## Cấu trúc

- `project.yml`: cấu hình XcodeGen, shared scheme `Lexora` và hai test target.
- `Sources/Lexora/`: ứng dụng SwiftUI, model SwiftData, parser cục bộ, dịch vụ mạng, phát âm và hàng đợi.
- `Tests/LexoraTests/`: kiểm thử parser, schema, lưu local và retry.
- `Tests/LexoraUITests/`: luồng lưu nhanh và nhập khoảng trắng.
- `../backend/`: FastAPI không lưu thư viện; API key của model chỉ nằm ở backend.
- `../.github/workflows/lexora-ios.yml`: workflow macOS chạy test simulator và tạo IPA chưa ký.

Schema local hiện là phiên bản `1.0.0`. Dữ liệu học và media gắn với mục nằm trên iPhone. Âm thanh có thể tải lại được lưu trong Caches; ảnh đã chọn nằm trong Application Support.

## Môi trường đã có trong workspace

Workspace được kiểm tra trên Windows 11 với Python 3.10.11, Flutter 3.50.4 và Dart 3.14.4. Flutter là của Vocab Mini, không dùng để build Lexora. Máy này không có `swift`, `xcodebuild` hoặc `xcodegen`; vì vậy chưa xác minh compile, simulator, kích thước 375 pt, Dark Mode, Dynamic Type, VoiceOver hay cài trên iPhone. Workflow ghi Xcode và SDK thực tế của runner vào log khi chạy.

## Backend trên Windows 11

Từ thư mục gốc `C:\APP`, tạo môi trường Python riêng:

```powershell
cd backend
py -3.10 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
python -m pip install -r requirements.txt
Copy-Item .env.example .env
```

Tạo token ngẫu nhiên trên máy của bạn, rồi đặt kết quả vào `DEVICE_TOKEN` trong `backend\.env`:

```powershell
$Generator = [Security.Cryptography.RandomNumberGenerator]::Create()
$TokenBytes = New-Object byte[] 32
$Generator.GetBytes($TokenBytes)
[Convert]::ToBase64String($TokenBytes)
```

Backend mặc định dùng APIVN: `AI_BASE_URL=https://apivn.vn/v1`. APIVN hỗ trợ `POST /v1/chat/completions` kiểu OpenAI; Lexora dùng adapter Chat Completions hiện có. `.env.example` để trống `AI_MODEL` và `AI_API_KEY`; cấu hình model ID từ `GET https://apivn.vn/v1/models` và API key chỉ ở biến môi trường backend. Model ID/quyền gọi phụ thuộc khóa. Không đưa khóa vào iPhone, Git, log hoặc ảnh chụp màn hình. Khi model không nhận JSON Schema, backend thử JSON mode và vẫn xác thực phản hồi trước khi lưu.

Để xem danh sách model được khóa gọi, có thể nhập khóa ẩn trong PowerShell rồi gọi endpoint:

```powershell
$SecureKey = Read-Host "APIVN API key" -AsSecureString
$KeyPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureKey)
try {
    $APIVNKey = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($KeyPointer)
    Invoke-RestMethod -Uri "https://apivn.vn/v1/models" `
        -Headers @{ Authorization = "Bearer $APIVNKey" }
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($KeyPointer)
    Remove-Variable APIVNKey, SecureKey -ErrorAction SilentlyContinue
}
```

APIVN tính lượt gọi theo mô hình và lượng token theo tài liệu hiện hành; đừng mặc định gói thử là miễn phí cho mọi model. Trước khi bật service, kiểm tra số dư/giới hạn của khóa trong APIVN và chọn model bạn muốn dùng. APIVN nói nhật ký sử dụng ghi model, token, thời điểm và chi phí; nội dung request/response không nằm trong nhật ký đó.

Wikimedia Commons yêu cầu định danh bot có liên hệ thật. Cấu hình `WIKIMEDIA_USER_AGENT` bằng email liên hệ của người vận hành trong môi trường backend; không cần đưa email cá nhân vào repository. Backend từ chối gọi Commons khi còn placeholder.

Chạy backend chỉ trên loopback để kiểm tra cục bộ:

```powershell
python -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

Trong PowerShell khác:

```powershell
Invoke-RestMethod http://127.0.0.1:8000/health
python -m pytest tests -q
```

Swagger/OpenAPI có tại `http://127.0.0.1:8000/docs` và `/openapi.json`. Lần gọi `/v1/enrich` sẽ tra Free Dictionary API thật. Khi cấu hình AI, cùng endpoint có thể gọi nhà cung cấp đã chọn và có thể phát sinh chi phí. Khi chưa có khóa, API báo `not_configured` và vẫn giữ dữ liệu từ điển có thật. Fixture chỉ được cài trong test.

Hợp đồng rút gọn của `POST /v1/enrich`:

```json
{
  "requestId": "<UUID>",
  "revision": 1,
  "operation": "core",
  "input": {
    "raw": "bank - bờ sông",
    "kind": "word",
    "term": "bank",
    "meaningVi": "bờ sông"
  },
  "fields": ["meaning", "definition", "examples", "forms", "collocations"],
  "locale": "vi"
}
```

Header bắt buộc: `Authorization: Bearer <DEVICE_TOKEN>`. Response có `requestId`, `revision`, `kind`, `status`, `validation`, `data`, `sources`, `warnings`, `errors`, `missingFields` và `notApplicableFields`. `/v1/images/search` nhận từ/cụm cùng nghĩa, trả URL thumbnail, trang nguồn, tác giả và giấy phép; app chỉ tải ảnh từ `upload.wikimedia.org`. Tài liệu chạy được do FastAPI sinh tại `/docs`.

### Nối iPhone với backend

Không nhập `localhost` trên iPhone vì địa chỉ đó trỏ tới chính iPhone. Backend cần chạy trên máy/host có thể truy cập từ iPhone và có HTTPS với chứng chỉ được iOS tin cậy, cùng tên miền khớp chứng chỉ. Không mở cổng backend ra Internet công khai mặc định. Nếu dùng PC trong mạng riêng, lấy địa chỉ IPv4 bằng `ipconfig`, giới hạn Windows Firewall ở mạng Private và cấu hình tên miền/chứng chỉ tin cậy cho máy; chứng chỉ tự ký chưa được cài và tin cậy trên iPhone sẽ bị từ chối. Nếu PC tắt hoặc mất mạng, các mục đã lưu vẫn dùng offline, job bổ sung sẽ chờ.

Trong Lexora → **Cài đặt**, nhập URL HTTPS gốc (không thêm `/v1`), token vào trường bảo vệ, lưu rồi kiểm tra kết nối. Bật **Cho phép tra cứu qua dịch vụ** sau khi đọc thông báo: chỉ mục hiện tại, loại nội dung và nghĩa đã chọn được gửi tới backend; provider AI có thể xử lý chúng. Không gửi toàn thư viện hoặc ghi chú riêng. Tìm ảnh chỉ gửi từ/cụm và nghĩa, không gửi câu cá nhân nguyên văn.

Backend không có database người dùng. Rate limit và idempotency cache hiện ở bộ nhớ từng tiến trình; cache hết hạn sau 15 phút và mất khi backend khởi động lại. Vì vậy đây là chống gọi trùng ngắn hạn, không đảm bảo chống trùng qua nhiều worker hoặc lần restart.

## Sinh project, build và test iOS

Trên Mac có Xcode và Homebrew:

```sh
brew install xcodegen
xcodegen generate --spec lexora/project.yml
xcodebuild -list -project lexora/Lexora.xcodeproj
xcodebuild test -project lexora/Lexora.xcodeproj -scheme Lexora \
  -destination 'platform=iOS Simulator,name=<iPhone simulator đang cài>'
```

Trên Windows, sau khi mã nguồn có trong repository GitHub riêng, vào **Actions → Lexora iOS verification and unsigned IPA → Run workflow**. Workflow trên `macos-26-intel` chọn simulator iPhone có sẵn, chạy `build-for-testing` và test, lưu xcresult, sau đó build riêng cho `iphoneos`, kiểm tra bundle ID, executable, platform, arm64, chữ ký và cấu trúc `Payload/Lexora.app`, rồi tạo checksum. Tên Xcode/SDK thực tế phải đọc trong log run; chưa có workflow run thành công trong repository này nên chưa có báo cáo simulator hoặc IPA.

Artifact dự kiến có tên `Lexora-v1.0.0-unsigned-ipa` và chứa IPA cùng `.sha256`. IPA chưa ký không cài trực tiếp được. Không đổi tên bản simulator thành IPA. Chỉ lấy artifact sau khi workflow thực sự thành công.

## Cài riêng lên iPhone

1. Tải IPA từ artifact của workflow vào Files trên iPhone, hoặc chuyển file qua kênh riêng.
2. Trên Windows, cài iTunes bản desktop của Apple (nếu không nhận thiết bị, thử Apple Devices), tải iLoader từ nguồn chính thức, kết nối iPhone qua USB, chọn Trust nếu được hỏi và cài SideStore Stable bằng Apple Account của bạn.
3. Trên iPhone bật passcode, vào **Settings → General → VPN & Device Management** để trust Developer App, bật **Developer Mode**, rồi mở LocalDevVPN. Mạng Wi‑Fi và LocalDevVPN cần bật khi SideStore cài, cập nhật hoặc refresh.
4. Trong SideStore đăng nhập cùng Apple Account; vào **My Apps** và refresh SideStore trước. Sau đó chạm **+**, chọn `Lexora-v1.0.0-unsigned.ipa`; SideStore ký bằng tài khoản của bạn trước khi cài.
5. Với Apple Account miễn phí, ứng dụng ký có thời hạn 7 ngày và cần refresh trước khi hết hạn; SideStore hiện nêu giới hạn 3 app đang cài và 10 App IDs mới mỗi tuần. Không hứa cài vĩnh viễn.
6. Cập nhật bằng IPA cùng bundle ID `vn.lexora.ios`, cài đè trong SideStore và không xóa app cũ nếu cần giữ dữ liệu. Gỡ/xóa ứng dụng có thể xóa SwiftData và media local; sao lưu dữ liệu trước khi gỡ. Pairing file của SideStore cũng có thể cần thay lại sau khi cập nhật/reset iPhone.

SideStore hướng dẫn [cài đặt](https://docs.sidestore.io/docs/installation/install), [điều kiện](https://docs.sidestore.io/docs/installation/prerequisites) và [giới hạn tài khoản](https://docs.sidestore.io/docs/faq.html). Apple mô tả luồng ký và cài ứng dụng development trên thiết bị đã đăng ký trong [tài liệu Xcode](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices).

## Trạng thái kiểm thử hiện tại

- Backend: `python -m pytest tests -q` — **12 passed**, gồm auth/rate limit, idempotency, contract, fallback JSON mode, chunk offsets và giới hạn ví dụ mở rộng; có một cảnh báo deprecation từ OpenTelemetry trong dependency FastAPI.
- Đã smoke test Free Dictionary API thật qua route cho `bank`: HTTP 200, 8 định nghĩa, IPA và URL audio; AI trả `not_configured`. Đây không phải fixture.
- `.env` cục bộ đã có cấu hình APIVN và contact Wikimedia nhưng bị Git ignore. Chưa gửi yêu cầu AI thật tới APIVN và chưa xác minh truy vấn Commons thật.
- Test Swift, UI, XcodeGen, simulator, workflow GitHub và iPhone chưa chạy vì môi trường Windows hiện tại không có toolchain Xcode và chưa có run macOS.
