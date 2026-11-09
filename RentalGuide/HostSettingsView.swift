import SwiftUI

struct HostSettingsView: View {
    let onUnlock: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""
    @State private var wrongPin = false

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
            SecureField("Host PIN", text: $pin).textFieldStyle(.roundedBorder).accessibilityIdentifier("hostPinField")
                .onSubmit { unlock() }
            if wrongPin { Text("That PIN isn’t correct. Try again.").foregroundColor(.red) }
            Button("Enter host mode", action: unlock).buttonStyle(CoastalButton()).accessibilityIdentifier("unlockHostButton")
            Text("OWNER DEMO · PIN 1234\nThis prototype PIN demonstrates the flow; it is not production security.")
                .font(.footnote).foregroundColor(CoastalStyle.muted).padding(.top, 10)
            Divider()
            Text("About this prototype").font(.headline)
            Text("Changes are stored on this device.").foregroundColor(CoastalStyle.muted)
        }
    }

    private func unlock() {
        if pin == "1234" { pin = ""; onUnlock() }
        else { wrongPin = true; pin = "" }
    }
}
