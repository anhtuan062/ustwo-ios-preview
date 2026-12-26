@preconcurrency import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Subtle editorial photo filters processed 100% on-device with CoreImage (zero network/cost).
public enum PhotoFilterPreset: String, CaseIterable, Identifiable, Sendable {
    case original
    case warmFilm
    case vivid
    case monochrome

    public var id: String { rawValue }

    public var labelVi: String {
        switch self {
        case .original: return "Gốc"
        case .warmFilm: return "Ấm áp"
        case .vivid: return "Trong trẻo"
        case .monochrome: return "Đen trắng"
        }
    }
}

/// Media processing & camera helper:
/// - Strips ALL GPS/EXIF/TIFF sensitive metadata via ImageIO before upload.
/// - Applies optional on-device CoreImage photo looks cleanly before compression.
/// - Normalizes orientation & resizes to balanced JPEG (saves bandwidth/storage cost).
/// - Generates crisp small thumbnail for Album & Widget snapshot.
/// - Composes on-device Duo side-by-side photo frames (zero AI / zero external API).
public enum CameraMediaProcessor {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    public struct ProcessedPhoto: Sendable {
        public let fullJpegData: Data
        public let thumbnailJpegData: Data
        public let width: Int
        public let height: Int
    }

    /// Applies a subtle on-device CoreImage color look to a UIImage (orientation preserved).
    public static func applyFilter(_ preset: PhotoFilterPreset, to image: UIImage) -> UIImage {
        guard preset != .original else { return image }
        let normalized = normalizeOrientation(image, maxDimension: max(image.size.width, image.size.height))
        guard let cgInput = normalized.cgImage else { return image }
        let ciInput = CIImage(cgImage: cgInput)
        let output: CIImage

        switch preset {
        case .original:
            return image
        case .warmFilm:
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = ciInput
            temp.neutral = CIVector(x: 6500, y: 0)
            temp.targetNeutral = CIVector(x: 5600, y: 6)
            let warmed = temp.outputImage ?? ciInput

            let controls = CIFilter.colorControls()
            controls.inputImage = warmed
            controls.saturation = 1.06
            controls.contrast = 1.04
            controls.brightness = 0.015
            output = controls.outputImage ?? warmed
        case .vivid:
            let vib = CIFilter.vibrance()
            vib.inputImage = ciInput
            vib.amount = 0.35
            let vibrant = vib.outputImage ?? ciInput

            let controls = CIFilter.colorControls()
            controls.inputImage = vibrant
            controls.contrast = 1.08
            controls.brightness = 0.02
            output = controls.outputImage ?? vibrant
        case .monochrome:
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = ciInput
            let baseMono = mono.outputImage ?? ciInput

            let controls = CIFilter.colorControls()
            controls.inputImage = baseMono
            controls.contrast = 1.08
            output = controls.outputImage ?? baseMono
        }

        guard let cgOut = sharedCIContext.createCGImage(output, from: ciInput.extent) else {
            return image
        }
        return UIImage(cgImage: cgOut, scale: 1.0, orientation: .up)
    }

    /// Applies filter to raw image data and returns clean JPEG bytes ready for upload.
    public static func applyFilter(_ preset: PhotoFilterPreset, toData imageData: Data) -> Data? {
        guard preset != .original else { return imageData }
        guard let uiImage = UIImage(data: imageData) else { return imageData }
        let filtered = applyFilter(preset, to: uiImage)
        guard let cg = filtered.cgImage else { return imageData }
        return encodeCleanJPEG(cgImage: cg, quality: 0.90) ?? imageData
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

/// Manages live AVCaptureSession with multi-lens hardware zoom (0.5x/1x/2x/3x + smooth pinch up to 6x),
/// tap-to-focus, exposure bias slider, 3-mode flash (off/auto/on), mirrored front selfies, and automatic stop on tab leave.
@MainActor
public final class LiveCameraController: NSObject, ObservableObject {
    public let session = AVCaptureSession()
    @Published public var isAuthorized = false
    @Published public var isCameraHardwareAvailable = false
    @Published public var isUsingFrontCamera = false
    @Published public var flashMode: AVCaptureDevice.FlashMode = .auto
    @Published public var hasUltraWideLens = false
    @Published public var currentDisplayZoom: CGFloat = 1.0
    @Published public var minDisplayZoom: CGFloat = 1.0
    @Published public var maxDisplayZoom: CGFloat = 6.0
    @Published public var exposureBias: Float = 0.0
    @Published public var captureError: String?

    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "com.ustwo.camera.session")
    private var captureContinuation: CheckedContinuation<Data?, Never>?

    public var quickZoomPresets: [CGFloat] {
        if isUsingFrontCamera {
            return [1.0, 2.0]
        }
        if hasUltraWideLens {
            return [0.5, 1.0, 2.0, 3.0]
        }
        return [1.0, 2.0, 3.0]
    }

    public func checkAndStart() async {
        #if targetEnvironment(simulator)
        isCameraHardwareAvailable = false
        isAuthorized = false
        return
        #else
        let hasHardware = Self.selectBestCameraDevice(front: false) != nil
            || Self.selectBestCameraDevice(front: true) != nil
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

    public func cycleFlashMode() {
        switch flashMode {
        case .off: flashMode = .auto
        case .auto: flashMode = .on
        case .on: flashMode = .off
        @unknown default: flashMode = .off
        }
    }

    public func flipCamera() {
        guard isCameraHardwareAvailable else { return }
        isUsingFrontCamera.toggle()
        currentDisplayZoom = 1.0
        exposureBias = 0.0
        configureAndRun()
    }

    /// Sets user-facing zoom level (0.5x on ultra-wide devices, 1.0x standard wide, up to 6.0x).
    public func setDisplayZoom(_ displayZoom: CGFloat, ramp: Bool = false) {
        let clampedDisplay = min(max(minDisplayZoom, displayZoom), maxDisplayZoom)
        currentDisplayZoom = clampedDisplay
        guard isCameraHardwareAvailable else { return }

        sessionQueue.async { [session] in
            guard let input = session.inputs.first as? AVCaptureDeviceInput else { return }
            let device = input.device
            let baseWide = Self.wideBaseZoomFactor(for: device)
            let desiredHardware = clampedDisplay * baseWide
            let maxHW = min(device.activeFormat.videoMaxZoomFactor, baseWide * 8.0)
            let clampedHW = min(max(device.minAvailableVideoZoomFactor, desiredHardware), maxHW)

            do {
                try device.lockForConfiguration()
                if ramp {
                    device.ramp(toVideoZoomFactor: clampedHW, withRate: 8.0)
                } else {
                    device.cancelVideoZoomRamp()
                    device.videoZoomFactor = clampedHW
                }
                device.unlockForConfiguration()
            } catch {
                // Ignore transient hardware configuration lock error
            }
        }
    }

    /// Backward-compatible alias for legacy callers.
    public func setZoom(factor: CGFloat) {
        setDisplayZoom(factor, ramp: true)
    }

    /// Tap-to-focus & auto-expose at a normalized capture device point (0...1, 0...1).
    public func focusAndExpose(at devicePoint: CGPoint) {
        guard isCameraHardwareAvailable else { return }
        exposureBias = 0.0
        sessionQueue.async { [session] in
            guard let input = session.inputs.first as? AVCaptureDeviceInput else { return }
            let device = input.device
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported && device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported && device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .continuousAutoExposure
                }
                device.setExposureTargetBias(0.0)
                device.isSubjectAreaChangeMonitoringEnabled = true
                device.unlockForConfiguration()
            } catch {
                // Ignore if device refuses focus lock
            }
        }
    }

    /// Adjusts exposure brightness smoothly (-2.0 ... +2.0 EV) around the current focus point.
    public func setExposureBias(_ bias: Float) {
        let clamped = min(max(-2.0, bias), 2.0)
        exposureBias = clamped
        guard isCameraHardwareAvailable else { return }
        sessionQueue.async { [session] in
            guard let input = session.inputs.first as? AVCaptureDeviceInput else { return }
            let device = input.device
            let hwBias = min(max(device.minExposureTargetBias, clamped), device.maxExposureTargetBias)
            do {
                try device.lockForConfiguration()
                device.setExposureTargetBias(hwBias)
                device.unlockForConfiguration()
            } catch {
                // Ignore if device refuses exposure lock
            }
        }
    }

    public func capturePhoto() async -> Data? {
        guard isAuthorized,
              isCameraHardwareAvailable,
              session.isRunning,
              let connection = photoOutput.connection(with: .video) else {
            return nil
        }
        if connection.isVideoMirroringSupported {
            connection.isVideoMirrored = isUsingFrontCamera
        }
        return await withCheckedContinuation { cont in
            self.captureContinuation = cont
            let settings = AVCapturePhotoSettings()
            if !isUsingFrontCamera && photoOutput.supportedFlashModes.contains(flashMode) {
                settings.flashMode = flashMode
            }
            photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func configureAndRun() {
        let wantFront = isUsingFrontCamera
        sessionQueue.async { [weak self, session, photoOutput] in
            session.beginConfiguration()
            session.sessionPreset = .photo
            session.inputs.forEach { session.removeInput($0) }

            let device = Self.selectBestCameraDevice(front: wantFront)
            var ultraWide = false
            var maxDisplay: CGFloat = wantFront ? 3.0 : 6.0

            if let device,
               let input = try? AVCaptureDeviceInput(device: device),
               session.canAddInput(input) {
                session.addInput(input)

                let baseWide = Self.wideBaseZoomFactor(for: device)
                ultraWide = (!wantFront && baseWide > 1.05)
                let hwMaxDisplay = device.activeFormat.videoMaxZoomFactor / baseWide
                maxDisplay = min(wantFront ? 3.0 : 6.0, max(2.0, hwMaxDisplay))

                do {
                    try device.lockForConfiguration()
                    // Start cleanly at 1.0x standard wide framing instead of 0.5x ultra-wide
                    device.videoZoomFactor = min(max(device.minAvailableVideoZoomFactor, baseWide), device.activeFormat.videoMaxZoomFactor)
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                    device.unlockForConfiguration()
                } catch {
                    // Ignore initial zoom lock failure
                }
            }
            if session.outputs.isEmpty, session.canAddOutput(photoOutput) {
                session.addOutput(photoOutput)
            }
            session.commitConfiguration()
            if !session.isRunning {
                session.startRunning()
            }

            let minDisplay: CGFloat = ultraWide ? 0.5 : 1.0
            Task { @MainActor [weak self] in
                self?.hasUltraWideLens = ultraWide
                self?.minDisplayZoom = minDisplay
                self?.maxDisplayZoom = maxDisplay
                self?.currentDisplayZoom = 1.0
                self?.exposureBias = 0.0
            }
        }
    }

    nonisolated private static func selectBestCameraDevice(front: Bool) -> AVCaptureDevice? {
        if front {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
        let preferred: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera,
            .builtInWideAngleCamera
        ]
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: preferred,
            mediaType: .video,
            position: .back
        )
        for type in preferred {
            if let match = discovery.devices.first(where: { $0.deviceType == type }) {
                return match
            }
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    nonisolated private static func wideBaseZoomFactor(for device: AVCaptureDevice) -> CGFloat {
        guard device.deviceType == .builtInTripleCamera || device.deviceType == .builtInDualWideCamera else {
            return 1.0
        }
        if let firstSwitch = device.virtualDeviceSwitchOverVideoZoomFactors.first?.doubleValue, firstSwitch >= 1.5 {
            return CGFloat(firstSwitch)
        }
        return 2.0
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
