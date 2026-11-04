//
//  Book.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import Foundation

enum SortOption: String, CaseIterable, Identifiable {
    case recent = "Recent"
    case title = "Title"
    
    var id: String { self.rawValue }
}

nonisolated struct BookMetadata: Codable, Identifiable, Hashable {
    let id: UUID
    let title: String
    let author: String?
    var epub: String?
    var cover: String?
    let folder: String
    var lastAccess: Date
    var renamedTitle: String?
    var modified: Int64?
    var characterCount: Int?
    var shelves: [String: Timestamped<Bool>]?
    var completed: Timestamped<Int64?>?
    var displayTitle: String { renamedTitle ?? title }
    var isCompleted: Bool { completed?.value != nil }
    var completionDate: Date? { completed?.value.flatMap { $0 > 0 ? Date(milliseconds: $0) : nil } }
    
    init(id: UUID = UUID(), title: String, author: String? = nil, epub: String? = nil, cover: String?, folder: String, lastAccess: Date) {
        self.id = id
        self.title = title
        self.author = author
        self.epub = epub
        self.cover = cover
        self.folder = folder
        self.lastAccess = lastAccess
    }
}

nonisolated struct Bookmark: Codable {
    let chapterIndex: Int
    let progress: Double
    let characterCount: Int
    var lastModified: Date?
}

nonisolated struct BookInfo: Codable {
    let characterCount: Int
    let chapterInfo: [String: ChapterInfo]
    let images: [String]?
    let imagePages: [String: ImagePage]?
    
    struct ImagePage: Codable {
        let wide: Bool
        let blank: Bool
        let path: String
    }
    
    struct ChapterInfo: Codable {
        let spineIndex: Int?
        let currentTotal: Int
        let chapterCount: Int
        var fragmentOffsets: [String: Int]?
    }
    
    func resolveCharacterPosition(_ characterCount: Int) -> (spineIndex: Int, progress: Double)? {
        let clamped = max(0, min(characterCount, self.characterCount - 1))
        for chapter in chapterInfo.values {
            guard let spineIndex = chapter.spineIndex, chapter.chapterCount > 0 else {
                continue
            }
            let start = chapter.currentTotal
            let end = start + chapter.chapterCount
            if clamped >= start && clamped < end {
                let progress = Double(clamped - start) / Double(chapter.chapterCount)
                return (spineIndex, progress)
            }
        }
        return nil
    }
}

nonisolated struct BookShelf: Codable, Equatable {
    let name: String
    var bookIds: [UUID]
}
