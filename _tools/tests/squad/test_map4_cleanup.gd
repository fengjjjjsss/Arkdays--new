extends SceneTree
## 复现正式0-4清场末尾的位置，保留真实地图/角色/带壳敌人。
func _initialize() -> void:
	call_deferred("_run")
## 不启动波次，只复现记录中的末尾战斗状态。
func _run() -> void:
	var room: Node = load("res://scene/map4_squad_test.tscn").instantiate()
	room.set("auto_start", false)
	root.add_child(room)
	current_scene = room
	for index: int in range(4):
		await process_frame
		await physics_frame
	room.set("_stats", {"w": {"damage_dealt": 0, "covered_now": false}, "kingslayer": {"damage_dealt": 0, "covered_now": false}})
	var members: Array = room.get("members")
	var w: Node2D = members[0] as Node2D
	var k: Node2D = members[1] as Node2D
	w.position = Vector2(217.3566, 175.7439)
	k.position = Vector2(293.4768, 153.4583)
	room.call("_select_member", 0)
	var enemies: Array[Node2D] = []
	for point: Vector2 in [Vector2(310.6336, 186.4326), Vector2(315.3004, 186.5182)]:
		var enemy: Node2D = load("res://resources/enemies/common/enemy_shelled.tscn").instantiate() as Node2D
		var config: Resource = enemy.get("config").duplicate()
		config.set("pickup_drop_chance", 0.0)
		enemy.set("config", config)
		enemy.position = point
		room.add_child(enemy)
		enemy.set_physics_process(false)
		enemies.append(enemy)
	var wa: Node = room.get("_ais")[0] as Node
	var ka: Node = room.get("_ais")[1] as Node
	var w_only: bool = "--w-only" in OS.get_cmdline_user_args()
	if w_only:
		room.set("mode", "w")
		k.set_physics_process(false)
		k.position = Vector2(-10000, -10000)
		ka.set("enabled", false)
	Engine.time_scale = 6.0
	Engine.physics_ticks_per_second = 360
	Engine.max_physics_steps_per_frame = 48
	var clear_frame: int = -1
	for frame: int in range(1200):
		await physics_frame
		var alive: int = 0
		for enemy: Node2D in enemies:
			if is_instance_valid(enemy) and not enemy.get("is_dead"):
				alive += 1
		if alive == 0:
			clear_frame = frame
			break
	var stats: Dictionary = room.get("_stats")
	print("MAP4_CLEANUP_" + ("PASS" if clear_frame >= 0 else "FAIL") + ": w_only=" + str(w_only) + " clear_frame=" + str(clear_frame) + " actual_damage=" + str(int(stats["w"]["damage_dealt"]) + int(stats["kingslayer"]["damage_dealt"])))
	room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.4, true, false, true).timeout
	quit(0 if clear_frame >= 0 else 1)
