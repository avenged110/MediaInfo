// MARK: - FileRight.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The right to read one file or folder, which the app gives to the reader as a text.
///
/// These are the sandbox extensions that macOS itself uses for this. The documented way, a bookmark, would
/// also allow the reader to write, and would last until the reader ends. This one allows reading only, and
/// ends with the file. The functions are not in the SDK, so they are looked up: without them nothing opens,
/// and Tests/run-tests says so.
nonisolated enum FileRight {
    /// In the app, while it has access itself.
    static func make(for path: String) -> String? {
        typealias Function = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>, UInt32) -> UnsafeMutablePointer<CChar>?
        guard let address = unsafe find("sandbox_extension_issue_file") else { return nil }
        guard let text = unsafe unsafeBitCast(address, to: Function.self)("com.apple.app-sandbox.read", path, 0) else { return nil }
        defer { unsafe free(text) }
        return unsafe String(cString: text)
    }

    /// In the reader. Returns what `end` needs, or -1.
    static func use(_ right: String) -> Int64 {
        typealias Function = @convention(c) (UnsafePointer<CChar>) -> Int64
        guard let address = unsafe find("sandbox_extension_consume") else { return -1 }
        return unsafe unsafeBitCast(address, to: Function.self)(right)
    }

    static func end(_ handle: Int64) {
        typealias Function = @convention(c) (Int64) -> Int32
        guard handle >= 0, let address = unsafe find("sandbox_extension_release") else { return }
        _ = unsafe unsafeBitCast(address, to: Function.self)(handle)
    }

    private static func find(_ name: String) -> UnsafeMutableRawPointer? {
        unsafe dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)  // RTLD_DEFAULT
    }
}
