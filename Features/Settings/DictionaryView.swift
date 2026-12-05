//
//  DictionaryView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import UniformTypeIdentifiers
import SwiftUI

struct DictionaryView: View {
    @Environment(UserConfig.self) private var userConfig
    @State private var dictionaryManager = DictionaryManager.shared
    @State private var isImporting = false
    @State private var showCSSEditor = false
    @State private var showDownloadConfirmation = false
    @State private var showUpdateConfirmation = false
    @State private var selectedType: DictionaryType = .term
    @State private var isDownloadingKanjiFont = false
    @State private var showFontDownloadConfirmation = false
    
    private var dictionaries: [DictionaryInfo] {
        switch selectedType {
        case .term: return dictionaryManager.termDictionaries
        case .frequency: return dictionaryManager.frequencyDictionaries
        case .pitch: return dictionaryManager.pitchDictionaries
        case .kanji: return dictionaryManager.kanjiDictionaries
        }
    }
    
    private var lastUpdate: String {
        guard let date = UserDefaults.standard.object(forKey: "lastDictionaryUpdate") as? Date else {
            return String(localized: "Never", table: "Dictionaries")
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
    
    private func dictionaryUpdateIntervalText(_ interval: DictionaryUpdateInterval) -> Text {
        switch interval {
        case .daily:
            Text("Daily", tableName: "Dictionaries")
        case .weekly:
            Text("Weekly", tableName: "Dictionaries")
        case .monthly:
            Text("Monthly", tableName: "Dictionaries")
        }
    }
    
    var body: some View {
        List {
            Section {
                Button {
                    showDownloadConfirmation = true
                } label: {
                    Text("Download Recommended Dictionaries", tableName: "Dictionaries")
                }
                .disabled(dictionaryManager.isImporting)
                .alert(String(localized: "Download Dictionaries", table: "Dictionaries"), isPresented: $showDownloadConfirmation) {
                    Button {
                        dictionaryManager.importRecommendedDictionaries()
                    } label: {
                        Text("Download", tableName: "Dictionaries")
                    }
                    Button(role: .cancel) {
                    } label: {
                        Text("Cancel", tableName: "Dictionaries")
                    }
                } message: {
                    Text("This will download the latest version of the following dictionaries (33 MB):\nJMdict (Term)\nJMnedict (Term)\nJiten (Frequency)", tableName: "Dictionaries")
                }
            } footer: {
                Text("Yomitan term, frequency and pitch dictionaries (.zip) are supported", tableName: "Dictionaries")
            }
            
            if !dictionaryManager.kanjiDictionaries.isEmpty {
                Section {
                    Button {
                        showFontDownloadConfirmation = true
                    } label: {
                        Text("Download Stroke Order Font", tableName: "Dictionaries")
                    }
                    .disabled(isDownloadingKanjiFont || FontManager.shared.hasKanjiStrokeOrderFont)
                    .alert(String(localized: "Download Font", table: "Dictionaries"), isPresented: $showFontDownloadConfirmation) {
                        Button {
                            downloadKanjiStrokeOrderFont()
                        } label: {
                            Text("Download", tableName: "Dictionaries")
                        }
                        Button(role: .cancel) {
                        } label: {
                            Text("Cancel", tableName: "Dictionaries")
                        }
                    } message: {
                        Text("This will download and automatically import the kanji stroke order font (17 MB)", tableName: "Dictionaries")
                    }
                }
            }
            
            if (dictionaryManager.updatableDictionaries.count > 0) {
                Section {
                    Toggle(isOn: Bindable(userConfig).autoUpdateDictionaries) {
                        Text("Update Automatically", tableName: "Dictionaries")
                    }
                    if userConfig.autoUpdateDictionaries {
                        Picker(selection: Bindable(userConfig).dictionaryUpdateInterval) {
                            ForEach(DictionaryUpdateInterval.allCases, id: \.self) { interval in
                                dictionaryUpdateIntervalText(interval).tag(interval)
                            }
                        } label: {
                            Text("Interval", tableName: "Dictionaries")
                        }
                    }
                    LabeledContent {
                        Text(verbatim: lastUpdate)
                    } label: {
                        Text("Last Update", tableName: "Dictionaries")
                    }
                    Button {
                        showUpdateConfirmation = true
                    } label: {
                        Text("Update", tableName: "Dictionaries")
                    }
                    .alert(String(localized: "Update Dictionaries", table: "Dictionaries"), isPresented: $showUpdateConfirmation) {
                        Button {
                            dictionaryManager.updateDictionaries()
                        } label: {
                            Text("Update", tableName: "Dictionaries")
                        }
                        Button(role: .cancel) {
                        } label: {
                            Text("Cancel", tableName: "Dictionaries")
                        }
                    } message: {
                        Text("This will check for and install updates for these dictionaries:\n\(dictionaryManager.updatableDictionaries.map(\.0.index.title).joined(separator: "\n"))", tableName: "Dictionaries")
                    }
                } header: {
                    Text("Updates", tableName: "Dictionaries")
                }
            }
            
            Section {
                Toggle(isOn: Bindable(userConfig).dictionaryTabDefault) {
                    Text("Default to Dictionary Tab", tableName: "Dictionaries")
                }
                NavigationLink {
                    DictionarySettingsView()
                } label: {
                    Text("Settings", tableName: "Dictionaries")
                }
            }
            
            Section {
                ForEach(dictionaries) { dict in
                    Toggle(isOn: Binding(
                        get: { dict.isEnabled },
                        set: { dictionaryManager.toggleDictionary(id: dict.id, enabled: $0, type: selectedType) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: dict.index.title)
                            Text(verbatim: dict.index.revision)
                                .lineLimit(1)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onMove { from, to in
                    dictionaryManager.moveDictionary(from: from, to: to, type: selectedType)
                }
                .onDelete { indexSet in
                    dictionaryManager.deleteDictionary(indexSet: indexSet, type: selectedType)
                }
            } header: {
                Picker(selection: $selectedType) {
                    Text("Term", tableName: "Dictionaries").tag(DictionaryType.term)
                    Text("Frequency", tableName: "Dictionaries").tag(DictionaryType.frequency)
                    Text("Pitch", tableName: "Dictionaries").tag(DictionaryType.pitch)
                    Text("Kanji", tableName: "Dictionaries").tag(DictionaryType.kanji)
                } label: {
                    Text("Type", tableName: "Dictionaries")
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .padding(.bottom, 12)
            }
        }
        .sheet(isPresented: $showCSSEditor) {
            DictionaryDetailSettingView()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showCSSEditor = true
                } label: {
                    Image(systemName: "curlybraces")
                }
                .disabled(dictionaryManager.isImporting || dictionaryManager.isUpdating)
            }
            
            if #available(iOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isImporting = true
                } label: {
                    Image(systemName: "plus")
                }
                .fileImporter(
                    isPresented: $isImporting,
                    allowedContentTypes: [.zip],
                    allowsMultipleSelection: true,
                    onCompletion: { result in
                        if case .success(let urls) = result {
                            dictionaryManager.importDictionary(from: urls)
                        }
                    }
                )
                .disabled(dictionaryManager.isImporting || dictionaryManager.isUpdating)
            }
        }
        .overlay {
            if dictionaryManager.isImporting || dictionaryManager.isUpdating {
                LoadingOverlay(dictionaryManager.currentImport)
            } else if isDownloadingKanjiFont {
                LoadingOverlay(String(localized: "Downloading Stroke Order Font", table: "Dictionaries"))
            }
        }
        .navigationTitle(String(localized: "Dictionaries", table: "Dictionaries"))
        .alert(String(localized: "Error", table: "Dictionaries"), isPresented: $dictionaryManager.shouldShowError) {
            Button(role: .cancel) {
            } label: {
                Text("OK", tableName: "Dictionaries")
            }
        } message: {
            Text(verbatim: dictionaryManager.errorMessage)
        }
    }
    
    private func downloadKanjiStrokeOrderFont() {
        isDownloadingKanjiFont = true
        Task {
            let success = await FontManager.downloadKanjiStrokeOrderFont()
            isDownloadingKanjiFont = false
            if !success {
                dictionaryManager.errorMessage = String(localized: "Failed to download the stroke order font", table: "Dictionaries")
                dictionaryManager.shouldShowError = true
            }
        }
    }
}

struct DictionarySettingsView: View {
    @Environment(UserConfig.self) private var userConfig
    
    private var enabledFrequencyDictionaries: [DictionaryInfo] {
        DictionaryManager.shared.frequencyDictionaries.filter(\.isEnabled)
    }
    
    var body: some View {
        List {
            Section {
                Toggle(isOn: Bindable(userConfig).scanNonJapaneseText) {
                    Text("Scan Non-Japanese Text", tableName: "Dictionaries")
                }
                HStack {
                    Text("Max Results", tableName: "Dictionaries")
                    Spacer()
                    Text(verbatim: "\(userConfig.maxResults)")
                        .fontWeight(.semibold)
                    Stepper(value: Bindable(userConfig).maxResults, in: 1...50) {
                        Text("Max Results", tableName: "Dictionaries")
                    }
                    .labelsHidden()
                }
                HStack {
                    Text("Scan Length", tableName: "Dictionaries")
                    Spacer()
                    Text(verbatim: "\(userConfig.scanLength)")
                        .fontWeight(.semibold)
                    Stepper(value: Bindable(userConfig).scanLength, in: 1...64) {
                        Text("Scan Length", tableName: "Dictionaries")
                    }
                    .labelsHidden()
                }
                Picker(selection: Bindable(userConfig).frequencySortOrder) {
                    ForEach(FrequencySortOrder.allCases, id: \.self) { order in
                        frequencySortOrderText(order).tag(order)
                    }
                } label: {
                    Text("Frequency Sorting", tableName: "Dictionaries")
                }
                if userConfig.frequencySortOrder.usesDictionary && !enabledFrequencyDictionaries.isEmpty {
                    Picker(selection: Bindable(userConfig).frequencySortDictionary) {
                        ForEach(enabledFrequencyDictionaries) { dictionary in
                            Text(verbatim: dictionary.index.title).tag(dictionary.index.title)
                        }
                    } label: {
                        Text("Frequency Dictionary", tableName: "Dictionaries")
                    }
                }
            } header: {
                Text("Lookup", tableName: "Dictionaries")
            }
            
            Section {
                HStack {
                    Text("Text Size", tableName: "Dictionaries")
                    Spacer()
                    Text(verbatim: "\(userConfig.searchTextSize)")
                        .fontWeight(.semibold)
                    Stepper(value: Bindable(userConfig).searchTextSize, in: 12...48) {
                        Text("Text Size", tableName: "Dictionaries")
                    }
                    .labelsHidden()
                }
            } header: {
                Text("Search Text", tableName: "Dictionaries")
            }
            
            Section {
                Picker(selection: Bindable(userConfig).collapseMode) {
                    ForEach(CollapseMode.allCases, id: \.self) { m in
                        collapseModeText(m).tag(m)
                    }
                } label: {
                    Text("Mode", tableName: "Dictionaries")
                }
                if userConfig.collapseMode != .expandAll {
                    Toggle(isOn: Bindable(userConfig).expandFirstDictionary) {
                        Text("Expand First Dictionary", tableName: "Dictionaries")
                    }
                }
                if userConfig.collapseMode == .custom {
                    NavigationLink {
                        CollapsedDictionariesView()
                    } label: {
                        Text("Configure", tableName: "Dictionaries")
                    }
                }
            } header: {
                Text("Collapse Dictionaries", tableName: "Dictionaries")
            }
            
            Section {
                VStack {
                    Toggle(isOn: Bindable(userConfig).twoColumnLayout) {
                        Text("Two-Column Layout", tableName: "Dictionaries")
                    }
                    Text("Arranges glossaries in two columns. Only recommended when used with full-width or on larger screens.", tableName: "Dictionaries")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if userConfig.twoColumnLayout {
                    VStack {
                        HStack {
                            Text("Minimum Width", tableName: "Dictionaries")
                            Spacer()
                            (userConfig.twoColumnMinWidth == 300 ? Text("Off") : Text(verbatim: "\(userConfig.twoColumnMinWidth)"))
                                .fontWeight(.semibold)
                        }
                        Slider(value: .init(
                            get: { Double(userConfig.twoColumnMinWidth) },
                            set: { userConfig.twoColumnMinWidth = Int($0) }
                        ), in: 300...600, step: 10)
                    }
                }
                Toggle(isOn: Bindable(userConfig).compactGlossaries) {
                    Text("Compact Glossaries", tableName: "Dictionaries")
                }
                Toggle(isOn: Bindable(userConfig).showExpressionTags) {
                    Text("Show Expression Tags", tableName: "Dictionaries")
                }
                Toggle(isOn: Bindable(userConfig).harmonicFrequency) {
                    Text("Harmonic Frequency", tableName: "Dictionaries")
                }
                Toggle(isOn: Bindable(userConfig).deduplicatePitchAccents) {
                    Text("Deduplicate Pitch Accents", tableName: "Dictionaries")
                }
                Toggle(isOn: Bindable(userConfig).compactPitchAccents) {
                    Text("Compact Pitch Accents", tableName: "Dictionaries")
                }
            } header: {
                Text("Behaviour", tableName: "Dictionaries")
            }
        }
        .navigationTitle(String(localized: "Settings", table: "Dictionaries"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: userConfig.frequencySortOrder) {
            if userConfig.frequencySortOrder.usesDictionary,
               !enabledFrequencyDictionaries.contains(where: { $0.index.title == userConfig.frequencySortDictionary }) {
                userConfig.frequencySortDictionary = enabledFrequencyDictionaries.first?.index.title ?? ""
            }
        }
    }
    
    private func frequencySortOrderText(_ order: FrequencySortOrder) -> Text {
        switch order {
        case .auto: Text("Auto", tableName: "Dictionaries")
        case .ascending: Text("Ascending", tableName: "Dictionaries")
        case .descending: Text("Descending", tableName: "Dictionaries")
        case .disabled: Text("Disabled", tableName: "Dictionaries")
        }
    }
    
    private func collapseModeText(_ mode: CollapseMode) -> Text {
        switch mode {
        case .expandAll:
            Text("Expand All", tableName: "Dictionaries")
        case .collapseAll:
            Text("Collapse All", tableName: "Dictionaries")
        case .custom:
            Text("Custom", tableName: "Dictionaries")
        }
    }
}

struct CollapsedDictionariesView: View {
    @State private var dictionaryManager = DictionaryManager.shared
    
    var body: some View {
        List {
            ForEach(dictionaryManager.termDictionaries) { dict in
                HStack {
                    Image(systemName: dictionaryManager.collapsedDictionaries.contains(dict.index.title) ? "chevron.right" : "chevron.down")
                        .foregroundStyle(dictionaryManager.collapsedDictionaries.contains(dict.index.title) ? .secondary : .primary)
                        .frame(width: 16)
                    Text(verbatim: dict.index.title)
                    Spacer()
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    dictionaryManager.toggleCollapsedDictionary(title: dict.index.title)
                }
            }
        }
        .navigationTitle(String(localized: "Collapse Dictionaries", table: "Dictionaries"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DictionaryDetailSettingView: View {
    @Environment(UserConfig.self) var userConfig
    @Environment(\.dismiss) private var dismiss
    @State private var customCSS: String = ""
    
    var body: some View {
        NavigationStack {
            CSSEditorView(text: $customCSS)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .background(Color(.secondarySystemBackground).ignoresSafeArea())
                .navigationTitle(String(localized: "Custom CSS", table: "Dictionaries"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(role: .destructive) {
                            customCSS = ""
                        } label: {
                            Text("Reset", tableName: "Dictionaries")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                    }
                }
        }
        .onAppear {
            customCSS = userConfig.customCSS
        }
        .onDisappear {
            userConfig.customCSS = customCSS
        }
    }
}
