// MARK: - DateText.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Rewrites the dates in reports in the style that the user wants.
///
/// The core writes "2026-01-02 03:04:05 UTC", with an offset like "+01:00" instead if the file has one, or
/// with neither. Only a value with a time zone is a moment, and is shown in the user's time zone, with its
/// name. Any other keeps its time and only looks different. What is not exactly a date stays as it is.
nonisolated final class DateText {
    private let style: DateStyle
    private let zone: TimeZone
    private var formatters: [String: DateFormatter] = [:]
    private static let utc = TimeZone(secondsFromGMT: 0)!
    /// Kept, because it is compiled anew each time it is made.
    private let form = #/(UTC )?([0-9]{4})-([0-9][0-9])-([0-9][0-9])(?:[ T]([0-9][0-9]):([0-9][0-9])(?::([0-9][0-9])(\.[0-9]+)?)?( ?UTC|Z|[+-][0-9][0-9]:?[0-9][0-9])?)?/#

    init(_ style: DateStyle) {
        self.style = style
        zone = TimeZone(identifier: style.timeZone) ?? Self.utc
    }

    /// The value of one field. Without a time zone it is a date only if the label says so: a title can be "2026-01-02".
    func value(_ value: String, label: String) -> String {
        // Every date has at least "2026-01-02".
        guard value.utf8.count >= 10, value.utf8.contains(UInt8(ascii: "-")) else { return value }
        let isDate = label.localizedCaseInsensitiveContains("date") || label.contains("played")
        return value.components(separatedBy: " / ").map { date($0, isDate: isDate) ?? $0 }.joined(separator: " / ")
    }

    /// Nil if this is no date.
    private func date(_ text: String, isDate: Bool) -> String? {
        guard let parts = text.wholeMatch(of: form)?.output else { return nil }
        func number(_ part: Substring?) -> Int? { part.flatMap { Int($0) } }

        var from: TimeZone?
        if let mark = parts.9, let sign = mark.first, sign == "+" || sign == "-" {
            let digits = mark.filter(\.isNumber), seconds = (Int(digits.prefix(2))! * 60 + Int(digits.suffix(2))!) * 60
            from = TimeZone(secondsFromGMT: sign == "-" ? -seconds : seconds)
            if from == nil { return nil }
        } else if parts.9 != nil || parts.1 != nil {
            from = Self.utc
        }
        // A day alone is no moment, whatever stands before it.
        if parts.5 == nil { from = nil }
        guard isDate || from != nil else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = from ?? Self.utc
        let components = DateComponents(year: number(parts.2), month: number(parts.3), day: number(parts.4),
                                        hour: number(parts.5) ?? 0, minute: number(parts.6) ?? 0, second: number(parts.7) ?? 0)
        // For example "0000-00-00", or a second 60.
        guard components.isValidDate(in: calendar), let moment = calendar.date(from: components) else { return nil }

        var pattern = parts.5 == nil ? style.day : parts.7 == nil ? style.minutes : style.seconds
        if let fraction = parts.8, fraction.contains(where: { $0 != "." && $0 != "0" }) {
            pattern = pattern.replacingOccurrences(of: "ss", with: "ss'\(fraction)'")
        }
        if from != nil { pattern += " zzz" }
        return formatter(pattern, from == nil ? Self.utc : zone).string(from: moment)
    }

    private func formatter(_ pattern: String, _ zone: TimeZone) -> DateFormatter {
        // Those with a fraction are made for one value.
        let key = pattern + zone.identifier
        if let known = formatters[key] { return known }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: style.locale)
        formatter.timeZone = zone
        formatter.dateFormat = pattern
        if !pattern.contains("ss'") { formatters[key] = formatter }
        return formatter
    }
}
