import MapCatalog
import SwiftUI

/// Who the map is currently borrowing from, under the map.
///
/// One line collapsed, because the disclaimers run two sentences each and a
/// strip that covered a third of a phone would be the first thing a reader
/// learned to ignore. Tapping opens the rest in place: the full statement for
/// every source drawn, and its licence where there is one to read.
struct MapAttributionStrip: View {
    let descriptors: [LayerDescriptor]
    /// Which ground the layers are drawn over, because the OpenStreetMap base
    /// carries a credit of its own that must show whenever its tiles do.
    let baseMap: MapBaseType
    /// Whether the Atlas ground's tiles are failing, so Apple's map is what
    /// shows where they are missing.
    var customCredit: String? = nil
    var groundFailing: Bool = false
    /// Somewhere to send a reader who wants the whole catalogue rather than
    /// what happens to be switched on.
    let onOpenSources: () -> Void

    @State private var isExpanded = false
    /// A bundled licence the reader tapped, presented in-app: its URL is a
    /// file URL, which `Link` renders as a control that does nothing on iOS.
    @State private var bundledLicence: PresentedBundledLicence?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var credits: [ActiveAttribution.Credit] {
        let custom = customCredit.map {
            ActiveAttribution.Credit(provider: $0, copyright: nil, disclaimer: "User-supplied custom base map.",
                                     licenseTitle: nil, licenseURL: nil)
        }
        return [custom].compactMap { $0 } + ActiveAttribution.credits(for: descriptors, baseMap: baseMap)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if groundFailing, baseMap.isAtlas {
                Label(ActiveAttribution.atlasFailingNotice, systemImage: "exclamationmark.triangle")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("map-attribution-ground-failing")
            }

            Button {
                withAnimation(.snappy(duration: 0.2).unlessReduced(reduceMotion)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    // Two reductions were one too many. This line carries the
                    // OpenStreetMap credit its tile policy requires and the
                    // boundaries caveat, over a moving map: it is required
                    // text and a limit on what the map may be taken to mean,
                    // and it was the smallest and the faintest thing on the
                    // screen at once.
                    Text(ActiveAttribution.summary(for: credits))
                        .font(.footnote)
                        .foregroundStyle(MapChrome.ink)
                        // Two lines collapsed, not one: the line carries both
                        // the OpenStreetMap credit its tile policy requires
                        // and the boundaries caveat, and at one line it never
                        // rendered whole on any phone width.
                        //
                        // As many as it takes at an accessibility size, where
                        // two lines end before the caveat does.
                        .lineLimit(isExpanded || typeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.leading)

                    if !credits.isEmpty {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(MapChrome.ink)
                    }
                }
                // The whole strip is the control, not only the words in it.
                // Collapsed, this line is the way into every licence the map
                // is relying on, and the gap beside the chevron used to
                // swallow the tap that went for it.
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                // Collapsed, the line is capped so that the whole of it fits
                // over a map that is still worth looking at. Opening the strip
                // gives the reader their own size back.
                .dynamicTypeSize(...(isExpanded ? .accessibility5 : .accessibility1))
            }
            .buttonStyle(.plain)
            .disabled(credits.isEmpty)
            .accessibilityIdentifier("map-attribution")
            .accessibilityHint(credits.isEmpty ? "" : "Shows the full source statements")

            if isExpanded {
                ForEach(credits) { credit in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(credit.copyright ?? credit.provider)
                            .font(.footnote.weight(.semibold))

                        // The licence's own words. A condition of drawing the
                        // data is not a footnote to the source name above it.
                        Text(credit.disclaimer)
                            .font(.footnote)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)

                        // The route to a licence's own words is a required
                        // path, not decorative text, and it was an
                        // eleven-point line with no target around it.
                        if let title = credit.licenseTitle, let url = credit.licenseURL {
                            if url.isFileURL {
                                Button {
                                    bundledLicence = PresentedBundledLicence(title: title, url: url)
                                } label: {
                                    Text(title)
                                        .font(.footnote)
                                        .frame(minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                            } else {
                                Link(destination: url) {
                                    Text(title)
                                        .font(.footnote)
                                        .frame(minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                            }
                        }
                    }
                }

                Button(action: onOpenSources) {
                    Text("All sources")
                        .font(.footnote)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("map-attribution-all-sources")
            }
        }
        .padding(.horizontal, 10)
        // Only where there is something besides the line itself: on its own it
        // is already a 44-point target with its text centred in it.
        .padding(.vertical, isExpanded || (groundFailing && baseMap.isAtlas) ? 6 : 0)
        .frame(maxWidth: 320, alignment: .leading)
        // The strip carries required attribution over a moving map, so it is
        // the last surface that should be legible on one generation of the OS
        // and not the other.
        .mapChromeSurface(cornerRadius: 12)
        .sheet(item: $bundledLicence) { licence in
            BundledLicenceReaderView(title: licence.title, fileURL: licence.url)
        }
    }
}
