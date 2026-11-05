## ===== 米莎夺取插曲：精锐小队从蓝门出发，队长接触米莎2秒后掳走并原路返回 =====
## 小队是额外派出的整编编队，不替换任何波次槽；清场前必须处理，房间不会在队长未了结时结束。
## 计划冻结在 chapter4_events（重试保留、新局清空），一局至多一次，与其他战斗插曲和博士接管互斥。
## 击杀队长＝成功，战后搜刮列出一次米莎成长；队长带米莎回到蓝门＝失败，全队与米莎一同消失，下一张地图改为博士关底。
extends Node
class_name MishaSeize

const STATE_PREFIX: String = "misha_seize:" ## 房间计划键前缀。
const TEMPLATE: String = "c5_interlude_misha_seize8" ## 第五层目录中的编制，首位是队长。
const ROOM_CHANCE: float = 0.25 ## 合格门战房的出现概率。
const TRIGGER_WAVE: int = 1 ## 第2波开始后出发。
const CONTACT_RADIUS: float = 24.0 ## 队长接触米莎的距离。
const CONTACT_SECONDS: float = 2.0 ## 持续接触多久掳走；分开即清零，晕眩时暂停。
const RETURN_SPEED_SCALE: float = 0.75 ## 返回时相对出发时的移速。
const EVAC_RADIUS: float = 22.0 ## 抵达蓝门的判定半径。
const REPATH_SECONDS: float = 0.5 ## 小队路线刷新间隔。
const FALLBACK_INGOTS: int = 12 ## 米莎已满级时，成长一项改发的源石锭。
const HINT_TEXT: String = "米莎夺取" ## 小队出发时的短提示。
const TAKEN_NOTICE: String = "米莎被带走了" ## 夺取失败的提示。
const ALERT_GROUP: StringName = &"offscreen_alert" ## 屏幕外放大闪烁指示的目标。
const MARKER: Script = preload("res://scene/systems/battle_interlude_marker.gd")
static var forced: Dictionary = {} ## 开发/专项强制：{"room": id} 必出、{"none": true} 关闭；正式局为空。

var room: Node2D = null ## 所属房间。
var battle: Node = null ## 第五层战场。
var plan: Dictionary = {} ## 冻结计划的可写引用。
var stage: String = "waiting" ## waiting／hunt／carry／done。
var unit: Chapter4Unit = null ## 夺取小队。
var captain: Enemy = null ## 队长。
var contact: float = 0.0 ## 当前连续接触秒数。
var _home: Chapter4Door = null ## 小队出发的蓝门。
var _return_point: Vector2 = Vector2(INF, INF) ## 当前返回目标。
var _route_left: float = 0.0 ## 距下次刷新路线的秒数。

## 开发/专项强制（脚本经 load() 调用）。
static func set_forced(value: Dictionary) -> void:
	forced = value.duplicate(true)

## 纯计划：同输入同结果，不读写全局状态。
static func generate_plan(room_id: String, tier: String, formal: bool, other_interlude: bool, used: bool, seed_value: int) -> Dictionary:
	var plan_data: Dictionary = {"version": 1, "room": room_id, "type": "none", "state": "none", "reason": "", "growth_issued": false}
	if bool(forced.get("none", false)):
		plan_data["reason"] = "forced_none"
		return plan_data
	if str(forced.get("room", "")) == room_id:
		plan_data["type"] = "misha_seize"
		plan_data["state"] = "pending"
		plan_data["reason"] = "forced"
		return plan_data
	if not formal or not BattleInterlude.eligible_tier(tier) or other_interlude or used:
		plan_data["reason"] = "ineligible"
		return plan_data
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	if rng.randf() < ROOM_CHANCE:
		plan_data["type"] = "misha_seize"
		plan_data["state"] = "pending"
		plan_data["reason"] = "roll"
	else:
		plan_data["reason"] = "roll_miss"
	return plan_data

## 房间入口：冻结并返回本房计划；同房重试读回同一份。
static func plan_for(room_id: String, tier: String, formal: bool, room_key: String) -> Dictionary:
	var events: Dictionary = GameState.chapter4_events
	var key: String = STATE_PREFIX + room_key
	if events.has(key) and str((events[key] as Dictionary).get("room", "")) == room_id:
		return events[key] as Dictionary
	var other: bool = str(BattleInterlude.record(room_key).get("type", "none")) != "none"
	var used: bool = bool(MishaState.ledger().get("seize_used", false))
	var result: Dictionary = generate_plan(room_id, tier, formal and MishaState.present(), other, used, hash("%d|%s|misha_seize" % [BattleInterlude.run_salt(), room_key]))
	if str(result["type"]) == "misha_seize":
		MishaState.ledger()["seize_used"] = true
	events[key] = result
	return result

## 读取已冻结计划；没有则返回空字典。
static func record(room_key: String) -> Dictionary:
	return GameState.chapter4_events.get(STATE_PREFIX + room_key, {}) as Dictionary

## 开战前挂上插曲；未抽中或已有结果时不挂。
static func install(target_room: Node2D, target_battle: Node, tier: String, room_key: String, formal: bool) -> MishaSeize:
	var frozen: Dictionary = plan_for(str(target_room.get("room_id")), tier, formal, room_key)
	if str(frozen.get("type", "none")) != "misha_seize" or str(frozen.get("state", "")) not in ["pending", "active"]:
		return null
	var task: MishaSeize = MishaSeize.new()
	task.name = "MishaSeize"
	task.room = target_room
	task.battle = target_battle
	task.plan = frozen
	target_room.add_child(task)
	return task

## 清场搜刮生成后调用：成功的插曲把米莎成长作为独立一项并入清单，只发一次；已满级改发源石锭。
static func append_loot(room_key: String) -> bool:
	var frozen: Dictionary = record(room_key)
	if frozen.is_empty() or str(frozen.get("state", "")) != "success" or bool(frozen.get("growth_issued", false)):
		return false
	var loot: Dictionary = GameState.chapter4_loot.get(room_key, {}) as Dictionary
	if loot.is_empty() or bool(loot.get("abandoned", false)):
		return false
	frozen["growth_issued"] = true
	var list: Array = loot["items"] as Array
	var amount: int = CrisisLevel.scale_interlude_ingots(FALLBACK_INGOTS)
	var kind: String = "misha_growth" if not MishaState.next_effect_id().is_empty() else "currency"
	list.append({"id": "loot_%d" % list.size(), "ordinal": list.size(), "kind": kind, "claimed": false, "abandoned": false, "amount": amount, "collectible_id": "", "size": 0, "pool_type": "", "special": false, "lv4_enabled": false, "source": "misha_seize"})
	return true

## 击杀回调走全局总线，任何正常伤害致死都算。
func _ready() -> void:
	add_to_group(&"kill_listener")

## 等待第2波，出发后追踪米莎，得手后返回蓝门。
func _physics_process(delta: float) -> void:
	if stage == "waiting":
		_try_depart()
	elif stage == "hunt":
		_hunt(delta)
	elif stage == "carry":
		_carry(delta)

## 当前随队的米莎节点。
func _misha() -> MishaActor:
	var squad: Node = room.get_node_or_null("MainlineSquad")
	return squad.get("misha") as MishaActor if squad != null else null

## 第2波开始后从离米莎最远的敌方蓝门出发；预算不足时等下一帧，整队入场。
func _try_depart() -> void:
	if battle.get("completed") == true:
		_cancel("finished")
		return
	if int(battle.get("_current_wave_index")) < TRIGGER_WAVE:
		return
	var misha: MishaActor = _misha()
	if misha == null:
		_cancel("no_misha")
		return
	_home = _farthest_door(misha.global_position)
	if _home == null:
		_cancel("no_gate")
		return
	var roster: Array[String] = Chapter5UnitCatalog.roster(TEMPLATE, 0)
	if not bool(battle.call("_hostile_budget_fits", 1, roster.size())):
		return
	battle.set("_crisis_exempt_next", true)
	unit = battle.call("_spawn_unit", TEMPLATE, "enemy", _home.global_position + _home.spawn_offset, _home.gate_id, "", roster, str(plan.get("room", "")).hash()) as Chapter4Unit
	battle.call("_tag", unit, "misha_seize")
	var members: Array[Enemy] = unit.alive_members()
	if members.is_empty():
		_cancel("no_captain")
		return
	captain = members[0]
	captain.tree_exited.connect(_on_captain_exited)
	unit.start_mission(captain, PackedVector2Array(), _mission_goal, {"evac_radius": -1.0, "timeout": INF})
	var marker: Node2D = MARKER.new() as Node2D
	marker.name = "InterludeMarker"
	marker.set("kind", "elite")
	marker.set("height", -30.0)
	captain.add_child(marker)
	BattleInterlude.set_state(plan, "active")
	stage = "hunt"
	_notice(HINT_TEXT)
	_play_guide.call_deferred()

## 帧末播放操作指引（按存档一次）：冻结房间不能在物理回调里进行。
func _play_guide() -> void:
	if is_inside_tree() and is_instance_valid(room):
		(load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", room, "guide_misha_seize")

## 敌方蓝门里离给定点最远、地面可达的一扇。
func _farthest_door(point: Vector2) -> Chapter4Door:
	var result: Chapter4Door = null
	var best: float = -1.0
	for door: Chapter4Door in battle.call("active_blue_doors") as Array[Chapter4Door]:
		var entrance: Vector2 = door.global_position + door.spawn_offset
		var distance: float = point.distance_squared_to(entrance)
		if distance > best and _reachable(point, entrance):
			best = distance
			result = door
	return result

## 共享地面网格上两点是否连通；没有网格时按可达处理。
func _reachable(from: Vector2, to: Vector2) -> bool:
	var routes: RefCounted = Enemy.GROUND_ROUTES.for_room(room)
	return routes == null or not (routes.call("find_path", from, to) as PackedVector2Array).is_empty()

## 队长的任务目标：出发时追米莎，得手后回蓝门。
func _mission_goal() -> Variant:
	if stage == "carry":
		return _return_point
	var misha: MishaActor = _misha()
	return misha.global_position if misha != null else Vector2(INF, INF)

## 追踪阶段：全队跟着米莎走，队长持续接触满2秒即掳走。
func _hunt(delta: float) -> void:
	var misha: MishaActor = _misha()
	if misha == null or not is_instance_valid(captain) or captain.is_dead:
		return
	_march_to(misha.global_position, delta)
	if captain.global_position.distance_to(misha.global_position) > CONTACT_RADIUS:
		contact = 0.0
	elif not captain.status.is_stunned():
		contact += delta
		if contact >= CONTACT_SECONDS:
			_capture(misha)

## 掳走：队长减速、改回蓝门，碎骨示警，屏幕外三角放大闪烁。
func _capture(misha: MishaActor) -> void:
	stage = "carry"
	_return_point = _evac_point()
	misha.begin_carried(captain)
	var data: Chapter4ActorConfig = (captain.get("actor_data") as Chapter4ActorConfig).duplicate() as Chapter4ActorConfig
	data.move_speed *= RETURN_SPEED_SCALE
	captain.config = data
	captain.set("actor_data", data)
	unit.set("_march_speed", minf(float(unit.get("_march_speed")), data.move_speed))
	unit.mission_params["evac_radius"] = EVAC_RADIUS
	unit.mission_escaped.connect(_on_escaped)
	captain.add_to_group(ALERT_GROUP)
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad != null:
		squad.call("alert_misha_seized")

## 返回阶段：出发的蓝门失守时改去最近的敌方蓝门；全部失守算拦截成功。
func _carry(delta: float) -> void:
	if not is_instance_valid(captain) or captain.is_dead:
		return
	_return_point = _evac_point()
	if not _return_point.is_finite():
		_succeed()
		return
	_march_to(_return_point, delta)

## 当前合法的返回点。
func _evac_point() -> Vector2:
	if is_instance_valid(_home) and not _home.captured:
		return _home.global_position + _home.spawn_offset
	var best: float = INF
	var result: Vector2 = Vector2(INF, INF)
	for door: Chapter4Door in battle.call("active_blue_doors") as Array[Chapter4Door]:
		var entrance: Vector2 = door.global_position + door.spawn_offset
		var distance: float = captain.global_position.distance_squared_to(entrance)
		if distance < best:
			best = distance
			result = entrance
	return result

## 护卫按间隔刷新行军目标，跟着队长一起行动。
func _march_to(point: Vector2, delta: float) -> void:
	_route_left -= delta
	if _route_left <= 0.0 and is_instance_valid(unit):
		_route_left = REPATH_SECONDS
		unit.set_tactical_route(PackedVector2Array([point]), "chase")

## 击杀总线：队长阵亡即成功。
func on_enemy_killed(enemy: Node, _killer: Node) -> void:
	if enemy == captain and stage in ["hunt", "carry"]:
		_succeed()

## 队长离树：已死算成功；运行中被单独清除（开发跳波）则取消，房间卸载时保持进行中。
func _on_captain_exited() -> void:
	if stage not in ["hunt", "carry"]:
		return
	if is_instance_valid(captain) and captain.is_dead:
		_succeed()
	else:
		_confirm_removed.call_deferred()

## 帧末确认不是整房卸载，才按被清除取消。
func _confirm_removed() -> void:
	if is_inside_tree() and not is_queued_for_deletion() and is_instance_valid(room) and room.is_inside_tree() and not room.is_queued_for_deletion():
		_cancel("captain_removed")

## 阻止或拦截成功：放下米莎，余下护卫转为普通作战。
func _succeed() -> void:
	if stage == "done":
		return
	_finish("success")
	if is_instance_valid(unit):
		unit.end_mission_escort(PackedVector2Array(), "chase")

## 队长回到蓝门：全队与米莎一同消失，米莎本局离队。
func _on_escaped(_actor: Enemy, _reason: String) -> void:
	if stage == "done":
		return
	var misha: MishaActor = _misha()
	_finish("escaped")
	MishaState.mark_taken()
	if misha != null:
		misha.vanish()
	if is_instance_valid(unit):
		for member: Enemy in unit.alive_members():
			unit.consume_member(member)
	_notice(TAKEN_NOTICE)

## 取消：不发奖励、不影响路线。
func _cancel(reason: String) -> void:
	plan["reason"] = reason
	_finish("cancelled")

## 写入终态并收尾；米莎若还被带着就放下。
func _finish(state: String) -> void:
	BattleInterlude.set_state(plan, state)
	stage = "done"
	set_physics_process(false)
	var misha: MishaActor = _misha()
	if misha != null:
		misha.end_carried()

## 复用拾取提示条的短提示。
func _notice(text: String) -> void:
	var ui: Node = room.get_node_or_null("UI")
	if ui != null and ui.has_method(&"show_pickup_notice"):
		ui.call(&"show_pickup_notice", text)
