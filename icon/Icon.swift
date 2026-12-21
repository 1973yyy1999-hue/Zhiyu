import AppKit

// All of the artwork uses 1024×1024 design coordinates, origin at the top left.
func color(_ hex:Int, _ alpha:Double = 1) -> NSColor {
    NSColor(srgbRed: Double((hex >> 16) & 255)/255, green: Double((hex >> 8) & 255)/255, blue: Double(hex & 255)/255, alpha: alpha)
}

func plate() -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: .init(x: 386, y: 100))
    p.line(to: .init(x: 638, y: 100))
    p.curve(to: .init(x: 871, y: 153), controlPoint1: .init(x: 753, y: 100), controlPoint2: .init(x: 820, y: 102))
    p.curve(to: .init(x: 924, y: 386), controlPoint1: .init(x: 922, y: 204), controlPoint2: .init(x: 924, y: 271))
    p.line(to: .init(x: 924, y: 638))
    p.curve(to: .init(x: 871, y: 871), controlPoint1: .init(x: 924, y: 753), controlPoint2: .init(x: 922, y: 820))
    p.curve(to: .init(x: 638, y: 924), controlPoint1: .init(x: 820, y: 922), controlPoint2: .init(x: 753, y: 924))
    p.line(to: .init(x: 386, y: 924))
    p.curve(to: .init(x: 153, y: 871), controlPoint1: .init(x: 271, y: 924), controlPoint2: .init(x: 204, y: 922))
    p.curve(to: .init(x: 100, y: 638), controlPoint1: .init(x: 102, y: 820), controlPoint2: .init(x: 100, y: 753))
    p.line(to: .init(x: 100, y: 386))
    p.curve(to: .init(x: 153, y: 153), controlPoint1: .init(x: 100, y: 271), controlPoint2: .init(x: 102, y: 204))
    p.curve(to: .init(x: 386, y: 100), controlPoint1: .init(x: 204, y: 102), controlPoint2: .init(x: 271, y: 100))
    p.close()
    return p
}

func leaf(_ right: Bool) -> NSBezierPath {
    func pt(_ x: CGFloat,_ y: CGFloat) -> CGPoint { .init(x: right ? 1024 - x : x, y: y) }
    let p = NSBezierPath()
    p.move(to: pt(261, 264))
    p.curve(to: pt(280, 245), controlPoint1: pt(261, 251), controlPoint2: pt(267, 245))
    p.curve(to: pt(464, 427), controlPoint1: pt(397, 244), controlPoint2: pt(468, 311))
    p.curve(to: pt(444, 447), controlPoint1: pt(464, 440), controlPoint2: pt(457, 447))
    p.curve(to: pt(261, 264), controlPoint1: pt(329, 450), controlPoint2: pt(260, 383))
    p.close()
    return p
}

func glyph(width: CGFloat) {
    let green = color(0x216455)
    let p = NSBezierPath()
    p.move(to: .init(x: 512, y: 594))
    p.line(to: .init(x: 512, y: 576))
    p.curve(to: .init(x: 396, y: 379), controlPoint1: .init(x: 512, y: 492), controlPoint2: .init(x: 478, y: 461))
    p.move(to: .init(x: 512, y: 576))
    p.curve(to: .init(x: 628, y: 379), controlPoint1: .init(x: 512, y: 492), controlPoint2: .init(x: 546, y: 461))
    green.setStroke()
    p.lineCapStyle = .round
    p.lineWidth = width
    p.stroke()
    green.setFill()
    leaf(false).fill()
    let circle = NSBezierPath(ovalIn: NSRect(x: 435, y: 598, width: 154, height: 154))
    circle.lineWidth = width - 5
    circle.stroke()
    let peach = NSGradient(starting: color(0xF6AC62), ending: color(0xEB8748))!
    peach.draw(in: leaf(true), angle: 112)
}

func render(_ px: Int, to file: String) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.translateBy(x: 0, y: CGFloat(px))
    let factor = CGFloat(px)/1024
    cg.scaleBy(x: factor, y: -factor)
    cg.setShouldAntialias(true)
    let bg = plate()
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -14*factor), blur: factor*30, color: color(0x122E26, 0.23).cgColor)
    color(0xDAE4DA).setFill()
    bg.fill()
    cg.restoreGState()
    NSGradient(starting: color(0xFFFEF6), ending: color(0xD8EDE3))!.draw(in: bg, angle: 74)
    cg.saveGState()
    bg.addClip()
    bg.lineWidth = 12
    color(0xFFFFFF, 0.62).setStroke()
    bg.stroke()
    cg.restoreGState()
    glyph(width: px <= 32 ? 76 : 66)
    ctx.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: URL(fileURLWithPath: file))
}

for pt in [16, 32, 128, 256, 512] {
    try render(pt, to: "Branch.iconset/icon_\(pt)x\(pt).png")
    try render(pt * 2, to: "Branch.iconset/icon_\(pt)x\(pt)@2x.png")
}

// Bundle square PNG representations as Apple Icon Image format chunks.
func chunk(_ type: String, _ data: Data) -> Data {
    var result = Data(type.utf8)
    var size = UInt32(data.count + 8).bigEndian
    withUnsafeBytes(of: &size) { result.append(contentsOf: $0) }
    result.append(data)
    return result
}
var packed = Data()
for (id,pt,scale) in [("icp4",16,1),("ic11",16,2),("icp5",32,1),("ic12",32,2),("ic07",128,1),("ic13",128,2),("ic08",256,1),("ic14",256,2),("ic09",512,1),("ic10",512,2)] {
    let suffix = scale == 2 ? "@2x" : ""
    let url = URL(fileURLWithPath:"Branch.iconset/icon_\(pt)x\(pt)\(suffix).png")
    packed.append(chunk(id, try Data(contentsOf: url)))
}
let iconData = chunk("icns", packed)
try iconData.write(to: URL(fileURLWithPath:"Branch.icns"))
let source = CGImageSourceCreateWithData(iconData as CFData, nil)!
precondition(CGImageSourceGetCount(source) == 10)
for i in 0..<10 {
    let image = CGImageSourceCreateImageAtIndex(source, i, nil)!
    print("Checked \(image.width) by \(image.height)")
}
