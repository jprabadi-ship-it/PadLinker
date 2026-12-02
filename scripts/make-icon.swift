// アイコンを描く（案B：紺地に Mac と iPad、間を光る線でつなぐ）：swift scripts/make-icon.swift <出力.png>
import AppKit
let out = CommandLine.arguments[1]
let S: CGFloat = 1024
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
// macOS のアイコン枠（1024 の中に 824 の角丸、影つき）
func base(_ colors: [NSColor], angle: CGFloat, draw: (NSRect) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let r = NSRect(x: 100, y: 100, width: 824, height: 824)
    let p = NSBezierPath(roundedRect: r, xRadius: 185, yRadius: 185)
    let sh = NSShadow(); sh.shadowColor = rgb(0, 0.35); sh.shadowBlurRadius = 28; sh.shadowOffset = NSSize(width: 0, height: -12)
    NSGraphicsContext.saveGraphicsState(); sh.set(); rgb(0x000000).setFill(); p.fill(); NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: colors)!.draw(in: p, angle: angle)
    // 上の方をほんのり明るく
    NSGraphicsContext.saveGraphicsState(); p.addClip()
    NSGradient(colors: [rgb(0xFFFFFF, 0.18), rgb(0xFFFFFF, 0)])!.draw(in: NSRect(x: 100, y: 520, width: 824, height: 404), angle: -90)
    draw(r)
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}
func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ rad: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: rad, yRadius: rad)
}
func symbol(_ name: String, _ pt: CGFloat, _ color: NSColor, center: NSPoint, weight: NSFont.Weight = .bold) {
    let cfg = NSImage.SymbolConfiguration(pointSize: pt, weight: weight).applying(.init(paletteColors: [color]))
    guard let im = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return }
    im.draw(in: NSRect(x: center.x - im.size.width / 2, y: center.y - im.size.height / 2, width: im.size.width, height: im.size.height))
}
// 画面（外枠＋中の光る面）
func screen(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, frame: NSColor, glass: [NSColor], bezel: CGFloat, rad: CGFloat) {
    let sh = NSShadow(); sh.shadowColor = rgb(0, 0.28); sh.shadowBlurRadius = 22; sh.shadowOffset = NSSize(width: 0, height: -10)
    NSGraphicsContext.saveGraphicsState(); sh.set(); frame.setFill(); rr(x, y, w, h, rad).fill(); NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: glass)!.draw(in: rr(x + bezel, y + bezel, w - bezel * 2, h - bezel * 2, max(rad - bezel, 6)), angle: -60)
}
func save(_ rep: NSBitmapImageRep, _ name: String) {
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
}

// B：夜空の紺。左にMacの画面、右にiPad、間を光る線でつなぐ
save(base([rgb(0x141B3D), rgb(0x3A2C7A)], angle: -70) { _ in
    // 光る線
    let line = NSBezierPath(); line.move(to: NSPoint(x: 470, y: 520)); line.line(to: NSPoint(x: 600, y: 520))
    line.lineWidth = 22; line.lineCapStyle = .round
    let g = NSShadow(); g.shadowColor = rgb(0x5EE7FF, 0.9); g.shadowBlurRadius = 30
    NSGraphicsContext.saveGraphicsState(); g.set(); rgb(0x8AF0FF).setStroke(); line.stroke(); NSGraphicsContext.restoreGraphicsState()
    // Mac の画面＋台
    screen(190, 400, 330, 250, frame: rgb(0xE9ECF5), glass: [rgb(0x4F7BFF), rgb(0x7A5CFF)], bezel: 18, rad: 26)
    rgb(0xE9ECF5).setFill(); rr(325, 345, 60, 60, 6).fill(); rr(270, 330, 170, 26, 13).fill()
    // iPad（横向き）
    screen(560, 410, 280, 210, frame: rgb(0xE9ECF5), glass: [rgb(0x4FE3D6), rgb(0x4F7BFF)], bezel: 20, rad: 34)
    // 線の両端の点
    for x in [470.0, 600.0] as [CGFloat] {
        NSGraphicsContext.saveGraphicsState(); g.set(); rgb(0xFFFFFF).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - 20, y: 500, width: 40, height: 40)).fill(); NSGraphicsContext.restoreGraphicsState()
    }
}, "icon")

