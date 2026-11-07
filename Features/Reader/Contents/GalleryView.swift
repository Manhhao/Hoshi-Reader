//
//  GalleryView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI

struct GalleryView: View {
    let images: [URL]
    let backgroundColor: Color
    
    @State private var position: Int?
    @State private var showsViewer = false
    @Namespace private var namespace
    
    var body: some View {
        if images.isEmpty {
            ContentUnavailableView("No Images", systemImage: "photo.on.rectangle")
        } else {
            carousel
                .fullScreenCover(isPresented: $showsViewer) {
                    FullscreenImageView(url: images[position ?? 0], backgroundColor: backgroundColor) {
                        showsViewer = false
                    }
                    .navigationTransition(.zoom(sourceID: position ?? 0, in: namespace))
                }
        }
    }
    
    private var carousel: some View {
        let current = position ?? 0
        return VStack(spacing: 10) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(images.indices, id: \.self) { index in
                        CoverImage(url: images[index], maxPixelSize: 1600, cached: false) {
                            $0.resizable().scaledToFit()
                        } placeholder: {
                            Color.clear
                        }
                        .matchedTransitionSource(id: index, in: namespace)
                        .padding(.horizontal, 16)
                        .containerRelativeFrame(.horizontal)
                        .onTapGesture {
                            showsViewer = true
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $position)
            .scrollIndicators(.hidden)
            .clipped()
            
            Text("\(current + 1) / \(images.count)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            
            GalleryStrip(images: images, selection: Binding { current } set: { position = $0 })
        }
        .padding(.bottom, 8)
    }
}

private struct GalleryStrip: View {
    let images: [URL]
    @Binding var selection: Int
    
    var body: some View {
        ScrollViewReader { proxy in
            GeometryReader { geometry in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 4) {
                        ForEach(images.indices, id: \.self) { index in
                            CoverImage(url: images[index], maxPixelSize: 200) {
                                $0.resizable().scaledToFill()
                            } placeholder: {
                                Color.secondary.opacity(0.1)
                            }
                            .frame(width: 36, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                            .contentShape(Rectangle())
                            .overlay {
                                RoundedRectangle(cornerRadius: 3)
                                    .stroke(.primary, lineWidth: index == selection ? 2 : 0)
                            }
                            .opacity(index == selection ? 1 : 0.6)
                            .id(index)
                            .onTapGesture {
                                selection = index
                            }
                        }
                    }
                    .padding(.horizontal)
                    .frame(minWidth: geometry.size.width)
                }
                .scrollIndicators(.hidden)
            }
            .frame(height: 54)
            .onChange(of: selection) { _, index in
                withAnimation {
                    proxy.scrollTo(index, anchor: .center)
                }
            }
        }
    }
}
