//
//  PopupWebView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import UIKit
import WebKit

class AudioHandler: NSObject, WKURLSchemeHandler {
    private var tasks = Set<ObjectIdentifier>()
    
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let requestUrl = task.request.url,
              let components = URLComponents(url: requestUrl, resolvingAgainstBaseURL: false),
              let targetUrlString = components.queryItems?.first(where: { $0.name == "url" })?.value,
              let targetUrl = URL(string: targetUrlString) else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        
        let taskId = ObjectIdentifier(task)
        tasks.insert(taskId)
        
        Task {
            do {
                let request = URLRequest(url: targetUrl, timeoutInterval: 4)
                let (data, _) = try await URLSession.shared.data(for: request)
                
                await MainActor.run {
                    guard self.tasks.contains(taskId) else { return }
                    
                    let response = HTTPURLResponse(
                        url: requestUrl,
                        statusCode: 200,
                        httpVersion: "HTTP/1.1",
                        headerFields: [
                            "Access-Control-Allow-Origin": "*",
                            "Content-Type": "application/json"
                        ]
                    )!
                    task.didReceive(response)
                    task.didReceive(data)
                    task.didFinish()
                }
            } catch {
                await MainActor.run {
                    guard self.tasks.contains(taskId) else { return }
                    task.didFailWithError(error)
                }
            }
        }
    }
    
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        tasks.remove(ObjectIdentifier(task))
    }
}

class ImageHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let requestUrl = task.request.url,
              let components = URLComponents(url: requestUrl, resolvingAgainstBaseURL: false),
              let dictionary = components.queryItems?.first(where: { $0.name == "dictionary" })?.value,
              let mediaPath = components.queryItems?.first(where: { $0.name == "path" })?.value else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        
        LookupEngine.shared.withMediaFile(dictName: dictionary, mediaPath: mediaPath) { data in
            let mime = mimeType(for: mediaPath)
            Task { @MainActor in
                guard !data.isEmpty else {
                    task.didFailWithError(URLError(.fileDoesNotExist))
                    return
                }
                
                let response = URLResponse(
                    url: requestUrl,
                    mimeType: mime,
                    expectedContentLength: data.count,
                    textEncodingName: nil
                )
                task.didReceive(response)
                task.didReceive(data)
                task.didFinish()
            }
        }
    }
    
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
    
    private func mimeType(for path: String) -> String {
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "avif": return "image/avif"
        case "heic": return "image/heic"
        case "svg": return "image/svg+xml"
        default: return "application/octet-stream"
        }
    }
}

class DocumentResourceHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else { return }
        
        let fileName = url.deletingPathExtension().lastPathComponent
        do {
            guard let fontFile = try FontManager.shared.fontUrl(name: fileName, verticalWriting: false) else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            
            let data = try Data(contentsOf: fontFile, options: .mappedIfSafe)
            let response = URLResponse(
                url: url,
                mimeType: mimeType(for: fontFile),
                expectedContentLength: data.count,
                textEncodingName: nil
            )
            
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
        } catch {
            urlSchemeTask.didFailWithError(error)
        }
    }
    
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
    
    private func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "otf": return "font/otf"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        default: return "font/ttf"
        }
    }
}

class PopupWKWebView: WKWebView {
    var html = ""
    var isLoaded = false
}

@MainActor
class PopupWebViewPool: NSObject, WKNavigationDelegate {
    static let shared = PopupWebViewPool()
    private var spares: [PopupWKWebView] = []
    private var isActive = false
    
    private var html: String {
        PopupWebView.constructHtml(content: #"<div id="entries-container"></div>"#, scale: CGFloat(UserConfig.shared.popupScale), scanNonJapaneseText: UserConfig.shared.scanNonJapaneseText, scanLength: UserConfig.shared.scanLength)
    }
    
    func activate() {
        isActive = true
        let html = html
        while spares.count < 2 {
            spares.append(load(html))
        }
    }
    
    func deactivate() {
        isActive = false
        spares.removeAll()
    }
    
    func take() -> PopupWKWebView {
        let html = html
        spares.removeAll { $0.html != html }
        let webView = spares.isEmpty ? load(html) : spares.removeFirst()
        if spares.isEmpty && isActive {
            spares.append(load(html))
        }
        return webView
    }
    
    func recycle(_ webView: PopupWKWebView) {
        guard isActive, spares.count < 2, webView.isLoaded, webView.html == html else {
            return
        }
        webView.navigationDelegate = self
        webView.evaluateJavaScript("window.resetPopup()")
        spares.append(webView)
    }
    
    private func load(_ html: String) -> PopupWKWebView {
        let webView = PopupWebView.makeWebView()
        webView.html = html
        webView.navigationDelegate = self
        webView.loadHTMLString(html, baseURL: Bundle.main.resourceURL)
        return webView
    }
    
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        (webView as! PopupWKWebView).isLoaded = true
    }
    
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        spares.removeAll { $0 === webView }
    }
}

struct PopupWebView: UIViewRepresentable {
    let script: String
    let position: CGPoint
    var scale: CGFloat = 1.0
    var clearSelection: Bool
    var dictionaryStyles: [String: String] = [:]
    var lookupEntries: [[String: Any]] = []
    var backTrigger: Bool = false
    var forwardTrigger: Bool = false
    var onMine: (([String: String], UUID) async -> Bool)? = nil
    var onTextSelected: ((SelectionData) -> Int?)? = nil
    var onTapOutside: (() -> Void)? = nil
    var onSwipeDismiss: (() -> Void)? = nil
    var onRedirect: ((String) -> Void)? = nil
    var onKanjiRedirect: (() -> Void)? = nil
    var scrollViewBounces: Bool = false
    var onScrollViewOffsetChanged: ((CGFloat) -> Void)? = nil
    var onScrollViewWillBeginDragging: (() -> Void)? = nil
    var onScrollViewDidEndDragging: (() -> Void)? = nil
    var onScrollViewDidEndDecelerating: (() -> Void)? = nil
    
    private static let swipeDismissJs = """
    (function() {
        var startX, startY;
        document.addEventListener('touchstart', function(e) {
            startX = e.touches[0].clientX;
            startY = e.touches[0].clientY;
        });
        document.addEventListener('touchend', function(e) {
            if (!window.swipeThreshold) {
                return;
            }
            var dx = e.changedTouches[0].clientX - startX;
            var dy = e.changedTouches[0].clientY - startY;
            var hasSelection = window.getSelection().toString();
            
            if (Math.abs(dx) > window.swipeThreshold && Math.abs(dy) < 30 && !hasSelection) {
                webkit.messageHandlers.swipeDismiss.postMessage(null);
            }
        });
    })();
    """
    
    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }
    
    static func makeWebView() -> PopupWKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AudioHandler(), forURLScheme: "audio")
        config.setURLSchemeHandler(ImageHandler(), forURLScheme: "image")
        config.setURLSchemeHandler(DocumentResourceHandler(), forURLScheme: "local-resources")
        config.mediaTypesRequiringUserActionForPlayback = []
        
        let webView = PopupWKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = true
        webView.scrollView.keyboardDismissMode = .onDrag
        webView.scrollView.showsHorizontalScrollIndicator = false
        return webView
    }
    
    func makeUIView(context: Context) -> WKWebView {
        let webView = PopupWebViewPool.shared.take()
        let config = webView.configuration
        config.userContentController.add(context.coordinator, name: "openLink")
        config.userContentController.add(context.coordinator, name: "textSelected")
        config.userContentController.add(context.coordinator, name: "tapOutside")
        config.userContentController.add(context.coordinator, name: "swipeDismiss")
        config.userContentController.add(context.coordinator, name: "playWordAudio")
        config.userContentController.add(context.coordinator, name: "buttonRects")
        config.userContentController.add(context.coordinator, name: "showNotes")
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "mineEntry")
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "duplicateCheck")
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "getEntries")
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "lookupRedirect")
        config.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "kanjiRedirect")
        webView.scrollView.bounces = scrollViewBounces
        webView.scrollView.delegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        return webView
    }
    
    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.currentScript != script {
            context.coordinator.currentScript = script
            if (webView as! PopupWKWebView).isLoaded {
                webView.evaluateJavaScript("window.resetPopup()")
                context.coordinator.show(in: webView)
            }
        }
        
        if context.coordinator.clearSelection != clearSelection {
            context.coordinator.clearSelection = clearSelection
            webView.evaluateJavaScript("window.hoshiSelection.clearSelection()")
        }
        
        if context.coordinator.lastBackTrigger != backTrigger {
            context.coordinator.lastBackTrigger = backTrigger
            webView.evaluateJavaScript("window.navigateBack()")
        }
        
        if context.coordinator.lastForwardTrigger != forwardTrigger {
            context.coordinator.lastForwardTrigger = forwardTrigger
            webView.evaluateJavaScript("window.navigateForward()")
        }
    }
    
    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.removeObservers()
        coordinator.removeButtons()
        PopupWebViewPool.shared.recycle(webView as! PopupWKWebView)
        Task {
            await WordAudioPlayer.shared.stop(id: coordinator.id)
        }
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "openLink")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "textSelected")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "tapOutside")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "swipeDismiss")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "playWordAudio")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "buttonRects")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "showNotes")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "mineEntry", contentWorld: .page)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "duplicateCheck", contentWorld: .page)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "getEntries", contentWorld: .page)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "lookupRedirect", contentWorld: .page)
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "kanjiRedirect", contentWorld: .page)
    }
    
    class Coordinator: NSObject, WKScriptMessageHandler, WKScriptMessageHandlerWithReply, WKNavigationDelegate, UIScrollViewDelegate {
        var parent: PopupWebView
        var currentScript: String?
        var clearSelection: Bool = false
        var lastBackTrigger: Bool = false
        var lastForwardTrigger: Bool = false
        var entries: [[String: Any]] = []
        weak var webView: WKWebView?
        private var buttons: [String: UIButton] = [:]
        private var buttonActions: [UIButton: (kind: String, entryIndex: Int, slotIndex: Int)] = [:]
        private var observers: [NSObjectProtocol] = []
        let id = UUID()
        
        init(parent: PopupWebView) {
            self.parent = parent
            super.init()
            observers.append(NotificationCenter.default.addObserver(
                forName: AnkiManager.wordAddedNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.webView?.evaluateJavaScript("recheckDuplicates()")
                }
            })
            observers.append(NotificationCenter.default.addObserver(
                forName: AnkiManager.ankiConnectNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.webView?.evaluateJavaScript("window.isAnkiConnectReachable = \(AnkiManager.shared.isAnkiConnectReachable); recheckDuplicates()")
                }
            })
        }
        
        func removeObservers() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
        }
        
        func removeButtons() {
            buttons.values.forEach { $0.removeFromSuperview() }
            buttons.removeAll()
            buttonActions.removeAll()
        }
        
        private func updateButtons(_ rects: [[String: Any]], in webView: WKWebView) {
            var activeKeys = Set<String>()
            let symbolConfig = UIImage.SymbolConfiguration(pointSize: 13 * parent.scale, weight: .medium)
            
            for rect in rects {
                guard let kind = rect["kind"] as? String,
                      let entryIndex = rect["entryIndex"] as? Int,
                      let x = rect["x"] as? CGFloat,
                      let y = rect["y"] as? CGFloat,
                      let width = rect["width"] as? CGFloat,
                      let height = rect["height"] as? CGFloat,
                      width > 0, height > 0 else {
                    continue
                }
                
                let slotIndex = rect["slotIndex"] as? Int ?? 0
                if kind != "audio", !AnkiManager.shared.cardFormats.indices.contains(slotIndex) {
                    continue
                }
                let key = "\(kind)-\(entryIndex)-\(slotIndex)"
                activeKeys.insert(key)
                
                let button: UIButton
                if let existing = buttons[key] {
                    button = existing
                } else {
                    button = UIButton(type: .system)
                    button.addTarget(self, action: #selector(buttonTapped(_:)), for: .touchUpInside)
                    button.tintColor = .secondaryLabel
                    if kind == "audio" {
                        button.showsMenuAsPrimaryAction = false
                        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
                            Task { @MainActor in
                                completion(await self?.audioMenuElements(entryIndex: entryIndex) ?? [])
                            }
                        }])
                    }
                    buttons[key] = button
                    webView.scrollView.addSubview(button)
                }
                
                buttonActions[button] = (kind, entryIndex, slotIndex)
                button.frame = CGRect(x: x, y: y, width: width, height: height)
                let state = rect["state"] as? String ?? "default"
                button.setImage(symbolImage(kind: kind, state: state, slotIndex: slotIndex, config: symbolConfig), for: .normal)
                button.isEnabled = rect["enabled"] as? Bool ?? true
                button.alpha = button.isEnabled ? (kind == "note" ? 0.58 : 0.85) : 0.55
            }
            
            for key in buttons.keys.filter({ !activeKeys.contains($0) }) {
                if let button = buttons.removeValue(forKey: key) {
                    buttonActions.removeValue(forKey: button)
                    button.removeFromSuperview()
                }
            }
        }
        
        private func symbolImage(kind: String, state: String, slotIndex: Int, config: UIImage.SymbolConfiguration) -> UIImage? {
            if kind == "audio" {
                return UIImage(systemName: state == "error" ? "speaker.slash" : "speaker.wave.2", withConfiguration: config)
            }
            if kind == "note" {
                let noteConfig = UIImage.SymbolConfiguration(pointSize: 9 * parent.scale, weight: .medium)
                return UIImage(systemName: "magnifyingglass", withConfiguration: noteConfig)
            }
            guard AnkiManager.shared.cardFormats.indices.contains(slotIndex) else { return nil }
            var icon = AnkiManager.shared.cardFormats[slotIndex].icon
            let isSmall = icon.hasSuffix(".small")
            if isSmall {
                icon = String(icon.dropLast(".small".count))
            }
            let name = switch state {
            case "duplicate": AnkiCardFormat.duplicateIcons[icon] ?? icon
            case "queued": AnkiCardFormat.queuedIcon
            default: icon
            }
            let iconConfig = isSmall ? UIImage.SymbolConfiguration(pointSize: 10 * parent.scale, weight: .medium) : config
            return UIImage(systemName: name, withConfiguration: iconConfig)
        }
        
        private func audioMenuElements(entryIndex: Int) async -> [UIMenuElement] {
            let result = try? await webView?.callAsyncJavaScript(
                "return await getAudioMenu(entryIndex);",
                arguments: ["entryIndex": entryIndex],
                in: nil,
                contentWorld: .page
            )
            let menu = result as? [String: Any]
            let names = menu?["names"] as? [String] ?? []
            let selected = menu?["selected"] as? Int ?? -1
            
            guard !names.isEmpty else {
                return [UIAction(title: String(localized: "No audio found"), attributes: .disabled) { _ in }]
            }
            
            return names.enumerated().map { index, name in
                UIAction(title: name, state: index == selected ? .on : .off) { [weak self] _ in
                    self?.webView?.evaluateJavaScript("playEntryAudio(\(entryIndex), \(index))")
                }
            }
        }
        
        @objc private func buttonTapped(_ sender: UIButton) {
            guard let action = buttonActions[sender] else { return }
            switch action.kind {
            case "audio":
                webView?.evaluateJavaScript("playEntryAudio(\(action.entryIndex))")
            case "note":
                webView?.evaluateJavaScript("showNotesAtIndex(\(action.entryIndex), \(action.slotIndex))")
            default:
                webView?.evaluateJavaScript("mineEntryAtIndex(\(action.entryIndex), \(action.slotIndex))")
            }
        }
        
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            parent.onScrollViewOffsetChanged?(scrollView.contentOffset.y + scrollView.adjustedContentInset.top)
            guard scrollView.contentOffset.x != 0 else { return }
            scrollView.contentOffset.x = 0
        }
        
        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            parent.onScrollViewWillBeginDragging?()
        }
        
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            parent.onScrollViewDidEndDragging?()
        }
        
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            parent.onScrollViewDidEndDecelerating?()
        }
        
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            (webView as! PopupWKWebView).isLoaded = true
            show(in: webView)
        }
        
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            let webView = webView as! PopupWKWebView
            webView.isLoaded = false
            removeButtons()
            webView.loadHTMLString(webView.html, baseURL: Bundle.main.resourceURL)
        }
        
        func show(in webView: WKWebView) {
            entries = parent.lookupEntries
            webView.callAsyncJavaScript(
                parent.script + """
                window.dictionaryStyles = dictionaryStyles;
                window.entryCount = entryCount;
                window.lookupEntries = initialEntries;
                window.isAnkiConnectReachable = isAnkiConnectReachable;
                window.renderPopup();
                """,
                arguments: [
                    "dictionaryStyles": parent.dictionaryStyles,
                    "entryCount": entries.count,
                    "initialEntries": Array(entries.prefix(4)),
                    "isAnkiConnectReachable": AnkiManager.shared.isAnkiConnectReachable,
                ],
                in: nil,
                in: .page,
                completionHandler: nil
            )
        }
        
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
            if message.name == "mineEntry", let content = message.body as? [String: String] {
                guard let slotIndex = content["slotIndex"].flatMap(Int.init),
                      AnkiManager.shared.cardFormats.indices.contains(slotIndex) else {
                    return (false, nil)
                }
                return (await parent.onMine?(content, AnkiManager.shared.cardFormats[slotIndex].id) ?? false, nil)
            }
            if message.name == "duplicateCheck", let fields = message.body as? [String: String] {
                return ([
                    "duplicates": await AnkiManager.shared.checkDuplicates(fields: fields),
                    "queued": AnkiManager.shared.queuedFlags(fields: fields)
                ], nil)
            }
            if message.name == "getEntries", let body = message.body as? [String: Any] {
                let start = body["start"] as? Int ?? 0
                let count = body["count"] as? Int ?? 0
                return (Array(entries[start..<start + count]), nil)
            }
            if message.name == "lookupRedirect", let query = message.body as? String {
                let results = LookupEngine.shared.lookup(query, maxResults: UserConfig.shared.maxResults, scanLength: UserConfig.shared.scanLength)
                entries = PopupView.buildLookupEntries(lookupResults: results)
                if !entries.isEmpty {
                    parent.onRedirect?(query)
                }
                return (["count": entries.count, "entries": Array(entries.prefix(4))], nil)
            }
            if message.name == "kanjiRedirect", let kanji = message.body as? String {
                let data = LookupEngine.shared.queryKanji(kanji)
                if data != nil {
                    parent.onKanjiRedirect?()
                }
                return (data, nil)
            }
            return (nil, nil)
        }
        
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "openLink", let urlString = message.body as? String,
               let url = URL(string: urlString) {
                UIApplication.shared.open(url)
            }
            else if message.name == "tapOutside" {
                parent.onTapOutside?()
                message.webView?.evaluateJavaScript("window.hoshiSelection.clearSelection()")
            }
            else if message.name == "swipeDismiss" {
                parent.onSwipeDismiss?()
            }
            else if message.name == "buttonRects",
                    let rects = message.body as? [[String: Any]] {
                guard let webView = message.webView else { return }
                updateButtons(rects, in: webView)
            }
            else if message.name == "showNotes", let fields = message.body as? [String: String],
                    let slotIndex = fields["slotIndex"].flatMap(Int.init) {
                Task { await AnkiManager.shared.showNotes(fields: fields, formatIndex: slotIndex) }
            }
            else if message.name == "textSelected" {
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
                let adjustedInset = message.webView?.scrollView.adjustedContentInset ?? .zero
                let rect = CGRect(
                    x: parent.position.x + x + adjustedInset.left,
                    y: parent.position.y + y + adjustedInset.top,
                    width: w,
                    height: h
                )
                let clozeOffset = body["clozeOffset"] as? Int
                let selectionData = SelectionData(text: text, sentence: sentence, rect: rect, clozeOffset: clozeOffset)
                
                if let highlightCount = parent.onTextSelected?(selectionData) {
                    message.webView?.evaluateJavaScript("window.hoshiSelection.highlightSelection(\(highlightCount))")
                }
            }
            else if message.name == "playWordAudio",
                    let content = message.body as? [String: Any],
                    let urlString = content["url"] as? String {
                let requestedMode = (content["mode"] as? String).flatMap(AudioPlaybackMode.init) ?? .interrupt
                Task(priority: .userInitiated) {
                    await WordAudioPlayer.shared.play(urlString: urlString, requestedMode: requestedMode, id: self.id)
                }
            }
        }
    }
    
    static func constructHtml(content: String, scale: CGFloat, scanNonJapaneseText: Bool, scanLength: Int) -> String {
        """
        <!DOCTYPE html>
        <html>
        <head>
            <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
            <link rel="stylesheet" href="popup.css">
            <style>
                \(FontManager.shared.fontfaceCSS)
                html, body { --popup-scale: \(scale); }
            </style>
            <script>
                window.scanNonJapaneseText = \(scanNonJapaneseText);
                window.scanLength = \(scanLength);
            </script>
            <script src="selection.js"></script>
            <script src="popup.js"></script>
        </head>
        <body>
            \(content)
            <script>\(Self.swipeDismissJs)</script>
            <div class="overlay">
                <div class="overlay-close" onclick="closeOverlay()">×</div>
                <div class="overlay-content"></div>
            </div>
        </body>
        </html>
        """
    }
}
