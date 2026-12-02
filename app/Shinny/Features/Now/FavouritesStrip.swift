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
        let today = ScheduleLogic.sessions(store.sessions(at: facility.id), on: Day(now))
        let next = store.sessions(at: facility.id).first { $0.end > now }
        VStack(alignment: .leading, spacing: 6) {
            if status == .noLiveStatus || facility.kind.isIndoorLike && status.tone != .open && !today.isEmpty {
                Text(today.isEmpty ? "None today" : "\(today.count) today")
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
        if let next, facility.kind.isIndoorLike || status == .noLiveStatus {
            if next.isInProgress(at: now) { return "on now till \(Format.clock(next.end))" }
            let day = Day(next.start) == Day(now) ? "" : "\(Format.weekday(next.start)) "
            return "next \(day)\(Format.clock(next.start)) \(Format.ampm(next.start))"
        }
        if case .known(let k) = status, let asOf = k.asOf {
            return k.isOld ? "since \(Format.monthDay(asOf))" : "\(facility.cityName) · \(Format.ago(asOf, now: now))"
        }
        return facility.cityName
    }
}
