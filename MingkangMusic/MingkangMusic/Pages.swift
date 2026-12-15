import UIKit

// MARK: - shared helpers for pages

func mkField(placeholder: String, secure: Bool = false, padLeft: CGFloat = 16) -> UITextField {
    let f = UITextField()
    f.placeholder = placeholder
    f.font = .systemFont(ofSize: 16)
    f.textColor = .ink
    f.backgroundColor = .soft
    f.layer.cornerRadius = 14
    f.layer.cornerCurve = .continuous
    f.layer.borderWidth = 1.5
    f.layer.borderColor = UIColor.clear.cgColor
    f.isSecureTextEntry = secure
    f.autocorrectionType = .no
    f.autocapitalizationType = .none
    f.leftView = UIView(frame: CGRect(x: 0, y: 0, width: padLeft, height: 1))
    f.leftViewMode = .always
    // 聚焦时变白并描一圈主色边，输入状态更明确
    f.addAction(UIAction { [weak f] _ in
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            f?.backgroundColor = .white
        }
        f?.layer.borderColor = UIColor.accent.withAlphaComponent(0.35).cgColor
    }, for: .editingDidBegin)
    f.addAction(UIAction { [weak f] _ in
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            f?.backgroundColor = .soft
        }
        f?.layer.borderColor = UIColor.clear.cgColor
    }, for: .editingDidEnd)
    f.heightAnchor.constraint(equalToConstant: 50).isActive = true
    return f
}

/// 主色渐变按钮：按下弹簧回弹，带一点主色柔光。
final class GradientButton: ClosureButton {
    private let gradientLayer = CAGradientLayer()
    private var gradientOn = false

    func enableAccentGradient() {
        gradientOn = true
        gradientLayer.colors = [UIColor.accentSoft.cgColor, UIColor.accent.cgColor, UIColor.accentDeep.cgColor]
        gradientLayer.startPoint = CGPoint(x: 0, y: 0)
        gradientLayer.endPoint = CGPoint(x: 1, y: 1)
        backgroundColor = .clear
        layer.insertSublayer(gradientLayer, at: 0)
        layer.shadowColor = UIColor.accent.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 7)
        layer.masksToBounds = false
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard gradientOn else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.frame = bounds
        gradientLayer.cornerRadius = layer.cornerRadius
        CATransaction.commit()
    }
}

func mkFullButton(_ title: String, bg: UIColor = .accent, color: UIColor = .white,
                  height: CGFloat = 50, radius: CGFloat = 15) -> ClosureButton {
    let b = GradientButton(type: .custom)
    b.setTitle(title, for: .normal)
    b.setTitleColor(color, for: .normal)
    b.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
    b.backgroundColor = bg
    b.layer.cornerRadius = radius
    b.layer.cornerCurve = .continuous
    b.heightAnchor.constraint(equalToConstant: height).isActive = true
    if bg == .accent { b.enableAccentGradient() }
    b.addSpringPress(scale: 0.96)
    return b
}

func mkFormBlock(_ build: (UIStackView) -> Void) -> UIStackView {
    let s = UIStackView()
    s.axis = .vertical
    s.spacing = 0
    s.isLayoutMarginsRelativeArrangement = true
    s.layoutMargins = UIEdgeInsets(top: 12, left: 14, bottom: 14, right: 14)
    build(s)
    return s
}

func mkSpacer(_ h: CGFloat) -> UIView {
    let v = UIView()
    v.backgroundColor = .clear
    v.heightAnchor.constraint(equalToConstant: h).isActive = true
    return v
}

// MARK: - base page

class BasePageViewController: UIViewController {
    let scrollView = UIScrollView()
    let stack = UIStackView()
    private var widthConstraint: NSLayoutConstraint!
    private var topConstraint: NSLayoutConstraint!
    private var hasAppeared = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .page
        navigationItem.hidesBackButton = true

        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.backgroundColor = .clear
        // 自己按安全区绝对定位，避免系统再叠加一次顶部安全区导致内容整体偏低
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        stack.axis = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
        ])
        topConstraint = stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 26)
        topConstraint.isActive = true
        widthConstraint = stack.widthAnchor.constraint(equalToConstant: 340)
        widthConstraint.isActive = true
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !hasAppeared {
            hasAppeared = true
            animateStackIn()
        }
    }

    /// 页面首次出现时，标题与卡片依次淡入上浮。
    func animateStackIn() {
        let views = stack.arrangedSubviews
        for (i, v) in views.enumerated() where i < 14 {
            v.alpha = 0
            v.transform = CGAffineTransform(translationX: 0, y: 16)
            UIView.animate(withDuration: 0.46, delay: Double(i) * 0.035,
                           usingSpringWithDamping: 0.88, initialSpringVelocity: 0.4,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                v.alpha = 1
                v.transform = .identity
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let landscape = view.bounds.width > view.bounds.height
        let safeTop = view.safeAreaInsets.top
        let safeBottom = view.safeAreaInsets.bottom
        let w = view.bounds.width
        widthConstraint.constant = landscape ? min(w - 32, 760) : max(100, w - 44)
        // 与首页标题栏（热歌榜返回按钮）保持同一高度：back 顶部 = max(safeTop, 22/10) + 10
        topConstraint.constant = max(safeTop, landscape ? 10 : 22) + 10
        scrollView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: safeBottom + 24, right: 0)
        scrollView.verticalScrollIndicatorInsets.bottom = safeBottom
    }

    func addHeader(_ title: String, _ sub: String) {
        let back = GlassIconButton(symbol: "chevron.left", pointSize: 16, weight: .semibold,
                                   tint: .ink, style: .regular)
        back.onTap = { [weak self] in
            self?.navigationController?.popViewController(animated: true)
        }
        let holder = UIView()
        holder.heightAnchor.constraint(equalToConstant: 40).isActive = true
        back.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(back)
        NSLayoutConstraint.activate([
            back.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            back.topAnchor.constraint(equalTo: holder.topAnchor),
            back.widthAnchor.constraint(equalToConstant: 40),
            back.heightAnchor.constraint(equalToConstant: 40),
        ])
        stack.addArrangedSubview(holder)
        let t = mkLabel(title, size: 32, weight: .bold, color: .ink)
        t.heightAnchor.constraint(equalToConstant: 40).isActive = true
        stack.addArrangedSubview(t)
        stack.setCustomSpacing(8, after: holder)
        if !sub.isEmpty {
            let s = mkLabel(sub, size: 13, color: .sub, lines: 0)
            stack.addArrangedSubview(s)
            stack.setCustomSpacing(4, after: t)
        }
        stack.setCustomSpacing(4, after: stack.arrangedSubviews.last!)
    }

    func clearStack() {
        for v in stack.arrangedSubviews {
            stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        stack.spacing = 0
    }
}

// MARK: - settings

final class SettingsViewController: BasePageViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        reload()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }

    private func reload() {
        clearStack()
        let store = Store.shared
        addHeader("设置", "听歌体验与本地音乐，都在这里。")

        stack.addArrangedSubview(SectionLabel("账号"))
        let accCard = CardStack()
        let ne = store.neteaseLoggedIn
        let bd = store.bodianLoggedIn
        accCard.addArrangedSubview(SettingRowView(
            title: "账号与登录",
            sub: "\(ne ? "网易云已登录" : "网易云未登录") · \(bd ? "波点已登录" : "波点未登录")",
            pill: ne || bd, onClick: { [weak self] in
                self?.navigationController?.pushViewController(AccountViewController(), animated: true)
            }))
        stack.addArrangedSubview(accCard)
        stack.setCustomSpacing(9, after: accCard)
        if let last = stack.arrangedSubviews.dropLast().last { stack.setCustomSpacing(4, after: last) }

        stack.addArrangedSubview(SectionLabel("通用"))
        let genCard = CardStack()
        genCard.addArrangedSubview(SettingRowView(
            title: "播放模式", value: PlayMode.name(store.state.settings.mode), chevron: true,
            onClick: { [weak self] in
                self?.navigationController?.pushViewController(PlayModeViewController(), animated: true)
            }))
        genCard.addDivider()
        let cacheBytes = CacheManager.shared.totalCacheBytes()
        genCard.addArrangedSubview(SettingRowView(
            title: "清除缓存",
            sub: "清理播放与封面缓存，已下载歌曲会保留",
            value: cacheBytes > 0 ? formatMB(cacheBytes) : "0 MB",
            chevron: true,
            onClick: { [weak self] in
                guard let self = self else { return }
                let keep = Player.shared.currentLocalPlaybackPath
                if CacheManager.shared.totalCacheBytes() <= 0 {
                    Toast.show("没有可清理的缓存")
                    return
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    let freed = CacheManager.shared.clearAll(keeping: keep)
                    DispatchQueue.main.async { [weak self] in
                        Toast.show("已清除缓存 \(formatMB(freed))")
                        self?.reload()
                    }
                }
            }))
        stack.addArrangedSubview(genCard)
        stack.setCustomSpacing(9, after: genCard)

        stack.addArrangedSubview(SectionLabel("本地音乐"))
        let locals = store.scanLocalSongs()
        let total = store.totalLocalBytes(locals)
        let libCard = CardStack()
        libCard.addArrangedSubview(SettingRowView(
            title: "音质", value: "播放音质与下载音质", chevron: true,
            onClick: { [weak self] in
                self?.navigationController?.pushViewController(QualityViewController(), animated: true)
            }))
        libCard.addDivider()
        libCard.addArrangedSubview(SettingRowView(
            title: "管理已下载歌曲", value: "\(locals.count) 首 · 共 \(formatMB(total))", chevron: true,
            onClick: { [weak self] in
                self?.navigationController?.pushViewController(LocalManageViewController(), animated: true)
            }))
        stack.addArrangedSubview(libCard)
        stack.setCustomSpacing(9, after: libCard)

        let dangerCard = CardStack()
        dangerCard.addArrangedSubview(SettingRowView(
            title: "删除全部本地歌曲", sub: "清空所有已下载歌曲，释放空间", danger: true,
            onClick: { [weak self] in
                let songs = Store.shared.scanLocalSongs()
                if songs.isEmpty {
                    Toast.show("没有已下载的歌曲")
                    return
                }
                _ = DownloadManager.shared.deleteAll()
                Toast.show("已删除全部 \(songs.count) 首本地歌曲")
                self?.reload()
            }))
        stack.addArrangedSubview(dangerCard)
    }
}

// MARK: - quality + play mode

final class QualityViewController: BasePageViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        reload()
    }

    private func reload() {
        clearStack()
        let store = Store.shared
        addHeader("音质", "在这里分别设置播放与下载的音频质量。")

        func addGroup(_ title: String, download: Bool, selected: String) {
            stack.addArrangedSubview(SectionLabel(title))
            let card = CardStack()
            let all = Quality.allCases
            for (i, q) in all.enumerated() {
                let row = SettingRowView(title: download ? q.downloadDesc : q.playDesc, tick: q.rawValue == selected)
                row.onTap = { [weak self] in
                    let oldPlay = store.state.settings.quality
                    if download { store.state.settings.downloadQuality = q.rawValue }
                    else { store.state.settings.quality = q.rawValue }
                    store.save()
                    if !download && oldPlay != q.rawValue {
                        // 正在播放的歌立刻按新音质重新取流，保留播放进度
                        Player.shared.reloadCurrentForQualityChange()
                    }
                    Toast.show((download ? "下载音质已设为 " : "播放音质已设为 ") + q.title)
                    self?.reload()
                }
                card.addArrangedSubview(row)
                if i < all.count - 1 { card.addDivider() }
            }
            stack.addArrangedSubview(card)
            stack.setCustomSpacing(9, after: card)
        }

        addGroup("播放音质", download: false, selected: store.state.settings.quality)
        addGroup("下载音质", download: true, selected: store.state.settings.downloadQuality)

        stack.addArrangedSubview(mkSpacer(14))
        let note = mkLabel("无损音质需要相应的会员权益，实际可用音质以账号为准。", size: 12, color: .sub, lines: 0)
        stack.addArrangedSubview(note)
    }
}

final class PlayModeViewController: BasePageViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        reload()
    }

    private func reload() {
        clearStack()
        let store = Store.shared
        addHeader("播放模式", "选择歌曲播放到列表末尾时的行为。")
        let card = CardStack()
        let modes = PlayMode.allCases
        let cur = PlayMode(rawValue: store.state.settings.mode) ?? .order
        for (i, m) in modes.enumerated() {
            let row = SettingRowView(title: m.title, sub: m.sub, tick: m == cur)
            row.onTap = { [weak self] in
                store.state.settings.mode = m.rawValue
                store.save()
                Toast.show("已切换为" + m.title)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    self?.navigationController?.popViewController(animated: true)
                }
            }
            card.addArrangedSubview(row)
            if i < modes.count - 1 { card.addDivider() }
        }
        stack.addArrangedSubview(card)
        stack.setCustomSpacing(9, after: card)
    }
}

// MARK: - local manager

final class LocalRowView: UIView {
    let song: Song
    var onDelete: (() -> Void)?
    private let cover = UIImageView()
    private let nameLabel = UILabel()
    private let subLabel = UILabel()
    private let delButton = ClosureButton(type: .custom)

    init(song: Song, sizeBytes: Int64) {
        self.song = song
        super.init(frame: .zero)
        backgroundColor = .card
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor.hair.cgColor
        layer.masksToBounds = true

        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 10
        cover.layer.cornerCurve = .continuous
        cover.backgroundColor = .line
        addSubview(cover)

        nameLabel.text = song.name
        nameLabel.font = .systemFont(ofSize: 16, weight: .bold)
        nameLabel.textColor = .ink
        nameLabel.lineBreakMode = .byTruncatingTail
        addSubview(nameLabel)

        let artist = song.artist.isEmpty ? "未知歌手" : song.artist
        subLabel.text = "\(artist) · \(formatMB(sizeBytes))"
        subLabel.font = .systemFont(ofSize: 12)
        subLabel.textColor = .sub
        subLabel.lineBreakMode = .byTruncatingTail
        addSubview(subLabel)

        delButton.setTitle("删除", for: .normal)
        delButton.setTitleColor(.accent, for: .normal)
        delButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        delButton.backgroundColor = UIColor.accent.withAlphaComponent(0.12)
        delButton.layer.cornerRadius = 14
        delButton.layer.cornerCurve = .continuous
        delButton.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .touchUpInside)
        delButton.addSpringPress(scale: 0.9)
        addSubview(delButton)

        Services.loadCover(for: song, into: cover, size: 100)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 68) }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        cover.frame = CGRect(x: 12, y: (h - 48) / 2, width: 48, height: 48)
        delButton.frame = CGRect(x: w - 12 - 56, y: (h - 32) / 2, width: 56, height: 32)
        let colX: CGFloat = 72
        let colW = max(0, delButton.frame.minX - 8 - colX)
        nameLabel.frame = CGRect(x: colX, y: 13, width: colW, height: 21)
        subLabel.frame = CGRect(x: colX, y: 36, width: colW, height: 16)
    }
}

final class LocalManageViewController: BasePageViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        reload()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
        DispatchQueue.main.async { DownloadManager.shared.repairLocalArt() }
    }

    private func reload() {
        clearStack()
        let store = Store.shared
        let songs = store.scanLocalSongs()
        let total = store.totalLocalBytes(songs)
        addHeader("本地歌曲管理", "\(songs.count) 首 · 共 \(formatMB(total))")
        if songs.isEmpty {
            stack.addArrangedSubview(mkSpacer(26))
            stack.addArrangedSubview(EmptyStateView(symbol: "arrow.down.circle",
                                                    text: "还没有下载的歌曲\n去「我的收藏」右上角 ••• 下载全部"))
            return
        }
        stack.addArrangedSubview(mkSpacer(2))
        for s in songs {
            var size: Int64 = 0
            if let f = s.file, let attrs = try? FileManager.default.attributesOfItem(atPath: f),
               let n = attrs[.size] as? NSNumber { size = n.int64Value }
            let row = LocalRowView(song: s, sizeBytes: size)
            row.onDelete = { [weak self] in
                _ = DownloadManager.shared.delete(song: s)
                Toast.show("已删除「\(s.name)」")
                self?.reload()
            }
            stack.addArrangedSubview(row)
            stack.setCustomSpacing(8, after: row)
        }
        stack.addArrangedSubview(mkSpacer(6))
        let clear = ClosureButton(type: .custom)
        clear.setTitle("删除全部本地歌曲", for: .normal)
        clear.setTitleColor(.accent, for: .normal)
        clear.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        clear.backgroundColor = .card
        clear.layer.cornerRadius = 16
        clear.layer.cornerCurve = .continuous
        clear.layer.borderWidth = 1
        clear.layer.borderColor = UIColor.hair.cgColor
        clear.heightAnchor.constraint(equalToConstant: 50).isActive = true
        clear.addAction(UIAction { [weak self] _ in
            let n = DownloadManager.shared.deleteAll()
            Toast.show(n > 0 ? "已删除全部 \(n) 首本地歌曲" : "没有已下载的歌曲")
            self?.reload()
        }, for: .touchUpInside)
        clear.addSpringPress(scale: 0.97)
        stack.addArrangedSubview(clear)
    }
}

// MARK: - account

final class AccountViewController: BasePageViewController {
    private var neQrTask: Task<Void, Never>?
    private var bdQrTask: Task<Void, Never>?

    deinit {
        neQrTask?.cancel()
        bdQrTask?.cancel()
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        reload()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reload()
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        neQrTask?.cancel()
        bdQrTask?.cancel()
        neQrTask = nil
        bdQrTask = nil
    }

    private func accountChanged() {
        postOnMain(.libraryChanged)
    }

    private func reload() {
        neQrTask?.cancel(); bdQrTask?.cancel()
        neQrTask = nil; bdQrTask = nil
        clearStack()
        let store = Store.shared
        addHeader("账号", "两个账号互相独立，可以只登一个，也可以同时登录。收藏会自动合并。")

        // ---- status overview
        stack.addArrangedSubview(SectionLabel("登录状态"))
        let overview = CardStack()
        let ne = store.neteaseLoggedIn
        let nick = store.state.profile?.nickname ?? ""
        overview.addArrangedSubview(SettingRowView(
            title: "网易云音乐",
            sub: ne ? (nick.isEmpty ? "已登录" : nick) : "未登录，可在下方登录",
            pill: ne))
        overview.addDivider()
        let bd = store.bodianLoggedIn
        overview.addArrangedSubview(SettingRowView(
            title: "波点音乐",
            sub: bd ? (store.state.bodian.nick.isEmpty ? "已登录" : store.state.bodian.nick) : "未登录，可在下方扫码",
            pill: bd))
        stack.addArrangedSubview(overview)
        stack.setCustomSpacing(9, after: overview)

        // ---- NetEase
        stack.addArrangedSubview(SectionLabel("网易云音乐"))
        let neCard = CardStack()
        if ne {
            neCard.addArrangedSubview(mkFormBlock { s in
                let t = mkLabel("已登录" + (nick.isEmpty ? "" : "：\(nick)"), size: 17, weight: .bold, color: .ink)
                let d = mkLabel("播放时会优先用你的账号获取歌曲（VIP 歌曲按你的会员权益播放）。", size: 13, color: .sub, lines: 0)
                s.addArrangedSubview(t)
                s.addArrangedSubview(d)
                s.setCustomSpacing(8, after: t)
            })
            let out = mkFullButton("退出登录", bg: .accent, color: .white, height: 50)
            out.onTap = { [weak self] in
                Store.shared.logoutNetease()
                Toast.show("已退出登录")
                self?.accountChanged()
                self?.reload()
            }
            let wrap = UIView()
            out.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(out)
            NSLayoutConstraint.activate([
                wrap.heightAnchor.constraint(equalToConstant: 64),
                out.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 14),
                out.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -14),
                out.topAnchor.constraint(equalTo: wrap.topAnchor),
            ])
            neCard.addArrangedSubview(wrap)
        } else {
            neCard.addArrangedSubview(buildNeteaseLoginForm())
        }
        stack.addArrangedSubview(neCard)
        stack.setCustomSpacing(9, after: neCard)

        // ---- Bodian
        stack.addArrangedSubview(SectionLabel("波点音乐"))
        let bdCard = CardStack()
        if bd {
            let bnick = store.state.bodian.nick
            bdCard.addArrangedSubview(mkFormBlock { s in
                let t = mkLabel("已登录" + (bnick.isEmpty ? "" : "：\(bnick)"), size: 17, weight: .bold, color: .ink)
                let d = mkLabel("波点收藏会合并进「我的收藏」，和网易云重复的只显示一首。", size: 13, color: .sub, lines: 0)
                s.addArrangedSubview(t)
                s.addArrangedSubview(d)
                s.setCustomSpacing(8, after: t)
            })
            let out = mkFullButton("退出波点登录", bg: .accent, color: .white, height: 50)
            out.onTap = { [weak self] in
                Store.shared.logoutBodian()
                Toast.show("已退出波点登录")
                self?.accountChanged()
                self?.reload()
            }
            let wrap = UIView()
            out.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(out)
            NSLayoutConstraint.activate([
                wrap.heightAnchor.constraint(equalToConstant: 64),
                out.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 14),
                out.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -14),
                out.topAnchor.constraint(equalTo: wrap.topAnchor),
            ])
            bdCard.addArrangedSubview(wrap)
        } else {
            bdCard.addArrangedSubview(buildBodianLoginForm())
        }
        stack.addArrangedSubview(bdCard)
        stack.setCustomSpacing(9, after: bdCard)
    }

    // MARK: NetEase login form (sms + password + QR)

    private func buildNeteaseLoginForm() -> UIView {
        let root = UIStackView()
        root.axis = .vertical
        root.spacing = 0

        // sms block
        let status = mkLabel("", size: 13, color: .sub, lines: 0)
        let phoneField = mkField(placeholder: "手机号")
        phoneField.keyboardType = .phonePad
        let codeField = mkField(placeholder: "验证码")
        codeField.keyboardType = .numberPad
        let sendBtn = ClosureButton(type: .custom)
        sendBtn.setTitle("获取验证码", for: .normal)
        sendBtn.setTitleColor(.accent, for: .normal)
        sendBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        sendBtn.backgroundColor = .pill
        sendBtn.layer.cornerRadius = 12
        let codeRow = UIStackView(arrangedSubviews: [codeField, sendBtn])
        codeRow.axis = .horizontal
        codeRow.spacing = 10
        codeRow.alignment = .center
        sendBtn.widthAnchor.constraint(equalToConstant: 112).isActive = true
        sendBtn.heightAnchor.constraint(equalToConstant: 50).isActive = true
        let loginBtn = mkFullButton("登录", bg: .accent, color: .white, height: 50)

        let smsBlock = mkFormBlock { s in
            let t = mkLabel("手机号验证码登录", size: 16, weight: .bold, color: .ink)
            s.addArrangedSubview(t)
            s.addArrangedSubview(mkSpacer(12))
            s.addArrangedSubview(phoneField)
            s.addArrangedSubview(mkSpacer(10))
            s.addArrangedSubview(codeRow)
            s.addArrangedSubview(mkSpacer(8))
            s.addArrangedSubview(status)
            s.addArrangedSubview(mkSpacer(12))
            s.addArrangedSubview(loginBtn)
        }
        root.addArrangedSubview(smsBlock)
        root.addArrangedSubview(mkDivider(inset: 0))

        // password block
        let pwdField = mkField(placeholder: "网易云密码", secure: true)
        let pwdBtn = mkFullButton("使用密码登录", bg: .pill, color: .accent, height: 48)
        let pwdBlock = mkFormBlock { s in
            let t = mkLabel("密码登录", size: 16, weight: .bold, color: .ink)
            s.addArrangedSubview(t)
            s.addArrangedSubview(mkSpacer(12))
            s.addArrangedSubview(pwdField)
            s.addArrangedSubview(mkSpacer(10))
            s.addArrangedSubview(pwdBtn)
        }
        root.addArrangedSubview(pwdBlock)
        root.addArrangedSubview(mkDivider(inset: 0))

        // QR block
        let qrImage = UIImageView()
        qrImage.contentMode = .scaleAspectFit
        qrImage.backgroundColor = .white
        qrImage.layer.cornerRadius = 16
        qrImage.layer.masksToBounds = true
        qrImage.widthAnchor.constraint(equalToConstant: 200).isActive = true
        qrImage.heightAnchor.constraint(equalToConstant: 200).isActive = true
        let qrStatus = mkLabel("正在生成二维码…", size: 14, color: UIColor(hex: 0x636366), lines: 0)
        qrStatus.textAlignment = .center
        let refreshBtn = mkFullButton("刷新二维码", bg: .pill, color: .accent, height: 48)
        let qrBlock = mkFormBlock { s in
            let orLabel = mkLabel("—— 或者扫码登录 ——", size: 13, color: UIColor(hex: 0xAEAEB2))
            orLabel.textAlignment = .center
            let hint = mkLabel("用网易云音乐 App 扫码登录", size: 14, color: .sub)
            hint.textAlignment = .center
            s.addArrangedSubview(orLabel)
            s.addArrangedSubview(mkSpacer(4))
            s.addArrangedSubview(hint)
            let imgWrap = UIStackView(arrangedSubviews: [qrImage])
            imgWrap.alignment = .center
            imgWrap.axis = .vertical
            s.addArrangedSubview(mkSpacer(12))
            s.addArrangedSubview(imgWrap)
            s.addArrangedSubview(mkSpacer(8))
            s.addArrangedSubview(qrStatus)
            s.addArrangedSubview(mkSpacer(12))
            s.addArrangedSubview(refreshBtn)
        }
        root.addArrangedSubview(qrBlock)

        // actions
        sendBtn.onTap = { [weak self] in
            let phone = (phoneField.text ?? "").trimmingCharacters(in: .whitespaces)
            if phone.count < 11 { status.text = "请输入正确的手机号"; return }
            sendBtn.isEnabled = false
            status.text = "正在发送验证码…"
            Task { @MainActor in
                do {
                    let ok = try await NeteaseAPI.sendCaptcha(phone: phone)
                    if ok {
                        status.text = "验证码已发送，请查收短信"
                        var sec = 60
                        sendBtn.setTitle("\(sec)秒后重发", for: .normal)
                        while sec > 0 {
                            try? await Task.sleep(nanoseconds: 1_000_000_000)
                            if Task.isCancelled { break }
                            sec -= 1
                            if sec <= 0 {
                                sendBtn.isEnabled = true
                                sendBtn.setTitle("获取验证码", for: .normal)
                            } else {
                                sendBtn.setTitle("\(sec)秒后重发", for: .normal)
                            }
                        }
                    } else {
                        status.text = "发送失败：稍后再试"
                        sendBtn.isEnabled = true
                    }
                } catch {
                    status.text = "发送失败：" + error.localizedDescription
                    sendBtn.isEnabled = true
                }
            }
            _ = self
        }

        loginBtn.onTap = { [weak self] in
            let phone = (phoneField.text ?? "").trimmingCharacters(in: .whitespaces)
            let code = (codeField.text ?? "").trimmingCharacters(in: .whitespaces)
            if phone.count < 11 || code.isEmpty { status.text = "请填手机号和验证码"; return }
            loginBtn.isEnabled = false
            status.text = "正在登录…"
            Task { @MainActor in
                do {
                    let r = try await NeteaseAPI.cellphoneLogin(phone: phone, captcha: code, password: nil)
                    Store.shared.state.cookie = r.cookie
                    Store.shared.state.profile = r.profile
                    Store.shared.save()
                    let nick = r.profile?.nickname ?? ""
                    status.text = "登录成功" + (nick.isEmpty ? "" : "，\(nick)")
                    Toast.show("网易云登录成功")
                    self?.accountChanged()
                    self?.reload()
                } catch {
                    status.text = "登录失败：" + error.localizedDescription
                    loginBtn.isEnabled = true
                }
            }
        }

        pwdBtn.onTap = { [weak self] in
            let phone = (phoneField.text ?? "").trimmingCharacters(in: .whitespaces)
            let pwd = pwdField.text ?? ""
            if phone.count < 11 || pwd.isEmpty { status.text = "请填手机号和密码"; return }
            pwdBtn.isEnabled = false
            status.text = "正在用密码登录…"
            Task { @MainActor in
                do {
                    let r = try await NeteaseAPI.cellphoneLogin(phone: phone, captcha: nil, password: pwd)
                    Store.shared.state.cookie = r.cookie
                    Store.shared.state.profile = r.profile
                    Store.shared.save()
                    let nick = r.profile?.nickname ?? ""
                    status.text = "登录成功" + (nick.isEmpty ? "" : "：\(nick)")
                    Toast.show("网易云登录成功")
                    self?.accountChanged()
                    self?.reload()
                } catch {
                    status.text = "密码登录失败：" + error.localizedDescription
                    pwdBtn.isEnabled = true
                }
            }
        }

        refreshBtn.onTap = { [weak self] in
            self?.startNeteaseQr(image: qrImage, status: qrStatus)
        }

        DispatchQueue.main.async { [weak self] in
            self?.startNeteaseQr(image: qrImage, status: qrStatus)
        }
        return root
    }

    private func startNeteaseQr(image: UIImageView, status: UILabel) {
        neQrTask?.cancel()
        status.text = "正在生成二维码…"
        neQrTask = Task { @MainActor [weak self] in
            do {
                let key = try await NeteaseAPI.qrKey()
                if Task.isCancelled { return }
                let url = "https://music.163.com/login?codekey=" + key
                if let img = makeQRImage(url, size: 200) {
                    image.image = img
                }
                image.layer.borderWidth = 1
                image.layer.borderColor = UIColor.hair.cgColor
                status.text = "打开网易云音乐 App，扫一扫登录"
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if Task.isCancelled { return }
                    let check = await NeteaseAPI.qrCheck(key)
                    if Task.isCancelled { return }
                    if check.code == 800 {
                        status.text = "二维码已过期，点下面刷新"
                        return
                    }
                    if check.code == 802 {
                        status.text = "已扫码，请在手机上确认登录"
                        continue
                    }
                    if check.code == 803 {
                        var cookie = check.cookie
                        if !cookie.contains("MUSIC_U") { cookie = Weapi.cookiesForMusic() }
                        if cookie.isEmpty { continue }
                        Store.shared.state.cookie = cookie
                        let prof = await NeteaseAPI.account(cookie: cookie)
                        Store.shared.state.profile = prof
                        Store.shared.save()
                        let nick = prof?.nickname ?? ""
                        Toast.show("网易云登录成功")
                        self?.accountChanged()
                        self?.reload()
                        _ = nick
                        return
                    }
                }
            } catch {
                status.text = "二维码生成失败，检查网络后点刷新"
            }
        }
    }

    // MARK: Bodian login form (QR)

    private func buildBodianLoginForm() -> UIView {
        let qrImage = UIImageView()
        qrImage.contentMode = .scaleAspectFit
        qrImage.backgroundColor = .white
        qrImage.layer.cornerRadius = 16
        qrImage.layer.masksToBounds = true
        qrImage.widthAnchor.constraint(equalToConstant: 200).isActive = true
        qrImage.heightAnchor.constraint(equalToConstant: 200).isActive = true
        let status = mkLabel("正在生成波点二维码…", size: 14, color: UIColor(hex: 0x636366), lines: 0)
        status.textAlignment = .center
        let refreshBtn = mkFullButton("刷新波点二维码", bg: .pill, color: .accent, height: 48)

        let block = mkFormBlock { s in
            let hint = mkLabel("用波点音乐 App 扫码登录，收藏会自动合并。", size: 13, color: .sub, lines: 0)
            hint.textAlignment = .center
            s.addArrangedSubview(hint)
            let imgWrap = UIStackView(arrangedSubviews: [qrImage])
            imgWrap.alignment = .center
            imgWrap.axis = .vertical
            s.addArrangedSubview(mkSpacer(12))
            s.addArrangedSubview(imgWrap)
            s.addArrangedSubview(mkSpacer(8))
            s.addArrangedSubview(status)
            s.addArrangedSubview(mkSpacer(10))
            s.addArrangedSubview(refreshBtn)
        }
        refreshBtn.onTap = { [weak self] in
            self?.startBodianQr(image: qrImage, status: status)
        }
        DispatchQueue.main.async { [weak self] in
            self?.startBodianQr(image: qrImage, status: status)
        }
        return block
    }

    private func startBodianQr(image: UIImageView, status: UILabel) {
        bdQrTask?.cancel()
        status.text = "正在生成波点二维码…"
        bdQrTask = Task { @MainActor [weak self] in
            do {
                let key = try await BodianAPI.qrKey()
                if Task.isCancelled { return }
                let url = "https://bodian-oia.kuwo.cn/bodian/download.html?pageName=login_pc&pt=3&id=" + key
                if let img = makeQRImage(url, size: 200) { image.image = img }
                status.text = "打开波点音乐 App，扫一扫登录"
                let deadline = Date().addingTimeInterval(5 * 60)
                while !Task.isCancelled && Date() < deadline {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    if Task.isCancelled { return }
                    guard let st = try? await BodianAPI.qrStatus(key) else { continue }
                    if st == 2 {
                        status.text = "二维码已过期，点下面刷新"
                        return
                    }
                    if st == 3 {
                        do {
                            let acct = try await BodianAPI.loginWithQr(key)
                            Store.shared.state.bodian = acct
                            Store.shared.save()
                            let nick = acct.nick
                            status.text = "波点登录成功" + (nick.isEmpty ? "" : "，\(nick)")
                            Toast.show("波点登录成功")
                            self?.accountChanged()
                            self?.reload()
                            self?.syncBodianFavorites()
                            return
                        } catch {
                            status.text = "已扫码，请在手机上确认登录"
                        }
                    }
                }
            } catch {
                status.text = "波点二维码生成失败，检查网络后点刷新"
            }
        }
    }

    private func syncBodianFavorites() {
        Task.detached {
            guard let songs = try? await BodianAPI.likedSongs() else { return }
            if songs.isEmpty { return }
            await MainActor.run {
                Store.shared.mergeFavorites(songs)
                postOnMain(.libraryChanged)
            }
        }
    }
}
