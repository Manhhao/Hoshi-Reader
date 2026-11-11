//
//  DictionarySearchView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import CHoshiDicts

struct DictionarySearchView: View {
    private static let resetTextFieldScrollThreshold: CGFloat = 80
    private static let maxSearchHistory = 1000
    
    private static let searchTextJs = """
    (function() {
        const container = document.createElement('div');
        container.id = 'search-text';
        document.getElementById('entries-container').before(container);
        const chars = [...window.searchText];
        
        container.append(...chars.map((char, index) => {
            const span = document.createElement('span');
            span.textContent = char;
            span.dataset.index = index;
            return span;
        }));
        
        container.addEventListener('pointerup', async (e) => {
            const index = e.target.dataset.index;
            if (index === undefined) {
                return;
            }
            const start = Number(index);
            const entry = await lookupRedirect(chars.slice(start).join(''), document.scrollingElement.scrollTop);
            if (!entry) {
                return;
            }
            const length = [...entry.matched].length;
            [...container.children].forEach((span, i) => {
                span.classList.toggle('matched', i >= start && i < start + length);
            });
        });
    })();
    """
    
    @Environment(UserConfig.self) private var userConfig
    @State private var query: String = ""
    @State private var lastQuery: String = ""
    @State private var script: String = ""
    @State private var dictionaryStyles: [String: String] = [:]
    @State private var lookupEntries: [[String: Any]] = []
    @State private var hasAppeared = false
    @State private var searchHistory: [SearchHistoryEntry] = []
    @State private var isSearchPresented = false
    @State private var popups: [PopupItem] = []
    @State private var clearSelection: Bool = false
    @State private var clozeOffset: Int? = nil
    @State private var backCount: Int = 0
    @State private var forwardCount: Int = 0
    @State private var backTrigger: Bool = false
    @State private var forwardTrigger: Bool = false
    @State private var isDragging: Bool = false
    @State private var isRefreshing: Bool = false
    @State private var isResettingTextField: Bool = false
    @State private var scrollViewInitialContentOffset: CGFloat! = nil
    @State private var scrollViewContentOffset: CGFloat! = nil
    @State private var topHeight: CGFloat = 0
    @State private var bottomHeight: CGFloat = 0
    @FocusState private var searchFocused: Bool
    var initialQuery: String = ""
    var shouldFocus: Bool = false
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                PopupWebView(
                    script: script,
                    position: .zero,
                    scale: CGFloat(userConfig.popupScale),
                    clearSelection: clearSelection,
                    dictionaryStyles: dictionaryStyles,
                    lookupEntries: lookupEntries,
                    backTrigger: backTrigger,
                    forwardTrigger: forwardTrigger,
                    onMine: { minedContent, formatId in
                        await AnkiManager.shared.addNote(content: minedContent, context: MiningContext(sentence: lastQuery, clozeOffset: clozeOffset, documentTitle: nil, coverURL: nil), formatId: formatId)
                    },
                    onTextSelected: {
                        closePopups()
                        return handleTextSelection($0, maxResults: UserConfig.shared.maxResults, scanLength: UserConfig.shared.scanLength, isVertical: false, isFullWidth: false)
                    },
                    onTapOutside: closePopups,
                    onRedirect: { query in
                        closePopups()
                        setHistoryCounts(back: backCount + 1, forward: 0)
                        clozeOffset = lastQuery.hasSuffix(query) ? lastQuery.utf16.count - query.utf16.count : nil
                    },
                    onKanjiRedirect: {
                        setHistoryCounts(back: backCount + 1, forward: 0)
                    },
                    scrollViewBounces: true,
                    onScrollViewOffsetChanged: { newOffset in
                        if scrollViewInitialContentOffset == nil {
                            scrollViewInitialContentOffset = newOffset
                        }
                        scrollViewContentOffset = newOffset
                    },
                    onScrollViewWillBeginDragging: {
                        isDragging = true
                    },
                    onScrollViewDidEndDragging: {
                        isDragging = false
                        if scrollViewInitialContentOffset - scrollViewContentOffset > Self.resetTextFieldScrollThreshold {
                            isRefreshing = true
                            if !query.isEmpty {
                                isResettingTextField = true
                            }
                        }
                    },
                    onScrollViewDidEndDecelerating: {
                        isRefreshing = false
                        isResettingTextField = false
                    }
                )
                
                ForEach($popups) { $popup in
                    let popupId = popup.id
                    PopupView(
                        isVisible: $popup.showPopup,
                        selectionData: popup.currentSelection,
                        content: popup.content,
                        lookupEntries: popup.lookupEntries,
                        dictionaryStyles: popup.dictionaryStyles,
                        screenSize: geometry.size,
                        isVertical: popup.isVertical,
                        isFullWidth: popup.isFullWidth,
                        topInset: topHeight,
                        bottomInset: max(bottomHeight, 30),
                        coverURL: nil,
                        documentTitle: nil,
                        clearSelection: popup.clearSelection,
                        onTextSelected: {
                            if let index = popups.firstIndex(where: { $0.id == popupId }) {
                                closeChildPopups(parent: index)
                            }
                            return handleTextSelection($0, maxResults: userConfig.maxResults, scanLength: userConfig.scanLength, isVertical: false, isFullWidth: false)
                        },
                        onTapOutside: {
                            if let index = popups.firstIndex(where: { $0.id == popupId }) {
                                closeChildPopups(parent: index)
                            }
                        },
                        onSwipeDismiss: {
                            guard let index = popups.firstIndex(where: { $0.id == popupId }),
                                  popups.indices.contains(index) else {
                                return
                            }
                            if index == 0 {
                                clearSelection.toggle()
                                closePopups()
                            } else if popups.indices.contains(index - 1) {
                                popups[index - 1].clearSelection.toggle()
                                closeChildPopups(parent: index - 1)
                            }
                        }
                    )
                    .zIndex(Double(100 + (popups.firstIndex(where: { $0.id == popupId }) ?? 0)))
                }
            }
        }
        .ignoresSafeArea()
        .overlay {
            if lastQuery.isEmpty && !searchHistory.isEmpty {
                SearchHistoryView(
                    entries: searchHistory,
                    onSelect: { search in
                        query = search
                        searchFocused = false
                        runLookup()
                    },
                    onClear: {
                        searchHistory = []
                        saveSearchHistory()
                    },
                    onDelete: { term in
                        searchHistory.removeAll { $0.term == term }
                        saveSearchHistory()
                    }
                )
            }
        }
        .safeAreaInset(edge: .top) {
            if let scrollViewInitialContentOffset {
                SearchResetInset(
                    scrollDistance: scrollViewInitialContentOffset - scrollViewContentOffset,
                    threshold: Self.resetTextFieldScrollThreshold,
                    isQueryEmpty: query.isEmpty,
                    isRefreshing: isRefreshing,
                    isDragging: isDragging,
                    isResettingTextField: isResettingTextField
                )
            }
        }
        .navigationTitle("Dictionary")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if backCount > 0 || forwardCount > 0 {
                ToolbarItemGroup(placement: .bottomBar) {
                    if #available(iOS 26, *) {
                        historyButtons
                    } else {
                        HStack(spacing: 28) {
                            historyButtons
                        }
                    }
                    Spacer()
                }
            }
        }
        .toolbar(backCount > 0 || forwardCount > 0 ? .hidden : .visible, for: .tabBar)
        .searchable(text: $query, isPresented: $isSearchPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(verbatim: ""))
        .searchFocused($searchFocused)
        .textInputAutocapitalization(.never)
        .onSubmit(of: .search) {
            searchFocused = false
            runLookup()
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onChange(of: proxy.safeAreaInsets.top, initial: true) { _, inset in
                        topHeight = inset
                    }
                    .onChange(of: proxy.safeAreaInsets.bottom, initial: true) { _, inset in
                        bottomHeight = inset
                    }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { notification in
            guard let field = notification.object as? UISearchTextField else { return }
            field.setPreferredInputLanguage("ja")
            Task { @MainActor in
                field.selectAll(nil)
            }
        }
        .onChange(of: isSearchPresented) {
            if !isSearchPresented && query.isEmpty {
                runLookup()
            }
        }
        .onChange(of: shouldFocus) {
            searchFocused = true
        }
        .onChange(of: isRefreshing, { _, isRefreshing in
            if isRefreshing {
                query = ""
                searchFocused = true
            }
        })
        .onAppear {
            if !hasAppeared {
                hasAppeared = true
                searchHistory = Self.loadSearchHistory()
                
                if !initialQuery.isEmpty {
                    query = initialQuery
                    runLookup()
                    return
                }
            }
            
            searchFocused = false
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(20))
                searchFocused = true
            }
        }
    }
    
    private func runLookup() {
        closePopups()
        clozeOffset = nil
        setHistoryCounts(back: 0, forward: 0)
        
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        lastQuery = trimmed
        
        guard !trimmed.isEmpty else {
            script = ""
            lookupEntries = []
            dictionaryStyles = [:]
            return
        }
        
        let results = LookupEngine.shared.lookup(trimmed, maxResults: userConfig.maxResults, scanLength: userConfig.scanLength)
        let styles = LookupEngine.shared.getStyles()
        constructScript(results: results, styles: styles)
        
        if !results.isEmpty {
            addToSearchHistory(trimmed)
        }
    }
    
    private func addToSearchHistory(_ term: String) {
        searchHistory.removeAll { $0.term == term }
        searchHistory.insert(SearchHistoryEntry(term: term, date: .now), at: 0)
        searchHistory = Array(searchHistory.prefix(Self.maxSearchHistory))
        saveSearchHistory()
    }
    
    private func saveSearchHistory() {
        guard let directory = try? BookStorage.getAppDirectory() else { return }
        try? BookStorage.save(searchHistory, inside: directory, as: FileNames.searchHistory)
    }
    
    private static func loadSearchHistory() -> [SearchHistoryEntry] {
        guard let directory = try? BookStorage.getAppDirectory() else { return [] }
        return BookStorage.load([SearchHistoryEntry].self, from: directory.appendingPathComponent(FileNames.searchHistory)) ?? []
    }
    
    private func handleTextSelection(_ selection: SelectionData, maxResults: Int, scanLength: Int,  isVertical: Bool, isFullWidth: Bool) -> Int? {
        let lookupResults = LookupEngine.shared.lookup(selection.text, maxResults: maxResults, scanLength: scanLength)
        var dictionaryStyles: [String: String] = [:]
        for style in LookupEngine.shared.getStyles() {
            dictionaryStyles[String(style.dict_name)] = String(style.styles)
        }
        let cache = PopupView.buildContent(lookupResults: lookupResults, userConfig: UserConfig.shared)
        let popup = PopupItem(
            showPopup: false,
            currentSelection: selection,
            content: cache.content,
            lookupEntries: cache.lookupEntries,
            dictionaryStyles: dictionaryStyles,
            isVertical: isVertical,
            isFullWidth: isFullWidth,
            clearSelection: false
        )
        
        if let firstResult = lookupResults.first {
            popups.append(popup)
            withAnimation(.popupOpen) {
                popups = popups.map {
                    var p = $0
                    if p.id == popup.id {
                        p.showPopup = true
                    }
                    return p
                }
            }
            return String(firstResult.matched).count
        }
        return nil
    }
    
    @ViewBuilder
    private var historyButtons: some View {
        Button("Back", systemImage: "chevron.left", action: goBack)
            .disabled(backCount == 0)
        Button("Forward", systemImage: "chevron.right", action: goForward)
            .disabled(forwardCount == 0)
    }
    
    private func setHistoryCounts(back: Int, forward: Int) {
        var animation: Animation?
        if #available(iOS 26, *) {
            animation = .default
        }
        withAnimation(animation) {
            backCount = back
            forwardCount = forward
        }
    }
    
    private func goBack() {
        backTrigger.toggle()
        backCount -= 1
        forwardCount += 1
    }
    
    private func goForward() {
        forwardTrigger.toggle()
        forwardCount -= 1
        backCount += 1
    }
    
    private func closePopups() {
        guard !popups.isEmpty else { return }
        let popupIds = Set(popups.map(\.id))
        withAnimation(.popupClose) {
            popups = popups.map {
                var p = $0
                p.showPopup = false
                return p
            }
        } completion: {
            popups.removeAll { popupIds.contains($0.id) }
        }
    }
    
    private func closeChildPopups(parent: Int) {
        let popupIds = Set(popups.dropFirst(parent + 1).map(\.id))
        guard !popupIds.isEmpty else { return }
        withAnimation(.popupClose) {
            popups = popups.map {
                var p = $0
                if popupIds.contains(p.id) {
                    p.showPopup = false
                }
                return p
            }
        } completion: {
            popups.removeAll { popupIds.contains($0.id) }
        }
    }
    
    private func constructScript(results: [LookupResult], styles: [DictionaryStyle]) {
        dictionaryStyles = [:]
        for style in styles {
            dictionaryStyles[String(style.dict_name)] = String(style.styles)
        }
        let popupContent = PopupView.buildContent(lookupResults: results, userConfig: userConfig)
        lookupEntries = popupContent.lookupEntries
        
        let searchText = (try? JSONSerialization.data(withJSONObject: lastQuery, options: .fragmentsAllowed))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        
        script = popupContent.content + """
            window.swipeThreshold = 0;
            window.searchText = \(searchText);
            const style = document.createElement('style');
            style.id = 'dictionary-search-style';
            style.textContent = `
                .overlay { padding-bottom: 90px; }
                #entries-container { min-height: 100vh; }
                #search-text {
                    padding: calc(8px * var(--popup-scale)) 0 calc(7px * var(--popup-scale));
                    border-bottom: calc(1px * var(--popup-scale)) solid rgba(128, 128, 128, 0.4);
                    font-size: calc(\(userConfig.searchTextSize)px * var(--popup-scale));
                    line-height: 1.6;
                    white-space: pre-wrap;
                    overflow-wrap: anywhere;
                    -webkit-user-select: none;
                    -webkit-tap-highlight-color: transparent;
                }
                #search-text > span.matched { background-color: rgba(160, 160, 160, 0.4); }
            `;
            document.head.append(style);
            \(Self.searchTextJs)
        """
    }
}

fileprivate struct SearchHistoryEntry: Codable {
    let term: String
    let date: Date
}

fileprivate struct SearchHistoryView: View {
    let entries: [SearchHistoryEntry]
    let onSelect: (String) -> Void
    let onClear: () -> Void
    let onDelete: (String) -> Void

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()
    
    private var sections: [(day: Date, terms: [String])] {
        var sections: [(day: Date, terms: [String])] = []
        for entry in entries {
            let day = Calendar.current.startOfDay(for: entry.date)
            if sections.last?.day == day {
                sections[sections.count - 1].terms.append(entry.term)
            } else {
                sections.append((day, [entry.term]))
            }
        }
        return sections
    }
    
    var body: some View {
        let sections = sections
        List {
            ForEach(sections, id: \.day) { section in
                let isFirst = section.day == sections.first?.day
                Section {
                    HStack {
                        Text(Self.dayFormatter.string(from: section.day))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if isFirst {
                            Button("Clear", action: onClear)
                                .buttonStyle(.plain)
                        }
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.top, isFirst ? 4 : 12)
                    .padding(.bottom, 4)
                    .listRowInsets(EdgeInsets(top: 0, leading: 25, bottom: 0, trailing: 25))
                    .listRowSeparator(.hidden)
                    ForEach(section.terms, id: \.self) { term in
                        Button {
                            onSelect(term)
                        } label: {
                            HStack {
                                Image(systemName: "magnifyingglass")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 15, height: 15)
                                    .foregroundStyle(.secondary)
                                Text(term)
                                    .font(.subheadline)
                                    .padding(.leading, 10)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 0, leading: 24, bottom: 0, trailing: 24))
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .swipeActions {
                            Button(role: .destructive) {
                                onDelete(term)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .contentMargins(.top, 0, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, 0)
    }
}

fileprivate struct SearchResetInset: View {
    private let scrollDistance: CGFloat
    private let threshold: CGFloat
    private let isQueryEmpty: Bool
    private let isRefreshing: Bool
    private let isDragging: Bool
    private let isResettingTextField: Bool
    
    private var pullTitle: String {
        isQueryEmpty ? "Pull down to show keyboard" : "Pull down to clear"
    }
    
    private var releaseTitle: String {
        isQueryEmpty && !isResettingTextField ? "Release to show keyboard" : "Release to clear"
    }
    
    private var height: CGFloat {
        max(0, min(scrollDistance, threshold))
    }
    
    private var hasReachedThreshold: Bool {
        scrollDistance > threshold
    }
    
    private var rotateCondition: Bool {
        (hasReachedThreshold && isDragging) || isRefreshing
    }
    
    var body: some View {
        HStack {
            Image(systemName: "arrow.down")
                .font(.system(size: 30, weight: .regular))
                .rotationEffect(.degrees(rotateCondition ? 180 : 0))
            
            Text(rotateCondition ? releaseTitle : pullTitle)
                .font(.system(size: 15))
                .contentTransition(.identity)
        }
        .frame(height: threshold)
        .frame(maxWidth: .infinity)
        .frame(height: height, alignment: .bottom)
        .clipped()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.15), value: hasReachedThreshold)
    }
    
    init(scrollDistance: CGFloat, threshold: CGFloat, isQueryEmpty: Bool, isRefreshing: Bool, isDragging: Bool, isResettingTextField: Bool) {
        self.scrollDistance = scrollDistance
        self.threshold = threshold
        self.isQueryEmpty = isQueryEmpty
        self.isRefreshing = isRefreshing
        self.isDragging = isDragging
        self.isResettingTextField = isResettingTextField
    }
}
