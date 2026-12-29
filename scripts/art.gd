extends Node
## All character and prop art (autoload "Art"). Everything is painted in code at start-up into textures.
## A "sprite" here is a Dictionary {tex: Texture2D, w: float, h: float} where w/h are game pixels.

const K4 := 4.0

var cozmo := {}        # frames: spr, walk, walk2, back, backW, backW2, side, sideL, sideW, sideWL, battle, face, faces{}, idle...
var npcs := {}         # key -> {name, spr, face}
var enemies := {}      # key -> sprite
var bosses := {}       # key -> {...}
var props := {}        # cache of tree/lamp/pillar sprites

func _ready() -> void:
	_build_cozmo()
	_build_npcs()
	_build_enemies()
	_build_bosses()
	_build_shadow_folk()

# ================================================================ helpers
func spr(img: Image, f: float = 4.0) -> Dictionary:
	return {"tex": ImageTexture.create_from_image(img), "w": img.get_width() / f, "h": img.get_height() / f, "img": img}

func flipped(s: Dictionary) -> Dictionary:
	var im: Image = s.img.duplicate(); im.flip_x()
	return {"tex": ImageTexture.create_from_image(im), "w": s.w, "h": s.h, "img": im}

## Pixel-art sprite from rows of characters + palette (shown with Scale2x smoothing).
func pix(rows: Array, pal: Dictionary) -> Dictionary:
	var w := 0
	for r in rows: w = maxi(w, r.length())
	var im := Image.create(w, rows.size(), false, Image.FORMAT_RGBA8)
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			var ch := row[x]
			if ch != "." and pal.has(ch): im.set_pixel(x, y, U.c(pal[ch]))
	var big := Brush.scale2x(im)
	return {"tex": ImageTexture.create_from_image(big), "w": float(w), "h": float(rows.size()), "img": big}

## Procedural pixel sprite: fn(x, y) returns a colour string or "".
func proc(w: int, h: int, fn: Callable) -> Dictionary:
	var im := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var v = fn.call(x, y)
			if v != "": im.set_pixel(x, y, U.c(v))
	var big := Brush.scale2x(im)
	return {"tex": ImageTexture.create_from_image(big), "w": float(w), "h": float(h), "img": big}

static func lum(hex: String) -> int:
	return hex.substr(1, 2).hex_to_int() + hex.substr(3, 2).hex_to_int() + hex.substr(5, 2).hex_to_int()

# ================================================================ the human painter
## view: "front" | "back" | "side";  pose: "stand" | "stepL" | "stepR" | "stride" | "battle"
func paint_human(sp: Dictionary, view: String, pose: String, opt: Dictionary = {}) -> Image:
	var tall: int = sp.get("tall", 0)
	var T1: int = sp.get("torsoExtra", tall >> 1)
	var K: float = opt.get("k", 1.0)
	var b := Brush.new(int(opt.get("w", 28) * K), int(opt.get("h", 58 + tall) * K), K, opt.get("ox", 0.0))
	var waist := 38 + T1
	var hipB := waist + 4
	var legBot := 54 + tall
	var side := view == "side"; var back := view == "back"; var front := view == "front"
	var simple: bool = sp.get("simple", false)
	var top: String = sp.top
	var topS = top if simple else U.shade(top, -0.22)
	var sl: String = sp.get("sleeve", top)
	var skinS = sp.get("skinS", U.shade(sp.skin, -0.18))
	var pants: String = sp.pants
	var pantsS = pants if simple else U.shade(pants, -0.25)
	var c := {"waist": waist, "legBot": legBot, "view": view, "pose": pose, "tall": tall, "k": K, "expr": opt.get("expr", "")}
	if sp.has("hairBack") and not back: sp.hairBack.call(b, c)
	# legs + shoes
	var leg := func(x0: float, x1: float, f0: float, f1: float, yb: float, col, cs) -> void:
		b.Q(col, [[x0, hipB - 1], [x1, hipB - 1], [f1, yb], [f0, yb]])
		b.Q(cs, [[x1 - 1.5, hipB - 1], [x1, hipB - 1], [f1, yb], [f1 - 1.5, yb]])
		if not simple:
			b.Q(U.shade(col, 0.13), [[x0 + 0.5, hipB], [x0 + 1.1, hipB], [f0 + 1.1, yb - 1], [f0 + 0.5, yb - 1]])
			b.Q(U.shade(col, -0.14), [[x1 - 2.2, hipB + 1], [x1 - 1.9, hipB + 1], [f1 - 1.9, yb - 0.5], [f1 - 2.2, yb - 0.5]])
			b.R(U.shade(col, 0.18), (x0 + f0) / 2 + 0.8, hipB + (yb - hipB) * 0.45, 1.2, 0.4)
			b.R(U.shade(col, -0.32), f0, yb - 0.5, f1 - f0, 0.5)
	var shoes: String = sp.shoes
	var shoe := func(x: float, y: float, w: float, toe: bool) -> void:
		b.R(shoes, x, y, w, 3)
		if simple:
			if toe: b.R(shoes, x + w, y + 1, 1, 2)
			return
		b.R(U.shade(shoes, 0.35), x + 1, y, w - 2, 1); b.R(U.shade(shoes, -0.35), x, y + 2, w, 1)
		if toe: b.R(shoes, x + w, y + 1, 1, 2)
		var light := lum(shoes) > 480
		b.R("#a8a4b8" if light else "#e8e4f0", x, y + 2.5, w + (1 if toe else 0), 0.5)
		var lace = "#c9c6d6" if light else U.shade(shoes, 0.55)
		b.R(lace, x + w / 2 - 1, y + 0.5, 0.5, 0.5); b.R(lace, x + w / 2 + 0.3, y + 0.5, 0.5, 0.5)
	var fl: float = sp.get("flare", 0.0)
	if side:
		if pose == "stride":
			leg.call(11, 15, 6, 10, legBot, U.shade(pants, -0.2), U.shade(pants, -0.4)); shoe.call(5, legBot, 6, true)
			leg.call(12, 16, 17, 21, legBot, pants, pantsS); shoe.call(17, legBot, 6, true)
		else:
			leg.call(11, 16, 11 - fl, 16 + fl, legBot, pants, pantsS); shoe.call(11, legBot, 7, true)
	elif pose == "battle":
		leg.call(8, 12, 5, 9, legBot, pants, pantsS); leg.call(15, 19, 18, 22, legBot, pants, pantsS)
		shoe.call(4, legBot, 6, false); shoe.call(18, legBot, 6, false)
	else:
		var lift := [3, 0] if pose == "stepL" else ([0, 3] if pose == "stepR" else [0, 0])
		leg.call(8, 12, 8 - fl, 12 + fl, legBot - lift[0], pants, pantsS); leg.call(15, 19, 15 - fl, 19 + fl, legBot - lift[1], pants, pantsS)
		shoe.call(7, legBot - lift[0], 6, false); shoe.call(15, legBot - lift[1], 6, false)
	if side: b.R(pants, 10, waist, 8, 5)
	else:
		b.R(pants, 8, waist, 12, 5); b.R(pantsS, 13, waist + 2, 2, 3)
	# torso
	if side:
		b.Q(top, [[9, 23], [19, 23], [19, waist + 1], [10, waist + 1]]); b.R(topS, 9, 24, 2, waist - 23); b.R(U.shade(top, 0.12), 16, 24, 2, waist - 24)
	else:
		b.Q(top, [[6, 23], [21, 23], [20, waist + 1], [7, waist + 1]]); b.E(top, 7.5, 25, 2.2, 2.2); b.E(top, 19.5, 25, 2.2, 2.2)
		b.R(topS, 18, 25, 3, waist - 24)
		if not simple: b.R(U.shade(top, 0.14), 8, 24, 3, 1)
		b.R(topS, 7, waist, 14, 1)
	if sp.has("belt"):
		if side: b.R(sp.belt, 10, waist, 8, 1)
		else: b.R(sp.belt, 8, waist, 12, 1)
	if sp.has("torso"): sp.torso.call(b, c)
	if not back and not simple: b.E("rgba(20,10,40,0.28)", 15 if side else 14, 23.6, 3.5 if side else 5.5, 1.2)
	# arms + hands
	var hand = sp.get("hand", sp.skin)
	var arm := func(pts: Array, hx: float, hy: float, col) -> void:
		b.Q(col, pts); b.E(hand, hx, hy, 1.7, 1.7); b.D(U.shade(hand, 0.25), floorf(hx) - 1, floorf(hy) - 1)
	if side:
		var ac := U.shade(sl, -0.08)
		if pose == "stride": arm.call([[12, 24], [15, 24], [19, 35], [16, 36]], 17.5, 37, ac)
		else: arm.call([[12, 24], [15, 24], [15, 36], [12, 36]], 13.5, 37.5, ac)
	elif pose == "battle":
		arm.call([[4, 24], [8, 24], [4, 33], [1, 31]], 2, 33, sl); arm.call([[19, 24], [23, 24], [26, 29], [23, 31]], 25, 31, sl)
	else:
		var sw := 1 if pose == "stepL" else (-1 if pose == "stepR" else 0)
		arm.call([[4, 24], [7, 24], [7, 36 - sw], [4, 36 - sw]], 5.5, 37.5 - sw, sl)
		arm.call([[20, 24], [23, 24], [23, 36 + sw], [20, 36 + sw]], 21.5, 37.5 + sw, sl)
		b.R(U.shade(sl, -0.28), 7, 26, 1, 9); b.R(U.shade(sl, -0.28), 20, 26, 1, 9)
	# neck + head
	b.R(skinS, 12, 19, 4, 5)
	b.E(skinS, 14, 13, 8.6, 8.6); b.E(sp.skin, 13.5, 12.6, 7.9, 7.9)
	if side: b.E(skinS, 11, 13.5, 1.4, 2)
	# face
	if not back:
		if sp.has("face"): sp.face.call(b, c)
		elif front:
			var ey = sp.get("eye", U.INK)
			if K > 1:
				var ir = sp.get("iris", "#6a4a3a")
				b.E(ey, 11, 13.5, 1.1, 1.6); b.E(ey, 17, 13.5, 1.1, 1.6); b.E(ir, 11, 14.1, 0.7, 0.85); b.E(ir, 17, 14.1, 0.7, 0.85)
				b.E(ey, 11, 13.9, 0.4, 0.5); b.E(ey, 17, 13.9, 0.4, 0.5)
				b.R("#ffffff", 10.4, 12.4, 0.45, 0.45); b.R("#ffffff", 16.4, 12.4, 0.45, 0.45); b.R("#ffffff", 11.4, 14.6, 0.3, 0.3); b.R("#ffffff", 17.4, 14.6, 0.3, 0.3)
			else:
				b.R(ey, 10, 12, 2, 3); b.R(ey, 16, 12, 2, 3)
			b.R(sp.get("mouth", "#b0605a"), 13, 17, 2, 1); b.R(sp.get("blush", "#ffa8a8"), 8, 15, 2, 1); b.R(sp.get("blush", "#ffa8a8"), 18, 15, 2, 1)
		else:
			var ey = sp.get("eye", U.INK)
			b.R(ey, 18, 12, 2, 3); b.D("#ffffff", 18, 12); b.R(sp.get("mouth", "#b0605a"), 19, 17, 2, 1); b.R(sp.get("blush", "#ffa8a8"), 17, 15, 2, 1)
	sp.hair.call(b, c)
	if sp.has("extra"): sp.extra.call(b, c)
	if not simple: Brush.volume(b.img, K)
	var ol := U.c(sp.get("outline", U.INK))
	Brush.outline(b.img, ol)
	if K > 1: Brush.outline(b.img, ol)
	return b.img

# ================================================================ Cozmo
func _cozmo_spec() -> Dictionary:
	return {"tall": -6, "torsoExtra": -2, "skin": "#f4e3d3", "skinS": "#f4e3d3", "top": "#2a2830", "sleeve": "#2a2830",
		"pants": "#3a3550", "shoes": "#2a2433",
		"face": _cz_face, "torso": _cz_torso, "hairBack": _cz_hair_back, "hair": _cz_hair, "extra": _cz_extra}

func braid_at(b: Brush, x0: float, y0: float, dx: float, n: int) -> void:
	var h := "#c8955a"; var hd := "#9a6a38"
	for i in n:
		var x := x0 + dx * i; var y := y0 + i * 1.9
		b.E(h, x, y, 1.5, 1.15); b.R(hd, x - 1.1, y + 0.75, 2.2, 0.35)
	var ex := x0 + dx * n; var ey := y0 + n * 1.9
	b.R("#e05a6a", ex - 1.1, ey - 0.6, 2.2, 0.9)
	b.Q(h, [[ex - 1, ey + 0.3], [ex + 1, ey + 0.3], [ex + 1.4, ey + 2.6], [ex, ey + 2], [ex - 1.4, ey + 2.6]])

func _cz_eye(b: Brush, x: float, y: float, o: Dictionary) -> void:
	var cx := x + 0.75; var cy := y + 1.0
	var rx: float = o.get("rx", 1.8); var ry: float = o.get("ry", 1.7)
	var dx: float = o.get("dx", 0.0); var dy: float = o.get("dy", 0.0)
	b.E("#ffffff", cx, cy, rx, ry)
	b.R("#1a1420", cx - 0.65 + dx, cy - 0.9 + dy, 1.3, o.get("ph", 1.9))
	b.R("#ffffff", cx - 0.45 + dx, cy - 0.75 + dy, 0.45, 0.45)
	if o.has("lid"): b.R("#f4e3d3", cx - rx - 0.1, cy - ry - 0.1, rx * 2 + 0.2, o.lid)

func _cz_face(b: Brush, c: Dictionary) -> void:
	var k := "#1a1420"; var m := "#8a3a48"; var skin := "#f4e3d3"; var bl := "#ffb0b8"
	if c.view != "front":
		_cz_eye(b, 17.6, 13, {"rx": 1.35, "dx": 0.4}); b.R(k, 19.5, 17.5, 1.6, 0.6); return
	var both := func(o: Dictionary) -> void:
		_cz_eye(b, 10, 13, o); _cz_eye(b, 16.5, 13, o)
	match c.expr:
		"happy":
			for x in [10.0, 16.5]:
				b.R(k, x - 0.2, 14.2, 0.6, 0.6); b.R(k, x + 0.3, 13.6, 0.9, 0.6); b.R(k, x + 1.1, 14.2, 0.6, 0.6)
			b.Q(m, [[12.3, 16.9], [15.7, 16.9], [15.1, 18.2], [14, 18.8], [12.9, 18.2]]); b.R("#ffffff", 12.8, 16.9, 2.4, 0.4)
			b.E(bl, 8.6, 16.2, 1.4, 0.7); b.E(bl, 19.4, 16.2, 1.4, 0.7)
		"surprised":
			both.call({"rx": 2.05, "ry": 2.1, "ph": 1.3}); b.E(m, 14, 18.1, 0.9, 1.15); b.E("#5a2030", 14, 18.3, 0.5, 0.65)
		"sad":
			both.call({"lid": 0.9, "dy": 0.4})
			b.R(k, 9.3, 12.9, 0.7, 0.4); b.R(k, 10, 12.5, 0.9, 0.4); b.R(k, 16.6, 12.5, 0.9, 0.4); b.R(k, 17.5, 12.9, 0.7, 0.4); b.R("#9fd8ff", 11.2, 15.3, 0.5, 0.9)
			b.R(k, 12.6, 18.5, 0.6, 0.6); b.R(k, 13.2, 17.9, 1.6, 0.6); b.R(k, 14.8, 18.5, 0.6, 0.6)
		"angry":
			both.call({})
			b.Q(skin, [[11.9, 12.2], [11.9, 14], [9.4, 12.2]]); b.Q(skin, [[16.6, 12.2], [16.6, 14], [19.1, 12.2]])
			b.Q(k, [[9.2, 12.3], [12, 13.7], [12, 14.1], [9.2, 12.7]]); b.Q(k, [[19.3, 12.3], [16.5, 13.7], [16.5, 14.1], [19.3, 12.7]])
			b.R(k, 12.4, 17.8, 3.2, 0.6); b.R(k, 12.1, 18.3, 0.5, 0.5); b.R(k, 15.4, 18.3, 0.5, 0.5)
		"smug":
			both.call({"lid": 1.2, "dx": 0.3, "dy": 0.3}); b.R(k, 12.8, 17.9, 1.8, 0.6); b.R(k, 14.6, 17.3, 0.6, 0.6); b.R(k, 15.1, 16.9, 0.5, 0.5)
		"possessed":   # Murk's glowing orange eyes and a wide grin
			for x in [10.75, 17.25]:
				b.Q("#5a1a0a", [[x - 2.0, 13.2], [x + 2.0, 12.4], [x + 1.7, 15.2], [x - 1.7, 15.0]])
				b.Q("#ff8a3a", [[x - 1.4, 13.5], [x + 1.4, 12.9], [x + 1.1, 14.7], [x - 1.1, 14.6]])
				b.R("#ffe0a0", x - 0.3, 13.3, 0.5, 0.4)
			b.Q("#5a1a0a", [[11.2, 17.0], [16.8, 17.0], [15.6, 18.8], [12.4, 18.8]])
			for i in 5: b.Q("#ffffff", [[11.8 + i * 1.0, 17.0], [12.6 + i * 1.0, 17.0], [12.2 + i * 1.0, 17.9]])
		"sleep":   # closed eyes, a little open mouth, rosy cheeks
			for x in [10.0, 16.5]: b.R(k, x - 0.3, 14.3, 2.1, 0.5)
			b.E(m, 14, 18.1, 0.65, 0.55); b.E(bl, 8.6, 16.2, 1.4, 0.7); b.E(bl, 19.4, 16.2, 1.4, 0.7)
		"lookL":
			both.call({"dx": -0.75, "dy": -0.15}); b.R(k, 12.6, 17.5, 2, 0.6)
		"lookR":
			both.call({"dx": 0.75, "dy": -0.15}); b.R(k, 13.4, 17.5, 2, 0.6)
		_:
			both.call({"dy": -0.15}); b.R(k, 13, 17.5, 2, 0.6); b.R(k, 12.6, 17.1, 0.5, 0.5); b.R(k, 14.9, 17.1, 0.5, 0.5)

func _cz_torso(b: Brush, c: Dictionary) -> void:
	var y := "#f2c94c"; var yS := "#c9a032"; var dk := "#1c1a22"; var w: float = c.waist
	if c.view == "back":
		b.Q(yS, [[6, 21.4], [22, 21.4], [21, 29.6], [14, 31.4], [7, 29.6]]); b.Q(y, [[6.6, 21], [21.4, 21], [20.4, 28.8], [14, 30.6], [7.6, 28.8]])
		b.R(yS, 13.8, 22, 0.4, 7.6); b.Q("#fff1a8", [[7.4, 21.6], [10, 21.6], [9, 27.4], [8, 27.8]]); b.R("#3a3842", 7, w, 14, 0.4); return
	if c.view == "side":
		b.Q(y, [[8.6, 21], [13, 21], [12.6, 28], [9.4, 28.6], [8, 25]]); b.R(yS, 12.4, 21.4, 0.5, 6.4); return
	b.Q(yS, [[6.4, 22.6], [21.6, 22.6], [19.6, 24.6], [8.4, 24.6]]); b.Q(y, [[6.6, 22.2], [21.4, 22.2], [19.4, 24], [8.6, 24]])
	b.E(y, 7, 23.2, 1.4, 1.4); b.E(y, 21, 23.2, 1.4, 1.4)
	b.R(yS, 8.6, 23.6, 10.8, 0.4); b.R("#fff1a8", 8, 22.3, 4, 0.35)
	b.R(y, 12.2, 24, 0.5, 3.4); b.R(y, 15.3, 24, 0.5, 3.4); b.R("#d8d4e0", 12.2, 27.2, 0.5, 0.8); b.R("#d8d4e0", 15.3, 27.2, 0.5, 0.8)
	b.R(dk, 7.6, 24.5, 0.35, 4); b.R(dk, 20.1, 24.5, 0.35, 4)
	if w > 31:
		b.Q(dk, [[9, w - 3.4], [19, w - 3.4], [20, w + 0.6], [8, w + 0.6]]); b.Q("#2a2830", [[9.6, w - 2.9], [18.4, w - 2.9], [19.2, w + 0.2], [8.8, w + 0.2]])
		b.R("#3a3842", 9.6, w - 2.9, 8.8, 0.35)
	b.R("#3a3842", 7, w, 14, 0.4)
	var x := 7.6
	while x < 21:
		b.R(dk, x, w + 0.2, 0.3, 0.8); x += 1.2

func _cz_hair_back(b: Brush, c: Dictionary) -> void:
	var h := "#c8955a"
	if c.view == "side": braid_at(b, 7.6, 22.4, -0.1, 5)
	if c.view == "front": b.Q(h, [[4, 9], [24, 9], [24.6, 22.5], [3.4, 22.5]])
	elif c.view == "side": b.Q(h, [[5, 8], [13, 8], [12.4, 22.5], [4.6, 22.5]])

func _cz_hair(b: Brush, c: Dictionary) -> void:
	var h := "#c8955a"; var hl := "#e2b47a"; var hd := "#a87640"
	if c.view == "back":
		b.E(h, 14, 11.5, 9, 9.5); b.Q(h, [[4.6, 12], [23.4, 12], [24, 22.5], [4, 22.5]])
		b.R(hl, 9, 5, 3, 0.5); b.R(hl, 15, 4.4, 4, 0.5); b.R(hd, 9, 12, 0.35, 9); b.R(hd, 14, 10, 0.35, 10); b.R(hd, 19, 12, 0.35, 9)
	elif c.view == "side":
		b.Q(h, [[4.6, 15], [6, 6], [10, 3.5], [18, 3.5], [22, 7], [22.4, 10.8], [20.8, 12.2], [19, 10.4], [17, 12], [15, 10.2], [13, 11.6], [11, 11], [11, 19], [8, 22.5], [4.6, 22.5]])
		b.R(hl, 9, 5, 5, 0.5); b.R(hl, 6, 10, 0.4, 7)
	else:
		b.Q(h, [[5, 13], [5.5, 6.5], [9, 3.6], [19, 3.6], [22.5, 6.5], [23, 13], [21, 11.8], [19.6, 10.4], [18, 12.6], [16.2, 10.8], [14.4, 13], [12.6, 11], [10.8, 12.4], [9.2, 10.6], [7, 12]])
		b.Q(h, [[4.6, 9], [7.4, 9], [7, 20.5], [4.4, 22]]); b.Q(h, [[23.4, 9], [20.6, 9], [21, 20.5], [23.6, 22]])
		b.R(hl, 9, 5, 4, 0.5); b.R(hl, 15, 4.6, 3, 0.5); b.R(hl, 5.4, 11, 0.4, 6); b.R(hl, 21.8, 11, 0.4, 6)
		b.R(hd, 10.6, 9.4, 0.35, 1.8); b.R(hd, 14.2, 9.8, 0.35, 2.4); b.R(hd, 17.8, 9.4, 0.35, 1.8)

func _cz_extra(b: Brush, c: Dictionary) -> void:
	var g := "#4cc36a"
	if c.view == "back": braid_at(b, 14, 22.4, 0, 6)
	if c.view == "side":
		if c.pose == "stride": b.E(g, 16.9, 35.4, 1.8, 1.1)
		else: b.R(g, 12, 34.4, 3, 1.6)
		return
	if c.pose == "battle":
		b.E(g, 3, 31.6, 1.8, 1.4); b.E(g, 24, 30.4, 1.8, 1.4); return
	var sw := 1 if c.pose == "stepL" else (-1 if c.pose == "stepR" else 0)
	for p in [[4.0, 34.4 - sw], [20.0, 34.4 + sw]]:
		b.R(g, p[0], p[1], 3, 1.6); b.R("#8ae29c", p[0], p[1], 3, 0.35); b.R("#36924f", p[0] + 0.9, p[1] + 0.4, 0.3, 1.2); b.R("#36924f", p[0] + 1.9, p[1] + 0.4, 0.3, 1.2)

func _build_cozmo() -> void:
	var sp := _cozmo_spec()
	var mk := func(v: String, p: String, e: String = "") -> Dictionary: return spr(paint_human(sp, v, p, {"k": 2, "expr": e}))
	cozmo.spr = mk.call("front", "stand"); cozmo.walk = mk.call("front", "stepL"); cozmo.walk2 = mk.call("front", "stepR")
	cozmo.back = mk.call("back", "stand"); cozmo.backW = mk.call("back", "stepL"); cozmo.backW2 = mk.call("back", "stepR")
	cozmo.side = mk.call("side", "stand"); cozmo.sideW = mk.call("side", "stride")
	cozmo.sideL = flipped(cozmo.side); cozmo.sideWL = flipped(cozmo.sideW)
	cozmo.battle = mk.call("front", "battle")
	cozmo.battle_happy = mk.call("front", "battle", "happy"); cozmo.battle_smug = mk.call("front", "battle", "smug"); cozmo.battle_surprised = mk.call("front", "battle", "surprised")
	cozmo.idle = mk.call("front", "stand", "happy"); cozmo.lookL = mk.call("front", "stand", "lookL"); cozmo.lookR = mk.call("front", "stand", "lookR")
	cozmo.sleep = mk.call("front", "stand", "sleep")
	cozmo.possessed = mk.call("front", "stand", "possessed")
	cozmo.danceL = mk.call("front", "stepL", "happy"); cozmo.danceR = mk.call("front", "stepR", "happy")
	cozmo.faces = {}
	for e in ["neutral", "happy", "surprised", "sad", "angry", "smug"]:
		cozmo.faces[e] = spr(paint_human(sp, "front", "stand", {"k": 6, "ox": 1, "w": 26, "h": 30, "expr": e}))
	cozmo.face = cozmo.faces.neutral
	_build_loaf()
	_build_shade()
	_build_murk()

# ================================================================ NPCs
func _cap_hair(b: Brush, col: String, hl: String) -> void:
	b.Q(col, [[5, 14], [5, 7], [9, 3], [19, 3], [23, 7], [23, 14], [21, 10], [18, 8], [14, 9], [10, 8], [7, 10]])
	b.R(hl, 9, 5, 4, 1); b.R(hl, 16, 4, 3, 1)

func _npc_specs() -> Dictionary:
	return {
		"kond": {"skin": "#f2c9a0", "top": "#2a3d7a", "pants": "#1d2a55", "shoes": "#14121f",
			"torso": func(b: Brush, c: Dictionary) -> void:
				for y in [27, 31, 35]:
					b.D("#ffd23f", 14, y); b.D("#ffd23f", 13, y)
				b.R("#ffd23f", 6, 24, 3, 1); b.R("#ffd23f", 19, 24, 3, 1),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.R("#c9c6d6", 5, 9, 2, 5); b.R("#c9c6d6", 21, 9, 2, 5); b.Q("#2a3d7a", [[5, 9], [6, 2], [22, 2], [23, 9]])
				b.R("#1d2a55", 3, 8, 22, 2); b.R("#ffd23f", 13, 3, 2, 2); b.R("#3a5aaa", 7, 3, 4, 1),
			"extra": func(b: Brush, c: Dictionary) -> void:
				b.R("#e8e4f0", 10, 15, 8, 2); b.R("#c9c6d6", 10, 16, 2, 1); b.R("#c9c6d6", 16, 16, 2, 1)},
		"kjell": {"skin": "#f2c9a0", "top": "#3c7ad6", "pants": "#2a2a3a", "shoes": "#14121f",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.Q("#ffffff", [[9, 25], [19, 25], [19, c.waist + 4], [9, c.waist + 4]]); b.R("#e8e4f0", 9, 30, 10, 1)
				b.R("#ffffff", 10, 23, 1, 3); b.R("#ffffff", 17, 23, 1, 3); b.R("#c9c6d6", 12, 32, 4, 3),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.E("#c9c6d6", 6, 12, 2, 3); b.E("#c9c6d6", 22, 12, 2, 3); b.D("#ffffff", 11, 6); b.D("#ffffff", 12, 6); b.D("#ffffff", 11, 7),
			"extra": func(b: Brush, c: Dictionary) -> void:
				b.Q("#c9c6d6", [[7, 15], [21, 15], [19, 22], [14, 24], [9, 22]]); b.R("#e8e4f0", 10, 16, 8, 1); b.R("#b0605a", 13, 17, 2, 1)},
		"hans": {"skin": "#f2c9a0", "top": "#5a6b4a", "pants": "#3a3a3a", "shoes": "#14121f", "belt": "#2a2a2a",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.Q("#ffffff", [[11, 23], [17, 23], [14, 30]]); b.Q("#d64545", [[13, 24], [15, 24], [15.5, 32], [14, 34], [12.5, 32]])
				b.R("#a83232", 13, 24, 2, 1); b.R("#ffd23f", 18, 28, 2, 3),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.Q("#7a6a5a", [[5, 12], [6, 5], [10, 3], [19, 3], [22, 6], [23, 12], [21, 8], [13, 7], [9, 9]]); b.R("#9a8a7a", 10, 4, 6, 1); b.R("#5a4a3a", 12, 4, 1, 4)},
		"ingvar": {"skin": "#ffc0b0", "skinS": "#e89080", "top": "#ffc0b0", "pants": "#ffc0b0", "shoes": "#ffd23f", "blush": "#ff6b6b",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.R("#2a6bd6", 8, c.waist, 12, 6); b.R("#1a4aa6", 8, c.waist, 12, 1); b.R("#ff4d6d", 7, 21, 14, 3); b.R("#ff4d6d", 8, 24, 3, 7); b.R("#ff4d6d", 17, 24, 3, 7)
				b.R("#ffffff", 8, 27, 3, 1); b.R("#ffffff", 17, 27, 3, 1); b.D("#e89080", 11, 29); b.D("#e89080", 16, 29),
			"hair": func(b: Brush, c: Dictionary) -> void: _cap_hair(b, "#ffffff", "#e8e4f0")},
		"neighbour": {"skin": "#e8b896", "top": "#b84a3a", "pants": "#4a5a7a", "shoes": "#3a2a22",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.R("#f2e8d8", 12, 23, 4, 2)
				for y in [26, 29, 32]: b.R("#8e3428", 7, y, 14, 0.6),
			"hair": func(b: Brush, c: Dictionary) -> void: _cap_hair(b, "#d8d4e0", "#ffffff"),
			"extra": func(b: Brush, c: Dictionary) -> void:
				b.R("#5a3b24", 22, 30, 1, 10); b.Q("#3a8a3a", [[20, 29], [26, 29], [24, 33], [22, 33]])},   # holding a rake
		"jogger": {"skin": "#e8b896", "top": "#3c9ad6", "pants": "#2a5aa8", "shoes": "#ff4d6d",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.R("#ffffff", 7, 27, 14, 0.8); b.R("#ffffff", 7, 30, 14, 0.8); b.R("#ffd23f", 12, 24, 4, 3),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.Q("#5a3a22", [[5, 10], [6, 4], [10, 2], [19, 2], [22, 5], [23, 10], [21, 7], [8, 7]]); b.R("#ff4d6d", 4, 7, 20, 2); b.R("#ffffff", 4, 7.6, 20, 0.5)},
		"riddler": {"skin": "#f2c9a0", "top": "#7a3a8a", "pants": "#3a2a4a", "shoes": "#2a1a2a",
			"torso": func(b: Brush, c: Dictionary) -> void:
				for y in [26, 29, 32, 35]: b.E("#ffd23f", 14, y, 0.6, 0.6)
				b.R("#5a2a6a", 7, 24, 3, 12); b.R("#5a2a6a", 18, 24, 3, 12),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.E("#d8d4e0", 6, 12, 2.2, 3.4); b.E("#d8d4e0", 22, 12, 2.2, 3.4)
				b.E("#3a2a5a", 14, 6, 13, 2.4); b.Q("#3a2a5a", [[8, 6], [20, 6], [17, -1], [11, -1]]); b.R("#ffd23f", 8.5, 4.5, 11, 1.2)
				b.Q("#ffd23f", [[19, 2], [21, 0], [22, 3]]),
			"extra": func(b: Brush, c: Dictionary) -> void:
				b.E("#c9e8ff", 11, 13.6, 1.6, 1.4); b.E("#c9e8ff", 17, 13.6, 1.6, 1.4); b.R("#3a2a5a", 12.6, 13.4, 2.8, 0.4)},
		"mailman": {"skin": "#d8a880", "top": "#2a6ad6", "pants": "#1d2a55", "shoes": "#14121f",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.Q("#ffd23f", [[6, 23], [9, 23], [21, 34], [18, 34]]); b.R("#a8743f", 17, 31, 7, 7); b.R("#8a5a34", 17, 31, 7, 1.2); b.R("#ffffff", 19, 34, 3, 2),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.Q("#2a6ad6", [[5, 9], [6, 3], [22, 3], [23, 9]]); b.R("#1d2a55", 3, 8, 22, 2); b.R("#ffd23f", 12, 4.5, 4, 2)},
		"commuter": {"skin": "#d8c0a8", "skinS": "#b8a088", "top": "#6b6b80", "pants": "#3a3a48", "shoes": "#1f1f2a", "blush": "#d8c0a8", "eye": "#3a3a48",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.R("#55556a", 13, 24, 2, c.waist - 23); b.R("#e8e4f0", 12, 23, 4, 2),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.Q("#3a3a48", [[6, 8], [8, 2], [20, 2], [22, 8]]); b.R("#2a2a36", 3, 7, 22, 2); b.R("#1f1f2a", 7, 5, 14, 1),
			"extra": func(b: Brush, c: Dictionary) -> void:
				b.R("#b8a088", 10, 15, 2, 1); b.R("#b8a088", 16, 15, 2, 1); b.R("#8a5a34", 21, 34, 6, 6); b.R("#5a3b24", 21, 39, 6, 1); b.R("#5a3b24", 23, 32, 2, 2)},
		# ---- Inspector Klipp: King Pendel's ticket inspector (plum uniform, gold clock badge, a big moustache, ticket punch)
		"klipp": {"skin": "#f2c9a0", "top": "#5a2a5a", "pants": "#2a1a33", "shoes": "#14121f", "belt": "#ffd23f",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.R("#3a1a3a", 13.5, 24, 1, c.waist - 24)
				for y in [26, 30, 34]: b.E("#ffd23f", 12, y, 0.6, 0.6); b.E("#ffd23f", 16, y, 0.6, 0.6)
				b.E("#ffd23f", 18.5, 27, 1.6, 1.6); b.E("#fff3d6", 18.5, 27, 1.0, 1.0); b.R("#1b1430", 18.3, 26.2, 0.4, 0.9); b.R("#d64545", 18.5, 26.9, 0.8, 0.3)
				b.R("#ffd23f", 6, 24, 3, 1); b.R("#ffd23f", 19, 24, 3, 1),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.R("#3a2a22", 5, 9, 2, 5); b.R("#3a2a22", 21, 9, 2, 5)
				b.Q("#5a2a5a", [[5, 9], [6, 2], [22, 2], [23, 9]]); b.R("#2a1a33", 3, 8, 22, 2); b.R("#ffd23f", 3, 9.4, 22, 0.5)
				b.E("#ffd23f", 14, 4.5, 2, 2); b.E("#d64545", 14, 4.5, 1, 1); b.R("#7a3a7a", 7, 3, 4, 1),
			"extra": func(b: Brush, c: Dictionary) -> void:
				b.Q("#3a2a22", [[8.5, 16.5], [14, 15.2], [19.5, 16.5], [19, 18], [16, 17], [14, 17.6], [12, 17], [9, 18]])
				b.R("#1b1430", 9.5, 11, 3, 0.7); b.R("#1b1430", 15.5, 11, 3, 0.7)
				b.R("#9a96b8", 21, 33, 5, 2); b.R("#c9c6d6", 24, 31, 2, 6); b.R("#fff2a8", 25, 36, 4, 2)},
		# ---- Waiter Wilma at the restaurant
		"wilma": {"skin": "#e8b896", "top": "#f4f0ff", "pants": "#2a2a3a", "shoes": "#14121f",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.Q("#1b1430", [[8, 29], [20, 29], [21, c.waist + 8], [7, c.waist + 8]]); b.R("#3a3550", 8, 29, 12, 1)
				b.R("#1b1430", 12, 23, 4, 1.4); b.E("#1b1430", 14, 23.6, 1, 1); b.R("#ffd23f", 10, 33, 3, 3),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.Q("#8a3a2a", [[5, 13], [5, 7], [9, 3], [19, 3], [23, 7], [23, 13], [21, 9], [14, 7], [7, 9]])
				b.E("#8a3a2a", 14, 1.5, 3.6, 2.6); b.R("#b8584a", 12, 0.5, 3, 0.8)},
		# ---- Coach Göran at the ice rink (tracksuit, whistle, cap)
		"goran": {"skin": "#f2c9a0", "top": "#2a8a5a", "pants": "#1d5a3a", "shoes": "#ffffff",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.R("#ffffff", 7, 25, 1, c.waist - 25); b.R("#ffffff", 20, 25, 1, c.waist - 25); b.R("#1d5a3a", 13.5, 23, 1, c.waist - 22)
				b.R("#c9c6d6", 13, 23, 1, 6); b.R("#ffd23f", 12, 29, 3, 2),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.Q("#2a8a5a", [[5, 9], [6, 3], [22, 3], [23, 9]]); b.R("#1d5a3a", 3, 8, 13, 2); b.R("#ffffff", 12, 4.5, 4, 1.5),
			"extra": func(b: Brush, c: Dictionary) -> void:
				b.R("#9a7a5a", 9, 17, 10, 2); b.R("#7a5a3a", 10, 18.5, 8, 1)},
		# ---- Lifeguard Lena at the swimming hall
		"lena": {"skin": "#d8a880", "top": "#d64545", "pants": "#1d2a55", "shoes": "#ffd23f",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.R("#ffffff", 11, 27, 6, 2); b.R("#ffffff", 13, 25, 2, 6); b.R("#ffd23f", 18, 33, 3, 4),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.Q("#f2d070", [[5, 15], [5, 7], [9, 3], [19, 3], [23, 7], [23, 15], [21, 9], [14, 7], [7, 9]]); b.E("#f2d070", 23, 17, 2, 4)},
		# ---- Usher Ulla at Bio Borgen (burgundy waistcoat, bow tie, torch)
		"ulla": {"skin": "#f2c9a0", "top": "#8a1a3a", "pants": "#1b1430", "shoes": "#14121f",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.Q("#f4f0ff", [[11, 23], [17, 23], [14, 31]]); b.Q("#1b1430", [[11.5, 23.5], [14, 24.5], [16.5, 23.5], [16.5, 25.5], [14, 24.8], [11.5, 25.5]])
				for y in [28, 31, 34]: b.D("#ffd23f", 14, y)
				b.R("#3a3550", 22, 31, 3, 6); b.R("#ffe9a8", 22, 30, 3, 1.5),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.Q("#1b1430", [[5, 14], [5, 6], [9, 2], [19, 2], [23, 6], [23, 14], [20, 8], [8, 8]]); b.R("#3a2a5a", 9, 3.5, 5, 1)},
		# ---- Baker Bengt at the konditori
		"bengt": {"skin": "#f2c9a0", "top": "#f4f0ff", "pants": "#6b6b80", "shoes": "#14121f",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.R("#c9c6d6", 13.5, 24, 1, c.waist - 24); b.E("#c48a52", 20, 32, 2.4, 2.4); b.E("#8a5a34", 20, 32, 1.2, 1.2)
				b.R("rgba(200,150,90,0.5)", 9, 30, 3, 2),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.R("#d8d4e0", 5, 9, 2, 5); b.R("#d8d4e0", 21, 9, 2, 5)
				b.R("#ffffff", 6, 5, 16, 4); b.E("#ffffff", 9, 2, 4, 3); b.E("#ffffff", 14, 0.5, 4.5, 3); b.E("#ffffff", 19, 2, 4, 3); b.R("#e8e4f0", 6, 8, 16, 1),
			"extra": func(b: Brush, c: Dictionary) -> void:
				b.E("#ffa8a8", 14, 16, 1.2, 0.9)},
		# ---- Old Olle, who remembers Bålsta before the roundabouts
		"olle": {"skin": "#e8c0a0", "top": "#7a6a4a", "pants": "#4a4a3a", "shoes": "#3a2a22",
			"torso": func(b: Brush, c: Dictionary) -> void:
				for y in [26, 29, 32, 35]: b.D("#c9a050", 14, y)
				b.R("#5a4a2a", 13.5, 24, 1, c.waist - 24),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.R("#f4f0ff", 5, 10, 2, 5); b.R("#f4f0ff", 21, 10, 2, 5)
				b.Q("#6b5a4a", [[4, 9], [6, 4], [22, 4], [25, 8], [24, 9]]); b.R("#5a4a3a", 4, 8, 21, 1.5),
			"extra": func(b: Brush, c: Dictionary) -> void:
				b.R("#f4f0ff", 10, 17, 8, 1.5); b.R("#5a3b24", 23, 34, 1.2, 20); b.R("#5a3b24", 21, 34, 3, 1.2)},
		# ---- Cashier Kim at the big supermarket
		"kim": {"skin": "#c89070", "top": "#3a8a4a", "pants": "#2a2a3a", "shoes": "#14121f",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.R("#ffffff", 16, 26, 4, 2.4); b.R("#3a8a4a", 16.5, 26.5, 3, 0.6); b.R("#2a6a3a", 7, 33, 14, 1),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.Q("#1b1430", [[5, 12], [5, 6], [8, 2], [20, 2], [23, 6], [23, 12], [21, 7], [16, 6], [12, 8], [8, 7]]); b.R("#3a3a5a", 10, 3, 5, 1)},
		# ---- Trolley Tina, who collects shopping trolleys in a hi-vis vest
		"tina": {"skin": "#f2c9a0", "top": "#ffb020", "pants": "#2a3d7a", "shoes": "#14121f",
			"torso": func(b: Brush, c: Dictionary) -> void:
				b.R("#e8e4f0", 7, 28, 14, 1.2); b.R("#e8e4f0", 7, 33, 14, 1.2); b.R("#2a3d7a", 13.5, 23, 1, 4),
			"hair": func(b: Brush, c: Dictionary) -> void:
				b.Q("#c86a2a", [[5, 13], [5, 6], [9, 2], [19, 2], [23, 6], [23, 13], [21, 8], [8, 8]]); b.E("#c86a2a", 4, 15, 1.8, 4); b.E("#c86a2a", 24, 15, 1.8, 4)},
	}

func _build_npcs() -> void:
	var names := {"kond": "Conductor", "kjell": "Kiosk Kjell", "hans": "Council Hans", "ingvar": "Ice-Swim Ingvar", "neighbour": "Neighbour Lotta",
		"jogger": "Jogger Janne", "riddler": "Riddle Rut", "mailman": "Postman Per",
		"klipp": "Inspector Klipp", "wilma": "Waiter Wilma", "goran": "Coach Göran", "lena": "Lifeguard Lena", "ulla": "Usher Ulla",
		"bengt": "Baker Bengt", "olle": "Old Olle", "kim": "Cashier Kim", "tina": "Trolley Tina"}
	var specs := _npc_specs()
	for k in names:
		var sp: Dictionary = specs[k]
		npcs[k] = {"name": names[k], "spr": spr(paint_human(sp, "front", "stand", {"k": 2})),
			"face": spr(paint_human(sp, "front", "stand", {"k": 6, "ox": 1, "w": 26, "h": 30}))}
	var hare := pix(["...oo....oo...", "..owwo..owwo..", "..owpo..owpo..", "..owpo..owpo..", "..owwo..owwo..", "..owwoooowwo..", ".owwwwwwwwwwo.",
		".owekwwwwekwo.", ".obwwwnnwwwbo.", "..owwwmmwwwo..", "...oowwwwoo...", "..ovvvwwvvvo..", ".owvvvwwvvvwo.", ".owvvvwwvvvwo.",
		"..ovvvwwvvvo..", "..owwwwwwwwo..", "..owwwoowwwo..", "..owwo..owwo..", ".owwwo..owwwo.", ".ooooo..ooooo."],
		{"o": "#1b1430", "w": "#f4f0ff", "p": "#f2a0c0", "e": "#1b1430", "k": "#ffffff", "b": "#ffb0c8", "n": "#ff7ac4", "m": "#c9c6d6", "v": "#d64545"})
	npcs.hare = {"name": "Harold Hare", "spr": hare, "face": hare}
	_build_animals()
	enemies.pendlare = spr(paint_human(specs.commuter, "front", "stand", {"k": 2}))

# ================================================================ enemies + bosses
const MAS_ROWS := ["......wwww......", ".....wwwkww.....", ".....wwwwwwyy...", "......wwwwwy....", "gg.....wwww.....", "ggg...wwwwww....",
	".gggwwwwwwwwwgg.", "..ggwwwwwwwwggg.", "....wwwwwwwgg...", ".....wwwwww.....", "......y..y......", ".....yy.yy......"]
const MAS_PAL := {"w": "#ffffff", "g": "#9a96b8", "k": "#1b1430", "y": "#ffb020", "n": "#2a3d7a", "o": "#ffd23f"}

func _build_enemies() -> void:
	enemies.mygga = pix(["..aa........aa..", ".aaaa......aaaa.", "..aaaa....aaaa..", "....aakkkkaa....", ".....kkrrkk.....", ".....kkkkkk.....",
		"......kkkk......", "......kkkk......", ".....k.kk.k.....", "....k..kk..k....", ".......kk.......", ".......rr......."], {"a": "#bfefff", "k": "#3a2a63", "r": "#ff4d6d"})
	enemies.automat = pix(["bbbbbbbbbbbbbb", "bddddddddddddb", "bdggggggggggdb", "bdgkggggggkgdb", "bdggkggggkggdb", "bdgggrrrrgggdb", "bdggggggggggdb", "bddddddddddddb", "bbbbbbbbbbbbbb",
		"bbyybbbbbbbbbb", "bbyybbkkkkkkbb", "bbbbbbbbbbbbbb", "bbbbwwwwwwbbbb", "bbbbwwwwwwbbbb", "bbbbbbbbbbbbbb", "bb..........bb", "bb..........bb", "bb..........bb"],
		{"b": "#4a6bd6", "d": "#2a3d7a", "g": "#8affc1", "k": "#1b1430", "r": "#ff4d6d", "y": "#ffd23f", "w": "#ffffff"})
	enemies.mas = pix(MAS_ROWS, MAS_PAL)
	enemies.rondell = proc(16, 16, func(x: int, y: int) -> String:
		var dx := x - 7.5; var dy := y - 7.5; var d := sqrt(dx * dx + dy * dy)
		if d > 7.8: return ""
		if d > 4.6:
			var a := atan2(dy, dx)
			if d > 5.6 and d < 6.6 and int(floor((a + PI) / (PI / 4))) % 2 == 0: return "#ffffff"
			return "#4a4a5c"
		if (x == 6 or x == 9) and y == 6: return "#1b1430"
		if y == 9 and x >= 6 and x <= 9: return "#1b1430"
		return "#3cb371")
	enemies.puck = pix(["...kkkkkkkk...", ".kkddddddddkk.", "kddddddddddddk", "kdddwdddddwddk", "kddddddddddddk", "kkddrrrrrrddkk", "kkkkkkkkkkkkkk",
		".kkkkkkkkkkkk.", "...kkkkkkkk...", "..a........a..", ".aa........aa."], {"k": "#1b1430", "d": "#3a3550", "w": "#ffffff", "r": "#ff4d6d", "a": "#bfefff"})
	enemies.trolley = pix(["kk..............", ".k..............", ".kmmmmmmmmmmmmmm", ".kmgmgmgmgmgmgm.", "..mmmmmmmmmmmmm.", "..mgmgwgmgmgwgm.", "...mmmmmmmmmmm..",
		"...mgmgmgmgmgm..", "....mmmmmmmmm...", "....m.......m...", "...kkk.....kkk..", "...kkk.....kkk.."], {"k": "#1b1430", "m": "#c9c6d6", "g": "#6b6080", "w": "#ff4d6d"})
	enemies.popcorn = pix(["...ww..ww.....", "..wwwwwwwww...", ".wwwywwwwyww..", ".wwwwwwwwwwww.", "..rwrwrwrwrw..", "..rwkwrwkwrw..", "..rwrwrwrwrw..",
		"..rwrwkkrwrw..", "..rwrwrwrwrw..", "...rwrwrwrw...", "...rwrwrwrw...", "....rrrrrr...."], {"w": "#fff3d6", "y": "#ffd23f", "r": "#d64545", "k": "#1b1430"})
	enemies.lapp = pix(["yyyyyyyyyyyy", "ykkkkkkkkkky", "yyyyyyyyyyyy", "yykyyyyyykyy", "yyyyyyyyyyyy", "yyykkkkkkyyy", "yyyyyyyyyyyy", "yrrrrrrrrrry",
		"yyyyyyyyyyyy", "ykkkyyykkyyy", "yyyyyyyyyyyy", ".y.y.y.y.y.y"], {"y": "#fff2a8", "k": "#1b1430", "r": "#ff4d6d"})
	enemies.echo = pix(["....kkkkk.....", "...kkkkkkk....", "..kkkkkkkkk...", "..kkckkkckk...", "..kkckkkckk...", "..kkkkkkkkk...", "...kkkokkkk...",
		"...kkkkkkk....", "....kkkkkk....", ".....kkkkk.k..", "......kkk.k...", ".......kk.....", "........k....."], {"k": "#1b1430", "c": "#6fe3ff", "o": "#3a2a63"})
	enemies.snal = proc(18, 13, func(x: int, y: int) -> String:
		var cs := [[5, 6, 4.6], [10, 5, 5.2], [13, 8, 4.0], [8, 9, 4.0]]
		var inside := false; var edge := false
		for cc in cs:
			var d := Vector2(x - cc[0], y - cc[1]).length()
			if d <= cc[2]: inside = true
			if d > cc[2] - 1 and d <= cc[2]: edge = true
		if not inside: return "#8aa0d6" if ((y == 4 or y == 8) and x < 2) else ""
		if (x == 8 or x == 12) and y == 6: return "#1b1430"
		if x == 10 and (y == 9 or y == 10): return "#1b1430"
		return "#8aa0d6" if edge else "#eef3ff")

func _build_bosses() -> void:
	bosses.pendel_head = pix(["...y...y..y...y...", "...yyyyyyyyyyyy...", "...yryyyyyyyyry...", "..bbbbbbbbbbbbbb..", ".bbbbbbbybbbbbbbb.", "...ssssssssssss...",
		"...sskksssskkss...", "...ssssssssssss...", "...sggggggggggs...", "....ssssmmssss....", ".....ssssssss....."],
		{"y": "#ffd23f", "r": "#ff4d6d", "b": "#2a3d7a", "s": "#f2c9a0", "k": "#1b1430", "g": "#c9c6d6", "m": "#c98a70"})
	bosses.pendel_body = proc(18, 19, func(x: int, y: int) -> String:
		var dx := x - 8.5; var dy := y - 9.0; var d := sqrt(dx * dx + dy * dy)
		if d > 9: return ""
		if d > 7.6: return "#2a3d7a"
		var a := atan2(dy, dx); var kk := roundf(a / (PI / 6))
		if d > 5.4 and d < 6.8 and absf(a - kk * PI / 6) < 0.12: return "#1b1430"
		return "#fff3d6")
	bosses.r48 = proc(30, 30, func(x: int, y: int) -> String:
		var dx := x - 14.5; var dy := y - 14.5; var d := sqrt(dx * dx + dy * dy)
		if d > 14.6: return ""
		if d > 9:
			if d > 13.6: return "#2a2233"
			var a := atan2(dy, dx)
			if d > 11.2 and d < 12.4 and int(floor((a + PI) / (PI / 6))) % 2 == 0: return "#ffffff"
			return "#4a4a5c"
		if d > 8: return "#ffffff"
		if (x == 11 or x == 18) and (y == 12 or y == 13): return "#1b1430"
		if (y == 10 and (x == 10 or x == 19)) or (y == 11 and (x == 11 or x == 18)): return "#1b1430"
		if y == 18 and x >= 12 and x <= 17: return "#1b1430"
		if y == 17 and (x == 11 or x == 18): return "#1b1430"
		return "#3cb371")
	bosses.stormas = pix([".....nnnnnn.....", "....noooooon...."] + MAS_ROWS, MAS_PAL)
	bosses.ismaskin = pix(["......bbbbbbbbbbbbbbb...", ".....bwwwwwwwwwwwwwwwb..", ".....bwkkwwwwwwwwkkwwb..", ".....bwkkwwwwwwwwkkwwb..", ".....bwwwwwwwwwwwwwwwb..",
		".....bwwwwwmmmmmwwwwwb..", "..bbbbbbbbbbbbbbbbbbbbb.", ".bccccccccccccccccccccb.", ".bcyyyccccccccccccyyycb.", ".bccccccccccccccccccccb.", ".bccccccccccccccccccccbb",
		".bccccccccccccccccccccbs", "bbbbbbbbbbbbbbbbbbbbbbbs", "bggggggggggggggggggggbss", ".bkkb..........bkkb.sss.", ".bkkb..........bkkb..s.."],
		{"b": "#1b1430", "w": "#bfefff", "k": "#1b1430", "m": "#2a3d7a", "c": "#3c7ad6", "y": "#ffd23f", "g": "#6b6080", "s": "#eef3ff"})

## A restaurant table with a checked tablecloth, seen from the 3/4 view.
func table() -> Dictionary:
	return _prop("table", 22, 16, func(b: Brush) -> void:
		var wood := "#5a3620"; var cloth := "#f4f0ff"; var chk := "#d64545"
		b.R(wood, 3, 9, 1.6, 7); b.R(wood, 17.4, 9, 1.6, 7)
		b.Q(cloth, [[1, 2], [21, 2], [22, 10], [0, 10]])
		for i in 6:
			for j in 2:
				if (i + j) % 2 == 0: b.R(chk, 1.4 + i * 3.3, 2.6 + j * 3.4, 3.2, 3.2)
		b.R(U.shade(cloth, -0.18), 0, 10, 22, 1.4)
		for i in 7: b.R(chk if i % 2 == 0 else cloth, i * 3.2, 10, 3.2, 1.4)
		b.E("#ffe9a8", 11, 1.4, 0.7, 1.2); b.R("#f4f0ff", 10.5, 2, 1, 2.4),
		"#1b1430")

## The kitchen counter / serving hatch at the back of the restaurant.
func counter() -> Dictionary:
	return _prop("counter", 16, 22, func(b: Brush) -> void:
		b.R("#7a4a2a", 0, 6, 16, 16); b.R("#9c6438", 0, 6, 16, 1.2); b.R("#5a3620", 0, 20, 16, 2)
		for i in 4: b.R("#6a3e22", 1 + i * 4, 9, 0.6, 10)
		b.R("#c9c6d6", 0, 2, 16, 4.2); b.R("#e8e4f0", 0, 2, 16, 1)
		b.E("#f4f0ff", 5, 3, 2.6, 1.2); b.E("#d64545", 5, 2.8, 1.4, 0.6); b.R("#3a3550", 11, 0, 3, 3.4); b.R("#6fe3ff", 11.5, 0.5, 2, 1),
		"#1b1430")

# ================================================================ tall props
func _prop(key: String, w: int, h: int, fn: Callable, ol: String) -> Dictionary:
	if props.has(key): return props[key]
	var b := Brush.new(int(w * K4), int(h * K4), K4)
	fn.call(b)
	if ol != "": Brush.outline(b.img, U.c(ol))
	var s := spr(b.img, K4)
	props[key] = s
	return s

func round_tree(t1: String, t2: String, fruit: bool, v: int, small: bool) -> Dictionary:
	var r := U.rng(v, 7, 3)
	var h := (42 + int(r.f() * 4)) if small else (50 + int(r.f() * 9))
	var w := 30 if small else 34
	return _prop("rt%s%d%s%s" % [t1, v, fruit, small], w, h, func(b: Brush) -> void:
		var cx := w / 2.0; var bark := "#5a3620"; var barkD := "#3a2214"; var barkL := "#80522f"
		var dk := U.shade(t1, -0.4); var md := U.shade(t1, -0.17); var lt := U.shade(t1, 0.14); var hl := t2
		var tb := h - 1.0; var tt := h - 27.0
		b.Q(bark, [[cx - 2.6, tt], [cx + 2.6, tt], [cx + 3.1, tb - 3], [cx + 6, tb], [cx - 6, tb], [cx - 3.1, tb - 3]])
		b.Q(barkD, [[cx + 0.9, tt], [cx + 2.6, tt], [cx + 3.1, tb - 3], [cx + 6, tb], [cx + 2, tb]])
		b.Q(barkL, [[cx - 2.6, tt], [cx - 1.5, tt], [cx - 1.9, tb - 2], [cx - 3.6, tb - 0.6]])
		for i in 9: b.R(barkD, cx - 2 + r.f() * 3.6, tt + 3 + r.f() * (tb - tt - 7), 0.3, 1.4 + r.f() * 2.2)
		b.Q(bark, [[cx - 1.2, tt + 3], [cx + 0.8, tt + 3], [cx - 5, tt - 6], [cx - 6.6, tt - 5]])
		b.Q(bark, [[cx - 0.2, tt + 4], [cx + 1.6, tt + 2], [cx + 6.2, tt - 6], [cx + 7.2, tt - 4]])
		var top := 3.0; var ry := (tt - top) / 2 + 4.5; var ccy := top + ry; var rx := w / 2.0 - 2.2
		var cl := []
		for i in 18:
			var a := r.f() * TAU; var d := sqrt(r.f())
			cl.append([cx + cos(a) * d * (rx - 5), ccy + sin(a) * d * (ry - 5), 4.4 + r.f() * 2.6])
		cl.append([cx, ccy, minf(rx, ry) - 3])
		cl.sort_custom(func(p, q): return p[1] < q[1])
		for p in cl: b.E(dk, p[0] + 0.4, p[1] + 1.1, p[2] + 0.6, p[2] * 0.9 + 0.6)
		for p in cl: b.E(md, p[0], p[1], p[2], p[2] * 0.9)
		for p in cl:
			if p[1] < ccy + ry * 0.45: b.E(t1, p[0] - p[2] * 0.15, p[1] - p[2] * 0.22, p[2] * 0.76, p[2] * 0.64)
		for p in cl:
			if p[1] < ccy + 1: b.E(lt, p[0] - p[2] * 0.32, p[1] - p[2] * 0.36, p[2] * 0.46, p[2] * 0.38)
		for p in cl:
			if p[1] < ccy - 2 and p[0] < cx + 4: b.E(hl, p[0] - p[2] * 0.42, p[1] - p[2] * 0.48, p[2] * 0.2, p[2] * 0.15)
		for i in 90:
			var a := r.f() * TAU; var d := sqrt(r.f()); var x := cx + cos(a) * d * rx * 0.9; var y := ccy + sin(a) * d * ry * 0.9
			b.R((lt if r.f() < 0.5 else hl) if y < ccy - 2 else (dk if r.f() < 0.6 else md), x, y, 0.5, 0.5)
		if fruit:
			for i in 10:
				var a := r.f() * TAU; var d := sqrt(r.f()) * 0.8; var x := cx + cos(a) * d * rx; var y := ccy + sin(a) * d * ry
				b.E("#c42a4a", x, y + 0.3, 0.95, 0.95); b.E("#ff4d6d", x, y, 0.9, 0.9); b.R("#ffc0d0", x - 0.5, y - 0.6, 0.4, 0.4),
		U.shade(t1, -0.62).to_html(false))

func pine(t1: String, t2: String, v: int) -> Dictionary:
	var r := U.rng(v, 9, 5)
	var h := 54 + int(r.f() * 9); var w := 28
	return _prop("pn%s%d" % [t1, v], w, h, func(b: Brush) -> void:
		var cx := w / 2.0; var dk := U.shade(t1, -0.42); var md := U.shade(t1, -0.16); var lt := U.shade(t1, 0.16)
		b.Q("#4a2c18", [[cx - 1.8, h - 13], [cx + 1.8, h - 13], [cx + 2.6, h - 1], [cx - 2.6, h - 1]])
		b.R("#2e1a0e", cx + 0.6, h - 13, 1.3, 12); b.R("#6b4226", cx - 1.7, h - 13, 0.6, 12)
		var span := h - 15.0
		for i in 5:
			var y0 := 1.5 + i * span / 5 * 0.86; var y1 := y0 + span / 5 * 1.5; var hw := 3.6 + i * 2.3 + r.f() * 0.8
			var pts := [[cx, y0]]
			for j in 9: pts.append([cx + hw - 2 * hw * j / 8.0, y1 - (1.8 if j % 2 else 0.0) + (r.f() - 0.5) * 0.6])
			var sh := []
			for p in pts: sh.append([p[0] + 0.3, p[1] + 1.2])
			b.Q(dk, sh); b.Q(md, pts)
			b.Q(t1, [[cx, y0 + 0.4], [cx - hw * 0.88, y1 - 1.6], [cx + hw * 0.15, y1 - 1.6]])
			b.Q(lt, [[cx - 0.4, y0 + 1.6], [cx - hw * 0.6, y1 - 2.6], [cx - hw * 0.18, y1 - 2.6]])
			for k in 7: b.R(t2, cx - hw * 0.75 + r.f() * hw * 0.7, y0 + 3 + r.f() * (y1 - y0 - 5), 0.5, 0.5)
			for k in 6: b.R(dk, cx + r.f() * hw * 0.75, y0 + 4 + r.f() * (y1 - y0 - 5), 0.4, 0.9)
		b.E(t2, cx, 1.6, 0.7, 0.7),
		U.shade(t1, -0.64).to_html(false))

func lamp() -> Dictionary:
	return _prop("lamp", 14, 46, func(b: Brush) -> void:
		var ir := "#2a2233"; var irL := "#4f4560"; var irD := "#14101c"; var cx := 7.0
		b.Q(ir, [[cx - 3.6, 45.5], [cx + 3.6, 45.5], [cx + 2.4, 41], [cx - 2.4, 41]]); b.R(irL, cx - 2.9, 41.6, 0.8, 3.4); b.R(irD, cx - 3.6, 45, 7.2, 0.5)
		b.R(ir, cx - 1, 11, 2, 31); b.R(irL, cx - 0.8, 11, 0.55, 31); b.R(irD, cx + 0.55, 11, 0.45, 31)
		for yy in [20, 31, 39]:
			b.R(ir, cx - 1.8, yy, 3.6, 1.2); b.R(irL, cx - 1.8, yy, 3.6, 0.35)
		b.Q(ir, [[cx - 3.4, 9], [cx + 3.4, 9], [cx + 2, 11.6], [cx - 2, 11.6]])
		b.Q(ir, [[cx - 4.6, 2.6], [cx + 4.6, 2.6], [cx + 3.9, 9.2], [cx - 3.9, 9.2]])
		b.Q("#ffe9a8", [[cx - 3.7, 3.4], [cx + 3.7, 3.4], [cx + 3.2, 8.6], [cx - 3.2, 8.6]]); b.R("#fffbe6", cx - 2.6, 3.8, 2, 4.4); b.R("#ffcf70", cx - 3.2, 7.6, 6.4, 1)
		b.R(ir, cx - 0.25, 3.4, 0.5, 5.2); b.R(ir, cx - 3.6, 5.8, 7.2, 0.4)
		b.Q(ir, [[cx - 5.2, 3], [cx, -0.2], [cx + 5.2, 3]]); b.R(irL, cx - 4, 2.2, 3.6, 0.4); b.E(ir, cx, 0.2, 1, 1),
		"#0e0a16")

func pillar() -> Dictionary:
	return _prop("pillar", 16, 40, func(b: Brush) -> void:
		var s := "#6b4f8f"; var sL := "#a688cc"; var sD := "#3a2257"; var sM := "#563c7a"; var gold := "#ffd23f"; var B := 34.0
		b.R(sD, 1, B - 0.5, 14, 6.5); b.R(s, 1.4, B - 0.2, 13.2, 1.4); b.R(sL, 1.4, B - 0.2, 13.2, 0.4); b.R(sM, 0, B + 3.6, 16, 2.4); b.R(sL, 0, B + 3.6, 16, 0.45)
		b.R(s, 3, 9, 10, B - 9); b.R(sL, 3, 9, 1.2, B - 9); b.R(sD, 11.8, 9, 1.2, B - 9)
		for i in 4:
			b.R(sM, 4.6 + i * 2.1, 10, 0.7, B - 11); b.R(U.shade(s, 0.2), 4.1 + i * 2.1, 10, 0.4, B - 11)
		b.R(gold, 3, 20.4, 10, 0.9); b.R(U.shade(gold, -0.35), 3, 21.3, 10, 0.35)
		b.R(sM, 1.6, 5, 12.8, 4); b.R(sL, 1.6, 5, 12.8, 0.6); b.R(sD, 1.6, 8.4, 12.8, 0.6)
		b.R(s, 0, 1.8, 16, 3.4); b.R(sL, 0, 1.8, 16, 0.55); b.R(sD, 0, 4.8, 16, 0.45)
		b.E(gold, 8, 3.5, 1.2, 1.2); b.E(gold, 3, 3.5, 0.6, 0.6); b.E(gold, 13, 3.5, 0.6, 0.6),
		"#1e1030")

# ================================================================ odd animals of Bofinksvägen
func _build_animals() -> void:
	var A := {
		"hedgehog": ["Hedgehog Henrik", ["......oo......", ".....oWWo.....", ".....oooo.....", "...bbbbbbbs...", "..bBbBbBbsss..", ".bbbbbbbbsksn.",
			".bBbBbBbbssss.", "..bbbbbbbsss..", "...ff...ff...."],
			{"o": "#ff7a2a", "W": "#ffffff", "b": "#5a4030", "B": "#8a6a50", "s": "#e8c8a0", "k": "#1b1430", "n": "#1b1430", "f": "#3a2a20"}],
		"crow": ["Professor Crow", ["....kkkk......", "...kkkkkk.....", "..kkgkgkkyy...", "..kkkkkkkyy...", "...kkkkkk.....", "..kkkkkkkk....",
			".kkkkkkkkkk...", ".kkkKkkkkkk...", "..kkkkkkkk....", "....y..y......", "...yy.yy......"],
			{"k": "#2a2a3a", "K": "#4a4a6a", "g": "#c9e8ff", "y": "#ffb020"}],
		"cat": ["Rex (a cat)", ["..o.....o.....", ".oko...oko....", ".okkoooookko..", ".okkkkkkkkko..", ".okgkkkkgkko..", ".okkkpkkkkko..",
			"..ooorroooo...", "..okkkkkkkko.t", "..okkkkkkkkoot", "..okko..okko..", "..ooo....ooo.."],
			{"o": "#1b1430", "k": "#e8a050", "g": "#8affc1", "p": "#ff9ec7", "r": "#d64545", "t": "#e8a050"}],
		"moose": ["Mini-Moose", ["bb.......bb....", ".bbb...bbb.....", "..bbbbbbb......", "....mmm........", "...mmmmm.......", "...mkmkm.......",
			"...mmmmmm......", "....mnnm.mmmmm.", "....mmmmmmmmmmm", ".....mmmmmmmmmm", ".....mm.....mm.", ".....mm.....mm.", "....ddd....ddd."],
			{"b": "#d8c8a0", "m": "#6a4a30", "k": "#1b1430", "n": "#3a2a20", "d": "#2a1a10"}],
		"duck": ["The Duck", ["....yyyy.....", "...yyyyyy....", "...yykyyyoo..", "...yyyyyyoo..", "....yyyyy....", ".yyyyyyyyyy..",
			"yyyyyyyyyyyy.", ".yyyyyyyyyy..", "..yyyyyyyy...", "....o..o.....", "...oo.oo....."],
			{"y": "#ffd23f", "k": "#1b1430", "o": "#ff8a2a"}],
	}
	for k in A:
		var s := pix(A[k][1], A[k][2])
		npcs[k] = {"name": A[k][0], "spr": s, "face": s, "animal": true}

# ================================================================ loaf Cozmo
## Cozmo as a small loaf creature: golden crust in her hair colour, a soft crumb face,
## the braid on the back, a yellow hood collar and two little green feet.
var loaf := {}

func _paint_loaf(view: String, step: int, expr: String, K: float = 4.0, w: int = 22, h: int = 20) -> Image:
	var b := Brush.new(int(w * K), int(h * K), K)
	var crust := "#c8955a"; var crustD := "#9a6a38"; var crustL := "#e2b47a"; var crumb := "#f6e2bc"; var k := "#1a1420"
	var cx := w / 2.0
	# feet
	var lift := [1.2 if step == 1 else 0.0, 1.2 if step == 2 else 0.0]
	if view == "side":
		b.E("#36924f", cx - 3 + (1.5 if step == 1 else 0.0), h - 2.2 - lift[0], 2.2, 1.6); b.E("#4cc36a", cx + 3 - (1.5 if step == 2 else 0.0), h - 2.2 - lift[1], 2.2, 1.6)
	else:
		b.E("#4cc36a", cx - 4, h - 2.2 - lift[0], 2.2, 1.6); b.E("#4cc36a", cx + 4, h - 2.2 - lift[1], 2.2, 1.6)
	# loaf body: a domed top on a rounded block
	b.E(crustD, cx, h - 7.2, 10.2, 5.8); b.E(crustD, cx, h - 12, 9.6, 7.2)
	b.E(crust, cx, h - 7.6, 9.6, 5.4); b.E(crust, cx - 0.3, h - 12.4, 9.0, 6.8)
	b.E(crustL, cx - 3, h - 16, 4.0, 2.0)
	if view == "front":
		b.E(crumb, cx, h - 8.4, 7.4, 4.8)                       # the soft cut face
		b.R("#f2c94c", cx - 7, h - 4.6, 14, 1.3)                # yellow hood collar
		var ey := h - 9.6
		if expr == "happy":
			for x in [cx - 3.2, cx + 2.0]:
				b.R(k, x - 0.2, ey + 0.8, 0.5, 0.5); b.R(k, x + 0.3, ey + 0.3, 0.8, 0.5); b.R(k, x + 1.0, ey + 0.8, 0.5, 0.5)
		else:
			for x in [cx - 2.6, cx + 2.6]:
				b.E("#ffffff", x, ey + 1, 1.5, 1.4); b.R(k, x - 0.55, ey + 0.3, 1.1, 1.5); b.R("#ffffff", x - 0.4, ey + 0.4, 0.4, 0.4)
		b.E("#ffb0b8", cx - 5, h - 7.4, 1.2, 0.6); b.E("#ffb0b8", cx + 5, h - 7.4, 1.2, 0.6)
		b.R(k, cx - 0.8, h - 6.6, 1.6, 0.4); b.R(k, cx - 1.2, h - 7.0, 0.45, 0.45); b.R(k, cx + 0.8, h - 7.0, 0.45, 0.45)
		for i in 3: b.Q(crustD, [[cx - 6 + i * 4, h - 17.5], [cx - 4 + i * 4, h - 17.5], [cx - 2.5 + i * 4, h - 14.5], [cx - 4.5 + i * 4, h - 14.5]])   # bread slashes
	elif view == "back":
		for i in 3: b.Q(crustD, [[cx - 6 + i * 4, h - 17.5], [cx - 4 + i * 4, h - 17.5], [cx - 2.5 + i * 4, h - 14.5], [cx - 4.5 + i * 4, h - 14.5]])
		braid_at(b, cx, h - 12, 0, 3)
	else:
		b.E(crumb, cx + 5.5, h - 8.4, 3.2, 4.4)
		b.E("#ffffff", cx + 6, h - 8.6, 1.2, 1.3); b.R(k, cx + 6.1, h - 9.3, 0.9, 1.4)
		b.E("#ffb0b8", cx + 5, h - 6.6, 1.0, 0.5)
		braid_at(b, cx - 8.5, h - 11, -0.05, 3)
		for i in 2: b.Q(crustD, [[cx - 4 + i * 4, h - 17.5], [cx - 2 + i * 4, h - 17.5], [cx - 0.5 + i * 4, h - 14.5], [cx - 2.5 + i * 4, h - 14.5]])
	Brush.volume(b.img, K / 2.0)
	Brush.outline(b.img, U.c("#3a2414")); Brush.outline(b.img, U.c("#3a2414"))
	return b.img

func _build_loaf() -> void:
	loaf.spr = spr(_paint_loaf("front", 0, "")); loaf.walk = spr(_paint_loaf("front", 1, "")); loaf.walk2 = spr(_paint_loaf("front", 2, ""))
	loaf.back = spr(_paint_loaf("back", 0, "")); loaf.backW = spr(_paint_loaf("back", 1, "")); loaf.backW2 = spr(_paint_loaf("back", 2, ""))
	loaf.side = spr(_paint_loaf("side", 0, "")); loaf.sideW = spr(_paint_loaf("side", 1, ""))
	loaf.sideL = flipped(loaf.side); loaf.sideWL = flipped(loaf.sideW)
	loaf.happy = spr(_paint_loaf("front", 0, "happy"))
	loaf.face = spr(_paint_loaf("front", 0, "", 8.0))
	loaf.face_happy = spr(_paint_loaf("front", 0, "happy", 8.0))

# ================================================================ Shade, Cozmo's living shadow
var shade := {}

## A dark see-through copy of an image, with two glowing eyes at the given brush positions.
func _silhouette(src: Image, k: float, ox: float, eyes: Array, taper: bool = false, halfw: float = 9.5) -> Dictionary:
	var im: Image = src.duplicate()
	for y in im.get_height():
		for x in im.get_width():
			var c := im.get_pixel(x, y)
			if c.a > 0.0: im.set_pixel(x, y, Color(0.07, 0.03, 0.13, c.a))
	if taper:   # no legs: from the waist down the body narrows into a wisp that ends at the ground
		var y0 := 29.0; var y1 := float(im.get_height()) / k
		for py in range(int(y0 * k), im.get_height()):
			var f := (py / k - y0) / (y1 - y0)
			var half := halfw * pow(1.0 - f, 1.4) + 0.4 + sin(f * 9.0) * 0.6 * (1.0 - f)
			var a := 1.0 - 0.55 * f
			for px in im.get_width():
				var ux := px / k + ox
				im.set_pixel(px, py, Color(0.07, 0.03, 0.13, a) if absf(ux - 14.0) <= half else Color(0, 0, 0, 0))
	var b := Brush.new(1, 1, k, ox); b.img = im
	for e in eyes:
		b.E("#3a1a6a", e[0], e[1], 1.9, 1.5); b.E("#c8a8ff", e[0], e[1], 1.3, 0.9); b.E("#ffffff", e[0] - 0.2, e[1] - 0.2, 0.5, 0.4)
	return spr(im, 4.0 if k == 2.0 else 6.0) if k != 8.0 else spr(im, 8.0)

func _build_shade() -> void:
	var front := [[10.75, 14.0], [17.25, 14.0]]
	shade.spr = _silhouette(cozmo.spr.img, 2.0, 0.0, front, true)
	shade.back = _silhouette(cozmo.back.img, 2.0, 0.0, [], true)
	shade.side = _silhouette(cozmo.side.img, 2.0, 0.0, [[18.4, 14.0]], true, 7.0)
	shade.sideL = flipped(shade.side)
	shade.faces = {}
	for e in ["neutral", "happy", "sad", "surprised", "smug", "worried", "angry"]:
		shade.faces[e] = _shade_face(e)
	shade.face = shade.faces.neutral

## Shade's portrait: a dark head with glowing eyes (and sometimes a faint glowing mouth) for each mood.
func _shade_face(expr: String) -> Dictionary:
	var sil := _silhouette(cozmo.faces.neutral.img, 6.0, 1.0, [])
	var b := Brush.new(1, 1, 6.0, 1.0); b.img = sil.img
	var dark := Color(0.07, 0.03, 0.13); var rim := "#3a1a6a"; var g := "#c8a8ff"; var hi := "#ffffff"
	var eye := func(x: float, y: float, rx: float, ry: float) -> void:
		b.E(rim, x, y, rx + 0.6, ry + 0.6); b.E(g, x, y, rx, ry); b.E(hi, x - rx * 0.3, y - ry * 0.3, rx * 0.35, ry * 0.35)
	var L := 10.75; var Rr := 17.25; var y := 14.0
	match expr:
		"happy":
			for x in [L, Rr]:
				b.R(rim, x - 1.6, y - 0.4, 3.2, 1.6)
				b.R(g, x - 1.3, y + 0.3, 0.7, 0.6); b.R(g, x - 0.6, y - 0.3, 1.2, 0.6); b.R(g, x + 0.6, y + 0.3, 0.7, 0.6)
			b.R(g, 12.6, 18.2, 2.8, 0.5); b.R(g, 12.1, 17.7, 0.6, 0.6); b.R(g, 15.3, 17.7, 0.6, 0.6)
		"sad":
			eye.call(L, y + 0.4, 1.3, 0.9); eye.call(Rr, y + 0.4, 1.3, 0.9)
			b.Q(dark, [[L - 2.2, y - 1.6], [L + 2.2, y - 1.6], [L + 2.2, y - 0.4], [L - 2.2, y + 0.6]])   # droopy lids
			b.Q(dark, [[Rr - 2.2, y - 1.6], [Rr + 2.2, y - 1.6], [Rr + 2.2, y + 0.6], [Rr - 2.2, y - 0.4]])
			b.E("#8ab8ff", L - 0.4, y + 2.6, 0.45, 0.8)
			b.R(g, 12.8, 18.0, 2.4, 0.5); b.R(g, 12.3, 18.5, 0.6, 0.6); b.R(g, 15.1, 18.5, 0.6, 0.6)
		"surprised":
			eye.call(L, y, 1.9, 1.8); eye.call(Rr, y, 1.9, 1.8)
			b.E(dark, L, y + 0.2, 0.5, 0.5); b.E(dark, Rr, y + 0.2, 0.5, 0.5)
			b.E(g, 14, 18.6, 0.8, 1.0); b.E(dark, 14, 18.7, 0.4, 0.55)
		"smug":
			eye.call(L, y, 1.3, 0.9); eye.call(Rr, y, 1.3, 0.9)
			b.R(dark, L - 2.2, y - 1.6, 4.4, 1.5); b.R(dark, Rr - 2.2, y - 1.6, 4.4, 1.5)
			b.R(g, 12.8, 18.0, 1.8, 0.5); b.R(g, 14.6, 17.5, 0.6, 0.6); b.R(g, 15.1, 17.0, 0.5, 0.5)
		"worried":
			eye.call(L, y + 0.2, 0.8, 0.8); eye.call(Rr, y + 0.2, 0.8, 0.8)
			for i in 4: b.R(g, 12.4 + i * 0.8, 18.0 + (0.4 if i % 2 else 0.0), 0.8, 0.45)
		"angry":
			eye.call(L, y, 1.3, 0.9); eye.call(Rr, y, 1.3, 0.9)
			b.Q(dark, [[L - 2.4, y - 2.0], [L + 2.4, y - 2.0], [L + 2.4, y + 0.2]])
			b.Q(dark, [[Rr - 2.4, y - 2.0], [Rr + 2.4, y - 2.0], [Rr - 2.4, y + 0.2]])
		_:
			eye.call(L, y, 1.3, 0.9); eye.call(Rr, y, 1.3, 0.9)
	var d := spr(b.img, 6.0)
	d.w = cozmo.faces.neutral.w; d.h = cozmo.faces.neutral.h
	return d

# ================================================================ Murk, the other shadow (Shade's opposite)
var murk := {}

## Like _silhouette, but with ember-orange eyes and a little jagged grin.
func _murk_sil(src: Image, k: float, ox: float, eyes: Array, grin: Vector2, halfw: float = 9.5) -> Dictionary:
	var d := _silhouette(src, k, ox, [], true, halfw)
	var b := Brush.new(1, 1, k, ox); b.img = d.img
	for e in eyes:
		b.Q("#5a1a0a", [[e[0] - 1.9, e[1] - 0.6], [e[0] + 1.9, e[1] - 1.4], [e[0] + 1.6, e[1] + 1.2], [e[0] - 1.6, e[1] + 1.0]])
		b.Q("#ff8a3a", [[e[0] - 1.3, e[1] - 0.3], [e[0] + 1.3, e[1] - 0.9], [e[0] + 1.0, e[1] + 0.7], [e[0] - 1.0, e[1] + 0.6]])
		b.R("#ffe0a0", e[0] - 0.3, e[1] - 0.4, 0.5, 0.4)
	if grin.x > 0:
		for i in 5: b.Q("#ff8a3a", [[grin.x - 2.5 + i, grin.y], [grin.x - 1.5 + i, grin.y], [grin.x - 2 + i, grin.y + 0.9]])
	d.tex = ImageTexture.create_from_image(d.img)   # rebuild the texture now that the eyes are painted on
	return d

func _build_murk() -> void:
	var front := [[10.75, 14.0], [17.25, 14.0]]
	murk.spr = _murk_sil(cozmo.spr.img, 2.0, 0.0, front, Vector2(14, 17.6))
	murk.side = _murk_sil(cozmo.side.img, 2.0, 0.0, [[18.4, 14.0]], Vector2(20, 17.6), 7.0)
	murk.sideL = flipped(murk.side)
	murk.back = _murk_sil(cozmo.back.img, 2.0, 0.0, [], Vector2.ZERO)
	var f := _murk_sil(cozmo.faces.neutral.img, 6.0, 1.0, front, Vector2(14, 18.2))
	f.w = cozmo.faces.neutral.w; f.h = cozmo.faces.neutral.h
	murk.face = f

# ================================================================ the shadows of Shadow City (Shade's silhouette, tinted and resized)
func _build_shadow_folk() -> void:
	var folk := {
		"shadow_grey": ["A Grey Shadow", 1.0, Color(0.75, 0.75, 0.85, 0.85)], "shadow_passer": ["A Passing Shadow", 0.95, Color(0.65, 0.65, 0.8, 0.75)],
		"shadow_kid": ["A Small Shadow", 0.68, Color(0.9, 0.85, 1.0, 0.9)], "shadow_kid2": ["Another Small Shadow", 0.62, Color(0.85, 0.9, 1.0, 0.9)],
		"shadow_old": ["An Old Shadow", 1.0, Color(0.6, 0.6, 0.7, 0.85)], "shadow_pendel": ["A Shadow in a Cap", 1.1, Color(0.7, 0.72, 1.0, 0.9)],
		"shadow_guard": ["The Spire Guard", 1.4, Color(0.5, 0.5, 0.62, 0.95)], "shadow_clerk": ["The Receptionist", 1.0, Color(0.7, 0.85, 0.9, 0.9)]}
	for k in folk:
		npcs[k] = {"name": folk[k][0], "spr": shade.spr, "face": enemies.echo, "scale": folk[k][1], "tint": folk[k][2], "animal": false, "shadow": true}

## Umbra's Spire: a black tower that disappears up into the dark, full of cold little windows, with Umbra's eyes at the top.
func spire() -> Dictionary:
	return _prop("spire", 128, 230, func(b: Brush) -> void:
		var body := "#120c1e"; var edge := "#2a2040"; var win := "#6fe3ff"
		b.Q(body, [[14, 229], [114, 229], [102, 60], [88, 20], [64, 0], [40, 20], [26, 60]])
		b.Q(edge, [[14, 229], [22, 229], [33, 60], [26, 60]]); b.Q("#0a0612", [[106, 229], [114, 229], [102, 60], [96, 60]])
		var r := U.rng(4, 4, 4)
		for row in range(0, 22):
			var y := 70.0 + row * 7.0
			var half := lerpf(36.0, 48.0, row / 21.0)
			var x := 64.0 - half + 6.0
			while x < 64.0 + half - 8.0:
				if r.f() < 0.45: b.R(win if r.f() < 0.7 else "#3a8aa0", x, y, 2.4, 3.2)
				x += 7.0
		b.R("#1e1630", 50, 205, 28, 24); b.R("#3a2a63", 52, 207, 24, 22); b.R("#0a0612", 63, 207, 1, 22)   # the door
		b.E("#6fe3ff", 54, 36, 3.4, 1.8); b.E("#6fe3ff", 74, 36, 3.4, 1.8); b.E("#d8fbff", 54, 36, 1.6, 0.9); b.E("#d8fbff", 74, 36, 1.6, 0.9),
		"#05030a")
