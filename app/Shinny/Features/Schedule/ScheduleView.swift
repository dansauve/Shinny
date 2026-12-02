import Horizon
import ShinnyKit
import SwiftUI

struct ScheduleView: View {
    @Environment(FeedStore.self) private var store
    @State private var pickedDay: String = ""

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content(now: store.now())
        }
        .shinnyPage()
        .navigationTitle("Schedule")
        .refreshable { await store.refresh() }
    }

    private func content(now: Date) -> some View {
        let days = ScheduleLogic.days(from: now)
        let day = days.first { $0.description == pickedDay } ?? days[0]
        let sessions = store.scheduleSessions(on: day)
        let rinks = Set(sessions.map(\.facilityId)).count
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(sessions.count) sessions · \(rinks) rinks".uppercased())
                    .font(.horizon(.caption, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(PageInk.secondary)
                    .padding(.horizontal, ShinnyTokens.margin)

                DayStrip(days.map { strip($0, today: days[0]) },
                         picked: Binding(get: { day.description }, set: { pickedDay = $0 }))
                    .padding(.horizontal, ShinnyTokens.margin)
                    .padding(.top, 12)

                FilterChipRow(Activity.filterable.map {
                    FilterChip(id: $0, label: $0.label, dot: ShinnyTokens.color($0))
                }, picked: activitiesBinding, selection: .multi, label: Text("Activities to show"), inset: ShinnyTokens.margin)
                    .padding(.top, 8)

                NoticeBanner(notices: store.notices(from: days[0], to: days[0].adding(days: 13)))
                    .padding(.horizontal, ShinnyTokens.margin)
                    .padding(.top, 8)

                VStack(alignment: .leading, spacing: 0) {
                    if store.feed == nil {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                    } else if sessions.isEmpty {
                        EmptyLine(text: store.scheduleActivities.isEmpty
                                  ? "Pick an activity to see its sessions."
                                  : "Nothing matches that day. Try another activity?")
                            .padding(.top, 16)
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
            }
            .padding(.bottom, 24)
        }
    }

    private func strip(_ day: Day, today: Day) -> DayStripDay {
        let date = day.start
        return DayStripDay(
            id: day.description,
            weekday: Format.weekday(date).uppercased(),
            number: "\(day.day)",
            spoken: Format.longDay(date),
            isToday: day == today)
    }

    private var activitiesBinding: Binding<Set<Activity>> {
        Binding(get: { store.scheduleActivities }, set: { store.scheduleActivities = $0 })
    }
}

#Preview {
    NavigationStack { ScheduleView() }.environment(FeedStore.preview)
}
