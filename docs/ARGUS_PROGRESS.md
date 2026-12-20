# Argus progress at the Phase 1 navigation overhaul

Argus now supports a complete walking trip inside the iPhone app, from choosing a destination to hearing an arrival announcement. The main question for Tennessee State University is how reliably those directions follow usable campus paths and reach the intended building entrance.

## What a user can do

- **Find a destination.** Type or speak a destination, choose a campus place, or press and hold on the map. Home uses MapKit to search beyond the curated campus list and preview a walking route with distance and estimated time.
- **Follow a route.** Start foreground GPS guidance, follow the map, hear turn instructions and repeat the current instruction. Argus filters poor readings, checks for sustained departures before requesting a new route, and considers location accuracy and route progress before announcing arrival.
- **Practice and review.** Home can simulate a selected walk. The separate Simulate tab and recorded walks use the local campus graph, which also supports testing route choices such as avoiding stairs.
- **Collect evidence.** Record a foreground walk with GPS readings and marked events, save it locally, and replay it for comparison. Profile and sensor screens support saved places and hardware diagnostics.

## What changed in the four local commits

| Commit | Contribution |
| --- | --- |
| `3eb3cbe` | Separated progress, turn prompts, departure detection and arrival logic from the map provider so recorded or synthetic readings can exercise the logic. |
| `7ab9a1f` | Connected Home to MapKit search and walking directions, Core Location, spoken guidance and rerouting. |
| `34e74ff` | Fixed route requests while standing still, camera following and placement of the final instruction. |
| `672733c` | Documented the [navigation architecture](NAVIGATION_ARCHITECTURE.md) and [field testing procedure](FIELD_TESTING.md). |

## Evidence and remaining work

The iOS Simulator build and `python3 scripts/check_models.py` passed at `672733c`. Automated checks cover progress on parallel paths, inaccurate GPS, missed turns, rerouting, repeated prompts and early arrival, along with graph planning and recording compatibility.

The Boyd Hall to TSU Library graph replay accepted 222 of 263 GPS readings, produced two right turns and reached arrival. That result exercises the campus graph. Live MapKit guidance still needs supervised iPhone walks at TSU.

Start with Boyd Hall to the library, then repeat with other buildings and address searches. Compare suggested paths and endpoints with actual entrances, deliberately miss a turn where safe, and log prompt timing, rerouting and arrival. Campus-wide coverage, accessible entrances and live obstacle detection remain unverified. Home does not yet apply accessibility constraints to MapKit routes.
