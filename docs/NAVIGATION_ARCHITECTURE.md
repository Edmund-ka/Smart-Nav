# Navigation architecture (Phase 1)

Home is a self-contained pedestrian navigation screen. The user searches, previews a walking route, starts guidance and is guided to arrival without leaving Argus. Everything runs on Apple frameworks: MapKit (search, walking directions, map), Core Location (GPS and compass) and AVSpeechSynthesizer (speech). There are no paid APIs or third-party SDKs, and Apple Maps is never opened.

The campus graph engine (`NavigationSession`, `RoutePlanner`) is untouched and still powers the Simulate tab and recorded-walk replay.

## Components

```
HomeView ──► NavigationManager ──► RouteService (RouteProviding) ──► MKDirections (.walking)
   │               │
   │               ├──► LocationManager ──► CLLocationManager
   │               ├──► RouteGuidanceEngine (pure, one reading at a time)
   │               │        ├── RouteProgressTracker   (map matching, progress, current step)
   │               │        ├── OffRouteDetector       (hysteresis + consecutive readings)
   │               │        ├── ArrivalDetector        (accuracy + distance + route progress)
   │               │        └── InstructionAnnouncer   (what to say, said once)
   │               └──► SpeechManager ──► SpeechOutput (AVSpeechSynthesizer / VoiceOver)
   └──► DestinationSearchService ──► MKLocalSearchCompleter, MKLocalSearch, MKReverseGeocodingRequest
```

| Type | Responsibility |
| --- | --- |
| `NavigationConfiguration` | Every threshold, in one struct. Tests and the app share `NavigationConfiguration.standard`. |
| `NavigationState` | `idle`, `searching`, `calculatingRoute`, `routePreview`, `navigating`, `rerouting`, `arrived`, `failed`. Transitions go through `applying(_:)`, so impossible moves (for example starting navigation with no route) are ignored. |
| `NavigationRoute` | MapKit-independent route: polyline coordinates, distance, expected time, steps and advisories. |
| `RouteService` | `RouteProviding` protocol plus `MapKitRouteService`. |
| `DestinationSearchService` | Suggestions, full search, campus places, map long-press. |
| `LocationManager` | One CLLocationManager; permission; off/browsing/navigation modes. |
| `RouteProgressTracker` | Projects GPS onto the route. |
| `OffRouteDetector`, `ArrivalDetector` | Confirmation logic. |
| `InstructionAnnouncer`, `SpeechRepeatFilter` | Speech content and de-duplication. |
| `RouteGuidanceEngine` | Runs the per-reading pipeline and returns outputs (speak, request reroute, off route, back on route, arrived). It has no side effects, which is why it can be tested without a phone. |
| `NavigationManager` | The only object with side effects: it starts and cancels route requests, feeds readings to the engine, speaks, haptics, and publishes state for SwiftUI. |
| `SpeechManager` | Mute (remembered), repeat, no overlap, haptics. |

## 1. Search

`DestinationSearchService` updates `MKLocalSearchCompleter.queryFragment` on each keystroke. The completer's region is an 8 km box around the user (or the TSU fallback when there is no fix), so nearby places rank first. Campus places (`CampusPlace`) that match the text are listed above MapKit results.

Stale results: the completer delegate ignores results whose `queryFragment` no longer equals the current text. Pressing Search runs a full `MKLocalSearch`; each submission increments a generation counter and older responses are discarded. Selecting a suggestion resolves it with `MKLocalSearch(request: completion)` to get coordinates.

Long-pressing the map converts the press point to a coordinate (`MapProxy.convert`) and reverse-geocodes it with `MKReverseGeocodingRequest`; if that fails the destination is named "Dropped pin".

Errors (no results, offline, service failure) become plain sentences in the results list.

## 2. Routing with MapKit

`NavigationManager.requestRoute()`:

1. Cancels any earlier route request and tags the new one with a UUID.
2. Waits for a usable fix with `LocationManager.freshSample()` (at most 30 s old). If the cached fix is older, location updates are restarted so a stationary user still gets a current fix; after 10 s without one, the request fails with "Your current location is unavailable". The TSU fallback map region is never used as a starting point.
3. Calls `RouteProviding.walkingRoute(from:to:)`. `MapKitRouteService` uses `MKDirections` with `transportType = .walking` and no alternate routes. Task cancellation calls `MKDirections.cancel()`.
4. Discards the answer if the request UUID changed (destination changed or cancelled).

Errors map to `RouteServiceError`: no walking route, offline (`NSURLErrorDomain`), service unavailable. The preview card shows them with Try again. A straight line is never drawn as a fallback.

`NavigationRoute` stores the polyline and steps. Each step's maneuver position (metres along the route) is found by projecting the step's start coordinate onto the polyline, searching forward from the previous step so repeated paths cannot place a later step earlier. MapKit's final "The destination is on your right/left" step is placed at the route's end, because its polyline starts mid-route.

## 3. GPS updates

`LocationManager` modes:

| Mode | When | Settings |
| --- | --- | --- |
| off | Home not visible, app in background | updates stopped |
| browsing | Home visible, not navigating | ~10 m accuracy, update every 10 m |
| navigation | During guidance | best-for-navigation, every update, compass heading |

Each `CLLocation` becomes a `LocationSample` (coordinate, accuracy, sensor timestamp, course, speed). The screen stays awake during guidance. Live guidance uses only these readings; no timers move the user. The testing-only "Simulate this walk" mode is clearly labeled on screen and ignores GPS.

## 4. Progress tracking

`RouteProgressTracker.update(with:)`:

- **Windowed projection.** The reading is projected onto the part of the polyline from 20 m behind to 40 m (plus walking-speed allowance, up to 3 m/s × elapsed time) ahead of the last matched point. This stops the match jumping to a parallel path or a later part of a looping route.
- **Usable readings.** A projection counts only if accuracy is ≤ 50 m and the reading is within the off-route distance (25 m) of the line.
- **Jitter.** Small backward movements (≤ 8 m) are ignored, so the distance walked does not flicker.
- **Outputs.** Distance travelled and remaining, distance from the route, the upcoming step (first step whose maneuver is more than 5 m ahead), distance to that maneuver and time remaining (remaining distance ÷ the route's own walking speed, or 1.3 m/s).

## 5. Instruction selection and speech triggers

`InstructionAnnouncer` decides at most one sentence per reading, each identified by a key so it is spoken only once per route:

| Distance to maneuver | Sentence | Key |
| --- | --- | --- |
| After the previous maneuver, if ≥ 80 m to the next | "Continue for 160 meters." | `continue-N` |
| ≤ 30 m | "In 25 meters, turn right onto …" | `prepare-N` |
| ≤ 10 m | "Turn right onto …" | `now-N` |
| ≤ 30 m from the destination | "Your destination is about 30 meters ahead." | |

Distances are rounded for speech (5 m under 100 m, 10 m under 1 km, then tenths of a kilometre). Starting navigation speaks "Starting navigation to X." with the first instruction.

`SpeechManager` adds a second guard, `SpeechRepeatFilter`, that drops identical text within 5 s. A new utterance interrupts the current one so outdated directions never queue. Mute silences speech but the banner still updates; Repeat speaks the current instruction even when muted. Ending navigation stops speech.

## 6. Off-route detection

Only precise readings (accuracy ≤ 20 m, age ≤ 10 s) can change the off-route decision; an imprecise reading resets the confirmation count instead of contributing to it.

`OffRouteDetector` uses hysteresis: the walker becomes off route after **3 consecutive** readings more than **25 m** from the route, and is back on route after readings within **15 m**. The gap between the two thresholds prevents flip-flopping at the edge.

## 7. Rerouting

When the walker is off route, the engine asks for a reroute if:

- no reroute request is in flight, and
- at least **15 s** have passed since the last request (cooldown).

`NavigationManager` then moves to `rerouting`, speaks "Recalculating route.", and requests a new route from the current fix. When it arrives, the engine's tracker, off-route detector, arrival detector and announcer are reset (so instructions for the new route are spoken fresh) and "Route updated." plus the current instruction is spoken. If the request fails, guidance continues on the old route, the failure is shown with Try again, and the cooldown still applies to automatic retries. A stale reroute result (navigation ended meanwhile) is discarded.

## 8. Arrival

`ArrivalDetector` requires **3 consecutive** readings that are all:

- accuracy ≤ 20 m,
- within **12 m** of the destination (or of the route's last point, whichever is closer), and
- with ≤ **30 m** of route remaining (so passing near the destination on the way does not count).

On arrival Argus speaks "You have arrived at X.", plays a haptic, and shows the arrival card. The card says the building entrance has not been verified: MapKit coordinates are a place's reference point, not a door.

## 9. Configuration

All values live in `NavigationConfiguration.swift`. Change them there only; the engine, tests and docs refer to the same names.

## 10. Testing

`Tests/LiveNavigationChecks.swift` (run by `python3 scripts/check_models.py`) compiles the real Navigation model files and checks distance and projection, maneuver placement, progress and step advancement, parallel paths, off-route confirmation and cooldown, accuracy filtering, arrival, announcement de-duplication, state transitions, reroute reset and spoken distances. MapKit, Core Location and speech are not exercised by these checks; see [FIELD_TESTING.md](FIELD_TESTING.md) for the simulator and iPhone procedures.

## 11. Future accessibility routing

`NavigationManager` depends on the `RouteProviding` protocol, not on MapKit. A later accessibility-aware router (for example the campus graph with verified ramps and entrances) can return a `NavigationRoute` with its own polyline and steps and be passed in as `routeService`. Progress tracking, off-route detection, rerouting, arrival and speech would work unchanged, because they only read `NavigationRoute`. The provider would need to supply step start coordinates and instruction text; `ManeuverKind` derives turn icons from the text.
