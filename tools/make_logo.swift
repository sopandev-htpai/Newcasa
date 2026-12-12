// Renders the Newcasa logo (white house + pinwheel lens on a blue
// gradient tile) into the asset catalog: Logo.imageset and the full
// AppIcon.appiconset size ladder. Re-run after design tweaks:
//   swift tools/make_logo.swift
import AppKit

func rgb(_ r: Int, _ g: Int, _ b: Int) -> CGColor {
    CGColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
}

let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

// Pinwheel palette (Picasa homage)
let blades: [CGColor] = [
    rgb(255, 59, 48),   // red
    rgb(255, 149, 0),   // orange
    rgb(255, 204, 0),   // yellow
    rgb(52, 199, 89),   // green
    rgb(0, 199, 190),   // teal
    rgb(175, 82, 222),  // purple
]

func render(canvas: Int) -> CGImage {
    let ctx = CGContext(
        data: nil, width: canvas, height: canvas,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let s = CGFloat(canvas) / 1024
    ctx.scaleBy(x: s, y: s)

    // Background tile: rounded square, top-light to bottom-deep blue
    ctx.saveGState()
    let tile = CGPath(
        roundedRect: CGRect(x: 64, y: 64, width: 896, height: 896),
        cornerWidth: 200, cornerHeight: 200, transform: nil
    )
    ctx.addPath(tile)
    ctx.clip()
    let grad = CGGradient(
        colorsSpace: nil,
        colors: [rgb(64, 186, 230), rgb(13, 94, 196)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 512, y: 960), end: CGPoint(x: 512, y: 64), options: [])
    ctx.restoreGState()

    // House silhouette: roof triangle + body, stroked with round joins for soft corners
    let house = CGMutablePath()
    house.move(to: CGPoint(x: 512, y: 780))            // roof apex
    house.addLine(to: CGPoint(x: 222, y: 500))         // left eave
    house.addLine(to: CGPoint(x: 802, y: 500))         // right eave
    house.closeSubpath()
    house.addRect(CGRect(x: 312, y: 240, width: 400, height: 290))  // body

    ctx.setFillColor(white)
    ctx.setStrokeColor(white)
    ctx.setLineWidth(36)
    ctx.setLineJoin(.round)
    ctx.addPath(house)
    ctx.drawPath(using: .fillStroke)

    // Pinwheel lens centred on the house body
    let c = CGPoint(x: 512, y: 385)
    let r: CGFloat = 128
    for i in 0..<6 {
        let a0 = CGFloat.pi / 2 + CGFloat(i) * .pi / 3
        ctx.move(to: c)
        ctx.addArc(center: c, radius: r, startAngle: a0, endAngle: a0 + .pi / 3, clockwise: false)
        ctx.closePath()
        ctx.setFillColor(blades[i])
        ctx.fillPath()
    }
    // Blade separators
    ctx.setStrokeColor(white)
    ctx.setLineWidth(12)
    ctx.setLineCap(.round)
    for i in 0..<6 {
        let a = CGFloat.pi / 2 + CGFloat(i) * .pi / 3
        ctx.move(to: c)
        ctx.addLine(to: CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)))
        ctx.strokePath()
    }
    // Lens rim + hub
    ctx.setLineWidth(16)
    ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    ctx.setFillColor(white)
    ctx.fillEllipse(in: CGRect(x: c.x - 40, y: c.y - 40, width: 80, height: 80))

    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to path: String) {
    let rep = NSBitmapImageRep(cgImage: image)
    rep.size = NSSize(width: image.width, height: image.height)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fatalError("PNG encode failed for \(path)")
    }
    try! data.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
}

let root = FileManager.default.currentDirectoryPath
let assets = "\(root)/Newcasa/Resources/Assets.xcassets"

writePNG(render(canvas: 256), to: "\(assets)/Logo.imageset/logo.png")

for size in [16, 32, 64, 128, 256, 512, 1024] {
    writePNG(render(canvas: size), to: "\(assets)/AppIcon.appiconset/icon_\(size).png")
}
