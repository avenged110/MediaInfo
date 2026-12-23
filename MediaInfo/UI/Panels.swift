// MARK: - Panels.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import AppKit
import UniformTypeIdentifiers

/// "Opening file 1 of 3…" or "Exporting…" with a Cancel button.
@MainActor
final class ProgressSheet {
    private let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
    private let label = NSTextField(labelWithString: "")
    private let cancel: () -> Void

    /// Below the button's alignment rectangle. Measured on screen, the space that is seen there is matched
    /// above the text and between the bar and the button (about 25 points each).
    private static let margin = 20.0

    init(cancel: @escaping () -> Void) {
        self.cancel = cancel
        let width = sheet.frame.width, margin = Self.margin
        let button = NSButton(title: "Cancel", target: self, action: #selector(stop))
        button.keyEquivalent = "\u{1b}"
        let bar = NSProgressIndicator()
        bar.style = .bar
        bar.isIndeterminate = true
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        // Placed by what is drawn (the alignment rectangles), from the bottom up.
        func place(_ view: NSView, y: CGFloat, width: CGFloat) -> CGFloat {
            let size = NSSize(width: width, height: view.fittingSize.height)
            view.frame = view.frame(forAlignmentRect: NSRect(x: (sheet.frame.width - width) / 2, y: y, width: width, height: size.height))
            return y + size.height
        }
        var top = place(button, y: margin, width: max(92, button.fittingSize.width))
        // The bar and the text draw less than their frames: the track is 6 points high in the middle, and the
        // letters start below the top of the label (the 2 points at the end make up for that).
        let track = (bar.fittingSize.height - 6) / 2
        top = place(bar, y: top + margin - track, width: width - 40) - track
        top = place(label, y: top + 8, width: width - 36)
        sheet.setContentSize(NSSize(width: width, height: top + margin + 2))
        bar.startAnimation(nil)
        for view in [label, bar, button] { sheet.contentView?.addSubview(view) }
    }

    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }

    private var begin: Task<Void, any Error>?

    /// After a moment: work that is done at once shows no sheet that only flashes.
    func begin(on window: NSWindow, after delay: Duration) {
        begin = Task { [sheet] in
            try await Task.sleep(for: delay)
            // Never behind an alert: a sheet that waits there would come up when the work is long done.
            while window.attachedSheet != nil { try await Task.sleep(for: .seconds(0.1)) }
            // The end can come at the very moment when the wait is over.
            try Task.checkCancellation()
            window.beginSheet(sheet, completionHandler: nil)
        }
    }

    func end() {
        begin?.cancel()
        sheet.sheetParent?.endSheet(sheet)
    }

    @objc private func stop(_ sender: NSButton) {
        sender.isEnabled = false
        cancel()
    }
}

/// A save panel with a choice of formats.
@MainActor
final class ExportPanel {
    let panel = NSSavePanel()
    private let popup = NSPopUpButton(frame: NSRect(x: 105, y: 5, width: 148, height: 22))

    private let formats: [(name: String, title: String, fileExtension: String)] =
        [("Text", "Text", "txt"), ("HTML", "HTML", "html"), ("CSV", "CSV", "csv")]
        + CoreInformation.libraryFormats.filter { $0.name != "CSV" }.map { ($0.name, $0.title, $0.fileExtension) }
        + [(OutputFormat.graph, "Graph", "svg")]

    private var selected: (name: String, title: String, fileExtension: String) { formats[max(0, popup.indexOfSelectedItem)] }
    var format: String { selected.name }

    init() {
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 358, height: 54))
        let label = NSTextField(labelWithString: "Choose your desired export format")
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.alignment = .center
        label.frame = NSRect(x: 17, y: 32, width: 324, height: 14)
        popup.controlSize = .small
        popup.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        for format in formats { popup.menu?.addItem(withTitle: format.title, action: nil, keyEquivalent: "") }
        popup.selectItem(at: formats.firstIndex { $0.name == Settings.string(.exportFormat) } ?? 0)
        popup.target = self
        popup.action = #selector(changeFormat)
        accessory.addSubview(label)
        accessory.addSubview(popup)
        panel.accessoryView = accessory
        panel.nameFieldStringValue = "MediaInfo"
        panel.canCreateDirectories = true
        changeFormat()
    }

    @objc private func changeFormat() {
        panel.allowedContentTypes = [UTType(filenameExtension: selected.fileExtension) ?? .data]
    }
}
