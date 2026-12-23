// MARK: - SettingsView.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import SwiftUI

/// The content of the settings window, from the parts of SettingsKit.
struct SettingsView: View {
    /// Called after a change that the main window has to show.
    let changed: () -> Void

    @AppStorage(Settings.Key.defaultView.rawValue) private var defaultView = ReportKind.easy.name
    @AppStorage(Settings.Key.fontSize.rawValue) private var fontSize = TextSize.normal
    @AppStorage(Settings.Key.showAdditionalViews.rawValue) private var showAdditionalViews = true
    @AppStorage(Settings.Key.usesLocalTime.rawValue) private var usesLocalTime = false
    @AppStorage(Settings.Key.isFullParsing.rawValue) private var isFullParsing = false
    @AppStorage(Settings.Key.selectsFields.rawValue) private var selectsFields = false
    @AppStorage(Settings.Key.displayCaptions.rawValue) private var displayCaptions = "Command"
    @AppStorage(Settings.Key.ebuQcCards.rawValue) private var ebuQcCards = false
    @AppStorage(Settings.Key.graphAdmShowTrackUIDs.rawValue) private var showTrackUIDs = false
    @AppStorage(Settings.Key.graphAdmShowChannelFormats.rawValue) private var showChannelFormats = false

    /// The two settings of the graph, as one choice.
    private enum GraphAdm: Hashable { case neither, trackUIDs, channelFormats, both }

    private var graphAdm: Binding<GraphAdm> {
        Binding {
            switch (showTrackUIDs, showChannelFormats) {
            case (false, false): .neither
            case (true, false): .trackUIDs
            case (false, true): .channelFormats
            case (true, true): .both
            }
        } set: {
            showTrackUIDs = $0 == .trackUIDs || $0 == .both
            showChannelFormats = $0 == .channelFormats || $0 == .both
        }
    }

    private var views: [(name: String, title: String)] {
        [(ReportKind.easy.name, "Basic"), (ReportKind.list.name, "List"), (ReportKind.compare.name, "Compare")]
            + CoreInformation.otherViews.map { ($0.kind.name, $0.title) }
    }

    var body: some View {
        SettingsPage(spacing: SettingsMetrics.tableSectionSpacing, padding: SettingsMetrics.tablePagePadding) {
            VStack(alignment: .leading, spacing: 10) {  // two tables, one section
                SettingsSection("General") {
                    SettingsRow("Default view") {
                        Picker("Default view", selection: $defaultView) {
                            ForEach(views, id: \.name) { view in
                                Text(view.title).tag(view.name)
                                    .selectionDisabled(!showAdditionalViews && ReportKind(name: view.name).isAdditional)
                            }
                        }
                        .labelsHidden().frame(width: 240)  // some formats have very long names
                    }
                    // The default view must stay reachable: the two settings can not contradict each other.
                    SettingsDescribedToggle("Show additional view styles", isOn: $showAdditionalViews,
                                            isEnabled: !ReportKind(name: defaultView).isAdditional)
                    SettingsRow("Font size") {
                        StandardStepper(value: $fontSize, range: TextSize.range, unit: "pt")
                    }
                    SettingsDescribedToggle("Field selection in list-based views", isOn: $selectsFields)
                    SettingsDescribedToggle("Use this Mac's local time zone for dates",
                                            description: "Formats used by other applications, such as XML and JSON, always retain their original UTC-based date format.",
                                            isOn: $usesLocalTime)
                }
                SettingsTable {
                    SettingsDescribedToggle("Complete file parsing",
                                            description: "Read the entirety of the input instead of sampling it. Under certain circumstances, this can give more exact values, but will take noticeably longer to process.",
                                            isOn: $isFullParsing)
                }
            }
            SettingsSection("Advanced") {
                SettingsRow("Handling of 608/708 streams") {
                    Picker("Handling of 608/708 streams", selection: $displayCaptions) {
                        Text("When content is detected").tag("Content")
                        Text("When content or a command is detected").tag("Command")
                        Text("Even when no content or command is detected").tag("Stream")
                    }
                    .labelsHidden().fixedSize()
                }
                SettingsDescribedToggle("Link conformance messages to EBU QC tests in HTML",
                                        description: "Exported HTML files also load each test's card image from qc.ebu.io when opened.",
                                        isOn: $ebuQcCards)
                SettingsRow("Graph ADM format") {
                    Picker("Graph ADM format", selection: graphAdm) {
                        Text("Select…").tag(GraphAdm.neither)
                        Text("Show TrackUIDs").tag(GraphAdm.trackUIDs)
                        Text("Show ChannelFormats").tag(GraphAdm.channelFormats)
                        Text("Show Both").tag(GraphAdm.both)
                    }
                    .labelsHidden().fixedSize()
                }
            }
        }
        .settingsTableStyle(.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: fontSize) { TextSize.changed() }
        .onChange(of: selectsFields) { NotificationCenter.default.post(name: ReportOutline.selectionSettingDidChange, object: nil) }
        .onChange(of: [showAdditionalViews, usesLocalTime, ebuQcCards, showTrackUIDs, showChannelFormats]) { changed() }
    }
}
