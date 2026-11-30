extends "res://tools/verify_survivor_walk.gd"

func run() -> void:
	WastelandSave.root_override = "user://verification/survivor-stopping-%d" % OS.get_process_id()
	config = WastelandSave.default_world()
	config.seed = 2817
	var args := OS.get_cmdline_user_args()
	if "--ramp" not in args:
		var firm := await _flat_stop("stone")
		var snow := await _flat_stop("packed_snow")
		check(snow > firm * 1.2, "snow retains more momentum at release relative to approach speed (firm %.2f s, snow %.2f s)" % [firm, snow])
	if "--flat" not in args: await _ramp_stop()
	print("SURVIVOR STOPPING: %d passed, %d failed" % [passed, failures])
	quit(int(failures > 0))

func _start_lane(material: String, tilt: float) -> void:
	seed(2817)
	open_world({})
	session.options.load_options()
	session.clock.hours = 12.0
	session.hordes.next_sim = 1000.0
	player = session.player
	player.rotation.y = 0.0
	var deck := StaticBody3D.new()
	deck.collision_layer = 2
	deck.set_meta("salvage_material", material)
	session.add_child(deck)
	deck.rotation.x = deg_to_rad(tilt)
	var surface := player.global_position + Vector3.UP * 22.0
	deck.global_position = surface - deck.global_basis.y * 0.2
	WastelandLook.collider(deck, Vector3(24, 0.4, 54), Vector3.ZERO)
	player.global_position = surface + Vector3.UP * 0.08
	session.controls_enabled = true
	session.simulation_paused = false
	for tick in 70: await physics_frame
	rig = player.live_avatar.active_motion

func _flat_stop(material: String) -> float:
	await _start_lane(material, 0.0)
	_key(KEY_W, true)
	_key(KEY_SHIFT, true)
	await _sample(75)
	var previous := player.global_position
	await _sample(12)
	var speed := (player.global_position - previous).dot(Vector3.FORWARD) * Engine.physics_ticks_per_second / 12.0
	_key(KEY_W, false)
	_key(KEY_SHIFT, false)
	var release := await _forward_overshoot(72)
	check(speed > 4.0, "%s approaches the stop under sprint input at %.2f m/s" % [material, speed])
	if material == "stone":
		check(release < 0.80, "firm-ground sprint release carries at most 0.80 m (%.3f m)" % release)
		_key(KEY_W, true)
		_key(KEY_SHIFT, true)
		await _sample(80)
		_key(KEY_W, false)
		_key(KEY_S, true)
		var reverse := await _forward_overshoot(45)
		check(reverse < 0.75 and player.get_real_velocity().dot(Vector3.BACK) > 2.0, "opposite input reverses with limited forward carry (%.3f m)" % reverse)
		_key(KEY_SHIFT, false)
		_key(KEY_S, false)
	print("%s sprint stop %.3f m from %.2f m/s" % [material, release, speed])
	await close_world()
	return release / maxf(0.1, speed)

func _forward_overshoot(ticks: int) -> float:
	var start := _positions()
	var peak := 0.0
	for tick in ticks:
		await physics_frame
		var travel := _travel(start, _positions(), Vector3.FORWARD)
		peak = maxf(peak, maxf(travel.x, travel.y))
	return peak

func _ramp_stop() -> void:
	await _start_lane("stone", 25.0)
	var up := Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(25.0))
	var normal := player.get_floor_normal()
	check(player.is_on_floor() and normal.angle_to(Vector3.UP) > deg_to_rad(24.0), "player stands on the 25-degree ramp")
	await _check_ramp_rest("standing", up)
	var start := _positions()
	_key(KEY_W, true)
	await _sample(80)
	_key(KEY_W, false)
	var climb := _travel(start, _positions(), up)
	check(minf(climb.x, climb.y) > 1.5, "walking uphill advances the capsule and physical pelvis (%.2f / %.2f m)" % [climb.x, climb.y])
	await _sample(35)
	await _check_ramp_rest("after releasing uphill input", up)
	player.rotation.y = PI
	start = _positions()
	_key(KEY_W, true)
	await _sample(80)
	_key(KEY_W, false)
	var descent := _travel(start, _positions(), -up)
	check(minf(descent.x, descent.y) > 1.5, "walking downhill advances the capsule and physical pelvis (%.2f / %.2f m)" % [descent.x, descent.y])
	var at_release := _positions()
	var lowest := Vector2.ZERO
	var rebound := 0.0
	for tick in 35:
		await physics_frame
		var travel := _travel(at_release, _positions(), up)
		lowest = lowest.min(travel)
		rebound = maxf(rebound, maxf(travel.x - lowest.x, travel.y - lowest.y))
	check(rebound < 0.08, "downhill braking avoids uphill rebound (%.3f m)" % rebound)
	await _check_ramp_rest("after releasing downhill input", up)
	await close_world()

func _check_ramp_rest(stage: String, up: Vector3) -> void:
	var start := _positions()
	var peak := 0.0
	for tick in 240:
		await physics_frame
		var travel := _travel(start, _positions(), up)
		peak = maxf(peak, maxf(absf(travel.x), absf(travel.y)))
	var net := _travel(start, _positions(), up)
	check(peak < 0.08, "on ramp %s, four seconds of no input hold position (peak %.3f m, net uphill capsule/pelvis %.3f / %.3f m)" % [stage, peak, net.x, net.y])
