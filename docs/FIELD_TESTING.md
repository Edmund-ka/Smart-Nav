# Field testing: Home navigation

This guide covers three levels of testing for the Phase 1 Home navigation. Keep them separate when reporting results:

1. **Automated checks**: model logic only, no phone, no MapKit, no GPS.
2. **Simulator testing**: the real app with MapKit and a simulated GPS position.
3. **Physical iPhone testing**: real GPS, compass, speech and walking at TSU.

Passing 1 or 2 does not show that 3 will pass. GPS near buildings is much noisier than any simulated route.

## 1. Automated checks

```sh
python3 scripts/check_models.py
xcrun swift-format lint --strict --recursive Argus Tests
```

The live-navigation line must read `PASS: live navigation distance, projection, progress, step advance, parallel paths, off-route, accuracy filter, cooldown, arrival, speech de-duplication, state transitions and reroute reset`.

## 2. Simulator testing

Build and run the `Smart_nav` scheme on an iOS 26.5 simulator, allow location access, then set the position from Terminal (replace `<udid>` with the simulator's id from `xcrun simctl list devices booted`):

```sh
xcrun simctl location <udid> set 36.16567,-86.82768
```

Walk a route at walking pace (waypoints are `latitude,longitude` pairs along the path you want to follow):

```sh
xcrun simctl location <udid> start --speed=1.4 --interval=1 36.16567,-86.82768 36.16540,-86.82820 36.16600,-86.82900
```

Stop it with `xcrun simctl location <udid> clear`.

### Simulator scenarios

Status reflects what was actually run during Phase 1 development (simulated GPS, iPhone 17 Pro simulator, iOS 26.5).

| Scenario | How | Expected | Phase 1 result |
| --- | --- | --- | --- |
| Map shows user | Set a location, open Home | Map centers on the blue dot, not the TSU fallback | Passed |
| Campus search | Type "Library" | TSU Library first, then MapKit places with addresses | Passed |
| Address search | Type "Fisk University" | Suggestions with addresses; selecting shows a 2.6 km route | Passed |
| Long-press destination | Touch and hold the map | Reverse-geocoded name, route preview | Passed |
| Stationary user | Wait > 30 s without moving, then pick a destination | Route still calculated | Passed (after fix) |
| Route preview | Pick any destination | Route line, marker, time, distance, ETA, Start, Cancel | Passed |
| Live guidance | Start, then `simctl location start` along the route | Instructions advance, remaining distance drops | Passed |
| Arrival | Walk to the end of the route | "You have arrived at …", arrival card, Done returns to search | Passed |
| Off route | Walk 30 m away from the route | After 3 readings: "Recalculating route.", new route drawn | Passed |
| Reroute cooldown | Keep walking away | Next reroute no sooner than 15 s later | Passed (second request ~19 s later) |
| Simulate this walk | Tap "Simulate this walk (testing)" | Labeled "Simulated walk: GPS is not used"; steps advance | Passed |
| Mute | Tap the speaker button | Icon shows muted | Passed (icon); audio not checked |
| Other tabs | Open Simulate, Record, Profile | Screens load as before | Passed (opened only) |
| Location denied | Deny permission in Settings | Explanation and Open Settings button | Not run |
| Offline | Disable network on the Mac | "Routes need an internet connection…" with Try again | Not run |
| Spoken audio | Listen during guidance | Clear speech, no overlap | Not run (simulator audio not checked) |

## 3. Physical iPhone testing at TSU

### Before you go

1. Install a Debug build on the iPhone from Xcode (your own signing team).
2. Settings → Privacy & Security → Location Services → Argus: **While Using the App**, **Precise Location on**.
3. Turn the ringer and media volume up; make sure Silent mode does not mute speech in your test.
4. Fully charge the phone. Navigation keeps the screen on and uses GPS continuously.
5. In Argus, Profile: check the speech rate and that Vibration feedback is on.
6. Bring a second person if possible to watch for safety and take notes. Never look at the phone while crossing a street.

Record each run in a notes table: time, start, destination, weather, route distance shown, what was said, when it was said (where you were), any wrong instruction, reroutes, arrival distance from the door, and problems.

### Test A: location and map

1. Stand outside Boyd Hall in the open for 30 s.
2. Open Argus. Expected: the map centers on you within a few seconds; the blue dot is within about 10 m of where you are.
3. Turn around. Expected: the heading cone on the dot turns with you.
4. Pan the map away, then tap the recenter button. Expected: the map returns to you.

### Test B: search and preview

1. Search "Library". Pick **TSU Library**. Expected: a walking route along footpaths (not a straight line), with time, distance and arrival time.
2. Tap Cancel. Search a street address off campus (for example a nearby business). Expected: address suggestions; selecting one shows a route.
3. Long-press a building on the map. Expected: its name or address, and a route.
4. Turn on Airplane Mode and search. Expected: a clear offline message, no crash. Turn Airplane Mode off.

### Test C: normal walk, Boyd Hall → TSU Library

1. From outside Boyd Hall, select TSU Library and tap **Start**.
2. Expected at start: "Starting navigation to TSU Library…" with the first instruction. The map tilts to follow you, heading up.
3. Walk at normal pace following the route.
4. For each turn, note where you were when Argus said "In N meters, …" and "Turn …". Expected: the warning about 30 m before, the turn about 10 m before. Each sentence once only.
5. Check the banner distance decreases and the walked part of the line turns grey.
6. Tap **Repeat** once. Expected: the current instruction is spoken again.
7. Tap **Mute**, walk 20 m, tap again. Expected: nothing spoken while muted; the banner still updates.
8. Walk to the library. Expected: "Your destination is about 30 meters ahead.", then "You have arrived at TSU Library." near the library's map point, and the arrival card. Note how far the announcement was from the actual entrance. Argus does not claim it is the entrance.

### Test D: deliberate wrong turn

1. Start a route of at least 300 m.
2. At a turn, go the other way and keep walking for about 60 m.
3. Expected: after you are more than 25 m from the line for three readings, "Recalculating route." and a new route from where you are. Not before about 25 m.
4. Keep walking the wrong way. Expected: further reroutes at most every 15 s, never a burst.
5. Follow the new route to arrival.

### Test E: GPS stress

1. Walk a route that passes close to tall buildings or under a covered walkway.
2. Expected: possibly "Weak GPS signal" in the controls; no false reroute while accuracy is poor; no repeated speech.
3. Note any false off-route or false arrival with the location and time.

### Test F: interruptions

1. During guidance, switch to another tab and back. Expected: guidance continues.
2. Lock the phone briefly and unlock. Argus uses When-In-Use location only; note what happens to guidance and speech while locked.
3. Tap **End**. Expected: "Navigation ended.", speech stops, the route clears.

### After the walk

- Copy the notes into `docs/semester-one/` or the project report with the date.
- Report only what was observed. If a test was skipped, say so.
- Thresholds to adjust (if needed) are in `Argus/Navigation/NavigationConfiguration.swift`; re-run the automated checks after any change.
