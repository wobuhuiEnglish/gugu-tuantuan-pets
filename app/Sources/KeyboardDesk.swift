import AppKit

enum DeskPlacement {
    static let positionKey = "keyboardMirror.desk"
    static let seat: CGFloat = 0.43
    static let base: CGFloat = 0.23

    static func save(_ frame: CGRect, defaults: UserDefaults = .standard) {
        // Store a bottom-centre anchor so changing the pet scale keeps the same seat.
        defaults.set([frame.midX, frame.minY], forKey: positionKey)
    }

    static func frame(near cat: CGRect, scale: CGFloat, screens: [CGRect],
                      defaults: UserDefaults = .standard) -> CGRect {
        let height = (168 * scale).rounded()
        let width = (height * DeskScene.width / DeskScene.height).rounded()
        let saved = defaults.array(forKey: positionKey) as? [Double]
        var anchor = CGPoint(x: cat.midX, y: cat.minY)
        if let saved, saved.count == 2, saved.allSatisfy(\.isFinite) {
            anchor = CGPoint(x: saved[0], y: saved[1])
        }
        let proposal = CGRect(x: anchor.x - width / 2, y: anchor.y, width: width, height: height)
        return fitted(proposal, screens: screens)
    }

    static func fitted(_ frame: CGRect, screens: [CGRect], pointer: CGPoint? = nil) -> CGRect {
        func area(_ screen: CGRect) -> CGFloat {
            let rect = screen.intersection(frame)
            return rect.isNull ? 0 : rect.width * rect.height
        }
        guard let screen = pointer.flatMap({ p in screens.first { $0.contains(p) } })
                ?? screens.max(by: { area($0) < area($1) }) else { return frame }
        let factor = min(1, screen.width / frame.width, screen.height / frame.height)
        let width = frame.width * factor, height = frame.height * factor
        return CGRect(x: min(screen.maxX - width, max(screen.minX, frame.minX)),
                      y: min(screen.maxY - height, max(screen.minY, frame.minY)), width: width, height: height)
    }

    static func menuTopLeft(at pointer: CGPoint, size: CGSize, on visible: CGRect) -> CGPoint {
        let inset = visible.insetBy(dx: 5, dy: 5)
        return CGPoint(x: max(inset.minX, min(pointer.x, inset.maxX - size.width)),
                       y: min(inset.maxY, max(pointer.y, inset.minY + size.height)))
    }
}

final class KeyboardDeskView: NSView {
    var scene: DeskScene? { didSet { if scene != oldValue { needsDisplay = true } } }
    var makeMenu: (() -> NSMenu?)?
    var didMoveDesk: ((CGRect, Bool) -> Void)?
    private var grabbed: (mouse: CGPoint, origin: CGPoint)?
    private var moved = false
    var trackingDrag: Bool { grabbed != nil }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        scene?.draw(in: ctx, bounds: bounds)
    }

    func containsEntity(_ local: CGPoint) -> Bool {
        guard bounds.contains(local), let scene else { return false }
        let unit = DeskScene.unit(in: bounds)
        return scene.contains(CGPoint(x: DeskScene.width / 2 + (local.x - bounds.midX) / unit,
                                      y: DeskScene.height / 2 - (local.y - bounds.midY) / unit))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        containsEntity(convert(point, from: superview)) ? self : nil
    }

    // hitTest alone can't pass a click through an NSWindow to another process.
    // Keep WindowServer in sync at pointer speed, also when the artwork changes.
    func updatePointer(_ screen: CGPoint) {
        guard let window, !trackingDrag else { return }
        let local = convert(window.convertPoint(fromScreen: screen), from: nil)
        let ignore = !containsEntity(local)
        if window.ignoresMouseEvents != ignore { window.ignoresMouseEvents = ignore }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, containsEntity(convert(event.locationInWindow, from: nil)) else { return }
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        grabbed = (window.convertPoint(toScreen: event.locationInWindow), window.frame.origin)
        window.ignoresMouseEvents = false
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let grabbed else { return }
        let p = window.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x - grabbed.mouse.x, dy = p.y - grabbed.mouse.y
        guard moved || hypot(dx, dy) > 2 else { return }
        moved = true
        // No edge clamp until release. A negative display origin or a seam between
        // monitors must not change the distance between the cursor and the seat.
        window.setFrameOrigin(CGPoint(x: grabbed.origin.x + dx, y: grabbed.origin.y + dy))
        didMoveDesk?(window.frame, false)
    }

    override func mouseUp(with event: NSEvent) {
        guard let window, trackingDrag else { return }
        let p = window.convertPoint(toScreen: event.locationInWindow)
        if moved {
            let frame = DeskPlacement.fitted(window.frame, screens: NSScreen.screens.map(\.visibleFrame), pointer: p)
            window.setFrame(frame, display: true)
            didMoveDesk?(window.frame, true)
        }
        cancelDrag()
        updatePointer(p)
    }

    func cancelDrag() {
        grabbed = nil
        moved = false
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let window, containsEntity(convert(event.locationInWindow, from: nil)),
              let menu = makeMenu?() else { return }
        let p = window.convertPoint(toScreen: event.locationInWindow)
        let screen = NSScreen.screens.first { $0.frame.contains(p) } ?? window.screen
        let origin = screen.map { DeskPlacement.menuTopLeft(at: p, size: menu.size, on: $0.visibleFrame) } ?? p
        menu.popUp(positioning: nil, at: origin, in: nil)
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
        duration = min(1.6, max(0.15, hypot(to.x - from.x, to.y - from.y) / 245))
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
