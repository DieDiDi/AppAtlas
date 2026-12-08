import AppKit

@MainActor
final class ActionItem: NSMenuItem {
    private let block: () -> Void
    init(_ title: String, key: String = "", modifiers: NSEvent.ModifierFlags = .command, action: @escaping () -> Void) {
        self.block = action
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
        keyEquivalentModifierMask = modifiers
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { block() }
}

@MainActor
func symbol(_ name: String) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)
}

let itemType = NSPasteboard.PasteboardType("local.appatlas.library-items")
func draggedIDs(_ board: NSPasteboard) -> Set<UUID> {
    Set((board.pasteboardItems ?? []).compactMap { $0.string(forType: itemType) }.compactMap(UUID.init(uuidString:)))
}
func dragItem(_ id: UUID) -> NSPasteboardItem {
    let item = NSPasteboardItem()
    item.setString(id.uuidString, forType: itemType)
    return item
}

@MainActor
final class FileTable: NSTableView {
    weak var browser: Browser?
    private var marquee: NSRect?
    override func menu(for event: NSEvent) -> NSMenu? {
        let r = row(at: convert(event.locationInWindow, from: nil))
        guard let browser, browser.rows.indices.contains(r) else { return browser?.blankMenu() }
        if !selectedRowIndexes.contains(r) { selectRowIndexes([r], byExtendingSelection: false) }
        return browser.actions(for: browser.selection)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            browser?.renameSelected(); return
        }
        super.keyDown(with: event)
    }

    private var press: (event: NSEvent, row: Int, prior: IndexSet, box: Bool)?
    private var anchor: Int?
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow,from:nil), r = row(at:p)
        window?.makeFirstResponder(self)
        let prior = selectedRowIndexes
        if r >= 0 {
            if event.clickCount == 2, let browser, browser.rows.indices.contains(r) {
                press = nil; browser.open(browser.rows[r]); return
            }
            if event.modifierFlags.contains(.shift), let anchor {
                selectRowIndexes(IndexSet(integersIn:min(r,anchor)...max(r,anchor)),byExtendingSelection:false)
            } else if event.modifierFlags.contains(.command) {
                var new = prior
                if new.contains(r) { new.remove(r) } else { new.insert(r) }
                selectRowIndexes(new,byExtendingSelection:false); anchor = r
            } else if !prior.contains(r) { selectRowIndexes([r],byExtendingSelection:false); anchor = r }
        } else if !event.modifierFlags.contains(.command) { deselectAll(nil) }
        var box = r < 0
        if r >= 0, column(at:p) == 0, let cell = view(atColumn:0,row:r,makeIfNecessary:false) as? NameCell {
            let textWidth = (cell.field.stringValue as NSString).size(withAttributes:[.font:cell.field.font ?? NSFont.systemFont(ofSize:13)]).width
            box = p.x > rect(ofColumn:0).minX + 52 + textWidth
        }
        press = (event,r,prior,box)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let drag = press else { return }
        if drag.row >= 0 && !drag.box {
            press = nil
            _ = browser?.trackLocalDrag(drag.event,firstDrag:event,row:drag.row)
            return
        }
        _ = autoscroll(with:event)
        let origin = convert(drag.event.locationInWindow,from:nil), p = convert(event.locationInWindow,from:nil)
        let box = NSRect(x:min(origin.x,p.x),y:min(origin.y,p.y),width:max(1,abs(origin.x-p.x)),height:max(1,abs(origin.y-p.y)))
        marquee = box
        let range = rows(in:box)
        var hits = drag.event.modifierFlags.contains(.command) ? drag.prior : []
        if range.length > 0 { hits.formUnion(IndexSet(integersIn:range.location..<NSMaxRange(range))) }
        selectRowIndexes(hits,byExtendingSelection:false); needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        if let drag = press, marquee == nil, drag.row >= 0, drag.event.modifierFlags.intersection([.command,.shift]).isEmpty {
            selectRowIndexes([drag.row],byExtendingSelection:false); anchor = drag.row
        }
        press = nil; marquee = nil; needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let marquee else { return }
        NSColor.selectedContentBackgroundColor.withAlphaComponent(0.15).setFill()
        marquee.fill()
        NSColor.selectedContentBackgroundColor.setStroke()
        NSBezierPath(rect: marquee).stroke()
    }
}

@MainActor
final class NameCell: NSTableCellView {
    let field = NSTextField(labelWithString: "")
    let icon = NSImageView()
    var itemID: UUID?
    override init(frame: NSRect) {
        super.init(frame: frame)
        let stack = NSStackView(views: [icon, field])
        stack.spacing = 9; stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 23), icon.heightAnchor.constraint(equalToConstant: 23)
        ])
        field.lineBreakMode = .byTruncatingMiddle
        field.maximumNumberOfLines = 1
        textField = field; imageView = icon
    }
    required init?(coder: NSCoder) { fatalError() }
}
