## ===== 第五层完整Boss集团：固定成员与真实Boss场景目录 =====
extends RefCounted
class_name Chapter5BossCatalog

const GROUPS: Dictionary = {
"c5_boss_chen_group": {"name":"陈集团", "boss":"enemy_chen", "guards":[["police_melee",4],["police_ranged",4],["c5_police_mortar",2]]},
"c5_boss_hoshiguma_group": {"name":"星熊集团", "boss":"enemy_hoshiguma", "guards":[["armored_car",2],["rhodes_defender_elite",4]]},
"c5_boss_exusiai_group": {"name":"能天使集团", "boss":"enemy_exusiai", "guards":[["rhodes_sniper_elite",4],["rhodes_melee",4]]},
"c5_boss_texas_group": {"name":"德克萨斯集团", "boss":"enemy_texas", "guards":[["rhodes_melee",4],["rhodes_melee_elite",4],["c5_hound_elite",4]]},
"c5_boss_eyjafjalla_group": {"name":"艾雅法拉集团", "boss":"enemy_eyjafjalla", "guards":[["rhodes_caster_elite",4],["arts_master",4]]},
"c5_boss_angelina_group": {"name":"安洁莉娜集团", "boss":"enemy_angelina", "guards":[["weilong",2],["yaoguai",8]]}
}
## 战斗模式第三层：Boss空降时只有本人，不带护卫；不计入第五层的六个集团模板。
const SOLO_GROUPS: Dictionary = {
"l3_boss_exusiai_solo": {"name":"能天使", "boss":"enemy_exusiai", "guards":[]},
"l3_boss_texas_solo": {"name":"德克萨斯", "boss":"enemy_texas", "guards":[]},
"l3_boss_eyjafjalla_solo": {"name":"艾雅法拉", "boss":"enemy_eyjafjalla", "guards":[]},
"l3_boss_angelina_solo": {"name":"安洁莉娜", "boss":"enemy_angelina", "guards":[]}
}

## 稳定顺序的六个Boss集团模板。
static func template_ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in GROUPS:
		result.append(id)
	return result

## 是否由独立Boss编队工厂处理。
static func has_template(id: String) -> bool:
	return GROUPS.has(id) or SOLO_GROUPS.has(id)

## 集团或单人Boss模板的定义；未知模板返回空表。
static func _definition(id: String) -> Dictionary:
	if GROUPS.has(id):
		return GROUPS[id] as Dictionary
	return SOLO_GROUPS.get(id, {}) as Dictionary

## 固定首位Boss；护卫死亡后不追加或补齐。
static func roster(id: String) -> Array[String]:
	var result: Array[String] = []
	var definition: Dictionary = _definition(id)
	if definition.is_empty():
		return result
	result.append(str(definition["boss"]))
	for entry: Array in definition["guards"]:
		for index: int in range(int(entry[1])):
			result.append(str(entry[0]))
	return result

## 通用波次/预算可透明读取的集团定义。
static func template(id: String) -> Dictionary:
	var definition: Dictionary = _definition(id)
	if definition.is_empty():
		return {}
	return {"name":str(definition["name"]), "category":"strong_group", "formation":"loose", "boss":str(definition["boss"]), "order":roster(id)}

## Boss演员不是Chapter4ActorConfig，必须用真实场景生成。
static func is_boss_actor(id: String) -> bool:
	for definition: Dictionary in GROUPS.values():
		if str(definition["boss"]) == id:
			return true
	return false

## EnemyPaths解析的真实Boss场景键；接受集团模板或Boss演员ID。
static func scene_key(id: String) -> String:
	var definition: Dictionary = _definition(id)
	if not definition.is_empty():
		return str(definition["boss"])
	return id if is_boss_actor(id) else ""

## 第五层陈/星熊独立复制配置，第四层资源完全保留。
static func boss_config(id: String) -> EnemyConfig:
	id = scene_key(id)
	if id.is_empty():
		return null
	var data: EnemyConfig = (load(EnemyPaths.config_path(id)) as EnemyConfig).duplicate() as EnemyConfig
	if id == "enemy_chen":
		data.max_hp = 260
	elif id == "enemy_hoshiguma":
		data.max_hp = 350
		data.defense = 3.0
		data.move_speed = 40.0
	return data