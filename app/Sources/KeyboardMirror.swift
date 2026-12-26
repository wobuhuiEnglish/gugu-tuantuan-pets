import AppKit
import Carbon

final class KeyboardMirror {
    static let setting = "keyboardMirror"
    static let actorSetting = "keyboardMirror.typist"
    private static let themeSetting = "keyboardMirror.theme"
    private static let contextMenuKey = 0x6E

    enum Typist: String, CaseIterable {
        case gugu, tuantuan
        var title: String { self == .gugu ? "谷谷" : "团团" }
    }

    enum Theme: String, CaseIterable {
        case ivory, pink, graphite
        var title: String {
            switch self {
            case .pink: return "元气粉"
            case .ivory: return "奶白复古"
            case .graphite: return "深空灰"
            }
        }
    }

    enum Side: CaseIterable { case left, right }

    // Measurements on the cleaned 1536 × 1024 December illustration. Each point
    // is inside one ink-bounded cap. AppKit positions use the opposite y axis.
    struct Key {
        let code: CGKeyCode
        let title: String
        let row, column: Int
        let side: Side
        var center: CGPoint { caps[row][column] }
        var appKitCenter: CGPoint { CGPoint(x: center.x, y: DeskScene.height - center.y) }
    }

    static let caps: [[CGPoint]] = [
        [(535,779), (614,779), (692,779), (767,778), (841,777), (915,777),
         (989,775), (1060,775), (1131,773), (1202,771), (1297,768)],
        [(527,837), (627,837), (714,835), (795,834), (874,833), (953,832),
         (1031,831), (1107,829), (1184,827), (1261,825), (1340,822)],
        [(539,897), (671,895), (756,894), (841,893), (924,892),
         (1006,890), (1088,889), (1169,887), (1250,885), (1348,882)],
        [(479,954), (569,954), (655,953), (906,950), (1153,947), (1235,945), (1313,944), (1391,942)]
    ].map { row in row.map { CGPoint(x: $0.0, y: $0.1) } }

    static let keys: [Key] = {
        func row(_ number: Int, leftCount: Int, _ items: [(Int, String)]) -> [Key] {
            precondition(items.count == caps[number].count)
            return items.enumerated().map { i, pair in
                Key(code: CGKeyCode(pair.0), title: pair.1, row: number, column: i,
                    side: i < leftCount ? .left : .right)
            }
        }
        var table = row(0, leftCount: 5, [
            (kVK_ANSI_Q,"Q"),(kVK_ANSI_W,"W"),(kVK_ANSI_E,"E"),(kVK_ANSI_R,"R"),
            (kVK_ANSI_T,"T"),(kVK_ANSI_Y,"Y"),(kVK_ANSI_U,"U"),(kVK_ANSI_I,"I"),
            (kVK_ANSI_O,"O"),(kVK_ANSI_P,"P"),(kVK_Delete,"⌫")
        ])
        table += row(1, leftCount: 6, [
            (kVK_CapsLock,"Caps"),(kVK_ANSI_A,"A"),(kVK_ANSI_S,"S"),(kVK_ANSI_D,"D"),
            (kVK_ANSI_F,"F"),(kVK_ANSI_G,"G"),(kVK_ANSI_H,"H"),(kVK_ANSI_J,"J"),
            (kVK_ANSI_K,"K"),(kVK_ANSI_L,"L"),(kVK_Return,"⏎")
        ])
        table += row(2, leftCount: 6, [
            (kVK_Shift,"⇧"),(kVK_ANSI_Z,"Z"),(kVK_ANSI_X,"X"),(kVK_ANSI_C,"C"),(kVK_ANSI_V,"V"),
            (kVK_ANSI_B,"B"),(kVK_ANSI_N,"N"),(kVK_ANSI_M,"M"),(kVK_ANSI_Comma,","),(kVK_ANSI_Period,".")
        ])
        table += row(3, leftCount: 3, [
            (kVK_Control,"⌃"),(kVK_Option,"⌥"),(kVK_Command,"⌘"),(kVK_Space,"Space"),
            (kVK_RightCommand,"⌘"),(kVK_LeftArrow,"←"),(kVK_DownArrow,"↓"),(kVK_RightArrow,"→")
        ])
        // Compact keyboard layers share caps, never event identities or release times.
        func alternate(_ code: Int, _ title: String, _ row: Int, _ column: Int) {
            table.append(Key(code: CGKeyCode(code), title: title, row: row, column: column,
                             side: table.first { $0.row == row && $0.column == column }!.side))
        }
        let numbers = [kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5,
                       kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8,kVK_ANSI_9,kVK_ANSI_0]
        for (i, code) in numbers.enumerated() { alternate(code, String((i + 1) % 10), 0, i) }
        let functions = [kVK_F1,kVK_F2,kVK_F3,kVK_F4,kVK_F5,kVK_F6,kVK_F7,kVK_F8,kVK_F9,kVK_F10,kVK_F11,kVK_F12]
        for (i, code) in functions.enumerated() { alternate(code, "F\(i + 1)", 0, min(i, 10)) }
        alternate(kVK_Escape,"Esc",0,0)
        alternate(kVK_Tab,"⇥",1,0)
        alternate(kVK_ANSI_Grave,"`",0,0)
        alternate(kVK_ANSI_Minus,"-",0,9)
        alternate(kVK_ANSI_Equal,"=",0,10)
        alternate(kVK_ANSI_LeftBracket,"[",0,9)
        alternate(kVK_ANSI_RightBracket,"]",0,10)
        alternate(kVK_ANSI_Backslash,"\\",1,10)
        alternate(kVK_ANSI_Semicolon,";",1,9)
        alternate(kVK_ANSI_Quote,"'",1,10)
        alternate(kVK_ANSI_Slash,"/",2,9)
        alternate(kVK_RightShift,"⇧",2,9)
        alternate(kVK_RightOption,"⌥",3,4)
        alternate(kVK_RightControl,"⌃",3,4)
        alternate(kVK_Function,"Fn",3,0)
        alternate(kVK_UpArrow,"↑",2,9)
        alternate(kVK_Help,"Ins",0,8)
        alternate(kVK_Home,"Home",0,9)
        alternate(kVK_PageUp,"PgUp",0,10)
        alternate(kVK_ForwardDelete,"Del",1,8)
        alternate(kVK_End,"End",1,9)
        alternate(kVK_PageDown,"PgDn",1,10)
        alternate(kVK_F13,"Prt",0,8)
        alternate(kVK_F14,"Scr",0,9)
        alternate(kVK_F15,"Pause",0,10)
        return table
    }()
    private static let byCode = Dictionary(uniqueKeysWithValues: keys.map { ($0.code, $0) })
    private static let modifierBits: [CGKeyCode: UInt64] = [
        CGKeyCode(kVK_Control): 0x0001, CGKeyCode(kVK_Shift): 0x0002,
        CGKeyCode(kVK_RightShift): 0x0004, CGKeyCode(kVK_Command): 0x0008,
        CGKeyCode(kVK_RightCommand): 0x0010, CGKeyCode(kVK_Option): 0x0020,
        CGKeyCode(kVK_RightOption): 0x0040, CGKeyCode(kVK_RightControl): 0x2000
    ]

    private struct Strike {
        let order: UInt64
        let began: Double
        var release: Double?
        var bubble: CGRect?
    }
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var strikes: [CGKeyCode: Strike] = [:]
    private var order: UInt64 = 0
    private var mousePoint: CGPoint?
    private var mouseTime = -Double.infinity
    private let defaults: UserDefaults
    private let art: DeskArt
    var theme: Theme {
        didSet {
            defaults.set(theme.rawValue, forKey: Self.themeSetting)
            didChange?()
        }
    }
    var canDisplay: (() -> Bool)?
    var didChange: (() -> Void)?
    var pointerMoved: ((CGPoint) -> Void)?
    var isListening: Bool { tap != nil }
    var hasHeldKeys: Bool { strikes.values.contains { $0.release == nil } }

    init(defaults: UserDefaults = .standard, art: DeskArt = .shared) {
        self.defaults = defaults
        self.art = art
        theme = Theme(rawValue: defaults.string(forKey: Self.themeSetting) ?? "") ?? .ivory
    }

    func start() {
        guard tap == nil, CGPreflightListenEventAccess(), art.isComplete else { return }
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged, .mouseMoved].reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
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
        mousePoint = nil
        mouseTime = -.infinity
    }

    func receive(_ type: CGEventType, _ event: CGEvent) {
        if type == .mouseMoved {
            // Convert the Quartz pointer to the global AppKit coordinate space.
            pointerMoved?(event.unflippedLocation)
            return
        }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            clear()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard canDisplay?() == true, !IsSecureEventInputEnabled() else { clear(); return }
        let real = ProcessInfo.processInfo.systemUptime
        let raw = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let code = raw == Self.contextMenuKey ? CGKeyCode(kVK_RightCommand) : raw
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
            strikes[code] = Strike(order: order, began: time, release: nil)
        } else {
            guard strikes[code] != nil, strikes[code]?.release == nil else { return }
            strikes[code]?.release = time
        }
        didChange?()
    }

    private func eased(_ value: Double) -> CGFloat {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    func keyDepth(_ code: CGKeyCode, at time: Double) -> CGFloat {
        guard let strike = strikes[code] else { return 0 }
        guard let release = strike.release else { return 1 }
        return eased(1 - (time - release) / 0.14)
    }

    func bubbleOpacity(_ code: CGKeyCode, at time: Double) -> CGFloat {
        guard let strike = strikes[code] else { return 0 }
        let end = min(strike.began + 0.78, (strike.release ?? .infinity) + 0.38)
        return eased((end - time) / 0.18)
    }

    private func latest(_ side: Side, where eligible: (CGKeyCode) -> Bool) -> Key? {
        let active = strikes.filter { code, _ in
            (code == kVK_Space || Self.byCode[code]?.side == side) && eligible(code)
        }
        guard let newest = active.max(by: { $0.value.order < $1.value.order }) else { return nil }
        return Self.byCode[newest.key]
    }

    func target(for side: Side, at time: Double) -> Key? {
        latest(side) { strikes[$0]?.release == nil } ?? latest(side) { keyDepth($0, at: time) > 0 }
    }

    func followMouse(_ position: CGPoint, at time: Double) {
        if let old = mousePoint, hypot(position.x - old.x, position.y - old.y) > 0.5 {
            mouseTime = time
        }
        mousePoint = position
    }

    func scene(actor: Typist?, screen: CGRect, time: Double) -> DeskScene {
        strikes = strikes.filter { time - ($0.value.release ?? .infinity) < 0.4 }
        let follow = eased((mouseTime + 0.75 - time) / 0.16)
        let pointer = mousePoint ?? .zero
        let dx = min(1, max(0, (pointer.x - screen.minX) / max(1, screen.width))) - 0.5
        let dy = min(1, max(0, (pointer.y - screen.minY) / max(1, screen.height))) - 0.5
        var scene = DeskScene(theme: theme, mouse: CGPoint(x: 296 + 36 * dx * follow, y: 926 - 23 * dy * follow),
                              keyboard: art.keyboard(theme))
        for code in strikes.keys where keyDepth(code, at: time) > 0 {
            let key = Self.byCode[code]!
            let depth = keyDepth(code, at: time)
            scene.depths[code] = depth
            if let light = art.highlight(key, theme: theme) {
                scene.lights[light] = max(scene.lights[light] ?? 0, depth)
            }
        }
        guard let actor else { return scene }
        scene.body = art.body(actor)
        let active = scene.depths.keys.compactMap { Self.byCode[$0] }
        for side in Side.allCases {
            let key = target(for: side, at: time)
            if let paw = art.paw(actor, side: side, key: key, active: active) { scene.paws.append(paw) }
        }
        for side in Side.allCases {
            if let key = latest(side, where: { bubbleOpacity($0, at: time) > 0 }) {
                scene.addBubble(key, opacity: bubbleOpacity(key.code, at: time), previous: strikes[key.code]?.bubble)
                strikes[key.code]?.bubble = scene.bubbles.first { $0.key == key.code }?.rect
            }
        }
        return scene
    }
}
