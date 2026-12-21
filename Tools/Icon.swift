import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for size in [16,32,128,256,512] {
    for scale in 1...2 {
        let pixels = size * scale
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let g = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let factor = CGFloat(pixels) / 1024
        g.translateBy(x: 0, y: CGFloat(pixels))
        g.scaleBy(x: factor, y: -factor)
        func tile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ colors: [CGColor], shadow: Bool = false) {
            let path = CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
            g.saveGState()
            if shadow { g.setShadow(offset: CGSize(width: 0, height: -16 * factor), blur: 32 * factor, color: color(0x0b1a56, 0.3)) }
            g.addPath(path); g.setFillColor(colors[0]); g.fillPath(); g.restoreGState()
            if colors.count > 1 {
                g.saveGState(); g.addPath(path); g.clip()
                let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
                g.drawLinearGradient(gradient, start: CGPoint(x: x + w * 0.2, y: y),
                                     end: CGPoint(x: x + w * 0.8, y: y + h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                g.restoreGState()
            }
        }
        tile(94, 94, 836, 836, 196, [color(0x55caff), color(0x3074fc), color(0x4042d7)], shadow: true)
        g.saveGState(); g.translateBy(x: 512, y: 518); g.rotate(by: -0.17)
        tile(-236, -259, 437, 533, 67, [color(0xbffaff), color(0x62bdff)], shadow: true)
        g.restoreGState()
        g.saveGState(); g.translateBy(x: 535, y: 534); g.rotate(by: 0.087)
        tile(-213, -260, 440, 530, 64, [color(0xffffff),color(0xe7f1ff)], shadow: true)
        tile(-82, -299, 185, 86, 35, [color(0x748bfb),color(0x355ee5)], shadow: true)
        tile(-147, -107, 185, 35, 17.5, [color(0x377df6)])
        tile(-147, -23, 309, 30, 15, [color(0x97b9f7)])
        tile(-147, 55, 309, 30, 15, [color(0x97b9f7)])
        tile(-147, 133, 223, 30, 15, [color(0x97b9f7)])
        g.restoreGState()
        let rep = NSBitmapImageRep(cgImage: g.makeImage()!)
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
