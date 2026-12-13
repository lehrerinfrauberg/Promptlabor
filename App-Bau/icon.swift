// Zeichnet das App-Symbol (1024 px): Kachel mit weißem Diagonalband wie im Labor. Aufruf: swift icon.swift ausgabe.png
import Cocoa

let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
func rgb(_ h: Int) -> NSColor { NSColor(red: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }

let rect = NSRect(x: 100, y: 100, width: 824, height: 824)
let bg = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
NSGraphicsContext.saveGraphicsState()
bg.addClip()
rgb(0x1d4b57).setFill(); rect.fill()
// Diagonale Ecken: oben links Limette, unten rechts Orange, weißes Band dazwischen
func dreieck(_ pts: [NSPoint], _ c: NSColor) { let p = NSBezierPath(); p.move(to: pts[0]); pts.dropFirst().forEach { p.line(to: $0) }; p.close(); c.setFill(); p.fill() }
dreieck([NSPoint(x: 100, y: 924), NSPoint(x: 560, y: 924), NSPoint(x: 100, y: 464)], rgb(0xc3c62b))
dreieck([NSPoint(x: 924, y: 100), NSPoint(x: 924, y: 470), NSPoint(x: 554, y: 100)], rgb(0xe07a22))
let band = NSBezierPath()
band.move(to: NSPoint(x: 100, y: 464)); band.line(to: NSPoint(x: 560, y: 924)); band.line(to: NSPoint(x: 924, y: 924))
band.line(to: NSPoint(x: 924, y: 470)); band.line(to: NSPoint(x: 554, y: 100)); band.line(to: NSPoint(x: 100, y: 100)); band.close()
NSColor.white.setFill(); band.fill()
NSGraphicsContext.restoreGraphicsState()

// Erlenmeyerkolben mit Sprechblasen-Punkten (Linienstil wie die Labor-Symbole)
let ink = rgb(0x1d4b57)
ink.setStroke()
let k = NSBezierPath(); k.lineWidth = 34; k.lineJoinStyle = .round; k.lineCapStyle = .round
k.move(to: NSPoint(x: 440, y: 760)); k.line(to: NSPoint(x: 440, y: 590)); k.line(to: NSPoint(x: 300, y: 330))
k.curve(to: NSPoint(x: 340, y: 270), controlPoint1: NSPoint(x: 285, y: 300), controlPoint2: NSPoint(x: 305, y: 270))
k.line(to: NSPoint(x: 684, y: 270))
k.curve(to: NSPoint(x: 724, y: 330), controlPoint1: NSPoint(x: 719, y: 270), controlPoint2: NSPoint(x: 739, y: 300))
k.line(to: NSPoint(x: 584, y: 590)); k.line(to: NSPoint(x: 584, y: 760)); k.stroke()
let r = NSBezierPath(); r.lineWidth = 34; r.lineCapStyle = .round
r.move(to: NSPoint(x: 400, y: 760)); r.line(to: NSPoint(x: 624, y: 760)); r.stroke()
ink.setFill()
for (x, y) in [(430, 380), (512, 380), (594, 380)] { NSBezierPath(ovalIn: NSRect(x: x - 26, y: y - 26, width: 52, height: 52)).fill() }

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
