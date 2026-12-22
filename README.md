# Vocab Mini

Vocab Mini là ứng dụng flashcard tiếng Anh bằng Flutter, giao diện Cupertino, chạy ngoại tuyến. Dự án tạo IPA Release không ký bằng GitHub Actions trên macOS; khi cài lên iPhone, SideStore hoặc iLoader ký IPA bằng Apple Account miễn phí của người cài.

| Thuộc tính | Giá trị |
|---|---|
| Tên ứng dụng | Vocab Mini |
| Bundle ID | `com.vocabmini.demo` |
| Phiên bản | `1.0.0` (build `1`) |
| Flutter | Stable `3.50.4` |
| iOS tối thiểu của project | iOS `15.0` |
| Thiết bị mục tiêu | iPhone thật, kiến trúc `arm64` |

## Chức năng

- 10 thẻ từ có từ tiếng Anh, IPA, từ loại, nghĩa, câu ví dụ và bản dịch.
- Chạm thẻ để lật 3D; nút đánh dấu **Đã nhớ** hoặc **Chưa nhớ**.
- Tiến độ, kết quả học và thao tác học lại từ đầu.
- Lưu vị trí và câu trả lời trên thiết bị qua `shared_preferences`.
- Hỗ trợ giao diện sáng/tối theo cài đặt hệ thống, SafeArea và phản hồi rung nhẹ.
- App icon và launch screen riêng. Không có backend, đăng nhập, API hay yêu cầu Internet.

## Chạy và kiểm tra trên Windows 11

Cài Flutter Stable theo [hướng dẫn Flutter cho Windows](https://docs.flutter.dev/get-started/install/windows/mobile). Mở PowerShell mới sau khi thêm `flutter\bin` vào PATH, rồi chạy:

```powershell
flutter --version
flutter doctor -v
flutter pub get
flutter analyze
flutter test
```

Để mở giao diện trên Windows, cần Visual Studio/Build Tools với workload **Desktop development with C++**:

```powershell
flutter devices
flutter run -d windows
```

Hoặc chạy trong Chrome:

```powershell
flutter run -d chrome
```

Có thể chạy thử UI và test Dart trên Windows. Flutter cần Xcode trên macOS để tạo ứng dụng iOS; workflow bên dưới dùng GitHub-hosted macOS runner nên không cần MacBook tại máy phát triển.

## Đưa dự án lên GitHub

Tạo repository **private** trên GitHub để giữ mã nguồn riêng tư. Từ thư mục dự án:

```powershell
git init -b main
git add .
git commit -m "Build Vocab Mini flashcard PoC"
gh repo create vocab-mini-poc --private --source . --remote origin --push
```

Nếu repository đã có sẵn, đặt remote rồi đẩy branch `main`:

```powershell
git remote add origin https://github.com/USER/REPOSITORY.git
git push -u origin main
```

Workflow chỉ cần quyền đọc nội dung repository. Không thêm Apple Account, mật khẩu, chứng thư hay provisioning profile vào repository hoặc GitHub Actions secrets.

## Chạy GitHub Actions

Workflow [`.github/workflows/build-ios.yml`](.github/workflows/build-ios.yml) chạy khi push lên `main` hoặc khi chạy thủ công:

1. Mở tab **Actions** của repository.
2. Chọn **Build unsigned iOS IPA**.
3. Nhấn **Run workflow**, chọn branch `main`, rồi chạy.
4. Mở run mới nhất và đợi các bước analyze, test, build, đóng gói hoàn tất.

Runner dùng macOS 15, Flutter Stable 3.50.4 và Xcode có sẵn trên runner. Project dùng Swift Package Manager do Flutter quản lý; không có `Podfile`. Lệnh build là `flutter build ios --release --no-codesign`. Workflow xác nhận app ở `iphoneos`, có executable `arm64`, đúng bundle ID/version và không có chữ ký/provisioning profile trước khi tạo IPA.

## Tải IPA và kiểm tra checksum

1. Trong trang run thành công, kéo xuống **Artifacts**.
2. Tải `VocabMini-v1.0.0-unsigned-ipa.zip`.
3. Giải nén ZIP artifact. Bên trong có:
   - `VocabMini-v1.0.0-unsigned.ipa`
   - `VocabMini-v1.0.0-unsigned.ipa.sha256`
4. Kiểm tra checksum trên Windows:

```powershell
Get-FileHash .\VocabMini-v1.0.0-unsigned.ipa -Algorithm SHA256
Get-Content .\VocabMini-v1.0.0-unsigned.ipa.sha256
```

Hai giá trị SHA-256 phải giống nhau. IPA là một file ZIP riêng, chứa `Payload/Runner.app/Info.plist`, `Payload/Runner.app/Runner` và các framework cần thiết.

## Cài SideStore lần đầu trên iPhone XS

Hướng dẫn hiện hành của [SideStore](https://docs.sidestore.io/docs/installation/install) có nhóm iOS `18.0+`, vì vậy iOS 18.7.3 thuộc nhóm phiên bản đó. SideStore yêu cầu passcode, Wi-Fi và Apple Account miễn phí. Máy tính chỉ cần cho lần cài đặt đầu. Cài đặt ứng dụng bằng tài khoản miễn phí có thời hạn ký 7 ngày; SideStore cần được refresh trước khi hết hạn. Tài khoản miễn phí giới hạn tối đa 3 ứng dụng đang cài (kể cả SideStore) và 10 App IDs mới mỗi tuần. Xem thêm [prerequisites](https://docs.sidestore.io/docs/installation/prerequisites) và [FAQ](https://docs.sidestore.io/docs/faq).

1. Tải iLoader từ [trang chính thức iloader.app](https://iloader.app/) hoặc [repository chính thức](https://github.com/nab138/iloader). Trang iLoader liệt kê Windows và yêu cầu iTunes/usbmuxd cho kết nối thiết bị.
2. Kết nối iPhone bằng USB, mở khóa và chọn **Trust This Computer** nếu iOS hỏi.
3. Mở iLoader, đăng nhập Apple Account của chính bạn trong iLoader, chọn iPhone và chọn **Install SideStore (Stable)**.
4. Trên iPhone, vào **Settings → General → VPN & Device Management**, chọn Developer App có tên Apple Account của bạn rồi chọn **Trust**.
5. Với iOS 18, vào **Settings → Privacy & Security → Developer Mode**, bật lên và khởi động lại khi iPhone yêu cầu.
6. Cài **LocalDevVPN** từ nguồn được SideStore hướng dẫn, mở và kết nối VPN. SideStore cần LocalDevVPN khi cài, cập nhật hoặc refresh ứng dụng.
7. Mở SideStore và đăng nhập cùng Apple Account đã dùng trong iLoader.
8. Vào **My Apps**, chạm bộ đếm **7 DAYS** bên cạnh SideStore để refresh lần đầu.

## Cài Vocab Mini bằng SideStore

1. Tải ZIP artifact về iPhone qua iCloud Drive, Files/iCloud, hoặc chép file từ máy tính. Giải nén ZIP artifact trong ứng dụng Files để lấy `.ipa`.
2. Kết nối cùng mạng Wi-Fi, bật LocalDevVPN và mở SideStore.
3. Trong **My Apps**, chạm nút **+**, chọn `VocabMini-v1.0.0-unsigned.ipa` trong Files và xác nhận cài.
4. SideStore ký IPA bằng Apple Account miễn phí trên thiết bị. Mở Vocab Mini sau khi quá trình cài hoàn tất.

## Cài IPA bằng iLoader

iLoader cũng hỗ trợ import IPA trực tiếp theo [hướng dẫn chính thức](https://github.com/nab138/iloader#how-to-use): cài iLoader từ nguồn chính thức, kết nối iPhone qua USB, đăng nhập Apple Account trong iLoader, chọn **Import any IPA** và chọn file Vocab Mini. iLoader ký/cài ứng dụng trên thiết bị bằng tài khoản đó. Nếu muốn cài và refresh ngay trên điện thoại, dùng SideStore cùng LocalDevVPN.

## Gia hạn ứng dụng miễn phí

Mở LocalDevVPN và kết nối, sau đó mở SideStore → **My Apps**. Chạm bộ đếm ngày của Vocab Mini để refresh trước khi hạn 7 ngày kết thúc. Nên mở SideStore định kỳ và giữ iPhone kết nối Wi-Fi. Nếu ứng dụng đã hết hạn, refresh/cài lại bằng đúng Apple Account đã dùng để ký.

## Cập nhật phiên bản và chia sẻ IPA

1. Tăng `version` trong `pubspec.yaml`, ví dụ `1.0.1+2`, rồi chạy `flutter pub get`, `flutter analyze` và `flutter test`.
2. Push thay đổi lên `main` hoặc chạy workflow thủ công. Tên IPA và artifact cần đổi theo version mới nếu muốn giữ nhiều bản.
3. Trong SideStore, chọn IPA mới từ **My Apps → +** để cài bản cập nhật với cùng bundle ID `com.vocabmini.demo`. Tránh xóa app cũ nếu cần giữ dữ liệu học.
4. Chia sẻ IPA cùng file `.sha256` cho người nhận. Người nhận tự tải SideStore/iLoader từ nguồn chính thức, cài IPA và dùng Apple Account của họ để ký. Không chia sẻ Apple Account, chứng thư cá nhân hoặc file pairing.

IPA từ workflow là bản **unsigned**. Người nhận phải tự ký khi cài; gửi riêng IPA không làm ứng dụng tự chạy trên iPhone.

## Lỗi thường gặp

- **`flutter` không được nhận diện:** mở PowerShell mới sau khi cập nhật PATH và kiểm tra `flutter --version`.
- **`flutter doctor` báo thiếu Android SDK/license:** dự án PoC này không build Android; có thể bỏ qua nếu Windows, Flutter và network đều hoạt động.
- **Build iOS báo thiếu Xcode:** iOS build phải chạy trên macOS/Xcode; dùng GitHub Actions thay vì chạy lệnh build iOS trên Windows.
- **GitHub Actions không có Artifact:** mở log job và xử lý lỗi ở analyze/test/build; artifact chỉ được upload sau khi IPA vượt kiểm tra cấu trúc.
- **iPhone báo không xác minh được app hoặc app không mở:** kiểm tra Developer Mode, trust Developer App, LocalDevVPN và Apple Account; cài lại IPA qua SideStore/iLoader để ký.
- **SideStore không refresh/cài được:** bật LocalDevVPN và Wi-Fi, kiểm tra hạn ký, pairing file, giới hạn app miễn phí và hướng dẫn [troubleshooting chính thức](https://docs.sidestore.io/docs/troubleshooting.html).
- **Cập nhật làm mất dữ liệu:** xác nhận bundle ID giữ nguyên, cài đè bản mới và không xóa ứng dụng trước khi cập nhật.

## Giới hạn PoC

IPA được build trên macOS GitHub Actions, nhưng môi trường build không có iPhone XS để cài và chạy thử. Vì vậy khả năng cài/chạy trên thiết bị thật cần được xác nhận bằng lần cài SideStore hoặc iLoader thực tế.
