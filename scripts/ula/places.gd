extends Node
## The real businesses and places of Le Alte (data/places.json, tools/map/build_places.py),
## dressed GTA-style on their own street-facing wall: a sign with the parody name (neon at
## night), a tagline, an awning, a lit shop window, props by kind (tables and umbrellas,
## fruit crates, barber pole, kebab spit…), people hanging out in front with something to
## say, and music leaking out of bars. Built when the player gets close, freed when far.
## E in front of one: eat / drink, new outfit, haircut, fix the car.

const Person := preload("res://scripts/ula/person.gd")
const DATA := "res://data/places.json"
const NEAR := 200.0
const FAR := 260.0
const PEOPLE_NEAR := 80.0      ## hangout groups only this close (people are costly)
const PEOPLE_FAR := 115.0

const F_SIGN := "res://assets/fonts/ula/Bungee-Regular.ttf"
const F_HAND := "res://assets/fonts/ula/PermanentMarker-Regular.ttf"

## category -> [sign colour, awning colours, neon colour, glyph for map/HUD]
const LOOK := {
	"bar": ["#ffd23f", ["#c81d25", "#f4f1e8"], "#ff3b6b", "🍺"],
	"cafe": ["#f4e3c1", ["#3d2b1f", "#e9dcc3"], "#ffb347", "☕"],
	"restaurant": ["#ffffff", ["#1f6b3a", "#f4f1e8"], "#ff9f1c", "🍝"],
	"pizza": ["#ffffff", ["#1f6b3a", "#c81d25"], "#ff4f1f", "🍕"],
	"kebab": ["#ffd23f", ["#c81d25", "#ffd23f"], "#ffd23f", "🥙"],
	"fastfood": ["#ffd23f", ["#c81d25", "#ffd23f"], "#ffd23f", "🍔"],
	"grocery": ["#ffffff", ["#2f7a3e", "#f4f1e8"], "#3cff6e", "🛒"],
	"ethnic_grocery": ["#ffffff", ["#e85d04", "#2f7a3e"], "#ff9f1c", "🛒"],
	"supermarket": ["#ffffff", ["#1d3f8f", "#1d3f8f"], "#25c8ff", "🛒"],
	"butcher": ["#ffffff", ["#8f1d1d", "#f4f1e8"], "#ff3b3b", "🥩"],
	"bakery": ["#fff1d6", ["#b5651d", "#fff1d6"], "#ffb347", "🥖"],
	"barber": ["#ffffff", ["#1d3f8f", "#c81d25"], "#25c8ff", "💈"],
	"hairdresser": ["#ffffff", ["#d94c8a", "#f4f1e8"], "#ff2bd6", "✂"],
	"beauty": ["#ffffff", ["#d94c8a", "#f4f1e8"], "#ff2bd6", "✂"],
	"phone_center": ["#ffffff", ["#0f6f74", "#ffd23f"], "#00e5ff", "📱"],
	"money_transfer": ["#ffd23f", ["#111111", "#ffd23f"], "#ffd23f", "€"],
	"tobacco": ["#ffffff", ["#111111", "#111111"], "#25c8ff", "T"],
	"newsagent": ["#ffffff", ["#1d3f8f", "#f4f1e8"], "#ffffff", "📰"],
	"pharmacy": ["#ffffff", ["#2f7a3e", "#2f7a3e"], "#3cff6e", "✚"],
	"bank": ["#ffffff", ["#1e2a44", "#1e2a44"], "#9cd2ff", "€"],
	"fuel": ["#ffffff", ["#e8b21c", "#c81d25"], "#ffd23f", "⛽"],
	"car_repair": ["#ffffff", ["#3b4456", "#e8b21c"], "#ffb347", "🔧"],
	"car_dealer": ["#ffffff", ["#3b4456", "#c9ccd1"], "#9cd2ff", "🚗"],
	"gym": ["#ffffff", ["#111111", "#ff2a6a"], "#ff2a6a", "💪"],
	"sport": ["#ffffff", ["#2f7a3e", "#f4f1e8"], "#3cff6e", "⚽"],
	"park": ["#ffffff", ["#2f7a3e", "#2f7a3e"], "#3cff6e", "🌳"],
	"church": ["#f4f1e8", ["#6b5a3e", "#6b5a3e"], "#fff1d6", "✝"],
	"worship_other": ["#f4f1e8", ["#2f7a3e", "#2f7a3e"], "#fff1d6", "☪"],
	"school": ["#ffffff", ["#1d3f8f", "#1d3f8f"], "#ffffff", "🎒"],
	"civic": ["#ffffff", ["#1d3f8f", "#1d3f8f"], "#ffffff", "🏛"],
	"industry": ["#ffffff", ["#3b4456", "#3b4456"], "#ffb347", "🏭"],
	"clothes": ["#111111", ["#ff2a6a", "#111111"], "#ff2bd6", "👟"],
	"electronics": ["#ffffff", ["#1d3f8f", "#25c8ff"], "#25c8ff", "🔌"],
	"furniture": ["#ffffff", ["#6b5a3e", "#f4f1e8"], "#ffb347", "🛋"],
	"hardware": ["#ffffff", ["#e85d04", "#111111"], "#ff9f1c", "🔨"],
	"other": ["#ffffff", ["#6b2a86", "#f4f1e8"], "#c32bff", "★"],
}
const NO_FRONT := ["church", "school", "park", "sport", "civic", "industry", "worship_other"]
const HANGOUT := {"bar": [3, 6], "cafe": [2, 4], "kebab": [2, 5], "pizza": [1, 3], "fastfood": [2, 4],
	"restaurant": [1, 3], "barber": [1, 3], "phone_center": [1, 3], "money_transfer": [1, 2],
	"ethnic_grocery": [1, 3], "grocery": [0, 2], "supermarket": [1, 3], "tobacco": [1, 2], "park": [2, 5],
	"sport": [2, 5], "church": [0, 3], "gym": [1, 2], "fuel": [0, 1], "bakery": [0, 2], "newsagent": [0, 2]}
## What people outside say (shown when you walk by). Neighbourhood voices: Veneto, street
## Italian, a bit of everything spoken in Le Alte.
const LINES := {
	"bar": ["Ciò, un'ombra e via, dai!", "Oh, hai visto il derby? Roba da matti.", "Bella zio, offri tu stasera?",
		"Qua alle Alte si sa tutto prima del giornale.", "Spritz o prosecco? Tutti e due, va.", "Ma ti xe ancora in giro a 'st'ora?"],
	"cafe": ["Un caffè macchiato e una brioche, grazie.", "Stamattina la Bretella era un delirio.", "Mandi! Ci vediamo dopo al mercato."],
	"kebab": ["Wallah, questo kebab spacca.", "Piccante? Tanto piccante, fra'.", "Il migliore della provincia, giuro.", "Con tutto, senza cipolla."],
	"pizza": ["Margherita e una birra, dai.", "Mezz'ora per l'asporto, ok.", "Qua la fanno ancora nel forno a legna."],
	"fastfood": ["Patatine grandi, sempre.", "Fra', stasera tutti al parchetto?"],
	"restaurant": ["Prenota, che il sabato è pieno.", "Bigoli all'anatra, non si discute."],
	"barber": ["Sfumatura alta e linea, capo.", "Qua si esce più belli di come si entra.", "Barba fatta, pronto per sabato."],
	"phone_center": ["Ho chiamato casa, tutto a posto.", "Ricarica da dieci, per favore.", "Mia madre saluta tutti, anche te."],
	"money_transfer": ["Mando due soldi a casa, come ogni mese.", "Fila lunga oggi, è venerdì."],
	"ethnic_grocery": ["Hanno le spezie che non trovi da nessuna parte.", "Platano, riso basmati, peperoncino. Tutto.",
		"Mia nonna dice che qua è come a casa."],
	"grocery": ["Pane fresco finito, torna domani.", "Le pesche sono di Lonigo, buonissime."],
	"supermarket": ["Ho preso tutto in offerta, ah.", "Il parcheggio è sempre pieno."],
	"tobacco": ["Un gratta e vinci, che oggi è il giorno buono.", "Le cartine, grazie."],
	"park": ["Partitella dopo? Siamo in cinque.", "Qua di sera c'è sempre musica.", "Questa panchina è nostra da vent'anni."],
	"sport": ["Domenica si gioca in casa, venite!", "Il mister ci fa correre come matti."],
	"church": ["La sagra quest'anno è da non perdere.", "Il campanile si sente fino alla Bretella."],
	"gym": ["Oggi gambe. Non chiedermi come sto.", "Due ore di sala e poi kebab, equilibrio."],
	"fuel": ["Il pieno costa più della macchina.", "Controlla le gomme, va."],
	"bakery": ["Le paste della domenica sono finite alle nove."],
	"newsagent": ["Sul Giornale di Vicenza c'è ancora la Bretella."],
}
## Generic street lines for anyone else.
const STREET := ["Ciò, bella!", "Occhio alla Locale, gira in zona.", "Le Alte non dormono mai.", "Fra', che macchina è quella?",
	"Mandi, ci si vede.", "Oggi c'è mercato in piazza?", "Ma sei di qua? Mai visto.", "Qua ci conosciamo tutti, sai."]

var game: Node3D
var places: Array = []           ## dicts from data/places.json
var facts: Array = []
var built := {}                  ## id -> {node, peds: Array}
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _fonts := {}
var _mats := {}
var _music: Array[AudioStream] = []
var _prompt_place := {}


func start() -> void:
	_rng.randomize()
	if FileAccess.file_exists(DATA):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
		if d is Dictionary:
			places = d.get("places", [])
			facts = d.get("facts", [])
	for f in ["radio_alte_drill", "radio_bazar", "radio_afro", "radio_dembow"]:
		var p := "res://assets/audio/ula/music/%s.ogg" % f
		if ResourceLoader.exists(p):
			_music.append(load(p))
	print("[places] %d places, %d facts" % [places.size(), facts.size()])


func debug_line() -> String:
	return "built %d" % built.size()


func _font(path: String) -> Font:
	if not _fonts.has(path):
		_fonts[path] = load(path) if ResourceLoader.exists(path) else ThemeDB.fallback_font
	return _fonts[path]


func _mat(hex: String, emit := 0.0, unshaded := false) -> StandardMaterial3D:
	var k := "%s|%.2f|%s" % [hex, emit, unshaded]
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = 0.8
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = Color(hex)
		m.emission_energy_multiplier = emit
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mats[k] = m
	return m


func _process(delta: float) -> void:
	if game == null or game.player == null:
		return
	_t += delta
	var pp: Vector3 = game.player_pos()
	if int(_t * 2.0) != int((_t - delta) * 2.0):
		for pl: Dictionary in places:
			var id: String = pl.id
			var d := Vector2(pl.ax, pl.az).distance_to(Vector2(pp.x, pp.z))
			if d < NEAR and not built.has(id) and game.ow.ready_at(Vector3(pl.ax, 0, pl.az)):
				_build(pl)
			elif d > FAR and built.has(id):
				_free(id)
			if built.has(id):
				var b: Dictionary = built[id]
				if d < PEOPLE_NEAR and not b.get("crowd", false) and is_instance_valid(b.node):
					b["crowd"] = true
					b["peds"] = _hangout(b.node, pl)
				elif d > PEOPLE_FAR and b.get("crowd", false):
					b["crowd"] = false
					for p in b.peds:
						if is_instance_valid(p):
							game.sys("peds").peds.erase(p)
							p.queue_free()
					b["peds"] = []
		_night_update()
	_interact()


func _free(id: String) -> void:
	var b: Dictionary = built[id]
	for p in b.peds:
		if is_instance_valid(p):
			game.sys("peds").peds.erase(p)
			p.queue_free()
	if is_instance_valid(b.node):
		b.node.queue_free()
	built.erase(id)


func look_of(cat: String) -> Array:
	return LOOK.get(cat, LOOK["other"])


func _build(pl: Dictionary) -> void:
	var cat: String = pl.category
	var lk := look_of(cat)
	var root := Node3D.new()
	root.name = "Place_" + str(pl.id)
	add_child(root)
	var n := Vector3(float(pl.nx), 0, float(pl.nz))
	var a := Vector3(float(pl.ax), 0, float(pl.az))
	var ground: float = game.ow.height(a.x + n.x * 1.5, a.z + n.z * 1.5)
	a.y = ground
	# frame: +Z = out of the wall (towards the street), +X along the wall
	var basis := Basis.looking_at(-n, Vector3.UP)
	root.global_transform = Transform3D(basis, a + n * 0.06)
	var w: float = clampf(float(pl.w) * 0.85, 3.0, 11.0)
	var front := not (cat in NO_FRONT) and not bool(pl.get("kiosk", false))
	var name_txt: String = str(pl.gta_name if str(pl.gta_name) != "" else pl.name).to_upper()
	var sign_y := 3.3 if front else 2.6
	if float(pl.get("h", 6.0)) < 4.5:
		sign_y = 2.6
	# sign board
	var board := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, 0.9, 0.12)
	board.mesh = bm
	board.material_override = _mat(lk[1][0])
	board.position = Vector3(0, sign_y, 0.06)
	root.add_child(board)
	var label := Label3D.new()
	label.text = name_txt
	label.font = _font(F_SIGN)
	label.font_size = 96
	label.pixel_size = clampf(w * 0.92 / (maxf(name_txt.length(), 4.0) * 96.0 * 0.78), 0.0025, 0.0095)
	label.modulate = Color(lk[0])
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.55)
	label.position = Vector3(0, sign_y, 0.14)
	label.double_sided = false
	label.name = "Sign"
	label.visibility_range_end = 200.0
	root.add_child(label)
	if str(pl.get("tagline", "")) != "":
		var tl := Label3D.new()
		tl.text = str(pl.tagline)
		tl.font = _font(F_HAND)
		tl.font_size = 48
		tl.pixel_size = 0.0045
		tl.modulate = Color(lk[0]).darkened(0.05)
		tl.outline_size = 8
		tl.outline_modulate = Color(0, 0, 0, 0.6)
		tl.position = Vector3(0, sign_y - 0.62, 0.16)
		tl.double_sided = false
		tl.visibility_range_end = 60.0
		root.add_child(tl)
	# neon strip under the board (lit at night)
	var neon := MeshInstance3D.new()
	var nm := BoxMesh.new()
	nm.size = Vector3(w * 0.96, 0.05, 0.05)
	neon.mesh = nm
	neon.material_override = _mat(lk[2], 3.0, true)
	neon.position = Vector3(0, sign_y - 0.5, 0.18)
	neon.name = "Neon"
	root.add_child(neon)
	if front:
		_shopfront(root, pl, lk, w)
	_props(root, cat, w)
	var peds: Array = []
	var music: AudioStreamPlayer3D = null
	if cat in ["bar", "kebab", "barber", "phone_center", "fastfood", "cafe", "clothes", "gym"] and not _music.is_empty():
		music = AudioStreamPlayer3D.new()
		music.stream = _music[hash(pl.id) % _music.size()]
		music.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
		music.volume_db = -16.0
		music.unit_size = 4.0
		music.max_distance = 45.0
		music.attenuation_filter_cutoff_hz = 2200.0   # through the wall
		music.position = Vector3(0, 1.5, -0.5)
		root.add_child(music)
		music.play(_rng.randf_range(0.0, 60.0))
	built[pl.id] = {"node": root, "peds": peds, "pl": pl, "music": music}


func _shopfront(root: Node3D, pl: Dictionary, lk: Array, w: float) -> void:
	# lit shop window (warm, glows at night) with a door
	var win := MeshInstance3D.new()
	var wm := QuadMesh.new()
	wm.size = Vector2(w * 0.9, 2.3)
	win.mesh = wm
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color(0.16, 0.2, 0.24)
	wmat.metallic = 0.6
	wmat.roughness = 0.12
	wmat.emission_enabled = true
	wmat.emission = Color(1.0, 0.7, 0.4)
	wmat.emission_energy_multiplier = 0.25
	win.material_override = wmat
	win.position = Vector3(0, 1.25, 0.1)
	win.name = "Window"
	root.add_child(win)
	var door := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(1.0, 2.2, 0.06)
	door.mesh = dm
	door.material_override = _mat("#1b1b1d")
	door.position = Vector3(w * 0.25, 1.1, 0.13)
	root.add_child(door)
	# frame
	for x in [-w * 0.46, w * 0.46]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.14, 2.5, 0.16)
		post.mesh = pm
		post.material_override = _mat(lk[1][0])
		post.position = Vector3(x, 1.25, 0.12)
		root.add_child(post)
	# striped awning
	var cat: String = pl.category
	if cat in ["bar", "cafe", "restaurant", "pizza", "kebab", "grocery", "ethnic_grocery", "butcher", "bakery", "fastfood", "newsagent", "tobacco"]:
		var stripes := int(clampf(w / 0.6, 5, 18))
		var sw := w / stripes
		for i in stripes:
			var s := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(sw, 0.03, 1.5)
			s.mesh = sm
			s.material_override = _mat(lk[1][i % 2])
			s.position = Vector3(-w * 0.5 + sw * (i + 0.5), 2.72, 0.75)
			s.rotation.x = 0.32
			root.add_child(s)


func _props(root: Node3D, cat: String, w: float) -> void:
	match cat:
		"bar", "cafe", "pizza", "restaurant", "kebab":
			var n := 2 if w < 7.0 else 3
			for i in n:
				var x := lerpf(-w * 0.35, w * 0.35, (i + 0.5) / n)
				var z := 2.4
				_box(root, Vector3(0.7, 0.04, 0.7), Vector3(x, 0.74, z), "#e9e6df")     # table top
				_box(root, Vector3(0.06, 0.74, 0.06), Vector3(x, 0.37, z), "#2a2a2e")   # leg
				for side in [-1.0, 1.0]:
					_box(root, Vector3(0.42, 0.04, 0.42), Vector3(x + 0.55 * side, 0.45, z), "#c81d25" if cat == "bar" else "#3d2b1f")
					_box(root, Vector3(0.42, 0.45, 0.04), Vector3(x + 0.55 * side + 0.19 * side, 0.68, z), "#c81d25" if cat == "bar" else "#3d2b1f").rotation.y = PI / 2.0
				if cat in ["bar", "cafe"]:
					var u := MeshInstance3D.new()
					var cm := CylinderMesh.new()
					cm.top_radius = 0.02
					cm.bottom_radius = 1.2
					cm.height = 0.45
					cm.radial_segments = 8
					u.mesh = cm
					u.material_override = _mat(["#f4f1e8", "#c81d25", "#1f6b3a"][i % 3])
					u.position = Vector3(x, 2.35, z)
					root.add_child(u)
					_box(root, Vector3(0.04, 2.2, 0.04), Vector3(x, 1.2, z), "#d8d8dc")
			if cat == "kebab":
				# rotating spit sign
				var spit := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.18
				cm.bottom_radius = 0.32
				cm.height = 0.9
				spit.mesh = cm
				spit.material_override = _mat("#a0522d", 0.4)
				spit.position = Vector3(-w * 0.3, 1.4, 0.35)
				spit.name = "Spit"
				root.add_child(spit)
		"grocery", "ethnic_grocery":
			for i in 4:
				var x := lerpf(-w * 0.4, -w * 0.05, i / 3.0)
				_box(root, Vector3(0.6, 0.35, 0.45), Vector3(x, 0.55, 0.45), "#a0703c")
				_box(root, Vector3(0.56, 0.1, 0.4), Vector3(x, 0.76, 0.45), ["#e85d04", "#ffd23f", "#2f7a3e", "#c81d25"][i])
			_box(root, Vector3(2.4, 0.06, 0.6), Vector3(-w * 0.22, 0.36, 0.45), "#6b5a3e")
		"barber", "hairdresser":
			var pole := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.09
			cm.bottom_radius = 0.09
			cm.height = 0.9
			pole.mesh = cm
			var sm := ShaderMaterial.new()
			sm.shader = _barber_shader()
			pole.material_override = sm
			pole.position = Vector3(-w * 0.42, 2.0, 0.3)
			root.add_child(pole)
		"pharmacy":
			var cross := Node3D.new()
			cross.name = "Cross"
			cross.position = Vector3(w * 0.5 + 0.4, 3.0, 0.5)
			root.add_child(cross)
			_box(cross, Vector3(0.7, 0.22, 0.08), Vector3.ZERO, "#3cff6e", 3.0)
			_box(cross, Vector3(0.22, 0.7, 0.08), Vector3.ZERO, "#3cff6e", 3.0)
		"phone_center", "money_transfer":
			for i in 3:
				_box(root, Vector3(0.6, 0.85, 0.02), Vector3(-w * 0.3 + i * 0.7, 1.6, 0.13), ["#ffd23f", "#25c8ff", "#ff2a6a"][i], 0.6)


func _box(parent: Node3D, size: Vector3, pos: Vector3, hex: String, emit := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(hex, emit, emit > 0.0)
	mi.position = pos
	mi.visibility_range_end = 120.0
	parent.add_child(mi)
	return mi


var _barber_sh: Shader
func _barber_shader() -> Shader:
	if _barber_sh == null:
		_barber_sh = Shader.new()
		_barber_sh.code = """shader_type spatial;
render_mode unshaded;
void fragment() {
	float s = fract(UV.x * 3.0 + UV.y * 2.0 - TIME * 0.6);
	vec3 c = s < 0.33 ? vec3(0.85, 0.1, 0.12) : (s < 0.66 ? vec3(0.95) : vec3(0.1, 0.25, 0.8));
	ALBEDO = c;
}"""
	return _barber_sh


func _hangout(root: Node3D, pl: Dictionary) -> Array:
	var out: Array = []
	var peds: Node = game.sys("peds")
	if peds == null:
		return out
	var cat: String = pl.category
	var rng: Array = HANGOUT.get(cat, [0, 1])
	var night: bool = game.is_night()
	var n := _rng.randi_range(rng[0], rng[1])
	if night and cat in ["bar", "kebab", "fastfood", "park"]:
		n += 2
	if night and cat in ["church", "school", "grocery", "bakery", "supermarket", "money_transfer", "phone_center", "barber"]:
		n = 0
	if n <= 0:
		return out
	var center: Vector3 = root.global_transform * Vector3(_rng.randf_range(-1.5, 1.5), 0, 3.2)
	var lines: Array = LINES.get(cat, STREET)
	for i in n:
		var ang := TAU * i / n + _rng.randf() * 0.4
		var pos := center + Vector3(cos(ang), 0, sin(ang)) * _rng.randf_range(0.8, 1.4)
		pos.y = game.ow.height(pos.x, pos.z)
		var p = peds.make_ped(pos, center - pos)
		p.mode = "hang"
		p.keep = true
		p.face_to = center
		p.line = lines[_rng.randi() % lines.size()] if _rng.randf() < 0.8 else STREET[_rng.randi() % STREET.size()]
		out.append(p)
	return out


func _night_update() -> void:
	var night: bool = game.time_name() != "giorno"
	for id in built:
		var b: Dictionary = built[id]
		if not is_instance_valid(b.node):
			continue
		var neon := b.node.get_node_or_null("Neon") as MeshInstance3D
		if neon:
			neon.visible = night
		var win := b.node.get_node_or_null("Window") as MeshInstance3D
		if win:
			(win.material_override as StandardMaterial3D).emission_energy_multiplier = 0.55 if night else 0.12
		var sign := b.node.get_node_or_null("Sign") as Label3D
		if sign:
			sign.shaded = not night
			sign.modulate = Color(look_of(b.pl.category)[2] if night else look_of(b.pl.category)[0]) * (1.6 if night else 1.0)
		var spit: Node3D = b.node.get_node_or_null("Spit")
		if spit:
			spit.rotation.y += 0.5


## Nearest built place with an action within reach (on foot).
func _interact() -> void:
	_prompt_place = {}
	if game.car != null:
		return
	var p: Vector3 = game.player.global_position
	for id in built:
		var b: Dictionary = built[id]
		if not is_instance_valid(b.node):
			continue
		var front: Vector3 = b.node.global_transform * Vector3(0, 0, 1.4)
		if front.distance_to(p) < 2.6:
			var act := action_for(b.pl.category)
			if act.is_empty():
				continue
			_prompt_place = {"pl": b.pl, "act": act}
			if Input.is_action_just_pressed("interact"):
				_do(b.pl, act)
			return


func prompt() -> String:
	if _prompt_place.is_empty():
		return ""
	var a: Dictionary = _prompt_place.act
	return "E  %s  (€%d)  ·  %s" % [a.label, a.cost, str(_prompt_place.pl.gta_name)]


func action_for(cat: String) -> Dictionary:
	match cat:
		"bar", "cafe":
			return {"id": "drink", "label": "Bevi qualcosa", "cost": 3}
		"kebab", "pizza", "fastfood", "restaurant", "bakery":
			return {"id": "eat", "label": "Mangia", "cost": 7}
		"clothes":
			return {"id": "outfit", "label": "Outfit nuovo", "cost": 40}
		"barber", "hairdresser":
			return {"id": "hair", "label": "Taglio", "cost": 15}
	return {}


func _do(pl: Dictionary, act: Dictionary) -> void:
	if game.money < int(act.cost):
		game.notify.emit("Non hai abbastanza soldi.", "talk")
		return
	game.add_money(-int(act.cost), str(pl.gta_name))
	match str(act.id):
		"drink", "eat":
			game.player.health = 100.0
			game.notify.emit(["Che bontà.", "Rimesso a nuovo.", "Ci voleva."][_rng.randi() % 3], "talk")
		"outfit":
			var lk: Dictionary = game.player.person.look.duplicate()
			var r := Person.random_look(_rng)
			for k in ["top", "top2", "pants", "shoes", "hoodie", "hat"]:
				lk[k] = r[k]
			_relook(lk)
			game.notify.emit("Fresco come un trapper.", "talk")
		"hair":
			var lk: Dictionary = game.player.person.look.duplicate()
			lk = Person.normalize(lk)
			var styles: Array = Person.HAIRSTYLES[lk.sex]
			lk["hairstyle"] = styles[_rng.randi() % styles.size()]
			lk["hat"] = "none"
			lk["hair"] = Person.HAIR[_rng.randi() % Person.HAIR.size()]
			_relook(lk)
			game.notify.emit("Sfumatura perfetta.", "talk")


func _relook(lk: Dictionary) -> void:
	var old: Node3D = game.player.person
	var p := Person.new()
	p.look = lk
	p.name = "Person"
	old.name = "PersonOld"
	game.player.add_child(p)
	p.rotation = old.rotation
	old.queue_free()
	game.player.person = p


## Places by category near p (for missions / map).
func find(cat: String) -> Array:
	return places.filter(func(q: Dictionary) -> bool: return q.category == cat)
