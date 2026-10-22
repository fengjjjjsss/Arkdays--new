## ===== 碎骨朝向回归：实际输入跨越多轮开枪冷却 =====
extends "res://_tools/tests/support/test_harness.gd"


## 等待自动加载完成后执行真实角色回归。
func _initialize() -> void:
	call_deferred("_run")

## 汇总断言，失败时保留非零退出码。
## 持续异向移动射击必须整段朝向枪口，松开后才恢复移动朝向。
func _run() -> void:
	await process_frame
	root.get_node("GameState").call("reset_run")
	var room: Node = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate()
	root.add_child(room)
	current_scene = room
	await process_frame
	await physics_frame
	room.set_process(false)
	room.set_physics_process(false)
	var skull: Node = null
	for member: Node in room.get("members"):
		member.set_physics_process(false)
		member.set("is_controlled", false)
		if str(member.get("role_id")) == "skullshatterer":
			skull = member
	for ai: Node in room.get("_ais"):
		ai.set_physics_process(false)
	check(skull != null, "真实训练场创建碎骨")
	if skull == null:
		room.queue_free()
		quit(1)
		return
	var cases: Array[Dictionary] = [
		{"move": Vector2.RIGHT, "shoot": Vector2.LEFT, "key": "shoot_left", "facing": &"left"},
		{"move": Vector2.LEFT, "shoot": Vector2.RIGHT, "key": "shoot_right", "facing": &"right"},
		{"move": Vector2.DOWN, "shoot": Vector2.UP, "key": "shoot_up", "facing": &"up"},
		{"move": Vector2.UP, "shoot": Vector2.DOWN, "key": "shoot_down", "facing": &"down"},
	]
	for controlled: bool in [false, true]:
		skull.is_controlled = controlled
		for entry: Dictionary in cases:
			var shoot: Vector2 = entry["shoot"] as Vector2
			var move: Vector2 = entry["move"] as Vector2
			var shoot_key: String = str(entry["key"])
			var move_key: String = "move_right" if move == Vector2.RIGHT else ("move_left" if move == Vector2.LEFT else ("move_up" if move == Vector2.UP else "move_down"))
			skull.ai_move_input = move
			skull.ai_shoot_input = shoot
			if controlled:
				Input.action_press(move_key)
				Input.action_press(shoot_key)
			var wrong_frames: int = 0
			var moving_frames: int = 0
			for frame: int in range(90):
				skull.global_position = Vector2(144, 104)
				skull._physics_process(1.0 / 60.0)
				if skull.visual_facing != entry["facing"]:
					wrong_frames += 1
				if skull.velocity.length_squared() > 1.0:
					moving_frames += 1
				await physics_frame
			check(wrong_frames == 0, "%s %s 持续射击90帧朝向稳定，错误%d帧" % ["主控" if controlled else "AI", str(entry["facing"]), wrong_frames])
			check(moving_frames == 90, "异向射击保留移动")
			if controlled:
				Input.action_release(shoot_key)
			skull.ai_shoot_input = Vector2.ZERO
			skull.set("_gun_pose_left", 0.0)
			skull._physics_process(1.0 / 60.0)
			check(skull.visual_facing == skull._skull_direction_facing(move), "松开射击后恢复移动朝向")
			if controlled:
				Input.action_release(move_key)
	skull.velocity = Vector2.RIGHT * 30.0
	skull.set("_gun_pose_left", 0.0)
	skull.set("_attack_elapsed", 0.1)
	skull.set("_attack_dir", Vector2.LEFT)
	skull._update_skull_pose()
	check(skull.visual_facing == &"left", "独立刺刀动作朝向攻击方向")
	room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.2).timeout
	print("SKULL_FACING_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)