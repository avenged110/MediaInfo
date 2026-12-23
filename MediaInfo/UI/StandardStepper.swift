// MARK: - StandardStepper.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// The stepper of CertDeploy's settings: the value, right-aligned, then its unit, beside the arrows, in a rounded box.
struct StandardStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: String

    /// Decided when it is drawn, so it follows changes of the appearance.
    private static let fill = Color(NSColor(name: nil) {
        $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .underPageBackgroundColor : .unemphasizedSelectedContentBackgroundColor
    })

    var body: some View {
        Stepper(value: $value, in: range) {
            HStack(spacing: 4) {
                ZStack(alignment: .trailing) {
                    Text("00").hidden()  // always as wide as two digits, the most that the range has
                    Text("\(value)")
                }
                .monospacedDigit()
                Text(unit)
            }
            .foregroundStyle(.primary)
            .contentTransition(.identity)
        }
        .padding(.leading, 7)
        .padding(.trailing, 3)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 8).fill(Self.fill))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(NSColor.quaternaryLabelColor), lineWidth: 1))
    }
}
