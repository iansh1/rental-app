import SwiftUI
import Vision
import ImageIO
#if os(iOS)
import UIKit
#else
import AppKit
#endif

enum CoastalStyle {
    static let sand = Color(red: 0.97, green: 0.96, blue: 0.93)
    static let ink = Color(red: 0.12, green: 0.22, blue: 0.27)
    static let ocean = Color(red: 0.12, green: 0.36, blue: 0.43)
    static let muted = Color(red: 0.36, green: 0.43, blue: 0.45)
    static let pale = Color(red: 0.89, green: 0.93, blue: 0.93)
}

struct PropertyPhoto: View {
    let name: String
    var body: some View {
        GeometryReader { geo in
            photo.resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
    // Full-resolution photos are decoded once (upright, capped at the largest iPad edge)
    // instead of on every redraw, so animations over them stay smooth.
    #if os(iOS)
    private static let cache = NSCache<NSString, UIImage>()
    #else
    private static let cache = NSCache<NSString, NSImage>()
    #endif

    private var photo: Image {
        #if os(iOS)
        if let image = Self.cache.object(forKey: name as NSString) ?? decoded().map({ UIImage(cgImage: $0) }) {
            Self.cache.setObject(image, forKey: name as NSString)
            return Image(uiImage: image)
        }
        #else
        if let image = Self.cache.object(forKey: name as NSString)
            ?? decoded().map({ NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }) {
            Self.cache.setObject(image, forKey: name as NSString)
            return Image(nsImage: image)
        }
        #endif
        return Image(systemName: "water.waves")
    }

    private func decoded() -> CGImage? {
        let file = name.hasPrefix(PrototypeStore.uploadedPhotoPrefix)
            ? PrototypeStore.uploadedPhotoURL(name, in: PrototypeStore.defaultPhotosDirectory)
            : Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Photos")
        guard let url = file, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 2732
        ] as CFDictionary)
    }
}

// Metadata reads avoid decoding a JPEG each time the viewer evaluates its layout.
final class FocusedPhotoCache {
    static let shared = FocusedPhotoCache()
    struct Result { let image: CGImage?; let focus: CGPoint }
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "guestbook.photo-focus", qos: .userInitiated)
    private var ratios: [String: CGFloat] = [:]
    private var results: [String: Result] = [:]
    private var decoded: [String: Result] = [:]
    private var waiting: [String: [(Result) -> Void]] = [:]

    private func url(_ name: String) -> URL? {
        name.hasPrefix(PrototypeStore.uploadedPhotoPrefix)
            ? PrototypeStore.uploadedPhotoURL(name, in: PrototypeStore.defaultPhotosDirectory)
            : Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Photos")
    }

    func ratio(_ name: String) -> CGFloat {
        lock.lock()
        defer { lock.unlock() }
        if let ratio = ratios[name] { return ratio }
        var ratio: CGFloat = 1
        if let url = url(name), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
           let height = properties[kCGImagePropertyPixelHeight] as? NSNumber, height.doubleValue > 0 {
            let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
            ratio = (5...8).contains(orientation)
                ? CGFloat(height.doubleValue / width.doubleValue)
                : CGFloat(width.doubleValue / height.doubleValue)
        }
        ratios[name] = ratio
        return ratio
    }

    func load(_ name: String, completion: @escaping (Result) -> Void) {
        lock.lock()
        if let result = results[name] {
            lock.unlock()
            DispatchQueue.main.async { completion(result) }
            return
        }
        if waiting[name] != nil {
            waiting[name]?.append(completion)
            if let placeholder = decoded[name] {
                // Enqueue before unlocking so Vision cannot deliver the final focus first.
                DispatchQueue.main.async { completion(placeholder) }
            }
            lock.unlock()
            return
        }
        waiting[name] = [completion]
        lock.unlock()
        queue.async {
            var image: CGImage?
            var focus = CGPoint(x: 0.5, y: 0.5)
            if let url = self.url(name), let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
                image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2732
                ] as CFDictionary)
                // Show the decoded photo centered while Vision is still working.
                let centered = Result(image: image, focus: focus)
                self.lock.lock()
                self.decoded[name] = centered
                let initialCallbacks = self.waiting[name] ?? []
                self.lock.unlock()
                DispatchQueue.main.async { initialCallbacks.forEach { $0(centered) } }
                let request = VNGenerateAttentionBasedSaliencyImageRequest()
                if let image = image,
                   (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil,
                   let objects = request.results?.first?.salientObjects, !objects.isEmpty {
                    let bounds = objects.reduce(CGRect.null) { $0.union($1.boundingBox) }
                    focus = CGPoint(x: bounds.midX, y: 1 - bounds.midY)
                }
            }
            let result = Result(image: image, focus: focus)
            self.lock.lock()
            self.results[name] = result
            self.decoded.removeValue(forKey: name)
            let callbacks = self.waiting.removeValue(forKey: name) ?? []
            self.lock.unlock()
            DispatchQueue.main.async { callbacks.forEach { $0(result) } }
        }
    }
}

struct FocusedPropertyPhoto: View {
    let name: String
    @State private var image: CGImage?
    @State private var focus = CGPoint(x: 0.5, y: 0.5)

    var body: some View {
        GeometryReader { geo in
            let ratio = FocusedPhotoCache.shared.ratio(name)
            let height = max(geo.size.height, geo.size.width / ratio)
            let width = height * ratio
            let x = min(0, max(geo.size.width - width, geo.size.width / 2 - focus.x * width))
            let y = min(0, max(geo.size.height - height, geo.size.height / 2 - focus.y * height))
            Group {
                if let image = image {
                    Image(decorative: image, scale: 1).resizable()
                } else {
                    Color.clear
                }
            }
            .frame(width: width, height: height)
            .offset(x: x, y: y)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading).clipped()
        }
        .task(id: name) {
            FocusedPhotoCache.shared.load(name) { result in
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { image = result.image; focus = result.focus }
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct CoastalButton: ButtonStyle {
    var secondary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(.body, design: .rounded).weight(.semibold))
            .padding(.horizontal, 20).padding(.vertical, 14)
            .foregroundColor(secondary ? CoastalStyle.ocean : .white)
            .background(secondary ? CoastalStyle.pale : CoastalStyle.ocean)
            .cornerRadius(14).opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct SectionHeading: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(eyebrow.uppercased()).font(.caption.weight(.bold)).tracking(2).foregroundColor(CoastalStyle.ocean)
            Text(title).font(.system(.largeTitle, design: .serif).weight(.medium))
            Text(subtitle).font(.body).foregroundColor(CoastalStyle.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A large tappable card shrinks slightly while pressed, so the tap feels received.
struct CardPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 1), value: configuration.isPressed)
    }
}

/// All-caps serif title over a full-width rule, then the intro: the shared opening of the guest pages.
struct RuledPageHeading: View {
    let title: String
    let intro: String
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 46
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: size, weight: .medium, design: .serif)).tracking(3.5)
                .textCase(.uppercase).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Rectangle().fill(CoastalStyle.ink.opacity(contrast == .increased ? 1 : 0.7)).frame(height: 1)
                .padding(.top, 12).accessibilityHidden(true)
            Text(intro).font(.title3).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Previous/next chevrons around a pill-and-dots indicator; each dot is a 44 pt target.
struct CarouselPager: View {
    let count: Int
    let selection: Int
    let availableWidth: CGFloat
    /// Singular noun for labels, e.g. "offer" → "Previous offer", "Offer 2 of 3".
    let itemName: String
    let select: (Int) -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let gap: CGFloat = availableWidth < 600 ? 12 : 56
        let slot = min(110, max(44, (availableWidth - 88 - gap * 2) / CGFloat(max(count, 1))))
        let noun = itemName.prefix(1).uppercased() + itemName.dropFirst()
        HStack(spacing: gap) {
            Button { select(selection - 1) } label: {
                Image(systemName: "chevron.left").font(.system(size: 26, weight: .light)).frame(width: 44, height: 44)
            }.disabled(selection == 0).opacity(selection == 0 ? 0.3 : 1)
                .accessibilityLabel("Previous \(itemName)").accessibilityIdentifier("previous\(noun)Button")
            HStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    Button { select(index) } label: {
                        Capsule().fill(index == selection ? CoastalStyle.ocean : CoastalStyle.ocean.opacity(contrast == .increased ? 0.5 : 0.28))
                            .frame(width: index == selection ? min(72, slot - 12) : 16, height: 16)
                            .frame(width: slot, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("\(noun) \(index + 1) of \(count)")
                    .accessibilityValue(index == selection ? "Selected" : "")
                }
            }
            Button { select(selection + 1) } label: {
                Image(systemName: "chevron.right").font(.system(size: 26, weight: .light)).frame(width: 44, height: 44)
            }.disabled(selection == count - 1).opacity(selection == count - 1 ? 0.3 : 1)
                .accessibilityLabel("Next \(itemName)").accessibilityIdentifier("next\(noun)Button")
        }
        .buttonStyle(.plain).foregroundColor(CoastalStyle.ink)
        .frame(maxWidth: .infinity)
    }
}

extension View {
    @ViewBuilder func demoSheetSize() -> some View {
        #if os(macOS)
        self.frame(minWidth: 320, idealWidth: 680, minHeight: 600)
        #else
        self
        #endif
    }

    func coastalPanel() -> some View {
        self.padding(24).frame(maxWidth: .infinity, alignment: .leading).background(Color.white).cornerRadius(20)
    }
}
