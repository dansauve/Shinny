import Horizon
import ShinnyKit
import SwiftUI

/// Every reminder that will ring, nearest first. Behind the bell at the top right of each tab.
struct RemindersView: View {
    @Environment(FeedStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var notificationsOff = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    let planned = store.plannedReminders()
                    if notificationsOff && !store.rules.isEmpty {
                        Button {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        } label: {
                            Label("Notifications are off for Shinny, so none of these will ring. Open Settings",
                                  systemImage: "bell.slash")
                                .foregroundStyle(Late.ink)
                        }
                    }
                    if planned.isEmpty {
                        Text("No reminders yet. Tap a bell beside a session.")
                            .foregroundStyle(PageInk.secondary)
                    } else {
                        ForEach(planned) { r in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).font(.horizon(.subheadline, weight: .semibold))
                                Text("\(Format.dayPrefix(r.fireDate, now: store.now()).capitalizedFirst)\(Format.clock(r.fireDate)) \(Format.ampm(r.fireDate)) · \(r.body)")
                                    .font(.horizon(.caption)).foregroundStyle(PageInk.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Upcoming")
                } footer: {
                    if !store.rules.isEmpty {
                        Text("\(store.rules.count) \(store.rules.count == 1 ? "rule" : "rules"). Reminders are rebuilt each time the feed refreshes; iOS keeps the nearest 64.")
                    }
                }
            }
            .task { notificationsOff = await AppEnvironment.reminders.notificationsAreOff() }
            .navigationTitle("Reminders")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
