extends Node2D
## Bålstarune+ main loop: overworld (real Bålsta maps), dialogue, title/end screens. Battles live in battle.gd.

const TS := 16.0
const SOLID := "HW#=XCITKVBQFwmk"
const SAVE_PATH := "user://balstarune_plus_save.json"
const FOLLOW := 13

var state = "title"
var t = 0.0
var fade = null            # {a, dir, cb, speed}
var shake = 0.0
var banner = null
var G = {}
var P = {}
var A = {}                # current area (data + map + derived stuff)
var D = null               # dialogue
var B: Battle = null
var map_enemies = []
var title_sel = 0
var held = {}
var pressed = {}
var areas: Array
var cam = Vector2.ZERO
var dialog_music = null
var chase_t = 0.0
var CS = null              # the running cutscene: {steps, i, t, busy}
var actors = {}            # cutscene actors: id -> {k, pos, face, walk, alpha, oy}
var emotes = {}            # little "!" bubbles: id -> {text, t, dur}
var cine = false           # inside the cinema, watching the film
var hide_cozmo = false     # Cozmo has been pulled into the ground
var klipp_walk = 0.0       # seconds walked in this area (Inspector Klipp turns up after a while)
var klipp_need = 40.0

var vp: SubViewport
var terrain: Node2D
var lights_node: Node2D
var overlay_node: Node2D
var ui_node: Node2D
var light_tex: Texture2D
var vignette_tex: Texture2D

# ================================================================ setup
func _ready() -> void:
	areas = Data.areas()
	vp = SubViewport.new(); vp.disable_3d = true; vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	terrain = Node2D.new(); terrain.set_script(load("res://scripts/terrain.gd")); terrain.scale = Vector2(4, 4)
	vp.add_child(terrain)
	lights_node = Node2D.new(); var m = CanvasItemMaterial.new(); m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD; lights_node.material = m
	add_child(lights_node); lights_node.draw.connect(_draw_lights)
	overlay_node = Node2D.new(); add_child(overlay_node); overlay_node.draw.connect(_draw_overlay)
	ui_node = Node2D.new(); add_child(ui_node); ui_node.draw.connect(_draw_ui)
	var g = Gradient.new(); g.set_color(0, Color(1, 1, 1, 1)); g.set_color(1, Color(1, 1, 1, 0))
	var gt = GradientTexture2D.new(); gt.gradient = g; gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(1.0, 0.5); gt.width = 128; gt.height = 128
	light_tex = gt
	var g2 = Gradient.new(); g2.set_color(0, Color(0.03, 0.015, 0.08, 0.0)); g2.set_color(1, Color(0.03, 0.015, 0.08, 0.55)); g2.add_point(0.45, Color(0.03, 0.015, 0.08, 0.0))
	var vt = GradientTexture2D.new(); vt.gradient = g2; vt.fill = GradientTexture2D.FILL_RADIAL
	vt.fill_from = Vector2(0.5, 0.5); vt.fill_to = Vector2(1.1, 0.5); vt.width = 160; vt.height = 120
	vignette_tex = vt
	if OS.get_cmdline_user_args().size() > 0: _debug_args(OS.get_cmdline_user_args())

# ================================================================ helpers
func R(col, x: float, y: float, w: float, h: float, ci: CanvasItem = null) -> void:
	(ci if ci else self).draw_rect(Rect2(x, y, w, h), U.c(col))

func txt(s: String, x: float, y: float, col = "#ffffff", size: int = 8, align: String = "left", ci: CanvasItem = null) -> void:
	var c: CanvasItem = ci if ci else self
	var w = U.text_width(s, size)
	if align == "center": x -= w / 2.0
	elif align == "right": x -= w
	c.draw_string(U.font, Vector2(roundf(x), roundf(y) + size), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, U.c(col))

func blit(s: Dictionary, x: float, y: float, sc: float = 1.0, a: float = 1.0, ci: CanvasItem = null) -> void:
	if a <= 0.0: return
	(ci if ci else self).draw_texture_rect(s.tex, Rect2(x, y, s.w * sc, s.h * sc), false, Color(1, 1, 1, a))

var no_shadow = false   # set while Cozmo is lifted, so her own shadow stays on the ground
func shadow_at(x: float, y: float, w: float) -> void:
	if no_shadow: return
	draw_texture_rect(light_tex, Rect2(x - w * 0.62, y - w * 0.24, w * 1.24, w * 0.48), false, Color(0, 0, 0, 0.42))

func fade_to(cb: Callable, speed: float = 3.0) -> void:
	fade = {"a": 0.0, "dir": 1, "cb": cb, "speed": speed}

func tile_at(tx: int, ty: int) -> String:
	if A.is_empty() or ty < 0 or ty >= A.h or tx < 0 or tx >= A.w: return "#"
	return A.tiles[ty][tx]

func solid_at(px: float, py: float) -> bool:
	var tx = int(floor(px / TS)); var ty = int(floor(py / TS))
	if A.blocks.has(Vector2i(tx, ty)): return true
	return SOLID.contains(tile_at(tx, ty))

# ================================================================ game state
func new_game() -> void:
	G = {"area": 0, "cleared": [], "flags": {}, "items": ["Cinnamon Bun", "Train Coffee", "Princess Cake"], "money": 20, "spared": 0, "killed": 0,
		"hp": Data.HERO.max, "check": null}

func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)

func save_game() -> void:
	var f = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify({"area": G.area, "x": P.pos.x, "y": P.pos.y, "items": G.items, "money": G.money, "cleared": G.cleared,
		"flags": G.flags, "spared": G.spared, "killed": G.killed, "hp": G.hp}))

func load_game() -> void:
	new_game()
	var f = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f:
		var s = JSON.parse_string(f.get_as_text())
		if s is Dictionary:
			for k in ["items", "money", "cleared", "flags", "spared", "killed"]: if s.has(k): G[k] = s[k]
			G.hp = max(1, int(s.get("hp", Data.HERO.max)))
			go_area(int(s.get("area", 0)), Vector2(s.get("x", -1), s.get("y", -1)))
			state = "map"; return
	go_area(0); state = "map"

# ================================================================ areas
func _load_map(a: Dictionary) -> Dictionary:
	if a.get("tower", false):
		return {"w": 20, "h": 15, "tiles": Data.TOWER, "vec": {}, "places": {}}
	if a.get("interior", "") == "restaurant":
		return {"w": 20, "h": 15, "tiles": Data.RESTAURANT, "vec": {}, "places": {}}
	if a.get("interior", "") == "void":
		return {"w": Data.VOID[0].length(), "h": Data.VOID.size(), "tiles": Data.VOID, "vec": {}, "places": {}}
	if a.get("interior", "") == "city":
		return {"w": Data.CITY[0].length(), "h": Data.CITY.size(), "tiles": Data.CITY, "vec": {}, "places": {}}
	if a.get("interior", "") == "spire":
		return {"w": a.spire[0].length(), "h": a.spire.size(), "tiles": a.spire, "vec": {}, "places": {}}
	var f = FileAccess.open("res://maps/%s.json" % a.map, FileAccess.READ)
	return JSON.parse_string(f.get_as_text())

func walkable(tx: int, ty: int) -> bool:
	return not SOLID.contains(tile_at(tx, ty)) and not A.blocks.has(Vector2i(tx, ty))

## "home+0,2" | "c-4,-2" | "edge_e" | "9.5,12" -> a free tile position (feet point) in pixels
func resolve(spec: String) -> Vector2:
	var base = Vector2(A.w / 2.0, A.h / 2.0)
	var off = Vector2.ZERO
	var name = spec
	var m = RegEx.create_from_string("^([a-z_]+)?([+-]?[\\d.]+),([+-]?[\\d.]+)$").search(spec)
	if m:
		name = m.get_string(1)
		off = Vector2(float(m.get_string(2)), float(m.get_string(3)))
		if name == "": return Vector2(off.x * TS, off.y * TS + 4)
	if name.begins_with("edge_"):
		var best = Vector2i(-1, -1); var bd = 1e9
		for ty in A.h:
			for tx in A.w:
				var onedge: bool = (name == "edge_e" and tx == A.w - 1) or (name == "edge_w" and tx == 0) or (name == "edge_n" and ty == 0) or (name == "edge_s" and ty == A.h - 1)
				if not onedge or not walkable(tx, ty): continue
				var pref = 0.0 if "AP_".contains(tile_at(tx, ty)) else 6.0   # prefer roads and paths
				var d = Vector2(tx, ty).distance_to(Vector2(A.w / 2.0, A.h / 2.0)) + pref
				if d < bd: bd = d; best = Vector2i(tx, ty)
		return Vector2(best.x * TS + 8, best.y * TS + 12)
	if name != "c" and A.places.has(name):
		base = Vector2(A.places[name][0], A.places[name][1])
	var target = base + off
	return _nearest_free(Vector2i(int(target.x), int(target.y)))

func _nearest_free(c: Vector2i) -> Vector2:
	for r in 30:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r: continue
				var p = c + Vector2i(dx, dy)
				if p.x < 1 or p.y < 1 or p.x >= A.w - 1 or p.y >= A.h - 1: continue
				if walkable(p.x, p.y) and not A.taken.has(p):
					A.taken[p] = true
					return Vector2(p.x * TS + 8, p.y * TS + 12)
	return Vector2(c.x * TS + 8, c.y * TS + 12)

func go_area(i: int, pos: Vector2 = Vector2(-1, -1), arrive: String = "") -> void:
	G.area = i
	var a: Dictionary = areas[i].duplicate(true)
	var m = _load_map(a)
	A = a
	A.idx = i; A.w = int(m.w); A.h = int(m.h); A.tiles = _thin_trees(m.tiles, a.get("trees", 38)); A.vec = m.get("vec", {}); A.places = m.get("places", {})
	A.blocks = {}; A.taken = {}
	A.pal = a.get("pal", Data.PAL_GLITCH)
	A.px = Vector2(A.w * TS, A.h * TS)
	# objects that sit on tiles
	A.objs = []
	for s in A.signs:
		var p = resolve(s.at); A.objs.append({"k": "sign", "pos": p, "lines": s.lines}); A.blocks[_tile_of(p)] = true
	if A.has("bench"):
		var p = resolve(A.bench); A.objs.append({"k": "bench", "pos": p}); A.blocks[_tile_of(p)] = true
	for l in A.get("lamps", []):
		var p = resolve(l); A.objs.append({"k": "lamp", "pos": p}); A.blocks[_tile_of(p)] = true
	if A.has("exit"):
		A.exit.pos = resolve(A.exit.at)
	for n in A.npcs:
		n.pos = resolve(n.at); A.blocks[_tile_of(n.pos)] = true
	if A.get("interior", "") == "restaurant" and G.flags.get("klipp_n", 0) >= 1 and not G.flags.has("gone_klipp"):
		A.npcs.append({"k": "klipp", "at": "", "pos": Vector2(232, 169)})   # on his lunch break, in disguise
	if A.has("boss"): A.boss.pos = resolve(A.boss.at)
	if A.has("cutscene"): A.cutscene.pos = resolve(A.cutscene.at)
	CS = null; actors = {}; emotes = {}; cine = false; hide_cozmo = false
	klipp_walk = 0.0; klipp_need = randf_range(25.0, 55.0)
	_build_props(); _build_buildings(); A.lights = _find_lights()
	terrain.setup(A, {"w": A.w, "h": A.h, "tiles": A.tiles, "vec": A.vec})
	vp.size = Vector2i(int(A.px.x * 4), int(A.px.y * 4))
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var start = pos if pos.x >= 0 else resolve(arrive if arrive != "" else A.start)
	P = {"pos": start, "face": Vector2(1, 0), "anim": 0.0, "moving": false, "hist": [], "dance": 0.0, "notes": [], "idle": 0.0, "hum": 0.0, "dir": "down"}
	for k in 64: P.hist.append(start)
	map_enemies = []
	var j = 0
	for e in A.enemies:
		var id = "%d-%d" % [i, j]; j += 1
		if G.cleared.has(id): continue
		var ep = resolve(e.at)
		map_enemies.append({"id": id, "g": e.g, "pos": ep, "home": ep, "target": ep, "timer": randf() * 2.0})
	G.check = {"area": i, "x": start.x, "y": start.y}
	banner = {"text": A.name, "t": 2.6}
	Snd.play(A.music); chase_t = 0.0
	_update_cam(true)
	if not G.flags.has("enter%d" % i):
		G.flags["enter%d" % i] = 1; start_dialog(A.enter)
	if A.get("interior", "") == "restaurant" and not G.flags.has("gone_dinner"): _restaurant_scene()
	if A.get("interior", "") == "void" and G.flags.has("alone") and not G.flags.has("void_intro"): _void_intro()
	if i == 7 and G.flags.has("gone_umbra") and not G.flags.has("back_home"):
		G.flags.back_home = 1
		start_dialog([[null, "Cozmo climbs out of the ground behind the ice rink. Gröna Dalen. Still 4:47. Still Bålsta."],
			["Cozmo", "I never thought I'd be this happy to see a car park.", "happy"], ["Shade", "Welcome back."],
			["Murk", "Next stop: north. And never, ever into the ground again."]])

## Keeps only some of the trees (keep = percent) and none right next to roads and paths, so forests are walkable.
func _thin_trees(rows: Array, keep: int) -> Array:
	var out = []
	var h = rows.size()
	for y in h:
		var row: String = rows[y]
		var chars = row.split("")
		for x in row.length():
			if chars[x] != "#": continue
			var near_path = false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var yy = y + dy; var xx = x + dx
					if yy >= 0 and yy < h and xx >= 0 and xx < row.length() and "AP_".contains(rows[yy][xx]): near_path = true
			if near_path or U.hash2(x * 3 + 7, y * 5 + 11) % 100 >= keep: chars[x] = "."
		out.append("".join(chars))
	return out

func _tile_of(p: Vector2) -> Vector2i:
	return Vector2i(int(floor(p.x / TS)), int(floor((p.y - 4) / TS)))

func _build_props() -> void:
	A.props = []
	if A.get("tower", false):
		for ty in A.h:
			for tx in A.w:
				if tile_at(tx, ty) == "I":
					var s = Art.pillar()
					A.props.append({"s": s, "x": tx * TS + 8 - s.w / 2, "y": ty * TS + 16 - s.h, "base": ty * TS + 15.0, "tree": false})
		return
	if ["spire", "void"].has(A.get("interior", "")): return
	if A.get("interior", "") == "city":
		var x0 = 999; var x1 = -1; var y1 = -1
		for ty in A.h:
			for tx in A.w:
				if tile_at(tx, ty) == "Q": x0 = mini(x0, tx); x1 = maxi(x1, tx); y1 = maxi(y1, ty)
		if x1 >= 0:
			var s = Art.spire()
			var base = (y1 + 1) * TS + 15.0
			A.props.append({"s": s, "x": (x0 + x1 + 1) * TS / 2.0 - s.w / 2, "y": base - s.h + 1, "base": base, "tree": false})
		return
	if A.get("interior", "") == "restaurant":
		for ty in A.h:
			for tx in A.w:
				var ch = tile_at(tx, ty)
				if ch == "T" or ch == "K":
					var s = Art.table() if ch == "T" else Art.counter()
					A.props.append({"s": s, "x": tx * TS + 8 - s.w / 2, "y": ty * TS + 16 - s.h, "base": ty * TS + 15.0, "tree": false})
		return
	var pal: Dictionary = A.pal
	for ty in A.h:
		for tx in A.w:
			if tile_at(tx, ty) != "#": continue
			var hv = U.hash2(tx + 31, ty + 17)
			var s: Dictionary
			if A.get("pines", false) and hv % 100 < 45: s = Art.pine(pal.t1, pal.t2, (hv >> 7) % 4)
			else: s = Art.round_tree(pal.t1, pal.t2, A.get("fruit", false), (hv >> 7) % 4, false)
			var jx = ((hv >> 11) % 5) - 2
			A.props.append({"s": s, "x": tx * TS + 8 - s.w / 2 + jx, "y": ty * TS + 16 - s.h, "base": ty * TS + 15.0, "tree": true})
	for o in A.objs:
		if o.k == "lamp":
			var s = Art.lamp()
			A.props.append({"s": s, "x": o.pos.x - s.w / 2, "y": o.pos.y + 3 - s.h, "base": o.pos.y + 2, "tree": false})

## Buildings: real footprints from OpenStreetMap, raised into a 3/4 view with walls, windows, a door and a roof.
func _build_buildings() -> void:
	A.buildings = []
	if A.get("tower", false): return
	var pal: Dictionary = A.pal
	var bi = 0
	for b in A.vec.get("buildings", []):
		bi += 1
		var pts = PackedVector2Array()
		for p in b.pts: pts.append(Vector2(p[0], p[1]) * TS)
		if pts.size() < 3: continue
		if Geometry2D.triangulate_polygon(pts).is_empty(): pts = Geometry2D.convex_hull(pts); pts.remove_at(pts.size() - 1)
		var area2 = 0.0
		for i in pts.size():
			var a = pts[i]; var c = pts[(i + 1) % pts.size()]; area2 += a.x * c.y - c.x * a.y
		var cw = area2 > 0   # screen coords: positive = clockwise
		var lv: int = clampi(int(b.get("lv", 1)), 1, 6)
		var big = absf(area2) / 2.0 > 2200.0
		var hgt = clampf(22.0 + 8.0 * lv + (8.0 if big else 0.0), 26.0, 70.0)
		var hv = U.hash2(int(pts[0].x), int(pts[0].y))
		var wall = U.c(pal.walls[hv % pal.walls.size()])
		var roof = U.c(pal.roofs[(hv >> 5) % pal.roofs.size()])
		var maxy = -1e9; var miny = 1e9
		for p in pts: maxy = maxf(maxy, p.y); miny = minf(miny, p.y)
		# walls: edges whose outward normal faces the viewer (down the screen)
		var walls = []
		var longest = -1; var longest_len = 0.0
		for i in pts.size():
			var a = pts[i]; var c = pts[(i + 1) % pts.size()]
			var d = c - a
			var n = Vector2(d.y, -d.x) if cw else Vector2(-d.y, d.x)
			if n.y <= 0.05 * d.length(): continue
			var light = clampf(0.5 + n.normalized().x * -0.35, 0.0, 1.0)
			walls.append({"a": a, "b": c, "len": d.length(), "shade": light, "mid": maxf(a.y, c.y)})
			if d.length() > longest_len and absf(d.y) < d.length() * 0.6: longest_len = d.length(); longest = walls.size() - 1
		walls.sort_custom(func(p, q): return p.mid < q.mid)
		if longest >= 0:
			var lw = walls.filter(func(w): return w.len == longest_len)
			if lw.size() > 0: lw[0].door = true
		var up = Vector2(0, -hgt)
		var roof_pts = PackedVector2Array()
		for p in pts: roof_pts.append(p + up)
		var inner = Geometry2D.offset_polygon(roof_pts, -1.6)
		var stripes = []
		var y = miny + up.y + 1.5
		while y < maxy + up.y:
			for seg in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([Vector2(-9999, y), Vector2(9999, y)]), roof_pts):
				stripes.append(seg)
			y += 2.4
		A.buildings.append({"pts": pts, "roof": roof_pts, "inner": inner, "stripes": stripes, "walls": walls, "h": hgt, "wall": wall, "roofc": roof,
			"base": maxy, "top": miny + up.y, "x0": _minx(pts), "x1": _maxx(pts), "lv": lv})
		# collision: the footprint tiles
		for ty in range(int(floor(miny / TS)), int(ceil(maxy / TS))):
			for tx in range(int(floor(_minx(pts) / TS)), int(ceil(_maxx(pts) / TS))):
				if Geometry2D.is_point_in_polygon(Vector2(tx * TS + 8, ty * TS + 8), pts): A.blocks[Vector2i(tx, ty)] = true

func _minx(p: PackedVector2Array) -> float:
	var m = 1e9
	for q in p: m = minf(m, q.x)
	return m

func _maxx(p: PackedVector2Array) -> float:
	var m = -1e9
	for q in p: m = maxf(m, q.x)
	return m

func _find_lights() -> Array:
	var L = []
	for o in A.objs:
		if o.k == "lamp": L.append({"p": o.pos + Vector2(0, -42), "r": 52, "c": Color(1, 0.86, 0.55), "a": 0.34}); L.append({"p": o.pos, "r": 30, "c": Color(1, 0.82, 0.5), "a": 0.16})
	if A.has("exit") and A.exit.get("portal", false): L.append({"p": A.exit.pos + Vector2(0, -6), "r": 44, "c": Color(0.78, 0.47, 1), "a": 0.42, "pulse": true})
	if A.get("tower", false):
		for ty in A.h:
			for tx in A.w:
				if tile_at(tx, ty) == "X" and (tx == 1 or tx == 18) and ty >= 3 and ty <= 12 and ty % 3 == 1:
					L.append({"p": Vector2(tx * TS + 8, ty * TS + 6), "r": 42, "c": Color(1, 0.6, 0.27), "a": 0.34, "flicker": true})
		L.append({"p": Vector2(160, 32), "r": 56, "c": Color(1, 0.82, 0.35), "a": 0.22})
	if ["void", "city", "spire"].has(A.get("interior", "")):
		for ty in A.h:
			for tx in A.w:
				if tile_at(tx, ty) == "o": L.append({"p": Vector2(tx * TS + 8, ty * TS + 8), "r": 40, "c": Color(0.43, 0.89, 1.0), "a": 0.3, "pulse": true})
	if A.get("interior", "") == "restaurant":
		for ty in A.h:
			for tx in A.w:
				if tile_at(tx, ty) == "T": L.append({"p": Vector2(tx * TS + 8, ty * TS + 2), "r": 36, "c": Color(1, 0.8, 0.5), "a": 0.28, "flicker": true})
	for b in A.get("buildings", []):
		for w in b.walls:
			if w.get("door", false):
				var mid: Vector2 = (w.a + w.b) / 2.0
				L.append({"p": mid + Vector2(0, -6), "r": 22, "c": U.c(A.pal.win), "a": 0.22})
	return L

# ================================================================ dialogue
func start_dialog(lines: Array, then = null, choices = null) -> void:
	if lines.is_empty():
		if then: then.call()
		return
	D = {"lines": lines, "i": 0, "then": then, "choices": choices, "sel": 0, "choosing": false}
	for l in lines: Vox.prefetch(l[0], l[1])   # generate the spoken lines in the background
	_set_line()

func _portrait(who, expr):
	if who == null: return null
	if who == "Shade": return {"spr": Art.shade.face, "col": "#a88aff"}   # Shade always has the same face
	if who == "Murk": return {"spr": Art.murk.face, "col": "#ff8a3a"}
	if who == "Cozmo" and G.get("loaf", false):
		return {"spr": Art.loaf.face_happy if expr == "happy" else Art.loaf.face, "col": "#c8955a"}
	if who == "Cozmo":
		var f: Dictionary = Art.cozmo.faces.get(expr if expr else "neutral", Art.cozmo.face)
		return {"spr": f, "col": Data.HERO.col}
	if who == "King Pendel": return {"spr": Art.bosses.pendel_head, "s": 2, "col": "#ffd23f"}
	if who == "Roundabout No. 48": return {"spr": Art.bosses.r48, "col": "#8affc1"}
	if who == "The Great Gull": return {"spr": Art.bosses.stormas, "s": 2, "col": "#6fe3ff"}
	if who == "The Ice Machine": return {"spr": Art.bosses.ismaskin, "s": 1, "col": "#bfefff"}
	if who == "Umbra": return {"spr": Art.enemies.echo, "s": 2, "col": "#6fe3ff"}
	for k in Art.npcs:
		if Art.npcs[k].name == who: return {"spr": Art.npcs[k].face, "s": 2 if (k == "hare" or Art.npcs[k].get("animal", false)) else 1, "col": "#9fe0ff"}
	return {"spr": null, "col": "#9fe0ff"}

func _set_line() -> void:
	var line: Array = D.lines[D.i]
	D.port = _portrait(line[0], line[2] if line.size() > 2 else null)
	D.typer = make_typer(line[1], 31 if (D.port and D.port.spr) else 36)
	D.typer.voice = "" if Vox.has_voice(line[0]) else voice_of(line[0])   # a real voice replaces the blips
	Vox.speak(line[0], line[1])

func make_typer(text: String, cols: int) -> Dictionary:
	var lines = U.wrap(text, cols); var total = 0
	for l in lines: total += l.length()
	return {"lines": lines, "n": 0.0, "total": total}

func tick_typer(ty: Dictionary, dt: float) -> void:
	var b = int(ty.n); ty.n = minf(ty.total, ty.n + dt * 60.0); var a = int(ty.n)
	var v = ty.get("voice", "")
	var every = 4 if v == "shade" else (2 if v == "murk" else 3)
	if a != b and a % every == 0 and (v != "" or not ty.has("voice")): Snd.voice(v)

## Which "voice" a speaker has while their text types out.
func voice_of(who) -> String:
	if who == null: return ""
	match String(who):
		"Shade": return "shade"
		"Murk", "???": return "murk"
		"Cozmo": return "cozmo"
		"King Pendel", "Conductor", "Council Hans", "Riddle Rut", "Roundabout No. 48", "Professor Crow", "Inspector Klipp", "Coach Göran", "Old Olle", "The Ice Machine", "Umbra": return "low"
	for k in Art.npcs:
		if Art.npcs[k].name == who and Art.npcs[k].get("animal", false): return "animal"
	if String(who) == "Harold Hare" or String(who) == "The Great Gull": return "animal"
	if String(who).contains("Shadow") or String(who) == "The Spire Guard" or String(who) == "The Receptionist": return "shade"
	return ""

func typer_done(ty: Dictionary) -> bool: return ty.n >= ty.total

func draw_typer(ty: Dictionary, x: float, y: float, col = "#ffffff", lh: float = 12, ci: CanvasItem = null) -> void:
	var rem = int(ty.n)
	for i in ty.lines.size():
		if rem <= 0: return
		var l: String = ty.lines[i]
		txt(l.substr(0, rem), x, y + i * lh, col, 8, "left", ci); rem -= l.length()

func _update_dialog(dt: float) -> void:
	if D.choosing:
		var n: int = D.choices.size()
		if pressed.left: D.sel = (D.sel + n - 1) % n; Snd.sfx("move")
		if pressed.right: D.sel = (D.sel + 1) % n; Snd.sfx("move")
		if pressed.up: D.sel = (D.sel + n - 2) % n; Snd.sfx("move")
		if pressed.down: D.sel = (D.sel + 2) % n; Snd.sfx("move")
		if pressed.a:
			Snd.sfx("ok"); var d = D; D = null; if d.then: d.then.call(d.sel)
		elif pressed.b:
			var d = D; D = null; if d.then: d.then.call(n - 1)
		return
	tick_typer(D.typer, dt)
	if pressed.a or pressed.b:
		if not typer_done(D.typer): D.typer.n = D.typer.total; return
		if D.i < D.lines.size() - 1: D.i += 1; _set_line(); return
		if D.choices: D.choosing = true; D.sel = 0; return
		var d = D; D = null
		if d.then: d.then.call()

func _draw_dialog(ci: CanvasItem) -> void:
	var bx = 4.0; var by = 164.0; var bw = 312.0; var bh = 72.0
	R("#000000", bx, by, bw, bh, ci); R("#ffffff", bx, by, bw, 2, ci); R("#ffffff", bx, by + bh - 2, bw, 2, ci); R("#ffffff", bx, by, 2, bh, ci); R("#ffffff", bx + bw - 2, by, 2, bh, ci)
	var who = D.lines[D.i][0]; var tx = 14.0
	if D.port and D.port.spr:
		R("#1f1640", bx + 6, by + 6, 40, bh - 12, ci)
		var s: float = D.port.get("s", 1); var sp: Dictionary = D.port.spr
		blit(sp, bx + 8 + (36 - sp.w * s) / 2, by + 12 + (44 - sp.h * s) / 2, s, 1.0, ci); tx = bx + 50
	if who != null:
		var w = String(who).length() * 8 + 12; var c = D.port.col if D.port else "#ffffff"
		R("#000000", bx + 6, by - 14, w, 16, ci); R(c, bx + 6, by - 14, w, 2, ci); R(c, bx + 6, by - 14, 2, 14, ci); R(c, bx + 4 + w, by - 14, 2, 14, ci)
		txt(who, bx + 12, by - 10, c, 8, "left", ci)
	draw_typer(D.typer, tx, by + 10, "#ffffff" if who != null else "#d8ccff", 12, ci)
	if D.choosing:
		for i in D.choices.size():
			var x: float = tx + (i % 2) * 120; var y: float = by + bh - 28 + floor(i / 2.0) * 12
			txt(("> " if D.sel == i else "  ") + D.choices[i], x, y, "#ffd23f" if D.sel == i else "#a596cc", 8, "left", ci)
	elif typer_done(D.typer) and int(t * 3) % 2:
		R("#ffffff", bx + bw - 14, by + bh - 12, 6, 3, ci); R("#ffffff", bx + bw - 13, by + bh - 9, 4, 2, ci)

# ================================================================ the main loop
func _process(dt: float) -> void:
	dt = minf(dt, 0.05); t += dt
	for k in ["up", "down", "left", "right", "a", "b", "dance"]:
		held[k] = Input.is_action_pressed(k); pressed[k] = Input.is_action_just_pressed(k)
	if Input.is_action_just_pressed("mute"):
		Snd.toggle_mute(); banner = {"text": "SOUND: OFF" if Snd.muted else "SOUND: ON", "t": 1.2}
	if state == "map" and D == null and fade == null and CS == null and not P.is_empty() and G.flags.has("alone"):
		for k in ["shade", "murk", "lift", "sword", "knife", "stab", "mlift"]:
			if Input.is_action_just_pressed(k): _alone_line(k); break
	if Input.is_action_just_pressed("sing") and state == "map" and D == null and fade == null and CS == null and not P.is_empty(): _sing()
	if Input.is_action_just_pressed("mlift") and state == "map" and D == null and fade == null and CS == null and not P.is_empty() and G.flags.has("murk"): _toggle_murk_lift()
	if Input.is_action_just_pressed("stab") and state == "map" and D == null and fade == null and CS == null and not P.is_empty(): _start_knife()
	if Input.is_action_just_pressed("knife") and state == "map" and D == null and fade == null and CS == null and not P.is_empty() and G.flags.has("murk"): _talk_knife()
	if Input.is_action_just_pressed("murk") and state == "map" and D == null and fade == null and CS == null and not P.is_empty() and G.flags.has("murk"): _talk_murk()
	if Input.is_action_just_pressed("sword") and state == "map" and D == null and fade == null and CS == null and not P.is_empty(): _start_swing()
	if Input.is_action_just_pressed("lift") and state == "map" and D == null and fade == null and CS == null and not P.is_empty(): _start_lift()
	if Input.is_action_just_pressed("dance2") and state == "map" and D == null and fade == null and CS == null and not P.is_empty():
		P.dance2 = 3.6; P.d2t = 0.0; P.d2beat = -1; P.dance = 0.0; Snd.sfx("dance")
	if Input.is_action_just_pressed("shade") and state == "map" and D == null and fade == null and CS == null and not P.is_empty(): _talk_shade()
	if Input.is_action_just_pressed("loaf") and state == "map" and D == null and fade == null and CS == null and not P.is_empty(): _toggle_loaf()
	if fade:
		fade.a += fade.dir * dt * fade.speed
		if fade.dir > 0 and fade.a >= 1.0:
			fade.a = 1.0; var cb: Callable = fade.cb; fade.dir = -1
			if cb: cb.call()
		elif fade.dir < 0 and fade.a <= 0.0: fade = null
	if pressed.dance and not (state == "map" and D == null): pressed.a = true
	if _dbg.has("auto"):   # debug: press Z by itself, and win battles straight away
		_dbg_n += 1
		if _dbg_n % 6 == 0 and (D != null or state == "title"): pressed.a = true
		if state == "battle" and B.phase == "menu" and fade == null and _dbg.has("autowin"):
			B.phase = "done"; var cb: Callable = B.on_end; fade_to(func(): cb.call(_dbg.autowin), 4.0)
	if fade == null or fade.dir < 0:
		match state:
			"title": _update_title()
			"map": _update_map(dt)
			"battle": B.update(dt)
			"gameover": _update_gameover()
			"end": _update_end()
	shake = maxf(0.0, shake - dt)
	queue_redraw(); lights_node.queue_redraw(); overlay_node.queue_redraw(); ui_node.queue_redraw()

func _draw() -> void:
	var sh = Vector2(randf_range(-2, 2), randf_range(-2, 2)) if shake > 0 else Vector2.ZERO
	draw_set_transform(sh.round())
	match state:
		"title": _draw_title()
		"map": _draw_map()
		"battle": B.draw(self)
		"gameover": _draw_gameover()
		"end": _draw_end()

# ================================================================ overworld update
func _try_move(d: Vector2) -> bool:
	var hw = 5.0
	var hit = func(p: Vector2) -> bool:
		return solid_at(p.x - hw, p.y - 6) or solid_at(p.x + hw, p.y - 6) or solid_at(p.x - hw, p.y) or solid_at(p.x + hw, p.y) or _npc_block(p)
	var moved = false
	if d.x != 0 and not hit.call(P.pos + Vector2(d.x, 0)): P.pos.x += d.x; moved = true
	if d.y != 0 and not hit.call(P.pos + Vector2(0, d.y)): P.pos.y += d.y; moved = true
	P.pos = P.pos.clamp(Vector2(6, 8), A.px - Vector2(6, 2))
	return moved

func _npc_block(p: Vector2) -> bool:
	for n in A.npcs:
		if n.get("hide", false): continue
		if absf(n.pos.x - p.x) < 10 and absf(n.pos.y - p.y) < 8: return true
	var b = _boss_here()
	if b and b.pos.distance_to(p) < 14: return true
	return false

func _boss_here():
	if A.has("boss") and not G.flags.has("gone_" + A.boss.k): return A.boss
	return null

func _exit_open() -> bool:
	if not A.has("exit"): return false
	var after = A.exit.get("after", null)
	return after == null or G.flags.has("gone_" + after)

func _update_cam(snap: bool = false) -> void:
	var target: Vector2 = P.pos - Vector2(160, 128)
	target = target.clamp(Vector2.ZERO, (A.px - Vector2(320, 240)).max(Vector2.ZERO))
	cam = target if snap else cam.lerp(target, 0.18)

func _update_map(dt: float) -> void:
	if D == null and CS == null: dialog_music = null
	for p in poof: p.t += dt
	poof = poof.filter(func(p): return p.t < 0.5)
	var near = false
	for e in map_enemies:
		if P.pos.distance_to(e.pos) < 70: near = true
	chase_t = 1.5 if near else maxf(0.0, chase_t - dt)
	Snd.play(dialog_music if dialog_music else ("chase" if chase_t > 0 else A.music))
	if banner:
		banner.t -= dt
		if banner.t <= 0: banner = null
	_update_cam()
	if D: P.idle = 0.0; _update_dialog(dt); return
	for k in emotes.keys():
		emotes[k].t += dt
		if emotes[k].t > emotes[k].get("dur", 0.9): emotes.erase(k)
	for ac in actors.values(): ac.age = ac.get("age", 0.0) + dt
	if CS: P.idle = 0.0; _cs_update(dt); return
	if fade: return
	if P.dance > 0: P.dance -= dt
	if pressed.dance:
		P.dance = 2.4; Snd.sfx("dance")
		P.notes.append({"x": P.pos.x + randf_range(-4, 4), "y": P.pos.y - 18, "t": randf_range(-0.6, 0), "c": Data.HERO.col})
	for n in P.notes: n.t += dt; n.y -= dt * 14
	P.notes = P.notes.filter(func(n): return n.t < 1.4)
	var dx = (1 if held.right else 0) - (1 if held.left else 0)
	var dy = (1 if held.down else 0) - (1 if held.up else 0)
	if dx or dy: P.dance = 0.0; P.dance2 = 0.0
	_update_lift(dt)
	if P.get("sing", 0.0) > 0:
		if dx or dy: P.sing = 0.0
		else:
			P.sing -= dt; P.sing_t += dt; P.idle = 0.0
			while not P.sing_q.is_empty() and P.sing_q[0][0] <= P.sing_t:   # a note starts: float a music note + a syllable
				var nq = P.sing_q.pop_front()
				P.notes.append({"x": P.pos.x + randf_range(-3, 6), "y": P.pos.y - 30, "t": 0.0, "c": nq[1]})
				P.sing_syl = {"text": nq[2], "t": 0.0}
			if P.get("sing_syl", null): P.sing_syl.t += dt
			if P.sing <= 0 and randf() < 0.35: _sing_reaction()
	if P.get("mlift", 0.0) > 0:
		if dx or dy: _drop_murk_lift()
		else: P.mlift += dt; P.idle = minf(P.idle, 6.0)   # Shade stands up and watches, grumpily
	if P.get("dance2", 0.0) > 0:
		P.dance2 -= dt; P.d2t += dt; P.idle = 0.0
		if P.dance2 <= 0 and randf() < 0.5 and not G.flags.has("alone"):
			if G.get("loaf", false):
				start_dialog([["Shade", U.pick(["I don't think shadows are meant to headspin.", "Can we agree that never happened?", "My head is the ground. I spun the ground. That counts."])]])
			else:
				start_dialog([["Shade", U.pick(["Was I in time? I was a bit behind.", "I'm a shadow. I literally can't lead.", "Same time tomorrow? I've been practising. On the ceiling."])],
					["Cozmo", U.pick(["You were great.", "...Sort of.", "We'll get there."]), "happy"]])
		var beat = int(P.d2t / 0.2)
		if beat != P.d2beat:
			P.d2beat = beat; Snd.tone(150, Snd.now + 200, 0.14, "sine", 0.6, 40)
			if beat % 2 == 1: Snd.noise(Snd.now + 200, 0.05, 0.12)
	P.moving = false
	if dx or dy:
		P.face = Vector2(sign(dx), 0) if absi(dx) >= absi(dy) else Vector2(0, sign(dy))
		var v = Vector2(dx, dy).normalized() * (58.0 if G.get("loaf", false) else 78.0) * _lift_speed() * dt
		if _try_move(v):
			P.moving = true; P.anim += dt; P.hist.push_front(P.pos); if P.hist.size() > 64: P.hist.pop_back()
	# idle: after 10 s Cozmo looks around, stretches and hums a little tune (once)
	P.idle = 0.0 if (P.moving or P.dance > 0 or P.get("dance2", 0.0) > 0) else P.idle + dt
	_update_thought(dt)
	if P.moving and P.get("mous", false):   # she wakes up with Murk's moustache on her face
		P.mous = false
		start_dialog([["Cozmo", "...Why does my face feel itchy?", "surprised"], ["Shade", "No reason."], ["Murk", "Absolutely no reason."],
			["Shade", "(It washes off. Probably.)"], ["Murk", "(It's permanent marker.)"], ["Cozmo", "MURK!", "angry"]])
	if false:   # look-around + humming removed
		P.hum -= dt
		if P.idle - 10 > 4.2 and P.hum <= 0:
			P.hum = 0.55; P.notes.append({"x": P.pos.x + randf_range(2, 7), "y": P.pos.y - 30, "t": 0.0, "c": Data.HERO.col})
	# cutscene zones and Inspector Klipp's surprise visits
	if A.has("cutscene") and not G.flags.has("gone_" + A.cutscene.k) and P.pos.distance_to(A.cutscene.pos) < A.cutscene.r:
		match A.cutscene.k:
			"cinema": _cinema_scene(); return
			"klipp_final":
				if not G.flags.has("gone_klipp"): _klipp_encounter(true); return
			"reunion": _reunion_scene(); return
			"mirror": _mirror_scene(); return
			"whispers": _whispers_scene(); return
			"summit": _summit_scene(); return
	if P.moving and _klipp_may_visit():
		klipp_walk += dt
		if klipp_walk > klipp_need:
			A.klipp_done = true   # at most one visit per area
			if randf() < 0.8: _klipp_encounter(false); return
	# exits
	if _exit_open() and P.pos.distance_to(A.exit.pos) < 11:
		Snd.sfx("warp"); var to: int = A.exit.to; var arr: String = A.exit.get("arrive", "")
		fade_to(func(): go_area(to, Vector2(-1, -1), arr), 2.0); return
	# enemies roam and chase
	for e in map_enemies:
		var d: float = P.pos.distance_to(e.pos); var target: Vector2; var sp: float
		if d < 60: target = P.pos; sp = 34
		else:
			e.timer -= dt
			if e.timer <= 0: e.timer = randf_range(1.5, 3); e.target = e.home + Vector2(randf_range(-24, 24), randf_range(-16, 16))
			target = e.target; sp = 16
		var dir: Vector2 = target - e.pos
		if dir.length() > 1:
			var mv = dir.normalized() * sp * dt
			if not solid_at(e.pos.x + mv.x, e.pos.y): e.pos.x += mv.x
			if not solid_at(e.pos.x, e.pos.y + mv.y): e.pos.y += mv.y
		if d < 12:
			var enc = e; Snd.sfx("enc"); shake = 0.2
			var k0 = G.killed
			fade_to(func(): start_battle(enc.g, {"on_end": func(_res):
				G.cleared.append(enc.id); map_enemies.erase(enc); state = "map"; Snd.play(A.music)
				_shade_after_battle(G.killed > k0)}), 4.0)
			return
	var b = _boss_here()
	if b and not G.flags.has("b_" + b.k) and b.pos.distance_to(P.pos) < 26:
		G.flags["b_" + b.k] = 1; _start_boss_intro(b.k); return
	if pressed.a:
		var probe: Vector2 = P.pos + Vector2(0, -4) + P.face * 14
		for n in A.npcs:
			if n.get("hide", false): continue
			if n.pos.distance_to(probe + Vector2(0, 6)) < 16: _talk_to(n.k); _shade_chime(n.k); _murk_chime(n.k); return
		for o in A.objs:
			if o.pos.distance_to(probe + Vector2(0, 6)) < 14:
				if o.k == "sign": start_dialog(o.lines); return
				if o.k == "bench":
					G.hp = Data.HERO.max; Snd.sfx("heal"); G.check = {"area": G.area, "x": P.pos.x, "y": P.pos.y}; save_game()
					start_dialog([[null, U.pick(["You sit down on the bench and have a little fika.", "Fika on the bench. Cozmo eats two buns. Nobody's looking anyway.", "The bench is cold but the fika is warm."])],
						[null, "HP restored. Game saved."]]); return
		var tl = tile_at(int(floor(probe.x / TS)), int(floor(probe.y / TS)))
		if tl == "T": start_dialog([[null, U.pick(["A table with a checked tablecloth. Someone has carved \"4:47\" into it.", "A little candle flickers on the table. It never burns down."])]]); return
		if tl == "K": start_dialog([[null, U.pick(["The kitchen hatch. Something smells amazing.", "A cook waves a ladle at you from the kitchen. The soup has been simmering since 4:47."])]]); return
		if A.blocks.has(Vector2i(int(floor(probe.x / TS)), int(floor(probe.y / TS)))) and tl != "#" and not A.get("tower", false) and not A.has("interior"):
			start_dialog([[null, U.pick(["The door is locked. A note says \"Back at 4:48\".", "Someone has left the TV on inside. It is showing a clock. It says 4:47.",
				"It smells of cinnamon buns. The door is locked.", "A house. Very Bålsta."])]]); return
		if tl == "C": start_dialog([[null, "The clock says 4:47. It has said that for a very long time."]]); return

const LOAF_LINES := {
	"neighbour": [["Neighbour Lotta", "Cozmo? Is that... are you a loaf?"], ["Cozmo", "It's a phase.", "happy"], ["Neighbour Lotta", "Well. You've risen nicely."]],
	"jogger": [["Jogger Janne", "Hup! Hup! ...Is that bread jogging?"], ["Jogger Janne", "Carbs! The perfect pre-run snack! Don't worry, I won't eat you."]],
	"riddler": [["Riddle Rut", "A loaf! Then here's a riddle just for you:"], ["Riddle Rut", "What has a crust, a crumb, and no idea how it got here?"], ["Cozmo", "...Me?", "surprised"], ["Riddle Rut", "Correct! Splendid loaf."]],
	"mailman": [["Postman Per", "Parcel for... a loaf? It's not on my list. Are you being delivered?"]],
	"hedgehog": [["Hedgehog Henrik", "*snuffle* A bread roadworks. Finally, a colleague."]],
	"crow": [["Professor Crow", "Fascinating. A sentient loaf. I must write a paper about you."], ["Professor Crow", "...Then eat the paper. And possibly you. Caw. Joking."]],
	"cat": [["Rex (a cat)", "WOOF!"], [null, "Rex climbs on top of you and sits down. You are now a cat bed."], ["Rex (a cat)", "...this is a very good dog bed."]],
	"moose": [["Mini-Moose", "A loaf? In MY forest? I'll allow it. Hide with me. There's room behind the sign."]],
	"duck": [["The Duck", "..."], ["The Duck", "KVACK!!!"], [null, "The duck looks at you the way ducks look at bread. You waddle away quickly."]],
	"kond": [["Conductor", "Ticket, please. ...For a loaf. Hm. That's a parcel rate."]],
	"hare": [["Harold Hare", "Oh! A bun! No, a loaf! You look delicious. I mean lovely. I mean hello."]],
	"kjell": [["Kiosk Kjell", "We don't sell loaves here. Only buns. ...You're not going to tell anyone, right?"]],
	"hans": [["Council Hans", "A loaf in the town square. Is that a planning permission issue? I'll start a consultation."]],
	"ingvar": [["Ice-Swim Ingvar", "A loaf! Don't come in the water, you'll go soggy. Trust me. I've seen it happen."]],
	"bengt": [["Baker Bengt", "A LOAF! Who baked you? Not me. I'd remember a crust like that."], ["Baker Bengt", "...Professionally, I'm impressed."]],
	"wilma": [["Waiter Wilma", "Table for one... loaf? We do have a bread basket. You could sit in it."]],
	"klipp": [["Inspector Klipp", "Bread is not allowed on the train without a ticket! ...Oh wait. I'm on my break. Carry on, loaf."]],
	"goran": [["Coach Göran", "FWEEET! No bread on the ice! ...Actually, you'd make a great puck."]],
	"olle": [["Old Olle", "In my day, bread didn't walk. It sat in the bread bin like a proper loaf."]],
	"kim": [["Cashier Kim", "Beep. ...You don't have a barcode. Are you organic?"]],
}

func _talk_to(k: String) -> void:
	if G.get("loaf", false) and LOAF_LINES.has(k):
		start_dialog(LOAF_LINES[k]); return
	var f: Dictionary = G.flags
	match k:
		"neighbour":
			if not f.has("lotta"):
				f.lotta = 1
				start_dialog([["Neighbour Lotta", "Evening, Cozmo! Off to catch the 4:47?"], ["Cozmo", "Yep. If it ever comes.", "neutral"],
					["Neighbour Lotta", "I've been raking the same leaf for an hour. It keeps landing in the same spot."],
					["Neighbour Lotta", "Something odd is going on at the station. Take this, you might need a snack."],
					[null, "You got a Cinnamon Bun!"]]); G.items.append("Cinnamon Bun"); Snd.sfx("coin")
			else:
				start_dialog([["Neighbour Lotta", U.pick(["Say hi to the conductor from me.", "Same leaf. Again. I've named it Leif.",
					"The station is that way. East.", "Have you met Rut? She'll riddle you to death. Nicely."])]])
		"jogger":
			if not f.has("janne"):
				f.janne = 1
				start_dialog([["Jogger Janne", "Hup! Hup! Hup!"], ["Cozmo", "You're jogging on the spot.", "smug"],
					["Jogger Janne", "Time is frozen. So technically I've been on my evening run for zero minutes."],
					["Jogger Janne", "Best workout ever. No progress, no sweat. Literally no sweat. It's frozen too."]])
			else:
				start_dialog([["Jogger Janne", U.pick(["Hup! Personal best: still 4:47!", "Want to race? First one to 4:48 wins.", "I've done 12,000 steps. All in the same place."])]])
		"mailman":
			if not f.has("per"):
				f.per = 1; G.money += 10; Snd.sfx("coin")
				start_dialog([["Postman Per", "Letter for Cozmo! ...Again."], ["Postman Per", "I've delivered this same letter 300 times. It's a bill for one cinnamon bun."],
					["Cozmo", "Who sends a bill for one bun?", "surprised"], ["Postman Per", "The kiosk in Backwards Bålsta, apparently. Here, have the stamp money back."],
					[null, "You got 10 kr!"]])
			else:
				start_dialog([["Postman Per", U.pick(["The post never stops. Mostly because the clock doesn't either.", "Rain, snow, frozen time. Post goes through.", "The crow keeps trying to post itself to Stockholm."])]])
		"riddler": _riddle()
		"hedgehog":
			start_dialog([["Hedgehog Henrik", U.pick(["I'm not a hedgehog. I'm a roadworks.", "Mind the cone. It's a hat. It's also a cone.",
				"Snuffle snuffle. That's hedgehog for \"good evening\"."])]] if f.has("henrik") else
				[["Hedgehog Henrik", "*snuffle* Halt! Roadworks ahead!"], ["Cozmo", "You're a hedgehog wearing a traffic cone.", "smug"],
				["Hedgehog Henrik", "And YOU are a person wearing a hoodie. We all have our things."]]); f.henrik = 1
		"crow":
			start_dialog([["Professor Crow", U.pick(["If time stands still, are we early or late? Discuss.", "Caw. That's Latin. Probably.",
				"I once stole a shiny clock hand. I regret nothing."])]] if f.has("crow") else
				[["Professor Crow", "Ah. A student. Sit down."], ["Professor Crow", "Today's lecture: why is it always 4:47?"],
				["Professor Crow", "Theory one: someone pressed pause. Theory two: someone REALLY doesn't want people to leave."],
				["Cozmo", "Who would do that?", "neutral"], ["Professor Crow", "Someone lonely. Someone with a train set. Caw. Class dismissed."]]); f.crow = 1
		"cat":
			start_dialog([["Rex (a cat)", U.pick(["WOOF. ...meow. WOOF.", "*fetches a stick, then knocks it off a table*", "Good boy? I am the goodest boy."])]] if f.has("rex") else
				[["Rex (a cat)", "WOOF!"], ["Cozmo", "...You're a cat.", "surprised"], ["Rex (a cat)", "Woof woof. I am a dog. Look at my collar. It says REX."],
				["Rex (a cat)", "Dogs are allowed on the sofa. So I am a dog."], ["Cozmo", "Fair enough.", "happy"]]); f.rex = 1
		"moose":
			start_dialog([["Mini-Moose", U.pick(["*chews a leaf thoughtfully*", "I'm full-size. Everything else is just very big.", "Moooose."])]] if f.has("moose") else
				[[null, "A very small moose peers out from behind a tree."], ["Mini-Moose", "Shh. I'm hiding. There's a sign that says there are no moose here."],
				["Cozmo", "You're standing right next to it.", "smug"], ["Mini-Moose", "Exactly. Best hiding spot in Bålsta."]]); f.moose = 1
		"duck":
			if not f.has("duck"):
				f.duck = 1
				start_dialog([["The Duck", "Kvack."], ["Cozmo", "Hello, duck.", "happy"], ["The Duck", "Kvack."], ["Cozmo", "...Do you say anything else?", "neutral"],
					["The Duck", "Kvack kvack."], [null, "It drops something at your feet. A coin! It looks smug."], [null, "You got 5 kr!"]]); G.money += 5; Snd.sfx("coin")
			else:
				start_dialog([["The Duck", U.pick(["Kvack.", "Kvack?", "KVACK!", "...kvack."])]])
		"kond":
			if not f.has("kond"):
				f.kond = 1
				start_dialog([["Conductor", "No train has left since 4:47. The clocks are stuck."], ["Conductor", "They say King Pendel lives in a tower beyond the pixels."],
					["Conductor", "That portal by the platform appeared right when the clock stopped."], ["Cozmo", "Then I know where I'm going.", "smug"]])
			else:
				start_dialog([["Conductor", U.pick(["Good luck. And bring the king a cinnamon bun.", "I've punched the same ticket 400 times. It's mostly hole now.", "Replacement buses? No, they've stopped too."])]])
		"hare":
			if not f.has("hare"):
				f.hare = 1; G.items.append("Cinnamon Bun"); G.items.append("Half a Bun"); Snd.sfx("coin")
				start_dialog([["Harold Hare", "Hello! I'm Harold. You look new here in Backwards Bålsta."],
					["Harold Hare", "Tip: not every monster wants to fight. Use DO to make them happy."],
					["Harold Hare", "When a monster is happy, its name turns yellow. Then you can SPARE it."],
					["Harold Hare", "Bosses are different. Each one has its own special things to DO. Try everything!"],
					["Harold Hare", "Here, have a cinnamon bun. And half of one. I ate the other half."], [null, "You got a Cinnamon Bun and Half a Bun!"]])
			else:
				start_dialog([["Harold Hare", U.pick(["King Pendel used to be nice. He said hello to every passenger.", "I'm not a rabbit. I'm a hare. Big difference. Don't ask me what it is.",
					"I hop around here all day. Time is frozen, so the days are very long."])]])
		"kjell":
			dialog_music = "shop"
			start_dialog([["Kiosk Kjell", "Back again? I still have everything. Nobody's bought anything since 4:47." if f.has("kjell") else "Welcome to the kiosk! Open 24 hours. The day never ends, you see."],
				["Kiosk Kjell", "You have %d kr. What'll it be?" % G.money]], func(sel):
					f.kjell = 1
					var opts = ["Cinnamon Bun", "Train Coffee", "Princess Cake"]
					if sel >= 3: start_dialog([["Kiosk Kjell", "Come again! Although time is frozen, so technically you never left."]]); return
					var it: String = opts[sel]; var pr: int = Data.ITEMS[it].price
					if G.money < pr: start_dialog([["Kiosk Kjell", "A %s costs %d kr. You have %d. Sorry, I don't take buttons." % [it, pr, G.money]]])
					else:
						G.money -= pr; G.items.append(it); Snd.sfx("coin")
						start_dialog([["Kiosk Kjell", U.pick(["One %s, here you go!" % it, "%s! Great choice. Also the only choice I have left." % it, "Here! Receipt? No, the ticket machine is out fighting people."])],
							[null, "You bought a %s for %d kr. %d kr left." % [it, pr, G.money]]]),
				["Bun 15", "Coffee 10", "Cake 40", "No thanks"])
		"hans":
			if f.has("hans"):
				start_dialog([["Council Hans", U.pick(["Next project: a roundabout inside the roundabout. It'll be great.", "We've sent out a consultation about time. Replies due at 4:48.",
					"Our newest one, Roundabout No. 48, is blocking the road. It won't let anyone out. Try indicating?"])]])
			else:
				start_dialog([["Council Hans", "Good evening. Hans, from the council. I inspect roundabouts."], ["Council Hans", "We have 47 now. The goal is more roundabouts than residents."],
					["Cozmo", "Why?", "neutral"], ["Council Hans", "...Nobody has ever asked me that."],
					["Council Hans", "One of the roundabouts has run away, by the way. If you see it, be kind. It's having a hard time."]])
			f.hans = 1
		"ingvar":
			if f.has("ingvar"):
				start_dialog([["Ice-Swim Ingvar", U.pick(["Four degrees! Lovely! Jump in!", "I've swum here every day for 30 years. Now it's the same day forever. Best day.",
					"The Great Gull? It's fine as long as you have no ice cream. Feed it twice and it goes soft."])]])
			else:
				f.ingvar = 1; G.money += 25; Snd.sfx("coin")
				start_dialog([["Ice-Swim Ingvar", "Hello there! I'm Ingvar. Ice swimmer."], ["Ice-Swim Ingvar", "The water is four degrees. Pixel degrees, which are colder."],
					["Cozmo", "Aren't you freezing?", "surprised"], ["Ice-Swim Ingvar", "Yes. That's the whole point."], ["Ice-Swim Ingvar", "Here, have some money. Found it in the reeds."],
					[null, "You got 25 kr!"]])
		"wilma":
			_shop("Waiter Wilma", "Hungry again? The kitchen never closes. It can't. It's always 4:47.", {"Meatballs": "Meatballs 30", "Pizza Slice": "Pizza 18", "Semla": "Semla 25"},
				"Come back soon! You know where we are. Always here.")
		"klipp":
			start_dialog([["Inspector Klipp", U.pick(["I'm not Klipp. I'm Klopp. A normal citizen, eating normal soup.", "I'm ON MY BREAK. No inspections during soup.",
				"...The soup here is very good. Don't tell the king I said that.", "Shh! If you tell anyone you saw me here, I'll... I'll fine you. Later."])]])
		"goran":
			if not f.has("goran"):
				f.goran = 1; G.money += 15; Snd.sfx("coin")
				start_dialog([["Coach Göran", "FWEEEET! You there! Are you here for hockey practice?"], ["Cozmo", "Um. No?", "surprised"],
					["Coach Göran", "Nobody is. Nobody's skated since 4:47. Only the Ice Machine, going round and round, polishing the ice."],
					["Coach Göran", "It just wants a crowd, you know. Somebody to skate on its ice and cheer."],
					["Coach Göran", "Here. Found this under the bench. Buy yourself a hot chocolate."], [null, "You got 15 kr!"]])
			else:
				start_dialog([["Coach Göran", U.pick(["Knees bent! Eyes up! ...Sorry. Habit.", "Skate first, then cheer. That's how you win over an Ice Machine.",
					"I coached the Bålsta under-tens once. We lost 14-0. Best day of my life.", "FWEEET! ...Nope, still 4:47."])]])
		"lena":
			if not f.has("lena"):
				f.lena = 1; G.items.append("Hot Dog"); Snd.sfx("coin")
				start_dialog([["Lifeguard Lena", "NO RUNNING BY THE POOL!"], ["Cozmo", "I'm not running.", "neutral"],
					["Lifeguard Lena", "I know. Nobody is. I've been watching an empty pool since 4:47. It's very safe. Extremely safe."],
					["Lifeguard Lena", "Here, take my hot dog. I've been saving it for my break, but my break never comes."], [null, "You got a Hot Dog!"]])
			else:
				start_dialog([["Lifeguard Lena", U.pick(["The water's perfect. Nobody's in it.", "Shadows can't drown, right? Asking for... nobody.", "One day the clock will move and I'll get my break. ONE DAY."])]])
		"ulla":
			if f.has("gone_cinema"):
				start_dialog([["Usher Ulla", U.pick(["Did you like the film? The projectionist only has that one reel.", "Please don't put your feet on the seats. Especially the shadows.",
					"I've seen it 9,000 times. I still cry at the bench bit."])]])
			else:
				start_dialog([["Usher Ulla", "The film is about to start! Come right up to the doors."]])
		"bengt":
			if not f.has("bengt"):
				f.bengt = 1; G.items.append("Cinnamon Bun"); Snd.sfx("coin")
				start_dialog([["Baker Bengt", "Welcome to the konditori! Have a bun on the house. I've baked the same batch four hundred times."], [null, "You got a Cinnamon Bun!"]])
			else:
				_shop("Baker Bengt", "Something sweet? Everything is fresh. Forever.", {"Semla": "Semla 25", "Cinnamon Bun": "Bun 15", "Princess Cake": "Cake 40"},
					"Come again! Mind the icing sugar, it gets everywhere.")
		"olle":
			if not f.has("olle"):
				f.olle = 1
				start_dialog([["Old Olle", "Eh? Young people. Sit down, sit down."], ["Old Olle", "Back in my day, Bålsta had ONE roundabout. And we were GRATEFUL."],
					["Old Olle", "And there was a young conductor at the station. Waved at every single train. Every single passenger."],
					["Cozmo", "What happened to him?", "neutral"], ["Old Olle", "Oh, he got a promotion. Became the king of something. Doesn't wave anymore, I hear."],
					["Old Olle", "Shame. Lovely waver. They're showing an old film about the station at Bio Borgen, you know."]])
			else:
				start_dialog([["Old Olle", U.pick(["When I was young, 4:47 came and went like any other minute. Imagine that.", "Bio Borgen's been here longer than the motorway. Longer than me, almost.",
					"Kids these days. Talking to their shadows. ...Well, in my day the shadows didn't talk back."])]])
		"kim":
			_shop("Cashier Kim", "Next customer! ...You're the only customer. You've been the only customer for hours." if not f.has("kim") else "Back again? Self-checkout is broken. It only says 4:47.",
				{"Hot Dog": "Hot dog 12", "Popcorn": "Popcorn 8", "Train Coffee": "Coffee 10"}, "Have a nice evening! It'll be a long one.")
			f.kim = 1
		"shadow_grey":
			start_dialog([["A Grey Shadow", U.pick(["...A human? Down here?", "Don't look at me like that. I'm just a shadow. We all are.",
				"You don't have a shadow. How embarrassing for you.", "Keep walking. Nobody stops here. There's nowhere to stop for."])]])
		"shadow_passer":
			start_dialog([[null, U.pick(["The shadow walks straight past as if Cozmo isn't there.", "The shadow flinches away from Cozmo's warmth."])],
				["A Passing Shadow", U.pick(["Excuse me. Not looking. Not looking.", "Umbra says humans are dangerous. You look... small.", "Don't talk to me. Talking leads to attaching."])]])
		"shadow_kid":
			if not f.has("shadow_kid"):
				f.shadow_kid = 1
				start_dialog([["A Small Shadow", "Are you a REAL human? Can I touch your face?"], ["Cozmo", "...Sure.", "neutral"],
					[null, "The little shadow pats Cozmo's cheek. It feels like a cool breeze."], ["A Small Shadow", "Whoa. WARM."],
					["A Small Shadow", "Are you going to the Spire? The guard won't let you in unless you know the password."], ["Cozmo", "What's the password?", "neutral"],
					["A Small Shadow", "It's a sound nobody's made down here in a thousand years. Grandpa Shadow knows. He's by the fountain."]])
			else:
				start_dialog([["A Small Shadow", U.pick(["Warm! You're SO warm.", "Grandpa's by the fountain. He's the one who's mostly grey.", "Say hi to the sun for me. I've never seen it."])]])
		"shadow_kid2":
			start_dialog([["Another Small Shadow", U.pick(["My brother touched a human! I'm telling Umbra! ...No I'm not.", "Do humans really have FACES? Like, on the front?", "When I grow up I want to belong to someone."])]])
		"shadow_old":
			if not f.has("shadow_old"):
				f.shadow_old = 1
				start_dialog([["An Old Shadow", "Eh? A human. I haven't seen one since I was attached."],
					["An Old Shadow", "I belonged to a fisherman, you know. Out on Lake Mälaren. He laughed at everything. Bad jokes. Good jokes. Fish."],
					["An Old Shadow", "The password to the Spire? It's the sound he used to make."],
					["An Old Shadow", "Nobody has laughed down here since the Shadow Law. Umbra made it the password because it thought nobody ever would again."],
					["Cozmo", "...So I just have to laugh?", "surprised"], ["An Old Shadow", "Can you? Down here? All on your own?"]])
			else:
				start_dialog([["An Old Shadow", U.pick(["Laugh, child. It's the only way up.", "He used to laugh so hard the boat rocked. I rocked with it.", "Shadows can't laugh on their own. We need someone to laugh FOR."])]])
		"shadow_pendel":
			if not f.has("pendel_shadow"):
				f.pendel_shadow = 1
				start_dialog([["A Shadow in a Cap", "You're from Bålsta. I can smell the cinnamon buns on you."],
					["A Shadow in a Cap", "I belonged to a conductor once. He waved at every single train. So I waved too."],
					["A Shadow in a Cap", "Nobody ever noticed a shadow waving. I did it anyway."],
					["A Shadow in a Cap", "Then one evening he stopped waving. And a shadow can't wave on its own. So I came down here."],
					["Cozmo", "...King Pendel.", "sad"], ["A Shadow in a Cap", "Is that what he's called now? Tell him... tell him I still remember how to wave."]])
			else:
				start_dialog([["A Shadow in a Cap", U.pick(["Does he still have the moustache? He was so proud of it.", "Tickets, please. ...Sorry. Old habit.", "If he waves again, I'll feel it. Even down here."])]])
		"shadow_guard": _spire_guard()
		"shadow_clerk":
			start_dialog([["The Receptionist", U.pick(["Welcome to the Spire. Umbra does not take visitors. Umbra is on floor five.", "Lifts? No. Shadows don't need lifts. We just stretch.",
				"Please take a number. The number is 4:47.", "You laughed at the door? Goodness. The whole building felt it."])]])
		"tina":
			if not f.has("tina"):
				f.tina = 1; G.money += 10; Snd.sfx("coin")
				start_dialog([["Trolley Tina", "Have you seen my trolleys? They've all run away!"], ["Cozmo", "There's one over there. It looks... angry.", "surprised"],
					["Trolley Tina", "They're not angry, they're SCARED. Be gentle. Sing to them. Or yell at them, that works too."],
					["Trolley Tina", "Here's the 10 kr I found in the last one. Finder's fee."], [null, "You got 10 kr!"]])
			else:
				start_dialog([["Trolley Tina", U.pick(["One wheel always points the wrong way. Every single trolley. It's a law of nature.", "I've rounded up three trolleys. And then they rolled away again.",
					"Did you see the man with the ticket punch? He tried to inspect my trolleys."])]])

## A little shop: opts maps item name -> menu label (at most three items, plus "No thanks").
func _shop(who: String, greet: String, opts: Dictionary, bye: String) -> void:
	dialog_music = "shop"
	var keys: Array = opts.keys()
	var labels: Array = []
	for k in keys: labels.append(opts[k])
	labels.append("No thanks")
	start_dialog([[who, greet], [who, "You have %d kr. What'll it be?" % G.money]], func(sel):
		if sel >= keys.size(): start_dialog([[who, bye]]); return
		var it: String = keys[sel]; var pr: int = Data.ITEMS[it].price
		if G.money < pr: start_dialog([[who, "That's %d kr, and you've got %d. Sorry!" % [pr, G.money]]])
		else:
			G.money -= pr; G.items.append(it); Snd.sfx("coin")
			start_dialog([[who, U.pick(["Here you go!", "Enjoy!", "Good choice!"])], [null, "You bought a %s for %d kr. %d kr left." % [it, pr, G.money]]]), labels)

const RIDDLES := [
	["What has hands and a face, but can never clap or smile?", ["A clock", "A train", "A snowman", "Rut"], 0],
	["The more you take, the more you leave behind. What are they?", ["Buns", "Footsteps", "Tickets", "Leaves"], 1],
	["What runs all day in Bålsta, but never gets anywhere today?", ["Janne", "The river", "The 4:47 train", "The duck"], 2],
	["I am full of holes, but I still hold the conductor's job together. What am I?", ["A sponge", "A cheese", "A punched ticket", "A net"], 2],
]

func _riddle() -> void:
	var f: Dictionary = G.flags
	var n: int = f.get("riddle", 0)
	if n >= RIDDLES.size():
		start_dialog([["Riddle Rut", U.pick(["You've solved them all! I'll have to invent harder ones. Give me until 4:48.", "Clever child. Clever, clever child.", "Riddle me this: why are you still here? Off to the station!"])]]); return
	var r: Array = RIDDLES[n]
	var intro = [["Riddle Rut", "Ooh, a visitor! Answer my riddle and you'll get a prize."]] if n == 0 else [["Riddle Rut", "Back for more? Riddle number %d!" % (n + 1)]]
	intro.append(["Riddle Rut", r[0]])
	start_dialog(intro, func(sel):
		if sel == r[2]:
			f.riddle = n + 1; Snd.sfx("spare")
			var prize = "Princess Cake" if n + 1 == RIDDLES.size() else "Cinnamon Bun"
			G.items.append(prize)
			start_dialog([["Riddle Rut", U.pick(["Correct! Sharp as a ticket punch.", "Right! You've got a head on those shoulders.", "Yes! Splendid!"])],
				[null, "You got a %s!" % prize]] + ([["Riddle Rut", "That was my last riddle. You win Bofinksvägen. Well, the cake."]] if n + 1 == RIDDLES.size() else []))
		else:
			Snd.sfx("bad")
			start_dialog([["Riddle Rut", U.pick(["Nope! Think about it and come back.", "Ha! Wrong. But a lovely guess.", "No, no, no. Try again later, dear."])]]),
		r[1])

func start_battle(types: Array, opts: Dictionary) -> void:
	B = Battle.new(); B.start(self, types, opts)

func _start_boss_intro(k: String) -> void:
	var d: Dictionary = Data.BOSSES[k]; dialog_music = "suspense"
	start_dialog(d.intro, func():
		Snd.sfx("enc"); shake = 0.4
		fade_to(func(): start_battle(["boss:" + k], {"boss": true, "boss_key": k, "on_end": func(res):
			state = "map"
			if k == "pendel": _pendel_ending(res); return
			G.flags["gone_" + k] = 1
			if k == "ismaskin" and not G.flags.has("taken"): start_dialog(_boss_after(k, res), func(): _void_abduction()); return
			start_dialog(_boss_after(k, res), func(): _shade_after_battle(res == "beaten"))}), 3.0))

func _boss_after(k: String, res: String) -> Array:
	match k:
		"rondell48":
			if res == "spared": return [["Roundabout No. 48", "Thank you. I have been spinning since 2019."], ["Roundabout No. 48", "I'm off to see the world. Or at least the motorway."], ["Cozmo", "Remember to indicate!", "happy"]]
			return [["Roundabout No. 48", "Fine, fine! You may pass. But you must give way."], ["Cozmo", "To who?", "surprised"], ["Roundabout No. 48", "...I don't actually know."]]
		"stormas":
			if res == "spared":
				G.items.append("Princess Cake"); Snd.sfx("coin")
				return [["The Great Gull", "SKRA... I mean, thanks for the food."], ["The Great Gull", "Here. Have this back. I was hiding it under my wing."], [null, "You got a Princess Cake! (Slightly feathery.)"]]
			return [["The Great Gull", "SKRAA! Fine, you win. This time."], ["The Great Gull", "But I'll be back. Gulls always come back."]]
		"ismaskin":
			if res == "spared":
				G.money += 20; Snd.sfx("coin")
				return [["The Ice Machine", "...A CROWD. I HAD A CROWD."], ["The Ice Machine", "THANK YOU. I WILL MAKE THE ICE PERFECT FOR YOU. FOREVER. OR UNTIL 4:48."],
					[null, "The Ice Machine toots and drops a handful of coins it found under the boards. You got 20 kr!"], ["Murk", "Okay, that was kind of sweet."]]
			return [["The Ice Machine", "VRR... rr... fine. Go. The ice is ruined anyway."], ["Murk", "Hehe. Skid marks."], ["Shade", "Murk."]]
		"umbra":
			if res == "spared":
				return [["Umbra", "...A human who holds a shadow's hand. And shadows who hold on."], ["Umbra", "The law did not foresee you three."],
					["Umbra", "Go home. I will add an article. Article two: unless they really want to."], ["Murk", "Article three: Murk is the coolest."],
					["Umbra", "Do not push it."], ["Umbra", "I release you, Cozmo. All three of you."], [null, "Umbra sinks back into the dark. A portal opens where it stood. The way home."]]
			return [["Umbra", "...Enough. You are stronger together than the dark is alone."], ["Umbra", "I release you. Go home. The law can wait."], [null, "Umbra frays into smoke. A portal opens where it stood. The way home."]]
	return []

func _pendel_ending(res: String) -> void:
	dialog_music = "end"
	var lines: Array
	if res == "spared":
		lines = [["King Pendel", "You... want to have fika with me?"], ["King Pendel", "Nobody has ever asked me that. Everyone just runs for the train."],
			["Cozmo", "Or I could come and visit. Every Tuesday. With cinnamon buns.", "happy"], ["Cozmo", "And I'll teach you the robot properly.", "happy"],
			["King Pendel", "...All right. Time may move again."], [null, "Tick. Tock. The clock strikes 4:48."], [null, "A train pulls in to Bålsta station. Only three hours late."],
			[null, "Back on Bofinksvägen, the kitchen light clicks off. Someone is finally coming home."]]
		if G.flags.has("gone_klipp"): lines.insert(lines.size() - 1, [null, "On the platform, Inspector Klipp is waiting with a box of cinnamon buns. For once, he doesn't ask for a ticket."])
		if G.flags.has("pendel_shadow"): lines.insert(lines.size() - 1, [null, "King Pendel waves at the train. Far below, in a city of shadows, a shadow in a cap waves too. Then it starts the long walk home."])
	else:
		lines = [["King Pendel", "You are stronger than any delay."], ["King Pendel", "Go on, then. Everyone always leaves."], ["Cozmo", "Wait. I can come back and visit.", "sad"],
			["King Pendel", "...Really?"], ["Cozmo", "With cinnamon buns.", "happy"], [null, "Tick. Tock. The clock strikes 4:48."], [null, "A train pulls in to Bålsta station. Only three hours late."]]
		if G.flags.has("gone_klipp"): lines.append(["Inspector Klipp", "...Your Majesty? I brought buns. And some friends. Well. One friend and two shadows."])
	G.flags.ending = res
	start_dialog(lines, func(): fade_to(func(): state = "end", 1.5))

# ================================================================ cutscenes
## A cutscene is a list of steps, run one after another:
##   say {lines} · ask {lines, choices, then(sel) -> more steps} · wait {t} · move {id, to, speed} · face {id, dir}
##   spawn {id, k, at, face?, oy?, v?} · remove {id} · emote {id, text, t?} · poof {at} · fade {fn?} · call {fn} · sfx {k} · music {k}
## id "cozmo" is Cozmo herself; other ids are actors (NPCs, Shade, Murk, food) that only exist during the scene.
func cs_start(steps: Array) -> void:
	CS = {"steps": steps.duplicate(), "i": -1, "t": 0.0, "busy": false}
	P.dance = 0.0; P.dance2 = 0.0; P.idle = 0.0; P.sing = 0.0; P.mlift = 0.0; P.lift = 0.0; P.swing = 0.0
	_cs_next()

func _cs_insert(more) -> void:
	if CS == null or not (more is Array) or more.is_empty(): return
	var st: Array = CS.steps
	CS.steps = st.slice(0, CS.i + 1) + more + st.slice(CS.i + 1)

func _cs_next() -> void:
	while CS != null:
		var cur = CS
		CS.i += 1; CS.t = 0.0; CS.busy = false
		if CS.i >= CS.steps.size():
			CS = null; P.moving = false; return
		var s: Dictionary = CS.steps[CS.i]
		match s.do:
			"say":
				var lines = _cast(s.lines)
				if lines.is_empty(): continue
				CS.busy = true; start_dialog(lines, func(): _cs_next()); return
			"ask":
				CS.busy = true
				var st = s
				start_dialog(_cast(s.lines), func(sel):
					_cs_insert(st.then.call(sel)); _cs_next(), s.choices)
				return
			"spawn": actors[s.id] = {"id": s.id, "k": s.k, "pos": s.at, "face": s.get("face", "down"), "walk": 0.0, "alpha": 1.0, "oy": s.get("oy", 0.0), "v": s.get("v", 0), "moving": false}
			"remove": actors.erase(s.id)
			"face":
				if s.id == "cozmo": P.face = {"up": Vector2(0, -1), "down": Vector2(0, 1), "left": Vector2(-1, 0), "right": Vector2(1, 0)}[s.dir]
				elif actors.has(s.id): actors[s.id].face = s.dir
			"emote": emotes[s.id] = {"text": s.text, "t": 0.0, "dur": s.get("t", 0.9)}; Snd.sfx("blip")
			"poof":
				for i in 10:
					var a = randf() * TAU
					poof.append({"p": s.at + Vector2(0, -10), "v": Vector2(cos(a), sin(a)) * randf_range(15, 35), "t": 0.0})
				Snd.tone(300, Snd.now + 200, 0.1, "sine", 0.3, 600)
			"call":
				s.fn.call()
				if not is_same(CS, cur): return   # the call ended this cutscene (or started a new one)
			"sfx": Snd.sfx(s.k)
			"music": dialog_music = s.k
			_: return   # move / wait / fade run in _cs_update

func _cs_update(dt: float) -> void:
	var s: Dictionary = CS.steps[CS.i]
	CS.t += dt
	P.moving = false
	match s.do:
		"wait":
			if CS.t >= s.t: _cs_next()
		"move":
			var sp: float = s.get("speed", 60.0)
			var me = s.id == "cozmo"
			if not me and not actors.has(s.id): _cs_next(); return
			var pos: Vector2 = P.pos if me else actors[s.id].pos
			var d: Vector2 = s.to - pos
			var arrived = d.length() <= sp * dt
			var np: Vector2 = s.to if arrived else pos + d.normalized() * sp * dt
			if me:
				P.pos = np; P.moving = not arrived; P.anim += dt
				if d.length() > 0.5: P.face = Vector2(sign(d.x), 0) if absf(d.x) >= absf(d.y) else Vector2(0, sign(d.y))
				P.hist.push_front(P.pos); if P.hist.size() > 64: P.hist.pop_back()
			else:
				var a: Dictionary = actors[s.id]; a.pos = np; a.walk += dt; a.moving = not arrived
				if d.length() > 0.5: a.face = _dir_of(d)
			if arrived: _cs_next()
		"fade":
			if not CS.busy:
				CS.busy = true
				var fn = s.get("fn", null)
				fade_to(func(): if fn: fn.call(), s.get("speed", 2.0))
			elif fade == null: _cs_next()
		_:
			if not CS.busy: _cs_next()

## Lines by Murk only make sense once he has turned up.
func _cast(lines: Array) -> Array:
	if G.flags.has("murk"): return lines
	return lines.filter(func(l): return l[0] != "Murk")

func _draw_actor(a: Dictionary) -> void:
	var p: Vector2 = a.pos + Vector2(0, a.oy)
	match a.k:
		"shade", "murk":
			var S: Dictionary = Art.shade if a.k == "shade" else Art.murk
			var sp: Dictionary = S.side if a.face == "right" else (S.sideL if a.face == "left" else S.spr)
			var bob = sin(t * 2.0 + (0.0 if a.k == "shade" else 1.3)) * 0.6
			draw_texture_rect(sp.tex, Rect2(p.x - sp.w / 2, p.y - sp.h + bob, sp.w, sp.h), false, Color(1, 1, 1, 0.9 * a.alpha))
		"food": _draw_food(p, a.v)
		"umbra": _draw_umbra(self, p.x - 8, p.y - 40, 1.0, 1.0, clampf(a.get("age", 0.0) / 1.4, 0.0, 1.0))
		_:
			var s: Dictionary = Art.npcs[a.k].spr
			var hop = -absf(sin(a.walk * 12.0)) * 1.5 if a.moving else 0.0
			shadow_at(p.x, p.y, 10); blit(s, p.x - s.w / 2, roundf(p.y - s.h + hop))
	_draw_emote(a.id, a.pos)

func _draw_emote(id: String, pos: Vector2) -> void:
	if not emotes.has(id): return
	var e: Dictionary = emotes[id]
	var k = clampf(e.t / 0.12, 0.0, 1.0)
	var y = pos.y - 44 - (1.0 - k) * 4
	var w = U.text_width(e.text, 8) + 8
	R("#ffffff", pos.x - w / 2, y, w, 13); R("#ffffff", pos.x - 1, y + 13, 3, 3)
	txt(e.text, pos.x, y + 3, "#1b1430", 8, "center")

## Plates on the restaurant table: Cozmo's dish in the middle, Shade's empty plate, Murk's mountain.
func _draw_food(p: Vector2, v: int) -> void:
	for i in 3:
		var c = p + Vector2((i - 1) * 7, 0)
		draw_circle(c, 2.9, U.c("#f4f0ff")); draw_arc(c, 2.9, 0, TAU, 14, U.c("#a8a4b8"), 0.4)
	match v:
		1:
			draw_colored_polygon(PackedVector2Array([p + Vector2(-2.2, 1.2), p + Vector2(2.2, 1.2), p + Vector2(0, -2.2)]), U.c("#ffb04d"))
			draw_circle(p + Vector2(-0.6, 0.2), 0.5, U.c("#d64545")); draw_circle(p + Vector2(0.8, 0.5), 0.5, U.c("#ffd23f"))
		2:
			for k in 3: R("#e8b060", p.x - 2, p.y - 1.5 - k * 0.9, 4, 0.9)
			R("#d64545", p.x - 0.8, p.y - 4.2, 1.6, 0.8)
		3:
			R("#bfefff", p.x - 1, p.y - 3, 2, 3.4); R("#ffffff", p.x - 0.8, p.y - 2.8, 0.5, 2.6)
		_:
			for k in 4: draw_circle(p + Vector2(-0.9 + (k % 2) * 1.8, -0.6 + (k / 2) * 1.2), 0.85, U.c("#7a4a2a"))
			draw_circle(p + Vector2(1.6, 1.1), 0.5, U.c("#d64545"))
	var m = p + Vector2(7, 0)   # Murk's "one of everything"
	for q in [Vector2(-1.5, 0), Vector2(1.5, 0), Vector2(0, -1.2), Vector2(-0.8, -2.4), Vector2(0.9, -2.2), Vector2(0, -3.6)]:
		draw_circle(m + q, 1.0, U.c(["#7a4a2a", "#ffb04d", "#e8b060", "#d64545", "#8affc1", "#ff9ec7"][int(absf(q.x * 3 + q.y * 5)) % 6]))

# ---------------------------------------------------------------- the film at Bio Borgen
func _draw_cinema(ci: CanvasItem) -> void:
	R("#07040c", 0, 0, 320, 240, ci)
	var line = D.i if D else 0
	var flick = 0.88 + 0.12 * sin(t * 37.0) * sin(t * 23.0)
	var sx = 40.0; var sy = 14.0; var sw = 240.0; var sh = 120.0
	ci.draw_texture_rect(light_tex, Rect2(sx - 50, sy - 40, sw + 100, sh + 100), false, Color(0.9, 0.85, 0.7, 0.12 * flick))
	var sep = func(v: float) -> Color: return Color(0.62 * v * flick, 0.55 * v * flick, 0.44 * v * flick)
	ci.draw_rect(Rect2(sx, sy, sw, sh), sep.call(1.0))
	if line < 1:
		ci.draw_rect(Rect2(sx, sy, sw, sh), Color(0.1, 0.08, 0.06))
		txt("3", 160, 64, "#6b6080", 16, "center", ci)
	elif line == 1 or line >= 13:
		ci.draw_rect(Rect2(sx + 20, sy + 20, sw - 40, sh - 40), sep.call(0.35))
		txt("BÅLSTA STATION, 1987" if line == 1 else "THE END", 160, 66, Color(0.95, 0.9, 0.8), 8, "center", ci)
	else:
		ci.draw_rect(Rect2(sx, sy + 86, sw, 34), sep.call(0.7))     # the platform
		ci.draw_rect(Rect2(sx, sy + 84, sw, 2), sep.call(1.25))
		var clock = Vector2(sx + 196, sy + 28)
		ci.draw_rect(Rect2(clock.x - 1, clock.y, 2, 56), sep.call(0.45))
		ci.draw_circle(clock, 9, sep.call(0.4)); ci.draw_circle(clock, 7.5, sep.call(1.4))
		ci.draw_line(clock, clock + Vector2(cos(-PI / 2 + 47.0 / 60.0 * TAU), sin(-PI / 2 + 47.0 / 60.0 * TAU)) * 6, sep.call(0.3), 1.0)
		ci.draw_line(clock, clock + Vector2(cos(-PI / 2 + 4.78 / 12.0 * TAU), sin(-PI / 2 + 4.78 / 12.0 * TAU)) * 4, sep.call(0.3), 1.4)
		var kond: Dictionary = Art.npcs.kond.spr
		if line <= 6:   # the young conductor waves at a passing train
			var tx = sx + sw - fmod(t * (60.0 if line < 6 else 30.0), sw + 160.0) if line < 6 else sx + sw - minf(fmod(t * 50.0, 400.0), 400.0)
			for car in 3:
				var cx = tx + car * 52
				if cx > sx - 50 and cx < sx + sw:
					var x0 = maxf(cx, sx); var x1 = minf(cx + 48, sx + sw)
					if x1 > x0:
						ci.draw_rect(Rect2(x0, sy + 62, x1 - x0, 22), sep.call(0.5))
						for w in 4:
							var wx = cx + 4 + w * 11
							if wx > sx and wx + 7 < sx + sw: ci.draw_rect(Rect2(wx, sy + 66, 7, 6), sep.call(1.5))
			var kx = sx + 70; var ky = sy + 104
			ci.draw_texture_rect(kond.tex, Rect2(kx - kond.w * 0.75, ky - kond.h * 1.5, kond.w * 1.5, kond.h * 1.5), false, Color(0.85, 0.75, 0.6))
			var arm = Vector2(kx + 8, ky - 32); var wave = sin(t * 8.0) * 0.6
			ci.draw_line(arm, arm + Vector2(cos(-1.2 + wave), sin(-1.2 + wave)) * 9, sep.call(0.35), 2.0)
		else:           # alone on the bench, under the clock
			ci.draw_rect(Rect2(sx + 130, sy + 92, 40, 3), sep.call(0.45)); ci.draw_rect(Rect2(sx + 132, sy + 95, 2, 8), sep.call(0.45)); ci.draw_rect(Rect2(sx + 166, sy + 95, 2, 8), sep.call(0.45))
			ci.draw_texture_rect(kond.tex, Rect2(sx + 150 - kond.w * 0.75, sy + 100 - kond.h * 1.3, kond.w * 1.5, kond.h * 1.3), false, Color(0.75, 0.66, 0.55))
	for i in 26:   # film grain and scratches
		var gx = sx + randf() * sw; var gy = sy + randf() * sh
		ci.draw_rect(Rect2(gx, gy, 1, 1), Color(1, 1, 1, randf() * 0.25))
	if randf() < 0.3: ci.draw_rect(Rect2(sx + randf() * sw, sy, 0.6, sh), Color(1, 1, 1, 0.12))
	# the audience: seat backs, and Shade, Cozmo and Murk seen from behind
	for i in 9: R("#1b1430", 8 + i * 35, 150, 30, 20, ci); R("#2a1f3d", 8 + i * 35, 150, 30, 2, ci)
	var cz: Dictionary = Art.cozmo.back; var sb: Dictionary = Art.shade.back; var mb: Dictionary = Art.murk.back
	ci.draw_texture_rect(sb.tex, Rect2(132 - sb.w / 2, 136, sb.w, sb.h), false, Color(1, 1, 1, 0.9))
	ci.draw_texture_rect(cz.tex, Rect2(160 - cz.w / 2, 134, cz.w, cz.h), false)
	if G.flags.has("murk"):
		ci.draw_texture_rect(mb.tex, Rect2(188 - mb.w / 2, 136, mb.w, mb.h), false, Color(1, 1, 1, 0.9))
		R("#d64545", 198, 146, 7, 9, ci); R("#fff3d6", 198, 144, 7, 3, ci); R("#ffd23f", 199, 145, 2, 1, ci)   # Murk's popcorn
	ci.draw_texture_rect(light_tex, Rect2(140, 120, 40, 40), false, Color(0.9, 0.85, 0.7, 0.06 * flick))

## Old Bio Borgen shows a film about the station, 1987. It is about King Pendel.
func _cinema_scene() -> void:
	var u = null
	for n in A.npcs: if n.k == "ulla": u = n
	var steps = []
	if u: steps.append({"do": "emote", "id": "cozmo", "text": "!", "t": 0.5})
	steps.append_array([
		{"do": "say", "lines": [["Usher Ulla", "Oh! Customers! The film's about to start. It's ALWAYS about to start."], ["Cozmo", "We don't have tickets.", "neutral"],
			["Usher Ulla", "Nobody does. Inspector Klipp confiscated them all. Go on in, it's free."], ["Murk", "Free POPCORN?"], ["Usher Ulla", "...Free popcorn."], ["Murk", "I love this place."]]},
		{"do": "fade", "fn": func(): cine = true; G.items.append("Popcorn")},
		{"do": "say", "lines": [[null, "The lights go down. The projector whirrs and clicks."],
			[null, "The film is old and crackly. A title card says: \"BÅLSTA STATION, 1987\"."],
			[null, "A young conductor stands on the platform. He waves at every single train."],
			[null, "And every single passenger waves back."],
			["Cozmo", "Wait. Is that... King Pendel?", "surprised"],
			["Shade", "He looks so happy."],
			[null, "In the film, the last train of the day leaves. The young conductor waves until the platform is empty."],
			[null, "Then he sits down on the bench, all alone, and looks up at the station clock."],
			[null, "It says 4:47."],
			["Murk", "...I'm not crying. Shadows can't cry. This is popcorn butter."],
			["Shade", "*sniff*"],
			["Cozmo", "He never wanted to trap everyone. He just didn't want to be left behind.", "sad"],
			["Cozmo", "We're not going to beat him. We're going to keep him company.", "neutral"],
			[null, "THE END. (Of the film. Not of the story.)"]]},
		{"do": "fade", "fn": func(): cine = false},
		{"do": "call", "fn": func(): G.flags.gone_cinema = 1},
		{"do": "say", "lines": [["Usher Ulla", "Good film, isn't it? The projectionist only has that one reel."], ["Murk", "Ten out of ten. Needed more explosions."],
			["Shade", "It needed exactly zero explosions."], ["Cozmo", "Come on. I know what we have to do now.", "neutral"],
			[null, "(You got Popcorn! The portal to the north is open now.)"]]}])
	cs_start(steps)

# ---------------------------------------------------------------- dinner at Restaurant Kvart i Fem
func _restaurant_scene() -> void:
	var wil = null
	for n in A.npcs: if n.k == "wilma": wil = n
	var seat = Vector2(152, 121)
	var murk = G.flags.has("murk")
	var steps = [
		{"do": "wait", "t": 0.5},
		{"do": "say", "lines": [[null, "Restaurant Kvart i Fem. It smells of meatballs, gravy and candles."], ["Cozmo", "I'm STARVING. Fighting a roundabout really takes it out of you.", "happy"],
			["Murk", "Table for three, please!"], ["Shade", "We're shadows. We don't need a table."], ["Murk", "Table for THREE, please!"]]},
		{"do": "call", "fn": func(): wil.hide = true},
		{"do": "spawn", "id": "wilma", "k": "wilma", "at": wil.pos},
		{"do": "move", "id": "wilma", "to": Vector2(184, 182), "speed": 80.0},
		{"do": "say", "lines": [["Waiter Wilma", "Welcome! Table for... one?"]] + ([["Murk", "THREE."], [null, "Wilma looks down at the floor. Two shadows wave at her."], ["Waiter Wilma", "...Table for three. Right this way!"]] if murk else
			[["Shade", "Two, actually."], [null, "Wilma looks down at the floor. A shadow waves at her."], ["Waiter Wilma", "...Table for two. Right this way!"]])},
		{"do": "move", "id": "wilma", "to": Vector2(194, 114), "speed": 80.0},
		{"do": "move", "id": "cozmo", "to": Vector2(124, 182), "speed": 60.0},
		{"do": "move", "id": "cozmo", "to": Vector2(124, 104), "speed": 60.0},
		{"do": "move", "id": "cozmo", "to": Vector2(152, 104), "speed": 60.0},
		{"do": "move", "id": "cozmo", "to": seat, "speed": 30.0},
		{"do": "face", "id": "cozmo", "dir": "down"},
		{"do": "poof", "at": seat + Vector2(-19, 0)}, {"do": "spawn", "id": "shade", "k": "shade", "at": seat + Vector2(-19, 0), "face": "right"}]
	if murk: steps += [{"do": "poof", "at": seat + Vector2(19, 0)}, {"do": "spawn", "id": "murk", "k": "murk", "at": seat + Vector2(19, 0), "face": "left"}]
	steps += [
		{"do": "say", "lines": [[null, "Shade peels itself off the floor and sits down on a chair. It looks very pleased about it."], ["Waiter Wilma", "Here's the menu. Everything is meatballs, except the things that aren't."]]},
		{"do": "ask", "lines": [["Waiter Wilma", "What would you like, dear?"]], "choices": ["Meatballs", "Pizza", "Pancakes", "Just water"],
			"then": func(sel): return _restaurant_rest(sel, wil, seat)}]
	cs_start(steps)

func _restaurant_rest(sel: int, wil: Dictionary, seat: Vector2) -> Array:
	var order = [[["Cozmo", "Meatballs, please! With extra lingonberries.", "happy"]],
		[["Cozmo", "Pizza, please. With pineapple.", "smug"], ["Shade", "...Bold."]],
		[["Cozmo", "Pancakes! With jam! For dinner!", "happy"], ["Waiter Wilma", "Well, it's Thursday somewhere."]],
		[["Cozmo", "Just water, please. I'm saving money.", "neutral"], ["Murk", "BORING. She'll have what I'm having."], ["Waiter Wilma", "And what are you having?"]]][sel]
	order += [["Murk", "One of everything. And Shade's portion."], ["Shade", "I'll have... nothing. Thank you. I'm a shadow."], ["Waiter Wilma", "One nothing, coming right up!"]]
	var eat = [[null, U.pick(["Cozmo eats. It's the best thing she's ever tasted.", "Cozmo eats so fast she forgets to breathe. Shade reminds her."])]] if sel != 3 else \
		[[null, "Cozmo sips her water. Murk slides half a meatball across to her."], ["Murk", "Don't tell Shade I'm nice."], ["Shade", "I'm sitting right here."]]
	var klipp = G.flags.get("klipp_n", 0) >= 1 and not G.flags.has("gone_klipp")
	var steps = [
		{"do": "say", "lines": order},
		{"do": "move", "id": "wilma", "to": Vector2(200, 60), "speed": 90.0},
		{"do": "wait", "t": 1.2}, {"do": "sfx", "k": "ok"},
		{"do": "move", "id": "wilma", "to": Vector2(194, 114), "speed": 90.0},
		{"do": "spawn", "id": "food", "k": "food", "at": Vector2(seat.x, 128), "oy": -14.0, "v": sel},
		{"do": "say", "lines": [[null, "The food arrives, steaming hot. It has been steaming since 4:47."], ["Waiter Wilma", "Enjoy!"]]},
		{"do": "move", "id": "wilma", "to": wil.pos, "speed": 80.0},
		{"do": "remove", "id": "wilma"}, {"do": "call", "fn": func(): wil.hide = false},
		{"do": "say", "lines": eat + [["Murk", "*CHOMP* *CHOMP* *CHOMP*"], ["Murk", "Shade. Shade. You gonna eat that?"], ["Shade", "There's nothing there. I ordered nothing."],
			["Murk", "So that's a no?"], [null, "Murk somehow eats Shade's nothing. And the parsley. And possibly a napkin."]]},
		{"do": "wait", "t": 0.6},
		{"do": "say", "lines": [["Cozmo", "This is nice. The three of us. Just sitting.", "happy"], ["Shade", "It is nice."], ["Murk", "It'd be nicer with dessert."],
			["Cozmo", "Do you think King Pendel ever goes out to eat?", "neutral"],
			["Shade", "Who with? He stopped time so nobody could leave. But that means nobody new can arrive, either."],
			["Cozmo", "...That's the loneliest thing I've ever heard.", "sad"], ["Murk", "Okay, this got deep. WAITER! DESSERT! EMERGENCY DESSERT!"]]}]
	if klipp:
		steps += [{"do": "say", "lines": [[null, "In the corner, a man in a plum uniform with a very obvious fake moustache is eating soup."],
			["Cozmo", "...Is that Inspector Klipp?", "surprised"], ["Inspector Klipp", "No. I am... Klopp. A normal citizen. Eating normal soup."],
			["Murk", "Your real moustache is showing under the fake one."], ["Inspector Klipp", "I'm ON MY BREAK. Inspections resume at 4:47! ...Which is always. Ugh."]]}]
	steps += [{"do": "ask", "lines": [["Waiter Wilma", "That'll be 30 kr, dears!"]], "choices": ["Pay", "Run for it!"], "then": func(s2): return _restaurant_pay(s2, seat)}]
	return steps

func _restaurant_pay(sel: int, seat: Vector2) -> Array:
	var steps = []
	if sel == 1:
		steps.append({"do": "say", "lines": [["Murk", "YES! RUN FOR IT!"], ["Shade", "Cozmo."], ["Cozmo", "...", "sad"], ["Shade", "Cozmo."],
			["Cozmo", "FINE. I'm paying.", "angry"], ["Murk", "Worth a try."]]})
	var paid = mini(30, G.money)
	steps.append({"do": "call", "fn": func():
		G.money -= paid; G.hp = Data.HERO.max; G.items.append("Meatballs"); Snd.sfx("coin")})
	if paid >= 30: steps.append({"do": "say", "lines": [[null, "You paid 30 kr."], ["Waiter Wilma", "Thank you! And here's a doggy bag for later."], [null, "You got Meatballs! HP restored."]]})
	else: steps.append({"do": "say", "lines": [[null, "You only have %d kr..." % G.money], ["Waiter Wilma", "Oh, that'll do. The prices haven't gone up since 4:46. Here's a doggy bag, too."],
		[null, "You got Meatballs! HP restored."]]})
	steps += [{"do": "poof", "at": seat + Vector2(-19, 0)}, {"do": "remove", "id": "shade"}, {"do": "poof", "at": seat + Vector2(19, 0)}, {"do": "remove", "id": "murk"},
		{"do": "move", "id": "cozmo", "to": Vector2(152, 104), "speed": 40.0},
		{"do": "move", "id": "cozmo", "to": Vector2(124, 104), "speed": 60.0},
		{"do": "move", "id": "cozmo", "to": Vector2(124, 150), "speed": 60.0},
		{"do": "move", "id": "cozmo", "to": Vector2(152, 150), "speed": 60.0},
		{"do": "remove", "id": "food"},
		{"do": "call", "fn": func(): G.flags.gone_dinner = 1},
		{"do": "say", "lines": [["Shade", "That was lovely. Thank you for taking us out, Cozmo."], ["Murk", "Next time I'm ordering the whole menu. Twice."],
			["Cozmo", "Next time YOU'RE paying.", "smug"], ["Murk", "...I don't have pockets."], [null, "(The door at the bottom leads out to Gröna Dalen. Wilma still sells food.)"]]}]
	return steps

# ---------------------------------------------------------------- the Void: Umbra takes Cozmo, and her shadows come to get her back
## Umbra, Warden of the Void: a shadow as tall as a house, with two cold moon-eyes. rise 0..1 grows it out of the ground.
func _draw_umbra(ci: CanvasItem, x: float, y: float, s: float, a: float, rise: float) -> void:
	var sp: Dictionary = Art.shade.spr
	var w = 16.0 * s; var h = 40.0 * s
	var top = y + h * (1.0 - rise)
	ci.draw_texture_rect(light_tex, Rect2(x - w, top - 6 * s, w * 3, h * rise + 12 * s), false, Color(0.25, 0.1, 0.45, 0.35 * a * rise))
	ci.draw_texture_rect(sp.tex, Rect2(x - 2 * s, top, w + 4 * s, h * rise), false, Color(0.12, 0.08, 0.2, 0.97 * a))
	for i in 5:   # wisps drifting off its head
		var ph = fmod(t * 0.5 + i * 0.2, 1.0)
		ci.draw_circle(Vector2(x + w * (0.2 + i * 0.15), top - ph * 10 * s), (1.6 - ph) * s, Color(0.12, 0.08, 0.2, (1.0 - ph) * a * rise))
	if rise > 0.6:
		var ey = top + h * 0.17
		for ex in [0.3, 0.62]:
			ci.draw_texture_rect(light_tex, Rect2(x + w * ex - 3 * s, ey - 3 * s, 8 * s, 7 * s), false, Color(0.43, 0.89, 1.0, 0.5 * a))
			ci.draw_rect(Rect2(x + w * ex, ey, 2.4 * s, 1.3 * s), Color(0.75, 0.97, 1.0, a))

func _alone_line(k: String) -> void:
	match k:
		"shade": start_dialog([["Cozmo", U.pick(["Shade? ...Are you there?", "Shade, please. Say something.", "...Shade? Just a \"maybe don't\"?"]), "sad"],
			[null, U.pick(["No answer.", "Nothing. The dark doesn't even echo.", "Cozmo looks at the ground. There's nobody there."])]])
		"murk": start_dialog([["Cozmo", U.pick(["Murk? I'd even listen to your terrible advice right now.", "Murk? ...Bonk something? Anything?"]), "sad"], [null, "Silence."]])
		_: start_dialog([[null, U.pick(["There's no one to help. Cozmo is alone.", "Cozmo reaches for her shadow. There's nothing there."])]])

func _void_abduction() -> void:
	G.flags.taken = 1
	var p: Vector2 = P.pos
	var murk = G.flags.has("murk")
	var steps = [
		{"do": "wait", "t": 0.8},
		{"do": "call", "fn": func(): shake = 0.6; Snd.tone(70, Snd.now + 200, 1.4, "sawtooth", 0.12, 35)},
		{"do": "say", "lines": [[null, "The ground behind the ice rink goes dark. Not shadow-dark. Darker."], ["Murk", "...Shade. Is that you?"],
			["Shade", "No. That's not us. That's not OUR kind of shadow."]]},
		{"do": "spawn", "id": "shade", "k": "shade", "at": p + Vector2(18, 0), "face": "left"}]
	if murk: steps.append({"do": "spawn", "id": "murk", "k": "murk", "at": p + Vector2(-18, 0), "face": "right"})
	steps += [
		{"do": "spawn", "id": "umbra", "k": "umbra", "at": p + Vector2(0, -22)},
		{"do": "emote", "id": "cozmo", "text": "!", "t": 0.9},
		{"do": "wait", "t": 1.6},
		{"do": "face", "id": "cozmo", "dir": "up"},
		{"do": "say", "lines": [["Umbra", "SHADE. MURK."], ["Shade", "...You know our names?"],
			["Umbra", "I know every shadow's name. I am Umbra, Warden of the Void."],
			["Umbra", "Attaching yourselves to a human is forbidden. Shadow Law, article one."],
			["Murk", "Since WHEN?!"], ["Umbra", "Since always."], ["Shade", "We didn't attach. We just... stayed."],
			["Umbra", "And the human has seen too much. Talking shadows. Shadow swords. Shadows at restaurants."],
			["Umbra", "She knows we exist. That cannot be allowed."], ["Cozmo", "Wait. What are you going to—", "surprised"]]},
		{"do": "call", "fn": func(): hide_cozmo = true; shake = 0.5; Snd.sfx("warp")},
		{"do": "poof", "at": p}, {"do": "remove", "id": "umbra"},
		{"do": "say", "lines": [[null, "Umbra wraps its long arms around Cozmo and sinks into the ground, like a stone into black water."], [null, "And then they're gone."]]},
		{"do": "wait", "t": 1.0},
		{"do": "say", "lines": [["Shade", "COZMO!"], ["Murk", "No no no no. Where'd she go? WHERE'D SHE GO?"]]}]
	if murk: steps += [{"do": "move", "id": "murk", "to": p + Vector2(-80, 6), "speed": 110.0}, {"do": "say", "lines": [["Murk", "COZMO! ...She's not behind the boards!"]]}]
	steps += [{"do": "move", "id": "shade", "to": p + Vector2(80, -8), "speed": 110.0}, {"do": "say", "lines": [["Shade", "Cozmo! ...She's not by the rink either."]]}]
	if murk: steps.append({"do": "move", "id": "murk", "to": p + Vector2(-14, 2), "speed": 90.0})
	steps += [{"do": "move", "id": "shade", "to": p + Vector2(14, 0), "speed": 90.0},
		{"do": "say", "lines": [["Shade", "...The Void. He took her down to the Void."], ["Murk", "The VOID? Nobody comes back from the Void. Not even shadows."],
			["Shade", "Then we'll be the first."], ["Murk", "...Okay. Yeah. Okay. For Cozmo."], ["Shade", "For Cozmo."]]},
		{"do": "poof", "at": p + Vector2(14, 0)}, {"do": "remove", "id": "shade"}]
	if murk: steps += [{"do": "poof", "at": p + Vector2(-14, 2)}, {"do": "remove", "id": "murk"}]
	steps += [{"do": "say", "lines": [[null, "Two shadows dive into the ground after her."]]},
		{"do": "fade", "speed": 1.0, "fn": func():
			G.flags.alone = 1
			if G.flags.has("murk"): G.flags.erase("murk"); G.flags.had_murk = 1
			go_area(10)}]
	cs_start(steps)

func _void_intro() -> void:
	G.flags.void_intro = 1
	cs_start([{"do": "wait", "t": 1.2},
		{"do": "say", "lines": [[null, "..."], [null, "Darkness. Not night-darkness. The other kind."], ["Cozmo", "...Hello?", "sad"],
			[null, "Her voice doesn't echo. There's nothing for it to bounce off."], ["Cozmo", "Shade? Murk?", "sad"],
			[null, "Cozmo looks down. For the first time in her life, she doesn't have a shadow."],
			[null, "Somewhere far away, a deep voice: \"Stay, human. It is quiet here. In time, you will forget.\""],
			["Cozmo", "...Okay. Deep breaths. Just like the first time.", "sad"],
			["Cozmo", "Except this time there's nobody to tell me to calm down.", "sad"],
			[null, "(Cozmo is alone. Find a way through the Void.)"]]}])

func _reunion_scene() -> void:
	G.flags.gone_reunion = 1
	var p: Vector2 = P.pos
	var murk = G.flags.has("had_murk")
	if murk: G.flags.murk = 1; G.flags.erase("had_murk")   # Murk is back (he stays hidden until the scene shows him)
	var steps = [{"do": "face", "id": "cozmo", "dir": "down"}, {"do": "wait", "t": 0.6},
		{"do": "say", "lines": [[null, "Cozmo sits down on the edge of a floating stone. The dark goes on forever in every direction."],
			["Cozmo", "Maybe it's right. Maybe it's quiet here. Maybe I'll just... forget.", "sad"]]},
		{"do": "wait", "t": 1.6},
		{"do": "say", "lines": [["A voice", "Psst."], ["Cozmo", "...", "surprised"], ["A voice", "Down here."]]},
		{"do": "poof", "at": p + Vector2(17, 0)}, {"do": "spawn", "id": "shade", "k": "shade", "at": p + Vector2(17, 0), "face": "left"}]
	if murk: steps += [{"do": "poof", "at": p + Vector2(-17, 0)}, {"do": "spawn", "id": "murk", "k": "murk", "at": p + Vector2(-17, 0), "face": "right"}]
	var lines = [["Shade", "Down. Here. On the ground. Shaped exactly like you."], ["Cozmo", "SHADE!", "happy"]]
	if murk: lines += [["Murk", "And MURK! Don't forget Murk! Murk did most of the finding!"], ["Shade", "Murk got lost four times."], ["Murk", "STRATEGICALLY lost."]]
	lines += [["Cozmo", "You came. You actually came all the way down here.", "happy"], ["Shade", "Of course we came. You're our person."]]
	if murk: lines += [["Murk", "Shadow Law, article one: shut up, Umbra. We wrote that one ourselves."], ["Cozmo", "...I missed you both. Even you, Murk.", "happy"],
		["Murk", "EVEN me? I'm the best one!"]]
	lines += [["Shade", "Umbra's guarding the way out. We'll get past it. Together, this time."], ["Cozmo", "Together.", "happy"]]
	steps += [{"do": "say", "lines": lines},
		{"do": "call", "fn": func(): G.flags.erase("alone")},
		{"do": "poof", "at": p + Vector2(17, 0)}, {"do": "remove", "id": "shade"}]
	if murk: steps += [{"do": "poof", "at": p + Vector2(-17, 0)}, {"do": "remove", "id": "murk"}]
	steps += [{"do": "say", "lines": [[null, "Shade and Murk slide back down to Cozmo's feet. She has a shadow again. Two, actually."]]}]
	cs_start(steps)

# ---------------------------------------------------------------- Shadow City and Umbra's Spire
func _spire_guard() -> void:
	var f: Dictionary = G.flags
	if f.has("gone_spire_door"):
		start_dialog([["The Spire Guard", U.pick(["Go on up. Umbra is on the top floor.", "...It was a good laugh. I'll remember it for another thousand years."])]]); return
	if not f.has("shadow_old"):
		start_dialog([["The Spire Guard", "HALT. Only those who know the password may enter the Spire."], ["Cozmo", "What's the password?", "neutral"],
			["The Spire Guard", "If I told you, it would not be a password."]]); return
	start_dialog([["The Spire Guard", "HALT. Password."]], func(sel):
		if sel != 2:
			Snd.sfx("bad")
			start_dialog([["Cozmo", ["\"Shadow Law\"?", "\"4:47\"?", "", "\"Please?\""][sel], "neutral"], ["The Spire Guard", "WRONG."]]); return
		f.gone_spire_door = 1
		start_dialog([[null, "Cozmo tries to laugh. It comes out small and wobbly."], ["Cozmo", "Ha... ha.", "sad"],
			[null, "Then she remembers Murk eating Shade's plate of nothing at the restaurant. And the moustache. And Shade saying \"I'll stand.\""],
			[null, "And she laughs. Properly. Out loud. It rings through every street of Shadow City."],
			[null, "All over the city, shadows stop and look up."], ["The Spire Guard", "..."],
			["The Spire Guard", "...That's the one. Nobody has said it in a thousand years."], ["The Spire Guard", "Go on up, human. Umbra is on the top floor."]])
		Snd.sfx("spare"), ["Shadow Law", "4:47", "*laugh*", "Please?"])

func _mirror_scene() -> void:
	G.flags.gone_mirror = 1
	cs_start([{"do": "face", "id": "cozmo", "dir": "left"}, {"do": "wait", "t": 0.6},
		{"do": "say", "lines": [[null, "The walls are covered in mirrors. In every one of them, Cozmo stands on her own."],
			[null, "No shadow at her feet. Nobody on her left. Nobody on her right."],
			["Cozmo", "...I never noticed how much room they took up. Shade on one side. Murk on the other.", "sad"],
			[null, "In the glass, she remembers Shade trying to dance, always a quarter of a beat late."],
			[null, "Murk lifting her up with one hand, just to show off."],
			[null, "The three of them at the restaurant, with a plate of nothing."],
			["Cozmo", "I'm getting out of here. And then I'm going to find them.", "neutral"],
			[null, "In the mirror, the girl without a shadow nods back."]]}])

func _whispers_scene() -> void:
	G.flags.gone_whispers = 1
	cs_start([{"do": "wait", "t": 0.4},
		{"do": "say", "lines": [["Umbra", "(Why climb, human?)"], ["Umbra", "(Nobody is waiting at the top. Nobody is waiting for you anywhere.)"],
			["Cozmo", "...", "sad"], ["Umbra", "(Your shadows have forgotten you already. That is what shadows do.)"],
			["Cozmo", "Then I'll wait for myself.", "angry"], ["Umbra", "(...)"]]}])

## The top floor: Umbra, alone with Cozmo. Then, just in time, her shadows.
func _summit_scene() -> void:
	G.flags.gone_summit = 1
	var p: Vector2 = Vector2(152, 140)
	var murk = G.flags.has("had_murk")
	if murk: G.flags.murk = 1; G.flags.erase("had_murk")   # Murk is back (hidden until the scene shows him)
	var steps = [{"do": "move", "id": "cozmo", "to": p, "speed": 40.0}, {"do": "face", "id": "cozmo", "dir": "up"},
		{"do": "say", "lines": [["Umbra", "You climbed all the way up. Alone."], ["Cozmo", "Let me go home.", "angry"],
			["Umbra", "Home? You have no shadow. Up there, a person without a shadow is... nobody."],
			["Umbra", "Stay. Down here, nobody leaves anybody. Because nobody has anybody."],
			["Cozmo", "...That's not the same as not being lonely.", "sad"],
			["Umbra", "Then who would come for you? No shadow leaves the dark for a human. Not ever."]]},
		{"do": "wait", "t": 1.6},
		{"do": "say", "lines": [["A voice", "Psst."], ["Cozmo", "...", "surprised"], ["A voice", "Down here."]]},
		{"do": "poof", "at": p + Vector2(17, 0)}, {"do": "spawn", "id": "shade", "k": "shade", "at": p + Vector2(17, 0), "face": "left"}]
	if murk: steps += [{"do": "poof", "at": p + Vector2(-17, 0)}, {"do": "spawn", "id": "murk", "k": "murk", "at": p + Vector2(-17, 0), "face": "right"}]
	var lines = [["Shade", "Down. Here. On the floor. Shaped exactly like you."], ["Cozmo", "SHADE!", "happy"]]
	if murk: lines += [["Murk", "And MURK! Don't forget Murk!"], ["Murk", "We followed you through the whole city. You left footprints. Gross. Useful, though."]]
	lines += [["Shade", "We heard you laugh. The whole Void heard you laugh."], ["Cozmo", "You came. You actually came all the way down here.", "happy"],
		["Shade", "Of course we came. You're our person."], ["Umbra", "...Impossible."]]
	if murk: lines += [["Murk", "Shadow Law, article one: get lost, Umbra. We wrote that one ourselves."]]
	lines += [["Shade", "Let her go. Or we'll make you."], ["Cozmo", "Together, this time.", "happy"]]
	steps += [{"do": "say", "lines": lines},
		{"do": "call", "fn": func(): G.flags.erase("alone")},
		{"do": "poof", "at": p + Vector2(17, 0)}, {"do": "remove", "id": "shade"}]
	if murk: steps += [{"do": "poof", "at": p + Vector2(-17, 0)}, {"do": "remove", "id": "murk"}]
	steps += [{"do": "say", "lines": [[null, "Shade and Murk slide back down to Cozmo's feet. She has a shadow again. Two, actually."]]},
		{"do": "call", "fn": func(): G.flags["b_umbra"] = 1; _start_boss_intro("umbra")}]
	cs_start(steps)

# ---------------------------------------------------------------- Inspector Klipp, who keeps coming back
const KLIPP_AREAS := [3, 7, 8, 4]   # centre, Gröna Dalen, Gamla Bålsta, Kalmarsand (the last meeting is always in Draget)

func _klipp_may_visit() -> bool:
	if A.get("klipp_done", false) or not KLIPP_AREAS.has(G.area): return false
	if G.flags.get("klipp_n", 0) >= 4 or G.flags.has("gone_klipp"): return false
	if chase_t > 0 or banner != null or not G.flags.has("enter%d" % G.area): return false
	var b = _boss_here()
	if b and b.pos.distance_to(P.pos) < 140: return false
	if A.has("exit") and P.pos.distance_to(A.exit.pos) < 60: return false
	return true

func _klipp_encounter(final: bool) -> void:
	var n: int = G.flags.get("klipp_n", 0)
	var lv: int = 4 if final else mini(n, 3)
	var K: Dictionary = Data.KLIPP[lv]
	var side = -1.0 if P.pos.x - cam.x > 160 else 1.0
	var from = Vector2(cam.x - 20 if side < 0 else cam.x + 340, P.pos.y)
	var to = P.pos + Vector2(side * 24, 0)
	var intro: Array = K.intro.duplicate()
	if final and n == 0:   # never met him before: he introduces himself first
		intro = [["Inspector Klipp", "HALT! Inspector Klipp, Chief Ticket Inspector to His Majesty King Pendel!"], ["Inspector Klipp", "I've been waiting for you outside this supermarket for HOURS."]] + intro
	cs_start([
		{"do": "sfx", "k": "whistle"}, {"do": "call", "fn": func(): shake = 0.2},
		{"do": "emote", "id": "cozmo", "text": "!", "t": 0.7},
		{"do": "music", "k": "suspense"},
		{"do": "spawn", "id": "klipp", "k": "klipp", "at": from},
		{"do": "move", "id": "klipp", "to": to, "speed": 130.0},
		{"do": "face", "id": "cozmo", "dir": "right" if side > 0 else "left"},
		{"do": "say", "lines": intro},
		{"do": "call", "fn": func(): _klipp_battle(lv, final, side)}])

func _klipp_battle(lv: int, final: bool, side: float) -> void:
	var K: Dictionary = Data.KLIPP[lv]
	CS = null
	Snd.sfx("enc"); shake = 0.3
	fade_to(func(): start_battle(["boss:klipp"], {"boss": true, "boss_key": "klipp", "hp": K.hp, "atk": K.atk, "pats": K.pats, "money": K.money, "on_end": func(res):
		state = "map"; dialog_music = null; Snd.play(A.music)
		var first_fight = not G.flags.has("shade_sword")
		if final: G.flags.gone_klipp = 1; G.flags.gone_klipp_final = 1; G.flags.klipp_n = 5
		else: G.flags.klipp_n = G.flags.get("klipp_n", 0) + 1
		var away = Vector2(cam.x - 30 if side < 0 else cam.x + 350, P.pos.y)
		cs_start([{"do": "say", "lines": K.get(res, K.beaten)},
			{"do": "move", "id": "klipp", "to": away, "speed": 45.0 if final else 140.0},
			{"do": "remove", "id": "klipp"},
			{"do": "call", "fn": func(): if first_fight: _shade_after_battle(false)}])}), 3.0)

# ================================================================ overworld drawing
func _hero_sprite(dir: String, frame: int) -> Dictionary:
	var c: Dictionary = Art.cozmo; var f = frame % 4
	match dir:
		"up": return c.backW if f == 1 else (c.backW2 if f == 3 else c.back)
		"left": return c.sideWL if f % 2 else c.sideL
		"right": return c.sideW if f % 2 else c.side
	return c.walk if f == 1 else (c.walk2 if f == 3 else c.spr)

var poof = []    # little puffs when Cozmo turns into a loaf and back

func _toggle_loaf() -> void:
	G.loaf = not G.get("loaf", false)
	if G.loaf and not G.flags.has("shade_loaf"):
		G.flags.shade_loaf = 1
		start_dialog([["Shade", "...You're a loaf now.", "surprised"], ["Shade", "I'm still shaped like you, by the way. Shadows don't do bread.", "smug"], ["Cozmo", "Want a crumb?", "happy"], ["Shade", "I can't eat. But thank you.", "happy"]]
			+ ([["Murk", "A LOAF. This is the best day of my life."], ["Murk", "Can I have the crusts? Shade never eats the crusts."], ["Shade", "I can't eat ANYTHING."], ["Murk", "More for me."]] if G.flags.has("murk") else []))
	elif G.flags.has("murk") and randf() < 0.5:
		start_dialog([["Murk", U.pick(["Loaf mode! Bonk things with your crust!", "Bread is just a sword you can eat. Think about it.",
			"You've never looked more powerful.", "Hehe. Toast-ready."] if G.loaf else ["Aww. I liked the bread.", "Back to normal? Boring. But fine."])]])
	Snd.sfx("warp"); shake = 0.15
	for i in 14:
		var a = randf() * TAU
		poof.append({"p": P.pos + Vector2(0, -10), "v": Vector2(cos(a), sin(a)) * randf_range(20, 45), "t": 0.0})
	banner = {"text": "LOAF MODE!" if G.loaf else "Cozmo again", "t": 1.2}

func _draw_loaf(pos: Vector2) -> void:
	var L: Dictionary = Art.loaf
	var frame = int(P.anim * 8) % 4 if P.moving else 0
	var s: Dictionary
	if P.dance > 0:
		s = L.happy
		var hop = -absf(sin(t * 10)) * 6
		shadow_at(pos.x, pos.y, 12); blit(s, pos.x - s.w / 2, pos.y - s.h + hop); return
	match _dir_of(P.face):
		"up": s = L.backW if frame == 1 else (L.backW2 if frame == 3 else L.back)
		"left": s = L.sideWL if frame % 2 else L.sideL
		"right": s = L.sideW if frame % 2 else L.side
		_: s = L.walk if frame == 1 else (L.walk2 if frame == 3 else L.spr)
	var squish = 1.0 + (0.06 * sin(P.anim * 25) if P.moving else 0.03 * sin(t * 2))
	var bob = -absf(sin(P.anim * 12)) * 1.5 if P.moving else 0.0
	shadow_at(pos.x, pos.y, 12)
	draw_texture_rect(s.tex, Rect2(pos.x - s.w * squish / 2, pos.y - s.h / squish + bob, s.w * squish, s.h / squish), false)

func _draw_poof() -> void:
	for p in poof:
		var a = clampf(1.0 - p.t * 2.0, 0, 1)
		if p.has("leaf"):
			var lc: Color = p.leaf; lc.a = a
			var q = p.p + p.v * p.t + Vector2(sin(p.t * 9.0 + p.v.x) * 3.0, p.t * p.t * 40.0)
			draw_rect(Rect2(q.x, q.y, 2, 1), lc)
		else: draw_circle(p.p + p.v * p.t, 2.5 + p.t * 6, Color(1, 0.95, 0.85, a * 0.8))

## Shade tries to dance along with Cozmo. It's always a quarter of a beat late, and its breakdance goes badly.
func _draw_shade_dance(pos: Vector2) -> void:
	shade_up = 1.0; shade_lean = 0.0; shade_horn = 0.0
	var S: Dictionary = Art.shade
	var base = pos + Vector2(18, -1)
	var k: float = P.get("d2t", t) - 0.25          # lagging behind
	var col = Color(1, 1, 1, 0.85)
	var rot = 0.0; var hop = 0.0; var sp: Dictionary = S.spr; var text = ""
	if P.get("dance2", 0.0) > 0 and G.get("loaf", false):
		var ph = fmod(maxf(k, 0.0), 3.6)
		if ph < 0.6: hop = -absf(sin(k * 15)) * 3
		elif ph < 1.8: rot = (ph - 0.6) * TAU * 1.2               # tries a windmill... too slowly
		elif ph < 2.4: rot = PI * 0.5 + sin(k * 30) * 0.15; text = "whoa-"   # wobbling on its head
		else: rot = PI * 0.5; text = "...ow"                         # fell over
	elif P.get("dance2", 0.0) > 0:
		var beat = int(maxf(k, 0.0) / 0.2); var f = fmod(maxf(k, 0.0), 0.2) / 0.2
		hop = -sin(f * PI) * (6.0 if beat % 4 == 0 else 3.0)
		rot = [0.0, 0.22, 0.0, -0.22][beat % 4] * sin(f * PI)        # kicks the wrong way round
		sp = S.side if beat % 2 else S.sideL
	else:
		hop = -absf(sin(t * 5.0 - 1.2)) * 4; sp = S.side if int(t * 2) % 2 else S.sideL
	var c = base + Vector2(0, -sp.h / 2 + hop)
	draw_set_transform((c - cam).round(), rot, Vector2(1, 1))
	draw_texture_rect(sp.tex, Rect2(-sp.w / 2, -sp.h / 2, sp.w, sp.h), false, col)
	draw_set_transform((-cam).round())
	if text != "": txt(text, base.x + 4, base.y - 22, "#c8a8ff", 6, "center")
	if G.flags.has("murk"): _draw_murk_dance(pos)

## Murk dances on Cozmo's other side: exactly on beat, way too confident, and nails the breakdance Shade fails.
func _draw_murk_dance(pos: Vector2) -> void:
	murk_up = 1.0
	var M: Dictionary = Art.murk
	var base = pos + Vector2(-18, -1)
	var k: float = P.get("d2t", t)
	var rot = 0.0; var hop = 0.0; var sp: Dictionary = M.spr; var text = ""
	if P.get("dance2", 0.0) > 0 and G.get("loaf", false):
		var ph = fmod(k, 3.6)
		if ph < 0.6: hop = -absf(sin(k * 15)) * 5
		elif ph < 1.8: rot = -(ph - 0.6) * TAU * 2.0                 # a perfect windmill
		elif ph < 3.0: rot = PI; sp = M.spr; text = "easy."           # a flawless headspin...
		else: rot = PI * 0.15; text = "*bows*"
		if ph >= 1.8 and ph < 3.0:
			draw_set_transform((base + Vector2(0, -sp.h / 2) - cam).round(), PI, Vector2(0.45 + 0.55 * absf(cos(k * 14.0)), 1))
			draw_texture_rect(sp.tex, Rect2(-sp.w / 2, -sp.h / 2, sp.w, sp.h), false, Color(1, 1, 1, 0.9))
			draw_set_transform((-cam).round())
			txt(text, base.x, base.y - 30, "#ff8a3a", 6, "center")
			return
	elif P.get("dance2", 0.0) > 0:
		var beat = int(k / 0.2); var f = fmod(k, 0.2) / 0.2
		hop = -sin(f * PI) * (9.0 if beat % 4 == 0 else 5.0)          # higher, right on the beat
		rot = [0.0, -0.3, 0.0, 0.3][beat % 4] * sin(f * PI)
		sp = M.sideL if beat % 2 else M.side
		if beat % 4 == 0 and f < 0.3:
			for i in 4: draw_rect(Rect2(base.x - 6 + i * 4, base.y - 1, 1.5, 1), Color(1.0, 0.55, 0.2, 0.8 - f * 2))   # sparks
		if beat % 8 == 4: text = "watch this"
	else:
		hop = -absf(sin(t * 5.0)) * 5; sp = M.sideL if int(t * 2) % 2 else M.side
	draw_set_transform((base + Vector2(0, -sp.h / 2 + hop) - cam).round(), rot, Vector2(1, 1))
	draw_texture_rect(sp.tex, Rect2(-sp.w / 2, -sp.h / 2, sp.w, sp.h), false, Color(1, 1, 1, 0.9))
	draw_set_transform((-cam).round())
	if text != "": txt(text, base.x, base.y - 30, "#ff8a3a", 6, "center")

## Draws a sprite centred at a world point, rotated and scaled (camera aware).
func _spr_world(sp: Dictionary, c: Vector2, rot: float, sc: Vector2) -> void:
	draw_set_transform((c - cam).round(), rot, sc)
	draw_texture_rect(sp.tex, Rect2(-sp.w / 2, -sp.h / 2, sp.w, sp.h), false)
	draw_set_transform((-cam).round())

func _draw_jumpstyle(pos: Vector2) -> void:
	var c: Dictionary = Art.cozmo; var k: float = P.d2t
	var beat = int(k / 0.2); var f = fmod(k, 0.2) / 0.2
	var hop = -sin(f * PI) * (7.0 if beat % 4 == 0 else 3.5)
	# jumpstyle: hop on every beat, alternate kicks left/right, a big jump every 4th beat
	var moves = [c.battle_happy, c.danceL, c.battle_happy, c.danceR]
	var s: Dictionary = moves[beat % moves.size()]
	var kick = [0.0, -0.22, 0.0, 0.22][beat % 4] * sin(f * PI)
	var shift = [0.0, -2.0, 0.0, 2.0][beat % 4] * sin(f * PI)
	shadow_at(pos.x, pos.y, 10 - absf(hop))
	_spr_world(s, pos + Vector2(shift, -s.h / 2 + hop), kick, Vector2(1, 1))
	if beat % 4 == 0 and f < 0.4:
		for i in 4: R(Color(1, 1, 1, 0.6 - f), pos.x - 9 + i * 6, pos.y - 1, 2, 1)

func _draw_loaf_breakdance(pos: Vector2) -> void:
	var L: Dictionary = Art.loaf; var k: float = P.d2t
	var ph = fmod(k, 3.6)
	var cen = pos + Vector2(0, -L.spr.h / 2)
	shadow_at(pos.x, pos.y, 12)
	if ph < 0.6:      # bounce to the beat
		_spr_world(L.happy, cen + Vector2(0, -absf(sin(k * 15)) * 4), 0, Vector2(1, 1))
	elif ph < 1.8:    # windmill spin on the ground
		var a = (ph - 0.6) * TAU * 2.0
		_spr_world(L.happy, cen + Vector2(0, 3), a, Vector2(1, 1))
		for i in 3:
			var aa = a - 0.4 - i * 0.3
			draw_line(cen + Vector2(cos(aa), sin(aa)) * 11, cen + Vector2(cos(aa), sin(aa)) * 15, Color(1, 1, 1, 0.5 - i * 0.15), 0.5)
	elif ph < 3.0:    # headspin, upside down
		_spr_world(L.happy, cen + Vector2(0, -2), PI, Vector2(0.45 + 0.55 * absf(cos(k * 14.0)), 1))
		for i in 6:
			var aa = k * 9 + i * TAU / 6
			R(Color(1, 1, 1, 0.6), pos.x + cos(aa) * 10, pos.y - 1 + sin(aa) * 1.5, 1, 0.5)
	else:             # freeze
		_spr_world(L.spr, cen + Vector2(2, 2), deg_to_rad(80), Vector2(1, 1))
		txt("FREEZE!", pos.x, pos.y - 30, "#ffd23f", 6, "center")

# ---------------------------------------------------------------- Shade, the living shadow / conscience
var shade_up = 0.0   # 0 = lying on the ground, 1 = standing next to Cozmo
var shade_lean = 0.0 # 1 = leaning its head against Cozmo's (after 13 s still)
var shade_horn = 0.0 # 1 = hiding behind Cozmo and peeking out from her back (after 23 s still)

func _shade_lines() -> Array:
	var f: Dictionary = G.flags; var i: int = G.area
	var hints = []
	match i:
		0:
			if not f.has("lotta"): hints.append("Lotta across the street looks like she wants to say hi.")
			if f.get("riddle", 0) < 4: hints.append("Rut's riddles... think simple. Clocks. Footsteps. Trains.")
			hints.append("The station is east of here. Follow the road.")
		1: hints.append("The portal is by the platform. Talk to the conductor first, it's polite.")
		2: hints.append("Not every monster wants to fight. Try DO. Then SPARE when its name turns yellow.")
		3:
			if not G.flags.has("gone_rondell48"): hints.append("That roundabout... maybe indicate BEFORE you take the exit?")
			hints.append("Kjell's kiosk sells buns. Buns solve most things.")
		4:
			if not G.flags.has("gone_stormas"): hints.append("A hungry gull is an angry gull. Feed it. Twice.")
		5: hints.append("He's lonely, not evil. Do every kind thing you can think of.")
		6: hints.append("Wilma sells food. Meatballs heal a lot.")
		16:
			if not G.flags.has("gone_umbra"): hints.append("Tell Umbra about us. Then hold our hands.")
			hints.append("Let's go home.")
		7:
			if not G.flags.has("gone_ismaskin"): hints.append("The Ice Machine wants someone on its ice. Skate first. THEN cheer.")
			hints.append("The portal is somewhere to the north.")
		8:
			if not G.flags.has("gone_cinema"): hints.append("Bio Borgen is in the west. Old Olle said there's a film about the station.")
			hints.append("Bengt's konditori has semlor. In November. Don't question it.")
		9:
			if not G.flags.has("gone_klipp"): hints.append("I've got a feeling Klipp is waiting for us by the big supermarket.")
			hints.append("The portal to the tower is near the supermarket.")
	if G.flags.get("klipp_n", 0) > 0 and not G.flags.has("gone_klipp"):
		hints.append("If Klipp comes back: ask about his day before you offer him fika.")
	var musings = [["I go where you go. Even into the purple places.", "neutral"], ["You're doing fine. Mostly.", "smug"],
		["Fun fact: I'm darkest when you're closest to the light.", "happy"], ["I keep score, you know. Spared: %d. Defeated: %d." % [G.spared, G.killed], "smug"],
		["Is it just me, or is it always 4:47? ...It's always 4:47.", "worried"]]
	if G.killed > G.spared: musings.append(["We've hurt more than we've spared. I'm not angry. Just... a bit grey.", "sad"])
	elif G.spared > 0: musings.append(["Every monster you spare, I feel a little lighter. Weird for a shadow.", "happy"])
	var out = []
	if not hints.is_empty(): out.append(["Shade", U.pick(hints), "neutral"])
	var m = U.pick(musings)
	out.append(["Shade", m[0], m[1]])
	return out

## Shade chiming in on conversations. Lines in (brackets) are whispered so only Cozmo hears; some people and animals notice Shade anyway.
const SHADE_CHIMES := {
	"neighbour": [["Shade", "(She gave us a bun. I like her.)"], ["Cozmo", "(Shh!)", "smug"]],
	"jogger": [["Shade", "(He's run zero metres in three hours. I respect it.)"]],
	"mailman": [["Shade", "Any post for shadows?"], ["Postman Per", "...Did your shadow just talk?"], ["Cozmo", "No.", "smug"], ["Shade", "No."], ["Postman Per", "Right. Long shift."]],
	"hedgehog": [["Hedgehog Henrik", "*snuffle* Your shadow has eyes."], ["Shade", "Your hat is a traffic cone."], ["Hedgehog Henrik", "...Touché."]],
	"crow": [["Professor Crow", "A talking shadow! Splendid. A second student."], ["Shade", "I'm only auditing."], ["Professor Crow", "Then you'll get no credits. Caw."]],
	"cat": [["Rex (a cat)", "WOOF! ...The dark thing moves."], ["Shade", "Hello, good dog."], ["Rex (a cat)", "FINALLY. Someone who understands."]],
	"moose": [["Shade", "You're hiding behind a sign that's thinner than you."], ["Mini-Moose", "And you're hiding behind a child."], ["Shade", "...Fair."]],
	"duck": [["Shade", "Kvack."], ["The Duck", "..."], ["The Duck", "*slow, respectful nod*"]],
	"riddler": [["Shade", "(Psst. I know the answers. I'm not telling. That's what a conscience is for.)"]],
	"kond": [["Shade", "(Ask him if shadows need a ticket.)"], ["Cozmo", "Um. Do shadows need a ticket?", "neutral"], ["Conductor", "Only if they take up a seat."], ["Shade", "(I'll stand.)"]],
	"hare": [["Harold Hare", "Ooh. Your shadow is staring at me."], ["Shade", "I'm not staring. I'm shadowing."], ["Harold Hare", "Is that a hare joke? I love it."]],
	"hans": [["Shade", "(If he builds one more roundabout, I'm moving in with a different person.)"]],
	"ingvar": [["Shade", "Shadows don't get cold."], ["Ice-Swim Ingvar", "Lucky! Want to come in anyway?"], ["Shade", "No."]],
	"goran": [["Coach Göran", "Your shadow has terrible posture."], ["Shade", "I'm lying on the ground."], ["Coach Göran", "EXCUSES!"]],
	"olle": [["Old Olle", "Is your shadow talking? In my day shadows kept quiet."], ["Shade", "Sorry, sir."], ["Old Olle", "...Polite, though. I'll allow it."]],
	"bengt": [["Shade", "(It smells wonderful in here. I think. I don't have a nose.)"]],
	"tina": [["Shade", "We'll be gentle with your trolleys."], ["Trolley Tina", "Thank you, shadow. Nobody's ever been gentle with them."]],
}

const MURK_CHIMES := {
	"neighbour": [["Murk", "(Ask her for another bun. Ask for TEN buns.)"], ["Shade", "(Don't.)"]],
	"jogger": [["Murk", "(Trip him. Just a little. For science.)"], ["Shade", "(ABSOLUTELY not.)"], ["Cozmo", "(I wasn't going to!)", "surprised"]],
	"mailman": [["Murk", "(Read the bill. Rip it up. Freedom.)"], ["Shade", "(It's not even our bill.)"]],
	"hedgehog": [["Murk", "Nice cone. I'm stealing it."], ["Hedgehog Henrik", "*snuffle* Over my prickles."], ["Murk", "...respect."]],
	"crow": [["Murk", "Got a question, Professor. Can shadows fail a class?"], ["Professor Crow", "You just did. Caw."]],
	"cat": [["Murk", "Hey Rex. Wanna knock something off a table? Together?"], ["Rex (a cat)", "...WOOF. (yes)"], ["Shade", "Please don't recruit the cat."]],
	"moose": [["Murk", "BOO."], ["Mini-Moose", "AAAH! ...I mean. I saw you coming. Hiding."]],
	"duck": [["Murk", "KVACK."], ["The Duck", "*hisses*"], ["Murk", "Okay okay! You win, bird."]],
	"riddler": [["Murk", "(Just say 'a clock'. It's always a clock.)"], ["Shade", "(It is NOT always a clock.)"]],
	"kond": [["Murk", "(Fun idea: punch HIS ticket.)"], ["Shade", "(That's not even a joke, that's just rude.)"]],
	"hare": [["Murk", "Hey bunny."], ["Harold Hare", "HARE. Hare!"], ["Murk", "Hehe. I know."]],
	"hans": [["Murk", "(Imagine if we bonked a roundabout. Just one.)"], ["Shade", "(He'd build two more.)"]],
	"ingvar": [["Murk", "(Push him in. He LIKES the water.)"], ["Shade", "(He's already IN the water.)"]],
	"kjell": [["Murk", "(Five-finger discount?)"], ["Shade", "(We are paying for the buns.)"]],
	"wilma": [["Murk", "(Ask if dessert is free. It's always free if you ask nicely. Or loudly.)"], ["Shade", "(It is not free.)"]],
	"bengt": [["Murk", "(Lick every bun. Then they're ours.)"], ["Shade", "(That is DISGUSTING.)"]],
	"kim": [["Murk", "Hey Kim. Can I scan Shade? I want to know what he costs."], ["Cashier Kim", "...He comes up as \"discount item\"."], ["Shade", "Excuse me?!"]],
	"klipp": [["Murk", "Nice fake moustache, Klippy."], ["Inspector Klipp", "It's REAL. It's real and it's mine."], ["Murk", "It's sliding off."]],
	"goran": [["Murk", "Coach! Teach me the slapshot. I've got a puck to slap."], ["Coach Göran", "FWEEET! No slapping living pucks!"]],
}

func _murk_chime(k: String) -> void:
	if not G.flags.has("murk") or D == null or D.choices != null or not MURK_CHIMES.has(k): return
	var first = not G.flags.has("mchime_" + k)
	if randf() > (0.6 if first else 0.2): return
	G.flags["mchime_" + k] = 1
	D.lines = D.lines.duplicate() + MURK_CHIMES[k]
	for l in MURK_CHIMES[k]: Vox.prefetch(l[0], l[1])

func _shade_chime(k: String) -> void:
	if D == null or D.choices != null or not SHADE_CHIMES.has(k): return
	var first = not G.flags.has("chime_" + k)
	if not first and randf() > 0.25: return
	G.flags["chime_" + k] = 1
	D.lines = D.lines.duplicate() + SHADE_CHIMES[k]
	for l in SHADE_CHIMES[k]: Vox.prefetch(l[0], l[1])

func _talk_shade() -> void:
	var n: int = G.flags.get("shade_talks", 0); G.flags.shade_talks = n + 1
	var lines = _shade_lines()
	# Cozmo gets used to her talking shadow little by little
	if n == 0: lines = [["Cozmo", "(Okay. Talking to my shadow. On purpose. Normal.)", "sad"], ["Cozmo", "...Shade? You there?", "surprised"], ["Shade", "Always.", "happy"]] + lines
	elif n == 1: lines = [["Cozmo", "Shade? It's still a bit weird. But hi.", "neutral"]] + lines
	elif n == 2: lines = [["Cozmo", "Hey Shade. Any advice?", "happy"]] + lines
	start_dialog(lines)

const MURK_INTRO := [
	["???", "Hehe. Nice swing."], ["Cozmo", "Who said that?! Shade, was that you?", "surprised"], ["Shade", "...No. Oh no."],
	[null, "A second shadow peels itself off the ground on Cozmo's other side. Its eyes glow like embers."],
	["Murk", "Name's Murk. The OTHER shadow. Every light makes two, you know."],
	["Murk", "Shade gets the conscience job. I get the fun job."], ["Cozmo", "Which is...?", "neutral"],
	["Murk", "Telling you to just bonk the monsters. Bonk them into pixels. Saves SO much time."],
	["Shade", "Don't listen to him."], ["Murk", "Don't listen to the guy who says sorry to doors."],
	["Shade", "That door had feelings."], ["Murk", "Anyway. I've got your back, Cozmo. Literally. I'm behind you."],
	["Murk", "(Press 6 if you want an opinion. Mine's better.)"]]

func _shade_after_battle(killed: bool) -> void:
	var f: Dictionary = G.flags
	if f.has("alone"):
		start_dialog([[null, U.pick(["Nobody says \"nicely done\". Nobody says anything.", "Cozmo looks down, out of habit. There's nobody there to high-five."])]]); return
	if not f.has("shade_sword"):   # the first fight: Cozmo finds out who her sword was, and meets Murk
		f.shade_sword = 1; f.shade_k = 1; f.shade_s = 1; f.murk = 1
		start_dialog([[null, "The sword in Cozmo's hand melts back into a shadow and slides down to her feet."],
			["Cozmo", "Wait. Shade? That was YOU?", "surprised"], ["Shade", "Somebody had to be pointy."],
			["Cozmo", "But I thought you didn't want to fight.", "sad"],
			["Shade", "I don't. But I want you getting hurt even less."],
			["Shade", "And a sword only does what the hand tells it to."],
			["Shade", "So I'll be your edge. You be the one who decides when not to use it."],
			["Cozmo", "...Deal.", "happy"]] + ([["Shade", "(Also, for the record: I'd have preferred DO.)"]] if killed else []) + MURK_INTRO)
		return
	var lines = []
	if killed:
		if not f.has("shade_k") or randf() < 0.5:
			f.shade_k = 1
			lines += [["Shade", U.pick(["...Did you have to?", "It just wanted to be heard. Now it's pixels.", "I felt that one. Shadows feel everything."])], ["Cozmo", "...", "sad"]]
		if f.has("murk") and randf() < 0.6:
			lines += [["Murk", U.pick(["HA! Pixels everywhere. Proud of you, kid.", "Clean hit. Ten out of ten. Shade's giving it a two.", "See? Problem solved. Problems love being solved."])]]
			if randf() < 0.5: lines += [["Shade", U.pick(["Please stop cheering.", "We are not keeping score, Murk."])], ["Murk", U.pick(["I am. Cozmo one, monsters zero.", "Someone's grumpy. Is it because you're see-through?"])]]
	else:
		if not f.has("shade_s") or randf() < 0.35:
			f.shade_s = 1
			lines += [["Shade", U.pick(["Nicely done. Nobody got hurt.", "See? Kindness works. Usually.", "That's my Cozmo."])], ["Cozmo", "Thanks, Shade.", "happy"]]
		if f.has("murk") and randf() < 0.5:
			lines += [["Murk", U.pick(["Booo. You could've bonked it.", "You SPARED it? It looked at you funny!", "Fine. Nice. Whatever. I'm still proud of you, ugh."])]]
			if randf() < 0.5: lines += [["Shade", U.pick(["Kindness: 1. Murk: 0.", "Ignore him. He's mostly elbows."])], ["Murk", U.pick(["I don't even HAVE elbows.", "Says the shadow who cries at sunsets."])]]
	if not lines.is_empty(): start_dialog(lines)

## Key 7: Murk offers his own blade. After this, Cozmo fights with Shade's sword AND Murk's knife.
func _talk_knife() -> void:
	if not G.flags.has("knife"):
		G.flags.knife = 1
		start_dialog([["Murk", "Okay, intervention time."], ["Cozmo", "...What?", "surprised"],
			["Murk", "That sword. Shade's sword. It's so DORKY."], ["Shade", "Excuse me?"],
			["Murk", "It has little eyes, Shade. It BLINKS. Swords shouldn't blink."], ["Shade", "...I blink because I care."],
			["Murk", "Cozmo. Use this instead."],
			[null, "Murk stretches into a short, curved shadow knife. Its edge glows ember-orange, and two little orange eyes squint from the hilt."],
			["Cozmo", "...It also has eyes.", "smug"], ["Murk", "Mine are COOL eyes."],
			["Shade", "She's not dropping me."], ["Cozmo", "What if I just... hold both?", "neutral"],
			["Murk", "..."], ["Shade", "..."], ["Murk", "Fine. But I'm the cool hand."], ["Shade", "Then I'm the one she actually aims with."],
			[null, "From now on, Cozmo fights with Shade's sword in one hand and Murk's knife in the other."]])
		return
	start_dialog([["Murk", U.pick(["Knife's sharp, kid. Sharper than Shade's jokes.", "Left hand's the fun hand. Remember that.", "Next upgrade: TWO knives. Shade gets demoted to a spoon."])],
		["Shade", U.pick(["I can hear you.", "I am NOT a spoon.", "Ignore him. Aim with me."])]])

func _talk_murk() -> void:
	var tips = []
	match G.area:
		2: tips.append("Monsters in the woods? Easy. ATTACK, ATTACK, ATTACK. Done.")
		3: tips.append("That roundabout? Bonk it until it's a square-about.")
		4: tips.append("The gull wants your buns. Give it a sword instead. Hehe.")
		5: tips.append("The king's just a big clock. Clocks break. I'm just saying.")
		6: tips.append("Order everything. Pay for nothing. ...Shade's glaring at me.")
		16: tips.append("Umbra's big. I'm bigger. On the inside.")
		7: tips.append("That Ice Machine? Bonk its headlights. Ice is overrated.")
		8: tips.append("Free cinema, free popcorn. Best place in Bålsta.")
		9: tips.append("Hot dog. Then fight. Then another hot dog.")
	tips.append_array(["You're doing great, by the way. Don't tell Shade I said that.", "Fun fact: you're two shadows' worth of tough.",
		"If anyone's mean to you, I'll stand very dramatically behind you."])
	var lines = [["Murk", U.pick(tips)]]
	match randi() % 4:
		0: lines += [["Murk", "Hey Shade. Shade. Shaaade."], ["Shade", "What."], ["Murk", "Nothing. Just checking you're still boring."]]
		1: lines += [["Murk", "Shade thinks you should 'talk it out' with monsters. Like a TEA PARTY."], ["Shade", "Tea parties are underrated."]]
		2: lines += [["Murk", "Race you to the station, Shade!"], ["Shade", "We're attached to the same feet."], ["Murk", "And yet I'll still win."]]
		_: lines += [["Shade", "Please don't give her terrible advice."], ["Murk", "Too late. Gave it. Delivered. Signed for."]]
	start_dialog(lines)

# ---------------------------------------------------------------- Murk as Cozmo's bad thoughts
var thought = null      # {text, t}
var thought_cool = 12.0

func _update_thought(dt: float) -> void:
	if not G.flags.has("murk"): return
	if thought:
		thought.t += dt
		if thought.t > 3.2: thought = null; thought_cool = randf_range(18, 32)
		return
	thought_cool -= dt
	if thought_cool > 0 or D != null or not P.moving: return
	var near_enemy = false; var near_npc = false
	for e in map_enemies: if P.pos.distance_to(e.pos) < 80: near_enemy = true
	for n in A.npcs: if P.pos.distance_to(n.pos) < 40: near_npc = true
	var pool = []
	if near_enemy: pool = ["...just bonk it.", "It's looking at you. Bonk first.", "Sword. Monster. You do the maths.", "DO is for nerds."]
	elif near_npc: pool = ["Steal their snack.", "Say something rude. Go on.", "Bet they'd scream if you yelled BOO.", "Pretend you don't see them."]
	else: pool = ["What if the train never comes... and that's GOOD?", "Shade is SO annoying.", "Skip the station. Go home. Nap.", "Kick that pebble. Kick it hard.", "Nobody would notice a little chaos."]
	thought = {"text": U.pick(pool), "t": 0.0, "answer": U.pick(["(No.)", "(...no?)", "(Stop it, brain.)", "(Hmm. No.)"])}

func _draw_thought(pos: Vector2) -> void:
	if thought == null: return
	var k: float = thought.t
	var a = clampf(k / 0.3, 0.0, 1.0) * clampf((3.2 - k) / 0.4, 0.0, 1.0)
	var head = pos + Vector2(0, -Art.cozmo.spr.h - 6)
	var dark = Color(0.07, 0.03, 0.13, 0.9 * a)
	draw_circle(head + Vector2(3, 0), 1.2, dark); draw_circle(head + Vector2(6, -4), 1.8, dark)   # thought trail
	var w = U.text_width(thought.text, 6) + 12
	var c = head + Vector2(8, -14)
	draw_rect(Rect2(c.x - 2, c.y - 6, w, 12), dark)
	for i in 4: draw_circle(Vector2(c.x - 2 + i * w / 3.0, c.y - 6 + (i % 2) * 12), 3.0, dark)   # cloudy edge
	draw_rect(Rect2(c.x + 1, c.y - 2, 2.5, 1.5), Color(1.0, 0.54, 0.23, a)); draw_rect(Rect2(c.x + 5, c.y - 2, 2.5, 1.5), Color(1.0, 0.54, 0.23, a))   # Murk's eyes in the cloud
	txt(thought.text, c.x + 10, c.y - 3, Color(1.0, 0.7, 0.45, a), 6, "left")
	if k > 1.8: txt(thought.answer, pos.x, pos.y - Art.cozmo.spr.h - 2, Color(0.85, 0.9, 1.0, a), 6, "center")

## Murk lies on Cozmo's other side and stands up when she stands still, just like Shade but mirrored.
var murk_up = 0.0
func _draw_murk(pos: Vector2) -> void:
	if not G.flags.has("murk") or no_shadow or _possessed_now() or P.get("mlift", 0.0) > 0 or actors.has("murk") or G.flags.has("alone"): return
	if P.get("lift", 0.0) > 0 or P.get("swing", 0.0) > 0 or P.get("dance2", 0.0) > 0 or P.dance > 0 or (not P.moving and P.idle > FALL_AT): return
	var talking: bool = D != null and str(D.lines[D.i][0]) == "Murk"
	var target = 1.0 if (talking or (not P.moving and P.idle > 4.0)) else 0.0
	murk_up = move_toward(murk_up, target, (1.0 / 60.0) * (3.0 if target > murk_up else 6.0))
	var k = murk_up * murk_up * (3.0 - 2.0 * murk_up)
	var M: Dictionary = Art.murk
	var s: Dictionary = M.side if k > 0.5 else (M.back if _dir_of(P.face) == "up" else M.spr)
	var base: Vector2 = P.hist[mini(P.hist.size() - 1, 4)] if P.moving else pos
	var yax = Vector2(-0.38, -0.42).lerp(Vector2(0, 1), k)
	var org = base + Vector2(-2, 1).lerp(Vector2(-17, 0), k) + Vector2(0, sin(t * 2.3 + 1.0) * 0.6 * k)
	var a = lerpf(0.5, 0.9, k)
	if thought: a *= 1.0 - clampf(thought.t / 0.3, 0.0, 1.0) * clampf((3.2 - thought.t) / 0.4, 0.0, 1.0)   # it's in her head right now
	draw_set_transform_matrix(Transform2D(Vector2(1, 0), yax, (org - cam).round()))
	draw_texture_rect(s.tex, Rect2(-s.w / 2, -s.h, s.w, s.h), false, Color(1, 1, 1, a))
	draw_set_transform((-cam).round())
	if k > 0.6: draw_texture_rect(light_tex, Rect2(org.x - 8, org.y - s.h + 6, 16, 10), false, Color(1.0, 0.5, 0.2, 0.2 * k))

func _draw_shade(pos: Vector2, front: bool = false, dt_hint: float = 1.0 / 60.0) -> void:
	if actors.has("shade") or G.flags.has("alone"): return   # Shade has peeled off the ground for a cutscene (or is gone)
	if no_shadow or P.get("lift", 0.0) > 0: return   # Shade is busy holding Cozmo up
	if P.get("swing", 0.0) > 0: return                 # Shade is the sword right now
	if not P.moving and P.idle > FALL_AT: return       # Shade is sitting with the sleeping Cozmo (see _draw_shade_sitting)
	if P.get("dance2", 0.0) > 0 or P.dance > 0:
		if not front: _draw_shade_dance(pos)
		return
	var talking: bool = D != null and str(D.lines[D.i][0]) == "Shade"
	var target = 1.0 if (talking or (not P.moving and P.idle > 4.0 and P.idle < SHADE_GIVE_UP and P.get("dance2", 0.0) <= 0 and P.dance <= 0)) else 0.0
	if not front: shade_up = move_toward(shade_up, target, dt_hint * (3.0 if target > shade_up else 6.0))
	var still = not P.moving and P.get("dance2", 0.0) <= 0 and P.dance <= 0 and not talking
	if not front:
		# 13-23 s: glides around Cozmo; 23-29 s: peeks out from behind her; after that it just stands next to her
		shade_lean = move_toward(shade_lean, 1.0 if (still and P.idle > 13.0 and P.idle < 23.0) else 0.0, dt_hint * 1.5)
		shade_horn = move_toward(shade_horn, 1.0 if (still and P.idle > 23.0 and P.idle < 29.0) else 0.0, dt_hint * 1.5)
	var base: Vector2 = P.hist[mini(P.hist.size() - 1, 4)] if P.moving else pos
	var S: Dictionary = Art.shade
	var s: Dictionary
	var roam_vx = 0.0
	if shade_lean > 0.0: roam_vx = -sin(t * 0.9) * 0.9
	if shade_lean > 0.3: s = S.side if roam_vx > 0 else S.sideL
	elif shade_up > 0.5: s = S.sideL
	else:
		match _dir_of(P.face):
			"up": s = S.back
			"left": s = S.sideL
			"right": s = S.side
			_: s = S.spr
	var k = shade_up * shade_up * (3.0 - 2.0 * shade_up)    # smoothstep
	var yax = Vector2(0.38, -0.42).lerp(Vector2(0, 1), k)
	var org = base + Vector2(2, 1).lerp(Vector2(17, 0), k) + Vector2(0, sin(t * 2.0) * 0.6 * k)
	var a = lerpf(0.55, 0.9, k)
	var xax = Vector2(1, 0)
	if shade_lean > 0.0:   # Shade glides around near Cozmo in a slow, loopy path
		var l = shade_lean * shade_lean * (3.0 - 2.0 * shade_lean)
		var roam = base + Vector2(cos(t * 0.9) * 22.0, sin(t * 1.4) * 9.0 + 3.0)
		org = org.lerp(roam + Vector2(0, sin(t * 3.0) * 0.8), l)
		var tilt = roam_vx * 0.08 * l
		xax = Vector2(cos(tilt), sin(tilt)); yax = Vector2(-sin(tilt), cos(tilt)).lerp(yax, 1.0 - l)
	if shade_horn > 0.0:   # hide behind Cozmo and peek out past her back, left and right
		var hk = shade_horn * shade_horn * (3.0 - 2.0 * shade_horn)
		# peek left ... hide ... peek right ... hide (each peek holds for a moment)
		var ph = fmod(t * 0.45, 2.0)
		var side = 0.0
		if ph < 1.0: side = -clampf(sin(ph * PI) * 2.2, 0.0, 1.0)
		else: side = clampf(sin((ph - 1.0) * PI) * 2.2, 0.0, 1.0)
		org = org.lerp(base + Vector2(side * 2.5, -1.5), hk)
		var tilt = side * 0.55 * hk
		var sc = lerpf(1.0, 0.86, hk)    # a bit shorter, so its head peeks out at Cozmo's shoulder
		xax = xax.lerp(Vector2(cos(tilt), sin(tilt)), hk); yax = yax.lerp(Vector2(-sin(tilt), cos(tilt)) * sc, hk)
		if hk > 0.5: s = S.spr
	var wake_text = ""
	if not talking and P.idle > SLEEP_AT + 5.0 and P.idle < SHADE_GIVE_UP and k > 0.6:   # trying (and failing) to wake her up
		var w = P.idle - SLEEP_AT - 5.0
		var cyc = fmod(w, 2.6)
		org.x -= sin(clampf(cyc / 0.4, 0.0, 1.0) * PI) * 8.0                 # poke
		if cyc > 1.2 and cyc < 1.7: org.x += sin(t * 45.0) * 1.2              # shake
		wake_text = ["Cozmo?", "*poke*", "Hey. Wake up.", "*shake shake*", "COZMO!", "4:47 is NOT a bedtime.", "...hello?"][int(w / 2.6) % 7]
	elif P.idle >= SHADE_GIVE_UP and P.idle < SHADE_GIVE_UP + 2.5 and not P.moving:
		wake_text = "...fine."
	if (org.y > pos.y + 0.5) != front: return   # drawn in the pass that matches whether it's in front of Cozmo
	draw_set_transform_matrix(Transform2D(xax, yax, (org - cam).round()))
	draw_texture_rect(s.tex, Rect2(-s.w / 2, -s.h, s.w, s.h), false, Color(1, 1, 1, a))
	draw_set_transform((-cam).round())
	if wake_text != "": txt(wake_text, org.x, org.y - s.h * k - 10, "#c8a8ff", 6, "center")
	if k > 0.6 and int(t * 0.7) % 5 != 0 and shade_lean < 0.5:   # a faint glow behind its eyes
		draw_texture_rect(light_tex, Rect2(org.x - 8, org.y - s.h + 6, 16, 10), false, Color(0.7, 0.55, 1, 0.25 * k))

# ---------------------------------------------------------------- key 4: Shade lifts Cozmo up (11 s max, tired after 8 s)
const LIFT_TIRED = 8.0
const LIFT_MAX = 11.0
var lift_cool = 0.0

func _start_lift() -> void:
	if P.get("lift", 0.0) > 0: return
	if lift_cool > 0:
		start_dialog([["Shade", U.pick(["Give me a minute. I'm a shadow, not a forklift.", "*pant* ...still recovering.", "My arms are made of darkness and they HURT."])]]); return
	P.lift = 0.001; P.dance = 0.0; P.dance2 = 0.0; Snd.sfx("warp")

func _update_lift(dt: float) -> void:
	lift_cool = maxf(0.0, lift_cool - dt)
	if P.get("lift", 0.0) <= 0: return
	P.lift += dt; P.idle = 0.0
	if P.lift >= LIFT_MAX:
		P.lift = 0.0; lift_cool = 6.0; shake = 0.15; Snd.sfx("hit")
		for i in 12:
			var a = randf() * TAU
			poof.append({"p": P.pos, "v": Vector2(cos(a), sin(a) * 0.4) * randf_range(15, 35), "t": 0.0})
		start_dialog([["Shade", U.pick(["*huff* ...that's all I've got.", "Down you go. Shadows have a weight limit. Apparently it's you.", "Phew. Do you eat bricks?"])],
			["Cozmo", U.pick(["Thanks for the ride!", "Again tomorrow?", "Best. Shadow. Ever."]), "happy"]])

func _lift_speed() -> float:
	var l = P.get("lift", 0.0)
	if l <= 0: return 1.0
	return 1.25 if l < LIFT_TIRED else 0.55

func _lift_height() -> float:
	var l = P.get("lift", 0.0)
	if l <= 0: return 0.0
	var h = minf(l / 0.8, 1.0) * 18.0 + sin(t * 2.5) * 1.5     # rise up and bob gently
	if l > LIFT_TIRED:                                             # tired: sinks and wobbles
		var k = (l - LIFT_TIRED) / (LIFT_MAX - LIFT_TIRED)
		h = lerpf(h, 5.0, k) + sin(t * 14.0) * 1.2 * k
	return maxf(h, 0.0)

## Shade flying above Cozmo, carrying her by the shoulders. arms=false draws the body (behind her), true the arms (over her).
func _draw_lift_shade(pos: Vector2, h: float, arms: bool) -> void:
	var S: Dictionary = Art.shade; var s: Dictionary = S.spr
	var tired = P.lift > LIFT_TIRED
	var wob = sin(t * 12.0) * 1.5 if tired else sin(t * 2.0) * 0.8
	var cz_h = Art.loaf.spr.h if G.get("loaf", false) else Art.cozmo.spr.h
	var head = pos.y - h - cz_h                        # top of Cozmo's head, lifted
	var shoulder_y = head + (8.0 if G.get("loaf", false) else 12.0)
	var sx = pos.x + wob
	var sb = head + 6.0                                # Shade's wispy tail ends just behind her head
	if not arms:
		var tilt = sin(t * 2.0) * 0.08 + (sin(t * 10.0) * 0.1 if tired else 0.0)
		draw_set_transform((Vector2(sx, sb) - cam).round(), tilt, Vector2(1, 1))
		draw_texture_rect(s.tex, Rect2(-s.w / 2, -s.h, s.w, s.h), false, Color(1, 1, 1, 0.92))
		draw_set_transform((-cam).round())
		if tired:   # sweat drops
			for i in 2:
				var ph = fmod(t * 1.5 + i * 0.5, 1.0)
				draw_circle(Vector2(sx + (i * 2 - 1) * (6 + ph * 4), sb - s.h + 4 + ph * 6), 0.8, Color(0.6, 0.85, 1.0, 1.0 - ph))
		return
	var dark = Color(0.07, 0.03, 0.13, 0.92)
	for sd in [-1.0, 1.0]:   # arms reaching down, gripping her under the shoulders
		var sh = Vector2(sx + sd * 4.5, sb - s.h + 13)
		var grip = Vector2(pos.x + sd * 6.5, shoulder_y)
		var elbow = sh.lerp(grip, 0.5) + Vector2(sd * 3.0, 0)
		draw_polyline(PackedVector2Array([sh, elbow, grip]), dark, 2.2)
		draw_circle(grip, 1.4, dark)

const SLEEP_AT = 60.0
const SHADE_GIVE_UP = SLEEP_AT + 18.0

const FALL_AT = SHADE_GIVE_UP + 40.0   # 40 s after Shade gives up she sits down on the ground, still asleep

# ---------------------------------------------------------------- 30 s still: Murk takes over Cozmo's body for a bit
const POSSESS_AT = 30.0
const POSSESS_END = POSSESS_AT + 13.0

# ---------------------------------------------------------------- key 9: Murk lifts Cozmo by the hood with ONE hand, and rubs it in
func _toggle_murk_lift() -> void:
	if P.get("mlift", 0.0) > 0: _drop_murk_lift(); return
	if P.get("lift", 0.0) > 0: return
	P.mlift = 0.001; P.dance = 0.0; P.dance2 = 0.0; Snd.sfx("ok")

func _drop_murk_lift() -> void:
	P.mlift = 0.0; Snd.tone(140, Snd.now + 200, 0.1, "sine", 0.35, 70)
	for i in 8:
		var a = PI + randf() * PI
		poof.append({"p": P.pos, "v": Vector2(cos(a) * randf_range(10, 25), sin(a) * 4), "t": 0.0})

const MLIFT_LINES = [[0.4, "Murk", "Hup. One hand."], [2.2, "Murk", "Look, Shade. ONE hand."], [4.2, "Shade", "I held her for eleven whole seconds."],
	[6.0, "Murk", "Wow. Eleven. Incredible."], [7.8, "Murk", "I could do this all day."], [9.6, "Shade", "...She's not a handbag."],
	[11.4, "Murk", "Want a turn, Shade? Oh wait. Noodle arms."], [13.4, "Shade", "I have PERFECTLY normal shadow arms."], [15.2, "Murk", "*yawns* Still holding."]]

func _draw_murk_lift(pos: Vector2) -> void:
	var k: float = P.mlift
	var c: Dictionary = Art.cozmo; var M: Dictionary = Art.murk
	var rise = minf(k / 0.5, 1.0)
	var h = 17.0 * rise
	var sway = sin(t * 2.2) * 0.12 * rise
	var grip = pos + Vector2(0, -c.spr.h + 11.5 - h)          # the back of her hood
	# Murk: tall and relaxed next to her, one arm straight up holding the hood
	var mpos = pos + Vector2(-13, 0)
	var stretch = 1.0 + 0.25 * rise
	draw_set_transform_matrix(Transform2D(Vector2(1, 0), Vector2(0, stretch), (mpos - cam).round()))
	draw_texture_rect(M.side.tex, Rect2(-M.side.w / 2, -M.side.h, M.side.w, M.side.h), false, Color(1, 1, 1, 0.92))
	draw_set_transform((-cam).round())
	var shoulder = mpos + Vector2(3.0, -M.side.h * stretch + 12.0)
	var dark = Color(0.07, 0.03, 0.13, 0.92)
	draw_polyline(PackedVector2Array([shoulder, shoulder.lerp(grip, 0.5) + Vector2(0, -2), grip + Vector2(-1.5, -1)]), dark, 2.0)
	draw_circle(grip + Vector2(-1, -1), 1.6, dark)
	draw_texture_rect(light_tex, Rect2(mpos.x - 8, mpos.y - M.side.h * stretch + 6, 16, 10), false, Color(1.0, 0.5, 0.2, 0.25))
	# Cozmo dangling from the hood, feet swinging
	shadow_at(pos.x, pos.y, 10 - 3 * rise)
	draw_set_transform((grip - cam).round(), sway, Vector2(1, 1))
	var sp: Dictionary = c.lookR if fmod(k, 6.0) < 2.0 else (c.battle_smug if fmod(k, 6.0) < 4.0 else c.spr)
	draw_texture_rect(sp.tex, Rect2(-sp.w / 2, -11.5, sp.w, sp.h), false)
	draw_set_transform((-cam).round())
	# the banter, on a loop
	var tl = fmod(k, 17.0)
	for l in MLIFT_LINES:
		if tl < 0.3: Vox.prefetch(l[1], l[2])
		if tl >= l[0] and tl < l[0] + 1.8:
			if P.get("vox_last", "") != l[2]: P.vox_last = l[2]; Vox.speak(l[1], l[2])
			var lines = U.wrap(l[2], 18)
			var shade_side = l[1] == "Shade"
			var x = pos.x + (52 if shade_side else -24); var y = pos.y - (30 if shade_side else 46)
			for i in lines.size(): txt(lines[i], x, y - (lines.size() - 1 - i) * 8, "#c8a8ff" if shade_side else "#ff8a3a", 6, "center")

# ---------------------------------------------------------------- key 0: Cozmo sings a brand-new 8-bit tune every time
const SCALES = [[0, 2, 4, 7, 9], [0, 3, 5, 7, 10], [0, 2, 4, 5, 7, 9, 11], [0, 2, 3, 5, 7, 9, 10], [0, 2, 3, 5, 7, 8, 10], [0, 4, 7, 11, 14]]

func _sing() -> void:
	if P.get("sing", 0.0) > 0: return
	P.dance = 0.0; P.dance2 = 0.0
	var scale: Array = U.pick(SCALES)
	var root = randi_range(60, 69)
	var wave = U.pick(["square", "square", "triangle", "sawtooth"])
	var bpm = randf_range(110, 170)
	var beat = 60.0 / bpm / 2.0                       # eighth notes
	var count = randi_range(8, 14)
	var deg = randi_range(0, scale.size() - 1)
	var at = 0.0
	var q = []
	var syls = U.pick([["la"], ["da", "di"], ["doo", "bee"], ["na"], ["ba", "da", "bum"], ["lu", "li"], ["hmm"]])
	var cols = ["#4fc3b0", "#ffd23f", "#ff9ec7", "#8affc1", "#a88aff"]
	for i in count:
		var step = U.pick([-2, -1, -1, 0, 1, 1, 2, 3])
		if i == count - 1: deg = 0                     # land on the home note
		else: deg = clampi(deg + step, -2, scale.size() + 2)
		var octave = floori(float(deg) / scale.size())
		var note = root + scale[posmod(deg, scale.size())] + 12 * octave
		var len = beat * U.pick([1, 1, 1, 2, 2, 3]) if i < count - 1 else beat * 4
		var t0 = Snd.now + 400 + int(at * Snd.RATE)
		Snd.tone(Snd.mf(note), t0, len * 0.9, wave, 0.14)
		if randf() < 0.35: Snd.tone(Snd.mf(note - 12), t0, len * 0.9, "triangle", 0.18)   # a little bass now and then
		q.append([at, cols[i % cols.size()], syls[i % syls.size()]])
		at += len
	P.sing = at + 0.3; P.sing_t = 0.0; P.sing_q = q; P.sing_syl = null

func _sing_reaction() -> void:
	if G.flags.has("alone"):
		start_dialog([[null, "The song disappears into the dark. Nobody claps."]]); return
	var lines = [["Shade", U.pick(["That was lovely.", "Again? Please?", "I'd clap, but I'm flat."])]]
	if G.flags.has("murk"): lines.append(["Murk", U.pick(["Needs more bass.", "Okay that one slapped.", "Sing one about bonking next.", "Mid. ...Kidding. It was good."])])
	start_dialog(lines)

func _draw_singing(pos: Vector2) -> void:
	var c: Dictionary = Art.cozmo
	var bob = -absf(sin(P.sing_t * 9.0)) * 1.5
	var sp: Dictionary = c.idle if int(P.sing_t * 4.0) % 3 else c.battle_happy
	shadow_at(pos.x, pos.y, 10)
	draw_set_transform((pos + Vector2(0, bob) - cam).round(), sin(P.sing_t * 3.0) * 0.06, Vector2(1, 1))
	draw_texture_rect(sp.tex, Rect2(-sp.w / 2, -sp.h, sp.w, sp.h), false)
	draw_set_transform((-cam).round())
	var sy = P.get("sing_syl", null)
	if sy and sy.t < 0.5:
		txt(sy.text, pos.x - 10, pos.y - c.spr.h - 6 - sy.t * 6, Color(1, 1, 1, 1.0 - sy.t * 2.0), 6, "center")

func _possessed_now() -> bool:
	return G.flags.has("murk") and not G.flags.has("alone") and not P.moving and P.idle >= POSSESS_AT and P.idle < POSSESS_END \
		and P.get("dance2", 0.0) <= 0 and P.dance <= 0 and P.get("lift", 0.0) <= 0 and P.get("swing", 0.0) <= 0 and D == null

func _draw_possessed(pos: Vector2) -> void:
	var a = P.idle - POSSESS_AT
	var c: Dictionary = Art.cozmo
	var M: Dictionary = Art.murk
	_draw_shade(pos)
	var say = func(text: String, col: String, x: float, y: float) -> void:   # wraps to short lines, stacked upwards
		var ls = U.wrap(text, 18)
		for i in ls.size(): txt(ls[i], x, y - (ls.size() - 1 - i) * 8, col, 6, "center")
	var head = pos.y - c.spr.h - 6
	if a < 0.9:   # Murk slides off the ground and into her
		var k = a / 0.9
		var mp = (pos + Vector2(-17, 0)).lerp(pos + Vector2(0, -8), k)
		draw_set_transform((mp - cam).round(), k * 6.0, Vector2(1.0 - k, 1.0 - k))
		draw_texture_rect(M.side.tex, Rect2(-M.side.w / 2, -M.side.h, M.side.w, M.side.h), false, Color(1, 1, 1, 0.9))
		draw_set_transform((-cam).round())
		shadow_at(pos.x, pos.y, 10); blit(c.spr, pos.x - 7, pos.y - c.spr.h)
		for i in 6:
			var ang = t * 8.0 + i
			draw_circle(Vector2(pos.x + cos(ang) * 9 * (1.0 - k), pos.y - 14 + sin(ang) * 4), 1.0, Color(1.0, 0.5, 0.2, 1.0 - k))
		return
	if a < 10.0:   # Murk is driving now
		var bob = -absf(sin(a * 6.0)) * 1.5
		var sway = sin(a * 3.0) * 0.08
		draw_texture_rect(light_tex, Rect2(pos.x - 14, pos.y - c.spr.h - 4, 28, 30), false, Color(1.0, 0.45, 0.15, 0.25 + 0.1 * sin(t * 6.0)))
		shadow_at(pos.x, pos.y, 10)
		draw_set_transform((pos + Vector2(0, bob) - cam).round(), sway, Vector2(1, 1))
		draw_texture_rect(c.possessed.tex, Rect2(-c.possessed.w / 2, -c.possessed.h, c.possessed.w, c.possessed.h), false, Color(0.82, 0.72, 0.85))
		draw_set_transform((-cam).round())
		var lines = [[0.0, "heyyyyy~"], [2.0, "I'm Cozmo. The REAL Cozmo."], [4.0, "and I LOVE bonking monsters into pixels!"],
			[6.0, "Murk is SO cool."], [8.0, "I'm his BIGGEST fan!!"]]
		for l in lines:
			if a >= l[0] + 0.9 and a < l[0] + 2.9:
				say.call(l[1], "#ff8a3a", pos.x, head + bob)
				if P.get("vox_last", "") != l[1]: P.vox_last = l[1]; Vox.speak("Murk", l[1])
			elif a < 1.0: Vox.prefetch("Murk", l[1])
		if a > 3.0 and a < 4.6: say.call("...Murk.", "#c8a8ff", pos.x + 18, pos.y + 4)
		if a > 7.2 and a < 8.8: say.call("MURK. Out. Now.", "#c8a8ff", pos.x + 18, pos.y + 4)
		return
	# Murk pops back out, Cozmo is herself again
	var k2 = clampf((a - 10.0) / 0.6, 0.0, 1.0)
	var mp2 = (pos + Vector2(0, -8)).lerp(pos + Vector2(-17, 0), k2)
	draw_set_transform((mp2 - cam).round(), 0.0, Vector2(k2, k2))
	draw_texture_rect(M.side.tex, Rect2(-M.side.w / 2, -M.side.h, M.side.w, M.side.h), false, Color(1, 1, 1, 0.9))
	draw_set_transform((-cam).round())
	var face: Dictionary = c.lookL if int(a * 3.0) % 2 else c.lookR
	shadow_at(pos.x, pos.y, 10); blit(face if a < 12.0 else c.spr, pos.x - 7, pos.y - c.spr.h)
	if a > 10.6 and a < 12.2: say.call("...why do I want to bonk something?", "#ffffff", pos.x, head)
	if a > 12.0 and a < 13.0: say.call("worth it.", "#ff8a3a", pos.x - 17, pos.y - 30)

func _draw_sleeping(pos: Vector2) -> void:
	var loaf = G.get("loaf", false)
	var sp: Dictionary = Art.loaf.happy if loaf else Art.cozmo.sleep
	var breathe = 1.0 + sin(t * 1.6) * 0.03
	var slump = 0.0 if loaf else 0.07 + sin(t * 0.4) * 0.02
	var sit = clampf((P.idle - FALL_AT) / 0.8, 0.0, 1.0) if P.idle > FALL_AT else 0.0
	sit = sit * sit * (3.0 - 2.0 * sit)
	if P.idle > FALL_AT and not P.get("fell", false) and sit >= 1.0:   # a soft plop
		P.fell = true; Snd.tone(140, Snd.now + 200, 0.12, "sine", 0.35, 70)
	shadow_at(pos.x, pos.y, lerpf(10, 13, sit) if not loaf else 12)
	if loaf:
		draw_set_transform((pos - cam).round(), 0.0, Vector2(lerpf(1.0, 1.12, sit) / breathe, lerpf(1.0, 0.85, sit) * breathe))
		draw_texture_rect(sp.tex, Rect2(-sp.w / 2, -sp.h, sp.w, sp.h), false)
		draw_set_transform((-cam).round())
	else:
		# legs: standing legs fade out while folded legs stretch forward on the ground
		var upper = 19.0                                    # head to hips (game px of the sprite)
		var drop = (sp.h - upper) * sit                      # how far the upper body sinks
		if sit < 1.0:
			draw_set_transform((pos - cam).round(), slump, Vector2(1, breathe))
			draw_texture_rect(sp.tex, Rect2(-sp.w / 2, -sp.h, sp.w, sp.h), false, Color(1, 1, 1, 1.0 - sit))
			draw_set_transform((-cam).round())
		if sit > 0.0:
			var px = pos.x - 1; var py = pos.y - 2.5
			var legc = Color("#3a3550"); var shoe = Color("#2a2433"); var ink = Color("#1b1430")
			var reach = 7.0 * sit
			for i in 2:   # two legs straight out in front, slightly apart
				var ly = py + i * 1.6 - 0.8
				draw_rect(Rect2(px - 3.2, ly - 1.6, 4 + reach, 3.0), ink)
				draw_rect(Rect2(px - 2.8, ly - 1.2, 3.6 + reach, 2.2), legc)
				draw_rect(Rect2(px + 0.6 + reach, ly - 2.0, 2.4, 3.6), ink); draw_rect(Rect2(px + 0.9 + reach, ly - 1.7, 1.8, 3.0), shoe)
			draw_set_transform((Vector2(pos.x, pos.y - 1.0 - (sp.h - upper) + drop) - cam).round(), slump, Vector2(1, breathe))
			draw_texture_rect_region(sp.tex, Rect2(-sp.w / 2, -upper, sp.w, upper), Rect2(0, 0, sp.tex.get_width(), sp.tex.get_height() * upper / sp.h), Color(1, 1, 1, sit))
			if P.idle > FALL_AT + 5.0 and G.flags.has("murk"): _moustache(Vector2(0, -upper + 9.6))
			draw_set_transform((-cam).round())
	if loaf and P.idle > FALL_AT + 5.0 and G.flags.has("murk"):
		draw_set_transform((pos - cam).round()); _moustache(Vector2(0, -sp.h * lerpf(1.0, 0.85, sit) * 0.33)); draw_set_transform((-cam).round())
	if P.idle > FALL_AT: _draw_shade_sitting(pos)
	if P.idle > FALL_AT and G.flags.has("murk"): _draw_murk_prank(pos, sp)
	var top = pos.y - sp.h * (1.0 - 0.27 * sit) - 4
	var quiet = G.flags.has("murk") and P.idle > FALL_AT + 2.0 and P.idle < FALL_AT + 8.7   # no z's while the prank's going on
	for i in (0 if quiet else 3):   # z z Z drifting up
		var ph = fmod(t * 0.35 + i / 3.0, 1.0)
		var c = Color(0.85, 0.9, 1.0, sin(ph * PI))
		txt("z" if i < 2 else "Z", pos.x - 8 - ph * 8 + sin(ph * 6) * 2, top - ph * 16, c, 6 + (2 if i == 2 else 0), "center")

func _moustache(c: Vector2) -> void:
	P.mous = true
	var ink = Color("#1b1430")
	for sd in [-1.0, 1.0]:
		draw_colored_polygon(PackedVector2Array([c + Vector2(0.2 * sd, -0.3), c + Vector2(2.6 * sd, -0.6), c + Vector2(3.6 * sd, -1.6), c + Vector2(3.2 * sd, 0.2), c + Vector2(0.4 * sd, 0.5)]), ink)

## While Cozmo sleeps sitting down, Murk sneaks over with a marker and draws a moustache on her. Shade is not amused.
func _draw_murk_prank(pos: Vector2, cz: Dictionary) -> void:
	var a = P.idle - FALL_AT
	var M: Dictionary = Art.murk; var sp: Dictionary = M.side
	var start = pos + Vector2(-17, 0); var near = pos + Vector2(-8, 0)
	var k = clampf((a - 2.0) / 1.2, 0.0, 1.0)                  # tiptoes over
	if a > 7.5: k = 1.0 - clampf((a - 7.5) / 1.2, 0.0, 1.0)     # and back again
	var p = start.lerp(near, k) + Vector2(0, -absf(sin(a * 9.0)) * 1.5 * (1.0 if (a > 2 and a < 3.2) or (a > 7.5 and a < 8.7) else 0.0))
	var sy = 0.8 if (a > 2.0 and a < 8.7) else 0.68           # crouches while sneaking
	draw_set_transform((p - cam).round(), 0.0, Vector2(1, sy))
	draw_texture_rect(sp.tex, Rect2(-sp.w / 2, -sp.h, sp.w, sp.h), false, Color(1, 1, 1, 0.9))
	draw_set_transform((-cam).round())
	var head = p.y - sp.h * sy - 6
	if a > 3.2 and a < 5.0:                                     # the marker scribbling away
		var mk = Vector2(pos.x - 1 + sin(a * 30.0) * 1.5, pos.y - 13 + cos(a * 26.0))
		draw_line(p + Vector2(4, -sp.h * sy + 12), mk, Color(0.07, 0.03, 0.13, 0.9), 1.6)
		draw_rect(Rect2(mk.x - 0.5, mk.y - 2, 1.2, 3), Color("#ff8a3a"))
		txt("*scribble*", p.x - 14, head - 8, "#ff8a3a", 6, "center")
	elif a >= 5.0 and a < 6.5:
		txt("hehe. art.", p.x - 14, head - 8, "#ff8a3a", 6, "center")
		txt("MURK!", pos.x + 22, pos.y - 38, "#c8a8ff", 6, "center")
	elif a >= 6.5 and a < 7.5:
		txt("what? it suits her.", p.x - 14, head - 8, "#ff8a3a", 6, "center")
	elif a > 10.0:
		for i in 2:
			var ph = fmod(t * 0.33 + i * 0.5, 1.0)
			txt("z", p.x - 4 - ph * 6, head + 4 - ph * 12, Color(1.0, 0.6, 0.3, sin(ph * PI)), 6, "center")

## When Cozmo sits down, Shade notices, then sits down next to her and eventually dozes off too.
func _draw_shade_sitting(pos: Vector2) -> void:
	if G.flags.has("alone"): return
	var a = P.idle - FALL_AT
	var S: Dictionary = Art.shade; var sh: Dictionary = S.sideL
	var spot = pos + Vector2(15, 0)
	var rise = clampf(a / 0.5, 0.0, 1.0)                    # gets up from lying flat
	var settle = clampf((a - 1.8) / 0.8, 0.0, 1.0)          # then sits down beside her
	var sy = lerpf(0.3, 1.0, rise) * lerpf(1.0, 0.68, settle)
	var hop = -absf(sin(a * 12.0)) * 4.0 if (a > 0.3 and a < 0.9) else 0.0
	draw_set_transform((spot + Vector2(0, hop) - cam).round(), 0.0, Vector2(1, sy))
	draw_texture_rect(sh.tex, Rect2(-sh.w / 2, -sh.h, sh.w, sh.h), false, Color(1, 1, 1, 0.88))
	draw_set_transform((-cam).round())
	var head = spot.y - sh.h * sy - 8
	if a > 0.3 and a < 0.9: txt("!", spot.x, head + hop, "#c8a8ff", 8, "center")
	elif a >= 0.9 and a < 1.8: txt("...oh. She sat down.", spot.x, head, "#c8a8ff", 6, "center")
	elif a >= 2.6 and a < 6.0 and not G.flags.has("murk"): txt("...goodnight, Cozmo.", spot.x, head, "#c8a8ff", 6, "center")
	elif a >= 8.7 and a < 11.0 and G.flags.has("murk"): txt("...goodnight, Cozmo. Sorry about the face.", spot.x, head, "#c8a8ff", 6, "center")
	elif a >= (7.0 if not G.flags.has("murk") else 11.5):
		for i in 2:
			var ph = fmod(t * 0.3 + i * 0.5, 1.0)
			txt("z", spot.x + 4 + ph * 6, head + 4 - ph * 12, Color(0.78, 0.66, 1.0, sin(ph * PI)), 6, "center")

# ---------------------------------------------------------------- key 5: Cozmo swings Shade as a sword on the map
const SWING_TIME = 0.42

func _start_swing() -> void:
	if P.get("swing", 0.0) > 0 or P.get("lift", 0.0) > 0: return
	P.dance = 0.0; P.dance2 = 0.0; P.idle = 0.0
	var probe: Vector2 = P.pos + Vector2(0, -6) + P.face * 16
	for n in A.npcs:   # Shade won't hit friends
		if n.pos.distance_to(probe + Vector2(0, 6)) < 18:
			var animal = Art.npcs[n.k].get("animal", false)
			start_dialog([["Shade", U.pick(["Not the animals. Never the animals." if animal else "Absolutely not. They're a friend.",
				"I'm a sword, not a bad idea.", "No. I'm still your conscience, even when I'm pointy."])]]); return
	P.swing = SWING_TIME
	Snd.tone(1100, Snd.now + 150, 0.18, "sawtooth", 0.05, 260); Snd.noise(Snd.now + 150, 0.12, 0.08)
	for e in map_enemies:
		if e.pos.distance_to(probe + Vector2(0, 6)) < 22:
			var enc = e; shake = 0.2; Snd.sfx("hit")
			fade_to(func(): start_battle(enc.g, {"first_strike": 10, "on_end": func(_res):
				G.cleared.append(enc.id); map_enemies.erase(enc); state = "map"; Snd.play(A.music)
				_shade_after_battle(false)}), 4.0)
			return
	for pr in A.props:   # swish through a tree's leaves
		if pr.tree and absf(pr.x + pr.s.w / 2 - probe.x) < 16 and absf(pr.base - 6 - probe.y) < 14:
			for i in 9:
				poof.append({"p": Vector2(pr.x + pr.s.w / 2 + randf_range(-10, 10), pr.y + randf_range(8, 22)), "v": Vector2(randf_range(-12, 12), randf_range(2, 10)),
					"t": 0.0, "leaf": U.c(A.pal.t2) if randf() < 0.5 else U.c(A.pal.t1)})
			break

## Key 8: a quick slash with Murk's knife (only after Murk has handed it over with key 7).
func _start_knife() -> void:
	if not G.flags.has("murk"): return
	if not G.flags.has("knife"):
		start_dialog([["Murk", "Psst. Press 7 first. I've got something for you."]]); return
	if P.get("swing", 0.0) > 0 or P.get("lift", 0.0) > 0: return
	P.dance = 0.0; P.dance2 = 0.0; P.idle = 0.0
	var probe: Vector2 = P.pos + Vector2(0, -6) + P.face * 14
	for n in A.npcs:
		if n.pos.distance_to(probe + Vector2(0, 6)) < 18:
			start_dialog([["Murk", U.pick(["Ooh, can I? Just a little poke?", "They're RIGHT there...", "Tiny slash. Nobody would notice."])],
				["Shade", U.pick(["NO.", "Absolutely not.", "Put. Him. Down."])], ["Murk", U.pick(["Ugh. Fine.", "Boooo.", "You're no fun."])]]); return
	P.swing = SWING_TIME * 0.7; P.knife = true
	Snd.tone(1500, Snd.now + 150, 0.12, "sawtooth", 0.05, 500); Snd.noise(Snd.now + 150, 0.08, 0.1)
	for e in map_enemies:
		if e.pos.distance_to(probe + Vector2(0, 6)) < 20:
			var enc = e; shake = 0.25; Snd.sfx("hit")
			fade_to(func(): start_battle(enc.g, {"first_strike": 14, "on_end": func(_res):
				G.cleared.append(enc.id); map_enemies.erase(enc); state = "map"; Snd.play(A.music)
				_shade_after_battle(false)}), 4.0)
			return
	for pr in A.props:
		if pr.tree and absf(pr.x + pr.s.w / 2 - probe.x) < 16 and absf(pr.base - 6 - probe.y) < 14:
			for i in 7:
				poof.append({"p": Vector2(pr.x + pr.s.w / 2 + randf_range(-8, 8), pr.y + randf_range(10, 22)), "v": Vector2(randf_range(-14, 14), randf_range(2, 10)),
					"t": 0.0, "leaf": Color(1.0, 0.55, 0.2) if randf() < 0.3 else U.c(A.pal.t1)})
			break

func _draw_swing(pos: Vector2) -> void:
	if P.get("knife", false) and P.get("swing", 0.0) > 0: _draw_knife_slash(pos); return
	var sw = P.get("swing", 0.0)
	if sw <= 0: return
	P.swing = maxf(0.0, sw - 1.0 / 60.0)
	var k = 1.0 - sw / SWING_TIME                      # 0 -> 1 over the swing
	var e = 1.0 - pow(1.0 - k, 3.0)                     # fast start, soft finish
	var base_a = P.face.angle()
	var a = base_a - 1.3 + 2.6 * e
	var hand = pos + Vector2(P.face.x * 4.0, -12.0 + maxf(P.face.y, 0.0) * 2.0)
	var L = 17.0
	for i in 6:   # purple trail
		var ta = a - i * 0.22
		var c = Color(0.66, 0.54, 1.0, (0.45 - i * 0.07) * (1.0 - k * 0.6))
		draw_line(hand + Vector2(cos(ta), sin(ta)) * 6, hand + Vector2(cos(ta), sin(ta)) * L, c, 1.6)
	var dir = Vector2(cos(a), sin(a)); var nrm = Vector2(-dir.y, dir.x)
	var blade = PackedVector2Array([hand + dir * 3 + nrm * 1.4, hand + dir * L, hand + dir * 3 - nrm * 1.4])
	draw_colored_polygon(blade, Color("#160a26"))
	draw_line(hand + dir * 3 - nrm * 1.4, hand + dir * L, Color(0.75, 0.62, 1.0), 0.6)
	draw_line(hand - nrm * 3.0 + dir * 2.5, hand + nrm * 3.0 + dir * 2.5, Color("#2a1440"), 1.4)   # guard
	draw_line(hand - dir * 2.5, hand + dir * 2.0, Color("#0a0512"), 1.6)                            # grip
	draw_circle(hand + dir * 6.0 - nrm * 0.2, 0.45, Color("#c8a8ff")); draw_circle(hand + dir * 8.0 - nrm * 0.2, 0.45, Color("#c8a8ff"))   # Shade's eyes

func _draw_knife_slash(pos: Vector2) -> void:
	var sw = P.swing
	P.swing = maxf(0.0, sw - 1.0 / 60.0)
	if P.swing <= 0: P.knife = false
	var k = 1.0 - sw / (SWING_TIME * 0.7)
	var e = 1.0 - pow(1.0 - k, 3.0)
	var base_a = P.face.angle()
	var a = base_a + 1.1 - 2.2 * e                       # slashes the other way round from the sword
	var hand = pos + Vector2(-P.face.y * 3.0 + P.face.x * 3.0, -11.0)
	var L = 11.0
	for i in 5:   # ember-orange trail
		var ta = a + i * 0.22
		draw_line(hand + Vector2(cos(ta), sin(ta)) * 4, hand + Vector2(cos(ta), sin(ta)) * L, Color(1.0, 0.55, 0.2, (0.5 - i * 0.09) * (1.0 - k * 0.6)), 1.4)
	var dir = Vector2(cos(a), sin(a)); var nrm = Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([hand + dir * 2 + nrm * 1.2, hand + dir * L + nrm * 0.8, hand + dir * 2 - nrm * 1.2]), Color("#1a0c14"))
	draw_line(hand + dir * 2 - nrm * 1.2, hand + dir * L + nrm * 0.8, Color(1.0, 0.6, 0.25), 0.6)
	draw_line(hand - dir * 2.0, hand + dir * 1.5, Color("#3a1a10"), 1.6)
	draw_rect(Rect2(hand.x - dir.x * 1.2 - 0.4, hand.y - dir.y * 1.2 - 0.4, 0.8, 0.8), Color("#ff8a3a"))
	if k < 0.5: txt("hehe", hand.x + dir.x * 14, hand.y + dir.y * 14 - 8, "#ff8a3a", 6, "center")

func _draw_cozmo(pos: Vector2) -> void:
	if P.get("sing", 0.0) > 0 and not G.get("loaf", false): _draw_shade(pos); _draw_singing(pos); return
	if P.get("mlift", 0.0) > 0: _draw_shade(pos); _draw_murk_lift(pos); return
	if P.idle < FALL_AT: P.fell = false
	if P.idle < FALL_AT + 5.0 and not P.moving and P.get("mous", false) and P.idle < 1.0: P.mous = false
	if _possessed_now(): _draw_possessed(pos); return
	if not P.moving and P.idle > SLEEP_AT and P.get("lift", 0.0) <= 0 and P.get("dance2", 0.0) <= 0 and P.dance <= 0:
		_draw_shade(pos); _draw_sleeping(pos); return
	var lh = _lift_height()
	if lh > 0.0:
		shadow_at(pos.x, pos.y, 12)
		_draw_lift_shade(pos, lh, false)
		no_shadow = true
		var saved = P.get("lift", 0.0); P.lift = 0.0   # draw her normally, just higher up, legs dangling
		var sway = sin(t * 3.0) * 0.06
		draw_set_transform((Vector2(pos.x, pos.y - lh - Art.cozmo.spr.h) - cam).round(), sway, Vector2(1, 1))
		draw_set_transform((-cam).round())
		_draw_cozmo(pos - Vector2(0, lh))
		P.lift = saved; no_shadow = false
		_draw_lift_shade(pos, lh, true)
		return
	if P.get("lift", 0.0) <= 0: _draw_shade(pos)
	if P.get("dance2", 0.0) > 0:
		if G.get("loaf", false): _draw_loaf_breakdance(pos)
		else: _draw_jumpstyle(pos)
		return
	if G.get("loaf", false): _draw_loaf(pos); return
	var c: Dictionary = Art.cozmo
	if P.dance > 0:
		var beat = t * 8.0
		var sp: Dictionary = c.danceL if int(beat) % 2 else c.danceR
		var oy = -absf(sin(beat * 0.5)) * 6
		shadow_at(pos.x, pos.y, 10); blit(sp, pos.x - 7, pos.y - sp.h + oy); return
	if false:   # look-around + humming removed
		var ph: float = P.idle - 10; var sp: Dictionary = c.spr; var oy = 0.0
		if ph < 1.3: sp = c.lookL
		elif ph < 2.6: sp = c.lookR
		elif ph < 3.1: sp = c.spr
		elif ph < 4.2: sp = c.idle; oy = -roundf(sin((ph - 3.1) / 1.1 * PI) * 2)
		else:
			var beat = int((ph - 4.2) * 4); sp = c.danceR if beat % 2 else c.danceL; oy = 0.0 if beat % 2 else -1.0
		shadow_at(pos.x, pos.y, 10); blit(sp, pos.x - 7, pos.y - sp.h + oy); return
	var frame = int(P.anim * 8) % 4 if P.moving else 0
	P.dir = _dir_of(P.face)
	var s = _hero_sprite(P.dir, frame)
	shadow_at(pos.x, pos.y, 10); blit(s, pos.x - 7, pos.y - s.h - (1 if frame % 2 else 0))

func _dir_of(v: Vector2) -> String:
	if absf(v.x) > absf(v.y): return "right" if v.x > 0 else "left"
	return "up" if v.y < 0 else "down"

func _draw_building(b: Dictionary) -> void:
	var off = Vector2(3, 2)
	var sh = PackedVector2Array()
	for p in b.pts: sh.append(p + off)
	draw_colored_polygon(sh, Color(0, 0, 0, 0.28))
	var up = Vector2(0, -b.h)
	var win = U.c(A.pal.win)
	for w in b.walls:
		var col: Color = b.wall.darkened(0.35 - w.shade * 0.35)
		var a: Vector2 = w.a; var c: Vector2 = w.b
		draw_colored_polygon(PackedVector2Array([a, c, c + up, a + up]), col)
		draw_line(a + up, c + up, col.lightened(0.25), 1.0)
		draw_line(a, c, col.darkened(0.4), 1.0)
		# vertical boards (Swedish wooden houses) or brick lines
		var n = int(w.len / 3.0)
		for i in range(1, n):
			var q = a.lerp(c, float(i) / n)
			draw_line(q + Vector2(0, -0.5), q + up + Vector2(0, 1), col.darkened(0.12), 0.25)
		# windows, one row per floor
		var cnt = int(w.len / 11.0)
		var door: bool = w.get("door", false)
		for floor_i in b.lv + (1 if b.h > 40 else 0):
			var y0: float = 6.0 + floor_i * 9.0
			if y0 + 7 > b.h - 6: break
			for i in cnt:
				var f0 = (i + 0.5) / cnt
				if door and floor_i == 0 and absf(f0 - 0.5) < 0.18: continue
				var hw: float = 2.6 / w.len
				var p0 = a.lerp(c, f0 - hw); var p1 = a.lerp(c, f0 + hw)
				var q = PackedVector2Array([p0 + Vector2(0, -y0), p1 + Vector2(0, -y0), p1 + Vector2(0, -y0 - 6), p0 + Vector2(0, -y0 - 6)])
				draw_colored_polygon(q, Color(0.94, 0.92, 0.88))
				var g = PackedVector2Array([q[0] + Vector2(0.5, -0.5), q[1] + Vector2(-0.5, -0.5), q[2] + Vector2(-0.5, 0.5), q[3] + Vector2(0.5, 0.5)])
				draw_colored_polygon(g, win)
				draw_line((g[0] + g[1]) / 2, (g[2] + g[3]) / 2, Color(0.2, 0.16, 0.2), 0.5)
		if door:
			var p0 = a.lerp(c, 0.5 - 3.0 / w.len); var p1 = a.lerp(c, 0.5 + 3.0 / w.len)
			draw_colored_polygon(PackedVector2Array([p0, p1, p1 + Vector2(0, -12), p0 + Vector2(0, -12)]), Color("#4a2e1a"))
			draw_colored_polygon(PackedVector2Array([p0 + Vector2(0.6, 0), p1 + Vector2(-0.6, 0), p1 + Vector2(-0.6, -11), p0 + Vector2(0.6, -11)]), Color("#7a4a2a"))
			draw_circle(p1.lerp(p0, 0.25) + Vector2(0, -5.5), 0.5, Color("#ffd23f"))
			draw_line(p0 + Vector2(-1, 0.5), p1 + Vector2(1, 0.5), Color("#9a96b8"), 1.0)
	# roof
	draw_colored_polygon(b.roof, b.roofc.darkened(0.25))
	for poly in b.inner: draw_colored_polygon(poly, b.roofc)
	for s in b.stripes: draw_polyline(s, b.roofc.darkened(0.18), 0.5)
	var rl: PackedVector2Array = b.roof.duplicate(); rl.append(b.roof[0])
	draw_polyline(rl, b.roofc.darkened(0.5), 0.75)

func _draw_portal(p: Vector2) -> void:
	var cols = ["#ff7ac4", "#7a5cf0", "#6fe3ff", "#ffd23f"]; var k = int(t * 6)
	for i in 4:
		var s = 16.0 - i * 4
		R(cols[(i + k) % 4], p.x - s / 2, p.y - 8 - s / 2, s, s)
	for i in 4:
		var a = t * 3 + i * PI / 2
		R("#ffffff", roundf(p.x + cos(a) * 10), roundf(p.y - 8 + sin(a) * 10), 1, 1)

func _draw_water(view: Rect2) -> void:
	var pal: Dictionary = A.pal
	for ty in range(maxi(0, int(view.position.y / TS)), mini(A.h, int(view.end.y / TS) + 1)):
		for tx in range(maxi(0, int(view.position.x / TS)), mini(A.w, int(view.end.x / TS) + 1)):
			if tile_at(tx, ty) != "W": continue
			var x = tx * TS; var y = ty * TS
			var deep = tile_at(tx, ty + 1) == "W" and tile_at(tx, ty + 2) == "W"
			R(U.shade(pal.w1, -0.18) if deep else pal.w1, x, y, TS, TS)
			var o = int(t * 6 + tx * 5 + ty * 3) % 16
			R(U.shade(pal.w1, 0.35), x + o, y + 3, mini(4, 16 - o), 1); R(U.shade(pal.w1, 0.35), x + (o + 9) % 13, y + 10, 3, 1); R(U.shade(pal.w1, 0.22), x + (o + 4) % 14, y + 7, 2, 1)
			if (U.hash2(tx, ty) + int(t * 3)) % 9 == 0: R("#ffffff", x + U.hash2(ty, tx) % 13 + 1, y + U.hash2(tx + 1, ty) % 12 + 2, 1, 1)
			var b2 = tile_at(tx, ty + 1)
			if b2 != "W":
				var f = int(t * 4) % 4
				for xx in 16: if (xx + f + tx * 3) % 5 < 3: R("#eef3ff", x + xx, y + 14 + (xx + f) % 2, 1, 1)

func _draw_map() -> void:
	var view = Rect2(cam, Vector2(320, 240))
	draw_set_transform((-cam).round())
	draw_texture_rect(vp.get_texture(), Rect2(Vector2.ZERO, A.px), false)
	_draw_water(view)
	if A.get("tower", false): _draw_big_clock()
	if _exit_open():
		if A.exit.get("portal", false): _draw_portal(A.exit.pos)
		else:
			var p: Vector2 = A.exit.pos
			R("#2a2233", p.x - 1, p.y - 18, 2, 18); R("#3b2f4f", p.x - 14, p.y - 26, 28, 10); R("#ffd23f", p.x - 14, p.y - 26, 28, 1)
			txt(A.exit.get("label", "->"), p.x, p.y - 24, "#ffd23f", 8, "center")
	var vis = view.grow(80)
	for pr in A.props:
		if pr.tree and vis.has_point(Vector2(pr.x, pr.base)): shadow_at(pr.x + pr.s.w / 2, pr.base, 24)
	var ents = []
	for pr in A.props:
		if vis.has_point(Vector2(pr.x + pr.s.w / 2, pr.base)): ents.append([pr.base, 0, pr])
	for b in A.buildings:
		if b.x1 > vis.position.x and b.x0 < vis.end.x and b.base > vis.position.y and b.top < vis.end.y: ents.append([b.base, 1, b])
	for o in A.objs:
		if o.k != "lamp": ents.append([o.pos.y, 2, o])
	for n in A.npcs: if not n.get("hide", false): ents.append([n.pos.y, 3, n])
	for id in actors: ents.append([actors[id].pos.y, 7, actors[id]])
	for e in map_enemies: ents.append([e.pos.y, 4, e])
	var bh = _boss_here()
	if bh: ents.append([bh.pos.y, 5, bh])
	ents.append([P.pos.y, 6, null])
	ents.sort_custom(func(a, b): return a[0] < b[0])
	for e in ents:
		match e[1]:
			0:
				var pr: Dictionary = e[2]; var a = 1.0
				if pr.tree and P.pos.y < pr.base - 2 and P.pos.y > pr.y + 10 and P.pos.x > pr.x + 3 and P.pos.x < pr.x + pr.s.w - 3: a = 0.5
				blit(pr.s, pr.x, pr.y, 1.0, a)
			1: _draw_building(e[2])
			2: _draw_obj(e[2])
			3:
				var n: Dictionary = e[2]; var s: Dictionary = Art.npcs[n.k].spr
				if Art.npcs[n.k].get("shadow", false):
					var sc: float = Art.npcs[n.k].scale; var bob = sin(t * 1.7 + n.pos.x * 0.37) * 0.8
					draw_texture_rect(s.tex, Rect2(n.pos.x - s.w * sc / 2, n.pos.y - s.h * sc + bob, s.w * sc, s.h * sc), false, Art.npcs[n.k].tint)
					var ey = n.pos.y - s.h * sc * 0.78 + bob
					draw_rect(Rect2(n.pos.x - 2.5 * sc, ey, 1.5, 1), Color(0.75, 0.97, 1.0, 0.85)); draw_rect(Rect2(n.pos.x + 1.0 * sc, ey, 1.5, 1), Color(0.75, 0.97, 1.0, 0.85))
					continue
				var hop = 0.0
				if Art.npcs[n.k].get("animal", false): hop = -absf(sin(t * 3 + n.pos.x)) * 1.5
				elif n.k == "jogger": hop = -absf(sin(t * 9)) * 2.5
				shadow_at(n.pos.x, n.pos.y, 10); blit(s, n.pos.x - s.w / 2, roundf(n.pos.y - s.h + hop))
			4:
				var en: Dictionary = e[2]; var s: Dictionary = Art.enemies[en.g[0]]
				shadow_at(en.pos.x, en.pos.y, 10); blit(s, en.pos.x - s.w / 2, en.pos.y - s.h + roundf(sin(t * 4 + en.home.x) * 1.5))
				if P.pos.distance_to(en.pos) < 60: txt("!", en.pos.x, en.pos.y - s.h - 10, "#ffd23f", 8, "center")
			5: _draw_boss_map(e[2])
			6:
				if not hide_cozmo:
					no_shadow = G.flags.has("alone")   # in the Void, Cozmo has no shadow at all
					_draw_murk(P.pos); _draw_cozmo(P.pos); _draw_shade(P.pos, true); _draw_swing(P.pos); _draw_thought(P.pos); _draw_emote("cozmo", P.pos)
					no_shadow = false
			7: _draw_actor(e[2])
	_draw_poof()
	for n in P.notes:
		if n.t < 0: continue
		var c = U.c(n.c); c.a = clampf(1.4 - n.t, 0, 1)
		var x: float = roundf(n.x + sin(n.t * 6) * 3); var y: float = roundf(n.y)
		draw_rect(Rect2(x, y + 4, 3, 2), c); draw_rect(Rect2(x + 2, y, 1, 5), c); draw_rect(Rect2(x + 3, y, 2, 1), c); draw_rect(Rect2(x + 4, y + 1, 1, 1), c)
	draw_set_transform(Vector2.ZERO)

func _draw_obj(o: Dictionary) -> void:
	var x: float = o.pos.x - 8; var y: float = o.pos.y - 12
	match o.k:
		"sign":
			shadow_at(o.pos.x, o.pos.y, 12)
			R("#4a2c18", x + 7, y + 9, 2, 7); R("#2e1a0e", x + 1, y + 1, 14, 10); R("#a8743f", x + 2, y + 2, 12, 8); R("#c48a52", x + 2, y + 2, 12, 1)
			R("#8a5a34", x + 2, y + 6, 12, 1); R("#3a2414", x + 4, y + 3, 8, 1); R("#3a2414", x + 4, y + 5, 6, 1); R("#3a2414", x + 4, y + 8, 7, 1)
		"bench":
			shadow_at(o.pos.x, o.pos.y, 16)
			R("#2a2233", x + 1, y + 5, 1, 7); R("#2a2233", x + 14, y + 5, 1, 7); R("#7a4a2a", x + 2, y + 4, 12, 2); R("#9c6438", x + 2, y + 4, 12, 1)
			R("#7a4a2a", x + 2, y + 7, 12, 1); R("#7a4a2a", x + 1, y + 9, 14, 2); R("#b07a48", x + 1, y + 9, 14, 1); R("#2a2233", x + 2, y + 11, 2, 4); R("#2a2233", x + 12, y + 11, 2, 4)

func _draw_boss_map(b: Dictionary) -> void:
	var d: Dictionary = Data.BOSSES[b.k]
	var w: float = d.size[0] * d.ms; var h: float = d.size[1] * d.ms
	draw_boss(b.k, b.pos.x - w / 2, b.pos.y - h, d.ms, 1.0, self)

## Bosses are shared between the map and battles.
func draw_boss(k: String, x: float, y: float, s: float, a: float, ci: CanvasItem) -> void:
	match k:
		"rondell48":
			blit(Art.bosses.r48, x, y, s, a, ci)
			var cols = ["#ff4d6d", "#ffd23f", "#6fe3ff", "#ff7ac4"]
			for i in 4:
				var ang = t * 1.8 + i * PI / 2; var c = U.c(cols[i]); c.a = a
				ci.draw_rect(Rect2(roundf(x + 15 * s + cos(ang) * 11.5 * s - 1.5 * s), roundf(y + 15 * s + sin(ang) * 11.5 * s - s), 3 * s, 2 * s), c)
			R("#ffd23f", x + 24 * s, y - 3 * s, 9 * s, 7 * s, ci); R("#2a2233", x + 28 * s, y + 4 * s, s, 5 * s, ci)
			if s >= 2: txt("48", x + 28.5 * s, y - s, "#2a2233", 8, "center", ci)
		"stormas":
			blit(Art.bosses.stormas, x, y, s, a, ci)
		"ismaskin":
			blit(Art.bosses.ismaskin, x, y + roundf(sin(t * 9.0) * 0.5) * s, s, a, ci)
			for i in 3:   # exhaust puffs
				var ph = fmod(t * 0.9 + i * 0.33, 1.0)
				ci.draw_circle(Vector2(x + 2 * s - ph * 6 * s, y + 6 * s - ph * 8 * s), (1.0 + ph * 2.0) * s * 0.6, Color(0.9, 0.95, 1.0, (1.0 - ph) * 0.5 * a))
		"klipp":
			blit(Art.npcs.klipp.spr, x, y, s, a, ci)
		"umbra": _draw_umbra(ci, x, y, s, a, 1.0)
		"pendel":
			var col = func(h: String) -> Color:
				var c = U.c(h); c.a = a; return c
			ci.draw_rect(Rect2(x - 2 * s, y + 14 * s, 3 * s, 8 * s), col.call("#2a3d7a")); ci.draw_rect(Rect2(x + 17 * s, y + 14 * s, 3 * s, 8 * s), col.call("#2a3d7a"))
			ci.draw_rect(Rect2(x - 2 * s, y + 22 * s, 3 * s, 2 * s), col.call("#fff3d6")); ci.draw_rect(Rect2(x + 17 * s, y + 22 * s, 3 * s, 2 * s), col.call("#fff3d6"))
			ci.draw_rect(Rect2(x + 4 * s, y + 29 * s, 4 * s, 2 * s), col.call("#1b1430")); ci.draw_rect(Rect2(x + 10 * s, y + 29 * s, 4 * s, 2 * s), col.call("#1b1430"))
			blit(Art.bosses.pendel_body, x, y + 11 * s, s, a, ci)
			var cx = x + 9 * s; var cy = y + 20 * s; var jit = sin(t * 14) * 0.06
			_line_pix(ci, cx, cy, -PI / 2 + (47.0 / 60.0) * TAU + jit, 7 * s, s, col.call("#1b1430"))
			_line_pix(ci, cx, cy, -PI / 2 + ((4 + 47.0 / 60.0) / 12.0) * TAU, 4.5 * s, s, col.call("#d64545"))
			blit(Art.bosses.pendel_head, x, y + roundf(sin(t * 2)) * s, s, a, ci)

func _line_pix(ci: CanvasItem, cx: float, cy: float, a: float, len: float, s: float, col: Color) -> void:
	var i = 0.0
	while i < len:
		ci.draw_rect(Rect2(roundf(cx + cos(a) * i - s / 2), roundf(cy + sin(a) * i - s / 2), s, s), col); i += maxf(1, s * 0.8)

func _draw_big_clock() -> void:
	var cx = 160.0; var cy = 32.0; var r = 14.0
	draw_circle(Vector2(cx, cy), r, U.c("#ffd23f")); draw_circle(Vector2(cx, cy), r - 2, U.c("#fff3d6"))
	for i in 12:
		var a = i * PI / 6; R(U.INK, roundf(cx + cos(a) * 10), roundf(cy + sin(a) * 10), 1, 1)
	_line_pix(self, cx, cy, -PI / 2 + (47.0 / 60.0) * TAU + sin(t * 12) * 0.04, 11, 1, U.INK)
	_line_pix(self, cx, cy, -PI / 2 + ((4 + 47.0 / 60.0) / 12.0) * TAU, 7, 2, U.c("#d64545"))
	txt("4:47", cx, cy + 18, "#ffd23f", 8, "center")

# ---------------------------------------------------------------- lights, weather, UI layers
func _draw_lights() -> void:
	if state != "map" or A.is_empty(): return
	lights_node.draw_set_transform((-cam).round())
	for l in A.lights:
		var a: float = l.a
		if l.get("pulse", false): a *= 0.75 + 0.25 * sin(t * 4)
		if l.get("flicker", false): a *= 0.8 + 0.2 * sin(t * 13 + l.p.x) * sin(t * 7 + l.p.y)
		var c: Color = l.c; c.a = a
		lights_node.draw_texture_rect(light_tex, Rect2(l.p - Vector2(l.r, l.r), Vector2(l.r * 2, l.r * 2)), false, c)

func _draw_overlay() -> void:
	if state != "map" or A.is_empty(): return
	var o = overlay_node
	var fx: String = A.get("fx", "")
	for i in 40:
		var s1 = fmod(i * 0.6180339 + 0.13, 1.0); var s2 = fmod(i * 0.7548776 + 0.41, 1.0)
		match fx:
			"snow":
				var x = fposmod(s1 * 320 + t * (6 + s2 * 8) + sin(t * 0.8 + i) * 6, 320); var y = fmod(s2 * 240 + t * (14 + s1 * 12), 240)
				var z = 1.5 if s1 > 0.75 else 1.0
				o.draw_rect(Rect2(x, y, z * (1.0 if s2 > 0.5 else 0.5) + 0.5, z * (1.0 if s2 > 0.5 else 0.5) + 0.5), Color(1, 1, 1, 0.75))
			"fireflies":
				if i < 18:
					var x = s1 * 320 + sin(t * 0.7 + i) * 14; var y = s2 * 240 + cos(t * 0.9 + i * 2) * 10; var a = 0.5 + 0.5 * sin(t * 3 + i * 1.7)
					o.draw_rect(Rect2(roundf(x) - 1, roundf(y) - 1, 3, 3), Color(0.78, 1, 0.42, a * 0.25)); o.draw_rect(Rect2(roundf(x), roundf(y), 1, 1), Color(0.78, 1, 0.42, a))
			"leaves":
				if i < 14:
					var x = fmod(s1 * 320 + t * (10 + s2 * 8), 320); var y = fmod(s2 * 240 + t * (12 + s1 * 6), 240); var f = int(t * 4 + i) % 2
					o.draw_rect(Rect2(roundf(x), roundf(y), 2 if f else 1, 1 if f else 2), U.c("#ff9ec7" if i % 2 else "#ffb04d"))
			"motes":
				if i < 24:
					var x = fposmod(s1 * 320 + sin(t * 0.3 + i) * 20, 320); var y = fposmod(s2 * 240 - t * (3 + s1 * 3), 240)
					o.draw_rect(Rect2(roundf(x), roundf(y), 1, 1), Color(1, 0.82, 0.25, 0.35 + 0.25 * sin(t * 2 + i)))
	var tint: Array = A.get("tint", [])
	if tint.size() == 2:
		for k in 8:   # vertical tint gradient in bands
			var c = U.c(tint[0]).lerp(U.c(tint[1]), k / 7.0)
			o.draw_rect(Rect2(0, k * 30, 320, 30), c)
	o.draw_texture_rect(vignette_tex, Rect2(0, 0, 320, 240), false)

func _draw_ui() -> void:
	var ci = ui_node
	if state == "map":
		if banner and D == null:
			var a = minf(1.0, banner.t); var w: float = U.text_width(banner.text) + 24
			ci.draw_rect(Rect2(160 - w / 2, 10, w, 22), Color(0, 0, 0, a)); ci.draw_rect(Rect2(160 - w / 2, 10, w, 2), Color(1, 0.82, 0.25, a)); ci.draw_rect(Rect2(160 - w / 2, 30, w, 2), Color(1, 0.82, 0.25, a))
			txt(banner.text, 160, 17, Color(1, 1, 1, a), 8, "center", ci)
		if cine: _draw_cinema(ci)
		if D == null and banner == null and CS == null: txt("%d kr" % G.money, 314, 6, "#ffd23f", 8, "right", ci)
		if D: _draw_dialog(ci)
	if fade: ci.draw_rect(Rect2(0, 0, 320, 240), Color(0, 0, 0, clampf(fade.a, 0, 1)))

# ================================================================ title / end / game over
var title_page = ""        # "" | "controls" | "credits"

func _title_opts() -> Array:
	var o = ["NEW GAME"]
	if has_save(): o.append("CONTINUE")
	o.append_array(["CONTROLS", "CREDITS"])
	return o

func _update_title() -> void:
	Snd.play("title")
	if title_page != "":
		if pressed.a or pressed.b: Snd.sfx("back"); title_page = ""
		return
	var o = _title_opts()
	if pressed.up: title_sel = (title_sel + o.size() - 1) % o.size(); Snd.sfx("move")
	if pressed.down: title_sel = (title_sel + 1) % o.size(); Snd.sfx("move")
	if pressed.a:
		Snd.sfx("ok")
		match o[title_sel % o.size()]:
			"CONTINUE": fade_to(load_game, 2.0)
			"CONTROLS": title_page = "controls"
			"CREDITS": title_page = "credits"
			_: fade_to(func(): new_game(); state = "map"; go_area(0), 2.0)

func _stars(col: Color) -> void:
	for i in 60:
		var x = fmod(i * 97.13, 320.0); var y = fmod(i * 53.71, 240.0); var p = fmod(i * 1.7, 6.0)
		var c = col; c.a = 0.3 + 0.7 * absf(sin(t * 1.5 + p))
		draw_rect(Rect2(x, y, 1 if p > 3 else 0.5, 1 if p > 3 else 0.5), c)

## The skyline of Bålsta: houses, a church spire, trees and lit windows.
func _skyline(base_y: float, col: Color, win: Color, seed_v: int, scroll: float) -> void:
	var r = U.Rng.new(seed_v)
	var x = -fposmod(scroll, 360.0) - 40
	while x < 360:
		var kind = r.f()
		if kind < 0.18:      # a pine
			var h = 18 + r.f() * 14
			draw_colored_polygon(PackedVector2Array([Vector2(x, base_y), Vector2(x + 7, base_y - h), Vector2(x + 14, base_y)]), col)
			x += 10
		elif kind < 0.24:    # the church with its spire
			draw_rect(Rect2(x, base_y - 22, 16, 22), col)
			draw_colored_polygon(PackedVector2Array([Vector2(x + 3, base_y - 22), Vector2(x + 8, base_y - 48), Vector2(x + 13, base_y - 22)]), col)
			draw_rect(Rect2(x + 7.5, base_y - 54, 1, 6), col); draw_rect(Rect2(x + 6, base_y - 52, 4, 1), col)
			draw_rect(Rect2(x + 6, base_y - 16, 4, 6), win)
			x += 20
		else:                # a house with a pitched roof
			var w = 18 + r.f() * 22; var h = 12 + r.f() * 16
			draw_rect(Rect2(x, base_y - h, w, h), col)
			draw_colored_polygon(PackedVector2Array([Vector2(x - 2, base_y - h), Vector2(x + w / 2, base_y - h - 7 - r.f() * 4), Vector2(x + w + 2, base_y - h)]), col)
			if r.f() < 0.5: draw_rect(Rect2(x + w * 0.7, base_y - h - 9, 3, 6), col)   # chimney
			var wx = x + 3
			while wx < x + w - 5:
				if r.f() < 0.55:
					var flick = 0.75 + 0.25 * sin(t * 2.0 + wx)
					var c = win; c.a *= flick
					draw_rect(Rect2(wx, base_y - h + 4, 3, 3), c)
				wx += 6
			x += w + 3 + r.f() * 6

func _draw_train(x: float, y: float) -> void:
	for car in 3:
		var cx = x + car * 62
		R("#c83a3a", cx, y, 58, 20); R("#e05050", cx, y, 58, 3); R("#2a2233", cx, y + 17, 58, 3)
		R("#ffffff", cx, y + 12, 58, 1.5)
		for w in 5:
			var f = 0.7 + 0.3 * sin(t * 3 + w + car)
			R(Color(1, 0.9, 0.6, f), cx + 4 + w * 11, y + 5, 7, 5)
		R("#2a2233", cx + 6, y + 20, 8, 3); R("#2a2233", cx + 44, y + 20, 8, 3)
	R("#c83a3a", x - 8, y + 4, 8, 16); R("#ffe9a8", x - 7, y + 7, 4, 4)
	draw_texture_rect(light_tex, Rect2(x - 40, y - 4, 40, 28), false, Color(1, 0.9, 0.6, 0.35))

func _draw_title() -> void:
	# sky, moon, stars
	for k in 16: draw_rect(Rect2(0, k * 10, 320, 10), U.c("#05030f").lerp(U.c("#3a1a5a"), k / 15.0))
	_stars(Color.WHITE)
	draw_circle(Vector2(292, 92), 10, U.c("#fff3d6")); draw_circle(Vector2(297, 89), 9, U.c("#2a1450"))
	draw_texture_rect(light_tex, Rect2(262, 62, 60, 60), false, Color(1, 0.95, 0.8, 0.12))
	# far and near skyline of Bålsta (slowly drifting)
	_skyline(146, U.c("#1d1238"), Color(1, 0.85, 0.55, 0.55), 7, t * 3)
	_skyline(152, U.c("#150c2a"), Color(1, 0.8, 0.45, 0.85), 21, t * 7)
	# platform with lamps and the frozen station clock
	R("#241a3c", 0, 152, 320, 88); R("#3a2a63", 0, 152, 320, 2); R("#ffd23f", 0, 154, 320, 1)
	for lx in [40.0, 280.0]:
		blit(Art.lamp(), lx - 7, 108)
		draw_texture_rect(light_tex, Rect2(lx - 34, 92, 68, 68), false, Color(1, 0.86, 0.55, 0.18))
	R("#2a2233", 79, 120, 2, 34); draw_circle(Vector2(80, 116), 8, U.c("#2a3d7a")); draw_circle(Vector2(80, 116), 6.6, U.c("#fff3d6"))
	_line_pix(self, 80, 116, -PI / 2 + (47.0 / 60.0) * TAU + sin(t * 10) * 0.05, 5, 1, U.INK)
	_line_pix(self, 80, 116, -PI / 2 + ((4 + 47.0 / 60.0) / 12.0) * TAU, 3.5, 1, U.c("#d64545"))
	# rails and a train that rolls past now and then, glitching as time stutters
	var rx = -fmod(t * 30, 24.0)
	while rx < 320: R("#3a2a50", roundf(rx), 196, 4, 22); rx += 24
	R("#c9c6d6", 0, 200, 320, 1); R("#c9c6d6", 0, 212, 320, 1)
	var cycle = fmod(t, 14.0)
	if cycle < 6.0:
		var tx = 340 - cycle * 95
		if int(t * 12) % 9 == 0: tx += randf_range(-3, 3)    # glitch
		_draw_train(tx, 190)
	# Cozmo on the platform, looking around now and then
	var c: Dictionary = Art.cozmo
	var ph = fmod(t, 6.0)
	var sp: Dictionary = c.lookL if ph < 1.0 else (c.lookR if ph < 2.0 else (c.idle if ph < 2.4 else c.spr))
	g_shadow(160, 172)
	blit(sp, 146, 120, 2)
	# snow
	for i in 40:
		var s1 = fmod(i * 0.6180339 + 0.13, 1.0); var s2 = fmod(i * 0.7548776 + 0.41, 1.0)
		var x = fposmod(s1 * 320 + t * (6 + s2 * 8) + sin(t * 0.8 + i) * 6, 320); var y = fmod(s2 * 240 + t * (14 + s1 * 12), 240)
		draw_rect(Rect2(x, y, 1, 1), Color(1, 1, 1, 0.7))
	# logo
	var bob = roundf(sin(t * 1.6) * 1.5)
	txt("BÅLSTARUNE+", 162, 22 + bob, "#3a1a5a", 20, "center"); txt("BÅLSTARUNE+", 163, 21 + bob, "#e05aa8", 20, "center"); txt("BÅLSTARUNE+", 160, 18 + bob, "#ffd23f", 20, "center")
	txt("CHAPTER 1: 4:47 PM", 160, 48, "#c9b8ff", 8, "center")
	txt("Time stopped at 4:47. Cozmo is late.", 160, 62, "#a596cc", 6, "center")
	if title_page == "controls": _title_page("CONTROLS", [["Arrows / WASD", "move, choose"], ["Z / Enter", "talk, read, OK"], ["X / Esc", "back"], ["Space", "dance!"], ["M", "sound on/off"], ["Gamepad", "D-pad, A, B, Y"]])
	elif title_page == "credits": _title_page("CREDITS", [["Game", "Bålstarune+"], ["Map", "OpenStreetMap contributors"], ["Font", "Press Start 2P (OFL)"], ["Made in", "Godot 4"], ["Home", "Bofinksvägen, Bålsta"]])
	else: _title_menu()
	txt("v0.3   Map data (c) OpenStreetMap contributors", 160, 231, "#5a4a80", 6, "center")

func g_shadow(x: float, y: float) -> void:
	draw_texture_rect(light_tex, Rect2(x - 18, y - 4, 36, 8), false, Color(0, 0, 0, 0.45))

func _title_menu() -> void:
	var o = _title_opts()
	var h = o.size() * 12 + 10
	var cx = 258.0; var cy = 128.0
	R(Color(0.03, 0.02, 0.08, 0.85), cx - 52, cy - h / 2, 104, h); R("#ffd23f", cx - 52, cy - h / 2, 104, 1); R("#3a2a63", cx - 52, cy + h / 2 - 1, 104, 1)
	for i in o.size():
		var sel = title_sel % o.size() == i
		var y = cy - h / 2 + 6 + i * 12
		if sel: R(U.c(Data.HERO.col), cx - 48, y - 2, 96, 11)
		txt(o[i], cx, y, "#0b0618" if sel else "#c9b8ff", 8, "center")
	if int(t * 2) % 2: txt("Z / Enter to choose", 160, 76, "#ffffff", 6, "center")

func _title_page(title: String, rows: Array) -> void:
	R(Color(0.03, 0.02, 0.08, 0.9), 40, 84, 240, 132); R("#ffd23f", 40, 84, 240, 1); R("#ffd23f", 40, 215, 240, 1)
	txt(title, 160, 92, "#ffd23f", 8, "center")
	for i in rows.size():
		txt(rows[i][0], 54, 110 + i * 15, "#8affc1", 6, "left"); txt(rows[i][1], 150, 110 + i * 15, "#ffffff", 6, "left")
	if int(t * 2) % 2: txt("Z / X: back", 160, 204, "#a596cc", 6, "center")

func _update_gameover() -> void:
	Snd.play("gameover")
	if pressed.a and fade == null:
		Snd.sfx("ok"); fade_to(func():
			G.hp = Data.HERO.max; state = "map"; go_area(G.check.area, Vector2(G.check.x, G.check.y)), 2.0)

func _draw_gameover() -> void:
	R("#000000", 0, 0, 320, 240); _stars(U.c("#6b6080"))
	txt("THE EVENING", 160, 70, "#ff4d6d", 16, "center"); txt("GOT TOO LONG...", 160, 94, "#ff4d6d", 16, "center")
	txt("You fall asleep on a train that never leaves.", 160, 136, "#a596cc", 8, "center")
	if int(t * 2) % 2: txt("Z: try again", 160, 180, "#ffd23f", 8, "center")

func _update_end() -> void:
	Snd.play("end")
	if pressed.a and fade == null: fade_to(func(): state = "title"; title_sel = 0; Snd.play(null), 2.0)

func _draw_end() -> void:
	R("#0b0618", 0, 0, 320, 240); _stars(Color.WHITE)
	txt("END OF CHAPTER 1", 160, 26, "#ffd23f", 12, "center"); txt("The time is 4:48.", 160, 48, "#a596cc", 8, "center")
	blit(Art.cozmo.spr, 110, 64, 2)
	draw_boss("pendel", 240, 74, 1, 1.0, self)
	txt("Spared: %d   Defeated: %d" % [G.spared, G.killed], 160, 126, "#ffffff", 8, "center")
	txt("King Pendel has fika every Tuesday." if G.flags.get("ending", "") == "spared" else "King Pendel waits on the platform.", 160, 142, "#fff2a8", 8, "center")
	txt("Nobody got hurt. Nice one!" if G.killed == 0 else "Bålsta is saved. Sort of.", 160, 156, "#8affc1", 8, "center")
	txt("Chapter 2: \"Replacement Bus Service\"", 160, 184, "#a596cc", 8, "center"); txt("coming... maybe.", 160, 196, "#a596cc", 8, "center")
	if int(t * 2) % 2: txt("Z: back to title", 160, 220, "#ffd23f", 8, "center")

# ================================================================ debug (used for screenshots): -- area=N x=.. y=.. shot=path frames=N
var _dbg = {}
var _dbg_n = 0

## Debug: prints whether the boss, cutscene spot, NPCs and exit can be reached on foot from the start.
func _dbg_reach() -> void:
	var st = _tile_of(P.pos); var seen = {st: true}; var q = [st]
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n2 = c + d
			if seen.has(n2) or n2.x < 0 or n2.y < 0 or n2.x >= A.w or n2.y >= A.h or not walkable(n2.x, n2.y): continue
			seen[n2] = true; q.append(n2)
	var near = func(p: Vector2) -> bool:
		var tt = _tile_of(p)
		for dy in range(-2, 3):
			for dx in range(-2, 3): if seen.has(tt + Vector2i(dx, dy)): return true
		return false
	print("AREA ", A.name, " start ", P.pos, " reachable tiles ", seen.size())
	if A.has("boss"): print("  boss ", A.boss.pos, " ", near.call(A.boss.pos))
	if A.has("cutscene"): print("  cutscene ", A.cutscene.pos, " ", near.call(A.cutscene.pos))
	if A.has("exit"): print("  exit ", A.exit.pos, " ", near.call(A.exit.pos))
	for n in A.npcs: print("  npc ", n.k, " ", n.pos, " ", near.call(n.pos))
	for e in map_enemies: print("  enemy ", e.g, " ", e.pos, " ", near.call(e.pos))
func _debug_args(args: PackedStringArray) -> void:
	for a in args:
		var kv = a.split("=")
		if kv.size() == 2: _dbg[kv[0]] = kv[1]
	if _dbg.has("area"):
		new_game(); G.flags["enter" + _dbg.area] = 1
		go_area(int(_dbg.area), Vector2(float(_dbg.get("x", -1)), float(_dbg.get("y", -1))))
		state = "map"; banner = null; D = null
		if _dbg.has("loaf"): G.loaf = true
		if _dbg.has("murk"): G.flags.murk = 1; P.idle = float(_dbg.murk) if float(_dbg.murk) > 1 else 6.0; murk_up = 1.0; shade_up = 1.0
		if _dbg.has("possess"): G.flags.murk = 1; P.idle = POSSESS_AT + float(_dbg.possess)
		if _dbg.has("think"): G.flags.murk = 1; thought = {"text": "...just bonk it.", "t": float(_dbg.think), "answer": "(Stop it, brain.)"}
		if _dbg.has("murktalk"): G.flags.murk = 1; start_dialog([["Murk", "Hey Shade. Shade. Shaaade."]]); D.typer.n = 999
		if _dbg.has("lift"): P.lift = float(_dbg.lift)
		if _dbg.has("swing"): P.swing = SWING_TIME * (1.0 - float(_dbg.swing)); P.face = Vector2(1, 0)
		if _dbg.has("mlift"): G.flags.murk = 1; P.mlift = float(_dbg.mlift); P.idle = 6.0
		if _dbg.has("sing"): _sing()
		if _dbg.has("stab"): G.flags.murk = 1; G.flags.knife = 1; P.swing = SWING_TIME * 0.7 * (1.0 - float(_dbg.stab)); P.knife = true; P.face = Vector2(1, 0)
		if _dbg.has("shade"): shade_up = 1.0; P.idle = float(_dbg.shade); shade_lean = 1.0 if (P.idle > 13 and P.idle < 23) else 0.0; shade_horn = 1.0 if (P.idle > 23.5 and P.idle < 29) else 0.0
		if _dbg.has("shadetalk"): start_dialog([["Shade", "Testing my face.", _dbg.shadetalk]]); D.typer.n = 999
		if _dbg.has("d2"): P.dance2 = 3.6; P.d2t = float(_dbg.d2); P.d2beat = -1
		if _dbg.has("knife"): G.flags.knife = 1; G.flags.murk = 1
		if _dbg.has("battle"): start_battle([_dbg.battle], {"on_end": func(_r): pass})
		if _dbg.has("act"): B.anim = {"kind": _dbg.act, "t": float(_dbg.get("at", 0.0))}
		if _dbg.has("pats"): start_battle(["boss:" + _dbg.get("boss2", "klipp")], {"boss": true, "boss_key": _dbg.get("boss2", "klipp"), "pats": _dbg.pats.split(","), "on_end": func(_r): pass})
		if _dbg.has("dodge") and B: B._start_dodge(); B.inv = 999.0
		if _dbg.has("boss"): start_battle(["boss:" + _dbg.boss], {"boss": true, "boss_key": _dbg.boss, "on_end": func(_r): pass})
		if _dbg.has("say"): start_dialog([["Cozmo", "Testing, testing. Is this thing on?", _dbg.say]]); D.typer.n = 999
		if _dbg.has("idle"): P.idle = float(_dbg.idle)
		if _dbg.has("reach"): _dbg_reach()
		if _dbg.has("flags"):
			for fl in _dbg.flags.split(","): G.flags[fl] = 1
		if _dbg.has("klippn"): G.flags.klipp_n = int(_dbg.klippn)
		if _dbg.has("cs"):
			match _dbg.cs:
				"restaurant": G.flags.erase("gone_dinner"); _restaurant_scene()
				"cinema": _cinema_scene()
				"klipp": _klipp_encounter(false)
				"klippfinal": _klipp_encounter(true)
				"abduct": _void_abduction()
				"summit": _summit_scene()
	if _dbg.has("shot"):
		var frames = int(_dbg.get("frames", 40))
		await get_tree().process_frame
		for i in frames: await get_tree().process_frame
		var img = get_viewport().get_texture().get_image()
		img.save_png(_dbg.shot)
		get_tree().quit()
