## ===== 干员Boss随身领域的战斗判定（德克萨斯剑雨 / 安洁莉娜减速易伤） =====
## 领域是Boss的子节点：中心永远是Boss当前位置，Boss死亡/离场随之释放。
## 由Boss在自己的物理帧里调用 step()，暂停与Boss同步；显示交给 OperatorBossFx，
## 它读取这里同一份落剑表与受影响名单，显示范围即判定范围。
extends Node

const FIELDS: Script = preload("res://scene/chapter5/operator_field_effects.gd")
const IMPACT_SECONDS: float = 0.15 ## 落点闪光保留时长（纯显示，不再判定）。

var kind: StringName = &"" ## sword_rain / wind_domain
var radius: float = 80.0
## —— 剑雨 ——
var sword_rate: float = 10.0 ## 每秒落剑数，整个领域内均匀分布，领域内无人也照常落。
var warning: float = 0.45
var fall: float = 0.25
var hit_radius: float = 10.0
var sword_damage: float = 0.5
var sword_stun: float = 0.5
var hit_lockout: float = 0.6
var swords: Array[Dictionary] = [] ## {offset: 相对Boss的落点, age: 秒, landed: 是否已结算}
var swords_spawned: int = 0 ## 本次领域累计生成数（测试读取）。
var swords_landed: int = 0
var sword_hits: int = 0 ## 实际命中结算次数（每剑每单位最多一次）。
var _spawn_budget: float = 0.0
var _lockouts: Dictionary = {} ## 单位实例ID → 剩余锁定秒数。
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## —— 减速易伤 ——
var move_multiplier: float = 1.0
var damage_bonus: float = 0.0
var duration: float = 0.0
var _domain_elapsed: float = 0.0
var _slow_deadlines: Dictionary = {}
var affected_units: Array[Node] = [] ## 当前在范围内的我方单位（显示提示用）。
var _affected_ids: Dictionary = {} ## 实例ID → 弱引用，撤销时不保留裸引用。

## 每物理帧推进；center为Boss当前位置。
func step(delta: float, center: Vector2, allies: Array[Node2D]) -> void:
	if kind == &"sword_rain":
		_step_swords(delta, center, allies)
	elif kind == &"wind_domain":
		_step_domain(delta, center, allies)

## 错峰持续落剑：生成→预警→下落→落地瞬间按真实落点结算一次。
func _step_swords(delta: float, center: Vector2, allies: Array[Node2D]) -> void:
	for key: Variant in _lockouts.keys():
		_lockouts[key] = float(_lockouts[key]) - delta
		if float(_lockouts[key]) <= 0.0:
			_lockouts.erase(key)
	_spawn_budget += sword_rate * delta * preload("res://scene/chapter5/chapter5_boss_auras.gd").attack_rate_scale(get_parent())
	while _spawn_budget >= 1.0:
		_spawn_budget -= 1.0
		var distance: float = radius * sqrt(rng.randf())
		var angle: float = rng.randf() * TAU
		swords.append({"offset": Vector2(cos(angle), sin(angle)) * distance, "age": 0.0, "landed": false})
		swords_spawned += 1
	var land_time: float = warning + fall
	var kept: Array[Dictionary] = []
	for sword: Dictionary in swords:
		sword["age"] = float(sword["age"]) + delta
		if not bool(sword["landed"]) and float(sword["age"]) >= land_time:
			sword["landed"] = true
			swords_landed += 1
			_resolve_sword(center + (sword["offset"] as Vector2), allies)
		if float(sword["age"]) < land_time + IMPACT_SECONDS:
			kept.append(sword)
	swords = kept

## 单剑：落点半径内的每名我方单位法伤+眩晕；同一单位受锁定间隔限制。
func _resolve_sword(point: Vector2, allies: Array[Node2D]) -> void:
	for unit: Node2D in allies:
		if not is_instance_valid(unit) or unit.global_position.distance_to(point) > hit_radius:
			continue
		var key: int = unit.get_instance_id()
		if _lockouts.has(key):
			continue
		_lockouts[key] = hit_lockout
		sword_hits += 1
		strike(unit, sword_damage + preload("res://scene/chapter5/chapter5_boss_auras.gd").damage_bonus(get_parent(), &"spell"), sword_stun, get_parent())

## 可被落剑命中：存活、未倒地、仍在场的二维单位（德克萨斯小剑雨按组扫描时使用）。
static func can_strike(node: Variant) -> bool:
	if not is_instance_valid(node) or not node is Node2D:
		return false
	var unit: Node2D = node as Node2D
	if not unit.is_inside_tree() or unit.is_queued_for_deletion() or unit.get("is_dead") == true or unit.get("is_downed") == true:
		return false
	return unit.get("current_hp") == null or float(unit.get("current_hp")) > 0.0

## 一把剑命中一名我方单位：法术伤害（已含光环加值）后附加眩晕；无敌/翻滚保护期间不眩晕。
## 大剑雨与德克萨斯小剑雨共用同一结算。
static func strike(unit: Node, amount: float, stun: float, attacker: Node) -> void:
	var protected: bool = unit.get("is_invincible") == true or unit.get("dev_invincible") == true or float(unit.get("dodge_protection_left") if unit.get("dodge_protection_left") != null else 0.0) > 0.0
	if unit.has_method("take_unit_damage"):
		unit.call("take_unit_damage", amount, &"spell", "enemy")
	elif unit.has_method("take_damage"):
		unit.call("receive_attack", amount, &"spell", attacker) if unit.has_method("receive_attack") else unit.call("take_damage", amount, &"spell")
	if protected:
		return
	var status: Variant = unit.get("status")
	if status is ActorStatus:
		(status as ActorStatus).apply_stun(stun)
	elif unit.has_method("apply_stun"):
		unit.call("apply_stun", stun)

## 实时进出：范围内登记修正，离开立即撤销，没有离场残留。
func _step_domain(delta: float, center: Vector2, allies: Array[Node2D]) -> void:
	_domain_elapsed += delta
	var slow_scale: float = CollectibleCatalog.party_slow_duration_scale()
	var inside: Dictionary = {}
	affected_units.clear()
	for unit: Node2D in allies:
		if not is_instance_valid(unit) or unit.global_position.distance_to(center) > radius:
			continue
		var key: int = unit.get_instance_id()
		inside[key] = weakref(unit)
		affected_units.append(unit)
		var move_scale: float = move_multiplier
		if slow_scale < 1.0 and duration > 0.0 and unit.is_in_group(&"player"):
			if not _slow_deadlines.has(key):
				_slow_deadlines[key] = _domain_elapsed + maxf(0.0, duration - _domain_elapsed) * slow_scale
			if _domain_elapsed >= float(_slow_deadlines[key]):
				move_scale = 1.0
		FIELDS.apply(unit, get_instance_id(), move_scale, damage_bonus)
	for key: Variant in _affected_ids.keys():
		if not inside.has(key):
			_slow_deadlines.erase(key)
			FIELDS.clear((_affected_ids[key] as WeakRef).get_ref() as Node, get_instance_id())
	_affected_ids = inside

## 领域结束或Boss死亡：撤去全部效果。
func end_field() -> void:
	for key: Variant in _affected_ids.keys():
		FIELDS.clear((_affected_ids[key] as WeakRef).get_ref() as Node, get_instance_id())
	_affected_ids.clear()
	_slow_deadlines.clear()
	affected_units.clear()
	swords.clear()

## 任意离场路径（换房、Boss释放）也不留下修正。
func _exit_tree() -> void:
	end_field()
