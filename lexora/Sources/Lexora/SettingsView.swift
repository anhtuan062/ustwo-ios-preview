import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @AppStorage(NetworkSettings.baseURLKey) private var baseURLText = ""
    @AppStorage(NetworkSettings.consentKey) private var networkConsent = false
    @AppStorage(NetworkSettings.accentKey) private var accent = "en-US"
    @AppStorage(NetworkSettings.rateKey) private var speechRate = 0.48
    @AppStorage(NetworkSettings.imageSearchKey) private var autoSearchImages = false
    @State private var token = KeychainTokenStore.read() ?? ""
    @State private var connectionStatus: String?
    @State private var isChecking = false
    @State private var cacheBytes: Int64 = 0

    var body: some View {
        NavigationStack {
            Form {
                Section("Dịch vụ bổ sung") {
                    TextField("URL HTTPS của backend", text: $baseURLText)
                        .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                        .accessibilityHint("Ví dụ https://lexora.example.net")
                    SecureField("Token thiết bị", text: $token).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Lưu cấu hình") {
                        UserDefaults.standard.set(baseURLText.trimmingCharacters(in: .whitespacesAndNewlines), forKey: NetworkSettings.baseURLKey)
                        if token.isEmpty { KeychainTokenStore.delete() } else if !KeychainTokenStore.write(token) {
                            connectionStatus = "Không lưu được token vào Keychain."
                            return
                        }
                        connectionStatus = "Đã lưu URL và token trên thiết bị."
                        if NetworkSettings.canCallService {
                            Task { await JobQueueProcessor.resume(context: modelContext) }
                        }
                    }
                    Button { Task { await checkConnection() } } label: {
                        HStack { Text("Kiểm tra kết nối"); if isChecking { Spacer(); ProgressView() } }
                    }
                    .disabled(isChecking || NetworkSettings.baseURL == nil)
                    if let connectionStatus { Text(connectionStatus).font(.footnote).foregroundStyle(.secondary) }
                    Toggle("Cho phép tra cứu qua dịch vụ", isOn: $networkConsent)
                    Text("Khi bật, Lexora gửi văn bản mục hiện tại, loại nội dung và nghĩa bạn đã chọn tới backend do bạn cấu hình. Nhà cung cấp AI có thể xử lý nội dung đó. Khi phát âm có sẵn, Lexora cũng có thể tải audio từ URL từ điển đã lưu. Thư viện, ghi chú riêng và toàn bộ kho từ không được gửi.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("Bạn có thể tiếp tục lưu, tìm, sửa và nghe mục bằng giọng máy khi tắt mạng.")
                        .font(.footnote).foregroundStyle(.secondary)
                } header: { Text("Mạng") }

                Section("Phát âm") {
                    Picker("Giọng tiếng Anh", selection: $accent) {
                        Text("Mỹ (en-US)").tag("en-US")
                        Text("Anh (en-GB)").tag("en-GB")
                    }
                    HStack {
                        Text("Tốc độ")
                        Slider(value: $speechRate, in: 0.35...0.58, step: 0.01)
                            .accessibilityLabel("Tốc độ phát âm")
                    }
                    Button("Nghe thử") { SpeechService.shared.speak("A clear example sentence.") }
                    Text(SpeechService.shared.voiceStatus(for: accent))
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section("Ảnh và dung lượng") {
                    Toggle("Tìm ảnh Commons tự động", isOn: $autoSearchImages)
                    Text("Kết quả ảnh luôn kèm trang nguồn, tác giả và giấy phép để bạn chọn theo đúng nghĩa.")
                        .font(.footnote).foregroundStyle(.secondary)
                    LabeledContent("Cache có thể tải lại", value: ByteCountFormatter.string(fromByteCount: cacheBytes, countStyle: .file))
                    Button("Xóa cache tải lại được", role: .destructive) {
                        do { try ImageStorage.clearReloadableCache(); cacheBytes = 0 }
                        catch { connectionStatus = "Không xóa được cache." }
                    }
                    Text("Ảnh đã lưu cùng mục trong Application Support không bị xóa.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .task { cacheBytes = directorySize(ImageStorage.cacheDirectory) }
            .onChange(of: networkConsent) { _, enabled in
                if enabled { Task { await JobQueueProcessor.resume(context: modelContext) } }
            }
        }
    }

    @MainActor private func checkConnection() async {
        guard let url = NetworkSettings.baseURL else { connectionStatus = "Nhập URL HTTPS hợp lệ."; return }
        isChecking = true
        defer { isChecking = false }
        do {
            let response = try await EnrichmentClient.health(baseURL: url)
            connectionStatus = "Kết nối được · backend \(response.version) · \(response.status)"
        } catch { connectionStatus = "Chưa kết nối được. Kiểm tra backend, HTTPS và tường lửa Windows." }
    }

    private func directorySize(_ url: URL) -> Int64 {
        guard let files = try? FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return files.compactMap { $0 as? URL }.reduce(Int64(0)) { total, file in
            total + Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }
}
