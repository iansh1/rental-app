import SwiftUI

struct FavoritesView: View {
    @ObservedObject var store: PrototypeStore
    var isEditing = false
    var changed: (String) -> Void = { _ in }
    @State private var selectedID: String?
    @State private var newPlaceID: String?
    @State private var picking: FavoritePlace?
    @State private var dragging: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hostEditingSession) private var session
    let availableWidth: CGFloat
    let landscape: Bool
    @Environment(\.sizeCategory) private var sizeCategory
    private var places: [FavoritePlace] { isEditing ? store.data.places : store.data.visiblePlaces }
    private var place: FavoritePlace { places.first { $0.id == selectedID } ?? places.first ?? FavoritePlace(id: "empty") }
    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1) }

    private var sideBySide: Bool {
        landscape && availableWidth >= 850 && !sizeCategory.isAccessibilityCategory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("Local favorites").font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            if !places.isEmpty {
                if sideBySide {
                    HStack(alignment: .center, spacing: 40) {
                        photo(place).frame(width: min(availableWidth, 1180) * 0.52, height: 460)
                        details(place).frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    photo(place).frame(height: min(420, availableWidth * 0.65))
                    details(place)
                }
            }
            if isEditing || places.count > 1 { thumbnails }
        }
        .sheet(item: $picking) { item in
            PropertyPhotoPicker(selected: item.photo) { photo in edit(item.id, \.photo, photo) }
        }
        .onChange(of: isEditing) { _ in picking = nil; dragging = nil; reconcileSelection() }
        .onChange(of: places.map(\.id)) { _ in reconcileSelection() }
        .frame(maxWidth: 1180, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private func photo(_ place: FavoritePlace) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PropertyPhoto(name: place.photo)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(false)
                .accessibilityLabel(place.isExample && place.photo == "tomoka-river" ? "Sandy shoreline and palms along the Tomoka River" : place.title)
                .overlay(alignment: .topTrailing) { if isEditing { HostPhotoButton { session?.flush(); picking = place }.padding(10) } }
            if place.isExample && place.photo == "tomoka-river" {
                HStack(spacing: 4) {
                    Text("Tomoka River ·")
                    Link("moultriecreek / CC BY 2.0", destination: URL(string: "https://commons.wikimedia.org/wiki/File:Tomoka_River_Shoreline01.jpg")!)
                        .accessibilityLabel("Photo credit and Creative Commons license")
                }
                .font(.caption2).foregroundColor(CoastalStyle.muted)
            }
        }.id(place.id).transition(.opacity).opacity(isEditing && !place.isVisible ? 0.55 : 1)
    }

    private func details(_ place: FavoritePlace) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Group {
                if isEditing {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if place.isExample { Text("EXAMPLE ·").tracking(1) }
                        EditableText(value: place.category, isEditing: true, label: "Category", placeholder: "Category") { edit(place.id, \.category, $0) }
                    }
                } else { Text((place.isExample ? "EXAMPLE · " : "") + place.category).tracking(1) }
            }.font(.caption.weight(.semibold)).foregroundColor(CoastalStyle.ocean)
            EditableText(value: place.title, isEditing: isEditing, label: "Place name", placeholder: "Place name", multiline: true, focusOnAppear: place.id == newPlaceID) { edit(place.id, \.title, $0) }.font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            if place.isExample {
                Text(LocalFavorite.exampleActivities.joined(separator: " · "))
                    .font(.subheadline.weight(.medium)).foregroundColor(CoastalStyle.ocean)
                    .fixedSize(horizontal: false, vertical: true)
            }
            EditableText(value: place.description, isEditing: isEditing, label: "Description", placeholder: "Why guests will like it", multiline: true) { edit(place.id, \.description, $0) }.font(.body).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            Divider().padding(.vertical, 4)
            Label {
                EditableText(value: place.address, isEditing: isEditing, label: "Address", placeholder: "Address", multiline: true) { edit(place.id, \.address, $0) }.fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "mappin.and.ellipse").foregroundColor(CoastalStyle.ocean)
            }
            .font(.subheadline).foregroundColor(CoastalStyle.muted)
            if isEditing {
                EditableText(value: place.website, isEditing: true, label: "Website", placeholder: "Website") { edit(place.id, \.website, $0) }
                if !place.isVisible { Text("Hidden from guests").font(.caption.weight(.semibold)) }
                HStack {
                    Button(place.isVisible ? "Hide" : "Show") { session?.flush(); edit(place.id, \.isVisible, !place.isVisible) }
                    Button("Remove") { removeSelected() }.buttonStyle(HostCapsuleStyle(destructive: true))
                }.buttonStyle(HostCapsuleStyle())
            } else { actions }
        }.id(place.id).transition(.opacity).opacity(isEditing && !place.isVisible ? 0.55 : 1)
    }

    @ViewBuilder private var actions: some View {
        if sizeCategory.isAccessibilityCategory || availableWidth < 400 {
            VStack(alignment: .leading, spacing: 12) { directions; website }
        } else {
            HStack(spacing: 28) { directions; website }
        }
    }

    @ViewBuilder private var directions: some View {
        if let url = place.directionsURL {
            Link(destination: url) {
                Label("Directions", systemImage: "arrow.turn.up.right")
            }
            .buttonStyle(FavoriteActionStyle())
            .accessibilityLabel("Directions to \(place.title) in Maps")
            .accessibilityIdentifier("favoriteDirectionsLink")
        }
    }

    @ViewBuilder private var website: some View {
        if let url = place.websiteURL {
            Link(destination: url) {
                Label("Website", systemImage: "arrow.up.right")
            }
            .buttonStyle(FavoriteActionStyle())
            .accessibilityLabel("\(place.title) official website")
            .accessibilityIdentifier("favoriteWebsiteLink")
        }
    }
    private var thumbnails: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(places) { item in
                    thumbnail(item)
                        .hostOrderActions(editing: isEditing, earlier: { move(item.id, by: -1) }, later: { move(item.id, by: 1) })
                }
                if isEditing {
                    Button {
                        session?.flush(); let id = UUID().uuidString
                        if store.addPlace(id: id) { newPlaceID = id; selectedID = id; changed("Place added") }
                    } label: { Label("Add a place", systemImage: "plus").padding().frame(minHeight: 72) }
                        .buttonStyle(HostCapsuleStyle())
                }
            }
        }
    }
    @ViewBuilder private func thumbnail(_ item: FavoritePlace) -> some View {
        if isEditing {
            thumbnailButton(item)
                .onDrag { session?.flush(); dragging = item.id; return NSItemProvider(object: item.id as NSString) }
                .onDrop(of: ["public.text"], delegate: HostCardDrop(target: item.id, source: $dragging, ids: store.data.places.map(\.id), save: reorder))
        } else { thumbnailButton(item) }
    }
    private func thumbnailButton(_ item: FavoritePlace) -> some View {
        Button {
            session?.flush()
            withAnimation(spring) { selectedID = item.id; newPlaceID = nil }
        } label: {
            PropertyPhoto(name: item.photo).frame(width: 100, height: 72).clipped().contentShape(Rectangle())
                .opacity(item.isVisible ? 1 : 0.55)
                .overlay(Rectangle().stroke(item.id == place.id ? CoastalStyle.ocean : Color.clear, lineWidth: 3))
        }.buttonStyle(.plain).accessibilityLabel(item.title.isEmpty ? "Untitled place" : item.title)
            .accessibilityValue(item.id == place.id ? "Selected" : "")
    }
    private func edit<Value>(_ id: String, _ key: WritableKeyPath<FavoritePlace, Value>, _ value: Value) {
        guard var item = store.data.places.first(where: { $0.id == id }) else { return }
        item[keyPath: key] = value
        if store.updatePlace(item) { changed("Place updated") }
    }
    private func reconcileSelection() {
        if !places.contains(where: { $0.id == selectedID }) { selectedID = places.first?.id }
    }
    private func removeSelected() {
        session?.flush()
        let id = place.id
        let index = places.firstIndex(where: { $0.id == id }) ?? 0
        let remaining = places.filter { $0.id != id }
        let neighbour = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
        if store.removePlace(id) { selectedID = neighbour; newPlaceID = nil; changed("Place removed") }
    }
    private func reorder(_ ids: [String]) {
        withAnimation(spring) { if store.reorderPlaces(ids) { changed("Places reordered") } }
    }
    private func move(_ id: String, by offset: Int) {
        session?.flush()
        if let ids = CardOrder.moved(store.data.places.map(\.id), id: id, by: offset) { reorder(ids) }
    }

}

private struct FavoriteActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundColor(CoastalStyle.ocean)
            .padding(.horizontal, 4).frame(minHeight: 48)
            .overlay(alignment: .bottom) {
                Rectangle().fill(CoastalStyle.ocean.opacity(0.35)).frame(height: 1)
            }
            .contentShape(Rectangle())
            // Immediate feedback works equally well for touch and keyboard;
            // reading content and repeatedly used external actions need no motion.
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}
