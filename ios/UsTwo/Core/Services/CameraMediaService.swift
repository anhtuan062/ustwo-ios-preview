import AVFoundation
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Media processing & camera helper:
/// - Strips ALL GPS/EXIF/TIFF sensitive metadata via ImageIO before upload.
/// - Normalizes orientation & resizes to balanced JPEG (saves bandwidth/storage cost).
/// - Generates crisp small thumbnail for Album & Widget snapshot.
/// - Composes on-device Duo side-by-side photo frames (zero AI / zero external API).
public enum CameraMediaProcessor {
    public struct ProcessedPhoto: Sendable {
        public let fullJpegData: Data
        public let thumbnailJpegData: Data
        public let width: Int
        public let height: Int
    }

    /// Normalizes orientation, resizes max edge to `maxDimension`, and writes clean JPEG WITHOUT GPS/EXIF dictionaries.
    public static func sanitizeAndCompress(imageData: Data, maxDimension: CGFloat = 1600, quality: CGFloat = 0.82) -> ProcessedPhoto? {
        guard let uiImage = UIImage(data: imageData) else { return nil }
        let normalized = normalizeOrientation(uiImage, maxDimension: maxDimension)
        guard let cgImage = normalized.cgImage else { return nil }

        guard let cleanFull = encodeCleanJPEG(cgImage: cgImage, quality: quality) else { return nil }
        let thumbImg = normalizeOrientation(normalized, maxDimension: 420)
        let cleanThumb = thumbImg.cgImage.flatMap { encodeCleanJPEG(cgImage: $0, quality: 0.72) } ?? cleanFull

        return ProcessedPhoto(
            fullJpegData: cleanFull,
            thumbnailJpegData: cleanThumb,
            width: cgImage.width,
            height: cgImage.height
        )
    }

    /// On-device Duo photo compositor (V1.3): blends two photos into one warm framed collage.
    public static func composeDuoPhoto(leftData: Data, rightData: Data, dateCaption: String) -> Data? {
        guard let left = UIImage(data: leftData), let right = UIImage(data: rightData) else { return nil }
        let canvasSize = CGSize(width: 1200, height: 900)
        let renderer = UIGraphicsImageRenderer(size: canvasSize)
        let image = renderer.image { ctx in
            UIColor(red: 0.98, green: 0.965, blue: 0.945, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvasSize))

            let leftRect = CGRect(x: 36, y: 40, width: 546, height: 740)
            let rightRect = CGRect(x: 618, y: 40, width: 546, height: 740)

            drawAspectFill(left, in: leftRect, cornerRadius: 24)
            drawAspectFill(right, in: rightRect, cornerRadius: 24)

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .semibold),
                .foregroundColor: UIColor(red: 0.45, green: 0.35, blue: 0.36, alpha: 1)
            ]
            let text = "UsTwo • \(dateCaption)"
            let size = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: (canvasSize.width - size.width) / 2, y: 816), withAttributes: attrs)
        }
        guard let cg = image.cgImage else { return nil }
        return encodeCleanJPEG(cgImage: cg, quality: 0.85)
    }

    private static func drawAspectFill(_ image: UIImage, in rect: CGRect, cornerRadius: CGFloat) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius)
        path.addClip()
        let scale = max(rect.width / max(image.size.width, 1), rect.height / max(image.size.height, 1))
        let scaledSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: rect.midX - scaledSize.width / 2, y: rect.midY - scaledSize.height / 2)
        image.draw(in: CGRect(origin: origin, size: scaledSize))
    }

    private static func normalizeOrientation(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxDimension ? (maxDimension / longest) : 1.0
        let targetSize = CGSize(width: floor(image.size.width * scale), height: floor(image.size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    /// Explicitly omits kCGImagePropertyGPSDictionary, EXIF, and TIFF metadata.
    private static func encodeCleanJPEG(cgImage: CGImage, quality: CGFloat) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality,
            kCGImagePropertyOrientation: 1
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}

/// Manages live AVCaptureSession with automatic stop on tab leave or backgrounding.
@MainActor
public final class LiveCameraController: NSObject, ObservableObject {
    public let session = AVCaptureSession()
    @Published public var isAuthorized = false
    @Published public var isCameraHardwareAvailable = false
    @Published public var isUsingFrontCamera = false
    @Published public var flashMode: AVCaptureDevice.FlashMode = .off
    @Published public var captureError: String?

    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "com.ustwo.camera.session")
    private var captureContinuation: CheckedContinuation<Data?, Never>?

    public func checkAndStart() async {
        #if targetEnvironment(simulator)
        isCameraHardwareAvailable = false
        isAuthorized = false
        return
        #else
        let hasHardware = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
            || AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) != nil
        isCameraHardwareAvailable = hasHardware
        guard hasHardware else {
            isAuthorized = false
            return
        }

        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            isAuthorized = true
            configureAndRun()
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            isAuthorized = granted
            if granted { configureAndRun() }
        default:
            isAuthorized = false
        }
        #endif
    }

    public func stop() {
        sessionQueue.async { [session] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    public func flipCamera() {
        guard isCameraHardwareAvailable else { return }
        isUsingFrontCamera.toggle()
        configureAndRun()
    }

    public func setZoom(factor: CGFloat) {
        guard isCameraHardwareAvailable else { return }
        sessionQueue.async { [session] in
            guard let input = session.inputs.first as? AVCaptureDeviceInput else { return }
            let device = input.device
            let clamped = min(max(1.0, factor), min(device.activeFormat.videoMaxZoomFactor, 5.0))
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = clamped
                device.unlockForConfiguration()
            } catch {
                // Ignore if device refuses zoom lock
            }
        }
    }

    public func capturePhoto() async -> Data? {
        guard isAuthorized,
              isCameraHardwareAvailable,
              session.isRunning,
              photoOutput.connection(with: .video) != nil else {
            return nil
        }
        return await withCheckedContinuation { cont in
            self.captureContinuation = cont
            let settings = AVCapturePhotoSettings()
            if photoOutput.supportedFlashModes.contains(flashMode) {
                settings.flashMode = flashMode
            }
            photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func configureAndRun() {
        let wantFront = isUsingFrontCamera
        sessionQueue.async { [session, photoOutput] in
            session.beginConfiguration()
            session.sessionPreset = .photo
            session.inputs.forEach { session.removeInput($0) }

            let position: AVCaptureDevice.Position = wantFront ? .front : .back
            if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
               let input = try? AVCaptureDeviceInput(device: device),
               session.canAddInput(input) {
                session.addInput(input)
            }
            if session.outputs.isEmpty, session.canAddOutput(photoOutput) {
                session.addOutput(photoOutput)
            }
            session.commitConfiguration()
            if !session.isRunning {
                session.startRunning()
            }
        }
    }
}

extension LiveCameraController: AVCapturePhotoCaptureDelegate {
    nonisolated public func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        Task { @MainActor in
            self.captureContinuation?.resume(returning: data)
            self.captureContinuation = nil
        }
    }
}
