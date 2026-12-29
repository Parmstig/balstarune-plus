#!/usr/bin/env python3
"""Turn OpenStreetMap data of Bålsta into tile maps for Bålstarune+.

Tiles:  .  grass          f  field/meadow      g  sports pitch
        A  asphalt road   P  path/cycleway     _  paved plaza / platform / parking
        =  railway        W  water             S  sand / beach
        H  roof           w  house front wall  #  tree (on grass)
Writes one JSON per area: {name, w, h, mpt, tiles:[rows], lat, lon, places:{...}}"""
import json, math, sys, os, random

OSM = json.load(open(os.path.join(os.path.dirname(__file__), 'balsta.json')))['elements']

AREAS = {   # the three that matter most (the home street, the station, centrum) are the biggest and most exact
    'home':     dict(lat=59.56860, lon=17.51120, w=56, h=42, mpt=4.5),
    'woods':    dict(lat=59.56960, lon=17.50560, w=44, h=34, mpt=5.0),   # the big forest right next to the home street
    'station':  dict(lat=59.56930, lon=17.53000, w=48, h=36, mpt=4.5),
    'centrum':  dict(lat=59.56700, lon=17.53250, w=48, h=36, mpt=4.5),
    'kalmarsand': dict(lat=59.55200, lon=17.55620, w=36, h=27, mpt=6.5),
    # added later (the OSM export for these is tools/balsta.json, bbox 59.552,17.500 - 59.582,17.565)
    'gronadalen': dict(lat=59.56590, lon=17.52500, w=52, h=38, mpt=5.0),   # sports ground, ice rink, swimming hall
    'gamla':      dict(lat=59.57570, lon=17.51420, w=52, h=38, mpt=5.5),   # Gamla Bålsta: Bio Borgen, cafés
    'draget':     dict(lat=59.55960, lon=17.54900, w=52, h=38, mpt=5.0),   # Draget: the big supermarket, burger place
}

def proj(a):
    """lat/lon -> tile coords for area a"""
    k = math.cos(math.radians(a['lat']))
    def f(lat, lon):
        x = (lon - a['lon']) * 111320 * k / a['mpt'] + a['w'] / 2
        y = (a['lat'] - lat) * 110540 / a['mpt'] + a['h'] / 2
        return x, y
    return f

def geom(e):
    return [(p['lat'], p['lon']) for p in e.get('geometry', []) if p]

def pip(x, y, poly):
    ins = False; n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]; x2, y2 = poly[(i + 1) % n]
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1: ins = not ins
    return ins

def seg_dist(px, py, x1, y1, x2, y2):
    dx, dy = x2 - x1, y2 - y1; L = dx * dx + dy * dy
    t = 0 if L == 0 else max(0, min(1, ((px - x1) * dx + (py - y1) * dy) / L))
    return math.hypot(px - (x1 + t * dx), py - (y1 + t * dy))

ROAD_W = {'motorway': 14, 'motorway_link': 8, 'trunk': 12, 'primary': 10, 'secondary': 9, 'tertiary': 8, 'tertiary_link': 7,
          'unclassified': 7, 'residential': 6.5, 'living_street': 5.5, 'service': 4.5, 'construction': 6}
PATH_W = {'footway': 3, 'cycleway': 3.5, 'path': 2.5, 'pedestrian': 7, 'track': 3, 'steps': 3}

def build(name, a):
    f = proj(a); W, H = a['w'], a['h']
    m = [['.'] * W for _ in range(H)]
    inb = lambda pts: any(-6 <= x <= W + 6 and -6 <= y <= H + 6 for x, y in pts)
    polys, lines = [], []
    vec = dict(roads=[], paths=[], rails=[], platforms=[], buildings=[], plazas=[], fields=[], pitches=[], forests=[])
    R2 = lambda pts: [[round(x, 2), round(y, 2)] for x, y in pts]
    for e in OSM:
        t = e.get('tags', {})
        if e['type'] == 'way':
            pts = [f(*p) for p in geom(e)]
            if not pts or not inb(pts): continue
            closed = len(pts) > 3 and pts[0] == pts[-1]
            if 'building' in t and closed: polys.append((9, 'H', pts)); vec['buildings'].append(dict(pts=R2(pts[:-1]), lv=int(float(t.get('building:levels', '1') or 1)) if str(t.get('building:levels','1')).replace('.','',1).isdigit() else 1, kind=t.get('building')))
            elif t.get('landuse') in ('forest',) or t.get('natural') == 'wood': polys.append((1, 'forest', pts)); vec['forests'].append(R2(pts))
            elif t.get('landuse') in ('farmland', 'meadow', 'greenfield'): polys.append((1, 'f', pts)); vec['fields'].append(R2(pts))
            elif t.get('leisure') == 'pitch': polys.append((2, 'g', pts)); vec['pitches'].append(R2(pts))
            elif t.get('natural') == 'water' and closed: polys.append((3, 'W', pts))
            elif t.get('landuse') in ('retail', 'commercial') and closed: polys.append((1, 'plaza', pts)); vec['plazas'].append(R2(pts))
            elif t.get('amenity') == 'parking' and closed: polys.append((2, '_', pts)); vec['plazas'].append(R2(pts))
            elif t.get('railway') == 'platform' or t.get('highway') == 'platform':
                if closed: polys.append((6, '_', pts)); vec['plazas'].append(R2(pts))
                else: lines.append((6, '_', 4, pts)); vec['platforms'].append(dict(w=4 / a['mpt'], pts=R2(pts)))
            elif t.get('highway') == 'pedestrian' and closed: polys.append((5, '_', pts)); vec['plazas'].append(R2(pts))
            elif t.get('highway') in ROAD_W: lines.append((5, 'A', ROAD_W[t['highway']], pts)); vec['roads'].append(dict(w=ROAD_W[t['highway']] / a['mpt'], pts=R2(pts)))
            elif t.get('highway') in PATH_W: lines.append((4, 'P', PATH_W[t['highway']], pts)); vec['paths'].append(dict(w=PATH_W[t['highway']] / a['mpt'], pts=R2(pts)))
            elif t.get('railway') == 'rail': lines.append((7, '=', 9, pts)); vec['rails'].append(dict(w=3.2 / a['mpt'], pts=R2(pts)))
        elif e['type'] == 'relation' and t.get('natural') == 'water':
            segs = []
            for mem in e.get('members', []):
                if mem.get('role') in ('outer', 'inner') and mem.get('geometry'):
                    segs.append([f(p['lat'], p['lon']) for p in mem['geometry'] if p])
            polys.append((3, 'Wrel', segs))
    # rasterise in priority order
    cells = {}
    for y in range(H):
        for x in range(W):
            cx, cy = x + 0.5, y + 0.5
            best = (0, '.')
            for pr, kind, pts in polys:
                if pr <= best[0]: continue
                if kind == 'Wrel':
                    ins = False
                    for ring in pts:
                        for i in range(len(ring) - 1):
                            x1, y1 = ring[i]; x2, y2 = ring[i + 1]
                            if (y1 > cy) != (y2 > cy) and cx < (x2 - x1) * (cy - y1) / (y2 - y1) + x1: ins = not ins
                    if ins: best = (pr, 'W')
                else:
                    xs = [p[0] for p in pts]; ys = [p[1] for p in pts]
                    if min(xs) <= cx <= max(xs) and min(ys) <= cy <= max(ys) and pip(cx, cy, pts): best = (pr, kind)
            for pr, kind, wid, pts in lines:
                if pr <= best[0]: continue
                half = wid / a['mpt'] / 2 + 0.15
                for i in range(len(pts) - 1):
                    if seg_dist(cx, cy, *pts[i], *pts[i + 1]) <= half: best = (pr, kind); break
            cells[(x, y)] = best[1]
    rnd = random.Random(name)
    for (x, y), k in cells.items():
        if k == 'forest': k = '#' if rnd.random() < 0.42 else '.'
        elif k == 'plaza': k = '_'
        elif k == '.' and rnd.random() < 0.035: k = '#'
        m[y][x] = k
    # beach: grass next to water becomes sand (wider at Kalmarsand)
    sand = 3 if name == 'kalmarsand' else 1
    for y in range(H):
        for x in range(W):
            if m[y][x] in '.#f' and any(0 <= x + dx < W and 0 <= y + dy < H and m[y + dy][x + dx] == 'W'
                                         for dx in range(-sand, sand + 1) for dy in range(-sand, sand + 1)):
                m[y][x] = 'S'
    # a roof's southern edge gets a front wall below it (3/4 view)
    # trees never block roads/paths
    return [''.join(r) for r in m], f, vec

def place(f, lat, lon):
    x, y = f(lat, lon); return [round(x, 2), round(y, 2)]

if __name__ == '__main__':
    out = sys.argv[1] if len(sys.argv) > 1 else '.'
    only = sys.argv[2].split(',') if len(sys.argv) > 2 else list(AREAS)   # e.g. "gronadalen,gamla,draget"
    os.makedirs(out, exist_ok=True)
    for name, a in AREAS.items():
        if name not in only: continue
        rows, f, vec = build(name, a)
        places = {}   # interesting real spots, in tile coordinates of this area
        P = lambda k, lat, lon: places.__setitem__(k, place(f, lat, lon))
        if name == 'home': P('home', 59.56844, 17.51144); P('street_n', 59.56922, 17.5097)   # Cozmo's house (made up)
        if name == 'woods': P('street', 59.56860, 17.51060)
        if name == 'station': P('busstop', 59.56899, 17.53075); P('platform', 59.56990, 17.52990)
        if name == 'centrum': P('roundabout', 59.56710, 17.53275); P('terrace', 59.56736, 17.53061)
        if name == 'kalmarsand': P('cafe', 59.55168, 17.55683)
        if name == 'gronadalen': P('rink', 59.56582, 17.52623); P('pitch', 59.56543, 17.52345); P('pool', 59.56637, 17.52556); P('school', 59.56313, 17.52728)
        if name == 'gamla': P('cinema', 59.57617, 17.51212); P('konditori', 59.57504, 17.51624); P('shop', 59.57696, 17.51205)
        if name == 'draget': P('maxi', 59.55896, 17.54986); P('burger', 59.56048, 17.54884); P('fuel', 59.56038, 17.54001)
        json.dump(dict(name=name, w=a['w'], h=a['h'], mpt=a['mpt'], lat=a['lat'], lon=a['lon'], tiles=rows, places=places, vec=vec),
                  open(os.path.join(out, name + '.json'), 'w'), ensure_ascii=False, separators=(',', ':'))
        print(name); print('\n'.join(rows)); print()
