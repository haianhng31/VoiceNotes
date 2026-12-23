import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Photos attached to days. Each picked photo is copied into the app's own storage as a JPEG, so it
/// no longer depends on the Photos library: deleting the original from Photos or iCloud Photos does
/// not touch the journal's copy.
/// A decoded picture, boxed so it can sit in an NSCache.
final class Picture {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
}

enum PhotoStore {
    static let maxPerDay = 6
    private static let longestSide: CGFloat = 2048
    private static let thumbnails = NSCache<NSString, Picture>()

    static let directory: URL = {
        let support = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )) ?? FileManager.default.temporaryDirectory
        let folder = support.appendingPathComponent("photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    static func url(_ filename: String) -> URL {
        directory.appendingPathComponent(filename)
    }

    /// Writes a copy of the picked image and returns its file name, or nil when it cannot be read.
    static func save(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = decode(source, longestSide: longestSide)
        else { return nil }
        let jpeg = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        let filename = UUID().uuidString + ".jpg"
        do {
            try (jpeg as Data).write(to: url(filename), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return filename
        } catch {
            print("could not store photo: \(error)")
            return nil
        }
    }

    static func delete(_ filename: String) {
        try? FileManager.default.removeItem(at: url(filename))
        thumbnails.removeObject(forKey: filename as NSString)
    }

    static func image(_ filename: String) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url(filename) as CFURL, nil) else { return nil }
        return decode(source, longestSide: longestSide)
    }

    /// A small decoded copy for cards and the entry sheet.
    static func thumbnail(_ filename: String) -> CGImage? {
        if let cached = thumbnails.object(forKey: filename as NSString) {
            return cached.image
        }
        guard let source = CGImageSourceCreateWithURL(url(filename) as CFURL, nil),
              let small = decode(source, longestSide: 400)
        else { return nil }
        thumbnails.setObject(Picture(small), forKey: filename as NSString)
        return small
    }

    /// Decodes upright (camera rotation applied) and no larger than the given side.
    private static func decode(_ source: CGImageSource, longestSide: CGFloat) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
