import UIKit

/// 热搜榜单条目：每条都是独立的白色圆角方块卡片（与首页歌曲卡片同款外观），
/// 不显示序号，第 1 名带「热」标签，按下整卡高亮并轻微回弹。
final class HotSearchRowControl: UIControl {
    var onTap: (() -> Void)?
    private let highlightView = UIView()
    private let termLabel = UILabel()
    private let hotTag = UILabel()
    private let chevron = UIImageView()

    init(rank: Int, term: String) {
        super.init(frame: .zero)
        let top3 = rank <= 3
        let top1 = rank == 1

        // 与首页 SongCardView 一致的卡片外观：白色半透明底 + 圆角 18 + 细描边
        backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.96)
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = UIColor(hex: 0x000000, alpha: 0.05).cgColor
        layer.masksToBounds = true

        highlightView.backgroundColor = UIColor(hex: 0x000000, alpha: 0.05)
        highlightView.alpha = 0
        highlightView.isUserInteractionEnabled = false
        addSubview(highlightView)

        termLabel.text = term
        termLabel.font = .systemFont(ofSize: top1 ? 15.5 : 15, weight: top3 ? .semibold : .medium)
        termLabel.textColor = top3 ? .inkStrong : .ink
        termLabel.lineBreakMode = .byTruncatingTail
        termLabel.isUserInteractionEnabled = false
        addSubview(termLabel)

        if top1 {
            hotTag.text = "热"
            hotTag.font = .systemFont(ofSize: 10, weight: .bold)
            hotTag.textColor = .white
            hotTag.backgroundColor = .inkStrong
            hotTag.textAlignment = .center
            hotTag.layer.cornerRadius = 6
            hotTag.layer.cornerCurve = .continuous
            hotTag.layer.masksToBounds = true
            hotTag.isUserInteractionEnabled = false
            addSubview(hotTag)
        }

        chevron.image = symbolImage("chevron.right", pointSize: 12, weight: .semibold)
        chevron.tintColor = .faint
        chevron.contentMode = .center
        chevron.isUserInteractionEnabled = false
        addSubview(chevron)

        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        heightAnchor.constraint(equalToConstant: 64).isActive = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            UIView.animate(withDuration: isHighlighted ? 0.12 : 0.3, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
                self.highlightView.alpha = self.isHighlighted ? 1 : 0
                let s: CGFloat = self.isHighlighted ? 0.985 : 1
                self.transform = CGAffineTransform(scaleX: s, y: s)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        highlightView.frame = bounds
        let w = bounds.width, h = bounds.height
        let chevSide: CGFloat = 18
        chevron.frame = CGRect(x: w - 16 - chevSide, y: (h - chevSide) / 2, width: chevSide, height: chevSide)
        var right = chevron.frame.minX - 8
        if hotTag.superview != nil {
            let tw: CGFloat = 20, th: CGFloat = 16
            hotTag.frame = CGRect(x: right - tw, y: (h - th) / 2, width: tw, height: th)
            right -= tw + 8
        }
        let textX: CGFloat = 18
        termLabel.frame = CGRect(x: textX, y: 0, width: max(0, right - textX), height: h)
    }

    @objc private func tapped() {
        Haptic.light()
        onTap?()
    }
}

/// Root screen: 首页 / 搜索 / 我的 tabs, the header with the account pill, the mini player and the tab bar.
/// 头像菜单：锚定在头像左下方的自定义 Liquid Glass 弹窗，带弹出 / 收起动画，点击空白处关闭。
final class AvatarMenuView: UIView {
    var onAccount: (() -> Void)?
    var onSettings: (() -> Void)?
    var onDismiss: (() -> Void)?

    private let dim = UIView()
    private let card = UIView()
    private let cardBg = GlassBackground(interactive: false)
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private let accountButton = ClosureButton(type: .custom)
    private let settingsButton = ClosureButton(type: .custom)
    private let cardSize = CGSize(width: 236, height: 194)
    private var cardAnchor: CGPoint = .zero
    private var closing = false

    init(title: String, subtitle: String) {
        super.init(frame: .zero)
        backgroundColor = .clear

        dim.backgroundColor = UIColor(hex: 0x000000, alpha: 0.16)
        dim.alpha = 0
        dim.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissTapped)))
        addSubview(dim)

        card.backgroundColor = .clear
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.18
        card.layer.shadowRadius = 24
        card.layer.shadowOffset = CGSize(width: 0, height: 12)
        // 以右上角为锚点：从头像左下角附近弹出来
        card.layer.anchorPoint = CGPoint(x: 1, y: 0)
        addSubview(card)

        cardBg.clipsToBounds = true
        // iOS 26 的 UIGlassEffect 不认 layer.cornerRadius，必须走 cornerConfiguration
        cardBg.setCornerRadius(26)
        card.addSubview(cardBg)

        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 18, weight: .bold)
        titleLabel.textColor = .inkStrong
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        card.addSubview(titleLabel)

        subLabel.text = subtitle
        subLabel.font = .systemFont(ofSize: 13)
        subLabel.textColor = .sub
        subLabel.textAlignment = .center
        subLabel.lineBreakMode = .byTruncatingTail
        card.addSubview(subLabel)

        accountButton.setTitle("账号", for: .normal)
        settingsButton.setTitle("设置", for: .normal)
        for b in [accountButton, settingsButton] {
            b.setTitleColor(.ink, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
            b.backgroundColor = UIColor(hex: 0x8E8E93, alpha: 0.16)
            b.layer.cornerRadius = 22
            b.layer.cornerCurve = .continuous
            b.addSpringPress(scale: 0.96)
            card.addSubview(b)
        }
        accountButton.onTap = { [weak self] in self?.onAccount?() }
        settingsButton.onTap = { [weak self] in self?.onSettings?() }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        dim.frame = bounds
        let w = cardSize.width, h = cardSize.height
        let x = min(max(14, cardAnchor.x - w), max(14, bounds.width - w - 14))
        let y = min(max(14, cardAnchor.y), max(14, bounds.height - h - 14))
        card.bounds = CGRect(origin: .zero, size: cardSize)
        // anchorPoint = (1, 0)：position 即卡片右上角，弹出动画从头像左下角附近展开
        card.layer.position = CGPoint(x: x + w, y: y)
        card.layer.shadowPath = UIBezierPath(roundedRect: card.bounds, cornerRadius: 26).cgPath
        cardBg.frame = card.bounds
        titleLabel.frame = CGRect(x: 18, y: 20, width: w - 36, height: 22)
        subLabel.frame = CGRect(x: 18, y: 45, width: w - 36, height: 17)
        accountButton.frame = CGRect(x: 16, y: 78, width: w - 32, height: 44)
        settingsButton.frame = CGRect(x: 16, y: 132, width: w - 32, height: 44)
    }

    func present(in window: UIWindow, anchor: CGRect) {
        frame = window.bounds
        window.addSubview(self)
        cardAnchor = CGPoint(x: anchor.maxX, y: anchor.maxY + 8)
        layoutIfNeeded()
        dim.alpha = 0
        card.alpha = 0
        card.transform = CGAffineTransform(scaleX: 0.72, y: 0.72).translatedBy(x: 0, y: -10)
        UIView.animate(withDuration: 0.46, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.55,
                       options: [.allowUserInteraction]) {
            self.dim.alpha = 1
            self.card.alpha = 1
            self.card.transform = .identity
        }
        Haptic.light()
    }

    func dismissMenu() {
        guard !closing else { return }
        closing = true
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .curveEaseIn], animations: {
            self.dim.alpha = 0
            self.card.alpha = 0
            self.card.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        }, completion: { _ in
            self.removeFromSuperview()
            self.onDismiss?()
        })
    }

    @objc private func dismissTapped() { dismissMenu() }
}

/// 可复用歌曲列表容器：只创建可视区域上下各一屏左右的 SongCardView，
/// 离开视口就回收到池子复用，避免长列表一次性把所有行和封面都建出来。
final class SongListView: UIView {
    var onNeedCard: ((Song) -> SongCardView)?
    var onBindCard: ((SongCardView, Int, Song) -> Void)?
    private(set) var rows: [Song] = []
    private let rowHeight: CGFloat = 76
    private let spacing: CGFloat = 8
    private var heightConstraint: NSLayoutConstraint!
    private var visibleCards: [Int: SongCardView] = [:]
    private var recycled: [SongCardView] = []
    private var coverPrefetchTickets: [Int: ImageLoader.Ticket] = [:]
    private var prefetchAttempted = Set<Int>()
    private let emptyLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        clipsToBounds = false
        heightConstraint = heightAnchor.constraint(equalToConstant: 64)
        heightConstraint.isActive = true
        emptyLabel.text = "没有找到歌曲"
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = .sub
        emptyLabel.textAlignment = .center
        emptyLabel.isHidden = true
        addSubview(emptyLabel)
    }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private var contentHeight: CGFloat {
        rows.isEmpty ? 64 : CGFloat(rows.count) * rowHeight + CGFloat(max(0, rows.count - 1)) * spacing
    }

    /// 当前视口顶部正在看的那一行（索引 + 歌曲 key），列表内容变化后用它把同一首歌锚定在原位置。
    func viewportAnchor(in scrollView: UIScrollView) -> (index: Int, key: String)? {
        guard !rows.isEmpty, bounds.width > 0 else { return nil }
        let rect = scrollView.convert(scrollView.bounds, to: self)
        let step = rowHeight + spacing
        let idx = max(0, min(rows.count - 1, Int(floor(max(0, rect.minY) / step))))
        return (idx, rows[idx].key)
    }

    /// 替换数据源后恢复视口：同一首歌在新列表里的位置变了（前面增删了行）就按行差补偿偏移，
    /// 不再让 scrollView 因为内容高度变化被夹回顶部，也不会丢掉用户当前的滚动位置。
    func restoreViewport(anchor: (index: Int, key: String)?, oldOffset: CGPoint, in scrollView: UIScrollView) {
        var targetY = oldOffset.y
        if let a = anchor, let newIndex = rows.firstIndex(where: { $0.key == a.key }) {
            let step = rowHeight + spacing
            targetY += CGFloat(newIndex - a.index) * step
        }
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
        targetY = min(max(targetY, -scrollView.adjustedContentInset.top), maxY)
        let cur = scrollView.contentOffset
        if abs(cur.y - targetY) > 0.5 || abs(cur.x - oldOffset.x) > 0.5 {
            scrollView.setContentOffset(CGPoint(x: oldOffset.x, y: targetY), animated: false)
        }
    }

    private func cancelAllCoverPrefetches() {
        for (_, ticket) in coverPrefetchTickets { ImageLoader.shared.cancel(ticket) }
        coverPrefetchTickets.removeAll()
        prefetchAttempted.removeAll()
    }

    /// 只提前准备视口之后 6 张，避免快速滚动时把整份推荐列表都下载一遍。
    private func prefetchCovers(after lastVisible: Int) {
        guard lastVisible >= 0, lastVisible + 1 < rows.count else {
            cancelAllCoverPrefetches()
            return
        }
        let end = min(rows.count - 1, lastVisible + 6)
        let wanted = Set((lastVisible + 1)...end)
        let expired = coverPrefetchTickets.keys.filter { !wanted.contains($0) }
        for index in expired {
            if let ticket = coverPrefetchTickets.removeValue(forKey: index) {
                ImageLoader.shared.cancel(ticket)
            }
        }
        prefetchAttempted.formIntersection(wanted)
        for index in wanted where visibleCards[index] == nil && !prefetchAttempted.contains(index) {
            prefetchAttempted.insert(index)
            coverPrefetchTickets[index] = Services.prefetchCover(for: rows[index], size: 120)
        }
    }

    func setRows(_ newRows: [Song], scrollView: UIScrollView) {
        let oldRows = rows
        let oldOffset = scrollView.contentOffset
        let anchor = viewportAnchor(in: scrollView)
        cancelAllCoverPrefetches()
        rows = newRows
        // 原地刷新时，同一位置还是同一首歌的可见卡片直接保留，避免封面闪一下；其余回收复用
        let dropped = visibleCards.filter { entry in
            !(entry.key < newRows.count && entry.key < oldRows.count && oldRows[entry.key].key == newRows[entry.key].key)
        }
        for (index, card) in dropped {
            card.removeFromSuperview()
            recycled.append(card)
            visibleCards.removeValue(forKey: index)
        }
        heightConstraint.constant = contentHeight
        emptyLabel.isHidden = !rows.isEmpty
        setNeedsLayout()
        superview?.setNeedsLayout()
        scrollView.setNeedsLayout()
        scrollView.layoutIfNeeded()
        restoreViewport(anchor: anchor, oldOffset: oldOffset, in: scrollView)
        // 保留的卡片也要重绑闭包（队列快照可能已变化）；若封面地址变化 / 之前没加载出来，这里补一次加载
        for (index, card) in visibleCards where index < rows.count {
            onBindCard?(card, index, rows[index])
            card.row.loadCoverIfNeeded()
        }
        updateVisible(in: scrollView, force: true)
    }

    func recycleAll() {
        cancelAllCoverPrefetches()
        for (_, card) in visibleCards {
            card.removeFromSuperview()
            recycled.append(card)
        }
        visibleCards.removeAll()
        rows = []
        heightConstraint.constant = 64
        emptyLabel.isHidden = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        emptyLabel.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 64)
        frameCards()
    }

    private func frameCards() {
        guard bounds.width > 0 else { return }
        let step = rowHeight + spacing
        for (index, card) in visibleCards {
            card.frame = CGRect(x: 0, y: CGFloat(index) * step, width: bounds.width, height: rowHeight)
        }
    }

    /// 根据外层 scrollView 当前可视区域回收 / 创建卡片。
    func updateVisible(in scrollView: UIScrollView, force: Bool = false) {
        if !force, superview == nil { return }
        guard !rows.isEmpty else {
            cancelAllCoverPrefetches()
            for (_, card) in visibleCards {
                card.removeFromSuperview()
                recycled.append(card)
            }
            visibleCards.removeAll()
            return
        }
        let rect = scrollView.convert(scrollView.bounds, to: self).insetBy(dx: 0, dy: -360)
        let step = rowHeight + spacing
        if rect.maxY < 0 || rect.minY > contentHeight {
            cancelAllCoverPrefetches()
            for (_, card) in visibleCards {
                card.removeFromSuperview()
                recycled.append(card)
            }
            visibleCards.removeAll()
            return
        }
        let first = max(0, min(rows.count - 1, Int(floor(max(0, rect.minY) / step))))
        let last = max(0, min(rows.count - 1, Int(floor(max(0, rect.maxY) / step))))
        let outside = visibleCards.filter { entry in entry.key < first || entry.key > last }
        for (index, card) in outside {
            card.removeFromSuperview()
            recycled.append(card)
            visibleCards.removeValue(forKey: index)
        }
        if first > last {
            frameCards()
            return
        }
        for i in first...last where visibleCards[i] == nil {
            let card: SongCardView
            if let reuse = recycled.popLast() {
                card = reuse
            } else if let made = onNeedCard?(rows[i]) {
                card = made
            } else {
                continue
            }
            card.frame = CGRect(x: 0, y: CGFloat(i) * step, width: max(1, bounds.width), height: rowHeight)
            if card.superview !== self { addSubview(card) }
            visibleCards[i] = card
            onBindCard?(card, i, rows[i])
            card.row.loadCoverIfNeeded()
        }
        // 滚动停止 / 列表刷新时补扫一次可视区域，重试之前加载失败的封面
        if force {
            for i in first...last {
                visibleCards[i]?.row.loadCoverIfNeeded()
            }
        }
        prefetchCovers(after: last)
        frameCards()
    }

    func refreshFav() {
        for (_, card) in visibleCards { card.row.refreshFav() }
    }
}

final class MainViewController: UIViewController, UIScrollViewDelegate, UITextFieldDelegate, UIGestureRecognizerDelegate {

    enum Tab: Int { case home = 0, search = 1, mine = 2 }
    enum SubPage: Equatable {
        case favorites
        case recent
        case local
        case searchResults
    }

    // MARK: views

    private let header = UIView()
    private let headStack = UIStackView()
    private let backButton = GlassIconButton(symbol: "chevron.left", pointSize: 15, weight: .semibold,
                                             tint: .ink, style: .regular)
    private let titleLabel = UILabel()
    private let loginPill = ClosureButton(type: .custom)
    private let avatarView = UIImageView()
    private var avatarMenu: AvatarMenuView?

    private let searchRow = UIView()
    private let searchField = UITextField()
    private let goButton = ClosureButton(type: .custom)

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private var stackWidth: NSLayoutConstraint!

    private let miniPlayer = MiniPlayerView()
    private let tabBar = TabBarView()

    // MARK: state

    private var curTab: Tab = .home
    private var sub: SubPage? = nil
    private var shown: [Song] = []
    /// 本次打开 App 的首页推荐快照：网易云日推一天只换一次，取到后同时落盘，
    /// 切到其他页面再回到首页时保持同一批歌曲与顺序；跨过北京时间 6:00 才会重新推荐。
    private var dailySongs: [Song]?
    /// 本次推荐是否来自离线本地兜底（用于标题提示与 Toast）
    private var dailyOffline = false
    private var dailyLoading = false
    private var dailyLoadToken = 0
    /// 上次已知的网易云登录状态：用来判断「刚刚登录」，登录后把首页兜底推荐换成网易云日推
    private var lastNeteaseLoggedIn = false
    private var gen = 0
    private var searchGen = 0
    private var mineReloading = false
    private var lastMineReload = Date.distantPast
    private var bodianSynced = false
    private var neteaseFavSyncing = false
    private var neteaseFavSyncedAt = Date.distantPast
    private weak var activeListView: SongListView?
    private weak var activeHeaderLabel: UILabel?
    /// 滚动中被推迟的原地刷新：等手指抬起 / 惯性减速结束后再应用，避免滚动途中列表被重置位置
    private var pendingListRefresh: (list: [Song], header: String?)?
    private var edgePan: UIScreenEdgePanGestureRecognizer!

    // MARK: lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .page
        navigationItem.hidesBackButton = true

        buildHeader()
        buildSearchRow()
        buildBody()
        buildMiniAndTabs()
        lastNeteaseLoggedIn = Store.shared.neteaseLoggedIn
        syncNeteaseFavs()
        if Store.shared.bodianLoggedIn { syncBodianFavs() }

        NotificationCenter.default.addObserver(self, selector: #selector(playerStateChanged), name: .playerState, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(libraryChanged), name: .libraryChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(favoritesChanged), name: .favoritesChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appReturnedToForeground), name: .foregroundRefresh, object: nil)

        edgePan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgePanned(_:)))
        edgePan.edges = .left
        edgePan.delegate = self
        view.addGestureRecognizer(edgePan)
        // 边缘侧滑优先于列表滚动，解决左侧内容区滑不动返回的问题
        scrollView.panGestureRecognizer.require(toFail: edgePan)

        refreshChrome()
        refreshAccountHeader()
        showHome()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshAccountHeader()
        miniPlayer.refresh()
        syncNeteaseFavs()
        if curTab == .mine && sub == nil {
            showMineRoot()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        edgePan.isEnabled = true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === edgePan {
            // 只有进入二级页面（收藏 / 最近 / 本地）时，左边缘侧滑才用来返回
            return sub != nil
        }
        return true
    }

    // MARK: build

    private func buildHeader() {
        view.addSubview(header)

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
            guard let self = self else { return }
            guard Player.shared.currentSong != nil else {
                Toast.show("先选一首歌播放")
                return
            }
            let vc = PlayerViewController()
            // 自定义转场：播放页从迷你播放器的位置展开（类 Apple Music 的播放岛展开动画），
            // 封面从迷你封面位置一路长到播放页封面；关闭 / 下拉时再收回首页。
            vc.modalPresentationStyle = .custom
            vc.transitioningDelegate = vc
            if let window = self.view.window {
                vc.transitionSourceCoverImage = self.miniPlayer.coverImage
            }
            vc.onClosed = { [weak self] in self?.miniPlayer.refresh() }
            self.present(vc, animated: true)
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
            // 竖屏：底部悬浮液态玻璃胶囊 Dock，左右留边；比安全区再往下压一点
            let side: CGFloat = 18
            let dockW = min(max(240, w - side * 2), 380)
            let dockDrop: CGFloat = 10
            tabBar.frame = CGRect(x: (w - dockW) / 2,
                                  y: h - max(safe.bottom - 8, 6) - dockH + dockDrop,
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

    private func refreshChrome() {
        let newTitle: String
        if let s = sub {
            switch s {
            case .favorites: newTitle = "我的收藏"
            case .recent: newTitle = "最近播放"
            case .local: newTitle = "本地歌曲"
            case .searchResults: newTitle = "搜索"
            }
        } else {
            switch curTab {
            case .home: newTitle = "首页"
            case .search: newTitle = "搜索"
            case .mine: newTitle = "我的"
            }
        }
        if titleLabel.text != newTitle {
            let hasOld = !(titleLabel.text ?? "").isEmpty
            titleLabel.layer.removeAllAnimations()
            titleLabel.text = newTitle
            if hasOld && view.window != nil {
                // 旧标题向上淡出、新标题从下方轻轻顶上来
                titleLabel.alpha = 0
                titleLabel.transform = CGAffineTransform(translationX: 0, y: 10)
                UIView.animate(withDuration: 0.36, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4,
                               options: [.allowUserInteraction, .beginFromCurrentState]) {
                    self.titleLabel.alpha = 1
                    self.titleLabel.transform = .identity
                }
            } else {
                titleLabel.alpha = 1
                titleLabel.transform = .identity
            }
        }
        let showBack = (sub != nil)
        if showBack {
            // 进入二级页面：箭头从左侧弹出（若仍在隐藏动画中也能可靠地重新显示）
            if backButton.isHidden || backButton.alpha < 0.99 {
                backButton.layer.removeAllAnimations()
                backButton.isHidden = false
                backButton.alpha = 0
                backButton.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
                UIView.animate(withDuration: 0.36, delay: 0, usingSpringWithDamping: 0.68, initialSpringVelocity: 0.5,
                               options: [.allowUserInteraction, .beginFromCurrentState]) {
                    self.backButton.alpha = 1
                    self.backButton.transform = .identity
                }
            }
        } else if !backButton.isHidden {
            // 回到根页面：箭头缩放淡出，并在动画结束后真正隐藏
            backButton.layer.removeAllAnimations()
            UIView.animate(withDuration: 0.16, delay: 0, options: [.allowUserInteraction, .curveEaseIn, .beginFromCurrentState], animations: {
                self.backButton.alpha = 0
                self.backButton.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
            }, completion: { _ in
                // 动画期间可能又重新进入了二级页面，只有仍在根页面时才隐藏
                guard self.sub == nil else { return }
                self.backButton.isHidden = true
                self.backButton.alpha = 1
                self.backButton.transform = .identity
            })
        }
        searchRow.isHidden = (curTab != .search)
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
        guard Store.shared.neteaseLoggedIn, avatarMenu == nil, let window = view.window else { return }
        let prof = Store.shared.state.profile
        let nick = (prof?.nickname.isEmpty == false) ? (prof?.nickname ?? "") : "我的账号"
        let menu = AvatarMenuView(title: nick, subtitle: "网易云音乐 · 已登录")
        menu.onAccount = { [weak self] in
            guard let self = self else { return }
            self.avatarMenu?.dismissMenu()
            self.navigationController?.pushViewController(AccountViewController(), animated: true)
        }
        menu.onSettings = { [weak self] in
            guard let self = self else { return }
            self.avatarMenu?.dismissMenu()
            self.navigationController?.pushViewController(SettingsViewController(), animated: true)
        }
        menu.onDismiss = { [weak self] in self?.avatarMenu = nil }
        avatarMenu = menu
        let anchor = avatarView.convert(avatarView.bounds, to: window)
        menu.present(in: window, anchor: anchor)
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
        // 锁屏 / 后台时不刷新隐藏的迷你播放器（含封面加载与动画），避免和系统锁屏过渡抢资源
        guard UIApplication.shared.applicationState == .active else { return }
        miniPlayer.refresh()
    }

    @objc private func libraryChanged() {
        guard Thread.isMainThread else {
            Task { @MainActor [weak self] in self?.libraryChanged() }
            return
        }
        refreshAccountHeader()
        miniPlayer.refresh()
        syncNeteaseFavs()
        if curTab == .mine && sub == nil {
            scheduleMineReload(force: true)
        }
        // 刚登录网易云：首页若还是未登录时的兜底推荐（或当时没取到歌），换成网易云当天的每日推荐
        let loggedIn = Store.shared.neteaseLoggedIn
        let justLoggedIn = loggedIn && !lastNeteaseLoggedIn
        lastNeteaseLoggedIn = loggedIn
        if justLoggedIn, curTab == .home, sub == nil, !dailyLoading {
            dailySongs = nil
            dailyOffline = false
            dailyLoadToken += 1
            showHome()
        }
    }

    /// 收藏增删：当前列表里的 ♥ 立即同步；收藏页 / 我的页同步刷新
    @objc private func favoritesChanged() {
        guard Thread.isMainThread else {
            Task { @MainActor [weak self] in self?.favoritesChanged() }
            return
        }
        activeListView?.refreshFav()
        refreshAccountHeader()
        miniPlayer.refresh()
        if curTab == .mine {
            if sub == nil {
                scheduleMineReload(force: true)
            } else if sub == .favorites {
                // 收藏页取消收藏后原地刷新列表并按当前视口锚点恢复滚动位置，
                // 不再重建整页把列表弹回最上方
                let list = dedupeSongs(Store.shared.state.favorites)
                if list.isEmpty {
                    openFavorites()
                } else if !refreshSongListInPlace(list, header: "我的收藏 · \(list.count) 首") {
                    openFavorites()
                }
            }
        }
    }

    /// App 从后台重新打开：网易云日推一天只换一次，所以当天已有缓存就直接沿用，不重新请求；
    /// 只有跨过北京时间 6:00（缓存过期）或缓存为空时才重新取一批。
    /// 当前正停在首页就立即加载，停在别的页面则等切回首页时再取。
    @objc private func appReturnedToForeground() {
        guard Thread.isMainThread else {
            Task { @MainActor [weak self] in self?.appReturnedToForeground() }
            return
        }
        guard UIApplication.shared.applicationState == .active else { return }
        refreshAccountHeader()
        miniPlayer.refresh()
        activeListView?.refreshFav()
        // 缓存还在有效期内（且不需要升级成网易云日推）：保留内存快照，回到首页不重新请求
        if !Store.shared.dailyNeedsRefresh { return }
        if curTab == .home && sub == nil {
            dailySongs = nil
            dailyOffline = false
            dailyLoading = false
            dailyLoadToken += 1   // 让后台期间还没回来的旧请求作废
            showHome()
        } else {
            dailySongs = nil
            dailyOffline = false
            dailyLoading = false
            dailyLoadToken += 1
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
        if curTab == .search && (t != .search || sub != nil) {
            clearSearchText()
        }
        curTab = t
        sub = nil
        gen += 1
        searchGen += 1
        tabBar.setSelected(t.rawValue, animated: true)
        refreshChrome()
        switch t {
        case .home:
            // 回到首页只展示本次启动已经确定的推荐快照，不重新请求，保证歌曲和顺序不变
            showHome()
        case .search:
            showSearchHome()
        case .mine:
            showMineRoot()
        }
    }

    @objc private func goBack() {
        guard let s = sub else { return }
        switch s {
        case .searchResults:
            sub = nil
            gen += 1
            searchGen += 1
            clearSearchText()
            showSearchHome()
        case .favorites, .recent, .local:
            curTab = .mine
            sub = nil
            gen += 1
            searchGen += 1
            tabBar.setSelected(Tab.mine.rawValue, animated: false)
            showMineRoot()
        }
        // 返回后同步标题与左上角返回按钮（sub 已清空，箭头会淡出隐藏）
        refreshChrome()
    }

    @objc private func edgePanned(_ g: UIScreenEdgePanGestureRecognizer) {
        // 跟手的侧滑返回：内容随手指右移并渐隐，松手时超过 30% 宽度或速度够快就返回，否则弹回
        guard sub != nil else { return }
        let w = max(1, view.bounds.width)
        let tx = max(0, g.translation(in: view).x)
        switch g.state {
        case .began:
            scrollView.layer.removeAllAnimations()
        case .changed:
            scrollView.transform = CGAffineTransform(translationX: tx * 0.6, y: 0)
            scrollView.alpha = 1 - min(0.5, tx / w * 0.8)
        case .ended, .cancelled:
            let vx = g.velocity(in: view).x
            if g.state == .ended && (tx > w * 0.3 || vx > 700) {
                let duration = 0.18 * Double(max(0.5, 1 - tx / w)) + 0.08
                UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseIn, .allowUserInteraction], animations: {
                    self.scrollView.transform = CGAffineTransform(translationX: w * 0.4, y: 0)
                    self.scrollView.alpha = 0
                }, completion: { _ in
                    self.goBack()
                    self.scrollView.transform = .identity
                    self.scrollView.alpha = 0
                    UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4,
                                   options: [.allowUserInteraction]) { self.scrollView.alpha = 1 }
                })
            } else {
                UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.2,
                               options: [.allowUserInteraction, .beginFromCurrentState]) {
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
        pendingListRefresh = nil
        activeListView?.recycleAll()
        activeListView = nil
        activeHeaderLabel = nil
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

    private func listHeaderRow(_ text: String, dotsAction: (() -> Void)?) -> (view: UIView, label: UILabel) {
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
        return (wrap, l)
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

    /// 首页展示「每日推荐」：网易云日推每天 6:00（北京时间）才换一批，
    /// 所以当天取过一次就直接用缓存（内存快照优先，其次是落盘缓存），
    /// 不再重新请求，也不改变顺序；跨过 6:00 或缓存为空时才重新取。
    private func showHome() {
        // 本次会话已有快照、且不需要升级成网易云日推：直接静态展示，不重新请求也不改变顺序
        if let songs = dailySongs, !Store.shared.dailyNeedsUpgrade {
            if songs.isEmpty {
                showMessage("暂无推荐歌曲\n联网后重新打开 App 再试试")
            } else {
                renderSongList(songs, header: dailyHeader(songs),
                               options: SongRowView.Options(showDownload: false, showFav: true),
                               animated: false)
            }
            return
        }
        // 内存里没有快照（冷启动）：当天已经取过、且不需要升级成网易云日推，
        // 就直接用落盘缓存，不再发请求
        if !Store.shared.dailyNeedsRefresh, !Store.shared.dailyNeedsUpgrade {
            let cached = Store.shared.state.dailyCache
            dailySongs = cached
            dailyOffline = Store.shared.state.dailyCacheSource == 2
            renderSongList(cached, header: dailyHeader(cached),
                           options: SongRowView.Options(showDownload: false, showFav: true),
                           animated: false)
            return
        }
        if dailyLoading {
            showLoading("正在为你推荐…")
            return
        }
        startDailyLoad()
    }

    private func dailyHeader(_ songs: [Song]) -> String {
        dailyOffline ? "离线推荐 · \(songs.count) 首" : "每日推荐 · \(songs.count) 首"
    }

    /// 取当日推荐：网易云每日推荐优先（需登录，每天 6:00 换新，一天只取一次）；
    /// 未登录 / 接口失败时退回波点推荐，再不行用本地已下载歌曲兜底。
    /// 取到的结果连同「推荐日」一起落盘，当天后续打开 App 都直接复用，不再请求。
    private func startDailyLoad() {
        dailyLoading = true
        dailyLoadToken += 1
        let token = dailyLoadToken
        showLoading("正在为你推荐…")
        Task {
            let result = await MainViewController.fetchDailyRecommendation { partial in
                guard token == self.dailyLoadToken else { return }
                self.dailySongs = partial
                self.dailyOffline = false
                guard self.isViewLoaded, self.curTab == .home, self.sub == nil else { return }
                if self.activeListView?.superview != nil {
                    _ = self.refreshSongListInPlace(partial, header: self.dailyHeader(partial))
                } else {
                    self.renderSongList(partial, header: self.dailyHeader(partial),
                                        options: SongRowView.Options(showDownload: false, showFav: true))
                }
            }
            await MainActor.run {
                guard token == self.dailyLoadToken else { return }
                self.dailyLoading = false
                self.dailySongs = result.songs
                self.dailyOffline = result.offline
                // 只有真正拿到歌才写缓存：空结果不落盘，下次打开还能再试。
                // 无论成败都记下「当天已尝试过网易云日推」，失败退回兜底后当天不再重试。
                var st = Store.shared.state
                if result.triedNetease { st.dailyNeteaseTriedDay = Store.dailyDayKey() }
                if !result.songs.isEmpty {
                    st.dailyCache = result.songs
                    st.dailyCacheDay = Store.dailyDayKey()
                    st.dailyCacheSource = result.source
                }
                Store.shared.state = st
                Store.shared.save()
                // 加载期间用户切到别的标签页：只记下快照，等切回首页时再展示
                guard self.isViewLoaded, self.curTab == .home, self.sub == nil else { return }
                if result.songs.isEmpty {
                    self.showMessage("暂无推荐歌曲\n联网后重新打开 App 再试试")
                } else {
                    self.renderSongList(result.songs, header: self.dailyHeader(result.songs),
                                        options: SongRowView.Options(showDownload: false, showFav: true))
                    if result.offline { Toast.show("无网络，已推荐本地下载的歌曲") }
                }
            }
        }
    }

    /// 网易云每日推荐（一次返回当天全部歌曲）；未登录 / 拿不到时退回波点推荐，
    /// 仍然没有就退回本地下载歌曲随机推荐。
    /// 返回的 source：0 网易云 / 1 波点 / 2 本地离线；triedNetease 表示本次是否请求过网易云日推。
    private static func fetchDailyRecommendation(
        onProgress: (@MainActor ([Song]) -> Void)? = nil
    ) async -> (songs: [Song], offline: Bool, source: Int, triedNetease: Bool) {
        // 网易云每日推荐：需要登录态，拿到就是当天那一批，不需要分批凑数
        let cookie = Store.shared.state.cookie
        if !cookie.isEmpty {
            if let online = try? await NeteaseAPI.dailySongs(cookie: cookie) {
                let list = dedupeSongs(online)
                if !list.isEmpty { return (list, false, 0, true) }
            }
            // 兜底：波点推荐（一次推 30 首，边回边展示）
            let bodian = try? await BodianAPI.recommend(count: 30) { partial in
                let list = Array(dedupeSongs(partial).prefix(30))
                if !list.isEmpty { onProgress?(list) }
            }
            if let bodian = bodian, !bodian.isEmpty {
                let list = Array(dedupeSongs(bodian).prefix(30))
                if !list.isEmpty { return (list, false, 1, true) }
            }
            let locals = Store.shared.scanLocalSongs().shuffled()
            return (Array(dedupeSongs(locals).prefix(30)), true, 2, true)
        }
        // 未登录网易云：不请求日推，直接走波点 / 本地兜底
        let bodian = try? await BodianAPI.recommend(count: 30) { partial in
            let list = Array(dedupeSongs(partial).prefix(30))
            if !list.isEmpty { onProgress?(list) }
        }
        if let bodian = bodian, !bodian.isEmpty {
            let list = Array(dedupeSongs(bodian).prefix(30))
            if !list.isEmpty { return (list, false, 1, false) }
        }
        let locals = Store.shared.scanLocalSongs().shuffled()
        return (Array(dedupeSongs(locals).prefix(30)), true, 2, false)
    }

    // MARK: search

    private func clearSearchText() {
        searchField.resignFirstResponder()
        if (searchField.text ?? "").isEmpty { return }
        searchField.text = ""
    }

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
            let l = mkLabel("最近搜索", size: 16, weight: .bold, color: .inkStrong)
            l.setContentHuggingPriority(.defaultLow, for: .horizontal)
            let clear = ClosureButton(type: .custom)
            clear.setTitle("清空", for: .normal)
            clear.setTitleColor(.sub, for: .normal)
            clear.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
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
                head.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 4),
                head.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -4),
                head.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 8),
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

        // 热搜榜：15 条，每条都是独立的白色圆角方块卡片（与首页歌曲卡片一致）；
        // 加载中先用骨架卡片占位，数据到达后原地展开替换。
        contentStack.addArrangedSubview(makeHotSectionHeader())
        let hotList = makeHotListContainer()
        for _ in 0..<5 { hotList.addArrangedSubview(makeHotSkeletonCard()) }
        contentStack.addArrangedSubview(hotList)
        animateContentIn()

        Task {
            let terms = await NeteaseAPI.hotSearch()
            await MainActor.run {
                guard g == self.gen, self.curTab == .search, self.sub == nil else { return }
                self.fillHotList(hotList, terms: terms)
            }
        }
    }

    // MARK: hot search UI

    private func makeHotSectionHeader() -> UIView {
        let wrap = UIView()
        let title = mkLabel("热搜榜", size: 16, weight: .bold, color: .inkStrong)
        let icon = UIImageView(image: symbolImage("flame.fill", pointSize: 11, weight: .semibold))
        icon.tintColor = .ink
        icon.contentMode = .center
        let left = UIStackView(arrangedSubviews: [title, icon])
        left.axis = .horizontal
        left.alignment = .center
        left.spacing = 5
        left.translatesAutoresizingMaskIntoConstraints = false
        let sub = mkLabel("实时热点", size: 12, weight: .medium, color: .sub)
        sub.translatesAutoresizingMaskIntoConstraints = false
        wrap.addSubview(left)
        wrap.addSubview(sub)
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 4),
            left.topAnchor.constraint(equalTo: wrap.topAnchor, constant: 12),
            left.bottomAnchor.constraint(equalTo: wrap.bottomAnchor, constant: -2),
            sub.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -4),
            sub.centerYAnchor.constraint(equalTo: left.centerYAnchor),
        ])
        return wrap
    }

    /// 热搜列表容器：透明纵向 stack；每条热搜自己就是一张独立卡片，间距与首页歌曲列表一致（8）
    private func makeHotListContainer() -> UIStackView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        stack.alignment = .fill
        return stack
    }

    private func fillHotList(_ list: UIStackView, terms: [String]) {
        for v in list.arrangedSubviews {
            list.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        var newViews: [UIView] = []
        if terms.isEmpty {
            let card = UIView()
            card.backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.96)
            card.layer.cornerRadius = 18
            card.layer.cornerCurve = .continuous
            card.layer.borderWidth = 1
            card.layer.borderColor = UIColor(hex: 0x000000, alpha: 0.05).cgColor
            card.heightAnchor.constraint(equalToConstant: 64).isActive = true
            let retry = ClosureButton(type: .custom)
            retry.setTitle("热搜加载失败，点此重试", for: .normal)
            retry.setTitleColor(.ink, for: .normal)
            retry.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
            retry.translatesAutoresizingMaskIntoConstraints = false
            retry.onTap = { [weak self] in self?.showSearchHome() }
            card.addSubview(retry)
            NSLayoutConstraint.activate([
                retry.leadingAnchor.constraint(equalTo: card.leadingAnchor),
                retry.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                retry.topAnchor.constraint(equalTo: card.topAnchor),
                retry.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            ])
            list.addArrangedSubview(card)
            newViews.append(card)
        } else {
            for (i, term) in terms.prefix(15).enumerated() {
                let row = HotSearchRowControl(rank: i + 1, term: term)
                row.onTap = { [weak self] in self?.performSearch(term) }
                list.addArrangedSubview(row)
                newViews.append(row)
            }
        }
        for v in newViews {
            v.alpha = 0
            v.transform = CGAffineTransform(translationX: 0, y: 10)
        }
        view.layoutIfNeeded()
        // 逐条错峰淡入上浮，前 8 条依次出现，其余同步跟上
        for (i, v) in newViews.enumerated() {
            let delay = min(Double(i), 7) * 0.028
            UIView.animate(withDuration: 0.42, delay: delay, usingSpringWithDamping: 0.88, initialSpringVelocity: 0.3,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                v.alpha = 1
                v.transform = .identity
            }
        }
    }

    private func makeHotSkeletonCard() -> UIView {
        let card = UIView()
        card.backgroundColor = UIColor(hex: 0xFFFFFF, alpha: 0.96)
        card.layer.cornerRadius = 18
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor(hex: 0x000000, alpha: 0.05).cgColor
        card.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let bar = UIView()
        bar.backgroundColor = .soft
        bar.layer.cornerRadius = 6
        bar.layer.cornerCurve = .continuous
        bar.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            bar.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            bar.heightAnchor.constraint(equalToConstant: 14),
            bar.widthAnchor.constraint(equalTo: card.widthAnchor, multiplier: 0.44),
        ])
        return card
    }

    private func performSearch(_ raw: String) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            Toast.show("请输入歌名或歌手")
            return
        }
        saveRecentSearch(q)
        curTab = .search
        sub = .searchResults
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
                guard sg == self.searchGen, self.curTab == .search, self.sub == .searchResults else { return }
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
            self.searchField.layer.borderColor = UIColor.accent.withAlphaComponent(0.38).cgColor
            self.searchField.layer.shadowColor = UIColor.accent.cgColor
            self.searchField.layer.shadowOpacity = 0.12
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
                              symbol: "heart.fill", tint: .ink)
        e1.onTap = { [weak self] in self?.openFavorites() }
        contentStack.addArrangedSubview(cardWrap(e1, height: 74))

        let e2 = EntryRowView(title: "最近播放", sub: "\(hist.count) 首",
                              symbol: "clock.fill", tint: .ink)
        e2.onTap = { [weak self] in self?.openRecent() }
        contentStack.addArrangedSubview(cardWrap(e2, height: 74))

        let e3 = EntryRowView(title: "本地歌曲", sub: "\(locals.count) 首已下载",
                              symbol: "arrow.down.circle.fill", tint: .ink)
        e3.onTap = { [weak self] in self?.openLocal() }
        contentStack.addArrangedSubview(cardWrap(e3, height: 74))

        let e4 = EntryRowView(title: "设置", sub: "播放模式：\(PlayMode.name(store.state.settings.mode))",
                              symbol: "gearshape.fill", tint: .ink)
        e4.onTap = { [weak self] in
            self?.navigationController?.pushViewController(SettingsViewController(), animated: true)
        }
        contentStack.addArrangedSubview(cardWrap(e4, height: 74))

        syncNeteaseFavs()
        if store.bodianLoggedIn { syncBodianFavs() }
        animateContentIn()
    }

    private func syncBodianFavs() {
        guard Store.shared.bodianLoggedIn else {
            bodianSynced = false
            return
        }
        if bodianSynced { return }
        bodianSynced = true
        Task { [weak self] in
            guard let songs = try? await BodianAPI.likedSongs(), !songs.isEmpty else {
                // 失败或为空时允许下次进入页面重试
                await MainActor.run { self?.bodianSynced = false }
                return
            }
            await MainActor.run {
                Store.shared.mergeFavorites(songs)
            }
        }
    }

    /// 拉取网易云账号「喜欢的音乐」合并进本地收藏；60 秒内不重复请求，失败下轮可重试
    private func syncNeteaseFavs(force: Bool = false) {
        let store = Store.shared
        guard store.neteaseLoggedIn else { return }
        if neteaseFavSyncing { return }
        if !force && Date().timeIntervalSince(neteaseFavSyncedAt) < 60 { return }
        neteaseFavSyncing = true
        let cookie = store.state.cookie
        var uid = store.state.profile?.userId ?? ""
        Task { [weak self] in
            if uid.isEmpty, let p = await NeteaseAPI.account(cookie: cookie) {
                uid = p.userId
                if !uid.isEmpty {
                    // 老版本登录缓存可能没存 userId，补上后下次直接用
                    await MainActor.run {
                        if (Store.shared.state.profile?.userId ?? "").isEmpty {
                            Store.shared.state.profile = p
                            Store.shared.save()
                        }
                    }
                }
            }
            guard !uid.isEmpty else {
                await MainActor.run { self?.neteaseFavSyncing = false }
                return
            }
            let songs = await NeteaseAPI.likedSongs(uid: uid, cookie: cookie)
            await MainActor.run {
                guard let self = self else { return }
                if !songs.isEmpty {
                    // 先记时间合并（合并会同步广播刷新），再解除 syncing，避免合并触发的刷新重复请求
                    self.neteaseFavSyncedAt = Date()
                    Store.shared.mergeFavorites(songs)
                } else {
                    // 失败 / 拿到空列表：不锁冷却时间，下次进入页面还能重试
                    self.neteaseFavSyncedAt = .distantPast
                }
                self.neteaseFavSyncing = false
            }
        }
    }

    private func openFavorites() {
        curTab = .mine
        sub = .favorites
        gen += 1
        refreshChrome()
        syncNeteaseFavs(force: true)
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

    // MARK: song list

    private func renderSongList(_ input: [Song], header: String, options: SongRowView.Options,
                                favMenu: Bool = false, filterable: Bool = false,
                                animated: Bool = true) {
        clearContent()
        let list = dedupeSongs(input)
        shown = list
        // 布局前先启动首屏封面预取；卡片随后加载同地址时共享请求，不会重复下载。
        Services.prefetchCovers(for: Array(list.prefix(12)), size: 120)

        var dotsAction: (() -> Void)?
        if favMenu {
            dotsAction = { [weak self] in self?.showFavMenu(list) }
        }
        let headerRow = listHeaderRow(header, dotsAction: dotsAction)
        activeHeaderLabel = headerRow.label
        contentStack.addArrangedSubview(headerRow.view)

        let listView = SongListView()
        var cardOptions = options
        if favMenu { cardOptions.showMore = true }
        listView.onNeedCard = { song in
            SongCardView(row: SongRowView(song: song, options: cardOptions))
        }
        listView.onBindCard = { [weak self, weak listView] card, index, song in
            guard let self = self else { return }
            let queue = listView?.rows ?? [song]
            let row = card.row
            row.rebind(song: song)
            row.onTap = { [weak self] in self?.play(queue, at: index) }
            row.onDownload = { [weak self, weak row] in
                guard let self = self, let r = row else { return }
                self.downloadSong(song, row: r)
            }
            row.onFav = { [weak self, weak row] in self?.toggleFav(song, row: row) }
            if favMenu {
                row.onMore = { [weak self] in self?.showSongMenu(song) }
            } else {
                row.onMore = nil
            }
        }
        activeListView = listView

        func fillRows(_ rows: [Song]) {
            listView.setRows(rows, scrollView: self.scrollView)
        }

        if filterable && list.count > 10 {
            let f = UITextField()
            f.placeholder = "搜索收藏的歌曲"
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
            f.addAction(UIAction { [weak self, weak f] _ in
                guard let self = self else { return }
                let q = (f?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let base = self.shown   // 用最新列表，收藏增删原地刷新后筛选不会用旧数据
                if q.isEmpty {
                    fillRows(base)
                } else {
                    fillRows(base.filter {
                        $0.name.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q)
                    })
                }
            }, for: .editingChanged)
            f.translatesAutoresizingMaskIntoConstraints = false
            f.heightAnchor.constraint(equalToConstant: 44).isActive = true
            contentStack.addArrangedSubview(f)
        }

        contentStack.addArrangedSubview(listView)
        scrollView.layoutIfNeeded()
        // 新页面从顶部开始显示，避免沿用上一个页面的滚动位置
        scrollView.setContentOffset(CGPoint(x: 0, y: -scrollView.adjustedContentInset.top), animated: false)
        fillRows(list)
        if animated { animateContentIn() }
    }

    /// 列表已在屏幕上时原地刷新：内容相同直接跳过；有变化只更新复用列表的数据源，
    /// 不重建整页、不播放入场动画，并保持当前滚动位置，避免网络数据返回时页面“再跳一下”。
    @discardableResult
    private func refreshSongListInPlace(_ input: [Song], header: String? = nil) -> Bool {
        guard let listView = activeListView, listView.superview != nil else { return false }
        let list = dedupeSongs(input)
        if let h = header, activeHeaderLabel?.text != h { activeHeaderLabel?.text = h }
        if shown.map({ $0.key }) == list.map({ $0.key }) { return true }
        // 用户正在拖动或惯性滚动时先记下新数据，等滚动停止后再原地替换：
        // 避免刷新内容时列表高度变化 / 触发布局把当前浏览位置弹回开头
        if scrollView.isDragging || scrollView.isDecelerating {
            pendingListRefresh = (list, header)
            return true
        }
        applyListRefresh(list, header: header, to: listView)
        return true
    }

    /// 滚动停止后再应用被推迟的列表刷新，保持当前看到的那首歌和滑动位置不变。
    private func applyPendingListRefreshIfNeeded() {
        guard let pending = pendingListRefresh else { return }
        pendingListRefresh = nil
        guard let listView = activeListView, listView.superview != nil else { return }
        if shown.map({ $0.key }) == pending.list.map({ $0.key }) { return }
        applyListRefresh(pending.list, header: pending.header, to: listView)
    }

    private func applyListRefresh(_ list: [Song], header: String?, to listView: SongListView) {
        guard activeListView === listView else { return }
        if let h = header, activeHeaderLabel?.text != h { activeHeaderLabel?.text = h }
        let offset = scrollView.contentOffset
        let anchor = listView.viewportAnchor(in: scrollView)
        shown = list
        UIView.performWithoutAnimation {
            listView.setRows(list, scrollView: scrollView)
            scrollView.layoutIfNeeded()
            // setRows 内部已按锚点恢复一次；这里再兜底一次，防止布局在下一轮把偏移夹回顶部
            listView.restoreViewport(anchor: anchor, oldOffset: offset, in: scrollView)
            listView.updateVisible(in: scrollView, force: true)
        }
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

    /// 通知复用列表按当前视口回收 / 重建卡片，新进入视口的行会立即按需加载封面。
    private func loadVisibleCovers() {
        activeListView?.updateVisible(in: scrollView, force: true)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView else { return }
        searchField.resignFirstResponder()
        ImageLoader.shared.suppressFade = true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView else { return }
        activeListView?.updateVisible(in: scrollView)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard scrollView === self.scrollView else { return }
        if !decelerate {
            ImageLoader.shared.suppressFade = false
            applyPendingListRefreshIfNeeded()
            loadVisibleCovers()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView else { return }
        ImageLoader.shared.suppressFade = false
        applyPendingListRefreshIfNeeded()
        loadVisibleCovers()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView else { return }
        ImageLoader.shared.suppressFade = false
        applyPendingListRefreshIfNeeded()
        // 程序滚动（如回到顶部）结束时补扫一次，避免最后不足 48pt 的位移漏掉封面
        loadVisibleCovers()
    }
}
