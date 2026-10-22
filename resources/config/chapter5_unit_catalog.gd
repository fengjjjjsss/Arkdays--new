## ===== 第五层兵种与固定编制目录（作用域隔离：只认 c5_ 前缀，其余委托第四层） =====
## 文档代号 P/R/S/... 只在 CODES 里映射到语义模板ID，运行时只用模板ID，不另造第二套真源。
extends RefCounted
class_name Chapter5UnitCatalog

## 设计文档代号 -> 运行时模板ID；P/R/S/B/M/G/C/H/W/L/A 直接复用第四层编制。
const CODES: Dictionary = {
"P": "weak_squad_police4", "R": "strong_squad_rhodes5", "S": "weak_phalanx_melee6", "B": "weak_phalanx_ranged6",
"M": "strong_phalanx_mixed8", "G": "weak_group_rhodes11", "C": "weak_group_car1_police6", "H": "strong_group_heli1_police4",
"W": "strong_squad_weilong2", "L": "strong_squad_arts_master1_yaoguai4", "A": "strong_group_heli1_weilong2_arts_master2",
"q": "c5_weak_squad_mortar_cover5", "Q": "c5_strong_squad_mortar_suppress5", "F": "c5_strong_phalanx_artillery8",
"D": "c5_strong_squad_hound_elite6", "E": "c5_strong_phalanx_shell_cover6", "X": "c5_strong_squad_breach5",
"U": "c5_weak_group_wasteland10", "T": "c5_strong_group_elite_car6", "V": "c5_strong_group_mech_artillery8",
"J": "c5_strong_group_elite_air8", "Z": "c5_strong_group_elite_air11", "K": "c5_strong_group_commander6"
}

## 每个复用的第四层模板在第五层的精确固定编制（不掷混编随机）。
const REUSED_ROSTERS: Dictionary = {
"weak_squad_police4": ["police_melee", "police_melee", "police_ranged", "police_ranged"],
"strong_squad_rhodes5": ["rhodes_melee", "rhodes_melee", "rhodes_defender", "rhodes_sniper", "rhodes_caster"],
"weak_group_car1_police6": ["armored_car", "police_melee", "police_melee", "police_melee", "police_ranged", "police_ranged", "police_ranged"],
"strong_group_heli1_police4": ["helicopter", "police_melee", "police_melee", "police_ranged", "police_ranged"]
}

## 第五层新增与显式占位编制；order 固定前后排（盾在前，炮在后）。
## c5_interlude_* 只由第五层插曲白名单替换自然波槽位使用，不进 CODES、自然波、反扑或堡垒卫队。
const TEMPLATES: Dictionary = {
"c5_weak_squad_mortar_cover5": {"name":"迫击炮掩护小队", "category":"weak_squad", "formation":"grid", "front":true,
	"order":["police_melee","police_melee","police_ranged","police_ranged","c5_police_mortar"]},
"c5_strong_squad_mortar_suppress5": {"name":"迫击炮压制小队", "category":"strong_squad", "formation":"grid", "front":true,
	"order":["police_melee","police_melee","police_ranged","c5_police_mortar","c5_police_mortar"]},
"c5_strong_phalanx_artillery8": {"name":"炮兵方阵", "category":"strong_phalanx", "formation":"grid", "front":true,
	"order":["police_melee","police_melee","police_melee","police_melee","police_ranged","police_ranged","c5_police_mortar","c5_police_mortar"]},
"c5_strong_squad_hound_elite6": {"name":"精英猎犬突袭队", "category":"strong_squad", "formation":"loose",
	"order":["c5_hound_elite","c5_hound_elite","c5_hound_elite","c5_hound_elite","c5_hound_elite","c5_hound_elite"]},
"c5_strong_phalanx_shell_cover6": {"name":"虫壳掩护方阵", "category":"strong_phalanx", "formation":"grid", "front":true,
	"order":["c5_shelled_elite","c5_shelled_elite","c5_shelled_elite","c5_shelled_elite","police_ranged","police_ranged"]},
"c5_strong_squad_breach5": {"name":"爆破渗透小队", "category":"strong_squad", "formation":"loose",
	"order":["c5_shelled_elite","c5_bomber_elite","c5_bomber_elite","c5_bomber_elite","c5_shelled_elite"]},
"c5_weak_group_wasteland10": {"name":"荒地清剿集团", "category":"weak_group", "formation":"grid", "front":true,
	"order":["c5_hound_elite","c5_hound_elite","c5_shelled_elite","c5_shelled_elite","c5_hound_elite","c5_bomber_elite","c5_bomber_elite","c5_hound_elite","police_ranged","police_ranged"]},
"c5_strong_group_elite_car6": {"name":"精英装甲护卫集团", "category":"strong_group", "formation":"grid", "front":true,
	"order":["police_melee","police_melee","c5_armored_car_elite","police_ranged","police_ranged","c5_police_mortar"]},
"c5_strong_group_mech_artillery8": {"name":"机械炮兵集团", "category":"strong_group", "formation":"grid", "front":true,
	"order":["police_melee","police_melee","police_melee","c5_armored_car_elite","police_ranged","police_ranged","c5_police_mortar","c5_police_mortar"]},
"c5_strong_group_elite_air8": {"name":"精英航空突击集团", "category":"strong_group", "formation":"ring",
	"order":["c5_helicopter_elite","weilong","weilong","arts_master","yaoguai","yaoguai","yaoguai","yaoguai"]},
"c5_strong_group_elite_air11": {"name":"精英航空压制集团", "category":"strong_group", "formation":"ring",
	"order":["c5_helicopter_elite","weilong","weilong","arts_master","arts_master","yaoguai","yaoguai","yaoguai","yaoguai","yaoguai","yaoguai"]},
"c5_strong_group_commander6": {"name":"指挥官护卫集团", "category":"strong_group", "formation":"grid", "front":true, "commander":true,
	"order":["rhodes_defender","c5_rhodes_defender_elite","rhodes_defender","rhodes_sniper","rhodes_caster","rhodes_sniper"]},
"c5_interlude_supply_convoy8": {"name":"精英军需车队", "category":"strong_group", "formation":"grid", "front":true, "interlude":true,
	"order":["police_melee","police_melee","police_melee","c5_armored_car_elite","police_ranged","police_ranged","police_ranged","c5_police_mortar"]},
"c5_interlude_artillery_rush8": {"name":"炮兵急射组", "category":"strong_phalanx", "formation":"grid", "front":true, "interlude":true,
	"order":["police_melee","police_melee","police_melee","police_melee","police_ranged","police_ranged","c5_police_mortar","c5_police_mortar"]},
"c5_interlude_air_escort8": {"name":"精英空中护送", "category":"strong_group", "formation":"ring", "interlude":true,
	"order":["c5_helicopter_elite","weilong","weilong","arts_master","yaoguai","yaoguai","yaoguai","yaoguai"]},
"c5_interlude_breach_column5": {"name":"爆破纵队", "category":"strong_squad", "formation":"loose", "interlude":true,
	"order":["c5_shelled_elite","c5_bomber_elite","c5_bomber_elite","c5_bomber_elite","c5_shelled_elite"]},
"c5_interlude_command_sweep6": {"name":"指挥清剿", "category":"strong_group", "formation":"grid", "front":true, "interlude":true,
	"order":["rhodes_defender","c5_rhodes_defender_elite","rhodes_defender","rhodes_sniper","rhodes_caster","rhodes_sniper"]},
"c5_support_assault": {"name":"前线突击", "category":"support", "formation":"loose", "order":["support_soldier","support_soldier","support_reunion_archer"]},
"c5_support_shield": {"name":"盾弩掩护", "category":"support", "formation":"loose", "order":["support_defender","support_reunion_archer","support_reunion_archer"]},
"c5_support_mortar": {"name":"迫击支援", "category":"support", "formation":"loose", "order":["c5_support_mortar","support_defender","support_reunion_archer"]},
"c5_support_antiair": {"name":"对空火力", "category":"support", "formation":"loose", "order":["support_sarkaz_archer","support_sarkaz_archer","support_defender"]}
}

## 第五层默认支援池（无系列触发时冻结抽一队）：模板与初值权重。
const DEFAULT_SUPPORT: Array = [["c5_support_assault", 3], ["c5_support_shield", 3], ["c5_support_mortar", 2], ["c5_support_antiair", 2]]
## 开局支援固定循环：突击、盾弩、迫击、对空。
const INITIAL_SUPPORT_CYCLE: Array[String] = ["c5_support_assault", "c5_support_shield", "c5_support_mortar", "c5_support_antiair"]
## 精英载具改用暗红识别条素材，数值仍走第四层统一精英派生。
const ELITE_FRAMES: Dictionary = {
"armored_car": "res://resources/animation/floor5/lungmen_armored_car_elite_frames.tres",
"helicopter": "res://resources/animation/floor5/lungmen_helicopter_elite_frames.tres"
}
const ELITE_WRECK: Dictionary = {"armored_car": ["car", 24.0], "helicopter": ["helicopter", 28.0]}

## 第五层全部 23 个敌方编队（文档代号顺序）。
static func hostile_template_ids() -> Array[String]:
	var result: Array[String] = []
	for code: String in CODES:
		result.append(str(CODES[code]))
	return result

## 复制定义，调用方不能改共享目录。
static func template(id: String) -> Dictionary:
	if Chapter5BossCatalog.has_template(id):
		return Chapter5BossCatalog.template(id)
	return (TEMPLATES.get(id, {}) as Dictionary).duplicate(true)

## 固定编制按 order 展开；复用的第四层模板走 REUSED_ROSTERS，其余委托第四层目录。
static func roster(id: String, seed_value: int) -> Array[String]:
	if Chapter5BossCatalog.has_template(id):
		return Chapter5BossCatalog.roster(id)
	var result: Array[String] = []
	if TEMPLATES.has(id):
		for value: Variant in (TEMPLATES[id] as Dictionary)["order"]:
			result.append(str(value))
		return result
	if REUSED_ROSTERS.has(id):
		for value: Variant in REUSED_ROSTERS[id]:
			result.append(str(value))
		return result
	return Chapter4UnitCatalog.roster(id, seed_value)

## 解析第五层演员；倍率只在这里应用一次，房间与演员初始化不再叠加。
static func actor_config(id: String) -> Chapter4ActorConfig:
	if Chapter5BossCatalog.is_boss_actor(id):
		return null
	if id in ["c5_armored_car_elite", "c5_helicopter_elite"]:
		var base_id: String = id.trim_prefix("c5_").trim_suffix("_elite")
		var elite: Chapter4ActorConfig = Chapter4UnitCatalog.actor_config(base_id + "_elite")
		elite.enemy_frames = load(str(ELITE_FRAMES[base_id])) as SpriteFrames
		elite.elite_tint = Color(1.0, 1.0, 1.0, 1.0) ## 暗红识别条已在素材内，不再整体染红。
		elite.wreck_kind = str(ELITE_WRECK[base_id][0])
		elite.wreck_hp = float(ELITE_WRECK[base_id][1])
		return elite
	if id == "c5_rhodes_defender_elite":
		var commander: Chapter4ActorConfig = Chapter4UnitCatalog.actor_config("rhodes_defender_elite")
		commander.display_name = "罗德岛重装 · 指挥官"
		var drops: Chapter4ActorConfig = load(EnemyPaths.config_path("chapter4_rhodes_elite_placeholder")) as Chapter4ActorConfig
		commander.pickup_drop_chance = drops.pickup_drop_chance
		commander.pickup_drop_configs = drops.pickup_drop_configs.duplicate()
		commander.pickup_drop_weights = drops.pickup_drop_weights.duplicate()
		return commander
	if id == "c5_support_mortar":
		return load("res://resources/config/chapter5_support_mortar.tres") as Chapter4ActorConfig
	if id.begins_with("c5_"):
		return load(EnemyPaths.config_path("chapter5_" + id.trim_prefix("c5_"))) as Chapter4ActorConfig
	return Chapter4UnitCatalog.actor_config(id)

## 按权重冻结抽一队默认支援；扩编名册（C045）每队加同名基础成员。
static func roll_default_support(rng: RandomNumberGenerator, extra: int) -> Dictionary:
	var total: int = 0
	for entry: Array in DEFAULT_SUPPORT:
		total += int(entry[1])
	var pick: int = rng.randi_range(0, total - 1)
	var template_id: String = str(DEFAULT_SUPPORT[0][0])
	for entry: Array in DEFAULT_SUPPORT:
		pick -= int(entry[1])
		if pick < 0:
			template_id = str(entry[0])
			break
	return support_squad(template_id, extra)

## 一支默认支援的完整快照；C045 扩编追加该编制的第一名基础成员。
static func support_squad(template_id: String, extra: int) -> Dictionary:
	var members: Array = roster(template_id, 0)
	for index: int in range(maxi(extra, 0)):
		members.append(members[0])
	return {"template": template_id, "roster": members}


## 六个完整Boss集团；旧23种代号池保持原样。
static func boss_template_ids() -> Array[String]:
	return Chapter5BossCatalog.template_ids()

## 包含普通与Boss集团的完整敌方目录，供验证与显式投放使用。
static func all_hostile_template_ids() -> Array[String]:
	var result: Array[String] = hostile_template_ids()
	result.append_array(boss_template_ids())
	return result
