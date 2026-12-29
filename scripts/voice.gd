extends Node
## Real spoken voices (autoload "Vox"), made with Piper text-to-speech (tools/piper, runs offline).
## Each line is synthesised once in the background and cached in user://voice/, then played with the
## speaker's own voice model, speed and pitch.

const PIPER_DIR := "res://tools/piper"

## speaker -> [model, length_scale (slower > 1), pitch_scale, volume_db]
const PROFILES := {
	"Cozmo": ["amy", 0.95, 1.12, 0.0],
	"Shade": ["amy", 1.2, 0.8, -1.0],
	"Murk": ["ryan", 0.9, 0.8, 0.0], "???": ["ryan", 0.9, 0.8, 0.0],
	"Neighbour Lotta": ["amy", 1.05, 0.95, 0.0], "Riddle Rut": ["amy", 1.1, 0.9, 0.0],
	"Conductor": ["ryan", 1.05, 0.95, 0.0], "Kiosk Kjell": ["ryan", 1.0, 1.05, 0.0], "Council Hans": ["ryan", 1.1, 0.9, 0.0],
	"Ice-Swim Ingvar": ["ryan", 0.95, 1.1, 0.0], "Jogger Janne": ["ryan", 0.85, 1.1, 0.0], "Postman Per": ["ryan", 1.0, 1.0, 0.0],
	"Professor Crow": ["ryan", 1.1, 1.15, 0.0], "Harold Hare": ["amy", 0.95, 1.3, 0.0], "Hedgehog Henrik": ["amy", 1.0, 1.35, 0.0],
	"Mini-Moose": ["ryan", 1.0, 1.3, 0.0], "Rex (a cat)": ["ryan", 0.95, 1.25, 0.0], "The Duck": ["amy", 1.0, 1.5, 0.0],
	"King Pendel": ["ryan", 1.15, 0.75, 0.0], "Roundabout No. 48": ["ryan", 1.0, 0.9, 0.0], "The Great Gull": ["ryan", 0.9, 1.3, 0.0],
	"Inspector Klipp": ["ryan", 0.9, 1.0, 0.0], "Waiter Wilma": ["amy", 1.0, 1.0, 0.0], "Coach Göran": ["ryan", 0.95, 0.9, 0.0],
	"Lifeguard Lena": ["amy", 0.95, 1.05, 0.0], "Usher Ulla": ["amy", 1.05, 0.95, 0.0], "Baker Bengt": ["ryan", 1.05, 1.0, 0.0],
	"Old Olle": ["ryan", 1.2, 0.85, 0.0], "Cashier Kim": ["amy", 1.0, 1.1, 0.0], "Trolley Tina": ["amy", 0.95, 1.15, 0.0],
	"The Ice Machine": ["ryan", 1.1, 0.7, 0.0],
}

var player: AudioStreamPlayer
var enabled := true
var bin := ""
var models := {}
var busy := {}          # key -> true while being synthesised
var want := ""          # the key we'd like to hear as soon as it's ready
var want_profile: Array = []
var lock := Mutex.new()

func _ready() -> void:
	player = AudioStreamPlayer.new(); add_child(player)
	bin = ProjectSettings.globalize_path(PIPER_DIR + "/bin/piper/piper")
	for m in ["amy", "ryan"]:
		models[m] = ProjectSettings.globalize_path(PIPER_DIR + "/en_US-%s-medium.onnx" % m)
	enabled = false   # real voices switched off: back to the little blips (set to the line below to turn them on again)
	# enabled = FileAccess.file_exists(bin) and FileAccess.file_exists(models.amy)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://voice"))

func has_voice(who) -> bool:
	return enabled and who != null and PROFILES.has(String(who))

## Turn game text into something nice to say out loud.
func clean(text: String) -> String:
	var s := text.replace("*", "").replace("(", "").replace(")", "").replace("~", "")
	s = s.replace("4:47", "four forty-seven").replace("4:48", "four forty-eight").replace(" kr", " kronor")
	s = s.replace("Bålsta", "Bolsta").replace("Kalmarsand", "Kalmar sand").replace("Bofinksvägen", "Boo-finks-vay-gen").replace("Mälaren", "Mailaren")
	return s.strip_edges()

func _key(who: String, text: String) -> String:
	var p: Array = PROFILES[who]
	return ("%s|%s|%s" % [p[0], p[1], clean(text)]).md5_text()

func _path(key: String) -> String:
	return ProjectSettings.globalize_path("user://voice/%s.wav" % key)

## Make sure a line exists on disk (in the background). Safe to call many times.
func prefetch(who, text: String) -> void:
	if not has_voice(who) or clean(text) == "": return
	var key := _key(who, text)
	if FileAccess.file_exists(_path(key)): return
	lock.lock()
	var already: bool = busy.has(key)
	if not already: busy[key] = true
	lock.unlock()
	if already: return
	var p: Array = PROFILES[String(who)]
	WorkerThreadPool.add_task(_synth.bind(key, clean(text), models[p[0]], float(p[1])))

func _synth(key: String, text: String, model: String, ls: float) -> void:
	var out := _path(key)
	var tmp := out + ".part"
	# the text goes through a file, so nothing in it is ever interpreted by the shell
	var txtf := out + ".txt"
	var f := FileAccess.open(txtf, FileAccess.WRITE)
	if f == null: return
	f.store_string(text); f.close()
	var q := func(x: String) -> String: return "'" + x.replace("'", "'\\''") + "'"
	var cmd: String = "%s --model %s --length_scale %s --output_file %s < %s 2>/dev/null" % [q.call(bin), q.call(model), str(ls), q.call(tmp), q.call(txtf)]
	OS.execute("sh", ["-c", cmd])
	DirAccess.remove_absolute(txtf)
	if FileAccess.file_exists(tmp): DirAccess.rename_absolute(tmp, out)
	lock.lock(); busy.erase(key); lock.unlock()
	call_deferred("_clip_ready", key)

func _clip_ready(key: String) -> void:
	if key == want: _play_file(key, want_profile)

func _play_file(key: String, p: Array) -> void:
	var st := AudioStreamWAV.load_from_file(_path(key))
	if st == null: return
	player.stop(); player.stream = st; player.pitch_scale = p[2]; player.volume_db = p[3] + (-80.0 if Snd.muted else 0.0)
	player.play()
	want = ""

## Say a line now (or as soon as it has been generated).
func speak(who, text: String) -> void:
	stop()
	if not has_voice(who) or clean(text) == "": return
	var key := _key(String(who), text)
	want = key; want_profile = PROFILES[String(who)]
	if FileAccess.file_exists(_path(key)): _play_file(key, want_profile)
	else: prefetch(who, text)

func stop() -> void:
	want = ""
	if player and player.playing: player.stop()

func speaking() -> bool:
	return player.playing
