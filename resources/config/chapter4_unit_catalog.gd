## ===== Seeded chapter-four unit catalog =====
extends RefCounted
class_name Chapter4UnitCatalog

const TEMPLATES: Dictionary = {
"weak_squad_rhodes3": {"name":"罗德岛三人混编", "category":"weak_squad", "formation":"loose", "mix":"rhodes", "count":3},
"weak_squad_police4": {"name":"警员四人混编", "category":"weak_squad", "formation":"loose", "mix":"police", "count":4},
"weak_squad_yaoguai5": {"name":"妖怪五机", "category":"weak_squad", "formation":"loose", "fixed":{"yaoguai":5}},
"strong_squad_rhodes5": {"name":"罗德岛五人混编", "category":"strong_squad", "formation":"loose", "mix":"rhodes", "count":5, "guaranteed_ranged":true},
"strong_squad_police4_yaoguai2": {"name":"警员四人及妖怪二机", "category":"strong_squad", "formation":"loose", "mix":"police", "count":4, "fixed":{"yaoguai":2}},
"strong_squad_weilong1_yaoguai6": {"name":"威龙及妖怪护卫", "category":"strong_squad", "formation":"ring", "fixed":{"weilong":1,"yaoguai":6}},
"strong_squad_weilong2": {"name":"双威龙", "category":"strong_squad", "formation":"loose", "fixed":{"weilong":2}},
"weak_phalanx_melee6": {"name":"近战警员六人方阵", "category":"weak_phalanx", "formation":"grid", "fixed":{"police_melee":6}},
"weak_phalanx_ranged6": {"name":"远程警员六人方阵", "category":"weak_phalanx", "formation":"grid", "fixed":{"police_ranged":6}},
"strong_phalanx_melee9": {"name":"近战警员九人方阵", "category":"strong_phalanx", "formation":"grid", "fixed":{"police_melee":9}},
"strong_phalanx_ranged9": {"name":"远程警员九人方阵", "category":"strong_phalanx", "formation":"grid", "fixed":{"police_ranged":9}},
"strong_phalanx_mixed8": {"name":"警员八人混编方阵", "category":"strong_phalanx", "formation":"grid", "fixed":{"police_melee":4,"police_ranged":4}},
"strong_phalanx_drone16": {"name":"四威龙十二妖怪圆阵", "category":"strong_phalanx", "formation":"ring", "fixed":{"weilong":4,"yaoguai":12}},
"weak_group_car1_police6": {"name":"装甲车及六警员", "category":"weak_group", "formation":"grid", "fixed":{"armored_car":1}, "mix":"police", "count":6},
"weak_group_rhodes11": {"name":"罗德岛十一人群", "category":"weak_group", "formation":"grid", "fixed":{"rhodes_sniper":2,"rhodes_caster":2,"rhodes_defender":4,"rhodes_melee":2,"rhodes_elite":1}},
"strong_group_car2": {"name":"双装甲车", "category":"strong_group", "formation":"grid", "fixed":{"armored_car":2}},
"strong_group_heli1_police4": {"name":"直升机及四警员", "category":"strong_group", "formation":"grid", "fixed":{"helicopter":1}, "mix":"police", "count":4},
"strong_group_heli1_yaoguai10": {"name":"直升机及十妖怪", "category":"strong_group", "formation":"ring", "fixed":{"helicopter":1,"yaoguai":10}},
"strong_squad_arts_master1_yaoguai4": {"name":"法术大师及妖怪护卫", "category":"strong_squad", "formation":"ring", "fixed":{"arts_master":1,"yaoguai":4}},
"strong_phalanx_arts_master4_yaoguai8": {"name":"四法术大师八妖怪圆阵", "category":"strong_phalanx", "formation":"ring", "fixed":{"arts_master":4,"yaoguai":8}},
"strong_phalanx_arts_master2_yaoguai8": {"name":"双法术大师八妖怪圆阵", "category":"strong_phalanx", "formation":"ring", "fixed":{"arts_master":2,"yaoguai":8}},
"strong_group_heli1_weilong2_arts_master2": {"name":"直升机威龙法术大师集团", "category":"strong_group", "formation":"grid", "fixed":{"helicopter":1,"weilong":2,"arts_master":2}},
"strong_group_supply_convoy": {"name":"军警军需车队", "category":"strong_group", "formation":"grid", "fixed":{"armored_car":2,"police_melee":4,"police_ranged":4}, "order":["police_melee","police_melee","police_melee","police_melee","armored_car","police_ranged","police_ranged","armored_car","police_ranged","police_ranged"], "front":true, "interlude":true},
"strong_phalanx_crossfire12": {"name":"交叉火力方阵", "category":"strong_phalanx", "formation":"grid", "fixed":{"police_melee":6,"police_ranged":6}, "order":["police_melee","police_melee","police_melee","police_melee","police_melee","police_ranged","police_ranged","police_melee","police_ranged","police_ranged","police_ranged","police_ranged"], "front":true, "attack_schedule":"crossfire", "interlude":true},
"strong_group_rhodes_elite12": {"name":"罗德岛精英清剿集团", "category":"strong_group", "formation":"grid", "fixed":{"rhodes_elite":2,"rhodes_defender":4,"rhodes_melee":2,"rhodes_sniper":2,"rhodes_caster":2}, "order":["rhodes_defender","rhodes_defender","rhodes_defender","rhodes_defender","rhodes_melee","rhodes_elite","rhodes_elite","rhodes_melee","rhodes_sniper","rhodes_caster","rhodes_caster","rhodes_sniper"], "front":true, "interlude":true},
"strong_squad_weilong3_yaoguai8": {"name":"威龙突击群", "category":"strong_squad", "formation":"ring", "fixed":{"weilong":3,"yaoguai":8}, "order":["weilong","weilong","weilong","yaoguai","yaoguai","yaoguai","yaoguai","yaoguai","yaoguai","yaoguai","yaoguai"], "attack_schedule":"stagger", "interlude":true}
}

## List all twenty-six hostile formations (the last four are P4 interlude overrides); support is a separate batch.
static func template_ids() -> Array[String]:
	var result: Array[String] = []
	for key: String in TEMPLATES:
		result.append(key)
	return result

## Copy definitions so callers cannot mutate the shared catalog.
static func template(id: String) -> Dictionary:
	if id.begins_with("c5_") or id.begins_with("l3_"):
		return Chapter5UnitCatalog.template(id) ## 第五层目录作用域：c5_ 与战斗模式第三层 l3_ 前缀，第四层ID原样不变。
	if id == "support_placeholder":
		return {"name":"整合运动临时增援", "category":"support", "formation":"loose", "fixed":{"support_placeholder":3}}
	if id in ["support_compatriots", "support_usurp", "support_reunion"]:
		return {"name":"角色增援", "category":"support", "formation":"loose"}
	return TEMPLATES.get(id, {}).duplicate(true)

## Resolve mixed compositions reproducibly, guaranteeing strong Rhodes ranged coverage.
## 带 order 的固定编制按显式槽位顺序展开（前后排不依赖字典迭代碰巧排序），不掷混编随机。
static func roster(id: String, seed_value: int) -> Array[String]:
	if id.begins_with("c5_") or id.begins_with("l3_"):
		return Chapter5UnitCatalog.roster(id, seed_value)
	var data: Dictionary = template(id)
	var result: Array[String] = []
	if data.has("order"):
		for value: Variant in data["order"]:
			result.append(str(value))
		return result
	var fixed: Dictionary = data.get("fixed", {})
	for key: String in fixed:
		for index: int in range(int(fixed[key])):
			result.append(key)
	var random: RandomNumberGenerator = RandomNumberGenerator.new()
	random.seed = seed_value
	var pool: Array[String] = ["rhodes_melee","rhodes_defender","rhodes_sniper","rhodes_caster"]
	if data.get("mix","") == "police":
		pool.assign(["police_melee","police_ranged"])
	for index: int in range(int(data.get("count",0))):
		if index == 0 and bool(data.get("guaranteed_ranged",false)):
			result.append("rhodes_sniper" if random.randi_range(0,1) == 0 else "rhodes_caster")
		else:
			result.append(pool[random.randi_range(0,pool.size()-1)])
	if int(data.get("count",0)) >= 2:
		var start: int = result.size() - int(data.get("count",0))
		if data.get("mix","") == "police":
			result[start] = "police_melee"
			result[start + 1] = "police_ranged"
		elif data.get("mix","") == "rhodes":
			var distinct: bool = false
			for index: int in range(start + 1,result.size()):
				if result[index] != result[start]:
					distinct = true
			if not distinct:
				result[start + 1] = "rhodes_melee" if result[start] != "rhodes_melee" else "rhodes_defender"
	return result

## Config paths contain resource keys, never enemy scene paths.
static func actor_config(id: String) -> Chapter4ActorConfig:
	if id.begins_with("c5_") or id.begins_with("l3_"):
		return Chapter5UnitCatalog.actor_config(id)
	if id == "arts_master":
		return load(EnemyPaths.config_path("enemy_drone_arts_master")) as Chapter4ActorConfig
	if id == "support_reunion_archer":
		id = "support_reunion_mortar" ## 整合运动弩手已全部换成炮兵；旧存档冻结的名册按新兵种生成。
	if id.begins_with("support_") and id != "support_placeholder":
		return load("res://resources/config/%s.tres" % id) as Chapter4ActorConfig
	if id == "rhodes_elite" or id == "rhodes_elite_placeholder" or id.ends_with("_elite"):
		var base_id: String = "rhodes_melee" if id in ["rhodes_elite", "rhodes_elite_placeholder"] else id.trim_suffix("_elite")
		var elite: Chapter4ActorConfig = actor_config(base_id).duplicate() as Chapter4ActorConfig
		elite.is_elite = true
		elite.display_name += " · 精英"
		elite.elite_hp_multiplier = 1.25
		elite.elite_damage_multiplier = 1.0
		## 攻击与炮伤乘精英倍率后向上取到0.5倍数，零伤害仍为零。
		elite.attack_damage = ceilf(elite.attack_damage * 1.2 * 2.0) / 2.0
		elite.shell_damage = ceilf(elite.shell_damage * 1.2 * 2.0) / 2.0
		elite.move_speed *= 1.05
		elite.defense += 0.5
		elite.elite_scale = 1.1
		elite.elite_tint = Color(1.25, 0.65, 0.6, 1.0)
		if id in ["rhodes_elite", "rhodes_elite_placeholder"]:
			var drops: Chapter4ActorConfig = load(EnemyPaths.config_path("chapter4_rhodes_elite_placeholder")) as Chapter4ActorConfig
			elite.pickup_drop_chance = drops.pickup_drop_chance
			elite.pickup_drop_configs = drops.pickup_drop_configs.duplicate()
			elite.pickup_drop_weights = drops.pickup_drop_weights.duplicate()
		return elite
	return load(EnemyPaths.config_path("chapter4_%s" % id)) as Chapter4ActorConfig