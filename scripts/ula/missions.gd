extends Node
## The story of ULA: six missions given by the people of Le Alte. A giver stands at a yellow
## ring (minimap: big yellow dot); E starts the mission. Each mission is a list of steps run in
## order (talk, goto, car, timed delivery, checkpoints, tags, pickups, lose the heat, party).
## Done missions are saved; the next ones unlock in order.

const Person := preload("res://scripts/ula/person.gd")

const CAST := {
	"zio": {"name": "ZIO BEPI", "look": {"skin": "#e0b48f", "top": "#2b4a36", "top2": "#6b5a3e", "pants": "#3b4456",
		"shoes": "#3d2416", "hair": "#c9c9c9", "hat": "cap", "hoodie": false, "build": 1.1, "height": 0.97, "chain": false}},
	"rafi": {"name": "RAFI", "look": {"skin": "#a0663f", "top": "#f4f4f2", "top2": "#006a4e", "pants": "#16171a",
		"shoes": "#f4f4f2", "hair": "#120d0a", "hat": "none", "hoodie": true, "build": 0.95, "height": 1.0, "chain": false}},
	"nova": {"name": "NOVA", "look": {"sex": "female", "hairstyle": "Hair_Buns", "skin": "#f1d3b8", "top": "#6b2a86", "top2": "#ffd23f", "pants": "#2a2c31",
		"shoes": "#ffd23f", "hair": "#c9a46a", "hat": "beanie", "hoodie": true, "build": 0.92, "height": 0.95, "chain": false}},
	"krux": {"name": "KRUX", "look": {"skin": "#c68f63", "top": "#c9252c", "top2": "#111112", "pants": "#111112",
		"shoes": "#c9252c", "hair": "#120d0a", "hat": "cap_back", "hoodie": false, "build": 1.05, "height": 1.02, "chain": true}},
	"kofi": {"name": "DJ KOFI", "look": {"skin": "#5a3520", "top": "#e8b21c", "top2": "#2f7a3e", "pants": "#1e2a44",
		"shoes": "#f4f4f2", "hair": "#120d0a", "hat": "durag", "hoodie": false, "build": 1.0, "height": 1.04, "chain": true}},
}

## x, z of the places the story uses (Le Alte, data/places.json).
const SPOTS := {
	"piazza": Vector2(10, 18), "kebab": Vector2(-206, -1), "white_house": Vector2(8, 271),
	"cartoleria": Vector2(131, -30), "aggip": Vector2(-50, 266), "fabbrica": Vector2(150, 58),
	"officina": Vector2(500, -32), "parchetto": Vector2(-56, 529), "radio_tv": Vector2(54, 45),
}

const MISSIONS := [
	{"id": "m1", "title": "Bentornato alle Alte", "giver": "zio", "at": "piazza", "cash": 100, "resp": 20, "steps": [
		{"t": "talk", "lines": ["ZIO BEPI: Varda chi se vede! Sei tornato alle Alte, finalmente.",
			"ZIO BEPI: Qua tutto cambia e niente cambia. Il campanile, la Bretella, il kebab di Rafi.",
			"ZIO BEPI: Prendi la M3 qua davanti, va' da Rafi al Kong Kebab: ha un ordine per la White House."]},
		{"t": "car", "text": "Sali in un'auto (F)"},
		{"t": "goto", "at": "kebab", "text": "Vai al Kong Kebab & Bangla Bros, in Viale Milano", "car": true},
		{"t": "talk", "lines": ["RAFI: Fratello! Zio Bepi mi ha detto. Ecco: otto kebab, tutti piccanti.",
			"RAFI: White House, quinto piano. Hai un minuto e mezzo, poi si raffreddano."]},
		{"t": "goto", "at": "white_house", "text": "Consegna alla White House delle Alte", "time": 90.0},
		{"t": "talk", "lines": ["Dalla finestra: Grazie fra'! La mancia è sul conto di Zio Bepi."]},
	]},
	{"id": "m2", "title": "Muri che parlano", "giver": "nova", "at": "cartoleria", "cash": 80, "resp": 30, "steps": [
		{"t": "talk", "lines": ["NOVA: Le Alte sono un museo a cielo aperto, ma metà dei muri sono ancora grigi.",
			"NOVA: Ti ho segnato dei muri sulla mappa: bombolette gialle. Tienine premuto E davanti.",
			"NOVA: Fanne tre. E occhio a chi guarda: la Locale non apprezza l'arte."]},
		{"t": "tags", "n": 3, "text": "Tagga 3 muri nuovi (spray sulla mappa)"},
		{"t": "goto", "at": "cartoleria", "text": "Torna da Nova in Via Volta"},
		{"t": "talk", "lines": ["NOVA: Li ho visti. Roba seria. Adesso il quartiere sa che ci sei."]},
	]},
	{"id": "m3", "title": "Giro delle Alte", "giver": "krux", "at": "aggip", "cash": 200, "resp": 40, "steps": [
		{"t": "talk", "lines": ["KRUX: Ehi, la leggenda del villaggio. Dicono che guidi bene.",
			"KRUX: Il giro delle Alte: Stazione, Ceccato, Volta, Trieste, Milano e ritorno. Due minuti e mezzo.",
			"KRUX: Prendi una macchina. Le Alte hanno le vie a scacchiera: perfette per la scuola guida, e per noi."]},
		{"t": "car", "text": "Sali in un'auto (F)"},
		{"t": "race", "time": 150.0, "text": "Giro delle Alte: passa tutti i checkpoint", "cps": [
			Vector2(-75, 200), Vector2(55, 281), Vector2(161, 350), Vector2(46, 206), Vector2(123, 92), Vector2(191, -7),
			Vector2(151, -86), Vector2(-49, -199), Vector2(-182, 1), Vector2(-75, 200)]},
		{"t": "talk", "lines": ["KRUX: Ok, ok. Non male. Sabato ti presento quelli di Arzignano."]},
	]},
	{"id": "m4", "title": "Il compressore di Ceccato", "giver": "zio", "at": "fabbrica", "cash": 150, "resp": 50, "steps": [
		{"t": "talk", "lines": ["ZIO BEPI: Qua c'era la fabbrica. Pietro Ceccato, 1937: compressori, motori, il villaggio intero.",
			"ZIO BEPI: Il bar, la mensa, la squadra, la banda: tutto suo. Mio padre ci ha lavorato trent'anni.",
			"ZIO BEPI: La Pro Loco fa una mostra. Nel capannone ci sono ancora tre pezzi originali: recuperali."]},
		{"t": "pickups", "n": 3, "around": "fabbrica", "r": 38.0, "text": "Recupera i 3 pezzi Ceccato nella fabbrica"},
		{"t": "goto", "at": "piazza", "text": "Porta i pezzi a Zio Bepi in Piazza San Paolo"},
		{"t": "talk", "lines": ["ZIO BEPI: Guarda qua: la targhetta CECCATO. Questa la mettiamo in vetrina alla mostra.",
			"ZIO BEPI: Sai che la chiesa l'hanno costruita gli operai stessi? Il villaggio è nato così: insieme."]},
	]},
	{"id": "m5", "title": "Fuga dalla Locale", "giver": "krux", "at": "aggip", "cash": 300, "resp": 60, "steps": [
		{"t": "talk", "lines": ["KRUX: Scommessa: prendi la Volante parcheggiata qua dietro e la porti all'Autofficina King.",
			"KRUX: Ma prima ti devi scrollare di dosso tutta la Locale. Nessuno ti deve seguire."]},
		{"t": "spawn_car", "kind": "police", "near": "aggip"},
		{"t": "car", "kind": "police", "text": "Sali sulla Volante (F)"},
		{"t": "lose_heat", "text": "Seminali! Esci dal loro raggio"},
		{"t": "goto", "at": "officina", "text": "Porta la Volante all'Autofficina King", "car": true},
		{"t": "talk", "lines": ["KRUX: Leggenda. Il meccanico la rivernicia e domani torna come nuova. Forse."]},
	]},
	{"id": "m6", "title": "Notte Afro", "giver": "kofi", "at": "parchetto", "cash": 250, "resp": 80, "steps": [
		{"t": "talk", "lines": ["DJ KOFI: Stasera al parchetto: Afro Night per tutto il quartiere. Bangla, Ghana, Veneto, tutti.",
			"DJ KOFI: Le casse sono da Quagliotto Radio Tivù, vicino alla piazza. Prendi un furgone e portale qui.",
			"DJ KOFI: Due minuti: la gente sta già arrivando."]},
		{"t": "car", "text": "Sali in un'auto (F)"},
		{"t": "goto", "at": "radio_tv", "text": "Carica le casse da Quagliotto Radio Tivù", "car": true},
		{"t": "goto", "at": "parchetto", "text": "Porta le casse al parchetto", "time": 120.0, "car": true},
		{"t": "party", "at": "parchetto"},
		{"t": "talk", "lines": ["DJ KOFI: Senti che roba! Le Alte non dormono mai.",
			"ZIO BEPI: Ciò, sei diventato il re delle Alte. Il villaggio è fiero di te."]},
	]},
]

var game: Node3D
var current := {}               ## mission dict being played
var step := -1
var _st := {}                   ## step state
var _givers := {}               ## mission id -> {ped, ring}
var _talk_q: Array = []
var _talk_t := 0.0
var _marker: Node3D             ## target ring
var _rng := RandomNumberGenerator.new()
var _t := 0.0


func start() -> void:
	_rng.randomize()
	_marker = _ring(Color("#ffd23f"), 3.2)
	_marker.visible = false
	add_child(_marker)


func debug_line() -> String:
	return "%s step %d" % [current.get("id", "-"), step]


func _ring(col: Color, r: float) -> Node3D:
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = r - 0.25
	tm.outer_radius = r
	tm.rings = 32
	tm.ring_segments = 6
	mi.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.albedo_color.a = 0.85
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	mi.position.y = 0.15
	n.add_child(mi)
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r * 0.9
	cm.bottom_radius = r
	cm.height = 22.0
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(col, 0.12)
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.mesh.surface_set_material(0, bm)
	beam.position.y = 11.0
	n.add_child(beam)
	return n


func _pos(key: Variant) -> Vector3:
	var v: Vector2 = SPOTS[key] if key is String else key
	return Vector3(v.x, game.ow.height(v.x, v.y), v.y)


func _next_missions() -> Array:
	var out: Array = []
	for m: Dictionary in MISSIONS:
		if not game.missions_done.has(m.id):
			out.append(m)
			if out.size() >= 2:   # the next two are open at any time
				break
	return out


func blips() -> Array:
	var out: Array = []
	if current.is_empty():
		for m: Dictionary in _next_missions():
			var v: Vector2 = SPOTS[m.at]
			out.append([v, Color("#ffd23f"), "mission"])
	elif _marker.visible:
		out.append([Vector2(_marker.global_position.x, _marker.global_position.z), Color("#ffd23f"), "mission"])
	for p in _st.get("pickups", []):
		if is_instance_valid(p):
			out.append([Vector2(p.global_position.x, p.global_position.z), Color("#25c8ff"), "mission"])
	return out


func prompt() -> String:
	if not current.is_empty() or game.car:
		return ""
	for m: Dictionary in _next_missions():
		if _pos(m.at).distance_to(game.player.global_position) < 3.5:
			return "E  Parla con %s · %s" % [CAST[m.giver].name, m.title]
	return ""


func _process(delta: float) -> void:
	if game == null or game.player == null:
		return
	_t += delta
	_update_givers()
	_run_talk(delta)
	if current.is_empty():
		_hud("")
		if game.car == null and Input.is_action_just_pressed("interact"):
			for m: Dictionary in _next_missions():
				if _pos(m.at).distance_to(game.player.global_position) < 3.5:
					_begin(m)
					break
		return
	_run_step(delta)


func _hud(t: String) -> void:
	var h: Node = game.sys("hud")
	if h:
		h.mission_text(t)


# ------------------------------------------------------------------ givers

func _update_givers() -> void:
	if int(_t * 2.0) == int((_t - get_process_delta_time()) * 2.0):
		return
	var open := _next_missions() if current.is_empty() else []
	var want := {}
	for m: Dictionary in open:
		if _pos(m.at).distance_to(game.player_pos()) < 140.0 and game.ow.ready_at(_pos(m.at)):
			want[m.id] = m
	for id in _givers.keys():
		if not want.has(id):
			var g: Dictionary = _givers[id]
			if is_instance_valid(g.ped):
				game.sys("peds").peds.erase(g.ped)
				g.ped.queue_free()
			if is_instance_valid(g.ring):
				g.ring.queue_free()
			_givers.erase(id)
	for id in want:
		if _givers.has(id):
			continue
		var m: Dictionary = want[id]
		var p := _pos(m.at)
		var ring := _ring(Color("#ffd23f"), 1.4)
		add_child(ring)
		ring.global_position = p
		var ped = game.sys("peds").make_ped(p + Vector3(0.8, 0, 0.8), Vector3(0, 0, 1), CAST[m.giver].look)
		ped.mode = "hang"
		ped.keep = true
		ped.face_to = p
		var tag := Label3D.new()
		tag.text = CAST[m.giver].name
		tag.font = load("res://assets/fonts/ula/Bungee-Regular.ttf")
		tag.font_size = 48
		tag.pixel_size = 0.006
		tag.modulate = Color("#ffd23f")
		tag.outline_size = 10
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.position = Vector3(0, 2.25, 0)
		tag.no_depth_test = true
		ped.add_child(tag)
		_givers[id] = {"ped": ped, "ring": ring}


# ------------------------------------------------------------------ flow

func _begin(m: Dictionary) -> void:
	current = m
	step = -1
	Sounds.play("mission_start")
	game.notify.emit(str(m.title).to_upper() + "|" + CAST[m.giver].name, "big")
	_update_givers()
	_advance()


func _advance() -> void:
	_cleanup_step()
	step += 1
	if step >= current.steps.size():
		_complete()
		return
	var s: Dictionary = current.steps[step]
	_st = {"t": 0.0}
	match str(s.t):
		"talk":
			_talk_q = (s.lines as Array).duplicate()
			_talk_t = 0.0
		"goto":
			_marker.visible = true
			_marker.global_position = _pos(s.at)
			if s.has("time"):
				_st["left"] = float(s.time)
		"race":
			_st["i"] = 0
			_st["left"] = float(s.time)
			_marker.visible = true
			_marker.global_position = _pos(s.cps[0])
		"tags":
			_st["base"] = game.tags_done.size()
		"pickups":
			var items: Array = []
			var c := _pos(s.around)
			for k in int(s.n):
				var ang := TAU * k / float(s.n) + _rng.randf() * 0.6
				var p := c + Vector3(cos(ang), 0, sin(ang)) * _rng.randf_range(10.0, float(s.r))
				p.y = game.ow.height(p.x, p.z) + 0.6
				items.append(_pickup(p))
			_st["pickups"] = items
		"spawn_car":
			var p := _pos(s.near) + Vector3(8, 0.6, 6)
			var c: RigidBody3D = game.spawn_car(str(s.kind), Transform3D(Basis(), p))
			c.handbrake = true
			c.set_meta("mission", true)
			_advance()
			return
		"party":
			_party(_pos(s.at))
			_advance()
			return
		"lose_heat":
			if game.sys("police"):
				game.sys("police").crime("police_car", game.player_pos())


func _cleanup_step() -> void:
	_marker.visible = false
	for p in _st.get("pickups", []):
		if is_instance_valid(p):
			p.queue_free()


func _complete() -> void:
	var m := current
	current = {}
	step = -1
	_hud("")
	game.missions_done[m.id] = true
	Sounds.play("mission_pass")
	game.notify.emit("MISSIONE COMPIUTA|%s  ·  +€%d  +%d rispetto" % [m.title, m.cash, m.resp], "big")
	game.add_money(int(m.cash), "")
	game.add_respect(int(m.resp), "")
	game.save()
	if game.missions_done.size() == MISSIONS.size():
		await get_tree().create_timer(5.0).timeout
		game.notify.emit("RE DELLE ALTE|Hai finito la storia. Le Alte sono tue: tagga, guida, vivi.", "big")


func fail(why: String) -> void:
	if current.is_empty():
		return
	_cleanup_step()
	var m := current
	current = {}
	step = -1
	_talk_q.clear()
	_hud("")
	Sounds.play("mission_fail")
	if why != "":
		game.notify.emit("MISSIONE FALLITA|%s · %s" % [m.title, why], "big")


func _run_talk(delta: float) -> void:
	if _talk_q.is_empty():
		return
	_talk_t -= delta
	if _talk_t <= 0.0 or Input.is_action_just_pressed("interact") and _talk_t < 3.3:
		var line: String = _talk_q.pop_front()
		game.notify.emit(line, "talk")
		_talk_t = 3.8
		if _talk_q.is_empty():
			_st["talk_done_at"] = _st.get("t", 0.0) + 3.8


func _run_step(delta: float) -> void:
	var s: Dictionary = current.steps[step]
	_st["t"] = float(_st.get("t", 0.0)) + delta
	var pp: Vector3 = game.player_pos()
	var title := "%s\n" % str(current.title).to_upper()
	match str(s.t):
		"talk":
			_hud(title)
			if _talk_q.is_empty() and _st.t >= float(_st.get("talk_done_at", 0.0)):
				_advance()
		"car":
			_hud(title + str(s.text))
			if game.car and (not s.has("kind") or str(game.car.get_meta("kind", "")) == str(s.kind)):
				_advance()
		"goto":
			var txt := title + str(s.text)
			if _st.has("left"):
				_st.left -= delta
				txt += "   ⏱ %d s" % int(ceil(_st.left))
				if _st.left <= 0.0:
					fail("Tempo scaduto")
					return
			if s.get("car", false) and game.car == null:
				txt += "\n(in auto)"
			_hud(txt)
			if Vector2(pp.x, pp.z).distance_to(Vector2(_marker.global_position.x, _marker.global_position.z)) < 4.5 \
					and (not s.get("car", false) or game.car != null):
				if game.car:
					game.car.brake = 1.0
				_advance()
		"race":
			_st.left -= delta
			var cps: Array = s.cps
			_hud(title + "%s   %d/%d   ⏱ %d s" % [s.text, int(_st.i), cps.size(), int(ceil(_st.left))])
			if _st.left <= 0.0:
				fail("Tempo scaduto")
				return
			if game.car == null:
				fail("Sei sceso dall'auto")
				return
			if Vector2(pp.x, pp.z).distance_to(cps[_st.i]) < 9.0:
				_st.i += 1
				Sounds.play("cash", -10.0)
				if _st.i >= cps.size():
					_advance()
					return
				_marker.global_position = _pos(cps[_st.i])
		"tags":
			var got: int = game.tags_done.size() - int(_st.base)
			_hud(title + "%s   %d/%d" % [s.text, got, s.n])
			if got >= int(s.n):
				_advance()
		"pickups":
			var items: Array = _st.pickups
			var left := 0
			for p in items:
				if is_instance_valid(p):
					left += 1
					p.rotation.y += delta * 2.0
					if p.global_position.distance_to(pp) < 1.8 and game.car == null:
						Sounds.play("cash", -6.0)
						game.notify.emit("Pezzo Ceccato recuperato", "mission")
						p.queue_free()
						left -= 1
			_hud(title + "%s   %d/%d" % [s.text, int(s.n) - left, s.n])
			if left == 0:
				_advance()
		"lose_heat":
			var pol: Node = game.sys("police")
			_hud(title + "%s   (calore %d)" % [s.text, pol.level if pol else 0])
			if pol == null or pol.level == 0:
				_advance()


func _pickup(p: Vector3) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	n.global_position = p
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.22
	cm.bottom_radius = 0.28
	cm.height = 0.5
	mi.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#c0392b")
	m.metallic = 0.6
	m.roughness = 0.35
	m.emission_enabled = true
	m.emission = Color("#ff6a1a")
	m.emission_energy_multiplier = 0.6
	mi.material_override = m
	n.add_child(mi)
	var l := Label3D.new()
	l.text = "CECCATO"
	l.font = load("res://assets/fonts/ula/Bungee-Regular.ttf")
	l.font_size = 40
	l.pixel_size = 0.004
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y = 0.6
	l.modulate = Color("#25c8ff")
	n.add_child(l)
	return n


## Afro night at the park: a crowd that dances, music on, string lights.
func _party(c: Vector3) -> void:
	var root := Node3D.new()
	root.name = "Party"
	add_child(root)
	root.global_position = c
	var peds: Node = game.sys("peds")
	for i in 16:
		var ang := TAU * i / 16.0
		var p := c + Vector3(cos(ang), 0, sin(ang)) * _rng.randf_range(3.0, 7.0)
		p.y = game.ow.height(p.x, p.z)
		var d = peds.make_ped(p, c - p)
		d.mode = "hang"
		d.keep = true
		d.face_to = c
		d.line = ["Questa è Le Alte!", "Kofi alza il volume!", "Balla, fra'!", "Ciò, che festa!"][i % 4]
		d.set_meta("dance", true)
	var st := "res://assets/audio/ula/music/radio_afro.ogg"
	if ResourceLoader.exists(st):
		var a := AudioStreamPlayer3D.new()
		a.stream = load(st)
		a.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
		a.unit_size = 14.0
		a.max_distance = 160.0
		root.add_child(a)
		a.play()
	for k in 4:
		var l := OmniLight3D.new()
		l.light_color = [Color("#ff2a6a"), Color("#25c8ff"), Color("#ffd23f"), Color("#3cff6e")][k]
		l.light_energy = 3.0
		l.omni_range = 12.0
		l.position = Vector3(cos(k * PI / 2) * 5.0, 4.0, sin(k * PI / 2) * 5.0)
		root.add_child(l)
