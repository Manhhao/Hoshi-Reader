//
//  AnkiSyncManager+Notes.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import Foundation
import SQLite3
import ZIPFoundation

extension AnkiSyncManager {
    enum NotesSource: String {
        case sync
        case backup
    }
    
    struct NotesState {
        let source: NotesSource
        let mod: Int64
        let scm: Int64
        let usn: Int
        let updated: Date
    }
    
    private static let mediaTags = #/(?si)<\b(?:img|audio|video|object|source)\b(?:[^>]|"[^"]+?"|'[^']+?')+?\b(?:src|data)\b=(?:"([^"]+?)"[^>]*>|'([^']+?)'[^>]*>|([^ >]+?)(?: [^>]*>|>))/#
        .matchingSemantics(.unicodeScalar)
    private static let htmlTags = #/(?si)(<!--.*?-->)|(<style.*?>.*?</style>)|(<script.*?>.*?</script>)|(<.*?>)/#
        .matchingSemantics(.unicodeScalar)
    
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    
    private static let schema = """
        CREATE TABLE state (source TEXT NOT NULL, mod INTEGER NOT NULL, scm INTEGER NOT NULL, usn INTEGER NOT NULL, updated INTEGER NOT NULL);
        CREATE TABLE notetypes (id INTEGER PRIMARY KEY, name TEXT NOT NULL);
        CREATE TABLE decks (id INTEGER PRIMARY KEY, name TEXT NOT NULL);
        CREATE TABLE notes (id INTEGER PRIMARY KEY, mid INTEGER NOT NULL, key TEXT NOT NULL);
        CREATE INDEX notes_key ON notes (key, mid);
        CREATE TABLE cards (id INTEGER PRIMARY KEY, nid INTEGER NOT NULL, did INTEGER NOT NULL, odid INTEGER NOT NULL);
        CREATE INDEX cards_nid ON cards (nid);
        """
    
    var noteCount: Int {
        var count = 0
        query("SELECT COUNT(*) FROM notes") { count = Int(sqlite3_column_int64($0, 0)) }
        return count
    }
    
    func updateNotes(client: AnkiSyncClient) async throws {
        let meta = try await client.meta()
        guard meta.cont else {
            throw AnkiSyncError.message(meta.msg)
        }
        guard let notesState, notesState.source == .sync, notesState.scm == meta.scm, meta.usn >= notesState.usn else {
            try await downloadNotes(client: client)
            return
        }
        guard meta.mod != notesState.mod else {
            return
        }
        
        apply(try await client.pull(minUsn: notesState.usn), meta: meta)
    }
    
    func importBackup(from url: URL) throws {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        
        try FileManager.default.unzipItem(at: url, to: tempDir)
        
        let collection = tempDir.appendingPathComponent("collection.anki21b")
        guard FileManager.default.fileExists(atPath: collection.path(percentEncoded: false)) else {
            throw AnkiSyncError.legacyBackup
        }
        
        let dbFile = tempDir.appendingPathComponent("collection.db")
        try AnkiSyncClient.decompress(from: collection, to: dbFile)
        try replaceNotes(with: dbFile, source: .backup)
        prunePending()
    }
    
    func isDuplicate(word: String, noteType: String, deck: String, scope: DuplicateScope, checkAllModels: Bool) -> Bool {
        !duplicates(word: word, noteType: noteType, deck: deck, scope: scope, checkAllModels: checkAllModels).isEmpty
            || pending.contains { Self.matches($0, word: word, noteType: noteType, deck: deck, scope: scope, checkAllModels: checkAllModels) }
    }
    
    func duplicates(word: String, noteType: String, deck: String, scope: DuplicateScope, checkAllModels: Bool) -> [Int64] {
        let key = Self.wordKey(word)
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        
        var candidates: [Int64] = []
        if checkAllModels {
            query("SELECT id FROM notes WHERE key = ?", key) { candidates.append(sqlite3_column_int64($0, 0)) }
        } else {
            guard let mid = noteTypeId(noteType) else {
                return []
            }
            query("SELECT id FROM notes WHERE key = ? AND mid = ?", key, mid) { candidates.append(sqlite3_column_int64($0, 0)) }
        }
        guard scope != .collection, !candidates.isEmpty else {
            return candidates
        }
        
        let deckIds = deckIds(deck: deck, scope: scope)
        return candidates.filter { nid in
            var found = false
            query("SELECT did, odid FROM cards WHERE nid = ?", nid) { stmt in
                let odid = sqlite3_column_int64(stmt, 1)
                found = found || deckIds.contains(odid != 0 ? odid : sqlite3_column_int64(stmt, 0))
            }
            return found
        }
    }
    
    func noteAdded(word: String, noteType: String, deck: String) {
        pending.append(AnkiPendingNote(word: word, noteType: noteType, deck: deck, added: Date()))
        savePending()
    }
    
    func prunePending() {
        pending.removeAll { note in
            Date().timeIntervalSince(note.added) > Self.pendingLifetime
                || !duplicates(word: note.word, noteType: note.noteType, deck: note.deck, scope: .collection, checkAllModels: false).isEmpty
        }
        savePending()
    }
    
    static func buildNotes(from collection: URL, to url: URL, source: NotesSource) throws {
        try? FileManager.default.removeItem(at: url)
        
        var src: OpaquePointer?
        sqlite3_open_v2(collection.path(percentEncoded: false), &src, SQLITE_OPEN_READWRITE, nil)
        sqlite3_exec(src, "PRAGMA journal_mode=OFF", nil, nil, nil)
        defer { sqlite3_close(src) }
        
        var dst: OpaquePointer?
        sqlite3_open_v2(url.path(percentEncoded: false), &dst, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        defer { sqlite3_close(dst) }
        sqlite3_exec(dst, "PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF; BEGIN;", nil, nil, nil)
        sqlite3_exec(dst, schema, nil, nil, nil)
        
        copyRows(from: src, "SELECT '\(source.rawValue)', mod, scm, usn, CAST(strftime('%s', 'now') AS INTEGER) FROM col", to: dst, "INSERT INTO state VALUES (?, ?, ?, ?, ?)")
        copyRows(from: src, "SELECT id, name FROM notetypes", to: dst, "INSERT INTO notetypes VALUES (?, ?)")
        copyRows(from: src, "SELECT id, replace(name, char(31), '::') FROM decks", to: dst, "INSERT INTO decks VALUES (?, ?)")
        copyRows(from: src, "SELECT id, nid, did, odid FROM cards", to: dst, "INSERT INTO cards VALUES (?, ?, ?, ?)")
        
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(src, "SELECT id, mid, flds FROM notes", -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        var insert: OpaquePointer?
        sqlite3_prepare_v2(dst, "INSERT INTO notes VALUES (?, ?, ?)", -1, &insert, nil)
        defer { sqlite3_finalize(insert) }
        
        while sqlite3_step(stmt) == SQLITE_ROW {
            sqlite3_bind_int64(insert, 1, sqlite3_column_int64(stmt, 0))
            sqlite3_bind_int64(insert, 2, sqlite3_column_int64(stmt, 1))
            sqlite3_bind_text(insert, 3, firstFieldKey(String(cString: sqlite3_column_text(stmt, 2))), -1, Self.sqliteTransient)
            sqlite3_step(insert)
            sqlite3_reset(insert)
        }
        
        guard sqlite3_exec(dst, "COMMIT", nil, nil, nil) == SQLITE_OK else {
            throw AnkiSyncError.message(String(cString: sqlite3_errmsg(dst)))
        }
    }
    
    static func firstFieldKey(_ fields: String) -> String {
        stripTags(String(fields.prefix { $0 != "\u{1f}" }))
    }
    
    static func stripTags(_ html: String) -> String {
        guard html.contains("<") else {
            return html
        }
        return html
            .replacing(mediaTags) { " " + ($0.1 ?? $0.2 ?? $0.3 ?? "") + " " }
            .replacing(htmlTags, with: "")
    }
    
    static func wordKey(_ word: String) -> String {
        word.precomposedStringWithCanonicalMapping
    }
    
    func openNotes() {
        guard FileManager.default.fileExists(atPath: notesURL.path(percentEncoded: false)) else {
            db = nil
            notesState = nil
            return
        }
        sqlite3_open_v2(notesURL.path(percentEncoded: false), &db, SQLITE_OPEN_READWRITE, nil)
        loadNotesState()
    }
    
    func loadPending() {
        guard let data = try? Data(contentsOf: pendingURL),
              let notes = try? JSONDecoder().decode([AnkiPendingNote].self, from: data) else {
            return
        }
        pending = notes
    }
    
    static func temporaryURL(for url: URL) -> URL {
        url.appendingPathExtension("new")
    }
    
    private func downloadNotes(client: AnkiSyncClient) async throws {
        let file = Self.temporaryURL(for: notesURL).appendingPathExtension("download")
        defer { try? FileManager.default.removeItem(at: file) }
        
        try await client.download(to: file)
        try replaceNotes(with: file, source: .sync)
    }
    
    private func replaceNotes(with collection: URL, source: NotesSource) throws {
        let temp = Self.temporaryURL(for: notesURL)
        try Self.buildNotes(from: collection, to: temp, source: source)
        
        sqlite3_close(db)
        rename(temp.path(percentEncoded: false), notesURL.path(percentEncoded: false))
        openNotes()
    }
    
    private func apply(_ pull: AnkiSyncPull, meta: AnkiSyncMeta) {
        sqlite3_exec(db, "BEGIN", nil, nil, nil)
        
        for id in pull.graves.cards {
            execute("DELETE FROM cards WHERE id = ?", id)
        }
        for id in pull.graves.notes {
            execute("DELETE FROM notes WHERE id = ?", id)
            execute("DELETE FROM cards WHERE nid = ?", id)
        }
        for id in pull.graves.decks {
            execute("DELETE FROM decks WHERE id = ?", id)
        }
        
        for noteType in pull.noteTypes {
            execute("INSERT OR REPLACE INTO notetypes VALUES (?, ?)", noteType.id, noteType.name)
        }
        for deck in pull.decks {
            execute("INSERT OR REPLACE INTO decks VALUES (?, ?)", deck.id, deck.name)
        }
        for note in pull.notes {
            execute("INSERT OR REPLACE INTO notes VALUES (?, ?, ?)", note.id, note.mid, Self.firstFieldKey(note.fields))
        }
        for card in pull.cards {
            execute("INSERT OR REPLACE INTO cards VALUES (?, ?, ?, ?)", card.id, card.nid, card.did, card.odid)
        }
        
        execute("UPDATE state SET mod = ?, scm = ?, usn = ?, updated = ?", meta.mod, meta.scm, meta.usn, Int64(Date().timeIntervalSince1970))
        sqlite3_exec(db, "COMMIT", nil, nil, nil)
        loadNotesState()
    }
    
    private func loadNotesState() {
        query("SELECT source, mod, scm, usn, updated FROM state") { stmt in
            notesState = NotesState(
                source: NotesSource(rawValue: String(cString: sqlite3_column_text(stmt, 0)))!,
                mod: sqlite3_column_int64(stmt, 1),
                scm: sqlite3_column_int64(stmt, 2),
                usn: Int(sqlite3_column_int64(stmt, 3)),
                updated: Date(timeIntervalSince1970: Double(sqlite3_column_int64(stmt, 4)))
            )
        }
    }
    
    private func savePending() {
        try? JSONEncoder().encode(pending).write(to: pendingURL)
    }
    
    private func noteTypeId(_ name: String) -> Int64? {
        var id: Int64?
        query("SELECT id, name FROM notetypes") { stmt in
            if String(cString: sqlite3_column_text(stmt, 1)).caseInsensitiveCompare(name) == .orderedSame {
                id = sqlite3_column_int64(stmt, 0)
            }
        }
        return id
    }
    
    private func deckIds(deck: String, scope: DuplicateScope) -> Set<Int64> {
        var ids = Set<Int64>()
        query("SELECT id, name FROM decks") { stmt in
            if Self.deckMatches(String(cString: sqlite3_column_text(stmt, 1)), deck: deck, scope: scope) {
                ids.insert(sqlite3_column_int64(stmt, 0))
            }
        }
        return ids
    }
    
    private static func matches(_ note: AnkiPendingNote, word: String, noteType: String, deck: String, scope: DuplicateScope, checkAllModels: Bool) -> Bool {
        wordKey(note.word) == wordKey(word)
            && (checkAllModels || note.noteType.caseInsensitiveCompare(noteType) == .orderedSame)
            && (scope == .collection || deckMatches(note.deck, deck: deck, scope: scope))
    }
    
    private static func deckMatches(_ name: String, deck: String, scope: DuplicateScope) -> Bool {
        guard scope == .deckroot else {
            return name.caseInsensitiveCompare(deck) == .orderedSame
        }
        let root = deck.split(separator: "::", maxSplits: 1).first.map(String.init) ?? deck
        return name.caseInsensitiveCompare(root) == .orderedSame || name.lowercased().hasPrefix(root.lowercased() + "::")
    }
    
    private func execute(_ sql: String, _ values: Any...) {
        run(sql, values) { _ in }
    }
    
    private func query(_ sql: String, _ values: Any..., row: (OpaquePointer?) -> Void) {
        run(sql, values, row: row)
    }
    
    private func run(_ sql: String, _ values: [Any], row: (OpaquePointer?) -> Void) {
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        
        for (index, value) in values.enumerated() {
            switch value {
            case let value as Int64:
                sqlite3_bind_int64(stmt, Int32(index + 1), value)
            case let value as Int:
                sqlite3_bind_int64(stmt, Int32(index + 1), Int64(value))
            default:
                sqlite3_bind_text(stmt, Int32(index + 1), value as? String, -1, Self.sqliteTransient)
            }
        }
        while sqlite3_step(stmt) == SQLITE_ROW {
            row(stmt)
        }
    }
    
    private static func copyRows(from src: OpaquePointer?, _ select: String, to dst: OpaquePointer?, _ insert: String) {
        var read: OpaquePointer?
        sqlite3_prepare_v2(src, select, -1, &read, nil)
        defer { sqlite3_finalize(read) }
        var write: OpaquePointer?
        sqlite3_prepare_v2(dst, insert, -1, &write, nil)
        defer { sqlite3_finalize(write) }
        
        while sqlite3_step(read) == SQLITE_ROW {
            for column in 0..<sqlite3_column_count(read) {
                sqlite3_bind_value(write, column + 1, sqlite3_column_value(read, column))
            }
            sqlite3_step(write)
            sqlite3_reset(write)
        }
    }
}
