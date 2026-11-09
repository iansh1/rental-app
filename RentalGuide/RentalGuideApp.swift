import SwiftUI

@main
struct RentalGuideApp: App {
    var body: some Scene {
        WindowGroup {
            GuestGuideView()
                .preferredColorScheme(.light)
                #if os(macOS)
                .frame(minWidth: 640, minHeight: 600)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 820, height: 1050)
        #endif
    }
}

