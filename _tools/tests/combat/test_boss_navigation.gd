## ===== 实际竞技场碎骨窄路物理回归，可用--baseline核对历史实现 =====
extends SceneTree
var _failures: int = 0
var _checks: int = 0
## 等autoload准备后读取真实场景。
func _initialize() -> void:
	call_deferred("_run")
## 沿真实竞技场N1/N2及邻近主路实际行走，拒绝停滞与瞬移。
func _run() -> void:
	change_scene_to_file("res://scene/floor2/floor2_arena.tscn")
	await process_frame
	await process_frame
	await physics_frame
	await physics_frame
	await create_timer(0.12).timeout
	paused = false
	var room: Node2D = current_scene as Node2D
	room.get_node("WaveSpawner").set_physics_process(false)
	room.get_node("WaveSpawner").set_process(false)
	room.get_node("Player").set_physics_process(false)
	room.get_node("Player").set("dev_invincible", true)
	(room.get_node("Player") as Node2D).position = Vector2(248, 184)
	var goals: Array[Vector2] = []
	for name: String in ["W7", "N1", "N2", "W5", "N2", "N1", "W7"]:
		goals.append((room.get_node(name) as Node2D).position)
	for guard: Node in get_nodes_in_group(&"enemy"):
		guard.queue_free()
	await physics_frame
	var boss: CharacterBody2D = (load("res://resources/enemies/sarkaz/enemy_skullshatterer.tscn") as PackedScene).instantiate() as CharacterBody2D
	if "--baseline" in OS.get_cmdline_user_args():
		var cfg: Resource = boss.get("config") as Resource
		boss.set_script(load("res://.godot/skullshatterer_baseline.gd"))
		boss.set("config", cfg)
	room.add_child(boss)
	boss.global_position = goals.pop_front()
	boss.set("_attack_cd", 999.0)
	boss.set("_melee_cd", 999.0)
	boss.set("can_teleport_escape", false)
	if not "--baseline" in OS.get_cmdline_user_args():
		boss.call("_fire_grenades", goals[0])
		var markers: Array = boss.get("_hazards") as Array
		_expect(markers.size() == 3, "实际墙边窄路仍发射三枚榴弹")
		var valid_landings: bool = true
		for index: int in range(markers.size()):
			var landing: Node2D = markers[index] as Node2D
			valid_landings = valid_landings and bool(boss.call("_is_grenade_floor", landing.global_position))
			for previous: int in range(index):
				valid_landings = valid_landings and landing.global_position.distance_to((markers[previous] as Node2D).global_position) >= 16.0
			landing.queue_free()
		_expect(valid_landings, "墙边散射三个独立真实地板落点，无墙内或空画布")
		await process_frame
		markers.clear()
	var reached: int = 0
	var max_step: float = 0.0
	for goal: Vector2 in goals:
		var route: Array[Vector2] = [goal]
		boss.call("set_patrol_points", route, 0, false)
		var arrived: bool = false
		for frame: int in range(1200):
			var before: Vector2 = boss.global_position
			await physics_frame
			max_step = maxf(max_step, before.distance_to(boss.global_position))
			if boss.global_position.distance_to(goal) <= 2.5:
				arrived = true
				break
		_expect(arrived, "实际竞技场到达%s，最后位置%s" % [goal, boss.global_position])
		if arrived:
			reached += 1
		else:
			break
	_expect(max_step <= 1.5, "只靠碰撞行走，无瞬移，单帧最大位移%.3f" % max_step)
	print("BOSS_NAV_", "PASS" if _failures == 0 else "FAIL", ": checks=", _checks, " reached=", reached, " failures=", _failures)
	room.queue_free()
	await process_frame
	var audio: Node = root.get_node_or_null("AudioManager")
	if audio != null:
		for voice: Node in audio.get_children():
			if voice is AudioStreamPlayer:
				(voice as AudioStreamPlayer).stop()
				(voice as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	quit(0 if _failures == 0 else 1)
## 汇总真实断言而不中断退出。
func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("PASS: ", label)
	else:
		_failures += 1
		push_error("FAIL: " + label)
