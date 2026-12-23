// MARK: - TextViews.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import AppKit

/// A text that can be read, searched and copied.
class TextScrollView: NSScrollView {
    let text = NSTextView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        borderType = .noBorder
        hasVerticalScroller = true
        autohidesScrollers = true
        text.isEditable = false
        text.usesFindBar = true
        text.isIncrementalSearchingEnabled = true
        text.autoresizingMask = .width
        text.isVerticallyResizable = true
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        unsafe text.textContainer?.widthTracksTextView = true
        text.backgroundColor = .textBackgroundColor
        text.unregisterDraggedTypes()  // the window opens dropped files
        text.frame.size = contentSize
        documentView = text
        clipsToBounds = true  // the find bar slides in from above
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Below the find bar, if that is open.
    func scrollToTop() {
        if closingFrom != nil { closingFrom = 0 }  // a bar that is closing would go back to the place in the old text
        contentView.scroll(to: NSPoint(x: 0, y: -pushed))
        reflectScrolledClipView(contentView)
        placed = contentView.bounds.minY
    }

    // MARK: Find bar

    // macOS puts its find bar on top of the text at once. Here it slides in and pushes the text down.
    // Everything follows from `slide`, and there is one animation at most, which always starts from there:
    // a bar that is closed while it opens, or the other way around, turns back where it is.

    /// What was asked for last. While the bar still slides out, this is false already.
    private var wantsFindBar = false
    /// The part of the bar that is in view, from 0 to 1.
    private var slide = 0.0
    private var animation: (link: CADisplayLink, from: Double, start: CFTimeInterval?)?
    private static let slideDuration = 0.2

    override var isFindBarVisible: Bool {
        get { wantsFindBar }
        set {
            guard newValue != wantsFindBar else { return }
            placed = contentView.bounds.minY
            closingFrom = newValue ? nil : placed + pushed
            wantsFindBar = newValue
            if newValue { super.isFindBarVisible = true }
            animation?.link.invalidate()
            animation = nil
            guard let window = unsafe window, window.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return endSlide() }
            let link = displayLink(target: self, selector: #selector(tick))
            animation = (link, slide, nil)
            link.add(to: .main, forMode: .common)
            placeFindBar()
        }
    }

    @objc private func tick(_ link: CADisplayLink) { advanceSlide(to: link.targetTimestamp) }

    func advanceSlide(to time: CFTimeInterval) {
        guard let (_, from, start) = animation else { return }
        animation?.start = start ?? time
        let goal = wantsFindBar ? 1.0 : 0, duration = Self.slideDuration * abs(goal - from)
        let part = duration > 0 ? min(1, (time - (start ?? time)) / duration) : 1
        if part >= 1 { return endSlide() }
        slide = from + (goal - from) * part * part * (3 - 2 * part)  // slower at both ends
        placeFindBar()
    }

    private func endSlide() {
        animation?.link.invalidate()
        animation = nil
        slide = wantsFindBar ? 1 : 0
        if !wantsFindBar {
            super.isFindBarVisible = false
            // macOS can leave the keyboard focus on a scroller.
            if let window = unsafe window, let focus = window.firstResponder as? NSView, focus !== text, focus.isDescendant(of: self) {
                window.makeFirstResponder(text)
            }
        }
        placeFindBar()
        closingFrom = nil
        // At the end of the text, there is now room for more of it.
        contentView.scroll(to: contentView.constrainBoundsRect(contentView.bounds).origin)
        reflectScrolledClipView(contentView)
    }

    /// How far the text is pushed down.
    private var pushed = 0.0
    /// Where the text was when the bar began to close, without the push. From then on macOS no longer allows the text
    /// above its beginning, and moves it back by itself.
    private var closingFrom: Double?
    /// Where placeFindBar() has put the text. If it is somewhere else, the user has scrolled.
    private var placed = 0.0

    /// Gives the bar and the text their places. The text is only scrolled, above its beginning if need be, as macOS
    /// does it for a result below the bar. In a smaller or inset area, macOS would leave out the height of the bar once
    /// more when it marks what was found, and cut off the marks in the first lines.
    private func placeFindBar() {
        let height = super.isFindBarVisible ? ((findBarView?.frame.height ?? 0) * slide).rounded() : 0
        let old = pushed, place = contentView.bounds.origin
        pushed = height
        tile()
        if closingFrom != nil, place.y != max(0, placed), place.y != placed { closingFrom = place.y + old }
        let y = (closingFrom ?? place.y + old) - height
        if y != contentView.bounds.minY {
            contentView.scroll(to: NSPoint(x: place.x, y: y))
            reflectScrolledClipView(contentView)
        }
        placed = contentView.bounds.minY
    }

    override func tile() {
        super.tile()
        guard super.isFindBarVisible, let bar = findBarView else { return }
        bar.setFrameOrigin(NSPoint(x: bar.frame.minX, y: bounds.minY + pushed - bar.frame.height))
        if let scroller = verticalScroller, scroller.frame.minY < bounds.minY + pushed {
            let bottom = scroller.frame.maxY, top = bounds.minY + pushed
            scroller.frame = NSRect(x: scroller.frame.minX, y: top, width: scroller.frame.width, height: max(0, bottom - top))
        }
    }

    /// For example when it also shows a field for a replacement.
    override func findBarViewDidChangeHeight() {
        super.findBarViewDidChangeHeight()
        if super.isFindBarVisible { placeFindBar() }
    }

    /// Another view takes the place of this one: nothing would move the bar any more.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if animation != nil { endSlide() }
    }

    /// The buttons of a bar that is closing do nothing any more.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        if !wantsFindBar, let bar = findBarView, view?.isDescendant(of: bar) == true { return nil }
        return view
    }

    /// The search field of the bar, if that is open.
    private var searchField: NSSearchField? {
        func field(_ view: NSView) -> NSSearchField? { view as? NSSearchField ?? view.subviews.lazy.compactMap(field).first }
        return wantsFindBar ? findBarView.flatMap(field) : nil
    }

    /// Whether there is something to find the next and previous one of: the bar is open, and has a text.
    var hasQuery: Bool { searchField?.stringValue.isEmpty == false }

    /// Every change of the text goes through here. An open find bar would go on marking the places where the old text
    /// had its matches, and macOS leaves the insertion point, where a search begins, at the end of the new one.
    func replaceText(_ replace: () -> Void) {
        // Forgets the matches. This selects the current one, so it has to come before the change.
        text.isIncrementalSearchingEnabled = false
        text.isIncrementalSearchingEnabled = true
        replace()
        text.setSelectedRange(NSRange(location: 0, length: 0))
        scrollToTop()
        searchAgain()
    }

    /// After a change of the text or its look, for which macOS drops the matches. Once for several changes in a row,
    /// and a moment later: macOS can lose a search that starts while the one before is still coming to its end.
    func searchAgain() {
        searchStart?.cancel()
        searchStart = nil
        guard hasQuery else { return }
        let start = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.startSearch() } }
        searchStart = start
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: start)
    }

    private var searchStart: DispatchWorkItem?

    /// Searches the new text for what is in the field. The same query again would be taken as "Find Next", so the
    /// field is empty for a moment.
    private func startSearch() {
        searchStart = nil
        // A view that was replaced meanwhile searches when it comes back. The query is shared with other apps.
        guard hasQuery, unsafe window != nil, let field = searchField else { return }
        // Unfinished input, for example of Japanese, would be cut off. It is searched as soon as it is finished.
        if (field.currentEditor() as? NSTextView)?.hasMarkedText() == true { return }
        let query = field.stringValue, selection = field.currentEditor()?.selectedRange
        field.stringValue = ""
        field.sendAction(field.action, to: field.target)
        field.stringValue = query
        if let selection { field.currentEditor()?.selectedRange = selection }
        field.sendAction(field.action, to: field.target)
    }

    /// In the search field, Command and an arrow move the insertion point, as in every text field. Views get to
    /// see the keys before the menus, which would change the view style or the file.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, let key = event.specialKey, [.leftArrow, .rightArrow, .upArrow, .downArrow].contains(key),
           event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
           let editor = unsafe window?.firstResponder as? NSTextView, editor.isFieldEditor, editor.isDescendant(of: self) {
            editor.keyDown(with: event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// "Text", and every other output format that is not a web page.
final class TextReportView: TextScrollView, ReportView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        text.isRichText = false
        text.textColor = .textColor
        applyTextSize()
        NotificationCenter.default.addObserver(self, selector: #selector(applyTextSize), name: TextSize.didChange, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Without rich text, all of it has the font and color that are set once.
    func show(_ report: Report?) {
        let new = if case .text(let text) = report { text } else { "" }
        replaceText { text.string = new }
    }

    @objc private func applyTextSize() {
        text.font = TextSize.fixedPitchFont
        searchAgain()
    }
}

/// "HTML", which the reader has turned into styled text.
final class HTMLReportView: TextScrollView, ReportView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        text.textContainerInset = NSSize(width: 4, height: 8)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ report: Report?) {
        let new = if case .styled(let styled) = report { styled } else { NSAttributedString() }
        replaceText { unsafe text.textStorage?.setAttributedString(new) }
    }
}

/// "Graph".
final class GraphReportView: NSView, ReportView {
    private let scroll = NSScrollView(), image = FlippedImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        scroll.frame = bounds
        scroll.autoresizingMask = [.width, .height]
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.1
        scroll.maxMagnification = 10
        scroll.backgroundColor = .textBackgroundColor
        image.imageAlignment = .alignTopLeft
        image.imageScaling = .scaleAxesIndependently
        image.unregisterDraggedTypes()  // the window opens dropped files
        scroll.documentView = image
        addSubview(scroll)

        let zoom = NSSegmentedControl(images: [("minus.magnifyingglass", "Zoom Out"), ("plus.magnifyingglass", "Zoom In")].map { NSImage(systemSymbolName: $0, accessibilityDescription: $1)! },
                                      trackingMode: .momentary, target: self, action: #selector(zoom))
        zoom.setToolTip("Zoom Out", forSegment: 0)
        zoom.setToolTip("Zoom In", forSegment: 1)
        zoom.translatesAutoresizingMaskIntoConstraints = false
        addSubview(zoom)
        NSLayoutConstraint.activate([
            zoom.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            zoom.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ report: Report?) {
        image.image = if case .graph(let new) = report { new } else { nil }
        image.frame = NSRect(origin: .zero, size: image.image?.size ?? .zero)
        scroll.contentView.scroll(to: .zero)
    }

    /// In steps of 10%, as in the original.
    @objc private func zoom(_ sender: NSSegmentedControl) {
        scroll.animator().magnification *= sender.selectedSegment == 0 ? 0.9 : 1.1
    }
}

/// An image that starts at the top of its scroll view.
private final class FlippedImageView: NSImageView {
    override var isFlipped: Bool { true }
}
