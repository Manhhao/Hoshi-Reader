//
//  AudioView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import UniformTypeIdentifiers

struct AudioView: View {
    @Environment(UserConfig.self) var userConfig
    @State private var nameInput = ""
    @State private var urlInput = ""
    @State private var isImporting = false
    @State private var importedSize: String?
    
    var body: some View {
        @Bindable var userConfig = userConfig
        List {
            Section("Sources") {
                ForEach($userConfig.audioSources) { $source in
                    Toggle(isOn: $source.isEnabled) {
                        VStack(alignment: .leading) {
                            sourceName(of: source)
                                .lineLimit(1)
                            if !source.isDefault && source.url != UserConfig.localAudioSource.url {
                                Text(source.url)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .deleteDisabled(source.isDefault || source.url == UserConfig.localAudioSource.url)
                }
                .onDelete { indexSet in
                    userConfig.audioSources.remove(atOffsets: indexSet)
                }
                .onMove { source, destination in
                    userConfig.audioSources.move(fromOffsets: source, toOffset: destination)
                }
            }
            
            Section {
                TextField("Name", text: $nameInput)
                HStack {
                    TextField("URL", text: $urlInput)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button {
                        let trimmedURL = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        let trimmedName = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmedURL.isEmpty && !userConfig.audioSources.contains(where: { $0.url == trimmedURL }) {
                            userConfig.audioSources.append(AudioSource(name: trimmedName, url: trimmedURL))
                            nameInput = ""
                            urlInput = ""
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(urlInput.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty || nameInput.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty)
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Add Source")
            } footer: {
                Text("Yomitan JSON audio sources are supported")
            }
            
            Section {
                Toggle("Auto-play on Lookup", isOn: $userConfig.audioEnableAutoplay)
                Picker("Background Audio", selection: $userConfig.audioPlaybackMode) {
                    Text("Interrupt").tag(AudioPlaybackMode.interrupt)
                    Text("Lower Volume").tag(AudioPlaybackMode.duck)
                    Text("Keep Volume").tag(AudioPlaybackMode.mix)
                }
            }
            
            Section {
                Toggle("Enable", isOn: $userConfig.enableLocalAudio)
                if userConfig.enableLocalAudio {
                    VStack {
                        Toggle("Use File in Place", isOn: $userConfig.linkLocalAudio)
                        Text("References the file rather than copying it into Hoshi Reader. Long-press the file and enable **Keep Downloaded** if it's stored on iCloud.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(importedSize != nil && !userConfig.linkLocalAudio)
                    Button("Import") {
                        isImporting = true
                    }
                    if let importedSize {
                        Button(role: .destructive) {
                            deleteAudioDb()
                        } label: {
                            if userConfig.linkLocalAudio {
                                Text("Remove Reference")
                            } else {
                                Text("Delete android.db (\(importedSize))")
                            }
                        }
                    }
                }
            } header: {
                Text("Local Audio")
            } footer: {
                Text("Import a local audio database for offline dictionary audio. The local audio source is automatically added when enabled.")
            }
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [UTType(filenameExtension: "db")!]
        ) { result in
            if !userConfig.linkLocalAudio {
                importAudioDb(result: result)
            } else if let url = try? result.get() {
                LocalFileServer.shared.setLinkedAudio(url)
                calcAudioDbSize()
            }
        }
        .onAppear {
            calcAudioDbSize()
        }
        .onChange(of: userConfig.linkLocalAudio) {
            calcAudioDbSize()
        }
        .navigationTitle("Audio")
    }
    
    private let audioDbURL: URL = {
        let docs = try! BookStorage.getAppDirectory()
        return docs.appendingPathComponent(LocalFileServer.localAudioPath)
    }()
    
    private func deleteAudioDb() {
        if userConfig.linkLocalAudio {
            LocalFileServer.shared.setLinkedAudio(nil)
        } else {
            try? BookStorage.delete(at: audioDbURL)
        }
        importedSize = nil
    }
    
    private func importAudioDb(result: Result<URL, Error>) {
        guard let sourceURL = try? result.get(),
              let _ = try? BookStorage.copySecurityScopedFile(from: sourceURL, to: LocalFileServer.localAudioPath) else {
            return
        }
        var url = audioDbURL
        try? url.excludeFromBackup()
        calcAudioDbSize()
    }
    
    private func calcAudioDbSize() {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: LocalFileServer.shared.localAudioDbURL.path(percentEncoded: false)),
              let size = attributes[.size] as? Int64 else {
            importedSize = nil
            return
        }
        importedSize = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
    
    private func sourceName(of source: AudioSource) -> Text {
        source.name == "Default" ? Text("Default") : Text(source.name)
    }
}
