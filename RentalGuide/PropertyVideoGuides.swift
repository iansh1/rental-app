import SwiftUI
import AVKit

struct PropertyVideoGuide: Identifiable {
    let id: String
    let title: String
    let summary: String
    let photo: String

    var videoURL: URL? {
        Bundle.main.url(forResource: id, withExtension: "mp4", subdirectory: "Videos")
    }

    static let all = GuideItem.defaults.map { PropertyVideoGuide(id: $0.id, title: $0.title, summary: $0.summary, photo: $0.photo) }

}

struct PropertyVideoLibraryView: View {
    @ObservedObject var store: PrototypeStore
    var isEditing = false
    var changed: (String) -> Void = { _ in }
    @State private var picking: GuideItem?
    @State private var dragging: String?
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

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Video guides").font(.system(.largeTitle, design: .serif))
            Text("A little help, whenever you need it.").foregroundColor(CoastalStyle.muted)
            LazyVGrid(columns: sizeCategory.isAccessibilityCategory
                      ? [GridItem(.flexible())]
                      : [GridItem(.adaptive(minimum: 280), spacing: 18)], spacing: 18) {
                ForEach(items) { item in
                    let guide = PropertyVideoGuide(id: item.id, title: item.title, summary: item.summary, photo: item.photo)
                    if isEditing {
                        editor(item, guide: guide)
                            .onDrag { session?.flush(); dragging = item.id; return NSItemProvider(object: item.id as NSString) }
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
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(guide.title). Watch guide.")
                        .accessibilityIdentifier("videoGuide-\(guide.id)")
                    } else {
                        card(guide)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(guide.title). Video coming soon.")
                            .accessibilityIdentifier("videoGuide-\(guide.id)")
                    }
                }
            }
        }
        .sheet(item: $picking) { item in
            PropertyPhotoPicker(selected: item.photo, allowsNoPhoto: true) { photo in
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
    private func editor(_ item: GuideItem, guide: PropertyVideoGuide) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            PropertyVideoCover(photo: item.photo).frame(height: 180).clipped().contentShape(Rectangle()).cornerRadius(16)
                .overlay(alignment: .topTrailing) { HostPhotoButton { session?.flush(); picking = item }.padding(10) }
            EditableText(value: item.title, isEditing: true, label: "Guide title", placeholder: "Guide title", multiline: true) { text in edit(item.id) { $0.title = text } }
                .font(.title2.weight(.medium))
            EditableText(value: item.summary, isEditing: true, label: "Guide summary", placeholder: "Guide summary", multiline: true) { text in edit(item.id) { $0.summary = text } }
                .font(.subheadline)
            Text(guide.videoURL == nil ? "No video yet. Guests see Video coming soon." : "Video ready")
                .font(.caption).foregroundColor(CoastalStyle.ocean)
            if !item.isVisible { Text("Hidden from guests").font(.caption.weight(.semibold)) }
            Button(item.isVisible ? "Hide" : "Show") { session?.flush(); edit(item.id) { $0.isVisible.toggle() } }
                .buttonStyle(HostCapsuleStyle())
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.white).cornerRadius(20)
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
    @ViewBuilder private func card(_ guide: PropertyVideoGuide) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                PropertyVideoCover(photo: guide.photo)
                Color.black.opacity(0.22)
                Image(systemName: guide.videoURL == nil ? "video" : "play.fill")
                    .font(.title).foregroundColor(.white)
                    .frame(width: 58, height: 58).background(Color.black.opacity(0.45)).clipShape(Circle())
            }.frame(height: 180).clipped().cornerRadius(16)
            Text(guide.title).font(.title2.weight(.medium))
            Text(guide.videoURL == nil ? "Video coming soon" : "Watch guide")
                .font(.subheadline.weight(.semibold)).foregroundColor(CoastalStyle.ocean)
            Text(guide.summary).font(.subheadline).foregroundColor(CoastalStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white).cornerRadius(20)
    }

}

private struct PropertyVideoCover: View {
    let photo: String
    var body: some View {
        if photo.isEmpty {
            ZStack {
                CoastalStyle.pale
                Image(systemName: "fork.knife").font(.system(size: 80)).foregroundColor(CoastalStyle.ocean.opacity(0.25))
            }.accessibilityHidden(true)
        } else { PropertyPhoto(name: photo) }
    }
}

#if os(macOS)
private struct PropertyVideoPlayerView: View {
    let guide: PropertyVideoGuide
    @State private var player: AVPlayer?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player = player {
                VideoPlayer(player: player)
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
            player = newPlayer
            newPlayer.play()
            await selectGuideCaptions(item, player: newPlayer)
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
#endif

@MainActor
private func selectGuideCaptions(_ item: AVPlayerItem, player: AVPlayer) async {
    let group: AVMediaSelectionGroup?
    do { group = try await item.asset.loadMediaSelectionGroup(for: .legible) }
    catch { group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) }
    guard !Task.isCancelled, player.currentItem === item else { return }
    if let group = group,
       let option = group.options.first(where: { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }) ?? group.options.first {
        item.select(option, in: group)
    }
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
            await selectGuideCaptions(item, player: player)
            guard !Task.isCancelled, let self = self, let controller = controller,
                  self.controller === controller, presenter.view.window != nil,
                  presenter.presentedViewController == nil,
                  !presenter.isBeingDismissed else { self?.stop(); return }
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            presenter.present(controller, animated: true) {
                if UIApplication.shared.applicationState == .active { player.play() }
            }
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
