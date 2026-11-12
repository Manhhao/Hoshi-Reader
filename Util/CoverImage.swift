//
//  CoverImage.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI
import ImageIO
import UIKit

struct CoverImage<Content: View, Placeholder: View>: View {
    let url: URL?
    let maxPixelSize: Int
    var cached = true
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder
    
    @State private var image: UIImage?
    
    var body: some View {
        let key = CoverImageKey(url: url, maxPixelSize: maxPixelSize)
        Group {
            if let image = thumbnailCache.object(forKey: key.name) ?? image {
                content(Image(uiImage: image))
            } else {
                placeholder()
            }
        }
        .task(id: key) {
            guard let url else {
                image = nil
                return
            }
            
            let loaded = await ThumbnailDecoder.shared.thumbnail(url: url, maxPixelSize: maxPixelSize, cached: cached)
            guard !Task.isCancelled else {
                return
            }
            
            image = loaded
        }
    }
}

nonisolated(unsafe) private let thumbnailCache = {
    let cache = NSCache<NSString, UIImage>()
    cache.totalCostLimit = 100 * 1024 * 1024
    return cache
}()

nonisolated private struct CoverImageKey: Hashable {
    let path: String?
    let maxPixelSize: Int
    
    init(url: URL?, maxPixelSize: Int) {
        self.path = url?.path(percentEncoded: false)
        self.maxPixelSize = maxPixelSize
    }
    
    var name: NSString {
        "\(path ?? "")|\(maxPixelSize)" as NSString
    }
}

private actor ThumbnailDecoder {
    static let shared = ThumbnailDecoder()
    
    func thumbnail(url: URL, maxPixelSize: Int, cached: Bool) -> UIImage? {
        let key = CoverImageKey(url: url, maxPixelSize: maxPixelSize).name
        if let image = thumbnailCache.object(forKey: key) {
            return image
        }
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            return nil
        }
        
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        
        let image = UIImage(cgImage: cgImage)
        if cached {
            thumbnailCache.setObject(image, forKey: key, cost: cgImage.bytesPerRow * cgImage.height)
        }
        return image
    }
}

struct CoverFallback: View {
    let title: String
    var author: String? = nil
    var aspectRatio: CGFloat = 0.709
    var cornerRadius: CGFloat = 6
    
    private var gradient: LinearGradient {
        let hash = title.utf8.reduce(UInt64(0xcbf29ce484222325)) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
        let hue = Double(hash % 3600) / 3600
        let brightness = 0.6
        return LinearGradient(
            colors: [
                Color(hue: hue, saturation: 0.42, brightness: brightness),
                Color(hue: (hue + 0.06).truncatingRemainder(dividingBy: 1), saturation: 0.58, brightness: brightness * 0.61)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
    
    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / 150
            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 15 * scale, weight: .semibold))
                    .lineLimit(5)
                
                Spacer(minLength: 12 * scale)
                
                if let author, !author.isEmpty {
                    Text(author)
                        .font(.system(size: 12 * scale, weight: .medium))
                        .lineLimit(2)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.6)
            .foregroundStyle(.white)
            .padding([.horizontal, .bottom], 12 * scale)
            .padding(.top, 20 * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(gradient, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
    }
}
