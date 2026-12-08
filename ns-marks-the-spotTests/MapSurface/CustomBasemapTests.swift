import Foundation
import GeoCore
import MapKit
import MapCatalog
import Testing

@testable import ns_marks_the_spot

@MainActor
struct CustomBasemapTests {
    @Test func onlyAcceptsHTTPSXYZTemplatesWithAttribution() {
        let valid = "https://tiles.example.test/{z}/{x}/{y}.png"
        #expect(CustomBasemap(template: valid, credit: "Example contributors") != nil)
        #expect(CustomBasemap(template: valid, credit: "  ") == nil)
        let invalid = [
            "http://tiles.example.test/{z}/{x}/{y}.png",
            "https://tiles.example.test/{z}/{x}.png",
            "https://{z}.example.test/{x}/{y}.png",
            "https://user:password@tiles.example.test/{z}/{x}/{y}.png",
            "https://tiles.example.test/{z}/{x}/{y}/{s}.png",
        ]
        for template in invalid {
            #expect(CustomBasemap(template: template, credit: "Example contributors") == nil)
        }
    }

    @Test func cataloguedRestrictedServicesCannotBeUsedAsCustomTiles() throws {
        let aerial = try #require(LayerCatalog.descriptor(for: .nsAerial)?.serviceURL)
        let template = aerial.absoluteString + "/tile/{z}/{y}/{x}"
        #expect(CustomBasemap(template: template, credit: "NS aerial") == nil)
        #expect(!CustomBasemap.allowsTileURL(aerial.appending(path: "tile/10/11/12")))
        let encodedHost = try #require(URL(string: aerial.absoluteString.replacingOccurrences(
            of: "nsgiwa.", with: "%6esgiwa."
        ) + "/tile/10/11/12"))
        #expect(!CustomBasemap.allowsTileURL(encodedHost))
        let open = try #require(URL(string: "https://nsgiwa.novascotia.ca/open-example/10/11/12.png"))
        #expect(CustomBasemap.allowsTileURL(open))
    }

    @Test func savedBasemapInstallsReplacesAndRemovesItsOverlay() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = try #require(CustomBasemap(template: "https://one.example.test/{z}/{x}/{y}.png", credit: "One"))
        let second = try #require(CustomBasemap(template: "https://two.example.test/{z}/{x}/{y}.png", credit: "Two"))
        CustomBasemap.save(first, to: defaults)
        let controller = MapController()
        controller.configureCustomBasemap(CustomBasemap.load(from: defaults))
        controller.baseMapType = .custom
        let map = MKMapView()
        controller.mapView = map
        let overlays = { map.overlays(in: .aboveLabels).compactMap { $0 as? CustomBasemapOverlay } }
        #expect(overlays().map(\.basemap) == [first])
        let tile = try #require(overlays().first).url(forTilePath: MKTileOverlayPath(x: 8, y: 9, z: 5, contentScaleFactor: 1))
        #expect(tile.absoluteString == "https://one.example.test/5/8/9.png")

        controller.configureCustomBasemap(second)
        #expect(overlays().map(\.basemap) == [second])
        controller.baseMapType = .blank
        #expect(overlays().isEmpty)
        CustomBasemap.save(nil, to: defaults)
        #expect(CustomBasemap.load(from: defaults) == nil)
    }
}
