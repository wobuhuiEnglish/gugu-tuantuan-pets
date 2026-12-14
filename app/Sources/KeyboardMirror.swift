import AppKit
import Carbon
import ImageIO

final class KeyboardMirror {
    static let setting = "keyboardMirror"
    static let actorSetting = "keyboardMirror.typist"
    private static let contextMenuKey = 0x6E

    enum Typist: String {
        case gugu, tuantuan
        var title: String { self == .gugu ? "谷谷" : "团团" }
        var seat: CGFloat { self == .gugu ? 0.27 : 0.73 }
    }

    enum Side: CaseIterable { case left, right }

    struct Key {
        let code: CGKeyCode
        let title: String
        let center: CGPoint
        let width: CGFloat
        var side: Side { center.x < 625 ? .left : .right }

        init(_ code: Int, _ title: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
            self.code = CGKeyCode(code)
            self.title = title
            center = CGPoint(x: x, y: y)
            self.width = width
        }
    }

    // Centers on pink-keyboard.png, measured from the image's top-left.
    private static func row(_ y: CGFloat, _ keys: [(Int, String, CGFloat, CGFloat)]) -> [Key] {
        keys.map { Key($0.0, $0.1, $0.2, y, $0.3) }
    }

    static let keys =
        row(598, [
            (kVK_Escape,"Esc",151,53),(kVK_F1,"F1",298,53),(kVK_F2,"F2",368,53),
            (kVK_F3,"F3",437,53),(kVK_F4,"F4",509,53),(kVK_F5,"F5",614,53),
            (kVK_F6,"F6",685,53),(kVK_F7,"F7",755,53),(kVK_F8,"F8",826,53),
            (kVK_F9,"F9",938,53),(kVK_F10,"F10",1008,53),(kVK_F11,"F11",1078,53),
            (kVK_F12,"F12",1151,53),(kVK_F13,"Prt",1240,53),(kVK_F14,"Scr",1313,53),(kVK_F15,"Pause",1384,53)
        ]) + row(668, [
            (kVK_ANSI_Grave,"`",139,57),(kVK_ANSI_1,"1",213,57),(kVK_ANSI_2,"2",284,57),
            (kVK_ANSI_3,"3",357,57),(kVK_ANSI_4,"4",430,57),(kVK_ANSI_5,"5",502,57),
            (kVK_ANSI_6,"6",574,57),(kVK_ANSI_7,"7",647,57),(kVK_ANSI_8,"8",721,57),
            (kVK_ANSI_9,"9",794,57),(kVK_ANSI_0,"0",866,57),(kVK_ANSI_Minus,"-",939,57),
            (kVK_ANSI_Equal,"=",1014,57),(kVK_Delete,"⌫",1122,113),
            (kVK_Help,"Ins",1248,57),(kVK_Home,"Home",1323,57),(kVK_PageUp,"PgUp",1398,57)
        ]) + row(728, [
            (kVK_Tab,"⇥",144,88),(kVK_ANSI_Q,"Q",241,56),(kVK_ANSI_W,"W",318,56),
            (kVK_ANSI_E,"E",391,56),(kVK_ANSI_R,"R",465,56),(kVK_ANSI_T,"T",538,56),
            (kVK_ANSI_Y,"Y",612,56),(kVK_ANSI_U,"U",685,56),(kVK_ANSI_I,"I",759,56),
            (kVK_ANSI_O,"O",833,56),(kVK_ANSI_P,"P",907,56),
            (kVK_ANSI_LeftBracket,"[",981,56),(kVK_ANSI_RightBracket,"]",1055,56),
            (kVK_ANSI_Backslash,"\\",1146,91),(kVK_ForwardDelete,"Del",1253,56),
            (kVK_End,"End",1334,56),(kVK_PageDown,"PgDn",1406,56)
        ]) + row(789, [
            (kVK_CapsLock,"Caps",147,118),(kVK_ANSI_A,"A",258,60),(kVK_ANSI_S,"S",335,60),
            (kVK_ANSI_D,"D",409,60),(kVK_ANSI_F,"F",483,60),(kVK_ANSI_G,"G",558,60),
            (kVK_ANSI_H,"H",632,60),(kVK_ANSI_J,"J",707,60),(kVK_ANSI_K,"K",782,60),
            (kVK_ANSI_L,"L",856,60),(kVK_ANSI_Semicolon,";",930,60),(kVK_ANSI_Quote,"'",1006,60),
            (kVK_Return,"↵",1127,145)
        ]) + row(850, [
            (kVK_Shift,"⇧",157,157),(kVK_ANSI_Z,"Z",290,60),(kVK_ANSI_X,"X",365,60),
            (kVK_ANSI_C,"C",441,60),(kVK_ANSI_V,"V",518,60),(kVK_ANSI_B,"B",593,60),
            (kVK_ANSI_N,"N",669,60),(kVK_ANSI_M,"M",746,60),(kVK_ANSI_Comma,",",820,60),
            (kVK_ANSI_Period,".",896,60),(kVK_ANSI_Slash,"/",975,60),
            (kVK_RightShift,"⇧",1118,172),(kVK_UpArrow,"↑",1353,63)
        ]) + row(913, [
            (kVK_Control,"⌃",99,74),(kVK_Command,"⌘",205,76),(kVK_Option,"⌥",305,74),
            (kVK_Space,"",592,446),(kVK_RightOption,"⌥",881,68),(kVK_Function,"Fn",978,68),
            (contextMenuKey,"Menu",1079,68),(kVK_RightControl,"⌃",1180,76),
            (kVK_LeftArrow,"←",1288,64),(kVK_DownArrow,"↓",1365,64),(kVK_RightArrow,"→",1448,64)
        ])
    private static let byCode = Dictionary(uniqueKeysWithValues: keys.map { ($0.code, $0) })
    private static let modifierBits: [CGKeyCode: UInt64] = [
        CGKeyCode(kVK_Control): 0x0001, CGKeyCode(kVK_Shift): 0x0002,
        CGKeyCode(kVK_RightShift): 0x0004, CGKeyCode(kVK_Command): 0x0008,
        CGKeyCode(kVK_RightCommand): 0x0010, CGKeyCode(kVK_Option): 0x0020,
        CGKeyCode(kVK_RightOption): 0x0040, CGKeyCode(kVK_RightControl): 0x2000
    ]

    private struct Strike { let order: UInt64; var release: Double? }
    private struct PawMotion {
        var position: CGPoint
        var time: Double
    }

    private lazy var board = Self.load("pink-keyboard")
    private lazy var gugu = Self.load("gugu-body")
    private lazy var tuantuan = Self.load("tuantuan-body")
    private lazy var pawArt = Self.load("typing-paw")
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var strikes: [CGKeyCode: Strike] = [:]
    private var order: UInt64 = 0
    private var paws: [Side: PawMotion] = [:]
    private var mousePoint = CGPoint.zero
    private var mouseTime = -Double.infinity
    private var mouseOffset = CGPoint.zero
    private var mouseFrameTime = -Double.infinity
    private var bodyShift: CGFloat = 0
    var canDisplay: (() -> Bool)?
    var didChange: (() -> Void)?
    var isListening: Bool { tap != nil }
    var hasHeldKeys: Bool { strikes.values.contains { $0.release == nil } }

    private static func load(_ name: String) -> CGImage? {
        guard let path = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "keyboard-mirror"),
              let source = CGImageSourceCreateWithURL(path as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1000,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

    func start() {
        guard tap == nil, CGPreflightListenEventAccess(), board != nil,
              gugu != nil, tuantuan != nil, pawArt != nil else { return }
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .listenOnly, eventsOfInterest: mask,
                                           callback: { _, type, event, pointer in
            if let pointer {
                Unmanaged<KeyboardMirror>.fromOpaque(pointer).takeUnretainedValue().receive(type, event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
        let loopSource = CFMachPortCreateRunLoopSource(nil, port, 0) else { return }
        tap = port
        source = loopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), loopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        clear()
    }

    func clear() {
        strikes.removeAll(keepingCapacity: true)
        clearMotion()
    }

    func clearMotion() {
        paws.removeAll()
        bodyShift = 0
    }

    private static func displayCode(_ code: CGKeyCode) -> CGKeyCode {
        code == kVK_RightCommand ? CGKeyCode(contextMenuKey) : code
    }

    func receive(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            clear()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard canDisplay?() == true, !IsSecureEventInputEnabled() else { clear(); return }
        let real = ProcessInfo.processInfo.systemUptime
        let raw = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let code = Self.displayCode(raw)
        switch type {
        case .keyDown, .keyUp: update(code, down: type == .keyDown, at: real)
        case .flagsChanged:
            if raw == kVK_CapsLock {
                update(code, down: true, at: real)
                update(code, down: false, at: real)
            } else if raw == kVK_Function {
                update(code, down: event.flags.contains(.maskSecondaryFn), at: real)
            } else if let bit = Self.modifierBits[raw] {
                update(code, down: event.flags.rawValue & bit != 0, at: real)
            }
        default: break
        }
    }

    func update(_ code: CGKeyCode, down: Bool, at time: Double) {
        guard Self.byCode[code] != nil else { return }
        if down {
            if let strike = strikes[code], strike.release == nil { return }
            order &+= 1
            strikes[code] = Strike(order: order, release: nil)
        } else {
            guard strikes[code] != nil, strikes[code]?.release == nil else { return }
            strikes[code]?.release = time
        }
        didChange?()
    }

    func keyDepth(_ code: CGKeyCode, at time: Double) -> CGFloat {
        guard let strike = strikes[code] else { return 0 }
        guard let release = strike.release else { return 1 }
        return eased(max(0, min(1, 1 - (time - release) / 0.12)))
    }

    func target(for side: Side, at time: Double) -> Key? {
        let eligible = strikes.filter { Self.byCode[$0.key]?.side == side }
        let held = eligible.filter { $0.value.release == nil }.max { $0.value.order < $1.value.order }
        if let held { return Self.byCode[held.key] }
        let recent = eligible.max { ($0.value.release ?? 0) < ($1.value.release ?? 0) }
        if let recent, let release = recent.value.release, time - release < 0.65 { return Self.byCode[recent.key] }
        return nil
    }

    private func eased(_ value: CGFloat) -> CGFloat { value * value * (3 - 2 * value) }

    func followMouse(_ position: CGPoint, at time: Double) {
        if hypot(position.x - mousePoint.x, position.y - mousePoint.y) > 0.5 {
            mousePoint = position
            mouseTime = time
        }
    }

    func draw(in ctx: CGContext, bounds: CGRect, actor: Typist?, screen: CGRect, time: Double) {
        guard let board else { return }
        let scale = min(bounds.width / 1536, bounds.height / 1024)
        guard scale > 0 else { return }
        let rect = CGRect(x: bounds.midX - 768 * scale, y: 0, width: 1536 * scale, height: 1024 * scale)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * scale, y: rect.maxY - y * scale)
        }
        let catBody = actor == .gugu ? gugu : tuantuan
        let leftTarget = target(for: .left, at: time)
        let rightTarget = target(for: .right, at: time)
        let targets = [leftTarget, rightTarget].compactMap { $0 }
        let reach: CGFloat
        if actor == .gugu {
            reach = min(255, max(0, (targets.map(\.center.x).max() ?? 0) - 830) * 0.48)
        } else {
            reach = max(-255, min(0, (targets.map(\.center.x).min() ?? 1536) - 650) * 0.48)
        }
        let elapsed = min(0.05, max(0, time - mouseFrameTime))
        mouseFrameTime = time
        bodyShift += (reach - bodyShift) * (1 - exp(-17 * elapsed))
        if let actor, let catBody {
            let w = CGFloat(catBody.width) / CGFloat(catBody.height) * 630 * scale
            let origin = point(actor.seat * 1536 + bodyShift, 647)
            ctx.draw(catBody, in: CGRect(x: origin.x - w / 2, y: origin.y, width: w, height: 630 * scale))
        }
        ctx.draw(board, in: rect)
        for key in Self.keys {
            let depth = keyDepth(key.code, at: time)
            guard depth > 0.001 else { continue }
            let center = point(key.center.x, key.center.y - (1 - depth) * 8)
            let cap = CGRect(x: center.x - key.width * scale / 2, y: center.y - 18 * scale,
                             width: key.width * scale, height: 36 * scale)
            ctx.setFillColor(NSColor(srgbRed: 1, green: 0.73, blue: 0.85, alpha: depth).cgColor)
            ctx.addPath(CGPath(roundedRect: cap, cornerWidth: 9 * scale, cornerHeight: 9 * scale, transform: nil))
            ctx.fillPath()
            if !key.title.isEmpty {
                let label = NSAttributedString(string: key.title, attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: (key.title.count > 2 ? 21 : 27) * scale, weight: .bold),
                    .foregroundColor: NSColor(srgbRed: 0.36, green: 0.03, blue: 0.17, alpha: depth)
                ])
                let size = label.size()
                label.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
            }
        }
        guard let actor else { return }
        let mouseSide: Side = actor == .gugu ? .left : .right
        let mouseBase = actor == .gugu ? CGFloat(171) : 1328
        let mouseActive = time - mouseTime < 0.85
        let nx = (mousePoint.x - screen.minX) / max(1, screen.width)
        let ny = (mousePoint.y - screen.minY) / max(1, screen.height)
        let follow = 1 - exp(-18 * elapsed)
        mouseOffset.x += ((mouseActive ? (min(1, max(0, nx)) - 0.5) * 90 : 0) - mouseOffset.x) * follow
        mouseOffset.y += ((mouseActive ? (0.5 - min(1, max(0, ny))) * 70 : 0) - mouseOffset.y) * follow
        let mouse = CGPoint(x: mouseBase + mouseOffset.x, y: 530 + mouseOffset.y)
        drawMouse(in: ctx, center: point(mouse.x, mouse.y), scale: scale)

        for side in Side.allCases {
            let rootX: CGFloat = actor == .gugu ? (side == .left ? 463 : 518) : (side == .left ? 1018 : 1094)
            let root = CGPoint(x: rootX + bodyShift, y: 552)
            let keyTarget = side == .left ? leftTarget : rightTarget
            let usingMouse = keyTarget == nil && side == mouseSide && mouseActive
            var destination = root
            if let key = keyTarget {
                destination = CGPoint(x: key.center.x, y: key.center.y - 21)
                if let release = strikes[key.code]?.release {
                    let age = time - release
                    destination.y -= 42 * eased(min(1, age / 0.12))
                    let retreat = eased(max(0, min(1, (age - 0.50) / 0.15)))
                    destination.x += (root.x - destination.x) * retreat
                    destination.y += (root.y - destination.y) * retreat
                }
            } else if usingMouse {
                destination = mouse
            }
            let previous = paws[side] ?? PawMotion(position: root, time: time)
            let dt = min(0.05, max(0, time - previous.time))
            let amount = 1 - exp(-46 * dt)
            let tip = CGPoint(x: previous.position.x + (destination.x - previous.position.x) * amount,
                              y: previous.position.y + (destination.y - previous.position.y) * amount)
            paws[side] = PawMotion(position: tip, time: time)
            // The upper rows are reached from higher up the foreleg. Anchoring all rows at
            // the wrist would turn a function-key tap into a horizontal stripe across the board.
            let reachAmount = min(1, hypot(tip.x - root.x, tip.y - root.y) / 105)
            let upperReach = usingMouse ? 115 : min(83, max(0, (706 - tip.y) * 0.48))
            let raisedRoot = root.y - upperReach * reachAmount
            drawPaw(in: ctx, from: point(root.x, raisedRoot), to: point(tip.x, tip.y), actor: actor, scale: scale)
        }
    }

    private func drawMouse(in ctx: CGContext, center: CGPoint, scale: CGFloat) {
        let rect = CGRect(x: center.x - 35 * scale, y: center.y - 49 * scale, width: 70 * scale, height: 98 * scale)
        ctx.setFillColor(NSColor(srgbRed: 0.42, green: 0.12, blue: 0.27, alpha: 1).cgColor)
        ctx.fillEllipse(in: rect)
        ctx.setFillColor(NSColor(srgbRed: 0.77, green: 0.25, blue: 0.47, alpha: 1).cgColor)
        ctx.fillEllipse(in: rect.insetBy(dx: 4 * scale, dy: 5 * scale))
        ctx.setFillColor(NSColor(srgbRed: 0.40, green: 0.10, blue: 0.25, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - 6 * scale, y: center.y + 9 * scale, width: 12 * scale, height: 25 * scale))
    }

    private func drawPaw(in ctx: CGContext, from root: CGPoint, to tip: CGPoint, actor: Typist, scale: CGFloat) {
        let dx = tip.x - root.x, dy = tip.y - root.y
        let distance = hypot(dx, dy)
        guard distance > 27 * scale, let pawArt else { return }
        let startBend = CGPoint(x: root.x + dx * 0.08,
                                y: root.y + dy * 0.53 - min(19 * scale, distance * 0.12))
        let endBend = CGPoint(x: root.x + dx * 0.62, y: tip.y + min(18 * scale, distance * 0.15))
        let outline = NSColor(srgbRed: 0.21, green: 0.18, blue: 0.19, alpha: 1)
        let fur = actor == .gugu ? NSColor(srgbRed: 0.67, green: 0.65, blue: 0.65, alpha: 1)
                                 : NSColor(srgbRed: 0.96, green: 0.93, blue: 0.91, alpha: 1)
        func crossSection(_ t: CGFloat, _ padding: CGFloat = 0) -> (CGPoint, CGPoint) {
            let u = 1 - t
            let head = u * u * u, a = 3 * u * u * t, b = 3 * u * t * t, tail = t * t * t
            let x = head * root.x + a * startBend.x + b * endBend.x + tail * tip.x
            let y = head * root.y + a * startBend.y + b * endBend.y + tail * tip.y
            let tx = u * u * (startBend.x - root.x) + 2 * u * t * (endBend.x - startBend.x) + t * t * (tip.x - endBend.x)
            let ty = u * u * (startBend.y - root.y) + 2 * u * t * (endBend.y - startBend.y) + t * t * (tip.y - endBend.y)
            let width = (29 - 12 * t + 3 * sin(.pi * t) + padding) * scale / max(0.01, hypot(tx, ty))
            return (CGPoint(x: x - ty * width, y: y + tx * width),
                    CGPoint(x: x + ty * width, y: y - tx * width))
        }
        let sections = (0...14).map { crossSection(CGFloat($0) / 14) }
        let sleeve = CGMutablePath()
        sleeve.addLines(between: sections.map { $0.0 } + sections.reversed().map { $0.1 })
        sleeve.closeSubpath()
        ctx.saveGState()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setFillColor(fur.cgColor)
        ctx.setStrokeColor(outline.cgColor)
        ctx.addPath(sleeve)
        ctx.fillPath()
        ctx.setLineWidth(3.4 * scale)
        ctx.setLineCap(.round)
        ctx.addLines(between: sections.map { $0.0 })
        ctx.strokePath()
        ctx.addLines(between: sections.map { $0.1 })
        ctx.strokePath()
        if actor == .gugu {
            ctx.saveGState()
            ctx.addPath(sleeve)
            ctx.clip()
            ctx.setFillColor(NSColor(srgbRed: 0.46, green: 0.44, blue: 0.48, alpha: 1).cgColor)
            let bands: [CGFloat] = distance < 185 * scale ? [0.42, 0.68] : [0.31, 0.50, 0.70]
            for t in bands {
                let first = crossSection(t, 4), end = crossSection(t + 0.09, 4)
                let curve = crossSection(t + 0.065)
                ctx.move(to: first.0)
                ctx.addQuadCurve(to: first.1, control: CGPoint(x: (curve.0.x + curve.1.x) / 2,
                                                               y: (curve.0.y + curve.1.y) / 2))
                ctx.addLine(to: end.1)
                let tail = crossSection(t + 0.15)
                ctx.addQuadCurve(to: end.0, control: CGPoint(x: (tail.0.x + tail.1.x) / 2,
                                                             y: (tail.0.y + tail.1.y) / 2))
                ctx.closePath()
                ctx.fillPath()
            }
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.translateBy(x: tip.x, y: tip.y)
        let angle = atan2(dx, max(abs(dy), 75 * scale))
        ctx.rotate(by: min(0.62, max(-0.62, angle * 0.67)))
        let pawWidth = 58 * scale, pawHeight = pawWidth * CGFloat(pawArt.height) / CGFloat(pawArt.width)
        ctx.draw(pawArt, in: CGRect(x: -pawWidth / 2, y: -pawHeight * 0.48, width: pawWidth, height: pawHeight))
        ctx.restoreGState()
        let colors = [CGColor(gray: 1, alpha: 0), CGColor(gray: 1, alpha: 1)]
        if let blend = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: colors as CFArray, locations: nil) {
            ctx.setBlendMode(.destinationIn)
            let seamFraction = min(0.24, 26 * scale / distance)
            let end = CGPoint(x: root.x + dx * seamFraction, y: root.y + dy * seamFraction)
            ctx.drawLinearGradient(blend, start: root, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
}

final class KeyboardDeskView: NSView {
    var drawDesk: ((CGContext, CGRect) -> Void)?
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(bounds)
        context.interpolationQuality = .high
        drawDesk?(context, bounds)
    }
}

struct KeyboardWalkRoute {
    let from: CGPoint
    let to: CGPoint
    let began: Double
    let duration: Double

    init(from: CGPoint, to: CGPoint, at time: Double) {
        self.from = from
        self.to = to
        began = time
        duration = max(0.15, hypot(to.x - from.x, to.y - from.y) / 245)
    }

    static func departureX(outgoing: CGFloat, incoming: CGFloat, distance: CGFloat) -> CGFloat {
        outgoing + (incoming < outgoing ? distance : -distance)
    }

    func position(at time: Double) -> CGPoint {
        let u = CGFloat(max(0, min(1, (time - began) / duration)))
        return CGPoint(x: from.x + (to.x - from.x) * u, y: from.y + (to.y - from.y) * u)
    }

    func isFinished(at time: Double) -> Bool { time >= began + duration }
}
