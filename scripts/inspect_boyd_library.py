#!/usr/bin/env python3
# inspect_boyd_library.py
#
# This script inspects the OpenStreetMap candidate campus graph around the Boyd Hall to library route
# and writes two documents for the project's field survey, without changing any graph data. First it
# finds the graph's connected components (groups of nodes that are linked to each other, ignoring
# direction) and lists their sizes. It then finds the five graph nodes nearest to each end of the
# demonstration route, and searches for a path between the two nearest nodes using Dijkstra's
# algorithm over edges that are allowed, with the same extra costs the app uses for crossings, rough
# surfaces and steep slopes. Next it lists pairs of nodes within 10 m of each other that belong to
# different components, because these may be gaps in the map that need checking on foot. All of this is
# written as a Markdown report, CAMPUS_GRAPH_REVIEW.md, which also lists the evidence still missing.
# Finally it draws an SVG survey map showing the candidate paths coloured by component, the found path,
# the demonstration route, the recorded walk and its marks, dead-end nodes, and a scale bar. Nearby
# points are never joined automatically, because closeness does not prove a walkable connection.
"""Read-only candidate topology audit and local survey map; never creates graph connections."""
import collections
import csv
import heapq
import html
import json
import math
from pathlib import Path

# The project root folder, and the folder the report and map are written to.
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'docs/semester-one'

# Great-circle (haversine) distance in metres between two coordinates; 6,371,000 m is the Earth's radius.
def distance(a, b):
    p, q = math.radians(a['latitude']), math.radians(b['latitude'])
    return 6371000 * 2 * math.asin(min(1, math.sqrt(math.sin((p-q)/2)**2 + math.cos(p)*math.cos(q)*math.sin(math.radians(a['longitude']-b['longitude'])/2)**2)))

def main():
    # Inputs: the OSM candidate graph, the demonstration graph (for the route ends), and the recorded walk.
    graph = json.loads((ROOT/'data/campus/tsu_candidate_graph.json').read_text())
    demo = json.loads((ROOT/'Argus/Resources/CampusData/boyd_library_graph.json').read_text())
    walk = json.loads((ROOT/'Argus/Resources/Recordings/BoydWalkSample.json').read_text())
    nodes = {n['id']: n for n in graph['nodes']}
    # `adjacent`: every neighbour of each node, ignoring direction and restrictions (for components).
    # `directed`: only edges a walker may use, each as (neighbour, cost, edge), for the path search.
    adjacent = collections.defaultdict(set)
    directed = collections.defaultdict(list)
    for e in graph['edges']:
        adjacent[e['from']].add(e['to']); adjacent[e['to']].add(e['from'])
        # Restricted or explicitly inaccessible edges are left out of the path search.
        if e['restricted'] or e['accessible'] == 'no':
            continue
        # Cost = length × 1.2 for a crossing × 1.3 for a rough surface × 1.4 for a slope over 5%.
        cost=e['lengthMeters']*(1.2 if e['crossing']=='yes' else 1)*(1.3 if e.get('surface') in ['gravel','unpaved','cobblestone','ground'] else 1)*(1.4 if abs(e.get('slopePercent') or 0)>5 else 1)
        directed[e['from']].append((e['to'],cost,e))
        if e['bidirectional']: directed[e['to']].append((e['from'],cost,e))
    # Connected components by depth-first search: start at the smallest unvisited node ID, collect
    # everything reachable from it, and repeat until every node belongs to a component.
    components=[]; unseen=set(nodes)
    while unseen:
        seed=min(unseen); stack=[seed]; found=set()
        while stack:
            n=stack.pop()
            if n in found: continue
            found.add(n); stack.extend(adjacent[n]-found)
        unseen-=found; components.append(found)
    # Largest component first (ties broken by smallest node ID), so C1 is the biggest group.
    components.sort(key=lambda c: (-len(c),min(c)))
    # Each node's component number (1-based), used as the C1, C2, ... labels.
    membership={n:i+1 for i,c in enumerate(components) for n in c}
    # The first and last demonstration nodes: the approximate Boyd Hall and library anchors.
    ends=[demo['nodes'][0],demo['nodes'][-1]]
    nearby=[]
    # Report heading, overall counts (nodes with no neighbours are "isolated"), and the component table.
    lines=['# Boyd Hall–library candidate graph inspection','', 'Generated from the preserved local OSM import. Components are weak/undirected connectivity, not proof of a legal pedestrian route. IDs C1… are sorted by descending node count. No graph data is modified.','',f"{len(nodes)} nodes; {len(graph['edges'])} edges; {len(components)} weak components; {sum(not adjacent[n] for n in nodes)} isolated nodes.",'','| Component | Nodes | Edges |','| --- | ---: | ---: |']
    for i,c in enumerate(components,1):
        # An edge is counted in the component that contains its starting node.
        lines.append(f"| C{i} | {len(c)} | {sum(e['from'] in c for e in graph['edges'])} |")
    lines += ['', '## Candidate endpoint associations', '', 'The Boyd/library anchors come from the approximate demonstration trace, not surveyed doors. Nearest nodes below are inspection targets only; no entrance connector is implied.', '', '| Anchor | Candidate node | Distance (m) | Component | Degree |', '| --- | --- | ---: | --- | ---: |']
    # For each anchor, list the five closest graph nodes and remember the very closest one.
    for end in ends:
        nearest=sorted(nodes, key=lambda n: distance(end['coordinate'],nodes[n]['coordinate']))[:5]
        nearby.append(nearest[0])
        for n in nearest: lines.append(f"| {end['name']} | {n} | {distance(end['coordinate'],nodes[n]['coordinate']):.2f} | C{membership[n]} | {len(adjacent[n])} |")
    # Traverse only existing permitted directed edges; nearest endpoint associations are NOT added edges.
    # Dijkstra's algorithm with a priority queue (heapq) of (cost so far, node). `costs` holds the best
    # known cost to each node and `previous` the (node, edge) it was reached from.
    start,end=nearby; queue=[(0,start)]; costs={start:0}; previous={}
    while queue:
        cost,n=heapq.heappop(queue)
        # Skip queue entries that are out of date because a cheaper route was found later.
        if cost!=costs[n]: continue
        if n==end: break
        for other,w,e in directed[n]:
            if cost+w<costs.get(other,float('inf')):
                costs[other]=cost+w; previous[other]=(n,e); heapq.heappush(queue,(cost+w,other))
    # Rebuild the path by following `previous` back from the end, then reverse it into walking order.
    path=[]
    if end in costs:
        n=end
        while n!=start:
            n,e=previous[n]; path.append(e)
        path.reverse()
    # Path summary (or a clear "no route" message), then one table row per edge on the path.
    lines += ['', '## Existing candidate path', '', f"Nearest-node path: {len(path)} edges, {sum(e['lengthMeters'] for e in path):.1f} m; weighted cost {costs.get(end, float('inf')):.1f}. This excludes the unverified anchor-to-node gaps and does not establish door access." if path else 'No permitted directed route exists between the nearest candidate nodes. Do not bridge this failure automatically.', '', '| Edge | From | To | Stairs | Access | Source |', '| --- | --- | --- | --- | --- | --- |']
    for e in path: lines.append(f"| {e['id']} | {e['from']} | {e['to']} | {e['stairs']} | {e['accessible']} | {e['source']} |")
    # Small, explicit corridor rather than every pair of nodes across campus.
    # The corridor is the demonstration route's bounding box plus a margin of 0.0005° longitude
    # (about 45 m here) and 0.0004° latitude (about 44 m). bounds = (west, east, south, north).
    coords=[n['coordinate'] for n in demo['nodes']]
    bounds=(min(p['longitude'] for p in coords)-.0005,max(p['longitude'] for p in coords)+.0005,min(p['latitude'] for p in coords)-.0004,max(p['latitude'] for p in coords)+.0004)
    def inside(p): return bounds[0]<=p['longitude']<=bounds[1] and bounds[2]<=p['latitude']<=bounds[3]
    local=[n for n in nodes if inside(nodes[n]['coordinate'])]
    # Every pair of corridor nodes (each pair once) that is within 10 m but in different components.
    gaps=[]
    for i,a in enumerate(local):
        for b in local[i+1:]:
            d=distance(nodes[a]['coordinate'],nodes[b]['coordinate'])
            if membership[a]!=membership[b] and d<=10: gaps.append((d,a,b))
    gaps.sort()  # Closest pairs first.
    lines+=['','## Nearby disconnected candidates','',f"Within the illustrated corridor: {len(local)} nodes across components {sorted(set(membership[n] for n in local))}; {len(gaps)} cross-component node pairs within 10 m. Proximity can represent a wall, stairs, separate levels, disconnected door records, or missing map topology; it does not establish a missing physical connection.",'','| Separation (m) | Node A / component | Node B / component |','| ---: | --- | --- |']
    for d,a,b in gaps: lines.append(f'| {d:.2f} | {a} / C{membership[a]} | {b} / C{membership[b]} |')
    # Checklist of evidence still needed before any route could be approved.
    lines+=['','## Missing evidence','', '- No Boyd/library `placeID` association exists in the candidate graph unless listed below. A named building footprint is not a verified entrance.',f"- Named entrance records: {[(n['id'],n.get('name'),n.get('placeID')) for n in nodes.values() if n.get('placeID')] or 'none'}.", '- Survey both endpoint-to-path connections, every route junction, steps/ramp alternatives and destination door before constructing an approved route.', '- Record shared physical junction identity, direction, level, restriction, surface, width, slope, curb cuts and photographs. Retain source IDs and observer/date metadata.', '- Check apparent gaps on foot and against independent evidence. Only add an edge after documenting the actual walkable segment; never join by distance alone.', '', 'Map: `BOYD_LIBRARY_SURVEY.svg`. Full source attribution: © OpenStreetMap contributors, ODbL 1.0; see `data/campus/README.md`. The overlay recording is observational, not surveyed truth.']
    (OUT/'CAMPUS_GRAPH_REVIEW.md').write_text('\n'.join(lines)+'\n')
    # Standalone SVG in local coordinates, no remote tiles or live location transmission.
    # Longitude is multiplied by cos(36.165°), the campus latitude, so east-west and north-south
    # distances use the same scale. The drawing fits in an 880 × 580 pixel area starting at (60, 100).
    width,height=1000,1000
    scale=min(880/((bounds[1]-bounds[0])*math.cos(math.radians(36.165))),580/(bounds[3]-bounds[2]))
    # Converts a coordinate to SVG pixels; y is flipped because SVG y grows downward, so north is up.
    def xy(p): return (60+(p['longitude']-bounds[0])*math.cos(math.radians(36.165))*scale,100+(bounds[3]-p['latitude'])*scale)
    # Formats a list of coordinates as an SVG "points" string, such as "10.0,20.0 30.0,40.0".
    def points(ps): return ' '.join(f'{x:.1f},{y:.1f}' for x,y in map(xy,ps))
    # SVG opening tag, background, title and subtitle.
    svg=[f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}"><rect width="100%" height="100%" fill="#faf9f6"/>','<g font-family="Arial" fill="#17243b"><text x="40" y="35" font-size="24">Boyd Hall–library: field survey working map</text><text x="40" y="62" font-size="14">Unverified geometry • North ↑ • existing candidate paths only • no inferred connectors</text>']
    # Candidate edges in the corridor, coloured by component (four colours, reused in turn).
    colors=['#809bb5','#c56f25','#8d62ae','#378c75']
    for e in graph['edges']:
        if any(inside(p) for p in e['geometry']):
            svg.append(f'<polyline points="{points(e["geometry"])}" fill="none" stroke="{colors[(membership[e["from"]]-1)%4]}" stroke-width="2"><title>{html.escape(e["id"])} C{membership[e["from"]]}</title></polyline>')
    # The found path (thick green), the demonstration route (pink dashed), and the recorded GPS fixes (blue).
    for e in path: svg.append(f'<polyline points="{points(e["geometry"])}" fill="none" stroke="#207c38" stroke-width="5" opacity=".7"/>')
    svg.append(f'<polyline points="{points(coords)}" fill="none" stroke="#df4270" stroke-width="3" stroke-dasharray="8 5"/>')
    svg.append(f'<polyline points="{points(walk["readings"])}" fill="none" stroke="#006cbb" stroke-width="1.5" opacity=".65"/>')
    # Orange dots for corridor nodes with zero or one neighbour: dead ends worth checking.
    for n in local:
        if len(adjacent[n])<=1:
            x,y=xy(nodes[n]['coordinate']);svg.append(f'<circle cx="{x}" cy="{y}" r="3" fill="#d17622"><title>{n} C{membership[n]} degree {len(adjacent[n])}</title></circle>')
    # Pink circles and labels for the two approximate anchors.
    for n in ends:
        x,y=xy(n['coordinate']);svg.append(f'<circle cx="{x}" cy="{y}" r="6" fill="#df4270"/><text x="{x-150}" y="{y-22}" font-size="15">{n["name"]} approximate anchor</text>')
    # Each manual mark from the walk is drawn at the GPS fix closest in time, with a number nudged by a
    # hand-picked offset (this list assumes at most five marks) and a legend line on the right.
    for index, mark in enumerate(walk['marks'], 1):
        fix=min(walk['readings'],key=lambda f:abs(f['time']-mark['time'])); x,y=xy(fix)
        dx,dy=[(12,25),(12,0),(-25,-12),(-15,0),(8,12)][index-1]
        svg.append(f'<circle cx="{x}" cy="{y}" r="5" fill="#006cbb"/><text x="{x+dx}" y="{y+dy}" font-size="13" font-weight="bold">{index}</text>')
        svg.append(f'<text x="650" y="{100+index*22}" font-size="13">{index}. {mark["label"]} at {mark["time"]-walk["started"]:.1f}s</text>')
    # Scale bar: 50 m ÷ about 111,195 m per degree of latitude gives degrees, then × scale gives pixels.
    bar=50/111194.9*scale
    svg+= [f'<path d="M60 690 h{bar:.1f}" stroke="#17243b" stroke-width="3"/><text x="60" y="712" font-size="13">50 m (approximate)</text>', '<text x="40" y="745" font-size="14">Pink dashed: demo reference · Blue: recorded fixes · Green: candidate nearest-node path</text>', '<text x="40" y="770" font-size="12">Orange dots: degree 0/1 nodes · © OpenStreetMap contributors, ODbL 1.0 · Observations are not verification</text></g></svg>']
    (OUT/'BOYD_LIBRARY_SURVEY.svg').write_text('\n'.join(svg))
    print(f'Wrote graph review and map: {len(components)} components, {len(gaps)} nearby pairs, {len(path)} path edges')

if __name__=='__main__': main()
