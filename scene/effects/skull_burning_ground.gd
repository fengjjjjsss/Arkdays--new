## ===== 灼刃火区：半秒0.5法伤，进入者离开时携火传播 =====
extends "res://scene/effects/strike_fields.gd"

var source: Player = null ## 原刺刀击杀者。
var chain_id: int = 0 ## 每次独立刺刀击杀建立新的传播链。
var duration: float = 2.0 ## 短暂持续，不携带到下一房。
var radius: float = 32.0 ## 火区范围。
var _left: float = 2.0 ## 剩余存活时间。
var _tick_left: float = 0.5 ## 固定半秒结算。
var _inside: Dictionary = {} ## 已进入的敌人弱引用。

## 注册到碎骨登台禁用查询，源碎骨死亡不取消既存领域。
func _ready() -> void:
	super._ready()
	add_to_group(&"skull_burning_ground")
	_left = duration

## 每秒两次法伤；传播只由离开触发，不由火区击杀触发。
func _physics_process(delta: float) -> void:
	var active_delta: float = minf(delta, _left)
	_left = maxf(0.0, _left - active_delta)
	if _left > 0.0:
		_update_spread()
	_tick_left -= active_delta
	while _tick_left <= 0.0:
		_tick_left += 0.5
		_apply_tick()
	if _left <= 0.0:
		queue_free()
	queue_redraw()

## 只命中范围内活敌，火区固定伤害不吃攻击倍率。
func _apply_tick() -> void:
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy != null and not enemy.is_dead and enemy.global_position.distance_to(global_position) <= radius:
			enemy.take_spell_damage(0.5, source if is_instance_valid(source) else null)

## 同一传播链每名敌人只传播一次；后续独立火区仍可再次携火。
func _update_spread() -> void:
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead:
			continue
		var key: int = enemy.get_instance_id()
		if enemy.global_position.distance_to(global_position) <= radius:
			_inside[key] = weakref(enemy)
		elif _inside.has(key):
			_inside.erase(key)
			var visited: Dictionary = enemy.get_meta(&"skull_fire_spread", {})
			if not visited.has(chain_id) and is_instance_valid(source):
				visited[chain_id] = true
				enemy.set_meta(&"skull_fire_spread", visited)
				source.call("_spawn_burning_ground", enemy.global_position, chain_id)

## 不透明的稀疏火焰像素，让地面与角色始终可读。
func _paint_surface(canvas: Node2D) -> void:
	canvas.draw_circle(Vector2.ZERO, radius, Color(0.75, 0.22, 0.1, 0.12))
	for index: int in range(12):
		var angle: float = float(index) * TAU / 12.0
		var point: Vector2 = (Vector2.from_angle(angle) * radius * 0.65).round()
		canvas.draw_rect(Rect2(point - Vector2(1, 3), Vector2(2, 5)), Color(1.0, 0.48, 0.2, 0.65))
