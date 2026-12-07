import Foundation
import AVFoundation

/// The same tx3g passthrough pipeline as scripts/add_captions.swift. Called off the main actor.
enum GuideCaptionWriter {
    struct Cue { let start: Double; let end: Double; let text: String }

    static func parseSRT(_ text: String) -> [Cue] {
        func seconds(_ stamp: String) -> Double {
            let parts = stamp.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":")
            guard parts.count == 3 else { return 0 }
            return (Double(parts[0]) ?? 0) * 3600 + (Double(parts[1]) ?? 0) * 60 + (Double(parts[2]) ?? 0)
        }
        return text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n").compactMap { block in
            let lines = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            guard let timing = lines.firstIndex(where: { $0.contains("-->") }) else { return nil }
            let ends = lines[timing].components(separatedBy: "-->")
            guard ends.count == 2 else { return nil }
            let body = lines[(timing + 1)...].joined(separator: "\n")
            let start = seconds(ends[0]), end = seconds(ends[1])
            guard start.isFinite, end.isFinite, start >= 0, end > start, body.utf8.count < 65536, !body.isEmpty else { return nil }
            return Cue(start: start, end: end, text: body)
        }.sorted { $0.start < $1.start }
    }

    static func embed(source: URL, srt: URL, directory: URL) async throws -> String {
        try await embed(source: source, cues: parseSRT(try String(contentsOf: srt, encoding: .utf8)), directory: directory)
    }

    /// Writes a copy of `source` with `cues` as its caption track; returns the new file's name in `directory`.
    static func embed(source: URL, cues: [Cue], directory: URL) async throws -> String {
        let cues = cues.filter { $0.start >= 0 && $0.end > $0.start && !$0.text.isEmpty && $0.text.utf8.count < 65536 }
            .sorted { $0.start < $1.start }
        guard !cues.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = UUID().uuidString + (source.pathExtension.lowercased() == "mov" ? ".mov" : ".mp4")
        let output = directory.appendingPathComponent(name)
        var completed = false
        defer { if !completed { try? FileManager.default.removeItem(at: output) } }
        let asset = AVURLAsset(url: source)
        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: output, fileType: source.pathExtension.lowercased() == "mov" ? .mov : .mp4)
        var copies: [(AVAssetReaderTrackOutput, AVAssetWriterInput)] = []
        let tracks = try await asset.load(.tracks)
        for track in tracks where track.mediaType == .video || track.mediaType == .audio {
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            out.alwaysCopiesSampleData = false
            guard reader.canAdd(out) else { throw CocoaError(.fileReadUnsupportedScheme) }
            reader.add(out)
            let hint = try await track.load(.formatDescriptions).first
            let inp = AVAssetWriterInput(mediaType: track.mediaType, outputSettings: nil, sourceFormatHint: hint)
            inp.transform = try await track.load(.preferredTransform)
            inp.expectsMediaDataInRealTime = false
            guard writer.canAdd(inp) else { throw CocoaError(.fileWriteUnknown) }
            writer.add(inp)
            copies.append((out, inp))
        }

        // 3GPP timed text ('tx3g'), white on the player's own caption styling.
        let white: [CFString: Any] = [kCMTextFormatDescriptionColor_Red: 255, kCMTextFormatDescriptionColor_Green: 255,
                                      kCMTextFormatDescriptionColor_Blue: 255, kCMTextFormatDescriptionColor_Alpha: 255]
        let clear: [CFString: Any] = [kCMTextFormatDescriptionColor_Red: 0, kCMTextFormatDescriptionColor_Green: 0,
                                      kCMTextFormatDescriptionColor_Blue: 0, kCMTextFormatDescriptionColor_Alpha: 0]
        let extensions: [CFString: Any] = [
            kCMTextFormatDescriptionExtension_DisplayFlags: 0,
            kCMTextFormatDescriptionExtension_BackgroundColor: clear,
            kCMTextFormatDescriptionExtension_HorizontalJustification: 1,
            kCMTextFormatDescriptionExtension_VerticalJustification: -1,
            kCMTextFormatDescriptionExtension_DefaultTextBox: [kCMTextFormatDescriptionRect_Top: 0, kCMTextFormatDescriptionRect_Left: 0,
                                                               kCMTextFormatDescriptionRect_Bottom: 0, kCMTextFormatDescriptionRect_Right: 0],
            kCMTextFormatDescriptionExtension_DefaultStyle: [kCMTextFormatDescriptionStyle_StartChar: 0, kCMTextFormatDescriptionStyle_EndChar: 0,
                                                             kCMTextFormatDescriptionStyle_Font: 1, kCMTextFormatDescriptionStyle_FontFace: 0,
                                                             kCMTextFormatDescriptionStyle_FontSize: 18, kCMTextFormatDescriptionStyle_ForegroundColor: white],
            kCMTextFormatDescriptionExtension_FontTable: ["1": "Helvetica"]]
        var format: CMFormatDescription?
        guard CMFormatDescriptionCreate(allocator: kCFAllocatorDefault, mediaType: kCMMediaType_Subtitle, mediaSubType: kCMTextFormatType_3GText,
                                        extensions: extensions as CFDictionary, formatDescriptionOut: &format) == noErr, let format = format
        else { throw CocoaError(.fileWriteUnknown) }
        let captions = AVAssetWriterInput(mediaType: .subtitle, outputSettings: nil, sourceFormatHint: format)
        captions.languageCode = "eng"
        captions.extendedLanguageTag = "en"
        captions.expectsMediaDataInRealTime = false
        guard writer.canAdd(captions) else { throw CocoaError(.fileWriteUnknown) }
        writer.add(captions)

        func captionSample(_ cue: Cue) -> CMSampleBuffer {
            let utf8 = Array(cue.text.utf8)
            let bytes = [UInt8(utf8.count >> 8), UInt8(utf8.count & 255)] + utf8
            var block: CMBlockBuffer?
            CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes.count, blockAllocator: kCFAllocatorDefault,
                                               customBlockSource: nil, offsetToData: 0, dataLength: bytes.count, flags: 0, blockBufferOut: &block)
            bytes.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: bytes.count) }
            var timing = CMSampleTimingInfo(duration: CMTime(seconds: cue.end - cue.start, preferredTimescale: 600),
                                            presentationTimeStamp: CMTime(seconds: cue.start, preferredTimescale: 600), decodeTimeStamp: .invalid)
            var size = bytes.count
            var sample: CMSampleBuffer?
            CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: 1,
                                      sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
            return sample!
        }

        guard reader.startReading(), writer.startWriting() else { throw reader.error ?? writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        // Each input pulls on its own queue so the writer can interleave tracks without deadlocking.
        let group = DispatchGroup()
        for (index, (out, inp)) in copies.enumerated() {
            group.enter()
            let pump = GuideTrackPump(input: inp) { out.copyNextSampleBuffer() }
            inp.requestMediaDataWhenReady(on: DispatchQueue(label: "guide.copy.\(index)")) {
                pump.drain(group: group)
            }
        }
        group.enter()
        var next = 0
        let captionPump = GuideTrackPump(input: captions) {
            guard next < cues.count else { return nil }
            defer { next += 1 }
            return captionSample(cues[next])
        }
        captions.requestMediaDataWhenReady(on: DispatchQueue(label: "guide.captions")) {
            captionPump.drain(group: group)
        }
        await withCheckedContinuation { continuation in
            group.notify(queue: .global(qos: .userInitiated)) { continuation.resume() }
        }
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed, reader.status == .completed else { throw writer.error ?? reader.error ?? CocoaError(.fileWriteUnknown) }

        completed = true
        return name
    }
}

// Each pump owns its sample source. A lock protects that source and its finish flag;
// AVFoundation invokes each pump on a separate serial queue to interleave tracks.
private final class GuideTrackPump: @unchecked Sendable {
    private let nextSample: () -> CMSampleBuffer?
    private let input: AVAssetWriterInput
    private var finished = false
    private let lock = NSLock()
    init(input: AVAssetWriterInput, nextSample: @escaping () -> CMSampleBuffer?) {
        self.nextSample = nextSample; self.input = input
    }
    func drain(group: DispatchGroup) {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return }
        while input.isReadyForMoreMediaData {
            guard let sample = nextSample(), input.append(sample) else {
                finished = true; input.markAsFinished(); group.leave(); return
            }
        }
    }
}
