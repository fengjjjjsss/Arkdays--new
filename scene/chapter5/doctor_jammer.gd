## ===== 博士干扰装置：可击毁的临时发射塔，半径与显示同源 =====
extends Chapter4Actor

const RADIUS: float = 96.0
const LIFE: float = 8.0
var remaining: float = LIFE ## 战斗时间，不计暂停。
var affected: Dictionary = {} ## 离开范围立即撤销两项减益。
var sparks: float = 0.0
var ended: bool = false

## 使用已有受击体和敌人选中通道，不占援军编队、不产生掉落。
func _init() -> void:
	super()
	var data: Chapter4ActorConfig = Chapter4ActorConfig.new()
	data.actor_id = "signal_relay"
	data.max_hp = 20
	data.collision_radius = 8
	data.scales_with_room_multiplier = false
	data.defense = 0
	data.magic_resistance = 0
	data.pickup_drop_chance = 0
	configure(data, "enemy", null, Vector2.ZERO)
	set_meta(&"battle_priority", true)
	set_meta(&"stationary", true)

## 仅影响普通援军，百夫长和随行卫队共用其编队的免疫标记。
static func eligible(ally: Chapter4Actor) -> bool:
	return is_instance_valid(ally) and not ally.is_dead and not ally.is_queued_for_deletion() and ally.team == "support" and not (is_instance_valid(ally.formation_unit) and ally.formation_unit.has_meta(&"centurion_ally"))

## 固定耐久，不受房间和危机的生命倍率二次放大。
func _ready() -> void:
	super._ready()
	max_hp = 20
	current_hp = 20
	animated_sprite.hide()
	collision_layer = 4
	collision_mask = 0
	z_index = 8
	add_to_group(&"offscreen_alert")
	configure_damage_volume(Vector2(16, 24), Vector2(0, -7))

## 命中闪光与剩余耐久条均跟随实际判定。
func _physics_process(delta: float) -> void:
	if ended:
		sparks += delta
		if sparks >= 0.32:
			queue_free()
		queue_redraw()
		return
	remaining -= delta
	if remaining <= 0:
		_die()
		return
	_update_hit_blink(delta)
	status.update(delta)
	var current: Dictionary = {}
	for node: Node in get_tree().get_nodes_in_group(&"chapter4_support"):
		var ally: Chapter4Actor = node as Chapter4Actor
		if not eligible(ally) or ally.global_position.distance_squared_to(global_position) > RADIUS * RADIUS:
			continue
		current[ally.get_instance_id()] = weakref(ally)
		ally.set_meta(&"signal_jammed", true)
	for key: int in affected:
		if not current.has(key):
			_release(key)
	affected = current
	queue_redraw()

## 仅撤销本装置记录过的援军。
func _release(key: int) -> void:
	var ally: Node = (affected[key] as WeakRef).get_ref() as Node
	if is_instance_valid(ally):
		ally.remove_meta(&"signal_jammed")

## 直接移除套用的减益，保留极短碎裂动画。
func _die() -> void:
	if ended:
		return
	ended = true
	is_dead = true
	_clear()
	remove_from_group(&"enemy")
	remove_from_group(&"chapter4_hostile")
	remove_from_group(&"offscreen_alert")
	set_deferred("collision_layer", 0)
	touch_damage_area.set_deferred("collision_layer", 0)
	queue_redraw()

## 移除影响不依赖下一次物理帧。
func _clear() -> void:
	for key: int in affected:
		_release(key)
	affected.clear()

## 直接通关或离房也要回收减益。
func _exit_tree() -> void:
	_clear()

## 蓝紫扫描环、天线电波、受扰单位断线标志与击毁碎片。
func _draw() -> void:
	var cyan: Color = Color("76f5ff")
	if ended:
		for i: int in range(14):
			var p: Vector2 = Vector2.from_angle(i * 2.4) * (5.0 + sparks * (44 + i * 4))
			draw_rect(Rect2(p.round() - Vector2(1, 10 - 80 * sparks * sparks), Vector2(3, 3)), Color(cyan, 1.0 - sparks / 0.32))
		return
	var elapsed: float = LIFE - remaining
	var phase: float = fposmod(elapsed * 1.1, 1.0)
	draw_circle(Vector2.ZERO, RADIUS, Color(0.36, 0.19, 0.92, 0.09))
	draw_arc(Vector2.ZERO, RADIUS * phase, 0, TAU, 48, Color(cyan, 0.55 * (1.0 - phase)), 1)
	for i: int in range(32):
		var a: float = TAU * i / 32
		draw_arc(Vector2.ZERO, RADIUS, a, a + 0.12, 3, Color("ad88ef"), 1.4)
	for key: int in affected:
		var ally: Node2D = (affected[key] as WeakRef).get_ref() as Node2D
		if is_instance_valid(ally):
			var t: Vector2 = to_local(ally.global_position).round() + Vector2(0, -19)
			draw_polyline(PackedVector2Array([t + Vector2(-4, -2), t, t + Vector2(4, -2)]), Color("ca92ff"), 2)
	draw_rect(Rect2(-9, -10, 18, 13), Color("10142c"))
	draw_rect(Rect2(-7, -9, 14, 9), Color("536293"))
	draw_rect(Rect2(-2, -22, 4, 13), Color("172040"))
	draw_rect(Rect2(-1, -22, 2, 12), cyan)
	draw_rect(Rect2(-3, -23, 6, 5), Color.WHITE if hit_blink_time_left > 0 else Color("fcae4c"))
	for side: float in [0.0, PI]:
		for i: int in range(2):
			draw_arc(Vector2(0,-21), 6 + i * 4 + phase * 2, side - 0.7, side + 0.7, 5, Color(cyan,1.0 - phase * 0.6), 1.6)
	draw_rect(Rect2(-12,-34,24,5), Color("101224"))
	draw_rect(Rect2(-11,-33,22 * current_hp / 20,2), Color("ff7c5b"))
	draw_rect(Rect2(-11,-31,22 * remaining / LIFE,1), cyan)
