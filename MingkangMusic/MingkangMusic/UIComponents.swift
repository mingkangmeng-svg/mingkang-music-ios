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

// MARK: - song row

final class SongRowView: UIView, UIGestureRecognizerDelegate {
    struct Options {
        var showDownload: Bool = true
        var showFav: Bool = true
        var showMore: Bool = false
        var showChevron: Bool = false
        var regularName: Bool = false
    }
    enum DownloadState { case normal, busy, done }

    let song: Song
    let options: Options
    var onTap: (() -> Void)?
    var onDownload: (() -> Void)?
    var onFav: (() -> Void)?
    var onMore: (() -> Void)?

    private let cover = UIImageView()
    private let nameLabel = UILabel()
    private let subLabel = UILabel()
    private let vipLabel = InsetLabel()
    private let dlButton = UIButton(type: .custom)
    private let favButton = UIButton(type: .custom)
    private let moreButton = UIButton(type: .custom)
    private let chevLabel = UILabel()
    private(set) var downloadState: DownloadState = .normal

    init(song: Song, options: Options = Options()) {
        self.song = song
        self.options = options
        super.init(frame: .zero)
        backgroundColor = .clear

        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 8
        cover.backgroundColor = .line
        cover.isUserInteractionEnabled = false
        addSubview(cover)

        nameLabel.text = song.name
        nameLabel.font = .systemFont(ofSize: 16, weight: options.regularName ? .regular : .bold)
        nameLabel.textColor = .ink
        nameLabel.lineBreakMode = .byTruncatingTail
        addSubview(nameLabel)

        if song.fee == 1 {
            vipLabel.text = "VIP"
            vipLabel.font = .systemFont(ofSize: 10, weight: .bold)
            vipLabel.textColor = UIColor(hex: 0xB8860B)
            vipLabel.backgroundColor = UIColor(hex: 0xFFD60A, alpha: 0.2)
            vipLabel.layer.cornerRadius = 6
            vipLabel.layer.borderWidth = 1
            vipLabel.layer.borderColor = UIColor(hex: 0xFFD60A, alpha: 0.4).cgColor
            vipLabel.layer.masksToBounds = true
            vipLabel.insets = UIEdgeInsets(top: 1, left: 5, bottom: 1, right: 5)
            addSubview(vipLabel)
        }

        subLabel.text = song.subtitle
        subLabel.font = .systemFont(ofSize: 12, weight: .regular)
        subLabel.textColor = .sub
        subLabel.lineBreakMode = .byTruncatingTail
        addSubview(subLabel)

        if options.showDownload {
            dlButton.backgroundColor = .soft
            dlButton.layer.cornerRadius = 14
            dlButton.addAction(UIAction { [weak self] _ in self?.onDownload?() }, for: .touchUpInside)
            addSubview(dlButton)
        }
        if options.showFav {
            favButton.titleLabel?.font = .systemFont(ofSize: 20)
            favButton.setTitle(Store.shared.isFav(song) ? "♥" : "♡", for: .normal)
            favButton.setTitleColor(Store.shared.isFav(song) ? .accent : .faint, for: .normal)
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
        Services.loadCover(for: song, into: cover, size: 120)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: 76)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        cover.frame = CGRect(x: 10, y: (h - 56) / 2, width: 56, height: 56)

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
            rx -= 38
        }
        let colX: CGFloat = 78
        let colW = max(0, rx - 4 - colX)
        var nameW = colW
        if song.fee == 1 {
            let measured = min(colW, ceil((song.name as NSString).size(withAttributes: [.font: nameLabel.font!]).width))
            nameLabel.frame = CGRect(x: colX, y: 13, width: measured, height: 21)
            let vs = vipLabel.intrinsicContentSize
            vipLabel.frame = CGRect(x: colX + measured + 6, y: 15, width: vs.width, height: vs.height)
            nameW = colW
            _ = nameW
        } else {
            nameLabel.frame = CGRect(x: colX, y: 13, width: colW, height: 21)
        }
        subLabel.frame = CGRect(x: colX, y: 36, width: colW, height: 16)
    }

    @objc private func handleTap() { onTap?() }
    @objc private func handleSwipe() {
        if options.showDownload && downloadState == .normal { onDownload?() }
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

    func setDownloadState(_ state: DownloadState) {
        downloadState = state
        switch state {
        case .normal:
            dlButton.setImage(symbolImage("arrow.down", pointSize: 13, weight: .bold), for: .normal)
            dlButton.setTitle(nil, for: .normal)
            dlButton.tintColor = .sub
        case .busy:
            dlButton.setImage(nil, for: .normal)
            dlButton.setTitle("…", for: .normal)
            dlButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
            dlButton.setTitleColor(.sub, for: .normal)
        case .done:
            dlButton.setImage(symbolImage("checkmark", pointSize: 13, weight: .bold), for: .normal)
            dlButton.setTitle(nil, for: .normal)
            dlButton.tintColor = .green
        }
    }

    func refreshFav() {
        let on = Store.shared.isFav(song)
        favButton.setTitle(on ? "♥" : "♡", for: .normal)
        favButton.setTitleColor(on ? .accent : .faint, for: .normal)
    }

    func refreshDownload() {
        if Store.shared.isDownloaded(song) { setDownloadState(.done) }
    }
}

// MARK: - entry row (mine tab)

final class EntryRowView: UIView {
    var onTap: (() -> Void)?
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private let chev = UILabel()

    init(title: String, sub: String) {
        super.init(frame: .zero)
        backgroundColor = .clear
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        titleLabel.textColor = .inkStrong
        addSubview(titleLabel)
        subLabel.text = sub
        subLabel.font = .systemFont(ofSize: 12)
        subLabel.textColor = .sub
        addSubview(subLabel)
        chev.text = "›"
        chev.font = .systemFont(ofSize: 24)
        chev.textColor = .faint
        chev.textAlignment = .center
        addSubview(chev)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 74) }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        titleLabel.frame = CGRect(x: 16, y: 14, width: w - 48, height: 22)
        subLabel.frame = CGRect(x: 16, y: 37, width: w - 48, height: 16)
        chev.frame = CGRect(x: w - 36, y: 0, width: 24, height: h)
    }
    @objc private func tapped() { onTap?() }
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
        pillLabel.textColor = pillOn ? UIColor(hex: 0x1A8D4A) : .sub
        pillLabel.backgroundColor = pillOn ? UIColor(hex: 0xE5F7EC) : UIColor(hex: 0xEFEFF4)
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
    private let nextButton = UIButton(type: .custom)
    private let tapArea = TapView()
    private let glass = GlassBackground(interactive: false)
    private var lastPlaying: Bool?
    private var lastKey = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        // 玻璃底板：iOS 26+ 系统 Liquid Glass；低版本毛玻璃降级
        backgroundColor = .clear
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = LiquidGlass.available ? 0.14 : 0.10
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 8)
        layer.masksToBounds = false
        glass.layer.cornerRadius = 24
        glass.isUserInteractionEnabled = false
        addSubview(glass)

        tapArea.onTap = { [weak self] in self?.onOpen?() }
        addSubview(tapArea)

        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 12
        cover.layer.cornerCurve = .continuous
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
        playButton.addAction(UIAction { [weak self] _ in self?.onPlay?() }, for: .touchUpInside)
        addSubview(playButton)

        nextButton.tintColor = .inkStrong
        nextButton.setImage(symbolImage("forward.end.fill", pointSize: 22, weight: .bold), for: .normal)
        nextButton.addAction(UIAction { [weak self] _ in self?.onNext?() }, for: .touchUpInside)
        addSubview(nextButton)
        playButton.addSpringPress(scale: 0.86)
        nextButton.addSpringPress(scale: 0.86)

        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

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
        let textX: CGFloat = 66
        let textW = max(0, playButton.frame.minX - textX - 4)
        titleLabel.frame = CGRect(x: textX, y: 11, width: textW, height: 20)
        artistLabel.frame = CGRect(x: textX, y: 32, width: textW, height: 16)
        tapArea.frame = CGRect(x: 0, y: 0, width: playButton.frame.minX, height: h)
    }

    func refresh() {
        guard let song = Player.shared.currentSong else {
            titleLabel.text = "未播放"
            artistLabel.text = "点一首歌开始听"
            cover.image = nil
            playButton.setImage(symbolImage("play.circle.fill", pointSize: 36, weight: .bold), for: .normal)
            return
        }
        // 换歌时标题轻微淡入，不生硬跳变
        if lastKey != song.key {
            lastKey = song.key
            if lastPlaying != nil {
                UIView.transition(with: self, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction],
                                  animations: { self.titleLabel.text = song.name })
            }
        }
        if titleLabel.text != song.name { titleLabel.text = song.name }
        let artist = song.artist.isEmpty ? "未知歌手" : song.artist
        if artistLabel.text != artist { artistLabel.text = artist }
        Services.loadCover(for: song, into: cover, size: 120)
        let playing = Player.shared.isActive
        let img = symbolImage(playing ? "pause.circle.fill" : "play.circle.fill", pointSize: 36, weight: .bold)
        if let last = lastPlaying, last != playing {
            UIView.transition(with: playButton, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction],
                              animations: { self.playButton.setImage(img, for: .normal) })
        } else {
            playButton.setImage(img, for: .normal)
        }
        lastPlaying = playing
    }
}

// MARK: - tab bar (liquid glass dock: floating pill in portrait, floating rail in landscape)

/// 单个 Dock 按钮：图标在上、文字在下，自己排版（不用已废弃的 imageEdgeInsets）。
final class TabItemButton: UIButton {
    private let iconView = UIImageView()
    private let textLabel = UILabel()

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
        setNeedsLayout()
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
    private let glassView = UIVisualEffectView()
    private let indicator = UIView()
    private var lensGlass: UIVisualEffectView?
    private var pan: UIPanGestureRecognizer!
    private var dragging = false
    private let feedback = UISelectionFeedbackGenerator()
    var selected = 0
    var vertical = false { didSet { updateStyle() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false

        // 玻璃材质：iOS 26+ 用系统 Liquid Glass；低版本退回毛玻璃 + 半透明白 + 描边
        if LiquidGlass.available, let eff = LiquidGlass.effect(interactive: true) {
            glassView.effect = eff
        } else {
            glassView.effect = UIBlurEffect(style: .systemThinMaterialLight)
            glassView.contentView.backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.58)
            glassView.layer.borderWidth = 0.8
            glassView.layer.borderColor = UIColor(hex: 0xFFFFFF, alpha: 0.8).cgColor
        }
        // 保留交互开关，UIGlassEffect(isInteractive) 需要拿到触摸才有按压高光反馈；
        // 按钮在它上层，点击仍由按钮接收，拖动由 TabBarView 的手势统一处理。
        glassView.isUserInteractionEnabled = true
        glassView.clipsToBounds = true
        glassView.layer.cornerCurve = .continuous
        addSubview(glassView)

        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = LiquidGlass.available ? 0.16 : 0.12
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 8)

        // 选中镜片：iOS 26+ 是一块带主色 tint 的玻璃，低版本是主色半透明胶囊
        indicator.isUserInteractionEnabled = false
        indicator.layer.cornerCurve = .continuous
        if LiquidGlass.available,
           let lens = LiquidGlass.effect(interactive: false, tint: UIColor.accent.withAlphaComponent(0.16)) {
            let lv = UIVisualEffectView(effect: lens)
            lv.isUserInteractionEnabled = false
            lv.clipsToBounds = true
            lv.layer.cornerCurve = .continuous
            indicator.addSubview(lv)
            lensGlass = lv
            indicator.backgroundColor = .clear
        } else {
            indicator.backgroundColor = UIColor.accent.withAlphaComponent(0.12)
            indicator.layer.borderWidth = 1
            indicator.layer.borderColor = UIColor(hex: 0xFFFFFF, alpha: 0.55).cgColor
        }
        addSubview(indicator)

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

        glassView.frame = bounds
        let radius = min(w, h) / 2
        glassView.layer.cornerRadius = radius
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
        if let lv = lensGlass {
            lv.frame = indicator.bounds
            lv.layer.cornerRadius = indicator.layer.cornerRadius
        }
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
