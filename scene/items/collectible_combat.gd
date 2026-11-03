## ===== 藏品联动事件：切换主控、队伍命中与精英击杀共用钩子（C021-C025） =====
## 角色不各写一套事件逻辑：三名角色的命中都经 Enemy._apply_resolved_damage 进入这里，
## 切人只由 MainlineSquad._select_member 发出，精英死亡只由 Enemy 死亡入口发出。
extends RefCounted
class_name CollectibleCombat

const PARTY_ROLES: Array[String] = ["w", "kingslayer", "skull"] ## C024 需要的三名不同角色。
const HANDOFF_META: StringName = &"collectible_handoff_damage" ## C023 原主控下一次普攻伤害令牌。
static var _suppressed: int = 0 ## >0 时伤害不算队伍攻击事件（C024 追加伤害、敌方连锁爆炸）。
static var _basic_source_id: int = 0 ## 正在结算普攻命中的角色实例；C023 令牌只被普攻消耗。
static var _alarm_cooldown_left: float = 0.0 ## C064 全队共享冷却（队伍物理时间），换房清零。
static var _sheath: Dictionary = {} ## C066 队员实例 id -> {"window": 剩余出鞘时限, "cooldown": 剩余冷却}；换房清零。
const SHEATH_TINT: Color = Color(0.60, 0.86, 1.0, 0.90) ## C066 斩光沿用陈的蓝白刀光。

## 队伍角色归因：只认有效的 Player 来源（W/弑君者/碎骨），支援、敌人与抑制期间返回空。
static func party_role(source: Object) -> String:
	if _suppressed > 0 or source == null or not is_instance_valid(source) or not (source is Player):
		return ""
	var state: Node = CollectibleCatalog._state()
	if state == null:
		return ""
	var role: String = str(state.call("role_of", source))
	return role if role in PARTY_ROLES else ""

## 开始一段"非攻击事件"伤害（追加伤害/敌方连锁），期间命中不再触发联动。
static func begin_suppressed() -> void:
	_suppressed += 1

## 结束抑制段。
static func end_suppressed() -> void:
	_suppressed = maxi(0, _suppressed - 1)

## 普攻命中前登记来源，返回旧值供嵌套恢复。
static func begin_basic_attack(source: Object) -> int:
	var previous: int = _basic_source_id
	_basic_source_id = source.get_instance_id() if source != null and is_instance_valid(source) else 0
	return previous

## 普攻命中结束后恢复登记。
static func end_basic_attack(previous: int) -> void:
	_basic_source_id = previous

## 换房/新局清理静态登记，防止异常中断留下悬挂状态。
static func reset_transient() -> void:
	_suppressed = 0
	_basic_source_id = 0
	_alarm_cooldown_left = 0.0
	_sheath.clear()

## 队员新倒地：C064 冷却结束时对场上所有存活敌人造成真实伤害（无视防御与法抗，不算队伍攻击）；
## 冷却全队共享，同帧多人倒地只触发一次。返回是否触发。
static func on_party_downed(tree: SceneTree) -> bool:
	if tree == null or _alarm_cooldown_left > 0.0 or not CollectibleCatalog.has_owned("C064"):
		return false
	_alarm_cooldown_left = float(CollectibleCatalog.parameter("C064", "downed_alarm_cooldown", 10.0))
	var damage: float = float(CollectibleCatalog.parameter("C064", "downed_alarm_damage", 5.0))
	begin_suppressed()
	for node: Node in tree.get_nodes_in_group(&"enemy"):
		if is_instance_valid(node) and node.get("is_dead") != true and node.has_method("_take_damage"):
			node.call("_take_damage", damage, null, &"direct", true)
	end_suppressed()
	return true

## 队伍物理帧推进 C064 冷却与 C066 出鞘时限／冷却。
static func advance_party(delta: float) -> void:
	_alarm_cooldown_left = maxf(0.0, _alarm_cooldown_left - delta)
	for key: Variant in _sheath.keys():
		var entry: Dictionary = _sheath[key]
		entry["window"] = maxf(0.0, float(entry.get("window", 0.0)) - delta)
		entry["cooldown"] = maxf(0.0, float(entry.get("cooldown", 0.0)) - delta)

## C066：队员真实受击（生命或护盾减少）后，冷却结束时开启一次出鞘时限。
static func on_party_damaged(actor: Node) -> void:
	if not CollectibleCatalog.has_owned("C066") or party_role(actor).is_empty():
		return
	var entry: Dictionary = _sheath.get(actor.get_instance_id(), {})
	if float(entry.get("cooldown", 0.0)) > 0.0:
		return
	entry["window"] = float(CollectibleCatalog.parameter("C066", "window_seconds", 4.0))
	_sheath[actor.get_instance_id()] = entry

## C066：时限内的下一次普攻命中拔刀，以该队员为圆心斩击周围敌人并开始冷却；不算队伍攻击事件。
static func _try_sheath_slash(target: Node2D, source: Object) -> void:
	if source == null or not is_instance_valid(source) or not (source is Node2D) or source.get_instance_id() != _basic_source_id:
		return
	var entry: Dictionary = _sheath.get(source.get_instance_id(), {})
	if float(entry.get("window", 0.0)) <= 0.0 or float(entry.get("cooldown", 0.0)) > 0.0:
		return
	entry["window"] = 0.0
	entry["cooldown"] = float(CollectibleCatalog.parameter("C066", "cooldown", 6.0))
	var actor: Node2D = source as Node2D
	var radius: float = float(CollectibleCatalog.parameter("C066", "radius", 72.0))
	var damage: float = float(CollectibleCatalog.parameter("C066", "damage", 2.5))
	var facing: Vector2 = actor.global_position.direction_to(target.global_position) if target != null and is_instance_valid(target) else Vector2.RIGHT
	preload("res://scene/chapter4/chapter4_slash_fx.gd").spawn(actor, facing, radius, SHEATH_TINT)
	begin_suppressed()
	for node: Node in actor.get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy == null or not is_instance_valid(enemy) or enemy.get("is_dead") == true or not enemy.has_method("_take_damage"):
			continue
		if enemy.global_position.distance_to(actor.global_position) > radius:
			continue
		var was_broken: bool = enemy.has_method("has_defense_break") and bool(enemy.call("has_defense_break"))
		enemy.call("_take_damage", damage, actor, &"direct", false)
		if not was_broken and is_instance_valid(enemy) and enemy.get("is_dead") != true and enemy.has_method("apply_defense_break"):
			enemy.call("apply_defense_break", 1)
	end_suppressed()

## 真实切换主控：C021 新主控技能冷却 -1 秒；C023 原主控获得一次普攻 +1 令牌（不叠加）。
static func on_control_switch(previous: Node, current: Node) -> void:
	if current != null and is_instance_valid(current) and CollectibleCatalog.has_owned("C021") and current.has_method("reduce_skill_cooldown"):
		current.call("reduce_skill_cooldown", float(CollectibleCatalog.parameter("C021", "seconds", 1.0)))
	if previous != null and is_instance_valid(previous) and CollectibleCatalog.has_owned("C023"):
		previous.set_meta(HANDOFF_META, float(CollectibleCatalog.parameter("C023", "damage", 1.0)))

## 修正一次已结算（防御/法抗之后）的队伍命中：先加 C023 令牌，再乘 C025 标记加成；
## 同时登记 C024 命中角色与 C025 主控标记。返回最终扣血量。
static func modify_hit(enemy: Object, reduced: float, source: Object, role: String) -> float:
	var amount: float = reduced
	PermanentUnlocks.on_party_hit(enemy, role)
	_expansion_hit(enemy, source, role)
	if _basic_source_id != 0 and source.get_instance_id() == _basic_source_id and source.has_meta(HANDOFF_META):
		amount += float(source.get_meta(HANDOFF_META))
		source.remove_meta(HANDOFF_META)
	if CollectibleCatalog.has_owned("C025"):
		var mark: Dictionary = enemy.get("_collectible_mark")
		if not mark.is_empty() and float(mark.get("left", 0.0)) > 0.0 and str(mark.get("role", "")) != role:
			amount *= 1.0 + float(CollectibleCatalog.parameter("C025", "damage_bonus", 0.0))
		if role == CollectibleCatalog.controlled_role():
			enemy.set("_collectible_mark", {"role": role, "left": float(CollectibleCatalog.parameter("C025", "seconds", 3.0))})
	if CollectibleCatalog.has_owned("C024"):
		var hits: Dictionary = enemy.get("_collectible_hits")
		hits[role] = float(CollectibleCatalog.parameter("C024", "window", 3.0))
	return amount

## 命中后（目标仍存活）检查 C024：三名不同角色均在窗口内命中且冷却结束 → 追加固定伤害。
## 追加伤害为 direct 且无视防御，经 _take_damage 走各Boss自身受伤规则，抑制期间不再递归计数。
static func after_hit(enemy: Object, source: Object) -> void:
	_expansion_after_hit(enemy, source)
	if CollectibleCatalog.has_owned("C066"):
		_try_sheath_slash(enemy as Node2D, source)
	if not CollectibleCatalog.has_owned("C024") or enemy.get("is_dead") == true:
		return
	if float(enemy.get("_collectible_resonance_left")) > 0.0:
		return
	var hits: Dictionary = enemy.get("_collectible_hits")
	for role: String in PARTY_ROLES:
		if float(hits.get(role, 0.0)) <= 0.0:
			return
	hits.clear()
	enemy.set("_collectible_resonance_left", float(CollectibleCatalog.parameter("C024", "cooldown", 3.0)))
	begin_suppressed()
	enemy.call("_take_damage", float(CollectibleCatalog.parameter("C024", "damage", 2.0)), source if is_instance_valid(source) else null, &"direct", true)
	end_suppressed()

## 真实精英死亡：C022 令半径内仍存活的敌方单位进入虚弱（ActorStatus 默认一级倍率）。
static func on_elite_death(enemy: Node2D) -> void:
	if not CollectibleCatalog.has_owned("C022") or enemy == null or not enemy.is_inside_tree():
		return
	var radius: float = float(CollectibleCatalog.parameter("C022", "radius", 96.0))
	var seconds: float = float(CollectibleCatalog.parameter("C022", "seconds", 3.0))
	for node: Node in enemy.get_tree().get_nodes_in_group(&"enemy"):
		var other: Node2D = node as Node2D
		if other == null or other == enemy or not is_instance_valid(other) or other.get("is_dead") == true:
			continue
		if other.global_position.distance_to(enemy.global_position) <= radius and other.has_method("apply_weaken"):
			other.call("apply_weaken", seconds)

## 新藏品命中登记只接受真实队伍攻击；独立追加伤害不递归触发。
static func _expansion_hit(enemy: Object, source: Object, role: String) -> void:
	var target: Node2D = enemy as Node2D
	if target == null:
		return
	if CollectibleCatalog.has_owned("C034") and randf() < float(CollectibleCatalog.parameter("C034", "chance", 0.3)):
		apply_burn(target, source, float(CollectibleCatalog.parameter("C034", "seconds", 3.0)))
	if CollectibleCatalog.has_owned("C041"):
		var hits: Dictionary = target.get_meta(&"collectible_focus_hits", {})
		hits[role] = float(CollectibleCatalog.parameter("C041", "window", 2.0))
		target.set_meta(&"collectible_focus_hits", hits)
		if hits.size() == PARTY_ROLES.size():
			target.set_meta(&"collectible_focus_left", float(CollectibleCatalog.parameter("C041", "seconds", 2.0)))
	if CollectibleCatalog.has_owned("C036") and role == CollectibleCatalog.controlled_role():
		if float(target.get_meta(&"collectible_sword_cooldown", 0.0)) <= 0.0 and _effect(target, &"collectible_sword") == null and randf() < float(CollectibleCatalog.parameter("C036", "chance", 0.15)):
			_spawn_effect(target, source, "sword", float(CollectibleCatalog.parameter("C036", "seconds", 4.0)))
			target.set_meta(&"collectible_sword_cooldown", float(CollectibleCatalog.parameter("C036", "cooldown", 1.0)))

## W/弑君者可提前引爆；魔剑只由非主控队员真实命中激活。
static func _expansion_after_hit(enemy: Object, source: Object) -> void:
	var role: String = party_role(source)
	var target: Node2D = enemy as Node2D
	if role.is_empty() or target == null:
		return
	var mine: Node = _effect(target, &"collectible_mine")
	if mine != null and role in ["w", "kingslayer"]:
		mine.call("detonate")
	var sword: Node = _effect(target, &"collectible_sword")
	if sword != null and role != CollectibleCatalog.controlled_role():
		sword.call("launch")

## 榴弹命中已破防目标时留下独立落点，不要求目标之后存活。
static func on_grenade_hit(enemy: Node2D, source: Object, was_broken: bool) -> void:
	if not was_broken or party_role(source) != "skull" or not CollectibleCatalog.has_owned("C035"):
		return
	if _effect(enemy, &"collectible_mine") == null and randf() < float(CollectibleCatalog.parameter("C035", "chance", 0.25)):
		_spawn_effect(enemy, source, "mine", float(CollectibleCatalog.parameter("C035", "fuse_seconds", 2.0)))

## 读取效果弱引用，自动忽略已经释放或排队释放的实例。
static func _effect(target: Node, key: StringName) -> Node:
	var ref: WeakRef = target.get_meta(key) as WeakRef if target.has_meta(key) else null
	var effect: Node = ref.get_ref() as Node if ref != null else null
	return effect if is_instance_valid(effect) and not effect.is_queued_for_deletion() else null

## 三种战斗实体都挂房间节点，死亡动画不会吞掉独立爆炸或追击。
static func _spawn_effect(target: Node2D, source: Object, kind: String, seconds: float) -> Node:
	if not target.is_inside_tree() or target.get_parent() == null:
		return null
	var effect: Node2D = (load("res://scene/items/collectible_effect.gd") as Script).new() as Node2D
	effect.set("kind", kind)
	effect.set("target_ref", weakref(target))
	effect.set("source_ref", weakref(source) if is_instance_valid(source) else null)
	effect.set("left", seconds)
	var room: Node = target
	while room.get_parent() != null and room.get_parent() != target.get_tree().root:
		room = room.get_parent()
	var point: Vector2 = target.global_position + (Vector2(14.0, -20.0) if kind == "sword" else Vector2.ZERO)
	effect.position = (room as Node2D).to_local(point) if room is Node2D else point
	room.add_child(effect)
	target.set_meta(StringName("collectible_" + kind), weakref(effect))
	return effect

## 重复燃烧刷新到至少完整持续时间，传播叠加剩余秒数并受上限约束。
static func apply_burn(target: Node2D, source: Object, seconds: float, spread: bool = false) -> void:
	if target.get("is_dead") == true or not target.is_in_group(&"enemy"):
		return
	var burn: Node = _effect(target, &"collectible_burn")
	var maximum: float = float(CollectibleCatalog.parameter("C034", "max_seconds", 6.0))
	if burn == null:
		_spawn_effect(target, source, "burn", minf(seconds, maximum))
	else:
		var remaining: float = float(burn.get("left"))
		burn.set("left", minf(maximum, remaining + seconds if spread else maxf(remaining, seconds)))

## 实际死亡时传播剩余燃烧，持续法术击杀仍走原死亡与击杀事件总线。
static func on_enemy_death(enemy: Node2D) -> void:
	if enemy.get("is_dead") == true:
		return
	var burn: Node = _effect(enemy, &"collectible_burn")
	if burn != null:
		burn.call("spread")

## 易伤对追加法术、爆炸与支援也只乘一次。
static func vulnerability_multiplier(enemy: Node) -> float:
	return 1.0 + (CollectibleCatalog.owned_parameter("C041", "damage_bonus", 0.0) if float(enemy.get_meta(&"collectible_focus_left", 0.0)) > 0.0 else 0.0)

## 按目标物理时间递减三人集火窗口、易伤及魔剑生成冷却。
static func advance_target(enemy: Node, delta: float) -> void:
	for key: StringName in [&"collectible_focus_left", &"collectible_sword_cooldown"]:
		if enemy.has_meta(key):
			enemy.set_meta(key, maxf(0.0, float(enemy.get_meta(key)) - delta))
	var hits: Dictionary = enemy.get_meta(&"collectible_focus_hits", {})
	for role: Variant in hits.keys():
		hits[role] = maxf(0.0, float(hits[role]) - delta)
		if float(hits[role]) <= 0.0:
			hits.erase(role)
	_advance_stun_shock(enemy, delta)

## C063：晕眩中每满一个间隔结算一次法术伤害，刚晕眩不立即结算；晕眩结束清空不足一个间隔的进度。
static func _advance_stun_shock(enemy: Node, delta: float) -> void:
	if enemy.get("is_dead") == true or not enemy.has_method("is_stunned") or not bool(enemy.call("is_stunned")) or not CollectibleCatalog.has_owned("C063"):
		if enemy.has_meta(&"collectible_stun_shock"):
			enemy.remove_meta(&"collectible_stun_shock")
		return
	var interval: float = maxf(0.05, float(CollectibleCatalog.parameter("C063", "stun_shock_interval", 1.0)))
	var progress: float = float(enemy.get_meta(&"collectible_stun_shock", 0.0)) + delta
	while progress >= interval and enemy.get("is_dead") != true:
		progress -= interval
		begin_suppressed()
		enemy.call("take_spell_damage", float(CollectibleCatalog.parameter("C063", "stun_shock_damage", 1.0)), null)
		end_suppressed()
	enemy.set_meta(&"collectible_stun_shock", progress)
