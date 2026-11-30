extends Node
## Autoload "Game": career save (money, garage, wins), settings, input map, event list.

const CarStats := preload("res://scripts/car/car_stats.gd")
const SAVE_PATH := "user://save.json"

signal money_changed(amount: int)

var money := 6000
var owned := {}            ## car id -> config dict
var current := "rs3"
var wins := {}             ## event id -> best place (1..4)
var records := {}          ## track id -> {"lap": best lap s, "drift": best drift score}
var settings := {"manual": false, "camera": 0, "quality": 2, "rain": true, "music": 0.7, "sfx": 0.9, "traffic": true, "traffic_density": 1.0, "music_dir": "", "ghost": true, "engine_sound": "deep", "car_vol": 0.7}

## Career events (track: "shinkai" default, "kaigan" drift venue, "shinkai_rev" reverse loop). type: circuit / sprint / drift / time.
const EVENTS := [
	{"id": "c1", "name": "Prima Notte", "type": "circuit", "laps": 2, "ai": 3, "skill": 0.78, "reward": 2500, "unlock": 0},
	{"id": "d1", "name": "Vicoli di Gomma", "type": "drift", "laps": 2, "ai": 0, "target": 40000, "reward": 2000, "unlock": 0},
	{"id": "k1", "name": "Battesimo a Kaigan", "type": "drift", "track": "kaigan", "laps": 3, "ai": 0, "target": 60000, "reward": 2600, "unlock": 1},
	{"id": "s1", "name": "Sprint del Porto", "type": "sprint", "laps": 1, "ai": 3, "skill": 0.84, "reward": 3000, "unlock": 1},
	{"id": "dc", "name": "Trifoglio di Hoshimi", "type": "drift", "track": "clover", "laps": 3, "ai": 0, "target": 70000, "reward": 3200, "unlock": 1},
	{"id": "t1", "name": "Cronometro Sopraelevata", "type": "time", "laps": 1, "ai": 0, "target_time": 120.0, "reward": 2800, "unlock": 1},
	{"id": "wh", "name": "Canyon dei Container", "type": "circuit", "track": "wharf", "laps": 3, "ai": 3, "skill": 0.88, "reward": 4200, "unlock": 2},
	{"id": "c2", "name": "Giro dei Neon", "type": "circuit", "laps": 3, "ai": 3, "skill": 0.9, "reward": 5000, "unlock": 2},
	{"id": "yb", "name": "Isolati di Yako", "type": "circuit", "track": "blocks", "laps": 3, "ai": 3, "skill": 0.92, "reward": 5500, "unlock": 3},
	{"id": "tb", "name": "Cronometro degli Isolati", "type": "time", "track": "blocks", "laps": 1, "ai": 0, "target_time": 95.0, "reward": 4000, "unlock": 3},
	{"id": "d2", "name": "Re del Porto", "type": "drift", "laps": 3, "ai": 0, "target": 120000, "reward": 4500, "unlock": 3},
	{"id": "kc", "name": "Notte al Molo", "type": "circuit", "track": "kaigan", "laps": 4, "ai": 3, "skill": 0.92, "reward": 6000, "unlock": 3},
	{"id": "ds", "name": "Serpente di Akari", "type": "drift", "track": "serpent", "laps": 3, "ai": 0, "target": 150000, "reward": 6000, "unlock": 4},
	{"id": "s2", "name": "Fuga in Galleria", "type": "sprint", "laps": 2, "ai": 3, "skill": 0.95, "reward": 7000, "unlock": 4},
	{"id": "k2", "name": "Giudici del Molo", "type": "drift", "track": "kaigan", "laps": 5, "ai": 0, "target": 220000, "reward": 9000, "unlock": 5},
	{"id": "r1", "name": "Controsenso", "type": "sprint", "track": "shinkai_rev", "laps": 1, "ai": 3, "skill": 0.93, "reward": 6500, "unlock": 4},
	{"id": "r2", "name": "Notte Rovesciata", "type": "circuit", "track": "shinkai_rev", "laps": 3, "ai": 4, "skill": 0.97, "reward": 11000, "unlock": 6},
	{"id": "bs", "name": "Anello della Baia", "type": "circuit", "track": "bayshore", "laps": 2, "ai": 4, "skill": 0.96, "reward": 10000, "unlock": 5},
	{"id": "dl", "name": "Scala delle Gru", "type": "drift", "track": "ladder", "laps": 3, "ai": 0, "target": 200000, "reward": 8500, "unlock": 5},
	{"id": "c3", "name": "Shinkai Grand Prix", "type": "circuit", "laps": 4, "ai": 5, "skill": 1.0, "reward": 15000, "unlock": 5},
]


## Base bus levels (default_bus_layout.tres); the volume settings trim on top.
const BUS_BASE := {"Car": -8.0, "Effects": -5.0, "Music": -6.0}


func _ready() -> void:
	_register_inputs()
	load_game()
	apply_audio.call_deferred()


func apply_audio() -> void:
	var car := float(settings.get("car_vol", 0.7))
	var mus := float(settings.get("music", 0.7)) / 0.7
	for bus in BUS_BASE:
		var i := AudioServer.get_bus_index(bus)
		if i < 0:
			continue
		var g := mus if bus == "Music" else car / 0.7
		AudioServer.set_bus_volume_db(i, float(BUS_BASE[bus]) + linear_to_db(maxf(g, 0.001)))
		AudioServer.set_bus_mute(i, g <= 0.001)


## Engine sound for the player's car: the deep big-block by default, or the car's own.
func engine_sound(car_engine: String) -> String:
	return "deep" if str(settings.get("engine_sound", "deep")) == "deep" else car_engine


func _register_inputs() -> void:
	# Entries: int = keyboard physical keycode, "b<n>" = joypad button, "a<axis>:<sign>" = joypad axis.
	var map := {
		"accelerate": [KEY_W, KEY_UP, "a%d:1" % JOY_AXIS_TRIGGER_RIGHT],
		"brake": [KEY_S, KEY_DOWN, "a%d:1" % JOY_AXIS_TRIGGER_LEFT],
		"steer_left": [KEY_A, KEY_LEFT, "a%d:-1" % JOY_AXIS_LEFT_X],
		"steer_right": [KEY_D, KEY_RIGHT, "a%d:1" % JOY_AXIS_LEFT_X],
		"handbrake": [KEY_SPACE, "b%d" % JOY_BUTTON_A],
		"nitro": [KEY_SHIFT, KEY_N, "b%d" % JOY_BUTTON_B],
		"shift_up": [KEY_E, "b%d" % JOY_BUTTON_RIGHT_SHOULDER],
		"shift_down": [KEY_Q, "b%d" % JOY_BUTTON_LEFT_SHOULDER],
		"camera": [KEY_C, "b%d" % JOY_BUTTON_RIGHT_STICK],
		"reset_car": [KEY_R],
		"pause": [KEY_ESCAPE, KEY_P, "b%d" % JOY_BUTTON_START],
		"look_back": [KEY_V, "b%d" % JOY_BUTTON_X],
		"radio_skip": [KEY_PERIOD],
		"radio_toggle": [KEY_J],
		"radio_mute": [KEY_B],
		# ULA: on foot
		"move_fwd": [KEY_W, KEY_UP, "a%d:-1" % JOY_AXIS_LEFT_Y],
		"move_back": [KEY_S, KEY_DOWN, "a%d:1" % JOY_AXIS_LEFT_Y],
		"move_left": [KEY_A, KEY_LEFT, "a%d:-1" % JOY_AXIS_LEFT_X],
		"move_right": [KEY_D, KEY_RIGHT, "a%d:1" % JOY_AXIS_LEFT_X],
		"look_left": ["a%d:-1" % JOY_AXIS_RIGHT_X],
		"look_right": ["a%d:1" % JOY_AXIS_RIGHT_X],
		"look_up": ["a%d:-1" % JOY_AXIS_RIGHT_Y],
		"look_down": ["a%d:1" % JOY_AXIS_RIGHT_Y],
		"jump": [KEY_SPACE, "b%d" % JOY_BUTTON_A],
		"sprint": [KEY_SHIFT, "b%d" % JOY_BUTTON_B],
		"enter_exit": [KEY_F, "b%d" % JOY_BUTTON_Y],
		"attack": ["m1", "b%d" % JOY_BUTTON_X],
		"interact": [KEY_E, "b%d" % JOY_BUTTON_RIGHT_SHOULDER],
		"map": [KEY_M, "b%d" % JOY_BUTTON_BACK],
		"horn": [KEY_H, "b%d" % JOY_BUTTON_LEFT_STICK],
		"radio_next": [KEY_PERIOD, "b%d" % JOY_BUTTON_DPAD_RIGHT],
		"radio_prev": [KEY_COMMA, "b%d" % JOY_BUTTON_DPAD_LEFT],
	}
	for action in map:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.12)
		for code in map[action]:
			var ev: InputEvent
			if code is String and code.begins_with("m"):
				var mb := InputEventMouseButton.new()
				mb.button_index = int(code.substr(1)) as MouseButton
				ev = mb
			elif code is String and code.begins_with("b"):
				var jb := InputEventJoypadButton.new()
				jb.button_index = int(code.substr(1))
				ev = jb
			elif code is String:
				var parts: PackedStringArray = code.substr(1).split(":")
				var ja := InputEventJoypadMotion.new()
				ja.axis = int(parts[0])
				ja.axis_value = float(parts[1])
				ev = ja
			else:
				var k := InputEventKey.new()
				k.physical_keycode = code
				ev = k
			InputMap.action_add_event(action, ev)


func car_config(id := "") -> Dictionary:
	if id == "":
		id = current
	if not owned.has(id):
		owned[id] = CarStats.default_config(id)
	return owned[id]


func set_car_config(cfg: Dictionary) -> void:
	owned[cfg["car"]] = cfg.duplicate(true)
	save_game()


func spend(amount: int) -> bool:
	if amount > money:
		return false
	money -= amount
	money_changed.emit(money)
	save_game()
	return true


func earn(amount: int) -> void:
	money += amount
	money_changed.emit(money)
	save_game()


func events_won() -> int:
	var n := 0
	for k in wins:
		if int(wins[k]) == 1:
			n += 1
	return n


## Store a lap time; true when it is a new track record.
func record_lap(track: String, t: float) -> bool:
	var r: Dictionary = records.get(track, {})
	if float(r.get("lap", 0.0)) > 0.0 and t >= float(r["lap"]):
		return false
	r["lap"] = t
	records[track] = r
	return true


## Store a drift score; true when it is a new track record.
func record_drift(track: String, pts: int) -> bool:
	var r: Dictionary = records.get(track, {})
	if pts <= int(r.get("drift", 0)):
		return false
	r["drift"] = pts
	records[track] = r
	return true


func event_unlocked(ev: Dictionary) -> bool:
	return events_won() >= int(ev["unlock"])


## Test runs (AI driving, screenshots) never touch the real save or the ghosts.
static func is_test_run() -> bool:
	var a := OS.get_cmdline_user_args()
	return "--autodrive" in a or "--no-save" in a


func save_game() -> void:
	if is_test_run():
		return
	var data := {"money": money, "owned": owned, "current": current, "wins": wins, "records": records, "settings": settings}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))


func load_game() -> void:
	if "--fresh" in OS.get_cmdline_user_args():
		owned = {"rs3": CarStats.default_config("rs3")}
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		owned = {"rs3": CarStats.default_config("rs3")}
		return
	var d: Variant = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		owned = {"rs3": CarStats.default_config("rs3")}
		return
	money = int(d.get("money", money))
	owned = d.get("owned", {})
	for id in owned.keys():
		if not CarStats.CARS.has(id):
			owned.erase(id)
	# JSON numbers come back as floats: normalise the int fields.
	for id in owned:
		var c: Dictionary = owned[id]
		var base := CarStats.default_config(id)
		for k in base:
			if not c.has(k):
				c[k] = base[k]
		# Slots added in later versions (new parts) default to stock.
		for grp in ["perf", "vis"]:
			for k in base[grp]:
				if not (c[grp] as Dictionary).has(k):
					c[grp][k] = base[grp][k]
		for k in c["perf"]:
			c["perf"][k] = int(c["perf"][k])
		for k in c["vis"]:
			c["vis"][k] = int(c["vis"][k])
		for k in ["finish", "vinyl", "neon", "tint"]:
			c[k] = int(c[k])
	if owned.is_empty():
		owned = {"rs3": CarStats.default_config("rs3")}
	current = str(d.get("current", "rs3"))
	if not owned.has(current):
		current = owned.keys()[0]
	wins = d.get("wins", {})
	records = d.get("records", {})
	var s: Dictionary = d.get("settings", {})
	for k in s:
		settings[k] = s[k]
