import AppKit
import Carbon
import IOKit.hid

/// Optional mouse and keyboard tweaks. All are off by default.
/// - Mouse wheel scrolls the classic (Windows) way while the trackpad keeps natural scrolling.
/// - Mouse side buttons 4/5 run a chosen action.
/// - External keyboards: Ctrl→Command, Win→Option, Alt→Control (via hidutil, built-in keyboard untouched).
/// - Physical Alt+Tab opens the macOS app switcher independently of the modifier mapping.
/// - Physical Alt+Space opens Spotlight independently of the modifier mapping.
/// Everything except the key remap needs the Accessibility permission, asked for only when one is turned on.
final class InputTweaks: NSObject {
    enum SideAction: String, CaseIterable {
        case none, back, forward, copy, paste, missionControl, showDesktop
        var title: String {
            switch self {
            case .none: return "不改"
            case .back: return "返回"
            case .forward: return "前进"
            case .copy: return "复制"
            case .paste: return "粘贴"
            case .missionControl: return "调度中心"
            case .showDesktop: return "显示桌面"
            }
        }
    }

    struct PhysicalModifiers<Device: Hashable> {
        private var pressed: [Device: Set<UInt32>] = [:]

        private var usages: Set<UInt32> { Set(pressed.values.joined()) }
        private static var altUsages: Set<UInt32> { [0xE2, 0xE6] }
        private static var shiftUsages: Set<UInt32> { [0xE1, 0xE5] }

        var altHeld: Bool { !usages.isDisjoint(with: Self.altUsages) }
        var shiftHeld: Bool { !usages.isDisjoint(with: Self.shiftUsages) }
        var altOnly: Bool { altHeld && usages.isSubset(of: Self.altUsages) }
        var canStartSwitcher: Bool { altHeld && usages.isSubset(of: Self.altUsages.union(Self.shiftUsages)) }

        mutating func update(device: Device, usage: UInt32, isDown: Bool) {
            if isDown {
                pressed[device, default: []].insert(usage)
            } else {
                pressed[device]?.remove(usage)
                if pressed[device]?.isEmpty == true { pressed.removeValue(forKey: device) }
            }
        }

        mutating func remove(device: Device) {
            pressed.removeValue(forKey: device)
        }
    }

    private let settings = UserDefaults.standard
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var tapLoop: CFRunLoop?
    private var tapStopped: DispatchSemaphore?
    private var hid: IOHIDManager?
    private let switchLock = NSLock()
    private var switcherActive = false
    private var switcherTabHeld = false
    private var spotlightSpaceHeld = false
    private var physicalModifiers = PhysicalModifiers<IOHIDDevice>()
    private var permissionTimer: Timer?

    var mouseClassic: Bool { settings.bool(forKey: "input.mouseClassic") }
    var keyRemap: Bool { settings.bool(forKey: "input.keyRemap") }
    var altTab: Bool { settings.bool(forKey: "input.altTab") }
    var altSpace: Bool { settings.bool(forKey: "input.altSpace") }
    func side(_ n: Int) -> SideAction { SideAction(rawValue: settings.string(forKey: "input.side\(n)") ?? "") ?? .none }
    private var needsKeyboardTap: Bool { altTab || altSpace }
    private var needsTap: Bool { mouseClassic || needsKeyboardTap || side(4) != .none || side(5) != .none }

    func start() {
        watchKeyboards()
        if keyRemap { _ = applyKeyRemap(true) }
        if needsTap { startTap(prompt: false) }
    }

    // MARK: Settings

    var needsAccessibilityPermission: Bool { needsTap && !AXIsProcessTrusted() }
    var needsInputMonitoringPermission: Bool { needsKeyboardTap && !CGPreflightListenEventAccess() }

    func setMouseClassic(_ enabled: Bool) {
        guard mouseClassic != enabled else { return }
        settings.set(enabled, forKey: "input.mouseClassic")
        refreshTap()
    }

    func setAltTab(_ enabled: Bool) {
        guard altTab != enabled else { return }
        settings.set(enabled, forKey: "input.altTab")
        refreshTap()
    }

    func setAltSpace(_ enabled: Bool) {
        guard altSpace != enabled else { return }
        settings.set(enabled, forKey: "input.altSpace")
        refreshTap()
    }

    func setSide(_ n: Int, _ action: SideAction) {
        guard (n == 4 || n == 5), side(n) != action else { return }
        settings.set(action.rawValue, forKey: "input.side\(n)")
        refreshTap()
    }

    func applyExternalKeyMapping(_ enabled: Bool) -> String {
        let result = applyKeyRemap(enabled)
        let keepEnabled = enabled ? result.succeeded > 0 || keyRemap : result.failed > 0 && keyRemap
        if keyRemap != keepEnabled {
            settings.set(keepEnabled, forKey: "input.keyRemap")
        }
        if result.succeeded == 0 && result.failed == 0 {
            return enabled ? "没有检测到可修改的外接键盘，请连接后再试" : "已关闭键位修改，目前没有外接键盘"
        }
        let verb = enabled ? "应用" : "恢复"
        if result.failed == 0 { return enabled ? "已应用到外接键盘" : "已恢复外接键盘默认键位" }
        if result.succeeded > 0 { return "已\(verb)部分键盘，其余键盘请重新连接后再试" }
        return "\(verb)失败，请重新连接外接键盘后再试"
    }

    func openPrivacy() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func openInputMonitoring() {
        _ = CGRequestListenEventAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    // MARK: Event tap (scroll, side buttons, keyboard shortcuts)

    private func refreshTap(prompt: Bool = true) {
        stopTap()
        if needsTap { startTap(prompt: prompt) }
    }

    private func startTap(prompt: Bool) {
        guard tap == nil else { return }
        let accessibility = AXIsProcessTrusted()
        let keyboard = !needsKeyboardTap || CGPreflightListenEventAccess()
        if !accessibility || !keyboard {
            if prompt {
                if !accessibility { openPrivacy() } else { openInputMonitoring() }
            }
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                guard let self, self.needsTap else { timer.invalidate(); return }
                let currentAccessibility = AXIsProcessTrusted()
                let currentKeyboard = !self.needsKeyboardTap || CGPreflightListenEventAccess()
                if currentAccessibility != accessibility || currentKeyboard != keyboard {
                    self.refreshTap(prompt: false)
                }
            }
        }
        guard accessibility else { return }

        var types: [CGEventType] = []
        if mouseClassic { types.append(.scrollWheel) }
        if side(4) != .none || side(5) != .none { types += [.otherMouseDown, .otherMouseUp] }
        if needsKeyboardTap && keyboard { types += [.keyDown, .keyUp] }
        guard !types.isEmpty else { return }
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: { proxy, type, event, info in
            let me = Unmanaged<InputTweaks>.fromOpaque(info!).takeUnretainedValue()
            return me.handle(type, event, proxy: proxy)
        }, userInfo: me) else { return }

        tap = port
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)!
        tapSource = source
        // Keep the input hook independent of animation rendering.
        let started = DispatchSemaphore(value: 0)
        let stopped = DispatchSemaphore(value: 0)
        tapStopped = stopped
        let watchPhysicalModifiers = needsKeyboardTap && keyboard
        let thread = Thread {
            let loop = CFRunLoopGetCurrent()!
            CFRunLoopAddSource(loop, source, .commonModes)
            let physicalKeyboardMonitor = watchPhysicalModifiers ? self.startPhysicalKeyboardMonitor(on: loop) : nil
            self.tapLoop = loop
            CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) {
                CGEvent.tapEnable(tap: port, enable: true)
                started.signal()
            }
            CFRunLoopRun()
            if let physicalKeyboardMonitor {
                IOHIDManagerUnscheduleFromRunLoop(physicalKeyboardMonitor, loop, CFRunLoopMode.defaultMode.rawValue)
                IOHIDManagerClose(physicalKeyboardMonitor, 0)
            }
            stopped.signal()
        }
        thread.name = "CatPets.input"
        thread.qualityOfService = .userInteractive
        thread.start()
        started.wait()
    }

    private func stopTap() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        if let port = tap { CGEvent.tapEnable(tap: port, enable: false) }
        if let source = tapSource { CFRunLoopSourceInvalidate(source) }
        if let loop = tapLoop { CFRunLoopStop(loop) }
        tapStopped?.wait()
        tapStopped = nil
        tap = nil
        tapSource = nil
        tapLoop = nil
        switchLock.lock()
        spotlightSpaceHeld = false
        physicalModifiers = PhysicalModifiers()
        if switcherTabHeld {
            postSwitcherTab(down: false, proxy: nil)
            switcherTabHeld = false
        }
        finishSwitcherIfAltReleased()
        switchLock.unlock()
    }

    /// Our own synthetic events carry this tag so the tap lets them through untouched.
    private let marker: Int64 = 0x63617470   // "catp"

    private func handle(_ type: CGEventType, _ event: CGEvent, proxy: CGEventTapProxy) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = tap { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == marker { return Unmanaged.passUnretained(event) }
        switch type {
        case .scrollWheel:
            if mouseClassic, let flipped = Self.reversedWheel(event) {
                return Unmanaged.passRetained(flipped)
            }
        case .otherMouseDown, .otherMouseUp:
            // Button numbers start at 0: 3 is the "back" side button (4), 4 the "forward" one (5).
            let n = Int(event.getIntegerValueField(.mouseEventButtonNumber)) + 1
            if n == 4 || n == 5, side(n) != .none {
                if type == .otherMouseDown { DispatchQueue.main.async { self.run(self.side(n)) } }
                return nil
            }
        case .keyDown, .keyUp:
            if altSpace && handleSpotlight(type, event: event, proxy: proxy) { return nil }
            if altTab && handleSwitcher(type, event: event, proxy: proxy) { return nil }
        default: break
        }
        return Unmanaged.passUnretained(event)
    }

    static func reversedWheel(_ event: CGEvent) -> CGEvent? {
        // Rebuild discrete wheel events so macOS derives consistent point and fixed-point deltas.
        guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
              let axis1 = Int32(exactly: event.getIntegerValueField(.scrollWheelEventDeltaAxis1)),
              let axis2 = Int32(exactly: event.getIntegerValueField(.scrollWheelEventDeltaAxis2)),
              axis1 != .min, axis2 != .min,
              let flipped = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                    wheel1: -axis1, wheel2: -axis2, wheel3: 0) else { return nil }
        flipped.timestamp = event.timestamp
        flipped.location = event.location
        flipped.flags = event.flags
        return flipped
    }

    private func startPhysicalKeyboardMonitor(on loop: CFRunLoop) -> IOHIDManager? {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard
        ] as CFDictionary)
        // These driver values carry the original usages before macOS applies modifier mappings.
        let modifierUsages = (0xE0...0xE7).map { usage in
            [kIOHIDElementUsagePageKey: Int(kHIDPage_KeyboardOrKeypad), kIOHIDElementUsageKey: usage]
        }
        IOHIDManagerSetInputValueMatchingMultiple(manager, modifierUsages as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard result == kIOReturnSuccess, let context else { return }
            let element = IOHIDValueGetElement(value)
            let usage = IOHIDElementGetUsage(element)
            guard IOHIDElementGetUsagePage(element) == kHIDPage_KeyboardOrKeypad,
                  (0xE0...0xE7).contains(usage) else { return }
            let device = IOHIDElementGetDevice(element)
            let owner = Unmanaged<InputTweaks>.fromOpaque(context).takeUnretainedValue()
            owner.switchLock.lock()
            owner.physicalModifiers.update(device: device, usage: usage, isDown: IOHIDValueGetIntegerValue(value) != 0)
            owner.finishSwitcherIfAltReleased()
            owner.switchLock.unlock()
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            let owner = Unmanaged<InputTweaks>.fromOpaque(context).takeUnretainedValue()
            owner.switchLock.lock()
            owner.physicalModifiers.remove(device: device)
            owner.finishSwitcherIfAltReleased()
            owner.switchLock.unlock()
        }, context)
        guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else { return nil }
        IOHIDManagerScheduleWithRunLoop(manager, loop, CFRunLoopMode.defaultMode.rawValue)
        return manager
    }

    private func handleSpotlight(_ type: CGEventType, event: CGEvent, proxy: CGEventTapProxy) -> Bool {
        guard type == .keyDown || type == .keyUp,
              event.getIntegerValueField(.keyboardEventKeycode) == kVK_Space else { return false }
        switchLock.lock()
        defer { switchLock.unlock() }

        if spotlightSpaceHeld {
            if type == .keyUp { spotlightSpaceHeld = false }
            return true
        }
        guard type == .keyDown,
              event.getIntegerValueField(.keyboardEventAutorepeat) == 0,
              physicalModifiers.altOnly else { return false }
        spotlightSpaceHeld = true
        pressKeys(CGKeyCode(kVK_Space), .maskCommand, proxy: proxy)
        return true
    }

    private func handleSwitcher(_ type: CGEventType, event: CGEvent, proxy: CGEventTapProxy) -> Bool {
        guard event.getIntegerValueField(.keyboardEventKeycode) == kVK_Tab else { return false }
        switchLock.lock()
        defer { switchLock.unlock() }

        if type == .keyUp {
            guard switcherTabHeld else { return false }
            postSwitcherTab(down: false, proxy: proxy)
            switcherTabHeld = false
            return true
        }

        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            if switcherActive && switcherTabHeld {
                postSwitcherTab(down: true, repeating: true, proxy: proxy)
            }
            return switcherTabHeld
        }
        guard physicalModifiers.canStartSwitcher else { return false }
        if !switcherActive {
            switcherActive = true
            postCommand(down: true, proxy: proxy)
        }
        switcherTabHeld = true
        postSwitcherTab(down: true, proxy: proxy)
        return true
    }

    private func finishSwitcherIfAltReleased() {
        guard switcherActive, !physicalModifiers.altHeld else { return }
        switcherActive = false
        postCommand(down: false, proxy: nil)
    }

    private func postSwitcherTab(down: Bool, repeating: Bool = false, proxy: CGEventTapProxy?) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Tab), keyDown: down) else { return }
        event.setIntegerValueField(.keyboardEventAutorepeat, value: repeating ? 1 : 0)
        event.flags = switcherActive ? .maskCommand : []
        if physicalModifiers.shiftHeld { event.flags.insert(.maskShift) }
        event.setIntegerValueField(.eventSourceUserData, value: marker)
        if let proxy { event.tapPostEvent(proxy) } else { event.post(tap: .cgSessionEventTap) }
    }

    private func postCommand(down: Bool, proxy: CGEventTapProxy?) {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Command), keyDown: down) else { return }
        e.type = .flagsChanged
        e.flags = down ? .maskCommand : []
        e.setIntegerValueField(.eventSourceUserData, value: marker)
        if let proxy { e.tapPostEvent(proxy) } else { e.post(tap: .cgSessionEventTap) }
    }

    private func pressKeys(_ key: CGKeyCode, _ flags: CGEventFlags, proxy: CGEventTapProxy? = nil) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: down) else { continue }
            e.flags = flags
            e.setIntegerValueField(.eventSourceUserData, value: marker)
            if let proxy { e.tapPostEvent(proxy) } else { e.post(tap: .cgSessionEventTap) }
        }
    }

    private func run(_ a: SideAction) {
        switch a {
        case .none: break
        case .back: pressKeys(33, .maskCommand)      // ⌘[
        case .forward: pressKeys(30, .maskCommand)   // ⌘]
        case .copy: pressKeys(8, .maskCommand)       // ⌘C
        case .paste: pressKeys(9, .maskCommand)      // ⌘V
        case .missionControl: dock("com.apple.expose.awake", fallbackApp: "/System/Applications/Mission Control.app")
        case .showDesktop: dock("com.apple.showdesktop.awake", fallbackApp: nil)
        }
    }

    /// Asks the Dock to open Mission Control / show the desktop.
    private func dock(_ note: String, fallbackApp: String?) {
        typealias Send = @convention(c) (CFString, Int32) -> Void
        if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") {
            unsafeBitCast(sym, to: Send.self)(note as CFString, 0)
        } else if let app = fallbackApp {
            NSWorkspace.shared.open(URL(fileURLWithPath: app))
        }
    }

    // MARK: External keyboard modifiers (hidutil, no permission needed)

    private struct Keyboard: Hashable {
        let vendor: Int
        let product: Int
        let location: Int?

        var matching: [String: Int] {
            var result = ["VendorID": vendor, "ProductID": product, "PrimaryUsagePage": 1, "PrimaryUsage": 6]
            if let location, location != 0 { result["LocationID"] = location }
            return result
        }

        init?(_ device: IOHIDDevice) {
            func prop(_ key: String) -> Any? { IOHIDDeviceGetProperty(device, key as CFString) }
            guard (prop("Built-In") as? Bool) != true,
                  !["SPI", "FIFO"].contains(prop(kIOHIDTransportKey) as? String ?? ""),
                  let vendor = prop(kIOHIDVendorIDKey) as? Int, vendor != 0x5ac,
                  let product = prop(kIOHIDProductIDKey) as? Int else { return nil }
            self.vendor = vendor
            self.product = product
            location = prop(kIOHIDLocationIDKey) as? Int
        }
    }

    private struct KeyMapping: Hashable {
        let source: Int64
        let destination: Int64
        var json: [String: Int64] {
            ["HIDKeyboardModifierMappingSrc": source, "HIDKeyboardModifierMappingDst": destination]
        }
    }

    private static let modifierPreset: Set<KeyMapping> = [
        (0xE0, 0xE3), (0xE3, 0xE2), (0xE2, 0xE0), (0xE4, 0xE7), (0xE7, 0xE6), (0xE6, 0xE4)
    ].reduce(into: []) { result, pair in
        result.insert(KeyMapping(source: 0x700000000 + pair.0, destination: 0x700000000 + pair.1))
    }

    private func watchKeyboards() {
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(m, [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard] as CFDictionary)
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(m, { info, _, _, device in
            let me = Unmanaged<InputTweaks>.fromOpaque(info!).takeUnretainedValue()
            guard let keyboard = Keyboard(device), me.keyRemap else { return }
            // Give the matching event service time to register.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak me] in
                guard let me, me.keyRemap else { return }
                _ = me.setMapping(for: keyboard, enabled: true)
            }
        }, me)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        hid = m
    }

    private func applyKeyRemap(_ enabled: Bool) -> (succeeded: Int, failed: Int) {
        guard let hid, let devices = IOHIDManagerCopyDevices(hid) as? Set<IOHIDDevice> else { return (0, 0) }
        let keyboards = Set(devices.compactMap(Keyboard.init))
        let changed = keyboards.filter { setMapping(for: $0, enabled: enabled) }.count
        return (changed, keyboards.count - changed)
    }

    private func setMapping(for keyboard: Keyboard, enabled: Bool) -> Bool {
        guard let match = try? JSONSerialization.data(withJSONObject: keyboard.matching),
              let matching = String(data: match, encoding: .utf8),
              let old = readMapping(matching) else { return false }
        let sources = Set(Self.modifierPreset.map(\.source))
        let next = enabled ? old.filter { !sources.contains($0.source) }.union(Self.modifierPreset)
                           : old.subtracting(Self.modifierPreset)
        if next == old { return true }
        let mappings = next.sorted { $0.source < $1.source }.map(\.json)
        guard let json = try? JSONSerialization.data(withJSONObject: ["UserKeyMapping": mappings]),
              let payload = String(data: json, encoding: .utf8),
              runHID(matching, ["--set", payload]) != nil else { return false }
        return readMapping(matching) == next
    }

    private func readMapping(_ matching: String) -> Set<KeyMapping>? {
        guard let output = runHID(matching, ["--get", "UserKeyMapping"]) else { return nil }
        // hidutil emits one value per matching event service. Avoid merging mappings from
        // services with different settings, since --set would write the same value to all.
        let entries = output.components(separatedBy: "UserKeyMapping")
        let chunks = entries.dropFirst()
        guard !chunks.isEmpty else { return nil }
        var common: Set<KeyMapping>?
        for chunk in chunks {
            let src = #"HIDKeyboardModifierMappingSrc\s*=\s*(\d+)"#
            let dst = #"HIDKeyboardModifierMappingDst\s*=\s*(\d+)"#
            func usages(_ pattern: String) -> [Int64] {
                guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
                return regex.matches(in: chunk, range: NSRange(chunk.startIndex..., in: chunk)).compactMap {
                    Range($0.range(at: 1), in: chunk).flatMap { Int64(chunk[$0]) }
                }
            }
            let source = usages(src), destination = usages(dst)
            let value = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
            guard source.count == destination.count,
                  !source.isEmpty || value.hasPrefix("(null)") || value.hasPrefix("()") ||
                    value.replacingOccurrences(of: #"\s"#, with: "", options: .regularExpression).hasPrefix("()") else { return nil }
            let mapping = Set(zip(source, destination).map { KeyMapping(source: $0.0, destination: $0.1) })
            if let common, common != mapping { return nil }
            common = mapping
        }
        return common
    }

    private func runHID(_ matching: String, _ arguments: [String]) -> String? {
        let command = Process()
        let output = Pipe()
        command.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        command.arguments = ["property", "--matching", matching] + arguments
        command.standardOutput = output
        command.standardError = FileHandle.nullDevice
        do { try command.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        command.waitUntilExit()
        return command.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }

    /// Remove this preset from the connected keyboards when quitting.
    func stop() {
        stopTap()
        if keyRemap { _ = applyKeyRemap(false) }
    }
}
