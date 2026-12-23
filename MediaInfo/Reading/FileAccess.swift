// MARK: - FileAccess.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What the app does with the files themselves: only to pass on the right to read them. Always in the
/// background, because a disk or server can be slow to answer.
nonisolated enum FileAccess {
    struct Prepared: Sendable {
        let path: String
        let right: String?
        /// For "Open Recent".
        let bookmark: Data?
    }

    /// Nil if the file can not be read.
    @concurrent
    static func prepare(_ url: URL, wantsBookmark: Bool) async -> Prepared? {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.isReadableFile(atPath: url.path) else { return nil }
        return Prepared(path: url.path, right: FileRight.make(for: url.path), bookmark: wantsBookmark ? RecentFiles.bookmark(url) : nil)
    }

    /// The files in a folder, in the order of the core. Empty for a file.
    @concurrent
    static func files(in folder: URL) async -> [String] {
        let isScoped = folder.startAccessingSecurityScopedResource()
        defer { if isScoped { folder.stopAccessingSecurityScopedResource() } }
        var isFolder: ObjCBool = false
        guard unsafe FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue,
              let all = FileManager.default.enumerator(atPath: folder.path) else { return [] }
        var files: [String] = []
        while let name = all.nextObject() as? String {
            if (name as NSString).lastPathComponent.hasPrefix(".") {
                all.skipDescendants()
            } else if all.fileAttributes?[.type] as? FileAttributeType == .typeRegular {
                files.append(folder.path + "/" + name)
            }
        }
        return files.sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
    }

    /// Which of these files are no longer where they were. With only other capitals, a file can still be found by its
    /// old name, but that is no longer how it is spelled. If macOS does not let the app look, the file counts as still
    /// there: rather one file twice than one less.
    @concurrent
    static func moved(_ files: [(place: String, mark: String)]) async -> [Bool] {
        files.map { file in
            var facts = stat()
            guard unsafe stat(file.place, &facts) == 0 else { return errno == ENOENT || errno == ENOTDIR }
            let now = FoundFile(path: file.place)
            return !now.mark.isEmpty && now.mark != file.mark || !now.place.isEmpty && now.place != file.place
        }
    }

    /// Replaces the file only when all of it is written.
    @concurrent
    static func write(_ text: String, to url: URL) async throws {
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}
