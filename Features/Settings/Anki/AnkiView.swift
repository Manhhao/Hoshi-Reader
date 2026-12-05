//
//  AnkiView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI

struct AnkiView: View {
    @State private var ankiManager = AnkiManager.shared
    @State private var dictionaryManager = DictionaryManager.shared
    @State private var syncManager = AnkiSyncManager.shared
    @State private var ankiQueue = AnkiQueue.shared
    @State private var confirmFetch = false
    
    private let maxFormats = 3
    
    var body: some View {
        List {
            Section {
                if ankiManager.useAnkiConnect && !ankiManager.isConnected {
                    Button {
                        Task { await ankiManager.pingAnkiConnect() }
                    } label: {
                        Text("Connect", tableName: "Dictionaries")
                    }
                } else {
                    Button {
                        confirmFetch = true
                    } label: {
                        if ankiManager.useAnkiConnect {
                            Text("Fetch decks and models from Anki", tableName: "Dictionaries")
                        } else {
                            Text("Fetch decks and models from AnkiMobile", tableName: "Dictionaries")
                        }
                    }
                }
                NavigationLink {
                    AnkiConnectView()
                } label: {
                    LabeledContent {
                        if ankiManager.useAnkiConnect {
                            Text(ankiConnectReachabilityStatus)
                        }
                    } label: {
                        Text("AnkiConnect", tableName: "Dictionaries")
                    }
                }
            } footer: {
                if ankiManager.availableDecks.isEmpty {
                    Text("AnkiMobile or an AnkiConnect instance is required to mine words.", tableName: "Dictionaries")
                }
            }
            
            if !ankiManager.useAnkiConnect && ankiManager.isConnected {
                Section {
                    NavigationLink {
                        AnkiSyncView()
                    } label: {
                        LabeledContent {
                            Text(collectionStatus)
                        } label: {
                            Text("Collection", tableName: "Dictionaries")
                        }
                    }
                } footer: {
                    Text("Import a backup of your collection or log in to a sync server to enable Hoshi Reader to check for duplicates. Connecting to a sync server will keep the collection up to date automatically and also enables mining media in glossaries.", tableName: "Dictionaries")
                }
            }
            
            if !ankiQueue.notes.isEmpty {
                Section {
                    NavigationLink {
                        AnkiQueueView()
                    } label: {
                        LabeledContent {
                            Text(ankiQueue.notes.count, format: .number)
                        } label: {
                            Text("Waiting to Send", tableName: "Dictionaries")
                        }
                    }
                }
            }
            
            if !ankiManager.availableDecks.isEmpty {
                Section {
                    ForEach(ankiManager.cardFormats) { cardFormat in
                        NavigationLink {
                            AnkiCardFormatView(formatId: cardFormat.id)
                        } label: {
                            Label {
                                Text(verbatim: cardFormat.name)
                            } icon: {
                                AnkiCardFormatIcon(icon: cardFormat.icon)
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { ankiManager.cardFormats[$0].id }
                        for id in ids {
                            ankiManager.deleteCardFormat(id: id)
                        }
                    }
                    .deleteDisabled(ankiManager.cardFormats.count <= 1)
                    
                    Button {
                        ankiManager.addCardFormat()
                    } label: {
                        Text("Add Format", tableName: "Dictionaries")
                    }
                    .disabled(ankiManager.cardFormats.count >= maxFormats)
                } header: {
                    Text("Formats", tableName: "Dictionaries")
                }
                
                Section {
                    Picker(selection: Binding(
                        get: { ankiManager.ankiConnectConfig?.duplicateScope ?? .collection },
                        set: { value in
                            ankiManager.ankiConnectConfig?.duplicateScope = value
                            ankiManager.save()
                        }
                    )) {
                        Text("Collection", tableName: "Dictionaries").tag(DuplicateScope.collection)
                        Text("Deck", tableName: "Dictionaries").tag(DuplicateScope.deck)
                        Text("Deck Root", tableName: "Dictionaries").tag(DuplicateScope.deckroot)
                    } label: {
                        Text("Duplicate Scope", tableName: "Dictionaries")
                    }
                    
                    Toggle(isOn: Binding(
                        get: { ankiManager.ankiConnectConfig?.checkAllModels ?? false },
                        set: { value in
                            ankiManager.ankiConnectConfig?.checkAllModels = value
                            ankiManager.save()
                        }
                    )) {
                        Text("Check All Models", tableName: "Dictionaries")
                    }
                    
                    Toggle(isOn: $ankiManager.allowDupes) {
                        Text("Allow Adding Duplicates", tableName: "Dictionaries")
                    }
                    .onChange(of: ankiManager.allowDupes) { _, _ in ankiManager.save() }
                    
                    Toggle(isOn: $ankiManager.disableShowNotes) {
                        Text("Disable Show Notes Button", tableName: "Dictionaries")
                    }
                    .onChange(of: ankiManager.disableShowNotes) { _, _ in ankiManager.save() }
                } header: {
                    Text("Duplicates", tableName: "Dictionaries")
                }
                
                Section {
                    NavigationLink {
                        AnkiAdvancedView()
                    } label: {
                        Text("Advanced", tableName: "Dictionaries")
                    }
                }
            }
        }
        .navigationTitle(String(localized: "Anki", table: "Dictionaries"))
        .onDisappear { ankiManager.save() }
        .alert(String(localized: "Fetch from Anki?", table: "Dictionaries"), isPresented: $confirmFetch) {
            Button {
                if ankiManager.useAnkiConnect {
                    Task { await ankiManager.fetchAnkiConnect() }
                } else {
                    ankiManager.requestInfo()
                }
            } label: {
                Text("OK", tableName: "Dictionaries")
            }
            Button(role: .cancel) {
            } label: {
                Text("Cancel", tableName: "Dictionaries")
            }
        } message: {
            Text("This will clear your current mappings.", tableName: "Dictionaries")
        }
        .alert(String(localized: "Error", table: "Dictionaries"), isPresented: .init(
            get: { ankiManager.errorMessage != nil },
            set: { if !$0 { ankiManager.errorMessage = nil } }
        )) {
            Button {
                ankiManager.errorMessage = nil
            } label: {
                Text("OK", tableName: "Dictionaries")
            }
        } message: {
            Text(verbatim: ankiManager.errorMessage ?? "")
        }
    }
    
    private var collectionStatus: String {
        if let account = syncManager.account {
            account.endpoint.host() ?? ""
        } else if syncManager.notesState != nil {
            String(localized: "Backup", table: "Dictionaries")
        } else {
            String(localized: "None", table: "Dictionaries")
        }
    }
    
    private var ankiConnectReachabilityStatus: String {
        if ankiManager.isAnkiConnectReachable {
            String(localized: "Connected", table: "Dictionaries")
        } else {
            String(localized: "Not Connected", table: "Dictionaries")
        }
    }
}

struct AnkiCardFormatIcon: View {
    let icon: String
    
    var body: some View {
        if icon.hasSuffix(".small") {
            Image(systemName: String(icon.dropLast(".small".count)))
                .imageScale(.small)
        } else {
            Image(systemName: icon)
        }
    }
}
