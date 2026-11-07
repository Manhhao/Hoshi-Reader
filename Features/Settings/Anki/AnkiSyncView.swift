//
//  AnkiSyncView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import UniformTypeIdentifiers

struct AnkiSyncView: View {
    @State private var ankiManager = AnkiManager.shared
    @State private var syncManager = AnkiSyncManager.shared
    @State private var password = ""
    @State private var isLoggingIn = false
    @State private var loginError: String?
    @State private var isImporting = false
    @State private var importError: String?
    @State private var confirmLogout = false
    @FocusState private var focusedField: Field?
    
    private enum Field {
        case endpoint
        case username
        case password
    }
    
    private var isLoggedIn: Bool {
        syncManager.account != nil && !syncManager.isExpired
    }
    
    var body: some View {
        List {
            if let account = syncManager.account, !syncManager.isExpired {
                accountSection(account)
            } else {
                loginSection
            }
            
            if syncManager.account == nil {
                backupSection
            }
            
            if let notesState = syncManager.notesState {
                notesSection(notesState)
            }
            
            if isLoggedIn {
                mediaSection
            }
            
            if syncManager.account != nil {
                Section {
                    Button(role: .destructive) {
                        if syncManager.queuedMedia > 0 {
                            confirmLogout = true
                        } else {
                            syncManager.logout()
                        }
                    } label: {
                        Text("Log Out", tableName: "Dictionaries")
                    }
                }
            }
        }
        .navigationTitle(String(localized: "Collection", table: "Dictionaries"))
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: ["colpkg", "apkg"].map { UTType(filenameExtension: $0)! }
        ) { result in
            if case .success(let url) = result {
                do {
                    try syncManager.importBackup(from: url)
                    importError = nil
                } catch {
                    importError = error.localizedDescription
                }
            }
        }
        .alert(String(localized: "Log Out?", table: "Dictionaries"), isPresented: $confirmLogout) {
            Button(role: .destructive) {
                syncManager.logout()
            } label: {
                Text("Log Out", tableName: "Dictionaries")
            }
            Button(role: .cancel) {
            } label: {
                Text("Cancel", tableName: "Dictionaries")
            }
        } message: {
            Text("\(syncManager.queuedMedia) media files haven't been uploaded yet and will be discarded.", tableName: "Dictionaries")
        }
    }
    
    private func accountSection(_ account: AnkiSyncAccount) -> some View {
        Section {
            LabeledContent {
                Text(verbatim: account.username)
            } label: {
                Text("Account", tableName: "Dictionaries")
            }
            LabeledContent {
                Text(verbatim: account.endpoint.host() ?? "")
            } label: {
                Text("Server", tableName: "Dictionaries")
            }
        } header: {
            Text("Sync Server", tableName: "Dictionaries")
        } footer: {
            if let errorMessage = syncManager.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
        }
    }
    
    private var loginSection: some View {
        Section {
            if syncManager.isExpired {
                Label {
                    Text("Login expired. Log in again.", tableName: "Dictionaries")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .foregroundStyle(.red)
            }
            
            TextField(text: $ankiManager.syncEndpoint, prompt: Text("Server URL", tableName: "Dictionaries")) {
                Text("Server", tableName: "Dictionaries")
            }
            .keyboardType(.URL)
            .textContentType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focusedField, equals: .endpoint)
            .submitLabel(.next)
            .onSubmit { focusedField = .username }
            
            TextField(text: $ankiManager.syncUsername, prompt: Text("Username", tableName: "Dictionaries")) {
                Text("Username", tableName: "Dictionaries")
            }
            .keyboardType(.emailAddress)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focusedField, equals: .username)
            .submitLabel(.next)
            .onSubmit { focusedField = .password }
            
            SecureField(text: $password, prompt: Text("Password", tableName: "Dictionaries")) {
                Text("Password", tableName: "Dictionaries")
            }
            .textContentType(.password)
            .focused($focusedField, equals: .password)
            .submitLabel(.go)
            .onSubmit(login)
            
            Button(action: login) {
                HStack {
                    Text("Log In", tableName: "Dictionaries")
                    Spacer()
                    if isLoggingIn {
                        ProgressView()
                    }
                }
            }
            .disabled(!canLogin)
        } header: {
            Text("Sync Server", tableName: "Dictionaries")
        } footer: {
            if let loginError {
                Label(loginError, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
        }
    }
    
    private var backupSection: some View {
        Section {
            Button {
                isImporting = true
            } label: {
                Text("Import Backup", tableName: "Dictionaries")
            }
        } header: {
            Text("Backup", tableName: "Dictionaries")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let importError {
                    Label(importError, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
                Text("Importing a .colpkg backup from Anki will allow Hoshi Reader to check for duplicates without a sync server. It's recommended to do this periodically to reduce drift.", tableName: "Dictionaries")
            }
        }
    }
    
    private func notesSection(_ notesState: AnkiSyncManager.NotesState) -> some View {
        Section {
            LabeledContent {
                Text(syncManager.noteCount, format: .number)
            } label: {
                Text("Total", tableName: "Dictionaries")
            }
            LabeledContent {
                Text(notesState.updated, format: .relative(presentation: .named))
            } label: {
                Text("Last Updated", tableName: "Dictionaries")
            }
            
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
            
            if isLoggedIn {
                Button {
                    Task { await syncManager.update(force: true) }
                } label: {
                    HStack {
                        Text("Update Now", tableName: "Dictionaries")
                        Spacer()
                        if syncManager.isUpdating {
                            ProgressView()
                        }
                    }
                }
                .disabled(syncManager.isUpdating)
            }
        } header: {
            Text("Notes", tableName: "Dictionaries")
        }
    }
    
    private var mediaSection: some View {
        Section {
            Toggle(isOn: $ankiManager.uploadMedia) {
                Text("Upload Media", tableName: "Dictionaries")
            }
            .onChange(of: ankiManager.uploadMedia) { _, _ in ankiManager.save() }
            
            if ankiManager.uploadMedia || syncManager.queuedMedia > 0 {
                LabeledContent {
                    Text(syncManager.queuedMedia, format: .number)
                } label: {
                    Text("Waiting to Upload", tableName: "Dictionaries")
                }
                
                Button {
                    Task { await syncManager.flushMedia() }
                } label: {
                    HStack {
                        Text("Upload Now", tableName: "Dictionaries")
                        Spacer()
                        if syncManager.isUploading {
                            ProgressView()
                        }
                    }
                }
                .disabled(syncManager.isUploading || syncManager.queuedMedia == 0)
            }
        } header: {
            Text("Media", tableName: "Dictionaries")
        }
    }
    
    private var serverURL: URL? {
        URL(string: ankiManager.syncEndpoint.trimmingCharacters(in: .whitespaces)).flatMap { $0.host() == nil ? nil : $0 }
    }
    
    private var canLogin: Bool {
        !isLoggingIn && serverURL != nil && !ankiManager.syncUsername.isEmpty && !password.isEmpty
    }
    
    private func login() {
        guard canLogin, let serverURL else {
            return
        }
        focusedField = nil
        isLoggingIn = true
        loginError = nil
        
        Task {
            do {
                try await syncManager.login(endpoint: serverURL, username: ankiManager.syncUsername, password: password)
                password = ""
                ankiManager.save()
            } catch AnkiSyncError.authFailed {
                loginError = String(localized: "Invalid username or password.", table: "Dictionaries")
            } catch {
                loginError = error.localizedDescription
            }
            isLoggingIn = false
            await syncManager.flushMedia()
            await syncManager.update(force: true)
        }
    }
}
