import SwiftUI
import UIKit

/// Block-level Markdown model produced by `MarkdownParser` (no SPM dependencies, iOS 17+).
enum MarkdownBlock: Identifiable {
    case heading(id: UUID, level: Int, text: String)
    case paragraph(id: UUID, text: String)
    case code(id: UUID, language: String, code: String)
    case quote(id: UUID, blocks: [MarkdownBlock])
    case list(id: UUID, ordered: Bool, items: [MarkdownListItem])
    case table(id: UUID, headers: [String], rows: [[String]])
    case divider(id: UUID)

    var id: UUID {
        switch self {
        case .heading(let id, _, _), .paragraph(let id, _), .code(let id, _, _),
             .quote(let id, _), .list(let id, _, _), .table(let id, _, _), .divider(let id):
            return id
        }
    }
}

struct MarkdownListItem: Identifiable {
    let id: UUID
    let indentation: Int
    let marker: String
    let text: String
}

/// Lightweight block parser: headings, paragraphs, fenced code, blockquotes, lists, GFM tables, rules.
/// Inline formatting (bold/italic/code/links) is delegated to Foundation's AttributedString markdown parser.
enum MarkdownParser {
    static func parse(_ source: String) -> [MarkdownBlock] {
        parseLines(source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n"), depth: 0)
    }

    private static func parseLines(_ lines: [String], depth: Int = 0) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            if let fence = fenceInfo(trimmed) {
                var codeLines: [String] = []
                i += 1
                while i < lines.count {
                    if isClosingFence(lines[i], fenceChar: fence.char, fenceLen: fence.length) {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.code(id: UUID(), language: fence.language, code: codeLines.joined(separator: "\n")))
                continue
            }

            if let heading = headingInfo(trimmed) {
                blocks.append(.heading(id: UUID(), level: heading.level, text: heading.text))
                i += 1
                continue
            }

            if isDivider(trimmed) {
                blocks.append(.divider(id: UUID()))
                i += 1
                continue
            }

            if line.contains("|"), isTableStart(lines, at: i) {
                let headers = splitTableRow(line)
                let columnCount = headers.count
                var rows: [[String]] = []
                i += 2
                while i < lines.count {
                    let rowLine = lines[i].trimmingCharacters(in: .whitespaces)
                    if rowLine.isEmpty || !rowLine.contains("|") { break }
                    var cells = splitTableRow(rowLine)
                    if cells.count < columnCount {
                        cells.append(contentsOf: Array(repeating: "", count: columnCount - cells.count))
                    }
                    rows.append(Array(cells.prefix(columnCount)))
                    i += 1
                }
                blocks.append(.table(id: UUID(), headers: headers, rows: rows))
                continue
            }

            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let q = lines[i].trimmingCharacters(in: .whitespaces)
                    if q.hasPrefix(">") {
                        var content = String(q.dropFirst())
                        if content.hasPrefix(" ") { content.removeFirst() }
                        quoteLines.append(content)
                        i += 1
                    } else {
                        break
                    }
                }
                if depth < 4 {
                    blocks.append(.quote(id: UUID(), blocks: parseLines(quoteLines, depth: depth + 1)))
                } else {
                    blocks.append(.paragraph(id: UUID(), text: quoteLines.joined(separator: "\n")))
                }
                continue
            }

            if let firstItem = listItemInfo(line) {
                let ordered = firstItem.ordered
                var items: [MarkdownListItem] = []
                while i < lines.count {
                    let current = lines[i]
                    if let item = listItemInfo(current), item.ordered == ordered {
                        items.append(MarkdownListItem(id: UUID(), indentation: item.indentation, marker: item.marker, text: item.text))
                        i += 1
                    } else if !current.trimmingCharacters(in: .whitespaces).isEmpty,
                              isIndentedContinuation(current),
                              isBlockStart(lines, at: i) == false,
                              let last = items.last {
                        let merged = last.text + "\n" + current.trimmingCharacters(in: .whitespaces)
                        items[items.count - 1] = MarkdownListItem(id: last.id, indentation: last.indentation, marker: last.marker, text: merged)
                        i += 1
                    } else {
                        break
                    }
                }
                blocks.append(.list(id: UUID(), ordered: ordered, items: items))
                continue
            }

            var paragraphLines: [String] = [trimmed]
            i += 1
            while i < lines.count {
                let next = lines[i]
                let nextTrimmed = next.trimmingCharacters(in: .whitespaces)
                if nextTrimmed.isEmpty || isBlockStart(lines, at: i) { break }
                paragraphLines.append(nextTrimmed)
                i += 1
            }
            blocks.append(.paragraph(id: UUID(), text: paragraphLines.joined(separator: "\n")))
        }
        return blocks
    }

    private static func isBlockStart(_ lines: [String], at index: Int) -> Bool {
        guard index < lines.count else { return false }
        let line = lines[index]
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if fenceInfo(trimmed) != nil || headingInfo(trimmed) != nil || isDivider(trimmed) { return true }
        if trimmed.hasPrefix(">") || listItemInfo(line) != nil { return true }
        if line.contains("|"), isTableStart(lines, at: index) { return true }
        return false
    }

    private static func isIndentedContinuation(_ line: String) -> Bool {
        guard let first = line.first else { return false }
        return first == " " || first == "\t"
    }

    private static func fenceInfo(_ trimmed: String) -> (char: Character, length: Int, language: String)? {
        guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
        let length = trimmed.prefix(while: { $0 == first }).count
        guard length >= 3 else { return nil }
        let rest = trimmed.dropFirst(length).trimmingCharacters(in: .whitespaces)
        if first == "`", rest.contains("`") { return nil }
        let language = rest.split(separator: " ").first.map(String.init) ?? ""
        return (first, length, language)
    }

    private static func isClosingFence(_ line: String, fenceChar: Character, fenceLen: Int) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.count >= fenceLen, t.allSatisfy({ $0 == fenceChar }) else { return false }
        return true
    }

    private static func headingInfo(_ trimmed: String) -> (level: Int, text: String)? {
        guard trimmed.hasPrefix("#") else { return nil }
        let level = trimmed.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(level) else { return nil }
        let rest = trimmed.dropFirst(level)
        guard rest.hasPrefix(" ") else { return nil }
        return (level, rest.trimmingCharacters(in: .whitespaces))
    }

    private static func isDivider(_ trimmed: String) -> Bool {
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        guard let first = compact.first, first == "-" || first == "*" || first == "_" else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func listItemInfo(_ line: String) -> (ordered: Bool, indentation: Int, marker: String, text: String)? {
        let expanded = line.replacingOccurrences(of: "\t", with: "    ")
        let indentation = expanded.prefix(while: { $0 == " " }).count
        let rest = expanded.dropFirst(indentation)
        guard let first = rest.first else { return nil }
        if "-*+".contains(first) {
            let after = rest.dropFirst()
            if after.first == " " {
                var text = after.trimmingCharacters(in: .whitespaces)
                if text.hasPrefix("[ ] ") { text = "☐ " + text.dropFirst(4) }
                else if text.hasPrefix("[x] ") || text.hasPrefix("[X] ") { text = "☑ " + text.dropFirst(4) }
                return (false, indentation, "•", text)
            }
        }
        let digits = rest.prefix(while: { $0.isNumber })
        if !digits.isEmpty, digits.count <= 9 {
            let afterDigits = rest.dropFirst(digits.count)
            if let punct = afterDigits.first, punct == "." || punct == ")" {
                let after = afterDigits.dropFirst()
                if after.first == " " {
                    return (true, indentation, "\(digits)\(punct)", after.trimmingCharacters(in: .whitespaces))
                }
            }
        }
        return nil
    }

    private static func isTableStart(_ lines: [String], at index: Int) -> Bool {
        guard index + 1 < lines.count else { return false }
        return isTableSeparator(lines[index + 1])
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        guard line.contains("-") else { return false }
        let cells = splitTableRow(line)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            let core = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            return core.count >= 3 && core.allSatisfy { $0 == "-" }
        }
    }
}

/// Converts inline markdown into a styled AttributedString aligned with Route B typography.
enum MarkdownInline {
    static func attributed(
        _ source: String,
        size: CGFloat = 17,
        weight: Theme.GeistWeight = .regular,
        style: Font.TextStyle = .body,
        textColor: Color = Theme.ink
    ) -> AttributedString {
        let parsed = (try? AttributedString(
            markdown: source,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace,
                failurePolicy: .returnPartiallyParsedIfPossible
            )
        )) ?? AttributedString(source)

        var result = AttributedString()
        for run in parsed.runs {
            let slice = String(parsed.characters[run.range])
            var piece = AttributedString(slice)
            let intent = run.inlinePresentationIntent
            let isCode = intent?.contains(.code) == true
            let isStrong = intent?.contains(.stronglyEmphasized) == true
            let isEmphasis = intent?.contains(.emphasized) == true

            if isCode {
                piece.font = Theme.geistMono(size * 0.86, relativeTo: style)
                piece.backgroundColor = Theme.surfaceSecondary
                piece.foregroundColor = textColor
            } else {
                var font = Theme.geist(size, weight: isStrong ? .semibold : weight, relativeTo: style)
                if isEmphasis { font = font.italic() }
                piece.font = font
                piece.foregroundColor = textColor
            }

            if let link = run.link {
                let scheme = link.scheme?.lowercased() ?? ""
                if scheme == "http" || scheme == "https" {
                    piece.link = link
                    piece.underlineStyle = Text.LineStyle.single
                }
            }
            result.append(piece)
        }
        return result
    }
}

/// Renders a markdown string as stacked native blocks with Route B typography.
struct MarkdownRenderView: View {
    let text: String
    var isStreaming: Bool = false

    var body: some View {
        let blocks = MarkdownParser.parse(text)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                MarkdownBlockView(
                    block: block,
                    isStreaming: isStreaming,
                    showCursor: isStreaming && index == blocks.count - 1
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock
    let isStreaming: Bool
    let showCursor: Bool

    var body: some View {
        switch block {
        case .heading(_, let level, let text):
            let spec = headingSpec(level)
            Text(MarkdownInline.attributed(text + (showCursor ? "▍" : ""), size: spec.size, weight: .semibold, style: spec.style))
                .foregroundStyle(Theme.ink)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, level <= 2 ? 10 : 8)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
                .modifier(StreamingIdentifierModifier(isStreaming: isStreaming))
        case .paragraph(_, let text):
            Text(MarkdownInline.attributed(text + (showCursor ? "▍" : ""), size: 17))
                .foregroundStyle(Theme.ink)
                .lineSpacing(5.5)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 13)
                .accessibilityIdentifier(isStreaming ? "streamingText" : "assistantBubble")
        case .code(_, let language, let code):
            MarkdownCodeBlockView(language: language, code: code, showCursor: showCursor, isStreaming: isStreaming)
        case .quote(_, let blocks):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(blocks) { child in
                    MarkdownBlockView(block: child, isStreaming: isStreaming, showCursor: false)
                }
            }
            .padding(.leading, 14)
            .opacity(0.76)
            .padding(.bottom, 6)
        case .list(_, let ordered, let items):
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let level = max(0, min(item.indentation / 2, 3))
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.marker)
                            .font(ordered ? Theme.geistMono(13, relativeTo: .body) : Theme.prose(16))
                            .foregroundStyle(Theme.inkSecondary)
                            .frame(minWidth: ordered ? 20 : 10, alignment: .leading)
                        Text(MarkdownInline.attributed(item.text + (showCursor && index == items.count - 1 ? "▍" : ""), size: 17))
                            .foregroundStyle(Theme.ink)
                            .lineSpacing(5)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, CGFloat(level) * 18)
                }
            }
            .padding(.bottom, 14)
        case .table(_, let headers, let rows):
            MarkdownTableView(headers: headers, rows: rows)
        case .divider:
            Rectangle()
                .fill(Theme.border)
                .frame(height: 0.75)
                .padding(.vertical, 10)
        }
    }

    private func headingSpec(_ level: Int) -> (size: CGFloat, style: Font.TextStyle) {
        switch level {
        case 1: return (22, .title2)
        case 2: return (19, .title3)
        case 3: return (17, .headline)
        default: return (16, .body)
        }
    }
}

private struct StreamingIdentifierModifier: ViewModifier {
    let isStreaming: Bool
    func body(content: Content) -> some View {
        if isStreaming {
            content.accessibilityIdentifier("streamingText")
        } else {
            content
        }
    }
}

private struct MarkdownCodeBlockView: View {
    let language: String
    let code: String
    let showCursor: Bool
    let isStreaming: Bool
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(language.isEmpty ? "code" : language)
                    .font(Theme.geistMono(11))
                    .foregroundStyle(Theme.inkSecondary)
                Spacer(minLength: 4)
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { copied = false }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .medium))
                        Text(copied ? "已复制" : "复制")
                            .font(Theme.caption(11, weight: .medium))
                    }
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("copyCodeButton")
                .accessibilityLabel(copied ? "已复制" : "复制代码")
            }
            .padding(.leading, 13)
            .padding(.trailing, 4)

            ScrollView(.horizontal, showsIndicators: true) {
                Text(code + (showCursor ? "▍" : ""))
                    .font(Theme.geistMono(13.5, relativeTo: .body))
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 13)
                    .padding(.bottom, 14)
                    .accessibilityIdentifier(isStreaming ? "streamingText" : "chatCodeBlockText")
            }
        }
        .background(Theme.surfaceSecondary)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 0.8)
        )
        .padding(.bottom, 16)
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]

    var body: some View {
        let columns = max(headers.count, 1)
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, cell in
                        Text(MarkdownInline.attributed(cell, size: 13, weight: .semibold, style: .footnote))
                            .foregroundStyle(Theme.ink)
                            .padding(.vertical, 9)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 0.75)
                    .gridCellUnsizedAxes(.horizontal)
                    .gridCellColumns(columns)
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(MarkdownInline.attributed(cell, size: 13, style: .footnote, textColor: Theme.inkSecondary))
                                .foregroundStyle(Theme.inkSecondary)
                                .padding(.vertical, 9)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    if rowIndex < rows.count - 1 {
                        Rectangle()
                            .fill(Theme.border.opacity(0.7))
                            .frame(height: 0.5)
                            .gridCellUnsizedAxes(.horizontal)
                            .gridCellColumns(columns)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(.bottom, 16)
    }
}
