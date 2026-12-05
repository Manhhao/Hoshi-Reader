//
//  HoshiReader.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import UIKit
import WebKit

@main
struct HoshiReaderApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var userConfig = UserConfig.shared
    @State private var pendingImportURL: URL?
    @State private var pendingRemoteImportURL: URL?
    @State private var pendingLookup: String?
    @State private var pendingTab: Int?
    @State private var didFinishLaunch = BookStorage.migrationsComplete
    private var shortcutHandler = ShortcutHandler.shared
    
    private func startup() async {
        TokenStorage.clearOldKeys()
        await Task.detached(priority: .userInitiated) {
        }.value
        didFinishLaunch = true
        _ = DictionaryManager.shared
        _ = TtuDriveHandler.shared
        _ = GoogleDriveSyncManager.shared
        WebViewPreloader.shared.warmup()
    }
    
    var body: some Scene {
        WindowGroup {
            Group {
                if didFinishLaunch {
                    BookshelfView(
                        pendingImportURL: $pendingImportURL,
                        pendingRemoteImportURL: $pendingRemoteImportURL,
                        pendingLookup: $pendingLookup,
                        pendingTab: $pendingTab
                    )
                } else {
                    LaunchView()
                }
            }
            .environment(userConfig)
            .modifier(SyncAttachAlert(active: didFinishLaunch && scenePhase == .active))
            .preferredColorScheme(userConfig.theme == .custom ? userConfig.uiTheme.colorScheme : (userConfig.theme == .sepia && userConfig.sepiaInvertInDark ? nil : userConfig.theme.colorScheme))
            .task {
                await startup()
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                switch phase {
                case .active:
                    GoogleDriveSyncManager.shared.start()
                    LocalFileServer.shared.endBackgroundTask()
                    Task { @MainActor in
                        LocalFileServer.shared.setAudioServer(enabled: userConfig.enableLocalAudio)
                        if AnkiManager.shared.useAnkiConnect {
                            await AnkiManager.shared.pingAnkiConnect()
                        }
                    }
                    if userConfig.autoUpdateDictionaries {
                        DictionaryManager.shared.autoUpdateDictionaries()
                    }
                    if !AnkiManager.shared.useAnkiConnect {
                        Task {
                            await AnkiSyncManager.shared.checkLogin()
                            await AnkiSyncManager.shared.flushMedia()
                            await AnkiSyncManager.shared.update()
                        }
                    }
                case .background:
                    Task {
                        await GoogleDriveSyncManager.shared.pause()
                    }
                    LocalFileServer.shared.startBackgroundTask()
                default:
                    break
                }
            }
            .onChange(of: userConfig.enableLocalAudio) { _, _ in
                LocalFileServer.shared.setAudioServer(enabled: userConfig.enableLocalAudio)
            }
            .onOpenURL { url in
                handleURL(url)
            }
            .onChange(of: shortcutHandler.pendingType, initial: true) { _, type in
                switch type {
                case "de.manhhao.hoshi.books":
                    pendingTab = 0
                case "de.manhhao.hoshi.dictionary":
                    pendingLookup = ""
                default:
                    break
                }
                shortcutHandler.pendingType = nil
            }
        }
    }
    
    private func handleURL(_ url: URL) {
        if url.scheme == "hoshi" {
            if url.host == "ankiFetch" {
                AnkiManager.shared.fetch()
            } else if url.host == "ankiSuccess" {
                LocalFileServer.shared.clearMedia()
                let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                if let expression = queryItems.first(where: { $0.name == "expression" })?.value,
                   let deck = queryItems.first(where: { $0.name == "deck" })?.value,
                   let noteType = queryItems.first(where: { $0.name == "type" })?.value {
                    AnkiManager.shared.noteAdded(word: expression, deck: deck, noteType: noteType)
                }
            } else if url.host == "search" {
                let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                pendingLookup = components?.queryItems?.first(where: { $0.name == "text" })?.value ?? ""
            } else if url.host == "open", let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                      let urlString = components.queryItems?.first(where: { $0.name == "url" })?.value,
                      let remoteURL = URL(string: urlString) {
                pendingRemoteImportURL = remoteURL
            }
        } else if url.isFileURL {
            pendingImportURL = url
        }
    }
}

@Observable
class ShortcutHandler {
    static let shared = ShortcutHandler()
    var pendingType: String?
    func handle(_ shortcutItem: UIApplicationShortcutItem) {
        pendingType = shortcutItem.type
    }
}

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = ShortcutSceneDelegate.self
        return config
    }
}

class ShortcutSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let shortcutItem = connectionOptions.shortcutItem {
            ShortcutHandler.shared.handle(shortcutItem)
        }
    }
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        ShortcutHandler.shared.handle(shortcutItem)
        completionHandler(true)
    }
}

class WebViewPreloader {
    static let shared = WebViewPreloader()
    private var dummy: WKWebView?
    func warmup() {
        DispatchQueue.main.async {
            self.dummy = WKWebView(frame: .zero)
            self.dummy?.loadHTMLString("", baseURL: nil)
        }
    }
    
    func close() {
        guard dummy != nil else {
            return
        }
        DispatchQueue.main.async {
            self.dummy = nil
        }
    }
}

struct LaunchView: View {
    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()
            ProgressView()
        }
    }
}
