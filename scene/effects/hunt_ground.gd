## ===== 猎场（碎骨 猎场I/II）：敌人死亡位置的短暂聚拢区 =====
## 规则来源：docs/effects.md 第三章「猎场I / 猎场II」。
##
##   猎场I ：位于高台时击杀敌人 → 在敌人死亡位置形成短暂猎场，范围内掉落物向中心聚集；
##   猎场II：范围与持续时间更大，且**猎场消失时自动拾取其中剩余的道具**。
##
## 本节点只负责"半径内的掉落物朝中心移动"与"到期结算"，参数由生成方（SkullActor）按
## 效果等级写入；没有猎场效果时这个节点根本不会被创建。
extends "res://scene/effects/strike_fields.gd"
class_name HuntGround

const PULL_MIN_DISTANCE: float = 2.0 ## 贴到中心附近就不再推，避免抖动

var radius: float = 64.0 ## 聚拢半径（px）
var duration: float = 3.0 ## 持续时间（秒）
var pull_speed: float = 90.0 ## 掉落物每秒被拉近的距离（px/s）
var enemy_move_bonus: float = 0.0 ## 猎场II场内敌人移速+15%，离开立即失效。
var auto_collect: bool = false ## 猎场II：消失时自动拾取残余道具
var collector: Node = null ## 拾取结算的承担者（碎骨；为 null 时只聚拢不拾取）
var _left: float = 0.0


## 猎场跟随地面层，不遮盖经过的拾取物和角色。
func _ready() -> void:
	super._ready()
	add_to_group(&"hunt_ground")
	_left = duration
	queue_redraw()


## 每物理帧：拉近范围内掉落物，倒计时结束后按等级决定是否自动拾取。
func _physics_process(delta: float) -> void:
	_pull_pickups(delta)
	if enemy_move_bonus > 0.0:
		for node: Node in get_tree().get_nodes_in_group(&"enemy"):
			var enemy: Enemy = node as Enemy
			if enemy != null and not enemy.is_dead and enemy.global_position.distance_to(global_position) <= radius:
				enemy.apply_effect_speed(&"skull_hunt_ground", 1.0 + enemy_move_bonus, 1.0, 0.08)
	_left = maxf(0.0, _left - delta)
	if _left > 0.0:
		return
	if auto_collect and is_instance_valid(collector):
		collector.call("_collect_pickups_in_radius", global_position, radius)
	queue_free()


## 半径内的掉落物朝中心移动（复用掉落物自身的位置，不新建实体）。
func _pull_pickups(delta: float) -> void:
	for node: Node in get_tree().get_nodes_in_group(&"pickup"):
		var pickup: Node2D = node as Node2D
		if pickup == null or pickup.is_queued_for_deletion():
			continue
		var offset: Vector2 = global_position - pickup.global_position
		if offset.length() > radius:
			continue
		if offset.length() <= PULL_MIN_DISTANCE:
			continue
		pickup.global_position += offset.normalized() * minf(pull_speed * delta, offset.length())


## 剩余时间（探针与测试读取）。
func time_left() -> float:
	return _left


## 淡青色聚拢圈：颜色与出口/准心同一套，弱于实际效果，不遮挡角色。
func _paint_surface(canvas: Node2D) -> void:
	canvas.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, Color(0.44, 0.88, 0.81, 0.35), 1.0)
	canvas.draw_arc(Vector2.ZERO, radius * 0.35, 0.0, TAU, 24, Color(0.44, 0.88, 0.81, 0.2), 1.0)
