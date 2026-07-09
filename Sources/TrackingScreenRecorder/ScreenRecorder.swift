import AVFoundation
import ScreenCaptureKit
import CoreVideo
import CoreGraphics
import Accelerate
import AppKit
import ApplicationServices

func log(_ msg: String) {
    print("[Recorder] \(msg)")
    fflush(stdout)
}

final class ScreenRecorder: @unchecked Sendable {
    private let lock = NSLock()

    private var _stream: SCStream?
    private var _assetWriter: AVAssetWriter?
    private var _videoInput: AVAssetWriterInput?
    private var _streamOutput: StreamOutput?
    private var _firstSampleTime: CMTime?
    private var _previousPresentationTime: CMTime?
    private var _lastAdjustedTime: CMTime?
    private var _isRecording = false
    private var _frameCount: Int = 0

    private var _outputWidth: Int = 0
    private var _outputHeight: Int = 0
    private var _cursorMode: CursorMode = .drawn
    private var _cursorImage: CGImage?
    private var _cursorHotspot: CGPoint = .zero
    private var _bounceStartTime: CFTimeInterval = 0
    private let _bounceDuration: CFTimeInterval = 0.25
    private let _bounceAmplitude: CGFloat = 0.07

    var cropRegionProvider: (() -> (region: CropRegion, cursorScreenPos: CGPoint))?

    func triggerBounce() {
        lock.lock()
        _bounceStartTime = CACurrentMediaTime()
        lock.unlock()
    }

    var currentBounceScale: CGFloat {
        lock.lock()
        let elapsed = CACurrentMediaTime() - _bounceStartTime
        lock.unlock()
        guard elapsed < _bounceDuration else { return 1.0 }
        let t = elapsed / _bounceDuration
        return 1.0 - _bounceAmplitude * sin(.pi * t)
    }

    private static var accessibilityChecked = false
    private static var accessibilityEnabled = false

    func updateCursorCache(at screenPos: CGPoint) {
        let cursor = Self.cursorForElement(at: screenPos)
        let img = cursor.image
        let hs = cursor.hotSpot
        lock.lock()
        _cursorImage = img.cgImage(forProposedRect: nil, context: nil, hints: nil)
        _cursorHotspot = hs
        lock.unlock()
    }

    private static func cursorForElement(at screenPos: CGPoint) -> NSCursor {
        if !accessibilityChecked {
            accessibilityChecked = true
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary
            accessibilityEnabled = AXIsProcessTrustedWithOptions(opts)
            log("Accessibility trusted: \(accessibilityEnabled)")
        }

        guard accessibilityEnabled else { return .arrow }

        let systemWide = AXUIElementCreateSystemWide()
        var element: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(systemWide, Float(screenPos.x), Float(screenPos.y), &element)

        guard err == .success, let element else { return .arrow }

        var roleVal: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleVal)
        guard let role = roleVal as? String else { return .arrow }

        switch role {
        case kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole:
            return .iBeam
        case "AXLink":
            return .pointingHand
        case kAXSplitterRole:
            return .resizeLeftRight
        default:
            return .arrow
        }
    }

    var isRecording: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isRecording
    }

    static func checkPermission() throws {
        let prefilled = CGPreflightScreenCaptureAccess()
        log("Permission preflight: \(prefilled)")
        if !prefilled {
            let granted = CGRequestScreenCaptureAccess()
            if !granted {
                throw RecorderError.permissionDenied
            }
        }
    }

    func startRecording(
        cursorMode: CursorMode,
        saveDirectory: URL,
        outputWidth: Int,
        outputHeight: Int
    ) async throws {
        lock.lock()
        guard !_isRecording else { lock.unlock(); return }
        lock.unlock()

        if cursorMode != .none {
            updateCursorCache(at: NSPoint.zero)
        }

        try Self.checkPermission()

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw RecorderError.permissionDenied
        }

        guard let display = content.displays.first else { throw RecorderError.noDisplay }

        let excludedApps = content.applications.filter {
            $0.bundleIdentifier == Bundle.main.bundleIdentifier
        }
        let filter = SCContentFilter(display: display, excludingApplications: excludedApps, exceptingWindows: [])

        let screenW = Int(display.width)
        let screenH = Int(display.height)

        log("Screen: \(screenW)x\(screenH), Output: \(outputWidth)x\(outputHeight)")

        let config = SCStreamConfiguration()
        config.width = screenW
        config.height = screenH
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.minimumFrameInterval = CMTime(value: 1, timescale: 90)
        config.queueDepth = 6
        config.showsCursor = (cursorMode == .system)
        config.colorSpaceName = CGColorSpace.sRGB

        let newStream = SCStream(filter: filter, configuration: config, delegate: nil)

        let queue = DispatchQueue(label: "com.cursorshot.capture", qos: .userInitiated)
        let output = StreamOutput()
        try newStream.addStreamOutput(output, type: .screen, sampleHandlerQueue: queue)

        let outputURL = makeOutputURL(saveDirectory: saveDirectory)
        log("Output: \(outputURL.path)")

        let writer = try AVAssetWriter(url: outputURL, fileType: .mp4)

        guard let assistant = AVOutputSettingsAssistant(preset: .preset3840x2160) else {
            throw RecorderError.writeFailed
        }
        assistant.sourceVideoFormat = try CMVideoFormatDescription(
            videoCodecType: .h264,
            width: outputWidth,
            height: outputHeight
        )

        guard var videoSettings = assistant.videoSettings else {
            throw RecorderError.writeFailed
        }
        videoSettings[AVVideoWidthKey] = outputWidth
        videoSettings[AVVideoHeightKey] = outputHeight
        videoSettings[AVVideoColorPropertiesKey] = [
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ]
        var compressionProperties = videoSettings[AVVideoCompressionPropertiesKey] as? [String: Any] ?? [:]
        compressionProperties[AVVideoAverageBitRateKey] = 20_000_000
        compressionProperties[AVVideoMaxKeyFrameIntervalKey] = 90
        compressionProperties[AVVideoAllowFrameReorderingKey] = false
        videoSettings[AVVideoCompressionPropertiesKey] = compressionProperties as NSDictionary

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = true

        guard writer.canAdd(input) else { throw RecorderError.writeFailed }
        writer.add(input)

        guard writer.startWriting() else {
            log("startWriting FAILED: \(writer.error?.localizedDescription ?? "?")")
            throw writer.error ?? RecorderError.writeFailed
        }
        log("startWriting OK, status: \(writer.status.rawValue)")

        output.recorder = self

        lock.lock()
        _stream = newStream
        _assetWriter = writer
        _videoInput = input
        _streamOutput = output
        _firstSampleTime = nil
        _previousPresentationTime = nil
        _lastAdjustedTime = nil
        _outputWidth = outputWidth
        _outputHeight = outputHeight
        _cursorMode = cursorMode
        _frameCount = 0
        _isRecording = true
        lock.unlock()

        try await newStream.startCapture()
        log("startCapture OK")
    }

    func stopRecording() async {
        lock.lock()
        guard _isRecording else { lock.unlock(); return }
        let stream = _stream
        let writer = _assetWriter
        let input = _videoInput
        let frameCount = _frameCount
        _stream = nil
        _assetWriter = nil
        _videoInput = nil
        _streamOutput = nil
        _firstSampleTime = nil
        _previousPresentationTime = nil
        _isRecording = false
        lock.unlock()

        log("Stopping: \(frameCount) frames")
        try? await stream?.stopCapture()

        input?.markAsFinished()
        await writer?.finishWriting()

        if let url = writer?.outputURL {
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
            log("Done: \(size) bytes, status: \(writer?.status.rawValue ?? -1)")
            if writer?.status == .failed {
                log("Writer error: \(writer?.error?.localizedDescription ?? "unknown")")
            }
        }
    }

    fileprivate func handleFrame(_ sampleBuffer: CMSampleBuffer) {
        lock.lock()
        let input = _videoInput
        let outW = _outputWidth
        let outH = _outputHeight
        let cursorMode = _cursorMode
        guard _isRecording else { lock.unlock(); return }
        lock.unlock()

        guard sampleBuffer.isValid else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let first = attachments.first,
              let status = first[.status] as? Int,
              status == SCFrameStatus.complete.rawValue else { return }
        guard input?.isReadyForMoreMediaData == true else { return }
        guard let srcPixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        guard outW > 0, outH > 0 else { return }

        let screenW = CVPixelBufferGetWidth(srcPixelBuffer)
        let screenH = CVPixelBufferGetHeight(srcPixelBuffer)
        let srcBytesPerRow = CVPixelBufferGetBytesPerRow(srcPixelBuffer)

        let (cropRegion, cursorScreenPos) = cropRegionProvider?() ?? (CropRegion(rect: CGRect(x: 0, y: 0, width: screenW, height: screenH)), CGPoint(x: screenW / 2, y: screenH / 2))
        let cropRect = cropRegion.rect
        let screenClip = cropRegion.screenClip

        let isLetterboxed = cropRect.origin.x < 0 || cropRect.origin.y < 0 ||
            cropRect.maxX > CGFloat(screenW) || cropRect.maxY > CGFloat(screenH)

        let croppedBuffer: CVPixelBuffer
        if isLetterboxed {
            croppedBuffer = cropAndLetterbox(
                srcPixelBuffer,
                fullCrop: cropRect, screenClip: screenClip,
                screenW: screenW, screenH: screenH,
                srcBytesPerRow: srcBytesPerRow,
                dstW: outW, dstH: outH
            )
        } else {
            let cropX = max(0, Int(cropRect.origin.x))
            let cropY = max(0, Int(cropRect.origin.y))
            let cropSrcW = min(Int(cropRect.width), screenW - cropX)
            let cropSrcH = min(Int(cropRect.height), screenH - cropY)

            guard cropSrcW > 0, cropSrcH > 0 else { return }

            croppedBuffer = cropPixelBuffer(
                srcPixelBuffer,
                cropX: cropX, cropY: cropY,
                cropW: cropSrcW, cropH: cropSrcH,
                screenW: screenW, screenH: screenH,
                srcBytesPerRow: srcBytesPerRow,
                dstW: outW, dstH: outH
            )
        }

        if cursorMode == .drawn {
            drawCursor(into: croppedBuffer, at: cursorScreenPos, cropOrigin: cropRect.origin, cropSize: cropRect.size, outputW: outW, outputH: outH)
        }

        let presentationTime = sampleBuffer.presentationTimeStamp

        lock.lock()
        guard _isRecording else { lock.unlock(); return }
        if _firstSampleTime == nil {
            _firstSampleTime = presentationTime
            _previousPresentationTime = presentationTime
            _assetWriter?.startSession(atSourceTime: .zero)
            log("startSession at .zero")
        }
        let adjustedTime = CMTime(
            value: presentationTime.value - _firstSampleTime!.value,
            timescale: presentationTime.timescale
        )
        let duration: CMTime
        if let prev = _previousPresentationTime {
            let diff = presentationTime.value - prev.value
            duration = CMTime(value: max(diff, 1), timescale: presentationTime.timescale)
        } else {
            duration = CMTime(value: 1, timescale: presentationTime.timescale)
        }
        _previousPresentationTime = presentationTime
        _lastAdjustedTime = adjustedTime
        _frameCount += 1
        let fc = _frameCount
        _streamOutput?.lastPresentationTime = adjustedTime
        lock.unlock()

        var formatDescription: CMFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: croppedBuffer,
            formatDescriptionOut: &formatDescription
        )
        guard let format = formatDescription else { return }

        var timingInfo = CMSampleTimingInfo(
            duration: duration,
            presentationTimeStamp: adjustedTime,
            decodeTimeStamp: adjustedTime
        )

        var newSampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: croppedBuffer,
            formatDescription: format,
            sampleTiming: &timingInfo,
            sampleBufferOut: &newSampleBuffer
        )

        guard let outputBuffer = newSampleBuffer else { return }
        lock.lock()
        guard _isRecording else { lock.unlock(); return }
        let ok = input?.append(outputBuffer) ?? false
        lock.unlock()
        if !ok { log("append FAILED at frame \(fc)") }
        if fc <= 3 || fc % 30 == 0 {
            log("Frame \(fc): time=\(adjustedTime.value)/\(adjustedTime.timescale)")
        }
    }

    private func drawCursor(
        into pixelBuffer: CVPixelBuffer,
        at cursorScreenPos: CGPoint,
        cropOrigin: CGPoint,
        cropSize: CGSize,
        outputW: Int,
        outputH: Int
    ) {
        lock.lock()
        let cgCursor = _cursorImage
        let hotspot = _cursorHotspot
        lock.unlock()
        guard let cgCursor else { return }

        let scaleX = CGFloat(outputW) / cropSize.width
        let scaleY = CGFloat(outputH) / cropSize.height

        let cursorInOutput = CGPoint(
            x: (cursorScreenPos.x - cropOrigin.x) * scaleX,
            y: (cursorScreenPos.y - cropOrigin.y) * scaleY
        )

        let drawX = cursorInOutput.x - hotspot.x * scaleX
        let drawY = cursorInOutput.y - hotspot.y * scaleY
        let drawW = CGFloat(cgCursor.width) * scaleX
        let drawH = CGFloat(cgCursor.height) * scaleY

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        let bpr = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)

        guard let ctx = CGContext(
            data: base,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bpr,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return }

        ctx.draw(cgCursor, in: CGRect(x: drawX, y: CGFloat(h) - drawY - drawH, width: drawW, height: drawH))
    }

    private func cropAndLetterbox(
        _ buffer: CVPixelBuffer,
        fullCrop: CGRect,
        screenClip: CGRect,
        screenW: Int, screenH: Int,
        srcBytesPerRow: Int,
        dstW: Int, dstH: Int
    ) -> CVPixelBuffer {
        let bytesPerPixel = 4
        let attrs: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]

        var outputBuffer: CVPixelBuffer?
        CVPixelBufferCreate(
            kCFAllocatorDefault, dstW, dstH,
            kCVPixelFormatType_32BGRA, attrs as CFDictionary,
            &outputBuffer
        )
        guard let output = outputBuffer else { return buffer }

        CVPixelBufferLockBaseAddress(output, [])

        guard let outBase = CVPixelBufferGetBaseAddress(output) else {
            CVPixelBufferUnlockBaseAddress(output, [])
            return buffer
        }
        let outBytesPerRow = CVPixelBufferGetBytesPerRow(output)

        // Fill output with black
        for row in 0..<dstH {
            memset(outBase.advanced(by: row * outBytesPerRow), 0, dstW * bytesPerPixel)
        }

        // Map screenClip to output coordinates
        let scaleX = CGFloat(dstW) / fullCrop.width
        let scaleY = CGFloat(dstH) / fullCrop.height

        let outClipX = Int((screenClip.origin.x - fullCrop.origin.x) * scaleX)
        let outClipY = Int((screenClip.origin.y - fullCrop.origin.y) * scaleY)
        let outClipW = Int(screenClip.width * scaleX)
        let outClipH = Int(screenClip.height * scaleY)

        // Clamp to output bounds
        let safeOutX = max(0, outClipX)
        let safeOutY = max(0, outClipY)
        let safeOutW = min(outClipW, dstW - safeOutX)
        let safeOutH = min(outClipH, dstH - safeOutY)

        guard safeOutW > 0, safeOutH > 0 else {
            CVPixelBufferUnlockBaseAddress(output, [])
            return output
        }

        // Map back to source coordinates for the valid clip region
        let srcClipX = Int(screenClip.origin.x)
        let srcClipY = Int(screenClip.origin.y)
        let srcClipW = Int(screenClip.width)
        let srcClipH = Int(screenClip.height)

        // Clamp source to screen bounds
        let safeSrcX = max(0, srcClipX)
        let safeSrcY = max(0, srcClipY)
        let safeSrcW = min(srcClipW, screenW - safeSrcX)
        let safeSrcH = min(srcClipH, screenH - safeSrcY)

        guard safeSrcW > 0, safeSrcH > 0 else {
            CVPixelBufferUnlockBaseAddress(output, [])
            return output
        }

        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        guard let srcBase = CVPixelBufferGetBaseAddress(buffer) else {
            CVPixelBufferUnlockBaseAddress(output, [])
            return output
        }

        // Scale and copy source content to output
        // We need to handle the mapping between source pixels and output pixels
        let srcRowStride = safeSrcH > 0 ? safeSrcH : 1
        let dstRowStride = safeOutH > 0 ? safeOutH : 1

        // Simple bilinear-ish: copy row by row with horizontal scaling
        for outRow in 0..<safeOutH {
            let srcRow = safeSrcY + (outRow * safeSrcH / safeOutH)
            let dstRow = safeOutY + outRow

            for outCol in 0..<safeOutW {
                let srcCol = safeSrcX + (outCol * safeSrcW / safeOutW)

                let srcOffset = srcRow * srcBytesPerRow + srcCol * bytesPerPixel
                let dstOffset = dstRow * outBytesPerRow + (safeOutX + outCol) * bytesPerPixel

                if srcOffset + 3 < screenH * srcBytesPerRow && dstOffset + 3 < dstH * outBytesPerRow {
                    let dstPtr = outBase.advanced(by: dstOffset)
                    let srcPtr = srcBase.advanced(by: srcOffset)
                    dstPtr.storeBytes(of: srcPtr.load(as: UInt32.self), as: UInt32.self)
                }
            }
        }

        CVPixelBufferUnlockBaseAddress(output, [])
        return output
    }

    private func cropPixelBuffer(
        _ buffer: CVPixelBuffer,
        cropX: Int, cropY: Int,
        cropW: Int, cropH: Int,
        screenW: Int, screenH: Int,
        srcBytesPerRow: Int,
        dstW: Int, dstH: Int
    ) -> CVPixelBuffer {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)

        guard let srcBase = CVPixelBufferGetBaseAddress(buffer) else {
            CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
            return buffer
        }
        let bytesPerPixel = 4

        var croppedBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        CVPixelBufferCreate(
            kCFAllocatorDefault, cropW, cropH,
            kCVPixelFormatType_32BGRA, attrs as CFDictionary,
            &croppedBuffer
        )
        guard let cropped = croppedBuffer else {
            CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
            return buffer
        }

        CVPixelBufferLockBaseAddress(cropped, [])

        guard let dstBase = CVPixelBufferGetBaseAddress(cropped) else {
            CVPixelBufferUnlockBaseAddress(cropped, [])
            CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
            return cropped
        }
        let dstBytesPerRow = CVPixelBufferGetBytesPerRow(cropped)

        for row in 0..<cropH {
            let srcOffset = (cropY + row) * srcBytesPerRow + cropX * bytesPerPixel
            let dstOffset = row * dstBytesPerRow
            let byteCount = cropW * bytesPerPixel
            memcpy(dstBase.advanced(by: dstOffset), srcBase.advanced(by: srcOffset), byteCount)
        }

        CVPixelBufferUnlockBaseAddress(cropped, [])
        CVPixelBufferUnlockBaseAddress(buffer, .readOnly)

        var outputBuffer: CVPixelBuffer?
        CVPixelBufferCreate(
            kCFAllocatorDefault, dstW, dstH,
            kCVPixelFormatType_32BGRA, attrs as CFDictionary,
            &outputBuffer
        )
        guard let output = outputBuffer else { return cropped }

        CVPixelBufferLockBaseAddress(cropped, .readOnly)
        CVPixelBufferLockBaseAddress(output, [])

        guard let cropBase = CVPixelBufferGetBaseAddress(cropped),
              let outBase = CVPixelBufferGetBaseAddress(output) else {
            CVPixelBufferUnlockBaseAddress(output, [])
            CVPixelBufferUnlockBaseAddress(cropped, .readOnly)
            return output
        }

        var srcBuf = vImage_Buffer(
            data: cropBase,
            height: vImagePixelCount(cropH),
            width: vImagePixelCount(cropW),
            rowBytes: CVPixelBufferGetBytesPerRow(cropped)
        )
        var dstBuf = vImage_Buffer(
            data: outBase,
            height: vImagePixelCount(dstH),
            width: vImagePixelCount(dstW),
            rowBytes: CVPixelBufferGetBytesPerRow(output)
        )

        vImageScale_ARGB8888(&srcBuf, &dstBuf, nil, vImage_Flags(kvImageHighQualityResampling))

        CVPixelBufferUnlockBaseAddress(output, [])
        CVPixelBufferUnlockBaseAddress(cropped, .readOnly)

        return output
    }

    private func makeOutputURL(saveDirectory: URL) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let timestamp = formatter.string(from: Date())
        let filename = "Recording \(timestamp).mp4"
        return saveDirectory.appendingPathComponent(filename)
    }
}

enum RecorderError: LocalizedError {
    case noDisplay
    case permissionDenied
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .noDisplay:
            return "No display found for screen recording."
        case .permissionDenied:
            return "Screen Recording permission is required.\n\nPlease go to System Settings > Privacy & Security > Screen Recording, enable CursorShot, and then try again."
        case .writeFailed:
            return "Failed to start recording. Please try again."
        }
    }
}

private final class StreamOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    weak var recorder: ScreenRecorder?
    var lastPresentationTime: CMTime?

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        recorder?.handleFrame(sampleBuffer)
    }
}
