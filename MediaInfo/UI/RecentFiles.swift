// MARK: - RecentFiles.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// The files of "Open Recent".
///
/// Not NSDocumentController's list: that one keeps the right to read *and write* each file. When a
/// sandboxed app does so, macOS marks the file as quarantined, which changes the user's media file.
/// A read-only bookmark leaves the file alone, and reading is all that MediaInfo does.
@MainActor
enum RecentFiles {
    private static let key = "recentFiles"
    nonisolated static let limit = 10

    /// A lasting right to read the file. Needs access to the file at this moment.
    nonisolated static func bookmark(_ url: URL) -> Data? {
        try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
    }

    struct Item: Sendable {
        let url: URL
        let icon: NSImage
    }

    /// The newest first. Files that are gone, or on a volume that is not there, are left out. This is what
    /// was found last: looking for the files can take long, for example on a server, and a menu must not wait.
    private(set) static var items: [Item] = []
    private static var last: Task<Void, Never>?, pending = 0

    private static var bookmarks: [Data] {
        get { UserDefaults.standard.array(forKey: key) as? [Data] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Looks for the files again, unless that is happening already: with a slow server, it can take a while.
    static func refresh() {
        if pending == 0 { change { $0 } }
    }

    /// Puts files at the top. The last one becomes the first.
    static func add(_ new: [Data]) {
        if !new.isEmpty { change { merge(new, with: $0) } }
    }

    static func clear() {
        items = []
        change { _ in [] }
    }

    /// One change after the other, each in the background.
    private static func change(_ work: @escaping @Sendable ([Data]) -> [Data]) {
        let previous = last
        pending += 1
        last = Task {
            defer { pending -= 1 }
            await previous?.value
            let old = bookmarks, (new, found) = await resolved(old, work)
            if new != old { bookmarks = new }
            items = found
        }
    }

    @concurrent
    private nonisolated static func resolved(_ old: [Data], _ work: @Sendable ([Data]) -> [Data]) async -> ([Data], [Item]) {
        let new = work(old)
        return (new, new.compactMap(resolve).map { url in
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            return Item(url: url, icon: icon)
        })
    }

    private nonisolated static func resolve(_ bookmark: Data) -> URL? {
        var isStale = false
        return try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                               bookmarkDataIsStale: &isStale)
    }

    private nonisolated static func merge(_ new: [Data], with old: [Data]) -> [Data] {
        var paths = Set<String>(), result: [Data] = []
        for bookmark in new.reversed() + old {
            // Unknown for now, for example on a disk that is not connected: kept.
            if let path = resolve(bookmark)?.path, !paths.insert(path).inserted { continue }
            result.append(bookmark)
        }
        return Array(result.prefix(limit))
    }
}
