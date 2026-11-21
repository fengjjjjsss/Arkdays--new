## ===== 军需未爆弹：拾取副产物，两秒后法术爆炸，刺刀可推走 =====
extends Node2D

var source: Player = null ## 原拾取者。
var delay: float = 2.0 ## 自生成起固定两秒引爆。
var radius: float = 32.0 ## 敌友共享爆炸判定。
var direction: Vector2 = Vector2.ZERO ## 刺刀推动方向。
var speed: float = 160.0 ## 被刺刀推走的速度。
var friendly_damage: float = 0.5 ## 推走后立即取消友伤。
var _left: float = 2.0 ## 引爆剩余时间。
var _pushed: bool = false ## 军需II刺刀推动后免友伤。

## 注册到刺刀扫描组，保持独立于道具和榴弹组。
func _ready() -> void:
	radius *= CollectibleCatalog.explosion_radius_scale() ## C026：碎骨未爆弹也是我方爆炸
	add_to_group(&"skull_dud")
	_left = delay
	z_index = 6

## 推弹仍遵守墙体，不会重置两秒引信。
func _physics_process(delta: float) -> void:
	if _pushed and not direction.is_zero_approx():
		var destination: Vector2 = global_position + direction * speed * delta
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, destination, 1)
		var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			global_position = destination
		else:
			global_position = hit["position"]
			direction = Vector2.ZERO
	_left -= delta
	if _left <= 0.0:
		detonate()
	queue_redraw()

## 刺刀推动沿攻击方向，立即取消全部友伤。
func push_by_bayonet(heading: Vector2) -> void:
	_pushed = true
	friendly_damage = 0.0
	direction = heading.normalized()

## 固定敌方2法伤与友方0.5法伤，法抗和护盾继续统一结算。
func detonate() -> void:
	if is_queued_for_deletion():
		return
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy != null and not enemy.is_dead and enemy.global_position.distance_to(global_position) <= radius:
			enemy.take_spell_damage(2.0, source if is_instance_valid(source) else null)
	if friendly_damage > 0.0 and not GameState.effect_drawbacks_removed("sk_supply"):
		for node: Node in get_tree().get_nodes_in_group(&"player"):
			var ally: Player = node as Player
			if ally != null and ally.global_position.distance_to(global_position) <= radius:
				ally.take_damage(friendly_damage, &"spell")
	var flash: AnimatedSprite2D = AnimatedSprite2D.new()
	flash.sprite_frames = preload("res://resources/animation/fx/explosion_frames.tres")
	get_parent().add_child(flash)
	flash.global_position = global_position
	flash.play(&"explode")
	flash.animation_finished.connect(flash.queue_free)
	queue_free()

## 小型未爆弹与闪动引信，只绘制实像素。
func _draw() -> void:
	draw_rect(Rect2(Vector2(-3, -3), Vector2(6, 6)), Color("413749"))
	draw_rect(Rect2(Vector2(-1, -2), Vector2(2, 4)), Color("ad7050"))
	if int(_left * 8.0) % 2 == 0:
		draw_rect(Rect2(Vector2(-1, -5), Vector2(2, 2)), Color("fbd58a"))
