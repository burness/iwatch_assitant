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

    @Test("parses calendar proposals using the recording timezone and rejects undated ones")
    func parsesCalendarProposals() throws {
        let raw = """
        {
          "title":"客户会议",
          "tldr":"约了明天下午评审。",
          "keyPoints":["确认需求"],
          "actions":[],
          "kind":"meeting",
          "calendarProposals":[
            {
              "title":"需求评审会",
              "start":"2027-01-03T15:00:00+08:00",
              "end":null,
              "isAllDay":false,
              "location":"3F 会议室",
              "notes":"带上报价单",
              "sourceStart":12,
              "sourceEnd":20
            },
            {
              "title":"没有明确的安排",
              "start":null,
              "end":null,
              "isAllDay":false
            },
            {
              "title":"全天活动",
              "start":"2027-01-04",
              "end":null,
              "isAllDay":true,
              "location":null,
              "notes":null,
              "sourceStart":30
            }
          ]
        }
        """
        let timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let context = SummaryContext(
            referenceDate: Date(timeIntervalSince1970: 1_798_876_800),
            timeZoneIdentifier: timeZone.identifier
        )

        let summary = try SummaryPayloadParser.parse(raw, context: context)

        #expect(summary.calendarProposals.count == 2)
        let meeting = try #require(summary.calendarProposals.first)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: meeting.start
        )
        #expect(components.year == 2027)
        #expect(components.month == 1)
        #expect(components.day == 3)
        #expect(components.hour == 15)
        #expect(components.minute == 0)
        #expect(meeting.effectiveEnd.timeIntervalSince(meeting.start) == 3_600)
        #expect(meeting.location == "3F 会议室")
        #expect(meeting.isAddedToCalendar == false)

        let allDay = summary.calendarProposals[1]
        #expect(allDay.isAllDay)
        #expect(allDay.effectiveEnd.timeIntervalSince(allDay.start) == 86_400)
    }

    @Test("decodes old summaries without calendar proposals")
    func decodesOldSummaryWithoutCalendar() throws {
        let data = Data("""
        {"title":"旧摘要","tldr":"没有日历字段","keyPoints":["要点"],"decisions":[],"actions":[],"openQuestions":[],"kind":"meeting"}
        """.utf8)
        let summary = try JSONDecoder().decode(RecordingSummary.self, from: data)
        #expect(summary.calendarProposals.isEmpty)
    }

    @Test("prompt includes a reference time and calendar schema")
    func promptCalendarContext() {
        let transcript = [TranscriptSegment(start: 1, end: 3, text: "明天下午三点开会。")]
        let timeZone = TimeZone(identifier: "Asia/Shanghai")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let reference = calendar.date(
            from: DateComponents(year: 2027, month: 1, day: 2, hour: 16, minute: 50)
        )!
        let prompt = SummaryPromptBuilder.prompt(
            transcript: transcript,
            duration: 30,
            context: SummaryContext(referenceDate: reference, timeZoneIdentifier: timeZone.identifier)
        )

        #expect(prompt.contains("2027-01-02 16:50:00"))
        #expect(prompt.contains("Asia/Shanghai"))
        #expect(prompt.contains("calendarProposals"))
        #expect(prompt.contains("YYYY-MM-DDTHH:mm:ss+08:00"))
        #expect(SummaryPromptBuilder.instructions.contains("calendarProposals"))
        #expect(SummaryPromptBuilder.mergeInstructions.contains("calendarProposals"))
    }
}
