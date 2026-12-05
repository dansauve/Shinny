import Horizon
import ShinnyKit
import SwiftUI

/// Shinny's own values: what only this app draws, built from Horizon's palette where it can be.
/// Everything else comes from Horizon.
enum ShinnyTokens {
    /// Each activity's colour. A dot or a bar beside its name, never alone.
    static func color(_ activity: Activity) -> Color {
        switch activity {
        case .publicSkate: .skyBlue
        case .familyHockey: .coral
        case .shinny: .sea
        case .stickPuck: .seafoam
        case .ringette: ringette
        case .other: .slate
        }
    }

    /// Ringette's violet: Shinny's own, since none of Horizon's named colours is free for an
    /// activity (gold is now, red is late). 3.7:1 or better on the page in either appearance.
    static let ringette = Color(rgb: 0x8C6BD6)

    /// Shinny's accent, the sea: on the tab you're in and the text cursor only.
    static let accent = Accent(
        fill: .sea,
        foreground: Color(light: 0x2E6684, dark: 0x8FCBE6),
        display: Color(light: 0x2E6684, dark: 0x8FCBE6),
        cursor: .sea,
        onDeep: .skyBlue,
        onLens: Color(light: 0x24546D, dark: 0x8FCBE6))

    /// The page under the cards: a cool off-white, the ice.
    static let page = Color(light: 0xF4F7FA, dark: 0x111A1F)
    /// Words and glyphs on a fill of the page's ink (an arena's pill on the map, Home's pin):
    /// white on the near-black, light; the page's own dark on the near-white, dark.
    static let onInk = Color(light: 0xFFFFFF, dark: 0x111A1F)
    /// A card on the page.
    static let card = CardDepth.surface
    /// The hero card's shadow.
    static let cardShadow = Color.black.opacity(0.06)

    /// A session row's activity bar.
    static let barWidth: CGFloat = 4
    /// The hero's progress track.
    static let progressHeight: CGFloat = 6
    /// A favourite's card in the strip.
    static let favouriteWidth: CGFloat = 156
    /// The activity dot beside a name.
    static let dot: CGFloat = 8
    /// The page's side margin.
    static let margin: CGFloat = 20
    /// Between a page's groups (Schedule's days, its filters, its list): the margin, so the
    /// page's rhythm is one number.
    static let groupGap: CGFloat = 20
    /// Between two pieces of one group, like the filters and the notice under them.
    static let relatedGap: CGFloat = 12
}

extension ShinnyTokens {
    /// A notice's ground: a calendar's warm paper, apart from now's gold.
    static let notice = Color(light: 0xF6F1E7, dark: 0x262219)
}

/// `FilterChipRow`'s numbers and inks.
enum FilterChipStyle {
    static let height: CGFloat = 34
    static let padding: CGFloat = 13
    static let spacing: CGFloat = 8
    static let dot: CGFloat = 8
    static let dotGap: CGFloat = 6
    /// The words: the subheadline style, semibold, growing with Dynamic Type.
    static let font = Font.horizon(.subheadline, weight: .semibold)

    /// At rest the field's fill; held, the page's ink at the active chip's share.
    static func fill(_ held: Bool) -> Color { held ? ChipStyle.activeFill(PageInk.primary) : SystemFill.field }
    static func ring(_ held: Bool) -> Color { held ? ChipStyle.activeRing(PageInk.primary) : .clear }

    /// What's picked after a tap on `id`: it alone for a pick of one; for several, it's added or
    /// taken away.
    static func toggled<ID: Hashable>(_ picked: Set<ID>, _ id: ID, _ selection: FilterChipRow<ID>.Selection) -> Set<ID> {
        switch selection {
        case .single: return [id]
        case .multi: return picked.contains(id) ? picked.subtracting([id]) : picked.union([id])
        }
    }
}

/// `StatusPill`'s inks and numbers.
nonisolated enum StatusPillStyle {
    static let height: CGFloat = 22
    static let largeHeight: CGFloat = 26
    static let padding: CGFloat = 9
    static let dot: CGFloat = 7
    static let dotGap: CGFloat = 5
    static let edge: CGFloat = 1
    static let font = Font.horizon(Font.TextStyle.caption, weight: .bold)
    static let largeFont = Font.horizon(.subheadline, weight: .bold)

    /// Open: a deep green over seafoam's tint, 5.6:1 on it.
    static let openFill = Color(light: 0xDDF3EA, dark: 0x183A2E)
    static let openInk = Color(light: 0x1E6E52, dark: 0x7FD9B2)
    /// Fair: an amber, a shade apart from now's gold, so fair ice never reads as now.
    static let fairFill = Color(light: 0xFBEBD6, dark: 0x3A2C17)
    static let fairInk = Color(light: 0x7E4B02, dark: 0xFBA94C)
    static let fairDot = Color(rgb: 0xCC7D0C)
    /// Closed and old: a quiet grey.
    static let greyFill = Color(light: 0xE8EDF0, dark: 0x2A3338)

    static func colors(_ tone: StatusPill.Tone) -> (fill: Color?, dot: Color, ink: Color) {
        switch tone {
        case .open: (openFill, .seafoam, openInk)
        case .fair: (fairFill, fairDot, fairInk)
        case .closed: (greyFill, PageInk.tertiary, PageInk.secondary)
        case .old: (greyFill, PageInk.quiet, PageInk.secondary)
        case .none: (nil, PageInk.quiet, PageInk.secondary)
        }
    }
}
