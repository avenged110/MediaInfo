// MARK: - ReaderClient.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The open files, and everything the app asks its reader about them.
///
/// No file is there twice: one that is opened again is read again, and moves to the end of the list, where the newest is.
///
/// The reader can end at any time: a damaged file can crash it, and a slow one can be given up. The list
/// of files is therefore kept here. When it is needed again, a new reader opens the same files, in the
/// same order and with the same options as before.
@MainActor
final class ReaderClient {
    struct OpenFile: Identifiable, Sendable {
        let id = UUID()
        let path: String
        /// See `FoundFile`.
        fileprivate var place: String, mark: String
        fileprivate let right: String?
        fileprivate let options: ReaderOptions
        /// How long reading it took, to judge what is too long another time.
        fileprivate let duration: Duration
    }

    enum Failure: Error {
        /// The reader ended twice while it worked on this.
        case crashed
        case tooLong
        /// The reader does not start.
        case unavailable
        /// The file is not open any more.
        case closed
    }

    private(set) var files: [OpenFile] = []
    var options = ReaderOptions()

    private var process: ReaderProcess?
    private var lost: [String] = []
    /// How often `cancel()` was called, and how often it had been when the current request was made.
    private var cancels = 0, seen = 0
    private var isCanceled: Bool { cancels != seen }
    private var last: Task<Void, Never>?

    /// For one answer. Even large files need a fraction of this.
    static var limit = Duration.seconds(60)

    // MARK: Requests

    func information() async throws -> ReaderInformation {
        try await alone { [self] in
            guard case .information(let information) = try await ask({ .information }) else { throw Failure.crashed }
            return information
        }
    }

    /// Opens a file, or every file in a folder, and returns the files. If that fails, one that was open stays as it was.
    func open(_ path: String, right: String?) async throws -> [UUID] {
        try await alone { [self] in
            let start = SuspendingClock.now, options = options
            // Without a limit: a large file on a slow disk is not an error, and the user can cancel.
            let reply = try await ask({ .open(path: path, right: right) }, limit: nil)
            func file(_ found: FoundFile) -> OpenFile {
                OpenFile(path: found.path, place: found.place, mark: found.mark, right: right, options: options, duration: SuspendingClock.now - start)
            }
            var new: [OpenFile] = []
            switch reply {
            case .opened(let found):
                new = found.map(file)
                files += new
            case .openedFolder(let found):
                // The new ones come after those that were open.
                var known = Dictionary(files.map { ($0.path, $0) }) { first, _ in first }
                files = found.map { found in
                    if let old = known.removeValue(forKey: found.path) { return old }
                    new.append(file(found))
                    return new.last!
                }
            default:
                throw Failure.crashed
            }
            await drop(repeated)
            await drop(renamed(new))
            let open = Set(files.map(\.id))
            return new.map(\.id).filter(open.contains)
        }
    }

    func close(_ ids: Set<UUID>) async {
        try? await alone(canBeCanceled: false) { [self] in
            await drop(files.indices.filter { ids.contains(files[$0].id) })
        }
    }

    /// Removes files here and in the reader.
    private func drop(_ numbers: [Int]) async {
        guard !numbers.isEmpty else { return }
        let request = request(.close(numbers), files: files.count, options), ids = Set(numbers.map { files[$0].id })
        files.removeAll { ids.contains($0.id) }
        // Without a reader there is nothing to close. If this fails, the next request finds out.
        if let process, process.isAlive { _ = try? await process.send(request, limit: Self.limit) }
    }

    /// The files that are in the list once more further down. The path alone counts too, in case that macOS did not
    /// say where one of them really is, or that a link leads to another place now.
    private var repeated: [Int] {
        var seen = Set<String>()
        return files.indices.reversed().filter { number in
            let names = [files[number].path, files[number].place].filter { !$0.isEmpty }
            defer { seen.formUnion(names) }
            return names.contains(where: seen.contains)
        }
    }

    /// The files that are open under the name they had before: the same file is now among the new ones, and no longer
    /// where it was. If it is still there too, these are two names of one file, which stay two files here.
    private func renamed(_ new: [OpenFile]) async -> [Int] {
        let marks = Set(new.map(\.mark)).subtracting([""]), ids = Set(new.map(\.id))
        let numbers = files.indices.filter { marks.contains(files[$0].mark) && !ids.contains(files[$0].id) }
        guard !numbers.isEmpty else { return [] }
        let moved = await FileAccess.moved(numbers.map { (files[$0].place, files[$0].mark) })
        return zip(numbers, moved).filter(\.1).map(\.0)
    }

    /// The report of one file. `isWanted` is asked when its turn has come.
    func report(_ kind: ReportKind, of file: UUID, textFactor: Double, isWanted: @escaping @MainActor () -> Bool) async throws -> FileReport {
        let reply = try await alone { [self] in
            guard isWanted() else { throw CancellationError() }
            return try await ask({ [self] in .report(kind, file: try number(of: file), textFactor: textFactor) })
        }
        return try await FileReport.make(reply, isGraph: kind == .graph)
    }

    /// All files side by side, with the files in the order of the columns.
    func compare(isWanted: @escaping @MainActor () -> Bool) async throws -> (rows: [CompareRow], files: [OpenFile]) {
        try await alone { [self] in
            guard isWanted() else { throw CancellationError() }
            guard case .compare(let rows) = try await ask({ .compare }) else { throw Failure.crashed }
            return (rows, files)
        }
    }

    /// All files in one text.
    func export(_ format: String) async throws -> String {
        try await alone { [self] in
            guard case .text(let text, _) = try await ask({ .export(format: format) }, limit: nil) else { throw Failure.crashed }
            return text
        }
    }

    func glossary(of file: UUID) async throws -> URL? {
        try await alone { [self] in
            guard case .text(let text, _) = try await ask({ [self] in .glossary(file: try number(of: file)) }) else { throw Failure.crashed }
            return URL(string: text)
        }
    }

    /// Gives up what the reader is doing now, and every report that waits. These requests throw CancellationError.
    func cancel() {
        cancels += 1
        process?.end()
    }

    /// The paths of files that a new reader could not open again, since the last call.
    func takeLost() -> [String] {
        defer { lost = [] }
        return lost
    }

    // MARK: The reader

    /// One request after the other, in the order of the calls.
    private func alone<Answer: Sendable>(canBeCanceled: Bool = true, _ work: @escaping @MainActor () async throws -> Answer) async throws -> Answer {
        let previous = last, count = cancels
        let task = Task {
            await previous?.value
            seen = canBeCanceled ? count : cancels
            if isCanceled { throw CancellationError() }
            return try await work()
        }
        last = Task { _ = await task.result }
        return try await task.value
    }

    private func number(of file: UUID) throws -> Int {
        guard let number = files.firstIndex(where: { $0.id == file }) else { throw Failure.closed }
        return number
    }

    private func request(_ action: ReaderRequest.Action, files: Int, _ options: ReaderOptions) -> ReaderRequest {
        ReaderRequest(files: files, options: options, action: action)
    }

    /// Asks once more if the reader ends, since that may have had another reason.
    private func ask(_ action: () throws -> ReaderRequest.Action, limit: Duration? = ReaderClient.limit) async throws -> ReaderReply {
        for _ in 0..<2 {
            let process = try await runningProcess()
            do {
                let reply = try await process.send(request(try action(), files: files.count, options), limit: limit)
                if case .outdated = reply {
                    process.end()
                    continue
                }
                return reply
            } catch let error as ReaderProcess.Ended {
                process.end()
                if isCanceled { throw CancellationError() }
                if error.isLate { throw Failure.tooLong }
            }
        }
        throw Failure.crashed
    }

    /// The reader, with all files open.
    private func runningProcess() async throws -> ReaderProcess {
        if let process, process.isAlive { return process }
        var process = try await startProcess()
        var files = files, failed: [String] = [], number = 0, crashes: [UUID: Int] = [:]
        while number < files.count {
            let file = files[number]
            do {
                let reply = try await process.send(request(.open(path: file.path, right: file.right), files: number, file.options),
                                                   limit: max(Self.limit, file.duration * 4))
                let found = switch reply {
                case .opened(let found): found
                case .openedFolder(let found): Array(found.dropFirst(number))
                default: [FoundFile]()
                }
                let count = found.count
                if count > 1 {
                    _ = try await process.send(request(.close(Array(number + 1..<number + count)), files: number + count, file.options), limit: Self.limit)
                }
                if count > 0 {
                    // Another file can have taken the place since then.
                    (files[number].place, files[number].mark) = (found[0].place, found[0].mark)
                    number += 1
                } else {  // moved, or on a disk that is gone
                    failed.append(files.remove(at: number).path)
                }
            } catch let error as ReaderProcess.Ended {
                if isCanceled { throw CancellationError() }
                crashes[file.id, default: 0] += 1
                if crashes[file.id] == 2 || error.isLate { failed.append(files.remove(at: number).path) }
                number = 0
                process = try await startProcess()
            }
        }
        self.files = files
        lost += failed
        return process
    }

    /// A reader that answers. So a reader that can not start is never mistaken for a damaged file.
    private func startProcess() async throws -> ReaderProcess {
        for _ in 0..<2 {
            let process = ReaderProcess()
            self.process = process
            do {
                _ = try await process.send(request(.information, files: 0, options), limit: .seconds(30))
                return process
            } catch is ReaderProcess.Ended {
                process.end()
                if isCanceled { throw CancellationError() }
            }
        }
        throw Failure.unavailable
    }
}
