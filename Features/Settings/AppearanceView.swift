//
//  AppearanceView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import UniformTypeIdentifiers

struct AppearanceView: View {
    let userConfig: UserConfig
    let showDismiss: Bool
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        @Bindable var userConfig = userConfig
        NavigationStack {
            List {
                Section("Theme") {
                    Picker("Appearance", selection: $userConfig.theme) {
                        ForEach(Themes.allCases, id: \.self) { mode in
                            textForTheme(mode).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    if userConfig.theme == .system {
                        Toggle("Use Sepia as Light Theme", isOn: $userConfig.systemLightSepia)
                    }
                    if userConfig.theme == .sepia {
                        Toggle("Invert in System Dark Theme", isOn: $userConfig.sepiaInvertInDark)
                    }
                    if userConfig.theme == .custom {
                        Picker("Interface", selection: $userConfig.uiTheme) {
                            Text("System").tag(Themes.system)
                            Text("Light").tag(Themes.light)
                            Text("Dark").tag(Themes.dark)
                        }
                        ColorPicker("Background Color", selection: $userConfig.customBackgroundColor, supportsOpacity: false)
                        ColorPicker("Text Color", selection: $userConfig.customTextColor)
                        ColorPicker("Info Color", selection: $userConfig.customInfoColor)
                    }
                }
                
                Section("Text") {
                    HStack {
                        Text("Text Orientation")
                        Spacer()
                        Picker("", selection: $userConfig.verticalWriting) {
                            Text("縦").tag(true)
                            Text("横").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 100)
                    }
                    
                    NavigationLink {
                        FontList(userConfig: userConfig)
                            .containerBackground(.clear, for: .navigation)
                            .toolbar { dismissButton }
                    } label: {
                        LabeledContent("Font", value: userConfig.selectedFont)
                    }
                    
                    VStack {
                        HStack {
                            Text("Font Size")
                            Spacer()
                            Text("\(userConfig.fontSize)")
                                .fontWeight(.semibold)
                        }
                        SteppedSlider(value: $userConfig.fontSize, in: 16...40)
                    }
                    
                    VStack {
                        HStack {
                            Text("Hide Furigana")
                            Spacer()
                        }
                        Picker("", selection: $userConfig.furiganaMode) {
                            Text("Off").tag(FuriganaMode.off)
                            Text("Dimmed").tag(FuriganaMode.dimmed)
                            Text("Toggle").tag(FuriganaMode.toggle)
                            Text("Hidden").tag(FuriganaMode.hidden)
                        }
                        .pickerStyle(.segmented)
                    }
                    
                    Toggle("Justify Text", isOn: $userConfig.justifyText)
                    
                    NavigationLink {
                        List {
                            Section {
                                Toggle("Enable", isOn: $userConfig.layoutAdvanced)
                                if userConfig.layoutAdvanced {
                                    VStack {
                                        HStack {
                                            Text("Line Height")
                                            Spacer()
                                            Text("\(userConfig.lineHeight, specifier: "%.2f")")
                                                .fontWeight(.semibold)
                                        }
                                        Slider(value: $userConfig.lineHeight, in: 1.0...2.5, step: 0.05)
                                    }
                                    VStack {
                                        HStack {
                                            Text("Character Spacing")
                                            Spacer()
                                            Text("\(Int(userConfig.characterSpacing))%")
                                                .fontWeight(.semibold)
                                        }
                                        Slider(value: $userConfig.characterSpacing, in: -10...10, step: 1)
                                    }
                                    VStack {
                                        HStack {
                                            Text("Paragraph Spacing")
                                            Spacer()
                                            Text("\(userConfig.paragraphSpacing, specifier: "%.1f")em")
                                                .fontWeight(.semibold)
                                        }
                                        Slider(value: $userConfig.paragraphSpacing, in: 0...3, step: 0.1)
                                    }
                                }
                            }
                        }
                        .navigationTitle("Advanced")
                        .containerBackground(.clear, for: .navigation)
                        .toolbar { dismissButton }
                    } label: {
                        LabeledContent("Advanced") {
                            userConfig.layoutAdvanced ? Text("On") : Text("Off")
                        }
                    }
                }
                
                Section("Layout") {
                    HStack {
                        Text("Mode")
                        Spacer()
                        Picker("", selection: $userConfig.continuousMode) {
                            Text("Paginated").tag(false)
                            Text("Continuous").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 180)
                    }
                    
                    if userConfig.continuousMode {
                        VStack {
                            HStack {
                                Text("Chapter Swipe Distance")
                                Spacer()
                                Text("\(userConfig.chapterSwipeDistance)")
                                    .fontWeight(.semibold)
                            }
                            Slider(value: .init(
                                get: { Double(userConfig.chapterSwipeDistance) },
                                set: { userConfig.chapterSwipeDistance = Int($0) }
                            ), in: 10...60, step: 5)
                        }
                    } else {
                        if UIDevice.current.userInterfaceIdiom == .pad {
                            Toggle("Two-Page Spread", isOn: $userConfig.readerSpread)
                        }
                        
                        Toggle("Page Turn Animation", isOn: $userConfig.pageTurnAnimation)
                            .disabled(userConfig.paragraphMode)
                        
                        if userConfig.pageTurnAnimation && !userConfig.paragraphMode {
                            Picker("Style", selection: $userConfig.pageTurnStyle) {
                                Text("Curl").tag(PageTurnStyle.curl)
                                Text("Card").tag(PageTurnStyle.card)
                            }
                        }
                        
                        NavigationLink {
                            List {
                                Section {
                                    Toggle("Enable", isOn: $userConfig.paragraphMode)
                                    
                                    if userConfig.paragraphMode {
                                        VStack {
                                            HStack {
                                                Text("Max Sentences per Page")
                                                Spacer()
                                                Text(userConfig.maxSentencesPerPage == 0 ? "Off" : "\(userConfig.maxSentencesPerPage)")
                                                    .fontWeight(.semibold)
                                            }
                                            Slider(value: .init(
                                                get: { Double(userConfig.maxSentencesPerPage) },
                                                set: { userConfig.maxSentencesPerPage = Int($0) }
                                            ), in: 0...10, step: 1)
                                        }
                                        
                                        if userConfig.maxSentencesPerPage > 0 {
                                            Toggle("Split up Dialogue", isOn: $userConfig.splitDialogue)
                                        }
                                        
                                        Toggle("Center Text", isOn: $userConfig.centerText)
                                        
                                        Toggle("Animation", isOn: $userConfig.textAnimation)
                                        
                                        if userConfig.textAnimation {
                                            VStack {
                                                HStack {
                                                    Text("Text Speed")
                                                    Spacer()
                                                    Text("\(userConfig.textSpeed)/s")
                                                        .fontWeight(.semibold)
                                                }
                                                Slider(value: .init(
                                                    get: { Double(userConfig.textSpeed) },
                                                    set: { userConfig.textSpeed = Int($0) }
                                                ), in: 25...100, step: 5)
                                            }
                                        }
                                    }
                                }
                            }
                            .navigationTitle("Paragraph Mode")
                            .containerBackground(.clear, for: .navigation)
                            .toolbar { dismissButton }
                        } label: {
                            LabeledContent("Paragraph Mode") {
                                userConfig.paragraphMode ? Text("On") : Text("Off")
                            }
                        }
                    }
                    
                    VStack {
                        HStack {
                            Text("Horizontal Padding")
                            Spacer()
                            Text("\(userConfig.horizontalPadding)%")
                                .fontWeight(.semibold)
                        }
                        SteppedSlider(value: $userConfig.horizontalPadding, in: 0...50)
                    }
                    
                    VStack {
                        HStack {
                            Text("Vertical Padding")
                            Spacer()
                            Text("\(userConfig.verticalPadding)%")
                                .fontWeight(.semibold)
                        }
                        SteppedSlider(value: $userConfig.verticalPadding, in: 0...50)
                    }
                    
                    Toggle("Avoid Page Break", isOn: $userConfig.avoidPageBreak)
                    
                    Toggle("Blur Images", isOn: $userConfig.blurImages)
                }
                
                Section("Progress & Info") {
                    Toggle("Show Title", isOn: $userConfig.readerShowTitle)
                    
                    Toggle("Show Progress", isOn: $userConfig.readerShowProgress)
                    Toggle("Show Chapter Progress", isOn: $userConfig.readerShowChapterProgress)
                    
                    if userConfig.readerShowProgress || userConfig.readerShowChapterProgress {
                        VStack {
                            HStack {
                                Text("Count")
                                Spacer()
                            }
                            Picker("", selection: $userConfig.readerProgressCount) {
                                Text("Off").tag(ProgressCount.off)
                                Text("Characters").tag(ProgressCount.characters)
                                Text("Pages").tag(ProgressCount.pages)
                            }
                            .pickerStyle(.segmented)
                        }
                        Toggle("Show Percentage", isOn: $userConfig.readerShowPercentage)
                        
                        VStack {
                            Toggle("Always Show Progress", isOn: $userConfig.readerAlwaysShowProgress)
                            Text("Shows progress even when the UI is hidden.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        HStack {
                            Text("Progress Position")
                            Spacer()
                            Picker("", selection: $userConfig.readerShowProgressTop) {
                                Text("Top").tag(true)
                                Text("Bottom").tag(false)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 120)
                        }
                    }
                    
                    Toggle("Show Statistics Toggle", isOn: $userConfig.readerShowStatisticsToggle)
                    Toggle("Show Reading Speed", isOn: $userConfig.readerShowReadingSpeed)
                    Toggle("Show Reading Time", isOn: $userConfig.readerShowReadingTime)
                    
                    if userConfig.enableSasayaki {
                        Toggle("Show Sasayaki Toggle", isOn: $userConfig.readerShowSasayakiToggle)
                    }
                }
                
                Section {
                    NavigationLink("Popup") {
                        List {
                            Section {
                                VStack {
                                    HStack {
                                        Text("Width")
                                        Spacer()
                                        Text("\(userConfig.popupWidth)")
                                            .fontWeight(.semibold)
                                    }
                                    Slider(value: .init(
                                        get: { Double(userConfig.popupWidth) },
                                        set: { userConfig.popupWidth = Int($0) }
                                    ), in: 100...700, step: 10)
                                    
                                    HStack {
                                        Text("Height")
                                        Spacer()
                                        Text("\(userConfig.popupHeight)")
                                            .fontWeight(.semibold)
                                    }
                                    Slider(value: .init(
                                        get: { Double(userConfig.popupHeight) },
                                        set: { userConfig.popupHeight = Int($0) }
                                    ), in: 100...800, step: 10)
                                    
                                    HStack {
                                        Text("Scale")
                                        Spacer()
                                        Text("\(userConfig.popupScale, specifier: "%.2f")")
                                            .fontWeight(.semibold)
                                    }
                                    Slider(value: Bindable(userConfig).popupScale, in: 0.8...1.5, step: 0.05)
                                }
                                
                                Toggle("Full-width", isOn: Bindable(userConfig).popupFullWidth)
                                
                                Toggle(isOn: Bindable(userConfig).twoColumnLayout) {
                                    Text("Two-Column Layout", tableName: "Dictionaries")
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
                                
                                Toggle("Show Action Bar", isOn: Bindable(userConfig).popupActionBar)
                                
                                Toggle("Disable Transparency", isOn: Bindable(userConfig).popupDisableTransparency)
                                
                                Toggle("Swipe to Dismiss", isOn: Bindable(userConfig).popupSwipeToDismiss)
                                if userConfig.popupSwipeToDismiss {
                                    VStack {
                                        HStack {
                                            Text("Swipe Threshold")
                                            Spacer()
                                            Text("\(userConfig.popupSwipeThreshold)")
                                                .fontWeight(.semibold)
                                        }
                                        Slider(value: .init(
                                            get: { Double(userConfig.popupSwipeThreshold) },
                                            set: { userConfig.popupSwipeThreshold = Int($0) }
                                        ), in: 20...80, step: 5)
                                    }
                                }
                            }
                        }
                        .navigationTitle("Popup")
                        .containerBackground(.clear, for: .navigation)
                        .toolbar { dismissButton }
                    }
                }
            }
            .navigationTitle("Appearance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { dismissButton }
        }
    }
    
    @ToolbarContentBuilder
    private var dismissButton: some ToolbarContent {
        if showDismiss {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
            }
        }
    }
    
    private func textForTheme(_ theme: Themes) -> Text {
        switch theme {
        case .system:
            Text("System")
        case .light:
            Text("Light")
        case .dark:
            Text("Dark")
        case .sepia:
            Text("Sepia")
        case .custom:
            Text("Custom")
        }
    }
}

struct FontList: View {
    let userConfig: UserConfig
    @State private var importedFonts: [String] = []
    @State private var downloadingFont: String?
    @State private var isImportingFont = false
    
    var body: some View {
        List {
            Section {
                ForEach(FontManager.defaultFonts + FontManager.downloadableFonts, id: \.self) { font in
                    row(font)
                }
            }
            
            Section {
                ForEach(importedFonts, id: \.self) { font in
                    row(font)
                }
                .onDelete { offsets in
                    for font in offsets.map({ importedFonts[$0] }) {
                        try? FontManager.shared.deleteFont(name: font)
                        if userConfig.selectedFont == font {
                            userConfig.selectedFont = FontManager.defaultFonts[0]
                        }
                    }
                    reloadFonts()
                }
                
                Button("Import Font") {
                    isImportingFont = true
                }
            }
        }
        .navigationTitle("Font")
        .fileImporter(isPresented: $isImportingFont, allowedContentTypes: [.font]) { result in
            if case .success(let url) = result {
                FontManager.shared.importFont(from: url)
                reloadFonts()
            }
        }
        .onAppear(perform: reloadFonts)
    }
    
    private func row(_ font: String) -> some View {
        Button {
            select(font)
        } label: {
            HStack {
                Text(font)
                Spacer()
                if downloadingFont == font {
                    ProgressView()
                } else if userConfig.selectedFont == font {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                } else if FontManager.downloadableFonts.contains(font) && !FontManager.shared.hasDownloadedFont(name: font) {
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .disabled(downloadingFont != nil)
    }
    
    private func select(_ font: String) {
        guard FontManager.downloadableFonts.contains(font),
              !FontManager.shared.hasDownloadedFont(name: font) else {
            userConfig.selectedFont = font
            return
        }
        
        downloadingFont = font
        Task {
            if await FontManager.downloadFont(font) {
                userConfig.selectedFont = font
            }
            downloadingFont = nil
        }
    }
    
    private func reloadFonts() {
        importedFonts = (try? FontManager.shared.storedFonts())?.map { $0.deletingPathExtension().lastPathComponent } ?? []
    }
}

struct SteppedSlider: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    
    init(value: Binding<Int>, in range: ClosedRange<Int>) {
        _value = value
        self.range = range
    }
    
    var body: some View {
        HStack {
            Button {
                value = max(value - 1, range.lowerBound)
            } label: {
                Image(systemName: "minus")
            }
            
            Slider(value: .init(
                get: { Double(value) },
                set: { value = Int($0) }
            ), in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
            
            Button {
                value = min(value + 1, range.upperBound)
            } label: {
                Image(systemName: "plus")
            }
        }
        .buttonStyle(.borderless)
        .buttonRepeatBehavior(.enabled)
        .foregroundStyle(.secondary)
    }
}
