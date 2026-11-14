## ===== 马拉松大赛：战斗模式第二层的平行Boss房（“冠军”穿刺手） =====
## 方形地图，四角四边八座高台围成一圈，中心是红门；相邻高台之间的八道缝隙各有一股朝内或朝外的气流。
## 气流方向每20秒（战斗时间）各自重抽一次；穿刺手穿过缝隙时按顺风／逆风加减速（见 sarkaz_piercer.gd，最多4层）。
## 我方队员与敌方小兵同样受气流影响：顺风加一层（移速×1.75），逆风减一层，没有加速时逆风无效，最多2层；
## 每层在最后一次变化后保持10秒，到时清零。台上、浮空与飞行单位不受影响，移动方向取单位当前速度。
## 四波敌人都从中心红门出来，第三波带出穿刺手和少量小怪；穿刺手死前第三波不算清场。
extends "res://scene/floor2/floor2_room.gd"

## ===== 常量 =====

const ROUTE_NETWORK: Script = preload("res://scene/world/route_network.gd") ## 编辑器折线构成的追击路网。
const AIR_CURRENTS: Script = preload("res://scene/effects/piercer_air_currents.gd") ## 缝隙气流。
const PIERCER_KEY: String = "enemy_sarkaz_piercer" ## 穿刺手（EnemyPaths 键）。
const RING: Array[String] = ["TacticalPlatform1", "TacticalPlatform2", "TacticalPlatform3", "TacticalPlatform4", "TacticalPlatform5", "TacticalPlatform6", "TacticalPlatform7", "TacticalPlatform8"] ## 高台环，从左上角起顺时针。
const SHIFT_SECONDS: float = 20.0 ## 气流换向间隔（战斗时间）。
const UNIT_MAX_LEVEL: int = 2 ## 队员与小兵的气流加速上限。
const UNIT_LEVEL_SECONDS: float = 10.0 ## 队员与小兵的加速在最后一次变化后保持的秒数。
const SPEED_STEP: float = 1.75 ## 每层加速的移速倍率（与穿刺手相同）。
const FLOW_ALIGN: float = 0.2 ## 移动方向与气流方向的点积超过该值才算顺风或逆风。
const MIN_FLOW_SPEED: float = 5.0 ## 低于该速度（px/s）进缝隙不算穿过。
const AIR_SPEED_KEY: StringName = &"piercer_air" ## 敌方速度效果表里的气流键。

## ===== 场景参数与运行状态 =====

@export var ring_center: Vector2 = Vector2(320, 224) ## 高台环中心（房间坐标），判定朝内／朝外。
var currents: Node2D = null ## 缝隙气流节点。
var piercer: Enemy = null ## 场上的穿刺手；未出场或已阵亡为空。
var _shift_left: float = SHIFT_SECONDS ## 距下一次换向的秒数。
var _rng: RandomNumberGenerator = RandomNumberGenerator.new() ## 气流方向随机源。
var _units: Dictionary = {} ## 单位实例 id -> {ref 弱引用, level 层数, zone 所在缝隙, left 剩余秒数}。

## ===== 生命周期 =====

## Boss生命不吃房间倍率；穿刺手随波次出生时登记。
func _enter_tree() -> void:
	boss_hp_multiplier = 1.0
	if not child_entered_tree.is_connected(_on_child_entered):
		child_entered_tree.connect(_on_child_entered)
	super._enter_tree()

## 建立追击路网与八道缝隙气流，并抽一次初始风向。
func _ready() -> void:
	ROUTE_NETWORK.network_for_room(self)
	_rng.randomize()
	currents = AIR_CURRENTS.new() as Node2D
	currents.name = "AirCurrents"
	add_child(currents)
	var ring: Array[TacticalPlatform] = []
	for node_name: String in RING:
		var platform: TacticalPlatform = get_node_or_null(node_name) as TacticalPlatform
		if platform != null:
			ring.append(platform)
	currents.call("setup", ring, ring_center)
	currents.call("reroll", _rng)
	super._ready()

## 刷怪器冻结（对白、关卡标题）或队伍演出时停表，气流按战斗时间换向并作用于队员与小兵。
func _physics_process(delta: float) -> void:
	var spawner: WaveSpawner = get_node_or_null("WaveSpawner") as WaveSpawner
	if spawner == null or not spawner.can_process() or spawner.get_current_wave_index() < 0:
		return
	var squad: Node = get_node_or_null("MainlineSquad")
	if squad != null and (bool(squad.get("cinematic")) or bool(squad.get("failed"))):
		return
	_shift_left -= delta
	if _shift_left <= 0.0:
		_shift_left += SHIFT_SECONDS
		shift_currents()
	update_units(delta)

## 离开房间时撤掉队员身上的气流加速。
func _exit_tree() -> void:
	for entry: Dictionary in _units.values():
		var unit: Node = (entry["ref"] as WeakRef).get_ref() as Node
		if unit is Player:
			unit.set("air_current_multiplier", 1.0)
	_units.clear()

## 所有缝隙各自重抽方向。
func shift_currents() -> void:
	if currents != null:
		currents.call("reroll", _rng)

## ===== 队员与小兵的气流 =====

## 逐个单位判定进出缝隙，并推进加速的保持时间。
func update_units(delta: float) -> void:
	if currents == null:
		return
	for node: Node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"enemy"):
		if not _air_affects(node):
			continue
		var unit: CharacterBody2D = node as CharacterBody2D
		var id: int = unit.get_instance_id()
		if not _units.has(id):
			_units[id] = {"ref": weakref(unit), "level": 0, "zone": -1, "left": 0.0}
		var entry: Dictionary = _units[id]
		var zone: int = int(currents.call("zone_at", unit.global_position))
		if zone != int(entry["zone"]):
			entry["zone"] = zone
			if zone >= 0:
				_cross(unit, entry, currents.call("flow", zone) as Vector2)
		if int(entry["level"]) > 0:
			entry["left"] = float(entry["left"]) - delta
			if float(entry["left"]) <= 0.0:
				_set_unit_level(unit, entry, 0)
	for id: Variant in _units.keys():
		if (_units[id]["ref"] as WeakRef).get_ref() == null:
			_units.erase(id)

## 气流作用对象：存活的地面队员与敌方小兵；穿刺手自己结算，台上、浮空、飞行与倒地单位不算。
func _air_affects(node: Node) -> bool:
	if not (node is CharacterBody2D) or node.is_queued_for_deletion() or node.has_signal("crashed"):
		return false
	if node.get("is_dead") == true or node.get("is_downed") == true or node.get("is_air") == true:
		return false
	if node.get("is_elevated") == true or node.get("on_platform") == true or bool(node.get_meta(&"on_platform", false)) or node.has_meta(&"operator_airborne"):
		return false
	if node is Player:
		return float(node.get("current_hp")) > 0.0
	var faction: Variant = node.get("team")
	return node is Enemy and (faction == null or str(faction) == "enemy")

## 单位穿过一道缝隙：按当前移动方向判定顺风或逆风。
func _cross(unit: CharacterBody2D, entry: Dictionary, flow: Vector2) -> void:
	if flow == Vector2.ZERO or unit.velocity.length() < MIN_FLOW_SPEED:
		return
	var along: float = unit.velocity.normalized().dot(flow)
	var level: int = int(entry["level"])
	if along > FLOW_ALIGN and level < UNIT_MAX_LEVEL:
		_set_unit_level(unit, entry, level + 1)
	elif along < -FLOW_ALIGN and level > 0:
		_set_unit_level(unit, entry, level - 1)

## 改写单位的气流层数：队员写移速倍率，敌人挂速度效果；层数归零时撤掉。
func _set_unit_level(unit: CharacterBody2D, entry: Dictionary, level: int) -> void:
	entry["level"] = clampi(level, 0, UNIT_MAX_LEVEL)
	entry["left"] = UNIT_LEVEL_SECONDS if int(entry["level"]) > 0 else 0.0
	var multiplier: float = pow(SPEED_STEP, float(int(entry["level"])))
	if unit is Player:
		unit.set("air_current_multiplier", multiplier)
	elif unit is Enemy:
		if int(entry["level"]) > 0:
			(unit as Enemy).apply_effect_speed(AIR_SPEED_KEY, multiplier, 1.0, UNIT_LEVEL_SECONDS)
		else:
			((unit as Enemy).get("_effect_speeds") as Dictionary).erase(AIR_SPEED_KEY)

## 单位当前的气流层数（测试与诊断）。
func unit_level(unit: Node) -> int:
	if unit == null or not _units.has(unit.get_instance_id()):
		return 0
	return int(_units[unit.get_instance_id()]["level"])

## ===== 穿刺手 =====

## 波次刷出的穿刺手：记下引用，死后清空。
func _on_child_entered(node: Node) -> void:
	if node is Enemy and node.has_signal("crashed"):
		piercer = node as Enemy
		node.tree_exiting.connect(_on_piercer_exiting.bind(node))

## 穿刺手离场时清空引用。
func _on_piercer_exiting(node: Node) -> void:
	if piercer == node:
		piercer = null
