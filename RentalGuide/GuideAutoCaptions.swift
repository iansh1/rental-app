import SwiftUI
import AVFoundation
import AVKit
import Speech

/// A caption line the host can correct before it is written into the video.
struct GuideCaptionDraft: Identifiable, Equatable {
    let id = UUID()
    var start: Double
    var end: Double
    var text: String
}

/// On-device transcription of a guide video's sound into caption lines (iOS 26 / macOS 26).
@available(iOS 26, macOS 26, *)
enum GuideAutoCaptions {
    enum Progress: Equatable { case preparing, downloading(Double), transcribing(Double) }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static var isAvailable: Bool { SpeechTranscriber.isAvailable }

    // Caption lines stay readable: about two lines of text, a few seconds each.
    private static let maxCharacters = 84
    private static let maxSeconds = 6.0
    private static let minSeconds = 1.5

    static func transcribe(_ video: URL, update: @escaping @MainActor (Progress) -> Void) async throws -> [GuideCaptionDraft] {
        await update(.preparing)
        guard await authorize() else { throw Failure("Allow Speech Recognition for this app in Settings to make captions.") }
        // The caption track is tagged English, so transcribe English.
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else {
            throw Failure("English transcription isn’t available on this device.")
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                            attributeOptions: [.audioTimeRange])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            let watch = Task { @MainActor in
                while !Task.isCancelled {
                    update(.downloading(request.progress.fractionCompleted))
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            defer { watch.cancel() }
            try await request.downloadAndInstall()
        }
        try Task.checkCancellation()

        let unreadable = Failure("Couldn’t read this video’s sound.")
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw unreadable }
        let asset = AVURLAsset(url: video)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw Failure("This video has no sound to transcribe.")
        }
        let duration = try await asset.load(.duration).seconds
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: try pcmSettings(for: format, or: unreadable))
        guard reader.canAdd(output) else { throw unreadable }
        reader.add(output)

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.prepareToAnalyze(in: format)
        await update(.transcribing(0))
        // Progress follows the transcriber, which runs behind the file reader.
        let collect = Task { () throws -> [SpeechTranscriber.Result] in
            var results: [SpeechTranscriber.Result] = []
            for try await result in transcriber.results where result.isFinal {
                results.append(result)
                if duration > 0 { await update(.transcribing(min(result.range.end.seconds / duration, 1))) }
            }
            return results
        }
        let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        do {
            try await analyzer.start(inputSequence: inputs)
            guard reader.startReading() else { throw reader.error ?? unreadable }
            while let sample = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
                guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { continue }
                buffer.frameLength = frames
                guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames),
                                                                   into: buffer.mutableAudioBufferList) == noErr else { continue }
                feed.yield(AnalyzerInput(buffer: buffer))
            }
            guard reader.status == .completed else { throw reader.error ?? unreadable }
            feed.finish()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            try Task.checkCancellation()
        } catch {
            feed.finish(); reader.cancelReading(); collect.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
        let lines = cues(from: try await collect.value)
        guard !lines.isEmpty else { throw Failure("No speech was found in this video.") }
        return lines
    }

    private static func authorize() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { done in
                SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
            }
        default: return false
        }
    }

    private static func pcmSettings(for format: AVAudioFormat, or failure: Failure) throws -> [String: Any] {
        let float: Bool
        switch format.commonFormat {
        case .pcmFormatInt16: float = false
        case .pcmFormatFloat32: float = true
        default: throw failure
        }
        return [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: Int(format.channelCount), AVLinearPCMBitDepthKey: float ? 32 : 16,
                AVLinearPCMIsFloatKey: float, AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: !format.isInterleaved]
    }

    /// Splits each transcribed phrase into short timed lines, breaking after sentences where possible.
    static func cues(from results: [SpeechTranscriber.Result]) -> [GuideCaptionDraft] {
        typealias Word = (text: String, start: Double, end: Double)
        var cues: [GuideCaptionDraft] = []
        for result in results {
            var words: [Word] = []
            for run in result.text.runs {
                let text = String(result.text[run.range].characters)
                if let range = run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self], range.isValid {
                    words.append((text, range.start.seconds, range.end.seconds))
                } else if !words.isEmpty {
                    words[words.count - 1].text += text // spaces and punctuation carry no time of their own
                } else {
                    words.append((text, result.range.start.seconds, result.range.start.seconds))
                }
            }
            func joined(_ part: ArraySlice<Word>) -> String {
                part.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            }
            func flush(_ part: ArraySlice<Word>) {
                let text = joined(part)
                guard !text.isEmpty, let first = part.first else { return }
                cues.append(GuideCaptionDraft(start: first.start, end: part.map(\.end).max() ?? first.end, text: text))
            }
            var line: [Word] = []
            for word in words {
                if let first = line.first,
                   joined(line[...] + [word]).count > maxCharacters || word.end - first.start > maxSeconds {
                    // End the line at a comma when there is one, so the next line starts a clause.
                    if let comma = line.indices.last(where: {
                        line[$0].text.trimmingCharacters(in: .whitespaces).hasSuffix(",") && joined(line[...$0]).count >= 20
                    }) {
                        flush(line[...comma]); line = Array(line[(comma + 1)...])
                    } else {
                        flush(line[...]); line = []
                    }
                }
                line.append(word)
                let text = joined(line[...])
                if text.count >= 30, let last = text.last, ".?!".contains(last) { flush(line[...]); line = [] }
            }
            flush(line[...])
        }
        cues.sort { $0.start < $1.start }
        // Hold short lines long enough to read, without running into the next one.
        for i in cues.indices {
            let next = i + 1 < cues.count ? cues[i + 1].start : .infinity
            cues[i].end = min(max(cues[i].end, cues[i].start + minSeconds), next)
        }
        return cues.filter { $0.end > $0.start }
    }
}

/// Generates captions, then lets the host check and correct each line against the video before saving.
@available(iOS 26, macOS 26, *)
struct GuideCaptionReview: View {
    let video: URL
    let save: ([GuideCaptionWriter.Cue]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var progress = GuideAutoCaptions.Progress.preparing
    @State private var drafts: [GuideCaptionDraft] = []
    @State private var ready = false
    @State private var failure: String?
    @State private var player: AVPlayer?

    private var cues: [GuideCaptionWriter.Cue] {
        drafts.compactMap { draft in
            let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : GuideCaptionWriter.Cue(start: draft.start, end: draft.end, text: text)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            CoastalSheetHeader(title: "Review captions", closeLabel: "Discard captions") { dismiss() }
            if let failure = failure {
                Text(failure).foregroundColor(CoastalStyle.ink).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if ready {
                review
            } else {
                status.frame(maxWidth: 420).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(24).background(CoastalStyle.sand)
        #if os(macOS)
        .frame(minWidth: 620, minHeight: 680)
        #endif
        .task { await generate() }
        .onDisappear { player?.pause() }
    }

    @ViewBuilder private var status: some View {
        switch progress {
        case .preparing: ProgressView("Preparing…")
        case .downloading(let value):
            // The download often reports no fraction; show a spinner until it does.
            if value > 0 { ProgressView(value: value) { Text("Downloading speech model…") } }
            else { ProgressView("Downloading speech model…") }
        case .transcribing(let value): ProgressView(value: value) { Text("Transcribing on this device…") }
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let player = player {
                VideoPlayer(player: player).aspectRatio(16 / 9, contentMode: .fit).frame(maxHeight: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 12)).frame(maxWidth: .infinity)
            }
            Text("Check each line against the video. Tap a time to play from there.")
                .font(.footnote).foregroundColor(CoastalStyle.muted)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach($drafts) { $draft in
                        row($draft)
                        Divider()
                    }
                }
            }
            HStack {
                Text("\(cues.count) lines").font(.footnote).foregroundColor(CoastalStyle.muted)
                Spacer()
                Button("Save captions") { player?.pause(); save(cues) }
                    .buttonStyle(CoastalButton()).disabled(cues.isEmpty)
            }
        }
    }

    private func row(_ draft: Binding<GuideCaptionDraft>) -> some View {
        let start = draft.wrappedValue.start
        return HStack(alignment: .firstTextBaseline, spacing: 16) {
            Button(timestamp(start)) {
                player?.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                player?.play()
            }
            .font(.body.monospacedDigit()).foregroundColor(CoastalStyle.ocean)
            .frame(minWidth: 56, minHeight: 44, alignment: .leading)
            .accessibilityLabel("Play from \(timestamp(start))")
            TextField("Caption", text: draft.text, axis: .vertical)
                .frame(minHeight: 44).accessibilityLabel("Caption at \(timestamp(start))")
            Button {
                let id = draft.wrappedValue.id
                drafts.removeAll { $0.id == id }
            } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                .foregroundColor(CoastalStyle.muted).accessibilityLabel("Remove caption at \(timestamp(start))")
        }.buttonStyle(.plain)
    }

    private func timestamp(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func generate() async {
        do {
            drafts = try await GuideAutoCaptions.transcribe(video) { progress = $0 }
            player = AVPlayer(url: video)
            ready = true
        } catch is CancellationError {
        } catch let error as GuideAutoCaptions.Failure {
            failure = error.errorDescription
        } catch {
            print("Auto captions failed:", error)
            failure = "Couldn’t make captions for this video. Try again, or add an SRT file instead."
        }
    }
}
