import SwiftUI
import UIKit

/// The colours of everything drawn over the map: one solid pane, one ink and
/// one blue, in a light and a dark set.
///
/// Solid, where this used to be Liquid Glass and before that a material. The
/// ground here is not a photograph to let through. It is an 1880s geology
/// sheet in orange and olive, aerial imagery, or a pale atlas, and a pane that
/// takes its colour from what is under it disappears into exactly the maps
/// this app exists to show, in bright sun first.
///
/// Every colour is fixed for both appearances rather than borrowed from the
/// system, because the pane no longer adapts to the map: text on it must be
/// readable against the pane alone.
///
/// Off the main actor, and it has to be: SwiftUI resolves a dynamic colour on
/// its own render thread while it animates, and a provider isolated to the
/// main actor traps there. That took the app down on the first panel opened.
nonisolated enum MapChrome {
    /// The pane.
    static let paper = dynamic(light: 0xFFFFFF, dark: 0x10263A)
    /// Text on the pane. At least 12:1 on it in both appearances.
    static let ink = dynamic(light: 0x123454, dark: 0xEAF2F9)
    /// Placeholder and second-line text. Still above 7:1: grey that could not
    /// be read outdoors is what this replaced.
    static let quietInk = dynamic(light: 0x344B62, dark: 0xC2D3E2)
    /// Control glyphs on the pane.
    static let glyph = dynamic(light: 0x0A55AE, dark: 0x8CC4FF)
    /// A filled control: Current Location always, any other while it is on.
    /// White on it is above 4.5:1 in both appearances.
    static let accent = dynamic(light: 0x005ECA, dark: 0x1B6FDB)
    /// Recording.
    static let record = dynamic(light: 0xCF1830, dark: 0xFF7A86)
    /// Historical tax-sale records, which are not current offerings.
    static let historical = dynamic(light: 0x8A35B5, dark: 0xD9A6F5)
    /// Between two controls in one group.
    static let divider = dynamic(light: 0xCCD7DF, dark: 0x35506A)
    /// The pane's own edge, which is what separates white from a pale atlas
    /// and navy from a dark one.
    static let edge = dynamic(light: 0xA9B8C4, dark: 0x5B7690)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { @Sendable traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

/// The pane a control or a card floating over the map is drawn on.
///
/// Every panel, callout and readout the app draws over MapKit shares this one
/// treatment, named once so that the buttons, the readouts and the cards that
/// open beside them cannot drift into two different apps.
private struct MapChromeSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    var fill: Color

    func body(content: Content) -> some View {
        content
            .clipShape(shape)
            .background(
                // The shadow belongs to the pane rather than to the view, so
                // the text and glyphs on it do not cast one of their own.
                fill.shadow(.drop(color: .black.opacity(0.22), radius: 4, x: 0, y: 2)),
                in: shape
            )
            .overlay {
                shape
                    .strokeBorder(MapChrome.edge, lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    /// Draws this view as a solid card over the map. See `MapChrome`.
    func mapChromeSurface(cornerRadius: CGFloat = 16) -> some View {
        mapChromeSurface(in: .rect(cornerRadius: cornerRadius))
    }

    func mapChromeSurface(
        in shape: some InsettableShape, fill: Color = MapChrome.paper
    ) -> some View {
        modifier(MapChromeSurface(shape: shape, fill: fill))
    }
}
