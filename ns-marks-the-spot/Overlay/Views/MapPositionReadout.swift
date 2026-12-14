import NSDataServices
import SwiftUI
import UIKit

/// Where the map is, and a way to take that with you.
///
/// A port of the web's position readout. It answers the question a field user
/// asks most often — "where am I looking?" — and tapping it puts the pair on
/// the pasteboard, which is how a coordinate gets from this map into a GPS, a
/// message, or somebody's notes.
///
/// The coordinate is the centre of the view, not a fix: it says where the map
/// is pointed, and it is not a reading of where the phone is.
struct MapPositionReadout: View {
    let position: MapPosition
    /// Roughly how large what is on screen is, in the terms a paper map uses.
    /// Approximate, and stated as such: see `DisplayScale`.
    var screenScale: String?

    @State private var hasCopied = false
    @State private var isShowingScaleCaveat = false

    var body: some View {
        // One pane for the two readings, side by side so that each is its own
        // 44-point target without the pair taking two rows of map. Stacked
        // only where the screen or the text size leaves no room for that.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                coordinate
                if let screenScale {
                    scale(screenScale, wraps: true)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(MapChrome.divider)
                                .frame(width: 1)
                                .allowsHitTesting(false)
                        }
                }
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 0) {
                coordinate
                if let screenScale {
                    scale(screenScale, wraps: false)
                }
            }
        }
        .foregroundStyle(MapChrome.ink)
        .mapChromeSurface(cornerRadius: 12)
        // Two seconds, as on the web, then back to the coordinate. The
        // confirmation replaces the readout rather than sitting beside it, so
        // it cannot be left standing over a position that has since moved.
        .task(id: hasCopied) {
            guard hasCopied else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            hasCopied = false
        }
        // A move puts the readout back to reading: "Copied" over a coordinate
        // that is no longer the one on the pasteboard would be a lie.
        .onChange(of: position) { _, _ in
            hasCopied = false
        }
    }

    private func scale(_ text: String, wraps: Bool) -> some View {
        Button {
            isShowingScaleCaveat = true
        } label: {
            Text(wraps ? Self.onTwoLines(text) : text)
                .font(.caption.monospacedDigit())
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 10)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
        .accessibilityHint("How accurate this is")
        .accessibilityIdentifier("map-scale-readout")
        .popover(isPresented: $isShowingScaleCaveat) {
            Text(DisplayScale.caveat)
                .font(.footnote)
                .padding()
                .frame(maxWidth: 280)
                .presentationCompactAdaptation(.popover)
        }
    }

    /// The words on one line and the ratio on the next, so that the break
    /// never falls inside the number.
    static func onTwoLines(_ scale: String) -> String {
        guard let gap = scale.lastIndex(of: " ") else { return scale }
        return scale[..<gap] + "\n" + scale[scale.index(after: gap)...]
    }

    private var coordinate: some View {
        Button {
            UIPasteboard.general.string = position.coordinateText
            hasCopied = true
        } label: {
            // The coordinate keeps its place while the confirmation stands
            // over it, so the pane does not shrink and grow around the tap.
            Text(position.readoutText)
                .opacity(hasCopied ? 0 : 1)
                .overlay(alignment: .leading) {
                    if hasCopied { Text("Copied") }
                }
                .font(.caption.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 10)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Copy Map Centre Coordinates")
        .accessibilityValue(position.readoutText)
        .accessibilityIdentifier("map-position-readout")
    }
}
