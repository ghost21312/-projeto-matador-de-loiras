import AppKit
import Foundation
// Monta folhas PNG com 6 capturas (3 × 2), em ordem, com o nome de cada tela.
// Entrada: pasta Capturas exportada por `xcresulttool export attachments` (com manifest.json).
let dir = URL(fileURLWithPath: "Capturas", isDirectory: true)
let out = URL(fileURLWithPath: "Telas", isDirectory: true)
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func collect(_ any: Any, into list: inout [(String, String)]) {
    if let d = any as? [String: Any] {
        if let file = d["exportedFileName"] as? String, let name = d["suggestedHumanReadableName"] as? String { list.append((name, file)) }
        d.values.forEach { collect($0, into: &list) }
    } else if let a = any as? [Any] { a.forEach { collect($0, into: &list) } }
}
var items: [(String, String)] = []
let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("manifest.json")))
collect(manifest, into: &items)
items = items.filter { $0.0.range(of: #"^\d{3} "#, options: .regularExpression) != nil }.sorted { $0.0 < $1.0 }
print("Capturas:", items.count)
// Também cada tela em resolução total (para divulgação), com o nome da tela.
for (i, item) in items.enumerated() {
    var t = String(item.0.dropFirst(4))
    if let r = t.range(of: #"_\d+_[0-9A-F-]+\.png$"#, options: .regularExpression) { t.removeSubrange(r) }
    let safe = t.replacingOccurrences(of: " · ", with: "-").replacingOccurrences(of: " ", with: "-")
        .folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber || $0 == "-" }
    try? FileManager.default.copyItem(at: dir.appendingPathComponent(item.1), to: out.appendingPathComponent(String(format: "HD-%03d-", i + 1) + safe + ".png"))
}

let cellW: CGFloat = 590, cellH: CGFloat = 1278, label: CGFloat = 80, pad: CGFloat = 44
let cols = 3, rows = 2
let size = NSSize(width: CGFloat(cols) * cellW + CGFloat(cols + 1) * pad, height: CGFloat(rows) * (cellH + label) + CGFloat(rows + 1) * pad)
func title(_ raw: String) -> String {
    var t = String(raw.dropFirst(4))
    if let r = t.range(of: #"_\d+_[0-9A-F-]+\.png$"#, options: .regularExpression) { t.removeSubrange(r) }
    return t
}
for (page, start) in stride(from: 0, to: items.count, by: cols * rows).enumerated() {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(red: 0.96, green: 0.96, blue: 0.973, alpha: 1).setFill()
    NSRect(origin: .zero, size: size).fill()
    for (i, item) in items[start..<min(start + cols * rows, items.count)].enumerated() {
        guard let image = NSImage(contentsOf: dir.appendingPathComponent(item.1)) else { continue }
        let c = i % cols, r = i / cols
        let x = pad + CGFloat(c) * (cellW + pad)
        let yTop = size.height - pad - CGFloat(r) * (cellH + label + pad)
        let frame = NSRect(x: x, y: yTop - cellH, width: cellW, height: cellH)
        let path = NSBezierPath(roundedRect: frame, xRadius: 36, yRadius: 36)
        NSGraphicsContext.current?.saveGraphicsState()
        path.addClip()
        image.draw(in: frame)
        NSGraphicsContext.current?.restoreGraphicsState()
        NSColor(white: 0, alpha: 0.08).setStroke(); path.lineWidth = 2; path.stroke()
        let text = title(item.0) as NSString
        let style = NSMutableParagraphStyle(); style.alignment = .center
        text.draw(in: NSRect(x: x, y: yTop - cellH - label + 12, width: cellW, height: label - 20),
                  withAttributes: [.font: NSFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: NSColor(red: 0.125, green: 0.125, blue: 0.153, alpha: 1), .paragraphStyle: style])
    }
    NSGraphicsContext.restoreGraphicsState()
    let png = rep.representation(using: .png, properties: [:])!
    let name = String(format: "MDL-telas-%02d.png", page + 1)
    try png.write(to: out.appendingPathComponent(name))
    print(name, png.count / 1024, "KB")
}
