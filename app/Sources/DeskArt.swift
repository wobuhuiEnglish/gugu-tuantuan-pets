import AppKit
import Carbon
import ImageIO

// All sprite crops keep their pixel origins on the original December canvas.
final class DeskArt {
    static let shared = DeskArt()
    private let directory: URL?
    private static let boardOrigin = CGPoint(x: 392, y: 716)
    private lazy var layers: [String: Layer] = {
        guard let directory else { return [:] }
        var sprites: [String: Layer] = [:]
        for actor in KeyboardMirror.Typist.allCases {
            for (poses, origin) in [(["body"], CGPoint(x: 72, y: 0)),
                                    (["left", "press", "upper"], CGPoint(x: 320, y: 432)),
                                    (["right", "reach", "tap"], CGPoint(x: 656, y: 464))] {
                for pose in poses {
                    let name = "\(actor.rawValue)-\(pose)"
                    if let cutout = Cutout(directory.appendingPathComponent(name + ".png")) {
                        sprites[name] = Layer(cutout, origin)
                    }
                }
            }
        }
        return sprites
    }()
    private lazy var board = directory.flatMap { Cutout($0.appendingPathComponent("keyboard.png")) }
    private lazy var caps = board.map { segmentCaps($0) } ?? []
    private var themes: [KeyboardMirror.Theme: Layer] = [:]
    private var highlights: [KeyboardMirror.Theme: [[Layer]]] = [:]
    var isComplete: Bool { layers.count == 14 && caps.map(\.count) == KeyboardMirror.caps.map(\.count) }

    init(directory: URL? = Bundle.main.resourceURL?.appendingPathComponent("typing-desk")) {
        self.directory = directory
    }

    final class Cutout {
        static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        static let format = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let image: CGImage
        let pixels: Data

        convenience init?(_ url: URL) {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil),
                  let ctx = CGContext(data: nil, width: cg.width, height: cg.height,
                                      bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                      space: Self.colorSpace, bitmapInfo: Self.format),
                  let data = ctx.data else { return nil }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            self.init(Data(bytes: data, count: cg.width * cg.height * 4), width: cg.width, height: cg.height)
        }

        init(_ rgba: Data, width: Int, height: Int) {
            pixels = rgba
            image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: width * 4, space: Self.colorSpace,
                            bitmapInfo: CGBitmapInfo(rawValue: Self.format),
                            provider: CGDataProvider(data: rgba as CFData)!, decode: nil,
                            shouldInterpolate: true, intent: .defaultIntent)!
        }
    }

    struct Layer: Hashable {
        let cutout: Cutout
        let rect: CGRect
        init(_ cutout: Cutout, _ origin: CGPoint) {
            self.cutout = cutout
            rect = CGRect(origin: origin, size: CGSize(width: cutout.image.width, height: cutout.image.height))
        }

        static func == (a: Self, b: Self) -> Bool { a.cutout === b.cutout && a.rect == b.rect }
        func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(cutout)) }

        func contains(_ p: CGPoint) -> Bool {
            guard rect.contains(p) else { return false }
            let index = Int(p.y - rect.minY) * cutout.image.width + Int(p.x - rect.minX)
            return cutout.pixels[index * 4 + 3] > 12
        }

        func draw(_ ctx: CGContext) {
            ctx.saveGState()
            ctx.translateBy(x: rect.minX, y: rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(cutout.image, in: CGRect(origin: .zero, size: rect.size))
            ctx.restoreGState()
        }
    }

    func body(_ actor: KeyboardMirror.Typist) -> Layer? { layers[actor.rawValue + "-body"] }

    func paw(_ actor: KeyboardMirror.Typist, side: KeyboardMirror.Side, key: KeyboardMirror.Key?,
             active: [KeyboardMirror.Key]) -> Layer? {
        let pose: String
        if key == nil {
            pose = side == .left ? "left" : "right"
        } else if side == .left {
            // Use the shorter reach for the back row so W stays visible below the paw.
            pose = active.contains { $0.row == 0 && $0.side == .left } ? "upper" : "press"
        } else {
            // The long reach crosses U/I/O and J/K. Keep those caps clear even in chords.
            let near = active.contains { $0.side == .right && $0.row < 2 && $0.column < 9 }
            pose = near ? "tap" : "reach"
        }
        return layers[actor.rawValue + "-" + pose]
    }

    // Derive the exact perspective silhouette from each enclosed area in the
    // unlettered keyboard once. A new drawing with open outlines fails validation.
    private struct Cap {
        let origin: CGPoint
        let width, height: Int
        let samples: [(offset: Int, tone: UInt8)]
    }
    private func segmentCaps(_ board: Cutout) -> [[Cap]] {
        let w = board.image.width, h = board.image.height
        var visited = [Bool](repeating: false, count: w * h)
        var rows: [[Cap]] = []
        for row in KeyboardMirror.caps {
            var caps: [Cap] = []
            for point in row {
                let x = Int(point.x - Self.boardOrigin.x), y = Int(point.y - Self.boardOrigin.y)
                guard (0..<w).contains(x), (0..<h).contains(y) else { return [] }
                let seed = y * w + x
                guard !visited[seed], board.pixels[seed * 4] > 120 else { return [] }
                var queue = [seed], cursor = 0
                visited[seed] = true
                var left = x, top = y, right = x, bottom = y
                while cursor < queue.count {
                    let i = queue[cursor]
                    cursor += 1
                    let px = i % w, py = i / w
                    guard px > 0, px + 1 < w, py > 0, py + 1 < h else { return [] }
                    left = min(left, px); right = max(right, px)
                    top = min(top, py); bottom = max(bottom, py)
                    for j in [i - w, i + w, i - 1, i + 1] where !visited[j] && board.pixels[j * 4] > 120 {
                        visited[j] = true
                        queue.append(j)
                    }
                }
                guard (2000...25000).contains(queue.count) else { return [] }
                let width = right - left + 1
                let samples = queue.map { (($0 / w - top) * width + $0 % w - left, board.pixels[4 * $0]) }
                caps.append(Cap(origin: CGPoint(x: Self.boardOrigin.x + CGFloat(left), y: Self.boardOrigin.y + CGFloat(top)),
                                width: width, height: bottom - top + 1, samples: samples))
            }
            rows.append(caps)
        }
        return rows
    }

    func keyboard(_ theme: KeyboardMirror.Theme) -> Layer? {
        guard let board else { return nil }
        if let cached = themes[theme] { return cached }
        var sheet = board
        if theme != .ivory {
            var data = board.pixels
            data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
                for i in stride(from: 0, to: bytes.count, by: 4) where bytes[i + 3] > 0 {
                    let tone = Int(bytes[i])
                    if theme == .pink {
                        bytes[i] = UInt8(clamping: min(Int(bytes[i+3]), tone * 106 / 100))
                        bytes[i+1] = UInt8(tone * 81 / 100)
                        bytes[i+2] = UInt8(tone * 85 / 100)
                    } else {
                        let shade = max(0, tone - 157) / 2 + tone / 7
                        bytes[i] = UInt8(shade)
                        bytes[i+1] = UInt8(shade + tone / 46)
                        bytes[i+2] = UInt8(shade + tone / 17)
                    }
                }
            }
            sheet = Cutout(data, width: board.image.width, height: board.image.height)
        }
        let layer = Layer(sheet, Self.boardOrigin)
        themes[theme] = layer
        return layer
    }

    func highlight(_ key: KeyboardMirror.Key, theme: KeyboardMirror.Theme) -> Layer? {
        guard !caps.isEmpty else { return nil }
        if highlights[theme] == nil {
            highlights[theme] = caps.map { row in row.map { cap in
                var data = Data(count: cap.width * cap.height * 4)
                data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
                    for (offset, tone) in cap.samples {
                        let i = offset * 4
                        let t = max(0, Int(tone) - 190)
                        let rgb: (Int, Int, Int)
                        switch theme {
                        case .ivory: rgb = (255, 166 + t, 32 + 2 * t)
                        case .pink: rgb = (255, 206 + t, 75 + 2 * t)
                        case .graphite: rgb = (70 + 2 * t, 185 + t, 255)
                        }
                        bytes[i] = UInt8(clamping: rgb.0)
                        bytes[i+1] = UInt8(clamping: rgb.1)
                        bytes[i+2] = UInt8(clamping: rgb.2)
                        bytes[i+3] = 255
                    }
                }
                return Layer(Cutout(data, width: cap.width, height: cap.height), cap.origin)
            } }
        }
        return highlights[theme]?[key.row][key.column]
    }
}

struct DeskScene: Equatable {
    struct Bubble: Equatable {
        let key: CGKeyCode
        let title: String
        let rect: CGRect
        let opacity: CGFloat
        var tail: CGPath {
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: rect.midX - 13, y: rect.maxY - 2),
                                    CGPoint(x: rect.midX, y: rect.maxY + 12),
                                    CGPoint(x: rect.midX + 13, y: rect.maxY - 2)])
            path.closeSubpath()
            return path
        }
    }

    static let width: CGFloat = 1536
    static let height: CGFloat = 1024

    static func unit(in bounds: CGRect) -> CGFloat {
        min(bounds.width / width, bounds.height / height)
    }

    let theme: KeyboardMirror.Theme
    let mouse: CGPoint
    let keyboard: DeskArt.Layer?
    var lights: [DeskArt.Layer: CGFloat] = [:]
    var body: DeskArt.Layer?
    var paws: [DeskArt.Layer] = []
    var depths: [CGKeyCode: CGFloat] = [:]
    var bubbles: [Bubble] = []

    mutating func addBubble(_ key: KeyboardMirror.Key, opacity: CGFloat, previous: CGRect?) {
        guard !bubbles.contains(where: { $0.key == key.code }) else { return }
        let w = max(104, 42 + CGFloat(key.title.count) * 39)
        let center = key.center.x
        let reserved = bubbles.map { $0.rect.insetBy(dx: -12, dy: -19) }
        if let previous, !reserved.contains(where: { $0.intersects(previous) }) {
            bubbles.append(Bubble(key: key.code, title: key.title, rect: previous, opacity: opacity))
            return
        }
        // Keep the tail in the active column, above every cap and below both chins.
        for y: CGFloat in [624, 520] {
            let box = CGRect(x: center - w / 2, y: y, width: w, height: 82)
            if !reserved.contains(where: { $0.intersects(box) }) {
                bubbles.append(Bubble(key: key.code, title: key.title, rect: box, opacity: opacity))
                return
            }
        }
    }
}

private func rgb(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

private struct DeskPalette {
    let mouse, mouseBase, edge, cap: CGColor
    static let pink = DeskPalette(mouse: rgb(0xffd2d6), mouseBase: rgb(0xeaa3ac), edge: rgb(0x944e56), cap: rgb(0xfffaf3))
    static let ivory = DeskPalette(mouse: rgb(0xf3e9df), mouseBase: rgb(0xcbb9ac), edge: rgb(0x5e524c), cap: rgb(0xfffbef))
    static let graphite = DeskPalette(mouse: rgb(0x505461), mouseBase: rgb(0x31333e), edge: rgb(0x292b32), cap: rgb(0xa5acba))
}

extension DeskScene {
    private var palette: DeskPalette {
        switch theme {
        case .pink: return .pink
        case .ivory: return .ivory
        case .graphite: return .graphite
        }
    }

    private static let ink = rgb(0x201b1c)
    private var mouseTransform: CGAffineTransform {
        CGAffineTransform(a: 1, b: 0, c: -0.24, d: 1, tx: mouse.x, ty: mouse.y)
    }

    private static func round(_ box: CGRect, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private static let mouseShape = round(CGRect(x: -58, y: -69, width: 116, height: 138), 52)

    private static let mouseRim = mouseShape.copy(strokingWithWidth: 5.5, lineCap: .round, lineJoin: .round, miterLimit: 1)

    func contains(_ p: CGPoint) -> Bool {
        if body?.contains(p) == true || paws.contains(where: { $0.contains(p) }) { return true }
        let local = p.applying(mouseTransform.inverted())
        return keyboard?.contains(p) == true || Self.mouseShape.contains(local) || Self.mouseRim.contains(local)
    }

    func draw(in ctx: CGContext, bounds: CGRect) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let unit = Self.unit(in: bounds)
        ctx.translateBy(x: bounds.midX - Self.width / 2 * unit, y: bounds.midY + Self.height / 2 * unit)
        ctx.scaleBy(x: unit, y: -unit)
        ctx.interpolationQuality = .high
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        keyboard?.draw(ctx)
        for (light, depth) in lights {
            ctx.saveGState()
            ctx.setAlpha(depth)
            light.draw(ctx)
            ctx.restoreGState()
        }
        drawMouse(ctx, palette)
        body?.draw(ctx)
        for paw in paws { paw.draw(ctx) }
        for bubble in bubbles { drawBubble(bubble, ctx) }
    }

    private func drawMouse(_ ctx: CGContext, _ colors: DeskPalette) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.concatenate(mouseTransform)
        ctx.paint(Self.mouseShape, colors.mouseBase)
        let shell = Self.round(CGRect(x: -58, y: -69, width: 116, height: 117), 51)
        ctx.paint(shell, colors.mouse)
        ctx.outline(shell, colors.edge, 2.5)
        ctx.outline(Self.mouseShape, Self.ink, 5.5)
        ctx.setStrokeColor(Self.ink)
        ctx.setLineWidth(3)
        ctx.move(to: CGPoint(x: 0, y: -49))
        ctx.addLine(to: CGPoint(x: 0, y: 47))
        ctx.strokePath()
        let wheel = Self.round(CGRect(x: -10, y: -25, width: 20, height: 34), 9)
        ctx.paint(wheel, colors.cap)
        ctx.outline(wheel, Self.ink, 3.5)
    }

    private func drawBubble(_ bubble: Bubble, _ ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setAlpha(bubble.opacity)
        let box = bubble.rect
        let shape = Self.round(box, 23)
        ctx.paint(shape, rgb(0x332725))
        ctx.paint(bubble.tail, rgb(0x332725))
        let label = NSAttributedString(string: bubble.title, attributes: [
            .font: NSFont.systemFont(ofSize: bubble.title.count > 2 ? 54 : 61, weight: .semibold),
            .foregroundColor: NSColor.white
        ])
        let line = CTLineCreateWithAttributedString(label)
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        ctx.translateBy(x: box.midX, y: box.midY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: -ink.midX, y: -ink.midY)
        CTLineDraw(line, ctx)
    }
}

private extension CGContext {
    func paint(_ path: CGPath, _ color: CGColor) {
        setFillColor(color)
        addPath(path)
        fillPath()
    }

    func outline(_ path: CGPath, _ color: CGColor, _ width: CGFloat) {
        setStrokeColor(color)
        setLineWidth(width)
        addPath(path)
        strokePath()
    }
}
