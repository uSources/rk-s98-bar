// Genera AppIcon.icns: `swift icono.swift`
import AppKit
func dibujar(_ lado: CGFloat) -> Data {
    let img = NSImage(size: NSSize(width: lado, height: lado))
    img.lockFocus()
    let m = lado * 0.1, r = NSRect(x: m, y: m, width: lado - 2 * m, height: lado - 2 * m)
    let fondo = NSBezierPath(roundedRect: r, xRadius: lado * 0.18, yRadius: lado * 0.18)
    NSGradient(colors: [NSColor(red: 0.16, green: 0.12, blue: 0.32, alpha: 1), NSColor(red: 0.05, green: 0.05, blue: 0.1, alpha: 1)])!.draw(in: fondo, angle: -90)
    // Teclas de colores en arcoíris
    let filas = 4, cols = 7
    let zona = NSRect(x: r.minX + lado * 0.1, y: r.minY + lado * 0.14, width: r.width - lado * 0.2, height: r.height * 0.42)
    let kw = zona.width / CGFloat(cols), kh = zona.height / CGFloat(filas)
    for f in 0..<filas { for c in 0..<cols {
        if f == 0 && (c == 2 || c == 3 || c == 4) { continue }
        let k = NSRect(x: zona.minX + CGFloat(c) * kw + kw * 0.1, y: zona.minY + CGFloat(f) * kh + kh * 0.12, width: kw * 0.8, height: kh * 0.76)
        NSColor(hue: CGFloat(c) / CGFloat(cols) * 0.85 + CGFloat(f) * 0.03, saturation: 0.75, brightness: 1, alpha: 1).setFill()
        NSBezierPath(roundedRect: k, xRadius: kw * 0.15, yRadius: kw * 0.15).fill()
    }}
    let barra = NSRect(x: zona.minX + kw * 2.1, y: zona.minY + kh * 0.12, width: kw * 2.8, height: kh * 0.76)
    NSColor(white: 0.95, alpha: 1).setFill()
    NSBezierPath(roundedRect: barra, xRadius: kw * 0.15, yRadius: kw * 0.15).fill()
    // Pantalla
    let p = NSRect(x: r.minX + lado * 0.2, y: zona.maxY + lado * 0.06, width: r.width - lado * 0.4, height: lado * 0.2)
    NSColor.black.setFill(); NSBezierPath(roundedRect: p.insetBy(dx: -lado * 0.015, dy: -lado * 0.015), xRadius: lado * 0.04, yRadius: lado * 0.04).fill()
    NSGradient(colors: [NSColor(red: 0.2, green: 0.6, blue: 1, alpha: 1), NSColor(red: 0.6, green: 0.3, blue: 1, alpha: 1)])!.draw(in: NSBezierPath(roundedRect: p, xRadius: lado * 0.03, yRadius: lado * 0.03), angle: 0)
    img.unlockFocus()
    let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
    return rep.representation(using: .png, properties: [:])!
}
let dir = URL(fileURLWithPath: "AppIcon.iconset")
try? FileManager.default.removeItem(at: dir)
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for b in [16, 32, 128, 256, 512] {
    try! dibujar(CGFloat(b)).write(to: dir.appendingPathComponent("icon_\(b)x\(b).png"))
    try! dibujar(CGFloat(b * 2)).write(to: dir.appendingPathComponent("icon_\(b)x\(b)@2x.png"))
}
