// MARK: - MediaInfoList.swift
// Copyright © 2026 avenged110.
// Portions Copyright (C) 2002-2026 MediaArea.net SARL (MediaInfo, https://github.com/MediaArea/MediaInfo).
// SPDX-License-Identifier: GPL-3.0-only AND BSD-2-Clause
// Adapted from MediaInfo and modified by avenged110, 2026. The BSD-2-Clause portions
// are subject to the notice in NOTICES/MediaInfo-BSD-2-Clause.txt.

import Foundation

/// The kinds of stream, in the order of the core.
nonisolated enum StreamKind: Int, CaseIterable, Sendable {
    case general, video, audio, text, other, image, menu

    var title: String {
        switch self {
        case .general: "General"
        case .video: "Video"
        case .audio: "Audio"
        case .text: "Text"
        case .other: "Other"
        case .image: "Image"
        case .menu: "Menu"
        }
    }
}

/// One field of one stream, as the core reports it.
nonisolated struct Field: Sendable {
    let index: Int
    /// Name that never changes, for example "BitRate/String".
    let name: String
    /// Label for people, for example "Bit rate". Leading spaces show the nesting level.
    let label: String
    let value: String
    /// Whether the normal text report has this field.
    let isShown: Bool
}

/// A list of analyzed files. Every question to the core goes through this class.
///
/// Reports change options while they are made, and the core's options are global: use lists on one
/// thread only. The unsafe pointers of the C interface stay inside this class.
@safe nonisolated final class MediaInfoList {
    private let handle = unsafe MediaInfoList_New()
    /// Rewrites the dates that people read. Nil leaves them in UTC, as the core writes them.
    var dates: DateText? {
        get { readable.dates }
        set { readable.dates = newValue }
    }
    private var readable = ReadableText()

    init() {
        // Without this, names that are not plain ASCII can not be opened.
        option("setlocale_LC_CTYPE", "UTF-8")
    }

    deinit {
        unsafe MediaInfoList_Delete(handle)
    }

    // MARK: Files

    var count: Int { unsafe MediaInfoList_Count_Get_Files(handle) }

    /// Adds a file, or every file in a folder.
    @discardableResult
    func open(_ path: String) -> Bool {
        unsafe MediaInfoList_Open(handle, Self.encode(path), 0) != 0
    }

    func close(_ file: Int) {
        unsafe MediaInfoList_Close(handle, file)
    }

    func path(_ file: Int) -> String {
        value(file, .general, 0, "CompleteName")
    }

    // MARK: Streams and fields

    func streamCount(_ file: Int, _ kind: StreamKind) -> Int {
        guard file < count else { return 0 }
        return unsafe MediaInfoList_Count_Get(handle, file, Int32(kind.rawValue), Self.all)
    }

    func value(_ file: Int, _ kind: StreamKind, _ stream: Int, _ field: String) -> String {
        guard file < count else { return "" }
        return unsafe Self.decode(MediaInfoList_Get(handle, file, Int32(kind.rawValue), stream, Self.encode(field), Info.text, Info.name))
    }

    /// Every field that has a value.
    func fields(_ file: Int, _ kind: StreamKind, _ stream: Int) -> [Field] {
        guard file < count else { return [] }
        let total = unsafe MediaInfoList_Count_Get(handle, file, Int32(kind.rawValue), stream)
        return (0..<total).compactMap { index in
            func get(_ info: Int32) -> String {
                unsafe Self.decode(MediaInfoList_GetI(handle, file, Int32(kind.rawValue), stream, index, info))
            }
            let value = get(Info.text)
            guard !value.isEmpty else { return nil }
            let name = get(Info.name), label = get(Info.label)
            let title = label.isEmpty ? name : label
            return Field(index: index, name: name, label: title, value: readable.value(value, label: title),
                         isShown: get(Info.options).first == "Y")
        }
    }

    // MARK: Reports

    /// The report of one file, or of all files. An empty format is the normal text. The formats for other
    /// programs keep their dates and durations, which those programs expect.
    func report(_ file: Int?, format: String = "") -> String {
        if let file, file >= count { return "" }
        let report = with("Inform", format) {
            unsafe Self.decode(MediaInfoList_Inform(handle, file ?? Self.all, 0))
        }
        return switch format {
        case "": readable.text(report)
        case "HTML": readable.html(report)
        default: report
        }
    }

    /// The one-line description of a stream, in the core's own words or by a template.
    ///
    /// The core keeps the answer as a field of the stream, and from then on has it in reports with every field and in
    /// some formats. They must not depend on what was looked at before, so an empty answer takes its place.
    func summary(_ file: Int, _ kind: StreamKind, _ stream: Int, template: String = "Summary") -> String {
        let result = with("Inform", template) { value(file, kind, stream, "Inform") }
        // A template that only has a text for another kind of stream gives an empty answer.
        _ = with("Inform", kind == .general ? "Video;-" : "General;-") { value(file, kind, stream, "Inform") }
        return result
    }

    // MARK: Options

    @discardableResult
    func option(_ name: String, _ value: String = "") -> String {
        unsafe Self.decode(MediaInfoList_Option(handle, Self.encode(name), Self.encode(value)))
    }

    /// Runs the body with an option set, then clears it ("" is the initial value of these options).
    func with<Result>(_ name: String, _ value: String, resetTo initial: String = "", _ body: () -> Result) -> Result {
        option(name, value)
        defer { option(name, initial) }
        return body()
    }

    /// An option for all lists.
    @discardableResult
    static func option(_ name: String, _ value: String = "") -> String {
        unsafe decode(MediaInfoList_Option(nil, encode(name), encode(value)))
    }

    /// The labels for people, from the core's table. Formats for other programs use the names of the fields instead.
    static func setLanguage(_ table: String) {
        // It is the path, not only the name.
        option("Language", table.replacingOccurrences(of: "\nCompleteName;Complete name", with: "\nCompleteName;Path on disk"))
    }

    static var showsEveryField: Bool {
        get { option("Complete_Get") == "1" }
        set { option("Complete", newValue ? "1" : "") }
    }

    /// For example "26.12".
    static var version: String {
        option("Info_Version").components(separatedBy: " - v").last ?? ""
    }

    /// What the core can write. New formats of a new core appear by themselves.
    static let outputFormats: [OutputFormat] = option("Info_OutputFormats_CSV")
        .split(whereSeparator: \.isNewline)
        .compactMap { line in
            let part = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            return part.count >= 3 && !part[0].isEmpty ? OutputFormat(name: part[0], title: part[1], type: part[2]) : nil
        }

    /// Formats that the core still writes but no longer lists. The App Store version offers them.
    static let olderFormats = [("EBUCore_1.5", "EBUCore 1.5"), ("FIMS_1.2", "FIMS 1.2"), ("FIMS_1.1", "FIMS 1.1")]
        .map { OutputFormat(name: $0.0, title: $0.1, type: "text/xml") }

    static var allFormats: [OutputFormat] {
        outputFormats + olderFormats.filter { !outputFormats.map(\.name).contains($0.name) }
    }

    // MARK: Text conversion

    /// (size_t)-1, which means "all" to the core.
    private static let all = -1

    private enum Info {
        static let name: Int32 = 0, text: Int32 = 1, options: Int32 = 3, label: Int32 = 4
    }

    private static func encode(_ string: String) -> [UInt32] {
        string.unicodeScalars.map(\.value) + [0]
    }

    /// The text is only valid until the next question, so it is copied at once.
    private static func decode(_ text: UnsafePointer<UInt32>?) -> String {
        guard let text = unsafe text else { return "" }
        var result = String.UnicodeScalarView(), next = unsafe text
        while unsafe next.pointee != 0 {
            unsafe result.append(Unicode.Scalar(next.pointee) ?? "\u{FFFD}")
            unsafe next += 1
        }
        return String(result)
    }
}
