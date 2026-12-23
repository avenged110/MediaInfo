// MARK: - ReportMakers.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import Foundation

// Makes what the Basic, List, and Compare views show. No user interface here: Tests/run-tests compiles this
// file together with the core and checks its results.

// MARK: - Easy

nonisolated extension EasyReport {
    init(_ list: MediaInfoList, file: Int) {
        self.init()
        guard file < list.count else { return }

        fileName = (list.path(file) as NSString).lastPathComponent
        // The core's summary without its size and duration: the tags show the duration, the next line the size.
        let format = Self.counted(list.summary(file, .general, 0, template: Self.formatLine))
        overview = format.isEmpty ? [] : [Fact(label: "", value: format)]
        let size = list.value(file, .general, 0, "FileSize/String")
        if !size.isEmpty {
            let decimal = UInt64(list.value(file, .general, 0, "FileSize")).flatMap(Self.decimalSize)
            overview.append(Fact(label: "File size:", value: decimal.map { "\(size) / \($0)" } ?? size))
        }
        for kind in [StreamKind.video, .audio, .text, .menu, .other, .image] {
            let count = list.streamCount(file, kind)
            guard count > 0 else {
                // These two always have their line, the others only if there is something to say.
                if kind == .video || kind == .audio { overview.append(Fact(label: "No \(kind.title.lowercased()) streams", value: "")) }
                continue
            }
            if kind != .other && kind != .image {
                let formats = list.value(file, .general, 0, "\(kind.title)_Format_WithHint_List")
                overview.append(Fact(label: "\(count) \(kind.title) stream\(count > 1 ? "s" : ""):", value: formats))
            }
            for number in 0..<count {
                let summary = Self.counted(list.summary(file, kind, number)), title = list.value(file, kind, number, "Title")
                streams.append(Stream(title: count > 1 ? "\(kind.title) #\(number + 1):" : "\(kind.title):",
                                      details: title.isEmpty ? summary : "\(summary)\n\(title)"))
            }
        }

        // The first five facts that follow the file size.
        let general = list.fields(file, .general, 0)
        let start = general.lastIndex { $0.name.hasPrefix("FileSize") }.map { $0 + 1 } ?? 0
        tags = general[start...].filter(\.isShown).prefix(5).map { Fact(label: $0.label + ":", value: $0.value) }
    }
}

nonisolated extension EasyReport {
    /// The general line of the core's summary template (MediaInfo_Config_Summary), up to its file size.
    static let formatLine = "General;[%Format/String%][ (%Format_Profile%)][ (%Format_Commercial_IfAny%)]"
        + "$if(%ConformanceErrors%, \\(%ConformanceErrors% conformance errors\\))$if(%ConformanceWarnings%, \\(%ConformanceWarnings% conformance warnings\\))"

    /// The core writes "(Yes conformance errors)" when it does not count them, and "(1 conformance errors)".
    static func counted(_ summary: String) -> String {
        summary.replacing(#/\((Yes|1) conformance (error|warning)s\)/#) { $0.1 == "1" ? "(1 conformance \($0.2))" : "(conformance \($0.2)s)" }
    }

    /// In powers of 1000, as the Finder counts, to three significant digits as the core does. Nil below 1000 bytes,
    /// where both ways count the same.
    static func decimalSize(_ bytes: UInt64) -> String? {
        guard bytes >= 1000 else { return nil }
        var value = Double(bytes), unit = 0
        let units = ["KB", "MB", "GB", "TB", "PB", "EB"]
        repeat { value /= 1000; unit += 1 } while value >= 999.5 && unit < units.count
        let digits = value >= 99.95 ? 0 : value >= 9.995 ? 1 : 2
        let number = value.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
        return "\(number) \(units[unit - 1])"
    }
}

// MARK: - List

nonisolated extension ListItem {
    /// Everything the core knows about a file, one top-level node per stream.
    static func make(_ list: MediaInfoList, file: Int) -> [ListItem] {
        let everything = MediaInfoList.showsEveryField
        var result: [ListItem] = []
        list.with("File_ExpandSubs", "1", resetTo: "0") {
            for kind in StreamKind.allCases {
                for number in 0..<list.streamCount(file, kind) {
                    let stream = ListItem(name: kind.title + (number > 0 ? " #\(number + 1)" : ""))
                    // The core shows nesting with leading spaces in the label.
                    var parents = [stream]
                    for field in list.fields(file, kind, number) where everything || field.isShown {
                        let name = field.label.drop { $0 == " " }
                        let level = field.label.count - name.count
                        if level >= parents.count, let parent = parents.last?.children.last {
                            if parent.value == "Yes" { parent.value = "" }
                            parents.append(parent)
                        } else if level + 1 < parents.count {
                            parents.removeSubrange((level + 1)...)
                        }
                        parents.last?.children.append(ListItem(name: String(name), value: field.value))
                    }
                    if !stream.children.isEmpty { result.append(stream) }
                }
            }
        }
        return result
    }
}

// MARK: - Compare

nonisolated extension CompareRow {
    /// Every field of every file side by side, one top-level row per stream.
    static func make(_ list: MediaInfoList) -> [CompareRow] {
        struct Key: Hashable {
            let name: String
            /// Files can have several fields of the same name.
            let occurrence: Int
        }
        let everything = MediaInfoList.showsEveryField, files = 0..<list.count
        var result: [CompareRow] = []
        for kind in StreamKind.allCases {
            for number in 0..<(files.map { list.streamCount($0, kind) }.max() ?? 0) {
                var values = Array(repeating: [Key: String](), count: files.count)
                var shown: [Key: (label: String, index: Int)] = [:], order: [Key] = []
                for file in files where number < list.streamCount(file, kind) {
                    var seen: [String: Int] = [:]
                    for field in list.fields(file, kind, number) where field.name != "CompleteName" {
                        let key = Key(name: field.name, occurrence: seen[field.name, default: 0])
                        seen[field.name, default: 0] += 1
                        values[file][key] = field.value
                        if (everything || field.isShown) && shown[key] == nil {
                            shown[key] = (field.label, field.index)
                            order.append(key)
                        }
                    }
                }
                guard !order.isEmpty else { continue }
                let rows = order.enumerated()
                    .sorted { (shown[$0.element]!.index, $0.offset) < (shown[$1.element]!.index, $1.offset) }
                    .map { key in CompareRow(name: shown[key.element]!.label, values: files.map { values[$0][key.element] ?? "" }) }
                result.append(CompareRow(name: kind.title + (number > 0 ? " #\(number + 1)" : ""), children: rows))
            }
        }
        return result
    }
}

// MARK: - Export and conformance

nonisolated extension MediaInfoList {
    /// The report of all files, with the newest first, as the app shows them.
    func export(_ format: String) -> String {
        if format == OutputFormat.graph { return graph((0..<count).reversed()) }
        option("Files_Reverse")
        defer { option("Files_Reverse") }  // back to the order that the app counts by
        return report(nil, format: format == "Text" ? "" : format)
    }

    /// One image, from what the core only describes.
    func graph(_ files: [Int]) -> String { Graph.svg(files.map { report($0, format: "Graph_Dot") }) }

    /// In any stream, also the general one: the page of the glossary has them all.
    func hasConformanceMessages(_ file: Int) -> Bool {
        StreamKind.allCases.contains { kind in
            (0..<streamCount(file, kind)).contains { stream in
                ["ConformanceErrors", "ConformanceWarnings"].contains { !value(file, kind, stream, $0).isEmpty }
            }
        }
    }

    /// The page of MediaArea's glossary about the errors in this file.
    func conformanceSite(_ file: Int) -> String {
        report(file, format: "Conformance_JSON").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
