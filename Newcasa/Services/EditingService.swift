import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import AppKit
import ImageIO

/// Applies non-destructive edits to a CIImage using the Core Image pipeline.
struct EditingService {

    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    // MARK: - Apply edits

    /// Returns an edited NSImage by running `adjustments` through the CIFilter pipeline.
    /// `sourceURL` keys the per-photo auto-enhance analysis cache.
    static func applyAdjustments(_ adj: EditAdjustments, to inputImage: NSImage, sourceURL: URL? = nil) -> NSImage? {
        guard let cgInput = inputImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var ci = CIImage(cgImage: cgInput)

        // 0. Crop (normalised rect uses top-left origin; CIImage is bottom-left)
        if let crop = adj.cropRect {
            let extent = ci.extent
            let rect = CGRect(
                x: extent.minX + crop.minX * extent.width,
                y: extent.minY + (1 - crop.maxY) * extent.height,
                width: crop.width * extent.width,
                height: crop.height * extent.height
            ).integral.intersection(extent)
            if !rect.isEmpty {
                ci = ci.cropped(to: rect)
                    .transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
            }
        }

        // 0.5 Auto enhance: Core Image's analyzed filters, before manual
        // adjustments so the sliders fine-tune on top
        if adj.autoEnhance {
            for filter in autoEnhanceFilters(for: ci, cacheKey: sourceURL?.path) {
                // Copies keep the cached filter objects safe for concurrent use
                guard let f = filter.copy() as? CIFilter else { continue }
                f.setValue(ci, forKey: kCIInputImageKey)
                ci = f.outputImage ?? ci
            }
        }

        // 1. Exposure
        if adj.exposure != 0 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = ci
            f.ev = Float(adj.exposure)
            ci = f.outputImage ?? ci
        }

        // 2. Tone curve: brightness + contrast via CIColorControls
        if adj.brightness != 0 || adj.contrast != 0 || adj.saturation != 0 {
            let f = CIFilter.colorControls()
            f.inputImage = ci
            f.brightness = Float(adj.brightness * 0.5)
            f.contrast   = Float(1.0 + adj.contrast)        // 0 = no-change → 1.0 multiplier
            f.saturation = Float(1.0 + adj.saturation)
            ci = f.outputImage ?? ci
        }

        // 3. Highlights & shadows via CIHighlightShadowAdjust
        // Neutral values are highlightAmount=1 and shadowAmount=0, so the
        // result stays continuous as the sliders approach zero.
        if adj.highlights != 0 || adj.shadows != 0 {
            let f = CIFilter.highlightShadowAdjust()
            f.inputImage = ci
            f.highlightAmount = Float(1.0 - adj.highlights * 0.5)   // 1 = no change
            f.shadowAmount    = Float(adj.shadows)                  // 0 = no change, -1…1
            ci = f.outputImage ?? ci
        }

        // 4. White point (whites/blacks via gamma)
        if adj.whites != 0 || adj.blacks != 0 {
            let f = CIFilter.gammaAdjust()
            f.inputImage = ci
            f.power = Float(1.0 - adj.whites * 0.3 + adj.blacks * 0.3)
            ci = f.outputImage ?? ci
        }

        // 5. Hue rotation
        if adj.hue != 0 {
            let f = CIFilter.hueAdjust()
            f.inputImage = ci
            f.angle = Float(adj.hue * .pi / 180.0)
            ci = f.outputImage ?? ci
        }

        // 6. Warmth via colour temperature
        if adj.warmth != 0 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = ci
            let neutral = CIVector(x: 6500, y: 0)
            let targetTemp = 6500 + adj.warmth * 3000    // shift ±3000K
            f.neutral = neutral
            f.targetNeutral = CIVector(x: targetTemp, y: 0)
            ci = f.outputImage ?? ci
        }

        // 7. Vibrance
        if adj.vibrance != 0 {
            let f = CIFilter.vibrance()
            f.inputImage = ci
            f.amount = Float(adj.vibrance)
            ci = f.outputImage ?? ci
        }

        // 8. Sharpness
        if adj.sharpness > 0 {
            let f = CIFilter.sharpenLuminance()
            f.inputImage = ci
            f.sharpness = Float(adj.sharpness)
            ci = f.outputImage ?? ci
        }

        // 9. Noise reduction
        if adj.noiseReduction > 0 {
            let f = CIFilter.noiseReduction()
            f.inputImage = ci
            f.noiseLevel = Float(adj.noiseReduction * 0.1)
            f.sharpness  = 0.4
            ci = f.outputImage ?? ci
        }

        // 9.5 Resize to the requested output size (post-crop)
        if let target = adj.targetPixelSize {
            let extent = ci.extent
            if extent.width > 1, extent.height > 1, target.width >= 1, target.height >= 1 {
                let sx = target.width / extent.width
                let sy = target.height / extent.height
                if abs(sx - 1) > 0.001 || abs(sy - 1) > 0.001 {
                    ci = ci.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
                    ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.minX,
                                                              y: -ci.extent.minY))
                }
            }
        }

        // Render (output size may differ from input when cropped)
        guard var cgOut = context.createCGImage(ci, from: ci.extent) else { return nil }

        // 10. Text overlays, drawn into the final bitmap
        if !adj.textOverlays.isEmpty {
            cgOut = bakeTextOverlays(adj.textOverlays, onto: cgOut)
        }

        return NSImage(cgImage: cgOut, size: NSSize(width: cgOut.width, height: cgOut.height))
    }

    // MARK: - Auto enhance

    private static let enhanceCacheLock = NSLock()
    private static var enhanceCache: [String: [CIFilter]] = [:]

    /// Analyzed enhancement filters for an image, cached per photo so
    /// toggling and slider edits don't re-run image analysis. Red-eye,
    /// crop and straighten suggestions are excluded — only tonal/colour
    /// filters (tone curve, vibrance, highlight/shadow, face balance).
    private static func autoEnhanceFilters(for image: CIImage, cacheKey: String?) -> [CIFilter] {
        if let key = cacheKey {
            enhanceCacheLock.lock()
            let cached = enhanceCache[key]
            enhanceCacheLock.unlock()
            if let cached { return cached }
        }

        let filters = image.autoAdjustmentFilters(options: [
            .redEye: false,
            .crop: false,
            .level: false
        ])

        if let key = cacheKey {
            enhanceCacheLock.lock()
            if enhanceCache.count > 64 { enhanceCache.removeAll() }
            enhanceCache[key] = filters
            enhanceCacheLock.unlock()
        }
        return filters
    }

    /// Drops the cached analysis for a photo (after its file is overwritten).
    static func invalidateAutoEnhance(for url: URL) {
        enhanceCacheLock.lock()
        enhanceCache.removeValue(forKey: url.path)
        enhanceCacheLock.unlock()
    }

    // MARK: - Text overlays

    /// Draws the overlays onto the image with Core Text. Normalised
    /// positions use a top-left origin; CG uses bottom-left.
    private static func bakeTextOverlays(_ overlays: [TextOverlay], onto cg: CGImage) -> CGImage {
        let width = cg.width, height = cg.height
        guard let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: cg.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return cg }

        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

        for overlay in overlays where !overlay.text.isEmpty {
            let fontSize = overlay.relativeSize * CGFloat(height)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: overlay.nsFont(size: fontSize),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): overlay.nsColor.cgColor
            ]
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: overlay.text, attributes: attrs)
            )
            let bounds = CTLineGetBoundsWithOptions(line, [])

            let cx = overlay.position.x * CGFloat(width)
            let cy = (1 - overlay.position.y) * CGFloat(height)
            ctx.textPosition = CGPoint(
                x: cx - bounds.width / 2,
                y: cy - bounds.height / 2 - bounds.minY
            )
            CTLineDraw(line, ctx)
        }

        return ctx.makeImage() ?? cg
    }

    // MARK: - Save

    /// Saves the edited image to disk.  Pass `overwrite: true` to replace the original.
    static func save(
        editedImage: NSImage,
        originalURL: URL,
        overwrite: Bool,
        exportURL: URL? = nil
    ) -> Result<URL, Error> {
        let destURL: URL
        if overwrite {
            destURL = originalURL
        } else if let export = exportURL {
            destURL = export
        } else {
            // Default: save next to original with "-edited" suffix,
            // auto-incrementing so existing copies are never clobbered
            let base = originalURL.deletingPathExtension().lastPathComponent
            let ext  = originalURL.pathExtension
            let dir  = originalURL.deletingLastPathComponent()
            var candidate = dir.appendingPathComponent("\(base)-edited.\(ext)")
            var counter = 2
            while FileManager.default.fileExists(atPath: candidate.path) {
                candidate = dir.appendingPathComponent("\(base)-edited-\(counter).\(ext)")
                counter += 1
            }
            destURL = candidate
        }

        guard let cgImg = editedImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .failure(NSError(domain: "EditingService", code: 1,
                                   userInfo: [NSLocalizedDescriptionKey: "Could not create CGImage"]))
        }

        let uti = uti(for: destURL)
        guard let dest = CGImageDestinationCreateWithURL(destURL as CFURL, uti as CFString, 1, nil) else {
            return .failure(NSError(domain: "EditingService", code: 2,
                                   userInfo: [NSLocalizedDescriptionKey: "Could not create image destination"]))
        }

        // Carry JPEG quality and the original's DPI (ImageIO would
        // otherwise default the new file to 72 DPI)
        var props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.92]
        if let src = CGImageSourceCreateWithURL(originalURL as CFURL, nil),
           let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            if let dpiW = meta[kCGImagePropertyDPIWidth]  { props[kCGImagePropertyDPIWidth]  = dpiW }
            if let dpiH = meta[kCGImagePropertyDPIHeight] { props[kCGImagePropertyDPIHeight] = dpiH }
        }
        CGImageDestinationAddImage(dest, cgImg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            return .failure(NSError(domain: "EditingService", code: 3,
                                   userInfo: [NSLocalizedDescriptionKey: "Failed to write image"]))
        }
        return .success(destURL)
    }

    // MARK: - Helpers

    private static func uti(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg": return "public.jpeg"
        case "png":         return "public.png"
        case "tiff", "tif": return "public.tiff"
        case "heic", "heif": return "public.heic"
        default:            return "public.jpeg"
        }
    }
}
