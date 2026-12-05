//
//  AnkiConnectView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import UniformTypeIdentifiers

struct AnkiConnectView: View {
    @State private var ankiManager = AnkiManager.shared
    
    var body: some View {
        List {
            Section {
                Toggle(isOn: $ankiManager.useAnkiConnect) {
                    Text("Use AnkiConnect", tableName: "Dictionaries")
                }
                .onChange(of: ankiManager.useAnkiConnect) { _, _ in ankiManager.save() }
            } footer: {
                Text("Replaces AnkiMobile callbacks with AnkiConnect requests. This requires running AnkiConnect on a separate device and is not needed if you want to mine cards to AnkiMobile.", tableName: "Dictionaries")
            }
            if ankiManager.useAnkiConnect {
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        TextField(text: Binding(
                            get: { ankiManager.ankiConnectConfig?.url ?? "" },
                            set: { ankiManager.ankiConnectConfig?.url = $0 }
                        ), prompt: Text("Server URL", tableName: "Dictionaries")) {
                            Text("Server URL", tableName: "Dictionaries")
                        }
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { ankiManager.save() }
                    }
                    SecureField(text: Binding(
                        get: { ankiManager.ankiConnectConfig?.apiKey ?? "" },
                        set: { ankiManager.ankiConnectConfig?.apiKey = $0 }
                    ), prompt: Text("API Key (optional)", tableName: "Dictionaries")) {
                        Text("API Key (optional)", tableName: "Dictionaries")
                    }
                    .onSubmit { ankiManager.save() }
                    Button {
                        Task { await ankiManager.pingAnkiConnect() }
                    } label: {
                        Text("Connect", tableName: "Dictionaries")
                    }
                    if ankiManager.isLocalNetworkDenied {
                        Button {
                            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                        } label: {
                            Text("Open Settings", tableName: "Dictionaries")
                        }
                    }
                } header: {
                    Text("Connection", tableName: "Dictionaries")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Status: \(connectionStatus)", tableName: "Dictionaries")
                        if let error = ankiManager.ankiConnectError {
                            Text(verbatim: error)
                                .foregroundStyle(.red)
                        }
                    }
                }
            }
            
            if ankiManager.useAnkiConnect && !ankiManager.availableDecks.isEmpty {
                Section {
                    Toggle(isOn: Binding(
                        get: { ankiManager.ankiConnectConfig?.forceSync ?? false },
                        set: { value in
                            ankiManager.ankiConnectConfig?.forceSync = value
                            ankiManager.save()
                        }
                    )) {
                        Text("Force Sync on Adding Card", tableName: "Dictionaries")
                    }
                } header: {
                    Text("Settings", tableName: "Dictionaries")
                }
            }
        }
        .navigationTitle(String(localized: "AnkiConnect", table: "Dictionaries"))
    }
    
    private var connectionStatus: String {
        if ankiManager.isConnected {
            String(localized: "Connected", table: "Dictionaries")
        } else {
            String(localized: "Not connected", table: "Dictionaries")
        }
    }
}
