class_name Brush
extends RefCounted
## Paints shapes into an Image at k image-pixels per unit (same idea as the web version's brush()).
## R = rectangle, E = ellipse, Q = polygon, D = single unit dot. Colours may be Color or strings.

var img: Image
var k: float
var ox: float

func _init(w: int, h: int, kk: float = 1.0, oxx: float = 0.0) -> void:
	img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	k = kk
	ox = oxx

func _px(x: int, y: int, col: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height(): return
	if col.a >= 0.999:
		img.set_pixel(x, y, col)
	else:
		var d := img.get_pixel(x, y)
		if d.a <= 0.0:
			img.set_pixel(x, y, col)
		else:
			img.set_pixel(x, y, Color(d.r + (col.r - d.r) * col.a, d.g + (col.g - d.g) * col.a, d.b + (col.b - d.b) * col.a, max(d.a, col.a)))

func R(cv, x: float, y: float, w: float, h: float) -> void:
	if w <= 0 or h <= 0: return
	var col: Color = U.c(cv)
	var rx := roundi((x - ox) * k)
	var ry := roundi(y * k)
	var rw := maxi(1, roundi(w * k))
	var rh := maxi(1, roundi(h * k))
	if col.a >= 0.999:
		var r := Rect2i(rx, ry, rw, rh).intersection(Rect2i(0, 0, img.get_width(), img.get_height()))
		if r.size.x > 0 and r.size.y > 0: img.fill_rect(r, col)
	else:
		for yy in range(ry, ry + rh):
			for xx in range(rx, rx + rw): _px(xx, yy, col)

func D(cv, x: float, y: float) -> void:
	R(cv, x, y, 1, 1)

func E(cv, cx: float, cy: float, rx: float, ry: float) -> void:
	var col: Color = U.c(cv)
	for fy in range(floori((cy - ry) * k), ceili((cy + ry) * k) + 1):
		for fx in range(floori((cx - rx - ox) * k), ceili((cx + rx - ox) * k) + 1):
			var dx := ((fx + 0.5) / k + ox - cx) / rx
			var dy := ((fy + 0.5) / k - cy) / ry
			if dx * dx + dy * dy <= 1.0: _px(fx, fy, col)

func Q(cv, pts: Array) -> void:
	var col: Color = U.c(cv)
	var x0 := 1e9; var x1 := -1e9; var y0 := 1e9; var y1 := -1e9
	for p in pts:
		x0 = min(x0, p[0]); x1 = max(x1, p[0]); y0 = min(y0, p[1]); y1 = max(y1, p[1])
	var n := pts.size()
	for fy in range(floori(y0 * k), ceili(y1 * k) + 1):
		var py := (fy + 0.5) / k
		for fx in range(floori((x0 - ox) * k), ceili((x1 - ox) * k) + 1):
			var px := (fx + 0.5) / k + ox
			var ins := false
			var j := n - 1
			for i in n:
				var xi: float = pts[i][0]; var yi: float = pts[i][1]
				var xj: float = pts[j][0]; var yj: float = pts[j][1]
				if ((yi > py) != (yj > py)) and (px < (xj - xi) * (py - yi) / (yj - yi) + xi): ins = not ins
				j = i
			if ins: _px(fx, fy, col)

# ---------------------------------------------------------------- whole-image passes
## A one-pixel outline around everything opaque.
static func outline(im: Image, col: Color) -> void:
	var w := im.get_width(); var h := im.get_height()
	var a := PackedByteArray(); a.resize(w * h)
	for y in h:
		for x in w: a[y * w + x] = 1 if im.get_pixel(x, y).a > 0.0 else 0
	for y in h:
		for x in w:
			if a[y * w + x]: continue
			if (x > 0 and a[y * w + x - 1]) or (x < w - 1 and a[y * w + x + 1]) or (y > 0 and a[(y - 1) * w + x]) or (y < h - 1 and a[(y + 1) * w + x]):
				im.set_pixel(x, y, col)

## Soft volume: light rim top/left of the silhouette, shade bottom/right.
static func volume(im: Image, K: float) -> void:
	var w := im.get_width(); var h := im.get_height()
	var d1 := maxi(1, roundi(K * 0.9)); var d2 := maxi(1, roundi(K * 1.6))
	var a := PackedByteArray(); a.resize(w * h)
	for y in h:
		for x in w: a[y * w + x] = 1 if im.get_pixel(x, y).a > 0.0 else 0
	var op := func(x: int, y: int) -> bool: return x >= 0 and y >= 0 and x < w and y < h and a[y * w + x] == 1
	for y in h:
		for x in w:
			if not a[y * w + x]: continue
			var col := im.get_pixel(x, y)
			if not op.call(x - d1, y) or not op.call(x, y - d1):
				im.set_pixel(x, y, Color(col.r + (1 - col.r) * 0.16, col.g + (1 - col.g) * 0.16, col.b + (1 - col.b) * 0.16, col.a))
			elif not op.call(x + d2, y) or not op.call(x, y + d2) or not op.call(x + d1, y + d1):
				im.set_pixel(x, y, Color(col.r * 0.78, col.g * 0.78, col.b * 0.78, col.a))

## Scale2x / EPX upscale (keeps pixel-art edges smooth when a tiny sprite is shown big).
static func scale2x(src: Image) -> Image:
	var w := src.get_width(); var h := src.get_height()
	var out := Image.create(w * 2, h * 2, false, Image.FORMAT_RGBA8)
	var at := func(x: int, y: int) -> Color:
		if x < 0 or y < 0 or x >= w or y >= h: return Color(0, 0, 0, 0)
		return src.get_pixel(x, y)
	for y in h:
		for x in w:
			var P: Color = src.get_pixel(x, y)
			var A: Color = at.call(x, y - 1); var B: Color = at.call(x + 1, y)
			var C: Color = at.call(x - 1, y); var Dd: Color = at.call(x, y + 1)
			out.set_pixel(x * 2, y * 2, A if (C == A and C != Dd and A != B) else P)
			out.set_pixel(x * 2 + 1, y * 2, B if (A == B and A != C and B != Dd) else P)
			out.set_pixel(x * 2, y * 2 + 1, C if (Dd == C and Dd != B and C != A) else P)
			out.set_pixel(x * 2 + 1, y * 2 + 1, Dd if (B == Dd and B != A and Dd != C) else P)
	return out
