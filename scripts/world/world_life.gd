extends RefCounted
## Per-race world systems (called once from race.gd setup(), right after the track is
## built): night mood per track and civilian traffic for circuit / sprint events on the
## city tracks (never on drift / time events or on the closed drift venue).
## Ambient life (trains, helicopter, searchlights, ships) is spawned by the track itself.
##
## Settings read (defaults if absent): Game.settings["traffic"] = true,
## Game.settings["traffic_density"] = 1.0 (0 = none .. 2 = busy).

const Traffic := preload("res://scripts/world/traffic.gd")


static func spawn(race: Node, track: Node3D, ev: Dictionary) -> void:
	var settings: Dictionary = {}
	var game := race.get_node_or_null("/root/Game")
	if game != null and game.get("settings") is Dictionary:
		settings = game.get("settings")
	var env: Variant = race.get("env")
	if env != null and is_instance_valid(env) and (env as Object).has_method("set_mood"):
		var lay0: Dictionary = track.get("layout")
		env.set_mood(str(lay0.get("mood", track.get("track_id"))))
	var typ := str(ev.get("type", "circuit"))
	var lay: Dictionary = track.get("layout")
	var closed_venue := str(lay.get("venue", "")) == "drift"     # Kaigan: closed circuit, no civilians
	if track.has_method("finish_index"):   # real roads: Italian traffic (drive on the right, recycled window)
		if typ in ["circuit", "sprint"] and bool(settings.get("traffic", true)) and not "--no-traffic" in OS.get_cmdline_user_args() and float(settings.get("traffic_density", 1.0)) > 0.0:
			var ct := preload("res://scripts/world/corridor_traffic.gd").new()
			ct.name = "Traffic"
			ct.track = track
			ct.race = race
			ct.density = float(settings.get("traffic_density", 1.0))
			race.add_child(ct)
		return
	if typ in ["circuit", "sprint"] and not closed_venue and bool(settings.get("traffic", true)):
		var density := float(settings.get("traffic_density", 1.0))
		if density <= 0.0:
			return
		var tr := Traffic.new()
		tr.name = "Traffic"
		tr.track = track
		tr.race = race
		tr.density = density
		race.add_child(tr)
