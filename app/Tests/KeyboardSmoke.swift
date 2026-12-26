import AppKit
import Carbon

func checkDesk(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}

func renderDesk(_ scene: DeskScene, to url: URL, size: Int = 1024) throws {
    let width = size * 3 / 2
    let ctx = CGContext(data: nil, width: width, height: size, bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    scene.draw(in: ctx, bounds: CGRect(x: 0, y: 0, width: width, height: size))
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

func runDeskTests() throws {
    _ = NSApplication.shared
    let folder = URL(fileURLWithPath: CommandLine.arguments[1])
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let suite = "DeskTests-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let art = DeskArt(directory: URL(fileURLWithPath: CommandLine.arguments[2]))
    checkDesk(art.isComplete, "missing artwork")
    let mirror = KeyboardMirror(defaults: defaults, art: art)
    let screen = CGRect(x: -1440, y: -90, width: 1440, height: 900)
    func frame(_ actor: KeyboardMirror.Typist = .gugu, _ time: Double = 1) -> DeskScene {
        mirror.scene(actor: actor, screen: screen, time: time)
    }
    let previews: [(KeyboardMirror.Typist, KeyboardMirror.Theme, String, Int?)] = [
        (.gugu, .ivory, "待机", nil), (.gugu, .ivory, "Q", kVK_ANSI_Q), (.gugu, .ivory, "A", kVK_ANSI_A),
        (.gugu, .ivory, "B", kVK_ANSI_B), (.gugu, .ivory, "M", kVK_ANSI_M), (.gugu, .ivory, "P", kVK_ANSI_P),
        (.gugu, .ivory, "Space", kVK_Space), (.gugu, .ivory, "回车", kVK_Return),
        (.gugu, .pink, "A", kVK_ANSI_A), (.gugu, .graphite, "P", kVK_ANSI_P),
        (.tuantuan, .ivory, "待机", nil), (.tuantuan, .ivory, "A", kVK_ANSI_A),
        (.tuantuan, .ivory, "M", kVK_ANSI_M), (.tuantuan, .ivory, "Space", kVK_Space),
        (.tuantuan, .pink, "Q", kVK_ANSI_Q)
    ]
    checkDesk(mirror.theme == .ivory, "new installs default to ivory")
    for (i, preview) in previews.enumerated() {
        let (actor, theme, name, code) = preview
        mirror.theme = theme
        mirror.clear()
        if let code { mirror.update(CGKeyCode(code), down: true, at: 1) }
        let path = String(format: "%02d", i + 1) + "-\(actor.title)-\(theme.title)-\(name).png"
        try renderDesk(frame(actor), to: folder.appendingPathComponent(path))
    }
    print("PASS \(previews.count) native Core Graphics previews")
    func key(_ code: Int) -> KeyboardMirror.Key {
        KeyboardMirror.keys.first { $0.code == CGKeyCode(code) }!
    }
    let qwerty: [Int] = [kVK_ANSI_Q,kVK_ANSI_W,kVK_ANSI_E,kVK_ANSI_R,kVK_ANSI_T,
                  kVK_ANSI_Y,kVK_ANSI_U,kVK_ANSI_I,kVK_ANSI_O,kVK_ANSI_P]
    let home: [Int] = [kVK_ANSI_A,kVK_ANSI_S,kVK_ANSI_D,kVK_ANSI_F,kVK_ANSI_G,
                kVK_ANSI_H,kVK_ANSI_J,kVK_ANSI_K,kVK_ANSI_L]
    let bottom: [Int] = [kVK_ANSI_Z,kVK_ANSI_X,kVK_ANSI_C,kVK_ANSI_V,kVK_ANSI_B,kVK_ANSI_N,kVK_ANSI_M]
    let rows: [[Int]] = [qwerty + [kVK_Delete], [kVK_CapsLock] + home + [kVK_Return],
                [kVK_Shift] + bottom + [kVK_ANSI_Comma,kVK_ANSI_Period],
                [kVK_Control,kVK_Option,kVK_Command,kVK_Space,kVK_RightCommand,kVK_LeftArrow,kVK_DownArrow,kVK_RightArrow]]
    // Independent fixture from the black ink boundaries of keyboard.png.
    let centers = [[535,614,692,767,841,915,989,1060,1131,1202,1297],
                   [527,627,714,795,874,953,1031,1107,1184,1261,1340],
                   [539,671,756,841,924,1006,1088,1169,1250,1348],
                   [479,569,655,906,1153,1235,1313,1391]]
    for (r, row) in rows.enumerated() {
        let keys = row.map(key)
        checkDesk(zip(keys, keys.dropFirst()).allSatisfy { $0.center.x < $1.center.x }, "monotone row \(r)")
        for (c, k) in keys.enumerated() {
            checkDesk(k.row == r && k.column == c && Int(k.center.x) == centers[r][c], "column \(k.title)")
            checkDesk(abs(Int(k.center.y) - (775 + 58*r)) < 13, "row \(k.title)")
            checkDesk(k.side == (c < [5,6,6,3][r] ? .left : .right), "hand \(k.title)")
        }
    }
    let q = key(kVK_ANSI_Q), aKey = key(kVK_ANSI_A), z = key(kVK_ANSI_Z)
    checkDesk([q,aKey,z].allSatisfy { $0.center.x < 700 && $0.side == .left }, "Q/A/Z left")
    checkDesk(q.appKitCenter.y > aKey.appKitCenter.y && aKey.appKitCenter.y > z.appKitCenter.y, "y(Q) > y(A) > y(Z)")
    let bKey = key(kVK_ANSI_B), m = key(kVK_ANSI_M), space = key(kVK_Space)
    checkDesk(bKey.row == 2 && bKey.side == .left && (960...1040).contains(bKey.center.x), "B lower left hand")
    checkDesk(m.row == 2 && m.side == .right && (1130...1200).contains(m.center.x), "M lower right hand")
    checkDesk(space.appKitCenter.y < m.appKitCenter.y && abs(space.center.x - 932) < 32, "Space centred below M")
    checkDesk([kVK_Tab,kVK_CapsLock,kVK_Shift,kVK_ANSI_1,kVK_ANSI_2,kVK_ANSI_3,kVK_ANSI_4,kVK_ANSI_5]
        .allSatisfy { key($0).side == .left }, "left modifiers and numbers")
    checkDesk([kVK_Return,kVK_Delete,kVK_UpArrow,kVK_ANSI_6,kVK_ANSI_7,kVK_ANSI_8,kVK_ANSI_9,kVK_ANSI_0]
        .allSatisfy { key($0).side == .right }, "right modifiers and numbers")
    print("PASS QWERTY 40 distinct physical caps, row order, all columns, B/M hands, Space, Delete and Return")
    for code in [kVK_ANSI_Q,kVK_ANSI_A,kVK_ANSI_B,kVK_ANSI_M,kVK_ANSI_P,kVK_Space,kVK_Return] {
        let k = key(code)
        print("  \(k.title) row \(k.row+1) column \(k.column+1) art \(k.center) AppKit \(k.appKitCenter)")
    }

    for theme in KeyboardMirror.Theme.allCases {
        mirror.theme = theme
        checkDesk(KeyboardMirror(defaults: UserDefaults(suiteName: suite)!, art: art).theme == theme, "theme reload")
        checkDesk(frame().theme == theme, "immediate theme")
    }
    checkDesk(KeyboardMirror.keys.count == 87 && Set(KeyboardMirror.keys.map(\.code)).count == 87, "87 codes")
    mirror.theme = .ivory
    for actor in KeyboardMirror.Typist.allCases {
        mirror.clear()
        let idle = frame(actor)
        checkDesk(idle.paws.count == 2 && idle.bubbles.isEmpty, "two paws")
        for key in KeyboardMirror.keys {
            mirror.clear()
            mirror.update(key.code, down: true, at: 1)
            let scene = frame(actor)
            let center = key.center
            checkDesk(scene.depths == [key.code: 1] && scene.contains(center), "exact highlight \(key.title)")
            checkDesk(!scene.paws.contains { $0.contains(center) }, "pressed cap visible \(key.title)")
            checkDesk(scene.body == idle.body && scene.paws.count == 2, "body fixed")
            let lit = scene.lights.keys.first!
            checkDesk(scene.lights.count == 1 && lit.contains(center), "single cap \(key.title)")
            checkDesk(KeyboardMirror.caps.flatMap { $0 }.filter { lit.contains($0) } == [center], "no adjacent highlights")
            // Inspect the rendered cap, including occlusion, rather than just its event state.
            let ctx = CGContext(data: nil, width: 1536, height: 1024, bitsPerComponent: 8, bytesPerRow: 1536*4,
                                space: DeskArt.Cutout.colorSpace, bitmapInfo: DeskArt.Cutout.format)!
            scene.draw(in: ctx, bounds: CGRect(x: 0, y: 0, width: 1536, height: 1024))
            let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
            for p in KeyboardMirror.caps.flatMap({ $0 }) {
                let offset = (Int(p.y)*1536 + Int(p.x))*4
                let gold = pixels[offset] > 240 && pixels[offset+1] > 160 && pixels[offset+2] < 175
                checkDesk(gold == (p == center), "rendered cap \(key.title) at \(p)")
            }
            checkDesk(scene.bubbles.count == 1 && scene.bubbles[0].title == key.title, "bubble \(key.title)")
            let box = scene.bubbles[0].rect
            checkDesk(box.minY >= 520 && box.maxY < key.center.y - 40 && box.midX == center.x, "face clear")
            for (i, paw) in scene.paws.enumerated() {
                let home = idle.paws[i].rect
                checkDesk(home == paw.rect, "motion registration")
                let moves = key.code == kVK_Space || (i == 0) == (key.side == .left)
                checkDesk((paw != idle.paws[i]) == moves, "correct paw \(key.title)")
            }
            mirror.update(key.code, down: false, at: 1.1)
            checkDesk((0.01...0.99).contains(mirror.keyDepth(key.code, at: 1.17)), "release")
            checkDesk((0.01...0.99).contains(mirror.bubbleOpacity(key.code, at: 1.39)), "fade")
            checkDesk(frame(actor, 1.6) == idle, "back to idle")
        }
        for pos in [screen.origin, CGPoint(x: screen.maxX, y: screen.maxY)] {
            mirror.followMouse(pos, at: 2)
            mirror.followMouse(CGPoint(x: screen.midX, y: screen.midY), at: 2.1)
            mirror.followMouse(pos, at: 2.2)
            let moving = frame(actor, 2.25)
            checkDesk(moving.body == idle.body && moving.paws[1] == idle.paws[1], "mouse stationary body")
            checkDesk(moving.paws == idle.paws && moving.mouse != idle.mouse, "mouse follows, paws stay on board")
            checkDesk((278...314).contains(moving.mouse.x) && (914...938).contains(moving.mouse.y), "mouse reach")
            checkDesk(moving.contains(moving.mouse), "moving mouse hit")
        }
    }
    print("PASS all 87 keys on both cats, bubbles, themes, stable bodies and motion bounds")

    let a = CGKeyCode(kVK_ANSI_A), p = CGKeyCode(kVK_ANSI_P), b = CGKeyCode(kVK_ANSI_B)
    for i in 0..<2500 {
        mirror.clear()
        for code in [a, p, b] { mirror.update(code, down: true, at: 1) }
        let chord = frame()
        checkDesk(chord.paws == [art.paw(.gugu, side: .left, key: bKey, active: [bKey])!, art.paw(.gugu, side: .right, key: m, active: [m])!], "two hands")
        checkDesk(chord.depths.count == 3 && Set(chord.bubbles.map(\.title)) == ["B", "P"], "chord")
        checkDesk(!chord.bubbles[0].rect.intersects(chord.bubbles[1].rect), "separate labels")
        let first = i.isMultiple(of: 2) ? b : p
        mirror.update(first, down: false, at: 1.1)
        checkDesk(mirror.target(for: .left, at: 1.11)?.code == (first == b ? a : b), "independent release")
        for code in [p, a, b] { mirror.update(code, down: false, at: 1.2) }
        checkDesk(frame(.gugu, 2).depths.isEmpty && !mirror.hasHeldKeys, "no stuck keys")
    }
    mirror.canDisplay = { true }
    for (code, bit) in [(kVK_Command, 8), (kVK_RightCommand, 16), (kVK_RightShift, 4)] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true)!
        event.flags = CGEventFlags(rawValue: UInt64(bit))
        mirror.receive(.flagsChanged, event)
        checkDesk(mirror.hasHeldKeys, "modifier down")
        event.flags = []
        mirror.receive(.flagsChanged, event)
        checkDesk(!mirror.hasHeldKeys, "modifier up")
    }
    print("PASS 2500 overlapping key sequences and Quartz modifier presses")
    let primary = CGRect(x: 0, y: 40, width: 1728, height: 1050)
    let other = CGRect(x: -1120, y: -1210, width: 1200, height: 1020)
    let screens = [primary, screen, other]
    for display in screens {
        let desired = CGRect(x: display.midX - 126, y: display.midY - 140, width: 252, height: 168)
        let dropped = DeskPlacement.fitted(desired, screens: screens, pointer: CGPoint(x: desired.midX, y: desired.midY))
        DeskPlacement.save(dropped, defaults: defaults)
        let restored = DeskPlacement.frame(near: primary, scale: 1, screens: screens, defaults: UserDefaults(suiteName: suite)!)
        checkDesk(desired == restored, "exact negative-coordinate restore")
        let scaled = DeskPlacement.frame(near: primary, scale: 1.5, screens: screens, defaults: defaults)
        checkDesk(scaled.midX == desired.midX && scaled.minY == desired.minY && scaled.width == 378 && scaled.height == 252, "resize")
        let fit = DeskPlacement.frame(near: primary, scale: 1, screens: [primary], defaults: defaults)
        checkDesk(primary.contains(fit), "display disconnected")
        let menu = CGSize(width: 230, height: 280)
        let point = DeskPlacement.menuTopLeft(at: CGPoint(x: display.maxX, y: display.minY), size: menu, on: display)
        checkDesk(display.contains(CGRect(origin: CGPoint(x: point.x, y: point.y - menu.height), size: menu)), "bottom menu")
    }
    print("PASS multiple displays, negative coordinates, resize, restart, disconnection and menu clearance")
    try AppController().testDeskIntegration()
}

extension AppController {
    // A unique test bundle, no app delegate, no global input hooks and no running updater.
    fileprivate func testDeskIntegration() throws {
        checkDesk(Bundle.main.bundleIdentifier?.hasPrefix("local.testing.desk.") == true, "use an isolated test app")
        settings.register(defaults: ["scale": 1.0, KeyboardMirror.setting: true, "gravity": false])
        try loadPets()
        let screen = NSScreen.main!.visibleFrame
        for cat in cats {
            cat.panel.alphaValue = 0
            cat.panel.orderFrontRegardless()
            cat.panel.setFrameOrigin(CGPoint(x: screen.midX - cat.panel.frame.width / 2, y: screen.midY - 80))
        }
        let desk = openKeyboardDesk(near: gugu!)
        desk.alphaValue = 0
        defer {
            desk.orderOut(nil)
            for cat in cats { cat.panel.orderOut(nil) }
            settings.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
        }
        advanceKeyboardDesk(at: 1)
        advanceKeyboardDesk(at: 3)
        checkDesk(keyboardSeated == .gugu && keyboardMirrorHides(gugu!) && !keyboardMirrorOccupies(tuantuan!), "initial seat")
        let view = deskView!
        let otherOrigin = tuantuan!.panel.frame.origin
        let menu = view.makeMenu!()!
        let schemes = menu.item(withTitle: "键盘配色")!.submenu!
        checkDesk(schemes.items.map(\.title) == ["奶白复古", "元气粉", "深空灰"], "three options")
        checkDesk(schemes.items[0].state == .on, "default ivory")
        schemes.performActionForItem(at: 2)
        checkDesk(keyboardTheme == .graphite && KeyboardMirror().theme == .graphite, "menu persisted")
        checkDesk(existingPanel == nil, "changing theme must not create main panel")
        menuWillOpen(menu)
        for ignored in [false, true] {
            desk.ignoresMouseEvents = ignored
            refreshDesk(at: 3)
            checkDesk(desk.ignoresMouseEvents == ignored, "do not change hit testing during menu tracking")
        }
        menuDidClose(menu)
        keyboardTheme = .pink
        let refreshed = view.makeMenu!()!.item(withTitle: "键盘配色")!.submenu!
        checkDesk(refreshed.items[1].state == .on && KeyboardMirror().theme == .pink, "panel action to menu")
        print("PASS palette persistence, menu tracking guard and no main panel creation")
        for title in ["打开主面板", "关闭逐键同步", "打字交班", "退出"] {
            checkDesk(menu.item(withTitle: title) != nil, "menu \(title)")
        }
        var menuRequests = 0
        let originalMenu = view.makeMenu
        view.makeMenu = { menuRequests += 1; return nil }
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x * view.bounds.width / 1536, y: (1024 - y) * view.bounds.height / 1024)
        }
        func event(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 1,
                               windowNumber: desk.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0.5)!
        }
        for local in [point(8, 12), point(475, 66), point(1230, 470), point(48, 727), point(1510, 964)] {
            view.updatePointer(desk.convertPoint(toScreen: local))
            checkDesk(desk.ignoresMouseEvents && view.hitTest(local) == nil, "pass through \(local)")
            view.mouseDown(with: event(.leftMouseDown, local))
            view.rightMouseDown(with: event(.rightMouseDown, local))
            checkDesk(!view.trackingDrag && menuRequests == 0, "transparent input rejected")
        }
        for local in [point(525, 290), point(515, 920), point(296, 926), point(280, 750)] {
            let origin = desk.frame.origin
            view.updatePointer(desk.convertPoint(toScreen: local))
            checkDesk(!desk.ignoresMouseEvents && view.hitTest(local) === view, "hit \(local)")
            desk.sendEvent(event(.rightMouseDown, local))
            desk.sendEvent(event(.leftMouseDown, local))
            view.updatePointer(.zero)
            checkDesk(view.trackingDrag && !desk.ignoresMouseEvents, "hold during drag")
            desk.sendEvent(event(.leftMouseDragged, CGPoint(x: local.x - 18, y: local.y + 12)))
            desk.sendEvent(event(.leftMouseUp, local))
            checkDesk(desk.frame.minX == origin.x - 18 && desk.frame.minY == origin.y + 12, "whole desk delta")
            checkDesk(deskFrame(near: gugu!) == desk.frame, "drop saved")
            checkDesk(tuantuan!.panel.frame.origin == otherOrigin, "free cat independent")
        }
        view.makeMenu = originalMenu
        checkDesk(menuRequests == 4, "right-click cat, keyboard, mouse and tail")
        let saved = desk.frame
        suspendKeyboardDesk()
        advanceKeyboardDesk(at: 4)
        advanceKeyboardDesk(at: 6)
        checkDesk(desk.frame == saved && keyboardSeated == .gugu, "reopen at last position")
        selectKeyboardTypist(.tuantuan)
        for t in [7.0, 9, 10, 12] { advanceKeyboardDesk(at: t) }
        checkDesk(keyboardSeated == .tuantuan && !keyboardMirrorOccupies(gugu!) && desk.frame == saved, "handoff")
        gugu!.beginDrag()
        gugu!.drag(to: CGPoint(x: screen.midX, y: screen.midY), pointer: CGPoint(x: screen.midX, y: screen.midY))
        gugu!.endDrag()
        checkDesk(desk.frame == saved && keyboardSeated == .tuantuan, "free cat drags independently")
        selectKeyboardTypist(.gugu)
        for t in [13.0, 15, 16, 18] { advanceKeyboardDesk(at: t) }
        checkDesk(keyboardSeated == .gugu && !keyboardMirrorOccupies(tuantuan!), "return handoff")
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "关闭逐键同步"))
        checkDesk(!keyboardMirrorEnabled && !desk.isVisible, "disable from context menu")
        print("PASS AppKit panel drag, right-click routing, menu actions, transparent hit test, reopen and handoffs")
    }
}
