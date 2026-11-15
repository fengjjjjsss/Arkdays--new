## ===== 第五层兵种与固定编制目录（作用域隔离：c5_ 与战斗模式 l3_ 前缀，其余委托第四层） =====
## 文档代号 P/R/S/... 只在 CODES 里映射到语义模板ID，运行时只用模板ID，不另造第二套真源。
extends RefCounted
class_name Chapter5UnitCatalog

## 设计文档代号 -> 运行时模板ID；P/R/M/G/C/H/W/L/A 直接复用第四层编制。
## 模板ID保持稳定，名称末尾数字是历史人数，实际人数以 order / REUSED_ROSTERS 为准。
const CODES: Dictionary = {
"P": "weak_squad_police4", "R": "strong_squad_rhodes5",
"M": "strong_phalanx_mixed8", "G": "weak_group_rhodes11", "C": "weak_group_car1_police6", "H": "strong_group_heli1_police4",
"W": "strong_squad_weilong2", "L": "strong_squad_arts_master1_yaoguai4", "A": "strong_group_heli1_weilong2_arts_master2",
"q": "c5_weak_squad_mortar_cover5", "Q": "c5_strong_squad_mortar_suppress5",
"D": "c5_strong_squad_hound_elite6", "E": "c5_strong_phalanx_shell_cover6", "X": "c5_strong_squad_breach5",
"T": "c5_strong_group_elite_car6", "V": "c5_strong_group_mech_artillery8",
"J": "c5_strong_group_elite_air8", "Z": "c5_strong_group_elite_air11", "K": "c5_strong_group_commander6",
"Y": "c5_strong_squad_rhodes_specialists5",
"p": "c5_strong_squad_rhodes_repulsor5",
"h": "c5_strong_squad_rhodes_grapple5",
"m": "c5_strong_squad_rhodes_grapple_melee5",
"d": "c5_strong_squad_rhodes_repulsor_defender5"
}

## 每个复用的第四层模板在第五层的精确固定编制（不掷混编随机）；G 在第五层只带2名重装。
const REUSED_ROSTERS: Dictionary = {
"weak_squad_police4": ["police_melee", "police_melee", "police_ranged", "police_ranged"],
"strong_squad_rhodes5": ["rhodes_melee", "rhodes_melee", "rhodes_defender", "rhodes_sniper", "rhodes_caster"],
"weak_group_car1_police6": ["armored_car", "police_melee", "police_melee", "police_melee", "police_ranged", "police_ranged", "police_ranged"],
"weak_group_rhodes11": ["rhodes_defender", "rhodes_defender", "rhodes_melee", "rhodes_melee", "rhodes_sniper", "rhodes_sniper", "rhodes_caster", "rhodes_caster", "rhodes_elite"],
"strong_group_heli1_police4": ["helicopter", "police_melee", "police_melee", "police_ranged", "police_ranged"]
}

## 第五层新增与显式占位编制；order 固定前后排（盾在前，炮在后）。
## c5_interlude_* 只由第五层插曲白名单替换自然波槽位使用，不进 CODES、自然波、反扑或堡垒卫队。
## doctor=true 只属博士部署名册（执旗手队）；ally=true 是关底百夫长驰援的我方编制，均不进任何敌方或默认支援池。
const TEMPLATES: Dictionary = {
"c5_strong_squad_rhodes_specialists5": {"name":"罗德岛特种小队", "category":"strong_squad", "formation":"loose",
	"order":["c5_rhodes_specialist_i","c5_rhodes_specialist_ii","rhodes_defender","rhodes_sniper","rhodes_caster"]},
"c5_strong_squad_rhodes_repulsor5": {"name":"罗德岛冲击炮小队", "category":"strong_squad", "formation":"loose",
	"order":["c5_rhodes_specialist_i", "c5_rhodes_specialist_i", "c5_rhodes_specialist_i", "c5_rhodes_specialist_i", "c5_rhodes_specialist_i"]},
"c5_strong_squad_rhodes_grapple5": {"name":"罗德岛钩索小队", "category":"strong_squad", "formation":"loose",
	"order":["c5_rhodes_specialist_ii", "c5_rhodes_specialist_ii", "c5_rhodes_specialist_ii", "c5_rhodes_specialist_ii", "c5_rhodes_specialist_ii"]},
"c5_strong_squad_rhodes_grapple_melee5": {"name":"罗德岛钩索近战小队", "category":"strong_squad", "formation":"loose", "front":true,
	"order":["rhodes_melee", "rhodes_melee", "rhodes_melee", "c5_rhodes_specialist_ii", "c5_rhodes_specialist_ii"]},
"c5_strong_squad_rhodes_repulsor_defender5": {"name":"罗德岛冲击炮重装小队", "category":"strong_squad", "formation":"loose", "front":true,
	"order":["rhodes_defender", "rhodes_defender", "rhodes_defender", "c5_rhodes_specialist_i", "c5_rhodes_specialist_i"]},
"c5_weak_squad_mortar_cover5": {"name":"迫击炮掩护小队", "category":"weak_squad", "formation":"grid", "front":true,
	"order":["police_melee","police_melee","c5_police_mortar","c5_police_mortar"]},
"c5_strong_squad_mortar_suppress5": {"name":"迫击炮压制小队", "category":"strong_squad", "formation":"grid", "front":true,
	"order":["c5_police_mortar","c5_police_mortar","c5_police_mortar","c5_police_mortar"]},
"c5_strong_squad_hound_elite6": {"name":"精英猎犬突袭队", "category":"strong_squad", "formation":"loose",
	"order":["c5_hound_elite","c5_hound_elite","c5_hound_elite","c5_hound_elite","c5_hound_elite","c5_hound_elite"]},
"c5_strong_phalanx_shell_cover6": {"name":"虫壳掩护方阵", "category":"strong_phalanx", "formation":"grid", "front":true,
	"order":["c5_shelled_elite","c5_shelled_elite","c5_shelled_elite","c5_shelled_elite","police_ranged","police_ranged"]},
"c5_strong_squad_breach5": {"name":"爆破渗透小队", "category":"strong_squad", "formation":"loose",
	"order":["c5_shelled_elite","c5_bomber_elite","c5_bomber_elite","c5_bomber_elite","c5_shelled_elite"]},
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
	"order":["police_melee","police_melee","police_ranged","police_ranged","c5_police_mortar","c5_police_mortar"]},
"c5_interlude_air_escort8": {"name":"精英空中护送", "category":"strong_group", "formation":"ring", "interlude":true,
	"order":["c5_helicopter_elite","weilong","weilong","arts_master","yaoguai","yaoguai","yaoguai","yaoguai"]},
"c5_interlude_breach_column5": {"name":"爆破纵队", "category":"strong_squad", "formation":"loose", "interlude":true,
	"order":["c5_shelled_elite","c5_bomber_elite","c5_bomber_elite","c5_bomber_elite","c5_shelled_elite"]},
"c5_interlude_command_sweep6": {"name":"指挥清剿", "category":"strong_group", "formation":"grid", "front":true, "interlude":true,
	"order":["rhodes_defender","c5_rhodes_defender_elite","rhodes_defender","rhodes_sniper","rhodes_caster","rhodes_sniper"]},
## 米莎夺取的额外小队，首位是队长；由 MishaSeize 直接派出，不替换波次槽，也不走路线网络。
"c5_interlude_misha_seize8": {"name":"米莎夺取小队", "category":"strong_squad", "formation":"loose", "interlude":true,
	"order":["rhodes_elite","rhodes_melee","rhodes_melee","rhodes_defender","rhodes_defender","rhodes_sniper","rhodes_sniper","rhodes_caster"]},
## 旧四种我方编制：第五层已无开场支援，只保留给测试按ID生成；自然援军与第四层同一套（默认三名小兵）。
"c5_support_assault": {"name":"前线突击", "category":"support", "formation":"loose", "order":["support_soldier","support_soldier","support_reunion_mortar"]},
"c5_support_shield": {"name":"盾炮掩护", "category":"support", "formation":"loose", "order":["support_defender","support_reunion_mortar","support_reunion_mortar"]},
"c5_support_mortar": {"name":"迫击支援", "category":"support", "formation":"loose", "order":["c5_support_mortar","support_defender","support_reunion_mortar"]},
"c5_support_antiair": {"name":"对空火力", "category":"support", "formation":"loose", "order":["support_sarkaz_archer","support_sarkaz_archer","support_defender"]},
"c5_doctor_flag3": {"name":"执旗手队", "category":"weak_squad", "formation":"loose", "doctor":true,
	"order":["c5_flag_bearer","rhodes_melee","rhodes_melee"]},
"c5_centurion_ally13": {"name":"百夫长驰援", "category":"support", "formation":"loose", "ally":true,
	"order":["support_sarkaz_centurion","support_sarkaz_greatsword","support_sarkaz_greatsword","support_sarkaz_greatsword","support_sarkaz_greatsword","support_sarkaz_archer","support_sarkaz_archer","support_sarkaz_caster","support_sarkaz_caster"]},
## 战斗模式第三层：罗德岛预备干员、无人机与地面小车。
"l3_squad_guard_cart3": {"name":"近卫小车小队", "category":"weak_squad", "formation":"loose",
	"order":["l3_guard_cart","l3_guard_cart","l3_guard_cart"]},
"l3_squad_medic_cart3": {"name":"治疗小车小队", "category":"weak_squad", "formation":"loose",
	"order":["l3_medic_cart","l3_medic_cart","l3_medic_cart"]},
"l3_squad_bomb_cart2": {"name":"自爆小车小队", "category":"strong_squad", "formation":"loose",
	"order":["l3_bomb_cart","l3_bomb_cart"]},
"l3_squad_mixed_cart4": {"name":"近卫治疗小车小队", "category":"strong_squad", "formation":"grid", "front":true,
	"order":["l3_guard_cart","l3_guard_cart","l3_medic_cart","l3_medic_cart"]},
"l3_squad_rhodes3": {"name":"罗德岛三人小队", "category":"weak_squad", "formation":"loose",
	"order":["rhodes_melee","rhodes_melee","rhodes_sniper"]},
"l3_squad_rhodes4": {"name":"罗德岛四人混编", "category":"strong_squad", "formation":"loose",
	"order":["rhodes_melee","rhodes_defender","rhodes_sniper","rhodes_caster"]},
"l3_squad_yaoguai4": {"name":"妖怪四机", "category":"weak_squad", "formation":"loose",
	"order":["yaoguai","yaoguai","yaoguai","yaoguai"]},
"l3_squad_baoling3": {"name":"暴鸰三机", "category":"strong_squad", "formation":"loose",
	"order":["baoling","baoling","baoling"]},
"l3_phalanx_melee5": {"name":"罗德岛近战五人方阵", "category":"weak_phalanx", "formation":"grid",
	"order":["rhodes_melee","rhodes_melee","rhodes_melee","rhodes_melee","rhodes_melee"]},
"l3_phalanx_sniper5": {"name":"罗德岛狙击五人方阵", "category":"weak_phalanx", "formation":"grid",
	"order":["rhodes_sniper","rhodes_sniper","rhodes_sniper","rhodes_sniper","rhodes_sniper"]},
"l3_phalanx_guard6": {"name":"重装术师六人方阵", "category":"strong_phalanx", "formation":"grid", "front":true,
	"order":["rhodes_defender","rhodes_defender","rhodes_defender","rhodes_caster","rhodes_caster","rhodes_caster"]},
"l3_phalanx_mixed6": {"name":"罗德岛六人混编方阵", "category":"strong_phalanx", "formation":"grid",
	"order":["rhodes_melee","rhodes_melee","rhodes_melee","rhodes_sniper","rhodes_sniper","rhodes_sniper"]},
"l3_phalanx_drone8": {"name":"威龙妖怪圆阵", "category":"strong_phalanx", "formation":"ring",
	"order":["weilong","weilong","yaoguai","yaoguai","yaoguai","yaoguai","yaoguai","yaoguai"]},
"l3_group_rhodes9": {"name":"罗德岛九人集群", "category":"weak_group", "formation":"grid",
	"order":["rhodes_elite","rhodes_defender","rhodes_defender","rhodes_melee","rhodes_melee","rhodes_sniper","rhodes_sniper","rhodes_caster","rhodes_caster"]},
## 第三层插曲：只由第三层白名单替换自然波槽位（六人混编、九人集群、威龙圆阵），不进自然波与反扑。
"l3_interlude_crossfire8": {"name":"交叉火力方阵", "category":"strong_phalanx", "formation":"grid", "front":true, "interlude":true,
	"order":["rhodes_melee","rhodes_melee","rhodes_melee","rhodes_melee","rhodes_sniper","rhodes_sniper","rhodes_sniper","rhodes_sniper"]},
"l3_interlude_rhodes_elite10": {"name":"罗德岛精英清剿集团", "category":"strong_group", "formation":"grid", "front":true, "interlude":true,
	"order":["rhodes_defender","rhodes_defender","rhodes_melee","rhodes_elite","rhodes_elite","rhodes_melee","rhodes_sniper","rhodes_caster","rhodes_caster","rhodes_sniper"]},
"l3_interlude_weilong_assault9": {"name":"威龙突击群", "category":"strong_phalanx", "formation":"ring", "interlude":true,
	"order":["weilong","weilong","weilong","yaoguai","yaoguai","yaoguai","yaoguai","yaoguai","yaoguai"]}
}

## 精英载具改用暗红识别条素材，数值仍走第四层统一精英派生。
const ELITE_FRAMES: Dictionary = {
"armored_car": "res://resources/animation/floor5/lungmen_armored_car_elite_frames.tres",
"helicopter": "res://resources/animation/floor5/lungmen_helicopter_elite_frames.tres"
}
const ELITE_WRECK: Dictionary = {
"armored_car": ["car", 24.0, "res://resources/texture/floor5/props/wreck_elite_car.png"],
"helicopter": ["helicopter", 28.0, "res://resources/texture/floor5/props/wreck_elite_helicopter.png"]
}

## 第五层全部 20 个敌方编队（文档代号顺序）。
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
		elite.wreck_art = load(str(ELITE_WRECK[base_id][2])) as Texture2D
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
	if id.begins_with("l3_"):
		return load(EnemyPaths.config_path(id)) as Chapter4ActorConfig
	return Chapter4UnitCatalog.actor_config(id)

## 六个完整Boss集团；普通代号池另见 CODES。
static func boss_template_ids() -> Array[String]:
	return Chapter5BossCatalog.template_ids()

## 包含普通与Boss集团的完整敌方目录，供验证与显式投放使用。
static func all_hostile_template_ids() -> Array[String]:
	var result: Array[String] = hostile_template_ids()
	result.append_array(boss_template_ids())
	return result
