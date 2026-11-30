extends Node
## Local-only stand-in for Ciamioncino's network.gd: Neon Run is single player, but the
## Cassette radio (scripts/radio/*) talks to "the network" for its authority and clock.
## Everything here is the OFFLINE path: the RadioAuthority lives under this node.

const RadioAuthority := preload("res://scripts/radio/radio_authority.gd")

enum Mode { OFFLINE, CONNECTING, CLIENT, SERVER, HOST }

signal radio_state_changed(state: Dictionary)
signal radio_event(text: String)
signal radio_enable_result(ok: bool, reason: String, token_rejected: bool)

var mode := Mode.OFFLINE
var radio: RadioAuthority
var radio_state := {"on": false}
var _args := {}


func _ready() -> void:
	_args = parse_args()
	radio = RadioAuthority.new(str(_args.get("cassette-url", _args.get("cassette", ""))))
	radio.name = "RadioAuthority"
	radio.log_enabled = _args.has("radio-log")
	add_child(radio)
	radio.state_changed.connect(func(s: Dictionary) -> void:
		radio_state = s
		radio_state_changed.emit(s))
	radio.event.connect(func(t: String) -> void: radio_event.emit(t))
	radio.enable_result.connect(func(_id: int, ok: bool, reason: String, rejected: bool) -> void:
		radio_enable_result.emit(ok, reason, rejected))


func is_in_session() -> bool:
	return false


func player_name() -> String:
	return "pilota"


func radio_enable(token: String) -> void:
	radio.enable(token, 1, "")


func radio_skip() -> void:
	radio.skip("")


func radio_disable() -> void:
	radio.disable("")


func server_time_ms() -> float:
	return Time.get_ticks_usec() / 1000.0


func clock_synced() -> bool:
	return true


func clock_info() -> Dictionary:
	return {"offset": 0.0, "rtt": 0.0, "samples": 0}


func leave(_why := "") -> void:
	pass


static func parse_args() -> Dictionary:
	var out := {}
	var a := OS.get_cmdline_user_args()
	var i := 0
	while i < a.size():
		var s := a[i]
		if s.begins_with("--"):
			var key := s.substr(2)
			if key.contains("="):
				out[key.get_slice("=", 0)] = key.get_slice("=", 1)
			elif i + 1 < a.size() and not a[i + 1].begins_with("--"):
				out[key] = a[i + 1]
				i += 1
			else:
				out[key] = true
		i += 1
	return out
