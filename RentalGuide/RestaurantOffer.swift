import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins

enum OfferQRCode {
    private static let context = CIContext(options: [.useSoftwareRenderer: true])
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 24
        return cache
    }()

    static func image(for payload: String) -> CGImage? {
        if let image = cache.object(forKey: payload as NSString) { return image }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let enlarged = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let image = context.createCGImage(enlarged, from: enlarged.extent) else { return nil }
        cache.setObject(image, forKey: payload as NSString)
        return image
    }
}
