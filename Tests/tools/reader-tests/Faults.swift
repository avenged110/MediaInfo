// MARK: - Faults.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only
//
// Only in the reader that Tests/run-tests builds, never in the app: what damaged files could do to the
// core, by the name of the file.

import Foundation

nonisolated enum Faults {
    static func open(_ path: String) -> ReaderReply? {
        let name = (path as NSString).lastPathComponent
        if name.hasPrefix("crash-") { abort() }
        let inside = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
        if inside.contains(where: { $0.hasPrefix("crash-") }) { abort() }
        if name.hasPrefix("hang-") { while true { sleep(1000) } }
        // These need a memory that survives the crash: the reader can write in its own container, only there.
        let mark = NSTemporaryDirectory() + name, isKnown = FileManager.default.fileExists(atPath: mark)
        if name.hasPrefix("once-") {
            if !isKnown, FileManager.default.createFile(atPath: mark, contents: nil) { abort() }
            try? FileManager.default.removeItem(atPath: mark)
        }
        if name.hasPrefix("later-") {
            if isKnown { abort() }
            FileManager.default.createFile(atPath: mark, contents: nil)
        }
        // What the reader may do with a file while it has the right to read it.
        if name.hasPrefix("rights-") {
            func can(_ flags: Int32, _ path: String) -> Bool {
                let file = Darwin.open(path, flags)
                if file >= 0 { Darwin.close(file) }
                return file >= 0
            }
            let folder = (path as NSString).deletingLastPathComponent
            return .opened([
                "read \(can(O_RDONLY, path))", "write \(can(O_WRONLY, path))", "append \(can(O_RDWR | O_APPEND, path))",
                "truncate \(truncate(path, 0) == 0)", "rename \(rename(path, path + "2") == 0)", "delete \(unlink(path) == 0)",
                "date \(utimes(path, nil) == 0)", "mode \(chmod(path, 0o600) == 0)",
                "attribute \(setxattr(path, "test", "x", 1, 0, 0) == 0)",
                "create \(can(O_WRONLY | O_CREAT, folder + "/new"))", "sibling \(can(O_RDONLY, folder + "/sibling.mp4"))",
                "list \((try? FileManager.default.contentsOfDirectory(atPath: folder)) != nil)",
                "network \(canConnect())",
            ].map(FoundFile.init))
        }
        return nil
    }

    static func report(_ path: String) {
        let name = (path as NSString).lastPathComponent
        if name.hasPrefix("viewcrash-") { abort() }
        if name.hasPrefix("viewhang-") { while true { sleep(1000) } }
    }

    /// To this Mac only. The sandbox refuses that with another error than a port where nobody listens.
    private static func canConnect() -> Bool {
        let number = socket(AF_INET, SOCK_STREAM, 0)
        guard number >= 0 else { return false }
        defer { close(number) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(9).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(number, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        return result == 0 || errno != EPERM
    }
}
