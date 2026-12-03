// Draws the Red Pen app icon: a red marker circle on a warm white tile.
import Cocoa

let size = 1024.0
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGraphicsContext.current?.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.25)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.set()
NSColor(calibratedRed: 0.99, green: 0.97, blue: 0.93, alpha: 1).setFill()
tile.fill()
NSGraphicsContext.current?.restoreGraphicsState()

// Three grey lines, like text on a page.
NSColor(calibratedWhite: 0.78, alpha: 1).setFill()
for (y, w) in [(640.0, 420.0), (495.0, 500.0), (350.0, 340.0)] {
    NSBezierPath(roundedRect: NSRect(x: 262, y: y, width: w, height: 34), xRadius: 17, yRadius: 17).fill()
}

// A loose hand-drawn loop around the middle line, open at the end.
let loop = NSBezierPath()
loop.move(to: NSPoint(x: 690, y: 590))
loop.curve(to: NSPoint(x: 215, y: 515), controlPoint1: NSPoint(x: 540, y: 640), controlPoint2: NSPoint(x: 225, y: 625))
loop.curve(to: NSPoint(x: 530, y: 418), controlPoint1: NSPoint(x: 205, y: 430), controlPoint2: NSPoint(x: 390, y: 410))
loop.curve(to: NSPoint(x: 808, y: 505), controlPoint1: NSPoint(x: 700, y: 425), controlPoint2: NSPoint(x: 815, y: 455))
loop.curve(to: NSPoint(x: 630, y: 600), controlPoint1: NSPoint(x: 800, y: 565), controlPoint2: NSPoint(x: 710, y: 600))
loop.lineWidth = 46
loop.lineCapStyle = .round
loop.lineJoinStyle = .round
NSColor(calibratedRed: 0.93, green: 0.11, blue: 0.11, alpha: 1).setStroke()
loop.stroke()

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
