import SwiftUI

struct FloatingGlassControls<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        if #available(iOS 26, macOS 26, *) {
            GlassEffectContainer(spacing: 8) { content }
        } else {
            content
        }
    }
}

private struct FloatingControlModifier: ViewModifier {
    var memoryViewer = false
    var editing = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *), !reduceTransparency, contrast != .increased {
            content
                .buttonStyle(NativeFloatingControlStyle(memoryViewer: memoryViewer, editing: editing))
                .environment(\.colorScheme, memoryViewer ? .dark : colorScheme)
        } else {
            content.buttonStyle(SolidFloatingControlStyle(highContrast: contrast == .increased, editing: editing))
        }
    }
}

@available(iOS 26, macOS 26, *)
private struct NativeFloatingControlStyle: ButtonStyle {
    let memoryViewer: Bool
    let editing: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(memoryViewer ? Color.white : (editing ? CoastalStyle.ocean : CoastalStyle.ink))
            // An opaque backing keeps the white X legible even over a bright photo.
            .background(Capsule().fill(memoryViewer ? CoastalStyle.ink : Color.clear))
            .glassEffect(editing ? .regular.tint(CoastalStyle.ocean.opacity(0.18)).interactive() : .regular.interactive(), in: Capsule())
            .overlay(Capsule().stroke(memoryViewer ? Color.white : Color.clear, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

private struct SolidFloatingControlStyle: ButtonStyle {
    let highContrast: Bool
    let editing: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(editing ? CoastalStyle.ocean : CoastalStyle.ink)
            .background(Capsule().fill(configuration.isPressed || editing ? CoastalStyle.pale : .white))
            .overlay(Capsule().stroke(CoastalStyle.ink.opacity(highContrast ? 0.65 : 0.15), lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
    }
}

extension View {
    func floatingGlassControl(memoryViewer: Bool = false, editing: Bool = false) -> some View {
        modifier(FloatingControlModifier(memoryViewer: memoryViewer, editing: editing))
    }
}

private struct HostBarSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *), !reduceTransparency, contrast != .increased {
            content.glassEffect(.regular.tint(CoastalStyle.ocean.opacity(0.18)), in: RoundedRectangle(cornerRadius: 28))
        } else {
            content.background(CoastalStyle.pale, in: RoundedRectangle(cornerRadius: 28))
                .overlay(RoundedRectangle(cornerRadius: 28).stroke(CoastalStyle.ocean.opacity(contrast == .increased ? 1 : 0.4)))
        }
    }
}

extension View {
    func floatingHostBar() -> some View { modifier(HostBarSurface()) }
}
