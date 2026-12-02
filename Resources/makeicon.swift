#!/usr/bin/env swift
// Renders a 1024×1024 master PNG for the app icon — run via Resources/makeicon.sh.
//
// A crescent moon (Focus) over a small Dock shelf, on the rounded-square
// gradient macOS expects. The crescent is FocusBrowser's.

import AppKit

let size: CGFloat = 1024
let inset: CGFloat = size * 0.085     // macOS leaves a margin around the artwork
let plate = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)

// Crescent geometry: a disc with a second, offset disc subtracted from it.
let moonR = plate.width * 0.300
let moonC = CGPoint(x: plate.midX - plate.width * 0.04, y: plate.midY + plate.height * 0.09)
let biteR = moonR * 0.94
let biteC = CGPoint(x: moonC.x + moonR * 0.60, y: moonC.y + moonR * 0.26)

func circle(_ c: CGPoint, _ r: CGFloat) -> CGRect {
    CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
}

/// The crescent as an exact two-arc outline: the far side of the moon disc, then
/// back along the arc of the subtracted disc.
///
/// Subtracting one disc from another can't be done with a single even-odd fill —
/// that also fills the part of the subtracted disc sticking out past the moon.
/// Clipping fixes the fill but then a drop shadow gets clipped too. A real
/// outline avoids both problems and gives a crisp, shadowable shape.
func crescentPath() -> CGPath {
    func norm(_ a: CGFloat) -> CGFloat {
        var x = a
        while x < 0 { x += 2 * .pi }
        while x >= 2 * .pi { x -= 2 * .pi }
        return x
    }
    func angle(from c: CGPoint, to p: CGPoint) -> CGFloat { atan2(p.y - c.y, p.x - c.x) }

    let d = hypot(biteC.x - moonC.x, biteC.y - moonC.y)
    let u = CGPoint(x: (biteC.x - moonC.x) / d, y: (biteC.y - moonC.y) / d)
    // Distance from the moon's centre to the chord where the two circles meet.
    let a = (moonR * moonR - biteR * biteR + d * d) / (2 * d)
    let h = (moonR * moonR - a * a).squareRoot()
    let base = CGPoint(x: moonC.x + a * u.x, y: moonC.y + a * u.y)
    let i1 = CGPoint(x: base.x + h * u.y, y: base.y - h * u.x)
    let i2 = CGPoint(x: base.x - h * u.y, y: base.y + h * u.x)

    let path = CGMutablePath()
    // Counter-clockwise along the moon from i2 to i1, i.e. the long way round,
    // avoiding the side the bite is on.
    path.addArc(center: moonC, radius: moonR,
                startAngle: angle(from: moonC, to: i2),
                endAngle: angle(from: moonC, to: i1),
                clockwise: false)
    // Back along the bite's arc — the one bulging into the moon, which is the arc
    // that passes the direction pointing from the bite back toward the moon.
    let psi1 = angle(from: biteC, to: i1)
    let psi2 = angle(from: biteC, to: i2)
    let inward = atan2(-u.y, -u.x)
    let ccwSpan = norm(psi2 - psi1)
    let inwardIsCCW = norm(inward - psi1) < ccwSpan
    path.addArc(center: biteC, radius: biteR,
                startAngle: psi1, endAngle: psi2, clockwise: !inwardIsCCW)
    path.closeSubpath()
    return path
}

let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }

let clip = NSBezierPath(roundedRect: plate,
                        xRadius: plate.width * 0.235,
                        yRadius: plate.width * 0.235)

// Background: deep indigo → violet → blue, the night the Focus moon lives in.
ctx.saveGState()
clip.addClip()
NSGradient(colors: [
    NSColor(srgbRed: 0.13, green: 0.11, blue: 0.40, alpha: 1),
    NSColor(srgbRed: 0.40, green: 0.21, blue: 0.76, alpha: 1),
    NSColor(srgbRed: 0.31, green: 0.45, blue: 0.96, alpha: 1),
], atLocations: [0.0, 0.55, 1.0], colorSpace: .sRGB)!
    .draw(in: plate, angle: -60)
ctx.restoreGState()

// Crescent, with a soft shadow to lift it off the plate.
ctx.saveGState()
clip.addClip()
ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.010),
              blur: size * 0.028,
              color: NSColor(white: 0, alpha: 0.32).cgColor)
ctx.addPath(crescentPath())
ctx.setFillColor(NSColor(srgbRed: 0.99, green: 0.98, blue: 0.93, alpha: 1).cgColor)
ctx.fillPath()
ctx.restoreGState()

// Dock shelf with four app tiles.
let shelf = CGRect(x: plate.minX + plate.width * 0.14, y: plate.minY + plate.height * 0.10,
                   width: plate.width * 0.72, height: plate.height * 0.17)
ctx.saveGState()
NSColor(white: 1, alpha: 0.22).setFill()
NSBezierPath(roundedRect: shelf, xRadius: shelf.height * 0.32, yRadius: shelf.height * 0.32).fill()
let tileColors: [NSColor] = [
    NSColor(srgbRed: 0.33, green: 0.76, blue: 0.98, alpha: 1),
    NSColor(srgbRed: 0.99, green: 0.62, blue: 0.27, alpha: 1),
    NSColor(srgbRed: 0.36, green: 0.85, blue: 0.52, alpha: 1),
    NSColor(srgbRed: 0.98, green: 0.36, blue: 0.52, alpha: 1),
]
let tile = shelf.height * 0.66
let gap = (shelf.width - tile * 4) / 5
ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.006), blur: size * 0.014,
              color: NSColor(white: 0, alpha: 0.28).cgColor)
for (i, color) in tileColors.enumerated() {
    let r = CGRect(x: shelf.minX + gap + CGFloat(i) * (tile + gap), y: shelf.midY - tile / 2,
                   width: tile, height: tile)
    color.setFill()
    NSBezierPath(roundedRect: r, xRadius: tile * 0.24, yRadius: tile * 0.24).fill()
}
ctx.restoreGState()

// A thin highlight across the top, the way Apple's own icons catch light.
ctx.saveGState()
clip.addClip()
NSGradient(starting: NSColor(white: 1, alpha: 0.16), ending: NSColor(white: 1, alpha: 0))!
    .draw(in: CGRect(x: plate.minX, y: plate.midY, width: plate.width, height: plate.height / 2),
          angle: -90)
ctx.restoreGState()

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png")
try png.write(to: out)
FileHandle.standardError.write(Data("wrote \(out.path)\n".utf8))
