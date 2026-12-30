import AppKit
import NiumaCore

/// 统一的倒计时目标选择组件，将规则切换（指定时间 / 下一次下班）与日历时间选择收拢到单一控件与弹窗中。
@MainActor
final class CountdownTargetPicker: NSButton, NSPopoverDelegate {
    /// 当前选中的倒计时规则。
    private(set) var countdownType: CountdownType
    /// 当前选中的目标时刻；初始化时原样保留传入值，仅在用户主动编辑时规整秒数。
    private(set) var targetDate: Date
    /// 规则或时间发生变化时的通知回调。
    var onChange: (() -> Void)?

    /// 当前打开的弹出选择面板。
    private var popover: NSPopover?
    /// 当前弹出面板的视图控制器，供外层生命周期或测试访问。
    private(set) var popoverController: CountdownTargetPopoverController?

    /// 复用本地日期时间格式器，保持触发器展示与无障碍文案一致。
    private static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar.autoupdatingCurrent
        formatter.timeZone = Calendar.autoupdatingCurrent.timeZone
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        return formatter
    }()

    override var isFlipped: Bool { true }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    /// 弹出选择面板是否处于展示状态。
    var isPopoverShown: Bool { popover?.isShown == true }

    /// 创建一个统一的目标时间选择控件。
    init(type: CountdownType, date: Date) {
        self.countdownType = type
        self.targetDate = date
        super.init(frame: .zero)
        isBordered = false
        focusRingType = .none
        target = self
        action = #selector(togglePopover)
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setAccessibilityIdentifier("countdownTargetPicker")
        setAccessibilityRole(.popUpButton)
        updateAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// 关闭当前弹出面板并恢复触发器边框样式。
    func dismissPopover() {
        guard let current = popover else { return }
        popover = nil
        popoverController = nil
        if current.isShown {
            current.performClose(nil)
        }
        needsDisplay = true
    }

    /// 更新当前规则与目标时间，同步无障碍标签、尺寸与外观。
    func update(type: CountdownType, date: Date) {
        countdownType = type
        targetDate = date
        updateAccessibility()
        invalidateIntrinsicContentSize()
        needsDisplay = true
        onChange?()
    }

    override var intrinsicContentSize: NSSize {
        let textWidth = ceil(displayAttributedString(disabledAlpha: 1).size().width)
        return NSSize(width: max(244, textWidth + 62), height: 32)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        popover?.appearance = window?.effectiveAppearance
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let disabledAlpha: CGFloat = isEnabled ? 1 : 0.48
        let active = isEnabled && (isPopoverShown || window?.firstResponder === self)
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        let fill = (!isEnabled || isHighlighted) ? NiumaTheme.soft : NiumaTheme.paper
        fill.withAlphaComponent(disabledAlpha).setFill()
        path.fill()
        (active ? NiumaTheme.green : NiumaTheme.line).withAlphaComponent(disabledAlpha).setStroke()
        path.lineWidth = active ? 1.5 : 1
        path.stroke()

        let iconName = countdownType == .fixed ? "calendar.badge.clock" : "clock.arrow.circlepath"
        let iconColor = NiumaTheme.green.withAlphaComponent(disabledAlpha)
        var textX: CGFloat = 10
        if let symbol = NSImage(systemSymbolName: iconName, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium)) {
            let iconSize = symbol.size
            let iconRect = NSRect(
                x: 10,
                y: (bounds.height - iconSize.height) / 2,
                width: iconSize.width,
                height: iconSize.height
            )
            let tinted = NSImage(size: iconSize, flipped: false) { r in
                symbol.draw(in: r)
                iconColor.set()
                r.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            textX = iconRect.maxX + 7
        }

        let attr = displayAttributedString(disabledAlpha: disabledAlpha)
        let textSize = attr.size()
        let maxTextWidth = max(0, bounds.maxX - textX - 28)
        let textRect = NSRect(
            x: textX,
            y: (bounds.height - textSize.height) / 2,
            width: maxTextWidth,
            height: textSize.height
        )
        attr.draw(in: textRect)

        let chevronX = bounds.maxX - 15
        let midY = bounds.midY
        let chevron = NSBezierPath()
        if isPopoverShown {
            chevron.move(to: NSPoint(x: chevronX - 4, y: midY + 2))
            chevron.line(to: NSPoint(x: chevronX, y: midY - 2.2))
            chevron.line(to: NSPoint(x: chevronX + 4, y: midY + 2))
        } else {
            chevron.move(to: NSPoint(x: chevronX - 4, y: midY - 2))
            chevron.line(to: NSPoint(x: chevronX, y: midY + 2.2))
            chevron.line(to: NSPoint(x: chevronX + 4, y: midY - 2))
        }
        chevron.lineWidth = 1.35
        chevron.lineCapStyle = .round
        chevron.lineJoinStyle = .round
        iconColor.setStroke()
        chevron.stroke()
    }

    /// 打开或收起目标时间弹出面板。
    @objc private func togglePopover() {
        if isPopoverShown {
            dismissPopover()
            return
        }
        let controller = CountdownTargetPopoverController(
            type: countdownType,
            date: targetDate,
            onUpdate: { [weak self] newType, newDate in
                self?.update(type: newType, date: newDate)
            },
            onDone: { [weak self] in
                self?.dismissPopover()
            }
        )
        let nextPopover = NSPopover()
        nextPopover.behavior = .transient
        nextPopover.animates = true
        nextPopover.delegate = self
        nextPopover.appearance = window?.effectiveAppearance
        nextPopover.contentViewController = controller
        controller.bindPopover(nextPopover)

        popover = nextPopover
        popoverController = controller
        nextPopover.show(relativeTo: bounds, of: self, preferredEdge: .maxY)
        controller.updatePopoverSize()
        needsDisplay = true
    }

    /// 弹出面板关闭后清理引用并刷新触发器描边与箭头方向。
    func popoverDidClose(_ notification: Notification) {
        popover = nil
        popoverController = nil
        needsDisplay = true
    }

    /// 生成当前模式对应的触发器富文本。
    private func displayAttributedString(disabledAlpha: CGFloat) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let result = NSMutableAttributedString()
        if countdownType == .fixed {
            result.append(NSAttributedString(
                string: "指定时间 · ",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                    .foregroundColor: NiumaTheme.muted.withAlphaComponent(disabledAlpha),
                    .paragraphStyle: paragraph
                ]
            ))
            let calendar = Calendar.autoupdatingCurrent
            Self.displayFormatter.calendar = calendar
            Self.displayFormatter.timeZone = calendar.timeZone
            result.append(NSAttributedString(
                string: Self.displayFormatter.string(from: targetDate),
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium),
                    .foregroundColor: NiumaTheme.ink.withAlphaComponent(disabledAlpha),
                    .paragraphStyle: paragraph
                ]
            ))
        } else {
            result.append(NSAttributedString(
                string: "下一次下班",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
                    .foregroundColor: NiumaTheme.ink.withAlphaComponent(disabledAlpha),
                    .paragraphStyle: paragraph
                ]
            ))
            result.append(NSAttributedString(
                string: " · 沿用每周作息",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11.5, weight: .regular),
                    .foregroundColor: NiumaTheme.muted.withAlphaComponent(disabledAlpha),
                    .paragraphStyle: paragraph
                ]
            ))
        }
        return result
    }

    /// 同步无障碍可读文案，方便键盘与读屏识别当前目标规则和时间。
    private func updateAccessibility() {
        if countdownType == .fixed {
            let calendar = Calendar.autoupdatingCurrent
            Self.displayFormatter.calendar = calendar
            Self.displayFormatter.timeZone = calendar.timeZone
            setAccessibilityLabel("目标时间：指定时间 \(Self.displayFormatter.string(from: targetDate))")
        } else {
            setAccessibilityLabel("目标时间：下一次下班")
        }
    }
}

/// 弹窗顶部的双段模式切换器。
@MainActor
private final class CountdownModeSwitch: NSView {
    /// 切换模式时回调新规则。
    var onSelect: ((CountdownType) -> Void)?
    /// 当前选中模式。
    private(set) var selectedType: CountdownType
    /// 指定时间段按钮。
    let fixedButton: ModeSegmentButton
    /// 下一次下班段按钮。
    let workEndButton: ModeSegmentButton

    init(type: CountdownType) {
        self.selectedType = type
        self.fixedButton = ModeSegmentButton("指定时间", selected: type == .fixed)
        self.workEndButton = ModeSegmentButton("下一次下班", selected: type == .nextWorkEnd)
        super.init(frame: .zero)

        fixedButton.target = self
        fixedButton.action = #selector(selectFixed)
        workEndButton.target = self
        workEndButton.action = #selector(selectWorkEnd)

        let stack = NSStackView(views: [fixedButton, workEndButton])
        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 30),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NiumaTheme.soft.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    @objc private func selectFixed() { updateSelection(.fixed, notify: true) }
    @objc private func selectWorkEnd() { updateSelection(.nextWorkEnd, notify: true) }

    /// 更新高亮态并按需通知外层切换内容区。
    func updateSelection(_ type: CountdownType, notify: Bool) {
        guard selectedType != type || !notify else { return }
        selectedType = type
        fixedButton.isSegmentSelected = type == .fixed
        workEndButton.isSegmentSelected = type == .nextWorkEnd
        if notify { onSelect?(type) }
    }
}

/// 分段切换器内部单个按钮，高亮态呈现纸面胶囊。
@MainActor
private final class ModeSegmentButton: NSButton {
    var isSegmentSelected: Bool {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    init(_ title: String, selected: Bool) {
        self.isSegmentSelected = selected
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        focusRingType = .none
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        if isSegmentSelected {
            let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            NiumaTheme.paper.setFill()
            path.fill()
            NiumaTheme.line.setStroke()
            path.lineWidth = 1
            path.stroke()
        } else if isHighlighted {
            NiumaTheme.paper.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }

        let font = NSFont.systemFont(ofSize: 12, weight: isSegmentSelected ? .semibold : .regular)
        let color = isSegmentSelected ? NiumaTheme.green : NiumaTheme.muted
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(
            in: NSRect(x: 0, y: (bounds.height - size.height) / 2, width: bounds.width, height: size.height),
            withAttributes: attrs
        )
    }
}

/// 日历切换月份使用的紧凑图标按钮。
@MainActor
private final class CalendarNavButton: NSButton {
    override var isFlipped: Bool { true }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    init(symbol: String, accessibilityLabel: String, target: AnyObject?, action: Selector?) {
        super.init(frame: .zero)
        title = ""
        isBordered = false
        focusRingType = .none
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: accessibilityLabel)?
            .withSymbolConfiguration(.init(pointSize: 11.5, weight: .semibold))
        self.target = target
        self.action = action
        setAccessibilityLabel(accessibilityLabel)
        widthAnchor.constraint(equalToConstant: 28).isActive = true
        heightAnchor.constraint(equalToConstant: 28).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted {
            NiumaTheme.soft.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        }
        guard let image else { return }
        let size = image.size
        let rect = NSRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        let tinted = NSImage(size: size, flipped: false) { r in
            image.draw(in: r)
            NiumaTheme.green.set()
            r.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.4, respectFlipped: true, hints: nil)
    }
}

/// 日历网格中的单个日期单元格，支持悬停、选中与今天标记。
@MainActor
private final class CalendarDayCell: NSButton {
    /// 单元格对应的公历年月日。
    var dayComponents: (year: Int, month: Int, day: Int) = (2026, 1, 1)
    /// 是否属于当前展示的月份。
    var isInCurrentMonth = true
    /// 是否为当前选中日期。
    var isSelectedDay = false
    /// 是否为今天。
    var isToday = false
    /// 指针是否悬停。
    private var isHovered = false
    /// 复用悬停追踪区域。
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        focusRingType = .none
        widthAnchor.constraint(equalToConstant: 34).isActive = true
        heightAnchor.constraint(equalToConstant: 28).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    /// 刷新单元格内容与视觉状态，避免重建网格视图。
    func configure(year: Int, month: Int, day: Int, inCurrentMonth: Bool, selected: Bool, today: Bool) {
        dayComponents = (year, month, day)
        isInCurrentMonth = inCurrentMonth
        isSelectedDay = selected
        isToday = today
        title = "\(day)"
        setAccessibilityLabel("\(year)年\(month)月\(day)日")
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
        let textColor: NSColor
        let weight: NSFont.Weight

        if isSelectedDay {
            NiumaTheme.green.setFill()
            path.fill()
            textColor = NiumaTheme.onGreen
            weight = .semibold
        } else if isToday {
            NiumaTheme.tint.setFill()
            path.fill()
            NiumaTheme.green.setStroke()
            path.lineWidth = 1
            path.stroke()
            textColor = NiumaTheme.green
            weight = .semibold
        } else {
            if isHovered || isHighlighted {
                NiumaTheme.soft.setFill()
                path.fill()
            }
            textColor = isInCurrentMonth ? NiumaTheme.ink : NiumaTheme.muted.withAlphaComponent(0.45)
            weight = .regular
        }

        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: weight)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paragraph
        ]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(
            in: NSRect(x: 0, y: (bounds.height - size.height) / 2, width: bounds.width, height: size.height),
            withAttributes: attrs
        )
    }
}

/// 统一目标时间弹窗控制器，同时承载规则切换、日历、时间选择与排班说明。
@MainActor
final class CountdownTargetPopoverController: NSViewController {
    private static let popoverWidth: CGFloat = 278

    /// 使用周一为每周首日的本地日历计算网格。
    private let calendar: Calendar = {
        var cal = Calendar.autoupdatingCurrent
        cal.firstWeekday = 2
        return cal
    }()

    /// 当前编辑的倒计时规则。
    private var countdownType: CountdownType
    /// 当前编辑的本地日期时间。
    private var selectedDate: Date
    /// 当前日历视图展示的年份。
    private var displayedYear: Int
    /// 当前日历视图展示的月份（1–12）。
    private var displayedMonth: Int
    /// 年份下拉当前覆盖的闭区间，跨界浏览时动态重建。
    private var yearRange: ClosedRange<Int> = 1970...1970
    /// 持有弱引用以在模式切换时同步调整弹窗高度。
    private weak var hostPopover: NSPopover?

    /// 每次规则或日期时间变更时通知外部。
    private let onUpdate: (CountdownType, Date) -> Void
    /// 点击完成按钮时收起弹窗。
    private let onDone: () -> Void

    /// 顶部模式切换器。
    private let modeSwitch: CountdownModeSwitch
    /// 固定时间表单容器。
    private let fixedContainer = NSStackView()
    /// 下一次下班说明容器。
    private let workEndContainer = NSStackView()
    /// 年份选择下拉。
    private let yearPopup = NiumaPopUpButton(minWidth: 82, height: 28, monospaced: true)
    /// 月份选择下拉。
    private let monthPopup = NiumaPopUpButton(items: (1...12).map { "\($0)月" }, minWidth: 64, height: 28, monospaced: true)
    /// 6×7 固定复用的日期单元格。
    private var dayCells: [CalendarDayCell] = []
    /// 小时选择下拉。
    private let hourPopup = NiumaPopUpButton(items: (0...23).map { String(format: "%02d", $0) }, minWidth: 58, height: 28, monospaced: true)
    /// 分钟选择下拉。
    private let minutePopup = NiumaPopUpButton(items: (0...59).map { String(format: "%02d", $0) }, minWidth: 58, height: 28, monospaced: true)

    /// 初始化弹窗草稿状态。
    init(
        type: CountdownType,
        date: Date,
        onUpdate: @escaping (CountdownType, Date) -> Void,
        onDone: @escaping () -> Void
    ) {
        self.countdownType = type
        self.selectedDate = date
        self.onUpdate = onUpdate
        self.onDone = onDone
        let comps = calendar.dateComponents([.year, .month], from: date)
        self.displayedYear = comps.year ?? 2026
        self.displayedMonth = comps.month ?? 1
        self.modeSwitch = CountdownModeSwitch(type: type)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// 绑定承载此控制器的弹窗实例。
    func bindPopover(_ popover: NSPopover) {
        hostPopover = popover
    }

    override func loadView() {
        let root = NSView()
        root.translatesAutoresizingMaskIntoConstraints = false
        view = root

        let mainStack = NSStackView()
        mainStack.orientation = .vertical
        mainStack.alignment = .leading
        mainStack.spacing = 10
        mainStack.detachesHiddenViews = true
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(mainStack)

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: Self.popoverWidth),
            mainStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            mainStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            mainStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            mainStack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])

        modeSwitch.onSelect = { [weak self] nextType in
            guard let self else { return }
            self.countdownType = nextType
            self.syncModeVisibility()
            self.updatePopoverSize()
            self.onUpdate(self.countdownType, self.selectedDate)
        }
        mainStack.addArrangedSubview(modeSwitch)
        modeSwitch.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

        buildFixedContainer()
        buildWorkEndContainer()

        mainStack.addArrangedSubview(fixedContainer)
        mainStack.addArrangedSubview(workEndContainer)
        fixedContainer.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true
        workEndContainer.widthAnchor.constraint(equalTo: mainStack.widthAnchor).isActive = true

        syncTimeControls()
        rebuildYearItemsIfNeeded(for: displayedYear)
        refreshCalendar()
        syncModeVisibility()
        root.layoutSubtreeIfNeeded()
        preferredContentSize = NSSize(width: Self.popoverWidth, height: ceil(root.fittingSize.height))
    }

    /// 切换模式后重新计算并同步弹窗高度。
    func updatePopoverSize() {
        view.layoutSubtreeIfNeeded()
        let size = NSSize(width: Self.popoverWidth, height: ceil(view.fittingSize.height))
        preferredContentSize = size
        hostPopover?.contentSize = size
    }

    /// 搭建固定时间模式的日历、时分选择与底部操作栏。
    private func buildFixedContainer() {
        fixedContainer.orientation = .vertical
        fixedContainer.alignment = .leading
        fixedContainer.spacing = 10
        fixedContainer.detachesHiddenViews = true

        let prevButton = CalendarNavButton(
            symbol: "chevron.left",
            accessibilityLabel: "上个月",
            target: self,
            action: #selector(previousMonth)
        )
        let nextButton = CalendarNavButton(
            symbol: "chevron.right",
            accessibilityLabel: "下个月",
            target: self,
            action: #selector(nextMonth)
        )
        yearPopup.setAccessibilityIdentifier("countdownYearPopup")
        yearPopup.target = self
        yearPopup.action = #selector(yearOrMonthChanged)
        monthPopup.setAccessibilityIdentifier("countdownMonthPopup")
        monthPopup.target = self
        monthPopup.action = #selector(yearOrMonthChanged)

        let calendarHeader = NSStackView(views: [prevButton, NSView(), yearPopup, monthPopup, NSView(), nextButton])
        calendarHeader.orientation = .horizontal
        calendarHeader.alignment = .centerY
        calendarHeader.spacing = 6

        let weekdayRow = NSStackView()
        weekdayRow.orientation = .horizontal
        weekdayRow.distribution = .fillEqually
        weekdayRow.spacing = 2
        for name in ["一", "二", "三", "四", "五", "六", "日"] {
            let label = NSTextField(labelWithString: name)
            label.alignment = .center
            label.font = .systemFont(ofSize: 11, weight: .medium)
            label.textColor = NiumaTheme.muted
            weekdayRow.addArrangedSubview(label)
        }

        let grid = NSStackView()
        grid.orientation = .vertical
        grid.alignment = .leading
        grid.spacing = 2
        dayCells = []
        for _ in 0..<6 {
            let weekRow = NSStackView()
            weekRow.orientation = .horizontal
            weekRow.spacing = 2
            for _ in 0..<7 {
                let cell = CalendarDayCell(frame: .zero)
                cell.target = self
                cell.action = #selector(selectDay(_:))
                dayCells.append(cell)
                weekRow.addArrangedSubview(cell)
            }
            grid.addArrangedSubview(weekRow)
        }

        let divider = NiumaDivider()

        hourPopup.setAccessibilityIdentifier("countdownHourPopup")
        hourPopup.target = self
        hourPopup.action = #selector(timeChanged)
        minutePopup.setAccessibilityIdentifier("countdownMinutePopup")
        minutePopup.target = self
        minutePopup.action = #selector(timeChanged)
        let colon = NSTextField(labelWithString: ":")
        colon.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        colon.textColor = NiumaTheme.muted
        let timeRow = NiumaUI.splitRow(
            label: NiumaUI.fieldLabel("时间"),
            controls: [hourPopup, colon, minutePopup],
            spacing: 6
        )

        let todayButton = NiumaButton("今天", style: .ghost, size: .compact, target: self, action: #selector(pickToday))
        let doneButton = NiumaButton("完成", style: .primary, size: .compact, target: self, action: #selector(finish))
        let footerRow = NSStackView(views: [todayButton, NSView(), doneButton])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = 8

        for item in [calendarHeader, weekdayRow, grid, divider, timeRow, footerRow] {
            fixedContainer.addArrangedSubview(item)
            if item !== grid {
                item.widthAnchor.constraint(equalTo: fixedContainer.widthAnchor).isActive = true
            }
        }
    }

    /// 搭建下一次下班模式的排班说明与底部操作栏。
    private func buildWorkEndContainer() {
        workEndContainer.orientation = .vertical
        workEndContainer.alignment = .leading
        workEndContainer.spacing = 10
        workEndContainer.detachesHiddenViews = true

        let note = NSTextField(wrappingLabelWithString: "沿用「工资与作息」中已保存的每周排班和下班时间，每次下班后自动衔接下一个工作日。")
        note.font = .systemFont(ofSize: 12)
        note.textColor = NiumaTheme.muted
        let card = NiumaCard(style: .soft, cornerRadius: 8, inset: 10, content: note)

        let doneButton = NiumaButton("完成", style: .primary, size: .compact, target: self, action: #selector(finish))
        let footerRow = NSStackView(views: [NSView(), doneButton])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY

        for item in [card, footerRow] {
            workEndContainer.addArrangedSubview(item)
            item.widthAnchor.constraint(equalTo: workEndContainer.widthAnchor).isActive = true
        }
    }

    /// 依据当前规则显示对应内容容器。
    private func syncModeVisibility() {
        fixedContainer.isHidden = countdownType != .fixed
        workEndContainer.isHidden = countdownType != .nextWorkEnd
    }

    /// 同步时分下拉选中项。
    private func syncTimeControls() {
        let comps = calendar.dateComponents([.hour, .minute], from: selectedDate)
        hourPopup.selectItem(at: max(0, min(23, comps.hour ?? 0)))
        minutePopup.selectItem(at: max(0, min(59, comps.minute ?? 0)))
    }

    /// 按需更新年份下拉范围，确保当前展示与已选年份始终可选。
    private func rebuildYearItemsIfNeeded(for requiredYear: Int) {
        let currentYear = calendar.component(.year, from: Date())
        let selectedYear = calendar.component(.year, from: selectedDate)
        let targetMin = max(1970, min(currentYear - 1, selectedYear, requiredYear))
        let targetMax = min(9999, max(currentYear + 15, selectedYear, requiredYear))
        if yearPopup.numberOfItems == 0 || targetMin < yearRange.lowerBound || targetMax > yearRange.upperBound {
            yearRange = targetMin...targetMax
            yearPopup.removeAllItems()
            yearPopup.addItems(withTitles: yearRange.map { "\($0)年" })
        }
    }

    /// 刷新年月下拉和 6×7 日期单元格内容。
    private func refreshCalendar() {
        rebuildYearItemsIfNeeded(for: displayedYear)
        yearPopup.selectItem(at: max(0, min(yearPopup.numberOfItems - 1, displayedYear - yearRange.lowerBound)))
        monthPopup.selectItem(at: max(0, min(11, displayedMonth - 1)))

        let selectedComps = calendar.dateComponents([.year, .month, .day], from: selectedDate)
        let todayComps = calendar.dateComponents([.year, .month, .day], from: Date())

        var firstDayComps = DateComponents()
        firstDayComps.calendar = calendar
        firstDayComps.timeZone = calendar.timeZone
        firstDayComps.year = displayedYear
        firstDayComps.month = displayedMonth
        firstDayComps.day = 1
        guard let firstOfMonth = calendar.date(from: firstDayComps) else { return }

        // 周一=0，周二=1，...，周日=6
        let weekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingOffset = (weekday - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leadingOffset, to: firstOfMonth) else { return }

        for (index, cell) in dayCells.enumerated() {
            guard let cellDate = calendar.date(byAdding: .day, value: index, to: gridStart) else { continue }
            let c = calendar.dateComponents([.year, .month, .day], from: cellDate)
            let y = c.year ?? displayedYear
            let m = c.month ?? displayedMonth
            let d = c.day ?? 1
            let inCurrent = (y == displayedYear && m == displayedMonth)
            let isSelected = (y == selectedComps.year && m == selectedComps.month && d == selectedComps.day)
            let isToday = (y == todayComps.year && m == todayComps.month && d == todayComps.day)
            cell.configure(year: y, month: m, day: d, inCurrentMonth: inCurrent, selected: isSelected, today: isToday)
        }
    }

    /// 构造安全本地日期时刻，避开夏令时跃迁导致的空值。
    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = 0
        if let exact = calendar.date(from: components) {
            return exact
        }
        return calendar.nextDate(
            after: selectedDate.addingTimeInterval(-3600),
            matching: components,
            matchingPolicy: .nextTimePreservingSmallerComponents
        ) ?? selectedDate
    }

    /// 读取当前选择的时分。
    private func selectedHourAndMinute() -> (hour: Int, minute: Int) {
        (max(0, hourPopup.indexOfSelectedItem), max(0, minutePopup.indexOfSelectedItem))
    }

    /// 切换展示月份（支持跨年并夹紧 1970–9999 年）。
    private func shiftMonth(by delta: Int) {
        var total = displayedYear * 12 + (displayedMonth - 1) + delta
        total = max(1970 * 12, min(9999 * 12 + 11, total))
        displayedYear = total / 12
        displayedMonth = total % 12 + 1
        refreshCalendar()
    }

    @objc private func previousMonth() { shiftMonth(by: -1) }
    @objc private func nextMonth() { shiftMonth(by: 1) }

    @objc private func yearOrMonthChanged() {
        let yearIndex = yearPopup.indexOfSelectedItem
        let monthIndex = monthPopup.indexOfSelectedItem
        guard yearIndex >= 0, yearIndex < yearRange.count, (0...11).contains(monthIndex) else { return }
        displayedYear = yearRange.lowerBound + yearIndex
        displayedMonth = monthIndex + 1
        refreshCalendar()
    }

    @objc private func selectDay(_ sender: CalendarDayCell) {
        let (y, m, d) = sender.dayComponents
        let (h, min) = selectedHourAndMinute()
        selectedDate = makeDate(year: y, month: m, day: d, hour: h, minute: min)
        displayedYear = y
        displayedMonth = m
        refreshCalendar()
        onUpdate(.fixed, selectedDate)
    }

    @objc private func timeChanged() {
        let dayComps = calendar.dateComponents([.year, .month, .day], from: selectedDate)
        let (h, min) = selectedHourAndMinute()
        selectedDate = makeDate(
            year: dayComps.year ?? displayedYear,
            month: dayComps.month ?? displayedMonth,
            day: dayComps.day ?? 1,
            hour: h,
            minute: min
        )
        onUpdate(.fixed, selectedDate)
    }

    @objc private func pickToday() {
        let today = calendar.dateComponents([.year, .month, .day], from: Date())
        let y = today.year ?? displayedYear
        let m = today.month ?? displayedMonth
        let d = today.day ?? 1
        let (h, min) = selectedHourAndMinute()
        selectedDate = makeDate(year: y, month: m, day: d, hour: h, minute: min)
        displayedYear = y
        displayedMonth = m
        refreshCalendar()
        onUpdate(.fixed, selectedDate)
    }

    @objc private func finish() {
        onDone()
    }
}
