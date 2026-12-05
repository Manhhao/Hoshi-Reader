//
//  AnkiQueue.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import Foundation

@Observable
@MainActor
class AnkiQueue {
    static let shared = AnkiQueue(directory: try! BookStorage.getAppDirectory())
    
    private static let fileName = "anki_note_queue.json"
    
    private(set) var notes: [AnkiQueuedNote]
    var isSending = false
    
    private let directory: URL
    
    init(directory: URL) {
        self.directory = directory
        notes = BookStorage.load([AnkiQueuedNote].self, from: directory.appendingPathComponent(Self.fileName)) ?? []
    }
    
    func add(_ note: AnkiQueuedNote) {
        notes.append(note)
        save()
    }
    
    func remove(_ note: AnkiQueuedNote) {
        notes.removeAll { $0.pending == note.pending }
        save()
    }
    
    func setError(_ message: String, for note: AnkiQueuedNote) {
        guard let index = notes.firstIndex(where: { $0.pending == note.pending }) else {
            return
        }
        notes[index].lastError = message
        save()
    }
    
    private func save() {
        try? BookStorage.save(notes, inside: directory, as: Self.fileName)
    }
}
