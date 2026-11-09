import SwiftUI

/// One anchored surface; changing its contents never resizes the home grid.
struct WifiReveal: View {
    @Binding var expanded: Bool
    let maximumWidth: CGFloat
    let wifi: WifiConfiguration
    private var width: CGFloat? { expanded ? min(320, maximumWidth) : nil }
    @Namespace private var surface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        surfaceContent
            .fixedSize(horizontal: !expanded, vertical: false)
            .frame(height: 44, alignment: .top)
            .zIndex(1)
    }

    @ViewBuilder private var surfaceContent: some View {
        if #available(iOS 26, macOS 26, *), !reduceTransparency, contrast != .increased {
            contents
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22))
                .glassEffectID("wifi", in: surface)
        } else {
            contents
                .background(CoastalStyle.sand, in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(CoastalStyle.ink.opacity(0.35)))
                .shadow(color: .black.opacity(0.1), radius: 12, y: 4)
        }
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    Image(systemName: "wifi")
                    Text("Wi-Fi").font(.body.weight(.semibold))
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    if expanded { Spacer(minLength: 0) }
                    Image(systemName: expanded ? "xmark" : "chevron.down").font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 16).frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? "Hide Wi-Fi password" : "Show Wi-Fi password")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("homeWifiButton")
            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    Text(wifi.networkName).font(.headline)
                    Text(wifi.password).font(.system(.title3, design: .monospaced))
                }
                .textSelection(.enabled)
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
                .fixedSize(horizontal: false, vertical: true)
                .transition(.opacity)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Wi-Fi network: \(wifi.networkName). Password: \(wifi.password)")
                .accessibilityIdentifier("homeWifiDetails")
            }
        }
        .frame(width: width, alignment: .leading)
        .foregroundColor(CoastalStyle.ink)
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1)) {
            expanded.toggle()
        }
    }
}
