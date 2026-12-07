import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct HostSettingsView: View {
    let onUnlock: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var wrongPin = false
    @State private var shake: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            CoastalSheetHeader(title: "Settings", closeLabel: "Close settings") { dismiss() }
            Divider().opacity(0.3)
            ScrollView { login.padding(24) }
        }.demoSheetSize().background(CoastalStyle.sand).foregroundColor(CoastalStyle.ink)
            .coastalSheetPresentation()
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("FOR THE HOST").font(.caption.weight(.bold)).tracking(2).foregroundColor(CoastalStyle.ocean)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 18) {
                ForEach(0..<4) { index in
                    Circle().fill(index < pin.count ? CoastalStyle.ocean : CoastalStyle.pale)
                        .frame(width: 18, height: 18).overlay(Circle().stroke(CoastalStyle.ocean, lineWidth: 1))
                }
            }.frame(maxWidth: .infinity, minHeight: 44)
                .modifier(PINShake(amount: shake))
                .accessibilityElement(children: .ignore).accessibilityLabel("Host PIN")
                .accessibilityValue("\(pin.count) of 4 digits entered")
                .accessibilityIdentifier("hostPinField")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(76), spacing: 22), count: 3), spacing: 16) {
                ForEach(1..<10) { number in pinKey(String(number)) }
                Color.clear.frame(width: 76, height: 76).accessibilityHidden(true)
                pinKey("0")
                Button { if !pin.isEmpty { pin.removeLast() } } label: {
                    Image(systemName: "delete.left").font(.title2).frame(width: 76, height: 76)
                        .background(CoastalStyle.pale, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("Delete")
            }.frame(maxWidth: .infinity).foregroundColor(CoastalStyle.ocean)
            if wrongPin { Text("That PIN isn’t correct. Try again.").foregroundColor(.red) }
            Text("OWNER DEMO · PIN 1234\nThis prototype PIN demonstrates the flow; it is not production security.")
                .font(.footnote).foregroundColor(CoastalStyle.muted).padding(.top, 10)
            Divider()
            Text("About this prototype").font(.headline)
            Text("Changes are stored on this device.").foregroundColor(CoastalStyle.muted)
        }
        .background(PINKeyboardInput { input in
            for character in input {
                if character == "\u{8}" || character == "\u{7f}" { if !pin.isEmpty { pin.removeLast() } }
                else if character == "\r" || character == "\n" { if pin.count == 4 { unlock() } }
                else if character >= "0" && character <= "9" { enter(String(character)) }
            }
        }.frame(width: 1, height: 1).accessibilityHidden(true))
    }

    private func pinKey(_ digit: String) -> some View {
        Button { enter(digit) } label: {
            Text(digit).font(.system(size: 30)).frame(width: 76, height: 76)
                .background(CoastalStyle.pale, in: Circle())
        }.buttonStyle(.plain).accessibilityLabel(digit)
    }
    private func enter(_ digit: String) {
        guard pin.count < 4 else { return }
        wrongPin = false; pin += digit
        if pin.count == 4 { unlock() }
    }

    private func unlock() {
        if pin == "1234" { pin = ""; onUnlock() }
        else {
            wrongPin = true; pin = ""
            #if os(iOS)
            UIAccessibility.post(notification: .announcement, argument: "That PIN isn’t correct. Try again.")
            #else
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: "That PIN isn’t correct. Try again.", .priority: NSAccessibilityPriorityLevel.high.rawValue])
            #endif
            if !reduceMotion { withAnimation(.easeInOut(duration: 0.35)) { shake += 1 } }
        }
    }
}

private struct PINShake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat { get { amount } set { amount = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: sin(amount * .pi * 6) * 10, y: 0))
    }
}

#if os(iOS)
private struct PINKeyboardInput: UIViewRepresentable {
    let input: (String) -> Void
    func makeUIView(context: Context) -> KeyView {
        let view = KeyView(); view.input = input
        return view
    }
    func updateUIView(_ view: KeyView, context: Context) { view.input = input }
    final class KeyView: UIView, UIKeyInput {
        var input: (String) -> Void = { _ in }
        var hasText: Bool { true }
        private let keypad = UIView()
        override var inputView: UIView? { keypad }
        override var canBecomeFirstResponder: Bool { true }
        override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { becomeFirstResponder() } }
        func insertText(_ text: String) { input(text) }
        func deleteBackward() { input("\u{8}") }
    }
}
#else
private struct PINKeyboardInput: NSViewRepresentable {
    let input: (String) -> Void
    func makeNSView(context: Context) -> KeyView { let view = KeyView(); view.input = input; return view }
    func updateNSView(_ view: KeyView, context: Context) { view.input = input }
    final class KeyView: NSView {
        var input: (String) -> Void = { _ in }
        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); window?.makeFirstResponder(self) }
        override func keyDown(with event: NSEvent) {
            if let text = event.characters { input(text) }
        }
    }
}
#endif
