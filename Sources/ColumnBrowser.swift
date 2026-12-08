import AppKit

@MainActor
final class ColumnBrowser: NSView {
    private weak var browser: Browser?
    private let scroll = NSScrollView()
    private let document = NSView()
    private let details = NSStackView()
    private let previewIcon = NSImageView()
    private let previewName = NSTextField(labelWithString: "")
    private let previewPath = NSTextField(wrappingLabelWithString: "")
    private let previewState = NSTextField(labelWithString: "")
    private var panes: [CategoryColumn] = []
    private var updating = false
    private var autoScrollRight = false
    private var activeColumn: Location?
    private var previousLocation: Location?

    init(browser: Browser) {
        self.browser = browser
        super.init(frame: .zero)
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = document
        details.orientation = .vertical
        details.alignment = .centerX
        details.spacing = 9
        previewIcon.imageScaling = .scaleProportionallyUpOrDown
        previewIcon.widthAnchor.constraint(equalToConstant: 45).isActive = true
        previewIcon.heightAnchor.constraint(equalToConstant: 45).isActive = true
        previewName.font = .systemFont(ofSize: 14, weight: .semibold)
        previewName.lineBreakMode = .byTruncatingMiddle
        previewPath.font = .systemFont(ofSize: 11)
        previewPath.alignment = .center
        previewPath.textColor = .secondaryLabelColor
        previewPath.maximumNumberOfLines = 3
        previewPath.lineBreakMode = .byTruncatingMiddle
        previewPath.preferredMaxLayoutWidth = 180
        previewState.font = .systemFont(ofSize: 11)
        previewState.textColor = .systemOrange
        [previewIcon, previewName, previewPath, previewState].forEach(details.addArrangedSubview)
        details.isHidden = true
        document.addSubview(details)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        setAccessibilityLabel("分栏视图")
        registerForDraggedTypes([itemType, .fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let content = scroll.contentSize
        let columnWidth: CGFloat = 296
        let paneWidth = CGFloat(panes.count) * columnWidth
        let totalWidth = max(content.width, paneWidth + (details.isHidden ? 0 : 230))
        document.setFrameSize(NSSize(width: totalWidth, height: content.height))
        var x: CGFloat = 0
        for pane in panes {
            pane.frame = NSRect(x: x, y: 0, width: columnWidth, height: content.height)
            x += columnWidth
        }
        details.frame = NSRect(x: paneWidth + 22, y: max(0, content.height - 171), width: 185, height: 133)
        if autoScrollRight {
            autoScrollRight = false
            scroll.contentView.scroll(to: NSPoint(x: max(0, totalWidth - content.width), y: 0))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    func refresh() {
        guard let browser else { return }
        let location = browser.location
        let hasQuery = !browser.search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hierarchy = location.folder.map { browser.data.lineage($0).map { Location.folder($0.id) } } ?? []
        let contexts = hasQuery ? [location] : hierarchy.isEmpty ? [location] : [.root] + hierarchy
        let previousCount = panes.count
        let locationChanged = previousLocation != location
        previousLocation = location
        if locationChanged || !contexts.contains(activeColumn ?? .root) { activeColumn = location }
        if locationChanged || previousCount != contexts.count { autoScrollRight = true }
        updating = true
        defer { updating = false }

        while panes.count > contexts.count { panes.removeLast().removeFromSuperview() }
        while panes.count < contexts.count {
            let pane = CategoryColumn(owner: self)
            document.addSubview(pane)
            panes.append(pane)
        }

        for (index, context) in contexts.enumerated() {
            let pane = panes[index]
            let next = index + 1 < contexts.count ? contexts[index + 1].folder : nil
            let ids = context == location ? browser.rows : browser.browseRows(in: context, query: "")
            let isActive = context == activeColumn
            let selected = isActive ? Set(ids.filter(browser.nonListSelection.contains)) : []
            pane.configure(location: context, title: hasQuery ? "搜索结果" : browser.label(context),
                           ids: ids, selection: selected.isEmpty ? Set([next].compactMap { $0 }) : selected,
                           browser: browser, hasQuery: hasQuery)
        }
        displayPreview(browser.nonListSelection, with: browser)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    private func displayPreview(_ ids: Set<UUID>, with browser: Browser) {
        guard ids.count == 1, let id = ids.first, let entry = browser.entries[id] else {
            details.isHidden = true
            return
        }
        let state = browser.shelf.statuses[id] ?? .checking
        let unavailable = state != .ready && state != .checking
        previewIcon.image = unavailable ? symbol("exclamationmark.triangle") : browser.apps.icon(for: entry)
        previewIcon.contentTintColor = unavailable ? .systemOrange : nil
        previewName.stringValue = entry.name
        previewPath.stringValue = (entry.path as NSString).abbreviatingWithTildeInPath
        previewPath.toolTip = entry.path
        previewState.stringValue = unavailable ? state.rawValue : ""
        previewState.isHidden = !unavailable
        details.isHidden = false
    }

    func focus() {
        guard let pane = panes.first(where: { $0.location == activeColumn }) ?? panes.last else { return }
        window?.makeFirstResponder(pane.table)
    }

    func renameAnchor(for id: UUID) -> (NSView, NSRect)? {
        guard let pane = panes.last(where: { $0.ids.contains(id) }), let row = pane.ids.firstIndex(of: id) else { return nil }
        activeColumn = pane.location
        select([id], in: pane)
        document.scrollToVisible(pane.frame)
        pane.table.scrollRowToVisible(row)
        pane.table.layoutSubtreeIfNeeded()
        guard let cell = pane.table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView,
              let title = cell.textField else { return nil }
        return (title, title.bounds)
    }

    fileprivate func select(_ ids: Set<UUID>, in pane: CategoryColumn) {
        guard let browser else { return }
        activeColumn = pane.location
        browser.nonListSelection = ids
        updating = true
        pane.table.selectRowIndexes(IndexSet(pane.ids.indices.filter { ids.contains(pane.ids[$0]) }), byExtendingSelection: false)
        updating = false
        displayPreview(ids, with: browser)
        autoScrollRight = !details.isHidden
        needsLayout = true
        browser.updateStatus()
    }

    fileprivate func didSelect(in pane: CategoryColumn) {
        guard !updating, pane.table.window?.firstResponder === pane.table else { return }
        select(pane.selectedIDs, in: pane)
    }

    fileprivate func enter(_ id: UUID, from pane: CategoryColumn) {
        guard let browser else { return }
        if browser.nodes[id] != nil {
            browser.go(.folder(id))
            activeColumn = pane.location
            if pane.ids.contains(id) { select([id], in: pane) }
            window?.makeFirstResponder(pane.table)
        } else { browser.open(id) }
    }

    fileprivate func activate(_ id: UUID, in pane: CategoryColumn, openProject: Bool) {
        guard let browser else { return }
        if browser.nodes[id] != nil {
            enter(id, from: pane)
            return
        }
        browser.go(pane.location)
        select([id], in: pane)
        if openProject { browser.open(id) }
    }

    fileprivate func handleKey(_ event: NSEvent, in pane: CategoryColumn) -> Bool {
        guard let browser, event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty else { return false }
        switch event.keyCode {
        case 36:
            browser.renameSelected()
        case 123:
            guard let index = panes.firstIndex(where: { $0 === pane }), index > 0 else { return true }
            let parentPane = panes[index - 1]
            select(parentPane.selectedIDs, in: parentPane)
            parentPane.table.window?.makeFirstResponder(parentPane.table)
        case 124:
            if pane.selectedIDs.count == 1, let id = pane.selectedIDs.first, browser.nodes[id] != nil {
                enter(id, from: pane)
                if let next = panes.last, next !== pane {
                    select([], in: next)
                    focus()
                }
            }
        default: return false
        }
        return true
    }

    /// Finds the destination under a pointer in the column browser.
    func dropTarget(at point: NSPoint, ids: Set<UUID>) -> (Location, UUID?, NSRect, Bool)? {
        let inDocument = document.convert(point, from: self)
        guard bounds.contains(point), let browser else { return nil }
        guard let pane = panes.first(where: { $0.frame.contains(inDocument) }) else {
            return (browser.location, nil, bounds, false)
        }
        let local = pane.table.convert(point, from: self)
        guard pane.table.visibleRect.contains(local) else { return nil }
        return pane.target(at: local, localDrag: !ids.isEmpty).map { dest in
            (dest.location, dest.anchor, convert(dest.marker, from: pane.table), dest.isInsertion)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let browser, let target = dropTarget(at: convert(sender.draggingLocation, from: nil),
                                                   ids: draggedIDs(sender.draggingPasteboard)) else { return [] }
        return browser.canDrop(sender.draggingPasteboard, target.0, before: target.1)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let target = dropTarget(at: convert(sender.draggingLocation, from: nil),
                                      ids: draggedIDs(sender.draggingPasteboard)) else { return false }
        return browser?.receiveDrop(sender.draggingPasteboard, target.0, before: target.1) ?? false
    }

    override func menu(for event: NSEvent) -> NSMenu? { browser?.blankMenu() }
}

@MainActor
private final class ColumnDivider: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSBezierPath(rect: bounds).fill()
    }
}

@MainActor
private final class CategoryColumn: NSView, NSTableViewDataSource, NSTableViewDelegate {
    weak var owner: ColumnBrowser?
    weak var browser: Browser?
    let table = ColumnTable()
    private let title = NSTextField(labelWithString: "")
    private let divider = ColumnDivider()
    private let empty = NSTextField(labelWithString: "")
    var ids: [UUID] = []
    var location = Location.root
    var hasQuery = false
    var selectedIDs: Set<UUID> { Set(table.selectedRowIndexes.compactMap { ids.indices.contains($0) ? ids[$0] : nil }) }

    init(owner: ColumnBrowser) {
        self.owner = owner
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 11, weight: .semibold)
        title.textColor = .secondaryLabelColor
        title.lineBreakMode = .byTruncatingMiddle
        empty.textColor = .tertiaryLabelColor
        empty.font = .systemFont(ofSize: 11)
        empty.alignment = .center
        let scroll = NSScrollView()
        scroll.autohidesScrollers = true
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        table.pane = self
        table.delegate = self
        table.dataSource = self
        table.style = .fullWidth
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.rowHeight = 34
        table.headerView = nil
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("column-entry")))
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.registerForDraggedTypes([itemType, .fileURL])
        scroll.documentView = table

        for component in [title, scroll, divider, empty] {
            component.translatesAutoresizingMaskIntoConstraints = false
            addSubview(component)
        }
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            scroll.topAnchor.constraint(equalTo: topAnchor, constant: 29),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1),
            divider.topAnchor.constraint(equalTo: topAnchor),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(location: Location, title: String, ids: [UUID], selection: Set<UUID>, browser: Browser, hasQuery: Bool) {
        self.title.stringValue = title
        self.location = location
        self.browser = browser
        self.ids = ids
        self.hasQuery = hasQuery
        empty.stringValue = hasQuery ? "没有匹配项" : "此处为空"
        empty.isHidden = !ids.isEmpty
        table.setAccessibilityLabel(title)
        table.reloadData()
        table.selectRowIndexes(IndexSet(ids.indices.filter { selection.contains(ids[$0]) }), byExtendingSelection: false)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { ids.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let browser, ids.indices.contains(row) else { return nil }
        let id = ids[row]
        let entry = browser.entries[id]
        let icon = NSImageView()
        icon.imageScaling = .scaleProportionallyDown
        let name = NSTextField(labelWithString: browser.name(id))
        name.font = .systemFont(ofSize: 13)
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.toolTip = name.stringValue

        let cell = NSTableCellView()
        cell.textField = name
        cell.imageView = icon
        for view in [icon, name] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 10),
            icon.widthAnchor.constraint(equalToConstant: 23),
            icon.heightAnchor.constraint(equalToConstant: 23),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 7),
            name.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])

        if let entry {
            let state = browser.shelf.statuses[id] ?? .checking
            let unavailable = state != .ready && state != .checking
            icon.image = unavailable ? symbol("exclamationmark.triangle") : browser.apps.icon(for: entry)
            icon.contentTintColor = unavailable ? .systemOrange : nil
            cell.toolTip = unavailable ? state.rawValue + " · " + entry.path : entry.path
            let control = browser.apps.actionButton(for: entry) { [weak browser] message in browser?.notify(message) }
            control.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(control)
            NSLayoutConstraint.activate([
                name.trailingAnchor.constraint(equalTo: control.leadingAnchor, constant: -9),
                control.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
                control.widthAnchor.constraint(equalToConstant: 43),
                control.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        } else {
            icon.image = browser.categoryIcon(id, size: 23)
            let arrow = NSImageView(image: symbol("chevron.right") ?? NSImage())
            arrow.contentTintColor = .tertiaryLabelColor
            arrow.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(arrow)
            NSLayoutConstraint.activate([
                arrow.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -11),
                arrow.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                arrow.widthAnchor.constraint(equalToConstant: 10),
                name.trailingAnchor.constraint(equalTo: arrow.leadingAnchor, constant: -7)
            ])
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { owner?.didSelect(in: self) }

    struct DropDestination {
        let location: Location
        let anchor: UUID?
        let marker: NSRect
        let isInsertion: Bool
    }

    func target(at point: NSPoint, localDrag: Bool) -> DropDestination? {
        guard let browser else { return nil }
        let row = table.row(at: point)
        let direct = !hasQuery
        let insertion = localDrag && direct && browser.sortMode == .manual
        if ids.indices.contains(row) {
            let id = ids[row]
            let frame = table.rect(ofRow: row)
            let fraction = (point.y - frame.minY) / frame.height
            if browser.nodes[id] != nil && (!insertion || (0.23..<0.77).contains(fraction)) {
                return DropDestination(location: .folder(id), anchor: nil, marker: frame, isInsertion: false)
            }
            if insertion {
                let before = fraction < 0.5
                let index = row + (before ? 0 : 1)
                var marker = frame
                marker.origin.y = before ? frame.minY : frame.maxY - 2
                marker.size.height = 2
                return DropDestination(location: location, anchor: ids.indices.contains(index) ? ids[index] : nil, marker: marker, isInsertion: true)
            }
            if localDrag { return nil }
        }
        if localDrag && hasQuery { return nil }
        return DropDestination(location: location, anchor: nil, marker: table.visibleRect, isInsertion: false)
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard let browser, let dest = target(at: table.convert(info.draggingLocation, from: nil),
                                              localDrag: !draggedIDs(info.draggingPasteboard).isEmpty) else { return [] }
        if let folder = dest.location.folder, dest.location != location, let index = ids.firstIndex(of: folder) {
            table.setDropRow(index, dropOperation: .on)
        } else if dest.isInsertion {
            table.setDropRow(dest.anchor.flatMap { ids.firstIndex(of: $0) } ?? ids.count, dropOperation: .above)
        } else { table.setDropRow(-1, dropOperation: .on) }
        return browser.canDrop(info.draggingPasteboard, dest.location, before: dest.anchor)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation operation: NSTableView.DropOperation) -> Bool {
        let board = info.draggingPasteboard
        guard let dest = target(at: table.convert(info.draggingLocation, from: nil),
                                localDrag: !draggedIDs(board).isEmpty) else { return false }
        return browser?.receiveDrop(board, dest.location, before: dest.anchor) ?? false
    }
}

@MainActor
private final class ColumnTable: NSTableView {
    weak var pane: CategoryColumn?
    private var mouseRow: Int?
    private var mouseDownEvent: NSEvent?
    private var anchor: Int?
    private var suppressOpen = false
    private var marquee: NSRect?
    private var previousSelection = Set<UUID>()

    override func mouseDown(with event: NSEvent) {
        guard let pane else { return }
        window?.makeFirstResponder(self)
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        mouseRow = pane.ids.indices.contains(row) ? row : nil
        mouseDownEvent = event
        previousSelection = pane.selectedIDs
        suppressOpen = !event.modifierFlags.intersection([.shift, .command, .control]).isEmpty
        guard let row = mouseRow else {
            if !event.modifierFlags.contains(.command) { pane.owner?.select([], in: pane) }
            return
        }
        if event.modifierFlags.contains(.shift), let anchor, pane.ids.indices.contains(anchor) {
            pane.owner?.select(Set(pane.ids[min(anchor, row)...max(anchor, row)]), in: pane)
        } else if event.modifierFlags.contains(.command) {
            var ids = pane.selectedIDs
            let id = pane.ids[row]
            if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
            pane.owner?.select(ids, in: pane)
            anchor = row
        } else if !selectedRowIndexes.contains(row) {
            pane.owner?.select([pane.ids[row]], in: pane)
            anchor = row
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            mouseDownEvent = nil
            mouseRow = nil
            marquee = nil
            needsDisplay = true
        }
        guard !suppressOpen, let pane, let index = mouseRow, pane.ids.indices.contains(index),
              row(at: convert(event.locationInWindow, from: nil)) == index else { return }
        pane.owner?.activate(pane.ids[index], in: pane, openProject: event.clickCount == 2)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pane, let down = mouseDownEvent else { return }
        if mouseRow == nil {
            _ = autoscroll(with: event)
            let from = convert(down.locationInWindow, from: nil)
            let to = convert(event.locationInWindow, from: nil)
            let box = NSRect(x: min(from.x, to.x), y: min(from.y, to.y), width: max(1, abs(from.x - to.x)), height: max(1, abs(from.y - to.y)))
            let range = rows(in: box)
            var hits = Set(pane.ids.indices.filter { NSLocationInRange($0, range) }.map { pane.ids[$0] })
            if down.modifierFlags.contains(.command) { hits.formUnion(previousSelection) }
            pane.owner?.select(hits, in: pane)
            marquee = box
            needsDisplay = true
            return
        }
        guard let browser = pane.browser,
              hypot(down.locationInWindow.x - event.locationInWindow.x, down.locationInWindow.y - event.locationInWindow.y) > 3 else { return }
        mouseDownEvent = nil
        mouseRow = nil
        let items = selectedRowIndexes.compactMap { row -> NSDraggingItem? in
            guard pane.ids.indices.contains(row) else { return nil }
            let id = pane.ids[row]
            let item = NSDraggingItem(pasteboardWriter: dragItem(id))
            let rowRect = rect(ofRow: row)
            let icon = browser.entries[id].map(browser.apps.icon(for:)) ?? browser.categoryIcon(id, size: 23)
            item.setDraggingFrame(NSRect(x: rowRect.minX + 9, y: rowRect.midY - 11.5, width: 23, height: 23), contents: icon)
            return item
        }
        if !items.isEmpty {
            let session = beginDraggingSession(with: items, event: event, source: self)
            session.draggingFormation = .pile
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let marquee else { return }
        NSColor.selectedContentBackgroundColor.withAlphaComponent(0.14).setFill()
        marquee.fill()
        NSColor.selectedContentBackgroundColor.setStroke()
        NSBezierPath(rect: marquee).stroke()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let pane, let browser = pane.browser else { return nil }
        let index = row(at: convert(event.locationInWindow, from: nil))
        guard pane.ids.indices.contains(index) else { return browser.blankMenu() }
        if !selectedRowIndexes.contains(index) { pane.owner?.select([pane.ids[index]], in: pane) }
        return browser.actions(for: pane.selectedIDs)
    }

    override func keyDown(with event: NSEvent) {
        if let pane, pane.owner?.handleKey(event, in: pane) == true { return }
        super.keyDown(with: event)
    }
}
