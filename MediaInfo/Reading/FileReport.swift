// MARK: - FileReport.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// What a view shows. Made in the background, then used on the main thread only.
nonisolated enum Report: @unchecked Sendable {
    case easy(EasyReport)
    case list([ListItem])
    case compare([CompareRow], files: [String])
    case text(String)
    case styled(NSAttributedString)
    case graph(NSImage)
}

nonisolated struct FileReport: Sendable {
    let report: Report
    /// Whether the core found errors in the file, which the glossary explains.
    let hasMessages: Bool

    @concurrent
    static func make(_ reply: ReaderReply, isGraph: Bool) async throws -> FileReport {
        switch reply {
        case .easy(let report, let hasMessages): return FileReport(report: .easy(report), hasMessages: hasMessages)
        case .list(let items, let hasMessages): return FileReport(report: .list(items), hasMessages: hasMessages)
        case .text(let text, let hasMessages):
            guard isGraph else { return FileReport(report: .text(text), hasMessages: hasMessages) }
            return FileReport(report: .graph(NSImage(data: Data(text.utf8)) ?? NSImage()), hasMessages: hasMessages)
        case .styled(let data, let hasMessages):
            let text = try NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data)
            return FileReport(report: .styled(text ?? NSAttributedString()), hasMessages: hasMessages)
        default: throw ReaderClient.Failure.crashed
        }
    }
}
