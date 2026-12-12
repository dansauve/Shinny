import Horizon
import ShinnyKit
import SwiftUI

struct RinksView: View {
    @Environment(FeedStore.self) private var store
    @State private var query = ""

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content(now: store.now())
        }
        .shinnyPage()
        .tabPage("Rinks")
        .refreshable { await store.refresh() }
    }

    private func content(now: Date) -> some View {
        let list = filtered
        // Starred rinks first, one tap away; searching shows only matches.
        let starred = query.isEmpty ? favourites : []
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SearchField(text: $query, prompt: Text("Search rinks or cities"), clear: Text("Clear search"))

                // Favourites stand apart from the cities: a section of their own, its card raised
                // as Now's is, and the cities after it under "All rinks".
                if !starred.isEmpty {
                    SectionHeader(verbatim: "Favourites")
                        .padding(.top, ShinnyTokens.groupGap)
                    RinkCard(facilities: starred, now: now, raised: true)
                        .padding(.top, ShinnyTokens.relatedGap)
                    SectionHeader(verbatim: "All rinks")
                        .padding(.top, ShinnyTokens.groupGap + ShinnyTokens.relatedGap)
                }

                ForEach(store.facilitiesByCity(list), id: \.city) { group in
                    RinkGroup(title: group.city, facilities: group.facilities, now: now)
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
        guard !query.isEmpty else { return store.facilities }
        return store.facilities.filter { f in
            f.name.localizedStandardContains(query) || f.cityName.localizedStandardContains(query)
        }
    }

    /// Starred rinks, arenas and outdoor alike, in the order they were starred.
    private var favourites: [Facility] {
        store.favouriteIds.compactMap { store.facility($0) }
    }
}

/// A city's title over its card of rink rows.
struct RinkGroup: View {
    let title: String
    let facilities: [Facility]
    let now: Date

    var body: some View {
        ListSectionTitle(title: title)
            .padding(.top, 8)
        RinkCard(facilities: facilities, now: now)
            .padding(.top, 6)
    }
}

/// Rink rows on a card, hairlines between them. Raised, with the Now card's shadow, for Favourites.
struct RinkCard: View {
    let facilities: [Facility]
    let now: Date
    var raised = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(facilities.enumerated()), id: \.element.id) { index, facility in
                if index > 0 { Rule(weight: Rule.hairline).padding(.leading, 14) }
                RinkRow(facility: facility, now: now)
            }
        }
        .background(RoundedRectangle(cornerRadius: Radius.card).fill(ShinnyTokens.card)
            .shadow(color: raised ? ShinnyTokens.cardShadow : .clear, radius: 12, y: 4))
    }
}

struct RinkRow: View {
    @Environment(FeedStore.self) private var store
    let facility: Facility
    let now: Date

    var body: some View {
        let status = store.status(for: facility.id)
        let fav = store.isFavourite(facility.id)
        HStack(spacing: 8) {
            NavigationLink(value: Route.rink(facility.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    title
                        .font(.horizon(.subheadline, weight: .semibold))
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
                Image(systemName: fav ? "star.fill" : "star")
                    .font(.horizon(.title3))
                    .foregroundStyle(fav ? PageInk.primary : PageInk.quiet)
                    .frame(width: PillButtonStyle.touchTarget, height: PillButtonStyle.touchTarget)
            }
            .buttonStyle(PressDimStyle())
            .accessibilityLabel(fav ? "Unstar \(facility.name)" : "Star \(facility.name)")
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
    }

    /// The name, after a lodge for an arena or a covered rink: a handful among the parks, so
    /// they're the ones marked. The page's secondary ink, a kind and not a status.
    private var title: Text {
        let name = Text(facility.name)
        guard facility.kind.isIndoorLike else { return name }
        let glyph = Text(Image(systemName: "house.lodge.fill"))
            .foregroundStyle(PageInk.secondary)
            .accessibilityLabel(facility.kind == .covered ? "Covered rink" : "Arena")
        return Text("\(glyph) \(name)")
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
