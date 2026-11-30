extends RefCounted
## Single races on the real roads: one event per route of data/map/routes.json, the race type
## from the route kind. No career: every route is open from the start.
##   sprint  A -> B against 3 rivals          circuit  laps against 3 rivals
##   drag    800 m, manual gearbox, 1 rival   drift    style points against the target

const ROUTES := "res://data/map/routes.json"
const KIND_NAMES := {"sprint": "SPRINT", "circuit": "CIRCUITO", "drag": "DRAG", "drift": "DRIFT"}
const TIMES := ["giorno", "tramonto", "notte"]
const TIME_NAMES := {"giorno": "Giorno", "tramonto": "Tramonto", "notte": "Notte"}

static var _routes := {}


static func routes() -> Dictionary:
	if _routes.is_empty():
		_routes = JSON.parse_string(FileAccess.get_file_as_string(ROUTES)).routes
	return _routes


## Route ids in menu order: sprint first, then circuits, drags, drifts.
static func ids() -> Array:
	var out: Array = []
	for kind in ["sprint", "circuit", "drag", "drift"]:
		for id: String in routes():
			if routes()[id].kind == kind:
				out.append(id)
	return out


static func quick(route_id: String, time := "notte", wet := false, opts := {}) -> Dictionary:
	var r: Dictionary = routes()[route_id]
	var kind: String = r.kind
	var ev := {"id": route_id, "name": r.name, "route": route_id, "time": time, "wet": wet,
		"reward": 0, "unlock": 0, "skill": float(opts.get("skill", 0.92))}
	match kind:
		"circuit":
			ev.merge({"type": "circuit", "laps": int(opts.get("laps", 2)), "ai": int(opts.get("ai", 3))})
		"drag":
			ev.merge({"type": "drag", "laps": 1, "ai": int(opts.get("ai", 1))})
		"drift":
			var closed := bool(r.get("closed", false))
			ev.merge({"type": "drift", "laps": int(opts.get("laps", 2)) if closed else 1, "ai": 0,
				"target": int(float(r.length) * (14.0 if closed else 30.0) * (int(opts.get("laps", 2)) if closed else 1))})
		_:
			ev.merge({"type": "sprint", "laps": 1, "ai": int(opts.get("ai", 3))})
	return ev
