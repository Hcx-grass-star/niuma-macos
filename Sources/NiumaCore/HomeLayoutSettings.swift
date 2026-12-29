import Foundation

/// 首页只保存稳定的组件标识，改标题或调整图案不影响已保存的布局。
public enum HomeComponent: String, CaseIterable, Codable, Sendable {
    case income, countdown, quote, wish, report, woodfish

    /// 布局编辑器与辅助功能共同使用的名称。
    public var title: String {
        switch self {
        case .income: "收入卡片"
        case .countdown: "倒计时"
        case .quote: "每日鼓励"
        case .wish: "我的小盼头"
        case .report: "摸鱼战报"
        case .woodfish: "敲敲木鱼"
        }
    }
}

/// 即使没有设置工资也能自定义首页，布局与业务数据独立保存。
public struct HomeLayoutSettings: Codable, Equatable, Sendable {
    /// 隐藏的组件也保留位置，重新打开时恢复原顺序。
    public var order = HomeComponent.allCases
    /// 仅控制首页展示，不关闭提醒、倒计时或其他页面。
    public var hidden: Set<HomeComponent> = []
    /// 仅包含布局，不保存工资、愿望或事件标题。
    private static let key = "home.layout.v1"

    /// 初次打开和恢复默认均使用原版顺序。
    public init() {}

    /// 丢弃损坏或重复的排序，版本新增的组件追加到列表尾部。
    public static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: key), var layout = try? JSONDecoder().decode(Self.self, from: data),
              Set(layout.order).count == layout.order.count else { return Self() }
        layout.order += HomeComponent.allCases.filter { !layout.order.contains($0) }
        return layout
    }

    /// 只在用户点击完成后一次写入整个布局。
    public func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }
}

extension CountdownEvent {
    /// 图集由核心资源包统一分发，缺图时文字倒计时仍能使用。
    public static var iconSheetURL: URL? { Bundle.module.url(forResource: "CountdownIcons", withExtension: "png") }
}
