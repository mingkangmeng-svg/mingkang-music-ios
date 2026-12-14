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
        layer.cornerRadius = 18
        layer.borderWidth = 1
        layer.borderColor = UIColor(hex: 0x000000, alpha: 0.08).cgColor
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
        if onClick != nil {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            addGestureRecognizer(tap)
        }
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

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(hex: 0xFAFAFC)
        layer.cornerRadius = 20
        layer.borderWidth = 1
        layer.borderColor = UIColor.line.cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.10
        layer.shadowRadius = 9
        layer.shadowOffset = CGSize(width: 0, height: 6)
        layer.masksToBounds = false

        tapArea.onTap = { [weak self] in self?.onOpen?() }
        addSubview(tapArea)

        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 8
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

        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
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
        if titleLabel.text != song.name { titleLabel.text = song.name }
        let artist = song.artist.isEmpty ? "未知歌手" : song.artist
        if artistLabel.text != artist { artistLabel.text = artist }
        Services.loadCover(for: song, into: cover, size: 120)
        let playing = Player.shared.isActive
        playButton.setImage(symbolImage(playing ? "pause.circle.fill" : "play.circle.fill",
                                        pointSize: 36, weight: .bold), for: .normal)
    }
}

// MARK: - tab bar (bottom in portrait, left rail in landscape)

final class TabBarView: UIView {
    var onSelect: ((Int) -> Void)?
    private let titles = ["首页", "搜索", "我的"]
    private var buttons: [UIButton] = []
    private let indicator = UIView()
    private let topLine = UIView()
    var selected = 0
    var vertical = false { didSet { updateStyle() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.88)
        topLine.backgroundColor = .line
        addSubview(topLine)
        for (i, t) in titles.enumerated() {
            let b = UIButton(type: .custom)
            b.setTitle(t, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
            b.addAction(UIAction { [weak self] _ in self?.onSelect?(i) }, for: .touchUpInside)
            addSubview(b)
            buttons.append(b)
        }
        indicator.backgroundColor = .accent
        indicator.layer.cornerRadius = 1.5
        addSubview(indicator)
        updateStyle()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func updateStyle() {
        for (i, b) in buttons.enumerated() {
            let on = i == selected
            b.setTitleColor(on ? (vertical ? .accent : .inkStrong) : .sub, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: vertical ? 14 : 16, weight: .bold)
            b.backgroundColor = vertical && on ? .pill : .clear
            b.layer.cornerRadius = vertical ? 14 : 0
        }
        indicator.isHidden = vertical
        topLine.isHidden = vertical
        setNeedsLayout()
    }

    func setSelected(_ index: Int, animated: Bool) {
        selected = index
        updateStyle()
        layoutIndicator(animated: animated)
    }

    private func layoutIndicator(animated: Bool) {
        guard !vertical, bounds.width > 0 else { return }
        let cell = bounds.width / 3
        let target = CGAffineTransform(translationX: cell * CGFloat(selected) + (cell - 22) / 2, y: 0)
        if animated {
            UIView.animate(withDuration: 0.32, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.indicator.transform = target
            }
        } else {
            indicator.transform = target
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        if vertical {
            for (i, b) in buttons.enumerated() {
                b.frame = CGRect(x: 10, y: 24 + CGFloat(i) * 52, width: 72, height: 46)
            }
        } else {
            let cell = w / 3
            for (i, b) in buttons.enumerated() {
                b.frame = CGRect(x: cell * CGFloat(i), y: 0, width: cell, height: min(h, 50))
            }
            indicator.frame = CGRect(x: 0, y: 0, width: 22, height: 3)
            layoutIndicator(animated: false)
            topLine.frame = CGRect(x: 0, y: 0, width: w, height: 1)
        }
    }
}
