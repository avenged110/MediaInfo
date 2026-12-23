// MARK: - CompareView.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import AppKit

/// "Compare": one column per file, with the differences in red.
final class CompareView: ReportOutline {
    /// Closes the file of a column.
    var closeFile: (Int) -> Void = { _ in }

    private var all: [CompareRow] = [], shown: [CompareRow] = []
    private var filter = CompareRow.Filter.all
    /// "Show:" and its choices. The window puts them in the row of the file menu, which Compare does not need.
    let filters = NSStackView()
    private var radios: [NSButton] = []
    /// With a single file, all fields are shown: there is nothing to compare. The window says so as soon as the files
    /// change, before the new report is there.
    var canFilter = true {
        didSet {
            guard canFilter != oldValue else { return }
            for radio in radios {
                radio.isEnabled = canFilter
                if !canFilter { radio.state = radio.tag == CompareRow.Filter.all.rawValue ? .on : .off }
            }
            if !canFilter, filter != .all {
                filter = .all
                update()
            }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        radios = ["All fields", "Only fields with differences", "Only identical fields"].enumerated().map { number, title in
            let radio = NSButton(radioButtonWithTitle: title, target: self, action: #selector(changeFilter))
            radio.tag = number
            radio.state = number == 0 ? .on : .off
            return radio
        }
        filters.setViews([NSTextField(labelWithString: "Show:")] + radios, in: .leading)
        filters.spacing = 12

        let header = CompareHeaderView()
        header.frame.size.height = outline.headerView?.frame.height ?? 28
        header.closeFile = { [unowned self] in closeFile($0) }
        outline.headerView = header
        outline.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        addFieldColumn(width: 200)
        // With more files than fit, their columns stay readable and scroll.
        scroll.hasHorizontalScroller = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func show(_ report: Report?) {
        var files: [String] = []
        all = []
        if case .compare(let rows, let paths) = report { (all, files) = (rows, paths) }
        let names = files.map { URL(fileURLWithPath: $0, isDirectory: false).lastPathComponent }
        // By path: another file can have the same name.
        let columnsMatch = files == outline.tableColumns.dropFirst().map { $0.headerToolTip ?? "" }
        if !columnsMatch {
            shown = []
            outline.reloadData()
            outline.deselectAll(nil)
            outline.tableColumns.dropFirst().forEach(outline.removeTableColumn)
            for (number, name) in names.enumerated() {
                let column = NSTableColumn(identifier: .init("file \(number)"))
                column.headerCell = CompareHeaderCell(textCell: name)
                column.headerCell.lineBreakMode = .byTruncatingMiddle
                column.headerToolTip = files[number]
                column.minWidth = 80
                column.maxWidth = 10000
                column.width = 80  // all the same, so that they share the space evenly
                outline.addTableColumn(column)
            }
            fitColumns()
        }
        update()
    }

    @objc private func changeFilter(_ sender: NSButton) {
        let new = CompareRow.Filter(rawValue: sender.tag) ?? .all
        guard canFilter, new != filter else { return }
        filter = new
        update()
    }

    private func update() {
        shown = all.compactMap { section in
            let rows = section.children.filter(filter.accepts)
            return rows.isEmpty ? nil : CompareRow(name: section.name, children: rows)
        }
        reload()
        outline.scrollRowToVisible(0)
    }

    override func children(of item: Any?) -> [Any] { (item as? CompareRow)?.children ?? (item == nil ? shown : []) }

    override func text(_ item: Any, column: Int) -> String {
        guard let row = item as? CompareRow else { return "" }
        if column == 0 { return row.name.trimmingCharacters(in: .whitespaces) }
        return row.values.indices.contains(column - 1) ? row.values[column - 1] : ""
    }

    override func color(_ item: Any, column: Int) -> NSColor {
        // The names of fields in gray, of sections as in the List.
        if column == 0 { return (item as? CompareRow)?.children.isEmpty == false ? .controlTextColor : .secondaryLabelColor }
        return (item as? CompareRow)?.isEqual == false ? .systemRed : .controlTextColor
    }

    /// The values of the files are separated by tabs.
    override func copyText(_ item: Any) -> String {
        guard let row = item as? CompareRow else { return "" }
        return "\(text(row, column: 0)): " + row.values.joined(separator: "\t")
    }
}

/// Leaves room for the close button at the right.
private final class CompareHeaderCell: NSTableHeaderCell {
    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        var text = cellFrame
        text.size.width -= CompareHeaderView.closeSpace
        super.drawInterior(withFrame: text, in: controlView)
    }
}

/// A header with a close button for each file.
private final class CompareHeaderView: NSTableHeaderView {
    var closeFile: (Int) -> Void = { _ in }

    private static let size = 14.0, inset = 5.0
    static let closeSpace = size + 2 * inset

    /// The column whose button is held down, while the pointer is on it.
    private var pressed: Int?

    private func closeRect(ofColumn column: Int) -> NSRect {
        let frame = headerRect(ofColumn: column)
        return NSRect(x: frame.maxX - Self.inset - Self.size, y: frame.midY - Self.size / 2, width: Self.size, height: Self.size)
    }

    private func closeColumn(at point: NSPoint) -> Int? {
        let column = column(at: point)
        return column > 0 && closeRect(ofColumn: column).insetBy(dx: -3, dy: -4).contains(point) ? column : nil
    }

    /// The cross in the primary color, on a circle in a weaker shade of it. That is darker while the button is held down.
    private static let normal = image(.init(hierarchicalColor: .labelColor))
    private static let held = image(.init(paletteColors: [.labelColor, .secondaryLabelColor]))

    private static func image(_ colors: NSImage.SymbolConfiguration) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .regular).applying(colors)
        return NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close")?.withSymbolConfiguration(configuration)
    }

    /// In a view on top: a header that draws by itself gets a lighter background than the one in List.
    private let buttons = CloseButtons()

    override init(frame: NSRect) {
        super.init(frame: frame)
        buttons.frame = bounds
        buttons.autoresizingMask = [.width, .height]
        buttons.header = self
        addSubview(buttons)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var needsDisplay: Bool {
        didSet { if needsDisplay { buttons.needsDisplay = true } }
    }

    override func setNeedsDisplay(_ invalidRect: NSRect) {
        super.setNeedsDisplay(invalidRect)
        buttons.needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        buttons.needsDisplay = true
    }

    /// Not in the cells: the table also draws the last one in the margin at each side.
    fileprivate func drawButtons() {
        for column in 1..<max(1, tableView?.numberOfColumns ?? 0) {
            guard let image = column == pressed ? Self.held : Self.normal else { continue }
            let rect = closeRect(ofColumn: column)
            let size = image.size, place = NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
            image.draw(in: place.integral, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    /// As a button: closes only if the pointer is still on it when the mouse button goes up.
    override func mouseDown(with event: NSEvent) {
        guard let column = closeColumn(at: convert(event.locationInWindow, from: nil)) else {
            super.mouseDown(with: event)
            return
        }
        var inside = true
        pressed = column
        needsDisplay = true
        while let next = unsafe window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            inside = closeColumn(at: convert(next.locationInWindow, from: nil)) == column
            if pressed != (inside ? column : nil) {
                pressed = inside ? column : nil
                needsDisplay = true
            }
            if next.type == .leftMouseUp { break }
        }
        pressed = nil
        needsDisplay = true
        if inside { closeFile(column - 1) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let column = column(at: convert(event.locationInWindow, from: nil))
        guard column > 0 else { return nil }
        let menu = NSMenu(), item = NSMenuItem(title: "Close", action: #selector(close), keyEquivalent: "")
        item.target = self
        item.tag = column - 1
        menu.addItem(item)
        return menu
    }

    @objc private func close(_ sender: NSMenuItem) { closeFile(sender.tag) }
}

/// Draws the close buttons of the header, which handles the clicks.
private final class CloseButtons: NSView {
    weak var header: CompareHeaderView?

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) { header?.drawButtons() }
}
