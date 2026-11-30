extends RefCounted
## Car catalogue + tuning parts. Pure data: prices, base specs per car, and the effect of
## every performance part level. CarStats.compute(car_id, config) turns a garage config into
## the numbers car.gd drives with.

## Base specs. drive: 0 = FWD, 1 = RWD, 2 = AWD. torque in Nm (peak), mass kg.
## engine: sound character for engine_audio.gd ("i4", "i6", "rotary", "v8", "flat4", "v12").
## Order = dealer order (price progression).
const CARS := {
	"rs3": {
		"name": "AUDI RS3", "tag": "Sportback, 5 cilindri, integrale", "price": 0, "drive": 2, "class": "B",
		"mass": 1570.0, "torque": 330.0, "redline": 7200.0, "peak_rpm": 5000.0,
		"gears": [3.56, 2.53, 1.68, 1.14, 0.89, 0.72, 0.6], "final": 3.6,
		"grip": 1.1, "engine": "i4", "steer": 0.6, "wheelbase": 2.63,
		"rear_grip": 1.0, "drift": 0.45,
		"colors": ["#1f6b3a", "#c8ccd2", "#101014", "#d01a1a"],
		"ability": "quattro",
		"story": "La bomba compatta di viale Europa: si incolla all'asfalto e parte come una fionda.",
	},
	"m3e46": {
		"name": "BMW M3 E46", "tag": "Coupé sei in linea aspirato", "price": 0, "drive": 1, "class": "B",
		"mass": 1495.0, "torque": 265.0, "redline": 8000.0, "peak_rpm": 4900.0,
		"gears": [4.23, 2.53, 1.67, 1.23, 1.0, 0.83], "final": 3.62,
		"grip": 1.02, "engine": "i6", "steer": 0.64, "wheelbase": 2.73,
		"rear_grip": 0.82, "drift": 1.0,
		"colors": ["#2a4f9e", "#e8e8ea", "#101014", "#9aa0aa"],
		"ability": "traverso",
		"story": "Leggenda dei raduni del sabato sera: coda leggera e sei cilindri che urla.",
	},
	"giulia": {
		"name": "ALFA GIULIA QV", "tag": "Berlina V6 biturbo", "price": 0, "drive": 1, "class": "A",
		"mass": 1580.0, "torque": 380.0, "redline": 7400.0, "peak_rpm": 4500.0,
		"gears": [5.0, 3.2, 2.14, 1.72, 1.31, 1.0, 0.82, 0.64], "final": 3.09,
		"grip": 1.1, "engine": "i6", "steer": 0.62, "wheelbase": 2.82,
		"rear_grip": 0.92, "drift": 0.7,
		"colors": ["#b0101a", "#101014", "#e8e8ea", "#1d5e3a"],
		"ability": "scia",
		"story": "Il quadrifoglio in scia non perdona: attaccati a un'auto e ti lancia oltre.",
	},
	"rs6": {
		"name": "AUDI RS6 AVANT", "tag": "Station wagon V8 biturbo", "price": 0, "drive": 2, "class": "A",
		"mass": 2075.0, "torque": 500.0, "redline": 6800.0, "peak_rpm": 3800.0,
		"gears": [4.71, 3.14, 2.11, 1.67, 1.29, 1.0, 0.84, 0.67], "final": 3.08,
		"grip": 1.12, "engine": "v8", "steer": 0.56, "wheelbase": 2.93,
		"rear_grip": 1.0, "drift": 0.5,
		"colors": ["#6c7278", "#101014", "#e8e8ea", "#1e4dff"],
		"ability": "ariete",
		"story": "Porta la spesa e le persone, e le spinge fuori strada: chi tocca rimbalza.",
	},
	"m5": {
		"name": "BMW M5", "tag": "Berlina V8 biturbo", "price": 0, "drive": 2, "class": "A",
		"mass": 1940.0, "torque": 470.0, "redline": 7200.0, "peak_rpm": 4200.0,
		"gears": [5.0, 3.2, 2.14, 1.72, 1.31, 1.0, 0.82, 0.64], "final": 2.93,
		"grip": 1.1, "engine": "v8", "steer": 0.58, "wheelbase": 2.98,
		"rear_grip": 0.95, "drift": 0.65,
		"colors": ["#0d1f4a", "#e8e8ea", "#3a3d45", "#c8a24a"],
		"ability": "bombola",
		"story": "Quattro porte, due bombole: il nitro dura il doppio e si ricarica prima.",
	},
	"g63": {
		"name": "MERCEDES G63", "tag": "Fuoristrada V8 biturbo", "price": 0, "drive": 2, "class": "B",
		"mass": 2560.0, "torque": 540.0, "redline": 6500.0, "peak_rpm": 3500.0,
		"gears": [4.38, 2.86, 1.92, 1.37, 1.0, 0.82, 0.73, 0.64, 0.6], "final": 3.27,
		"grip": 1.0, "engine": "v8", "steer": 0.55, "wheelbase": 2.89,
		"rear_grip": 1.0, "drift": 0.35,
		"colors": ["#101014", "#e8e8ea", "#3d4a2a", "#9aa0aa"],
		"ability": "tamarro",
		"story": "Il re del parcheggio del centro commerciale: i muri non lo fermano.",
	},
	"granturismo": {
		"name": "MASERATI GRANTURISMO", "tag": "Gran turismo V8", "price": 0, "drive": 1, "class": "A",
		"mass": 1880.0, "torque": 420.0, "redline": 7500.0, "peak_rpm": 4750.0,
		"gears": [4.17, 2.34, 1.52, 1.14, 0.87, 0.69], "final": 3.73,
		"grip": 1.06, "engine": "v8", "steer": 0.58, "wheelbase": 2.94,
		"rear_grip": 0.9, "drift": 0.75,
		"colors": ["#0b2a5a", "#e8e8ea", "#7a1020", "#101014"],
		"ability": "sinfonia",
		"story": "Tieni il V8 in alto: ogni giro motore oltre i 6000 riempie la bombola.",
	},
	"p911": {
		"name": "PORSCHE 911 TURBO S", "tag": "Sei boxer biturbo, motore dietro", "price": 0, "drive": 2, "class": "S",
		"mass": 1640.0, "torque": 520.0, "redline": 7200.0, "peak_rpm": 4000.0,
		"gears": [5.0, 3.18, 2.24, 1.71, 1.32, 1.06, 0.88, 0.67], "final": 3.1,
		"grip": 1.2, "engine": "flat4", "steer": 0.6, "wheelbase": 2.45,
		"rear_grip": 1.0, "drift": 0.45,
		"colors": ["#c8ccd2", "#ffc400", "#101014", "#1d5e3a"],
		"ability": "launch",
		"story": "Launch control: ogni partenza è perfetta. Al semaforo nessuno la batte.",
	},
	"f8": {
		"name": "FERRARI F8", "tag": "Berlinetta V8 a motore centrale", "price": 0, "drive": 1, "class": "S",
		"mass": 1435.0, "torque": 480.0, "redline": 8000.0, "peak_rpm": 5500.0,
		"gears": [3.08, 2.19, 1.63, 1.29, 1.03, 0.84, 0.69], "final": 4.44,
		"grip": 1.18, "engine": "v8", "steer": 0.62, "wheelbase": 2.65,
		"rear_grip": 0.96, "drift": 0.6,
		"colors": ["#c8102e", "#ffc400", "#101014", "#f2f2f4"],
		"ability": "f1",
		"story": "Cambio da Formula 1: cambiate istantanee e la cambiata perfetta ha il doppio del margine.",
	},
	"huracan": {
		"name": "LAMBORGHINI HURACÁN", "tag": "Cuneo V10 aspirato", "price": 0, "drive": 2, "class": "S",
		"mass": 1420.0, "torque": 430.0, "redline": 8700.0, "peak_rpm": 6500.0,
		"gears": [3.13, 2.59, 1.96, 1.55, 1.24, 1.0, 0.85], "final": 4.15,
		"grip": 1.16, "engine": "v12", "steer": 0.6, "wheelbase": 2.62,
		"rear_grip": 0.98, "drift": 0.55,
		"colors": ["#9be22d", "#ff6a00", "#101014", "#ffc400"],
		"ability": "overboost",
		"story": "Overboost V10: il nitro spinge un terzo in più e la punta sale oltre i 330.",
	},
}

## Special abilities: id -> [name, short description]. Implemented in car.gd (physics),
## race.gd (launch, slipstream) and drift_scorer.gd (drift points).
const ABILITIES := {
	"quattro": ["Quattro", "Trazione perfetta: +15% di coppia sotto i 100 km/h, niente pattinamento."],
	"traverso": ["Re del traverso", "Punti drift x1,3 e la coda si scompone con un niente."],
	"scia": ["Scia del quadrifoglio", "In scia a un'auto prende +15% di potenza (gli altri +4%)."],
	"ariete": ["Ariete", "Chi tocchi vola via: il doppio della spinta negli urti."],
	"bombola": ["Doppia bombola", "Nitro x1,6 che si ricarica una volta e mezza più in fretta."],
	"tamarro": ["Tamarro", "I muri non fermano: strisci e tieni la velocità."],
	"sinfonia": ["Sinfonia V8", "Sopra l'85% dei giri la bombola del nitro si riempie."],
	"launch": ["Launch control", "Partenza perfetta garantita, con il doppio della spinta."],
	"f1": ["Cambio F1", "Cambiate in 40 ms e finestra di cambiata perfetta doppia."],
	"overboost": ["Overboost V10", "Nitro +35% di spinta, punta massima più alta."],
}
const CLASSES := {"B": "Classe B · street", "A": "Classe A · sport", "S": "Classe S · supercar"}

## Performance parts: 0 = stock, 1..3 = Street / Pro / Extreme. Price per level.
const PERF := {
	"engine": {"name": "Motore", "desc": "Albero a camme, testata, centralina", "price": [0, 2500, 6000, 12000]},
	"turbo": {"name": "Turbo", "desc": "Turbina, intercooler, valvola pop-off", "price": [0, 3000, 7000, 14000]},
	"exhaust": {"name": "Scarico", "desc": "Collettori e terminale libero", "price": [0, 1200, 3000, 6000]},
	"transmission": {"name": "Cambio", "desc": "Rapporti corti, frizione rinforzata", "price": [0, 1800, 4200, 8000]},
	"suspension": {"name": "Sospensioni", "desc": "Coilover, barre antirollio", "price": [0, 1500, 3800, 7500]},
	"tires": {"name": "Gomme", "desc": "Mescola e larghezza", "price": [0, 1000, 2600, 5500]},
	"brakes": {"name": "Freni", "desc": "Dischi forati, pinze multi-pistoncino", "price": [0, 900, 2400, 5000]},
	"weight": {"name": "Alleggerimento", "desc": "Sedili racing, cofano in carbonio", "price": [0, 1500, 4000, 9000]},
	"nitrous": {"name": "Nitro", "desc": "Bombola NOS e iniettori", "price": [0, 2000, 4500, 9000]},
}
const PERF_ORDER := ["engine", "turbo", "exhaust", "transmission", "suspension", "tires", "brakes", "weight", "nitrous"]
const LEVEL_NAMES := ["Serie", "Street", "Pro", "Extreme"]

## Visual parts. "count" = number of variants (0 = stock / none, matches car-contract.md).
const VISUAL := {
	"bumper_f": {"name": "Paraurti ant.", "count": 4, "price": 900},
	"bumper_r": {"name": "Paraurti post.", "count": 4, "price": 800},
	"skirt": {"name": "Minigonne", "count": 4, "price": 700},
	"spoiler": {"name": "Alettone", "count": 6, "price": 1100},
	"hood": {"name": "Cofano", "count": 3, "price": 1300},
	"roof_scoop": {"name": "Presa tetto", "count": 2, "price": 600},
	"exhaust_tip": {"name": "Terminali", "count": 3, "price": 400},
	"rim": {"name": "Cerchi", "count": 6, "price": 1500},
	"widebody": {"name": "Parafanghi larghi", "count": 3, "price": 2400},
}
## Extra track per side (m) the widebody variants push the wheels out (car_visual.gd).
const WIDEBODY_TRACK := [0.0, 0.03, 0.055]
const WIDEBODY_NAMES := ["Serie", "Rivettati", "Widebody completo"]

## Paint finishes: [name, roughness, metallic, flake, pearl_strength]
const FINISHES := [
	["Lucido", 0.06, 0.0, 0.0, 0.0],
	["Metallizzato", 0.12, 0.55, 0.6, 0.0],
	["Perlato", 0.08, 0.25, 0.25, 0.75],
	["Opaco", 0.62, 0.05, 0.0, 0.0],
	["Cromo cangiante", 0.04, 0.9, 0.15, 1.0],
]

const PALETTE := [
	"#f2f2f4", "#9aa0aa", "#3a3d45", "#101014", "#ff2a2a", "#ff6a00", "#ffc400", "#d4ff1f",
	"#3cff6e", "#00d0a8", "#00b4ff", "#1e4dff", "#6a2bff", "#c32bff", "#ff2bb4", "#7a1020",
	"#0c3b2e", "#0d1f4a", "#5a3a1a", "#c8a24a",
]

const NEON := ["#00e5ff", "#ff2bd6", "#7b2bff", "#3cff6e", "#ff3a1f", "#ffe100", "#ffffff"]

## Vinyl patterns (object-space projected in car_paint.gdshader): index 0 = none.
const VINYLS := ["Nessuno", "Strisce racing", "Fiamme tribali", "Onda laterale", "Schegge",
	"Scacchi sfumati", "Lame", "Fulmine", "Sfumatura", "Schizzi", "Esagoni carbonio", "Bicolore",
	"Raggiera", "Mimetico digitale", "Fiamme filettate", "Linee di velocità", "Vortice"]

const WINDOW_TINTS := ["#2a3138", "#151a1e", "#06080a", "#0a2a40", "#2b0a35"]

## Windshield sun strip (fascia parasole): index 0 = none. Pattern drawn in car_glass.gdshader.
const SUN_STRIPS := ["Nessuna", "Tinta unita", "Sfumata", "Righe", "Puntinata"]
## Small original stickers (abstract shapes, no text): index 0 = none. car_paint.gdshader.
const STICKERS := ["Nessuno", "Stelle", "Gallone", "Cerchi target", "Codice a barre", "Mix da tuner"]
## Rear window graphic (car_glass.gdshader): index 0 = none.
const WINDOW_DECALS := ["Nessuna", "Fascia lunotto", "Triangoli", "Onda"]
const HEADLIGHTS := [["Xeno bianco", "#e6eeff"], ["Blu ghiaccio", "#9cd2ff"], ["Giallo", "#ffd25a"]]
const TAILLIGHTS := [["Rosso", "#ff1a14"], ["Fumé", "#a00a10"]]
const SMOKE := ["#e8e8ee", "#2b2b30", "#ff4fd8", "#00e5ff", "#c8ff1a", "#ff6a00", "#7b2bff"]
const NEON_MODES := ["Fisso", "Pulsante", "Inseguimento"]
## Wheel stance: camber (deg, visual) and offset (m per side, visual + track for physics).
const CAMBER := [0.0, 2.5, 5.0, 8.0]
const OFFSET := [0.0, 0.015, 0.03, 0.045]


static func default_config(car_id: String) -> Dictionary:
	var c: Dictionary = CARS[car_id]
	var cfg := {
		"car": car_id,
		"perf": {},
		"vis": {},
		"paint": c["colors"][0], "finish": 1, "accent": "#101014",
		"vinyl": 0, "vinyl_color": "#d4ff1f", "vinyl_color2": "#00e5ff",
		"rim_color": "#c8ccd2", "caliper": "#d01a1a",
		"neon": 0, "neon_color": "#00e5ff", "neon_mode": 0, "tint": 1, "ride": 0.0,
		"drift_setup": 0.5,
		"sun_strip": 0, "sun_color": "#101014", "stickers": 0, "window_decal": 0,
		"headlight": 0, "taillight": 0, "smoke": "#e8e8ee", "camber": 0, "offset": 0,
	}
	for k in PERF_ORDER:
		cfg["perf"][k] = 1   # no career: every car comes street-tuned
	cfg["perf"]["nitrous"] = 2
	for k in VISUAL:
		cfg["vis"][k] = 0
	return cfg


## Numbers for car.gd. Every upgrade also nudges handling so parts feel different.
static func compute(cfg: Dictionary) -> Dictionary:
	var base: Dictionary = CARS.get(cfg.get("car", "rs3"), CARS["rs3"])
	var ab: String = base.get("ability", "")
	var p: Dictionary = cfg.get("perf", {})
	var lv := func(k: String) -> int: return int(p.get(k, 0))
	var torque: float = base["torque"] * (1.0 + 0.13 * lv.call("engine") + 0.05 * lv.call("exhaust"))
	var boost_gain: float = 0.25 + 0.17 * lv.call("turbo")
	var gears: Array = (base["gears"] as Array).duplicate()
	var final: float = base["final"] * (1.0 + 0.035 * lv.call("transmission"))
	var mass: float = base["mass"] * (1.0 - 0.045 * lv.call("weight"))
	return {
		"name": base["name"],
		"drive": base["drive"],
		"mass": mass,
		"torque": torque,
		"boost_gain": boost_gain,
		"turbo_lag": 1.6 - 0.25 * lv.call("turbo"),
		"redline": base["redline"] + 250.0 * lv.call("engine"),
		"peak_rpm": base["peak_rpm"],
		"gears": gears,
		"final": final,
		"shift_time": 0.04 if ab == "f1" else 0.16 - 0.03 * lv.call("transmission"),
		"ability": ab,
		"grip": base["grip"] * (1.0 + 0.06 * lv.call("tires")),
		"spring": 1.0 + 0.18 * lv.call("suspension"),
		"anti_roll": 1.0 + 0.3 * lv.call("suspension"),
		"ride": float(cfg.get("ride", 0.0)),
		"brake": 1.0 + 0.16 * lv.call("brakes"),
		"nos_capacity": [0.0, 1.0, 1.5, 2.1][lv.call("nitrous")] * (1.6 if ab == "bombola" else 1.0),
		"nos_power": (1.4 + 0.12 * lv.call("nitrous")) * (1.35 if ab == "overboost" else 1.0),
		"steer": base["steer"],
		"wheelbase": base["wheelbase"],
		"engine": base["engine"],
		## Handling character: rear_grip < 1 = looser tail; drift 0..1 = how eagerly the car
		## rotates and holds angle. drift_setup (garage slider, 0 grip .. 1 drift) shifts both.
		"rear_grip": float(base.get("rear_grip", 1.0)) * (1.06 - 0.12 * float(cfg.get("drift_setup", 0.5))),
		"drift": clampf(float(base.get("drift", 0.5)) + 0.5 * (float(cfg.get("drift_setup", 0.5)) - 0.5), 0.0, 1.0),
	}


## 0..10 bars for the garage (approximate).
static func ratings(cfg: Dictionary) -> Dictionary:
	var s := compute(cfg)
	var pw: float = s["torque"] * (1.0 + s["boost_gain"]) / s["mass"]
	return {
		"Velocità": clampf(pw * 18.0 + 0.6 * s["final"] - 2.0, 1, 10),
		"Accelerazione": clampf(pw * 22.0 - 1.0 + (1.0 if s["drive"] == 2 else 0.0), 1, 10),
		"Tenuta": clampf((s["grip"] - 0.85) * 22.0 + s["anti_roll"] * 1.5, 1, 10),
		"Frenata": clampf(s["brake"] * 5.0 - s["mass"] / 600.0 + 2.0, 1, 10),
		"Nitro": clampf(s["nos_capacity"] * 4.5, 0, 10),
	}


static func perf_value(cfg: Dictionary) -> int:
	var total := 0
	for k in PERF_ORDER:
		total += int(cfg["perf"].get(k, 0))
	return total
