import SwiftUI
import CoreImage
import ImageIO

/// The upload service this build talks to. The address and device key are built in from
/// PhoneUploadSecrets.swift (not in git; written by scripts/configure_phone_upload.sh). Empty values turn phone photos off.
enum PhoneUploadSettings {
    static var client: PhoneUploadClient? {
        guard let url = URL(string: PhoneUploadSecrets.address), url.scheme == "https", url.host != nil,
              !PhoneUploadSecrets.deviceKey.isEmpty else { return nil }
        return PhoneUploadClient(base: url, key: PhoneUploadSecrets.deviceKey)
    }
}

struct PhoneUploadClient {
    let base: URL
    let key: String
    struct Link: Decodable, Equatable { let id: String; let url: URL }
    enum Failure: Error { case expired, unauthorized, unavailable }

    private func send(_ method: String, _ path: String) async throws -> Data {
        var request = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 401: throw Failure.unauthorized
        case 404: throw Failure.expired
        default: throw Failure.unavailable
        }
    }

    func createLink() async throws -> Link { try JSONDecoder().decode(Link.self, from: await send("POST", "api/sessions")) }
    func isReady(_ id: String) async throws -> Bool {
        struct Status: Decodable { let status: String }
        return try JSONDecoder().decode(Status.self, from: await send("GET", "api/sessions/\(id)")).status == "ready"
    }
    func photo(_ id: String) async throws -> Data { try await send("GET", "api/sessions/\(id)/photo") }
    /// Removes the link and its photo from the service. The service also does this itself when the link expires.
    func delete(_ id: String) async { _ = try? await send("DELETE", "api/sessions/\(id)") }
}

/// The composer's photo row: shows a QR code, waits for the guest's phone to send one photo, then stores it on this device.
struct PhonePhotoField: View {
    @Binding var photo: String?
    let photosDirectory: URL
    /// Called when the row grows (QR code shown, photo arrived) so the parent can scroll it into view.
    var grew: () -> Void = {}
    private enum Phase: Equatable { case idle, connecting, waiting(PhoneUploadClient.Link), failed(String) }
    @State private var phase = Phase.idle
    @State private var task: Task<Void, Never>?
    @State private var client = PhoneUploadSettings.client
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var spring: Animation? { reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1) }
    private var arrive: AnyTransition { .opacity.combined(with: .scale(scale: 0.96)) }

    var body: some View {
        if let client = client {
            VStack(alignment: .leading, spacing: 12) {
                Text("Photo (optional)").font(.headline)
                if let photo = photo {
                    PropertyPhoto(name: photo).frame(height: 200).cornerRadius(12).accessibilityLabel("Your photo").transition(arrive)
                    Button("Remove photo") { remove() }.foregroundColor(CoastalStyle.ocean).frame(minHeight: 44)
                } else {
                    switch phase {
                    case .idle:
                        Button { start(client) } label: { Label("Add a photo from your phone", systemImage: "qrcode") }
                            .buttonStyle(CoastalButton(secondary: true)).accessibilityIdentifier("addPhonePhotoButton")
                    case .connecting:
                        HStack(spacing: 12) { ProgressView(); Text("Preparing a link…") }.frame(minHeight: 44)
                    case .waiting(let link):
                        HStack(alignment: .top, spacing: 20) {
                            if let code = Self.code(for: link.url.absoluteString) {
                                Image(decorative: code, scale: 1).interpolation(.none).resizable().frame(width: 168, height: 168)
                                    .padding(12).background(Color.white).cornerRadius(12)
                                    .accessibilityElement().accessibilityLabel("QR code to add a photo from your phone")
                                    .accessibilityIdentifier("phonePhotoCode")
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Scan with your phone’s camera, then choose a photo. It will appear here.")
                                Text("The link works for 10 minutes.").foregroundColor(CoastalStyle.muted)
                                Button("Cancel") { stop(client) }.foregroundColor(CoastalStyle.ocean).frame(minHeight: 44)
                            }
                        }.transition(arrive)
                    case .failed(let message):
                        Label(message, systemImage: "exclamationmark.circle").foregroundColor(.red)
                        Button("Try again") { start(client) }.buttonStyle(CoastalButton(secondary: true))
                    }
                }
            }
            .animation(spring, value: phase).animation(spring, value: photo)
            .onChange(of: phase) { if case .waiting = $0 { grew() } }
            .onChange(of: photo) { if $0 != nil { grew() } }
            .onDisappear { stop(client) }
        }
    }

    private func start(_ client: PhoneUploadClient) {
        task?.cancel()
        phase = .connecting
        let directory = photosDirectory
        task = Task { @MainActor in
            var linkID: String?
            do {
                let link = try await client.createLink()
                linkID = link.id
                phase = .waiting(link)
                while !(try await client.isReady(link.id)) { try await Task.sleep(nanoseconds: 2_000_000_000) }
                let data = try await client.photo(link.id)
                await client.delete(link.id)
                linkID = nil
                guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
                    phase = .failed("That photo couldn’t be opened. Please try another.")
                    return
                }
                let saved = try await Task.detached(priority: .userInitiated) {
                    try PrototypeStore.savePhoto(data, fileExtension: "jpg", into: directory)
                }.value
                // Cancelled while saving: don't leave the file behind.
                if Task.isCancelled { PrototypeStore.deleteUploadedPhoto(saved, in: directory); return }
                photo = saved
                phase = .idle
            } catch {
                if let id = linkID { Task { await client.delete(id) } }
                if Task.isCancelled { return }
                switch error {
                case PhoneUploadClient.Failure.expired: phase = .failed("That link expired before a photo arrived.")
                case PhoneUploadClient.Failure.unauthorized: phase = .failed("Phone photos aren’t available right now. Please let your host know.")
                default: phase = .failed("Couldn’t reach the photo service. Check this iPad’s internet connection.")
                }
            }
        }
    }

    private func stop(_ client: PhoneUploadClient) {
        task?.cancel()
        task = nil
        if case .failed = phase { return }
        phase = .idle
    }

    private func remove() {
        if let photo = photo { PrototypeStore.deleteUploadedPhoto(photo, in: photosDirectory) }
        photo = nil
    }

    private static func code(for text: String) -> CGImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let image = filter.outputImage else { return nil }
        return CIContext().createCGImage(image, from: image.extent)
    }
}
