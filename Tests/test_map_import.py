# test_map_import.py
#
# This file contains Python unit tests for the OpenStreetMap importer in scripts/prepare_campus_map.py.
# The importer turns raw OSM data (nodes with coordinates, and "ways" that list node IDs plus tags) into
# the candidate campus graph that the app loads. The tests use a tiny made-up dataset shaped like OSM
# data, never invented observations about the real campus. The first test checks that only walkable
# ways (a footway and a set of steps) become edges, that a building outline does not, that every edge
# is marked "candidate" rather than verified, that facts OSM does not state are recorded as "unknown",
# that steps are recorded as stairs, and that a reversed one-way tag ("oneway:foot = -1") flips the
# edge's direction and makes it one-way. The second test checks that a way pointing at a node that
# does not exist makes the importer fail with an error instead of producing a broken graph.
# Run it with: python3 -m unittest Tests/test_map_import.py
"""Importer tests use synthetic OSM-shaped fixtures, never invented campus observations."""
import importlib.util
from pathlib import Path
import unittest
# The script lives in scripts/ and is not a package, so load it directly from its file path as module "m".
spec=importlib.util.spec_from_file_location('prepare',Path(__file__).parents[1]/'scripts/prepare_campus_map.py')
m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)

class MapImportTests(unittest.TestCase):
    def test_provenance_unknowns_and_no_proximity_connections(self):
        # Four nodes about 1.1 m apart, plus three ways: a footway (1-2), steps walked in reverse (3-4),
        # and a closed building outline (1-3-4-1) that is not a walking path.
        raw={'elements':[{'type':'node','id':i,'lat':36+i*0.00001,'lon':-86} for i in range(1,5)]+
             [{'type':'way','id':10,'nodes':[1,2],'tags':{'highway':'footway'}},
              {'type':'way','id':11,'nodes':[3,4],'tags':{'highway':'steps','oneway:foot':'-1'}},
              {'type':'way','id':12,'nodes':[1,3,4,1],'tags':{'building':'yes'}}]}
        graph=m.osm_graph(raw)
        # Only the two highway ways become edges; nearby nodes are never joined just because they are close.
        self.assertEqual(len(graph['edges']),2)
        # Imported data is only a candidate until someone checks it on the ground.
        self.assertTrue(all(e['verification']=='candidate' for e in graph['edges']))
        # The footway has no accessibility or stairs tags, so both are "unknown", not guessed.
        self.assertEqual(graph['edges'][0]['accessible'],'unknown')
        self.assertEqual(graph['edges'][0]['stairs'],'unknown')
        # highway=steps means stairs; "-1" reverses the way, so the edge starts at node 4 and is one-way.
        self.assertEqual(graph['edges'][1]['stairs'],'yes')
        self.assertEqual(graph['edges'][1]['from'],'osm-node-4')
        self.assertFalse(graph['edges'][1]['bidirectional'])
    def test_missing_source_node_fails(self):
        # The way refers to nodes 1 and 2, but no nodes are present, so the import must raise ValueError.
        with self.assertRaises(ValueError):
            m.osm_graph({'elements':[{'type':'way','id':1,'nodes':[1,2],'tags':{'highway':'path'}}]})

if __name__=='__main__':unittest.main()
