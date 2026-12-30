import AppKit
import NiumaCore

/// 在真实 NSStatusItem 和编辑器上验证显示宽度、隐私及唯一刷新任务。
@main
struct CountdownUIIntegrationTests {
    /// 从委托读取受测对象，仅用于集成断言，不修改实现状态。
    @MainActor static func value<T>(_ object: Any, _ name: String) -> T? {
        Mirror(reflecting: object).children.first { $0.label == name }?.value as? T
    }
    /// 用真实倒计时快照验证卡片入口、复用、长标题、到达与收起行为。
    @MainActor static func checkCards(defaults: UserDefaults) throws {
        let controller = IncomeViewController()
        controller.layoutDefaults = defaults
        var opened = false
        controller.onCountdowns = { opened = true }
        let now = Date()
        let events = [CountdownEvent(title: "过年放假", targetAt: now.addingTimeInterval(37 * 86400 + 28620)),
                      CountdownEvent(title: String(repeating: "长", count: 32), targetAt: now.addingTimeInterval(3661)),
                      CountdownEvent(title: "下班", type: .nextWorkEnd), CountdownEvent(title: "生日", targetAt: now)]
        let snapshots = try CountdownEngine().evaluate(events, work: nil, at: now)
        controller.renderCheer(CheerPreferences(), report: nil, hidden: false, phase: .working, away: false, merit: 0, error: nil)
        controller.renderCountdowns([snapshots[1]])
        guard let card = findButton(controller.view, title: "过年放假") else { preconditionFailure("倒计时卡片应可点击") }
        precondition(card.toolTip?.contains("37天 07:57") == true && card.image != nil)
        card.performClick(nil); precondition(opened)
        let height = controller.preferredContentSize.height
        controller.renderCountdowns(snapshots)
        precondition(findButton(controller.view, title: events[1].title) === card && card.toolTip?.contains("01:01:01") == true)
        precondition(findButton(controller.view, title: "生日")?.toolTip?.contains("已到达") == true)
        precondition(findButton(controller.view, title: "下班") == nil && controller.preferredContentSize.height > height)
        controller.renderCountdowns([snapshots[3]])
        precondition(card.toolTip?.contains("请先设置作息") == true)
        controller.renderCountdowns([])
        precondition(controller.preferredContentSize.height < height, "无倒计时应收起卡片高度")
        precondition(card.isHiddenOrHasHiddenAncestor || !card.isDescendant(of: controller.view), "空列表不能点击旧事件")
        print("PASS: 倒计时卡片、入口、三条上限、长标题、到期及无排班")
    }

    /// 运行真实 AppKit 生命周期，隔离菜单偏好并验证首页卡片。
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("niuma-ui-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let domain = "niuma-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defaults.set(false, forKey: "updates.enabled")
        defer { defaults.removePersistentDomain(forName: domain) }
        try checkCards(defaults: defaults)
        var work = WorkSettings(); work.salary = 1000; work.hideAmounts = true
        try SettingsStore(directory: directory).save(work)
        var preferences = CountdownPreferences()
        preferences.events = [CountdownEvent(title: "离职与美好生活", targetAt: Date().addingTimeInterval(7200))]
        preferences.menuCountdownID = preferences.events[0].id
        let store = CountdownStore(directory: directory)
        let notification = Notification(name: NSApplication.didFinishLaunchingNotification)
        for width in [60.0, 120, 240] {
            preferences.menuWidth = width; preferences.menuMode = .both
            try store.save(preferences)
            let delegate = AppDelegate(store: SettingsStore(directory: directory), updates: UpdateController(defaults: defaults))
            delegate.applicationDidFinishLaunching(notification)
            let item: NSStatusItem = value(delegate, "statusItem")!
            precondition(item.length == width)
            precondition(item.button?.title.contains("¥") == false)
            precondition(item.button?.title.isEmpty == false)
            precondition(item.button?.toolTip?.contains("离职与美好生活") == true)
            let timer: Timer? = value(delegate, "refreshTimer")
            precondition(timer?.isValid == true)
            delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
            precondition(timer?.isValid == false)
            NSStatusBar.system.removeStatusItem(item)
        }
        preferences.menuMode = .icon
        try store.save(preferences)
        let delegate = AppDelegate(store: SettingsStore(directory: directory), updates: UpdateController(defaults: defaults))
        delegate.applicationDidFinishLaunching(notification)
        let timer: Timer? = value(delegate, "refreshTimer")
        precondition(timer?.isValid == true)
        precondition(timer!.fireDate.timeIntervalSinceNow > 7100, "仅图标时只等待到期，不每秒刷新")
        let item: NSStatusItem = value(delegate, "statusItem")!
        precondition(item.button?.title == "")
        delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        NSStatusBar.system.removeStatusItem(item)
        var saved: CountdownPreferences?
        let editor = CountdownWindowController(preferences: preferences, legacyIncome: false, onSave: { saved = $0 })
        editor.showWindow(nil)
        let editorContent = editor.window!.contentView!
        precondition(findView(NSDatePicker.self, in: editorContent) == nil, "不应再使用拆分的 NSDatePicker")
        precondition(findView(CountdownTargetPicker.self, in: editorContent) != nil, "应使用统一的 CountdownTargetPicker")
        let save: NSButton = findButton(editorContent, title: "保存")!
        save.performClick(nil)
        precondition(saved == preferences)

        // 验证统一目标选择弹窗：切换为下一次下班并保存。
        var workEndSaved: CountdownPreferences?
        let workEndEditor = CountdownWindowController(preferences: preferences, legacyIncome: false, onSave: { workEndSaved = $0 })
        workEndEditor.showWindow(nil)
        workEndEditor.window!.contentView!.layoutSubtreeIfNeeded()
        let workEndPicker = findView(CountdownTargetPicker.self, in: workEndEditor.window!.contentView!)!
        workEndPicker.performClick(nil)
        precondition(workEndPicker.isPopoverShown, "点击目标选择器应展开弹窗")
        let workEndPopoverView = workEndPicker.popoverController!.view
        findButton(workEndPopoverView, title: "下一次下班")!.performClick(nil)
        precondition(workEndPicker.countdownType == .nextWorkEnd, "切换分段应更新规则为下一次下班")
        findButton(workEndEditor.window!.contentView!, title: "保存")!.performClick(nil)
        precondition(workEndSaved?.events.first?.type == .nextWorkEnd, "保存后应保留下一次下班规则")

        // 验证从下一次下班切回指定时间并修改日期与时分后保存。
        var fixedSaved: CountdownPreferences?
        let fixedEditor = CountdownWindowController(preferences: workEndSaved!, legacyIncome: false, onSave: { fixedSaved = $0 })
        fixedEditor.showWindow(nil)
        fixedEditor.window!.contentView!.layoutSubtreeIfNeeded()
        let fixedPicker = findView(CountdownTargetPicker.self, in: fixedEditor.window!.contentView!)!
        fixedPicker.performClick(nil)
        let fixedPopoverView = fixedPicker.popoverController!.view
        findButton(fixedPopoverView, title: "指定时间")!.performClick(nil)
        findButton(fixedPopoverView, title: "今天")!.performClick(nil)
        let hourPopup = findView(NiumaPopUpButton.self, identifier: "countdownHourPopup", in: fixedPopoverView)!
        let minutePopup = findView(NiumaPopUpButton.self, identifier: "countdownMinutePopup", in: fixedPopoverView)!
        hourPopup.selectItem(at: 9)
        _ = NSApp.sendAction(hourPopup.action!, to: hourPopup.target, from: hourPopup)
        minutePopup.selectItem(at: 30)
        _ = NSApp.sendAction(minutePopup.action!, to: minutePopup.target, from: minutePopup)
        findButton(fixedPopoverView, title: "完成")!.performClick(nil)
        precondition(!fixedPicker.isPopoverShown, "点击完成应收起弹窗")
        findButton(fixedEditor.window!.contentView!, title: "保存")!.performClick(nil)
        precondition(fixedSaved?.events.first?.type == .fixed, "保存后应切回指定时间")
        let calendar = Calendar.autoupdatingCurrent
        let todayComps = calendar.dateComponents([.year, .month, .day], from: Date())
        let savedComps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fixedSaved!.events[0].targetAt!)
        precondition(
            savedComps.year == todayComps.year &&
            savedComps.month == todayComps.month &&
            savedComps.day == todayComps.day &&
            savedComps.hour == 9 &&
            savedComps.minute == 30 &&
            savedComps.second == 0,
            "保存后的日期与时分应匹配弹窗选择"
        )
        // 不改系统时钟：真实调度器在隐藏面板期间删除到期项并写回隔离文件。
        preferences.events = [CountdownEvent(title: "即将到期", targetAt: Date().addingTimeInterval(1)),
                              CountdownEvent(title: "稍后", targetAt: Date().addingTimeInterval(3600))]
        preferences.menuMode = .countdown
        preferences.menuCountdownID = preferences.events[0].id
        try store.save(preferences)
        let expiringDelegate = AppDelegate(store: SettingsStore(directory: directory), updates: UpdateController(defaults: defaults))
        expiringDelegate.applicationDidFinishLaunching(notification)
        let expiryLimit = Date().addingTimeInterval(5)
        while try store.load().events.count == 2 && Date() < expiryLimit {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        let reloaded = try store.load()
        precondition(reloaded.events == [preferences.events[1]])
        precondition(reloaded.menuCountdownID == nil)
        let expiredItem: NSStatusItem = value(expiringDelegate, "statusItem")!
        precondition(expiredItem.button?.toolTip?.contains("稍后") == true, "主倒计时到期后应显示剩余事件")
        expiringDelegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        NSStatusBar.system.removeStatusItem(expiredItem)
        preferences.events = [CountdownEvent(title: "退出期间到期", targetAt: Date().addingTimeInterval(-1))]
        try store.save(preferences)
        let reopenedDelegate = AppDelegate(store: SettingsStore(directory: directory), updates: UpdateController(defaults: defaults))
        reopenedDelegate.applicationDidFinishLaunching(notification)
        let reopenedPreferences = try store.load()
        precondition(reopenedPreferences.events.isEmpty, "重启时清理过期项")
        let reopenedItem: NSStatusItem = value(reopenedDelegate, "statusItem")!
        precondition(reopenedItem.button?.title == "", "最后一条到期后菜单栏只剩图标")
        reopenedDelegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        NSStatusBar.system.removeStatusItem(reopenedItem)
        print("PASS: 原生宽度、隐私、到期单次调度、编辑器保存及隐藏面板到期删除重载")
    }
    /// 递归寻找真实按钮，模拟保存操作验证表单与持久化回调。
    @MainActor static func findButton(_ view: NSView, title: String) -> NSButton? {
        if let button = view as? NSButton, button.title == title { return button }
        return view.subviews.compactMap { findButton($0, title: title) }.first
    }
    /// 递归查找指定类型的视图，可选按无障碍标识筛选。
    @MainActor static func findView<T: NSView>(_ type: T.Type, identifier: String? = nil, in view: NSView) -> T? {
        if let match = view as? T, identifier == nil || match.accessibilityIdentifier() == identifier { return match }
        return view.subviews.compactMap { findView(type, identifier: identifier, in: $0) }.first
    }
}
