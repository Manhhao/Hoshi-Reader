//
//  UserConfig.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import Foundation
import SwiftUI
import CHoshiDicts

enum DictionaryUpdateInterval: String, CaseIterable, Codable {
    case daily = "Daily"
    case weekly = "Weekly"
    case monthly = "Monthly"
    
    var timeInterval: TimeInterval {
        switch self {
        case .daily:
            24 * 60 * 60
        case .weekly:
            7 * 24 * 60 * 60
        case .monthly:
            30 * 24 * 60 * 60
        }
    }
}

enum FrequencySortOrder: String, CaseIterable, Codable {
    case auto = "Auto"
    case ascending = "Ascending"
    case descending = "Descending"
    case disabled = "Disabled"
    
    var usesDictionary: Bool {
        self == .ascending || self == .descending
    }
    
    var lookupFrequencyOrder: LookupFrequencyOrder {
        switch self {
        case .auto: .Auto
        case .ascending: .Ascending
        case .descending: .Descending
        case .disabled: .Disabled
        }
    }
}

enum SyncMode: String, CaseIterable, Codable {
    case auto = "Auto"
    case manual = "Manual"
}

enum AudioPlaybackMode: String, CaseIterable, Codable {
    case interrupt = "interrupt"
    case duck = "duck"
    case mix = "mix"
}

enum FuriganaMode: String, CaseIterable, Codable {
    case off = "Off"
    case dimmed = "Dimmed"
    case toggle = "Toggle"
    case hidden = "Hidden"
}

enum PageTurnStyle: String, CaseIterable, Codable {
    case curl = "Curl"
    case card = "Card"
}

enum CollapseMode: String, CaseIterable, Codable {
    case expandAll = "Expand All"
    case collapseAll = "Collapse All"
    case custom = "Custom"
}

enum Themes: String, CaseIterable, Codable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    case sepia = "Sepia"
    case custom = "Custom"
    
    var colorScheme: ColorScheme? {
        switch self {
        case .light: .light
        case .dark: .dark
        case .sepia: .light
        default: nil
        }
    }
}

enum SasayakiControlBarSide: String, CaseIterable, Codable {
    case left = "Left"
    case right = "Right"
}

enum SasayakiHighlightStyle: String, CaseIterable, Codable {
    case background = "Background"
    case underline = "Underline"
}

enum CoverMode: String, CaseIterable, Codable {
    case show = "Show"
    case blur = "Blur"
    case hide = "Hide"
}

enum BookshelfLayout: String, CaseIterable, Codable {
    case grid = "Grid"
    case list = "List"
}

enum ProgressCount: String, CaseIterable, Codable {
    case off = "Off"
    case characters = "Characters"
    case pages = "Pages"
}

@Observable
class UserConfig {
    static let shared = UserConfig()
    
    var bookshelfSortOption: SortOption {
        didSet { UserDefaults.standard.set(bookshelfSortOption.rawValue, forKey: "bookshelfSortOption") }
    }
    
    var bookshelfSortReversed: Bool {
        didSet { UserDefaults.standard.set(bookshelfSortReversed, forKey: "bookshelfSortReversed") }
    }
    
    var bookshelfShowReading: Bool {
        didSet { UserDefaults.standard.set(bookshelfShowReading, forKey: "bookshelfShowReading") }
    }
    
    var bookshelfShowCompleted: Bool {
        didSet { UserDefaults.standard.set(bookshelfShowCompleted, forKey: "bookshelfShowCompleted") }
    }
    
    var bookshelfCoverMode: CoverMode {
        didSet { UserDefaults.standard.set(bookshelfCoverMode.rawValue, forKey: "bookshelfCoverMode") }
    }
    
    var bookshelfLayout: BookshelfLayout {
        didSet { UserDefaults.standard.set(bookshelfLayout.rawValue, forKey: "bookshelfLayout") }
    }
    
    var autoUpdateDictionaries: Bool {
        didSet { UserDefaults.standard.set(autoUpdateDictionaries, forKey: "autoUpdateDictionaries") }
    }
    
    var dictionaryUpdateInterval: DictionaryUpdateInterval {
        didSet { UserDefaults.standard.set(dictionaryUpdateInterval.rawValue, forKey: "dictionaryUpdateInterval") }
    }
    
    var dictionaryTabDefault: Bool {
        didSet { UserDefaults.standard.set(dictionaryTabDefault, forKey: "dictionaryTabDefault") }
    }
    
    var scanNonJapaneseText: Bool {
        didSet { UserDefaults.standard.set(scanNonJapaneseText, forKey: "scanNonJapaneseText") }
    }
    
    var maxResults: Int {
        didSet { UserDefaults.standard.set(maxResults, forKey: "maxResults") }
    }
    
    var scanLength: Int {
        didSet { UserDefaults.standard.set(scanLength, forKey: "scanLength") }
    }
    
    var frequencySortOrder: FrequencySortOrder {
        didSet { UserDefaults.standard.set(frequencySortOrder.rawValue, forKey: "frequencySortOrder") }
    }
    
    var frequencySortDictionary: String {
        didSet { UserDefaults.standard.set(frequencySortDictionary, forKey: "frequencySortDictionary") }
    }
    
    var searchTextSize: Int {
        didSet { UserDefaults.standard.set(searchTextSize, forKey: "searchTextSize") }
    }
    
    var collapseMode: CollapseMode {
        didSet { UserDefaults.standard.set(collapseMode.rawValue, forKey: "collapseMode") }
    }
    
    var expandFirstDictionary: Bool {
        didSet { UserDefaults.standard.set(expandFirstDictionary, forKey: "expandFirstDictionary") }
    }
    
    var twoColumnLayout: Bool {
        didSet { UserDefaults.standard.set(twoColumnLayout, forKey: "twoColumnLayout") }
    }
    
    var twoColumnMinWidth: Int {
        didSet { UserDefaults.standard.set(twoColumnMinWidth, forKey: "twoColumnMinWidth") }
    }
    
    var compactGlossaries: Bool {
        didSet { UserDefaults.standard.set(compactGlossaries, forKey: "compactGlossaries") }
    }
    
    var showExpressionTags: Bool {
        didSet { UserDefaults.standard.set(showExpressionTags, forKey: "showExpressionTags") }
    }
    
    var harmonicFrequency: Bool {
        didSet { UserDefaults.standard.set(harmonicFrequency, forKey: "harmonicFrequency") }
    }
    
    var deduplicatePitchAccents: Bool {
        didSet { UserDefaults.standard.set(deduplicatePitchAccents, forKey: "deduplicatePitchAccents") }
    }
    
    var compactPitchAccents: Bool {
        didSet { UserDefaults.standard.set(compactPitchAccents, forKey: "compactPitchAccents") }
    }
    
    var enableSync: Bool {
        didSet { UserDefaults.standard.set(enableSync, forKey: "enableSync") }
    }
    
    var syncProvider: SyncProvider {
        didSet {
            UserDefaults.standard.set(syncProvider.rawValue, forKey: "syncProvider")
        }
    }
    
    var syncMode: SyncMode {
        didSet { UserDefaults.standard.set(syncMode.rawValue, forKey: "syncMode") }
    }
    
    var enableAutoSync: Bool {
        didSet { UserDefaults.standard.set(enableAutoSync, forKey: "enableAutoSync") }
    }
    
    var googleClientId: String {
        didSet { UserDefaults.standard.set(googleClientId, forKey: "googleClientId") }
    }
    
    var syncUploadBooks: Bool {
        didSet { UserDefaults.standard.set(syncUploadBooks, forKey: "syncUploadBooks") }
    }
    
    var theme: Themes {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme") }
    }
    
    var uiTheme: Themes {
        didSet { UserDefaults.standard.set(uiTheme.rawValue, forKey: "uiTheme") }
    }
    
    var systemLightSepia: Bool {
        didSet { UserDefaults.standard.set(systemLightSepia, forKey: "systemLightSepia") }
    }
    
    var sepiaInvertInDark: Bool {
        didSet { UserDefaults.standard.set(sepiaInvertInDark, forKey: "sepiaInvertInDark") }
    }
    
    var customBackgroundColor: Color {
        didSet { Self.saveColor(customBackgroundColor, key: "customBackgroundColor") }
    }
    
    var customTextColor: Color {
        didSet { Self.saveColor(customTextColor, key: "customTextColor") }
    }
    
    var customInfoColor: Color {
        didSet { Self.saveColor(customInfoColor, key: "customInfoColor") }
    }
    
    var verticalWriting: Bool {
        didSet { UserDefaults.standard.set(verticalWriting, forKey: "verticalWriting") }
    }
    
    var selectedFont: String {
        didSet { UserDefaults.standard.set(selectedFont, forKey: "selectedFont") }
    }
    
    var fontSize: Int {
        didSet { UserDefaults.standard.set(fontSize, forKey: "fontSize") }
    }
    
    var furiganaMode: FuriganaMode {
        didSet { UserDefaults.standard.set(furiganaMode.rawValue, forKey: "furiganaMode") }
    }
    
    var continuousMode: Bool {
        didSet { UserDefaults.standard.set(continuousMode, forKey: "continuousMode") }
    }
    
    var pageTurnAnimation: Bool {
        didSet { UserDefaults.standard.set(pageTurnAnimation, forKey: "pageCurl") }
    }
    
    var pageTurnStyle: PageTurnStyle {
        didSet { UserDefaults.standard.set(pageTurnStyle.rawValue, forKey: "pageTurnStyle") }
    }
    
    var paragraphMode: Bool {
        didSet { UserDefaults.standard.set(paragraphMode, forKey: "paragraphMode") }
    }
    
    var maxSentencesPerPage: Int {
        didSet { UserDefaults.standard.set(maxSentencesPerPage, forKey: "maxSentencesPerPage") }
    }
    
    var splitDialogue: Bool {
        didSet { UserDefaults.standard.set(splitDialogue, forKey: "splitDialogue") }
    }
    
    var centerText: Bool {
        didSet { UserDefaults.standard.set(centerText, forKey: "centerText") }
    }
    
    var textAnimation: Bool {
        didSet { UserDefaults.standard.set(textAnimation, forKey: "textAnimation") }
    }
    
    var textSpeed: Int {
        didSet { UserDefaults.standard.set(textSpeed, forKey: "textSpeed") }
    }
    
    var chapterSwipeDistance: Int {
        didSet { UserDefaults.standard.set(chapterSwipeDistance, forKey: "chapterSwipeDistance") }
    }
    
    var horizontalPadding: Int {
        didSet { UserDefaults.standard.set(horizontalPadding, forKey: "layoutHorizontalPadding") }
    }
    
    var verticalPadding: Int {
        didSet { UserDefaults.standard.set(verticalPadding, forKey: "layoutVerticalPadding") }
    }
    
    var avoidPageBreak: Bool {
        didSet { UserDefaults.standard.set(avoidPageBreak, forKey: "avoidPageBreak") }
    }
    
    var justifyText: Bool {
        didSet { UserDefaults.standard.set(justifyText, forKey: "justifyText") }
    }
    
    var blurImages: Bool {
        didSet { UserDefaults.standard.set(blurImages, forKey: "blurImages") }
    }
    
    var layoutAdvanced: Bool {
        didSet { UserDefaults.standard.set(layoutAdvanced, forKey: "layoutAdvanced") }
    }
    
    var lineHeight: Double {
        didSet { UserDefaults.standard.set(lineHeight, forKey: "lineHeight") }
    }
    
    var characterSpacing: Double {
        didSet { UserDefaults.standard.set(characterSpacing, forKey: "characterSpacing") }
    }
    
    var paragraphSpacing: Double {
        didSet { UserDefaults.standard.set(paragraphSpacing, forKey: "paragraphSpacing") }
    }
    
    var readerShowTitle: Bool {
        didSet { UserDefaults.standard.set(readerShowTitle, forKey: "readerShowTitle") }
    }
    
    var readerShowProgress: Bool {
        didSet { UserDefaults.standard.set(readerShowProgress, forKey: "readerShowProgress") }
    }
    
    var readerShowChapterProgress: Bool {
        didSet { UserDefaults.standard.set(readerShowChapterProgress, forKey: "readerShowChapterProgress") }
    }
    
    var readerProgressCount: ProgressCount {
        didSet { UserDefaults.standard.set(readerProgressCount.rawValue, forKey: "readerProgressCount") }
    }
    
    var readerShowPercentage: Bool {
        didSet { UserDefaults.standard.set(readerShowPercentage, forKey: "readerShowPercentage") }
    }
    
    var readerAlwaysShowProgress: Bool {
        didSet { UserDefaults.standard.set(readerAlwaysShowProgress, forKey: "readerAlwaysShowProgress") }
    }
    
    var readerShowProgressTop: Bool {
        didSet { UserDefaults.standard.set(readerShowProgressTop, forKey: "readerShowProgressTop") }
    }
    
    var readerSpread: Bool {
        didSet { UserDefaults.standard.set(readerSpread, forKey: "readerSpread") }
    }
    
    var readerShowStatisticsToggle: Bool {
        didSet { UserDefaults.standard.set(readerShowStatisticsToggle, forKey: "readerShowStatisticsToggle") }
    }
    
    var readerShowReadingSpeed: Bool {
        didSet { UserDefaults.standard.set(readerShowReadingSpeed, forKey: "readerShowReadingSpeed") }
    }
    
    var readerShowReadingTime: Bool {
        didSet { UserDefaults.standard.set(readerShowReadingTime, forKey: "readerShowReadingTime") }
    }
    
    var readerShowSasayakiToggle: Bool {
        didSet { UserDefaults.standard.set(readerShowSasayakiToggle, forKey: "readerShowSasayakiToggle") }
    }
    
    var popupWidth: Int {
        didSet { UserDefaults.standard.set(popupWidth, forKey: "popupWidth") }
    }
    
    var popupHeight: Int {
        didSet { UserDefaults.standard.set(popupHeight, forKey: "popupHeight") }
    }
    
    var popupScale: Double {
        didSet { UserDefaults.standard.set(popupScale, forKey: "popupScale") }
    }
    
    var popupActionBar: Bool {
        didSet { UserDefaults.standard.set(popupActionBar, forKey: "popupActionBar") }
    }
    
    var popupDisableTransparency: Bool {
        didSet { UserDefaults.standard.set(popupDisableTransparency, forKey: "popupDisableTransparency") }
    }
    
    var popupFullWidth: Bool {
        didSet { UserDefaults.standard.set(popupFullWidth, forKey: "popupFullWidth") }
    }
    
    var popupSwipeToDismiss: Bool {
        didSet { UserDefaults.standard.set(popupSwipeToDismiss, forKey: "popupSwipeToDismiss") }
    }
    
    var popupSwipeThreshold: Int {
        didSet { UserDefaults.standard.set(popupSwipeThreshold, forKey: "popupSwipeThreshold") }
    }
    
    var audioSources: [AudioSource] {
        didSet {
            if let data = try? JSONEncoder().encode(audioSources) {
                UserDefaults.standard.set(data, forKey: "audioSources")
            }
        }
    }
    
    var enableLocalAudio: Bool {
        didSet {
            UserDefaults.standard.set(enableLocalAudio, forKey: "enableLocalAudio")
            if enableLocalAudio {
                audioSources.insert(UserConfig.localAudioSource, at: 0)
            } else {
                audioSources.removeAll { $0.url == LocalFileServer.localAudioURL }
            }
        }
    }
    
    var audioEnableAutoplay: Bool {
        didSet { UserDefaults.standard.set(audioEnableAutoplay, forKey: "audioEnableAutoplay") }
    }
    
    var audioPlaybackMode: AudioPlaybackMode {
        didSet { UserDefaults.standard.set(audioPlaybackMode.rawValue, forKey: "audioPlaybackMode") }
    }
    
    var enabledAudioSources: [AudioSource] {
        audioSources.filter { $0.isEnabled }
    }
    
    static let localAudioSource = AudioSource(
        name: "Local",
        url: LocalFileServer.localAudioURL,
        isEnabled: true
    )
    
    static let defaultAudioSource = AudioSource(
        name: "Default",
        url: "https://hoshi-reader.manhhaoo-do.workers.dev/?term={term}&reading={reading}",
        isEnabled: true,
        isDefault: true
    )
    
    var customCSS: String {
        didSet { UserDefaults.standard.set(customCSS, forKey: "customCSS") }
    }
    
    var statisticsEnableSync: Bool {
        didSet { UserDefaults.standard.set(statisticsEnableSync, forKey: "statisticsEnableSync") }
    }
    
    var statisticsSyncMode: StatisticsSyncMode {
        didSet { UserDefaults.standard.set(statisticsSyncMode.rawValue, forKey: "statisticsSyncMode") }
    }
    
    var statisticsAutostartMode: StatisticsAutostartMode {
        didSet { UserDefaults.standard.set(statisticsAutostartMode.rawValue, forKey: "statisticsAutostartMode") }
    }
    
    var statisticsResetTime: Int {
        didSet { UserDefaults.standard.set(statisticsResetTime, forKey: "statisticsResetTime") }
    }
    
    var statisticsGoalMetric: StatisticsGoalMetric {
        didSet { UserDefaults.standard.set(statisticsGoalMetric.rawValue, forKey: "statisticsGoalMetric") }
    }
    
    var statisticsDailyTimeGoal: Int {
        didSet { UserDefaults.standard.set(statisticsDailyTimeGoal, forKey: "statisticsDailyTimeGoal") }
    }
    
    var statisticsDailyCharacterGoal: Int {
        didSet { UserDefaults.standard.set(statisticsDailyCharacterGoal, forKey: "statisticsDailyCharacterGoal") }
    }
    
    var enableSasayaki: Bool {
        didSet { UserDefaults.standard.set(enableSasayaki, forKey: "enableSasayaki") }
    }
    
    var sasayakiAutoScroll: Bool {
        didSet { UserDefaults.standard.set(sasayakiAutoScroll, forKey: "sasayakiAutoScroll") }
    }
    
    var sasayakiAutoPause: Bool {
        didSet { UserDefaults.standard.set(sasayakiAutoPause, forKey: "sasayakiAutoPause") }
    }
    
    var sasayakiImagePause: Bool {
        didSet { UserDefaults.standard.set(sasayakiImagePause, forKey: "sasayakiImagePause") }
    }
    
    var sasayakiImagePauseDuration: Double {
        didSet { UserDefaults.standard.set(sasayakiImagePauseDuration, forKey: "sasayakiImagePauseDuration") }
    }
    
    var sasayakiPageAdvance: Bool {
        didSet { UserDefaults.standard.set(sasayakiPageAdvance, forKey: "sasayakiPageAdvance") }
    }
    
    var sasayakiShowControlBar: Bool {
        didSet { UserDefaults.standard.set(sasayakiShowControlBar, forKey: "sasayakiShowControlBar") }
    }
    
    var sasayakiAlwaysShowControlBar: Bool {
        didSet { UserDefaults.standard.set(sasayakiAlwaysShowControlBar, forKey: "sasayakiAlwaysShowControlBar") }
    }
    
    var sasayakiControlBarSide: SasayakiControlBarSide {
        didSet { UserDefaults.standard.set(sasayakiControlBarSide.rawValue, forKey: "sasayakiControlBarSide") }
    }
    
    var sasayakiHighlightStyle: SasayakiHighlightStyle {
        didSet { UserDefaults.standard.set(sasayakiHighlightStyle.rawValue, forKey: "sasayakiHighlightStyle") }
    }
    
    var sasayakiUnderlineThickness: Double {
        didSet { UserDefaults.standard.set(sasayakiUnderlineThickness, forKey: "sasayakiUnderlineThickness") }
    }
    
    var sasayakiSkipControls: Bool {
        didSet { UserDefaults.standard.set(sasayakiSkipControls, forKey: "sasayakiSkipControls") }
    }
    
    var sasayakiEnableSync: Bool {
        didSet { UserDefaults.standard.set(sasayakiEnableSync, forKey: "sasayakiEnableSync") }
    }
    
    var sasayakiTextColor: Color {
        didSet { Self.saveColor(sasayakiTextColor, key: "sasayakiTextColor") }
    }
    
    var sasayakiBackgroundColor: Color {
        didSet { Self.saveColor(sasayakiBackgroundColor, key: "sasayakiBackgroundColor") }
    }
    
    var sasayakiDarkTextColor: Color {
        didSet { Self.saveColor(sasayakiDarkTextColor, key: "sasayakiDarkTextColor") }
    }
    
    var sasayakiDarkBackgroundColor: Color {
        didSet { Self.saveColor(sasayakiDarkBackgroundColor, key: "sasayakiDarkBackgroundColor") }
    }
    
    var sasayakiUnderlineColor: Color {
        didSet { Self.saveColor(sasayakiUnderlineColor, key: "sasayakiUnderlineColor") }
    }
    
    var sasayakiDarkUnderlineColor: Color {
        didSet { Self.saveColor(sasayakiDarkUnderlineColor, key: "sasayakiDarkUnderlineColor") }
    }
    
    init() {
        let defaults = UserDefaults.standard
        
        self.bookshelfSortOption = defaults.string(forKey: "bookshelfSortOption")
            .flatMap(SortOption.init) ?? .recent
        self.bookshelfSortReversed = defaults.object(forKey: "bookshelfSortReversed") as? Bool ?? false
        self.bookshelfShowReading = defaults.object(forKey: "bookshelfShowReading") as? Bool ?? false
        self.bookshelfShowCompleted = defaults.object(forKey: "bookshelfShowCompleted") as? Bool ?? false
        self.bookshelfCoverMode = defaults.string(forKey: "bookshelfCoverMode")
            .flatMap(CoverMode.init) ?? .show
        self.bookshelfLayout = defaults.string(forKey: "bookshelfLayout")
            .flatMap(BookshelfLayout.init) ?? .grid
        
        self.autoUpdateDictionaries = defaults.object(forKey: "autoUpdateDictionaries") as? Bool ?? true
        self.dictionaryUpdateInterval = defaults.string(forKey: "dictionaryUpdateInterval")
            .flatMap(DictionaryUpdateInterval.init) ?? .weekly
        self.dictionaryTabDefault = defaults.object(forKey: "dictionaryTabDefault") as? Bool ?? false
        self.scanNonJapaneseText = defaults.object(forKey: "scanNonJapaneseText") as? Bool ?? true
        self.maxResults = defaults.object(forKey: "maxResults") as? Int ?? 16
        self.scanLength = defaults.object(forKey: "scanLength") as? Int ?? 16
        self.frequencySortOrder = defaults.string(forKey: "frequencySortOrder")
            .flatMap(FrequencySortOrder.init) ?? .auto
        self.frequencySortDictionary = defaults.string(forKey: "frequencySortDictionary") ?? ""
        self.searchTextSize = defaults.object(forKey: "searchTextSize") as? Int ?? 22
        self.collapseMode = defaults.string(forKey: "collapseMode")
            .flatMap(CollapseMode.init) ?? .expandAll
        self.expandFirstDictionary = defaults.object(forKey: "expandFirstDictionary") as? Bool ?? false
        self.twoColumnLayout = defaults.object(forKey: "twoColumnLayout") as? Bool ?? false
        self.twoColumnMinWidth = defaults.object(forKey: "twoColumnMinWidth") as? Int ?? 300
        self.compactGlossaries = defaults.object(forKey: "compactGlossaries") as? Bool ?? true
        self.showExpressionTags = defaults.object(forKey: "showExpressionTags") as? Bool ?? false
        self.harmonicFrequency = defaults.object(forKey: "harmonicFrequency") as? Bool ?? false
        self.deduplicatePitchAccents = defaults.object(forKey: "deduplicatePitchAccents") as? Bool ?? false
        self.compactPitchAccents = defaults.object(forKey: "compactPitchAccents") as? Bool ?? true
        
        self.enableSync = defaults.object(forKey: "enableSync") as? Bool ?? false
        let clientId = defaults.string(forKey: "googleClientId") ?? ""
        let hasTtuLogin = !clientId.isEmpty && GoogleDriveAuth.shared.isAuthenticated
        let syncProvider =
        defaults.string(forKey: "syncProvider").flatMap(SyncProvider.init(rawValue:))
        ?? (hasTtuLogin ? .ttu : .gdrive)
        self.syncProvider = syncProvider
        defaults.set(syncProvider.rawValue, forKey: "syncProvider")
        self.syncMode = defaults.string(forKey: "syncMode")
            .flatMap(SyncMode.init) ?? .auto
        self.enableAutoSync = defaults.object(forKey: "enableAutoSync") as? Bool ?? false
        self.googleClientId = clientId
        self.syncUploadBooks = defaults.object(forKey: "syncUploadBooks") as? Bool ?? true
        
        self.theme = defaults.string(forKey: "theme")
            .flatMap(Themes.init) ?? .system
        self.uiTheme = defaults.string(forKey: "uiTheme")
            .flatMap(Themes.init) ?? .system
        self.systemLightSepia = defaults.object(forKey: "systemLightSepia") as? Bool ?? false
        self.sepiaInvertInDark = defaults.object(forKey: "sepiaInvertInDark") as? Bool ?? false
        self.customBackgroundColor = UserConfig.loadColor(key: "customBackgroundColor") ?? Color(.sRGB, red: 1, green: 1, blue: 1)
        self.customTextColor = UserConfig.loadColor(key: "customTextColor") ?? Color(.sRGB, red: 0, green: 0, blue: 0)
        self.customInfoColor = UserConfig.loadColor(key: "customInfoColor") ?? Color(.sRGB, red: 0.6, green: 0.6, blue: 0.6)
        
        self.verticalWriting = defaults.object(forKey: "verticalWriting") as? Bool ?? true
        self.selectedFont = defaults.string(forKey: "selectedFont") ?? "Hiragino Mincho ProN"
        self.fontSize = defaults.object(forKey: "fontSize") as? Int ?? 22
        self.furiganaMode = defaults.string(forKey: "furiganaMode")
            .flatMap(FuriganaMode.init) ?? (defaults.bool(forKey: "readerHideFurigana") ? .hidden : .off)
        
        self.continuousMode = defaults.object(forKey: "continuousMode") as? Bool ?? false
        self.pageTurnAnimation = defaults.object(forKey: "pageCurl") as? Bool ?? true
        self.pageTurnStyle = defaults.string(forKey: "pageTurnStyle")
            .flatMap(PageTurnStyle.init) ?? .curl
        self.paragraphMode = defaults.object(forKey: "paragraphMode") as? Bool ?? false
        self.maxSentencesPerPage = defaults.object(forKey: "maxSentencesPerPage") as? Int ?? 0
        self.splitDialogue = defaults.object(forKey: "splitDialogue") as? Bool ?? false
        self.centerText = defaults.object(forKey: "centerText") as? Bool ?? false
        self.textAnimation = defaults.object(forKey: "textAnimation") as? Bool ?? false
        self.textSpeed = defaults.object(forKey: "textSpeed") as? Int ?? 35
        self.chapterSwipeDistance = defaults.object(forKey: "chapterSwipeDistance") as? Int ?? 20
        self.horizontalPadding = defaults.object(forKey: "layoutHorizontalPadding") as? Int ?? 5
        self.verticalPadding = defaults.object(forKey: "layoutVerticalPadding") as? Int ?? 0
        self.avoidPageBreak = defaults.object(forKey: "avoidPageBreak") as? Bool ?? false
        self.justifyText = defaults.object(forKey: "justifyText") as? Bool ?? false
        self.blurImages = defaults.object(forKey: "blurImages") as? Bool ?? false
        self.layoutAdvanced = defaults.object(forKey: "layoutAdvanced") as? Bool ?? false
        self.lineHeight = defaults.object(forKey: "lineHeight") as? Double ?? 1.65
        self.characterSpacing = defaults.object(forKey: "characterSpacing") as? Double ?? 0
        self.paragraphSpacing = defaults.object(forKey: "paragraphSpacing") as? Double ?? 0
        
        self.readerShowTitle = defaults.object(forKey: "readerShowTitle") as? Bool ?? true
        self.readerShowProgress = defaults.object(forKey: "readerShowProgress") as? Bool ?? true
        self.readerShowChapterProgress = defaults.object(forKey: "readerShowChapterProgress") as? Bool ?? false
        self.readerProgressCount = defaults.string(forKey: "readerProgressCount")
            .flatMap(ProgressCount.init) ?? (defaults.object(forKey: "readerShowCharacters") as? Bool ?? true ? .characters : .off)
        self.readerShowPercentage = defaults.object(forKey: "readerShowPercentage") as? Bool ?? true
        self.readerAlwaysShowProgress = defaults.object(forKey: "readerAlwaysShowProgress") as? Bool ?? false
        self.readerShowProgressTop = defaults.object(forKey: "readerShowProgressTop") as? Bool ?? true
        self.readerSpread = defaults.object(forKey: "readerSpread") as? Bool ?? false
        self.readerShowStatisticsToggle = defaults.object(forKey: "readerShowStatisticsToggle") as? Bool ?? false
        self.readerShowReadingSpeed = defaults.object(forKey: "readerShowReadingSpeed") as? Bool ?? false
        self.readerShowReadingTime = defaults.object(forKey: "readerShowReadingTime") as? Bool ?? false
        self.readerShowSasayakiToggle = defaults.object(forKey: "readerShowSasayakiToggle") as? Bool ?? false
        
        self.popupWidth = defaults.object(forKey: "popupWidth") as? Int ?? 350
        self.popupHeight = defaults.object(forKey: "popupHeight") as? Int ?? 310
        self.popupScale = defaults.object(forKey: "popupScale") as? Double ?? 1.0
        self.popupActionBar = defaults.object(forKey: "popupActionBar") as? Bool ?? false
        self.popupDisableTransparency = defaults.object(forKey: "popupDisableTransparency") as? Bool ?? false
        self.popupFullWidth = defaults.object(forKey: "popupFullWidth") as? Bool ?? false
        self.popupSwipeToDismiss = defaults.object(forKey: "popupSwipeToDismiss") as? Bool ?? false
        self.popupSwipeThreshold = defaults.object(forKey: "popupSwipeThreshold") as? Int ?? 40
        
        if let data = defaults.data(forKey: "audioSources"),
           let sources = try? JSONDecoder().decode([AudioSource].self, from: data) {
            self.audioSources = sources
        } else {
            self.audioSources = [UserConfig.defaultAudioSource]
        }
        self.enableLocalAudio = defaults.object(forKey: "enableLocalAudio") as? Bool ?? false
        self.audioEnableAutoplay = defaults.object(forKey: "audioEnableAutoplay") as? Bool ?? false
        self.audioPlaybackMode = defaults.string(forKey: "audioPlaybackMode")
            .flatMap(AudioPlaybackMode.init) ?? .interrupt
        self.customCSS = defaults.string(forKey: "customCSS") ?? ""
        
        self.statisticsEnableSync = defaults.object(forKey: "statisticsEnableSync") as? Bool ?? true
        self.statisticsSyncMode = defaults.string(forKey: "statisticsSyncMode")
            .flatMap(StatisticsSyncMode.init) ?? .merge
        self.statisticsAutostartMode = defaults.string(forKey: "statisticsAutostartMode")
            .flatMap(StatisticsAutostartMode.init) ?? .off
        let storedResetTime = defaults.object(forKey: "statisticsResetTime") as? Int ?? 0
        if defaults.bool(forKey: "statisticsResetTimeMigratedToMinutes") {
            self.statisticsResetTime = storedResetTime
        } else {
            self.statisticsResetTime = storedResetTime * 60
            defaults.set(storedResetTime * 60, forKey: "statisticsResetTime")
            defaults.set(true, forKey: "statisticsResetTimeMigratedToMinutes")
        }
        self.statisticsGoalMetric = defaults.string(forKey: "statisticsGoalMetric")
            .flatMap(StatisticsGoalMetric.init) ?? .time
        self.statisticsDailyTimeGoal = defaults.object(forKey: "statisticsDailyTimeGoal") as? Int ?? 20
        self.statisticsDailyCharacterGoal = defaults.object(forKey: "statisticsDailyCharacterGoal") as? Int ?? 5000
        
        self.enableSasayaki = defaults.object(forKey: "enableSasayaki") as? Bool ?? false
        self.sasayakiAutoScroll = defaults.object(forKey: "sasayakiAutoScroll") as? Bool ?? true
        self.sasayakiAutoPause = defaults.object(forKey: "sasayakiAutoPause") as? Bool ?? true
        self.sasayakiImagePause = defaults.object(forKey: "sasayakiImagePause") as? Bool ?? true
        self.sasayakiImagePauseDuration = defaults.object(forKey: "sasayakiImagePauseDuration") as? Double ?? 3
        self.sasayakiPageAdvance = defaults.object(forKey: "sasayakiPageAdvance") as? Bool ?? false
        self.sasayakiShowControlBar = defaults.object(forKey: "sasayakiShowControlBar") as? Bool ?? true
        self.sasayakiAlwaysShowControlBar = defaults.object(forKey: "sasayakiAlwaysShowControlBar") as? Bool ?? false
        self.sasayakiControlBarSide = defaults.string(forKey: "sasayakiControlBarSide")
            .flatMap(SasayakiControlBarSide.init) ?? .right
        self.sasayakiHighlightStyle = defaults.string(forKey: "sasayakiHighlightStyle")
            .flatMap(SasayakiHighlightStyle.init) ?? .background
        self.sasayakiUnderlineThickness = defaults.object(forKey: "sasayakiUnderlineThickness") as? Double ?? 1.25
        self.sasayakiSkipControls = defaults.object(forKey: "sasayakiSkipControls") as? Bool ?? false
        self.sasayakiEnableSync = defaults.object(forKey: "sasayakiEnableSync") as? Bool ?? false
        self.sasayakiTextColor = UserConfig.loadColor(key: "sasayakiTextColor") ?? Color(.sRGB, red: 0, green: 0, blue: 0)
        self.sasayakiBackgroundColor = UserConfig.loadColor(key: "sasayakiBackgroundColor") ?? Color(.sRGB, red: 0.53, green: 0.81, blue: 0.98, opacity: 0.4)
        self.sasayakiDarkTextColor = UserConfig.loadColor(key: "sasayakiDarkTextColor") ?? Color(.sRGB, red: 1, green: 1, blue: 1)
        self.sasayakiDarkBackgroundColor = UserConfig.loadColor(key: "sasayakiDarkBackgroundColor") ?? Color(.sRGB, red: 0.53, green: 0.81, blue: 0.98, opacity: 0.4)
        self.sasayakiUnderlineColor = UserConfig.loadColor(key: "sasayakiUnderlineColor") ?? Color(.sRGB, red: 0, green: 0, blue: 0)
        self.sasayakiDarkUnderlineColor = UserConfig.loadColor(key: "sasayakiDarkUnderlineColor") ?? Color(.sRGB, red: 1, green: 1, blue: 1)
    }
    
    private static func saveColor(_ color: Color, key: String) {
        let uiColor = UIColor(color)
        let colorData = try? NSKeyedArchiver.archivedData(withRootObject: uiColor, requiringSecureCoding: false)
        UserDefaults.standard.set(colorData, forKey: key)
    }
    
    private static func loadColor(key: String) -> Color? {
        guard let colorData = UserDefaults.standard.data(forKey: key) else {
            return nil
        }
        if let uiColor = try? NSKeyedUnarchiver.unarchivedObject(ofClass: UIColor.self, from: colorData) {
            return Color(uiColor)
        }
        return nil
    }
}
