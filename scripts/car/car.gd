extends RigidBody3D
## Arcade street-racing car on raycast suspension (no VehicleBody3D): 4 spring/damper rays,
## a grip model that kills lateral slip up to a friction budget (crisp, predictable), a
## traction circle so too much throttle on the driven axle breaks it loose, and arcade
## assists on top: speed-sensitive steering, yaw "bite" on turn-in, drift hold (throttle +
## countersteer keep an angle, capped so it never spins), downforce, self-levelling in the air.
## Engine: torque curve x boost (turbo lag) through a 6-speed gearbox (auto or manual),
## rev limiter, nitrous. Everything is driven by the dict from CarStats.compute().
##
## Inputs (set by player_input.gd or ai_driver.gd every physics tick):
##   throttle 0..1, brake 0..1, steer -1..1 (right +), handbrake bool, nitro bool,
##   shift_up / shift_down one-shot bools (manual).

const CarStats := preload("res://scripts/car/car_stats.gd")

signal shifted(gear: int, up: bool)
signal hit_wall(strength: float)

# --- inputs ---
var throttle := 0.0
var brake := 0.0
var steer := 0.0
var handbrake := false
var nitro := false
var shift_up := false
var shift_down := false
var manual := false
var controls_enabled := true
## Start line: brakes locked, clutch in, throttle only revs the engine (launch control).
var launch_hold := false

# --- geometry (overridden by car_visual from the model's wheel empties) ---
var wheel_pos: Array[Vector3] = [Vector3(-0.78, 0.32, -1.3), Vector3(0.78, 0.32, -1.3),
	Vector3(-0.78, 0.32, 1.25), Vector3(0.78, 0.32, 1.25)]
var wheel_radius := 0.32
var susp_rest := 0.16        ## spring travel above the wheel centre at rest (m)
var susp_max := 0.22

# --- tuning (from CarStats) ---
var stats := {}
var drive := 1
var torque_peak := 300.0
var redline := 8000.0
var peak_rpm := 5500.0
var gears: Array = [3.6, 2.2, 1.55, 1.2, 1.0, 0.82]
var final_drive := 4.1
var shift_time := 0.14
var grip := 1.0
var spring_k := 42000.0
var damper := 3600.0
var anti_roll := 14000.0
var brake_force := 14000.0
var boost_gain := 0.4
var turbo_lag := 1.4
var steer_max := 0.6
var nos_capacity := 0.0
var nos_power := 1.45
var rear_grip := 1.0          ## <1 = looser tail (CarStats "rear_grip")
var drift_k := 0.5            ## 0..1 how eagerly the car rotates and holds angle
var ability := ""             ## CarStats.ABILITIES id
var slip := 0.0               ## 0..1 slipstream behind another car (race.gd sets it)
var assist_on := false        ## drag lane keeping: assist_steer replaces the driver's steer
var assist_steer := 0.0
## Drift events: extra-loose arcade setup (bigger angles, easier entry and linking).
var drift_mode := false
## Player only: power-over / brake-flick / feint entry help. AI drives without it.
var drift_entry_assist := true

# --- state (read by HUD, audio, camera) ---
var gear := 1                 ## 1..6, 0 = neutral (unused), -1 = reverse
var rpm := 900.0
var boost := 0.0              ## 0..1 turbo spool
var nos := 1.0                ## 0..1 of the bottle
var nos_active := false
var speed_kmh := 0.0
var forward_speed := 0.0      ## m/s along the car's forward axis
var drift_angle := 0.0        ## rad, signed (velocity vs heading)
var drifting := false
var grounded_count := 0
var on_limiter := false
var wheel_slip: Array[float] = [0.0, 0.0, 0.0, 0.0]   ## 0..1 for smoke/skid sound
var wheel_contact: Array[bool] = [false, false, false, false]
var wheel_compress: Array[float] = [0.0, 0.0, 0.0, 0.0]  ## m, for visuals
var wheel_spin: Array[float] = [0.0, 0.0, 0.0, 0.0]      ## accumulated rotation (rad)
var wheel_contact_point: Array[Vector3] = [Vector3(), Vector3(), Vector3(), Vector3()]
var steer_angle := 0.0
var shifting := 0.0
var offroad := false          ## off the tarmac (set by race.gd): ~0.75x speed
var surface_wet := 0.0        ## 0..1 (rain): small grip loss, spray

var _prev_compress: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _steer_smooth := 0.0
var _limiter_t := 0.0
var _rev_free := 0.0          ## free-revving rpm when clutch is out / airborne
var _ray_excl: Array[RID] = []
var _last_lin := Vector3.ZERO
var _pre_hit_vel := Vector3.ZERO   ## velocity before touching a traffic vehicle
var _pre_hit_t := 0.0
var _prev_vel_yaw := 0.0
var _had_vel_yaw := false
var _counter_t := 0.0         ## how long full countersteer has been held (transition)
var _trans_dir := 0.0         ## latched side of a drift transition in progress (0 = none)
var _trans_t := 0.0
var _last_steer_sign := 0.0
var _steer_sign_t := 0.0      ## time since the last full-lock steer on the other side
var _loose_t := 0.0           ## rear briefly loosened by a brake-flick / feint (any drivetrain)
var _drift_want := 0.0        ## angle the drift controller is asking for (rad, unsigned)

const IDLE := 950.0
const DOWNFORCE := 0.7        ## N per (m/s)^2
const DRAG := 0.6            ## N per (m/s)^2
const ROLL_RES := 9.0         ## N per m/s


func _ready() -> void:
	can_sleep = false
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	gravity_scale = 1.0
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.6
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, 0.38, 0.05)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.15
	pm.bounce = 0.05
	physics_material_override = pm
	body_entered.connect(_on_body_entered)
	_ray_excl = [get_rid()]
	if stats.is_empty():
		apply_stats(CarStats.compute(CarStats.default_config("rs3")))


func apply_stats(s: Dictionary) -> void:
	stats = s
	mass = s["mass"]
	drive = s["drive"]
	torque_peak = s["torque"]
	redline = s["redline"]
	peak_rpm = s["peak_rpm"]
	gears = s["gears"]
	final_drive = s["final"]
	shift_time = s["shift_time"]
	grip = s["grip"]
	spring_k = 30.0 * mass * s["spring"]
	damper = 2.8 * mass * sqrt(s["spring"])
	anti_roll = 11.0 * mass * s["anti_roll"]
	brake_force = 10.5 * mass * s["brake"]
	boost_gain = s["boost_gain"]
	turbo_lag = s["turbo_lag"]
	steer_max = s["steer"]
	nos_capacity = s["nos_capacity"]
	nos_power = s["nos_power"]
	rear_grip = float(s.get("rear_grip", 1.0))
	drift_k = float(s.get("drift", 0.5))
	ability = str(s.get("ability", ""))
	susp_rest = 0.16 - float(s.get("ride", 0.0)) * 0.06
	nos = 1.0 if nos_capacity > 0.0 else 0.0
	# Inertia of a 4.3 m box with the mass spread toward the axles (lively but not twitchy).
	inertia = Vector3(mass * 0.55, mass * 1.45, mass * 1.6)


func set_wheels(positions: Array[Vector3], radius: float) -> void:
	wheel_pos = positions
	wheel_radius = radius


# --------------------------------------------------------------------------------------
# Physics
# --------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	var b := global_basis
	var up := b.y
	var fwd := -b.z
	var right := b.x
	var lv := linear_velocity
	forward_speed = lv.dot(fwd)
	speed_kmh = lv.length() * 3.6
	var planar := lv - up * lv.dot(up)
	var spd := planar.length()
	drift_angle = 0.0
	if spd > 4.0 and forward_speed > 1.0:
		drift_angle = atan2(planar.dot(right), planar.dot(fwd))

	if not controls_enabled:
		throttle = 0.0
		nitro = false
		steer = 0.0
	if launch_hold:
		gear = 1
		rpm = lerpf(rpm, lerpf(IDLE, redline * 0.98, throttle), clampf(delta * 6.0, 0.0, 1.0))
		on_limiter = rpm > redline * 0.96
		boost = move_toward(boost, clampf((rpm - 3000.0) / 4000.0, 0.0, 0.6) * throttle, delta)
		nitro = false

	_update_steering(delta)
	var drive_force := 0.0
	if not launch_hold:
		_update_gearbox(delta)
		drive_force = _engine_force(delta)

	# --- suspension + tyres ---
	var space := get_world_3d().direct_space_state
	var com := global_position + b * center_of_mass
	var loads: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var hits: Array[Dictionary] = [{}, {}, {}, {}]
	grounded_count = 0
	for i in 4:
		var mount := global_position + b * (wheel_pos[i] + Vector3(0, susp_rest, 0))
		var ray_len := susp_rest + susp_max + wheel_radius
		var q := PhysicsRayQueryParameters3D.create(mount, mount - up * ray_len, 1)
		q.exclude = _ray_excl
		var h := space.intersect_ray(q)
		wheel_contact[i] = not h.is_empty()
		if h.is_empty():
			wheel_compress[i] = lerpf(wheel_compress[i], -susp_max * 0.6, 0.25)
			_prev_compress[i] = 0.0
			continue
		hits[i] = h
		grounded_count += 1
		# dist = mount -> wheel centre. Nominal (static) wheel position is dist == susp_rest.
		var dist: float = mount.distance_to(h["position"]) - wheel_radius
		var x := clampf(susp_rest + susp_max - dist, 0.0, susp_rest + susp_max)  # from full droop
		var vel := (x - _prev_compress[i]) / delta
		_prev_compress[i] = x
		wheel_compress[i] = x - susp_max   # >0 = wheel pushed up from nominal
		# Preloaded spring: carries a quarter of the weight at the nominal position.
		var f := mass * 9.8 * 0.25 + spring_k * (x - susp_max) + damper * vel
		if x > susp_rest + susp_max - 0.02:
			f += spring_k * 6.0 * (x - (susp_rest + susp_max - 0.02))   # bump stop
		loads[i] = maxf(f, 0.0)
		wheel_contact_point[i] = h["position"]

	# Anti-roll bars (front pair, rear pair).
	for pair in [[0, 1], [2, 3]]:
		var a: int = pair[0]
		var c: int = pair[1]
		if wheel_contact[a] and wheel_contact[c]:
			var diff := (_prev_compress[a] - _prev_compress[c]) * anti_roll
			loads[a] += diff
			loads[c] -= diff
			loads[a] = maxf(loads[a], 0.0)
			loads[c] = maxf(loads[c], 0.0)

	var total_load := 0.0
	for i in 4:
		total_load += loads[i]

	var driven := _driven_mask()
	var n_driven := 0
	for i in 4:
		if driven[i] and wheel_contact[i]:
			n_driven += 1
	var ebrake := handbrake and controls_enabled
	var wet_grip := 1.0 - 0.08 * surface_wet
	var down := DOWNFORCE * spd * spd
	var yaw_rate := angular_velocity.dot(up)

	for i in 4:
		wheel_slip[i] = move_toward(wheel_slip[i], 0.0, delta * 3.0)
		if not wheel_contact[i]:
			wheel_spin[i] += (forward_speed / wheel_radius) * delta
			continue
		var h: Dictionary = hits[i]
		var n: Vector3 = h["normal"]
		var p: Vector3 = h["position"]
		var front := i < 2
		var wf := fwd
		if front:
			wf = fwd.rotated(up, -steer_angle)
		var wr := wf.cross(n).normalized()
		wf = n.cross(wr).normalized()
		var v := lv + angular_velocity.cross(p - com)
		var v_long := v.dot(wf)
		var v_lat := v.dot(wr)
		var fz := loads[i] + down * 0.25
		# Suspension force along the surface normal at the mount (less torque noise).
		apply_force(up * loads[i], p - global_position + up * wheel_radius)

		var mu := grip * wet_grip * 1.18
		var budget := mu * fz
		# Longitudinal: drive + brakes + rolling.
		var f_long := 0.0
		if driven[i] and n_driven > 0:
			f_long += drive_force / n_driven
		var bshare := 0.6 if front else 0.4
		var brk := brake if gear != -1 or forward_speed > 0.5 else 0.0
		if launch_hold or not controls_enabled:
			brk = 1.0
		if brk > 0.0 and absf(v_long) > 0.3:
			f_long -= signf(v_long) * brk * brake_force * bshare * 0.5
		elif brk > 0.0:
			f_long -= v_long * mass * 0.25 / delta * 0.25
		if ebrake and not front:
			f_long -= signf(v_long) * minf(absf(v_long) * mass * 2.0, mass * 3.2) * 0.5
		f_long -= v_long * ROLL_RES * 0.25
		# Lateral: kill the sideways velocity up to the friction budget.
		var need := -v_lat * (mass * 0.25) / delta * 0.62
		var lat_cap := budget
		if not front:
			# Rear axle: handbrake and too much power break it loose; an arcade
			# drift keeps some grip so the slide is controllable.
			var dk := _dk()
			# Loose tails are loose under power (or already sliding), planted when cruising.
			lat_cap *= lerpf(1.0, rear_grip, clampf(throttle * 1.4 + (1.0 if drifting else 0.0), 0.0, 1.0))
			if ebrake:
				lat_cap *= 0.28
			var slip_ratio := absf(f_long) / maxf(budget, 1.0)
			var slip_at := 0.82 - 0.22 * dk
			if driven[i] and slip_ratio > slip_at and drive != 0:
				lat_cap *= clampf(1.25 - slip_ratio * 0.55 - 0.15 * dk, 0.32, 1.0)
			if drifting:
				# Loose only while the driver asks for angle; wheel straight + lift = grip back.
				lat_cap *= lerpf(1.0, lerpf(0.8, 0.52, dk), clampf(_drift_want / 0.3, 0.0, 1.0))
			if _loose_t > 0.0:
				lat_cap *= 0.45
		else:
			lat_cap *= 1.08
		var f_lat := clampf(need, -lat_cap, lat_cap)
		var sliding := absf(need) > lat_cap * 1.02
		# Traction circle on the longitudinal part.
		var long_cap := sqrt(maxf(budget * budget - f_lat * f_lat * 0.6, budget * budget * 0.25))
		var spin := 0.0
		if absf(f_long) > long_cap:
			spin = (absf(f_long) - long_cap) / maxf(long_cap, 1.0)
			f_long = signf(f_long) * long_cap
		var lat_slip := clampf((absf(v_lat) - 1.2) / 5.0, 0.0, 1.0) if sliding or absf(v_lat) > 2.5 else 0.0
		wheel_slip[i] = maxf(wheel_slip[i], clampf(maxf(lat_slip, spin * 1.5), 0.0, 1.0))
		if ebrake and not front and absf(v_long) > 3.0:
			wheel_slip[i] = maxf(wheel_slip[i], 0.7)
		# Apply at the contact patch, raised toward the centre of mass to tame body roll.
		var at := p.lerp(com, 0.55) - global_position
		apply_force(wf * f_long + wr * f_lat, at)
		# Wheel rotation for visuals (spins up when the tyre is breaking traction).
		var w_speed := v_long
		if driven[i] and spin > 0.05 and throttle > 0.5:
			w_speed += signf(drive_force) * spin * 18.0
		if ebrake and not front:
			w_speed = 0.0
		wheel_spin[i] += (w_speed / wheel_radius) * delta

	# --- aero ---
	apply_central_force(-lv * lv.length() * DRAG * (0.88 if ability == "overboost" else 1.0) * (2.4 if offroad else 1.0))
	if offroad and grounded_count > 0 and lv.length() > 1.0:
		# Grass, gravel, kerbs: rolling resistance (top speed ends up about 0.75x).
		apply_central_force(-lv.normalized() * mass * 1.1)
	# Sinfonia V8: high revs fill the bottle.
	if ability == "sinfonia" and nos_capacity > 0.0 and not nos_active and rpm > redline * 0.85 and throttle > 0.5:
		nos = minf(nos + 0.045 * delta, 1.0)
	if grounded_count > 0:
		apply_central_force(-up * down)

	_assists(delta, up, fwd, right, spd, yaw_rate)
	_last_lin = lv


func _dk() -> float:
	return clampf(drift_k + (0.3 if drift_mode else 0.0), 0.0, 1.0)


func _driven_mask() -> Array[bool]:
	match drive:
		0:
			return [true, true, false, false]
		1:
			return [false, false, true, true]
	return [true, true, true, true]


func _update_steering(delta: float) -> void:
	# Smooth input (keyboard), faster return to centre than turn-in.
	var target := assist_steer if assist_on else steer
	var rate := 5.5 if absf(target) > absf(_steer_smooth) else 8.0
	if signf(target) != signf(_steer_smooth) and absf(_steer_smooth) > 0.05:
		rate = 10.0
	_steer_smooth = move_toward(_steer_smooth, target, rate * delta)
	var v := absf(forward_speed)
	var limit := lerpf(steer_max, 0.095, clampf((v - 8.0) / 62.0, 0.0, 1.0) ** 0.75)
	var ang := _steer_smooth * limit
	# Countersteer is free: when sliding, the front wheels may point along the velocity
	# (steer toward the slide = same sign as drift_angle). Steering into the turn while
	# drifting also gets more lock so the car can be "thrown" through linked corners.
	if drifting and signf(_steer_smooth) == signf(drift_angle):
		ang = _steer_smooth * maxf(limit, minf(absf(drift_angle) + 0.12, 0.7))
	elif drifting:
		ang = _steer_smooth * maxf(limit, 0.3)
	steer_angle = ang


func _update_gearbox(delta: float) -> void:
	shifting = maxf(shifting - delta, 0.0)
	var v := forward_speed
	# Reverse: hold brake when (almost) stopped.
	if gear >= 1 and brake > 0.3 and throttle < 0.1 and v < 0.6:
		gear = -1
	elif gear == -1 and throttle > 0.1:
		gear = 1
	if gear == -1:
		return
	var wheel_rpm := absf(v) / wheel_radius * 60.0 / TAU
	if manual:
		if shift_up and gear < gears.size():
			_shift(gear + 1)
		elif shift_down and gear > 1:
			_shift(gear - 1)
	else:
		if shifting <= 0.0 and grounded_count > 1:
			var r_now: float = wheel_rpm * gears[gear - 1] * final_drive
			if gear < gears.size() and r_now > redline * 0.93 and throttle > 0.2:
				_shift(gear + 1)
			elif gear > 1:
				var r_down: float = wheel_rpm * gears[gear - 2] * final_drive
				var down_at := redline * (0.55 if throttle > 0.6 else 0.72)
				if r_down < down_at and r_down < redline * 0.88:
					_shift(gear - 1)
	shift_up = false
	shift_down = false


func _shift(to: int) -> void:
	var up := to > gear
	gear = to
	shifting = shift_time
	shifted.emit(gear, up)


func _torque_curve(r: float) -> float:
	# Smooth hump: ~60% at idle, 100% at peak, ~78% at redline.
	var t := r / peak_rpm
	if t <= 1.0:
		return lerpf(0.58, 1.0, sin(t * PI * 0.5))
	var u := clampf((r - peak_rpm) / maxf(redline - peak_rpm, 1.0), 0.0, 1.0)
	return lerpf(1.0, 0.78, u * u)


func _engine_force(delta: float) -> float:
	var v := forward_speed
	var wheel_rpm := absf(v) / wheel_radius * 60.0 / TAU
	var ratio: float = (3.4 if gear == -1 else gears[gear - 1]) * final_drive
	var target_rpm := wheel_rpm * ratio
	var clutch_slip := false
	if grounded_count == 0:
		target_rpm = lerpf(IDLE, redline * 1.02, throttle)
		clutch_slip = true
	elif target_rpm < 2600.0 and throttle > 0.1 and gear in [1, -1]:
		# Launch: clutch slips, revs held up.
		target_rpm = maxf(target_rpm, lerpf(IDLE, 4200.0 + 1200.0 * float(stats.get("boost_gain", 0.4)), throttle))
		clutch_slip = true
	target_rpm = maxf(target_rpm, IDLE)
	if shifting > 0.0:
		target_rpm = lerpf(rpm, target_rpm, 0.25)
	rpm = lerpf(rpm, target_rpm, clampf(delta * (14.0 if clutch_slip else 30.0), 0.0, 1.0))
	on_limiter = false
	# In reverse the brake pedal is the reverse throttle (arcade convention).
	var thr := brake if gear == -1 else throttle
	if rpm >= redline:
		rpm = redline
		_limiter_t += delta
		on_limiter = true
		thr = 0.0 if fmod(_limiter_t, 0.09) < 0.045 else throttle
	# Turbo spool: needs revs and load.
	var spool_target := clampf((rpm - 2600.0) / 2600.0, 0.0, 1.0) * thr
	var spool_rate := (1.0 / turbo_lag) if spool_target > boost else 4.5
	boost = move_toward(boost, spool_target, spool_rate * delta)
	# Nitrous.
	nos_active = nitro and nos > 0.0 and nos_capacity > 0.0 and gear >= 1 and thr > 0.1
	if nos_active:
		nos = maxf(nos - delta / (4.2 * nos_capacity), 0.0)
	var torque := torque_peak * _torque_curve(rpm) * (1.0 + boost * boost_gain)
	if nos_active:
		torque *= nos_power
	# Abilities and slipstream.
	if ability == "quattro" and v < 28.0:
		torque *= 1.15
	torque *= 1.0 + slip * (0.15 if ability == "scia" else 0.04)
	if shifting > 0.0:
		return 0.0
	var force := torque * ratio * 0.88 / wheel_radius * thr * (0.75 if offroad else 1.0)
	if gear == -1:
		force = -force * 0.6
		if v < -9.0:
			force = 0.0
	return force


func _assists(delta: float, up: Vector3, fwd: Vector3, right: Vector3, spd: float, yaw_rate: float) -> void:
	if grounded_count == 0:
		# Air: level out gently, no spinning.
		var tilt := up.cross(Vector3.UP)
		apply_torque(tilt * mass * 9.0 - angular_velocity * mass * 0.9)
		return
	if grounded_count < 3:
		return
	var v := forward_speed
	var abs_angle := absf(drift_angle)
	var dk := _dk()
	var dir := signf(drift_angle)
	# Transition in progress: the car swings through zero to the other side; stay in drift.
	if _trans_dir != 0.0:
		_trans_t += delta
		if (dir == _trans_dir and abs_angle > 0.28) or _trans_t > 0.9 or spd < 9.0:
			_trans_dir = 0.0
	# Enter/exit drift state with hysteresis (drifty cars break loose sooner).
	if not drifting and abs_angle > 0.22 - 0.08 * dk and spd > 11.0:
		drifting = true
	elif drifting and _trans_dir == 0.0 and (abs_angle < 0.09 or spd < 7.0):
		drifting = false
	# Velocity heading and its rate (how fast the path itself is turning).
	var planar := linear_velocity - up * linear_velocity.dot(up)
	var vel_yaw := atan2(planar.x, planar.z)
	var path_rate := 0.0
	if spd > 3.0 and _had_vel_yaw:
		path_rate = wrapf(vel_yaw - _prev_vel_yaw, -PI, PI) / delta
	_prev_vel_yaw = vel_yaw
	_had_vel_yaw = spd > 3.0
	# Steering reversal timer (feint / Scandinavian flick detection).
	var ss := signf(steer) if absf(steer) > 0.6 else 0.0
	_steer_sign_t += delta
	var feint := false
	if ss != 0.0:
		if _last_steer_sign != 0.0 and ss != _last_steer_sign and _steer_sign_t < 0.45:
			feint = true
		if ss != _last_steer_sign:
			_steer_sign_t = 0.0
		_last_steer_sign = ss
	# Friction-limited yaw rate: never ask for more lateral g than the tyres have.
	var a_max := grip * 1.25 * 9.8 + DOWNFORCE * spd * spd / mass
	var yaw_cap := a_max / maxf(spd, 4.0)
	var target_yaw := 0.0
	if absf(v) > 1.0:
		target_yaw = -v * tan(steer_angle) / float(stats.get("wheelbase", 2.6))
	target_yaw = clampf(target_yaw, -yaw_cap * 1.05, yaw_cap * 1.05)
	var turn := -signf(steer)
	_loose_t = maxf(_loose_t - delta, 0.0)
	if drift_entry_assist and not drifting and spd > 12.0 and absf(steer) > 0.45:
		# Ways in, like a real drifter (but forgiving): power-over on a RWD/AWD car,
		# brake-flick (weight onto the nose), and a feint (quick steer one way, then the other).
		var kick := 0.0
		if throttle > 0.75 and drive != 0:
			kick = maxf(kick, 0.25 + 0.9 * dk)
		if brake > 0.25 and spd > 15.0:
			kick = maxf(kick, 0.4 + 0.7 * dk)
			_loose_t = 0.35
		if feint and spd > 15.0:
			kick = maxf(kick, 0.6 + 0.8 * dk)
			_loose_t = 0.45
			apply_torque_impulse(up * turn * inertia.y * (0.35 + 0.55 * dk))
		if kick > 0.0:
			target_yaw = turn * maxf(absf(target_yaw) * (1.0 + kick), yaw_cap * (1.0 + kick * 0.9))
	# Handbrake turn: let the tail come round (asks for extra rotation, no cap).
	if handbrake and spd > 10.0 and absf(steer) > 0.2:
		target_yaw = turn * maxf(absf(target_yaw) * 1.6, yaw_cap * (1.9 + 0.5 * dk))
	if drifting:
		# Drift controller (arcade): hold an angle chosen by throttle + steering.
		# Steer into the turn = more angle, release = throttle decides, countersteer =
		# straighten; HOLD full countersteer and the car swings through into a drift the
		# other way (linking S-bends). Lift off with the wheel straight and it grips up.
		var steer_into := -steer * dir
		if steer_into < -0.7 and _trans_dir == 0.0:
			_counter_t += delta
		else:
			_counter_t = 0.0
		if _counter_t > 0.16 and spd > 13.0 and _trans_dir == 0.0:
			_trans_dir = -dir
			_trans_t = 0.0
			_counter_t = 0.0
			apply_torque_impulse(up * -dir * inertia.y * (0.25 + 0.3 * dk))
		var max_ang := 0.75 + 0.3 * dk
		var target_ang := 0.0
		if _trans_dir != 0.0:
			target_ang = _trans_dir * (0.5 + 0.15 * dk)
			_drift_want = 0.6
		else:
			var want := 0.48 * throttle * (0.75 + 0.5 * dk) + 0.34 * steer_into
			if throttle > 0.2 or steer_into > 0.2:
				want += 0.06 * dk
			if handbrake:
				want = maxf(want, 0.75)
			want = clampf(want, 0.0, max_ang)
			_drift_want = want
			target_ang = dir * want
		var follow := 2.6 + 1.6 * dk
		if _trans_dir != 0.0:
			follow = 4.5
		var desired := path_rate + (target_ang - drift_angle) * follow
		apply_torque(up * (desired - yaw_rate) * inertia.y * 6.5)
		# Keep speed through the drift so it doesn't bog down (arcade momentum): pays back
		# most of the tyre scrub a big angle costs, as long as the driver stays on the gas.
		if throttle > 0.3 and spd > 8.0:
			var keep := (5.5 + 2.5 * dk) * clampf(absf(sin(drift_angle)) * 1.5, 0.0, 1.0)
			apply_central_force(planar.normalized() * mass * keep * throttle)
		# Bend the path into the turn with throttle + steering (drifts carry round corners).
		var side_dir := up.cross(planar.normalized())
		var bend := 2.0 * throttle + 2.2 * clampf(steer_into, 0.0, 1.0)
		if _trans_dir == 0.0:
			apply_central_force(side_dir * dir * mass * bend)
	else:
		_counter_t = 0.0
		_drift_want = 0.0
		# Grip: quick turn-in bite + yaw damping for a planted, responsive feel.
		var err := target_yaw - yaw_rate
		var gain := 3.2 if absf(steer) > 0.05 else 2.0
		apply_torque(up * err * inertia.y * gain * clampf(spd / 8.0, 0.0, 1.0))
	# Keep the nose from diving / squatting too much (pitch damping) and roll damping.
	var pitch_rate := angular_velocity.dot(right)
	var roll_rate := angular_velocity.dot(fwd)
	apply_torque(-right * pitch_rate * inertia.x * 2.5 - fwd * roll_rate * inertia.z * 1.6)


func _on_body_entered(body: Node) -> void:
	var dv := (linear_velocity - _last_lin).length()
	# Ariete: whoever we hit gets shoved away hard.
	if ability == "ariete" and body is RigidBody3D and body.has_method("reset_to"):
		var d: Vector3 = (body as RigidBody3D).global_position - global_position
		d.y = 0.0
		(body as RigidBody3D).apply_central_impulse(d.normalized() * (body as RigidBody3D).mass * clampf(_last_lin.length() * 0.18, 1.5, 6.0))
	if dv > 2.0:
		hit_wall.emit(dv)


## Wall scrape: bleed some speed and kill spin so walls guide instead of trap.
func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	_pre_hit_t = maxf(_pre_hit_t - state.step, 0.0)
	for c in state.get_contact_count():
		var n := state.get_contact_local_normal(c)
		var other := state.get_contact_collider_object(c)
		# Traffic drives kinematic (infinite mass, a wall). On contact it turns into a real
		# body (corridor_traffic.crash) and the car keeps the speed it had, so the next step
		# is a proper crash between two masses.
		if other is AnimatableBody3D and (other as Node).has_meta("traffic"):
			if _pre_hit_t <= 0.0:
				_pre_hit_vel = _last_lin
			_pre_hit_t = 0.15
			# Until it turns rigid it is still a kinematic wall pushing in: no launch off it.
			state.linear_velocity = Vector3(_pre_hit_vel.x, clampf(_pre_hit_vel.y, -4.0, 1.0), _pre_hit_vel.z)
			state.angular_velocity = state.angular_velocity.limit_length(2.5)
			((other as Node).get_meta("traffic") as Object).call_deferred("crash", other, self, _pre_hit_vel)
			continue
		# Other kinematic bodies: never let a contact launch the car into the air.
		if other is AnimatableBody3D:
			var lv := state.linear_velocity
			if lv.y > 1.5 or lv.y < -4.0:
				state.linear_velocity = Vector3(lv.x, clampf(lv.y, -4.0, 1.5), lv.z)
			state.angular_velocity = state.angular_velocity.limit_length(2.5)
		if ability == "tamarro" and absf(n.y) < 0.5 and not (state.get_contact_collider_object(c) is RigidBody3D):
			# Tamarro: slide along the wall keeping the speed it had.
			var keep := _last_lin - n * minf(_last_lin.dot(n), 0.0)
			state.linear_velocity = state.linear_velocity.lerp(keep, 0.6)
		if absf(n.y) < 0.5:
			var av := state.angular_velocity
			state.angular_velocity = av.lerp(Vector3(av.x, av.y * 0.9, av.z), 0.5)


func reset_to(xf: Transform3D) -> void:
	global_transform = xf
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	gear = 1
	rpm = IDLE
	boost = 0.0
	drifting = false
	_trans_dir = 0.0
	_counter_t = 0.0
	_steer_smooth = 0.0
	for i in 4:
		_prev_compress[i] = 0.0
