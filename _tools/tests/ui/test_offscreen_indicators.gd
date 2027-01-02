## ===== 视野外指示：画面外敌人分方向合并、出口开启后才指示 =====
extends "res://_tools/tests/support/test_harness.gd"

## 轻量替身仅提供威胁分级字段，无需加载敌人行为。
class Threat:
	extends Node2D
	var is_elite: bool = true
	var config: EnemyConfig = EnemyConfig.new()

## 延迟载入避免autoload尚未初始化。
func _initialize() -> void:
	call_deferred("_run")

## 无镜头时画布即屏幕坐标；用真实出口脚本验证开启前后。
func _run() -> void:
	await process_frame
	var layer: CanvasLayer = CanvasLayer.new()
	root.add_child(layer)
	var indicators: Control = load("res://scene/ui/offscreen_indicators.gd").new() as Control
	layer.add_child(indicators)
	var size: Vector2 = indicators.get_viewport_rect().size
	var world: Node2D = Node2D.new()
	root.add_child(world)
	var right_a: Node2D = _enemy(world, Vector2(size.x + 200.0, size.y * 0.5))
	_enemy(world, Vector2(size.x + 400.0, size.y * 0.5 + 6.0))
	_enemy(world, Vector2(-150.0, size.y * 0.5))
	_enemy(world, size * 0.5)
	var support: Node2D = _enemy(world, Vector2(size.x * 0.5, -300.0))
	support.remove_from_group(&"enemy")
	var gate: Area2D = Area2D.new()
	gate.set_script(load("res://scene/world/level_gate.gd"))
	gate.position = Vector2(size.x * 0.5, size.y + 300.0)
	world.add_child(gate)
	await process_frame
	indicators.call("refresh")
	var marks: Array = indicators.get("marks")
	_check(marks.size() == 2, "同方向两名画面外敌人合并、左侧一个、画面内与出组不指示（%d）" % marks.size())
	var right_count: int = 0
	var left_count: int = 0
	for mark: Dictionary in marks:
		var point: Vector2 = mark["position"] as Vector2
		_check(Rect2(Vector2.ZERO, size).has_point(point), "箭头位于屏幕内")
		_check(not bool(mark["exit"]), "出口未开启时不指示")
		if point.x > size.x - 20.0 and (mark["direction"] as Vector2).x > 0.9:
			right_count += 1
		if point.x < 20.0 and (mark["direction"] as Vector2).x < -0.9:
			left_count += 1
	_check(right_count == 1 and left_count == 1, "箭头贴右/左边缘且朝向目标")
	var priority: Threat = Threat.new()
	priority.position = Vector2(size.x + 650, size.y * 0.5)
	world.add_child(priority)
	priority.add_to_group(&"enemy")
	indicators.call("refresh")
	_check(marks.size() == 2 and marks.any(func(mark: Dictionary) -> bool: return mark.rank == 1), "同方向较远精英覆盖普通目标")
	priority.config.enemy_type = EnemyConfig.EnemyType.BOSS
	indicators.call("refresh")
	_check(marks.size() == 2 and marks.any(func(mark: Dictionary) -> bool: return mark.rank == 2), "Boss 优先于精英标志")
	priority.free()
	gate.call("activate")
	indicators.call("refresh")
	marks = indicators.get("marks")
	var exits: Array = marks.filter(func(mark: Dictionary) -> bool: return bool(mark["exit"]))
	_check(exits.size() == 1, "出口开启后在画面外时指示")
	if exits.size() == 1:
		var exit_point: Vector2 = exits[0]["position"] as Vector2
		_check(exit_point.y > size.y - 20.0 and (exits[0]["direction"] as Vector2).y > 0.9, "出口箭头贴下边缘指向下方")
	right_a.position = size * 0.5 + Vector2(10.0, 0.0)
	gate.position = size * 0.5 + Vector2(-30.0, 0.0)
	indicators.call("refresh")
	marks = indicators.get("marks")
	_check(marks.size() == 2, "目标进入画面后对应箭头消失（%d）" % marks.size())
	var badge: Variant = load("res://scene/ui/battle_lock_mark.gd").new()
	badge.member_id = right_a.get_instance_id()
	badge.size = Vector2(28,28)
	layer.add_child(badge)
	var signaler: Node2D = _enemy(world, Vector2(300,-120))
	signaler.add_to_group(&"battle_warning")
	signaler.add_to_group(&"offscreen_alert")
	signaler.set_meta(&"battle_mark_id", badge.member_id)
	indicators.call("refresh")
	badge._process(0.1)
	_check(marks.size() == 3 and marks.back().get("alert",false) and badge.marked, "one arrow and one portrait lock for overlapping warning groups")
	right_a.add_to_group(&"battle_warning")
	right_a.set_meta(&"battle_mark_id",badge.member_id)
	signaler.queue_free()
	badge._process(0.1)
	_check(badge.marked, "second lock survives first cancellation")
	right_a.remove_from_group(&"battle_warning")
	badge._process(0.1)
	_check(not badge.marked and badge.phase == 0.0,"last warning clears immediately")
	world.queue_free()
	layer.queue_free()
	await process_frame
	print("OFFSCREEN_INDICATORS_PASS: checks=%d" % checks if failures == 0 else "OFFSCREEN_INDICATORS_FAIL: checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)

## 画面外敌人替身：只需在敌人组内的Node2D。
func _enemy(parent: Node2D, point: Vector2) -> Node2D:
	var enemy: Node2D = Node2D.new()
	enemy.position = point
	enemy.add_to_group(&"enemy")
	parent.add_child(enemy)
	return enemy
