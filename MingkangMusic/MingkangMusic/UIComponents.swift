import UIKit
import CoreImage.CIFilterBuiltins

// MARK: - small helpers

final class InsetLabel: UILabel {
    var insets = UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6)
    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + insets.left + insets.right, height: s.height + insets.top + insets.bottom)
    }
}

func makeQRImage(_ text: String, size: CGFloat) -> UIImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(text.utf8)
    filter.correctionLevel = "M"
    guard let output = filter.outputImage else { return nil }
    let scale = size / max(output.extent.width, 1)
    let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let ctx = CIContext()
    guard let cg = ctx.createCGImage(transformed, from: transformed.extent) else { return nil }
    return UIImage(cgImage: cg)
}

/// White rounded card that stacks rows vertically, with inset dividers.
final class CardStack: UIStackView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        spacing = 0
        backgroundColor = .card
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.borderColor = UIColor(hex: 0x000000, alpha: 0.06).cgColor
        layer.masksToBounds = true
    }
    required init(coder: NSCoder) { fatalError("init(coder:)") }
    func addDivider(inset: CGFloat = 14) {
        addArrangedSubview(mkDivider(inset: inset))
    }
}

final class SectionLabel: UIView {
    private let dot = UIView()
    private let label = UILabel()

    init(_ text: String) {
        super.init(frame: .zero)
        dot.backgroundColor = .accent
        dot.layer.cornerRadius = 3
        dot.layer.cornerCurve = .continuous
        dot.layer.shadowColor = UIColor.accent.cgColor
        dot.layer.shadowOpacity = 0.22
        dot.layer.shadowRadius = 3
        dot.layer.shadowOffset = .zero
        addSubview(dot)
        label.text = text
        label.font = .systemFont(ofSize: 13, weight: .bold)
        label.textColor = .sub
        addSubview(label)
        heightAnchor.constraint(equalToConstant: 34).isActive = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let h = bounds.height
        dot.frame = CGRect(x: 0, y: h - 14, width: 6, height: 6)
        label.frame = CGRect(x: 14, y: h - 21, width: max(0, bounds.width - 14), height: 18)
    }
}

// MARK: - pressable card / state views

/// 可点击卡片：按下轻微缩小并变淡，松手弹簧回弹。
final class TapCardControl: UIControl {
    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            if isHighlighted {
                UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
                    self.transform = CGAffineTransform(scaleX: 0.975, y: 0.975)
                    self.alpha = 0.88
                }
            } else {
                UIView.animate(withDuration: 0.36, delay: 0, usingSpringWithDamping: 0.68,
                               initialSpringVelocity: 0.5, options: [.allowUserInteraction, .beginFromCurrentState]) {
                    self.transform = .identity
                    self.alpha = 1
                }
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if layer.shadowOpacity > 0 {
            layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
        }
    }
}

/// 「加载中」占位：旋转指示器 + 文案。
final class LoadingStateView: UIView {
    init(text: String) {
        super.init(frame: .zero)
        let spin = UIActivityIndicatorView(style: .medium)
        spin.color = .accent
        spin.startAnimating()
        let l = mkLabel(text, size: 14, color: .sub, lines: 0)
        l.textAlignment = .center
        let st = UIStackView(arrangedSubviews: [spin, l])
        st.axis = .vertical
        st.alignment = .center
        st.spacing = 12
        st.translatesAutoresizingMaskIntoConstraints = false
        addSubview(st)
        NSLayoutConstraint.activate([
            st.centerXAnchor.constraint(equalTo: centerXAnchor),
            st.topAnchor.constraint(equalTo: topAnchor, constant: 44),
            st.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -44),
            st.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
            st.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
}

/// 空状态 / 提示占位：圆形图标底 + 居中说明。
final class EmptyStateView: UIView {
    init(symbol: String = "music.note.list", text: String) {
        super.init(frame: .zero)
        let iconWrap = UIView()
        iconWrap.backgroundColor = .soft
        iconWrap.layer.cornerRadius = 28
        iconWrap.layer.cornerCurve = .continuous
        iconWrap.translatesAutoresizingMaskIntoConstraints = false
        let icon = UIImageView(image: symbolImage(symbol, pointSize: 22, weight: .semibold))
        icon.tintColor = UIColor(hex: 0xB4B4B4)
        icon.contentMode = .center
        icon.translatesAutoresizingMaskIntoConstraints = false
        iconWrap.addSubview(icon)
        NSLayoutConstraint.activate([
            iconWrap.widthAnchor.constraint(equalToConstant: 56),
            iconWrap.heightAnchor.constraint(equalToConstant: 56),
            icon.centerXAnchor.constraint(equalTo: iconWrap.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: iconWrap.centerYAnchor),
        ])
        let l = mkLabel(text, size: 14, color: .sub, lines: 0)
        l.textAlignment = .center
        let st = UIStackView(arrangedSubviews: [iconWrap, l])
        st.axis = .vertical
        st.alignment = .center
        st.spacing = 14
        st.translatesAutoresizingMaskIntoConstraints = false
        addSubview(st)
        NSLayoutConstraint.activate([
            st.centerXAnchor.constraint(equalTo: centerXAnchor),
            st.topAnchor.constraint(equalTo: topAnchor, constant: 40),
            st.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -40),
            st.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
            st.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
}

/// 歌曲封面右下角的小跳动条：当前歌曲正在播放时显示。
final class PlayingBarsView: UIView {
    private var bars: [CALayer] = []
    private var running = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(hex: 0x000000, alpha: 0.58)
        layer.cornerRadius = 9
        layer.cornerCurve = .continuous
        isUserInteractionEnabled = false
        for _ in 0..<3 {
            let l = CALayer()
            l.backgroundColor = UIColor.white.cgColor
            l.cornerRadius = 1.25
            layer.addSublayer(l)
            bars.append(l)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        let bw: CGFloat = 2.5, gap: CGFloat = 2
        let total = bw * 3 + gap * 2
        let x0 = (w - total) / 2
        for (i, b) in bars.enumerated() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            b.frame = CGRect(x: x0 + CGFloat(i) * (bw + gap), y: h * 0.26, width: bw, height: h * 0.48)
            CATransaction.commit()
        }
    }

    func setAnimating(_ on: Bool) {
        guard on != running else { return }
        running = on
        if on {
            for (i, b) in bars.enumerated() {
                let a = CABasicAnimation(keyPath: "transform.scale.y")
                a.fromValue = 0.35
                a.toValue = 1.0
                a.duration = 0.42 + Double(i) * 0.13
                a.beginTime = CACurrentMediaTime() + Double(i) * 0.08
                a.autoreverses = true
                a.repeatCount = .infinity
                a.capFrameRate()
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                b.add(a, forKey: "eq")
            }
        } else {
            bars.forEach { $0.removeAllAnimations() }
        }
    }
}

// MARK: - song row

final class SongRowView: UIView, UIGestureRecognizerDelegate {
    struct Options {
        var showDownload: Bool = true
        var showFav: Bool = true
        var showMore: Bool = false
        var showChevron: Bool = false
        var regularName: Bool = false
    }
    enum DownloadState: Equatable { case normal, busy, done }

    private(set) var song: Song
    let options: Options
    var onTap: (() -> Void)?
    var onDownload: (() -> Void)?
    var onFav: (() -> Void)?
    var onMore: (() -> Void)?

    private let highlight = UIView()
    private let cover = UIImageView()
    private let playingBars = PlayingBarsView()
    private let nameLabel = UILabel()
    private let subLabel = UILabel()
    private let dlButton = UIButton(type: .custom)
    private let dlSpinner = UIActivityIndicatorView(style: .medium)
    private let favButton = UIButton(type: .custom)
    private let moreButton = UIButton(type: .custom)
    private let chevLabel = UILabel()
    private(set) var downloadState: DownloadState = .normal
    private var coverLoaded = false
    private var coverRequest = 0
    var hasLoadedCover: Bool { coverLoaded }

    init(song: Song, options: Options = Options()) {
        self.song = song
        self.options = options
        super.init(frame: .zero)
        backgroundColor = .clear

        highlight.backgroundColor = UIColor(hex: 0x000000, alpha: 0.045)
        highlight.alpha = 0
        highlight.isUserInteractionEnabled = false
        addSubview(highlight)

        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 10
        cover.layer.cornerCurve = .continuous
        cover.backgroundColor = .line
        cover.isUserInteractionEnabled = false
        addSubview(cover)

        playingBars.isHidden = true
        addSubview(playingBars)

        nameLabel.text = song.name
        nameLabel.font = .systemFont(ofSize: 16, weight: options.regularName ? .regular : .bold)
        nameLabel.textColor = .ink
        nameLabel.lineBreakMode = .byTruncatingTail
        addSubview(nameLabel)

        subLabel.text = song.subtitle
        subLabel.font = .systemFont(ofSize: 12, weight: .regular)
        subLabel.textColor = .sub
        subLabel.lineBreakMode = .byTruncatingTail
        addSubview(subLabel)

        if options.showDownload {
            dlButton.backgroundColor = .soft
            dlButton.layer.cornerRadius = 15
            dlButton.layer.cornerCurve = .continuous
            dlButton.addAction(UIAction { [weak self] _ in
                Haptic.light()
                self?.onDownload?()
            }, for: .touchUpInside)
            dlSpinner.color = .sub
            dlSpinner.transform = CGAffineTransform(scaleX: 0.55, y: 0.55)
            dlSpinner.hidesWhenStopped = true
            dlButton.addSubview(dlSpinner)
            addSubview(dlButton)
        }
        if options.showFav {
            favButton.titleLabel?.font = .systemFont(ofSize: 20)
            favButton.setTitle(Store.shared.isFav(song) ? "♥" : "♡", for: .normal)
            favButton.setTitleColor(Store.shared.isFav(song) ? .favOn : .faint, for: .normal)
            favButton.addAction(UIAction { [weak self] _ in self?.onFav?() }, for: .touchUpInside)
            addSubview(favButton)
        }
        if options.showMore {
            moreButton.setTitle("•••", for: .normal)
            moreButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
            moreButton.setTitleColor(.ink, for: .normal)
            moreButton.addAction(UIAction { [weak self] _ in self?.onMore?() }, for: .touchUpInside)
            addSubview(moreButton)
        }
        if options.showChevron {
            chevLabel.text = "›"
            chevLabel.font = .systemFont(ofSize: 22, weight: .regular)
            chevLabel.textColor = .faint
            chevLabel.textAlignment = .center
            addSubview(chevLabel)
        }

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.delegate = self
        addGestureRecognizer(tap)
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe))
        swipe.direction = .right
        addGestureRecognizer(swipe)

        setDownloadState(Store.shared.isDownloaded(song) ? .done : .normal)
        NotificationCenter.default.addObserver(self, selector: #selector(playerStateChanged), name: .playerState, object: nil)
        refreshPlayingState()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: 76)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        highlight.frame = bounds
        cover.frame = CGRect(x: 10, y: (h - 56) / 2, width: 56, height: 56)
        playingBars.frame = CGRect(x: cover.frame.maxX - 21, y: cover.frame.maxY - 21, width: 17, height: 17)

        var rx = w - 10
        if options.showChevron {
            chevLabel.frame = CGRect(x: rx - 18, y: 0, width: 18, height: h)
            rx -= 22
        }
        if options.showMore {
            moreButton.frame = CGRect(x: rx - 28, y: 0, width: 28, height: h)
            rx -= 28
        }
        if options.showFav {
            favButton.frame = CGRect(x: rx - 34, y: 0, width: 34, height: h)
            rx -= 34
        }
        if options.showDownload {
            dlButton.frame = CGRect(x: rx - 38, y: (h - 34) / 2, width: 34, height: 34)
            dlSpinner.center = CGPoint(x: dlButton.bounds.midX, y: dlButton.bounds.midY)
            rx -= 38
        }
        let colX: CGFloat = 78
        let colW = max(0, rx - 4 - colX)
        nameLabel.frame = CGRect(x: colX, y: 13, width: colW, height: 21)
        subLabel.frame = CGRect(x: colX, y: 36, width: colW, height: 16)
    }

    @objc private func handleTap() {
        // 封面轻弹一下，给点击一点回应
        let a = CAKeyframeAnimation(keyPath: "transform.scale")
        a.values = [1, 0.9, 1.03, 1]
        a.keyTimes = [0, 0.25, 0.65, 1]
        a.duration = 0.34
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        cover.layer.add(a, forKey: "tap")
        onTap?()
    }
    @objc private func handleSwipe() {
        if options.showDownload && downloadState == .normal { onDownload?() }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.highlight.alpha = 1
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        UIView.animate(withDuration: 0.28, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.highlight.alpha = 0
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.highlight.alpha = 0
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var v = touch.view
        while let cur = v {
            if cur is UIControl { return false }
            if cur === self { break }
            v = cur.superview
        }
        return true
    }

    @objc private func playerStateChanged() {
        refreshPlayingState()
    }

    private func refreshPlayingState() {
        // 锁屏 / 后台时不驱动隐藏列表里的播放动画，回到前台由 .playerState 统一刷新
        guard UIApplication.shared.applicationState == .active else { return }
        guard let cur = Player.shared.currentSong else {
            playingBars.isHidden = true
            playingBars.setAnimating(false)
            return
        }
        let isCurrent = cur.key == song.key
        playingBars.isHidden = !isCurrent
        playingBars.setAnimating(isCurrent && Player.shared.isActive)
    }

    func setDownloadState(_ state: DownloadState) {
        let changed = state != downloadState
        downloadState = state
        let apply = {
            switch state {
            case .normal:
                self.dlSpinner.stopAnimating()
                self.dlButton.setImage(symbolImage("arrow.down", pointSize: 13, weight: .bold), for: .normal)
                self.dlButton.setTitle(nil, for: .normal)
                self.dlButton.tintColor = .sub
            case .busy:
                self.dlButton.setImage(nil, for: .normal)
                self.dlButton.setTitle(nil, for: .normal)
                self.dlButton.tintColor = .sub
                self.dlSpinner.startAnimating()
            case .done:
                self.dlSpinner.stopAnimating()
                self.dlButton.setImage(symbolImage("checkmark", pointSize: 13, weight: .bold), for: .normal)
                self.dlButton.setTitle(nil, for: .normal)
                self.dlButton.tintColor = .ink
            }
        }
        if changed && window != nil {
            UIView.transition(with: dlButton, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction],
                              animations: apply)
            if state == .done {
                let a = CAKeyframeAnimation(keyPath: "transform.scale")
                a.values = [1, 1.32, 0.92, 1.06, 1]
                a.keyTimes = [0, 0.25, 0.5, 0.75, 1]
                a.duration = 0.42
                dlButton.layer.add(a, forKey: "pop")
            }
        } else {
            apply()
        }
    }

    func refreshFav(animated: Bool = true) {
        let on = Store.shared.isFav(song)
        favButton.setTitle(on ? "♥" : "♡", for: .normal)
        favButton.setTitleColor(on ? .favOn : .faint, for: .normal)
        guard animated else { return }
        let a = CAKeyframeAnimation(keyPath: "transform.scale")
        a.values = on ? [1, 1.38, 0.88, 1.1, 1] : [1, 0.82, 1.06, 1]
        a.keyTimes = on ? [0, 0.25, 0.5, 0.75, 1] : [0, 0.4, 0.75, 1]
        a.duration = 0.42
        favButton.layer.add(a, forKey: "pop")
    }

    /// 列表复用：把卡片重新绑定到另一首歌（外层会同时重设点击 / 收藏 / 下载闭包）
    func rebind(song newSong: Song) {
        guard self.song.key != newSong.key || self.song.pic != newSong.pic else { return }
        song = newSong
        nameLabel.text = newSong.name
        subLabel.text = newSong.subtitle
        coverLoaded = false
        coverRequest += 1
        ImageLoader.shared.cancelLoad(for: cover)
        cover.layer.removeAllAnimations()
        cover.loadKey = nil
        UIView.performWithoutAnimation { cover.image = nil }
        setDownloadState(Store.shared.isDownloaded(newSong) ? .done : .normal)
        refreshFav(animated: false)
        refreshPlayingState()
    }

    func refreshDownload() {
        if Store.shared.isDownloaded(song) { setDownloadState(.done) }
    }

    /// 封面延迟到即将进入可视区域时再加载，长列表首屏不再一次性解码 / 请求几十张图。
    /// 加载失败（弱网、接口临时失效）时清掉已加载标记，允许滚动停止 / 刷新时自动重试，不会永久留白。
    func loadCoverIfNeeded(force: Bool = false) {
        if force { coverLoaded = false }
        guard !coverLoaded else { return }
        coverLoaded = true
        coverRequest += 1
        let stamp = coverRequest
        Services.loadCover(for: song, into: cover, size: 120) { [weak self] ok in
            guard let self = self, !ok, self.coverRequest == stamp else { return }
            self.coverLoaded = false
        }
    }
}

/// 列表卡片容器：白底圆角包住 SongRowView，配合 SongListView 复用卡片。
final class SongCardView: UIView {
    let row: SongRowView

    init(row: SongRowView) {
        self.row = row
        super.init(frame: .zero)
        backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.96)
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor(hex: 0x000000, alpha: 0.05).cgColor
        layer.masksToBounds = true
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
}

// MARK: - entry row (mine tab)

final class EntryRowView: UIView {
    var onTap: (() -> Void)?
    private let highlight = UIView()
    private let iconBox = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private let chev = UIImageView()

    init(title: String, sub: String, symbol: String = "music.note", tint: UIColor = .accent) {
        super.init(frame: .zero)
        backgroundColor = .clear
        highlight.backgroundColor = UIColor(hex: 0x000000, alpha: 0.045)
        highlight.alpha = 0
        highlight.isUserInteractionEnabled = false
        addSubview(highlight)

        iconBox.backgroundColor = tint.withAlphaComponent(0.12)
        iconBox.layer.cornerRadius = 13
        iconBox.layer.cornerCurve = .continuous
        addSubview(iconBox)
        iconView.image = symbolImage(symbol, pointSize: 18, weight: .semibold)
        iconView.tintColor = tint
        iconView.contentMode = .center
        iconBox.addSubview(iconView)

        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        titleLabel.textColor = .inkStrong
        addSubview(titleLabel)
        subLabel.text = sub
        subLabel.font = .systemFont(ofSize: 12)
        subLabel.textColor = .sub
        addSubview(subLabel)
        chev.image = symbolImage("chevron.right", pointSize: 14, weight: .semibold)
        chev.tintColor = .faint
        chev.contentMode = .center
        addSubview(chev)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 74) }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        highlight.frame = bounds
        iconBox.frame = CGRect(x: 14, y: (h - 46) / 2, width: 46, height: 46)
        iconView.frame = iconBox.bounds
        titleLabel.frame = CGRect(x: 72, y: 14, width: w - 72 - 40, height: 22)
        subLabel.frame = CGRect(x: 72, y: 37, width: w - 72 - 40, height: 16)
        chev.frame = CGRect(x: w - 38, y: 0, width: 24, height: h)
    }
    @objc private func tapped() { onTap?() }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.highlight.alpha = 1
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        UIView.animate(withDuration: 0.28, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.highlight.alpha = 0
        }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.highlight.alpha = 0
        }
    }
}

// MARK: - settings row

final class SettingRowView: UIView {
    var onTap: (() -> Void)?
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private let valueLabel = UILabel()
    private let tickLabel = UILabel()
    private let chevLabel = UILabel()
    private let pillLabel = InsetLabel()
    private let danger: Bool
    private let hasSub: Bool
    private let showChev: Bool
    private let showPill: Bool
    private var pillOn: Bool

    init(title: String, sub: String? = nil, value: String = "", tick: Bool = false, chevron: Bool = false,
         pill: Bool? = nil, danger: Bool = false, onClick: (() -> Void)? = nil) {
        self.danger = danger
        self.hasSub = (sub != nil && !(sub ?? "").isEmpty)
        self.showChev = chevron
        self.showPill = pill != nil
        self.pillOn = pill ?? false
        super.init(frame: .zero)
        backgroundColor = .clear
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 16, weight: .bold)
        titleLabel.textColor = danger ? .accent : .ink
        addSubview(titleLabel)
        if hasSub {
            subLabel.text = sub
            subLabel.font = .systemFont(ofSize: 12)
            subLabel.textColor = .sub
            subLabel.lineBreakMode = .byTruncatingTail
            addSubview(subLabel)
        }
        if !value.isEmpty {
            valueLabel.text = value
            valueLabel.font = .systemFont(ofSize: 13)
            valueLabel.textColor = .sub
            valueLabel.textAlignment = .right
            valueLabel.lineBreakMode = .byTruncatingTail
            addSubview(valueLabel)
        }
        if tick {
            tickLabel.text = "✓"
            tickLabel.font = .systemFont(ofSize: 18, weight: .bold)
            tickLabel.textColor = .accent
            tickLabel.textAlignment = .center
            addSubview(tickLabel)
        }
        if chevron {
            chevLabel.text = "›"
            chevLabel.font = .systemFont(ofSize: 22)
            chevLabel.textColor = .faint
            chevLabel.textAlignment = .center
            addSubview(chevLabel)
        }
        if pill != nil {
            pillLabel.font = .systemFont(ofSize: 12, weight: .bold)
            pillLabel.insets = UIEdgeInsets(top: 5, left: 11, bottom: 5, right: 11)
            pillLabel.layer.cornerRadius = 12
            pillLabel.layer.masksToBounds = true
            addSubview(pillLabel)
            refreshPill()
        }
        // 始终挂手势：音质/播放模式页是先创建行、再给 onTap 赋值，只在 onClick != nil 时挂手势会导致整行点不动
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)
        self.onTap = onClick
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: hasSub ? 62 : 48)
    }

    func setValue(_ text: String) {
        valueLabel.text = text
        setNeedsLayout()
    }
    func setPill(_ on: Bool) {
        pillOn = on
        refreshPill()
    }
    private func refreshPill() {
        pillLabel.text = pillOn ? "已登录" : "未登录"
        pillLabel.textColor = pillOn ? .white : .sub
        pillLabel.backgroundColor = pillOn ? .ink : UIColor(hex: 0xEFEFEF)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        var right = w - 14
        if showChev {
            chevLabel.frame = CGRect(x: right - 12, y: (h - 22) / 2, width: 12, height: 22)
            right -= 18
        }
        if tickLabel.superview != nil {
            tickLabel.frame = CGRect(x: right - 22, y: (h - 22) / 2, width: 22, height: 22)
            right -= 26
        }
        if showPill {
            let s = pillLabel.intrinsicContentSize
            pillLabel.frame = CGRect(x: right - s.width, y: (h - s.height) / 2, width: s.width, height: s.height)
            right -= s.width + 6
        }
        if valueLabel.superview != nil, let vt = valueLabel.text, !vt.isEmpty {
            let maxW = max(30, (right - 14) * 0.55)
            let measure = (vt as NSString).size(withAttributes: [.font: valueLabel.font!])
            let vw = min(maxW, ceil(measure.width))
            valueLabel.frame = CGRect(x: right - vw, y: (h - 18) / 2, width: vw, height: 18)
            right -= vw + 8
        }
        let colX: CGFloat = 14
        let colW = max(0, right - colX - 4)
        if hasSub {
            titleLabel.frame = CGRect(x: colX, y: 11, width: colW, height: 21)
            subLabel.frame = CGRect(x: colX, y: 34, width: colW, height: 16)
        } else {
            titleLabel.frame = CGRect(x: colX, y: (h - 21) / 2, width: colW, height: 21)
        }
    }
    @objc private func tapped() { onTap?() }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        UIView.animate(withDuration: 0.12, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.backgroundColor = UIColor(hex: 0x000000, alpha: 0.04)
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        UIView.animate(withDuration: 0.26, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.backgroundColor = .clear
        }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.backgroundColor = .clear
        }
    }
}

// MARK: - mini player

final class MiniPlayerView: UIView {
    var onOpen: (() -> Void)?
    var onPlay: (() -> Void)?
    var onNext: (() -> Void)?

    private let cover = UIImageView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let playButton = UIButton(type: .custom)
    private let playIcon = AnimatedSymbolView()
    private let nextButton = UIButton(type: .custom)
    private let tapArea = TapView()
    private let glass = GlassBackground(interactive: false, tint: MiniPlayerView.glassTint)

    /// 玻璃底板的染色：iOS 26 的 `UIGlassEffect.tintColor` 是「染在玻璃上的色调」，
    /// 高不透明度会把玻璃整个糊成一块白板、质感全无；系统玻璃本身已足够通透，只给极淡的白色提亮。
    /// 低版本走的是 `contentView` 底色，仍用较实的白色保证文字可读。
    private static var glassTint: UIColor? {
        if #available(iOS 26.0, *) { return UIColor(white: 1, alpha: 0.18) }
        return UIColor(white: 1, alpha: 0.82)
    }

    private var lastPlaying: Bool?
    private var lastKey = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        // 玻璃底板：系统 Liquid Glass
        backgroundColor = .clear
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)
        layer.masksToBounds = false
        // 圆角必须走 GlassBackground.setCornerRadius：iOS 26 的 UIGlassEffect 不认 layer.cornerRadius
        glass.setCornerRadius(24)
        if #unavailable(iOS 26.0) {
            // iOS 26 的玻璃自带边缘高光，再叠一圈 layer 描边只会变成生硬的 1px 线
            glass.layer.borderWidth = 0.5
            glass.layer.borderColor = UIColor(white: 1, alpha: 0.65).cgColor
        }
        glass.isUserInteractionEnabled = false
        addSubview(glass)

        tapArea.onTap = { [weak self] in self?.onOpen?() }
        addSubview(tapArea)

        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 13
        cover.layer.cornerCurve = .continuous
        cover.layer.borderWidth = 0.5
        cover.layer.borderColor = UIColor.ink.withAlphaComponent(0.08).cgColor
        cover.backgroundColor = .line
        cover.isUserInteractionEnabled = false
        addSubview(cover)

        titleLabel.font = .systemFont(ofSize: 15, weight: .bold)
        titleLabel.textColor = .inkStrong
        titleLabel.text = "未播放"
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        artistLabel.font = .systemFont(ofSize: 12)
        artistLabel.textColor = .sub
        artistLabel.text = "点一首歌开始听"
        artistLabel.lineBreakMode = .byTruncatingTail
        artistLabel.isUserInteractionEnabled = false
        addSubview(artistLabel)

        playButton.tintColor = .inkStrong
        playButton.addAction(UIAction { [weak self] _ in
            Haptic.light()
            self?.onPlay?()
        }, for: .touchUpInside)
        addSubview(playButton)
        playIcon.frame = playButton.bounds
        playIcon.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        playIcon.tintColor = .inkStrong
        playButton.addSubview(playIcon)

        nextButton.tintColor = .inkStrong
        nextButton.setImage(symbolImage("forward.end.fill", pointSize: 19, weight: .semibold), for: .normal)
        nextButton.addAction(UIAction { [weak self] _ in
            Haptic.light()
            self?.onNext?()
        }, for: .touchUpInside)
        addSubview(nextButton)
        playButton.addSpringPress(scale: 0.86)
        nextButton.addSpringPress(scale: 0.86)
        playButton.accessibilityLabel = "播放"
        nextButton.accessibilityLabel = "下一首"

        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    /// 转场用：当前迷你播放器显示的封面图与其在指定坐标系里的位置
    var coverImage: UIImage? { cover.image }
    func coverFrame(in view: UIView) -> CGRect {
        cover.convert(cover.bounds, to: view)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
        glass.frame = bounds
        cover.frame = CGRect(x: 8, y: (h - 46) / 2, width: 46, height: 46)
        let nextW: CGFloat = 44
        let playW: CGFloat = 48
        nextButton.frame = CGRect(x: w - 10 - nextW, y: 0, width: nextW, height: h)
        playButton.frame = CGRect(x: w - 10 - nextW - playW, y: 0, width: playW, height: h)
        playIcon.frame = playButton.bounds
        let textX: CGFloat = 66
        let textW = max(0, playButton.frame.minX - textX - 4)
        titleLabel.frame = CGRect(x: textX, y: 12, width: textW, height: 20)
        artistLabel.frame = CGRect(x: textX, y: 33, width: textW, height: 16)
        tapArea.frame = CGRect(x: 0, y: 0, width: playButton.frame.minX, height: h)
    }

    private func setCoverBreathing(_ on: Bool) {
        if on {
            guard cover.layer.animation(forKey: "breath") == nil else { return }
            let a = CABasicAnimation(keyPath: "transform.scale")
            a.fromValue = 1.0
            a.toValue = 1.045
            a.duration = 2.4
            a.autoreverses = true
            a.repeatCount = .infinity
            a.capFrameRate()
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            cover.layer.add(a, forKey: "breath")
        } else {
            cover.layer.removeAnimation(forKey: "breath")
        }
    }

    func refresh() {
        guard let song = Player.shared.currentSong else {
            lastKey = ""
            lastPlaying = nil
            titleLabel.text = "未播放"
            artistLabel.text = "点一首歌开始听"
            cover.image = nil
            playIcon.setSymbol("play.circle.fill", pointSize: 36, weight: .bold, tint: .inkStrong, animated: false)
            playButton.accessibilityLabel = "播放"
            setCoverBreathing(false)
            return
        }
        let playing = Player.shared.isActive
        // 换歌时标题 / 歌手 / 封面各自淡入，不生硬跳变
        if lastKey != song.key {
            let animate = !lastKey.isEmpty
            lastKey = song.key
            let artist = song.artist.isEmpty ? "未知歌手" : song.artist
            if animate {
                crossFadeText(titleLabel, text: song.name)
                crossFadeText(artistLabel, text: artist)
                cover.alpha = 0.15
                UIView.animate(withDuration: 0.3, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                    self.cover.alpha = 1
                }
            } else {
                titleLabel.text = song.name
                artistLabel.text = artist
            }
            Services.loadCover(for: song, into: cover, size: 120)
        }
        let changed = lastPlaying != nil && lastPlaying != playing
        playIcon.setSymbol(playing ? "pause.circle.fill" : "play.circle.fill", pointSize: 36, weight: .bold,
                           tint: .inkStrong, animated: changed)
        playButton.accessibilityLabel = playing ? "暂停" : "播放"
        lastPlaying = playing
        setCoverBreathing(playing)
    }

    /// 文字淡出淡入，同时轻微上浮
    private func crossFadeText(_ label: UILabel, text: String) {
        guard label.text != text else { return }
        UIView.transition(with: label, duration: 0.26, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            label.text = text
        }
        label.alpha = 0.35
        label.transform = CGAffineTransform(translationX: 0, y: 5)
        UIView.animate(withDuration: 0.36, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            label.alpha = 1
            label.transform = .identity
        }
    }
}

// MARK: - tab bar (liquid glass dock: floating pill in portrait, floating rail in landscape)

/// 单个 Dock 按钮：图标在上、文字在下，自己排版（不用已废弃的 imageEdgeInsets）。
final class TabItemButton: UIButton {
    private let iconView = UIImageView()
    private let textLabel = UILabel()
    private var wasOn = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        textLabel.textAlignment = .center
        textLabel.isUserInteractionEnabled = false
        addSubview(iconView)
        addSubview(textLabel)
        // 按压回弹，给一点「液态」手感
        addAction(UIAction { [weak self] _ in self?.pressDown() }, for: .touchDown)
        for e in [UIControl.Event.touchUpInside, .touchUpOutside, .touchCancel] {
            addAction(UIAction { [weak self] _ in self?.pressUp() }, for: e)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func apply(title: String, symbol: String, on: Bool) {
        textLabel.text = title
        textLabel.font = .systemFont(ofSize: 10.5, weight: on ? .bold : .semibold)
        let tint: UIColor = on ? .accent : .sub
        textLabel.textColor = tint
        iconView.tintColor = tint
        let cfg = UIImage.SymbolConfiguration(pointSize: on ? 20 : 19, weight: on ? .semibold : .medium)
        iconView.image = UIImage(systemName: symbol, withConfiguration: cfg)
        if on && !wasOn {
            bounceIcon()
        }
        wasOn = on
        setNeedsLayout()
    }

    private func bounceIcon() {
        iconView.layer.removeAnimation(forKey: "bounce")
        let a = CAKeyframeAnimation(keyPath: "transform.scale")
        a.values = [1, 1.24, 0.9, 1.08, 1]
        a.keyTimes = [0, 0.25, 0.5, 0.75, 1]
        a.duration = 0.46
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        iconView.layer.add(a, forKey: "bounce")
    }

    private func pressDown() {
        UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.iconView.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
            self.textLabel.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
            self.alpha = 0.72
        }
    }
    private func pressUp() {
        UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.6,
                       options: [.allowUserInteraction]) {
            self.iconView.transform = .identity
            self.textLabel.transform = .identity
            self.alpha = 1
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        let iconSide: CGFloat = 24
        let labelH: CGFloat = 13
        let gap: CGFloat = 3
        let top = (h - (iconSide + gap + labelH)) / 2
        iconView.frame = CGRect(x: (w - iconSide) / 2, y: top, width: iconSide, height: iconSide)
        textLabel.frame = CGRect(x: 0, y: iconView.frame.maxY + gap, width: w, height: labelH)
    }
}

final class TabBarView: UIView, UIGestureRecognizerDelegate {
    var onSelect: ((Int) -> Void)?
    private let titles = ["首页", "搜索", "我的"]
    private let symbols = ["house.fill", "magnifyingglass", "person.fill"]
    private var buttons: [TabItemButton] = []
    /// Liquid Glass 容器：把 Dock 底板与选中镜片交给系统合并渲染
    private let glassContainer = UIVisualEffectView(effect: LiquidGlass.container(spacing: 8))
    private let glassView = UIVisualEffectView(effect: LiquidGlass.effect(interactive: true))
    private let indicator = UIView()
    // 选中镜片：系统玻璃 + 偏灰染色，像参考图那样浮在 Dock 上
    private let lensGlass = UIVisualEffectView(effect: LiquidGlass.effect(
        interactive: false, tint: UIColor(white: 0.52, alpha: 0.28)))
    private var pan: UIPanGestureRecognizer!
    private var dragging = false
    private let feedback = UISelectionFeedbackGenerator()
    var selected = 0
    var vertical = false { didSet { updateStyle() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false

        // Liquid Glass：按官方文档用 UIGlassContainerEffect 作为容器，
        // 底板与选中镜片都是 UIGlassEffect，放进 contentView 后由系统合并成一块玻璃渲染。
        glassContainer.clipsToBounds = true
        glassContainer.layer.cornerCurve = .continuous
        glassContainer.isUserInteractionEnabled = true
        addSubview(glassContainer)

        glassView.isUserInteractionEnabled = false
        glassView.clipsToBounds = true
        glassView.layer.cornerCurve = .continuous
        glassContainer.contentView.addSubview(glassView)

        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)

        // 选中镜片：偏灰染色的玻璃，带一圈白色高光描边和柔和浮起阴影
        indicator.isUserInteractionEnabled = false
        indicator.backgroundColor = .clear
        indicator.layer.cornerCurve = .continuous
        indicator.layer.borderWidth = 1
        indicator.layer.borderColor = UIColor.white.withAlphaComponent(0.7).cgColor
        indicator.layer.shadowColor = UIColor.black.cgColor
        indicator.layer.shadowOpacity = 0.16
        indicator.layer.shadowRadius = 10
        indicator.layer.shadowOffset = CGSize(width: 0, height: 4)
        indicator.layer.masksToBounds = false
        lensGlass.isUserInteractionEnabled = false
        lensGlass.clipsToBounds = true
        lensGlass.layer.cornerCurve = .continuous
        if #unavailable(iOS 26.0) {
            // 低版本没有 UIGlassEffect.tintColor：用 contentView 底色模拟偏灰染色玻璃
            glassView.contentView.backgroundColor = UIColor(white: 1, alpha: 0.72)
            lensGlass.contentView.backgroundColor = UIColor(white: 0.52, alpha: 0.28)
        }
        indicator.addSubview(lensGlass)
        glassContainer.contentView.addSubview(indicator)

        for (i, t) in titles.enumerated() {
            let b = TabItemButton(type: .custom)
            b.apply(title: t, symbol: symbols[i], on: i == selected)
            b.addAction(UIAction { [weak self] _ in self?.onSelect?(i) }, for: .touchUpInside)
            addSubview(b)
            buttons.append(b)
        }

        // 在 Dock 上左右（横屏上下）拖动可直接切换标签，镜片跟手
        pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)

        updateStyle()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func updateStyle() {
        for (i, b) in buttons.enumerated() {
            b.apply(title: titles[i], symbol: symbols[i], on: i == selected)
        }
        setNeedsLayout()
    }

    func setSelected(_ index: Int, animated: Bool) {
        let changed = index != selected
        selected = index
        updateStyle()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if changed { feedback.selectionChanged() }
        let target = indicatorFrame(for: index)
        if animated {
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.45,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.indicator.frame = target
            }
        } else {
            indicator.frame = target
        }
    }

    private func indicatorFrame(for index: Int) -> CGRect {
        let pad: CGFloat = 6
        let w = bounds.width, h = bounds.height
        if vertical {
            let cellH = max(1, (h - pad * 2) / 3)
            return CGRect(x: 5, y: pad + cellH * CGFloat(index) + 2,
                          width: max(0, w - 10), height: max(0, cellH - 4))
        }
        let cellW = max(1, w / 3)
        return CGRect(x: cellW * CGFloat(index) + 5, y: pad,
                      width: max(0, cellW - 10), height: max(0, h - pad * 2))
    }

    private func animateIndicator(to index: Int) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.45,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.indicator.frame = self.indicatorFrame(for: index)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return }

        let radius = min(w, h) / 2
        glassContainer.frame = bounds
        // 玻璃圆角必须走 cornerConfiguration（iOS 26 的 UIGlassEffect 不认 layer.cornerRadius）
        LiquidGlass.setCornerRadius(radius, on: glassContainer)
        glassView.frame = CGRect(origin: .zero, size: bounds.size)
        LiquidGlass.setCornerRadius(radius, on: glassView)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath

        let pad: CGFloat = 6
        if vertical {
            let cellH = (h - pad * 2) / 3
            for (i, b) in buttons.enumerated() {
                b.frame = CGRect(x: 4, y: pad + cellH * CGFloat(i), width: w - 8, height: cellH)
            }
        } else {
            let cellW = w / 3
            for (i, b) in buttons.enumerated() {
                b.frame = CGRect(x: cellW * CGFloat(i), y: pad, width: cellW, height: h - pad * 2)
            }
        }

        let f = indicatorFrame(for: selected)
        if !dragging { indicator.frame = f }
        indicator.layer.cornerRadius = f.height / 2
        lensGlass.frame = indicator.bounds
        LiquidGlass.setCornerRadius(indicator.layer.cornerRadius, on: lensGlass)
        indicator.layer.shadowPath = UIBezierPath(roundedRect: indicator.bounds,
                                                  cornerRadius: indicator.layer.cornerRadius).cgPath
    }

    // MARK: drag

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let p = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let t = p.translation(in: self)
        if t == .zero { return true }
        return vertical ? abs(t.y) >= abs(t.x) : abs(t.x) >= abs(t.y)
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let w = bounds.width, h = bounds.height
        guard w > 0, h > 0 else { return }
        let loc = g.location(in: self)
        switch g.state {
        case .began:
            dragging = true
            indicator.layer.removeAllAnimations()
        case .changed:
            var f = indicator.frame
            if vertical {
                let minY = 6 + f.height / 2
                let maxY = h - 6 - f.height / 2
                let y = min(max(loc.y, minY - 8), maxY + 8)
                f.origin.y = y - f.height / 2
            } else {
                let minX = 5 + f.width / 2
                let maxX = w - 5 - f.width / 2
                let x = min(max(loc.x, minX - 8), maxX + 8)
                f.origin.x = x - f.width / 2
            }
            indicator.frame = f
            indicator.layer.shadowPath = UIBezierPath(roundedRect: indicator.bounds,
                                                      cornerRadius: indicator.layer.cornerRadius).cgPath
        case .ended, .cancelled:
            dragging = false
            let idx: Int
            if vertical {
                idx = min(2, max(0, Int(loc.y / max(1, h / 3))))
            } else {
                idx = min(2, max(0, Int(loc.x / max(1, w / 3))))
            }
            let changed = idx != selected
            selected = idx
            updateStyle()
            if changed { feedback.selectionChanged() }
            animateIndicator(to: selected)
            if changed { onSelect?(selected) }
        default:
            dragging = false
            indicator.frame = indicatorFrame(for: selected)
        }
    }
}
