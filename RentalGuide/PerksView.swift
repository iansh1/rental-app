import SwiftUI

struct PerksView: View {
    @ObservedObject var store: PrototypeStore
    var isEditing = false
    var changed: (String) -> Void = { _ in }
    private var offers: [OfferItem] { isEditing ? store.data.offers : store.data.liveOffers }
    @State private var selectedID: String?
    @State private var newOfferID: String?
    @Environment(\.hostEditingSession) private var session
    private var selection: Int { offers.firstIndex { $0.id == selectedID } ?? 0 }
    @State private var showTerms = false
    @State private var cardHeight: CGFloat = 480
    @GestureState private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motion: Animation? {
        reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Perks & promos").font(.system(.largeTitle, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Text("Scan an offer with your phone.").font(.body)
            if offers.isEmpty {
                Text("Restaurant offers will appear here.").foregroundColor(CoastalStyle.muted)
            } else {
                GeometryReader { geometry in
                    let width = min(480, geometry.size.width * 0.84)
                    let stride = width + 20
                    HStack(alignment: .top, spacing: 20) {
                        ForEach(Array(offers.enumerated()), id: \.element.id) { index, offer in
                            RestaurantOfferCard(store: store, offer: offer, isEditing: isEditing, focusHeadline: offer.id == newOfferID, changed: changed, remove: { remove(offer.id) })
                                .hostOrderActions(editing: isEditing, earlier: { move(offer.id, by: -1) }, later: { move(offer.id, by: 1) })
                                .contextMenu {
                                    if isEditing {
                                        Button("Move earlier") { move(offer.id, by: -1) }.disabled(index == 0)
                                        Button("Move later") { move(offer.id, by: 1) }.disabled(index == offers.count - 1)
                                    }
                                }
                                .frame(width: width)
                                .fixedSize(horizontal: false, vertical: true)
                                .background(GeometryReader { card in
                                    Color.clear.preference(key: OfferCardHeight.self, value: card.size.height)
                                })
                                .accessibilityHidden(index != selection)
                                .allowsHitTesting(index == selection)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .offset(x: (geometry.size.width - width) / 2 - CGFloat(selection) * stride + drag)
                    .frame(width: geometry.size.width, alignment: .leading)
                    .contentShape(Rectangle())
                    .simultaneousGesture(DragGesture(minimumDistance: 20)
                        .updating($drag) { value, state, _ in
                            guard !isEditing, offers.count > 1,
                                  abs(value.translation.width) > abs(value.translation.height) else { return }
                            let beyondEdge = (selection == 0 && value.translation.width > 0)
                                || (selection == offers.count - 1 && value.translation.width < 0)
                            state = value.translation.width * (beyondEdge ? 0.2 : 1)
                        }
                        .onEnded { value in
                            guard !isEditing, abs(value.translation.width) > abs(value.translation.height) else { return }
                            let travel = value.predictedEndTranslation.width
                            if abs(travel) > width * 0.18 { select(selection + (travel < 0 ? 1 : -1)) }
                        }, including: isEditing ? .subviews : .all)
                }
                .frame(height: cardHeight).clipped()
                .onPreferenceChange(OfferCardHeight.self) { height in
                    if height > 0 { cardHeight = height }
                }

                if offers.count > 1 {
                    HStack(spacing: 16) {
                        Button { select(selection - 1) } label: {
                            Image(systemName: "chevron.left").frame(width: 44, height: 44)
                        }.disabled(selection == 0).accessibilityLabel("Previous offer")
                            .accessibilityIdentifier("previousOfferButton")
                        HStack(spacing: 2) {
                            ForEach(offers.indices, id: \.self) { index in
                                Button { select(index) } label: {
                                    Capsule().fill(index == selection ? CoastalStyle.ocean : CoastalStyle.ocean.opacity(0.25))
                                        .frame(width: index == selection ? 24 : 8, height: 8)
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .accessibilityLabel("Offer \(index + 1) of \(offers.count)")
                                .accessibilityValue(index == selection ? "Selected" : "")
                            }
                        }
                        Button { select(selection + 1) } label: {
                            Image(systemName: "chevron.right").frame(width: 44, height: 44)
                        }.disabled(selection == offers.count - 1).accessibilityLabel("Next offer")
                            .accessibilityIdentifier("nextOfferButton")
                    }
                    .buttonStyle(.plain).foregroundColor(CoastalStyle.ocean)
                    .frame(maxWidth: .infinity)
                }

                if !isEditing {
                DisclosureGroup("Offer terms", isExpanded: $showTerms) {
                    Text(offers[min(selection, offers.count - 1)].terms).font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12).fixedSize(horizontal: false, vertical: true)
                }
                .font(.body.weight(.semibold)).accentColor(CoastalStyle.ocean)
                .frame(maxWidth: 480).frame(maxWidth: .infinity)
                .accessibilityIdentifier("offerTermsDisclosure")
                }
            }
            if isEditing {
                Button {
                    session?.flush(); let id = UUID().uuidString
                    if store.addOffer(id: id) { newOfferID = id; selectedID = id; changed("Offer added") }
                } label: { Label("Add an offer", systemImage: "plus") }.buttonStyle(HostCapsuleStyle())
            }
        }
        .onChange(of: offers.map(\.id)) { _ in
            if !offers.contains(where: { $0.id == selectedID }) { selectedID = offers.first?.id }
            showTerms = false
        }
    }

    private func select(_ index: Int) {
        withAnimation(motion) {
            session?.flush()
            if !offers.isEmpty { selectedID = offers[min(max(index, 0), offers.count - 1)].id }
            newOfferID = nil
            showTerms = false
        }
    }
    private func move(_ id: String, by offset: Int) {
        session?.flush()
        guard let ids = CardOrder.moved(store.data.offers.map(\.id), id: id, by: offset) else { return }
        withAnimation(motion) {
            selectedID = id
            if store.reorderOffers(ids) { changed("Offers reordered") }
        }
    }
    private func remove(_ id: String) {
        session?.flush()
        let index = offers.firstIndex { $0.id == id } ?? 0
        let remaining = offers.filter { $0.id != id }
        let neighbour = remaining.isEmpty ? nil : remaining[min(index, remaining.count - 1)].id
        if store.removeOffer(id) { selectedID = neighbour; newOfferID = nil; changed("Offer removed") }
    }

}

private struct RestaurantOfferCard: View {
    @ObservedObject var store: PrototypeStore
    let offer: OfferItem
    var isEditing: Bool
    var focusHeadline: Bool
    let changed: (String) -> Void
    let remove: () -> Void
    @Environment(\.hostEditingSession) private var session
    private var qrImage: CGImage? { OfferQRCode.image(for: offer.qrPayload) }

    var body: some View {
        VStack(spacing: 18) {
            if let qrImage = qrImage {
                Image(qrImage, scale: 1, label: Text("\(offer.restaurant) QR code"))
                    .interpolation(.none).resizable().aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 250).padding(20).background(Color.white)
                    .accessibilityIdentifier("restaurantOfferQRCode")
            } else {
                Text("The example code is unavailable.")
            }
            EditableText(value: offer.headline, isEditing: isEditing, label: "Offer headline", placeholder: "Headline", multiline: true, focusOnAppear: focusHeadline) { edit(\.headline, $0) }.font(.system(.title, design: .serif))
                .accessibilityAddTraits(.isHeader)
            EditableText(value: offer.restaurant, isEditing: isEditing, label: "Restaurant", placeholder: "Restaurant", multiline: true) { edit(\.restaurant, $0) }.font(.body.weight(.semibold))
            if isEditing {
                EditableText(value: offer.terms, isEditing: true, label: "Offer terms", placeholder: "Terms", multiline: true) { edit(\.terms, $0) }
                if !offer.isLive { Text("Paused").font(.caption.weight(.semibold)) }
                HStack {
                    Button(offer.isLive ? "Pause" : "Make live") { session?.flush(); edit(\.isLive, !offer.isLive) }
                    Button("Remove", action: remove).buttonStyle(HostCapsuleStyle(destructive: true))
                }.buttonStyle(HostCapsuleStyle())
            }
            Text("Demo offer · Not redeemable").font(.caption).foregroundColor(CoastalStyle.ocean)
        }
        .multilineTextAlignment(.center)
        .padding(24).frame(maxWidth: .infinity)
        .background(Color.white).cornerRadius(24).opacity(isEditing && !offer.isLive ? 0.55 : 1)
    }
    private func edit<Value>(_ key: WritableKeyPath<OfferItem, Value>, _ value: Value) {
        guard var item = store.data.offers.first(where: { $0.id == offer.id }) else { return }
        item[keyPath: key] = value
        if store.updateOffer(item) { changed("Offer updated") }
    }
}

private struct OfferCardHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
