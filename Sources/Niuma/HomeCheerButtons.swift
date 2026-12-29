import AppKit
import NiumaCore

/// 图集顺序仅用于取图，配置保存稳定标识，不依赖网格位置或中文文案。
@MainActor
enum WishIcons {
    /// 按行排列出行、生活、数码、娱乐、旅行和心愿六组图标。
    static let choices: [(id: String, label: String)] = [
        ("car", "跑车"), ("motorcycle", "摩托车"), ("bike", "自行车"), ("plane", "飞机"),
        ("house", "房子"), ("sofa", "沙发"), ("coffee", "咖啡"), ("cake", "蛋糕"),
        ("phone", "手机"), ("laptop", "电脑"), ("headphones", "耳机"), ("camera", "相机"),
        ("gamepad", "游戏手柄"), ("console", "掌机"), ("guitar", "吉他"), ("tickets", "电影票"),
        ("suitcase", "行李箱"), ("island", "海岛"), ("tent", "帐篷"), ("mountain", "雪山"),
        ("piggy", "存钱罐"), ("gift", "礼物"), ("ring", "钻戒"), ("cow", "小牛")
    ]
    /// 原图留白不对称，按实际中心距截取 240 像素方块，避免相邻图案串边。
    static let images: [String: NSImage] = {
        guard let url = CheerWish.iconSheetURL, let sheet = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [:] }
        var result: [String: NSImage] = [:]
        for (index, choice) in choices.enumerated() {
            let rect = CGRect(x: 25 + index % 4 * 245, y: 38 + index / 4 * 248, width: 240, height: 240)
            if let tile = sheet.cropping(to: rect) { result[choice.id] = NSImage(cgImage: tile, size: NSSize(width: 48, height: 48)) }
        }
        return result
    }()

    /// 未知值和没有图标字段的旧愿望回退到小牛，只有明确关闭才收起占位。
    static func resolved(_ id: String?) -> String {
        guard let id, id == "none" || choices.contains(where: { $0.id == id }) else { return "cow" }
        return id
    }
}

/// 首页、编辑器和网格共用可键盘操作的图标按钮，选中态不只依靠颜色。
@MainActor
final class WishIconButton: NSButton {
    /// 固定高度使图标的原始像素尺寸不影响面板布局。
    override var intrinsicContentSize: NSSize { NSSize(width: 56, height: 56) }
    /// 让按钮的点击边界和绘制边界一致。
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
    /// 徽记相对右上角定位。
    override var isFlipped: Bool { true }

    /// 选项显示图稿及勾选标记，入口沿用浅绿底；无图标入口保留加号。
    override func draw(_ dirtyRect: NSRect) {
        let selected = state == .on
        let tile = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 13, yRadius: 13)
        let base = PrototypeColors.paper.blended(withFraction: 0.12, of: .systemOrange) ?? PrototypeColors.paper
        let mint = PrototypeColors.soft.blended(withFraction: 0.10, of: PrototypeColors.green) ?? PrototypeColors.soft
        (selected || isHighlighted ? mint : (identifier == nil ? PrototypeColors.soft : base)).setFill(); tile.fill()
        let side = min(bounds.width, bounds.height) - 8
        let box = NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        if let image {
            image.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            homeText("＋", in: NSRect(x: 0, y: bounds.midY - 10, width: bounds.width, height: 20), size: 16, color: PrototypeColors.green, alignment: .center)
        }
        if selected {
            PrototypeColors.green.setStroke(); tile.lineWidth = 1.5; tile.stroke()
            let badge = NSRect(x: bounds.maxX - 16, y: 0, width: 16, height: 16)
            PrototypeColors.green.setFill(); NSBezierPath(ovalIn: badge).fill()
            homeText("✓", in: badge.offsetBy(dx: 0, dy: 1), size: 11, color: PrototypeColors.paper, bold: true, alignment: .center)
        }
        homeFocus(self)
    }
}

/// 首页愿望摘要按原型横向排布，整行仍是可通过键盘和辅助功能操作的原生按钮。
@MainActor
final class HomeWishButton: NSButton {
    /// 已保存愿望的名称；空状态使用添加入口文案。
    private var wishName = "给努力一个小目标"
    /// 当前投影金额或隐私占位，由同一个隐私开关同步。
    private var detail = "添加第一个愿望"
    /// 只绘制0至1的进度，隐私模式下归零。
    private var progress: Double = 0
    /// 图标是独立点击区域，摘要其余位置仍进入愿望管理。
    private let icon = WishIconButton(frame: NSRect(x: 8, y: 12, width: 56, height: 56))
    /// 上下留白包住三行摘要，避免移除图标后内容显得贴边拥挤。
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 80) }
    /// 自绘内容以完整边界对齐，不使用系统按钮为边框装饰预留的偏移。
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
    /// 使用从上到下的坐标排布文字和进度，避免系统按钮单行排版影响布局。
    override var isFlipped: Bool { true }

    /// 仅在摘要重建时安装图标入口，无图标时让文字占满原来的区域。
    func showIcon(_ wish: CheerWish, target: AnyObject, action: Selector) {
        guard let image = WishIcons.images[WishIcons.resolved(wish.iconID)] else { return }
        icon.image = image; icon.title = "更换图标"; icon.toolTip = icon.title
        icon.target = target; icon.action = action; addSubview(icon)
    }

    /// 更新摘要及辅助功能值，金额隐藏时不在提示或可访问文本里保留原值。
    func update(name: String?, detail: String, progress: Double) {
        wishName = name ?? "给努力一个小目标"
        self.detail = detail; self.progress = min(1, max(0, progress))
        setAccessibilityLabel(wishName); setAccessibilityValue(detail)
        toolTip = wishName + " · " + detail; needsDisplay = true
    }

    /// 右侧三行统一避让可选图标，名称与金额为末端箭头留出空间。
    override func draw(_ dirtyRect: NSRect) {
        let start = icon.superview == nil ? 12 : icon.frame.maxX + 10
        let width = max(0, bounds.width - start - 32)
        homeText(wishName, in: NSRect(x: start, y: 12, width: width, height: 18), size: 12, color: PrototypeColors.ink, bold: true)
        homeText(detail, in: NSRect(x: start, y: 36, width: width, height: 15), size: 10, color: PrototypeColors.muted)
        let track = NSRect(x: start, y: 62, width: max(0, bounds.width - start - 12), height: 5)
        PrototypeColors.line.setFill(); NSBezierPath(roundedRect: track, xRadius: 2.5, yRadius: 2.5).fill()
        if progress > 0 {
            PrototypeColors.green.setFill()
            NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: track.width * progress, height: 5), xRadius: 2.5, yRadius: 2.5).fill()
        }
        homeText("›", in: NSRect(x: bounds.width - 24, y: 31, width: 12, height: 20), size: 16, color: PrototypeColors.ink, alignment: .center)
        homeFocus(self)
    }
}

/// 原型的纯文字管理入口，不受系统圆角按钮边框和渐变影响。
@MainActor
final class HomeManageButton: NSButton {
    /// 与11号正文同高，宽度只覆盖文字，保持标题左右对齐。
    override var intrinsicContentSize: NSSize { NSSize(width: 64, height: 17) }
    /// 从顶部排布文字，与同一行的标题对齐。
    override var isFlipped: Bool { true }
    /// 按原型绘制绿色文字，焦点环仍明确表示键盘操作位置。
    override func draw(_ dirtyRect: NSRect) {
        homeText(title, in: bounds, size: 11, color: PrototypeColors.green, alignment: .right)
        homeFocus(self)
    }
}

/// 原型的双列功能卡片，图标、标题和说明分层排列，整张卡片均可点击。
@MainActor
final class HomeShortcutButton: NSButton {
    /// 两个固定入口共用同样的卡片尺寸和内边距。
    enum Destination { case report, woodfish }
    /// 当前入口决定图标与说明，不持有业务数据或额外计时器。
    private let destination: Destination
    /// 木鱼使用已选定的本地图稿，避免恢复Emoji木头图标。
    private let woodfish: NSImage?
    /// 13点内边距及三层内容对应原型98点高的卡片。
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 98) }
    /// 卡片从上到下绘制图标、标题与辅助说明。
    override var isFlipped: Bool { true }

    /// 建立真正的原生按钮入口，系统仅负责点击、键盘和辅助功能。
    init(destination: Destination, target: AnyObject, action: Selector) {
        self.destination = destination
        woodfish = destination == .woodfish ? NSImage(contentsOf: ArtworkAsset.woodfish.url) : nil
        super.init(frame: .zero)
        title = destination == .report ? "摸鱼战报" : "敲敲木鱼"
        self.target = target; self.action = action
        setAccessibilityIdentifier(destination == .report ? "homeReportCard" : "homeWoodfishCard")
        setAccessibilityHelp(destination == .report ? "回来后，收一份小惊喜" : "敲走一点班味")
    }
    /// 卡片只通过代码创建，保证目的页与图案一致。
    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// 实体浅绿底不受玻璃染色影响；按压时轻微加深提供反馈。
    override func draw(_ dirtyRect: NSRect) {
        let background = cell?.isHighlighted == true ? PrototypeColors.soft.blended(withFraction: 0.06, of: PrototypeColors.green)! : PrototypeColors.soft
        background.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
        if destination == .report {
            homeText("☕", in: NSRect(x: 13, y: 13, width: 28, height: 29), size: 21, color: PrototypeColors.ink)
        } else {
            woodfish?.draw(in: NSRect(x: 11, y: 9, width: 32, height: 32), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        homeText(title, in: NSRect(x: 13, y: 49, width: bounds.width - 26, height: 18), size: 12, color: PrototypeColors.ink, bold: true)
        homeText(destination == .report ? "回来后，收一份小惊喜" : "敲走一点班味", in: NSRect(x: 13, y: 72, width: bounds.width - 26, height: 16), size: 10, color: PrototypeColors.muted)
        homeFocus(self)
    }
}

/// 首页自绘文字采用原型字号与语义色；长名称截断但辅助功能保留全文。
@MainActor
private func homeText(_ value: String, in rect: NSRect, size: CGFloat, color: NSColor, bold: Bool = false, alignment: NSTextAlignment = .left) {
    let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byTruncatingTail; paragraph.alignment = alignment
    (value as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular), .foregroundColor: color, .paragraphStyle: paragraph])
}

/// 只在键盘聚焦时绘制焦点环，保持卡片可用而不引入常驻边框。
@MainActor
private func homeFocus(_ button: NSButton) {
    if button.window?.firstResponder === button {
        NSColor.keyboardFocusIndicatorColor.setStroke()
        NSBezierPath(roundedRect: button.bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8).stroke()
    }
}
