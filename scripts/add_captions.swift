// Embeds an .srt caption file into an MP4 as a subtitle track the app's player shows by default.
// Video and audio are copied as-is (no re-encode).
// Usage: xcrun swift scripts/add_captions.swift <in.mp4> <captions.srt> <out.mp4>
import Foundation
import AVFoundation

struct Cue { let start: Double; let end: Double; let text: String }

func parseSRT(_ text: String) -> [Cue] {
    func seconds(_ stamp: String) -> Double {
        let parts = stamp.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard parts.count == 3 else { return 0 }
        return (Double(parts[0]) ?? 0) * 3600 + (Double(parts[1]) ?? 0) * 60 + (Double(parts[2]) ?? 0)
    }
    return text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n").compactMap { block in
        let lines = block.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        guard let timing = lines.firstIndex(where: { $0.contains("-->") }) else { return nil }
        let ends = lines[timing].components(separatedBy: "-->")
        let body = lines[(timing + 1)...].joined(separator: "\n")
        return body.isEmpty ? nil : Cue(start: seconds(ends[0]), end: seconds(ends[1]), text: body)
    }.sorted { $0.start < $1.start }
}

func fail(_ message: String) -> Never { fputs("add_captions: \(message)\n", stderr); exit(1) }

let args = CommandLine.arguments
guard args.count == 4 else { fail("usage: add_captions <in.mp4> <captions.srt> <out.mp4>") }
let input = URL(fileURLWithPath: args[1]), output = URL(fileURLWithPath: args[3])
guard let srt = try? String(contentsOfFile: args[2], encoding: .utf8) else { fail("cannot read \(args[2])") }
let cues = parseSRT(srt)
guard !cues.isEmpty else { fail("no cues found in \(args[2])") }
if FileManager.default.fileExists(atPath: output.path) { fail("output exists: \(output.path)") }

let asset = AVURLAsset(url: input)
let reader = try AVAssetReader(asset: asset)
let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
var copies: [(AVAssetReaderTrackOutput, AVAssetWriterInput)] = []
for track in asset.tracks where track.mediaType == .video || track.mediaType == .audio {
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    out.alwaysCopiesSampleData = false
    reader.add(out)
    let hint = track.formatDescriptions.first.map { $0 as! CMFormatDescription }
    let inp = AVAssetWriterInput(mediaType: track.mediaType, outputSettings: nil, sourceFormatHint: hint)
    inp.transform = track.preferredTransform
    inp.expectsMediaDataInRealTime = false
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
else { fail("cannot create caption format") }
let captions = AVAssetWriterInput(mediaType: .subtitle, outputSettings: nil, sourceFormatHint: format)
captions.languageCode = "eng"
captions.extendedLanguageTag = "en"
captions.expectsMediaDataInRealTime = false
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

guard reader.startReading(), writer.startWriting() else { fail("\(reader.error ?? writer.error!)") }
writer.startSession(atSourceTime: .zero)

// Each input pulls on its own queue so the writer can interleave tracks without deadlocking.
let group = DispatchGroup()
for (index, (out, inp)) in copies.enumerated() {
    group.enter()
    inp.requestMediaDataWhenReady(on: DispatchQueue(label: "copy.\(index)")) {
        while inp.isReadyForMoreMediaData {
            guard let sample = out.copyNextSampleBuffer() else { inp.markAsFinished(); group.leave(); return }
            inp.append(sample)
        }
    }
}
group.enter()
var next = 0
captions.requestMediaDataWhenReady(on: DispatchQueue(label: "captions")) {
    while captions.isReadyForMoreMediaData {
        guard next < cues.count else { captions.markAsFinished(); group.leave(); return }
        captions.append(captionSample(cues[next])); next += 1
    }
}
group.wait()
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
guard writer.status == .completed else { fail("\(writer.error.map { "\($0)" } ?? "writing failed")") }

let result = AVURLAsset(url: output)
print("Wrote \(output.lastPathComponent): \(String(format: "%.1f", result.duration.seconds))s, tracks: \(result.tracks.map { $0.mediaType.rawValue }.joined(separator: ", ")), caption options: \(result.mediaSelectionGroup(forMediaCharacteristic: .legible)?.options.count ?? 0), cues: \(cues.count)")
