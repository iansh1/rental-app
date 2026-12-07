import SwiftUI

struct PerksView: View {
    @ObservedObject var store: PrototypeStore
    var isEditing = false
    var changed: (String) -> Void = { _ in }
    let availableWidth: CGFloat
    /// Landscape tightens the card so the whole offer and its pager fit without scrolling.
    var landscape = false
    private var offers: [OfferItem] { isEditing ? store.data.offers : store.data.liveOffers }
    @State private var selectedID: String?
    @State private var newOfferID: String?
    @State private var shownOffer: OfferItem?
    @State private var cardHeight: CGFloat = 600
    @State private var swiping = false
    @State private var swipeEnded = Date.distantPast
    @GestureState private var drag: CGFloat = 0
    @Namespace private var sheetSource
    @Environment(\.hostEditingSession) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var selection: Int { offers.firstIndex { $0.id == selectedID } ?? 0 }

    private var motion: Animation? {
        reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RuledPageHeading(title: "Perks and promos", intro: "A collection of great deals from local spots. Tap the offer for more information about the spot and where to redeem it! Any terms and conditions with the offer apply.")
            if offers.isEmpty {
                Text("Restaurant offers will appear here.").foregroundColor(CoastalStyle.muted).padding(.top, 44)
            } else {
                carousel.padding(.top, landscape ? 28 : 44)
                // Always shown, even for a single offer, so the page keeps the same shape.
                CarouselPager(count: offers.count, selection: selection, availableWidth: availableWidth, itemName: "offer", select: select)
                    .padding(.top, landscape ? 20 : 56)
            }
            if isEditing {
                Button {
                    session?.flush(); let id = UUID().uuidString
                    if store.addOffer(id: id) { newOfferID = id; selectedID = id; changed("Offer added") }
                } label: { Label("Add an offer", systemImage: "plus") }.buttonStyle(HostCapsuleStyle())
                    .frame(maxWidth: .infinity).padding(.top, 32)
            }
        }
        .sheet(item: $shownOffer) { offer in
            OfferDetailSheet(offer: offer)
                .coastalSheetTransition(offer.id, in: sheetSource, reduceMotion: reduceMotion)
        }
        .onChange(of: offers.map(\.id)) { _ in
            if !offers.contains(where: { $0.id == selectedID }) { selectedID = offers.first?.id }
        }
        .onChange(of: isEditing) { _ in shownOffer = nil }
    }

    private var carousel: some View {
        GeometryReader { geometry in
            let width = min(680, geometry.size.width * 0.89)
            // Neighbours wait just past the edges, so only the current offer shows until a swipe.
            let spacing = (geometry.size.width - width) / 2 + 24
            let stride = width + spacing
            HStack(alignment: .top, spacing: spacing) {
                ForEach(Array(offers.enumerated()), id: \.element.id) { index, offer in
                    card(offer, index: index, width: width)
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
                .onChanged { _ in if !swiping { swiping = true } }
                .onEnded { value in
                    swiping = false; swipeEnded = Date()
                    guard !isEditing, abs(value.translation.width) > abs(value.translation.height) else { return }
                    let travel = value.predictedEndTranslation.width
                    if abs(travel) > width * 0.18 { select(selection + (travel < 0 ? 1 : -1)) }
                }, including: isEditing ? .subviews : .all)
        }
        .frame(height: cardHeight).clipped()
        .onPreferenceChange(OfferCardHeight.self) { height in
            if height > 0 { cardHeight = height }
        }
    }

    @ViewBuilder private func card(_ offer: OfferItem, index: Int, width: CGFloat) -> some View {
        let qrSide = max(120, min(landscape ? 210 : 300, width - 108))
        if isEditing {
            OfferEditorCard(store: store, offer: offer, qrSide: qrSide, focusHeadline: offer.id == newOfferID, changed: changed,
                            remove: { remove(offer.id) }, moveEarlier: { move(offer.id, by: -1) }, moveLater: { move(offer.id, by: 1) },
                            isFirst: index == 0, isLast: index == offers.count - 1)
                .hostOrderActions(editing: true, earlier: { move(offer.id, by: -1) }, later: { move(offer.id, by: 1) })
                .contextMenu {
                    Button("Move earlier") { move(offer.id, by: -1) }.disabled(index == 0)
                    Button("Move later") { move(offer.id, by: 1) }.disabled(index == offers.count - 1)
                }
        } else {
            Button { open(offer) } label: { OfferCard(offer: offer, qrSide: qrSide, compact: landscape) }
                .buttonStyle(CardPressStyle())
                .coastalSheetSource(offer.id, in: sheetSource, reduceMotion: reduceMotion)
                .accessibilityLabel("\(offer.restaurant): \(offer.headline)")
                .accessibilityHint("Shows how to redeem the offer")
                .accessibilityIdentifier("offerCard-\(offer.id)")
        }
    }

    private func open(_ offer: OfferItem) {
        // A swipe that ends over the card must not also open it.
        guard !swiping, Date().timeIntervalSince(swipeEnded) > 0.3 else { return }
        shownOffer = offer
    }
    private func select(_ index: Int) {
        withAnimation(motion) {
            session?.flush()
            if !offers.isEmpty { selectedID = offers[min(max(index, 0), offers.count - 1)].id }
            newOfferID = nil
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

/// The guest-facing coupon: restaurant, code, reward. Tapping it opens the details.
private struct OfferCard: View {
    let offer: OfferItem
    let qrSide: CGFloat
    var compact = false
    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 44

    var body: some View {
        VStack(spacing: 0) {
            Text(offer.restaurant).font(.system(.title, design: .serif)).italic().underline()
                .fixedSize(horizontal: false, vertical: true)
            OfferQRImage(offer: offer, side: qrSide).padding(.top, compact ? 12 : 30)
            Text(offer.headline).font(.system(size: headlineSize, weight: .semibold, design: .serif))
                .fixedSize(horizontal: false, vertical: true).padding(.top, compact ? 14 : 36)
        }
        .foregroundColor(CoastalStyle.ink)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32).padding(.top, compact ? 22 : 34).padding(.bottom, compact ? 28 : 46)
        .frame(maxWidth: .infinity)
        // Shadow on the shape only, so the code and text inside stay crisp.
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white).shadow(color: CoastalStyle.ink.opacity(0.06), radius: 1, y: 1))
        .contentShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// The same card in host editing, with the detail fields guests see in the sheet.
private struct OfferEditorCard: View {
    @ObservedObject var store: PrototypeStore
    let offer: OfferItem
    let qrSide: CGFloat
    var focusHeadline: Bool
    let changed: (String) -> Void
    let remove: () -> Void
    let moveEarlier: () -> Void
    let moveLater: () -> Void
    let isFirst: Bool
    let isLast: Bool
    @Environment(\.hostEditingSession) private var session
    @ScaledMetric(relativeTo: .largeTitle) private var headlineSize: CGFloat = 44

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                // Labelled capsules, so they don't read as the carousel's own paging arrows.
                Button(action: moveEarlier) { Label("Move", systemImage: "arrow.left") }
                    .accessibilityLabel("Move earlier").disabled(isFirst).opacity(isFirst ? 0.4 : 1)
                Spacer()
                Button(action: moveLater) { HStack(spacing: 6) { Text("Move"); Image(systemName: "arrow.right") } }
                    .accessibilityLabel("Move later").disabled(isLast).opacity(isLast ? 0.4 : 1)
            }.buttonStyle(HostCapsuleStyle())
            EditableText(value: offer.restaurant, isEditing: true, label: "Restaurant", placeholder: "Restaurant", multiline: true) { edit(\.restaurant, $0) }
                .font(.system(.title, design: .serif).italic())
            OfferQRImage(offer: offer, side: qrSide)
            EditableText(value: offer.headline, isEditing: true, label: "Offer headline", placeholder: "Headline", multiline: true, focusOnAppear: focusHeadline) { edit(\.headline, $0) }
                .font(.system(size: headlineSize, weight: .semibold, design: .serif))
            OfferSectionLabel("About this restaurant:").padding(.top, 8)
            EditableText(value: offer.about, isEditing: true, label: "About this restaurant", placeholder: "What guests will like about it", multiline: true) { edit(\.about, $0) }
                .font(.title3)
            OfferSectionLabel("How to redeem offer:")
            EditableText(value: offer.terms, isEditing: true, label: "How to redeem offer", placeholder: "How to redeem, with any conditions", multiline: true) { edit(\.terms, $0) }
                .font(.title3)
            // Leading-aligned, so each icon stays beside its own text.
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Image(systemName: "mappin.and.ellipse").foregroundColor(CoastalStyle.ocean).accessibilityHidden(true)
                    EditableText(value: offer.address, isEditing: true, label: "Address", placeholder: "Address", multiline: true) { edit(\.address, $0) }
                }
                HStack(spacing: 10) {
                    Image(systemName: "info.circle").foregroundColor(CoastalStyle.ocean).accessibilityHidden(true)
                    EditableText(value: offer.website, isEditing: true, label: "Website", placeholder: "Website") { edit(\.website, $0) }
                }
            }
            .multilineTextAlignment(.leading).frame(maxWidth: 560)
            HStack {
                Button(offer.isLive ? "Pause" : "Make live") { session?.flush(); edit(\.isLive, !offer.isLive) }
                Button("Remove", action: remove).buttonStyle(HostCapsuleStyle(destructive: true))
            }.buttonStyle(HostCapsuleStyle())
        }
        .foregroundColor(CoastalStyle.ink)
        .multilineTextAlignment(.center)
        .padding(24).frame(maxWidth: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 6))
        .opacity(offer.isLive ? 1 : 0.55)
    }
    private func edit<Value>(_ key: WritableKeyPath<OfferItem, Value>, _ value: Value) {
        guard var item = store.data.offers.first(where: { $0.id == offer.id }) else { return }
        item[keyPath: key] = value
        if store.updateOffer(item) { changed("Offer updated") }
    }
}

/// Opened from a card: the code again, with what the place is and how to redeem.
private struct OfferDetailSheet: View {
    let offer: OfferItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text(offer.restaurant).font(.system(.title, design: .serif)).italic().underline()
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .padding(.horizontal, 64)
                    .accessibilityAddTraits(.isHeader)
                OfferQRImage(offer: offer, side: 300).padding(.top, 58)
                VStack(spacing: 30) {
                    if !blank(offer.about) { section("About this restaurant:", offer.about) }
                    if !blank(offer.terms) { section("How to redeem offer:", offer.terms) }
                }
                .frame(maxWidth: 560).padding(.top, 56)
                contact.padding(.top, 36)
            }
            .foregroundColor(CoastalStyle.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32).padding(.top, 32).padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
        // Pinned, so the way out stays in reach however far the details scroll.
        .overlay(alignment: .topLeading) { closeButton.padding(.leading, 32).padding(.top, 32) }
        .background(Color.white.ignoresSafeArea())
        #if os(iOS)
        // A large card inset from the screen edges, as designed; smaller screens get what fits.
        .frame(idealWidth: 720, idealHeight: 1000)
        .coastalSheetPresentation(fitted: true)
        #else
        .demoSheetSize()
        .coastalSheetPresentation()
        #endif
    }

    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark").font(.system(size: 20, weight: .light))
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.white))
                .overlay(Circle().stroke(CoastalStyle.ink, lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain).foregroundColor(CoastalStyle.ink)
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("Close offer")
        .accessibilityIdentifier("closeOfferButton")
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            OfferSectionLabel(title).accessibilityAddTraits(.isHeader)
            Text(text).font(.title3).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var contact: some View {
        if !blank(offer.address) || !blank(offer.website) {
            VStack(spacing: 4) {
                if !blank(offer.address) {
                    Label {
                        Text(offer.address).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "mappin.and.ellipse").foregroundColor(CoastalStyle.ocean)
                    }.frame(minHeight: 44)
                }
                if let url = offer.websiteURL {
                    Link(destination: url) {
                        Label(offer.website, systemImage: "info.circle").frame(minHeight: 44)
                    }
                    .foregroundColor(CoastalStyle.ocean)
                    .accessibilityLabel("\(offer.restaurant) website")
                    .accessibilityIdentifier("offerWebsiteLink")
                } else if !blank(offer.website) {
                    Label {
                        Text(offer.website)
                    } icon: {
                        Image(systemName: "info.circle").foregroundColor(CoastalStyle.ocean)
                    }.frame(minHeight: 44)
                }
            }
            .font(.body)
        }
    }

    private func blank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

private struct OfferSectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).tracking(1.6)
            .textCase(.uppercase).foregroundColor(CoastalStyle.ocean)
    }
}

private struct OfferQRImage: View {
    let offer: OfferItem
    let side: CGFloat
    var body: some View {
        if let image = OfferQRCode.image(for: offer.qrPayload) {
            Image(image, scale: 1, label: Text("\(offer.restaurant) QR code"))
                .interpolation(.none).resizable().aspectRatio(contentMode: .fit)
                .frame(width: side, height: side).padding(22).background(Color.white)
                .accessibilityIdentifier("restaurantOfferQRCode")
        } else {
            Text("The example code is unavailable.").foregroundColor(CoastalStyle.muted)
        }
    }
}

private struct OfferCardHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
