import AppKit
import NiumaCore

/// 按需展示战报、愿望及木鱼；不持有正式配置文件或后台常驻计时器。
@MainActor
final class CheerContentView: NSStackView {
    /// 保存配置由应用委托原子完成，失败通过面板显示。
    var onSave: ((CheerPreferences) throws -> Void)?
    /// 首页快捷入口复用同一个面板切页。
    var onNavigate: ((Int) -> Void)?
    /// 功德由应用会话持有，关闭面板不丢失也不写盘。
    var onStrike: (() -> Int)?
    /// 请求面板根据当前内容重新布局。
    var onResize: (() -> Void)?
    /// 收入控制器提供的复用组件，切页不销毁金额、倒计时和鼓励文案控件。
    var homeSections: [HomeComponent: NSView] = [:]
    /// 只在首次打开和确认编辑时更新，不在每秒刷新时读取偏好。
    var homeLayout = HomeLayoutSettings()
    /// 当前页面：0收入，1战报，2愿望，3木鱼。
    private(set) var page = 0
    /// 当前可显示的累计投影，编辑保存前由委托重新结算。
    private var preferences = CheerPreferences()
    /// 最近一条战报仅驻留本次应用会话。
    private var report: BreakReport?
    /// 所有收入衍生数据服从同一个隐私开关。
    private var hiddenAmounts = false
    /// 工作状态控制自动敲击，不影响手动交互。
    private var working = false
    /// 离开期间立即停止自动敲击。
    private var away = false
    /// 结构改变时才重建，收入跳动只更新文本和进度。
    private var structure = ""
    /// 复用愿望的金额、进度与状态控件。
    private var wishFields: [(CheerWish, NSTextField, CheerProgressView, NSTextField)] = []
    /// 首页使用原型的横向愿望摘要，秒级更新不重建卡片。
    private var homeWish: HomeWishButton?
    /// 复用战报的金额正文。
    private var reportAmount: NSTextField?
    /// 编辑页优先保留输入，秒级收入刷新不覆盖草稿。
    private var editing = false
    /// 被编辑的身份，nil表示新增。
    private var editingID: String?
    /// 表单内的选择只在保存愿望时提交。
    private var draftIcon = "cow"
    /// 从已保存愿望直接换图标时，选完或关闭返回来源页；表单模式为 nil。
    private var iconReturnPage: Int?
    /// 名称输入框，隐藏金额时不创建编辑界面。
    private let nameInput = NiumaTextField(placeholder: "例如：一副降噪耳机")
    /// 目标金额使用原始文本严格解析。
    private let targetInput = NiumaTextField(placeholder: "目标金额", monospaced: true)
    /// 已有预算输入与真实账户无关。
    private let seedInput = NiumaTextField(placeholder: "已有金额", monospaced: true)
    /// 行内错误不关闭面板，保留恢复入口。
    private let message = NSTextField(wrappingLabelWithString: "")
    /// 自动敲击的唯一句柄，切页或关闭时销毁。
    private var woodTimer: Timer?
    /// 木鱼命中按钮遵循原生键盘操作。
    private var woodButton: WoodfishButton?
    /// 本次功德数字不与收入混合。
    private var meritLabel: NSTextField?
    /// 自动模式暂停原因在当前页可见。
    private var woodHint: NSTextField?
    /// 当前功德由委托在刷新时同步。
    private var merit = 0

    /// 创建无后台任务的纵向内容区。
    init() {
        super.init(frame: .zero)
        orientation = .vertical; alignment = .leading; spacing = 12
        message.font = .systemFont(ofSize: 11); message.textColor = .systemRed
    }
    /// 面板只通过代码构造。
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// 刷新保留编辑草稿，首页仅在有错误时为消息留出空间。
    func render(_ value: CheerPreferences, report: BreakReport?, hidden: Bool, phase: WorkPhase, away: Bool, merit: Int, error: String?) {
        preferences = value; self.report = report; hiddenAmounts = hidden
        working = phase == .working; self.away = away; self.merit = merit
        if hidden && editing { editing = false; structure = "" }
        let key = "\(page)|\(hidden)|\(value.reportsEnabled)|\(value.notificationsEnabled)|\(value.autoWood)|\(value.sound)|\(value.wishes)|\(String(describing: report))|\(error ?? "")"
        if !editing && key != structure { structure = key; build() }
        if !editing {
            if let homeWish {
                if let wish = value.wishes.first {
                    let total = value.total(for: wish)
                    homeWish.update(name: wish.name, detail: hidden ? "愿望进度已隐藏" : IncomeViewController.money(total) + " / " + IncomeViewController.money(wish.target),
                        progress: hidden ? 0 : NSDecimalNumber(decimal: total / wish.target).doubleValue)
                } else { homeWish.update(name: nil, detail: "添加第一个愿望", progress: 0) }
            }
            for (wish, amount, progress, status) in wishFields {
                let total = value.total(for: wish)
                amount.stringValue = hidden ? "•••• / ••••" : IncomeViewController.money(total) + " / " + IncomeViewController.money(wish.target)
                progress.doubleValue = hidden ? 0 : min(100, NSDecimalNumber(decimal: total / wish.target * 100).doubleValue)
                status.stringValue = hidden ? "进度已隐藏" : total >= wish.target ? "已达成 ✓ · 奖励由你决定" : "还差 " + IncomeViewController.money(wish.target - total)
            }
            reportAmount?.stringValue = hidden ? "••••" : report.map { "+" + IncomeViewController.money($0.amount) } ?? "—"
            if let error { message.stringValue = error; message.isHidden = false }
        }
        meritLabel?.stringValue = String(merit)
        syncWood()
    }

    /// 切换页面丢弃未保存草稿，已有配置由委托持有。
    func selectPage(_ index: Int) {
        page = index; editing = false; structure = ""; build(); syncWood(); onResize?()
    }

    /// 关闭前主动解除调度，不依赖计时器自动释放。
    func stop() {
        woodTimer?.invalidate(); woodTimer = nil
        woodButton?.cancelStrike()
    }

    /// 删除旧布局控件与错误展示，后续只构造当前页所需内容。
    private func clearBody() {
        stop()
        for child in arrangedSubviews { removeArrangedSubview(child); child.removeFromSuperview() }
        wishFields = []; homeWish = nil; reportAmount = nil; woodButton = nil; meritLabel = nil; woodHint = nil
    }

    /// 快捷卡片相邻时并排，分开排序或只留一张时各自铺满一行。
    private func buildHome() {
        let visible = homeLayout.order.filter { !homeLayout.hidden.contains($0) }
        // 关闭鼓励文案后，收入配置错误仍可在首页顶部展示。
        if homeLayout.hidden.contains(.quote), let quote = homeSections[.quote] { add(quote) }
        var index = 0
        while index < visible.count {
            let item = visible[index]; index += 1
            if let section = homeSections[item] {
                add(section)
                if item == .quote { setCustomSpacing(8, after: section) }
            } else if item == .wish {
                let heading = text("我的小盼头", size: 11); heading.textColor = PrototypeColors.ink
                let manage = HomeManageButton(title: "管理愿望 ↗", target: self, action: #selector(openWishes))
                let header = NSStackView(views: [heading, NSView(), manage]); header.spacing = 8
                add(header)
                let preview = HomeWishButton(title: "我的小盼头", target: self, action: #selector(openWishes))
                if let wish = preferences.wishes.first { preview.showIcon(wish, target: self, action: #selector(changeHomeIcon)) }
                preview.setAccessibilityIdentifier("homeWishPreview"); homeWish = preview; add(preview)
            } else if item == .report || item == .woodfish {
                var items = [item]
                if index < visible.count, [.report, .woodfish].contains(visible[index]) {
                    items.append(visible[index]); index += 1
                    let charge = text("给自己充个电", size: 11); charge.textColor = PrototypeColors.ink; add(charge)
                }
                let shortcuts = row(items.map { component in
                    HomeShortcutButton(destination: component == .report ? .report : .woodfish, target: self,
                                       action: component == .report ? #selector(openReports) : #selector(openWood))
                })
                shortcuts.spacing = 12; add(shortcuts)
            }
        }
    }

    /// 首页按保存的顺序构造，切页或隐私切换丢弃图标草稿。
    private func build() {
        clearBody()
        iconReturnPage = nil
        message.stringValue = ""
        message.isHidden = page == 0
        switch page {
        case 0:
            buildHome()
        case 1:
            add(text("人歇歇，钱没歇。", size: 19, bold: true))
            if let report {
                add(text("欢迎回来，辛苦了。", size: 12))
                let amount = text("", size: 32, bold: true); amount.setAccessibilityIdentifier("breakReportAmount")
                reportAmount = amount; add(amount)
                let minutes = Int(report.end.timeIntervalSince(report.start) / 60)
                add(note("离开 \(minutes) 分钟 · 计薪 \(Int(report.paidSeconds / 60)) 分钟"))
            } else { add(note("开启后，离开屏幕满 2 分钟且存在计薪收入，返回即可收一份小战报。")) }
            add(note("仅计算离开期间的预估收入，不代表额外工资，也不判断你是否在工作。"))
            add(toggle("返回时生成战报", checked: preferences.reportsEnabled, selector: #selector(toggleReports)))
            add(toggle("通过系统通知提醒查看（不含金额）", checked: preferences.notificationsEnabled, selector: #selector(toggleNotifications)))
            add(note("通知权限被拒绝或专注模式开启时，仍可在此查看最近战报。"))
        case 2:
            let heading = text("努力有了具体的样子。", size: 17, bold: true)
            let plus = action("＋", style: .tinted, selector: #selector(newWish))
            plus.widthAnchor.constraint(equalToConstant: 32).isActive = true
            let header = NSStackView(views: [heading, plus]); header.spacing = 6
            heading.setContentHuggingPriority(.defaultLow, for: .horizontal)
            add(header)
            if preferences.wishes.isEmpty { add(note("先放一个小愿望在这里吧。")) }
            for wish in preferences.wishes { addWish(wish) }
        default:
            add(text("功德 +1，班味 −1。", size: 19, bold: true))
            add(note("敲一下，给自己一点松弛感。"))
            let button = WoodfishButton(title: "敲木鱼", target: self, action: #selector(strike))
            button.setAccessibilityIdentifier("woodfishButton")
            button.heightAnchor.constraint(equalToConstant: 190).isActive = true
            woodButton = button; add(button)
            let count = text(String(merit), size: 28, bold: true)
            count.setAccessibilityIdentifier("woodfishMerit"); meritLabel = count
            add(row([text("本次功德", size: 11, secondary: true), count]))
            let hint = note(""); woodHint = hint; add(hint)
            add(toggle("上班自动敲", checked: preferences.autoWood, selector: #selector(toggleAuto)))
            add(toggle("木鱼音效（默认静音）", checked: preferences.sound, selector: #selector(toggleSound)))
            add(note("功德只是一点趣味，不影响工资。"))
        }
        add(message)
        onResize?()
    }

    /// 编辑与删除分别使用铅笔和垃圾桶，按愿望身份操作，删除仍需再次确认。
    private func addWish(_ wish: CheerWish) {
        let name = text(wish.name, size: 13, bold: true)
        if let image = WishIcons.images[WishIcons.resolved(wish.iconID)] {
            let icon = WishIconButton(title: "更换图标", target: self, action: #selector(changeListIcon(_:)))
            icon.image = image; icon.identifier = NSUserInterfaceItemIdentifier(wish.id); icon.toolTip = icon.title
            icon.widthAnchor.constraint(equalToConstant: 34).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 34).isActive = true
            let header = NSStackView(views: [icon, name]); header.spacing = 8; add(header)
        } else { add(name) }
        let amount = text("", size: 12)
        amount.setAccessibilityIdentifier("wishAmount-" + wish.id); add(amount)
        let progress = CheerProgressView()
        progress.heightAnchor.constraint(equalToConstant: 5).isActive = true; add(progress)
        let status = text("", size: 11, secondary: true); add(status)
        wishFields.append((wish, amount, progress, status))
        let edit = HomeActionButton("编辑", symbol: "pencil", target: self, action: #selector(editWish(_:)))
        let delete = HomeActionButton("删除", symbol: "trash", destructive: true, target: self, action: #selector(deleteWish(_:)))
        edit.identifier = NSUserInterfaceItemIdentifier(wish.id); delete.identifier = edit.identifier
        add(row([edit, delete]))
    }

    /// 仅首次进入表单时装入已保存值，选择图标返回时复用输入框。
    private func edit(_ wish: CheerWish?) {
        guard !hiddenAmounts else { message.stringValue = "请先显示金额，再添加或编辑愿望。"; return }
        guard wish != nil || preferences.wishes.count < 3 else { message.stringValue = "最多添加 3 个愿望。"; return }
        editing = true; editingID = wish?.id; draftIcon = WishIcons.resolved(wish?.iconID)
        nameInput.stringValue = wish?.name ?? ""
        targetInput.stringValue = wish.map { NSDecimalNumber(decimal: $0.target).stringValue } ?? ""
        seedInput.stringValue = wish.map { NSDecimalNumber(decimal: $0.seed).stringValue } ?? "0"
        showForm(); window?.makeFirstResponder(nameInput)
    }

    /// 图标和标题共用一行，保留原有金额录入及保存空间。
    private func showForm() {
        clearBody()
        let icon = WishIconButton(title: "选择图标", target: self, action: #selector(showIcons))
        icon.image = WishIcons.images[draftIcon]; icon.toolTip = icon.title
        icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 48).isActive = true
        let heading = text(editingID == nil ? "添加一个小盼头" : "编辑这个小盼头", size: 17, bold: true)
        let caption = NSStackView(views: [heading, note("点击左侧选择图标")]); caption.orientation = .vertical; caption.alignment = .leading; caption.spacing = 3
        let header = NSStackView(views: [icon, caption, NSView()]); header.spacing = 10; add(header)
        for (title, input) in [("愿望名称（1–20字）", nameInput), ("目标金额（元）", targetInput), ("已有金额（元）", seedInput)] {
            add(text(title, size: 11, secondary: true)); add(input)
        }
        nameInput.setAccessibilityIdentifier("wishNameInput"); targetInput.setAccessibilityIdentifier("wishTargetInput"); seedInput.setAccessibilityIdentifier("wishSeedInput")
        add(note("新建从保存时开始累计；编辑保留原来的累计起点。"))
        add(row([action("保存愿望", style: .primary, selector: #selector(saveWish)), action("取消", selector: #selector(cancelEdit))]))
        message.stringValue = ""; add(message); onResize?()
    }

    /// 首页暂借愿望页空间展示完整网格，避免在收入卡片下方超出屏幕。
    @objc private func changeHomeIcon() {
        if let wish = preferences.wishes.first { changeIcon(wish) }
    }

    /// 按愿望身份定位快捷入口，同名愿望之间不能串改。
    @objc private func changeListIcon(_ sender: NSButton) {
        if let wish = preferences.wishes.first(where: { $0.id == sender.identifier?.rawValue }) { changeIcon(wish) }
    }

    /// 隐私模式下展开提示，不装载金额输入框。
    private func changeIcon(_ wish: CheerWish) {
        guard !hiddenAmounts else { message.stringValue = "请先显示金额，再编辑愿望。"; message.isHidden = false; onResize?(); return }
        let origin = page
        if origin == 0 { onNavigate?(2) }
        iconReturnPage = origin; editing = true; editingID = wish.id; draftIcon = WishIcons.resolved(wish.iconID)
        showIcons()
    }

    /// 在同一个面板切换视图，避免新窗口夺取焦点导致面板关闭。
    @objc private func showIcons() {
        window?.makeFirstResponder(nil); clearBody()
        let close = HomeManageButton(title: "关闭", target: self, action: #selector(closeIcons))
        add(NSStackView(views: [text("选择图标", size: 17, bold: true), NSView(), close]))
        let grid = NSStackView(); grid.orientation = .vertical; grid.spacing = 7; add(grid)
        for start in stride(from: 0, to: WishIcons.choices.count, by: 4) {
            let buttons = WishIcons.choices[start...].prefix(4).map { choice in
                let button = WishIconButton(title: choice.label, target: self, action: #selector(chooseIcon(_:)))
                button.identifier = NSUserInterfaceItemIdentifier(choice.id); button.image = WishIcons.images[choice.id]
                button.setAccessibilityIdentifier("wishIcon-" + choice.id); button.toolTip = choice.label
                button.state = draftIcon == choice.id ? .on : .off
                button.setAccessibilityValue(button.state == .on ? "已选中" : "未选中")
                return button
            }
            let line = row(buttons); grid.addArrangedSubview(line); line.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true
        }
        let none = NiumaButton("无图标", symbol: draftIcon == "none" ? "checkmark" : nil, style: draftIcon == "none" ? .tinted : .secondary, size: .compact, target: self, action: #selector(chooseIcon(_:)))
        none.identifier = NSUserInterfaceItemIdentifier("none")
        if draftIcon == "none" { none.state = .on }
        add(none); message.stringValue = ""; add(message); onResize?()
    }

    /// 关闭不提交；编辑中的草稿回到表单，快捷入口回到原页面。
    @objc private func closeIcons() {
        if let origin = iconReturnPage { onNavigate?(origin) } else { showForm() }
    }

    /// 快捷选择只修改最新配置中的目标图标；表单选择先暂存，取消不会写盘。
    @objc private func chooseIcon(_ sender: NSButton) {
        guard !hiddenAmounts, let id = sender.identifier?.rawValue else { return }
        if iconReturnPage == nil { draftIcon = id; showForm(); return }
        var next = preferences
        guard let index = next.wishes.firstIndex(where: { $0.id == editingID }) else { closeIcons(); return }
        next.wishes[index].iconID = id
        do { try onSave?(next); closeIcons() }
        catch { message.stringValue = error.localizedDescription; onResize?() }
    }

    /// 图标与表单一同校验和保存，失败保留草稿与原累计起点。
    @objc private func saveWish() {
        let name = nameInput.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^[0-9]+(?:\.[0-9]{1,2})?$"#
        guard targetInput.stringValue.range(of: pattern, options: .regularExpression) != nil,
              seedInput.stringValue.range(of: pattern, options: .regularExpression) != nil,
              let target = Decimal(string: targetInput.stringValue, locale: Locale(identifier: "en_US_POSIX")),
              let seed = Decimal(string: seedInput.stringValue, locale: Locale(identifier: "en_US_POSIX")) else {
            message.stringValue = "请填写有效金额，最多两位小数。"; return
        }
        var next = preferences
        if let index = next.wishes.firstIndex(where: { $0.id == editingID }) {
            next.wishes[index].name = name; next.wishes[index].target = target; next.wishes[index].seed = seed
            next.wishes[index].iconID = draftIcon
        } else { next.wishes.append(CheerWish(name: name, target: target, seed: seed, baseline: next.earned, iconID: draftIcon)) }
        do { try next.validate(); try onSave?(next); editing = false; structure = ""; onNavigate?(2) }
        catch { message.stringValue = error.localizedDescription }
    }

    /// 删除先在同面板显示确认，防止失焦窗口导致误操作。
    @objc private func deleteWish(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        editing = true; editingID = id; clearBody()
        add(text("删除这个愿望？", size: 17, bold: true))
        add(note("仅移除这个预估目标，工资和其他愿望不受影响。"))
        add(row([action("确认删除", style: .destructive, selector: #selector(confirmDelete)), action("取消", selector: #selector(cancelEdit))]))
        add(message); onResize?()
    }
    /// 确认后只移除所选愿望，保存失败保留恢复入口。
    @objc private func confirmDelete() {
        var next = preferences; next.wishes.removeAll { $0.id == editingID }
        do { try onSave?(next); editing = false; structure = ""; onNavigate?(2) }
        catch { message.stringValue = error.localizedDescription }
    }
    /// 放弃当前草稿并恢复愿望列表。
    @objc private func cancelEdit() { editing = false; structure = ""; onNavigate?(2) }
    /// 通过按钮标识定位愿望，避免靠显示名称删除或编辑。
    @objc private func editWish(_ sender: NSButton) { edit(preferences.wishes.first { $0.id == sender.identifier?.rawValue }) }
    /// 首次愿望不预置示例价格。
    @objc private func newWish() { edit(nil) }
    /// 首页快捷入口切到愿望页。
    @objc private func openWishes() { onNavigate?(2) }
    /// 首页快捷入口切到最近战报。
    @objc private func openReports() { onNavigate?(1) }
    /// 首页快捷入口切到木鱼页。
    @objc private func openWood() { onNavigate?(3) }

    /// 保存开关失败时重建旧状态，避免控件显示未持久化的值。
    private func change(_ mutation: (inout CheerPreferences) -> Void) {
        var next = preferences; mutation(&next)
        do { try onSave?(next) }
        catch { structure = ""; build(); message.stringValue = error.localizedDescription }
    }
    /// 战报主动开启后委托再请求系统通知权限。
    @objc private func toggleReports() { change { $0.reportsEnabled.toggle() } }
    /// 通知关闭不删除面板战报。
    @objc private func toggleNotifications() { change { $0.notificationsEnabled.toggle() } }
    /// 自动敲击不在背景持续运行。
    @objc private func toggleAuto() { change { $0.autoWood.toggle() } }
    /// 音效必须由用户显式启用。
    @objc private func toggleSound() { change { $0.sound.toggle() } }

    /// 可见性、工作状态和离开状态共同控制唯一调度句柄。
    private func syncWood() {
        let active = WoodfishPolicy.shouldAutoStrike(enabled: preferences.autoWood, working: working,
            visible: page == 3 && window?.isVisible == true, away: away)
        if active && woodTimer == nil {
            let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.strike() }
            }
            RunLoop.main.add(timer, forMode: .common); woodTimer = timer
        } else if !active && woodTimer != nil { stop() }
        if away { woodButton?.cancelStrike() }
        woodHint?.stringValue = active ? "自动敲击中 · 每 1.5 秒一下" : preferences.autoWood ? "自动已暂停 · 工作中展开本页恢复" : "点击或聚焦木鱼后按空格敲击"
    }
    /// 木槌接触时结算一次功德与音效，离开页面前取消的落槌不计数。
    @objc private func strike() {
        woodButton?.strike { [weak self] in
            guard let self else { return }
            merit = onStrike?() ?? (merit + 1); meritLabel?.stringValue = String(merit)
            if preferences.sound { NSSound(named: "Pop")?.play() }
        }
    }

    /// 原生文本遵循系统外观，长文案自动换行。
    private func text(_ value: String, size: CGFloat, bold: Bool = false, secondary: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: value); field.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        field.textColor = secondary ? .secondaryLabelColor : .labelColor; return field
    }
    /// 辅助说明保持可读行高，不承担按钮交互。
    private func note(_ value: String) -> NSTextField { text(value, size: 11, secondary: true) }
    /// 统一内容宽度，隐藏或移除时自动释放布局。
    private func add(_ child: NSView) {
        addArrangedSubview(child); child.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }
    /// 复用统一组件库按钮，自带键盘和辅助功能支持。
    private func action(_ title: String, style: NiumaButton.Style = .secondary, selector: Selector) -> NiumaButton {
        NiumaButton(title, style: style, size: .compact, target: self, action: selector)
    }
    /// 开关复用统一组件库整行拨动开关，文字不带工资。
    private func toggle(_ title: String, checked: Bool, selector: Selector) -> NiumaSwitch {
        NiumaSwitch(title: title, checked: checked, target: self, action: selector)
    }
    /// 水平操作组均匀排布，不增加额外容器背景。
    private func row(_ children: [NSView]) -> NSStackView {
        let row = NSStackView(views: children); row.distribution = .fillEqually; row.spacing = 8; return row
    }
}

/// 轻量愿望进度条沿用收入卡片的绿色，不受系统默认蓝色强调色影响。
@MainActor
private final class CheerProgressView: NSView {
    /// 展示值限制在0至100；隐私模式由调用方传入0，辅助功能也不保留原值。
    var doubleValue: Double = 0 {
        didSet { needsDisplay = true; setAccessibilityValue(NSNumber(value: doubleValue)) }
    }
    /// 提供有名称的进度角色，不加载动画或额外渲染资源。
    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.progressIndicator); setAccessibilityLabel("愿望进度")
    }
    /// 进度条只由原生布局创建。
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    /// 使用组件库主题色绘制静态数值标记，进度变化无需后台动画。
    override func draw(_ dirtyRect: NSRect) {
        NiumaTheme.line.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 2.5, yRadius: 2.5).fill()
        guard doubleValue > 0 else { return }
        NiumaTheme.green.setFill()
        let fill = NSRect(x: 0, y: 0, width: bounds.width * min(100, max(0, doubleValue)) / 100, height: bounds.height)
        NSBezierPath(roundedRect: fill, xRadius: 2.5, yRadius: 2.5).fill()
    }
}
