import Foundation
import CoreGraphics
import GeoCore
import Testing
import UIKit
@testable import ns_marks_the_spot

@MainActor private final class DriveTestScreen: ScreenWakeLock { var isHeldAwake = false }

@Suite("Drive mode") @MainActor
struct DriveModeTests {
    @Test func overlapBarRequiresOverlapStatus() {
        #expect(OverlapBarView.isVisible(for: .overlap))
        #expect(!OverlapBarView.isVisible(for: .onSheet))
        #expect(!OverlapBarView.isVisible(for: .offSheets))
    }

    @Test func indexCannotTakePriorityFromDetailSheets() {
        let points: [SessionControlPoint] = [
            .init(id: "1", pixel: .init(x: 0, y: 0), map: .init(lat: 45, lng: -61)),
            .init(id: "2", pixel: .init(x: 100, y: 0), map: .init(lat: 45, lng: -60.99)),
            .init(id: "3", pixel: .init(x: 0, y: 100), map: .init(lat: 44.99, lng: -61)),
        ]
        let records = ["Sheet 0 - Index", "Sheet 1", "Sheet 2", "Sheet 3"].map {
            UserMapRecord(id: $0, name: $0, pixelSize: .init(width: 100, height: 100),
                          placement: .controlPoints(points, method: .affine))
        }
        let catalogue = DriveCatalogue(name: "Trip", sheetIDs: records.map(\.id))
        let model = DriveModeModel(screen: ScreenAwakeCoordinator(screen: DriveTestScreen()))
        let now = Date()
        model.update(catalogue: catalogue, auto: true, records: records,
                     fix: .init(latitude: 44.998, longitude: -60.998, accuracyM: 5, timestamp: now),
                     following: true, now: now)
        #expect(model.output.shown == ["Sheet 1", "Sheet 2", "Sheet 3"])
        #expect(model.swappableSheetIDs == ["Sheet 1", "Sheet 2", "Sheet 3"])
    }

    @Test func followTargetClearsTheMeasuredOverlapArea() {
        let height: CGFloat = 390
        let covered: CGFloat = 230
        let inset = MapController.bottomInset(ornament: 30, cards: [.driveOverlap: covered])
        #expect(inset == covered)
        let room = MapController.uncoveredRect(in: CGRect(x: 0, y: 0, width: 844, height: height), insets: UIEdgeInsets(top: 10, left: 0, bottom: inset, right: 0))
        #expect(room.midY + 12 < height - covered)
    }
    @Test func screenReasonsAndSceneAreIndependent() {
        let screen = DriveTestScreen()
        let coordinator = ScreenAwakeCoordinator(screen: screen)
        coordinator.sceneBecame(active: false)
        #expect(!screen.isHeldAwake)
        coordinator.set(.recording, active: true)
        #expect(!screen.isHeldAwake)
        coordinator.sceneBecame(active: true)
        #expect(screen.isHeldAwake)
        coordinator.set(.recording, active: false)
        #expect(!screen.isHeldAwake)
        coordinator.set(.driveMode, active: true)
        coordinator.sceneBecame(active: false)
        #expect(!screen.isHeldAwake)
        coordinator.set(.recording, active: true)
        #expect(!screen.isHeldAwake)
        coordinator.sceneBecame(active: true)
        #expect(screen.isHeldAwake)
        coordinator.set(.driveMode, active: false)
        coordinator.set(.recording, active: false)
        #expect(!screen.isHeldAwake)
        coordinator.set(.recording, active: true)
        #expect(screen.isHeldAwake)
        coordinator.set(.driveMode, active: true)
        coordinator.set(.recording, active: false)
        #expect(screen.isHeldAwake)
        coordinator.sceneBecame(active: false)
        #expect(!screen.isHeldAwake)
        coordinator.sceneBecame(active: true)
        #expect(screen.isHeldAwake)
        coordinator.set(.driveMode, active: false)
        #expect(!screen.isHeldAwake)
    }

    @Test func activationHoldsWhenFollowIsOffAndResumesOnNextFix() throws {
        let screen = DriveTestScreen()
        let model = DriveModeModel(screen: ScreenAwakeCoordinator(screen: screen))
        let points = [
            SessionControlPoint(id: "1", pixel: .init(x: 0, y: 0), map: .init(lat: 45, lng: -61)),
            SessionControlPoint(id: "2", pixel: .init(x: 100, y: 0), map: .init(lat: 45, lng: -60.99)),
            SessionControlPoint(id: "3", pixel: .init(x: 0, y: 100), map: .init(lat: 44.99, lng: -61)),
            SessionControlPoint(id: "4", pixel: .init(x: 100, y: 100), map: .init(lat: 44.99, lng: -60.99)),
        ]
        let record = UserMapRecord(id: "a", name: "A", pixelSize: .init(width: 100, height: 100), placement: .controlPoints(points, method: .affine))
        #expect(record.mesh != nil)
        let catalogue = DriveCatalogue(id: "cat", name: "Trip", sheetIDs: ["a"])
        #expect(!model.hasUsableActivation)
        func fix(_ time: Double, lat: Double, lng: Double) -> TrackFix {
            TrackFix(latitude: lat, longitude: lng, accuracyM: 5, timestamp: Date(timeIntervalSince1970: time))
        }
        model.update(catalogue: catalogue, auto: true, records: [record], fix: fix(1, lat: 44.995, lng: -60.995), following: true, now: Date(timeIntervalSince1970: 4))
        #expect(model.output.shown == ["a"])
        #expect(!model.isOn)
        model.setVisible(false, id: "a")
        #expect(model.output.shown.isEmpty)
        #expect(model.dismissed == ["a"])
        model.setVisible(true, id: "a")
        #expect(model.output.shown == ["a"])
        #expect(model.dismissed.isEmpty)
        model.setOn(true)
        model.setOn(false)
        #expect(model.output.shown == ["a"])
        model.setOn(true)
        let poor = TrackFix(latitude: 44.995, longitude: -60.995, accuracyM: 150, timestamp: Date(timeIntervalSince1970: 2))
        model.update(catalogue: catalogue, auto: true, records: [record], fix: poor, following: true, now: Date(timeIntervalSince1970: 4))
        model.update(catalogue: catalogue, auto: true, records: [record], fix: poor, following: false, now: Date(timeIntervalSince1970: 4))
        model.update(catalogue: catalogue, auto: true, records: [record], fix: poor, following: true, now: Date(timeIntervalSince1970: 4))
        #expect(model.output.reason == .heldPoorFix)
        #expect(model.output.shown == ["a"])
        model.update(catalogue: catalogue, auto: true, records: [record], fix: fix(2, lat: 44.995, lng: -60.995), following: true, now: Date(timeIntervalSince1970: 4))
        #expect(model.output.reason == .updated)
        #expect(model.output.shown == ["a"])
        model.update(catalogue: catalogue, auto: true, records: [record], fix: fix(2, lat: 44.9, lng: -60.9), following: true, now: Date(timeIntervalSince1970: 100))
        #expect(model.locationUnavailable)
        #expect(model.output.shown == ["a"])
        model.update(catalogue: catalogue, auto: true, records: [record], fix: fix(2, lat: 44.9, lng: -60.9), following: true, signalAvailable: false, now: Date(timeIntervalSince1970: 4))
        #expect(model.output.shown == ["a"])
        model.update(catalogue: catalogue, auto: true, records: [record], fix: fix(2, lat: 44.9, lng: -60.9), following: false, now: Date(timeIntervalSince1970: 4))
        #expect(model.output.shown == ["a"])
        #expect(model.autoPaused)
        model.update(catalogue: catalogue, auto: true, records: [record], fix: fix(2, lat: 44.9, lng: -60.9), following: true, now: Date(timeIntervalSince1970: 4))
        #expect(model.output.shown == ["a"])
        model.update(catalogue: catalogue, auto: true, records: [record], fix: fix(3, lat: 44.9, lng: -60.9), following: true, now: Date(timeIntervalSince1970: 4))
        model.update(catalogue: catalogue, auto: true, records: [record], fix: fix(4, lat: 44.9, lng: -60.9), following: true, now: Date(timeIntervalSince1970: 4))
        #expect(model.output.shown.isEmpty)
        model.setVisible(true, id: "a")
        #expect(model.pinned.contains("a"))
        #expect(model.output.shown == ["a"])
        model.update(catalogue: catalogue, auto: false, records: [record], fix: nil, following: true, now: Date(timeIntervalSince1970: 4))
        #expect(model.pinned.isEmpty)
        model.setOn(false)
        #expect(!screen.isHeldAwake)
    }

    @Test func catalogueOrderChangesWhileLocationIsUnavailable() {
        let model = DriveModeModel(screen: ScreenAwakeCoordinator(screen: DriveTestScreen()))
        let points = [
            SessionControlPoint(id: "1", pixel: .init(x: 0, y: 0), map: .init(lat: 45, lng: -61)),
            SessionControlPoint(id: "2", pixel: .init(x: 100, y: 0), map: .init(lat: 45, lng: -60.99)),
            SessionControlPoint(id: "3", pixel: .init(x: 0, y: 100), map: .init(lat: 44.99, lng: -61)),
        ]
        let records = ["a", "b", "c", "d"].map { UserMapRecord(id: $0, name: $0, pixelSize: .init(width: 100, height: 100), placement: .controlPoints(points, method: .affine)) }
        var catalogue = DriveCatalogue(id: "cat", name: "Trip", sheetIDs: ["a", "b", "c", "d"])
        let fix = TrackFix(latitude: 44.995, longitude: -60.995, accuracyM: 5, timestamp: Date(timeIntervalSince1970: 1))
        model.update(catalogue: catalogue, auto: true, records: records, fix: fix, following: true, now: Date(timeIntervalSince1970: 1))
        #expect(model.output.shown == ["a", "b", "c"])
        catalogue.sheetIDs = ["d", "a", "b", "c"]
        model.update(catalogue: catalogue, auto: true, records: records, fix: fix, following: true, signalAvailable: false, now: Date(timeIntervalSince1970: 1))
        #expect(model.output.shown == ["d", "a", "b"])
        #expect(model.locationUnavailable)

        let pending = DriveModeModel(screen: ScreenAwakeCoordinator(screen: DriveTestScreen()))
        let outside = TrackFix(latitude: 44.9, longitude: -60.9, accuracyM: 5, timestamp: Date(timeIntervalSince1970: 1))
        let inside = TrackFix(latitude: 44.995, longitude: -60.995, accuracyM: 5, timestamp: Date(timeIntervalSince1970: 2))
        pending.update(catalogue: catalogue, auto: true, records: records, fix: outside, following: true, now: Date(timeIntervalSince1970: 2))
        pending.update(catalogue: catalogue, auto: true, records: records, fix: inside, following: true, now: Date(timeIntervalSince1970: 2))
        #expect(pending.output.contained.isEmpty)
        catalogue.sheetIDs = ["a", "b", "c", "d"]
        pending.update(catalogue: catalogue, auto: true, records: records, fix: inside, following: true, signalAvailable: false, now: Date(timeIntervalSince1970: 2))
        #expect(pending.output.contained.isEmpty)
        let next = TrackFix(latitude: inside.latitude, longitude: inside.longitude, accuracyM: 5, timestamp: Date(timeIntervalSince1970: 3))
        pending.update(catalogue: catalogue, auto: true, records: records, fix: next, following: true, now: Date(timeIntervalSince1970: 3))
        #expect(pending.output.contained == ["a", "b", "c", "d"])
    }

    @Test func automaticDrapesRespectShownOrderAndRestoreRowState() throws {
        let context = try #require(CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage())
        func row(_ id: String, visible: Bool, alpha: CGFloat) -> UserMapsViewModel.Row {
            let record = UserMapRecord(id: id, name: id, pixelSize: .init(width: 2, height: 2), placement: .controlPoints([], method: .affine))
            return .init(record: record, isVisible: visible, opacity: alpha, preview: image)
        }
        let rows = [row("a", visible: false, alpha: 0.4), row("b", visible: true, alpha: 0.6), row("outside", visible: true, alpha: 0.8)]
        let original = rows.filter(\.isVisible).map { UserMapDrape(record: $0.record, image: image, alpha: $0.opacity) }
        let catalogue = DriveCatalogue(id: "cat", name: "Trip", sheetIDs: ["a", "b"], opacity: 0.7)
        let auto = DriveDrapeSelection.build(maps: original, rows: rows, catalogue: catalogue, auto: true, shown: ["a", "b"], opacity: 0.9)
        #expect(auto.map(\.record.id) == ["outside", "b", "a"])
        #expect(auto.map(\.alpha) == [0.8, 0.9, 0.9])
        let manual = DriveDrapeSelection.build(maps: original, rows: rows, catalogue: catalogue, auto: false, shown: [], opacity: 1)
        #expect(manual == original)
        #expect(!rows[0].isVisible)
    }

    @Test func scriptedSequenceMatchesSharedFirstFixAndExitCase() {
        // Same rectangle, fixes and shown arrays as the shared fixture's
        // "first fix and exit margin" case.
        let model = DriveModeModel(screen: ScreenAwakeCoordinator(screen: DriveTestScreen()))
        let points = [
            SessionControlPoint(id: "1", pixel: .init(x: 0, y: 0), map: .init(lat: 0.01, lng: 0)),
            SessionControlPoint(id: "2", pixel: .init(x: 100, y: 0), map: .init(lat: 0.01, lng: 0.01)),
            SessionControlPoint(id: "3", pixel: .init(x: 0, y: 100), map: .init(lat: 0, lng: 0)),
        ]
        let record = UserMapRecord(id: "a", name: "A", pixelSize: .init(width: 100, height: 100), placement: .controlPoints(points, method: .affine))
        let catalogue = DriveCatalogue(id: "cat", name: "Trip", sheetIDs: ["a"])
        for (index, lng, expected) in [(0, 0.005, ["a"]), (1, 0.012, ["a"]), (2, 0.012, [])] {
            let date = Date(timeIntervalSince1970: Double(index + 1))
            let fix = TrackFix(latitude: 0.005, longitude: lng, accuracyM: 10, timestamp: date)
            model.update(catalogue: catalogue, auto: true, records: [record], fix: fix, following: true, now: date)
            #expect(model.output.shown == expected)
        }
    }

    @Test func waitingAndPoorFixMessagesStayDistinct() {
        let model = DriveModeModel(screen: ScreenAwakeCoordinator(screen: DriveTestScreen()))
        let catalogue = DriveCatalogue(id: "cat", name: "Trip")
        model.setOn(true)
        model.update(catalogue: catalogue, auto: true, records: [], fix: nil, following: false)
        let paused = DriveStatusChip(model: model, catalogue: catalogue, rows: [], fix: nil, signalLost: false, failedSheetID: nil, autoEnabled: true, searching: false)
        #expect(paused.message == "Auto paused. Tap Follow.")
        let poor = TrackFix(latitude: 45, longitude: -61, accuracyM: 150, timestamp: Date())
        model.update(catalogue: catalogue, auto: true, records: [], fix: poor, following: true, now: poor.timestamp)
        let rough = DriveStatusChip(model: model, catalogue: catalogue, rows: [], fix: poor, signalLost: false, failedSheetID: nil, autoEnabled: true, searching: false)
        #expect(rough.message.contains("Location is rough"))
        let searching = DriveStatusChip(model: model, catalogue: catalogue, rows: [], fix: nil, signalLost: false, failedSheetID: nil, autoEnabled: true, searching: true)
        #expect(searching.message == "Waiting for location. Sheet not changed.")
        let good = TrackFix(latitude: 45, longitude: -61, accuracyM: 12, timestamp: poor.timestamp.addingTimeInterval(1))
        model.update(catalogue: catalogue, auto: true, records: [], fix: good, following: false, now: good.timestamp)
        model.update(catalogue: catalogue, auto: true, records: [], fix: good, following: true, now: good.timestamp)
        #expect(model.output.reason == .updated)
    }

    @Test func unplacedManualOverrideExplainsWhy() {
        let model = DriveModeModel(screen: ScreenAwakeCoordinator(screen: DriveTestScreen()))
        let unplaced = UserMapRecord(id: "a", name: "Unplaced map", pixelSize: .init(width: 10, height: 10), placement: .controlPoints([], method: .affine))
        let catalogue = DriveCatalogue(id: "cat", name: "Trip", sheetIDs: ["a"])
        model.update(catalogue: catalogue, auto: true, records: [unplaced], fix: nil, following: false)
        model.setVisible(true, id: "a")
        #expect(model.manualNotice?.contains("Unplaced map is not placed") == true)
    }

    @Test func cutSheetNoticeClearsWhenOrderMakesItVisible() {
        let model = DriveModeModel(screen: ScreenAwakeCoordinator(screen: DriveTestScreen()))
        let points = [
            SessionControlPoint(id: "1", pixel: .init(x: 0, y: 0), map: .init(lat: 45, lng: -61)),
            SessionControlPoint(id: "2", pixel: .init(x: 100, y: 0), map: .init(lat: 45, lng: -60.99)),
            SessionControlPoint(id: "3", pixel: .init(x: 0, y: 100), map: .init(lat: 44.99, lng: -61)),
        ]
        let records = ["a", "b", "c", "d"].map { UserMapRecord(id: $0, name: $0, pixelSize: .init(width: 100, height: 100), placement: .controlPoints(points, method: .affine)) }
        var catalogue = DriveCatalogue(id: "cat", name: "Trip", sheetIDs: ["a", "b", "c", "d"])
        let fix = TrackFix(latitude: 44.995, longitude: -60.995, accuracyM: 5, timestamp: Date())
        model.update(catalogue: catalogue, auto: true, records: records, fix: fix, following: true, now: fix.timestamp)
        model.setVisible(true, id: "d")
        #expect(model.manualNotice?.contains("d is outside the three-sheet limit") == true)
        catalogue.sheetIDs = ["d", "a", "b", "c"]
        model.update(catalogue: catalogue, auto: true, records: records, fix: fix, following: true, now: fix.timestamp)
        #expect(model.output.shown.contains("d"))
        #expect(model.manualNotice == nil)
    }

    @Test func chipNamesAContainedSheetInsteadOfAnOutsidePin() {
        let model = DriveModeModel(screen: ScreenAwakeCoordinator(screen: DriveTestScreen()))
        let points = [
            SessionControlPoint(id: "1", pixel: .init(x: 0, y: 0), map: .init(lat: 45, lng: -61)),
            SessionControlPoint(id: "2", pixel: .init(x: 100, y: 0), map: .init(lat: 45, lng: -60.99)),
            SessionControlPoint(id: "3", pixel: .init(x: 0, y: 100), map: .init(lat: 44.99, lng: -61)),
        ]
        let outside = points.map { point in
            var result = point
            result.map.lat += 1
            return result
        }
        let records = [
            UserMapRecord(id: "p", name: "Pinned", pixelSize: .init(width: 100, height: 100), placement: .controlPoints(outside, method: .affine)),
            UserMapRecord(id: "a", name: "Here A", pixelSize: .init(width: 100, height: 100), placement: .controlPoints(points, method: .affine)),
            UserMapRecord(id: "b", name: "Here B", pixelSize: .init(width: 100, height: 100), placement: .controlPoints(points, method: .affine)),
        ]
        let rows = records.map { UserMapsViewModel.Row(record: $0, isVisible: false, opacity: 1, preview: nil) }
        var catalogue = DriveCatalogue(id: "cat", name: "Trip", sheetIDs: ["p", "a", "b"])
        let fix = TrackFix(latitude: 44.995, longitude: -60.995, accuracyM: 5, timestamp: Date())
        model.update(catalogue: catalogue, auto: true, records: records, fix: fix, following: true, now: fix.timestamp)
        model.setVisible(true, id: "p")
        let chip = DriveStatusChip(model: model, catalogue: catalogue, rows: rows, fix: fix, signalLost: false, failedSheetID: nil, autoEnabled: true, searching: false)
        #expect(chip.message.contains("Here A"))
        #expect(chip.message.contains("2 sheets here"))
        #expect(!chip.message.contains("Pinned"))
        catalogue.sheetIDs = ["p", "a"]
        model.update(catalogue: catalogue, auto: true, records: records, fix: fix, following: true, now: fix.timestamp)
        let single = DriveStatusChip(model: model, catalogue: catalogue, rows: rows, fix: fix, signalLost: false, failedSheetID: nil, autoEnabled: true, searching: false)
        #expect(single.message == "Trip · Here A")
    }
}
