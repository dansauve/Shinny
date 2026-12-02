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
            Tab("Map", systemImage: "map") {
                NavigationStack { MapScreen().withRoutes() }
            }
            Tab("Rinks", systemImage: "sportscourt") {
                NavigationStack { RinksView().withRoutes() }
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
}

#Preview {
    RootTabs().environment(FeedStore.preview).horizonAccent(ShinnyTokens.accent)
}
