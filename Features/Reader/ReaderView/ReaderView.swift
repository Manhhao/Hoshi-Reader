//
//  ReaderView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import EPUBKit

struct WebViewState: Hashable, Codable {
    var verticalWriting: Bool
    var paragraphMode: Bool
    var maxSentencesPerPage: Int
    var splitDialogue: Bool
    var centerText: Bool
    var fontSize: Int
    var selectedFont: String
    var furiganaMode: FuriganaMode
    var horizontalPadding: Int
    var verticalPadding: Int
    var avoidPageBreak: Bool
    var justifyText: Bool
    var blurImages: Bool
    var layoutAdvanced: Bool
    var lineHeight: Double
    var characterSpacing: Double
    var paragraphSpacing: Double
    var size: CGSize
    var topInset: CGFloat
    var bottomInset: CGFloat
    var foldWidth: CGFloat
    
    var content: WebViewState {
        var layout = self
        layout.size = .zero
        layout.topInset = 0
        layout.bottomInset = 0
        layout.foldWidth = 0
        return layout
    }
}

struct ReaderLoader: View {
    @Environment(UserConfig.self) private var userConfig
    @Environment(\.dismissReader) private var dismissReader
    @State private var viewModel: ReaderLoaderViewModel
    private let skipSyncOnOpen: Bool
    
    init(book: BookMetadata, skipSyncOnOpen: Bool = false) {
        self.skipSyncOnOpen = skipSyncOnOpen
        _viewModel = State(initialValue: ReaderLoaderViewModel(book: book))
    }
    
    var body: some View {
        if let doc = viewModel.document, let root = viewModel.rootURL {
            ReaderView(
                book: viewModel.book,
                document: doc,
                rootURL: root,
                autostartStatistics: userConfig.statisticsAutostartMode == .on,
                statisticsResetTime: userConfig.statisticsResetTime,
                autoSyncEnabled: userConfig.enableSync && userConfig.syncProvider == .ttu && userConfig.enableAutoSync,
                syncBookData: userConfig.enableSync && userConfig.syncUploadBooks,
                syncStats: userConfig.enableSync && userConfig.statisticsEnableSync,
                statsSyncMode: userConfig.statisticsSyncMode,
                syncAudioBook: userConfig.enableSasayaki && userConfig.sasayakiEnableSync,
                skipSyncOnOpen: skipSyncOnOpen
            )
        } else {
            BookLoadFailedView { dismissReader?() }
        }
    }
}

private struct ReaderPopups: View {
    @Environment(UserConfig.self) private var userConfig
    @Bindable var viewModel: ReaderViewModel
    let size: CGSize
    let safeAreaInsets: EdgeInsets
    let topInset: CGFloat
    let bottomInset: CGFloat
    let foldedPhone: Bool
    
    var body: some View {
        ForEach($viewModel.popups) { $popup in
            let popupId = popup.id
            let controlBarInset: CGFloat = userConfig.enableSasayaki && userConfig.sasayakiShowControlBar && userConfig.sasayakiAlwaysShowControlBar && viewModel.sasayakiPlayer.hasAudio ? 54 : 0
            PopupView(
                isVisible: $popup.showPopup,
                selectionData: popup.currentSelection,
                content: popup.content,
                lookupEntries: popup.lookupEntries,
                dictionaryStyles: popup.dictionaryStyles,
                screenSize: size,
                isVertical: popup.isVertical,
                isFullWidth: popup.isFullWidth,
                topInset: topInset,
                bottomInset: bottomInset,
                leftInset: userConfig.sasayakiControlBarSide == .left && controlBarInset > 0 ? controlBarInset : -safeAreaInsets.leading,
                rightInset: userConfig.sasayakiControlBarSide == .right && controlBarInset > 0 ? controlBarInset : -safeAreaInsets.trailing,
                foldWidth: foldedPhone ? viewModel.foldWidth : 0,
                occlusions: viewModel.occlusions.map { $0.offsetBy(dx: -safeAreaInsets.leading, dy: 0) },
                coverURL: viewModel.coverURL,
                documentTitle: viewModel.document.title,
                clearSelection: popup.clearSelection,
                onTextSelected: {
                    if let index = viewModel.popups.firstIndex(where: { $0.id == popupId }) {
                        viewModel.closeChildPopups(parent: index)
                    }
                    return viewModel.handleTextSelection($0, maxResults: userConfig.maxResults, scanLength: userConfig.scanLength, isVertical: false, isFullWidth: false, autoPause: userConfig.sasayakiAutoPause)
                },
                onTapOutside: {
                    if let index = viewModel.popups.firstIndex(where: { $0.id == popupId }) {
                        viewModel.closeChildPopups(parent: index)
                    }
                },
                onSwipeDismiss: {
                    guard let index = viewModel.popups.firstIndex(where: { $0.id == popupId }),
                          viewModel.popups.indices.contains(index) else {
                        return
                    }
                    if index == 0 {
                        viewModel.clearSelection()
                        viewModel.closePopups()
                    } else if viewModel.popups.indices.contains(index - 1) {
                        viewModel.popups[index - 1].clearSelection.toggle()
                        viewModel.closeChildPopups(parent: index - 1)
                    }
                },
                onPause: {
                    viewModel.wasPaused = false
                },
                sasayakiCue: popup.sasayakiCue,
                sasayakiPlayer: viewModel.sasayakiPlayer,
                wasPaused: viewModel.wasPaused
            )
            .zIndex(Double(100 + (viewModel.popups.firstIndex(where: { $0.id == popupId }) ?? 0)))
        }
    }
}

private struct BookLoadFailedView: View {
    let onClose: () -> Void
    
    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Couldn't open book")
                    .foregroundStyle(.secondary)
                Button("Close", action: onClose)
            }
        }
    }
}

struct ReaderSheetSizing: PresentationSizing {
    let container: CGSize
    
    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        var size = FormPresentationSizing.form.proposedSize(for: root, context: context)
        size.height = container.width > container.height ? container.height : container.height * 0.8
        return size
    }
}

struct ReaderView: View {
    @Environment(\.dismissReader) private var dismissReader
    @Environment(\.readerViewController) private var readerViewController
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(UserConfig.self) private var userConfig
    @State private var viewModel: ReaderViewModel
    @State private var pageTurn = PageTurnController()
    @State private var sasayakiControlsExpanded = false
    @State private var inactiveSince: Date?
    @State private var size: CGSize = .zero
    private let skipSyncOnOpen: Bool
    private let webViewPadding: CGFloat = 4
    
    private var readerTopInset: CGFloat {
        (viewModel.topSafeArea > 0 ? viewModel.topSafeArea : viewModel.bottomSafeArea) + webViewPadding + progressRow
    }
    
    private var progressRow: CGFloat {
        userConfig.readerAlwaysShowProgress && userConfig.readerShowProgressTop && viewModel.foldWidth == 0 && viewModel.topSafeArea > 0 && UIDevice.current.userInterfaceIdiom != .pad ? 16 : 0
    }
    
    private var readerBottomInset: CGFloat {
        viewModel.bottomSafeArea > 0 ? viewModel.bottomSafeArea : max(viewModel.topSafeArea, 25)
    }
    
    private var sepiaInverted: Bool {
        userConfig.theme == .sepia && userConfig.sepiaInvertInDark && systemColorScheme == .dark
    }
    
    private var readerBackgroundColor: Color {
        if sepiaInverted {
            return Color(red: 0.094, green: 0.082, blue: 0.047)
        }
        if userConfig.theme == .sepia || (userConfig.theme == .system && userConfig.systemLightSepia && systemColorScheme == .light) {
            return Color(red: 0.949, green: 0.886, blue: 0.788)
        }
        return userConfig.theme == .custom ? Color(UIColor(userConfig.customBackgroundColor).withAlphaComponent(1)) : Color(.systemBackground)
    }
    
    private var readerTextColor: String? {
        if sepiaInverted {
            return "#F2E2C9"
        }
        if userConfig.theme == .sepia || (userConfig.theme == .system && userConfig.systemLightSepia && systemColorScheme == .light) {
            return "#332A1B"
        }
        return userConfig.theme == .custom ? UIColor(userConfig.customTextColor).hexString : nil
    }
    
    private var readerTheme: ColorScheme {
        if userConfig.theme == .custom {
            return userConfig.uiTheme.colorScheme ?? systemColorScheme
        }
        if userConfig.theme == .sepia && userConfig.sepiaInvertInDark {
            return systemColorScheme
        }
        return userConfig.theme.colorScheme ?? systemColorScheme
    }
    
    private var sasayakiTextColor: Color {
        readerTheme == .dark ? userConfig.sasayakiDarkTextColor : userConfig.sasayakiTextColor
    }
    
    private var sasayakiBackgroundColor: Color {
        guard userConfig.sasayakiHighlightStyle == .background else { return .clear }
        return readerTheme == .dark ? userConfig.sasayakiDarkBackgroundColor : userConfig.sasayakiBackgroundColor
    }
    
    private var sasayakiUnderlineColor: Color {
        guard userConfig.sasayakiHighlightStyle == .underline else { return .clear }
        return readerTheme == .dark ? userConfig.sasayakiDarkUnderlineColor : userConfig.sasayakiUnderlineColor
    }
    
    private func updateSasayakiColors() {
        viewModel.bridge.send(.updateSasayakiColors(
            textHex: UIColor(sasayakiTextColor).hexString,
            backgroundHex: UIColor(sasayakiBackgroundColor).hexString,
            underlineHex: UIColor(sasayakiUnderlineColor).hexString
        ))
    }
    
    private func flushAutoSyncInBackground() {
        var task: UIBackgroundTaskIdentifier = .invalid
        task = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        
        Task {
            await viewModel.flushAutoSync()
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
    }
    
    private func showImage(_ url: URL) {
        viewModel.focusMode = true
        viewModel.imageURL = url
        readerViewController.value?.setBarsHidden(true, fade: false, animated: false)
    }
    
    private func handleTapOutside(clearSelection: Bool = false) {
        if clearSelection {
            viewModel.clearSelection()
        }
        if sasayakiControlsExpanded {
            sasayakiControlsExpanded = false
            return
        }
        if viewModel.popups.isEmpty {
            withAnimation(.default.speed(2)) {
                viewModel.focusMode.toggle()
            }
        } else {
            viewModel.closePopups()
        }
    }
    
    init(
        book: BookMetadata,
        document: EPUBDocument,
        rootURL: URL,
        autostartStatistics: Bool,
        statisticsResetTime: Int,
        autoSyncEnabled: Bool,
        syncBookData: Bool,
        syncStats: Bool,
        statsSyncMode: StatisticsSyncMode,
        syncAudioBook: Bool,
        skipSyncOnOpen: Bool
    ) {
        self.skipSyncOnOpen = skipSyncOnOpen
        _viewModel = State(initialValue: ReaderViewModel(
            book: book,
            document: document,
            rootURL: rootURL,
            autostartStatistics: autostartStatistics,
            statisticsResetTime: statisticsResetTime,
            autoSyncEnabled: autoSyncEnabled,
            syncBookData: syncBookData,
            syncStats: syncStats,
            statsSyncMode: statsSyncMode,
            syncAudioBook: syncAudioBook
        ))
    }
    
    private var foldedPhone: Bool {
        viewModel.foldWidth > 0 && UIDevice.current.userInterfaceIdiom != .pad
    }
    
    private var pageTurnEnabled: Bool {
        userConfig.pageTurnAnimation && !userConfig.continuousMode && !userConfig.paragraphMode
    }
    
    private func pageTurnContext(rootFrame: CGRect) -> PageTurnContext {
        let readerViewController = readerViewController
        let viewModel = viewModel
        return PageTurnContext(
            viewModel: viewModel,
            userConfig: userConfig,
            background: readerBackgroundColor,
            colorScheme: readerTheme,
            rootFrame: rootFrame,
            readerTopInset: readerTopInset,
            readerBottomInset: readerBottomInset,
            progressRow: progressRow,
            foldedPhone: foldedPhone,
            enterFocusMode: {
                if !viewModel.focusMode {
                    viewModel.fadesBars = false
                    viewModel.focusMode = true
                }
                readerViewController.value?.setBarsHidden(true, fade: false, animated: false)
            }
        )
    }
    
    var body: some View {
        // on ipad on first load, the geometry reader includes the safearea at the top
        // if you tab out and tab back in, the area recalculates causing the reader to be misaligned
        VStack(spacing: 0) {
            GeometryReader { geometry in
                ZStack {
                    let viewSize = CGSize(width: geometry.size.width.rounded(), height: geometry.size.height.rounded())
                    let scrollViewSize = CGSize(
                        width: userConfig.verticalWriting ? (geometry.size.width * (1 - CGFloat(userConfig.horizontalPadding) / 100)).rounded() : viewSize.width,
                        height: userConfig.verticalWriting ? viewSize.height : (geometry.size.height * (1 - CGFloat(userConfig.verticalPadding) / 100)).rounded()
                    )
                    if userConfig.continuousMode {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture {
                                handleTapOutside()
                            }
                        
                        ScrollReaderWebView(
                            userConfig: userConfig,
                            viewportWidth: Int(scrollViewSize.width),
                            topInset: readerTopInset,
                            bottomInset: readerBottomInset,
                            bridge: viewModel.bridge,
                            textColor: readerTextColor,
                            sasayakiTextColor: sasayakiTextColor,
                            sasayakiBackgroundColor: sasayakiBackgroundColor,
                            sasayakiUnderlineColor: sasayakiUnderlineColor,
                            onNextSpine: viewModel.nextSpine,
                            onPreviousSpine: viewModel.previousSpine,
                            onSaveBookmark: viewModel.saveBookmark,
                            onInternalLink: viewModel.jumpToLink,
                            onInternalJump: viewModel.syncProgressAfterLinkJump,
                            onTextSelected: {
                                sasayakiControlsExpanded = false
                                viewModel.closePopups()
                                if !viewModel.focusMode {
                                    withAnimation(.default.speed(2)) {
                                        viewModel.focusMode = true
                                    }
                                }
                                let selection = SelectionData(
                                    text: $0.text,
                                    sentence: $0.sentence,
                                    rect: $0.rect.offsetBy(
                                        dx: (geometry.size.width - scrollViewSize.width) / 2,
                                        dy: UserConfig.shared.verticalWriting ? 0 : (geometry.size.height - scrollViewSize.height) / 2
                                    ),
                                    normalizedOffset: $0.normalizedOffset,
                                    clozeOffset: $0.clozeOffset
                                )
                                return viewModel.handleTextSelection(selection, maxResults: UserConfig.shared.maxResults, scanLength: UserConfig.shared.scanLength, isVertical: UserConfig.shared.verticalWriting, isFullWidth: UserConfig.shared.popupFullWidth, autoPause: UserConfig.shared.sasayakiAutoPause)
                            },
                            onTapOutside: {
                                handleTapOutside()
                            },
                            onScroll: {
                                viewModel.closePopups()
                                if !viewModel.focusMode {
                                    viewModel.fadesBars = false
                                    withAnimation(.default.speed(2)) {
                                        viewModel.focusMode = true
                                    }
                                }
                                if UserConfig.shared.statisticsAutostartMode != .off && !viewModel.book.isCompleted && !viewModel.isTracking && !viewModel.trackingStoppedManually {
                                    viewModel.startTracking()
                                }
                            },
                            onProgressChanged: {
                                viewModel.updateProgress($0)
                                viewModel.clearForwardHistory()
                            },
                            onRestoreCompleted: {
                                viewModel.handleRestoreCompleted()
                            },
                            onProcessTerminated: {
                                viewModel.handleProcessTerminated()
                            },
                            onHighlightCreated: viewModel.addHighlight,
                            onHighlightUpdated: viewModel.updateHighlight,
                            onImageTapped: showImage
                        )
                        .id(WebViewState(
                            verticalWriting: userConfig.verticalWriting,
                            paragraphMode: userConfig.paragraphMode,
                            maxSentencesPerPage: userConfig.maxSentencesPerPage,
                            splitDialogue: userConfig.splitDialogue,
                            centerText: userConfig.centerText,
                            fontSize: userConfig.fontSize,
                            selectedFont: userConfig.selectedFont,
                            furiganaMode: userConfig.furiganaMode,
                            horizontalPadding: userConfig.horizontalPadding,
                            verticalPadding: userConfig.verticalPadding,
                            avoidPageBreak: userConfig.avoidPageBreak,
                            justifyText: userConfig.justifyText,
                            blurImages: userConfig.blurImages,
                            layoutAdvanced: userConfig.layoutAdvanced,
                            lineHeight: userConfig.lineHeight,
                            characterSpacing: userConfig.characterSpacing,
                            paragraphSpacing: userConfig.paragraphSpacing,
                            size: scrollViewSize,
                            topInset: readerTopInset,
                            bottomInset: readerBottomInset,
                            foldWidth: 0,
                        ))
                        .frame(width: scrollViewSize.width, height: scrollViewSize.height)
                    } else {
                        let layout = WebViewState(
                            verticalWriting: userConfig.verticalWriting,
                            paragraphMode: userConfig.paragraphMode,
                            maxSentencesPerPage: userConfig.maxSentencesPerPage,
                            splitDialogue: userConfig.splitDialogue,
                            centerText: userConfig.centerText,
                            fontSize: userConfig.fontSize,
                            selectedFont: userConfig.selectedFont,
                            furiganaMode: userConfig.furiganaMode,
                            horizontalPadding: userConfig.horizontalPadding,
                            verticalPadding: userConfig.verticalPadding,
                            avoidPageBreak: userConfig.avoidPageBreak,
                            justifyText: userConfig.justifyText,
                            blurImages: userConfig.blurImages,
                            layoutAdvanced: userConfig.layoutAdvanced,
                            lineHeight: userConfig.lineHeight,
                            characterSpacing: userConfig.characterSpacing,
                            paragraphSpacing: userConfig.paragraphSpacing,
                            size: viewSize,
                            topInset: readerTopInset,
                            bottomInset: readerBottomInset,
                            foldWidth: viewModel.foldWidth,
                        )
                        
                        let readerWebView = ReaderWebView(
                            userConfig: userConfig,
                            rootURL: viewModel.rootURL,
                            layout: layout,
                            spineURLs: viewModel.spineURLs,
                            secondSidePages: viewModel.secondSidePages,
                            pairedImages: viewModel.pairedImages,
                            onPagesChanged: viewModel.updatePages,
                            onPageChanged: viewModel.updateCurrentPage,
                            viewSize: viewSize,
                            topInset: readerTopInset,
                            bottomInset: readerBottomInset,
                            foldWidth: viewModel.foldWidth,
                            bridge: viewModel.bridge,
                            textColor: readerTextColor,
                            sasayakiTextColor: sasayakiTextColor,
                            sasayakiBackgroundColor: sasayakiBackgroundColor,
                            sasayakiUnderlineColor: sasayakiUnderlineColor,
                            onNextSpine: viewModel.nextSpine,
                            onPreviousSpine: viewModel.previousSpine,
                            onSaveBookmark: viewModel.saveBookmark,
                            onInternalLink: viewModel.jumpToLink,
                            onInternalJump: viewModel.syncProgressAfterLinkJump,
                            onTextSelected: {
                                sasayakiControlsExpanded = false
                                viewModel.closePopups()
                                if !viewModel.focusMode {
                                    withAnimation(.default.speed(2)) {
                                        viewModel.focusMode = true
                                    }
                                }
                                return viewModel.handleTextSelection($0, maxResults: UserConfig.shared.maxResults, scanLength: UserConfig.shared.scanLength, isVertical: UserConfig.shared.verticalWriting, isFullWidth: UserConfig.shared.popupFullWidth, autoPause: UserConfig.shared.sasayakiAutoPause)
                            },
                            onTapOutside: {
                                handleTapOutside()
                            },
                            onPageTurn: {
                                viewModel.clearForwardHistory()
                                viewModel.closePopups()
                                if !viewModel.focusMode {
                                    viewModel.fadesBars = false
                                    withAnimation(.default.speed(2)) {
                                        viewModel.focusMode = true
                                    }
                                }
                                if UserConfig.shared.statisticsAutostartMode != .off && !viewModel.book.isCompleted && !viewModel.isTracking && !viewModel.trackingStoppedManually {
                                    viewModel.startTracking()
                                }
                            },
                            onRestoreCompleted: {
                                viewModel.handleRestoreCompleted()
                            },
                            onProcessTerminated: {
                                viewModel.handleProcessTerminated()
                            },
                            onHighlightCreated: viewModel.addHighlight,
                            onHighlightUpdated: viewModel.updateHighlight,
                            onImageTapped: showImage,
                            onPageCuesChanged: viewModel.sasayakiPlayer.handlePageChanged,
                            pageTurn: pageTurnEnabled ? pageTurn : nil
                        )
                        
                        if pageTurnEnabled && viewModel.activeSheet != .appearance {
                            ForEach(0..<2, id: \.self) { index in
                                readerWebView.snapshotter(index)
                                    .id(layout)
                                    .frame(width: viewSize.width, height: viewSize.height)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                            
                            readerBackgroundColor
                                .frame(width: viewSize.width, height: viewSize.height)
                                .allowsHitTesting(false)
                        }
                        
                        readerWebView
                            .id(layout)
                            .onChange(of: layout) {
                                viewModel.resetCurrentPage()
                            }
                            .frame(width: viewSize.width, height: viewSize.height)
                    }
                    
                    ReaderPopups(
                        viewModel: viewModel,
                        size: geometry.size,
                        safeAreaInsets: geometry.safeAreaInsets,
                        topInset: readerTopInset,
                        bottomInset: readerBottomInset,
                        foldedPhone: foldedPhone
                    )
                    
                    if viewModel.isLoading {
                        ProgressView()
                            .controlSize(.regular)
                            .tint(.secondary)
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .center)
            }
        }
        .background {
            readerBackgroundColor
                .ignoresSafeArea()
                .onTapGesture {
                    handleTapOutside(clearSelection: true)
                }
        }
        .overlay {
            ReaderOverlay(
                viewModel: viewModel,
                state: viewModel.overlayState,
                readerTopInset: readerTopInset,
                readerBottomInset: readerBottomInset,
                progressRow: progressRow,
                foldedPhone: foldedPhone,
                onTapOutside: { handleTapOutside(clearSelection: true) }
            )
        }
        .overlay {
            if pageTurnEnabled {
                GeometryReader { geometry in
                    PageTurnOverlay(controller: pageTurn, turnContext: pageTurnContext(rootFrame: geometry.frame(in: .global)))
                        .id([userConfig.verticalWriting, viewModel.foldWidth > 0, userConfig.pageTurnStyle == .card])
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
        }
        .overlay {
            if userConfig.enableSasayaki && userConfig.sasayakiShowControlBar && viewModel.sasayakiPlayer.hasAudio {
                SasayakiControlBar(player: viewModel.sasayakiPlayer, verticalWriting: userConfig.verticalWriting, left: userConfig.sasayakiControlBarSide == .left, expanded: userConfig.sasayakiAlwaysShowControlBar ? .constant(true) : $sasayakiControlsExpanded)
                    .ignoresSafeArea(edges: .horizontal)
            }
        }
        .overlay {
            if viewModel.isSyncing {
                ZStack {
                    Color.clear
                        .contentShape(Rectangle())
                    
                    ProgressView()
                        .controlSize(.regular)
                        .tint(.secondary)
                }
            }
        }
        .overlay {
            if let url = viewModel.imageURL {
                FullscreenImageView(url: url, backgroundColor: readerBackgroundColor) {
                    viewModel.imageURL = nil
                }
                .ignoresSafeArea()
            }
        }
        .sheet(item: $viewModel.activeSheet) { item in
            switch item {
            case .appearance:
                AppearanceView(userConfig: userConfig, showDismiss: true)
                    .presentationDetents([.medium])
                    .presentationSizing(ReaderSheetSizing(container: size))
                    .preferredColorScheme(readerTheme)
            case .contents:
                ContentsSheet(viewModel: viewModel, readerTheme: readerTheme, backgroundColor: readerBackgroundColor)
                    .presentationSizing(ReaderSheetSizing(container: size))
            case .statistics:
                StatisticsSheet(viewModel: viewModel)
                    .presentationDetents([.medium, .large])
            case .sasayaki:
                SasayakiSheet(player: viewModel.sasayakiPlayer, onImportAudio: { url in
                    try viewModel.importSasayakiAudio(from: url)
                }) {
                    viewModel.activeSheet = nil
                }
                .presentationDetents([.medium])
                .presentationSizing(ReaderSheetSizing(container: size))
            }
        }
        .task(id: viewModel.isTracking) {
            guard viewModel.isTracking else {
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if !viewModel.isPaused {
                    viewModel.updateStats()
                }
            }
        }
        .task {
            await viewModel.syncOnOpen(skipSync: skipSyncOnOpen)
        }
        .onChange(of: viewModel.activeSheet) { _, sheet in
            if sheet == nil {
                viewModel.resetTrackingBaseline()
                viewModel.isPaused = false
            } else {
                viewModel.isPaused = true
            }
        }
        .onChange(of: viewModel.imageURL) { _, url in
            if url == nil {
                viewModel.resetTrackingBaseline()
                viewModel.isPaused = false
            } else {
                viewModel.isPaused = true
            }
        }
        .onChange(of: readerTextColor) { _, hex in viewModel.bridge.send(.updateTextColor(hex)) }
        .onChange(of: sasayakiTextColor) { _, _ in updateSasayakiColors() }
        .onChange(of: sasayakiBackgroundColor) { _, _ in updateSasayakiColors() }
        .onChange(of: sasayakiUnderlineColor) { _, _ in updateSasayakiColors() }
        .onChange(of: userConfig.sasayakiUnderlineThickness) { _, thickness in viewModel.bridge.send(.updateSasayakiUnderlineThickness(thickness)) }
        .onChange(of: userConfig.statisticsResetTime) { _, resetTime in
            viewModel.statisticsResetTime = resetTime
        }
        .onChange(of: userConfig.sasayakiAutoScroll) { _, _ in viewModel.sasayakiPlayer.updateIdleTimerDisabled() }
        .onChange(of: userConfig.readerSpread) { readerViewController.value?.view.setNeedsLayout() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            let shouldResync = inactiveSince.map { Date.now.timeIntervalSince($0) >= 600 } ?? false
            inactiveSince = nil
            if shouldResync || userConfig.syncProvider == .gdrive {
                Task {
                    await viewModel.syncAfterForeground()
                }
            }
            guard viewModel.isTracking, viewModel.activeSheet == nil, viewModel.imageURL == nil else {
                return
            }
            viewModel.resetTrackingBaseline()
            viewModel.isPaused = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            inactiveSince = .now
            viewModel.flushStats()
            flushAutoSyncInBackground()
            guard viewModel.isTracking else {
                return
            }
            viewModel.isPaused = true
        }
        .onAppear {
            PopupWebViewPool.shared.activate()
            ReaderIntentBridge.shared.reader = viewModel
            readerViewController.value?.attach(viewModel) {
                handleTapOutside(clearSelection: true)
            }
        }
        .onChange(of: viewModel.bookDeleted) { _, deleted in
            if deleted {
                dismissReader?()
            }
        }
        .onDisappear {
            PopupWebViewPool.shared.deactivate()
            viewModel.stopTracking()
            ReaderIntentBridge.shared.reader = nil
            readerViewController.value?.detach()
            viewModel.sasayakiPlayer.teardown()
            Task {
                await viewModel.flushAutoSync()
            }
        }
        .ignoresSafeArea(edges: [.top, .bottom])
        .ignoresSafeArea(.keyboard)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .statusBarHidden(viewModel.focusMode || viewModel.imageURL != nil)
        .persistentSystemOverlays(viewModel.focusMode ? .hidden : .automatic)
        .preferredColorScheme(readerTheme)
    }
}

struct ReaderOverlay: View {
    @Environment(UserConfig.self) private var userConfig
    let viewModel: ReaderViewModel
    let state: OverlayState
    let readerTopInset: CGFloat
    let readerBottomInset: CGFloat
    let progressRow: CGFloat
    let foldedPhone: Bool
    var onTapOutside: (() -> Void)?
    
    var body: some View {
        Color.clear
            .overlay(alignment: .top) { topInsetStrip }
            .overlay(alignment: .bottom) { bottomInsetStrip }
            .overlay {
                if let labels = state.spreadProgress {
                    spreadProgress(labels)
                }
            }
    }
    
    private var topInsetStrip: some View {
        Color.clear
            .frame(height: readerTopInset)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if !controlsAtBottom {
                    GeometryReader { geometry in
                        focusControls
                            .padding(.horizontal, max(foldedPhone ? spreadInset(geometry.size.width) : 15, cornerInset(readerTopInset - progressRow - controlGap - 20)))
                            .padding(.bottom, controlGap + progressRow)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
            .overlay(alignment: state.progressX == nil ? .top : .topLeading) {
                if showsProgress && userConfig.readerShowProgressTop {
                    progressLabel
                        .frame(height: progressRow > 0 ? nil : readerTopInset)
                        .padding(.top, progressRow > 0 ? viewModel.topSafeArea : 3)
                }
            }
    }
    
    private var bottomInsetStrip: some View {
        Color.clear
            .frame(height: readerBottomInset)
            .contentShape(Rectangle())
            .onTapGesture {
                onTapOutside?()
            }
            .overlay(alignment: .bottom) {
                if controlsAtBottom {
                    GeometryReader { geometry in
                        focusControls
                            .padding(.horizontal, max(spreadInset(geometry.size.width), cornerInset(readerTopInset - controlGap - 20)))
                            .padding(.top, controlGap)
                            .frame(height: readerTopInset, alignment: .top)
                    }
                    .frame(height: readerTopInset)
                }
            }
            .overlay(alignment: state.progressX == nil ? .center : .leading) {
                if showsProgress && !userConfig.readerShowProgressTop {
                    progressLabel
                        .offset(y: -3)
                }
            }
    }
    
    private var showsProgress: Bool {
        userConfig.readerAlwaysShowProgress && state.focusMode && state.spreadProgress == nil && !state.progressString.isEmpty
    }
    
    private var progressLabel: some View {
        Text(state.progressString)
            .font(.caption)
            .monospacedDigit()
            .tracking(-0.4)
            .foregroundStyle(userConfig.theme == .custom ? AnyShapeStyle(userConfig.customInfoColor) : AnyShapeStyle(.secondary))
            .fixedSize()
            .frame(width: state.progressX == nil ? nil : 0)
            .offset(x: state.progressX ?? 0)
            .allowsHitTesting(false)
    }
    
    private func cornerInset(_ edgeDistance: CGFloat) -> CGFloat {
        let radius = viewModel.cornerRadius
        guard edgeDistance < radius else {
            return 0
        }
        return radius - (radius * radius - (radius - edgeDistance) * (radius - edgeDistance)).squareRoot()
    }
    
    private var controlGap: CGFloat {
        if UIDevice.current.userInterfaceIdiom == .pad || viewModel.topSafeArea > 0 {
            return 12
        }
        return viewModel.foldWidth > 0 ? 2 : 8
    }
    
    private var controlsAtBottom: Bool {
        state.spreadProgress != nil && userConfig.readerShowProgressTop
    }
    
    private func spreadInset(_ width: CGFloat) -> CGFloat {
        max(viewModel.foldWidth, width * CGFloat(userConfig.horizontalPadding) / 100) / 2 + 4
    }
    
    private func spreadProgress(_ labels: [String]) -> some View {
        GeometryReader { geometry in
            let top = userConfig.readerShowProgressTop
            HStack {
                Text(labels[0])
                Spacer()
                Text(labels[1])
            }
            .padding(.horizontal, spreadInset(geometry.size.width))
            .padding(.vertical, 6)
            .frame(height: readerTopInset + geometry.size.height * CGFloat(userConfig.verticalPadding) / 200, alignment: top ? .bottom : .top)
            .frame(maxHeight: .infinity, alignment: top ? .top : .bottom)
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(userConfig.theme == .custom ? AnyShapeStyle(userConfig.customInfoColor) : AnyShapeStyle(.secondary))
        .opacity(state.focusMode ? 1 : 0)
        .allowsHitTesting(false)
    }
    
    private var focusControls: some View {
        HStack {
            HStack(spacing: 2) {
                if userConfig.readerShowStatisticsToggle {
                    Button {
                        viewModel.toggleTracking()
                    } label: {
                        Image(systemName: state.isTracking ? "timer" : "chart.bar.xaxis")
                            .font(.system(size: 16))
                            .frame(width: 26, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(userConfig.theme == .custom ? AnyShapeStyle(userConfig.customInfoColor) : AnyShapeStyle(.secondary))
                }
                
                if let character = state.backTarget {
                    Button {
                        viewModel.navigateBackwards()
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "arrow.uturn.backward.circle")
                            Text(character.formatted(.number.grouping(.never)))
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(userConfig.theme == .custom ? AnyShapeStyle(userConfig.customInfoColor) : AnyShapeStyle(.secondary))
                }
            }
            
            Spacer()
            
            HStack(spacing: 2) {
                if let character = state.forwardTarget {
                    Button {
                        viewModel.navigateForwards()
                    } label: {
                        HStack(spacing: 2) {
                            Text(character.formatted(.number.grouping(.never)))
                            Image(systemName: "arrow.uturn.right.circle")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(userConfig.theme == .custom ? AnyShapeStyle(userConfig.customInfoColor) : AnyShapeStyle(.secondary))
                }
                
                if userConfig.enableSasayaki && userConfig.readerShowSasayakiToggle && state.hasAudio {
                    Button {
                        if viewModel.wasPaused {
                            viewModel.wasPaused = false
                        } else {
                            viewModel.sasayakiPlayer.togglePlayback()
                        }
                    } label: {
                        Image(systemName: state.isPlaying ? "pause.fill" : "waveform")
                            .font(.system(size: 16))
                            .frame(width: 26, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(userConfig.theme == .custom ? AnyShapeStyle(userConfig.customInfoColor) : AnyShapeStyle(.secondary))
                }
            }
        }
        .opacity(state.focusMode ? 1 : 0)
        .allowsHitTesting(state.focusMode)
    }
}

struct ReaderScrubber: View {
    static let spacing: CGFloat = 8
    static let height: CGFloat = 6
    private static let haptic = UIImpactFeedbackGenerator(style: .medium)
    
    let viewModel: ReaderViewModel
    let onExpand: (Bool) -> Void
    
    @Environment(UserConfig.self) private var userConfig
    
    @State private var start: Double?
    @State private var position: Double?
    @State private var returning = false
    
    static func length(width: CGFloat, expanded: Bool) -> CGFloat {
        expanded ? min(width - 40, 480) : 180
    }
    
    var body: some View {
        GeometryReader { geometry in
            let expanded = start != nil
            let width = Self.length(width: geometry.size.width, expanded: expanded)
            let current = position ?? viewModel.scrubPosition
            let rightToLeft = userConfig.verticalWriting
            let color = userConfig.theme == .custom ? userConfig.customInfoColor : Color.secondary
            
            ZStack(alignment: rightToLeft ? .trailing : .leading) {
                color.opacity(0.3)
                color
                    .frame(width: width * current)
            }
            .frame(width: width, height: expanded ? 12 : Self.height)
            .clipShape(Capsule())
            .popover(isPresented: .constant(expanded), attachmentAnchor: .point(UnitPoint(x: rightToLeft ? 1 - current : current, y: 0)), arrowEdge: .bottom) {
                let labels = viewModel.scrubLabels(at: current)
                VStack(spacing: 2) {
                    if !labels.title.isEmpty {
                        Text(labels.title)
                            .font(.headline)
                            .lineLimit(1)
                    }
                    Text(labels.progress)
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 300)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .presentationCompactAdaptation(.popover)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                LongPressGesture(minimumDuration: 0.1)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onChanged { value in
                        guard case .second(true, let drag) = value else { return }
                        if start == nil {
                            Self.haptic.impactOccurred()
                            withAnimation(.spring(duration: 0.25, bounce: 0.1)) {
                                start = viewModel.scrubPosition
                            }
                            onExpand(true)
                        }
                        
                        if let start, let drag {
                            position = min(max(start + (rightToLeft ? -1 : 1) * drag.translation.width / Self.length(width: geometry.size.width, expanded: true), 0), 1)
                        }
                    }
                    .onEnded { _ in
                        guard let start else { return }
                        let target = position == start ? nil : position
                        returning = target != nil
                        withAnimation(target == nil ? .spring(duration: 0.3) : nil) {
                            self.start = nil
                            position = nil
                        }
                        
                        if let target {
                            viewModel.scrub(to: target)
                            withAnimation(.easeOut(duration: 0.2).delay(0.5)) {
                                returning = false
                            }
                        }
                        
                        onExpand(false)
                    }
            )
        }
        .opacity(returning ? 0 : 1)
    }
}
