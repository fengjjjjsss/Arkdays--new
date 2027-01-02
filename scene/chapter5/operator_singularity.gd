## ===== 安洁莉娜引力场：统一地面筛选，实体弹偏转，末帧无伤推出 =====
extends Node2D

const STATUS: Script = preload("res://scene/chapter5/operator_afflictions.gd")
const FIELDS: Script = preload("res://scene/chapter5/operator_field_effects.gd")
const RADIUS: float = 72.0
var remaining: float = 5.0 ## 由施法者的战斗时钟驱动。

## 排除高台、浮空、建筑、空军和首领，保留双方普通兵与可操作角色。
static func ground_units(tree: SceneTree, center: Vector2, radius: float) -> Array[CharacterBody2D]:
	var result: Array[CharacterBody2D] = []
	for unit: Node in tree.get_nodes_in_group(&"player") + tree.get_nodes_in_group(&"chapter4_support") + tree.get_nodes_in_group(&"enemy"):
		if not unit is CharacterBody2D or not STATUS._alive(unit) or STATUS.shielded(unit):
			continue
		var actor: CharacterBody2D = unit as CharacterBody2D
		if actor.global_position.distance_squared_to(center) > radius * radius or actor in result:
			continue
		if FIELDS.airborne(actor) or actor.get("is_elevated") == true or actor.get("on_platform") == true or actor.get("is_air") == true or bool(actor.get_meta(&"on_platform", false)):
			continue
		if actor.has_method("receive_boss_damage") or actor.is_in_group(&"operator_boss") or actor.has_meta(&"stationary"):
			continue
		if actor is Enemy:
			var soldier: Enemy = actor as Enemy
			if soldier.status.is_boss or (soldier.config != null and soldier.config.move_speed <= 0.0):
				continue
		result.append(actor)
	return result

## 实体弹均为 Bullet 或 RangedBullet；榴弹与激光不在白名单内。
func _bend(projectile: Node, delta: float) -> void:
	if not (projectile is Bullet or projectile is RangedBullet) or projectile.is_queued_for_deletion():
		return
	var offset: Vector2 = global_position - (projectile as Node2D).global_position
	if offset.length_squared() > RADIUS * RADIUS or offset.is_zero_approx():
		return
	var heading: Vector2 = projectile.get("direction")
	var limit: float = delta * 0.85
	projectile.set("direction", heading.rotated(clampf(heading.angle_to(offset), -limit, limit)))

## 先吸附，最后一次沿径向推离，使用物理碰撞阻止穿墙。
func step(delta: float) -> void:
	remaining -= delta
	for actor: CharacterBody2D in ground_units(get_tree(), global_position, RADIUS):
		var offset: Vector2 = global_position - actor.global_position
		var heading: Vector2 = offset.normalized() if not offset.is_zero_approx() else Vector2.RIGHT
		var distance: float = minf(offset.length(), delta * 18.0) if remaining > 0.0 else -13.0
		actor.move_and_collide(heading * distance)
	for projectile: Node in get_tree().get_nodes_in_group(&"enemy_bullet"):
		_bend(projectile, delta)
	var scene: Node = get_tree().current_scene
	if scene != null:
		for child: Node in scene.get_children():
			if child is Bullet:
				_bend(child, delta)
	if remaining <= 0.0:
		OperatorBossFx.burst(self, &"hit_wind", global_position, Vector2.UP, 0.3)
		queue_free()
	queue_redraw()

## 持续的引力区允许队员自行选择绕行或撤出。
func ai_danger_at(point: Vector2, motion: Vector2, horizon: float) -> float:
	return 0.65 if (point + motion * minf(horizon, remaining)).distance_to(global_position) <= RADIUS else 0.0

## 双向旋臂和内收粒子标明有效边界，结束前外沿变亮。
func _draw() -> void:
	var mint: Color = Color("75ffcf")
	draw_circle(Vector2.ZERO, RADIUS, Color(mint, 0.08))
	draw_arc(Vector2.ZERO, RADIUS, 0, TAU, 72, Color(mint, 0.9 if remaining < 0.5 else 0.5), 1.0)
	for i: int in range(3):
		var a: float = i * TAU / 3.0 - remaining * 3.2
		draw_arc(Vector2.ZERO, 12.0, a, a + 1.6, 12, mint, 2.0)
		for j: int in range(9):
			var t: float = fposmod(remaining * 0.7 + j / 9.0, 1.0)
			var point: Vector2 = Vector2.from_angle(a + t * 2.8) * lerpf(10, RADIUS, t)
			draw_rect(Rect2(point.round(), Vector2(2, 2)), Color(mint, 1.0 - t * 0.7))
	draw_circle(Vector2.ZERO, 8, Color("165160"))
	draw_circle(Vector2.ZERO, 6, mint)
	draw_circle(Vector2(-2, -2), 2, Color.WHITE)
