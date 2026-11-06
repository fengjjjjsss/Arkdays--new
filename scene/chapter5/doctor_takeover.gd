## ===== 博士接管插曲：路线深度4之前不出现，深度4起首间合格房保底一次、其后随机；与其他战斗插曲互斥，房间只占一个插曲名额 =====
## 计划冻结在 GameState.chapter4_events（本局账本：重试保留、新局清空、随本局存档），不新增永久字段。
## 接管复用博士费用、空降与回费组件：只用小编制与执旗手、不出Boss，限时后停止新增并取消未提交事务；
## 已落地单位按原房间规则参与最终清敌，不接管原房胜负、波次推进或奖励账本。直达试玩不出现（除非开发强制）。
extends RefCounted
class_name DoctorTakeover

const STATE_PREFIX: String = "doctor_takeover:" ## 房间计划键前缀。
const GUARANTEE_KEY: String = "doctor_takeover:guarantee" ## 保底已分配到的房间键。
const GUARANTEE_DEPTH: int = 4 ## 接管最早出现的路线深度：更浅的房间不接管，从这里起的首个合格房承担保底。
const ROOM_CHANCE: float = 0.25 ## 保底之后每个合格房间的接管概率。
const DURATION: float = 90.0 ## 接管时长（秒）。
static var forced: Dictionary = {} ## 开发/专项强制：{"room": id} 强制接管、{"none": true} 关闭；正式局为空。

## 开发/专项强制（脚本经 load() 调用）。
static func set_forced(value: Dictionary) -> void:
	forced = value.duplicate(true)

## 纯计划：同输入同结果，不读写全局状态。
## other_interlude：本房是否已冻结其他战斗插曲；guarantee_used：本局保底是否已分配给别的房间。
static func generate_plan(room_id: String, tier: String, depth: int, formal: bool, other_interlude: bool, guarantee_used: bool, seed_value: int) -> Dictionary:
	var plan: Dictionary = {"version": 1, "room": room_id, "type": "none", "reason": "", "guarantee": false, "duration": DURATION}
	if bool(forced.get("none", false)):
		plan["reason"] = "forced_none"
		return plan
	if str(forced.get("room", "")) == room_id:
		plan["type"] = "doctor_takeover"
		plan["reason"] = "forced"
		return plan
	if not formal:
		plan["reason"] = "preview"
		return plan
	if not BattleInterlude.eligible_tier(tier):
		plan["reason"] = "tier"
		return plan
	if depth < GUARANTEE_DEPTH:
		plan["reason"] = "too_early"
		return plan
	if other_interlude:
		plan["reason"] = "other_interlude"
		return plan
	if not guarantee_used:
		plan["type"] = "doctor_takeover"
		plan["guarantee"] = true
		plan["reason"] = "guarantee"
		return plan
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	if rng.randf() < ROOM_CHANCE:
		plan["type"] = "doctor_takeover"
		plan["reason"] = "roll"
	else:
		plan["reason"] = "roll_miss"
	return plan

## 房间入口：冻结并返回本房计划；同房重试读回同一份，不重抽、不重复消耗保底。
static func plan_for(room_id: String, tier: String, depth: int, formal: bool, room_key: String) -> Dictionary:
	var events: Dictionary = _events()
	var key: String = STATE_PREFIX + room_key
	if events.has(key) and str((events[key] as Dictionary).get("room", "")) == room_id:
		return events[key] as Dictionary
	var other: bool = str(BattleInterlude.record(room_key).get("type", "none")) != "none" or str(MishaSeize.record(room_key).get("type", "none")) != "none"
	var guarantee_used: bool = events.has(GUARANTEE_KEY) and str(events[GUARANTEE_KEY]) != room_key
	var plan: Dictionary = generate_plan(room_id, tier, depth, formal, other, guarantee_used, hash("%d|%s|doctor_takeover" % [BattleInterlude.run_salt(), room_key]))
	if bool(plan["guarantee"]):
		events[GUARANTEE_KEY] = room_key
	events[key] = plan
	return plan

## 在战斗开始前给普通第五层门战挂上接管指挥；返回是否挂上。
static func install(room: Node, battle: Node, tier: String, room_key: String, depth: int, formal: bool) -> bool:
	if battle == null or not battle.has_method(&"attach_doctor") or battle.get("doctor") != null:
		return false
	var plan: Dictionary = plan_for(str(room.get("room_id")), tier, depth, formal, room_key)
	if str(plan.get("type", "none")) != "doctor_takeover":
		return false
	return battle.call("attach_doctor", "takeover", float(plan.get("duration", DURATION))) != null

## 本局账本（无 GameState 时返回临时空字典，纯计划测试用）。
static func _events() -> Dictionary:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var gs: Node = tree.root.get_node_or_null("GameState") if tree != null else null
	return gs.get("chapter4_events") as Dictionary if gs != null else {}
