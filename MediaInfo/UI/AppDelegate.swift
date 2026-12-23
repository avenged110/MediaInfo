// MARK: - AppDelegate.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import AppKit
import SwiftUI

@main @MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var main: MainWindowController!
    private lazy var settings = SettingsWindowController(.init(
        title: "MediaInfo Settings", sizing: .fitToContent(width: 640),
        tabs: [.swiftUI(id: "settings", title: "Settings") { SettingsView { [unowned self] in main.settingsChanged() } }],
        tabBar: .hidden))
    /// "Additional Styles" in the View menu: a submenu, or a disabled item if the setting is off.
    private let additionalStyles = NSMenuItem(title: "Additional Styles", action: nil, keyEquivalent: "")
    private let additionalStylesMenu = NSMenu(title: "Additional Styles")
    /// The Edit menu and the delegate that MenuBarKit gave it, which makes all of its items but Find.
    private weak var editMenu: NSMenu?, standardEditMenu: (any NSMenuDelegate)?

    static func main() {
        let app = NSApplication.shared, delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The shared settings window asks for the log. This app has none, and never writes one.
        Logger.bootstrap(.init(fileName: "MediaInfo.log", destination: .containerLibraryLogs, isEnabled: { false }))
        Settings.register()
        MenuBarPolicy.disableAutomaticWindowTabbing()
        MenuBarPolicy.suppressInputMenuItems()
        OpenPanelPresenter.defaults.directory = .system  // where the last panel was
        main = MainWindowController()  // before files arrive in application(_:open:)
        NSApp.mainMenu = makeMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        StandardEditMenu.install(undoRedo: .suppressed)
        editMenu = NSApp.mainMenu?.item(withTitle: "Edit")?.submenu
        standardEditMenu = editMenu?.delegate
        editMenu?.delegate = self
        editMenu.map(menuNeedsUpdate)  // the shortcuts of Find have to work before the menu opens for the first time
        main.showWindow(nil)
        NSApp.activate()
        RecentFiles.refresh()
        Task {
            await main.start()
        }
    }

    /// Files may have come or gone meanwhile.
    func applicationDidBecomeActive(_ notification: Notification) { RecentFiles.refresh() }

    /// Finishes writing an exported file first. If that fails, the app stays open and says so.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard main.hasExport else { return .terminateNow }
        Task {
            sender.reply(toApplicationShouldTerminate: await main.finishExport())
        }
        return .terminateLater
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func application(_ application: NSApplication, open urls: [URL]) {
        main.showWindow(nil)
        main.open(urls)
    }

    /// The service "Analyze with MediaInfo".
    @objc func analyzeService(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        var urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if urls.isEmpty, let path = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), path.hasPrefix("/") {
            urls = [URL(fileURLWithPath: path)]
        }
        main.showWindow(nil)
        if urls.isEmpty { main.reportNothingReceived() } else { main.open(urls) }
    }

    /// The standard About panel, as AboutPanel.show() opens it, with the version of the core added.
    @objc private func showAbout(_ sender: Any?) {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [.version: "MediaInfoLib \(CoreInformation.version)"]
        if let url = Bundle.main.url(forResource: "Credits", withExtension: "html"), let html = try? String(contentsOf: url, encoding: .utf8) {
            options[.credits] = AboutPanel.credits(fromHTML: html)
        }
        NSApp.orderFrontStandardAboutPanel(options: options)
    }

    @objc private func showSettings(_ sender: Any?) { settings.open() }

    // MARK: Menus

    /// Everything but the Edit menu, which MenuBarKit installs. There is no Help menu.
    private func makeMenu() -> NSMenu {
        let bar = NSMenu()

        @discardableResult
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            menu.items = items
            bar.addItem(submenu(title, menu))
            return menu
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }
        func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = menu
            return item
        }
        func view(_ title: String, _ kind: ReportKind, _ key: String = "") -> NSMenuItem {
            let item = item(title, #selector(MainWindowController.selectView), key, target: main)
            item.representedObject = kind.name
            return item
        }

        let services = NSMenu(title: "Services"), recent = NSMenu(title: "Open Recent")
        recent.delegate = self
        menu("MediaInfo", [
            item("About MediaInfo", #selector(showAbout), "?", target: self), .separator(),
            item("Settings…", #selector(showSettings), ",", target: self), .separator(),
            submenu("Services", services), .separator(),
            item("Hide MediaInfo", #selector(NSApplication.hide), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications), "h", [.option, .command]),
            item("Show All", #selector(NSApplication.unhideAllApplications)), .separator(),
            item("Quit MediaInfo", #selector(NSApplication.terminate), "q"),
        ])
        menu("File", [
            item("Open…", #selector(MainWindowController.openDocument), "o", target: main),
            submenu("Open Recent", recent), .separator(),
            item("Export…", #selector(MainWindowController.export), "e", target: main), .separator(),
            item("Close File", #selector(MainWindowController.closeFile), target: main),
            item("Close All Files", #selector(MainWindowController.closeAllFiles), target: main),
            item("Close Window", #selector(NSWindow.performClose), "w"),
        ])
        let nextView = item("Next View Style", #selector(MainWindowController.selectNextView), target: main)
        let previousView = item("Previous View Style", #selector(MainWindowController.selectPreviousView), target: main)
        let nextFile = item("Next File", #selector(MainWindowController.selectNextFile), target: main)
        let previousFile = item("Previous File", #selector(MainWindowController.selectPreviousFile), target: main)
        // Only in the main window: a menu takes its shortcuts away from text fields, such as the file name in the save panel.
        main.keyWindowChanged = { isKey in
            nextView.keyEquivalent = isKey ? "\u{F703}" : ""  // the arrow keys
            previousView.keyEquivalent = isKey ? "\u{F702}" : ""
            nextFile.keyEquivalent = isKey ? "\u{F700}" : ""
            previousFile.keyEquivalent = isKey ? "\u{F701}" : ""
        }
        let viewMenu = menu("View", [
            view("Basic", .easy, "1"), view("List", .list, "2"), view("Compare", .compare, "3"),
            additionalStyles, nextView, previousView, .separator(),
            nextFile, previousFile, .separator(),
            // The window controller changes the title to "Hide…" while they are shown.
            item("Show Advanced Fields", #selector(MainWindowController.toggleAdvancedFields), "s", [.option, .command], target: main),
            item("Show Toolbar", #selector(NSWindow.toggleToolbarShown), "t", [.option, .command]), .separator(),
            // Without this one, macOS would add its own, with no separator.
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen), "f", [.control, .command]),
        ])
        viewMenu.delegate = self
        NSApp.windowsMenu = menu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize), "m"),
            item("Zoom", #selector(NSWindow.performZoom)), .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront)),
        ])
        NSApp.servicesMenu = services
        return bar
    }

    /// "Open Recent", "Additional Styles" and "Find" are made when they open.
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === editMenu {
            standardEditMenu?.menuNeedsUpdate?(menu)
            return addFind(to: menu)
        }
        if menu.items.contains(additionalStyles) { return updateAdditionalStyles() }
        menu.removeAllItems()
        addRecentFiles(to: menu)
        let hasFiles = menu.numberOfItems > 0
        if hasFiles { menu.addItem(.separator()) }
        let clear = NSMenuItem(title: "Clear Menu", action: hasFiles ? #selector(clearRecentFiles) : nil, keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)
    }

    /// Only visible while a view with a find bar is shown. The items stay in the menu, because macOS does not
    /// update it for a shortcut: the window controller then says whether they are enabled.
    private func addFind(to menu: NSMenu) {
        let find = NSMenu(title: "Find")
        let commands: [(String, NSTextFinder.Action, String, NSEvent.ModifierFlags)] = [
            ("Find…", .showFindInterface, "f", .command), ("Find Next", .nextMatch, "g", .command),
            ("Find Previous", .previousMatch, "g", [.shift, .command]),
        ]
        for (title, action, key, modifiers) in commands {
            let item = NSMenuItem(title: title, action: #selector(MainWindowController.performTextFinderAction), keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.tag = action.rawValue
            item.target = main  // not the text, which may not have the keyboard focus
            item.allowsKeyEquivalentWhenHidden = true
            find.addItem(item)
        }
        let item = NSMenuItem(title: "Find", action: nil, keyEquivalent: "")
        item.submenu = find
        item.allowsKeyEquivalentWhenHidden = true
        for item in [.separator(), item] {
            item.isHidden = main.searchableText == nil
            menu.addItem(item)
        }
    }

    private func updateAdditionalStyles() {
        let isShown = Settings.bool(.showAdditionalViews)
        if isShown { additionalStylesMenu.items = main.otherViewItems() }
        additionalStyles.submenu = isShown ? additionalStylesMenu : nil
        // Without a submenu the item would keep its action and stay enabled. With one again it would stay disabled.
        if !isShown { additionalStyles.action = nil }
        additionalStyles.isEnabled = isShown
    }

    /// The same files in the menu of the Dock icon.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        addRecentFiles(to: menu)
        return menu
    }

    private func addRecentFiles(to menu: NSMenu) {
        for file in RecentFiles.items {
            let url = file.url, item = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecent), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            item.toolTip = url.path
            item.image = file.icon
            menu.addItem(item)
        }
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        main.showWindow(nil)
        main.open([url])
    }

    @objc private func clearRecentFiles(_ sender: Any?) { RecentFiles.clear() }
}
