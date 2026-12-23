// MARK: - ReaderService.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Synchronization
import XPC

/// Answers the requests of the app, one after the other.
///
/// The core runs on one thread of its own, because its options are global. Nothing here waits for the
/// core, so the end of the connection is noticed even while a damaged file keeps the core busy.
nonisolated final class ReaderService: NSObject, ReaderInterface, NSXPCListenerDelegate, @unchecked Sendable {
    private let thread = CoreThread()
    // Only used on that thread.
    private let list = MediaInfoList()
    private var options: ReaderOptions?
    private var isHeld = false

    override init() {
        super.init()
        thread.run {
            // The labels of all fields, in American English.
            if let url = Bundle.main.url(forResource: "Language", withExtension: "csv"), let language = try? String(contentsOf: url, encoding: .utf8) {
                MediaInfoList.setLanguage(language)
            }
        }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: (any ReaderInterface).self)
        connection.exportedObject = self
        // The app has quit, or has given up on a file. At once, whatever the core is doing.
        connection.invalidationHandler = { _exit(0) }
        connection.resume()
        return true
    }

    func answer(_ request: Data, reply: @escaping @Sendable (Data) -> Void) {
        thread.run { [self] in
            guard let request = try? JSONDecoder().decode(ReaderRequest.self, from: request) else { return reply(Data()) }
            guard request.files == list.count else { return send(.outdated, reply) }
            apply(request.options)
            perform(request.action, reply)
            // macOS may end a service that has nothing to do. With open files there is something to lose.
            if isHeld != (list.count > 0) {
                isHeld.toggle()
                if isHeld { xpc_transaction_begin() } else { xpc_transaction_end() }
            }
        }
    }

    private func send(_ answer: ReaderReply, _ reply: @Sendable (Data) -> Void) {
        reply((try? JSONEncoder().encode(answer)) ?? Data())
    }

    private func apply(_ new: ReaderOptions) {
        guard new != options else { return }
        options = new
        MediaInfoList.showsEveryField = new.showsEveryField
        MediaInfoList.option("ParseSpeed", new.isFullParsing ? "1" : "0.5")
        list.option("File_DisplayCaptions", new.captions)
        for (name, isOn) in new.switches { MediaInfoList.option(name, isOn ? "1" : "0") }
        list.dates = new.dates.map(DateText.init)
    }

    private func perform(_ action: ReaderRequest.Action, _ reply: @escaping @Sendable (Data) -> Void) {
        switch action {
        case .information:
            send(.information(ReaderInformation(version: MediaInfoList.version, formats: MediaInfoList.allFormats)), reply)

        case .open(let path, let right):
            send(open(path, right), reply)

        case .close(let files):
            for file in Set(files).sorted(by: >) where file >= 0 && file < list.count { list.close(file) }
            send(.done, reply)

        case .report(let kind, let file, let textFactor):
            guard file >= 0, file < list.count else { return send(.outdated, reply) }
            report(kind, file, textFactor, reply)

        case .compare:
            send(.compare(CompareRow.make(list)), reply)

        case .export(let format):
            send(.text(list.export(format), hasMessages: false), reply)

        case .glossary(let file):
            guard file >= 0, file < list.count else { return send(.outdated, reply) }
            send(.text(list.conformanceSite(file), hasMessages: true), reply)
        }
    }

    private func open(_ path: String, _ right: String?) -> ReaderReply {
        let access = right.map(FileRight.use)
        defer { access.map(FileRight.end) }
        #if READER_TESTS
        if let answer = Faults.open(path) { return answer }
        #endif
        guard FileManager.default.isReadableFile(atPath: path) else { return .opened([]) }
        var isFolder: ObjCBool = false
        _ = unsafe FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
        let before = list.count
        list.open(path)
        // Still with the right to read them.
        func found(_ file: Int) -> FoundFile { FoundFile(path: list.path(file)) }
        return isFolder.boolValue ? .openedFolder((0..<list.count).map(found)) : .opened((before..<max(before, list.count)).map(found))
    }

    private func report(_ kind: ReportKind, _ file: Int, _ textFactor: Double, _ reply: @escaping @Sendable (Data) -> Void) {
        #if READER_TESTS
        Faults.report(list.path(file))
        #endif
        let hasMessages = list.hasConformanceMessages(file)
        switch kind {
        case .easy: send(.easy(EasyReport(list, file: file), hasMessages: hasMessages), reply)
        case .list: send(.list(ListItem.make(list, file: file), hasMessages: hasMessages), reply)
        case .compare: send(.compare(CompareRow.make(list)), reply)
        case .text: send(.text(list.report(file), hasMessages: hasMessages), reply)
        case .format(let name): send(.text(list.report(file, format: name), hasMessages: hasMessages), reply)
        case .graph: send(.text(list.graph([file]), hasMessages: hasMessages), reply)
        case .html:
            let html = list.report(file, format: "HTML")
            // macOS reads HTML on the main thread only. Here that delays nobody.
            DispatchQueue.main.async { [self] in
                let text = StyledHTML.text(html, textFactor: textFactor)
                let data = try? NSKeyedArchiver.archivedData(withRootObject: text, requiringSecureCoding: true)
                send(.styled(data ?? Data(), hasMessages: hasMessages), reply)
            }
        }
    }
}

/// Runs jobs one after the other, on a thread with a large stack: files can nest their parts deeply, and the
/// core then nests its calls.
///
/// The thread starts with the first job and ends after the last one. So nothing ever waits: a thread that
/// waits for the next job would be waiting for one of a lower priority, which macOS reports as a risk.
nonisolated final class CoreThread: Sendable {
    private struct State {
        var jobs: [@Sendable () -> Void] = [], isRunning = false
    }

    private let state = Mutex(State())

    func run(_ job: @escaping @Sendable () -> Void) {
        let isRunning = state.withLock { state in
            state.jobs.append(job)
            defer { state.isRunning = true }
            return state.isRunning
        }
        guard !isRunning else { return }
        let thread = Thread { [self] in
            while let job = next() { autoreleasepool(invoking: job) }
        }
        thread.name = "Core"
        thread.stackSize = 16 << 20
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    private func next() -> (@Sendable () -> Void)? {
        state.withLock { state in
            state.isRunning = !state.jobs.isEmpty
            return state.isRunning ? state.jobs.removeFirst() : nil
        }
    }
}
