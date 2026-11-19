## ===== 共享危险模型：反射友方弹不避险（C01）与炮弹落点入模（C05） =====
## 真实训练场 + 真实弹体/炮弹，只冻结物理与AI自动决策，不替换攻击实现。
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _w: Node2D = null
var _k: Node2D = null
var _ka: Node = null

## 自动加载完成后再编译队伍脚本。
func _initialize() -> void:
	call_deferred("_run")

## 逐项计数；失败项单独打印并让进程退出码非零。
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("SQUAD_DANGER_FAIL: " + label)

## 训练场只取两名真实队员与其真实AI，风险名单仍按当前场景重建。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	_room = (load("res://scene/squad_test.tscn") as PackedScene).instantiate()
	root.add_child(_room)
	current_scene = _room
	await physics_frame
	_w = _room.get("members")[0] as Node2D
	_k = _room.get("members")[1] as Node2D
	_ka = _room.get("_ais")[1]
	for member: Node in _room.get("members"):
		member.set_physics_process(false)
		member.set("is_controlled", false)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
	_room.set_physics_process(false)
	_room.set_process(false)
	_w.position = Vector2(72, 104)
	_k.position = Vector2(128, 104)
	_ka.call("reset_brain")
	_ka.call("_prepare", 0.0)
	await _test_reflected_bullet()
	await _test_boss_bullet_unaffected()
	await _test_mortar_warning()
	await _test_friendly_shell()
	_room.queue_free()
	await process_frame
	print("SQUAD_DANGER_CHECKS=%d FAILURES=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

## C01：同一颗远程弹翻成友方后必须退出风险名单，回弹成敌对后下一帧自然恢复。
## 注意：本测试用 --script 运行，编译发生在 autoload 就绪之前，因此不能使用 RangedBullet/BossBullet
## 这类 class_name 标注（其脚本依赖 GameState，会在编译期解析失败），一律 Node2D + call()。
func _test_reflected_bullet() -> void:
	var bullet: Node2D = (load("res://scene/ranged_bullet.tscn") as PackedScene).instantiate() as Node2D
	bullet.position = _k.position + Vector2(-10, 0)
	_room.add_child(bullet)
	bullet.set_physics_process(false)
	await physics_frame
	await physics_frame
	_check(bool(bullet.call("is_hostile_flight")), "未反射的远程弹按敌对飞行登记")
	var hostile_risk: float = float(_ka.call("_position_risk", _k.position, 0.4))
	_check((_ka.get("_projectile_cache") as Array).has(bullet), "敌对远程弹进入共享风险名单")
	_check(hostile_risk > 0.0, "停在身前的敌对弹产生避险风险（实际 %.2f）" % hostile_risk)
	bullet.call("reflect_back", _k, 1.0, false)
	await physics_frame
	await physics_frame
	_check(not bool(bullet.call("is_hostile_flight")), "反射后按真实阵营判为友方飞行")
	var reflected_risk: float = float(_ka.call("_position_risk", _k.position, 0.4))
	_check(not (_ka.get("_projectile_cache") as Array).has(bullet), "友方反射弹不再进入共享风险名单")
	_check(reflected_risk < 0.01, "反射弹不再产生避险风险（实际 %.2f）" % reflected_risk)
	bullet.call("return_to_player", _k.position + Vector2(0, 14))
	await physics_frame
	await physics_frame
	_check(bool(bullet.call("is_hostile_flight")), "回弹成敌对后同一颗弹重新判为敌对")
	var rearmed_risk: float = float(_ka.call("_position_risk", _k.position, 0.4))
	_check((_ka.get("_projectile_cache") as Array).has(bullet), "回弹后的弹体重新进入风险名单")
	_check(rearmed_risk > 0.0, "回弹后恢复危险感知（实际 %.2f）" % rearmed_risk)
	bullet.queue_free()
	await process_frame
	await physics_frame

## BossBullet 没有反射概念：过滤只针对 RangedBullet，Boss 弹保持全收。
func _test_boss_bullet_unaffected() -> void:
	var boss_bullet: Node2D = load("res://scene/combat/boss_bullet.gd").new() as Node2D
	boss_bullet.position = _k.position + Vector2(0, -400)
	_room.add_child(boss_bullet)
	boss_bullet.set_physics_process(false)
	await physics_frame
	await physics_frame
	var boss_risk: float = float(_ka.call("_position_risk", _k.position, 0.4))
	_check((_ka.get("_projectile_cache") as Array).has(boss_bullet), "Boss弹无反射概念，仍全收进共享风险名单（%.2f）" % boss_risk)
	boss_bullet.queue_free()
	await process_frame
	await physics_frame

## C05：迫击炮落点进入共享危险模型，风险随"会不会真的被炸到"变化。
func _test_mortar_warning() -> void:
	var source: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	source.position = Vector2(240, 104)
	_room.add_child(source)
	source.set_physics_process(false)
	var mortar: Node2D = (load("res://scene/chapter3/chapter3_mortar_shell.gd") as Script).new() as Node2D
	mortar.set("source", source)
	mortar.set("start", Vector2(240, 80))
	mortar.set("landing", _k.position + Vector2(-12, 0))
	mortar.set("duration", 1.25)
	mortar.set("blast_radius", 28.0)
	mortar.set("damage", 2.0)
	_room.add_child(mortar)
	mortar.set_physics_process(false)
	mortar.set("_elapsed", 0.9)
	await physics_frame
	await physics_frame
	var standing: float = float(_ka.call("_position_risk", _k.position, 0.4))
	_check((_ka.get("_laser_cache") as Array).has(mortar), "迫击炮弹凭 ai_danger_at 进入共享危险名单")
	_check(standing > 0.0, "落点在脚下、剩 0.35 秒引爆时共享风险大于 0（实际 %.2f）" % standing)
	var away: Vector2 = mortar.call("ai_escape_direction", _k.position) as Vector2
	_check(away.x > 0.6, "逃逸方向指向远离落点的一侧（实际 %s）" % str(away))
	## 同一个风险模型必须区分"留在原地"与"往外走"：否则避险只是乱走。
	var retreat: float = float(_ka.call("_position_risk", _k.position, 0.35, Vector2.RIGHT * 60.0))
	_check(retreat < standing, "往外走的风险低于站定（%.2f < %.2f）" % [retreat, standing])
	var escape: Vector2 = _ka.call("_safe_motion", Vector2.ZERO, 60.0, 0.35) as Vector2
	_check(escape.length() > 0.5, "落点预警时托管不再原地不动（实际 %s）" % str(escape))
	var escaped_spot: Vector2 = _k.position + escape * 21.0
	_check(escaped_spot.distance_to(mortar.global_position) > _k.position.distance_to(mortar.global_position), "避险方向把角色带离落点（实际 %s）" % str(escape))
	mortar.queue_free()
	await process_frame
	await physics_frame
	_check(float(_ka.call("_position_risk", _k.position, 0.4)) < 0.01, "炮弹移除后风险归零")
	source.queue_free()
	await process_frame
	await physics_frame

## 我方炮弹（attacker_team 非 enemy）不进入危险模型，托管不该躲自己人的爆炸。
func _test_friendly_shell() -> void:
	var source: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	source.position = Vector2(240, 104)
	_room.add_child(source)
	source.set_physics_process(false)
	var shell: Node2D = (load("res://scene/chapter4/chapter4_shell.gd") as Script).new() as Node2D
	shell.set("source", source)
	shell.set("start", Vector2(240, 80))
	shell.set("landing", _k.position)
	shell.set("duration", 1.25)
	shell.set("blast_radius", 28.0)
	shell.set("attacker_team", "support")
	_room.add_child(shell)
	shell.set_physics_process(false)
	shell.set("_elapsed", 0.9)
	await physics_frame
	await physics_frame
	_check(is_zero_approx(float(shell.call("ai_danger_at", _k.position, Vector2.ZERO, 0.8))), "我方炮弹落在脚下也恒为 0 危险")
	var friendly_risk: float = float(_ka.call("_position_risk", _k.position, 0.4))
	_check(friendly_risk < 0.01, "我方炮弹不进共享风险（实际 %.2f）" % friendly_risk)
	shell.set("attacker_team", "enemy")
	_check(float(shell.call("ai_danger_at", _k.position, Vector2.ZERO, 0.8)) > 0.0, "同一颗弹改判敌方后恢复落点预警")
	shell.queue_free()
	source.queue_free()
	await process_frame
	await physics_frame
