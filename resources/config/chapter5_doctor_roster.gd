## ===== 博士部署名册：17种编制、23个独立槽位、价格曲线与加载校验（JSON为唯一真源） =====
## 只服务博士关底与接管插曲；不并入第五层普通波次、反扑或堡垒卫队的模板池。
## 每种编制带两类标签：roles 为配兵匹配用的战术角色；function/position 为功能说明与合适站位，决定落点与命令。
extends RefCounted
class_name Chapter5DoctorRoster

const PATH: String = "res://resources/config/chapter5_doctor_roster.json"
const FORBIDDEN_TEMPLATES: Array[String] = ["strong_group_heli1_police4"] ## H 不进入博士名册。
const EXPECTED_DEFINITIONS: int = 17 ## 确认表的编制种数。
const EXPECTED_SLOTS: int = 23 ## 6种双槽 + 11种单槽。
## 合适站位：face 贴脸（落在我方单位身边缠斗）/ line 阵线（落在计划目标上顶线守点）/
## rear 后排（落在威胁后方射程边缘，保持距离火力压制，不突入阵线）/ back 后方（远离交战经营）。
const POSITIONS: Array[String] = ["face", "line", "rear", "back"]

var economy: Dictionary = {} ## 初费、每秒回复、上限、额度与夺回回费。
var income: Dictionary = {} ## 执旗手技能周期与德克萨斯回费。
var gates: Dictionary = {} ## 中央门ID、小门/中央门占领需求与首次扣血。
var deployment: Dictionary = {} ## 预警、落地、提交超时、决策间隔与红门保护半径。
var dialogue: Dictionary = {} ## 点名与战术台词。
var definitions: Array[Dictionary] = [] ## 稳定顺序的编制定义（含解析后的固定 roster）。
var errors: Array[String] = [] ## 加载校验失败原因；为空才可用于战斗。
var _by_id: Dictionary = {} ## 编制ID -> definitions 下标。

## 读取默认JSON并校验；失败时 errors 非空。
static func load_default() -> Chapter5DoctorRoster:
	var roster: Chapter5DoctorRoster = Chapter5DoctorRoster.new()
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not parsed is Dictionary:
		roster.errors.append("roster json unreadable")
		return roster
	roster.load_data(parsed as Dictionary)
	return roster

## 装入并校验一份名册数据；返回是否全部通过。
func load_data(data: Dictionary) -> bool:
	errors.clear()
	definitions.clear()
	_by_id.clear()
	economy = (data.get("economy", {}) as Dictionary).duplicate(true)
	income = (data.get("income", {}) as Dictionary).duplicate(true)
	gates = (data.get("gates", {}) as Dictionary).duplicate(true)
	deployment = (data.get("deployment", {}) as Dictionary).duplicate(true)
	dialogue = (data.get("dialogue", {}) as Dictionary).duplicate(true)
	var slot_total: int = 0
	for raw: Variant in data.get("definitions", []) as Array:
		var entry: Dictionary = (raw as Dictionary).duplicate(true)
		var id: String = str(entry.get("id", ""))
		var template_id: String = str(entry.get("template", ""))
		if id.is_empty() or _by_id.has(id):
			errors.append("duplicate or empty id: " + id)
			continue
		if template_id in FORBIDDEN_TEMPLATES:
			errors.append("forbidden template " + template_id)
		var members: Array[String] = Chapter5UnitCatalog.roster(template_id, 0)
		entry["roster"] = members
		var leader_slot: int = int(entry.get("leader_slot", -1))
		if members.is_empty():
			errors.append("unknown template " + template_id)
		elif leader_slot < 0 or leader_slot >= members.size() or members[leader_slot] != str(entry.get("leader_actor", "")):
			errors.append("%s leader slot %d is not %s" % [id, leader_slot, str(entry.get("leader_actor", ""))])
		if int(entry.get("quota", 0)) <= 0 or float(entry.get("cooldown", 0.0)) <= 0.0 or int(entry.get("slots", 0)) <= 0:
			errors.append(id + " needs positive quota, cooldown and slots")
		if not entry.has("prices") and (int(entry.get("first", 0)) <= 0 or int(entry.get("step", 0)) < 0):
			errors.append(id + " needs first price and step")
		if str(entry.get("position", "")) not in POSITIONS or str(entry.get("function", "")).is_empty():
			errors.append(id + " needs a function and a position tag")
		entry["is_boss"] = Chapter5BossCatalog.has_template(template_id)
		_by_id[id] = definitions.size()
		definitions.append(entry)
		slot_total += int(entry.get("slots", 0))
	if definitions.size() != EXPECTED_DEFINITIONS:
		errors.append("expected %d definitions, got %d" % [EXPECTED_DEFINITIONS, definitions.size()])
	if slot_total != EXPECTED_SLOTS:
		errors.append("expected %d slots, got %d" % [EXPECTED_SLOTS, slot_total])
	return errors.is_empty()

## 编制定义副本；未知ID返回空字典。
func definition(id: String) -> Dictionary:
	if not _by_id.has(id):
		return {}
	return definitions[int(_by_id[id])].duplicate(true)

## 稳定槽位清单：同种编制相邻、顺序固定，形如 {slot_id, definition_id, index}。
func slot_layout() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Dictionary in definitions:
		for index: int in range(int(entry["slots"])):
			result.append({"slot_id": "%s#%d" % [str(entry["id"]), index + 1], "definition_id": str(entry["id"]), "index": index})
	return result

## 第 deployments+1 次部署的价格：普通 min(上限, 首价+次数x增幅)，Boss 走三档表。
func price(definition_id: String, deployments: int) -> int:
	var entry: Dictionary = definitions[int(_by_id[definition_id])] if _by_id.has(definition_id) else {}
	if entry.is_empty():
		return 0
	var cap: int = int(economy.get("price_cap", 99))
	if entry.has("prices"):
		var table: Array = entry["prices"] as Array
		return mini(cap, int(table[clampi(deployments, 0, table.size() - 1)]))
	return mini(cap, int(entry["first"]) + maxi(deployments, 0) * int(entry["step"]))

## 固定成员表副本（与普通波次同一目录解析）。
func roster(definition_id: String) -> Array[String]:
	var result: Array[String] = []
	if _by_id.has(definition_id):
		result.assign(definitions[int(_by_id[definition_id])]["roster"] as Array)
	return result

## 编制是否带某个战术角色标签。
func has_role(definition_id: String, role: String) -> bool:
	return _by_id.has(definition_id) and (definitions[int(_by_id[definition_id])].get("roles", []) as Array).has(role)

## 编制的合适站位；未知ID按阵线处理。
func position(definition_id: String) -> String:
	return str(definitions[int(_by_id[definition_id])].get("position", "line")) if _by_id.has(definition_id) else "line"
