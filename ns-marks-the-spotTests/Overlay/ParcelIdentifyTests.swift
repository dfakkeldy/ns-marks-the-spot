import Foundation
import GeoCore
import MapCatalog
import NSDataServices
import Testing

@testable import ns_marks_the_spot

/// Tapping the map to ask what parcel is underneath.
///
/// The assertions are mostly about words, because that is where this can go
/// wrong: every unsuccessful lookup draws nothing, and only the message
/// separates the one that means there is no parcel from the several that mean
/// the question went unanswered.
///
/// Each test answers on its own stub channel — the NSPRD host comes from the
/// catalog, so it is the same for every test here and keying on it would have
/// tests running side by side overwrite each other's answers.
@MainActor
@Suite("Parcel identify")
struct ParcelIdentifyTests {
    /// A view model whose parcel lookups are answered on `channel`, and only
    /// there. Stubbing and session-building are one call so a test cannot
    /// register answers on one channel and send requests down another.
    private static func viewModel(
        _ channel: String,
        answering responses: [(String, StubURLProtocol.Response)],
        licence: ProvinceLicenceState = .accepted,
        zoomLevel: Int = 16,
        showingParcels: Bool = true
    ) -> OverlayViewModel {
        StubURLProtocol.stub(channel: channel, matching: responses)
        let viewModel = OverlayViewModel.forTesting(
            installing: [.nsprd],
            licence: licence,
            zoomLevel: zoomLevel,
            parcelFetcher: ParcelFetcher(
                transport: .urlSession(StubURLProtocol.session(channel: channel))
            ),
            // Both fetchers answer on the one channel, matched by needle, so a
            // test can watch an address search and the parcel lookup it leads
            // to as the single sequence the user sees.
            civicFetcher: CivicAddressFetcher(
                transport: .urlSession(StubURLProtocol.session(channel: channel))
            ),
            // On the channel too, and not for its answers: selecting a parcel
            // starts this lookup, and an unstubbed one would send a test's
            // twenty-two NSTDB requests at the live services.
            contextFetcher: ParcelContextFetcher(
                transport: .urlSession(StubURLProtocol.session(channel: channel))
            )
        )
        // Restricted layers install hidden, so this is what turns parcels on —
        // and with an unanswered licence it deliberately does not, which is the
        // state `anUnansweredLicenceIsExplained…` runs in.
        if viewModel.layers.first(where: { $0.id == LayerID.nsprd.rawValue })?.isVisible
            != showingParcels {
            viewModel.toggleVisibility(LayerID.nsprd.rawValue)
        }
        return viewModel
    }

    private static func viewModel(
        _ channel: String,
        answering response: StubURLProtocol.Response,
        licence: ProvinceLicenceState = .accepted,
        zoomLevel: Int = 16,
        showingParcels: Bool = true
    ) -> OverlayViewModel {
        viewModel(
            channel,
            answering: [("", response)],
            licence: licence,
            zoomLevel: zoomLevel,
            showingParcels: showingParcels
        )
    }

    /// One parcel with a triangle for a boundary. Three distinct corners is the
    /// least `ParcelResponse` accepts as something that encloses ground.
    private static func parcel(pid: String) -> StubURLProtocol.Response {
        .success(Data("""
        {
          "type": "FeatureCollection",
          "features": [
            {
              "properties": {"PID": "\(pid)", "SHAPE.AREA": 11057.27},
              "geometry": {
                "type": "Polygon",
                "coordinates": [[[-63.5, 44.6], [-63.4, 44.6], [-63.4, 44.7], [-63.5, 44.6]]]
              }
            }
          ]
        }
        """.utf8))
    }

    private static let noParcels = StubURLProtocol.Response.success(Data("""
    {"type": "FeatureCollection", "features": []}
    """.utf8))

    /// A boundary the service returned without a PID on it.
    private static let unidentifiedParcel = StubURLProtocol.Response.success(Data("""
    {
      "type": "FeatureCollection",
      "features": [
        {
          "properties": {"SHAPE.AREA": 11057.27},
          "geometry": {
            "type": "Polygon",
            "coordinates": [[[-63.5, 44.6], [-63.4, 44.6], [-63.4, 44.7], [-63.5, 44.6]]]
          }
        }
      ]
    }
    """.utf8))

    /// Two parcels answering one point, as happens on a shared boundary.
    private static let twoParcels = StubURLProtocol.Response.success(Data("""
    {
      "type": "FeatureCollection",
      "features": [
        {
          "properties": {"PID": "11111111", "SHAPE.AREA": 11057.27},
          "geometry": {
            "type": "Polygon",
            "coordinates": [[[-63.5, 44.6], [-63.4, 44.6], [-63.4, 44.7], [-63.5, 44.6]]]
          }
        },
        {
          "properties": {"PID": "22222222", "SHAPE.AREA": 9000.0},
          "geometry": {
            "type": "Polygon",
            "coordinates": [[[-63.5, 44.6], [-63.4, 44.7], [-63.5, 44.7], [-63.5, 44.6]]]
          }
        }
      ]
    }
    """.utf8))

    /// The reply carried something. Calling that "no parcel here" would turn a
    /// PID this build could not read into a statement about the ground.
    @Test func aBoundaryWithNoReadablePIDIsNotAMissingParcel() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: Self.unidentifiedParcel)
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 44.65, longitude: -63.45)
        await viewModel.awaitParcelLookup()

        #expect(
            viewModel.parcelMessage
                == "NSPRD returned a boundary at that point with no readable PID."
        )
        #expect(viewModel.parcels.selectedPID == nil)
    }

    /// Which parcel ArcGIS lists first is not evidence of which parcel the
    /// point is in. One is selected so there is something to look at; the words
    /// say it was not a determination.
    @Test func parcelsMeetingAtAPointAreNotSettledByListOrder() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: Self.twoParcels)
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 44.65, longitude: -63.45)
        await viewModel.awaitParcelLookup()

        #expect(viewModel.parcels.selectedPID == "11111111")
        #expect(viewModel.parcelMessage?.contains("2 parcels meet at that point") == true)
        #expect(viewModel.parcelMessage?.contains("not a determination") == true)
    }

    @Test func tappingAParcelSelectsAndDrawsIt() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: Self.parcel(pid: "50334317"))
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 44.65, longitude: -63.45)
        await viewModel.awaitParcelLookup()

        #expect(viewModel.parcels.selectedPID == "50334317")
        #expect(viewModel.parcels.shapes.map(\.role) == [.selected])
        #expect(viewModel.parcelMessage == "PID 50334317 selected.")
    }

    @Test func tappingWhereThereIsNoParcelSaysSo() async {
        // The one message allowed to claim there is nothing there, and it is
        // reachable only from the service answering with an empty collection.
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: Self.noParcels)
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 44.65, longitude: -63.45)
        await viewModel.awaitParcelLookup()

        #expect(viewModel.parcelMessage == "No NSPRD parcel was found at that point.")
        #expect(viewModel.parcels.selectedPID == nil)
    }

    /// Four ways of not getting an answer: the service refused, the network was
    /// gone, the reply was an ArcGIS error under a 200, and the reply was not
    /// JSON at all. None of them is evidence about the ground, so all four have
    /// to reach the user as the same sentence — and it must not be the one that
    /// says there is no parcel.
    @Test(arguments: [
        ("a refusal", StubURLProtocol.Response.status(500)),
        ("no network", .failure(.notConnectedToInternet)),
        ("an ArcGIS error under a 200", .success(Data(#"{"error":{"code":400,"message":"no"}}"#.utf8))),
        ("a reply that is not JSON", .success(Data("<html>502</html>".utf8))),
    ])
    func aServiceThatCannotBeReachedNeverSaysThereIsNoParcel(
        _ label: String, response: StubURLProtocol.Response
    ) async {
        let channel = "\(#function)-\(label)"
        let viewModel = Self.viewModel(channel, answering: response)
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 44.65, longitude: -63.45)
        await viewModel.awaitParcelLookup()

        #expect(viewModel.parcelMessage == "The Province parcel lookup is unavailable right now.")
        #expect(viewModel.parcels.selectedPID == nil)
    }

    @Test func aTapOnAMapZoomedTooFarOutIsNotALookup() async {
        // At province scale a fingertip covers kilometres. Answering with
        // whichever parcel happened to be under it would be a guess presented
        // as an identification.
        let channel = #function
        let viewModel = Self.viewModel(
            channel, answering: Self.parcel(pid: "50334317"), zoomLevel: 8
        )
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 44.65, longitude: -63.45)
        await viewModel.awaitParcelLookup()

        #expect(StubURLProtocol.requestCount(channel: channel) == 0)
        #expect(viewModel.parcelMessage == nil)
    }

    @Test func aTapWithTheParcelLayerOffIsNotALookup() async {
        let channel = #function
        let viewModel = Self.viewModel(
            channel, answering: Self.parcel(pid: "50334317"), showingParcels: false
        )
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 44.65, longitude: -63.45)
        await viewModel.awaitParcelLookup()

        #expect(StubURLProtocol.requestCount(channel: channel) == 0)
    }

    @Test func aSecondTapReplacesTheFirstRatherThanRacingIt() async {
        // Two taps, two different parcels, matched on the coordinate in the
        // query string. If the first tap's answer could still land, the map
        // would select a parcel the user has already moved away from — and the
        // message would name it.
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [
            ("-63.45", Self.parcel(pid: "11111111")),
            ("11111111", Self.parcel(pid: "11111111")),
            ("-63.46", Self.parcel(pid: "22222222")),
            ("22222222", Self.parcel(pid: "22222222")),
        ])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 44.65, longitude: -63.45)
        viewModel.identifyParcel(latitude: 44.66, longitude: -63.46)
        await viewModel.awaitParcelLookup()

        #expect(viewModel.parcels.selectedPID == "22222222")
        #expect(viewModel.parcelMessage == "PID 22222222 selected.")
    }

    @Test func searchingAPIDAlreadyLoadedDoesNotAskAgain() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: Self.parcel(pid: "50334317"))
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 44.65, longitude: -63.45)
        await viewModel.awaitParcelLookup()
        let requestsAfterTap = StubURLProtocol.requestCount(channel: channel)

        viewModel.searchParcel("50334317")
        await viewModel.awaitParcelLookup()

        #expect(StubURLProtocol.requestCount(channel: channel) == requestsAfterTap)
        #expect(viewModel.parcelMessage == "PID 50334317 selected.")
    }

    @Test func searchingAPIDWithNoRecordIsNotAnOutage() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: Self.noParcels)
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("50334317")
        await viewModel.awaitParcelLookup()

        #expect(viewModel.parcelMessage == "No NSPRD parcel was found for that PID.")
    }

    // MARK: - Civic addresses

    @Test func typingAnIncompleteAddressSuggestsWithoutSelectingAParcel() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [("tntn-er5g", Self.twoAddresses)])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.editSearchText("1234 Bar")
        #expect(StubURLProtocol.requestCount(channel: channel) == 0)
        #expect(viewModel.parcelMessage == nil)
        await viewModel.awaitAddressSearch()

        #expect(viewModel.addressResults.map(\.pntid) == ["1001"])
        #expect(viewModel.parcels.selectedPID == nil)
        #expect(viewModel.searchText == "1234 Bar")
        #expect(StubURLProtocol.requestCount(channel: channel) == 1)
    }

    @Test func rapidTypingOnlyRequestsTheLatestAddress() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [("tntn-er5g", Self.twoAddresses)])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.editSearchText("1235 Bar")
        viewModel.editSearchText("1234 Bar")
        await viewModel.awaitAddressSearch()

        #expect(viewModel.addressResults.map(\.pntid) == ["1001"])
        #expect(StubURLProtocol.requestCount(channel: channel) == 1)
    }

    @Test(arguments: ["", "Ba", "12345678", "123-4567",
        "https://kinnokilabs.com/apps/nsmarksthespot/map/?position=46.1,-61.3,12"])
    func changingToNonAddressInputCancelsPendingSuggestions(_ text: String) async {
        let channel = #function + text
        let viewModel = Self.viewModel(channel, answering: [("tntn-er5g", Self.twoAddresses)])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.editSearchText("1234 Bar")
        viewModel.editSearchText(text)
        await viewModel.awaitAddressSearch()

        #expect(viewModel.addressResults.isEmpty)
        #expect(viewModel.parcels.selectedPID == nil)
        #expect(!viewModel.isSearchingAddresses)
        #expect(StubURLProtocol.requestCount(channel: channel) == 0)
    }

    @Test func submittingImmediatelyReplacesThePendingSuggestion() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [("tntn-er5g", Self.twoAddresses)])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.editSearchText("Barrington Street")
        viewModel.submitSearch()
        #expect(viewModel.isSearchingAddresses)
        await viewModel.awaitAddressSearch()

        #expect(viewModel.addressResults.count == 2)
        #expect(StubURLProtocol.requestCount(channel: channel) == 1)
    }

    /// Two civic points on the same road, which is why a search lists rather
    /// than jumps: picking one for the user would present a guess as an answer.
    private static let twoAddresses = StubURLProtocol.Response.success(Data("""
    {
      "type": "FeatureCollection",
      "features": [
        {
          "geometry": {"type": "Point", "coordinates": [-63.5741, 44.6462]},
          "properties": {
            "pntid": "1001", "civicnum": "1234", "strname": "Barrington",
            "strsuffix": "Street", "comm": "Halifax", "mun": "Halifax",
            "county": "Halifax"
          }
        },
        {
          "geometry": {"type": "Point", "coordinates": [-63.5748, 44.6470]},
          "properties": {
            "pntid": "1002", "civicnum": "1236", "strname": "Barrington",
            "strsuffix": "Street", "comm": "Halifax", "mun": "Halifax",
            "county": "Halifax"
          }
        }
      ]
    }
    """.utf8))

    private static let noAddresses = StubURLProtocol.Response.success(Data("""
    {"type": "FeatureCollection", "features": []}
    """.utf8))

    @Test func typingAnAddressListsTheMatchesWithoutAskingTheProvince() async {
        // The address file and the parcel register are separate records. A
        // search shows what the file has; it does not yet claim a parcel.
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [
            ("tntn-er5g", Self.twoAddresses),
            ("nsgiwa", Self.parcel(pid: "50334317")),
        ])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("Barrington Street")
        await viewModel.awaitAddressSearch()

        #expect(viewModel.addressResults.map(\.pntid) == ["1001", "1002"])
        #expect(viewModel.addressResults.first?.label == "1234 Barrington Street, Halifax")
        #expect(viewModel.parcelMessage == nil)
        #expect(viewModel.parcels.selectedPID == nil)
    }

    /// Socrata's full-text search answers a civic number generously — asking
    /// for 1234 returns the neighbours too — so the number the user typed has
    /// to narrow the list. A search for one house that lists the house next
    /// door invites selecting the wrong parcel.
    @Test func aCivicNumberNarrowsTheListToTheHouseTyped() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [
            ("tntn-er5g", Self.twoAddresses),
            ("nsgiwa", Self.parcel(pid: "50334317")),
        ])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("1234 Barrington Street")
        await viewModel.awaitAddressSearch()

        #expect(viewModel.addressResults.map(\.pntid) == ["1001"])
    }

    @Test func choosingAnAddressAsksTheProvinceWhatParcelIsUnderIt() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [
            ("tntn-er5g", Self.twoAddresses),
            ("nsgiwa", Self.parcel(pid: "50334317")),
        ])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("1234 Barrington Street")
        await viewModel.awaitAddressSearch()
        let chosen = viewModel.addressResults[0]
        viewModel.selectAddress(chosen)
        await viewModel.awaitParcelLookup()

        #expect(viewModel.parcels.selectedPID == "50334317")
        #expect(viewModel.parcelMessage == "PID 50334317 selected.")
        // The list closes on the choice: leaving it open would keep offering
        // the alternatives as though nothing had been decided.
        #expect(viewModel.addressResults.isEmpty)
    }

    /// The Civic Address File is Open-Government-Licence data. Gating it behind
    /// the Province licence would deny a user open data on the strength of an
    /// agreement that does not cover it.
    @Test func anAddressSearchWorksWithoutTheProvinceLicence() async {
        let channel = #function
        let viewModel = Self.viewModel(
            channel,
            answering: [("tntn-er5g", Self.twoAddresses)],
            licence: .unknown,
            showingParcels: false
        )
        defer { StubURLProtocol.clear(channel: channel) }

        // The road without a number: a search that names one is ranked down to
        // the addresses carrying it, and this test is about the licence rather
        // than about the ranking.
        viewModel.searchParcel("Barrington Street")
        await viewModel.awaitAddressSearch()

        #expect(viewModel.addressResults.count == 2)
    }

    @Test func aSearchThatMatchesNothingSaysTheFileWasSearched() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [("tntn-er5g", Self.noAddresses)])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("Nonesuch Road")
        await viewModel.awaitAddressSearch()

        #expect(viewModel.parcelMessage == "No mapped civic address matched that search.")
        #expect(viewModel.addressResults.isEmpty)
    }

    /// The address equivalent of the parcel outage rule: an unanswered question
    /// is not an absent address, and must not be worded as one.
    @Test(arguments: [
        ("a refusal", StubURLProtocol.Response.status(500)),
        ("no network", .failure(.notConnectedToInternet)),
        ("a reply that is not JSON", .success(Data("<html>502</html>".utf8))),
    ])
    func anAddressFileThatCannotBeReachedNeverSaysTheAddressIsAbsent(
        _ label: String, response: StubURLProtocol.Response
    ) async {
        let channel = "\(#function)-\(label)"
        let viewModel = Self.viewModel(channel, answering: [("tntn-er5g", response)])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("1234 Barrington Street")
        await viewModel.awaitAddressSearch()

        #expect(viewModel.parcelMessage == "Civic address search is unavailable right now.")
        #expect(viewModel.addressResults.isEmpty)
    }

    /// Digits of the wrong length were meant as a PID. Searching them as an
    /// address would answer "no mapped civic address matched", which reads as a
    /// missing property rather than as a mistyped identifier.
    @Test func digitsThatAreNotAPIDAskForAPIDRatherThanSearchingAddresses() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: Self.parcel(pid: "50334317"))
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("1234567")
        await viewModel.awaitAddressSearch()

        #expect(viewModel.parcelMessage == "Enter an 8-digit Nova Scotia parcel ID.")
        #expect(StubURLProtocol.requestCount(channel: channel) == 0)
    }

    @Test func twoCharactersIsTooLittleToSearchOn() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: Self.parcel(pid: "50334317"))
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("Ba")
        await viewModel.awaitAddressSearch()

        #expect(viewModel.parcelMessage == "Enter at least three characters of a civic address.")
        #expect(StubURLProtocol.requestCount(channel: channel) == 0)
    }

    /// The field is the user's statement of what they are asking about. A
    /// result list left standing over changed text offers addresses that no
    /// longer match the question.
    @Test func typingAgainDropsTheResultsOfTheSearchBeforeIt() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [("tntn-er5g", Self.twoAddresses)])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.editSearchText("Barrington Street")
        viewModel.submitSearch()
        await viewModel.awaitAddressSearch()
        #expect(viewModel.addressResults.count == 2)

        viewModel.editSearchText("Barrington Stree")

        #expect(viewModel.addressResults.isEmpty)
        #expect(viewModel.parcelMessage == nil)
    }

    /// The user asked about an address, so the field keeps saying the address.
    /// Replacing it with the PID it resolved to hides which of the listed
    /// addresses is the one on screen.
    @Test func choosingAnAddressLeavesItInTheFieldRatherThanThePID() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [
            ("tntn-er5g", Self.twoAddresses),
            ("nsgiwa", Self.parcel(pid: "50334317")),
        ])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.editSearchText("1234 Barrington Street")
        viewModel.submitSearch()
        await viewModel.awaitAddressSearch()
        viewModel.selectAddress(viewModel.addressResults[0])
        await viewModel.awaitParcelLookup()

        #expect(viewModel.parcels.selectedPID == "50334317")
        #expect(viewModel.searchText == "1234 Barrington Street, Halifax")
    }

    /// A tap identifies a parcel rather than an address, so there the field
    /// takes the PID.
    @Test func tappingTheMapPutsThePIDInTheField() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: Self.parcel(pid: "50334317"))
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 44.65, longitude: -63.45)
        await viewModel.awaitParcelLookup()

        #expect(viewModel.searchText == "50334317")
    }

    /// A cancelled task returns at its cancellation guard without running the
    /// line that would clear the flag, so cancelling has to clear it.
    @Test func abandoningAnAddressSearchStopsSayingItIsSearching() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [
            ("tntn-er5g", Self.twoAddresses),
            ("nsgiwa", Self.parcel(pid: "50334317")),
        ])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("1234 Barrington Street")
        #expect(viewModel.isSearchingAddresses)
        viewModel.searchParcel("50334317")

        #expect(!viewModel.isSearchingAddresses)
        await viewModel.awaitParcelLookup()
        #expect(!viewModel.isSearchingAddresses)
    }

    @Test func clearingTheFieldSaysNothingAtAll() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [("tntn-er5g", Self.noAddresses)])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("Nonesuch Road")
        await viewModel.awaitAddressSearch()
        #expect(viewModel.parcelMessage != nil)

        viewModel.searchParcel("")
        await viewModel.awaitAddressSearch()

        // An emptied field is a search abandoned, not a search that failed.
        #expect(viewModel.parcelMessage == nil)
    }

    @Test func anUnansweredLicenceIsExplainedRatherThanReportedAsAnOutage() async {
        let channel = #function
        let viewModel = Self.viewModel(
            channel, answering: Self.parcel(pid: "50334317"), licence: .unknown
        )
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.searchParcel("50334317")
        await viewModel.awaitParcelLookup()

        #expect(StubURLProtocol.requestCount(channel: channel) == 0)
        #expect(viewModel.parcelMessage == "Accept the Province data licence to look up parcels.")
    }

    private static let splitPiece1 = StubURLProtocol.Response.success(Data("""
    {
      "type": "FeatureCollection",
      "features": [
        {
          "properties": {"PID": "50203256", "SHAPE.AREA": 10000.0},
          "geometry": {
            "type": "Polygon",
            "coordinates": [[[-61.5, 45.7], [-61.499, 45.7], [-61.499, 45.701], [-61.5, 45.701], [-61.5, 45.7]]]
          }
        }
      ]
    }
    """.utf8))

    private static let splitBothPieces = StubURLProtocol.Response.success(Data("""
    {
      "type": "FeatureCollection",
      "features": [
        {
          "properties": {"PID": "50203256", "SHAPE.AREA": 10000.0},
          "geometry": {
            "type": "Polygon",
            "coordinates": [[[-61.5, 45.7], [-61.499, 45.7], [-61.499, 45.701], [-61.5, 45.701], [-61.5, 45.7]]]
          }
        },
        {
          "properties": {"PID": "50203256", "SHAPE.AREA": 25000.0},
          "geometry": {
            "type": "Polygon",
            "coordinates": [[[-61.5, 45.72], [-61.498, 45.72], [-61.498, 45.722], [-61.5, 45.722], [-61.5, 45.72]]]
          }
        }
      ]
    }
    """.utf8))

    @Test func tappingOnePieceOfASplitParcelFetchesAllPiecesAndShowsWholeArea() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [
            ("esriGeometryPoint", Self.splitPiece1),
            ("50203256", Self.splitBothPieces),
            ("", Self.noParcels),
        ])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 45.7005, longitude: -61.4995)
        await viewModel.awaitParcelLookup()

        #expect(viewModel.parcels.selectedPID == "50203256")
        #expect(viewModel.parcels.selectedFeatures.count == 2)
        #expect(viewModel.parcels.holdsComplete(pid: "50203256"))
        #expect(viewModel.inspection?.mappedArea?.squareMetres == 35_000)
        #expect(viewModel.inspection?.mappedArea?.label == "8.65 acres")
        #expect(viewModel.inspection?.boundaryNotice == nil)

        // A later PID search uses the complete cache without sending another PID request.
        let pidRequestsAfterTap = StubURLProtocol.requestCount(channel: channel, matching: "50203256")
        #expect(pidRequestsAfterTap == 1)
        viewModel.searchParcel("50203256")
        await viewModel.awaitParcelLookup()
        #expect(StubURLProtocol.requestCount(channel: channel, matching: "50203256") == 1)
        #expect(viewModel.inspection?.mappedArea?.label == "8.65 acres")
    }

    @Test func failedSplitParcelFollowUpShowsPartialNoticeAndAllowsPIDSearchRecovery() async {
        let channel = #function
        let viewModel = Self.viewModel(channel, answering: [
            ("esriGeometryPoint", Self.splitPiece1),
            ("50203256", .status(500)),
            ("", Self.noParcels),
        ])
        defer { StubURLProtocol.clear(channel: channel) }

        viewModel.identifyParcel(latitude: 45.7005, longitude: -61.4995)
        await viewModel.awaitParcelLookup()

        // Piece 1 is shown with an explicit partial-boundary notice, and the PID
        // is NOT marked complete.
        #expect(viewModel.parcels.selectedPID == "50203256")
        #expect(viewModel.parcels.selectedFeatures.count == 1)
        #expect(!viewModel.parcels.holdsComplete(pid: "50203256"))
        #expect(viewModel.inspection?.mappedArea?.label == "2.47 acres")
        #expect(viewModel.inspection?.boundaryNotice?.contains("Only the boundary at the tapped point") == true)

        // Once the service answers, searching by PID fetches both pieces and clears the notice.
        StubURLProtocol.stub(channel: channel, matching: [
            ("50203256", Self.splitBothPieces),
            ("", Self.noParcels),
        ])
        viewModel.searchParcel("50203256")
        await viewModel.awaitParcelLookup()

        #expect(viewModel.parcels.selectedFeatures.count == 2)
        #expect(viewModel.parcels.holdsComplete(pid: "50203256"))
        #expect(viewModel.inspection?.mappedArea?.squareMetres == 35_000)
        #expect(viewModel.inspection?.mappedArea?.label == "8.65 acres")
        #expect(viewModel.inspection?.boundaryNotice == nil)
    }
}
