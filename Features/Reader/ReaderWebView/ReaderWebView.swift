//
//  ReaderWebView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import WebKit
import SwiftUI
import UIKit

enum NavigationDirection {
    case forward
    case backward
}

struct SelectionData {
    let text: String
    let sentence: String
    let rect: CGRect
    var normalizedOffset: Int?
    var clozeOffset: Int?
}

struct HighlightData {
    let id: UUID
    let start: Int
    let offset: Int
    let text: String
    let textFurigana: String?
}

enum WebViewCommand {
    case loadSpine(url: URL, progress: Double, fragment: String?, sasayakiCues: String? = nil, highlights: String? = nil)
    case restoreProgress(Double)
    case jumpToFragment(String)
    case clearSelection
    case updateTextColor(String?)
    case updateSasayakiColors(textHex: String, backgroundHex: String, underlineHex: String)
    case updateSasayakiUnderlineThickness(Double)
    case applySasayakiCues(String, completion: (() -> Void)? = nil)
    case highlightSasayakiCue(id: String, reveal: Bool)
    case clearSasayakiCue
    case scrollToSasayakiImage(index: Int, completion: ((Bool) -> Void)? = nil)
    case removeHighlight(String)
    case showSearchHighlight(offset: Int, length: Int)
    case paginate(NavigationDirection)
}

@Observable
@MainActor
class WebViewBridge {
    private(set) var spineURL: URL?
    private(set) var progress: Double = 0
    private(set) var sasayakiCues: String?
    private(set) var highlights: String?
    var pendingCommands: [WebViewCommand] = []
    
    func send(_ command: WebViewCommand) {
        pendingCommands.append(command)
    }
    
    func updateState(url: URL, progress: Double, sasayakiCues: String? = nil, highlights: String? = nil) {
        self.spineURL = url
        self.progress = progress
        self.sasayakiCues = sasayakiCues
        self.highlights = highlights
    }
    
    func updateProgress(_ progress: Double) {
        self.progress = progress
    }
    
    func updateHighlights(_ highlights: String?) {
        self.highlights = highlights
    }
}

final class HoshiWKWebView: WKWebView {
    var onHighlightCreated: ((HighlightColor, HighlightData) -> Void)?
    var onHighlightUpdated: ((HighlightColor, UUID) -> Void)?
    var hasSelection: Bool = false
    
    override var safeAreaInsets: UIEdgeInsets { .zero }
    
    // https://stackoverflow.com/a/78488754
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard hasSelection else { return }
        let children = HighlightColor.allCases.map { color in
            let swatch = UIImage(systemName: "circle.fill")?.withTintColor(UIColor(color.swatch), renderingMode: .alwaysOriginal)
            return UIAction(title: color.rawValue.capitalized, image: swatch) { [weak self] _ in
                self?.createHighlight(color: color)
            }
        }
        let menu = UIMenu(
            title: "Highlight",
            image: UIImage(systemName: "highlighter"),
            options: [.displayAsPalette],
            preferredElementSize: .medium,
            children: children
        )
        builder.remove(menu: .learn)
        builder.insertSibling(menu, beforeMenu: .standardEdit)
    }
    
    private func createHighlight(color: HighlightColor) {
        let id = UUID()
        let script = "window.hoshiHighlights.createHighlight('\(color.rawValue)', '\(id.uuidString)')"
        evaluateJavaScript(script) { [weak self] result, _ in
            guard let body = result as? [String: Any] else { return }
            if let existing = (body["id"] as? String).flatMap({ UUID(uuidString: $0) }) {
                self?.onHighlightUpdated?(color, existing)
                return
            }
            
            guard let start = body["start"] as? Int,
                  let offset = body["offset"] as? Int,
                  let text = body["text"] as? String else {
                return
            }
            self?.onHighlightCreated?(color, HighlightData(
                id: id,
                start: start,
                offset: offset,
                text: text,
                textFurigana: body["textFurigana"] as? String
            ))
        }
    }
}

struct ReaderWebView: UIViewRepresentable {
    @Environment(\.readerViewController) private var readerViewController
    let userConfig: UserConfig
    let rootURL: URL
    let layout: WebViewState
    let spineURLs: [URL]
    var secondSidePages: Set<URL> = []
    var pairedImages: [URL: URL] = [:]
    var onPagesChanged: ([[Int]]) -> Void
    var onPageChanged: (URL, Int) -> Void
    let viewSize: CGSize
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    var foldWidth: CGFloat = 0
    let bridge: WebViewBridge
    let textColor: String?
    let sasayakiTextColor: Color
    let sasayakiBackgroundColor: Color
    let sasayakiUnderlineColor: Color
    var onNextSpine: () -> Bool
    var onPreviousSpine: () -> Bool
    var onSaveBookmark: (Double) -> Void
    var onInternalLink: (URL) -> Bool
    var onInternalJump: (Double) -> Void
    var onTextSelected: ((SelectionData) -> Int?)
    var onTapOutside: (() -> Void)
    var onPageTurn: (() -> Void)
    var onRestoreCompleted: (() -> Void)
    var onProcessTerminated: (() -> Void)
    var onHighlightCreated: (HighlightColor, HighlightData) -> Void
    var onHighlightUpdated: (HighlightColor, UUID) -> Void
    var onImageTapped: (URL) -> Void
    var onPageCuesChanged: ([String], Bool?) -> Void
    var pageTurn: PageTurnController?
    var isSnapshotter = false
    var snapshotterIndex = 0
    let maxSelectionLength: Int = 16
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    func makeUIView(context: Context) -> WKWebView {
        if isSnapshotter, let pageTurn {
            return pageTurn.makeSnapshotter(context.coordinator, index: snapshotterIndex, size: viewSize)
        }
        
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "textSelected")
        config.userContentController.add(context.coordinator, name: "restoreCompleted")
        config.userContentController.add(context.coordinator, name: "selectionState")
        config.userContentController.add(context.coordinator, name: "imageTapped")
        config.userContentController.add(context.coordinator, name: "pageChanged")
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        
        let webView = HoshiWKWebView(frame: CGRect(origin: .zero, size: viewSize), configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        readerViewController.value?.setReaderScrollView(webView.scrollView)
        webView.scrollView.isScrollEnabled = false
        webView.navigationDelegate = context.coordinator
        
        let coordinator = context.coordinator
        webView.onHighlightCreated = { [weak coordinator] color, creation in
            coordinator?.parent.onHighlightCreated(color, creation)
        }
        webView.onHighlightUpdated = { [weak coordinator] color, id in
            coordinator?.parent.onHighlightUpdated(color, id)
        }
        
        let swipeLeft = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSwipeLeft(_:)))
        swipeLeft.direction = .left
        swipeLeft.delegate = context.coordinator
        swipeLeft.cancelsTouchesInView = false
        swipeLeft.delaysTouchesEnded = false
        webView.addGestureRecognizer(swipeLeft)
        
        let swipeRight = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSwipeRight(_:)))
        swipeRight.direction = .right
        swipeRight.delegate = context.coordinator
        swipeRight.cancelsTouchesInView = false
        swipeRight.delaysTouchesEnded = false
        webView.addGestureRecognizer(swipeRight)
        
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.delegate = context.coordinator
        tap.require(toFail: swipeLeft)
        tap.require(toFail: swipeRight)
        tap.cancelsTouchesInView = false
        tap.delaysTouchesEnded = false
        webView.addGestureRecognizer(tap)
        
        context.coordinator.webView = webView
        Task { @MainActor [weak coordinator] in
            guard let coordinator else { return }
            coordinator.parent.onPagesChanged(coordinator.pageStarts)
        }
        
        webView.alpha = 0
        
        WebViewPreloader.shared.close()
        
        return webView
    }
    
    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if isSnapshotter {
            pageTurn?.requestCaptures()
            return
        }
        if let webView = webView as? HoshiWKWebView {
            pageTurn?.attachLiveWebView(context.coordinator, webView: webView)
        }
        context.coordinator.measurePages()
        
        if !bridge.pendingCommands.isEmpty {
            let commands = bridge.pendingCommands
            bridge.pendingCommands.removeAll()
            for command in commands {
                switch command {
                case .loadSpine(let url, let progress, let fragment, let sasayakiCues, let highlights):
                    context.coordinator.currentURL = url
                    context.coordinator.pendingProgress = progress
                    context.coordinator.pendingFragment = fragment
                    context.coordinator.pendingSasayakiCues = sasayakiCues
                    context.coordinator.pendingHighlights = highlights
                    if let appDirectory = try? BookStorage.getAppDirectory() {
                        webView.alpha = 0
                        webView.loadFileURL(url, allowingReadAccessTo: appDirectory)
                    }
                case .restoreProgress(let progress):
                    context.coordinator.pendingProgress = progress
                    context.coordinator.pendingFragment = nil
                    context.coordinator.shouldSyncProgressAfterRestore = false
                    webView.evaluateJavaScript("window.hoshiReader.restoreProgress(\(progress))") { _, _ in }
                case .jumpToFragment(let fragment):
                    context.coordinator.jumpToFragment(fragment)
                case .clearSelection:
                    context.coordinator.clearSelection()
                case .updateTextColor(let hex):
                    if let hex {
                        webView.evaluateJavaScript("document.documentElement.style.setProperty('--hoshi-text-color', '\(hex)')") { _, _ in }
                    } else {
                        webView.evaluateJavaScript("document.documentElement.style.removeProperty('--hoshi-text-color')") { _, _ in }
                    }
                case .updateSasayakiColors(let textHex, let backgroundHex, let underlineHex):
                    webView.evaluateJavaScript("""
                        document.documentElement.style.setProperty('--hoshi-sasayaki-text-color', '\(textHex)');
                        document.documentElement.style.setProperty('--hoshi-sasayaki-background-color', '\(backgroundHex)');
                        document.documentElement.style.setProperty('--hoshi-sasayaki-underline-color', '\(underlineHex)');
                    """) { _, _ in }
                case .updateSasayakiUnderlineThickness(let thickness):
                    webView.evaluateJavaScript("document.documentElement.style.setProperty('--hoshi-sasayaki-underline-thickness', '\(thickness)px')") { _, _ in }
                case .applySasayakiCues(let cues, let completion):
                    webView.evaluateJavaScript("window.hoshiReader.applySasayakiCues(\(cues))") { _, _ in completion?() }
                case .highlightSasayakiCue(let id, let reveal):
                    let revealFlag = reveal ? "true" : "false"
                    let cue = context.coordinator.javaScriptStringLiteral(id)
                    pageTurn?.requestCaptures()
                    webView.evaluateJavaScript("window.hoshiReader.highlightSasayakiCue(\(cue), \(revealFlag))") { result, _ in
                        if let progress = result as? Double {
                            onPageTurn()
                            onSaveBookmark(progress)
                            context.coordinator.updatePageCues(play: nil)
                        }
                    }
                case .clearSasayakiCue:
                    pageTurn?.requestCaptures()
                    webView.evaluateJavaScript("window.hoshiReader.clearSasayakiCue()") { _, _ in }
                case .scrollToSasayakiImage(let index, let completion):
                    webView.evaluateJavaScript("window.hoshiReader.scrollToSasayakiImage(\(index))") { result, _ in
                        let body = result as? [String: Any]
                        let progress = body?["progress"] as? Double
                        if let progress {
                            onPageTurn()
                            onSaveBookmark(progress)
                        }
                        completion?(body != nil)
                    }
                case .removeHighlight(let id):
                    let literal = context.coordinator.javaScriptStringLiteral(id)
                    webView.evaluateJavaScript("window.hoshiHighlights.removeHighlight(\(literal))") { _, _ in }
                case .showSearchHighlight(let offset, let length):
                    webView.evaluateJavaScript("window.hoshiHighlights.showSearchHighlight(\(offset), \(length))") { _, _ in }
                case .paginate(let direction):
                    context.coordinator.navigate(direction)
                }
            }
            return
        }
        
        if context.coordinator.currentURL == nil, let url = bridge.spineURL {
            context.coordinator.currentURL = url
            context.coordinator.pendingProgress = bridge.progress
            context.coordinator.pendingFragment = nil
            context.coordinator.pendingSasayakiCues = bridge.sasayakiCues
            context.coordinator.pendingHighlights = bridge.highlights
            guard let appDirectory = try? BookStorage.getAppDirectory() else { return }
            webView.alpha = 0
            webView.loadFileURL(url, allowingReadAccessTo: appDirectory)
        }
    }
    
    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "textSelected")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "restoreCompleted")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "selectionState")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "imageTapped")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "pageChanged")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "snapshotterReady")
        coordinator.stopMeasuringPages()
    }
    
    func snapshotter(_ index: Int) -> ReaderWebView {
        var copy = self
        copy.isSnapshotter = true
        copy.snapshotterIndex = index
        return copy
    }
    
    class Coordinator: NSObject, WKNavigationDelegate, UIGestureRecognizerDelegate, WKScriptMessageHandler {
        var parent: ReaderWebView
        weak var webView: WKWebView?
        var currentURL: URL?
        var pendingProgress: Double = 0
        var pendingFragment: String?
        var pendingSasayakiCues: String?
        var pendingHighlights: String?
        var shouldSyncProgressAfterRestore = false
        var pendingPagePlayback: Bool?
        private var pagesWebView: WKWebView?
        private(set) var pageStarts: [[Int]] = []
        
        private struct PageCache: Codable {
            let layout: WebViewState
            let pageStarts: [[Int]]
        }
        
        init(_ parent: ReaderWebView) {
            self.parent = parent
            if let cache = BookStorage.load([PageCache].self, from: parent.rootURL.appendingPathComponent(FileNames.pages))?.first(where: { $0.layout == parent.layout }) {
                pageStarts = cache.pageStarts
            }
        }
        
        func measurePages() {
            guard parent.userConfig.readerProgressCount == .pages || parent.userConfig.readerProgressCount == .characters && parent.foldWidth > 0 && parent.userConfig.readerAlwaysShowProgress else {
                stopMeasuringPages()
                return
            }
            let spineIndex = pageStarts.count
            guard pagesWebView == nil, spineIndex < parent.spineURLs.count,
                  let webView, let appDirectory = try? BookStorage.getAppDirectory() else { return }
            let config = WKWebViewConfiguration()
            config.defaultWebpagePreferences.preferredContentMode = .mobile
            config.userContentController.add(self, name: "spineMeasured")
            let pagesWebView = WKWebView(frame: CGRect(origin: .zero, size: parent.viewSize), configuration: config)
            pagesWebView.alpha = 0
            pagesWebView.accessibilityElementsHidden = true
            pagesWebView.scrollView.contentInsetAdjustmentBehavior = .never
            pagesWebView.navigationDelegate = self
            webView.insertSubview(pagesWebView, at: 0)
            self.pagesWebView = pagesWebView
            pagesWebView.loadFileURL(parent.spineURLs[spineIndex], allowingReadAccessTo: appDirectory)
        }
        
        func stopMeasuringPages() {
            pagesWebView?.configuration.userContentController.removeScriptMessageHandler(forName: "spineMeasured")
            pagesWebView?.removeFromSuperview()
            pagesWebView = nil
        }
        
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "snapshotterReady" {
                if let lastPage = message.body as? Int, message.frameInfo.request.url?.path == currentURL?.path {
                    parent.pageTurn?.markSnapshotterReady(self, lastPage: lastPage)
                }
                return
            }
            if message.name == "spineMeasured" {
                guard message.webView === pagesWebView, let starts = message.body as? [Int],
                      let appDirectory = try? BookStorage.getAppDirectory() else { return }
                pageStarts.append(starts)
                let spineIndex = pageStarts.count
                if spineIndex == parent.spineURLs.count {
                    let caches = BookStorage.load([PageCache].self, from: parent.rootURL.appendingPathComponent(FileNames.pages)) ?? []
                    let cache = [PageCache(layout: parent.layout, pageStarts: pageStarts)] + caches.filter { $0.layout != parent.layout && $0.layout.content == parent.layout.content }
                    try? BookStorage.save(Array(cache.prefix(6)), inside: parent.rootURL, as: FileNames.pages)
                    parent.onPagesChanged(pageStarts)
                    stopMeasuringPages()
                } else {
                    pagesWebView?.loadFileURL(parent.spineURLs[spineIndex], allowingReadAccessTo: appDirectory)
                }
                return
            }
            if message.name == "pageChanged" {
                if let page = message.body as? Int, let url = message.webView?.url {
                    parent.onPageChanged(url, page)
                    if let pageTurn = parent.pageTurn {
                        afterPaint { pageTurn.updateLivePage(page) }
                    }
                }
                return
            }
            if message.name == "selectionState" {
                if let hasSelection = message.body as? Bool, let hv = message.webView as? HoshiWKWebView {
                    hv.hasSelection = hasSelection
                }
                return
            }
            if message.name == "imageTapped" {
                if let src = message.body as? String, let url = URL(string: src) {
                    parent.onImageTapped(url)
                }
                return
            }
            if message.name == "restoreCompleted" {
                if shouldSyncProgressAfterRestore {
                    shouldSyncProgressAfterRestore = false
                    syncLinkJumpProgress()
                } else if pendingProgress >= 0.99 {
                    saveBookmark()
                }
                UIView.animate(withDuration: parent.pageTurn?.isActive == true ? 0 : 0.25) {
                    message.webView?.alpha = 1
                }
                message.webView?.evaluateJavaScript(textAnimationScript) { _, _ in }
                updatePageCues(play: pendingPagePlayback)
                pendingPagePlayback = nil
                parent.onRestoreCompleted()
            }
            if message.name == "textSelected" {
                guard let body = message.body as? [String: Any],
                      let text = body["text"] as? String,
                      let sentence = body["sentence"] as? String,
                      let rectData = body["rect"] as? [String: Any],
                      let x = rectData["x"] as? CGFloat,
                      let y = rectData["y"] as? CGFloat,
                      let w = rectData["width"] as? CGFloat,
                      let h = rectData["height"] as? CGFloat else {
                    return
                }
                let scrollBounds = message.webView?.scrollView.bounds ?? .zero
                let rect = CGRect(x: x, y: y, width: w, height: h)
                    .offsetBy(dx: 0, dy: -scrollBounds.origin.y)
                let normalizedOffset = body["normalizedOffset"] as? Int
                let clozeOffset = body["clozeOffset"] as? Int
                let selectionData = SelectionData(text: text, sentence: sentence, rect: rect, normalizedOffset: normalizedOffset, clozeOffset: clozeOffset)
                
                if let highlightCount = parent.onTextSelected(selectionData) {
                    highlightSelection(count: highlightCount)
                }
            }
        }
        
        @MainActor
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            
            if handleInternalLink(url: url) {
                decisionHandler(.cancel)
                return
            }
            
            decisionHandler(.allow)
        }
        
        private var selectionJs: String {
            guard let url = Bundle.main.url(forResource: "selection", withExtension: "js"),
                  let js = try? String(contentsOf: url, encoding: String.Encoding.utf8) else {
                return ""
            }
            return js
        }
        
        private var readerJs: String {
            guard let url = Bundle.main.url(forResource: "reader", withExtension: "js"),
                  let js = try? String(contentsOf: url, encoding: String.Encoding.utf8) else {
                return ""
            }
            return js
        }
        
        private var highlightsJs: String {
            guard let url = Bundle.main.url(forResource: "highlights", withExtension: "js"),
                  let js = try? String(contentsOf: url, encoding: String.Encoding.utf8) else {
                return ""
            }
            return js
        }
        
        private var paragraphJs: String {
            guard let url = Bundle.main.url(forResource: "paragraph", withExtension: "js"),
                  let js = try? String(contentsOf: url, encoding: String.Encoding.utf8) else {
                return ""
            }
            return js
        }
        
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let pageHeight = Int(parent.viewSize.height)
            let pageWidth = Int(parent.viewSize.width)
            
            let verticalPadding = Double(parent.userConfig.verticalPadding)
            let horizontalPadding = Double(parent.userConfig.horizontalPadding)
            let topInset = Double(parent.topInset)
            let bottomInset = Double(parent.bottomInset)
            let foldWidth = Double(parent.foldWidth)
            let spread = foldWidth > 0
            
            let writingMode = parent.userConfig.verticalWriting ? "vertical-rl" : "horizontal-tb"
            
            let pages = spread ? 2 : 1
            let gap = spread ? "max(\(foldWidth)px, \(horizontalPadding)vw)" : "\(horizontalPadding)vw"
            let columnWidth = "calc(var(--page-width, 100vw) / \(pages) - \(gap) - 1px)"
            
            let sidePadding = "calc(\(gap) / 2)"
            let halfPadding = "calc(var(--page-width, 100vw) / 2 + \(sidePadding))"
            let leftPadding = spread && parent.userConfig.verticalWriting ? halfPadding : sidePadding
            let topPadding = "calc(\(verticalPadding / 2)vh + \(topInset)px)"
            let bottomPadding = "calc(\(verticalPadding / 2)vh + \(bottomInset)px)"
            
            let imgHeight = "calc(\(100 - verticalPadding)vh - \(topInset + bottomInset)px)"
            let contentSize = parent.userConfig.verticalWriting
            ? "--hoshi-content-width: calc(var(--page-width, 100vw) - \(gap));"
            : "--hoshi-content-height: \(imgHeight);"
            
            let textColorCss = """
            @media (prefers-color-scheme: light) { :root { --hoshi-text-color: #000; } }
            @media (prefers-color-scheme: dark) { :root { --hoshi-text-color: #fff; } }
            html, body { color: var(--hoshi-text-color) !important; background-color: transparent !important; }
            """
            
            let textColorOverrideJs: String = {
                guard let hex = parent.textColor else { return "" }
                return "document.documentElement.style.setProperty('--hoshi-text-color', '\(hex)');"
            }()
            
            var fontFaceCss = ""
            if let fontURL = try? FontManager.shared.fontUrl(name: parent.userConfig.selectedFont, verticalWriting: parent.userConfig.verticalWriting) {
                fontFaceCss = """
                @font-face {
                    font-family: \(parent.userConfig.selectedFont);
                    src: url('\(fontURL.absoluteString)');
                }
                """
            }
            
            var pageBreakCss = ""
            if parent.userConfig.avoidPageBreak {
                pageBreakCss = """
                p {
                    break-inside: avoid !important;
                    -webkit-column-break-inside: avoid !important;
                }
                """
            }
            
            var paragraphModeCss = ""
            if parent.userConfig.paragraphMode {
                paragraphModeCss = """
                body {
                    column-fill: auto !important;
                    font-kerning: none !important;
                }
                p.hoshi-paragraph {
                    margin-block-start: 0 !important;
                    break-before: column !important;
                    -webkit-column-break-before: always !important;
                    \(parent.userConfig.centerText ? "inline-size: fit-content !important; margin-inline: auto !important;" : "")
                }
                p.hoshi-sentence {
                    text-indent: 0 !important;
                }
                ::highlight(hoshi-animation) {
                    color: transparent !important;
                }
                """
            }
            
            var textSpacingCss = ""
            var paragraphSpacingCss = ""
            if parent.userConfig.layoutAdvanced {
                textSpacingCss = """
                line-height: \(parent.userConfig.lineHeight) !important;
                letter-spacing: \((parent.userConfig.characterSpacing / 100.0))em !important;
                """
                if parent.userConfig.verticalWriting {
                    paragraphSpacingCss = """
                    p {
                        margin-right: \(parent.userConfig.paragraphSpacing)em !important;
                        margin-left: \(parent.userConfig.paragraphSpacing)em !important;
                    }
                    """
                } else {
                    paragraphSpacingCss = """
                    p {
                        margin-top: \(parent.userConfig.paragraphSpacing)em !important;
                        margin-bottom: \(parent.userConfig.paragraphSpacing)em !important;
                    }
                    """
                }
            }
            
            var gridCss = ""
            if !parent.userConfig.justifyText {
                gridCss = """
                text-align: start !important;
                hanging-punctuation: allow-end !important;
                line-break: strict !important;
                """
            }
            
            let hiddenFuriganaCss = parent.userConfig.verticalWriting
            ? """
            ruby.furigana-hidden > rt {
                color: transparent !important;
                background-image: linear-gradient(rgba(150, 150, 150, 0.75), rgba(150, 150, 150, 0.75)) !important;
                background-size: 0.14em 100% !important;
                background-position: left center !important;
                background-repeat: no-repeat !important;
            }
            """
            : """
            ruby.furigana-hidden > rt {
                color: transparent !important;
                background-image: linear-gradient(rgba(150, 150, 150, 0.75), rgba(150, 150, 150, 0.75)) !important;
                background-size: 100% 0.14em !important;
                background-position: center bottom !important;
                background-repeat: no-repeat !important;
            }
            """
            
            var dimmedFuriganaCss = ""
            if parent.userConfig.furiganaMode == .dimmed {
                dimmedFuriganaCss = """
                ruby > rt, ruby > rp {
                    opacity: 0.4 !important;
                }
                """
            }
            
            var imageSideCss = ""
            if spread {
                let firstLeft = parent.userConfig.verticalWriting ? halfPadding : sidePadding
                let firstRight = parent.userConfig.verticalWriting ? sidePadding : halfPadding
                imageSideCss = """
                html.hoshi-image-page body {
                    padding-left: \(firstLeft) !important;
                    padding-right: \(firstRight) !important;
                }
                html.hoshi-image-second body {
                    padding-left: \(firstRight) !important;
                    padding-right: \(firstLeft) !important;
                }
                """
            }
            
            let css = """
            \(fontFaceCss)
            :root {
                --hoshi-sasayaki-text-color: \(UIColor(parent.sasayakiTextColor).hexString);
                --hoshi-sasayaki-background-color: \(UIColor(parent.sasayakiBackgroundColor).hexString);
                --hoshi-sasayaki-underline-color: \(UIColor(parent.sasayakiUnderlineColor).hexString);
                --hoshi-sasayaki-underline-thickness: \(parent.userConfig.sasayakiUnderlineThickness)px;
                \(contentSize)
            }
            html, body {
                overflow: hidden !important;
                height: var(--page-height, 100vh) !important;
                width: var(--page-width, 100vw) !important;
                max-height: none !important;
                max-width: none !important;
                margin: 0 !important;
                padding: 0 !important;
                writing-mode: \(writingMode) !important;
            }
            body {
                font-family: \(parent.userConfig.selectedFont), serif !important;
                font-size: \(parent.userConfig.fontSize)px !important;
                -webkit-text-size-adjust: none !important;
                \(textSpacingCss)
                box-sizing: border-box !important;
                -webkit-column-axis: horizontal !important;
                column-width: \(columnWidth) !important;
                column-gap: \(gap);
                padding: \(topPadding) \(sidePadding) \(bottomPadding) \(leftPadding) !important;
                \(gridCss)
            }
            body * {
                column-count: auto !important;
                -webkit-column-count: auto !important;
            }
            img.block-img {
                max-width: \(columnWidth) !important;
                max-height: \(imgHeight) !important;
                width: auto !important;
                height: auto !important;
                display: block !important;
                margin: auto !important;
                break-inside: avoid !important;
                -webkit-column-break-inside: avoid !important;
                object-fit: contain !important;
            }
            svg {
                max-width: \(columnWidth) !important;
                max-height: \(imgHeight) !important;
                width: 100% !important;
                height: 100% !important;
                display: block !important;
                margin: auto !important;
                break-inside: avoid !important;
                -webkit-column-break-inside: avoid !important;
            }
            html.hoshi-image-page body {
                display: flex !important;
                align-items: center !important;
                justify-content: center !important;
            }
            \(imageSideCss)
            html.hoshi-image-wide body {
                padding-left: \(sidePadding) !important;
                padding-right: \(sidePadding) !important;
            }
            html.hoshi-image-wide img.block-img,
            html.hoshi-image-wide svg {
                max-width: calc(var(--page-width, 100vw) - \(gap)) !important;
            }
            html.hoshi-image-pair body {
                display: grid !important;
                grid-template-columns: 1fr 1fr;
                column-gap: \(gap);
                align-items: center;
                justify-items: center;
                writing-mode: horizontal-tb !important;
                direction: \(parent.userConfig.verticalWriting ? "rtl" : "ltr");
                padding-left: \(sidePadding) !important;
                padding-right: \(sidePadding) !important;
            }
            .hoshi-image-column {
                display: flex !important;
                align-items: center !important;
                justify-content: center !important;
                width: \(columnWidth) !important;
                height: \(imgHeight) !important;
                margin: 0 !important;
                padding: 0 !important;
                text-indent: 0 !important;
                break-inside: avoid !important;
            }
            .blur-wrapper {
                display: table;
                margin: auto;
                line-height: 0;
                overflow: hidden;
            }
            img.block-img.blurred,
            svg.blurred {
                filter: blur(24px) !important;
                clip-path: inset(0);
            }
            ::highlight(hoshi-selection) {
                background-color: rgba(160, 160, 160, 0.4) !important;
                color: inherit;
            }
            ::highlight(hoshi-search) {
                background-color: rgba(100, 160, 255, 0.4) !important;
                color: inherit;
            }
            a {
                color: rgba(66, 108, 245, 1) !important;
            }
            ruby > rt, ruby > rp {
                -webkit-user-select: none;
            }
            ruby.furigana-hidden > rp,
            ruby.furigana-hidden > rt > * {
                visibility: hidden !important;
            }
            \(dimmedFuriganaCss)
            \(hiddenFuriganaCss)
            .hoshi-sasayaki-cue.hoshi-sasayaki-active {
                color: var(--hoshi-sasayaki-text-color) !important;
                background-color: var(--hoshi-sasayaki-background-color) !important;
                text-decoration: underline var(--hoshi-sasayaki-underline-color) var(--hoshi-sasayaki-underline-thickness) !important;
                text-underline-position: under right !important;
            }
            .hoshi-fragment {
                display: block !important;
            }
            .hoshi-fragment + .hoshi-fragment {
                text-indent: 0 !important;
            }
            \(HighlightColor.css)
            \(pageBreakCss)
            \(paragraphSpacingCss)
            \(paragraphModeCss)
            \(textColorCss)
            """
            
            let spacerJs: String = {
                guard spread || horizontalPadding > 0 else { return "" }
                return """
                for (var i = 0; i < \(pages); i++) {
                    var spacer = document.createElement('div');
                    spacer.style.\(parent.userConfig.verticalWriting ? "width" : "height") = '100%';
                    spacer.style.display = 'block';
                    spacer.style.breakInside = 'avoid';
                    document.body.appendChild(spacer);
                }
                """
            }()
            
            let furiganaJs: String = {
                switch parent.userConfig.furiganaMode {
                case .off, .dimmed:
                    return ""
                case .toggle:
                    return """
                    document.querySelectorAll('ruby').forEach(ruby => {
                        if (ruby.querySelector('rt')) {
                            ruby.classList.add('furigana-hidden');
                        }
                    });
                    """
                case .hidden:
                    return "document.querySelectorAll('rt').forEach(rt => rt.remove());"
                }
            }()
            
            let setupScript: String
            if webView === pagesWebView {
                setupScript = "window.webkit.messageHandlers.spineMeasured.postMessage(window.hoshiReader.calculatePageStarts());"
            } else {
                let sasayakiSetupScript: String = {
                    if let cues = pendingSasayakiCues {
                        return """
                        window.hoshiReader.applySasayakiCues(\(cues));
                        """
                    }
                    return ""
                }()
                pendingSasayakiCues = nil
                
                let highlightsSetupScript: String = {
                    if let highlights = pendingHighlights {
                        return "window.hoshiHighlights.applyHighlights(\(highlights));"
                    }
                    return ""
                }()
                pendingHighlights = nil
                
                let initialRestoreScript: String = {
                    if let fragment = pendingFragment {
                        shouldSyncProgressAfterRestore = true
                        return "window.hoshiReader.jumpToFragment(\(javaScriptStringLiteral(fragment)));"
                    }
                    shouldSyncProgressAfterRestore = false
                    return "window.hoshiReader.restoreProgress(\(self.pendingProgress));"
                }()
                pendingFragment = nil
                
                setupScript = [sasayakiSetupScript, highlightsSetupScript, parent.isSnapshotter ? PageSnapshotter.readyScript : initialRestoreScript].joined(separator: "\n")
            }
            
            var pairScript = ""
            if spread, let pairedImage = currentURL.flatMap({ parent.pairedImages[$0] }) {
                pairScript = """
                var pair = document.createElement('img');
                pair.src = '\(pairedImage.absoluteString)';
                pair.className = 'block-img';
                document.body.append(pair);
                setupImage(pair, pair.src, true);
                document.documentElement.classList.add('hoshi-image-pair');
                """
            }
            let secondSide = currentURL.map(parent.secondSidePages.contains) ?? false
            
            let columnScript = """
            var reader = window.hoshiReader;
            var vertical = reader.isVertical();
            var pageOf = rect => Math.floor(reader.pageOffset(rect, vertical) / (reader.pageWidth / reader.pages));
            var textPage = (block, forward) => {
                var walker = reader.createWalker();
                walker.currentNode = block;
                var range = document.createRange();
                var node;
                while (node = forward ? walker.nextNode() : walker.previousNode()) {
                    range.selectNodeContents(node);
                    var rects = [...range.getClientRects()].filter(rect => rect.width && rect.height);
                    if (rects.length) {
                        return pageOf(forward ? rects[0] : rects[rects.length - 1]);
                    }
                }
            };
            document.querySelectorAll('img.block-img').forEach(image => {
                var block = (image.closest('.blur-wrapper') || image).parentElement;
                if (block === document.body || block.children.length !== 1 || block.innerText.trim()) {
                    return;
                }
                var page = pageOf(image.getBoundingClientRect());
                if (textPage(block, false) !== page && textPage(block, true) !== page) {
                    block.classList.add('hoshi-image-column');
                }
            });
            """
            
            let script = """
            (function() {
                var viewport = document.querySelector('meta[name="viewport"]');
                if (viewport) { viewport.remove(); }
                
                var newViewport = document.createElement('meta');
                newViewport.name = 'viewport';
                newViewport.content = 'width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no';
                document.head.appendChild(newViewport);
                
                document.documentElement.style.setProperty('--page-height', '\(pageHeight)px');
                document.documentElement.style.setProperty('--page-width', '\(pageWidth)px');
                
                var style = document.createElement('style');
                style.innerHTML = `\(css)`;
                document.head.appendChild(style);
                \(textColorOverrideJs)
                
                window.scanNonJapaneseText = \(parent.userConfig.scanNonJapaneseText);
                \(spacerJs)
                \(selectionJs)
                \(readerJs)
                \(highlightsJs)
                \(paragraphJs)
                window.hoshiReader.pageWidth = \(pageWidth);
                window.hoshiReader.pages = \(pages);
                window.hoshiReader.registerCopyText();
                
                \(furiganaJs)
                
                // wrap text not in spans inside ruby elements in spans to fix highlighting
                document.querySelectorAll('ruby').forEach(ruby => {
                    [...ruby.childNodes].forEach(node => {
                        if (node.nodeType !== Node.TEXT_NODE) {
                            return;
                        }
                        if (node.textContent.trim()) {
                            const span = document.createElement('span');
                            span.textContent = node.textContent;
                            node.replaceWith(span);
                        } else {
                            // remove whitespaces in ruby nodes that prevent lookups
                            node.remove();
                        }
                    });
                });
                
                function setupImage(element, src, wrap, blurElement = element) {
                    var target = element;
                    if (\(parent.userConfig.blurImages)) {
                        blurElement.classList.add('blurred');
                        if (wrap) {
                            target = document.createElement('div');
                            target.className = 'blur-wrapper';
                            blurElement.before(target);
                            target.append(blurElement);
                        }
                    }
                    target.onclick = event => {
                        event.preventDefault();
                        event.stopPropagation();
                        if (blurElement.classList.contains('blurred')) {
                            blurElement.classList.remove('blurred');
                            return;
                        }
                        webkit.messageHandlers.imageTapped.postMessage(new URL(src, document.baseURI).href);
                    };
                }
                
                // prevent cover images wrapped in svg containers from getting stretched
                document.querySelectorAll('svg[preserveAspectRatio="none"]').forEach(svg => svg.removeAttribute('preserveAspectRatio'));
                document.querySelectorAll('svg').forEach(svg => {
                    var svgImage = svg.querySelector('image');
                    if (!svgImage) { 
                        return; 
                    }
                    setupImage(svgImage, svgImage.href.baseVal, false, svg);
                });
                
                // apply style to big images only, some epubs have inline pictures as "text"
                var images = document.querySelectorAll('img');
                var imagePromises = Array.from(images).map(img => {
                    return new Promise(resolve => {
                        function processImg() {
                            var isGaiji = img.classList.contains('gaiji') || img.classList.contains('gaiji-line');
                            if (!isGaiji && (img.naturalWidth > 256 || img.naturalHeight > 256)) {
                                img.classList.add('block-img');
                                setupImage(img, img.src, true);
                            }
                            resolve();
                        }
                        if (img.complete) {
                            if (img.naturalWidth > 0) {
                                processImg();
                            } else {
                                resolve();
                            }
                        } else {
                            img.onload = processImg;
                            img.onerror = () => resolve();
                        }
                    });
                });
                
                Promise.all(imagePromises).then(() => {
                    var pageImages = document.querySelectorAll('img.block-img, svg image');
                    if (pageImages.length === 1 && !document.body.innerText.trim()) {
                        var image = pageImages[0];
                        var size = image.getBBox?.() ?? { width: image.naturalWidth, height: image.naturalHeight };
                        document.body.replaceChildren(image.ownerSVGElement || image.closest('.blur-wrapper') || image);
                        document.documentElement.classList.add('hoshi-image-page');
                        document.documentElement.classList.toggle('hoshi-image-wide', size.width > size.height);
                        document.documentElement.classList.toggle('hoshi-image-second', \(secondSide));
                        \(pairScript)
                    }
                    return window.hoshiReader.awaitFonts();
                }).then(() => {
                    \(parent.userConfig.paragraphMode ? "window.hoshiParagraph.layoutParagraphs(\(parent.userConfig.maxSentencesPerPage), \(parent.userConfig.splitDialogue));" : columnScript)
                    window.hoshiReader.fragmentBlocks();
                    window.hoshiReader.buildNodeOffsets();
                    \(setupScript)
                });
            })();
            """
            
            webView.evaluateJavaScript(script, completionHandler: nil)
        }
        
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            if webView === pagesWebView {
                stopMeasuringPages()
                return
            }
            if parent.isSnapshotter {
                parent.pageTurn?.invalidateSnapshotter(self)
                return
            }
            guard let currentURL, let appDirectory = try? BookStorage.getAppDirectory() else { return }
            
            pendingFragment = nil
            pendingSasayakiCues = parent.bridge.sasayakiCues
            pendingHighlights = parent.bridge.highlights
            shouldSyncProgressAfterRestore = false
            (webView as? HoshiWKWebView)?.hasSelection = false
            webView.alpha = 0
            parent.onProcessTerminated()
            webView.loadFileURL(currentURL, allowingReadAccessTo: appDirectory)
        }
        
        func navigate(_ direction: NavigationDirection, completion: (() -> Void)? = nil) {
            guard let webView = webView else { return }
            
            clearSelection()
            clearSearchHighlight()
            parent.onPageTurn()
            if pageAdvance {
                parent.onPageCuesChanged([], false)
            }
            
            let script = paginationScript(direction: direction)
            
            webView.evaluateJavaScript(script) { [weak self] result, _ in
                guard let self = self else { return }
                
                if let res = result as? String, res == "scrolled" {
                    self.saveBookmark()
                    self.updatePageCues(play: direction == .forward)
                    if let completion {
                        self.afterPaint(completion)
                    }
                } else {
                    let spineChanged = direction == .forward ? self.parent.onNextSpine() : self.parent.onPreviousSpine()
                    if spineChanged {
                        webView.alpha = 0
                        self.pendingPagePlayback = direction == .forward
                        if let completion {
                            completion()
                        } else {
                            self.parent.pageTurn?.cover(forward: direction == .forward)
                        }
                    }
                }
            }
        }
        
        private func afterPaint(_ completion: @escaping () -> Void) {
            webView?.callAsyncJavaScript("await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))", in: nil, in: .page) { _ in
                completion()
            }
        }
        
        private func paginationScript(direction: NavigationDirection) -> String {
            let jsDirection = direction == .forward ? "forward" : "backward"
            return """
            (function() {
                window.hoshiParagraph.finishTextAnimation();
                var result = window.hoshiReader.paginate('\(jsDirection)');
                if (result === 'scrolled') {
                    \(direction == .forward ? textAnimationScript : "")
                }
                return result;
            })()
            """
        }
        
        private var pageAdvance: Bool {
            parent.userConfig.paragraphMode && parent.userConfig.sasayakiPageAdvance && parent.userConfig.enableSasayaki
        }
        
        private var textAnimationScript: String {
            guard parent.userConfig.paragraphMode && parent.userConfig.textAnimation else { return "" }
            return "window.hoshiParagraph.animateText(\(parent.userConfig.textSpeed));"
        }
        
        @objc func handleSwipeLeft(_ gesture: UISwipeGestureRecognizer) {
            swipe(parent.userConfig.verticalWriting ? .backward : .forward)
        }
        
        @objc func handleSwipeRight(_ gesture: UISwipeGestureRecognizer) {
            swipe(parent.userConfig.verticalWriting ? .forward : .backward)
        }
        
        private func swipe(_ direction: NavigationDirection) {
            if parent.pageTurn?.allowsInstantTurn(forward: direction == .forward) != false {
                navigate(direction)
            }
        }
        
        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let webView = webView else {
                return
            }
            
            if (webView as? HoshiWKWebView)?.hasSelection == true || parent.pageTurn?.isActive == true {
                return
            }
            
            let point = gesture.location(in: webView)
            let maxLength = parent.maxSelectionLength
            
            let script = """
            (function() {
                if (window.hoshiParagraph.finishTextAnimation()) {
                    return 'animation';
                }
                return window.hoshiSelection.selectText(\(point.x), \(point.y), \(maxLength));
            })()
            """
            
            webView.evaluateJavaScript(script) { result, _ in
                if result is NSNull || result == nil {
                    self.parent.onTapOutside()
                }
            }
        }
        
        func saveBookmark() {
            fetchCurrentProgress { [weak self] progress in
                guard let self else { return }
                self.pendingProgress = progress
                self.parent.onSaveBookmark(progress)
            }
        }
        
        func jumpToFragment(_ fragment: String) {
            guard let webView = webView else {
                return
            }
            shouldSyncProgressAfterRestore = true
            let script = "window.hoshiReader.jumpToFragment(\(javaScriptStringLiteral(fragment)))"
            webView.evaluateJavaScript(script) { _, _ in }
        }
        
        func updatePageCues(play: Bool?) {
            guard pageAdvance, let webView else { return }
            webView.evaluateJavaScript("window.hoshiParagraph.pageSasayakiCues()") { [weak self] result, _ in
                self?.parent.onPageCuesChanged(result as? [String] ?? [], play)
            }
        }
        
        private func syncLinkJumpProgress() {
            fetchCurrentProgress { [weak self] progress in
                guard let self else { return }
                self.parent.onInternalJump(progress)
            }
        }
        
        private func fetchCurrentProgress(_ completion: @escaping (Double) -> Void) {
            guard let webView = webView else {
                return
            }
            
            webView.evaluateJavaScript("window.hoshiReader.calculateProgress()") { result, _ in
                guard let progress = result as? Double else {
                    return
                }
                completion(progress)
            }
        }
        
        func javaScriptStringLiteral(_ value: String) -> String {
            let escaped = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
            return "'\(escaped)'"
        }
        
        @discardableResult
        private func handleInternalLink(url: URL) -> Bool {
            if url.isFileURL {
                return parent.onInternalLink(url)
            }
            
            guard let scheme = url.scheme?.lowercased() else {
                return false
            }
            if scheme == "http" || scheme == "https" {
                UIApplication.shared.open(url)
                return true
            }
            return false
        }
        
        func highlightSelection(count: Int) {
            guard let webView = webView else {
                return
            }
            
            webView.evaluateJavaScript("window.hoshiSelection.highlightSelection(\(count))") { _, _ in }
        }
        
        func clearSelection() {
            guard let webView = webView else {
                return
            }
            webView.evaluateJavaScript("window.hoshiSelection.clearSelection()") { _, _ in }
        }
        
        func clearSearchHighlight() {
            guard let webView = webView else {
                return
            }
            webView.evaluateJavaScript("window.hoshiHighlights.clearSearchHighlight()") { _, _ in }
        }
        
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            if otherGestureRecognizer is UILongPressGestureRecognizer {
                return false
            }
            return true
        }
    }
}
