import SwiftUI

struct HostHomeView: View {
    @ObservedObject var store: PrototypeStore
    let isEditing: Bool
    let width: CGFloat
    let height: CGFloat
    let compact: Bool
    let open: (GuestDestination) -> Void
    let changed: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sizeCategory) private var sizeCategory
    @ScaledMetric(relativeTo: .body) private var tileHeight: CGFloat = 200
    @ScaledMetric(relativeTo: .body) private var featuredHeight: CGFloat = 290
    @State private var order: [String] = []
    @State private var dragging: String?
    @State private var dragOrigin = CGPoint.zero
    @State private var dragSize = CGSize.zero
    @State private var dragFeatured = false
    @State private var translation = CGSize.zero
    @State private var picking: HomeTile?
    @State private var showWifi = false
    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1) }
    private var tiles: [HomeTile] {
        let source = store.data.tiles.filter { isEditing || $0.isVisible }
        guard dragging != nil else { return source }
        return order.compactMap { id in source.first { $0.id == id } }
    }
    private var stacked: Bool { sizeCategory.isAccessibilityCategory || width < 552 }

    var body: some View {
        VStack(spacing: 20) {
            if isEditing {
                HStack {
                    Button { showWifi = true } label: {
                        Label(store.data.wifi.networkName, systemImage: "wifi").lineLimit(1)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                    }.floatingGlassControl().accessibilityLabel("Edit Wi-Fi, \(store.data.wifi.networkName)")
                    Spacer(minLength: 0)
                }
            }
            EditableText(value: store.data.greeting, isEditing: isEditing, label: "Welcome greeting", multiline: true) {
                store.updateGreeting($0)
            }
            .font(.system(size: compact ? 34 : (width < 636 ? 36 : 46), weight: .regular, design: .serif))
            .multilineTextAlignment(.center).padding(.vertical, compact ? 0 : 8).frame(maxWidth: .infinity)
            grid
        }
        .sheet(item: $picking) { tile in
            PropertyPhotoPicker(selected: tile.photo, upload: { data, ext in
                // Save off the main thread (photos can be several MB), then point the tile at the copy.
                let directory = store.photosDirectory, id = tile.id
                Task { @MainActor in
                    let saved = try? await Task.detached(priority: .userInitiated) {
                        try PrototypeStore.savePhoto(data, fileExtension: ext, into: directory)
                    }.value
                    if let photo = saved, store.setTilePhoto(id, photo) { changed("Photo changed") }
                }
            }) { photo in
                if photo != tile.photo, store.setTilePhoto(tile.id, photo) { changed("Photo changed") }
            }
        }
        .sheet(isPresented: $showWifi) { WifiEditor(store: store) }
        .onChange(of: isEditing) { editing in
            if !editing { picking = nil; showWifi = false; dragging = nil }
        }
        .onDisappear { dragging = nil }
    }

    private var grid: some View {
        let frames = slots(count: tiles.count)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                if let item = GuestDestination(rawValue: tile.id), frames.indices.contains(index) {
                    let rect = frames[index]
                    let active = dragging == tile.id
                    tileView(tile, item: item, featured: active ? dragFeatured : index == 2, size: active ? dragSize : rect.size)
                        .scaleEffect(active && !reduceMotion ? 1.02 : 1)
                        .shadow(color: .black.opacity(active ? 0.28 : 0), radius: active ? 20 : 0, y: 8)
                        .position(active ? CGPoint(x: dragOrigin.x + translation.width, y: dragOrigin.y + translation.height) : CGPoint(x: rect.midX, y: rect.midY))
                        .zIndex(active ? 1 : 0)
                        .transaction { if active { $0.animation = nil } }
                }
            }
        }
        .frame(height: frames.map(\.maxY).max() ?? 0)
        .coordinateSpace(name: "homeTiles")
    }

    private func tileView(_ tile: HomeTile, item: GuestDestination, featured: Bool, size: CGSize) -> some View {
        ZStack(alignment: .topTrailing) {
            Button { if dragging == nil { open(item) } } label: {
                ZStack(alignment: .bottomLeading) {
                    PropertyPhoto(name: tile.photo).saturation(tile.isVisible ? 1 : 0).opacity(tile.isVisible ? 1 : 0.45)
                    LinearGradient(colors: [.black.opacity(0.02), .black.opacity(0.18), .black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 7) {
                        if compact && !featured {
                            Label(item.title, systemImage: item.symbol).font(.system(.title3, design: .serif).weight(.medium))
                        } else {
                            Image(systemName: item.symbol).font(.title2).padding(.bottom, featured ? 8 : 0)
                            Text(item.title).font(.system(featured ? .largeTitle : .title2, design: .serif).weight(.medium))
                        }
                        if item == .guides { Text(item.subtitle).font(compact ? .caption : .subheadline) }
                        if featured { Label(item == .guides ? "Watch property guides" : "Open \(item.title)", systemImage: "arrow.right").font(.subheadline.weight(.semibold)).padding(.top, 16) }
                    }.foregroundColor(.white).padding(compact ? 18 : 22).padding(.top, isEditing ? 44 : 0)
                }
                .frame(width: size.width, height: size.height).clipped().cornerRadius(20)
                .contentShape(RoundedRectangle(cornerRadius: 20))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item == .guides ? "\(item.title). \(item.subtitle)" : item.title)
            .accessibilityIdentifier("\(item.rawValue)Tile")
            .highPriorityGesture(drag(tile.id), including: isEditing ? .all : .none)
            .hostOrderActions(editing: isEditing, earlier: { move(tile.id, by: -1) }, later: { move(tile.id, by: 1) })
            if isEditing {
                HStack(spacing: 6) {
                    Button { picking = tile } label: { Image(systemName: "photo").frame(width: 44, height: 44) }
                        .floatingGlassControl().accessibilityLabel("Change \(item.title) photo")
                    Button {
                        if store.setTileVisible(tile.id, !tile.isVisible) {
                            changed("\(item.title) \(tile.isVisible ? "hidden from" : "shown to") guests")
                        } else { announceHostChange("At least three Home tiles must stay visible.") }
                    } label: { Image(systemName: tile.isVisible ? "eye" : "eye.slash").frame(width: 44, height: 44) }
                        .floatingGlassControl().accessibilityLabel("\(tile.isVisible ? "Hide" : "Show") \(item.title)")
                        .disabled(tile.isVisible && store.data.tiles.filter(\.isVisible).count <= 3)
                }.padding(10)
            }
        }.frame(width: size.width, height: size.height).contentShape(Rectangle())
    }

    private func drag(_ id: String) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .named("homeTiles"))
            .onChanged { value in
                if dragging == nil {
                    order = store.data.tiles.map(\.id)
                    guard let index = order.firstIndex(of: id) else { return }
                    let rect = slots(count: order.count)[index]
                    dragOrigin = CGPoint(x: rect.midX, y: rect.midY)
                    dragSize = rect.size; dragFeatured = index == 2
                    dragging = id
                }
                guard dragging == id else { return }
                translation = value.translation
                swap(id, at: value.location)
            }
            .onEnded { value in
                guard dragging == id else { return }
                swap(id, at: value.predictedEndLocation)
                let flick = hypot(value.predictedEndLocation.x - value.location.x, value.predictedEndLocation.y - value.location.y) > 100
                let finalOrder = order
                withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: flick ? 0.86 : 1)) {
                    if finalOrder != store.data.tiles.map(\.id), store.reorderTiles(finalOrder) { changed("Home tiles reordered") }
                    dragging = nil; translation = .zero
                }
            }
    }

    private func swap(_ id: String, at point: CGPoint) {
        let frames = slots(count: order.count)
        guard let source = order.firstIndex(of: id), let target = frames.indices.first(where: { frames[$0].contains(point) }) ?? frames.indices.min(by: {
            hypot(frames[$0].midX - point.x, frames[$0].midY - point.y) < hypot(frames[$1].midX - point.x, frames[$1].midY - point.y)
        }), source != target else { return }
        withAnimation(spring) { order.swapAt(source, target) }
    }

    private func move(_ id: String, by offset: Int) {
        guard isEditing, let ids = CardOrder.moved(store.data.tiles.map(\.id), id: id, by: offset) else { return }
        withAnimation(spring) { if store.reorderTiles(ids) { changed("Home tiles reordered") } }
    }

    private func slots(count: Int) -> [CGRect] {
        let gap: CGFloat = 14
        if stacked {
            var y: CGFloat = 0
            return (0..<count).map { index in
                let h = index == 2 ? featuredHeight : tileHeight
                defer { y += h + gap }
                return CGRect(x: 0, y: y, width: width, height: h)
            }
        }
        let total = max(420, height - (isEditing ? 160 : 110))
        let top = count == 3 ? total : (total - gap) * 0.7
        let left = (width - gap) / 3
        let small = (top - gap) / 2
        var result = [CGRect(x: 0, y: 0, width: left, height: small),
                      CGRect(x: 0, y: small + gap, width: left, height: small),
                      CGRect(x: left + gap, y: 0, width: width - left - gap, height: top)]
        if count == 4 { result.append(CGRect(x: 0, y: top + gap, width: width, height: total - top - gap)) }
        if count == 5 {
            let half = (width - gap) / 2
            result.append(CGRect(x: 0, y: top + gap, width: half, height: total - top - gap))
            result.append(CGRect(x: half + gap, y: top + gap, width: half, height: total - top - gap))
        }
        return result
    }
}
