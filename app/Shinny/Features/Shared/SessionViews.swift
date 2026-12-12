import Horizon
import ShinnyKit
import SwiftUI

/// A small "PDF" mark: this session was read from a PDF, so check the original if it matters.
/// On the hero card only: a list would wear it on row after row, and the rink's page, a tap
/// away, links the PDF itself.
struct PDFBadge: View {
    var body: some View {
        Text("PDF")
            .font(.horizon(.caption2, weight: .bold))
            .tracking(0.4)
            .foregroundStyle(PageInk.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: Radius.keySmall).strokeBorder(PageInk.quiet, lineWidth: 1))
            .accessibilityLabel("Read from a PDF")
    }
}

/// The marks after a session's place: sign-up, kept from an earlier run. The sign-up mark stands
/// in for the Sign-up button where none shows (it has started, or there's no link).
struct SessionMarks: View {
    let session: Session
    var showsSignUp = true

    var body: some View {
        if session.registration && showsSignUp {
            Label("Sign-up", systemImage: "person.crop.circle.badge.checkmark")
                .labelStyle(.titleAndIcon)
                .font(.horizon(.caption2, weight: .semibold))
                .foregroundStyle(PageInk.secondary)
                .accessibilityLabel("Online sign-up required")
        }
        if session.stale {
            Image(systemName: "clock.arrow.circlepath")
                .font(.horizon(.caption2))
                .foregroundStyle(PageInk.tertiary)
                .accessibilityLabel("From an earlier check, the city site didn't answer")
        }
    }
}

/// Where a session that needs online sign-up sends you, while that still matters: the city's form,
/// or the rink's city page when the feed links none (`Session.signUpLink`).
extension FeedStore {
    func signUpLink(_ session: Session, at now: Date) -> URL? {
        session.signUpLink(fallback: facility(session.facilityId)?.links.cityPage, at: now)
    }
}

/// "Sign-up required ↗", opening the city's sign-up page: a session that needs it can be full
/// before you get there. A row's is `secondary` (a list holds several); the Now card's,
/// its one action, `prominent`.
struct SignUpButton: View {
    let session: Session
    let url: URL
    var emphasis = PillButtonStyle.Emphasis.secondary

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 4) {
                Text("Sign-up required")
                Image(systemName: "arrow.up.right")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            .lineLimit(1)
        }
        .buttonStyle(PillButtonStyle(emphasis, height: PillButtonStyle.Height.touch,
                                     target: PillButtonStyle.touchTarget))
        .fixedSize()
        .accessibilityLabel("Sign up for \(session.title)")
        .accessibilityHint("Sign-up is required. Opens the city's sign-up page.")
    }
}

/// A row's Sign-up button, under its title, outside the row's link to the rink so it takes its
/// own tap. Nothing for a session that needs no sign-up, or once it has started.
struct SessionSignUpLine: View {
    @Environment(FeedStore.self) private var store
    let session: Session
    let now: Date

    var body: some View {
        if let url = store.signUpLink(session, at: now) {
            HStack(spacing: SessionRow.gap) {
                SessionTimes.widest
                    .fixedSize()
                    .frame(height: 0)
                    .hidden()
                Color.clear.frame(width: ShinnyTokens.barWidth, height: 0)
                SignUpButton(session: session, url: url)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
            // The pill's reach (its touch area past its drawing) tucks into the row's padding.
            .padding(.top, -SessionRow.signUpTuck)
            .padding(.bottom, 4)
        }
    }
}

/// A session's activity bar: its activity's colour, or one band per activity, top to bottom,
/// when it counts as more than one ("mini shinny / ringette" is sea over violet). The title says
/// the same in words.
struct ActivityBar: View {
    let activities: [Activity]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(activities, id: \.self) { ShinnyTokens.color($0) }
        }
        .frame(width: ShinnyTokens.barWidth)
        .clipShape(RoundedRectangle(cornerRadius: Radius.bar))
        .accessibilityHidden(true)
    }
}

/// Each activity a session counts as: its dot and its name, "● Shinny ● Ringette".
struct ActivityTags: View {
    let session: Session

    var body: some View {
        HStack(spacing: 10) {
            ForEach(session.activities, id: \.self) { activity in
                HStack(spacing: 6) {
                    Circle().fill(ShinnyTokens.color(activity))
                        .frame(width: ShinnyTokens.dot, height: ShinnyTokens.dot)
                    Text(activity.label)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(session.activitiesLabel))
    }
}

/// A session's times in its row: the start, and under it "to" the end. No AM or PM: a list runs
/// in time order through one day, and VoiceOver still says them (the row's label reads
/// `Format.range`).
struct SessionTimes: View {
    let start: String
    let end: String

    /// The widest times the clock can show. Every row's time column is this wide, whatever its
    /// own times, so the bars and titles stand in one line down the list (Horizon's `DayList`
    /// sizes its column the same way).
    static let widest = SessionTimes(start: "12:00", end: "to 12:00")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: start)
                .font(.horizon(.subheadline, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(PageInk.primary)
            Text(verbatim: end)
                .font(.horizon(.caption))
                .monospacedDigit()
                .foregroundStyle(PageInk.tertiary)
        }
        .lineLimit(1)
    }
}

/// Where a session is, "Beaconsfield Arena · Beaconsfield", with a small star before a favourite's
/// name, so a list's favourite rinks stand out without reading their names. The star is the
/// page's ink (gold is now), and inline, so it grows with the words and wraps with them.
struct RinkPlace: View {
    @Environment(FeedStore.self) private var store
    let facility: Facility

    /// A size under the words, raised to sit in their middle.
    private static let star = Text(Image(systemName: "star.fill"))
        .font(.horizon(.caption2))
        .baselineOffset(1)
        .foregroundStyle(PageInk.primary)

    var body: some View {
        let place = "\(facility.name) · \(facility.cityName)"
        if store.isFavourite(facility.id) {
            Text("\(Self.star) \(place)")
        } else {
            Text(verbatim: place)
        }
    }
}

/// The line under a session row, from where every row's bar stands to the edge. Its inset is the
/// time column's own width, so it holds at every text size.
struct SessionRowRule: View {
    var body: some View {
        HStack(spacing: SessionRow.gap) {
            SessionTimes.widest
                .fixedSize()
                .frame(height: 0)
                .hidden()
                .accessibilityHidden(true)
            Rule(weight: Rule.hairline)
        }
    }
}

/// One session in a list: start time, its activity's bar, title and rink, marks.
struct SessionRow: View {
    /// Between the time column and the bar, and the bar and the title.
    static let gap: CGFloat = 12
    /// How far a Sign-up line rises into the row above it, for 6 points between the place and
    /// the pill.
    static let signUpTuck: CGFloat = 10

    @Environment(FeedStore.self) private var store
    let session: Session
    var showsRink = true
    var showsEnd = false
    /// Given, a session that's over is dimmed, so today's list doesn't read as all ahead.
    var now: Date? = nil

    private var isOver: Bool { now.map { session.end <= $0 } ?? false }
    /// Its list puts a `SessionSignUpLine` under it, given the time.
    private var showsSignUpButton: Bool { now.flatMap { store.signUpLink(session, at: $0) } != nil }

    var body: some View {
        let facility = store.facility(session.facilityId)
        HStack(alignment: .center, spacing: Self.gap) {
            ZStack(alignment: .leading) {
                SessionTimes.widest.hidden()
                SessionTimes(
                    start: Format.clock(session.start),
                    end: showsEnd ? "to \(Format.clock(session.end))" : Format.ampm(session.start))
            }
            .fixedSize(horizontal: true, vertical: false)

            ActivityBar(activities: session.activities)
                .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 2) {
                Text(session.title)
                    .font(.horizon(.subheadline, weight: .semibold))
                    .foregroundStyle(PageInk.primary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if showsRink, let facility {
                        RinkPlace(facility: facility)
                            .lineLimit(1)
                    } else {
                        Text(session.activitiesLabel)
                    }
                    SessionMarks(session: session, showsSignUp: !showsSignUpButton)
                }
                .font(.horizon(.footnote))
                .foregroundStyle(PageInk.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .opacity(isOver ? 0.45 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(spoken(facility)))
    }

    private func spoken(_ facility: Facility?) -> String {
        var parts = ["\(session.title), \(Format.range(session.start, session.end))"]
        if isOver { parts.append("over") }
        if showsRink, let facility {
            parts.append("at \(facility.name)")
            if store.isFavourite(facility.id) { parts.append("a favourite") }
        }
        if session.registration { parts.append("online sign-up required") }
        if session.stale { parts.append("from an earlier check, the city site didn't answer") }
        return parts.joined(separator: ", ")
    }
}

/// What ends a session row: NOW while it's on, a bell before it starts, nothing once it's over
/// (a reminder for it could never fire).
struct SessionRowEnd: View {
    let session: Session
    let now: Date

    var body: some View {
        if session.isInProgress(at: now) {
            NowPill(.now, label: Text("NOW"))
        } else if session.start > now {
            BellButton(session: session)
        }
    }
}

/// Today's sessions with those already over folded under one row at the top, "3 sessions already
/// over ⌄", so what's on and still to come is first and you don't scroll past the morning to find
/// it. A tap opens them, dimmed, in their place above the rest; another folds them back. Any other
/// day (`folds` false) lists them all. `row` draws one session with its rule.
struct FoldedSessions<Row: View>: View {
    let sessions: [Session]
    let now: Date
    var folds = true
    @Binding var showsOver: Bool
    @ViewBuilder let row: (Session) -> Row

    var body: some View {
        let split = folds ? ScheduleLogic.foldOver(sessions, now: now) : (over: [], rest: sessions)
        VStack(alignment: .leading, spacing: 0) {
            if !split.over.isEmpty {
                OverToggle(count: split.over.count, open: $showsOver)
                SessionRowRule()
                if showsOver {
                    ForEach(split.over) { row($0) }
                }
            }
            ForEach(split.rest) { row($0) }
            if split.rest.isEmpty && !split.over.isEmpty {
                EmptyLine(text: "Nothing more today.")
                    .padding(.top, ShinnyTokens.relatedGap)
            }
        }
    }
}

/// The row that folds a day's finished sessions: how many, and a chevron that says which way it
/// goes. Quiet, regular weight in the secondary ink, so it doesn't compete with the sessions to
/// come. Its words stay put open or shut, so the list doesn't jump under your finger.
private struct OverToggle: View {
    let count: Int
    @Binding var open: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let words = "\(count) \(count == 1 ? "session" : "sessions") already over"
        Button {
            withAnimation(reduceMotion ? Motion.fade : Motion.unfold) { open.toggle() }
        } label: {
            HStack(spacing: SessionRow.gap) {
                Text(verbatim: words)
                Spacer(minLength: 0)
                Image(systemName: open ? "chevron.up" : "chevron.down")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            .font(.horizon(.footnote))
            .foregroundStyle(PageInk.secondary)
            .frame(minHeight: PillButtonStyle.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressDimStyle())
        .accessibilityLabel(Text(verbatim: words))
        .accessibilityValue(Text(open ? "Shown" : "Hidden"))
        .accessibilityHint(Text(open ? "Hides them" : "Shows them"))
    }
}

/// A notice across the top of a list: a holiday schedule, a rule.
struct NoticeBanner: View {
    let notices: [Notice]
    var showsFacility = true
    @Environment(FeedStore.self) private var store

    var body: some View {
        if !notices.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(notices, id: \.self) { notice in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "calendar.badge.exclamationmark")
                            .foregroundStyle(PageInk.secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(notice.text)
                                .foregroundStyle(PageInk.primary)
                            if showsFacility, let name = store.facility(notice.facilityId)?.name {
                                Text(name).foregroundStyle(PageInk.secondary).font(.horizon(.caption))
                            }
                        }
                        Spacer(minLength: 0)
                        if let url = notice.url {
                            Link(destination: url) {
                                Image(systemName: "arrow.up.right")
                                    .frame(width: PillButtonStyle.touchTarget, height: 24)
                            }
                            .accessibilityLabel("Open the city's notice")
                        }
                    }
                    .font(.horizon(.footnote))
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: Radius.chip).fill(ShinnyTokens.notice))
        }
    }
}

extension LiveStatus {
    var pillTone: StatusPill.Tone {
        switch tone {
        case .open: .open
        case .fair: .fair
        case .closed: .closed
        case .old: .old
        case .none: .none
        }
    }

    /// The pill for this status. An old status still says what it was, and that it's old.
    func pill(size: StatusPill.Size = .regular) -> StatusPill {
        StatusPill(pillTone, label: Text(tone == .old && self != .noLiveStatus ? "\(label), old" : label), size: size)
    }
}

/// Section titles over a list: the cities on Rinks.
struct ListSectionTitle: View {
    let title: String
    var body: some View {
        Text(title.uppercased())
            .font(.horizon(Font.TextStyle.caption, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(PageInk.tertiary)
            .padding(.top, 14)
            .accessibilityAddTraits(.isHeader)
    }
}
