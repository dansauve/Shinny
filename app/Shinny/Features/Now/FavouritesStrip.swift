import Horizon
import ShinnyKit
import SwiftUI

/// Favourite rinks, family first: status for outdoor rinks, today's count and next time for arenas.
struct FavouritesStrip: View {
    @Environment(FeedStore.self) private var store
    let now: Date

    var body: some View {
        let ids = store.favouriteIds.filter { store.facility($0) != nil }
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(verbatim: "Favourites") {
                NavigationLink("Edit") { RinksView().withRoutes() }
                    .font(.horizon(.subheadline, weight: .semibold))
            }
            .padding(.horizontal, ShinnyTokens.margin)

            if ids.isEmpty {
                EmptyLine(text: "Star a rink to keep it here.")
                    .padding(.horizontal, ShinnyTokens.margin)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(ids, id: \.self) { id in
                            if let facility = store.facility(id) {
                                NavigationLink(value: Route.rink(id)) {
                                    FavouriteCard(facility: facility, now: now)
                                }
                                .buttonStyle(PressDimStyle())
                            }
                        }
                    }
                    .padding(.horizontal, ShinnyTokens.margin)
                }
            }
        }
    }
}

struct FavouriteCard: View {
    @Environment(FeedStore.self) private var store
    let facility: Facility
    let now: Date

    var body: some View {
        let status = store.status(for: facility.id)
        // The four activities, as on Now: figure skating and the like are on the rink's page.
        let sessions = store.sessions(at: facility.id).filter { $0.activity != .other }
        let today = ScheduleLogic.sessions(sessions, on: Day(now))
        let left = today.filter { $0.end > now }
        let next = sessions.first { $0.end > now }
        // The city's fresh "closed" always shows (the covered rink closes for rain); otherwise an
        // arena shows its day's count, and a place with no status and no schedule says so.
        let showsCount = (status == .noLiveStatus && !sessions.isEmpty)
            || (facility.kind.isIndoorLike && status.tone != .open && status.tone != .closed && !today.isEmpty)
        VStack(alignment: .leading, spacing: 6) {
            if showsCount {
                Text(left.isEmpty ? (today.isEmpty ? "None today" : "None left today") : "\(left.count) today")
                    .font(StatusPillStyle.font)
                    .foregroundStyle(PageInk.secondary)
                    .padding(.horizontal, StatusPillStyle.padding)
                    .frame(minHeight: StatusPillStyle.height)
                    .background(Capsule().fill(MeetingFlagStyle.aheadFill))
            } else {
                status.pill()
            }
            Text(facility.name)
                .font(.horizon(.subheadline, weight: .semibold))
                .foregroundStyle(PageInk.primary)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
            Text(detail(status: status, next: next))
                .font(.horizon(.caption))
                .foregroundStyle(PageInk.secondary)
                .lineLimit(1)
        }
        .padding(12)
        .frame(width: ShinnyTokens.favouriteWidth, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.card).fill(ShinnyTokens.card))
        .accessibilityElement(children: .combine)
    }

    private func detail(status: LiveStatus, next: Session?) -> String {
        if let next, status.tone != .closed, facility.kind.isIndoorLike || status == .noLiveStatus {
            if next.isInProgress(at: now) { return "on now till \(Format.clock(next.end))" }
            return "next \(Format.dayPrefix(next.start, now: now))\(Format.clock(next.start)) \(Format.ampm(next.start))"
        }
        if case .known(let k) = status, let asOf = k.asOf {
            return k.isOld ? "since \(Format.monthDay(asOf))" : "\(facility.cityName) · \(Format.ago(asOf, now: now))"
        }
        return facility.cityName
    }
}
