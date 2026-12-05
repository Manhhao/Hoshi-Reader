//
//  AnkiSyncManager+MediaQueue.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import Foundation

extension AnkiSyncManager {
    var mediaFiles: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: mediaDirectory, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return files.sorted { Self.creationDate($0) < Self.creationDate($1) }
    }
    
    func queueMedia(_ data: Data, kind: String, ext: String, fallback: String) -> String? {
        guard !data.isEmpty else {
            return nil
        }
        
        let filename = Self.mediaFilename(kind: kind, data: data, ext: ext, fallback: fallback)
        guard !uploadedMedia.contains(filename) else {
            return filename
        }
        
        let file = mediaDirectory.appendingPathComponent(filename)
        if !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
            try? data.write(to: file)
        }
        queuedMedia = mediaFiles.count
        return filename
    }
    
    func uploadMedia(client: AnkiSyncClient, first: [String]) async throws {
        while true {
            let files = mediaFiles
            let batch = Array((files.filter { first.contains($0.lastPathComponent) } + files.filter { !first.contains($0.lastPathComponent) }).prefix(Self.mediaBatchSize))
            guard !batch.isEmpty else {
                return
            }
            
            let processed = try await client.uploadMedia(batch)
            guard processed == batch.count else {
                throw AnkiSyncError.message(String(localized: "Uploaded \(processed) of \(batch.count) files"))
            }
            for file in batch {
                try? FileManager.default.removeItem(at: file)
                uploadedMedia.insert(file.lastPathComponent)
            }
        }
    }
    
    func clearMedia() {
        for file in mediaFiles {
            try? FileManager.default.removeItem(at: file)
        }
        uploadedMedia.removeAll()
        queuedMedia = 0
    }
    
    private static func mediaFilename(kind: String, data: Data, ext: String, fallback: String) -> String {
        let ext = ext.lowercased()
        let valid = !ext.isEmpty && ext.count <= 8 && ext.unicodeScalars.allSatisfy { $0.isASCII && CharacterSet.alphanumerics.contains($0) }
        return "hoshi_\(kind)_\(data.sha1).\(valid ? ext : fallback)"
    }
    
    private static func creationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }
}
