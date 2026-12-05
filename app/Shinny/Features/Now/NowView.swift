import Horizon
import ShinnyKit
import SwiftUI

struct NowView: View {
    @Environment(FeedStore.self) private var store

    var body: some View {
        TimelineView(.everyMinute) { _ in
            content
        }
        .shinnyPage()
        .tabPage("Now")
        .refreshable { await store.refresh() }
    }

    private var content: some View {
        let now = store.now()
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                FeedFreshnessLine(now: now)
                    .padding(.horizontal, ShinnyTokens.margin)

                FilterChipRow(chips, picked: filterBinding, label: Text("Filter by activity"), inset: ShinnyTokens.margin)
                    .padding(.top, 12)

                Group {
                    if let hero = store.hero {
                        NavigationLink(value: Route.rink(hero.facilityId)) {
                            HeroCard(session: hero, now: now)
                        }
                        .buttonStyle(PressDimStyle())
                        .overlay(alignment: .bottomTrailing) {
                            if !hero.isInProgress(at: now) {
                                BellButton(session: hero).padding(.trailing, 28).padding(.bottom, 4)
                            }
                        }
                    } else if store.feed == nil {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                    } else {
                        EmptyLine(text: "Nothing scheduled in the next two weeks. Pick another activity?")
                    }
                }
                .padding(.horizontal, ShinnyTokens.margin)
                .padding(.top, 16)

                if store.hero != nil {
                    alsoOnNow(now: now)
                    laterToday(now: now)
                }

                FavouritesStrip(now: now)
                    .padding(.top, 28)
            }
            .padding(.bottom, 24)
        }
    }

    /// The other sessions running now, so the hero isn't read as the only one.
    @ViewBuilder
    private func alsoOnNow(now: Date) -> some View {
        let others = store.alsoOnNow
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(verbatim: "Also on now")
                    .padding(.bottom, 2)
                ForEach(others) { session in
                    HStack(spacing: 4) {
                        NavigationLink(value: Route.rink(session.facilityId)) {
                            SessionRow(session: session, showsEnd: true, now: now)
                        }
                        .buttonStyle(PressDimStyle())
                        SessionRowEnd(session: session, now: now)
                    }
                    Rule(weight: Rule.hairline).padding(.leading, 68)
                }
            }
            .padding(.horizontal, ShinnyTokens.margin)
            .padding(.top, 24)
        }
    }

    @ViewBuilder
    private func laterToday(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(verbatim: "Later today")
                .padding(.bottom, 2)
            let rest = store.laterToday
            if rest.isEmpty {
                EmptyLine(text: Toronto.hour(now) >= ScheduleLogic.cutoffHour
                          ? "That's it for tonight."
                          : "Nothing else today.")
                    .padding(.top, 6)
            } else {
                ForEach(rest) { session in
                    HStack(spacing: 4) {
                        NavigationLink(value: Route.rink(session.facilityId)) {
                            SessionRow(session: session, showsEnd: true, now: now)
                        }
                        .buttonStyle(PressDimStyle())
                        BellButton(session: session)
                    }
                    Rule(weight: Rule.hairline).padding(.leading, 68)
                }
            }
        }
        .padding(.horizontal, ShinnyTokens.margin)
        .padding(.top, 24)
    }

    private var chips: [FilterChip<String>] {
        [FilterChip(id: "all", label: "All")] + Activity.filterable.map {
            FilterChip(id: $0.rawValue, label: $0.label, dot: ShinnyTokens.color($0))
        }
    }

    private var filterBinding: Binding<Set<String>> {
        Binding(
            get: { [store.nowFilter?.rawValue ?? "all"] },
            set: { store.nowFilter = $0.first.flatMap { Activity(rawValue: $0) } })
    }
}

/// When the feed was last checked, and whether this is the copy on the phone.
struct FeedFreshnessLine: View {
    @Environment(FeedStore.self) private var store
    let now: Date

    var body: some View {
        HStack(spacing: 6) {
            Text(Format.longDay(now).uppercased())
                .font(.horizon(.caption, weight: .semibold))
                .tracking(0.4)
            Spacer()
            if store.isOffline {
                Label("Offline", systemImage: "wifi.slash")
                    .labelStyle(.titleAndIcon)
            }
            if let feed = store.feed {
                // The feed's own age, not the last check: a check can succeed every few minutes
                // while the builds behind it have stopped.
                if FeedAge.isBehind(feed, now: now) {
                    Label(FeedAge.line(feed, now: now), systemImage: "exclamationmark.triangle")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(Late.ink)
                } else {
                    Text(FeedAge.line(feed, now: now))
                }
            }
        }
        .font(.horizon(.caption))
        .foregroundStyle(PageInk.secondary)
        .accessibilityElement(children: .combine)
    }
}

/// A quiet line where a list is empty, in the app's voice.
struct EmptyLine: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.voice(.callout))
            .foregroundStyle(PageInk.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: Radius.tile).fill(ShinnyTokens.card))
    }
}

#Preview {
    NavigationStack { NowView() }.environment(FeedStore.preview)
}
