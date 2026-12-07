import SwiftUI
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers
import CoreTransferable

// Status and playback share the same definition of captions, including on iPadOS 15.
enum GuideVideoAsset {
    static func captionGroup(for asset: AVAsset) async -> AVMediaSelectionGroup? {
        if #available(iOS 16, macOS 13, *) {
            return try? await asset.loadMediaSelectionGroup(for: .legible)
        } else {
            return asset.mediaSelectionGroup(forMediaCharacteristic: .legible)
        }
    }
}

struct GuideVideoControls: View {
    @ObservedObject var store: PrototypeStore
    let item: GuideItem
    let videoURL: URL?
    let changed: (String) -> Void
    /// Show/hide sits beside the video buttons as an eye, like the prototype.
    let toggleVisibility: () -> Void
    let delete: () -> Void
    @Environment(\.hostEditingSession) private var session
    @State private var busy = false
    @State private var operation: Task<Void, Never>?
    @State private var hasCaptions: Bool?
    @State private var error: String?
    @State private var showChoices = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var importingCaptions = false
    @State private var showCaptionChoices = false
    @State private var showAutoCaptions = false
    private var canAutoCaption: Bool {
        if #available(iOS 26, macOS 26, *) { return GuideAutoCaptions.isAvailable }
        return false
    }
    @State private var showCamera = false
    private var srtType: UTType { UTType(filenameExtension: "srt") ?? .plainText }

    @ViewBuilder private var videoButtons: some View {
        Group {
            Button(videoURL == nil ? "Add video" : "Replace video") { session?.flush(); showChoices = true }
            if videoURL != nil && hasCaptions == false {
                Button("Add captions") {
                    session?.flush()
                    if canAutoCaption { showCaptionChoices = true } else { importingCaptions = true; showFiles = true }
                }
            }
            Button { session?.flush(); toggleVisibility() } label: {
                Image(systemName: item.isVisible ? "eye" : "eye.slash").frame(width: 20)
            }
            .accessibilityLabel(item.isVisible ? "Hide guide from guests" : "Show guide to guests")
        }.buttonStyle(HostCapsuleStyle()).disabled(busy).fixedSize()
    }

    private var deleteButton: some View {
        Button("Delete") { session?.flush(); delete() }
            .buttonStyle(HostCapsuleStyle(destructive: true)).fixedSize()
    }

    /// One row: video actions and the eye on the left, Delete on the right. When Add captions
    /// makes it too wide, Delete drops to its own row (iOS 16+ / macOS 13+).
    private var buttonRow: AnyView {
        let row = HStack { videoButtons; Spacer(minLength: 8); deleteButton }
        if #available(iOS 16, macOS 13, *) {
            return AnyView(ViewThatFits(in: .horizontal) {
                row
                VStack(alignment: .leading, spacing: 12) { HStack { videoButtons }; HStack { Spacer(); deleteButton } }
            })
        }
        return AnyView(row)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if busy { HStack { ProgressView(); Text("Adding video…") }.font(.caption) }
            buttonRow
                // Its own view: SwiftUI shows one confirmation dialog per view.
                .confirmationDialog("Captions", isPresented: $showCaptionChoices, titleVisibility: .visible) {
                    Button("Generate from the video’s sound") { showAutoCaptions = true }
                    Button("Choose an SRT file") { importingCaptions = true; showFiles = true }
                }
            if let error = error { Text(error).font(.caption).foregroundColor(.red) }
        }
        .confirmationDialog("Guide video", isPresented: $showChoices, titleVisibility: .visible) {
            if #available(iOS 16, macOS 13, *) { Button("Choose from Photos") { showPhotos = true } }
            Button("Choose from Files") { importingCaptions = false; showFiles = true }
            #if os(iOS)
            if GuideCamera.canRecordVideo {
                Button("Record video") { showCamera = true }
            }
            #endif
        }
        .sheet(isPresented: $showPhotos) {
            if #available(iOS 16, macOS 13, *) {
                GuidePhotosPicker { url in showPhotos = false; importVideo(url, temporary: true) }
            }
        }
        .sheet(isPresented: $showAutoCaptions) {
            if #available(iOS 26, macOS 26, *), let videoURL = videoURL {
                GuideCaptionReview(video: videoURL) { cues in
                    showAutoCaptions = false
                    let directory = store.videosDirectory
                    writeCaptions { try await GuideCaptionWriter.embed(source: videoURL, cues: cues, directory: directory) }
                }
            }
        }
        #if os(iOS)
        .sheet(isPresented: $showCamera) {
            GuideCamera { url in showCamera = false; if let url = url { importVideo(url) } }
                .ignoresSafeArea()
        }
        #endif
        // One importer: SwiftUI presents only one `.fileImporter` per view.
        .fileImporter(isPresented: $showFiles, allowedContentTypes: importingCaptions ? [srtType] : [.movie],
                      allowsMultipleSelection: false) { result in
            receive(result, captions: importingCaptions)
        }
        .onDisappear { operation?.cancel() }
        .task(id: videoURL) {
            hasCaptions = nil
            guard let videoURL = videoURL else { return }
            let group = await GuideVideoAsset.captionGroup(for: AVURLAsset(url: videoURL))
            guard !Task.isCancelled else { return }
            hasCaptions = group?.options.contains { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) } ?? false
        }
    }

    private func receive(_ result: Result<[URL], Error>, captions: Bool) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            if captions { embedCaptions(url) } else { importVideo(url) }
        case .failure(let failure):
            if (failure as NSError).code != NSUserCancelledError { error = "Couldn’t open that file. Try again." }
        }
    }
    private func importVideo(_ url: URL, temporary: Bool = false) {
        busy = true; error = nil
        let directory = store.videosDirectory
        operation = Task { @MainActor in
            defer { busy = false }
            do {
                let name = try await Task.detached(priority: .userInitiated) {
                    let access = url.startAccessingSecurityScopedResource()
                    defer {
                        if access { url.stopAccessingSecurityScopedResource() }
                        if temporary { try? FileManager.default.removeItem(at: url) }
                    }
                    return try PrototypeStore.copyVideo(from: url, into: directory)
                }.value
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
                    return
                }
                finish(name)
            } catch { self.error = "Couldn’t add that video. Try another file." }
        }
    }
    private func embedCaptions(_ url: URL) {
        guard let source = videoURL else { return }
        let directory = store.videosDirectory
        writeCaptions(failure: "Couldn’t add captions. Check the SRT file and try again.") {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            return try await GuideCaptionWriter.embed(source: source, srt: url, directory: directory)
        }
    }
    /// Runs a caption write off the main actor and swaps the guide to the new file.
    private func writeCaptions(failure: String = "Couldn’t add captions. Try again.",
                               _ write: @escaping @Sendable () async throws -> String) {
        busy = true; error = nil
        let directory = store.videosDirectory
        operation = Task { @MainActor in
            defer { busy = false }
            do {
                let name = try await Task.detached(priority: .userInitiated) { try await write() }.value
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
                    return
                }
                finish(name)
            } catch { self.error = failure }
        }
    }
    private func finish(_ name: String) {
        session?.flush()
        if store.setGuideVideo(item.id, video: name) { changed("Guide video updated") }
        else { error = "Couldn’t save the video. Try again." }
    }
}

@available(iOS 16, macOS 13, *)
private struct GuideMovieFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let source = received.file
            return try await Task.detached(priority: .userInitiated) {
                let directory = FileManager.default.temporaryDirectory
                let name = try PrototypeStore.copyVideo(from: source, into: directory)
                return GuideMovieFile(url: directory.appendingPathComponent(name))
            }.value
        }
    }
}

@available(iOS 16, macOS 13, *)
private struct GuidePhotosPicker: View {
    let choose: (URL) -> Void
    @State private var selection: PhotosPickerItem?
    @State private var loading = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 24) {
            CoastalSheetHeader(title: "Choose a video", closeLabel: "Close video picker") { dismiss() }
            PhotosPicker(selection: $selection, matching: .videos) { Label("Choose from Photos", systemImage: "photo.on.rectangle") }
                .buttonStyle(HostCapsuleStyle()).disabled(loading)
            if loading { ProgressView("Loading video…") }
            if let error = error { Text(error).foregroundColor(.red) }
            Spacer()
        }.padding(24).background(CoastalStyle.sand)
            .task(id: selection) {
                guard let selection = selection else { return }
                loading = true; error = nil
                do {
                    guard let file = try await selection.loadTransferable(type: GuideMovieFile.self) else {
                        throw CocoaError(.fileReadUnknown)
                    }
                    guard !Task.isCancelled else {
                        try? FileManager.default.removeItem(at: file.url)
                        return
                    }
                    choose(file.url)
                } catch { self.error = "Couldn’t load that video. Try again." }
                loading = false
            }
    }
}

#if os(iOS)
private struct GuideCamera: UIViewControllerRepresentable {
    /// The simulator can report a photo-only camera; asking it for movies throws.
    static var canRecordVideo: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
            && UIImagePickerController.availableMediaTypes(for: .camera)?.contains(UTType.movie.identifier) == true
    }
    let choose: (URL?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(choose: choose) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera; picker.mediaTypes = [UTType.movie.identifier]
        picker.cameraCaptureMode = .video; picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let choose: (URL?) -> Void
        init(choose: @escaping (URL?) -> Void) { self.choose = choose }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { choose(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            choose(info[.mediaURL] as? URL)
        }
    }
}
#endif
