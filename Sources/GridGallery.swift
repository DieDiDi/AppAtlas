import AppKit

/// The image grid and gallery share one tile canvas and the same library selection.
@MainActor
final class GridGallery: NSView, NSPopoverDelegate {
    private weak var browser: Browser?
    private let scroller = NSScrollView()
    private let canvas = TileCanvas()
    private let preview = NSView()
    private let divider = NSBox()
    private let hero = NSImageView()
    private let details = NSStackView()
    private let title = NSTextField(labelWithString: "")
    private let subtitle = NSTextField(labelWithString: "")
    private let previewDetails = NSStackView()
    private var previewAction: NSButton?
    private var previewEntry: Entry?
    private var shown: [UUID] = []
    private var focused: UUID?
    private var anchor: UUID?
    private var gallery = false
    private var previewID: UUID?
    private var categoryPopover: NSPopover?
    private var popoverCategoryID: UUID?
    private var tiles: [UUID: AtlasTile] = [:]
    private var press: Press?
    private var mark: DropMark?
    private var hoverSince: Date?
    private var lastLocation: Location?
    private let guide = TileDropGuide()
    private let marquee = TileDropGuide()

    private struct Press {
        var point: NSPoint
        let id: UUID?
        let flags: NSEvent.ModifierFlags
        let previous: Set<UUID>
        var moved = false
    }

    private struct DropMark {
        let location: Location
        let before: UUID?
        let view: NSView
        let rect: NSRect
        let insertion: Bool
        var previewItem: UUID?
    }

    init(browser: Browser) {
        self.browser = browser
        super.init(frame: .zero)
        scroller.drawsBackground = false
        scroller.autohidesScrollers = true
        scroller.documentView = canvas
        canvas.owner = self
        addSubview(scroller)
        addSubview(preview)
        divider.boxType = .separator
        addSubview(divider)
        registerForDraggedTypes([.fileURL, itemType])
        canvas.registerForDraggedTypes([.fileURL, itemType])
        configurePreview()
        setAccessibilityLabel("应用和分类")
    }

    required init?(coder: NSCoder) { fatalError("GridGallery is initialized with its browser") }

    private func configurePreview() {
        hero.imageScaling = .scaleProportionallyUpOrDown
        hero.setAccessibilityElement(false)
        preview.addSubview(hero)
        preview.addSubview(details)
        details.orientation = .vertical
        details.alignment = .leading
        details.spacing = 10
        details.addArrangedSubview(title)
        details.addArrangedSubview(subtitle)
        details.addArrangedSubview(previewDetails)
        title.font = .systemFont(ofSize: 26, weight: .semibold)
        title.maximumNumberOfLines = 2
        title.lineBreakMode = .byTruncatingTail
        subtitle.textColor = .secondaryLabelColor
        subtitle.maximumNumberOfLines = 2
        subtitle.lineBreakMode = .byTruncatingMiddle
        previewDetails.orientation = .vertical
        previewDetails.alignment = .leading
        previewDetails.spacing = 6
    }

    func refresh(gallery newMode: Bool) {
        guard let browser else { return }
        let reset = gallery != newMode || lastLocation != browser.location
        gallery = newMode
        lastLocation = browser.location
        scroller.hasVerticalScroller = !gallery
        scroller.hasHorizontalScroller = gallery
        let previous = Set(shown)
        shown = browser.rows
        let removed = previous.subtracting(shown)
        if let categoryID = popoverCategoryID {
            if reset || removed.contains(categoryID) || browser.nodes[categoryID] == nil {
                closeCategoryPopover()
            } else if let controller = categoryPopover?.contentViewController as? CategoryPopover, !controller.refresh() {
                closeCategoryPopover()
            }
        }
        for id in removed { tiles.removeValue(forKey: id)?.removeFromSuperview() }
        for id in shown where tiles[id] == nil {
            let tile = AtlasTile()
            tile.owner = self
            tile.id = id
            canvas.addSubview(tile)
            tiles[id] = tile
        }
        browser.nonListSelection.formIntersection(shown)
        if let id = focused, !shown.contains(id) { focused = nil }
        if gallery && browser.nonListSelection.isEmpty, (reset || previous.isEmpty), let first = shown.first {
            browser.nonListSelection = [first]
            focused = first
        }
        preview.isHidden = !gallery || shown.isEmpty
        divider.isHidden = preview.isHidden
        needsLayout = true
        updateSelectionAppearance(updateStatus: false)
        if reset { scroller.contentView.scroll(to: .zero) }
    }

    func focus() { window?.makeFirstResponder(canvas) }

    func renameAnchor(for id: UUID) -> (NSView, NSRect)? {
        guard let tile = tiles[id] else { return nil }
        setSelection([id], focus: id, scroll: true)
        layoutSubtreeIfNeeded()
        return (tile, tile.label.frame)
    }

    override func layout() {
        super.layout()
        let stripHeight: CGFloat = gallery ? min(128, bounds.height) : bounds.height
        scroller.frame = NSRect(x: 0, y: 0, width: bounds.width, height: stripHeight)
        divider.frame = NSRect(x: 0, y: stripHeight, width: bounds.width, height: 1)
        preview.frame = NSRect(x: 0, y: stripHeight + 1, width: bounds.width, height: max(0, bounds.height - stripHeight - 1))
        let gap: CGFloat = 10
        let margin: CGFloat = 14
        let width = scroller.contentSize.width
        if gallery {
            let tileWidth: CGFloat = 126
            canvas.frame.size = NSSize(width: max(width, 2 * margin + CGFloat(shown.count) * (tileWidth + gap)), height: scroller.contentSize.height)
            for (i, id) in shown.enumerated() {
                tiles[id]?.frame = NSRect(x: margin + CGFloat(i) * (tileWidth + gap), y: 8, width: tileWidth, height: max(94, scroller.contentSize.height - 16))
            }
        } else {
            let across = max(1, Int((width - 2 * margin + gap) / 154))
            let tileWidth = max(80, floor((width - 2 * margin - CGFloat(across - 1) * gap) / CGFloat(across)))
            let height: CGFloat = 128
            let rowCount = (shown.count + across - 1) / across
            canvas.frame.size = NSSize(width: width, height: max(scroller.contentSize.height, 2 * margin + CGFloat(rowCount) * (height + gap)))
            for (i, id) in shown.enumerated() {
                tiles[id]?.frame = NSRect(x: margin + CGFloat(i % across) * (tileWidth + gap), y: margin + CGFloat(i / across) * (height + gap),
                                          width: tileWidth, height: height)
            }
        }
        let panel = preview.bounds
        let heroSize = max(0, min(panel.width * 0.32, panel.height - 38, 205))
        let holderWidth = min(panel.width * 0.43, 300)
        hero.frame = NSRect(x: (holderWidth - heroSize) / 2, y: (panel.height - heroSize) / 2, width: heroSize, height: heroSize)
        let detailsWidth = max(80, panel.width - holderWidth - 26)
        title.preferredMaxLayoutWidth = detailsWidth
        subtitle.preferredMaxLayoutWidth = detailsWidth
        let detailsHeight = min(max(0, panel.height - 22), details.fittingSize.height)
        details.frame = NSRect(x: holderWidth, y: (panel.height - detailsHeight) / 2, width: detailsWidth, height: detailsHeight)
    }

    private func setSelection(_ ids: Set<UUID>, focus id: UUID?, scroll: Bool = false) {
        guard let browser else { return }
        browser.nonListSelection = ids
        focused = id
        updateSelectionAppearance(updateStatus: true)
        if scroll, let id, let tile = tiles[id] { canvas.scrollToVisible(tile.frame) }
    }

    private func artwork(_ id: UUID, size: CGFloat) -> NSImage? {
        guard let browser else { return nil }
        if browser.nodes[id] != nil { return browser.categoryIcon(id, size: size) }
        guard let entry = browser.entries[id] else { return nil }
        if let state = browser.shelf.statuses[id], state != .ready && state != .checking {
            let icon = symbol("exclamationmark.triangle")?.withSymbolConfiguration(.init(paletteColors: [.systemOrange]))
            return icon?.withSymbolConfiguration(.init(pointSize: size * 0.76, weight: .regular))
        }
        return browser.apps.icon(for: entry)
    }

    private func updateSelectionAppearance(updateStatus: Bool) {
        guard let browser else { return }
        for id in shown {
            guard let tile = tiles[id] else { continue }
            let isCategory = browser.nodes[id] != nil
            let isSelected = browser.nonListSelection.contains(id)
            tile.update(name: browser.name(id), image: artwork(id, size: gallery ? 45 : 62), entry: browser.entries[id],
                        isSelected: isSelected, isCategory: isCategory, gallery: gallery)
        }
        if gallery { updatePreview() }
        if updateStatus { browser.updateStatus() }
    }

    fileprivate func actionButton(for entry: Entry) -> NSButton? {
        guard let browser else { return nil }
        return browser.apps.actionButton(for: entry) { [weak browser] message in browser?.notify(message) }
    }

    private func setPreviewAction(for entry: Entry?) {
        guard previewEntry != entry else { return }
        previewEntry = entry
        if let previous = previewAction {
            details.removeArrangedSubview(previous)
            previous.removeFromSuperview()
        }
        previewAction = entry.flatMap(actionButton(for:))
        if let button = previewAction {
            details.addArrangedSubview(button)
            button.widthAnchor.constraint(equalToConstant: 43).isActive = true
        }
    }

    private func updatePreview() {
        guard let browser else { return }
        for detail in previewDetails.arrangedSubviews {
            previewDetails.removeArrangedSubview(detail)
            detail.removeFromSuperview()
        }
        guard let id = focused.flatMap({ browser.nonListSelection.contains($0) ? $0 : nil })
                ?? shown.first(where: browser.nonListSelection.contains) else {
            previewID = nil
            hero.image = nil
            title.stringValue = ""
            subtitle.stringValue = ""
            setPreviewAction(for: nil)
            return
        }
        previewID = id
        hero.image = artwork(id, size: 176)
        title.stringValue = browser.name(id)
        if let entry = browser.entries[id] {
            let state = browser.shelf.statuses[id] ?? .checking
            let available = state == .ready || state == .checking
            let path = (entry.path as NSString).abbreviatingWithTildeInPath
            subtitle.stringValue = available ? path : state.rawValue + "  ·  " + path
            if available, let bundle = Bundle(url: URL(fileURLWithPath: entry.path)) {
                let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString")
                    ?? bundle.object(forInfoDictionaryKey: "CFBundleVersion")
                if let version = version as? String, !version.isEmpty {
                    addPreviewRow("版本 " + version, image: symbol("info.circle"))
                }
                if let identifier = bundle.bundleIdentifier {
                    addPreviewRow(identifier, image: symbol("app"))
                }
            }
            setPreviewAction(for: entry)
        } else {
            setPreviewAction(for: nil)
            let children = browser.data.orderedIDs.filter { browser.entries[$0]?.group == id || browser.nodes[$0]?.parent == id }
            subtitle.stringValue = "\(children.count) 项"
            for child in children.prefix(4) {
                addPreviewRow(browser.name(child), image: artwork(child, size: 15))
            }
        }
        needsLayout = true
    }

    private func addPreviewRow(_ name: String, image: NSImage?) {
        let glyph = NSImageView()
        glyph.image = image
        glyph.imageScaling = .scaleProportionallyUpOrDown
        glyph.widthAnchor.constraint(equalToConstant: 15).isActive = true
        glyph.heightAnchor.constraint(equalToConstant: 15).isActive = true
        let text = NSTextField(labelWithString: name)
        text.font = .systemFont(ofSize: 12)
        text.lineBreakMode = .byTruncatingTail
        let row = NSStackView(views: [glyph, text])
        row.spacing = 7
        previewDetails.addArrangedSubview(row)
    }

    fileprivate func id(at point: NSPoint) -> UUID? {
        shown.first { tiles[$0]?.frame.contains(point) == true }
    }

    private func toggleCategoryPopover(for id: UUID) {
        guard !gallery, let browser, browser.nodes[id] != nil, let tile = tiles[id], tile.window != nil else { return }
        if popoverCategoryID == id, categoryPopover?.isShown == true {
            closeCategoryPopover()
            return
        }
        closeCategoryPopover()
        layoutSubtreeIfNeeded()
        tile.layoutSubtreeIfNeeded()

        let popover = NSPopover()
        let controller = CategoryPopover(
            browser: browser,
            categoryID: id,
            close: { [weak self] in self?.closeCategoryPopover() }
        )
        _ = controller.view
        guard controller.refresh() else { return }
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = controller
        popover.contentSize = controller.preferredContentSize
        categoryPopover = popover
        popoverCategoryID = id
        let anchor = NSRect(x: tile.bounds.midX - 12, y: tile.label.frame.maxY, width: 24, height: 4)
        popover.show(relativeTo: anchor, of: tile, preferredEdge: .maxY)
    }

    func closeCategoryPopover() {
        let popover = categoryPopover
        categoryPopover = nil
        popoverCategoryID = nil
        popover?.close()
    }

    func popoverDidClose(_ notification: Notification) {
        guard let closed = notification.object as? NSPopover, closed === categoryPopover else { return }
        categoryPopover = nil
        popoverCategoryID = nil
    }

    fileprivate func accessiblePress(_ id: UUID) {
        if !gallery, browser?.nodes[id] != nil {
            focus()
            setSelection([id], focus: id, scroll: true)
            toggleCategoryPopover(for: id)
        } else {
            activate(id)
        }
    }

    fileprivate func activate(_ id: UUID) {
        closeCategoryPopover()
        focus()
        setSelection([id], focus: id)
        browser?.open(id)
    }

    fileprivate func mouseStart(_ event: NSEvent) {
        guard let browser else { return }
        let p = canvas.convert(event.locationInWindow, from: nil)
        let id = id(at: p)
        let previous = browser.nonListSelection
        focus()
        if event.clickCount == 2, let id { activate(id); press = nil; return }
        press = Press(point: p, id: id, flags: event.modifierFlags, previous: previous)
        if let id {
            if event.modifierFlags.contains(.shift), let anchor, let a = shown.firstIndex(of: anchor), let b = shown.firstIndex(of: id) {
                setSelection(Set(shown[min(a, b)...max(a, b)]), focus: id)
            } else if event.modifierFlags.contains(.command) {
                var next = previous
                if next.contains(id) { next.remove(id) } else { next.insert(id) }
                setSelection(next, focus: id)
                anchor = id
            } else if !previous.contains(id) {
                setSelection([id], focus: id)
                anchor = id
            }
        } else if !event.modifierFlags.contains(.command) {
            setSelection([], focus: nil)
        }
    }

    fileprivate func mouseTrack(_ event: NSEvent) {
        guard let browser, var press else { return }
        let p = canvas.convert(event.locationInWindow, from: nil)
        guard press.moved || hypot(p.x - press.point.x, p.y - press.point.y) >= 4 else { return }
        if !press.moved { closeCategoryPopover() }
        press.moved = true
        self.press = press
        if let id = press.id {
            let ids = browser.nonListSelection.contains(id) ? browser.nonListSelection : [id]
            updateDrop(at: event.locationInWindow, ids: ids, board: nil)
            _ = canvas.autoscroll(with: event)
        } else {
            _ = canvas.autoscroll(with: event)
            let rect = NSRect(x: min(p.x, press.point.x), y: min(p.y, press.point.y),
                              width: abs(p.x - press.point.x), height: abs(p.y - press.point.y))
            let hit = Set(shown.filter { tiles[$0]?.frame.intersects(rect) == true })
            setSelection(press.flags.contains(.command) ? press.previous.union(hit) : hit, focus: shown.first(where: hit.contains))
            if marquee.superview == nil { canvas.addSubview(marquee) }
            marquee.configure(line: false)
            marquee.frame = rect
        }
    }

    fileprivate func mouseFinish(_ event: NSEvent) {
        defer {
            press = nil
            clearDrop()
            marquee.removeFromSuperview()
        }
        guard let browser, let press, let id = press.id else { return }
        if press.moved {
            let ids = browser.nonListSelection.contains(id) ? browser.nonListSelection : [id]
            updateDrop(at: event.locationInWindow, ids: ids, board: nil)
            if let mark {
                browser.shelf.change("移动所选项") { $0.move(ids, to: mark.location.folder, before: mark.before) }
            }
        } else if press.flags.intersection([.shift, .command]).isEmpty {
            setSelection([id], focus: id)
            anchor = id
            let point = canvas.convert(event.locationInWindow, from: nil)
            if id == self.id(at: point), press.flags.intersection([.control, .option]).isEmpty {
                toggleCategoryPopover(for: id)
            }
        }
    }

    fileprivate func contextualMenu(_ event: NSEvent) -> NSMenu? {
        guard let browser else { return nil }
        guard let id = id(at: canvas.convert(event.locationInWindow, from: nil)) else { return browser.blankMenu() }
        if !browser.nonListSelection.contains(id) { setSelection([id], focus: id) }
        return browser.actions(for: browser.nonListSelection)
    }

    fileprivate func selectAllItems() { setSelection(Set(shown), focus: focused) }

    fileprivate func handleKey(_ event: NSEvent) -> Bool {
        guard let browser, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        if event.keyCode == 36 { browser.renameSelected(); return true }
        if event.keyCode == 49, !gallery, browser.nonListSelection.count == 1,
           let id = browser.nonListSelection.first, browser.nodes[id] != nil {
            toggleCategoryPopover(for: id)
            return true
        }
        if event.keyCode == 53, press != nil {
            press = nil; clearDrop(); marquee.removeFromSuperview(); return true
        }
        if event.keyCode == 53, categoryPopover?.isShown == true {
            closeCategoryPopover()
            return true
        }
        let columns = gallery ? 1 : max(1, Int((canvas.bounds.width - 18) / 154))
        let step: Int
        switch event.keyCode {
        case 123: step = -1
        case 124: step = 1
        case 125: step = columns
        case 126: step = -columns
        default: return false
        }
        guard !shown.isEmpty else { return true }
        let i = focused.flatMap { shown.firstIndex(of: $0) } ?? shown.firstIndex(where: browser.nonListSelection.contains)
        let index = i.map { max(0, min(shown.count - 1, $0 + step)) } ?? 0
        let id = shown[index]
        if event.modifierFlags.contains(.shift), let anchor, let from = shown.firstIndex(of: anchor) {
            setSelection(Set(shown[min(from, index)...max(from, index)]), focus: id, scroll: true)
        } else {
            anchor = id
            setSelection([id], focus: id, scroll: true)
        }
        return true
    }

    private func dropMark(at point: NSPoint, ids: Set<UUID>) -> DropMark? {
        guard let browser else { return nil }
        let viewPoint = convert(point, from: nil)
        guard bounds.contains(viewPoint) else { return nil }
        if gallery, preview.frame.contains(viewPoint) {
            if let id = previewID, browser.nodes[id] != nil {
                return DropMark(location: .folder(id), before: nil, view: preview, rect: preview.bounds.insetBy(dx: 6, dy: 6), insertion: false)
            }
            return DropMark(location: browser.location, before: nil, view: preview, rect: preview.bounds.insetBy(dx: 6, dy: 6), insertion: false)
        }
        let local = canvas.convert(point, from: nil)
        guard canvas.visibleRect.contains(local) else { return nil }
        let canInsert = !ids.isEmpty && browser.sortMode == .manual && browser.search.stringValue.isEmpty
        if let id = id(at: local), let tile = tiles[id] {
            let fraction = (local.x - tile.frame.minX) / tile.frame.width
            if browser.nodes[id] != nil && (!canInsert || (0.20...0.80).contains(fraction)) {
                return DropMark(location: .folder(id), before: nil, view: canvas, rect: tile.frame, insertion: false,
                                previewItem: id)
            }
            if canInsert, let i = shown.firstIndex(of: id) {
                let before = fraction < 0.5
                let anchor = before ? id : shown.dropFirst(i + 1).first
                let x = before ? tile.frame.minX : tile.frame.maxX
                return DropMark(location: browser.location, before: anchor, view: canvas,
                                rect: NSRect(x: x - 2, y: tile.frame.minY + 6, width: 4, height: tile.frame.height - 12),
                                insertion: true)
            }
            if !ids.isEmpty { return nil }
        }
        if canInsert, let next = shown.first(where: { id in
            guard let tile = tiles[id] else { return false }
            if gallery { return local.x < tile.frame.minX }
            return local.y < tile.frame.minY || (tile.frame.minY...tile.frame.maxY).contains(local.y) && local.x < tile.frame.minX
        }), let tile = tiles[next] {
            return DropMark(location: browser.location, before: next, view: canvas,
                            rect: NSRect(x: tile.frame.minX - 3, y: tile.frame.minY + 6, width: 4, height: tile.frame.height - 12),
                            insertion: true)
        }
        if !ids.isEmpty && !canInsert && !shown.isEmpty { return nil }
        if canInsert, let tail = shown.last.flatMap({ tiles[$0]?.frame }) {
            return DropMark(location: browser.location, before: nil, view: canvas,
                            rect: NSRect(x: tail.maxX + 2, y: tail.minY + 6, width: 4, height: tail.height - 12),
                            insertion: true)
        }
        return DropMark(location: browser.location, before: nil, view: canvas,
                        rect: canvas.visibleRect.insetBy(dx: 4, dy: 4), insertion: false)
    }

    @discardableResult
    private func updateDrop(at point: NSPoint, ids: Set<UUID>, board: NSPasteboard?) -> NSDragOperation {
        guard let browser, let destination = dropMark(at: point, ids: ids) else { clearDrop(); return [] }
        let operation: NSDragOperation
        if let board { operation = browser.canDrop(board, destination.location, before: destination.before) }
        else {
            operation = browser.data.canMove(ids, to: destination.location.folder, before: destination.before) ? .move : []
        }
        guard !operation.isEmpty, let host = browser.window.contentView else { clearDrop(); return [] }
        if guide.superview == nil { host.addSubview(guide) }
        guide.frame = host.convert(destination.rect.intersection(destination.view.visibleRect), from: destination.view)
        guide.configure(line: destination.insertion)
        if let id = destination.previewItem, gallery {
            if mark?.previewItem != id { hoverSince = .now }
            else if let hoverSince, Date().timeIntervalSince(hoverSince) > 0.7, previewID != id {
                setSelection([id], focus: id)
            }
        }
        mark = destination
        return operation
    }

    private func clearDrop() {
        guide.removeFromSuperview()
        mark = nil
        hoverSince = nil
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDrop(at: sender.draggingLocation, ids: draggedIDs(sender.draggingPasteboard), board: sender.draggingPasteboard)
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { clearDrop() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { mark != nil }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { clearDrop() }
        guard let browser, let mark else { return false }
        return browser.receiveDrop(sender.draggingPasteboard, mark.location, before: mark.before)
    }
}

@MainActor
private final class TileCanvas: NSView {
    weak var owner: GridGallery?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) { owner?.mouseStart(event) }
    override func mouseDragged(with event: NSEvent) { owner?.mouseTrack(event) }
    override func mouseUp(with event: NSEvent) { owner?.mouseFinish(event) }
    override func menu(for event: NSEvent) -> NSMenu? { owner?.contextualMenu(event) }
    override func keyDown(with event: NSEvent) { if owner?.handleKey(event) != true { super.keyDown(with: event) } }
    override func selectAll(_ sender: Any?) { owner?.selectAllItems() }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { owner?.draggingEntered(sender) ?? [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { owner?.draggingUpdated(sender) ?? [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { owner?.draggingExited(sender) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { owner?.prepareForDragOperation(sender) ?? false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { owner?.performDragOperation(sender) ?? false }
}

@MainActor
private final class TileDropGuide: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func configure(line: Bool) {
        wantsLayer = true
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(line ? 1 : 0.15).cgColor
        layer?.borderColor = NSColor.controlAccentColor.cgColor
        layer?.borderWidth = line ? 0 : 1.5
        layer?.cornerRadius = line ? 1 : 6
    }
}

@MainActor
private final class AtlasTile: NSView {
    weak var owner: GridGallery?
    var id: UUID!
    let label = NSTextField(labelWithString: "")
    private let image = NSImageView()
    private var action: NSButton?
    private var selected = false
    private var filmstrip = false
    private var lastEntry: Entry?
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        image.imageScaling = .scaleProportionallyUpOrDown
        label.alignment = .center
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.maximumNumberOfLines = 1
        label.lineBreakMode = .byTruncatingMiddle
        for view in [image, label] { addSubview(view) }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError("AtlasTile is programmatic") }

    func update(name: String, image: NSImage?, entry: Entry?, isSelected: Bool, isCategory: Bool, gallery: Bool) {
        selected = isSelected
        filmstrip = gallery
        label.stringValue = name
        self.image.image = image
        if lastEntry != entry {
            action?.removeFromSuperview()
            action = entry.flatMap { owner?.actionButton(for: $0) }
            if let action { addSubview(action) }
            lastEntry = entry
        }
        action?.isHidden = gallery
        setAccessibilityLabel(name)
        setAccessibilityHelp(isCategory ? (gallery ? "双击进入分类" : "点按预览分类") : "双击打开应用")
        setAccessibilitySelected(isSelected)
        needsLayout = true
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let size: CGFloat = filmstrip ? 43 : 61
        image.frame = NSRect(x: (bounds.width - size) / 2, y: filmstrip ? 8 : 11, width: size, height: size)
        label.frame = NSRect(x: 7, y: image.frame.maxY + 6, width: max(0, bounds.width - 14), height: 19)
        let buttonWidth = min(43, bounds.width - 16)
        action?.frame = NSRect(x: (bounds.width - buttonWidth) / 2, y: label.frame.maxY + 5,
                               width: buttonWidth, height: 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if selected {
            let background = NSColor.controlAccentColor.withAlphaComponent(0.18)
            background.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 10, yRadius: 10).fill()
            NSColor.controlAccentColor.withAlphaComponent(0.45).setStroke()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 2.5, dy: 2.5), xRadius: 10, yRadius: 10).stroke()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if let action, hit === action || hit.isDescendant(of: action) { return hit }
        return self
    }
    override func mouseDown(with event: NSEvent) { owner?.mouseStart(event) }
    override func mouseDragged(with event: NSEvent) { owner?.mouseTrack(event) }
    override func mouseUp(with event: NSEvent) { owner?.mouseFinish(event) }
    override func menu(for event: NSEvent) -> NSMenu? { owner?.contextualMenu(event) }
    override func accessibilityPerformPress() -> Bool { owner?.accessiblePress(id); return true }
}
