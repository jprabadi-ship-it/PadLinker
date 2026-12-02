// 見比べ用の一枚：大（256）と小（64・32）を並べる。swift sheet.swift <案のフォルダ> <出力.png>
import AppKit
let dir = CommandLine.arguments[1], names = ["A", "B", "C", "D"]
let W: CGFloat = 1400, H: CGFloat = 520
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor(white: 0.93, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H / 2).fill()
NSColor(white: 0.16, alpha: 1).setFill(); NSRect(x: 0, y: H / 2, width: W, height: H / 2).fill()
for (i, n) in names.enumerated() {
    let im = NSImage(contentsOfFile: "\(dir)/\(n).png")!
    let x = 40 + CGFloat(i) * 345
    im.draw(in: NSRect(x: x, y: 20, width: 220, height: 220))                      // 明るい背景・大
    im.draw(in: NSRect(x: x + 230, y: 140, width: 64, height: 64))                  // 小
    im.draw(in: NSRect(x: x + 246, y: 90, width: 32, height: 32))
    im.draw(in: NSRect(x: x, y: H / 2 + 20, width: 220, height: 220))               // 暗い背景・大
    im.draw(in: NSRect(x: x + 230, y: H / 2 + 140, width: 64, height: 64))
    im.draw(in: NSRect(x: x + 246, y: H / 2 + 90, width: 32, height: 32))
    let label = NSAttributedString(string: n, attributes: [.font: NSFont.boldSystemFont(ofSize: 44), .foregroundColor: NSColor.systemRed])
    label.draw(at: NSPoint(x: x + 240, y: 20))
}
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
