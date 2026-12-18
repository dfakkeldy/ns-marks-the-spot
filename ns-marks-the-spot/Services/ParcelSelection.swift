import GeoCore
import NSDataServices

/// The parcels the app has loaded and which one the user is asking about.
///
/// A value, so what the map draws and what the panel says are computed from the
/// same state rather than kept in step by hand.
///
/// Parcels accumulate: tapping a second parcel does not unload the first, which
/// is how the web behaves and what makes a neighbouring boundary still visible
/// while the new selection is read.
nonisolated struct ParcelSelection: Equatable, Sendable {
    private(set) var features: [ParcelFeature] = []
    private(set) var selectedPID: String?
    /// PIDs whose full feature set has been fetched by PID (`PID IN (...)`).
    /// Point taps only return polygons touching the tapped coordinate, so a
    /// partial point-tap feature is held here without entering `completePIDs`
    /// until a PID query confirms every piece of the parcel.
    private(set) var completePIDs: Set<String> = []

    /// Whether the service has ever answered with a parcel for this PID.
    ///
    /// A selection can exist for a PID that is not loaded — the user typed it
    /// and the lookup has not returned, or returned nothing — so this is asked
    /// before spending a request, never as evidence about the parcel.
    func holds(pid: String) -> Bool {
        features.contains { $0.pid == pid }
    }

    /// Whether every piece of `pid` has been fetched by a PID query.
    func holdsComplete(pid: String) -> Bool {
        completePIDs.contains(pid) && holds(pid: pid)
    }

    var selectedFeatures: [ParcelFeature] {
        guard let selectedPID else { return [] }
        return features.filter { $0.pid == selectedPID }
    }

    /// What the map should draw.
    var shapes: [ParcelShape] { shapes(taxSalePIDs: [], historicalPIDs: []) }

    /// The same, styling the parcels a current tax-sale notice advertises.
    ///
    /// The highlight is passed in rather than held here: which parcels are
    /// listed is a fact about the bundled notices and the switches over them,
    /// and this type's job is the geometry the Province returned.
    func shapes(taxSalePIDs: Set<String>, historicalPIDs: Set<String>) -> [ParcelShape] {
        ParcelShape.shapes(
            for: ParcelFeatureCollection(identifiedFeatures: features),
            selecting: selectedPID,
            taxSalePIDs: taxSalePIDs,
            historicalPIDs: historicalPIDs
        )
    }

    /// Words for the case where the selected parcel is loaded and cannot be
    /// drawn, or `nil` when there is nothing to explain.
    ///
    /// Without this the map would simply show no outline, which looks exactly
    /// like the parcel not being there. The record came back; what is missing is
    /// its shape, and only one of those is a fact about the property.
    var boundaryNotice: String? {
        guard let selectedPID, !selectedFeatures.isEmpty else { return nil }
        let missing = selectedFeatures.filter { $0.boundary.parts.isEmpty }
        if !missing.isEmpty {
            let unreadable = missing.contains { $0.boundary == .unreadable }

            guard missing.count < selectedFeatures.count else {
                return unreadable
                    ? "PID \(selectedPID) came back with a boundary this app could not read."
                    : "PID \(selectedPID) came back without a mapped boundary."
            }
            // Some of the parcel is drawn and some of it is not, which is the worse
            // case of the two: an outline appears, everything below is looked up
            // inside it, and nothing on screen would otherwise say that part of the
            // parcel was never searched.
            return "PID \(selectedPID) came back as \(selectedFeatures.count) pieces, and "
                + "\(missing.count) of them "
                + (unreadable
                    ? "carried a boundary this app could not read. "
                    : "arrived without a mapped boundary. ")
                + "Everything below was looked up inside the pieces that are drawn."
        }
        guard holdsComplete(pid: selectedPID) else {
            return "Only the boundary at the tapped point was loaded for PID \(selectedPID); "
                + "any other pieces of a split parcel could not be checked right now."
        }
        return nil
    }

    /// A box around every part of the selected parcel, or `nil` when there is
    /// nothing drawable to look at.
    ///
    /// Every part, so focusing a parcel split by a road frames both sides of
    /// the road rather than whichever piece came back first.
    var selectedBounds: MapBounds? {
        Self.bounds(around: selectedFeatures)
    }

    /// A box around every parcel in a named set, or nil when none of them has
    /// a boundary that came back.
    ///
    /// Used to open the map on the parcels a tax sale actually names, rather
    /// than on the province: a user who launched the app to look at a sale
    /// should not have to find it first.
    func bounds(forPIDs pids: Set<String>) -> MapBounds? {
        Self.bounds(around: features.filter { pids.contains($0.pid) })
    }

    /// One min/max fold for both readers above — the same loop copied twice
    /// had already begun to drift in a third variant elsewhere.
    private static func bounds(around features: [ParcelFeature]) -> MapBounds? {
        let points = features.flatMap { $0.boundary.parts.flatMap { $0.flatMap(\.self) } }
        guard let first = points.first else { return nil }
        var bounds = MapBounds(
            minLatitude: first.lat,
            minLongitude: first.lng,
            maxLatitude: first.lat,
            maxLongitude: first.lng
        )
        for point in points.dropFirst() {
            bounds = MapBounds(
                minLatitude: min(bounds.minLatitude, point.lat),
                minLongitude: min(bounds.minLongitude, point.lng),
                maxLatitude: max(bounds.maxLatitude, point.lat),
                maxLongitude: max(bounds.maxLongitude, point.lng)
            )
        }
        return bounds
    }

    mutating func select(_ pid: String?) {
        selectedPID = pid
    }

    /// Adds whatever is new in `collection`.
    ///
    /// Keyed on the identifier and the shape together, as the web keys its
    /// merge. A parcel split by a road arrives as several features under one
    /// PID and all of them are wanted; the same feature arriving twice — a tap
    /// on a parcel already loaded — must not be, because
    /// `ParcelResponse.mappedAreaSquareMetres` sums across features and would
    /// report the property at twice its size.
    mutating func merge(
        _ collection: ParcelFeatureCollection,
        completePIDs completed: Set<String>? = nil
    ) {
        var seen = Set(features.map(Key.init))
        for feature in collection.identifiedFeatures where seen.insert(Key(feature)).inserted {
            features.append(feature)
        }
        if let completed {
            completePIDs.formUnion(completed)
        } else {
            completePIDs.formUnion(collection.identifiedFeatures.map(\.pid))
        }
    }

    /// Drops the named parcels.
    ///
    /// For the case where the reason a set of parcels was ever loaded has gone
    /// away — the map has stopped showing tax sales — and leaving them drawn
    /// would put the outlines of every advertised property on a map that is no
    /// longer answering that question.
    mutating func remove(pids: Set<String>) {
        guard !pids.isEmpty else { return }
        features.removeAll { pids.contains($0.pid) }
        completePIDs.subtract(pids)
    }

    private struct Key: Hashable {
        let pid: String
        let boundary: ParcelFeature.Boundary

        init(_ feature: ParcelFeature) {
            pid = feature.pid
            boundary = feature.boundary
        }
    }
}
