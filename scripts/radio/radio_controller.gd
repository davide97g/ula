extends Node
## Client-side radio: pairing with Cassette, the saved token (user://radio.cfg), talking to the
## authority through network.gd (server when connected, local otherwise), the listener
## (radio_player.gd), artwork and the lyrics timeline. radio_ui.gd is a pure view on top.
##
## Flags (cmdline after `--`, or URL query on the web):
##   --cassette-url URL / ?cassette=URL   Cassette base URL (default https://cassette.davideghiotto.it)
##   --radio-autoenable / ?radio=auto     press "Accendi Radio" once ready (test aid; token not saved)
##   --radio-log                          print sync info every second
##   --radio-test "skip@20,disable@45,quit@50"   scripted actions (seconds since start)
##   ?testmute=1                          web tests: audio element at volume 0 (still "playing")

const CassetteClient := preload("res://scripts/radio/cassette_client.gd")
const RadioPlayer := preload("res://scripts/radio/radio_player.gd")
const Network := preload("res://scripts/net/network.gd")

signal changed                          ## phase / pairing / station changed
signal track_changed(track: Dictionary)
signal artwork_changed(tex: Texture2D)  ## null = no artwork

enum Phase { OFF, PAIRING, CONNECTING, ON }

const CONFIG_PATH := "user://radio.cfg"
const CONNECT_TIMEOUT := 25.0
const ART_SIZE := 192

var phase := Phase.OFF
var state := {}
var pair_code := ""
var approve_url := ""
var pair_popup_opened := false          ## web: the Cassette tab opened by itself
var pair_error := ""
var artwork: Texture2D
var volume := 0.8
var muted := false
var player: RadioPlayer
var client: CassetteClient

var _net: Network
var _hud: CanvasLayer
var _token := ""
var _args := {}
var _gen := 0
var _web_pair_pending := false
var _poll_token := ""
var _poll_interval := 2.0
var _poll_at := 0.0
var _pair_expires := 0.0
var _claiming := false
var _connect_since := 0.0
var _persist := true
var _no_open := false
var _autoenable := false
var _auto_wait := 1.0
var _tests: Array = []
var _t := 0.0
var _log := false
var _log_accum := 0.0
var _debug_js := false
var _debug_accum := 0.0
var _track_id := ""
var _art_url := ""
var _save_timer: Timer


func setup(net: Node, hud: CanvasLayer) -> void:
	_net = net as Network
	_hud = hud


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_args = Network.parse_args()
	client = CassetteClient.new(str(_args.get("cassette-url", _args.get("cassette", ""))))
	client.name = "Cassette"
	add_child(client)
	player = RadioPlayer.new()
	player.name = "Player"
	add_child(player)
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.6
	_save_timer.timeout.connect(_save)
	add_child(_save_timer)

	_autoenable = _args.has("radio-autoenable") or str(_args.get("radio", "")) == "auto"
	_log = _args.has("radio-log")
	_debug_js = OS.has_feature("web") and (_log or _autoenable or _args.has("radio-debug"))
	_persist = not _autoenable
	_no_open = _autoenable or DisplayServer.get_name() == "headless"
	for part in str(_args.get("radio-test", "")).split(",", false):
		var kv := part.split("@")
		if kv.size() == 2:
			_tests.append([kv[1].to_float(), kv[0]])
	if _persist:
		_load()
	player.force_silent = _args.has("testmute")
	player.set_volume(volume, muted)

	if _net:
		_net.radio_state_changed.connect(_on_state)
		_net.radio_enable_result.connect(_on_enable_result)
		if _net.radio_state.get("on", false):
			_on_state(_net.radio_state)


# --- public API (UI) ------------------------------------------------------------

## "Accendi Radio". Call straight from the click handler: on the web it opens the Cassette tab.
func press_power() -> void:
	if phase != Phase.OFF:
		return
	if not _token.is_empty():
		_enable()
	else:
		_start_pairing(true)


func reopen_cassette() -> void:
	if not approve_url.is_empty():
		CassetteClient.open_url(approve_url)
		pair_popup_opened = true


func cancel_pairing() -> void:
	if phase != Phase.PAIRING:
		return
	_gen += 1
	_web_pair_pending = false
	_poll_token = ""
	phase = Phase.OFF
	changed.emit()


func skip() -> void:
	if phase == Phase.ON and _net:
		_net.radio_skip()


func turn_off() -> void:
	if _net and phase in [Phase.ON, Phase.CONNECTING]:
		_net.radio_disable()
	if phase == Phase.CONNECTING:
		phase = Phase.OFF
		changed.emit()


func set_volume(v: float) -> void:
	volume = clampf(v, 0.0, 1.0)
	if volume > 0.0 and muted:
		muted = false
	player.set_volume(volume, muted)
	_save_timer.start()


func toggle_mute() -> void:
	muted = not muted
	player.set_volume(volume, muted)
	_save_timer.start()


func track() -> Dictionary:
	return state.get("track", {}) if state.get("on", false) else {}


func position() -> float:
	return player.position


## Synced lyric lines [{timeMs, text}] or [] (plain lyrics can't be timed: not shown).
func synced_lyrics() -> Array:
	var l: Variant = track().get("lyrics")
	if typeof(l) == TYPE_DICTIONARY and typeof(l.get("synced")) == TYPE_ARRAY:
		return l.synced
	return []


func server_now() -> float:
	return _net.server_time_ms() if _net else Time.get_ticks_usec() / 1000.0


func has_saved_token() -> bool:
	return not _token.is_empty()


# --- pairing --------------------------------------------------------------------

func _start_pairing(open_now: bool) -> void:
	_gen += 1
	var g := _gen
	phase = Phase.PAIRING
	pair_code = ""
	approve_url = ""
	pair_error = ""
	pair_popup_opened = false
	_poll_token = ""
	_claiming = false
	_pair_expires = _now() + 30.0
	changed.emit()
	if OS.has_feature("web") and open_now and client.web_begin_pair():
		_web_pair_pending = true
		return
	var r := await client.pair()
	if g != _gen:
		return
	if r.code != 200 or typeof(r.body) != TYPE_DICTIONARY:
		_pair_failed("Cassette non raggiungibile (%s)" % (str(r.code) if r.code else r.error))
		return
	_got_pair(r.body)
	if open_now and not _no_open and not OS.has_feature("web"):
		CassetteClient.open_url(approve_url)
		pair_popup_opened = true
		changed.emit()


func _got_pair(d: Dictionary) -> void:
	pair_code = str(d.get("code", ""))
	approve_url = str(d.get("approveUrl", ""))
	_poll_token = str(d.get("pollToken", ""))
	_poll_interval = clampf(float(d.get("interval", 2)), 1.0, 10.0)
	_pair_expires = _now() + clampf(float(d.get("expiresIn", 600)), 30.0, 3600.0)
	_poll_at = _now() + _poll_interval
	_say("pairing code %s, approve at %s" % [pair_code, approve_url])
	changed.emit()


func _pair_failed(text: String) -> void:
	_gen += 1
	_web_pair_pending = false
	_poll_token = ""
	phase = Phase.OFF
	pair_error = text
	_toast(text)
	changed.emit()


func _pairing_tick() -> void:
	if _web_pair_pending:
		var res := client.web_pair_result()
		match str(res.get("state", "")):
			"ok":
				_web_pair_pending = false
				pair_popup_opened = bool(res.get("popup", false))
				_got_pair(res.data)
			"error":
				_web_pair_pending = false
				_pair_failed("Cassette non raggiungibile")
				return
	if _now() > _pair_expires:
		_pair_failed("Codice scaduto: riprova")
		return
	if not _poll_token.is_empty() and not _claiming and _now() >= _poll_at:
		_claim()


func _claim() -> void:
	_claiming = true
	var g := _gen
	var r := await client.claim(_poll_token)
	_claiming = false
	if g != _gen or phase != Phase.PAIRING:
		return
	_poll_at = _now() + _poll_interval
	var body: Dictionary = r.body if typeof(r.body) == TYPE_DICTIONARY else {}
	if r.code == 200 and str(body.get("status", "")) == "approved" and str(body.get("radioToken", "")) != "":
		_token = str(body.radioToken)
		_save()
		_say("paired")
		_enable()
	elif r.code == 410:
		_pair_failed("Autorizzazione annullata" if str(body.get("status", "")) == "denied" else "Codice scaduto: riprova")
	# 202 pending / network hiccup: keep polling


func _enable() -> void:
	_gen += 1
	phase = Phase.CONNECTING
	_connect_since = _now()
	changed.emit()
	if _net:
		_net.radio_enable(_token)


# --- authority feedback ---------------------------------------------------------

func _on_enable_result(ok: bool, reason: String, token_rejected: bool) -> void:
	if ok:
		return
	_say("enable failed: %s (rejected=%s)" % [reason, token_rejected])
	if token_rejected:
		_token = ""
		_save()
		_toast("La radio va ricollegata a Cassette")
		_start_pairing(false)  # no gesture here: the panel offers "Apri Cassette"
	else:
		if phase == Phase.CONNECTING:
			phase = Phase.OFF
			changed.emit()
		_toast(reason)


func _on_state(st: Dictionary) -> void:
	state = st
	player.set_state(st)
	var before := phase
	if st.get("on", false) and not track().is_empty():
		phase = Phase.ON
	elif st.get("on", false) or st.get("loading", false):
		if phase != Phase.PAIRING:
			phase = Phase.CONNECTING
			if before != Phase.CONNECTING:
				_connect_since = _now()
	elif phase in [Phase.ON, Phase.CONNECTING]:
		phase = Phase.OFF
	var id := str(track().get("id", ""))
	if id != _track_id:
		_track_id = id
		track_changed.emit(track())
		_load_artwork(str(track().get("artworkUrl", "")))
	changed.emit()


func _load_artwork(url: String) -> void:
	_art_url = url
	if url.is_empty():
		artwork = null
		artwork_changed.emit(null)
		return
	var r := await client.fetch_bytes(url)
	if url != _art_url:
		return
	var img := _decode_image(r.raw) if r.code == 200 else null
	artwork = ImageTexture.create_from_image(_round(img)) if img else null
	artwork_changed.emit(artwork)


static func _decode_image(b: PackedByteArray) -> Image:
	if b.size() < 12:
		return null
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if b[0] == 0x89 and b[1] == 0x50:
		err = img.load_png_from_buffer(b)
	elif b[0] == 0xFF and b[1] == 0xD8:
		err = img.load_jpg_from_buffer(b)
	elif b.slice(0, 4).get_string_from_ascii() == "RIFF" and b.slice(8, 12).get_string_from_ascii() == "WEBP":
		err = img.load_webp_from_buffer(b)
	return img if err == OK and not img.is_empty() else null


## Square-crop, resize and round the corners (the UI shows it at ~84 px).
static func _round(src: Image) -> Image:
	var img := src.duplicate() as Image
	img.convert(Image.FORMAT_RGBA8)
	var s := mini(img.get_width(), img.get_height())
	img = img.get_region(Rect2i((img.get_width() - s) / 2, (img.get_height() - s) / 2, s, s))
	img.resize(ART_SIZE, ART_SIZE, Image.INTERPOLATE_LANCZOS)
	var r := ART_SIZE * 0.15
	for y in ART_SIZE:
		for x in ART_SIZE:
			var cx := clampf(x + 0.5, r, ART_SIZE - r)
			var cy := clampf(y + 0.5, r, ART_SIZE - r)
			var d := Vector2(x + 0.5 - cx, y + 0.5 - cy).length()
			if d > r - 1.0:
				var c := img.get_pixel(x, y)
				c.a *= clampf(r - d, 0.0, 1.0)
				img.set_pixel(x, y, c)
	return img


# --- frame ----------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	if phase == Phase.PAIRING:
		_pairing_tick()
	elif phase == Phase.CONNECTING and _now() - _connect_since > CONNECT_TIMEOUT:
		phase = Phase.OFF
		_toast("La radio non risponde, riprova")
		changed.emit()
	player.update(server_now())
	_test_tick(delta)
	if _log:
		_log_accum += delta
		if _log_accum >= 1.0:
			_log_accum -= 1.0
			print("[radio %s] %s" % [_net.player_name() if _net else "-", JSON.stringify(debug_info())])
	if _debug_js:
		_debug_accum += delta
		if _debug_accum >= 0.1:
			_debug_accum = 0.0
			JavaScriptBridge.eval("window.ciamRadioInfo = %s" % JSON.stringify(debug_info()), true)


func debug_info() -> Dictionary:
	var wall := Time.get_unix_time_from_system()
	var ci: Dictionary = _net.clock_info() if _net else {}
	return {
		"wall": snappedf(wall, 0.001),
		"phase": Phase.keys()[phase],
		"on": state.get("on", false),
		"track": str(track().get("id", "")),
		"status": RadioPlayer.Status.keys()[player.status],
		"target": snappedf(player.target, 0.001),
		"pos": snappedf(player.position, 0.001),
		"anchor": snappedf(wall - player.target, 0.001),
		"drift": snappedf(player.drift, 0.001),
		"seeks": player.seeks,
		"rtt": snappedf(float(ci.get("rtt", 0.0)), 0.01),
		"offset": snappedf(float(ci.get("offset", 0.0)), 0.01),
		"queue": "%d/%d" % [int(state.get("queuePosition", 0)), int(state.get("queueLength", 0))],
		"code": pair_code,
	}


func _test_tick(delta: float) -> void:
	if _autoenable and phase == Phase.OFF and _net:
		var go := false
		if _args.has("connect"):
			go = _net.is_in_session() and _net.clock_synced()
		else:
			go = _net.mode == Network.Mode.OFFLINE or _net.mode == Network.Mode.HOST
		if go:
			_auto_wait -= delta
			if _auto_wait <= 0.0:
				_autoenable = false
				_say("autoenable")
				press_power()
	while not _tests.is_empty() and _t >= _tests[0][0]:
		var action: String = _tests.pop_front()[1]
		_say("test action: " + action)
		match action:
			"skip": skip()
			"disable": turn_off()
			"enable": press_power()
			"leave":
				if _net:
					_net.leave("test")
			"quit": get_tree().quit()


# --- persistence / helpers --------------------------------------------------------

func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	_token = str(cfg.get_value("radio", "token", ""))
	volume = clampf(float(cfg.get_value("radio", "volume", volume)), 0.0, 1.0)
	muted = bool(cfg.get_value("radio", "muted", false))


func _save() -> void:
	if not _persist:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("radio", "token", _token)
	cfg.set_value("radio", "volume", volume)
	cfg.set_value("radio", "muted", muted)
	cfg.save(CONFIG_PATH)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _toast(text: String) -> void:
	if _hud and is_instance_valid(_hud) and _hud.has_method("toast"):
		_hud.toast(text)


func _say(text: String) -> void:
	if _log:
		print("[radio %s] %s" % [_net.player_name() if _net else "-", text])
