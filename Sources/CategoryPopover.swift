import AppKit

@MainActor
final class CategoryPopover: NSViewController {
    private let maximumColumns = 5
    private let maximumVisibleRows = 4
    private let cellSize: CGFloat = 58
    private let iconSize: CGFloat = 48
    private let inset: CGFloat = 10

    private weak var browser: Browser?
    private let categoryID: UUID
    private let close: () -> Void
    private let scroll = NSScrollView()
    private let grid = CategoryPopoverGrid()
    private var rendered: [Entry] = []

    init(browser: Browser, categoryID: UUID, close: @escaping () -> Void) {
        self.browser = browser
        self.categoryID = categoryID
        self.close = close
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("CategoryPopover requires a category and browser") }

    override func loadView() {
        scroll.documentView = grid
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        view = scroll
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }

    func refresh() -> Bool {
        guard let browser, browser.nodes[categoryID] != nil else { return false }
        let apps = browser.browseRows(in: .folder(categoryID), includingDescendants: true)
            .compactMap { browser.entries[$0] }
        guard !apps.isEmpty else { return false }
        guard apps != rendered else { return true }
        rendered = apps
        render(apps, using: browser.apps)
        return true
    }

    private func render(_ entries: [Entry], using runtime: AppRuntime) {
        let offset = scroll.contentView.bounds.minY
        let columns = min(entries.count, maximumColumns)
        let rows = (entries.count + columns - 1) / columns
        let width = CGFloat(columns) * cellSize + 2 * inset
        let height = CGFloat(rows) * cellSize + 2 * inset
        let needsScrolling = rows > maximumVisibleRows
        let visibleHeight = needsScrolling ? CGFloat(maximumVisibleRows) * cellSize + inset : height
        scroll.hasVerticalScroller = needsScrolling
        grid.frame.size = NSSize(width: width, height: height)
        grid.subviews.forEach { $0.removeFromSuperview() }

        let iconInset = inset + (cellSize - iconSize) / 2
        for (index, entry) in entries.enumerated() {
            let icon = runtime.icon(for: entry).copy() as? NSImage
            icon?.size = NSSize(width: iconSize, height: iconSize)
            let button = CategoryAppIcon(name: entry.name, image: icon) { [weak self] in
                guard let self else { return }
                self.close()
                self.browser?.open(entry.id)
            }
            button.frame = NSRect(x: iconInset + CGFloat(index % columns) * cellSize,
                                  y: iconInset + CGFloat(index / columns) * cellSize,
                                  width: iconSize, height: iconSize)
            grid.addSubview(button)
        }

        preferredContentSize = NSSize(width: width, height: visibleHeight)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(offset, height - visibleHeight)))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
}

@MainActor
private final class CategoryPopoverGrid: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class CategoryAppIcon: NSButton {
    private let openApp: () -> Void

    init(name: String, image: NSImage?, open: @escaping () -> Void) {
        openApp = open
        super.init(frame: .zero)
        title = ""
        self.image = image
        imagePosition = .imageOnly
        isBordered = false
        (cell as? NSButtonCell)?.imageScaling = .scaleProportionallyDown
        setAccessibilityLabel(name)
        target = self
        action = #selector(activate)
    }

    required init?(coder: NSCoder) { fatalError("CategoryAppIcon requires an action") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func activate() { openApp() }
}
