import AppKit
import ImageIO

// One vector master for Finder, the Dock and the seven preference swatches.
// A 1024-unit canvas leaves a 100-unit margin for the macOS icon shadow.
private enum PaneIcon {
    struct Palette {
        let sky, middle, base, shade, accent: UInt32
        init(_ sky: UInt32, _ middle: UInt32, _ base: UInt32, _ shade: UInt32, _ accent: UInt32) {
            self.sky = sky
            self.middle = middle
            self.base = base
            self.shade = shade
            self.accent = accent
        }
    }
    static let styles = [
        Palette(0x53BEFD, 0x4268F5, 0x4720B7, 0x212089, 0xFF9652),
        Palette(0x525A84, 0x22263D, 0x090D22, 0x10142A, 0xFF9769),
        Palette(0xF9FDFF, 0xE6EEFA, 0xBBC8E0, 0x475996, 0xFFAD6B),
        Palette(0x44DDC1, 0x009F9F, 0x055673, 0x004F66, 0xFFD47D),
        Palette(0xFFBD81, 0xFF6C5E, 0xB92663, 0x822A51, 0xFFE37A),
        Palette(0xF29DFA, 0xA262F6, 0x4A279D, 0x4D2889, 0xFFA15F),
        Palette(0x9CA9B6, 0x505D6C, 0x242932, 0x22252B, 0xADBCCD)
    ]

    static func color(_ rgb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
    static func squircle() -> CGPath {
        let shape = CGMutablePath()
        shape.move(to: CGPoint(x: 512, y: 924))
        var transform = CGAffineTransform.identity
        let spin = CGAffineTransform(translationX: 512, y: 512).rotated(by: -.pi/2).translatedBy(x: -512, y: -512)
        for _ in 0..<4 {
            shape.addLine(to: CGPoint(x: 630, y: 924), transform: transform)
            shape.addCurve(to: CGPoint(x: 870, y: 870), control1: CGPoint(x: 770, y: 924),
                           control2: CGPoint(x: 820, y: 920), transform: transform)
            shape.addCurve(to: CGPoint(x: 924, y: 630), control1: CGPoint(x: 920, y: 820),
                           control2: CGPoint(x: 924, y: 770), transform: transform)
            shape.addLine(to: CGPoint(x: 924, y: 512), transform: transform)
            transform = transform.concatenating(spin)
        }
        shape.closeSubpath()
        return shape
    }

    static func polygon(_ corners: [(CGFloat, CGFloat)], radius: CGFloat) -> CGPath {
        let points = corners.map { CGPoint(x: $0.0, y: $0.1) }
        let path = CGMutablePath()
        let a = points[0], b = points[points.count-1]
        path.move(to: CGPoint(x: (a.x + b.x)/2, y: (a.y + b.y)/2))
        for i in points.indices {
            path.addArc(tangent1End: points[i], tangent2End: points[(i+1) % points.count], radius: radius)
        }
        path.closeSubpath()
        return path
    }

    static func draw(_ index: Int, on c: CGContext, in rect: CGRect) {
        let p = styles[styles.indices.contains(index) ? index : 0]
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: rect.minX, y: rect.minY)
        c.scaleBy(x: rect.width/1024, y: rect.height/1024)
        c.setShouldAntialias(true)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let white = color(0xFFFFFF)
        let small = rect.width <= 32
        func fill(_ path: CGPath, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
            c.saveGState()
            c.addPath(path)
            c.clip()
            let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
            c.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            c.restoreGState()
        }
        func shadow(_ path: CGPath, drop: CGFloat, blur: CGFloat, color: CGColor) {
            c.saveGState()
            let pixelScale = hypot(c.ctm.a,c.ctm.c)
            c.setShadow(offset: CGSize(width: 0, height: -drop * pixelScale), blur: blur * pixelScale, color: color)
            c.addPath(path)
            c.setFillColor(color)
            c.fillPath()
            c.restoreGState()
        }
        func edge(_ path: CGPath, _ color: CGColor, _ width: CGFloat) {
            c.addPath(path)
            c.setLineWidth(width)
            c.setStrokeColor(color)
            c.strokePath()
        }
        let body = squircle()
        shadow(body, drop: 12, blur: 21, color: color(0x000000,0.27))
        fill(body, [color(p.sky), color(p.middle), color(p.base)],
             from: CGPoint(x: 288,y: 975), to: CGPoint(x: 740,y: 88))
        c.saveGState()
        c.addPath(body)
        c.clip()
        let highlight = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF,0.28), color(0xFFFFFF,0)] as CFArray, locations:nil)!
        c.drawRadialGradient(highlight, startCenter: CGPoint(x: 247,y: 926), startRadius: 0,
                             endCenter: CGPoint(x: 247,y: 926), endRadius: 570, options: [])
        edge(body, color(0xFFFFFF,0.35), 5)
        c.restoreGState()

        // The gutter opens up at tiny scales to keep all three panes distinct.
        let gap: CGFloat = small ? 24 : 11
        let left = polygon([(220,697), (512-gap,788), (512-gap,236), (220,327)], radius: 38)
        let upper = polygon([(512+gap,788), (804,697), (804,526), (512+gap,526)], radius: 33)
        let lower = polygon([(512+gap,small ? 478 : 500), (804,small ? 478 : 500),
                             (804,327), (512+gap,236)], radius: 33)
        for pane in [left, upper, lower] {
            shadow(pane, drop: 21, blur: 30, color: color(p.shade,0.37))
            shadow(pane, drop: 5, blur: 8, color: color(p.shade,0.31))
        }
        let crystal = index == 6 ? color(0xC2C9D0) : color(0xC6DDFF)
        fill(left, index == 2 ? [color(0x3A85FC), color(0x5540D6)] : [white, color(0xF5FBFF), crystal],
             from: CGPoint(x: 445,y: 751), to: CGPoint(x: 268,y: 298))
        fill(upper, index == 2 ? [color(p.shade), color(0x4187FD)] : [color(p.shade,0.08), color(0xE0EFFF), white],
             from: CGPoint(x: 435,y: 650), to: CGPoint(x: 806,y: 692))
        fill(lower, [color(p.accent), color(index == 6 ? 0xCDDBED : 0xFFCD91), color(index == 6 ? 0xFFFFFF : 0xFFF0D6)],
             from: CGPoint(x: 527,y: 267), to: CGPoint(x: 764,y: 536))
        for path in [left, upper, lower] { edge(path, color(0xFFFFFF,0.63), 2.7) }
    }
}

private let foldIcons: [NSImage] = PaneIcon.styles.indices.map { index in
    NSImage(size: CGSize(width:512,height:512), flipped: false) { rect in
        guard let c = NSGraphicsContext.current?.cgContext else { return false }
        PaneIcon.draw(index, on: c, in: rect)
        return true
    }
}

func appIcon(_ index: Int) -> NSImage {
    foldIcons[min(max(0, index), foldIcons.count - 1)]
}

#if ICON_GENERATOR
@main
private struct IconGenerator {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw CocoaError(.fileWriteInvalidFileName) }
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for density in [1,2] {
                let pixels = points * density
                let suffix = density == 1 ? "" : "@2x"
                let file = directory.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
                guard let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                        bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
                PaneIcon.draw(0, on: c, in: CGRect(x:0, y:0, width:pixels, height:pixels))
                guard let image = c.makeImage(),
                      let target = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)
                else { throw CocoaError(.fileWriteUnknown) }
                CGImageDestinationAddImage(target,image,nil)
                guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
            }
        }
    }
}
#endif
