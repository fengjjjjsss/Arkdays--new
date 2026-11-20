## ===== C037 断旗：队伍击杀后留在原地的萨卡兹战旗 =====
## 存续期间把附近敌人吸引过来；当前主控攻击旗帜范围内的敌人时，旗帜发出一次范围冲击（各旗独立冷却）。
## 冲击伤害归属攻击者但不算队伍攻击事件，不会再掉落新的战旗或触发其他命中联动。
extends Node2D

## ===== 参数与状态 =====

const LURE_RANGE_SCALE: float = 2.0 ## 吸引范围是冲击半径的倍数，敌人被拉进冲击圈。
const LURE_REFRESH: float = 0.5 ## 吸引每隔多少秒续一次。
const RING_COLOR: Color = Color(0.35, 0.95, 0.85, 0.35) ## 冲击范围提示圈。
var left: float = 4.0 ## 剩余存续秒数。
var radius: float = 64.0 ## 冲击半径。
var damage: float = 1.0 ## 每次冲击对范围内敌人的伤害。
var cooldown: float = 2.0 ## 同一面旗两次冲击的最短间隔。
var source_ref: WeakRef = null ## 留下战旗的队员，只用于缺省归因。
var strikes: int = 0 ## 已触发的冲击次数（测试统计）。
var _cooldown_left: float = 0.0 ## 冲击冷却剩余秒数。
var _lure_left: float = 0.0 ## 距下一次续吸引的秒数。
var _armed: bool = false ## 立旗后的第一个物理帧才可触发，留下战旗的那一击不会顺带引爆。

## ===== 生命周期 =====

## 加入战旗组供命中钩子查询，旗面沿用不灭旗帜的战旗图集（缩小）。
func _ready() -> void:
	z_index = 2
	add_to_group(&"collectible_standard")
	var banner: Node2D = (load("res://scene/effects/sentinel_banner.gd") as Script).new() as Node2D
	banner.set("frames", load("res://resources/animation/sarkaz/sarkaz_sentinel_banner_frames.tres") as SpriteFrames)
	banner.scale = Vector2.ONE * 0.465
	add_child(banner)

## 计时、续吸引与到期退场都受房间暂停控制。
func _physics_process(delta: float) -> void:
	_armed = true
	left -= delta
	var cooling: bool = _cooldown_left > 0.0
	_cooldown_left = maxf(0.0, _cooldown_left - delta)
	if cooling and _cooldown_left <= 0.0:
		queue_redraw()
	if left <= 0.0:
		queue_free()
		return
	_lure_left -= delta
	if _lure_left <= 0.0:
		_lure_left = LURE_REFRESH
		_lure_nearby()

## 吸引范围内的敌方普通单位走向战旗；Boss不受吸引。
func _lure_nearby() -> void:
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or enemy.status.is_boss:
			continue
		var faction: Variant = enemy.get("team")
		if faction != null and str(faction) != "enemy":
			continue
		if enemy.global_position.distance_to(global_position) <= radius * LURE_RANGE_SCALE:
			enemy.apply_lure(self, minf(left, LURE_REFRESH + 0.1))

## ===== 冲击 =====

## 目标点是否在本旗冲击范围内。
func covers(point: Vector2) -> bool:
	return global_position.distance_to(point) <= radius

## 主控攻击触发冲击：冷却中返回false；冲击走正常受伤与击杀入口，期间抑制队伍联动。
func strike(attacker: Object) -> bool:
	if _cooldown_left > 0.0 or left <= 0.0 or not _armed:
		return false
	_cooldown_left = cooldown
	strikes += 1
	var source: Player = attacker as Player if is_instance_valid(attacker) else null
	if source == null and source_ref != null:
		source = source_ref.get_ref() as Player
	PixelFx.shockwave(get_parent(), global_position, radius)
	CollectibleCombat.begin_suppressed()
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy == null or enemy.get("is_dead") == true or not enemy.has_method("_take_damage"):
			continue
		var faction: Variant = enemy.get("team")
		if faction != null and str(faction) != "enemy":
			continue
		if global_position.distance_to(enemy.global_position) <= radius:
			enemy.call("_take_damage", damage, source, &"explosion")
			if enemy is Enemy:
				(load("res://scene/combat/w_box_effects.gd") as Script).soul_hit(enemy, source)
	CollectibleCombat.end_suppressed()
	queue_redraw()
	return true

## 画出冲击范围，冷却中变淡。
func _draw() -> void:
	var color: Color = RING_COLOR if _cooldown_left <= 0.0 else Color(RING_COLOR, RING_COLOR.a * 0.4)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, color, 1.0)
