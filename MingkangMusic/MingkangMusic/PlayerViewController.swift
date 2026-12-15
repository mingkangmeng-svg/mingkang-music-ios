import UIKit

// MARK: - small custom views

final class DotsView: UIView {
    var page = 0 { didSet { setNeedsLayout() } }
    private let d0 = UIView()
    private let d1 = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        for d in [d0, d1] {
            d.backgroundColor = UIColor.white.withAlphaComponent(0.45)
            d.layer.cornerRadius = 3
            addSubview(d)
        }
        d0.backgroundColor = .white
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h: CGFloat = 6
        let y = (bounds.height - h) / 2
        let w0: CGFloat = page == 0 ? 18 : 6
        let w1: CGFloat = page == 1 ? 18 : 6
        let total = w0 + 6 + w1
        let x0 = (bounds.width - total) / 2
        d0.frame = CGRect(x: x0, y: y, width: w0, height: h)
        d1.frame = CGRect(x: x0 + w0 + 6, y: y, width: w1, height: h)
        d0.backgroundColor = page == 0 ? .white : UIColor.white.withAlphaComponent(0.45)
        d1.backgroundColor = page == 1 ? .white : UIColor.white.withAlphaComponent(0.45)
    }
}

final class SeekControl: UIView {
    var onSeek: ((Double) -> Void)?
    private let track = UIView()
    private let fill = UIView()
    private var progress: Double = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        track.backgroundColor = UIColor.white.withAlphaComponent(0.25)
        track.layer.cornerRadius = 2
        track.isUserInteractionEnabled = false
        addSubview(track)
        fill.backgroundColor = .white
        fill.layer.cornerRadius = 2
        fill.isUserInteractionEnabled = false
        addSubview(fill)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        track.frame = CGRect(x: 0, y: (bounds.height - 4) / 2, width: bounds.width, height: 4)
        fill.frame = CGRect(x: 0, y: (bounds.height - 4) / 2, width: bounds.width * CGFloat(max(0, min(1, progress))), height: 4)
    }

    func setProgress(_ p: Double) {
        progress = p
        let w = bounds.width
        let y = (bounds.height - 4) / 2
        fill.frame = CGRect(x: 0, y: y, width: w * CGFloat(max(0, min(1, p))), height: 4)
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let x = g.location(in: self).x
        let p = Double(max(0, min(bounds.width, x)) / max(bounds.width, 1))
        onSeek?(p)
    }
}

final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradient: CAGradientLayer { layer as! CAGradientLayer }
}

final class LyricLabel: TapLabel {
    var insets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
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
        didSet { if oldValue != text { label.text = text; setNeedsLayout() } }
    }
    var font: UIFont {
        get { label.font }
        set { label.font = newValue; setNeedsLayout() }
    }
    var textColor: UIColor {
        get { label.textColor }
        set { label.textColor = newValue }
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
    var horizontalInset: CGFloat = 24 { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false

        wrap.backgroundColor = UIColor(hex: 0x242430)
        wrap.layer.cornerCurve = .continuous
        wrap.layer.shadowColor = UIColor.black.cgColor
        wrap.layer.shadowOpacity = 0.35
        wrap.layer.shadowRadius = 22
        wrap.layer.shadowOffset = CGSize(width: 0, height: 18)
        addSubview(wrap)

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
    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let shade = GradientView()
    private let closeButton = UIButton(type: .custom)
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
    private let nextButton = UIButton(type: .custom)

    private var lyrics: [LyricLine] = []
    private var lyricLabels: [LyricLabel] = []
    private var lyricIndex = -1
    private var shownSongKey = ""
    private var page = 0
    private var lyricBlankTap: UITapGestureRecognizer!
    private var progressTimer: Timer?
    private var lastTickTime: Double = -1
    private var lastSec = -1
    private var lastDur: Double = -1
    private var lyricLoadToken = 0
    /// 用户手动滑动歌词时暂停自动跟随，松手几秒后再平滑回到当前行
    private var lyricAutoScrollPaused = false
    private var lyricResumeWork: DispatchWorkItem?
    private var edgeBack: UIScreenEdgePanGestureRecognizer!
    /// 播放页关闭后回调（刷新首页迷你播放器等）
    var onClosed: (() -> Void)?

    /// 歌词字体：圆体 + 半粗，比原来的粗黑体柔和；中文自动回落到苹方
    private static let lyricFont: UIFont = {
        let base = UIFont.systemFont(ofSize: 19, weight: .semibold)
        if let d = base.fontDescriptor.withDesign(.rounded) { return UIFont(descriptor: d, size: 19) }
        return base
    }()

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersStatusBarHidden: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: 0x15151A)
        modalPresentationCapturesStatusBarAppearance = true

        bgImageView.contentMode = .scaleAspectFill
        bgImageView.clipsToBounds = true
        view.addSubview(bgImageView)
        blurView.isUserInteractionEnabled = false
        view.addSubview(blurView)
        shade.gradient.colors = [
            UIColor(white: 0, alpha: 0.30).cgColor,
            UIColor(white: 0, alpha: 0.40).cgColor,
            UIColor(white: 0, alpha: 0.70).cgColor,
        ]
        shade.gradient.locations = [0, 0.4, 1]
        shade.isUserInteractionEnabled = false
        view.addSubview(shade)

        closeButton.backgroundColor = UIColor.white.withAlphaComponent(0.2)
        closeButton.layer.cornerRadius = 20
        closeButton.tintColor = .white
        closeButton.setImage(symbolImage("chevron.down", pointSize: 17, weight: .semibold), for: .normal)
        closeButton.addAction(UIAction { [weak self] _ in self?.close() }, for: .touchUpInside)
        view.addSubview(closeButton)
        // 播放页所有按钮统一弹簧按压反馈
        [closeButton, favButton, prevButton, playButton, nextButton].forEach { $0.addSpringPress(scale: 0.88) }

        pager.clipsToBounds = false
        view.addSubview(pager)

        pager.addSubview(coverPage)
        let coverTap = UITapGestureRecognizer(target: self, action: #selector(coverTapped))
        coverPage.addGestureRecognizer(coverTap)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(coverPanned(_:)))
        coverPage.addGestureRecognizer(pan)

        lyricPage.isHidden = true
        lyricPage.clipsToBounds = true
        // 歌词上下边缘渐隐，滚动时不会被硬切掉
        lyricMask.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        lyricMask.locations = [0, 0.1, 0.84, 1]
        lyricPage.layer.mask = lyricMask
        pager.addSubview(lyricPage)
        lyricScroll.showsVerticalScrollIndicator = false
        lyricScroll.alwaysBounceVertical = true
        lyricPage.addSubview(lyricScroll)
        lyricStack.axis = .vertical
        lyricStack.spacing = 0
        lyricStack.alignment = .fill
        lyricScroll.addSubview(lyricStack)
        lyricStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            lyricStack.topAnchor.constraint(equalTo: lyricScroll.contentLayoutGuide.topAnchor),
            lyricStack.bottomAnchor.constraint(equalTo: lyricScroll.contentLayoutGuide.bottomAnchor),
            lyricStack.centerXAnchor.constraint(equalTo: lyricScroll.frameLayoutGuide.centerXAnchor),
            lyricStack.widthAnchor.constraint(equalTo: lyricScroll.frameLayoutGuide.widthAnchor, constant: -20),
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

        view.addSubview(dots)

        nameLabel.font = .systemFont(ofSize: 22, weight: .bold)
        nameLabel.textColor = .white
        view.addSubview(nameLabel)

        artistLabel.font = .systemFont(ofSize: 16)
        artistLabel.textColor = .lyricIdle
        view.addSubview(artistLabel)

        favButton.titleLabel?.font = .systemFont(ofSize: 30)
        favButton.addAction(UIAction { [weak self] _ in self?.toggleFav() }, for: .touchUpInside)
        view.addSubview(favButton)

        seek.onSeek = { [weak self] ratio in
            let d = Player.shared.duration
            if d > 0 { Player.shared.seek(to: d * ratio) }
            self?.lastSec = -1
        }
        view.addSubview(seek)

        for l in [curLabel, allLabel] {
            l.font = .systemFont(ofSize: 12)
            l.textColor = .lyricIdle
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
        playButton.setImage(symbolImage("play.fill", pointSize: 26, weight: .bold), for: .normal)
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
        refreshFromPlayer()
    }

    deinit {
        progressTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        startTimer()
        refreshFromPlayer()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        progressTimer?.invalidate()
        progressTimer = nil
    }

    // MARK: layout

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width
        let h = view.bounds.height
        let safe = view.safeAreaInsets
        bgImageView.frame = view.bounds
        blurView.frame = view.bounds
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
            closeButton.layer.cornerRadius = 19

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
            seek.frame = CGRect(x: col2X, y: seekY - 5, width: col2W, height: 14)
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
        } else {
            // portrait: phone layout
            let padX: CGFloat = 24
            let topPad = max(34, safe.top + 8)
            let bottomPad = max(20, safe.bottom + 8)
            closeButton.frame = CGRect(x: padX, y: topPad, width: 40, height: 40)
            closeButton.layer.cornerRadius = 20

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

            seek.frame = CGRect(x: padX - 5, y: seekY - 5, width: w - padX * 2 + 10, height: 14)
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
            playButton.layer.cornerRadius = 36
        }
        dots.page = page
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
        let song = Player.shared.currentSong
        let key = song?.key ?? ""
        if key != shownSongKey {
            shownSongKey = key
            updateSong(song)
        }
        let playing = Player.shared.isActive
        let img = playing ? symbolImage("pause.fill", pointSize: 26, weight: .bold) : symbolImage("play.fill", pointSize: 26, weight: .bold)
        playButton.setImage(img, for: .normal)
        // 播放时封面弹起、暂停时收缩，用弹簧动画更有液态感
        UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.5,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            // 缩放整张卡片（封面 + 底板 + 阴影一起缩），否则暂停时封面缩小、露出一圈深色底板
            self.coverPage.wrap.transform = playing ? .identity : CGAffineTransform(scaleX: 0.88, y: 0.88)
        }
        if let song = song { refreshFav(song) }
    }

    private func updateSong(_ song: Song?) {
        guard let song = song else { return }
        nameLabel.text = song.name
        artistLabel.text = song.artist.isEmpty ? "未知歌手" : song.artist
        Services.loadCover(for: song, into: coverImage, size: 1024)
        Services.loadCover(for: song, into: bgImageView, size: 300)
        refreshFav(song)
        loadLyrics(for: song)
        lastSec = -1
        lastDur = -1
    }

    private func refreshFav(_ song: Song) {
        let on = Store.shared.isFav(song)
        favButton.setTitle(on ? "♥" : "♡", for: .normal)
        favButton.setTitleColor(on ? .accent : .white, for: .normal)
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
        if lines.isEmpty {
            let empty = UILabel()
            empty.text = emptyText
            empty.font = .systemFont(ofSize: 17)
            empty.textColor = .lyricIdle
            empty.textAlignment = .center
            empty.heightAnchor.constraint(equalToConstant: 120).isActive = true
            lyricStack.addArrangedSubview(empty)
            return
        }
        for (i, line) in lines.enumerated() {
            let l = LyricLabel()
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            para.lineHeightMultiple = 1.08
            para.lineSpacing = 0
            l.attributedText = NSAttributedString(string: line.text, attributes: [
                .font: PlayerViewController.lyricFont,
                .foregroundColor: UIColor.white,
                .paragraphStyle: para,
                .kern: 0.3,
            ])
            l.textAlignment = .center
            l.numberOfLines = 0
            l.lineBreakMode = .byWordWrapping
            l.alpha = 0.42
            l.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
            l.onTap = { [weak self] in
                Player.shared.seek(to: Double(line.ms) / 1000.0)
                Toast.show("已跳到 " + fmtTime(Double(line.ms) / 1000.0))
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

    private func syncLyric(_ time: Double) {
        if lyricLabels.isEmpty { return }
        // 二分查找当前行；每个刷新周期都检查，歌词不再有最多 1 秒的延迟
        let ms = time * 1000 + 60
        var lo = 0, hi = lyrics.count - 1, idx = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if Double(lyrics[mid].ms) <= ms { idx = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        if idx == lyricIndex { return }
        lyricIndex = idx
        let stamp = (idx >= 0 && idx < lyrics.count) ? lyrics[idx].ms : -1
        let apply = {
            for (i, l) in self.lyricLabels.enumerated() {
                let same = stamp >= 0 && i < self.lyrics.count && self.lyrics[i].ms == stamp
                let on = i == idx || same
                l.alpha = on ? 1 : CGFloat(max(0.28, 0.58 - 0.07 * Double(abs(i - idx))))
                l.transform = on ? .identity : CGAffineTransform(scaleX: 0.92, y: 0.92)
            }
        }
        if lyricPage.isHidden || view.window == nil {
            apply()
        } else {
            UIView.animate(withDuration: 0.38, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut],
                           animations: apply)
        }
        if idx >= 0 && idx < lyricLabels.count {
            scrollToLyric(lyricLabels[idx], animated: true)
        }
    }

    private func scrollToLyric(_ target: LyricLabel, animated: Bool) {
        // 用户正在手动滑动（或刚松手在浏览别的段落）时不要抢滚动位置
        if lyricAutoScrollPaused { return }
        lyricStack.layoutIfNeeded()
        let y = target.center.y - lyricScroll.bounds.height * 0.36
        let minY = -lyricScroll.contentInset.top
        let maxY = max(minY, lyricScroll.contentSize.height - lyricScroll.bounds.height + lyricScroll.contentInset.bottom)
        let clamped = min(max(minY, y), maxY)
        // 动画进行中 contentOffset 已是终点，真实位置要看 presentation 层
        let cur = lyricScroll.layer.presentation()?.bounds.origin.y ?? lyricScroll.contentOffset.y
        if abs(cur - clamped) < 0.5 { return }
        if animated && !lyricPage.isHidden && view.window != nil {
            UIView.animate(withDuration: 0.55, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseInOut]) {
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0, execute: work)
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
        progressTimer?.invalidate()
        lastSec = -1
        lastDur = -1
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        progressTimer = t
        tick()
    }

    private func tick() {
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
        page = n
        let showCover = n == 0
        if animated {
            UIView.transition(with: pager, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.coverPage.isHidden = !showCover
                self.lyricPage.isHidden = showCover
            }
        } else {
            coverPage.isHidden = !showCover
            lyricPage.isHidden = showCover
        }
        UIView.animate(withDuration: 0.28) { self.dots.page = n }
        if n == 1 { resumeLyricAutoScroll(animated: true) }
    }

    @objc private func coverTapped() { showPage(1) }
    @objc private func lyricBlankTapped() { showPage(0) }
    @objc private func swipedLeft() { if page == 0 { showPage(1) } }
    @objc private func swipedRight() { if page == 1 { showPage(0) } }

    @objc private func coverPanned(_ g: UIPanGestureRecognizer) {
        let translation = g.translation(in: view)
        switch g.state {
        case .changed:
            if translation.y > 0 {
                view.transform = CGAffineTransform(translationX: 0, y: translation.y)
                view.alpha = 1 - min(0.45, translation.y / (view.bounds.height * 1.2))
            }
        case .ended, .cancelled:
            let dy = translation.y
            let vy = g.velocity(in: view).y
            if (dy > 120 || vy > 900) && g.state == .ended {
                // 顺着手势继续滑出屏幕再关闭，不再先弹回原位导致闪一下
                let h = view.bounds.height
                UIView.animate(withDuration: 0.26, delay: 0, options: [.curveEaseIn], animations: {
                    self.view.transform = CGAffineTransform(translationX: 0, y: h)
                    self.view.alpha = 0.6
                }, completion: { _ in
                    self.dismiss(animated: false) {
                        self.view.transform = .identity
                        self.view.alpha = 1
                        self.onClosed?()
                    }
                })
            } else {
                UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut]) {
                    self.view.transform = .identity
                    self.view.alpha = 1
                }
            }
        default:
            break
        }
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

    /// 左边缘右滑返回：播放页整体跟手右移并出现圆角，下面的首页同时从缩小、变暗恢复；
    /// 松手超过 1/3 宽度或速度够快就滑出关闭，否则弹回。
    @objc private func edgeBackPanned(_ g: UIScreenEdgePanGestureRecognizer) {
        let w = max(1, view.bounds.width)
        let tx = max(0, g.translation(in: view).x)
        let p = min(1, tx / w)
        let back = presentingViewController?.view
        func apply(_ progress: CGFloat) {
            view.transform = CGAffineTransform(translationX: w * progress, y: 0)
            view.layer.cornerRadius = 38 * min(1, progress * 3)
            let s = 0.93 + 0.07 * progress
            back?.transform = CGAffineTransform(scaleX: s, y: s)
            back?.alpha = 0.55 + 0.45 * progress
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
            if g.state == .ended && (p > 0.33 || vx > 650) {
                UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseOut], animations: {
                    apply(1)
                }, completion: { _ in
                    self.dismiss(animated: false) {
                        self.view.transform = .identity
                        self.view.layer.cornerRadius = 0
                        self.view.layer.masksToBounds = false
                        back?.transform = .identity
                        back?.alpha = 1
                        self.onClosed?()
                    }
                })
            } else {
                UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0,
                               options: [.allowUserInteraction], animations: {
                    apply(0)
                }, completion: { _ in
                    self.view.layer.cornerRadius = 0
                    self.view.layer.masksToBounds = false
                    back?.transform = .identity
                    back?.alpha = 1
                })
            }
        default:
            break
        }
    }
}

private extension Array {
    subscript(safeIndex index: Int) -> Element? {
        if index >= 0 && index < count { return self[index] }
        return nil
    }
}
