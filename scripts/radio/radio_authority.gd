extends Node
## Radio clock + queue (docs/radio-contract.md §4). Runs in whoever is the authority: the
## multiplayer relay (dedicated or listen host) or the local game when offline. Holds the radio
## token (never part of the state), shuffles the station, advances at end + 1.5 s or on skip,
## re-reads the station between tracks and prefetches the next `play` payload.
##
## Time base: `now_ms()` = this process's monotonic clock; clients map it through the clock
## sync in network.gd. Network wires the signals (broadcast / reply to the requester).

const CassetteClient := preload("res://scripts/radio/cassette_client.gd")

signal state_changed(state: Dictionary)
signal event(text: String)
## Reply to whoever called enable(); token_rejected = Cassette answered 401 (pair again).
signal enable_result(peer_id: int, ok: bool, reason: String, token_rejected: bool)

const START_LEAD_MS := 900      ## listeners get this long to load before position 0
const GAP_MS := 1500            ## silence between tracks
const PREFETCH_AFTER_MS := 4000 ## refresh station + prefetch next this long into a track
const RETRY_MS := 4000
const SKIP_COOLDOWN_MS := 1500
const MAX_LYRIC_LINES := 400

var client: CassetteClient
var log_enabled := false

var _token := ""
var _owner_peer := 0
var _on := false
var _starting := false
var _busy := false              ## advancing (fetching the next play payload)
var _gen := 0                   ## bumps on enable/disable; stale coroutines bail out

var _station_name := ""
var _owner_name := ""
var _revision := ""
var _tracks := {}               ## id -> station track dict
var _all_ids: Array[String] = []
var _upcoming: Array[String] = []
var _played: Array[String] = []
var _cycle_reset_pending := false

var _track := {}                ## current state.track
var _started_at := 0
var _prefetch_started := false
var _next_id := ""
var _next_payload := {}
var _last_skip := -100000
var _retry_at := -1


func _init(cassette_url := "") -> void:
	client = CassetteClient.new(cassette_url)
	client.name = "Cassette"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(client)


static func now_ms() -> int:
	return Time.get_ticks_msec()


func is_on() -> bool:
	return _on


func is_active() -> bool:
	return _on or _starting


func token() -> String:
	return _token


func get_state() -> Dictionary:
	var s := {
		"on": _on,
		"loading": _starting or _busy,
		"stationName": _station_name,
		"ownerName": _owner_name,
		"track": _track,
		"startedAt": _started_at,
		"paused": false,
		"queuePosition": _played.size(),
		"queueLength": _played.size() if _cycle_reset_pending else _played.size() + _upcoming.size(),
	}
	if not _on:
		s.track = {}
	return s


# --- commands -------------------------------------------------------------------

func enable(radio_token: String, peer_id := 1, who := "") -> void:
	if radio_token.is_empty():
		enable_result.emit(peer_id, false, "Token mancante", true)
		return
	if _on or _starting:
		enable_result.emit(peer_id, true, "", false)
		state_changed.emit(get_state())
		return
	_gen += 1
	var g := _gen
	_starting = true
	_token = radio_token
	_owner_peer = peer_id
	state_changed.emit(get_state())
	var r := await client.station(_token)
	if g != _gen:
		return
	if r.code == 401 or r.code == 403:
		_reset()
		state_changed.emit(get_state())
		enable_result.emit(peer_id, false, "Cassette non riconosce più questa radio: collegala di nuovo", true)
		return
	if r.code != 200 or typeof(r.body) != TYPE_DICTIONARY:
		_reset()
		state_changed.emit(get_state())
		enable_result.emit(peer_id, false, "Cassette non risponde (%s)" % (str(r.code) if r.code else r.error), false)
		return
	_apply_station(r.body)
	if _all_ids.is_empty():
		_reset()
		state_changed.emit(get_state())
		enable_result.emit(peer_id, false, "La radio è vuota: scegli su Cassette playlist con brani pronti", false)
		return
	_on = true
	_starting = false
	_log("on: %s, %d tracks" % [_station_name, _all_ids.size()])
	enable_result.emit(peer_id, true, "", false)
	if not who.is_empty():
		event.emit("%s ha acceso la radio" % who)
	_advance()


func skip(who := "") -> void:
	if not _on or _busy:
		return
	var now := now_ms()
	if now - _last_skip < SKIP_COOLDOWN_MS:
		return
	_last_skip = now
	_log("skip by %s" % who)
	if not who.is_empty():
		event.emit("%s ha saltato il brano" % who)
	_advance()


func disable(who := "") -> void:
	if not is_active():
		return
	_log("off (by %s)" % who)
	_reset()
	state_changed.emit(get_state())
	if not who.is_empty():
		event.emit("%s ha spento la radio" % who)


## Turn off without an announcement (server emptied, local radio handed to a server...).
func stop() -> void:
	if not is_active():
		return
	_log("stopped")
	_reset()
	state_changed.emit(get_state())


func _reset() -> void:
	_gen += 1
	_on = false
	_starting = false
	_busy = false
	_token = ""
	_owner_peer = 0
	_track = {}
	_started_at = 0
	_all_ids.clear()
	_upcoming.clear()
	_played.clear()
	_tracks.clear()
	_revision = ""
	_next_id = ""
	_next_payload = {}
	_prefetch_started = false
	_retry_at = -1


func _revoked() -> void:
	var peer := _owner_peer
	_log("token rejected (401): off")
	_reset()
	state_changed.emit(get_state())
	event.emit("Radio spenta: è stata scollegata da Cassette")
	enable_result.emit(peer, false, "Cassette non riconosce più questa radio: collegala di nuovo", true)


# --- clock ----------------------------------------------------------------------

func _process(_delta: float) -> void:
	if not _on or _busy:
		return
	var now := now_ms()
	if _retry_at >= 0:
		if now >= _retry_at:
			_retry_at = -1
			_advance()
		return
	if _track.is_empty():
		return
	var dur := int(_track.get("durationMs", 0))
	if now >= _started_at + dur + GAP_MS:
		_advance()
	elif not _prefetch_started and now >= _started_at + mini(PREFETCH_AFTER_MS, maxi(dur - 8000, 0)):
		_prefetch_started = true
		_prefetch()


# --- queue ----------------------------------------------------------------------

func _advance() -> void:
	if _busy or not _on:
		return
	_busy = true
	var g := _gen
	var had_track := not _track.is_empty()
	if had_track:
		state_changed.emit(get_state())  # "loading": listeners stop the old track
	var attempts := 0
	while true:
		var id := _peek_next()
		if id.is_empty():
			_busy = false
			_off_empty()
			return
		var payload := {}
		if id == _next_id and not _next_payload.is_empty():
			payload = _next_payload
		else:
			var r := await client.play(_token, id)
			if g != _gen:
				return
			if r.code == 401 or r.code == 403:
				_busy = false
				_revoked()
				return
			if r.code == 404:
				_log("track %s left the station" % id)
				_drop_id(id)
				continue
			if r.code != 200 or typeof(r.body) != TYPE_DICTIONARY:
				attempts += 1
				_log("play %s failed (%s), retry" % [id, r.code if r.code else r.error])
				if attempts >= 3:
					_busy = false
					_retry_at = now_ms() + RETRY_MS
					state_changed.emit(get_state())
					return
				continue
			payload = r.body
		_next_id = ""
		_next_payload = {}
		_take_next(id)
		_track = _make_track(id, payload)
		_started_at = now_ms() + START_LEAD_MS
		_prefetch_started = false
		_busy = false
		_log("track %s '%s' (%d ms) startedAt=%d anchor=%.3f queue %d/%d" % [id, _track.title, _track.durationMs,
				_started_at, Time.get_unix_time_from_system() + (_started_at - now_ms()) / 1000.0,
				_played.size(), _played.size() + _upcoming.size()])
		state_changed.emit(get_state())
		return


## Between tracks: re-read the station (playlist edits), then fetch the next play payload.
func _prefetch() -> void:
	var g := _gen
	var r := await client.station(_token)
	if g != _gen:
		return
	if r.code == 401 or r.code == 403:
		if not _busy:
			_revoked()
		return
	if r.code == 200 and typeof(r.body) == TYPE_DICTIONARY:
		var before := _station_name
		_apply_station(r.body)
		if before != _station_name:
			state_changed.emit(get_state())
		if _all_ids.is_empty() and not _busy:
			_off_empty()
			return
	var id := _peek_next()
	if id.is_empty() or _busy:
		return
	var p := await client.play(_token, id)
	if g != _gen or _busy:
		return
	if p.code == 200 and typeof(p.body) == TYPE_DICTIONARY:
		_next_id = id
		_next_payload = p.body
	elif p.code == 404:
		_drop_id(id)


func _off_empty() -> void:
	_reset()
	state_changed.emit(get_state())
	event.emit("Radio spenta: la stazione non ha più brani")


func _apply_station(st: Dictionary) -> void:
	_station_name = str(st.get("name", "Radio")).substr(0, 60)
	_owner_name = str(st.get("ownerName", "")).substr(0, 40)
	var rev := str(st.get("revision", ""))
	if rev == _revision and not _all_ids.is_empty():
		return
	_revision = rev
	var ids: Array[String] = []
	_tracks.clear()
	var tracks: Variant = st.get("tracks", [])
	if typeof(tracks) == TYPE_ARRAY:
		for t: Variant in tracks:
			if typeof(t) == TYPE_DICTIONARY and t.has("id"):
				var id := str(t.id)
				if not _tracks.has(id):
					_tracks[id] = t
					ids.append(id)
	_all_ids = ids
	# Keep what was already played this cycle, drop removed tracks, shuffle new ones in.
	_played.assign(_played.filter(func(x: String) -> bool: return _tracks.has(x)))
	_upcoming.assign(_upcoming.filter(func(x: String) -> bool: return _tracks.has(x)))
	for id in ids:
		if id not in _played and id not in _upcoming:
			_upcoming.insert(randi() % (_upcoming.size() + 1), id)
	if _next_id != "" and not _tracks.has(_next_id):
		_next_id = ""
		_next_payload = {}
	_log("station rev %s: %d tracks" % [rev, ids.size()])


func _peek_next() -> String:
	if _all_ids.is_empty():
		return ""
	if _upcoming.is_empty():
		var ids := _all_ids.duplicate()
		ids.shuffle()
		var cur := str(_track.get("id", ""))
		if ids.size() > 1 and ids[0] == cur:
			ids.remove_at(0)
			ids.append(cur)
		_upcoming = ids
		_cycle_reset_pending = true
	return _upcoming[0]


func _take_next(id: String) -> void:
	if _cycle_reset_pending:
		_played.clear()
		_cycle_reset_pending = false
	_upcoming.erase(id)
	_played.append(id)


func _drop_id(id: String) -> void:
	_all_ids.erase(id)
	_upcoming.erase(id)
	_tracks.erase(id)
	if _next_id == id:
		_next_id = ""
		_next_payload = {}


func _make_track(id: String, play: Dictionary) -> Dictionary:
	var meta: Dictionary = _tracks.get(id, {})
	var dur := int(play.get("durationMs", meta.get("durationMs", 0)))
	if dur <= 0:
		dur = 180000
	return {
		"id": id,
		"title": str(meta.get("title", "Senza titolo")).substr(0, 120),
		"artist": str(meta.get("artist", "")).substr(0, 120),
		"album": str(meta.get("album", "")).substr(0, 120) if meta.get("album") != null else "",
		"durationMs": dur,
		"audioUrl": _url(play.get("audioUrl")),
		"artworkUrl": _url(play.get("artworkUrl")),
		"lyrics": _clean_lyrics(play.get("lyrics")),
	}


static func _url(v: Variant) -> String:
	var s := str(v) if v != null else ""
	return s if (s.begins_with("https://") or s.begins_with("http://")) and s.length() < 4096 else ""


## Keeps the contract shape {synced, plain}; bounded so the RPC stays small.
static func _clean_lyrics(v: Variant) -> Variant:
	if typeof(v) != TYPE_DICTIONARY:
		return null
	var out := {"synced": null, "plain": null}
	var synced: Variant = v.get("synced")
	if typeof(synced) == TYPE_ARRAY and not (synced as Array).is_empty():
		var lines := []
		for l: Variant in synced:
			if typeof(l) != TYPE_DICTIONARY or lines.size() >= MAX_LYRIC_LINES:
				continue
			lines.append({"timeMs": int(l.get("timeMs", 0)), "text": str(l.get("text", "")).substr(0, 160)})
		lines.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.timeMs < b.timeMs)
		out.synced = lines
	var plain: Variant = v.get("plain")
	if typeof(plain) == TYPE_STRING and not str(plain).is_empty():
		out.plain = str(plain).substr(0, 6000)
	return out


func _log(text: String) -> void:
	if log_enabled:
		print("[radio authority] ", text)
