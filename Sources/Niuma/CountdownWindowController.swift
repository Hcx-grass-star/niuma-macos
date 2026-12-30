import AppKit
import NiumaCore

/// 一行事件草稿，仅在用户保存时写入配置。
@MainActor
private struct CountdownRow {
    /// 原事件用于保留稳定标识。
    let event: CountdownEvent
    /// 用户自定义标题。
    let title: NiumaTextField
    /// 控制是否在面板和主倒计时选择中出现。
    let enabled: NiumaChipButton
    /// 目标规则选择。
    let type: NiumaPopUpButton
    /// 固定事件的本地日期时间。
    let date: NSDatePicker
    /// 包裹日期控件的纸面描边盒，便于随规则一起隐藏。
    let dateBox: NSView
}

/// 独立管理倒计时与菜单栏布局，不要求先输入工资。
@MainActor
final class CountdownWindowController: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    /// 已保存配置作为编辑草稿的初值。
    private let original: CountdownPreferences
    /// 旧工资菜单开关仅用于兼容显示初始状态。
    private let legacyIncome: Bool
    /// 保存成功后由应用重新调度。
    private let onSave: (CountdownPreferences) throws -> Void
    /// 窗口关闭时释放全部编辑器。
    var onClose: (() -> Void)?
    /// 有界事件编辑行。
    private var rows: [CountdownRow] = []
    /// 可滚动的事件容器。
    private let list = NSStackView()
    /// 添加预设只提供初始标题，保存后可自由修改。
    private let preset = NiumaPopUpButton(items: ["离职", "放假", "自定义", "下班"])
    /// 菜单栏显示的四种组合。
    private let mode = NiumaPopUpButton(items: ["仅图标", "当前收入", "主倒计时", "收入与主倒计时"])
    /// 用户选择的主事件。
    private let primary = NiumaPopUpButton()
    /// 自动和几个固定宽度档位。
    private let widthMode = NiumaPopUpButton(items: ["自动", "窄 80 pt", "标准 120 pt", "宽 180 pt", "自定义"])
    /// 自定义总宽度，以 pt 为单位。
    private let width = NiumaTextField(string: "120", placeholder: "120", monospaced: true)
    /// 保存失败保留输入，提供可见原因。
    private let error = NSTextField(wrappingLabelWithString: "")
    /// 本地预览宽度，避免用户反复保存试验。
    private let preview = NiumaUI.caption("菜单栏宽度包含图标；窄宽度优先显示时间。")
    /// 事件计数角标。
    private let countBadge = NiumaBadge("0 / 20")

    /// 创建一个可关闭的滚动窗口，所有更改保存前均为草稿。
    init(
        preferences: CountdownPreferences,
        legacyIncome: Bool,
        appearance: NSAppearance? = nil,
        onSave: @escaping (CountdownPreferences) throws -> Void
    ) {
        original = preferences
        self.legacyIncome = legacyIncome
        self.onSave = onSave
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 668),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = AppBuildChannel.current.displayName + " · 倒计时与菜单栏"
        window.appearance = appearance
        window.backgroundColor = NiumaTheme.canvas
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildForm()
        window.center()
    }

    /// 不支持从归档创建依赖不完整的窗口。
    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// 关闭时移除对编辑器的引用。
    func windowWillClose(_ notification: Notification) { onClose?() }

    /// 创建分组卡片化的菜单栏与倒计时表单。
    private func buildForm() {
        guard let window else { return }
        let root = NiumaCanvasView(frame: window.contentView?.bounds ?? .zero)
        root.autoresizingMask = [.width, .height]
        window.contentView = root

        let (scroll, stack) = NiumaUI.scrollView()
        let footer = buildFooterBar()
        root.addSubview(scroll)
        root.addSubview(footer)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])

        let header = NSStackView(views: [
            NiumaUI.pageTitle("倒计时与菜单栏"),
            NiumaUI.caption("离职、放假或任何期待的事。固定事件可独立使用；下班倒计时沿用已保存的每周作息。")
        ])
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 4
        for child in header.arrangedSubviews {
            child.widthAnchor.constraint(equalTo: header.widthAnchor).isActive = true
        }
        stack.addArrangedSubview(header)

        let modes: [MenuBarMode] = [.icon, .income, .countdown, .both]
        mode.selectItem(at: modes.firstIndex(of: original.menuMode ?? (legacyIncome ? .income : .icon))!)

        let widths: [Double?] = [nil, 80, 120, 180]
        widthMode.selectItem(at: widths.firstIndex(of: original.menuWidth) ?? 4)
        width.stringValue = String(Int(original.menuWidth ?? 120))
        width.widthAnchor.constraint(equalToConstant: 72).isActive = true
        widthMode.target = self
        widthMode.action = #selector(changeWidth)

        let menuCard = NiumaCard(
            style: .paper,
            views: [
                NiumaUI.sectionHeader("菜单栏布局", symbol: "menubar.rectangle"),
                NiumaUI.splitRow(label: NiumaUI.fieldLabel("显示内容"), controls: [mode]),
                NiumaUI.splitRow(label: NiumaUI.fieldLabel("主倒计时"), controls: [primary]),
                NiumaUI.splitRow(label: NiumaUI.fieldLabel("总宽度"), controls: [widthMode, width, NiumaUI.caption("pt（60–240）")]),
                preview
            ]
        )
        stack.addArrangedSubview(menuCard)

        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 10
        list.detachesHiddenViews = true
        for event in original.events {
            rows.append(makeRow(event))
        }

        let addButton = NiumaButton(
            "添加倒计时",
            symbol: "plus",
            style: .tinted,
            size: .compact,
            target: self,
            action: #selector(add)
        )
        let eventsCard = NiumaCard(
            style: .paper,
            views: [
                NiumaUI.sectionHeader("倒计时事件", symbol: "calendar.badge.clock", trailing: countBadge),
                list,
                NiumaDivider(),
                NiumaUI.splitRow(label: NiumaUI.fieldLabel("快速添加"), controls: [preset, addButton])
            ]
        )
        stack.addArrangedSubview(eventsCard)

        for child in stack.arrangedSubviews {
            child.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        rebuild()
        changeWidth()
    }

    /// 底部固定保存/取消栏。
    private func buildFooterBar() -> NSView {
        let bar = NiumaFooterBar()
        bar.translatesAutoresizingMaskIntoConstraints = false

        error.font = .systemFont(ofSize: 11.5, weight: .medium)
        error.textColor = NiumaTheme.danger
        error.isHidden = true

        let cancel = NiumaButton("取消", style: .secondary, target: self, action: #selector(cancel))
        let save = NiumaButton("保存", symbol: "checkmark", style: .primary, target: self, action: #selector(save))
        save.keyEquivalent = "\r"

        let actions = NSStackView(views: [NiumaUI.caption("到期固定事件会自动归档清理"), NSView(), cancel, save])
        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = 8

        let container = NSStackView(views: [error, actions])
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 8
        container.detachesHiddenViews = true
        container.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(container)

        NSLayoutConstraint.activate([
            error.widthAnchor.constraint(equalTo: container.widthAnchor),
            actions.widthAnchor.constraint(equalTo: container.widthAnchor),
            container.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 20),
            container.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -20),
            container.topAnchor.constraint(equalTo: bar.topAnchor, constant: 12),
            container.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -14)
        ])
        return bar
    }

    /// 编辑行使用系统日期控件并外包纸面圆角框，保持与输入框视觉统一。
    private func makeRow(_ event: CountdownEvent) -> CountdownRow {
        let title = NiumaTextField(string: event.title, placeholder: "输入倒计时名称")
        title.delegate = self
        title.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let enabled = NiumaChipButton("启用", checked: event.enabled, target: self, action: #selector(updatePrimary))
        let type = NiumaPopUpButton(items: ["指定时间", "下一次下班"])
        type.selectItem(at: event.type == .fixed ? 0 : 1)
        type.target = self
        type.action = #selector(changeType)

        let date = NSDatePicker()
        date.datePickerElements = [.yearMonthDay, .hourMinute]
        date.datePickerStyle = .textFieldAndStepper
        date.isBordered = false
        date.drawsBackground = false
        date.textColor = NiumaTheme.ink
        date.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
        date.dateValue = event.targetAt ?? Date().addingTimeInterval(86400)

        let dateBox = NiumaCard(style: .paper, cornerRadius: 8, inset: 5, content: date)
        dateBox.isHidden = event.type == .nextWorkEnd
        return CountdownRow(event: event, title: title, enabled: enabled, type: type, date: date, dateBox: dateBox)
    }

    /// 重建结构时保留现有输入控件，不丢失草稿。
    private func rebuild() {
        for view in list.arrangedSubviews {
            list.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        countBadge.text = "\(rows.count) / 20"
        if rows.isEmpty {
            let empty = NiumaUI.caption("当前还没有倒计时事件，在下方选择预设即可添加。")
            list.addArrangedSubview(empty)
            empty.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
            updatePrimary()
            return
        }
        for (index, row) in rows.enumerated() {
            let remove = NiumaButton("删除", symbol: "trash", style: .destructive, size: .compact, target: self, action: #selector(remove(_:)))
            remove.tag = index
            let topLine = NSStackView(views: [row.enabled, row.title, remove])
            topLine.orientation = .horizontal
            topLine.alignment = .centerY
            topLine.spacing = 8

            let bottomLine = NiumaUI.leadingRow([row.type, row.dateBox])
            let itemCard = NiumaCard(style: .soft, cornerRadius: 10, inset: 12, spacing: 8, views: [topLine, bottomLine])
            list.addArrangedSubview(itemCard)
            itemCard.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
        }
        updatePrimary()
    }

    /// 主倒计时选择只包含启用事件，并按标识保留选择。
    @objc private func updatePrimary() {
        let selected = primary.numberOfItems == 0 ? original.menuCountdownID : primary.selectedItem?.representedObject as? String
        primary.removeAllItems()
        primary.addItem(withTitle: "自动选择最近事件")
        for row in rows where row.enabled.state == .on {
            primary.addItem(withTitle: row.title.stringValue)
            primary.lastItem?.representedObject = row.event.id
            if row.event.id == selected {
                primary.select(primary.lastItem)
            }
        }
        primary.needsDisplay = true
    }

    /// 标题修改后同步主事件选项，并保留当前选择。
    func controlTextDidChange(_ notification: Notification) { updatePrimary() }

    /// 规则切换时隐藏无关的固定日期输入。
    @objc private func changeType() {
        for row in rows {
            row.dateBox.isHidden = row.type.indexOfSelectedItem == 1
        }
    }

    /// 自定义输入仅在对应档位可编辑。
    @objc private func changeWidth() {
        width.isEnabled = widthMode.indexOfSelectedItem == 4
        width.needsDisplay = true
    }

    /// 快捷预设只决定初始标题与规则。
    @objc private func add() {
        guard rows.count < 20 else {
            showError("最多添加 20 条倒计时。")
            return
        }
        error.isHidden = true
        rows.append(makeRow(CountdownEvent(
            title: preset.titleOfSelectedItem ?? "自定义",
            type: preset.indexOfSelectedItem == 3 ? .nextWorkEnd : .fixed,
            targetAt: Date().addingTimeInterval(86400)
        )))
        rebuild()
    }

    /// 只移除选中的本地草稿，保存后才生效。
    @objc private func remove(_ sender: NSButton) {
        rows.remove(at: sender.tag)
        rebuild()
    }

    /// 校验与原子保存完成后关闭，失败保留草稿。
    @objc private func save() {
        var next = original
        next.events = rows.map {
            CountdownEvent(
                id: $0.event.id,
                title: $0.title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
                type: $0.type.indexOfSelectedItem == 0 ? .fixed : .nextWorkEnd,
                targetAt: $0.date.dateValue,
                enabled: $0.enabled.state == .on
            )
        }
        next.menuMode = [MenuBarMode.icon, .income, .countdown, .both][mode.indexOfSelectedItem]
        next.menuCountdownID = primary.selectedItem?.representedObject as? String
        let widths: [Double?] = [nil, 80, 120, 180]
        if widthMode.indexOfSelectedItem == 4 {
            guard let value = Double(width.stringValue) else {
                showError("请输入有效宽度。")
                return
            }
            next.menuWidth = value
        } else {
            next.menuWidth = widths[widthMode.indexOfSelectedItem]
        }
        do {
            try onSave(next)
            close()
        } catch {
            showError(error.localizedDescription)
        }
    }

    /// 放弃未保存的事件和布局更改。
    @objc private func cancel() { close() }

    private func showError(_ message: String) {
        error.stringValue = message
        error.isHidden = false
    }
}
