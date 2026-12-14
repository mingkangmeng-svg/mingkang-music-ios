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
    static let pill = UIColor(hex: 0xFFE9EA)
    static let green = UIColor(hex: 0x34C759)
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
        let l = UILabel()
        l.tag = tag
        l.text = msg
        l.font = .systemFont(ofSize: 12.5, weight: .regular)
        l.textColor = .white
        l.numberOfLines = 0
        l.textAlignment = .center
        l.backgroundColor = UIColor(hex: 0x1C1C1E, alpha: 0.92)
        l.layer.cornerRadius = 10
        l.layer.masksToBounds = true
        let maxW = window.bounds.width * 0.8
        let size = l.sizeThatFits(CGSize(width: maxW - 32, height: 200))
        let w = min(maxW, size.width + 32)
        let h = size.height + 18
        // 浮在「悬浮 Dock + 迷你播放器」上方，避免被挡住
        // 安全区 + Dock 底距 4 + Dock 高 62 + 间距 10 + 播放器 62 + 留白 14
        let bottomGap = max(0, window.safeAreaInsets.bottom) + 4 + 62 + 10 + 62 + 14
        l.frame = CGRect(x: (window.bounds.width - w) / 2,
                         y: max(60, window.bounds.height - bottomGap - h),
                         width: w, height: h)
        l.alpha = 0
        window.addSubview(l)
        UIView.animate(withDuration: 0.2) { l.alpha = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            UIView.animate(withDuration: 0.2, animations: { l.alpha = 0 }, completion: { _ in l.removeFromSuperview() })
        }
    }
}

extension Notification.Name {
    static let libraryChanged = Notification.Name("mk.libraryChanged")   // downloads / favorites / recent / login
    static let playerState = Notification.Name("mk.playerState")         // play/pause/track
}
