## ===== 突刺实际月牙扫掠与八向命中专项 =====
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _k: Node2D = null

## autoload就绪后才实例化正式测试角色。
func _initialize() -> void:
	call_deferred("_run")

## 实际断言计数，任何失败返回非零。
func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("THRUST_ALIGNMENT_FAIL: " + description)

## 普通敌人使用真实身体碰撞，冻结行为而保留真实伤害方法。
func _spawn(point: Vector2) -> Node2D:
	var enemy: Node2D = (load("res://resources/enemies/common/enemy.tscn") as PackedScene).instantiate() as Node2D
	enemy.set("config", load("res://resources/enemies/common/enemy_fast.tres"))
	_room.add_child(enemy)
	enemy.global_position = point
	enemy.set_physics_process(false)
	enemy.set("current_hp", 20)
	enemy.set("max_hp", 20)
	enemy.get_node("ToachDamageArea").set("monitoring", false)
	return enemy

## 同一刀全程推进，比较敌人实际扣血而非仅比较参数。
func _run() -> void:
	await process_frame
	## 本用例断言**精确**扣血：弑君者基础暴击 5% × 1.15 会让同一片月牙上的个别目标吃到
	## 16.55 / 15.4（内置随机是固定种子，所以每次跑都固定偏那几个方向），与命中几何无关。
	## 按 CombatRules 自带的测试开关关掉掷骰，和 test_squad_tactics 同一做法。
	CombatRules.set_crit_disabled(true)
	_room = (load("res://scene/squad_test.tscn") as PackedScene).instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	_room.set_process(false)
	_room.set_physics_process(false)
	for member: Node in _room.get("members"):
		member.set_physics_process(false)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
	_k = (_room.get("members") as Array)[1] as Node2D
	_k.set("is_controlled", true)
	_k.set("attack_override", 2)
	_k.set("global_position", Vector2(200, 140))
	var origin: Vector2 = _k.global_position
	for boosted: bool in [false, true]:
		_k.set("sprint_time_left", 5.0 if boosted else 0.0)
		var reach: float = float(_k.call("get_attack_radius"))
		var polygon: PackedVector2Array = _k.call("get_thrust_blade_polygon", 0.18)
		var mid_blade: Vector2 = polygon[4].lerp(polygon[polygon.size() - 5], 0.5)
		for direction_index: int in range(8):
			var direction: Vector2 = Vector2.from_angle(float(direction_index) * PI / 4.0)
			_k.set("_attack_dir", direction)
			_k.set("_attack_elapsed", 0.0)
			_k.set("_attack_hit", false)
			(_k.get("_thrust_hit_ids") as Dictionary).clear()
			var offsets: Array[Vector2] = [Vector2(reach - 0.5, 0), mid_blade, Vector2(reach * 0.5, 0), Vector2(reach, 3.0), Vector2(reach + 8.0, 0), Vector2(reach * 0.5, 25.0)]
			var enemies: Array[Node2D] = []
			for offset: Vector2 in offsets:
				enemies.append(_spawn(origin + offset.rotated(direction.angle())))
			_k.call("_update_melee", 0.03)
			for index: int in range(enemies.size()):
				_check(enemies[index].get("current_hp") == 20, "未出刀前不命中形态%s方向%d目标%d" % [boosted, direction_index, index])
			for tick: int in range(10):
				_k.call("_update_melee", 0.016)
			var expected_hp: int = 16 if boosted else 17
			for index: int in range(enemies.size()):
				_check(enemies[index].get("current_hp") == (expected_hp if index < 4 else 20), "刀尖/月牙侧缘/中段/身体边缘命中，纵横外侧不命中形态%s方向%d目标%d" % [boosted, direction_index, index])
			_k.call("_update_melee", 0.08)
			_check(enemies[0].get("current_hp") == expected_hp, "恢复期不重复扣血")
			_check(_k.global_position.is_equal_approx(origin), "刺击不移动角色身体")
			_check(bool(_k.call("can_thrust_hit", offsets[1].rotated(direction.angle()), 4.0, direction)), "AI共享月牙侧缘真实几何")
			for enemy: Node in enemies:
				enemy.queue_free()
			await process_frame
	# 原地图实际墙体两侧验证，低帧率跨过整个推进也不能漏判。
	_k.set("global_position", Vector2(40, 72))
	_k.set("sprint_time_left", 0.0)
	_k.set("_attack_dir", Vector2.RIGHT)
	_k.set("_attack_elapsed", 0.0)
	(_k.get("_thrust_hit_ids") as Dictionary).clear()
	var behind_wall: Node2D = _spawn(Vector2(104, 72))
	await physics_frame
	_check(not bool(_k.call("_has_line_to", behind_wall.global_position)), "真实内墙存在")
	_k.call("_update_melee", 0.25)
	_check(behind_wall.get("current_hp") == 17, "低帧率整段扫掠依然穿墙命中一次")
	behind_wall.queue_free()
	await process_frame
	_room.queue_free()
	await process_frame
	CombatRules.set_crit_disabled(false)
	for audio: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		audio.call("stop")
		audio.set("stream", null)
	await create_timer(0.3).timeout
	print("THRUST_ALIGNMENT_%s: %d checks, %d failures" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)
