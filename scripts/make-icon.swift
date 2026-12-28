// Draws AppIcon.icns: a softbox seen from the front, half warm and half cool.
// Run from the project folder: swift scripts/make-icon.swift
import AppKit

func color(_ hex: Int, _ alpha: Double = 1) -> NSColor {
    NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
            blue: Double(hex & 255) / 255, alpha: alpha)
}

func octagon(radius: Double) -> NSBezierPath {
    let path = NSBezierPath()
    for i in 0..<8 {
        let angle = (Double(i) + 0.5) * .pi / 4
        let point = NSPoint(x: 512 + radius * cos(angle), y: 512 + radius * sin(angle))
        i == 0 ? path.move(to: point) : path.line(to: point)
    }
    path.close()
    path.lineJoinStyle = .round
    return path
}

func draw() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(0x3A3F4B), ending: color(0x14161B))!.draw(in: tile, angle: -90)
    tile.addClip()
    NSGradient(starting: color(0xFFE2B0, 0.55), ending: color(0xFFE2B0, 0))!
        .draw(fromCenter: NSPoint(x: 512, y: 512), radius: 180, toCenter: NSPoint(x: 512, y: 512), radius: 470)

    let frame = octagon(radius: 310)
    color(0x0B0C0F).setFill()
    frame.fill()
    NSGradient(colors: [color(0xFFB45C), color(0xFFF3DF), color(0xFFFFFF), color(0xE3F0FF), color(0x8FC4FF)])!
        .draw(in: octagon(radius: 268), angle: 0)

    color(0x0B0C0F, 0.13).setStroke()
    for i in 0..<4 {
        let angle = (Double(i) + 0.5) * .pi / 4
        let seam = NSBezierPath()
        seam.move(to: NSPoint(x: 512 + 268 * cos(angle), y: 512 + 268 * sin(angle)))
        seam.line(to: NSPoint(x: 512 - 268 * cos(angle), y: 512 - 268 * sin(angle)))
        seam.lineWidth = 7
        seam.stroke()
    }
}

func png(size: Int) -> Data {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    NSGraphicsContext.current!.cgContext.scaleBy(x: Double(size) / 1024, y: Double(size) / 1024)
    draw()
    return image.representation(using: .png, properties: [:])!
}

let iconset = FileManager.default.temporaryDirectory.appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size: size).write(to: iconset.appending(path: "icon_\(size)x\(size).png"))
    try png(size: size * 2).write(to: iconset.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let iconutil = try Process.run(URL(filePath: "/usr/bin/iconutil"),
                               arguments: ["-c", "icns", iconset.path, "-o", "AppIcon.icns"])
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
