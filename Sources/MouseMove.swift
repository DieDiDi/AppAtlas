import AppKit

/// Overlays the list with an insertion line or a category drop target.
private final class DropGuide: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

extension Browser {
    func trackLocalDrag(_ down: NSEvent, firstDrag: NSEvent, row: Int) -> Bool {
        guard down.clickCount == 1, rows.indices.contains(row), editingID == nil,
              !down.modifierFlags.contains(.control) else { return false }
        let id = rows[row]
        let mask: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
        let ids: Set<UUID> = selection.contains(id) ? selection : [id]
        if !selection.contains(id) { table.selectRowIndexes([row], byExtendingSelection: false) }
        guard let host = window.contentView else { return false }
        let guide = DropGuide(); guide.wantsLayer = true; host.addSubview(guide)
        var target: (Location, UUID?)?
        var hovering: UUID?
        var since = Date()
        defer { guide.removeFromSuperview(); NSCursor.arrow.set() }

        func aim(_ locationInWindow: NSPoint) {
            let point = table.convert(locationInWindow, from: nil)
            target = nil
            guide.isHidden = true
            guard table.visibleRect.contains(point) else { hovering = nil; return }
            let row = table.row(at: point)
            var loc = self.location, anchor: UUID?, folder: UUID?
            var mark: NSRect
            var line = false
            let direct = search.stringValue.isEmpty
            if rows.indices.contains(row) {
                mark = table.rect(ofRow:row)
                let item = rows[row], fraction = (point.y - mark.minY) / mark.height
                if nodes[item] != nil && (sortMode != .manual || fraction > 0.23 && fraction < 0.77) {
                    loc = .folder(item); folder = item
                } else {
                    guard direct && sortMode == .manual else { return }
                    let before = fraction < 0.5
                    let index = before ? row : row+1
                    anchor = rows.indices.contains(index) ? rows[index] : nil
                    mark = NSRect(x:0,y:before ? mark.minY : mark.maxY,width:mark.width,height:2); line = true
                }
            } else {
                guard direct else { return }
                if sortMode != .manual && ids.allSatisfy({ (entries[$0]?.group ?? nodes[$0]?.parent) == loc.folder }) { return }
                let y = rows.isEmpty ? table.visibleRect.minY : table.rect(ofRow:rows.count-1).maxY
                mark = NSRect(x:0,y:y,width:table.bounds.width,height:2); line = true
            }
            guard data.canMove(ids, to: loc.folder, before: anchor) else { hovering = nil; return }
            target = (loc, anchor)
            drawGuide(mark.intersection(table.visibleRect), in: table, line: line)
            if hovering != folder { hovering = folder; since = Date() }
            if let folder, Date().timeIntervalSince(since) > 0.9 {
                go(.folder(folder))
                hovering = nil
            }
        }
        func drawGuide(_ mark: NSRect, in view: NSView, line: Bool) {
            let color = NSColor.controlAccentColor
            guide.frame = host.convert(mark, from: view)
            guide.layer?.backgroundColor = color.withAlphaComponent(line ? 1 : 0.17).cgColor
            guide.layer?.borderColor = color.cgColor
            guide.layer?.borderWidth = 1.5
            guide.layer?.cornerRadius = line ? 0 : 5
            guide.isHidden = false
        }
        var last = firstDrag.locationInWindow
        aim(last)
        while true {
            guard let event = window.nextEvent(matching:mask,until:Date(timeIntervalSinceNow:0.05),inMode:.eventTracking,dequeue:true) else {
                aim(last); continue
            }
            last = event.locationInWindow
            _ = table.autoscroll(with: event)
            aim(last)
            if target == nil { NSCursor.operationNotAllowed.set() } else { NSCursor.closedHand.set() }
            if event.type == .leftMouseUp { break }
        }
        if let (loc,anchor) = target {
            shelf.change("移动所选项") { $0.move(ids, to: loc.folder, before: anchor) }
        }
        return true
    }
}
