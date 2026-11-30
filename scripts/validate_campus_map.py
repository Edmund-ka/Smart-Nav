#!/usr/bin/env python3
# validate_campus_map.py
#
# This script checks campus map files using exactly the same Swift code the iPhone app uses, so a file
# that passes here will load and validate the same way in the app. It writes a tiny Swift program
# (stored in the MAIN string below) into a temporary folder, compiles it together with four of the
# app's CampusMap files (geometry, graph model, validator, and file-format decoder), and runs it on
# every path given on the command line. For each file the program prints the number of nodes and
# edges and the validator's summary of errors and warnings. If any file cannot be read or has
# validation errors, the script exits with code 1 so that a failure is easy to notice or automate.
# Example: python3 scripts/validate_campus_map.py data/campus/tsu_candidate_graph.json
"""Run the iPhone's production graph loader and validator against JSON or GeoJSON files."""
from pathlib import Path
import subprocess
import sys
import tempfile
# The project root folder (the parent of scripts/).
ROOT=Path(__file__).resolve().parents[1]
# The app's own map files needed to decode and validate a graph.
SOURCES=['MapGeometry.swift','CampusGraph.swift','GraphValidator.swift','GraphFileFormat.swift']
# Swift source for the small validator program. It loops over the file paths, decodes each one
# (JSON or GeoJSON), validates it, prints the results, and exits with 1 if anything failed.
# Inside this Python string, "\\n" and "\\(" become \n and \( in the Swift file.
MAIN='''import Foundation
@main struct Validate {
 static func main() {
  var failed = false
  for path in CommandLine.arguments.dropFirst() {
   print("\\nDataset: " + path)
   do {
    let graph = try GraphFileFormat.decode(Data(contentsOf: URL(fileURLWithPath: path)))
    let result = GraphValidator.validate(graph)
    print("\\(graph.nodes.count) nodes · \\(graph.edges.count) edges")
    print(result.summary)
    failed = failed || !result.errors.isEmpty
   } catch { print("ERROR: \\(error)"); failed = true }
  }
  if failed { exit(1) }
 }
}
'''
# Build in a temporary folder that is deleted automatically afterwards.
with tempfile.TemporaryDirectory(prefix='argus-graph-validation-') as folder:
    folder=Path(folder)
    # Save the Swift program to Validate.swift.
    source=folder/'Validate.swift';source.write_text(MAIN)
    exe=folder/'validate'
    # Compile the app's map files plus Validate.swift; check=True stops the script if compiling fails.
    subprocess.run(['swiftc','-module-cache-path',str(folder/'cache'),*[str(ROOT/'Argus/Shared/CampusMap'/s) for s in SOURCES],str(source),'-o',str(exe)],check=True)
    # Run the validator on the given files and pass its exit code back to whoever ran this script.
    result=subprocess.run([str(exe),*sys.argv[1:]])
    sys.exit(result.returncode)
