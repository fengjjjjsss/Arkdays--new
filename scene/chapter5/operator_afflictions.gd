## ===== 干员Boss施加在我方单位上的短时状态：法抗降低 / 浮空 =====
## 规格见 docs/floor5.md“干员Boss技能”。状态节点挂在受影响单位下，随单位暂停与释放；
## 单位倒地、死亡、离开施加时所在的房间或节点离场都立即撤销，不跨房残留。
## （艾雅法拉大火球的燃烧是地面领域 operator_burn_field.gd，不挂在单位身上。）
##   法抗降低：由 OperatorFieldEffects.resist_penalty() 读取；负法抗仍按0结算（沿用 CombatRules）。
##   浮空：不能移动、翻滚和上下台，仍可照常攻击；地面近战敌人不选、不命中。
extends Node2D

const FIELDS: Script = preload("res://scene/chapter5/operator_field_effects.gd")
const SELF_PATH: String = "res://scene/chapter5/operator_afflictions.gd"
const NODE_NAME: String = "OperatorAfflictions"
const EPSILON: float = 0.0001 ## 计时边界容差，吸收逐帧浮点误差。
const RESIST_MARK: Color = Color(0.72, 0.5, 1.0) ## 法抗降低提示（紫色下指箭头）。

var resist_left: float = 0.0 ## 法抗降低剩余秒数。
var resist_amount: float = 0.0 ## 法抗降低值。
var _landing_source: WeakRef = null ## 温压落地伤害归属。
var _landing_damage: float = 0.0 ## 同一段浮空只结算一次落地。
var airborne_left: float = 0.0 ## 浮空剩余秒数。
var _room_ref: WeakRef = null ## 施加时所在房间；房间离场即清除。

## 取得（必要时创建）单位身上的状态节点；无效、倒地或已死亡的单位返回 null。
static func of(unit: Node, room: Node = null) -> Node2D:
	if not _alive(unit) or not unit is Node2D or not unit.is_inside_tree():
		return null
	var existing: Node = unit.get_node_or_null(NODE_NAME)
	if existing != null and not existing.is_queued_for_deletion():
		if room != null and existing.get("_room_ref") == null:
			existing.set("_room_ref", weakref(room))
		return existing as Node2D
	var node: Node2D = (load(SELF_PATH) as Script).new() as Node2D
	node.name = NODE_NAME
	node.set("_room_ref", weakref(room) if room != null else null)
	unit.add_child(node)
	return node

## 法抗降低：取较大降低值，时长刷新为完整时长。
static func apply_resist_down(unit: Node, seconds: float, amount: float, room: Node = null) -> void:
	if seconds <= 0.0 or amount <= 0.0:
		return
	var node: Node2D = of(unit, room)
	if node == null:
		return
	node.set("resist_left", seconds)
	node.set("resist_amount", maxf(float(node.get("resist_amount")), amount))
	unit.set_meta(FIELDS.RESIST_KEY, float(node.get("resist_amount")))

## 浮空：时长取较长者；立即打断进行中的翻滚，速度归零。
static func apply_airborne(unit: Node, seconds: float, room: Node = null, landing_source: Node = null, landing_damage: float = 0.0) -> void:
	if seconds <= 0.0:
		return
	var node: Node2D = of(unit, room)
	if node == null:
		return
	node.set("airborne_left", maxf(float(node.get("airborne_left")), seconds))
	if landing_damage > 0.0 and is_instance_valid(landing_source):
		node.set("_landing_source", weakref(landing_source))
		node.set("_landing_damage", landing_damage)
	unit.set_meta(FIELDS.AIRBORNE_KEY, true)
	if unit.get("dodge_time_left") != null:
		unit.set("dodge_time_left", 0.0)
	if unit is CharacterBody2D:
		(unit as CharacterBody2D).velocity = Vector2.ZERO

## 受击保护：无敌、开发无敌或翻滚保护期间命中不附加控制与减益（同剑雨眩晕口径）。
static func shielded(unit: Node) -> bool:
	if not is_instance_valid(unit):
		return true
	var dodge: Variant = unit.get("dodge_protection_left")
	return unit.get("is_invincible") == true or unit.get("dev_invincible") == true or (dodge != null and float(dodge) > 0.0)

## 存活且未倒地。
static func _alive(unit: Variant) -> bool:
	if not is_instance_valid(unit) or not unit is Node:
		return false
	var node: Node = unit as Node
	if node.is_queued_for_deletion() or node.get("is_dead") == true or node.get("is_downed") == true:
		return false
	return node.get("current_hp") == null or float(node.get("current_hp")) > 0.0

## 跟随单位物理帧推进；暂停时与单位一同停止。
func _physics_process(delta: float) -> void:
	var unit: Node = get_parent()
	var room: Node = _room_ref.get_ref() as Node if _room_ref != null else null
	if not _alive(unit) or (_room_ref != null and (room == null or not room.is_inside_tree())):
		_finish()
		return
	if resist_left > 0.0:
		resist_left -= delta
		if resist_left <= EPSILON:
			resist_left = 0.0
			resist_amount = 0.0
			unit.remove_meta(FIELDS.RESIST_KEY)
	if airborne_left > 0.0:
		airborne_left -= delta
		if airborne_left <= EPSILON:
			airborne_left = 0.0
			unit.remove_meta(FIELDS.AIRBORNE_KEY)
			_apply_landing_damage(unit)
	if resist_left <= 0.0 and airborne_left <= 0.0:
		_finish()
		return
	queue_redraw()

## 浮空自然结束才结算落地伤害；死亡与清房不触发。
func _apply_landing_damage(unit: Node) -> void:
	var source: Node = _landing_source.get_ref() as Node if _landing_source != null else null
	var damage: float = _landing_damage
	_landing_source = null
	_landing_damage = 0.0
	if unit.is_in_group(&"enemy") and is_instance_valid(source) and damage > 0.0:
		unit.call("_take_damage", damage, source)

## 撤去全部状态与元数据后释放本节点。
func _finish() -> void:
	_clear_meta()
	resist_left = 0.0
	airborne_left = 0.0
	if not is_queued_for_deletion():
		queue_free()

## 删除宿主上的减益元数据（宿主可能已在释放）。
func _clear_meta() -> void:
	var unit: Node = get_parent()
	if not is_instance_valid(unit):
		return
	if unit.has_meta(FIELDS.RESIST_KEY):
		unit.remove_meta(FIELDS.RESIST_KEY)
	if unit.has_meta(FIELDS.AIRBORNE_KEY):
		unit.remove_meta(FIELDS.AIRBORNE_KEY)

## 换房、单位释放或重置时不留下任何修正。
func _exit_tree() -> void:
	_clear_meta()
	resist_left = 0.0
	airborne_left = 0.0
	if not is_queued_for_deletion():
		queue_free()

## 单像素点。
func _px(point: Vector2, color: Color) -> void:
	draw_rect(Rect2(point.floor(), Vector2.ONE), color)

## 法抗降低保留紫色箭头，浮空由共用角色特效绘制。
func _draw() -> void:
	if resist_left > 0.0:
		var head: Vector2 = Vector2(8.0, -27.0 if airborne_left <= 0.0 else -37.0)
		_px(head, RESIST_MARK)
		_px(head + Vector2(0, 1), RESIST_MARK)
		_px(head + Vector2(0, 2), RESIST_MARK)
		_px(head + Vector2(-1, 1), RESIST_MARK)
		_px(head + Vector2(1, 1), RESIST_MARK)
