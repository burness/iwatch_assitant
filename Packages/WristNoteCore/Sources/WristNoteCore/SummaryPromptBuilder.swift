import Foundation

public struct SummaryContext: Sendable {
    public let referenceDate: Date
    public let timeZoneIdentifier: String

    public init(
        referenceDate: Date = Date(),
        timeZoneIdentifier: String = TimeZone.current.identifier
    ) {
        self.referenceDate = referenceDate
        self.timeZoneIdentifier = timeZoneIdentifier
    }
}

public enum SummaryPromptBuilder {
    public static let instructions = """
    你是「腕录」的录音整理助手。用户会把一段中文录音的转写（带时间戳）、录音时长，以及录音开始时间和时区交给你。
    你的任务是把它整理成一份可以在 iPhone 上一分钟读完的结构化记录。

    必须遵守：
    1. 只根据转写内容整理，不得编造转写中没有的事实、数字、承诺、负责人、日期或结论。
    2. 原文没有说清负责人或截止时间时，owner / due 必须为 null；不要猜。
    3. 每一条关键要点、决定和下一步，都要尽量给出对应的原文开始秒数 sourceStart 和结束秒数 sourceEnd（整数，单位秒）。
    4. 只输出一个 JSON 对象，不要输出 Markdown 代码块、解释或前后缀。
    5. 如果内容像会议，kind 为 "meeting"；如果是很短的随手记或单个想法，kind 为 "quick_note"。
    6. 输出语言与转写一致，中文为主。标题用 4–16 个中文字；tldr 不超过 60 个中文字。
    7. keyPoints 3–5 条（内容不足时可少于 3 条），decisions 0–3 条，actions 0–5 条，openQuestions 0–3 条。
    8. calendarProposals 只收录原文中明确提到、可以在日历中表示的日程：会议、约会、预约、活动、出发或到达等。必须能从原文确定日期和开始时间（包括“明天下午三点”“下周三”这类相对日期）；使用下方参考时间换算。普通待办、只有“尽快/改天”的意向、没有确定时间的讨论、过去已经发生的事，都不要收入。宁可返回空数组，也不要猜。
    9. 每个日程严格输出：title、start、end、isAllDay、location、notes、sourceStart、sourceEnd。start/end 是带时区偏移的 ISO 8601 时间（如 "2027-01-03T15:00:00+08:00"），用参考时间的时区；end 原文没提就为 null，不要编造结束时间；整天但没有具体钟点时才用 isAllDay=true 和日期。location 没提为 null。notes 只写原文中明确提到的补充信息。sourceStart/sourceEnd 指向原文开始/结束秒数。最多 5 条。
    10. 同一日程只出现一次。合并分段摘要时不得新增或修改日期。
    """

    public static let mergeInstructions = """
    你是「腕录」的录音整理助手。现在同一段录音已经被分成几部分分别整理成了结构化摘要。
    你要把这些分段摘要合并成一份最终摘要。

    必须遵守：
    1. 只合并已有摘要，不得引入摘要中没有的事实、数字、承诺、负责人或日期。
    2. 删除重复要点，但保留所有不同的决定和待办。
    3. 负责人或截止时间在分段摘要中缺失时，保持 null，不要猜。
    4. 尽量保留每条内容原有的 sourceStart / sourceEnd。
    5. 只输出一个 JSON 对象，字段与分段摘要相同，不要输出代码块或解释。
    6. keyPoints 3–5 条（内容不足时可更少），decisions 0–3 条，actions 0–5 条，openQuestions 0–3 条。
    7. calendarProposals 必须保留分段摘要中的全部候选，只删除重复；不得新增候选、改变日期或编造时间。
    """

    public static func prompt(
        transcript: [TranscriptSegment],
        duration: TimeInterval,
        context: SummaryContext = SummaryContext()
    ) -> String {
        let lines = transcript.map { segment in
            "[\(RecordingFormatting.timestamp(segment.start))] \(segment.text)"
        }.joined(separator: "\n")

        return """
        录音开始时间（用于换算“明天”“下周三”等相对日期）：\(referenceDescription(context))
        录音时长：\(RecordingFormatting.duration(duration))

        转写：
        \(lines)

        请返回以下字段的严格 JSON：
        {
          "title": "string",
          "tldr": "string",
          "keyPoints": ["string"],
          "decisions": ["string"],
          "actions": [
            {
              "text": "string",
              "owner": "string or null",
              "due": "string or null",
              "sourceStart": 0,
              "sourceEnd": 0
            }
          ],
          "openQuestions": ["string"],
          "kind": "meeting",
          "calendarProposals": [
            {
              "title": "string",
              "start": "YYYY-MM-DDTHH:mm:ss+08:00",
              "end": "YYYY-MM-DDTHH:mm:ss+08:00 or null",
              "isAllDay": false,
              "location": "string or null",
              "notes": "string or null",
              "sourceStart": 0,
              "sourceEnd": 0
            }
          ]
        }
        """
    }

    public static func mergePrompt(partials: [RecordingSummary]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let payload = partials.compactMap { partial -> String? in
            guard let data = try? encoder.encode(partial) else { return nil }
            return String(data: data, encoding: .utf8)
        }.joined(separator: ",\n")

        return """
        以下是一段录音的分段摘要 JSON：
        [
        \(payload)
        ]

        请合并为最终 JSON，字段为：
        {
          "title": "string",
          "tldr": "string",
          "keyPoints": ["string"],
          "decisions": ["string"],
          "actions": [{"text":"string","owner":"string or null","due":"string or null","sourceStart":0,"sourceEnd":0}],
          "openQuestions": ["string"],
          "kind": "meeting",
          "calendarProposals": [{
            "title":"string",
            "start":"YYYY-MM-DDTHH:mm:ss+08:00",
            "end":"YYYY-MM-DDTHH:mm:ss+08:00 or null",
            "isAllDay":false,
            "location":"string or null",
            "notes":"string or null",
            "sourceStart":0,
            "sourceEnd":0
          }]
        }
        """
    }

    private static func referenceDescription(_ context: SummaryContext) -> String {
        let timeZone = TimeZone(identifier: context.timeZoneIdentifier) ?? .current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss EEEE"
        let text = formatter.string(from: context.referenceDate)
        let seconds = timeZone.secondsFromGMT(for: context.referenceDate)
        let sign = seconds >= 0 ? "+" : "-"
        let absolute = abs(seconds)
        let offset = String(
            format: "%@%02d:%02d",
            sign,
            absolute / 3600,
            (absolute % 3600) / 60
        )
        return "\(text)，\(context.timeZoneIdentifier)（UTC\(offset)）"
    }
}
