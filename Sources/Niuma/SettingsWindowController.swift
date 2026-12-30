import AppKit
import ServiceManagement
import NiumaCore

/// 一条可编辑的非计薪休息行。
@MainActor
private struct RestRow {
    /// 本地休息开始时刻的输入框。
    let start: NiumaTextField
    /// 本地休息结束时刻的输入框。
    let end: NiumaTextField
}

/// 编辑工资及作息草稿，保存失败时保留输入且不改变当前收入。
@MainActor
final class SettingsWindowController: NSWindowController, NSTextFieldDelegate, NSWindowDelegate {
    /// 打开窗口时的已保存设置，作为草稿初始值。
    private let original: WorkSettings
    /// 应用专属配置路径，供用户清理时准确定位。
    private let dataPath: String
    /// 成功保存后由应用统一刷新菜单栏与收入面板。
    private let onSave: (WorkSettings) throws -> Void
    /// 用户确认后由应用先关闭自动启动，再清理配置。
    private let onReset: () throws -> Void
    /// 与工资草稿独立的版本检查服务。
    private let updates: UpdateController
    /// 窗口关闭时释放表单，降低后台常驻内存。
    var onClose: (() -> Void)?
    /// 打开独立倒计时与菜单栏宽度配置，保留工资草稿。
    var onCountdowns: (() -> Void)?

    /// 月薪或日薪选择。
    private let payMode = NiumaPopUpButton(items: ["月薪", "日薪"])
    /// 工资输入，根据隐私状态选用普通或安全文本框。
    private let salary: NSTextField
    /// 直接说明当前工资输入口径。
    private let salaryLabel = NiumaUI.fieldLabel("每月工资（元）")
    /// 每周哪些日期开始一个班次。
    private var weekdays: [(Int, NiumaChipButton)] = []
    /// 是否启用内置中国大陆节假日及调休覆盖。
    private let chinaHoliday = NiumaSwitch(title: "按中国大陆节假日及调休安排")
    /// 年度数据覆盖范围及缺失年份回退说明。
    private let chinaHolidayStatus = NiumaUI.caption("")
    /// 班次开始时间输入。
    private let start = NiumaTextField(string: "09:00", placeholder: "09:00", monospaced: true)
    /// 班次结束时间输入。
    private let end = NiumaTextField(string: "18:00", placeholder: "18:00", monospaced: true)
    /// 月薪折算策略选择。
    private let divisorMode = NiumaPopUpButton(items: ["本月排班天数", "指定折算天数"])
    /// 固定折算天数输入。
    private let fixedDays = NiumaTextField(placeholder: "如 21.75", monospaced: true)
    /// 月薪特有配置容器。
    private let monthlyOptions = NSStackView()
    /// 手动折算输入行，按选择显示。
    private var fixedRow = NSStackView()
    /// 可增删休息行的容器。
    private let restsStack = NSStackView()
    /// 保留休息区间草稿，保存前不影响生效配置。
    private var restRows: [RestRow] = []
    /// 是否展示鼓励内容。
    private let cheer = NiumaSwitch(title: "显示鼓励文案")
    /// 是否在应用运行期间发送工作节点提醒。
    private let workReminders = NiumaSwitch(title: "提醒上班、休息和下班")
    /// 面板内三个独立显示开关，保存前只修改草稿。
    private let currentIncomeVisible = NiumaSwitch(title: "当前已赚")
    /// 是否在面板中显示本月累计金额。
    private let monthlyIncomeVisible = NiumaSwitch(title: "本月预估已赚")
    /// 是否在面板中显示本年累计金额。
    private let yearlyIncomeVisible = NiumaSwitch(title: "本年预估已赚")
    /// 菜单栏内容选择，保存后与详情面板使用相同金额。
    private let menuIncome = NiumaPopUpButton()
    /// 用户明确选择原生液态玻璃，旧系统保留偏好并使用普通背景。
    private let panelGlass = NiumaSwitch(title: "使用原生液态玻璃")
    /// 收入面板与设置窗口共同使用的主题选择。
    private let appearanceMode = NiumaPopUpButton()
    /// 是否启用自定义染色；取消勾选时恢复系统默认底色。
    private let panelTintEnabled = NiumaSwitch()
    /// 系统原生颜色选择器，保存时转为不透明 sRGB。
    private let panelTint = NiumaColorWell()
    /// 系统管理的登录启动开关，不写入工资配置。
    private let login = NiumaSwitch(title: "登录后自动启动（立即生效）")
    /// 显示自动启动的实际系统状态。
    private let loginState = NiumaUI.caption("")
    /// 与主面板相同指标的保存前主金额预览。
    private let preview = NSTextField(wrappingLabelWithString: "填写有效工资和作息后可预览当前收入。")
    /// 排班天数等预览补充角标。
    private let previewBadge = NiumaBadge("草稿预览")
    /// 输入或保存失败的可见原因。
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    /// 立即生效的自动检查偏好。
    private let automaticUpdates = NiumaSwitch(title: "自动检测更新（立即生效）")
    /// 当前检查状态，不显示或传输工资信息。
    private let updateStatus = NiumaUI.caption("")
    /// 手动检查入口，请求期间禁用。
    private lazy var checkUpdate = NiumaButton(
        "检查更新…",
        symbol: "arrow.triangle.2.circlepath",
        style: .secondary,
        size: .compact,
        target: self,
        action: #selector(checkUpdates)
    )
    /// 用户明确点击后下载、校验并原位安装新版。
    private lazy var downloadUpdate = NiumaButton(
        "安装更新",
        symbol: "arrow.down.circle",
        style: .primary,
        size: .compact,
        target: self,
        action: #selector(openUpdateDownload)
    )

    /// 根据已保存工资和外观创建独立草稿，连接实际保存与重置操作。
    init(
        settings: WorkSettings,
        dataPath: String,
        updates: UpdateController,
        onSave: @escaping (WorkSettings) throws -> Void,
        onReset: @escaping () throws -> Void
    ) {
        original = settings
        self.dataPath = dataPath
        self.onSave = onSave
        self.onReset = onReset
        self.updates = updates
        salary = settings.hideAmounts
            ? NiumaSecureTextField(placeholder: "请输入工资")
            : NiumaTextField(placeholder: "请输入工资", monospaced: true)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 472, height: 700),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = AppBuildChannel.current.displayName + " · 工资与作息"
        window.appearance = settings.panelAppearance.mode.nativeAppearance
        window.backgroundColor = NiumaTheme.canvas
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        buildForm()
        window.center()
    }

    /// 设置页仅通过明确的配置创建，不接受归档恢复。
    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// 构建卡片分组化的工资、面板外观及系统状态表单。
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

        stack.addArrangedSubview(buildPageHeader())
        stack.addArrangedSubview(buildPreviewCard())
        stack.addArrangedSubview(buildSalaryCard())
        stack.addArrangedSubview(buildScheduleCard())
        stack.addArrangedSubview(buildPanelCard())
        stack.addArrangedSubview(buildAppearanceCard())
        stack.addArrangedSubview(buildSystemCard())

        for child in stack.arrangedSubviews {
            child.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        for field in [salary, start, end, fixedDays] {
            field.delegate = self
        }

        updates.onChange = { [weak self] in self?.renderUpdates() }
        renderUpdates()
        updateLoginState()
        // 所有选择器初始化后才预览，日薪草稿不会访问尚未选中的 -1 索引。
        updateHolidayStatus()
    }

    /// 顶部品牌标识、页面标题与隐私本地存储说明。
    private func buildPageHeader() -> NSView {
        var headerViews: [NSView] = []
        if let cow = NSImage(contentsOf: ArtworkAsset.cow.url) {
            let icon = NSImageView(image: cow)
            icon.widthAnchor.constraint(equalToConstant: 24).isActive = true
            icon.heightAnchor.constraint(equalToConstant: 24).isActive = true
            headerViews.append(icon)
        }
        headerViews.append(NiumaUI.pageTitle("工资与作息"))
        headerViews.append(NSView())
        headerViews.append(NiumaBadge(AppBuildChannel.current.title, accented: false))

        let topRow = NSStackView(views: headerViews)
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 8

        let subtitle = NiumaUI.caption("只在本机保存，用于估算当前、本月及本年收入。")
        let block = NSStackView(views: [topRow, subtitle])
        block.orientation = .vertical
        block.alignment = .leading
        block.spacing = 4
        topRow.widthAnchor.constraint(equalTo: block.widthAnchor).isActive = true
        subtitle.widthAnchor.constraint(equalTo: block.widthAnchor).isActive = true
        return block
    }

    /// 顶部浅绿实时预览卡，修改任意薪资或排班时无需滚到底部即可查看结果。
    private func buildPreviewCard() -> NSView {
        let header = NiumaUI.sectionHeader("当前收入预览", symbol: "sparkles", trailing: previewBadge)
        preview.font = .monospacedDigitSystemFont(ofSize: 22, weight: .semibold)
        preview.textColor = NiumaTheme.ink
        let note = NiumaUI.caption("保存后会同步重算本班、本月及本年预估收入。")
        return NiumaCard(style: .tint, inset: 15, spacing: 6, views: [header, preview, note])
    }

    /// 薪资数额、计薪口径及月薪折算规则卡片。
    private func buildSalaryCard() -> NSView {
        payMode.selectItem(at: original.payMode == .monthly ? 0 : 1)
        payMode.target = self
        payMode.action = #selector(updatePreview)

        salary.stringValue = original.salary.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
        salary.setAccessibilityIdentifier("salaryInput")
        salary.widthAnchor.constraint(equalToConstant: 132).isActive = true

        let salaryRow = NiumaUI.splitRow(label: salaryLabel, controls: [salary, payMode])

        divisorMode.selectItem(at: original.divisorMode == .schedule ? 0 : 1)
        divisorMode.target = self
        divisorMode.action = #selector(updatePreview)

        fixedDays.stringValue = original.fixedDays.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
        fixedDays.widthAnchor.constraint(equalToConstant: 112).isActive = true
        fixedRow = NiumaUI.splitRow(label: NiumaUI.fieldLabel("折算天数"), controls: [fixedDays])

        let divisorRow = NiumaUI.splitRow(label: NiumaUI.fieldLabel("月薪折算"), controls: [divisorMode])
        let divider = NiumaDivider()
        monthlyOptions.orientation = .vertical
        monthlyOptions.alignment = .leading
        monthlyOptions.spacing = 10
        monthlyOptions.detachesHiddenViews = true
        for item in [divider, divisorRow, fixedRow] {
            monthlyOptions.addArrangedSubview(item)
            item.widthAnchor.constraint(equalTo: monthlyOptions.widthAnchor).isActive = true
        }

        return NiumaCard(
            style: .paper,
            views: [
                NiumaUI.sectionHeader("薪资与折算", symbol: "yensign.circle"),
                salaryRow,
                monthlyOptions
            ]
        )
    }

    /// 每周排班、节假日调休、上下班时间与非计薪休息时段卡片。
    private func buildScheduleCard() -> NSView {
        let dayRow = NSStackView()
        dayRow.orientation = .horizontal
        dayRow.distribution = .fillEqually
        dayRow.spacing = 6
        for (weekday, name) in [(2, "一"), (3, "二"), (4, "三"), (5, "四"), (6, "五"), (7, "六"), (1, "日")] {
            let chip = NiumaChipButton(
                name,
                checked: original.weekdays.contains(weekday),
                target: self,
                action: #selector(updatePreview)
            )
            chip.setAccessibilityLabel("周" + name)
            weekdays.append((weekday, chip))
            dayRow.addArrangedSubview(chip)
        }

        chinaHoliday.state = original.chinaHolidayEnabled ? .on : .off
        chinaHoliday.target = self
        chinaHoliday.action = #selector(updateHolidayStatus)

        start.stringValue = timeText(original.startMinute)
        end.stringValue = timeText(original.endMinute)
        start.setAccessibilityLabel("上班时间")
        end.setAccessibilityLabel("下班时间")
        start.widthAnchor.constraint(equalToConstant: 86).isActive = true
        end.widthAnchor.constraint(equalToConstant: 86).isActive = true

        let shiftRow = NiumaUI.splitRow(
            label: NiumaUI.fieldLabel("上下班时间"),
            controls: [start, NiumaUI.caption("至"), end]
        )

        let addRestButton = NiumaButton(
            "添加休息时段",
            symbol: "plus",
            style: .tinted,
            size: .compact,
            target: self,
            action: #selector(addRest)
        )
        let restHeader = NiumaUI.splitRow(label: NiumaUI.fieldLabel("非计薪休息"), controls: [addRestButton])

        restsStack.orientation = .vertical
        restsStack.alignment = .leading
        restsStack.spacing = 8
        restsStack.detachesHiddenViews = true
        for rest in original.rests {
            restRows.append(makeRest(start: rest.start, end: rest.end))
        }
        rebuildRests()

        return NiumaCard(
            style: .paper,
            views: [
                NiumaUI.sectionHeader("作息与排班", symbol: "calendar"),
                NiumaUI.fieldLabel("每周上班日"),
                dayRow,
                chinaHoliday,
                chinaHolidayStatus,
                NiumaDivider(),
                shiftRow,
                NiumaUI.caption("时间格式 HH:mm；下班早于上班表示次日下班。"),
                NiumaDivider(),
                restHeader,
                restsStack,
                NiumaUI.caption("带薪休息请删除对应时段；跨夜时段按班次自动归属次日。")
            ]
        )
    }

    /// 收入面板展示项、工作节点提醒与菜单栏快捷配置卡片。
    private func buildPanelCard() -> NSView {
        currentIncomeVisible.state = original.showCurrentIncome ? .on : .off
        monthlyIncomeVisible.state = original.showMonthlyIncome ? .on : .off
        yearlyIncomeVisible.state = original.showYearlyIncome ? .on : .off
        cheer.state = original.encouragement ? .on : .off
        workReminders.state = original.workReminders ? .on : .off

        currentIncomeVisible.setAccessibilityIdentifier("showCurrentIncome")
        monthlyIncomeVisible.setAccessibilityIdentifier("showMonthlyIncome")
        yearlyIncomeVisible.setAccessibilityIdentifier("showYearlyIncome")

        menuIncome.addItems(withTitles: MenuBarDisplay.allCases.map { $0.title })
        menuIncome.selectItem(at: MenuBarDisplay.allCases.firstIndex(of: original.menuBarDisplay) ?? 0)

        let countdownButton = NiumaButton(
            "倒计时与菜单栏…",
            symbol: "calendar.badge.clock",
            style: .tinted,
            size: .compact,
            target: self,
            action: #selector(openCountdowns)
        )

        return NiumaCard(
            style: .paper,
            views: [
                NiumaUI.sectionHeader("收入面板与提醒", symbol: "rectangle.grid.1x2"),
                currentIncomeVisible,
                monthlyIncomeVisible,
                yearlyIncomeVisible,
                cheer,
                NiumaDivider(),
                workReminders,
                NiumaUI.caption("首次开启会请求系统通知权限；应用运行期间按当天排班提醒，不包含工资金额。"),
                NiumaDivider(),
                NiumaUI.splitRow(label: NiumaUI.fieldLabel("菜单栏显示"), controls: [menuIncome]),
                NiumaUI.splitRow(label: NiumaUI.fieldLabel("独立倒计时"), controls: [countdownButton])
            ]
        )
    }

    /// 深浅主题、液态玻璃与自定义面板染色卡片。
    private func buildAppearanceCard() -> NSView {
        appearanceMode.addItems(withTitles: AppearanceMode.allCases.map { $0.title })
        appearanceMode.selectItem(at: AppearanceMode.allCases.firstIndex(of: original.panelAppearance.mode) ?? 0)
        appearanceMode.setAccessibilityIdentifier("appearanceMode")
        appearanceMode.target = self
        appearanceMode.action = #selector(updateAppearancePreview)

        panelGlass.state = original.panelAppearance.glassEnabled ? .on : .off
        panelGlass.setAccessibilityIdentifier("panelGlassEnabled")
        if #available(macOS 26.0, *) {} else { panelGlass.isEnabled = false }

        panelTintEnabled.state = original.panelAppearance.tintHex == nil ? .off : .on
        panelTintEnabled.setAccessibilityLabel("自定义面板染色")
        panelTintEnabled.setAccessibilityIdentifier("panelTintEnabled")
        panelTintEnabled.target = self
        panelTintEnabled.action = #selector(updateAppearancePreview)

        panelTint.color = original.panelAppearance.nativeTintColor ?? .systemGreen
        panelTint.isEnabled = panelTintEnabled.state == .on
        panelTint.setAccessibilityIdentifier("panelTintColor")

        let tintRow = NiumaUI.splitRow(
            label: NiumaUI.fieldLabel("自定义面板染色"),
            controls: [panelTint, panelTintEnabled],
            spacing: 10
        )

        return NiumaCard(
            style: .paper,
            views: [
                NiumaUI.sectionHeader("面板外观", symbol: "paintbrush"),
                NiumaUI.splitRow(label: NiumaUI.fieldLabel("深浅外观"), controls: [appearanceMode]),
                NiumaDivider(),
                panelGlass,
                NiumaUI.caption("液态玻璃需要 macOS 26 或更新版本；关闭时使用普通圆角背景。"),
                NiumaDivider(),
                tintRow,
                NiumaUI.caption("保存后应用面板外观；取消则保留原设置。普通背景使用轻微染色。")
            ]
        )
    }

    /// 登录自启动、应用版本更新与重置清理卡片。
    private func buildSystemCard() -> NSView {
        login.target = self
        login.action = #selector(changeLogin)
        login.setAccessibilityIdentifier("loginAtStartup")

        automaticUpdates.target = self
        automaticUpdates.action = #selector(changeAutomaticUpdates)
        updateStatus.setAccessibilityIdentifier("updateStatus")

        let location = NiumaUI.caption("配置位置：" + dataPath)
        location.isSelectable = true

        let resetButton = NiumaButton(
            "清除设置并重置…",
            symbol: "trash",
            style: .destructive,
            size: .compact,
            target: self,
            action: #selector(reset)
        )

        return NiumaCard(
            style: .paper,
            views: [
                NiumaUI.sectionHeader("系统与更新", symbol: "gearshape", trailing: NiumaBadge("v" + updates.currentVersion)),
                login,
                loginState,
                NiumaDivider(),
                automaticUpdates,
                NiumaUI.leadingRow([checkUpdate, downloadUpdate]),
                updateStatus,
                NiumaUI.caption("启动时检查，此后每24小时最多自动检查一次；仅获取公开版本信息。"),
                NiumaDivider(),
                location,
                NiumaUI.leadingRow([resetButton])
            ]
        )
    }

    /// 固定在窗口底部的操作区，随时可保存或查看校验错误。
    private func buildFooterBar() -> NSView {
        let bar = NiumaFooterBar()
        bar.translatesAutoresizingMaskIntoConstraints = false

        errorLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        errorLabel.textColor = NiumaTheme.danger
        errorLabel.setAccessibilityIdentifier("settingsError")
        errorLabel.isHidden = true

        let cancel = NiumaButton("取消修改", style: .secondary, target: self, action: #selector(cancel))
        let save = NiumaButton("保存并返回", symbol: "checkmark", style: .primary, target: self, action: #selector(save))
        save.keyEquivalent = "\r"

        let actions = NSStackView(views: [NiumaUI.caption("未保存修改可随时取消"), NSView(), cancel, save])
        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = 8

        let container = NSStackView(views: [errorLabel, actions])
        container.orientation = .vertical
        container.alignment = .leading
        container.spacing = 8
        container.detachesHiddenViews = true
        container.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(container)

        NSLayoutConstraint.activate([
            errorLabel.widthAnchor.constraint(equalTo: container.widthAnchor),
            actions.widthAnchor.constraint(equalTo: container.widthAnchor),
            container.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 20),
            container.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -20),
            container.topAnchor.constraint(equalTo: bar.topAnchor, constant: 12),
            container.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -14)
        ])
        return bar
    }

    /// 更新检查状态变化不会覆盖用户正在编辑的工资和作息。
    private func renderUpdates() {
        automaticUpdates.state = updates.automaticEnabled ? .on : .off
        checkUpdate.isEnabled = !updates.isChecking
        downloadUpdate.isHidden = updates.release == nil
        updateStatus.stringValue = updates.status
        updateStatus.isHidden = updates.status.isEmpty
    }

    /// 自动检查开关立即保存，独立于工资表单的保存与取消。
    @objc private func changeAutomaticUpdates() { updates.setAutomaticEnabled(automaticUpdates.state == .on) }

    /// 手动检查绕过每日自动检查间隔，但不并发重复请求。
    @objc private func checkUpdates() { updates.check(manual: true) }

    /// 交给签名更新器替换当前应用，工资及作息配置不参与安装。
    @objc private func openUpdateDownload() { updates.installUpdate() }

    /// 用 HH:mm 形式展示本地分钟时刻。
    private func timeText(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

    /// 解析严格的 24 小时输入，拒绝自动归一化的无效时刻。
    private func parseTime(_ text: String) throws -> Int {
        let pieces = text.split(separator: ":", omittingEmptySubsequences: false)
        guard pieces.count == 2, pieces[0].count == 2, pieces[1].count == 2,
              let hour = Int(pieces[0]), let minute = Int(pieces[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { throw SettingsError.invalidTime }
        return hour * 60 + minute
    }

    /// 创建一条休息草稿，所有内容在保存前统一验证。
    private func makeRest(start: Int, end: Int) -> RestRow {
        let a = NiumaTextField(string: timeText(start), placeholder: "12:00", monospaced: true)
        let b = NiumaTextField(string: timeText(end), placeholder: "13:00", monospaced: true)
        a.delegate = self
        b.delegate = self
        a.setAccessibilityLabel("休息开始")
        b.setAccessibilityLabel("休息结束")
        a.widthAnchor.constraint(equalToConstant: 88).isActive = true
        b.widthAnchor.constraint(equalToConstant: 88).isActive = true
        return RestRow(start: a, end: b)
    }

    /// 重建可增删休息行，不重建其正在编辑的文本框。
    private func rebuildRests() {
        for view in restsStack.arrangedSubviews {
            restsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        if restRows.isEmpty {
            let empty = NiumaUI.caption("当前无非计薪休息时段（全班次时段计薪）。")
            restsStack.addArrangedSubview(empty)
            empty.widthAnchor.constraint(equalTo: restsStack.widthAnchor).isActive = true
            return
        }
        for (index, rest) in restRows.enumerated() {
            let remove = NiumaButton("删除", symbol: "trash", style: .destructive, size: .compact, target: self, action: #selector(removeRest(_:)))
            remove.tag = index
            let row = NSStackView(views: [rest.start, NiumaUI.caption("至"), rest.end, NSView(), remove])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 8
            restsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: restsStack.widthAnchor).isActive = true
        }
    }

    /// 读取完整工资和外观草稿，保留未编辑的隐私状态并校验颜色可恢复。
    private func draft() throws -> WorkSettings {
        var settings = original
        settings.payMode = payMode.indexOfSelectedItem == 0 ? .monthly : .daily
        let input = salary.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.range(of: #"^\d+(\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: input, locale: Locale(identifier: "en_US_POSIX")) else {
            throw SettingsError.invalidSalary
        }
        settings.salary = value
        settings.weekdays = Set(weekdays.filter { $0.1.state == .on }.map { $0.0 })
        settings.startMinute = try parseTime(start.stringValue)
        settings.endMinute = try parseTime(end.stringValue)
        settings.rests = try restRows.map { try RestPeriod(start: parseTime($0.start.stringValue), end: parseTime($0.end.stringValue)) }
        settings.divisorMode = divisorMode.indexOfSelectedItem == 0 ? .schedule : .fixed
        if settings.payMode == .monthly, settings.divisorMode == .fixed,
           fixedDays.stringValue.range(of: #"^\d+(\.\d+)?$"#, options: .regularExpression) == nil {
            throw SettingsError.invalidDivisor
        }
        settings.fixedDays = Decimal(string: fixedDays.stringValue, locale: Locale(identifier: "en_US_POSIX"))
        settings.showCurrentIncome = currentIncomeVisible.state == .on
        settings.showMonthlyIncome = monthlyIncomeVisible.state == .on
        settings.showYearlyIncome = yearlyIncomeVisible.state == .on
        settings.encouragement = cheer.state == .on
        settings.workReminders = workReminders.state == .on
        settings.menuBarDisplay = MenuBarDisplay.allCases[menuIncome.indexOfSelectedItem]
        settings.menuBarIncome = settings.menuBarDisplay != .icon
        settings.chinaHolidayEnabled = chinaHoliday.state == .on
        settings.panelAppearance.glassEnabled = panelGlass.state == .on
        settings.panelAppearance.mode = AppearanceMode.allCases[appearanceMode.indexOfSelectedItem]
        if panelTintEnabled.state == .on {
            guard let hex = panelTint.color.panelTintHex else { throw SettingsError.invalidPanelTint }
            settings.panelAppearance.tintHex = hex
        } else {
            settings.panelAppearance.tintHex = nil
        }
        try settings.validate()
        return settings
    }

    /// 仅预览当前设置窗口的主题，并控制染色输入可用性；取消时不持久化。
    @objc private func updateAppearancePreview() {
        window?.appearance = AppearanceMode.allCases[appearanceMode.indexOfSelectedItem].nativeAppearance
        panelTint.isEnabled = panelTintEnabled.state == .on
        panelTint.needsDisplay = true
    }

    /// 输入变化后更新同一收入指标的预览，不把草稿写入磁盘。
    @objc private func updatePreview() {
        let monthly = payMode.indexOfSelectedItem == 0
        salaryLabel.stringValue = monthly ? "每月工资（元）" : "每天工资（元）"
        monthlyOptions.isHidden = !monthly
        fixedRow.isHidden = divisorMode.indexOfSelectedItem == 0
        do {
            let settings = try draft()
            let engine = IncomeEngine()
            let snapshot = try engine.evaluate(settings, at: Date())
            let income = settings.hideAmounts ? "••••" : IncomeViewController.money(snapshot.amount)
            preview.font = .monospacedDigitSystemFont(ofSize: 24, weight: .semibold)
            preview.textColor = NiumaTheme.ink
            preview.stringValue = income
            if monthly && settings.divisorMode == .schedule {
                previewBadge.text = "本月排班 \(engine.workdays(in: Date(), settings: settings)) 天"
            } else {
                previewBadge.text = monthly ? "固定天数折算" : "按日计薪"
            }
            errorLabel.isHidden = true
        } catch {
            preview.font = .systemFont(ofSize: 13, weight: .medium)
            preview.textColor = NiumaTheme.muted
            preview.stringValue = "填写有效工资和作息后可预览当前收入。"
            previewBadge.text = "待完善"
        }
    }

    /// 显示内置年度数据覆盖范围，并明确缺失年份的回退规则。
    @objc private func updateHolidayStatus() {
        let year = Calendar.autoupdatingCurrent.component(.year, from: Date())
        let supported = ChinaHolidayCalendar.supportedYears.sorted()
        let fallback = supported.isEmpty
            ? "未内置官方年度安排；按每周排班计算。"
            : "已内置 \(supported.map(String.init).joined(separator: "、")) 年官方安排；未内置年份按每周排班计算。"
        chinaHolidayStatus.stringValue = chinaHoliday.state == .on
            ? (ChinaHolidayCalendar.hasData(for: year) ? "已内置 \(year) 年官方安排；未内置年份按每周排班计算。" : "\(year) 年安排缺失，将按每周排班计算。")
            : fallback
        updatePreview()
    }

    /// 任何文本变更只刷新预览，不打断用户输入。
    func controlTextDidChange(_ notification: Notification) { updatePreview() }

    /// 为新的非计薪区间添加可编辑草稿。
    @objc private func addRest() {
        restRows.append(makeRest(start: 720, end: 780))
        rebuildRests()
        updatePreview()
    }

    /// 移除用户选中的休息区间，空列表表示休息也计薪。
    @objc private func removeRest(_ sender: NSButton) {
        restRows.remove(at: sender.tag)
        rebuildRests()
        updatePreview()
    }

    /// 工资和外观校验、保存全部成功后关闭设置，否则保留草稿供修正。
    @objc private func save() {
        do { try onSave(draft()); close() }
        catch { showError(error) }
    }

    /// 打开独立倒计时设置，保留未保存的工资草稿。
    @objc private func openCountdowns() { onCountdowns?() }

    /// 放弃工资作息和外观草稿；立即生效的系统登录开关单独说明。
    @objc private func cancel() { close() }

    /// 非正式包禁用系统登录项入口；正式包展示系统实际注册状态。
    private func updateLoginState() {
        guard AppBuildChannel.current.allowsLoginItemRegistration else {
            login.isEnabled = false
            login.state = .off
            loginState.stringValue = "当前为" + AppBuildChannel.current.title + "，不允许注册登录自启动。"
            return
        }
        let status = SMAppService.mainApp.status
        login.state = status == .enabled ? .on : .off
        switch status {
        case .enabled: loginState.stringValue = "已开启；本次登录内退出后不会自行重启。"
        case .requiresApproval: loginState.stringValue = "等待系统批准，请到系统设置的登录项中确认。"
        case .notRegistered: loginState.stringValue = "未开启。此开关立即生效，不受取消工资修改影响。"
        case .notFound: loginState.stringValue = "系统未找到应用，请先将正式应用安装到应用程序。"
        @unknown default: loginState.stringValue = "无法确定登录启动状态，请检查系统设置。"
        }
    }

    /// 再次校验包环境后调用系统服务，避免非正式包通过动作调用注册自启动。
    @objc private func changeLogin() {
        guard AppBuildChannel.current.allowsLoginItemRegistration else { updateLoginState(); return }
        do {
            if login.state == .on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { showError(error) }
        updateLoginState()
    }

    /// 从系统设置返回时重新读取可能已被撤销的登录权限。
    func windowDidBecomeKey(_ notification: Notification) { updateLoginState() }

    /// 关闭当前颜色选择器并释放窗口与草稿，有效配置仍由应用持有。
    func windowWillClose(_ notification: Notification) {
        if panelTint.isActive { panelTint.deactivate(); NSColorPanel.shared.close() }
        onClose?()
    }

    /// 清楚说明清理范围，经确认才交给应用执行真实清理。
    @objc private func reset() {
        let alert = NSAlert()
        alert.messageText = "清除设置并重置？"
        alert.informativeText = "将删除本应用的工资、作息、倒计时、显示及更新检查偏好，并关闭登录自动启动。应用本体和其他文件不会被删除。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "清除并重置")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        do { try onReset(); close() }
        catch { showError(error) }
    }

    /// 展示可恢复的错误，不丢弃用户草稿或静默覆盖旧文件。
    private func showError(_ error: Error) {
        errorLabel.stringValue = error.localizedDescription
        errorLabel.isHidden = false
    }
}
