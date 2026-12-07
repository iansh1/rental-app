import SwiftUI
import AVKit

struct PropertyVideoGuide: Identifiable {
    let id: String
    let title: String
    let summary: String
    let photo: String

    var uploadedURL: URL? = nil
    var videoURL: URL? { uploadedURL ?? Bundle.main.url(forResource: id, withExtension: "mp4", subdirectory: "Videos") }

    static let all = GuideItem.defaults.map { PropertyVideoGuide(id: $0.id, title: $0.title, summary: $0.summary, photo: $0.photo) }

}

struct PropertyVideoLibraryView: View {
    @ObservedObject var store: PrototypeStore
    var isEditing = false
    var changed: (String) -> Void = { _ in }
    @State private var picking: GuideItem?
    @State private var dragging: String?
    @State private var newGuideID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hostEditingSession) private var session
    private var items: [GuideItem] { isEditing ? store.data.guides : store.data.visibleGuides }

    #if os(iOS)
    @StateObject private var presentation = GuideVideoPresentation()
    #else
    @State private var selected: PropertyVideoGuide?
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.sizeCategory) private var sizeCategory
    let availableWidth: CGFloat
    let landscape: Bool

    /// Two large cards across, as designed; four in landscape so every guide stays on screen.
    private var columns: Int {
        if sizeCategory.isAccessibilityCategory || availableWidth < 560 { return 1 }
        return landscape && availableWidth >= 900 ? 4 : 2
    }
    private enum Slot: Identifiable {
        case guide(GuideItem), add
        var id: String { if case .guide(let item) = self { return item.id } else { return "add-guide" } }
    }
    private var slots: [Slot] { items.map(Slot.guide) + (isEditing ? [.add] : []) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RuledPageHeading(title: "Video guides", intro: "A few essential tips from the host to help you make the most of your stay. Tap a video to play it in full screen.")
            // Rows of HStacks rather than a lazy grid, so cards in a row share one height.
            VStack(spacing: 32) {
                ForEach(Array(stride(from: 0, to: slots.count, by: columns)), id: \.self) { start in
                    HStack(alignment: .top, spacing: 28) {
                        ForEach(slots[start..<min(start + columns, slots.count)]) { slot in
                            slotView(slot).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        }
                        ForEach(0..<max(0, start + columns - slots.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 32)
        }
        .sheet(item: $picking) { item in
            PropertyPhotoPicker(selected: item.photo, allowsNoPhoto: true,
                                video: PropertyVideoGuide(id: item.id, title: item.title, summary: item.summary, photo: item.photo,
                                                          uploadedURL: store.uploadedVideoURL(for: item)).videoURL,
                                upload: { data, ext in
                // Save off the main thread (photos can be several MB), then point the guide at the copy.
                let directory = store.photosDirectory, id = item.id
                Task { @MainActor in
                    let saved = try? await Task.detached(priority: .userInitiated) {
                        try PrototypeStore.savePhoto(data, fileExtension: ext, into: directory)
                    }.value
                    if let photo = saved { edit(id) { $0.photo = photo } }
                }
            }) { photo in
                edit(item.id) { $0.photo = photo }
            }
        }
        .onChange(of: isEditing) { if !$0 { picking = nil; dragging = nil } }
        #if os(iOS)
        .onChange(of: scenePhase) { if $0 == .background { presentation.pause() } }
        #else
        .sheet(item: $selected) { guide in
            PropertyVideoPlayerView(guide: guide).frame(width: 960, height: 600)
        }
        #endif
    }
    private var titleFont: Font { Font.system(columns == 4 ? .title2 : .title, design: .serif).weight(.semibold) }
    private var summaryFont: Font { columns == 4 ? .body : .title3 }

    @ViewBuilder private func slotView(_ slot: Slot) -> some View {
        switch slot {
        case .guide(let item):
            let guide = PropertyVideoGuide(id: item.id, title: item.title, summary: item.summary, photo: item.photo, uploadedURL: store.uploadedVideoURL(for: item))
            if isEditing {
                editor(item, guide: guide)
                    .onDrop(of: ["public.text"], delegate: HostCardDrop(target: item.id, source: $dragging, ids: store.data.guides.map(\.id), save: reorder))
                    .hostOrderActions(editing: true, earlier: { move(item.id, by: -1) }, later: { move(item.id, by: 1) })
            } else if guide.videoURL != nil {
                Button {
                    #if os(iOS)
                    presentation.present(guide)
                    #else
                    selected = guide
                    #endif
                } label: {
                    card(guide)
                }
                .buttonStyle(CardPressStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(guide.title). Watch guide.")
                .accessibilityIdentifier("videoGuide-\(guide.id)")
            } else {
                card(guide)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(guide.title). Video coming soon.")
                    .accessibilityIdentifier("videoGuide-\(guide.id)")
            }
        case .add:
            Button {
                session?.flush(); let id = UUID().uuidString
                if store.addGuide(id: id) { newGuideID = id; changed("Draft guide added. Guests can’t see it yet.") }
            } label: {
                Label("Add a guide", systemImage: "plus")
                    .frame(maxWidth: .infinity, maxHeight: .infinity).frame(minHeight: 180)
                    .foregroundColor(CoastalStyle.ocean)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(CoastalStyle.ocean, style: StrokeStyle(lineWidth: 2, dash: [6, 5])))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func thumbnail(_ photo: String, placeholderIcon: Bool = true) -> some View {
        // Landscape's single row of four gets taller covers, so the cards fill the screen's height too.
        Color.clear.aspectRatio(columns == 4 ? 4.0 / 5.0 : 4.0 / 3.0, contentMode: .fit)
            .overlay(PropertyVideoCover(photo: photo, showsIcon: placeholderIcon))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
    }

    private func editor(_ item: GuideItem, guide: PropertyVideoGuide) -> some View {
        VStack(spacing: 14) {
            thumbnail(item.photo)
                .overlay(alignment: .topLeading) {
                    HostDragHandle().padding(10)
                        .onDrag { session?.flush(); dragging = item.id; return NSItemProvider(object: item.id as NSString) } preview: {
                            card(guide).frame(width: 300)
                        }
                        .contextMenu {
                            Button("Move earlier") { move(item.id, by: -1) }.disabled(item.id == items.first?.id)
                            Button("Move later") { move(item.id, by: 1) }.disabled(item.id == items.last?.id)
                        }
                }
                .overlay(alignment: .topTrailing) { HostPhotoButton { session?.flush(); picking = item }.padding(10) }
            EditableText(value: item.title, isEditing: true, label: "Guide title", placeholder: "Guide title", multiline: true, focusOnAppear: item.id == newGuideID) { text in edit(item.id) { $0.title = text } }
                .font(titleFont)
            EditableText(value: item.summary, isEditing: true, label: "Guide summary", placeholder: "Guide summary", multiline: true) { text in edit(item.id) { $0.summary = text } }
                .font(summaryFont)
            GuideVideoControls(store: store, item: item, videoURL: guide.videoURL, changed: changed,
                               toggleVisibility: { edit(item.id) { $0.isVisible.toggle() } },
                               delete: { if store.removeGuide(item.id) { changed("Guide deleted") } })
        }
        .foregroundColor(CoastalStyle.ink)
        .multilineTextAlignment(.center)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
        .opacity(item.isVisible ? 1 : 0.55).accessibilityIdentifier("videoGuide-\(item.id)")
    }
    private func edit(_ id: String, _ update: (inout GuideItem) -> Void) {
        guard var item = store.data.guides.first(where: { $0.id == id }) else { return }
        update(&item)
        if store.updateGuide(item) { changed("Guide updated") }
    }
    private func reorder(_ ids: [String]) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1)) {
            if store.reorderGuides(ids) { changed("Guides reordered") }
        }
    }
    private func move(_ id: String, by offset: Int) {
        session?.flush()
        if let ids = CardOrder.moved(store.data.guides.map(\.id), id: id, by: offset) { reorder(ids) }
    }
    /// Large photo, underlined title, short summary: the whole card plays the guide.
    @ViewBuilder private func card(_ guide: PropertyVideoGuide) -> some View {
        VStack(spacing: 0) {
            // One icon per thumbnail: the placeholder's camera alone when there's neither photo nor video.
            let placeholderOnly = guide.photo.isEmpty && guide.videoURL == nil
            thumbnail(guide.photo, placeholderIcon: placeholderOnly)
                .overlay {
                    if !placeholderOnly {
                        Image(systemName: guide.videoURL == nil ? "video" : "play.fill")
                            .font(.title).foregroundColor(.white)
                            .frame(width: 64, height: 64).background(Color.black.opacity(0.45), in: Circle())
                    }
                }
            Text(guide.title).font(titleFont).underline()
                .fixedSize(horizontal: false, vertical: true).padding(.top, 16)
            if !guide.summary.isEmpty {
                Text(guide.summary).font(summaryFont)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            }
            if guide.videoURL == nil {
                Text("Video coming soon").font(.subheadline.weight(.semibold)).foregroundColor(CoastalStyle.ocean)
                    .padding(.top, 8)
            }
        }
        .foregroundColor(CoastalStyle.ink)
        .multilineTextAlignment(.center)
        .padding(16).padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
    }

}

private struct PropertyVideoCover: View {
    let photo: String
    var showsIcon = true
    var body: some View {
        if photo.isEmpty {
            ZStack {
                CoastalStyle.pale
                if showsIcon {
                    Image(systemName: "video").font(.system(size: 80, weight: .light)).foregroundColor(CoastalStyle.ocean.opacity(0.35))
                }
            }.accessibilityHidden(true)
        } else { PropertyPhoto(name: photo) }
    }
}

#if os(macOS)
private struct PropertyVideoPlayerView: View {
    let guide: PropertyVideoGuide
    @State private var player: AVPlayer?
    @State private var readyForDisplay = false
    @State private var hasCaptions = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player = player {
                GuidePlayerView(player: player) { readyForDisplay = true }
            }
        }
        .overlay(alignment: .topLeading) {
            Button { stop(); dismiss() } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44)
            }
            .floatingGlassControl(memoryViewer: true)
            .accessibilityLabel("Close video").padding(24)
        }
        .task {
            guard let url = guide.videoURL else { return }
            let item = AVPlayerItem(url: url)
            let newPlayer = AVPlayer(playerItem: item)
            // Otherwise the system caption preference (usually off) overrides the selection below.
            newPlayer.appliesMediaSelectionCriteriaAutomatically = false
            // Choose captions and let the item load before the view gets the player, so the
            // first cue is already selected when AVPlayerView starts rendering.
            hasCaptions = await selectGuideCaptions(item, player: newPlayer)
            await waitUntilReady(item)
            guard !Task.isCancelled else { return }
            player = newPlayer
            newPlayer.play()
        }
        // AVPlayerView's caption layer misses the cue already on screen, and it gives no signal
        // when that layer is live: a refresh at ready-for-display was still too early, 0.5 s
        // later worked. A second pass covers slower Macs.
        .onChange(of: readyForDisplay) { ready in
            guard ready, hasCaptions, let player = player, let item = player.currentItem else { return }
            Task {
                for delay: UInt64 in [500_000_000, 1_000_000_000] {
                    try? await Task.sleep(nanoseconds: delay)
                    guard !Task.isCancelled, self.player === player else { return }
                    await showCurrentCaption(item, player: player)
                }
            }
        }
        .onDisappear { stop() }
        .onChange(of: scenePhase) { if $0 == .background { player?.pause() } }
    }

    private func stop() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }
}

/// Apple's AVPlayerView, which VideoPlayer wraps, hosted directly so the guide can tell when
/// it is ready for display.
private struct GuidePlayerView: NSViewRepresentable {
    let player: AVPlayer
    let onReadyForDisplay: () -> Void

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.allowsPictureInPicturePlayback = false
        view.player = player
        context.coordinator.observation = view.observe(\.isReadyForDisplay, options: [.initial, .new]) { view, _ in
            guard view.isReadyForDisplay else { return }
            DispatchQueue.main.async { onReadyForDisplay() }
        }
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: Coordinator) {
        coordinator.observation?.invalidate()
        view.player = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var observation: NSKeyValueObservation? }
}
#endif

@MainActor @discardableResult
private func selectGuideCaptions(_ item: AVPlayerItem, player: AVPlayer) async -> Bool {
    let group = await GuideVideoAsset.captionGroup(for: item.asset)
    guard !Task.isCancelled, player.currentItem === item,
          let group = group,
          let option = group.options.first(where: { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) })
    else { return false }
    item.select(option, in: group)
    return true
}

@MainActor
private func waitUntilReady(_ item: AVPlayerItem) async {
    await waitFor(item, \.status) { $0 != .unknown }
}

private final class KVOWaitOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var observation: NSKeyValueObservation?
    private var finished = false
    func start(_ c: CheckedContinuation<Void, Never>, observe: (KVOWaitOnce) -> NSKeyValueObservation) {
        lock.lock(); continuation = c; let done = finished; lock.unlock()
        if done { c.resume(); return }
        let o = observe(self)
        lock.lock(); let late = finished; if !late { observation = o }; lock.unlock()
        if late { o.invalidate() }
    }
    func resume() {
        lock.lock(); finished = true; let c = continuation; continuation = nil
        let o = observation; observation = nil; lock.unlock()
        o?.invalidate()
        c?.resume()
    }
}

/// Waits for a KVO property to meet `done`. Combine's async `values` can drop a change that
/// lands between iterations (the item's status was missed and playback never started), so
/// this observes directly and resumes exactly once, also on cancellation.
@MainActor
private func waitFor<Object: NSObject, Value>(_ object: Object, _ keyPath: KeyPath<Object, Value>,
                                              until done: @escaping (Value) -> Bool) async {
    if done(object[keyPath: keyPath]) { return }
    let once = KVOWaitOnce()
    await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
            once.start(continuation) { once in
                object.observe(keyPath, options: [.initial, .new]) { object, _ in
                    if done(object[keyPath: keyPath]) { once.resume() }
                }
            }
        }
    } onCancel: { once.resume() }
}

/// A caption selection made before the item is ready is kept, but the cue already on screen
/// isn't drawn until the next seek, so the first line was missing until the guest scrubbed.
/// Once playback is ready, re-select the captions and seek in place so the renderer picks up
/// the current cue.
@MainActor
private func showCurrentCaption(_ item: AVPlayerItem, player: AVPlayer) async {
    await waitUntilReady(item)
    guard !Task.isCancelled, player.currentItem === item, item.status == .readyToPlay else { return }
    if let group = await GuideVideoAsset.captionGroup(for: item.asset),
       let option = item.currentMediaSelection.selectedMediaOption(in: group) {
        item.select(nil, in: group)
        item.select(option, in: group)
    }
    _ = await item.seek(to: item.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero)
}

#if os(iOS)
@MainActor
private final class GuideVideoPresentation: ObservableObject {
    private var controller: AVPlayerViewController?
    private var preparation: Task<Void, Never>?

    func present(_ guide: PropertyVideoGuide) {
        guard controller == nil, let url = guide.videoURL,
              let window = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).filter({ $0.activationState == .foregroundActive })
                .flatMap({ $0.windows }).first(where: { $0.isKeyWindow }),
              var presenter = window.rootViewController else { return }
        while let presented = presenter.presentedViewController { presenter = presented }
        guard !presenter.isBeingDismissed else { return }
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.appliesMediaSelectionCriteriaAutomatically = false
        // A plain AVPlayerViewController: subclassing it is unsupported, and a subclass made its
        // close button ignore taps during playback.
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        controller.modalPresentationStyle = .fullScreen
        // Already presented full screen; avoid a second embedded-player transition.
        controller.entersFullScreenWhenPlaybackBegins = false
        controller.exitsFullScreenWhenPlaybackEnds = false
        controller.allowsPictureInPicturePlayback = false
        // No zoom transition: on iPadOS 26 a zoom-presented AVPlayerViewController shows its
        // controls but ignores taps on them. The standard full-screen presentation works.
        let watcher = DismissalWatcher(frame: .zero)
        watcher.isUserInteractionEnabled = false
        watcher.onDismiss = { [weak self] in self?.stop() }
        controller.contentOverlayView?.addSubview(watcher)
        self.controller = controller
        preparation = Task { [weak self, weak controller] in
            let hasCaptions = await selectGuideCaptions(item, player: player)
            guard !Task.isCancelled, let self = self, let controller = controller,
                  self.controller === controller, presenter.view.window != nil,
                  presenter.presentedViewController == nil,
                  !presenter.isBeingDismissed else { self?.stop(); return }
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            presenter.present(controller, animated: true) {
                if UIApplication.shared.applicationState == .active { player.play() }
            }
            if hasCaptions { await showCurrentCaption(item, player: player) }
        }
    }

    func pause() { controller?.player?.pause() }

    private func stop() {
        preparation?.cancel()
        preparation = nil
        controller?.player?.pause()
        controller?.player?.replaceCurrentItem(with: nil)
        controller?.player = nil
        controller = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

// Lives in the player's contentOverlayView and reports when the player leaves the screen,
// so playback and the audio session stop however the guest closes it (X or swipe down).
private final class DismissalWatcher: UIView {
    var onDismiss: (() -> Void)?
    private var wasOnScreen = false
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { wasOnScreen = true }
        else if wasOnScreen { onDismiss?(); onDismiss = nil }
    }
}
#endif
