import UIKit

/// Dark "热歌榜" banner that sits on top of the daily-recommend list.
final class HotBannerView: UIView {
    var onTap: (() -> Void)?
    private let gradient = CAGradientLayer()
    private let glow = CAGradientLayer()
    private let shimmer = CAGradientLayer()
    private let disc = UIView()
    private let discFill = CAGradientLayer()
    private let discIcon = UIImageView()
    private let pillLabel = InsetLabel()
    private let titleLabel = UILabel()
    private let subLabel = UILabel()

    init(title: String, sub: String) {
        super.init(frame: .zero)
        backgroundColor = .clear
        layer.cornerRadius = 24
        layer.cornerCurve = .continuous
        clipsToBounds = true

        gradient.colors = [UIColor(hex: 0x1B1B22).cgColor,
                           UIColor(hex: 0x3A2028).cgColor,
                           UIColor(hex: 0x9E2732).cgColor]
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(gradient)

        // 右上角的主色光晕
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.colors = [UIColor.accent.withAlphaComponent(0.42).cgColor,
                       UIColor.accent.withAlphaComponent(0.10).cgColor,
                       UIColor.clear.cgColor]
        glow.locations = [0, 0.55, 1]
        layer.addSublayer(glow)

        // 缓慢扫过的高光
        shimmer.colors = [UIColor.clear.cgColor,
                          UIColor.white.withAlphaComponent(0.10).cgColor,
                          UIColor.clear.cgColor]
        shimmer.startPoint = CGPoint(x: 0, y: 0.5)
        shimmer.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(shimmer)

        pillLabel.text = "TOP 100 · 实时热榜"
        pillLabel.font = .systemFont(ofSize: 10.5, weight: .bold)
        pillLabel.textColor = UIColor.white.withAlphaComponent(0.92)
        pillLabel.backgroundColor = UIColor.white.withAlphaComponent(0.16)
        pillLabel.layer.cornerRadius = 9
        pillLabel.layer.masksToBounds = true
        pillLabel.insets = UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
        addSubview(pillLabel)

        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 25, weight: .heavy)
        titleLabel.textColor = .white
        addSubview(titleLabel)

        subLabel.text = sub
        subLabel.font = .systemFont(ofSize: 13, weight: .medium)
        subLabel.textColor = UIColor.white.withAlphaComponent(0.72)
        addSubview(subLabel)

        // 右侧会缓慢旋转的唱片
        disc.layer.cornerRadius = 43
        disc.layer.cornerCurve = .continuous
        disc.clipsToBounds = true
        disc.backgroundColor = UIColor(hex: 0x000000, alpha: 0.22)
        addSubview(disc)
        discFill.colors = [UIColor(hex: 0x3C3C46).cgColor, UIColor(hex: 0x111116).cgColor]
        discFill.startPoint = CGPoint(x: 0, y: 0)
        discFill.endPoint = CGPoint(x: 1, y: 1)
        disc.layer.addSublayer(discFill)
        discIcon.image = symbolImage("music.note", pointSize: 26, weight: .bold)
        discIcon.tintColor = UIColor.white.withAlphaComponent(0.86)
        discIcon.contentMode = .center
        disc.addSubview(discIcon)

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        heightAnchor.constraint(equalToConstant: 116).isActive = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        let discSide: CGFloat = 86
        let discX = w - 18 - discSide
        let discY = (h - discSide) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        glow.frame = CGRect(x: w - 200, y: -130, width: 340, height: 340)
        disc.frame = CGRect(x: discX, y: discY, width: discSide, height: discSide)
        discFill.frame = disc.bounds
        discIcon.frame = disc.bounds
        CATransaction.commit()

        let pillSize = pillLabel.intrinsicContentSize
        pillLabel.frame = CGRect(x: 20, y: 18, width: pillSize.width, height: pillSize.height)
        titleLabel.frame = CGRect(x: 20, y: 44, width: discX - 34, height: 30)
        subLabel.frame = CGRect(x: 20, y: 79, width: discX - 34, height: 18)

        if shimmer.frame == .zero || shimmer.frame.height != h {
            shimmer.frame = CGRect(x: 0, y: 0, width: 90, height: h)
        }
        startAnimationsIfNeeded()
    }

    private func startAnimationsIfNeeded() {
        if disc.layer.animation(forKey: "spin") == nil {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = CGFloat.pi * 2
            spin.duration = 22
            spin.repeatCount = .infinity
            spin.timingFunction = CAMediaTimingFunction(name: .linear)
            disc.layer.add(spin, forKey: "spin")
        }
        if shimmer.animation(forKey: "sweep") == nil {
            let sweep = CABasicAnimation(keyPath: "position.x")
            sweep.fromValue = -60
            sweep.toValue = bounds.width + 60
            sweep.duration = 5.5
            sweep.repeatCount = .infinity
            sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            shimmer.add(sweep, forKey: "sweep")
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        UIView.animate(withDuration: 0.14, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.transform = CGAffineTransform(scaleX: 0.975, y: 0.975)
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        springBack()
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        springBack()
    }
    private func springBack() {
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.62, initialSpringVelocity: 0.6,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = .identity
        }
    }

    @objc private func tapped() {
        Haptic.light()
        onTap?()
    }
}

/// Root screen: 首页 / 搜索 / 我的 tabs, the header with the account pill, the mini player and the tab bar.
final class MainViewController: UIViewController, UIScrollViewDelegate, UITextFieldDelegate, UIGestureRecognizerDelegate {

    enum Tab: Int { case home = 0, search = 1, mine = 2 }
    enum SubPage: Equatable {
        case hot
        case favorites
        case recent
        case local
        case playlist(id: String, name: String)
    }

    // MARK: views

    private let header = UIView()
    private let headStack = UIStackView()
    private let backButton = ClosureButton(type: .custom)
    private let titleLabel = UILabel()
    private let loginPill = ClosureButton(type: .custom)
    private let avatarView = UIImageView()

    private let searchRow = UIView()
    private let searchField = UITextField()
    private let goButton = ClosureButton(type: .custom)

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private var stackWidth: NSLayoutConstraint!

    private let miniPlayer = MiniPlayerView()
    private let tabBar = TabBarView()
    private let ambient = AmbientBackgroundView()

    // MARK: state

    private var curTab: Tab = .home
    private var sub: SubPage? = nil
    private var shown: [Song] = []
    private var dailyCache: [Song]?
    private var gen = 0
    private var searchGen = 0
    private var mineReloading = false
    private var lastMineReload = Date.distantPast
    private var bodianSynced = false
    private var edgePan: UIScreenEdgePanGestureRecognizer!

    // MARK: lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .page
        navigationItem.hidesBackButton = true

        ambient.frame = view.bounds
        ambient.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(ambient)

        buildHeader()
        buildSearchRow()
        buildBody()
        buildMiniAndTabs()

        NotificationCenter.default.addObserver(self, selector: #selector(playerStateChanged), name: .playerState, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(libraryChanged), name: .libraryChanged, object: nil)

        edgePan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgePanned(_:)))
        edgePan.edges = .left
        view.addGestureRecognizer(edgePan)

        refreshChrome()
        refreshAccountHeader()
        loadDaily()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshAccountHeader()
        miniPlayer.refresh()
        if curTab == .mine && sub == nil {
            showMineRoot()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        edgePan.isEnabled = true
    }

    // MARK: build

    private func buildHeader() {
        view.addSubview(header)

        backButton.backgroundColor = UIColor(hex: 0x000000, alpha: 0.08)
        backButton.layer.cornerRadius = 19
        backButton.layer.cornerCurve = .continuous
        backButton.tintColor = .ink
        backButton.setImage(symbolImage("chevron.left", pointSize: 15, weight: .semibold), for: .normal)
        backButton.onTap = { [weak self] in self?.goBack() }
        backButton.isHidden = true

        titleLabel.text = "首页"
        titleLabel.font = .systemFont(ofSize: 36, weight: .bold)
        titleLabel.textColor = .inkStrong
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        loginPill.setTitle("登录", for: .normal)
        loginPill.setTitleColor(.accent, for: .normal)
        loginPill.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        loginPill.backgroundColor = .pill
        loginPill.layer.cornerRadius = 16
        loginPill.contentEdgeInsets = UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14)
        loginPill.setContentHuggingPriority(.required, for: .horizontal)
        loginPill.setContentCompressionResistancePriority(.required, for: .horizontal)
        loginPill.onTap = { [weak self] in
            self?.navigationController?.pushViewController(AccountViewController(), animated: true)
        }

        avatarView.contentMode = .scaleAspectFill
        avatarView.clipsToBounds = true
        avatarView.layer.cornerRadius = 20
        avatarView.backgroundColor = .line
        avatarView.isUserInteractionEnabled = true
        avatarView.setContentHuggingPriority(.required, for: .horizontal)
        avatarView.setContentCompressionResistancePriority(.required, for: .horizontal)
        avatarView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(showAvatarMenu)))

        headStack.axis = .horizontal
        headStack.alignment = .center
        headStack.spacing = 8
        headStack.addArrangedSubview(backButton)
        headStack.addArrangedSubview(titleLabel)
        headStack.addArrangedSubview(loginPill)
        headStack.addArrangedSubview(avatarView)
        headStack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(headStack)

        NSLayoutConstraint.activate([
            headStack.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            headStack.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            headStack.topAnchor.constraint(equalTo: header.topAnchor),
            headStack.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 38),
            backButton.heightAnchor.constraint(equalToConstant: 38),
            avatarView.widthAnchor.constraint(equalToConstant: 40),
            avatarView.heightAnchor.constraint(equalToConstant: 40),
            loginPill.heightAnchor.constraint(equalToConstant: 32),
        ])
    }

    private func buildSearchRow() {
        view.addSubview(searchRow)
        searchField.placeholder = "搜索歌曲、歌手"
        searchField.font = .systemFont(ofSize: 15)
        searchField.textColor = .ink
        searchField.backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.94)
        searchField.layer.cornerRadius = 14
        searchField.layer.borderWidth = 1
        searchField.layer.borderColor = UIColor.hair.cgColor
        searchField.autocorrectionType = .no
        searchField.autocapitalizationType = .none
        searchField.clearButtonMode = .whileEditing
        searchField.returnKeyType = .search
        searchField.delegate = self
        let lead = UIView(frame: CGRect(x: 0, y: 0, width: 38, height: 46))
        let glassIcon = UIImageView(image: symbolImage("magnifyingglass", pointSize: 15, weight: .semibold))
        glassIcon.tintColor = .sub
        glassIcon.contentMode = .center
        glassIcon.frame = CGRect(x: 13, y: 13, width: 18, height: 20)
        lead.addSubview(glassIcon)
        searchField.leftView = lead
        searchField.leftViewMode = .always

        goButton.setTitle("搜索", for: .normal)
        goButton.setTitleColor(.accent, for: .normal)
        goButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        goButton.onTap = { [weak self] in
            guard let self = self else { return }
            self.performSearch(self.searchField.text ?? "")
        }

        searchField.translatesAutoresizingMaskIntoConstraints = false
        goButton.translatesAutoresizingMaskIntoConstraints = false
        searchRow.addSubview(searchField)
        searchRow.addSubview(goButton)
        NSLayoutConstraint.activate([
            searchField.leadingAnchor.constraint(equalTo: searchRow.leadingAnchor),
            searchField.topAnchor.constraint(equalTo: searchRow.topAnchor),
            searchField.bottomAnchor.constraint(equalTo: searchRow.bottomAnchor),
            goButton.trailingAnchor.constraint(equalTo: searchRow.trailingAnchor),
            goButton.centerYAnchor.constraint(equalTo: searchRow.centerYAnchor),
            goButton.widthAnchor.constraint(equalToConstant: 50),
            searchField.trailingAnchor.constraint(equalTo: goButton.leadingAnchor, constant: -4),
        ])
    }

    private func buildBody() {
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.keyboardDismissMode = .onDrag
        scrollView.delegate = self
        scrollView.backgroundColor = .clear
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 8
        contentStack.alignment = .fill
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        stackWidth = contentStack.widthAnchor.constraint(equalToConstant: 340)
        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 4),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28),
            contentStack.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            stackWidth,
        ])
    }

    private func buildMiniAndTabs() {
        miniPlayer.onOpen = { [weak self] in
            guard Player.shared.currentSong != nil else {
                Toast.show("先选一首歌播放")
                return
            }
            let vc = PlayerViewController()
            // overFullScreen：下面的首页保留在层级里，侧滑返回时才能看到首页从后面浮上来
            vc.modalPresentationStyle = .overFullScreen
            vc.onClosed = { [weak self] in self?.miniPlayer.refresh() }
            self?.present(vc, animated: true)
        }
        miniPlayer.onPlay = { [weak self] in
            guard let self = self else { return }
            if Player.shared.queue.isEmpty {
                if !self.shown.isEmpty {
                    Player.shared.start(queue: self.shown, at: 0)
                    self.miniPlayer.refresh()
                } else {
                    Toast.show("先选一首歌播放")
                }
            } else {
                Player.shared.toggle()
            }
        }
        miniPlayer.onNext = {
            if Player.shared.queue.isEmpty { Toast.show("先选一首歌播放") }
            else { Player.shared.next(auto: false) }
        }

        tabBar.onSelect = { [weak self] i in
            self?.selectTab(Tab(rawValue: i) ?? .home)
        }
        view.addSubview(tabBar)
        tabBar.setSelected(0, animated: false)

        // 先加标签栏再加迷你播放器：播放器永远压在标签栏之上（原来顺序相反，
        // 半透明的标签栏把播放器下半截「洗白」，看起来两层糊在一起）。
        view.addSubview(miniPlayer)
    }

    // MARK: layout

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = view.bounds.width
        let h = view.bounds.height
        ambient.frame = view.bounds
        let safe = view.safeAreaInsets
        let landscape = w > h
        if tabBar.vertical != landscape {
            tabBar.vertical = landscape
            tabBar.setNeedsLayout()
        }

        var areaX: CGFloat = 0
        var areaW: CGFloat = w
        let dockH: CGFloat = 62
        if landscape {
            // 横屏：左侧悬浮胶囊导轨，垂直居中
            let railW: CGFloat = 80
            let railH: CGFloat = 226
            let railX = safe.left + 10
            let topIn = max(safe.top, 8)
            let botIn = max(safe.bottom, 8)
            let railY = topIn + max(0, (h - topIn - botIn - railH) / 2)
            tabBar.frame = CGRect(x: railX, y: railY, width: railW, height: railH)
            areaX = railX + railW
            areaW = max(0, w - areaX - safe.right)
        } else {
            // 竖屏：底部悬浮液态玻璃胶囊 Dock，左右留边、悬在安全区上方
            let side: CGFloat = 18
            let dockW = min(max(240, w - side * 2), 380)
            tabBar.frame = CGRect(x: (w - dockW) / 2,
                                  y: h - max(safe.bottom - 8, 6) - dockH,
                                  width: dockW, height: dockH)
            areaX = 0
            areaW = w
        }
        tabBar.layoutIfNeeded()

        let contentW = max(100, min(areaW - 32, 720))
        let cx = areaX + (areaW - contentW) / 2

        let topPad = max(safe.top, landscape ? 10 : 22) + 6
        header.frame = CGRect(x: cx, y: topPad, width: contentW, height: 46)

        let searchY = header.frame.maxY + 4
        if !searchRow.isHidden {
            searchRow.frame = CGRect(x: cx, y: searchY, width: contentW, height: 46)
        }
        let scrollTop = searchRow.isHidden ? header.frame.maxY + 4 : searchRow.frame.maxY + 6

        // 迷你播放器停在 Dock 上方（横屏 Dock 在左侧，所以以底边为基准）
        let miniH: CGFloat = 62
        let bottomEdge = landscape ? (h - max(safe.bottom, 8)) : tabBar.frame.minY
        let miniY = bottomEdge - miniH - 10
        miniPlayer.isHidden = (miniY < scrollTop + 40)
        miniPlayer.frame = CGRect(x: cx, y: miniY, width: contentW, height: miniH)

        // 列表一直铺到屏幕底部，从悬浮 Dock 后面透过去（液态玻璃才有东西可「磨」），
        // 再用 contentInset 把最后一行顶到播放器上方，最后一项仍然能完整滚出来。
        let overlayTop = miniPlayer.isHidden ? (bottomEdge - 4) : (miniY - 4)
        let bottomInset = max(0, h - overlayTop)
        scrollView.frame = CGRect(x: areaX, y: scrollTop, width: areaW, height: max(0, h - scrollTop))
        scrollView.contentInset.bottom = bottomInset
        scrollView.verticalScrollIndicatorInsets.bottom = bottomInset
        stackWidth.constant = contentW

        view.bringSubviewToFront(tabBar)
        view.bringSubviewToFront(miniPlayer)
    }

    // MARK: chrome

    private func tint(for tab: Tab) -> UIColor {
        switch tab {
        case .home: return .accent
        case .search: return .indigo
        case .mine: return .amber
        }
    }

    private func refreshChrome() {
        let newTitle: String
        if let s = sub {
            switch s {
            case .hot: newTitle = "热歌榜"
            case .favorites: newTitle = "我的收藏"
            case .recent: newTitle = "最近播放"
            case .local: newTitle = "本地歌曲"
            case .playlist(_, let name): newTitle = name
            }
        } else {
            switch curTab {
            case .home: newTitle = "首页"
            case .search: newTitle = "搜索"
            case .mine: newTitle = "我的"
            }
        }
        if titleLabel.text != newTitle {
            if titleLabel.text != nil && titleLabel.text != "" {
                UIView.transition(with: titleLabel, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                    self.titleLabel.text = newTitle
                }
            } else {
                titleLabel.text = newTitle
            }
        }
        let showBack = (sub != nil)
        if backButton.isHidden == showBack {
            if showBack {
                backButton.isHidden = false
                backButton.alpha = 0
                backButton.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
                UIView.animate(withDuration: 0.36, delay: 0, usingSpringWithDamping: 0.68, initialSpringVelocity: 0.5,
                               options: [.allowUserInteraction, .beginFromCurrentState]) {
                    self.backButton.alpha = 1
                    self.backButton.transform = .identity
                }
            } else {
                UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction, .curveEaseIn, .beginFromCurrentState], animations: {
                    self.backButton.alpha = 0
                    self.backButton.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
                }, completion: { _ in
                    self.backButton.isHidden = true
                    self.backButton.alpha = 1
                    self.backButton.transform = .identity
                })
            }
        }
        searchRow.isHidden = (curTab != .search)
        ambient.setTint(tint(for: curTab), animated: true)
        view.setNeedsLayout()
    }

    private func refreshAccountHeader() {
        let store = Store.shared
        if store.neteaseLoggedIn {
            loginPill.isHidden = true
            avatarView.isHidden = false
            let url = store.state.profile?.avatarUrl ?? ""
            if url.isEmpty {
                avatarView.loadKey = nil
                avatarView.image = nil
            } else {
                ImageLoader.shared.load(url, into: avatarView)
            }
        } else {
            loginPill.isHidden = false
            avatarView.isHidden = true
        }
    }

    @objc private func showAvatarMenu() {
        guard Store.shared.neteaseLoggedIn else { return }
        let prof = Store.shared.state.profile
        let nick = (prof?.nickname.isEmpty == false) ? (prof?.nickname ?? "") : "我的账号"
        let ac = UIAlertController(title: nick, message: "网易云音乐 · 已登录", preferredStyle: .actionSheet)
        ac.addAction(UIAlertAction(title: "账号", style: .default) { [weak self] _ in
            self?.navigationController?.pushViewController(AccountViewController(), animated: true)
        })
        ac.addAction(UIAlertAction(title: "设置", style: .default) { [weak self] _ in
            self?.navigationController?.pushViewController(SettingsViewController(), animated: true)
        })
        ac.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(ac)
    }

    private func presentSheet(_ ac: UIAlertController) {
        if let p = ac.popoverPresentationController {
            p.sourceView = view
            p.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 90, width: 1, height: 1)
            p.permittedArrowDirections = []
        }
        present(ac, animated: true)
    }

    // MARK: notifications

    @objc private func playerStateChanged() {
        // 兜底：任何来源的通知都只在主线程碰界面
        guard Thread.isMainThread else {
            Task { @MainActor [weak self] in self?.playerStateChanged() }
            return
        }
        miniPlayer.refresh()
    }

    @objc private func libraryChanged() {
        guard Thread.isMainThread else {
            Task { @MainActor [weak self] in self?.libraryChanged() }
            return
        }
        refreshAccountHeader()
        miniPlayer.refresh()
        if curTab == .mine && sub == nil {
            scheduleMineReload()
        }
    }

    private func scheduleMineReload(force: Bool = false) {
        guard !mineReloading else { return }
        if !force && Date().timeIntervalSince(lastMineReload) < 1.5 { return }
        lastMineReload = Date()
        mineReloading = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self = self else { return }
            if self.curTab == .mine && self.sub == nil {
                self.showMineRoot()
            }
            self.mineReloading = false
        }
    }

    // MARK: tabs / navigation

    private func selectTab(_ t: Tab) {
        if curTab == t && sub == nil {
            // Tapping the active tab returns to its root (search results -> recent searches / hot board).
            if t == .search {
                gen += 1
                searchGen += 1
                showSearchHome()
            }
            return
        }
        curTab = t
        sub = nil
        gen += 1
        searchGen += 1
        tabBar.setSelected(t.rawValue, animated: true)
        refreshChrome()
        switch t {
        case .home:
            loadDaily()
        case .search:
            showSearchHome()
        case .mine:
            showMineRoot()
        }
    }

    @objc private func goBack() {
        guard let s = sub else { return }
        switch s {
        case .hot:
            sub = nil
            gen += 1
            refreshChrome()
            if let cache = dailyCache, !cache.isEmpty {
                renderSongList(cache, header: "每日推荐 · \(cache.count) 首",
                               options: SongRowView.Options(showDownload: false, showFav: true),
                               dailyBanner: true)
            } else {
                loadDaily()
            }
        case .favorites, .recent, .local, .playlist:
            curTab = .mine
            sub = nil
            gen += 1
            tabBar.setSelected(Tab.mine.rawValue, animated: false)
            showMineRoot()
        }
    }

    @objc private func edgePanned(_ g: UIScreenEdgePanGestureRecognizer) {
        // 跟手的侧滑返回：内容随手指右移并渐隐，松手时超过 30% 宽度或速度够快就返回，否则弹回
        guard sub != nil else { return }
        let w = max(1, view.bounds.width)
        let tx = max(0, g.translation(in: view).x)
        switch g.state {
        case .changed:
            scrollView.transform = CGAffineTransform(translationX: tx * 0.6, y: 0)
            scrollView.alpha = 1 - min(0.5, tx / w * 0.8)
        case .ended, .cancelled:
            let vx = g.velocity(in: view).x
            if g.state == .ended && (tx > w * 0.3 || vx > 700) {
                UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseIn], animations: {
                    self.scrollView.transform = CGAffineTransform(translationX: w * 0.4, y: 0)
                    self.scrollView.alpha = 0
                }, completion: { _ in
                    self.goBack()
                    self.scrollView.transform = .identity
                    UIView.animate(withDuration: 0.22) { self.scrollView.alpha = 1 }
                })
            } else {
                UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0,
                               options: [.allowUserInteraction]) {
                    self.scrollView.transform = .identity
                    self.scrollView.alpha = 1
                }
            }
        default:
            break
        }
    }

    // MARK: content helpers

    private func nextGen() -> Int {
        gen += 1
        return gen
    }

    private func clearContent() {
        for v in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
    }

    private func showLoading(_ text: String) {
        clearContent()
        contentStack.addArrangedSubview(LoadingStateView(text: text))
    }

    private func showMessage(_ text: String) {
        clearContent()
        contentStack.addArrangedSubview(EmptyStateView(text: text))
    }

    /// 内容进场：前几项依次淡入上浮，其余直接显示，避免长列表卡顿。
    private func animateContentIn() {
        let views = contentStack.arrangedSubviews
        for (i, v) in views.enumerated() {
            if i >= 10 { continue }
            v.alpha = 0
            v.transform = CGAffineTransform(translationX: 0, y: 16)
            UIView.animate(withDuration: 0.46, delay: Double(i) * 0.04,
                           usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                v.alpha = 1
                v.transform = .identity
            }
        }
    }

    private func sectionHeader(_ text: String, top: CGFloat = 6) -> UIView {
        let wrap = UIView()
        let l = mkLabel(text, size: 15, weight: .bold, color: .ink)
        l.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(l)
        NSLayoutConstraint.activate([
            l.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 2),
            l.trailingAnchor.constraint(lessThanOrEqualTo: wrap.trailingAnchor, constant: -2),
            l.topAnchor.constraint(equalTo: wrap.topAnchor, constant: top),
            l.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -2),
        ])
        return wrap
    }

    private func listHeaderRow(_ text: String, dotsAction: (() -> Void)?) -> UIView {
        let wrap = UIView()
        let l = mkLabel(text, size: 15, weight: .bold, color: .ink)
        l.translatesAutoresizingMaskIntoConstraints = false
        l.setContentHuggingPriority(.defaultLow, for: .horizontal)
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        wrap.addSubview(l)
        var constraints = [
            l.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 2),
            l.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 6),
            l.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -2),
        ]
        if let action = dotsAction {
            let b = ClosureButton(type: .custom)
            b.setTitle("•••", for: .normal)
            b.setTitleColor(.ink, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 18, weight: .bold)
            b.onTap = action
            b.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(b)
            constraints += [
                b.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -2),
                b.centerYAnchor.constraint(equalTo: l.centerYAnchor),
                b.widthAnchor.constraint(equalToConstant: 48),
                b.heightAnchor.constraint(equalToConstant: 32),
                l.trailingAnchor.constraint(lessThanOrEqualTo: b.leadingAnchor, constant: -4),
            ]
        } else {
            constraints.append(l.trailingAnchor.constraint(lessThanOrEqualTo: wrap.trailingAnchor, constant: -2))
        }
        NSLayoutConstraint.activate(constraints)
        return wrap
    }

    private func cardWrap(_ inner: UIView, height: CGFloat, radius: CGFloat = 18) -> UIView {
        let c = UIView()
        c.backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.96)
        c.layer.cornerRadius = radius
        c.layer.cornerCurve = .continuous
        c.layer.borderWidth = 1
        c.layer.borderColor = UIColor(hex: 0x000000, alpha: 0.05).cgColor
        c.layer.masksToBounds = true
        inner.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: c.leadingAnchor),
            inner.trailingAnchor.constraint(equalTo: c.trailingAnchor),
            inner.topAnchor.constraint(equalTo: c.topAnchor),
            inner.bottomAnchor.constraint(equalTo: c.bottomAnchor),
            c.heightAnchor.constraint(equalToConstant: height),
        ])
        return c
    }

    private func makeTapCard(height: CGFloat, radius: CGFloat = 16, padH: CGFloat = 14, padRight: CGFloat = 14,
                             onTap: @escaping () -> Void, build: (UIStackView) -> Void) -> UIControl {
        let c = TapCardControl()
        c.backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.96)
        c.layer.cornerRadius = radius
        c.layer.cornerCurve = .continuous
        c.layer.borderWidth = 1
        c.layer.borderColor = UIColor(hex: 0x000000, alpha: 0.05).cgColor
        c.layer.shadowColor = UIColor(hex: 0x1C1C1E).cgColor
        c.layer.shadowOpacity = 0.05
        c.layer.shadowRadius = 10
        c.layer.shadowOffset = CGSize(width: 0, height: 4)
        c.heightAnchor.constraint(equalToConstant: height).isActive = true
        c.addAction(UIAction { _ in onTap() }, for: .touchUpInside)
        let st = UIStackView()
        st.axis = .horizontal
        st.alignment = .center
        st.spacing = 12
        st.isUserInteractionEnabled = false
        st.isLayoutMarginsRelativeArrangement = true
        st.layoutMargins = UIEdgeInsets(top: 0, left: padH, bottom: 0, right: padRight)
        build(st)
        st.translatesAutoresizingMaskIntoConstraints = false
        c.addSubview(st)
        NSLayoutConstraint.activate([
            st.leadingAnchor.constraint(equalTo: c.leadingAnchor),
            st.trailingAnchor.constraint(equalTo: c.trailingAnchor),
            st.topAnchor.constraint(equalTo: c.topAnchor),
            st.bottomAnchor.constraint(equalTo: c.bottomAnchor),
        ])
        return c
    }

    // MARK: home

    private func loadDaily() {
        let g = nextGen()
        showLoading("正在加载每日推荐…")
        Task {
            var list: [Song] = []
            let store = Store.shared
            if store.neteaseLoggedIn {
                list += (try? await NeteaseAPI.dailySongs(cookie: store.state.cookie)) ?? []
            }
            list += (try? await BodianAPI.recommend()) ?? []
            await MainActor.run {
                guard g == self.gen, self.curTab == .home, self.sub == nil else { return }
                if list.isEmpty {
                    let locals = Store.shared.scanLocalSongs()
                    if !locals.isEmpty {
                        self.renderSongList(locals.shuffled(), header: "无网络 · 本地推荐",
                                            options: SongRowView.Options(showDownload: false, showFav: true))
                    } else {
                        self.showMessage("每日推荐加载失败，登录网易云或检查网络")
                    }
                } else {
                    self.dailyCache = list
                    self.renderSongList(list, header: "每日推荐 · \(list.count) 首",
                                        options: SongRowView.Options(showDownload: false, showFav: true),
                                        dailyBanner: true)
                }
            }
        }
    }

    private func loadHot() {
        guard curTab == .home else { return }
        sub = .hot
        refreshChrome()
        let store = Store.shared
        let opts = SongRowView.Options(showDownload: false, showFav: true)
        let cached = store.state.hotCache
        if !cached.isEmpty {
            renderSongList(cached, header: "热歌榜", options: opts)
        } else {
            showLoading("正在加载热歌榜…")
        }
        let g = nextGen()
        Task {
            do {
                let hot = try await NeteaseAPI.hotChart(limit: 100)
                let bd = (try? await BodianAPI.recommend()) ?? []
                let all = hot + bd
                if all.isEmpty { throw HTTPError("加载失败") }
                store.state.hotCache = all
                store.save()
                await MainActor.run {
                    guard g == self.gen, self.curTab == .home, self.sub == .hot else { return }
                    self.renderSongList(all, header: "热歌榜", options: opts)
                }
            } catch {
                await MainActor.run {
                    guard g == self.gen, self.curTab == .home, self.sub == .hot else { return }
                    if store.state.hotCache.isEmpty {
                        let locals = store.scanLocalSongs()
                        if !locals.isEmpty {
                            self.renderSongList(locals.shuffled(), header: "无网络 · 本地推荐", options: opts)
                            Toast.show("无网络，已推荐本地下载的歌曲")
                        } else {
                            self.showMessage("加载失败，检查网络后重试")
                        }
                    }
                }
            }
        }
    }

    // MARK: search

    private func saveRecentSearch(_ q: String) {
        var list = Store.shared.state.recentSearch.filter { $0 != q }
        list.insert(q, at: 0)
        if list.count > 3 { list = Array(list.prefix(3)) }
        Store.shared.state.recentSearch = list
        Store.shared.save()
    }

    private func showSearchHome() {
        let g = nextGen()
        clearContent()
        let recent = Store.shared.state.recentSearch
        if !recent.isEmpty {
            let head = UIStackView()
            head.axis = .horizontal
            head.alignment = .center
            let l = mkLabel("最近搜索", size: 15, weight: .bold, color: .ink)
            l.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let clear = ClosureButton(type: .custom)
            clear.setTitle("清空", for: .normal)
            clear.setTitleColor(.sub, for: .normal)
            clear.titleLabel?.font = .systemFont(ofSize: 13)
            clear.onTap = { [weak self] in
                Store.shared.state.recentSearch = []
                Store.shared.save()
                self?.showSearchHome()
            }
            head.addArrangedSubview(l)
            head.addArrangedSubview(clear)
            let wrap = UIView()
            head.translatesAutoresizingMaskIntoConstraints = false
            wrap.addSubview(head)
            NSLayoutConstraint.activate([
                head.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 2),
                head.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -2),
                head.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 6),
                head.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -2),
            ])
            contentStack.addArrangedSubview(wrap)
            for q in recent {
                let card = makeTapCard(height: 46, onTap: { [weak self] in self?.performSearch(q) }) { st in
                    let icon = UIImageView(image: symbolImage("clock.arrow.circlepath", pointSize: 14, weight: .medium))
                    icon.tintColor = .faint
                    icon.contentMode = .center
                    icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
                    st.addArrangedSubview(icon)
                    let l = mkLabel(q, size: 15, color: .ink)
                    l.setContentHuggingPriority(.defaultLow, for: .horizontal)
                    st.addArrangedSubview(l)
                }
                contentStack.addArrangedSubview(card)
            }
        }

        contentStack.addArrangedSubview(sectionHeader("热搜榜", top: 12))
        let box = UIStackView()
        box.axis = .vertical
        box.spacing = 8
        box.alignment = .fill
        box.addArrangedSubview(mkLabel("加载中…", size: 13, color: .sub))
        contentStack.addArrangedSubview(box)
        animateContentIn()

        Task {
            let terms = await NeteaseAPI.hotSearch()
            await MainActor.run {
                guard g == self.gen, self.curTab == .search, self.sub == nil else { return }
                UIView.transition(with: box, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction], animations: {
                    for v in box.arrangedSubviews {
                        box.removeArrangedSubview(v)
                        v.removeFromSuperview()
                    }
                    if terms.isEmpty {
                        let retry = ClosureButton(type: .custom)
                        retry.setTitle("热搜加载失败，点此重试", for: .normal)
                        retry.setTitleColor(.accent, for: .normal)
                        retry.titleLabel?.font = .systemFont(ofSize: 14)
                        retry.contentHorizontalAlignment = .left
                        retry.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
                        retry.backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.96)
                        retry.layer.cornerRadius = 14
                        retry.layer.cornerCurve = .continuous
                        retry.layer.borderWidth = 1
                        retry.layer.borderColor = UIColor(hex: 0x000000, alpha: 0.05).cgColor
                        retry.heightAnchor.constraint(equalToConstant: 46).isActive = true
                        retry.onTap = { [weak self] in self?.showSearchHome() }
                        box.addArrangedSubview(retry)
                        return
                    }
                    for (i, term) in terms.enumerated() {
                        let card = self.makeTapCard(height: 46, onTap: { [weak self] in self?.performSearch(term) }) { st in
                            let rankWrap = UIView()
                            rankWrap.backgroundColor = i < 3 ? UIColor.accent.withAlphaComponent(0.12) : .soft
                            rankWrap.layer.cornerRadius = 8
                            rankWrap.layer.cornerCurve = .continuous
                            rankWrap.translatesAutoresizingMaskIntoConstraints = false
                            rankWrap.widthAnchor.constraint(equalToConstant: 24).isActive = true
                            rankWrap.heightAnchor.constraint(equalToConstant: 24).isActive = true
                            let rank = mkLabel("\(i + 1)", size: 13, weight: .bold, color: i < 3 ? .accent : .sub)
                            rank.textAlignment = .center
                            rank.translatesAutoresizingMaskIntoConstraints = false
                            rankWrap.addSubview(rank)
                            NSLayoutConstraint.activate([
                                rank.centerXAnchor.constraint(equalTo: rankWrap.centerXAnchor),
                                rank.centerYAnchor.constraint(equalTo: rankWrap.centerYAnchor),
                            ])
                            st.addArrangedSubview(rankWrap)
                            let n = mkLabel(term, size: 15, color: .ink)
                            n.setContentHuggingPriority(.defaultLow, for: .horizontal)
                            st.addArrangedSubview(n)
                        }
                        box.addArrangedSubview(card)
                    }
                })
            }
        }
    }

    private func performSearch(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            Toast.show("请输入歌名或歌手")
            return
        }
        saveRecentSearch(q)
        curTab = .search
        sub = nil
        gen += 1
        searchGen += 1
        let sg = searchGen
        tabBar.setSelected(Tab.search.rawValue, animated: true)
        refreshChrome()
        searchField.text = q
        searchField.resignFirstResponder()
        showLoading("正在搜索「\(q)」…")
        Task {
            let netTask = Task { (try? await NeteaseAPI.search(q, limit: 30)) ?? [] }
            let bdTask = Task { (try? await BodianAPI.search(q, limit: 30)) ?? [] }
            let net = await netTask.value
            let bd = await bdTask.value
            let list = mergeSearch(net, bd)
            await MainActor.run {
                guard sg == self.searchGen, self.curTab == .search, self.sub == nil else { return }
                if list.isEmpty {
                    self.showMessage("搜索失败，换个关键词试试")
                } else {
                    self.renderSongList(list, header: "「\(q)」的搜索结果",
                                        options: SongRowView.Options(showDownload: true, showFav: true))
                }
            }
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        performSearch(textField.text ?? "")
        return true
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        guard textField === searchField else { return }
        UIView.animate(withDuration: 0.24, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.searchField.backgroundColor = .white
            self.searchField.layer.borderColor = UIColor.accent.withAlphaComponent(0.55).cgColor
            self.searchField.layer.shadowColor = UIColor.accent.cgColor
            self.searchField.layer.shadowOpacity = 0.18
            self.searchField.layer.shadowRadius = 10
            self.searchField.layer.shadowOffset = CGSize(width: 0, height: 4)
        }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        guard textField === searchField else { return }
        UIView.animate(withDuration: 0.24, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.searchField.backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.94)
            self.searchField.layer.borderColor = UIColor.hair.cgColor
            self.searchField.layer.shadowOpacity = 0
        }
    }

    // MARK: mine

    private func showMineRoot() {
        curTab = .mine
        sub = nil
        refreshChrome()
        clearContent()
        let store = Store.shared
        let favs = dedupeSongs(store.state.favorites)
        let hist = store.state.recent
        let locals = store.scanLocalSongs()
        DownloadManager.shared.repairLocalArt()

        let e1 = EntryRowView(title: "我的收藏", sub: "\(favs.count) 首 · 网易云+波点合并",
                              symbol: "heart.fill", tint: .accent)
        e1.onTap = { [weak self] in self?.openFavorites() }
        contentStack.addArrangedSubview(cardWrap(e1, height: 74))

        let e2 = EntryRowView(title: "最近播放", sub: "\(hist.count) 首",
                              symbol: "clock.fill", tint: .indigo)
        e2.onTap = { [weak self] in self?.openRecent() }
        contentStack.addArrangedSubview(cardWrap(e2, height: 74))

        let e3 = EntryRowView(title: "本地歌曲", sub: "\(locals.count) 首已下载",
                              symbol: "arrow.down.circle.fill", tint: .green)
        e3.onTap = { [weak self] in self?.openLocal() }
        contentStack.addArrangedSubview(cardWrap(e3, height: 74))

        let e4 = EntryRowView(title: "设置", sub: "播放模式：\(PlayMode.name(store.state.settings.mode))",
                              symbol: "gearshape.fill", tint: .sub)
        e4.onTap = { [weak self] in
            self?.navigationController?.pushViewController(SettingsViewController(), animated: true)
        }
        contentStack.addArrangedSubview(cardWrap(e4, height: 74))

        contentStack.addArrangedSubview(sectionHeader("网易云我的歌单", top: 12))
        let hintWrap = UIView()
        let hint = mkLabel("", size: 13, color: .sub, lines: 0)
        hint.translatesAutoresizingMaskIntoConstraints = false
        hintWrap.addSubview(hint)
        NSLayoutConstraint.activate([
            hint.leadingAnchor.constraint(equalTo: hintWrap.leadingAnchor, constant: 2),
            hint.trailingAnchor.constraint(equalTo: hintWrap.trailingAnchor, constant: -2),
            hint.topAnchor.constraint(equalTo: hintWrap.topAnchor, constant: 2),
            hint.bottomAnchor.constraint(equalTo: hintWrap.bottomAnchor, constant: -8),
        ])
        contentStack.addArrangedSubview(hintWrap)
        if !store.neteaseLoggedIn {
            hint.text = "登录网易云账号后，这里会同步你的歌单和收藏"
        } else {
            hint.text = "正在同步歌单…"
            loadCloudPlaylists(hint: hint, hintWrap: hintWrap)
        }
        if store.bodianLoggedIn { syncBodianFavs() }
        animateContentIn()
    }

    private func loadCloudPlaylists(hint: UILabel, hintWrap: UIView) {
        let store = Store.shared
        let cookie = store.state.cookie
        let g = gen
        let tabAtStart = curTab
        var uid = store.state.profile?.userId ?? ""
        Task {
            do {
                if uid.isEmpty, let p = await NeteaseAPI.account(cookie: cookie) {
                    uid = p.userId
                }
                if uid.isEmpty { throw HTTPError("无法获取账号信息") }
                let lists = try await NeteaseAPI.userPlaylists(uid: uid, cookie: cookie)
                await MainActor.run {
                    guard self.curTab == .mine, self.sub == nil, self.gen == g, tabAtStart == .mine,
                          hintWrap.superview != nil else { return }
                    let visible = lists.filter { !$0.name.contains("喜欢的音乐") }
                    if visible.isEmpty {
                        hint.text = "没有找到歌单"
                        return
                    }
                    hint.text = ""
                    for (i, pl) in visible.enumerated() {
                        let card = self.makePlaylistRow(pl)
                        card.alpha = 0
                        card.transform = CGAffineTransform(translationX: 0, y: 14)
                        self.contentStack.addArrangedSubview(card)
                        UIView.animate(withDuration: 0.42, delay: min(Double(i), 8) * 0.04,
                                       usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4,
                                       options: [.allowUserInteraction, .beginFromCurrentState]) {
                            card.alpha = 1
                            card.transform = .identity
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    guard self.curTab == .mine, self.sub == nil, self.gen == g, hintWrap.superview != nil else { return }
                    hint.text = "歌单同步失败，检查网络或重新登录"
                }
            }
        }
    }

    private func makePlaylistRow(_ pl: PlaylistInfo) -> UIView {
        let cover = UIImageView()
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.layer.cornerRadius = 8
        cover.backgroundColor = .line
        cover.translatesAutoresizingMaskIntoConstraints = false
        cover.widthAnchor.constraint(equalToConstant: 56).isActive = true
        cover.heightAnchor.constraint(equalToConstant: 56).isActive = true
        if !pl.cover.isEmpty { ImageLoader.shared.load(pl.cover, into: cover) }

        let card = makeTapCard(height: 72, radius: 16, padH: 10, padRight: 10, onTap: { [weak self] in
            self?.openPlaylist(id: pl.id, name: pl.name)
        }) { st in
            st.spacing = 12
            st.addArrangedSubview(cover)
            let col = UIStackView()
            col.axis = .vertical
            col.alignment = .leading
            col.spacing = 3
            let name = mkLabel(pl.name, size: 16, color: .inkStrong)
            name.setContentHuggingPriority(.defaultLow, for: .horizontal)
            col.addArrangedSubview(name)
            col.addArrangedSubview(mkLabel("\(pl.count) 首", size: 12, color: .sub))
            st.addArrangedSubview(col)
            let chev = mkLabel("›", size: 22, color: .faint)
            chev.widthAnchor.constraint(equalToConstant: 14).isActive = true
            st.addArrangedSubview(chev)
        }
        return card
    }

    private func syncBodianFavs() {
        guard Store.shared.bodianLoggedIn else {
            bodianSynced = false
            return
        }
        if bodianSynced { return }
        bodianSynced = true
        Task {
            guard let songs = try? await BodianAPI.likedSongs(), !songs.isEmpty else { return }
            await MainActor.run {
                Store.shared.mergeFavorites(songs)
                if self.curTab == .mine && self.sub == nil {
                    self.showMineRoot()
                }
            }
        }
    }

    private func openFavorites() {
        curTab = .mine
        sub = .favorites
        gen += 1
        refreshChrome()
        let list = dedupeSongs(Store.shared.state.favorites)
        if list.isEmpty {
            showMessage("还没有收藏的歌曲\n在歌曲右侧点 ♡ 就能收藏")
        } else {
            renderSongList(list, header: "我的收藏 · \(list.count) 首",
                           options: SongRowView.Options(showDownload: true, showFav: true, showMore: true),
                           favMenu: true, filterable: true)
        }
    }

    private func openRecent() {
        curTab = .mine
        sub = .recent
        gen += 1
        refreshChrome()
        let list = Store.shared.state.recent
        if list.isEmpty {
            showMessage("还没有播放记录")
        } else {
            renderSongList(list, header: "最近播放 · \(list.count) 首",
                           options: SongRowView.Options(showDownload: true, showFav: true))
        }
    }

    private func openLocal() {
        curTab = .mine
        sub = .local
        gen += 1
        refreshChrome()
        let list = Store.shared.scanLocalSongs()
        if list.isEmpty {
            showMessage("还没有下载的歌曲\n去「我的收藏」右上角 ••• 下载全部")
        } else {
            renderSongList(list, header: "本地歌曲 · \(list.count) 首",
                           options: SongRowView.Options(showDownload: false, showFav: true),
                           filterable: true)
        }
    }

    private func openPlaylist(id: String, name: String) {
        curTab = .mine
        sub = .playlist(id: id, name: name)
        refreshChrome()
        let g = nextGen()
        showLoading("正在加载歌单…")
        Task {
            do {
                let r = try await NeteaseAPI.playlistSongs(id: id)
                await MainActor.run {
                    guard g == self.gen, self.curTab == .mine, self.sub == .playlist(id: id, name: name) else { return }
                    if r.songs.isEmpty {
                        self.showMessage("歌单是空的")
                    } else {
                        self.renderSongList(r.songs, header: "\(name) · \(r.songs.count) 首",
                                            options: SongRowView.Options(showDownload: true, showFav: true),
                                            filterable: true)
                    }
                }
            } catch {
                await MainActor.run {
                    guard g == self.gen, self.curTab == .mine else { return }
                    self.showMessage("歌单加载失败")
                }
            }
        }
    }

    // MARK: song list

    private func renderSongList(_ input: [Song], header: String, options: SongRowView.Options,
                                dailyBanner: Bool = false, favMenu: Bool = false, filterable: Bool = false) {
        clearContent()
        let list = dedupeSongs(input)
        shown = list

        if dailyBanner {
            let banner = HotBannerView(title: "热歌榜", sub: "点这里查看热歌榜")
            banner.onTap = { [weak self] in self?.loadHot() }
            contentStack.addArrangedSubview(banner)
            contentStack.setCustomSpacing(12, after: banner)
        }

        var dotsAction: (() -> Void)?
        if favMenu {
            dotsAction = { [weak self] in self?.showFavMenu(list) }
        }
        contentStack.addArrangedSubview(listHeaderRow(header, dotsAction: dotsAction))

        let rowsStack = UIStackView()
        rowsStack.axis = .vertical
        rowsStack.spacing = 8
        rowsStack.alignment = .fill

        func fillRows(_ rows: [Song]) {
            for v in rowsStack.arrangedSubviews {
                rowsStack.removeArrangedSubview(v)
                v.removeFromSuperview()
            }
            if rows.isEmpty {
                let l = mkLabel("没有找到歌曲", size: 14, color: .sub)
                l.textAlignment = .center
                l.heightAnchor.constraint(equalToConstant: 64).isActive = true
                rowsStack.addArrangedSubview(l)
                return
            }
            for (i, s) in rows.enumerated() {
                rowsStack.addArrangedSubview(self.makeSongCard(s, queue: rows, index: i, options: options, favMenu: favMenu))
            }
        }

        if filterable && list.count > 10 {
            let f = UITextField()
            f.placeholder = "在歌单里搜索歌曲"
            f.font = .systemFont(ofSize: 14)
            f.textColor = .ink
            f.backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.96)
            f.layer.cornerRadius = 14
            f.layer.cornerCurve = .continuous
            f.layer.borderWidth = 1
            f.layer.borderColor = UIColor.hair.cgColor
            f.autocorrectionType = .no
            f.autocapitalizationType = .none
            f.clearButtonMode = .whileEditing
            f.returnKeyType = .search
            let lead = UIView(frame: CGRect(x: 0, y: 0, width: 36, height: 44))
            let icon = UIImageView(image: symbolImage("magnifyingglass", pointSize: 14, weight: .semibold))
            icon.tintColor = .sub
            icon.contentMode = .center
            icon.frame = CGRect(x: 12, y: 12, width: 18, height: 20)
            lead.addSubview(icon)
            f.leftView = lead
            f.leftViewMode = .always
            f.addAction(UIAction { [weak f] _ in
                let q = (f?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if q.isEmpty {
                    fillRows(list)
                } else {
                    fillRows(list.filter {
                        $0.name.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q)
                    })
                }
            }, for: .editingChanged)
            f.translatesAutoresizingMaskIntoConstraints = false
            f.heightAnchor.constraint(equalToConstant: 44).isActive = true
            contentStack.addArrangedSubview(f)
        }

        contentStack.addArrangedSubview(rowsStack)
        fillRows(list)
        animateContentIn()
    }

    private func makeSongCard(_ song: Song, queue: [Song], index: Int, options: SongRowView.Options, favMenu: Bool) -> UIView {
        var opts = options
        if favMenu { opts.showMore = true }
        let row = SongRowView(song: song, options: opts)
        row.onTap = { [weak self] in self?.play(queue, at: index) }
        row.onDownload = { [weak self, weak row] in
            guard let self = self, let r = row else { return }
            self.downloadSong(song, row: r)
        }
        row.onFav = { [weak self, weak row] in
            self?.toggleFav(song, row: row)
        }
        if favMenu {
            row.onMore = { [weak self] in self?.showSongMenu(song) }
        }
        return cardWrap(row, height: 76)
    }

    // MARK: actions

    private func play(_ list: [Song], at index: Int) {
        guard index >= 0 && index < list.count else { return }
        Player.shared.start(queue: list, at: index)
        miniPlayer.refresh()
    }

    private func downloadSong(_ song: Song, row: SongRowView?) {
        if Store.shared.isDownloaded(song) {
            Toast.show("已下载到本地")
            return
        }
        row?.setDownloadState(.busy)
        Task {
            do {
                _ = try await DownloadManager.shared.download(song: song)
                await MainActor.run {
                    row?.setDownloadState(.done)
                    Toast.show("已下载：\(song.name)")
                }
            } catch {
                await MainActor.run {
                    row?.setDownloadState(Store.shared.isDownloaded(song) ? .done : .normal)
                    Toast.show("下载失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func toggleFav(_ song: Song, row: SongRowView?) {
        let on = !Store.shared.isFav(song)
        Store.shared.setFavorite(song, on: on)
        row?.refreshFav()
        Toast.show(on ? "已收藏" : "已取消收藏")
        if song.source == 0 && Store.shared.neteaseLoggedIn {
            let cookie = Store.shared.state.cookie
            Task {
                _ = try? await NeteaseAPI.likeSong(id: song.id, like: on, cookie: cookie)
            }
        }
    }

    private func showSongMenu(_ song: Song) {
        let ac = UIAlertController(title: song.name, message: song.artist.isEmpty ? nil : song.artist, preferredStyle: .actionSheet)
        if song.source != 2 {
            if Store.shared.isDownloaded(song) {
                ac.addAction(UIAlertAction(title: "删除本地下载", style: .destructive) { _ in
                    _ = DownloadManager.shared.delete(song: song)
                    Toast.show("已删除本地文件")
                })
            } else {
                ac.addAction(UIAlertAction(title: "下载这首歌", style: .default) { [weak self] _ in
                    self?.downloadSong(song, row: nil)
                })
            }
        }
        let favOn = Store.shared.isFav(song)
        ac.addAction(UIAlertAction(title: favOn ? "取消收藏" : "收藏这首歌", style: .default) { [weak self] _ in
            self?.toggleFav(song, row: nil)
        })
        ac.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(ac)
    }

    private func showFavMenu(_ list: [Song]) {
        let done = list.filter { Store.shared.isDownloaded($0) }.count
        let ac = UIAlertController(title: "我的收藏",
                                   message: "共 \(list.count) 首 · 已下载 \(done) 首到本地",
                                   preferredStyle: .actionSheet)
        ac.addAction(UIAlertAction(title: "下载全部歌曲", style: .default) { [weak self] _ in
            self?.downloadAll(list)
        })
        ac.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentSheet(ac)
    }

    private func downloadAll(_ list: [Song]) {
        Toast.show("开始下载收藏歌曲…")
        Task {
            let r = await DownloadManager.shared.downloadAll(list) { msg in
                Toast.show(msg)
            }
            await MainActor.run {
                var msg = "下载完成：新下载 \(r.ok) 首，已有 \(r.skip) 首"
                if r.fail > 0 { msg += "，失败 \(r.fail) 首" }
                Toast.show(msg)
            }
        }
    }

    // MARK: scroll

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        searchField.resignFirstResponder()
    }
}
