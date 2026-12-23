// MARK: - ReaderProcess.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Synchronization

/// One running reader. It ends with its connection, and is never used again after that: `ReaderClient` starts another.
///
/// NSXPCConnection may be used from any thread, but is not marked so.
nonisolated final class ReaderProcess: @unchecked Sendable {
    /// The reader has ended without an answer.
    struct Ended: Error {
        /// Because the answer took too long.
        let isLate: Bool
    }

    private struct State {
        var isAlive = true, isLate = false
    }

    private let connection: NSXPCConnection
    private let state = Mutex(State())

    var isAlive: Bool { state.withLock(\.isAlive) }

    init() {
        connection = NSXPCConnection(serviceName: (Bundle.main.bundleIdentifier ?? "") + ".reader")
        connection.remoteObjectInterface = NSXPCInterface(with: (any ReaderInterface).self)
        // Every connection gets a reader of its own. With one shared reader, macOS waits up to ten seconds
        // before it starts it again after a crash. That is also what happens if macOS ever loses this method.
        let instance = NSSelectorFromString("_setUUID:")
        if connection.responds(to: instance) { _ = unsafe connection.perform(instance, with: NSUUID()) }
        connection.interruptionHandler = { [weak self] in self?.end() }
        connection.invalidationHandler = { [weak self] in self?.state.withLock { $0.isAlive = false } }
        connection.resume()
    }

    deinit { connection.invalidate() }

    /// Ends the reader at once, whatever it is doing. Requests without an answer throw `Ended`.
    func end() {
        state.withLock { $0.isAlive = false }
        connection.invalidate()
    }

    func send(_ request: ReaderRequest, limit: Duration? = nil) async throws -> ReaderReply {
        let data = try JSONEncoder().encode(request)
        let timer = limit.map { limit in
            Task { [weak self] in
                try await Task.sleep(for: limit, clock: .suspending)  // the time that the Mac sleeps does not count
                try Task.checkCancellation()  // the answer can come at the very moment when the wait is over
                self?.state.withLock { $0.isLate = true }
                self?.end()
            }
        }
        defer { timer?.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            let answer = Answer(continuation)
            let proxy = connection.remoteObjectProxyWithErrorHandler { [weak self] _ in
                answer.resume(.failure(Ended(isLate: self?.state.withLock(\.isLate) ?? false)))
            }
            guard let reader = proxy as? any ReaderInterface else { return answer.resume(.failure(Ended(isLate: false))) }
            reader.answer(data) { data in
                // On a thread of the connection, so that large answers do not delay the app.
                answer.resume(Result { try JSONDecoder().decode(ReaderReply.self, from: data) }.mapError { _ in Ended(isLate: false) })
            }
        }
    }

    /// Resumes once, whatever the connection does.
    private final class Answer: Sendable {
        private let continuation: Mutex<CheckedContinuation<ReaderReply, any Error>?>

        init(_ continuation: CheckedContinuation<ReaderReply, any Error>) { self.continuation = Mutex(continuation) }

        func resume(_ result: Result<ReaderReply, Ended>) {
            let waiting = continuation.withLock { waiting in
                defer { waiting = nil }
                return waiting
            }
            waiting?.resume(with: result.mapError { $0 })
        }
    }
}
