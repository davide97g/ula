extends CanvasLayer
## Title screen: a wall full of pieces, the ULA logo, the beat of Radio Alte, the controls.
## Enter / click / gamepad A starts.

signal start_pressed

const PIECES := ["piece_00", "piece_01", "piece_02", "piece_03", "tag_00", "tag_02", "tag_05", "tag_07", "tag_10", "tag_03"]

var _music: AudioStreamPlayer
var _t := 0.0
var _press: Label
var _logo: TextureRect
var _started := false


func _ready() -> void:
	layer = 40
	var bg := ColorRect.new()
	bg.color = Color("#14121a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var wall := Control.new()
	wall.set_anchors_preset(Control.PRESET_FULL_RECT)
	wall.modulate = Color(1, 1, 1, 0.38)
	add_child(wall)
	var rng := RandomNumberGenerator.new()
	rng.seed = 36075
	for i in 18:
		var p := "res://assets/graffiti/%s.png" % PIECES[i % PIECES.size()]
		if not ResourceLoader.exists(p):
			continue
		var tr := TextureRect.new()
		tr.texture = load(p)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var w := rng.randf_range(380, 640)
		tr.size = Vector2(w, w * 0.5)
		tr.position = Vector2((i % 6) * 330 - 80 + rng.randf_range(-40, 40), (i / 6) * 360 - 60 + rng.randf_range(-40, 40))
		tr.rotation = rng.randf_range(-0.12, 0.12)
		wall.add_child(tr)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.35)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_logo = TextureRect.new()
	if ResourceLoader.exists("res://assets/graffiti/logo_ula.png"):
		_logo.texture = load("res://assets/graffiti/logo_ula.png")
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_logo.size = Vector2(1100, 550)
	_logo.position = Vector2(-550, 40)
	_logo.pivot_offset = Vector2(550, 275)
	add_child(_logo)
	_press = _label("res://assets/fonts/ula/Bungee-Regular.ttf", 36, Color("#ffd23f"))
	_press.text = "PREMI INVIO PER ENTRARE ALLE ALTE"
	_press.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_press.position = Vector2(-700, -330)
	_press.size = Vector2(1400, 50)
	add_child(_press)
	var help := _label("res://assets/fonts/ula/PermanentMarker-Regular.ttf", 24, Color("#f4f1e8"))
	help.text = "WASD muoviti · Mouse guarda · Shift corri · Spazio salta · F sali/scendi · Click pugno · E interagisci / tagga · C vista (spalla, prima persona, larga)\nIn auto: WASD guida · Spazio freno a mano · Shift nitro · , . radio · C camera · R raddrizza · M mappa"
	help.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	help.position = Vector2(-900, -240)
	help.size = Vector2(1800, 90)
	add_child(help)
	var cred := _label("res://assets/fonts/ula/Bungee-Regular.ttf", 15, Color(1, 1, 1, 0.55))
	cred.text = "Le Alte, Montecchio Maggiore · mappa © OpenStreetMap contributors · rilievo AWS Terrain Tiles · musica originale generata"
	cred.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	cred.position = Vector2(-900, -60)
	cred.size = Vector2(1800, 30)
	add_child(cred)
	_music = AudioStreamPlayer.new()
	var mp := "res://assets/audio/ula/music/radio_alte_drill.ogg"
	if ResourceLoader.exists(mp):
		_music.stream = load(mp)
		_music.volume_db = -6.0
		add_child(_music)
		_music.play()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _label(f: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", load(f) if ResourceLoader.exists(f) else ThemeDB.fallback_font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 8)
	l.add_theme_color_override("font_outline_color", Color("#0b0a0f"))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _process(delta: float) -> void:
	_t += delta
	var beat := pow(maxf(0.0, sin(_t * PI * 142.0 / 60.0)), 8.0)
	_logo.scale = Vector2.ONE * (1.0 + beat * 0.025)
	_press.modulate.a = 0.55 + 0.45 * sin(_t * 3.0)


func _input(e: InputEvent) -> void:
	if _started:
		return
	var go := false
	if e is InputEventKey and e.pressed and e.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		go = true
	if e is InputEventMouseButton and e.pressed:
		go = true
	if e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_A:
		go = true
	if go:
		_started = true
		if _music:
			var tw := create_tween()
			tw.tween_property(_music, "volume_db", -40.0, 0.8)
		start_pressed.emit()
