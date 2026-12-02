import Horizon
import ShinnyKit
import SwiftUI

struct SettingsView: View {
    @Environment(FeedStore.self) private var store
    @Environment(\.dismiss) private var dismiss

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
                Section {
                    Text("Shinny reads one feed built from the cities' own pages and PDFs. Times read from a PDF carry a PDF badge: check the original when it matters.")
                        .font(.horizon(.footnote))
                        .foregroundStyle(PageInk.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
