## ===== 博士指挥：战斗生命周期、门伤害与情报、经济回费、部署事务、编队击溃与约1Hz决策 =====
## 每轮决策：战略态势（DoctorStrategy）-> 战术选择（DoctorTactics）-> 据点与路线分配（_allocate）-> 编队执行（部署事务）-> 战果评估（门权、击溃、倒地回写态势士气）。
## 账本（DoctorLedger）、落点（DoctorPlacement）、态势、战术、HUD与对白各自独立；本节点只负责接线与时序。
## 构筑画像（DoctorProfile）开战读取本局效果与藏品作先验，博士成员阵亡与猎杀结果作后验，生命≤80%起混合；
## 道路图（DoctorMap）把路线网络抽象成带权图，落点、前线、包围与侧翼按走路距离和来向取点。
## 编制站位（名册 position）决定落点与命令：贴脸落在目标附近我方单位身边并进攻；后排落在威胁后方射程边缘、
## 以火力支援命令保持距离开火；阵线与后方按计划距离带落在目标附近并执行计划命令。
## 每帧只推进费用/冷却/预警/落地与编队状态；门权、击溃等事件标 dirty 合并到下一次提前决策。
## mode="boss"：关底完整名册；mode="takeover"：教学接管，只用小编制与执旗手、限时、不碰原房胜负。
extends Node
class_name DoctorController

const HUD_SCRIPT: Script = preload("res://scene/chapter5/doctor_hud.gd")
const DIALOGUE_SCRIPT: Script = preload("res://scene/chapter5/doctor_dialogue.gd")
const FLAG_COLOR: Color = Color(0.32, 0.62, 0.95) ## 旗帜识别色（罗德岛蓝）。
const TAKEOVER_DEFINITIONS: Array[String] = ["flag", "P", "R", "D", "W"] ## 接管教学可用的小编制。
const MIN_DECISION_GAP: float = 0.25 ## dirty 提前决策的最短间隔。
const RECENT_LOSS_WINDOW: float = 45.0 ## 近期损失统计窗口（秒）。
const DECAPITATE_COOLDOWN: float = 45.0 ## 斩首实际出兵后多久内不再寻找落单目标。
const ROAD_SLACK: float = 1.8 ## 地面落点到目标的走路距离不超过距离带上限的这么多倍（另加64px），否则视为隔墙绕远。
const CONTACT_REACH: float = 320.0 ## 贴脸／后排编制在计划目标这么远内找我方单位作锚点。
const FACE_BAND: Vector2 = Vector2(48.0, 120.0) ## 贴脸编制离锚点单位的落点距离带（下限略大于占地，免被身体判占用）。
const REAR_BAND: Vector2 = Vector2(150.0, 230.0) ## 后排编制离锚点单位的落点距离带（射程边缘）。
const MAX_INFLIGHT_JOBS: int = 2 ## 在途部署事务硬上限：每次 _start_job 之前都要复查，不是每轮决策只判一次。
const FALLBACK_LIMIT: int = 3 ## 一轮决策最多尝试的候选计划数（每次尝试都要 _allocate/find_path，是已知热点）。
const MIN_GATE_GARRISON: int = 2 ## 调走守军后来源门至少要留下的博士编队数（来源门自身受压时才拦）。
const GUARD_THREAT: float = 0.3 ## 来源门威胁达到此值算“自身受压”，与 save_gate 的生成阈值同口径。

signal doctor_defeated() ## 博士生命归零。

var mode: String = "boss" ## boss / takeover。
var active: bool = false ## 停止后不再部署、不推进经济。
var autonomous: bool = true ## 关闭后只推进经济、事务与编队状态，不自主决策（测试与脚本化教学）。
var ledger: DoctorLedger = DoctorLedger.new() ## 纯逻辑账本。
var placement: DoctorPlacement = DoctorPlacement.new() ## 落点缓存与校验。
var tactics: DoctorTactics = DoctorTactics.new() ## 战术评分。
var strategy: DoctorStrategy = DoctorStrategy.new() ## 战略态势与战果评估。
var profile: DoctorProfile = DoctorProfile.new() ## 玩家构筑画像（先验+后验）。
var map: DoctorMap = DoctorMap.new() ## 房间道路图。
var rng: RandomNumberGenerator = RandomNumberGenerator.new() ## 独立种子：编队种子、近分随机，不扰动波次或援军。
var plan: Dictionary = {} ## 当前主计划。
var jobs: Array[Dictionary] = [] ## 进行中的部署事务。
var decision_log: Array[Dictionary] = [] ## 决策解释（定长，调试视图与测试读取）。
var takeover_left: float = 0.0 ## 接管剩余秒数。
var takeover_total: float = 0.0 ## 接管总秒数（时间条满格）。
var hud: CanvasLayer = null ## 博士HUD。
var dialogue: Node = null ## 博士对白。
var _battle: Node = null ## 所属战场（Chapter5Battle 子类）。
var _room: Node2D = null ## 房间根。
var _units: Dictionary = {} ## 编队实例ID -> {unit, leader}（WeakRef）。
var _decide_left: float = 1.0 ## 下一次例行决策倒计时。
var _since_decision: float = 0.0 ## 距上次决策秒数。
var _dirty: bool = false ## 事件后提前决策。
var _plan_serial: int = 0 ## 计划ID自增。
var _definitions: Dictionary = {} ## 允许使用的编制（接管模式缩小）。
var _texas_links: Dictionary = {} ## 德克萨斯实例ID -> 编队实例ID（防重复连接）。
var _texas_casts: Dictionary = {} ## 德克萨斯实例ID -> 施放计数。
var _flag_marks: Dictionary = {} ## 执旗手实例ID -> 旗帜节点。
var _last_decapitate: float = -INF ## 上次斩首出兵的战斗钟。
var _rejected_landings: Array[Dictionary] = [] ## 近期失败的编制/落点；避免下一轮重复相同的无效空降。
var _downed_ids: Dictionary = {} ## 上一帧处于倒地状态的队员实例ID集合（按集合变化识别真实倒地/救起事件）。
var _downed_seq: int = 0 ## 累计倒地事件序号：同一间隔内换了人也算两次，不再用“总数差”。
var _last_downed_time: float = -INF ## 最近一次发现队员倒地的战斗钟（日志与调试用）。
var _formation_spawn_seq: Dictionary = {} ## 编队实例ID -> 落地时的倒地事件序号（猎杀结果按序号比较归因）。
var _fallback_offset: int = 0 ## 次选轮转游标：每轮只测有限个昂贵落点，但后排候选不会被固定前缀饿死。
var _last_block: String = "" ## 本候选最近一次被拒的原因（cost/quota/inflight/budget/cooldown/busy/no_landing/no_target/stale）。
var _member_formation: Dictionary = {} ## 博士成员实例ID -> 编队实例ID（阵亡归因用）。
var directives: Node2D = null ## 战斗模式关底的限时指令，与接管分离。
var _profile_said: String = "" ## 已宣告过的主打法维度，变化时才再发话。
var _rear: Vector2 = Vector2(INF, INF) ## 本轮快照的博士后方点（后排落点在目标与锚点重合时朝这里退）。
var landing_probe: Callable = Callable() ## 测试注入：生成后、成员校验前调用一次（模拟局部创建失败）。

## 开战前接入；data 为空时读取默认名册。失败（名册校验不通过）时保持停用并报错。
func setup(battle: Node, room: Node2D, doors: Array, seed_value: int, run_mode: String = "boss", data: Chapter5DoctorRoster = null) -> bool:
	_battle = battle
	_room = room
	mode = run_mode
	var roster: Chapter5DoctorRoster = data if data != null else Chapter5DoctorRoster.load_default()
	if not roster.errors.is_empty():
		push_error("[DoctorController] roster invalid: " + ", ".join(roster.errors))
		return false
	ledger.setup(roster)
	rng.seed = seed_value + 810081
	_definitions.clear()
	for entry: Dictionary in roster.definitions:
		if mode == "boss" or str(entry["id"]) in TAKEOVER_DEFINITIONS:
			_definitions[str(entry["id"])] = true
	placement.setup(room, doors, float(roster.deployment.get("red_protect_small", 112.0)), float(roster.deployment.get("red_protect_wide", 176.0)))
	map.setup(room)
	strategy.profile = profile
	_decide_left = float(roster.deployment.get("decision_interval", 1.0))
	return true

## 开始指挥并建立HUD与对白层；接管模式附带时长。
func begin(duration: float = 0.0) -> void:
	if active or ledger.roster == null:
		return
	active = true
	takeover_left = duration
	takeover_total = duration
	add_to_group(&"kill_listener")
	if mode == "boss":
		## 接管教学不针对构筑：画像保持全0。
		var state: Node = get_node_or_null("/root/GameState")
		if state != null:
			profile.read_build(state.get("role_effect_levels") as Dictionary, state.get("collectibles") as Dictionary)
	dialogue = DIALOGUE_SCRIPT.new() as Node
	dialogue.name = "DoctorDialogue"
	add_child(dialogue)
	hud = HUD_SCRIPT.new() as CanvasLayer
	hud.name = "DoctorHud"
	add_child(hud)
	hud.call("setup", self, dialogue)
	if mode == "boss" and RunMode.is_battle():
		directives = preload("res://scene/chapter5/doctor_directives.gd").new()
		_room.add_child(directives)
		directives.call("setup", self)
	if mode == "takeover":
		var story: Dictionary = ledger.roster.dialogue.get("story", {}) as Dictionary
		_play_story.call_deferred(str(story.get("takeover_speaker", "")), str(story.get("takeover", "")))

## 新情报到手：小兵用剧情喊出，台词按情报等级轮换。
func _announce_intel() -> void:
	var story: Dictionary = ledger.roster.dialogue.get("story", {}) as Dictionary
	var lines: Array = story.get("intel", []) as Array
	if not lines.is_empty():
		_play_story.call_deferred(str(story.get("intel_speaker", "")), str(lines[(ledger.intel_level() - 1) % lines.size()]))

## 帧末播放一句剧情：门权与开场可能发生在物理回调里，冻结房间不能在回调内进行；此时博士已停则不再播放。
## 接管开场的台词后接操作指引（按存档一次），play_once 会排在这句之后。
func _play_story(speaker: String, text: String) -> void:
	if active and is_instance_valid(_room):
		var dialogue: Script = load("res://scene/systems/campaign_dialogue.gd") as Script
		dialogue.call("play_line", _room, speaker, text)
		if mode == "takeover":
			dialogue.call("play_once", _room, "guide_doctor_takeover")

## 停止部署：取消所有未提交事务、撤销过期提示；已落地单位继续按原房间规则作战。
func stop(reason: String) -> void:
	if not active:
		return
	active = false
	if is_instance_valid(directives):
		directives.call("finish")
		directives = null
	for job: Dictionary in jobs.duplicate():
		_cancel_job(job, reason)
	jobs.clear()
	if dialogue != null:
		dialogue.call("clear")
	if hud != null:
		hud.call("set_finished", reason)

## 编制是否在本模式可用。
func allows(definition_id: String) -> bool:
	return _definitions.has(definition_id)

## 每帧推进（由战场 step 调用，暂停随场景树冻结）。
## 顺序固定：倒地事件采样 -> 编队核对（登记队长死亡/击溃）-> 账本推进（出费、冷却、执旗手周期）。
## 先登记队长死亡再出费，阵亡发生在两次 tick 之间时不会多回一费（D08）；采样先于击溃结算，猎杀归因才不漏（D11）。
func step(delta: float) -> void:
	if not active:
		return
	_since_decision += delta
	if mode == "takeover":
		takeover_left -= delta
		if takeover_left <= 0.0:
			stop("takeover_end")
			return
	_sample_downed_events()
	_update_formations()
	var stunned: Array = []
	for formation_id: Variant in _units:
		var leader: Node = _leader(int(formation_id))
		if leader != null and str((ledger.formations.get(int(formation_id), {}) as Dictionary).get("definition_id", "")) == "flag":
			var status: Variant = leader.get("status")
			if status != null and bool(status.call("is_stunned")):
				stunned.append(int(formation_id))
	for event: Dictionary in ledger.advance(delta, stunned):
		_flag_pulse(int(event["formation_id"]), float(event["applied"]))
	_advance_jobs(delta)
	if is_instance_valid(directives) and autonomous and bool(directives.call("advance", delta)):
		return
	_decide_left -= delta
	if autonomous and (_decide_left <= 0.0 or (_dirty and _since_decision >= MIN_DECISION_GAP)):
		_decide_left = float(ledger.roster.deployment.get("decision_interval", 1.0))
		_dirty = false
		_since_decision = 0.0
		_decide()

## 倒地事件采样：按“谁在上一帧倒地、谁这一帧倒地”的实例ID集合变化计数，而不是比较倒地总数。
## 同一决策间隔内先救起甲、乙又倒下时总数不变，但这是两次真实事件；本函数在 step 里每帧调用，
## 因此两单在途（_decide 提前返回）的轮次也不会漏记。
func _sample_downed_events() -> void:
	var now: Dictionary = {}
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		if not node is Node2D:
			continue
		if node.get("is_downed") != true:
			continue
		var id: int = node.get_instance_id()
		now[id] = true
		if _downed_ids.has(id):
			continue
		## 新倒地的成员：每人都是一次独立事件，士气与归因都按事件计。
		_downed_seq += 1
		_last_downed_time = ledger.time
		strategy.record("player_downed", 0.1, ledger.time)
	_downed_ids = now

## 门权变化：我方首次攻陷扣血/解锁情报/可触发百夫长；博士正常夺回按门冷却回费。
func on_gate_changed(gate_id: String, captured: bool) -> void:
	if ledger.roster == null:
		return
	_dirty = true
	if captured:
		if mode != "boss":
			return ## 接管教学不扣博士生命、不解锁情报（教学直接展示费用与价格）。
		var intel_before: int = ledger.intel_level()
		var result: Dictionary = ledger.gate_captured(gate_id)
		strategy.record("gate_lost", -0.1, ledger.time)
		if ledger.hp > 0 and autonomous and is_instance_valid(directives):
			directives.call("gate_lost", gate_id)
		if bool(result["first"]):
			if hud != null:
				hud.call("flash_damage", gate_id, int(result["damage"]))
			if mode == "boss" and ledger.distinct_captures() >= 2 and _battle != null and _battle.has_method(&"request_centurion"):
				_battle.call("request_centurion", "two_gates")
			if ledger.hp <= 0:
				stop("doctor_defeated")
				doctor_defeated.emit()
			elif ledger.intel_level() > intel_before:
				_announce_intel()
		return
	if active:
		strategy.record("gate_retaken", 0.1, ledger.time)
		var refund: float = ledger.gate_recaptured(gate_id)
		if refund > 0.0 and hud != null:
			hud.call("note_income", "夺回 " + gate_id, refund)

## 击杀监听：博士部署的成员阵亡时按伤害类型与击杀者记入画像后验（只在关底计）。
func on_enemy_killed(enemy: Node, killer: Player) -> void:
	if mode != "boss" or not active or enemy == null or not _member_formation.has(enemy.get_instance_id()):
		return
	_member_formation.erase(enemy.get_instance_id())
	var role: String = ""
	var state: Node = get_node_or_null("/root/GameState")
	if killer != null and is_instance_valid(killer) and state != null:
		role = str(state.call("role_of", killer))
	var kind: StringName = enemy.get("last_damage_kind") as StringName if enemy.get("last_damage_kind") != null else &"direct"
	profile.note_kill(kind, role, killer != null and is_instance_valid(killer) and killer.get("is_elevated") == true)

## 固定波实际开始（第3波可触发百夫长）。
func on_wave_deployed(index: int) -> void:
	if mode == "boss" and index >= 2 and _battle != null and _battle.has_method(&"request_centurion"):
		_battle.call("request_centurion", "wave3")

## ===== 编队状态 =====

## 逐编队核对队长与存活数，满足阈值原子击溃；节点已释放视为全灭。
## 猎杀结果归因用倒地事件序号比较：编队落地时的序号与当前序号不同，说明这段窗口里真的有人倒地。
func _update_formations() -> void:
	for key: Variant in _units.keys():
		var formation_id: int = int(key)
		var record: Dictionary = ledger.formations.get(formation_id, {}) as Dictionary
		if record.is_empty() or bool(record["routed"]) or bool(record["departed"]):
			_units.erase(key)
			_formation_spawn_seq.erase(formation_id)
			continue
		var unit: Chapter4Unit = _unit(formation_id)
		var alive: Array[Enemy] = []
		if unit != null:
			alive = unit.alive_members()
		var leader: Node = _leader(formation_id)
		var leader_alive: bool = leader != null
		var guards: int = -1
		if int(record["initial_guard_count"]) > 0:
			guards = alive.size() - (1 if leader_alive else 0)
		if ledger.update_formation(formation_id, leader_alive, alive.size(), guards):
			_dirty = true
			## 战果评估：开打不久就被击溃算受挫，撑过一阵算换得值。
			var survived: float = ledger.time - float(record.get("spawn_time", ledger.time))
			strategy.record("formation_lost", -0.06 if survived < 25.0 else 0.02, ledger.time)
			var downed_during: bool = _downed_seq > int(_formation_spawn_seq.get(formation_id, _downed_seq))
			profile.note_hunt(str(record.get("plan_type", "")), survived, downed_during)
			if unit != null:
				unit.set_meta(&"doctor_routed", true)
				unit.remove_meta(&"doctor_order")
			_units.erase(key)
			_formation_spawn_seq.erase(formation_id)

## 编队节点（已释放返回 null）。
func _unit(formation_id: int) -> Chapter4Unit:
	var entry: Dictionary = _units.get(formation_id, {}) as Dictionary
	var ref: WeakRef = entry.get("unit") as WeakRef
	var node: Object = ref.get_ref() if ref != null else null
	return node as Chapter4Unit if is_instance_valid(node) else null

## 存活队长（按稳定实例ID登记，不依赖成员数组重排）。
func _leader(formation_id: int) -> Node:
	var entry: Dictionary = _units.get(formation_id, {}) as Dictionary
	var ref: WeakRef = entry.get("leader") as WeakRef
	var node: Object = ref.get_ref() if ref != null else null
	if not is_instance_valid(node):
		return null
	var leader: Node = node as Node
	if leader.is_queued_for_deletion() or leader.get("is_dead") == true:
		return null
	return leader

## ===== 部署事务 =====

## 预留 -> 发话与部署虚影（从HUD头像卡飞向落点）-> 飞行结束再校验 -> 完整编队落地 -> 渐显 -> 提交；失败回滚。
## 返回是否成功开始；失败原因写进 _last_block（供决策降级区分“执行不了”与“主动攒费”）。
func _start_job(slot_id: String, current: Dictionary, point: Vector2, goal: Vector2, held: int = 0) -> bool:
	if not _job_gate():
		_last_block = "inflight"
		return false
	var definition_id: String = str(ledger.slot(slot_id).get("definition_id", ""))
	var definition: Dictionary = ledger.roster.definition(definition_id)
	var members: Array[String] = ledger.roster.roster(definition_id)
	var air: bool = str(definition.get("placement", "")) == "air"
	var boss: bool = bool(definition.get("is_boss", false))
	if not _landing_available(definition_id, point, members.size(), boss):
		_last_block = "no_landing"
		return false
	if not placement.final_check(point, members.size(), air, boss, goal).is_empty():
		_last_block = "no_landing"
		return false
	## 预算要把本批其它在途事务一起算：逐单只看已落地单位的算法会让两单并行各自都过。
	var others: Dictionary = _inflight_totals()
	if not bool(_battle.call("doctor_budget_fits", members.size(), int(others["actors"]), int(others["formations"]))):
		_last_block = "budget"
		return false
	var reservation: int = held if held > 0 else ledger.reserve(slot_id, int(current.get("id", 0)), point, float(ledger.roster.deployment.get("commit_timeout", 6.0)) + 4.0)
	if reservation == 0:
		_last_block = ledger.reserve_block(slot_id)
		if _last_block.is_empty():
			_last_block = "busy"
		return false
	if held > 0:
		var entry: Dictionary = ledger.reservations.get(held, {})
		if str(entry.get("slot_id", "")) != slot_id or str(entry.get("state", "")) != DoctorLedger.RESERVED:
			return false
		entry["point"] = point
		entry["expiry"] = ledger.time + float(ledger.roster.deployment.get("commit_timeout", 6.0)) + 4.0
	ledger.mark_descending(reservation)
	var warn: float = float(ledger.roster.deployment.get("warn_seconds", 2.4))
	## 落地种子在开工时就定下：虚影按同一种子算全队站位，落地时沿用，保证虚影与实体站位一致。
	var seed_value: int = rng.randi()
	var marker: DeployGhost = DeployGhost.new()
	marker.name = "DoctorDrop_%d" % reservation
	marker.setup(_ghost_figures(str(definition["template"]), members, seed_value), point, warn, _card_world.bind(slot_id))
	_room.add_child(marker)
	var key: String = "drop_%d" % reservation
	var line: String = ""
	if boss:
		line = str((ledger.roster.dialogue.get("name", {}) as Dictionary).get(definition_id, ""))
	if line.is_empty():
		line = str((ledger.roster.dialogue.get("tactic", {}) as Dictionary).get(str(current.get("type", "")), ""))
	if dialogue != null and not line.is_empty():
		dialogue.call("say", line, 2 if boss else 1, key, str(current.get("type", "")) in ["economy", "push"] and not boss)
	var order: String = _order_for(str(definition.get("position", "line")), str(current.get("order", "attack")))
	var order_point: Vector2 = point if order == "support" or not goal.is_finite() else goal
	jobs.append({"reservation": reservation, "slot_id": slot_id, "definition_id": definition_id, "point": point, "goal": goal,
		"plan_type": str(current.get("type", "")), "order": order, "order_point": order_point,
		"gate": str(current.get("gate", "")), "phase": "warn", "left": warn, "waited": 0.0, "marker": weakref(marker), "key": key,
		"air": air, "boss": boss, "members": members, "seed": seed_value})
	return true

## 部署虚影的全队站位：用与落地相同的模板、名册与种子建一个不入树的临时编队算编队偏移，
## 每名成员配自己的素材首帧（干员Boss取Boss身高）；临时编队算完即释放。
func _ghost_figures(template_id: String, members: Array[String], seed_value: int) -> Array[Dictionary]:
	var probe: Chapter4Unit = _battle.call("_create_unit", template_id) as Chapter4Unit
	probe.setup(template_id, "enemy", seed_value)
	probe.set_authored_roster(members)
	var offsets: Array[Vector2] = probe.formation_offsets()
	probe.free()
	var figures: Array[Dictionary] = []
	for index: int in range(members.size()):
		var face: Texture2D = hud.call("actor_texture", members[index]) as Texture2D if hud != null else null
		var offset: Vector2 = offsets[index] if index < offsets.size() else Vector2.ZERO
		figures.append({"face": face, "offset": offset, "height": 34.0 if Chapter5BossCatalog.is_boss_actor(members[index]) else 24.0})
	return figures

## 站位改写计划命令：后排一律火力支援（保持距离，不突入阵线）；贴脸把守点命令改为进攻（缠住附近我方），猎杀与夺门保留；阵线与后方照计划。
static func _order_for(stance: String, order: String) -> String:
	if stance == "rear":
		return "support"
	if stance == "face" and order in ["defend", "hold"]:
		return "attack"
	return order

## 推进虚影飞行、落地渐显与提交；阻塞等待超时则取消释放预留，不涨价不进冷却，不挪到新落点。
## 事务相位：warn（虚影飞行）-> commit（落点与预算复查、生成实体）-> landing（实体渐显，计时走完才提交）。
## 扣费、涨价、锁槽发生在 landing 走完之后（floor5.md:73），不再比落地动画早一步。
func _advance_jobs(delta: float) -> void:
	for job: Dictionary in jobs.duplicate():
		if str(job["phase"]) == "warn":
			job["left"] = float(job["left"]) - delta
			var marker: DeployGhost = (job["marker"] as WeakRef).get_ref() as DeployGhost
			if marker != null:
				marker.left = maxf(0.0, float(job["left"]))
			if float(job["left"]) > 0.0:
				continue
			job["phase"] = "commit"
		job["waited"] = float(job["waited"]) + delta
		if str(job["phase"]) == "landing":
			## 实体已生成：不再复查落点，只按事务自己的 left 计时，到点才提交。
			job["left"] = float(job["left"]) - delta
			if float(job["left"]) > 0.0:
				continue
			if _finish_landing(job):
				jobs.erase(job)
			else:
				_cancel_job(job, "spawn_failed")
				jobs.erase(job)
			continue
		var members: Array[String] = job["members"] as Array[String]
		var reason: String = placement.final_check(job["point"] as Vector2, members.size(), bool(job["air"]), bool(job["boss"]), job["goal"] as Vector2)
		if reason.is_empty():
			var others: Dictionary = _inflight_totals(job)
			if not bool(_battle.call("doctor_budget_fits", members.size(), int(others["actors"]), int(others["formations"]))):
				reason = "budget"
		if reason.is_empty():
			if _land(job):
				continue
			reason = "spawn_failed"
		var waiting: DeployGhost = (job["marker"] as WeakRef).get_ref() as DeployGhost
		if waiting != null:
			waiting.blocked = true
		if float(job["waited"]) >= float(ledger.roster.deployment.get("commit_timeout", 6.0)) or reason == "spawn_failed":
			_cancel_job(job, reason)
			jobs.erase(job)

## 落地第一步：生成完整编队并逐人校验（成员数/红门保护区/墙内/界外），通过即冻结物理、开始渐显，
## 并把事务转入 landing 相位。提交（扣费、涨价、锁槽、登记队长）不在这里。
func _land(job: Dictionary) -> bool:
	var members: Array[String] = job["members"] as Array[String]
	var template_id: String = str(ledger.roster.definition(str(job["definition_id"]))["template"])
	var unit: Chapter4Unit = _battle.call("doctor_spawn", template_id, members, job["point"] as Vector2, int(job["seed"])) as Chapter4Unit
	if unit == null:
		return false
	if landing_probe.is_valid():
		landing_probe.call(unit)
	var expected: int = members.size()
	if unit.members.size() != expected:
		_battle.call("doctor_discard", unit)
		return false
	var member_block: String = placement.members_check(unit.members)
	if not member_block.is_empty():
		## 阵型偏移或Boss逐人挪位把成员放进红门保护区／墙内／界外：整队回滚，不扣费。
		decision_log.append({"time": ledger.time, "event": "member_rejected", "slot": str(job["slot_id"]), "reason": member_block})
		_battle.call("doctor_discard", unit)
		return false
	job["unit"] = weakref(unit)
	job["phase"] = "landing"
	job["left"] = float(ledger.roster.deployment.get("drop_seconds", 0.2))
	_drop_in(unit)
	return true

## 落地第二步：实体已可动，此刻才提交事务，并写编队 meta、唯一改令入口与执行层契约。
## 失败只返回 false，实体的移除统一交给 _cancel_job（它负责 doctor_discard 与释放预留，避免重复扣除累计出兵数）。
func _finish_landing(job: Dictionary) -> bool:
	var ref: WeakRef = job.get("unit") as WeakRef
	var unit: Chapter4Unit = ref.get_ref() as Chapter4Unit if ref != null else null
	if unit == null or not is_instance_valid(unit):
		return false
	var members: Array[String] = job["members"] as Array[String]
	var definition: Dictionary = ledger.roster.definition(str(job["definition_id"]))
	var expected: int = members.size()
	var leader: Enemy = null
	var guards: int = 0
	if bool(job["boss"]):
		leader = unit.get("boss") as Enemy
		guards = expected - 1
	else:
		var slot_index: int = int(definition["leader_slot"])
		leader = unit.members[slot_index] if slot_index < unit.members.size() else null
	if leader == null:
		return false
	var ids: Array = []
	for member: Enemy in unit.members:
		ids.append(member.get_instance_id())
	var formation_id: int = unit.get_instance_id()
	for id: Variant in ids:
		_member_formation[int(id)] = formation_id
	if not ledger.commit(int(job["reservation"]), formation_id, ids, leader.get_instance_id(), guards, placement.region_of(job["point"] as Vector2), str(job["plan_type"])):
		for id: Variant in ids:
			_member_formation.erase(int(id))
		return false
	_units[formation_id] = {"unit": weakref(unit), "leader": weakref(leader)}
	_formation_spawn_seq[formation_id] = _downed_seq
	unit.set_meta(&"doctor_formation", true)
	unit.set_meta(&"doctor_slot", str(job["slot_id"]))
	if mode == "takeover":
		## 接管插曲部署的编队按配置降低掉率，房间倍率照常相乘。
		unit.set_meta(&"pickup_drop_scale", Chapter4Rewards.takeover_drop_scale())
	## 改令必须走唯一入口：非夺回命令要清空旧的独占夺回权限（chapter4_unit.gd 的 can_recapture_gate 语义）。
	_set_order(unit, str(job["order"]), str(job["gate"]), job["order_point"] as Vector2)
	_wake_unit(unit)
	if str(job["definition_id"]) == "flag":
		_attach_flag(leader)
	if str(job["definition_id"]) == "texas" and leader.has_signal(&"skill_started"):
		_link_texas(leader, formation_id)
	var marker: DeployGhost = (job["marker"] as WeakRef).get_ref() as DeployGhost
	if marker != null:
		marker.queue_free()
	decision_log.append({"time": ledger.time, "event": "landed", "slot": str(job["slot_id"]), "plan": str(job["plan_type"]), "point": job["point"]})
	_trim_log()
	return true

## 取消事务：释放预留、撤去部署虚影、撤回尚未说出的台词；
## landing 相位已生成的实体必须一并移除，否则接管到期/终局取消会留下幽灵编队。
func _cancel_job(job: Dictionary, reason: String) -> void:
	var unit_ref: WeakRef = job.get("unit") as WeakRef
	var landing: Chapter4Unit = unit_ref.get_ref() as Chapter4Unit if unit_ref != null else null
	if landing != null and is_instance_valid(landing):
		_battle.call("doctor_discard", landing)
	job.erase("unit")
	ledger.cancel(int(job["reservation"]), reason)
	if reason in ["spawn_failed", "occupied", "budget", "red_zone", "narrow", "footprint", "unreachable", "bounds"]:
		_rejected_landings.append({"definition": str(job["definition_id"]), "point": job["point"], "until": ledger.time + (30.0 if reason == "spawn_failed" else 8.0)})
		while _rejected_landings.size() > 64:
			_rejected_landings.remove_at(0)
	var marker: DeployGhost = (job["marker"] as WeakRef).get_ref() as DeployGhost
	if marker != null:
		marker.queue_free()
	if dialogue != null:
		dialogue.call("retract", str(job["key"]))
	decision_log.append({"time": ledger.time, "event": "cancelled", "slot": str(job["slot_id"]), "reason": reason})
	_trim_log()

## 虚影变实体：成员从虚影悬停高度半透明落地并渐显，落地前冻结物理与攻击（不对落点造成无预警伤害）。
## 只负责外观与冻结；唤醒与提交由事务的 landing 计时驱动（_finish_landing），这里不自建计时器。
func _drop_in(unit: Chapter4Unit) -> void:
	var drop: float = float(ledger.roster.deployment.get("drop_seconds", 0.2))
	var grace: float = float(ledger.roster.deployment.get("landing_grace", 0.15))
	for member: Enemy in unit.members:
		member.set_physics_process(false)
		if member is Chapter4Actor:
			member.set("_attack_left", drop + grace)
		var sprite: AnimatedSprite2D = member.get("animated_sprite") as AnimatedSprite2D
		if sprite != null:
			var rest: Vector2 = sprite.position
			sprite.position = rest + Vector2(0, -DeployGhost.HOVER)
			sprite.modulate.a = DeployGhost.ALPHA
			var tween: Tween = member.create_tween()
			tween.tween_property(sprite, "position", rest, drop).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tween.parallel().tween_property(sprite, "modulate:a", 1.0, drop)

## 落地动画结束：恢复整队物理处理（实例已释放或已入队删除则跳过）。
func _wake_unit(unit: Chapter4Unit) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	for member: Enemy in unit.members:
		if is_instance_valid(member) and not member.is_queued_for_deletion():
			member.set_physics_process(true)

## ===== 回费单位 =====

## 执旗手旗帜：最小补充的旗杆与旗面，挂在真实执旗手身上随其移动与释放。
func _attach_flag(leader: Enemy) -> void:
	var flag: FlagMark = FlagMark.new()
	flag.name = "DoctorFlag"
	flag.color = FLAG_COLOR
	leader.add_child(flag)
	_flag_marks[leader.get_instance_id()] = weakref(flag)

## 执旗手一次回费：旗面闪光与费用菱形。
func _flag_pulse(formation_id: int, applied: float) -> void:
	var leader: Node = _leader(formation_id)
	if leader == null:
		return
	var ref: WeakRef = _flag_marks.get(leader.get_instance_id()) as WeakRef
	var flag: FlagMark = ref.get_ref() as FlagMark if ref != null else null
	if applied > 0.0:
		if flag != null:
			flag.pulse(applied)
		if hud != null:
			hud.call("note_income", "执旗手", applied)

## 德克萨斯真实技能开始即 +12；同一实例只连接一次。
func _link_texas(boss: Node, formation_id: int) -> void:
	var boss_id: int = boss.get_instance_id()
	if _texas_links.has(boss_id):
		return
	_texas_links[boss_id] = formation_id
	boss.connect(&"skill_started", _on_texas_skill)

## 德克萨斯 skill_started：按实例与施放序号去重后入账。
func _on_texas_skill(boss: Node) -> void:
	if not active or not is_instance_valid(boss):
		return
	var boss_id: int = boss.get_instance_id()
	if not _texas_links.has(boss_id):
		return
	_texas_casts[boss_id] = int(_texas_casts.get(boss_id, 0)) + 1
	var applied: float = ledger.texas_skill(int(_texas_links[boss_id]), "%d:%d" % [boss_id, int(_texas_casts[boss_id])])
	if applied > 0.0 and hud != null:
		hud.call("note_income", "德克萨斯", applied)

## ===== 决策 =====

## 一轮决策：建一次快照 -> 战果评估 -> 战略态势 -> 战术评分与选择 -> 前提复查 -> 沿已排序候选降级执行。
## 降级只在“本轮执行不了”（冷却/占用/无落点/无目标/前提失效）时发生；缺钱、缺额度与在途已满算主动攒费，保留费用不降级。
func _decide() -> void:
	if jobs.size() >= MAX_INFLIGHT_JOBS:
		return ## 在途已满：只跳过决策；倒地采样与账本推进在 step 里照常进行。
	map.clear_cache()
	var snapshot: Dictionary = _snapshot()
	_rear = snapshot.get("rear", Vector2(INF, INF)) as Vector2
	if mode == "boss":
		_announce_profile(profile.update(ledger.hp))
	if is_instance_valid(directives):
		directives.call("assess", snapshot)
	var previous: String = strategy.posture
	if strategy.update(snapshot, ledger):
		_on_posture_changed(previous)
	var plans: Array[Dictionary] = tactics.evaluate(snapshot, ledger, Callable(placement, "region_of"), strategy)
	if is_instance_valid(directives):
		directives.call("prioritize", plans)
	if mode != "boss":
		plans = tactics.restrict_roles(plans, ["boss"]) ## 接管只去掉Boss角色；中央救援等仍可用普通编制。
	var chosen: Dictionary = tactics.choose(plans, plan, ledger.time, rng)
	if chosen.is_empty():
		return
	if plan.is_empty() or int(chosen.get("id", -1)) != int(plan.get("id", -2)):
		_plan_serial += 1
		chosen["id"] = _plan_serial
		chosen["commit_until"] = ledger.time + 4.0
	plan = chosen
	## 前提复查（D05）：门权与计划命令不符时承诺作废，否则旧计划会一直占着第一名却永远执行不了。
	var stale: bool = not _plan_premise_ok(chosen, snapshot)
	if stale:
		plan["commit_until"] = 0.0
		_last_block = "stale"
	var attempts: Array[Dictionary] = []
	if not stale:
		attempts.append(chosen)
	if not (str(chosen.get("type", "")) == "save" or float(chosen.get("score", 0.0)) < DoctorTactics.SAVE_SCORE):
		var alternatives: Array[Dictionary] = []
		for candidate: Dictionary in plans:
			if is_same(candidate, chosen):
				continue
			if str(candidate.get("type", "")) == "save" or float(candidate.get("score", 0.0)) < DoctorTactics.SAVE_SCORE:
				continue
			alternatives.append(candidate)
		## 首选每轮复查，次选按得分顺序分批轮转：固定只试前两名会让第四名的合法推进永远轮不到。
		if not alternatives.is_empty():
			var count: int = mini(FALLBACK_LIMIT - attempts.size(), alternatives.size())
			for index: int in range(count):
				attempts.append(alternatives[(_fallback_offset + index) % alternatives.size()])
			_fallback_offset = (_fallback_offset + count) % alternatives.size()
	var started: bool = false
	var blocked: String = _last_block
	for candidate: Dictionary in attempts:
		var outcome: Dictionary = _next_runnable(candidate, snapshot)
		if bool(outcome.get("started", false)):
			started = true
			if not is_same(candidate, chosen):
				_explain(str(candidate["type"]), "首选不可执行（%s），降级到 %s" % [blocked, str(candidate["type"])], float(candidate.get("score", 0.0)))
			break
		blocked = _last_block
		if bool(outcome.get("keep_saving", false)):
			break
	if started:
		_fallback_offset = 0
		return
	if stale:
		_explain(str(plan["type"]), "计划前提已失效，本轮不执行")
	elif attempts.is_empty():
		_explain("save", "低分不硬填额度")
	elif _last_block in DoctorTactics.SAVE_BLOCKS:
		_explain("save", "全部候选不可执行，保留费用")

## 尝试执行一个候选计划，返回 {started, keep_saving}。
## keep_saving 为真表示本轮缺钱/缺额度/在途已满——属于主动攒费，不再往更低分的候选降级（否则会把“保存资源”改成乱花钱）。
func _next_runnable(candidate: Dictionary, snapshot: Dictionary) -> Dictionary:
	var type: String = str(candidate.get("type", ""))
	if type == "save" or float(candidate.get("score", 0.0)) < DoctorTactics.SAVE_SCORE:
		_last_block = "save"
		return {"started": false, "keep_saving": false}
	_last_block = ""
	var saving: int = 0
	if bool(snapshot.get("saving_boss", false)) and str(candidate.get("save_for", "")) != "boss":
		saving = int(snapshot.get("boss_price", 0))
	var report: Dictionary = tactics.pick_slots_report(candidate, ledger, saving, Callable(self, "allows"), profile)
	var picks: Array[String] = []
	picks.assign(report.get("slots", []))
	if picks.is_empty():
		_withdraw_for_emergency(candidate)
		if ledger.available_quota() <= 0 or type in ["central", "save_gate"]:
			_redirect_existing(candidate, snapshot)
		_last_block = str(report.get("reason", ""))
		if _last_block.is_empty():
			_last_block = "no_target"
		_explain(type, "无可用编制（" + _last_block + "）", float(candidate.get("score", 0.0)))
		return {"started": false, "keep_saving": _last_block in DoctorTactics.SAVE_BLOCKS}
	var target: Vector2 = candidate.get("goal", candidate["target"]) as Vector2
	## 两翼计划（包围 / 猎杀小队）原子提交：在途容量或总预算任一不足就整案不做，不留单翼孤军。
	if int(candidate.get("directions", 1)) >= 2 and picks.size() >= 2 and not _two_wing_ready(picks):
		_last_block = "inflight" if jobs.size() >= MAX_INFLIGHT_JOBS else "budget"
		_explain(type, "两翼预算或在途容量不足，不冒称包围", float(candidate.get("score", 0.0)))
		return {"started": false, "keep_saving": true}
	var chosen_points: Array[Vector2] = _allocate(candidate, picks)
	if chosen_points.is_empty():
		_last_block = "no_landing"
		_explain(type, "两个方向不能同时落地，不冒称包围", float(candidate.get("score", 0.0)))
		return {"started": false, "keep_saving": false}
	var started: int = 0
	for index: int in range(picks.size()):
		if not chosen_points[index].is_finite():
			_last_block = "no_landing"
			_explain(type, "无合法落点 " + picks[index], float(candidate.get("score", 0.0)))
			continue
		if _start_job(picks[index], candidate, chosen_points[index], target):
			started += 1
		elif started == 0 and _last_block in DoctorTactics.SAVE_BLOCKS:
			## 一单都没起且原因是缺钱/额度/在途已满：整个候选不可执行，保留费用不再降级。
			return {"started": false, "keep_saving": true}
	if started <= 0:
		return {"started": false, "keep_saving": false}
	if type == "decapitate":
		_last_decapitate = ledger.time
	_explain(type, "部署%d队" % started, float(candidate.get("score", 0.0)))
	return {"started": true, "keep_saving": false}

## 计划前提复查：计划带门时比对门权——defend/hold 要求门仍是我们的，recapture 要求门已被敌方攻陷。
## 不符即视为前提失效（承诺作废、允许本轮降级）；门已不在快照里（门权事件已清掉）同样算失效。
func _plan_premise_ok(candidate: Dictionary, snapshot: Dictionary) -> bool:
	var gate_id: String = str(candidate.get("gate", ""))
	if gate_id.is_empty():
		return true
	var order: String = str(candidate.get("order", ""))
	if order not in ["defend", "hold", "recapture"]:
		return true
	for raw: Variant in snapshot.get("gates", []) as Array:
		var gate: Dictionary = raw as Dictionary
		if str(gate.get("id", "")) != gate_id:
			continue
		var captured: bool = bool(gate.get("captured", false))
		return captured if order == "recapture" else not captured
	return false

## 本批其它在途事务的演员数与编队数（exclude 为本次要提交的单，不算自己）。
## landing 相位的实体已经在场上、也被 _hostile_counts 数到，这里只用于“将要再发几单”的余量判断。
func _inflight_totals(exclude: Dictionary = {}) -> Dictionary:
	var actors: int = 0
	var formations: int = 0
	for job: Dictionary in jobs:
		if not exclude.is_empty() and is_same(job, exclude):
			continue
		if str(job.get("phase", "")) == "landing":
			continue
		actors += (job["members"] as Array).size()
		formations += 1
	return {"actors": actors, "formations": formations}

## 在途事务闸门：每次 _start_job 之前都要复查（一轮内可以连发两单，只在每轮入口判会到三单在途）。
func _job_gate() -> bool:
	return jobs.size() < MAX_INFLIGHT_JOBS

## 两翼计划的整体预检：两翼编队数与演员数一次性核对在途容量与全场敌方预算。
func _two_wing_ready(picks: Array[String]) -> bool:
	if jobs.size() + picks.size() > MAX_INFLIGHT_JOBS:
		return false
	var actors: int = 0
	for slot_id: String in picks:
		var definition_id: String = str(ledger.slot(slot_id).get("definition_id", ""))
		actors += ledger.roster.roster(definition_id).size()
	var others: Dictionary = _inflight_totals()
	return bool(_battle.call("doctor_budget_fits", actors, int(others["actors"]), int(others["formations"]) + 1))

## 画像宣告：后验刚启用时先说“看清打法”；主打法维度变化时说对应针对台词（每种只在变化时说一次）。
func _announce_profile(just_read: bool) -> void:
	var lines: Dictionary = ledger.roster.dialogue.get("profile", {}) as Dictionary
	var dominant: String = profile.dominant()
	var text: String = ""
	if just_read:
		text = str(ledger.roster.dialogue.get("profile_read", ""))
		decision_log.append({"time": ledger.time, "event": "profile", "plan": dominant, "note": "后验启用"})
		_trim_log()
	if not dominant.is_empty() and dominant != _profile_said:
		_profile_said = dominant
		text = (text + str(lines.get(dominant, ""))).strip_edges()
		decision_log.append({"time": ledger.time, "event": "profile", "plan": dominant, "note": "主打法"})
		_trim_log()
	if dialogue != null and not text.is_empty():
		dialogue.call("say", text, 1, "profile", false)

## 态势切换：博士宣告新态势；转入决战即放弃长期经营，撤回全部执旗手（已落地与在途都撤）回收费用与额度。
func _on_posture_changed(previous: String) -> void:
	decision_log.append({"time": ledger.time, "event": "posture", "plan": strategy.posture, "note": "%s -> %s" % [previous, strategy.posture]})
	_trim_log()
	if dialogue != null:
		dialogue.call("say", str((ledger.roster.dialogue.get("posture", {}) as Dictionary).get(strategy.posture, "")), 1, "posture", false)
	if strategy.posture != "decisive":
		return
	for key: Variant in _units.keys():
		if str((ledger.formations.get(int(key), {}) as Dictionary).get("definition_id", "")) == "flag":
			withdraw_formation(int(key))
	## 在途旗队同样要撤：只撤已落地的话，预警中的旗队仍会按经营落地，继续占用额度与槽位。
	for job: Dictionary in jobs.duplicate():
		if str(job.get("definition_id", "")) == "flag":
			_cancel_job(job, "decisive")
			jobs.erase(job)

## 据点与路线分配：两路战术取夹角足够大的两处落点；两翼做不到就整案放弃（不冒称包围、不留单翼孤军）。
## directions >= 2 的计划（包围 encircle 与猎杀小队 hunt_squad 同为两翼）一律原子提交。
func _allocate(current: Dictionary, picks: Array[String]) -> Array[Vector2]:
	var points: Array[Vector2] = []
	if int(current.get("directions", 1)) >= 2:
		points = _encircle_points(picks, current)
		if points.size() >= 2:
			for index: int in range(2, picks.size()):
				points.append(_landing_for(picks[index], current, Vector2.ZERO, points))
			return points
		return []
	for index: int in range(picks.size()):
		points.append(_landing_for(picks[index], current, Vector2.ZERO, points))
	return points

## 包围：六个方向各找合法落点，取夹角最大且不小于90°的一对；只有同时成立才返回两个点。
func _encircle_points(picks: Array[String], current: Dictionary) -> Array[Vector2]:
	var result: Array[Vector2] = []
	if picks.size() < 2:
		return result
	var target: Vector2 = current["target"] as Vector2
	var first: Array[Vector2] = []
	var second: Array[Vector2] = []
	for step: int in range(6):
		var direction: Vector2 = Vector2.RIGHT.rotated(TAU * float(step) / 6.0)
		first.append(_landing_for(picks[0], current, direction, []))
		second.append(_landing_for(picks[1], current, direction, []))
	## 有道路图时先找沿不同路段抵达目标的一对（真两路，夹角≥60°）；目标只有一个路口可进时退回90°直线判定。
	if map.ready():
		result = _pair_points(first, second, target, 60.0, true)
	if result.is_empty():
		result = _pair_points(first, second, target, 90.0, false)
	return result

## 从两组候选中取夹角最大且超过门槛的一对；keyed 时两点还须沿道路从不同路段接近目标。
func _pair_points(first: Array[Vector2], second: Array[Vector2], target: Vector2, min_degrees: float, keyed: bool) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var best: float = deg_to_rad(min_degrees) - 0.001
	for a: Vector2 in first:
		for b: Vector2 in second:
			if not a.is_finite() or not b.is_finite() or a.distance_to(b) < 48.0:
				continue
			if keyed and map.approach_key(a, target) == map.approach_key(b, target):
				continue
			var angle: float = absf(target.direction_to(a).angle_to(target.direction_to(b)))
			if angle > best:
				best = angle
				result = [a, b]
	return result

## 为一个槽找合法落点（按站位、方向锥、距离带、地面可达），并避开本轮已选落点。
## 贴脸：围着计划目标附近的我方单位落在 FACE_BAND 内；后排：落在该单位背向计划目标（重合时背向博士后方）一侧的 REAR_BAND 内，
## 该侧无点再放开方向；阵线与后方：按计划距离带围着目标落。包围给定方向时各站位都服从该方向。
func _landing_for(slot_id: String, current: Dictionary, direction: Vector2, taken: Array[Vector2]) -> Vector2:
	var definition: Dictionary = ledger.roster.definition(str(ledger.slot(slot_id)["definition_id"]))
	var target: Vector2 = current["target"] as Vector2
	var stance: String = str(definition.get("position", "line"))
	if stance not in ["face", "rear"]:
		return _landing_near(definition, target, _distance_band(str(current["type"]), bool(definition.get("is_boss", false))), direction, taken, target)
	var anchor: Vector2 = _contact_near(target)
	if stance == "face":
		return _landing_near(definition, anchor, FACE_BAND, direction, taken, target)
	if direction == Vector2.ZERO:
		## 后排要落在争夺地之外（floor5.md:77 “该单位背向计划目标一侧”）：back 为计划目标时取“从目标指向锚点”，
		## 即锚点背向争夺地的一侧；锚点几乎贴在目标上时才退回“锚点背向博士后方”。
		var away: Vector2 = Vector2.ZERO
		if anchor.distance_to(target) > 24.0:
			away = target.direction_to(anchor)
		elif _rear.is_finite() and anchor.distance_to(_rear) > 1.0:
			away = anchor.direction_to(_rear)
		if away.length() > 0.01:
			var behind: Vector2 = _landing_near(definition, anchor, REAR_BAND, away, taken, target)
			if behind.is_finite():
				return behind
	return _landing_near(definition, anchor, REAR_BAND, direction, taken, target)

## 在锚点的距离带内按方向锥取合法落点，并避开本轮已选落点；goal 为地面可达校验的任务目标。
## 地面编队优先取到锚点走路距离不超过距离带上限×1.8（+64px）的点，免得隔墙落地后绕远；都不满足时退回首个合法点。
func _landing_near(definition: Dictionary, anchor: Vector2, spacing: Vector2, direction: Vector2, taken: Array[Vector2], goal: Vector2) -> Vector2:
	var members: int = (definition.get("roster", []) as Array).size()
	var air: bool = str(definition.get("placement", "")) == "air"
	var boss: bool = bool(definition.get("is_boss", false))
	var options: Array[Vector2] = placement.near(anchor, spacing.x, spacing.y, 10, direction)
	options.append_array(placement.near(anchor, spacing.y, spacing.y * 1.6, 6, direction))
	var road_limit: float = spacing.y * ROAD_SLACK + 64.0
	var fallback: Vector2 = Vector2(INF, INF)
	for point: Vector2 in options:
		var clear: bool = true
		for other: Vector2 in taken:
			clear = clear and (not other.is_finite() or other.distance_to(point) > DoctorPlacement.footprint(members, boss) * 2.0)
		if clear and _landing_available(str(definition["id"]), point, members, boss) and placement.final_check(point, members, air, boss, goal).is_empty():
			if air or not map.ready() or map.road_distance(point, anchor) <= road_limit:
				return point
			if not fallback.is_finite():
				fallback = point
	return fallback

## 贴脸／后排的锚点：计划目标 CONTACT_REACH 内最近的站立队员，其次我方小兵；都不在附近时取目标本身。
func _contact_near(target: Vector2) -> Vector2:
	for group: StringName in [&"player", &"chapter4_support"]:
		var best: Vector2 = Vector2(INF, INF)
		var best_distance: float = CONTACT_REACH
		for node: Node in get_tree().get_nodes_in_group(group):
			if not node is Node2D or node.get("is_dead") == true or node.get("is_downed") == true:
				continue
			var distance: float = (node as Node2D).global_position.distance_to(target)
			if distance <= best_distance:
				best_distance = distance
				best = (node as Node2D).global_position
		if best.is_finite():
			return best
	return target

## 失败落点按编制短暂退避；在途编队预留完整占地，防止两个预警落在同处后互相阻塞。
func _landing_available(definition_id: String, point: Vector2, members: int, boss: bool) -> bool:
	for rejected: Dictionary in _rejected_landings.duplicate():
		if float(rejected["until"]) <= ledger.time:
			_rejected_landings.erase(rejected)
		elif str(rejected["definition"]) == definition_id and (rejected["point"] as Vector2).distance_to(point) < 24.0:
			return false
	for job: Dictionary in jobs:
		var clearance: float = DoctorPlacement.footprint(members, boss) + DoctorPlacement.footprint((job["members"] as Array).size(), bool(job["boss"]))
		if (job["point"] as Vector2).distance_to(point) < clearance:
			return false
	return true

## 主动撤回完整编队：账本先原子歼灭与返费，再移除场上演员；不触发击杀奖励或死亡技能。
func withdraw_formation(formation_id: int) -> bool:
	if not active:
		return false
	var unit: Chapter4Unit = _unit(formation_id)
	var record: Dictionary = ledger.formations.get(formation_id, {}) as Dictionary
	if unit == null or record.is_empty() or bool(record["routed"]) or bool(record["departed"]):
		return false
	var applied: float = ledger.withdraw(formation_id)
	_units.erase(formation_id)
	unit.remove_meta(&"doctor_order")
	_battle.call("doctor_discard", unit, false)
	_dirty = true
	if hud != null and applied > 0.0:
		hud.call("note_income", "撤回", applied)
	decision_log.append({"time": ledger.time, "event": "withdrawn", "slot": str(record["slot_id"]), "refund": applied})
	_trim_log()
	return true

## 紧急救门额度不足时回收远处重伤编队；整队至少作战8秒且总生命低于三成，避免部署后立即撤回循环。
func _withdraw_for_emergency(current: Dictionary) -> bool:
	if ledger.available_quota() > 0 or str(current.get("type", "")) not in ["central", "save_gate"]:
		return false
	var target: Vector2 = current["target"] as Vector2
	for key: Variant in _units.keys():
		var record: Dictionary = ledger.formations[int(key)] as Dictionary
		var unit: Chapter4Unit = _unit(int(key))
		if unit == null or str(record["definition_id"]) == "flag" or ledger.time - float(record["spawn_time"]) < 8.0 or unit.center().distance_to(target) < 320.0:
			continue
		var health: float = 0.0
		var capacity: float = 0.0
		for member: Enemy in unit.members:
			if is_instance_valid(member):
				capacity += float(member.max_hp)
				if not member.is_dead:
					health += float(member.current_hp)
		if capacity > 0.0 and health / capacity < 0.3:
			return withdraw_formation(int(key))
	return false

## 阵线与后方编制按计划类型取落点距离带：救门贴近门，远程压制离目标较远；贴脸与后排编制另按站位取带（见 _landing_for）。
func _distance_band(type: String, boss: bool) -> Vector2:
	match type:
		"central", "save_gate", "guard_income", "fortify", "fallback", "last_stand":
			return Vector2(24.0, 120.0)
		"screen", "ambush":
			return Vector2(0.0, 110.0)
		"flank":
			return Vector2(60.0, 160.0)
		"hunt_squad":
			return Vector2(120.0, 200.0)
		"snipe":
			return Vector2(140.0, 230.0)
		"intercept":
			return Vector2(100.0, 190.0)
		"recapture":
			return Vector2(48.0, 150.0)
		"economy", "regroup":
			return Vector2(0.0, 96.0)
		"encircle":
			return Vector2(120.0, 220.0)
		"red_raid":
			return Vector2(0.0, 140.0)
	return Vector2(140.0 if boss else 110.0, 240.0)

## 唯一改令入口：写 doctor_order meta，并同步执行层独占的夺回权限。
## chapter4_unit.gd 的 can_recapture_gate 一旦 response_gate_id 非空就只认那一扇门，因此非夺回命令必须清空它，
## 否则换令后旧门仍独占权限：在新门即使本来有资格也累计不了夺回，路过旧门反而生效。
func _set_order(unit: Chapter4Unit, order: String, gate_id: String, order_point: Vector2) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	unit.set_meta(&"doctor_order", {"mode": order, "point": order_point, "gate": gate_id})
	unit.response_gate_id = gate_id if order == "recapture" else ""

## 后排重调后的阵位：保持 REAR_BAND（150—230px）的射程间隔，不把计划目标当阵位——
## 附近无敌人时后排会一直走到目标点上，失去“远距离点名、不突入阵线”的站位语义。
func _support_standoff(unit_center: Vector2, anchor: Vector2) -> Vector2:
	if not anchor.is_finite() or unit_center.distance_to(anchor) < 1.0:
		return anchor
	var away: Vector2 = anchor.direction_to(unit_center)
	var spacing: float = clampf(unit_center.distance_to(anchor), REAR_BAND.x, REAR_BAND.y)
	return anchor + away * spacing

## 已落地编队的守门分布（gate -> 编队数）与该编队当前命令门（实例ID -> gate），供调兵核对来源驻防。
func _landed_garrison() -> Dictionary:
	var landed: Dictionary = {}
	var gates: Dictionary = {}
	for key: Variant in _units:
		var unit: Chapter4Unit = _unit(int(key))
		var record: Dictionary = ledger.formations.get(int(key), {}) as Dictionary
		if unit == null or record.is_empty() or bool(record["routed"]) or bool(record["departed"]):
			continue
		var order: Dictionary = unit.get_meta(&"doctor_order", {}) as Dictionary
		var gate: String = str(order.get("gate", ""))
		if gate.is_empty():
			continue
		landed[gate] = int(landed.get(gate, 0)) + 1
		gates[unit.get_instance_id()] = gate
	return {"landed": landed, "gates": gates}

## 额度满或无可用编制时，调动最近的现有编队前往计划目标（不处决旧队）。
## 三道硬门槛（D06）：目标门已有我方编队（已落地或在途）时整项跳过；已在去同一扇门的编队不重复下令；
## 来源门自身受压时不得把守军抽到低于 MIN_GATE_GARRISON（否则会为了救一侧而放弃另一侧）。
func _redirect_existing(current: Dictionary, snapshot: Dictionary) -> void:
	var target: Vector2 = current["target"] as Vector2
	if not target.is_finite():
		return
	var gate_id: String = str(current.get("gate", ""))
	var garrison: Dictionary = _landed_garrison()
	var landed: Dictionary = garrison["landed"] as Dictionary
	var ordered: Dictionary = garrison["gates"] as Dictionary
	var in_flight: Dictionary = {}
	for job: Dictionary in jobs:
		var job_gate: String = str(job.get("gate", ""))
		if not job_gate.is_empty():
			in_flight[job_gate] = int(in_flight.get(job_gate, 0)) + 1
	if not gate_id.is_empty() and (landed.has(gate_id) or in_flight.has(gate_id)):
		return ## 目标门已有我方编队（守军或在途赴援），不重复添兵。
	var threats: Dictionary = {}
	for raw: Variant in snapshot.get("gates", []) as Array:
		var gate: Dictionary = raw as Dictionary
		threats[str(gate.get("id", ""))] = DoctorTactics.gate_threat(gate)
	var best: Chapter4Unit = null
	var best_definition: String = ""
	var best_distance: float = INF
	for key: Variant in _units:
		var unit: Chapter4Unit = _unit(int(key))
		var record: Dictionary = ledger.formations.get(int(key), {}) as Dictionary
		if unit == null or record.is_empty() or bool(record["routed"]) or bool(record["departed"]):
			continue
		var definition_id: String = str(record["definition_id"])
		if definition_id == "flag":
			continue ## 只调已落地且非旗手的编队。
		var source: String = str(ordered.get(unit.get_instance_id(), ""))
		if not source.is_empty() and source == gate_id:
			continue ## 已经在去这扇门，不重复下令。
		if not source.is_empty() and float(threats.get(source, 0.0)) >= GUARD_THREAT and int(landed.get(source, 0)) - 1 < MIN_GATE_GARRISON:
			continue ## 来源门自身受压：这是它仅剩的守军，抽走等于放弃那一侧。
		var distance: float = unit.center().distance_to(target)
		if distance < best_distance:
			best_distance = distance
			best = unit
			best_definition = definition_id
	if best == null:
		return
	var order: String = _order_for(ledger.roster.position(best_definition), str(current.get("order", "attack")))
	## 后排重调也保持射程间隔：直接把计划目标当阵位会让炮兵走到争夺点上。
	var order_point: Vector2 = _support_standoff(best.center(), target) if order == "support" else target
	_set_order(best, order, gate_id, order_point)
	_explain(str(current["type"]), "调动现有编队")

## 本轮唯一快照：门、我方分布、孤立目标、前线、后方、博士编队与回费单位，以及态势需要的小队位置、护卫、倒地与援军集群。
func _snapshot() -> Dictionary:
	var friendlies: Array[Node2D] = []
	var players: Array[Node2D] = []
	var supports: Array[Node2D] = []
	var downed: int = 0
	for node: Node in get_tree().get_nodes_in_group(&"player"):
		if node is Node2D and node.get("is_downed") == true:
			downed += 1
		elif node is Node2D and node.get("is_dead") != true:
			players.append(node as Node2D)
			friendlies.append(node as Node2D)
	for node: Node in get_tree().get_nodes_in_group(&"chapter4_support"):
		if node is Node2D and node.get("is_dead") != true:
			friendlies.append(node as Node2D)
			supports.append(node as Node2D)
	var squad_center: Vector2 = Vector2(INF, INF)
	var escort: float = 0.0
	if not players.is_empty():
		var squad_sum: Vector2 = Vector2.ZERO
		for player: Node2D in players:
			squad_sum += player.global_position
			escort += float(_count_near(supports, player.global_position, 128.0))
		squad_center = squad_sum / float(players.size())
		escort /= float(players.size())
	## 截击目标：离队员200像素以外、140像素内成团最多的我方小兵（至少4人）。
	var cluster: Vector2 = Vector2(INF, INF)
	var cluster_size: int = 3
	for support: Node2D in supports:
		if _count_near(players, support.global_position, 200.0) > 0:
			continue
		var crowd: int = _count_near(supports, support.global_position, 140.0)
		if crowd > cluster_size:
			cluster_size = crowd
			cluster = support.global_position
	var center: Vector2 = Vector2(INF, INF)
	if not friendlies.is_empty():
		var sum: Vector2 = Vector2.ZERO
		for actor: Node2D in friendlies:
			sum += actor.global_position
		center = sum / float(friendlies.size())
	var doctor_points: Array[Vector2] = []
	var engaged: Array[Vector2] = []
	var rear_live: int = 0
	var flags_live: int = 0
	var flags_remnant: int = 0
	var threatened: Array[Vector2] = []
	var pending_members: Dictionary = {}
	var pending_groups: Dictionary = {}
	for key: Variant in _units:
		var unit: Chapter4Unit = _unit(int(key))
		if unit == null:
			continue
		var unit_center: Vector2 = unit.center()
		doctor_points.append(unit_center)
		var record: Dictionary = ledger.formations.get(int(key), {}) as Dictionary
		var definition_id: String = str(record.get("definition_id", ""))
		if ledger.roster.position(definition_id) == "rear":
			rear_live += 1
		var order: Dictionary = unit.get_meta(&"doctor_order", {}) as Dictionary
		var order_gate: String = str(order.get("gate", ""))
		if not order_gate.is_empty():
			pending_members[order_gate] = int(pending_members.get(order_gate, 0)) + unit.alive_members().size()
			pending_groups[order_gate] = int(pending_groups.get(order_gate, 0)) + 1
		var near: int = _count_near(friendlies, unit_center, 140.0)
		if definition_id == "flag":
			## 残队仍占槽（floor5.md:71 的既定设计），但队长已死就不再产费，两者必须分开报。
			if bool(record.get("leader_dead", false)):
				flags_remnant += 1
			else:
				flags_live += 1
			if near >= 2:
				threatened.append(unit_center)
		elif near >= 3:
			engaged.append(unit_center)
	for job: Dictionary in jobs:
		var job_definition: String = str(job["definition_id"])
		if job_definition == "flag":
			flags_live += 1 ## 在途旗队已经占住槽位、落地即产费，按“能产费”计入，避免重复补旗。
		if ledger.roster.position(job_definition) == "rear":
			rear_live += 1 ## 后排赴援的在途编队同样算后排已有人，火力支援战术不再重复生成。
		var job_gate: String = str(job.get("gate", ""))
		if not job_gate.is_empty():
			pending_members[job_gate] = int(pending_members.get(job_gate, 0)) + (job["members"] as Array).size()
			pending_groups[job_gate] = int(pending_groups.get(job_gate, 0)) + 1
	var hostiles: Array[Node2D] = []
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		if node is Node2D and node.get("is_dead") != true:
			hostiles.append(node as Node2D)
	var gates: Array[Dictionary] = []
	var rear: Vector2 = Vector2(INF, INF)
	var rear_x: float = -INF
	for raw: Variant in _battle.get("doors") as Array:
		var door: Chapter4Door = raw as Chapter4Door
		if door == null or not door.initial_blue:
			continue
		var point: Vector2 = door.global_position + door.spawn_offset
		var central: bool = door.gate_id == str(ledger.roster.gates.get("central_gate", "Blue6"))
		gates.append({"id": door.gate_id, "captured": door.captured, "central": central, "point": point,
			"progress": door.support_progress / float(maxi(door.capture_required, 1)),
			"friendly_near": _count_near(friendlies, door.global_position, 150.0), "doctor_near": _count_points(doctor_points, door.global_position, 150.0),
			"doctor_pending": int(pending_members.get(door.gate_id, 0)), "doctor_pending_groups": int(pending_groups.get(door.gate_id, 0)),
			"hostile_near": _count_near(hostiles, door.global_position, 150.0)})
		if not door.captured and point.x > rear_x and _count_near(friendlies, point, 220.0) == 0:
			rear_x = point.x
			rear = point
	## 斩首冷却中不找目标；每轮只取一名落单队员，多人分散时不叠加多份斩首候选。
	var isolated: Array[Vector2] = []
	if ledger.time - _last_decapitate >= DECAPITATE_COOLDOWN:
		for player: Node2D in players:
			if _count_near(friendlies, player.global_position, 128.0) <= 1:
				isolated.append(player.global_position)
				break
	var open_reds: Array[Vector2] = []
	for zone: Dictionary in placement.red_zones:
		var red_point: Vector2 = zone["point"] as Vector2
		if _count_near(friendlies, red_point, float(zone["radius"]) + 120.0) == 0:
			open_reds.append(red_point + Vector2(float(zone["radius"]) + 24.0, 0.0))
	var front: Vector2 = Vector2(INF, INF)
	if center.is_finite():
		var nearest_gate: Vector2 = Vector2(INF, INF)
		var nearest: float = INF
		for gate: Dictionary in gates:
			var gap: float = map.road_distance(center, gate["point"] as Vector2)
			if not bool(gate["captured"]) and gap < nearest:
				nearest = gap
				nearest_gate = gate["point"] as Vector2
		front = map.point_along(center, nearest_gate, 0.45) if nearest_gate.is_finite() else center
	var boss_ready: bool = false
	var boss_price: int = 0
	for entry: Dictionary in ledger.slots:
		var definition_id: String = str(entry["definition_id"])
		if allows(definition_id) and ledger.roster.has_role(definition_id, "boss") and str(entry["state"]) == DoctorLedger.READY:
			var price: int = ledger.price_of(str(entry["slot_id"]))
			if boss_price == 0 or price < boss_price:
				boss_price = price
	boss_ready = boss_price > 0 and float(boss_price) <= ledger.available_cost() and ledger.available_quota() >= 7
	var saving_boss: bool = boss_price > 0 and not boss_ready and ledger.time > 45.0 and ledger.available_quota() >= 7 and ledger.available_cost() >= float(boss_price) * 0.6
	var recent: int = 0
	for loss: Dictionary in ledger.losses:
		if ledger.time - float(loss["time"]) <= RECENT_LOSS_WINDOW and float(loss["survived"]) < 25.0:
			recent += 1
	return {"time": ledger.time, "gates": gates, "friendly_center": center, "friendly_count": friendlies.size(), "front": front, "rear": rear,
		"flags_live": flags_live, "flags_remnant": flags_remnant, "flags_threatened": threatened, "engaged_front": engaged, "rear_live": rear_live,
		"isolated_players": isolated, "open_reds": open_reds, "boss_ready": boss_ready, "boss_price": boss_price,
		"saving_boss": saving_boss, "recent_losses": recent,
		"squad_center": squad_center, "escort": escort, "downed_players": downed, "hp_ratio": float(ledger.hp) / 100.0,
		"support_cluster": cluster, "support_cluster_size": cluster_size if cluster.is_finite() else 0,
		"deep_x": 520.0, "map": map}

## 半径内的活体数。
func _count_near(actors: Array[Node2D], point: Vector2, radius: float) -> int:
	var count: int = 0
	for actor: Node2D in actors:
		if is_instance_valid(actor) and actor.global_position.distance_to(point) <= radius:
			count += 1
	return count

## 半径内的点数。
func _count_points(points: Array[Vector2], point: Vector2, radius: float) -> int:
	var count: int = 0
	for entry: Vector2 in points:
		if entry.distance_to(point) <= radius:
			count += 1
	return count

## 决策解释日志（定长）。score 为空时取当前主计划的分数；降级到次选时传入该候选自己的分数。
func _explain(type: String, note: String, score: Variant = null) -> void:
	var value: float = float(plan.get("score", 0.0)) if score == null else float(score)
	decision_log.append({"time": ledger.time, "event": "plan", "plan": type, "note": note, "score": value})
	_trim_log()

## 日志定长，超长战斗不无限增长。
func _trim_log() -> void:
	while decision_log.size() > 64:
		decision_log.remove_at(0)

## 部署虚影起点：HUD对应头像卡当前屏幕位置换算到世界坐标（相机移动时起点随之更新）；无HUD时返回无效点。
func _card_world(slot_id: String) -> Vector2:
	if hud == null or not is_instance_valid(hud) or _room == null:
		return Vector2(INF, INF)
	var screen: Vector2 = hud.call("card_screen_point", slot_id) as Vector2
	return _room.get_viewport().get_canvas_transform().affine_inverse() * screen

## 离房/终局：非战斗离场释放额度，不起冷却、不记损失。
func _exit_tree() -> void:
	for key: Variant in _units.keys():
		ledger.depart(int(key))
	_units.clear()
	_formation_spawn_seq.clear()

## 紧急调度沿用头像虚影，起点是原编队中心，不制造新编制。
func relocation_marker(figures: Array[Dictionary], origin: Vector2, target: Vector2) -> Node2D:
	var ghost: DeployGhost = DeployGhost.new()
	ghost.setup(figures, target, 2.4, func() -> Vector2: return origin)
	_room.add_child(ghost)
	return ghost

## ===== 表现节点 =====

## 部署虚影：从HUD待部署区对应头像卡拖出的半透明全队虚影，每名成员按落地后的编队偏移排开，
## 沿弧线飞到落点，队形与身高一起放大到实体尺寸；到点后悬停等待落地，落点被占时全队转暗。
## 只是表现：不画地面预警，不阻挡、不造成伤害；全队画在同一节点内，撤去本节点即全部清除。
class DeployGhost extends Node2D:
	const HOVER: float = 10.0 ## 到点后悬停离地高度，实体从这里落下。
	const ALPHA: float = 0.55 ## 虚影不透明度，实体以同一透明度接替后渐显。
	const ARC: float = 28.0 ## 飞行弧线最高抬升。
	var figures: Array[Dictionary] = [] ## 按名册顺序的成员虚影：face 素材首帧、offset 落地编队偏移、height 到点时世界身高。
	var target: Vector2 = Vector2.ZERO ## 落点（编队中心脚下）。
	var source: Callable = Callable() ## 返回HUD卡片当前世界坐标；无效时从落点上方飞入。
	var left: float = 1.0 ## 剩余飞行秒数（由指挥逐帧写入）。
	var total: float = 1.0 ## 总飞行秒数。
	var blocked: bool = false ## 落点被占，悬停等待。
	var _time: float = 0.0 ## 闪烁相位。
	var _order: Array[int] = [] ## 绘制顺序：脚下靠上的先画，靠下的盖在上面。

	## 记录全队外观与站位、落点、时长与起点来源，并立即放到起点。
	func setup(members: Array[Dictionary], point: Vector2, seconds: float, origin: Callable) -> void:
		figures = members
		_order.clear()
		for index: int in range(figures.size()):
			_order.append(index)
		_order.sort_custom(func(a: int, b: int) -> bool: return (figures[a]["offset"] as Vector2).y < (figures[b]["offset"] as Vector2).y)
		target = point
		left = seconds
		total = maxf(seconds, 0.01)
		source = origin
		z_index = 20
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		position = _start()

	## 虚影人数（与编队名册人数一致）。
	func figure_count() -> int:
		return figures.size()

	## 飞行进度 0..1（匀速，到点即落地，不在落点上方缓停）。
	func progress() -> float:
		return 1.0 - clampf(left / total, 0.0, 1.0)

	## 起点：HUD卡片对应的世界坐标；取不到时为落点正上方。
	func _start() -> Vector2:
		var origin: Vector2 = source.call() as Vector2 if source.is_valid() else Vector2(INF, INF)
		return origin if origin.is_finite() else target + Vector2(0.0, -120.0)

	## 起点每帧重取（相机跟随时虚影仍像从HUD拖出），沿弧线插值到落点上方悬停高度。
	func _process(delta: float) -> void:
		_time += delta
		var ratio: float = progress()
		var hover: Vector2 = target + Vector2(0.0, -HOVER)
		position = _start().lerp(hover, ratio) + Vector2(0.0, -sin(ratio * PI) * ARC)
		queue_redraw()

	## 半透明蓝色全队剪影：飞行中队形与身高由卡片大小一起放大到实体尺寸；落点被占时全队同样转暗；无素材时画简易剪影。
	func _draw() -> void:
		var ratio: float = progress()
		var grow: float = lerpf(0.5, 1.0, ratio)
		var alpha: float = (ALPHA * 0.6 if blocked else ALPHA) + 0.08 * sin(_time * 9.0)
		var tint: Color = Color(0.72, 0.86, 1.0, alpha)
		for index: int in _order:
			var figure: Dictionary = figures[index]
			var foot: Vector2 = (figure["offset"] as Vector2) * grow
			var size: float = float(figure["height"]) * grow
			var face: Texture2D = figure["face"] as Texture2D
			if face != null:
				var aspect: float = float(face.get_width()) / maxf(float(face.get_height()), 1.0)
				draw_texture_rect(face, Rect2(foot + Vector2(-size * aspect * 0.5, -size), Vector2(size * aspect, size)), false, tint)
			else:
				draw_circle(foot + Vector2(0.0, -size * 0.75), size * 0.22, tint)
				draw_rect(Rect2(foot + Vector2(-size * 0.2, -size * 0.55), Vector2(size * 0.4, size * 0.55)), tint)

## 执旗手旗帜：竖杆与方形旗面，回费时短暂发亮。
class FlagMark extends Node2D:
	var color: Color = Color.WHITE ## 旗面颜色。
	var _glow: float = 0.0 ## 回费闪光剩余。
	var _time: float = 0.0 ## 飘动相位。

	## 回费闪光。
	func pulse(_amount: float) -> void:
		_glow = 0.5

	## 飘动与闪光衰减。
	func _process(delta: float) -> void:
		_time += delta
		_glow = maxf(0.0, _glow - delta)
		queue_redraw()

	## 旗杆在角色背后左上，方旗外缘随时间轻摆。
	func _draw() -> void:
		var top: Vector2 = Vector2(-5, -30)
		draw_line(Vector2(-5, -6), top, Color(0.85, 0.85, 0.8), 1.0)
		var wave: float = sin(_time * 6.0) * 1.0
		var face: Color = color.lightened(_glow)
		draw_colored_polygon(PackedVector2Array([top, top + Vector2(10, wave), top + Vector2(10, 8 + wave), top + Vector2(0, 8)]), face)
		draw_line(top + Vector2(0, 4), top + Vector2(10, 4 + wave), face.lightened(0.45), 1.0)
		if _glow > 0.0:
			var center: Vector2 = top + Vector2(6, -5.0 - 16.0 * (0.5 - _glow))
			var gem: PackedVector2Array = PackedVector2Array([center + Vector2.UP * 4, center + Vector2.RIGHT * 4,
				center + Vector2.DOWN * 4, center + Vector2.LEFT * 4])
			draw_colored_polygon(gem, Color(0.38, 0.95, 1.0, _glow * 2.0))
			draw_rect(Rect2(center - Vector2.ONE, Vector2(2, 2)), Color(0.04, 0.18, 0.25, _glow * 2.0))
