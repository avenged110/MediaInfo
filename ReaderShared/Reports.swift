// MARK: - Reports.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import Foundation

// What the views show. The reader makes these from the core's answers and sends them to the app.

/// The report views, plus the core's own output formats.
nonisolated enum ReportKind: Equatable, Codable, Sendable {
    case easy, list, text, compare, html, graph
    case format(String)

    /// The name that is stored in the settings.
    var name: String {
        switch self {
        case .easy: "Easy"
        case .list: "List"
        case .text: "Text"
        case .compare: "Compare"
        case .html: "HTML"
        case .graph: OutputFormat.graph
        case .format(let name): name
        }
    }

    init(name: String) {
        let kinds: [ReportKind] = [.easy, .list, .text, .compare, .html, .graph]
        self = kinds.first { $0.name == name } ?? .format(name)
    }
}

/// An output format of the core, for example XML or MPEG-7.
nonisolated struct OutputFormat: Equatable, Codable, Sendable {
    let name: String
    let title: String
    let type: String

    static let graph = "Graph_Svg"

    var fileExtension: String {
        if name == Self.graph { return "svg" }
        if type == "application/ld+json" { return "jsonld" }
        if type.contains("json") { return "json" }
        if type.contains("xml") { return "xml" }
        if type == "text/html" { return "html" }
        return "txt"
    }
}

/// "Basic".
nonisolated struct EasyReport: Equatable, Codable, Sendable {
    struct Fact: Equatable, Codable, Sendable {
        /// Empty, or with a colon at the end if a value follows.
        let label: String
        let value: String
    }

    struct Stream: Equatable, Codable, Sendable {
        let title: String
        let details: String
    }

    /// Without its folder.
    var fileName = ""
    var overview: [Fact] = []
    var tags: [Fact] = []
    var streams: [Stream] = []
}

/// "List": a stream, a field, or a field of a field. Filled in while it is made, so not Sendable.
nonisolated final class ListItem: NSObject, Codable {
    let name: String
    var value: String
    var children: [ListItem] = []

    init(name: String, value: String = "") {
        self.name = name
        self.value = value
    }
}

/// "Compare".
nonisolated final class CompareRow: NSObject, Codable, Sendable {
    let name: String
    /// One value per file, empty where a file does not have the field. Section rows have no values.
    let values: [String]
    let children: [CompareRow]

    var isEqual: Bool { values.dropFirst().allSatisfy { $0 == values[0] } }

    init(name: String, values: [String] = [], children: [CompareRow] = []) {
        self.name = name
        self.values = values
        self.children = children
    }

    /// The same with the files in the opposite order.
    var reversed: CompareRow { CompareRow(name: name, values: values.reversed(), children: children.map(\.reversed)) }

    enum Filter: Int {
        case all, differences, identical

        func accepts(_ row: CompareRow) -> Bool {
            switch self {
            case .all: true
            case .differences: !row.isEqual
            case .identical: row.isEqual
            }
        }
    }
}
