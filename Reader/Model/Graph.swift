// MARK: - Graph.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// Draws the graphs that the core describes in the DOT language (object audio: AC-4, ADM, MPEG-H, …).
///
/// MediaArea's app uses the Graphviz libraries for this. Their license (EPL) does not allow them in a
/// GPL app, and the core only needs a small part of them: boxes in rows, with lines between the rows.
nonisolated enum Graph {
    /// One SVG image, with one graph below the other.
    static func svg(_ descriptions: [String]) -> String {
        var y = 0.0, width = 0.0, body = ""
        for description in descriptions {
            var parser = Parser(description)
            let drawing = Drawing(parser.parse())
            body += "<g transform=\"translate(0 \(y.svg))\">\(drawing.body)</g>\n"
            y += drawing.size.height
            width = max(width, drawing.size.width)
        }
        return """
        <svg width="\(width.svg)" height="\(y.svg)" viewBox="0 0 \(width.svg) \(y.svg)" xmlns="http://www.w3.org/2000/svg" font-family="-apple-system, Helvetica, sans-serif" font-size="\(Text.size.svg)">
        <g id="graph0">
        \(body)</g>
        </svg>

        """
    }

    // MARK: Description

    final class Block {
        var attributes: [String: String] = [:]
        var nodes: [(name: String, attributes: [String: String])] = []
        var edges: [(from: String, to: String, attributes: [String: String])] = []
        var blocks: [Block] = []
        var isNamed = false
    }

    /// Reads DOT: subgraphs, nodes, edges, and attributes.
    struct Parser {
        private enum Token: Equatable {
            case word(String), symbol(Character), edge, end
        }

        private let text: [Character]
        private var position = 0
        private var token = Token.end

        init(_ description: String) {
            // Without the few characters that XML does not allow: one of them, for example in a title, and nothing is drawn.
            text = Array(String(String.UnicodeScalarView(description.unicodeScalars.filter {
                $0.value >= 0x20 ? $0.value & 0xFFFE != 0xFFFE || $0.value > 0xFFFF : "\t\n\r".unicodeScalars.contains($0)
            })))
        }

        mutating func parse() -> Block {
            while position < text.count, text[position] != "{" { position += 1 }
            position += 1
            advance()
            return block()
        }

        private mutating func block() -> Block {
            let result = Block()
            while token != .end, token != .symbol("}") {
                switch token {
                case .symbol("{"):
                    advance()
                    result.blocks.append(block())
                case .word("subgraph"):
                    advance()
                    if case .word = token { advance() }
                    if token == .symbol("{") { advance() }
                    let inner = block()
                    inner.isNamed = true
                    result.blocks.append(inner)
                case .word(let name):
                    advance()
                    statement(name, in: result)
                default:
                    advance()
                }
            }
            advance()
            return result
        }

        private mutating func statement(_ name: String, in block: Block) {
            if token == .symbol("=") {
                advance()
                if case .word(let value) = token {
                    block.attributes[name] = value
                    advance()
                }
                return
            }
            var chain = [name]
            while true {
                if token == .symbol(":") {  // a port
                    advance()
                    advance()
                } else if token == .edge {
                    advance()
                    guard case .word(let next) = token else { break }
                    chain.append(next)
                    advance()
                } else {
                    break
                }
            }
            let attributes = attributeList()
            if chain.count == 1 {
                if !["graph", "node", "edge"].contains(name) { block.nodes.append((name, attributes)) }
            } else {
                block.edges += zip(chain, chain.dropFirst()).map { ($0, $1, attributes) }
            }
        }

        private mutating func attributeList() -> [String: String] {
            var result: [String: String] = [:]
            guard token == .symbol("[") else { return result }
            advance()
            while token != .end, token != .symbol("]") {
                guard case .word(let name) = token else {
                    advance()
                    continue
                }
                advance()
                guard token == .symbol("=") else { continue }
                advance()
                if case .word(let value) = token {
                    result[name] = value
                    advance()
                }
            }
            advance()
            return result
        }

        private mutating func advance() {
            while position < text.count, text[position].isWhitespace || text[position] == ";" || text[position] == "," { position += 1 }
            guard position < text.count else {
                token = .end
                return
            }
            let character = text[position]
            position += 1
            var word = ""
            switch character {
            case "\"":
                while position < text.count, text[position] != "\"" {
                    if text[position] == "\\", position + 1 < text.count { position += 1 }
                    word.append(text[position])
                    position += 1
                }
                position += 1
                token = .word(word)
            case "<":
                var depth = 1
                while position < text.count {
                    if text[position] == "<" { depth += 1 }
                    if text[position] == ">" { depth -= 1 }
                    if depth == 0 { break }
                    word.append(text[position])
                    position += 1
                }
                position += 1
                token = .word(word)
            case "-" where position < text.count && (text[position] == "-" || text[position] == ">"):
                position += 1
                token = .edge
            case "{", "}", "[", "]", "=", ":":
                token = .symbol(character)
            default:
                word.append(character)
                while position < text.count, !text[position].isWhitespace, !"\"<>{}[]=:;,-".contains(text[position]) {
                    word.append(text[position])
                    position += 1
                }
                token = .word(word)
            }
        }
    }

    // MARK: Text

    /// The contents of a cell or title.
    struct Text {
        static let size = 13.0, lineHeight = 17.0

        struct Line {
            var text = ""
            var isBold = false
        }

        private var lines = [Line()], color: String?
        /// Measured once: the layout asks for it again and again.
        private(set) var size = CGSize.zero

        init(_ element: XMLNode?) {
            if let element { add(element, bold: false) }
            while lines.count > 1, lines.last?.text.isEmpty == true { lines.removeLast() }
            size = measured
        }

        private mutating func add(_ node: XMLNode, bold: Bool) {
            if node.kind == .text {
                lines[lines.count - 1].text += node.stringValue ?? ""
                lines[lines.count - 1].isBold = bold
            } else if node.name == "br" {
                lines.append(Line())
            } else {
                if let value = (node as? XMLElement)?.attribute(forName: "color")?.stringValue { color = value }
                node.children?.forEach { add($0, bold: bold || node.name == "b") }
            }
        }

        private var measured: CGSize {
            let widths = lines.map { line in
                (line.text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: Self.size, weight: line.isBold ? .bold : .regular)]).width
            }
            return CGSize(width: ceil(widths.max() ?? 0), height: Double(lines.count) * Self.lineHeight)
        }

        func svg(x: Double, y: Double, centered: Bool, color fallback: String) -> String {
            lines.enumerated().map { number, line in
                "<text x=\"\(x.svg)\" y=\"\((y + Double(number) * Self.lineHeight + Self.size).svg)\" fill=\"\((color ?? fallback).escaped)\""
                    + (centered ? " text-anchor=\"middle\"" : "") + (line.isBold ? " font-weight=\"bold\"" : "") + ">\(line.text.escaped)</text>\n"
            }.joined()
        }
    }

    static func html(_ label: String) -> XMLElement? {
        let source = "<label>\(label.replacingOccurrences(of: "&nbsp;", with: "&#160;"))</label>"
        return (try? XMLDocument(xmlString: source, options: .nodePreserveWhitespace))?.rootElement()
            ?? XMLElement(name: "label", stringValue: label)
    }

    // MARK: Boxes

    /// A node: a table with one or two columns, or plain text.
    struct Box {
        struct Cell {
            let text: Text
            let background: String?
            let spansRow: Bool
        }

        static let padding = 4.0
        let name: String
        var rows: [[Cell]] = []
        var columns = [0.0, 0.0]
        var origin = CGPoint.zero
        var color: String

        init(name: String, attributes: [String: String]) {
            self.name = name
            color = attributes["fontcolor"] ?? "#000000"
            let label = Graph.html(attributes["label"] ?? name)
            let table = label?.elements(forName: "table").first
            if let table {
                rows = table.elements(forName: "tr").map { row in
                    row.elements(forName: "td").map {
                        Cell(text: Text($0), background: $0.attribute(forName: "bgcolor")?.stringValue, spansRow: $0.attribute(forName: "colspan") != nil)
                    }
                }
            } else {
                rows = [[Cell(text: Text(label), background: nil, spansRow: true)]]
            }
            for row in rows {
                for (column, cell) in row.prefix(2).enumerated() where !cell.spansRow {
                    columns[column] = max(columns[column], cell.text.size.width + 2 * Self.padding)
                }
            }
            let widest = rows.joined().filter(\.spansRow).map { $0.text.size.width + 2 * Self.padding }.max() ?? 0
            columns[1] += max(0, widest - columns[0] - columns[1])
        }

        var width: Double { columns[0] + columns[1] }
        var height: Double { rows.reduce(0) { $0 + Self.height($1) } }
        var middle: Double { origin.x + width / 2 }

        private static func height(_ row: [Cell]) -> Double {
            (row.map(\.text.size.height).max() ?? 0) + 2 * padding - 2
        }

        var svg: String {
            var result = "", y = origin.y
            for row in rows {
                var x = origin.x
                let height = Self.height(row)
                for (column, cell) in row.prefix(2).enumerated() {
                    let width = cell.spansRow ? self.width : columns[column]
                    if let background = cell.background {
                        result += "<rect x=\"\(x.svg)\" y=\"\(y.svg)\" width=\"\(width.svg)\" height=\"\(height.svg)\" fill=\"\(background.escaped)\"/>\n"
                    }
                    result += cell.text.svg(x: cell.spansRow ? x + width / 2 : x + Self.padding, y: y + Self.padding - 1, centered: cell.spansRow, color: color)
                    x += width
                }
                y += height
            }
            return result
        }
    }

    // MARK: Layout

    /// Places the boxes of a graph, and of the graphs in it, next to each other.
    struct Drawing {
        private(set) var size = CGSize.zero
        private(set) var body = ""

        private static let margin = 12.0, gap = 18.0, rowGap = 48.0

        init(_ graph: Block) {
            let color = graph.attributes["fontcolor"] ?? "#000000"
            let title = graph.attributes["label"].map { Text(Graph.html($0)) }
            var x = Self.margin, bottom = 0.0
            let top = Self.margin + (title?.size.height ?? 0) + Self.margin

            // Boxes that are not in a subgraph, then the subgraphs from left to right.
            let loose = Block()
            loose.nodes = graph.nodes
            loose.edges = graph.edges
            loose.blocks = graph.blocks.filter { !$0.isNamed }
            for cluster in [loose] + graph.blocks.filter(\.isNamed) {
                guard let (drawing, extent) = Self.cluster(cluster, x: x, y: top, frame: cluster.isNamed ? graph.attributes["color"] ?? "#000000" : nil, color: color) else { continue }
                body += drawing
                x += extent.width + Self.margin
                bottom = max(bottom, top + extent.height)
            }
            let width = max(x, (title?.size.width ?? 0) + 2 * Self.margin)
            size = CGSize(width: ceil(width), height: ceil(bottom + Self.margin))
            if let title { body += title.svg(x: width / 2, y: Self.margin, centered: true, color: color) }
        }

        private static func cluster(_ block: Block, x: Double, y: Double, frame: String?, color: String) -> (String, CGSize)? {
            // Each group of nodes is a row. The core lists the nodes of a group from last to first.
            var rows = block.blocks.map { $0.nodes.reversed().map { Box(name: $0.name, attributes: $0.attributes) } }
            rows.append(block.nodes.map { Box(name: $0.name, attributes: $0.attributes) })
            rows.removeAll(where: \.isEmpty)
            guard !rows.isEmpty else { return nil }

            let inset = frame == nil ? 0 : margin
            let title = frame == nil ? nil : block.attributes["label"].map { Text(Graph.html($0)) }
            let widths = rows.map { $0.reduce(-gap) { $0 + $1.width + gap } }
            let width = max(widths.max() ?? 0, title?.size.width ?? 0)
            let edges = block.edges + block.blocks.flatMap(\.edges)

            var top = y + inset + (title.map { $0.size.height + margin } ?? 0)
            var placed: [String: Box] = [:]
            for row in rows.indices {
                // Under the boxes they belong to, as far as possible.
                let wanted = rows[row].enumerated().map { number, box -> (Double, Int) in
                    let parents = edges.filter { $0.to == box.name }.compactMap { placed[$0.from]?.middle }
                    return (parents.isEmpty ? .infinity : parents.reduce(0, +) / Double(parents.count), number)
                }
                rows[row] = wanted.sorted { $0 < $1 }.map { rows[row][$0.1] }
                var left = x + inset + (width - widths[row]) / 2
                for number in rows[row].indices {
                    rows[row][number].origin = CGPoint(x: left, y: top)
                    left += rows[row][number].width + gap
                    placed[rows[row][number].name] = rows[row][number]
                }
                top += (rows[row].map(\.height).max() ?? 0) + rowGap
            }
            let extent = CGSize(width: width + 2 * inset, height: top - rowGap + inset - y)

            var result = ""
            if let frame {
                result += "<rect x=\"\(x.svg)\" y=\"\(y.svg)\" width=\"\(extent.width.svg)\" height=\"\(extent.height.svg)\" fill=\"none\" stroke=\"\(frame.escaped)\"/>\n"
            }
            if let title { result += title.svg(x: x + extent.width / 2, y: y + inset / 2, centered: true, color: color) }
            for edge in edges {
                guard let from = placed[edge.from], let to = placed[edge.to] else { continue }
                result += line(from, to, edge.attributes)
            }
            return (result + rows.joined().map(\.svg).joined(), extent)
        }

        private static func line(_ from: Box, _ to: Box, _ attributes: [String: String]) -> String {
            let start = from.origin.y + from.height, end = to.origin.y
            let path: String
            if end >= start {
                let middle = (start + end) / 2
                path = "M\(from.middle.svg) \(start.svg)C\(from.middle.svg) \(middle.svg) \(to.middle.svg) \(middle.svg) \(to.middle.svg) \(end.svg)"
            } else {  // same row: an arc below both boxes
                let other = to.origin.y + to.height, low = max(start, other) + rowGap * 0.6
                path = "M\(from.middle.svg) \(start.svg)C\(from.middle.svg) \(low.svg) \(to.middle.svg) \(low.svg) \(to.middle.svg) \(other.svg)"
            }
            return "<path class=\"edge\" d=\"\(path)\" fill=\"none\" stroke=\"\((attributes["color"] ?? "#000000").escaped)\" stroke-width=\"1.5\""
                + (attributes["style"] == "dashed" ? " stroke-dasharray=\"5 3\"" : "") + "/>\n"
        }
    }
}

private nonisolated extension BinaryFloatingPoint {
    var svg: String { unsafe String(format: "%.1f", Double(self)) }
}

private nonisolated extension String {
    var escaped: String {
        replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
