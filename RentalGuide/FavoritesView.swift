import SwiftUI

/// Recommended spots: one swipeable spot at a time, a full-width photo over its details.
struct FavoritesView: View {
    @ObservedObject var store: PrototypeStore
    var isEditing = false
    var changed: (String) -> Void = { _ in }
    let availableWidth: CGFloat
    let landscape: Bool
    /// The page's side padding; the photo panel extends past it to the screen edges.
    var edgeInset: CGFloat = 32
    @State private var selectedID: String?
    @State private var newPlaceID: String?
    @State private var picking: FavoritePlace?
    @State private var panelHeight: CGFloat = 640
    @State private var swiping = false
    @State private var swipeEnded = Date.distantPast
    @GestureState private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.hostEditingSession) private var session
    @Environment(\.sizeCategory) private var sizeCategory
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 34
    private var places: [FavoritePlace] { isEditing ? store.data.places : store.data.visiblePlaces }
    private var selection: Int { places.firstIndex { $0.id == selectedID } ?? 0 }
    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1) }
    /// Photo beside the details in landscape, so a whole spot fits on screen.
    private var sideBySide: Bool { landscape && availableWidth >= 850 && !sizeCategory.isAccessibilityCategory }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RuledPageHeading(title: "Recommended spots", intro: "A collection of locations near the Airbnb with great sights and/or fun times! Swipe across to view each recommended spot and information on it!")
            if places.isEmpty {
                Text("Recommended spots will appear here.").foregroundColor(CoastalStyle.muted).padding(.top, 44)
            } else {
                carousel.padding(.top, landscape ? 28 : 36)
                // Always shown, even for a single spot, so the page keeps the same shape.
                CarouselPager(count: places.count, selection: selection, availableWidth: availableWidth, itemName: "spot", select: select)
                    .padding(.top, landscape ? 20 : 40)
            }
            if isEditing {
                Button { add() } label: { Label("Add a spot", systemImage: "plus") }.buttonStyle(HostCapsuleStyle())
                    .frame(maxWidth: .infinity).padding(.top, 32)
            }
        }
        .sheet(item: $picking) { item in
            PropertyPhotoPicker(selected: item.photo, upload: { data, ext in
                // Save off the main thread (photos can be several MB), then point the spot at the copy.
                let directory = store.photosDirectory, id = item.id
                Task { @MainActor in
                    let saved = try? await Task.detached(priority: .userInitiated) {
                        try PrototypeStore.savePhoto(data, fileExtension: ext, into: directory)
                    }.value
                    if let photo = saved { edit(id, \.photo, photo) }
                }
            }) { photo in edit(item.id, \.photo, photo) }
        }
        .onChange(of: isEditing) { _ in picking = nil; reconcileSelection() }
        .onChange(of: places.map(\.id)) { _ in reconcileSelection() }
    }

    private var carousel: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(places.enumerated()), id: \.element.id) { index, place in
                    panel(place, index: index, width: width)
                        .frame(width: width)
                        .accessibilityHidden(index != selection)
                        .allowsHitTesting(index == selection)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .offset(x: -CGFloat(selection) * width + drag)
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 20)
                .updating($drag) { value, state, _ in
                    guard !isEditing, places.count > 1,
                          abs(value.translation.width) > abs(value.translation.height) else { return }
                    let beyondEdge = (selection == 0 && value.translation.width > 0)
                        || (selection == places.count - 1 && value.translation.width < 0)
                    state = value.translation.width * (beyondEdge ? 0.2 : 1)
                }
                .onChanged { _ in if !swiping { swiping = true } }
                .onEnded { value in
                    swiping = false; swipeEnded = Date()
                    guard !isEditing, abs(value.translation.width) > abs(value.translation.height) else { return }
                    let travel = value.predictedEndTranslation.width
                    if abs(travel) > width * 0.18 { select(selection + (travel < 0 ? 1 : -1)) }
                }, including: isEditing ? .subviews : .all)
        }
        .frame(height: panelHeight).clipped()
        .onPreferenceChange(SpotPanelHeight.self) { height in
            if height > 0 { panelHeight = height }
        }
        // Full-bleed, as designed: past the page padding to the screen edges.
        .padding(.horizontal, -edgeInset)
    }

    @ViewBuilder private func panel(_ place: FavoritePlace, index: Int, width: CGFloat) -> some View {
        let content = Group {
            if sideBySide {
                HStack(alignment: isEditing ? .top : .center, spacing: 0) {
                    photo(place).frame(width: width / 2, height: 384)
                    details(place, index: index, ruleWidth: min(340, width * 0.32))
                        .frame(maxWidth: .infinity).padding(.horizontal, 40).padding(.vertical, 24)
                }
            } else {
                VStack(spacing: 0) {
                    photo(place).frame(height: min(420, width * 0.39))
                    details(place, index: index, ruleWidth: min(520, width * 0.64))
                        .frame(maxWidth: .infinity).padding(.horizontal, 40).padding(.top, 26).padding(.bottom, 28)
                }
            }
        }
        content
            .fixedSize(horizontal: false, vertical: true)
            // Measured before the frame below, so every panel matches the tallest one's natural height.
            .background(GeometryReader { measured in
                Color.clear.preference(key: SpotPanelHeight.self, value: measured.size.height)
            })
            .frame(maxWidth: .infinity, minHeight: panelHeight, alignment: .top)
            .background(Color.white)
            .opacity(isEditing && !place.isVisible ? 0.55 : 1)
            .hostOrderActions(editing: isEditing, earlier: { move(place.id, by: -1) }, later: { move(place.id, by: 1) })
            .contextMenu {
                if isEditing {
                    Button("Move earlier") { move(place.id, by: -1) }.disabled(index == 0)
                    Button("Move later") { move(place.id, by: 1) }.disabled(index == places.count - 1)
                }
            }
    }

    private func photo(_ place: FavoritePlace) -> some View {
        PropertyPhoto(name: place.photo)
            .clipped().contentShape(Rectangle())
            .accessibilityHidden(false)
            .accessibilityLabel(isTomoka(place) ? "Sandy shoreline and palms along the Tomoka River" : place.title)
            .overlay(alignment: .bottomTrailing) { if isTomoka(place) { credit } }
            .overlay(alignment: .topTrailing) {
                if isEditing {
                    // Labelled, so hosts can find it: opens the property photos plus upload from this device.
                    Button { session?.flush(); picking = place } label: { Label("Choose photo", systemImage: "photo.on.rectangle") }
                        .buttonStyle(HostCapsuleStyle())
                        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
                        .padding(12)
                        .accessibilityIdentifier("chooseSpotPhotoButton")
                }
            }
    }

    /// The Creative Commons credit stays on the photo it belongs to.
    private var credit: some View {
        Button { open(URL(string: "https://commons.wikimedia.org/wiki/File:Tomoka_River_Shoreline01.jpg")!) } label: {
            Text("Tomoka River · moultriecreek / CC BY 2.0")
                .font(.caption2).foregroundColor(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(CoastalStyle.ink.opacity(0.72), in: RoundedRectangle(cornerRadius: 4))
                // Invisible margin makes the small credit a full-size touch target.
                .padding(.vertical, 10).padding(.horizontal, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Photo credit: moultriecreek, Creative Commons Attribution 2.0")
        .accessibilityRemoveTraits(.isButton).accessibilityAddTraits(.isLink)
    }

    @ViewBuilder private func details(_ place: FavoritePlace, index: Int, ruleWidth: CGFloat) -> some View {
        if isEditing {
            editor(place, index: index, ruleWidth: ruleWidth)
        } else {
            VStack(spacing: 0) {
                Text(place.title).font(.system(size: titleSize, weight: .semibold, design: .serif))
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                rule(ruleWidth).padding(.top, 14)
                if !place.description.isEmpty {
                    Text(place.description).font(.title3).italic().lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 680).padding(.top, 16)
                }
                contact(place).padding(.top, 14)
            }
            .foregroundColor(CoastalStyle.ink)
            .multilineTextAlignment(.center)
        }
    }

    private func contact(_ place: FavoritePlace) -> some View {
        VStack(spacing: 0) {
            if let url = place.directionsURL {
                Button { open(url) } label: {
                    Label {
                        Text(place.singleLineAddress).fixedSize(horizontal: false, vertical: true)
                    } icon: { Image(systemName: "mappin.and.ellipse") }
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("\(place.singleLineAddress). Directions in Maps")
                .accessibilityRemoveTraits(.isButton).accessibilityAddTraits(.isLink)
                .accessibilityIdentifier("favoriteDirectionsLink")
            }
            if let url = place.websiteURL {
                Button { open(url) } label: {
                    Label(WebAddress.label(url), systemImage: "info.circle").frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("\(place.title) website")
                .accessibilityRemoveTraits(.isButton).accessibilityAddTraits(.isLink)
                .accessibilityIdentifier("favoriteWebsiteLink")
            }
        }
        .buttonStyle(SpotLinkStyle())
        .font(.body)
    }

    private func editor(_ place: FavoritePlace, index: Int, ruleWidth: CGFloat) -> some View {
        VStack(spacing: 18) {
            HStack {
                // Labelled capsules, so they don't read as the pager's own arrows.
                Button { move(place.id, by: -1) } label: { Label("Move", systemImage: "arrow.left") }
                    .accessibilityLabel("Move earlier").disabled(index == 0).opacity(index == 0 ? 0.4 : 1)
                Spacer()
                Button { move(place.id, by: 1) } label: { HStack(spacing: 6) { Text("Move"); Image(systemName: "arrow.right") } }
                    .accessibilityLabel("Move later").disabled(index == places.count - 1).opacity(index == places.count - 1 ? 0.4 : 1)
            }.buttonStyle(HostCapsuleStyle())
            EditableText(value: place.title, isEditing: true, label: "Spot name", placeholder: "Spot name", multiline: true, focusOnAppear: place.id == newPlaceID) { edit(place.id, \.title, $0) }
                .font(.system(size: titleSize, weight: .semibold, design: .serif))
            rule(ruleWidth)
            EditableText(value: place.description, isEditing: true, label: "Description", placeholder: "Why guests will like it", multiline: true) { edit(place.id, \.description, $0) }
                .font(.title3.italic())
            // Leading-aligned, so each icon stays beside its own text.
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Image(systemName: "mappin.and.ellipse").foregroundColor(CoastalStyle.ocean).accessibilityHidden(true)
                    EditableText(value: place.address, isEditing: true, label: "Address", placeholder: "Address", multiline: true) { edit(place.id, \.address, $0) }
                }
                HStack(spacing: 10) {
                    Image(systemName: "info.circle").foregroundColor(CoastalStyle.ocean).accessibilityHidden(true)
                    EditableText(value: place.website, isEditing: true, label: "Website", placeholder: "Website") { edit(place.id, \.website, $0) }
                }
            }
            .multilineTextAlignment(.leading).frame(maxWidth: 560)
            HStack {
                Button(place.isVisible ? "Hide" : "Show") { session?.flush(); edit(place.id, \.isVisible, !place.isVisible) }
                Button("Remove") { remove(place.id) }.buttonStyle(HostCapsuleStyle(destructive: true))
            }.buttonStyle(HostCapsuleStyle())
        }
        .foregroundColor(CoastalStyle.ink)
        .multilineTextAlignment(.center)
    }

    private func rule(_ width: CGFloat) -> some View {
        Rectangle().fill(CoastalStyle.ink.opacity(contrast == .increased ? 1 : 0.7))
            .frame(width: width, height: 1).accessibilityHidden(true)
    }

    private func isTomoka(_ place: FavoritePlace) -> Bool { place.isExample && place.photo == "tomoka-river" }

    private func open(_ url: URL) {
        // A swipe that ends over a link must not also open it.
        guard !swiping, Date().timeIntervalSince(swipeEnded) > 0.3 else { return }
        openURL(url)
    }
    private func select(_ index: Int) {
        withAnimation(motion) {
            session?.flush()
            if !places.isEmpty { selectedID = places[min(max(index, 0), places.count - 1)].id }
            newPlaceID = nil
        }
    }
    private func add() {
        session?.flush(); let id = UUID().uuidString
        if store.addPlace(id: id) { newPlaceID = id; selectedID = id; changed("Spot added") }
    }
    private func edit<Value>(_ id: String, _ key: WritableKeyPath<FavoritePlace, Value>, _ value: Value) {
        guard var item = store.data.places.first(where: { $0.id == id }) else { return }
        item[keyPath: key] = value
        if store.updatePlace(item) { changed("Spot updated") }
    }
    private func reconcileSelection() {
        if !places.contains(where: { $0.id == selectedID }) { selectedID = places.first?.id }
    }
    private func remove(_ id: String) {
        session?.flush()
        let index = places.firstIndex(where: { $0.id == id }) ?? 0
        let remaining = places.filter { $0.id != id }
        let neighbour = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
        if store.removePlace(id) { selectedID = neighbour; newPlaceID = nil; changed("Spot removed") }
    }
    private func move(_ id: String, by offset: Int) {
        session?.flush()
        guard let ids = CardOrder.moved(store.data.places.map(\.id), id: id, by: offset) else { return }
        withAnimation(motion) {
            selectedID = id
            if store.reorderPlaces(ids) { changed("Spots reordered") }
        }
    }
}

/// Address and website rows: immediate dimming on press, no motion for a reading screen.
private struct SpotLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(CoastalStyle.ocean)
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

private struct SpotPanelHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
