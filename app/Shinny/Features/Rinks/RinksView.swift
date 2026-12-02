import Horizon
import ShinnyKit
import SwiftUI

struct RinksView: View {
    @Environment(FeedStore.self) private var store
    @State private var query = ""
    @State private var kind: Kind = .arenas
    @State private var showsSettings = false

    enum Kind: String, CaseIterable { case arenas = "Arenas", outdoor = "Outdoor" }

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content(now: store.now())
        }
        .shinnyPage()
        .navigationTitle("Rinks")
        .refreshable { await store.refresh() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showsSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Settings")
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
    }

    private func content(now: Date) -> some View {
        let list = filtered
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SearchField(text: $query, prompt: Text("Search rinks or cities"), clear: Text("Clear search"))

                Picker("Kind", selection: $kind) {
                    ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.top, 12)

                familyCard.padding(.top, 16)

                ForEach(store.facilitiesByCity(list), id: \.city) { group in
                    ListSectionTitle(title: group.city)
                        .padding(.top, 8)
                    VStack(spacing: 0) {
                        ForEach(Array(group.facilities.enumerated()), id: \.element.id) { index, facility in
                            if index > 0 { Rule(weight: Rule.hairline).padding(.leading, 14) }
                            RinkRow(facility: facility, now: now)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: Radius.card).fill(ShinnyTokens.card))
                    .padding(.top, 6)
                }
                if list.isEmpty && store.feed != nil {
                    EmptyLine(text: "No rink by that name. Try a city?").padding(.top, 16)
                }
            }
            .padding(.horizontal, ShinnyTokens.margin)
            .padding(.bottom, 24)
        }
    }

    private var filtered: [Facility] {
        store.facilities.filter { f in
            (kind == .arenas ? f.kind.isIndoorLike : !f.kind.isIndoorLike)
                && (query.isEmpty || f.name.localizedStandardContains(query) || f.cityName.localizedStandardContains(query))
        }
    }

    @ViewBuilder
    private var familyCard: some View {
        let family = store.familyIds.compactMap { store.facility($0) }
        if !family.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Label("Family favourites", systemImage: "person.2.fill")
                    .font(.horizon(.subheadline, weight: .bold))
                    .foregroundStyle(PageInk.primary)
                Text(family.map(\.name).joined(separator: ", "))
                    .font(.horizon(.footnote))
                    .foregroundStyle(PageInk.secondary)
                Text("Shared with every family phone. Tap a star to hide one here.")
                    .font(.horizon(.caption))
                    .foregroundStyle(PageInk.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: Radius.card).fill(ShinnyTokens.card))
            .accessibilityElement(children: .combine)
        }
    }
}

struct RinkRow: View {
    @Environment(FeedStore.self) private var store
    let facility: Facility
    let now: Date

    var body: some View {
        let status = store.status(for: facility.id)
        let fav = store.isFavourite(facility.id)
        let family = store.isFamilyFavourite(facility.id)
        HStack(spacing: 8) {
            NavigationLink(value: Route.rink(facility.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(facility.name)
                        .font(.horizon(.body, weight: .semibold))
                        .foregroundStyle(PageInk.primary)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        status.pill()
                        Text(sourceLine(status))
                            .font(.horizon(.caption))
                            .foregroundStyle(PageInk.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressDimStyle())

            Button {
                store.toggleFavourite(facility.id)
            } label: {
                Image(systemName: fav ? (family ? "star.circle.fill" : "star.fill") : "star")
                    .font(.horizon(.title3))
                    .foregroundStyle(fav ? PageInk.primary : PageInk.quiet)
                    .frame(width: PillButtonStyle.touchTarget, height: PillButtonStyle.touchTarget)
            }
            .buttonStyle(PressDimStyle())
            .accessibilityLabel(family
                ? (fav ? "Hide family favourite \(facility.name)" : "Show family favourite \(facility.name)")
                : (fav ? "Unstar \(facility.name)" : "Star \(facility.name)"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
    }

    private func sourceLine(_ status: LiveStatus) -> String {
        switch status {
        case .noLiveStatus:
            let count = store.sessions(at: facility.id).count
            return count == 0 ? "Check in person" : "Check in person · \(count) \(count == 1 ? "session" : "sessions")"
        case .known:
            return status.freshnessLine(now: now)
        }
    }
}

#Preview {
    NavigationStack { RinksView().withRoutes() }.environment(FeedStore.preview)
}
