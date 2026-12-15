import UIKit
import CoreImage
import AVKit

// MARK: - small custom views

/// 封面 / 歌词分页指示器：两个等大的小圆点，当前页白色、另一页灰；点击可来回切换。
final class DotsView: UIView {
    var onSelect: ((Int) -> Void)?
    var page = 0 {
        didSet {
            guard oldValue != page else { return }
            updateDots(animated: true)
        }
    }
    private let d0 = UIView()
    private let d1 = UIView()
    private let dotSize: CGFloat = 6
    private let gap: CGFloat = 14

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        for d in [d0, d1] {
            d.backgroundColor = inactiveColor
            d.layer.cornerRadius = dotSize / 2
            d.layer.cornerCurve = .continuous
            d.isUserInteractionEnabled = false
            addSubview(d)
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // 扩大点击热区，方便手指命中
        bounds.insetBy(dx: -22, dy: -18).contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let mid = bounds.width / 2
        let y = (bounds.height - dotSize) / 2
        d0.frame = CGRect(x: mid - gap / 2 - dotSize / 2, y: y, width: dotSize, height: dotSize)
        d1.frame = CGRect(x: mid + gap / 2 - dotSize / 2, y: y, width: dotSize, height: dotSize)
        d0.layer.cornerRadius = dotSize / 2
        d1.layer.cornerRadius = dotSize / 2
        applyColors()
    }

    private let inactiveColor = UIColor(white: 0.62, alpha: 1)

    private func applyColors() {
        // 两个点始终保持同样大小，只用颜色区分当前页：当前页白色，另一页偏灰
        d0.backgroundColor = page == 0 ? .white : inactiveColor
        d1.backgroundColor = page == 1 ? .white : inactiveColor
        d0.transform = .identity
        d1.transform = .identity
    }

    private func updateDots(animated: Bool) {
        guard bounds.width > 0 else { setNeedsLayout(); return }
        guard animated else { applyColors(); return }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.applyColors()
        }
        Haptic.light()
    }

    @objc private func tapped() {
        onSelect?(page == 0 ? 1 : 0)
    }
}

/// 进度条：支持点按跳转与按住拖动，拖动时轨道变粗并出现圆形滑块。
final class SeekControl: UIView {
    var onSeek: ((Double) -> Void)?
    var onScrubBegan: (() -> Void)?
    var onScrub: ((Double) -> Void)?
    private let track = UIView()
    private let fill = UIView()
    private let fillGradient = CAGradientLayer()
    private let thumb = UIView()
    private var progress: Double = 0
    private var dragging = false
    private var expanded = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        track.backgroundColor = UIColor.white.withAlphaComponent(0.22)
        track.isUserInteractionEnabled = false
        addSubview(track)
        fill.backgroundColor = .white
        fill.isUserInteractionEnabled = false
        fill.layer.masksToBounds = true
        fillGradient.colors = [UIColor.white.cgColor, UIColor(hex: 0xD9D9D9).cgColor]
        fillGradient.startPoint = CGPoint(x: 0, y: 0.5)
        fillGradient.endPoint = CGPoint(x: 1, y: 0.5)
        fill.layer.addSublayer(fillGradient)
        addSubview(fill)
        thumb.backgroundColor = .white
        thumb.layer.shadowColor = UIColor.black.cgColor
        thumb.layer.shadowOpacity = 0.28
        thumb.layer.shadowRadius = 5
        thumb.layer.shadowOffset = CGSize(width: 0, height: 2)
        thumb.alpha = 0
        thumb.transform = CGAffineTransform(scaleX: 0.4, y: 0.4)
        thumb.isUserInteractionEnabled = false
        addSubview(thumb)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutFrames()
    }

    private func layoutFrames(disableActions: Bool = true) {
        // 进度条每秒刷新 30 次：关掉子层隐式动画（否则渐变层 frame 会被 0.25s 拖尾），避免进度条发飘；
        // 拖动展开 / 收起时需要保留动画，否则轨道粗细和滑块大小会瞬间跳变
        if disableActions { CATransaction.begin() }
        if disableActions { CATransaction.setDisableActions(true) }
        defer { if disableActions { CATransaction.commit() } }
        let w = bounds.width, h = bounds.height
        let th: CGFloat = expanded ? 9 : 4
        let y = (h - th) / 2
        track.frame = CGRect(x: 0, y: y, width: w, height: th)
        track.layer.cornerRadius = th / 2
        let fw = w * CGFloat(max(0, min(1, progress)))
        fill.frame = CGRect(x: 0, y: y, width: fw, height: th)
        fill.layer.cornerRadius = th / 2
        fillGradient.frame = fill.bounds
        let ts: CGFloat = expanded ? 18 : 12
        thumb.bounds = CGRect(x: 0, y: 0, width: ts, height: ts)
        thumb.center = CGPoint(x: fw, y: h / 2)
        thumb.layer.cornerRadius = ts / 2
        thumb.layer.shadowPath = UIBezierPath(ovalIn: thumb.bounds).cgPath
    }

    private func update(_ p: Double) {
        // 变化不到半个像素就不重排，省掉大量无效布局（宽度尚未布局时直接记录，避免首帧进度被丢弃）
        if bounds.width > 1, abs(p - progress) * Double(bounds.width) < 0.5, p != 0, p != 1 { return }
        progress = p
        layoutFrames()
    }

    func setProgress(_ p: Double) {
        if dragging { return }
        update(p)
    }

    private func setExpanded(_ on: Bool) {
        guard expanded != on else { return }
        expanded = on
        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.5,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.thumb.alpha = on ? 1 : 0
            self.thumb.transform = on ? .identity : CGAffineTransform(scaleX: 0.4, y: 0.4)
            self.layoutFrames(disableActions: false)
        }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let x = g.location(in: self).x
        let p = Double(max(0, min(bounds.width, x)) / max(bounds.width, 1))
        update(p)
        onSeek?(p)
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let x = g.location(in: self).x
        let p = Double(max(0, min(bounds.width, x)) / max(bounds.width, 1))
        switch g.state {
        case .began:
            dragging = true
            onScrubBegan?()
            update(p)
            onScrub?(p)
            setExpanded(true)
        case .changed:
            update(p)
            onScrub?(p)
        case .ended, .cancelled:
            update(p)
            setExpanded(false)
            dragging = false
            onSeek?(p)
        default:
            break
        }
    }
}

final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradient: CAGradientLayer { layer as! CAGradientLayer }
}

final class LyricLabel: TapLabel {
    var insets = UIEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
    /// 文字四周额外放宽一点可点范围，避免短句点不中
    private let tapSlopX: CGFloat = 6
    private let tapSlopY: CGFloat = 3

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + insets.left + insets.right, height: s.height + insets.top + insets.bottom)
    }

    /// 只计算文字真正占用的矩形（标签本身是整行宽，左右空白不算文字）。
    private var textHitRect: CGRect {
        let maxW = max(1, bounds.width - insets.left - insets.right)
        let fit = super.sizeThatFits(CGSize(width: maxW, height: .greatestFiniteMagnitude))
        let w = min(maxW, ceil(fit.width))
        let h = min(max(0, bounds.height - insets.top - insets.bottom), ceil(fit.height))
        return CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    }

    /// 点中文字才响应跳进度；点到左右/上下的空白返回 nil，让点击落到滚动视图上（切回封面）。
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01 else { return nil }
        let hit = textHitRect.insetBy(dx: -tapSlopX, dy: -tapSlopY)
        return hit.contains(point) ? self : nil
    }
}

/// 歌名 / 歌手过长时不再用省略号截断，而是停顿后来回滚动显示完整内容。
final class MarqueeLabel: UIView {
    private let label = UILabel()
    private let fade = CAGradientLayer()
    private var observer: NSObjectProtocol?

    var text: String? {
        didSet { if oldValue != text { rebuildText() } }
    }
    var font: UIFont {
        get { label.font }
        set { label.font = newValue; rebuildText() }
    }
    var textColor: UIColor {
        get { label.textColor }
        set { label.textColor = newValue; rebuildText() }
    }
    /// 字距微调：标题略微收紧、歌手略放宽，排版更紧凑精致
    var tracking: CGFloat = 0 {
        didSet { if oldValue != tracking { rebuildText() } }
    }

    private func rebuildText() {
        guard let t = text, !t.isEmpty else {
            label.attributedText = nil
            setNeedsLayout()
            return
        }
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byClipping
        para.alignment = .left
        var attrs: [NSAttributedString.Key: Any] = [.kern: tracking, .paragraphStyle: para]
        if let f = label.font { attrs[.font] = f }
        if let c = label.textColor { attrs[.foregroundColor] = c }
        label.attributedText = NSAttributedString(string: t, attributes: attrs)
        setNeedsLayout()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        label.lineBreakMode = .byClipping
        label.textAlignment = .left
        addSubview(label)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        // App 从后台回来时系统会清掉动画，重新排一次
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.setNeedsLayout()
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    deinit { if let o = observer { NotificationCenter.default.removeObserver(o) } }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return }
        let textW = ceil(label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: h)).width)
        label.layer.removeAllAnimations()
        label.frame = CGRect(x: 0, y: 0, width: max(textW, w), height: h)
        let overflow = textW - w
        if overflow > 1 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fade.frame = bounds
            fade.locations = [0, NSNumber(value: Double(max(0.5, 1 - 18 / w))), 1]
            CATransaction.commit()
            layer.mask = fade
            let travel = Double(overflow) + 18
            let anim = CAKeyframeAnimation(keyPath: "transform.translation.x")
            anim.values = [0, 0, -travel, -travel, 0].map { NSNumber(value: $0) }
            anim.keyTimes = [0, 0.18, 0.55, 0.72, 1].map { NSNumber(value: $0) }
            let ease = CAMediaTimingFunction(name: .easeInEaseOut)
            anim.timingFunctions = [ease, ease, ease, ease]
            anim.duration = max(7, travel / 28 * 2 + 3.5)
            anim.repeatCount = .infinity
            anim.capFrameRate()
            label.layer.add(anim, forKey: "marquee")
        } else {
            layer.mask = nil
        }
    }
}

// MARK: - cover page

/// 封面页：自己负责把封面排成居中的正方形（左右留白、不贴边、不拉伸），
/// 并处理占位图标与圆角阴影。放在独立视图里，不依赖控制器 layout 的调用顺序。
final class CoverPageView: UIView {
    let wrap = UIView()
    let imageView = UIImageView()
    private let placeholderIcon = UIImageView()
    private let bgGradient = CAGradientLayer()
    var horizontalInset: CGFloat = 24 { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false

        wrap.backgroundColor = UIColor(hex: 0x242424)
        wrap.layer.cornerCurve = .continuous
        wrap.layer.shadowColor = UIColor.black.cgColor
        wrap.layer.shadowOpacity = 0.35
        wrap.layer.shadowRadius = 22
        wrap.layer.shadowOffset = CGSize(width: 0, height: 18)
        addSubview(wrap)
        bgGradient.colors = [UIColor(hex: 0x2C2C2E).cgColor, UIColor(hex: 0x181818).cgColor]
        bgGradient.startPoint = CGPoint(x: 0, y: 0)
        bgGradient.endPoint = CGPoint(x: 1, y: 1)
        wrap.layer.insertSublayer(bgGradient, at: 0)

        // 占位图标垫在封面下面：封面还没加载或没有封面时透出来
        placeholderIcon.image = symbolImage("music.note", pointSize: 64, weight: .regular)
        placeholderIcon.tintColor = UIColor.white.withAlphaComponent(0.22)
        placeholderIcon.contentMode = .center
        placeholderIcon.isUserInteractionEnabled = false
        wrap.addSubview(placeholderIcon)

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.backgroundColor = .clear
        imageView.layer.cornerCurve = .continuous
        imageView.layer.borderWidth = 0.5
        imageView.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        wrap.addSubview(imageView)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return }
        let side = max(60, min(w - horizontalInset * 2, h - 8))
        let size = CGSize(width: side, height: side)
        // 用 bounds + center：整张封面卡片带有播放/暂停的缩放 transform，直接改 frame 会错位
        wrap.bounds = CGRect(origin: .zero, size: size)
        wrap.center = CGPoint(x: w / 2, y: h / 2)
        let radius = side * 0.075
        wrap.layer.cornerRadius = radius
        bgGradient.frame = wrap.bounds
        bgGradient.cornerRadius = radius
        imageView.layer.cornerRadius = radius
        // 用 bounds + center 而不是 frame：封面有播放/暂停的缩放 transform，直接改 frame 会错位
        imageView.bounds = CGRect(origin: .zero, size: size)
        imageView.center = CGPoint(x: side / 2, y: side / 2)
        placeholderIcon.frame = CGRect(origin: .zero, size: size)
        wrap.layer.shadowPath = UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: radius).cgPath
    }
}

// MARK: - now playing

final class PlayerViewController: UIViewController, UIGestureRecognizerDelegate, UIScrollViewDelegate {
    private let bgImageView = UIImageView()
    /// 背景压暗层（原来是实时 UIVisualEffectView 模糊，配合背景缓动会每帧重新模糊，改成预模糊 + 纯色压暗）
    private let blurView = UIView()
    private let ambient = GradientView()
    private let shade = GradientView()
    private let closeButton = GlassIconButton(symbol: "chevron.down", pointSize: 17, weight: .semibold,
                                              tint: .white, style: .clear)
    private let routePicker = AVRoutePickerView(frame: .zero)
    private let pager = UIView()
    private let coverPage = CoverPageView()
    private var coverImage: UIImageView { coverPage.imageView }
    private let lyricPage = UIView()
    private let lyricScroll = UIScrollView()
    private let lyricStack = UIStackView()
    private let dots = DotsView()
    private let nameLabel = MarqueeLabel()
    private let artistLabel = MarqueeLabel()
    private let lyricMask = CAGradientLayer()
    private var lastLayoutSize = CGSize.zero
    private let favButton = UIButton(type: .custom)
    private let seek = SeekControl()
    private let curLabel = UILabel()
    private let allLabel = UILabel()
    private let prevButton = UIButton(type: .custom)
    private let playButton = UIButton(type: .custom)
    private let playIcon = AnimatedSymbolView()
    private let nextButton = UIButton(type: .custom)

    private var lyrics: [LyricLine] = []
    private var lyricLabels: [LyricLabel] = []
    private var lyricIndex = -1
    /// 当前行前后两条「保持原间距」的锚点（setCustomSpacing after 的索引），切行时用于复位
    private var lyricSpacingAnchors: [Int] = []
    private var shownSongKey = ""
    /// 退到后台 / 锁屏期间跳过了封面与模糊背景刷新，回到前台时强制重新加载当前歌曲
    private var needsReloadWhenActive = false
    private var page = 0
    private var pageToken = 0
    private var lyricBlankTap: UITapGestureRecognizer!
    private lazy var progressTicker = FrameTicker { [weak self] in self?.tick() }
    private var lastTickTime: Double = -1
    private var lastSec = -1
    private var lastDur: Double = -1
    private var lastPlayingState: Bool?
    private var isScrubbing = false
    private var lyricLoadToken = 0
    /// 用户手动滑动歌词时暂停自动跟随，松手几秒后再平滑回到当前行
    private var lyricAutoScrollPaused = false
    private var lyricResumeWork: DispatchWorkItem?
    private var edgeBack: UIScreenEdgePanGestureRecognizer!
    private var dismissPan: UIPanGestureRecognizer!
    /// 播放页关闭后回调（刷新首页迷你播放器等）
    var onClosed: (() -> Void)?
    /// 从首页迷你播放器进入时的来源几何：供展开 / 收回转场做「播放岛 → 播放页」的连续动画
    var transitionSourceFrame: CGRect = .zero
    var transitionSourceCoverFrame: CGRect = .zero
    var transitionSourceCoverImage: UIImage?

    /// 播放页封面在指定坐标系里的位置（转场动画用）
    func transitionCoverRect(in target: UIView) -> CGRect {
        self.view.layoutIfNeeded()
        coverPage.layoutIfNeeded()
        return coverPage.wrap.convert(coverPage.wrap.bounds, to: target)
    }

    /// 转场用：当前已生成的模糊背景图（还没生成时返回 nil，转场里回退深色底）
    var transitionBackdropImage: UIImage? { bgImageView.image }

    /// 转场用：展开时先隐藏真实封面，由飞行封面占位，动画结束再无缝交接，避免重影
    func setTransitionCoverHidden(_ hidden: Bool) {
        coverPage.wrap.isHidden = hidden
    }

    /// 圆体字体：数字与英文用 SF Rounded 更有温度，中文自动回落到苹方对应字重
    private static func roundedFont(_ size: CGFloat, weight: UIFont.Weight, monoDigits: Bool = false) -> UIFont {
        let base = monoDigits ? UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
                              : UIFont.systemFont(ofSize: size, weight: weight)
        if let d = base.fontDescriptor.withDesign(.rounded) { return UIFont(descriptor: d, size: size) }
        return base
    }
    /// 播放页整套字体：歌名 / 歌手 / 歌词 / 时间统一圆体，字重与字号拉开层次
    private static let titleFont = PlayerViewController.roundedFont(22, weight: .bold)
    private static let artistFont = PlayerViewController.roundedFont(15, weight: .medium)
    /// 歌词原词：中等字重比粗黑柔和，行距更舒展
    private static let lyricFont = PlayerViewController.roundedFont(20, weight: .medium)
    /// 翻译行：小一号、常规字重，作为当前句的附属说明
    private static let lyricTranslationFont = PlayerViewController.roundedFont(15.5, weight: .regular)
    private static let timeFont = PlayerViewController.roundedFont(12, weight: .medium, monoDigits: true)
    private static let emptyLyricFont = PlayerViewController.roundedFont(16, weight: .medium)

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersStatusBarHidden: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .darkBase
        modalPresentationCapturesStatusBarAppearance = true

        bgImageView.contentMode = .scaleAspectFill
        bgImageView.clipsToBounds = true
        view.addSubview(bgImageView)
        blurView.isUserInteractionEnabled = false
        blurView.backgroundColor = UIColor(white: 0, alpha: 0.42)
        view.addSubview(blurView)
        // 随封面明暗变化的灰白氛围光（配色跟随黑白图标，不再带封面色相）
        ambient.isUserInteractionEnabled = false
        ambient.gradient.colors = [UIColor(white: 0.92, alpha: 0.20).cgColor,
                                   UIColor(white: 0.92, alpha: 0.06).cgColor,
                                   UIColor.clear.cgColor]
        ambient.gradient.locations = [0, 0.55, 1]
        ambient.gradient.startPoint = CGPoint(x: 0.5, y: 0)
        ambient.gradient.endPoint = CGPoint(x: 0.5, y: 1)
        view.addSubview(ambient)
        shade.gradient.colors = [
            UIColor(white: 0, alpha: 0.30).cgColor,
            UIColor(white: 0, alpha: 0.40).cgColor,
            UIColor(white: 0, alpha: 0.70).cgColor,
        ]
        shade.gradient.locations = [0, 0.4, 1]
        shade.isUserInteractionEnabled = false
        view.addSubview(shade)

        closeButton.onTap = { [weak self] in self?.close() }
        view.addSubview(closeButton)
        // AirPlay 选路按钮：播放页右上角直接选择输出设备（AirPods / HomePod / Apple TV 等）
        routePicker.backgroundColor = .clear
        routePicker.tintColor = .white
        routePicker.activeTintColor = .white
        routePicker.prioritizesVideoDevices = true   // 电视 / Apple TV 优先走屏幕镜像，一比一显示手机画面
        view.addSubview(routePicker)
        // 其他播放控制按钮保留统一的弹簧按压反馈（返回按钮使用系统 Liquid Glass 自带的交互反馈）；
        // 中央播放键圆圈保持固定不动，只有内部图标做切换动画
        [favButton, prevButton, nextButton].forEach { $0.addSpringPress(scale: 0.88) }

        pager.clipsToBounds = false
        view.addSubview(pager)

        pager.addSubview(coverPage)
        let coverTap = UITapGestureRecognizer(target: self, action: #selector(coverTapped))
        coverPage.addGestureRecognizer(coverTap)

        lyricPage.isHidden = true
        lyricPage.clipsToBounds = true
        // 歌词上下边缘渐隐，滚动时不会被硬切掉
        lyricMask.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        lyricMask.locations = [0, 0.16, 0.74, 1]
        lyricPage.layer.mask = lyricMask
        pager.addSubview(lyricPage)
        lyricScroll.showsVerticalScrollIndicator = false
        lyricScroll.alwaysBounceVertical = true
        lyricPage.addSubview(lyricScroll)
        lyricStack.axis = .vertical
        // 负间距把普通行距收紧 6pt（insets 6+6-6=6）；当前行前后再用 customSpacing 0 恢复成原间距 12
        lyricStack.spacing = -6
        lyricStack.alignment = .fill
        lyricScroll.addSubview(lyricStack)
        lyricStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            lyricStack.topAnchor.constraint(equalTo: lyricScroll.contentLayoutGuide.topAnchor),
            lyricStack.bottomAnchor.constraint(equalTo: lyricScroll.contentLayoutGuide.bottomAnchor),
            lyricStack.centerXAnchor.constraint(equalTo: lyricScroll.frameLayoutGuide.centerXAnchor),
            lyricStack.widthAnchor.constraint(equalTo: lyricScroll.frameLayoutGuide.widthAnchor, constant: -12),
        ])
        lyricScroll.delegate = self
        lyricScroll.contentInsetAdjustmentBehavior = .never
        lyricBlankTap = UITapGestureRecognizer(target: self, action: #selector(lyricBlankTapped))
        lyricBlankTap.delegate = self
        lyricScroll.addGestureRecognizer(lyricBlankTap)

        let swipeL = UISwipeGestureRecognizer(target: self, action: #selector(swipedLeft))
        swipeL.direction = .left
        view.addGestureRecognizer(swipeL)
        let swipeR = UISwipeGestureRecognizer(target: self, action: #selector(swipedRight))
        swipeR.direction = .right
        view.addGestureRecognizer(swipeR)
        // 左边缘右滑 = 返回首页（跟手）；普通右滑仍是歌词页回封面页
        edgeBack = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeBackPanned(_:)))
        edgeBack.edges = .left
        view.addGestureRecognizer(edgeBack)
        swipeR.require(toFail: edgeBack)
        // 下拉收起：Apple Music 式跟手向下拖动，卡片缩小圆角化并露出首页
        dismissPan = UIPanGestureRecognizer(target: self, action: #selector(handleDismissPan(_:)))
        dismissPan.maximumNumberOfTouches = 1
        dismissPan.delegate = self
        view.addGestureRecognizer(dismissPan)
        // 歌词页滚到顶部时，向下拖优先交给收起手势；其余方向仍归歌词滚动
        lyricScroll.panGestureRecognizer.require(toFail: dismissPan)
        // 歌词滚动不能抢走左边缘的侧滑返回；封面页与歌词页共用同一条返回逻辑
        lyricScroll.panGestureRecognizer.require(toFail: edgeBack)

        dots.onSelect = { [weak self] target in self?.showPage(target) }
        view.addSubview(dots)

        nameLabel.font = PlayerViewController.titleFont
        nameLabel.textColor = .white
        nameLabel.tracking = -0.2
        view.addSubview(nameLabel)

        artistLabel.font = PlayerViewController.artistFont
        artistLabel.textColor = UIColor.white.withAlphaComponent(0.66)
        artistLabel.tracking = 0.35
        view.addSubview(artistLabel)

        // 收藏图标改用 SF Symbols，与返回 / 上一首 / 播放 / 下一首图标风格统一
        favButton.setImage(symbolImage("heart", pointSize: 23, weight: .semibold), for: .normal)
        favButton.tintColor = UIColor(white: 1, alpha: 0.55)
        favButton.addAction(UIAction { [weak self] _ in self?.toggleFav() }, for: .touchUpInside)
        view.addSubview(favButton)

        seek.onScrubBegan = { [weak self] in
            self?.isScrubbing = true
        }
        seek.onScrub = { [weak self] ratio in
            guard let self = self else { return }
            let d = Player.shared.duration
            if d > 0 { self.curLabel.text = fmtTime(d * ratio) }
        }
        seek.onSeek = { [weak self] ratio in
            self?.isScrubbing = false
            let d = Player.shared.duration
            if d > 0 { Player.shared.seek(to: d * ratio) }
            self?.lastSec = -1
        }
        view.addSubview(seek)

        for l in [curLabel, allLabel] {
            l.font = PlayerViewController.timeFont
            l.textColor = UIColor.white.withAlphaComponent(0.62)
            l.text = "0:00"
            view.addSubview(l)
        }
        curLabel.textAlignment = .left
        allLabel.textAlignment = .right

        prevButton.tintColor = .white
        prevButton.setImage(symbolImage("backward.end.fill", pointSize: 30, weight: .bold), for: .normal)
        prevButton.addAction(UIAction { [weak self] _ in Player.shared.prev(); self?.refreshFromPlayer() }, for: .touchUpInside)
        view.addSubview(prevButton)

        playButton.backgroundColor = .white
        playButton.tintColor = .ink
        playButton.layer.cornerRadius = 36
        playButton.layer.cornerCurve = .circular
        playButton.clipsToBounds = false
        playButton.layer.shadowColor = UIColor.white.cgColor
        playButton.layer.shadowOpacity = 0.32
        playButton.layer.shadowRadius = 18
        playButton.layer.shadowOffset = .zero
        playButton.setImage(nil, for: .normal)
        playIcon.frame = playButton.bounds
        playIcon.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        playIcon.tintColor = .ink
        playButton.addSubview(playIcon)
        playButton.addAction(UIAction { [weak self] _ in
            Player.shared.toggle()
            self?.refreshFromPlayer()
        }, for: .touchUpInside)
        view.addSubview(playButton)

        nextButton.tintColor = .white
        nextButton.setImage(symbolImage("forward.end.fill", pointSize: 30, weight: .bold), for: .normal)
        nextButton.addAction(UIAction { [weak self] _ in Player.shared.next(auto: false); self?.refreshFromPlayer() }, for: .touchUpInside)
        view.addSubview(nextButton)

        NotificationCenter.default.addObserver(self, selector: #selector(playerChanged), name: .playerState, object: nil)
        // 从迷你播放器进入时先拿迷你封面占位，避免转场结束的一瞬间封面空白
        if coverImage.image == nil, let seed = transitionSourceCoverImage {
            coverImage.image = seed
        }
        refreshFromPlayer()
    }

    deinit {
        progressTicker.stop()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        startTimer()
        refreshFromPlayer()
        startKenBurns()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        progressTicker.stop()
    }

    // MARK: layout

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width
        let h = view.bounds.height
        let safe = view.safeAreaInsets
        bgImageView.frame = view.bounds
        blurView.frame = view.bounds
        ambient.frame = view.bounds
        shade.frame = view.bounds

        if w > h {
            // landscape: cover / lyric on the left, info + transport on the right
            let padX = max(24, safe.left + 16)
            let padTop = max(16, safe.top + 4)
            let padBottom = max(14, safe.bottom + 6)
            let gap = min(48, max(20, w * 0.04))
            let col1W = max(120, (w - padX * 2 - gap) * 0.54)
            let col1X = padX
            let col2X = col1X + col1W + gap
            let col2W = max(120, w - padX - col2X)

            closeButton.frame = CGRect(x: col1X, y: padTop, width: 38, height: 38)
            let rightPadX = max(24, safe.right + 16)
            routePicker.frame = CGRect(x: w - rightPadX - 38, y: padTop, width: 38, height: 38)

            let dotsH: CGFloat = 14
            let dotsY = h - padBottom - dotsH
            dots.frame = CGRect(x: col1X, y: dotsY, width: col1W, height: dotsH)
            let pagerY = padTop + 30
            let pagerH = max(120, dotsY - 8 - pagerY)
            pager.frame = CGRect(x: col1X, y: pagerY, width: col1W, height: pagerH)
            coverPage.frame = pager.bounds
            lyricPage.frame = pager.bounds
            lyricScroll.frame = lyricPage.bounds
            coverPage.horizontalInset = 12
            lyricScroll.contentInset = UIEdgeInsets(top: pagerH * 0.18, left: 0, bottom: pagerH * 0.30, right: 0)

            let groupH: CGFloat = 56 + 10 + 14 + 4 + 16 + 10 + 72
            let groupTop = min(h - padBottom - groupH - 6, max(padTop, h * 0.50))
            nameLabel.frame = CGRect(x: col2X, y: groupTop, width: max(40, col2W - 46), height: 28)
            artistLabel.frame = CGRect(x: col2X, y: groupTop + 29, width: max(40, col2W - 46), height: 21)
            favButton.frame = CGRect(x: col2X + col2W - 42, y: groupTop - 4, width: 42, height: 44)
            let seekY = groupTop + 56 + 10
            seek.frame = CGRect(x: col2X - 5, y: seekY - 12, width: col2W + 10, height: 28)
            let timesY = seekY + 10
            curLabel.frame = CGRect(x: col2X, y: timesY, width: col2W / 2, height: 16)
            allLabel.frame = CGRect(x: col2X + col2W / 2, y: timesY, width: col2W / 2, height: 16)
            let ctrlY = timesY + 16 + 10
            let ctrlH: CGFloat = 72
            let slots: [(UIButton, CGFloat, CGFloat)] = [(prevButton, 56, 0.18), (playButton, 72, 0.5), (nextButton, 56, 0.82)]
            for (btn, size, frac) in slots {
                let cx = col2X + col2W * frac
                btn.frame = CGRect(x: cx - size / 2, y: ctrlY + (ctrlH - size) / 2, width: size, height: size)
            }
            playButton.layer.cornerRadius = 36
            playButton.layer.shadowPath = UIBezierPath(ovalIn: playButton.bounds).cgPath
        } else {
            // portrait: phone layout
            let padX: CGFloat = 24
            let topPad = max(34, safe.top + 8)
            let bottomPad = max(20, safe.bottom + 8)
            closeButton.frame = CGRect(x: padX, y: topPad, width: 40, height: 40)
            routePicker.frame = CGRect(x: w - padX - 40, y: topPad, width: 40, height: 40)

            let ctrlH: CGFloat = 72
            let ctrlY = h - bottomPad - ctrlH
            let timesY = ctrlY - 10 - 16
            let seekY = timesY - 8 - 4
            let nameY = seekY - 8 - 56
            let dotsH: CGFloat = 14
            let dotsY = nameY - 6 - dotsH
            let pagerY = topPad + 44
            let pagerH = max(140, dotsY - 2 - pagerY)
            pager.frame = CGRect(x: 0, y: pagerY, width: w, height: pagerH)
            coverPage.frame = pager.bounds
            lyricPage.frame = pager.bounds
            lyricScroll.frame = lyricPage.bounds
            coverPage.horizontalInset = 24
            lyricScroll.contentInset = UIEdgeInsets(top: pagerH * 0.22, left: 0, bottom: pagerH * 0.36, right: 0)

            dots.frame = CGRect(x: 0, y: dotsY, width: w, height: dotsH)
            nameLabel.frame = CGRect(x: padX, y: nameY, width: max(40, w - padX * 2 - 46), height: 28)
            artistLabel.frame = CGRect(x: padX, y: nameY + 29, width: max(40, w - padX * 2 - 46), height: 21)
            favButton.frame = CGRect(x: w - padX - 42, y: nameY - 4, width: 42, height: 44)

            seek.frame = CGRect(x: padX - 5, y: seekY - 12, width: w - padX * 2 + 10, height: 28)
            curLabel.frame = CGRect(x: padX, y: timesY, width: 120, height: 16)
            allLabel.frame = CGRect(x: w - padX - 120, y: timesY, width: 120, height: 16)

            let areaX = padX
            let areaW = w - padX * 2
            let prevSize: CGFloat = 56
            let playSize: CGFloat = 72
            let nextSize: CGFloat = 56
            let cy = ctrlY + ctrlH / 2
            prevButton.frame = CGRect(x: areaX + areaW * 0.165 - prevSize / 2, y: cy - prevSize / 2, width: prevSize, height: prevSize)
            playButton.frame = CGRect(x: w / 2 - playSize / 2, y: cy - playSize / 2, width: playSize, height: playSize)
            nextButton.frame = CGRect(x: areaX + areaW * 0.835 - nextSize / 2, y: cy - nextSize / 2, width: nextSize, height: nextSize)
            playButton.layer.cornerRadius = playSize / 2
            playButton.layer.shadowPath = UIBezierPath(ovalIn: playButton.bounds).cgPath
        }
        dots.page = page
        playIcon.frame = playButton.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lyricMask.frame = lyricPage.bounds
        CATransaction.commit()
        // 只在尺寸真正变化（旋转等）时重新对齐歌词，避免每次布局都打断滚动
        if view.bounds.size != lastLayoutSize {
            lastLayoutSize = view.bounds.size
            if let target = lyricLabels[safeIndex: lyricIndex] {
                DispatchQueue.main.async { self.scrollToLyric(target, animated: false) }
            }
        }
    }

    // MARK: player sync

    @objc private func playerChanged() {
        refreshFromPlayer()
    }

    func refreshFromPlayer() {
        // 锁屏 / 后台状态下不做封面解码、背景模糊、歌词解析与界面动画：
        // 切歌时把 CPU / GPU 让给系统，避免和系统锁屏封面 / 模糊背景过渡抢资源导致卡顿。
        // 回到前台后 SceneDelegate 会重发 .playerState，这里再统一补齐画面。
        guard UIApplication.shared.applicationState == .active,
              let host = viewIfLoaded, host.window != nil else { return }
        if needsReloadWhenActive {
            needsReloadWhenActive = false
            shownSongKey = ""
            lastPlayingState = nil
        }
        let song = Player.shared.currentSong
        let key = song?.key ?? ""
        if key != shownSongKey {
            shownSongKey = key
            lastPlayingState = nil
            updateSong(song)
        }
        let playing = Player.shared.isActive
        let isFirst = (lastPlayingState == nil)
        let stateChanged = !isFirst && lastPlayingState != playing
        let symbol = playing ? "pause.fill" : "play.fill"
        // 中央圆形按钮内的图标切换只做缩放淡入淡出、不旋转，避免动画过程中出现斜角
        playIcon.setSymbol(symbol, pointSize: 26, weight: .bold, tint: .ink, animated: stateChanged,
                           rotate: false, fromScale: 0.78)
        // 中央白色圆圈保持静止：不做缩放、阴影脉冲或外圈涟漪，只让里面的黑色播放 / 暂停图标动
        if isFirst {
            playButton.layer.removeAnimation(forKey: "glowOpacity")
            playButton.layer.removeAnimation(forKey: "glowRadius")
            playButton.layer.shadowOpacity = 0.32
            playButton.layer.shadowRadius = 18
        }
        if stateChanged {
            Haptic.light()
        }
        lastPlayingState = playing
        // 播放时封面弹起、暂停时收缩，用弹簧动画更有液态感
        let coverTransform: CGAffineTransform = playing ? .identity : CGAffineTransform(scaleX: 0.88, y: 0.88)
        if isFirst || view.window == nil {
            coverPage.wrap.transform = coverTransform
        } else {
            UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.5,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                // 缩放整张卡片（封面 + 底板 + 阴影一起缩），否则暂停时封面缩小、露出一圈深色底板
                self.coverPage.wrap.transform = coverTransform
            }
        }
        setCoverBreathing(playing)
        if let song = song { refreshFav(song) }
    }

    /// 播放时封面缓慢呼吸起伏
    private func setCoverBreathing(_ on: Bool) {
        let key = "breath"
        if on {
            guard coverPage.layer.animation(forKey: key) == nil else { return }
            let a = CABasicAnimation(keyPath: "transform.scale")
            a.fromValue = 1.0
            a.toValue = 1.016
            a.duration = 2.8
            a.autoreverses = true
            a.repeatCount = .infinity
            a.capFrameRate()
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            coverPage.layer.add(a, forKey: key)
        } else {
            coverPage.layer.removeAnimation(forKey: key)
        }
    }

    /// 背景图缓慢推近拉远，避免静态大图
    private func startKenBurns() {
        guard bgImageView.layer.animation(forKey: "kenburns") == nil else { return }
        let a = CABasicAnimation(keyPath: "transform.scale")
        a.fromValue = 1.08
        a.toValue = 1.2
        a.duration = 26
        a.autoreverses = true
        a.repeatCount = .infinity
        a.capFrameRate()
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        bgImageView.layer.add(a, forKey: "kenburns")
    }

    private func updateSong(_ song: Song?) {
        guard let song = song else { return }
        nameLabel.text = song.name
        artistLabel.text = song.artist.isEmpty ? "未知歌手" : song.artist
        // 先回到默认灰白光，等封面算完明暗再平滑过渡过去
        applyAmbient(UIColor(white: 0.92, alpha: 1), strength: 0.6)
        // 背景模糊图直接复用播放页这张封面，不再另外发一次 300px 请求：
        // 以前同一张封面要下两次（1024 给封面、300 给背景），现在是同一次请求。
        Services.loadCover(for: song, into: coverImage, size: 1024) { [weak self] ok in
            guard let self = self, self.shownSongKey == song.key else { return }
            guard UIApplication.shared.applicationState == .active, self.viewIfLoaded?.window != nil else {
                self.needsReloadWhenActive = true
                return
            }
            guard ok, let image = self.coverImage.image else { return }
            self.updateAmbient(for: image)
            self.applyBackdrop(image)
        }
        // 高清封面还在加载时用迷你播放器那张封面垫底（也作为模糊背景），转场与打开首帧都不会空白
        if coverImage.image == nil, let seed = transitionSourceCoverImage {
            coverImage.image = seed
            updateAmbient(for: seed)
            applyBackdrop(seed)
        }
        refreshFav(song)
        loadLyrics(for: song)
        lastSec = -1
        lastDur = -1
    }

    // MARK: backdrop

    private static let backdropContext = CIContext(options: [.useSoftwareRenderer: false])

    /// 预生成毛玻璃背景：CoreImage 高斯模糊出平滑的模糊封面再铺底，
    /// 既有毛玻璃质感，又避免实时 UIVisualEffectView 随封面缓动每帧重算模糊。
    private func applyBackdrop(_ image: UIImage?) {
        let key = shownSongKey
        guard let image = image else { bgImageView.image = nil; return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // 先缩到中等尺寸再做高斯模糊，模糊结果平滑过渡、放大后不会出现马赛克方块
            let w: CGFloat = 180
            let h = max(1, w * image.size.height / max(1, image.size.width))
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1
            fmt.opaque = true
            var output = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { _ in
                image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            if let input = CIImage(image: output) {
                let extent = input.extent
                let radius = max(extent.width, extent.height) * 0.12
                let blurred = input.clampedToExtent()
                    .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
                    .cropped(to: extent)
                if let cg = PlayerViewController.backdropContext.createCGImage(blurred, from: extent) {
                    output = UIImage(cgImage: cg)
                }
            }
            DispatchQueue.main.async {
                guard let self = self, self.shownSongKey == key else { return }
                guard UIApplication.shared.applicationState == .active, self.viewIfLoaded?.window != nil else {
                    self.needsReloadWhenActive = true
                    return
                }
                UIView.transition(with: self.bgImageView, duration: 0.5,
                                  options: [.transitionCrossDissolve, .allowUserInteraction]) {
                    self.bgImageView.image = output
                }
            }
        }
    }

    // MARK: ambient color

    private func updateAmbient(for image: UIImage?) {
        guard let image = image else { return }
        let key = shownSongKey
        DispatchQueue.global(qos: .userInitiated).async {
            let color = mkAverageColor(of: image)
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.shownSongKey == key, let color = color else { return }
                guard UIApplication.shared.applicationState == .active, self.viewIfLoaded?.window != nil else {
                    self.needsReloadWhenActive = true
                    return
                }
                self.applyAmbient(color)
            }
        }
    }

    private func applyAmbient(_ color: UIColor, strength: CGFloat = 1.0) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return }
        // 只借用封面的明暗做灰白光晕，饱和度压到 0，保持黑白单色
        let white = min(0.94, max(0.64, b * 1.1))
        let tint = UIColor(white: white, alpha: 1)
        let colors = [tint.withAlphaComponent(0.24 * strength).cgColor,
                      tint.withAlphaComponent(0.07 * strength).cgColor,
                      UIColor.clear.cgColor]
        let anim = CABasicAnimation(keyPath: "colors")
        anim.fromValue = ambient.gradient.colors
        anim.toValue = colors
        anim.duration = 0.9
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        ambient.gradient.colors = colors
        ambient.gradient.add(anim, forKey: "ambient")
    }

    private func refreshFav(_ song: Song) {
        let on = Store.shared.isFav(song)
        favButton.setImage(symbolImage(on ? "heart.fill" : "heart", pointSize: 23, weight: .semibold), for: .normal)
        favButton.tintColor = on ? .favOn : UIColor(white: 1, alpha: 0.55)
    }

    private func toggleFav() {
        guard let song = Player.shared.currentSong else { return }
        let on = !Store.shared.isFav(song)
        Store.shared.setFavorite(song, on: on)
        refreshFav(song)
        Toast.show(on ? "已收藏" : "已取消收藏")
        if song.source == 0, Store.shared.neteaseLoggedIn {
            let cookie = Store.shared.state.cookie
            Task.detached {
                _ = try? await NeteaseAPI.likeSong(id: song.id, like: on, cookie: cookie)
            }
        }
    }

    // MARK: lyrics

    private func loadLyrics(for song: Song) {
        lyricLoadToken += 1
        let token = lyricLoadToken
        cancelLyricResume()
        lyricAutoScrollPaused = false
        rebuildLyrics([], emptyText: "歌词加载中…")
        Task { [weak self] in
            let lines = await Player.shared.lyrics(for: song)
            guard let self = self, self.lyricLoadToken == token else { return }
            if Player.shared.currentSong?.key != song.key { return }
            self.rebuildLyrics(lines)
            self.lyricIndex = -1
            self.syncLyric(Player.shared.currentTime)
            if lines.isEmpty { self.scheduleLyricRetry(for: song, token: token) }
        }
    }

    /// 歌词接口偶发失败时稍后静默重试一次，成功后直接替换「暂无歌词」，不闪现「加载中」
    private func scheduleLyricRetry(for song: Song, token: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self = self, self.lyricLoadToken == token,
                  Player.shared.currentSong?.key == song.key else { return }
            Task { [weak self] in
                let lines = await Player.shared.lyrics(for: song)
                guard let self = self, self.lyricLoadToken == token,
                      Player.shared.currentSong?.key == song.key, !lines.isEmpty else { return }
                if !self.lyrics.isEmpty { return }
                self.rebuildLyrics(lines)
                self.lyricIndex = -1
                self.syncLyric(Player.shared.currentTime)
            }
        }
    }

    private func rebuildLyrics(_ lines: [LyricLine], emptyText: String = "暂无歌词") {
        lyrics = lines
        lyricIndex = -1
        for v in lyricStack.arrangedSubviews {
            lyricStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        lyricLabels = []
        lyricSpacingAnchors = []
        if lines.isEmpty {
            let empty = UILabel()
            empty.text = emptyText
            empty.font = PlayerViewController.emptyLyricFont
            empty.textColor = .lyricIdle
            empty.textAlignment = .center
            empty.heightAnchor.constraint(equalToConstant: 120).isActive = true
            lyricStack.addArrangedSubview(empty)
            if emptyText == "歌词加载中…" {
                // 加载中的文字做呼吸闪烁
                let pulse = CABasicAnimation(keyPath: "opacity")
                pulse.fromValue = 0.35
                pulse.toValue = 0.95
                pulse.duration = 0.9
                pulse.autoreverses = true
                pulse.repeatCount = .infinity
                pulse.capFrameRate()
                pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                empty.layer.add(pulse, forKey: "pulse")
            }
            return
        }
        for (i, line) in lines.enumerated() {
            let l = LyricLabel()
            let isTrans = line.isTranslation
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            para.lineHeightMultiple = isTrans ? 1.14 : 1.17
            para.lineSpacing = isTrans ? 1 : 2
            l.attributedText = NSAttributedString(string: line.text, attributes: [
                .font: isTrans ? PlayerViewController.lyricTranslationFont : PlayerViewController.lyricFont,
                .foregroundColor: UIColor.white,
                .paragraphStyle: para,
                .kern: isTrans ? 0.2 : 0.45,
            ])
            l.textAlignment = .center
            l.numberOfLines = 0
            l.lineBreakMode = .byWordWrapping
            l.alpha = isTrans ? 0.34 : 0.38
            let initialScale: CGFloat = isTrans ? 0.88 : 0.93
            l.transform = CGAffineTransform(scaleX: initialScale, y: initialScale)
            l.onTap = { [weak self] in
                Player.shared.seek(to: Double(line.ms) / 1000.0)
                self?.lastSec = -1
                self?.resumeLyricAutoScroll(animated: true)
            }
            lyricLabels.append(l)
            lyricStack.addArrangedSubview(l)
            _ = i
        }
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    /// 调整歌词行距：当前行与上下相邻行的间距保持原样（12pt，即 label 上下 insets 6+6），
    /// 其余相邻行利用 lyricStack 的负间距收紧到 6pt。切行时只改当前行前后两处锚点，控件开销很小。
    private func updateLyricSpacing(around idx: Int) {
        for a in lyricSpacingAnchors where a >= 0 && a < lyricLabels.count {
            lyricStack.setCustomSpacing(UIStackView.spacingUseDefault, after: lyricLabels[a])
        }
        lyricSpacingAnchors = []
        guard idx >= 0, idx < lyricLabels.count else { return }
        var anchors: [Int] = []
        // setCustomSpacing(_:after:) 作用在「某行之后」的间距上：上一行之后、当前行之后
        if idx > 0 { anchors.append(idx - 1) }
        if idx < lyricLabels.count - 1 { anchors.append(idx) }
        for a in anchors {
            lyricStack.setCustomSpacing(0, after: lyricLabels[a])
        }
        lyricSpacingAnchors = anchors
    }

    private func syncLyric(_ time: Double) {
        if lyricLabels.isEmpty { return }
        // 二分查找当前行；每个刷新周期都检查，歌词不再有最多 1 秒的延迟
        let ms = time * 1000 + 60
        var lo = 0, hi = lyrics.count - 1, idx = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if Double(lyrics[mid].ms) <= ms { idx = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        // 同时间戳的翻译行排在原词后面：命中翻译时回退到原词，光标只追踪原词
        while idx > 0 && lyrics[idx].isTranslation { idx -= 1 }
        if idx == lyricIndex { return }
        let prev = lyricIndex
        lyricIndex = idx
        let stamp = (idx >= 0 && idx < lyrics.count) ? lyrics[idx].ms : -1
        updateLyricSpacing(around: idx)
        // 离当前行 / 上一行 6 行以外的歌词样式恒定不变，只刷新受影响的窗口，长歌词不再整页遍历
        let window = 6
        let apply = {
            for (i, l) in self.lyricLabels.enumerated() {
                guard i < self.lyrics.count else { continue }
                if prev >= 0 && abs(i - idx) > window && abs(i - prev) > window { continue }
                let isTrans = self.lyrics[i].isTranslation
                let on = i == idx
                let dist = abs(i - idx)
                // 类 Apple Music 的焦点层次：当前行放大到 1.02 并高亮发光，
                // 其余行随距离逐渐缩小、变淡，整组变换用弹簧动画跟手滑动。
                if isTrans {
                    let sameGroup = stamp >= 0 && self.lyrics[i].ms == stamp
                    l.alpha = sameGroup ? 0.62 : CGFloat(max(0.18, 0.36 - 0.05 * Double(dist)))
                    let s: CGFloat = sameGroup ? 0.90 : 0.86
                    l.transform = CGAffineTransform(scaleX: s, y: s)
                } else {
                    l.alpha = on ? 1 : CGFloat(max(0.20, 0.54 - 0.085 * Double(max(0, dist - 1))))
                    let s: CGFloat = on ? 1.02 : max(0.90, 0.94 - 0.012 * CGFloat(max(0, dist - 1)))
                    l.transform = CGAffineTransform(scaleX: s, y: s)
                }
                // 当前行白色柔光：layer 阴影不会跟着 UIView.animate 走，单独补一段渐变
                self.setLyricGlow(l, on: on && !isTrans)
            }
        }
        if lyricPage.isHidden || view.window == nil {
            apply()
            lyricStack.layoutIfNeeded()
        } else {
            UIView.animate(withDuration: 0.52, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0.32,
                           options: [.allowUserInteraction, .beginFromCurrentState],
                           animations: {
                apply()
                // 行距变化随转场一起弹簧过渡，避免当前行上方歌词突然跳动
                self.lyricStack.layoutIfNeeded()
            })
        }
        if idx >= 0 && idx < lyricLabels.count {
            scrollToLyric(lyricLabels[idx], animated: true)
        }
    }

    private func setLyricGlow(_ l: UILabel, on: Bool) {
        let target: Float = on ? 0.32 : 0
        let layer = l.layer
        if layer.shadowOpacity == target { return }
        layer.shadowColor = UIColor.white.cgColor
        layer.shadowRadius = 9
        layer.shadowOffset = .zero
        if view.window != nil && !lyricPage.isHidden {
            let a = CABasicAnimation(keyPath: "shadowOpacity")
            a.fromValue = layer.presentation()?.shadowOpacity ?? layer.shadowOpacity
            a.toValue = target
            a.duration = 0.46
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(a, forKey: "glow")
        }
        layer.shadowOpacity = target
    }

    private func scrollToLyric(_ target: LyricLabel, animated: Bool) {
        // 用户正在手动滑动（或刚松手在浏览别的段落）时不要抢滚动位置
        if lyricAutoScrollPaused { return }
        lyricStack.layoutIfNeeded()
        // 当前行固定在画面偏上的焦点位置，行切换时整页弹簧滚动把它送回这条基准线上
        let y = target.center.y - lyricScroll.bounds.height * 0.34
        let minY = -lyricScroll.contentInset.top
        let maxY = max(minY, lyricScroll.contentSize.height - lyricScroll.bounds.height + lyricScroll.contentInset.bottom)
        let clamped = min(max(minY, y), maxY)
        // 动画进行中 contentOffset 已是终点，真实位置要看 presentation 层
        let cur = lyricScroll.layer.presentation()?.bounds.origin.y ?? lyricScroll.contentOffset.y
        if abs(cur - clamped) < 0.5 { return }
        if animated && !lyricPage.isHidden && view.window != nil {
            // 距离越远时长略长，阻尼偏低带一点 Apple Music 式的弹性收尾
            let duration = min(0.78, max(0.48, 0.44 + Double(abs(clamped - cur)) / 900))
            UIView.animate(withDuration: duration, delay: 0, usingSpringWithDamping: 0.84, initialSpringVelocity: 0.18,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.lyricScroll.contentOffset = CGPoint(x: 0, y: clamped)
            }
        } else {
            lyricScroll.layer.removeAllAnimations()
            lyricScroll.setContentOffset(CGPoint(x: 0, y: clamped), animated: false)
        }
    }

    // MARK: lyric scroll hand-off

    private func cancelLyricResume() {
        lyricResumeWork?.cancel()
        lyricResumeWork = nil
    }

    private func scheduleLyricResume() {
        cancelLyricResume()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.lyricResumeWork = nil
            self.lyricAutoScrollPaused = false
            if let target = self.lyricLabels[safeIndex: self.lyricIndex] {
                self.scrollToLyric(target, animated: true)
            }
        }
        lyricResumeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }

    private func resumeLyricAutoScroll(animated: Bool) {
        cancelLyricResume()
        lyricAutoScrollPaused = false
        if let target = lyricLabels[safeIndex: lyricIndex] {
            scrollToLyric(target, animated: animated)
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === lyricScroll else { return }
        cancelLyricResume()
        lyricAutoScrollPaused = true
        // 掐掉正在进行的自动滚动动画，手指落下就能立刻接管（停在动画当前位置，不跳到终点）
        let y = lyricScroll.layer.presentation()?.bounds.origin.y ?? lyricScroll.contentOffset.y
        lyricScroll.layer.removeAllAnimations()
        lyricScroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView === lyricScroll else { return }
        if !decelerate { scheduleLyricResume() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === lyricScroll else { return }
        scheduleLyricResume()
    }

    private func startTimer() {
        lastSec = -1
        lastDur = -1
        // 跟随屏幕刷新，最高 120Hz
        progressTicker.start(minimum: 60, maximum: 120, preferred: 120)
        tick()
    }

    private func tick() {
        if isScrubbing { return }
        let p = Player.shared
        let t = p.currentTime
        let d = p.duration
        // 暂停且进度没变时不重复刷新，省电
        if !p.isActive && t == lastTickTime && d == lastDur { return }
        lastTickTime = t
        seek.setProgress(d > 0 ? min(1, t / d) : 0)
        let sec = Int(t)
        if sec != lastSec {
            lastSec = sec
            curLabel.text = fmtTime(t)
        }
        syncLyric(t)
        if d != lastDur {
            lastDur = d
            allLabel.text = fmtTime(d)
        }
    }

    // MARK: paging & gestures

    private func showPage(_ n: Int, animated: Bool = true) {
        guard n != page else { return }
        pageToken += 1
        let token = pageToken
        let fromCover = page == 0
        page = n
        let showCover = n == 0
        let incoming = showCover ? coverPage : lyricPage
        let outgoing = showCover ? lyricPage : coverPage

        // 快速连续切换时，从两页当前屏幕上的实际透明度接着过渡，避免旧动画的 completion 把当前页隐藏导致整页空白
        let inStart: CGFloat = incoming.isHidden ? 0 : CGFloat(incoming.layer.presentation()?.opacity ?? Float(incoming.alpha))
        let outStart: CGFloat = outgoing.isHidden ? 0 : CGFloat(outgoing.layer.presentation()?.opacity ?? Float(outgoing.alpha))
        incoming.layer.removeAllAnimations()
        outgoing.layer.removeAllAnimations()

        if !animated {
            incoming.isHidden = false
            incoming.alpha = 1
            incoming.transform = .identity
            settlePages()
        } else {
            // 横向滑动切换：封面 → 歌词向左滑入，歌词 → 封面向右滑入，带一点视差
            let dir: CGFloat = fromCover ? -1 : 1
            let shift: CGFloat = min(72, max(36, pager.bounds.width * 0.16))
            incoming.isHidden = false
            incoming.alpha = inStart
            incoming.transform = CGAffineTransform(translationX: -dir * shift, y: 0)
            outgoing.isHidden = false
            outgoing.alpha = outStart
            outgoing.transform = .identity
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0.55,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                incoming.alpha = 1
                incoming.transform = .identity
                outgoing.alpha = 0
                outgoing.transform = CGAffineTransform(translationX: dir * shift, y: 0)
            } completion: { [weak self] _ in
                guard let self = self, self.pageToken == token else { return }
                self.settlePages()
            }
        }
        dots.page = n
        if n == 1 { resumeLyricAutoScroll(animated: true) }
    }

    /// 无动画地把当前页归位、另一页隐藏并复位变换，避免快速切换后两页同时透明或位置偏移。
    private func settlePages() {
        let current = page == 0 ? coverPage : lyricPage
        let other = page == 0 ? lyricPage : coverPage
        current.layer.removeAllAnimations()
        current.isHidden = false
        current.alpha = 1
        current.transform = .identity
        other.layer.removeAllAnimations()
        other.isHidden = true
        other.alpha = 1
        other.transform = .identity
    }

    @objc private func coverTapped() { showPage(1) }
    @objc private func lyricBlankTapped() { showPage(0) }
    @objc private func swipedLeft() { if page == 0 { showPage(1) } }
    @objc private func swipedRight() { if page == 1 { showPage(0) } }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === dismissPan else { return true }
        let v = dismissPan.velocity(in: view)
        // 只响应明显的向下拖动，避免和左右翻页 / 点击冲突
        guard v.y > 140, v.y > abs(v.x) * 1.35 else { return false }
        // 歌词页只有滚到顶部时才允许下拉关闭，其余情况交给歌词滚动
        if page == 1 {
            let top = -lyricScroll.contentInset.top
            guard lyricScroll.contentOffset.y <= top + 2 else { return false }
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === lyricBlankTap {
            return !(touch.view is UILabel)
        }
        return true
    }

    private func close() {
        dismiss(animated: true) { [weak self] in self?.onClosed?() }
    }

    // MARK: home backdrop

    private var homeBackdrop: UIView? { presentingViewController?.view }

    /// 播放页打开期间首页退后缩小并压暗；拖拽返回时随进度从 0 → 1 恢复
    private func applyHomeBackdrop(_ progress: CGFloat) {
        let p = min(1, max(0, progress))
        let s = 0.94 + 0.06 * p
        homeBackdrop?.transform = CGAffineTransform(scaleX: s, y: s)
        homeBackdrop?.alpha = 0.86 + 0.14 * p
    }

    private func resetHomeBackdrop() {
        homeBackdrop?.transform = .identity
        homeBackdrop?.alpha = 1
    }

    /// 跟手结束时把播放页恢复原样
    private func resetPlayerCard() {
        view.layer.removeAllAnimations()
        view.transform = .identity
        view.alpha = 1
        view.layer.cornerRadius = 0
        view.layer.shadowOpacity = 0
        view.layer.masksToBounds = false
    }

    /// 回收目标：把整页缩小回首页迷你播放器的位置与大小（圆角 24 的圆角卡片）
    private var dismissTarget: (transform: CGAffineTransform, cornerRadius: CGFloat) {
        let w = max(1, view.bounds.width)
        let h = max(1, view.bounds.height)
        var src = transitionSourceFrame
        if src.isEmpty || src.width < 10 {
            let tw = min(340, w - 28)
            src = CGRect(x: (w - tw) / 2, y: h - 98, width: tw, height: 62)
        }
        let scale = max(0.08, min(1, src.width / w))
        // 显式构造：以视图中心为基准缩放，再把中心平移到迷你播放器中心
        let t = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                  tx: src.midX - w * scale / 2, ty: src.midY - h * scale / 2)
        // 视觉圆角保持 24，需要除以当前缩放比例
        return (t, 24 / scale)
    }

    /// 下拉松手达到阈值后，从当前跟手状态顺势缩小收回迷你播放器，再由首页迷你播放器接上
    private func finishInteractiveDismiss() {
        let target = dismissTarget
        view.layer.removeAllAnimations()
        view.layer.cornerCurve = .continuous
        view.layer.masksToBounds = true
        view.layer.shadowOpacity = 0
        let radiusAnim = CABasicAnimation(keyPath: "cornerRadius")
        radiusAnim.fromValue = view.layer.cornerRadius
        radiusAnim.toValue = target.cornerRadius
        radiusAnim.duration = 0.34
        radiusAnim.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0, 0.24, 1)
        view.layer.add(radiusAnim, forKey: "dismissRadius")
        view.layer.cornerRadius = target.cornerRadius
        UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0.15,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.view.transform = target.transform
            self.applyHomeBackdrop(1)
        } completion: { _ in
            self.dismiss(animated: false) {
                self.resetPlayerCard()
                self.resetHomeBackdrop()
                self.onClosed?()
            }
        }
        // 最后一段轻微淡出，衔接首页迷你播放器
        UIView.animate(withDuration: 0.14, delay: 0.22, options: [.curveEaseIn, .allowUserInteraction]) {
            self.view.alpha = 0
        }
    }

    // MARK: interactive dismiss

    /// 下拉收起：整页跟手下移、缩小并出现大圆角，首页从后面放大浮现；
    /// 超过约 1/4 高度或速度够快就顺势滑出，否则弹簧归位（类 Apple Music）。
    @objc private func handleDismissPan(_ g: UIPanGestureRecognizer) {
        let h = max(1, view.bounds.height)
        let ty = max(0, g.translation(in: view).y)
        let progress = min(1, ty / (h * 0.34))
        func apply(_ value: CGFloat) {
            let p = min(1, max(0, value))
            let s = 1 - 0.1 * p
            view.transform = CGAffineTransform(translationX: 0, y: h * 0.12 * p).scaledBy(x: s, y: s)
            view.layer.cornerRadius = 42 * p
            view.layer.cornerCurve = .continuous
            view.layer.masksToBounds = true
            view.layer.shadowColor = UIColor.black.cgColor
            view.layer.shadowOpacity = Float(0.24 * p)
            view.layer.shadowRadius = 24
            view.layer.shadowOffset = CGSize(width: 0, height: -8)
            applyHomeBackdrop(p)
        }
        switch g.state {
        case .began:
            view.layer.removeAllAnimations()
            apply(0)
        case .changed:
            apply(progress)
        case .ended, .cancelled:
            let vy = g.velocity(in: view).y
            let projected = progress + (vy / h) * 0.55
            if g.state == .ended && (projected > 0.28 || vy > 900) {
                // 达到阈值：从当前跟手位置顺势缩小收回迷你播放器（与展开动画互为逆过程）
                finishInteractiveDismiss()
            } else {
                UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.84, initialSpringVelocity: 0.25,
                               options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                    apply(0)
                }, completion: { _ in
                    self.resetPlayerCard()
                    self.applyHomeBackdrop(0)
                })
            }
        default:
            break
        }
    }

    /// 左边缘右滑返回：播放页整体跟手右移并出现圆角，下面的首页同时从缩小、变暗恢复；
    /// 松手超过 1/3 宽度或速度够快就滑出关闭，否则弹回。
    @objc private func edgeBackPanned(_ g: UIScreenEdgePanGestureRecognizer) {
        let w = max(1, view.bounds.width)
        let tx = max(0, g.translation(in: view).x)
        let p = min(1, tx / w)
        func apply(_ value: CGFloat) {
            let p = min(1, max(0, value))
            view.transform = CGAffineTransform(translationX: w * p, y: 0)
            view.layer.cornerRadius = 38 * min(1, p * 3)
            // 拖动时左侧投出一道柔和阴影，层次更像一张被推开的卡片
            view.layer.shadowColor = UIColor.black.cgColor
            view.layer.shadowOpacity = Float(0.28 * p)
            view.layer.shadowRadius = 22
            view.layer.shadowOffset = CGSize(width: -8, height: 0)
            applyHomeBackdrop(p)
        }
        switch g.state {
        case .began:
            view.layer.cornerCurve = .continuous
            view.layer.masksToBounds = true
            apply(0)
        case .changed:
            apply(p)
        case .ended, .cancelled:
            let vx = g.velocity(in: view).x
            // 把速度折算成一点额外进度，轻快一划也能关掉
            let projected = p + (vx / w) * 0.22
            if g.state == .ended && (projected > 0.34 || vx > 1000) {
                let duration = 0.22 * Double(max(0.35, 1 - p)) + 0.1
                UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .allowUserInteraction], animations: {
                    apply(1)
                }, completion: { _ in
                    self.dismiss(animated: false) {
                        self.resetPlayerCard()
                        self.resetHomeBackdrop()
                        self.onClosed?()
                    }
                })
            } else {
                UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.84, initialSpringVelocity: 0.2,
                               options: [.allowUserInteraction, .beginFromCurrentState], animations: {
                    apply(0)
                }, completion: { _ in
                    self.resetPlayerCard()
                    self.applyHomeBackdrop(0)
                })
            }
        default:
            break
        }
    }
}

// MARK: - 播放页转场动画

/// 首页迷你播放器 → 播放页（类 Apple Music 的展开动画）：
/// 迷你播放器所在位置先长出一张深色圆角卡片并展开到整屏，迷你封面同时飞到播放页封面位置，
/// 随后播放页内容（标题、控制、模糊背景）淡入显示；首页在后面轻微缩小压暗。
/// 关闭时反向缩小收回，首页恢复。下拉返回是跟手交互，由播放页自己的手势驱动。
final class PlayerTransitionAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    let isPresenting: Bool
    let sourceFrame: CGRect
    let sourceCoverFrame: CGRect
    let sourceCoverImage: UIImage?

    init(isPresenting: Bool, sourceFrame: CGRect = .zero, sourceCoverFrame: CGRect = .zero,
         sourceCoverImage: UIImage? = nil) {
        self.isPresenting = isPresenting
        self.sourceFrame = sourceFrame
        self.sourceCoverFrame = sourceCoverFrame
        self.sourceCoverImage = sourceCoverImage
        super.init()
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        isPresenting ? 0.64 : 0.46
    }

    func animateTransition(using ctx: UIViewControllerContextTransitioning) {
        let container = ctx.containerView
        if isPresenting {
            guard let toVC = ctx.viewController(forKey: .to),
                  let fromVC = ctx.viewController(forKey: .from),
                  let toView = ctx.view(forKey: .to) else {
                ctx.completeTransition(false)
                return
            }
            let player = toVC as? PlayerViewController
            var finalFrame = ctx.finalFrame(for: toVC)
            if finalFrame.isEmpty { finalFrame = container.bounds }
            toView.frame = finalFrame
            toView.layoutIfNeeded()

            let home = fromVC.view
            home?.layer.removeAllAnimations()
            home?.transform = .identity
            home?.alpha = 1

            // 来源帧：首页迷你播放器；兜底放在屏幕底部
            var src = sourceFrame
            if src.isEmpty || src.width < 10 {
                src = CGRect(x: finalFrame.midX - 170, y: finalFrame.maxY - 110, width: 340, height: 62)
            }
            let srcCorner: CGFloat = 24

            // 展开卡片：铺上与播放页一致的模糊封面背景，从迷你播放器尺寸长成整屏
            let morph = UIView(frame: src)
            morph.backgroundColor = .darkBase
            morph.layer.cornerRadius = srcCorner
            morph.layer.cornerCurve = .continuous
            morph.layer.masksToBounds = true
            let backdrop = player?.transitionBackdropImage
            if let bg = backdrop ?? sourceCoverImage {
                let bgView = UIImageView(image: bg)
                bgView.contentMode = .scaleAspectFill
                bgView.clipsToBounds = true
                bgView.frame = morph.bounds
                bgView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                morph.addSubview(bgView)
                let dim = UIView(frame: morph.bounds)
                dim.backgroundColor = UIColor(white: 0, alpha: backdrop == nil ? 0.42 : 0.16)
                dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                morph.addSubview(dim)
            }
            container.addSubview(morph)

            // 真实播放页叠在卡片上方：轻微放大着淡入，在展开中后段接管画面
            toView.alpha = 0
            toView.transform = CGAffineTransform(scaleX: 0.985, y: 0.985)
            toView.layer.cornerRadius = 0
            toView.layer.masksToBounds = false
            container.addSubview(toView)
            toView.layoutIfNeeded()

            // 封面延续：迷你封面用同一段弹簧飞到播放页封面位置
            var targetCover = player?.transitionCoverRect(in: container) ?? .zero
            if targetCover.isEmpty {
                let side = max(80, min(finalFrame.width - 48, finalFrame.height * 0.34))
                targetCover = CGRect(x: (finalFrame.width - side) / 2,
                                     y: finalFrame.height * 0.2,
                                     width: side, height: side)
            }
            var coverSnap: UIImageView?
            if let img = sourceCoverImage {
                // 先隐藏真实封面，避免飞行封面与真实封面在淡入时叠出重影
                player?.setTransitionCoverHidden(true)
                let iv = UIImageView(image: img)
                iv.contentMode = .scaleAspectFill
                iv.clipsToBounds = true
                let startCover = (sourceCoverFrame.isEmpty || sourceCoverFrame.width < 2)
                    ? CGRect(x: src.minX + 8, y: src.midY - 23, width: 46, height: 46)
                    : sourceCoverFrame
                iv.frame = startCover
                iv.layer.cornerRadius = startCover.width * 13.0 / 46.0
                iv.layer.cornerCurve = .continuous
                container.addSubview(iv)
                coverSnap = iv
            }

            // 卡片展开：弹簧从迷你播放器长到整屏，首页同步后退缩小并压暗
            let cardSpring = UIViewPropertyAnimator(duration: 0.58, dampingRatio: 0.86) {
                morph.frame = finalFrame
                home?.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
                home?.alpha = 0.86
            }
            cardSpring.startAnimation()

            // 圆角从 24 收拢到 0，与卡片展开同段缓动
            let radiusAnim = CABasicAnimation(keyPath: "cornerRadius")
            radiusAnim.fromValue = srcCorner
            radiusAnim.toValue = 0
            radiusAnim.duration = 0.54
            radiusAnim.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            morph.layer.add(radiusAnim, forKey: "morphRadius")
            morph.layer.cornerRadius = 0

            if let cs = coverSnap {
                UIView.animate(withDuration: 0.56, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0.35,
                               options: [.allowUserInteraction, .beginFromCurrentState]) {
                    cs.frame = targetCover
                    cs.layer.cornerRadius = targetCover.width * 0.075
                }
            }

            // 播放页内容在中后段淡入接管（背景同图，衔接不闪）
            UIView.animate(withDuration: 0.34, delay: 0.16, options: [.curveEaseOut, .allowUserInteraction]) {
                toView.alpha = 1
                toView.transform = .identity
            }

            cardSpring.addCompletion { _ in
                morph.removeFromSuperview()
                coverSnap?.removeFromSuperview()
                player?.setTransitionCoverHidden(false)
                toView.alpha = 1
                toView.transform = .identity
                toView.layer.cornerRadius = 0
                toView.layer.masksToBounds = false
                if ctx.transitionWasCancelled {
                    home?.transform = .identity
                    home?.alpha = 1
                }
                ctx.completeTransition(!ctx.transitionWasCancelled)
            }
        } else {
            guard let fromVC = ctx.viewController(forKey: .from),
                  let fromView = ctx.view(forKey: .from) else {
                ctx.completeTransition(false)
                return
            }
            (fromVC as? PlayerViewController)?.setTransitionCoverHidden(false)
            let home = ctx.view(forKey: .to) ?? fromVC.presentingViewController?.view
            if let h = home, h.superview == nil {
                container.insertSubview(h, belowSubview: fromView)
            }
            // 从干净的整屏状态开始收起（防御上次手势可能留下的变换）
            fromView.layer.removeAllAnimations()
            fromView.layer.cornerCurve = .continuous
            fromView.layer.cornerRadius = 0
            fromView.layer.masksToBounds = false
            fromView.transform = .identity
            fromView.alpha = 1
            if let h = home {
                h.layer.removeAllAnimations()
                if h.transform == .identity {
                    h.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
                    h.alpha = 0.86
                }
            }

            let w = max(1, fromView.bounds.width)
            let hgt = max(1, fromView.bounds.height)
            var src = sourceFrame
            if src.isEmpty || src.width < 10 {
                let tw = min(340, w - 28)
                src = CGRect(x: (w - tw) / 2, y: hgt - 98, width: tw, height: 62)
            }
            let scale = max(0.08, min(1, src.width / w))
            let target = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                           tx: src.midX - w * scale / 2, ty: src.midY - hgt * scale / 2)
            let targetRadius = 24 / scale
            fromView.layer.masksToBounds = true
            fromView.layer.cornerRadius = targetRadius
            let radiusAnim = CABasicAnimation(keyPath: "cornerRadius")
            radiusAnim.fromValue = 0
            radiusAnim.toValue = targetRadius
            radiusAnim.duration = 0.44
            radiusAnim.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0, 0.24, 1)
            fromView.layer.add(radiusAnim, forKey: "dismissRadius")

            // 整页缩小收回到迷你播放器位置，首页同步从缩小压暗恢复
            UIView.animate(withDuration: 0.44, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0.15,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                fromView.transform = target
                home?.transform = .identity
                home?.alpha = 1
            } completion: { _ in
                fromView.layer.removeAllAnimations()
                fromView.transform = .identity
                fromView.alpha = 1
                fromView.layer.cornerRadius = 0
                fromView.layer.masksToBounds = false
                home?.transform = .identity
                home?.alpha = 1
                ctx.completeTransition(!ctx.transitionWasCancelled)
            }
            // 收尾轻微淡出，与首页迷你播放器交接
            UIView.animate(withDuration: 0.16, delay: 0.24, options: [.curveEaseIn, .allowUserInteraction]) {
                fromView.alpha = 0
            }
        }
    }
}

extension PlayerViewController: UIViewControllerTransitioningDelegate {
    func animationController(forPresented presented: UIViewController, presenting: UIViewController,
                             source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        PlayerTransitionAnimator(isPresenting: true,
                                 sourceFrame: transitionSourceFrame,
                                 sourceCoverFrame: transitionSourceCoverFrame,
                                 sourceCoverImage: transitionSourceCoverImage)
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        PlayerTransitionAnimator(isPresenting: false,
                                 sourceFrame: transitionSourceFrame,
                                 sourceCoverFrame: transitionSourceCoverFrame,
                                 sourceCoverImage: transitionSourceCoverImage)
    }
}

private extension Array {
    subscript(safeIndex index: Int) -> Element? {
        if index >= 0 && index < count { return self[index] }
        return nil
    }
}

/// 取封面平均色，用来给播放页做氛围渐变。
private let mkColorContext = CIContext(options: nil)
private func mkAverageColor(of image: UIImage) -> UIColor? {
    guard let cg = image.cgImage else { return nil }
    let ci = CIImage(cgImage: cg)
    guard let filter = CIFilter(name: "CIAreaAverage",
                                parameters: [kCIInputImageKey: ci,
                                             kCIInputExtentKey: CIVector(cgRect: ci.extent)]),
          let output = filter.outputImage else { return nil }
    var pixel = [UInt8](repeating: 0, count: 4)
    mkColorContext.render(output, toBitmap: &pixel, rowBytes: 4,
                          bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                          format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    return UIColor(red: CGFloat(pixel[0]) / 255.0,
                   green: CGFloat(pixel[1]) / 255.0,
                   blue: CGFloat(pixel[2]) / 255.0,
                   alpha: 1)
}
