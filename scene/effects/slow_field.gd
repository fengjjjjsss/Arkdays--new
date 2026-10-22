## =============================================================================
## slow_field.gd — 滞缓力场（拾取「滞缓力场」道具时生成）
## =============================================================================
## 设计：力场自己不做"恢复"记账，而是给半径内敌人续期减速；敌人自带衰减计时，
## 重叠力场自然取更强倍率，敌人死亡也不会留下悬挂引用。
##
## 用法：Player._spawn_slow_field() 挂到 current_scene 下，设 slow_multiplier /
##       radius / duration 后由自身倒计时 queue_free。
## =============================================================================
extends Node2D
class_name SlowField

## 减速倍率（0.4 = 敌人只保留四成移速）
@export var slow_multiplier: float = 0.5
## 半径（px）
@export var radius: float = 80.0
## 持续时间（秒）
@export var duration: float = 5.0
## 施加间隔（秒）：0.2 秒足够，避免每帧遍历 enemy 组
@export var tick_interval: float = 0.2

var attack_rate_multiplier: float = 1.0 ## 余波II攻击频率倍率。
var _left: float = 0.0
var _tick: float = 0.0


func _ready() -> void:
	_left = duration
	# z_index=1：地面/覆盖瓦片是 0，力场画在它们之上；用 -1 会被地面完全盖住
	z_index = 1
	add_to_group(&"slow_field")


func _physics_process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		queue_free()
		return
	_tick -= delta
	if _tick <= 0.0:
		_tick = tick_interval
		_apply_to_enemies()
	queue_redraw()


## 对半径内敌人续期减速（续期 = 3 个 tick，避免边界抖动时闪回原速）
func _apply_to_enemies() -> void:
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead:
			continue
		if global_position.distance_to(enemy.global_position) <= radius:
			enemy.apply_external_slow(slow_multiplier, tick_interval * 3.0)
			if attack_rate_multiplier < 1.0:
				enemy.apply_effect_speed(&"aftermath", 1.0, attack_rate_multiplier, tick_interval * 3.0)


func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, Color(0.35, 0.6, 1.0, 0.10))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(0.45, 0.75, 1.0, 0.55), 1.5)
