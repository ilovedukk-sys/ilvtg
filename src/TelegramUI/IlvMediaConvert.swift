// ilvtg — any sound as a voice message, any video as a round video message (1.3).
// Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py.
//
// - ilvInstallMediaHooks puts the converters into IlvMediaHooks for the gallery's ⋯ menu
//   (AppDelegate calls it with the root controller, edit "media-hooks-install").
// - A single audio or video file picked in Files asks how to send it: as a voice message, as a
//   round video (a video) or as a file, as before (edits "files-convert-*").
//
// Voice messages: the first audio track is decoded to 48 kHz mono and encoded by the same Opus
// writer as a recorded voice message, with a waveform built the same way. Everything happens on
// the phone.

import Foundation
import UIKit
import AVFoundation
import SwiftSignalKit
import Display
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import OpusBinding
import AudioWaveform
import VideoMessageCameraScreen

private func ilvMediaText(_ ru: String, _ en: String) -> String {
    return (Locale.preferredLanguages.first ?? "").hasPrefix("ru") ? ru : en
}

func ilvInstallMediaHooks() {
    IlvMediaHooks.makeRoundVideo = { context, asset in
        return ilvMakeRoundVideoMessage(context: context, asset: asset)
    }
    IlvMediaHooks.makeVoice = { context, asset in
        return ilvMakeVoiceMessage(context: context, asset: asset)
    }
}

/// The 100-sample, 5-bit waveform of a voice message from the peak of every 20 ms frame,
/// normalized as ManagedAudioRecorder does it.
private func ilvVoiceWaveform(_ framePeaks: [Int16]) -> Data? {
    if framePeaks.isEmpty {
        return nil
    }
    var scaled = [Int16](repeating: 0, count: 100)
    for (i, peak) in framePeaks.enumerated() {
        let index = min(99, i * 100 / framePeaks.count)
        if scaled[index] < peak {
            scaled[index] = peak
        }
    }
    var sum: Int64 = 0
    for sample in scaled {
        sum += Int64(sample)
    }
    let calculatedPeak = max(Int64(2500), Int64(Double(sum) * 1.8 / 100.0))
    for i in 0 ..< 100 {
        let value = min(Int64(scaled[i]), calculatedPeak) * 31 / calculatedPeak
        scaled[i] = Int16(clamping: min(31, value))
    }
    let samples = scaled.withUnsafeBufferPointer { Data(buffer: $0) }
    let bitstream = AudioWaveform(samples: samples, peak: 31).makeBitstream()
    return AudioWaveform(bitstream: bitstream, bitsPerSample: 5).makeBitstream()
}

/// Encodes the first audio track of `asset` (the first hour at most) as an Ogg/Opus voice
/// message. Synchronous; call it off the main thread.
private func ilvEncodeVoice(asset: AVAsset) -> (data: Data, duration: Double, waveform: Data?)? {
    guard let track = asset.tracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset) else {
        return nil
    }
    let maxDuration = 3600.0
    let total = CMTimeGetSeconds(asset.duration)
    if total.isFinite && total > maxDuration {
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: maxDuration, preferredTimescale: 600))
    }
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
        AVSampleRateKey: 48000.0,
        AVNumberOfChannelsKey: 1
    ])
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else {
        return nil
    }
    reader.add(output)
    guard reader.startReading() else {
        return nil
    }

    let dataItem: TGDataItem = TGDataItem(data: Data())
    let writer = TGOggOpusWriter()
    guard writer.begin(with: dataItem) else {
        reader.cancelReading()
        return nil
    }

    // 20 ms of 48 kHz mono 16-bit audio: what the writer encodes per frame.
    let frameBytes = 960 * 2
    var pending = Data()
    var framePeaks: [Int16] = []

    let writeFrames: (Bool) -> Void = { flush in
        var offset = 0
        let available = pending.count
        pending.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else {
                return
            }
            while available - offset >= frameBytes {
                let frame = base.advanced(by: offset)
                let samples = frame.assumingMemoryBound(to: Int16.self)
                var peak: Int16 = 0
                for i in 0 ..< frameBytes / 2 {
                    let sample = samples[i]
                    let magnitude: Int16 = sample == Int16.min ? Int16.max : abs(sample)
                    if magnitude > peak {
                        peak = magnitude
                    }
                }
                framePeaks.append(peak)
                writer.writeFrame(frame.assumingMemoryBound(to: UInt8.self), frameByteCount: UInt(frameBytes))
                offset += frameBytes
            }
        }
        if offset > 0 {
            pending.removeSubrange(0 ..< offset)
        }
        if flush && !pending.isEmpty {
            // The last partial frame, padded with silence.
            pending.append(Data(count: frameBytes - pending.count))
            pending.withUnsafeMutableBytes { raw in
                if let base = raw.baseAddress {
                    writer.writeFrame(base.assumingMemoryBound(to: UInt8.self), frameByteCount: UInt(frameBytes))
                }
            }
            pending.removeAll()
        }
    }

    while let sampleBuffer = output.copyNextSampleBuffer() {
        autoreleasepool { () -> Void in
            guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else {
                return
            }
            let length = CMBlockBufferGetDataLength(blockBuffer)
            if length <= 0 {
                return
            }
            let start = pending.count
            pending.count += length
            pending.withUnsafeMutableBytes { raw in
                if let base = raw.baseAddress {
                    let _ = CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: length, destination: base.advanced(by: start))
                }
            }
            writeFrames(false)
        }
    }
    if reader.status == .failed {
        return nil
    }
    writeFrames(true)

    let duration = writer.encodedDuration()
    guard duration >= 0.5, writer.writeFrame(nil, frameByteCount: 0) else {
        return nil
    }
    return (dataItem.data(), duration, ilvVoiceWaveform(framePeaks))
}

/// Any sound as a ready voice message file, or nil when there is no sound or it could not be
/// converted.
func ilvMakeVoiceMessage(context: AccountContext, asset: AVAsset) -> Signal<TelegramMediaFile?, NoError> {
    return Signal { subscriber in
        Queue.concurrentDefaultQueue().async {
            var file: TelegramMediaFile?
            if let result = ilvEncodeVoice(asset: asset) {
                let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
                context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: result.data, synchronous: true)
                file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "audio/ogg", size: Int64(result.data.count), attributes: [.Audio(isVoice: true, duration: Int(result.duration.rounded()), title: nil, performer: nil, waveform: result.waveform)], alternativeRepresentations: [])
            }
            subscriber.putNext(file)
            subscriber.putCompletion()
        }
        return EmptyDisposable
    }
}

private let ilvAudioExtensions: Set<String> = ["mp3", "m4a", "m4b", "m4r", "aac", "wav", "aif", "aiff", "caf", "flac"]
private let ilvVideoExtensions: Set<String> = ["mp4", "mov", "m4v"]

extension ChatControllerImpl {
    /// A single audio or video file picked in Files: asks whether to send it as a voice message,
    /// as a round video (a video) or as a file. Returns false (and asks nothing) for other files.
    func ilvOfferConversion(of url: URL, sendAsFile: @escaping () -> Void) -> Bool {
        let fileExtension = url.pathExtension.lowercased()
        let isVideo = ilvVideoExtensions.contains(fileExtension)
        guard isVideo || ilvAudioExtensions.contains(fileExtension) else {
            return false
        }
        let presentationData = self.presentationData
        let actionSheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = []
        items.append(ActionSheetTextItem(title: url.lastPathComponent, parseMarkdown: false))
        items.append(ActionSheetButtonItem(title: ilvMediaText("Как голосовое", "As Voice Message"), color: .accent, action: { [weak self, weak actionSheet] in
            actionSheet?.dismissAnimated()
            self?.ilvSendConverted(url: url, round: false)
        }))
        if isVideo {
            items.append(ActionSheetButtonItem(title: ilvMediaText("Как кружок", "As Round Video"), color: .accent, action: { [weak self, weak actionSheet] in
                actionSheet?.dismissAnimated()
                self?.ilvSendConverted(url: url, round: true)
            }))
        }
        items.append(ActionSheetButtonItem(title: ilvMediaText("Как файл", "As File"), color: .accent, action: { [weak actionSheet] in
            actionSheet?.dismissAnimated()
            sendAsFile()
        }))
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])
        ])
        self.present(actionSheet, in: .window(.root))
        return true
    }

    private func ilvSendConverted(url: URL, round: Bool) {
        let context = self.context
        let presentationData = self.presentationData
        let accessing = url.startAccessingSecurityScopedResource()
        let disposable = MetaDisposable()
        let statusController = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: {
            disposable.dispose()
        }))
        self.present(statusController, in: .window(.root))
        let asset = AVURLAsset(url: url)
        let signal = round ? ilvMakeRoundVideoMessage(context: context, asset: asset) : ilvMakeVoiceMessage(context: context, asset: asset)
        disposable.set((signal
        |> deliverOnMainQueue).start(next: { [weak self, weak statusController] file in
            statusController?.dismiss()
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
            guard let self else {
                return
            }
            if let file = file {
                self.ilvSendConvertedFile(file)
            } else {
                let text = round ? ilvMediaText("Не получилось сделать кружок из этого видео.", "Couldn't make a round video from this video.") : ilvMediaText("Не получилось сделать голосовое из этого файла.", "Couldn't make a voice message from this file.")
                self.present(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), in: .window(.root))
            }
        }))
    }

    private func ilvSendConvertedFile(_ file: TelegramMediaFile) {
        let replyMessageSubject = self.presentationInterfaceState.interfaceState.replyMessageSubject
        let message: EnqueueMessage = .message(text: "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: file), threadId: self.chatLocation.threadId, replyToMessageId: replyMessageSubject?.subjectModel, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
        self.chatDisplayNode.setupSendActionOnViewUpdate({ [weak self] in
            if let self {
                self.chatDisplayNode.collapseInput()
                self.updateChatPresentationInterfaceState(animated: true, interactive: false, {
                    $0.updatedInterfaceState { $0.withUpdatedReplyMessageSubject(nil).withUpdatedSendMessageEffect(nil).withUpdatedPostSuggestionState(nil) }
                })
            }
        }, nil)
        self.presentPaidMessageAlertIfNeeded(completion: { [weak self] postpone in
            self?.sendMessages([message], postpone: postpone)
        })
    }
}
