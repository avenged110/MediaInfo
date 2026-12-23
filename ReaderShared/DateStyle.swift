// MARK: - DateStyle.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// How dates and times look when they are not shown as the core writes them. The app takes this from the
/// system's settings, and the reader applies it.
nonisolated struct DateStyle: Equatable, Codable, Sendable {
    /// Identifiers, for example "en_US" and "America/New_York".
    let locale: String, timeZone: String
    /// Patterns, for example "M.d.y" and "M.d.y, h:mm:ss a".
    let day: String, minutes: String, seconds: String

    /// The region's order of day and month, and the 12-hour or 24-hour clock chosen in System Settings. Always with
    /// periods where the region has slashes.
    init(locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent) {
        // "j" is the hour as the user wants it. macOS puts a narrow space before AM and PM, which not every
        // app can show when the text is copied.
        func pattern(_ parts: String) -> String {
            (DateFormatter.dateFormat(fromTemplate: parts, options: 0, locale: locale) ?? "").replacingOccurrences(of: "\u{202F}", with: " ")
                .replacingOccurrences(of: "/", with: ".")
        }
        self.locale = locale.identifier
        self.timeZone = timeZone.identifier
        (day, minutes, seconds) = (pattern("yMd"), pattern("yMdjmm"), pattern("yMdjmmss"))
    }
}
