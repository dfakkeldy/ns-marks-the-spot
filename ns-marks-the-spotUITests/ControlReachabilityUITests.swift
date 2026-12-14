import XCTest

/// Whether the map's own controls can be reached on a phone held sideways.
///
/// The right-hand rail runs to ten 44-point targets. In landscape that is
/// taller than the screen, and the ones that fall off the end are Offline
/// Maps, Save Area and More — the saved ground and the route to every licence
/// gate. Layers opens the rail, so there it has to be reachable on the way
/// back. This is the automated half of that claim; the panel is a
/// human check.
final class ControlReachabilityUITests: XCTestCase {
    private let timeout: TimeInterval = 15

    /// The three at the bottom of the rail, which are the ones that fall off
    /// the end of a landscape screen. Share, print and the sources sheet live
    /// inside "More Map Actions" now, so the menu control is the reachable
    /// thing.
    private let endOfRail = ["Offline Maps", "Save Area", "More Map Actions"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() {
        attachUIFailure()
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    @MainActor
    func testTheControlsAtTheBottomOfTheColumnAreReachableInLandscape() throws {
        let app = XCUIApplication.launchedForUITests()
        XCTAssertTrue(app.buttons["Current Location"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.rotate(to: .landscapeLeft), "the app never turned sideways")

        let rail = app.scrollViews["map-control-rail"]
        XCTAssertTrue(rail.waitForExistence(timeout: timeout), "there is no control rail")

        // Each of the three, one at a time. They cannot all be on screen at
        // once in landscape, which is the reason the rail scrolls at all, so
        // what is asserted is that each has a route rather than that they
        // share a moment.
        for name in endOfRail {
            let control = app.buttons[name]
            XCTAssertTrue(control.exists, "\(name) left the hierarchy in landscape")
            XCTAssertTrue(
                app.scroll(control, into: rail, fullyVisible: true),
                "\(name) cannot be reached in landscape"
            )
        }

        // And the route ends somewhere. Opening the panel is the claim the
        // Layers control makes, from a rail that has just been scrolled to its
        // other end.
        let layers = app.buttons["toggle-layers-menu"]
        // Dragged from the middle of the rail rather than swiped: a swipe down
        // starts near the top of a landscape screen, and the system takes it
        // for Control Center and covers the app.
        for _ in 0..<6 where !rail.frame.contains(layers.frame) {
            rail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).press(
                forDuration: 0.05,
                thenDragTo: rail.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
            )
        }
        XCTAssertTrue(
            rail.frame.contains(layers.frame) && layers.isHittable,
            "Layers cannot be reached again from the bottom of the rail"
        )
        XCTAssertTrue(layers.waitForStableFrame(in: rail), "Layers did not settle inside the rail")
        layers.tapRetryingSystemCancel()
        XCTAssertTrue(
            waitForUI { layers.value as? String == "Open" },
            "the Layers button did not accept the tap"
        )
        XCTAssertTrue(
            app.buttons["Close layers menu"].waitForHittable(timeout: 30),
            "the layers panel did not open from landscape"
        )
    }

    /// The top of the rail must not be cut off by the same scrolling that
    /// makes its bottom reachable.
    @MainActor
    func testTheTopOfTheColumnIsOnScreenInPortrait() throws {
        let app = XCUIApplication.launchedForUITests()
        XCTAssertTrue(app.buttons["Current Location"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.rotate(to: .portrait), "the app never stood up")

        XCTAssertTrue(
            app.buttons["Current Location"].waitForHittable(timeout: timeout),
            "the first control is not on screen"
        )
        for name in ["toggle-layers-menu", "More Map Actions"] {
            XCTAssertTrue(
                app.buttons[name].waitForHittable(timeout: timeout),
                "\(name) is not on screen in portrait"
            )
        }
    }

    /// Every control the resting map offers, in the order it offers them.
    private let rail = [
        "Current Location", "Layers",
        "Turn drive mode on", "Mark My Location", "Record a Track",
        "Measure Distance", "Measure Area",
        "Offline Maps", "Save Area", "More Map Actions",
    ]

    /// The whole rail, by the names VoiceOver says, each a full target, in
    /// order and clear of the next. And the rest of the resting screen with it:
    /// the search field, both readings, and the credit with its caveat.
    ///
    /// At the largest text size too, where a control that only grew would push
    /// the others off and one that only stayed put would shrink beside its text.
    @MainActor
    func testEveryMapControlIsNamedOrderedAndLargeEnough() throws {
        for textSize in [nil, "UICTContentSizeCategoryAccessibilityXXXL"] {
            let size = textSize ?? "the default size"
            let app = XCUIApplication.launchedForUITests(textSize: textSize)
            XCTAssertTrue(app.buttons["map-position-readout"].waitForExistence(timeout: 30))

            var previous: (name: String, frame: CGRect)?
            for name in rail {
                let control = app.buttons[name]
                XCTAssertTrue(control.exists, "\(name) is missing at \(size)")
                let frame = control.frame
                // Half a point of tolerance for a frame read off a pixel grid.
                XCTAssertGreaterThanOrEqual(frame.width, 43.5, "\(name) at \(size)")
                XCTAssertGreaterThanOrEqual(frame.height, 43.5, "\(name) at \(size)")
                if let previous {
                    XCTAssertGreaterThanOrEqual(
                        frame.minY, previous.frame.maxY - 0.5,
                        "\(name) is not below \(previous.name) at \(size)"
                    )
                }
                previous = (name, frame)
            }

            let window = app.windows.firstMatch.frame
            let railFrame = app.scrollViews["map-control-rail"].frame
            let search = app.textFields["PID, address or shared link"]
            XCTAssertTrue(search.exists, "there is no search field at \(size)")
            XCTAssertFalse(search.frame.intersects(railFrame), "search is under the rail at \(size)")
            for name in ["map-position-readout", "map-scale-readout", "map-attribution"] {
                let element = app.buttons[name]
                XCTAssertTrue(element.exists, "\(name) is missing at \(size)")
                XCTAssertGreaterThanOrEqual(element.frame.height, 43.5, "\(name) at \(size)")
                XCTAssertTrue(window.contains(element.frame), "\(name) is off screen at \(size)")
                XCTAssertFalse(
                    element.frame.intersects(railFrame), "\(name) is under the rail at \(size)"
                )
            }
            XCTAssertTrue(
                app.buttons["map-attribution"].label.hasSuffix("Boundaries are not a survey"),
                "the credit lost its caveat: \(app.buttons["map-attribution"].label)"
            )
            app.terminate()
        }
    }

    /// The way out of area selection is outside the scrolling part of the
    /// rail, so a rail that was scrolled down cannot hide it.
    @MainActor
    func testTheWayOutOfAreaSelectionIsOnScreen() throws {
        let app = XCUIApplication.launchedForUITests()
        let rail = app.scrollViews["map-control-rail"]
        XCTAssertTrue(rail.waitForExistence(timeout: timeout))

        let saveArea = app.buttons["Save Area"]
        XCTAssertTrue(app.scroll(saveArea, into: rail), "Save Area cannot be reached")
        saveArea.tapRetryingSystemCancel()

        for name in ["Use Visible Map", "Cancel"] {
            XCTAssertTrue(
                app.buttons[name].waitForHittable(timeout: timeout),
                "\(name) is not reachable while an area is being chosen"
            )
        }

        // And the rest of the rail reads as switched off while it is up. The
        // whole scrolling column is out of the gesture path in this mode, but
        // a control that is merely inert still announces as available: one
        // button offering itself in a column of dimmed ones reads as the one
        // thing still on offer, and taps on it do nothing.
        let offlineMaps = app.buttons["Offline Maps"]
        XCTAssertTrue(
            offlineMaps.exists,
            "Offline Maps left the hierarchy while an area is being chosen"
        )
        XCTAssertFalse(
            offlineMaps.isEnabled,
            "Offline Maps still reads as available while an area is being chosen"
        )

        app.buttons["Cancel"].tapRetryingSystemCancel()
        XCTAssertTrue(
            app.buttons["Use Visible Map"].waitForNonExistence(timeout: timeout),
            "area selection did not end"
        )
    }
}
