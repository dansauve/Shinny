import Horizon
import ShinnyKit
import SwiftUI

/// The session on now, or the next one: what the Now tab is for.
struct HeroCard: View {
    @Environment(FeedStore.self) private var store
    let session: Session
    let now: Date

    var body: some View {
        let facility = store.facility(session.facilityId)
        let status = store.status(for: session.facilityId)
        let isNow = session.isInProgress(at: now)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if isNow {
                    NowPill(.now, label: Text("NOW"), size: .flag)
                } else {
                    Text(whenLabel.uppercased())
                        .font(MeetingFlagStyle.font)
                        .foregroundStyle(MeetingFlagStyle.aheadInk)
                        .padding(.horizontal, MeetingFlagStyle.padding)
                        .frame(minHeight: MeetingFlagStyle.height)
                        .background(Capsule().fill(MeetingFlagStyle.aheadFill))
                }
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(ShinnyTokens.color(session.activity))
                        .frame(width: ShinnyTokens.dot, height: ShinnyTokens.dot)
                    Text(session.activity.label)
                }
                .font(.horizon(.caption, weight: .semibold))
                .foregroundStyle(PageInk.secondary)
            }

            Text(session.title)
                .font(.horizon(.title2, weight: .bold))
                .foregroundStyle(PageInk.primary)
                .padding(.top, 10)
            if let facility {
                Text("\(facility.name) · \(facility.cityName)")
                    .font(.horizon(.subheadline))
                    .foregroundStyle(PageInk.secondary)
                    .padding(.top, 2)
            }

            if isNow {
                HStack(spacing: 10) {
                    Text(Format.clock(session.start))
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(PageInk.primary.opacity(RightNowStyle.trackShare))
                            Capsule().fill(ShinnyTokens.color(session.activity))
                                .frame(width: geo.size.width * session.progress(at: now))
                        }
                    }
                    .frame(height: ShinnyTokens.progressHeight)
                    .accessibilityHidden(true)
                    Text(Format.clock(session.end))
                }
                .font(.horizon(.footnote, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(PageInk.primary)
                .padding(.top, 14)
            } else {
                Text(Format.range(session.start, session.end))
                    .font(.horizon(.subheadline, weight: .semibold))
                    .foregroundStyle(PageInk.primary)
                    .padding(.top, 12)
            }

            HStack(spacing: 6) {
                SessionMarks(session: session)
                Text(statusLine(status))
                    .lineLimit(2)
                Spacer(minLength: 0)
                if isNow { Image(systemName: "chevron.right").foregroundStyle(PageInk.quiet) }
            }
            .font(.horizon(.footnote))
            .foregroundStyle(PageInk.secondary)
            .padding(.top, 12)
            .overlay(alignment: .top) { Rule(weight: Rule.hairline) }
            .padding(.top, 12)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: Radius.card + 4).fill(ShinnyTokens.card)
            .shadow(color: ShinnyTokens.cardShadow, radius: 12, y: 4))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(spoken(facility, isNow: isNow)))
        .accessibilityHint("Opens the rink")
    }

    private var whenLabel: String {
        let today = Day(now), day = Day(session.start)
        if day == today { return Format.until(session.start, now: now) }
        if day == today.adding(days: 1) { return "Tomorrow \(Format.clock(session.start))" }
        return "\(Format.weekday(session.start)) \(Format.clock(session.start))"
    }

    private func statusLine(_ status: LiveStatus) -> String {
        switch status {
        case .noLiveStatus: "No live status, check in person"
        case .known: "\(status.label) · \(status.freshnessLine(now: now).lowercasedFirst)"
        }
    }

    private func spoken(_ facility: Facility?, isNow: Bool) -> String {
        let when = isNow ? "On now, until \(Format.time(session.end))" : "\(whenLabel), \(Format.range(session.start, session.end))"
        return "\(session.title) at \(facility?.name ?? "a rink"). \(when)."
    }
}

extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
