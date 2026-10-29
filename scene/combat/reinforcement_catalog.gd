## ===== 配置化支援轮次：独立角色抽签、编队与第四章掉落资格 =====
extends RefCounted
class_name ReinforcementCatalog
const CONFIG_PATH: String = "res://resources/config/reinforcements.json"
static var _config: Dictionary = {}

## 按需读取唯一兵种和升级编队配置。
static func config() -> Dictionary:
	if _config.is_empty():
		_config = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH)) as Dictionary
	return _config

## 动态访问autoload，避免敌人掉落脚本预载形成编译环。
static func state() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("GameState") if tree != null else null

## 援军可能出场的全部演员ID：默认队、各系列各级成员与扩编基础兵（换房黑屏预载用）。
static func actor_ids() -> Array[String]:
	var result: Array[String] = []
	var default: Dictionary = config().get("default", {}) as Dictionary
	for id: Variant in default.get("members", []) as Array:
		result.append(str(id))
	result.append(str(default.get("base_actor", "")))
	for series: Dictionary in config().get("series", []):
		for tier: Variant in series.get("tiers", []) as Array:
			for id: Variant in tier as Array:
				result.append(str(id))
		result.append(str(series.get("base_actor", "")))
	return result

## 仅第四章起的真实战斗房投放；旧章节商店复用第四章路径时仍排除。
static func available_in(room: Node) -> bool:
	if room == null or room.get("reward_room") == true:
		return false
	var path: String = room.scene_file_path.get_file().get_basename()
	if path.contains("shop"):
		return false
	for chapter: int in range(int(config().get("minimum_chapter", 4)), 20):
		if path.begins_with("chapter%d_" % chapter):
			return true
	return false

## 章节新增道具的资格清单；实际掉落由各兵种tres小池决定，不全局追加。
static func extra_drop_paths(room: Node) -> Array:
	return config().get("drop_paths", []).duplicate() if available_in(room) else []

## 同轮对每支已解锁队伍独立掷骰；触发的系列只取一支替换默认小队（多支同时触发时随机取一支），不叠加出队。
## default_picker：第五层传入自己的默认编制抽签（参数为扩编人数），只替换兜底分支；第四层不传，行为不变。
static func roll_round(rng: RandomNumberGenerator, default_picker: Callable = Callable()) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var gs: Node = state()
	if gs == null:
		return result
	var extra: int = maxi(0, int(gs.call("collectible_stat", "support_squad_extra_members")))
	var rally: int = rally_extra_members()
	var hits: Array[Dictionary] = []
	for series: Dictionary in config().get("series", []):
		var level: int = clampi(int(gs.call("get_effect_level", str(series["role"]), str(series["effect"]))), 0, 3)
		if level <= 0:
			continue
		var chance: float = clampf(float(gs.call("get_effect_stat", str(series["role"]), "support_proc_chance")), 0.0, 1.0)
		if rng.randf() >= chance:
			continue
		var roster: Array = []
		for tier: int in range(level):
			roster.append_array(series["tiers"][tier])
		var squad_extra: int = extra + (rally if is_reunion_template(str(series["template"])) else 0)
		for index: int in range(squad_extra):
			roster.append(str(series["base_actor"]))
		hits.append({"template":str(series["template"]), "roster":roster})
	if not hits.is_empty():
		result.append(hits[rng.randi_range(0, hits.size() - 1)])
	if result.is_empty() and default_picker.is_valid():
		result.append(default_picker.call(extra + rally) as Dictionary)
	elif result.is_empty():
		var default: Dictionary = config()["default"]
		var roster: Array = default["members"].duplicate()
		for index: int in range(extra + rally):
			roster.append(str(default["base_actor"]))
		result.append({"template":str(default["template"]), "roster":roster})
	return result


## 感召I/II：整合运动支援小队（默认队与余烬行军队）额外基础兵人数；II 替换 I，不累计。
static func rally_extra_members() -> int:
	var gs: Node = state()
	if gs == null:
		return 0
	return maxi(0, int(round(float(gs.call("get_role_series_stat", "skull", "rally", "rally_extra_members")))))


## 整合运动支援小队：第四层默认队、余烬行军队与第五层默认编制；萨卡兹同胞与夺冕队不算。
static func is_reunion_template(template_id: String) -> bool:
	if template_id.begins_with("c5_support_"):
		return true
	if template_id == str((config().get("default", {}) as Dictionary).get("template", "")):
		return true
	for series: Dictionary in config().get("series", []):
		if str(series["effect"]) == "sk_reunion" and str(series["template"]) == template_id:
			return true
	return false


## 奇兵：夺冕队成员实际入场时获得的隐匿秒数；其他队伍为 0。
static func entry_stealth_seconds(template_id: String) -> float:
	var gs: Node = state()
	if gs == null:
		return 0.0
	for series: Dictionary in config().get("series", []):
		if str(series["effect"]) == "ks_usurp" and str(series["template"]) == template_id:
			return float(gs.call("get_role_series_stat", "kingslayer", "raiders", "squad_stealth_seconds"))
	return 0.0


## 佣兵与感召II：单名我方支援成员的生命上限加值与移速加成比例 {hp, speed}。
## 佣兵按当前钱包源石锭（不含银行）实时计算并封顶；感召II按小队阵营；两者分别结算后相加。
static func member_bonus(template_id: String, actor_id: String) -> Dictionary:
	var hp: float = 0.0
	var speed: float = 0.0
	var gs: Node = state()
	if gs == null:
		return {"hp": hp, "speed": speed}
	if actor_id.begins_with("support_sarkaz_"):
		var ingots: float = maxf(0.0, float(gs.get("originium_ingots")))
		hp += minf(ingots * float(gs.call("get_role_series_stat", "w", "mercenary", "mercenary_hp_per_ingot")), float(gs.call("get_role_series_stat", "w", "mercenary", "mercenary_hp_cap")))
		speed += minf(ingots * float(gs.call("get_role_series_stat", "w", "mercenary", "mercenary_speed_per_ingot")), float(gs.call("get_role_series_stat", "w", "mercenary", "mercenary_speed_cap")))
	if is_reunion_template(template_id):
		hp += float(gs.call("get_role_series_stat", "skull", "rally", "rally_hp_bonus"))
		speed += float(gs.call("get_role_series_stat", "skull", "rally", "rally_speed_bonus"))
	return {"hp": hp, "speed": speed}


## C057：信标整轮只追加一次基础兵，沿用首支小队兵种；不额外掷骰、不影响自然援军。
static func enhance_beacon_round(squads: Array[Dictionary]) -> void:
	var extra: int = maxi(0, int(CollectibleCatalog.owned_parameter("C057", "beacon_extra_members")))
	if extra == 0 or squads.is_empty():
		return
	var squad: Dictionary = squads[0]
	var roster: Array = (squad["roster"] as Array).duplicate()
	if roster.is_empty():
		return
	var actor: String = str(roster[0])
	for series: Dictionary in config().get("series", []):
		if str(series["template"]) == str(squad["template"]):
			actor = str(series["base_actor"])
	for index: int in range(extra):
		roster.append(actor)
	squad["roster"] = roster


## 信标与状态强化同档进入W大奖；电池保持普通掉落，前三章仍用原六项。
static func extra_jackpot_paths(room: Node) -> Array:
	return config().get("jackpot_drop_paths", []).duplicate() if available_in(room) else []
