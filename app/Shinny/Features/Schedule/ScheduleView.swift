import Horizon
import ShinnyKit
import SwiftUI

struct ScheduleView: View {
    @Environment(FeedStore.self) private var store
    /// The day picked; nil is today, so the page follows the clock past midnight.
    @State private var pickedDay: Day?

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content(now: store.now())
        }
        .shinnyPage()
        .tabPage("Schedule")
        .refreshable { await store.refresh() }
    }

    private func content(now: Date) -> some View {
        let today = Day(now)
        let day = pickedDay ?? today
        let sessions = store.scheduleSessions(on: day)
        let notices = store.notices(from: today, to: today.adding(days: 13))
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                weeks(day: day, today: today)
                    .padding(.horizontal, ShinnyTokens.margin)

                FilterChipRow(Activity.filterable.map {
                    FilterChip(id: $0, label: $0.label, dot: ShinnyTokens.color($0))
                }, picked: activitiesBinding, selection: .multi, label: Text("Activities to show"), inset: ShinnyTokens.margin)
                    .padding(.top, ShinnyTokens.groupGap)

                if !notices.isEmpty {
                    NoticeBanner(notices: notices)
                        .padding(.horizontal, ShinnyTokens.margin)
                        .padding(.top, ShinnyTokens.relatedGap)
                }

                VStack(alignment: .leading, spacing: 0) {
                    if store.feed == nil {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                    } else if sessions.isEmpty {
                        EmptyLine(text: emptyText(day: day, today: today))
                    } else {
                        Text(Self.count(sessions))
                            .font(.horizon(.caption))
                            .foregroundStyle(PageInk.secondary)
                    }
                    ForEach(ScheduleLogic.grouped(sessions), id: \.part) { group in
                        ListSectionTitle(title: group.part.rawValue)
                        ForEach(group.sessions) { session in
                            HStack(spacing: 4) {
                                NavigationLink(value: Route.rink(session.facilityId)) {
                                    SessionRow(session: session, showsEnd: true)
                                }
                                .buttonStyle(PressDimStyle())
                                BellButton(session: session)
                            }
                            Rule(weight: Rule.hairline).padding(.leading, 68)
                        }
                    }
                }
                .padding(.horizontal, ShinnyTokens.margin)
                .padding(.top, ShinnyTokens.groupGap)
            }
            .padding(.bottom, 24)
        }
    }

    /// What the day and the picked activities come to, heading the list: "7 sessions at 4 rinks".
    static func count(_ sessions: [Session]) -> String {
        let rinks = Set(sessions.map(\.facilityId)).count
        return "\(sessions.count) \(sessions.count == 1 ? "session" : "sessions") at \(rinks) \(rinks == 1 ? "rink" : "rinks")"
    }

    /// Horizon's weeks, one at a time, under the day's name and ‹ ○ ›. Stepping past the week's
    /// edge turns it.
    private func weeks(day: Day, today: Day) -> some View {
        DayWeeks(
            selected: day.start, today: today.start, calendar: Toronto.calendar, weeks: 1,
            label: Text("Days"),
            dayLabel: { date, isToday in
                Text(isToday ? "Today, \(Format.longDay(date))" : Format.longDay(date))
            },
            pick: { pick(Day($0), today: today) }
        ) {
            DayListHeader(
                name: Text(Format.dayName(day, today: today)),
                date: Text(Format.headerDate(day, isToday: day == today)),
                isToday: day == today,
                line: { name, date in Text("\(name) · \(date)") }
            ) {
                DayStepper(
                    isToday: day == today,
                    previousLabel: Text("Previous day"), todayLabel: Text("Today"), nextLabel: Text("Next day"),
                    previous: { pick(day.adding(days: -1), today: today) },
                    today: { pickedDay = nil },
                    next: { pick(day.adding(days: 1), today: today) })
            }
        }
    }

    private func pick(_ day: Day, today: Day) {
        pickedDay = day == today ? nil : day
    }

    private func emptyText(day: Day, today: Day) -> String {
        if store.scheduleActivities.isEmpty { return "Pick an activity to see its sessions." }
        if day < today { return "That day has passed." }
        if let last = ScheduleLogic.lastDay(store.feed?.sessions ?? []), day > last {
            return "The city hasn't posted that far ahead."
        }
        return "Nothing matches that day. Try another activity?"
    }

    private var activitiesBinding: Binding<Set<Activity>> {
        Binding(get: { store.scheduleActivities }, set: { store.scheduleActivities = $0 })
    }
}

#Preview {
    NavigationStack { ScheduleView() }.environment(FeedStore.preview)
}
