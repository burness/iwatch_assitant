import EventKit
import Foundation
import WristNoteCore

enum CalendarEventServiceError: Error, LocalizedError {
    case accessDenied
    case noDefaultCalendar
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "没有日历权限。请到 iPhone 设置 → 隐私与安全性 → 日历，允许腕录访问后再试。"
        case .noDefaultCalendar:
            return "没有可用的默认日历。请先在 iPhone 的日历 App 里创建一个日历。"
        case .saveFailed(let message):
            return "日历写入失败：\(message)"
        }
    }
}

/// Only called after the user explicitly confirms a calendar proposal.
@MainActor
final class CalendarEventService {
    private let eventStore = EKEventStore()

    func add(
        proposal: CalendarEventProposal,
        recording: Recording
    ) async throws -> String {
        let granted: Bool
        do {
            granted = try await eventStore.requestFullAccessToEvents()
        } catch {
            throw CalendarEventServiceError.accessDenied
        }
        guard granted else { throw CalendarEventServiceError.accessDenied }
        guard let calendar = eventStore.defaultCalendarForNewEvents else {
            throw CalendarEventServiceError.noDefaultCalendar
        }

        let event = EKEvent(eventStore: eventStore)
        event.calendar = calendar
        event.title = proposal.title
        event.startDate = proposal.start
        event.endDate = proposal.effectiveEnd
        event.isAllDay = proposal.isAllDay
        event.location = proposal.location

        var noteLines: [String] = []
        if let notes = proposal.notes {
            noteLines.append(notes)
        }
        noteLines.append("来源：腕录录音「\(recording.displayTitle)」")
        if let sourceLabel = proposal.sourceLabel {
            noteLines.append("原文位置：\(sourceLabel)")
        }
        event.notes = noteLines.joined(separator: "\n")

        do {
            try eventStore.save(event, span: .thisEvent)
        } catch {
            throw CalendarEventServiceError.saveFailed(error.localizedDescription)
        }
        guard let identifier = event.eventIdentifier else {
            throw CalendarEventServiceError.saveFailed("事件已创建但没有返回标识符。")
        }
        return identifier
    }
}
