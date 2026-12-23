// MARK: - ReportTable.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import AppKit

/// What each view of the main window does.
@MainActor
protocol ReportView: NSView {
    /// Nil when no file is open.
    func show(_ report: Report?)
}

/// A label that wraps, at the top left of its table cell.
final class ReportCell: NSTableCellView {
    /// Above and below the text.
    private let margin: CGFloat
    private var color = NSColor.controlTextColor

    init(margin: CGFloat = 0, selectable: Bool = false) {
        self.margin = margin
        super.init(frame: .zero)
        let label = NSTextField(wrappingLabelWithString: "")
        label.isSelectable = selectable
        addSubview(label)
        unsafe textField = label
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        // NSTextField insets its text by 2 points itself.
        unsafe textField?.frame = bounds.insetBy(dx: 0, dy: margin)
    }

    /// Red or gray text can not be read on the color of a selected row.
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { showColor() }
    }

    private func showColor() {
        unsafe textField?.textColor = backgroundStyle == .emphasized ? .alternateSelectedControlTextColor : color
    }

    func set(_ text: String, font: NSFont, color: NSColor = .controlTextColor, alignment: NSTextAlignment = .left) {
        unsafe textField?.stringValue = text
        unsafe textField?.font = font
        self.color = color
        showColor()
        unsafe textField?.alignment = alignment
    }

    /// Height of a text in a column, without margins.
    static func height(_ text: String, font: NSFont, width: CGFloat, minimum: CGFloat) -> CGFloat {
        // A table asks for all of its rows again and again while a column changes its width, so what was
        // measured once is kept.
        if font != measuredFont || measured.count > 20_000 {
            measured = [:]
            measuredFont = font
        }
        let known = measured[text]
        let line = known?.line ?? (text.contains(where: \.isNewline) ? .infinity : ceil((text as NSString).size(withAttributes: [.font: font]).width))
        if known == nil { measured[text] = Measured(line: line) }
        if line + 5 <= width { return minimum }  // the label insets its text by 2 points at each side
        // A text never gets lower in a narrower column: between two widths of the same height, it has that height too.
        if let known = known?.wrapped.first(where: { $0.widths.contains(width) }) { return max(minimum, known.height) }
        measuring.stringValue = text
        measuring.font = font
        let size = measuring.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: max(width, 10), height: .greatestFiniteMagnitude))
        let height = ceil(size.height) + 1
        measured[text]?.add(width, height)
        return max(minimum, height)
    }

    /// What is known about a text: its width in one line, and in which widths it wraps to which height.
    private struct Measured {
        let line: CGFloat
        private(set) var wrapped: [(widths: ClosedRange<CGFloat>, height: CGFloat)] = []

        init(line: CGFloat) { self.line = line }

        mutating func add(_ width: CGFloat, _ height: CGFloat) {
            if let number = wrapped.firstIndex(where: { $0.height == height }) {
                let old = wrapped[number].widths
                wrapped[number].widths = min(old.lowerBound, width)...max(old.upperBound, width)
            } else {
                wrapped.append((width...width, height))
            }
        }
    }

    private static var measured: [String: Measured] = [:], measuredFont: NSFont?

    private static let measuring = NSTextField(wrappingLabelWithString: "")
}

/// An outline whose rows are as high as their longest text, in columns of any width.
/// Base of the List and Compare views.
class ReportOutline: NSView, ReportView, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let outline = CopyingOutlineView()
    let scroll = NSScrollView()
    /// The widths of the columns for which the rows have their heights.
    private var measuredWidths: [CGFloat] = []
    /// The width that the columns fill, and whether they are getting their widths right now.
    private var fittedWidth: CGFloat = -1, isFitting = false
    private static let margin: CGFloat = 4

    override init(frame: NSRect) {
        super.init(frame: frame)
        outline.style = .inset
        outline.usesAlternatingRowBackgroundColors = true
        outline.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outline.allowsColumnReordering = false
        outline.dataSource = self
        outline.delegate = self
        // A click opens or closes a section anywhere in its row. The triangle does this by itself, without the action.
        outline.target = self
        outline.action = #selector(toggleSection)
        outline.rowText = { [unowned self] in copyText($0) }
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.autohidesScrollers = true
        addSubview(scroll)
        textSizeChanged()
        selectionSettingChanged()
        NotificationCenter.default.addObserver(self, selector: #selector(textSizeChanged), name: TextSize.didChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(selectionSettingChanged), name: Self.selectionSettingDidChange, object: nil)
    }

    /// Posted when "Field selection in list-based views" changes.
    static let selectionSettingDidChange = Notification.Name("FieldSelectionDidChange")

    @objc private func selectionSettingChanged() {
        let selects = Settings.bool(.selectsFields)
        outline.selectsRows = selects
        outline.selectionHighlightStyle = selects ? .regular : .none
        outline.allowsMultipleSelection = selects
        if !selects { outline.deselectAll(nil) }
    }

    @objc private func toggleSection() {
        guard let item = outline.item(atRow: outline.clickedRow), outline.isExpandable(item) else { return }
        if outline.isItemExpanded(item) { outline.animator().collapseItem(item) } else { outline.animator().expandItem(item) }
    }

    /// Only fields: a section only opens and closes. A click on a section keeps the selection as it is.
    func outlineView(_ outlineView: NSOutlineView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
        let fields = proposed.filteredIndexSet(includeInteger: outline.isField)
        return fields.isEmpty && !proposed.isEmpty ? outline.selectedRowIndexes : fields
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// A column that is always this wide. The other ones share the rest of the space.
    func addFieldColumn(width: CGFloat) {
        let column = NSTableColumn(identifier: .init("Field"))
        column.title = "Field"
        column.minWidth = width
        column.maxWidth = width
        column.width = width
        column.resizingMask = []
        outline.addTableColumn(column)
        unsafe outline.outlineTableColumn = column
    }

    override func layout() {
        super.layout()
        fitting { scroll.frame = bounds }
        // Not when only the height changes: columns that the user has resized stay as they are.
        if scroll.contentSize.width != fittedWidth { fitColumns() }
    }

    /// Lets the columns fill the width.
    func fitColumns() {
        fittedWidth = scroll.contentSize.width
        fitting(outline.sizeToFit)
    }

    /// Every column reports its new width by itself. The rows are measured once, after the last one.
    private func fitting(_ change: () -> Void) {
        isFitting = true
        change()
        isFitting = false
        columnsChanged()
    }

    // For subclasses
    func show(_ report: Report?) {}
    func children(of item: Any?) -> [Any] { [] }
    func text(_ item: Any, column: Int) -> String { "" }
    func color(_ item: Any, column: Int) -> NSColor { .controlTextColor }
    /// What Copy puts on the pasteboard for a field. The colon is only in the copy.
    func copyText(_ item: Any) -> String { "" }

    func reload() {
        measuredWidths = outline.tableColumns.map(\.width)
        outline.reloadData()
        outline.expandItem(nil, expandChildren: true)
    }

    @objc private func textSizeChanged() {
        outline.rowHeight = max(24, ceil(16 * TextSize.factor) + 2 * Self.margin)
        outline.reloadData()
    }

    /// The heights depend on the widths of the columns.
    private func columnsChanged() {
        guard !isFitting else { return }
        let widths = outline.tableColumns.map(\.width)
        guard widths != measuredWidths else { return }
        measuredWidths = widths
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0
            outline.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<outline.numberOfRows))
        }
    }

    func outlineViewColumnDidResize(_ notification: Notification) { columnsChanged() }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { children(of: item).count }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { children(of: item)[index] }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { !children(of: item).isEmpty }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let tableColumn, let column = outline.tableColumns.firstIndex(of: tableColumn) else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("cell")
        let cell = outline.makeView(withIdentifier: identifier, owner: nil) as? ReportCell ?? ReportCell(margin: Self.margin)
        cell.identifier = identifier
        cell.set(text(item, column: column), font: TextSize.font, color: color(item, column: column))
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        let font = TextSize.font, line = outline.rowHeight - 2 * Self.margin
        let height = measuredWidths.enumerated().map { number, width in
            // The first column is narrower by its indentation and the triangle.
            let indentation = number == 0 ? CGFloat(depth(item) + 1) * outline.indentationPerLevel : 0
            return ReportCell.height(text(item, column: number), font: font, width: width - indentation, minimum: line)
        }.max() ?? line
        return height + 2 * Self.margin
    }

    private func depth(_ item: Any) -> Int {
        var depth = 0, item = item
        while let parent = outline.parent(forItem: item) {
            depth += 1
            item = parent
        }
        return depth
    }
}

/// Selects fields as lists do, and copies them. Without selection, the arrow keys scroll.
final class CopyingOutlineView: NSOutlineView, NSMenuItemValidation {
    var rowText: (Any) -> String = { _ in "" }
    var selectsRows = false

    /// Where Shift and an arrow key extend the selection from, and the row it reached.
    private var anchor = -1, cursor = -1

    /// A row that can be selected: a field, not a section.
    func isField(_ row: Int) -> Bool {
        guard selectsRows, let item = item(atRow: row) else { return false }
        return !isExpandable(item)
    }

    @objc func copy(_ sender: Any?) {
        let rows = selectedRowIndexes.compactMap { item(atRow: $0) }.map(rowText)
        guard !rows.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(rows.joined(separator: "\n"), forType: .string)
    }

    override func selectAll(_ sender: Any?) {
        guard selectsRows else { return }
        selectRowIndexes(IndexSet(integersIn: 0..<numberOfRows).filteredIndexSet(includeInteger: isField), byExtendingSelection: false)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        // The inset at each side of a row belongs to no column: a click there selects nothing.
        if row(at: point) >= 0, column(at: point) < 0 {
            if !selectedRowIndexes.isEmpty { deselectAll(nil) }
            return
        }
        super.mouseDown(with: event)
        let row = row(at: point)
        guard selectedRowIndexes.contains(row) else { return }
        cursor = row
        if !event.modifierFlags.contains(.shift) || anchor < 0 { anchor = row }
    }

    override func keyDown(with event: NSEvent) {
        guard let key = event.specialKey, key == .upArrow || key == .downArrow,
              event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else {
            return super.keyDown(with: event)
        }
        let step = key == .downArrow ? 1 : -1
        guard selectsRows else {
            guard let scroll = enclosingScrollView else { return }
            let clip = scroll.contentView
            clip.scroll(to: clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: CGFloat(step) * rowHeight)).origin)
            scroll.reflectScrolledClipView(clip)
            return
        }
        // Over the sections, which can not be selected.
        let selected = selectedRowIndexes
        if !selected.contains(cursor) { cursor = (step > 0 ? selected.last : selected.first) ?? (step > 0 ? -1 : numberOfRows) }
        var next = cursor + step
        while (0..<numberOfRows).contains(next), !isField(next) { next += step }
        guard (0..<numberOfRows).contains(next) else { return }
        if event.modifierFlags.contains(.shift), selected.contains(anchor) {
            let range = IndexSet(integersIn: min(anchor, next)...max(anchor, next))
            selectRowIndexes(range.filteredIndexSet(includeInteger: isField), byExtendingSelection: false)
        } else {
            anchor = next
            selectRowIndexes([next], byExtendingSelection: false)
        }
        cursor = next
        scrollRowToVisible(next)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(copy(_:)) { return !selectedRowIndexes.isEmpty }
        if menuItem.action == #selector(selectAll(_:)) { return selectsRows && numberOfRows > 0 }
        return true
    }
}
