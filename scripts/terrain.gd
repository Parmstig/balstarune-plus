extends Node2D
## Paints an area's ground once into a SubViewport (the game then shows it as one big texture).
## Coordinates are game pixels; the node is scaled 4x so details can be 1/4 of a game pixel.

const TS := 16.0
var area: Dictionary
var map: Dictionary       # {w, h, tiles, vec}
var pal: Dictionary

func setup(a: Dictionary, m: Dictionary) -> void:
	area = a; map = m; pal = a.get("pal", {})
	queue_redraw()

func R(col, x: float, y: float, w: float, h: float) -> void:
	draw_rect(Rect2(x, y, w, h), U.c(col))

func tile(x: int, y: int) -> String:
	if y < 0 or y >= map.h or x < 0 or x >= map.w: return "#"
	return map.tiles[y][x]

func _draw() -> void:
	if map.is_empty(): return
	if area.get("tower", false): _draw_tower(); return
	if area.get("interior", "") == "restaurant": _draw_restaurant(); return
	if area.get("interior", "") == "void": _draw_void(); return
	if area.get("interior", "") == "city": _draw_void(); _draw_city(); return
	if area.get("interior", "") == "spire": _draw_spire(); return
	for ty in map.h:
		for tx in map.w: _ground(tile(tx, ty), tx, ty)
	var v: Dictionary = map.vec
	for f in v.fields: _poly(f, pal.field, 0.0)
	for f in v.forests: _poly(f, pal.forest, 0.0, 0.55)
	for f in v.pitches: _pitch(f)
	for f in v.plazas: _poly(f, pal.plaza, -0.25)
	for p in v.paths: _line(p.pts, p.w * TS, pal.path, U.shade(pal.path, -0.25), false)
	for p in v.platforms: _line(p.pts, p.w * TS, pal.plaza, U.shade(pal.plaza, -0.3), false)
	var roads: Array = v.roads.duplicate()
	roads.sort_custom(func(a, b): return a.w < b.w)
	for r in roads: _line(r.pts, r.w * TS + 1.5, pal.roadE, pal.roadE, false)
	for r in roads: _line(r.pts, r.w * TS, pal.road, pal.road, r.w * TS > 30)
	for r in v.rails: _rail(r.pts, r.w * TS)
	# a sand/water edge pass on top of everything so the shoreline reads clearly
	for ty in map.h:
		for tx in map.w:
			if tile(tx, ty) == "S" and tile(tx, ty - 1) == "W":
				for xx in 16:
					if (xx + tx) % 4: R("#eef3ff", tx * TS + xx, ty * TS, 1, 1)

# ---------------------------------------------------------------- ground tiles
func _ground(ch: String, tx: int, ty: int) -> void:
	var x = tx * TS; var y = ty * TS
	var r = U.rng(tx, ty)
	match ch:
		"S":
			R(pal.sand, x, y, TS, TS)
			for k in 2:
				var yy = 4 + k * 7 + int(r.f() * 2)
				for xx in 16:
					if (xx + ty * 3 + k * 5) % 6 < 3: R(pal.sand2, x + xx, y + yy + ((xx >> 2) & 1), 1, 1)
			for i in 30: R(U.shade(pal.sand, 0.25 if r.f() < 0.5 else -0.15), x + r.f() * 16, y + r.f() * 16, 0.25, 0.25)
			if r.f() < 0.15:
				var a = 2 + r.f() * 11; var b = 2 + r.f() * 11
				R("#ffb0c8", x + a, y + b, 2, 1); R("#ffd8e4", x + a, y + b + 1, 2, 1)
		"W":
			R(pal.w1, x, y, TS, TS)
		"_":
			_paving(x, y, tx, ty, pal.plaza)
		"A", "P", "=":
			_grass(x, y, r, pal.g1, pal.g2)   # the road/path/rail lines are drawn on top
		"f":
			R(pal.field, x, y, TS, TS)
			for k in 4: R(U.shade(pal.field, -0.15), x, y + 2 + k * 4, TS, 1)
			for i in 10: R(U.shade(pal.field, 0.2), x + r.f() * 16, y + r.f() * 16, 0.5, 1)
		"g":
			R(pal.pitch, x, y, TS, TS)
			if tx % 2: R(U.shade(pal.pitch, 0.06), x, y, TS, TS)
		_:
			_grass(x, y, r, pal.g1, pal.g2)
			if area.get("shrooms", false) and r.f() < 0.09:
				var a = 3 + r.f() * 10; var b = 4 + r.f() * 9
				R("#ff7ac4", x + a - 1, y + b, 3, 1); R("#ffd0ea", x + a, y + b - 1, 1, 1); R("#f4f0ff", x + a, y + b + 1, 1, 2)

func _grass(x: float, y: float, r: U.Rng, g1, g2) -> void:
	R(g1, x, y, TS, TS)
	var dk = U.shade(g1, -0.22); var lt = U.c(g2)
	for i in 12: R(lt if r.f() < 0.5 else dk, x + r.f() * 16, y + r.f() * 16, 1, 1 if r.f() < 0.6 else 2)
	for i in 34:   # thin blades of grass at full resolution
		var bx = x + floorf(r.f() * 63) / 4.0; var by = y + floorf(r.f() * 58) / 4.0; var bh = (3 + floorf(r.f() * 4)) / 4.0
		R(U.shade(g1, -0.3), bx, by + 0.25, 0.25, bh); R(U.shade(g2, 0.18), bx + (0.25 if r.f() < 0.5 else 0.0), by, 0.25, maxf(0.25, bh - 0.5))
	if r.f() < 0.08:
		var a = 3 + r.f() * 10; var b = 3 + r.f() * 9; var fc = r.pick(["#ffffff", "#ffd23f", "#ff9ec7"])
		R(dk, x + a, y + b + 2, 1, 2); R(fc, x + a, y + b - 1, 1, 1); R(fc, x + a - 1, y + b, 1, 1); R(fc, x + a + 1, y + b, 1, 1); R("#ffd23f", x + a, y + b, 1, 1)
	if r.f() < 0.06:
		var a = 2 + r.f() * 11; var b = 2 + r.f() * 12
		R("#a8a4b8", x + a, y + b, 2, 1); R("#6b6080", x + a, y + b + 1, 2, 1)

func _paving(x: float, y: float, tx: int, ty: int, base) -> void:
	R(U.shade(base, -0.3), x, y, TS, TS)
	for rr in 2:
		var row = ty * 2 + rr; var off = (row % 2) * 4
		for kk in range(-1, 3):
			var sx = kk * 8 + off
			var x0 = maxf(sx + 0.5, 0); var x1 = minf(sx + 8, 16)
			if x1 <= x0: continue
			var sr = U.rng(int(floor((tx * 16 + sx) / 8.0)), row, 7)
			var col = U.shade(base, (sr.f() - 0.5) * 0.14)
			R(col, x + x0, y + rr * 8 + 0.5, x1 - x0, 7.25); R(U.shade(col, 0.12), x + x0, y + rr * 8 + 0.5, x1 - x0, 0.5)

# ---------------------------------------------------------------- vector shapes
func _pts(a: Array) -> PackedVector2Array:
	var out = PackedVector2Array()
	for p in a: out.append(Vector2(p[0], p[1]) * TS)
	return out

func _poly(a: Array, col, edge: float, alpha: float = 1.0) -> void:
	var p = _pts(a)
	if p.size() > 1 and p[0].is_equal_approx(p[p.size() - 1]): p.remove_at(p.size() - 1)
	if p.size() < 3 or Geometry2D.triangulate_polygon(p).is_empty(): return
	var c = U.c(col); c.a = alpha
	draw_colored_polygon(p, c)
	if edge != 0.0:
		var e = p.duplicate(); e.append(p[0])
		draw_polyline(e, U.shade(col, edge), 1.0)

func _pitch(a: Array) -> void:
	_poly(a, pal.pitch, 0.35)
	var p = _pts(a)
	var cen = Vector2.ZERO
	for q in p: cen += q
	cen /= p.size()
	draw_arc(cen, 7, 0, TAU, 24, Color(1, 1, 1, 0.55), 0.6)

func _line(a: Array, w: float, col, edge, centre: bool) -> void:
	var p = _pts(a)
	if p.size() < 2: return
	var c = U.c(col)
	draw_polyline(p, c, w)
	for q in p: draw_circle(q, w / 2.0, c)
	if centre:   # dashed centre line on the bigger roads
		var lc = U.c(pal.line); lc.a = 0.7
		for i in p.size() - 1:
			var a0 = p[i]; var a1 = p[i + 1]; var L = a0.distance_to(a1)
			var d = 0.0
			while d < L - 3:
				draw_line(a0.lerp(a1, d / L), a0.lerp(a1, (d + 3) / L), lc, 0.5); d += 7

func _rail(a: Array, w: float) -> void:
	var p = _pts(a)
	if p.size() < 2: return
	draw_polyline(p, U.c("#5f5866"), w + 5)
	for q in p: draw_circle(q, (w + 5) / 2.0, U.c("#5f5866"))
	for i in p.size() - 1:   # sleepers
		var a0 = p[i]; var a1 = p[i + 1]; var L = a0.distance_to(a1)
		if L < 0.1: continue
		var dir = (a1 - a0) / L; var n = Vector2(-dir.y, dir.x)
		var d = 0.0
		while d < L:
			var c = a0 + dir * d
			draw_line(c - n * (w / 2 + 1.2), c + n * (w / 2 + 1.2), U.c("#6b4a2e"), 1.4); d += 3.2
	for s in [-1.0, 1.0]:
		var q = PackedVector2Array()
		for i in p.size():
			var dir = (p[mini(i + 1, p.size() - 1)] - p[maxi(i - 1, 0)]).normalized()
			q.append(p[i] + Vector2(-dir.y, dir.x) * s * w / 2.0)
		draw_polyline(q, U.c("#2a2233"), 1.0); draw_polyline(q, U.c("#c9c6d6"), 0.5)

# ---------------------------------------------------------------- the tower interior (hand-made map)
func _draw_tower() -> void:
	var f1 = "#2a1f3d"; var f2 = "#33264a"; var x1 = "#4b2f6e"; var x2 = "#3a2257"; var carpet = "#9c2a4a"; var gold = "#ffd23f"
	for ty in map.h:
		for tx in map.w:
			var ch = tile(tx, ty); var x = tx * TS; var y = ty * TS
			if ch == "X" or ch == "C":
				R(x2, x, y, TS, TS)
				for rr in 4:
					var off = ((ty * 4 + rr) % 2) * 4
					for kk in range(-1, 2):
						var sx = kk * 8 + off; var a = maxf(sx, 0); var b = minf(sx + 7, 16)
						if b <= a: continue
						var sr = U.rng(int(floor((tx * 16 + sx) / 8.0)), ty * 4 + rr, 9); var col = U.shade(x1, (sr.f() - 0.5) * 0.22)
						R(col, x + a, y + rr * 4, b - a, 3); R(U.shade(col, 0.15), x + a, y + rr * 4, b - a, 0.5)
				if ch == "X" and (tx == 1 or tx == 18) and ty >= 3 and ty <= 12 and ty % 3 == 1:
					R("#3a2414", x + 7, y + 8, 2, 5); R("#5a3b24", x + 6, y + 8, 4, 1)
			elif ch == "r":
				R(carpet, x, y, TS, TS); R(U.shade(carpet, -0.15), x, y, TS, 1)
				if tile(tx - 1, ty) != "r": R(gold, x, y, 2, TS)
				if tile(tx + 1, ty) != "r": R(gold, x + 14, y, 2, TS)
				if tx % 2 == 0: R(U.shade(carpet, 0.2), x + 14, y + 7, 4, 2)
			else:
				var c = f1 if (tx + ty) % 2 else f2
				R(c, x, y, TS, TS); R(U.shade(c, 0.1), x, y, TS, 1); R(U.shade(c, 0.1), x, y, 1, TS); R(U.shade(c, -0.3), x, y + 15, TS, 1); R(U.shade(c, -0.3), x + 15, y, 1, TS)

# ---------------------------------------------------------------- the restaurant interior (hand-made map)
func _draw_restaurant() -> void:
	var wall = "#6a3a4a"; var wall2 = "#4a2434"; var wood1 = "#8a5a34"; var wood2 = "#7a4a2a"; var rug = "#2a6a5a"; var gold = "#ffd23f"
	for ty in map.h:
		for tx in map.w:
			var ch = tile(tx, ty); var x = tx * TS; var y = ty * TS
			if ch == "X" or ch == "C":
				R(wall2, x, y, TS, TS)
				if tile(tx, ty + 1) != "X" and tile(tx, ty + 1) != "C":   # the wall face, with wallpaper stripes and a skirting board
					R(wall, x, y, TS, TS)
					for i in 4: R(U.shade(wall, 0.12), x + i * 4 + 1, y, 1.5, TS)
					R("#3a1a24", x, y + 13, TS, 3); R(U.shade(wall, 0.3), x, y, TS, 1)
			elif ch == "r":
				R(rug, x, y, TS, TS); R(U.shade(rug, -0.2), x, y, TS, 1)
				if tile(tx - 1, ty) != "r": R(gold, x, y, 2, TS)
				if tile(tx + 1, ty) != "r": R(gold, x + 14, y, 2, TS)
			else:   # wooden floorboards
				for k in 4:
					var c = wood1 if (k + tx) % 2 else wood2
					R(c, x, y + k * 4, TS, 4); R(U.shade(c, -0.25), x, y + k * 4 + 3.5, TS, 0.5)
					var j = (U.hash2(tx * 4 + k, ty) % 12) + 2
					R(U.shade(c, -0.3), x + j, y + k * 4, 0.5, 4)
	for ty in map.h:   # a round clock on the wall, stuck at 4:47 (drawn last so it sits on top of the wall)
		for tx in map.w:
			if tile(tx, ty) == "C" and tile(tx - 1, ty) != "C":
				var cx = tx * TS + (16 if tile(tx + 1, ty) == "C" else 8); var cy = ty * TS + 8
				draw_circle(Vector2(cx, cy), 7, U.c(gold)); draw_circle(Vector2(cx, cy), 6, U.c("#fff3d6"))
				draw_line(Vector2(cx, cy), Vector2(cx - 4.5, cy - 2.5), U.c("#1b1430"), 1.0)
				draw_line(Vector2(cx, cy), Vector2(cx + 0.8, cy + 3.2), U.c("#d64545"), 1.4)

# ---------------------------------------------------------------- the Void: floating stone in endless dark
func _draw_void() -> void:
	R("#06030e", 0, 0, map.w * TS, map.h * TS)
	var r = U.rng(3, 7)
	for i in 70:   # faint nebula smudges
		var c = Color(0.35, 0.15, 0.6, 0.025) if i % 2 else Color(0.1, 0.4, 0.55, 0.02)
		draw_circle(Vector2(r.f() * map.w * TS, r.f() * map.h * TS), 20 + r.f() * 60, c)
	for i in 500:  # stars
		var a = 0.2 + r.f() * 0.6
		R(Color(0.8, 0.85, 1.0, a), r.f() * map.w * TS, r.f() * map.h * TS, 0.5 if r.f() < 0.8 else 1.0, 0.5 if r.f() < 0.8 else 1.0)
	for ty in map.h:
		for tx in map.w:
			var ch = tile(tx, ty)
			if ch == "V": continue
			var x = tx * TS; var y = ty * TS
			var rr = U.rng(tx, ty, 5)
			var c = U.shade("#2e2848", (rr.f() - 0.5) * 0.12)
			R(c, x, y, TS, TS)
			for k in 6: R(U.shade(c, 0.12 if rr.f() < 0.5 else -0.15), x + rr.f() * 15, y + rr.f() * 15, 1.5, 1)
			if tile(tx, ty - 1) == "V": R("#6a5a9a", x, y, TS, 1)                       # lit top edge
			if tile(tx - 1, ty) == "V": R("#3e3660", x, y, 1, TS)
			if tile(tx + 1, ty) == "V": R("#1e1a30", x + 15, y, 1, TS)
			if tile(tx, ty + 1) == "V":                                                  # the rock hangs down into nothing
				R("#1a1528", x, y + TS, TS, 5); R("#120e1e", x + 2, y + TS + 5, TS - 4, 3); R("#0c0914", x + 5, y + TS + 8, TS - 9, 2)
			if ch == "o":   # a glowing rune
				draw_arc(Vector2(x + 8, y + 8), 5, 0, TAU, 20, Color(0.43, 0.89, 1.0, 0.9), 0.75)
				draw_arc(Vector2(x + 8, y + 8), 2.5, 0, TAU, 12, Color(0.43, 0.89, 1.0, 0.6), 0.5)
				for k in 4:
					var ang = k * PI / 2 + 0.4
					R(Color(0.43, 0.89, 1.0, 0.8), x + 8 + cos(ang) * 6.5 - 0.5, y + 8 + sin(ang) * 6.5 - 0.5, 1, 1)

# ---------------------------------------------------------------- Shadow City: dark houses with cold windows, on top of the Void
func _draw_city() -> void:
	for ty in map.h:
		for tx in map.w:
			var ch = tile(tx, ty); var x = tx * TS; var y = ty * TS
			if ch == "." or ch == "o" or ch == "D":   # cobbles
				var rr = U.rng(tx, ty, 9)
				for k in 4:
					R(U.shade("#2a2440", (rr.f() - 0.5) * 0.15), x + (k % 2) * 8 + 0.5, y + (k / 2) * 8 + 0.5, 7, 7)
			if ch == "D":
				R("#3a2a63", x, y, TS, TS); R("#6fe3ff", x, y + 14, TS, 2)
			if ch == "B":
				var front = tile(tx, ty + 1) != "B"
				var rc = U.shade("#1a1428", -0.1 if (tx + ty) % 3 == 0 else 0.0)
				R(rc, x, y, TS, TS)
				if tile(tx, ty - 1) != "B": R("#3a3058", x, y, TS, 1)
				if front:   # the front wall, with windows that glow a cold blue
					R("#241c38", x, y + 4, TS, 12); R("#100c1a", x, y + 15, TS, 1)
					var rr2 = U.rng(tx, ty, 3)
					for k in 2:
						var lit = rr2.f() < 0.5
						R("#6fe3ff" if lit else "#0e0a18", x + 3 + k * 7, y + 7, 3, 4)
						if lit: R("#d8fbff", x + 3 + k * 7, y + 7, 3, 1)
			if ch == "F":   # the fountain of darkness
				R("#3a3058", x, y, TS, TS); R("#07040c", x + 2, y + 2, TS - 4, TS - 4)
				if tile(tx + 1, ty) == "F" and tile(tx, ty + 1) == "F":
					draw_circle(Vector2(x + 16, y + 16), 3, Color(0.43, 0.89, 1.0, 0.3))
			if ch == "o":
				draw_arc(Vector2(x + 8, y + 8), 5, 0, TAU, 20, Color(0.43, 0.89, 1.0, 0.9), 0.75)

# ---------------------------------------------------------------- inside Umbra's Spire
func _draw_spire() -> void:
	var wall = "#1e1830"; var wall2 = "#120e1e"; var f1 = "#262036"; var f2 = "#2c2540"
	for ty in map.h:
		for tx in map.w:
			var ch = tile(tx, ty); var x = tx * TS; var y = ty * TS
			match ch:
				"X", "w", "m":
					R(wall2, x, y, TS, TS)
					var face = not "Xwm".contains(tile(tx, ty + 1))
					if face or ch != "X":
						R(wall, x, y, TS, TS)
						for i in 4: R(U.shade(wall, 0.08), x + i * 4 + 1, y, 1, TS)
						R("#0a0812", x, y + 14, TS, 2); R(U.shade(wall, 0.25), x, y, TS, 1)
					if ch == "w":   # a window out into the Void, with stars
						R("#05030a", x + 2, y + 2, 12, 10); R("#3a3058", x + 7.5, y + 2, 1, 10)
						var rr = U.rng(tx, ty, 2)
						for k in 3: R(Color(1, 1, 1, 0.7), x + 3 + rr.f() * 10, y + 3 + rr.f() * 8, 0.5, 0.5)
					if ch == "m":   # a mirror: it shows the room, but never a shadow
						R("#8a96b8", x + 2, y + 1, 12, 13); R("#c8d4f0", x + 3, y + 2, 10, 11); R(Color(1, 1, 1, 0.6), x + 4, y + 3, 2, 8)
				"k":
					R("#3a2a1e", x, y, TS, TS)
					for k in 3:
						R("#2a1e14", x, y + 4 + k * 5, TS, 1)
						var rr = U.rng(tx, ty + k, 6)
						var cx = 1.0
						while cx < 14:
							var w = 1 + int(rr.f() * 3)
							R(rr.pick(["#6a4a8a", "#3a6a7a", "#8a3a4a", "#c9c6d6"]), x + cx, y + 1 + k * 5, w, 3); cx += w + 0.5
				"U", "d":
					for k in 4: R(U.shade("#4a4068", 0.1 * k if ch == "U" else -0.1 * k), x, y + k * 4, TS, 4); R("#1a1428", x, y + k * 4 + 3.5, TS, 0.5)
				"r":
					R("#3a1a5a", x, y, TS, TS); R("#6fe3ff", x + 1, y + 1, 1, 1)
					if tile(tx - 1, ty) != "r": R("#6fe3ff", x, y, 1, TS)
					if tile(tx + 1, ty) != "r": R("#6fe3ff", x + 15, y, 1, TS)
				_:
					var c = f1 if (tx + ty) % 2 else f2
					R(c, x, y, TS, TS); R(U.shade(c, 0.1), x, y, TS, 0.5); R(U.shade(c, -0.3), x, y + 15.5, TS, 0.5)
					if ch == "o":
						draw_arc(Vector2(x + 8, y + 8), 6, 0, TAU, 24, Color(0.43, 0.89, 1.0, 0.9), 0.75)
						draw_arc(Vector2(x + 8, y + 8), 3, 0, TAU, 12, Color(0.43, 0.89, 1.0, 0.6), 0.5)
