## ===== 博士关底真实场景：空降事务、落点合法性、回滚与超时、门伤害胜负、百夫长、中央红门两轮、七波不判胜 =====
## Run with Godot --headless --path . --script res://_tools/tests/chapter5/test_chapter5_doctor_battle.gd
## 使用真实 chapter5_boss.tscn（直达试玩身份，不写玩家档案）；固定波在需要时暂停，避免与单项断言互相干扰。
extends "res://_tools/tests/support/test_harness.gd"

const BOSS: String = "res://scene/chapter5/chapter5_boss.tscn"
var gs: Node = null ## GameState。
var room: Node2D = null ## 当前博士房。
var battle: Node = null ## Chapter5DoctorBattle。
var doctor: Node = null ## 博士指挥（动态访问，避免命令行预编译角色链）。

## 单例就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 博士账本（纯逻辑，可静态类型）。
func ledger() -> DoctorLedger:
	return doctor.get("ledger") as DoctorLedger

## 落点缓存。
func placement() -> Variant:
	return doctor.get("placement")

## 进入真实博士房并开战；队员无敌，避免测试中意外倒地。
func enter() -> void:
	gs.call("reset_run")
	gs.set("floor5_route_state", {})
	(gs.get("campaign_dialogue_seen") as Dictionary)["chapter5_doctor_intro"] = true ## 开战剧情由路线测试覆盖。
	check(change_scene_to_file(BOSS) == OK, "load the Boss arena")
	await scene_changed
	room = current_scene as Node2D
	for index: int in range(12):
		await process_frame
	var manager: Node = room.get_node_or_null("MainlineSquad")
	if manager != null:
		manager.set("cinematic", false)
		manager.set("failed", false)
		for member: Node in manager.get("members") as Array:
			member.set("dev_invincible", true)
	var ui: Node = room.get_node_or_null("UI")
	if ui != null:
		ui.set("level_intro_playing", false)
	room.process_mode = Node.PROCESS_MODE_INHERIT
	for index: int in range(10):
		await process_frame
	battle = room.get_node("WaveSpawner")
	battle.set("enabled", true)
	battle.set_process(true)
	battle.set("opening_hostile_delay", 0.0) ## 开场等待由 test_chapter5_battle 专项覆盖；本测试按开战即指挥断言。
	battle.set("opening_support_delay", 0.0)
	if int(battle.get("_current_wave_index")) < 0:
		battle.call("_start_next_wave")
	doctor = battle.get("doctor") as Node
	await process_frame

## 暂停固定波与博士自主决策，让单项断言只看被测路径。
func quiet() -> void:
	battle.call("_debug_clear_current_hostiles")
	battle.set("_gap_left", 100000.0)
	doctor.set("autonomous", false)
	for unit: Node in (battle.get("units") as Array).duplicate():
		if is_instance_valid(unit) and str(unit.get("team")) == "support":
			(battle.get("units") as Array).erase(unit)
			unit.queue_free()

## 推进战斗时间（真实帧，不是逻辑快进）。
func advance(seconds: float) -> void:
	var target: float = float(battle.get("battle_time")) + seconds
	var guard: int = 0
	while float(battle.get("battle_time")) < target and guard < 40000 and not bool(battle.get("completed")):
		await process_frame
		guard += 1

## 第 index 个属于编制的槽。
func slot_of(definition_id: String, index: int = 0) -> String:
	var found: int = 0
	for entry: Dictionary in ledger().slots:
		if str(entry["definition_id"]) == definition_id:
			if found == index:
				return str(entry["slot_id"])
			found += 1
	return ""

## 东侧远离我方的合法落点（按占地校验）。
func east_point(members: int, air: bool, boss: bool, skip: Array = []) -> Vector2:
	for entry: Dictionary in placement().candidates:
		var point: Vector2 = entry["point"] as Vector2
		if point.x < 640.0 or skip.has(point):
			continue
		if placement().final_check(point, members, air, boss).is_empty():
			return point
	return Vector2(INF, INF)

## 开始一次部署事务并等待落地；落点被占/预算阻塞而超时取消时换一个合法落点重试（博士下一轮决策同样会换点）。
## 返回落地的编队（三次都失败为 null，并在断言里给出取消原因）。
func deploy(definition_id: String, mode: String = "hold", goal: Vector2 = Vector2(INF, INF)) -> Node:
	var slot_id: String = slot_of(definition_id)
	var definition: Dictionary = ledger().roster.definition(definition_id)
	var members: int = (definition["roster"] as Array).size()
	var tried: Array = []
	var ghost_offsets: Array = [] ## 本次事务虚影的全队站位（名册顺序）。
	var landed_offsets: Array = [] ## 落地时各成员的编队偏移（名册顺序）。
	doctor.set("landing_probe", func(unit: Node) -> void:
		landed_offsets.clear()
		for member: Node in unit.get("members") as Array:
			landed_offsets.append(member.get("formation_offset")))
	for attempt: int in range(3):
		ledger().cost = 99.0
		var point: Vector2 = east_point(members, str(definition["placement"]) == "air", bool(definition["is_boss"]), tried)
		if not point.is_finite():
			break
		tried.append(point)
		var started: bool = doctor.call("_start_job", slot_id, {"id": 0, "type": "push", "order": mode}, point, goal)
		if not started:
			continue
		var ghost: Node2D = room.find_child("DoctorDrop_*", false, false) as Node2D
		ghost_offsets.clear()
		if ghost != null:
			for figure: Dictionary in ghost.get("figures") as Array:
				ghost_offsets.append(figure["offset"])
		if attempt == 0:
			check(str(ledger().slot(slot_id)["state"]) == "descending" and ghost != null, definition_id + " shows a deploy ghost before arrival")
			if ghost != null:
				var card: Vector2 = doctor.call("_card_world", slot_id) as Vector2
				var start: float = ghost.global_position.distance_to(point)
				check(card.is_finite() and ghost.global_position.distance_to(card) < 4.0 and start > 40.0, definition_id + " ghost is dragged out of its roster card, not drawn on the ground")
				var dressed: bool = true
				for figure: Dictionary in ghost.get("figures") as Array:
					dressed = dressed and figure["face"] != null and float(figure["height"]) >= 24.0
				check(int(ghost.call("figure_count")) == members and dressed, "%s ghost shows every member (%d/%d) in their own sprite at unit height" % [definition_id, int(ghost.call("figure_count")), members])
				await advance(0.8)
				check(is_instance_valid(ghost) and ghost.global_position.distance_to(point) < start, definition_id + " ghost flies toward the landing point")
		await advance(1.8 if attempt == 0 else 2.6)
		var extra: int = 0
		while str(ledger().slot(slot_id)["state"]) == "descending" and extra < 6:
			await advance(1.0)
			extra += 1
		if str(ledger().slot(slot_id)["state"]) == "active":
			await advance(1.0) ## 落地后留出天降时长，成员物理恢复后再断言。
			doctor.set("landing_probe", Callable())
			if not bool(definition["is_boss"]):
				## 干员Boss集团落地后逐人挪到净空点，只核对人数；普通编制的虚影站位必须与落地编队偏移一致。
				check(landed_offsets == ghost_offsets, definition_id + " ghosts stand where the members land")
			check(room.find_child("DoctorDrop_*", false, false) == null, definition_id + " ghosts are cleared after landing")
			var formation_id: int = int(ledger().slot(slot_id)["formation_id"])
			check(formation_id != 0, definition_id + " lands as a whole formation")
			return instance_from_id(formation_id) as Node if formation_id != 0 else null
	doctor.set("landing_probe", Callable())
	check(false, "%s lands as a whole formation (log %s)" % [definition_id, str((doctor.get("decision_log") as Array).slice(-3))])
	return null

## 释放测试编队（测试清场：离场不起冷却）。
func remove(unit: Node) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	ledger().call("depart", unit.get_instance_id())
	(doctor.get("_units") as Dictionary).erase(unit.get_instance_id())
	battle.call("doctor_discard", unit)
	await process_frame

## 结构：专用战场、显式Boss预算、七波、恒定占领需求、HUD。
func structure_cases() -> void:
	await enter()
	check(battle.get_script().resource_path.ends_with("chapter5_doctor_battle.gd") and doctor != null and bool(doctor.get("active")), "the Boss arena runs the doctor battle and starts commanding at once")
	check(bool(room.get("boss_encounter")) and not bool(room.get("reward_room")) and room.find_child("Chapter4Placeholder", true, false) == null, "the placeholder entrance is gone")
	var budget: Dictionary = battle.get("budget") as Dictionary
	check(int(budget.get("hostile_actors", 0)) == 86 and int(budget.get("hostile_formations", 0)) == 12 and not budget.has("initial_supports"), "boss tier budget is explicit")
	check(int(budget.get("support_actors", 0)) == 36 and int(budget.get("support_formations", 0)) == 12, "boss tier support caps are cut by 40%")
	check(int(budget.get("doctor_actors", 0)) == 144 and int(budget.get("doctor_formations", 0)) == 20, "doctor deployments keep the original boss caps")
	check(int((battle.get("source_actors") as Dictionary).get("initial", 0)) == 0, "boss opening support comes only from the three red gates")
	check((battle.get("room_waves") as Array).size() == 7, "seven fixed waves are configured")
	for door: Node in battle.get("doors") as Array:
		if bool(door.get("initial_blue")):
			check(int(door.get("capture_required")) == (40 if str(door.get("gate_id")) == "Blue6" else 10), str(door.get("gate_id")) + " capture requirement is fixed")
	check((doctor.get("hud") as Node) != null and (doctor.get("hud") as Node).find_child("DoctorTop", true, false) != null, "doctor HUD is built")
	check(placement().candidates.size() >= 20, "landing candidates are cached once (%d)" % placement().candidates.size())
	var red_clean: bool = true
	for entry: Dictionary in placement().candidates:
		red_clean = red_clean and not placement().in_red_zone(entry["point"] as Vector2)
	check(red_clean, "no cached candidate lies in a red-gate protection zone")

## 落点：红门保护区、狭道/墙体拒绝；空中编队同样避开保护区。
func placement_cases() -> void:
	var red: Vector2 = Vector2.ZERO
	for door: Node in battle.get("doors") as Array:
		if str(door.get("gate_id")) == "Red2":
			red = (door as Node2D).global_position
	check(placement().final_check(red + Vector2(60, 0), 4, false, false) == "red_zone", "ground landing inside the red zone is refused")
	check(placement().final_check(red + Vector2(60, 0), 2, true, false) == "red_zone", "air landing inside the red zone is refused")
	var edge_zone: Dictionary = (placement().red_zones as Array)[0] as Dictionary
	var edge: Vector2 = (edge_zone["point"] as Vector2) + Vector2(float(edge_zone["radius"]) + 4.0, 0.0)
	check(placement().final_check(edge, 8, true, false) == "red_zone", "a formation centred just outside a red zone is refused because its members would spill in")
	await boundary_cases()
	var grid: AStarGrid2D = (load("res://scene/world/ground_route_grid.gd") as Script).call("for_room", room).get("grid") as AStarGrid2D
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	var narrow: Vector2 = Vector2(INF, INF)
	var wall: Vector2 = Vector2(INF, INF)
	for y: int in range(grid.region.position.y + 3, grid.region.end.y - 3):
		for x: int in range(grid.region.position.x + 12, grid.region.end.x - 3):
			var cell: Vector2i = Vector2i(x, y)
			var point: Vector2 = ground.to_global(ground.map_to_local(cell))
			if placement().in_red_zone(point):
				continue
			if grid.is_point_solid(cell):
				if not wall.is_finite():
					wall = point
				continue
			if not narrow.is_finite() and grid.is_point_solid(cell + Vector2i.LEFT) and grid.is_point_solid(cell + Vector2i.RIGHT):
				narrow = point
	check(wall.is_finite() and not placement().final_check(wall, 4, false, false).is_empty(), "landing in a wall is refused")
	check(narrow.is_finite() and placement().final_check(narrow, 4, false, false) == "narrow", "a one-cell lane is refused")

## 红门保护区边界：沿每个禁区外缘取通过中心校验的落点真实生成编队，首个物理步前逐人检查；
## 成员不得在禁区内，若阵型偏移越界则逐人复验必须拒绝（随后整队丢弃）。
func boundary_cases() -> void:
	quiet()
	var kinds: Array[String] = ["G", "P", "flag"]
	var tried: int = 0
	var leaked: int = 0
	var missed: int = 0
	for zone: Dictionary in placement().red_zones as Array:
		for step: int in range(12):
			var direction: Vector2 = Vector2.RIGHT.rotated(TAU * float(step) / 12.0)
			for extra: float in [8.0, 24.0, 44.0]:
				var point: Vector2 = (zone["point"] as Vector2) + direction * (float(zone["radius"]) + extra)
				for definition_id: String in kinds:
					var definition: Dictionary = ledger().roster.definition(definition_id)
					var roster: Array = definition["roster"] as Array
					if not placement().final_check(point, roster.size(), str(definition["placement"]) == "air", false).is_empty():
						continue
					var unit: Node = battle.call("doctor_spawn", str(definition["template"]), roster, point, 31 + step) as Node
					if unit == null:
						continue
					tried += 1
					var inside: bool = false
					for member: Node in unit.get("members") as Array:
						inside = inside or bool(placement().in_red_zone((member as Node2D).global_position))
					if inside:
						leaked += 1
						if placement().members_check(unit.get("members") as Array).is_empty():
							missed += 1
					battle.call("doctor_discard", unit)
	await process_frame
	check(tried >= 12, "boundary sampling spawns real formations next to red zones (%d)" % tried)
	check(missed == 0, "every member that lands inside a red zone is caught before commit (%d leaked, %d missed)" % [leaked, missed])
	check(leaked * 10 <= tried, "the centre margin keeps formation offsets out of red zones in most boundary drops (%d/%d)" % [leaked, tried])

## 17种编制都能完整真实落地：队长、来源、成员数与天降后恢复物理。
func roster_cases() -> void:
	quiet()
	for entry: Dictionary in ledger().roster.definitions:
		var definition_id: String = str(entry["id"])
		var unit: Node = await deploy(definition_id)
		if unit == null:
			continue
		var members: Array = entry["roster"] as Array
		check((unit.get("members") as Array).size() == members.size() and str(unit.get_meta(&"chapter5_source", "")) == "doctor" and str(unit.get("team")) == "enemy", definition_id + " keeps its full roster as a doctor-sourced enemy")
		var leader: Node = doctor.call("_leader", unit.get_instance_id())
		var expected: String = str(entry["leader_actor"])
		var actual: String = str(leader.get_meta(&"chapter5_boss_id", "")) if bool(entry["is_boss"]) else str(leader.name)
		var wanted: String = expected if bool(entry["is_boss"]) else "Member_%02d_%s" % [int(entry["leader_slot"]), expected]
		check(actual == wanted, "%s binds captain slot %s (got %s)" % [definition_id, wanted, actual])
		var awake: bool = true
		for member: Node in unit.call("alive_members") as Array:
			awake = awake and member.is_physics_processing()
		check(awake, definition_id + " members wake after the drop")
		if definition_id == "flag":
			check(leader.find_child("DoctorFlag", false, false) != null, "flag bearer carries a flag")
		await remove(unit)

## 真实队长死亡：未达阈值不击溃；达到阈值释放额度并起冷却。
func routing_cases() -> void:
	quiet()
	var unit: Node = await deploy("flag")
	if unit == null:
		return
	var slot_id: String = slot_of("flag")
	var used: int = ledger().quota_used
	var leader: Node = doctor.call("_leader", unit.get_instance_id()) as Node
	leader.call("take_unit_damage", 1000.0, &"direct", "support")
	await advance(0.3)
	check(str(ledger().slot(slot_id)["state"]) == "active" and ledger().quota_used == used, "flag bearer dead with two escorts left is a remnant squad")
	for member: Node in unit.call("alive_members") as Array:
		member.call("take_unit_damage", 1000.0, &"direct", "support")
		break
	await advance(0.3)
	check(str(ledger().slot(slot_id)["state"]) == "cooldown" and ledger().quota_used == used - 1, "one escort left routes the squad, frees quota and starts cooldown")
	check(not unit.has_meta(&"doctor_order") or (unit.call("alive_members") as Array).is_empty(), "remnants drop doctor orders")
	var walker: Node = await deploy("P", "attack", Vector2(820, 360))
	if walker != null:
		var start: Vector2 = (walker.call("center") as Vector2)
		await advance(4.0)
		check((walker.call("center") as Vector2).distance_to(start) > 8.0, "a landed squad navigates toward its order (%.1f px)" % (walker.call("center") as Vector2).distance_to(start))
		await remove(walker)
	await remove(unit)

## 回滚：成员缺失整队撤回；落点被占等待超时取消；均不扣费、不涨价、不进冷却。
func rollback_cases() -> void:
	quiet()
	ledger().cost = 99.0
	var slot_id: String = slot_of("P", 1)
	var price: int = ledger().price_of(slot_id)
	var point: Vector2 = east_point(4, false, false)
	check(doctor.call("_start_job", slot_id, {"id": 0, "type": "push", "order": "hold"}, point, Vector2(INF, INF)), "a transaction starts for the rollback case")
	doctor.set("landing_probe", func(unit: Node) -> void:
		var lost: Node = (unit.get("members") as Array).pop_back() as Node
		lost.queue_free())
	await advance(2.4)
	doctor.set("landing_probe", Callable())
	check(str(ledger().slot(slot_id)["state"]) == "ready" and ledger().price_of(slot_id) == price, "a partially created formation rolls back without price or cooldown")
	check(is_equal_approx(ledger().reserved_cost, 0.0) and ledger().reserved_quota == 0, "rollback releases the reservation")
	await process_frame
	var leftover: int = 0
	for unit: Node in battle.get("units") as Array:
		if is_instance_valid(unit) and str(unit.get_meta(&"doctor_slot", "")) == slot_id:
			leftover += 1
	check(leftover == 0, "rolled-back members do not stay on the field")
	var zone: Dictionary = (placement().red_zones as Array)[0] as Dictionary
	check(not doctor.call("_start_job", slot_id, {"id": 1, "type": "push", "order": "hold"}, point, Vector2(INF, INF)), "the AI does not immediately retry a failed landing at the same point")
	var intruder_point: Vector2 = east_point(4, false, false, [point])
	check(doctor.call("_start_job", slot_id, {"id": 0, "type": "push", "order": "hold"}, intruder_point, Vector2(INF, INF)), "a transaction starts for the red-zone member case")
	doctor.set("landing_probe", func(unit: Node) -> void:
		((unit.get("members") as Array).back() as Node2D).global_position = zone["point"] as Vector2)
	await advance(2.4)
	doctor.set("landing_probe", Callable())
	check(str(ledger().slot(slot_id)["state"]) == "ready" and ledger().price_of(slot_id) == price and is_equal_approx(ledger().reserved_cost, 0.0), "a member placed inside a red zone rolls the whole formation back without charge")
	await process_frame
	var occupied: Vector2 = east_point(4, false, false, [point, intruder_point])
	check(doctor.call("_start_job", slot_id, {"id": 0, "type": "push", "order": "hold"}, occupied, Vector2(INF, INF)), "a transaction starts for the timeout case")
	check(not doctor.call("_start_job", slot_of("P"), {"id": 1, "type": "push", "order": "hold"}, occupied, Vector2(INF, INF)), "in-flight formations reserve their landing footprint")
	var manager: Node = room.get_node("MainlineSquad")
	var leader: Node2D = (manager.get("members") as Array)[0] as Node2D
	var home: Vector2 = leader.global_position
	leader.set_physics_process(false)
	leader.global_position = occupied
	await advance(9.0)
	leader.set_physics_process(true)
	check((doctor.get("jobs") as Array).is_empty() and str(ledger().slot(slot_id)["state"]) == "ready" and ledger().price_of(slot_id) == price, "a blocked landing times out and cancels cleanly")
	check(room.find_child("DoctorDrop_*", false, false) == null, "cancelled landing markers are removed")
	leader.global_position = home

## 真实撤回整队移出战场与敌人组，不掉落；与纯账本同源结算并避免重复返费。
func withdrawal_cases() -> void:
	await enter()
	quiet()
	var unit: Node = await deploy("P")
	if unit == null:
		return
	var formation_id: int = unit.get_instance_id()
	var members: Array = (unit.get("members") as Array).duplicate()
	var slot_id: String = str(ledger().formations[formation_id]["slot_id"])
	var paid: int = int(ledger().formations[formation_id]["price"])
	ledger().cost = 10.0
	var spawned_before: int = int((battle.get("source_actors") as Dictionary).get("doctor", 0))
	check(doctor.call("withdraw_formation", formation_id), "doctor withdraws an actually deployed formation")
	check(is_equal_approx(ledger().cost, 10.0 + float(paid) / 2.0) and str(ledger().slot(slot_id)["state"]) == "cooldown", "actual withdrawal refunds half paid price and starts defeat cooldown")
	check(int((battle.get("source_actors") as Dictionary).get("doctor", 0)) == spawned_before, "withdrawal preserves cumulative deployed actor count")
	check(not (battle.get("units") as Array).has(unit) and not (doctor.get("_units") as Dictionary).has(formation_id), "withdrawal releases battle and controller formation ownership immediately")
	var removed: bool = true
	for member: Node in members:
		removed = removed and bool(member.get("is_dead")) and not member.is_in_group(&"enemy")
	check(removed, "withdrawn enemies immediately stop contesting gates and targeting")
	check(not doctor.call("withdraw_formation", formation_id), "actual withdrawal is idempotent")
	await process_frame
	check(not is_instance_valid(unit) and ledger().live_formations().is_empty(), "withdrawn actors are freed and absent from victory blockers")

## 德克萨斯：真实 skill_started 每次 +12，重复连接不双回。
func texas_cases() -> void:
	quiet()
	var unit: Node = await deploy("texas")
	if unit == null:
		return
	var boss: Node = unit.get("boss") as Node
	ledger().cost = 10.0
	boss.emit_signal(&"skill_started", boss)
	check(is_equal_approx(ledger().cost, 22.0), "one real skill start refunds 12")
	doctor.call("_link_texas", boss, unit.get_instance_id())
	boss.emit_signal(&"skill_started", boss)
	check(is_equal_approx(ledger().cost, 34.0), "relinking never doubles the refund")
	await remove(unit)

## 门：小门10%、中央40%，最后一门需求不变；两门首攻触发百夫长一次；夺回回费；中央红门两轮；生命归零即胜。
func gate_cases() -> void:
	quiet()
	var doors: Dictionary = {}
	for door: Node in battle.get("doors") as Array:
		doors[str(door.get("gate_id"))] = door
	capture(doors["Blue0"] as Node)
	await process_frame
	check(ledger().hp == 90 and ledger().intel_level() == 1, "first small gate costs the doctor 10%")
	capture(doors["Blue1"] as Node)
	await advance(0.5)
	check(ledger().centurion_requested and ledger().centurion_reason == "two_gates", "two distinct gates request the Centurion")
	await advance(1.5)
	var centurion: Node = null
	for unit: Node in battle.get("units") as Array:
		if is_instance_valid(unit) and str(unit.get_meta(&"chapter5_source", "")) == "centurion":
			centurion = unit
	check(centurion != null and (centurion.get("members") as Array).size() == 9 and str(centurion.get("team")) == "support", "the Centurion arrives once with eight escorts as allies")
	battle.call("request_centurion", "wave3")
	await advance(0.5)
	var count: int = 0
	for unit: Node in battle.get("units") as Array:
		if is_instance_valid(unit) and str(unit.get_meta(&"chapter5_source", "")) == "centurion":
			count += 1
	check(count == 1, "a second trigger never duplicates the Centurion")
	ledger().cost = 0.0
	(doors["Blue0"] as Node).call("restore_enemy_control")
	await process_frame
	check(is_equal_approx(ledger().cost, 8.0) or ledger().cost >= 8.0, "a doctor recapture refunds 8")
	var after: float = ledger().cost
	capture(doors["Blue0"] as Node)
	(doors["Blue0"] as Node).call("restore_enemy_control")
	await process_frame
	check(ledger().cost < after + 1.0 and ledger().hp == 80, "no refund or extra damage on a quick re-trade")
	var red2: Node = doors["Red2"] as Node
	var requests: int = int(battle.get("central_round_requests"))
	var natural_before: int = int((battle.get("source_actors") as Dictionary).get("natural_gate", 0))
	(battle.get("_support_queue") as Array).clear()
	red2.set("support_left", 0.0)
	await advance(1.0)
	check(int(battle.get("central_round_requests")) == requests + 1, "the central red gate runs one double-round request")
	var natural_after: int = int((battle.get("source_actors") as Dictionary).get("natural_gate", 0)) + (battle.get("_support_queue") as Array).size() * 3
	check(natural_after - natural_before >= 6, "two rounds of supports queue or land (%d actors)" % (natural_after - natural_before))
	for gate: String in ["Blue2", "Blue3", "Blue4", "Blue5"]:
		capture(doors[gate] as Node)
	await process_frame
	check(int((doors["Blue6"] as Node).get("capture_required")) == 40, "the last gate keeps its 40 requirement")
	check(not bool(battle.get("completed")) and ledger().hp == 40, "six small gates leave the doctor at 40%")
	await settle_story()
	capture(doors["Blue6"] as Node)
	for index: int in range(4):
		await process_frame
	check(bool(battle.get("completed")) and str(battle.get("completion_reason")) == "doctor", "the doctor's death ends the battle at once")
	var hostile: int = 0
	for unit: Node in battle.get("units") as Array:
		if is_instance_valid(unit) and str(unit.get("team")) == "enemy":
			hostile += 1
	check(hostile == 0 and not bool(doctor.get("active")) and (doctor.get("jobs") as Array).is_empty(), "victory clears hostiles and stops deployments")
	var ending: Node = null
	for frame: int in range(400):
		ending = room.get_node_or_null("Chapter4Finale")
		var outro: Node = room.get_node_or_null("CampaignDialogue")
		if outro != null:
			outro.call("_on_dialogue_finished")
		if ending != null and str(ending.get("phase")) == "gate":
			break
		await process_frame
	check(ending != null and str(ending.get("phase")) == "gate" and room.get_node_or_null("FinaleEntrance") != null, "victory plays the outro and opens the central blue gate")
	paused = false

## 等排队的情报剧情全部播完、房间恢复运行（连播时后一段宿主会自动改名，按冻结状态判断）。
func settle_story() -> void:
	var quiet_frames: int = 0
	var guard: int = 0
	while quiet_frames < 4 and guard < 4000:
		quiet_frames = quiet_frames + 1 if room.process_mode != Node.PROCESS_MODE_DISABLED else 0
		guard += 1
		await process_frame

## 我方士兵逐个进门占领（真实门接口）。
func capture(door: Node) -> void:
	var serial: int = 900000 + door.get_instance_id() % 1000 * 100
	while not bool(door.get("captured")):
		serial += 1
		door.call("accept_support", serial)

## 每份新情报都有小兵剧情，三句轮换；情报封顶后再攻门不再喊。
func intel_story_cases() -> void:
	await enter()
	quiet()
	var said: Array[String] = []
	var speakers: Array[String] = []
	for door: Node in battle.get("doors") as Array:
		if not bool(door.get("initial_blue")) or str(door.get("gate_id")) == "Blue6":
			continue
		capture(door)
		var host: Node = null
		for frame: int in range(6):
			await process_frame
			host = room.get_node_or_null("CampaignDialogue")
			if host != null:
				break
		if host == null:
			said.append("")
			continue
		var panel: Node = host.get("_dialogue") as Node
		said.append(str((panel.get("_lines") as Array)[0]))
		speakers.append(str((panel.get("_name_label") as Label).text))
		var guard: int = 0
		while is_instance_valid(host) and guard < 2000:
			await process_frame
			guard += 1
	var expected: Array[String] = ["我们拿到博士的情报了！", "我们截获了最新情报！", "看我们把他老底扒出来！", "我们拿到博士的情报了！"]
	check(said.slice(0, 4) == expected, "each new intel level plays the next soldier line %s" % str(said))
	check(speakers.size() == 4 and speakers[0] == "小兵", "a soldier speaks, four times only %s" % str(speakers))
	check(said.size() > 4 and said[4].is_empty(), "a gate past the last intel level plays no line")

## 失败优先：全员倒地后博士归零不判胜；七波清完也不判胜。
func failure_cases() -> void:
	await enter()
	quiet()
	for index: int in range(7):
		battle.call("force_complete_current_wave")
	await advance(2.0)
	check(int(battle.get("_current_wave_index")) >= 7 and not bool(battle.get("completed")), "clearing all seven waves does not win")
	var doors: Array = battle.get("doors") as Array
	for door: Node in doors:
		if bool(door.get("initial_blue")) and str(door.get("gate_id")) != "Blue6":
			capture(door)
	await process_frame
	room.get_node("MainlineSquad").set("failed", true)
	for door: Node in doors:
		if str(door.get("gate_id")) == "Blue6":
			capture(door)
	for index: int in range(4):
		await process_frame
	check(ledger().hp == 0 and not bool(battle.get("completed")), "a wiped party loses even if the doctor reaches zero the same moment")
	check(not bool(doctor.get("active")), "the doctor stops commanding after the party fails")

## 依次运行。
func _run() -> void:
	gs = root.get_node("GameState")
	load("res://scene/systems/battle_interlude.gd").call("set_forced", {"none": true})
	Engine.time_scale = 4.0
	await structure_cases()
	await placement_cases()
	await roster_cases()
	await routing_cases()
	await rollback_cases()
	await withdrawal_cases()
	await texas_cases()
	await enter()
	await gate_cases()
	await intel_story_cases()
	await failure_cases()
	Engine.time_scale = 1.0
	paused = false
	if current_scene != null:
		current_scene.queue_free()
	for index: int in range(6):
		await process_frame
	gs.call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("CHAPTER5_DOCTOR_BATTLE_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
