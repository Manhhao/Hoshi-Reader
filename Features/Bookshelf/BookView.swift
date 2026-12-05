//
//  BookView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI

struct BookView: View {
    let book: BookMetadata
    let progress: Double
    var isSelecting: Bool = false
    var isSelected: Bool = false
    var isRemoved: Bool = false
    var downloadProgress: Double? = nil
    
    var body: some View {
        VStack(spacing: 6) {
            BookCover(
                book: book,
                progress: progress,
                isSelecting: isSelecting,
                isSelected: isSelected
            )
            
            VStack(alignment: .leading, spacing: 3) {
                book.titleText(removed: isRemoved)
                    .font(.system(size: 16))
                    .lineLimit(downloadProgress == nil ? 2 : 1)
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                if let downloadProgress {
                    DownloadProgress(value: downloadProgress)
                }
            }
            .frame(height: 40, alignment: .top)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct BookRow: View {
    @Environment(\.displayScale) private var displayScale
    let book: BookMetadata
    let progress: Double
    var isSelecting: Bool = false
    var isSelected: Bool = false
    var isRemoved: Bool = false
    var downloadProgress: Double? = nil
    
    var body: some View {
        HStack(spacing: 14) {
            BookCover(book: book)
                .frame(width: 48)
                .colorMultiply(Color(white: isSelecting && !isSelected ? 0.7 : 1))
                .animation(.easeOut(duration: 0.2), value: isSelecting && !isSelected)
            
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    book.titleText(removed: isRemoved)
                        .font(.system(size: 16))
                        .lineLimit(2)
                    
                    if let downloadProgress {
                        DownloadProgress(value: downloadProgress)
                    } else if let author = book.author, !author.isEmpty {
                        Text(author)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                
                ZStack(alignment: .trailing) {
                    Text(String(format: "%.0f%%", progress * 100))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .opacity(isSelecting ? 0 : 1)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isSelected ? .white : Color(.tertiaryLabel), .blue)
                        .opacity(isSelecting ? 1 : 0)
                }
            }
            .frame(maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(.separator)
                    .frame(height: 1 / displayScale)
            }
        }
        .padding(.top, 10)
    }
}

struct BookCover: View {
    @Environment(UserConfig.self) private var userConfig
    @Environment(\.displayScale) private var displayScale
    let book: BookMetadata
    var progress: Double? = nil
    var isSelecting: Bool = false
    var isSelected: Bool = false
    @State private var coverWidth: CGFloat = 0
    
    private let coverAspectRatio: CGFloat = 0.709
    private let shape = RoundedRectangle(cornerRadius: PageBlock.cornerRadius, style: .continuous)
    private var shadowScale: CGFloat { min(1, coverWidth / 120) }
    
    var body: some View {
        VStack(spacing: 8) {
            cover
            
            if let progress {
                HStack(spacing: 8) {
                    ProgressView(value: progress)
                        .tint(.secondary.opacity(0.4))
                    Text(String(format: "%.1f%%", progress * 100))
                        .font(.caption2)
                        .fontWeight(.medium)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
    
    private var cover: some View {
        PageBlockLayout(scale: displayScale) {
            front
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { coverWidth = $0 }
                .background {
                    pages
                }
        }
        .colorMultiply(Color(white: isSelecting && !isSelected ? 0.7 : 1))
        .animation(.easeOut(duration: 0.2), value: isSelecting && !isSelected)
        .overlay(alignment: .topTrailing) {
            if isSelected {
                checkmark(color: .blue)
                    .padding(6)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !isSelecting, let progress, book.isCompleted || progress >= 0.999 {
                checkmark(color: Color(white: 0.6))
                    .padding(6)
            }
        }
    }
    
    private var front: some View {
        CoverImage(url: userConfig.bookshelfCoverMode == .hide ? nil : book.coverURL, maxPixelSize: 768) { image in
            image
                .resizable()
                .aspectRatio(coverAspectRatio, contentMode: .fit)
                .coverBlur(userConfig.bookshelfCoverMode == .blur)
                .clipShape(shape)
        } placeholder: {
            CoverFallback(
                title: book.displayTitle,
                author: book.author,
                aspectRatio: coverAspectRatio,
                cornerRadius: PageBlock.cornerRadius
            )
        }
        .overlay {
            shape.fill(LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.82),
                    .init(color: .black.opacity(0.02), location: 0.9),
                    .init(color: .black.opacity(0.06), location: 0.95),
                    .init(color: .black.opacity(0.12), location: 0.98),
                    .init(color: .black.opacity(0.2), location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            ))
        }
        .overlay {
            shape.fill(LinearGradient(colors: [.white.opacity(0.16), .clear, .clear, .white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay {
            shape.strokeBorder(.primary.opacity(0.1), lineWidth: 0.5)
        }
    }
    
    private var pages: some View {
        ZStack {
            PageBlock(face: .silhouette, scale: displayScale)
                .fill(gray(0.8, 0.26))
                .shadow(color: .black.opacity(0.4), radius: 8 * shadowScale, y: 4 * shadowScale)
            PageBlock(face: .side, scale: displayScale)
                .fill(gray(0.94, 0.6))
            PageBlock(face: .bottom, scale: displayScale)
                .fill(LinearGradient(stops: [.init(color: gray(0.88, 0.46), location: 0.94), .init(color: gray(0.72, 0.32), location: 1)], startPoint: .leading, endPoint: .trailing))
            PageBlock(face: .lines, scale: displayScale)
                .stroke(.black.opacity(0.16), lineWidth: 1 / displayScale)
            PageBlock(face: .outline, scale: displayScale)
                .stroke(gray(0.75, 0.27), lineWidth: 1 / displayScale)
        }
    }
    
    private func gray(_ light: CGFloat, _ dark: CGFloat) -> Color {
        Color(UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? dark : light, alpha: 1) })
    }
    
    private func checkmark(color: Color) -> some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 22))
            .foregroundStyle(.white, color)
    }
}

private struct DownloadProgress: View {
    let value: Double
    
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.down.circle")
                .font(.system(.caption, weight: .semibold))
            ProgressView(value: value)
        }
        .foregroundStyle(.secondary)
    }
}

nonisolated private struct PageBlock: Shape {
    enum Face {
        case silhouette, side, bottom, lines, outline
    }
    
    static let cornerRadius: CGFloat = 2
    
    let face: Face
    let scale: CGFloat
    
    static func depth(width: CGFloat, scale: CGFloat) -> CGFloat {
        CGFloat(max(4, Int((width * 0.02 * scale / 2).rounded()) * 2)) / scale
    }
    
    func path(in rect: CGRect) -> Path {
        let left = (rect.minX * scale).rounded() / scale
        let bottom = (rect.maxY * scale).rounded() / scale
        let depth = Self.depth(width: rect.width, scale: scale)
        let pixel = 1 / scale
        let radius = Self.cornerRadius
        
        func corners(_ offset: CGFloat) -> (topLeft: CGPoint, bottomLeft: CGPoint, bottomRight: CGPoint) {
            (
                CGPoint(x: left - offset + radius, y: rect.minY + offset + radius),
                CGPoint(x: left - offset + radius, y: bottom + offset - radius),
                CGPoint(x: rect.maxX - offset - radius, y: bottom + offset - radius)
            )
        }
        
        func point(_ center: CGPoint, _ degrees: Double) -> CGPoint {
            let angle = degrees * .pi / 180
            return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }
        
        let front = corners(0)
        let back = corners(depth)
        return Path { path in
            func arc(_ center: CGPoint, _ from: Double, _ to: Double) {
                path.addArc(center: center, radius: radius, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: to < from)
            }
            
            func line(_ offset: CGFloat) {
                let corner = corners(offset)
                path.move(to: point(corner.topLeft, 225))
                arc(corner.topLeft, 225, 180)
                arc(corner.bottomLeft, 180, 90)
                arc(corner.bottomRight, 90, 45)
            }
            
            switch face {
            case .silhouette:
                path.move(to: point(front.topLeft, 225))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                arc(front.bottomRight, 0, 45)
                arc(back.bottomRight, 45, 90)
                arc(back.bottomLeft, 90, 180)
                arc(back.topLeft, 180, 225)
                path.closeSubpath()
            case .side:
                path.move(to: point(front.topLeft, 225))
                arc(back.topLeft, 225, 180)
                arc(back.bottomLeft, 180, 135)
                arc(front.bottomLeft, 135, 180)
                arc(front.topLeft, 180, 225)
                path.closeSubpath()
            case .bottom:
                path.move(to: point(front.bottomLeft, 135))
                arc(back.bottomLeft, 135, 90)
                arc(back.bottomRight, 90, 45)
                arc(front.bottomRight, 45, 90)
                arc(front.bottomLeft, 90, 135)
                path.closeSubpath()
            case .lines:
                for offset in stride(from: 2 * pixel, to: depth - pixel, by: 2 * pixel) {
                    line(offset - pixel / 2)
                }
            case .outline:
                let edge = depth - pixel / 2
                line(edge)
                let corner = corners(edge)
                for (from, to, degrees) in [(front.topLeft, corner.topLeft, 225.0), (front.bottomLeft, corner.bottomLeft, 135), (front.bottomRight, corner.bottomRight, 45)] {
                    path.move(to: point(from, degrees))
                    path.addLine(to: point(to, degrees))
                }
            }
        }
    }
}

nonisolated private struct PageBlockLayout: Layout {
    let scale: CGFloat
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (cover, depth) = measure(proposal, subviews)
        return CGSize(width: cover.width + depth, height: cover.height + depth)
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: CGPoint(x: bounds.maxX, y: bounds.minY), anchor: .topTrailing, proposal: ProposedViewSize(measure(proposal, subviews).cover))
    }
    
    private func measure(_ proposal: ProposedViewSize, _ subviews: Subviews) -> (cover: CGSize, depth: CGFloat) {
        let estimate = PageBlock.depth(width: proposal.width ?? 0, scale: scale)
        let cover = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width.map { $0 - estimate }, height: proposal.height.map { $0 - estimate }))
        return (cover, PageBlock.depth(width: cover.width, scale: scale))
    }
}

private extension BookMetadata {
    func titleText(removed: Bool) -> Text {
        if removed {
            Text("\(Image(systemName: "archivebox")) \(displayTitle)")
        } else if epub == nil {
            Text("\(Image(systemName: "icloud")) \(displayTitle)")
        } else {
            Text(displayTitle)
        }
    }
}

private extension View {
    @ViewBuilder
    func coverBlur(_ enabled: Bool) -> some View {
        if enabled {
            visualEffect { content, proxy in
                content.blur(radius: proxy.size.width * 0.05, opaque: true)
            }
        } else {
            self
        }
    }
}
