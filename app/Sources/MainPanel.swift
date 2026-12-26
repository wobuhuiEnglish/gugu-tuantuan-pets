import AppKit
import SwiftUI

enum PanelPage: String, CaseIterable {
    case actions = "动作", tools = "小工具", input = "键盘和鼠标", settings = "设置"
}

enum PanelCats: String, CaseIterable {
    case gugu = "谷谷", tuantuan = "团团", together = "两只一起"
}

struct PanelAction: Identifiable {
    let id: String
    let name: String
    let automatic: Bool?
    let condition: String?
    let lastPlayed: Date?
    let frames: ActionFrames
    var isAnimated: Bool { Set(frames.spec.seq.map { Int($0[0]) }).count > 1 }
}

private struct ActionPreview: View {
    let frames: ActionFrames
    let started: Date?

    var body: some View {
        // Use a fixed, foot-aligned canvas so differently cropped frames keep the same size.
        let previewBounds = frames.sprites.reduce(CGRect.null) { bounds, sprite in
            bounds.union(spriteBounds(sprite))
        }
        TimelineView(.animation(paused: started == nil)) { timeline in
            let elapsed = started.map { max(0, timeline.date.timeIntervalSince($0)) } ?? 0
            let sprite = frames.sprites[frames.frame(at: elapsed < frames.duration ? elapsed : 0)]
            Canvas { context, size in
                let scale = min(size.width / previewBounds.width, size.height / previewBounds.height)
                let rect = spriteBounds(sprite)
                let target = CGRect(
                    x: (size.width - previewBounds.width * scale) / 2 + (rect.minX - previewBounds.minX) * scale,
                    y: (size.height - previewBounds.height * scale) / 2 + (rect.minY - previewBounds.minY) * scale,
                    width: rect.width * scale,
                    height: rect.height * scale
                )
                context.draw(Image(decorative: sprite.image, scale: 1).interpolation(.high), in: target)
            }
        }
    }

    private func spriteBounds(_ sprite: Sprite) -> CGRect {
        let width = Double(sprite.image.width)
        let height = Double(sprite.image.height)
        return CGRect(x: -sprite.footX * width, y: -height, width: width, height: height)
    }
}

enum PanelOption: String, CaseIterable {
    case autoActivity, autoSolo, autoTogether, strolls, typeAlong, autoQuiet, gravity

    var title: String {
        switch self {
        case .autoActivity: return "自动活动"
        case .autoSolo: return "自己做小动作"
        case .autoTogether: return "两只偶尔凑一起"
        case .strolls: return "偶尔去溜达"
        case .typeAlong: return "我打字时，它们轮流敲键盘"
        case .autoQuiet: return "全屏或开会时自动安静"
        case .gravity: return "从半空松手时跳下来"
        }
    }
}

final class MainPanelModel: ObservableObject {
    weak var owner: AppController?
    @Published var page: PanelPage = .actions { didSet { if oldValue != page { clearFeedback() } } }
    @Published var cats: PanelCats = .gugu { didSet { if oldValue != cats { clearFeedback() } } }
    @Published var feedback: String?
    @Published private(set) var selected: [PanelCats: String] = [:]
    @Published private(set) var previewStarted: Date?
    @Published private(set) var revision = 0

    init(owner: AppController) { self.owner = owner }
    func refresh() { revision += 1 }

    func select(_ action: PanelAction, play: Bool) {
        selected[cats] = action.id
        previewStarted = play && action.isAnimated ? Date() : nil
    }

    func stopPreview() { previewStarted = nil }

    private func clearFeedback() {
        feedback = nil
        stopPreview()
    }
}

final class MainPanelWindow {
    static let footerHeight: CGFloat = 40
    static let minimumSize = NSSize(width: 665, height: 450 + footerHeight)
    private let window: NSWindow
    private let model: MainPanelModel

    init(owner: AppController) {
        model = MainPanelModel(owner: owner)
        let host = NSHostingController(rootView: MainPanelView(model: model, updater: owner.updater))
        window = NSWindow(contentViewController: host)
        window.title = "赛博儿的"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.contentMinSize = Self.minimumSize
        window.setContentSize(NSSize(width: 760, height: 560))
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.center()
    }

    func show(_ page: PanelPage, cats: PanelCats? = nil) {
        model.page = page
        if let cats = cats { model.cats = cats }
        model.feedback = nil
        model.refresh()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func refresh() { model.refresh() }

    func capture(to url: URL) {
        guard let view = window.contentView,
              let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: url)
    }
}

private struct MainPanelView: View {
    @ObservedObject var model: MainPanelModel
    @ObservedObject var updater: AutoUpdater
    @State private var updateHovered = false
    @Environment(\.colorScheme) private var scheme
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private var canvas: Color { scheme == .dark ? Color(red: 0.106, green: 0.125, blue: 0.119) : Color(red: 0.978, green: 0.970, blue: 0.950) }
    private var paper: Color { scheme == .dark ? Color(red: 0.147, green: 0.170, blue: 0.160) : Color(red: 1, green: 0.997, blue: 0.986) }
    private var tint: Color { scheme == .dark ? Color(red: 0.66, green: 0.84, blue: 0.76) : Color(red: 0.18, green: 0.36, blue: 0.29) }
    private var wash: Color { scheme == .dark ? Color(red: 0.19, green: 0.27, blue: 0.23) : Color(red: 0.901, green: 0.943, blue: 0.908) }
    private var rule: Color { tint.opacity(scheme == .dark ? 0.25 : 0.16) }

    var body: some View {
        VStack(spacing: 0) {
            navigation
            Rectangle().fill(rule).frame(height: 1)
            switch model.page {
            case .actions: actionsPage
            case .tools: toolsPage
            case .input: inputPage
            case .settings: settingsPage
            }
            updateFooter
        }
        .frame(minWidth: MainPanelWindow.minimumSize.width, minHeight: MainPanelWindow.minimumSize.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(canvas)
        .tint(tint)
        .onReceive(timer) { _ in model.refresh() }
    }

    private var updateFooter: some View {
        HStack(spacing: 10) {
            if let title = updater.readyTitle {
                Spacer(minLength: 0)
                Button {
                    model.owner?.installUpdate()
                } label: {
                    HStack(spacing: 8) {
                        Circle().fill(scheme == .dark ? Color(red: 0.25, green: 0.85, blue: 0.54)
                                                       : Color(red: 0.06, green: 0.53, blue: 0.30))
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .frame(minWidth: 268, minHeight: 28)
                    .background(wash.opacity(updateHovered ? 1 : 0.65), in: Capsule())
                    .overlay(Capsule().strokeBorder(tint.opacity(updateHovered ? 0.65 : 0.30)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { updateHovered = $0 }
            } else {
                Text("v\(updater.currentVersion)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button("检查更新") { updater.check(manual: true) }
                    .buttonStyle(.link)
                    .disabled(!updater.canCheck)
                if let feedback = updater.feedback {
                    Text(feedback).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 20)
        .frame(height: MainPanelWindow.footerHeight)
        .background(alignment: .top) { Rectangle().fill(rule).frame(height: 1) }
    }

    private var navigation: some View {
        HStack {
            Label("赛博儿的", systemImage: "pawprint.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(tint)
            Spacer()
            HStack(spacing: 4) {
                ForEach(PanelPage.allCases, id: \.self) { page in
                    navButton(page.rawValue, active: model.page == page) {
                        model.page = page
                        model.feedback = nil
                    }
                }
            }
            .padding(4)
            .background(paper, in: RoundedRectangle(cornerRadius: 9))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func navButton(_ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 13, weight: active ? .semibold : .medium))
                .foregroundColor(active ? tint : .primary)
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(active ? wash : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var actionsPage: some View {
        let actions = model.owner?.panelActions(for: model.cats) ?? []
        let active = actions.first { $0.id == model.selected[model.cats] }
            ?? actions.first { $0.id == "gugu/laptop-sit" }
            ?? actions.first
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    ForEach(PanelCats.allCases, id: \.self) { cat in
                        navButton(cat.rawValue, active: model.cats == cat) {
                            model.cats = cat
                            model.feedback = nil
                        }
                    }
                }
                .padding(.horizontal, 19)
                .padding(.vertical, 13)
                HStack {
                    Text("动作").frame(maxWidth: .infinity, alignment: .leading)
                    Text("加入随机播放").frame(width: 93)
                    Text("试播").frame(width: 44)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
                .padding(.horizontal, 19)
                .padding(.bottom, 8)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(actions) { action in
                            actionRow(action, active: active?.id == action.id)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                }
            }
            .frame(maxWidth: .infinity)
            .background(paper)
            Rectangle().fill(rule).frame(width: 1)
            VStack(alignment: .leading, spacing: 13) {
                if let active {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14).fill(wash)
                        ActionPreview(frames: active.frames, started: model.previewStarted)
                            .padding(21)
                    }
                    .aspectRatio(1.1, contentMode: .fit)
                    .accessibilityHidden(true)
                    Text(active.name).font(.system(size: 21, weight: .semibold))
                    Text(lastPlayed(active)).font(.subheadline).foregroundColor(.secondary)
                    if model.previewStarted != nil {
                        Text("正在试播：\(active.name)").font(.subheadline).foregroundColor(tint)
                    } else if !active.isAnimated {
                        Text("单帧姿势").font(.subheadline).foregroundColor(.secondary)
                    }
                    if model.owner?.panelHasPair == true {
                        Button("让两只分开") {
                            model.owner?.panelSeparateCats()
                            model.refresh()
                        }
                    }
                } else {
                    Text("暂无可播放的动作").foregroundColor(.secondary)
                }
                if model.owner?.panelOption(.autoActivity) == false {
                    Label("自动活动已暂停", systemImage: "pause.circle")
                        .font(.subheadline).foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(width: 254)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .task(id: model.previewStarted) {
            guard let start = model.previewStarted, let active else { return }
            let remaining = max(0, active.frames.duration + start.timeIntervalSinceNow)
            try? await Task.sleep(for: .seconds(remaining))
            if !Task.isCancelled, model.previewStarted == start { model.stopPreview() }
        }
    }

    private func actionRow(_ action: PanelAction, active: Bool) -> some View {
        HStack(spacing: 8) {
            Button {
                model.select(action, play: false)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(action.name).font(.system(size: 13, weight: active ? .semibold : .regular))
                    Text(action.condition ?? lastPlayed(action))
                        .font(.system(size: 11)).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 43)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? .isSelected : [])
            Group {
                if let enabled = action.automatic {
                    Toggle(action.name, isOn: Binding(get: { enabled }, set: {
                        model.owner?.panelAllowAutomatic(action.id, $0)
                        model.refresh()
                    }))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .accessibilityLabel("\(action.name)加入随机播放")
                } else {
                    Text("—").foregroundColor(.secondary)
                }
            }
            .frame(width: 85)
            Button {
                model.select(action, play: true)
            } label: {
                Image(systemName: "play.fill").font(.system(size: 10, weight: .semibold))
                    .foregroundColor(tint)
                    .frame(width: 33, height: 25)
                    .background(paper, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(rule))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: 42)
            .help("试播\(action.name)")
            .accessibilityLabel("试播\(action.name)")
        }
        .padding(.horizontal, 8)
        .background(active ? wash : .clear, in: RoundedRectangle(cornerRadius: 7))
    }

    private func lastPlayed(_ action: PanelAction) -> String {
        guard let date = action.lastPlayed else { return "还没自动播过" }
        let minutes = max(0, Int(Date().timeIntervalSince(date)) / 60)
        if minutes == 0 { return "刚刚自动播过" }
        if minutes < 60 { return "\(minutes) 分钟前自动播过" }
        if minutes < 1440 { return "\(minutes / 60) 小时前自动播过" }
        return "\(minutes / 1440) 天前自动播过"
    }

    private var toolsPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Label("待办", systemImage: "checkmark.circle").font(.system(size: 19, weight: .semibold))
                        Spacer()
                        Button("查看全部") { model.owner?.openTodos() }
                        Button("记一笔") { model.owner?.openQuickNote() }
                            .keyboardShortcut("n", modifiers: .command)
                    }
                    let todos = model.owner?.todos.items.filter { !$0.done } ?? []
                    if todos.isEmpty { Text("还没有待办").foregroundColor(.secondary) }
                    ForEach(Array(todos.prefix(5)), id: \.id) { todo in
                        HStack {
                            Toggle(todo.text, isOn: Binding(get: { todo.done }, set: { _ in
                                model.owner?.todos.toggle(todo.id)
                                model.refresh()
                            }))
                            .toggleStyle(.checkbox)
                            .lineLimit(2)
                            Spacer()
                            if let due = todo.due { Text(dueLabel(due)).foregroundColor(.secondary) }
                        }
                    }
                }
                Rectangle().fill(rule).frame(height: 1)
                VStack(alignment: .leading, spacing: 13) {
                    Label("剪贴板历史", systemImage: "clipboard").font(.system(size: 19, weight: .semibold))
                    let clips = model.owner?.panelClips ?? []
                    if clips.isEmpty { Text("还没有复制过文字").foregroundColor(.secondary) }
                    ForEach(clips, id: \.self) { clip in
                        HStack {
                            Text(clip).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                            Button("复制") {
                                if model.owner?.panelCopy(clip) == true { model.feedback = "已复制" }
                                model.refresh()
                            }
                        }
                        Rectangle().fill(rule).frame(height: 1)
                    }
                    if let feedback = model.feedback { Text(feedback).foregroundColor(tint) }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(paper)
    }

    private var inputPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("键盘", systemImage: "keyboard")
                            .font(.system(size: 20, weight: .semibold))
                        VStack(alignment: .leading, spacing: 8) {
                            Text("外接键盘键位").font(.system(size: 13, weight: .semibold))
                            Text("Ctrl → ⌘   Win → ⌥   Alt → ⌃")
                                .font(.subheadline).foregroundColor(.secondary)
                            HStack(spacing: 8) {
                                Button("应用到外接键盘") { applyKeyboardMapping(true) }
                                    .buttonStyle(.borderedProminent)
                                Button("恢复默认键位") { applyKeyboardMapping(false) }
                            }
                            if let feedback = model.feedback {
                                Text(feedback).font(.subheadline).foregroundColor(.secondary)
                            } else if model.owner?.input.keyRemap == true {
                                Text("已开启 · 重新连接后会应用").font(.caption).foregroundColor(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        inputSwitch("Alt + Tab 切换应用", detail: "按住实体 Alt 或 Option，松开后切到选中的应用",
                                    value: { $0.altTab }, set: { $0.setAltTab($1) })
                        inputSwitch("Alt + 空格打开聚焦搜索", detail: "按键盘上标着 Alt 或 Option 的键，改键后也能用",
                                    value: { $0.altSpace }, set: { $0.setAltSpace($1) })
                        Toggle("逐键同步和鼠标联动", isOn: Binding(
                            get: { model.owner?.keyboardMirrorEnabled == true },
                            set: { model.owner?.setKeyboardMirrorEnabled($0); model.refresh() }
                        ))
                        Picker("键盘配色", selection: Binding(
                            get: { model.owner?.keyboardTheme ?? .ivory },
                            set: { model.owner?.keyboardTheme = $0 }
                        )) {
                            ForEach(KeyboardMirror.Theme.allCases, id: \.self) { theme in
                                Text(theme.title).tag(theme)
                            }
                        }
                        if let owner = model.owner, owner.keyboardMirrorEnabled {
                            HStack {
                                Text("手动交班")
                                ForEach([KeyboardMirror.Typist.gugu, .tuantuan], id: \.rawValue) { actor in
                                    Button(owner.keyboardRequestedCat == actor ? "\(actor.title)当班" : "换\(actor.title)") {
                                        owner.selectKeyboardTypist(actor)
                                        model.refresh()
                                    }
                                    .disabled(owner.keyboardRequestedCat == actor || !owner.panelCatVisible(actor.rawValue))
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Rectangle().fill(rule).frame(width: 1)
                    VStack(alignment: .leading, spacing: 14) {
                        Label("鼠标", systemImage: "computermouse")
                            .font(.system(size: 20, weight: .semibold))
                        inputSwitch("滚轮使用传统方向", detail: "触控板保留系统设置",
                                    value: { $0.mouseClassic }, set: { $0.setMouseClassic($1) })
                        sideButton(4)
                        sideButton(5)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .fixedSize(horizontal: false, vertical: true)
                if let owner = model.owner, owner.input.needsAccessibilityPermission
                    || owner.input.needsInputMonitoringPermission || owner.keyboardMirrorNeedsPermission {
                    let input = owner.input
                    Rectangle().fill(rule).frame(height: 1)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("系统权限").font(.system(size: 16, weight: .semibold))
                        if input.needsAccessibilityPermission {
                            permissionRow("已开启的鼠标或快捷键功能需要辅助功能权限", button: "打开辅助功能设置") {
                                input.openPrivacy()
                            }
                        }
                        if input.needsInputMonitoringPermission || owner.keyboardMirrorNeedsPermission {
                            permissionRow("键盘功能需要输入监控权限", button: "打开输入监控设置") {
                                input.openInputMonitoring()
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(paper)
    }

    private func applyKeyboardMapping(_ enabled: Bool) {
        model.feedback = model.owner?.input.applyExternalKeyMapping(enabled)
        model.refresh()
    }

    private func inputSwitch(_ name: String, detail: String? = nil,
                             value: @escaping (InputTweaks) -> Bool,
                             set: @escaping (InputTweaks, Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { model.owner.map { value($0.input) } ?? false }, set: { enabled in
            if let input = model.owner?.input { set(input, enabled) }
            model.refresh()
        })) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 13, weight: .medium))
                if let detail { Text(detail).font(.caption).foregroundColor(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .frame(minHeight: 31)
    }

    private func sideButton(_ n: Int) -> some View {
        Picker("侧键 \(n)", selection: Binding(get: { model.owner?.input.side(n) ?? .none }, set: {
            model.owner?.input.setSide(n, $0)
            model.refresh()
        })) {
            ForEach(InputTweaks.SideAction.allCases, id: \.self) { value in
                Text(value.title).tag(value)
            }
        }
        .frame(minHeight: 31)
    }

    private func permissionRow(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(text).foregroundColor(.secondary)
            Spacer()
            Button(button, action: action)
        }
    }

    private var settingsPage: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 13) {
                    Label("桌面摆放", systemImage: "rectangle.on.rectangle")
                        .font(.system(size: 19, weight: .semibold))
                    Picker("大小", selection: Binding(get: { model.owner?.panelSize ?? 100 }, set: {
                        model.owner?.panelSetSize($0)
                        model.refresh()
                    })) {
                        ForEach([70,85,100,125,150], id: \.self) { Text("\($0)%").tag($0) }
                    }
                    Picker("位置", selection: Binding(get: { model.owner?.panelPlacement ?? "top" }, set: {
                        model.owner?.panelSetPlacement($0)
                        model.refresh()
                    })) {
                        Text("总在最前").tag("top")
                        Text("不置顶").tag("behind")
                        Text("藏在角落").tag("corner")
                    }
                    HStack(spacing: 16) {
                        visibility("谷谷", id: "gugu")
                        visibility("团团", id: "tuantuan")
                    }
                    Button("把两只猫叫回右下角") { model.owner?.resetPositions(); model.refresh() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 13) {
                    Label("活动与互动", systemImage: "sparkle").font(.system(size: 19, weight: .semibold))
                    ForEach(PanelOption.allCases, id: \.self) { option in
                        Toggle(isOn: Binding(get: { model.owner?.panelOption(option) ?? false }, set: {
                            model.owner?.panelSetOption(option, $0)
                            model.refresh()
                        })) {
                            Text(option.title).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .toggleStyle(.switch)
                    }
                    Button(model.owner?.panelPaused == true ? "继续活动" : "暂停活动") {
                        model.owner?.togglePause()
                        model.refresh()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(24)
        }
        .background(paper)
    }

    private func visibility(_ name: String, id: String) -> some View {
        Toggle("显示\(name)", isOn: Binding(get: { model.owner?.panelCatVisible(id) ?? false }, set: {
            model.owner?.panelSetCatVisible(id, $0)
            model.refresh()
        }))
        .toggleStyle(.checkbox)
    }
}
