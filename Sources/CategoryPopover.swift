import AppKit

@MainActor
final class CategoryPopover: NSViewController {
    private enum Item: Equatable {
        case category(Group)
        case application(Entry, Availability?)
    }

    private let width: CGFloat = 340
    private let headerHeight: CGFloat = 58
    private let rowHeight: CGFloat = 39
    private let rowInset: CGFloat = 8
    private let maximumVisibleRows = 7

    private weak var browser: Browser?
    private let originID: UUID
    private let openCategory: (UUID) -> Void
    private let close: () -> Void
    private var trail: [UUID]
    private var rendered: [Item]?
    private let categoryImage = NSImageView()
    private let heading = NSTextField(labelWithString: "")
    private let countLabel = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let rowsView = CategoryPopoverRows()
    private var scrollHeight: NSLayoutConstraint?
    private lazy var backButton = iconButton("chevron.left", label: "返回上一级") { [weak self] in
        self?.goBack()
    }

    init(browser: Browser, categoryID: UUID, openCategory: @escaping (UUID) -> Void, close: @escaping () -> Void) {
        self.browser = browser
        originID = categoryID
        trail = [categoryID]
        self.openCategory = openCategory
        self.close = close
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = NSSize(width: width, height: headerHeight + rowHeight + 2 * rowInset)
    }

    required init?(coder: NSCoder) { fatalError("CategoryPopover requires a category and browser") }

    override func loadView() {
        let root = NSView(frame: NSRect(origin: .zero, size: preferredContentSize))
        view = root
        root.setAccessibilityLabel("分类浮窗")

        let header = makeHeader()
        let separator = NSBox()
        separator.boxType = .separator
        scroll.documentView = rowsView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        for element in [header, separator, scroll] {
            element.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(element)
        }
        let height = scroll.heightAnchor.constraint(equalToConstant: rowHeight + 2 * rowInset)
        scrollHeight = height
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            header.heightAnchor.constraint(equalToConstant: headerHeight),
            separator.topAnchor.constraint(equalTo: header.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            separator.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: separator.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            height
        ])
        refresh()
    }

    func refresh() {
        guard isViewLoaded, let browser else { return }
        guard browser.nodes[originID] != nil else { close(); return }

        // A category can move or be removed while the popover is open.
        while trail.count > 1, let current = trail.last, let parent = trail.dropLast().last,
              browser.nodes[current]?.parent != parent {
            trail.removeLast()
            rendered = nil
        }
        let current = trail.last ?? originID
        let items = browser.browseRows(in: .folder(current)).compactMap { id -> Item? in
            if let category = browser.nodes[id] { return .category(category) }
            if let entry = browser.entries[id] { return .application(entry, browser.shelf.statuses[id]) }
            return nil
        }

        let name = browser.name(current)
        heading.stringValue = name
        heading.toolTip = name
        categoryImage.image = browser.categoryIcon(current, size: 30)
        countLabel.stringValue = "\(items.count) 项"
        backButton.isHidden = trail.count == 1
        guard rendered != items else { return }
        let offset = rendered == nil ? 0 : scroll.contentView.bounds.minY
        rendered = items
        render(items, offset: offset)
    }

    private func makeHeader() -> NSStackView {
        heading.font = .systemFont(ofSize: 15, weight: .semibold)
        heading.lineBreakMode = .byTruncatingTail
        countLabel.font = .systemFont(ofSize: 11)
        countLabel.textColor = .secondaryLabelColor
        categoryImage.imageScaling = .scaleProportionallyUpOrDown
        categoryImage.setAccessibilityElement(false)

        let labels = NSStackView(views: [heading, countLabel])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 1
        labels.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let expand = iconButton("arrow.up.right.square", label: "在主窗口中打开分类") { [weak self] in
            guard let self, let id = self.trail.last else { return }
            self.openCategory(id)
        }
        let dismiss = iconButton("xmark", label: "关闭浮窗") { [weak self] in self?.close() }
        dismiss.keyEquivalent = "\u{1b}"
        dismiss.keyEquivalentModifierMask = []

        let header = NSStackView()
        header.alignment = .centerY
        header.spacing = 8
        header.addView(backButton, in: .leading)
        header.addView(categoryImage, in: .leading)
        header.addView(labels, in: .leading)
        header.addView(expand, in: .trailing)
        header.addView(dismiss, in: .trailing)
        NSLayoutConstraint.activate([
            categoryImage.widthAnchor.constraint(equalToConstant: 30),
            categoryImage.heightAnchor.constraint(equalToConstant: 30)
        ])
        return header
    }

    private func iconButton(_ icon: String, label: String, invoke: @escaping () -> Void) -> CategoryPopoverButton {
        let button = CategoryPopoverButton(title: "", image: symbol(icon), invoke: invoke)
        button.bezelStyle = .texturedRounded
        button.imagePosition = .imageOnly
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.widthAnchor.constraint(equalToConstant: 27).isActive = true
        button.heightAnchor.constraint(equalToConstant: 25).isActive = true
        return button
    }

    private func render(_ items: [Item], offset: CGFloat) {
        rowsView.subviews.forEach { $0.removeFromSuperview() }
        let count = max(1, items.count)
        let viewportHeight = CGFloat(min(count, maximumVisibleRows)) * rowHeight + 2 * rowInset
        scrollHeight?.constant = viewportHeight
        preferredContentSize = NSSize(width: width, height: headerHeight + 1 + viewportHeight)

        rowsView.frame.size = NSSize(width: width, height: CGFloat(count) * rowHeight + 2 * rowInset)
        if items.isEmpty {
            let empty = NSTextField(labelWithString: "此分类暂无应用")
            empty.alignment = .center
            empty.textColor = .secondaryLabelColor
            empty.frame = NSRect(x: 10, y: rowInset + 10, width: width - 20, height: 18)
            rowsView.addSubview(empty)
        }
        for (index, item) in items.enumerated() {
            let row = makeRow(item)
            // Leave room for the inner scrollbar, including when macOS uses legacy scrollers.
            row.frame = NSRect(x: 9, y: rowInset + CGFloat(index) * rowHeight, width: width - 32, height: rowHeight)
            rowsView.addSubview(row)
        }
        rowsView.autoresizingMask = [.width]
        scroll.contentView.scroll(to: NSPoint(x: 0, y: min(offset, max(0, rowsView.frame.height - viewportHeight))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func makeRow(_ item: Item) -> NSView {
        let row = NSView()
        let nameButton: CategoryPopoverButton
        let accessory: NSView?
        switch item {
        case .category(let category):
            let arrow = NSImageView(image: symbol("chevron.right") ?? NSImage())
            arrow.contentTintColor = .tertiaryLabelColor
            arrow.setAccessibilityElement(false)
            arrow.widthAnchor.constraint(equalToConstant: 10).isActive = true
            nameButton = CategoryPopoverButton(title: category.name, image: browser?.categoryIcon(category.id, size: 22)) { [weak self] in
                self?.enter(category.id)
            }
            accessory = arrow
        case .application(let entry, let availability):
            let image = browser?.apps.icon(for: entry).copy() as? NSImage
            image?.size = NSSize(width: 22, height: 22)
            nameButton = CategoryPopoverButton(title: entry.name, image: image) { [weak self] in
                self?.browser?.open(entry.id)
            }
            if let availability, availability != .ready && availability != .checking {
                nameButton.toolTip = availability.rawValue + " · " + entry.path
            } else {
                nameButton.toolTip = entry.path
            }
            accessory = browser?.apps.actionButton(for: entry) { [weak self] message in
                self?.close()
                self?.browser?.notify(message)
            }
            accessory?.widthAnchor.constraint(equalToConstant: 43).isActive = true
        }

        nameButton.alignment = .left
        nameButton.font = .systemFont(ofSize: 13)
        nameButton.isBordered = false
        nameButton.imagePosition = .imageLeading
        (nameButton.cell as? NSButtonCell)?.imageScaling = .scaleProportionallyDown
        nameButton.cell?.lineBreakMode = .byTruncatingTail
        nameButton.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(nameButton)
        NSLayoutConstraint.activate([
            nameButton.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 3),
            nameButton.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            nameButton.heightAnchor.constraint(equalToConstant: 30)
        ])
        if let accessory {
            accessory.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(accessory)
            NSLayoutConstraint.activate([
                accessory.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                accessory.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                nameButton.trailingAnchor.constraint(equalTo: accessory.leadingAnchor, constant: -7)
            ])
        } else {
            nameButton.trailingAnchor.constraint(equalTo: row.trailingAnchor).isActive = true
        }
        return row
    }

    private func enter(_ id: UUID) {
        guard browser?.nodes[id]?.parent == trail.last else { return }
        trail.append(id)
        rendered = nil
        refresh()
    }

    private func goBack() {
        guard trail.count > 1 else { return }
        trail.removeLast()
        rendered = nil
        refresh()
    }
}

@MainActor
private final class CategoryPopoverRows: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class CategoryPopoverButton: NSButton {
    private let invoke: () -> Void

    init(title: String, image: NSImage?, invoke: @escaping () -> Void) {
        self.invoke = invoke
        super.init(frame: .zero)
        self.title = title
        self.image = image
        target = self
        action = #selector(performConfiguredAction)
    }

    required init?(coder: NSCoder) { fatalError("CategoryPopoverButton requires an action") }

    @objc private func performConfiguredAction() { invoke() }
}
