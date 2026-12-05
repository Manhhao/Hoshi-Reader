//
//  SasayakiSettingsView.swift
//  Hoshi Reader
//
//  Copyright © 2026 Manhhao.
//  SPDX-License-Identifier: GPL-3.0-or-later
//

import SwiftUI

struct SasayakiSettingsView: View {
    @Environment(UserConfig.self) var userConfig
    var body: some View {
        @Bindable var userConfig = userConfig
        List {
            Section {
                Toggle("Enable", isOn: $userConfig.enableSasayaki)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Listen to audiobooks and read along with highlighted text.")
                    if userConfig.enableSasayaki {
                        Text("An audiobook (**.mp3**/**.m4b**) and subtitles are needed. Subtitles can be transcribed on supported devices (iOS 26+ and at least an A14/M1 processor) or imported as a pre-generated **.srt**.")
                        Text("Long press a book and choose **Match**.")
                        Text("Select the audiobook under **Transcription** or an **.srt** under **Subtitles**, and press **Match**.")
                        Text("You can now open the book and choose **Sasayaki** from the context menu.")
                        Text("Load the audiobook and press play, lines will be highlighted as the audiobook plays.")
                        Text("**[More...](https://github.com/Manhhao/Hoshi-Reader/blob/main/SASAYAKI.md)**")
                    }
                }
            }
            
            if userConfig.enableSasayaki {
                Section("Settings") {
                    Toggle("Show Sasayaki Toggle", isOn: $userConfig.readerShowSasayakiToggle)
                    Toggle("Auto-Scroll", isOn: $userConfig.sasayakiAutoScroll)
                    Toggle("Auto-Pause on Lookup", isOn: $userConfig.sasayakiAutoPause)
                    Toggle("Pause on Images", isOn: $userConfig.sasayakiImagePause)
                    if userConfig.sasayakiImagePause {
                        HStack {
                            Text("Pause Duration")
                            Spacer()
                            Text("\(Int(userConfig.sasayakiImagePauseDuration))s")
                                .fontWeight(.semibold)
                            Stepper("", value: $userConfig.sasayakiImagePauseDuration, in: 1...30, step: 1)
                                .labelsHidden()
                        }
                    }
                }
                
                Section("Paragraph Mode") {
                    Toggle("Advance on Page Turn", isOn: $userConfig.sasayakiPageAdvance)
                }
                
                Section("Control Bar") {
                    Toggle("Show Control Bar", isOn: Bindable(userConfig).sasayakiShowControlBar)
                    if userConfig.sasayakiShowControlBar {
                        Toggle("Always Show Control Bar", isOn: Bindable(userConfig).sasayakiAlwaysShowControlBar)
                        HStack {
                            Text("Control Bar Side")
                            Spacer()
                            Picker("", selection: Bindable(userConfig).sasayakiControlBarSide) {
                                Text("Left").tag(SasayakiControlBarSide.left)
                                Text("Right").tag(SasayakiControlBarSide.right)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 120)
                        }
                    }
                }
                
                Section {
                    Toggle("Show Skip (±15s) Controls", isOn: $userConfig.sasayakiSkipControls)
                } header: {
                    Text("Command Center")
                } footer: {
                    Text("Skip Controls will replace Next/Previous Cue controls as media controls.")
                }
                
                Section {
                    HStack {
                        Text("Highlight Style")
                        Spacer()
                        Picker("", selection: $userConfig.sasayakiHighlightStyle) {
                            Text("Background").tag(SasayakiHighlightStyle.background)
                            Text("Underline").tag(SasayakiHighlightStyle.underline)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 200)
                    }
                    if userConfig.sasayakiHighlightStyle == .underline {
                        VStack {
                            HStack {
                                Text("Thickness")
                                Spacer()
                                Text(String(format: "%gpx", userConfig.sasayakiUnderlineThickness))
                                    .monospacedDigit()
                                    .fontWeight(.semibold)
                            }
                            Slider(value: $userConfig.sasayakiUnderlineThickness, in: 0.5...2.5, step: 0.25)
                        }
                    }
                }
                
                Section("Light Theme") {
                    ColorPicker("Text Color", selection: $userConfig.sasayakiTextColor)
                    if userConfig.sasayakiHighlightStyle == .underline {
                        ColorPicker("Underline Color", selection: $userConfig.sasayakiUnderlineColor)
                    } else {
                        ColorPicker("Background Color", selection: $userConfig.sasayakiBackgroundColor)
                    }
                }
                
                Section("Dark Theme") {
                    ColorPicker("Text Color", selection: $userConfig.sasayakiDarkTextColor)
                    if userConfig.sasayakiHighlightStyle == .underline {
                        ColorPicker("Underline Color", selection: $userConfig.sasayakiDarkUnderlineColor)
                    } else {
                        ColorPicker("Background Color", selection: $userConfig.sasayakiDarkBackgroundColor)
                    }
                }
            }
        }
        .navigationTitle("Sasayaki")
    }
}
