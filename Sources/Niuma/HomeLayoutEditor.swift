import AppKit
import NiumaCore

/// 面板内的轻量操作按钮，保留原生键盘、焦点和辅助功能行为。
@MainActor
final class HomeActionButton: NSButton {
    /// 危险操作用独立的暖色提示，文字和图形同时区分操作。
    private let destructive: Bool
    /// 实际点击区域与圆角底色对齐。
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
    /// 同行按钮等高，不使用系统默认胶囊边距。
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 30) }

    /// 图标只辅助识别，标题仍供键盘与读屏使用。
    init(_ text: String, symbol: String, destructive: Bool = false, target: AnyObject, action: Selector) {
        self.destructive = destructive
        super.init(frame: .zero)
        title = text; self.target = target; self.action = action; isBordered = false
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
        imagePosition = .imageLeading; imageHugsTitle = true
        font = .systemFont(ofSize: 12, weight: .medium)
        contentTintColor = destructive ? NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 1, green: 0.68, blue: 0.63, alpha: 1)
                : NSColor(srgbRed: 0.66, green: 0.24, blue: 0.20, alpha: 1)
        } : PrototypeColors.green
    }
    /// 所有操作都必须在创建时绑定。
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// 浅绿和浅珊瑚色随系统外观切换，按下时加深反馈。
    override func draw(_ dirtyRect: NSRect) {
        let tint = destructive ? NSColor.systemRed : PrototypeColors.green
        let base = destructive ? PrototypeColors.paper : PrototypeColors.soft
        (base.blended(withFraction: isHighlighted ? 0.22 : 0.09, of: tint) ?? base).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
        super.draw(dirtyRect)
    }
}

/// 使用原生双态按钮处理按键与点击，轨道沿用首页主题色。
@MainActor
final class HomeVisibilitySwitch: NSButton {
    /// 键盘聚焦和点击范围覆盖完整开关。
    override var intrinsicContentSize: NSSize { NSSize(width: 42, height: 28) }
    /// 通过圆点位置和轨道颜色共同区分显示状态。
    override func draw(_ dirtyRect: NSRect) {
        let track = NSRect(x: bounds.midX - 18, y: bounds.midY - 10, width: 36, height: 20)
        (state == .on ? PrototypeColors.green : PrototypeColors.muted.withAlphaComponent(0.45)).setFill()
        NSBezierPath(roundedRect: track, xRadius: 10, yRadius: 10).fill()
        PrototypeColors.paper.setFill()
        NSBezierPath(ovalIn: NSRect(x: state == .on ? track.maxX - 18 : track.minX + 2, y: track.minY + 2, width: 16, height: 16)).fill()
    }
}

/// 固定六个槽位，只更换行内容，拖动时不移除正在接收鼠标事件的控件。
@MainActor
final class HomeLayoutEditor: NSStackView {
    /// 仅在点击完成时提交，关闭窗口或取消均丢弃草稿。
    private var draft: HomeLayoutSettings
    /// 由面板负责写入并恢复首页，nil 表示取消。
    private let finish: (HomeLayoutSettings?) -> Void
    /// 每个槽位的可见标签和开关随排序同步更新。
    private var rows: [(label: NSTextField, toggle: HomeVisibilitySwitch)] = []
    /// 拖动中的组件按身份追踪，避免连续跨越多行时移动错误的项目。
    private var dragged: HomeComponent?

    /// 复用菜单栏面板而不打开另一个导致失焦的窗口。
    init(layout: HomeLayoutSettings, finish: @escaping (HomeLayoutSettings?) -> Void) {
        draft = layout; self.finish = finish
        super.init(frame: .zero)
        orientation = .vertical; alignment = .leading; spacing = 10
        let heading = NSTextField(labelWithString: "编辑首页")
        heading.font = .systemFont(ofSize: 17, weight: .semibold); heading.textColor = PrototypeColors.ink
        let reset = NSButton(title: "恢复默认", target: self, action: #selector(resetLayout))
        reset.isBordered = false; reset.contentTintColor = PrototypeColors.green
        addLine([heading, NSView(), reset])
        let hint = NSTextField(labelWithString: "拖动左侧手柄调整顺序，关闭开关只会隐藏组件。")
        hint.font = .systemFont(ofSize: 11); hint.textColor = PrototypeColors.muted; addArrangedSubview(hint)
        for index in draft.order.indices {
            let grip = NSImageView(image: NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: "拖动排序")!)
            grip.contentTintColor = PrototypeColors.muted
            grip.widthAnchor.constraint(equalToConstant: 28).isActive = true
            grip.heightAnchor.constraint(equalToConstant: 36).isActive = true
            grip.addGestureRecognizer(NSPanGestureRecognizer(target: self, action: #selector(reorder(_:))))
            let label = NSTextField(labelWithString: "")
            label.font = .systemFont(ofSize: 13, weight: .medium)
            let toggle = HomeVisibilitySwitch(title: "", target: self, action: #selector(toggleVisibility(_:)))
            toggle.tag = index; toggle.isBordered = false; toggle.setButtonType(.pushOnPushOff)
            toggle.setAccessibilityRole(.checkBox)
            let arrows = [-1, 1].map { step in
                let arrow = NSButton(image: NSImage(systemSymbolName: step < 0 ? "chevron.up" : "chevron.down", accessibilityDescription: nil)!, target: self, action: #selector(move(_:)))
                arrow.tag = index * 2 + (step < 0 ? 0 : 1); arrow.isBordered = false
                arrow.isEnabled = draft.order.indices.contains(index + step)
                arrow.setAccessibilityLabel(step < 0 ? "上移" : "下移")
                arrow.contentTintColor = PrototypeColors.green
                arrow.widthAnchor.constraint(equalToConstant: 24).isActive = true
                return arrow
            }
            rows.append((label, toggle))
            addLine([grip, label, NSView()] + arrows + [toggle])
        }
        addLine([HomeActionButton("取消", symbol: "xmark", target: self, action: #selector(cancel)),
                 HomeActionButton("完成", symbol: "checkmark", target: self, action: #selector(save))], equal: true)
        refreshRows()
    }
    /// 编辑器需要调用方提供当前布局。
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// 所有操作行与首页左右边界对齐。
    private func addLine(_ children: [NSView], equal: Bool = false) {
        let line = NSStackView(views: children); line.spacing = 8
        if equal { line.distribution = .fillEqually }
        addArrangedSubview(line); line.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }

    /// 重排后开关跟随组件，不跟随槽位。
    private func refreshRows() {
        for (index, row) in rows.enumerated() {
            let item = draft.order[index]
            row.label.stringValue = item.title
            row.label.textColor = item == dragged ? PrototypeColors.green : draft.hidden.contains(item) ? PrototypeColors.muted : PrototypeColors.ink
            row.toggle.state = draft.hidden.contains(item) ? .off : .on
            row.toggle.setAccessibilityLabel("显示" + item.title)
            row.toggle.setAccessibilityValue(row.toggle.state == .on ? 1 : 0)
        }
    }

    /// 拖至最近的目标行时即时重排，向上下边界拖动时停在首尾。
    @objc private func reorder(_ gesture: NSPanGestureRecognizer) {
        if gesture.state == .began, let line = gesture.view?.superview,
           let index = rows.firstIndex(where: { $0.label.superview === line }) { dragged = draft.order[index] }
        guard let dragged, let from = draft.order.firstIndex(of: dragged) else { return }
        if gesture.state == .began || gesture.state == .changed {
            let y = gesture.location(in: self).y
            let centers = rows.map { $0.label.convert($0.label.bounds, to: self).midY }
            if let to = centers.indices.min(by: { abs(centers[$0] - y) < abs(centers[$1] - y) }), to != from {
                draft.order.insert(draft.order.remove(at: from), at: to)
            }
        } else { self.dragged = nil }
        refreshRows()
    }

    /// 上下箭头提供非拖动的等效排序方式。
    @objc private func move(_ sender: NSButton) {
        let index = sender.tag / 2
        draft.order.swapAt(index, index + (sender.tag.isMultiple(of: 2) ? -1 : 1)); refreshRows()
    }
    /// 隐藏只改变草稿，不触碰相关业务设置。
    @objc private func toggleVisibility(_ sender: HomeVisibilitySwitch) {
        let item = draft.order[sender.tag]
        if sender.state == .on { draft.hidden.remove(item) } else { draft.hidden.insert(item) }
        refreshRows()
    }
    /// 恢复默认后仍允许取消。
    @objc private func resetLayout() { draft = HomeLayoutSettings(); refreshRows() }
    /// 返回首页并保留原布局。
    @objc private func cancel() { finish(nil) }
    /// 仅在明确确认后交给控制器保存。
    @objc private func save() { finish(draft) }
}
