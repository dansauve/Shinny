import Horizon
import MapKit
import ShinnyKit
import SwiftUI

struct RinkDetailView: View {
    @Environment(FeedStore.self) private var store
    let facilityId: String
    @State private var week = false
    /// Today's sessions that are over, opened from under their fold.
    @State private var showsOver = false

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let now = store.now()
            Group {
                if let facility = store.facility(facilityId) {
                    content(facility, now: now)
                } else {
                    EmptyLine(text: "This rink isn't in the feed any more.").padding()
                }
            }
            .toolbar { toolbar(now: now) }
        }
        .shinnyPage()
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Inside the clock, so "Ask the family" never offers a session that's over.
    @ToolbarContentBuilder
    private func toolbar(now: Date) -> some ToolbarContent {
        if let next = store.sessions(at: facilityId).first(where: { $0.end > now }) {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: ShareText.make(next, facility: store.facility(facilityId))) {
                    Image(systemName: "square.and.arrow.up").foregroundStyle(PageInk.primary)
                }
                .accessibilityLabel("Ask the family about \(next.title), \(Format.weekday(next.start)) \(Format.clock(next.start))")
            }
        }
        ToolbarItem(placement: .primaryAction) {
            let fav = store.isFavourite(facilityId)
            Button {
                store.toggleFavourite(facilityId)
            } label: {
                Image(systemName: fav ? "star.fill" : "star")
                    .foregroundStyle(PageInk.primary)
            }
            .accessibilityLabel(fav ? "Remove from favourites" : "Add to favourites")
        }
    }

    private func content(_ facility: Facility, now: Date) -> some View {
        let status = store.status(for: facility.id)
        let all = store.sessions(at: facility.id).filter { $0.end > now || Day($0.start) == Day(now) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(facility.name)
                    .font(.horizon(.largeTitle, weight: .bold))
                    .foregroundStyle(PageInk.primary)
                    .accessibilityAddTraits(.isHeader)
                Text("\(kindName(facility.kind)) · \(facility.cityName)")
                    .font(.horizon(.subheadline))
                    .foregroundStyle(PageInk.secondary)
                    .padding(.top, 2)

                statusBlock(facility, status: status, now: now)
                    .padding(.top, 12)

                actions(facility)
                    .padding(.top, 16)

                NoticeBanner(notices: store.notices(for: facility.id), showsFacility: false)
                    .padding(.top, 12)

                if !all.isEmpty || facility.kind.isIndoorLike {
                    Picker("View", selection: $week) {
                        Text("Today").tag(false)
                        Text("This week").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 16)

                    if week {
                        weekList(all, facilityId: facility.id, now: now)
                    } else {
                        todayList(all, facilityId: facility.id, now: now)
                    }
                }

                sourcesCard(facility, sessions: all, status: status)
                    .padding(.top, 24)
            }
            .padding(.horizontal, ShinnyTokens.margin)
            .padding(.bottom, 24)
        }
    }

    @ViewBuilder
    private func statusBlock(_ facility: Facility, status: LiveStatus, now: Date) -> some View {
        let site = store.source(statusSourceId(status))?.siteName
        VStack(alignment: .leading, spacing: 6) {
            if status == .noLiveStatus {
                StatusPill(.none, label: Text(status.freshnessLine(now: now)), size: .large)
            } else {
                HStack(spacing: 8) {
                    status.pill(size: .large)
                    Text(status.freshnessLine(now: now, site: site))
                        .font(.horizon(.footnote))
                        .foregroundStyle(PageInk.secondary)
                }
            }
            if case .known(let k) = status, let raw = k.rawLabel, raw != status.label, k.state != .unknown {
                Text(raw)
                    .font(.horizon(.footnote))
                    .foregroundStyle(PageInk.summary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func statusSourceId(_ status: LiveStatus) -> String? {
        if case .known(let k) = status { return k.sourceId }
        return nil
    }

    private func actions(_ facility: Facility) -> some View {
        HStack(spacing: 8) {
            if let lat = facility.lat, let lng = facility.lng {
                Button {
                    let item = MKMapItem(location: CLLocation(latitude: lat, longitude: lng), address: nil)
                    item.name = facility.name
                    item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
                } label: {
                    Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                        .frame(maxWidth: .infinity)
                }
            }
            if let rules = facility.links.rules.first {
                Link(destination: rules) {
                    Label("Rules", systemImage: "doc.text").frame(maxWidth: .infinity)
                }
            }
            if let page = facility.links.cityPage {
                Link(destination: page) {
                    Label("City page", systemImage: "safari").frame(maxWidth: .infinity)
                }
            }
        }
        .buttonStyle(PillButtonStyle(.standard, height: PillButtonStyle.Height.large, padding: 10, shape: .compact))
        .labelStyle(.titleAndIcon)
    }

    @ViewBuilder
    private func todayList(_ sessions: [Session], facilityId: String, now: Date) -> some View {
        let today = ScheduleLogic.sessions(sessions, on: Day(now))
        if today.isEmpty {
            EmptyLine(text: store.isPosted(Day(now), at: facilityId)
                      ? "Nothing here today." : "No schedule posted for today.")
                .padding(.top, 12)
        } else {
            FoldedSessions(sessions: today, now: now, showsOver: $showsOver) { session in
                HStack {
                    SessionRow(session: session, showsRink: false, showsEnd: true, now: now)
                    SessionRowEnd(session: session, now: now)
                }
                SessionSignUpLine(session: session, now: now)
                SessionRowRule()
            }
            .padding(.top, 8)
        }
    }

    private func weekList(_ sessions: [Session], facilityId: String, now: Date) -> some View {
        let days = ScheduleLogic.days(from: now)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(days, id: \.self) { day in
                let list = ScheduleLogic.sessions(sessions, on: day)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(Format.weekday(day.start)) \(day.day)")
                        .font(.horizon(.subheadline, weight: .semibold))
                        .foregroundStyle(day == days[0] ? TodayInk.text : PageInk.primary)
                        .frame(width: 64, alignment: .leading)
                    Text(list.isEmpty
                         ? (store.isPosted(day, at: facilityId) ? "Nothing" : "Not posted yet")
                         : list.map(Self.weekEntry).joined(separator: " · "))
                        .font(.horizon(.footnote))
                        .foregroundStyle(PageInk.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 9)
                .accessibilityElement(children: .combine)
                Rule(weight: Rule.hairline)
            }
        }
        .padding(.top, 8)
    }

    /// "6:00 PM public skate"; a session filed as other goes by its title ("figure skating"), and
    /// one that needs online sign-up says so ("11:30 AM shinny (sign-up)").
    static func weekEntry(_ s: Session) -> String {
        let what = s.activity == .other ? s.title : s.activity.label
        let signUp = s.registration ? " (sign-up)" : ""
        return "\(Format.clock(s.start)) \(Format.ampm(s.start)) \(what.lowercased())\(signUp)"
    }

    /// Where this rink's schedule and status come from, each linking to the original.
    @ViewBuilder
    private func sourcesCard(_ facility: Facility, sessions: [Session], status: LiveStatus) -> some View {
        var ids = Set(sessions.compactMap(\.sourceId))
        let _ = statusSourceId(status).map { ids.insert($0) }
        let sources = ids.compactMap { store.source($0) }.sorted { $0.id < $1.id }
        if !sources.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Where this comes from")
                    .font(.horizon(.subheadline, weight: .bold))
                    .foregroundStyle(PageInk.primary)
                VStack(spacing: 0) {
                    ForEach(Array(sources.enumerated()), id: \.element.id) { index, source in
                        if index > 0 { Rule(weight: Rule.hairline) }
                        SourceRow(source: source, count: sessions.filter { $0.sourceId == source.id }.count)
                    }
                }
                .background(RoundedRectangle(cornerRadius: Radius.card).fill(ShinnyTokens.card))
            }
        }
    }

    private func kindName(_ kind: FacilityKind) -> String {
        switch kind {
        case .arena: "Arena"
        case .covered: "Refrigerated covered rink"
        case .outdoor: "Outdoor rink"
        case .unknown: "Rink"
        }
    }
}

struct SourceRow: View {
    let source: Source
    let count: Int

    var body: some View {
        let content = HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(PageInk.secondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.horizon(.subheadline, weight: .semibold))
                    .foregroundStyle(PageInk.primary)
                Text(detail)
                    .font(.horizon(.caption))
                    .foregroundStyle(source.ok ? PageInk.secondary : Late.ink)
            }
            Spacer(minLength: 0)
            if source.url != nil {
                Image(systemName: "arrow.up.right").foregroundStyle(PageInk.quiet).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())

        if let url = source.url {
            Link(destination: url) { content }
                .buttonStyle(PressDimStyle())
                .accessibilityHint("Opens the original")
        } else {
            content
        }
    }

    private var icon: String {
        switch source.kind {
        case .pdfSchedule: "doc.richtext"
        case .htmlStatus: "dot.radiowaves.left.and.right"
        case .rule: "text.book.closed"
        default: "globe"
        }
    }

    private var title: String {
        let site = source.siteName ?? "City site"
        switch source.kind {
        case .pdfSchedule: return "Schedule PDF, \(site)"
        case .htmlSchedule: return "Schedule page, \(site)"
        case .htmlStatus: return "Conditions page, \(site)"
        case .rule: return "City text, entered by hand"
        case .unknown: return site
        }
    }

    private var detail: String {
        var parts: [String] = []
        if let from = source.validFrom, let to = source.validTo {
            parts.append("\(Format.monthDay(from.start)) to \(Format.monthDay(to.start))")
        }
        if count > 0 { parts.append(count == 1 ? "1 session" : "\(count) sessions") }
        if let read = source.lastSuccessAt { parts.append("read \(Format.monthDay(read))") }
        if !source.ok { parts.append("last check failed") }
        return parts.joined(separator: " · ")
    }
}

#Preview {
    NavigationStack { RinkDetailView(facilityId: "dorval-covered-rink") }.environment(FeedStore.preview)
}
