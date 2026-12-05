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
                    Text("For Closest to home on the map, by car, measured with Apple Maps. Kept on this phone; Shinny never asks for your location.")
                        .font(.horizon(.footnote)).foregroundStyle(PageInk.secondary)
                }
                Section("About") {
                    LabeledContent("Version", value: Self.version)
                }
            }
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
