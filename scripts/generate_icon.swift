import AppKit
import CoreGraphics
import Foundation

/// Continuous Apple-style squircle path (superellipse-approximated rounded rectangle).
func squirclePath(in rect: CGRect, cornerRatio: CGFloat = 0.2237) -> CGPath {
    let w = rect.width
    let h = rect.height
    let r = min(w, h) * cornerRatio
    let x = rect.minX
    let y = rect.minY
    let c = r * 0.447715
    let p = CGMutablePath()
    p.move(to: CGPoint(x: x + r, y: y + h))
    p.addLine(to: CGPoint(x: x + w - r, y: y + h))
    p.addCurve(to: CGPoint(x: x + w, y: y + h - r),
               control1: CGPoint(x: x + w - c, y: y + h),
               control2: CGPoint(x: x + w, y: y + h - c))
    p.addLine(to: CGPoint(x: x + w, y: y + r))
    p.addCurve(to: CGPoint(x: x + w - r, y: y),
               control1: CGPoint(x: x + w, y: y + c),
               control2: CGPoint(x: x + w - c, y: y))
    p.addLine(to: CGPoint(x: x + r, y: y))
    p.addCurve(to: CGPoint(x: x, y: y + r),
               control1: CGPoint(x: x + c, y: y),
               control2: CGPoint(x: x, y: y + c))
    p.addLine(to: CGPoint(x: x, y: y + h - r))
    p.addCurve(to: CGPoint(x: x + r, y: y + h),
               control1: CGPoint(x: x, y: y + h - c),
               control2: CGPoint(x: x + c, y: y + h))
    p.closeSubpath()
    return p
}

/// Clean architectural shield silhouette with silky smooth rounded crest and tip.
func cleanShieldPath(center: CGPoint, width: CGFloat, height: CGFloat) -> CGPath {
    let cx = center.x
    let topY = center.y + height * 0.50
    let botY = center.y - height * 0.50
    let shoulderY = center.y + height * 0.355
    let halfW = width * 0.50

    let p = CGMutablePath()
    // Rounded crest (horizontal tangents at cx so there is zero sharp/flat seam)
    p.move(to: CGPoint(x: cx, y: topY))
    p.addCurve(to: CGPoint(x: cx + halfW * 0.90, y: shoulderY),
               control1: CGPoint(x: cx + halfW * 0.24, y: topY),
               control2: CGPoint(x: cx + halfW * 0.72, y: shoulderY + height * 0.065))
    p.addCurve(to: CGPoint(x: cx + halfW, y: shoulderY - height * 0.14),
               control1: CGPoint(x: cx + halfW * 0.985, y: shoulderY - height * 0.025),
               control2: CGPoint(x: cx + halfW, y: shoulderY - height * 0.075))
    // Smooth taper into rounded bottom tip (horizontal tangents at cx)
    p.addCurve(to: CGPoint(x: cx, y: botY),
               control1: CGPoint(x: cx + halfW * 0.99, y: center.y - height * 0.15),
               control2: CGPoint(x: cx + halfW * 0.32, y: botY + height * 0.02))
    p.addCurve(to: CGPoint(x: cx - halfW, y: shoulderY - height * 0.14),
               control1: CGPoint(x: cx - halfW * 0.32, y: botY + height * 0.02),
               control2: CGPoint(x: cx - halfW * 0.99, y: center.y - height * 0.15))
    p.addCurve(to: CGPoint(x: cx - halfW * 0.90, y: shoulderY),
               control1: CGPoint(x: cx - halfW, y: shoulderY - height * 0.075),
               control2: CGPoint(x: cx - halfW * 0.985, y: shoulderY - height * 0.025))
    p.addCurve(to: CGPoint(x: cx, y: topY),
               control1: CGPoint(x: cx - halfW * 0.72, y: shoulderY + height * 0.065),
               control2: CGPoint(x: cx - halfW * 0.24, y: topY))
    p.closeSubpath()
    return p
}

/// Renders a timeless, ultra-minimalist monochrome black & white macOS icon.
func renderIcon(size: Int, lightVariant: Bool = false) -> Data {
    let s = CGFloat(size)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)
    cg.interpolationQuality = .high

    // Standard macOS icon canvas margin
    let pad = s * 0.097
    let tileRect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let tilePath = squirclePath(in: tileRect)
    let cx = s * 0.5
    let cy = s * 0.5

    // Subtle Apple Dock shadow
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.017),
                 blur: s * 0.032,
                 color: CGColor(colorSpace: cs, components: [0, 0, 0, lightVariant ? 0.24 : 0.42])!)
    cg.addPath(tilePath)
    cg.setFillColor(CGColor(colorSpace: cs, components: lightVariant ? [0.96, 0.96, 0.97, 1.0] : [0.05, 0.05, 0.05, 1.0])!)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle tile
    cg.saveGState()
    cg.addPath(tilePath)
    cg.clip()

    // Pure monochrome surface gradient (ultra-subtle satin depth, zero color cast)
    let bgColors: [CGColor] = lightVariant
        ? [
            CGColor(colorSpace: cs, components: [0.992, 0.992, 0.996, 1.0])!,
            CGColor(colorSpace: cs, components: [0.915, 0.915, 0.925, 1.0])!
        ]
        : [
            CGColor(colorSpace: cs, components: [0.135, 0.135, 0.142, 1.0])!,
            CGColor(colorSpace: cs, components: [0.055, 0.055, 0.060, 1.0])!,
            CGColor(colorSpace: cs, components: [0.025, 0.025, 0.028, 1.0])!
        ]
    let bgLocs: [CGFloat] = lightVariant ? [0.0, 1.0] : [0.0, 0.55, 1.0]
    let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors as CFArray, locations: bgLocs)!
    cg.drawLinearGradient(bgGrad,
                          start: CGPoint(x: cx, y: tileRect.maxY),
                          end: CGPoint(x: cx, y: tileRect.minY),
                          options: [])

    // Build shield + carved kinetic pulse bars using even-odd fill for crisp negative space
    let shieldCenter = CGPoint(x: cx, y: cy - s * 0.008)
    let shieldW = s * 0.445
    let shieldH = s * 0.515
    let shield = cleanShieldPath(center: shieldCenter, width: shieldW, height: shieldH)

    // Subtle lift shadow beneath the solid shield mark
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.014),
                 blur: s * 0.032,
                 color: CGColor(colorSpace: cs, components: [0, 0, 0, lightVariant ? 0.18 : 0.48])!)

    let glyph = CGMutablePath()
    glyph.addPath(shield)

    let barCenterY = shieldCenter.y + s * 0.020
    let barSpecs: [(offsetX: CGFloat, height: CGFloat)] = [
        (-0.104, 0.072),
        (-0.052, 0.142),
        ( 0.000, 0.214),
        ( 0.052, 0.142),
        ( 0.104, 0.072)
    ]
    let barW = s * 0.031
    for b in barSpecs {
        let bh = s * b.height
        let bx = cx + s * b.offsetX - barW * 0.5
        let by = barCenterY - bh * 0.5
        let rect = CGRect(x: bx, y: by, width: barW, height: bh)
        glyph.addPath(CGPath(roundedRect: rect, cornerWidth: barW * 0.5, cornerHeight: barW * 0.5, transform: nil))
    }

    cg.saveGState()
    cg.addPath(glyph)
    cg.clip(using: .evenOdd)

    let markColors: [CGColor] = lightVariant
        ? [
            CGColor(colorSpace: cs, components: [0.16, 0.16, 0.17, 1.0])!,
            CGColor(colorSpace: cs, components: [0.05, 0.05, 0.06, 1.0])!
        ]
        : [
            CGColor(colorSpace: cs, components: [1.00, 1.00, 1.00, 1.0])!,
            CGColor(colorSpace: cs, components: [0.85, 0.85, 0.87, 1.0])!
        ]
    let markGrad = CGGradient(colorsSpace: cs, colors: markColors as CFArray, locations: [0.0, 1.0])!
    cg.drawLinearGradient(markGrad,
                          start: CGPoint(x: cx, y: shieldCenter.y + shieldH * 0.5),
                          end: CGPoint(x: cx, y: shieldCenter.y - shieldH * 0.5),
                          options: [])
    cg.restoreGState()
    cg.restoreGState()

    // Crisp ultra-thin hairline edge around the squircle (just like Apple's built-in dark icons)
    cg.saveGState()
    cg.addPath(tilePath.copy(strokingWithWidth: max(1.0, s * 0.006), lineCap: .round, lineJoin: .round, miterLimit: 2))
    cg.clip()
    let rimColors: [CGColor] = lightVariant
        ? [
            CGColor(colorSpace: cs, components: [0.0, 0.0, 0.0, 0.08])!,
            CGColor(colorSpace: cs, components: [0.0, 0.0, 0.0, 0.14])!
        ]
        : [
            CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.28])!,
            CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.06])!,
            CGColor(colorSpace: cs, components: [1.0, 1.0, 1.0, 0.12])!
        ]
    let rimLocs: [CGFloat] = lightVariant ? [0.0, 1.0] : [0.0, 0.5, 1.0]
    let rimGrad = CGGradient(colorsSpace: cs, colors: rimColors as CFArray, locations: rimLocs)!
    cg.drawLinearGradient(rimGrad,
                          start: CGPoint(x: cx, y: tileRect.maxY),
                          end: CGPoint(x: cx, y: tileRect.minY),
                          options: [])
    cg.restoreGState()

    cg.restoreGState() // end squircle clip

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let args = CommandLine.arguments
let outPath = args.count > 1 ? args[1] : "AppIcon.icns"
let previewPath = args.count > 2 ? args[2] : nil
let lightMode = args.contains("--light")

let chunks: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024)
]

var body = Data()
for (ostype, px) in chunks {
    let png = renderIcon(size: px, lightVariant: lightMode)
    if px == 1024, let previewPath {
        try png.write(to: URL(fileURLWithPath: previewPath))
    }
    var typeBytes = ostype.utf8.map { $0 }
    body.append(&typeBytes, count: 4)
    var chunkLen = UInt32(png.count + 8).bigEndian
    withUnsafeBytes(of: &chunkLen) { body.append(contentsOf: $0) }
    body.append(png)
}

var icns = Data()
var magic = "icns".utf8.map { $0 }
icns.append(&magic, count: 4)
var totalLen = UInt32(body.count + 8).bigEndian
withUnsafeBytes(of: &totalLen) { icns.append(contentsOf: $0) }
icns.append(body)

try icns.write(to: URL(fileURLWithPath: outPath))
print("Generated \(outPath) (\(icns.count) bytes, light=\(lightMode))")
