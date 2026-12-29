import AppKit
import Foundation

// App Store 6.1-inch screenshot canvas. Source shots are 1320×2868.
let canvasW = 1179
let canvasH = 2556
let srcDir = "/Users/benny/manhunt-app/docs/app-store-assets/screenshots"
let outDir = "/Users/benny/manhunt-app/docs/app-store-assets/screenshots-marked"

let ink = NSColor(calibratedRed: 0.067, green: 0.086, blue: 0.075, alpha: 1)
let paper = NSColor(calibratedRed: 0.96, green: 0.94, blue: 0.88, alpha: 1)
let gold = NSColor(calibratedRed: 0.93, green: 0.86, blue: 0.28, alpha: 1)
let yellow = NSColor(calibratedRed: 0.98, green: 0.84, blue: 0.22, alpha: 1)
let blue = NSColor(calibratedRed: 0.36, green: 0.56, blue: 0.95, alpha: 1)
let orange = NSColor(calibratedRed: 0.95, green: 0.62, blue: 0.16, alpha: 1)
let green = NSColor(calibratedRed: 0.22, green: 0.74, blue: 0.52, alpha: 1)
let red = NSColor(calibratedRed: 0.90, green: 0.33, blue: 0.25, alpha: 1)

struct Callout {
    let text: String
    let color: NSColor
    /// Canvas y for the pill. Negative x means pin the pill to the right edge.
    let pillTopLeft: CGPoint
    /// Feature point in original 1320×2868 screenshot space, top-left origin.
    let feature: CGPoint
}

struct Shot {
    let source: String
    let output: String
    let kicker: String
    let headline: String
    let splashA: NSColor
    let splashB: NSColor
    let callouts: [Callout]
}

func makeRep() -> NSBitmapImageRep {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: canvasW,
        pixelsHigh: canvasH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fputs("bitmap failed\n", stderr)
        exit(1)
    }
    // Pixel size matches the canvas so AppKit does not emit a 2× Retina bitmap.
    rep.size = NSSize(width: canvasW, height: canvasH)
    return rep
}

func writePNG(_ rep: NSBitmapImageRep, path: String) {
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fputs("png encode failed\n", stderr)
        exit(1)
    }
    do {
        try png.write(to: URL(fileURLWithPath: path))
    } catch {
        fputs("png write failed: \(error)\n", stderr)
        exit(1)
    }
}

func ay(_ top: CGFloat, height: CGFloat = 0) -> CGFloat {
    CGFloat(canvasH) - top - height
}

func serifFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
    // Match the app's serif titles. Didot is the fallback if New York is unavailable.
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    if let descriptor = base.fontDescriptor.withDesign(.serif),
       let font = NSFont(descriptor: descriptor, size: size) {
        return font
    }
    return NSFont(name: "Didot-Bold", size: size) ?? base
}

func drawSplash(center: CGPoint, radius: CGFloat, color: NSColor) {
    let outer = NSRect(
        x: center.x - radius,
        y: ay(center.y, height: radius) - radius,
        width: radius * 2,
        height: radius * 2
    )
    color.withAlphaComponent(0.96).setFill()
    NSBezierPath(ovalIn: outer).fill()
}

func drawText(_ text: String, at topLeft: CGPoint, font: NSFont, color: NSColor, maxWidth: CGFloat, tracking: CGFloat, lineSpacing: CGFloat) {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byWordWrapping
    style.lineSpacing = lineSpacing
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: style,
        .kern: tracking,
    ]
    let bound = (text as NSString).boundingRect(
        with: NSSize(width: maxWidth, height: 500),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: attrs
    )
    (text as NSString).draw(
        with: NSRect(
            x: topLeft.x,
            y: ay(topLeft.y, height: bound.height),
            width: maxWidth,
            height: ceil(bound.height) + 6
        ),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: attrs
    )
}

func pillFont() -> NSFont {
    NSFont(name: "AvenirNext-Heavy", size: 34) ?? NSFont.systemFont(ofSize: 34, weight: .heavy)
}

func pillSize(_ text: String) -> NSSize {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: pillFont(),
        .foregroundColor: ink,
        .kern: 1.1,
    ]
    let size = (text as NSString).size(withAttributes: attrs)
    return NSSize(width: ceil(size.width) + 48, height: ceil(size.height) + 28)
}

func drawPill(_ text: String, at topLeft: CGPoint, fill: NSColor) -> NSRect {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: pillFont(),
        .foregroundColor: ink,
        .kern: 1.1,
    ]
    let size = pillSize(text)
    let rect = NSRect(
        x: topLeft.x,
        y: ay(topLeft.y, height: size.height),
        width: size.width,
        height: size.height
    )
    // Soft shadow so the pill reads on both map and dark UI.
    NSColor.black.withAlphaComponent(0.35).setFill()
    NSBezierPath(roundedRect: rect.offsetBy(dx: 0, dy: -4), xRadius: 28, yRadius: 28).fill()
    fill.setFill()
    NSBezierPath(roundedRect: rect, xRadius: 28, yRadius: 28).fill()
    let textSize = (text as NSString).size(withAttributes: attrs)
    (text as NSString).draw(
        at: NSPoint(x: rect.minX + 24, y: rect.minY + (rect.height - textSize.height) / 2),
        withAttributes: attrs
    )
    return rect
}

func drawArrow(from start: CGPoint, to end: CGPoint, color: NSColor) {
    let dx = end.x - start.x
    let dy = end.y - start.y
    let length = max(hypot(dx, dy), 1)
    // Stop the leader at the ring so it does not cross the feature.
    let inset: CGFloat = 30
    let tip = CGPoint(x: end.x - dx / length * inset, y: end.y - dy / length * inset)
    let path = NSBezierPath()
    path.move(to: NSPoint(x: start.x, y: ay(start.y)))
    path.line(to: NSPoint(x: tip.x, y: ay(tip.y)))
    path.lineWidth = 8
    path.lineCapStyle = .round
    color.setStroke()
    path.stroke()
}

func drawDot(centerTopLeft: CGPoint, color: NSColor) {
    // Open ring keeps the labeled control readable under the markup.
    let radius: CGFloat = 28
    let rect = NSRect(
        x: centerTopLeft.x - radius,
        y: ay(centerTopLeft.y, height: radius) - radius,
        width: radius * 2,
        height: radius * 2
    )
    paper.setStroke()
    let halo = NSBezierPath(ovalIn: rect.insetBy(dx: -6, dy: -6))
    halo.lineWidth = 10
    halo.stroke()
    color.setStroke()
    let ring = NSBezierPath(ovalIn: rect)
    ring.lineWidth = 9
    ring.stroke()
}

let shots: [Shot] = [
    Shot(
        source: "05-live.png",
        output: "01-live-marked.png",
        kicker: "LIVE HUNT",
        headline: "Hunt the park\nin real time",
        splashA: yellow,
        splashB: red,
        callouts: [
            // Left yellow polygon edge, clear of the Gazebo label.
            Callout(text: "PLAY AREA", color: yellow, pillTopLeft: CGPoint(x: 24, y: 1388), feature: CGPoint(x: 300, y: 1480)),
            // Left rim of the blue safe circle, not the word Gazebo.
            Callout(text: "SAFE ZONE", color: blue, pillTopLeft: CGPoint(x: -1, y: 1128), feature: CGPoint(x: 530, y: 1288)),
            // Pill sits on the map above the HUD; ring marks the right cap of Scan tag.
            Callout(text: "SCAN TAG", color: red, pillTopLeft: CGPoint(x: 24, y: 1728), feature: CGPoint(x: 1100, y: 2320)),
        ]
    ),
    Shot(
        source: "06-arena.png",
        output: "02-arena-marked.png",
        kicker: "HOST TOOLS",
        headline: "Draw the park\non a real map",
        splashA: yellow,
        splashB: blue,
        callouts: [
            // Pills sit on the map so they do not cover the Safe and Out chips.
            Callout(text: "SAFE ZONE", color: blue, pillTopLeft: CGPoint(x: -1, y: 760), feature: CGPoint(x: 790, y: 500)),
            Callout(text: "OUT ZONE", color: orange, pillTopLeft: CGPoint(x: -1, y: 858), feature: CGPoint(x: 990, y: 500)),
            // Left cap of Drop point so the button title stays readable.
            Callout(text: "DROP POINT", color: yellow, pillTopLeft: CGPoint(x: 24, y: 1968), feature: CGPoint(x: 470, y: 2180)),
        ]
    ),
    Shot(
        source: "04-lobby.png",
        output: "03-lobby-marked.png",
        kicker: "WITH FRIENDS",
        headline: "Hiders run.\nSeekers hunt.",
        splashA: green,
        splashB: red,
        callouts: [
            // Short callouts sit in the empty middle of each row, left of the badge.
            Callout(text: "SEEKER", color: red, pillTopLeft: CGPoint(x: 430, y: 848), feature: CGPoint(x: 1236, y: 720)),
            Callout(text: "HIDER", color: green, pillTopLeft: CGPoint(x: 450, y: 1004), feature: CGPoint(x: 1236, y: 920)),
        ]
    ),
    Shot(
        source: "03-create.png",
        output: "04-create-marked.png",
        kicker: "CLASSIC",
        headline: "Pick a park.\nSet the rules.",
        splashA: orange,
        splashB: yellow,
        callouts: [
            // Pill sits in the gap under Riverside Green; ring marks that park's radio.
            Callout(text: "YOUR PARK", color: yellow, pillTopLeft: CGPoint(x: 24, y: 1296), feature: CGPoint(x: 1140, y: 920)),
            // Ring marks the Head start stepper; pill sits beside New preset.
            Callout(text: "HEAD START", color: gold, pillTopLeft: CGPoint(x: -1, y: 1616), feature: CGPoint(x: 1140, y: 2140)),
        ]
    ),
    Shot(
        source: "07-results.png",
        output: "05-results-marked.png",
        kicker: "AFTER THE HUNT",
        headline: "See who won.\nThen rematch.",
        splashA: gold,
        splashB: green,
        callouts: [
            // Pill sits in the gap above Rematch; ring marks the left cap, not Home.
            Callout(text: "REMATCH", color: yellow, pillTopLeft: CGPoint(x: 24, y: 628), feature: CGPoint(x: 220, y: 520)),
            // Pill sits above the first score so 120 stays readable.
            Callout(text: "SCORES", color: gold, pillTopLeft: CGPoint(x: -1, y: 1188), feature: CGPoint(x: 1180, y: 1360)),
        ]
    ),
]

do {
    try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
} catch {
    fputs("mkdir failed: \(error)\n", stderr)
    exit(1)
}

let headlineFont = serifFont(size: 86, weight: .semibold)
let kickerFont = NSFont(name: "AvenirNext-Heavy", size: 28) ?? NSFont.systemFont(ofSize: 28, weight: .heavy)

// Screenshot card sits under the headline and behind the callout rings.
let shotH: CGFloat = 2188
let shotW: CGFloat = shotH * 1320 / 2868
let shotX: CGFloat = (CGFloat(canvasW) - shotW) / 2
let shotYTop: CGFloat = 328

for shot in shots {
    guard let src = NSImage(contentsOfFile: "\(srcDir)/\(shot.source)") else {
        fputs("missing \(shot.source)\n", stderr)
        exit(1)
    }
    let rep = makeRep()
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    ink.setFill()
    NSRect(x: 0, y: 0, width: canvasW, height: canvasH).fill()

    // Corner splashes stay off the type block so gold-on-yellow cannot hide the kicker.
    drawSplash(center: CGPoint(x: -108, y: -48), radius: 156, color: shot.splashA)
    drawSplash(center: CGPoint(x: 1248, y: -8), radius: 148, color: shot.splashB)
    drawSplash(center: CGPoint(x: -96, y: 2604), radius: 148, color: shot.splashB)
    drawSplash(center: CGPoint(x: 1240, y: 2596), radius: 156, color: shot.splashA)

    let shotRect = NSRect(x: shotX, y: ay(shotYTop, height: shotH), width: shotW, height: shotH)
    NSGraphicsContext.current?.saveGraphicsState()
    NSBezierPath(roundedRect: shotRect, xRadius: 44, yRadius: 44).addClip()
    src.draw(in: shotRect, from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.current?.restoreGraphicsState()

    paper.withAlphaComponent(0.22).setStroke()
    let border = NSBezierPath(roundedRect: shotRect, xRadius: 44, yRadius: 44)
    border.lineWidth = 3
    border.stroke()

    drawText(shot.kicker, at: CGPoint(x: 56, y: 48), font: kickerFont, color: gold, maxWidth: 780, tracking: 3.6, lineSpacing: 0)
    drawText(shot.headline, at: CGPoint(x: 52, y: 90), font: headlineFont, color: paper, maxWidth: 1060, tracking: -1.2, lineSpacing: 6)

    for call in shot.callouts {
        let mapped = CGPoint(
            x: shotX + call.feature.x * (shotW / 1320),
            y: shotYTop + call.feature.y * (shotH / 2868)
        )
        let size = pillSize(call.text)
        let x = call.pillTopLeft.x < 0 ? CGFloat(canvasW) - 28 - size.width : call.pillTopLeft.x
        let origin = CGPoint(x: x, y: call.pillTopLeft.y)
        let pill = drawPill(call.text, at: origin, fill: call.color)
        let start: CGPoint
        if call.pillTopLeft.x < 0 {
            start = CGPoint(x: pill.minX, y: origin.y + size.height / 2)
        } else {
            start = CGPoint(x: pill.maxX, y: origin.y + size.height / 2)
        }
        drawArrow(from: start, to: mapped, color: call.color)
        drawDot(centerTopLeft: mapped, color: call.color)
    }

    NSGraphicsContext.restoreGraphicsState()
    writePNG(rep, path: "\(outDir)/\(shot.output)")
    print("wrote \(shot.output)")
}
