// MARK: - main.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only
//
// Checks the reader and the app's side of it. Tests/run-tests puts this into a small sandboxed app, with the
// app's Reading folder, the core itself to compare with, and the real reader plus Faults.swift.

import AppKit

var checks = 0

@MainActor func check(_ ok: Bool, _ message: @autoclosure () -> String) {
    checks += 1
    if !ok { print("FAIL \(message())") }
}

/// Some formats contain the time of the report, or a random number for it.
func stable(_ text: String) -> String {
    text.replacingOccurrences(of: "[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}|[0-9]{2}:[0-9]{2}:[0-9]{2}(Z|[+-][0-9]{2}:[0-9]{2})|urn:uuid:[0-9a-f-]+|timeLastModified[^,0-9]{1,6}[0-9:]+", with: "NOW", options: .regularExpression)
}

func json(_ value: some Encodable) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return (try? encoder.encode(value)) ?? Data()
}

/// Everything one can see of styled text. The objects themselves are never equal: tables have an identity.
func look(_ text: NSAttributedString) -> [String] {
    var result = [text.string]
    text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
        var line = "\(range)"
        for (key, value) in attributes.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            if let style = value as? NSParagraphStyle {
                line += " \(style.alignment.rawValue) \(style.paragraphSpacing) \(style.paragraphSpacingBefore) \(style.headIndent) \(style.firstLineHeadIndent)"
                for case let block as NSTextTableBlock in style.textBlocks {
                    line += " [\(block.startingRow) \(block.startingColumn) \(block.rowSpan) \(block.columnSpan) \(block.table.numberOfColumns) \(block.contentWidth)"
                    line += " \(block.width(for: .border, edge: .minX)) \(block.width(for: .padding, edge: .minX)) \(block.backgroundColor as Any)]"
                }
            } else {
                line += " \(key.rawValue)=\(value)"
            }
        }
        result.append(line)
    }
    return result
}

func failure(_ work: () async throws -> Void) async -> String {
    do { try await work() } catch { return "\(error)" }
    return "none"
}

setvbuf(stdout, nil, _IOLBF, 0)
let manager = FileManager.default
let folder = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().appendingPathComponent("reader-tests-\(getpid())")
try? manager.copyItem(at: Bundle.main.resourceURL!.appendingPathComponent("Samples"), to: folder)
let samples = ((try? manager.contentsOfDirectory(atPath: folder.path)) ?? []).sorted().map { folder.path + "/" + $0 }
check(samples.count > 20, "only \(samples.count) samples")
let sample = samples.first { $0.hasSuffix("h264_23976.mp4") }!

/// A folder with copies of one good sample under these names.
@MainActor func copies(_ name: String, _ names: [String]) -> [String] {
    let place = folder.appendingPathComponent(name)
    try? manager.createDirectory(at: place, withIntermediateDirectories: true)
    return names.map { name in
        let path = place.appendingPathComponent(name).path
        try? manager.copyItem(atPath: sample, toPath: path)
        return path
    }
}

/// As the app does it.
@discardableResult @MainActor
func open(_ path: String, in client: ReaderClient) async throws -> Int {
    guard let file = await FileAccess.prepare(URL(fileURLWithPath: path), wantsBookmark: false) else { return 0 }
    check(file.right != nil, "macOS gives no right to read \(path)")
    return try await client.open(file.path, right: file.right).count
}

@MainActor func text(_ number: Int, _ client: ReaderClient, _ kind: ReportKind = .text) async throws -> String {
    guard case .text(let text) = try await client.report(kind, of: client.files[number].id, textFactor: 1, isWanted: { true }).report else { return "" }
    return text
}

/// The longest time in which the main thread did nothing else.
@MainActor
final class Watch {
    private(set) var longest = Duration.zero
    private var task: Task<Void, Never>?

    init() {
        task = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(5))
                let now = ContinuousClock.now
                guard let self else { return }
                longest = max(longest, now - last)
                last = now
            }
        }
    }

    func stop() { task?.cancel() }
}

func milliseconds(_ duration: Duration) -> Int { Int(duration / .milliseconds(1)) }

// MARK: The same content as from the core itself

let client = ReaderClient(), clock = ContinuousClock()
let information = try await client.information()
check(information.version == MediaInfoList.version, "the reader has version \(information.version)")
check(information.formats == MediaInfoList.allFormats && information.formats.count > 8, "the reader lists other formats")

MediaInfoList.setLanguage(try! String(contentsOf: Bundle.main.url(forResource: "Language", withExtension: "csv")!, encoding: .utf8))
let list = MediaInfoList()
MediaInfoList.option("ParseSpeed", "0.5")
list.option("File_DisplayCaptions", "Command")
for path in samples { list.open(URL(fileURLWithPath: path).path) }  // spells accents as the app does

var opening = Duration.zero
do {
    let start = clock.now
    for path in samples { check(try await open(path, in: client) == 1, "\(path): not opened") }
    opening = clock.now - start
}
check(client.files.map(\.path) == samples, "the reader has other files")

// Exports have the newest file first. This one opens the files the other way around, and needs no option for that.
let backward = MediaInfoList()
backward.option("File_DisplayCaptions", "Command")
for path in samples.reversed() { backward.open(URL(fileURLWithPath: path).path) }

let kinds: [ReportKind] = [.easy, .list, .text, .html, .graph] + information.formats.map { .format($0.name) }
for complete in [false, true] {
    client.options.showsEveryField = complete
    // Once with dates in UTC, once in a style of their own.
    let style = complete ? DateStyle(locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "America/New_York")!) : nil
    client.options.dates = style
    list.dates = style.map(DateText.init)
    backward.dates = list.dates
    for (number, path) in samples.enumerated() {
        for kind in kinds {
            let answer = try await client.report(kind, of: client.files[number].id, textFactor: 1.2, isWanted: { true })
            MediaInfoList.showsEveryField = complete
            check(answer.hasMessages == list.hasConformanceMessages(number), "\(path): \(kind) has other messages")
            let isSame = switch (kind, answer.report) {
            case (.easy, .easy(let report)): report == EasyReport(list, file: number)
            case (.list, .list(let items)): json(items) == json(ListItem.make(list, file: number)) && !items.isEmpty
            case (.text, .text(let text)): text == list.report(number) && !text.isEmpty
            case (.format(let name), .text(let text)): stable(text) == stable(list.report(number, format: name))
            case (.graph, .graph(let image)): image.size.width > 0 || list.graph([number]).isEmpty
            case (.html, .styled(let text)):
                complete || look(text) == look(StyledHTML.text(list.report(number, format: "HTML"), textFactor: 1.2)) && text.length > 0
            default: false
            }
            check(isSame, "\(path): \(kind) from the reader differs (every field: \(complete))")
        }
    }
    let compare = try await client.compare(isWanted: { true })
    check(json(compare.rows) == json(CompareRow.make(list)) && compare.files.map(\.path) == samples, "compare from the reader differs")
    for format in information.formats {
        let text = try await client.export(format.name)
        check(stable(text) == stable(backward.report(nil, format: format.name == "Text" ? "" : format.name)), "export of \(format.name) from the reader differs, or has another order")
    }
}
do {
    let text = try await client.export("Text"), graph = try await client.export(OutputFormat.graph), wide = try await client.export("HTML")
    let names = samples.reversed().map { "Path on disk                             : " + $0 + "\n" }
    let places = names.map { text.range(of: $0)?.lowerBound }
    check(!places.contains(nil) && places.compactMap(\.self) == places.compactMap(\.self).sorted(), "a text export has another order than the app")
    check(!wide.isEmpty && graph == Graph.svg(samples.indices.reversed().map { list.report($0, format: "Graph_Dot") }), "a graph export has another order than the app")
}
client.options.showsEveryField = false
client.options.dates = nil
list.dates = nil
MediaInfoList.showsEveryField = false
check(try await client.glossary(of: client.files[samples.firstIndex(of: sample)!].id)?.scheme == "https", "no page of the glossary")

let isSkipped = await failure { _ = try await client.report(.text, of: client.files[0].id, textFactor: 1, isWanted: { false }) }
check(isSkipped.contains("Cancellation"), "a report nobody waits for was made")

// Requests from several places at once are answered for the right file.
let reference = samples.indices.map { list.report($0) }
let requests = samples.indices.reversed().map { number in (number, Task { (try? await text(number, client)) ?? "" }) }
var mixed: [Int: String] = [:]
for (number, request) in requests { mixed[number] = await request.value }
check(samples.indices.allSatisfy { mixed[$0] == reference[$0] }, "requests at the same time are mixed up")

// Every view of every file once more, without the work of comparing.
let watch = Watch()
for number in samples.indices {
    for kind in kinds { _ = try await client.report(kind, of: client.files[number].id, textFactor: 1, isWanted: { true }) }
}
watch.stop()

// Closing files.
await client.close([client.files[0].id, client.files[2].id])
check(client.files.map(\.path) == [samples[1]] + samples[3...], "the wrong files were closed")
let first = try await text(0, client), second = try await text(1, client)
check(first == reference[1] && second == reference[3], "closing files mixed the others up")

// MARK: Rights

do {
    let names = copies("rights", ["rights-1.mp4", "sibling.mp4"]), path = names[0], process = ReaderProcess()
    func ask(_ right: String?) async throws -> [String] {
        guard case .opened(let answers) = try await process.send(ReaderRequest(files: 0, options: ReaderOptions(), action: .open(path: path, right: right))) else { return [] }
        return answers.map(\.path)
    }
    func allowed(_ answers: [String]) -> [String] { answers.filter { $0.hasSuffix(" true") } }
    let right = FileRight.make(for: path)
    let without = try await ask(nil), with = try await ask(right), after = try await ask(nil), forged = try await ask("0;" + (right ?? ""))
    check(without.count == 13 && with.count == 13, "the rights were not tested")
    check(allowed(without).isEmpty, "without a right the reader can: \(allowed(without))")
    check(allowed(with) == ["read true"], "with a right the reader can: \(allowed(with))")
    check(allowed(after).isEmpty, "after the right has ended the reader can: \(allowed(after))")
    check(allowed(forged).isEmpty, "with a forged right the reader can: \(allowed(forged))")
    check(manager.contentsEqual(atPath: path, andPath: sample), "the reader changed a file")
    check(try await ReaderClient().open(sample, right: nil).isEmpty, "a file was opened without a right")
}

// MARK: Folders

do {
    let paths = copies("folder", ["b.mp4", "a.mp4", ".hidden.mp4", "c.mp4"]), place = (paths[0] as NSString).deletingLastPathComponent
    let client = ReaderClient()
    try await open(sample, in: client)
    check(try await open(place, in: client) == 3, "a folder with 3 files has \(client.files.count - 1)")
    let files = client.files.map(\.path)
    check(files == [sample] + ["a", "b", "c"].map { "\(place)/\($0).mp4" }, "a folder has other files: \(files)")
    check(await FileAccess.files(in: URL(fileURLWithPath: place)) == Array(files.dropFirst()), "the app finds other files in a folder than the core")
    client.cancel()  // ends the reader
    let last = try await text(3, client)
    check(last.contains("c.mp4") && client.files.map(\.path) == files, "files of a folder are not opened again")
}

// MARK: Opening files again

do {
    // Different content, so that a report shows whose it is.
    let place = folder.appendingPathComponent("Again É").path, other = folder.appendingPathComponent("Other").path
    let names = ["1.mp4", "2.wav", "3.jpg", "4.mkv"], sources = ["h264_23976.mp4", "pcm_44100_16_stereo.wav", "image.jpg", "hevc.mkv"]
    for (name, source) in zip(names, sources) {
        for place in [place, other] {
            try? manager.createDirectory(atPath: place, withIntermediateDirectories: true)
            try manager.copyItem(atPath: folder.path + "/" + source, toPath: place + "/" + name)
        }
    }
    let paths = names.map { place + "/" + $0 }, client = ReaderClient()
    /// The numbers of the open files, after checking that the reader has the same ones in the same order.
    @MainActor func order(_ what: String) async throws -> String {
        for number in client.files.indices {
            let line = "Path on disk                             : " + client.files[number].path + "\n"
            check(try await text(number, client).contains(line), "\(what): the reader has another file at \(number)")
        }
        check(client.takeLost().isEmpty, "\(what): files are lost")
        return client.files.map { ($0.path as NSString).lastPathComponent.prefix(1) }.joined()
    }
    @MainActor func expect(_ wanted: String, _ what: String) async throws {
        let now = try await order(what)
        check(now == wanted, "\(what): the files are \(now) instead of \(wanted)")
    }
    @MainActor func reset(_ count: Int = 3) async throws {
        await client.close(Set(client.files.map(\.id)))
        for path in paths.prefix(count) { try await open(path, in: client) }
    }

    try await reset()
    try await expect("123", "three files")
    let old = client.files[0].id
    check(try await open(paths[0], in: client) == 1, "a file that is open does not open again")
    try await expect("231", "the first one again")
    check(client.files[2].id != old, "the file opened again is still the old one")
    try await open(paths[0], in: client)
    try await expect("231", "the last one again")
    try await open(paths[2], in: client)
    try await expect("213", "the one in the middle again")
    for path in paths[..<3] + paths[..<3] { try await open(path, in: client) }
    try await expect("123", "all of them twice")

    // Every other way to the same file.
    let link = folder.path + "/1 link.mp4", linkedFolder = folder.path + "/linked", chain = folder.path + "/1 chain.mp4"
    try manager.createSymbolicLink(atPath: link, withDestinationPath: paths[0])
    try manager.createSymbolicLink(atPath: chain, withDestinationPath: link)
    try manager.createSymbolicLink(atPath: linkedFolder, withDestinationPath: place)
    var ways = ["a link": link, "a link to a link": chain, "a linked folder": linkedFolder + "/1.mp4", "dots": place + "/../Again É/./1.mp4",
                "two slashes": place + "//1.mp4", "the other kind of accent": folder.path + "/Again E\u{301}/1.mp4"]
    ways["other capitals"] = manager.fileExists(atPath: place.uppercased()) || manager.fileExists(atPath: place + "/1.MP4") ? place + "/1.MP4" : nil
    if paths[0].hasPrefix("/private/") { ways["a short path"] = String(paths[0].dropFirst(8)) }
    for (way, path) in ways.sorted(by: { $0.key < $1.key }) {
        try await reset()
        // Not through a URL, which already tidies some of these.
        _ = try await client.open(path, right: FileRight.make(for: path))
        try await expect("231", "again by \(way)")
        try await open(paths[0], in: client)
        try await expect("231", "after \(way), again by its own path")
    }

    // Files that only look the same.
    try await reset()
    try await open(other + "/1.mp4", in: client)
    try await expect("1231", "a file of the same name in another folder")
    await client.close([client.files[3].id])

    let hard = folder.path + "/1 hard.mp4"
    try manager.linkItem(atPath: paths[0], toPath: hard)
    try await open(hard, in: client)
    try await expect("1231", "a second name of the same file on the disk")
    try await open(paths[0], in: client)
    try await expect("2311", "the first name again")
    try manager.removeItem(atPath: hard)

    // Files that are renamed or moved while they are open.
    try await reset()
    for (what, path) in [("a new name", place + "/1 new.mp4"), ("other capitals", place + "/1 NEW.mp4"), ("another folder", folder.path + "/1 NEW.mp4"), ("its old name", paths[0])] {
        let now = client.files.first { ($0.path as NSString).lastPathComponent.hasPrefix("1") }!.path
        try manager.moveItem(atPath: now, toPath: path)
        try await open(path, in: client)
        try await expect("231", "again after \(what)")
        try await open(paths[1], in: client)
        try await open(paths[2], in: client)
        try await expect("123", "the others after \(what)")
    }
    // A file is moved and another takes its place, which a new reader then opens: these are two files.
    let away = folder.path + "/1 away.mp4"
    try manager.moveItem(atPath: paths[0], toPath: away)
    try manager.copyItem(atPath: paths[1], toPath: paths[0])
    client.cancel()
    try await open(paths[1], in: client)
    try await expect("132", "one after a new reader")
    try await open(away, in: client)
    try await expect("1321", "a moved file whose place was taken")
    try manager.removeItem(atPath: paths[0])
    try manager.moveItem(atPath: away, toPath: paths[0])
    try await reset()
    // Two files that have exchanged their names: each is where its path says.
    try manager.moveItem(atPath: paths[0], toPath: place + "/x")
    try manager.moveItem(atPath: paths[1], toPath: paths[0])
    try manager.moveItem(atPath: place + "/x", toPath: paths[1])
    try await open(paths[0], in: client)
    try await open(paths[1], in: client)
    try await expect("312", "two files that have exchanged their names")
    try manager.moveItem(atPath: paths[0], toPath: place + "/x")
    try manager.moveItem(atPath: paths[1], toPath: paths[0])
    try manager.moveItem(atPath: place + "/x", toPath: paths[1])
    try await reset()

    // Folders.
    check(try await open(place, in: client) == 4, "a folder with open files gives another number of files")
    try await expect("1234", "a folder that has the open files")
    let before = client.files.map(\.id)
    try await open(place, in: client)
    try await expect("1234", "the folder again")
    check(Set(before).isDisjoint(with: client.files.map(\.id)), "the folder again did not read the files again")
    try await open(paths[1], in: client)
    try await expect("1342", "one file of the folder again")
    try await open(linkedFolder, in: client)
    try await expect("1234", "the folder by a link")
    try await reset(1)
    try await open(other + "/2.wav", in: client)
    try await open(place, in: client)
    try await expect("21234", "a folder, with a file of another folder open")

    // The file as it is now.
    try await reset()
    try manager.removeItem(atPath: paths[0])
    try manager.copyItem(atPath: folder.path + "/image.png", toPath: paths[0])
    try await open(paths[0], in: client)
    try await expect("231", "a file that was replaced")
    check(try await text(2, client).contains("PNG"), "a file opened again is not read again")

    // What does not work leaves the list as it was.
    let kept = client.files.map(\.id)
    try manager.moveItem(atPath: paths[1], toPath: paths[1] + ".away")
    check(try await open(paths[1], in: client) == 0, "a file that is gone opens again")
    check(client.files.map(\.id) == kept, "a file that is gone was closed, or moved")
    try manager.moveItem(atPath: paths[1] + ".away", toPath: paths[1])

    // After the reader has ended, and at the same time as everything else.
    client.cancel()
    try await open(paths[1], in: client)
    try await expect("312", "again with a new reader")
    for round in 0..<10 {
        let all = (0..<8).map { number in paths[(number * 3 + round) % 4] }
        let opens = all.map { path in Task { try await client.open(path, right: FileRight.make(for: path)) } }
        let first = client.files[0].id
        async let closing: Void = client.close([first])
        let looking = Task { try? await client.compare(isWanted: { true }) }
        for one in opens { _ = try await one.value }
        await closing
        _ = await looking.value
        check(Set(client.files.map(\.path)).count == client.files.count, "a file is there twice after opening many at once")
        _ = try await order("many at once")
    }

    // Anything in any order, compared with a list that only follows the rules: a file is there once, where it was
    // opened last, whatever it is called now. A new reader only finds files that still have the name they were opened by.
    await client.close(Set(client.files.map(\.id)))
    _ = client.takeLost()
    var seed = UInt64.random(in: 1...UInt64.max), log = "seed \(seed):", wanted: [(file: Int, path: String)] = []
    func random(_ count: Int) -> Int {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        return Int(seed % UInt64(count))
    }
    var now = paths
    for _ in 0..<200 {
        let file = random(4)
        switch random(10) {
        case 0..<5:
            log += " open \(file + 1)"
            try await open(now[file], in: client)
            wanted.removeAll { $0.file == file }
            wanted.append((file, now[file]))
        case 5..<8:
            let suffix = "." + (paths[file] as NSString).pathExtension
            let to = [place, folder.path][random(2)] + "/\(file + 1)" + ["", " moved", " MOVED", " é"][random(4)] + suffix
            guard to != now[file] else { continue }
            log += " move \(file + 1) to \(to.dropFirst(folder.path.count))"
            try manager.moveItem(atPath: now[file], toPath: to)
            now[file] = to
        case 8:
            guard !wanted.isEmpty else { continue }
            let entry = random(wanted.count)
            log += " close \(wanted[entry].file + 1)"
            await client.close([client.files[entry].id])
            wanted.remove(at: entry)
        default:
            guard !wanted.isEmpty else { continue }
            log += " new reader"
            client.cancel()
            _ = try? await client.compare(isWanted: { true })
            let gone = wanted.filter { $0.path.lowercased() != now[$0.file].lowercased() }.map(\.path)
            check(client.takeLost() == gone, "a new reader lost other files than those that were moved. \(log)")
            wanted.removeAll { gone.contains($0.path) }
        }
        guard client.files.map(\.path) == wanted.map(\.path) else {
            check(false, "the files are \(client.files.map(\.path)). \(log)")
            break
        }
        if !wanted.isEmpty {
            let exported = try await client.export("Text").components(separatedBy: "\n").filter { $0.hasPrefix("Path on disk  ") }
            check(exported == wanted.reversed().map { "Path on disk                             : " + $0.path }, "an export has another order than the app. \(log)")
        }
    }
}

// MARK: Crashes

var restart = Duration.zero
do {
    let paths = copies("crash", ["crash-1.mp4", "once-\(getpid()).mp4", "viewcrash-1.mp4", "viewhang-1.mp4", "hang-1.mp4", "gone.mp4"])
    let client = ReaderClient(), good = samples.indices.filter { samples[$0] != sample }.prefix(5)
    for number in good { try await open(samples[number], in: client) }
    let files = client.files.map(\.id)
    func intact(_ after: String) async throws {
        check(Array(client.files.map(\.id).prefix(5)) == files, "after \(after) other files are open")
        for (index, number) in good.enumerated() { check(try await text(index, client) == reference[number], "after \(after) a report is different") }
        check(client.takeLost().isEmpty, "after \(after) files are lost")
    }

    let crash = await failure { try await open(paths[0], in: client) }
    check(crash == "crashed", "a file that crashes the reader gives: \(crash)")
    let start = clock.now
    _ = try await client.report(.easy, of: files[0], textFactor: 1, isWanted: { true })
    restart = clock.now - start
    check(restart < .seconds(3), "a new reader needs \(milliseconds(restart)) ms")
    try await intact("a crash")

    // One by one, as the app then does it.
    let place = (copies("damaged", ["a.mp4", "crash-b.mp4", "c.mp4"])[0] as NSString).deletingLastPathComponent
    let whole = await failure { try await open(place, in: client) }
    var results: [String] = []
    for path in await FileAccess.files(in: URL(fileURLWithPath: place)) {
        results.append(await failure { _ = try await client.open(path, right: FileRight.make(for: place)) })
    }
    check(whole == "crashed" && results == ["none", "none", "crashed"], "a folder with a damaged file gives: \(whole), then \(results)")
    try await intact("a damaged folder")
    await client.close(Set(client.files[5...].map(\.id)))

    // Opening one again that crashes the reader this time.
    let fragile = copies("fragile", ["later-again-\(getpid()).mp4"])[0]
    try await open(fragile, in: client)
    let again = await failure { try await open(fragile, in: client) }
    check(again == "crashed" && client.files.count <= 6 && Set(client.files.map(\.path)).count == client.files.count, "a file that crashes when it is opened again gives: \(again)")
    _ = try await text(0, client)
    _ = client.takeLost()
    await client.close(Set(client.files.dropFirst(5).map(\.id)))
    try await intact("a crash of a file that is opened again")

    check(try await open(paths[1], in: client) == 1, "a file that crashes the reader only once is not opened")
    try await intact("a single crash")
    await client.close([client.files[5].id])

    try await open(paths[2], in: client)
    let view = await failure { _ = try await text(5, client) }
    check(view == "crashed", "a report that crashes the reader gives: \(view)")
    try await intact("a crash in a report")
    await client.close([client.files[5].id])

    try await open(paths[3], in: client)
    let limit = ReaderClient.limit
    ReaderClient.limit = .seconds(2)
    let late = await failure { _ = try await text(5, client) }
    check(late == "tooLong", "a report that never ends gives: \(late)")
    ReaderClient.limit = limit
    try await intact("a report that never ends")
    await client.close([client.files[5].id])

    let cancel = Task {
        try await Task.sleep(for: .seconds(0.5))
        client.cancel()
    }
    let begin = clock.now, hang = await failure { try await open(paths[4], in: client) }
    try await cancel.value
    check(hang.contains("Cancellation") && clock.now - begin < .seconds(3), "a canceled file gives: \(hang)")
    try await intact("canceling")

    // Canceling ends everything that was asked for until then, also what waits. But closed files stay closed.
    do {
        let client = ReaderClient()
        for number in good { try await open(samples[number], in: client) }
        let stuck = Task { await failure { try await open(paths[4], in: client) } }
        try await Task.sleep(for: .seconds(0.3))
        let export = Task { await failure { _ = try await client.export("Text") } }
        let closing = Task { await client.close([client.files[0].id]) }
        try await Task.sleep(for: .seconds(0.1))
        client.cancel()
        let answers = [await stuck.value, await export.value]
        check(answers.allSatisfy { $0.contains("Cancellation") }, "canceling with requests that wait gives: \(answers)")
        await closing.value
        check(client.files.count == good.count - 1, "a file was not closed, because an other request was canceled")
        check(try await text(0, client) == reference[good[1]], "after canceling with requests that wait a report is different")
    }

    // Opening again must not go on for ever, and must not lose the others.
    try await open(paths[5], in: client)
    try? manager.removeItem(atPath: paths[5])
    client.cancel()
    _ = try await text(0, client)
    check(client.files.map(\.id) == files && client.takeLost() == [paths[5]], "a file that is gone is not reported")
    try await intact("a file is gone")

    // A file that opens at first, and crashes the reader each time it is opened again.
    let later = copies("later", ["later-\(getpid()).mp4"])[0]
    try await open(later, in: client)
    client.cancel()
    _ = try await text(4, client)
    check(client.files.map(\.id) == files && client.takeLost() == [later], "a file that crashes the reader later is not given up")
    try await intact("a later crash")

    for _ in 0..<20 { client.cancel(); _ = try await text(0, client) }
    try await intact("20 restarts")
}

// MARK: Speed

check(watch.longest < .seconds(0.5), "the main thread was busy for \(milliseconds(watch.longest)) ms")
try? manager.removeItem(at: folder)
print("DONE \(checks) checks: same reports, read only, survives crashes. \(samples.count) files opened in \(milliseconds(opening)) ms, new reader in \(milliseconds(restart)) ms, main thread busy \(milliseconds(watch.longest)) ms at most")
exit(0)
