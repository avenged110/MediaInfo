// MARK: - Settings.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import AppKit

/// What the core offers. The reader tells it right after the start.
@MainActor
enum CoreInformation {
    private(set) static var version = ""
    private static var formats: [OutputFormat] = []

    static func set(_ information: ReaderInformation) {
        version = information.version
        formats = information.formats
    }

    /// The formats that have no view of their own.
    static var libraryFormats: [OutputFormat] { formats.filter { !["Text", "HTML", OutputFormat.graph].contains($0.name) } }

    /// Everything after the three toolbar views, in the order of the menus.
    static var otherViews: [(kind: ReportKind, title: String)] {
        [(.text, "Text"), (.html, "HTML")] + libraryFormats.map { (.format($0.name), $0.title) } + [(.graph, "Graph")]
    }
}

extension ReportKind {
    /// Without a button of its own in the toolbar: in the menu of the additional styles.
    nonisolated var isAdditional: Bool {
        switch self {
        case .easy, .list, .compare: false
        case .text, .html, .graph, .format: true
        }
    }
}

/// The settings, under the names that the original app uses.
@MainActor
enum Settings {
    enum Key: String {
        case defaultView, textSize, displayCaptions, ebuQcCards, graphAdmShowTrackUIDs, graphAdmShowChannelFormats, exportFormat
        case showAdditionalViews, usesLocalTime, selectsFields, fontSize, isFullParsing  // ours, not in the original
    }

    static func register() {
        // What is now called "List" was "Tree" until build 4.
        if string(.defaultView) == "Tree" { set(.defaultView, ReportKind.list.name) }
        // Until build 10, the font size was one of seven steps, from -3 to 3.
        let old = UserDefaults.standard
        if let step = old.object(forKey: Key.textSize.rawValue) as? Int {
            if old.object(forKey: Key.fontSize.rawValue) == nil { set(.fontSize, [8, 10, 12, 13, 16, 20, 26][min(max(step, -3), 3) + 3]) }
            old.removeObject(forKey: Key.textSize.rawValue)
        }
        UserDefaults.standard.register(defaults: [
            Key.defaultView.rawValue: ReportKind.easy.name, Key.fontSize.rawValue: TextSize.normal,
            Key.displayCaptions.rawValue: "Command", Key.exportFormat.rawValue: "Text",
            Key.showAdditionalViews.rawValue: true,
        ])
        // Until build 24, the largest size was 26.
        if let size = old.object(forKey: Key.fontSize.rawValue) as? Int, size > TextSize.range.upperBound { set(.fontSize, TextSize.range.upperBound) }
        // Until build 5, an additional style could be the default view while these were off. "Text" is one since build 10.
        if ReportKind(name: string(.defaultView)).isAdditional, !bool(.showAdditionalViews) { set(.showAdditionalViews, true) }
    }

    static func string(_ key: Key) -> String { UserDefaults.standard.string(forKey: key.rawValue) ?? "" }
    static func bool(_ key: Key) -> Bool { UserDefaults.standard.bool(forKey: key.rawValue) }
    static func set(_ key: Key, _ value: Any) { UserDefaults.standard.set(value, forKey: key.rawValue) }

    /// The settings that change reports, as options of the core. All are off by default, there and here.
    static var switches: [String: Bool] {
        ["Conformance_EbuQcCards": bool(.ebuQcCards), "Graph_Adm_ShowTrackUIDs": bool(.graphAdmShowTrackUIDs),
         "Graph_Adm_ShowChannelFormats": bool(.graphAdmShowChannelFormats)]
    }

    static var dates: DateStyle? { bool(.usesLocalTime) ? DateStyle() : nil }
}

/// Font size of the reports, in points.
@MainActor
enum TextSize {
    static let didChange = Notification.Name("TextSizeDidChange")
    static let normal = 13, range = 8...20

    private static var points: Int {
        min(max(UserDefaults.standard.integer(forKey: Settings.Key.fontSize.rawValue), range.lowerBound), range.upperBound)
    }

    static func changed() {
        fonts = nil
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static var factor: CGFloat { CGFloat(points) / CGFloat(normal) }

    static let normalFont = NSFont.systemFont(ofSize: CGFloat(normal))
    static var font: NSFont { current.regular }
    static var boldFont: NSFont { current.bold }
    static var fixedPitchFont: NSFont { scaled(.userFixedPitchFont(ofSize: 0)) }

    /// Kept, because tables ask for them for every row.
    private static var fonts: (regular: NSFont, bold: NSFont)?
    private static var current: (regular: NSFont, bold: NSFont) {
        if let fonts { return fonts }
        let regular = scaled(normalFont), new = (regular, NSFontManager.shared.convert(regular, toHaveTrait: .boldFontMask))
        fonts = new
        return new
    }

    private static func scaled(_ font: NSFont?) -> NSFont {
        let font = font ?? .systemFont(ofSize: 0)
        return NSFont(descriptor: font.fontDescriptor, size: font.pointSize * factor) ?? font
    }
}
