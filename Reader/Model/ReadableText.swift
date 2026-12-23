// MARK: - ReadableText.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Rewrites values for people: durations always, dates if the user wants them in another style. In fields one by one, and
/// in the text report and the web page of the core.
nonisolated struct ReadableText {
    var dates: DateText?

    /// The value of one field.
    func value(_ value: String, label: String) -> String {
        DurationText.value(value, label: label) ?? dates?.value(value, label: label) ?? value
    }

    /// The text report: "Encoded date                             : 2026-01-02 03:04:05 UTC".
    func text(_ report: String) -> String {
        Self.lines(report).map { line in
            // The core pads labels to this width. A colon further left is in a second line of a value.
            guard let start = line.index(line.startIndex, offsetBy: 41, limitedBy: line.endIndex),
                  let separator = line.range(of: ": ", range: start..<line.endIndex) else { return line }
            return line[..<separator.upperBound] + value(String(line[separator.upperBound...]), label: String(line[..<separator.lowerBound]))
        }.joined(separator: "\n")
    }

    /// The web page: a cell "Encoded date :", then a cell with the value.
    func html(_ report: String) -> String {
        var label = ""
        return Self.lines(report).map { line in
            guard let start = line.range(of: "<td"), let open = line[start.upperBound...].firstIndex(of: ">"),
                  let close = line.range(of: "</td>", options: .backwards), open < close.lowerBound else { return line }
            let from = line.index(after: open), content = String(line[from..<close.lowerBound])
            if line[..<open].contains("Prefix") {
                label = content
                return line
            }
            return line[..<from] + value(content, label: label) + line[close.lowerBound...]
        }.joined(separator: "\n")
    }

    /// Not split(separator:) of the text itself: a "\r" before the line break would be one character with it.
    private static func lines(_ text: String) -> [String] {
        text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { String($0) }
    }
}

/// "4 min 12 s" becomes "4 minutes 12 seconds".
nonisolated enum DurationText {
    private static let units = [("h", "hour"), ("min", "minute"), ("s", "second"), ("ms", "millisecond")]
    /// The labels of fields that hold a time span. A title can be "7 h".
    private static let labels = ["duration", "delay", "time", "preload"]

    /// Nil if this is no duration.
    static func value(_ value: String, label: String) -> String? {
        // First what rules out nearly every field at once.
        guard let first = value.utf8.first(where: { $0 != UInt8(ascii: "-") }), isDigit(first), value.utf8.contains(UInt8(ascii: " ")),
              labels.contains(where: { label.localizedCaseInsensitiveContains($0) }) else { return nil }
        let parts = value.components(separatedBy: " / "), new = parts.map(full)
        guard new.contains(where: { $0 != nil }) else { return nil }
        return zip(parts, new).map { $1 ?? $0 }.joined(separator: " / ")
    }

    private static func full(_ text: String) -> String? {
        // "40 ms (1.00 video frame)"
        let end = text.range(of: " (")?.lowerBound ?? text.endIndex
        let words = text[..<end].split(separator: " ", omittingEmptySubsequences: false)
        guard !words.isEmpty, words.count.isMultiple(of: 2) else { return nil }
        var result: [String] = [], next = 0
        for index in stride(from: 0, to: words.count, by: 2) {
            let digits = index == 0 && words[0].hasPrefix("-") ? words[0].dropFirst() : words[index]
            // From the largest unit to the smallest, each at most once.
            guard !digits.isEmpty, digits.utf8.allSatisfy(isDigit),
                  let unit = units[next...].firstIndex(where: { $0.0 == words[index + 1] }) else { return nil }
            result.append("\(words[index]) \(units[unit].1)\(digits == "1" ? "" : "s")")
            next = unit + 1
        }
        return result.joined(separator: " ") + text[end...]
    }

    private static func isDigit(_ byte: UInt8) -> Bool { UInt8(ascii: "0")...UInt8(ascii: "9") ~= byte }
}
