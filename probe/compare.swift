import AppKit
// compare.swift A B: for each screen in both, how much of the picture differs and in which bands.
let a = CommandLine.arguments[1], b = CommandLine.arguments[2]
func pixels(_ path: String) -> (Int, Int, [UInt8])? {
    guard let img = NSImage(contentsOfFile: path), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let w = cg.width / 3, h = cg.height / 3
    var d = [UInt8](repeating: 0, count: w * h * 4)
    let c = CGContext(data: &d, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (w, h, d)
}
for f in (try! FileManager.default.contentsOfDirectory(atPath: a)).filter({ $0.hasSuffix(".png") }).sorted() {
    guard let x = pixels(a + "/" + f), let y = pixels(b + "/" + f), x.0 == y.0, x.1 == y.1 else { print("CMP DIFF \(f): only one side"); continue }
    let (w, h, p) = x, q = y.2
    var rows = [Int](repeating: 0, count: h), n = 0
    for r in 0..<h { for col in 0..<w { let i = (r * w + col) * 4
        if abs(Int(p[i]) - Int(q[i])) + abs(Int(p[i+1]) - Int(q[i+1])) + abs(Int(p[i+2]) - Int(q[i+2])) > 60 { rows[r] += 1; n += 1 } } }
    var bands: [String] = [], start = -1, last = -100
    for r in 0..<h where rows[r] > 2 { if r - last > 12 { if start >= 0 { bands.append("\(start)-\(last)") }; start = r }; last = r }
    if start >= 0 { bands.append("\(start)-\(last)") }
    print("CMP DIFF \(f): \(String(format: "%.2f", 100 * Double(n) / Double(w * h)))% of \(w)x\(h), rows \(bands.joined(separator: " "))")
}
