## ===== 碎骨AI固定高台实测：真实物理帧、发弹、储能消耗 =====
extends SceneTree

var _failures: int = 0
var _checks: int = 0
var _shots: int = 0
var _grenades: int = 0
var _sky_grenades: int = 0
var _room: Node = null
var _skull: Node = null

## 等待autoload就绪后建立真实三人训练场。
func _initialize() -> void:
	call_deferred("_run")

## 任意失败返回非零。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("SKULL_AI_FAIL: " + label)

## 仅计数真实碎骨发射物，不冻结飞行或代替伤害。
func _observe(node: Node) -> void:
	if node.get_script() == load("res://scene/combat/bullet.gd") and node.get("_damage_source") != null and (node.get("_damage_source") as WeakRef).get_ref() == _skull:
		_shots += 1
	elif node.get_script() == load("res://scene/effects/skull_grenade.gd"):
		_grenades += 1
		if bool(node.get("from_sky")):
			_sky_grenades += 1

## 固定敌人只用于稳定攻击机会，碎骨AI/武器/碰撞完整运行。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	_room = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_room.set_physics_process(false)
	var members: Array = _room.get("members")
	for member: Node in members:
		member.set("is_controlled", false)
		if member.get("role_id") == "skullshatterer":
			_skull = member
		else:
			member.set_physics_process(false)
	for ai: Node in _room.get("_ais"):
		ai.set("enabled", ai.get_script() == load("res://scene/squad/skull_ai.gd"))
	var enemy: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	var config: Resource = (enemy.get("config") as Resource).duplicate()
	config.set("max_hp", 200)
	config.set("pickup_drop_chance", 0.0)
	enemy.set("config", config)
	_room.add_child(enemy)
	enemy.global_position = Vector2(136, 104)
	enemy.set_physics_process(false)
	enemy.get_node("ToachDamageArea").set_deferred("monitoring", false)
	_skull.set("global_position", Vector2(96, 104))
	node_added.connect(_observe)
	var mounted_frames: int = 0
	for index: int in range(720):
		await physics_frame
		if bool(_skull.get("is_elevated")):
			mounted_frames += 1
	_check(mounted_frames > 0, "自主寻找指定高台并架枪")
	_check(_shots >= 5, "AI实际创建多轮枪弹")
	_check(_grenades >= 2, "AI使用准心天降榴弹")
	_check(float(enemy.get("current_hp")) < 200.0, "真实弹丸和榴弹造成实际扣血")
	_check(float(_skull.call("estimate_threat_damage", enemy.global_position, 2.0)) >= 0.0, "输出预测实际运行无类型异常")
	print("SKULL_AI_METRICS shots=%d grenades=%d elevated_frames=%d target_hp=%.1f" % [_shots, _grenades, mounted_frames, enemy.get("current_hp")])
	var sky_before: int = _sky_grenades
	_skull.call("apply_pickup", load("res://resources/pickups/pickup_spiral.tres"))
	for index: int in range(375):
		await physics_frame
	_check(_sky_grenades - sky_before >= 25, "真实375物理帧强化AI无需E自动多轮天降五榴弹")
	_check(not bool(_skull.get("_infinite_grenades")), "真实计时强化到期退出无限模式")
	_check(int(_skull.get("grenade_charges")) >= 0 and int(_skull.get("grenade_charges")) <= 2, "真实AI到期后仅使用有限库存")
	print("SKULL_AI_AUTO_METRICS sky_grenades=%d target_hp=%.1f finite_stock=%d" % [_sky_grenades - sky_before, enemy.get("current_hp"), _skull.get("grenade_charges")])
	var skull_ai: Node = null
	for ai: Node in _room.get("_ais"):
		if ai.get_script() == load("res://scene/squad/skull_ai.gd"):
			skull_ai = ai
	var hoshi: Node2D = (load("res://resources/enemies/common/enemy_hoshiguma.tscn") as PackedScene).instantiate() as Node2D
	_room.add_child(hoshi)
	hoshi.set_physics_process(false)
	hoshi.set("active", true)
	hoshi.set("arrival_active", false)
	var skull_point: Vector2 = _skull.get("global_position") as Vector2
	hoshi.global_position = skull_point + Vector2(24, 0)
	enemy.global_position = skull_point + Vector2(0, 150)
	await physics_frame
	hoshi.set("thorns_left", 6.0)
	_check(skull_ai.call("_choose_enemy") == enemy, "碎骨绕开反伤星熊改打其他敌人")
	hoshi.set("thorns_left", 0.0)
	_check(skull_ai.call("_choose_enemy") == hoshi, "反伤结束碎骨恢复攻击更近的星熊")
	## 托管刺刀同样不得把刀留给反伤体：AI 的斩击请求与真实刀光都要跳过反伤体。
	var charges_slash: int = int(_skull.get("grenade_charges"))
	_skull.set("grenade_charges", 2)
	hoshi.set("thorns_left", 6.0)
	hoshi.global_position = (_skull.get("global_position") as Vector2) + Vector2(24, 0)
	await physics_frame
	_check(not bool(skull_ai.call("_slash_target_in_reach", _skull)), "反伤体在刀距内时不请求斩击")
	var skull_hp_slash: float = float(_skull.get("current_hp"))
	var hoshi_hp_slash: float = float(hoshi.get("current_hp"))
	for slash_index: int in range(90):
		await physics_frame
	_check(float(hoshi.get("current_hp")) >= hoshi_hp_slash, "托管刺刀不会砍到反伤体上")
	_check(float(_skull.get("current_hp")) >= skull_hp_slash, "托管刺刀不会因反伤体自伤")
	hoshi.set("thorns_left", 0.0)
	_skull.set("grenade_charges", charges_slash)
	## 反伤体挡在枪线上：既不算对线，也不能真的开火（否则子弹先打它并反噬）。
	var normal_far: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	_room.add_child(normal_far)
	normal_far.set_physics_process(false)
	var skull_point_gun: Vector2 = _skull.get("global_position") as Vector2
	## 隔离枪线：把天降储能清零，并清掉上一段还在飞的弹体/榴弹（否则它们会落到新目标身上）。
	_skull.set("grenade_charges", 0)
	for stray: Node in _room.get_children():
		var stray_script: Script = stray.get_script() as Script
		if stray_script == null:
			continue
		var stray_path: String = stray_script.resource_path
		if stray_path.ends_with("skull_grenade.gd") or stray_path.ends_with("bullet.gd"):
			stray.queue_free()
	for flush_index: int in range(6):
		await physics_frame
	hoshi.set("thorns_left", 6.0)
	hoshi.global_position = skull_point_gun + Vector2(24, 0)
	normal_far.global_position = skull_point_gun + Vector2(90, 0)
	await physics_frame
	await physics_frame
	_check(not bool(skull_ai.call("_gun_aligned_from", skull_point_gun, normal_far, false)), "反伤体挡在枪线上时不算对线")
	var lateral_reflector: Vector2 = skull_point_gun + Vector2(24, 5)
	hoshi.global_position = lateral_reflector
	await physics_frame
	_check(bool(skull_ai.call("_reflector_blocks_gun", skull_point_gun, normal_far.global_position)), "反伤体偏离中心线 5px 时仍被 ±8° 散弹判定挡住")
	hoshi.global_position = skull_point_gun + Vector2(24, 0)
	await physics_frame
	var hoshi_hp_gun: float = float(hoshi.get("current_hp"))
	var skull_hp_gun: float = float(_skull.get("current_hp"))
	for gun_index: int in range(120):
		await physics_frame
	_check(float(hoshi.get("current_hp")) >= hoshi_hp_gun, "托管不会把枪弹打进挡线的反伤体")
	_check(float(_skull.get("current_hp")) >= skull_hp_gun, "挡线反伤体不会让碎骨自伤")
	await _test_snapped_reflector(skull_ai, hoshi, normal_far, enemy)
	## 天降 AOE 落到反伤体上仍会反噬一点，这是反伤机制本身的口径，不并入枪线断言。
	_skull.set("grenade_charges", charges_slash)
	hoshi.set("thorns_left", 0.0)
	normal_far.queue_free()
	await physics_frame
	## ===== 以下为散弹形态/穿透/爆炸/输出判据的新增断言（对应审计 S2/S3/S4/S6） =====
	var enemy_point: Vector2 = enemy.global_position
	var probe_origin: Vector2 = enemy_point + Vector2(-40.0, 0.0)
	_check(bool(skull_ai.call("_shot_path_clear", probe_origin, enemy_point)) == bool(skull_ai.call("_point_line_clear", probe_origin, enemy_point)), "无优势枪位时子弹通路与World直线逐位一致")
	_check(bool(skull_ai.call("_gun_aligned_from", probe_origin, enemy, false)) == bool(skull_ai.call("_shot_path_clear", probe_origin, enemy_point)), "地面普通三散弹：正对0°时对线结果只取决于枪线是否通畅")
	_check(bool(skull_ai.call("_gun_aligned_from", probe_origin, enemy, true)) == bool(skull_ai.call("_shot_path_clear", probe_origin, enemy_point)), "台上普通形态按±6°随机锥判命中：正对0°同样只取决于枪线")
	var off_axis: Vector2 = enemy_point + Vector2.from_angle(deg_to_rad(30.0)) * 100.0
	_check(not bool(skull_ai.call("_gun_aligned_from", off_axis, enemy, false)), "偏30°时地面三散弹任一条都打不到（不再把任意角度对准当成命中）")
	_check(not bool(skull_ai.call("_gun_aligned_from", off_axis, enemy, true)), "偏30°时台上±6°随机散弹同样打不到")
	var buff_backup: float = float(_skull.get("form_buff_time_left"))
	_skull.set("form_buff_time_left", 5.0)
	_check(not bool(skull_ai.call("_gun_aligned_from", probe_origin, enemy, true)), "台上强化形态没有普通枪线（输出交由自动五榴弹），不做枪线承诺")
	var blast_radius: float = float(_skull.call("grenade_blast_radius"))
	var covered_angle: float = minf(rad_to_deg(asin(clampf(blast_radius / 100.0, 0.0, 1.0))) + 5.0, 24.0)
	var wide: Vector2 = enemy_point + Vector2.from_angle(deg_to_rad(covered_angle)) * 100.0
	_check(bool(skull_ai.call("_gun_aligned_from", wide, enemy, false)) == bool(skull_ai.call("_shot_path_clear", wide, enemy_point)), "地面强化命中宽度取真实爆炸半径（%.1fpx），偏角在覆盖范围内时只看枪线" % blast_radius)
	_skull.set("form_buff_time_left", buff_backup)
	_check(not bool(skull_ai.call("_can_output", _skull, null, true)), "没有目标时不算有输出")
	var charges_backup: int = int(_skull.get("grenade_charges"))
	_skull.set("grenade_charges", 0)
	_check(not bool(skull_ai.call("_slash_target_in_reach", _skull)), "没有储能时不请求地面斩击，避免空扣一格")
	_skull.set("grenade_charges", charges_backup)
	## 注意：--script 的 SceneTree 测试编译早于 autoload 注册，不能写 `SkullAI.TARGET_LOST_GRACE`
	## 这类 class_name 引用（会把 skull_ai.gd → squad_ai_base.gd → GameState 拉进编译期）。
	## 常量从脚本资源的常量表里取，等价且不产生编译期依赖。
	var skull_script: Script = load("res://scene/squad/skull_ai.gd") as Script
	var skull_constants: Dictionary = skull_script.get_script_constant_map()
	var lost_grace: float = float(skull_constants.get("TARGET_LOST_GRACE", 0.0))
	_check(lost_grace > 0.0 and lost_grace < 1.2, "短暂丢目标宽限必须短于普通白站耐心1.2秒（实际 %.2f）" % lost_grace)
	## 真实Boss爆炸标记：半径14px，判覆盖不带_position_risk的+6px余量
	var bomb: Node2D = load("res://scene/effects/bomb_marker.gd").new() as Node2D
	_check(bomb != null, "可创建真实爆炸标记节点")
	if bomb != null:
		bomb.set("duration", 0.5)
		bomb.set("blast_radius", 14.0)
		_room.add_child(bomb)
		var blast_probe: Vector2 = (_skull.get("global_position") as Vector2) + Vector2(0.0, 400.0)
		bomb.global_position = blast_probe
		await physics_frame
		_check(bool(skull_ai.call("_blast_covers", blast_probe + Vector2(13.0, 0.0), 0.9)), "爆炸半径内（13px<14px）判会被炸到")
		_check(not bool(skull_ai.call("_blast_covers", blast_probe + Vector2(16.0, 0.0), 0.9)), "超出真实半径（16px>14px）不判覆盖：撤台门不带+6px余量")
		_check(float(skull_ai.call("_blast_distance", blast_probe + Vector2(20.0, 0.0))) > float(skull_ai.call("_blast_distance", blast_probe + Vector2(10.0, 0.0))), "到爆圈的距离随远离单调上升，可用于两处都被覆盖时选更远侧")
		bomb.queue_free()
	hoshi.queue_free()
	_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.2).timeout
	## fixed-fps可比音频线程快，给已停止的实际音频播放资源时间释放。
	OS.delay_msec(250)
	await process_frame
	print("SKULL_AI_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)
## 非轴向目标必须按实弹八向预演；同时检验挡线与误挡两个方向，并用真实子弹验证夹具。
func _test_snapped_reflector(ai: Node, reflector: Node2D, target: Node2D, other: Node2D) -> void:
	var actor: Node2D = _skull as Node2D
	var actor_point: Vector2 = actor.global_position
	var other_point: Vector2 = other.global_position
	var actor_physics: bool = actor.is_physics_processing()
	var ai_physics: bool = ai.is_physics_processing()
	var elevated: bool = bool(actor.get("is_elevated"))
	actor.set_physics_process(false)
	ai.set_physics_process(false)
	actor.set("is_elevated", false)
	var origin: Vector2 = Vector2(32, 104)
	actor.global_position = origin
	other.global_position = Vector2(32, 240)
	reflector.global_position = origin + Vector2(80, 0)
	reflector.set("thorns_left", 6.0)
	for angle: float in [-20.0, 20.0]:
		target.global_position = origin + Vector2.RIGHT.rotated(deg_to_rad(angle)) * 120.0
		await physics_frame
		await physics_frame
		_check(bool(ai.call("_first_enemy_is_reflector", origin, origin + Vector2(120, 0))), "非轴向夹具：实际八向中心枪线首先命中反伤体")
		_check(bool(ai.call("_reflector_blocks_gun", origin, target.global_position)), "目标偏%.0f度仍须拦住八向吸附后的反伤枪线" % angle)
	reflector.global_position = origin + Vector2(80, 60)
	await physics_frame
	await physics_frame
	_check(bool(ai.call("_first_enemy_is_reflector", origin, target.global_position)), "误挡负对照：反伤体的真实高矩形受击区只挡未吸附斜线")
	_check(not bool(ai.call("_reflector_blocks_gun", origin, target.global_position)), "只在未吸附方向上的反伤体不误封实际三散弹枪线")
	reflector.global_position = origin + Vector2(80, 0)
	await physics_frame
	await physics_frame
	var before: float = float(reflector.get("current_hp"))
	actor.set("_grenade_cast_left", 0.0)
	_check(bool(actor.call("_fire_bullets", origin.direction_to(target.global_position))), "非轴向实弹负对照成功发射")
	for index: int in range(35):
		await physics_frame
	_check(float(reflector.get("current_hp")) < before, "真实发弹先吸附八向，确实命中原始斜向射线漏掉的反伤体")
	print("SKULL_SNAPPED_REFLECTOR target_angle=20 hp=", before, "->", reflector.get("current_hp"))
	actor.global_position = actor_point
	other.global_position = other_point
	actor.set("is_elevated", elevated)
	actor.set_physics_process(actor_physics)
	ai.set_physics_process(ai_physics)
