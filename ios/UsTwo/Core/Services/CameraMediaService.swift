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

    public struct ProcessedVideo: Sendable {
        public let mp4Data: Data
        public let thumbnailJpegData: Data
        public let durationSeconds: Double
    }

    /// Source-time selection for C14B. The range remains anchored in the imported
    /// original so a second trim never trims an already-exported preview.
    public struct VideoTrimSelection: Equatable, Sendable {
        public let sourceDuration: Double
        public let maximumDuration: Double
        public private(set) var startTime: Double
        public private(set) var endTime: Double

        public var selectedDuration: Double { max(0, endTime - startTime) }

        public init(sourceDuration: Double, startTime: Double = 0, endTime: Double? = nil, maximumDuration: Double = 15) {
            self.sourceDuration = sourceDuration.isFinite ? max(0, sourceDuration) : 0
            self.maximumDuration = maximumDuration.isFinite ? max(0.2, maximumDuration) : 15
            let maxEnd = min(self.sourceDuration, self.maximumDuration)
            let initialStart = startTime.isFinite ? min(max(0, startTime), max(0, self.sourceDuration - 0.2)) : 0
            let requestedEnd = endTime?.isFinite == true ? endTime! : maxEnd
            let initialEnd = min(
                max(initialStart + min(0.2, self.sourceDuration), requestedEnd),
                min(self.sourceDuration, initialStart + self.maximumDuration)
            )
            self.startTime = initialStart
            self.endTime = max(initialStart, initialEnd)
        }

        public mutating func setStart(_ value: Double) {
            guard sourceDuration > 0.2, value.isFinite else { return }
            let earliestValidStart = max(0, endTime - maximumDuration)
            startTime = min(max(earliestValidStart, value), endTime - 0.2)
        }

        public mutating func setEnd(_ value: Double) {
            guard sourceDuration > 0.2, value.isFinite else { return }
            endTime = min(max(startTime + 0.2, value), sourceDuration, startTime + maximumDuration)
        }

        public mutating func move(by delta: Double) {
            guard delta.isFinite, selectedDuration > 0 else { return }
            let nextStart = min(max(0, startTime + delta), max(0, sourceDuration - selectedDuration))
            startTime = nextStart
            endTime = nextStart + selectedDuration
        }
    }

    /// Detects MP4/QuickTime video bytes by inspecting the ISO Base Media `ftyp` box header (bytes 4..7).
    public static func isMP4VideoData(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        let bytes = Array(data.prefix(12))
        return bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70
    }

    public static func videoDurationSeconds(inputURL: URL) async -> Double? {
        let asset = AVURLAsset(url: inputURL)
        guard let duration = try? await asset.load(.duration),
              let track = (try? await asset.loadTracks(withMediaType: .video))?.first else { return nil }
        let seconds = duration.seconds
        guard seconds.isFinite, seconds > 0 else { return nil }
        guard (try? await track.load(.timeRange)) != nil else { return nil }
        return seconds
    }

    /// Generates distinct, low-resolution timeline frames from the imported source.
    public static func videoTimelineThumbnails(inputURL: URL, count: Int = 10, maximumDimension: CGFloat = 280) async -> [Data] {
        guard count > 0, let duration = await videoDurationSeconds(inputURL: inputURL) else { return [] }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: inputURL))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maximumDimension, height: maximumDimension)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 15)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 15)
        var thumbnails: [Data] = []
        thumbnails.reserveCapacity(count)
        for index in 0..<count {
            let seconds = min(duration - 0.02, duration * (Double(index) + 0.5) / Double(count))
            guard seconds >= 0,
                  let result = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)),
                  let jpeg = UIImage(cgImage: result.image).jpegData(compressionQuality: 0.72) else { continue }
            thumbnails.append(jpeg)
        }
        return thumbnails
    }

    /// Center-crops raw photo bytes to an exact 1:1 square matching the Locket-style square camera viewfinder.
    public static func cropToSquare(imageData: Data, maxDimension: CGFloat = 2160) -> Data? {
        guard let uiImage = UIImage(data: imageData) else { return nil }
        let normalized = normalizeOrientation(uiImage, maxDimension: max(uiImage.size.width, uiImage.size.height))
        let side = min(normalized.size.width, normalized.size.height)
        guard side > 0 else { return nil }
        let outSide = min(side, maxDimension)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: outSide, height: outSide), format: format)
        let squared = renderer.image { _ in
            let scale = outSide / side
            let drawW = normalized.size.width * scale
            let drawH = normalized.size.height * scale
            normalized.draw(in: CGRect(
                x: (outSide - drawW) / 2,
                y: (outSide - drawH) / 2,
                width: drawW,
                height: drawH
            ))
        }
        guard let cg = squared.cgImage else { return nil }
        return encodeCleanJPEG(cgImage: cg, quality: 0.95)
    }

    /// Crops a photo exactly as framed by the user inside a square interactive cropper (`viewportSize x viewportSize`).
    /// Supports both fill (`zoomScale >= 1.0`) and fit (`zoomScale < 1.0`) so uploaded output matches preview 1:1.
    public static func cropSquareInteractive(
        image: UIImage,
        zoomScale: CGFloat,
        offset: CGSize,
        viewportSize: CGFloat,
        outputDimension: CGFloat = 2160
    ) -> Data? {
        guard viewportSize > 0, image.size.width > 0, image.size.height > 0 else { return nil }
        let normalized = normalizeOrientation(image, maxDimension: max(image.size.width, image.size.height))
        let baseScale = max(viewportSize / normalized.size.width, viewportSize / normalized.size.height)
        let fitScale = min(viewportSize / normalized.size.width, viewportSize / normalized.size.height)
        let minZoom = max(0.01, fitScale / baseScale)
        let effectiveScale = baseScale * max(minZoom, zoomScale)
        let ratioToOutput = outputDimension / viewportSize
        let drawW = normalized.size.width * effectiveScale * ratioToOutput
        let drawH = normalized.size.height * effectiveScale * ratioToOutput
        let originX = (outputDimension - drawW) / 2 + offset.width * ratioToOutput
        let originY = (outputDimension - drawH) / 2 + offset.height * ratioToOutput

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: outputDimension, height: outputDimension), format: format)
        let cropped = renderer.image { _ in
            UIColor.black.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: outputDimension, height: outputDimension))
            normalized.draw(in: CGRect(x: originX, y: originY, width: drawW, height: drawH))
        }
        guard let cg = cropped.cgImage else { return nil }
        return encodeCleanJPEG(cgImage: cg, quality: 0.95)
    }

    /// Crops a photo to an arbitrary normalized rectangle `(0...1, 0...1)` in oriented image coordinates (used by Chat freeform cropper).
    public static func cropNormalizedRect(
        imageData: Data,
        normalizedRect: CGRect,
        maxDimension: CGFloat = 3072,
        quality: CGFloat = 0.94
    ) -> Data? {
        guard let uiImage = UIImage(data: imageData) else { return nil }
        let normalized = normalizeOrientation(uiImage, maxDimension: max(uiImage.size.width, uiImage.size.height))
        guard let cg = normalized.cgImage, cg.width > 0, cg.height > 0 else { return nil }

        let clampedX = min(max(normalizedRect.origin.x, 0), 0.98)
        let clampedY = min(max(normalizedRect.origin.y, 0), 0.98)
        let clampedW = min(max(normalizedRect.size.width, 0.02), 1.0 - clampedX)
        let clampedH = min(max(normalizedRect.size.height, 0.02), 1.0 - clampedY)

        let pixelRect = CGRect(
            x: floor(clampedX * CGFloat(cg.width)),
            y: floor(clampedY * CGFloat(cg.height)),
            width: max(1, round(clampedW * CGFloat(cg.width))),
            height: max(1, round(clampedH * CGFloat(cg.height)))
        ).intersection(CGRect(x: 0, y: 0, width: CGFloat(cg.width), height: CGFloat(cg.height)))

        guard pixelRect.width >= 1, pixelRect.height >= 1,
              let croppedCG = cg.cropping(to: pixelRect) else { return nil }

        let longest = max(CGFloat(croppedCG.width), CGFloat(croppedCG.height))
        if longest <= maxDimension {
            return encodeCleanJPEG(cgImage: croppedCG, quality: quality)
        }
        let scale = maxDimension / longest
        let outSize = CGSize(
            width: max(1, floor(CGFloat(croppedCG.width) * scale)),
            height: max(1, floor(CGFloat(croppedCG.height) * scale))
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: outSize, format: format)
        let resized = renderer.image { _ in
            UIImage(cgImage: croppedCG).draw(in: CGRect(origin: .zero, size: outSize))
        }
        guard let finalCG = resized.cgImage else { return nil }
        return encodeCleanJPEG(cgImage: finalCG, quality: quality)
    }

    /// Rotates a photo 90 degrees clockwise at 1x pixel scale without stripping quality or bloating dimensions.
    public static func rotate90Clockwise(imageData: Data, quality: CGFloat = 0.95) -> Data? {
        guard let image = UIImage(data: imageData) else { return nil }
        let normalized = normalizeOrientation(image, maxDimension: max(image.size.width, image.size.height))
        let newSize = CGSize(width: normalized.size.height, height: normalized.size.width)
        guard newSize.width > 0, newSize.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        let rotated = renderer.image { ctx in
            ctx.cgContext.translateBy(x: newSize.width / 2, y: newSize.height / 2)
            ctx.cgContext.rotate(by: .pi / 2)
            normalized.draw(in: CGRect(
                x: -normalized.size.width / 2,
                y: -normalized.size.height / 2,
                width: normalized.size.width,
                height: normalized.size.height
            ))
        }
        guard let cg = rotated.cgImage else { return nil }
        return encodeCleanJPEG(cgImage: cg, quality: quality)
    }

    /// Extracts a crisp JPEG poster frame from an MP4 file URL (square for Moments/Widget, or full natural aspect ratio for Chat).
    public static func extractVideoThumbnailData(
        from fileURL: URL,
        maxDimension: CGFloat = 1440,
        preserveAspectRatio: Bool = false
    ) -> Data? {
        let asset = AVURLAsset(url: fileURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 30)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
        generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        let duration = CMTimeGetSeconds(asset.duration)
        let candidateSeconds: [Double]
        if duration.isFinite, duration > 0 {
            candidateSeconds = [
                min(max(duration * 0.12, 0.08), 0.5),
                min(duration * 0.35, max(duration - 0.01, 0)),
                min(duration * 0.7, max(duration - 0.01, 0)),
                0
            ]
        } else {
            candidateSeconds = [0.1, 0.35, 0]
        }

        for seconds in candidateSeconds where seconds.isFinite && seconds >= 0 {
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            guard let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) else { continue }
            if preserveAspectRatio {
                if let clean = encodeCleanJPEG(cgImage: cgImage, quality: 0.94) {
                    return clean
                }
            }
            let image = UIImage(cgImage: cgImage)
            guard let jpeg = image.jpegData(compressionQuality: 0.95) else { continue }
            if preserveAspectRatio {
                return jpeg
            }
            return cropToSquare(imageData: jpeg, maxDimension: maxDimension) ?? jpeg
        }
        return nil
    }

    /// Extracts a thumbnail from in-memory MP4 bytes by writing a temporary file.
    public static func extractVideoThumbnailData(
        fromMP4Data data: Data,
        maxDimension: CGFloat = 1440,
        preserveAspectRatio: Bool = false
    ) -> Data? {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ustwo_thumb_\(UUID().uuidString).mp4")
        do {
            try data.write(to: tmp, options: .atomic)
            defer { try? FileManager.default.removeItem(at: tmp) }
            return extractVideoThumbnailData(from: tmp, maxDimension: maxDimension, preserveAspectRatio: preserveAspectRatio)
        } catch {
            return nil
        }
    }

    /// Remuxes or transcodes a recorded/library video to maximum-sharpness MP4 (<= 24.5 MB) + crisp 1080px JPEG poster.
    /// Pass `maxDurationSeconds: nil` for unlimited duration (e.g., Chat videos bounded only by file size).
    public static func processVideo(
        inputURL: URL,
        maxDurationSeconds: Double? = 15.0,
        preserveAspectRatio: Bool = false
    ) async -> ProcessedVideo? {
        await processVideo(
            inputURL: inputURL,
            selectedTimeRange: nil,
            maxDurationSeconds: maxDurationSeconds,
            preserveAspectRatio: preserveAspectRatio
        )
    }

    /// Exports an exact source-time range while preserving the source asset for later C14B trims.
    public static func processVideo(
        inputURL: URL,
        selectedTimeRange: CMTimeRange?,
        maxDurationSeconds: Double? = 15.0,
        preserveAspectRatio: Bool = false
    ) async -> ProcessedVideo? {
        let asset = AVURLAsset(url: inputURL)
        guard let durationCM = try? await asset.load(.duration) else { return nil }
        guard let videoTrack = (try? await asset.loadTracks(withMediaType: .video))?.first,
              let naturalSize = try? await videoTrack.load(.naturalSize),
              let preferredTransform = try? await videoTrack.load(.preferredTransform) else { return nil }
        let rawSeconds = CMTimeGetSeconds(durationCM)
        guard rawSeconds.isFinite, rawSeconds >= 0.2 else { return nil }
        let effectiveMaxDuration: Double
        if let maxDurationSeconds {
            guard maxDurationSeconds.isFinite, maxDurationSeconds >= 0.2 else { return nil }
            effectiveMaxDuration = maxDurationSeconds
        } else {
            effectiveMaxDuration = rawSeconds
        }
        let sourceStart = selectedTimeRange.map { CMTimeGetSeconds($0.start) } ?? 0
        let requestedDuration = selectedTimeRange.map { CMTimeGetSeconds($0.duration) } ?? min(rawSeconds, effectiveMaxDuration)
        guard sourceStart.isFinite, requestedDuration.isFinite,
              sourceStart >= 0, requestedDuration >= 0.2,
              requestedDuration <= effectiveMaxDuration + 0.05,
              sourceStart + requestedDuration <= rawSeconds + 0.05 else { return nil }
        let exportStart = min(sourceStart, max(0, rawSeconds - 0.2))
        let clampedSeconds = min(requestedDuration, rawSeconds - exportStart, effectiveMaxDuration)
        guard clampedSeconds >= 0.2 else { return nil }
        let exportRange = CMTimeRange(
            start: CMTime(seconds: exportStart, preferredTimescale: 600),
            duration: CMTime(seconds: clampedSeconds, preferredTimescale: 600)
        )

        // The camera keeps its square crop. Chat media can instead retain the source ratio.
        let orientedBounds = CGRect(origin: .zero, size: naturalSize)
            .applying(preferredTransform)
            .standardized
        guard orientedBounds.width > 0, orientedBounds.height > 0 else { return nil }
        let sourceShortEdge = min(orientedBounds.width, orientedBounds.height)
        let renderSide: CGFloat = sourceShortEdge >= 1440 ? 1440 : 1080
        let scale = renderSide / sourceShortEdge
        let offsetX = (renderSide - orientedBounds.width * scale) / 2
        let offsetY = (renderSide - orientedBounds.height * scale) / 2
        let squareTransform = CGAffineTransform(
            a: preferredTransform.a * scale,
            b: preferredTransform.b * scale,
            c: preferredTransform.c * scale,
            d: preferredTransform.d * scale,
            tx: (preferredTransform.tx - orientedBounds.minX) * scale + offsetX,
            ty: (preferredTransform.ty - orientedBounds.minY) * scale + offsetY
        )
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
        layerInstruction.setTransform(squareTransform, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: durationCM)
        instruction.layerInstructions = [layerInstruction]
        let rawNominalFPS = (try? await videoTrack.load(.nominalFrameRate)) ?? 30
        let safeNominalFPS = (rawNominalFPS.isFinite && rawNominalFPS > 0) ? rawNominalFPS : 30
        let targetFPS = Int32(min(max(Int(safeNominalFPS.rounded()), 30), 60))
        let squareComposition = AVMutableVideoComposition()
        squareComposition.renderSize = CGSize(width: renderSide, height: renderSide)
        squareComposition.frameDuration = CMTime(value: 1, timescale: targetFPS)
        squareComposition.instructions = [instruction]

        let maxBytes = 24_800_000
        let sourceAttributes = try? FileManager.default.attributesOfItem(atPath: inputURL.path)
        let sourceByteCount = (sourceAttributes?[.size] as? NSNumber)?.int64Value ?? 0
        let estimatedSegmentByteCount = sourceByteCount > 0
            ? Double(sourceByteCount) * clampedSeconds / rawSeconds
            : Double.greatestFiniteMagnitude

        let compatible = AVAssetExportSession.exportPresets(compatibleWith: asset)
        var rawPresets: [String] = []
        if preserveAspectRatio && estimatedSegmentByteCount <= Double(maxBytes) {
            // Remux only when the selected range should fit. Oversized sources skip this
            // full-file pass and go straight to a bounded transcode preset.
            rawPresets.append(AVAssetExportPresetPassthrough)
        }
        rawPresets.append(contentsOf: [
            AVAssetExportPresetHEVC3840x2160,
            AVAssetExportPresetHEVC1920x1080,
            AVAssetExportPresetHighestQuality,
            AVAssetExportPreset1920x1080,
            AVAssetExportPreset1280x720,
            AVAssetExportPresetMediumQuality
        ])
        let candidatePresets = rawPresets.filter { compatible.contains($0) }

        for preset in candidatePresets {
            let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("ustwo_vid_\(UUID().uuidString).mp4")
            try? FileManager.default.removeItem(at: outURL)
            guard let exporter = AVAssetExportSession(asset: asset, presetName: preset),
                  exporter.supportedFileTypes.contains(.mp4) else { continue }
            exporter.outputURL = outURL
            exporter.outputFileType = .mp4
            exporter.shouldOptimizeForNetworkUse = true
            exporter.videoComposition = preserveAspectRatio ? nil : squareComposition
            exporter.timeRange = exportRange

            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                exporter.exportAsynchronously {
                    cont.resume()
                }
            }

            let outputAttributes = try? FileManager.default.attributesOfItem(atPath: outURL.path)
            let outputByteCount = (outputAttributes?[.size] as? NSNumber)?.int64Value ?? 0
            guard exporter.status == .completed,
                  outputByteCount > 0,
                  outputByteCount <= Int64(maxBytes),
                  let mp4Data = try? Data(contentsOf: outURL),
                  !mp4Data.isEmpty else {
                try? FileManager.default.removeItem(at: outURL)
                continue
            }

            let thumbData = extractVideoThumbnailData(from: outURL, maxDimension: 1440, preserveAspectRatio: preserveAspectRatio) ?? Data()
            let actualDuration = await videoDurationSeconds(inputURL: outURL) ?? clampedSeconds
            try? FileManager.default.removeItem(at: outURL)
            guard actualDuration.isFinite, actualDuration > 0,
                  actualDuration <= effectiveMaxDuration + 0.25 else { continue }
            return ProcessedVideo(mp4Data: mp4Data, thumbnailJpegData: thumbData, durationSeconds: actualDuration)
        }
        return nil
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
        return encodeCleanJPEG(cgImage: cg, quality: 0.95) ?? imageData
    }

    /// Normalizes orientation, resizes max edge to `maxDimension`, and writes clean JPEG WITHOUT GPS/EXIF dictionaries.
    public static func sanitizeAndCompress(imageData: Data, maxDimension: CGFloat = 2560, quality: CGFloat = 0.93) -> ProcessedPhoto? {
        guard !imageData.isEmpty,
              maxDimension.isFinite, maxDimension >= 1,
              let source = CGImageSourceCreateWithData(imageData as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxDimension.rounded(.down))),
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceShouldCache: false
        ]
        // ImageIO downsamples before decoding the full-resolution bitmap, which keeps
        // large library photos from briefly consuming hundreds of MB on older iPhones.
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        guard let cleanFull = encodeCleanJPEG(cgImage: cgImage, quality: quality) else { return nil }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 720,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceShouldCache: false
        ]
        let cleanThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
            .flatMap { encodeCleanJPEG(cgImage: $0, quality: 0.86) } ?? cleanFull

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
        let canvasSize = CGSize(width: 1800, height: 1350)
        let renderer = UIGraphicsImageRenderer(size: canvasSize)
        let image = renderer.image { ctx in
            UIColor(red: 0.98, green: 0.965, blue: 0.945, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvasSize))

            let leftRect = CGRect(x: 54, y: 60, width: 819, height: 1110)
            let rightRect = CGRect(x: 927, y: 60, width: 819, height: 1110)

            drawAspectFill(left, in: leftRect, cornerRadius: 36)
            drawAspectFill(right, in: rightRect, cornerRadius: 36)

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 42, weight: .semibold),
                .foregroundColor: UIColor(red: 0.45, green: 0.35, blue: 0.36, alpha: 1)
            ]
            let text = "UsTwo • \(dateCaption)"
            let size = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: (canvasSize.width - size.width) / 2, y: 1224), withAttributes: attrs)
        }
        guard let cg = image.cgImage else { return nil }
        return encodeCleanJPEG(cgImage: cg, quality: 0.93)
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
public enum CameraAvailabilityState: Equatable {
    case checking
    case notDetermined
    case authorized
    case denied
    case restricted
    case unavailable
    case interrupted
    case configurationFailed
}

@MainActor
public final class LiveCameraController: NSObject, ObservableObject {
    public let session = AVCaptureSession()
    @Published public var isAuthorized = false
    @Published public var isCameraHardwareAvailable = false
    @Published public var availabilityState: CameraAvailabilityState = .checking
    @Published public var isUsingFrontCamera = false
    @Published public var flashMode: AVCaptureDevice.FlashMode = .auto
    @Published public var hasUltraWideLens = false
    @Published public var currentDisplayZoom: CGFloat = 1.0
    @Published public var minDisplayZoom: CGFloat = 1.0
    @Published public var maxDisplayZoom: CGFloat = 6.0
    @Published public var exposureBias: Float = 0.0
    @Published public var minExposureBias: Float = -2.0
    @Published public var maxExposureBias: Float = 2.0
    @Published public var captureError: String?
    @Published public var isRecordingVideo = false
    @Published public var isStartingVideo = false
    @Published public var isCapturingPhoto = false
    @Published public var isSwitchingCamera = false
    @Published public var videoRecordingSeconds: Double = 0

    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let sessionQueue = DispatchQueue(label: "com.ustwo.camera.session")
    private var captureContinuation: CheckedContinuation<Data?, Never>?
    private var videoContinuation: CheckedContinuation<URL?, Never>?
    private var videoTimer: Timer?
    private var videoRecordingStart: Date?
    private var videoStopRequested = false
    private var sessionObservers: [NSObjectProtocol] = []
    public var maxVideoDurationSeconds: Double = 15.0

    public override init() {
        super.init()
        isUsingFrontCamera = UserDefaults.standard.bool(forKey: "ustwo.camera.useFrontCamera")
        sessionObservers.append(NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification,
            object: session,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.captureError = (notification.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription
                    ?? "Máy ảnh vừa gặp lỗi. Hãy thử mở lại máy ảnh."
                self.availabilityState = .configurationFailed
            }
        })
        sessionObservers.append(NotificationCenter.default.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.availabilityState = .interrupted
            }
        })
        sessionObservers.append(NotificationCenter.default.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.captureError = nil
                self.availabilityState = .authorized
                if !self.session.isRunning { self.configureAndRun() }
            }
        })
    }

    public var isCameraReady: Bool {
        isAuthorized && isCameraHardwareAvailable && availabilityState == .authorized && captureError == nil && session.isRunning
    }

    deinit {
        sessionObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    public var quickZoomPresets: [CGFloat] {
        var presets: [CGFloat] = []
        if minDisplayZoom <= 0.55 { presets.append(0.5) }
        if minDisplayZoom <= 1.0 && maxDisplayZoom >= 1.0 { presets.append(1.0) }
        if maxDisplayZoom >= 2.0 { presets.append(2.0) }
        if maxDisplayZoom >= 3.0 { presets.append(3.0) }
        return presets.isEmpty ? [1.0] : presets
    }

    public func checkAndStart() async {
        availabilityState = .checking
        captureError = nil
        #if targetEnvironment(simulator)
        isCameraHardwareAvailable = false
        isAuthorized = false
        availabilityState = .unavailable
        return
        #else
        let hasHardware = Self.selectBestCameraDevice(front: false) != nil
            || Self.selectBestCameraDevice(front: true) != nil
        isCameraHardwareAvailable = hasHardware
        guard hasHardware else {
            isAuthorized = false
            availabilityState = .unavailable
            return
        }
        if Self.selectBestCameraDevice(front: isUsingFrontCamera) == nil {
            isUsingFrontCamera = Self.selectBestCameraDevice(front: false) == nil
            UserDefaults.standard.set(isUsingFrontCamera, forKey: "ustwo.camera.useFrontCamera")
        }

        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            isAuthorized = true
            availabilityState = .authorized
            if isUsingFrontCamera && flashMode == .auto { flashMode = .off }
            configureAndRun()
        case .notDetermined:
            availabilityState = .notDetermined
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            isAuthorized = granted
            if granted {
                availabilityState = .authorized
                if isUsingFrontCamera && flashMode == .auto { flashMode = .off }
                configureAndRun()
            } else {
                availabilityState = .denied
            }
        case .denied:
            isAuthorized = false
            availabilityState = .denied
        case .restricted:
            isAuthorized = false
            availabilityState = .restricted
        @unknown default:
            isAuthorized = false
            availabilityState = .unavailable
        }
        #endif
    }

    public func stop() {
        videoTimer?.invalidate()
        videoTimer = nil
        if isStartingVideo || isRecordingVideo { videoStopRequested = true }
        sessionQueue.async { [session, movieOutput] in
            if movieOutput.isRecording {
                movieOutput.stopRecording()
            }
            if session.isRunning {
                session.stopRunning()
            }
        }
    }

    public func cycleFlashMode() {
        if isUsingFrontCamera {
            flashMode = flashMode == .on ? .off : .on
            return
        }
        switch flashMode {
        case .off: flashMode = .auto
        case .auto: flashMode = .on
        case .on: flashMode = .off
        @unknown default: flashMode = .off
        }
    }

    public func flipCamera() {
        guard isCameraHardwareAvailable,
              !isSwitchingCamera,
              !isStartingVideo,
              !isRecordingVideo,
              !isCapturingPhoto,
              captureContinuation == nil else { return }
        let nextFront = !isUsingFrontCamera
        guard let nextDevice = Self.selectBestCameraDevice(front: nextFront),
              (try? AVCaptureDeviceInput(device: nextDevice)) != nil else { return }
        isUsingFrontCamera = nextFront
        if nextFront && flashMode == .auto { flashMode = .off }
        UserDefaults.standard.set(nextFront, forKey: "ustwo.camera.useFrontCamera")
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
            guard let input = Self.activeVideoInput(in: session) else { return }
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
            guard let input = Self.activeVideoInput(in: session) else { return }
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
        let clamped = min(max(minExposureBias, bias), maxExposureBias)
        exposureBias = clamped
        guard isCameraHardwareAvailable else { return }
        sessionQueue.async { [session] in
            guard let input = Self.activeVideoInput(in: session) else { return }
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
              !isCapturingPhoto,
              captureContinuation == nil,
              let connection = photoOutput.connection(with: .video) else {
            return nil
        }
        if connection.isVideoMirroringSupported {
            connection.isVideoMirrored = isUsingFrontCamera
        }
        isCapturingPhoto = true
        return await withCheckedContinuation { cont in
            self.captureContinuation = cont
            let settings = AVCapturePhotoSettings()
            settings.photoQualityPrioritization = photoOutput.maxPhotoQualityPrioritization
            if !isUsingFrontCamera && photoOutput.supportedFlashModes.contains(flashMode) {
                settings.flashMode = flashMode
            }
            photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    public func startVideoRecording() async -> URL? {
        guard isAuthorized, isCameraHardwareAvailable, session.isRunning,
              !isRecordingVideo, !isStartingVideo, videoContinuation == nil else {
            return nil
        }
        videoStopRequested = false
        isStartingVideo = true
        // Request microphone permission gracefully if undetermined (falls back to video-only if denied)
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
        guard isStartingVideo, !videoStopRequested else {
            isStartingVideo = false
            return nil
        }
        let hasAudioPermission = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ustwo_rec_\(UUID().uuidString.lowercased()).mov")
        try? FileManager.default.removeItem(at: tempURL)

        isRecordingVideo = false
        videoRecordingSeconds = 0
        videoTimer?.invalidate()
        videoTimer = nil

        let wantFront = isUsingFrontCamera
        let maxSec = maxVideoDurationSeconds
        return await withCheckedContinuation { cont in
            self.videoContinuation = cont
            sessionQueue.async { [session, movieOutput] in
                // Attach microphone input dynamically if permitted and not yet attached
                if hasAudioPermission {
                    let hasAudioInput = session.inputs.contains { ($0 as? AVCaptureDeviceInput)?.device.hasMediaType(.audio) == true }
                    if !hasAudioInput, let audioDev = AVCaptureDevice.default(for: .audio),
                       let audioIn = try? AVCaptureDeviceInput(device: audioDev) {
                        session.beginConfiguration()
                        if session.canAddInput(audioIn) {
                            session.addInput(audioIn)
                        }
                        session.commitConfiguration()
                    }
                }
                if let conn = movieOutput.connection(with: .video) {
                    if conn.isVideoMirroringSupported {
                        conn.isVideoMirrored = wantFront
                    }
                    if conn.isVideoStabilizationSupported {
                        conn.preferredVideoStabilizationMode = .cinematic
                    }
                    // Record native hardware HEVC (H.265) for 2x sharpness per MB -> enables zero-loss Passthrough MP4 export!
                    if movieOutput.availableVideoCodecTypes.contains(.hevc) {
                        movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: conn)
                    }
                }
                movieOutput.maxRecordedDuration = CMTime(seconds: maxSec, preferredTimescale: 600)
                movieOutput.startRecording(to: tempURL, recordingDelegate: self)
            }
        }
    }

    public func stopVideoRecording() {
        videoStopRequested = true
        videoTimer?.invalidate()
        videoTimer = nil
        sessionQueue.async { [movieOutput] in
            if movieOutput.isRecording {
                movieOutput.stopRecording()
            }
        }
    }

    private func recordingDidStart() {
        guard !videoStopRequested else {
            sessionQueue.async { [movieOutput] in
                if movieOutput.isRecording { movieOutput.stopRecording() }
            }
            return
        }
        isStartingVideo = false
        isRecordingVideo = true
        videoRecordingSeconds = 0
        videoRecordingStart = Date()
        videoTimer?.invalidate()
        videoTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecordingVideo, let start = self.videoRecordingStart else { return }
                let elapsed = Date().timeIntervalSince(start)
                self.videoRecordingSeconds = min(elapsed, self.maxVideoDurationSeconds)
                if elapsed >= self.maxVideoDurationSeconds { self.stopVideoRecording() }
            }
        }
    }

    private func configureAndRun() {
        let wantFront = isUsingFrontCamera
        isSwitchingCamera = true
        captureError = nil
        sessionQueue.async { [weak self, session, photoOutput, movieOutput] in
            session.beginConfiguration()
            if session.canSetSessionPreset(.hd1920x1080) {
                session.sessionPreset = .hd1920x1080
            } else {
                session.sessionPreset = .high
            }
            session.inputs.forEach { session.removeInput($0) }

            guard let device = Self.selectBestCameraDevice(front: wantFront),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else {
                session.commitConfiguration()
                Task { @MainActor [weak self] in
                    self?.isCameraHardwareAvailable = false
                    self?.availabilityState = .configurationFailed
                    self?.captureError = "Không thể khởi động máy ảnh trên thiết bị này."
                    self?.isSwitchingCamera = false
                }
                return
            }
            session.addInput(input)
            var ultraWide = false
            var maxDisplay: CGFloat = wantFront ? 3.0 : 6.0
            var minExposure: Float = -2.0
            var maxExposure: Float = 2.0

            let baseWide = Self.wideBaseZoomFactor(for: device)
            ultraWide = (!wantFront && baseWide > 1.05)
            let hwMaxDisplay = device.activeFormat.videoMaxZoomFactor / baseWide
            maxDisplay = min(wantFront ? 3.0 : 6.0, max(1.0, hwMaxDisplay))
            minExposure = device.minExposureTargetBias
            maxExposure = device.maxExposureTargetBias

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
                if device.isLowLightBoostSupported {
                    device.automaticallyEnablesLowLightBoostWhenAvailable = true
                }
                device.unlockForConfiguration()
            } catch {
                // Initial zoom or focus setup is best-effort; the session can still show video.
            }
            if !session.outputs.contains(photoOutput), session.canAddOutput(photoOutput) {
                session.addOutput(photoOutput)
                photoOutput.maxPhotoQualityPrioritization = .quality
            }
            if !session.outputs.contains(movieOutput), session.canAddOutput(movieOutput) {
                session.addOutput(movieOutput)
            }
            session.commitConfiguration()
            if !session.isRunning {
                session.startRunning()
            }
            let didStart = session.isRunning

            let minDisplay: CGFloat = ultraWide ? 0.5 : 1.0
            Task { @MainActor [weak self] in
                guard didStart else {
                    self?.availabilityState = .configurationFailed
                    self?.captureError = "Máy ảnh không thể khởi động. Hãy thử lại hoặc chọn từ thư viện."
                    self?.isSwitchingCamera = false
                    return
                }
                self?.hasUltraWideLens = ultraWide
                self?.minDisplayZoom = minDisplay
                self?.maxDisplayZoom = maxDisplay
                self?.currentDisplayZoom = 1.0
                self?.exposureBias = 0.0
                self?.minExposureBias = minExposure
                self?.maxExposureBias = maxExposure
                self?.availabilityState = .authorized
                self?.isSwitchingCamera = false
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

    nonisolated private static func activeVideoInput(in session: AVCaptureSession) -> AVCaptureDeviceInput? {
        session.inputs
            .compactMap { $0 as? AVCaptureDeviceInput }
            .first { $0.device.hasMediaType(.video) }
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
            self.isCapturingPhoto = false
        }
    }
}

extension LiveCameraController: AVCaptureFileOutputRecordingDelegate {
    nonisolated public func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        Task { @MainActor in self.recordingDidStart() }
    }

    nonisolated public func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        let hasFile = FileManager.default.fileExists(atPath: outputFileURL.path)
        // Note: hitting maxRecordedDuration reports AVErrorMaximumDurationReached even though the file is valid
        let isMaxDurationStop = (error as NSError?)?.code == AVError.maximumDurationReached.rawValue
        let validURL: URL? = (hasFile && (error == nil || isMaxDurationStop)) ? outputFileURL : nil
        Task { @MainActor in
            self.videoTimer?.invalidate()
            self.videoTimer = nil
            self.isStartingVideo = false
            self.isRecordingVideo = false
            self.videoRecordingSeconds = 0
            self.videoRecordingStart = nil
            self.videoStopRequested = false
            self.videoContinuation?.resume(returning: validURL)
            self.videoContinuation = nil
        }
    }
}
