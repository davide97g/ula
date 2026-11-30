extends Node
## ULA entry: title screen, loading, then the open world (scripts/ula/ula_game.gd).
##
## Test flags (after `--`): --play (skip the title)  --hour <0..24>  --quit-after <s>
##   --shot <path.png> [--shot-at <s>]  --autotest (scripted walk + car, prints [test] lines)

const UlaGame := preload("res://scripts/ula/ula_game.gd")
const Title := preload("res://scripts/ula/title.gd")
const SoundLib := preload("res://scripts/audio/sound_lib.gd")

var game: Node3D
var title: CanvasLayer
var _load_layer: CanvasLayer
var _load_bar: ProgressBar
var _load_label: Label
var _args := {}
var _t := 0.0


func _ready() -> void:
	_args = _parse_args()
	print("[ula] args ", _args)
	SoundLib.ensure_buses()
	if _args.has("play") or _args.has("autotest") or not ResourceLoader.exists("res://scripts/ula/title.gd"):
		_start.call_deferred()
	else:
		title = Title.new()
		add_child(title)
		title.start_pressed.connect(func() -> void:
			title.queue_free()
			title = null
			_start())


static func _parse_args() -> Dictionary:
	var out := {}
	var a := OS.get_cmdline_user_args()
	if OS.has_feature("web"):   # ?play&hour=22&autotest  -> --play --hour 22 --autotest
		var q := str(JavaScriptBridge.eval("window.location.search", true)).trim_prefix("?")
		for part in q.split("&", false):
			var kv := part.split("=")
			a.append("--" + kv[0])
			if kv.size() > 1:
				a.append(kv[1].uri_decode())
	var i := 0
	while i < a.size():
		var k := a[i]
		if k.begins_with("--"):
			k = k.substr(2)
			if i + 1 < a.size() and not a[i + 1].begins_with("--"):
				out[k] = a[i + 1]
				i += 1
			else:
				out[k] = true
		i += 1
	return out


func _start() -> void:
	_loading_ui()
	game = UlaGame.new()
	game.name = "Game"
	add_child(game)
	game.loading.connect(func(f: float, l: String) -> void:
		_load_bar.value = f * 100.0
		_load_label.text = l.to_upper())
	var t0 := Time.get_ticks_msec()
	await game.setup(_args)
	print("[ula] ready in %d ms" % (Time.get_ticks_msec() - t0))
	_load_layer.queue_free()
	if _args.has("tour"):
		var tr: Node = load("res://scripts/debug/tour.gd").new()
		tr.game = game
		add_child(tr)
	if _args.has("mtest"):
		var mt: Node = load("res://tests/mission_test.gd").new()
		mt.game = game
		add_child(mt)
	if _args.has("autotest"):
		var at: Node = load("res://tests/autotest.gd").new()
		at.game = game
		add_child(at)


func _loading_ui() -> void:
	_load_layer = CanvasLayer.new()
	_load_layer.layer = 50
	add_child(_load_layer)
	var bg := ColorRect.new()
	bg.color = Color("#0b0a0f")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_load_layer.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.custom_minimum_size = Vector2(620, 120)
	box.position = Vector2(-310, -60)
	_load_layer.add_child(box)
	var t := Label.new()
	t.text = "ULA · UNDERGROUND LE ALTE"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 34)
	t.add_theme_color_override("font_color", Color("#ff2a6a"))
	box.add_child(t)
	_load_bar = ProgressBar.new()
	_load_bar.custom_minimum_size = Vector2(620, 14)
	_load_bar.show_percentage = false
	box.add_child(_load_bar)
	_load_label = Label.new()
	_load_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_load_label.add_theme_color_override("font_color", Color("#e8e4da"))
	box.add_child(_load_label)


func _process(delta: float) -> void:
	_t += delta
	if _args.has("quit-after") and _t > float(_args["quit-after"]):
		get_tree().quit()
	if _args.has("shot") and game and game.player and _t > float(_args.get("shot-at", 20.0)) and not has_meta("shot"):
		set_meta("shot", true)
		var img := get_viewport().get_texture().get_image()
		img.save_png(str(_args["shot"]))
		print("[shot] ", _args["shot"])
