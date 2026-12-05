//
//  PopupView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import CHoshiDicts

struct PopupLayout {
    let selectionRect: CGRect
    let screenSize: CGSize
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    let isVertical: Bool
    let isFullWidth: Bool
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    var leftInset: CGFloat = 0
    var rightInset: CGFloat = 0
    var foldWidth: CGFloat = 0
    
    private let popupPadding: CGFloat = 4
    private let screenBorderPadding: CGFloat = 6
    
    private var usesLeftPage: Bool {
        isFullWidth == (selectionRect.midX > screenSize.width / 2)
    }
    
    private var pageLeftInset: CGFloat {
        foldWidth > 0 && !usesLeftPage ? max(leftInset, (screenSize.width + foldWidth) / 2) : leftInset
    }
    
    private var pageRightInset: CGFloat {
        foldWidth > 0 && usesLeftPage ? max(rightInset, (screenSize.width + foldWidth) / 2) : rightInset
    }
    
    private var spaceLeft: CGFloat {
        selectionRect.minX - popupPadding - pageLeftInset
    }
    
    private var spaceRight: CGFloat {
        screenSize.width - selectionRect.maxX - popupPadding - pageRightInset
    }
    
    private var showOnRight: Bool {
        spaceRight >= spaceLeft || spaceRight >= maxWidth
    }
    
    private var spaceAbove: CGFloat {
        selectionRect.minY - topInset - popupPadding
    }
    
    private var spaceBelow: CGFloat {
        screenSize.height - bottomInset - selectionRect.maxY - popupPadding
    }
    
    private var showBelow: Bool {
        spaceBelow >= height
    }
    
    var width: CGFloat {
        if isFullWidth {
            return screenSize.width - screenBorderPadding * 2 - pageLeftInset - pageRightInset
        }
        
        if isVertical {
            return min(max(spaceLeft, spaceRight) - screenBorderPadding, maxWidth)
        }
        
        return min(screenSize.width - screenBorderPadding * 2 - pageLeftInset - pageRightInset, maxWidth)
    }
    
    var height: CGFloat {
        if isFullWidth && foldWidth > 0 {
            return screenSize.height - topInset - bottomInset - screenBorderPadding * 2
        }
        
        if isVertical || isFullWidth {
            return min(screenSize.height - topInset - bottomInset - screenBorderPadding * 2, maxHeight)
        }
        
        return min(max(spaceAbove, spaceBelow) - screenBorderPadding, maxHeight)
    }
    
    var position: CGPoint {
        var x: CGFloat
        var y: CGFloat
        
        if isFullWidth {
            x = width / 2 + screenBorderPadding + pageLeftInset
            y = foldWidth > 0 ? topInset + screenBorderPadding + height / 2 : screenSize.height - bottomInset - height / 2 - screenBorderPadding
        } else {
            if isVertical {
                if showOnRight {
                    x = selectionRect.maxX + popupPadding + (width / 2)
                } else {
                    x = selectionRect.minX - popupPadding - (width / 2)
                }
                x = max(width / 2 + pageLeftInset, min(x, screenSize.width - width / 2 - pageRightInset))
                
                y = selectionRect.minY + (height / 2)
                y = max(height / 2 + screenBorderPadding + topInset, min(y, screenSize.height - bottomInset - height / 2 - screenBorderPadding))
            } else {
                x = selectionRect.minX + (width / 2)
                x = max(width / 2 + screenBorderPadding + pageLeftInset, min(x, screenSize.width - width / 2 - screenBorderPadding - pageRightInset))
                
                if showBelow {
                    y = selectionRect.maxY + popupPadding + (height / 2)
                } else {
                    y = selectionRect.minY - popupPadding - (height / 2)
                }
                y = max(height / 2 + topInset + screenBorderPadding, min(y, screenSize.height - bottomInset - height / 2 - screenBorderPadding))
            }
        }
        return CGPoint(x: x, y: y)
    }
    
    func avoiding(_ occlusions: [CGRect]) -> PopupLayout {
        let frame = CGRect(x: position.x - width / 2, y: position.y - height / 2, width: width, height: height)
        guard occlusions.contains(where: frame.intersects) else {
            return self
        }
        var layout = self
        layout.leftInset = max(leftInset, 0)
        layout.rightInset = max(rightInset, 0)
        return layout
    }
}

struct PopupView: View {
    @Environment(UserConfig.self) private var userConfig
    @Binding var isVisible: Bool
    let selectionData: SelectionData?
    let content: String
    let lookupEntries: [[String: Any]]
    let dictionaryStyles: [String: String]
    let screenSize: CGSize
    let isVertical: Bool
    let isFullWidth: Bool
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    var leftInset: CGFloat = 0
    var rightInset: CGFloat = 0
    var foldWidth: CGFloat = 0
    var occlusions: [CGRect] = []
    let coverURL: URL?
    let documentTitle: String?
    var clearSelection: Bool
    var onTextSelected: ((SelectionData) -> Int?)?
    var onTapOutside: (() -> Void)?
    var onSwipeDismiss: (() -> Void)?
    var onPause: (() -> Void)?
    var sasayakiCue: SasayakiMatch?
    var sasayakiPlayer: SasayakiPlayer?
    var wasPaused = false
    
    @State private var controlsHeight: CGFloat = 0
    @State private var backCount: Int = 0
    @State private var forwardCount: Int = 0
    @State private var backTrigger: Bool = false
    @State private var forwardTrigger: Bool = false
    
    init(
        isVisible: Binding<Bool>,
        selectionData: SelectionData?,
        content: String,
        lookupEntries: [[String: Any]],
        dictionaryStyles: [String: String],
        screenSize: CGSize,
        isVertical: Bool,
        isFullWidth: Bool,
        topInset: CGFloat = 0,
        bottomInset: CGFloat = 0,
        leftInset: CGFloat = 0,
        rightInset: CGFloat = 0,
        foldWidth: CGFloat = 0,
        occlusions: [CGRect] = [],
        coverURL: URL?,
        documentTitle: String?,
        clearSelection: Bool,
        onTextSelected: ((SelectionData) -> Int?)? = nil,
        onTapOutside: (() -> Void)? = nil,
        onSwipeDismiss: (() -> Void)? = nil,
        onPause: (() -> Void)? = nil,
        sasayakiCue: SasayakiMatch? = nil,
        sasayakiPlayer: SasayakiPlayer? = nil,
        wasPaused: Bool = false
    ) {
        _isVisible = isVisible
        self.selectionData = selectionData
        self.content = content
        self.lookupEntries = lookupEntries
        self.dictionaryStyles = dictionaryStyles
        self.screenSize = screenSize
        self.isVertical = isVertical
        self.isFullWidth = isFullWidth
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.leftInset = leftInset
        self.rightInset = rightInset
        self.foldWidth = foldWidth
        self.occlusions = occlusions
        self.coverURL = coverURL
        self.documentTitle = documentTitle
        self.clearSelection = clearSelection
        self.onTextSelected = onTextSelected
        self.onTapOutside = onTapOutside
        self.onSwipeDismiss = onSwipeDismiss
        self.onPause = onPause
        self.sasayakiCue = sasayakiCue
        self.sasayakiPlayer = sasayakiPlayer
        self.wasPaused = wasPaused
    }
    
    private var layout: PopupLayout? {
        guard let selectionData else {
            return nil
        }
        
        let result = PopupLayout(
            selectionRect: selectionData.rect,
            screenSize: screenSize,
            maxWidth: CGFloat(userConfig.popupWidth),
            maxHeight: CGFloat(userConfig.popupHeight),
            isVertical: isVertical,
            isFullWidth: isFullWidth,
            topInset: topInset,
            bottomInset: bottomInset,
            leftInset: leftInset,
            rightInset: rightInset,
            foldWidth: foldWidth
        ).avoiding(occlusions)
        
        guard result.width.isFinite,
              result.height.isFinite,
              result.position.x.isFinite,
              result.position.y.isFinite else {
            return nil
        }
        
        return result
    }
    
    @ViewBuilder
    private var actionBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 24) {
                Button {
                    backTrigger.toggle()
                    backCount -= 1
                    forwardCount += 1
                } label: {
                    Image(systemName: "chevron.left")
                        .opacity(backCount > 0 ? 1 : 0.3)
                }
                .disabled(backCount == 0)
                
                Button {
                    forwardTrigger.toggle()
                    forwardCount -= 1
                    backCount += 1
                } label: {
                    Image(systemName: "chevron.right")
                        .opacity(forwardCount > 0 ? 1 : 0.3)
                }
                .disabled(forwardCount == 0)
                Spacer()
                Button {
                    onSwipeDismiss?()
                } label: {
                    Image(systemName: "xmark")
                }
            }
            .font(.body)
            .foregroundStyle(.secondary)
            .padding(.vertical, 8)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            Divider()
        }
    }
    
    @ViewBuilder
    private func sasayakiControls(for cue: SasayakiMatch, player: SasayakiPlayer) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 20) {
                Button {
                    Task { @MainActor in
                        await WordAudioPlayer.shared.stop()
                        player.playCue(from: cue, stop: true)
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                
                Button {
                    Task { @MainActor in
                        await WordAudioPlayer.shared.stop()
                        if wasPaused {
                            onPause?()
                        } else {
                            player.togglePlayback()
                        }
                    }
                } label: {
                    Image(systemName: player.isPlaying || wasPaused ? "pause.fill" : "play.fill")
                }
                
                Button {
                    Task { @MainActor in
                        await WordAudioPlayer.shared.stop()
                        player.playCue(from: cue, stop: false)
                        onSwipeDismiss?()
                    }
                } label: {
                    Image(systemName: "forward.frame")
                }
            }
            .font(.body)
            .foregroundStyle(.secondary)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            Divider()
        }
    }
    
    private func popupContent(selectionData: SelectionData, layout: PopupLayout) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                if userConfig.popupActionBar || backCount > 0 || forwardCount > 0 {
                    actionBar
                }
                if let cue = sasayakiCue, let player = sasayakiPlayer, player.hasAudio {
                    sasayakiControls(for: cue, player: player)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                controlsHeight = $0
            }
            
            PopupWebView(
                script: content + "window.twoColumnLayout = \(userConfig.twoColumnLayout && (userConfig.twoColumnMinWidth == 300 || layout.width >= CGFloat(userConfig.twoColumnMinWidth)));",
                position: CGPoint(x: layout.position.x - layout.width / 2, y: layout.position.y - layout.height / 2 + controlsHeight),
                scale: CGFloat(userConfig.popupScale),
                clearSelection: clearSelection,
                dictionaryStyles: dictionaryStyles,
                lookupEntries: lookupEntries,
                backTrigger: backTrigger,
                forwardTrigger: forwardTrigger,
                onMine: { content, formatId in
                    await mineEntry(content: content, sentence: selectionData.sentence, clozeOffset: selectionData.clozeOffset, formatId: formatId)
                },
                onTextSelected: onTextSelected,
                onTapOutside: onTapOutside,
                onSwipeDismiss: onSwipeDismiss,
                onRedirect: { _ in
                    backCount += 1
                    forwardCount = 0
                },
                onKanjiRedirect: {
                    backCount += 1
                    forwardCount = 0
                }
            )
        }
        .frame(width: layout.width, height: layout.height)
    }
    
    private func transition(for layout: PopupLayout) -> AnyTransition {
        .scale(scale: 0.9, anchor: UnitPoint(x: layout.position.x / screenSize.width, y: layout.position.y / screenSize.height))
        .combined(with: .opacity)
    }
    
    var body: some View {
        if #available(iOS 26, *), !userConfig.popupDisableTransparency {
            GlassEffectContainer {
                if isVisible, let selectionData, let layout, !content.isEmpty {
                    popupContent(selectionData: selectionData, layout: layout)
                        .glassEffect(.regular, in: .rect(cornerRadius: 8))
                        .position(layout.position)
                }
            }
        } else {
            Group {
                if isVisible, let selectionData, let layout, !content.isEmpty {
                    popupContent(selectionData: selectionData, layout: layout)
                        .background(
                            userConfig.popupDisableTransparency ? AnyShapeStyle(Color(.systemBackground)) : AnyShapeStyle(.ultraThinMaterial),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.2), lineWidth: 1))
                        .position(layout.position)
                        .transition(transition(for: layout))
                }
            }
        }
    }
    
    private func mineEntry(content: [String: String], sentence: String, clozeOffset: Int?, formatId: UUID) async -> Bool {
        var sasayakiAudioData: Data?
        if AnkiManager.shared.needsSasayakiAudio, let cue = sasayakiCue, let player = sasayakiPlayer, player.hasAudio {
            sasayakiAudioData = await player.cueSentenceAudio(cue, sentence: sentence)
        }
        
        return await AnkiManager.shared.addNote(
            content: content,
            context: MiningContext(
                sentence: sentence,
                clozeOffset: clozeOffset,
                documentTitle: documentTitle,
                coverURL: coverURL,
                sasayakiAudioData: sasayakiAudioData
            ),
            formatId: formatId
        )
    }
    
    static func buildLookupEntries(lookupResults: [LookupResult]) -> [[String: Any]] {
        var entries: [[String: Any]] = []
        for result in lookupResults {
            let expression = String(result.term.expression)
            let reading = String(result.term.reading)
            let matched = String(result.matched)
            let deinflectionTrace = result.trace.reversed().map {
                [
                    "name": String($0.name),
                    "description": String($0.description),
                ]
            }
            
            var glossaries: [[String: Any]] = []
            for glossary in result.term.glossaries {
                glossaries.append([
                    "dictionary": String(glossary.dict_name),
                    "content": String(glossary.glossary),
                    "definitionTags": String(glossary.definition_tags),
                    "termTags": String(glossary.term_tags),
                ])
            }
            
            var frequencies: [[String: Any]] = []
            for frequency in result.term.frequencies {
                var frequencyTags: [[String: Any]] = []
                for frequencyTag in frequency.frequencies {
                    frequencyTags.append([
                        "value": Int(frequencyTag.value),
                        "displayValue": String(frequencyTag.display_value),
                    ])
                }
                frequencies.append([
                    "dictionary": String(frequency.dict_name),
                    "frequencies": frequencyTags,
                ])
            }
            
            var pitches: [[String: Any]] = []
            for pitchEntry in result.term.pitches {
                var accents: [[String: Any]] = []
                var seen: Set<String> = []
                var transcriptions: [String] = []
                for element in pitchEntry.pitches {
                    let pattern = String(element.pattern)
                    guard seen.insert(pattern.isEmpty ? String(element.position) : pattern).inserted else { continue }
                    let nasal = element.nasal.map { Int($0) }
                    let devoice = element.devoice.map { Int($0) }
                    let position: Any = pattern.isEmpty ? Int(element.position) : pattern
                    accents.append([
                        "position": position,
                        "nasal": nasal,
                        "devoice": devoice,
                    ])
                }
                for element in pitchEntry.transcriptions {
                    let transcription = String(element)
                    if !transcriptions.contains(transcription) {
                        transcriptions.append(transcription)
                    }
                }
                pitches.append([
                    "dictionary": String(pitchEntry.dict_name),
                    "pitches": accents,
                    "transcriptions": transcriptions
                ])
            }
            
            let rules = String(result.term.rules).split(separator: " ").map { String($0) }
            
            entries.append([
                "expression": expression,
                "reading": reading,
                "matched": matched,
                "deinflectionTrace": deinflectionTrace,
                "glossaries": glossaries,
                "frequencies": frequencies,
                "pitches": pitches,
                "rules": rules,
            ])
        }
        return entries
    }
    
    static func buildContent(lookupResults: [LookupResult], userConfig: UserConfig) -> (content: String, lookupEntries: [[String: Any]]) {
        let entries = buildLookupEntries(lookupResults: lookupResults)
        
        let collapsedDictionaries = userConfig.collapseMode == .custom
        ? ((try? JSONEncoder().encode(DictionaryManager.shared.collapsedDictionaries))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]") : "[]"
        let audioSources = (try? JSONEncoder().encode(userConfig.enabledAudioSources))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let excludedDictionaries = (try? JSONEncoder().encode(DictionaryManager.shared.excludedDictionaries))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let scaledCSS = userConfig.customCSS.replacingOccurrences(of: #"(-?(?:\d+(?:\.\d+)?|\.\d+))px"#, with: "calc($1px * var(--popup-scale))", options: .regularExpression)
        let customCSS = (try? JSONSerialization.data(withJSONObject: scaledCSS, options: .fragmentsAllowed))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        
        let content = """
            window.collapseMode = "\(userConfig.collapseMode.rawValue)";
            window.expandFirstDictionary = \(userConfig.expandFirstDictionary);
            window.collapsedDictionaries = \(collapsedDictionaries);
            window.twoColumnLayout = \(userConfig.twoColumnLayout);
            window.compactGlossaries = \(userConfig.compactGlossaries);
            window.showExpressionTags = \(userConfig.showExpressionTags);
            window.harmonicFrequency = \(userConfig.harmonicFrequency);
            window.deduplicatePitchAccents = \(userConfig.deduplicatePitchAccents);
            window.compactPitchAccents = \(userConfig.compactPitchAccents);
            window.audioSources = \(audioSources);
            window.audioEnableAutoplay = \(userConfig.audioEnableAutoplay);
            window.audioPlaybackMode = "\(userConfig.audioPlaybackMode.rawValue)";
            window.cardFormatCount = \(AnkiManager.shared.cardFormats.count);
            window.validFormatFlags = \(AnkiManager.shared.validFormatFlags);
            window.isAnkiConnectReachable = \(AnkiManager.shared.isAnkiConnectReachable);
            window.excludedDictionaries = \(excludedDictionaries);
            window.needsAudio = \(AnkiManager.shared.needsAudio);
            window.allowDupes = \(AnkiManager.shared.allowDupes);
            window.disableShowNotes = \(AnkiManager.shared.disableShowNotes);
            window.useAnkiConnect = \(AnkiManager.shared.useAnkiConnect);
            window.queueOffline = \(AnkiManager.shared.queueOffline);
            window.embedMedia = \(AnkiManager.shared.embedMedia || AnkiManager.shared.uploadsMedia);
            window.compactGlossariesAnki = \(AnkiManager.shared.compactGlossaries);
            window.customCSS = \(customCSS);
            window.swipeThreshold = \(userConfig.popupSwipeToDismiss ? userConfig.popupSwipeThreshold : 0);
        """
        
        return (content, entries)
    }
}

extension Animation {
    static var popupOpen: Animation {
        if #available(iOS 26, *), !UserConfig.shared.popupDisableTransparency {
            .default.speed(2.2)
        } else {
            .smooth(duration: 0.15)
        }
    }
    
    static var popupClose: Animation {
        if #available(iOS 26, *), !UserConfig.shared.popupDisableTransparency {
            .default.speed(2.4)
        } else {
            .easeIn(duration: 0.1)
        }
    }
}
