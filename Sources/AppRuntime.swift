import AppKit
import Combine

enum AppRunState: Equatable {
    case stopped, launching, running, quitting, unavailable

    var title: String {
        switch self {
        case .stopped: return "启动"
        case .launching: return "启动中…"
        case .running: return "退出"
        case .quitting: return "退出中…"
        case .unavailable: return "不可用"
        }
    }

    var symbolName: String? {
        switch self {
        case .stopped: return "play.fill"
        case .running: return "stop.fill"
        case .unavailable: return "minus"
        case .launching, .quitting: return nil
        }
    }

    var sortRank: Int {
        switch self {
        case .running: return 0
        case .launching, .quitting: return 1
        case .stopped: return 2
        case .unavailable: return 3
        }
    }

    var tint: NSColor {
        switch self {
        case .stopped, .launching: return .systemBlue
        case .running: return .systemGreen
        case .quitting: return .systemOrange
        case .unavailable: return .secondaryLabelColor
        }
    }

    var description: String {
        switch self {
        case .stopped: return "未运行"
        case .launching: return "正在启动"
        case .running: return "正在运行"
        case .quitting: return "正在退出"
        case .unavailable: return "应用不可用"
        }
    }
}

@MainActor
final class AppRuntime {
    private struct Pending {
        let token: UUID
        let state: AppRunState
        let targets: [NSRunningApplication]
    }

    let activityChanged = PassthroughSubject<Void, Never>()
    private var activitySnapshot: [String: AppRunState] = [:]
    private let workspace = NSWorkspace.shared
    private let buttons = NSHashTable<AppRunButton>.weakObjects()
    private var observation: NSKeyValueObservation?
    private var running: [String: [NSRunningApplication]] = [:]
    private var launched: [String: NSRunningApplication] = [:]
    private var pending: [String: Pending] = [:]
    private var icons: [String: NSImage] = [:]
    private let ownPath = AppCatalog.canonicalURL(Bundle.main.bundleURL).path

    init() {
        refresh()
        // KVO includes menu-bar and background applications in addition to Dock apps.
        observation = workspace.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    func state(for entry: Entry) -> AppRunState {
        state(at: canonicalURL(entry).path)
    }

    func icon(for entry: Entry) -> NSImage {
        let path = canonicalURL(entry).path
        if let cached = icons[path] { return cached }
        let image = workspace.icon(forFile: path)
        if FileManager.default.fileExists(atPath: path) { icons[path] = image }
        return image
    }

    func actionButton(for entry: Entry, report: @escaping (String) -> Void) -> NSButton {
        let button = AppRunButton(entry: entry) { [weak self] in self?.toggle(entry, report: report) }
        buttons.add(button)
        button.update(state(for: entry))
        return button
    }

    func open(_ entry: Entry, report: @escaping (String) -> Void) {
        refresh()
        let url = canonicalURL(entry)
        if let app = liveInstances(at: url.path).first, pending[url.path] == nil {
            if app.activate(options: []) { return }
        }
        if pending[url.path] != nil { return }
        launch(entry, url: url, report: report)
    }

    func toggle(_ entry: Entry, report: @escaping (String) -> Void) {
        refresh()
        let url = canonicalURL(entry)
        switch state(at: url.path) {
        case .stopped: launch(entry, url: url, report: report)
        case .running: quit(entry, at: url.path, report: report)
        case .unavailable: report("无法找到或打开「" + entry.name + "」。请核对应用位置。")
        case .launching, .quitting: break
        }
    }

    private func canonicalURL(_ entry: Entry) -> URL {
        AppCatalog.canonicalURL(URL(fileURLWithPath: entry.path, isDirectory: true))
    }

    private func isApplication(_ path: String) -> Bool {
        AppCatalog.isApplication(URL(fileURLWithPath: path, isDirectory: true))
    }

    private func liveInstances(at path: String) -> [NSRunningApplication] {
        let instances = (running[path] ?? []).filter { !$0.isTerminated }
        if let process = launched[path], !process.isTerminated, !instances.contains(process) {
            return instances + [process]
        }
        return instances
    }

    private func state(at path: String) -> AppRunState {
        if path == ownPath { return .unavailable }
        if let activity = pending[path] { return activity.state }
        if !liveInstances(at: path).isEmpty { return .running }
        return isApplication(path) ? .stopped : .unavailable
    }

    private func launch(_ entry: Entry, url: URL, report: @escaping (String) -> Void) {
        let path = url.path
        guard path != ownPath, isApplication(path) else {
            report("无法启动「" + entry.name + "」。请核对应用位置。")
            return
        }
        let token = UUID()
        pending[path] = Pending(token: token, state: .launching, targets: [])
        updateButtons()
        let config = NSWorkspace.OpenConfiguration()
        config.allowsRunningApplicationSubstitution = false
        config.promptsUserIfNeeded = false
        workspace.openApplication(at: url, configuration: config) { [weak self] app, error in
            DispatchQueue.main.async {
                guard let self, self.pending[path]?.token == token else { return }
                self.pending.removeValue(forKey: path)
                let bundlePath = app?.bundleURL.map { AppCatalog.canonicalURL($0).path }
                if let app, bundlePath == path, !app.isTerminated {
                    self.launched[path] = app
                }
                self.refresh()
                if let error {
                    report("「" + entry.name + "」启动失败。\n" + error.localizedDescription)
                } else if app == nil {
                    report("系统未能启动「" + entry.name + "」。")
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 18) { [weak self] in
            guard let self, self.pending[path]?.token == token else { return }
            self.pending.removeValue(forKey: path)
            self.refresh()
            if self.liveInstances(at: path).isEmpty {
                report("暂未检测到「" + entry.name + "」启动。请查看是否有系统提示。")
            }
        }
    }

    private func quit(_ entry: Entry, at path: String, report: @escaping (String) -> Void) {
        let targets = liveInstances(at: path).filter { $0 != NSRunningApplication.current }
        guard !targets.isEmpty else { refresh(); return }
        let token = UUID()
        pending[path] = Pending(token: token, state: .quitting, targets: targets)
        updateButtons()
        var requested = false
        for target in targets where !target.isTerminated {
            if target.terminate() { requested = true }
        }
        if !requested {
            pending.removeValue(forKey: path)
            refresh()
            if !liveInstances(at: path).isEmpty {
                report("无法请求「" + entry.name + "」退出。请在该应用中退出。")
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self] in
            guard let self, self.pending[path]?.token == token else { return }
            self.refresh()
            guard self.pending[path]?.token == token else { return }
            self.pending.removeValue(forKey: path)
            self.updateButtons()
            report("「" + entry.name + "」仍在运行。请在该应用中处理保存或退出提示。")
        }
    }

    private func refresh() {
        running = workspace.runningApplications.reduce(into: [:]) { result, app in
            guard !app.isTerminated, let bundleURL = app.bundleURL else { return }
            let path = AppCatalog.canonicalURL(bundleURL).path
            result[path, default: []].append(app)
        }
        launched = launched.filter { path, app in
            !app.isTerminated && !(running[path]?.contains(app) ?? false)
        }
        pending = pending.filter { _, activity in
            activity.state != .quitting || activity.targets.contains { !$0.isTerminated }
        }
        updateButtons()
    }

    private func updateButtons() {
        var states: [String: AppRunState] = [:]
        for button in buttons.allObjects {
            let path = canonicalURL(button.entry).path
            let current = states[path] ?? state(at: path)
            states[path] = current
            button.update(current)
        }

        var latest: [String: AppRunState] = [:]
        for path in running.keys where !liveInstances(at: path).isEmpty { latest[path] = .running }
        for (path, app) in launched where !app.isTerminated { latest[path] = .running }
        for (path, operation) in pending { latest[path] = operation.state }
        if latest != activitySnapshot {
            activitySnapshot = latest
            activityChanged.send()
        }
    }
}

@MainActor
private final class AppRunButton: NSButton {
    let entry: Entry
    private let performAction: () -> Void
    private let progress = NSProgressIndicator()
    private var current: AppRunState = .unavailable
    private var initialized = false
    private var tracker: NSTrackingArea?
    private var hovering = false

    init(entry: Entry, performAction: @escaping () -> Void) {
        self.entry = entry
        self.performAction = performAction
        super.init(frame: .zero)
        isBordered = false
        focusRingType = .none
        target = self
        action = #selector(performConfiguredAction)
        progress.style = .spinning
        progress.controlSize = .small
        progress.isIndeterminate = true
        progress.isDisplayedWhenStopped = false
        progress.setAccessibilityElement(false)
        addSubview(progress)
    }

    required init?(coder: NSCoder) { fatalError("AppRunButton requires an application entry") }

    override var intrinsicContentSize: NSSize { NSSize(width: 43, height: 27) }

    @objc private func performConfiguredAction() { performAction() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracker { removeTrackingArea(tracker) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracker = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        progress.frame = NSRect(x: bounds.midX - 7, y: bounds.midY - 7, width: 14, height: 14)
    }

    override func draw(_ dirtyRect: NSRect) {
        let tint = current.tint
        let rect = bounds.insetBy(dx: 3, dy: 2)
        let capsule = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        let emphasis: CGFloat = isHighlighted ? 0.28 : hovering && isEnabled ? 0.20 : 0.11
        tint.withAlphaComponent(current == .unavailable ? 0.08 : emphasis).setFill()
        capsule.fill()
        let focused = window?.firstResponder === self
        capsule.lineWidth = focused ? 1.5 : 0.75
        tint.withAlphaComponent(focused ? 0.85 : current == .running ? 0.46 : 0.25).setStroke()
        capsule.stroke()

        if let symbolName = current.symbolName,
           let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let style = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
                .applying(.init(paletteColors: [tint]))
            let glyph = symbol.withSymbolConfiguration(style) ?? symbol
            glyph.draw(at: NSPoint(x: round(rect.midX - glyph.size.width / 2),
                                   y: round(rect.midY - glyph.size.height / 2)),
                       from: .zero, operation: .sourceOver, fraction: 1)
        }
    }

    func update(_ state: AppRunState) {
        guard !initialized || current != state else { return }
        initialized = true
        current = state
        title = state.title
        isEnabled = state == .stopped || state == .running
        if state == .launching || state == .quitting { progress.startAnimation(nil) }
        else { progress.stopAnimation(nil) }
        let description = entry.name + "：" + state.description
        setAccessibilityLabel(isEnabled ? state.title + entry.name : description)
        setAccessibilityHelp(description)
        toolTip = isEnabled ? description + " · 点击" + state.title : description
        needsDisplay = true
    }
}
