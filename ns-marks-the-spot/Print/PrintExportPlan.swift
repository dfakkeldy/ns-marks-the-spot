import Foundation
import GeoCore
import MapCatalog
import NSDataServices

/// Turns what the map is showing into what the page will say about it.
///
/// Kept apart from the export coordinator so the two decisions that a reader
/// could be misled by — what ground the page covers, and which layers it claims
/// to show — can be read and tested without a map view or a network.
nonisolated enum PrintExportPlan {
    /// The ground the printed frame covers.
    ///
    /// The paper's proportions are not the screen's, so one of the two
    /// dimensions has to give. It grows rather than shrinks: a page that
    /// covered less than the screen it was exported from would silently crop
    /// whatever the user had just put in the corner of the view.
    static func bounds(
        covering visible: GeoBoundingBox, mapFrame: PdfRect
    ) -> GeoBoundingBox {
        let northWest = WebMercator.project(
            GeoPoint(lat: visible.north, lng: visible.west)
        )
        let southEast = WebMercator.project(
            GeoPoint(lat: visible.south, lng: visible.east)
        )
        let width = southEast.x - northWest.x
        let height = northWest.y - southEast.y
        guard width > 0, height > 0, mapFrame.height > 0 else { return visible }

        let target = mapFrame.width / mapFrame.height
        var halfWidth = width / 2
        var halfHeight = height / 2
        if width / height < target {
            halfWidth = height * target / 2
        } else {
            halfHeight = width / target / 2
        }
        let centreX = (northWest.x + southEast.x) / 2
        let centreY = (northWest.y + southEast.y) / 2

        let topLeft = WebMercator.unproject(
            MercatorPoint(x: centreX - halfWidth, y: centreY + halfHeight)
        )
        let bottomRight = WebMercator.unproject(
            MercatorPoint(x: centreX + halfWidth, y: centreY - halfHeight)
        )
        return GeoBoundingBox(
            south: bottomRight.lat, west: topLeft.lng,
            north: topLeft.lat, east: bottomRight.lng
        )
    }

    /// What the legend may name, and what the page has to admit it is missing.
    ///
    /// A layer that did not draw is not in the legend. The legend is the page's
    /// account of what the reader is looking at, and naming a layer that is not
    /// in the raster would turn a source that could not be reached into a
    /// source that answered with nothing — which is the one substitution this
    /// map may never make.
    struct LayerAccount: Equatable {
        var legend: [PdfComposer.LegendEntry]
        /// Named on the page, in words, under the notes.
        var omitted: [String]
        /// Drew, but not everywhere.
        var incomplete: [String]
        /// On the screen, and outside what the page can draw.
        var unsupported: [String] = []
        /// Asked, answered, and with nothing of theirs over this ground.
        var uncovered: [String] = []
        /// Switched on, and never fetched because the licence is unanswered.
        var licenceBlocked: [String] = []
        /// Switched on, and nothing of theirs reached the page, each with why.
        var notDrawn: [String] = []
        /// Drew the view before this one, each with what the panel said.
        var fromEarlierView: [String] = []
        /// Drew, and short of their own answer: name and unread count.
        var partlyUnread: [String] = []

        var notes: [String] {
            var lines = [String]()
            if !unsupported.isEmpty {
                lines.append(
                    "Not printed — this app cannot yet draw these layers onto a page: "
                        + unsupported.joined(separator: ", ")
                        + ". They were on the screen this page was made from. "
                        + "Absence here is not evidence the layer has nothing at this place."
                )
            }
            if !licenceBlocked.isEmpty {
                lines.append(
                    "Not printed — the licence has not been accepted: "
                        + licenceBlocked.joined(separator: ", ")
                        + ". Absence here is not evidence the layer has nothing at this place."
                )
            }
            if !uncovered.isEmpty {
                // A different sentence from the one above, and deliberately so.
                // This layer answered; it simply does not reach this ground. A
                // reader may conclude the source does not cover this place, and
                // may not conclude anything about what is here.
                lines.append(
                    "No coverage here — these layers were on the screen and reach none of "
                        + "this ground: " + uncovered.joined(separator: ", ")
                        + ". That is a limit of the source's extent, not a finding about "
                        + "this place."
                )
            }
            if !omitted.isEmpty {
                lines.append(
                    "Not printed — the source could not be reached: "
                        + omitted.joined(separator: ", ")
                        + ". Absence here is not evidence the layer has nothing at this place."
                )
            }
            if !notDrawn.isEmpty {
                // The reason travels with the name because these three are
                // different documents: a layer below its zoom prints if the
                // reader frames tighter, a layer still loading prints if they
                // wait, and a layer whose source is down does not print today.
                lines.append(
                    "Not printed — these layers were switched on and put nothing on this "
                        + "page: " + notDrawn.joined(separator: ", ")
                        + ". Absence here is not evidence the layer has nothing at this place."
                )
            }
            if !incomplete.isEmpty {
                lines.append(
                    "Partly printed — some tiles did not arrive: "
                        + incomplete.joined(separator: ", ") + "."
                )
            }
            if !fromEarlierView.isEmpty {
                // The strongest of these sentences, because this is the one
                // where the page carries ink that answers different ground.
                lines.append(
                    "Showing an earlier view — these layers are drawn from the answer to a "
                        + "previous view, because the request for this frame did not land: "
                        + fromEarlierView.joined(separator: ", ")
                        + ". What is drawn is not this frame's answer, and the parts of this "
                        + "frame they never covered are not evidence of anything."
                )
            }
            if !partlyUnread.isEmpty {
                lines.append(
                    "Partly unread — the source answered and some of what it sent could not "
                        + "be read: " + partlyUnread.joined(separator: ", ")
                        + ". What is drawn is less than the source returned."
                )
            }
            return lines
        }
    }

    static func account(
        for outcomes: [PrintMapCompositor.LayerOutcome],
        swatch: (String) -> String?
    ) -> LayerAccount {
        var legend = [PdfComposer.LegendEntry]()
        var omitted = [String]()
        var incomplete = [String]()
        var unsupported = [String]()
        var uncovered = [String]()
        var licenceBlocked = [String]()
        var notDrawn = [String]()
        var fromEarlierView = [String]()
        var partlyUnread = [String]()
        for outcome in outcomes {
            switch outcome.state {
            case .drawn:
                legend.append(
                    PdfComposer.LegendEntry(
                        name: outcome.name, swatchColour: swatch(outcome.id)
                    )
                )
            case .partial:
                incomplete.append(outcome.name)
                legend.append(
                    PdfComposer.LegendEntry(
                        name: "\(outcome.name) (partly printed)",
                        swatchColour: swatch(outcome.id)
                    )
                )
            case .failed:
                omitted.append(outcome.name)
            case .unsupported:
                // Kept out of the legend for the same reason a failed layer is:
                // the legend names what the reader is looking at.
                unsupported.append(outcome.name)
            case .outsideCoverage:
                uncovered.append(outcome.name)
            case .licenceBlocked:
                licenceBlocked.append(outcome.name)
            case .notDrawn(let reason):
                // Out of the legend, like every other layer with no ink on the
                // page: the legend names what the reader is looking at.
                notDrawn.append("\(outcome.name) (\(reason))")
            // Both of these are in the legend, because the reader is looking at
            // their ink. The row carries the short qualifier and the sentence
            // under the map carries the rest: a legend row wide enough for the
            // whole reason would push other rows off the box.
            case .drawnFromEarlierView(let reason):
                fromEarlierView.append("\(outcome.name) (\(reason))")
                legend.append(
                    PdfComposer.LegendEntry(
                        name: "\(outcome.name) (an earlier view)",
                        swatchColour: swatch(outcome.id)
                    )
                )
            case .drawnPartlyUnread(let count):
                partlyUnread.append("\(outcome.name) (\(count))")
                legend.append(
                    PdfComposer.LegendEntry(
                        name: "\(outcome.name) (\(count) unread)",
                        swatchColour: swatch(outcome.id)
                    )
                )
            }
        }
        return LayerAccount(
            legend: legend, omitted: omitted, incomplete: incomplete,
            unsupported: unsupported, uncovered: uncovered,
            licenceBlocked: licenceBlocked, notDrawn: notDrawn,
            fromEarlierView: fromEarlierView, partlyUnread: partlyUnread
        )
    }

    /// The attribution strip's sources, base map first, in the order they were
    /// drawn — and only for layers that actually printed.
    /// `drewParcels` credits the parcel geometry the compositor draws itself.
    ///
    /// Those outlines are not a layer outcome — they go onto the page whether
    /// or not the parcel layer is switched on — so deriving the credits from
    /// outcomes alone printed official Province boundaries over a page whose
    /// only attribution was Apple's. The obligation follows the ink.
    static func sources(
        baseMap: MapBaseType,
        outcomes: [PrintMapCompositor.LayerOutcome],
        drewParcels: Bool = false,
        descriptor: (String) -> LayerDescriptor?
    ) -> [PrintLayerSource] {
        // The obligation follows the ink. A page printed with no base map
        // carries no Apple pixels, so it owes Apple nothing — and one printed
        // on the OpenStreetMap ground owes OpenStreetMap, not Apple, which is
        // credited from its outcome below. The name and the credit travel in
        // one switch so no base can ever be paired with the wrong publisher.
        var sources: [PrintLayerSource]
        switch baseMap {
        case .blank, .custom, .openStreetMap, .atlas, .atlasDay, .atlasNight, .atlasFletcher:
            sources = []
        // The aerial is a layer of its own and is credited as one; what is
        // underneath it is still Apple's standard map.
        case .standard, .nsAerial:
            sources = [
                PrintLayerSource(
                    name: "Apple Maps", attribution: "© Apple Maps", licenceUrl: nil
                )
            ]
        case .satellite, .hybrid:
            sources = [
                PrintLayerSource(
                    name: "Apple Maps imagery", attribution: "© Apple Maps", licenceUrl: nil
                )
            ]
        }
        for outcome in outcomes {
            // A layer whose attribution is printed but whose pixels are not
            // would credit a publisher for a picture the page does not carry.
            if case .failed = outcome.state { continue }
            if case .unsupported = outcome.state { continue }
            // Neither of these put a pixel on the page, so neither is credited.
            // An attribution is owed for use, and a layer that reaches none of
            // this ground — or that was never fetched at all — was not used.
            if case .outsideCoverage = outcome.state { continue }
            if case .licenceBlocked = outcome.state { continue }
            if case .notDrawn = outcome.state { continue }
            // The OpenStreetMap ground, credited the way the browser's export
            // credits it: the required wording, and the copyright page as the
            // licence link. It reaches here only through an outcome with ink,
            // so a base whose every tile failed is not credited for a page it
            // is not on.
            if outcome.id == OpenStreetMapBase.layerID {
                // The same id names the Atlas: the modern map in any style.
                // Which ground put the ink there is the base the page was
                // composed on, and its credit follows.
                if baseMap.isAtlas {
                    sources += AtlasRasterBase.printSources(fletcher: baseMap == .atlasFletcher)
                } else {
                    sources.append(
                        PrintLayerSource(
                            name: OpenStreetMapBase.attributionName,
                            attribution: OpenStreetMapBase.credit,
                            licenceUrl: OpenStreetMapBase.copyrightURL.absoluteString
                        )
                    )
                }
                continue
            }
            guard let layer = descriptor(outcome.id) else { continue }
            // The app's own credit table, which is where the disclaimer text a
            // licence obliges is kept; the shared catalog carries the licence,
            // not the words it requires.
            let credit = NativeLayerTraits.attribution(for: layer)
            sources.append(
                PrintLayerSource(
                    name: layer.name,
                    attribution: [credit.copyright ?? credit.provider, credit.disclaimer]
                        .joined(separator: ". "),
                    licenceUrl: credit.licenseURL?.absoluteString
                )
            )
        }
        // Credited once. With the parcel layer on it is already in the list
        // above, and a page that named the Province twice would read as two
        // sources agreeing.
        if drewParcels, !sources.contains(where: { $0.name == parcelSourceName }),
           let layer = descriptor(LayerID.nsprd.rawValue)
        {
            let credit = NativeLayerTraits.attribution(for: layer)
            sources.append(
                PrintLayerSource(
                    name: layer.name,
                    attribution: [credit.copyright ?? credit.provider, credit.disclaimer]
                        .joined(separator: ". "),
                    licenceUrl: credit.licenseURL?.absoluteString
                )
            )
        }
        return sources
    }

    private static var parcelSourceName: String {
        LayerCatalog.descriptor(for: .nsprd)?.name ?? "NSPRD"
    }
}
