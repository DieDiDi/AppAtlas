import AppKit

extension Browser: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        let id = rows[row]
        if column?.identifier.rawValue == "name" {
            let key = NSUserInterfaceItemIdentifier("nameCell")
            let cell = table.makeView(withIdentifier:key,owner:nil) as? NameCell ?? NameCell()
            cell.identifier = key; cell.itemID = id
            cell.field.stringValue = name(id)
            cell.field.font = .systemFont(ofSize:13,weight:nodes[id] == nil ? .regular : .medium)
            let availability = shelf.statuses[id] ?? .checking
            let warning = entries[id] != nil && ![.ready,.checking].contains(availability)
            if warning { cell.field.stringValue += "  ·  " + availability.rawValue }
            if nodes[id] != nil {
                cell.icon.image = categoryIcon(id, size: 19)
                cell.icon.contentTintColor = nil
            } else if let entry = entries[id] {
                cell.icon.image = warning ? symbol("exclamationmark.triangle") : apps.icon(for: entry)
                cell.icon.contentTintColor = warning ? .systemOrange : nil
            }
            cell.toolTip = entries[id].map { (warning ? availability.rawValue + " · " : "") + $0.path } ?? "分类"
            return cell
        }
        guard let entry = entries[id] else { return nil }
        let rowActions = NSView()
        let button = apps.actionButton(for: entry) { [weak self] message in self?.notify(message) }
        button.translatesAutoresizingMaskIntoConstraints = false
        rowActions.addSubview(button)
        NSLayoutConstraint.activate([
            button.trailingAnchor.constraint(equalTo: rowActions.trailingAnchor, constant: -10),
            button.centerYAnchor.constraint(equalTo: rowActions.centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 43)
        ])
        return rowActions
    }
    func tableViewSelectionDidChange(_ notification: Notification) { if notification.object as? NSTableView === table { updateStatus() } }
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        rows.indices.contains(row) ? dragItem(rows[row]) : nil
    }

    func stopSpring() { hoverTask?.cancel(); hoverTask = nil; hoverID = nil }
    private func spring(_ id: UUID?) {
        if hoverID == id { return }
        stopSpring()
        guard let id, id != location.folder else { return }
        hoverID = id
        let task = DispatchWorkItem { [weak self] in self?.go(.folder(id)); self?.stopSpring() }
        hoverTask = task; DispatchQueue.main.asyncAfter(deadline:.now()+1.05,execute:task)
    }

    func canDrop(_ board: NSPasteboard, _ loc: Location, before anchor: UUID?) -> NSDragOperation {
        let ids = draggedIDs(board)
        if ids.isEmpty { return droppedApplications(from: board).isEmpty ? [] : .copy }
        return data.canMove(ids,to:loc.folder,before:anchor) ? .move : []
    }
    func receiveDrop(_ board: NSPasteboard, _ loc: Location, before anchor: UUID?) -> Bool {
        stopSpring()
        guard !canDrop(board,loc,before:anchor).isEmpty else { return false }
        let ids = draggedIDs(board)
        if ids.isEmpty {
            let urls = droppedApplications(from: board)
            guard !urls.isEmpty else { return false }
            add(urls,to:loc)
        } else { shelf.change("移动所选项") { $0.move(ids,to:loc.folder,before:anchor) } }
        return true
    }
    private func droppedApplications(from board: NSPasteboard) -> [URL] {
        let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter(AppCatalog.isApplication)
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        let board = info.draggingPasteboard, point = table.convert(info.draggingLocation,from:nil)
        let at = table.row(at:point)
        var target = location, anchor: UUID?
        if rows.indices.contains(at) {
            let id = rows[at], rect = table.rect(ofRow:at)
            let fraction = (point.y - rect.minY) / rect.height
            let external = draggedIDs(board).isEmpty
            if nodes[id] != nil && (fraction > 0.23 && fraction < 0.77 || sortMode != .manual || external) {
                table.setDropRow(at,dropOperation:.on); target = .folder(id)
            } else {
                if !external && (sortMode != .manual || !search.stringValue.isEmpty) {
                    stopSpring(); return []
                }
                let index = fraction < 0.5 ? at : at+1
                table.setDropRow(index,dropOperation:.above); anchor = rows.indices.contains(index) ? rows[index] : nil
            }
        } else { table.setDropRow(rows.count,dropOperation:.above) }
        let op = canDrop(board,target,before:anchor)
        spring(!op.isEmpty && target != location ? target.folder : nil)
        return op
    }
    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation operation: NSTableView.DropOperation) -> Bool {
        if operation == .on, rows.indices.contains(row), nodes[rows[row]] != nil { return receiveDrop(info.draggingPasteboard,.folder(rows[row]),before:nil) }
        return receiveDrop(info.draggingPasteboard,location,before:rows.indices.contains(row) ? rows[row] : nil)
    }

}
