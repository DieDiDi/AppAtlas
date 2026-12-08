import AppKit

extension Browser {
    private func button(_ control: NSButton, _ icon: String, _ title: String, _ action: Selector) -> NSButton {
        control.image = symbol(icon); control.title = ""; control.imagePosition = .imageOnly
        control.bezelStyle = .texturedRounded; control.target = self; control.action = action
        control.toolTip = title; control.setAccessibilityLabel(title); return control
    }

    func setupViews() {
        let root = NSView()
        window.contentView = root
        let body = root

        let tools = NSStackView()
        tools.spacing = 7
        for b in [button(back,"chevron.backward","后退",#selector(goBack)), button(forward,"chevron.forward","前进",#selector(goForward)),
                  button(parentButton,"arrow.up","上一级",#selector(up)),
                  button(NSButton(),"folder.badge.plus","新建分类",#selector(newFolder)),button(NSButton(),"plus","添加应用",#selector(addAction))] { tools.addArrangedSubview(b) }
        refreshButton.title = "刷新应用"
        refreshButton.image = symbol("arrow.clockwise")
        refreshButton.imagePosition = .imageLeading
        refreshButton.bezelStyle = .rounded
        refreshButton.target = self
        refreshButton.action = #selector(refreshApps)
        refreshButton.toolTip = "查找新安装的应用并加入顶层"
        tools.addArrangedSubview(refreshButton)
        let spacer = NSView(); spacer.setContentHuggingPriority(.defaultLow, for: .horizontal); tools.addArrangedSubview(spacer)
        sorting.addItems(withTitles: AppSortMode.allCases.map(\.title))
        sorting.selectItem(at: sortMode.rawValue)
        sorting.target = self; sorting.action = #selector(sortChanged); sorting.setAccessibilityLabel("排序")
        tools.addArrangedSubview(sorting)
        search.placeholderString = "搜索应用、路径或分类"; search.delegate = self; search.sendsSearchStringImmediately = true
        let preferredSearchWidth = search.widthAnchor.constraint(equalToConstant: 193)
        preferredSearchWidth.priority = .defaultHigh
        preferredSearchWidth.isActive = true
        search.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        tools.addArrangedSubview(search)
        modePicker.segmentCount = BrowserViewMode.allCases.count
        modePicker.segmentStyle = .rounded
        modePicker.trackingMode = .selectOne
        modePicker.setAccessibilityLabel("显示方式")
        for mode in BrowserViewMode.allCases {
            modePicker.setImage(NSImage(systemSymbolName: mode.symbolName, accessibilityDescription: mode.title + "视图"),
                                forSegment: mode.rawValue)
            modePicker.setWidth(29, forSegment: mode.rawValue)
            modePicker.setLabel("", forSegment: mode.rawValue)
            modePicker.setToolTip(mode.title + "视图 · ⌘" + String(mode.rawValue + 1), forSegment: mode.rawValue)
        }
        modePicker.selectedSegment = viewMode.rawValue
        modePicker.target = self
        modePicker.action = #selector(viewModeChanged)
        tools.insertArrangedSubview(modePicker, at: tools.arrangedSubviews.count - 2)
        list.hasVerticalScroller = true; list.autohidesScrollers = true
        table.browser = self; table.delegate = self; table.dataSource = self; table.style = .fullWidth
        table.allowsMultipleSelection = true; table.usesAlternatingRowBackgroundColors = true; table.rowHeight = 35
        table.allowsColumnReordering = false; table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        for (id,title,width) in [("name","名称",390),("opener","运行状态",103)] {
            let col = NSTableColumn(identifier: .init(id)); col.title = title; col.width = CGFloat(width); col.minWidth = id == "name" ? 145 : 85
            table.addTableColumn(col)
        }
        table.target = self; table.doubleAction = #selector(doubleClick)
        table.registerForDraggedTypes([itemType,.fileURL]); table.setDraggingSourceOperationMask(.move, forLocal: true)
        list.documentView = table
        empty.textColor = .secondaryLabelColor; empty.font = .systemFont(ofSize: 14)
        empty.alignment = .center
        let footer = NSStackView(); footer.spacing = 12
        crumb.lineBreakMode = .byTruncatingMiddle; crumb.maximumNumberOfLines = 1; crumb.font = .systemFont(ofSize: 11)
        crumb.textColor = .secondaryLabelColor; crumb.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        footer.addArrangedSubview(crumb); footer.addArrangedSubview(NSView())
        status.font = .systemFont(ofSize: 11); status.textColor = .secondaryLabelColor
        footer.addArrangedSubview(status); footer.addArrangedSubview(button(undoButton,"arrow.uturn.backward","撤销",#selector(undoAction)))
        for browserView in [list, gridGallery, columnBrowser, empty] {
            browserView.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(browserView)
            guard browserView !== empty else { continue }
            NSLayoutConstraint.activate([
                browserView.topAnchor.constraint(equalTo: content.topAnchor),
                browserView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
                browserView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                browserView.trailingAnchor.constraint(equalTo: content.trailingAnchor)
            ])
        }
        updateModeVisibility()
        for view in [tools,content,footer] { view.translatesAutoresizingMaskIntoConstraints = false; body.addSubview(view) }
        NSLayoutConstraint.activate([
            tools.topAnchor.constraint(equalTo: body.topAnchor),tools.leadingAnchor.constraint(equalTo: body.leadingAnchor,constant: 10),
            tools.trailingAnchor.constraint(equalTo: body.trailingAnchor,constant: -10),tools.heightAnchor.constraint(equalToConstant: 45),
            content.topAnchor.constraint(equalTo: tools.bottomAnchor),content.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: body.trailingAnchor),content.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo: body.leadingAnchor,constant: 10),footer.trailingAnchor.constraint(equalTo: body.trailingAnchor,constant: -10),
            footer.bottomAnchor.constraint(equalTo: body.bottomAnchor),footer.heightAnchor.constraint(equalToConstant: 32),
            empty.centerXAnchor.constraint(equalTo: content.centerXAnchor),empty.centerYAnchor.constraint(equalTo: content.centerYAnchor)])
    }
    func setupMenus() {
        let menu = NSMenu()
        func section(_ name: String) -> NSMenu {
            let m = NSMenu(title: name); let item = NSMenuItem(); item.submenu = m; menu.addItem(item); return m
        }
        let app = section("应用集")
        app.addItem(withTitle: "退出应用集", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = section("文件")
        file.addItem(ActionItem("打开",key:"o") { self.openSelection() })
        file.addItem(ActionItem("添加应用…",key:"o",modifiers:[.command,.shift]) { self.addAction() })
        file.addItem(ActionItem("新建分类",key:"n",modifiers:[.command,.shift]) { self.newFolder() })
        file.addItem(ActionItem("移除所选项",key:"\u{8}") {
            if self.window.firstResponder is NSTextView { return }
            self.delete(self.selection)
        })
        file.addItem(ActionItem("刷新应用", key: "r") { self.refreshApps() })
        file.addItem(.separator())
        file.addItem(ActionItem("清理失效项") { self.cleanAction() })
        file.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = section("编辑")
        edit.addItem(ActionItem("撤销",key:"z") {
            if let field = self.window.firstResponder as? NSTextView, let undo = field.undoManager, undo.canUndo { undo.undo() }
            else { self.shelf.undo() }
        })
        for (name,sel,key) in [("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {
            edit.addItem(withTitle:name,action:NSSelectorFromString(sel),keyEquivalent:key)
        }
        edit.addItem(ActionItem("查找",key:"f") { self.window.makeFirstResponder(self.search) })
        let view = section("显示")
        for mode in BrowserViewMode.allCases {
            let item = ActionItem("作为" + mode.title, key: String(mode.rawValue + 1)) { self.setViewMode(mode) }
            item.state = mode == viewMode ? .on : .off
            viewItems[mode] = item
            view.addItem(item)
        }
        let nav = section("前往")
        nav.addItem(ActionItem("后退",key:"[") { self.goBack() }); nav.addItem(ActionItem("前进",key:"]") { self.goForward() })
        nav.addItem(ActionItem("上一级",key:"\u{F700}") { self.up() })
        nav.addItem(ActionItem("打开所选项",key:"\u{F701}") { self.openSelection() })
        NSApp.mainMenu = menu
    }
    func openSelection() {
        let selected = selection
        if let id = rows.first(where: selected.contains) ?? data.orderedIDs.first(where: selected.contains) {
            open(id)
        }
    }
    func delete(_ ids: Set<UUID>) { if !ids.isEmpty { shelf.change("删除所选项") { $0.deleteTree(ids) } } }
    func blankMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ActionItem("新建分类") { self.newFolder() })
        menu.addItem(ActionItem("添加应用…") { self.addAction() })
        return menu
    }
    func actions(for ids: Set<UUID>) -> NSMenu {
        let m = NSMenu()
        if ids.count == 1, let id = ids.first {
            m.addItem(ActionItem(entries[id] == nil ? "打开分类" : "启动或切换到应用") { self.open(id) })
            m.addItem(ActionItem("重命名…") {
                if self.viewMode != .columns && !self.rows.contains(id) { self.go(self.nodes[id]?.parent.map(Location.folder) ?? .root) }
                self.beginRename(id)
            })
            if let e = entries[id] {
                m.addItem(ActionItem("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:e.path)]) })
                m.addItem(ActionItem("重新定位应用…") { self.relocate(e) })
            } else if nodes[id] != nil {
                m.addItem(ActionItem("更改分类外观…") { self.editCategoryAppearance(id) })
                m.addItem(ActionItem("新建子分类") { self.createGroup(in:id) })
                m.addItem(ActionItem("仅移除分类，内容上移") { self.shelf.change("移除分类") { $0.removeGroup(id) } })
            }
        }
        let move = NSMenuItem(); move.title = "移动到分类"
        let destinations = NSMenu(); move.submenu = destinations; m.addItem(move)
        destinations.addItem(ActionItem("顶层") { self.shelf.change("移动") { $0.move(ids,to:nil,before:nil) } })
        for group in data.groups.sorted(by:{ data.groupName($0.id) < data.groupName($1.id) }) where data.canMove(ids,to:group.id,before:nil) {
            destinations.addItem(ActionItem(data.groupName(group.id)) { self.shelf.change("移动") { $0.move(ids,to:group.id,before:nil) } })
        }
        m.addItem(.separator()); m.addItem(ActionItem("删除所选项") { self.delete(ids) })
        return m
    }
}
