//
//  AnkiQueueView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI

struct AnkiQueueView: View {
    @State private var ankiManager = AnkiManager.shared
    @State private var ankiQueue = AnkiQueue.shared
    
    var body: some View {
        List {
            Section {
                ForEach(ankiQueue.notes, id: \.pending.added) { note in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: note.pending.word)
                        if let lastError = note.lastError {
                            Text(verbatim: lastError)
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else {
                            Text(note.pending.added, format: .dateTime.month().day().hour().minute())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    let notes = offsets.map { ankiQueue.notes[$0] }
                    for note in notes {
                        ankiManager.removeQueued(note)
                    }
                }
                .deleteDisabled(ankiQueue.isSending)
            }
            
            if !ankiQueue.notes.isEmpty {
                Section {
                    Button {
                        Task { await ankiManager.pingAnkiConnect() }
                    } label: {
                        HStack {
                            Text("Send Now", tableName: "Dictionaries")
                            Spacer()
                            if ankiQueue.isSending {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(ankiQueue.isSending)
                }
            }
        }
        .overlay {
            if ankiQueue.notes.isEmpty {
                ContentUnavailableView(String(localized: "No Queued Cards", table: "Dictionaries"), systemImage: "tray")
            }
        }
        .navigationTitle(String(localized: "Queued Cards", table: "Dictionaries"))
    }
}
