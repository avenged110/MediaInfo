// MARK: - ReaderMessages.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// What the app and its reader say to each other.
//
// The reader (MediaInfoReader.xpc) is the only process that contains the core and touches media files.
// It has no rights of its own: no files, no network. For each file the app passes a right that allows
// reading that one file, or folder, until it has been read.

@objc protocol ReaderInterface {
    /// A ReaderRequest and its ReaderReply, as JSON. Requests are answered one after the other.
    func answer(_ request: Data, reply: @escaping @Sendable (Data) -> Void)
}

/// What changes the content of reports.
nonisolated struct ReaderOptions: Equatable, Codable, Sendable {
    var showsEveryField = false
    /// For files that are opened from now on.
    var isFullParsing = false
    /// For files that are opened from now on: "Content", "Command" or "Stream".
    var captions = "Command"
    /// Other options of the core.
    var switches: [String: Bool] = [:]
    /// Nil shows dates in UTC, as the core writes them.
    var dates: DateStyle?
}

nonisolated struct ReaderRequest: Codable, Sendable {
    enum Action: Codable, Sendable {
        case information
        /// The right is a sandbox extension. Without one, only files the reader can read anyway.
        case open(path: String, right: String?)
        case close([Int])
        case report(ReportKind, file: Int, textFactor: Double)
        /// Of all files.
        case compare
        /// All files in one text.
        case export(format: String)
        /// The page of MediaArea's glossary about the errors in this file.
        case glossary(file: Int)
    }

    /// How many files the app thinks are open. A reader that was started again has none.
    let files: Int
    let options: ReaderOptions
    let action: Action
}

/// Made in one place and passed on once: nothing changes its contents on the way.
nonisolated enum ReaderReply: Codable, @unchecked Sendable {
    /// The reader does not have the files the app thinks it has. Nothing was done.
    case outdated
    case information(ReaderInformation)
    /// The new files.
    case opened([FoundFile])
    /// All files: opening a folder can also replace files that were open.
    case openedFolder([FoundFile])
    case done
    case easy(EasyReport, hasMessages: Bool)
    case list([ListItem], hasMessages: Bool)
    case compare([CompareRow])
    /// Any report that is text, also SVG.
    case text(String, hasMessages: Bool)
    /// An archived NSAttributedString, which is expensive to make from HTML.
    case styled(Data, hasMessages: Bool)
}

/// A file that the reader has opened.
nonisolated struct FoundFile: Codable, Sendable {
    /// As it was asked for, and as reports show it.
    let path: String
    /// Where it really is, spelled as on the disk. The same for every way that leads to the file: through a link or a
    /// linked folder, or with other capitals or accents. Empty if macOS does not say.
    let place: String
    /// Stays the same when the file is renamed or moved on its disk: the numbers of the disk and the file, and when the
    /// file was made, because some disks use the number of a deleted file again. Empty if macOS does not say.
    let mark: String

    init(path: String) {
        self.path = path
        mark = Self.mark(path)
        // The first resolves links also at the end, the second knows that some folders have two paths.
        let real = unsafe realpath(path, nil).map { text in
            defer { unsafe free(text) }
            return unsafe String(cString: text)
        }
        place = real.map { (try? URL(fileURLWithPath: $0).resourceValues(forKeys: [.canonicalPathKey]).canonicalPath) ?? $0 } ?? ""
    }

    static func mark(_ path: String) -> String {
        var facts = stat()
        guard unsafe stat(path, &facts) == 0 else { return "" }
        return "\(facts.st_dev) \(facts.st_ino) \(facts.st_birthtimespec.tv_sec) \(facts.st_birthtimespec.tv_nsec)"
    }
}

nonisolated struct ReaderInformation: Codable, Sendable {
    /// Of the core, for example "26.12".
    let version: String
    /// What the core can write. New formats of a new core appear by themselves.
    let formats: [OutputFormat]
}
