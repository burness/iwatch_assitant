import Foundation

public enum SummaryPayloadError: Error, Equatable, LocalizedError {
    case noJSONObject
    case invalidJSON
    case emptySummary

    public var errorDescription: String? {
        switch self {
        case .noJSONObject:
            return "没有找到可用的摘要 JSON"
        case .invalidJSON:
            return "摘要 JSON 解析失败"
        case .emptySummary:
            return "模型没有返回可用的摘要"
        }
    }
}

public enum SummaryPayloadParser {
    private struct Payload: Decodable {
        var title: String?
        var tldr: String?
        var keyPoints: [String]?
        var decisions: [String]?
        var actions: [Action]?
        var openQuestions: [String]?
        var kind: String?
        var calendarProposals: [CalendarProposal]?

        struct Action: Decodable {
            var text: String?
            var owner: String?
            var due: String?
            var sourceStart: Double?
            var sourceEnd: Double?
        }

        struct CalendarProposal: Decodable {
            var title: String?
            var start: String?
            var end: String?
            var isAllDay: Bool?
            var location: String?
            var notes: String?
            var sourceStart: Double?
            var sourceEnd: Double?
        }
    }

    public static func parse(
        _ raw: String,
        fallbackKind: RecordingKind = .meeting,
        context: SummaryContext = SummaryContext()
    ) throws -> RecordingSummary {
        guard let object = extractJSONObject(from: raw) else {
            throw SummaryPayloadError.noJSONObject
        }
        guard let data = object.data(using: .utf8) else {
            throw SummaryPayloadError.invalidJSON
        }

        let payload: Payload
        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            payload = try decoder.decode(Payload.self, from: data)
        } catch {
            throw SummaryPayloadError.invalidJSON
        }

        return try normalize(payload, fallbackKind: fallbackKind, context: context)
    }

    public static func extractJSONObject(from raw: String) -> String? {
        let characters = Array(raw)
        guard let start = characters.firstIndex(of: "{") else { return nil }

        var depth = 0
        var inString = false
        var escaped = false

        for index in start..<characters.count {
            let character = characters[index]
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
                continue
            }

            if character == "\"" {
                inString = true
            } else if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return String(characters[start...index])
                }
            }
        }

        return nil
    }

    private static func normalize(
        _ payload: Payload,
        fallbackKind: RecordingKind,
        context: SummaryContext
    ) throws -> RecordingSummary {
        let kindValue = payload.kind?.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = kindValue.flatMap(RecordingKind.init(rawValue:)) ?? fallbackKind
        let keyPoints = clean(payload.keyPoints ?? [])
        let title = trimmed(payload.title) ?? ""
        let tldr = trimmed(payload.tldr) ?? ""

        if title.isEmpty && tldr.isEmpty && keyPoints.isEmpty {
            throw SummaryPayloadError.emptySummary
        }

        let actions = (payload.actions ?? []).compactMap { action -> SummaryAction? in
            guard let text = trimmed(action.text) else { return nil }
            let start = sanitizedTime(action.sourceStart)
            let end = sanitizedTime(action.sourceEnd, notBefore: start)
            return SummaryAction(
                text: text,
                owner: normalizedOptional(action.owner),
                due: normalizedOptional(action.due),
                sourceStart: start,
                sourceEnd: end
            )
        }

        let calendarProposals = parseCalendarProposals(
            payload.calendarProposals ?? [],
            context: context
        )

        return RecordingSummary(
            title: title.isEmpty ? "未命名录音" : title,
            tldr: tldr,
            keyPoints: Array(keyPoints.prefix(5)),
            decisions: Array(clean(payload.decisions ?? []).prefix(3)),
            actions: Array(actions.prefix(5)),
            openQuestions: Array(clean(payload.openQuestions ?? []).prefix(3)),
            kind: kind,
            calendarProposals: calendarProposals
        )
    }

    private static func parseCalendarProposals(
        _ values: [Payload.CalendarProposal],
        context: SummaryContext
    ) -> [CalendarEventProposal] {
        let timeZone = TimeZone(identifier: context.timeZoneIdentifier) ?? .current
        let calendar = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return calendar
        }()

        var seen: Set<String> = []
        var proposals: [CalendarEventProposal] = []
        for value in values {
            guard let title = trimmed(value.title), title.count <= 80,
                  let startText = trimmed(value.start),
                  let parsedStart = parseDate(startText, timeZone: timeZone) else {
                continue
            }
            let isAllDay = value.isAllDay ?? false
            let start = isAllDay ? calendar.startOfDay(for: parsedStart) : parsedStart
            guard start >= calendar.startOfDay(for: context.referenceDate) else {
                // Only future/today appointments are useful as new calendar items.
                continue
            }
            let parsedEnd = trimmed(value.end).flatMap {
                parseDate($0, timeZone: timeZone)
            }
            let end: Date
            if isAllDay {
                let explicitEnd = parsedEnd.map { calendar.startOfDay(for: $0) }
                if let explicitEnd, explicitEnd > start {
                    end = explicitEnd
                } else {
                    end = calendar.date(byAdding: .day, value: 1, to: start)
                        ?? start.addingTimeInterval(86_400)
                }
            } else if let parsedEnd, parsedEnd > start {
                end = parsedEnd
            } else {
                end = start.addingTimeInterval(3_600)
            }

            let startSeconds = sanitizedTime(value.sourceStart)
            let endSeconds = sanitizedTime(value.sourceEnd, notBefore: startSeconds)
            let dedupeKey = "\(title)|\(start.timeIntervalSince1970)"
            guard seen.insert(dedupeKey).inserted else { continue }

            proposals.append(CalendarEventProposal(
                title: title,
                start: start,
                end: end,
                isAllDay: isAllDay,
                location: normalizedOptional(value.location),
                notes: normalizedOptional(value.notes),
                sourceStart: startSeconds,
                sourceEnd: endSeconds
            ))
            if proposals.count == 5 { break }
        }
        return proposals
    }

    private static func parseDate(_ raw: String, timeZone: TimeZone) -> Date? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.isLenient = false
        formatter.timeZone = timeZone
        let formats = [
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd'T'HH:mmXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd"
        ]
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) {
                return date
            }
        }
        return nil
    }

    private static func clean(_ values: [String]) -> [String] {
        values.compactMap { trimmed($0) }
    }

    private static func trimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }

    private static func normalizedOptional(_ value: String?) -> String? {
        guard let value = trimmed(value) else { return nil }
        let lowercased = value.lowercased()
        if ["未提及", "未指明", "未知", "无", "none", "null", "n/a", "unknown", "-"].contains(lowercased) {
            return nil
        }
        return value
    }

    private static func sanitizedTime(_ value: Double?, notBefore start: Double? = nil) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        if let start, value < start { return nil }
        return value
    }
}
