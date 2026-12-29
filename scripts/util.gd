extends Node
## Small shared helpers (autoload "U"): colours, hashing, seeded random, text wrapping, input map, font.

const TS := 16                     # one map tile in game pixels
const W := 320
const H := 240
const INK := Color("#1b1430")
const SKIN := Color("#f2c9a0")

var font: Font

func _ready() -> void:
	font = load("res://fonts/PressStart2P-Regular.ttf")
	_setup_input()

# ---------------------------------------------------------------- colours
var _cc := {}
## Accepts Color, "#rrggbb" or "rgba(r,g,b,a)".
func c(v) -> Color:
	if v is Color: return v
	var s: String = v
	if _cc.has(s): return _cc[s]
	var out: Color
	if s.begins_with("rgba("):
		var p := s.substr(5, s.length() - 6).split(",")
		out = Color(float(p[0]) / 255.0, float(p[1]) / 255.0, float(p[2]) / 255.0, float(p[3]))
	else:
		out = Color(s)
	_cc[s] = out
	return out

## Lighten (f>0) or darken (f<0) a colour, like the web version's shade().
func shade(v, f: float) -> Color:
	var col := c(v)
	if f < 0.0:
		return Color(col.r * (1.0 + f), col.g * (1.0 + f), col.b * (1.0 + f), col.a)
	return Color(col.r + (1.0 - col.r) * f, col.g + (1.0 - col.g) * f, col.b + (1.0 - col.b) * f, col.a)

# ---------------------------------------------------------------- hashing / random
func hash2(x: int, y: int) -> int:
	var h: int = ((x * 374761393 + y * 668265263) & 0xffffffff) ^ 0x5bd1e995
	h = ((h ^ (h >> 13)) * 1274126177) & 0xffffffff
	return (h ^ (h >> 16)) & 0xffffffff

## Deterministic random stream for a tile/seed: call .f() for floats in [0,1).
class Rng:
	var s: int
	func _init(seed_v: int) -> void:
		s = seed_v & 0xffffffff
		if s == 0: s = 1
	func f() -> float:
		s ^= (s << 13) & 0xffffffff
		s ^= s >> 17
		s ^= (s << 5) & 0xffffffff
		s &= 0xffffffff
		return float(s) / 4294967296.0
	func pick(a: Array):
		return a[int(f() * a.size())]

func rng(tx: int, ty: int, salt: int = 0) -> Rng:
	return Rng.new(hash2(tx * 7 + salt * 131 + 3, ty * 13 + salt * 17 + 5))

func pick(a: Array):
	return a[randi() % a.size()]

# ---------------------------------------------------------------- text
func wrap(text: String, cols: int) -> PackedStringArray:
	var out := PackedStringArray()
	for par in text.split("\n"):
		var cur := ""
		for w in par.split(" "):
			if cur == "": cur = w
			elif (cur + " " + w).length() <= cols: cur += " " + w
			else:
				out.append(cur); cur = w
		out.append(cur)
	return out

func text_width(s: String, size: int = 8) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

# ---------------------------------------------------------------- input
func _setup_input() -> void:
	var keys := {
		"up": [KEY_UP, KEY_W], "down": [KEY_DOWN, KEY_S], "left": [KEY_LEFT, KEY_A], "right": [KEY_RIGHT, KEY_D],
		"a": [KEY_Z, KEY_ENTER, KEY_KP_ENTER], "b": [KEY_X, KEY_SHIFT, KEY_BACKSPACE, KEY_ESCAPE],
		"dance": [KEY_SPACE], "mute": [KEY_M], "loaf": [KEY_1, KEY_KP_1], "dance2": [KEY_2, KEY_KP_2], "shade": [KEY_3, KEY_KP_3], "lift": [KEY_4, KEY_KP_4], "sword": [KEY_5, KEY_KP_5], "murk": [KEY_6, KEY_KP_6], "knife": [KEY_7, KEY_KP_7], "stab": [KEY_8, KEY_KP_8], "mlift": [KEY_9, KEY_KP_9], "sing": [KEY_0, KEY_KP_0],
	}
	var pads := {"up": JOY_BUTTON_DPAD_UP, "down": JOY_BUTTON_DPAD_DOWN, "left": JOY_BUTTON_DPAD_LEFT,
		"right": JOY_BUTTON_DPAD_RIGHT, "a": JOY_BUTTON_A, "b": JOY_BUTTON_B, "dance": JOY_BUTTON_Y}
	for act in keys:
		if not InputMap.has_action(act): InputMap.add_action(act)
		for k in keys[act]:
			var e := InputEventKey.new(); e.physical_keycode = k; InputMap.action_add_event(act, e)
		if pads.has(act):
			var j := InputEventJoypadButton.new(); j.button_index = pads[act]; InputMap.action_add_event(act, j)
