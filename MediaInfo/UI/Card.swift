// MARK: - Card.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// The edge of every card, in the Basic view and in the settings.
extension FieldEdgeStyle {
    nonisolated static let card = FieldEdgeStyle(cornerRadius: 12)
}

extension SettingsTableStyle {
    static let card = SettingsTableStyle(cornerRadius: FieldEdgeStyle.card.cornerRadius, chrome: { AnyView($0.fieldEdgeChrome(.card)) })
}

/// A card in AppKit: a header with the title and maybe a detail at the right, a divider, then the content.
final class Card: NSView {
    private let label: NSTextField, detailLabel = NSTextField(labelWithString: ""), plate = CardPlate(), clip = NSView(), divider = NSBox(), content: NSView

    /// From the edge of the card to its text. The title starts there too.
    static let padding = SettingsTableStyle.card.rowHorizontalPadding

    /// Of the title and the space around it, and the divider.
    static let headerHeight = 39.0

    /// The most of the card's width that the detail takes. What is longer ends with an ellipsis.
    private static let detailShare = 2.0 / 3

    /// Measured only when the text changes. A new width of the card then only moves the label, and draws it again only
    /// while it is cut off.
    private let titleSize: NSSize
    private var detailSize = NSSize.zero

    /// At the right end of the header, for example the name of the file.
    var detail: String {
        get { detailLabel.stringValue }
        set {
            guard newValue != detailLabel.stringValue else { return }
            detailLabel.stringValue = newValue
            detailLabel.isHidden = newValue.isEmpty
            detailSize = Self.size(of: detailLabel)
            placeDetail()
        }
    }

    /// Not the intrinsicContentSize, which leaves out the insets at the sides: the text would be cut off.
    private static func size(of label: NSTextField) -> NSSize {
        let size = label.cell!.cellSize
        return NSSize(width: ceil(size.width), height: ceil(size.height))
    }

    /// The content fills the card below the header up to its edge, and is clipped by its rounded corners.
    init(title: String, content: NSView) {
        label = NSTextField(labelWithString: title)
        self.content = content
        label.font = .preferredFont(forTextStyle: .headline)
        titleSize = Self.size(of: label)
        super.init(frame: .zero)
        divider.boxType = .separator
        detailLabel.font = NSFontManager.shared.convert(.preferredFont(forTextStyle: .body), toHaveTrait: .italicFontMask)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.alignment = .right
        detailLabel.usesSingleLineMode = true
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.allowsExpansionToolTips = true  // all of it, but only when it is cut off
        detailLabel.isHidden = true
        label.setAccessibilityRole(.staticText)
        clip.wantsLayer = true
        clip.layer?.cornerRadius = FieldEdgeStyle.card.cornerRadius
        clip.layer?.cornerCurve = .continuous
        clip.layer?.masksToBounds = true
        clip.addSubview(content)
        for view in [plate, clip, label, detailLabel, divider] { addSubview(view) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// At once, not in layout(): the content can then be measured right after the card got its place.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        plate.frame = bounds
        clip.frame = bounds
        let width = max(0, newSize.width - 2 * Self.padding)
        // NSTextField insets its text by 2 points itself.
        label.frame = NSRect(x: Self.padding - 2, y: Self.headerY(titleSize), width: min(titleSize.width, width + 4), height: titleSize.height)
        placeDetail()
        divider.frame = NSRect(x: Self.padding, y: Self.headerHeight - 1, width: width, height: 1)
        // Below the header: the view that clips it counts from the bottom.
        content.frame = NSRect(x: 0, y: 0, width: newSize.width, height: max(0, newSize.height - Self.headerHeight))
    }

    private func placeDetail() {
        guard !detailLabel.isHidden else { return }
        let width = min(detailSize.width, floor(bounds.width * Self.detailShare))
        let place = NSRect(x: bounds.width - Self.padding + 2 - width, y: Self.headerY(detailSize), width: width, height: detailSize.height)
        if place != detailLabel.frame { detailLabel.frame = place }
    }

    /// Centered in 22 points, with 9 above them and 7 below, so it reads as centered above the divider.
    private static func headerY(_ size: NSSize) -> CGFloat { 9 + floor((22 - size.height) / 2) }
}

/// Fills a card. What fits in it does not scroll, not even a little.
final class CardScrollView: NSScrollView {
    init(_ document: NSView) {
        super.init(frame: .zero)
        documentView = document
        drawsBackground = false
        borderType = .noBorder
        autohidesScrollers = true
        verticalScrollElasticity = .none
        // The padding scrolls with the content, up to the edge of the card.
        automaticallyAdjustsContentInsets = false
        contentInsets = NSEdgeInsets(top: Card.padding, left: 0, bottom: Card.padding, right: 0)
        scrollerInsets = NSEdgeInsets(top: -Card.padding, left: 0, bottom: -Card.padding, right: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Call it when the height of the content or of the card has changed.
    func fit(contentHeight: CGFloat) {
        let scrolls = contentHeight + 2 * Card.padding > frame.height + 0.5
        if scrolls != hasVerticalScroller {
            hasVerticalScroller = scrolls
            verticalScrollElasticity = scrolls ? .allowed : .none
        }
        // In a larger card, the content must not stay scrolled further than it can be.
        scroll(to: contentView.constrainBoundsRect(contentView.bounds).origin)
    }

    func scrollToTop() { scroll(to: NSPoint(x: 0, y: -Card.padding)) }

    private func scroll(to place: NSPoint) {
        guard place != contentView.bounds.origin else { return }
        contentView.scroll(to: place)
        reflectScrolledClipView(contentView)
    }
}

/// What the card's content lies on.
private final class CardPlate: NSView {
    private let edge = FieldEdgeLayers(style: .card)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false  // the shadow
        if let layer { edge.install(in: layer) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func layout() {
        super.layout()
        // Without the animation that layers have by themselves.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edge.layout(in: bounds)
        CATransaction.commit()
    }

    override func updateLayer() { edge.applyColors(appearance: effectiveAppearance) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
