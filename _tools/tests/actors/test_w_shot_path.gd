## ===== W 弹道真相：首个受击者预演（W04）与边缘命中几何（W05）=====
## 运行: godot --headless --path . --script res://_tools/tests/actors/test_w_shot_path.gd
##
## 夹具是**空地**：没有 GroundTileMapLayer/WorldBounds，mask 1|8 的射线只可能命中敌人躯干，
## 命中先后完全由本文件的坐标决定，不依赖某张地图的墙位；角色与敌人都是真实场景节点，
## 只关闭自主移动（不替换判定实现、不移除碰撞体）。
## 对应审计事实：
##   W04 星熊(反伤)42px、普通敌 90px 同向 → AI 选后者开火，真实弹体先撞星熊，W HP 3→2。
##   W05 敌人 (48,4.5) 半径 5 → `_shot_lines_up` false，但强制同向开火真实 HP 2→1（边缘擦中）。
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node2D = null
## 注意：--script 的 SceneTree 测试在 autoload 就绪前就被编译，因此这里不能使用项目里的
## class_name 类型标注（Enemy / SquadActor 等脚本依赖 GameState，会在编译期解析失败）；
## 统一用 Node2D + set()/call()，这也是本仓库其它 --script 测试的既有做法。
var _w: Node2D = null
var _ai: Node = null
var _support: Node = null
var _reflector: Node2D = null
var _target: Node2D = null

## 等 autoload 就绪后建立真实角色与 AI。
func _initialize() -> void:
	call_deferred("_run")

## 逐项计数，失败打印原因。
func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("W_SHOT_PATH_FAIL: " + message)

## 真实敌人：只停自主移动与掉落，保留受击躯干碰撞（射线与真实弹体共用同一层）。
func _enemy(path: String, point: Vector2) -> Node2D:
	var enemy: Node2D = (load(path) as PackedScene).instantiate() as Node2D
	var config: Resource = (enemy.get("config") as Resource).duplicate()
	config.set("pickup_drop_chance", 0.0)
	enemy.set("config", config)
	_room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = point
	return enemy

## 清空敌人，等一帧让释放生效。
func _clear_enemies() -> void:
	for node: Node in get_nodes_in_group(&"enemy"):
		node.queue_free()
	await process_frame
	await physics_frame

## 建一名真实 W（squad_actor.gd）+ 真实 SquadAI，绑定为托管队员。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	_room = Node2D.new()
	root.add_child(_room)
	current_scene = _room
	await physics_frame
	var actor_instance: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	actor_instance.set_script(load("res://scene/actors/squad_actor.gd"))
	actor_instance.set("role_id", "w")
	_room.add_child(actor_instance)
	actor_instance.set_physics_process(false)
	actor_instance.collision_layer = 0
	actor_instance.global_position = Vector2(400.0, 400.0)
	_w = actor_instance
	_ai = load("res://scene/squad/squad_ai.gd").new()
	_ai.set("target_body", _w)
	_room.add_child(_ai)
	_ai.call("_ensure_target")
	_support = _ai.get("_support")
	_support.set("target_body", _w)
	_support.call("_prepare", 0.0)
	await physics_frame
	_check(_ai.get("_target") == _w, "W 托管绑到真实角色")

	await _test_reflector_between()
	await _test_reflector_penalty()
	await _test_edge_geometry()
	await _test_lock_invalidation()

	_room.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		(channel as AudioStreamPlayer).stop()
		(channel as AudioStreamPlayer).stream = null
	await create_timer(0.2).timeout
	print("W_SHOT_PATH_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)

## W04 主干：弹道上第一个受击者是反伤敌人时不算有枪线；它让开后立刻恢复。
func _test_reflector_between() -> void:
	await _clear_enemies()
	var origin: Vector2 = _w.global_position
	## 星熊的受击框整体偏上（configure_damage_volume 中心 -14.6px），夹具把它放在线下方 6px，
	## 保证"弹道穿过它的身体"这件事由几何而非边界值决定。
	_reflector = _enemy("res://resources/enemies/common/enemy_hoshiguma.tscn", origin + Vector2(42.0, 6.0))
	_reflector.set("active", true)
	_reflector.set("arrival_active", false)
	_reflector.set("thorns_left", 6.0)
	_target = _enemy("res://resources/enemies/common/enemy_basic.tscn", origin + Vector2(90.0, 0.0))
	_target.set("current_hp", 100.0)
	await physics_frame
	_check(bool(_reflector.call("reflects_attacks")), "夹具里的星熊确实处于荆棘反伤状态")
	_check(_ai.call("_first_shot_enemy", origin, origin + Vector2(90.0, 0.0)) == _reflector,
		"首个受击者预演：弹道上第一个是星熊而不是 90px 的普通敌")
	_check(not bool(_ai.call("_shot_lines_up", _target)), "W04：弹道先撞反伤敌人时不算有枪线")
	_check(_ai.call("_best_tactical_enemy", null, true) == null, "W04：有视野需求时不把该目标当成能打（不再向星熊身后开枪）")
	_check(_ai.call("_best_tactical_enemy", null, false) == _target, "W04：无视野需求时仍保留走位目标，不会完全停摆")
	_reflector.global_position = origin + Vector2(42.0, 300.0)
	await physics_frame
	_check(_ai.call("_first_shot_enemy", origin, origin + Vector2(90.0, 0.0)) == _target,
		"星熊让开后首个受击者就是目标本身")
	_check(bool(_ai.call("_shot_lines_up", _target)), "W04：星熊让开后同一目标恢复有枪线")
	_check(_ai.call("_best_tactical_enemy", null, true) == _target, "W04：恢复后重新成为可开火目标")

## W04 降权：目标与反伤阻挡只差一档时，反伤身后的目标被 1.6 倍降权，仍选得到能打的那个。
func _test_reflector_penalty() -> void:
	var origin: Vector2 = _w.global_position
	var open_target: Node2D = _enemy("res://resources/enemies/common/enemy_basic.tscn", origin + Vector2(0.0, -130.0))
	open_target.set("current_hp", 100.0)
	_reflector.global_position = origin + Vector2(42.0, 6.0)
	await physics_frame
	## 只有走位选敌会读这一档惩罚：90px 的目标被挡、130px 的目标空着 → 选能打的 130px。
	_check(_ai.call("_best_tactical_enemy", null, false) == open_target,
		"W04：反伤身后的近敌被降权，改选更远但真的打得到的敌人")
	_reflector.global_position = origin + Vector2(42.0, 300.0)
	await physics_frame
	## 阻挡移开后近敌恢复优先（90 < 130），证明上一行的翻转来自降权而不是距离规则变化。
	_check(_ai.call("_best_tactical_enemy", null, false) == _target,
		"W04：阻挡移开后按距离恢复选择 90px 的近敌")

## W05：容差读敌人真实受击半径，边缘命中不再被判成没射线；放宽后仍靠首受击者预演兜住靶心。
func _test_edge_geometry() -> void:
	await _clear_enemies()
	var origin: Vector2 = _w.global_position
	var edge: Node2D = _enemy("res://resources/enemies/common/enemy_basic.tscn", origin + Vector2(48.0, 5.0))
	edge.set("current_hp", 100.0)
	await physics_frame
	_check(is_equal_approx(float(_ai.call("_enemy_hit_radius", edge)), 6.0),
		"W05：受击半径来自真实碰撞体（6px），不再是 4.5px 的 75%% 口径")
	_check(bool(_ai.call("_shot_lines_up", edge)), "W05：横向 5px 的边缘点按真实受击圆判定为有射线（旧口径 4.5px 会判无）")
	edge.global_position = origin + Vector2(48.0, 8.0)
	await physics_frame
	_check(not bool(_ai.call("_shot_lines_up", edge)), "W05：横向 8px 已出真实受击圆，仍判无射线")
	edge.global_position = origin + Vector2(48.0, 5.0)
	var blocker: Node2D = _enemy("res://resources/enemies/common/enemy_basic.tscn", origin + Vector2(24.0, 0.0))
	blocker.set("current_hp", 100.0)
	await physics_frame
	_check(not bool(_ai.call("_shot_lines_up", edge)),
		"W05：放宽容差后前方站着别的敌人仍不算有射线（预演兜住误判）")

## W03：近敌锁定后变隐匿或离开射程，防抖不能把失效目标重新塞回候选。
func _test_lock_invalidation() -> void:
	await _clear_enemies()
	_ai.call("reset_brain")
	var origin: Vector2 = _w.global_position
	var old: Node2D = _enemy("res://resources/enemies/common/enemy_basic.tscn", origin + Vector2(45.0, 0.0))
	var visible: Node2D = _enemy("res://resources/enemies/common/enemy_basic.tscn", origin + Vector2(0.0, 95.0))
	await physics_frame
	_check(_ai.call("_choose_fire_target", null, old) == old, "W03 夹具：先锁定近敌")
	_ai.call("_sticky_threat", old, null)
	old.call("apply_stealth", 5.0)
	await physics_frame
	_check(_ai.call("_choose_fire_target", null, visible) == visible, "W03：射击锁立即放弃隐匿者并换到可见目标")
	_check(_ai.call("_sticky_threat", visible, null) == visible, "W03：走位防抖不再保留隐匿的旧目标")
	(old.get("status") as RefCounted).call("update", 6.0)
	old.global_position = origin + Vector2(600.0, 0.0)
	_ai.set("_fire_target", old)
	_ai.set("_fire_lock_left", 1.0)
	await physics_frame
	_check(_ai.call("_choose_fire_target", null, visible) == visible, "W03：锁定期内目标超出射程时也立即改选")
	_ai.set("_fire_target", old)
	_ai.set("_threat_previous", old)
	old.queue_free()
	await process_frame
	await physics_frame
	_check(_ai.call("_choose_fire_target", null, visible) == visible, "W03：旧目标直接释放后不把freed对象传入类型化校验")
	_check(_ai.call("_sticky_threat", visible, null) == visible, "W03：旧走位目标直接释放后恢复选敌")
