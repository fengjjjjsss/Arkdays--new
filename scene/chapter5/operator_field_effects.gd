## ===== 敌方随身领域施加在我方单位上的实时修正（安洁莉娜减速易伤） =====
## 领域每物理帧按真实距离登记/撤销；单位只读取当前仍登记的来源，
## 离开范围、领域结束、Boss死亡或节点离场都立即撤销，没有离场残留时间。
## 多个来源并存时移速取最强（最小倍率），受伤加值取最大，不叠加。
## 干员Boss技能留下的短时状态（operator_afflictions.gd）也在这里提供读取口：
## 浮空期间移速倍率为0，法抗降低由 resist_penalty() 交给各单位的法抗读取链。
extends RefCounted

const META_KEY: StringName = &"operator_field_mods"
const AIRBORNE_KEY: StringName = &"operator_airborne" ## 安洁莉娜俯冲浮空中。
const RESIST_KEY: StringName = &"operator_resist_down" ## 艾雅法拉大火球法抗降低值。

## 登记或刷新一个来源的修正。
static func apply(unit: Node, source_id: int, move_multiplier: float, damage_bonus: float) -> void:
	if not is_instance_valid(unit):
		return
	var mods: Dictionary = unit.get_meta(META_KEY, {}) as Dictionary
	mods[source_id] = Vector2(move_multiplier, damage_bonus)
	unit.set_meta(META_KEY, mods)

## 撤销一个来源；没有其他来源时删除元数据，单位恢复原值。
static func clear(unit: Node, source_id: int) -> void:
	if not is_instance_valid(unit) or not unit.has_meta(META_KEY):
		return
	var mods: Dictionary = unit.get_meta(META_KEY) as Dictionary
	mods.erase(source_id)
	if mods.is_empty():
		unit.remove_meta(META_KEY)
	else:
		unit.set_meta(META_KEY, mods)

## 当前移速倍率（未受影响恒为1.0；浮空中为0）。
static func move_multiplier(unit: Node) -> float:
	if unit.has_meta(AIRBORNE_KEY):
		return 0.0
	return slow_multiplier(unit)

## 只读取当前领域的减速，浮空锁定由 move_multiplier 处理。
static func slow_multiplier(unit: Node) -> float:
	if not unit.has_meta(META_KEY):
		return 1.0
	var result: float = 1.0
	for value: Variant in (unit.get_meta(META_KEY) as Dictionary).values():
		result = minf(result, (value as Vector2).x)
	return result

## 当前每次受伤的固定加值（未受影响恒为0）。
static func damage_bonus(unit: Node) -> float:
	if not unit.has_meta(META_KEY):
		return 0.0
	var result: float = 0.0
	for value: Variant in (unit.get_meta(META_KEY) as Dictionary).values():
		result = maxf(result, (value as Vector2).y)
	return result

## 是否正受任一领域影响（显示提示用）。
static func affected(unit: Node) -> bool:
	return is_instance_valid(unit) and unit.has_meta(META_KEY)

## 是否浮空：不能移动、翻滚与上下台，地面近战敌人不选、不命中。
static func airborne(unit: Variant) -> bool:
	return is_instance_valid(unit) and unit is Node and (unit as Node).has_meta(AIRBORNE_KEY)

## 当前法抗降低值（未受影响为0）；扣减后的负法抗仍由 CombatRules 按0结算。
static func resist_penalty(unit: Node) -> float:
	if not is_instance_valid(unit) or not unit.has_meta(RESIST_KEY):
		return 0.0
	return float(unit.get_meta(RESIST_KEY))
