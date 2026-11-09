//
//  ReaderViewController.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI

final class ReaderNavigationBar: UINavigationBar {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        nil
    }
}

final class ReaderToolbar: UIToolbar {
    var contentHeight: CGFloat = 0
    weak var overlay: UIView?
    
    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let fit = super.sizeThatFits(size)
        return CGSize(width: fit.width, height: max(fit.height, contentHeight))
    }
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let overlay, let hit = overlay.hitTest(convert(point, to: overlay), with: event) {
            return hit
        }
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

private final class ReaderInfoContainer: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

private final class ReaderInfoPlaceholder: UIView {
    var onLayout: (() -> Void)?
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        subviews.isEmpty ? nil : super.hitTest(point, with: event)
    }
    
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

private final class ReaderScrubberContainer: UIView {
    var hitRect = CGRect.zero
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        hitRect.contains(point) ? super.hitTest(point, with: event) : nil
    }
}

private let secondaryLabel = UIColor { UIColor.secondaryLabel.resolvedColor(with: $0) }

@MainActor
final class ReaderViewController: UIViewController {
    private let host: UIHostingController<AnyView>
    private let onClose: () -> Void
    private var viewModel: ReaderViewModel?
    private var onTap: (() -> Void)?
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let infoLabel = UILabel()
    private let infoPlaceholder = ReaderInfoPlaceholder()
    private let infoContainer = ReaderInfoContainer()
    private var infoEdge: UIInteraction?
    private let infoEdgeExtender = UILabel()
    private lazy var infoWidth = infoPlaceholder.widthAnchor.constraint(equalToConstant: 0)
    private lazy var infoHeight = infoPlaceholder.heightAnchor.constraint(equalToConstant: 0)
    private let titleView = UIStackView()
    private let infoItem = UIBarButtonItem()
    private let closeItem = UIBarButtonItem()
    private let optionsItem = UIBarButtonItem()
    private var verticalBar = false
    private var fold: CGRect?
    private let cornerProbe = UIView()
    private let scrubber = UIHostingController(rootView: AnyView(EmptyView()))
    private let scrubberContainer = ReaderScrubberContainer()
    private var scrubbing = false
    private var barsShown = false
    
    init(host: UIHostingController<AnyView>, onClose: @escaping () -> Void) {
        self.host = host
        self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override var childForStatusBarHidden: UIViewController? { host }
    override var childForStatusBarStyle: UIViewController? { host }
    override var childForHomeIndicatorAutoHidden: UIViewController? { host }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 26.0, *) {
            cornerProbe.isUserInteractionEnabled = false
            cornerProbe.frame = view.bounds
            cornerProbe.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cornerProbe.cornerConfiguration = .corners(radius: .containerConcentric())
            view.addSubview(cornerProbe)
        }
        view.backgroundColor = .clear
        host.view.frame = view.bounds
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        
        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitleLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        subtitleLabel.adjustsFontSizeToFitWidth = true
        subtitleLabel.minimumScaleFactor = 0.8
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        infoLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        infoLabel.numberOfLines = 0
        infoLabel.textAlignment = .center
        infoWidth.isActive = true
        infoHeight.isActive = true
        infoPlaceholder.onLayout = { [weak self] in self?.layoutInfo() }
        infoPlaceholder.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        if #available(iOS 26.0, *) {
            infoContainer.frame = view.bounds
            infoContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            infoContainer.addSubview(infoEdgeExtender)
            infoContainer.addSubview(infoLabel)
            view.addSubview(infoContainer)
            let edge = UIScrollEdgeElementContainerInteraction()
            edge.edge = .bottom
            infoContainer.addInteraction(edge)
            infoEdge = edge
            infoLabel.isUserInteractionEnabled = true
            infoLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        } else {
            infoPlaceholder.addSubview(infoLabel)
        }
        
        scrubberContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrubberContainer.layer.zPosition = 1
        infoContainer.layer.zPosition = 1
        scrubber.view.backgroundColor = .clear
        scrubber.view.alpha = 0
        scrubber.safeAreaRegions = []
        scrubberContainer.addSubview(scrubber.view)
        
        titleView.axis = .vertical
        titleView.alignment = .center
        titleView.translatesAutoresizingMaskIntoConstraints = false
        titleView.addArrangedSubview(titleLabel)
        titleView.addArrangedSubview(subtitleLabel)
        
        infoItem.customView = infoPlaceholder
        if #available(iOS 26.0, *) {
            infoItem.hidesSharedBackground = true
        }
        
        closeItem.primaryAction = UIAction(image: UIImage(systemName: "chevron.left")) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.close()
            }
        }
        
        optionsItem.image = UIImage(systemName: "slider.horizontal.3")
        optionsItem.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] completion in
                let elements = MainActor.assumeIsolated { self?.menuElements() ?? [] }
                completion(elements)
            }
        ])
        
        registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitUserInterfaceIdiom.self]) { (self: Self, _) in
            self.updateSafeArea()
        }
        
        NotificationCenter.default.addObserver(forName: UIScene.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.view.setNeedsLayout()
            }
        }
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let nav = navigationController, scrubberContainer.superview == nil {
            if infoContainer.superview === view {
                infoContainer.frame = nav.view.bounds
                nav.view.addSubview(infoContainer)
            }
            var parent: UIView = nav.view
            if #unavailable(iOS 26.0), let toolbar = nav.toolbar as? ReaderToolbar {
                toolbar.overlay = scrubberContainer
                parent = toolbar
            }
            scrubberContainer.frame = parent.bounds
            parent.addSubview(scrubberContainer)
        }
        if view.window?.windowScene?.activationState != .background {
            host.view.frame = view.bounds
            updateFold()
        }
        updateProgressX()
        layoutInfo()
        if #available(iOS 26.0, *), let viewModel {
            let radius = cornerProbe.effectiveRadius(corner: .topLeft)
            if viewModel.cornerRadius != radius {
                viewModel.cornerRadius = radius
            }
        }
    }
    
    private func layoutInfo() {
        defer { layoutScrubber() }
        if #available(iOS 26.0, *), let edge = infoEdge as? UIScrollEdgeElementContainerInteraction {
            let scrollView = viewModel?.progressX == nil && !verticalBar ? nil : contentScrollView(for: .bottom)
            if edge.scrollView !== scrollView {
                edge.scrollView = scrollView
            }
        }
        infoLabel.bounds.size = CGSize(width: infoWidth.constant, height: infoHeight.constant)
        if #available(iOS 27.2, *), let x = viewModel?.progressX {
            infoLabel.center = CGPoint(x: x, y: bottomBar.layoutFrame.midY)
            return
        }
        guard infoPlaceholder.window != nil else { return }
        let offset = showsScrubber && infoLabel.text?.isEmpty == false ? (ReaderScrubber.height + ReaderScrubber.spacing) / 2 : 0
        let center = infoCenter(in: infoLabel.superview)
        infoLabel.center = CGPoint(x: center.x, y: center.y + offset)
    }
    
    private func infoCenter(in target: UIView?) -> CGPoint {
        CGPoint(
            x: view.convert(contentFrame, to: target).midX,
            y: infoPlaceholder.convert(CGPoint(x: infoPlaceholder.bounds.midX, y: infoPlaceholder.bounds.midY), to: target).y
        )
    }
    
    private var contentFrame: CGRect {
        traitCollection.horizontalSizeClass == .regular ? view.bounds : view.safeAreaLayoutGuide.layoutFrame
    }
    
    private var showsScrubber: Bool {
        viewModel != nil
    }
    
    private func layoutScrubber() {
        scrubberContainer.isHidden = !showsScrubber
        guard !scrubberContainer.isHidden else { return }
        
        let bounds = view.convert(contentFrame, to: scrubberContainer)
        let trackY: CGFloat
        if infoPlaceholder.window != nil, viewModel?.progressX == nil {
            trackY = infoLabel.text?.isEmpty == false
                ? infoLabel.convert(infoLabel.bounds, to: scrubberContainer).minY - ReaderScrubber.spacing - ReaderScrubber.height / 2
                : infoCenter(in: scrubberContainer).y
        } else if #available(iOS 27.2, *), viewModel?.progressX != nil || verticalBar {
            trackY = view.convert(bottomBar.layoutFrame, to: scrubberContainer).midY
        } else {
            return
        }
        scrubber.view.frame = CGRect(x: bounds.minX, y: trackY - 30, width: bounds.width, height: 60)
        
        let length = ReaderScrubber.length(width: bounds.width, expanded: false)
        let track = CGRect(x: bounds.midX - length / 2, y: trackY - ReaderScrubber.height / 2, width: length, height: ReaderScrubber.height)
        infoEdgeExtender.frame = scrubberContainer.convert(track, to: infoContainer).offsetBy(dx: 0, dy: -40)
        scrubberContainer.hitRect = !barsShown ? .zero : scrubbing ? scrubber.view.frame : track.insetBy(dx: -12, dy: min(0, (track.height - 44) / 2))
    }
    
    private func setScrubbing(_ scrubbing: Bool) {
        self.scrubbing = scrubbing
        layoutInfo()
        
        closeItem.isHidden = scrubbing
        optionsItem.isHidden = scrubbing
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.infoLabel.alpha = scrubbing ? 0 : 1
        }
    }
    
    private func updateProgressX() {
        guard let viewModel else { return }
        var x: CGFloat?
        if #available(iOS 27.2, *), let fold {
            let bar = bottomBar.layoutFrame
            guard bar.width > 0 else { return }
            x = UserConfig.shared.verticalWriting ? (fold.maxX + bar.maxX) / 2 : (bar.minX + fold.minX) / 2
        }
        if viewModel.progressX != x {
            viewModel.progressX = x
        }
    }
    
    @available(iOS 27.2, *)
    private var bottomBar: UILayoutGuide {
        view.layoutGuide(for: .bar(onEdge: UIRectEdge.bottom))
    }
    
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateSafeArea()
    }
    
    @available(iOS 26.0, *)
    override func updateProperties() {
        super.updateProperties()
        guard #available(iOS 27.1, *) else {
            return
        }
        
        let unfolded = traitCollection.horizontalSizeClass == .regular
        let regions: SafeAreaRegions = unfolded ? [] : .all
        if host.safeAreaRegions != regions {
            host.safeAreaRegions = regions
        }
        updateSafeArea()
        
        let vertical = traitCollection.verticalBarEdge != .unspecified
        guard vertical != verticalBar else {
            return
        }
        
        verticalBar = vertical
        updateBars()
        navigationItem.leadingItemGroups = vertical ? [closeItem.creatingFixedGroup()] : []
    }
    
    func setReaderScrollView(_ scrollView: UIScrollView) {
        setContentScrollView(scrollView)
        if #available(iOS 26.0, *) {
            let hidden = navigationController?.isNavigationBarHidden == true
            scrollView.topEdgeEffect.style = .soft
            scrollView.bottomEdgeEffect.style = .soft
            scrollView.topEdgeEffect.isHidden = hidden
            scrollView.bottomEdgeEffect.isHidden = hidden
        }
    }
    
    func attach(_ viewModel: ReaderViewModel, onTap: @escaping () -> Void) {
        guard self.viewModel !== viewModel else { return }
        self.viewModel = viewModel
        self.onTap = onTap
        scrubber.rootView = AnyView(
            ReaderScrubber(viewModel: viewModel) { [weak self] in
                self?.setScrubbing($0)
            }
            .environment(UserConfig.shared)
        )
        updateSafeArea()
        updateFold()
        observeBars()
    }
    
    func detach() {
        viewModel = nil
        onTap = nil
    }
    
    private func updateSafeArea() {
        guard let viewModel else {
            return
        }
        
        let top: CGFloat
        let bottom: CGFloat
        if traitCollection.userInterfaceIdiom == .pad {
            top = 32
            bottom = 32
        } else {
            guard let window = view.window else {
                return
            }
            let insets = window.safeAreaInsets
            if traitCollection.horizontalSizeClass == .regular {
                top = 0
            } else {
                top = insets.bottom == 0 && window.bounds.height > window.bounds.width ? max(insets.top, 20) : insets.top
            }
            bottom = insets.bottom
        }
        
        if viewModel.topSafeArea != top {
            viewModel.topSafeArea = top
        }
        if viewModel.bottomSafeArea != bottom {
            viewModel.bottomSafeArea = bottom
        }
    }
    
    private func updateFold() {
        guard let viewModel else {
            return
        }
        
        var region: CGRect?
        var occlusions: [CGRect] = []
        if #available(iOS 27.1, *) {
            region = view.reservedRegions(kind: .division).first { $0.isActive && $0.frame.height > $0.frame.width }?.frame
            occlusions = view.reservedRegions(kind: .occlusion).filter(\.isActive).map(\.frame)
        }
        var width = region?.width ?? 0
        if region == nil, UserConfig.shared.readerSpread, traitCollection.userInterfaceIdiom == .pad, view.bounds.width > view.bounds.height {
            width = 48
        }
        if viewModel.foldWidth != width {
            viewModel.foldWidth = width
        }
        if viewModel.occlusions != occlusions {
            viewModel.occlusions = occlusions
        }
        if fold != region {
            fold = region
            updateBars()
        }
    }
    
    private func close() {
        if viewModel?.isTracking == true {
            viewModel?.stopTracking()
        }
        onClose()
    }
    
    @objc private func tap() {
        onTap?()
    }
    
    private func menuElements() -> [UIMenuElement] {
        guard let viewModel else { return [] }
        var sheets: [(String, String, ActiveSheet)] = [
            (String(localized: "Appearance"), "paintpalette", .appearance),
            (String(localized: "Contents"), "list.bullet", .contents),
            (String(localized: "Statistics"), "chart.bar.xaxis", .statistics),
        ]
        if UserConfig.shared.enableSasayaki && viewModel.sasayakiPlayer.hasMatch {
            sheets.append((String(localized: "Sasayaki"), "waveform", .sasayaki))
        }
        return sheets.map { title, image, sheet in
            UIAction(title: title, image: UIImage(systemName: image)) { _ in
                MainActor.assumeIsolated {
                    viewModel.activeSheet = sheet
                }
            }
        }
    }
    
    private func observeBars() {
        withObservationTracking {
            updateBars()
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.observeBars()
            }
        }
    }
    
    private func updateBars() {
        guard let viewModel else { return }
        let config = UserConfig.shared
        let infoColor = config.theme == .custom ? UIColor(config.customInfoColor) : nil
        let rightPage = fold != nil && config.verticalWriting
        if let bar = navigationController?.navigationBar {
            if rightPage {
                bar.traitOverrides.layoutDirection = .rightToLeft
            } else if bar.traitOverrides.contains(UITraitLayoutDirection.self) {
                bar.traitOverrides.remove(UITraitLayoutDirection.self)
            }
        }
        updateProgressX()
        let progress = viewModel.progressString
        applyTitle(
            config.readerShowTitle ? viewModel.book.displayTitle : nil,
            subtitle: config.readerShowProgressTop && !progress.isEmpty ? progress : nil,
            infoColor: infoColor
        )
        
        let info = ([viewModel.statisticsString] + (config.readerShowProgressTop ? [] : viewModel.progressLines))
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        infoLabel.text = info
        infoLabel.textColor = infoColor ?? secondaryLabel
        let size = (info as NSString).size(withAttributes: [.font: infoLabel.font!])
        infoWidth.constant = ceil(size.width)
        infoHeight.constant = ceil(size.height)
        if #unavailable(iOS 26.0), let toolbar = navigationController?.toolbar as? ReaderToolbar {
            let height = infoHeight.constant + (info.isEmpty ? 0 : ReaderScrubber.spacing) + ReaderScrubber.height + 16
            if toolbar.contentHeight != height {
                toolbar.contentHeight = height
                navigationController?.view.setNeedsLayout()
            }
        }
        layoutInfo()
        
        let leading: [UIBarButtonItem] = verticalBar ? [] : [closeItem]
        let items: [UIBarButtonItem] = fold != nil
            ? leading + [.flexibleSpace(), optionsItem]
            : leading + [.flexibleSpace(), infoItem, .flexibleSpace(), optionsItem]
        if toolbarItems?.count != items.count {
            setToolbarItems(items, animated: false)
        }
        
        setBarsHidden(viewModel.focusMode || viewModel.imageURL != nil, fade: viewModel.fadesBars)
        viewModel.fadesBars = true
    }
    
    private func applyTitle(_ title: String?, subtitle: String?, infoColor: UIColor?) {
        titleLabel.text = title
        titleLabel.isHidden = title == nil
        titleLabel.textColor = infoColor ?? .label
        subtitleLabel.text = subtitle
        subtitleLabel.isHidden = subtitle == nil
        subtitleLabel.textColor = infoColor ?? .secondaryLabel
        if #available(iOS 26.0, *) {
            let native = fold != nil
            navigationItem.attributedTitle = nil
            navigationItem.attributedSubtitle = nil
            if native, let infoColor {
                navigationItem.attributedTitle = title.map { AttributedString($0, attributes: AttributeContainer([.foregroundColor: infoColor])) }
                navigationItem.attributedSubtitle = subtitle.map { AttributedString($0, attributes: AttributeContainer([.foregroundColor: infoColor])) }
            } else {
                navigationItem.title = native ? title : nil
                navigationItem.subtitle = native ? subtitle : nil
            }
            if native {
                navigationItem.titleView = nil
                return
            }
        }
        navigationItem.titleView = title == nil && subtitle == nil ? nil : titleView
    }
    
    func setBarsHidden(_ hidden: Bool, fade: Bool, animated: Bool = true) {
        if barsShown == hidden {
            barsShown = !hidden
            UIView.animate(withDuration: animated ? 0.25 : 0, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut]) {
                self.scrubber.view.alpha = hidden ? 0 : 1
            }
            layoutScrubber()
        }
        guard let nav = navigationController, nav.isNavigationBarHidden != hidden else { return }
        if #available(iOS 26.0, *) {
            let update = {
                self.contentScrollView(for: .top)?.topEdgeEffect.isHidden = hidden
                self.contentScrollView(for: .bottom)?.bottomEdgeEffect.isHidden = hidden
                nav.setNavigationBarHidden(hidden, animated: animated)
                nav.setToolbarHidden(hidden, animated: animated)
            }
            if fade {
                UIView.transition(with: host.view, duration: 0.25, options: [.transitionCrossDissolve, .allowAnimatedContent, .beginFromCurrentState, .allowUserInteraction], animations: update)
            } else {
                update()
            }
        } else {
            nav.setNavigationBarHidden(hidden, animated: animated)
            nav.setToolbarHidden(hidden, animated: animated)
        }
        UIView.animate(withDuration: animated ? 0.25 : 0, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut]) {
            self.infoLabel.alpha = hidden ? 0 : 1
        }
    }
}
