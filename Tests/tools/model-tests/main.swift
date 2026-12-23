// MARK: - main.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only
//
// Checks what the app's views show against the core's own text report. Tests/run-tests compiles this
// with Reader/Model, ReaderShared and the core: model-tests LANGUAGE.csv FILE...

import Foundation

var checks = 0

func check(_ ok: Bool, _ message: @autoclosure () -> String) {
    checks += 1
    if !ok { print("FAIL \(message())") }
}

func normal(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// The text report, as (section, label, value).
func rows(ofReport report: String) -> [[String]] {
    var section = "", result: [[String]] = []
    for line in report.components(separatedBy: "\n").map({ $0.replacingOccurrences(of: "\r", with: "") }) where !line.isEmpty {
        let label = line.prefix(41), rest = line.dropFirst(41)
        if let separator = rest.range(of: ": "), separator.lowerBound == rest.startIndex || label.count == 41 {
            result.append([section, normal(String(line[..<separator.lowerBound])), normal(String(line[separator.upperBound...]))])
        } else {
            section = normal(line)
        }
    }
    return result
}

func rows(ofList items: [ListItem]) -> [[String]] {
    func walk(_ item: ListItem, _ section: String) -> [[String]] {
        [[section, normal(item.name), normal(item.value)]] + item.children.flatMap { walk($0, section) }
    }
    return items.flatMap { section in section.children.flatMap { walk($0, section.name) } }
}

let arguments = Array(CommandLine.arguments.dropFirst())
MediaInfoList.setLanguage(try! String(contentsOfFile: arguments[0], encoding: .utf8))
let files = Array(arguments.dropFirst())
let list = MediaInfoList()
for file in files { check(list.open(file), "\(file): can not be opened") }
check(list.count == files.count, "\(files.count) files opened, the list has \(list.count)")
check(MediaInfoList.outputFormats.contains { $0.name == "XML" && $0.fileExtension == "xml" }, "no XML output format")
for format in MediaInfoList.olderFormats {
    check(list.report(0, format: format.name).hasPrefix("<?xml"), "the core no longer writes \(format.name): remove it from olderFormats")
}
check(MediaInfoList.version.first?.isNumber == true, "no version: \(MediaInfoList.version)")

for complete in [false, true] {
    MediaInfoList.showsEveryField = complete
    for (index, path) in files.enumerated() {
        check(list.path(index) == path, "\(path): the list says \(list.path(index))")

        // List view: the same lines as the text report, in the same order. Both with linked objects
        // (object audio) nested in each other, as the core does it for its own tree views.
        let items = ListItem.make(list, file: index)
        var shown = rows(ofList: items), report = rows(ofReport: list.with("File_ExpandSubs", "1", resetTo: "0") { list.report(index) })
        // The report numbers the first of several streams ("Audio #1"), the list does not (as in the
        // App Store version). A parent's "Yes" is left out in the list. A line break in a value ends up on a line of its own.
        shown = shown.map { [$0[0].replacingOccurrences(of: " #1", with: "", options: .anchored), $0[1], $0[2]] }
        report = report.map { [$0[0].hasSuffix(" #1") ? String($0[0].dropLast(3)) : $0[0], $0[1], $0[2]] }
        let parents = Set(rows(ofList: items).filter { $0[2].isEmpty }.map { $0[1] })
        report = report.map { parents.contains($0[1]) && $0[2] == "Yes" ? [$0[0], $0[1], ""] : $0 }
        if complete {
            // The complete report repeats what it has in other units; it is enough that nothing is missing.
            let all = Set(shown.map { $0.joined(separator: "\t") })
            for row in report where !all.contains(row.joined(separator: "\t")) { check(false, "\(path): missing in the list with all fields: \(row)") }
            check(shown.count >= report.count, "\(path): the list with all fields has \(shown.count) rows, the report \(report.count)")
        } else {
            for (a, b) in zip(shown, report) where a != b { check(false, "\(path): the list shows \(a), the report \(b)"); break }
            check(shown.count == report.count, "\(path): the list has \(shown.count) rows, the report \(report.count)")
        }
        checks += report.count
        check(items.first?.children.count { $0.name == "Path on disk" && $0.value == path } == 1, "\(path): the list has no path")
        let text = list.report(index), html = list.report(index, format: "HTML")
        check(text.contains("\nPath on disk                             : \(path)\n") && html.contains(">Path on disk :<") && !(text + html).contains("Complete name"), "\(path): the path has another label in the text report or web page")
        for format in ["XML", "JSON", "EBUCore_1.8_ps", "PBCore_2.1"] { check(!list.report(index, format: format).contains("Path on disk"), "\(path): \(format) has a label for people") }

        // Easy view
        let easy = EasyReport(list, file: index)
        let streams = StreamKind.allCases.dropFirst().reduce(0) { $0 + list.streamCount(index, $1) }
        check(easy.streams.count == streams, "\(path): the easy view has \(easy.streams.count) streams, the file \(streams)")
        check(easy.tags.count <= 5 && easy.tags.allSatisfy { $0.label.hasSuffix(":") && !$0.label.hasPrefix("File size") }, "\(path): tags in the easy view: \(easy.tags)")
        let size = list.value(index, .general, 0, "FileSize/String"), sizeFact = easy.overview.first { $0.label == "File size:" }
        check(size.isEmpty ? sizeFact == nil : sizeFact?.value.hasPrefix(size) == true, "\(path): the file size in the easy view is \(String(describing: sizeFact)), the core says \(size)")
        check(!(easy.overview.first?.value.contains(", \(list.value(index, .general, 0, "Duration/String"))") ?? false) || list.value(index, .general, 0, "Duration/String").isEmpty, "\(path): the easy view repeats the duration")
        for (bytes, text) in [(999, nil), (1000, "1.00 KB"), (999_499, "999 KB"), (999_500, "1.00 MB"), (2_430_000_000, "2.43 GB"), (12_345_678_901, "12.3 GB")] as [(UInt64, String?)] {
            check(EasyReport.decimalSize(bytes) == text, "decimal size of \(bytes) is \(String(describing: EasyReport.decimalSize(bytes)))")
        }
        check(list.value(index, .general, 0, "Format").isEmpty || easy.overview.first?.value.isEmpty == false && !easy.overview.contains(.init(label: "", value: "")), "\(path): the easy view is empty, or has an empty line")
        check(easy.fileName == (path as NSString).lastPathComponent, "\(path): the easy view calls the file \(easy.fileName)")
        for (kind, none) in [(StreamKind.video, "No video streams"), (.audio, "No audio streams")] {
            let count = list.streamCount(index, kind), line = count == 0 ? none : "\(count) \(kind.title) stream\(count == 1 ? "" : "s"):"
            check(easy.overview.count { $0.label == line } == 1 && (count == 0) == easy.overview.contains(.init(label: none, value: "")), "\(path): the easy view lacks \(line)")
        }

        // Graph
        let dot = list.report(index, format: "Graph_Dot"), svg = list.graph([index])
        let drawing = try? XMLDocument(xmlString: svg)
        check(drawing != nil, "\(path): the graph is not valid SVG")
        let lines = (try? drawing?.nodes(forXPath: "//*[local-name()='path']").count) ?? -1
        check(lines == dot.components(separatedBy: "--").count - 1, "\(path): the graph has \(lines) lines, described are \(dot.components(separatedBy: "--").count - 1)")
        if dot.contains("subgraph") { check(svg.contains("Program #1") || svg.contains("Presentation #1") || svg.contains("SwitchGroup") || svg.contains("Group #1"), "\(path): the graph has no content") }
    }

    // Compare view: every value of every file, in the right column.
    let compare = CompareRow.make(list)
    for (index, path) in files.enumerated() {
        for kind in StreamKind.allCases {
            for number in 0..<list.streamCount(index, kind) {
                let name = kind.title + (number > 0 ? " #\(number + 1)" : "")
                let section = compare.first { $0.name == name }
                let have = (section?.children ?? []).filter { !$0.values[index].isEmpty }.map { $0.name + "\t" + $0.values[index] }.sorted()
                let want = list.fields(index, kind, number).filter { (complete || $0.isShown) && $0.name != "CompleteName" }.map { $0.label + "\t" + $0.value }
                let missing = Set(want).subtracting(have)
                check(missing.isEmpty, "\(path): compare lacks \(missing.sorted().prefix(3))")
                check(have.count >= want.count, "\(path): compare has \(have.count) values in \(name), the file \(want.count)")
            }
        }
    }
    let every = compare.flatMap(\.children)
    let different = every.filter(CompareRow.Filter.differences.accepts), identical = every.filter(CompareRow.Filter.identical.accepts)
    check(different.count + identical.count == every.count && !different.isEmpty, "compare filters lose rows")
    check(identical.allSatisfy { row in row.values.allSatisfy { $0 == row.values[0] } }, "compare calls different values identical")
    checks += every.count
}
MediaInfoList.showsEveryField = false

// Options must not leak from one view into another.
let before = files.indices.map { list.report($0) }
for index in files.indices {
    _ = EasyReport(list, file: index); _ = ListItem.make(list, file: index); _ = list.report(index, format: "XML")
    check(list.report(index) == before[index], "\(files[index]): the text report changed after another view was used")
}
// A name with a wrong extension is a warning about the file itself, not about a stream.
for name in ["wrong.wav", "right.mp4"] {
    let path = NSTemporaryDirectory() + "model-tests-\(getpid())-\(name)", other = MediaInfoList(), isWrong = name == "wrong.wav"
    try? FileManager.default.copyItem(atPath: files.first { $0.hasSuffix("h264_23976.mp4") }!, toPath: path)
    check(other.open(path), "\(name): can not be opened")
    try? FileManager.default.removeItem(atPath: path)
    check(other.hasConformanceMessages(0) == isWrong, "\(name): has \(isWrong ? "no" : "") conformance messages")
    let format = EasyReport(other, file: 0).overview.first?.value ?? ""
    check(format.hasSuffix(" (conformance warnings)") == isWrong && !format.contains("Yes"), "\(name): the easy view says \(format)")
    check(other.conformanceSite(0).hasPrefix("https://"), "\(name): no page of the glossary")
}
for (old, new) in [("AAC (1 conformance errors) (12 conformance warnings)", "AAC (1 conformance error) (12 conformance warnings)"),
                   ("AVC (Yes conformance errors) (1 conformance warnings)", "AVC (conformance errors) (1 conformance warning)"), ("AVC (Yes)", "AVC (Yes)")] {
    check(EasyReport.counted(old) == new, "\(old) became \(EasyReport.counted(old))")
}
// Closing a file must leave the others as they are.
if files.count > 2 {
    list.close(1)
    check(list.count == files.count - 1 && list.report(0) == before[0] && list.report(1) == before[2], "closing a file damaged the list")
}

// MARK: Dates

func style(_ locale: String, _ zone: String) -> DateStyle { DateStyle(locale: Locale(identifier: locale), timeZone: TimeZone(identifier: zone)!) }
let american = DateText(style("en_US", "America/New_York")), german = DateText(style("de_DE", "Europe/Berlin"))
let american24 = DateText(style("en_US@hours=h23", "America/New_York")), british12 = DateText(style("en_GB@hours=h12", "Europe/London"))
for (dates, label, old, new) in [
    (american, "Encoded date", "2026-01-02 03:04:05 UTC", "1.1.2026, 10:04:05 PM EST"),
    (american, "Encoded date", "2026-07-02 03:04:05 UTC", "7.1.2026, 11:04:05 PM EDT"),  // daylight saving time
    (american, "Encoded date", "2026-03-08 06:59:59 UTC", "3.8.2026, 1:59:59 AM EST"),
    (american, "Encoded date", "2026-03-08 07:00:00 UTC", "3.8.2026, 3:00:00 AM EDT"),
    (american, "Encoded date", "2026-01-02 17:00:00 UTC", "1.2.2026, 12:00:00 PM EST"),
    (american, "Encoded date", "2026-01-02 05:00:00 UTC", "1.2.2026, 12:00:00 AM EST"),
    (american24, "Encoded date", "2026-01-02 23:04:05 UTC", "1.2.2026, 18:04:05 EST"),
    (german, "Encoded date", "2026-01-02 03:04:05 UTC", "2.1.2026, 04:04:05 MEZ"),
    (british12, "Encoded date", "2026-01-02 15:04 UTC", "02.01.2026, 3:04 pm GMT"),
    (american, "Encoded date", "UTC 2026-01-02 03:04:05", "1.1.2026, 10:04:05 PM EST"),
    (american, "Recorded date", "2026-01-02T03:04:05Z", "1.1.2026, 10:04:05 PM EST"),
    (american, "Recorded date", "2026-01-02 03:04:05+01:00", "1.1.2026, 9:04:05 PM EST"),
    (american, "Recorded date", "2026-01-02T03:04:05-0800", "1.2.2026, 6:04:05 AM EST"),
    (american, "Mastered date", "2026-01-02 03:04:05.250 UTC", "1.1.2026, 10:04:05.250 PM EST"),
    (american, "Mastered date", "2026-01-02 03:04:05.000 UTC", "1.1.2026, 10:04:05 PM EST"),
    (american, "File creation date (local)", "2026-01-02 03:04:05", "1.2.2026, 3:04:05 AM"),  // no zone: the same time
    (american, "File creation date (local)", "2026-03-08 02:30:00", "3.8.2026, 2:30:00 AM"),  // a time that New York skips
    (american, "Released date", "2026-01-02", "1.2.2026"),
    (american, "Released date", "UTC 2026-01-02", "1.2.2026"),  // a day is no moment
    (american, "Encoded date", "2026-01-02 03:04:05 UTC / 2026-01-03", "1.1.2026, 10:04:05 PM EST / 1.3.2026"),
    (american, "Encoded date", "1904-01-01 00:00:00 UTC", "12.31.1903, 7:00:00 PM GMT-5"),  // macOS has no name for the zone that early
] {
    let text = dates.value(old, label: label)
    check(text == new, "\(old) became \(text) instead of \(new)")
}
for (label, value) in [("Released date", "2026"), ("Released date", "2026-01"), ("Encoded date", "0000-00-00 00:00:00 UTC"), ("Encoded date", "2026-02-30"),
                       ("Encoded date", "2026-01-02 03:04:60 UTC"), ("Encoded date", "2026-01-02 25:00:00 UTC"), ("Encoded date", "2026-01-02 03:04:05 +99:00"),
                       ("Encoded date", "around 2026-01-02 03:04:05 UTC"), ("Title", "2026-01-02"), ("Title", "2026-01-02 03:04:05"), ("Comment", "Taken at 2026-01-02 03:04:05 UTC"),
                       ("Frame rate", "23.976 (24000/1001) FPS"), ("Encoded date", ""), ("Encoded date", "٢٠٢٦-٠١-٠٢"), ("Encoded date", "2026-01-02 03:04:05+٠١:٠٠")] {
    check(american.value(value, label: label) == value, "\(label) \(value) became \(american.value(value, label: label))")
}
let padded = "Comment".padding(toLength: 41, withPad: " ", startingAt: 0)
for line in ["\(padded): Taken at: 2026-01-02 03:04:05 UTC", "Second line of a comment: 2026-01-02 03:04:05 UTC"] {
    check(ReadableText(dates: american).text(line) == line, "a comment was changed: \(ReadableText(dates: american).text(line))")
}
check(ReadableText(dates: american).text("\(padded): a\r\n\(padded): b\n\n") == "\(padded): a\r\n\(padded): b\n\n", "the line breaks of a report changed")

// MARK: Durations

for (label, old, new) in [
    ("Duration", "4 min 12 s", "4 minutes 12 seconds"), ("Duration", "3 h 26 min", "3 hours 26 minutes"), ("Duration", "1 h 1 min", "1 hour 1 minute"),
    ("Duration", "1 h 0 min", "1 hour 0 minutes"), ("Duration", "1 s 1 ms", "1 second 1 millisecond"), ("Duration", "200 ms", "200 milliseconds"),
    ("Duration", "11 s 21 ms", "11 seconds 21 milliseconds"), ("Duration", "1 h 2 min 3 s 4 ms", "1 hour 2 minutes 3 seconds 4 milliseconds"),
    ("Duration_LastFrame", "-24 ms", "-24 milliseconds"), ("Delay relative to video", "-1 s 1 ms", "-1 second 1 millisecond"),
    ("Interleave, duration", "40 ms (1.00 video frame)", "40 milliseconds (1.00 video frame)"), ("Interleave, preload duration", "1 ms", "1 millisecond"),
    ("Start time (commands)", "1 s 1 ms", "1 second 1 millisecond"), ("Duration", "1 s 0 ms / 2 min 3 s", "1 second 0 milliseconds / 2 minutes 3 seconds"),
    // No durations.
    ("Title", "7 h", "7 h"), ("Comment", "4 min 12 s", "4 min 12 s"), ("Duration", "00:04:12.000", "00:04:12.000"), ("Duration", "252000", "252000"),
    ("Duration", "12 s 4 min", "12 s 4 min"), ("Duration", "4 min 12", "4 min 12"), ("Duration", "4  min", "4  min"), ("Duration", "4 min ", "4 min "),
    ("Duration", "", ""), ("Duration", "-", "-"), ("Duration", "- ms", "- ms"), ("Duration", "٤ min", "٤ min"), ("Time code of first frame", "01:00:00:00", "01:00:00:00"),
] {
    let text = ReadableText().value(old, label: label)
    check(text == new, "\(label) \(old) became \(text) instead of \(new)")
}

// In every report only the dates change, and they are the same in all of them.
MediaInfoList.showsEveryField = true
var converted = 0, durations = 0
for index in files.indices.prefix(list.count) {
    let path = list.path(index), text = list.report(index), html = list.report(index, format: "HTML"), xml = list.report(index, format: "XML"), items = rows(ofList: ListItem.make(list, file: index))
    let short = #/ : -?\d+ (h|min|s|ms)\b/#
    check(!text.contains(short) && !html.contains(#/>-?\d+ (h|min|s|ms)( \d+ (min|s|ms))*</#), "\(path): a duration was not written in full: \(text.firstMatch(of: short)?.output.0 ?? "in the web page")")
    durations += text.matches(of: #/ : -?\d+ (hour|minute|second|millisecond)s?\b/#).count
    list.dates = american
    let newText = list.report(index), newHTML = list.report(index, format: "HTML"), newItems = rows(ofList: ListItem.make(list, file: index))
    check(list.report(index, format: "XML") == xml, "\(path): the dates in XML changed")
    list.dates = nil
    let old = text.components(separatedBy: "\n"), new = newText.components(separatedBy: "\n")
    check(old.count == new.count && items.count == newItems.count, "\(path): lines were lost")
    for (a, b) in zip(old, new) where a != b {
        converted += 1
        check(a.contains("date") && a.prefix(41) == b.prefix(41) && b.contains(#/\.\d+\.\d{4}/#), "\(path): \(a) became \(b)")
        check(newHTML.contains(b.dropFirst(43)), "\(path): the web page lacks \(b)")
    }
    check(!newText.contains(#/\d{4}-\d\d-\d\d \d\d:\d\d:\d\d/#), "\(path): a date was not converted")
    let changedInHTML = zip(html.components(separatedBy: "\n"), newHTML.components(separatedBy: "\n")).count { $0 != $1 }
    check(changedInHTML == zip(old, new).count { $0 != $1 }, "\(path): the web page has \(changedInHTML) other dates")
    for (a, b) in zip(items, newItems) where a != b { check(a[1].contains("date") && a[2] != b[2], "\(path): the list changed \(a) to \(b)") }
}
check(durations > files.count, "only \(durations) durations were written in full")
check(converted > files.count, "only \(converted) dates were converted")
MediaInfoList.showsEveryField = false
print("DONE \(checks) comparisons: easy, list, compare, and graph agree with the core")
