# File guide

For one paragraph about older project files, see [Complete file-by-file guide](COMPLETE_FILE_GUIDE.md). That longer guide predates the Phase 1 navigation overhaul; where the two disagree, this file is current.

## Home navigation (Phase 1)

Home is a self-contained walking-navigation screen built only on Apple frameworks: MapKit search and walking directions, Core Location, and AVSpeechSynthesizer. Read these files in order; [NAVIGATION_ARCHITECTURE.md](NAVIGATION_ARCHITECTURE.md) explains how they work together and [FIELD_TESTING.md](FIELD_TESTING.md) explains how to test on an iPhone.

1. `Navigation/NavigationConfiguration.swift`: every distance, accuracy and timing threshold in one place.
2. `Navigation/NavigationRoute.swift`: the provider-independent route, step and destination models.
3. `Navigation/RouteProgressTracker.swift`: matches each GPS reading to the route line.
4. `Navigation/RouteGuidanceEngine.swift`: off-route, rerouting, arrival and speech decisions for one reading.
5. `Navigation/NavigationManager.swift`: connects location, routing, the engine, speech and the screen.

## Campus graph engine (Simulate, Record and replay)

Custom simulations use MapKit and the Home guidance engine. The original campus demo and recorded replay use the graph pipeline.

1. `Shared/CampusMap/CampusGraph.swift`: what a campus map contains.
2. `Shared/CampusMap/GraphValidator.swift`: checks that map records agree.
3. `Shared/CampusMap/RoutePlanner.swift`: chooses a permitted route using Dijkstra.
4. `Shared/Guidance/NavigationSession.swift`: turns positions into navigation decisions for simulation and replay.

The projection equation, shortest-path loop, confirmation timing, arrival checks, rerouting guard, recording timestamps and atomic saves have comments beside the relevant code.

## Folder meanings

| Folder | Purpose |
| --- | --- |
| App | Launch and four tabs |
| Appearance | Colors, fonts, design tokens, backgrounds, buttons |
| Location | The single Core Location manager used by Home |
| Navigation | Home's search, MapKit routing, progress, off-route, arrival, speech decisions and state |
| Screens | Screen-specific code |
| Shared/CampusMap | Graph, geometry, validation, routing and map storage (geometry is also used by Navigation) |
| Shared/Guidance | Campus-graph session, events, input/output adapters and evaluation (Simulate and replay) |
| Shared/Navigation | Synthetic input geometry, turn helper, campus places and deviation detector |
| Shared/Speech | Speech output and the navigation speech manager |
| Resources | Bundled demonstration graph/route, reference recording, photos and fonts |
| Tests | Production-model and importer checks |
| scripts | Reproducible import, validation and check commands |
| data/campus | Raw public source and candidate graph exports |
| ReferenceData/Reports | Unmodified supplied report references and diagrams |
| docs/semester-one | Architecture, measured evaluation, field work and demonstration |

## Swift files

| File | Contains |
| --- | --- |
| [AppTab.swift](../Argus/App/AppTab.swift) | Stable identifiers keep tab selection independent of displayed labels. |
| [AppTabBar.swift](../Argus/App/AppTabBar.swift) | Shared bottom navigation. Home embeds it inside its card; other tabs use a bottom inset. |
| [ArgusApp.swift](../Argus/App/ArgusApp.swift) | Application entry point. Register bundled fonts before any screen is created. |
| [MainTabView.swift](../Argus/App/MainTabView.swift) | Owns shared profile and recording state so switching tabs does not lose a walk. |
| [AppColors.swift](../Argus/Appearance/AppColors.swift) | Colors from the approved sketch, plus warning and success colors used by guidance panels. |
| [AppFonts.swift](../Argus/Appearance/AppFonts.swift) | Registers Poppins once and applies it to native navigation and segmented controls. |
| [DesignSystem.swift](../Argus/Appearance/DesignSystem.swift) | Spacing/radius tokens and small reusable components (badges, chips, stat tiles, pins). |
| [GlassBackground.swift](../Argus/Appearance/GlassBackground.swift) | A decorative backing. The controls above it retain their native hit targets and labels. |
| [PrimaryButton.swift](../Argus/Appearance/PrimaryButton.swift) | Gives the main action on every page the same type, shape, and touch target. |
| [LocationManager.swift](../Argus/Location/LocationManager.swift) | One CLLocationManager with off/browsing/navigation modes, permission state and a fresh-fix helper. The TSU fallback region is never published as a location. |
| [ArrivalDetector.swift](../Argus/Navigation/ArrivalDetector.swift) | Declares arrival only after several accurate readings near the destination and near the end of the route. |
| [DestinationSearchService.swift](../Argus/Navigation/DestinationSearchService.swift) | MKLocalSearchCompleter suggestions, full MKLocalSearch, campus matches first, stale-result protection, map long-press reverse geocoding. |
| [InstructionAnnouncer.swift](../Argus/Navigation/InstructionAnnouncer.swift) | Chooses what to say at each distance before a maneuver; each announcement is spoken at most once. Includes the duplicate-speech filter. |
| [NavigationConfiguration.swift](../Argus/Navigation/NavigationConfiguration.swift) | All navigation thresholds (accuracy, off-route, cooldown, arrival, announcement distances). |
| [NavigationManager.swift](../Argus/Navigation/NavigationManager.swift) | The Home screen's navigation coordinator: route requests, start/end, live GPS processing, rerouting and the testing-only simulated walk. |
| [NavigationRoute.swift](../Argus/Navigation/NavigationRoute.swift) | Destination, location sample, step, maneuver kind and route models independent of MapKit. |
| [NavigationState.swift](../Argus/Navigation/NavigationState.swift) | The navigation state machine (idle, searching, calculating, preview, navigating, rerouting, arrived, failed) and its allowed transitions. |
| [RouteGuidanceEngine.swift](../Argus/Navigation/RouteGuidanceEngine.swift) | Pure per-reading pipeline: accuracy filtering, progress, off-route confirmation, reroute cooldown, arrival and announcements. |
| [RouteProgressTracker.swift](../Argus/Navigation/RouteProgressTracker.swift) | Windowed projection onto the route polyline: distance travelled/remaining, upcoming step and jitter handling. |
| [RouteService.swift](../Argus/Navigation/RouteService.swift) | `RouteProviding` protocol and the MapKit walking-directions implementation with cancellation and readable errors. |
| [DestinationSearchBar.swift](../Argus/Screens/Home/DestinationSearchBar.swift) | Search field, clear and microphone buttons, and the suggestion list. |
| [HomeGreeting.swift](../Argus/Screens/Home/HomeGreeting.swift) | Uses the phone's local clock. The explicit date/calendar also make time boundaries testable. |
| [HomeView.swift](../Argus/Screens/Home/HomeView.swift) | Composes map, search, panels and camera behavior; switches location modes with the tab and app state. |
| [NavigationMapView.swift](../Argus/Screens/Home/NavigationMapView.swift) | MapKit map with user location, walked/remaining route lines, destination marker and long-press selection. |
| [NavigationPanels.swift](../Argus/Screens/Home/NavigationPanels.swift) | Route preview, instruction banner, navigation controls (mute, repeat, end), status and arrival cards. |
| [VoiceDestinationInput.swift](../Argus/Screens/Home/VoiceDestinationInput.swift) | One explicit listening session. Cancellation also invalidates pending permission requests. |
| [VoiceDestinationParser.swift](../Argus/Screens/Home/VoiceDestinationParser.swift) | Turns recognized speech into a campus destination or a search query. No GPS or microphone work happens here. |
| [CampusDataView.swift](../Argus/Screens/Navigation/CampusDataView.swift) | Inspect provenance and validation before selecting a dataset. Importing never changes verification flags. |
| [NavigationEventsView.swift](../Argus/Screens/Navigation/NavigationEventsView.swift) | The event log always distinguishes observations from an expected-event comparison. |
| [ProfilePhotoStore.swift](../Argus/Screens/Profile/ProfilePhotoStore.swift) | Persists one local profile photo. There is no account or remote upload. |
| [ProfilePhotoView.swift](../Argus/Screens/Profile/ProfilePhotoView.swift) | Reuses the same local profile photo (or silhouette) on Home and Profile. |
| [ProfileView.swift](../Argus/Screens/Profile/ProfileView.swift) | User preferences, photo selection, and expandable explanations live together on this tab. |
| [SavedPlacesAndHelpViews.swift](../Argus/Screens/Profile/SavedPlacesAndHelpViews.swift) | Supporting profile content: saved-place switches and inline help text. |
| [SensorDashboardView.swift](../Argus/Screens/Sensors/SensorDashboardView.swift) | Optional hardware diagnostics. Each card controls one sensor; leaving this screen stops them all. |
| [SensorService.swift](../Argus/Screens/Sensors/SensorService.swift) | On-demand hardware diagnostics. WalkRecorder separately owns sensors used for saved walks. |
| [AccessibilityCheckpoint.swift](../Argus/Screens/Simulation/AccessibilityCheckpoint.swift) | Authored presentation observations, not camera detections. Fractions place approximate markers on the demo line. |
| [CampusPhotoView.swift](../Argus/Screens/Simulation/CampusPhotoView.swift) | Load a bundled image only when its name or description changes, not on every playback tick. |
| [WalkSimulatorView.swift](../Argus/Screens/Simulation/WalkSimulatorView.swift) | Route builder, playback, event log and MapKit rerouting. |
| [SimulationPlacePicker.swift](../Argus/Screens/Simulation/SimulationPlacePicker.swift) | Search and map pins for either endpoint. |
| [SimulatedWalk.swift](../Argus/Navigation/SimulatedWalk.swift) | Virtual sensor time, simulated positions and injected incidents. |
| [SimulationView.swift](../Argus/Screens/Simulation/SimulationView.swift) | Single-page presentation using scripted positions, not live GPS or obstacle detection. |
| [WalkData.swift](../Argus/Screens/WalkRecording/WalkData.swift) | Codable models define the saved JSON format. Optional fields keep older walks readable. |
| [WalkDetailView.swift](../Argus/Screens/WalkRecording/WalkDetailView.swift) | Reads the latest saved walk by ID so renames and deletions update this screen. |
| [WalkRecorder.swift](../Argus/Screens/WalkRecording/WalkRecorder.swift) | Records real sensor readings and saves explicit user-approved walks on this iPhone. |
| [WalkRecordingView.swift](../Argus/Screens/WalkRecording/WalkRecordingView.swift) | Recording controls and saved walks share the recorder owned by MainTabView. |
| [WalkReplayView.swift](../Argus/Screens/WalkRecording/WalkReplayView.swift) | Replays timestamped raw GPS against the approximate demo route, without rewriting the recording. |
| [CampusGraph.swift](../Argus/Shared/CampusMap/CampusGraph.swift) | Verification describes evidence, not an accessibility score. Imported data is always candidate. |
| [CampusMapStore.swift](../Argus/Shared/CampusMap/CampusMapStore.swift) | Owns the selected map. Invalid imports never replace the last usable graph. |
| [GraphFileFormat.swift](../Argus/Shared/CampusMap/GraphFileFormat.swift) | Accept the internal JSON format and a GeoJSON FeatureCollection with the same documented attributes. |
| [GraphValidator.swift](../Argus/Shared/CampusMap/GraphValidator.swift) | Reject structural corruption before routing; disconnected coverage remains a visible warning. |
| [MapGeometry.swift](../Argus/Shared/CampusMap/MapGeometry.swift) | Geographic storage stays in latitude/longitude; calculations below explicitly use metres. Shared by Home navigation. |
| [RoutePlanner.swift](../Argus/Shared/CampusMap/RoutePlanner.swift) | Restrictions remove edges; preference penalties only change the cost of allowed edges. |
| [GuidanceOutput.swift](../Argus/Shared/Guidance/GuidanceOutput.swift) | Speech and haptics for simulation and replay events; respects the user's preference. |
| [NavigationCommand.swift](../Argus/Shared/Guidance/NavigationCommand.swift) | A deliberately small command vocabulary. Unrecognized speech never stops or changes a route. |
| [NavigationEvaluation.swift](../Argus/Shared/Guidance/NavigationEvaluation.swift) | One-to-one matching prevents one actual event from satisfying multiple expected events. |
| [NavigationEvent.swift](../Argus/Shared/Guidance/NavigationEvent.swift) | Events are data, so speech, haptics, UI and replay can consume the same result. |
| [NavigationInputs.swift](../Argus/Shared/Guidance/NavigationInputs.swift) | Converts live, recorded and simulated readings into the graph engine's position type without filtering them. |
| [NavigationSession.swift](../Argus/Shared/Guidance/NavigationSession.swift) | The campus-graph state machine for synthetic positions and recorded GPS. |
| [ReplayInputs.swift](../Argus/Shared/Guidance/ReplayInputs.swift) | Input adapters retain sensor timestamps. Playback speed belongs to the screen, not the engine. |
| [RouteInstructions.swift](../Argus/Shared/Guidance/RouteInstructions.swift) | Build direction and mapped-feature instructions once per route, not once per GPS fix. |
| [RouteObstacle.swift](../Argus/Shared/Guidance/RouteObstacle.swift) | Staged demonstration obstacles for the simulation; not real detections. |
| [CampusPlace.swift](../Argus/Shared/Navigation/CampusPlace.swift) | Campus destinations offered first in Home search. Coordinates are reference points, not surveyed entrances. |
| [OffRouteDetector.swift](../Argus/Shared/Navigation/OffRouteDetector.swift) | Hysteresis detector for leaving and returning to a route; used by the Home guidance engine. |
| [SimulationRoute.swift](../Argus/Shared/Navigation/SimulationRoute.swift) | Stores the route data, calculates distances, and provides walking coordinates. |
| [TurnInstruction.swift](../Argus/Shared/Navigation/TurnInstruction.swift) | Represents a turn along the walking route and determines when to give directions. |
| [SavedPlaces.swift](../Argus/Shared/Preferences/SavedPlaces.swift) | Keeps the existing comma-separated preference format, with exact ID matching. |
| [SpeechManager.swift](../Argus/Shared/Speech/SpeechManager.swift) | Navigation speech: mute (remembered), repeat, no overlapping or duplicate instructions, arrival/off-route haptics. |
| [SpeechOutput.swift](../Argus/Shared/Speech/SpeechOutput.swift) | Shared speech and VoiceOver behavior for Home, simulation and replay. |

## Tests

| File | Checks |
| --- | --- |
| [LiveNavigationChecks.swift](../Tests/LiveNavigationChecks.swift) | Home navigation: distance, projection, maneuver placement, progress and step advancement, parallel paths, off-route and reroute cooldown, accuracy filtering, arrival, announcement de-duplication, state transitions, reroute reset and spoken distances. |
| [ModelChecks.swift](../Tests/ModelChecks.swift) | Entry point that runs every check group. |
| NavigationChecks, NavigationEvaluationChecks, NavigationVerificationChecks, WalkModelChecks | Campus graph engine, evaluation, input parity and walk-recording models. |

Run them with `python3 scripts/check_models.py`.

## Removed in Phase 1

`CurrentLocationService`, `PlacePickerView`, `GuidanceMapView`, `GuidanceBanner`, `GuidanceDisplay`, `RouteSummary`, `NavigationController` and `LiveLocationProvider` served only the old graph-based Home flow and its Apple Maps hand-off. Their jobs are now done by `LocationManager`, `DestinationSearchService`, `NavigationMapView`, `NavigationPanels` and `NavigationManager`.

## Verification evidence

Start with `docs/semester-one/VERIFICATION_REPORT.md`. The per-fix evidence is `RECORDED_FIX_TRACE.csv`; the map and route audit are `BOYD_LIBRARY_SURVEY.svg` and `CAMPUS_GRAPH_REVIEW.md`. Use `BOYD_LIBRARY_FIELD_CHECKLIST.md` on campus and `IPHONE_TEST_PROCEDURE.md` for device checks. `REMAINING_TASKS.md` orders the unfinished work. `Tests/NavigationVerificationChecks.swift` exercises shared input conversion, cross-mode decisions, matching regressions and production candidate routing; `NavigationInputs.swift` contains only transport conversions.
