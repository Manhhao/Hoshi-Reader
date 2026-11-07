//
//  AnkiSyncManager.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import Foundation

@Observable
@MainActor
final class AnkiSyncManager {
    static let shared = AnkiSyncManager(directory: try! BookStorage.getAppDirectory(), account: loadAccount())
    
    static let pendingLifetime: TimeInterval = 7 * 24 * 60 * 60
    static let mediaBatchSize = 25
    
    private static let updateInterval: TimeInterval = 5 * 60
    private static let loginCheckInterval: TimeInterval = 30 * 60
    private static let accountKey = "ankiSyncAccount"
    
    private(set) var account: AnkiSyncAccount? {
        didSet {
            if account != oldValue {
                saveAccount()
            }
        }
    }
    private(set) var isExpired = false
    private(set) var isUpdating = false
    private(set) var isUploading = false
    private(set) var errorMessage: String?
    var notesState: NotesState?
    var queuedMedia = 0
    
    var issueCount: Int {
        isExpired ? 1 : 0
    }
    
    let notesURL: URL
    let pendingURL: URL
    let mediaDirectory: URL
    
    @ObservationIgnored var db: OpaquePointer?
    @ObservationIgnored var pending: [AnkiPendingNote] = []
    @ObservationIgnored var uploadedMedia: Set<String> = []
    @ObservationIgnored private var client: AnkiSyncClient?
    @ObservationIgnored private var lastUpdateCheck = Date.distantPast
    @ObservationIgnored private var lastLoginCheck = Date.distantPast
    
    init(directory: URL, account: AnkiSyncAccount?) {
        notesURL = directory.appendingPathComponent("anki_notes.sqlite")
        pendingURL = directory.appendingPathComponent("anki_sync_pending.json")
        mediaDirectory = directory.appendingPathComponent("anki_media_queue")
        
        try? FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: Self.temporaryURL(for: notesURL))
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("anki_words.json"))
        openNotes()
        loadPending()
        queuedMedia = mediaFiles.count
        setAccount(account)
    }
    
    func login(endpoint: URL, username: String, password: String) async throws {
        let client = AnkiSyncClient(endpoint: endpoint)
        try await client.login(username: username, password: password)
        
        if account?.username != username || account?.endpoint != endpoint {
            clearMedia()
        }
        setAccount(AnkiSyncAccount(endpoint: endpoint, currentEndpoint: client.endpoint, username: username, hkey: client.hkey))
        errorMessage = nil
    }
    
    func logout() {
        clearMedia()
        setAccount(nil)
    }
    
    func update(force: Bool = false) async {
        guard let client, !isExpired, !isUpdating, force || Date().timeIntervalSince(lastUpdateCheck) >= Self.updateInterval else {
            return
        }
        isUpdating = true
        defer { isUpdating = false }
        lastUpdateCheck = Date()
        
        do {
            try await updateNotes(client: client)
            prunePending()
            errorMessage = nil
        } catch {
            handle(error)
        }
        account?.currentEndpoint = client.endpoint
    }
    
    func checkLogin(force: Bool = false) async {
        guard let client, force || Date().timeIntervalSince(lastLoginCheck) >= Self.loginCheckInterval else {
            return
        }
        lastLoginCheck = Date()
        
        do {
            _ = try await client.mediaBegin()
            isExpired = false
        } catch {
            handle(error)
        }
    }
    
    func flushMedia(first: [String] = []) async {
        guard let client, !isExpired, !isUploading else {
            return
        }
        isUploading = true
        defer { isUploading = false }
        
        do {
            try await uploadMedia(client: client, first: first)
        } catch {
            handle(error)
        }
        queuedMedia = mediaFiles.count
    }
    
    private func setAccount(_ account: AnkiSyncAccount?) {
        self.account = account
        client = account.map { AnkiSyncClient(endpoint: $0.currentEndpoint, hkey: $0.hkey) }
        isExpired = false
        lastUpdateCheck = .distantPast
        lastLoginCheck = .distantPast
    }
    
    private func saveAccount() {
        if let account, let data = try? JSONEncoder().encode(account) {
            TokenStorage.save(String(decoding: data, as: UTF8.self), for: Self.accountKey)
        } else {
            TokenStorage.delete(Self.accountKey)
        }
    }
    
    private static func loadAccount() -> AnkiSyncAccount? {
        TokenStorage.get(accountKey).flatMap { try? JSONDecoder().decode(AnkiSyncAccount.self, from: Data($0.utf8)) }
    }
    
    private func handle(_ error: Error) {
        if error as? AnkiSyncError == .authFailed {
            isExpired = true
        }
        errorMessage = error.localizedDescription
    }
}
