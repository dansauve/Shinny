import Horizon
import ShinnyKit
import SwiftUI

/// Where a tab's navigation can go.
enum Route: Hashable {
    case rink(String)
}

struct RootTabs: View {
    var body: some View {
        TabView {
            Tab("Now", systemImage: "figure.hockey") {
                NavigationStack { NowView().withRoutes() }
            }
            Tab("Schedule", systemImage: "calendar") {
                NavigationStack { ScheduleView().withRoutes() }
            }
            Tab("Rinks", systemImage: "sportscourt") {
                NavigationStack { RinksView().withRoutes() }
            }
            Tab("Map", systemImage: "map") {
                NavigationStack { MapScreen().withRoutes() }
            }
        }
    }
}

extension View {
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .rink(let id): RinkDetailView(facilityId: id)
            }
        }
    }

    /// The page's ground behind a screen.
    func shinnyPage() -> some View {
        background(ShinnyTokens.page.ignoresSafeArea())
    }

    /// A tab's first page: its name centred in the bar, Settings behind the gear on the left,
    /// where Float and Daylight keep theirs, and Reminders behind the bell on the right.
    func tabPage(_ title: String) -> some View {
        modifier(TabPage(title: title))
    }
}

private struct TabPage: ViewModifier {
    let title: String
    @State private var showsSettings = false
    @State private var showsReminders = false

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showsSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsReminders = true } label: { Image(systemName: "bell") }
                        .accessibilityLabel("Reminders")
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
            .sheet(isPresented: $showsReminders) { RemindersView() }
    }
}

#Preview {
    RootTabs().environment(FeedStore.preview).horizonAccent(ShinnyTokens.accent)
}
