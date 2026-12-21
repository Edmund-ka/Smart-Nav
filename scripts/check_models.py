#!/usr/bin/env python3
# check_models.py
#
# This script builds and runs Argus's automated model checks. Rather than launching the iPhone app, it
# collects the app's pure model and logic files (walk data, greeting, voice parser, places, simulation
# route, turn instructions, off-route detector, saved places, and every CampusMap and Guidance file
# except the four that need live sensors, speech, or the app's UI state), adds the test files in Tests/,
# and compiles them all together with the Swift compiler `swiftc` into one small command-line program.
# It then runs that program, passing the app's Resources folder so the checks can load the bundled map,
# route, and recorded walk. If the script is run with `--report`, the program also writes the
# evaluation report to docs/semester-one/EVALUATION.md. Everything is built in a temporary folder that
# is deleted afterwards, and `check=True` makes the script stop with an error if compiling or any check
# fails. Run it from anywhere with: python3 scripts/check_models.py [--report]
"""Compile and test the actual model files without starting the iOS app or sensors."""
from pathlib import Path
import subprocess
import tempfile
import sys

# The project root folder (the parent of scripts/), so paths work no matter where the script is run from.
ROOT = Path(__file__).resolve().parents[1]
# App model files and test files compiled into the check program. ModelChecks.swift contains @main.
SOURCES = [
    "Argus/Screens/WalkRecording/WalkData.swift",
    "Argus/Screens/Home/HomeGreeting.swift",
    "Argus/Screens/Home/VoiceDestinationParser.swift",
    "Argus/Shared/Navigation/CampusPlace.swift",
    "Argus/Shared/Navigation/SimulationRoute.swift",
    "Argus/Shared/Navigation/TurnInstruction.swift",
    "Argus/Shared/Navigation/OffRouteDetector.swift",
    "Argus/Shared/Preferences/SavedPlaces.swift",
    "Argus/Navigation/NavigationConfiguration.swift",
    "Argus/Navigation/NavigationRoute.swift",
    "Argus/Navigation/NavigationState.swift",
    "Argus/Navigation/RouteProgressTracker.swift",
    "Argus/Navigation/ArrivalDetector.swift",
    "Argus/Navigation/InstructionAnnouncer.swift",
    "Argus/Navigation/RouteGuidanceEngine.swift",
    "Argus/Navigation/SimulatedWalk.swift",
    "Tests/LiveNavigationChecks.swift",
    "Tests/WalkModelChecks.swift",
    "Tests/NavigationChecks.swift",
    "Tests/NavigationEvaluationChecks.swift",
    "Tests/NavigationVerificationChecks.swift",
    "Tests/ModelChecks.swift",
]


# Also add every Swift file in Shared/CampusMap and Shared/Guidance, in sorted order, except the files
# that depend on the device (speech/haptics output and the map store).
SOURCES += [str(p.relative_to(ROOT)) for folder in ("CampusMap", "Guidance")
            for p in sorted((ROOT / "Argus/Shared" / folder).glob("*.swift"))
            if p.name not in {"GuidanceOutput.swift", "CampusMapStore.swift"}]

def main():
    # Keep compiler caches and test binaries out of the source tree.
    with tempfile.TemporaryDirectory(prefix="argus-model-checks-") as directory:
        temporary = Path(directory)
        executable = temporary / "checks"
        # Step 1: compile all sources into one executable called "checks".
        subprocess.run([
            "swiftc", "-module-cache-path", str(temporary / "cache"),
            *(str(ROOT / source) for source in SOURCES), "-o", str(executable),
        ], check=True)
        # Step 2: run it with the Resources folder, plus the report path only when --report was given.
        subprocess.run([str(executable), str(ROOT / "Argus/Resources"), *([str(ROOT / "docs/semester-one/EVALUATION.md")] if "--report" in sys.argv else [])], check=True)


# Run main() only when the file is executed as a script, not when it is imported.
if __name__ == "__main__":
    main()
