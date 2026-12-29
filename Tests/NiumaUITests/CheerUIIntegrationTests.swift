import AppKit
import QuartzCore
import ImageIO
import UniformTypeIdentifiers
import NiumaCore

/// 真实原生控件、真实独立文件与计时器生命周期的集成验证。
@main @MainActor
struct CheerUIIntegrationTests {
    /// 使用唯一临时目录，禁止读取或更改用户工资及愿望。
    static let directory = FileManager.default.temporaryDirectory.appendingPathComponent("niuma-cheer-ui-" + UUID().uuidString)
    /// 遍历真实视图树，供按钮、文本及控件断言复用。
    static func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
    /// 按标题定位原生操作按钮，失败立即暴露缺失入口。
    static func button(_ title: String, in root: NSView) -> NSButton {
        views(root).compactMap { $0 as? NSButton }.first { $0.title == title }!
    }
    /// 用实际标识查找输入框，不依赖布局或子视图顺序。
    static func field(_ id: String, in root: NSView) -> NSTextField {
        views(root).compactMap { $0 as? NSTextField }.first { $0.accessibilityIdentifier() == id }!
    }
    /// 获取可见文本，不把隐藏页当作可见交互结果。
    static func labels(_ root: NSView) -> [String] {
        views(root).compactMap { view in (view as? NSTextField).flatMap { $0.isHiddenOrHasHiddenAncestor ? nil : $0.stringValue } }
    }
    /// 在主线程运行计时器，验证自动木鱼没有残留任务。
    static func pump(_ seconds: TimeInterval) {
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }
    /// 分段计薪涉及循环小数，按远高于分的精度容差比较，不把Decimal尾差误判为重复结算。
    static func sameAmount(_ lhs: Decimal, _ rhs: Decimal) -> Bool {
        abs(lhs - rhs) < Decimal(string: "0.00000001")!
    }
    /// 可选保存真实原生视图渲染，用于视觉检查；不捕获用户桌面内容。
    static func capture(_ controller: IncomeViewController, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["NIUMA_UI_ARTIFACTS"] else { return }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        controller.view.layoutSubtreeIfNeeded()
        let brand = views(controller.view).compactMap { $0 as? NSTextField }.first { $0.stringValue == AppBuildChannel.current.displayName }!
        let box = brand.convert(brand.bounds, to: controller.view)
        let background = controller.view as! IncomePanelBackgroundView
        precondition(background.contentView.bounds.size == controller.view.bounds.size, "内容容器尺寸应同步")
        precondition(controller.view.bounds.insetBy(dx: 0, dy: 0).contains(box), "标题不可被面板边缘裁切")
        let bitmap = controller.view.bitmapImageRepForCachingDisplay(in: controller.view.bounds)!
        controller.view.cacheDisplay(in: controller.view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
        print("原生面板尺寸 \(name)：\(controller.preferredContentSize)")
    }
    /// 分开保存不同愿望的首页区域，便于对照图标、金额和双列卡片。
    static func captureHomeSection(_ controller: IncomeViewController, name: String = "home-prototype-alignment") throws {
        guard let path = ProcessInfo.processInfo.environment["NIUMA_UI_ARTIFACTS"] else { return }
        let section = views(controller.view).first { $0 is CheerContentView }!
        let frame = section.convert(section.bounds, to: controller.view).insetBy(dx: -18, dy: 0)
        let bitmap = controller.view.bitmapImageRepForCachingDisplay(in: frame)!
        controller.view.cacheDisplay(in: frame, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
    }
    /// 保存正在显示的图层姿态，避免静态视图截图遗漏木槌和鱼身的实际运动。
    static func captureStrike(_ button: NSButton, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["NIUMA_UI_ARTIFACTS"],
              let display = button.layer?.presentation() else { return }
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(button.bounds.width * 2), pixelsHigh: Int(button.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
        context.scaleBy(x: 2, y: 2)
        context.setFillColor(NSColor(calibratedWhite: 0.98, alpha: 1).cgColor); context.fill(button.bounds)
        display.render(in: context)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
    }
    /// 录制真实呈现图层的一次敲击，导出可直接回看的动画证据。
    static func captureStrikeDemo(_ button: NSButton) throws {
        guard let path = ProcessInfo.processInfo.environment["NIUMA_UI_ARTIFACTS"] else { return }
        let url = URL(fileURLWithPath: path).appendingPathComponent("woodfish-interaction.gif")
        let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, 27, nil)!
        CGImageDestinationSetProperties(output, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        button.performClick(nil)
        for index in 0..<27 {
            pump(0.025)
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(button.bounds.width * 2), pixelsHigh: Int(button.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
            context.scaleBy(x: 2, y: 2)
            context.setFillColor(NSColor(calibratedWhite: 0.98, alpha: 1).cgColor); context.fill(button.bounds)
            button.layer!.presentation()!.render(in: context)
            CGImageDestinationAddImage(output, bitmap.cgImage!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: index == 26 ? 0.7 : 0.035]] as CFDictionary)
        }
        precondition(CGImageDestinationFinalize(output), "交互动画证据应能导出")
    }
    /// 读取隔离应用内部状态作集成断言，不修改私有状态或测试正式数据。
    static func value<T>(_ object: Any, _ name: String) -> T? {
        Mirror(reflecting: object).children.first { $0.label == name }?.value as? T
    }
    /// 用真实应用委托和可控时间验证事件、调薪和原子保存失败回滚。
    static func verifyCoordinator() throws {
        let folder = directory.appendingPathComponent("coordinator")
        let salaryStore = SettingsStore(directory: folder); let store = CheerStore(directory: folder)
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .autoupdatingCurrent
        var clock = calendar.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 10))!
        var work = WorkSettings(); work.payMode = .daily; work.salary = 500
        try salaryStore.save(work)
        var preferences = CheerPreferences()
        preferences.reportsEnabled = true; preferences.notificationsEnabled = false
        preferences = try preferences.settled(at: clock, work: work, engine: IncomeEngine(calendar: calendar))
        preferences.wishes = [CheerWish(name: "测试愿望", target: 1000, seed: 0, baseline: 0)]
        try store.save(preferences)
        let domain = "niuma-cheer-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!; defaults.set(false, forKey: "updates.enabled")
        defer { defaults.removePersistentDomain(forName: domain) }
        let delegate = AppDelegate(store: salaryStore, updates: UpdateController(defaults: defaults), clock: { clock })
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        defer {
            delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
            if let item: NSStatusItem = value(delegate, "statusItem") { NSStatusBar.system.removeStatusItem(item) }
        }
        delegate.perform(NSSelectorFromString("cheerLeft:"), with: Notification(name: Notification.Name("com.apple.screenIsLocked")))
        clock += 60
        delegate.perform(NSSelectorFromString("cheerLeft:"), with: Notification(name: NSWorkspace.willSleepNotification))
        clock += 14 * 60
        delegate.perform(NSSelectorFromString("cheerReturned:"), with: Notification(name: NSWorkspace.didWakeNotification))
        let pending: BreakReport? = value(delegate, "breakReport"); precondition(pending == nil)
        delegate.perform(NSSelectorFromString("cheerReturned:"), with: Notification(name: Notification.Name("com.apple.screenIsUnlocked")))
        let report: BreakReport = value(delegate, "breakReport")!
        print("协调器战报：\(report.amount)")
        precondition(sameAmount(report.amount, Decimal(string: "15.625")!), "真实协调器只生成一条15分钟战报")
        NSApp.mainMenu!.items[0].submenu!.performActionForItem(at: 1)
        let editor: SettingsWindowController = value(delegate, "settingsWindow")!
        let save: (WorkSettings) throws -> Void = value(editor, "onSave")!
        work.salary = 1000
        try save(work)
        let saved = try store.load()
        print("调薪保存累计：\(saved.earned)，新工资：\(String(describing: saved.work?.salary))")
        precondition(sameAmount(saved.earned, report.amount) && saved.work?.salary == 1000, "调薪前先按旧工资结算")
        clock += 15 * 60
        delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        let settled = try store.load()
        print("调薪后累计：\(settled.earned)")
        precondition(sameAmount(settled.earned, Decimal(string: "46.875")!), "调薪后15分钟按新工资计薪")
        try FileManager.default.removeItem(at: store.fileURL)
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: false)
        work.salary = 2000
        do { try save(work); preconditionFailure("写入失败必须拒绝发布新工资") }
        catch { let restored = try salaryStore.load(); precondition(restored?.salary == 1000) }
        try FileManager.default.removeItem(at: store.fileURL); try store.save(settled)
        editor.onClose = nil; editor.close()
        print("PASS: 真实应用事件去重、战报、调薪生效区间及写入失败工资回滚")
    }
    /// 以旧格式和同名愿望验证独立换图标、快捷入口、关闭和失败重试。
    static func checkIcons(_ controller: IncomeViewController, store: CheerStore, original: CheerPreferences) throws {
        let old = try JSONDecoder().decode(CheerWish.self, from: Data(#"{"id":"legacy","name":"小米 SU7","target":300000,"seed":3468.76,"baseline":0}"#.utf8))
        precondition(old.iconID == nil && WishIcons.resolved(old.iconID) == "cow" && WishIcons.resolved("future") == "cow")
        var sample = original
        sample.wishes = [old, CheerWish(name: old.name, target: 500, seed: 0, baseline: 0, iconID: "gift")]
        let save = controller.onSaveCheer!
        try save(sample)
        controller.selectCheerPage(0)
        controller.view.layoutSubtreeIfNeeded()
        let icon = button("更换图标", in: controller.view)
        let center = icon.convert(NSPoint(x: icon.bounds.midX, y: icon.bounds.midY), to: controller.view.superview)
        precondition(controller.view.hitTest(center) === icon, "点击首页图标不能被整行按钮拦截")
        icon.performClick(nil)
        precondition(button("小牛", in: controller.view).state == .on)
        controller.onSaveCheer = { _ in throw CheerError.invalid("暂时无法写入") }
        button("跑车", in: controller.view).performClick(nil)
        precondition(labels(controller.view).contains("暂时无法写入"), "失败时不退出选择面板")
        controller.onSaveCheer = save
        button("跑车", in: controller.view).performClick(nil)
        let updated = try store.load(); sample.wishes[0].iconID = "car"
        precondition(updated == sample, "仅修改目标图标，不改变其他愿望、金额和累计起点")
        try captureHomeSection(controller, name: "wish-car")
        button("更换图标", in: controller.view).performClick(nil)
        precondition(button("跑车", in: controller.view).state == .on)
        try capture(controller, name: "wish-picker")
        button("关闭", in: controller.view).performClick(nil)
        precondition(button("更换图标", in: controller.view).image === WishIcons.images["car"])
        controller.selectCheerPage(2)
        button("更换图标", in: controller.view).performClick(nil)
        button("关闭", in: controller.view).performClick(nil)
        controller.onCheerPageChange?()
        precondition(labels(controller.view).contains("¥3,468.76 / ¥300,000.00"), "同页关闭选择器后恢复金额刷新")
        button("更换图标", in: controller.view).performClick(nil)
        button("无图标", in: controller.view).performClick(nil)
        let cleared = try store.load(); sample.wishes[0].iconID = "none"; precondition(cleared == sample)
        precondition(labels(controller.view).contains(old.name), "同页保存图标后回到愿望列表")
        controller.selectCheerPage(0)
        precondition(!views(controller.view).contains { $0 is WishIconButton }, "无图标应移除入口")
        try save(original); controller.selectCheerPage(0)
        print("PASS: 旧愿望、首页命中、快捷换图、失败重试、同名隔离及无图标回读")
    }

    /// 只向测试面板发送拖动事件，不移动系统指针或点击用户窗口。
    static func dragFirstRow(_ editor: HomeLayoutEditor) {
        let window = editor.window!
        let handles = views(editor).filter { $0.gestureRecognizers.contains { $0 is NSPanGestureRecognizer } }
        precondition(handles.count == 6)
        let first = handles[0].convert(handles[0].bounds, to: nil)
        let second = handles[1].convert(handles[1].bounds, to: nil)
        for step in 0...6 {
            let point = NSPoint(x: first.midX, y: first.midY + (second.midY - first.midY) * CGFloat(min(5, step)) / 5)
            let type: NSEvent.EventType = step == 0 ? .leftMouseDown : step == 6 ? .leftMouseUp : .leftMouseDragged
            window.sendEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: step, clickCount: 1, pressure: 1)!)
            pump(0.02)
        }
    }

    /// 使用真实组件编辑器验证多条倒计时、拖动、隐藏、重载及恢复默认。
    static func checkLayout(_ controller: IncomeViewController) throws {
        let defaults = controller.layoutDefaults
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 9))!
        let event = CountdownEvent(title: "过年放假", targetAt: now.addingTimeInterval(37 * 86400 + 28620))
        let snapshots = try CountdownEngine().evaluate([event], work: nil, at: now)
        controller.renderCountdowns(snapshots)
        controller.view.window?.setContentSize(controller.preferredContentSize)
        try capture(controller, name: "home-countdown")
        let multiple = [event, CountdownEvent(title: "下班", targetAt: now.addingTimeInterval(3625)),
                        CountdownEvent(title: "发薪日", targetAt: now.addingTimeInterval(3 * 86400 + 7200))]
        controller.renderCountdowns(try CountdownEngine().evaluate(multiple, work: nil, at: now))
        controller.view.window?.setContentSize(controller.preferredContentSize)
        let appearance = controller.view.appearance
        controller.view.appearance = NSAppearance(named: .darkAqua)
        try capture(controller, name: "home-multiple-dark")
        controller.view.appearance = appearance
        controller.renderCountdowns(snapshots)
        controller.view.window?.setContentSize(controller.preferredContentSize)
        button("编辑首页", in: controller.view).performClick(nil)
        try capture(controller, name: "home-editor")
        let editor = views(controller.view).compactMap { $0 as? HomeLayoutEditor }.first!
        let switches = views(editor).compactMap { $0 as? HomeVisibilitySwitch }
        dragFirstRow(editor)
        print("拖动后首行：\(switches.first?.accessibilityLabel() ?? "")")
        precondition(switches.count == 6 && switches.first?.accessibilityLabel() == "显示倒计时")
        let arrows = views(editor).compactMap { $0 as? NSButton }.filter { $0.imagePosition == .imageOnly }
        arrows.first { $0.tag == 2 }!.performClick(nil)
        precondition(switches.first?.accessibilityLabel() == "显示收入卡片")
        arrows.first { $0.tag == 1 }!.performClick(nil)
        for control in switches where [2, 5].contains(control.tag) {
            control.performClick(nil)
        }
        controller.onCheerPageChange?()
        button("完成", in: editor).performClick(nil)
        let saved = HomeLayoutSettings.load(from: defaults)
        precondition(saved.order.first == .countdown && saved.hidden == [.quote, .woodfish])
        let cards = views(controller.view).compactMap { $0 as? HomeShortcutButton }
        precondition(cards.count == 1 && cards[0].title == "摸鱼战报" && cards[0].bounds.width == 304)
        let countdown = button(event.title, in: controller.view)
        let income = field("currentIncome", in: controller.view)
        precondition(countdown.convert(countdown.bounds, to: controller.view).midY > income.convert(income.bounds, to: controller.view).midY)
        try capture(controller, name: "home-custom")
        let reopened = IncomeViewController(); reopened.layoutDefaults = defaults
        reopened.renderCheer(CheerPreferences(), report: nil, hidden: false, phase: .working, away: false, merit: 0, error: nil)
        precondition(views(reopened.view).compactMap { $0 as? HomeShortcutButton }.count == 1)
        button("编辑首页", in: controller.view).performClick(nil)
        button("恢复默认", in: controller.view).performClick(nil)
        button("取消", in: controller.view).performClick(nil)
        precondition(HomeLayoutSettings.load(from: defaults) == saved)
        button("编辑首页", in: controller.view).performClick(nil)
        let controls = views(controller.view).compactMap { $0 as? HomeVisibilitySwitch }
        for control in controls where control.state == .on { control.performClick(nil) }
        button("完成", in: controller.view).performClick(nil)
        precondition(HomeLayoutSettings.load(from: defaults).hidden.count == 6)
        precondition(controller.preferredContentSize.height < 240, "全部隐藏后面板应收起高度并保留编辑入口")
        button("编辑首页", in: controller.view).performClick(nil)
        button("恢复默认", in: controller.view).performClick(nil)
        button("完成", in: controller.view).performClick(nil)
        precondition(HomeLayoutSettings.load(from: defaults) == HomeLayoutSettings())
        controller.renderCountdowns([])
        print("PASS: 首页编辑与刷新、隐藏排序、单卡宽度、面板重开、取消与恢复默认")
    }

    /// 按真实控件验证首页布局、愿望操作、隐私与木鱼生命周期。
    static func main() throws {
        setbuf(stdout, nil)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CheerStore(directory: directory)
        var work = WorkSettings(); work.payMode = .daily; work.salary = 500
        work.panelAppearance.tintHex = "FFDD00"
        let engine = IncomeEngine()
        let now = Calendar.autoupdatingCurrent.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 15))!
        let snapshot = try engine.evaluate(work, at: now)
        var preferences = try CheerPreferences().settled(at: now, work: work, engine: engine)
        let controller = IncomeViewController()
        let domain = "niuma-home-" + UUID().uuidString
        controller.layoutDefaults = UserDefaults(suiteName: domain)!
        defer { controller.layoutDefaults.removePersistentDomain(forName: domain) }
        let panel = IncomePanel(); panel.contentViewController = controller
        var merit = 0
        controller.onStrike = { merit += 1; return merit }
        controller.onSaveCheer = { value in try store.save(value); preferences = value }
        controller.onCheerPageChange = {
            controller.render(snapshot, settings: work)
            controller.renderCheer(preferences, report: nil, hidden: work.hideAmounts, phase: .working, away: false, merit: merit, error: nil)
        }
        controller.render(snapshot, settings: work)
        controller.renderCheer(preferences, report: nil, hidden: false, phase: .working, away: false, merit: 0, error: nil)
        panel.setContentSize(controller.preferredContentSize); panel.orderFrontRegardless()
        let navigation = views(controller.view).compactMap { $0 as? PrototypeTabs }.first!
        let tabs = views(navigation).compactMap { $0 as? NSButton }
        precondition(tabs.count == 4 && navigation.accessibilityChildren()?.count == 4)
        tabs[2].performClick(nil)
        precondition(navigation.selectedSegment == 2 && tabs.filter { $0.state == .on }.count == 1)
        tabs[0].performClick(nil)
        precondition(navigation.selectedSegment == 0)
        for asset in ArtworkAsset.allCases { precondition(NSImage(contentsOf: asset.url) != nil, "打包图稿必须可读取") }
        print("PASS: 四页原型导航点击及图稿资源打包加载")
        controller.selectCheerPage(2)
        button("＋", in: controller.view).performClick(nil)
        field("wishNameInput", in: controller.view).stringValue = "周末去海边"
        precondition(views(controller.view).contains { ($0 as? NSButton)?.title == "选择图标" }, "新增愿望应提供图标入口")
        button("选择图标", in: controller.view).performClick(nil)
        let icons = views(controller.view).compactMap { $0 as? NSButton }.filter { $0.accessibilityIdentifier().hasPrefix("wishIcon-") }
        precondition(icons.count == 24 && icons.allSatisfy { $0.image != nil } && button("小牛", in: controller.view).state == .on)
        controller.onCheerPageChange?()
        button("海岛", in: controller.view).performClick(nil)
        precondition(field("wishNameInput", in: controller.view).stringValue == "周末去海边", "选择图标应保留表单内容")
        field("wishTargetInput", in: controller.view).stringValue = "0"
        button("保存愿望", in: controller.view).performClick(nil)
        precondition(preferences.wishes.isEmpty, "零目标不保存，保留输入")
        field("wishTargetInput", in: controller.view).stringValue = "30"
        button("保存愿望", in: controller.view).performClick(nil)
        let created = try store.load(); precondition(created.wishes.first?.name == "周末去海边")
        precondition(created.wishes.first?.iconID == "island")
        precondition(labels(controller.view).contains("¥0.00 / ¥30.00"))
        button("编辑", in: controller.view).performClick(nil)
        button("选择图标", in: controller.view).performClick(nil)
        precondition(button("海岛", in: controller.view).state == .on, "保存后编辑应回显选择")
        button("无图标", in: controller.view).performClick(nil)
        try capture(controller, name: "wish-form-none")
        button("取消", in: controller.view).performClick(nil)
        precondition(preferences == created, "取消不能覆盖已保存图标")
        button("编辑", in: controller.view).performClick(nil)
        field("wishSeedInput", in: controller.view).stringValue = "31.25"
        try capture(controller, name: "wish-form")
        button("保存愿望", in: controller.view).performClick(nil)
        precondition(labels(controller.view).contains("已达成 ✓ · 奖励由你决定"))
        for title in ["编辑", "删除"] {
            let action = button(title, in: controller.view)
            precondition(action.image != nil && !action.isBordered && action.bounds.height >= 28)
        }
        precondition(!labels(controller.view).contains(where: { $0.contains("各愿望独立展示") }), "去掉红框里的说明文字")
        try capture(controller, name: "cheer-wishes")
        controller.selectCheerPage(0)
        let cards = views(controller.view).compactMap { $0 as? HomeShortcutButton }
        precondition(cards.count == 2 && abs(cards[0].frame.width - cards[1].frame.width) < 0.1 && cards.allSatisfy { $0.bounds.height == 98 }, "首页双列卡片等宽且保留完整高度")
        let left = cards[0].convert(cards[0].bounds, to: controller.view)
        let right = cards[1].convert(cards[1].bounds, to: controller.view)
        precondition(abs(right.minX - left.maxX - 12) < 0.1, "卡片间距沿用原型12点")
        let wishSummary = button("我的小盼头", in: controller.view)
        let summaryFrame = wishSummary.convert(wishSummary.bounds, to: controller.view)
        let section = views(controller.view).first { $0 is CheerContentView }!
        let sectionFrame = section.convert(section.bounds, to: controller.view)
        print("愿望区域边距：左 \(summaryFrame.minX - sectionFrame.minX)，右 \(sectionFrame.maxX - summaryFrame.maxX)，高度 \(summaryFrame.height)")
        precondition(abs(summaryFrame.minX - sectionFrame.minX) < 0.1 && abs(summaryFrame.maxX - sectionFrame.maxX) < 0.1, "愿望区域必须与内容区两侧对齐，不能因按钮装饰边距越界")
        precondition(summaryFrame.height >= 80, "愿望摘要保留上下内边距，不挤压名称、金额与进度条")
        precondition(labels(controller.view).contains("给自己充个电") && !labels(controller.view).contains(where: { $0.hasPrefix("还差 ") }), "首页展示精简摘要及分组标题")
        var preview = preferences
        preview.wishes[0].name = "手机"; preview.wishes[0].target = 100000; preview.wishes[0].seed = Decimal(string: "28.26")!
        preview.wishes[0].iconID = "phone"
        controller.renderCheer(preview, report: nil, hidden: false, phase: .working, away: false, merit: 0, error: nil)
        try capture(controller, name: "cheer-home"); try captureHomeSection(controller)
        try checkLayout(controller)
        try checkIcons(controller, store: store, original: preferences)
        button("管理愿望 ↗", in: controller.view).performClick(nil)
        precondition(navigation.selectedSegment == 2, "管理愿望文字入口可点击")
        controller.selectCheerPage(0)
        button("我的小盼头", in: controller.view).performClick(nil)
        precondition(navigation.selectedSegment == 2, "横向愿望整行可点击")
        controller.selectCheerPage(0)
        button("摸鱼战报", in: controller.view).performClick(nil)
        precondition(navigation.selectedSegment == 1, "战报整卡可点击")
        controller.selectCheerPage(0)
        button("敲敲木鱼", in: controller.view).performClick(nil)
        precondition(navigation.selectedSegment == 3, "木鱼整卡可点击")
        controller.selectCheerPage(0); work.hideAmounts = true; controller.onCheerPageChange?()
        let hiddenPreview = button("我的小盼头", in: controller.view)
        button("更换图标", in: controller.view).performClick(nil)
        precondition(labels(controller.view).contains("请先显示金额，再编辑愿望。") && !labels(controller.view).contains("选择图标"))
        precondition(hiddenPreview.accessibilityValue() as? String == "愿望进度已隐藏" && hiddenPreview.toolTip?.contains("31.25") == false, "首页摘要及辅助功能共同隐藏金额")
        work.hideAmounts = false; controller.onCheerPageChange?()
        print("PASS: 原型首页横向愿望、双列卡片布局、四个入口跳转及隐私")
        controller.selectCheerPage(1); try capture(controller, name: "cheer-report")
        controller.selectCheerPage(2)
        work.hideAmounts = true
        controller.onCheerPageChange?()
        precondition(labels(controller.view).contains("•••• / ••••"))
        precondition(!labels(controller.view).contains(where: { $0.contains("31.25") || $0.contains("30.00") }))
        button("编辑", in: controller.view).performClick(nil)
        precondition(labels(controller.view).contains("请先显示金额，再添加或编辑愿望。"))
        work.hideAmounts = false; controller.onCheerPageChange?()
        button("删除", in: controller.view).performClick(nil)
        precondition(preferences.wishes.count == 1, "删除需确认")
        button("取消", in: controller.view).performClick(nil)
        precondition(preferences.wishes.count == 1)
        button("删除", in: controller.view).performClick(nil)
        button("确认删除", in: controller.view).performClick(nil)
        let deleted = try store.load(); precondition(deleted.wishes.isEmpty)
        controller.selectCheerPage(0)
        precondition(button("我的小盼头", in: controller.view).accessibilityValue() as? String == "添加第一个愿望", "无愿望时保留原型的添加入口")
        print("PASS: 原生愿望新增、非法输入、文件回读、编辑达成、隐私及删除确认")

        controller.selectCheerPage(3)
        let wood = button("敲木鱼", in: controller.view) as! WoodfishButton
        controller.view.layoutSubtreeIfNeeded(); pump(0.05)
        let scene = wood.layer!.sublayers!.first { $0.name == "woodfish.scene" }!
        let mallet = scene.sublayers!.first { $0.name == "woodfish.mallet" }!
        let body = scene.sublayers!.first { $0.name == "woodfish.body" }!
        try captureStrike(wood, name: "woodfish-0-idle")
        wood.performClick(nil)
        precondition(merit == 0, "落槌前不能提前记功德")
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            pump(0.07)
            let raised = mallet.presentation()!.transform
            try captureStrike(wood, name: "woodfish-1-swing")
            pump(0.11)
            precondition(!CATransform3DEqualToTransform(mallet.presentation()!.transform, raised), "木槌必须移动而非整图缩放")
            precondition(body.animationKeys()?.isEmpty == false, "命中后鱼身独立轻震")
            try captureStrike(wood, name: "woodfish-2-impact")
            pump(0.10); try captureStrike(wood, name: "woodfish-3-rebound")
        } else { pump(0.03) }
        precondition(merit == 1, "一次接触只计数一次")
        pump(0.75)
        let feedback = scene.sublayers!.first { $0.name == "woodfish.feedback" }!
        let finalAngle = (mallet.presentation()!.value(forKeyPath: "transform.rotation.z") as! NSNumber).doubleValue
        let restAngle = (mallet.value(forKeyPath: "transform.rotation.z") as! NSNumber).doubleValue
        print("动画收尾：木槌角度=\(finalAngle)，静止角度=\(restAngle)，浮字透明度=\(feedback.presentation()!.opacity)")
        precondition(abs(finalAngle - restAngle) < 0.001 && feedback.presentation()!.opacity < 0.001, "木槌回到静止姿态且浮字消失")
        try captureStrike(wood, name: "woodfish-4-rest")
        wood.performClick(nil)
        for _ in 0..<10 { wood.sendAction(wood.action, to: wood.target) }
        pump(0.18); precondition(merit == 2, "落槌前连续输入合并，不排队追加计数")
        wood.performClick(nil); controller.selectCheerPage(0)
        pump(0.2); precondition(merit == 2, "切页取消未接触敲击")
        precondition(scene.sublayers!.allSatisfy { $0.animationKeys()?.isEmpty != false }, "切页清除回弹与浮字")
        controller.selectCheerPage(3)
        try captureStrikeDemo(button("敲木鱼", in: controller.view))
        try capture(controller, name: "cheer-woodfish")
        button("上班自动敲", in: controller.view).performClick(nil)
        controller.onCheerPageChange?()
        let beforeAutomatic = merit
        pump(1.8); precondition(merit == beforeAutomatic + 1, "工作中自动敲击完整落槌并记一次功德")
        controller.selectCheerPage(0)
        let stopped = merit; pump(1.7); precondition(merit == stopped, "切页后自动停止")
        controller.selectCheerPage(3)
        button("敲木鱼", in: controller.view).performClick(nil)
        controller.renderCheer(preferences, report: nil, hidden: false, phase: .resting, away: false, merit: merit, error: nil)
        let resting = merit; pump(1.7); precondition(merit == resting, "午休暂停")
        button("敲木鱼", in: controller.view).performClick(nil)
        controller.renderCheer(preferences, report: nil, hidden: false, phase: .working, away: true, merit: merit, error: nil)
        pump(1.7); precondition(merit == resting, "离开期间暂停")
        controller.renderCheer(preferences, report: nil, hidden: false, phase: .working, away: false, merit: merit, error: nil)
        button("敲木鱼", in: controller.view).performClick(nil)
        controller.stopCheer(); panel.close()
        let closed = merit; pump(1.7); precondition(merit == closed, "关闭后不残留自动敲击")
        controller.onCheerPageChange = nil
        print("PASS: 原生手动木鱼、自动模式、切页/午休/离开/关闭暂停")
        try verifyCoordinator()
    }
}
