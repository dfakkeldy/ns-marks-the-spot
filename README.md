<img src="docs/assets/app-icon.svg" alt="" width="96" height="96" align="right">

# NS Marks The Spot

Open-source tools for overlaying georeferenced historical Nova Scotia maps and
property evidence on modern maps. The browser map under `web/` is the current
product focus. The native iPhone and iPad app is available on the
[App Store](https://apps.apple.com/ca/app/ns-marks-the-spot/id6785084336). Apple approved and released
version **1.0** on **14 November 2026**. The
[App Store release packet](docs/APP_STORE_RELEASE.md) records the public listing
and earlier submission history. Source licences and feature restrictions still apply.

The live map is at [kinnokilabs.com/map](https://kinnokilabs.com/map)
(canonical URL
[kinnokilabs.com/apps/nsmarksthespot/map/](https://kinnokilabs.com/apps/nsmarksthespot/map/)).

The code in this repository is MIT licensed (see [LICENSE](LICENSE)). Data
licences are separate and layer-specific: each rendered layer keeps its own
source, licence gate, and attribution, and none of them is covered by the code
licence.

## The native app

Version **1.0** on the App Store is the field map: Fletcher overlay, provincial
layers, parcel search, imported maps, and track recording. Nightly TestFlight
builds from `nightly` also include drive maps (a catalogue of georeferenced
GeoPDF sheets under My Maps, a car-button drive mode that keeps the screen
awake, restores after a relaunch, draws index sheets below detail sheets, and
shows the sheet under the vehicle with scrolling overlap controls and coverage
trips with coverage GPX, raw GPX, and recording recovery) and a saved custom
HTTPS XYZ raster basemap with source attribution (omitted from PDF export with
a disclosure). These nightly additions are not in the released App Store build. Tester steps and known
limits are in
[fastlane/testflight/en-US/what_to_test.txt](fastlane/testflight/en-US/what_to_test.txt).

## The browser map

The `web/` React app is the current product surface. It mirrors the native
catalog's Province layers—NS Aerial, Property Boundaries, Crown Lands, Flood
Risk Areas, Waterfalls, water features, and transportation—and adds a collapsed,
default-off Topography group for labelled 5 m contours, a collapsed Geology &
Resources group for mineral occurrences, mineral tenure, and abandoned mine
openings, plus a separately licence-gated derived row for NSPRD parcels within
1 kilometre of a published mineral occurrence. A collapsed Environmental health
screens group adds the province's relative arsenic, uranium, and manganese
well-water risk zones and surficial aquifer extent, each shown with the
province's own legend bands and its reminder that a zone describes bedrock, not
a test result for any property. A collapsed, default-off
Municipal zoning group keeps catalog entries and official land-use by-law links
for five municipal sources—Inverness, Victoria, Richmond, Cumberland, and
Halifax. App query, cached/retained display, and reproduction are held for the
four counties with no stated licence; Halifax/HRM zoning remains available.
The hold matrix is in
[docs/licensing-locks.md](docs/licensing-locks.md). Nova Scotia publishes
no provincial zoning layer, so an area with no polygon is an area with no data
rather than an area with no zoning. A collapsed, default-off live-conditions
family offers optional Highway cameras (511 Nova Scotia) and Weather radar
(ECCC GeoMet); source and licence detail are in
[web/README.md](web/README.md). The web map also adds 77 default-off research
controls, including the locally configured [Judique canopy-height pilot](docs/chm-pilot.md).
The GeoNova inventory has 39 entries, including three withheld descriptors:
retained topography, land, water,
forest, geology, environmental-screen, and historical-coal inventories;
15 NSTDB infrastructure and mapped-place overlays now drawn from identified
Open Government Licence – Nova Scotia datasets instead of restricted
MapServer exports; and a default-off Sentinel-2 2016–2017 background
(EOX `s2cloudless_3857`, CC BY 4.0). That subset is inventoried in
[docs/geonova-layer-expansion.md](docs/geonova-layer-expansion.md). The
catalog also includes eight electoral layers, six Rhodena project layers,
four fishing layers (curated spots, stocked waters, and DFO core and
non-core small craft harbours), one Point Tupper layer (key places for the
announced data-centre campus; sources in
[docs/point-tupper-sources.md](docs/point-tupper-sources.md)), one planned
wind turbines layer (positions from Nova Scotia environmental assessment
filings; sources in
[docs/planned-wind-turbines-sources.md](docs/planned-wind-turbines-sources.md)),
and 21 September
2026 habitat, water, and community GIS overlays (10 + 6 + 5). Browser print
can include the static context layers, including static Rhodena geometry, the
fishing layers, the Point Tupper key places and the planned wind turbines,
subject to zoom and source
readiness; the interactive Rhodena turbine viewshed and private viewpoint are
omitted. Generated PDF still uses the MapServer / open-data / tile path for
supported entries and names unsupported vector formats, including the four
fishing layers, the Point Tupper key places and the planned wind turbines, as
omitted.
They are web-only; the native offline catalogue is unchanged. Inventory,
licences, GIS receipts, and the radon source receipt are in
[web/README.md](web/README.md),
[docs/gis-biodiversity-sources.md](docs/gis-biodiversity-sources.md),
[docs/gis-water-sources.md](docs/gis-water-sources.md),
[docs/gis-community-sources.md](docs/gis-community-sources.md),
[docs/gis-fishing-sources.md](docs/gis-fishing-sources.md), and
[docs/point-tupper-sources.md](docs/point-tupper-sources.md). Rhodena
product and source-prep detail are in
[web/scripts/rhodena/README.md](web/scripts/rhodena/README.md).
Background Maps offers NS Marks Atlas Day,
Night, Fletcher, Hand-drawn, System appearance (the default), and OpenStreetMap raster;
atlas detail is in [web/README.md](web/README.md). The iOS app opens on the
same Atlas and offers Day, Night and Fletcher, drawn from raster tiles that
`web/scripts/atlasRaster` renders with the web's own MapLibre build from the
same style, glyphs, sprite and provincial archive (revision
`atlas-raster-20261107.1` on `https://tiles.kinnokilabs.com`; an empty
`ATLAS_TILE_BASE_URL` override removes the Atlas entries and opens on
OpenStreetMap). Closer zooms magnify the deepest rendered level rather than
adding detail, and the supplemental OpenStreetMap context in those tiles is as
fetched when they were rendered. Fletcher now has a host-neutral,
default-off web control for the published 24-sheet mosaic, fetched as one XYZ
pyramid (`{base}/{revision}/{z}/{x}/{y}.png`; source receipt
`{base}/{revision}/source.json`), with opacity, share, print, evidence,
attribution, and failure handling. Ordinary iOS and web builds default to
`https://tiles.kinnokilabs.com` (revision `fletcher-full-sheets-20260913.1`);
an empty `VITE_FLETCHER_TILE_BASE_URL` or `FLETCHER_TILE_BASE_URL` override
disables hosting. Sheet footprints remain coverage metadata rather than
per-sheet fetches. Alignment is approximate, with gaps at some joins;
geographic acceptance findings are unchanged. Attribution remains David
Rumsey Map Collection, David Rumsey Map Center, Stanford University
Libraries and [CC BY-NC-SA 3.0](https://creativecommons.org/licenses/by-nc-sa/3.0/).
Hosted delivery is recorded in
[docs/FLETCHER_GEOREFERENCING.md](docs/FLETCHER_GEOREFERENCING.md).
Four A.F. Church Cape Breton
county maps (Inverness, Victoria, Richmond, Cape Breton; 1884–85, David
Rumsey Map Collection) are catalogued alongside it as disabled rows, with
tiles still pending—see
[docs/CHURCH_MAPS.md](docs/CHURCH_MAPS.md). Its municipal tax-sale catalog is
a set of dated snapshots—catalogued events, each pinned to its notice date, as
listed in [web/README.md](web/README.md)—mapped against live NSPRD parcel
geometry. It supports PID, civic-address, and postal-community search plus
tap-to-identify parcel selection. Separately labelled mailing-address evidence
comes from Statistics Canada's National Address Register (June 2026): matching
requires a normalized civic number, suffix, unit, and road within 50 m; a postal
candidate must resolve to one live provincial civic point; NAR coordinates never
become the selected geometry; mailing evidence is on-screen only (print/PDF and
evidence-note civic sections are unchanged); there is no Canada Post or paid
mailing API; and the records do not identify residents or ownership. It keeps
browser location local, and puts verified Halifax 2022–2025 and Lunenburg
District 2021–2026 outcomes in an unmistakably separate historical mode. Parcel selection collapses long event
lists, and share links preserve the PID, event, layers, and map position. The
parcel sheet can export a timestamped, source-linked evidence note. An
on-map measure tool reads out distances (m/km) and areas (ha + acres) for
frontage and part-lot checks. At
overview zooms the modern basemap carries the view, listed parcels appear as
selectable markers, and a scale bar plus copyable centre/zoom readout stay on
screen; zoom-gated Province imagery and line work take over at legible
scales. An About dialog states the app's data-handling method and links the
source repository. Parcel
context distinguishes intersecting,
nearby, and civic-address road evidence without claiming legal access. Each
authoritative mapped civic point also shows a locally calculated Plus Code that
opens Google Maps directions on request, while mapped geology/resource
intersections are reported source by source with explicit empty/error states.
The same parcel sheet shows dated PVSC assessed-value history from the licensed
open dataset, using an official notice AAN when available or a bounded
point-in-parcel screen otherwise; multiple accounts remain separate and the UI
does not treat assessment as current market value.

Three focus pages open the same research map with a fixed setup, a shorter panel
and their own heading. `/rhodena` (`web/rhodena.html`) covers the Rhodena Wind
proposal. The fishing page (`web/fishing.html`; `/fishing` locally,
`/fishmap` on the KinNoKi site) lists 27 hand-picked shore,
wharf and lake spots in southern Cape Breton, the Strait of Canso area and the
Antigonish–Guysborough lakes. Each spot card gives its months, access notes,
cautions and sources, and the page adds a species calendar and a dated summary
of the rules to check. That summary hides itself after its date, and the map
never says whether a season is open. The spots are screening notes, not access
permission or rules. The fishing data files in `web/public/fishing/` carry
their own licences (CC BY 4.0 for the project's wording, OGL-NS and OGL-Canada
for the data), not the code's MIT licence. Sources, checks and the yearly
refresh are in [docs/gis-fishing-sources.md](docs/gis-fishing-sources.md) and
[web/README.md](web/README.md). `/pointtupper` (`web/pointtupper.html`) is a
site brief for the announced data-centre campus on the Strait of Canso: five
key places, a 320 px panel, and a two-group brief (**What EverWind says** and
**On the public record**) with the timeline in the night brief. The campus
footprint has not been published, so it is not drawn. Company figures are the
company's own. No parcel, title or registry data is used. The Point Tupper
files in
`web/public/point-tupper/` carry their own licence (CC BY 4.0 for the project's
wording), not the code's MIT licence. Sources are in
[docs/point-tupper-sources.md](docs/point-tupper-sources.md). The KinNoKi site
rewrites `/pointtupper` to `/apps/nsmarksthespot/map/pointtupper` (as it does
`/rhodena`, and `/fishmap` for the fishing page); merging here does not update
the live map pin. The site's own `/fishing/` is a
separate static fishing guide: the fishing page's footer links to it, and its
link back to `/fishmap` is a site change.

On the live map, the locate control can show the position this device reports,
follow you as you move, and mark it into a local Field notes layer with one
tap. The browser never says which sensor answered — a satellite fix, a Wi-Fi
lookup or an IP estimate all arrive the same way — so neither does the map.
The same cluster can record a foreground track (start, pause, resume, stop),
simplify it on save, and keep the raw GPX as that layer's original file next
to the processed LineString or MultiLineString. Saved recordings are local
layers (origin recorded / "Recorded on this device"). Every user layer can
download GPX (points and tracks; polygons are skipped). Recorded layers also
offer Raw GPX — the original file of every position as this device reported
it. Location stays on the device.

- **Your maps** — load your own GeoTIFFs (georeferenced scans, orthophotos) and
  drape them over Nova Scotia with an opacity slider. Anything without usable
  georeferencing of its own — a plain JPEG or PNG scan, or a TIFF that carries
  no geotransform — opens in the in-browser georeferencer instead: click a
  landmark on the scan, then the same landmark on the map, and from three
  points the scan drapes live. A scan whose distortion is not uniform — a
  hand-drawn county map rather than a survey grid sheet — can be switched from
  a straight-line fit to a curved thin-plate-spline warp, which bends the drape
  to pass through every control point. The reported accuracy under that warp is
  a deliberately conservative upper bound, not a best guess: it is measured to
  overstate the true warp error by roughly 1.8x at twelve points and 3.7x at
  four, and never to read better than the truth, so the copy says "no worse
  than". The drape re-warps live while you drag, on a coarse mesh during the
  drag and a fine one once the point settles. Finished control points export as
  a IIIF Georeference (Allmaps) annotation, so the georeferencing you did here
  can be taken to other tools. Files never leave your device: parsing, warping,
  georeferencing, and storage are all in-browser.

See
[web/README.md](web/README.md) for the source receipt, privacy boundary, and
local verification commands. Candidate hazard, groundwater, coastal, terrain,
and conservation overlays are evaluated in
[docs/property-context-data-candidates.md](docs/property-context-data-candidates.md).

## Release Engineering - Promotion Ladder

This repository uses a one-way promotion ladder:

`feature/* -> nightly -> weekly -> main`

- `main` remains the GitHub default branch and represents stable releases.
- Feature work branches from `nightly`; feature PRs target `nightly`.
- `nightly` is the integration branch and feeds internal TestFlight builds through the release train workflow.
- `weekly` is promoted from `nightly` and feeds Monday external beta TestFlight builds through the release train workflow, subject to Apple's beta review and actual group acceptance.
- `main` is promoted only from `weekly`; tagging `vX.Y.Z` on a commit with the App Store release workflow starts archive/test/upload. The lane uses `submit_for_review: false`; submission, approval and public availability remain separate steps.
- Hotfix exception: branch from `main`, PR to `main`, then merge `main` back down into `weekly` and `nightly`.

| Branch | Required Approvals | Required Check | Strict | Intended Source |
| --- | --- | --- | --- | --- |
| `main` | 0 | `Build gate + tests` | Yes | `weekly`, or `hotfix/*` |
| `weekly` | 0 | `Build gate + tests` | Yes | `nightly`, or `main` for hotfix back-merge |
| `nightly` | 0 | `Build gate + tests` | No | `feature/*` and integration branches |

All protected branches require PRs to pass `Build gate + tests`; none require review approval because this is a single-maintainer project.

`Build gate + tests` is a stable aggregate check. CI classifies each diff before
starting product suites: web-only changes run the web tests, lint, and Vite
build without reserving a macOS runner; native changes run the Xcode build and
tests; CI-infrastructure changes run both; documentation-only changes satisfy
the aggregate gate after classification. Unknown paths fail safe to native CI
until explicitly classified.

Release train uploads require these GitHub Actions secrets:

- `APP_STORE_CONNECT_API_KEY_JSON`
- `MATCH_PASSWORD`
- `MATCH_GIT_SSH_KEY`

GitHub scheduled workflows run only from the default branch (`main`). Use `workflow_dispatch` with `dry_run=true` for explicitly non-shipping compile-and-test validation. Shipping release trains fail when signing/App Store secrets or match configuration are missing.
