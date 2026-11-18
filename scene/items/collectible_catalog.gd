## ===== 配置化全队藏品：目录、抽取资格与事件数值 =====
extends RefCounted
class_name CollectibleCatalog

const CONFIG_PATH: String = "res://resources/config/collectibles.json"
const CONTROLLED_ONLY: Array[String] = ["C002", "C027", "C067"] ## 只对当前主控生效的数值藏品。
const COPY_ID: String = "C065" ## 复写纸：获得时复制本件之前最后获得的一件。
static var _config: Dictionary = {} ## 唯一数据源；未实现藏品不投放也不生效。

## 按需读取完整藏品表，供UI和行为共用。
static func config() -> Dictionary:
	if _config.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		if parsed is Dictionary:
			_config = parsed as Dictionary
	return _config

## 仅运行时访问autoload，不让敌人/编辑器脚本预载依赖单例。
static func _state() -> Node:
	if is_instance_valid(_state_node) and _state_node.is_inside_tree():
		return _state_node
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	_state_node = tree.root.get_node_or_null("GameState") if tree != null else null
	return _state_node

static var _state_node: Node = null ## 缓存的 GameState 自动加载；失效或离树时重新查找（敌人每帧移速都会经此查询）。

static var _row_index: Dictionary = {} ## collectible_id -> 定义（同ID取第一条，与逐条查找一致）。
static var _row_index_source: Array = [] ## 建索引时的藏品数组；数组被替换或增删条目即重建。

## 返回对应定义；旧热水壶ID维持兼容。按ID建索引（敌人每帧移速都会经 C049 查一次，逐条扫表开销大）。
static func row(collectible_id: String) -> Dictionary:
	var list: Array = config().get("collectibles", [])
	if not is_same(list, _row_index_source) or _row_index_source.size() != _row_index.size() + _duplicate_rows:
		_rebuild_row_index(list)
	return _row_index.get(collectible_id, {}) as Dictionary

static var _duplicate_rows: int = 0 ## 重复ID条数（只为判断数组是否增删过条目）。

## 重建ID索引。
static func _rebuild_row_index(list: Array) -> void:
	_row_index = {}
	_duplicate_rows = 0
	_row_index_source = list
	for entry: Variant in list:
		var id: String = str((entry as Dictionary).get("collectible_id", ""))
		if _row_index.has(id):
			_duplicate_rows += 1
			continue
		_row_index[id] = entry

## 判断已持有且已实现，未实现定义不能经开发授予意外生效；先查持有（未持有时不必查定义）。
static func has_owned(collectible_id: String) -> bool:
	var state: Node = _state()
	return state != null and int(state.get("collectibles").get(collectible_id, 0)) > 0 and bool(row(collectible_id).get("enabled", false))

## 参数集中来自effect_parameters，不在演员/UI写数值。
static func parameter(collectible_id: String, key: String, default: Variant = 0.0) -> Variant:
	var parameters: Dictionary = row(collectible_id).get("effect_parameters", {})
	return parameters.get(key, default)

## 已持有藏品的单项参数；未持有时返回 default，供阶段二联动机制读取。
static func owned_parameter(collectible_id: String, key: String, default: float = 0.0) -> float:
	return float(parameter(collectible_id, key, default)) if has_owned(collectible_id) else default

## C055-C057：拾取时快照到独立副本，角色特化和广域传递不重复放大，不修改共享资源。
static func enhance_pickup(source: PickupConfig) -> PickupConfig:
	if source == null or source.has_meta(&"collectible_enhanced"):
		return source
	var result: PickupConfig = source.duplicate() as PickupConfig
	result.set_meta(&"collectible_enhanced", true)
	var duration_scale: float = 1.0
	match result.pickup_type:
		PickupConfig.PickupType.RAPID, PickupConfig.PickupType.SPIRAL, PickupConfig.PickupType.PIERCE:
			duration_scale += owned_parameter("C055", "armament_duration_bonus")
			result.duration *= duration_scale
		PickupConfig.PickupType.SHOCKWAVE:
			result.shockwave_damage *= 1.0 + owned_parameter("C055", "shockwave_damage_bonus")
		PickupConfig.PickupType.MEDKIT:
			result.heal_amount += owned_parameter("C056", "medical_pickup_bonus")
		PickupConfig.PickupType.SHIELD:
			result.shield_cells += owned_parameter("C056", "shield_pickup_bonus")
		PickupConfig.PickupType.ALLY_HEAL:
			result.set_meta(&"collectible_support_amount", 1.0 + owned_parameter("C056", "medical_pickup_bonus"))
		PickupConfig.PickupType.ALLY_SHIELD:
			result.set_meta(&"collectible_support_amount", 1.0 + owned_parameter("C056", "shield_pickup_bonus"))
		PickupConfig.PickupType.SPEED, PickupConfig.PickupType.SILENCE_FIELD:
			duration_scale += owned_parameter("C057", "tactical_duration_bonus")
			result.duration *= duration_scale
		PickupConfig.PickupType.SLOW_FIELD:
			result.slow_field_duration *= 1.0 + owned_parameter("C057", "tactical_duration_bonus")
	## 增强后的拾取提示只保留名称，实际数值由角色结算正文给出，避免旧5秒/1点标签冲突。
	if duration_scale > 1.0 or result.slow_field_duration > source.slow_field_duration or result.shockwave_damage > source.shockwave_damage or result.heal_amount > source.heal_amount or result.shield_cells > source.shield_cells or float(result.get_meta(&"collectible_support_amount", 1.0)) > 1.0:
		result.display_name = source.display_name.get_slice(" · ", 0).get_slice("（", 0)
	result.set_meta(&"collectible_duration_scale", duration_scale)
	return result

## 负面状态持续时间只对实际队员缩短。
static func party_slow_duration_scale() -> float:
	return 1.0 - clampf(stat("slow_duration_reduction"), 0.0, 1.0)

## 共用击退缩放，牵引等非击退位移由调用方保留。
static func party_knockback_scale() -> float:
	return 1.0 - clampf(stat("knockback_distance_reduction"), 0.0, 1.0)

## 当前主控角色（已归一）；没有 GameState 时为空。
static func controlled_role() -> String:
	var state: Node = _state()
	return str(state.get("squad_controlled_role")) if state != null else ""

## 汇总藏品数值并按持有份数叠加（C065 复制品计入），当前主控限定加成（C002/C027）跟随真实切人身份。
static func stat(key: String, role: String = "") -> float:
	var total: float = 0.0
	var state: Node = _state()
	if state == null:
		return total
	var normalized: String = str(state.call("normalize_role", role))
	var owned: Dictionary = state.get("collectibles")
	for collectible_id: String in owned:
		var entry: Dictionary = row(collectible_id)
		if int(owned[collectible_id]) <= 0 or not bool(entry.get("enabled", false)):
			continue
		if collectible_id in CONTROLLED_ONLY and normalized != str(state.get("squad_controlled_role")):
			continue
		var parameters: Dictionary = entry.get("effect_parameters", {})
		var value: Variant = parameters.get(key, 0.0)
		if value is float or value is int:
			total += float(value) * float(int(owned[collectible_id]))
	if key == "attack_speed_bonus" and has_owned("C033"):
		var ingots: float = maxf(0.0, float(state.get("originium_ingots")))
		total += minf(ingots * owned_parameter("C033", "attack_speed_per_ingot"), owned_parameter("C033", "attack_speed_cap"))
	if key == "defense_bonus" and has_owned("C072") and _has_live_hound(state.get_tree()):
		total += owned_parameter("C072", "hound_defense_bonus")
	return total

## 仅存活的敌方猎犬触发；精英版本与Boss均由资源标记兵种。
static func _has_live_hound(tree: SceneTree) -> bool:
	for hound: Node in tree.get_nodes_in_group(&"hound_enemy"):
		if hound.get("is_dead") == false and not hound.is_queued_for_deletion() and hound.is_in_group(&"enemy"):
			return true
	return false

## 治疗事件先合并基础量，再统一加成一次；零治疗不是新的治疗事件。
## C029：战斗中治疗在加成之后整体乘 0.5（只乘一次）；清房治疗传 in_combat=false 不减半。
static func heal_amount(base: float, in_combat: bool = true) -> float:
	if base <= 0.0:
		return 0.0
	var amount: float = maxf(0.0, base + stat("heal_bonus"))
	if in_combat:
		amount *= owned_parameter("C029", "combat_heal_multiplier", 1.0)
	return amount

## 即时掉落为百分点加法（C003/C032 与原赏金相加），并限制概率范围。
static func drop_chance(base: float) -> float:
	return clampf(base + stat("drop_chance_bonus"), 0.0, 1.0)

## 危机门槛：本局危机等级达到 min_crisis（缺省0）才允许出现；未登记的ID视为无门槛。
static func crisis_allowed(collectible_id: String) -> bool:
	return int(row(collectible_id).get("min_crisis", 0)) <= CrisisLevel.current()

## 普通奖励排除商店与Boss专属；商店可抽通用及商店专属，热水壶仅耗尽兜底；未永久解锁或未达危机门槛的藏品不投放。
static func reward_rows(source: String = "general", chapter: int = -1) -> Array[Dictionary]:
	var actual_chapter: int = current_chapter() if chapter < 0 else chapter
	var result: Array[Dictionary] = []
	for entry: Dictionary in config().get("collectibles", []):
		if not bool(entry.get("enabled", false)) or bool(entry.get("fallback_only", false)):
			continue
		if RunMode.min_floor_of(entry) > actual_chapter or int(entry.get("min_crisis", 0)) > CrisisLevel.current():
			continue
		var pool: String = str(entry.get("acquisition_pool", "general"))
		if pool == "boss" or (pool == "shop" and source != "shop"):
			continue
		if bool(entry.get("unique", true)) and has_owned(str(entry["collectible_id"])):
			continue
		## 永久解锁：正式存档局中未解锁的藏品不进入任何奖励、商店与事件池。
		if not PermanentUnlocks.collectible_available(str(entry["collectible_id"])):
			continue
		result.append(entry)
	return result

## 稀有度权重作为测试配置，不绑定地图选项数量。
static func reward_weight(entry: Dictionary) -> float:
	var weights: Dictionary = config().get("rarity_weights", {})
	return maxf(0.0, float(entry.get("weight", weights.get(str(entry.get("rarity", "普通")), 1.0))))

## 独立清房事件将基础、难图恢复量（C001/C007/C029）合并后交给统一治疗入口。
static func clear_heal(tier: String) -> float:
	return stat("clear_heal") + (stat("hard_clear_heal") if tier in ["hard", "extreme"] else 0.0)

## 只修改地图基础货币：C028 按难度倍率相乘后只向下取整一次；C004 改由 occupation_bonus 另算。
static func base_ingots(base: int, tier: String) -> int:
	var multiplier: float = 1.0
	if has_owned("C028"):
		multiplier *= float(parameter("C028", tier + "_multiplier", 1.0))
	return maxi(0, int(floor(float(base) * multiplier + 0.000001)))

## C004：难图／高难把基础与据点源石锭合计后，按倍率另给一笔（向下取整）；全占领特殊、清房与精英击杀不计。
static func occupation_bonus(total: int, tier: String) -> int:
	if not has_owned("C004") or total <= 0:
		return 0
	return maxi(0, int(floor(float(total) * float(parameter("C004", tier + "_multiplier_bonus", 0.0)) + 0.000001)))

## 防御惩罚（正数，调用方在自身下限截断之后直接减去）：C054 全队常驻 + C027 仅非主控。
static func defense_penalty(role: String) -> float:
	var total: float = maxf(0.0, stat("defense_penalty"))
	if not has_owned("C027") or role.is_empty():
		return total
	var state: Node = _state()
	var normalized: String = str(state.call("normalize_role", role)) if state != null else role
	return total + (float(parameter("C027", "uncontrolled_defense_penalty", 0.0)) if normalized != controlled_role() else 0.0)

## C053：正常行走最终速度倍率（在原速度链之后独立相乘，不改翻滚与技能位移）；未持有为1。
static func normal_move_multiplier() -> float:
	return clampf(owned_parameter("C053", "normal_move_multiplier", 1.0), 0.05, 1.0)

## C048：敌方实体弹飞行速度倍率；子弹在首次飞行前快照一次，未持有为1。
static func hostile_projectile_speed_multiplier() -> float:
	return clampf(1.0 - owned_parameter("C048", "hostile_projectile_speed_reduction", 0.0), 0.05, 1.0)

## C049：敌人正常移动的藏品减速倍率（普通/精英分档）；Boss 与友方由调用方排除，未持有为1。
static func enemy_move_slow_multiplier(elite: bool) -> float:
	if not has_owned("C049"):
		return 1.0
	return clampf(1.0 - float(parameter("C049", "elite_move_slow" if elite else "enemy_move_slow", 0.0)), 0.05, 1.0)

## C050：近战首击对未破防敌人施加的破防等级；未持有为0。
static func melee_initial_break_levels() -> int:
	return maxi(0, int(round(owned_parameter("C050", "melee_initial_break_levels", 0.0))))

## C051：自然红门请求追加一支小队的概率；未持有为0（调用方此时不掷骰）。
static func natural_support_duplicate_chance() -> float:
	return clampf(owned_parameter("C051", "natural_support_duplicate_chance", 0.0), 0.0, 1.0)

## C052：医疗余量转交半径；未持有为0。
static func medkit_overflow_radius() -> float:
	return maxf(0.0, owned_parameter("C052", "medkit_overflow_share_radius", 0.0))

## ===== 救援、生存与复制（C058-C065）：入账、次数账本与获得时效果 =====

## 持有份数（C065 复制后可大于1）；未启用或未持有为0。
static func owned_count(collectible_id: String) -> int:
	var state: Node = _state()
	if state == null or not bool(row(collectible_id).get("enabled", false)):
		return 0
	return maxi(0, int(state.get("collectibles").get(collectible_id, 0)))

## 运行账本的可写子表；没有 GameState 时返回临时空表。
static func _ledger(key: String) -> Dictionary:
	var state: Node = _state()
	if state == null:
		return {}
	var ledger: Dictionary = state.get("collectible_run_state")
	if not ledger.get(key) is Dictionary:
		ledger[key] = {}
	return ledger[key] as Dictionary

## 本局真实获得顺序（不含热水壶与复制品），C065 只读取这里。
static func acquisition_order() -> Array:
	var state: Node = _state()
	if state == null:
		return []
	var ledger: Dictionary = state.get("collectible_run_state")
	if not ledger.get("order") is Array:
		ledger["order"] = []
	return ledger["order"] as Array

## 统一入账：唯一藏品已持有或未达本局危机门槛时改发热水壶；计数+1、登记获得顺序并结算获得时效果，最后截断容量。
## C065 复制本件之前最后获得的一件（不读上局、不复制自己）；没有可复制对象时本件无效果。返回实际入账ID。
static func grant(collectible_id: String) -> String:
	var state: Node = _state()
	if state == null or collectible_id.is_empty():
		return ""
	var actual: String = collectible_id
	if not crisis_allowed(actual) or (bool(row(actual).get("unique", true)) and int(state.get("collectibles").get(actual, 0)) > 0):
		actual = "hot_water_kettle"
	var previous: String = ""
	var order: Array = acquisition_order()
	for index: int in range(order.size() - 1, -1, -1):
		if str(order[index]) != COPY_ID:
			previous = str(order[index])
			break
	_add_copy(actual)
	if not bool(row(actual).get("fallback_only", false)):
		order.append(actual)
	if actual == COPY_ID and has_owned(COPY_ID) and not previous.is_empty():
		_add_copy(previous)
		_ledger("copy")["id"] = previous
	PermanentUnlocks.on_collectible_count(owned_total())
	state.call("apply_collectible_capacity")
	return actual

## 本局持有的真实藏品总份数（不含热水壶，复制品计入）；复写纸解锁统计用。
static func owned_total() -> int:
	var state: Node = _state()
	var total: int = 0
	if state == null:
		return total
	var owned: Dictionary = state.get("collectibles")
	for collectible_id: String in owned:
		if not bool(row(collectible_id).get("fallback_only", false)):
			total += maxi(0, int(owned[collectible_id]))
	return total

## 计数+1并结算该份的获得时效果（C061 当前生命同步增加）。
static func _add_copy(collectible_id: String) -> void:
	var owned: Dictionary = _state().get("collectibles")
	owned[collectible_id] = int(owned.get(collectible_id, 0)) + 1
	if has_owned(collectible_id):
		_apply_acquire_health(float(parameter(collectible_id, "acquire_current_hp", 0.0)))

## C061：获得时全队当前生命同步+N（不是治疗事件，不吃C006/C029），不超过新上限；
## 倒地与零血行动者不变，离场队员只改已有携带生命。
static func _apply_acquire_health(amount: float) -> void:
	var state: Node = _state()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if state == null or tree == null or amount <= 0.0:
		return
	var present: Dictionary = {}
	for node: Node in tree.get_nodes_in_group(&"player"):
		if not node.has_method("get_max_health") or not node.has_signal("hp_changed"):
			continue
		present[str(state.call("role_of", node))] = true
		if node.get("is_downed") == true or (node.has_method("is_last_stand_active") and bool(node.call("is_last_stand_active"))):
			continue
		node.set("current_hp", minf(float(node.call("get_max_health")), float(node.get("current_hp")) + amount))
		node.emit_signal("hp_changed", float(node.get("current_hp")))
	var saved_members: Dictionary = state.get("squad_member_states")
	for role_key: Variant in saved_members.keys():
		var saved: Dictionary = saved_members[role_key]
		if present.has(str(state.call("normalize_role", str(role_key)))) or bool(saved.get("downed", false)) or not saved.has("hp"):
			continue
		saved["hp"] = float(saved["hp"]) + amount

## C058：剩余全队复起次数 = 持有份数 - 已用次数；换房、重试与继续游戏都不恢复。
static func team_revive_charges() -> int:
	return maxi(0, owned_count("C058") - int(_ledger("used").get("C058", 0)))

## 消耗一次 C058；没有剩余次数时返回 false。
static func consume_team_revive() -> bool:
	if team_revive_charges() <= 0:
		return false
	var used: Dictionary = _ledger("used")
	used["C058"] = int(used.get("C058", 0)) + 1
	return true

## C059：本房仍有免死次数时消耗一次（每份每房一次，队伍共享；切人与同房重进不刷新）。
static func consume_lethal_guard(room_key: String) -> bool:
	var allowed: int = owned_count("C059") * maxi(1, int(parameter("C059", "lethal_guard_per_room", 1)))
	var rooms: Dictionary = _ledger("lethal_guard_rooms")
	var used: int = int(rooms.get(room_key, 0))
	if used >= allowed:
		return false
	rooms[room_key] = used + 1
	return true

## C060：队友救援完成后的起身生命（复活基础值，不吃治疗增益、不按份数叠加）；未持有为1。
static func rescue_revive_health() -> float:
	return maxf(1.0, owned_parameter("C060", "rescue_revive_hp", 1.0))

## 藏品详情的运行状态补充（C058 次数/损坏、C065 复制对象）；无状态为空。
static func status_text(collectible_id: String) -> String:
	if collectible_id == "C058" and owned_count("C058") > 0:
		var charges: int = team_revive_charges()
		if charges <= 0:
			return "已损坏，失去效果。"
		return "剩余%d次。" % charges if charges > 1 else ""
	if collectible_id == COPY_ID and owned_count(COPY_ID) > 0:
		var copied: String = str(_ledger("copy").get("id", ""))
		return "没有可复制的藏品。" if copied.is_empty() else "已复制：%s。" % str(row(copied).get("display_name", copied))
	return ""

## 藏品背景小字（只保留在数据里，当前不在任何界面显示）；无字段为空。
static func flavor_text(collectible_id: String) -> String:
	return str(row(collectible_id).get("flavor_text", ""))

## C026：我方爆炸半径倍率；敌方爆炸不读取。
static func explosion_radius_scale() -> float:
	return maxf(0.1, 1.0 + stat("radius_bonus"))

## C031：每名进门支援提供的占领进度（基础 1.0，降速 25% 即 0.75）。
static func capture_progress_per_support() -> float:
	return clampf(1.0 - stat("capture_speed_penalty"), 0.05, 1.0)

## C031：全占领额外三选一的选项数；未持有时为 0。
static func bonus_effect_size() -> int:
	return int(owned_parameter("C031", "effect_size", 0.0))

## C032：敌方精英生命倍率（出生时一次性应用）。
static func elite_health_multiplier() -> float:
	return maxf(0.1, 1.0 + stat("elite_health_bonus"))

## 当前场景的规则层：剧情模式为内容章节，战斗模式为所在层；奖励、商店与事件按此取值。
static func current_chapter() -> int:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var layer: int = _battle_layer_of(tree.current_scene.scene_file_path) if tree != null and tree.current_scene != null else 0
	return layer if layer > 0 else RunMode.rule_floor(content_chapter())

## 战斗模式独立层目录（scene/battle/layerN/）的层号；其余场景为0。
static func _battle_layer_of(path: String) -> int:
	for layer: int in range(1, RunMode.MAX_LAYER + 1):
		if path.contains("/battle/layer%d/" % layer):
			return layer
	return 0

## 只识别真实场景章节；前三层借用第四层目录的商店优先排除，战斗模式独立层取该层所用的内容章节，未知场景保守为0。
static func content_chapter() -> int:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.current_scene == null:
		return 0
	var path: String = tree.current_scene.scene_file_path
	var layer: int = _battle_layer_of(path)
	if layer > 0:
		return int(RunMode.LAYER_CHAPTERS.get(layer, layer))
	for chapter: int in range(1, 10):
		if path.get_file() == "chapter4_shop_floor%d.tscn" % chapter:
			return chapter
	for chapter: int in range(1, 10):
		if path.contains("/chapter%d/" % chapter) or path.get_file().begins_with("floor%d_" % chapter):
			return chapter
	return 0
