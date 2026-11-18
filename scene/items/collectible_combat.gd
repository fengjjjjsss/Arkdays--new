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
const AFFLICTIONS_PATH: String = "res://scene/chapter5/operator_afflictions.gd" ## C070 浮空沿用干员Boss状态节点（运行时加载）。
const FIREBALL_PATH: String = "res://scene/chapter5/operator_big_fireball.gd" ## C069 大火球沿用艾雅法拉大火球（运行时加载）。
const STANDARD_PATH: String = "res://scene/items/collectible_standard.gd" ## C037 断旗战旗实体（运行时加载）。
const FIREBALL_KEYS: Array[String] = ["speed", "max_distance", "fuse_radius", "blast_radius", "damage", "burn_seconds", "burn_damage", "resist_amount", "resist_seconds"] ## C069 参数名与大火球属性同名。
static var _volcano_count: int = 0 ## C069 主控普攻出手计数：切人保留，换房清零。
## C071 冲锋中的队员实例 ID 与已加速秒数。
static var _forward: Dictionary = {}
const SPARKS_PATH: String = "res://scene/effects/piercer_sparks.gd" ## C071 撞击沿用穿刺手的卡肉火星（运行时加载）。
const FORWARD_MIN_SPEED: float = 10.0 ## C071 冲锋撞击要求的最低移动速度：站着不动贴着敌人不算撞。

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
	_volcano_count = 0
	_forward.clear()

## 队员新倒地：C064 冷却结束时对场上所有存活敌人造成真实伤害（无视防御与法抗，不算队伍攻击）；
## 冷却全队共享，同帧多人倒地只触发一次。返回是否触发。
static func on_party_downed(tree: SceneTree) -> bool:
	if tree != null and is_instance_valid(tree.current_scene):
		tree.current_scene.set_meta(&"collectible_party_downed", true)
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

## 队伍物理帧推进 C064 冷却和 C071 冲锋。
static func advance_party(delta: float) -> void:
	_alarm_cooldown_left = maxf(0.0, _alarm_cooldown_left - delta)
	_advance_forward(delta)

## C066/C073 按结算时的主控归属判断，沿用切人后的藏品身份。
static func is_controlled_member(actor: Object) -> bool:
	var role: String = party_role(actor)
	return not role.is_empty() and role == CollectibleCatalog.controlled_role()

## C073 只为伤害严格低于主控实时防御的敌弹掷一次概率。
static func reflects_weak_bullet(actor: Player, amount: float) -> bool:
	if not CollectibleCatalog.has_owned("C073") or actor.current_hp <= 0.0 or actor.get("is_downed") == true or not is_controlled_member(actor):
		return false
	if CrisisLevel.enemy_damage(amount) >= actor.get_defense():
		return false
	return randf() < float(CollectibleCatalog.parameter("C073", "reflection_chance"))

## 折角战报在生成清场奖励时读取本场倒地记录；救起后仍保留。
static func clean_clear_ingots(tree: SceneTree) -> int:
	var room: Node = tree.current_scene if tree != null else null
	if room == null or room.has_meta(&"collectible_party_downed"):
		return 0
	return int(CollectibleCatalog.stat("clean_clear_ingots"))

## 防爆衬片由当前主控消耗，全队本房共享一次。
static func reduce_first_blast(actor: Player, amount: float, kind: StringName) -> float:
	if kind != &"explosion" or amount <= 0.0 or not CollectibleCatalog.has_owned("C076") or not is_controlled_member(actor):
		return amount
	var room: Node = actor.get_tree().current_scene if actor.is_inside_tree() else null
	if room == null or room.has_meta(&"collectible_first_blast_used"):
		return amount
	room.set_meta(&"collectible_first_blast_used", true)
	return maxf(0.0, amount - CollectibleCatalog.owned_parameter("C076", "first_blast_reduction"))

## 普攻间隔实时读取护盾，临时血盾不计入普通护盾上限。
static func full_shield_attack_speed(actor: Player) -> float:
	if not CollectibleCatalog.has_owned("C078") or actor.shield_cells < 1.0 or not is_controlled_member(actor):
		return 0.0
	if actor.shield_cells < float(CollectibleCatalog._state().call("get_max_shield_cells", actor.effect_role())):
		return 0.0
	return CollectibleCatalog.owned_parameter("C078", "full_shield_attack_speed")

## 手动救援完成时消耗本房次数，并按施救者实际护盾上限恢复。
static func on_manual_rescue(helper: Player) -> void:
	if not is_instance_valid(helper) or helper.get("is_controlled") != true or not CollectibleCatalog.has_owned("C079"):
		return
	var room: Node = helper.get_tree().current_scene if helper.is_inside_tree() else null
	if room == null or room.has_meta(&"collectible_manual_rescue_used"):
		return
	room.set_meta(&"collectible_manual_rescue_used", true)
	var cap: float = float(CollectibleCatalog._state().call("get_max_shield_cells", helper.effect_role()))
	var amount: float = CollectibleCatalog.owned_parameter("C079", "rescue_shield")
	if helper.shield_cells < cap:
		helper.shield_cells = minf(cap, helper.shield_cells + amount)
		helper.shield_changed.emit(helper.shield_cells)

## 真实切换主控：C021 新主控技能冷却 -1 秒；C023 原主控获得一次普攻 +1 令牌（不叠加）；C071 新主控开始冲锋。
static func on_control_switch(previous: Node, current: Node) -> void:
	start_forward(current)
	if current != null and is_instance_valid(current) and CollectibleCatalog.has_owned("C021") and current.has_method("reduce_skill_cooldown"):
		current.call("reduce_skill_cooldown", float(CollectibleCatalog.parameter("C021", "seconds", 1.0)))
	if previous != null and is_instance_valid(previous) and CollectibleCatalog.has_owned("C023"):
		previous.set_meta(HANDOFF_META, float(CollectibleCatalog.parameter("C023", "damage", 1.0)))

## C071：冲锋只跟着新主控，再次切人时原主控的冲锋立即结束，三人轮切也只有一人加速。
static func start_forward(current: Node) -> void:
	_forward.clear()
	if current != null and is_instance_valid(current) and CollectibleCatalog.has_owned("C071") and not party_role(current).is_empty():
		_forward[current.get_instance_id()] = 0.0

## 判断队员是否正在冲锋，含尚未积累移速的起步时刻。
static func forward_active(actor: Object) -> bool:
	return is_instance_valid(actor) and _forward.has(actor.get_instance_id())

## 读取前进号从起步到满速所需的秒数。
static func _forward_ramp_seconds() -> float:
	return maxf(0.001, float(CollectibleCatalog.parameter("C071", "seconds", 5.0)))

## 按冲锋时间线性累积移速加成，到达上限后保持。
static func forward_multiplier(actor: Object) -> float:
	if not forward_active(actor) or not CollectibleCatalog.has_owned("C071"):
		return 1.0
	var progress: float = float(_forward[actor.get_instance_id()]) / _forward_ramp_seconds()
	return 1.0 + progress * float(CollectibleCatalog.parameter("C071", "move_bonus", 0.25))

## C071 撞击伤害取该队员当前普攻伤害：近战角色读 get_attack_damage，W 按单发子弹伤害。
static func forward_attack(actor: Node) -> float:
	if actor.has_method("get_attack_damage"):
		return float(actor.call("get_attack_damage"))
	var state: Node = CollectibleCatalog._state()
	var bonus: float = float(state.call("get_damage_bonus", "w")) if state != null else 0.0
	return 1.0 + bonus + float(actor.get("temp_damage_bonus"))

## C071 冲锋计时，并检查冲锋中的队员是否撞上敌人；倒地或离场即结束。
static func _advance_forward(delta: float) -> void:
	for key: Variant in _forward.keys():
		var actor: Node2D = instance_from_id(int(key)) as Node2D
		if actor == null or not actor.is_inside_tree() or actor.get("is_downed") == true or not CollectibleCatalog.has_owned("C071"):
			_forward.erase(key)
			continue
		_forward[key] = minf(float(_forward[key]) + delta, _forward_ramp_seconds())
		try_forward_ram(actor)

## C071：达到满速的队员迎面撞上地面敌人时，按当前攻击力造成一次物理伤害（计防御，不算队伍攻击事件），
## 迸出火星并结束冲锋。台上、浮空与飞行目标不算；站着不动或背向敌人不算撞。返回是否撞上。
static func try_forward_ram(actor: Node2D) -> bool:
	if not forward_active(actor) or not CollectibleCatalog.has_owned("C071") or float(actor.get("current_hp")) <= 0.0:
		return false
	if float(_forward[actor.get_instance_id()]) < _forward_ramp_seconds():
		return false
	if actor.get("is_elevated") == true or actor.get("on_platform") == true or bool(actor.get_meta(&"on_platform", false)):
		return false
	var motion: Vector2 = actor.get("velocity") as Vector2
	if motion.length() < FORWARD_MIN_SPEED:
		return false
	var reach: float = float(CollectibleCatalog.parameter("C071", "reach", 10.0))
	for node: Node in actor.get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy == null or not is_instance_valid(enemy) or enemy.get("is_dead") == true or not enemy.has_method("_take_damage"):
			continue
		if enemy.get("team") != null and enemy.get("team") != "enemy":
			continue
		if enemy.has_method("can_receive_melee") and not bool(enemy.call("can_receive_melee", actor, false)):
			continue
		var radius: float = float(enemy.call("_collision_radius")) if enemy.has_method("_collision_radius") else 8.0
		var offset: Vector2 = enemy.global_position - actor.global_position
		if offset.length() > radius + reach or motion.dot(offset) <= 0.0:
			continue
		_forward.erase(actor.get_instance_id())
		begin_suppressed()
		enemy.call("_take_damage", forward_attack(actor), actor, &"direct", false)
		end_suppressed()
		var sparks: Script = load(SPARKS_PATH) as Script
		var room: Node = _room_of(actor)
		if sparks != null and room != null:
			sparks.call("burst", room, enemy.global_position, offset.normalized())
		return true
	return false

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
	_standard_after_hit(enemy, source)
	_expansion_after_hit(enemy, source)
	_operator_after_hit(enemy, source)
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

## C068／C070：当前主控命中后目标仍存活时按概率追加；追加法伤不算队伍攻击事件。
## C068 法伤后再晕眩（Boss晕眩按既有衰减）；C070 浮空沿用干员Boss浮空，Boss按晕眩衰减比例缩短。
static func _operator_after_hit(enemy: Object, source: Object) -> void:
	var target: Node2D = enemy as Node2D
	if target == null or not is_instance_valid(target) or target.get("is_dead") == true:
		return
	var role: String = party_role(source)
	if role.is_empty() or role != CollectibleCatalog.controlled_role():
		return
	if CollectibleCatalog.has_owned("C068") and randf() < float(CollectibleCatalog.parameter("C068", "chance", 0.15)):
		OperatorBossFx.burst(target, &"hit_sniper", target.global_position + Vector2(0.0, -10.0), Vector2.DOWN, 0.12)
		begin_suppressed()
		target.call("take_spell_damage", float(CollectibleCatalog.parameter("C068", "damage", 1.0)), source if source is Player else null)
		end_suppressed()
		if is_instance_valid(target) and target.get("is_dead") != true and target.has_method("apply_stun"):
			target.call("apply_stun", float(CollectibleCatalog.parameter("C068", "stun_seconds", 0.5)))
	if CollectibleCatalog.has_owned("C070") and is_instance_valid(target) and target.get("is_dead") != true and randf() < float(CollectibleCatalog.parameter("C070", "chance", 0.15)):
		var seconds: float = float(CollectibleCatalog.parameter("C070", "airborne_seconds", 2.5))
		var status: Variant = target.get("status")
		if status is ActorStatus and (status as ActorStatus).is_boss:
			seconds *= ActorStatus.BOSS_STUN_SCALE
		(load(AFFLICTIONS_PATH) as Script).call("apply_airborne", target, seconds, _room_of(target))

## C069：当前主控每出手一次普攻计数一次（不论命中，切人不清零），满N次时额外朝出手方向发射大火球。
static func on_basic_attack(source: Node, direction: Vector2) -> void:
	if not CollectibleCatalog.has_owned("C069") or not (source is Node2D):
		return
	var role: String = party_role(source)
	if role.is_empty() or role != CollectibleCatalog.controlled_role():
		return
	_volcano_count += 1
	if _volcano_count < maxi(1, int(CollectibleCatalog.parameter("C069", "every", 10))):
		return
	_volcano_count = 0
	spawn_volcano_fireball(source as Node2D, direction)

## C069 大火球：数值同艾雅法拉大火球，只命中敌方单位；伤害归属发射者，但不算队伍攻击事件。
static func spawn_volcano_fireball(source: Node2D, direction: Vector2) -> Node2D:
	var parent: Node = source.get_parent()
	if parent == null or not source.is_inside_tree() or direction.is_zero_approx():
		return null
	var aim: Vector2 = direction.normalized()
	var ball: Node2D = (load(FIREBALL_PATH) as Script).new() as Node2D
	ball.set("target_team", &"enemy")
	ball.set("direction", aim)
	for key: String in FIREBALL_KEYS:
		ball.set(key, float(CollectibleCatalog.parameter("C069", key, float(ball.get(key)))))
	ball.set("source_ref", weakref(source))
	ball.set("room_ref", weakref(_room_of(source)))
	ball.z_index = 4
	parent.add_child(ball)
	ball.global_position = source.global_position + aim * 8.0
	return ball

## 单位所在房间（场景树根下的第一层节点）。
static func _room_of(unit: Node) -> Node:
	var room: Node = unit
	while room.get_parent() != null and room.get_parent() != unit.get_tree().root:
		room = room.get_parent()
	return room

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
	_try_drop_standard(enemy)
	var burn: Node = _effect(enemy, &"collectible_burn")
	if burn != null:
		burn.call("spread")

## C037：队伍真实击杀敌方单位时按概率在原地留下战旗；追加伤害与支援的击杀不算。
static func _try_drop_standard(enemy: Node2D) -> void:
	if not CollectibleCatalog.has_owned("C037") or enemy == null or not enemy.is_inside_tree() or not enemy.is_in_group(&"enemy"):
		return
	var faction: Variant = enemy.get("team")
	if faction != null and str(faction) != "enemy":
		return
	var killer: Object = enemy.call("kill_credit") if enemy.has_method("kill_credit") else null
	if party_role(killer).is_empty() or randf() >= float(CollectibleCatalog.parameter("C037", "chance", 0.15)):
		return
	spawn_standard(enemy, killer)

## C037 战旗挂在房间节点下，原地立起；敌人死亡动画不会带走它。
static func spawn_standard(at: Node2D, source: Object) -> Node2D:
	var room: Node = _room_of(at)
	if room == null or not (room is Node2D):
		return null
	var standard: Node2D = (load(STANDARD_PATH) as Script).new() as Node2D
	standard.set("left", float(CollectibleCatalog.parameter("C037", "seconds", 4.0)))
	standard.set("radius", float(CollectibleCatalog.parameter("C037", "radius", 64.0)))
	standard.set("damage", float(CollectibleCatalog.parameter("C037", "damage", 1.0)))
	standard.set("cooldown", float(CollectibleCatalog.parameter("C037", "cooldown", 2.0)))
	standard.set("source_ref", weakref(source) if is_instance_valid(source) else null)
	standard.position = (room as Node2D).to_local(at.global_position)
	room.add_child(standard)
	return standard

## C037：当前主控的队伍攻击命中战旗范围内的敌人时，该旗发出一次冲击（目标是否存活都算）。
## 只看场上战旗，不要求仍持有断旗：萨卡兹旗帜事件交还断旗后，博士战开场立起的战旗同样响应。
static func _standard_after_hit(enemy: Object, source: Object) -> void:
	var role: String = party_role(source)
	var target: Node2D = enemy as Node2D
	if role.is_empty() or role != CollectibleCatalog.controlled_role() or target == null or not is_instance_valid(target) or not target.is_inside_tree():
		return
	for node: Node in target.get_tree().get_nodes_in_group(&"collectible_standard"):
		if not node.is_queued_for_deletion() and bool(node.call("covers", target.global_position)):
			node.call("strike", source)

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
