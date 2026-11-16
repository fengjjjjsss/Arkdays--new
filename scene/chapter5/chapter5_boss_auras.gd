## ===== 第三层Boss房与第五层的同房Boss光环：实时查询，不改资源、不把加值写回演员 =====
extends RefCounted

const SOURCE_GROUP: StringName = &"chapter5_aura_source"
const CHEN_DAMAGE: float = 0.5
const HOSHIGUMA_DEFENSE: float = 1.0
const EXUSIAI_ATTACK_RATE: float = 1.2
const TEXAS_SPAWN_INTERVAL: float = 0.75
const TEXAS_POPULATION: float = 1.25
const EYJAFJALLA_SPELL: float = 0.5
const EYJAFJALLA_RESISTANCE: float = 0.5
const ANGELINA_MOVE_SPEED: float = 1.2

## 同一帧内按身份分好的光环来源；帧号或来源组人数变化即重建。
## 每名演员每帧都会多次查询光环，来源的死亡、待释放与是否仍在本房仍逐次实时判定。
static var _cache_physics: int = -1 ## 来源分组所在物理帧。
static var _cache_process: int = -1 ## 来源分组所在处理帧。
static var _cache_count: int = -1 ## 分组时来源组人数。
static var _cache_by_id: Dictionary = {} ## boss_id -> 来源数组。
const NO_SOURCES: Array = [] ## 本身份没有来源（只读）。

## 最近带光环标记的房间；测试场使用相同标记。
static func room_for(subject: Node) -> Node:
	var cursor: Node = subject
	while is_instance_valid(cursor):
		if bool(cursor.get_meta(&"chapter5_boss_aura_room", false)):
			return cursor
		cursor = cursor.get_parent()
	return null

## 支援、玩家和中立残骸不接受敌方强化；无阵营的战场调度器可查询全房规则。
static func _enemy_subject(subject: Node) -> bool:
	if not is_instance_valid(subject):
		return false
	var team: Variant = subject.get("team")
	if team != null:
		return str(team) == "enemy"
	return not subject.is_in_group(&"player") and not subject.is_in_group(&"chapter4_support") and not subject.is_in_group(&"chapter5_wreck")

## 来源身份由真实集团注册；独立Boss测试也可通过角色字段识别本人豁免。
static func boss_id(subject: Node) -> String:
	if not is_instance_valid(subject):
		return ""
	if subject.has_meta(&"chapter5_boss_id"):
		return str(subject.get_meta(&"chapter5_boss_id"))
	var role: Variant = subject.get("boss_role")
	return "enemy_" + str(role) if role != null else ""

## 同类仅生效一次；来源死亡、待释放或离开本房即失效。
## 场上没有任何光环来源时直接返回（每名演员每帧移速/攻速都会问一次，大批同屏时先查组人数最省）。
## 本身份没有任何来源时，不必再判定阵营与所在房间。
static func active(subject: Node, id: String, exclude_self: bool = false) -> bool:
	if not is_instance_valid(subject) or not subject.is_inside_tree():
		return false
	var tree: SceneTree = subject.get_tree()
	if tree.get_node_count_in_group(SOURCE_GROUP) == 0:
		return false
	var sources: Array = _sources_with(tree, id)
	if sources.is_empty():
		return false
	if not _enemy_subject(subject) or (exclude_self and boss_id(subject) == id):
		return false
	var room: Node = room_for(subject)
	if room == null or not room.is_inside_tree():
		return false
	for raw_source: Variant in sources:
		if not is_instance_valid(raw_source):
			continue
		var source: Node = raw_source as Node
		if not source.is_inside_tree() or source.is_queued_for_deletion() or not room.is_ancestor_of(source):
			continue
		if source.get("is_dead") == true:
			continue
		var hp: Variant = source.get("current_hp")
		if hp == null or float(hp) > 0.0:
			return true
	return false

## 本帧身份为 id 的敌方光环来源（身份与阵营在注册后不变，可整帧复用）。
static func _sources_with(tree: SceneTree, id: String) -> Array:
	var physics: int = Engine.get_physics_frames()
	var process: int = Engine.get_process_frames()
	var count: int = tree.get_node_count_in_group(SOURCE_GROUP)
	if physics != _cache_physics or process != _cache_process or count != _cache_count:
		var by_id: Dictionary = {}
		for source: Node in tree.get_nodes_in_group(SOURCE_GROUP):
			if not is_instance_valid(source) or not _enemy_subject(source):
				continue
			var key: String = boss_id(source)
			if not by_id.has(key):
				by_id[key] = []
			(by_id[key] as Array).append(source)
		_cache_physics = physics
		_cache_process = process
		_cache_count = count
		_cache_by_id = by_id
	return _cache_by_id.get(id, NO_SOURCES) as Array

## 艾雅法拉的光环只加其他敌人的法术伤害；荆棘反伤走独立入口。
static func spell_bonus(subject: Node) -> float:
	return EYJAFJALLA_SPELL if active(subject, "enemy_eyjafjalla", true) else 0.0

## 陈排除本人，法术可再叠艾雅法拉；物理弹、炮与近战不吃法伤加值。
static func damage_bonus(subject: Node, kind: StringName = &"direct") -> float:
	return (CHEN_DAMAGE if active(subject, "enemy_chen", true) else 0.0) + (spell_bonus(subject) if kind == &"spell" else 0.0)

## 星熊只强化其他敌人的物理防御。
static func defense_bonus(subject: Node) -> float:
	return HOSHIGUMA_DEFENSE if active(subject, "enemy_hoshiguma", true) else 0.0

## 艾雅法拉只强化其他敌人的法抗，本人沿用资源数值。
static func resistance_bonus(subject: Node) -> float:
	return EYJAFJALLA_RESISTANCE if active(subject, "enemy_eyjafjalla", true) else 0.0

## 能天使强化包括本人的敌方攻击频率，不改技能总时长与寿命。
static func attack_rate_scale(subject: Node) -> float:
	return EXUSIAI_ATTACK_RATE if active(subject, "enemy_exusiai") else 1.0

## 安洁莉娜强化包括本人的敌方移速，和既有减速相乘。
static func move_speed_scale(subject: Node) -> float:
	return ANGELINA_MOVE_SPEED if active(subject, "enemy_angelina") else 1.0

## 德克萨斯缩短敌方出兵间隔，不影响我方援军、门权或战斗总时钟。
static func spawn_interval_scale(subject: Node) -> float:
	return TEXAS_SPAWN_INTERVAL if active(subject, "enemy_texas") else 1.0

## 德克萨斯提高敌方编队和演员双预算；恢复上限时不删除已有敌人。
static func population_scale(subject: Node) -> float:
	return TEXAS_POPULATION if active(subject, "enemy_texas") else 1.0
