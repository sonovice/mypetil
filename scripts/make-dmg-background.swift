#!/usr/bin/env xcrun swift
// Draws the background of the disk image: Resources/dmg/background.tiff (1x and 2x in one file).
// Run it only when the design changes. Icon positions are in scripts/release.sh.
import AppKit

let size = NSSize(width: 600, height: 380)

func render(scale: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // Light in the middle: Finder writes the icon names in black or white depending on the
    // system appearance, and both have to be legible.
    NSGradient(starting: NSColor(srgbRed: 0.45, green: 0.66, blue: 0.68, alpha: 1),
               ending: NSColor(srgbRed: 0.30, green: 0.50, blue: 0.56, alpha: 1))!
        .draw(in: NSRect(origin: .zero, size: size), angle: -90)

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 262, y: 200)); arrow.line(to: NSPoint(x: 338, y: 200))
    arrow.move(to: NSPoint(x: 314, y: 224)); arrow.line(to: NSPoint(x: 338, y: 200)); arrow.line(to: NSPoint(x: 314, y: 176))
    arrow.lineWidth = 9
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    NSColor.white.withAlphaComponent(0.9).setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let data = NSBitmapImageRep.representationOfImageReps(in: [render(scale: 1), render(scale: 2)], using: .tiff,
                                                      properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.lzw.rawValue])!
try! data.write(to: URL(fileURLWithPath: "Resources/dmg/background.tiff"))
