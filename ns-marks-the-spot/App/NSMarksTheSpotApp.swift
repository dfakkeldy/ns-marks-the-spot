import SwiftUI

@main
struct NSMarksTheSpotApp: App {
    let container = AppContainer.forLaunch()

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("UITestMode") && ProcessInfo.processInfo.arguments.contains("UITestDriveOverlap") {
                DriveOverlapTestHarness()
            } else if ProcessInfo.processInfo.arguments.contains("UITestMode") && ProcessInfo.processInfo.arguments.contains("UITestDriveNoOverlap") {
                DriveOverlapTestHarness(shouldOverlap: false)
            } else if ProcessInfo.processInfo.arguments.contains("UITestMode") && ProcessInfo.processInfo.arguments.contains("UITestNarrowDrive") {
                mainMap
                    .frame(width: 380, height: 300)
                    .clipped()
                    .background {
                        // An accessibility container expands to include its
                        // children. Measure the fixed fixture independently.
                        Rectangle()
                            .fill(.primary.opacity(0.01))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Narrow drive map bounds")
                            .accessibilityIdentifier("narrow-drive-map-bounds")
                    }
            } else {
                mainMap
            }
            #else
            mainMap
            #endif
        }
    }

    private var mainMap: some View {
            // Everything here comes off the container, which owns one set of
            // view models for the life of the process. This closure is a
            // description SwiftUI may re-evaluate — a backgrounded scene
            // reconnects through it — and constructing view models inline
            // here re-ran session restore against the live map every time.
            MapContainerView(
                controller: container.mapController,
                overlayViewModel: container.overlayViewModel,
                viewportFeatureViewModel: container.viewportFeatureViewModel,
                taxSaleViewModel: container.taxSaleViewModel,
                historicalViewModel: container.historicalTaxSaleViewModel,
                navigationModel: container.navigationModel,
                offlineAreasViewModel: container.offlineAreasViewModel,
                driveCataloguesViewModel: container.driveCataloguesViewModel,
                screenAwakeCoordinator: container.screenAwakeCoordinator,
                // Both off the container, which read the checkpoint before any
                // view existed and owns the recorder a Lock Screen button can
                // reach without one.
                recorder: container.trackRecorder,
                restoredWalk: container.restoredWalk
            )
            // Lent down rather than passed through four views that have no use
            // for it. The georeferencer is the only screen that draws official
            // layers outside the main map, and it must draw them through the
            // app's own cache and clearance.
            .environment(\.georeferenceReferences, container.georeferenceReferences)
    }
}
