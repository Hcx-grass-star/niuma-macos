import AppKit
import NiumaCore

/// 使用语义颜色绘制轻量圆角卡片，随系统外观更新而无需背景动画。
@MainActor
private final class IncomePanelSurface: NSView {
    /// 收入沿用低饱和强调色，倒计时与首页快捷卡片共用浅绿底。
    let accented: Bool

    /// 创建普通原生容器，不添加图像缓存或额外刷新任务。
    init(accented: Bool) {
        self.accented = accented
        super.init(frame: .zero)
    }

    /// 卡片仅由代码创建。
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// 仅收入卡片保留描边，倒计时不再绘制白色系统面板。
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        (accented ? NSColor.systemGreen.withAlphaComponent(0.065) : PrototypeColors.soft).setFill()
        path.fill()
        guard accented else { return }
        NSColor.separatorColor.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 0.5
        path.stroke()
    }
}

/// 每条倒计时是一整行可操作的原生按钮，读屏和悬停仍提供完整标题与时间。
@MainActor
private final class CountdownRow: NSButton {
    /// 仅在真正展示倒计时时取图，六个场景共享同一份图集。
    private static let icons: [NSImage] = {
        guard let url = CountdownEvent.iconSheetURL,
              let sheet = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        return (0..<6).compactMap { i in
            let rect = CGRect(x: i % 2 * 512, y: i / 2 * 512, width: 512, height: 512)
            return sheet.cropping(to: rect).map { NSImage(cgImage: $0, size: NSSize(width: 44, height: 44)) }
        }
    }()
    /// 目标日期使用本地时区，不把时区差误算为剩余天数。
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = .autoupdatingCurrent; formatter.dateFormat = "yyyy 年 M 月 d 日"
        return formatter
    }()
    /// 左侧次级文案标记目标日期。
    private var date = ""
    /// 右侧主值：跨天突出天数，当天突出时分秒。
    private var remaining = ""
    /// 跨天时仍保留小时和分钟精度。
    private var clock = ""
    /// 同名事件也可能从固定日期切换为下班规则，需要重新匹配图标。
    private var eventType: CountdownType?
    /// 按原生坐标从上到下绘制两行内容。
    override var isFlipped: Bool { true }
    /// 长标题不撑大固定宽度的面板。
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 52) }
    /// 点击区域与实际绘制边界一致。
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    /// 匹配常见场景，不改动用户的事件名称和倒计时规则。
    private func iconIndex(_ event: CountdownEvent) -> Int {
        if event.type == .nextWorkEnd { return 4 }
        let groups = [["春节", "过年", "除夕", "新年"], ["旅行", "旅游", "出发", "放假", "度假"],
                      ["发薪", "工资", "发钱", "奖金"], ["生日", "纪念日"], ["下班", "休息", "周末"]]
        return groups.firstIndex { $0.contains(where: event.title.contains) } ?? 5
    }

    /// 直接使用引擎的秒数和状态，只有显示内容变化才重绘。
    func update(_ snapshot: CountdownSnapshot) {
        let target = snapshot.targetAt.map { Self.dateFormatter.string(from: $0) } ?? ""
        let detail = snapshot.detailText
        let summary = snapshot.event.title + "：" + detail + "  " + target
        guard toolTip != summary || eventType != snapshot.event.type else { return }
        if title != snapshot.event.title || eventType != snapshot.event.type {
            eventType = snapshot.event.type
            title = snapshot.event.title
            if Self.icons.count == 6 { image = Self.icons[iconIndex(snapshot.event)] }
        }
        date = target; remaining = detail; clock = ""
        if snapshot.remainingSeconds >= 86400 {
            remaining = "还剩 \(snapshot.remainingSeconds / 86400) 天"
            clock = String(detail.suffix(5))
        }
        toolTip = summary; setAccessibilityLabel(summary); needsDisplay = true
    }

    /// 时间右对齐且数字等宽，标题过长时优先保留右侧读数。
    override func draw(_ dirtyRect: NSRect) {
        if isHighlighted || window?.firstResponder === self {
            PrototypeColors.green.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        }
        image?.draw(in: NSRect(x: 0, y: 4, width: 44, height: 44), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let left: CGFloat = image == nil ? 6 : 50
        let right = bounds.width - 7
        let font = NSFont.monospacedDigitSystemFont(ofSize: date.isEmpty ? 11 : 14, weight: .semibold)
        let width = min(right * 0.49, ceil((remaining as NSString).size(withAttributes: [.font: font]).width) + 2)
        let line = NSMutableParagraphStyle(); line.lineBreakMode = .byTruncatingTail
        let nameWidth = max(0, right - width - left - 8)
        (title as NSString).draw(in: NSRect(x: left, y: date.isEmpty ? 17 : 8, width: nameWidth, height: 18),
            withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: PrototypeColors.ink, .paragraphStyle: line])
        let small = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        (date as NSString).draw(in: NSRect(x: left, y: 30, width: right - left - 48, height: 15),
            withAttributes: [.font: small, .foregroundColor: PrototypeColors.muted, .paragraphStyle: line])
        line.alignment = .right
        (remaining as NSString).draw(in: NSRect(x: right - width, y: clock.isEmpty ? 17 : 7, width: width, height: 20),
            withAttributes: [.font: font, .foregroundColor: PrototypeColors.green, .paragraphStyle: line])
        (clock as NSString).draw(in: NSRect(x: right - 46, y: 30, width: 46, height: 15),
            withAttributes: [.font: small, .foregroundColor: PrototypeColors.muted, .paragraphStyle: line])
    }
}

/// 展示紧凑的收入卡片与对齐的倒计时列表；隐藏后仍由应用释放视图。
@MainActor
final class IncomeViewController: NSViewController {
    /// 复用原生金额格式化器，避免每秒重复创建 ICU 状态。
    private static let moneyFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.roundingMode = .halfUp
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter
    }()
    /// 用于把下一次工作边界显示成用户熟悉的本地时间。
    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
    /// 当前收入显示块，继续尊重用户的显示开关。
    private let currentSection = NSStackView()
    /// 月度汇总金额，保留正式版既有指标。
    private let monthAmount = NSTextField(labelWithString: "—")
    /// 月度指标块，可由原设置隐藏。
    private let monthSection = NSStackView()
    /// 年度指标块，可由原设置隐藏。
    private let yearSection = NSStackView()
    /// 收入卡片在所有指标关闭时整体隐藏。
    private var incomeCard: NSView?
    /// 面板宽度由收入视图统一定义，防止弹出容器与内容尺寸漂移。
    static let panelWidth: CGFloat = 340
    /// 主金额使用等宽数字，保证刷新时小数点位置稳定。
    private let amount = NSTextField(labelWithString: "—")
    /// 顶部工作状态，颜色随当前阶段改变。
    private let status = NSTextField(labelWithString: "尚未设置")
    /// 年度金额作为次要信息，保持标题在上、金额在下。
    private let yearAmount = NSTextField(labelWithString: "—")
    /// 用户可关闭的鼓励内容，位于操作区上方。
    private let quote = NSTextField(wrappingLabelWithString: "设置一下，看看时间值多少钱。")
    /// 顶部隐私入口，与金额隐藏状态共用持久化设置。
    private let privacy = NSButton()
    /// 所有内容按自然高度排布，取消旧面板的大块固定留白。
    private let content = NSStackView()
    /// 倒计时区域在没有启用事件时整体隐藏。
    private let countdownSection = NSStackView()
    /// 复用三行，倒计时刷新不会增加按钮或计时器。
    private var countdownRows: [CountdownRow] = []
    /// 布局独立于工资配置，集成测试可注入隔离域。
    var layoutDefaults = UserDefaults.standard
    /// 仅首页提供编辑入口，隐藏全部卡片后仍能恢复。
    private lazy var editHome = button("编辑首页", symbol: "square.grid.2x2", action: #selector(editLayout))
    /// 编辑中临时替换首页，关闭面板时随控制器释放。
    private var layoutEditor: HomeLayoutEditor?
    /// 列表分隔线按实际可见行数显示。
    private var countdownSeparators: [NSBox] = []
    /// 打开独立倒计时管理窗口。
    var onCountdowns: (() -> Void)?
    /// 打开工资和作息设置。
    var onSettings: (() -> Void)?
    /// 保存并切换金额隐私状态。
    var onPrivacy: (() -> Void)?

    /// 四页导航保留收入为默认入口，不改变倒计时及设置快捷键。
    private let navigation = PrototypeTabs()
    /// 打气内容只在面板存活期间创建，隐藏时解除自动木鱼任务。
    private let cheerContent = CheerContentView()
    /// 多条倒计时或拆开的快捷卡片可能超过可用屏高，仅滚动中间区域。
    private let viewport = NSScrollView()
    /// 短内容随组件收起，不用固定面板高度占位。
    private lazy var viewportHeight = viewport.heightAnchor.constraint(equalToConstant: 1)
    /// 保存打气配置的应用级入口。
    var onSaveCheer: ((CheerPreferences) throws -> Void)?
    /// 页面切换后请求同步当前工资及打气投影。
    var onCheerPageChange: (() -> Void)?
    /// 功德由应用会话累加，不计入收入。
    var onStrike: (() -> Int)?

    /// 顶部导航与底部操作固定，中部由用户选择组件及顺序。
    override func loadView() {
        let background = IncomePanelBackgroundView(frame: NSRect(x: 0, y: 0, width: Self.panelWidth, height: 380))
        view = background
        let contentView = background.contentView
        let icon = NSImageView(image: NSImage(contentsOf: ArtworkAsset.cow.url)!)
        icon.contentTintColor = .systemGreen
        icon.widthAnchor.constraint(equalToConstant: 17).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 17).isActive = true
        let brand = label(AppBuildChannel.current.displayName, size: 12, weight: .semibold)
        status.font = .systemFont(ofSize: 10, weight: .medium)
        status.setContentCompressionResistancePriority(.required, for: .horizontal)
        privacy.image = NSImage(systemSymbolName: "eye", accessibilityDescription: "隐藏金额")
        privacy.isBordered = false
        privacy.imagePosition = .imageOnly
        privacy.target = self
        privacy.action = #selector(togglePrivacy)
        privacy.widthAnchor.constraint(equalToConstant: 26).isActive = true
        privacy.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let header = horizontal([icon, brand, NSView(), status, privacy], spacing: 7)

        amount.font = .monospacedDigitSystemFont(ofSize: 40, weight: .semibold)
        amount.textColor = .labelColor
        amount.lineBreakMode = .byTruncatingMiddle
        amount.setAccessibilityIdentifier("currentIncome")
        yearAmount.font = .monospacedDigitSystemFont(ofSize: 20, weight: .medium)
        yearAmount.textColor = .labelColor
        yearAmount.lineBreakMode = .byTruncatingMiddle
        yearAmount.setAccessibilityIdentifier("yearToDateIncome")
        monthAmount.font = .monospacedDigitSystemFont(ofSize: 20, weight: .medium)
        monthAmount.lineBreakMode = .byTruncatingMiddle
        monthAmount.setAccessibilityIdentifier("monthToDateIncome")
        for (section, title, value) in [(currentSection, "当前已赚", amount), (monthSection, "本月预估已赚", monthAmount), (yearSection, "本年预估已赚", yearAmount)] {
            section.orientation = .vertical
            section.alignment = .leading
            section.spacing = 5
            let heading = label(title, size: section === currentSection ? 11 : 10, secondary: true)
            section.addArrangedSubview(heading)
            section.addArrangedSubview(value)
            value.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        }
        let income = vertical([currentSection, monthSection, yearSection], spacing: 12)
        let incomeCard = card(income, accented: true, inset: 16)
        self.incomeCard = incomeCard

        let countdownList = vertical([], spacing: 0)
        for index in 0..<3 {
            let row = CountdownRow(title: "", target: self, action: #selector(openCountdowns))
            row.setAccessibilityIdentifier("countdownRow-\(index)")
            countdownRows.append(row)
            countdownList.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: countdownList.widthAnchor).isActive = true
            if index < 2 {
                let line = separator()
                countdownSeparators.append(line)
                countdownList.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: countdownList.widthAnchor).isActive = true
            }
        }
        countdownSection.orientation = .vertical
        countdownSection.alignment = .leading
        let countdownCard = card(countdownList, accented: false, inset: 7)
        countdownSection.addArrangedSubview(countdownCard)
        countdownCard.widthAnchor.constraint(equalTo: countdownSection.widthAnchor).isActive = true
        countdownSection.isHidden = true

        quote.font = .systemFont(ofSize: 10)
        quote.textColor = .secondaryLabelColor
        quote.alignment = .center
        quote.maximumNumberOfLines = 2
        let countdownButton = button("倒计时", symbol: "calendar.badge.clock", action: #selector(openCountdowns))
        let settings = button("设置", symbol: "slider.horizontal.3", action: #selector(openSettings))
        let quit = button("退出", symbol: "power", action: #selector(NSApplication.terminate(_:)))
        quit.target = NSApp
        let footer = horizontal([countdownButton, settings, editHome, NSView(), quit], spacing: 12)
        footer.heightAnchor.constraint(equalToConstant: 26).isActive = true

        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 14
        content.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(content)
        navigation.selectedSegment = 0
        navigation.target = self; navigation.action = #selector(changeCheerPage)
        navigation.setAccessibilityIdentifier("cheerNavigation")
        cheerContent.onSave = { [weak self] next in try self?.onSaveCheer?(next) }
        cheerContent.onNavigate = { [weak self] index in self?.selectCheerPage(index) }
        cheerContent.onStrike = { [weak self] in self?.onStrike?() ?? 0 }
        cheerContent.onResize = { [weak self] in
            guard let self else { return }
            self.resizePanel()
            if let window = self.view.window { window.setContentSize(self.preferredContentSize) }
        }
        cheerContent.homeLayout = HomeLayoutSettings.load(from: layoutDefaults)
        cheerContent.homeSections = [.income: incomeCard, .countdown: countdownSection, .quote: quote]
        viewport.drawsBackground = false; viewport.borderType = .noBorder
        viewport.hasVerticalScroller = true; viewport.autohidesScrollers = true; viewport.scrollerStyle = .overlay
        viewport.documentView = cheerContent
        viewportHeight.isActive = true
        for item in [header, navigation, viewport, separator(), footer] {
            content.addArrangedSubview(item)
            item.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            content.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            content.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            content.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -12)
        ])
        resizePanel()
    }

    /// 在原有显示偏好之上应用首页布局，错误信息不随鼓励文案一起隐藏。
    func render(_ snapshot: IncomeSnapshot, settings: WorkSettings?, error: String? = nil) {
        _ = view
        (view as? IncomePanelBackgroundView)?.apply(settings?.panelAppearance ?? PanelAppearanceSettings())
        currentSection.isHidden = settings?.showCurrentIncome == false
        monthSection.isHidden = settings?.showMonthlyIncome == false
        yearSection.isHidden = settings?.showYearlyIncome == false
        incomeCard?.isHidden = navigation.selectedSegment != 0 || (currentSection.isHidden && monthSection.isHidden && yearSection.isHidden)
        let hidden = settings?.hideAmounts == true
        amount.stringValue = hidden ? "••••" : Self.money(snapshot.amount)
        amount.font = .monospacedDigitSystemFont(ofSize: amount.stringValue.count > 13 ? 27 : 40, weight: .semibold)
        monthAmount.stringValue = hidden ? "••••" : Self.money(snapshot.monthToDateAmount)
        yearAmount.stringValue = hidden ? "••••" : Self.money(snapshot.yearToDateAmount)
        yearAmount.font = .monospacedDigitSystemFont(ofSize: yearAmount.stringValue.count > 17 ? 16 : 20, weight: .medium)
        status.stringValue = "● " + (error == nil ? statusText(for: snapshot) : "检查设置")
        status.textColor = error != nil ? .systemRed : snapshot.phase == .working ? .systemGreen : .secondaryLabelColor
        quote.stringValue = error ?? encouragement(for: snapshot)
        quote.isHidden = error == nil && (settings?.encouragement == false || cheerContent.homeLayout.hidden.contains(.quote))
        privacy.toolTip = hidden ? "显示金额" : "隐藏金额"
        privacy.setAccessibilityLabel(privacy.toolTip)
        privacy.image = NSImage(systemSymbolName: hidden ? "eye.slash" : "eye", accessibilityDescription: privacy.toolTip)
        resizePanel()
    }

    /// 按引擎顺序展示最近三条，空列表连同背景一起收起。
    func renderCountdowns(_ snapshots: [CountdownSnapshot]) {
        _ = view
        for (index, row) in countdownRows.enumerated() {
            row.isHidden = index >= snapshots.count
            if index < snapshots.count { row.update(snapshots[index]) }
            if index < countdownSeparators.count { countdownSeparators[index].isHidden = index + 1 >= min(3, snapshots.count) }
        }
        countdownSection.isHidden = navigation.selectedSegment != 0 || snapshots.isEmpty
        resizePanel()
    }

    /// 将已结算投影展示到同一个面板，隐私设置覆盖所有新增金额入口。
    func renderCheer(_ preferences: CheerPreferences, report: BreakReport?, hidden: Bool, phase: WorkPhase, away: Bool, merit: Int, error: String?) {
        _ = view
        cheerContent.render(preferences, report: report, hidden: hidden, phase: phase, away: away, merit: merit, error: error)
        resizePanel()
    }

    /// 编辑期间仍接收真实数据，但不让每秒刷新覆盖用户的排序草稿。
    @objc private func editLayout() {
        let editor = HomeLayoutEditor(layout: cheerContent.homeLayout) { [weak self] layout in
            guard let self else { return }
            if let layout {
                layout.save(to: layoutDefaults); cheerContent.homeLayout = layout
            }
            selectCheerPage(0)
        }
        layoutEditor = editor; editHome.isHidden = true; viewport.isHidden = true
        content.insertArrangedSubview(editor, at: 2)
        editor.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true
        cheerContent.onResize?()
    }

    /// 导航切换和编辑结束都收起编辑器，未确认的排序不会保存。
    func selectCheerPage(_ index: Int) {
        _ = view
        if let editor = layoutEditor {
            content.removeArrangedSubview(editor); editor.removeFromSuperview(); layoutEditor = nil
            viewport.isHidden = false
        }
        editHome.isHidden = index != 0
        navigation.selectedSegment = index
        cheerContent.selectPage(index)
        onCheerPageChange?()
        cheerContent.scrollToVisible(NSRect(x: 0, y: cheerContent.isFlipped ? 0 : max(0, cheerContent.bounds.height - 1), width: 1, height: 1))
    }

    /// 面板关闭前显式停掉自动敲击，防止隐藏后台继续运行。
    func stopCheer() { cheerContent.stop() }

    /// 导航选择不新建窗口，保留现有失焦收起语义。
    @objc private func changeCheerPage() { selectCheerPage(navigation.selectedSegment) }

    /// 优先使用内容自然高度，超过屏幕时保留导航与编辑入口，逐秒刷新不重置滚动位置。
    private func resizePanel() {
        view.layoutSubtreeIfNeeded()
        if layoutEditor == nil {
            let height = ceil(cheerContent.fittingSize.height)
            let chrome = ceil(content.fittingSize.height) + 26 - viewportHeight.constant
            let screen = view.window?.screen ?? NSScreen.main
            let available = max(1, (screen?.visibleFrame.height ?? 1000) - chrome - 12)
            let limit = min(height, available)
            if viewportHeight.constant != limit { viewportHeight.constant = limit }
            let documentSize = NSSize(width: viewport.contentSize.width, height: height)
            if cheerContent.frame.size != documentSize { cheerContent.setFrameSize(documentSize) }
        }
        let size = NSSize(width: Self.panelWidth, height: ceil(content.fittingSize.height) + 26)
        guard preferredContentSize != size else { return }
        preferredContentSize = size
        view.setFrameSize(size)
    }

    /// 统一系统文字样式，动态颜色保持浅色与深色外观对比度。
    private func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, secondary: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = secondary ? .secondaryLabelColor : .labelColor
        return field
    }

    /// 纵向内容保持自然高度，隐藏项不保留空行。
    private func vertical(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        for item in views { item.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return stack
    }

    /// 横向标题和数值沿中心对齐，弹性空间交由原生布局分配。
    private func horizontal(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = spacing
        return stack
    }

    /// 卡片仅负责边距与背景，不引入单独刷新机制。
    private func card(_ contents: NSView, accented: Bool, inset: CGFloat) -> NSView {
        let surface = IncomePanelSurface(accented: accented)
        contents.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(contents)
        NSLayoutConstraint.activate([
            contents.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: inset),
            contents.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -inset),
            contents.topAnchor.constraint(equalTo: surface.topAnchor, constant: inset),
            contents.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -inset)
        ])
        return surface
    }

    /// 低对比分隔线表达分组，避免重复边框抢占金额注意力。
    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    /// 可操作按钮保持标准 target/action 和键盘焦点，图标只提供辅助识别。
    private func button(_ title: String, symbol: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.isBordered = false
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    /// 打开倒计时配置。
    @objc private func openCountdowns() { onCountdowns?() }

    /// 在展示边界舍入人民币，不改变核心计算精度。
    static func money(_ value: Decimal?) -> String {
        guard let value else { return "—" }
        return "¥" + (moneyFormatter.string(from: NSDecimalNumber(decimal: value)) ?? "—")
    }

    /// 按现有工作状态选择鼓励内容，并说明下一次会发生什么。
    private func encouragement(for snapshot: IncomeSnapshot) -> String {
        switch snapshot.phase {
        case .unconfigured: return "设置一下，看看时间值多少钱。"
        case .before: return "还有 " + remainingText(to: snapshot.nextBoundary) + " 开始今天的班。"
        case .resting: return "休息一下，" + clockText(snapshot.nextBoundary) + " 继续计薪。"
        case .finished: return "今天的班结束了，辛苦了。"
        case .off:
            if let reason = snapshot.scheduleReason { return "今天是" + reason + "，好好休息。" }
            return "今天休息，好好生活。"
        case .working:
            if snapshot.progress >= 0.75 { return "今天的努力，正在慢慢兑现。" }
            if snapshot.progress >= 0.5 { return "每一秒，都在为生活攒一点底气。" }
            if snapshot.progress >= 0.25 { return "已经攒下了一点小小的底气。" }
            return "新的一班，慢慢攒下生活的底气。"
        }
    }

    /// 根据状态生成顶部短标签，让用户无需打开设置理解当前状态。
    private func statusText(for snapshot: IncomeSnapshot) -> String {
        switch snapshot.phase {
        case .unconfigured: return "尚未设置"
        case .before: return "未开始"
        case .working: return "上班中"
        case .resting: return "休息中"
        case .finished: return "已下班"
        case .off: return "休息日"
        }
    }

    /// 将未来边界转换成紧凑的小时和分钟文案。
    private func remainingText(to date: Date?) -> String {
        guard let date else { return "稍后" }
        let seconds = max(0, Int(date.timeIntervalSinceNow.rounded()))
        if seconds < 60 { return "不到 1 分钟" }
        let minutes = seconds / 60
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours > 0 && remainder > 0 { return "\(hours) 小时 \(remainder) 分钟" }
        if hours > 0 { return "\(hours) 小时" }
        return "\(remainder) 分钟"
    }

    /// 将边界时间显示为本地时钟时间；缺失时给出可理解的退化文案。
    private func clockText(_ date: Date?) -> String {
        guard let date else { return "稍后" }
        return Self.clockFormatter.string(from: date)
    }

    /// 工资和作息设置由应用管理生命周期。
    @objc private func openSettings() { onSettings?() }

    /// 由持久化层完成隐私切换，保存失败时保持原状态。
    @objc private func togglePrivacy() { onPrivacy?() }
}
