## ===== 藏品独立战斗实体：燃烧、二次爆炸与追击魔剑 =====
extends Node2D

var kind: String = "burn" ## 实体种类由共享命中钩子确定。
var target_ref: WeakRef = null ## 原目标死亡后地雷仍保留在落点。
var source_ref: WeakRef = null ## 保留实际队伍归因且不延长角色生命周期。
var left: float = 0.0 ## 剩余存续时间，受暂停控制。
var tick_left: float = 0.0 ## 燃烧按独立间隔结算，不补发刷新前的伤害。
var launched: bool = false ## 魔剑等待队友命中后才移动。
var settled: bool = false ## 传播及爆炸都只结算一次。

## 逻辑实体挂载Claude Code编写的只读程序化视觉，与物品占位图标独立。
func _ready() -> void:
	z_index = 8
	tick_left = float(CollectibleCatalog.parameter("C034", "tick_seconds", 1.0))
	add_to_group(&"collectible_effect")
	var visual: Node2D = (load("res://scene/items/collectible_effect_visual.gd") as Script).new() as Node2D
	visual.set("warn_radius", float(CollectibleCatalog.parameter("C035", "radius", 40.0)) * CollectibleCatalog.explosion_radius_scale())
	add_child(visual)

## 弱引用转换只在使用时进行。
func target() -> Node2D:
	return target_ref.get_ref() as Node2D if target_ref != null else null

## 追加伤害沿用原攻击者，以便正常处理击杀奖励。
func source() -> Player:
	return source_ref.get_ref() as Player if source_ref != null else null

## 计时与追击受房间暂停控制；燃烧最后一跳允许在到期边界结算。
func _physics_process(delta: float) -> void:
	if settled:
		return
	var enemy: Node2D = target()
	var active_delta: float = minf(delta, maxf(left, 0.0))
	left -= delta
	if kind == "mine":
		if left <= 0.0:
			detonate()
		return
	if not is_instance_valid(enemy) or enemy.get("is_dead") == true:
		queue_free()
		return
	if kind == "burn":
		global_position = enemy.global_position
		tick_left -= active_delta
		var interval: float = maxf(0.05, float(CollectibleCatalog.parameter("C034", "tick_seconds", 1.0)))
		while tick_left <= 0.00001 and not settled and enemy.get("is_dead") != true:
			tick_left += interval
			spell(enemy, float(CollectibleCatalog.parameter("C034", "damage", 0.5)))
	elif launched and active_delta > 0.0:
		global_position = global_position.move_toward(enemy.global_position, float(CollectibleCatalog.parameter("C036", "speed", 240.0)) * active_delta)
		if global_position.distance_to(enemy.global_position) <= 4.0:
			settled = true
			burst("sword", 16.0)
			spell(enemy, float(CollectibleCatalog.parameter("C036", "damage", 1.5)))
			queue_free()
	else:
		global_position = enemy.global_position + Vector2(14.0, -20.0)
	if left <= 0.0:
		queue_free()
	queue_redraw()

## 独立法术走所有敌人与Boss原来的防御、法抗和死亡入口，抑制递归触发。
func spell(enemy: Node, damage: float) -> void:
	CollectibleCombat.begin_suppressed()
	enemy.call("take_spell_damage", damage, source())
	CollectibleCombat.end_suppressed()

## 队友触发追击；重复命中不会产生第二次攻击。
func launch() -> void:
	launched = true

## 二次爆炸使用正常物理爆炸伤害与击杀入口，不再生成新的地雷或魔剑。
func detonate() -> void:
	if settled:
		return
	settled = true
	var radius: float = float(CollectibleCatalog.parameter("C035", "radius", 40.0)) * CollectibleCatalog.explosion_radius_scale()
	burst("mine", radius)
	CollectibleCombat.begin_suppressed()
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy != null and enemy.get("is_dead") != true and global_position.distance_to(enemy.global_position) <= radius:
			enemy.call("_take_damage", float(CollectibleCatalog.parameter("C035", "damage", 1.5)), source(), &"explosion")
			if enemy is Enemy:
				(load("res://scene/combat/w_box_effects.gd") as Script).soul_hit(enemy, source())
	CollectibleCombat.end_suppressed()
	queue_free()

## 死亡仅传播尚未耗尽的秒数；旧目标上的实体随即退场。
func spread() -> void:
	if settled or left <= 0.0:
		return
	settled = true
	var enemy: Node2D = target()
	if is_instance_valid(enemy):
		global_position = enemy.global_position
	var radius: float = float(CollectibleCatalog.parameter("C034", "spread_radius", 64.0))
	burst("burn", radius)
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var other: Node2D = node as Node2D
		if other != null and other != enemy and other.get("is_dead") != true and global_position.distance_to(other.global_position) <= radius:
			CollectibleCombat.apply_burn(other, source(), left, true)
	queue_free()

## 短时爆发挂房间独立播放；纯视觉脚本不修改战斗数值或来源。
func burst(effect_kind: String, radius: float) -> void:
	(load("res://scene/items/collectible_effect_visual.gd") as Script).call("spawn_burst", get_parent(), global_position, effect_kind, radius)
