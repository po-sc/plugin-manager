// Рисует иконку (штекер на тёмном фоне) и собирает Resources/AppIcon.icns.
// Запуск: swift scripts/make_icon.swift
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func c(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s / 1024, y: s / 1024)

    // Фон: скруглённый квадрат macOS (824 в поле 1024), тёмный градиент
    let bg = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: c(0x000000, 0.35).cgColor)
    c(0x1a1917).setFill(); bg.fill()
    ctx.restoreGState()
    NSGradient(colors: [c(0x2c2a27), c(0x161513)])!.draw(in: bg, angle: -90)
    c(0x3a3834).setStroke(); bg.lineWidth = 4; bg.stroke()

    // Цветные точки форматов внизу (AU, VST3, VST2, AAX, CLAP)
    let dots: [UInt32] = [0x6aa4e8, 0xb48cf0, 0xd0aa62, 0x5cc890, 0xec7590]
    for (i, col) in dots.enumerated() {
        let x = 512 - 2 * 74 + CGFloat(i) * 74
        c(col).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 22, y: 190, width: 44, height: 44)).fill()
    }

    // Кабель: из низа корпуса уходит вниз-влево плавной дугой
    let cable = NSBezierPath()
    cable.move(to: NSPoint(x: 512, y: 430))
    cable.curve(to: NSPoint(x: 300, y: 300), controlPoint1: NSPoint(x: 512, y: 330), controlPoint2: NSPoint(x: 380, y: 300))
    cable.curve(to: NSPoint(x: 190, y: 330), controlPoint1: NSPoint(x: 250, y: 300), controlPoint2: NSPoint(x: 215, y: 310))
    cable.lineWidth = 46; cable.lineCapStyle = .round
    c(0xc76a12).setStroke(); cable.stroke()

    // Штыри
    for x in [432.0, 552.0] {
        let pin = NSBezierPath(roundedRect: NSRect(x: x, y: 640, width: 40, height: 170), xRadius: 14, yRadius: 14)
        NSGradient(colors: [c(0xe9e4da), c(0xa9a398)])!.draw(in: pin, angle: 0)
    }
    // Корпус вилки
    let body = NSBezierPath()
    body.move(to: NSPoint(x: 352, y: 660))
    body.line(to: NSPoint(x: 672, y: 660))
    body.line(to: NSPoint(x: 672, y: 560))
    body.curve(to: NSPoint(x: 552, y: 440), controlPoint1: NSPoint(x: 672, y: 490), controlPoint2: NSPoint(x: 620, y: 450))
    body.line(to: NSPoint(x: 472, y: 440))
    body.curve(to: NSPoint(x: 352, y: 560), controlPoint1: NSPoint(x: 404, y: 450), controlPoint2: NSPoint(x: 352, y: 490))
    body.close()
    NSGradient(colors: [c(0xf6a447), c(0xc76a12)])!.draw(in: body, angle: -90)
    // Блик и прорезь
    c(0xffffff, 0.22).setFill()
    NSBezierPath(roundedRect: NSRect(x: 380, y: 612, width: 264, height: 26), xRadius: 13, yRadius: 13).fill()
    c(0x000000, 0.18).setFill()
    NSBezierPath(roundedRect: NSRect(x: 452, y: 520, width: 120, height: 22), xRadius: 11, yRadius: 11).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! draw(px).write(to: iconset.appendingPathComponent("icon_\(name).png"))
}
try! draw(1024).write(to: root.appendingPathComponent("Resources/AppIcon.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Resources/AppIcon.icns готов" : "iconutil: ошибка")
