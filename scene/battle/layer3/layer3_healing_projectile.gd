## ===== 治疗小车的可拦截治疗弹 =====
extends "res://scene/chapter4/chapter4_projectile.gd"

const FRIENDLY_HEALING: float = 0.5 ## 命中我方单位统一回复半颗心。
var healing_amount: float = 0.0 ## 命中敌军的回复量由发射者配置。


## 沿用扫掠碰撞与弹寿命。治疗弹不进入敌弹预判、清弹或反射名单。
func _ready() -> void:
	super._ready()
	remove_from_group(&"enemy_bullet")
	collision_mask = 0 ## 统一由扫掠碰撞结算，保证墙体和单位按交点先后处理。


## 治疗弹使用配置原速。
func _is_hostile_flight() -> bool:
	return false


## 受伤敌人和存活的我方单位可截获治疗弹，跳过发射者与遗体。
func _eligible(body: Node) -> bool:
	if not is_instance_valid(body) or body.is_queued_for_deletion():
		return false
	if shooter_ref != null and body == shooter_ref.get_ref():
		return false
	if body is Player:
		return body.can_receive_healing()
	if body is Enemy and not body.is_dead and body.current_hp > 0.0:
		return body.is_in_group(&"chapter4_support") or (body.is_in_group(&"enemy") and body.current_hp < body.max_hp)
	return false


## 第一个有效命中消耗弹体，回复不超过对应的实际生命上限。
func _on_body_entered(body: Node2D) -> void:
	if _has_hit or not _eligible(body):
		return
	_has_hit = true
	if body is Player:
		(body as Player).apply_computed_healing(FRIENDLY_HEALING)
	elif body.is_in_group(&"chapter4_support"):
		body.call(&"receive_unit_healing", FRIENDLY_HEALING)
	else:
		var enemy: Enemy = body as Enemy
		enemy.current_hp = minf(enemy.current_hp + healing_amount, float(enemy.max_hp))
	queue_free()


## 亮绿色像素十字与伤害弹区分。
func _draw() -> void:
	draw_rect(Rect2(-3, -2, 6, 4), Color("#14634a"))
	draw_rect(Rect2(-2, -3, 4, 6), Color("#14634a"))
	draw_rect(Rect2(-2, -1, 4, 2), Color("#78efab"))
	draw_rect(Rect2(-1, -2, 2, 4), Color("#e3ffbd"))
