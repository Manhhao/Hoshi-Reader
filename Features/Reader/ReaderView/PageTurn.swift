//
//  PageTurn.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import WebKit

struct PageSnapshotKey: Equatable {
    let url: URL
    let layout: WebViewState
    let textColor: String?
    let style: UIUserInterfaceStyle?
    let highlights: String?
}

struct PagePosition: Hashable {
    let spine: Int
    let page: Int
}

struct PageTurnContext {
    let viewModel: ReaderViewModel
    let userConfig: UserConfig
    let background: Color
    let colorScheme: ColorScheme
    let rootFrame: CGRect
    let readerTopInset: CGFloat
    let readerBottomInset: CGFloat
    let progressRow: CGFloat
    let foldedPhone: Bool
    let enterFocusMode: () -> Void
}

private struct PageSnapshot {
    let key: PageSnapshotKey
    let image: UIImage
    let progress: Double
}

final class PageFaceController: UIViewController {
    private(set) var position = PagePosition(spine: 0, page: 0)
    private(set) var overlayState: OverlayState?
    private var webSnapshot: UIView?
    private let host = UIHostingController(rootView: AnyView(EmptyView()))
    
    override func viewDidLoad() {
        super.viewDidLoad()
        view.clipsToBounds = true
        
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
    
    func update(position: PagePosition, overlayState: OverlayState, webSnapshot: UIView, webFrame: CGRect, size: CGSize, offset: CGFloat, context: PageTurnContext) {
        self.position = position
        self.overlayState = overlayState
        overrideUserInterfaceStyle = context.colorScheme == .dark ? .dark : .light
        view.backgroundColor = UIColor(context.background)
        
        self.webSnapshot?.removeFromSuperview()
        webSnapshot.frame = webFrame.offsetBy(dx: -offset, dy: 0)
        view.insertSubview(webSnapshot, at: 0)
        self.webSnapshot = webSnapshot
        
        let rootFrame = context.rootFrame
        host.rootView = AnyView(
            ReaderOverlay(
                viewModel: context.viewModel,
                state: overlayState,
                readerTopInset: context.readerTopInset,
                readerBottomInset: context.readerBottomInset,
                progressRow: context.progressRow,
                foldedPhone: context.foldedPhone
            )
            .frame(width: rootFrame.width, height: rootFrame.height)
            .offset(x: rootFrame.minX, y: rootFrame.minY)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(context.userConfig)
            .environment(\.colorScheme, context.colorScheme)
        )
        host.view.frame = CGRect(origin: CGPoint(x: -offset, y: 0), size: size)
        host.view.layoutIfNeeded()
    }
}

private final class FrameCallback: NSObject {
    private var block: (() -> Void)?
    private var link: CADisplayLink?
    
    init(_ block: @escaping () -> Void) {
        self.block = block
        super.init()
        
        let link = CADisplayLink(target: self, selector: #selector(fire))
        link.add(to: .main, forMode: .common)
        self.link = link
    }
    
    @objc private func fire() {
        link?.invalidate()
        link = nil
        
        let block = block
        self.block = nil
        block?()
    }
}

@MainActor
final class PageSnapshotter {
    static let readyScript = """
    Promise.all([...document.images].map(img => img.decode().catch(() => {}))).then(() => {
        var context = window.hoshiReader.getScrollContext();
        window.webkit.messageHandlers.snapshotterReady.postMessage(Math.floor(context.maxScroll / context.pageSize));
    });
    """
    
    private(set) weak var coordinator: ReaderWebView.Coordinator?
    private(set) var spine: Int?
    private(set) var key: PageSnapshotKey?
    private(set) var cue: String?
    let offsets: [Int]
    var isReady = false
    var isCapturing = false
    
    init(offsets: [Int]) {
        self.offsets = offsets
    }
    
    func makeWebView(_ coordinator: ReaderWebView.Coordinator, size: CGSize) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(coordinator, name: "snapshotterReady")
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        
        let webView = HoshiWKWebView(frame: CGRect(origin: .zero, size: size), configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.isScrollEnabled = false
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        if #available(iOS 26.0, *) {
            webView.scrollView.topEdgeEffect.isHidden = true
            webView.scrollView.bottomEdgeEffect.isHidden = true
            webView.scrollView.leftEdgeEffect.isHidden = true
            webView.scrollView.rightEdgeEffect.isHidden = true
        }
        webView.navigationDelegate = coordinator
        coordinator.webView = webView
        
        self.coordinator = coordinator
        spine = nil
        key = nil
        cue = nil
        isReady = false
        isCapturing = false
        return webView
    }
    
    func load(spine: Int, key: PageSnapshotKey, cues: String?) {
        guard let coordinator,
              let webView = coordinator.webView,
              let appDirectory = try? BookStorage.getAppDirectory() else {
            return
        }
        
        self.spine = spine
        self.key = key
        cue = nil
        isReady = false
        coordinator.currentURL = key.url
        coordinator.pendingSasayakiCues = cues
        coordinator.pendingHighlights = key.highlights
        webView.loadFileURL(key.url, allowingReadAccessTo: appDirectory)
    }
    
    func invalidate() {
        key = nil
    }
    
    func highlight(_ cue: String?, completion: @escaping ([Int]) -> Void) {
        guard let webView = coordinator?.webView else {
            completion([])
            return
        }
        
        let previousCue = self.cue
        self.cue = cue
        
        let script = """
        const reader = window.hoshiReader;
        const context = reader.getScrollContext();
        const scroll = Math.abs(context.scrollEl.scrollLeft);
        const pages = id => (reader.cueWrappers.get(id) || []).flatMap(wrapper => [...wrapper.getClientRects()].map(rect => {
            const center = (rect.left + rect.right) / 2;
            return Math.floor(((context.vertical ? reader.pageWidth - center : center) + scroll) / context.pageSize);
        }));
        const affected = pages(previous);
        if (cue) {
            reader.highlightSasayakiCue(cue, false);
        } else {
            reader.clearSasayakiCue();
        }
        return affected.concat(pages(cue));
        """
        
        webView.callAsyncJavaScript(script, arguments: ["previous": previousCue ?? NSNull(), "cue": cue ?? NSNull()], in: nil, in: .page) { result in
            completion((try? result.get()) as? [Int] ?? [])
        }
    }
    
    func capture(page: Int, completion: @escaping (UIImage?, Double) -> Void) {
        guard let webView = coordinator?.webView else {
            completion(nil, 0)
            return
        }
        
        let script = """
        const context = window.hoshiReader.getScrollContext();
        window.hoshiReader.setScrollOffset(context, page * context.pageSize);
        await document.fonts.ready;
        const images = [...document.querySelectorAll("img, image")].filter(element => {
            const rect = element.getBoundingClientRect();
            return rect.right > 0 && rect.left < innerWidth && rect.bottom > 0 && rect.top < innerHeight;
        });
        await Promise.all(images.map(element => element.decode?.().catch(() => {})));
        const frame = () => new Promise(resolve => requestAnimationFrame(resolve));
        const svgs = images.map(element => element.ownerSVGElement).filter(Boolean);
        svgs.forEach(svg => svg.style.visibility = "hidden");
        await frame();
        svgs.forEach(svg => svg.style.visibility = "");
        await frame();
        await frame();
        return window.hoshiReader.calculateProgress();
        """
        
        webView.callAsyncJavaScript(script, arguments: ["page": page], in: nil, in: .page) { result in
            guard case .success(let value) = result, let progress = value as? Double else {
                completion(nil, 0)
                return
            }
            
            webView.takeSnapshot(with: WKSnapshotConfiguration()) { image, _ in
                completion(image, progress)
            }
        }
    }
}

@MainActor
final class PageTurnController: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
    var context: PageTurnContext?
    private weak var overlayController: UIViewController?
    private weak var liveCoordinator: ReaderWebView.Coordinator?
    private weak var liveWebView: HoshiWKWebView?
    private let snapshotters = [PageSnapshotter(offsets: [1, 2]), PageSnapshotter(offsets: [-1, 0, -2])]
    private var pan: UIPanGestureRecognizer?
    nonisolated(unsafe) private weak var panDelegate: UIGestureRecognizerDelegate?
    private var snapshots: [PagePosition: PageSnapshot] = [:]
    private var lastPages: [Int: Int] = [:]
    private var livePosition: PagePosition?
    private var curlFaces: [PageFaceController] = []
    private var isInteracting = false
    private var hasPanBegun = false
    private var frameRateLink: CADisplayLink?
    private var runningTurns = 0 {
        didSet {
            frameRateLink?.invalidate()
            frameRateLink = runningTurns > 0 ? CADisplayLink(target: self, selector: #selector(holdFrameRate)) : nil
            frameRateLink?.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            frameRateLink?.add(to: .main, forMode: .common)
        }
    }
    
    var isActive: Bool {
        overlayController?.view.isHidden == false
    }
    
    private var pageViewController: UIPageViewController? {
        overlayController as? UIPageViewController
    }
    
    private var cardController: PageCardController? {
        overlayController as? PageCardController
    }
    
    private var isTurning: Bool {
        runningTurns > 0
    }
    
    private var canTurn: Bool {
        guard let context, let liveWebView else { return false }
        
        let viewModel = context.viewModel
        let config = context.userConfig
        return config.pageTurnAnimation && !config.continuousMode && !config.paragraphMode
            && !viewModel.isLoading && !viewModel.isPaginating && viewModel.activeSheet == nil && viewModel.imageURL == nil
            && !liveWebView.hasSelection
    }
    
    private var faces: [PageFaceController] {
        cardController?.faces ?? pageViewController?.viewControllers as? [PageFaceController] ?? []
    }
    
    private var face: PageFaceController? {
        faces.first
    }
    
    private var displayedPosition: PagePosition? {
        isActive ? face?.position : livePosition
    }
    
    private var curlLayers: [CALayer] {
        var layers = pageViewController.map { [$0.view.layer] } ?? []
        var curls: [CALayer] = []
        
        while let layer = layers.popLast() {
            layers += layer.sublayers ?? []
            if layer.filters?.contains(where: { ($0 as? NSObject)?.value(forKey: "name") as? String == "curl" }) == true {
                curls.append(layer)
            }
        }
        
        return curls
    }
    
    func attach(pageViewController: UIPageViewController) {
        overlayController = pageViewController
        pageViewController.dataSource = self
        pageViewController.delegate = self
        
        for recognizer in pageViewController.gestureRecognizers {
            if let pan = recognizer as? UIPanGestureRecognizer {
                setPan(pan, forwardingTo: pan.delegate)
                pan.addTarget(self, action: #selector(trackCurlPan))
            } else {
                recognizer.isEnabled = false
            }
        }
        
        let faces = pageViewController.spineLocation == .mid ? [PageFaceController(), PageFaceController()] : [PageFaceController()]
        pageViewController.setViewControllers(faces, direction: .forward, animated: false)
        
        resetPages()
    }
    
    func attach(cardController: PageCardController) {
        overlayController = cardController
        
        cardController.onTurnFinished = { [weak self] previousFace in
            self?.finishTurn(from: previousFace)
        }
        
        let cardPan = UIPanGestureRecognizer(target: self, action: #selector(dragCard))
        setPan(cardPan, forwardingTo: nil)
        resetPages()
    }
    
    private func setPan(_ pan: UIPanGestureRecognizer, forwardingTo delegate: UIGestureRecognizerDelegate?) {
        if let previousPan = self.pan {
            previousPan.view?.removeGestureRecognizer(previousPan)
        }
        
        self.pan = pan
        panDelegate = delegate
        pan.delegate = self
    }
    
    private func resetPages() {
        livePosition = nil
        runningTurns = 0
        snapshots = [:]
        lastPages = [:]
        
        liveWebView?.evaluateJavaScript("window.hoshiReader.notifyPageChanged()")
        attachPan()
    }
    
    func detach(_ viewController: UIViewController) {
        guard overlayController === viewController else { return }
        
        if let pan {
            pan.view?.removeGestureRecognizer(pan)
        }
        pan = nil
        
        snapshots = [:]
        curlFaces = []
        runningTurns = 0
    }
    
    func attachLiveWebView(_ coordinator: ReaderWebView.Coordinator, webView: HoshiWKWebView) {
        guard liveWebView !== webView else { return }
        
        liveCoordinator = coordinator
        liveWebView = webView
        
        livePosition = nil
        snapshots = [:]
        lastPages = [:]
        attachPan()
    }
    
    private func attachPan() {
        guard let pan, let liveWebView, pan.view !== liveWebView else { return }
        
        liveWebView.addGestureRecognizer(pan)
        for recognizer in liveWebView.gestureRecognizers ?? [] where recognizer is UISwipeGestureRecognizer {
            recognizer.require(toFail: pan)
        }
    }
    
    func makeSnapshotter(_ coordinator: ReaderWebView.Coordinator, index: Int, size: CGSize) -> WKWebView {
        snapshotters[index].makeWebView(coordinator, size: size)
    }
    
    func invalidateSnapshotter(_ coordinator: ReaderWebView.Coordinator) {
        snapshotters.first { $0.coordinator === coordinator }?.invalidate()
        requestCaptures()
    }
    
    func markSnapshotterReady(_ coordinator: ReaderWebView.Coordinator, lastPage: Int) {
        guard let snapshotter = snapshotters.first(where: { $0.coordinator === coordinator }),
              let spine = snapshotter.spine else {
            return
        }
        
        snapshotter.isReady = true
        lastPages[spine] = lastPage
        requestCaptures()
    }
    
    func updateLivePage(_ page: Int) {
        guard let url = liveCoordinator?.currentURL, let spine = liveCoordinator?.parent.spineURLs.firstIndex(of: url) else { return }
        
        livePosition = PagePosition(spine: spine, page: page / (faces.count > 1 ? 2 : 1))
        requestCaptures()
    }
    
    private func snapshotKey(for spine: Int) -> PageSnapshotKey? {
        guard let liveCoordinator, let viewModel = context?.viewModel, viewModel.spineURLs.indices.contains(spine) else { return nil }
        
        return PageSnapshotKey(
            url: viewModel.spineURLs[spine],
            layout: liveCoordinator.parent.layout,
            textColor: liveCoordinator.parent.textColor,
            style: liveWebView?.traitCollection.userInterfaceStyle,
            highlights: viewModel.spineHighlights(spine)
        )
    }
    
    private func shift(_ position: PagePosition, by delta: Int) -> PagePosition? {
        guard let viewModel = context?.viewModel else { return nil }
        
        var spine = position.spine
        var page = position.page + delta
        
        while page < 0, viewModel.spine(before: spine) >= 0, let last = lastPages[viewModel.spine(before: spine)] {
            spine = viewModel.spine(before: spine)
            page += last + 1
        }
        while let last = lastPages[spine], page > last, viewModel.spine(after: spine) < viewModel.spineURLs.count {
            page -= last + 1
            spine = viewModel.spine(after: spine)
        }
        
        guard page >= 0, page <= lastPages[spine] ?? page else { return nil }
        return PagePosition(spine: spine, page: page)
    }
    
    private func snapshot(_ position: PagePosition) -> PageSnapshot? {
        snapshots[position].flatMap { $0.key == snapshotKey(for: position.spine) ? $0 : nil }
    }
    
    func requestCaptures() {
        guard !isInteracting, let viewModel = context?.viewModel, let center = displayedPosition else { return }
        
        let cue = viewModel.sasayakiPlayer.currentCue?.id
        let nearby = Set((-2...2).compactMap { shift(center, by: $0) })
        snapshots = snapshots.filter { nearby.contains($0.key) && $0.value.key == snapshotKey(for: $0.key.spine) }
        
        for snapshotter in snapshotters where !snapshotter.isCapturing && snapshotter.coordinator != nil {
            let missing = snapshotter.offsets.compactMap { shift(center, by: $0) }.filter { snapshots[$0] == nil }
            let spineBefore = viewModel.spine(before: center.spine)
            let previousSpine = snapshotter.offsets.contains(-1) && center.page < 2 && spineBefore >= 0 && lastPages[spineBefore] == nil ? spineBefore : nil
            guard let spine = missing.first?.spine ?? previousSpine ?? snapshotter.spine, let key = snapshotKey(for: spine) else { continue }
            
            if snapshotter.key != key {
                snapshotter.load(spine: spine, key: key, cues: viewModel.spineCues(spine))
                continue
            }
            
            guard snapshotter.isReady, let lastPage = lastPages[spine] else { continue }
            
            if snapshotter.cue != cue {
                snapshotter.isCapturing = true
                snapshotter.highlight(cue) { [weak self, weak coordinator = snapshotter.coordinator] pages in
                    guard let self, coordinator === snapshotter.coordinator else { return }
                    
                    snapshotter.isCapturing = false
                    for page in pages {
                        self.snapshots[PagePosition(spine: spine, page: page)] = nil
                    }
                    self.requestCaptures()
                }
                continue
            }
            
            guard let position = missing.first(where: { $0.spine == spine && $0.page <= lastPage }) else { continue }
            
            snapshotter.isCapturing = true
            snapshotter.capture(page: position.page) { [weak self, weak coordinator = snapshotter.coordinator] image, progress in
                guard let self, coordinator === snapshotter.coordinator else { return }
                
                snapshotter.isCapturing = false
                if image == nil {
                    snapshotter.invalidate()
                } else if let image, snapshotter.key == key, snapshotter.cue == self.context?.viewModel.sasayakiPlayer.currentCue?.id {
                    self.snapshots[position] = PageSnapshot(key: key, image: image, progress: progress)
                }
                self.requestCaptures()
            }
        }
    }
    
    func allowsInstantTurn(forward: Bool) -> Bool {
        guard !isActive else { return false }
        guard canTurn, let position = livePosition, let target = shift(position, by: forward ? 1 : -1) else { return true }
        
        return snapshot(target) == nil && !snapshotters.contains { $0.spine == target.spine && $0.isReady && $0.key == snapshotKey(for: target.spine) }
    }
    
    func cover(forward: Bool) {
        guard !isActive,
              let overlayController,
              let position = livePosition,
              let target = shift(position, by: forward ? 1 : -1),
              let snapshot = snapshot(target) else {
            return
        }
        
        fill(faces, at: target, with: snapshot)
        overlayController.view.alpha = 1
        overlayController.view.isHidden = false
        catchUp()
    }
    
    private func prepareTurn(forward: Bool) -> Bool {
        guard canTurn,
              let context,
              let liveWebView,
              let overlayController,
              let face,
              let position = displayedPosition,
              let target = shift(position, by: forward ? 1 : -1),
              snapshot(target) != nil else {
            return false
        }
        
        let viewModel = context.viewModel
        let webFrame = liveWebView.convert(liveWebView.bounds, to: nil)
        let size = overlayController.view.bounds.size
        if !isActive || livePosition == face.position && viewModel.overlayState == face.overlayState {
            let wasFocused = viewModel.focusMode
            context.enterFocusMode()
            
            for (index, face) in faces.enumerated() {
                let cleanSnapshot = viewModel.popups.isEmpty ? nil : snapshot(position).map { UIImageView(image: $0.image) }
                guard let webSnapshot = cleanSnapshot ?? liveWebView.snapshotView(afterScreenUpdates: !wasFocused) else { return false }
                face.update(
                    position: position,
                    overlayState: viewModel.overlayState,
                    webSnapshot: webSnapshot,
                    webFrame: webFrame,
                    size: size,
                    offset: CGFloat(index) * size.width / 2,
                    context: context
                )
            }
        }
        
        if let cardController {
            cardController.startTurn(to: neighborFaces(at: target), forward: forward, isDark: context.colorScheme == .dark)
            runningTurns += 1
        } else {
            let back = neighborFaces(at: shift(position, by: -1))
            let next = neighborFaces(at: shift(position, by: 1))
            curlFaces = context.userConfig.verticalWriting ? next + faces + back : back + faces + next
        }
        dismissPopups()
        
        overlayController.view.layer.removeAllAnimations()
        if curlLayers.isEmpty {
            overlayController.view.layer.speed = 1
            overlayController.view.layer.timeOffset = 0
            overlayController.view.layer.beginTime = 0
        } else {
            setCurlSpeed(1)
        }
        overlayController.view.alpha = 1
        overlayController.view.isHidden = false
        return true
    }
    
    private func dismissPopups() {
        guard let viewModel = context?.viewModel, viewModel.popups.contains(where: \.showPopup) else { return }
        
        viewModel.clearSelection()
        viewModel.closePopups()
    }
    
    private func fill(_ faces: [PageFaceController], at position: PagePosition, with snapshot: PageSnapshot) {
        guard let context, let liveWebView, let size = overlayController?.view.bounds.size else { return }
        
        let overlayState = context.viewModel.overlayState(progress: snapshot.progress, spinePage: position.page * faces.count, spine: position.spine)
        let webFrame = liveWebView.convert(liveWebView.bounds, to: nil)
        
        for (index, face) in faces.enumerated() {
            face.update(
                position: position,
                overlayState: overlayState,
                webSnapshot: UIImageView(image: snapshot.image),
                webFrame: webFrame,
                size: size,
                offset: CGFloat(index) * size.width / 2,
                context: context
            )
        }
    }
    
    private func neighborFaces(at position: PagePosition?) -> [PageFaceController] {
        guard let position, let snapshot = snapshot(position) else { return [] }
        
        let neighbors = faces.map { _ in PageFaceController() }
        fill(neighbors, at: position, with: snapshot)
        return neighbors
    }
    
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard !isInteracting,
              let pan = gestureRecognizer as? UIPanGestureRecognizer,
              let liveWebView,
              let context else {
            return false
        }
        
        let translation = pan.translation(in: liveWebView)
        guard abs(translation.x) * 2 >= abs(translation.y) else { return false }
        
        cardController?.finishTurnNow()
        guard prepareTurn(forward: context.userConfig.verticalWriting ? translation.x > 0 : translation.x < 0) else {
            return false
        }
        
        isInteracting = true
        hasPanBegun = false
        
        if cardController == nil {
            watchPan(pan)
        }
        return true
    }
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        true
    }
    
    nonisolated override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || panDelegate?.responds(to: aSelector) == true
    }
    
    nonisolated override func forwardingTarget(for aSelector: Selector!) -> Any? {
        panDelegate?.responds(to: aSelector) == true ? panDelegate : nil
    }
    
    private func watchPan(_ pan: UIPanGestureRecognizer, frames: Int = 0) {
        _ = FrameCallback { [weak self, weak pan] in
            guard let self, let pan, self.isInteracting else { return }
            
            switch pan.state {
            case .began, .changed:
                guard !self.hasPanBegun else { return }
                guard frames >= 2 else {
                    self.watchPan(pan, frames: frames + 1)
                    return
                }
                pan.isEnabled = false
                pan.isEnabled = true
                if self.isInteracting {
                    self.endInteraction()
                }
            case .possible where pan.numberOfTouches > 0:
                self.watchPan(pan)
            default:
                self.endInteraction()
            }
        }
    }
    
    @objc private func trackCurlPan(_ pan: UIPanGestureRecognizer) {
        if pan.state == .began {
            hasPanBegun = true
        }
        
        guard pan.state != .began, pan.state != .changed, isInteracting else { return }
        endInteraction()
    }
    
    @objc private func dragCard(_ pan: UIPanGestureRecognizer) {
        guard isInteracting, let cardController else { return }
        
        switch pan.state {
        case .began, .changed:
            cardController.drag(by: pan.translation(in: pan.view).x)
        default:
            isInteracting = false
            cardController.release(velocity: pan.velocity(in: pan.view).x, isCancelled: pan.state != .ended)
            requestCaptures()
        }
    }
    
    private func endInteraction() {
        isInteracting = false
        
        if isTurning {
            speedUpCurl(toFinishIn: 0.2)
        } else {
            catchUp()
        }
        
        requestCaptures()
    }
    
    func pageViewController(_ pageViewController: UIPageViewController, viewControllerBefore viewController: UIViewController) -> UIViewController? {
        neighbor(of: viewController, offset: -1)
    }
    
    func pageViewController(_ pageViewController: UIPageViewController, viewControllerAfter viewController: UIViewController) -> UIViewController? {
        neighbor(of: viewController, offset: 1)
    }
    
    private func neighbor(of viewController: UIViewController, offset: Int) -> UIViewController? {
        guard let index = curlFaces.firstIndex(where: { $0 === viewController }),
              curlFaces.indices.contains(index + offset) else {
            return nil
        }
        return curlFaces[index + offset]
    }
    
    func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
        runningTurns += 1
        tintCurl()
    }
    
    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        finishTurn(from: completed ? previousViewControllers.first as? PageFaceController : nil)
    }
    
    private func finishTurn(from previousFace: PageFaceController?) {
        runningTurns -= 1
        
        if let previousFace, let face, face !== previousFace {
            let forward = (face.position.spine, face.position.page) > (previousFace.position.spine, previousFace.position.page)
            liveCoordinator?.navigate(forward ? .forward : .backward) { [weak self] in
                self?.catchUp()
            }
        } else {
            catchUp()
        }
        
        requestCaptures()
    }
    
    private func speedUpCurl(toFinishIn seconds: Double) {
        guard isTurning else { return }
        
        let durations = curlLayers.flatMap { layer in
            (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0)?.duration }
        }
        
        guard let duration = durations.max() else {
            _ = FrameCallback { [weak self] in
                self?.speedUpCurl(toFinishIn: seconds)
            }
            return
        }
        
        setCurlSpeed(Float(duration / seconds))
    }
    
    private func setCurlSpeed(_ speed: Float) {
        guard let layer = pageViewController?.view.layer else { return }
        
        let now = CACurrentMediaTime()
        layer.timeOffset = layer.convertTime(now, from: nil)
        layer.beginTime = layer.superlayer?.convertTime(now, from: nil) ?? now
        layer.speed = speed
    }
    
    @objc private func holdFrameRate() {}
    
    private func tintCurl() {
        guard let context, isTurning else { return }
        
        let traits = UITraitCollection(userInterfaceStyle: context.colorScheme == .dark ? .dark : .light)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        UIColor(context.background).resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let shade = { (factor: CGFloat, opacity: CGFloat) in
            UIColor(red: red * factor, green: green * factor, blue: blue * factor, alpha: alpha * opacity).cgColor
        }
        
        let spread = pageViewController?.isDoubleSided == true
        let colors = [
            "inputBackColor0": shade(1, spread ? 0 : 0.75),
            "inputBackColor1": shade(0.96, spread ? 1 : 0.85),
            "inputShadowColor": shade(0.2, 0.4)
        ]
        for layer in curlLayers {
            for (key, color) in colors where (layer.value(forKeyPath: "filters.curl.\(key)") as! CGColor?) != color {
                layer.setValue(color, forKeyPath: "filters.curl.\(key)")
            }
        }
        
        _ = FrameCallback { [weak self] in
            self?.tintCurl()
        }
    }
    
    private func catchUp(since start: CFTimeInterval = CACurrentMediaTime(), matchCount: Int = 0) {
        _ = FrameCallback { [weak self] in
            guard let self,
                  !self.isInteracting,
                  !self.isTurning,
                  self.isActive,
                  let face = self.face,
                  let viewModel = self.context?.viewModel else {
                return
            }
            
            let isCaughtUp = self.livePosition == face.position && viewModel.overlayState == face.overlayState && !viewModel.isLoading
            if isCaughtUp && matchCount >= 1 || CACurrentMediaTime() - start >= 1 && !viewModel.isLoading {
                self.hide()
            } else {
                self.catchUp(since: start, matchCount: isCaughtUp ? matchCount + 1 : 0)
            }
        }
    }
    
    private func hide() {
        guard let view = overlayController?.view else { return }
        
        UIView.animate(withDuration: 0.1 * Double(view.layer.speed), delay: 0, options: .allowUserInteraction) {
            view.alpha = 0
        } completion: { [weak self] _ in
            guard let self, !self.isInteracting, !self.isTurning else { return }
            view.isHidden = true
            view.alpha = 1
        }
    }
}

private final class PageCard: UIView {
    let content = UIView()
    let overlay = UIView()
    let outline = UIView()
    
    init() {
        super.init(frame: .zero)
        
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = .zero
        layer.shadowRadius = 12
        
        content.clipsToBounds = true
        content.layer.cornerCurve = .continuous
        overlay.alpha = 0
        
        outline.layer.borderColor = UIColor(white: 1, alpha: 0.15).cgColor
        outline.layer.borderWidth = 1
        outline.layer.cornerCurve = .continuous
        outline.alpha = 0
        
        addSubview(content)
        content.addSubview(overlay)
        content.addSubview(outline)
    }
    
    required init?(coder: NSCoder) { fatalError() }
    
    func layOut(in rect: CGRect, cornerRadius: CGFloat) {
        bounds = rect
        center = CGPoint(x: rect.midX, y: rect.midY)
        
        content.frame = rect
        content.layer.cornerRadius = cornerRadius
        overlay.frame = rect
        
        outline.frame = rect
        outline.layer.cornerRadius = cornerRadius
        
        layer.shadowPath = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius).cgPath
    }
    
    func update(translation: CGFloat, overlayAlpha: CGFloat, outlineAlpha: CGFloat) {
        transform = CGAffineTransform(translationX: translation, y: 0)
        overlay.alpha = overlayAlpha
        outline.alpha = outlineAlpha
    }
}

final class PageCardController: UIViewController {
    var onTurnFinished: ((PageFaceController?) -> Void)?
    private(set) var faces: [PageFaceController]
    private var targetFaces: [PageFaceController] = []
    private var currentCard = PageCard()
    private var targetCard = PageCard()
    private let exitDirection: CGFloat
    private var isForward = true
    private var isDark = false
    private var offset: CGFloat = 0
    private var animator: UIViewPropertyAnimator?
    private let flickSpeed: CGFloat = 400
    private let minimumProgress: CGFloat = 1 / 3
    private let bottomShift: CGFloat = 0.2
    
    private var topCard: PageCard {
        isForward ? currentCard : targetCard
    }
    
    private var bottomCard: PageCard {
        isForward ? targetCard : currentCard
    }
    
    init(isSpread: Bool, verticalWriting: Bool) {
        faces = isSpread ? [PageFaceController(), PageFaceController()] : [PageFaceController()]
        exitDirection = verticalWriting ? 1 : -1
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) { fatalError() }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        if #available(iOS 26.0, *) {
            view.cornerConfiguration = .corners(radius: .containerConcentric())
        }
        
        view.addSubview(targetCard)
        view.addSubview(currentCard)
        add(faces, to: currentCard)
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        
        var cornerRadius: CGFloat = 0
        if #available(iOS 26.0, *) {
            cornerRadius = view.effectiveRadius(corner: .allCorners)
        }
        
        currentCard.layOut(in: view.bounds, cornerRadius: cornerRadius)
        targetCard.layOut(in: view.bounds, cornerRadius: cornerRadius)
        
        layOut(faces)
        layOut(targetFaces)
    }
    
    func startTurn(to targetFaces: [PageFaceController], forward: Bool, isDark: Bool) {
        self.targetFaces = targetFaces
        isForward = forward
        self.isDark = isDark
        
        add(targetFaces, to: targetCard)
        if forward {
            view.sendSubviewToBack(targetCard)
        } else {
            view.bringSubviewToFront(targetCard)
        }
        
        topCard.layer.shadowOpacity = isDark ? 0.6 : 0.3
        bottomCard.layer.shadowOpacity = 0
        topCard.overlay.backgroundColor = .white
        bottomCard.overlay.backgroundColor = isDark && !forward ? .white : .black
        
        offset = forward ? 0 : 1
        updateCards()
    }
    
    func drag(by translation: CGFloat) {
        let start: CGFloat = isForward ? 0 : 1
        offset = min(max(start + translation * exitDirection / view.bounds.width, 0), 1)
        updateCards()
    }
    
    func release(velocity: CGFloat, isCancelled: Bool) {
        let speed = velocity * exitDirection * (isForward ? 1 : -1)
        let progress = isForward ? offset : 1 - offset
        let completes = !isCancelled && (speed > flickSpeed || speed > -flickSpeed && progress > minimumProgress)
        let target: CGFloat = completes == isForward ? 1 : 0
        
        let distance = target - offset
        let widthsPerSecond = velocity * exitDirection / view.bounds.width
        let initialVelocity = distance == 0 ? 0 : min(widthsPerSecond / distance, 25)
        let timing = UISpringTimingParameters(duration: 0.5, bounce: -0.25, initialVelocity: CGVector(dx: initialVelocity, dy: 0))
        let animator = UIViewPropertyAnimator(duration: 0, timingParameters: timing)
        
        animator.addAnimations {
            self.offset = target
            self.updateCards()
        }
        animator.addCompletion { [weak self] _ in
            self?.finishTurn(completed: completes)
        }
        
        animator.startAnimation()
        self.animator = animator
    }
    
    func finishTurnNow() {
        animator?.stopAnimation(false)
        animator?.finishAnimation(at: .end)
    }
    
    private func finishTurn(completed: Bool) {
        animator = nil
        let previousFace = completed ? faces.first : nil
        
        if completed {
            remove(faces)
            faces = targetFaces
            swap(&currentCard, &targetCard)
        } else {
            remove(targetFaces)
        }
        
        targetFaces = []
        currentCard.update(translation: 0, overlayAlpha: 0, outlineAlpha: 0)
        targetCard.update(translation: 0, overlayAlpha: 0, outlineAlpha: 0)
        targetCard.layer.shadowOpacity = 0
        
        onTurnFinished?(previousFace)
    }
    
    private func updateCards() {
        let width = view.bounds.width
        let progress = isForward ? offset : 1 - offset
        let outlineAlpha = isDark ? min(1, offset * 10, (1 - offset) * 10) : 0
        let lightenAlpha = isDark ? 0.12 * progress : 0
        let dimAlpha = 0.2 * (1 - offset)
        
        topCard.update(
            translation: exitDirection * width * offset,
            overlayAlpha: isForward ? lightenAlpha : 0,
            outlineAlpha: outlineAlpha
        )
        
        bottomCard.update(
            translation: -exitDirection * bottomShift * width * (1 - offset),
            overlayAlpha: isDark && !isForward ? lightenAlpha : dimAlpha,
            outlineAlpha: 0
        )
    }
    
    private func add(_ faces: [PageFaceController], to card: PageCard) {
        for face in faces {
            addChild(face)
            card.content.insertSubview(face.view, belowSubview: card.overlay)
            face.didMove(toParent: self)
        }
        
        layOut(faces)
    }
    
    private func remove(_ faces: [PageFaceController]) {
        for face in faces {
            face.willMove(toParent: nil)
            face.view.removeFromSuperview()
            face.removeFromParent()
        }
    }
    
    private func layOut(_ faces: [PageFaceController]) {
        let faceWidth = view.bounds.width / CGFloat(faces.count)
        
        for (index, face) in faces.enumerated() {
            face.view.frame = CGRect(x: CGFloat(index) * faceWidth, y: 0, width: faceWidth, height: view.bounds.height)
        }
    }
}

struct PageTurnOverlay: UIViewControllerRepresentable {
    let controller: PageTurnController
    let turnContext: PageTurnContext
    
    func makeCoordinator() -> PageTurnController {
        controller
    }
    
    func makeUIViewController(context: Context) -> UIViewController {
        if turnContext.userConfig.pageTurnStyle == .card {
            let cardController = PageCardController(isSpread: turnContext.viewModel.foldWidth > 0, verticalWriting: turnContext.userConfig.verticalWriting)
            cardController.view.isHidden = true
            controller.attach(cardController: cardController)
            return cardController
        }
        
        let spineLocation: UIPageViewController.SpineLocation = turnContext.viewModel.foldWidth > 0 ? .mid : turnContext.userConfig.verticalWriting ? .max : .min
        let pageViewController = UIPageViewController(
            transitionStyle: .pageCurl,
            navigationOrientation: .horizontal,
            options: [.spineLocation: spineLocation.rawValue]
        )
        
        pageViewController.isDoubleSided = spineLocation == .mid
        pageViewController.view.backgroundColor = .clear
        pageViewController.view.isHidden = true
        
        controller.attach(pageViewController: pageViewController)
        return pageViewController
    }
    
    func updateUIViewController(_ viewController: UIViewController, context: Context) {
        controller.context = turnContext
    }
    
    static func dismantleUIViewController(_ viewController: UIViewController, coordinator: PageTurnController) {
        coordinator.detach(viewController)
    }
}
