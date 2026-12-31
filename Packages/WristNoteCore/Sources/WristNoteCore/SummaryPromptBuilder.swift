import Foundation

public enum SummaryPromptBuilder {
    public static let instructions = """
    你是「腕录」的录音整理助手。用户会把一段中文录音的转写（带时间戳）和录音时长交给你。
    你的任务是把它整理成一份可以在 iPhone 上一分钟读完的结构化记录。

    必须遵守：
    1. 只根据转写内容整理，不得编造转写中没有的事实、数字、承诺、负责人、日期或结论。
    2. 原文没有说清负责人或截止时间时，owner / due 必须为 null；不要猜。
    3. 每一条关键要点、决定和下一步，都要尽量给出对应的原文开始秒数 sourceStart 和结束秒数 sourceEnd（整数，单位秒）。
    4. 只输出一个 JSON 对象，不要输出 Markdown 代码块、解释或前后缀。
    5. 如果内容像会议，kind 为 "meeting"；如果是很短的随手记或单个想法，kind 为 "quick_note"。
    6. 输出语言与转写一致，中文为主。标题用 4–16 个中文字；tldr 不超过 60 个中文字。
    7. keyPoints 3–5 条（内容不足时可少于 3 条），decisions 0–3 条，actions 0–5 条，openQuestions 0–3 条。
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
    """

    public static func prompt(transcript: [TranscriptSegment], duration: TimeInterval) -> String {
        let lines = transcript.map { segment in
            "[\(RecordingFormatting.timestamp(segment.start))] \(segment.text)"
        }.joined(separator: "\n")

        return """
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
          "kind": "meeting"
        }
        """
    }

    public static func mergePrompt(partials: [RecordingSummary]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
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
          "kind": "meeting"
        }
        """
    }
}
