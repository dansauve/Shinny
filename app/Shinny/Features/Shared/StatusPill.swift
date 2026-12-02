import Horizon
import SwiftUI

/// How a place is right now, in words after a dot: "Open", "Good ice", "Closed", "Not updated".
/// Its tone is what the words mean, and the words always say it, so colour is never alone:
///
/// | Tone | Fill | Dot | Words |
/// |---|---|---|---|
/// | `open` | `StatusPillStyle.openFill` | `seafoam`, all's well | `openInk` |
/// | `fair` | `fairFill` | `fairDot`, an amber apart from now's gold | `fairInk` |
/// | `closed` | `greyFill` | `PageInk.tertiary` | `PageInk.secondary` |
/// | `old` | `greyFill` | `PageInk.quiet` | `PageInk.secondary`: anything too old to trust |
/// | `none` | none, a 1pt `PageLine.edge` | `PageInk.quiet` | `PageInk.secondary`: nothing to say |
///
/// It's 22pt tall (`regular`) or 26pt (`large`, a place's own page), its words bold, `caption` or
/// `subheadline`, growing with Dynamic Type. It says a place's state, never a time: where a
/// meeting is, is `MeetingStatusPill`, and now is `NowPill`.
struct StatusPill: View {
    enum Tone: Sendable, Equatable, CaseIterable {
        case open, fair, closed, old, none
    }

    enum Size: Sendable {
        case regular, large
    }

    var tone: Tone
    var label: Text
    var size: Size

    init(_ tone: Tone, label: Text, size: Size = .regular) {
        self.tone = tone
        self.label = label
        self.size = size
    }

    var body: some View {
        let c = StatusPillStyle.colors(tone)
        HStack(spacing: StatusPillStyle.dotGap) {
            Circle().fill(c.dot).frame(width: StatusPillStyle.dot, height: StatusPillStyle.dot)
            label
                .font(size == .large ? StatusPillStyle.largeFont : StatusPillStyle.font)
                .foregroundStyle(c.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, StatusPillStyle.padding)
        .frame(minHeight: size == .large ? StatusPillStyle.largeHeight : StatusPillStyle.height)
        .background(Capsule().fill(c.fill ?? .clear))
        .overlay {
            if c.fill == nil { Capsule().strokeBorder(PageLine.edge, lineWidth: StatusPillStyle.edge) }
        }
        .fixedSize()
    }
}

