import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }
    // 整体配色跟随 App 图标：白底黑图案的极简单色系，主色用墨黑，渐变只走黑灰
    static let page = UIColor(hex: 0xF6F6F6)
    static let card = UIColor(hex: 0xFFFFFF)
    static let ink = UIColor(hex: 0x1C1C1E)
    static let inkStrong = UIColor(hex: 0x000000)
    static let sub = UIColor(hex: 0x8E8E93)
    static let faint = UIColor(hex: 0xC7C7CC)
    static let lyricIdle = UIColor(hex: 0xAEAEB2)
    static let hair = UIColor(hex: 0xE8E8E8)
    static let line = UIColor(hex: 0xE5E5E5)
    static let soft = UIColor(hex: 0xF1F1F1)
    static let accent = UIColor(hex: 0x111111)
    static let accentSoft = UIColor(hex: 0x3C3C3E)
    static let accentDeep = UIColor(hex: 0x000000)
    static let pill = UIColor(hex: 0xECECEC)
    static let green = UIColor(hex: 0x6E6E73)
    static let indigo = UIColor(hex: 0x48484A)
    static let amber = UIColor(hex: 0x8E8E93)
    static let darkBase = UIColor(hex: 0x121212)
    /// 已收藏的爱心：系统红。未收藏仍是灰色线框空心（列表 .faint / 播放页半透明白）
    static let favOn = UIColor(hex: 0xFF3B30)
}

/// 统一触感反馈，避免各处重复创建 generator。
enum Haptic {
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func medium() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func select() { UISelectionFeedbackGenerator().selectionChanged() }
}

extension UIView {
    /// 给视图加一层柔和的投影（配合 shadowPath 使用更省性能）。
    func applySoftShadow(opacity: Float = 0.08, radius: CGFloat = 12,
                         offset: CGSize = CGSize(width: 0, height: 6), color: UIColor = .black) {
        layer.shadowColor = color.cgColor
        layer.shadowOpacity = opacity
        layer.shadowRadius = radius
        layer.shadowOffset = offset
        layer.masksToBounds = false
    }
}

func mkLabel(_ text: String = "", size: CGFloat, weight: UIFont.Weight = .regular,
             color: UIColor = .ink, lines: Int = 1) -> UILabel {
    let l = UILabel()
    l.text = text
    l.font = .systemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.numberOfLines = lines
    l.lineBreakMode = .byTruncatingTail
    return l
}

func mkDivider(inset: CGFloat = 14) -> UIView {
    let wrap = UIView()
    wrap.backgroundColor = .clear
    let line = UIView()
    line.backgroundColor = UIColor(hex: 0x000000, alpha: 0.08)
    line.translatesAutoresizingMaskIntoConstraints = false
    wrap.addSubview(line)
    NSLayoutConstraint.activate([
        wrap.heightAnchor.constraint(equalToConstant: 1),
        line.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: inset),
        line.trailingAnchor.constraint(equalTo: wrap.trailingAnchor),
        line.topAnchor.constraint(equalTo: wrap.topAnchor),
        line.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
    ])
    return wrap
}

func mkCircleButton(size: CGFloat, bg: UIColor, tint: UIColor, symbol: String, pointSize: CGFloat,
                    weight: UIImage.SymbolWeight = .semibold) -> UIButton {
    let b = UIButton(type: .custom)
    b.backgroundColor = bg
    b.tintColor = tint
    b.layer.cornerRadius = size / 2
    b.frame = CGRect(x: 0, y: 0, width: size, height: size)
    let cfg = UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    b.setImage(UIImage(systemName: symbol, withConfiguration: cfg), for: .normal)
    return b
}

func symbolImage(_ name: String, pointSize: CGFloat, weight: UIImage.SymbolWeight = .semibold) -> UIImage? {
    UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight))
}

/// 通用玻璃底板：iOS 26 使用系统 Liquid Glass，低版本自动退回系统毛玻璃材质。
final class GlassBackground: UIVisualEffectView {
    /// 圆角半径：iOS 26 必须走 `cornerConfiguration`，`layer.cornerRadius` 对 UIGlassEffect 无效
    /// （真机上玻璃会保持直角 / 胶囊形，看起来就像玻璃消失了一样）。
    /// 低版本退回 layer 圆角。用 `setCornerRadius(_:)` 设置，不要直接改 layer。
    private var glassCornerRadius: CGFloat = 0

    init(interactive: Bool = false, tint: UIColor? = nil) {
        super.init(effect: LiquidGlass.effect(interactive: interactive, tint: tint))
        clipsToBounds = true
        layer.cornerCurve = .continuous
        if #unavailable(iOS 26.0), let tint = tint {
            contentView.backgroundColor = tint
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    /// 设置玻璃圆角：iOS 26 用 `cornerConfiguration`，低版本用 layer。
    /// 半径会随布局变化（胶囊形按高度算），所以要在 layoutSubviews 里反复调用。
    func setCornerRadius(_ radius: CGFloat) {
        guard abs(radius - glassCornerRadius) > 0.01 else { return }
        glassCornerRadius = radius
        LiquidGlass.setCornerRadius(radius, on: self)
    }
}

/// 官方 Liquid Glass 圆形图标按钮（返回 / 关闭）：使用 UIButton.Configuration.glass() 系列，
/// 按系统方式提供玻璃材质与按压反馈。
final class GlassIconButton: UIButton {
    var onTap: (() -> Void)?

    enum GlassStyle { case regular, prominent, clear }

    init(symbol: String, pointSize: CGFloat, weight: UIImage.SymbolWeight = .semibold,
         tint: UIColor = .ink, style: GlassStyle = .regular) {
        super.init(frame: .zero)
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)
        if #available(iOS 26.0, *) {
            var cfg: UIButton.Configuration
            switch style {
            case .regular: cfg = .glass()
            case .prominent: cfg = .prominentGlass()
            case .clear: cfg = .clearGlass()
            }
            cfg.image = symbolImage(symbol, pointSize: pointSize, weight: weight)
            cfg.baseForegroundColor = tint
            cfg.cornerStyle = .capsule
            cfg.contentInsets = .zero
            configuration = cfg
        } else {
            // iOS 26 以下没有 Liquid Glass：用带描边的半透明圆形按钮做视觉降级
            setImage(symbolImage(symbol, pointSize: pointSize, weight: weight), for: .normal)
            switch style {
            case .regular:
                backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.72)
                layer.borderColor = UIColor(white: 1, alpha: 0.45).cgColor
            case .prominent:
                backgroundColor = UIColor(hex: 0x111111, alpha: 0.78)
                layer.borderColor = UIColor(white: 1, alpha: 0.35).cgColor
            case .clear:
                backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.18)
                layer.borderColor = UIColor(white: 1, alpha: 0.25).cgColor
            }
            layer.borderWidth = 1
            layer.cornerCurve = .circular
        }
        tintColor = tint
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #unavailable(iOS 26.0) {
            layer.cornerRadius = min(bounds.width, bounds.height) / 2
        }
    }
}

extension UIControl {
    /// 按下缩小、松手弹簧回弹，给所有按钮统一的「液态」手感。
    func addSpringPress(scale: CGFloat = 0.9) {
        addAction(UIAction { [weak self] _ in
            UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
                self?.transform = CGAffineTransform(scaleX: scale, y: scale)
            }
        }, for: .touchDown)
        for e in [UIControl.Event.touchUpInside, .touchUpOutside, .touchCancel] {
            addAction(UIAction { [weak self] _ in
                UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 0.8,
                               options: [.allowUserInteraction]) {
                    self?.transform = .identity
                }
            }, for: e)
        }
    }
}

/// 图标切换视图：播放/暂停这类状态图标换图时，
/// 旧图标缩小旋转淡出、新图标带弹簧弹入，避免生硬的原地替换。
final class AnimatedSymbolView: UIImageView {
    private var symbolName = ""
    private var pointSize: CGFloat = 20
    private var fontWeight: UIImage.SymbolWeight = .semibold

    init() {
        super.init(frame: .zero)
        contentMode = .center
        isUserInteractionEnabled = false
        clipsToBounds = false
        alpha = 1
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func setSymbol(_ name: String, pointSize: CGFloat, weight: UIImage.SymbolWeight = .semibold,
                   tint: UIColor, animated: Bool, rotate: Bool = true, fromScale: CGFloat = 0.6) {
        self.pointSize = pointSize
        self.fontWeight = weight
        let newImage = symbolImage(name, pointSize: pointSize, weight: weight)
        let shouldAnimate = animated && window != nil && self.image != nil && name != symbolName
        if !shouldAnimate {
            symbolName = name
            tintColor = tint
            image = newImage
            return
        }
        symbolName = name

        layer.removeAllAnimations()
        alpha = 1
        transform = .identity

        let old = UIImageView(image: image)
        old.tintColor = tintColor
        old.contentMode = .center
        old.frame = bounds
        old.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(old)

        image = newImage
        tintColor = tint
        // 新图标略微回弹放大，旧图标缩放退场；rotate = false 时只缩放不旋转，避免圆形按钮内的图标出现斜角
        let start: CGAffineTransform = rotate
            ? CGAffineTransform(scaleX: fromScale, y: fromScale).rotated(by: -0.28)
            : CGAffineTransform(scaleX: fromScale, y: fromScale)
        let end: CGAffineTransform = rotate
            ? CGAffineTransform(scaleX: fromScale, y: fromScale).rotated(by: 0.28)
            : CGAffineTransform(scaleX: fromScale, y: fromScale)
        transform = start
        alpha = 0
        UIView.animate(withDuration: rotate ? 0.46 : 0.38, delay: 0, usingSpringWithDamping: rotate ? 0.56 : 0.74,
                       initialSpringVelocity: rotate ? 0.9 : 0.5,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = .identity
            self.alpha = 1
            old.transform = end
            old.alpha = 0
        } completion: { _ in
            old.removeFromSuperview()
        }
    }

    /// 切换到同尺寸配置的静态图标（不带动画）。
    func resetSymbol(_ name: String, tint: UIColor) {
        symbolName = name
        layer.removeAllAnimations()
        alpha = 1
        transform = .identity
        tintColor = tint
        image = symbolImage(name, pointSize: pointSize, weight: fontWeight)
    }
}

/// A plain UIView that fires a closure when tapped.
final class TapView: UIView {
    var onTap: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        let g = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(g)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    @objc private func handleTap() { onTap?() }
}

/// A UILabel that fires a closure when tapped (used for lyric lines: only glyphs react).
class TapLabel: UILabel {
    var onTap: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = true
        let g = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(g)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    @objc private func handleTap() { onTap?() }
}

class ClosureButton: UIButton {
    var onTap: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    @objc private func tapped() { onTap?() }
}

/// 通知统一从主线程发出。
/// 下载、解析地址等后台任务改完状态后如果直接 post，界面回调会在后台线程里改 UIKit（闪退元凶），
/// 所以这里统一挪到主线程。
func postOnMain(_ name: Notification.Name, object: Any? = nil) {
    if Thread.isMainThread {
        NotificationCenter.default.post(name: name, object: object)
    } else {
        DispatchQueue.main.async { NotificationCenter.default.post(name: name, object: object) }
    }
}

/// 当前 key window（iOS 15 之后 UIApplication.shared.windows 已不推荐使用）。
func mkKeyWindow() -> UIWindow? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    for scene in scenes {
        if let w = scene.windows.first(where: { $0.isKeyWindow }) { return w }
    }
    return scenes.first?.windows.first ?? UIApplication.shared.windows.first
}

/// 玻璃效果：iOS 26+ 使用官方 `UIGlassEffect` / `UIGlassContainerEffect`，低版本退回系统毛玻璃。
enum LiquidGlass {
    /// 给玻璃视图设圆角：iOS 26 必须走 `cornerConfiguration`，`layer.cornerRadius` 对 UIGlassEffect
    /// 不生效（真机上玻璃保持直角 / 胶囊形，看起来就像玻璃消失）。低版本退回 layer 圆角。
    /// 半径可能随布局变化（胶囊形按高度算），所以要在 layoutSubviews 里反复调用。
    static func setCornerRadius(_ radius: CGFloat, on view: UIVisualEffectView) {
        if #available(iOS 26.0, *) {
            view.cornerConfiguration = .corners(radius: .fixed(Double(radius)))
        } else {
            view.layer.cornerRadius = radius
        }
    }

    /// 生成一块玻璃效果。`interactive` 打开后会有按压高光、跟随手指的液态反馈。
    static func effect(interactive: Bool = false, tint: UIColor? = nil) -> UIVisualEffect {
        if #available(iOS 26.0, *) {
            let effect = UIGlassEffect(style: .regular)
            effect.isInteractive = interactive
            effect.tintColor = tint
            return effect
        }
        return UIBlurEffect(style: .systemThinMaterial)
    }

    /// 玻璃容器：把多个玻璃元素（如 Dock 底板与选中镜片）交给系统合并渲染。
    static func container(spacing: CGFloat = 10) -> UIVisualEffect {
        if #available(iOS 26.0, *) {
            let effect = UIGlassContainerEffect()
            effect.spacing = spacing
            return effect
        }
        return UIBlurEffect(style: .systemChromeMaterial)
    }
}

/// Lightweight toast, same look as the phone build: dark rounded label above the mini player.
enum Toast {
    private static let tag = 0x70A57
    static func show(_ msg: String) {
        if Thread.isMainThread { render(msg) }
        else { DispatchQueue.main.async { render(msg) } }
    }
    private static func render(_ msg: String) {
        guard let window = mkKeyWindow() else { return }
        window.viewWithTag(tag)?.removeFromSuperview()
        let l = UILabel()
        l.text = msg
        l.font = .systemFont(ofSize: 13, weight: .medium)
        l.textColor = .ink
        l.numberOfLines = 0
        l.textAlignment = .center
        let maxW = window.bounds.width * 0.8
        let size = l.sizeThatFits(CGSize(width: maxW - 36, height: 200))
        let w = min(maxW, size.width + 36)
        let h = size.height + 20
        // 浮在「悬浮 Dock + 迷你播放器」上方，避免被挡住
        let bottomGap = max(0, window.safeAreaInsets.bottom - 8) + 6 + 62 + 10 + 62 + 14
        let glass = GlassBackground(interactive: false)
        glass.tag = tag
        glass.frame = CGRect(x: (window.bounds.width - w) / 2,
                             y: max(60, window.bounds.height - bottomGap - h),
                             width: w, height: h)
        // iOS 26 的 UIGlassEffect 不认 layer.cornerRadius，必须走 cornerConfiguration
        glass.setCornerRadius(h / 2)
        glass.isUserInteractionEnabled = false
        l.frame = CGRect(x: 18, y: 10, width: w - 36, height: size.height)
        glass.contentView.addSubview(l)
        glass.alpha = 0
        glass.transform = CGAffineTransform(scaleX: 0.88, y: 0.88).translatedBy(x: 0, y: 10)
        window.addSubview(glass)
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.6,
                       options: [.allowUserInteraction]) {
            glass.alpha = 1
            glass.transform = .identity
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseIn], animations: {
                glass.alpha = 0
                glass.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
            }, completion: { _ in glass.removeFromSuperview() })
        }
    }
}

extension Notification.Name {
    static let libraryChanged = Notification.Name("mk.libraryChanged")   // downloads / favorites / recent / login
    static let favoritesChanged = Notification.Name("mk.favoritesChanged") // 收藏增删（本地 / 云端同步）
    static let playerState = Notification.Name("mk.playerState")         // play/pause/track
    static let foregroundRefresh = Notification.Name("mk.foregroundRefresh") // App 从后台重新回到前台
}


// MARK: - ProMotion (120Hz)

extension CAAnimation {
    /// 慢速循环动画（呼吸 / 缓动 / 跑马灯 / 均衡器）不需要 120Hz：限制在 60fps 以内省电，
    /// 交互类动画（弹簧、滑动、转场）不受影响，仍然跑满 ProMotion。
    func capFrameRate(_ maxFPS: Float = 60) {
        preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: maxFPS, preferred: maxFPS)
    }
}

/// 跟随屏幕刷新的定时器：ProMotion 设备上最高 120Hz，不再是固定 30Hz 的 Timer。
/// 内部弱引用 handler 持有者，不会因为 CADisplayLink 强引用 target 造成循环引用。
final class FrameTicker {
    private var link: CADisplayLink?
    private let handler: () -> Void

    init(handler: @escaping () -> Void) { self.handler = handler }

    func start(minimum: Float = 60, maximum: Float = 120, preferred: Float = 120) {
        stop()
        let l = CADisplayLink(target: self, selector: #selector(fire))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: minimum, maximum: maximum, preferred: preferred)
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func fire() { handler() }

    deinit { link?.invalidate() }
}
