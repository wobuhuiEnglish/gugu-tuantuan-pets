import AppKit
import Combine
import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(1)
    }
}

func checkVersions() throws {
    let current = UpdateVersion("0.1.24")!
    expect(UpdateVersion("v0.1.24") == current, "v prefix")
    expect(UpdateVersion("0.1.24.0") == current, "trailing zero")
    expect(UpdateVersion("0.1.9")! < UpdateVersion("0.1.10")!, "multi-digit comparison")
    expect(UpdateVersion("0.1.24.1")! > current, "additional numeric segment")
    expect(UpdateVersion("0.1")! < current, "downgrade")
    expect(UpdateVersion("0.1.25-beta") == nil && UpdateVersion("0..25") == nil, "invalid version")

    func release(_ tag: String, draft: Bool = false, prerelease: Bool = false,
                 asset: String = "GuguTuantuan-Pets.zip") -> [String: Any] {
        ["tag_name": tag, "draft": draft, "prerelease": prerelease,
         "assets": [["name": asset, "browser_download_url": "https://example.com/\(asset)"]]]
    }
    let mixed = try JSONSerialization.data(withJSONObject: [
        release("v2.0.0", draft: true), release("v3.0.0", prerelease: true),
        release("v1.0"), release("v0.1.24"), release("0.1.23"),
        release("0.1.100", asset: "other-name.zip"), release("v0.1.31"),
        release("v0.1.200", asset: "installer.pkg")
    ])
    let latest = try UpdateSource.newerArchive(in: mixed, than: current, official: true)
    expect(latest?.tag == "0.1.100" && latest?.archive == "other-name.zip", "stable release and fallback zip")
    let noNewRelease = try JSONSerialization.data(withJSONObject: [release("v0.1.24"), release("v0.1.23")])
    let sameOrOlder = try UpdateSource.newerArchive(in: noNewRelease, than: current, official: false)
    expect(sameOrOlder == nil, "same version and downgrade are ignored")
    print("PASS versions and stable release selection")
}

func waitUntil(_ condition: () -> Bool, _ timeout: TimeInterval = 20) {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() && Date() < deadline {
        _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.025))
    }
    expect(condition(), "timed out waiting for updater state")
}

func checkUpdateFooter(_ snapshot: URL, size: NSSize) throws {
    let image = NSBitmapImageRep(data: try Data(contentsOf: snapshot))!
    let scale = CGFloat(image.pixelsWide) / size.width
    let y = image.pixelsHigh - Int(20 * scale)
    func color(_ x: Int) -> NSColor {
        image.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
    }
    let background = color(0)
    let row = (0..<image.pixelsWide).map(color)
    let button = row.indices.filter { abs(row[$0].greenComponent - background.greenComponent) > 0.02 }
    guard let left = button.first, let right = button.last else { throw CocoaError(.fileReadCorruptFile) }
    expect(abs(CGFloat(left + right + 1 - image.pixelsWide)) <= 2 * scale, "update button centered")
    expect(abs(CGFloat(right - left + 1) / scale - 268) <= 2, "update button width")
    let greenDot = row.filter {
        $0.greenComponent - $0.redComponent > 0.16 && $0.greenComponent - $0.blueComponent > 0.12
    }
    expect((5 * scale...9 * scale).contains(CGFloat(greenDot.count)), "green dot visible at its expected width")
}

func runUpdaterSmoke() throws {
    let args = CommandLine.arguments
    if let marker = Bundle.main.url(forResource: "update-test-launch-marker", withExtension: "txt"),
       args.count == 1 || args[1] == "wait-old" {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let markerPath = try String(contentsOf: marker, encoding: .utf8)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as! String
        try Data(version.utf8).write(to: URL(fileURLWithPath: markerPath))
        if args.count == 1 {
            // Launch Services may keep the application alive briefly after returning to open(1).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { app.terminate(nil) }
        }
        app.run()
        return
    }

    if args[1] == "versions" {
        try checkVersions()
        return
    }

    let endpoint = URL(string: args[2])!
    let cache = URL(fileURLWithPath: args[3], isDirectory: true).resolvingSymlinksInPath()
    let installed = URL(fileURLWithPath: args[4], isDirectory: true).resolvingSymlinksInPath()
    let version = UpdateVersion(args[5])!
    let source = UpdateSource(endpoint: endpoint, cache: cache, app: installed, current: version)
    let updater = AutoUpdater(source: source)
    var states: [AutoUpdater.State] = []
    let subscription = updater.$state.sink { states.append($0) }
    defer { subscription.cancel() }

    switch args[1] {
    case "unavailable":
        updater.check(manual: true)
        waitUntil { updater.state == .unavailable }
        expect(updater.feedback == "暂时无法检查更新", "manual error feedback")
        print("PASS rejected corrupt or mismatched asset")
    case "silent-error", "skip":
        updater.check()
        waitUntil { states.count > 2 && updater.state == .idle }
        expect(updater.feedback == nil, "background checks are silent")
        if args[1] == "skip" {
            expect(states == [.idle, .checking, .idle], "skipped asset never entered download state")
        } else {
            print("PASS network failure remained silent")
        }
    case "current":
        updater.check(manual: true)
        waitUntil { updater.state == .current }
        expect(updater.feedback == "已是最新版本", "same version feedback")
        print("PASS manual up-to-date feedback")
    case "ready", "auto-ready", "ui", "install":
        let ui = args[1] == "ui"
        let app = ui ? NSApplication.shared : nil
        let controller = AppController(updater: updater)
        if ui {
            app?.setActivationPolicy(.accessory)
            try controller.loadPets()
            let titles = controller.makeMenu().items.filter { !$0.isSeparatorItem }.map(\.title)
            expect(titles == ["记一笔", "待办", "剪贴板历史", "打开主面板", "检查更新", "退出"]
                   || titles == ["记一笔", "待办", "剪贴板历史", "打开主面板", "打字交班", "检查更新", "退出"],
                   "original status menu entries and manual check: \(titles)")
        }
        let panel = ui ? MainPanelWindow(owner: controller) : nil
        if let panel {
            panel.show(.actions)
            let directory = URL(fileURLWithPath: args[6], isDirectory: true)
            panel.capture(to: directory.appendingPathComponent("update-idle.png"))
        }
        if ui { updater.start() } else { updater.check(manual: args[1] != "auto-ready") }
        waitUntil { updater.readyTitle != nil }
        guard case let .ready(readyVersion, staged) = updater.state else { exit(1) }
        expect(states.contains(.downloading(readyVersion)), "downloading state")
        expect(staged.lastPathComponent == "赛博儿的.app", "verified app path")
        print("READY \(readyVersion)")
        if args[1] == "install" {
            expect(updater.install(), "detached apply helper started")
            print("PASS detached handoff")
        }
        if let panel {
            let menu = controller.makeMenu()
            expect(menu.items.first?.title == updater.readyTitle && menu.items.first?.image != nil,
                   "green update menu item is first")
            expect(controller.makeMenu(scope: .gugu).items.first?.title == "记一笔", "pet context menu preserved")
            let directory = URL(fileURLWithPath: args[6], isDirectory: true)
            let window = NSApp.windows.first { $0.title == "赛博儿的" && $0.isVisible }!
            let minimum = window.contentMinSize
            expect(minimum.height >= 450 + MainPanelWindow.footerHeight, "footer space at minimum height")
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                app?.appearance = NSAppearance(named: appearance)
                for (suffix, size) in [("", NSSize(width: 760, height: 560)), ("-minimum", minimum)] {
                    window.setContentSize(size)
                    panel.show(.actions)
                    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                    expect(window.contentView?.bounds.size == size, "panel fits at \(size)")
                    let snapshot = directory.appendingPathComponent("update-ready-\(name)\(suffix).png")
                    panel.capture(to: snapshot)
                    try checkUpdateFooter(snapshot, size: size)
                }
            }
            print("PASS AppKit menu and centered green capsule at default and minimum sizes in both themes")
        }
    default:
        exit(2)
    }
}
