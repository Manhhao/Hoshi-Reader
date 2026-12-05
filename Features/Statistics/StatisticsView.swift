//
//  StatisticsView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI

struct StatisticsView: View {
    @Environment(UserConfig.self) private var userConfig
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel = StatisticsViewModel()
    
    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                if proxy.size.width > max(700, proxy.size.height) {
                    if #available(iOS 27.1, *) {
                        ArrangementView {
                            goalList
                        } secondary: {
                            readingList
                        }
                        .arrangementViewStyle(.split.axes(.horizontal))
                    } else {
                        HStack(spacing: 0) {
                            goalList
                            readingList
                        }
                    }
                } else {
                    List {
                        goalSection
                        readingSection
                        booksSection
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .listStyle(.insetGrouped)
            .navigationTitle("Statistics")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        StatisticsSettingsView()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .onAppear {
                viewModel.resetTime = userConfig.statisticsResetTime
                viewModel.load()
            }
            .onReceive(NotificationCenter.default.publisher(for: SyncStorage.booksChangedNotification)) { _ in
                viewModel.scheduleLoad()
            }
            .onChange(of: userConfig.statisticsResetTime) { _, resetTime in
                viewModel.resetTime = resetTime
                viewModel.load()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else {
                    return
                }
                viewModel.load()
            }
        }
    }
    
    private var goalList: some View {
        List {
            goalSection
        }
        .contentMargins(.trailing, 16, for: .scrollContent)
    }
    
    private var readingList: some View {
        List {
            readingSection
            booksSection
        }
        .contentMargins(.leading, 16, for: .scrollContent)
    }
    
    private var goalSection: some View {
        Section("Daily Goal") {
            DailyGoalView(viewModel: viewModel)
                .listRowInsets(.init())
        }
    }
    
    private var readingSection: some View {
        Section("Reading Time") {
            ReadingTimeView(viewModel: viewModel)
                .listRowInsets(.init())
            
            LabeledContent("Characters Read") {
                Text(viewModel.summary.charactersRead.formatted(.number))
                    .monospacedDigit()
            }
            LabeledContent("Reading Speed") {
                Text("\(viewModel.summary.readingSpeed.formatted(.number)) / h")
                    .monospacedDigit()
            }
            if viewModel.selectedTotal == nil {
                LabeledContent("Total Time") {
                    Text(viewModel.summary.readingTime.formattedDuration)
                        .monospacedDigit()
                }
            }
        }
    }
    
    @ViewBuilder
    private var booksSection: some View {
        if !viewModel.books.isEmpty {
            Section("Books") {
                ForEach(viewModel.books.prefix(viewModel.visibleBookCount)) { book in
                    NavigationLink {
                        StatisticsEditView(book: book.metadata)
                            .onDisappear {
                                viewModel.load()
                            }
                    } label: {
                        BookStatisticsRow(
                            book: book,
                            maxReadingTime: viewModel.books.first?.readingTime ?? 0
                        )
                    }
                }
                if viewModel.visibleBookCount < viewModel.books.count {
                    Button("Show More") {
                        withAnimation {
                            viewModel.visibleBookCount += 5
                        }
                    }
                }
            }
        }
    }
}

private struct BookStatisticsRow: View {
    let book: BookStatistics
    let maxReadingTime: Double
    @State private var availableWidth: CGFloat = 0
    
    private let coverAspectRatio: CGFloat = 0.709
    private let cornerRadius: CGFloat = 4
    
    private var barFraction: Double {
        guard maxReadingTime > 0 else {
            return 0
        }
        return min(1, book.readingTime / maxReadingTime)
    }
    
    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: book.metadata.coverURL, maxPixelSize: 120) { image in
                image
                    .resizable()
                    .aspectRatio(coverAspectRatio, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            } placeholder: {
                CoverFallback(title: book.metadata.displayTitle, aspectRatio: coverAspectRatio, cornerRadius: cornerRadius)
            }
            .frame(width: 34)
            
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    if book.isDeleted {
                        Image(systemName: "trash")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text(book.metadata.displayTitle)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
                HStack(spacing: 6) {
                    Capsule()
                        .fill(Color(.tertiaryLabel))
                        .frame(height: 5)
                        .frame(maxWidth: availableWidth * 0.7 * barFraction, alignment: .leading)
                    Text(book.readingTime.formattedDuration)
                        .font(.footnote)
                        .foregroundStyle(Color(.tertiaryLabel))
                        .monospacedDigit()
                        .fixedSize()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
