import PhotosUI
import SwiftUI

/// T08 (V1.3 / AC15): Duo Photo session — invite, accept, each partner captures 1 photo within active session,
/// on-device side-by-side frame composition (zero AI services). Rejects expired sessions cleanly.
public struct DuoPhotoView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var activeSession: DuoSessionItem?
    @State private var promptText = "Đang làm gì đó?"
    @State private var selfPhotoItem: PhotosPickerItem?
    @State private var selfPhotoData: Data?
    @State private var composedPreview: UIImage?
    @State private var statusMessage: String?

    public var body: some View {
        ScrollView {
            VStack(spacing: UsTwoTheme.spacingMD) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Ảnh đôi hôm nay").font(.headline)
                    Text("Một người mời, người kia đồng ý hoặc bỏ qua. Khi cả hai gửi ảnh trong cùng phiên còn hạn (30 phút), ứng dụng tự ghép khung đôi ngay trên máy.")
                        .font(.caption)
                        .foregroundStyle(UsTwoTheme.textSecondary)

                    if let session = activeSession {
                        HStack {
                            Label("Phiên: \(session.status)", systemImage: "clock.badge.checkmark")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("Hết hạn \(session.expiresAt.formatted(date: .omitted, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if env.clock.now > session.expiresAt {
                            Text("Phiên này đã hết hạn. Hãy tạo phiên mới để không ghép nhầm ảnh.")
                                .font(.footnote)
                                .foregroundStyle(UsTwoTheme.statusDanger)
                        } else {
                            PhotosPicker(selection: $selfPhotoItem, matching: .images) {
                                Label("Chọn/Chụp ảnh phần của bạn", systemImage: "camera.fill")
                                    .frame(maxWidth: .infinity, minHeight: UsTwoTheme.minTouchSize)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(UsTwoTheme.accent)
                        }
                    } else {
                        TextField("Gợi ý chủ đề (tùy chọn)", text: $promptText)
                            .padding(10)
                            .background(UsTwoTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        UsTwoPrimaryButton("Mời người ấy chụp Ảnh đôi", systemImage: "rectangle.split.2x1.fill") {
                            Task { await createSession() }
                        }
                    }
                }
                .usTwoCard()

                if let composedPreview {
                    VStack(spacing: 10) {
                        Text("Khung ảnh đôi đã ghép trên máy").font(.headline)
                        Image(uiImage: composedPreview)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                    .usTwoCard()
                }

                if let statusMessage {
                    Text(statusMessage).font(.footnote).foregroundStyle(UsTwoTheme.accent)
                }
            }
            .padding(16)
        }
        .background(UsTwoTheme.background.ignoresSafeArea())
        .navigationTitle("Ảnh đôi mỗi ngày")
        .onChange(of: selfPhotoItem) { _, item in
            guard let item else { return }
            Task { await handlePickedPhoto(item) }
        }
    }

    private func createSession() async {
        guard let cid = env.couple?.id else { return }
        do {
            activeSession = try await env.gateway.createDuoSession(coupleId: cid, prompt: promptText)
            statusMessage = "Đã tạo lời mời Ảnh đôi (có hạn 30 phút)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        guard let couple = env.couple, let session = activeSession,
              env.clock.now <= session.expiresAt,
              let raw = try? await item.loadTransferable(type: Data.self),
              let clean = CameraMediaProcessor.sanitizeAndCompress(imageData: raw) else {
            statusMessage = "Phiên đã hết hạn hoặc ảnh không hợp lệ."
            return
        }
        selfPhotoData = clean.fullJpegData
        do {
            let mediaId = try await env.gateway.reserveAndUploadMedia(
                coupleId: couple.id, kind: "duo", mimeType: "image/jpeg",
                data: clean.fullJpegData, thumbnailData: clean.thumbnailJpegData,
                durationSeconds: nil, isOneTime: false, unlockAt: nil
            )
            let updated = try await env.gateway.submitDuoPhoto(sessionId: session.id, mediaId: mediaId)
            activeSession = updated
            if let composed = CameraMediaProcessor.composeDuoPhoto(
                leftData: clean.fullJpegData,
                rightData: clean.fullJpegData,
                dateCaption: env.clock.now.formatted(date: .abbreviated, time: .omitted)
            ) {
                composedPreview = UIImage(data: composed)
            }
            statusMessage = updated.status == "completed" ? "Cả hai đã chụp xong và ghép ảnh đôi!" : "Đã gửi phần của bạn, đang chờ người ấy."
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
