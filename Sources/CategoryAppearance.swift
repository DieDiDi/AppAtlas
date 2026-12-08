import AppKit

private extension CategoryAppearance {
    static let standard = Self(icon: "square.stack.fill", color: "violet")

    static let icons = [
        ("square.stack.fill", "分类"),
        ("briefcase.fill", "工作"),
        ("hammer.fill", "开发"),
        ("books.vertical.fill", "资料"),
        ("archivebox.fill", "归档"),
        ("heart.fill", "个人"),
        ("star.fill", "常用"),
        ("tray.full.fill", "收集")
    ]

    static let colors: [(id: String, name: String, tint: NSColor)] = [
        ("violet", "紫色", NSColor(srgbRed: 0.43, green: 0.32, blue: 0.76, alpha: 1)),
        ("plum", "莓红", NSColor(srgbRed: 0.68, green: 0.25, blue: 0.45, alpha: 1)),
        ("coral", "珊瑚", NSColor(srgbRed: 0.73, green: 0.28, blue: 0.26, alpha: 1)),
        ("amber", "琥珀", NSColor(srgbRed: 0.68, green: 0.37, blue: 0.14, alpha: 1)),
        ("fern", "苔绿", NSColor(srgbRed: 0.28, green: 0.47, blue: 0.27, alpha: 1)),
        ("teal", "青绿", NSColor(srgbRed: 0.13, green: 0.49, blue: 0.46, alpha: 1)),
        ("slate", "石墨", NSColor(srgbRed: 0.32, green: 0.38, blue: 0.45, alpha: 1))
    ]

    @MainActor
    func image(size: CGFloat) -> NSImage {
        let tint = Self.colors.first { $0.id == color }?.tint ?? Self.colors[0].tint
        let configuration = NSImage.SymbolConfiguration(pointSize: size * 0.53, weight: .semibold)
            .applying(.init(paletteColors: [.white]))
        let glyph = (symbol(icon) ?? symbol(Self.standard.icon))?.withSymbolConfiguration(configuration)
        let icon = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let tile = NSBezierPath(roundedRect: rect.insetBy(dx: 0.25, dy: 0.25),
                                    xRadius: size * 0.24, yRadius: size * 0.24)
            tint.setFill()
            tile.fill()
            if let glyph {
                let box = rect.insetBy(dx: size * 0.18, dy: size * 0.18)
                let scale = min(box.width / glyph.size.width, box.height / glyph.size.height)
                let width = glyph.size.width * scale
                let height = glyph.size.height * scale
                glyph.draw(in: NSRect(x: rect.midX - width / 2, y: rect.midY - height / 2,
                                      width: width, height: height))
            }
            return true
        }
        icon.accessibilityDescription = "分类"
        return icon
    }
}

@MainActor
private final class CategoryAppearancePicker: NSObject {
    let view = NSStackView()
    private let preview = NSImageView()
    private let iconChoice = NSPopUpButton()
    private let colorChoice = NSPopUpButton()

    var appearance: CategoryAppearance {
        let icon = CategoryAppearance.icons[max(0, iconChoice.indexOfSelectedItem)].0
        let color = CategoryAppearance.colors[max(0, colorChoice.indexOfSelectedItem)].id
        return CategoryAppearance(icon: icon, color: color)
    }

    init(_ appearance: CategoryAppearance) {
        super.init()
        for (icon, title) in CategoryAppearance.icons {
            iconChoice.addItem(withTitle: title)
            iconChoice.lastItem?.image = symbol(icon)
        }
        for swatch in CategoryAppearance.colors {
            colorChoice.addItem(withTitle: swatch.name)
            let color = swatch.tint
            colorChoice.lastItem?.image = NSImage(size: NSSize(width: 13, height: 13), flipped: false) { rect in
                color.setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
                return true
            }
        }
        iconChoice.selectItem(at: CategoryAppearance.icons.firstIndex { $0.0 == appearance.icon } ?? 0)
        colorChoice.selectItem(at: CategoryAppearance.colors.firstIndex { $0.id == appearance.color } ?? 0)
        for picker in [iconChoice, colorChoice] {
            picker.target = self
            picker.action = #selector(updatePreview)
            picker.widthAnchor.constraint(equalToConstant: 142).isActive = true
        }
        iconChoice.setAccessibilityLabel("分类图标")
        colorChoice.setAccessibilityLabel("分类颜色")

        let selectors = NSGridView(views: [
            [NSTextField(labelWithString: "图标"), iconChoice],
            [NSTextField(labelWithString: "颜色"), colorChoice]
        ])
        selectors.columnSpacing = 8
        selectors.rowSpacing = 8
        selectors.yPlacement = .center
        view.spacing = 20
        view.alignment = .centerY
        view.addArrangedSubview(preview)
        view.addArrangedSubview(selectors)
        preview.widthAnchor.constraint(equalToConstant: 56).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 56).isActive = true
        let size = view.fittingSize
        view.frame.size = size
        updatePreview()
    }

    @objc private func updatePreview() { preview.image = appearance.image(size: 56) }
}

extension Browser {
    func categoryIcon(_ id: UUID, size: CGFloat) -> NSImage {
        (nodes[id]?.appearance ?? CategoryAppearance.standard).image(size: size)
    }

    func editCategoryAppearance(_ id: UUID) {
        guard let category = nodes[id] else { return }
        let picker = CategoryAppearancePicker(category.appearance ?? .standard)
        let dialog = NSAlert()
        dialog.messageText = "分类外观"
        dialog.informativeText = category.name
        dialog.icon = categoryIcon(id, size: 40)
        dialog.accessoryView = picker.view
        dialog.addButton(withTitle: "保存")
        dialog.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        dialog.addButton(withTitle: "恢复默认")
        dialog.beginSheetModal(for: window) { [weak self] result in
            guard let self else { return }
            let appearance: CategoryAppearance?
            switch result {
            case .alertFirstButtonReturn:
                appearance = picker.appearance == .standard ? nil : picker.appearance
            case .alertThirdButtonReturn:
                appearance = nil
            default:
                return
            }
            self.shelf.change("更改分类外观") { library in
                guard let index = library.groups.firstIndex(where: { $0.id == id }) else { return }
                library.groups[index].appearance = appearance
            }
        }
    }
}
