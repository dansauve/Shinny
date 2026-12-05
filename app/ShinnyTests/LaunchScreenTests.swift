import SwiftUI
import Testing
import UIKit
@testable import Shinny

/// The launch screen is the icon's artwork on the page, as Float's and Daylight's are on theirs: the
/// Info.plist's `UILaunchScreen`, no storyboard. The ground is the page every tab draws on
/// (`ShinnyTokens.page`), so the launch gives way to the app without a flash. The system reads
/// these from the asset catalog, so they're held to the tokens here.
@MainActor
struct LaunchScreenTests {
    private var launch: [String: Any]? {
        Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any]
    }

    @Test func theLaunchIsTheGlyphOnTheGround() throws {
        let launch = try #require(launch)
        #expect(launch["UIColorName"] as? String == "LaunchBackground")
        #expect(launch["UIImageName"] as? String == "LaunchGlyph")
        // Centred on the whole screen, not the safe area, so it sits where the icon's middle is.
        #expect(launch["UIImageRespectsSafeAreaInsets"] as? Bool == false)
        #expect(Bundle.main.object(forInfoDictionaryKey: "UILaunchStoryboardName") == nil)
    }

    /// A launch screen shows its image at the image's own size: 148pt frames the icon's circle.
    @Test func theGlyphIsTheIconsSize() throws {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let glyph = try #require(UIImage(named: "LaunchGlyph", in: .main, compatibleWith: traits))
            #expect(glyph.size == CGSize(width: 148, height: 148))
        }
    }

    @Test func theGroundIsThePage() throws {
        let ground = try #require(UIColor(named: "LaunchBackground", in: .main, compatibleWith: nil))
        #expect(Self.hexes(ground) == Self.hexes(UIColor(ShinnyTokens.page)))
    }

    /// The accent the system uses where SwiftUI's tint doesn't reach is Shinny's own.
    @Test func theSystemAccentIsShinnys() throws {
        let accent = try #require(UIColor(named: "AccentColor", in: .main, compatibleWith: nil))
        #expect(Self.hexes(accent) == Self.hexes(UIColor(ShinnyTokens.accent.foreground)))
    }

    /// The colour in light and in dark, as `#RRGGBB`.
    private static func hexes(_ color: UIColor) -> [String] {
        [UIUserInterfaceStyle.light, .dark].map { style in
            let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
            return "#" + [r, g, b].map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
        }
    }
}
