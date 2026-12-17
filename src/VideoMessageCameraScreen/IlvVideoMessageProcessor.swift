// ilvtg — post-processing of recorded video messages: effects (background, filter, beauty),
// pixelated faces and a changed voice. Copied into
// submodules/TelegramUI/Components/VideoMessageCameraScreen/Sources/ by ci/prepare.py. Every
// finished recording segment passes through ilvProcessVideoMessageResult before the screen sees
// it (edit "video-message-process"); live upload of the unprocessed file is disabled while any
// of this is on (edit "video-message-no-live-upload"). A segment that cannot be processed is
// dropped, not sent without its effects, and an alert says why (ilvShowVideoMessageFailure).
//
// The gallery's "Send as round video" (1.3) writes any video as a video message here too
// (ilvMakeRoundVideoMessage), with the same effects and voice.

import Foundation
import UIKit
import AVFoundation
import CoreImage
import Vision
import SwiftSignalKit
import TelegramCore
import AccountContext

var ilvVideoMessageProcessingEnabled: Bool {
    return IlvPrivacy.isEnabled(.blurFacesInVideoMessages) || IlvVoicePreset.current.pitchRatio != nil || IlvVideoEffects.isAnyEnabled
}

/// What happens to the picture, read once per recording segment.
private struct IlvVideoEffectsConfig {
    let blurFaces: Bool
    let background: IlvVideoBackground
    let filter: IlvVideoFilter
    let beauty: Bool

    static func current() -> IlvVideoEffectsConfig {
        return IlvVideoEffectsConfig(blurFaces: IlvPrivacy.isEnabled(.blurFacesInVideoMessages), background: IlvVideoEffects.background, filter: IlvVideoEffects.filter, beauty: IlvVideoEffects.beauty)
    }

    var processesVideo: Bool {
        return self.blurFaces || self.background != .off || self.filter != .off || self.beauty
    }

    var needsFaces: Bool {
        return self.blurFaces || self.beauty
    }
}

private final class IlvFaceTracker {
    private var lastFaces: [CGRect] = []
    private var framesSinceDetection = 0
    private var frameIndex = 0

    /// Normalized face rectangles (Vision coordinates, origin bottom-left). Detection runs on
    /// every second frame, and the last result is kept for a few frames so a single missed
    /// detection does not uncover a face.
    func faces(in image: CIImage) -> [CGRect] {
        self.frameIndex += 1
        if self.frameIndex % 2 == 0 && !self.lastFaces.isEmpty {
            return self.lastFaces
        }
        let extent = image.extent
        if extent.isInfinite || extent.isEmpty || extent.width < 16.0 || extent.height < 16.0 {
            return self.lastFaces
        }
        // A fresh request per frame: Vision requests are not meant to be reused across handlers.
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        var detected: [CGRect] = []
        do {
            try handler.perform([request])
            detected = (request.results ?? []).map { $0.boundingBox }.filter { rect in
                return rect.width.isFinite && rect.height.isFinite && rect.width > 0.0 && rect.height > 0.0
            }
        } catch {
            detected = []
        }
        if detected.isEmpty {
            self.framesSinceDetection += 1
            if self.framesSinceDetection > 12 {
                self.lastFaces = []
            }
        } else {
            self.framesSinceDetection = 0
            self.lastFaces = detected
        }
        return self.lastFaces
    }
}

private func ilvOrientation(for transform: CGAffineTransform) -> (CGImagePropertyOrientation, CGImagePropertyOrientation) {
    let angle = atan2(transform.b, transform.a)
    if abs(angle - .pi / 2.0) < 0.1 {
        return (.right, .left)
    } else if abs(angle + .pi / 2.0) < 0.1 {
        return (.left, .right)
    } else if abs(abs(angle) - .pi) < 0.1 {
        return (.down, .down)
    } else {
        return (.up, .up)
    }
}

private func ilvBlurFaces(_ image: CIImage, faces: [CGRect]) -> CIImage {
    if faces.isEmpty {
        return image
    }
    let extent = image.extent
    let scale = max(8.0, max(extent.width, extent.height) / 14.0)
    let pixelated = image.clampedToExtent().applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: scale])
    var result = image
    for face in faces {
        var rect = CGRect(x: extent.minX + face.minX * extent.width, y: extent.minY + face.minY * extent.height, width: face.width * extent.width, height: face.height * extent.height)
        // Cover hair, ears and chin, not only the detected box.
        rect = rect.insetBy(dx: -rect.width * 0.35, dy: -rect.height * 0.45).intersection(extent)
        if rect.isNull || rect.isEmpty {
            continue
        }
        result = pixelated.cropped(to: rect).composited(over: result)
    }
    return result.cropped(to: extent)
}

/// The person in each frame, for background replacement. One request through a sequence
/// handler, as Apple recommends for video: the mask stays steady from frame to frame. The fast
/// model on every second frame: the balanced one on every frame took longer than the recording
/// itself, and with nothing on screen meanwhile the video message looked lost. The softer edge in
/// ilvReplaceBackground hides the coarser mask.
private final class IlvPersonSegmenter {
    private let request: VNGeneratePersonSegmentationRequest
    private let handler = VNSequenceRequestHandler()
    private var lastMask: CIImage?
    private var frameIndex = 0

    init() {
        self.request = VNGeneratePersonSegmentationRequest()
        self.request.qualityLevel = .fast
        self.request.outputPixelFormat = kCVPixelFormatType_OneComponent8
    }

    /// A grayscale mask the size of `image` (white is the person), or nil before any mask exists.
    func mask(for image: CIImage) -> CIImage? {
        self.frameIndex += 1
        if self.frameIndex % 2 == 0, let lastMask = self.lastMask, lastMask.extent == image.extent {
            return lastMask
        }
        let extent = image.extent
        if extent.isInfinite || extent.isEmpty || extent.width < 16.0 || extent.height < 16.0 {
            return self.lastMask
        }
        do {
            try self.handler.perform([self.request], on: image)
        } catch {
            return self.lastMask
        }
        guard let pixelBuffer = self.request.results?.first?.pixelBuffer else {
            return self.lastMask
        }
        let mask = CIImage(cvPixelBuffer: pixelBuffer)
        let maskExtent = mask.extent
        if maskExtent.isEmpty {
            return self.lastMask
        }
        let scaled = mask
            .transformed(by: CGAffineTransform(scaleX: extent.width / maskExtent.width, y: extent.height / maskExtent.height))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        self.lastMask = scaled
        return scaled
    }
}

private func ilvBackdrop(_ image: CIImage, background: IlvVideoBackground) -> CIImage {
    let extent = image.extent
    let size = max(extent.width, extent.height)
    switch background {
    case .off:
        return image
    case .blur:
        return image.clampedToExtent().applyingGaussianBlur(sigma: size / 45.0).cropped(to: extent)
    case .strongBlur:
        return image.clampedToExtent().applyingGaussianBlur(sigma: size / 16.0).cropped(to: extent)
    case .black:
        return CIImage(color: CIColor(red: 0.04, green: 0.04, blue: 0.05)).cropped(to: extent)
    case .white:
        return CIImage(color: CIColor(red: 0.96, green: 0.96, blue: 0.97)).cropped(to: extent)
    case .gradient:
        // Cherry to violet, like the default ilvtg accent.
        let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: extent.minX, y: extent.maxY),
            "inputPoint1": CIVector(x: extent.maxX, y: extent.minY),
            "inputColor0": CIColor(red: 0.62, green: 0.06, blue: 0.24),
            "inputColor1": CIColor(red: 0.24, green: 0.12, blue: 0.55)
        ])?.outputImage
        return (gradient ?? CIImage(color: CIColor(red: 0.4, green: 0.08, blue: 0.3))).cropped(to: extent)
    }
}

/// The person over the new background. Without a mask yet the whole frame gets the background:
/// the room must not show when the user asked to hide it.
private func ilvReplaceBackground(_ image: CIImage, mask: CIImage?, background: IlvVideoBackground) -> CIImage {
    if background == .off {
        return image
    }
    let extent = image.extent
    let backdrop = ilvBackdrop(image, background: background)
    guard let mask = mask else {
        return backdrop
    }
    // A soft edge keeps hair from flickering between person and background.
    let softMask = mask.clampedToExtent().applyingGaussianBlur(sigma: max(1.5, max(extent.width, extent.height) / 160.0)).cropped(to: extent)
    return image.applyingFilter("CIBlendWithMask", parameters: [
        kCIInputBackgroundImageKey: backdrop,
        kCIInputMaskImageKey: softMask
    ]).cropped(to: extent)
}

private func ilvApplyFilter(_ image: CIImage, filter: IlvVideoFilter) -> CIImage {
    let extent = image.extent
    let size = max(extent.width, extent.height)
    let result: CIImage
    switch filter {
    case .off:
        return image
    case .noir:
        result = image.applyingFilter("CIPhotoEffectNoir")
    case .film:
        result = image.applyingFilter("CIPhotoEffectInstant").applyingFilter("CIVignette", parameters: [
            kCIInputIntensityKey: 0.9,
            kCIInputRadiusKey: 1.6
        ])
    case .sepia:
        result = image.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.85])
    case .vivid:
        let saturated = image.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 2.0,
            kCIInputContrastKey: 1.25,
            kCIInputBrightnessKey: 0.02
        ])
        result = saturated.clampedToExtent().applyingFilter("CIBloom", parameters: [
            kCIInputRadiusKey: size / 30.0,
            kCIInputIntensityKey: 0.9
        ])
    case .cold:
        result = image.applyingFilter("CIPhotoEffectProcess")
    case .warm:
        result = image.applyingFilter("CIPhotoEffectTransfer")
    case .comic:
        result = image.clampedToExtent().applyingFilter("CIComicEffect")
    }
    return result.cropped(to: extent)
}

/// Softer skin on the faces and a slightly brighter picture with lifted shadows.
private func ilvBeautify(_ image: CIImage, faces: [CGRect]) -> CIImage {
    let extent = image.extent
    var result = image
    if !faces.isEmpty {
        var mask = CIImage(color: CIColor(red: 0.0, green: 0.0, blue: 0.0)).cropped(to: extent)
        var largestFace: CGFloat = 0.0
        for face in faces {
            let rect = CGRect(x: extent.minX + face.minX * extent.width, y: extent.minY + face.minY * extent.height, width: face.width * extent.width, height: face.height * extent.height)
            if rect.isNull || rect.isEmpty {
                continue
            }
            largestFace = max(largestFace, max(rect.width, rect.height))
            let radius = max(rect.width, rect.height) * 0.6
            guard let spot = CIFilter(name: "CIRadialGradient", parameters: [
                "inputCenter": CIVector(x: rect.midX, y: rect.midY),
                "inputRadius0": radius * 0.5,
                "inputRadius1": radius,
                "inputColor0": CIColor(red: 0.5, green: 0.5, blue: 0.5),
                "inputColor1": CIColor(red: 0.0, green: 0.0, blue: 0.0)
            ])?.outputImage else {
                continue
            }
            mask = spot.cropped(to: extent).applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: mask])
        }
        if largestFace > 0.0 {
            let smooth = image.clampedToExtent().applyingGaussianBlur(sigma: max(1.5, largestFace / 70.0)).cropped(to: extent)
            result = smooth.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: image,
                kCIInputMaskImageKey: mask
            ])
        }
    }
    result = result.applyingFilter("CIHighlightShadowAdjust", parameters: [
        "inputShadowAmount": 0.35,
        "inputHighlightAmount": 1.0
    ])
    result = result.applyingFilter("CIColorControls", parameters: [
        kCIInputBrightnessKey: 0.03,
        kCIInputSaturationKey: 1.08,
        kCIInputContrastKey: 1.0
    ])
    return result.cropped(to: extent)
}

/// Applies the enabled effects to upright frames. Faces are pixelated last, so no other effect
/// can uncover them.
private final class IlvFrameProcessor {
    private let config: IlvVideoEffectsConfig
    private let faceTracker = IlvFaceTracker()
    private let segmenter: IlvPersonSegmenter?

    init(config: IlvVideoEffectsConfig) {
        self.config = config
        self.segmenter = config.background != .off ? IlvPersonSegmenter() : nil
    }

    /// `coverWithoutFaces`: pixelate the whole frame when face blurring is on but no face is
    /// found (for the thumbnail, a single frame without a history of detections).
    func process(_ upright: CIImage, coverWithoutFaces: Bool = false) -> CIImage {
        let faces = self.config.needsFaces ? self.faceTracker.faces(in: upright) : []
        var image = upright
        if self.config.beauty {
            image = ilvBeautify(image, faces: faces)
        }
        if let segmenter = self.segmenter {
            image = ilvReplaceBackground(image, mask: segmenter.mask(for: upright), background: self.config.background)
        }
        if self.config.filter != .off {
            image = ilvApplyFilter(image, filter: self.config.filter)
        }
        if self.config.blurFaces {
            if faces.isEmpty && coverWithoutFaces {
                image = ilvBlurFaces(image, faces: [CGRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0)])
            } else {
                image = ilvBlurFaces(image, faces: faces)
            }
        }
        return image.cropped(to: upright.extent)
    }
}

private enum IlvVideoProcessingError: Error {
    case failed
    case reason(String)

    var text: String {
        switch self {
        case .failed:
            return "processing failed"
        case let .reason(text):
            return text
        }
    }
}

/// Re-encodes `input` into `output`: H.264 video with the enabled effects and faces pixelated (if
/// enabled), and AAC audio with the voice changed (if enabled). Synchronous; call it off the main
/// thread.
private func ilvProcessVideoFile(input: URL, output: URL, effects: IlvVideoEffectsConfig, pitchRatio: Float?) throws {
    let asset = AVURLAsset(url: input)
    guard let videoTrack = asset.tracks(withMediaType: .video).first else {
        throw IlvVideoProcessingError.reason("no video track")
    }
    let audioTrack = asset.tracks(withMediaType: .audio).first

    let reader = try AVAssetReader(asset: asset)
    let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true

    let naturalSize = videoTrack.naturalSize
    let width = Int(naturalSize.width.rounded())
    let height = Int(naturalSize.height.rounded())

    let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ])
    videoOutput.alwaysCopiesSampleData = false
    guard reader.canAdd(videoOutput) else {
        throw IlvVideoProcessingError.reason("video reader")
    }
    reader.add(videoOutput)

    let estimatedBitrate = videoTrack.estimatedDataRate > 0.0 ? Int(videoTrack.estimatedDataRate) : 1_000_000
    let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: width,
        AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: max(600_000, estimatedBitrate),
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
        ]
    ])
    videoInput.expectsMediaDataInRealTime = false
    videoInput.transform = videoTrack.preferredTransform
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height
    ])
    guard writer.canAdd(videoInput) else {
        throw IlvVideoProcessingError.reason("video encoder")
    }
    writer.add(videoInput)

    // Video messages are mono speech: decode to 48 kHz mono 16-bit PCM (the reader resamples and
    // downmixes as needed) and encode back to AAC.
    let sampleRate: Double = 48000.0
    let channelCount = 1
    var audioOutput: AVAssetReaderTrackOutput?
    var audioInput: AVAssetWriterInput?
    if let audioTrack = audioTrack {
        let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channelCount
        ])
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channelCount,
            AVEncoderBitRateKey: 64000
        ])
        input.expectsMediaDataInRealTime = false
        if reader.canAdd(output) && writer.canAdd(input) {
            reader.add(output)
            writer.add(input)
            audioOutput = output
            audioInput = input
        }
    }

    let ciContext = CIContext(options: [.cacheIntermediates: false])
    let frameProcessor = effects.processesVideo ? IlvFrameProcessor(config: effects) : nil
    let (orientation, inverseOrientation) = ilvOrientation(for: videoTrack.preferredTransform)
    var voiceChangers: [IlvVoiceChanger] = []
    if let pitchRatio = pitchRatio, audioInput != nil {
        for _ in 0 ..< channelCount {
            voiceChangers.append(IlvVoiceChanger(ratio: pitchRatio, sampleRate: sampleRate))
        }
    }

    guard reader.startReading() else {
        throw IlvVideoProcessingError.reason("reader: \(reader.error?.localizedDescription ?? "did not start")")
    }
    guard writer.startWriting() else {
        reader.cancelReading()
        throw IlvVideoProcessingError.reason("writer: \(writer.error?.localizedDescription ?? "did not start")")
    }
    writer.startSession(atSourceTime: .zero)

    var videoDone = false
    var audioDone = audioInput == nil
    var failure: String?
    // Several times the recording's length, and never under three minutes.
    let recordedSeconds = CMTimeGetSeconds(asset.duration)
    let timeLimit = max(180.0, (recordedSeconds.isFinite ? recordedSeconds : 0.0) * 6.0)
    let deadline = Date().addingTimeInterval(timeLimit)

    while !videoDone || !audioDone {
        var problem = failure
        if problem == nil && Date() > deadline {
            problem = "took longer than \(Int(timeLimit)) s"
        }
        if problem == nil && reader.status == .failed {
            problem = "reader: \(reader.error?.localizedDescription ?? "failed")"
        }
        if problem == nil && writer.status == .failed {
            problem = "writer: \(writer.error?.localizedDescription ?? "failed")"
        }
        if let problem = problem {
            reader.cancelReading()
            writer.cancelWriting()
            throw IlvVideoProcessingError.reason(problem)
        }
        // Each frame allocates autoreleased Core Image and Vision objects; without a pool per
        // iteration a long recording runs the app out of memory.
        let progressed = autoreleasepool { () -> Bool in
        var didProgress = false

        if !videoDone && videoInput.isReadyForMoreMediaData {
            didProgress = true
            if let sampleBuffer = videoOutput.copyNextSampleBuffer() {
                let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                    if let frameProcessor = frameProcessor {
                        // The original frame must never be written in its place.
                        guard let pool = adaptor.pixelBufferPool else {
                            failure = "no pixel buffers"
                            return true
                        }
                        var outputBuffer: CVPixelBuffer?
                        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &outputBuffer)
                        if let outputBuffer = outputBuffer {
                            let source = CIImage(cvPixelBuffer: pixelBuffer)
                            let upright = source.oriented(orientation)
                            let processed = frameProcessor.process(upright).oriented(inverseOrientation)
                            ciContext.render(processed, to: outputBuffer, bounds: CGRect(x: 0.0, y: 0.0, width: CGFloat(CVPixelBufferGetWidth(outputBuffer)), height: CGFloat(CVPixelBufferGetHeight(outputBuffer))), colorSpace: CGColorSpaceCreateDeviceRGB())
                            if !adaptor.append(outputBuffer, withPresentationTime: time) {
                                videoDone = true
                                videoInput.markAsFinished()
                            }
                        }
                    } else if !adaptor.append(pixelBuffer, withPresentationTime: time) {
                        videoDone = true
                        videoInput.markAsFinished()
                    }
                }
            } else {
                videoDone = true
                videoInput.markAsFinished()
            }
        }

        if !audioDone, let audioOutput = audioOutput, let audioInput = audioInput, audioInput.isReadyForMoreMediaData {
            didProgress = true
            if let sampleBuffer = audioOutput.copyNextSampleBuffer() {
                if !voiceChangers.isEmpty {
                    // Audio that cannot be changed is not written: it would carry the real voice.
                    var length = 0
                    var dataPointer: UnsafeMutablePointer<Int8>?
                    guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer), CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer) == kCMBlockBufferNoErr, let dataPointer = dataPointer, CMBlockBufferIsRangeContiguous(blockBuffer, atOffset: 0, length: length) else {
                        failure = "audio buffer"
                        return true
                    }
                    let sampleCount = length / 2
                    dataPointer.withMemoryRebound(to: Int16.self, capacity: sampleCount) { samples in
                        for channel in 0 ..< voiceChangers.count {
                            voiceChangers[channel].process(samples.advanced(by: channel), count: sampleCount - channel, stride: voiceChangers.count)
                        }
                    }
                }
                if !audioInput.append(sampleBuffer) {
                    audioDone = true
                    audioInput.markAsFinished()
                }
            } else {
                audioDone = true
                audioInput.markAsFinished()
            }
        }

        return didProgress
        }

        if !progressed {
            usleep(2000)
        }
    }

    let semaphore = DispatchSemaphore(value: 0)
    writer.finishWriting {
        semaphore.signal()
    }
    semaphore.wait()
    if writer.status != .completed {
        throw IlvVideoProcessingError.reason("finish: \(writer.error?.localizedDescription ?? "failed")")
    }
}

/// Runs the enabled processing on a finished recording segment and hands the result to
/// `completion` on the main queue: the original if processing is off, nil and what went wrong if it
/// failed. A failed segment is dropped (and its file removed) rather than sent with the face, the
/// real voice or the room the user chose to hide.
func ilvProcessVideoMessageResult(_ result: VideoMessageCameraScreen.CaptureResult, completion: @escaping (VideoMessageCameraScreen.CaptureResult?, String?) -> Void) {
    guard ilvVideoMessageProcessingEnabled, case let .video(video) = result else {
        completion(result, nil)
        return
    }
    let effects = IlvVideoEffectsConfig.current()
    let pitchRatio = IlvVoicePreset.current.pitchRatio

    Queue.concurrentDefaultQueue().async {
        let input = URL(fileURLWithPath: video.videoPath)
        let output = input.deletingLastPathComponent().appendingPathComponent("ilvtg-\(Int64.random(in: 1 ... Int64.max)).mp4")
        var processed: VideoMessageCameraScreen.CaptureResult?
        var failure: String?
        do {
            try ilvProcessVideoFile(input: input, output: output, effects: effects, pitchRatio: pitchRatio)
            processed = .video(VideoMessageCameraScreen.CaptureResult.Video(videoPath: output.path, dimensions: video.dimensions, duration: video.duration, thumbnail: ilvProcessedThumbnail(video.thumbnail, effects: effects)))
            // The unprocessed recording must not end up anywhere else.
            let _ = try? FileManager.default.removeItem(at: input)
        } catch {
            failure = (error as? IlvVideoProcessingError)?.text ?? error.localizedDescription
            let _ = try? FileManager.default.removeItem(at: output)
            let _ = try? FileManager.default.removeItem(at: input)
        }
        Queue.mainQueue().async {
            completion(processed, failure)
        }
    }
}

/// Says that a video message was dropped because its effects could not be applied, and why: it
/// used to close without a word, as if nothing had been recorded.
func ilvShowVideoMessageFailure(context: AccountContext, reason: String?) {
    let ru = (Locale.preferredLanguages.first ?? "").hasPrefix("ru")
    var message = ru ? "Не получилось наложить эффекты, и запись удалена: без них её не отправить." : "The effects could not be applied, so the recording was deleted rather than sent without them."
    if let reason = reason, !reason.isEmpty {
        message += "\n\n" + (ru ? "Причина: " : "Reason: ") + reason
    }
    let alert = UIAlertController(title: ru ? "Кружок не отправлен" : "Video message not sent", message: message, preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .default, handler: nil))
    context.sharedContext.applicationBindings.presentNativeController(alert)
}

private func ilvProcessedThumbnail(_ image: UIImage, effects: IlvVideoEffectsConfig) -> UIImage {
    guard effects.processesVideo, let cgImage = image.cgImage else {
        return image
    }
    let source = CIImage(cgImage: cgImage)
    // Without a detected face, the thumbnail (also used as the preview) is pixelated as a whole.
    let processed = IlvFrameProcessor(config: effects).process(source, coverWithoutFaces: true)
    let context = CIContext(options: nil)
    guard let output = context.createCGImage(processed, from: source.extent) else {
        return image
    }
    return UIImage(cgImage: output, scale: image.scale, orientation: image.imageOrientation)
}

// MARK: - Gallery video as a round video message (1.3)

private let ilvRoundVideoSide = 400
private let ilvRoundVideoMaxDuration = 60.0

/// The centered square of an upright frame, scaled to `side`×`side` with its origin at zero.
private func ilvRoundSquare(_ image: CIImage, side: CGFloat) -> CIImage {
    let extent = image.extent
    let size = min(extent.width, extent.height)
    if size < 1.0 || !size.isFinite {
        return image
    }
    let crop = CGRect(x: extent.midX - size / 2.0, y: extent.midY - size / 2.0, width: size, height: size)
    let square = image.cropped(to: crop).transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
    let scaled = square.applyingFilter("CILanczosScaleTransform", parameters: [
        kCIInputScaleKey: side / size,
        kCIInputAspectRatioKey: 1.0
    ])
    return scaled.cropped(to: CGRect(x: 0.0, y: 0.0, width: side, height: side))
}

/// Writes `asset` into `output` as a round video message: the centered square scaled to 400×400
/// at 30 fps at most, the first 60 seconds, mono AAC; with the enabled effects and voice, as a
/// recorded video message gets them. Synchronous; call it off the main thread.
private func ilvWriteRoundVideo(asset: AVAsset, output: URL, effects: IlvVideoEffectsConfig, pitchRatio: Float?) throws -> (duration: Double, thumbnail: UIImage?) {
    guard let videoTrack = asset.tracks(withMediaType: .video).first else {
        throw IlvVideoProcessingError.failed
    }
    let audioTrack = asset.tracks(withMediaType: .audio).first
    let assetDuration = CMTimeGetSeconds(asset.duration)
    guard assetDuration.isFinite, assetDuration > 0.0 else {
        throw IlvVideoProcessingError.failed
    }
    let duration = min(assetDuration, ilvRoundVideoMaxDuration)

    let reader = try AVAssetReader(asset: asset)
    reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: duration, preferredTimescale: 600))
    let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true

    let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ])
    videoOutput.alwaysCopiesSampleData = false
    guard reader.canAdd(videoOutput) else {
        throw IlvVideoProcessingError.failed
    }
    reader.add(videoOutput)

    let side = ilvRoundVideoSide
    let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: side,
        AVVideoHeightKey: side,
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 1_000_000,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
        ]
    ])
    videoInput.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: side,
        kCVPixelBufferHeightKey as String: side
    ])
    guard writer.canAdd(videoInput) else {
        throw IlvVideoProcessingError.failed
    }
    writer.add(videoInput)

    let sampleRate: Double = 48000.0
    var audioOutput: AVAssetReaderTrackOutput?
    var audioInput: AVAssetWriterInput?
    if let audioTrack = audioTrack {
        let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1
        ])
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64000
        ])
        input.expectsMediaDataInRealTime = false
        if reader.canAdd(output) && writer.canAdd(input) {
            reader.add(output)
            writer.add(input)
            audioOutput = output
            audioInput = input
        }
    }

    let ciContext = CIContext(options: [.cacheIntermediates: false])
    let frameProcessor = effects.processesVideo ? IlvFrameProcessor(config: effects) : nil
    let (orientation, _) = ilvOrientation(for: videoTrack.preferredTransform)
    let voiceChanger: IlvVoiceChanger? = (pitchRatio != nil && audioInput != nil) ? IlvVoiceChanger(ratio: pitchRatio ?? 1.0, sampleRate: sampleRate) : nil
    let bounds = CGRect(x: 0.0, y: 0.0, width: CGFloat(side), height: CGFloat(side))
    // Frames closer together than this are skipped: 30 fps at most.
    let minFrameInterval = CMTime(value: 1, timescale: 31)

    guard reader.startReading(), writer.startWriting() else {
        throw IlvVideoProcessingError.failed
    }
    writer.startSession(atSourceTime: .zero)

    var thumbnail: UIImage?
    var lastFrameTime: CMTime?
    var videoDone = false
    var audioDone = audioInput == nil
    var failed = false
    let deadline = Date().addingTimeInterval(300.0)

    while !videoDone || !audioDone {
        if failed || Date() > deadline || reader.status == .failed || writer.status == .failed {
            reader.cancelReading()
            writer.cancelWriting()
            throw IlvVideoProcessingError.failed
        }
        let progressed = autoreleasepool { () -> Bool in
            var didProgress = false

            if !videoDone && videoInput.isReadyForMoreMediaData {
                didProgress = true
                if let sampleBuffer = videoOutput.copyNextSampleBuffer() {
                    let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                    if let lastFrameTime = lastFrameTime, CMTimeCompare(CMTimeSubtract(time, lastFrameTime), minFrameInterval) < 0 {
                        return true
                    }
                    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer), let pool = adaptor.pixelBufferPool else {
                        failed = true
                        return true
                    }
                    var outputBuffer: CVPixelBuffer?
                    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &outputBuffer)
                    guard let outputBuffer = outputBuffer else {
                        failed = true
                        return true
                    }
                    var square = ilvRoundSquare(CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation), side: CGFloat(side))
                    if let frameProcessor = frameProcessor {
                        square = frameProcessor.process(square, coverWithoutFaces: thumbnail == nil)
                    }
                    ciContext.render(square, to: outputBuffer, bounds: bounds, colorSpace: CGColorSpaceCreateDeviceRGB())
                    if thumbnail == nil, let cgImage = ciContext.createCGImage(square, from: bounds) {
                        thumbnail = UIImage(cgImage: cgImage)
                    }
                    if adaptor.append(outputBuffer, withPresentationTime: time) {
                        lastFrameTime = time
                    } else {
                        videoDone = true
                        videoInput.markAsFinished()
                    }
                } else {
                    videoDone = true
                    videoInput.markAsFinished()
                }
            }

            if !audioDone, let audioOutput = audioOutput, let audioInput = audioInput, audioInput.isReadyForMoreMediaData {
                didProgress = true
                if let sampleBuffer = audioOutput.copyNextSampleBuffer() {
                    if let voiceChanger = voiceChanger {
                        // Audio that cannot be changed is not written: it would carry the real voice.
                        var length = 0
                        var dataPointer: UnsafeMutablePointer<Int8>?
                        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer), CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer) == kCMBlockBufferNoErr, let dataPointer = dataPointer, CMBlockBufferIsRangeContiguous(blockBuffer, atOffset: 0, length: length) else {
                            failed = true
                            return true
                        }
                        let sampleCount = length / 2
                        dataPointer.withMemoryRebound(to: Int16.self, capacity: sampleCount) { samples in
                            voiceChanger.process(samples, count: sampleCount, stride: 1)
                        }
                    }
                    if !audioInput.append(sampleBuffer) {
                        audioDone = true
                        audioInput.markAsFinished()
                    }
                } else {
                    audioDone = true
                    audioInput.markAsFinished()
                }
            }

            return didProgress
        }
        if !progressed {
            usleep(2000)
        }
    }

    let semaphore = DispatchSemaphore(value: 0)
    writer.finishWriting {
        semaphore.signal()
    }
    semaphore.wait()
    if writer.status != .completed || thumbnail == nil {
        throw IlvVideoProcessingError.failed
    }
    return (duration, thumbnail)
}

/// The gallery's "Send as round video" (IlvMediaHooks.makeRoundVideo, installed by TelegramUI):
/// the video as a ready video message file, or nil when it could not be converted.
public func ilvMakeRoundVideoMessage(context: AccountContext, asset: AVAsset) -> Signal<TelegramMediaFile?, NoError> {
    let effects = IlvVideoEffectsConfig.current()
    let pitchRatio = IlvVoicePreset.current.pitchRatio
    return Signal { subscriber in
        Queue.concurrentDefaultQueue().async {
            let output = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ilvtg-round-\(Int64.random(in: 1 ... Int64.max)).mp4")
            defer {
                let _ = try? FileManager.default.removeItem(at: output)
            }
            var file: TelegramMediaFile?
            if let result = try? ilvWriteRoundVideo(asset: asset, output: output, effects: effects, pitchRatio: pitchRatio), let data = try? Data(contentsOf: output) {
                let dimensions = PixelDimensions(width: Int32(ilvRoundVideoSide), height: Int32(ilvRoundVideoSide))
                let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
                context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data, synchronous: true)
                var previewRepresentations: [TelegramMediaImageRepresentation] = []
                if let thumbnail = result.thumbnail, let thumbnailData = thumbnail.jpegData(compressionQuality: 0.5) {
                    let thumbnailResource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
                    context.engine.resources.storeResourceData(id: EngineMediaResource.Id(thumbnailResource.id), data: thumbnailData, synchronous: true)
                    previewRepresentations.append(TelegramMediaImageRepresentation(dimensions: dimensions, resource: thumbnailResource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false))
                }
                file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: resource, previewRepresentations: previewRepresentations, videoThumbnails: [], immediateThumbnailData: nil, mimeType: "video/mp4", size: Int64(data.count), attributes: [.FileName(fileName: "video.mp4"), .Video(duration: result.duration, size: dimensions, flags: [.instantRoundVideo], preloadSize: nil, coverTime: nil, videoCodec: nil)], alternativeRepresentations: [])
            }
            subscriber.putNext(file)
            subscriber.putCompletion()
        }
        return EmptyDisposable
    }
}
