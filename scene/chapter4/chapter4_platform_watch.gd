## ===== Boss高台驻留计时：逐角色、逐真实占位，离台即重置 =====
extends RefCounted
var _stays: Dictionary = {} ## 实例ID只用于本次驻留，绝不持有已释放角色引用。

## 清房、Boss死亡或战斗未开始时释放全部驻留记录。
func reset() -> void:
	_stays.clear()

## 普通索敌排除高台状态；真实驻留仍以平台occupant为准。
static func elevated(actor: Variant) -> bool:
	if not is_instance_valid(actor) or not actor is Node:
		return false
	if actor.get("is_elevated") == true or actor.get("on_platform") == true or bool(actor.get_meta(&"on_platform", false)):
		return true
	if preload("res://scene/chapter5/operator_field_effects.gd").airborne(actor):
		return true ## 安洁莉娜浮空中视同空中单位，地面近战Boss不选。
	if not actor.is_inside_tree():
		return false
	for node: Node in actor.get_tree().get_nodes_in_group(&"tactical_platform"):
		var occupant: WeakRef = node.get("occupant") as WeakRef
		if node.get("destroyed") != true and not node.is_queued_for_deletion() and occupant != null and occupant.get_ref() == actor:
			return true
	return false

## 只统计存活我方角色；倒地、死亡和释放均不保留计时。
static func living_ally(actor: Variant) -> bool:
	if not is_instance_valid(actor) or not actor is Node2D or actor.is_queued_for_deletion():
		return false
	if actor.get("is_dead") == true or actor.get("is_downed") == true or actor.get("current_hp") == null or float(actor.get("current_hp")) <= 0.0:
		return false
	return actor.is_in_group(&"player") or actor.is_in_group(&"chapter4_support")

## 到时目标交给调用者播放斩杀特效；同一次驻留只触发一次。
func step(owner: Node, delta: float, limit_seconds: float, active: bool = true) -> Array[Node2D]:
	var due: Array[Node2D] = []
	if not active or not is_instance_valid(owner) or owner.get_tree() == null or owner.is_queued_for_deletion() or owner.get("is_dead") == true:
		reset()
		return due
	var occupied: Dictionary = {}
	for node: Node in owner.get_tree().get_nodes_in_group(&"tactical_platform"):
		var platform: TacticalPlatform = node as TacticalPlatform
		if platform == null or platform.destroyed or platform.is_queued_for_deletion() or platform.occupant == null:
			continue
		var actor: Variant = platform.occupant.get_ref()
		if not living_ally(actor):
			continue
		var actor_id: int = actor.get_instance_id()
		var platform_id: int = platform.get_instance_id()
		occupied[actor_id] = true
		var stay: Dictionary = _stays.get(actor_id, {})
		if int(stay.get("platform", 0)) != platform_id:
			stay = {"platform": platform_id, "elapsed": 0.0, "triggered": false}
		stay["elapsed"] = float(stay["elapsed"]) + maxf(delta, 0.0)
		if not bool(stay["triggered"]) and float(stay["elapsed"]) + 0.000001 >= maxf(limit_seconds, 0.0):
			stay["triggered"] = true
			due.append(actor as Node2D)
		_stays[actor_id] = stay
	for actor_id: Variant in _stays.keys():
		if not occupied.has(actor_id):
			_stays.erase(actor_id)
	return due

## 斩杀使用真实倒地/伤害生命周期；开发无敌保留，不直接改HP绕过事件。
static func execute_target(actor: Variant) -> bool:
	if not living_ally(actor) or actor.get("dev_invincible") == true:
		return false
	if actor.has_method("force_down"):
		actor.call("force_down")
	elif actor is Player:
		var player: Player = actor as Player
		player.take_damage(player.current_hp + player.shield_cells + player.get_defense() + 1000.0, &"direct")
	elif actor is Enemy:
		var soldier: Enemy = actor as Enemy
		soldier._take_damage(soldier.current_hp + 1000.0, null, &"direct", true)
	return not living_ally(actor)
