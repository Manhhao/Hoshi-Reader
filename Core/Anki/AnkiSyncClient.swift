//
//  AnkiSyncClient.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import Foundation
import libzstd
import ZIPFoundation

final class AnkiSyncClient {
    static let clientVersion = "26.08,898902cd,ios"
    static let platformVersion: String = {
        var info = utsname()
        uname(&info)
        let model = withUnsafeBytes(of: info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let version = os.patchVersion == 0 ? "\(os.majorVersion).\(os.minorVersion)" : "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        return "anki,26.08 (898902cd),ios:261006.1:\(model.replacingOccurrences(of: ",", with: ".")):\(version)"
    }()
    
    private(set) var endpoint: URL
    private(set) var hkey: String
    private var sessionKey = AnkiSyncClient.newSessionKey()
    
    init(endpoint: URL, hkey: String = "") {
        self.endpoint = endpoint
        self.hkey = hkey
    }
    
    func login(username: String, password: String) async throws {
        hkey = ""
        let response: [String: String] = try await request("sync/hostKey", ["u": username, "p": password])
        hkey = response["key"] ?? ""
    }
    
    func meta() async throws -> AnkiSyncMeta {
        try await request("sync/meta", ["v": 11, "cv": Self.platformVersion])
    }
    
    func download(to destination: URL, retry: Bool = true) async throws {
        let (file, response) = try await URLSession.shared.download(for: urlRequest("sync/download", body: Data("{}".utf8)), delegate: AnkiSyncRedirects.shared)
        defer { try? FileManager.default.removeItem(at: file) }
        
        if try check(response, redirect: retry) {
            return try await download(to: destination, retry: false)
        }
        try Self.decompress(from: file, to: destination)
    }
    
    func pull(minUsn: Int) async throws -> AnkiSyncPull {
        sessionKey = Self.newSessionKey()
        let graves: AnkiSyncGraves = try await request("sync/start", ["minUsn": minUsn, "lnewer": false, "graves": NSNull()])
        let changes: AnkiSyncChanges = try await request("sync/applyChanges", ["changes": ["models": [], "decks": [[], []], "tags": []]])
        
        var notes: [AnkiSyncNote] = []
        var cards: [AnkiSyncCard] = []
        var chunk = AnkiSyncChunk(done: false, notes: nil, cards: nil)
        while !chunk.done {
            chunk = try await request("sync/chunk", ["_pad": NSNull()])
            notes += chunk.notes ?? []
            cards += chunk.cards ?? []
        }
        
        _ = try await send("sync/abort", body: Data("{}".utf8))
        return AnkiSyncPull(graves: graves, noteTypes: changes.models, decks: changes.decks.first ?? [], notes: notes, cards: cards)
    }
    
    func mediaBegin() async throws -> Int {
        let response: AnkiSyncMediaResponse<AnkiSyncMediaBegin> = try await request("msync/begin", ["v": Self.platformVersion])
        return try response.result().usn
    }
    
    func uploadMedia(_ files: [URL]) async throws -> Int {
        let archive = try Archive(accessMode: .create)
        var meta: [[String]] = []
        for (index, file) in files.enumerated() {
            try Self.addEntry(to: archive, path: "\(index)", data: Data(contentsOf: file))
            meta.append([file.lastPathComponent, "\(index)"])
        }
        try Self.addEntry(to: archive, path: "_meta", data: JSONSerialization.data(withJSONObject: meta))
        
        let data = try await send("msync/uploadChanges", body: archive.data!)
        return try JSONDecoder().decode(AnkiSyncMediaResponse<[Int]>.self, from: data).result()[0]
    }
    
    private func request<T: Decodable>(_ method: String, _ body: [String: Any]) async throws -> T {
        let data = try await send(method, body: JSONSerialization.data(withJSONObject: body))
        return try JSONDecoder().decode(T.self, from: data)
    }
    
    private func send(_ method: String, body: Data, retry: Bool = true) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: urlRequest(method, body: body), delegate: AnkiSyncRedirects.shared)
        if try check(response, redirect: retry) {
            return try await send(method, body: body, retry: false)
        }
        guard let result = try? Self.decompress(data) else {
            throw AnkiSyncError.invalidResponse
        }
        return result
    }
    
    private func urlRequest(_ method: String, body: Data) throws -> URLRequest {
        let header = try JSONSerialization.data(withJSONObject: ["v": 11, "k": hkey, "c": Self.clientVersion, "s": sessionKey])
        
        var request = URLRequest(url: endpoint.appending(path: method))
        request.httpMethod = "POST"
        request.httpBody = Self.compress(body)
        request.setValue(String(decoding: header, as: UTF8.self), forHTTPHeaderField: "anki-sync")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 60
        return request
    }
    
    private func check(_ response: URLResponse, redirect: Bool) throws -> Bool {
        let response = response as! HTTPURLResponse
        switch response.statusCode {
        case 200:
            return false
        case 308 where redirect:
            guard let location = response.value(forHTTPHeaderField: "Location").flatMap(URL.init(string:)) else {
                throw AnkiSyncError.server(308)
            }
            endpoint = location
            return true
        case 403:
            throw AnkiSyncError.authFailed
        case 409:
            throw AnkiSyncError.conflict
        default:
            throw AnkiSyncError.server(response.statusCode)
        }
    }
    
    private static func newSessionKey() -> String {
        String((0..<8).map { _ in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".randomElement()! })
    }
    
    private static func addEntry(to archive: Archive, path: String, data: Data) throws {
        try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .none) { position, size in
            data.subdata(in: Int(position)..<Int(position) + size)
        }
    }
    
    static func compress(_ data: Data) -> Data {
        let bound = ZSTD_compressBound(data.count)
        var result = Data(count: bound)
        let size = result.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                ZSTD_compress(dst.baseAddress, bound, src.baseAddress, src.count, 3)
            }
        }
        result.count = size
        return result
    }
    
    static func decompress(_ data: Data) throws -> Data {
        let dctx = ZSTD_createDCtx()!
        defer { ZSTD_freeDCtx(dctx) }
        
        var result = Data()
        try decompress(data, context: dctx) { result.append($0) }
        return result
    }
    
    static func decompress(from source: URL, to destination: URL) throws {
        let dctx = ZSTD_createDCtx()!
        defer { ZSTD_freeDCtx(dctx) }
        
        FileManager.default.createFile(atPath: destination.path(percentEncoded: false), contents: nil)
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        
        while let chunk = try input.read(upToCount: ZSTD_DStreamInSize()), !chunk.isEmpty {
            try decompress(chunk, context: dctx) { try output.write(contentsOf: $0) }
        }
    }
    
    private static func decompress(_ data: Data, context: OpaquePointer, write: (Data) throws -> Void) throws {
        let blockSize = ZSTD_DStreamOutSize()
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: blockSize)
        defer { dst.deallocate() }
        
        try data.withUnsafeBytes { src in
            var input = ZSTD_inBuffer(src: src.baseAddress, size: src.count, pos: 0)
            var output = ZSTD_outBuffer(dst: dst, size: blockSize, pos: 0)
            repeat {
                output.pos = 0
                let ret = ZSTD_decompressStream(context, &output, &input)
                guard ZSTD_isError(ret) == 0 else {
                    throw AnkiSyncError.zstd
                }
                try write(Data(bytes: dst, count: output.pos))
            } while input.pos < input.size || output.pos == blockSize
        }
    }
}

nonisolated private final class AnkiSyncRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = AnkiSyncRedirects()
    
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum AnkiSyncError: LocalizedError, Equatable {
    case authFailed
    case conflict
    case server(Int)
    case message(String)
    case zstd
    case invalidResponse
    case legacyBackup
    
    var errorDescription: String? {
        switch self {
        case .authFailed: String(localized: "Login expired. Log in again.")
        case .conflict: String(localized: "Another device is syncing. Try again later.")
        case .server(let status): String(localized: "Sync server error (\(status))")
        case .message(let message): message
        case .zstd: String(localized: "Failed to decompress database")
        case .invalidResponse: String(localized: "Invalid response")
        case .legacyBackup: String(localized: "This backup uses the legacy format. In Anki, export again with 'Support older Anki versions' turned off.")
        }
    }
}

struct AnkiSyncMeta: Decodable {
    let mod: Int64
    let scm: Int64
    let usn: Int
    let msg: String
    let cont: Bool
}

struct AnkiSyncPull {
    let graves: AnkiSyncGraves
    let noteTypes: [AnkiSyncNoteType]
    let decks: [AnkiSyncDeck]
    let notes: [AnkiSyncNote]
    let cards: [AnkiSyncCard]
}

struct AnkiSyncGraves: Decodable {
    let cards: [Int64]
    let notes: [Int64]
    let decks: [Int64]
}

struct AnkiSyncChanges: Decodable {
    let models: [AnkiSyncNoteType]
    let decks: [[AnkiSyncDeck]]
}

struct AnkiSyncNoteType: Decodable {
    let id: Int64
    let name: String
}

struct AnkiSyncDeck: Decodable {
    let id: Int64
    let name: String
}

struct AnkiSyncChunk: Decodable {
    let done: Bool
    let notes: [AnkiSyncNote]?
    let cards: [AnkiSyncCard]?
}

struct AnkiSyncNote: Decodable {
    let id: Int64
    let mid: Int64
    let fields: String
    
    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        id = try container.decode(Int64.self)
        _ = try container.decode(String.self)
        mid = try container.decode(Int64.self)
        _ = try container.decode(Int64.self)
        _ = try container.decode(Int64.self)
        _ = try container.decode(String.self)
        fields = try container.decode(String.self)
    }
}

struct AnkiSyncCard: Decodable {
    let id: Int64
    let nid: Int64
    let did: Int64
    let odid: Int64
    
    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        id = try container.decode(Int64.self)
        nid = try container.decode(Int64.self)
        did = try container.decode(Int64.self)
        for _ in 0..<12 {
            _ = try container.decode(Int64.self)
        }
        odid = try container.decode(Int64.self)
    }
}

struct AnkiSyncMediaResponse<T: Decodable>: Decodable {
    let data: T?
    let err: String
    
    func result() throws -> T {
        guard err.isEmpty, let data else {
            throw AnkiSyncError.message(err)
        }
        return data
    }
}

struct AnkiSyncMediaBegin: Decodable {
    let usn: Int
}
