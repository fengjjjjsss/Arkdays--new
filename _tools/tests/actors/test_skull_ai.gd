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