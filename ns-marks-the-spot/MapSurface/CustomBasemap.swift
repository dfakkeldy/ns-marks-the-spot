import Foundation
import MapKit
import MapCatalog
import GeoCore

nonisolated struct CustomBasemap: Equatable {
    private static let key = "custom-basemap-v1"
    let template: String
    let credit: String

    init?(template: String, credit: String) {
        let template = template.trimmingCharacters(in: .whitespacesAndNewlines)
        let credit = credit.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = ["{z}", "{x}", "{y}"]
        guard !credit.isEmpty, tokens.allSatisfy({ template.contains($0) }),
              template.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        let sample = tokens.reduce(template) { $0.replacingOccurrences(of: $1, with: "0") }
        guard !sample.contains("{"), !sample.contains("}"),
              let url = URLComponents(string: sample),
              url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false, url.user == nil, url.password == nil,
              url.fragment == nil,
              let original = URLComponents(string: template),
              original.host == url.host,
              original.port == url.port,
              let tileURL = url.url, Self.allowsTileURL(tileURL) else { return nil }
        self.template = template
        self.credit = credit
    }

    /// A catalogued restricted service must use the app's licensed layer.
    /// Compare whole path segments because an open service can use the same host.
    static func allowsTileURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host(percentEncoded: false)?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              url.user() == nil, url.password() == nil else { return false }
        let path = url.path(percentEncoded: false).lowercased().split(separator: "/").reduce(into: [Substring]()) {
            if $1 == ".." {
                if !$0.isEmpty { $0.removeLast() }
            } else if $1 != "." {
                $0.append($1)
            }
        }
        return !LayerCatalog.all.contains { layer in
            guard layer.requiresProvinceClearance, let service = layer.serviceURL,
                  service.host(percentEncoded: false)?.lowercased() == host else { return false }
            return path.starts(with: service.path().lowercased().split(separator: "/"))
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> Self? {
        guard let fields = defaults.stringArray(forKey: key), fields.count == 2 else { return nil }
        return Self(template: fields[0], credit: fields[1])
    }

    static func save(_ basemap: Self?, to defaults: UserDefaults = .standard) {
        defaults.set(basemap.map { [$0.template, $0.credit] }, forKey: key)
    }
}

nonisolated final class CustomBasemapOverlay: MKTileOverlay, WebDrawOrdered, @unchecked Sendable {
    let basemap: CustomBasemap

    init(basemap: CustomBasemap) {
        self.basemap = basemap
        super.init(urlTemplate: basemap.template)
        canReplaceMapContent = true
    }

    override func loadTile(at path: MKTileOverlayPath) async throws -> Data {
        let url = url(forTilePath: path)
        guard CustomBasemap.allowsTileURL(url) else { throw URLError(.unsupportedURL) }
        let (data, response) = try await URLSession.shared.data(from: url, delegate: CustomBasemapRedirectDelegate())
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
              !data.isEmpty else { throw URLError(.badServerResponse) }
        return data
    }

    var webDrawOrder: Int {
        OverlayZIndex.drawOrder(OverlayZIndex.modernBasemap, in: .tile)
    }
}

/// Check the destination before following a tile server's redirect.
private nonisolated final class CustomBasemapRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(request.url.map(CustomBasemap.allowsTileURL) == true ? request : nil)
    }
}
