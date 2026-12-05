import Horizon
import ShinnyKit
import SwiftUI

/// Remind me, add to Calendar, ask the family: everything about one session you might go to.
struct ReminderSheet: View {
    @Environment(FeedStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let session: Session

    @State private var lead: LeadTime = .min30
    @State private var weekly = true
    @State private var notifyIfCancelled = true
    @State private var calendarNote: String?
    @State private var permissionDenied = false

    var body: some View {
        let facility = store.facility(session.facilityId)
        let existing = store.rule(for: session)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(facility)

                Text("Remind me")
                    .font(.horizon(.headline))
                    .foregroundStyle(PageInk.primary)
                    .padding(.top, 20)
                FilterChipRow(LeadTime.allCases.map { FilterChip(id: $0, label: $0.label) },
                              picked: Binding(get: { [lead] }, set: { lead = $0.first ?? .min30 }),
                              label: Text("When to remind"))
                    .padding(.top, 4)

                VStack(spacing: 0) {
                    toggleRow("Every \(WeeklySlot(session).weekdayName)",
                              detail: "Whenever this slot is on \(facility?.cityName ?? "the city")'s schedule", isOn: $weekly)
                    Rule(weight: Rule.hairline).padding(.leading, 14)
                    toggleRow("Tell me if it's cancelled",
                              detail: "Shinny checks the city's schedule each time it refreshes", isOn: $notifyIfCancelled)
                }
                .background(RoundedRectangle(cornerRadius: Radius.card).fill(ShinnyTokens.card))
                .padding(.top, 14)

                HStack(spacing: 8) {
                    Button {
                        Task { await addToCalendar(facility) }
                    } label: {
                        Label("Add to Calendar", systemImage: "calendar.badge.plus").frame(maxWidth: .infinity)
                    }
                    ShareLink(item: ShareText.make(session, facility: facility)) {
                        Label("Ask the family", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(PillButtonStyle(.standard, height: PillButtonStyle.Height.large, padding: 10, shape: .compact))
                .labelStyle(.titleAndIcon)
                .padding(.top, 14)

                if let calendarNote {
                    Text(calendarNote)
                        .font(.horizon(.footnote))
                        .foregroundStyle(PageInk.secondary)
                        .padding(.top, 8)
                }
                if permissionDenied {
                    Button("Notifications are off for Shinny. Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(InlineButtonStyle(.small))
                    .padding(.top, 8)
                }

                Button {
                    Task { await save() }
                } label: {
                    Label(callToAction, systemImage: "bell.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(PillButtonStyle(.prominent, height: PillButtonStyle.Height.large))
                .disabled(!weekly && session.start.addingTimeInterval(-lead.seconds) <= store.now())
                .padding(.top, 20)

                if existing != nil {
                    Button("Stop reminding me") {
                        store.removeReminder(for: session)
                        dismiss()
                    }
                    .buttonStyle(PillButtonStyle(.bare, height: PillButtonStyle.Height.large))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                }
            }
            .padding(ShinnyTokens.margin)
        }
        .background(ShinnyTokens.page.ignoresSafeArea())
        .task { if await AppEnvironment.reminders.notificationsAreOff() { permissionDenied = true } }
        .onAppear {
            if let existing {
                lead = existing.lead
                weekly = existing.isWeekly
                notifyIfCancelled = existing.notifyIfCancelled
            }
        }
    }

    private func header(_ facility: Facility?) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                ActivityTags(session: session)
                .font(.horizon(Font.TextStyle.caption, weight: .semibold))
                .foregroundStyle(PageInk.secondary)
                Text(session.title)
                    .font(.horizon(.title2, weight: .bold))
                    .foregroundStyle(PageInk.primary)
                Text("\(facility?.name ?? "") · \(Format.weekday(session.start)), \(Format.monthDay(session.start)) · \(Format.range(session.start, session.end))")
                    .font(.horizon(.subheadline))
                    .foregroundStyle(PageInk.secondary)
                if session.stale {
                    Label("From an earlier check: the city site didn't answer", systemImage: "clock.arrow.circlepath")
                        .font(.horizon(.footnote))
                        .foregroundStyle(PageInk.tertiary)
                }
            }
            Spacer()
            Button { dismiss() } label: { Image(systemName: "xmark").frame(width: PillButtonStyle.Height.large, height: PillButtonStyle.Height.large) }
                .buttonStyle(PillButtonStyle(.standard, height: PillButtonStyle.Height.large, padding: 0))
                .accessibilityLabel("Close")
        }
    }

    private func toggleRow(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.horizon(.subheadline, weight: .semibold)).foregroundStyle(PageInk.primary)
                Text(detail).font(.horizon(.caption)).foregroundStyle(PageInk.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// "Remind me Saturdays at 10:00 AM", "Remind me at 10:15 AM".
    private var callToAction: String {
        let fire = session.start.addingTimeInterval(-lead.seconds)
        let when = "at \(Format.clock(fire)) \(Format.ampm(fire))"
        return weekly ? "Remind me \(WeeklySlot(session).weekdayName)s \(when)" : "Remind me \(when)"
    }

    private func save() async {
        let allowed = await AppEnvironment.reminders.requestPermission()
        store.setReminder(for: session, lead: lead, weekly: weekly, notifyIfCancelled: notifyIfCancelled)
        if allowed { dismiss() } else { permissionDenied = true }
    }

    private func addToCalendar(_ facility: Facility?) async {
        switch await CalendarService.add(session, facility: facility, source: store.source(session.sourceId)) {
        case .added: calendarNote = "Added to your calendar."
        case .denied: calendarNote = "Shinny can't add to Calendar. Allow it in Settings, Privacy, Calendars."
        case .failed(let why): calendarNote = "Couldn't add it: \(why)"
        }
    }
}

/// The bell beside a session: filled when a reminder covers it. Opens the reminder sheet.
struct BellButton: View {
    @Environment(FeedStore.self) private var store
    let session: Session
    @State private var showsSheet = false

    var body: some View {
        let on = store.isReminded(session)
        Button {
            showsSheet = true
        } label: {
            Image(systemName: on ? "bell.fill" : "bell")
                .font(.horizon(.body))
                .foregroundStyle(on ? PageInk.primary : PageInk.secondary)
                .frame(width: PillButtonStyle.touchTarget, height: PillButtonStyle.touchTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressDimStyle())
        .accessibilityLabel(on ? "Reminder set for \(session.title), edit" : "Remind me about \(session.title)")
        .sheet(isPresented: $showsSheet) {
            ReminderSheet(session: session)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }
}
