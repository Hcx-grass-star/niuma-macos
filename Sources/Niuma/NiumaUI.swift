import AppKit

/// 应用统一的浅灰绿与暖纸色设计令牌，动态适配浅色与深色外观。
@MainActor
enum NiumaTheme {
    /// 设置与独立表单窗口的画布底色。
    static let canvas = dynamic(light: 0xF7F8F4, dark: 0x18241F)
    /// 卡片与输入框的纸面底色。
    static let paper = dynamic(light: 0xFFFFFF, dark: 0x23322A)
    /// 导航轨道、快捷卡片与次级容器底色。
    static let soft = dynamic(light: 0xF2F6EF, dark: 0x293B30)
    /// 强调型预览卡片的浅绿染色底。
    static let tint = dynamic(light: 0xE9F1E4, dark: 0x304737)
    /// 主要标题与正文墨色。
    static let ink = dynamic(light: 0x263C32, dark: 0xE1E9DF)
    /// 辅助说明与次级标签字色。
    static let muted = dynamic(light: 0x708078, dark: 0xACB9AE)
    /// 卡片描边、输入框边框与分隔线颜色。
    static let line = dynamic(light: 0xE3E9E1, dark: 0x3B4C3E)
    /// 品牌主绿，用于激活态、主按钮、开关与进度。
    static let green = dynamic(light: 0x3E6951, dark: 0x9DBB94)
    /// 主绿实心按钮上的高对比文字与图标色。
    static let onGreen = dynamic(light: 0xFFFFFF, dark: 0x19271E)
    /// 错误提示与危险操作文字色。
    static let danger = dynamic(light: 0xAD483B, dark: 0xFFACA0)
    /// 危险操作按钮的柔和底色。
    static let dangerSoft = dynamic(light: 0xFCF2F0, dark: 0x3A2524)
    /// 危险操作按钮的描边色。
    static let dangerLine = dynamic(light: 0xEED3CE, dark: 0x5C3735)

    /// 按当前视图树生效的深浅外观实时解析 sRGB 颜色，不缓存旧主题。
    private static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255,
                alpha: 1
            )
        }
    }
}

/// 表单滚动容器使用的自上而下文档视图。
@MainActor
final class NiumaFlippedView: NSView {
    /// 保持长表单从顶部起始排布。
    override var isFlipped: Bool { true }
}

/// 独立配置窗口的统一画布背景，随深浅外观即时重绘。
@MainActor
final class NiumaCanvasView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NiumaTheme.canvas.setFill()
        dirtyRect.fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// 固定在配置窗口底部的操作栏，带有顶部分隔细线。
@MainActor
final class NiumaFooterBar: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NiumaTheme.paper.setFill()
        bounds.fill()
        NiumaTheme.line.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// 统一的圆角卡片容器，用于分组设置区块、实时预览与主面板卡片。
@MainActor
final class NiumaCard: NSView {
    /// 区分普通白底卡片、柔和次级块、绿色预览块及首页收入主卡。
    enum Style {
        case paper
        case soft
        case tint
        case panelAccent
    }

    private let style: Style
    private let cornerRadius: CGFloat

    /// 包裹单个自定义内容视图的卡片容器。
    init(style: Style = .paper, cornerRadius: CGFloat = 12, inset: CGFloat = 16, content: NSView) {
        self.style = style
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            content.topAnchor.constraint(equalTo: topAnchor, constant: inset),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset)
        ])
    }

    /// 将一组纵向行排布在卡片内部，支持动态隐藏子项且左右边缘对齐。
    convenience init(style: Style = .paper, cornerRadius: CGFloat = 12, inset: CGFloat = 16, spacing: CGFloat = 12, views: [NSView]) {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.detachesHiddenViews = true
        for view in views {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        self.init(style: style, cornerRadius: cornerRadius, inset: inset, content: stack)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
        switch style {
        case .paper:
            NiumaTheme.paper.setFill()
            path.fill()
            NiumaTheme.line.setStroke()
            path.lineWidth = 1
            path.stroke()
        case .soft:
            NiumaTheme.soft.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).fill()
        case .tint:
            NiumaTheme.tint.setFill()
            path.fill()
            NiumaTheme.green.withAlphaComponent(0.22).setStroke()
            path.lineWidth = 1
            path.stroke()
        case .panelAccent:
            NSColor.systemGreen.withAlphaComponent(0.065).setFill()
            path.fill()
            NSColor.separatorColor.withAlphaComponent(0.35).setStroke()
            path.lineWidth = 0.5
            path.stroke()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// 1pt 语义细分隔线，替代系统默认灰暗的 NSBox 分隔条。
@MainActor
final class NiumaDivider: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }

    override func draw(_ dirtyRect: NSRect) {
        NiumaTheme.line.setFill()
        bounds.fill()
    }
}

/// 轻量胶囊徽标，用于展示版本号、运行环境或实时状态。
@MainActor
final class NiumaBadge: NSView {
    var text: String {
        didSet {
            if oldValue != text {
                invalidateIntrinsicContentSize()
                needsDisplay = true
            }
        }
    }
    private let accented: Bool

    init(_ text: String, accented: Bool = true) {
        self.text = text
        self.accented = accented
        super.init(frame: .zero)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        let size = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium)])
        return NSSize(width: ceil(size.width) + 18, height: 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        (accented ? NiumaTheme.soft : NiumaTheme.paper).setFill()
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 11, yRadius: 11)
        path.fill()
        NiumaTheme.line.setStroke()
        path.lineWidth = 1
        path.stroke()
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: accented ? NiumaTheme.green : NiumaTheme.muted,
            .paragraphStyle: paragraph
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(
            in: NSRect(x: 0, y: (bounds.height - size.height) / 2, width: bounds.width, height: size.height),
            withAttributes: attrs
        )
    }
}

/// 统一按钮组件，覆盖主操作、次级操作、浅绿轻按钮、危险操作与纯文字链接。
@MainActor
class NiumaButton: NSButton {
    enum Style {
        case primary
        case secondary
        case tinted
        case destructive
        case ghost
    }

    enum Size {
        case regular
        case compact
    }

    private let style: Style
    private let buttonSize: Size
    override var isFlipped: Bool { true }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    init(
        _ title: String,
        symbol: String? = nil,
        style: Style = .secondary,
        size: Size = .regular,
        target: AnyObject? = nil,
        action: Selector? = nil
    ) {
        self.style = style
        self.buttonSize = size
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        focusRingType = .none
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size == .regular ? 11.5 : 11, weight: .medium))
            imagePosition = .imageLeading
            imageHugsTitle = true
        }
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private var labelFont: NSFont {
        switch style {
        case .primary:
            return .systemFont(ofSize: buttonSize == .regular ? 12.5 : 12, weight: .semibold)
        case .ghost:
            return .systemFont(ofSize: buttonSize == .regular ? 12 : 11, weight: .medium)
        default:
            return .systemFont(ofSize: buttonSize == .regular ? 12.5 : 12, weight: .medium)
        }
    }

    override var intrinsicContentSize: NSSize {
        let height: CGFloat = style == .ghost ? (buttonSize == .regular ? 24 : 18) : (buttonSize == .regular ? 32 : 30)
        let horizontalPad: CGFloat = style == .ghost ? 2 : (buttonSize == .regular ? 14 : 11)
        let textWidth = title.isEmpty ? 0 : ceil((title as NSString).size(withAttributes: [.font: labelFont]).width)
        let iconWidth = image.map { ceil($0.size.width) + (title.isEmpty ? 0 : 5) } ?? 0
        return NSSize(width: max(height, textWidth + iconWidth + horizontalPad * 2), height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let disabledAlpha: CGFloat = isEnabled ? 1 : 0.48
        let pressed = isHighlighted && isEnabled
        let radius: CGFloat = buttonSize == .regular ? 9 : 8
        let foreground: NSColor

        switch style {
        case .primary:
            let base = NiumaTheme.green
            let fill = pressed ? (base.blended(withFraction: 0.16, of: .black) ?? base) : base
            fill.withAlphaComponent(disabledAlpha).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
            foreground = NiumaTheme.onGreen
        case .secondary:
            let base = pressed ? NiumaTheme.soft : NiumaTheme.paper
            base.withAlphaComponent(disabledAlpha).setFill()
            let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            path.fill()
            NiumaTheme.line.withAlphaComponent(disabledAlpha).setStroke()
            path.lineWidth = 1
            path.stroke()
            foreground = NiumaTheme.ink
        case .tinted:
            let base = NiumaTheme.soft.blended(withFraction: pressed ? 0.22 : 0.09, of: NiumaTheme.green) ?? NiumaTheme.soft
            base.withAlphaComponent(disabledAlpha).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
            foreground = NiumaTheme.green
        case .destructive:
            let base = pressed
                ? (NiumaTheme.dangerSoft.blended(withFraction: 0.15, of: NiumaTheme.danger) ?? NiumaTheme.dangerSoft)
                : NiumaTheme.dangerSoft
            base.withAlphaComponent(disabledAlpha).setFill()
            let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            path.fill()
            NiumaTheme.dangerLine.withAlphaComponent(disabledAlpha).setStroke()
            path.lineWidth = 1
            path.stroke()
            foreground = NiumaTheme.danger
        case .ghost:
            if pressed {
                NiumaTheme.soft.setFill()
                NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
            }
            foreground = NiumaTheme.green
        }

        let font = labelFont
        let textColor = foreground.withAlphaComponent(disabledAlpha)
        let textSize = title.isEmpty ? .zero : (title as NSString).size(withAttributes: [.font: font])
        let iconSize = image?.size ?? .zero
        let gap: CGFloat = (image != nil && !title.isEmpty) ? 5 : 0
        let totalWidth = iconSize.width + gap + textSize.width
        var x = max(4, (bounds.width - totalWidth) / 2)

        if let image {
            let iconRect = NSRect(x: x, y: (bounds.height - iconSize.height) / 2, width: iconSize.width, height: iconSize.height)
            let tinted = NSImage(size: iconSize, flipped: false) { rect in
                image.draw(in: rect)
                textColor.set()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += iconSize.width + gap
        }

        if !title.isEmpty {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            let textRect = NSRect(
                x: x,
                y: (bounds.height - textSize.height) / 2,
                width: max(0, bounds.maxX - x - 4),
                height: textSize.height
            )
            (title as NSString).draw(
                in: textRect,
                withAttributes: [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraph]
            )
        }

        if window?.firstResponder === self {
            NiumaTheme.green.setStroke()
            let focus = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: max(4, radius - 1), yRadius: max(4, radius - 1))
            focus.lineWidth = 1.5
            focus.stroke()
        }
    }
}

/// 统一双态拨动开关：无标题时作为紧凑胶囊开关，带标题时渲染为左文案右轨道的整行开关。
@MainActor
final class NiumaSwitch: NSButton {
    /// 可选次级说明，与开关标题一同纳入整行点击范围。
    var subtitle: String? {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    override var isFlipped: Bool { true }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    init(title: String = "", subtitle: String? = nil, checked: Bool = false, target: AnyObject? = nil, action: Selector? = nil) {
        self.subtitle = subtitle
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        focusRingType = .none
        setButtonType(.pushOnPushOff)
        imagePosition = .noImage
        state = checked ? .on : .off
        setAccessibilityRole(.checkBox)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        if title.isEmpty {
            return NSSize(width: 42, height: 28)
        }
        let titleFont = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        let titleWidth = ceil((title as NSString).size(withAttributes: [.font: titleFont]).width)
        return NSSize(width: titleWidth + 54, height: subtitle == nil ? 28 : 44)
    }

    override func draw(_ dirtyRect: NSRect) {
        let disabledAlpha: CGFloat = isEnabled ? 1 : 0.45
        let trackWidth: CGFloat = 36
        let trackHeight: CGFloat = 20
        let trackX = title.isEmpty ? (bounds.midX - trackWidth / 2) : (bounds.maxX - trackWidth - 2)
        let trackY = title.isEmpty || subtitle == nil ? (bounds.midY - trackHeight / 2) : 4
        let track = NSRect(x: trackX, y: trackY, width: trackWidth, height: trackHeight)

        if !title.isEmpty {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            let textWidth = max(0, track.minX - 12)
            let titleFont = NSFont.systemFont(ofSize: 12.5, weight: .regular)
            let titleColor = NiumaTheme.ink.withAlphaComponent(disabledAlpha)
            let titleHeight = (title as NSString).size(withAttributes: [.font: titleFont]).height
            let titleY = subtitle == nil ? (bounds.height - titleHeight) / 2 : 4
            (title as NSString).draw(
                in: NSRect(x: 0, y: titleY, width: textWidth, height: titleHeight),
                withAttributes: [.font: titleFont, .foregroundColor: titleColor, .paragraphStyle: paragraph]
            )
            if let subtitle, !subtitle.isEmpty {
                let subFont = NSFont.systemFont(ofSize: 11)
                let subHeight = (subtitle as NSString).size(withAttributes: [.font: subFont]).height
                (subtitle as NSString).draw(
                    in: NSRect(x: 0, y: titleY + titleHeight + 3, width: textWidth, height: subHeight),
                    withAttributes: [
                        .font: subFont,
                        .foregroundColor: NiumaTheme.muted.withAlphaComponent(disabledAlpha),
                        .paragraphStyle: paragraph
                    ]
                )
            }
        }

        let activeColor = NiumaTheme.green
        let inactiveColor = NiumaTheme.muted.withAlphaComponent(0.38)
        let trackFill = (state == .on ? activeColor : inactiveColor).withAlphaComponent(
            state == .on ? disabledAlpha : (0.38 * disabledAlpha)
        )
        trackFill.setFill()
        NSBezierPath(roundedRect: track, xRadius: 10, yRadius: 10).fill()

        let thumbX = state == .on ? (track.maxX - 18) : (track.minX + 2)
        let thumb = NSRect(x: thumbX, y: track.minY + 2, width: 16, height: 16)
        NiumaTheme.paper.withAlphaComponent(isEnabled ? 1 : 0.8).setFill()
        NSBezierPath(ovalIn: thumb).fill()

        if window?.firstResponder === self {
            NiumaTheme.green.setStroke()
            let ring = NSBezierPath(roundedRect: track.insetBy(dx: -2, dy: -2), xRadius: 12, yRadius: 12)
            ring.lineWidth = 1.5
            ring.stroke()
        }
    }
}

/// 可多选的圆角标签芯片，用于每周上班日等紧凑多选组。
@MainActor
final class NiumaChipButton: NSButton {
    override var isFlipped: Bool { true }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    init(_ title: String, checked: Bool = false, target: AnyObject? = nil, action: Selector? = nil) {
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        focusRingType = .none
        setButtonType(.pushOnPushOff)
        imagePosition = .noImage
        state = checked ? .on : .off
        setAccessibilityRole(.checkBox)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        let width = ceil((title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .semibold)]).width)
        return NSSize(width: max(38, width + 18), height: 32)
    }

    override func draw(_ dirtyRect: NSRect) {
        let selected = state == .on
        let rect = bounds.insetBy(dx: 0.6, dy: 0.6)
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        let fill = selected ? NiumaTheme.tint : (isHighlighted ? NiumaTheme.soft : NiumaTheme.paper)
        fill.setFill()
        path.fill()

        (selected ? NiumaTheme.green : NiumaTheme.line).setStroke()
        path.lineWidth = selected ? 1.25 : 1
        path.stroke()

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: selected ? .semibold : .regular),
            .foregroundColor: selected ? NiumaTheme.green : NiumaTheme.muted,
            .paragraphStyle: paragraph
        ]
        let size = (title as NSString).size(withAttributes: attrs)
        (title as NSString).draw(
            in: NSRect(x: 0, y: (bounds.height - size.height) / 2, width: bounds.width, height: size.height),
            withAttributes: attrs
        )

        if window?.firstResponder === self {
            NiumaTheme.green.setStroke()
            let focus = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 7, yRadius: 7)
            focus.lineWidth = 1.5
            focus.stroke()
        }
    }
}

/// 统一内边距与光标颜色的普通文本单元格。
private final class NiumaTextFieldCell: NSTextFieldCell {
    private func insetRect(_ bounds: NSRect) -> NSRect {
        let fontHeight = (font ?? .systemFont(ofSize: 13)).ascender - (font ?? .systemFont(ofSize: 13)).descender
        let y = max(4, floor((bounds.height - ceil(fontHeight) - 2) / 2))
        return NSRect(x: bounds.minX + 10, y: bounds.minY + y, width: max(0, bounds.width - 20), height: max(0, bounds.height - y * 2))
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect { insetRect(rect) }
    override func drawingRect(forBounds rect: NSRect) -> NSRect { insetRect(rect) }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: insetRect(rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: insetRect(rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }

    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let editor = super.setUpFieldEditorAttributes(textObj)
        if let view = editor as? NSTextView {
            view.drawsBackground = false
            view.insertionPointColor = NiumaTheme.green
        }
        return editor
    }
}

/// 统一内边距与光标颜色的安全文本单元格，用于隐私模式下的工资输入。
private final class NiumaSecureTextFieldCell: NSSecureTextFieldCell {
    private func insetRect(_ bounds: NSRect) -> NSRect {
        let fontHeight = (font ?? .systemFont(ofSize: 13)).ascender - (font ?? .systemFont(ofSize: 13)).descender
        let y = max(4, floor((bounds.height - ceil(fontHeight) - 2) / 2))
        return NSRect(x: bounds.minX + 10, y: bounds.minY + y, width: max(0, bounds.width - 20), height: max(0, bounds.height - y * 2))
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect { insetRect(rect) }
    override func drawingRect(forBounds rect: NSRect) -> NSRect { insetRect(rect) }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: insetRect(rect), in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: insetRect(rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }

    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let editor = super.setUpFieldEditorAttributes(textObj)
        if let view = editor as? NSTextView {
            view.drawsBackground = false
            view.insertionPointColor = NiumaTheme.green
        }
        return editor
    }
}

/// 圆角纸面输入框，聚焦时使用主题绿描边替代系统亮蓝外框。
@MainActor
final class NiumaTextField: NSTextField {
    override class var cellClass: AnyClass? {
        get { NiumaTextFieldCell.self }
        set {}
    }

    override var placeholderString: String? {
        didSet { updatePlaceholderStyle() }
    }

    init(string: String = "", placeholder: String? = nil, monospaced: Bool = false) {
        super.init(frame: .zero)
        isEditable = true
        isSelectable = true
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = true
        cell?.wraps = false
        cell?.isScrollable = true
        font = monospaced ? .monospacedDigitSystemFont(ofSize: 13, weight: .regular) : .systemFont(ofSize: 13)
        textColor = NiumaTheme.ink
        stringValue = string
        if let placeholder {
            placeholderString = placeholder
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        NSSize(width: super.intrinsicContentSize.width, height: 32)
    }

    private func updatePlaceholderStyle() {
        guard let placeholderString else {
            placeholderAttributedString = nil
            return
        }
        placeholderAttributedString = NSAttributedString(
            string: placeholderString,
            attributes: [
                .font: font ?? .systemFont(ofSize: 13),
                .foregroundColor: NiumaTheme.muted.withAlphaComponent(0.72)
            ]
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        let active = isEnabled && (window?.firstResponder === self || (currentEditor() != nil && window?.firstResponder === currentEditor()))
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        (isEnabled ? NiumaTheme.paper : NiumaTheme.soft).setFill()
        path.fill()
        (active ? NiumaTheme.green : NiumaTheme.line).setStroke()
        path.lineWidth = active ? 1.5 : 1
        path.stroke()
        super.draw(dirtyRect)
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func textDidBeginEditing(_ notification: Notification) {
        super.textDidBeginEditing(notification)
        needsDisplay = true
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// 隐私模式下的安全密码输入框，与普通输入框共享一致的圆角与描边视觉。
@MainActor
final class NiumaSecureTextField: NSSecureTextField {
    override class var cellClass: AnyClass? {
        get { NiumaSecureTextFieldCell.self }
        set {}
    }

    override var placeholderString: String? {
        didSet { updatePlaceholderStyle() }
    }

    init(string: String = "", placeholder: String? = nil) {
        super.init(frame: .zero)
        isEditable = true
        isSelectable = true
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = true
        cell?.wraps = false
        cell?.isScrollable = true
        font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        textColor = NiumaTheme.ink
        stringValue = string
        if let placeholder {
            placeholderString = placeholder
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        NSSize(width: super.intrinsicContentSize.width, height: 32)
    }

    private func updatePlaceholderStyle() {
        guard let placeholderString else {
            placeholderAttributedString = nil
            return
        }
        placeholderAttributedString = NSAttributedString(
            string: placeholderString,
            attributes: [
                .font: font ?? .systemFont(ofSize: 13),
                .foregroundColor: NiumaTheme.muted.withAlphaComponent(0.72)
            ]
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        let active = isEnabled && (window?.firstResponder === self || (currentEditor() != nil && window?.firstResponder === currentEditor()))
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        (isEnabled ? NiumaTheme.paper : NiumaTheme.soft).setFill()
        path.fill()
        (active ? NiumaTheme.green : NiumaTheme.line).setStroke()
        path.lineWidth = active ? 1.5 : 1
        path.stroke()
        super.draw(dirtyRect)
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func textDidBeginEditing(_ notification: Notification) {
        super.textDidBeginEditing(notification)
        needsDisplay = true
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// 统一下拉选择器，保留原生菜单弹出与辅助功能，替换系统亮蓝胶囊箭头。
@MainActor
final class NiumaPopUpButton: NSPopUpButton {
    private let minWidth: CGFloat
    private let controlHeight: CGFloat
    private let monospaced: Bool
    override var isFlipped: Bool { true }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    private var labelFont: NSFont {
        monospaced
            ? .monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
            : .systemFont(ofSize: 12.5, weight: .medium)
    }

    init(items: [String] = [], minWidth: CGFloat = 88, height: CGFloat = 32, monospaced: Bool = false) {
        self.minWidth = minWidth
        self.controlHeight = height
        self.monospaced = monospaced
        super.init(frame: .zero, pullsDown: false)
        isBordered = false
        focusRingType = .none
        if !items.isEmpty {
            addItems(withTitles: items)
        }
        setContentHuggingPriority(.defaultHigh, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func addItems(withTitles itemTitles: [String]) {
        super.addItems(withTitles: itemTitles)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override func addItem(withTitle title: String) {
        super.addItem(withTitle: title)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override func removeAllItems() {
        super.removeAllItems()
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override func selectItem(at index: Int) {
        super.selectItem(at: index)
        needsDisplay = true
    }

    override var intrinsicContentSize: NSSize {
        let font = labelFont
        let widest = itemTitles.map { ceil(($0 as NSString).size(withAttributes: [.font: font]).width) }.max() ?? 48
        return NSSize(width: max(minWidth, widest + 36), height: controlHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let disabledAlpha: CGFloat = isEnabled ? 1 : 0.48
        let focused = window?.firstResponder === self
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        let fill = (!isEnabled || isHighlighted) ? NiumaTheme.soft : NiumaTheme.paper
        fill.withAlphaComponent(disabledAlpha).setFill()
        path.fill()
        (focused ? NiumaTheme.green : NiumaTheme.line).withAlphaComponent(disabledAlpha).setStroke()
        path.lineWidth = focused ? 1.5 : 1
        path.stroke()

        let text = titleOfSelectedItem ?? ""
        let font = labelFont
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NiumaTheme.ink.withAlphaComponent(disabledAlpha),
            .paragraphStyle: paragraph
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(
            in: NSRect(x: 11, y: (bounds.height - size.height) / 2, width: max(0, bounds.width - 34), height: size.height),
            withAttributes: attrs
        )

        let chevronX = bounds.maxX - 15
        let midY = bounds.midY
        let chevron = NSBezierPath()
        chevron.move(to: NSPoint(x: chevronX - 3.5, y: midY - 2))
        chevron.line(to: NSPoint(x: chevronX, y: midY - 5.2))
        chevron.line(to: NSPoint(x: chevronX + 3.5, y: midY - 2))
        chevron.move(to: NSPoint(x: chevronX - 3.5, y: midY + 2))
        chevron.line(to: NSPoint(x: chevronX, y: midY + 5.2))
        chevron.line(to: NSPoint(x: chevronX + 3.5, y: midY + 2))
        chevron.lineWidth = 1.35
        chevron.lineCapStyle = .round
        chevron.lineJoinStyle = .round
        NiumaTheme.green.withAlphaComponent(disabledAlpha).setStroke()
        chevron.stroke()
    }
}

/// 圆角颜色取色块，保留原生 NSColorPanel 联动，替换旧式凹陷灰框。
@MainActor
final class NiumaColorWell: NSColorWell {
    override var intrinsicContentSize: NSSize { NSSize(width: 42, height: 28) }

    override func draw(_ dirtyRect: NSRect) {
        let outer = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: 8, yRadius: 8)
        (isEnabled ? NiumaTheme.paper : NiumaTheme.soft).setFill()
        outer.fill()
        (isActive ? NiumaTheme.green : NiumaTheme.line).setStroke()
        outer.lineWidth = isActive ? 1.5 : 1
        outer.stroke()

        let swatchRect = bounds.insetBy(dx: 4, dy: 4)
        let swatch = NSBezierPath(roundedRect: swatchRect, xRadius: 5, yRadius: 5)
        color.withAlphaComponent(isEnabled ? 1 : 0.35).setFill()
        swatch.fill()
        NSColor.black.withAlphaComponent(0.10).setStroke()
        swatch.lineWidth = 0.5
        swatch.stroke()
    }
}

/// 组件库常用排版与表单行构建工厂。
@MainActor
enum NiumaUI {
    /// 页面顶部主标题。
    static func pageTitle(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: 20, weight: .semibold)
        field.textColor = NiumaTheme.ink
        return field
    }

    /// 卡片区块标题，支持右侧附带徽标或轻量操作按钮。
    static func sectionHeader(_ title: String, symbol: String? = nil, trailing: NSView? = nil) -> NSView {
        var items: [NSView] = []
        if let symbol, let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold)) {
            let icon = NSImageView(image: img)
            icon.contentTintColor = NiumaTheme.green
            icon.setContentHuggingPriority(.required, for: .horizontal)
            items.append(icon)
        }
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 13.5, weight: .semibold)
        heading.textColor = NiumaTheme.ink
        items.append(heading)
        items.append(NSView())
        if let trailing {
            items.append(trailing)
        }
        let row = NSStackView(views: items)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        return row
    }

    /// 表单字段名称标签。
    static func fieldLabel(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: 12.5, weight: .regular)
        field.textColor = NiumaTheme.ink
        field.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        return field
    }

    /// 自动换行的次级辅助说明。
    static func caption(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: 11)
        field.textColor = NiumaTheme.muted
        return field
    }

    /// 左标签、右控件的标准双端对齐表单行。
    static func splitRow(label: NSView, controls: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let row = NSStackView(views: [label, NSView()] + controls)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = spacing
        return row
    }

    /// 靠左排列的一组控件，末尾附带弹性留白以适配全宽卡片容器。
    static func leadingRow(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let row = NSStackView(views: views + [NSView()])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = spacing
        return row
    }

    /// 创建统一样式的滚动表单视图。
    static func scrollView() -> (scroll: NSScrollView, stack: NSStackView) {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let document = NiumaFlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)

        NSLayoutConstraint.activate([
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: document.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -20)
        ])
        return (scroll, stack)
    }
}
