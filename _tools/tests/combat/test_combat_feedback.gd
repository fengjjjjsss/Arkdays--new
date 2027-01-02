## ===== 出手与命中分离、分级、同帧去重、暂停和清理 =====
extends "res://_tools/tests/support/test_harness.gd"

const FX: Script = preload("res://scene/effects/combat_feedback.gd")
var room: Node2D
var actors: Array[Node2D] = []

## 等待自动加载完成后再实例化正式战斗场景。
func _initialize() -> void:
	_run.call_deferred()

## 只停战斗物理，动画、材质与房间像素层保留正式流程。
func _spawn(key: String, point: Vector2) -> Node2D:
	var actor: Node2D = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate() as Node2D
	actor.position = point
	room.add_child(actor)
	actor.set_physics_process(false)
	return actor

## 窗口版可选保存原始渲染帧，路径由验证命令传入。
func _capture(name: String) -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		return
	await RenderingServer.frame_post_draw
	var frame: Image = root.get_texture().get_image()
	_check(frame.save_png(args[0].path_join(name + ".png")) == OK, "渲染帧写入项目外")

## 在同一个目标上依次看跳弹、轻重实伤、回弹、碎盾与治疗，检查低帧率下的首拍。
func _contact_sequence(layer: PixelFxLayer, target: Node2D) -> void:
	var names: Array[String] = ["armor", "cut", "heavy", "block", "break", "heal"]
	var durations: Array[float] = [0.145, 0.145, 0.22, 0.22, 0.26, 0.32]
	for i: int in range(names.size()):
		if i == 5:
			FX.restore(target)
		else:
			FX.hit(target, Vector2.LEFT, true, i == 3 or i == 4, i == 4, false, i == 0, i == 2)
		var batch: Node2D = layer.canvas.get_node("CombatFeedback") as Node2D
		batch.set_process(false)
		var cues: Array = batch.get("active")
		_check(cues.size() == 1 and is_equal_approx(cues[0].duration, durations[i]), names[i] + " 单次触发时长")
		batch.call("_process", 1.0 / 30.0)
		_check(cues[0].pose() == 0, names[i] + " 首拍保留")
		for stage: int in range(4):
			if stage > 0:
				cues[0].age = durations[i] * [0.0, 0.34, 0.57, 0.78][stage]
				batch.queue_redraw()
			_check(cues[0].pose() == stage, names[i] + " 逐帧姿态")
			await _capture(names[i] + str(stage))
		batch.call("_process", durations[i])
		_check(cues.is_empty(), names[i] + " 按时退场")

## 三档使用真实配置。命中、护盾、挥击各走独立路径，零伤害和打断不发反馈。
func _run() -> void:
	## 固定帧率测试可跑得比混音器更快，不在画面回归里启动声音通道。
	var audio: Node = root.get_node("AudioManager")
	var pool: Array[AudioStreamPlayer] = audio.get("_sfx_pool")
	var silent: Array[AudioStreamPlayer] = []
	audio.set("_sfx_pool", silent)
	await process_frame
	room = Node2D.new()
	root.add_child(room)
	current_scene = room
	var camera: Camera2D = Camera2D.new()
	camera.zoom = Vector2(3, 3)
	camera.position = Vector2(160, 100)
	room.add_child(camera)
	for row: int in range(2):
		for i: int in range(3):
			var key: String = ["enemy_ranged", "enemy_bomber_elite", "enemy_boss"][i]
			var actor: Node2D = _spawn(key, Vector2(62 + i * 92, 48 + row * 55))
			actors.append(actor)
			if actor.has_node("BossHUD"):
				(actor.get_node("BossHUD") as CanvasLayer).hide()
	var player: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	player.position = Vector2(154, 160)
	room.add_child(player)
	player.set_physics_process(false)
	var victim: Node2D = _spawn("enemy_shelled", Vector2(62, 160))
	var shield: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	shield.position = Vector2(246, 160)
	room.add_child(shield)
	shield.set_physics_process(false)
	shield.set("shield_cells", 2.0)
	await process_frame
	await process_frame
	var layer: PixelFxLayer = PixelFxLayer.for_context(room, &"strike")
	actors[0].call("_begin_volley")
	victim.call("_apply_resolved_damage", 0.0)
	_check(not layer.canvas.has_node("CombatFeedback"), "移动、起手和零伤害均无出手光")
	await _capture("before")
	for i: int in range(6):
		actors[i].call("_show_release", Vector2.RIGHT, i >= 3)
		actors[i].call("_show_release", Vector2.RIGHT, i >= 3)
	var batch: Node = layer.canvas.get_node("CombatFeedback")
	var cues: Array = batch.get("active")
	_check(cues.size() == 6, "同帧散射不叠光")
	for i: int in range(6):
		_check(cues[i].rank == i % 3 and cues[i].kind == (FX.Cue.SHOT if i < 3 else FX.Cue.SWING), "分级与武器形状独立")
	victim.call("_apply_resolved_damage", 0.5, player)
	player.call("receive_attack", 1.0, &"melee", victim)
	shield.call("receive_attack", 1.0, &"melee", victim)
	_check(cues.size() == 9 and cues[6].kind == FX.Cue.HIT and cues[7].kind == FX.Cue.HIT and cues[8].kind == FX.Cue.SHIELD, "实伤和纯扣盾使用不同图形")
	shield.call("receive_attack", 1.0, &"melee", victim)
	_check(cues.size() == 9, "无敌拒伤不补受击光")
	_check(cues[6].armored and not cues[7].armored, "硬壳反溅与普通受击分开")
	var material: ShaderMaterial = victim.get_node("AnimatedSprite2D").material as ShaderMaterial
	_check(is_equal_approx(float(material.get_shader_parameter("hit_strength")), 1.0), "命中当帧最亮")
	batch.set_process(false)
	batch.call("_process", 0.02)
	batch.call("_process", 0.025)
	await _capture("release")
	victim.call("_update_hit_blink", 0.06)
	_check(is_equal_approx(float(material.get_shader_parameter("hit_strength")), 0.25), "半程亮度已平滑衰减")
	batch.call("_process", 0.05)
	await _capture("follow")
	victim.call("_update_hit_blink", 0.07)
	_check(not bool(material.get_shader_parameter("blink_enabled")), "受击结束恢复原色")
	player.call("apply_computed_healing", 0.5)
	_check(cues.size() == 10 and cues.back().kind == FX.Cue.RESTORE, "有效治疗产生独立的上升绿光")
	batch.set_process(true)
	paused = true
	var age: float = cues[0].age
	await process_frame
	await process_frame
	_check(is_equal_approx(cues[0].age, age), "暂停时短特效不流逝")
	paused = false
	await create_timer(0.38).timeout
	_check(not layer.canvas.has_node("CombatFeedback"), "收尾不留活跃绘制节点")
	await _contact_sequence(layer, player)
	for i: int in range(4):
		FX.release(player, Vector2.RIGHT.rotated(i * PI / 2.0), 0, true, false)
	batch = layer.canvas.get_node("CombatFeedback")
	_check((batch.get("active") as Array).size() == 4, "四向开火保留四个方向")
	batch.call("_process", 1.0 / 30.0)
	var first_shot: Variant = (batch.get("active") as Array).front()
	_check(first_shot.pose() == 0 and is_equal_approx(first_shot.duration, 0.105), "低帧率保留出膛白楔")
	batch.call("_process", 1.0 / 30.0)
	_check(first_shot.pose() == 1, "低帧率第二拍保留双叉焰")
	for i: int in range(48):
		var unit: Node2D = Node2D.new()
		room.add_child(unit)
		unit.position = player.position
		FX.hit(unit, Vector2.ZERO, false)
	_check((batch.get("active") as Array).size() == FX.MAX_CUES - FX.RESERVED, "群体受伤保留重要反馈预算")
	actors[2].call("_show_release", Vector2.UP, true)
	_check((batch.get("active") as Array).size() == FX.MAX_CUES - FX.RESERVED + 1, "满场仍有Boss出手")
	cues = batch.get("active")
	var boss_shot: Variant = cues.back()
	actors[1].call("_show_release", Vector2.DOWN, false)
	var elite_shot: Variant = cues.back()
	_check(elite_shot.rank == 1 and elite_shot.priority > 0, "预留预算容纳精英出手")
	victim.call("_apply_resolved_damage", 0.5, player, &"explosion")
	_check(float(victim.get("current_hp")) > 0.0 and cues.back().heavy and cues.back().armored, "非致命炮击同时保留装甲反溅和局部重击")
	var cracked: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	cracked.position = Vector2(160, 110)
	room.add_child(cracked)
	cracked.set_physics_process(false)
	cracked.set("shield_cells", 1.0)
	cracked.call("receive_attack", 1.0, &"melee", victim)
	var broken: Variant = cues.back()
	_check(broken.broken and broken.kind == FX.Cue.SHIELD, "盾恰好耗尽，裂开但没有溢出红光")
	for i: int in range(12):
		var attacker: Node2D = Node2D.new()
		room.add_child(attacker)
		attacker.position = player.position
		FX.release(attacker, Vector2.RIGHT, 1, false, false)
	_check(cues.size() == FX.MAX_CUES and cues.has(boss_shot) and cues.has(broken), "满额替换轻击并保留破盾及Boss出手")
	var target: Node2D = _spawn("enemy_ranged", Vector2(72, 85))
	target.call("_apply_resolved_damage", 9999.0, player)
	_check(cues.size() == FX.MAX_CUES and cues.back().heavy and cues.back().actor_id == target.get_instance_id(), "致命打击可进入满额队列")
	batch.call("_process", 0.02)
	batch.call("_process", 0.25)
	FX.hit(victim, Vector2.LEFT, false)
	batch = layer.canvas.get_node("CombatFeedback")
	cues = batch.get("active")
	FX.hit(victim, Vector2.LEFT, false, false, false, false, true, true)
	_check(cues.size() == 1 and cues.back().heavy and cues.back().armored, "炮击覆盖同帧轻击且不重复")
	FX.hit(victim, Vector2.LEFT, false, false, false, true)
	_check(cues.size() == 1 and cues.back().priority == 3, "致命一击优先于同帧早先的普通受击")
	var right_tip: Vector2 = player.call("_w_muzzle", Vector2.RIGHT)
	var left_tip: Vector2 = player.call("_w_muzzle", Vector2.LEFT)
	_check(right_tip.x > player.position.x and left_tip.x < player.position.x, "W左右开火落在对应侧枪口")
	_check(right_tip.distance_to(player.position) < float(player.get("bullet_spawn_distance")), "W枪火与更远的弹体生成点解耦")
	var origin: Vector2 = actors[0].global_position
	FX.release(actors[0], Vector2.LEFT, 1, false, true, Vector2.INF, FX.Weapon.BITE, 26.0)
	var bite: Variant = cues.back()
	_check(bite.weapon == FX.Weapon.BITE and bite.reach == 26.0 and bite.at == origin, "咬击使用真实起点和咬合距离")
	var tip: Vector2 = actors[1].position + Vector2(17, -6)
	FX.release(actors[1], Vector2.RIGHT, 1, true, false, tip, FX.Weapon.CANNON)
	actors[1].position += Vector2(5, 0)
	_check(cues.back().weapon == FX.Weapon.CANNON and cues.back().at == tip, "炮火不跟着射手移动")
	room.queue_free()
	await process_frame
	await process_frame
	_check(not is_instance_valid(batch), "换房释放全部短特效")
	audio.set("_sfx_pool", pool)
	print("COMBAT_FEEDBACK checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
