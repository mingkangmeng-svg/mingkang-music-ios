import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }
    static let page = UIColor(hex: 0xF7F7FA)
    static let card = UIColor(hex: 0xFFFFFF)
    static let ink = UIColor(hex: 0x1C1C1E)
    static let inkStrong = UIColor(hex: 0x000000)
    static let sub = UIColor(hex: 0x8E8E93)
    static let faint = UIColor(hex: 0xC7C7CC)
    static let lyricIdle = UIColor(hex: 0xAEAEB2)
    static let hair = UIColor(hex: 0xEBEBF0)
    static let line = UIColor(hex: 0xE5E5EA)
    static let soft = UIColor(hex: 0xF2F2F7)
    static let accent = UIColor(hex: 0xFC3C44)
    static let accentSoft = UIColor(hex: 0xFF7A6B)
    static let accentDeep = UIColor(hex: 0xE22D3A)
    static let pill = UIColor(hex: 0xFFE9EA)
    static let green = UIColor(hex: 0x34C759)
    static let indigo = UIColor(hex: 0x5E5CE6)
    static let amber = UIColor(hex: 0xFF9F0A)
    static let darkBase = UIColor(hex: 0x15151A)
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

/// 页面底层的柔光背景：两团随标签/页面变化的渐变光晕，切换时平滑过渡。
final class AmbientBackgroundView: UIView {
    private let blobA = CAGradientLayer()
    private let blobB = CAGradientLayer()
    private let topTint = CAGradientLayer()
    private var currentTint: UIColor = .accent

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .page
        isUserInteractionEnabled = false
        for l in [blobA, blobB] {
            l.type = .radial
            l.startPoint = CGPoint(x: 0.5, y: 0.5)
            l.endPoint = CGPoint(x: 1.0, y: 1.0)
            l.locations = [0, 0.55, 1]
            layer.addSublayer(l)
        }
        topTint.startPoint = CGPoint(x: 0.5, y: 0)
        topTint.endPoint = CGPoint(x: 0.5, y: 1)
        topTint.locations = [0, 0.35, 1]
        layer.addSublayer(topTint)
        applyTint(.accent, animated: false)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return }
        let d = max(w, h) * 0.85
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blobA.frame = CGRect(x: -d * 0.42, y: -d * 0.30, width: d, height: d)
        blobB.frame = CGRect(x: w - d * 0.62, y: h * 0.22, width: d * 0.9, height: d * 0.9)
        topTint.frame = CGRect(x: 0, y: 0, width: w, height: min(h * 0.42, 360))
        CATransaction.commit()
    }

    func setTint(_ tint: UIColor, animated: Bool = true) {
        if animated && tint == currentTint { return }
        currentTint = tint
        applyTint(tint, animated: animated)
    }

    private func applyTint(_ tint: UIColor, animated: Bool) {
        let a = [tint.withAlphaComponent(0.16).cgColor, tint.withAlphaComponent(0.05).cgColor, UIColor.clear.cgColor]
        let b = [tint.withAlphaComponent(0.11).cgColor, tint.withAlphaComponent(0.035).cgColor, UIColor.clear.cgColor]
        let t = [tint.withAlphaComponent(0.10).cgColor, tint.withAlphaComponent(0.03).cgColor, UIColor.clear.cgColor]
        update(blobA, a, animated: animated)
        update(blobB, b, animated: animated)
        update(topTint, t, animated: animated)
    }

    private func update(_ layer: CAGradientLayer, _ colors: [CGColor], animated: Bool) {
        if animated, let old = layer.colors {
            let anim = CABasicAnimation(keyPath: "colors")
            anim.fromValue = old
            anim.toValue = colors
            anim.duration = 0.55
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.colors = colors
            layer.add(anim, forKey: "tint")
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.colors = colors
            CATransaction.commit()
        }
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

/// 通用玻璃底板：iOS 26+ 用系统 Liquid Glass，低版本退回毛玻璃 + 半透明底 + 描边。
final class GlassBackground: UIVisualEffectView {
    init(interactive: Bool = false, tint: UIColor? = nil, dark: Bool = false) {
        super.init(effect: nil)
        if LiquidGlass.available, let eff = LiquidGlass.effect(interactive: interactive, tint: tint) {
            effect = eff
        } else {
            effect = UIBlurEffect(style: dark ? .systemThinMaterialDark : .systemThinMaterialLight)
            contentView.backgroundColor = dark ? UIColor(hex: 0x000000, alpha: 0.28) : UIColor(hex: 0xFFFFFF, alpha: 0.58)
            layer.borderWidth = 0.8
            layer.borderColor = (dark ? UIColor(hex: 0xFFFFFF, alpha: 0.14) : UIColor(hex: 0xFFFFFF, alpha: 0.8)).cgColor
        }
        clipsToBounds = true
        layer.cornerCurve = .continuous
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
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

final class ClosureButton: UIButton {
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

/// iOS 26 起的 Liquid Glass 兼容层。
/// 运行时按类名取 `UIGlassEffect`：部署目标还是 iOS 14，老版本 Xcode SDK 也能正常编译，
/// 真机 iOS 26+ 自动用上系统玻璃材质，低版本走下面的毛玻璃降级。
enum LiquidGlass {
    static let available: Bool = {
        if #available(iOS 26.0, *) {
            return NSClassFromString("UIGlassEffect") != nil
        }
        return false
    }()

    /// 生成一块玻璃效果。`interactive` 打开后会有按压高光、跟随手指的液态反馈。
    static func effect(interactive: Bool = false, tint: UIColor? = nil) -> UIVisualEffect? {
        guard #available(iOS 26.0, *),
              let cls = NSClassFromString("UIGlassEffect") as? NSObject.Type else { return nil }
        let obj = cls.init()
        if interactive { set(obj, selector: "setInteractive:", key: "interactive", value: true) }
        if let tint = tint { set(obj, selector: "setTintColor:", key: "tintColor", value: tint) }
        return obj as? UIVisualEffect
    }

    /// 先确认 setter 存在再用 KVC 赋值，避免系统版本差异导致崩溃。
    private static func set(_ obj: NSObject, selector: String, key: String, value: Any) {
        guard obj.responds(to: NSSelectorFromString(selector)) else { return }
        obj.setValue(value, forKey: key)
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
        let useGlass = LiquidGlass.available
        let l = UILabel()
        l.text = msg
        l.font = .systemFont(ofSize: 13, weight: .medium)
        l.textColor = useGlass ? .ink : .white
        l.numberOfLines = 0
        l.textAlignment = .center
        let maxW = window.bounds.width * 0.8
        let size = l.sizeThatFits(CGSize(width: maxW - 36, height: 200))
        let w = min(maxW, size.width + 36)
        let h = size.height + 20
        // 浮在「悬浮 Dock + 迷你播放器」上方，避免被挡住
        let bottomGap = max(0, window.safeAreaInsets.bottom - 8) + 6 + 62 + 10 + 62 + 14
        let glass = GlassBackground(interactive: false, dark: true)
        glass.tag = tag
        glass.frame = CGRect(x: (window.bounds.width - w) / 2,
                             y: max(60, window.bounds.height - bottomGap - h),
                             width: w, height: h)
        glass.layer.cornerRadius = h / 2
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
    static let playerState = Notification.Name("mk.playerState")         // play/pause/track
}
