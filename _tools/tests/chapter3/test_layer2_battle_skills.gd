## ===== 第二层三位首领：战斗模式专属时序、伤害与锁定回归 =====
extends "res://_tools/tests/support/test_harness.gd"

const PATHS: Script = preload("res://scene/combat/enemy_paths.gd")

## 从真实房间加载战斗脚本，禁用自动推进以精确定位警告与生效帧。
func _initialize() -> void:
	_run.call_deferred()

## 切换正式房间并冻结流程。
func _room(path: String) -> Node2D:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("run_mode", "battle")
	state.set("crisis_level", 1)
	check(change_scene_to_file(path) == OK, "load " + path)
	await scene_changed
	current_scene.process_mode = Node.PROCESS_MODE_DISABLED
	await physics_frame
	return current_scene as Node2D

## 用生产场景生成士兵或穿刺手。
func _unit(room: Node, key: String, point: Vector2) -> Variant:
	var unit: Node2D = (load(PATHS.scene_path("enemy_sarkaz_" + key)) as PackedScene).instantiate() as Node2D
	unit.position = point
	room.add_child(unit)
	return unit

## 只统计尚未排队回收的指定技能。
func _count(kind: String) -> int:
	var count: int = 0
	for hazard: Node in get_nodes_in_group(&"centurion_hazard"):
		if hazard.get("kind") == kind and not hazard.is_queued_for_deletion():
			count += 1
	return count

## 逐房独立验证并释放声音。
func _run() -> void:
	await _centurion()
	await _sentinel()
	await _piercer()
	await _wind_routes()
	current_scene.queue_free()
	current_scene = null
	await process_frame
	await release_test_audio(self)
	print("LAYER2_SKILLS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 共鸣中点、落点半径、原台位与血战派生动作。
func _centurion() -> void:
	var room: Node2D = await _room("res://scene/chapter3/chapter3_heart.tscn")
	var boss: Variant = room.get_node("Centurion")
	var actor: Variant = room.get_node("Player")
	check(boss._battle, "battle skill switch enabled")
	boss._begin_resonance()
	var beam: Variant = boss._beam
	var middle: Vector2 = beam.global_position.lerp(beam.endpoint, 0.5)
	check(beam.ai_danger_at(middle, Vector2.ZERO, 0.8) == 0.0, "resonance waits 1.5s")
	beam._physics_process(1.0)
	check(beam.ai_danger_at(middle, Vector2.ZERO, 0.8) > 0.0, "AI sees midpoint of beam")
	await _capture("resonance", middle, 1.5)
	actor.global_position = middle
	actor.shield_cells = 0
	actor.current_hp = 30.0
	beam._physics_process(0.55)
	check(beam._hit.has(actor.get_instance_id()), "beam hits ground")
	var next: float = beam._hit.get(actor.get_instance_id(), 0.0)
	beam._physics_process(0.7)
	check(beam._hit.get(actor.get_instance_id()) == next, "beam per-target cooldown")
	beam._physics_process(0.11)
	check(float(beam._hit.get(actor.get_instance_id(), 0.0)) > next, "beam repeats after 0.8s")
	actor.set_meta(&"on_platform", true)
	beam._hit.clear()
	beam._physics_process(0.81)
	check(beam._hit.is_empty(), "elevation avoids resonance")
	actor.remove_meta(&"on_platform")
	beam.queue_free()
	await process_frame
	boss.begin_second_phase()
	actor.global_position = boss.global_position + Vector2(150, 0)
	boss._begin_leap(actor)
	check(boss._landing.distance_to(boss.global_position) <= 128.0 and boss._leap_cd == 14.0, "bounded leap")
	var cast: Variant = boss._casts[0]
	check(cast.radius == 40.0 and cast.warning_duration == 1.0 and cast.is_in_group(&"battle_warning"), "leap warning")
	cast._physics_process(0.6)
	await _capture("leap", boss._landing)
	boss._step_action(1.01)
	check(boss.global_position == boss._landing and boss.action == "leap", "leap lands and recovers")
	room.get_node("MainlineSquad").set("cinematic", false)
	actor.global_position = boss._landing
	actor.is_invincible = false
	actor.current_hp = 30.0
	cast._physics_process(0.41)
	check(actor.current_hp < 30.0, "leap damages a live operator")
	check(cast._fired and not cast.is_in_group(&"battle_warning"), "leap bursts once")
	check(cast._burst_damage(20.0) == 3.5 and cast._burst_damage(20.1) == 2.0 and cast._burst_damage(40.0) == 2.0 and cast._burst_damage(40.1) == 0.0, "separate rings")
	boss._step_action(1.2)
	check(boss.action == "idle", "recovery ends")
	boss.current_hp = boss.max_hp * 0.35
	boss._try_switch_boss_phase()
	check(boss._ruins.size() == 6, "preserve original six sites")
	boss._step_platform_waves(4.6, true)
	boss._begin_fire()
	check(_count("roaming_fire") == 4 and boss._inferno_next, "four pillars alternate")
	boss._cancel_action()
	for hazard: Node in get_nodes_in_group(&"centurion_hazard"):
		hazard.queue_free()
	await process_frame
	boss._begin_inferno()
	check(_count("inferno") == 3 and boss._inferno_cd == 22.0, "three delayed explosions")
	for warning: Node2D in boss._casts:
		warning.call("_physics_process", 0.65)
	await _capture("inferno", Vector2(320, 224), 1.32)
	for burst: Node2D in boss._casts:
		check(burst.global_position in boss._ruins, "inferno on destroyed site")
		burst.call("_physics_process", 0.56)
	check(_count("blade") == 12, "four blades per site")
	boss._cancel_action()
	boss.current_hp = boss.max_hp * 0.20
	boss._tick_battle(0.01)
	boss._begin_attack()
	boss._step_action(0.91)
	check(boss._action_index == 5 and _count("blade") == 17, "bloodbath five slashes")
	boss._cancel_action()
	boss._begin_charge(actor.global_position)
	boss._end_charge()
	check(_count("blade") == 18 and boss.action == "plant", "spin ends with cleave")
	boss._tick_battle(16.0)
	check(boss._rage_left == 0.0, "no second bloodbath")

## 真实护卫死亡、反噬、速度清理与最后号令。
func _sentinel() -> void:
	var room: Variant = await _room("res://scene/battle/layer2/layer2_sentinel.tscn")
	room._spawn_sentinel(3)
	room.fallen_count = 3
	var holder: Variant = room.sentinel
	var blade: Variant = _unit(room, "blade", Vector2(200, 210))
	var archer: Variant = _unit(room, "archer", Vector2(240, 210))
	room._advance_orders(4.9)
	check(holder.pact.is_empty(), "guards wait five seconds")
	room._advance_orders(0.11)
	check(holder.pact.size() == 2 and blade.has_meta(&"battle_priority"), "two priority targets")
	holder.modulate.a = 1.0
	room._banner.hide()
	await _capture("pact", Vector2(265, 240))
	var hp: float = holder.current_hp
	var blade_hp: float = blade.current_hp
	var archer_hp: float = archer.current_hp
	holder._apply_resolved_damage(4.0)
	check(holder.current_hp == hp - 2 and blade.current_hp == blade_hp - 1 and archer.current_hp == archer_hp - 1, "50/25/25 split")
	blade._apply_resolved_damage(999.0)
	check(is_equal_approx(holder.current_hp, hp - 2 - hp * 0.05) and not blade.has_meta(&"battle_priority"), "first guard backlash")
	archer._apply_resolved_damage(999.0)
	check(holder.exposed_left == 2.0 and is_equal_approx(holder.current_hp, hp * 0.9 - 2), "second guard exposes sentinel")
	hp = holder.current_hp
	holder._apply_resolved_damage(2.0)
	check(holder.current_hp == hp - 3.0, "exposure amplifies damage")
	blade.hide()
	archer.hide()
	blade = _unit(room, "blade", Vector2(200, 210))
	archer = _unit(room, "archer", Vector2(240, 210))
	room._assign_watch()
	check(room._watch.size() == 2 and blade.sentinel_flag != null, "two flag guards")
	room._release_watch()
	for index: int in range(3):
		room.apply_standard(blade, 0.1, 0.0, 1.0)
	(room.get_node("Player") as Node2D).global_position = Vector2(300, 230)
	holder.current_hp = holder.max_hp * 0.5
	room._advance_orders(0.01)
	check(blade._order_wait and archer._order_wait, "all units stop")
	await _capture("order", Vector2(265, 240))
	var locked: Vector2 = blade._order_goal
	for actor: Node2D in get_nodes_in_group(&"player"):
		actor.global_position += Vector2(60, 50)
	room._advance_orders(0.81)
	check(blade._order_goal == locked and blade._rush_left > 0.0 and not archer._order_wait, "old location retained")
	check(blade.get_meta(&"sentinel_standard_stacks").size() == 1, "two stacks spent")
	room._advance_orders(0.1)
	check(not blade._order_wait and room._ordered, "one command")

## 冠军零层抢跑、预判超车、撞晕中止及无风保底。
func _piercer() -> void:
	var room: Node2D = await _room("res://scene/battle/layer2/layer2_piercer.tscn")
	var runner: Variant = _unit(room, "piercer", Vector2(220, 270))
	var target: Variant = room.get_node("Player")
	target.global_position = runner.global_position + Vector2(5, 0)
	var goal: Vector2 = runner._steer_point(0.1, target.global_position)
	check(runner._wind_zone >= 0 and goal != target.global_position, "close target cannot distract")
	runner._race_action(0.2, goal, target)
	check(runner._launch_warning > 0.0 and runner.velocity.is_zero_approx(), "start warning")
	target.global_position = runner.global_position + Vector2(75, -20)
	await _capture("launch", runner.global_position)
	runner._race_action(0.26, goal, target)
	check(runner._launch_left == 1.5, "start burst")
	runner._set_level(2)
	target.velocity = Vector2(40, 0)
	runner._pass_cd = 0.0
	runner._race_action(0.01, goal, target)
	check(runner._pass_goal == target.global_position + Vector2(20, 0), "predict half second")
	check(runner.is_in_group(&"battle_warning") and runner.get_meta(&"battle_mark_id") == target.get_instance_id(), "overtake HUD target")
	check(runner.ai_danger_at(runner._pass_goal, Vector2.ZERO, 0.8) > 0.0, "AI detects overtake path")
	runner.queue_redraw()
	await _capture("pass", runner.global_position)
	runner._tick_race(0.81)
	var direction: Vector2 = runner.heading
	runner._race_action(0.05, target.global_position + Vector2(0, 100), target)
	check(runner.heading == direction and not runner.is_in_group(&"battle_warning"), "overtake commits direction")
	runner.crash_wall()
	check(runner.stun_left == 3.0 and runner._pass_left == 0.0, "impact interrupts")
	runner.current_hp = runner.max_hp * 0.4
	runner._tick_race(1.0)
	check(is_equal_approx(runner._final_left, 19.0), "last lap")
	runner._wind_zone = -1
	runner._launch_cd = 0.0
	runner._race_action(0.46, goal, target)
	check(runner.level == 1 and runner._launch_cd == 6.0 and runner._boost_turn == 0.5, "foot start without wind")

## 从中心红门真实起跑，分别验证全顺风和必须先逆行到上游的两种极端风向。
func _wind_routes() -> void:
	var room: Node2D = await _room("res://scene/battle/layer2/layer2_piercer.tscn")
	var currents: Variant = get_first_node_in_group(&"piercer_air_currents")
	var rate: float = Engine.time_scale
	Engine.time_scale = 1.0
	for sign_value: int in [1, -1]:
		for i: int in 8:
			currents.set_sign(i, sign_value)
		var runner: Variant = _unit(room, "piercer", room.get("ring_center"))
		runner.process_mode = Node.PROCESS_MODE_ALWAYS
		var ticks: int = 0
		while runner.level == 0 and ticks < 360:
			await physics_frame
			ticks += 1
		print("WIND sign=",sign_value," ticks=",ticks," position=",runner.global_position)
		check(runner.level > 0 and runner._zone >= 0 and not runner._foot_start,"physical wind pickup %s" % sign_value)
		runner.queue_free()
		await process_frame
	Engine.time_scale = rate

## 可选图形回归，传入项目外输出目录后截取实际世界层。
func _capture(label: String, center: Vector2, scale: float = 3.0) -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty() or DisplayServer.get_name() == "headless":
		return
	for label_node: Node in root.find_children("*", "Label", true, false):
		if label_node.get_parent().name == "LevelIntro":
			(label_node as Label).hide()
	for layer: Node in current_scene.find_children("*", "CanvasLayer", true, false):
		if "HUD" in layer.name or layer.name in ["UI", "LevelIntro"]:
			(layer as CanvasLayer).hide()
	var camera: Camera2D = Camera2D.new()
	camera.process_mode = Node.PROCESS_MODE_ALWAYS
	camera.position = center
	camera.zoom = Vector2.ONE * scale
	current_scene.add_child(camera)
	camera.make_current()
	camera.force_update_scroll()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	if image.get_width() > 1280:
		image.resize(1280, 720, Image.INTERPOLATE_LANCZOS)
	check(image.save_png(args[0].path_join("layer2_" + label + ".png")) == OK, "capture " + label)
	camera.queue_free()
