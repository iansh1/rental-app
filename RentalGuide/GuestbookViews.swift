import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct EntryCard: View {
    let entry: GuestbookEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let photo = entry.photo { PropertyPhoto(name: photo).frame(height: 240) }
            VStack(alignment: .leading, spacing: 12) {
                if entry.isSample { Text("FICTIONAL DEMO ENTRY").font(.caption2.weight(.bold)).foregroundColor(CoastalStyle.ocean) }
                if !entry.isSample && entry.photo != nil { Text("SAMPLE PROPERTY PHOTO").font(.caption2.weight(.bold)).foregroundColor(CoastalStyle.ocean) }
                Text(entry.note).font(.system(.title3, design: .serif)).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(entry.name).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(entry.date, style: .date).font(.caption).foregroundColor(CoastalStyle.muted)
                }
            }.padding(24)
        }.background(Color.white).cornerRadius(20).contentShape(RoundedRectangle(cornerRadius: 20))
    }
}

private struct GuestbookListRow: View {
    let entry: GuestbookEntry
    let stacked: Bool
    var hostControls: AnyView? = nil

    var body: some View {
        Group {
            if let photo = entry.photo {
                Group {
                    if stacked {
                        VStack(spacing: 0) {
                            FocusedPropertyPhoto(name: photo).frame(height: 220)
                            CoastalStyle.ink.opacity(0.14).frame(height: 1)
                            content(limited: false).padding(32).frame(maxWidth: .infinity)
                        }
                    } else {
                        HStack(spacing: 0) {
                            FocusedPropertyPhoto(name: photo).frame(maxWidth: .infinity, maxHeight: .infinity)
                            CoastalStyle.ink.opacity(0.14).frame(width: 1)
                            content(limited: true).padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(height: 320)
                    }
                }
                .background(Color.white)
                .overlay(Rectangle().strokeBorder(CoastalStyle.ink.opacity(0.14), lineWidth: 1))
                .contentShape(Rectangle())
            } else {
                content(limited: false)
                    .padding(.vertical, 40).padding(.horizontal, stacked ? 32 : 56)
                    .frame(maxWidth: .infinity)
                    .background(Color.white).cornerRadius(20)
                    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(CoastalStyle.ink.opacity(0.14), lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: 20))
            }
        }
        .foregroundColor(CoastalStyle.ink).multilineTextAlignment(.center)
    }

    private func content(limited: Bool) -> some View {
        VStack(spacing: 16) {
            if entry.isSample {
                Text("FICTIONAL DEMO ENTRY").font(.caption2.weight(.bold)).tracking(1).foregroundColor(CoastalStyle.ocean)
            }
            if !entry.isSample && entry.photo != nil {
                Text("SAMPLE PROPERTY PHOTO").font(.caption2.weight(.bold)).tracking(1).foregroundColor(CoastalStyle.ocean)
            }
            Text(entry.note).font(.system(.title3, design: .serif))
                .lineLimit(limited ? 5 : nil).truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                Text(entry.name).font(.subheadline.weight(.semibold))
                Text(entry.date, style: .date).font(.caption).foregroundColor(CoastalStyle.muted)
            }
            if let hostControls = hostControls { hostControls }
        }
    }
}

struct GuestbookView: View {
    @ObservedObject var store: PrototypeStore
    var isEditing = false
    var changed: (String) -> Void = { _ in }
    @Namespace private var sheetSource
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var composing = false
    @State private var selected: GuestbookEntry?
    @State private var currentEntryID = UUID()
    @State private var posted = false
    @Environment(\.sizeCategory) private var sizeCategory
    @ScaledMetric(relativeTo: .largeTitle) private var headingSize: CGFloat = 46
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    private var stacked: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact || sizeCategory.isAccessibilityCategory
        #else
        sizeCategory.isAccessibilityCategory
        #endif
    }
    private var entries: [GuestbookEntry] { isEditing ? store.data.orderedEntries : store.data.guestEntries }
    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            Group {
                if stacked {
                    VStack(alignment: .leading, spacing: 24) { introduction; if !isEditing { leaveMemoryButton } }
                } else {
                    HStack(alignment: .bottom, spacing: 28) {
                        introduction
                        Spacer(minLength: 0)
                        if !isEditing { leaveMemoryButton.fixedSize() }
                    }
                }
            }
            if posted { Label("Your memory is in the guestbook.", systemImage: "checkmark.circle.fill").foregroundColor(CoastalStyle.ocean) }
            if entries.isEmpty {
                Text("A fresh page awaits. Be the first to leave a memory.").coastalPanel()
            }
            ForEach(entries) { entry in
                if isEditing {
                    GuestbookListRow(entry: entry, stacked: true, hostControls: AnyView(controls(entry)))
                        .opacity(entry.isHidden ? 0.55 : 1)
                } else {
                    Button { currentEntryID = entry.id; selected = entry } label: { GuestbookListRow(entry: entry, stacked: stacked) }
                        .coastalSheetSource(entry.id.uuidString, in: sheetSource, reduceMotion: reduceMotion)
                        .buttonStyle(.plain).accessibilityLabel("Read memory by \(entry.name): \(entry.note)")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $composing) {
            MemoryComposer(store: store) { posted = true }
                .coastalSheetTransition("memory", in: sheetSource, reduceMotion: reduceMotion)
        }
        #if os(iOS)
        .fullScreenCover(item: $selected) { _ in
            memoryViewer.ignoresSafeArea().statusBarHidden()
        }
        #else
        .sheet(item: $selected) { _ in
            memoryViewer.frame(minWidth: 820, minHeight: 700)
        }
        #endif
    }

    private func controls(_ entry: GuestbookEntry) -> some View {
        VStack(spacing: 10) {
            HStack {
                if !entry.isReviewed { Text("New").font(.caption.weight(.semibold)) }
                if entry.isPinned { Label("Pinned", systemImage: "pin.fill").font(.caption.weight(.semibold)) }
                if entry.isHidden { Text("Hidden from guests").font(.caption.weight(.semibold)) }
            }.foregroundColor(CoastalStyle.ocean)
            // Centred under the centred memory text; stacked at accessibility sizes so nothing clips.
            Group {
                if sizeCategory.isAccessibilityCategory { VStack(spacing: 8) { controlButtons(entry) } }
                else { HStack(spacing: 8) { controlButtons(entry) } }
            }.buttonStyle(HostCapsuleStyle())
        }
    }

    @ViewBuilder private func controlButtons(_ entry: GuestbookEntry) -> some View {
        if !entry.isReviewed {
            Button("Keep") { if store.moderateEntry(entry.id) { changed("Memory kept") } }
        }
        Button { if store.moderateEntry(entry.id, pinned: !entry.isPinned) { changed(entry.isPinned ? "Memory unpinned" : "Memory pinned") } } label: {
            Label(entry.isPinned ? "Unpin" : "Pin", systemImage: entry.isPinned ? "pin.slash" : "pin")
        }
        Button(entry.isHidden ? "Show" : "Hide") {
            if store.moderateEntry(entry.id, hidden: !entry.isHidden) { changed(entry.isHidden ? "Memory shown" : "Memory hidden") }
        }
        Button("Remove") { if store.remove(entry) { changed("Memory removed") } }
            .buttonStyle(HostCapsuleStyle(destructive: true)).accessibilityLabel("Remove entry by \(entry.name)")
    }

    private var memoryViewer: some View {
        MemoryViewer(entries: store.data.guestEntries, currentEntryID: $currentEntryID)
            .coastalSheetTransition(currentEntryID.uuidString, in: sheetSource, reduceMotion: reduceMotion)
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("GUESTBOOK").font(.system(size: headingSize, weight: .medium, design: .serif)).tracking(3.5)
                .accessibilityAddTraits(.isHeader)
            Text(stacked
                 ? "A shared collection of favorite moments from others’ — and your — stay."
                 : "A shared collection of favorite moments\nfrom others’ — and your — stay.")
                .font(.body).foregroundColor(CoastalStyle.muted)
                .fixedSize(horizontal: !stacked, vertical: true)
        }
    }

    private var leaveMemoryButton: some View {
        Button { composing = true; posted = false } label: { Label("Leave a memory", systemImage: "square.and.pencil") }
            .buttonStyle(CoastalButton())
            .coastalSheetSource("memory", in: sheetSource, reduceMotion: reduceMotion)
            .accessibilityIdentifier("leaveMemoryButton")
    }

}

private struct MemoryViewer: View {
    let entries: [GuestbookEntry]
    @Binding var currentEntryID: UUID
    @State private var photoMode = false
    @State private var windowBottomInset: CGFloat = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { geo in
            pages(size: geo.size, safeAreaInsets: EdgeInsets(
                top: geo.safeAreaInsets.top,
                leading: geo.safeAreaInsets.leading,
                bottom: max(geo.safeAreaInsets.bottom, windowBottomInset),
                trailing: geo.safeAreaInsets.trailing))
        }
        .ignoresSafeArea()
        .background(Color(red: 0.06, green: 0.11, blue: 0.14).ignoresSafeArea())
        #if os(iOS)
        .background(MemoryWindowInsetReader(bottomInset: $windowBottomInset).allowsHitTesting(false))
        #endif
        .onChange(of: currentEntryID) { _ in photoMode = false }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44)
            }
            .floatingGlassControl(memoryViewer: true).accessibilityLabel("Close memory")
            .padding(24).opacity(photoMode ? 0 : 1)
            .allowsHitTesting(!photoMode).accessibilityHidden(photoMode)
        }
    }

    private func pages(size: CGSize, safeAreaInsets: EdgeInsets) -> some View {
        ZStack {
            #if os(iOS)
            if #available(iOS 17, *) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(entries) { entry in
                                MemoryPage(entry: entry, photoMode: $photoMode, size: size, safeAreaInsets: safeAreaInsets)
                                    .frame(width: size.width, height: size.height)
                                    .id(entry.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollIndicators(.hidden)
                    .scrollPosition(id: Binding<UUID?>(
                        get: { currentEntryID },
                        set: { if let id = $0 { currentEntryID = id } }))
                    .ignoresSafeArea()
                    .onChange(of: size) { _ in
                        // Re-align the selected page after its dimensions change.
                        proxy.scrollTo(currentEntryID, anchor: .leading)
                    }
                }
            } else {
                TabView(selection: $currentEntryID) {
                    ForEach(entries) { entry in
                        MemoryPage(entry: entry, photoMode: $photoMode, size: size, safeAreaInsets: safeAreaInsets)
                            .tag(entry.id)
                            .ignoresSafeArea()
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea()
            }
            #else
            if let entry = entries.first(where: { $0.id == currentEntryID }) {
                MemoryPage(entry: entry, photoMode: $photoMode, size: size, safeAreaInsets: safeAreaInsets)
            }
            #endif
        }
        .frame(width: size.width, height: size.height)
    }
}

#if os(iOS)
// A full-bleed SwiftUI reader can report zero safe-area insets. Keep the
// window's real home-indicator inset independently for the text padding.
private struct MemoryWindowInsetReader: UIViewRepresentable {
    @Binding var bottomInset: CGFloat

    func makeUIView(context: Context) -> InsetView {
        let view = InsetView()
        view.changed = { value in
            DispatchQueue.main.async {
                if self.bottomInset != value { self.bottomInset = value }
            }
        }
        return view
    }

    func updateUIView(_ uiView: InsetView, context: Context) {}

    final class InsetView: UIView {
        var changed: ((CGFloat) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            reportInset()
        }
        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            reportInset()
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            reportInset()
        }
        private func reportInset() {
            if let window = window { changed?(window.safeAreaInsets.bottom) }
        }
    }
}
#endif

private struct MemoryPage: View {
    let entry: GuestbookEntry
    @Binding var photoMode: Bool
    let size: CGSize
    let safeAreaInsets: EdgeInsets
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .title) private var noteSize: CGFloat = 34
    private var strongScrim: Bool { reduceTransparency || contrast == .increased }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let photo = entry.photo {
                let ratio = photoRatio(photo)
                let kind = layout(ratio: ratio, size: size)
                let rect = photoRect(ratio: ratio, size: size, kind: kind)
                FocusedPropertyPhoto(name: photo)
                    .frame(width: rect.width, height: rect.height)
                    .clipped().contentShape(Rectangle())
                    .onTapGesture { togglePhotoMode() }
                    .accessibilityElement()
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(photoMode ? "Show memory" : "Show full photo")
                    .accessibilityAction { togglePhotoMode() }
                    .position(x: rect.midX, y: rect.midY)
                    .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1), value: kind)
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(strongScrim ? 0.95 : 0.7), location: 0.35),
                    .init(color: .black.opacity(strongScrim ? 0.98 : 0.85), location: 1)
                ], startPoint: .top, endPoint: .bottom)
                .frame(height: size.height * 0.55)
                .opacity(photoMode || kind != .immersive ? 0 : 1).allowsHitTesting(false)
                Group {
                    if kind == .immersive {
                        memoryText(photo: true)
                    } else {
                        let area = textRect(ratio: ratio, size: size, kind: kind)
                        memoryText(photo: true, centeredSize: area.size)
                            .frame(width: area.width, height: area.height)
                            .position(x: area.midX, y: area.midY)
                    }
                }
                    .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1), value: kind)
                    .opacity(photoMode ? 0 : 1).allowsHitTesting(!photoMode).accessibilityHidden(photoMode)
            } else {
                CoastalStyle.sand
                memoryText(photo: false)
            }
        }
        .frame(width: size.width, height: size.height).clipped()
        .ignoresSafeArea()
    }

    private func togglePhotoMode() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1)) {
            photoMode.toggle()
        }
    }

    private func memoryText(photo: Bool, centeredSize: CGSize? = nil) -> some View {
        let centered = centeredSize != nil
        let textHeight = centeredSize.map { max(0, $0.height - 64) } ?? (photo ? max(0, size.height * 0.45 - 72 - safeAreaInsets.bottom) : max(0, size.height - 160))
        return ScrollView {
            VStack(spacing: 18) {
                if entry.isSample || entry.photo != nil {
                    Text(entry.isSample ? "FICTIONAL DEMO ENTRY" : "SAMPLE PROPERTY PHOTO")
                        .font(.caption.weight(.bold)).tracking(1.2)
                        .foregroundColor(photo ? Color(red: 0.75, green: 0.88, blue: 0.91) : CoastalStyle.ocean)
                }
                Text(entry.note).font(.system(size: noteSize, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 8) {
                    Text(entry.name).font(.headline.weight(.semibold))
                    Text(entry.date, style: .date).font(.subheadline).opacity(photo ? 0.85 : 1)
                }
            }
            .multilineTextAlignment(.center).foregroundColor(photo ? .white : CoastalStyle.ink)
            .frame(maxWidth: 640)
            .padding(.horizontal, centered ? 72 : min(72, size.width * 0.09))
            .frame(maxWidth: .infinity)
            .frame(minHeight: textHeight, alignment: photo && !centered ? .bottom : .center)
            .background(photo && !centered && strongScrim ? Color.black.opacity(0.95) : Color.clear)
        }
        .frame(maxHeight: textHeight)
        .padding(.vertical, centered ? 32 : 0)
        .padding(.bottom, centered ? 0 : (photo ? 72 + safeAreaInsets.bottom : 80))
    }

    private enum LayoutKind { case immersive, top, side }

    private func layout(ratio: CGFloat, size: CGSize) -> LayoutKind {
        if ratio > 1.05 && size.height > size.width { return .top }
        if ratio < 0.95 && size.width > size.height { return .side }
        return .immersive
    }

    private func photoRect(ratio: CGFloat, size: CGSize, kind: LayoutKind) -> CGRect {
        if photoMode {
            let height = min(size.width / ratio, size.height)
            return CGRect(x: (size.width - height * ratio) / 2, y: (size.height - height) / 2, width: height * ratio, height: height)
        }
        switch kind {
        case .top: return CGRect(x: 0, y: 0, width: size.width, height: min(size.width / ratio, size.height * 0.62))
        case .side: return CGRect(x: 0, y: 0, width: min(size.height * ratio, size.width * 0.58), height: size.height)
        case .immersive: return CGRect(origin: .zero, size: size)
        }
    }

    private func textRect(ratio: CGFloat, size: CGSize, kind: LayoutKind) -> CGRect {
        if kind == .top {
            let height = min(size.width / ratio, size.height * 0.62)
            return CGRect(x: 0, y: height, width: size.width, height: size.height - height)
        }
        let width = min(size.height * ratio, size.width * 0.58)
        return CGRect(x: width, y: 0, width: size.width - width, height: size.height)
    }

    private func photoRatio(_ name: String) -> CGFloat { FocusedPhotoCache.shared.ratio(name) }

}

struct MemoryComposer: View {
    @ObservedObject var store: PrototypeStore
    let onPosted: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var id = UUID()
    @State private var name = ""
    @State private var note = ""
    @State private var photo: String?
    @State private var preview = false
    @State private var discard = false
    @State private var saving = false
    private enum Field: Hashable { case name, note }
    @FocusState private var editing: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var dirty: Bool { !name.isEmpty || !note.isEmpty || photo != nil }
    private var valid: Bool { !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var entry: GuestbookEntry {
        GuestbookEntry(id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "A happy guest" : name,
                       note: note, photo: photo, date: Date(), isSample: false)
    }
    var body: some View {
        VStack(spacing: 0) {
            CoastalSheetHeader(title: preview ? "Preview your memory" : "Leave a memory", closeLabel: "Cancel memory") {
                if dirty { discard = true } else { dismiss() }
            }
            Divider().opacity(0.3)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Future visitors can read your entry on this shared device. Only share what you’re comfortable leaving in the guestbook.")
                        .foregroundColor(CoastalStyle.muted)
                    if preview {
                        EntryCard(entry: entry)
                        if photo != nil { Text("Selected image: sample property photo.").font(.caption).foregroundColor(CoastalStyle.muted) }
                        HStack {
                            Button("Keep editing") { changePreview(false) }.buttonStyle(CoastalButton(secondary: true))
                            Spacer()
                            Button {
                                guard !saving else { return }
                                saving = true
                                if store.post(id: id, name: name, note: note, photo: photo) { onPosted(); dismiss() }
                                else { saving = false }
                            } label: { Label("Post memory", systemImage: "checkmark") }
                            .buttonStyle(CoastalButton()).disabled(saving || !valid).accessibilityIdentifier("postMemoryButton")
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Your name (optional)").font(.headline)
                            TextField("A happy guest", text: $name).textFieldStyle(.roundedBorder).focused($editing, equals: .name).accessibilityIdentifier("guestNameField")
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Your memory").font(.headline)
                            TextEditor(text: $note).focused($editing, equals: .note).frame(height: 160).padding(8).background(Color.white).cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(CoastalStyle.ocean.opacity(0.25)))
                                .accessibilityLabel("Your memory").accessibilityIdentifier("memoryNoteField")
                        }
                        Text("Add a sample property photo (optional)").font(.headline)
                        HStack(spacing: 12) {
                            ForEach(["balcony", "pool", "grounds"], id: \.self) { item in
                                Button { photo = photo == item ? nil : item } label: {
                                    PropertyPhoto(name: item).frame(height: 100).cornerRadius(12)
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(photo == item ? CoastalStyle.ocean : .clear, lineWidth: 4))
                                        .overlay(alignment: .topTrailing) {
                                            if photo == item { Image(systemName: "checkmark.circle.fill").foregroundColor(.white).padding(8) }
                                        }
                                }.buttonStyle(.plain).accessibilityLabel("\(item) sample photo").accessibilityValue(photo == item ? "Selected" : "Not selected")
                            }
                        }
                        if photo != nil { Button("Remove photo") { photo = nil }.foregroundColor(CoastalStyle.ocean) }
                        Text("Phone uploads and personal photo selection will come later. This demo uses bundled property photos.").font(.footnote).foregroundColor(CoastalStyle.muted)
                        Button("Preview memory") { changePreview(true) }.buttonStyle(CoastalButton()).disabled(!valid).opacity(valid ? 1 : 0.5)
                            .accessibilityIdentifier("previewMemoryButton")
                    }
                    if let error = store.errorMessage { Label(error, systemImage: "exclamationmark.circle").foregroundColor(.red).font(.footnote) }
                }.padding(24)
            }
        }.demoSheetSize()
            .background(CoastalStyle.sand).foregroundColor(CoastalStyle.ink)
            .coastalSheetPresentation()
            .interactiveDismissDisabled(dirty)
            .alert("Discard this memory?", isPresented: $discard) {
                Button("Keep editing", role: .cancel) { }
                Button("Discard", role: .destructive) { dismiss() }
            } message: { Text("Your unfinished entry has not been posted.") }
    }
    private func changePreview(_ value: Bool) {
        editing = nil
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { preview = value }
    }

}
