//
//  BookshelfView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import EPUBKit
import UniformTypeIdentifiers

struct BookshelfView: View {
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(UserConfig.self) private var userConfig
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var viewModel = BookshelfViewModel()
    @State private var settingsRoute: SettingsRoute?
    @State private var selectedTab = 0
    @State private var focusDictionarySearch = false
    @State private var setInitialTab = false
    @State private var fold: ShelfFold?
    @State private var isShelfVisible = false
    @State private var isSelecting = false
    @State private var dictionaryRoute = DictionaryRoute()
    @State private var sasayakiBook: BookMetadata?
    @State private var didLoadGDrive = false
    @State private var selectedBook: BookMetadata?
    @State private var skipSyncOnOpen = false
    @State private var readerWindow = ReaderWindow()
    @Binding var pendingImportURL: URL?
    @Binding var pendingRemoteImportURL: URL?
    @Binding var pendingLookup: String?
    @Binding var pendingTab: Int?
    
    var body: some View {
        TabView(selection: Binding(get: { selectedTab }, set: { newTab in
            if newTab == 1 && selectedTab == 1 {
                focusDictionarySearch.toggle()
            }
            selectedTab = newTab
        })) {
            Tab("Books", systemImage: "books.vertical", value: 0) {
                ZStack {
                    Color.clear
                        .onGeometryChange(for: ShelfGeometry.self) { proxy in
                            if #available(iOS 27.1, *), let region = proxy.reservedRegions(kind: .division).first(where: { $0.isActive && $0.frame.height > $0.frame.width }) {
                                return ShelfGeometry(width: proxy.size.width, fold: ShelfFold(width: proxy.size.width, frame: region.frame))
                            }
                            return ShelfGeometry(width: proxy.size.width, fold: nil)
                        } action: { old, new in
                            let moved = old.fold != nil && new.fold != nil && old.fold?.leading != new.fold?.leading
                            withAnimation(isShelfVisible && !moved && old.width == new.width ? .snappy : nil) {
                                fold = new.fold
                            }
                        }
                    ShelfCollectionView(
                        viewModel: viewModel,
                        fold: fold,
                        onRefresh: userConfig.enableSync && GoogleDriveAuth.shared.isAuthenticated(for: userConfig.syncProvider) ? { await viewModel.loadGoogleDriveBooks() } : nil,
                        onSelect: openBook,
                        onMatch: { sasayakiBook = $0 },
                        onSelectingChange: { selecting in
                            withAnimation {
                                isSelecting = selecting
                            }
                        }
                    )
                    .ignoresSafeArea()
                }
                .toolbar(isSelecting ? .hidden : .visible, for: .tabBar)
                .onDisappear {
                    isShelfVisible = false
                }
                .onReceive(NotificationCenter.default.publisher(for: SyncStorage.booksChangedNotification)) { _ in
                    viewModel.scheduleReload()
                }
                .onAppear {
                    isShelfVisible = true
                    viewModel.loadBooks()
                    Task {
                        if userConfig.enableSync && GoogleDriveAuth.shared.isAuthenticated(for: userConfig.syncProvider) && !didLoadGDrive {
                            await viewModel.loadGoogleDriveBooks(suppressOfflineErrors: true)
                            didLoadGDrive = true
                        }
                    }
                }
                .fileImporter(
                    isPresented: $viewModel.isImporting,
                    allowedContentTypes: [.epub],
                    allowsMultipleSelection: true,
                    onCompletion: viewModel.importBooks
                )
                .sheet(item: $sasayakiBook) { book in
                    SasayakiMatchView(book: book, viewModel: viewModel)
                }
            }
            
            Tab("Dictionary", systemImage: "character.magnify.ja", value: 1) {
                NavigationStack {
                    DictionarySearchView(
                        initialQuery: dictionaryRoute.query,
                        shouldFocus: focusDictionarySearch
                    )
                    .id(dictionaryRoute.id)
                }
            }
            
            Tab("Statistics", systemImage: "chart.bar.xaxis", value: 2) {
                StatisticsView()
            }
            
            Tab("Settings", systemImage: "gearshape", value: 3) {
                NavigationSplitView(columnVisibility: .constant(.all)) {
                    List(selection: $settingsRoute) {
                        NavigationLink(value: SettingsRoute.dictionaries) {
                            Label("Dictionaries", systemImage: "character.book.closed.ja")
                        }
                        NavigationLink(value: SettingsRoute.anki) {
                            Label("Anki", systemImage: "tray.full")
                        }
                        .badge(AnkiSyncManager.shared.issueCount)
                        .badgeProminence(.increased)
                        NavigationLink(value: SettingsRoute.appearance) {
                            Label("Appearance", systemImage: "paintpalette")
                        }
                        NavigationLink(value: SettingsRoute.advanced) {
                            Label("Advanced", systemImage: "gearshape.2")
                        }
                        
                        Section {
                            Link(destination: URL(string: "https://github.com/Manhhao/Hoshi-Reader/issues")!) {
                                Label("Report an Issue", systemImage: "exclamationmark.bubble")
                            }
                            .foregroundStyle(.tint)
                            NavigationLink(value: SettingsRoute.about) {
                                Label("About", systemImage: "info.circle")
                            }
                        }
                    }
                    .navigationTitle("Settings")
                } detail: {
                    NavigationStack {
                        switch settingsRoute {
                        case .dictionaries:
                            DictionaryView()
                        case .anki:
                            AnkiView()
                        case .appearance:
                            AppearanceView(userConfig: userConfig, showDismiss: false)
                        case .advanced:
                            AdvancedView()
                        case .about:
                            AboutView()
                        case nil:
                            EmptyView()
                        }
                    }
                    .id(settingsRoute)
                }
                .navigationSplitViewStyle(.balanced)
                .ignoresSafeArea(edges: .top)
                .onChange(of: horizontalSizeClass, initial: true) { _, sizeClass in
                    if sizeClass == .regular && settingsRoute == nil {
                        settingsRoute = .appearance
                    }
                }
            }
            .badge(AnkiSyncManager.shared.issueCount)
        }
        .onChange(of: selectedBook) { old, new in
            if let book = new {
                let presented = readerWindow.present(content: {
                    ReaderLoader(book: book, skipSyncOnOpen: skipSyncOnOpen)
                        .environment(userConfig)
                }) {
                    if selectedBook?.id == book.id {
                        selectedBook = nil
                    }
                }
                if !presented {
                    selectedBook = nil
                }
            } else if old != nil {
                viewModel.loadBooks()
                readerWindow.dismiss()
            }
        }
        .onChange(of: pendingTab) { _, tab in
            if let tab {
                selectedBook = nil
                selectedTab = tab
                pendingTab = nil
            }
        }
        .onChange(of: pendingLookup) { _, text in
            if let text {
                selectedBook = nil
                selectedTab = 1
                dictionaryRoute = DictionaryRoute(query: text)
                pendingLookup = nil
            }
        }
        .onChange(of: pendingImportURL) { _, url in
            if let url {
                if url.pathExtension == "colpkg" || url.pathExtension == "apkg" {
                    do {
                        try AnkiSyncManager.shared.importBackup(from: url)
                    } catch {
                        viewModel.errorMessage = error.localizedDescription
                        viewModel.shouldShowError = true
                    }
                    viewModel.clearInbox()
                } else {
                    Task {
                        await viewModel.importBook(result: .success(url))
                        viewModel.clearInbox()
                    }
                }
                pendingImportURL = nil
            }
        }
        .onChange(of: pendingRemoteImportURL) { _, url in
            if let url {
                viewModel.importRemoteBook(from: url)
                pendingRemoteImportURL = nil
            }
        }
        .alert("Error", isPresented: $viewModel.shouldShowError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(viewModel.errorMessage)
        }
        .alert("", isPresented: $viewModel.shouldShowSuccess) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(viewModel.successMessage)
        }
        .overlay {
            if viewModel.isSyncing {
                LoadingOverlay("Syncing...")
            }
            if viewModel.isDownloading {
                LoadingOverlay("Downloading EPUB...")
            }
            if let importBooksProgress = viewModel.importBooksProgress {
                LoadingOverlay(importBooksProgress)
            }
        }
        .onAppear {
            guard !setInitialTab else {
                return
            }
            
            selectedTab = userConfig.dictionaryTabDefault ? 1 : 0
            setInitialTab = true
        }
    }
    
    private func openBook(_ book: BookMetadata) {
        if book.epub == nil {
            viewModel.downloadBook(book) { downloaded in
                skipSyncOnOpen = GoogleDriveSyncManager.shared.errorMessage == nil
                selectedBook = downloaded
            }
        } else {
            viewModel.openTarget = nil
            skipSyncOnOpen = false
            selectedBook = book
        }
    }
}

private enum SettingsRoute: Hashable {
    case dictionaries
    case anki
    case appearance
    case advanced
    case about
}

private struct DictionaryRoute {
    let id = UUID()
    var query: String = ""
}

nonisolated private struct ShelfGeometry: Equatable {
    let width: CGFloat
    let fold: ShelfFold?
}
