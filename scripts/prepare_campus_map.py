#!/usr/bin/env python3
# prepare_campus_map.py
#
# This script creates the campus graph files that the Argus app loads. It has two sources. With
# `--trace` it converts the existing hand-drawn Boyd Hall to library route (a GeoJSON line) into a small
# demonstration graph, with one node per point and one edge between each pair of neighbouring points.
# With `--fetch` it downloads walking paths, buildings, entrances, and crossings around the TSU campus
# from the OpenStreetMap Overpass API and saves the raw data; with `--osm FILE` it converts such raw
# data into a much larger candidate graph. Each OSM path ("way") becomes edges between its consecutive
# nodes, and its OSM tags fill in facts such as stairs, crossings, wheelchair access, surface, slope,
# one-way direction, and access restrictions. Anything the tags do not say is recorded as "unknown"
# instead of being guessed. Paths are only connected where OSM says they share the same node, never
# just because two points are close. Every imported node and edge is marked "candidate", never
# "verified", because only an on-the-ground survey can verify a route. Each graph is written as JSON,
# with a GeoJSON copy for viewing in map tools, and keeps its source and licence information.
"""Acquire candidate OSM data or convert the existing trace. Never mark imports verified."""
import argparse
import datetime
import json
import math
from pathlib import Path
import urllib.parse
import urllib.request

# The project root folder (the parent of scripts/).
ROOT = Path(__file__).resolve().parents[1]
# Bounding box around the campus: south latitude, west longitude, north latitude, east longitude.
BBOX = '36.160,-86.837,36.173,-86.819'
# Overpass query: walkable ways, buildings, entrance nodes and crossing nodes inside the box, plus
# (">") the nodes those ways use, so every way's coordinates are available.
QUERY = f'''[out:json][timeout:45];(way[highway~"^(footway|path|pedestrian|steps)$"]({BBOX});way[building]({BBOX});node[entrance]({BBOX});node[highway=crossing]({BBOX}););out body;>;out skel qt;'''


# Great-circle distance in metres between two coordinates, using the haversine formula.
# 12,742,000 m is the Earth's diameter (2 × 6,371,000 m); min(1, h) guards against rounding above 1.
def distance(a, b):
    lat1, lat2 = map(math.radians, (a['latitude'], b['latitude']))
    dl = math.radians(b['longitude'] - a['longitude'])
    h = math.sin((lat2-lat1)/2)**2 + math.cos(lat1)*math.cos(lat2)*math.sin(dl/2)**2
    return 12742000 * math.asin(math.sqrt(min(1, h)))


# Builds one graph node in the app's JSON format. The name defaults to the ID; always a candidate.
def node(identifier, lat, lon, name='', entrance=False, place=None):
    return dict(id=identifier, name=name or identifier, coordinate=dict(latitude=lat, longitude=lon),
                isEntrance=entrance, placeID=place, verification='candidate')


# Builds one straight edge from node a to node b, reading accessibility facts from OSM tags.
def edge(identifier, a, b, source, tags=None):
    tags = tags or {}
    # highway=steps means stairs; otherwise stairs are unknown unless explicitly tagged stairs=no.
    stairs = 'yes' if tags.get('highway') == 'steps' else 'unknown'
    # Missing attributes remain unknown, even on a mapped pedestrian path.
    if tags.get('stairs') == 'no': stairs = 'no'
    # wheelchair=yes/designated means accessible, wheelchair=no means not; anything else is unknown.
    accessible = {'yes': 'yes', 'no': 'no', 'designated': 'yes'}.get(tags.get('wheelchair'), 'unknown')
    # Slope is only read when the incline tag is a percentage such as "6%"; "up" or "down" are skipped.
    slope = None
    try:
        if tags.get('incline', '').endswith('%'): slope = float(tags['incline'][:-1])
    except ValueError:
        pass
    # "from" is a Python keyword, so it is passed through **{...}. The edge is two-way unless tagged
    # oneway:foot=yes, and restricted when foot or general access is "no" or "private".
    return dict(id=identifier, **{'from': a['id']}, to=b['id'], geometry=[a['coordinate'], b['coordinate']],
                lengthMeters=distance(a['coordinate'], b['coordinate']), bidirectional=tags.get('oneway:foot') != 'yes',
                stairs=stairs, crossing='yes' if tags.get('footway') == 'crossing' else 'unknown',
                accessible=accessible, surface=tags.get('surface'), slopePercent=slope,
                restricted=tags.get('foot') in ('no', 'private') or tags.get('access') in ('no', 'private'),
                verification='candidate', source=source)


# Wraps nodes and edges with the graph's metadata (schema version, ID, name, data version, sources).
def make_graph(identifier, name, demo, sources, nodes, edges):
    return dict(schemaVersion=1, id=identifier, name=name, version='2026-11-16',
                isDemonstration=demo, sources=sources, nodes=nodes, edges=edges)


# Converts the bundled Boyd Hall to library line into a demonstration graph.
def trace_graph():
    trace = json.loads((ROOT/'Argus/Resources/Routes/boyd_to_library.geojson').read_text())
    # The coordinates of the feature whose id is "route". GeoJSON stores [longitude, latitude].
    coords = next(f for f in trace['features'] if f['id']=='route')['geometry']['coordinates']
    # Nodes trace-0 ... trace-N. The first is Boyd Hall and the last is the TSU Library; only those two
    # are marked as entrances and linked to a place ID.
    nodes = [node(f'trace-{i}', lat, lon, 'Boyd Hall' if i==0 else 'TSU Library' if i==len(coords)-1 else '',
                  i in (0,len(coords)-1), 'boyd' if i==0 else 'library' if i==len(coords)-1 else None)
             for i,(lon,lat) in enumerate(coords)]
    source = 'Existing approximate screenshot trace; entrances unverified'
    sources = [dict(name=source, url='local:boyd_to_library.geojson',
                    license='Source imagery attribution retained; trace for project demonstration, redistribution rights not established',
                    retrieved='Existing project data, 2026-11-16')]
    # One edge between each node and the next (zip pairs each node with its neighbour).
    return make_graph('boyd-library-demo','Boyd Hall to library — demonstration trace',True,sources,nodes,
                      [edge(f'trace-edge-{i}',a,b,source) for i,(a,b) in enumerate(zip(nodes,nodes[1:]))])


# Converts raw Overpass JSON into the candidate campus graph.
def osm_graph(raw):
    elements = raw['elements']
    # All raw nodes by ID, and only the ways that are walking paths (buildings are left out).
    raw_nodes = {e['id']:e for e in elements if e['type']=='node'}
    paths = [e for e in elements if e['type']=='way' and e.get('tags',{}).get('highway') in ('footway','path','pedestrian','steps')]
    # Keep only nodes used by a path, plus entrance and crossing nodes.
    used = {n for way in paths for n in way['nodes']}
    used.update(e['id'] for e in raw_nodes.values() if 'entrance' in e.get('tags',{}) or e.get('tags',{}).get('highway')=='crossing')
    nodes = {}
    # Sorted so the output file is the same on every run. A path that names a node missing from the
    # download means the data is incomplete, so stop with an error rather than guess.
    for key in sorted(used):
        e = raw_nodes.get(key)
        if e is None: raise ValueError(f'Missing source node {key}')
        tags = e.get('tags',{})
        nodes[key] = node(f'osm-node-{key}',e['lat'],e['lon'],tags.get('name',''),'entrance' in tags)
    edges = []
    # Each pair of consecutive nodes along a way becomes one edge, linked back to its OSM way.
    for way in sorted(paths,key=lambda w:w['id']):
        for i,(a,b) in enumerate(zip(way['nodes'],way['nodes'][1:])):
            tags = dict(way.get('tags',{}))
            # oneway:foot=-1 means one-way against the drawn direction: swap the ends and treat it as one-way.
            if tags.get('oneway:foot') == '-1':
                a,b = b,a
                tags['oneway:foot']='yes'
            edges.append(edge(f"osm-way-{way['id']}-{i}",nodes[a],nodes[b],f"https://www.openstreetmap.org/way/{way['id']}",tags))
    # Required OpenStreetMap attribution and licence, with the data's timestamp when available.
    sources = [dict(name='© OpenStreetMap contributors',url='https://www.openstreetmap.org/copyright',
                    license='Open Database License (ODbL) 1.0',retrieved=raw.get('osm3s',{}).get('timestamp_osm_base','unknown'))]
    # Only exact shared OSM node IDs connect paths. Buildings remain in the raw source inventory.
    return make_graph('tsu-osm-candidate','TSU OpenStreetMap candidate paths',False,sources,list(nodes.values()),edges)


# Reads the command-line options and writes the chosen graph.
def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fetch',action='store_true')  # Download fresh OSM data first.
    parser.add_argument('--osm',type=Path)  # Convert an existing raw OSM file.
    parser.add_argument('--trace',action='store_true')  # Convert the demonstration route instead.
    parser.add_argument('--output',type=Path)  # Optional output path.
    args=parser.parse_args()
    folder=ROOT/'data/campus'
    folder.mkdir(parents=True,exist_ok=True)
    if args.fetch:
        # Save the query for reference, send it to Overpass, and keep the raw reply for later imports.
        (folder/'tsu.overpassql').write_text(QUERY+'\n')
        request=urllib.request.Request('https://overpass-api.de/api/interpreter',
                    data=urllib.parse.urlencode({'data':QUERY}).encode(),headers={'User-Agent':'Argus-campus-research/1.0'})
        with urllib.request.urlopen(request,timeout=55) as response: raw=json.load(response)
        (folder/'osm-source.json').write_text(json.dumps(raw,indent=2)+'\n')
        args.osm=folder/'osm-source.json'
    if args.trace:
        graph=trace_graph()
        output=args.output or ROOT/'Argus/Resources/CampusData/boyd_library_graph.json'
    elif args.osm:
        graph=osm_graph(json.loads(args.osm.read_text()))
        output=args.output or folder/'tsu_candidate_graph.json'
    else:
        parser.error('Choose --trace, --osm FILE, or --fetch')
    # Write the JSON graph and a GeoJSON copy with the same name.
    output.parent.mkdir(parents=True,exist_ok=True)
    output.write_text(json.dumps(graph,indent=2)+'\n')
    export_geojson(graph, output.with_suffix('.geojson'))
    print(f'{output}: {len(graph["nodes"])} nodes, {len(graph["edges"])} edges. All imported features are candidate.')

# Writes the graph as a GeoJSON FeatureCollection: nodes as Points, edges as LineStrings, and the
# graph's metadata under "campusGraph" so the app can read it back. GeoJSON order is [lon, lat].
def export_geojson(graph, output):
    metadata={k:v for k,v in graph.items() if k not in ('nodes','edges')}
    features=[]
    for node in graph['nodes']:
        props=dict(node); c=props.pop('coordinate')
        features.append(dict(type='Feature',id=node['id'],properties=props,geometry=dict(type='Point',coordinates=[c['longitude'],c['latitude']])))
    for edge in graph['edges']:
        props=dict(edge); geometry=props.pop('geometry')
        features.append(dict(type='Feature',id=edge['id'],properties=props,geometry=dict(type='LineString',coordinates=[[c['longitude'],c['latitude']] for c in geometry])))
    output.write_text(json.dumps(dict(type='FeatureCollection',campusGraph=metadata,features=features),indent=2)+'\n')

if __name__=='__main__': main()
