class_name Battle
extends RefCounted
## Turn-based battles: ATTACK (timing bar), DO (make enemies happy), ITEMS, SPARE, then dodge a bullet pattern.

const BX := 100.0
const BY := 34.0
const BW := 120.0
const BH := 86.0
const POS := Vector2(34, 34)

var g        # the game node
var enemies = []
var boss = false
var boss_key = ""
var on_end: Callable
var turn = 0
var phase = "menu"
var cur = 0
var sub = 0
var list = null
var action = null
var pops = []
var bullets = []
var acc = {}
var star = Vector2.ZERO
var inv = 0.0
var flavor = ""
var note = null
var first = true
var slow = false
var bar = null
var msgs = []
var after: Callable
var typer = null
var dur = 5.0
var timer = 0.0
var mult = 1.0
var pat = ""
var speech = null
var wind = 0.0
var slash = null
var anim = null      # {kind, t}: Cozmo acting out a DO action

const ACT_ANIM := {"joke": "joke", "sing": "rage", "fika": "fika", "dance": "dance", "signs": "read", "school": "rage",
	"blink": "blink", "exit": "dance", "mimic": "scream", "shanty": "rage", "bun": "throw", "castle": "castle",
	"ticket": "read", "platform": "rage", "robot": "robot",
	"skate": "dance", "scratch": "rage", "polish": "fika", "cheer": "cheer", "hat": "rage", "day": "day",
	"law": "rage", "show": "robot", "bond": "day", "together": "cheer"}

func start(game, types: Array, opts: Dictionary) -> void:
	g = game; g.state = "battle"
	boss = opts.get("boss", false); boss_key = opts.get("boss_key", ""); on_end = opts.on_end
	for k in types:
		var d: Dictionary = Data.BOSSES[k.substr(5)] if k.begins_with("boss:") else Data.ENEMY[k]
		var e = {"k": k, "d": d, "hp": d.hp, "max": d.hp, "mercy": 0, "used": {}, "state": "ok", "shake": 0.0, "fade": 1.0, "boss": k.begins_with("boss:")}
		if e.boss:   # a boss that comes back (Inspector Klipp) gets tougher each time
			if opts.has("hp"): e.hp = int(opts.hp); e.max = e.hp
			for o in ["atk", "pats", "money"]: if opts.has(o): e[o] = opts[o]
		enemies.append(e)
	var n = enemies.size()
	for i in n:
		var e: Dictionary = enemies[i]
		if e.boss:
			e.w = e.d.size[0] * e.d.bs; e.h = e.d.size[1] * e.d.bs; e.x = 244 - e.w / 2; e.y = maxf(8, 78 - e.h / 2)
		else:
			var s: Dictionary = Art.enemies[e.k]
			e.w = s.w * 2; e.h = s.h * 2
			e.x = (236.0 if n == 1 else (250.0 if i else 214.0)) - e.w / 2; e.y = (70.0 if n == 1 else (96.0 if i else 44.0)) - e.h / 2
	if boss: flavor = enemies[0].d.first
	elif n > 1: flavor = "%s and %s appear!" % [enemies[0].d.name, enemies[1].d.name]
	else: flavor = "%s %s" % [enemies[0].d.name, U.pick(["appears!", "blocks the way!", "wants trouble!"])]
	if opts.has("first_strike"):   # Cozmo hit it with Shade on the map before the battle started
		var fe: Dictionary = enemies[0]; var dmg: int = opts.first_strike
		fe.hp = maxi(1, fe.hp - dmg); fe.shake = 0.4
		flavor = "Cozmo strikes first with Shade! %s takes %d damage." % [fe.d.name, dmg]
	Snd.play(enemies[0].d.music if boss else "battle")
	_begin_turn()

func active() -> Array:
	return enemies.filter(func(e): return e.state == "ok")

func _begin_turn() -> void:
	action = null; cur = 0; phase = "menu"; note = null

func _choose(act: Dictionary) -> void:
	action = act; Snd.sfx("ok"); _exec()

func _open_list(title: String, items: Array, on_pick: Callable) -> void:
	list = {"title": title, "items": items, "pick": on_pick}; sub = 0; phase = "list"; Snd.sfx("ok")

func _pick_target(title: String, cb: Callable) -> void:
	var en = active()
	if en.size() == 1: cb.call(en[0]); return
	var items = []
	for e in en: items.append({"label": e.d.name, "enemy": e})
	_open_list(title, items, func(it): cb.call(it.enemy))

func _count(n: String) -> int:
	return g.G.items.count(n)

func _menu_pick() -> void:
	if cur == 0 and g.G.flags.has("alone"):   # in the Void, Shade isn't there to be her sword
		note = U.pick(["Cozmo reaches for her sword. There's nothing there. Shade isn't here.", "No sword. No shadow. Only DO."]); Snd.sfx("back"); return
	if cur == 0: _pick_target("Attack who?", func(e): _choose({"kind": "fight", "target": e}))
	elif cur == 1:
		var be = null
		for e in active():
			if e.boss: be = e
		var acts = [{"label": "Check", "act": "check"}]
		for a in (be.d.acts if be else Data.HERO.acts): acts.append({"label": a[0], "act": a[1]})
		_open_list("Cozmo: do what?", acts, func(it): _pick_target("On who?", func(e): _choose({"kind": "act", "act": it.act, "target": e})))
	elif cur == 2:
		if g.G.items.is_empty(): note = "The bag is empty. Just crumbs."; Snd.sfx("back"); return
		var seen = {}; var items = []
		for n in g.G.items:
			if seen.has(n): continue
			seen[n] = true; items.append({"label": "%s x%d" % [n, _count(n)], "item": n})
		_open_list("Items", items, func(it): g.G.items.erase(it.item); _choose({"kind": "item", "item": it.item}))
	else: _pick_target("Spare who?", func(e): _choose({"kind": "spare", "target": e}))

func _pop(x: float, y: float, text: String, col: String) -> void:
	pops.append({"x": x, "y": y, "text": text, "col": col, "t": 0.0})

func _show(arr: Array, then: Callable) -> void:
	msgs = arr.duplicate(); after = then; typer = g.make_typer(msgs.pop_front(), 36); phase = "msg"

func _exec() -> void:
	if active().is_empty(): _win(); return
	var s = action; action = null
	if s == null: _start_dodge(); return
	var e = s.get("target", null)
	if e and e.state != "ok": e = active()[0]
	match s.kind:
		"fight": bar = {"p": 0.0, "e": e}; phase = "bar"
		"act":
			if s.act == "check": _show(["%s - %s" % [e.d.name.to_upper(), e.d.check]], _start_dodge); return
			var gain = 0; var m = []
			if e.boss:
				var r = _boss_act(e, s.act); gain = r.gain; m = r.msgs
				if r.get("bad", false): Snd.sfx("bad")
			else:
				var was: int = e.used.get(s.act, 0); e.used[s.act] = was + 1
				gain = maxi(5, roundi(e.d.likes[s.act] * (1.0 if was == 0 else 0.7)))
				m.append(U.pick(Data.ACT_TEXT[s.act]))
				if s.act == "sing": m.append("%s gets SO annoyed it forgets how to fight!" % e.d.short if gain >= 40 else ("%s is getting really annoyed." % e.d.short if gain >= 20 else "%s doesn't take the bait." % e.d.short))
				else: m.append("%s loves it!" % e.d.short if gain >= 40 else ("%s likes it." % e.d.short if gain >= 20 else "%s doesn't seem to care." % e.d.short))
			anim = {"kind": ACT_ANIM.get(s.act, "joke"), "t": 0.0}
			e.mercy = clampi(e.mercy + gain, 0, 100)
			if gain:
				_pop(e.x + e.w / 2, e.y, ("+" if gain > 0 else "") + str(gain) + "%", "#ffd23f" if gain > 0 else "#ff4d6d")
				if gain > 0: Snd.sfx("spare")
			if e.mercy >= 100: m.append("%s doesn't want to fight anymore. You can SPARE!" % e.d.name)
			_show(m, _start_dodge)
		"item":
			var it: Dictionary = Data.ITEMS[s.item]; Snd.sfx("heal")
			g.G.hp = mini(Data.HERO.max, g.G.hp + it.heal); _pop(POS.x + 10, POS.y, "+%d" % it.heal, "#8affc1")
			var m = ["Cozmo eats a %s. +%d HP!" % [s.item, it.heal]]
			if it.has("note"): m.append(it.note)
			_show(m, _start_dodge)
		"spare":
			if e.mercy >= 100:
				e.state = "spared"; g.G.spared += 1; Snd.sfx("spare")
				_show(["Cozmo spares %s." % e.d.name, e.d.spare], _after_spare)
			else:
				_show(["Cozmo tries to spare %s..." % e.d.name, "...but %s isn't ready to stop. (%d%%)" % [e.d.short, e.mercy]], _start_dodge)

func _after_spare() -> void:
	if active().is_empty(): _win()
	else: _start_dodge()

func _boss_act(e: Dictionary, id: String) -> Dictionary:
	var n: int = e.used.get(id, 0) + 1
	match boss_key:
		"rondell48":
			e.used[id] = n
			match id:
				"signs": return {"gain": 10 if n == 1 else 3, "msgs": ["Cozmo reads the signs out loud.", "\"Indicate first. Then exit.\" It's written in teeny tiny letters." if n == 1 else "They still say the same thing."]}
				"school": return {"gain": 15 if n == 1 else 5, "msgs": ["Cozmo says: \"Traffic lights are just better roundabouts, to be honest.\"", "Roundabout No. 48 spins so angrily it slows down to argue."]}
				"blink":
					if e.get("blink", false): return {"gain": 0, "msgs": ["Cozmo indicates again. The indicator was already on.", "The ticking sounds extra loud: click, clack."]}
					e.blink = true; return {"gain": 15, "msgs": ["Cozmo switches on the indicator. Click, clack.", "Roundabout No. 48 freezes. \"What... is that sound?\""]}
				"exit":
					if e.get("blink", false):
						e.blink = false; return {"gain": 45, "msgs": ["Cozmo takes the exit, perfectly timed after the indicator!", "Roundabout No. 48 has never seen anyone leave before. It is amazed!"]}
					return {"gain": -10, "bad": true, "msgs": ["Cozmo takes the exit without indicating.", "Roundabout No. 48 honks angrily. \"DANGEROUS DRIVING!\" (-10%)"]}
		"stormas":
			e.used[id] = n
			match id:
				"mimic": return {"gain": 20, "msgs": ["Cozmo screams: \"SKRAAAAA!\"", "The Great Gull goes completely quiet. Someone speaks its language!"]} if n == 1 else {"gain": 5, "msgs": ["Cozmo screams \"SKRAA\" again.", "It was funnier the first time."]}
				"shanty": return {"gain": 15 if n == 1 else 8, "msgs": ["Cozmo eats an ice cream right in front of the Great Gull. Very, very slowly.", "The Great Gull is so offended it forgets to attack. \"THE AUDACITY!\""]}
				"bun":
					e.fed = e.get("fed", 0) + 1; slow = true
					return {"gain": 15, "msgs": ["Cozmo throws a cinnamon bun far, far away!", "The Great Gull dives after it. Its next attack will be calmer." + (" It's starting to look full." if e.fed >= 2 else "")]}
				"castle":
					if e.get("fed", 0) >= 2: return {"gain": 30, "msgs": ["Cozmo builds a sandcastle with an ice cream cone for a tower.", "The Great Gull is too full to peck it apart. It just looks. \"...Nice.\""]}
					return {"gain": 0, "bad": true, "msgs": ["Cozmo builds a sandcastle.", "The Great Gull pecks it to bits instantly. It's too hungry. (Feed it first?)"]}
		"pendel":
			var is_first = not e.used.has(id); e.used[id] = 1
			var T = {"ticket": ["Cozmo draws a ticket for 4:48 in crayon and hands it over.", "King Pendel punches it. His hands tremble a little."],
				"platform": ["Cozmo says: \"Honestly, the replacement bus is nicer than your train.\"", "King Pendel splutters, then laughs despite himself. A few clocks tick forward."],
				"fika": ["Cozmo lays out cinnamon buns on a bench in the tower.", "King Pendel takes a bite. \"...That is good.\""],
				"robot": ["Cozmo teaches the robot dance, step by step.", "King Pendel tries it. He looks like a broken door. He smiles."]}
			var m: Array = T[id].duplicate() if is_first else [U.pick(["King Pendel smiles a little more.", "King Pendel pretends he doesn't like it. He likes it."])]
			var gain = 15 if is_first else 8
			if e.used.size() >= 4 and not e.get("combo", false):
				e.combo = true; gain += 25
				m.append("Cozmo has done every kind thing there is for King Pendel!"); m.append("King Pendel: \"No one has ever... done this much for me.\"")
			return {"gain": gain, "msgs": m}
		"ismaskin":
			e.used[id] = n
			match id:
				"skate":
					e.skated = true
					return {"gain": 15 if n == 1 else 5, "msgs": ["Cozmo skates a wobbly figure eight across the perfect ice.", "The Ice Machine gasps. \"SOMEONE IS... USING THE ICE?\"" if n == 1 else "Still wobbly. Still skating."]}
				"scratch": return {"gain": 15 if n == 1 else 5, "msgs": ["Cozmo says: \"Honestly, the ice at the other rink is smoother.\"", "The Ice Machine is so offended it stalls. VRRR... rr."]}
				"polish": return {"gain": 15 if n == 1 else 6, "msgs": ["Cozmo polishes the Ice Machine's paint with her sleeve.", "It purrs like a very large, very cold cat."]}
				"cheer":
					if e.get("skated", false):
						e.skated = false
						return {"gain": 45, "msgs": ["Cozmo cheers like a whole hockey crowd: \"ICE MACHINE! ICE MACHINE!\"", "Shade and Murk join in from the ground. The Ice Machine's headlights sparkle."]}
					return {"gain": 0, "bad": true, "msgs": ["Cozmo cheers at an empty rink.", "\"CHEERING FOR WHAT? NOBODY IS SKATING.\" (Skate first?)"]}
		"umbra":
			e.used[id] = n
			match id:
				"law": return {"gain": 15 if n == 1 else 5, "msgs": ["Cozmo says: \"Who even wrote the Shadow Law? You? Alone?\"", "Umbra goes still. \"...Yes. Nobody else has ever read it.\"" if n == 1 else "Umbra pretends it didn't hear."]}
				"show": return {"gain": 15 if n == 1 else 5, "msgs": ["Shade and Murk stand up beside Cozmo and refuse to lie down.", "Umbra stares. Shadows are supposed to lie down." if n == 1 else "Murk waves. Umbra does not wave back. Yet."]}
				"bond":
					e.bond = true
					return {"gain": 20 if n == 1 else 8, "msgs": ["Cozmo tells Umbra about the restaurant. And the cinema. And the time Murk drew a moustache on her face.", "Umbra's eyes flicker. \"...A moustache?\"" if n == 1 else "Shade adds the bit about the lift. Murk adds the bit about the ONE hand."]}
				"together":
					if e.get("bond", false):
						e.bond = false
						return {"gain": 45, "msgs": ["Cozmo holds out her hands. Shade takes one. Murk takes the other.", "Umbra has never seen a human hold a shadow's hand. Its eyes go very wide."]}
					return {"gain": 0, "bad": true, "msgs": ["Cozmo reaches for her shadows, but the dark pulls them apart.", "\"You are nothing to each other,\" says Umbra. (Tell it about you first?)"]}
		"klipp":
			e.used[id] = n
			match id:
				"ticket": return {"gain": 10 if n == 1 else 4, "msgs": ["Cozmo shows Klipp her old bus card.", "\"EXPIRED! In 2019!\" He punches it anyway. He looks a little happier." if n == 1 else "He punches another hole in it. It's mostly hole now."]}
				"hat": return {"gain": 15 if n == 1 else 5, "msgs": ["Cozmo says: \"Nice hat. Did King Pendel choose it for you?\"", "Klipp turns red. \"He DID, actually!\" He's so flustered he drops three tickets." if n == 1 else "Klipp straightens his hat. Again."]}
				"day":
					e.asked = true
					return {"gain": 20 if n == 1 else 8, "msgs": ["Cozmo asks: \"How's your day been, Klipp?\"", "Klipp freezes. \"...Long. It's been one very, very long day.\"" if n == 1 else "Klipp tells you all about his sore feet. You listen."]}
				"fika":
					if e.get("asked", false) and not e.get("fed", false):
						e.fed = true
						return {"gain": 30, "msgs": ["Cozmo hands Klipp a cinnamon bun.", "\"On duty I'm not allowed...\" He eats it in one bite. \"...Don't tell the king.\""]}
					return {"gain": 10 if n == 1 else 5, "msgs": ["Cozmo offers Klipp a bun.", "\"Bribing an official?!\" He stares at it longingly, though. (Maybe get to know him first?)" if not e.get("asked", false) else "He takes another bun. For later. For his feet."]}
	return {"gain": 0, "msgs": ["Nothing happens."]}

func _resolve_fight(p: float) -> void:
	var e: Dictionary = bar.e
	var q = 0.0 if p < 0 else clampf(1 - absf(p - 0.8) / 0.35, 0, 1)
	var dmg = 0 if p < 0 else roundi((Data.HERO.atk + (3 if g.G.flags.has("knife") else 0)) * (0.8 + q * 2.2) + randi_range(0, 3))
	var m = []
	if dmg == 0:
		m.append("Cozmo misses completely!"); _pop(e.x + e.w / 2, e.y, "MISS", "#a596cc")
	else:
		e.hp -= dmg; e.shake = 0.4; Snd.sfx("hit"); slash = {"x": e.x + e.w / 2, "y": e.y + e.h / 2, "t": 0.0}
		_pop(e.x + e.w / 2, e.y, str(dmg), "#ffd23f" if q > 0.9 else "#ffffff")
		var how = "slashes Shade and Murk's knife at" if g.G.flags.has("knife") else "swings Shade at"
		m.append("Cozmo %s %s! %d damage.%s" % [how, e.d.name, dmg, " PERFECT!" if q > 0.9 else ""])
		if e.hp <= 0:
			e.hp = 0; e.state = "dead"
			if not e.boss: g.G.killed += 1
			m.append(e.d.beaten if e.boss else "%s dissolves into tiny pixels." % e.d.name)
	phase = "wait"
	_show(m, func(): _win() if active().is_empty() else _start_dodge())

func _win() -> void:
	Snd.play(null); Snd.sfx("win")
	if g.G.hp <= 0: g.G.hp = ceili(Data.HERO.max * 0.25)
	var money = 0
	for e in enemies: money += e.get("money", e.d.money)
	g.G.money += money
	var all_spared = enemies.all(func(e): return e.state == "spared")
	var res = ("spared" if enemies[0].state == "spared" else "beaten") if boss else "win"
	var fin = func():
		phase = "done"; g.fade_to(func(): on_end.call(res), 1.5 if boss else 3.0)
	if boss_key == "pendel": fin.call(); return
	_show(["You won! And nobody got hurt." if all_spared else "You won!", "You got %d kr." % money], fin)

func _start_dodge() -> void:
	if active().is_empty(): _win(); return
	phase = "dodge"; dur = 6.5 if boss else 5.0; bullets = []; acc = {}; star = Vector2(BX + BW / 2, BY + BH / 2); inv = 0.6; wind = 0.0
	mult = 1.0 / sqrt(active().size())
	if slow: dur *= 0.6; mult *= 0.6; slow = false
	timer = dur
	if boss:
		var e: Dictionary = enemies[0]; var d: Dictionary = e.d
		var pats: Array = e.get("pats", d.pats)
		pat = pats[turn % pats.size()]
		if pat == "clock":
			bullets.append({"kind": "hand", "len": 46.0, "a": 0.0, "w": 1.4, "col": "#ffd23f"}); bullets.append({"kind": "hand", "len": 30.0, "a": PI, "w": -2.2, "col": "#ff4d6d"})
		speech = U.pick(d.talkSoft) if e.mercy >= 60 else d.talk[turn % d.talk.size()]
	else: speech = null

func _spawn(k: String, e: Dictionary, dt: float) -> void:
	acc[k] = acc.get(k, 0.0) + dt * mult
	var a: float = acc[k]; var atk: int = e.get("atk", e.d.atk)
	var push = func(o: Dictionary) -> void:
		o.t = 0.0; o.dmg = atk; bullets.append(o)
	match k:
		"swarm":
			if a > 0.3:
				acc[k] = 0.0; var L = randf() < 0.5
				push.call({"kind": "dot", "x": BX - 6 if L else BX + BW + 2, "by": randf_range(BY + 6, BY + BH - 10), "y": 0.0, "vx": (1 if L else -1) * randf_range(55, 80), "vy": 0.0, "w": 4, "h": 4, "ph": randf() * 6, "amp": randf_range(4, 10), "col": "#9ee7ff"})
		"tickets":
			if a > 0.5: acc[k] = 0.0; push.call({"kind": "ticket", "x": BX + BW + 2, "y": randf_range(BY + 3, BY + BH - 10), "vx": -randf_range(70, 110), "vy": 0.0, "w": 14, "h": 7})
		"feathers":
			if a > 0.26:
				acc[k] = 0.0; var x = randf_range(BX + 2, BX + BW - 6)
				push.call({"kind": "feather", "x": x, "bx": x, "y": BY - 10, "vx": 0.0, "vy": randf_range(50, 80), "sway": randf_range(8, 20), "ph": randf() * 6, "w": 3, "h": 8})
		"papers":
			if a > 0.45:
				acc[k] = 0.0; var L = randf() < 0.5
				push.call({"kind": "paper", "x": BX - 12 if L else BX + BW + 2, "y": BY - 8, "vx": (1 if L else -1) * randf_range(35, 55), "vy": randf_range(40, 60), "w": 10, "h": 8})
		"ring":
			if a > 1.5:
				acc[k] = 0.0; var gap = randi_range(0, 11); var rot = 0.9 if randf() < 0.5 else -0.9
				for i in 12:
					if i != gap and i != (gap + 1) % 12: push.call({"kind": "ring", "r": 72.0, "a0": i * PI / 6, "rot": rot, "w": 5, "h": 5, "x": -99.0, "y": -99.0, "col": "#ffffff"})
		"cars":
			if a > 0.42:
				acc[k] = 0.0; var lane = randi_range(0, 3); var dir = -1 if lane % 2 else 1
				push.call({"kind": "car", "x": BX - 16 if dir > 0 else BX + BW + 2, "y": BY + 5 + lane * 21, "vx": dir * randf_range(70, 100), "vy": 0.0, "w": 14, "h": 9, "col": U.pick(["#ff4d6d", "#6fe3ff", "#ffd23f", "#ff7ac4"])})
		"wind":
			wind = -38.0
			if a > 0.2: acc[k] = 0.0; push.call({"kind": "flake", "x": BX + BW + 4, "y": randf_range(BY + 2, BY + BH - 6), "vx": -randf_range(80, 120), "vy": randf_range(-10, 10), "w": 4, "h": 4, "col": "#eef3ff"})
		"dive":
			if a > 0.85:
				acc[k] = 0.0; var x = randf_range(BX, BX + BW); var y = BY - 10; var d = (star - Vector2(x, y)).normalized() * 115
				push.call({"kind": "gull", "x": x, "y": y, "vx": d.x, "vy": d.y, "w": 14, "h": 6})
		"icecream":
			if a > 0.2: acc[k] = 0.0; push.call({"kind": "cone", "x": randf_range(BX, BX + BW - 6), "y": BY - 14, "vx": 0.0, "vy": randf_range(65, 95), "w": 6, "h": 10, "col": U.pick(["#ff9ec7", "#fff3d6", "#8affc1"])})
		"train":
			if a > 1.05:
				acc[k] = 0.0; var gap = randi_range(0, 3)
				for r in 4:
					if r != gap: push.call({"kind": "wagon", "x": BX - 32, "y": BY + 1 + r * 21, "vx": 92.0, "vy": 0.0, "w": 28, "h": 19})
		"clock":
			if a > 0.7:
				acc[k] = 0.0; var L = randf() < 0.5
				push.call({"kind": "dot", "x": BX - 6 if L else BX + BW + 2, "by": randf_range(BY + 4, BY + BH - 8), "y": 0.0, "vx": (1 if L else -1) * 45.0, "vy": 0.0, "w": 4, "h": 4, "ph": 0.0, "amp": 0.0, "col": "#ffd23f"})
		"rain":
			if a > 0.15: acc[k] = 0.0; push.call({"kind": "ticketv", "x": randf_range(BX, BX + BW - 7), "y": BY - 14, "vx": randf_range(-15, 15), "vy": randf_range(70, 105), "w": 7, "h": 12})
		"stamp":   # a big rubber stamp: a shadow shows where it lands, then STAMP
			if a > 0.75:
				acc[k] = 0.0
				var cx = clampf(star.x + randf_range(-12, 12), BX + 8, BX + BW - 8); var cy = clampf(star.y + randf_range(-10, 10), BY + 8, BY + BH - 8)
				push.call({"kind": "stamp", "x": cx - 7, "y": cy - 7, "vx": 0.0, "vy": 0.0, "w": 14, "h": 14})
		"bounce":  # hockey pucks bouncing around the box
			if a > 0.9 and bullets.filter(func(b): return b.kind == "puck").size() < 4:
				acc[k] = 0.0; var ang = randf_range(0.3, 1.2) + (PI / 2 if randf() < 0.5 else 0.0)
				push.call({"kind": "puck", "x": BX + 2 if randf() < 0.5 else BX + BW - 10, "y": BY + 2, "vx": cos(ang) * 75, "vy": sin(ang) * 75, "w": 8, "h": 5, "life": 3.2})
		"carts":   # runaway shopping trolleys in lanes
			if a > 0.5:
				acc[k] = 0.0; var lane = randi_range(0, 3); var dir = -1 if lane % 2 else 1
				push.call({"kind": "cart", "x": BX - 16 if dir > 0 else BX + BW + 2, "y": BY + 5 + lane * 21, "vx": dir * randf_range(60, 90), "vy": 0.0, "w": 14, "h": 10})
		"popcorn": # kernels pop up from the bottom and fall back down
			if a > 0.22:
				acc[k] = 0.0
				push.call({"kind": "kernel", "x": randf_range(BX + 4, BX + BW - 8), "y": BY + BH - 5, "vx": randf_range(-25, 25), "vy": -randf_range(100, 140), "g": 150.0, "w": 4, "h": 4})
		"drift":   # dark orbs that slowly home in on you
			if a > 0.6:
				acc[k] = 0.0; var side = randi_range(0, 3)
				var p0 = [Vector2(BX - 6, randf_range(BY, BY + BH)), Vector2(BX + BW + 2, randf_range(BY, BY + BH)), Vector2(randf_range(BX, BX + BW), BY - 6), Vector2(randf_range(BX, BX + BW), BY + BH + 2)][side]
				push.call({"kind": "orb", "x": p0.x, "y": p0.y, "vx": 0.0, "vy": 0.0, "w": 5, "h": 5, "home": true, "life": 3.6})
		"slide":   # walls of ice slide across, with one gap
			if a > 1.0:
				acc[k] = 0.0; var gap = randi_range(0, 3)
				for r in 4:
					if r != gap: push.call({"kind": "icewall", "x": BX + BW + 2, "y": BY + 1 + r * 21, "vx": -78.0, "vy": 0.0, "w": 6, "h": 19})

func _hurt(dmg: int) -> void:
	var d = dmg + randi_range(0, 3)
	g.G.hp -= d; Snd.sfx("hurt"); g.shake = 0.25; inv = 0.8; _pop(POS.x + 10, POS.y + 4, "-%d" % d, "#ff4d6d")
	if g.G.hp <= 0:
		g.G.hp = 0
		if boss_key != "": g.G.flags.erase("b_" + boss_key)
		phase = "lost"; Snd.play(null)
		g.fade_to(func(): g.state = "gameover", 1.2)

func _update_dodge(dt: float) -> void:
	var dx = (1 if g.held.right else 0) - (1 if g.held.left else 0); var dy = (1 if g.held.down else 0) - (1 if g.held.up else 0)
	star.x = clampf(star.x + dx * 88 * dt + wind * dt, BX + 4, BX + BW - 4); star.y = clampf(star.y + dy * 88 * dt, BY + 4, BY + BH - 4)
	timer -= dt; inv -= dt
	for e in active(): _spawn(pat if e.boss else e.d.pattern, e, dt)
	var c = Vector2(BX + BW / 2, BY + BH / 2)
	for b in bullets:
		b.t += dt
		match b.kind:
			"hand": b.a += b.w * dt; continue
			"ring":
				b.r -= 28 * dt; var ang: float = b.a0 + b.t * b.rot
				b.x = c.x + cos(ang) * b.r - 2; b.y = c.y + sin(ang) * b.r - 2
				if b.r < 3: b.dead = true
				continue
		if b.kind == "stamp":
			if b.t > 0.95: b.dead = true
			continue
		if b.has("g"): b.vy += b.g * dt
		if b.has("home"):
			var want = (star - Vector2(b.x + 2.5, b.y + 2.5)).normalized() * 48.0
			b.vx = lerpf(b.vx, want.x, dt * 1.6); b.vy = lerpf(b.vy, want.y, dt * 1.6)
			if b.t > b.life: b.dead = true
		b.x += b.vx * dt; b.y += b.vy * dt
		if b.kind == "puck":
			if b.x < BX or b.x > BX + BW - b.w: b.vx = -b.vx; b.x = clampf(b.x, BX, BX + BW - b.w)
			if b.y < BY or b.y > BY + BH - b.h: b.vy = -b.vy; b.y = clampf(b.y, BY, BY + BH - b.h)
			if b.t > b.life: b.dead = true
		if b.kind == "kernel" and b.vy > 0 and b.y > BY + BH - 4: b.dead = true
		if b.kind == "dot" and b.has("by"): b.y = b.by + sin(b.t * 6 + b.ph) * b.amp
		if b.kind == "feather": b.x = b.bx + sin(b.t * 4 + b.ph) * b.sway
		if b.x < BX - 50 or b.x > BX + BW + 50 or b.y > BY + BH + 30: b.dead = true
	bullets = bullets.filter(func(b): return not b.get("dead", false))
	if inv <= 0:
		for b in bullets:
			var hit = false
			if b.kind == "stamp" and (b.t < 0.55 or b.t > 0.8): continue   # only hurts when it lands
			if b.kind == "hand":
				var ev = Vector2(cos(b.a), sin(b.a)) * b.len
				var u = clampf((star - c).dot(ev) / ev.length_squared(), 0, 1)
				hit = (c + ev * u).distance_to(star) < 3.5
			else:
				hit = b.x + b.w > BX and b.x < BX + BW and b.y + b.h > BY and star.x + 2 > b.x and star.x - 2 < b.x + b.w and star.y + 2 > b.y and star.y - 2 < b.y + b.h
			if hit: _hurt(b.get("dmg", 6)); break
	if phase == "dodge" and timer <= 0: _end_dodge()

func _end_dodge() -> void:
	bullets = []; turn += 1
	var en = active(); var ready = null
	for e in en:
		if e.mercy >= 100: ready = e
	if ready: flavor = "%s doesn't want to fight anymore. You can SPARE." % ready.d.name
	elif boss: flavor = _boss_flavor(enemies[0])
	else: flavor = U.pick(U.pick(en).d.flavor)
	first = false; _begin_turn()

func _boss_flavor(e: Dictionary) -> String:
	match boss_key:
		"rondell48": return "Cozmo's indicator is ticking. Click, clack, click." if e.get("blink", false) else U.pick(["The roundabout spins so fast it whooshes.", "It smells of brakes and tarmac.", "A sign says \"EXIT\". It points straight back into the roundabout."])
		"stormas": return "The Great Gull looks full and content." if e.get("fed", 0) >= 2 else U.pick(["The Great Gull stares at Cozmo's pocket.", "It's raining sprinkles. Nobody knows why.", "The Great Gull's tummy rumbles like thunder."])
		"pendel": return "The clocks tick but the hands never move." if e.mercy < 40 else ("King Pendel watches you curiously." if e.mercy < 80 else "King Pendel's moustache is trembling.")
		"ismaskin": return "The Ice Machine is waiting for someone to cheer." if e.get("skated", false) else U.pick(["The ice gleams. Nobody is skating on it.", "VRRRMMM. It does another lap of nothing.", "It smells of frost and diesel."])
		"umbra": return "Umbra is watching Shade and Murk very closely." if e.mercy >= 50 else U.pick(["The dark hums.", "Somewhere far away, a lost sock drifts past.", "Umbra's eyes glow like two cold moons."])
		"klipp": return "Klipp is chewing thoughtfully." if e.get("fed", false) else U.pick(["Klipp checks his watch. It says 4:47.", "Click-click goes the ticket punch.", "Klipp mutters: \"No ticket, no future...\"", "Klipp's feet look tired."])
	return ""

func update(dt: float) -> void:
	if not boss and phase != "lost" and phase != "done" and not active().is_empty():
		Snd.play("chase" if float(g.G.hp) / Data.HERO.max < 0.3 else "battle")
	if anim: anim.t += dt
	for p in pops: p.t += dt; p.y -= dt * 18
	pops = pops.filter(func(p): return p.t < 1.0)
	for e in enemies:
		e.shake = maxf(0, e.shake - dt)
		if e.state != "ok": e.fade = maxf(0, e.fade - dt * 1.5)
	if g.fade: return
	var pr: Dictionary = g.pressed
	match phase:
		"menu":
			if pr.left: cur = (cur + 3) % 4; Snd.sfx("move"); note = null
			if pr.right: cur = (cur + 1) % 4; Snd.sfx("move"); note = null
			if pr.a: _menu_pick()
		"list":
			var n: int = list.items.size()
			if pr.up: sub = (sub + n - 1) % n; Snd.sfx("move")
			if pr.down: sub = (sub + 1) % n; Snd.sfx("move")
			if pr.a: list.pick.call(list.items[sub])
			elif pr.b: phase = "menu"; Snd.sfx("back")
		"msg":
			g.tick_typer(typer, dt)
			if pr.a or pr.b:
				if not g.typer_done(typer): typer.n = typer.total
				elif not msgs.is_empty(): typer = g.make_typer(msgs.pop_front(), 36)
				else: phase = "wait"; anim = null; after.call()
		"bar":
			bar.p += dt / 0.9
			if pr.a: _resolve_fight(bar.p)
			elif bar.p > 1.08: _resolve_fight(-1)
		"dodge": _update_dodge(dt)

# ================================================================ drawing
func _panel(ci: CanvasItem, x: float, y: float, w: float, h: float, border) -> void:
	ci.draw_rect(Rect2(x, y, w, h), Color.BLACK); var c = U.c(border)
	ci.draw_rect(Rect2(x, y, w, 2), c); ci.draw_rect(Rect2(x, y + h - 2, w, 2), c); ci.draw_rect(Rect2(x, y, 2, h), c); ci.draw_rect(Rect2(x + w - 2, y, 2, h), c)

## Cozmo's sword is Shade: a curved shadow blade with a glowing purple edge, a fuller, a winged guard
## with a crescent, a wrapped grip, Shade's eyes at the base of the blade and wisps of shadow drifting off it.
func _sword(ci: CanvasItem, hx: float, hy: float, s: float) -> void:
	var t: float = g.t
	var glow = 0.55 + 0.45 * sin(t * 4)
	var sc = s / 2.0
	ci.draw_texture_rect(g.light_tex, Rect2(hx - 4 * s, hy - 16 * s, 20 * s, 20 * s), false, Color(0.66, 0.54, 1.0, 0.2 * glow))
	ci.draw_set_transform(Vector2(hx, hy), -PI / 4, Vector2(sc, sc))   # local space: +x runs along the blade
	var P = func(arr: Array) -> PackedVector2Array:
		var out = PackedVector2Array()
		for q in arr: out.append(Vector2(q[0], q[1]))
		return out
	var ink = Color("#0a0512"); var blade = Color("#160a26"); var blade2 = Color("#24123c"); var edge = Color(0.66, 0.54, 1.0, 0.6 + 0.4 * glow)
	# pommel + wrapped grip
	ci.draw_circle(Vector2(-9.5, 0), 2.6, ink); ci.draw_circle(Vector2(-9.5, 0), 1.9, Color("#3a1a6a")); ci.draw_circle(Vector2(-10, -0.5), 0.7, Color("#c8a8ff"))
	ci.draw_rect(Rect2(-8, -1.6, 7, 3.2), ink); ci.draw_rect(Rect2(-7.6, -1.2, 6.2, 2.4), Color("#2a1440"))
	for i in 4: ci.draw_line(Vector2(-7.2 + i * 1.6, -1.2), Vector2(-6.2 + i * 1.6, 1.2), Color("#4a2a78"), 0.6)
	# winged crossguard with a crescent
	ci.draw_colored_polygon(P.call([[-1.5, -1.6], [0.5, -2.2], [1.6, -7.5], [3.2, -8.2], [1.8, -2.0], [1.8, 2.0], [3.2, 8.2], [1.6, 7.5], [0.5, 2.2], [-1.5, 1.6]]), ink)
	ci.draw_colored_polygon(P.call([[-0.9, -1.2], [0.6, -1.7], [1.5, -6.5], [2.2, -6.8], [1.2, -1.6], [1.2, 1.6], [2.2, 6.8], [1.5, 6.5], [0.6, 1.7], [-0.9, 1.2]]), Color("#3a1a6a"))
	ci.draw_arc(Vector2(0.4, 0), 1.6, -PI / 2, PI / 2, 8, Color("#c8a8ff"), 0.5)
	# blade: slightly curved, tapering to a point
	var top = []; var bot = []
	var L = 28.0
	for i in 15:
		var u = i / 14.0; var x = 2 + u * L
		var curve = -sin(u * PI * 0.9) * 1.2
		var w = lerpf(2.6, 0.15, pow(u, 1.6))
		top.append([x, curve - w]); bot.append([x, curve + w])
	var outline = top.duplicate(); var rb = bot.duplicate(); rb.reverse(); outline.append_array(rb)
	var poly = P.call(outline)
	ci.draw_colored_polygon(poly, blade)
	var hi = []   # the lighter flat of the blade (upper half)
	for i in 15: hi.append([top[i][0], lerpf(top[i][1], bot[i][1], 0.45)])
	var hp = top.duplicate(); var hr = hi.duplicate(); hr.reverse(); hp.append_array(hr)
	ci.draw_colored_polygon(P.call(hp), blade2)
	var fuller = PackedVector2Array()   # the groove down the middle
	for i in range(1, 10): fuller.append(Vector2(top[i][0], lerpf(top[i][1], bot[i][1], 0.5)))
	ci.draw_polyline(fuller, ink, 0.6)
	var eline = PackedVector2Array()    # glowing cutting edge
	for q in bot: eline.append(Vector2(q[0], q[1]))
	ci.draw_polyline(eline, edge, 0.7)
	ci.draw_polyline(P.call(top), Color(0.35, 0.25, 0.55, 0.8), 0.4)
	# Shade's eyes at the base of the blade (they blink now and then)
	var blink = fmod(t, 4.0) > 3.85
	for ex in [5.0, 8.0]:
		if blink: ci.draw_line(Vector2(ex - 0.8, -0.3), Vector2(ex + 0.8, -0.3), Color("#c8a8ff"), 0.4)
		else:
			ci.draw_circle(Vector2(ex, -0.3), 0.85, Color("#3a1a6a")); ci.draw_circle(Vector2(ex, -0.3), 0.55, Color("#c8a8ff")); ci.draw_circle(Vector2(ex - 0.2, -0.5), 0.2, Color.WHITE)
	# runes shimmering along the blade
	for i in 3:
		var rx = 13 + i * 4.5; var ra = 0.35 + 0.35 * sin(t * 3 + i * 1.7)
		ci.draw_line(Vector2(rx, -0.8), Vector2(rx + 1.2, -0.2), Color(0.78, 0.66, 1.0, ra), 0.35); ci.draw_line(Vector2(rx + 1.2, -0.2), Vector2(rx + 0.4, 0.5), Color(0.78, 0.66, 1.0, ra), 0.35)
	# tip sparkle
	var tip = Vector2(2 + L, top[14][1])
	ci.draw_line(tip + Vector2(-2.5 * glow, 0), tip + Vector2(2.5 * glow, 0), Color(0.85, 0.75, 1.0, glow), 0.5)
	ci.draw_line(tip + Vector2(0, -2.5 * glow), tip + Vector2(0, 2.5 * glow), Color(0.85, 0.75, 1.0, glow), 0.5)
	# wisps of shadow drifting off the back of the blade
	for i in 4:
		var ph = fmod(t * 0.6 + i * 0.25, 1.0)
		ci.draw_circle(Vector2(8 + i * 5 - ph * 3, -3 - ph * 6), 0.9 * (1.0 - ph) + 0.2, Color(0.23, 0.1, 0.42, 1.0 - ph))
	ci.draw_set_transform(Vector2.ZERO)

## Murk's knife: a short curved shadow blade with an ember-orange edge, a jagged spine and Murk's squinting eyes on the hilt.
func _knife(ci: CanvasItem, hx: float, hy: float, s: float) -> void:
	var t: float = g.t
	var glow = 0.55 + 0.45 * sin(t * 5.0 + 1.0)
	var sc = s / 2.0
	ci.draw_texture_rect(g.light_tex, Rect2(hx - 14 * s, hy - 14 * s, 16 * s, 16 * s), false, Color(1.0, 0.5, 0.2, 0.18 * glow))
	ci.draw_set_transform(Vector2(hx, hy), -PI * 3.0 / 4.0, Vector2(sc, sc))   # +x runs along the blade, up and to the left
	var P = func(arr: Array) -> PackedVector2Array:
		var out = PackedVector2Array()
		for q in arr: out.append(Vector2(q[0], q[1]))
		return out
	var ink = Color("#0a0512"); var blade = Color("#1a0c14"); var edge = Color(1.0, 0.55, 0.22, 0.6 + 0.4 * glow)
	ci.draw_rect(Rect2(-6, -1.4, 5, 2.8), ink); ci.draw_rect(Rect2(-5.6, -1.0, 4.2, 2.0), Color("#3a1a10"))      # grip
	for i in 3: ci.draw_line(Vector2(-5.2 + i * 1.4, -1.0), Vector2(-4.4 + i * 1.4, 1.0), Color("#6a2a14"), 0.5)
	ci.draw_circle(Vector2(-6.8, 0), 1.6, ink); ci.draw_circle(Vector2(-6.8, 0), 1.0, Color("#ff8a3a"))           # pommel ember
	ci.draw_colored_polygon(P.call([[-1.2, -3.6], [0.6, -3.0], [0.6, 3.0], [-1.2, 3.6], [-0.2, 0]]), ink)          # jagged guard
	var top = []; var bot = []
	for i in 11:   # short curved blade
		var u = i / 10.0; var x = 1 + u * 15.0
		var curve = sin(u * PI * 0.8) * 1.8
		var w = lerpf(2.2, 0.1, pow(u, 1.3))
		top.append([x, curve - w]); bot.append([x, curve + w])
	var outline = top.duplicate(); var rb = bot.duplicate(); rb.reverse(); outline.append_array(rb)
	ci.draw_colored_polygon(P.call(outline), blade)
	for i in range(1, 9, 2):   # serrated spine
		ci.draw_colored_polygon(P.call([top[i], [top[i][0] + 0.8, top[i][1] - 1.0], top[i + 1]]), ink)
	var eline = PackedVector2Array()
	for q in bot: eline.append(Vector2(q[0], q[1]))
	ci.draw_polyline(eline, edge, 0.7)
	for ex in [-4.6, -2.8]:   # Murk's squinting eyes on the hilt
		ci.draw_colored_polygon(P.call([[ex - 0.7, -0.2], [ex + 0.7, -0.6], [ex + 0.6, 0.3], [ex - 0.6, 0.4]]), Color("#ff8a3a"))
	for i in 3:   # embers drifting off
		var ph = fmod(t * 0.8 + i * 0.33, 1.0)
		ci.draw_circle(Vector2(5 + i * 4 - ph * 2, -2 - ph * 6), 0.5 * (1.0 - ph) + 0.15, Color(1.0, 0.55, 0.2, 1.0 - ph))
	ci.draw_set_transform(Vector2.ZERO)

func _bullet(ci: CanvasItem, b: Dictionary) -> void:
	var x = roundf(b.x); var y = roundf(b.y)
	var R = func(col: String, a: float, bb: float, w: float, h: float) -> void: ci.draw_rect(Rect2(x + a, y + bb, w, h), U.c(col))
	match b.kind:
		"dot", "ring", "flake":
			R.call(b.col, 0, 0, b.w, b.h); R.call("#3a2a63", 1, 1, b.w - 2, b.h - 2)
			if b.kind == "flake": R.call(b.col, 1, -1, 2, 6); R.call(b.col, -1, 1, 6, 2)
		"ticket": R.call("#fff2a8", 0, 0, 14, 7); R.call("#ff4d6d", 3, 0, 2, 7); R.call("#c9b860", 7, 3, 5, 1)
		"ticketv": R.call("#fff2a8", 0, 0, 7, 12); R.call("#ff4d6d", 0, 3, 7, 2)
		"feather": R.call("#ffffff", 0, 0, 3, 7); R.call("#9a96b8", 1, 2, 1, 6)
		"paper": R.call("#e8e4f0", 0, 0, 10, 8); R.call("#6b6b80", 2, 2, 6, 1); R.call("#6b6b80", 2, 4, 6, 1); R.call("#6b6b80", 2, 6, 4, 1)
		"car": R.call(b.col, 0, 2, 14, 5); R.call(b.col, 3, 0, 8, 3); R.call("#9fe0ff", 4, 1, 2, 2); R.call("#9fe0ff", 8, 1, 2, 2); R.call("#1b1430", 2, 7, 3, 2); R.call("#1b1430", 9, 7, 3, 2)
		"gull": R.call("#ffffff", 4, 1, 6, 4); R.call("#9a96b8", 0, 0, 4, 2); R.call("#9a96b8", 10, 0, 4, 2); R.call("#ffb020", 10 if b.vx > 0 else 2, 3, 2, 1)
		"cone": R.call(b.col, 0, 0, 6, 4); R.call("#c48a52", 1, 4, 4, 3); R.call("#c48a52", 2, 7, 2, 3)
		"wagon": R.call("#d64545", 0, 0, 28, 17); R.call("#ffe9a8", 3, 3, 5, 5); R.call("#ffe9a8", 11, 3, 5, 5); R.call("#ffe9a8", 19, 3, 5, 5); R.call("#2a2233", 3, 16, 5, 3); R.call("#2a2233", 20, 16, 5, 3); R.call("#ffffff", 0, 11, 28, 1)
		"hand": g._line_pix(ci, BX + BW / 2, BY + BH / 2, b.a, b.len, 3, U.c(b.col))
		"stamp":
			if b.t < 0.55:   # the warning: a flickering outline where it will land
				var al = 0.3 + 0.4 * absf(sin(b.t * 20))
				ci.draw_rect(Rect2(x, y, 14, 14), Color(1, 0.3, 0.4, al), false, 1.0)
				var drop = (1.0 - b.t / 0.55) * 30
				R.call("#5a2a5a", 3, -drop - 6, 8, 5); R.call("#3a1a10", 5, -drop - 12, 4, 6)
			else:
				R.call("#d64545", 0, 0, 14, 14); R.call("#ff4d6d", 1, 1, 12, 2); R.call("#5a2a5a", 3, -6, 8, 6); R.call("#3a1a10", 5, -12, 4, 6)
				g.txt("4:47", x + 7, y + 4, "#fff2a8", 6, "center", ci)
		"puck": R.call("#c9c6d6", 0, 0, 8, 5); R.call("#6b6080", 1, 3, 6, 2); R.call("#ffffff", 1, 1, 6, 1); R.call("#ff4d6d", 3, 3, 2, 1)
		"cart":
			R.call("#c9c6d6", 0, 0, 14, 6); R.call("#6b6080", 2, 2, 10, 1); R.call("#ff4d6d", 1, 0, 2, 1); R.call("#1b1430", 1, 7, 3, 3); R.call("#1b1430", 10, 7, 3, 3)
			R.call("#9a96b8", 12 if b.vx < 0 else 0, -3, 2, 4)
		"kernel": R.call("#fff3d6", 0, 0, 4, 4); R.call("#ffd23f", 1, 1, 2, 2)
		"orb": R.call("#6fe3ff", 0, 0, 5, 5); R.call("#1b1430", 1, 1, 3, 3); R.call("#6fe3ff", 2, 2, 1, 1)
		"icewall": R.call("#bfefff", 0, 0, 6, 19); R.call("#eef3ff", 1, 1, 2, 17); R.call("#6fe3ff", 4, 0, 1, 19)

func draw(ci: CanvasItem) -> void:
	var t: float = g.t
	var bg: Array = enemies[0].d.bg if boss else ["#0b0618", "#1f1640"]
	for k in 15: ci.draw_rect(Rect2(0, k * 10, 320, 10), U.shade(bg[0], -0.3).lerp(U.shade(bg[1], 0.05), k / 14.0))
	ci.draw_rect(Rect2(0, 150, 320, 90), U.shade(bg[1], 0.05))
	var off = fmod(t * 10, 20.0); var gc = U.c(bg[1])
	var x = -20 + off
	while x < 320: ci.draw_rect(Rect2(x, 0, 0.5, 142), gc); x += 20
	var y = off
	while y < 142: ci.draw_rect(Rect2(0, y, 320, 0.5), gc); y += 20
	ci.draw_texture_rect(g.light_tex, Rect2(150, -10, 180, 180), false, Color(0.7, 0.47, 1, 0.18))
	ci.draw_texture_rect(g.light_tex, Rect2(-30, 0, 160, 160), false, Color(1, 0.82, 0.47, 0.12))
	# Cozmo
	var bob = roundf(sin(t * 3))
	var hs: Dictionary = Art.loaf.spr if g.G.get("loaf", false) else Art.cozmo.battle
	g.shadow_at(POS.x + 14, POS.y + 58, 26)
	for e in enemies:
		if e.state == "ok": g.shadow_at(e.x + e.w / 2, e.y + e.h + 2, maxf(20, e.w * 0.9))
	var act = phase == "menu" or phase == "list"
	var hx = POS.x + (6 if act else 0); var hy: float = POS.y + bob - (hs.h - 29) * 2
	if g.G.get("loaf", false):
		var lh: Dictionary = Art.loaf.happy if anim else Art.loaf.spr
		var hop = -absf(sin(t * (12.0 if anim else 3.0))) * (8.0 if anim else 2.0)
		g.blit(lh, POS.x + 6, POS.y + 18 + hop, 2, 1.0, ci)
		if not g.G.flags.has("alone"): _sword(ci, POS.x + 44, POS.y + 46 + hop, 2)
		if g.G.flags.has("knife") and not g.G.flags.has("alone"): _knife(ci, POS.x + 4, POS.y + 46 + hop, 2)
	elif anim: _draw_act(ci, POS.x, POS.y)
	else:
		g.blit(hs, hx, hy, 2, 1.0, ci)
		if not g.G.flags.has("alone"): _sword(ci, hx + 25, hy + 31, 2)
		if g.G.flags.has("knife") and not g.G.flags.has("alone"): _knife(ci, hx + 2, hy + 33, 2)
	if act:
		var c = U.c(Data.HERO.col); var ax = POS.x + 38
		ci.draw_rect(Rect2(ax, POS.y + 22, 2, 8), c); ci.draw_rect(Rect2(ax + 2, POS.y + 24, 2, 4), c); ci.draw_rect(Rect2(ax + 4, POS.y + 25, 1, 2), c)
	# enemies
	for e in enemies:
		var sx = roundf(sin(e.shake * 80) * 3) if e.shake > 0 else 0.0
		var a: float = 1.0 if e.state == "ok" else e.fade
		if a <= 0: continue
		if e.boss: g.draw_boss(boss_key, e.x + sx, e.y, e.d.bs, a, ci)
		else: g.blit(Art.enemies[e.k], e.x + sx, e.y + roundf(sin(t * 3 + e.x) * 2), 2, a * 0.6 if e.state == "spared" else a, ci)
		if e.state == "dead":
			for i in 10: ci.draw_rect(Rect2(e.x + (i * 37) % int(e.w), e.y + e.h * (1 - e.fade) - (i * 13) % 20, 2, 2), Color.WHITE)
	if phase == "dodge":
		_panel(ci, BX - 2, BY - 2, BW + 4, BH + 4, "#ffffff")
		for b in bullets:
			if b.kind == "hand" or (b.x > BX - 30 and b.x < BX + BW + 30): _bullet(ci, b)
		if not (inv > 0 and int(t * 20) % 2):
			var Y = U.c("#ffd23f")
			ci.draw_rect(Rect2(star.x - 1, star.y - 4, 2, 8), Y); ci.draw_rect(Rect2(star.x - 4, star.y - 1, 8, 2), Y); ci.draw_rect(Rect2(star.x - 2, star.y - 2, 4, 4), Y)
			ci.draw_rect(Rect2(star.x - 1, star.y - 1, 1, 1), U.c("#fff7c2"))
		var tw = roundf(BW * clampf(timer / dur, 0, 1))
		ci.draw_rect(Rect2(BX, BY + BH + 4, BW, 2), U.c("#3a2a63")); ci.draw_rect(Rect2(BX, BY + BH + 4, tw, 2), U.c("#ffd23f"))
	if slash:
		slash.t += 1.0 / 60.0
		if slash.t > 0.5: slash = null
		else:
			var k = clampf(slash.t / 0.25, 0, 1); var a = clampf(1 - (slash.t - 0.25) * 4, 0, 1)
			for i in range(-12, roundi(-12 + 24 * k) + 1):
				var c = U.c("#e8dcff" if absi(i) < 4 else "#8a6ad8"); c.a = a   # purple shadow slash
				ci.draw_rect(Rect2(slash.x + i * 2, slash.y - i * 2, 3, 3), c)
	for p in pops:
		var c = U.c(p.col); c.a = clampf(1.4 - p.t * 1.4, 0, 1)
		g.txt(p.text, p.x + 1, p.y + 1, Color(0, 0, 0, c.a), 8, "center", ci); g.txt(p.text, p.x, p.y, c, 8, "center", ci)
	# status panel
	var px = 4.0; var py = 146.0
	_panel(ci, px, py, 75, 24, Data.HERO.col if act else "#3a2a63")
	g.txt("Cozmo", px + 5, py + 5, Data.HERO.col, 8, "left", ci); g.txt(str(g.G.hp), px + 71, py + 5, "#ffffff", 8, "right", ci)
	ci.draw_rect(Rect2(px + 5, py + 15, 65, 4), U.c("#3a1020")); ci.draw_rect(Rect2(px + 5, py + 15, roundf(65.0 * g.G.hp / Data.HERO.max), 4), U.c(Data.HERO.col))
	_panel(ci, 4, 174, 312, 62, "#ffffff")
	match phase:
		"menu":
			var i = 0
			for l in U.wrap(note if note else flavor, 36):
				if i < 3: g.txt(l, 14, 182 + i * 12, "#a596cc" if note else "#ffffff", 8, "left", ci)
				i += 1
			var opts = ["ATTACK", "DO", "ITEMS", "SPARE"]
			var ready = false
			for e in active(): if e.mercy >= 100: ready = true
			for j in 4:
				var ox = 14 + j * 76; var oy = 222.0; var o: String = opts[j]
				if cur == j:
					ci.draw_rect(Rect2(ox - 2, oy - 3, o.length() * 8 + 14, 13), U.c(Data.HERO.col)); g.txt(o, ox + 10, oy, "#000000", 8, "left", ci); ci.draw_rect(Rect2(ox + 1, oy, 4, 7), Color.BLACK)
				else: g.txt(o, ox + 10, oy, "#fff2a8" if (j == 3 and ready) else ("#4a3f63" if (j == 0 and g.G.flags.has("alone")) else "#a596cc"), 8, "left", ci)
		"list":
			g.txt(list.title, 14, 182, "#a596cc", 8, "left", ci)
			var n: int = list.items.size(); var st = maxi(0, mini(sub - 2, n - 3))
			if st > 0: g.txt("^", 300, 184, "#a596cc", 8, "left", ci)
			if st + 3 < n: g.txt("v", 300, 220, "#a596cc", 8, "left", ci)
			for j in mini(3, n - st):
				var i = st + j; var it: Dictionary = list.items[i]; var yy = 196.0 + j * 12; var sel = sub == i
				var col = "#ffd23f" if sel else "#ffffff"
				var en = it.get("enemy", null)
				if en and en.mercy >= 100: col = "#ffd23f"
				g.txt(("> " if sel else "  ") + it.label, 14, yy, col, 8, "left", ci)
				if en:
					ci.draw_rect(Rect2(200, yy + 1, 50, 5), U.c("#3a1020")); ci.draw_rect(Rect2(200, yy + 1, roundf(50.0 * en.hp / en.max), 5), U.c("#8affc1"))
					g.txt("%d%%" % en.mercy, 304, yy, "#ffd23f", 8, "right", ci)
		"msg": g.draw_typer(typer, 14, 184, "#ffffff", 12, ci)
		"bar":
			g.txt("Cozmo: press Z at the right moment!", 14, 182, Data.HERO.col, 8, "left", ci)
			var x0 = 24.0; var w = 272.0; var yb = 204.0
			ci.draw_rect(Rect2(x0, yb, w, 16), U.c("#1f1640")); ci.draw_rect(Rect2(x0 + w * 0.62, yb, w * 0.36, 16), U.c("#3a2a63")); ci.draw_rect(Rect2(x0 + w * 0.8 - 3, yb, 6, 16), U.c("#ffd23f"))
			ci.draw_rect(Rect2(roundf(x0 + w * clampf(bar.p, 0, 1)) - 1, yb - 3, 3, 22), Color.WHITE)
		"dodge":
			if speech:
				g.txt(enemies[0].d.name + ":", 14, 184, "#ffd23f", 8, "left", ci)
				var i = 0
				for l in U.wrap("\"" + speech + "\"", 36): g.txt(l, 14, 200 + i * 12, "#ffffff", 8, "left", ci); i += 1
			else: g.txt("Dodge with the arrow keys!" if (first and turn == 0) else "Look out!", 160, 200, "#a596cc", 8, "center", ci)

# ================================================================ DO animations
func _spr_at(ci: CanvasItem, sp: Dictionary, cx: float, cy: float, rot: float = 0.0, sx: float = 2.0, sy: float = 2.0) -> void:
	## draws a sprite centred on (cx, cy), rotated and scaled
	ci.draw_set_transform(Vector2(cx, cy), rot, Vector2(sx, sy))
	ci.draw_texture_rect(sp.tex, Rect2(-sp.w / 2, -sp.h / 2, sp.w, sp.h), false)
	ci.draw_set_transform(Vector2.ZERO)

func _bubble(ci: CanvasItem, x: float, y: float, text: String, col: String = "#1b1430") -> void:
	var w: float = U.text_width(text) + 10
	ci.draw_rect(Rect2(x - w / 2, y, w, 14), Color.WHITE); ci.draw_rect(Rect2(x - 2, y + 14, 4, 3), Color.WHITE)
	g.txt(text, x, y + 3, col, 8, "center", ci)

func _draw_act(ci: CanvasItem, x0: float, y0: float) -> void:
	var c: Dictionary = Art.cozmo; var k: float = anim.t; var t: float = g.t
	var cx = x0 + 28.0; var cy = y0 + 30.0          # centre of Cozmo's battle sprite (drawn at 2x)
	var R = func(col: String, x: float, y: float, w: float, h: float, a: float = 1.0) -> void:
		var cc = U.c(col); cc.a = a; ci.draw_rect(Rect2(x, y, w, h), cc)
	match anim.kind:
		"dance":   # breakdance: toprock, windmill, headspin, freeze
			var ph = fmod(k, 3.2)
			if ph < 0.7:
				var beat = int(ph * 8)
				_spr_at(ci, c.danceL if beat % 2 else c.danceR, cx, cy - (3 if beat % 2 else 0))
			elif ph < 1.7:
				var a = (ph - 0.7) * TAU * 2.0
				_spr_at(ci, c.battle_happy, cx, cy + 14, a, 2, 2)
				for i in 3:   # speed lines
					var aa = a - 0.4 - i * 0.25
					ci.draw_line(Vector2(cx, cy + 14) + Vector2(cos(aa), sin(aa)) * 22, Vector2(cx, cy + 14) + Vector2(cos(aa), sin(aa)) * 30, Color(1, 1, 1, 0.5 - i * 0.15), 1.0)
			elif ph < 2.6:
				_spr_at(ci, c.battle_happy, cx, cy + 4, PI, 2.0 * cos(k * 22.0), 2)   # upside down, spinning on her head
				for i in 6:
					var aa = k * 9 + i * TAU / 6
					R.call("#ffffff", cx + cos(aa) * 18, cy + 30 + sin(aa) * 3, 2, 1, 0.7)
			else:
				_spr_at(ci, c.battle_smug, cx + 4, cy + 10, deg_to_rad(100), 2, 2)     # freeze!
				g.txt("FREEZE!", cx + 4, cy - 30, "#ffd23f", 8, "center", ci)
		"robot":
			var beat = int(k * 4)
			_spr_at(ci, c.danceL if beat % 2 else c.danceR, cx, cy, 0.18 if beat % 2 else -0.18)
			if beat % 4 < 2: _bubble(ci, cx, cy - 46, "beep" if beat % 2 else "boop")
		"joke":
			R.call("#2a2233", cx + 20, cy - 4, 1.5, 34); R.call("#2a2233", cx + 15, cy + 30, 12, 2)   # mic stand
			ci.draw_circle(Vector2(cx + 20.75, cy - 6), 3.2, U.c("#5a5868")); ci.draw_circle(Vector2(cx + 20, cy - 7), 1.2, U.c("#9a98a8"))
			_spr_at(ci, c.battle_happy, cx, cy - absf(sin(k * 10)) * 2)
			for i in 3:
				var ph = fmod(k + i * 0.33, 1.0)
				g.txt("HA" if i % 2 else "HA!", cx - 14 + i * 14, cy - 34 - ph * 16, Color(1, 0.82, 0.25, 1.0 - ph), 8, "center", ci)
		"rage":
			_spr_at(ci, c.battle_smug, cx, cy, sin(k * 2.5) * 0.06)
			R.call("#d64545", cx + 16, cy + 2, 9, 12); R.call("#ffd23f", cx + 16, cy + 5, 9, 3); R.call("#ffffff", cx + 18, cy, 5, 2)   # crisps
			if fmod(k, 0.6) < 0.25: g.txt("crunch", cx + 30, cy - 4, "#ffd23f", 6, "center", ci)
			_bubble(ci, cx, cy - 48, "mid." if k > 0.8 else "...")
		"fika":
			_spr_at(ci, c.idle, cx - 6, cy)
			R.call("#7a4a2a", cx + 8, cy + 18, 30, 4); R.call("#9c6438", cx + 8, cy + 18, 30, 1); R.call("#5a3620", cx + 11, cy + 22, 2, 12); R.call("#5a3620", cx + 33, cy + 22, 2, 12)
			R.call("#ffffff", cx + 12, cy + 11, 7, 7); R.call("#7a4a2a", cx + 13, cy + 12, 5, 2); R.call("#ffffff", cx + 19, cy + 13, 2, 3)   # cup
			ci.draw_circle(Vector2(cx + 28, cy + 15), 4, U.c("#c48a52")); ci.draw_arc(Vector2(cx + 28, cy + 15), 2.2, 0, 5.5, 10, U.c("#8a5a34"), 1.0)   # bun
			for i in 3:
				var ph = fmod(k * 0.8 + i * 0.33, 1.0)
				R.call("#ffffff", cx + 14 + sin(ph * 8 + i) * 2, cy + 9 - ph * 14, 1.5, 1.5, 0.6 * (1.0 - ph))
		"read":
			_spr_at(ci, c.battle, cx, cy)
			R.call("#fff3d6", cx + 6, cy - 6, 16, 20); R.call("#c9b8a0", cx + 6, cy + 13, 16, 1)
			for i in 5: R.call("#6b6080", cx + 9, cy - 2 + i * 3, 10 - (i % 2) * 3, 1)
		"blink":
			_spr_at(ci, c.battle, cx, cy)
			var on = fmod(k, 0.5) < 0.25
			ci.draw_circle(Vector2(cx, cy - 34), 5, U.c("#ffb020") if on else U.c("#6a4a20"))
			if on:
				ci.draw_texture_rect(g.light_tex, Rect2(cx - 16, cy - 50, 32, 32), false, Color(1, 0.7, 0.2, 0.6))
				g.txt("click", cx + 22, cy - 38, "#ffb020", 6, "center", ci)
			else: g.txt("clack", cx - 22, cy - 38, "#ffb020", 6, "center", ci)
		"scream":
			_spr_at(ci, c.battle_surprised, cx + randf_range(-1, 1), cy + randf_range(-1, 1))
			g.txt("SKRAAAA!", cx + 6 + randf_range(-1.5, 1.5), cy - 44, "#ffffff", 12, "center", ci)
		"throw":
			_spr_at(ci, c.battle_happy, cx, cy)
			var ph = clampf(k / 1.2, 0, 1)
			var bx = lerpf(cx + 20, 300.0, ph); var by = cy - 10 - sin(ph * PI) * 60
			ci.draw_circle(Vector2(bx, by), 4, U.c("#c48a52")); ci.draw_arc(Vector2(bx, by), 2.2, k * 8, k * 8 + 5.5, 10, U.c("#8a5a34"), 1.0)
		"cheer":
			_spr_at(ci, c.battle_happy, cx, cy - absf(sin(k * 12)) * 5)
			for i in 3:
				var ph = fmod(k * 1.2 + i * 0.33, 1.0)
				g.txt(["GO!", "YAY!", "WOO!"][i], cx - 18 + i * 18, cy - 36 - ph * 14, Color(0.55, 1.0, 0.75, 1.0 - ph), 8, "center", ci)
		"day":
			_spr_at(ci, c.battle, cx, cy)
			_bubble(ci, cx, cy - 48, "how are you?" if k < 1.2 else "...and you?")
		"castle":
			_spr_at(ci, c.idle, cx - 8, cy)
			var hh = clampf(k / 1.5, 0, 1) * 22
			R.call("#d8b86a", cx + 10, cy + 30 - hh, 26, hh); R.call("#c4a254", cx + 10, cy + 30 - hh, 26, 2)
			if hh > 18:
				for i in 4: R.call("#d8b86a", cx + 10 + i * 7, cy + 4, 4, 4)
				R.call("#ff9ec7", cx + 21, cy - 6, 4, 6); R.call("#c48a52", cx + 22, cy, 2, 4)
