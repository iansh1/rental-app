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
    func body(content: Content) -> some View {
        if #available(iOS 18, macOS 15, *) {
            styled(content).presentationSizing(.form)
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

extension View {
    func coastalSheetPresentation() -> some View { modifier(CoastalSheetPresentation()) }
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
