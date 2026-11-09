import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

enum GuestDestination: String, CaseIterable, Identifiable {
    case guides, rentalInfo, guestbook, favorites, perks
    var id: String { rawValue }
    var title: String {
        switch self {
        case .guides: return "Guides"
        case .rentalInfo: return "Rental Info"
        case .guestbook: return "Guestbook"
        case .favorites: return "Local Favorites"
        case .perks: return "Perks & Promos"
        }
    }
    var subtitle: String {
        switch self {
        case .guides: return "Property video walkthroughs"
        case .rentalInfo: return "The essentials, all here"
        case .guestbook: return "Good times. Shared memories."
        case .favorites: return "Find your next favorite place"
        case .perks: return "Little extras for your stay"
        }
    }
    var photo: String {
        switch self {
        case .guides: return "bedroom"
        case .rentalInfo: return "guestroom"
        case .guestbook: return "balcony"
        case .favorites: return "grounds"
        case .perks: return "pool"
        }
    }
    var symbol: String {
        switch self {
        case .guides: return "play.rectangle"
        case .rentalInfo: return "house"
        case .guestbook: return "heart.text.square"
        case .favorites: return "map"
        case .perks: return "gift"
        }
    }
}

struct GuestGuideView: View {
    @Namespace private var sheetSource
    @StateObject private var store = PrototypeStore()
    @State private var editingSession = HostEditingSession()
    @State private var destination: GuestDestination?
    @State private var showSettings = false
    @State private var isEditing = false
    @GestureState private var holdingPeek = false
    @State private var accessiblePeek = false
    @State private var toast: String?
    @State private var toastID = UUID()
    private var editingContent: Bool { isEditing && !holdingPeek && !accessiblePeek }
    @State private var showHomeWifi = false
    @State private var floatingHeaderHeight: CGFloat = 72
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.sizeCategory) private var sizeCategory

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                GeometryReader { viewport in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 26) {
                            if let destination = destination {
                                destinationView(destination, width: viewport.size.width - (viewport.size.width < 700 ? 48 : 64), landscape: geo.size.width > geo.size.height)
                            } else {
                                home(width: viewport.size.width, height: viewport.size.height - floatingHeaderHeight,
                                     compact: geo.size.width > geo.size.height)
                            }
                        }
                        .padding(.horizontal, viewport.size.width < 700 ? 24 : 32)
                        .padding(.top, floatingHeaderHeight + 20)
                        .padding(.bottom, 20)
                        .frame(maxWidth: destination == nil ? .infinity : 1180)
                        .frame(maxWidth: .infinity)
                    }
                }
                if showHomeWifi {
                    Color.black.opacity(0.06).ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1)) { showHomeWifi = false }
                        }
                        .accessibilityHidden(true)
                }
                header(width: geo.size.width)
            }
            .background(CoastalStyle.sand.ignoresSafeArea())
        }
        .foregroundColor(CoastalStyle.ink)
        .environment(\.hostEditingSession, editingSession)
        .background(HostBackgroundFocusDismissal(enabled: editingContent))
        .sheet(isPresented: $showSettings) {
            HostSettingsView { showSettings = false; store.beginEditingSession(); isEditing = true }
                .coastalSheetTransition("settings", in: sheetSource, reduceMotion: reduceMotion)
        }
        .onChange(of: destination) { _ in showHomeWifi = false }
        .onChange(of: editingContent) { if $0 { showHomeWifi = false } }
        .onChange(of: scenePhase) { phase in
            if phase != .active { lockEditing() }
        }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in lockEditing() }
        #else
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in lockEditing() }
        #endif
        .overlay(alignment: .bottom) {
            if let toast = toast, editingContent {
                HStack(spacing: 16) {
                    Text(toast)
                    Button { editingSession.flush(); if store.undo() { dismissToast() } } label: { Text("Undo").fontWeight(.semibold).foregroundColor(CoastalStyle.ocean).frame(minWidth: 44, minHeight: 44) }
                }.padding(.horizontal, 20).background(CoastalStyle.sand, in: Capsule())
                    .overlay(Capsule().stroke(CoastalStyle.ocean)).shadow(radius: 8, y: 3).padding(24)
                    .transition(.opacity)
            }
        }
        .task(id: toastID) {
            guard toast != nil else { return }
            do { try await Task.sleep(nanoseconds: 4_000_000_000) } catch { return }
            dismissToast()
        }
        .alert("Local storage needs attention", isPresented: Binding(get: { store.errorMessage != nil && !showSettings && (destination != .guestbook || editingContent) }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }

    private func header(width: CGFloat) -> some View {
        FloatingGlassControls {
            ZStack {
                if !isEditing || holdingPeek || accessiblePeek { headerControls(width: width) }
                if isEditing {
                    // Keep the press recognizer mounted until release, even while showing guest chrome.
                    hostBar(width: width)
                        .frame(height: holdingPeek || accessiblePeek ? 44 : nil)
                        .opacity(holdingPeek || accessiblePeek ? 0 : 1)
                        .allowsHitTesting(!accessiblePeek)
                        .accessibilityHidden(accessiblePeek)
                }
            }
        }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .background {
                if destination == nil {
                    // Home doesn't scroll under the header, and its Wi-Fi panel grows the
                    // header, so it keeps the original light fade.
                    LinearGradient(colors: [CoastalStyle.sand.opacity(0.94), CoastalStyle.sand.opacity(0)],
                                   startPoint: .top, endPoint: .bottom)
                } else {
                    // Keep scrolled text fully hidden behind the controls and status bar.
                    CoastalStyle.sand
                        .ignoresSafeArea(edges: .top)
                        .overlay(alignment: .bottom) {
                            LinearGradient(
                                colors: [CoastalStyle.sand,
                                         CoastalStyle.sand.opacity(reduceTransparency || colorSchemeContrast == .increased ? 1 : 0)],
                                startPoint: .top, endPoint: .bottom)
                                .frame(height: 24)
                                .offset(y: 24)
                        }
                        .allowsHitTesting(false)
                }
            }
            .background(GeometryReader { geometry in
                Color.clear.preference(key: FloatingHeaderHeight.self, value: geometry.size.height)
            })
            .onPreferenceChange(FloatingHeaderHeight.self) { height in
                if height > 0 { floatingHeaderHeight = height }
            }
    }

    private func headerControls(width: CGFloat) -> some View {
        ZStack {
            Group {
                Text("Bright Oceanfront Villa")
                    .font(.system(.headline, design: .serif))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: max(100, width - 300))
                    .fixedSize(horizontal: false, vertical: true)
            }
        HStack(spacing: 12) {
            if destination == nil {
                WifiReveal(expanded: $showHomeWifi, maximumWidth: max(126, width - 96), wifi: store.data.wifi)
            }
            if destination != nil {
                Button {
                    destination = nil
                } label: {
                    Label("Home", systemImage: "house")
                        .frame(minWidth: 44, minHeight: 44)
                        .padding(.horizontal, 16)
                }
                .floatingGlassControl()
                .accessibilityLabel("Home")
                .accessibilityIdentifier("homeButton")
            }
            Spacer(minLength: 4)
            Button { if isEditing { accessiblePeek = false } else { showHomeWifi = false; showSettings = true } } label: { Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44) }
                .floatingGlassControl()
                .coastalSheetSource("settings", in: sheetSource, reduceMotion: reduceMotion)
                .accessibilityLabel(isEditing ? "Return to editing" : "Settings").accessibilityIdentifier("settingsButton")
        }
        }
    }

    private func hostBar(width: CGFloat) -> some View {
        Group {
            if width < 600 || sizeCategory.isAccessibilityCategory {
                VStack(spacing: 6) { editingTitle; hostBarControls }
            } else {
                ZStack {
                    editingTitle.frame(maxWidth: max(100, width - 480))
                    hostBarControls
                }
            }
        }.padding(8).floatingHostBar()
    }

    private var editingTitle: some View {
        Text("Editing \(destination?.title ?? "Home")").font(.system(.headline, design: .serif))
            .multilineTextAlignment(.center).lineLimit(2).accessibilityAddTraits(.isHeader)
    }

    private var hostBarControls: some View {
        HStack(spacing: 8) {
            if destination != nil {
                Button { editingSession.flush(); destination = nil } label: {
                    Label("Home", systemImage: "house").padding(.horizontal, 12).frame(minHeight: 44)
                }.floatingGlassControl(editing: true)
            }
            Spacer(minLength: 0)
            Button { editingSession.flush(); if store.undo() { dismissToast() } } label: {
                Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44)
            }.floatingGlassControl(editing: true).disabled(!store.canUndo).opacity(store.canUndo ? 1 : 0.4).accessibilityLabel("Undo last edit")
            Text("Peek").padding(.horizontal, 12).frame(minHeight: 44)
                .foregroundColor(CoastalStyle.ocean).background(CoastalStyle.pale, in: Capsule())
                .contentShape(Capsule())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($holdingPeek) { _, state, _ in state = true }
                    .onChanged { _ in editingSession.flush() })
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Peek at guest view")
                .accessibilityValue(holdingPeek || accessiblePeek ? "Guest view" : "Editing")
                .accessibilityAction { editingSession.flush(); accessiblePeek.toggle() }
            Button { lockEditing() } label: {
                Text("Done").padding(.horizontal, 16).frame(minHeight: 44).contentShape(Capsule())
            }.buttonStyle(.plain).foregroundColor(.white).background(CoastalStyle.ocean, in: Capsule())
        }
    }

    private func home(width: CGFloat, height: CGFloat, compact: Bool) -> some View {
        HostHomeView(store: store, isEditing: editingContent,
                     width: width - (width < 700 ? 48 : 64), height: height, compact: compact,
                     open: { destination = $0 }, changed: showToast)
    }

    private func showToast(_ message: String) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1)) { toast = message; toastID = UUID() }
        announceHostChange(message + ". Undo available.")
    }

    private func dismissToast() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1)) { toast = nil }
    }

    private func lockEditing() {
        editingSession.flush(); editingSession.clear()
        isEditing = false; accessiblePeek = false; showSettings = false; showHomeWifi = false
        toast = nil; store.endEditingSession()
    }

    @ViewBuilder private func destinationView(_ destination: GuestDestination, width: CGFloat, landscape: Bool) -> some View {
        switch destination {
        case .guestbook: GuestbookView(store: store, isEditing: editingContent, changed: showToast)
        case .rentalInfo: RentalInfoView(store: store, isEditing: editingContent, changed: showToast)
        case .favorites: FavoritesView(store: store, isEditing: editingContent, changed: showToast, availableWidth: width, landscape: landscape)
        case .perks: PerksView(store: store, isEditing: editingContent, changed: showToast)
        case .guides:
            PropertyVideoLibraryView(store: store, isEditing: editingContent, changed: showToast)
        }
    }
}

private struct FloatingHeaderHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
