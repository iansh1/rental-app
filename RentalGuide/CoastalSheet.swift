import SwiftUI

struct CoastalSheetHeader: View {
    let title: String
    let closeLabel: String
    let close: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Text(title).font(.system(.title2, design: .serif).weight(.medium))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44)
            }
            .floatingGlassControl().accessibilityLabel(closeLabel)
        }
        .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 16)
    }
}

private struct CoastalSheetPresentation: ViewModifier {
    var dismissible = true
    var fitted = false
    func body(content: Content) -> some View {
        if #available(iOS 18, macOS 15, *) {
            if fitted { styled(content).presentationSizing(.fitted) } else { styled(content).presentationSizing(.form) }
        } else {
            styled(content)
        }
    }

    @ViewBuilder private func styled(_ content: Content) -> some View {
        if #available(iOS 16.4, macOS 13.3, *) {
            content.presentationDetents([.large]).presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        } else if #available(iOS 16, macOS 13, *) {
            content.presentationDetents([.large]).presentationDragIndicator(.visible)
        } else { content }
    }
}

#if os(macOS)
/// Mac sheets have no system grab bar, so give them one: drag it down (or flick) to close, as on iPad.
private struct MacSheetSwipeToDismiss: ViewModifier {
    let dismissible: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(y: offset)
            .opacity(1 - min(max(offset, 0) / 500, 0.35))
            .overlay(alignment: .top) {
                Capsule().fill(CoastalStyle.ink.opacity(0.25)).frame(width: 44, height: 5)
                    .frame(maxWidth: .infinity, minHeight: 18).contentShape(Rectangle())
                    .offset(y: offset)
                    .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .onChanged { value in
                            let y = value.translation.height
                            // Follow the pointer downwards; resist progressively when pulled up.
                            offset = y >= 0 ? y : -(-y * 0.55 * 300) / (300 + 0.55 * -y)
                        }
                        .onEnded { value in
                            let projected = value.predictedEndTranslation.height
                            if dismissible && (value.translation.height > 140 || projected > 280) {
                                dismiss()
                            } else {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.86)) { offset = 0 }
                            }
                        })
                    .accessibilityHidden(true)
            }
    }
}
#endif

extension View {
    /// `dismissible: false` keeps the sheet open on a swipe (e.g. while it holds unsaved changes).
    /// `fitted: true` sizes the sheet to the content's ideal size on iPadOS 18+ (the system keeps it on screen).
    @ViewBuilder func coastalSheetPresentation(dismissible: Bool = true, fitted: Bool = false) -> some View {
        #if os(macOS)
        modifier(CoastalSheetPresentation(dismissible: dismissible, fitted: fitted)).modifier(MacSheetSwipeToDismiss(dismissible: dismissible))
        #else
        modifier(CoastalSheetPresentation(dismissible: dismissible, fitted: fitted))
        #endif
    }
}

/// Let the OS own sheet motion, gestures and Reduce Motion behavior.
extension View {
    @ViewBuilder func coastalSheetSource(_ id: String, in namespace: Namespace.ID, reduceMotion: Bool) -> some View {
        #if os(iOS)
        if #available(iOS 18, *), !reduceMotion {
            self.matchedTransitionSource(id: id, in: namespace)
        } else { self }
        #else
        self
        #endif
    }

    @ViewBuilder func coastalSheetTransition(_ id: String, in namespace: Namespace.ID, reduceMotion: Bool) -> some View {
        #if os(iOS)
        if #available(iOS 18, *), !reduceMotion {
            self.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else { self }
        #else
        self
        #endif
    }
}
