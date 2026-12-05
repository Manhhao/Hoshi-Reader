//
//  PageCurl.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import WebKit

struct PageCurlKey: Equatable {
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

struct PageCurlContext {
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
    let key: PageCurlKey
    let image: UIImage
    let progress: Double
}

final class PageCurlFaceController: UIViewController {
    private(set) var position = PagePosition(spine: 0, page: 0)
    private(set) var overlayState: OverlayState?
    private var web: UIView?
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
    
    func update(position: PagePosition, overlayState: OverlayState, web: UIView, webFrame: CGRect, size: CGSize, offset: CGFloat, context: PageCurlContext) {
        self.position = position
        self.overlayState = overlayState
        overrideUserInterfaceStyle = context.colorScheme == .dark ? .dark : .light
        view.backgroundColor = UIColor(context.background)
        
        self.web?.removeFromSuperview()
        web.frame = webFrame.offsetBy(dx: -offset, dy: 0)
        view.insertSubview(web, at: 0)
        self.web = web
        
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
    private(set) var key: PageCurlKey?
    private(set) var cue: String?
    let offsets: [Int]
    var ready = false
    var capturing = false
    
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
        ready = false
        capturing = false
        return webView
    }
    
    func load(spine: Int, key: PageCurlKey, cues: String?) {
        guard let coordinator,
              let webView = coordinator.webView,
              let appDirectory = try? BookStorage.getAppDirectory() else {
            return
        }
        
        self.spine = spine
        self.key = key
        cue = nil
        ready = false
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
        
        let previous = self.cue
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
        webView.callAsyncJavaScript(script, arguments: ["previous": previous ?? NSNull(), "cue": cue ?? NSNull()], in: nil, in: .page) { result in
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
final class PageCurlController: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
    var context: PageCurlContext?
    private weak var pageViewController: UIPageViewController?
    private weak var liveCoordinator: ReaderWebView.Coordinator?
    private weak var liveWebView: HoshiWKWebView?
    private let snapshotters = [PageSnapshotter(offsets: [1, 2]), PageSnapshotter(offsets: [-1, 0, -2])]
    private var pan: UIPanGestureRecognizer?
    nonisolated(unsafe) private weak var panDelegate: UIGestureRecognizerDelegate?
    private var snapshots: [PagePosition: PageSnapshot] = [:]
    private var lastPages: [Int: Int] = [:]
    private var livePosition: PagePosition?
    private var sequence: [PageCurlFaceController] = []
    private var interactive = false
    private var interactionBegan = false
    private var frameRateLink: CADisplayLink?
    private var turns = 0 {
        didSet {
            frameRateLink?.invalidate()
            frameRateLink = turns > 0 ? CADisplayLink(target: self, selector: #selector(holdFrameRate)) : nil
            frameRateLink?.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            frameRateLink?.add(to: .main, forMode: .common)
        }
    }
    
    var isActive: Bool {
        pageViewController?.view.isHidden == false
    }
    
    private var turning: Bool {
        turns > 0
    }
    
    private var canCurl: Bool {
        guard let context, let liveWebView else { return false }
        let viewModel = context.viewModel
        let config = context.userConfig
        return config.pageCurl && !config.continuousMode && !config.paragraphMode
            && !viewModel.isLoading && !viewModel.isPaginating && viewModel.activeSheet == nil && viewModel.imageURL == nil
            && !liveWebView.hasSelection
    }
    
    private var faces: [PageCurlFaceController] {
        pageViewController?.viewControllers as? [PageCurlFaceController] ?? []
    }
    
    private var face: PageCurlFaceController? {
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
        self.pageViewController = pageViewController
        pageViewController.dataSource = self
        pageViewController.delegate = self
        if let pan {
            pan.view?.removeGestureRecognizer(pan)
        }
        for recognizer in pageViewController.gestureRecognizers {
            if let pan = recognizer as? UIPanGestureRecognizer {
                self.pan = pan
                panDelegate = pan.delegate
                pan.delegate = self
                pan.addTarget(self, action: #selector(panned))
            } else {
                recognizer.isEnabled = false
            }
        }
        
        let faces = pageViewController.spineLocation == .mid ? [PageCurlFaceController(), PageCurlFaceController()] : [PageCurlFaceController()]
        pageViewController.setViewControllers(faces, direction: .forward, animated: false)
        livePosition = nil
        turns = 0
        snapshots = [:]
        lastPages = [:]
        liveWebView?.evaluateJavaScript("window.hoshiReader.notifyPageChanged()")
        attachPan()
    }
    
    func detach(_ pageViewController: UIPageViewController) {
        guard self.pageViewController === pageViewController else { return }
        if let pan {
            pan.view?.removeGestureRecognizer(pan)
        }
        pan = nil
        snapshots = [:]
        sequence = []
        turns = 0
    }
    
    func attachLive(_ coordinator: ReaderWebView.Coordinator, webView: HoshiWKWebView) {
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
    
    func snapshotterTerminated(_ coordinator: ReaderWebView.Coordinator) {
        snapshotters.first { $0.coordinator === coordinator }?.invalidate()
        requestCaptures()
    }
    
    func snapshotterReady(_ coordinator: ReaderWebView.Coordinator, lastPage: Int) {
        guard let snapshotter = snapshotters.first(where: { $0.coordinator === coordinator }),
              let spine = snapshotter.spine else {
            return
        }
        
        snapshotter.ready = true
        lastPages[spine] = lastPage
        requestCaptures()
    }
    
    func livePageChanged(_ page: Int) {
        guard let url = liveCoordinator?.currentURL, let spine = liveCoordinator?.parent.spineURLs.firstIndex(of: url) else { return }
        livePosition = PagePosition(spine: spine, page: page / (pageViewController?.spineLocation == .mid ? 2 : 1))
        requestCaptures()
    }
    
    private func key(_ spine: Int) -> PageCurlKey? {
        guard let liveCoordinator, let viewModel = context?.viewModel, viewModel.spineURLs.indices.contains(spine) else { return nil }
        return PageCurlKey(
            url: viewModel.spineURLs[spine],
            layout: liveCoordinator.parent.layout,
            textColor: liveCoordinator.parent.textColor,
            style: liveWebView?.traitCollection.userInterfaceStyle,
            highlights: viewModel.spineHighlights(spine)
        )
    }
    
    private func step(_ position: PagePosition, _ delta: Int) -> PagePosition? {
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
        snapshots[position].flatMap { $0.key == key(position.spine) ? $0 : nil }
    }
    
    func requestCaptures() {
        guard !interactive, let viewModel = context?.viewModel, let center = displayedPosition else { return }
        let cue = viewModel.sasayakiPlayer.currentCue?.id
        let nearby = Set((-2...2).compactMap { step(center, $0) })
        snapshots = snapshots.filter { nearby.contains($0.key) && $0.value.key == key($0.key.spine) }
        
        for snapshotter in snapshotters where !snapshotter.capturing && snapshotter.coordinator != nil {
            let wanted = snapshotter.offsets.compactMap { step(center, $0) }.filter { snapshots[$0] == nil }
            let before = viewModel.spine(before: center.spine)
            let previous = snapshotter.offsets.contains(-1) && center.page < 2 && before >= 0 && lastPages[before] == nil ? before : nil
            guard let spine = wanted.first?.spine ?? previous ?? snapshotter.spine, let key = key(spine) else { continue }
            
            if snapshotter.key != key {
                snapshotter.load(spine: spine, key: key, cues: viewModel.spineCues(spine))
                continue
            }
            guard snapshotter.ready, let lastPage = lastPages[spine] else { continue }
            
            if snapshotter.cue != cue {
                snapshotter.capturing = true
                snapshotter.highlight(cue) { [weak self, weak coordinator = snapshotter.coordinator] pages in
                    guard let self, coordinator === snapshotter.coordinator else { return }
                    snapshotter.capturing = false
                    for page in pages {
                        self.snapshots[PagePosition(spine: spine, page: page)] = nil
                    }
                    self.requestCaptures()
                }
                continue
            }
            guard let position = wanted.first(where: { $0.spine == spine && $0.page <= lastPage }) else { continue }
            
            snapshotter.capturing = true
            snapshotter.capture(page: position.page) { [weak self, weak coordinator = snapshotter.coordinator] image, progress in
                guard let self, coordinator === snapshotter.coordinator else { return }
                snapshotter.capturing = false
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
        guard canCurl, let position = livePosition, let target = step(position, forward ? 1 : -1) else { return true }
        return snapshot(target) == nil && !snapshotters.contains { $0.spine == target.spine && $0.ready && $0.key == key(target.spine) }
    }
    
    func cover(forward: Bool) {
        guard !isActive,
              let pageViewController,
              let position = livePosition,
              let target = step(position, forward ? 1 : -1),
              let snapshot = snapshot(target) else {
            return
        }
        
        fill(faces, at: target, with: snapshot)
        pageViewController.view.alpha = 1
        pageViewController.view.isHidden = false
        catchUp()
    }
    
    private func prepare(forward: Bool) -> Bool {
        guard canCurl,
              let context,
              let liveWebView,
              let pageViewController,
              let face,
              let position = displayedPosition,
              let target = step(position, forward ? 1 : -1),
              snapshot(target) != nil else {
            return false
        }
        
        let viewModel = context.viewModel
        let webFrame = liveWebView.convert(liveWebView.bounds, to: nil)
        let size = pageViewController.view.bounds.size
        if !isActive || livePosition == face.position && viewModel.overlayState == face.overlayState {
            let focused = viewModel.focusMode
            context.enterFocusMode()
            for (index, face) in faces.enumerated() {
                let clean = viewModel.popups.isEmpty ? nil : snapshot(position).map { UIImageView(image: $0.image) }
                guard let web = clean ?? liveWebView.snapshotView(afterScreenUpdates: !focused) else { return false }
                face.update(
                    position: position,
                    overlayState: viewModel.overlayState,
                    web: web,
                    webFrame: webFrame,
                    size: size,
                    offset: CGFloat(index) * size.width / 2,
                    context: context
                )
            }
        }
        
        let back = neighborFaces(at: step(position, -1))
        let next = neighborFaces(at: step(position, 1))
        sequence = context.userConfig.verticalWriting ? next + faces + back : back + faces + next
        dismissPopups()
        
        pageViewController.view.layer.removeAllAnimations()
        if curlLayers.isEmpty {
            pageViewController.view.layer.speed = 1
            pageViewController.view.layer.timeOffset = 0
            pageViewController.view.layer.beginTime = 0
        } else {
            setSpeed(1)
        }
        pageViewController.view.alpha = 1
        pageViewController.view.isHidden = false
        return true
    }
    
    private func dismissPopups() {
        guard let viewModel = context?.viewModel, viewModel.popups.contains(where: \.showPopup) else { return }
        viewModel.clearSelection()
        viewModel.closePopups()
    }
    
    private func fill(_ faces: [PageCurlFaceController], at position: PagePosition, with snapshot: PageSnapshot) {
        guard let context, let liveWebView, let size = pageViewController?.view.bounds.size else { return }
        let overlayState = context.viewModel.overlayState(progress: snapshot.progress, spinePage: position.page * faces.count, spine: position.spine)
        let webFrame = liveWebView.convert(liveWebView.bounds, to: nil)
        for (index, face) in faces.enumerated() {
            face.update(
                position: position,
                overlayState: overlayState,
                web: UIImageView(image: snapshot.image),
                webFrame: webFrame,
                size: size,
                offset: CGFloat(index) * size.width / 2,
                context: context
            )
        }
    }
    
    private func neighborFaces(at position: PagePosition?) -> [PageCurlFaceController] {
        guard let position, let snapshot = snapshot(position) else { return [] }
        let neighbors = faces.map { _ in PageCurlFaceController() }
        fill(neighbors, at: position, with: snapshot)
        return neighbors
    }
    
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard !interactive,
              let pan = gestureRecognizer as? UIPanGestureRecognizer,
              let liveWebView,
              let context else {
            return false
        }
        
        let translation = pan.translation(in: liveWebView)
        guard abs(translation.x) * 2 >= abs(translation.y),
              prepare(forward: context.userConfig.verticalWriting ? translation.x > 0 : translation.x < 0) else {
            return false
        }
        
        interactive = true
        interactionBegan = false
        watch(pan)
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
    
    private func watch(_ pan: UIPanGestureRecognizer, frames: Int = 0) {
        _ = FrameCallback { [weak self, weak pan] in
            guard let self, let pan, self.interactive else { return }
            switch pan.state {
            case .began, .changed:
                guard !self.interactionBegan else { return }
                guard frames >= 2 else {
                    self.watch(pan, frames: frames + 1)
                    return
                }
                pan.isEnabled = false
                pan.isEnabled = true
                if self.interactive {
                    self.endInteraction()
                }
            case .possible where pan.numberOfTouches > 0:
                self.watch(pan)
            default:
                self.endInteraction()
            }
        }
    }
    
    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        if pan.state == .began {
            interactionBegan = true
        }
        guard pan.state != .began, pan.state != .changed, interactive else { return }
        endInteraction()
    }
    
    private func endInteraction() {
        interactive = false
        if turning {
            accelerate(to: 0.2)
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
        guard let index = sequence.firstIndex(where: { $0 === viewController }),
              sequence.indices.contains(index + offset) else {
            return nil
        }
        return sequence[index + offset]
    }
    
    func pageViewController(_ pageViewController: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
        turns += 1
        tintCurl()
    }
    
    func pageViewController(_ pageViewController: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        turns -= 1
        if completed, let old = previousViewControllers.first as? PageCurlFaceController, let face, face !== old {
            let forward = (face.position.spine, face.position.page) > (old.position.spine, old.position.page)
            liveCoordinator?.navigate(forward ? .forward : .backward) { [weak self] in
                self?.catchUp()
            }
        } else {
            catchUp()
        }
        requestCaptures()
    }
    
    private func accelerate(to seconds: Double) {
        guard turning else { return }
        let durations = curlLayers.flatMap { layer in
            (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0)?.duration }
        }
        guard let duration = durations.max() else {
            _ = FrameCallback { [weak self] in
                self?.accelerate(to: seconds)
            }
            return
        }
        setSpeed(Float(duration / seconds))
    }
    
    private func setSpeed(_ speed: Float) {
        guard let layer = pageViewController?.view.layer else { return }
        let now = CACurrentMediaTime()
        layer.timeOffset = layer.convertTime(now, from: nil)
        layer.beginTime = layer.superlayer?.convertTime(now, from: nil) ?? now
        layer.speed = speed
    }
    
    @objc private func holdFrameRate() {}
    
    private func tintCurl() {
        guard let context, turning else { return }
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
    
    private func catchUp(since start: CFTimeInterval = CACurrentMediaTime(), matched: Int = 0) {
        _ = FrameCallback { [weak self] in
            guard let self,
                  !self.interactive,
                  !self.turning,
                  self.isActive,
                  let face = self.face,
                  let viewModel = self.context?.viewModel else {
                return
            }
            
            let caughtUp = self.livePosition == face.position && viewModel.overlayState == face.overlayState && !viewModel.isLoading
            if caughtUp && matched >= 1 || CACurrentMediaTime() - start >= 1 && !viewModel.isLoading {
                self.hide()
            } else {
                self.catchUp(since: start, matched: caughtUp ? matched + 1 : 0)
            }
        }
    }
    
    private func hide() {
        guard let view = pageViewController?.view else { return }
        UIView.animate(withDuration: 0.1 * Double(view.layer.speed), delay: 0, options: .allowUserInteraction) {
            view.alpha = 0
        } completion: { [weak self] _ in
            guard let self, !self.interactive, !self.turning else { return }
            view.isHidden = true
            view.alpha = 1
        }
    }
}

struct PageCurlOverlay: UIViewControllerRepresentable {
    let controller: PageCurlController
    let curlContext: PageCurlContext
    
    func makeCoordinator() -> PageCurlController {
        controller
    }
    
    func makeUIViewController(context: Context) -> UIPageViewController {
        let spineLocation: UIPageViewController.SpineLocation = curlContext.viewModel.foldWidth > 0 ? .mid : curlContext.userConfig.verticalWriting ? .max : .min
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
    
    func updateUIViewController(_ pageViewController: UIPageViewController, context: Context) {
        controller.context = curlContext
    }
    
    static func dismantleUIViewController(_ pageViewController: UIPageViewController, coordinator: PageCurlController) {
        coordinator.detach(pageViewController)
    }
}
