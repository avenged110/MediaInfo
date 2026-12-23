// MARK: - StyledHTML.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import AppKit

/// The HTML report as styled text. Not a web view: that would need the right to use the network, even for a page made here.
nonisolated enum StyledHTML {
    static func text(_ html: String, textFactor: Double) -> NSAttributedString {
        // The cards of the EBU are pictures on a web site: only their names, which are links.
        let html = html.replacingOccurrences(of: "<img src=\"https?:[^>]* alt=\"([^\"]*)\"[^>]*>", with: "$1", options: .regularExpression)
        guard !html.isEmpty, let result = unsafe NSMutableAttributedString(
            html: Data(html.utf8), options: [.characterEncoding: String.Encoding.utf8.rawValue, .textSizeMultiplier: textFactor],
            documentAttributes: nil) else { return NSAttributedString() }
        // The page's own black becomes the text color of light or dark mode. Other colors stay.
        unsafe result.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: result.length)) { color, range, _ in
            guard let color = (color as? NSColor)?.usingColorSpace(.sRGB) else {
                if color == nil { result.addAttribute(.foregroundColor, value: NSColor.textColor, range: range) }
                return
            }
            if max(color.redComponent, color.greenComponent, color.blueComponent) < 0.01 {
                result.addAttribute(.foregroundColor, value: NSColor.textColor, range: range)
            }
        }
        return result
    }
}
