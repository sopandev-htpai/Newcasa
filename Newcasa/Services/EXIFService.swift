import Foundation
import ImageIO

/// Reads and writes EXIF / IPTC / GPS metadata using the ImageIO framework.
struct EXIFService {

    // MARK: - Read

    /// Returns a flat dictionary of human-readable key → value strings.
    static func readMetadata(from url: URL) -> [String: String] {
        guard
            let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        else { return [:] }

        var result: [String: String] = [:]

        // EXIF
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            for (k, v) in exif {
                result["EXIF \(k as String)"] = "\(v)"
            }
        }
        // TIFF (camera make/model, orientation)
        if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            for (k, v) in tiff {
                result["TIFF \(k as String)"] = "\(v)"
            }
        }
        // GPS
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any] {
            for (k, v) in gps {
                result["GPS \(k as String)"] = "\(v)"
            }
        }
        // IPTC (keywords, caption)
        if let iptc = props[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
            for (k, v) in iptc {
                result["IPTC \(k as String)"] = "\(v)"
            }
        }
        // Top-level props
        let topKeys: [CFString] = [
            kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight,
            kCGImagePropertyColorModel, kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight,
            kCGImagePropertyDepth, kCGImagePropertyOrientation
        ]
        for k in topKeys {
            if let v = props[k] { result[k as String] = "\(v)" }
        }

        return result
    }

    /// Returns the IPTC keywords array for the image.
    static func readTags(from url: URL) -> [String] {
        guard
            let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
            let iptc = props[kCGImagePropertyIPTCDictionary] as? [CFString: Any],
            let keywords = iptc[kCGImagePropertyIPTCKeywords] as? [String]
        else { return [] }
        return keywords
    }

    /// Returns the IPTC caption / abstract.
    static func readCaption(from url: URL) -> String {
        guard
            let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
            let iptc = props[kCGImagePropertyIPTCDictionary] as? [CFString: Any],
            let caption = iptc[kCGImagePropertyIPTCCaptionAbstract] as? String
        else { return "" }
        return caption
    }

    // MARK: - Write

    /// Writes IPTC keywords and caption back to the file (JPEG only).
    /// Returns true on success.
    @discardableResult
    static func writeTags(_ tags: [String], caption: String, to url: URL) -> Bool {
        guard
            let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let uti = CGImageSourceGetType(src)
        else { return false }

        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, uti, 1, nil) else { return false }

        var iptcDict: [CFString: Any] = [
            kCGImagePropertyIPTCKeywords: tags,
            kCGImagePropertyIPTCCaptionAbstract: caption
        ]

        // Preserve existing IPTC fields
        if let existingProps = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let existingIPTC = existingProps[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
            for (k, v) in existingIPTC {
                if iptcDict[k] == nil { iptcDict[k] = v }
            }
        }

        let metadata: [CFString: Any] = [kCGImagePropertyIPTCDictionary: iptcDict]
        CGImageDestinationAddImageFromSource(dest, src, 0, metadata as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }

    // MARK: - Helpers

    /// Returns pixel dimensions without loading the full image.
    static func imageDimensions(url: URL) -> CGSize? {
        guard
            let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
            let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
            let h = props[kCGImagePropertyPixelHeight] as? CGFloat
        else { return nil }
        return CGSize(width: w, height: h)
    }
}
