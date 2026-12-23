// MARK: - ListView.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import AppKit

/// "List": every field and its value.
final class ListView: ReportOutline {
    private var items: [ListItem] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        addFieldColumn(width: 250)
        // Without a width of its own to drag: it is the rest of the space.
        let value = NSTableColumn(identifier: .init("Value"))
        value.title = "Value"
        value.minWidth = 40
        value.maxWidth = 10000
        value.resizingMask = .autoresizingMask
        outline.addTableColumn(value)
        for column in outline.tableColumns { column.sortDescriptorPrototype = NSSortDescriptor(key: column.title, ascending: true) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func show(_ report: Report?) {
        items = if case .list(let new) = report { new } else { [] }
        sort()
        reload()
        outline.scrollRowToVisible(0)
    }

    /// The children of each item in the order of the sort, while the report keeps the file's own order.
    private var sorted: [ObjectIdentifier: [ListItem]] = [:]

    private func sort() {
        sorted = [:]
        guard let order = outline.sortDescriptors.first else { return }
        let byName = order.key == "Field", wanted: ComparisonResult = order.ascending ? .orderedAscending : .orderedDescending
        func arrange(_ item: ListItem) {
            guard !item.children.isEmpty else { return }
            sorted[ObjectIdentifier(item)] = item.children.sorted {
                (byName ? $0.name.localizedStandardCompare($1.name) : $0.value.localizedStandardCompare($1.value)) == wanted
            }
            item.children.forEach(arrange)
        }
        items.forEach(arrange)  // the streams stay in their order
    }

    /// A header click sorts up, the second sorts down, and the third returns to the order of the file.
    func outlineView(_ outlineView: NSOutlineView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        if let new = outline.sortDescriptors.first, let old = oldDescriptors.first, new.key == old.key, new.ascending, !old.ascending {
            outline.sortDescriptors = []  // comes back here
            return
        }
        if outline.sortDescriptors.isEmpty {
            outline.tableColumns.forEach { outline.setIndicatorImage(nil, in: $0) }
            outline.highlightedTableColumn = nil
        }
        // The same fields stay selected, at their new places. Closed sections stay closed.
        let selected = outline.selectedRowIndexes.compactMap { outline.item(atRow: $0) as? ListItem }
        sort()
        outline.reloadData()
        outline.selectRowIndexes(IndexSet(selected.map { outline.row(forItem: $0) }.filter { $0 >= 0 }), byExtendingSelection: false)
    }

    override func children(of item: Any?) -> [Any] {
        guard let item = item as? ListItem else { return item == nil ? items : [] }
        return sorted[ObjectIdentifier(item)] ?? item.children
    }

    override func text(_ item: Any, column: Int) -> String {
        guard let item = item as? ListItem else { return "" }
        return column == 0 ? item.name : item.value
    }

    override func copyText(_ item: Any) -> String {
        guard let item = item as? ListItem else { return "" }
        return item.value.isEmpty ? "\(item.name):" : "\(item.name): \(item.value)"
    }
}
