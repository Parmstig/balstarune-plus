extends Node
## Tiny chiptune synth (autoload "Snd"): plays the game's own melodies and sound effects, generated live.

const RATE := 22050.0
const TRACKS := {
	"map": {"bpm": 112, "div": 2, "lead": [69,0,72,76,74,72,69,0,67,0,69,72,71,0,67,0,69,0,72,76,79,77,76,74,72,74,76,72,69,0,0,0], "bass": [45,52,43,50,41,48,40,47]},
	"town": {"bpm": 124, "div": 2, "lead": [72,0,76,79,77,76,74,72,74,0,77,81,79,77,76,74,72,76,79,84,83,79,77,76,74,72,71,74,72,0,0,0], "bass": [48,55,50,57,53,48,55,48]},
	"battle": {"bpm": 150, "div": 1, "drum": 1, "lead": [64,67,71,72,71,67,64,0,62,66,69,71,69,66,62,0,64,67,71,74,76,74,72,71,69,71,72,69,71,0,64,0],
		"bass": [40,52,40,52,40,52,40,52,38,50,38,50,38,50,38,50,36,48,36,48,36,48,36,48,35,47,35,47,35,47,35,47]},
	"mini": {"bpm": 160, "div": 1, "drum": 1, "lead": [62,65,69,0,67,65,62,0,60,64,67,0,65,64,60,0,62,65,69,72,74,72,69,67,65,67,69,65,62,0,0,0], "bass": [38,38,50,38,36,36,48,36,34,34,46,34,33,33,45,33]},
	"boss": {"bpm": 168, "div": 1, "drum": 1, "lead": [57,0,60,57,63,62,60,0,57,0,60,57,64,63,62,60,57,60,64,67,66,64,63,60,62,0,63,0,64,0,0,0], "bass": [33,33,45,33,33,45,33,45,32,32,44,32,32,44,32,44]},
	"title": {"bpm": 104, "div": 4, "wave": "triangle", "vol": 0.16, "lead": [67,0,71,74,76,0,74,71,72,0,71,69,67,0,0,0,67,0,71,74,79,0,78,76,74,0,72,71,72,0,0,0],
		"harm": [67,0,0,0,0,0,0,0,64,0,0,0,0,0,0,0,67,0,0,0,0,0,0,0,62,0,0,0,0,0,0,0], "bass": [43,40,36,38,43,40,38,36]},
	"station": {"bpm": 100, "div": 2, "wave": "square", "vol": 0.07, "lead": [74,0,71,74,76,74,71,0,69,0,71,74,71,0,0,0,74,0,76,78,79,78,76,74,76,74,71,69,71,0,0,0],
		"harm": [62,0,0,0,67,0,0,0,66,0,0,0,67,0,0,0,62,0,0,0,64,0,0,0,66,0,0,0,67,0,0,0], "bass": [43,50,47,50,45,52,43,50]},
	"woods": {"bpm": 92, "div": 4, "wave": "triangle", "vol": 0.15, "drum": "soft", "lead": [69,72,76,72,75,72,69,0,68,71,74,71,72,0,0,0,69,72,76,79,78,76,75,72,74,71,68,71,69,0,0,0], "bass": [45,45,44,44,43,43,42,44]},
	"beach": {"bpm": 132, "div": 2, "wave": "square", "vol": 0.08, "drum": "soft", "lead": [72,0,76,0,79,77,76,0,74,0,77,0,81,79,77,0,76,79,84,0,83,81,79,77,76,74,72,74,72,0,0,0], "bass": [48,55,52,55,53,60,57,60,55,62,59,62,48,55,52,55]},
	"tower": {"bpm": 110, "div": 4, "wave": "triangle", "vol": 0.14, "drum": "tick", "lead": [0,0,64,0,0,0,63,0,0,0,64,0,67,0,66,0,0,0,64,0,0,0,63,0,0,0,60,0,59,0,0,0], "bass": [40,40,40,40,39,39,40,40]},
	"chase": {"bpm": 172, "div": 1, "drum": 1, "vol": 0.09, "lead": [64,0,64,67,0,64,70,0,69,0,67,0,64,0,63,0,64,0,64,67,0,64,70,0,72,0,71,0,70,0,67,0], "bass": [40,40,52,40,40,52,40,52,43,43,55,43,42,42,54,42]},
	"suspense": {"bpm": 80, "div": 4, "wave": "sawtooth", "vol": 0.05, "drum": "heart", "lead": [0,0,0,0,57,0,0,0,0,0,0,0,58,0,0,0,0,0,0,0,57,0,0,0,0,0,0,0,56,0,0,0], "bass": [33,33,33,33,34,34,33,33]},
	"shop": {"bpm": 140, "div": 2, "wave": "square", "vol": 0.08, "lead": [76,79,84,79,81,79,76,0,74,77,81,77,79,0,0,0,76,79,84,86,88,86,84,81,79,81,79,77,76,0,0,0], "bass": [48,52,55,52,53,57,60,57,55,59,62,59,48,52,55,52]},
	"gameover": {"bpm": 70, "div": 4, "wave": "triangle", "vol": 0.16, "lead": [69,0,0,68,0,0,67,0,0,0,66,0,0,0,0,0,64,0,0,65,0,0,64,0,62,0,0,0,0,0,0,0], "bass": [45,44,43,42,40,41,38,38]},
	"cafe": {"bpm": 96, "div": 2, "wave": "triangle", "vol": 0.15, "drum": "soft", "lead": [76,0,74,72,74,0,76,79,77,0,76,74,72,0,0,0,74,0,72,71,72,0,74,76,72,0,71,69,67,0,0,0],
		"harm": [64,0,0,0,65,0,0,0,62,0,0,0,64,0,0,0,62,0,0,0,64,0,0,0,60,0,0,0,59,0,0,0], "bass": [48,45,41,43,48,45,43,43]},
	"sports": {"bpm": 138, "div": 2, "wave": "square", "vol": 0.08, "drum": 1, "lead": [67,0,72,0,76,0,72,0,74,76,77,0,76,0,72,0,67,0,72,0,76,0,79,0,77,76,74,0,72,0,0,0], "bass": [48,48,55,55,53,53,55,55]},
	"oldtown": {"bpm": 104, "div": 2, "wave": "triangle", "vol": 0.15, "lead": [69,72,76,0,74,72,71,0,72,76,79,0,77,76,74,0,76,74,72,0,71,72,74,0,72,71,69,0,0,0,0,0],
		"harm": [57,0,0,0,62,0,0,0,60,0,0,0,65,0,0,0,64,0,0,0,62,0,0,0,57,0,0,0,0,0,0,0], "bass": [45,50,48,53,52,50,45,45]},
	"mall": {"bpm": 120, "div": 2, "wave": "square", "vol": 0.07, "drum": "soft", "lead": [79,0,76,0,72,0,76,79,81,0,77,0,74,0,77,81,79,0,76,0,72,0,74,76,77,76,74,72,71,0,72,0], "bass": [48,52,53,55,48,52,55,48]},
	"void": {"bpm": 66, "div": 4, "wave": "triangle", "vol": 0.13, "drum": "heart", "lead": [69,0,0,0,68,0,0,0,64,0,0,0,0,0,0,0,69,0,0,0,71,0,0,0,72,0,0,0,0,0,0,0],
		"harm": [57,0,0,0,0,0,0,0,56,0,0,0,0,0,0,0,57,0,0,0,0,0,0,0,52,0,0,0,0,0,0,0], "bass": [33,33,32,32,33,33,28,28]},
	"end": {"bpm": 96, "div": 2, "lead": [72,76,79,0,77,76,74,0,72,74,76,79,81,0,79,0,77,76,74,72,74,76,72,0,71,72,74,0,72,0,0,0], "bass": [48,53,55,48,53,55,43,48]},
}

var muted := false
var player: AudioStreamPlayer
var pb: AudioStreamGeneratorPlayback
var voices: Array = []        # each: [freq, slide_to, start, length, wave, vol, is_music, phase]
var now := 0                  # samples generated so far
var tr: Dictionary = {}
var track_name = null
var step := 0
var next_step := 0
var music_gain := 1.0

func mf(n: float) -> float: return 440.0 * pow(2.0, (n - 69.0) / 12.0)

func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE; gen.buffer_length = 0.12
	player = AudioStreamPlayer.new(); player.stream = gen; player.volume_db = 0.0
	add_child(player); player.play()
	pb = player.get_stream_playback()

func toggle_mute() -> void:
	muted = not muted

func play(name) -> void:
	if track_name == name: return
	track_name = name
	tr = TRACKS.get(name, {}) if name != null else {}
	step = 0; next_step = now + int(RATE * 0.08); music_gain = 0.0
	for v in voices: if v[6]: v[3] = 0   # cut the old song

func tone(f: float, at: int, dur: float, wave: String, vol: float, slide: float = 0.0, music: bool = false) -> void:
	voices.append([f, slide, at, int(dur * RATE), wave, vol, music, 0.0])

func noise(at: int, dur: float, vol: float, music: bool = false) -> void:
	voices.append([0.0, 0.0, at, int(dur * RATE), "noise", vol, music, 0.0])

func _sequence(until: int) -> void:
	if tr.is_empty(): return
	var spb := int(RATE * 60.0 / tr.bpm / 2.0)
	while next_step < until:
		var T := next_step; var i := step
		var lead: Array = tr.lead; var n: int = lead[i % lead.size()]
		if n: tone(mf(n), T, spb * 0.9 / RATE, tr.get("wave", "square"), tr.get("vol", 0.10), 0.0, true)
		if tr.has("harm"):
			var hm: int = tr.harm[i % tr.harm.size()]
			if hm: tone(mf(hm + 12), T, spb * 4.0 / RATE, "sine", 0.09, 0.0, true)
		var div: int = tr.div
		if i % div == 0:
			var bass: Array = tr.bass; var b: int = bass[int(i / div) % bass.size()]
			if b: tone(mf(b), T, spb * div * 0.95 / RATE, "triangle", 0.32, 0.0, true)
		var drum = tr.get("drum", 0)
		if typeof(drum) == TYPE_INT and drum == 1:
			if i % 2 == 0: noise(T, 0.04, 0.22 if i % 8 == 4 else 0.07, true)
			if i % 8 == 0: tone(120, T, 0.12, "sine", 0.5, 40, true)
		elif drum is String:
			match drum:
				"soft":
					if i % 4 == 2: noise(T, 0.03, 0.05, true)
					if i % 16 == 0: tone(100, T, 0.1, "sine", 0.3, 50, true)
				"tick":
					if i % 2 == 0: tone(2400 if i % 4 == 0 else 1800, T, 0.02, "square", 0.04, 0.0, true)
				"heart":
					if i % 8 == 0 or i % 8 == 1: tone(62, T, 0.18, "sine", 0.7, 35, true)
		step += 1; next_step += spb

func _process(_dt: float) -> void:
	if pb == null: return
	var n := pb.get_frames_available()
	if n <= 0: return
	_sequence(now + n)
	var master := 0.0 if muted else 0.5   # louder: the old level was barely audible
	var buf := PackedVector2Array(); buf.resize(n)
	var last := 0.0
	for i in n:
		var s := 0.0
		var tnow := now + i
		for v in voices:
			var st: int = v[2]; var L: int = v[3]
			if tnow < st or tnow >= st + L: continue
			var k := float(tnow - st) / L
			var env: float = v[5] * pow(0.0001 / v[5], k) if v[5] > 0.0001 else 0.0
			var smp := 0.0
			if v[4] == "noise":
				var r := randf() * 2.0 - 1.0
				smp = (r - last) * 0.5; last = r
			else:
				var f: float = v[0]
				if v[1] > 0.0: f = v[0] * pow(v[1] / v[0], k)
				v[7] = fmod(v[7] + f / RATE, 1.0)
				var ph: float = v[7]
				match v[4]:
					"square": smp = 1.0 if ph < 0.5 else -1.0
					"triangle": smp = 4.0 * absf(ph - 0.5) - 1.0
					"sawtooth": smp = 2.0 * ph - 1.0
					_: smp = sin(ph * TAU)
			if v[6]: env *= music_gain
			s += smp * env
		if music_gain < 1.0: music_gain = minf(1.0, music_gain + 1.0 / (RATE * 0.5))
		var o := clampf(s * master, -1.0, 1.0)
		buf[i] = Vector2(o, o)
	pb.push_buffer(buf)
	now += n
	var keep := []
	for v in voices:
		if v[2] + v[3] > now: keep.append(v)
	voices = keep

func sfx(k: String) -> void:
	var t := now + 200
	match k:
		"blip": tone(660, t, 0.03, "square", 0.05)
		"move": tone(880, t, 0.04, "square", 0.06)
		"ok": tone(660, t, 0.05, "square", 0.08); tone(990, t + int(0.05 * RATE), 0.07, "square", 0.08)
		"back": tone(440, t, 0.06, "square", 0.07, 300)
		"hit": noise(t, 0.12, 0.35); tone(180, t, 0.15, "square", 0.12, 60)
		"hurt": tone(400, t, 0.25, "sawtooth", 0.12, 90)
		"heal":
			var i := 0
			for n in [72, 76, 79, 84]: tone(mf(n), t + int(i * 0.06 * RATE), 0.1, "triangle", 0.3); i += 1
		"spare":
			var i := 0
			for n in [84, 88, 91, 96]: tone(mf(n), t + int(i * 0.05 * RATE), 0.12, "square", 0.06); i += 1
		"enc": tone(220, t, 0.08, "square", 0.1); tone(440, t + int(0.08 * RATE), 0.08, "square", 0.1); tone(880, t + int(0.16 * RATE), 0.12, "square", 0.1)
		"warp": tone(200, t, 0.6, "sawtooth", 0.08, 1600)
		"coin": tone(mf(88), t, 0.05, "square", 0.07); tone(mf(93), t + int(0.05 * RATE), 0.12, "square", 0.07)
		"dance":
			var i := 0
			for n in [72, 76, 79, 76, 72, 79, 84]: tone(mf(n), t + int(i * 0.09 * RATE), 0.08, "square", 0.07); i += 1
		"win":
			var i := 0
			for n in [72, 72, 72, 76, 0, 72, 76, 79]:
				if n: tone(mf(n), t + int(i * 0.1 * RATE), 0.12, "square", 0.08)
				i += 1
		"bad": tone(180, t, 0.2, "square", 0.1, 120)
		"whistle": tone(2200, t, 0.12, "square", 0.06); tone(2400, t + int(0.12 * RATE), 0.45, "square", 0.06, 2300)

## Talking "voices": one little sound per few letters while text types out.
func voice(kind: String) -> void:
	var t := now + 150
	match kind:
		"shade":   # soft, low and breathy
			var f := randf_range(300.0, 360.0)
			tone(f, t, 0.07, "sine", 0.22, f * 0.85); tone(f * 2.0, t, 0.04, "triangle", 0.05)
		"murk":    # raspy, buzzy, a bit unhinged
			var f2 := randf_range(140.0, 200.0)
			tone(f2, t, 0.05, "sawtooth", 0.09, f2 * 1.3); noise(t, 0.03, 0.05)
		"cozmo":   # bright and bouncy
			var f3 := randf_range(680.0, 820.0)
			tone(f3, t, 0.035, "square", 0.05)
		"low":     # older NPCs / bosses
			tone(randf_range(220.0, 260.0), t, 0.04, "square", 0.05)
		"animal":
			tone(randf_range(900.0, 1300.0), t, 0.03, "triangle", 0.1, randf_range(700.0, 1500.0))
		_:
			tone(660, t, 0.03, "square", 0.05)
