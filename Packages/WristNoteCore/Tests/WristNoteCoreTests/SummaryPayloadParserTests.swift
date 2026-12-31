import Foundation
import Testing
@testable import WristNoteCore

@Suite("Summary payload parsing")
struct SummaryPayloadParserTests {
    @Test("parses a JSON object wrapped in a code fence")
    func parsesFencedJSON() throws {
        let raw = """
        好的，结果如下：
        ```json
        {
          "title": "客户续约沟通",
          "tldr": "客户认可试点，要求先补合规说明。",
          "keyPoints": ["试点使用率高于预期", "客户关注数据存储"],
          "decisions": ["下周三前补一份合规说明"],
          "actions": [
            {"text": "发合规说明", "owner": "我", "due": "周五前", "sourceStart": 45, "sourceEnd": 72}
          ],
          "openQuestions": ["数据是否必须境内存储？"],
          "kind": "meeting"
        }
        ```
        """

        let summary = try SummaryPayloadParser.parse(raw)

        #expect(summary.title == "客户续约沟通")
        #expect(summary.keyPoints.count == 2)
        #expect(summary.actions.first?.owner == "我")
        #expect(summary.actions.first?.sourceStart == 45)
        #expect(summary.kind == .meeting)
        #expect(summary.kind.displayName == "会议纪要")
    }

    @Test("preserves unknown owner and due as nil instead of inventing them")
    func preservesMissingOwner() throws {
        let raw = """
        {"title":"周会","tldr":"同步进度","keyPoints":["完成一半"],"decisions":[],"actions":[{"text":"整理接口文档","owner":"未提及","due":"未知","sourceStart":12.5,"sourceEnd":20}],"openQuestions":[],"kind":"quick_note"}
        """

        let summary = try SummaryPayloadParser.parse(raw)

        #expect(summary.actions[0].owner == nil)
        #expect(summary.actions[0].due == nil)
        #expect(summary.actions[0].ownerDisplay == "未提及")
        #expect(summary.kind == .quickNote)
    }

    @Test("rejects raw text without a JSON object")
    func rejectsPlainText() {
        #expect(throws: SummaryPayloadError.self) {
            _ = try SummaryPayloadParser.parse("这是一段没有 JSON 的文字")
        }
    }

    @Test("rejects malformed JSON")
    func rejectsMalformedJSON() {
        #expect(throws: SummaryPayloadError.self) {
            _ = try SummaryPayloadParser.parse("{not-json}")
        }
    }

    @Test("extracts only the first balanced object")
    func extractsFirstBalancedObject() {
        let raw = "prefix {\"a\":\"b } still in string\"} suffix {not json}"
        let object = SummaryPayloadParser.extractJSONObject(from: raw)
        #expect(object == "{\"a\":\"b } still in string\"}")
    }
}

