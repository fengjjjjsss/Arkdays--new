## ===== Actual vehicle animation, release-signal timing and cancellation regression =====
extends SceneTree

var _checks: int = 0 ## Number of executed assertions.
var _failures: int = 0 ## Accumulated failures.
var _evidence: Array[Dictionary] = [] ## Actual release timestamps and geometry.

## Wait for autoload initialization before constructing actors.
func _initialize() -> void:
	_run.call_deferred()

## Record an assertion without abandoning the remaining cases.
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("WEAPON_PATTERN_FAIL " + label)

## Monotonic seconds preserve real timer spacing at the engine's physics rate.
func _now() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0

## Create a stationary real actor; its child weapon keeps its own physics updates.
func _actor(room: Node2D, kind: String, faction: String, point: Vector2) -> Node2D:
	var actor: Node2D = (load("res://resources/enemies/common/chapter4_actor.gd") as Script).new() as Node2D
	var config: Chapter4ActorConfig = ((load("res://resources/config/chapter4_unit_catalog.gd") as Script).actor_config(kind) as Chapter4ActorConfig).duplicate() as Chapter4ActorConfig
	if faction == "support":
		config.max_hp = 100000
		config.attacks_enabled = false
	actor.call("configure", config, faction, null, Vector2.ZERO)
	actor.position = point
	room.add_child(actor)
	actor.set_physics_process(false)
	return actor

## Record each real bullet release without replacing the weapon or its timers.
func _shot(origin: Vector2, direction: Vector2, damage: float, records: Array) -> void:
	records.append({"time":_now(), "origin":origin, "direction":direction, "damage":damage})

## Record each real shell release and warned landing point.
func _shell(point: Vector2, flight: float, damage: float, records: Array) -> void:
	records.append({"time":_now(), "point":point, "flight":flight, "damage":damage})

## Capture the actual completion signal rather than assuming a fixed duration.
func _finished(records: Array) -> void:
	records.append(_now())

## Bound every signal wait so an interrupted coroutine cannot hang validation.
func _wait_done(done: Array, timeout: float) -> bool:
	var deadline: float = _now() + timeout
	while done.is_empty() and _now() < deadline:
		await process_frame
	return not done.is_empty()

## Install observers on the production weapon child.
func _observe(actor: Node, shots: Array, shells: Array, done: Array) -> Node:
	var weapon: Node = actor.get("weapon") as Node
	_check(weapon != null, "production weapon child exists")
	if weapon != null:
		weapon.connect("shot_released", _shot.bind(shots))
		weapon.connect("shell_released", _shell.bind(shells))
		weapon.connect("cycle_finished", _finished.bind(done))
	return weapon

## Exercise complete point-fire and shell cycles with normal animation playback.
func _pattern(kind: String, groups: int, group_size: int, shells_per_pass: int, passes: int, shell_gap: float, cooldown: float) -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var actor: Node2D = _actor(room, kind, "enemy", Vector2(120,120))
	var target: Node2D = _actor(room, "support_placeholder", "support", Vector2(190,120))
	var shots: Array = []
	var shells: Array = []
	var done: Array = []
	var weapon: Node = _observe(actor,shots,shells,done)
	if weapon == null:
		room.queue_free()
		await process_frame
		return
	weapon.set("_shell_cd",999.0)
	actor.call("perform_attack",target)
	await create_timer(1.0).timeout
	var aim_before: Vector2 = weapon.get("_aim")
	target.position += Vector2(0,70)
	var completed: bool = await _wait_done(done,10.0)
	_check(completed,kind+" point-fire completes")
	_check(shots.size() == groups*group_size,kind+" exact bullet count")
	_check(shells.is_empty(),kind+" ordinary fire has no shells")
	var aim_after: Vector2 = weapon.get("_aim")
	_check(absf(rad_to_deg(aim_before.angle_to(aim_after))) <= float(groups-1)*10.0+0.01 and absf(aim_before.angle_to(aim_after)) > 0.01,kind+" moving-target aim correction is weak and bounded")
	for index: int in range(shots.size()):
		_check(is_equal_approx(float(shots[index]["damage"]),1.0),kind+" bullet damage1")
		if index % group_size != 0:
			var gap: float = float(shots[index]["time"])-float(shots[index-1]["time"])
			_check(absf(gap-0.04)<0.04,kind+" point-fire interval0.04")
	for group: int in range(1,groups):
		if shots.size() > group*group_size:
			var gap: float = float(shots[group*group_size]["time"])-float(shots[(group-1)*group_size]["time"])
			_check(absf(gap-1.5)<0.09,kind+" cluster start interval1.5")
	_evidence.append({"actor":kind,"cycle":"bullets","releases":shots.duplicate(true)})
	shots.clear()
	done.clear()
	weapon.set("_shell_cd",0.0)
	actor.call("perform_attack",target)
	completed = await _wait_done(done,10.0)
	_check(completed,kind+" shell skill completes")
	_check(shots.is_empty(),kind+" shells suspend ordinary bullets")
	_check(shells.size() == shells_per_pass*passes,kind+" exact shell count")
	for index: int in range(shells.size()):
		_check(is_equal_approx(float(shells[index]["damage"]),2.5 if kind=="armored_car" else 2.0),kind+" independent shell damage")
		var flight: float = float(shells[index]["flight"])
		_check(is_equal_approx(flight,0.5) if kind=="armored_car" else flight>=1.0 and flight<=2.0,kind+" warned flight duration")
		if index > 0:
			var gap: float = float(shells[index]["time"])-float(shells[index-1]["time"])
			var expected_gap: float = 1.0 if index%shells_per_pass==0 else shell_gap
			_check(absf(gap-expected_gap)<0.09,kind+" shell/pass launch spacing")
		if kind=="armored_car":
			var point: Vector2 = shells[index]["point"]
			_check(point.distance_to(target.global_position)<=10.1,kind+" scatter stays within10px")
	if kind=="helicopter" and shells.size()==shells_per_pass*passes:
		for pass_index: int in range(passes):
			var first: Vector2 = shells[pass_index*shells_per_pass]["point"]
			var last: Vector2 = shells[(pass_index+1)*shells_per_pass-1]["point"]
			var axis: Vector2 = (last-first).normalized()
			for index: int in range(1,shells_per_pass):
				var point: Vector2 = shells[pass_index*shells_per_pass+index]["point"]
				var previous: Vector2 = shells[pass_index*shells_per_pass+index-1]["point"]
				_check(absf(point.distance_to(previous)-24.0)<0.01,"helicopter line spacing24")
				_check(absf((point-first).cross(axis))<0.01,"helicopter five shells are collinear")
		if passes == 2:
			var first_line: Vector2 = shells[0]["point"]
			var second_line: Vector2 = shells[shells_per_pass]["point"]
			var line_axis: Vector2 = ((shells[shells_per_pass-1]["point"] as Vector2)-first_line).normalized()
			_check(absf(absf((second_line-first_line).cross(line_axis))-48.0)<0.01,"helicopter second bombing line shifted perpendicular by48px")
			for index: int in range(shells_per_pass):
				_check((shells[index]["point"] as Vector2).distance_to(shells[shells_per_pass+index]["point"])>47.9,"helicopter passes never repeat landing points")
	await physics_frame
	var shell_cd: float = float(weapon.get("_shell_cd"))
	_check(shell_cd>cooldown-0.25 and shell_cd<=cooldown+0.01,kind+" cooldown starts at final shell release")
	_check(is_equal_approx(float((actor.get("actor_data") as Resource).get("shell_radius")),16.0),kind+" blast radius16")
	_evidence.append({"actor":kind,"cycle":"shells","releases":shells.duplicate(true),"cooldown_after_finish":shell_cd})
	room.queue_free()
	await process_frame

## Cancel during the authored windup, before its final animation frame releases.
func _cancel(reason: String) -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var actor: Node2D = _actor(room,"armored_car","enemy",Vector2(120,120))
	var target: Node2D = _actor(room,"support_placeholder","support",Vector2(190,120))
	var shots: Array = []
	var shells: Array = []
	var done: Array = []
	var weapon: Node = _observe(actor,shots,shells,done)
	if weapon != null:
		weapon.set("_shell_cd",999.0)
		actor.call("perform_attack",target)
		await create_timer(0.06).timeout
		match reason:
			"target_dead": target.set("is_dead",true)
			"source_dead": actor.set("is_dead",true)
			"source_freed": actor.queue_free()
			"stunned": actor.call("apply_stun",2.0)
		await create_timer(1.2).timeout
		_check(shots.is_empty() and shells.is_empty(),reason+" cancels unreleased attacks")
		_evidence.append({"cancel":reason,"shots":shots.size(),"shells":shells.size()})
	room.queue_free()
	await process_frame

## Validate real timers once each and save reproducible evidence outside the project.
func _run() -> void:
	await _pattern("armored_car",2,5,3,1,0.5,12.0)
	await _pattern("helicopter",3,7,5,2,0.2,18.0)
	for reason: String in ["target_dead","source_dead","source_freed","stunned"]:
		await _cancel(reason)
	var output: FileAccess = FileAccess.open("D:/myproject/_artifacts/chapter4_combat/weapon_pattern_events.json",FileAccess.WRITE)
	if output != null:
		output.store_string(JSON.stringify(_evidence,"\t"))
	print("CHAPTER4_WEAPON_PATTERNS_%s checks=%d failures=%d" % ["PASS" if _failures==0 else "FAIL",_checks,_failures])
	quit(0 if _failures==0 else 1)
