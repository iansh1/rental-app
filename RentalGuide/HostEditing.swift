import SwiftUI
import PhotosUI
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The shell flushes the focused draft before Undo, Peek, or locking.
final class HostEditingSession {
    private var pending: (UUID, () -> Void)?
    func activate(_ id: UUID, save: @escaping () -> Void) { pending = (id, save) }
    func finish(_ id: UUID) { if pending?.0 == id { pending = nil } }
    func flush() { pending?.1() }
    func clear() { pending = nil }
}

private struct HostEditingSessionKey: EnvironmentKey {
    static let defaultValue: HostEditingSession? = nil
}

extension EnvironmentValues {
    var hostEditingSession: HostEditingSession? {
        get { self[HostEditingSessionKey.self] }
        set { self[HostEditingSessionKey.self] = newValue }
    }
}

/// Drafts are local: a submit or focus change makes one store transaction.
struct EditableText: View {
    let value: String
    let isEditing: Bool
    let label: String
    var placeholder = ""
    var multiline = false
    var focusOnAppear = false
    let commit: (String) -> Void
    @State private var draft = ""
    @State private var lastSubmitted = ""
    @FocusState private var focused: Bool
    @State private var editorID = UUID()
    @Environment(\.hostEditingSession) private var session

    var body: some View {
        Group {
            if isEditing {
                field
                    .frame(minHeight: 44)
                    .textFieldStyle(.plain)
                    .foregroundColor(CoastalStyle.ink)
                    .focused($focused)
                    .accessibilityLabel(label)
                    .overlay(alignment: .bottom) {
                        DottedUnderline().stroke(CoastalStyle.ocean, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                            .frame(height: 1).offset(y: 3).allowsHitTesting(false)
                    }
                    .onSubmit { save() }
                    .onDisappear { session?.finish(editorID); save() }
                    .onChange(of: focused) { focused in
                        if focused { session?.activate(editorID, save: save) }
                        else { session?.finish(editorID); save() }
                    }
                    .onAppear { draft = value; lastSubmitted = value; if focusOnAppear { focused = true } }
            } else { Text(value) }
        }
        .onChange(of: value) { newValue in draft = newValue; lastSubmitted = newValue }
    }

    @ViewBuilder private var field: some View {
        if #available(iOS 16, macOS 13, *) {
            TextField(label, text: $draft, prompt: Text(placeholder).foregroundColor(CoastalStyle.ocean.opacity(0.65)), axis: multiline ? .vertical : .horizontal)
        } else if multiline {
            TextEditor(text: $draft).frame(minHeight: 72)
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text(placeholder).foregroundColor(CoastalStyle.ocean.opacity(0.65))
                            .padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                    }
                }
        } else { TextField(label, text: $draft, prompt: Text(placeholder).foregroundColor(CoastalStyle.ocean.opacity(0.65))) }
    }

    private func save() {
        guard draft != lastSubmitted else { return }
        lastSubmitted = draft
        commit(draft)
    }
}

private struct DottedUnderline: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(); path.move(to: .zero); path.addLine(to: CGPoint(x: rect.width, y: 0)); return path
    }
}

struct PropertyPhotoPicker: View {
    let selected: String
    var allowsNoPhoto = false
    /// A guide's video: the host can use one of its frames as the cover.
    var video: URL? = nil
    /// When set, the host can also pick an image from this device: called with its data and file extension.
    var upload: ((Data, String) -> Void)? = nil
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showFiles = false
    @State private var loading = false
    @State private var failed = false
    @State private var choosingFrame = false
    var body: some View {
        VStack(spacing: 0) {
            if choosingFrame, let video = video {
                CoastalSheetHeader(title: "Choose a frame", closeLabel: "Back to photos") { choosingFrame = false }
                GuideFrameChooser(video: video) { finish($0, "jpg") }.padding(24)
                Spacer(minLength: 0)
            } else {
                CoastalSheetHeader(title: "Choose a photo", closeLabel: "Close photos") { dismiss() }
                grid
            }
        }.background(CoastalStyle.sand).demoSheetSize().coastalSheetPresentation()
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { finish(data, url.pathExtension) } else { failed = true }
        }
    }

    private var grid: some View {
        ScrollView {
            if upload != nil { deviceSection.padding([.horizontal, .top], 24) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 16) {
                if selected.hasPrefix(PrototypeStore.uploadedPhotoPrefix) {
                    // The current uploaded photo, so it can be kept by closing or re-chosen.
                    Button { dismiss() } label: {
                        PropertyPhoto(name: selected).frame(height: 140).clipped().contentShape(Rectangle())
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundColor(.white)
                                    .padding(10).background(CoastalStyle.ocean, in: Circle())
                            }
                    }.buttonStyle(.plain).accessibilityLabel("Uploaded photo").accessibilityValue("Selected")
                }
                if allowsNoPhoto {
                    Button { choose(""); dismiss() } label: {
                        Label("No photo", systemImage: "photo.badge.minus").frame(maxWidth: .infinity, minHeight: 140)
                    }.buttonStyle(.plain).foregroundColor(CoastalStyle.ocean)
                        .accessibilityValue(selected.isEmpty ? "Selected" : "")
                }
                ForEach(HomeTile.photos, id: \.self) { photo in
                    Button {
                        choose(photo); dismiss()
                    } label: {
                        PropertyPhoto(name: photo).frame(height: 140).clipped().contentShape(Rectangle())
                            .overlay(alignment: .topTrailing) {
                                if selected == photo {
                                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundColor(.white)
                                        .padding(10).background(CoastalStyle.ocean, in: Circle())
                                }
                            }
                    }.buttonStyle(.plain).accessibilityLabel(photo.replacingOccurrences(of: "-", with: " "))
                        .accessibilityValue(selected == photo ? "Selected" : "")
                }
            }.padding(24)
        }
    }

    private var deviceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("From this device").font(.headline)
            HStack(spacing: 10) {
                if video != nil {
                    Button { choosingFrame = true } label: { Label("Video frame", systemImage: "film") }
                }
                if #available(iOS 16, macOS 13, *) {
                    DevicePhotosButton(started: { loading = true; failed = false }, loaded: finish, failed: { loading = false; failed = true })
                }
                Button { showFiles = true } label: { Label("Choose from Files", systemImage: "folder") }
            }.buttonStyle(HostCapsuleStyle()).disabled(loading)
            if loading { HStack { ProgressView(); Text("Loading photo…") }.font(.caption) }
            if failed { Text("That photo couldn’t be opened. Try another one.").font(.caption).foregroundColor(.red) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func finish(_ data: Data, _ ext: String) {
        loading = false
        upload?(data, ext)
        dismiss()
    }
}

/// Scrub through a guide video and keep one frame as a JPEG cover.
private struct GuideFrameChooser: View {
    let video: URL
    let use: (Data) -> Void
    @State private var duration = 0.0
    @State private var time = 0.0
    @State private var frame: CGImage?
    @State private var failed = false
    private let generator: AVAssetImageGenerator

    init(video: URL, use: @escaping (Data) -> Void) {
        self.video = video; self.use = use
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1920, height: 1920)
        let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance; generator.requestedTimeToleranceAfter = tolerance
        self.generator = generator
    }

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                CoastalStyle.pale
                if let frame = frame { Image(decorative: frame, scale: 1).resizable().scaledToFit() }
                else if failed { Text("This video’s frames couldn’t be read.").foregroundColor(CoastalStyle.muted) }
                else { ProgressView() }
            }
            .aspectRatio(16 / 9, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityElement().accessibilityLabel("Selected frame")
            if duration > 0 {
                HStack(spacing: 16) {
                    Text(timestamp(time)).monospacedDigit().frame(minWidth: 44, alignment: .leading)
                    Slider(value: $time, in: 0...duration).frame(minHeight: 44)
                        .accessibilityLabel("Frame position").accessibilityValue(timestamp(time))
                    Text(timestamp(duration)).monospacedDigit().foregroundColor(CoastalStyle.muted)
                }
            }
            Button("Use this frame") { save() }.buttonStyle(CoastalButton()).disabled(frame == nil)
        }
        .task {
            guard let seconds = try? await AVURLAsset(url: video).load(.duration).seconds, seconds.isFinite, seconds > 0 else {
                failed = true; return
            }
            duration = seconds
            time = min(1, seconds / 2) // the very first frame is often black
        }
        .task(id: time) {
            guard duration > 0 else { return }
            try? await Task.sleep(nanoseconds: 60_000_000) // let a slider drag settle
            guard !Task.isCancelled else { return }
            let image = await frame(at: time)
            guard !Task.isCancelled else { return }
            if let image = image { frame = image; failed = false } else if frame == nil { failed = true }
        }
    }

    private func frame(at seconds: Double) async -> CGImage? {
        let at = CMTime(seconds: seconds, preferredTimescale: 600)
        if #available(iOS 16, macOS 13, *) { return try? await generator.image(at: at).image }
        let generator = generator
        return await Task.detached(priority: .userInitiated) { try? generator.copyCGImage(at: at, actualTime: nil) }.value
    }

    private func save() {
        guard let frame = frame else { return }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { failed = true; return }
        CGImageDestinationAddImage(destination, frame, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { failed = true; return }
        use(data as Data)
    }

    private func timestamp(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

@available(iOS 16, macOS 13, *)
private struct DevicePhotosButton: View {
    let started: () -> Void
    let loaded: (Data, String) -> Void
    let failed: () -> Void
    @State private var item: PhotosPickerItem?
    var body: some View {
        PhotosPicker(selection: $item, matching: .images) { Label("Choose from Photos", systemImage: "photo.on.rectangle") }
            .onChange(of: item) { picked in
                guard let picked = picked else { return }
                started()
                let ext = picked.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                Task { @MainActor in
                    if let data = try? await picked.loadTransferable(type: Data.self) { loaded(data, ext) } else { failed() }
                    item = nil
                }
            }
    }
}

struct WifiEditor: View {
    @ObservedObject var store: PrototypeStore
    @Environment(\.dismiss) private var dismiss
    @State private var wifi: WifiConfiguration
    @State private var showPassword = false
    @State private var confirmDiscard = false
    @State private var saved = false
    init(store: PrototypeStore) { self.store = store; _wifi = State(initialValue: store.data.wifi) }
    private var dirty: Bool { wifi != store.data.wifi }
    var body: some View {
        VStack(spacing: 0) {
            CoastalSheetHeader(title: "Wi-Fi details", closeLabel: "Close Wi-Fi editor") {
                if dirty { confirmDiscard = true } else { dismiss() }
            }
            Form {
                Section(header: Text("Network name")) {
                    TextField("Network name", text: $wifi.networkName).frame(minHeight: 44).accessibilityLabel("Wi-Fi network name")
                        .accessibilityIdentifier("wifiNetworkField")
                }
                Section(header: Text("Password")) {
                    HStack {
                        Group {
                            if showPassword { TextField("Password", text: $wifi.password) }
                            else { SecureField("Password", text: $wifi.password) }
                        }.frame(minHeight: 44).accessibilityLabel("Wi-Fi password").accessibilityIdentifier("wifiPasswordField")
                        Button { showPassword.toggle() } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye").frame(width: 44, height: 44)
                        }.buttonStyle(.plain).accessibilityLabel(showPassword ? "Hide password" : "Show password")
                    }
                }
                Button("Save Wi-Fi details") {
                    saved = store.updateWifi(wifi)
                    if saved { wifi = store.data.wifi }
                }.buttonStyle(CoastalButton()).disabled(!wifi.isValid || !dirty).accessibilityIdentifier("saveWifiButton")
                if saved { Label("Wi-Fi details saved", systemImage: "checkmark.circle") }
                if let error = store.errorMessage { Text(error).foregroundColor(.red) }
            }
            .disableAutocorrection(true)
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .sandFormBackground()
        }.background(CoastalStyle.sand).foregroundColor(CoastalStyle.ink)
            .demoSheetSize().coastalSheetPresentation(dismissible: !dirty).interactiveDismissDisabled(dirty)
            .onChange(of: wifi) { _ in if dirty { saved = false } }
            .alert("Discard Wi-Fi changes?", isPresented: $confirmDiscard) {
                Button("Keep editing", role: .cancel) { }
                Button("Discard", role: .destructive) { dismiss() }
            } message: { Text("Your Wi-Fi details have unsaved changes.") }
    }
}

extension View {
    /// Forms draw their own white/grey backdrop; show the app's sand behind the rows instead.
    @ViewBuilder func sandFormBackground() -> some View {
        if #available(iOS 16, macOS 13, *) { scrollContentBackground(.hidden).background(CoastalStyle.sand) }
        else { background(CoastalStyle.sand) }
    }
}

func announceHostChange(_ message: String) {
    #if os(iOS)
    UIAccessibility.post(notification: .announcement, argument: message)
    #else
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                         userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    #endif
}

/// Shared by card collections that expose VoiceOver ordering actions.
enum CardOrder {
    static func moved<ID: Equatable>(_ ids: [ID], id: ID, by offset: Int) -> [ID]? {
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + offset) else { return nil }
        var result = ids; result.insert(result.remove(at: index), at: index + offset); return result
    }
}

private struct HostOrderActions: ViewModifier {
    let editing: Bool
    let earlier: () -> Void
    let later: () -> Void
    @ViewBuilder func body(content: Content) -> some View {
        if editing { content.accessibilityAction(named: "Move earlier", earlier).accessibilityAction(named: "Move later", later) }
        else { content }
    }
}

extension View {
    func hostOrderActions(editing: Bool, earlier: @escaping () -> Void, later: @escaping () -> Void) -> some View {
        modifier(HostOrderActions(editing: editing, earlier: earlier, later: later))
    }
}

/// Stable draft identities keep removal or undo from moving focus to another line.
struct EditableLines: View {
    let values: [String]
    let isEditing: Bool
    let addTitle: String
    let lineLabel: String
    let save: ([String]) -> Bool
    let removed: () -> Void
    private struct Line: Identifiable { let id: UUID; var text: String }
    @State private var lines: [Line] = []
    @State private var newLineID: UUID?
    @Environment(\.hostEditingSession) private var session

    var body: some View {
        Group {
            if isEditing {
                ForEach(lines) { line in
                    HStack(alignment: .top) {
                        EditableText(value: line.text, isEditing: true, label: lineLabel, placeholder: addTitle,
                                     multiline: true, focusOnAppear: line.id == newLineID) { text in
                            update(line.id, text: text)
                        }
                        Button {
                            session?.flush()
                            guard lines.contains(where: { $0.id == line.id }) else { return }
                            let next = lines.filter { $0.id != line.id }
                            if line.text.isEmpty { lines = next }
                            else if save(next.map(\.text)) { lines = next; removed() }
                        } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                        }.buttonStyle(.plain).foregroundColor(CoastalStyle.ocean).accessibilityLabel("Remove " + lineLabel.lowercased())
                    }
                }
                Button {
                    session?.flush()
                    let id = UUID(); newLineID = id; lines.append(Line(id: id, text: ""))
                } label: { Text(addTitle).frame(minHeight: 44).contentShape(Rectangle()) }.foregroundColor(CoastalStyle.ocean)
            } else { ForEach(Array(values.enumerated()), id: \.offset) { _, value in Text(value) } }
        }
        .onAppear { sync() }
        .onChange(of: values) { _ in sync() }
        .onChange(of: isEditing) { _ in sync() }
    }

    private func sync() {
        var available = lines
        lines = values.map { text in
            if let index = available.firstIndex(where: { $0.text == text }) { return available.remove(at: index) }
            return Line(id: UUID(), text: text)
        }
        newLineID = nil
    }

    private func update(_ id: UUID, text: String) {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var next = lines; next[index].text = clean
        next.removeAll { $0.text.isEmpty }
        if save(next.map(\.text)) {
            lines = next
            if clean.isEmpty { removed() }
        }
    }
}

/// Native observation leaves controls and text selection in charge of their own taps.
#if os(iOS)
struct HostBackgroundFocusDismissal: UIViewRepresentable {
    let enabled: Bool
    func makeUIView(context: Context) -> ObserverView { ObserverView() }
    func updateUIView(_ view: ObserverView, context: Context) { view.enabled = enabled }
    final class ObserverView: UIView, UIGestureRecognizerDelegate {
        var enabled = false
        private var tap: UITapGestureRecognizer?
        override func didMoveToWindow() {
            if let tap = tap { tap.view?.removeGestureRecognizer(tap) }
            guard let window = window else { return }
            let tap = UITapGestureRecognizer(target: self, action: #selector(endFocus))
            tap.cancelsTouchesInView = false; tap.delaysTouchesEnded = false; tap.delegate = self
            window.addGestureRecognizer(tap); self.tap = tap
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard enabled else { return false }
            var target = touch.view
            while let view = target {
                if view is UITextField || view is UITextView { return false }
                target = view.superview
            }
            return true
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
        @objc private func endFocus() { window?.endEditing(true) }
    }
}
#else
struct HostBackgroundFocusDismissal: NSViewRepresentable {
    let enabled: Bool
    func makeNSView(context: Context) -> ObserverView { ObserverView() }
    func updateNSView(_ view: ObserverView, context: Context) { view.enabled = enabled }
    final class ObserverView: NSView {
        var enabled = false
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            if let monitor = monitor { NSEvent.removeMonitor(monitor) }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self = self, self.enabled, let window = self.window, event.window === window else { return event }
                var target = window.contentView?.hitTest(window.contentView?.convert(event.locationInWindow, from: nil) ?? .zero)
                while let view = target {
                    if view is NSTextField || view is NSTextView { return event }
                    target = view.superview
                }
                window.makeFirstResponder(nil)
                return event
            }
        }
        deinit { if let monitor = monitor { NSEvent.removeMonitor(monitor) } }
    }
}
#endif

struct HostCapsuleStyle: ButtonStyle {
    var destructive = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold))
            .foregroundColor(destructive ? .red : CoastalStyle.ocean)
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(CoastalStyle.pale, in: Capsule()).opacity(configuration.isPressed ? 0.65 : 1)
    }
}

struct HostPhotoButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "photo").frame(width: 44, height: 44) }
            .buttonStyle(.plain).foregroundColor(CoastalStyle.ocean).background(CoastalStyle.sand, in: Circle())
            .accessibilityLabel("Change photo")
    }
}

/// A drop computes the final permutation and commits once; cancelled lifts never save.
struct HostCardDrop: DropDelegate {
    let target: String
    @Binding var source: String?
    let ids: [String]
    let save: ([String]) -> Void
    func validateDrop(info: DropInfo) -> Bool { source != nil }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool {
        defer { source = nil }
        guard let source = source, let from = ids.firstIndex(of: source), let to = ids.firstIndex(of: target), from != to else { return false }
        guard let provider = info.itemProviders(for: ["public.text"]).first else { return false }
        var order = ids; order.insert(order.remove(at: from), at: to)
        // Verify the native payload too, so an external drop cannot reuse a cancelled lift.
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let id = object as? String, id == source else { return }
            DispatchQueue.main.async { save(order) }
        }
        return true
    }
}

@available(iOS 16, macOS 13, *)
struct HostChipFlow: Layout {
    var spacing: CGFloat = 10
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? 760, subviews: subviews).0
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let points = arrange(width: bounds.width, subviews: subviews).1
        for (index, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + points[index].x, y: bounds.minY + points[index].y), proposal: ProposedViewSize(width: min(bounds.width, view.sizeThatFits(.unspecified).width), height: nil))
        }
    }
    private func arrange(width: CGFloat, subviews: Subviews) -> (CGSize, [CGPoint]) {
        var x: CGFloat = 0; var y: CGFloat = 0; var height: CGFloat = 0; var points: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width { x = 0; y += height + spacing; height = 0 }
            points.append(CGPoint(x: x, y: y)); x += size.width + spacing; height = max(height, size.height)
        }
        return (CGSize(width: width, height: y + height), points)
    }
}

struct HostDragHandle: View {
    var body: some View {
        Image(systemName: "line.3.horizontal").font(.body.weight(.semibold))
            .foregroundColor(CoastalStyle.ocean).frame(width: 44, height: 44)
            .background(CoastalStyle.pale, in: Circle()).contentShape(Circle())
            .accessibilityLabel("Reorder").accessibilityHint("Drag to move this card")
    }
}
