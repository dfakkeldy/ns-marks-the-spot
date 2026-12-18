import Foundation
import Observation

struct OfflineLayerStorageSummary: Identifiable, Equatable {
    let id: String
    let displayName: String
    let rawKey: String?
    let bytes: Int
}

@MainActor
@Observable
final class OfflineAreasViewModel {
    private(set) var savedAreas: [SavedOfflineArea] = []
    private(set) var storageSummary = TileStoreSummary(
        totalBytes: 0,
        layerBytes: [:],
        savedAreaBytes: [:]
    )
    private(set) var storageErrorMessage: String?
    private(set) var isStorageOperationInProgress = false
    private(set) var activeDownloadAreaID: String?

    @ObservationIgnored private let tileStore: TileStore
    @ObservationIgnored private let tileCache: TileCache
    @ObservationIgnored private let savedAreaRepository: SavedOfflineAreaRepository
    @ObservationIgnored private let tileDownloadManager: TileDownloadManager?
    @ObservationIgnored private let tileLoader: (any TileDataLoading)?
    @ObservationIgnored private let fletcherMigration: Task<Void, Never>?
    @ObservationIgnored private let averageTileBytes = 12_000
    @ObservationIgnored private var hasLoadedSavedAreas = false
    /// Counts persisted mutations so a concurrent `loadSavedAreas()` cannot
    /// overwrite a newer save or delete with an older disk snapshot.
    @ObservationIgnored private var mutationGeneration = 0
    @ObservationIgnored private var activeDownloadTask: Task<Void, Never>?
    @ObservationIgnored private var lastProgressApplied = Date.distantPast
    /// The area whose download loop is running right now, set by `download`
    /// itself so it also covers callers that never went through
    /// `startDownloadTask`. Distinct from `activeDownloadAreaID`, which is the
    /// UI-facing value the cancel button reads.
    @ObservationIgnored private var liveDownloadAreaID: String?

    var layerStorageSummaries: [OfflineLayerStorageSummary] {
        storageSummary.layerBytes
            .map { key, bytes in
                let (displayName, rawKey) = Self.friendlyLayerLabel(for: key)
                return OfflineLayerStorageSummary(
                    id: key,
                    displayName: displayName,
                    rawKey: rawKey,
                    bytes: bytes
                )
            }
            .sorted {
                if $0.bytes == $1.bytes {
                    return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
                }
                return $0.bytes > $1.bytes
            }
    }

    var savedAreaBytes: Int {
        storageSummary.savedAreaBytes.values.reduce(0, +)
    }

    init(
        tileStore: TileStore,
        tileCache: TileCache,
        savedAreaRepository: SavedOfflineAreaRepository = SavedOfflineAreaRepository(),
        tileDownloadManager: TileDownloadManager? = nil,
        tileLoader: (any TileDataLoading)? = nil,
        fletcherMigration: Task<Void, Never>? = nil
    ) {
        self.tileStore = tileStore
        self.tileCache = tileCache
        self.savedAreaRepository = savedAreaRepository
        self.tileDownloadManager = tileDownloadManager
        self.tileLoader = tileLoader
        self.fletcherMigration = fletcherMigration
    }

    func estimateDraft(
        name: String,
        bounds: MapBounds,
        minZoom: Int,
        maxZoom: Int
    ) -> SavedOfflineArea {
        let estimate = FletcherTilePlanner.estimate(
            bounds: bounds,
            zoomRange: minZoom...maxZoom,
            averageTileBytes: averageTileBytes
        )

        return SavedOfflineArea(
            name: name,
            bounds: bounds,
            minZoom: minZoom,
            maxZoom: maxZoom,
            estimatedTileCount: estimate.tileCount,
            estimatedBytes: estimate.estimatedBytes,
            state: .estimating
        )
    }

    func loadSavedAreas() async {
        let generation = mutationGeneration
        do {
            let loaded = try await savedAreaRepository.load()
            if generation != mutationGeneration {
                await loadSavedAreas()
                return
            }
            savedAreas = loaded.map(applyingStorageSummary)
            hasLoadedSavedAreas = true
        } catch {
            storageErrorMessage = "Couldn't load saved offline areas."
        }
    }

    @discardableResult
    func saveDraft(_ area: SavedOfflineArea) async -> Bool {
        guard beginStorageOperation() else { return false }
        defer { finishStorageOperation() }

        // Saving from the map before Offline Maps has ever opened starts with
        // an empty `savedAreas` array. Load the persisted areas first — raw,
        // without reconciling against an unloaded `storageSummary` — so
        // earlier saved areas (and their download state) are preserved rather
        // than overwritten.
        let baseAreas: [SavedOfflineArea]
        if hasLoadedSavedAreas {
            baseAreas = savedAreas
        } else {
            do {
                baseAreas = try await savedAreaRepository.load()
            } catch {
                storageErrorMessage = "Couldn't save \(area.name)."
                return false
            }
        }

        let stagedAreas = upserting(applyingStorageSummary(to: area), into: baseAreas)
        do {
            mutationGeneration += 1
            try await savedAreaRepository.save(stagedAreas)
            savedAreas = stagedAreas
            hasLoadedSavedAreas = true
            return true
        } catch {
            storageErrorMessage = "Couldn't save \(area.name)."
            return false
        }
    }

    func downloadArea(_ area: SavedOfflineArea) async {
        await download(area: area, requiresFailures: false)
    }

    func retryFailedArea(_ area: SavedOfflineArea) async {
        await download(area: area, requiresFailures: true)
    }

    func startDownloadArea(_ area: SavedOfflineArea) {
        startDownloadTask(for: area, retryFailures: false)
    }

    func startRetryFailedArea(_ area: SavedOfflineArea) {
        startDownloadTask(for: area, retryFailures: true)
    }

    func cancelActiveDownload() {
        activeDownloadTask?.cancel()
    }

    private func download(area: SavedOfflineArea, requiresFailures: Bool) async {
        if requiresFailures {
            guard area.failedTileCount > 0 else { return }
        }

        // Before anything is written. The sweep of a superseded tile build
        // deletes the whole Fletcher layer out of the store, and it runs
        // detached at launch: starting first means either the downloader reuses
        // bytes the sweep is about to remove and counts them as this build's,
        // or the sweep lands mid-download and empties an area that has already
        // reported itself complete.
        await fletcherMigration?.value

        guard beginStorageOperation() else { return }
        liveDownloadAreaID = area.id
        defer {
            liveDownloadAreaID = nil
            finishStorageOperation()
        }

        guard let tileDownloadManager, let tileLoader else {
            storageErrorMessage = "Couldn't download this offline area right now."
            return
        }

        let retryCoordinates = area.failedTileCoordinates ?? []
        let plannedCoordinates = FletcherTilePlanner.coordinates(
            for: area.bounds, zoomRange: area.minZoom...area.maxZoom
        )
        let plannedSet = Set(plannedCoordinates)
        // A source update can retire zooms or change the footprint. Persisted
        // failure coordinates must not bypass the current source's tile plan.
        let canRetryCoordinates = requiresFailures && !retryCoordinates.isEmpty
            && retryCoordinates.allSatisfy { plannedSet.contains($0) }
        let targetCoordinates = canRetryCoordinates ? retryCoordinates : nil
        let startingDownloadedCount = canRetryCoordinates ? area.downloadedTileCount : 0

        do {
            try await updateSavedArea(id: area.id) { savedArea in
                savedArea.state = .downloading
                if !canRetryCoordinates {
                    savedArea.downloadedTileCount = 0
                }
                savedArea.estimatedTileCount = plannedCoordinates.count
                savedArea.failedTileCount = 0
                savedArea.failedTileCoordinates = []
                savedArea.updatedAt = .now
            }
        } catch {
            storageErrorMessage = "Couldn't update \(area.name)."
            return
        }

        let progress = await tileDownloadManager.download(
            area: area,
            loader: tileLoader,
            targetCoordinates: targetCoordinates
        ) { [weak self] progress in
            await self?.applyDownloadProgress(
                areaID: area.id,
                startingDownloadedCount: startingDownloadedCount,
                progress: progress
            )
        }
        await refreshStorageSummary()

        do {
            try await updateSavedArea(id: area.id) { savedArea in
                let downloadedTileCount = startingDownloadedCount + progress.succeeded
                savedArea.downloadedTileCount = downloadedTileCount
                savedArea.failedTileCount = progress.failed
                savedArea.failedTileCoordinates = progress.failedCoordinates
                savedArea.state = Self.state(
                    downloadedTileCount: downloadedTileCount,
                    failedTileCount: progress.failed,
                    estimatedTileCount: savedArea.estimatedTileCount,
                    wasCancelled: progress.wasCancelled
                )
                savedArea.updatedAt = .now
            }
        } catch {
            storageErrorMessage = "Couldn't save download results for \(area.name)."
        }
    }

    func refreshStorageSummary() async {
        // Same wait as the download path, for the same reason: bytes the sweep
        // is about to delete would otherwise be counted, and an area whose
        // tiles are about to go would read as complete.
        await fletcherMigration?.value
        async let tileStoreSummary = tileStore.summary()
        async let tileCacheSummary = tileCache.diskSummary()

        storageSummary = await Self.mergedStorageSummary(
            tileStore: tileStoreSummary,
            tileCache: tileCacheSummary
        )

        if !hasLoadedSavedAreas {
            await loadSavedAreas()
        } else {
            synchronizeSavedAreasWithStorageSummary()
        }
    }

    func deleteLayerCache(_ layerID: String) async {
        guard beginStorageOperation() else { return }
        defer { finishStorageOperation() }

        do {
            try await tileCache.clearLayer(named: layerID)
            try await tileStore.deleteLayer(layerID)
        } catch {
            storageErrorMessage = "Couldn't delete the \(friendlyLayerName(for: layerID)) cache."
        }
        await refreshStorageSummary()
        await persistSavedAreasAfterStorageChange()
    }

    func deleteSavedArea(_ area: SavedOfflineArea) async {
        guard beginStorageOperation() else { return }
        defer { finishStorageOperation() }

        let baseAreas: [SavedOfflineArea]
        if hasLoadedSavedAreas {
            baseAreas = savedAreas
        } else {
            do {
                baseAreas = try await savedAreaRepository.load()
            } catch {
                storageErrorMessage = "Couldn't delete \(area.name)."
                return
            }
        }

        let previousAreas = savedAreas
        let stagedAreas = baseAreas.filter { $0.id != area.id }
        do {
            try await tileStore.deleteSavedArea(area.id)
            mutationGeneration += 1
            try await savedAreaRepository.save(stagedAreas)
            savedAreas = stagedAreas
            hasLoadedSavedAreas = true
        } catch {
            savedAreas = previousAreas
            storageErrorMessage = "Couldn't delete \(area.name)."
        }
        await refreshStorageSummary()
    }

    func deleteAllCachedTiles() async {
        guard beginStorageOperation() else { return }
        defer { finishStorageOperation() }

        do {
            try await tileCache.clearAllCachedTiles()
            try await tileStore.deleteAll()
        } catch {
            storageErrorMessage = "Couldn't delete cached tiles."
        }
        await refreshStorageSummary()
        await persistSavedAreasAfterStorageChange()
    }

    private func updateSavedArea(
        id: String,
        mutation: (inout SavedOfflineArea) -> Void
    ) async throws {
        guard let index = savedAreas.firstIndex(where: { $0.id == id }) else { return }
        var stagedAreas = savedAreas
        var savedArea = stagedAreas[index]
        mutation(&savedArea)
        stagedAreas[index] = applyingStorageSummary(to: savedArea)
        stagedAreas = sortedSavedAreas(stagedAreas)
        mutationGeneration += 1
        try await savedAreaRepository.save(stagedAreas)
        savedAreas = stagedAreas
    }

    private func applyDownloadProgress(
        areaID: String,
        startingDownloadedCount: Int,
        progress: TileDownloadProgress
    ) {
        // The manager reports after every tile; the row only needs to read
        // freshly to a human. Applying every report would rewrite an
        // Observation-tracked array up to 100,000 times per download.
        let isFinalReport = progress.wasCancelled
            || progress.succeeded + progress.failed >= progress.total
        guard isFinalReport
            || Date.now.timeIntervalSince(lastProgressApplied) >= 0.25 else { return }
        lastProgressApplied = .now

        guard let index = savedAreas.firstIndex(where: { $0.id == areaID }) else { return }
        var savedArea = savedAreas[index]
        savedArea.downloadedTileCount = startingDownloadedCount + progress.succeeded
        savedArea.failedTileCount = progress.failed
        savedArea.failedTileCoordinates = progress.failedCoordinates
        // No updatedAt stamp and no re-sort per report: the download stamped
        // the area when it began and stamps it again when it ends. Re-sorting
        // here made the downloading row jump to the top of the list on its
        // first progress tick, under the user's finger.
        savedAreas[index] = applyingStorageSummary(to: savedArea)
    }

    private func synchronizeSavedAreasWithStorageSummary() {
        savedAreas = savedAreas.map(applyingStorageSummary)
    }

    private func sortSavedAreas() {
        savedAreas = sortedSavedAreas(savedAreas)
    }

    private func sortedSavedAreas(_ areas: [SavedOfflineArea]) -> [SavedOfflineArea] {
        areas.sorted { lhs, rhs in
            if lhs.updatedAt == rhs.updatedAt {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    private func persistSavedAreas() async throws {
        try await savedAreaRepository.save(savedAreas)
    }

    private func persistSavedAreasAfterStorageChange() async {
        guard hasLoadedSavedAreas else { return }
        do {
            mutationGeneration += 1
            try await persistSavedAreas()
        } catch {
            storageErrorMessage = "Couldn't save offline area changes."
        }
    }

    private func applyingStorageSummary(to area: SavedOfflineArea) -> SavedOfflineArea {
        var updatedArea = area
        updatedArea.actualBytes = storageSummary.savedAreaBytes[area.id] ?? 0
        // A record is only reconciled at rest. While this area's download is
        // live, .downloading is the truth — the storage summary lags the loop,
        // and rewriting the state from it converted every healthy download to
        // .failed with an invented failure count before its first tile, which
        // also made the Cancel button branch lose to the retry branch.
        guard liveDownloadAreaID != area.id else { return updatedArea }
        if updatedArea.actualBytes == 0,
           [.complete, .partial].contains(updatedArea.state) {
            updatedArea.state = .estimating
            updatedArea.downloadedTileCount = 0
            updatedArea.failedTileCount = 0
            updatedArea.failedTileCoordinates = []
        } else if updatedArea.state == .downloading {
            // Recovering a record persisted mid-kill. The count is the recovery
            // estimate of what remains, not a list of observed failures — there
            // are no coordinates to carry — and it exists so the retry
            // affordance appears; the retry re-verifies every tile and counts
            // the ones already stored as succeeded.
            updatedArea.state = updatedArea.actualBytes > 0 ? .partial : .failed
            if updatedArea.failedTileCount == 0 {
                updatedArea.failedTileCount = max(updatedArea.estimatedTileCount - updatedArea.downloadedTileCount, 1)
            }
        }
        return updatedArea
    }

    private func upserting(
        _ area: SavedOfflineArea,
        into areas: [SavedOfflineArea]
    ) -> [SavedOfflineArea] {
        var stagedAreas = areas
        if let existingIndex = stagedAreas.firstIndex(where: { $0.id == area.id }) {
            stagedAreas[existingIndex] = area
        } else {
            stagedAreas.append(area)
        }

        return sortedSavedAreas(stagedAreas)
    }

    private func startDownloadTask(for area: SavedOfflineArea, retryFailures: Bool) {
        guard !isStorageOperationInProgress else {
            storageErrorMessage = "Please wait for the current offline operation to finish."
            return
        }

        activeDownloadTask?.cancel()
        activeDownloadAreaID = area.id
        activeDownloadTask = Task { [weak self] in
            guard let self else { return }
            if retryFailures {
                await self.retryFailedArea(area)
            } else {
                await self.downloadArea(area)
            }
            if self.activeDownloadAreaID == area.id {
                self.activeDownloadAreaID = nil
            }
            self.activeDownloadTask = nil
        }
    }

    private func clearStorageError() {
        storageErrorMessage = nil
    }

    private func beginStorageOperation() -> Bool {
        guard !isStorageOperationInProgress else {
            storageErrorMessage = "Please wait for the current offline operation to finish."
            return false
        }

        isStorageOperationInProgress = true
        clearStorageError()
        return true
    }

    private func finishStorageOperation() {
        isStorageOperationInProgress = false
    }

    private func friendlyLayerName(for key: String) -> String {
        Self.friendlyLayerLabel(for: key).displayName
    }

    private static func mergedStorageSummary(
        tileStore: TileStoreSummary,
        tileCache: TileCacheDiskSummary
    ) -> TileStoreSummary {
        var layerBytes = tileStore.layerBytes
        for (layerID, bytes) in tileCache.layerBytes {
            layerBytes[layerID, default: 0] += bytes
        }

        return TileStoreSummary(
            totalBytes: tileStore.totalBytes + tileCache.totalBytes,
            layerBytes: layerBytes,
            savedAreaBytes: tileStore.savedAreaBytes
        )
    }

    private static func state(
        downloadedTileCount: Int,
        failedTileCount: Int,
        estimatedTileCount: Int,
        wasCancelled: Bool
    ) -> SavedOfflineAreaState {
        if failedTileCount == 0,
           !wasCancelled,
           downloadedTileCount >= estimatedTileCount {
            return .complete
        }
        if downloadedTileCount > 0 {
            return .partial
        }
        return .failed
    }

    private static func friendlyLayerLabel(for key: String) -> (displayName: String, rawKey: String?) {
        let canonicalKey: String
        if key.range(of: "_[0-9a-f]{64}$", options: .regularExpression) != nil,
           let separatorIndex = key.lastIndex(of: "_") {
            canonicalKey = String(key[..<separatorIndex])
        } else {
            canonicalKey = key
        }

        let components = canonicalKey
            .split(whereSeparator: { $0 == "-" || $0 == "_" })
            .map(String.init)

        guard !components.isEmpty else {
            return (key, nil)
        }

        let displayName = components
            .map { component in
                switch component.lowercased() {
                case "ns":
                    return "NS"
                case "poi":
                    return "POI"
                default:
                    return component.localizedCapitalized
                }
            }
            .joined(separator: " ")

        if displayName == key {
            return (displayName, nil)
        }

        return (displayName, key)
    }
}
