import XCTest
@testable import CodeRemote

final class MarkdownParserTests: XCTestCase {
    func testParsesHeadingsParagraphsListsQuotesAndTables() {
        let source = """
        ## 当前原因

        构建账号可以看到 `sample-api` 项目。

        - 第一项
        - 第二项
          - 嵌套项

        1. 步骤一
        2. 步骤二

        > 先补充权限再重试

        | 检查项 | 结果 |
        | --- | --- |
        | 应用 | 已完成 |
        """
        let blocks = MarkdownParser.parse(source)
        var headings: [(Int, String)] = []
        var paragraphs: [String] = []
        var tables: [(headers: [String], rows: [[String]])] = []
        var quotes: [MarkdownBlock] = []
        var lists: [(Bool, [String])] = []
        for block in blocks {
            switch block {
            case .heading(_, let level, let text): headings.append((level, text))
            case .paragraph(_, let text): paragraphs.append(text)
            case .table(_, let headers, let rows): tables.append((headers, rows))
            case .quote(_, let children): quotes = children
            case .list(_, let ordered, let items): lists.append((ordered, items.map(\.text)))
            default: break
            }
        }
        XCTAssertEqual(headings.map(\.0), [2])
        XCTAssertEqual(headings.first?.1, "当前原因")
        XCTAssertTrue(paragraphs.contains { $0.contains("sample-api") })
        XCTAssertEqual(lists.count, 2)
        XCTAssertEqual(lists[0].0, false)
        XCTAssertEqual(lists[0].1, ["第一项", "第二项", "嵌套项"])
        XCTAssertEqual(lists[1].0, true)
        XCTAssertEqual(lists[1].1, ["步骤一", "步骤二"])
        XCTAssertEqual(quotes.count, 1)
        XCTAssertEqual(tables.count, 1)
        XCTAssertEqual(tables[0].headers, ["检查项", "结果"])
        XCTAssertEqual(tables[0].rows, [["应用", "已完成"]])
    }

    func testParsesFencedCodeIncludingUnclosedStreamingFence() {
        let closed = """
        说明：

        ```text
        line 1
        line 2
        ```
        """
        let blocks = MarkdownParser.parse(closed)
        let codeBlocks = blocks.compactMap { block -> (String, String)? in
            if case .code(_, let language, let code) = block { return (language, code) }
            return nil
        }
        XCTAssertEqual(codeBlocks.count, 1)
        XCTAssertEqual(codeBlocks[0].0, "text")
        XCTAssertEqual(codeBlocks[0].1, "line 1\nline 2")

        let unclosed = "说明：\n\n```swift\nlet a = 1"
        let streaming = MarkdownParser.parse(unclosed)
        let streamingCode = streaming.compactMap { block -> (String, String)? in
            if case .code(_, let language, let code) = block { return (language, code) }
            return nil
        }
        XCTAssertEqual(streamingCode.count, 1)
        XCTAssertEqual(streamingCode[0].0, "swift")
        XCTAssertEqual(streamingCode[0].1, "let a = 1")
    }

    func testDeepBlockquoteRecursionIsBounded() {
        let deep = String(repeating: ">", count: 40) + " deep quote"
        let blocks = MarkdownParser.parse(deep)
        XCTAssertFalse(blocks.isEmpty)
    }

    func testInlineMarkdownRendersBoldCodeAndRestrictsLinks() {
        let attributed = MarkdownInline.attributed("这是 **加粗** 和 `code` 以及 [链接](https://example.com) 与 [脚本](javascript:alert(1))", size: 17)
        let plain = String(attributed.characters)
        XCTAssertTrue(plain.contains("加粗"))
        XCTAssertTrue(plain.contains("code"))
        XCTAssertFalse(plain.contains("**"))
        var hasCodeBackground = false
        var hasSafeLink = false
        var hasUnsafeLink = false
        for run in attributed.runs {
            if run.backgroundColor != nil { hasCodeBackground = true }
            if let link = run.link {
                if link.scheme == "https" { hasSafeLink = true } else { hasUnsafeLink = true }
            }
        }
        XCTAssertTrue(hasCodeBackground)
        XCTAssertTrue(hasSafeLink)
        XCTAssertFalse(hasUnsafeLink)
    }
}
