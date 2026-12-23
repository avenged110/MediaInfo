// MARK: - MainWindowController.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import AppKit
import UniformTypeIdentifiers

final class MainWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    private let reader = ReaderClient()
    /// The open files as the window shows them: the newest first, in the menu at the top and in Compare at the left.
    /// The reader has them the other way around.
    /// Those that are being closed are gone at once, even while the reader is still busy with something else.
    private var files: [ReaderClient.OpenFile] { reader.files.reversed().filter { !closing.contains($0.id) } }
    private var closing: Set<UUID> = []
    /// The file that the views show.
    private var selected: UUID?
    private var kind = ReportKind(name: Settings.string(.defaultView))
    /// While files are opened or exported.
    private var isBusy = false
    /// While an export is written.
    private var isWriting = false

    /// The buttons in the toolbar. Their point sizes (the system's is 13) make the symbols look equally large. A last one, the menu of the other views, can be hidden in the settings.
    private static let views: [(kind: ReportKind, symbol: String, size: CGFloat, toolTip: String)] = [
        (.easy, "square.grid.2x2", 13, "Basic"), (.list, "list.bullet.indent", 13, "List"),
        (.compare, "arrow.left.arrow.right", 11, "Compare"),
    ]

    private let segments = NSSegmentedControl()
    private let popup = NSPopUpButton()
    private let line = NSBox()
    private let content = NSView()
    private let glossary = NSButton(title: "Go to conformance errors and warnings glossary page", target: nil, action: nil)
    private let easy = EasyView(), list = ListView(), text = TextReportView(), compare = CompareView()
    private let html = HTMLReportView(), graph = GraphReportView()
    private let spinner = NSProgressIndicator(), message = NSTextField(wrappingLabelWithString: "")
    private var glossaryConstraint: NSLayoutConstraint!, fullHeightConstraint: NSLayoutConstraint!

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 650), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: true)
        super.init(window: window)
        window.title = "MediaInfo"
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.delegate = self

        segments.segmentCount = Self.views.count
        segments.segmentStyle = .separated
        segments.trackingMode = .selectOne
        for (number, view) in Self.views.enumerated() { setSegment(number, view.symbol, view.size, view.toolTip) }
        segments.target = self
        segments.action = #selector(changeView)
        let toolbar = NSToolbar(identifier: "MainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        makeContent(of: window)
        window.setFrame(NSRect(x: 0, y: 0, width: 680, height: 680), display: false)
        window.center()
        window.setFrameAutosaveName("MyWindow")
        compare.closeFile = { [unowned self] in if compared.indices.contains($0) { close([compared[$0]]) } }
        applyOptions()
        NotificationCenter.default.addObserver(self, selector: #selector(textSizeChanged), name: TextSize.didChange, object: nil)
        for name in [NSLocale.currentLocaleDidChangeNotification, .NSSystemTimeZoneDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(clockChanged), name: name, object: nil)
        }
        update()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static let minimum = NSSize(width: 650, height: 650)

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        guard let window else { return }
        // Not through minSize, which leaves out the height of the toolbar and ends up 24 points too large.
        window.contentMinSize = window.contentRect(forFrameRect: NSRect(origin: .zero, size: Self.minimum)).size
        // The saved size can be from before there was this minimum.
        let frame = window.frame, width = max(frame.width, Self.minimum.width), height = max(frame.height, Self.minimum.height)
        if frame.size != NSSize(width: width, height: height) {
            window.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: width, height: height), display: true)
        }
    }

    /// At the left and right, as beside the cards of the Basic view.
    private static let margin = SettingsMetrics.tablePagePadding

    private func makeContent(of window: NSWindow) {
        let root = DropView()
        root.open = { [unowned self] in open($0) }
        window.contentView = root
        popup.target = self
        popup.action = #selector(selectFile)
        (popup.cell as? NSPopUpButtonCell)?.lineBreakMode = .byTruncatingMiddle
        popup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        popup.setContentHuggingPriority(.defaultLow, for: .horizontal)
        line.boxType = .separator
        glossary.target = self
        glossary.action = #selector(openGlossary)
        glossary.controlSize = .large
        glossary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let filters = compare.filters
        filters.isHidden = true
        for view in [popup, filters, line, content, glossary] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        spinner.style = .spinning
        spinner.isDisplayedWhenStopped = false
        message.alignment = .center
        message.textColor = .secondaryLabelColor
        for view in [spinner, message] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
            NSLayoutConstraint.activate([
                view.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                view.centerYAnchor.constraint(equalTo: content.centerYAnchor),
                view.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -80),
            ])
        }
        // The files or the filters, one point below the middle between the toolbar and the line: that looks centered.
        let bar = NSLayoutGuide()
        root.addLayoutGuide(bar)
        glossaryConstraint = content.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -42)
        fullHeightConstraint = content.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            bar.bottomAnchor.constraint(equalTo: line.topAnchor),
            popup.centerYAnchor.constraint(equalTo: bar.centerYAnchor, constant: 1),
            popup.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.margin),
            popup.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.margin),
            // Compare shows its filters in the place of the files, which are its columns.
            filters.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.margin),
            filters.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -Self.margin),
            filters.centerYAnchor.constraint(equalTo: bar.centerYAnchor, constant: 1),
            content.topAnchor.constraint(equalTo: line.bottomAnchor),
            line.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 41),
            line.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            line.heightAnchor.constraint(equalToConstant: 1),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            glossary.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.margin),
            glossary.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.margin),
            glossary.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -7),
        ])
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }

    /// Called when this becomes the key window, and when it no longer is, for example because of a sheet.
    var keyWindowChanged: (Bool) -> Void = { _ in }
    func windowDidBecomeKey(_ notification: Notification) { keyWindowChanged(true) }
    func windowDidResignKey(_ notification: Notification) { keyWindowChanged(false) }

    // MARK: Showing

    /// Asks the reader what it can do. It has to be running anyway before the first file.
    func start() async {
        do {
            CoreInformation.set(try await reader.information())
        } catch is CancellationError {
            return await start()  // the user has canceled a file that the app was started with, which came first
        } catch {
            return show(Self.alert("File Reader Failed", Self.explanation(error)))
        }
        // A format that this version of the core does not have any more.
        if kind.isAdditional, !CoreInformation.otherViews.contains(where: { $0.kind == kind }) {
            Settings.set(.defaultView, ReportKind.easy.name)
            show(.easy)
        }
    }

    private var reportView: any ReportView {
        switch kind {
        case .easy: easy
        case .list: list
        case .compare: compare
        case .text, .format: text
        case .html: html
        case .graph: graph
        }
    }

    /// The text that can be searched now: in this window, in a view with a find bar. A view that was just chosen
    /// is not in the window until its report is there.
    var searchableText: TextScrollView? {
        guard window?.isKeyWindow == true, let view = reportView as? TextScrollView, unsafe view.superview === content,
              !view.isHiddenOrHasHiddenAncestor else { return nil }
        return view
    }

    /// The settings that change reports.
    func settingsChanged() {
        let old = (kind: kind, options: reader.options)
        // Its button is gone, and so are its menu items.
        if kind.isAdditional, !Settings.bool(.showAdditionalViews) { kind = ReportKind(name: Settings.string(.defaultView)) }
        applyOptions()
        // Showing or hiding the additional styles changes no report.
        if kind != old.kind || reader.options != old.options { update() } else { updateSegments() }
    }

    private func applyOptions() {
        reader.options.switches = Settings.switches
        reader.options.dates = Settings.dates
    }

    /// The Mac's time zone, region, or 12-hour or 24-hour clock.
    @objc private func clockChanged() {
        if Settings.bool(.usesLocalTime) { settingsChanged() }
    }

    /// The other views change their fonts themselves.
    @objc private func textSizeChanged() {
        if kind == .html { update() }
    }

    /// The number of the last request for a report. Answers to earlier ones are not shown.
    private var request = 0
    /// The files in the columns of the Compare view.
    private var compared: [UUID] = []
    /// The files in the menu.
    private var listed: [UUID] = []

    /// Shows the current state everywhere. The report follows when the reader has made it.
    func update() {
        let files = files
        if !files.contains(where: { $0.id == selected }) { selected = files.first?.id }

        // Not addItems(withTitles:), which drops a path that is there twice.
        if files.map(\.id) != listed {
            listed = files.map(\.id)
            popup.removeAllItems()
            for file in files { popup.menu?.addItem(withTitle: Self.shortPath(file.path), action: nil, keyEquivalent: "") }
        }
        let number = files.firstIndex { $0.id == selected }
        popup.selectItem(at: number ?? -1)
        popup.isEnabled = files.count > 1  // with one file there is nothing to choose
        compare.canFilter = files.count > 1
        popup.toolTip = number.map { files[$0].path }
        updateSegments()

        request += 1
        let current = request, kind = kind
        guard let selected else {
            show(nil, hasMessages: false)
            if !isBusy { reportLost() }  // the last files can be lost while another is opened
            return
        }
        // The view can change without a new request, while files are opened.
        let isWanted: @MainActor () -> Bool = { [unowned self] in current == request && kind == self.kind }
        // Most reports are there at once. Until then the last one stays, so that nothing flickers.
        let wait = Task {
            try await Task.sleep(for: .seconds(0.3))
            try Task.checkCancellation()  // the report can come at the very moment when the wait is over
            if isWanted() { showWaiting() }
        }
        Task {
            defer { wait.cancel() }
            do {
                if kind == .compare {
                    let (rows, files) = try await reader.compare(isWanted: isWanted)
                    guard isWanted() else { return }
                    compared = files.reversed().map(\.id)
                    show(.compare(rows.map(\.reversed), files: files.reversed().map(\.path)), hasMessages: false)
                } else {
                    let report = try await reader.report(kind, of: selected, textFactor: TextSize.factor, isWanted: isWanted)
                    guard isWanted() else { return }
                    show(report.report, hasMessages: report.hasMessages)
                }
            } catch ReaderClient.Failure.closed {
                // Listed by reportLost().
            } catch {
                if isWanted(), !(error is CancellationError) { showFailure(error) }
            }
            if !isBusy { reportLost() }
        }
    }

    /// The user's own home folder: for a sandboxed app, macOS says "~" for the app's container.
    private static let home = unsafe getpwuid(getuid()).flatMap { unsafe String(validatingCString: $0.pointee.pw_dir) }

    /// "~/Desktop/a.mp4" instead of "/Users/name/Desktop/a.mp4".
    static func shortPath(_ path: String) -> String {
        guard let home, home.count > 1, path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }

    private func show(_ report: Report?, hasMessages: Bool) {
        spinner.stopAnimation(nil)
        message.isHidden = true
        let isCompare = kind == .compare
        popup.isHidden = isCompare
        compare.filters.isHidden = !isCompare
        glossary.isHidden = !hasMessages
        let (new, old) = hasMessages ? (glossaryConstraint!, fullHeightConstraint!) : (fullHeightConstraint!, glossaryConstraint!)
        if !new.isActive {
            old.isActive = false
            new.isActive = true
        }

        let view = reportView
        if unsafe view.superview !== content {
            content.subviews.forEach { $0.removeFromSuperview() }
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
            content.addSubview(view)
        }
        view.isHidden = false
        view.show(report)
    }

    /// Instead of the last report, which belongs to another file or view.
    private func showWaiting() {
        content.subviews.forEach { $0.isHidden = true }
        glossary.isHidden = true
        message.isHidden = true
        spinner.startAnimation(nil)
    }

    private func showFailure(_ error: any Error) {
        show(nil, hasMessages: false)
        content.subviews.forEach { $0.isHidden = true }
        message.stringValue = Self.explanation(error)
        message.isHidden = false
    }

    private static func explanation(_ error: any Error) -> String {
        switch error as? ReaderClient.Failure {
        case .crashed: "The report cannot be generated. The file may be damaged."
        case .tooLong: "The report took too long to generate. The file may be damaged."
        case .unavailable: "MediaInfo's file reader refused to start. Reinstall the application or restart your Mac."
        case .closed, nil: error.localizedDescription
        }
    }

    /// Always as a sheet, after one that is there already. Never runModal(): that would hold up everything
    /// that happens in the background, until somebody closes the alert.
    private func show(_ alert: NSAlert, then next: @escaping () -> Void = {}) {
        guard let window else { return next() }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if !window.isVisible { showWindow(nil) }
        alert.beginSheetModal(for: window) { _ in next() }
    }

    /// The service was used, but macOS passed on no file.
    func reportNothingReceived() {
        show(Self.alert("File Opening Failed", "macOS didn’t tell MediaInfo which file to analyze. Open the file from MediaInfo instead."))
    }

    /// Files that had to be opened again, and couldn't.
    private func reportLost() {
        let lost = reader.takeLost()
        guard !lost.isEmpty else { return }
        let one = lost.count == 1
        show(Self.alert("File Access Lost", Self.describe(lost, one ? "was closed." : "were closed.")
            + " MediaInfo had to open the files again, and couldn’t read " + (one ? "this one" : "these ones") + " anymore."))
        update()
    }

    private static func alert(_ title: String, _ text: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        return alert
    }

    /// "The file “a.wav” couldn't be opened.", "The files “a.wav” and “b.wav” …", or "4 files …" when there are more than three.
    static func describe(_ paths: [String], _ predicate: String) -> String {
        let names = paths.map { name in
            let name = (name as NSString).lastPathComponent
            return "“" + (name.count > 20 ? name.prefix(20) + "…" : name) + "”"
        }
        let subject = switch names.count {
        case 1: "The file " + names[0]
        case 2: "The files \(names[0]) and \(names[1])"
        case 3: "The files \(names[0]), \(names[1]), and \(names[2])"
        default: "\(names.count) files"
        }
        return subject + " " + predicate
    }

    private func setSegment(_ number: Int, _ symbol: String, _ size: CGFloat, _ toolTip: String) {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)
        segments.setImage(image?.withSymbolConfiguration(.init(pointSize: size, weight: .medium, scale: .large)), forSegment: number)
        segments.setToolTip(toolTip, forSegment: number)
        segments.setWidth(37, forSegment: number)
    }

    /// Selects the button of the current view, and shows or hides the button of the other views.
    private func updateSegments() {
        let other = Self.views.count, count = Settings.bool(.showAdditionalViews) ? other + 1 : other
        if segments.segmentCount != count {
            segments.segmentCount = count
            if count > other { setSegment(other, "ellipsis", 13, "Additional styles") }
        }
        segments.selectedSegment = Self.views.firstIndex { $0.kind == kind } ?? other
    }

    /// The view that is there already is not made again, unless it could not be shown.
    func show(_ kind: ReportKind) {
        guard kind != self.kind || !message.isHidden else { return }
        self.kind = kind
        if !isBusy { update() }
    }

    @objc private func selectFile() {
        // By what the menu lists: the reader can have lost a file since, which the menu does not know yet.
        guard !isBusy, listed.indices.contains(popup.indexOfSelectedItem) else {
            // While files are opened, the menu goes back to the file that is shown.
            popup.selectItem(at: listed.firstIndex { $0 == selected } ?? -1)
            return
        }
        let file = listed[popup.indexOfSelectedItem]
        guard file != selected || !message.isHidden else { return }
        selected = file
        update()
    }

    @objc func selectNextFile(_ sender: Any?) { stepFile(by: -1) }
    @objc func selectPreviousFile(_ sender: Any?) { stepFile(by: 1) }

    /// Compare has no menu of files: it shows all of them.
    private var canStepFile: Bool { !isBusy && kind != .compare && files.count > 1 }

    /// Up or down in the menu, as the arrow keys say, and from one end to the other.
    private func stepFile(by step: Int) {
        let files = files.map(\.id)
        guard canStepFile else { return }
        let number = files.firstIndex { $0 == selected } ?? 0
        selected = files[(number + step + files.count) % files.count]
        update()
    }

    @objc private func changeView(_ sender: NSSegmentedControl) {
        if Self.views.indices.contains(sender.selectedSegment) {
            show(Self.views[sender.selectedSegment].kind)
            return
        }
        // The last button: a menu. The selection stays until one of its views is chosen.
        updateSegments()
        let menu = NSMenu()
        for item in otherViewItems() {
            item.state = item.representedObject as? String == kind.name ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.maxX - sender.bounds.width / CGFloat(sender.segmentCount), y: sender.isFlipped ? sender.bounds.maxY + 4 : -4), in: sender)
    }

    /// Menu items for the output formats of the core, also for the View menu.
    func otherViewItems() -> [NSMenuItem] {
        CoreInformation.otherViews.map { kind, title in
            let item = NSMenuItem(title: title, action: #selector(selectView), keyEquivalent: "")
            item.target = self
            item.representedObject = kind.name
            return item
        }
    }

    @objc func selectView(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String { show(ReportKind(name: name)) }
    }

    @objc func selectNextView(_ sender: Any?) { stepView(by: 1) }
    @objc func selectPreviousView(_ sender: Any?) { stepView(by: -1) }

    /// Through the views in the order of the menus, and from the last one to the first.
    private func stepView(by step: Int) {
        let kinds = Self.views.map(\.kind) + (Settings.bool(.showAdditionalViews) ? CoreInformation.otherViews.map(\.kind) : [])
        guard let number = kinds.firstIndex(of: kind) else { return show(kinds[0]) }
        show(kinds[(number + step + kinds.count) % kinds.count])
    }

    @objc private func openGlossary() {
        guard let selected else { return }
        Task {
            if let site = try? await reader.glossary(of: selected), site.scheme == "https" { NSWorkspace.shared.open(site) }
        }
    }

    // MARK: Opening and closing

    @objc func openDocument(_ sender: Any?) {
        Task {
            let panel = OpenPanelConfiguration(canChooseDirectories: true, allowsMultipleSelection: true)
            if case .urls(let urls) = await OpenPanelPresenter.present(configuration: panel, attachedTo: window) { open(urls) }
        }
    }

    /// Adds files and folders to the list, and shows the newest, which is now at the top. Those that are open already
    /// move up there too.
    func open(_ urls: [URL]) {
        let urls = urls.filter(\.isFileURL)
        guard !urls.isEmpty, let window else { return }
        if isBusy {  // later, for example files opened from the Finder in several steps
            waiting += urls
            return
        }
        isBusy = true
        reader.options.captions = Settings.string(.displayCaptions)
        reader.options.isFullParsing = Settings.bool(.isFullParsing)
        let progress = ProgressSheet(cancel: stopOpening)
        progress.begin(on: window, after: .seconds(urls.count > 1 ? 0.15 : 0.6))
        isCanceled = false
        Task {
            var opened: [UUID] = [], recent: [Data] = [], unreadable: [String] = [], damaged: [String] = [], failure: (any Error)?
            for (number, url) in urls.enumerated() where !isCanceled && failure == nil {
                progress.text = "Opening file \(number + 1) of \(urls.count)…"
                let prepared = await FileAccess.prepare(url, wantsBookmark: urls.count - number <= RecentFiles.limit)
                // A slow disk can take longer than stopOpening() waits. After that, nothing could end the reader any more.
                if isCanceled { break }
                guard let file = prepared else {
                    unreadable.append(url.path)
                    continue
                }
                var count = 0
                @MainActor func open(_ path: String) async throws {
                    let new = try await reader.open(path, right: file.right)
                    count += new.count
                    opened += new
                }
                do {
                    do {
                        try await open(file.path)
                        if count == 0 { unreadable.append(url.path) }
                    } catch ReaderClient.Failure.crashed {
                        // In a folder, one damaged file must not keep the others away: one by one.
                        let files = await FileAccess.files(in: url)
                        if files.isEmpty { damaged.append(url.path) }
                        for path in files where !isCanceled {
                            do { try await open(path) } catch ReaderClient.Failure.crashed { damaged.append(path) }
                        }
                    }
                } catch {
                    if !(error is CancellationError) { failure = error }
                }
                if count > 0, let bookmark = file.bookmark { recent.append(bookmark) }
            }
            progress.end()
            isBusy = false
            if isCanceled { waiting = [] }
            isCanceled = false  // or stopOpening() could still end an export that follows at once
            RecentFiles.add(recent)
            if let newest = files.first(where: { opened.contains($0.id) }) { selected = newest.id }
            update()
            finishOpening(unreadable: unreadable, damaged: damaged, failure: failure)
        }
    }

    private var waiting: [URL] = []
    /// An export that was confirmed while files were being opened.
    private var waitingExport: (format: String, url: URL)?
    private var isCanceled = false

    /// The file that is being read may finish, if it is quick. Otherwise the reader is ended, and has to
    /// open the other files again.
    private func stopOpening() {
        isCanceled = true
        Task {
            try await Task.sleep(for: .seconds(1))
            if isBusy, isCanceled { reader.cancel() }
        }
    }

    private func finishOpening(unreadable: [String], damaged: [String], failure: (any Error)?) {
        var alerts: [NSAlert] = []
        if !unreadable.isEmpty { alerts.append(Self.alert("File Opening Failed", Self.describe(unreadable, "couldn’t be opened."))) }
        if !damaged.isEmpty {
            let text = Self.describe(damaged, "couldn’t be opened.") + (damaged.count == 1 ? " The file may be damaged." : " They may be damaged.")
            alerts.append(Self.alert("File Parsing Failed", text))
        }
        if let failure { alerts.append(Self.alert("File Opening Failed", Self.explanation(failure))) }
        func next() {
            if alerts.isEmpty || isQuitting {
                openWaiting()
            } else {
                show(alerts.removeFirst(), then: next)
            }
        }
        next()
    }

    /// What was asked for in the meantime. After an export, this is called again.
    private func openWaiting() {
        if let export = waitingExport {
            waitingExport = nil
            write(export.format, to: export.url)
            return
        }
        let urls = waiting
        waiting = []
        open(urls)
    }

    private func close(_ files: Set<UUID>) {
        guard !isBusy, !files.isEmpty else { return }
        // The next file takes its place, or the one before the last.
        let all = self.files.map(\.id)
        if let old = selected, files.contains(old), let number = all.firstIndex(of: old) {
            selected = all[number...].first { !files.contains($0) } ?? all[..<number].last { !files.contains($0) }
        }
        closing.formUnion(files)
        Task {
            await reader.close(files)
            closing.subtract(files)
        }
        update()  // its report is asked for after the closing
    }

    /// The file that is shown. Compare shows all of them, so there it is the one in the first column.
    @objc func closeFile(_ sender: Any?) {
        if let file = kind == .compare ? files.first?.id : selected { close([file]) }
    }

    @objc func closeAllFiles(_ sender: Any?) { close(Set(files.map(\.id))) }

    // MARK: Export

    private var exporter: ExportPanel?

    @objc func export(_ sender: Any?) {
        guard let window, !files.isEmpty, !isBusy else { return }
        let exporter = ExportPanel()
        self.exporter = exporter
        exporter.panel.beginSheetModal(for: window) { [weak self] response in
            defer { self?.exporter = nil }
            guard let self, response == .OK, let url = exporter.panel.url else { return }
            exporter.panel.orderOut(nil)
            Settings.set(.exportFormat, exporter.format)
            write(exporter.format, to: url)
        }
    }

    /// Whether there is an export that is not finished.
    var hasExport: Bool { isWriting || waitingExport != nil }

    /// Before the app quits. False if an export failed, which has then been said. One that waits for files being
    /// opened does not wait for them any more, nor for alerts about them.
    func finishExport() async -> Bool {
        hasExportFailed = false
        if waitingExport != nil {
            if isBusy {
                isQuitting = true
                stopOpening()
            } else {
                openWaiting()
            }
        }
        while hasExport { try? await Task.sleep(for: .seconds(0.05)) }
        isQuitting = false
        return !hasExportFailed
    }

    private var hasExportFailed = false, isQuitting = false

    private func write(_ format: String, to url: URL) {
        guard let window else { return }
        if isBusy {  // files from the Finder can arrive while the save panel is open
            waitingExport = (format, url)
            return
        }
        isBusy = true
        let progress = ProgressSheet(cancel: reader.cancel)
        progress.text = "Exporting…"
        progress.begin(on: window, after: .seconds(0.6))
        isWriting = true
        Task {
            var alert: NSAlert?
            do {
                let text = try await reader.export(format)
                guard !text.isEmpty else { throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "The report is empty."]) }
                try await FileAccess.write(text, to: url)
            } catch {
                if !(error is CancellationError) {
                    alert = Self.alert("File Export Failed", Self.explanation(error))
                }
            }
            progress.end()
            isBusy = false
            isWriting = false
            if alert != nil { hasExportFailed = true }
            // An other view or file may have been chosen, or the reader started again.
            update()
            if let alert { show(alert, then: openWaiting) } else { openWaiting() }
        }
    }

    // MARK: Find

    override func performTextFinderAction(_ sender: Any?) { searchableText?.text.performTextFinderAction(sender) }

    // MARK: Options

    @objc func toggleAdvancedFields(_ sender: Any?) {
        reader.options.showsEveryField.toggle()
        update()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(selectView):
            item.state = item.representedObject as? String == kind.name ? .on : .off
            return !isBusy
        case #selector(performTextFinderAction):
            guard let view = searchableText, view.text.validateUserInterfaceItem(item) else { return false }
            return item.tag == NSTextFinder.Action.showFindInterface.rawValue || view.hasQuery
        case #selector(selectNextView), #selector(selectPreviousView):
            return !isBusy && window?.isKeyWindow == true
        case #selector(selectNextFile), #selector(selectPreviousFile):
            return canStepFile && window?.isKeyWindow == true
        case #selector(toggleAdvancedFields):
            item.title = reader.options.showsEveryField ? "Hide Advanced Fields" : "Show Advanced Fields"
            return !isBusy
        case #selector(closeFile), #selector(closeAllFiles), #selector(export):
            // For a single file there is Close File.
            let least = item.action == #selector(closeAllFiles) ? 2 : 1
            return !isBusy && files.count >= least && window?.attachedSheet == nil
        case #selector(openDocument):
            return !isBusy && window?.attachedSheet == nil
        default:
            return true
        }
    }

    // MARK: Toolbar

    private static let viewItem = NSToolbarItem.Identifier("View")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.viewItem] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.viewItem] }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard identifier == Self.viewItem else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = "View"
        // With the space that macOS leaves, the buttons are as far from the edge as the close button at the left: 20 points.
        let holder = NSView()
        holder.addSubview(segments)
        segments.translatesAutoresizingMaskIntoConstraints = false
        holder.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            segments.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            segments.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -8),
            segments.topAnchor.constraint(equalTo: holder.topAnchor),
            segments.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
        ])
        item.view = holder
        return item
    }
}

/// The content of the window, onto which files can be dropped.
private final class DropView: NSView {
    var open: ([URL]) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func urls(_ sender: any NSDraggingInfo) -> [URL] {
        sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        unsafe window?.attachedSheet == nil && !urls(sender).isEmpty ? .copy : []
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let files = urls(sender)
        // After the drag has ended, so that the Finder does not wait for the analysis.
        DispatchQueue.main.async { self.open(files) }
        return !files.isEmpty
    }
}
