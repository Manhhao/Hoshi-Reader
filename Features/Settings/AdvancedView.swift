//
//  AdvancedView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI

struct AdvancedView: View {
    var body: some View {
        List {
            Section {
                NavigationLink {
                    AudioView()
                } label: {
                    Label("Audio", systemImage: "speaker.wave.2")
                }
                
                NavigationLink {
                    SasayakiSettingsView()
                } label: {
                    Label("Sasayaki (Audiobooks)", systemImage: "waveform")
                }
            }
            
            Section {
                NavigationLink {
                    SyncView()
                } label: {
                    Label("Syncing", systemImage: "cloud")
                }
                
                NavigationLink {
                    AnkiConnectView()
                } label: {
                    Label("AnkiConnect", systemImage: "app.connected.to.app.below.fill")
                }
            }
            
            Section {
                NavigationLink {
                    BackupView()
                } label: {
                    Label("Backup", systemImage: "externaldrive")
                }
            }
            
        }
        .navigationTitle("Advanced")
    }
}
