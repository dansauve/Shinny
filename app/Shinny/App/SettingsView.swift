import Horizon
import ShinnyKit
import SwiftUI

struct SettingsView: View {
    @Environment(FeedStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var notificationsOff = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Feed") {
                    LabeledContent("Source", value: AppEnvironment.feedURL.host() ?? "")
                    if let checked = store.checkedAt {
                        LabeledContent("Last checked", value: Format.ago(checked, now: store.now()))
                    }
                    if let generated = store.feed?.generatedAt {
                        LabeledContent("Feed built", value: "\(Format.monthDay(generated)), \(Format.time(generated))")
                    }
                    if store.isOffline {
                        Label("Showing the copy on this phone", systemImage: "wifi.slash")
                    }
                    Button("Check now") { Task { await store.refresh() } }
                        .disabled(store.isRefreshing)
                }
                Section("Home") {
                    NavigationLink {
                        HomePicker()
                    } label: {
                        LabeledContent("Home", value: store.home == nil ? "Not set" : "Set")
                    }
                    Text("For Closest to home on the map. Kept on this phone; Shinny never asks for your location.")
                        .font(.horizon(.footnote)).foregroundStyle(PageInk.secondary)
                }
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
                        ForEach(planned.prefix(8)) { r in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.title).font(.horizon(.subheadline, weight: .semibold))
                                Text("\(Format.dayPrefix(r.fireDate, now: store.now()).capitalizedFirst)\(Format.clock(r.fireDate)) \(Format.ampm(r.fireDate)) · \(r.body)")
                                    .font(.horizon(.caption)).foregroundStyle(PageInk.secondary)
                            }
                        }
                        if planned.count > 8 { Text("and \(planned.count - 8) more").foregroundStyle(PageInk.secondary) }
                    }
                } header: {
                    Text("Upcoming reminders")
                } footer: {
                    Text("\(store.rules.count) \(store.rules.count == 1 ? "rule" : "rules"). Reminders are rebuilt each time the feed refreshes; iOS keeps the nearest 64.")
                }
                Section("About") {
                    LabeledContent("Version", value: Self.version)
                    Text("Shinny is for our family only: no accounts, no analytics. Your stars sync through your iCloud; your reminders and Home stay on this phone.")
                        .font(.horizon(.footnote)).foregroundStyle(PageInk.secondary)
                }
                Section {
                    Text("Shinny reads one feed built from the cities' own pages and PDFs. Times read from a PDF carry a PDF badge: check the original when it matters.")
                        .font(.horizon(.footnote))
                        .foregroundStyle(PageInk.secondary)
                }
            }
            .task { notificationsOff = await AppEnvironment.reminders.notificationsAreOff() }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }
}
