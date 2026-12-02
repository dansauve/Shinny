import EventKit
import Foundation
import ShinnyKit

/// Adds one session to the person's calendar, with write-only access: Shinny never reads it.
@MainActor
enum CalendarService {
    enum Outcome: Equatable { case added, denied, failed(String) }

    static func add(_ session: Session, facility: Facility?, source: Source?) async -> Outcome {
        let store = EKEventStore()
        do {
            guard try await store.requestWriteOnlyAccessToEvents() else { return .denied }
        } catch {
            return .failed(error.localizedDescription)
        }
        let event = EKEvent(eventStore: store)
        event.title = session.title
        event.startDate = session.start
        event.endDate = session.end
        event.timeZone = Toronto.timeZone
        event.location = [facility?.name, facility?.address].compactMap { $0 }.joined(separator: ", ")
        event.url = facility?.links.cityPage
        var notes = ["Added from Shinny."]
        if let url = source?.url { notes.append("Schedule: \(url.absoluteString)") }
        if session.registration { notes.append("Online sign-up required.") }
        event.notes = notes.joined(separator: "\n")
        event.calendar = store.defaultCalendarForNewEvents
        do {
            try store.save(event, span: .thisEvent)
            return .added
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
