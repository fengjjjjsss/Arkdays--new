## ===== 第五层 P2：门战调度、敌援、堡垒卫队与我方援军回归（工具战场） =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_battle.gd
extends SceneTree

const FIELD: String = "res://_tools/data/chapter5_tool_field.gd"
var _checks: int = 0
var _failures: int = 0
var _field: Script = null
var _room: Node2D = null
var _battle: Node = null

## 等待 autoload。
func _initialize() -> void:
	_run.call_deferred()

## 断言。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CHAPTER5_BATTLE_FAIL: " + label)

## 各场景独立重建工具战场。
func _run() -> void:
	_field = load(FIELD) as Script
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true})
	Engine.time_scale = 4.0
	var only: String = OS.get_environment("CHAPTER5_ONLY")
	for test: String in ["_test_opening_delay", "_test_garrison_and_waves", "_test_sorties", "_test_capture_events", "_test_fortress_event_and_wreck",
			"_test_same_frame_full_capture", "_test_budget_whole_batch", "_test_blocked_entrance", "_test_victories",
			"_test_supports", "_test_support_seed_snapshots", "_test_debug_skip", "_test_pause"]:
		if only.is_empty() or test.contains(only):
			await call(test)
	Engine.time_scale = 1.0
	if _room != null:
		_room.queue_free()
	for index: int in range(4):
		await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await process_frame
	print("CHAPTER5_BATTLE_RESULT: checks=%d failures=%d" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)

## 标准工具战场：三蓝（前沿/侧翼/纵深）一红、钢堡沙堡、纵深驻军；我方援军关闭（按需打开）。
func _setup(waves: Array = [], garrisons: Array = [], with_fortresses: bool = true, walls: Array = []) -> void:
	if _room != null:
		for index: int in range(30):
			await process_frame ## 让死亡动画与延迟掉落在旧房间内收尾，避免孤儿节点。
		_room.queue_free()
		await process_frame
		await process_frame
	_room = _field.call("build", self, walls) as Node2D
	_field.call("door", _room, "Blue0", Vector2i(20, 8), true, "front")
	_field.call("door", _room, "Blue1", Vector2i(40, 28), true, "flank", Vector2(0, -24))
	_field.call("door", _room, "Blue2", Vector2i(54, 18), true, "deep", Vector2(-24, 0))
	_field.call("door", _room, "Red0", Vector2i(4, 18), false)
	if with_fortresses:
		_field.call("fortress", _room, "F0", "steel", Vector2(480, 160))
		_field.call("fortress", _room, "F1", "sandstone", Vector2(736, 416), Vector2.UP)
	if waves.is_empty():
		waves = [_field.call("wave", {"Blue0": ["weak_squad_police4"], "Blue1": [], "Blue2": []}, "w1"),
			_field.call("wave", {"Blue0": [], "Blue1": ["weak_phalanx_ranged6"], "Blue2": []}, "w2"),
			_field.call("wave", {"Blue0": [], "Blue1": [], "Blue2": ["weak_squad_police4"]}, "w3")]
	if garrisons.is_empty():
		garrisons = [{"id": "G0", "template": "weak_phalanx_melee6", "roster": ["police_melee", "police_melee", "police_melee", "police_melee", "police_melee", "police_melee"], "seed": 11, "gate": "Blue2", "hold": [800, 290]}]
	_room.set("encounter", _field.call("encounter", waves, garrisons))
	await physics_frame
	_battle = _field.call("battle", _room)
	for door: Node in _room.get_children():
		if door is Chapter4Door:
			door.set("support_left", 100000.0)

## 推进战斗时间（不是帧数）。
func _advance(seconds: float) -> void:
	var target: float = float(_battle.get("battle_time")) + seconds
	var guard: int = 0
	while float(_battle.get("battle_time")) < target and guard < 20000 and not bool(_battle.get("completed")):
		await process_frame
		guard += 1

## 按来源取存活编队。
func _units(source: String) -> Array:
	var result: Array = []
	for unit: Node in _battle.get("units"):
		if is_instance_valid(unit) and str(unit.get_meta(&"chapter5_source", "")) == source and not (unit.call("alive_members") as Array).is_empty():
			result.append(unit)
	return result

## 杀光某来源。
func _kill_source(source: String) -> void:
	for unit: Node in _units(source):
		_field.call("kill", unit)

## 门节点。
func _door(id: String) -> Node:
	return _room.get_node(id)

## 开场等待：开战首帧敌我都不出现；敌方驻军与首波2秒后入场；我方没有开局编队，只等友门援军计时。
func _test_opening_delay() -> void:
	await _setup()
	_battle.set("opening_hostile_delay", 2.0)
	_battle.set("opening_support_delay", 5.0)
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	_check(_units("garrison").is_empty() and _units("wave").is_empty() and _units("initial").is_empty(), "nothing spawns on the battle's first frame")
	await _advance(1.5)
	_check(_units("garrison").is_empty() and _units("wave").is_empty(), "hostiles still wait before the opening delay")
	await _advance(1.0)
	_check(_units("garrison").size() == 1 and _units("initial").is_empty(), "garrison arrives after the hostile delay while allies still wait")
	await _advance(3.0)
	_check(_units("initial").is_empty(), "floor 5 has no opening friendly squads")

## 驻军开场一次、不属于第1波；驻军存活时活动波照常结束推进；活堡垒不挡第1波。
func _test_garrison_and_waves() -> void:
	await _setup()
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(1.5)
	_check(_units("garrison").size() == 1, "garrison spawned exactly once at battle start")
	_check(_units("wave").size() == 1, "wave 1 deploys while both fortresses are alive")
	_check(int(_battle.get("_current_wave_index")) == 0, "wave index 0 while wave 1 alive")
	_kill_source("wave")
	await _advance(2.5)
	_check(int(_battle.get("_current_wave_index")) == 1 and _units("wave").size() == 1, "wave 1 cleared -> wave 2 deploys although garrison and fortresses live")
	_check(_units("garrison").size() == 1, "garrison is not part of the wave batch")
	_kill_source("wave")
	await _advance(2.5)
	_kill_source("wave")
	await _advance(2.5)
	_check(int(_battle.get("_current_wave_index")) >= 3, "all planned waves consumed")
	_check(not bool(_battle.get("completed")), "no clear victory while garrison and fortresses remain")
	_check(int(_battle.call("hostile_target_count")) >= 3, "hostile targets count garrison plus two fortresses")

## 卫队：12 秒一批、只放一批；不进活动批次。
func _test_sorties() -> void:
	await _setup([_field.call("wave", {"Blue0": ["weak_squad_police4"], "Blue1": [], "Blue2": []}, "w1")])
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(11.0)
	_check(_units("fortress_sortie").size() == 0, "no sortie before 12s")
	await _advance(2.0)
	_check(_units("fortress_sortie").size() == 2, "each fortress releases its first guard batch at 12s")
	var first_batch: Array = _battle.get("_active_batch")
	for unit: Node in _units("fortress_sortie"):
		_check(not first_batch.has(unit), "fortress guard never joins the exclusive wave batch")
	_kill_source("wave")
	await _advance(3.0)
	_check(_units("fortress_sortie").size() == 2, "guards do not block wave completion")
	await _advance(50.0)
	_check(_units("fortress_sortie").size() == 2, "one guard batch per fortress, nothing at 32s")
	var steel: Node = _room.get_node("Fortress0")
	_check(int(steel.get("sorties_released")) == 1, "steel fortress released exactly one")

## 每门首次占领一份敌援；夺回再占不重复；反扑优先于下一波。
func _test_capture_events() -> void:
	await _setup([], [], false)
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(1.5)
	_field.call("capture", _door("Blue0"))
	await _advance(0.2)
	var log: Array = _battle.get("event_log")
	_check(log.size() == 1 and str(log[0]["key"]) == "capture:Blue0" and str(log[0]["action"]) == "queued", "first capture queues capture:Blue0")
	var queue: Array = _battle.get("response_queue")
	_check(queue.size() == 1 and queue[0]["templates"] == ["weak_squad_police4", "c5_strong_squad_hound_elite6"], "front gate normal response is P + D")
	_kill_source("wave")
	await _advance(2.5)
	_check(_units("enemy_gate_response").size() == 2, "response dispatched as a whole batch before the next wave")
	_check(int(_battle.get("_current_wave_index")) == 1 and _units("wave").is_empty(), "next wave waits while response batch is active")
	_door("Blue0").call("restore_enemy_control")
	await _advance(0.2)
	_field.call("capture", _door("Blue0"), 200000)
	await _advance(0.2)
	var captures: int = 0
	for entry: Dictionary in _battle.get("event_log"):
		if str(entry["key"]) == "capture:Blue0" and str(entry["action"]) == "queued":
			captures += 1
	_check(captures == 1, "recapture then re-capture does not trigger a second response")
	_kill_source("enemy_gate_response")
	await _advance(2.5)
	_check(_units("wave").size() == 1, "planned wave resumes after the response batch")

## 堡垒首次被毁：一次事件、一具残骸、停火且取消未释放卫队；残骸不阻下一波。
func _test_fortress_event_and_wreck() -> void:
	await _setup()
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(1.0)
	var steel: Node = _room.get_node("Fortress0")
	steel.call("_take_damage", 9999.0, null, &"direct")
	await _advance(0.2)
	var queued: Array = []
	for entry: Dictionary in _battle.get("event_log"):
		if str(entry["action"]) == "queued":
			queued.append(str(entry["key"]))
	_check(queued == ["fortress:F0"], "steel fortress death queues exactly fortress:F0")
	var queue: Array = _battle.get("response_queue")
	_check(not queue.is_empty() and queue[0]["templates"] == ["c5_strong_group_elite_car6"], "steel fortress normal response is T")
	_check(not bool(steel.call("can_sortie")), "destroyed fortress cancels unreleased guard batches")
	await _advance(2.0)
	var wrecks: Array = get_nodes_in_group(&"chapter5_wreck")
	_check(wrecks.size() == 1 and str(wrecks[0].get("kind")) == "fortress_steel" and is_equal_approx(float(wrecks[0].get("max_hp")), 50.0), "one persistent steel fortress wreck (50 HP)")
	wrecks[0].call("receive_wreck_damage", 80.0, &"direct", "player")
	await _advance(0.5)
	queued.clear()
	for entry: Dictionary in _battle.get("event_log"):
		if str(entry["action"]) == "queued":
			queued.append(str(entry["key"]))
	_check(queued == ["fortress:F0"], "clearing the wreck triggers no second event")
	_kill_source("wave")
	await _advance(2.5)
	_check(_units("enemy_fortress_response").size() == 1, "fortress response lands after the wave batch")
	var response: Node = _units("enemy_fortress_response")[0]
	_check(str(response.get("response_gate_id")).is_empty() and (response.get("checkpoint_route") as PackedVector2Array).size() == 1, "fortress response marches to the ruined fortress first")

## 同帧：堡垒死亡 + 最后一门被占 -> 不刷敌援，取消历史队列与卫队；清掉现存敌人后占领胜利。
func _test_same_frame_full_capture() -> void:
	await _setup([], [], true)
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(1.0)
	_field.call("capture", _door("Blue0"))
	await _advance(0.2)
	_field.call("capture", _door("Blue1"), 300000)
	await _advance(0.2)
	_check((_battle.get("response_queue") as Array).size() == 2, "two first-capture responses queued")
	_battle.set("enabled", false)
	_battle.set_process(false)
	_room.get_node("Fortress1").call("_take_damage", 9999.0, null, &"direct")
	_field.call("capture", _door("Blue2"), 400000)
	_battle.call("step", 1.0 / 60.0)
	_check(bool(_battle.get("full_capture_hold")), "last gate puts the battle on full-capture hold")
	_check((_battle.get("response_queue") as Array).is_empty(), "all unlanded responses cancelled")
	var cancelled: Array = []
	for entry: Dictionary in _battle.get("event_log"):
		if str(entry["action"]) == "cancelled":
			cancelled.append(str(entry["key"]))
	cancelled.sort()
	_check(cancelled == ["capture:Blue0", "capture:Blue1", "capture:Blue2", "fortress:F1"], "same-frame fortress death and last gate both cancelled: %s" % str(cancelled))
	_check(not bool(_room.get_node("Fortress0").call("can_sortie")), "surviving fortress guard requests cancelled")
	_check(not bool(_battle.get("completed")), "occupation waits for live garrison, wave and fortress")
	_battle.set("enabled", true)
	_battle.set_process(true)
	_kill_source("wave")
	_kill_source("garrison")
	_room.get_node("Fortress0").call("_take_damage", 9999.0, null, &"direct")
	await _advance(1.5)
	_check(bool(_battle.get("completed")) and str(_battle.get("completion_reason")) == "occupation", "occupation victory after clearing remaining hostiles")
	var actions: Array = []
	for entry: Dictionary in _battle.get("event_log"):
		if str(entry["key"]) == "fortress:F0":
			actions.append(str(entry["action"]))
	_check(actions == ["cancelled"], "fortress killed during hold does not queue a response")

## 预算：整批暂缓、不截断；空位出现后整批落地。
func _test_budget_whole_batch() -> void:
	await _setup([_field.call("wave", {"Blue0": ["weak_squad_police4"], "Blue1": ["weak_phalanx_ranged6"], "Blue2": []}, "w1")], [], false)
	var budget: Dictionary = _battle.get("budget")
	budget["hostile_actors"] = 14
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(2.0)
	_check(_units("wave").is_empty() and _units("garrison").size() == 1, "6 garrison + 10 wave > 14: whole wave waits")
	_kill_source("garrison")
	await _advance(2.0)
	_check(_units("wave").size() == 2, "wave deploys complete once budget frees")
	var actors: int = 0
	for unit: Node in _units("wave"):
		actors += (unit.call("alive_members") as Array).size()
	_check(actors == 10, "no roster member truncated")

## 入口被残骸堵死：反扑改选可达敌门；全部不可达时保留队列、不提前清敌胜利。
func _test_blocked_entrance() -> void:
	## 竖墙 x=44 只在 y16..19 留缺口；Blue1 关在 y=24 横墙围出的口袋里，口袋开口 x36..39。
	var walls: Array = [[44, 1, 1, 15], [44, 20, 1, 15], [34, 24, 2, 1], [40, 24, 4, 1], [34, 25, 1, 10]]
	await _setup([_field.call("wave", {"Blue0": [], "Blue1": [], "Blue2": []}, "w1")], [{"id": "G0", "template": "weak_squad_police4", "roster": ["police_melee"], "seed": 3, "gate": "", "hold": [200, 400]}], false, walls)
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(1.0)
	var pocket: Node2D = _wreck(Vector2(608, 392), Vector2(64, 16))
	await _advance(0.2)
	_field.call("capture", _door("Blue0"))
	await _advance(2.5)
	var log: Array = []
	for entry: Dictionary in _battle.get("event_log"):
		log.append(str(entry["key"]) + "/" + str(entry["action"]))
	_check(log.has("capture:Blue0/dispatched"), "response re-selects a reachable enemy gate: %s" % str(log))
	var response: Array = _units("enemy_gate_response")
	_check(not response.is_empty() and (response[0] as Node2D).global_position.distance_to(_door("Blue2").global_position) < 48.0, "nearer Blue1 is sealed by a wreck, response entered from Blue2")
	for unit: Node in response:
		_field.call("kill", unit)
	await _advance(2.0)
	var gap: Node2D = _wreck(Vector2(712, 288), Vector2(16, 64))
	await _advance(0.2)
	_field.call("capture", _door("Blue1"), 500000)
	_field.call("kill", _units("garrison")[0])
	await _advance(3.0)
	var blocked: bool = false
	for entry: Dictionary in _battle.get("event_log"):
		if str(entry["key"]) == "capture:Blue1" and str(entry["action"]) == "blocked":
			blocked = true
	_check(blocked and not (_battle.get("response_queue") as Array).is_empty(), "unreachable response stays queued (blocked)")
	_check(not bool(_battle.get("completed")), "no clear victory while a response is still queued")
	gap.call("receive_wreck_damage", 9999.0, &"direct", "support")
	pocket.call("receive_wreck_damage", 9999.0, &"direct", "support")
	await _advance(2.0)
	_check(_units("enemy_gate_response").size() == 2, "cleared wrecks reopen the route and the queued response lands")

## 测试用持久残骸。
func _wreck(point: Vector2, size: Vector2) -> Node2D:
	var wreck: Node2D = (load("res://scene/world/destructible_wreck.gd") as Script).new() as Node2D
	wreck.call("setup", "car", 999.0, size, null)
	wreck.position = point
	_room.add_child(wreck)
	return wreck

## 清敌胜利：波/反扑/卫队耗尽且驻军与堡垒都清掉后才胜利。
func _test_victories() -> void:
	await _setup([_field.call("wave", {"Blue0": ["weak_squad_police4"], "Blue1": [], "Blue2": []}, "w1")])
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(1.0)
	_kill_source("wave")
	_kill_source("garrison")
	await _advance(2.0)
	_check(not bool(_battle.get("completed")), "alive fortresses block clear victory")
	_room.get_node("Fortress0").call("_take_damage", 9999.0, null, &"direct")
	_room.get_node("Fortress1").call("_take_damage", 9999.0, null, &"direct")
	await _advance(2.0)
	_check(not bool(_battle.get("completed")) and not (_battle.get("_active_batch") as Array).is_empty(), "fortress responses still pending/landed keep the room open")
	for round_index: int in range(4):
		for source: String in ["enemy_fortress_response", "fortress_sortie", "wave"]:
			_kill_source(source)
		await _advance(2.5)
	_check(bool(_battle.get("completed")) and str(_battle.get("completion_reason")) == "clear", "clear victory once every hostile target is gone")
	_check(not get_nodes_in_group(&"chapter5_wreck").is_empty(), "persistent wrecks remain after victory and never block it")

## 我方：无开局编队；自然援军与第四层同一套抽取（默认三名小兵）；编队/演员双上限整队排队；来源标签；C051 只复制自然请求。
func _test_supports() -> void:
	await _setup([_field.call("wave", {"Blue0": ["weak_squad_police4"], "Blue1": [], "Blue2": []}, "w1")], [], false)
	var budget: Dictionary = _battle.get("budget")
	_check(not budget.has("initial_supports"), "floor-5 budgets carry no opening squad count")
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(0.2)
	_check(_units("initial").is_empty(), "no opening friendly squads")
	root.get_node("GameState").call("reset_run")
	_battle.call("_queue_support_round", Vector2(200, 300), true)
	var rolled: Array = _battle.get("_support_queue") as Array
	_check(rolled.size() == 1 and str(rolled[0]["template"]) == "support_placeholder" and rolled[0]["roster"] == ["support_placeholder", "support_placeholder", "support_placeholder"], "default floor-5 support is the floor-4 squad of three basic soldiers: %s" % str(rolled))
	rolled.clear()
	_check(is_equal_approx(float(_door("Red0").get("support_interval")), 16.0), "normal natural support interval 16s")
	_door("Red0").set("support_left", 0.05)
	_battle.set("support_duplicate_roll_source", func() -> float: return 0.0)
	var gs: Node = root.get_node("GameState")
	var natural: int = _units("natural_gate").size()
	await _advance(0.5)
	_check(_units("natural_gate").size() == natural + 1, "red gate natural support lands with natural_gate source")
	budget["support_formations"] = _battle.call("_team_count", "support")
	_battle.call("request_emergency_reinforcements")
	await _advance(0.3)
	var queue: Array = _battle.get("_support_queue")
	_check(queue.size() == 1 and str(queue[0]["source"]) == "beacon", "beacon request queues whole squad snapshot when formations are full")
	var snapshot: Array = (queue[0]["roster"] as Array).duplicate()
	budget["support_formations"] = 99
	await _advance(0.3)
	_check(_units("beacon").size() == 1 and (_units("beacon")[0].get("_roster") as Array) == snapshot, "queued beacon squad lands unchanged (no re-roll)")
	_check(int(_battle.get("support_duplicates")) == 0, "C051 never duplicates beacon/initial squads without the collectible")
	_check(gs != null, "GameState present")

## F1 跳波：只移除本活动批次；驻军/堡垒/持久残骸保留，不产生敌援或击杀结算。
func _test_debug_skip() -> void:
	await _setup()
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(1.0)
	_battle.call("force_complete_current_wave")
	await _advance(0.3)
	_check(_units("garrison").size() == 1, "skip keeps the garrison")
	_check(get_nodes_in_group(&"chapter5_fortress").size() == 2, "skip keeps both fortresses")
	_check((_battle.get("event_log") as Array).is_empty(), "skip triggers no hostile event")
	_check(int(_battle.get("_current_wave_index")) == 1, "skip advances exactly one wave")
	_battle.call("force_complete_current_wave")
	_battle.call("force_complete_current_wave")
	await _advance(1.0)
	_check(not bool(_battle.get("completed")), "skipping the last wave does not clear garrison/fortresses")
	_battle.call("debug_clear_room")
	await process_frame
	_check(bool(_battle.get("completed")) and str(_battle.get("completion_reason")) == "debug", "explicit clear-room dev action finishes the room")
	_check((_battle.get("event_log") as Array).is_empty(), "clear-room settles no fortress event")

## 暂停：场景树暂停时不推进战斗时钟、卫队或炮击。
func _test_pause() -> void:
	await _setup()
	_battle.call("_start_next_wave")
	_battle.set("enabled", true)
	await _advance(1.0)
	var before: float = float(_battle.get("battle_time"))
	var shots: int = int(_room.get_node("Fortress0").get("shots_fired"))
	paused = true
	for index: int in range(60):
		await process_frame
	_check(is_equal_approx(float(_battle.get("battle_time")), before), "paused tree freezes the battle clock")
	_check(int(_room.get_node("Fortress0").get("shots_fired")) == shots, "paused fortress does not fire")
	paused = false

## 我方请求冻结种子：自然／信标／C051均不消耗敌方随机源，排队与释放不重抽。
func _test_support_seed_snapshots() -> void:
	await _setup([], [], false)
	_battle.process_mode = Node.PROCESS_MODE_DISABLED
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	var enemy_rng: RandomNumberGenerator = _battle.get("_rng") as RandomNumberGenerator
	var series_rng: RandomNumberGenerator = _battle.get("support_rng") as RandomNumberGenerator
	var spawn_rng: RandomNumberGenerator = _battle.get("support_spawn_rng") as RandomNumberGenerator
	var before: int = enemy_rng.state
	var budget: Dictionary = _battle.get("budget")
	budget["support_formations"] = 0
	_battle.call("_queue_support_round", Vector2(200, 300), true)
	_battle.call("_queue_support_round", Vector2(200, 320), false)
	var queue: Array = _battle.get("_support_queue") as Array
	var snapshot: Array = queue.duplicate(true)
	_check(queue.size() == 2 and queue[0].has("seed") and queue[1].has("seed"), "natural and beacon freeze a seed at request")
	var queued_spawn_state: int = spawn_rng.state
	var queued_series_state: int = series_rng.state
	for index: int in range(5):
		_battle.call("_flush_support_queue")
	_check(queue == snapshot, "budget full leaves whole queued snapshots untouched")
	_check(spawn_rng.state == queued_spawn_state and series_rng.state == queued_series_state and enemy_rng.state == before, "blocked flush consumes no RNG")
	budget["support_formations"] = 99
	budget["support_actors"] = 99
	enemy_rng.randi() ## Simulate intervening hostile activity without touching request seeds.
	var changed_enemy: int = enemy_rng.state
	_battle.call("_flush_support_queue")
	_check(queue.is_empty(), "queued requests eventually land")
	for entry: Dictionary in snapshot:
		var landed: Array = _units(str(entry["source"]))
		_check(landed.size() == 1 and int(landed[0].get("_seed_value")) == int(entry["seed"]), str(entry["source"]) + " uses frozen seed after hostile activity")
		_check(landed.size() == 1 and (landed[0].get("_roster") as Array) == (entry["roster"] as Array), str(entry["source"]) + " keeps roster")
	_check(enemy_rng.state == changed_enemy and spawn_rng.state == queued_spawn_state and series_rng.state == queued_series_state, "landing consumes no enemy/series/spawn RNG")
	var owned: Dictionary = {"C051": 1}
	gs.set("collectibles", owned)
	_battle.set("support_duplicate_roll_source", func() -> float: return 0.0)
	_battle.call("_queue_support_round", Vector2(200, 340), true)
	var duplicates: Array = (_battle.get("_support_queue") as Array).duplicate(true)
	_check(duplicates.size() == 2 and duplicates[1]["source"] == "natural_gate_c051", "C051 creates one frozen duplicate")
	_check(duplicates.size() == 2 and duplicates[0]["roster"] == duplicates[1]["roster"], "C051 copies exact chosen roster")
	_check(duplicates.size() == 2 and duplicates[0]["seed"] != duplicates[1]["seed"], "C051 has independent frozen placement seed")
	var duplicate_state: int = spawn_rng.state
	_battle.call("_flush_support_queue")
	var copied: Array = _units("natural_gate_c051")
	_check(copied.size() == 1 and int(copied[0].get("_seed_value")) == int(duplicates[1]["seed"]), "C051 lands with its request seed")
	_check(spawn_rng.state == duplicate_state and enemy_rng.state == changed_enemy, "C051 flush does not consume RNG")
	gs.call("reset_run")
