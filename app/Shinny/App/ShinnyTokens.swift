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
        case .other: .slate
        }
    }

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
}

extension ShinnyTokens {
    /// A notice's ground: a calendar's warm paper, apart from now's gold.
    static let notice = Color(light: 0xF6F1E7, dark: 0x262219)
}
