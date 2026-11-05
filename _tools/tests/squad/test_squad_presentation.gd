extends "res://_tools/tests/support/test_harness.gd"

## ===== 实际主线角色、信号和事件字幕验收 =====

## autoload就绪后加载原奖励房。
func _initialize() -> void:
	call_deferred("_run")

## 失败输出ERROR并用于最终退出状态。
## 清空冷却仅隔离事件fixture，实际触发仍用真实角色信号。
func _fresh_barks(barks: Node, members: Array) -> void:
	var typed: Array[Node2D] = []
	for member: Node2D in members:
		typed.append(member)
	barks.call("bind_members", typed)
	barks.call("set_enabled", true)
	barks.set("common_bark_chance", 1.0)
	for state: Dictionary in (barks.get("_states") as Dictionary).values():
		state["cooldown"] = 0.0

## 读取实际头顶字幕，不以事件队列是否存在代替显示结果。
func _caption(barks: Node, member: Node) -> String:
	var state: Dictionary = (barks.get("_states") as Dictionary)[member.get_instance_id()]
	return str((state["label"] as Label).text) if (state["label"] as Label).visible else ""

## 真实角色受伤、救援起手、复活和敌人死亡驱动台词。
func _run() -> void:
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("kingslayer_unlocked", true)
	change_scene_to_file("res://scene/floor1/floor1_reward.tscn")
	await scene_changed
	for index: int in range(10):
		await process_frame
	var room: Node = current_scene
	var manager: Node = room.get_node("MainlineSquad")
	manager.set_physics_process(false)
	var dialogue: Node = manager.get("_dialogue")
	dialogue.set_process(false)
	var members: Array = manager.get("members")
	for member: Node in members:
		member.set_physics_process(false)
	for ai: Node in manager.get("_ais"):
		ai.set_physics_process(false)
	manager.set("cinematic", false)
	var w: Node2D = members[0] as Node2D
	var king: Node2D = members[1] as Node2D
	var marker: Node = room.get_node("ControlFootMarker")
	_check(marker.get_parent() == room and marker.get_index() < w.get_index() and marker.get_index() < king.get_index(), "地面主控圈绘制在两名角色下面")
	var half: Vector2 = marker.get_script().get_script_constant_map()["HALF_SIZE"]
	_check(half.x < 8.0 and half.y < half.x * 0.5, "主控圈缩小且拉扁")
	_check(room.get_node("SquadFloorHint0").get("text") == "Q  切换主控" and room.get_node("SquadFloorHint1").get("text") == "F  切换阵型", "常驻地板Q/F谏言")
	_check((room.get_node("SquadFloorHint0") as Control).position.y >= 284.0, "地板谏言放在奖励面板下方")
	var frames: SpriteFrames = (king.get("body_sprite") as AnimatedSprite2D).sprite_frames
	var face: AtlasTexture = frames.get_frame_texture(&"normal_down", 0) as AtlasTexture
	_check(face.get_size() == Vector2(128, 128), "弑君者使用64px本体的128px帧")
	_check(frames.get_frame_count(&"normal_down") == 8 and frames.get_frame_count(&"attack_up") == 8, "新移动与单次攻击完整八帧")
	var king_body: AnimatedSprite2D = king.get("body_sprite") as AnimatedSprite2D
	_check(is_equal_approx(king_body.position.y + 32.0 * king_body.scale.y, 11.0), "64px弑君者保持原脚底与世界大小")
	var w_body: AnimatedSprite2D = w.get("body_sprite") as AnimatedSprite2D
	_check(w_body.sprite_frames.get_frame_count(&"normal_down") == 8 and is_equal_approx(w_body.position.y + 32.0 * w_body.scale.y, 12.0), "W完整八帧移动且脚底固定")
	var skull_visual: Script = load("res://scene/actors/skull_actor_visual.gd") as Script
	var skull_body_height: float = 26.0 * float(skull_visual.get_script_constant_map()["ACTOR_BODY_SCALE"])
	_check(is_equal_approx(64.0 * w_body.scale.x, skull_body_height), "W显示本体与可玩碎骨同为23.4px")
	_check(is_equal_approx(64.0 * king_body.scale.x, skull_body_height), "弑君者显示本体与可玩碎骨同为23.4px")
	# 静止使用双脚轻分的独立站姿，身体待机与走路播放互不混用。
	w.set("velocity", Vector2.ZERO)
	w.call("_update_animation")
	king.call("_sync_pose", &"idle_down", 0.0)
	_check(not w_body.is_playing() and w_body.frame == 0 and not king_body.is_playing() and king_body.frame == 0, "两人静止均锁站姿，不播行走")
	_check(str(w_body.animation).begins_with("idle_") and king_body.animation == &"idle_down", "静止选择独立双脚略分站姿，不借用行走帧")
	_check(is_equal_approx(w_body.sprite_frames.get_animation_speed(&"normal_down"), 13.5) and is_equal_approx(frames.get_animation_speed(&"normal_down"), 13.5) and is_equal_approx(frames.get_animation_speed(&"sprint_down"), 21.0), "W与弑君者行走/冲刺帧速提高50%")
	_check(is_equal_approx(frames.get_animation_speed(&"attack_down"), 25.0) and is_equal_approx(frames.get_animation_speed(&"dodge_down"), 10.0), "攻击与翻滚帧速保持原值")
	await create_timer(0.25).timeout
	_check(w_body.frame == 0 and king_body.frame == 0, "静止等待后腿帧不推进")
	w.set("_w_idle_clock", 0.0)
	w.call("_update_body_breath", 0.2, true)
	_check(is_equal_approx(w_body.position.y + 32.0 * w_body.scale.y, 12.0), "W待机呼吸保持脚底固定，不再蹦起")
	_check(w_body.scale.y > w_body.scale.x and w_body.scale.y <= w_body.scale.x * 1.0121, "W待机轻微呼吸幅度不超过1.2%")
	var w_idle_material: ShaderMaterial = w_body.material as ShaderMaterial
	_check(bool(w_idle_material.get_shader_parameter("idle_sway_enabled")) and float(w_idle_material.get_shader_parameter("idle_sway_phase")) > 0.0, "W静止开启局部衣发摆动")
	w.call("_update_body_breath", 0.0, false)
	_check(is_equal_approx(w_body.position.y + 32.0 * w_body.scale.y, 12.0), "W结束待机恢复脚底基准")
	_check(not bool(w_idle_material.get_shader_parameter("idle_sway_enabled")), "W移动关闭衣发待机摆动")
	_check(is_equal_approx(w_body.scale.y, w_body.scale.x), "W移动恢复基础比例，不累积呼吸缩放")
	king.set("_idle_clock", 0.0)
	king.call("_update_body_breath", 0.25, true)
	_check(king_body.scale.y > king_body.scale.x and is_equal_approx(king_body.position.y + 32.0 * king_body.scale.y, 11.0), "弑君者静止呼吸，脚底不漂移")
	king.call("_update_body_breath", 0.0, false)
	w.set("velocity", Vector2.RIGHT)
	w.call("_update_animation")
	king.call("_sync_pose", &"normal_down", -1.0)
	_check(w_body.is_playing() and king_body.is_playing(), "同朝向重新移动恢复行走，不需转向")
	w.set("velocity", Vector2.ZERO)
	_check(FileAccess.get_file_as_bytes("res://resources/texture/squad/kingslayer_portrait.png") == FileAccess.get_file_as_bytes("res://art_source/references/squad/kingslayer_portrait_hair_chin_source.png"), "弑君者使用确认原图，没有24px二次重采样")
	var portrait_script: Script = load("res://scene/ui/squad_portraits.gd") as Script
	var cropped: PackedByteArray = (portrait_script.for_role("kingslayer") as Texture2D).get_image().get_data()
	var hud_king: PackedByteArray = (portrait_script.hud_portrait("kingslayer") as Texture2D).get_image().get_data()
	var w_icon: Image = (portrait_script.for_role("w") as Texture2D).get_image()
	var hud_w: PackedByteArray = (portrait_script.hud_portrait("w") as Texture2D).get_image().get_data()
	_check(w_icon.get_used_rect().size.x > 32, "W头像使用现行正面半身素材（HUD缩放到32px）")
	var portraits: int = 0
	var hud_portraits: int = 0
	for node: Node in room.find_children("*", "TextureRect", true, false):
		var portrait: TextureRect = node as TextureRect
		if portrait.texture == null:
			continue
		var data: PackedByteArray = portrait.texture.get_image().get_data()
		if data == cropped:
			portraits += 1
		elif (data == hud_king or data == hud_w) and portrait.is_visible_in_tree():
			hud_portraits += 1
	_check(portraits >= 1, "对白使用原尺寸的弑君者专属头像")
	_check(hud_portraits == 2, "HUD两个头像都用同一素材的32px版本（不再是几乎看不见的512/1151px原图）")
	var barks: Node = manager.get("_barks")
	barks.set_process(false)
	_fresh_barks(barks, members)
	w.set("shield_cells", 0)
	w.set("is_invincible", false)
	w.call("take_damage", 1)
	barks.call("_process", 0.02)
	_check(_caption(barks, king) == "小心些", "真人真实受伤后搭档提醒")
	_check(float(barks.get("_global_cooldown")) >= 7.9, "两人台词至少间隔8秒")
	var first: String = _caption(barks, king)
	w.call("take_damage", 1)
	barks.call("_process", 0.1)
	_check(_caption(barks, king) == first, "受伤保护与冷却不会连续喊话")
	_fresh_barks(barks, members)
	w.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	barks.call("_process", 0.02)
	_check(_caption(barks, w) == "喜欢我指甲 的颜色吗？", "W强化时触发新台词")
	barks.call("set_enabled", false)
	w.call("force_down")
	_fresh_barks(barks, members)
	w.global_position = Vector2(200, 180)
	king.global_position = Vector2(210, 180)
	king.set("velocity", Vector2.ZERO)
	manager.call("_update_rescue", 0.02)
	barks.call("_process", 0.02)
	_check(_caption(barks, king) == "我来救援", "实际救援进度开始时喊救援台词")
	_fresh_barks(barks, members)
	var rescue_state: Dictionary = (barks.get("_states") as Dictionary)[king.get_instance_id()]
	rescue_state["cooldown"] = 19.0
	rescue_state["since_spoken"] = 5.0
	barks.set("_global_cooldown", 3.0)
	barks.call("_process", 0.02)
	_check(_caption(barks, king).is_empty(), "救援紧急台词仍遵守两人8秒间隔")
	barks.call("_process", 3.01)
	_check(_caption(barks, king) == "我来救援", "救援绕过剩余19秒普通台词冷却，不在排队4秒后丢失")
	_fresh_barks(barks, members)
	barks.set("_global_cooldown", 8.0)
	barks.call("_process", 0.02)
	king.set("is_rescuing", false)
	barks.call("_process", 3.1)
	_check(str((barks.get("_states") as Dictionary)[king.get_instance_id()]["pending"]).is_empty(), "救援中断后取消过时提醒")
	barks.call("set_enabled", false)
	_fresh_barks(barks, members)
	w.call("revive")
	barks.call("_process", 0.02)
	_check(_caption(barks, w) == "干得漂亮", "获救后实际回应队友")
	_fresh_barks(barks, members)
	var enemy: Node2D = load("res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn").instantiate() as Node2D
	enemy.position = Vector2(400, 90)
	room.add_child(enemy)
	enemy.set_physics_process(false)
	barks.call("_watch_enemies")
	enemy.call("_take_damage", 999, king)
	_check(enemy.get("is_dead") == true, "真实精英已被弑君者来源伤害击败")
	await create_timer(1.7).timeout
	barks.call("_process", 0.02)
	_check(_caption(barks, w) == "干得漂亮", "队友击败精英后回应，而非按出怪数量猜测")
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.position = Vector2(220, 180)
	var shape: RectangleShape2D = RectangleShape2D.new()
	shape.size = Vector2(4, 24)
	var collider: CollisionShape2D = CollisionShape2D.new()
	collider.shape = shape
	wall.add_child(collider)
	room.add_child(wall)
	king.set("is_rescuing", false)
	await physics_frame
	_check(float(king.call("estimate_threat_damage", Vector2(234, 180), 2.0)) > 0.0, "弑君者穿墙攻击同步计入Boss未来威胁")
	_check(float(w.call("estimate_threat_damage", Vector2(234, 180), 2.0)) == 0.0, "W射击未来威胁仍被真实墙体阻挡")
	barks.call("set_enabled", false)
	_check(_caption(barks, w).is_empty() and _caption(barks, king).is_empty(), "剧情与清关停止台词")
	room.queue_free()
	await process_frame
	change_scene_to_file("res://scene/squad_test.tscn")
	await scene_changed
	var prototype: Node = current_scene
	var training_members: Array = prototype.get("members")
	var training_marker: Node = prototype.get_node("ControlFootMarker")
	_check(training_marker.get_index() < training_members[0].get_index(), "独立训练场也使用角色下层小椭圆")
	_check(((training_members[1].get("body_sprite") as AnimatedSprite2D).sprite_frames.get_frame_texture(&"normal_down", 0) as AtlasTexture).get_size() == Vector2(128, 128), "独立训练也使用新64px本体图集")
	prototype.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.3).timeout
	print("SQUAD_PRESENTATION_%s: checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)
