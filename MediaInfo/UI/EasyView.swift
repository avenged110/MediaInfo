// MARK: - EasyView.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import AppKit

/// "Basic": the most important facts, and one line per stream.
final class EasyView: NSView, ReportView, NSTableViewDataSource, NSTableViewDelegate {
    private var report = EasyReport()
    private let facts = FactsView(), table = NSTableView()
    private let factsScroll: CardScrollView, tableScroll: CardScrollView
    private let general: Card, streams: Card

    override init(frame: NSRect) {
        factsScroll = CardScrollView(facts)
        tableScroll = CardScrollView(table)
        general = Card(title: "General", content: factsScroll)
        streams = Card(title: "Streams", content: tableScroll)
        super.init(frame: frame)
        addSubview(general)
        addSubview(streams)

        let title = NSTableColumn(identifier: .init("title")), details = NSTableColumn(identifier: .init("details"))
        title.resizingMask = []
        table.addTableColumn(title)
        table.addTableColumn(details)
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.intercellSpacing = NSSize(width: 2, height: 3)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(applyTextSize), name: TextSize.didChange, object: nil)
        applyTextSize()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// The facts get the room that they need, up to half of it. The streams always get the rest.
    override func layout() {
        super.layout()
        let margin = SettingsMetrics.tablePagePadding, gap = SettingsMetrics.sectionSpacing
        let width = max(0, bounds.width - 2 * margin), room = max(0, bounds.height - gap - 2 * margin)
        let needed = facts.fit(width: width) + 2 * Card.padding + Card.headerHeight
        general.frame = NSRect(x: margin, y: margin, width: width, height: min(needed, floor(room / 2)))
        streams.frame = NSRect(x: margin, y: general.frame.maxY + gap, width: width, height: room - general.frame.height)

        factsScroll.fit(contentHeight: facts.frame.height)
        // A scroller that is always visible takes some of the width.
        if factsScroll.contentSize.width != width { factsScroll.fit(contentHeight: facts.fit(width: factsScroll.contentSize.width)) }
        fitRows()
    }

    private var measuredWidth = 0.0

    private func fitRows() {
        let width = table.tableColumns[1].width
        if width != measuredWidth {
            measuredWidth = width
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0
                table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<table.numberOfRows))
            }
        }
        tableScroll.fit(contentHeight: table.numberOfRows > 0 ? table.rect(ofRow: table.numberOfRows - 1).maxY : 0)
    }

    func show(_ new: Report?) {
        report = if case .easy(let easy) = new { easy } else { EasyReport() }
        general.detail = new == nil ? "No file selected." : report.fileName
        facts.set(report)
        table.reloadData()
        needsLayout = true
        layoutSubtreeIfNeeded()
        factsScroll.scrollToTop()
        tableScroll.scrollToTop()
    }

    @objc private func applyTextSize() {
        table.rowHeight = max(16, ceil(16 * TextSize.factor))
        table.tableColumns[0].width = ceil(105 * max(1, TextSize.factor))
        facts.set(report)
        table.reloadData()
        needsLayout = true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { report.streams.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("cell"), stream = report.streams[row]
        let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? ReportCell ?? ReportCell(selectable: true)
        cell.identifier = identifier
        if tableColumn === tableView.tableColumns[0] {
            cell.set(stream.title, font: TextSize.boldFont, color: .secondaryLabelColor, alignment: .right)
        } else {
            cell.set(stream.details, font: TextSize.font)
        }
        return cell
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        ReportCell.height(report.streams[row].details, font: TextSize.font, width: tableView.tableColumns[1].width, minimum: tableView.rowHeight)
    }
}

/// The overview at the left and the tags at the right. Each wraps in its own half.
private final class FactsView: NSView {
    private let overview = NSTextField(wrappingLabelWithString: ""), tags = NSTextField(wrappingLabelWithString: "")
    private var minimum = 0.0
    /// The width for which everything has its place.
    private var fittedWidth: CGFloat?

    override init(frame: NSRect) {
        super.init(frame: frame)
        for label in [overview, tags] {
            // Without this, a label that is clicked loses its colors.
            label.allowsEditingTextAttributes = true
            addSubview(label)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func set(_ report: EasyReport) {
        fittedWidth = nil
        overview.attributedStringValue = Self.text(report.overview)
        tags.attributedStringValue = Self.text(report.tags)
        // Room for five lines at any text size.
        minimum = ceil(NSLayoutManager().defaultLineHeight(for: TextSize.font) * 5)
    }

    private static func text(_ facts: [EasyReport.Fact]) -> NSAttributedString {
        let result = NSMutableAttributedString(), font = TextSize.font
        func add(_ text: String, _ color: NSColor) {
            result.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
        }
        for (number, fact) in facts.enumerated() {
            if number > 0 { add("\n", .controlTextColor) }
            if !fact.label.isEmpty { add(fact.value.isEmpty ? fact.label : fact.label + " ", .secondaryLabelColor) }
            add(fact.value, .controlTextColor)
        }
        return result
    }

    /// Gives everything its place. Returns the height.
    func fit(width: CGFloat) -> CGFloat {
        if width == fittedWidth { return frame.height }
        fittedWidth = width
        // NSTextField insets its text by 2 points itself.
        let edge = Card.padding - 2, middle = floor(width / 2) + 7
        var height = minimum
        for (label, from, to) in [(overview, edge, middle - Card.padding), (tags, middle, width - edge)] {
            let width = max(10, to - from)
            let size = label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude))
            label.frame = NSRect(x: from, y: 0, width: width, height: ceil(size.height))
            height = max(height, label.frame.height)
        }
        setFrameSize(NSSize(width: width, height: height))
        return height
    }
}
