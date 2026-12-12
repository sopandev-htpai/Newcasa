import Foundation
import AppKit

/// One piece of text rendered onto the photo. Position and size are
/// normalised to the (cropped) image so they survive zoom and export.
struct TextOverlay: Equatable, Identifiable {
    var id = UUID()
    var text: String = "Text"
    var fontFamily: String = "System"       // "System" → NSFont.systemFont
    var weightIndex: Int = 2                // index into TextOverlay.weights
    var relativeSize: Double = 0.05         // fraction of image height
    var colorIndex: Int = 0                 // index into TextOverlay.palette
    var position: CGPoint = CGPoint(x: 0.5, y: 0.5)  // normalised centre, top-left origin
}

extension TextOverlay {
    static let weights: [(name: String, weight: NSFont.Weight)] = [
        ("Light",      .light),
        ("Regular",    .regular),
        ("Medium",     .medium),
        ("Semibold",   .semibold),
        ("Bold",       .bold),
        ("Heavy",      .heavy),
        ("Black",      .black),
    ]

    static let palette: [(name: String, red: CGFloat, green: CGFloat, blue: CGFloat)] = [
        ("White",  1.00, 1.00, 1.00),
        ("Black",  0.00, 0.00, 0.00),
        ("Red",    1.00, 0.23, 0.19),
        ("Orange", 1.00, 0.58, 0.00),
        ("Yellow", 1.00, 0.80, 0.00),
        ("Green",  0.20, 0.78, 0.35),
        ("Blue",   0.00, 0.48, 1.00),
        ("Purple", 0.69, 0.32, 0.87),
    ]

    var nsColor: NSColor {
        let c = Self.palette[min(max(0, colorIndex), Self.palette.count - 1)]
        return NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
    }

    func nsFont(size: CGFloat) -> NSFont {
        let weight = Self.weights[min(max(0, weightIndex), Self.weights.count - 1)].weight
        if fontFamily == "System" {
            return .systemFont(ofSize: size, weight: weight)
        }
        let desc = NSFontDescriptor(fontAttributes: [
            .family: fontFamily,
            .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue]
        ])
        return NSFont(descriptor: desc, size: size) ?? .systemFont(ofSize: size, weight: weight)
    }
}

/// Non-destructive edit parameters for a single photo.
/// All values are normalised deltas from the original — zero means "no change".
struct EditAdjustments: Equatable {
    // One-click Core Image auto enhancement (Picasa's "I'm Feeling Lucky").
    // Opaque: applied as analyzed filters, doesn't move the sliders below.
    var autoEnhance: Bool = false

    // Exposure & Tone
    var exposure: Double = 0.0       // -2.0 … +2.0 EV
    var brightness: Double = 0.0     // -1.0 … +1.0
    var contrast: Double = 0.0       // -1.0 … +1.0
    var highlights: Double = 0.0     // -1.0 … +1.0 (darken/brighten bright areas)
    var shadows: Double = 0.0        // -1.0 … +1.0 (lift/crush dark areas)
    var whites: Double = 0.0         // -1.0 … +1.0
    var blacks: Double = 0.0         // -1.0 … +1.0

    // Color
    var saturation: Double = 0.0     // -1.0 … +1.0
    var vibrance: Double = 0.0       // -1.0 … +1.0
    var hue: Double = 0.0            // -180 … +180 degrees
    var warmth: Double = 0.0         // -1.0 … +1.0 (cool → warm)

    // Detail
    var sharpness: Double = 0.0      // 0.0 … +1.0
    var noiseReduction: Double = 0.0 // 0.0 … +1.0

    // Geometry
    var cropRect: CGRect? = nil      // normalised (0…1), top-left origin; nil = uncropped
    var targetPixelSize: CGSize? = nil  // output size in pixels after crop; nil = original

    // Text
    var textOverlays: [TextOverlay] = []

    var isDefault: Bool {
        self == EditAdjustments()
    }

    static let `default` = EditAdjustments()
}
