## ===== 战斗模式第二层平行Boss：“冠军”穿刺手（2-8 马拉松大赛） =====
## 覆盖Boss池三选一与身份还原、方形地图（八高台环、中心红门、八道缝隙气流）、四波兵种与第三波Boss，
## 气流顺风加速／逆风减速与层数上下限、撞墙／撞人／撞高台结算（晕眩、伤害、卡肉火星、4层撞毁高台与关闭相邻气流），
## 气流定时换向，自然追击与转向惯性，C071前进号与专属掉落，开场与战后对白。
## 运行: godot --headless --path . --script res://_tools/tests/chapter3/test_piercer_boss.gd
## 依赖 autoload 的脚本一律在运行时 load，测试脚本本身不静态引用它们。
extends "res://_tools/tests/support/test_harness.gd"

const RUN_MODE: String = "res://scene/systems/run_mode.gd" ## 模式与场景换算。
const HEART: String = "res://scene/chapter3/chapter3_heart.tscn" ## 第二层Boss房身份路径。
const PIERCER_ROOM: String = "res://scene/battle/layer2/layer2_piercer.tscn" ## 马拉松大赛场景。
const PIERCER_SCENE: String = "res://resources/enemies/sarkaz/enemy_sarkaz_piercer.tscn" ## 穿刺手场景。
const LAYER3_START: String = "res://scene/battle/layer3/layer3_start.tscn" ## 第三层初始房。
const BOSS_KEY: String = "route:layer2_boss" ## 本局抽签账本键。
const DIALOGUE: String = "res://scene/systems/campaign_dialogue.gd" ## 旁支剧情登记（运行时加载）。

var room: Node2D = null ## 当前马拉松大赛房间。
var spawner: Node = null ## 房间刷怪器。
var currents: Node2D = null ## 缝隙气流节点。
var manager: Node = null ## 队伍管理器。

## 等autoload进入树后运行。
func _initialize() -> void:
	_run.call_deferred()

## 依次跑抽签、房间、气流、撞击、追击与对白用例。
func _run() -> void:
	root.get_node("RoomFade").set("force_fade", true)
	_pool_case()
	await _room_case()
	await _shift_case()
	await _current_case()
	await _navigation_case()
	await _crash_case()
	await _control_case()
	await _lock_case()
	await _unit_current_case()
	await _forward_case()
	await _chase_case()
	await _drop_case()
	_art_music_case()
	_dialogue_case()
	Engine.time_scale = 1.0
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("PIERCER_BOSS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 战斗模式正式开局状态。
func _begin(boss: String) -> Node:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("crisis_level", 1)
	state.set("run_mode", "battle")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	if not boss.is_empty():
		(state.get("chapter4_events") as Dictionary)[BOSS_KEY] = {"boss": boss}
	return state

## 换到真实房间并等标题结束。
func _enter(path: String) -> Node:
	var target: String = str((load(RUN_MODE) as Script).call("scene_for", path))
	check(change_scene_to_file(target) == OK, "load " + target)
	await scene_changed
	for frame: int in range(10):
		await physics_frame
	var deadline: int = Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		var hud: Node = current_scene.get_node_or_null("UI")
		if hud == null or not bool(hud.get("level_intro_playing")):
			break
		await create_timer(0.05, true, false, true).timeout
	return current_scene

## 按战斗时间等待（受 Engine.time_scale 加速）。
func _wait_game(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		await physics_frame
		left -= Engine.time_scale / float(Engine.physics_ticks_per_second)

## 等待条件成立，最多等 seconds 战斗秒。
func _wait_until(condition: Callable, seconds: float) -> bool:
	var left: float = seconds
	while left > 0.0:
		if bool(condition.call()):
			return true
		await physics_frame
		left -= Engine.time_scale / float(Engine.physics_ticks_per_second)
	return bool(condition.call())

## 清掉刷怪器登记的普通敌人（不触发掉落）。
func _clear_regular() -> void:
	for enemy: Variant in (spawner.get("_alive_enemies") as Array).duplicate():
		if is_instance_valid(enemy):
			(enemy as Node).queue_free()

## 新放一只静止的穿刺手（物理关闭，由用例逐步驱动）。
func _spawn_piercer(at: Vector2) -> Node2D:
	var unit: Node2D = (load(PIERCER_SCENE) as PackedScene).instantiate() as Node2D
	unit.position = at
	room.add_child(unit)
	unit.set_physics_process(false)
	return unit

## 一名在场队员。
func _member(index: int) -> Node2D:
	var members: Array = manager.get("members") as Array
	return members[index] as Node2D

## Boss池：三位都能抽到，同局不重抽；穿刺手换到马拉松大赛，身份还原为2-8；剧情模式固定百夫长。
func _pool_case() -> void:
	var run_mode: Script = load(RUN_MODE) as Script
	var seen: Dictionary = {}
	for attempt: int in range(120):
		_begin("")
		var first: String = str(run_mode.call("layer2_boss"))
		seen[first] = true
		check(str(run_mode.call("layer2_boss")) == first, "layer 2 Boss draw is stable within a run")
		if seen.size() == 3:
			break
	check(seen.has("centurion") and seen.has("sentinel") and seen.has("piercer"), "all three layer 2 Bosses can be drawn: " + str(seen.keys()))
	_begin("piercer")
	check(str(run_mode.call("scene_for", HEART)) == PIERCER_ROOM, "battle mode routes the drawn piercer to 马拉松大赛")
	check(str(run_mode.call("canonical", PIERCER_ROOM)) == HEART, "马拉松大赛 keeps the 2-8 Boss room identity")
	var state: Node = _begin("piercer")
	state.set("run_mode", "story")
	check(str(run_mode.call("scene_for", HEART)) == HEART, "story mode always fights the centurion")

## 房间：标题、方形地图、八高台环与八道缝隙、中心红门、四波且第三波出Boss、出口接第三层、开场对白。
func _room_case() -> void:
	_begin("piercer")
	room = await _enter(HEART) as Node2D
	spawner = room.get_node("WaveSpawner")
	check(room.scene_file_path == PIERCER_ROOM, "drawn piercer loads 马拉松大赛")
	check(str(room.get("room_title")) == "2-8 马拉松大赛", "room title is 马拉松大赛")
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	var floor_cells: int = 0
	for cell: Vector2i in ground.get_used_cells():
		var data: TileData = ground.get_cell_tile_data(cell)
		if Rect2i(7, 1, 26, 26).has_point(cell) and ground.get_cell_source_id(cell) == 0 and data != null and data.get_collision_polygons_count(0) == 0:
			floor_cells += 1
	check(floor_cells == 26 * 26 - 32, "square 26x26 arena floor around eight 2x2 platforms: %d" % floor_cells)
	var platforms: int = 0
	for index: int in range(1, 9):
		platforms += 1 if room.get_node_or_null("TacticalPlatform%d" % index) != null and room.get_node("TacticalPlatform%d" % index).is_in_group(&"tactical_platform") else 0
	check(platforms == 8, "eight platforms on the ring (four corners, four edges)")
	var door: Marker2D = room.get_node_or_null("SpawnPoint1") as Marker2D
	check(door != null and door.position.distance_to(Vector2(320, 232)) < 1.0 and room.get_node_or_null("SpawnPoint2") == null, "single red door in the middle")
	currents = room.get_node_or_null("AirCurrents") as Node2D
	var zones: Array = currents.get("zones") as Array if currents != null else []
	check(zones.size() == 8 and int(currents.call("active_count")) == 8, "eight gaps between neighbouring platforms carry air currents")
	if zones.size() == 8:
		var top: Rect2 = zones[0]["rect"]
		check(top.position.is_equal_approx(Vector2(224, 96)) and top.size.is_equal_approx(Vector2(80, 32)), "gap rect spans the space between two platforms")
		check(zones[0]["outward"] == Vector2.UP and zones[2]["outward"] == Vector2.RIGHT and zones[4]["outward"] == Vector2.DOWN and zones[6]["outward"] == Vector2.LEFT, "outward points away from the ring centre")
	var waves: Array = (spawner.get("level_config") as Resource).get("waves") as Array
	check(waves.size() == 4, "four waves")
	var boss_waves: Array[int] = []
	var only_door: bool = true
	for index: int in range(waves.size()):
		for group: Resource in (waves[index] as Resource).get("spawn_groups"):
			only_door = only_door and str(group.get("spawn_point_name")) == "SpawnPoint1"
			for entry: Resource in group.get("spawn_entries"):
				if (entry.get("enemy_scene") as PackedScene).resource_path == PIERCER_SCENE:
					boss_waves.append(index)
	check(boss_waves == [2], "the piercer arrives with the third wave only: " + str(boss_waves))
	check(only_door, "every wave pours out of the central red door")
	var gate: Node = room.get_node("LevelGate")
	check(str(gate.get("next_level_path")) == LAYER3_START, "马拉松大赛 exit leads to layer 3")
	manager = room.get_node_or_null("MainlineSquad")
	check(manager != null and str(manager.get("phase")) == "ch3_piercer_intro", "马拉松大赛 opens with the W and piercer exchange")
	if manager != null and str(manager.get("phase")) != "playing":
		manager.call("_finish_story")
	if manager != null:
		for actor: Node in manager.get("members"):
			actor.set("dev_invincible", true)
			actor.set_physics_process(false)
		for ai: Node in manager.get("_ais"):
			ai.set_physics_process(false)
			ai.set_process(false)

## 气流每20秒战斗时间换向一次（对白与标题期间不计时）。
func _shift_case() -> void:
	check(await _wait_until(func() -> bool: return int(spawner.call("get_current_wave_index")) >= 0, 10.0), "first wave starts after the intro")
	var before: int = int(currents.get("change_count"))
	check(is_equal_approx(float(room.get("SHIFT_SECONDS")), 20.0), "currents shift every 20 seconds")
	room.set("_shift_left", 0.1)
	check(await _wait_until(func() -> bool: return int(currents.get("change_count")) > before, 1.0), "currents reroll when the timer runs out")
	check(float(room.get("_shift_left")) > 19.0, "the next shift is another 20 seconds away")
	spawner.set_process(false)
	spawner.set_physics_process(false)
	_clear_regular()
	await _wait_game(0.2)

## 气流：顺风进缝隙加一层（移速×1.75、伤害+1），逆风减一层，没有加速时逆风无效，最多4层。
func _current_case() -> void:
	var piercer: Node2D = _spawn_piercer(Vector2(320, 224))
	var crisis: Script = load("res://scene/systems/crisis_level.gd") as Script
	check(str(piercer.get("config").display_name) == "“冠军”穿刺手" and int(piercer.get("max_hp")) == int(crisis.call("enemy_hp", 200, "enemy")), "piercer has 200 health")
	check(is_equal_approx(float(piercer.get("config").defense), 1.5) and is_equal_approx(float(piercer.get("config").magic_resistance), 1.5), "defense and arts resistance 1.5")
	var blade: Resource = load("res://resources/enemies/sarkaz/enemy_sarkaz_blade.tres")
	check(float(piercer.get("config").move_speed) < float(blade.get("move_speed")), "base speed is a little slower than a blade")
	check(room.get("piercer") == piercer, "room tracks the piercer")
	check(room.get_node_or_null("PiercerHUD") == null and piercer.get_node_or_null("PiercerHUD") != null, "piercer carries its own health bar")
	var base_speed: float = float(piercer.call("current_speed"))
	var gap: Vector2 = (currents.get("zones")[0]["rect"] as Rect2).get_center()
	currents.call("set_sign", 0, 1)
	piercer.global_position = Vector2(320, 224)
	piercer.call("_check_air_current")
	piercer.set("heading", Vector2.UP)
	piercer.global_position = gap
	piercer.call("_check_air_current")
	check(int(piercer.get("level")) == 1, "tailwind through a gap adds one level")
	check(is_equal_approx(float(piercer.call("current_speed")), base_speed * 1.75) and is_equal_approx(float(piercer.call("charge_damage")), 2.0), "one level: speed x1.75, damage 2")
	piercer.call("_check_air_current")
	check(int(piercer.get("level")) == 1, "staying inside the same gap does not stack")
	for repeat: int in range(5):
		piercer.global_position = Vector2(320, 224)
		piercer.call("_check_air_current")
		piercer.global_position = gap
		piercer.call("_check_air_current")
	check(int(piercer.get("level")) == 4, "acceleration caps at four levels")
	piercer.set("heading", Vector2.DOWN)
	piercer.global_position = Vector2(320, 224)
	piercer.call("_check_air_current")
	piercer.global_position = gap
	piercer.call("_check_air_current")
	check(int(piercer.get("level")) == 3, "headwind removes one level")
	piercer.set("level", 0)
	piercer.global_position = Vector2(320, 224)
	piercer.call("_check_air_current")
	piercer.global_position = gap
	piercer.call("_check_air_current")
	check(int(piercer.get("level")) == 0, "headwind cannot slow an unaccelerated piercer")
	piercer.set("heading", Vector2.RIGHT)
	piercer.global_position = Vector2(320, 224)
	piercer.call("_check_air_current")
	piercer.global_position = gap
	piercer.call("_check_air_current")
	check(int(piercer.get("level")) == 0, "crossing sideways along the ring does not count")
	piercer.queue_free()
	await _wait_game(0.1)

## 路网和全图网格分别绕台，穿刺手在可转向的距离内借风与盘旋。
func _navigation_case() -> void:
	var network: RefCounted = room.get_meta(&"route_network_router") as RefCounted
	var lines: Node2D = room.get_node("RouteNetwork") as Node2D
	check(network != null and network.call("graph_size") >= 16 and not lines.visible, "all road junctions are built and hidden during play")
	var piercer: Node2D = _spawn_piercer(Vector2(152, 112))
	var grid: RefCounted = room.get_meta(&"chapter3_ground_routes") as RefCounted
	var queries: int = int(grid.get("grid_queries"))
	piercer.call("_plan_chase", Vector2(264, 112))
	var road: PackedVector2Array = piercer.get("nav_path")
	check(road.size() >= 3 and int(grid.get("grid_queries")) == queries, "a clear connection around the platform uses the road graph")
	piercer.global_position = Vector2(208, 144)
	piercer.call("_plan_chase", Vector2(208, 112))
	check(int(grid.get("grid_queries")) > queries and not (piercer.get("nav_path") as PackedVector2Array).is_empty(), "a target on a platform falls back to the nearest ground cell")

	# Control the directions and leave the other gaps outside the forward approach.
	for member: Node2D in manager.get("members"):
		member.global_position = Vector2(152, 392)
	currents.call("set_sign", 0, 1)
	piercer.global_position = Vector2(264, 162)
	piercer.set("heading", Vector2.UP)
	piercer.set("_plan_left", 0.0)
	piercer.set_physics_process(true)
	check(await _wait_until(func() -> bool: return int(piercer.get("level")) == 1, 1.2), "slow piercer steers away from the target to take a nearby tailwind")
	piercer.set_physics_process(false)

	currents.call("set_sign", 0, -1)
	piercer.global_position = Vector2(264, 170)
	piercer.set("_zone", -1)
	piercer.call("_set_level", 3)
	piercer.set("heading", Vector2.UP)
	piercer.set_physics_process(true)
	await _wait_game(0.04)
	check(int(piercer.get("_wind_zone")) == 0, "fast piercer selects the headwind while its target is behind it")
	check(await _wait_until(func() -> bool: return int(piercer.get("level")) == 2, 0.6), "fast piercer crosses against the wind and sheds a level")
	piercer.set_physics_process(false)

	# A reachable headwind off the chase line should not draw the boss away from a clear sprint.
	for member: Node2D in manager.get("members"):
		member.global_position = Vector2(496, 152)
	currents.call("set_sign", 0, -1)
	piercer.global_position = Vector2(232, 164)
	piercer.set("heading", Vector2(1, -0.5).normalized())
	piercer.set("_zone", -1)
	piercer.call("_set_level", 3)
	piercer.set_physics_process(true)
	await _wait_game(0.45)
	check(int(piercer.get("level")) == 3 and int(piercer.get("_wind_zone")) == -1 and piercer.global_position.x > 300.0, "piercer holds three levels while sprinting through a clear lane: %s at %s with wind zone %s" % [piercer.get("level"), piercer.global_position, piercer.get("_wind_zone")])
	piercer.set_physics_process(false)

	# A tailwind on that same chase line takes the piercer from three levels to four.
	for member: Node2D in manager.get("members"):
		member.global_position = Vector2(496, 168)
	currents.call("set_sign", 7, -1)
	currents.call("set_sign", 2, 1)
	piercer.global_position = Vector2(155, 168)
	piercer.set("heading", Vector2.RIGHT)
	piercer.set("_zone", -1)
	piercer.set("_plan_left", 0.0)
	piercer.set_physics_process(true)
	check(await _wait_until(func() -> bool: return int(piercer.get("level")) == 4, 0.4), "a tailwind along the chase can take three levels to full speed: %s at %s" % [piercer.get("level"), piercer.global_position])
	await _wait_game(0.35)
	check(int(piercer.get("level")) == 4 and piercer.global_position.x > 330.0, "piercer keeps full speed across the arena")
	piercer.set_physics_process(false)

	piercer.global_position = Vector2(447, 52)
	piercer.set("heading", Vector2.RIGHT)
	piercer.call("_set_level", 2)
	for member: Node2D in manager.get("members"):
		member.global_position = Vector2(152, 42)
	piercer.set_physics_process(true)
	check(await _wait_until(func() -> bool: return float(piercer.get("_orbit_left")) > 0.0, 0.3), "piercer chooses a sustained turn before reaching the wall")
	await _wait_game(0.5)
	check(int(piercer.get("crash_count")) == 0 and piercer.global_position.y > 64.0, "the sustained turn carries the piercer into the arena")
	piercer.queue_free()
	await _wait_game(0.1)

## 撞击：撞墙自晕(n+1)秒；撞人(1+n)伤害、双方晕眩(n+1)秒，原伤害≥4卡肉迸火星；4层撞高台将其摧毁、伤台上目标、关闭相邻两道气流。
func _crash_case() -> void:
	var piercer: Node2D = _spawn_piercer(Vector2(320, 224))
	var kinds: Array[StringName] = []
	piercer.connect("crashed", func(kind: StringName, _level: int) -> void: kinds.append(kind))
	piercer.set("level", 2)
	piercer.call("crash_wall")
	check(int(piercer.get("level")) == 0 and is_equal_approx(float(piercer.get("stun_left")), 3.0), "wall crash at two levels stuns the piercer for 3 seconds")
	var visuals: Node2D = piercer.get_node("ActorStatusVisuals") as Node2D
	visuals.call("_process", 1.0 / 60.0)
	check(visuals.visible and bool(visuals.get("_stunned")), "wall crash displays the stun stars")
	piercer.set("stun_left", 0.0)
	visuals.call("_process", 1.0 / 60.0)
	check(not visuals.visible, "the stars disappear after crash stun")
	var target: Node2D = _member(0)
	target.set("dev_invincible", false)
	target.set("invincible_time_left", 0.0)
	target.set("is_invincible", false)
	target.set("shield_cells", 0.0)
	var hp: float = float(target.get("current_hp"))
	piercer.set("level", 1)
	piercer.call("strike_actor", target)
	check(float(target.get("current_hp")) < hp, "a charged hit damages the operator")
	check(bool(target.get("status").is_stunned()) and int(piercer.get("level")) == 0 and is_equal_approx(float(piercer.get("stun_left")), 2.0), "one-level hit stuns both sides for 2 seconds")
	check(float(piercer.get("_hit_stop_left")) <= 0.0, "light hits do not hit-stop")
	target.set("dev_invincible", true)
	piercer.set("stun_left", 0.0)
	var sparks_before: int = _count_sparks()
	piercer.set("level", 3)
	check(is_equal_approx(float(piercer.call("charge_damage")), 4.0), "three levels deal 4 damage")
	piercer.call("strike_actor", target)
	check(float(piercer.get("_hit_stop_left")) > 0.0 and _count_sparks() > sparks_before, "4+ damage hits stop briefly and throw sparks")
	piercer.set("stun_left", 0.0)
	var platform: Node2D = room.get_node("TacticalPlatform2") as Node2D
	piercer.set("level", 3)
	piercer.call("crash_platform", platform)
	check(not bool(platform.get("destroyed")) and int(currents.call("active_count")) == 8, "below four levels a platform holds")
	piercer.set("stun_left", 0.0)
	var rider: Node2D = _member(1)
	rider.set("dev_invincible", false)
	rider.set("invincible_time_left", 0.0)
	rider.set("is_invincible", false)
	rider.set("shield_cells", 0.0)
	var rider_hp: float = float(rider.get("current_hp"))
	platform.set("occupant", weakref(rider))
	piercer.set("level", 4)
	piercer.call("crash_platform", platform)
	check(bool(platform.get("destroyed")), "a four-level crash destroys the platform")
	check(float(rider.get("current_hp")) < rider_hp, "the operator on the platform is hurt too")
	check(int(currents.call("active_count")) == 6 and (currents.call("flow", 0) as Vector2) == Vector2.ZERO and (currents.call("flow", 1) as Vector2) == Vector2.ZERO, "both gaps beside the platform lose their current")
	check(is_equal_approx(float(piercer.get("stun_left")), 5.0), "four-level crash stuns the piercer for 5 seconds")
	rider.set("dev_invincible", true)
	check(kinds == [&"wall", &"actor", &"actor", &"platform", &"platform"], "every charged impact is reported: " + str(kinds))
	piercer.queue_free()
	await _wait_game(0.1)

## 场上火星节点数。
func _count_sparks() -> int:
	var count: int = 0
	for child: Node in room.get_children():
		if child.get_script() == load("res://scene/effects/piercer_sparks.gd"):
			count += 1
	return count

## 自然追击：优先锁定主控，基础速度朝主控走；转向受角速度限制，4层时转弯半径远大于基础速度，冲向墙会撞墙自晕；晕眩后蓄势再起跑。
func _chase_case() -> void:
	var piercer: Node2D = _spawn_piercer(Vector2(320, 224))
	var lead: Variant = piercer.call("controlled_lead")
	check(lead != null, "the controlled operator is found")
	var target: Node2D = lead as Node2D if lead != null else _member(0)
	target.global_position = Vector2(152, 56)
	for member: Node in manager.get("members"):
		if member != target:
			(member as Node2D).global_position = Vector2(400, 300)
	check(piercer.call("_find_player") == target, "the piercer locks the controlled operator even with others closer")
	piercer.set("heading", piercer.global_position.direction_to(target.global_position))
	piercer.set_physics_process(true)
	piercer.call("_set_level", 2)
	var start: float = piercer.global_position.distance_to(target.global_position)
	await _wait_game(0.25)
	check(piercer.global_position.distance_to(target.global_position) < start - 20.0, "the piercer runs at the controlled operator: pos %s target %s stun %s windup %s hitstop %s physics %s" % [piercer.global_position, target.global_position, piercer.get("stun_left"), piercer.get("windup_left"), piercer.get("_hit_stop_left"), piercer.is_physics_processing()])
	var sprite: AnimatedSprite2D = piercer.get("animated_sprite") as AnimatedSprite2D
	check(sprite.animation == &"charge" and sprite.scale.x < 0.0 and is_equal_approx(absf(sprite.scale.x), 0.8), "charges with the authored side sheet, mirrored when heading left: %s %s %s" % [sprite.animation, sprite.scale, piercer.get("heading")])
	for member: Node in manager.get("members"):
		(member as Node2D).global_position = Vector2(152, 56)
	piercer.call("_set_level", 0)
	var radius_base: float = float(piercer.call("current_speed")) / float(piercer.get("TURN_RATE"))
	piercer.set("level", 4)
	var radius_full: float = float(piercer.call("current_speed")) / float(piercer.get("TURN_RATE"))
	check(radius_full > radius_base * 9.0, "full speed turns far wider than walking pace")
	piercer.global_position = Vector2(470, 224)
	piercer.set("heading", Vector2.RIGHT)
	piercer.set("stun_left", 0.0)
	check(await _wait_until(func() -> bool: return int(piercer.get("crash_count")) > 0, 1.0), "momentum carries a full-speed piercer into the wall")
	check(float(piercer.get("stun_left")) > 4.0 and int(piercer.get("level")) == 0, "the wall crash stuns it and spends the acceleration")
	await _wait_game(0.1)
	check(sprite.animation == &"stun", "stunned piercer plays the stun pose")
	piercer.set("stun_left", 0.05)
	await _wait_game(0.15)
	check(sprite.animation == &"windup" and float(piercer.get("windup_left")) > 0.0, "after the stun it winds up before running again")
	piercer.queue_free()
	await _wait_game(0.1)

## 控制：我方的晕眩、减速、虚弱、浮空、击退、吸引与嘲讽都不生效，每次相当于一次逆风减速，1秒内只算一次。
func _control_case() -> void:
	var piercer: Node2D = _spawn_piercer(Vector2(320, 224))
	var start: Vector2 = piercer.global_position
	piercer.set("level", 3)
	piercer.call("apply_stun", 2.0)
	piercer.call("_absorb_controls")
	check(not bool(piercer.call("is_stunned")) and int(piercer.get("level")) == 2, "a stun is shrugged off and costs one level")
	piercer.call("apply_external_slow", 0.5, 2.0)
	piercer.call("_absorb_controls")
	check(is_equal_approx(float(piercer.get("external_slow_multiplier")), 1.0) and int(piercer.get("level")) == 2, "a slow within a second of the last control is ignored but still removed")
	piercer.set("_control_left", 0.0)
	piercer.call("knock_back", Vector2.RIGHT, 40.0)
	check(int(piercer.get("level")) == 1 and piercer.global_position.distance_to(start) < 0.5, "knockback does not move it and costs one level")
	piercer.set("_control_left", 0.0)
	(load("res://scene/chapter5/operator_afflictions.gd") as Script).call("apply_airborne", piercer, 2.0, room)
	piercer.call("_absorb_controls")
	check(not piercer.has_meta(&"operator_airborne") and int(piercer.get("level")) == 0, "airborne is cancelled and costs one level")
	piercer.set("_control_left", 0.0)
	piercer.call("apply_effect_speed", &"test_slow", 0.5, 1.0, 3.0)
	piercer.call("apply_weaken", 2.0)
	var before: int = int(piercer.get("control_count"))
	piercer.call("_absorb_controls")
	check(int(piercer.get("level")) == 0 and not (piercer.get("_effect_speeds") as Dictionary).has(&"test_slow") and int(piercer.get("control_count")) == before + 1, "without acceleration a control has no further effect")
	check(is_equal_approx(float(piercer.call("current_speed")), float(piercer.get("config").move_speed)), "controls never slow it below its base speed")
	piercer.queue_free()
	await _wait_game(0.1)

## 防放风筝：锁定后4秒内或带加速冲刺中切换主控不换人；锁定到期且没有加速才改追新主控；目标倒地立即换人。
func _lock_case() -> void:
	var state: Node = root.get_node("GameState")
	var original: String = str(state.get("squad_controlled_role"))
	var piercer: Node2D = _spawn_piercer(Vector2(320, 224))
	var first: Variant = piercer.call("_find_player")
	check(first != null and is_equal_approx(float(piercer.get("lock_left")), 4.0), "locking a target starts a 4 second lock")
	var other: Node2D = null
	for member: Node in manager.get("members"):
		if member != first and float(member.get("current_hp")) > 0.0 and member.get("is_downed") != true:
			other = member as Node2D
			break
	state.set("squad_controlled_role", str(state.call("role_of", other)))
	check(piercer.call("_find_player") == first, "switching the controlled operator during the lock does not shake it off")
	piercer.set("lock_left", 0.0)
	piercer.set("level", 2)
	check(piercer.call("_find_player") == first, "a charging piercer keeps its target until the charge ends")
	piercer.set("level", 0)
	check(piercer.call("_find_player") == other and float(piercer.get("lock_left")) > 3.9, "after the lock and charge it turns on the new controlled operator: role %s other %s hp %s downed %s lead %s" % [state.get("squad_controlled_role"), state.call("role_of", other), other.get("current_hp"), other.get("is_downed"), piercer.call("controlled_lead")])
	other.set("current_hp", 0.0)
	var next: Variant = piercer.call("_find_player")
	check(next != other and next != null, "a downed target is dropped at once")
	other.set("current_hp", 3.0)
	state.set("squad_controlled_role", original)
	piercer.queue_free()
	await _wait_game(0.1)

## 队员与小兵：顺风穿过缝隙加一层（移速×1.75），逆风减一层，没有加速时逆风无效，最多2层，10秒后清零；台上单位不受影响。
func _unit_current_case() -> void:
	room.set_physics_process(false)
	var gap: Vector2 = (currents.get("zones")[4]["rect"] as Rect2).get_center()
	currents.call("set_sign", 4, 1)
	check((currents.call("flow", 4) as Vector2) == Vector2.DOWN, "bottom gap blows outward")
	var actor: Node2D = _member(0)
	var cross: Callable = func(unit: Node2D, direction: Vector2) -> void:
		unit.global_position = Vector2(320, 224)
		unit.set("velocity", direction * 60.0)
		room.call("update_units", 0.0)
		unit.global_position = gap
		room.call("update_units", 0.0)
	cross.call(actor, Vector2.DOWN)
	check(int(room.call("unit_level", actor)) == 1 and is_equal_approx(float(actor.get("air_current_multiplier")), 1.75), "an operator crossing with the current speeds up x1.75")
	cross.call(actor, Vector2.DOWN)
	cross.call(actor, Vector2.DOWN)
	check(int(room.call("unit_level", actor)) == 2 and is_equal_approx(float(actor.get("air_current_multiplier")), 1.75 * 1.75), "operators cap at two levels")
	cross.call(actor, Vector2.UP)
	check(int(room.call("unit_level", actor)) == 1, "a headwind removes one level")
	room.call("update_units", 10.1)
	check(int(room.call("unit_level", actor)) == 0 and is_equal_approx(float(actor.get("air_current_multiplier")), 1.0), "acceleration wears off after 10 seconds")
	cross.call(actor, Vector2.UP)
	check(int(room.call("unit_level", actor)) == 0, "a headwind cannot slow an unaccelerated operator")
	var blade: Node2D = (load("res://resources/enemies/sarkaz/enemy_sarkaz_blade.tscn") as PackedScene).instantiate() as Node2D
	room.add_child(blade)
	blade.set_physics_process(false)
	await _wait_game(0.05)
	cross.call(blade, Vector2.DOWN)
	var speeds: Dictionary = blade.get("_effect_speeds") as Dictionary
	check(int(room.call("unit_level", blade)) == 1 and speeds.has(&"piercer_air") and is_equal_approx(float(speeds[&"piercer_air"]["move"]), 1.75), "enemy soldiers ride the current too")
	cross.call(blade, Vector2.UP)
	check(not (blade.get("_effect_speeds") as Dictionary).has(&"piercer_air"), "a headwind takes the soldier back to base speed")
	blade.set("on_platform", true)
	cross.call(blade, Vector2.DOWN)
	check(int(room.call("unit_level", blade)) == 0, "units on a platform are not blown")
	blade.queue_free()
	room.set_physics_process(true)
	await _wait_game(0.1)

## C071 前进号：穿刺手专属掉落；切主控后新主控移速在5秒内逐渐升至+25%并保持，再切人只留给新主控；
## 冲锋中迎面撞上地面敌人按当前攻击力造成伤害、迸出火星并结束冲锋，站着不动或背向敌人不算。
func _forward_case() -> void:
	var state: Node = root.get_node("GameState")
	var combat: Script = _script_of("res://scene/items/collectible_combat.gd")
	var row: Dictionary = _script_of("res://scene/items/collectible_catalog.gd").call("row", "C071") as Dictionary
	check(bool(row.get("enabled", false)) and str(row.get("display_name", "")) == "前进号" and str(row.get("acquisition_pool", "")) == "boss" and str(row.get("boss_id", "")) == "sarkaz_piercer", "C071 前进号 is the piercer's exclusive drop")
	check(ResourceLoader.exists(str(row.get("icon_path", ""))), "前进号 has its lance icon")
	var unlock_found: bool = false
	for entry: Dictionary in _script_of("res://scene/systems/permanent_unlocks.gd").call("entries") as Array:
		if str(entry.get("target", "")) == "C071" and str(entry.get("stat", "")) == "boss_sarkaz_piercer":
			unlock_found = true
	check(unlock_found, "C071 unlocks on the first piercer defeat")
	var owned: Dictionary = state.get("collectibles") as Dictionary
	var first: Node2D = _member(0)
	var second: Node2D = _member(1)
	owned.erase("C071")
	combat.call("on_control_switch", first, second)
	check(is_equal_approx(float(combat.call("forward_multiplier", second)), 1.0), "without 前进号 a switch gives no boost")
	owned["C071"] = 1
	var base_speed: float = float(first.call("_get_effective_move_spped"))
	combat.call("on_control_switch", second, first)
	first.set("velocity", Vector2.ZERO)
	check(is_equal_approx(float(first.call("_get_effective_move_spped")), base_speed), "the new lead starts at base speed")
	combat.call("advance_party", 2.5)
	check(is_equal_approx(float(first.call("_get_effective_move_spped")), base_speed * 1.125), "halfway through the ramp grants 12.5% speed")
	combat.call("advance_party", 2.5)
	check(is_equal_approx(float(first.call("_get_effective_move_spped")), base_speed * 1.25), "the ramp reaches 25% after five seconds")
	combat.call("advance_party", 10.0)
	check(is_equal_approx(float(first.call("_get_effective_move_spped")), base_speed * 1.25), "the bonus persists at the cap without a ram")
	combat.call("on_control_switch", first, second)
	check(not bool(combat.call("forward_active", first)) and bool(combat.call("forward_active", second)) and is_equal_approx(float(combat.call("forward_multiplier", second)), 1.0), "switching again ends the old charge and starts the new lead's")
	first.set("velocity", Vector2.ZERO)
	var blade: Node2D = (load("res://resources/enemies/sarkaz/enemy_sarkaz_blade.tscn") as PackedScene).instantiate() as Node2D
	room.add_child(blade)
	blade.set_physics_process(false)
	await _wait_game(0.05)
	room.set_physics_process(false)
	first.set_physics_process(false)
	first.global_position = Vector2(300, 270)
	blade.global_position = Vector2(314, 270)
	combat.call("start_forward", first)
	first.set("velocity", Vector2.ZERO)
	combat.call("advance_party", 4.9)
	first.set("velocity", Vector2.RIGHT * 60.0)
	var ramp_hp: float = float(blade.get("current_hp"))
	check(not bool(combat.call("try_forward_ram", first)) and is_equal_approx(float(blade.get("current_hp")), ramp_hp) and bool(combat.call("forward_active", first)), "contact before full speed leaves health and the ramp intact")
	first.set("velocity", Vector2.ZERO)
	combat.call("advance_party", 0.2)
	check(not bool(combat.call("try_forward_ram", first)), "standing next to an enemy is not a ram")
	first.set("velocity", Vector2.LEFT * 60.0)
	check(not bool(combat.call("try_forward_ram", first)), "moving away from an enemy is not a ram")
	first.set("velocity", Vector2.RIGHT * 60.0)
	var hp_before: float = float(blade.get("current_hp"))
	var sparks_before: int = _count_sparks()
	var attack: float = float(combat.call("forward_attack", first))
	check(bool(combat.call("try_forward_ram", first)), "a charging lead rams the enemy it runs into")
	var dealt: float = hp_before - float(blade.get("current_hp"))
	check(dealt > 0.0 and dealt <= attack + 0.001, "the ram deals up to the lead's current attack (%.2f of %.2f)" % [dealt, attack])
	check(not bool(combat.call("forward_active", first)) and is_equal_approx(float(combat.call("forward_multiplier", first)), 1.0), "ramming ends the charge")
	check(_count_sparks() > sparks_before, "the ram throws the piercer's sparks")
	var melee: Node2D = null
	for member: Node in manager.get("members"):
		if member.has_method("get_attack_damage"):
			melee = member as Node2D
	check(melee == null or is_equal_approx(float(combat.call("forward_attack", melee)), float(melee.call("get_attack_damage"))), "melee operators ram with their current melee damage")
	combat.call("start_forward", null)
	owned.erase("C071")
	first.set("velocity", Vector2.ZERO)
	first.set_physics_process(true)
	room.set_physics_process(true)
	blade.queue_free()
	await _wait_game(0.1)

## 专属掉落：穿刺手出场开始计时，阵亡时按用时结算，只可能掉前进号。
func _drop_case() -> void:
	var state: Node = root.get_node("GameState")
	var piercer: Node2D = _spawn_piercer(Vector2(320, 224))
	check(piercer.has_meta(&"collectible_boss_started"), "the piercer starts its drop timer when it enters")
	piercer.set_meta(&"collectible_boss_elapsed", 42.0)
	piercer.call("_take_damage", 99999.0, null, &"direct", true)
	var claims: Dictionary = state.get("collectible_boss_claims") as Dictionary
	check(claims.has("sarkaz_piercer"), "the piercer settles its exclusive drop on death")
	if claims.has("sarkaz_piercer"):
		var claim: Dictionary = claims["sarkaz_piercer"]
		check(str(claim.get("collectible_id", "")) == ("C071" if bool(claim.get("granted", false)) else "") and is_equal_approx(float(claim.get("seconds", 0.0)), 42.0), "the drop can only be 前进号 and uses the piercer's own time")
	await _wait_game(1.7)

## 美术与音乐：动作表与特效表按名接入；Boss房音乐与另外两间2-8相同。
func _art_music_case() -> void:
	var frames: SpriteFrames = load("res://resources/animation/sarkaz/enemy_sarkaz_piercer_frames.tres") as SpriteFrames
	var actions: bool = true
	for name: StringName in [&"move", &"idle", &"windup", &"charge", &"impact", &"stun", &"death"]:
		actions = actions and frames.has_animation(name)
	check(actions and frames.get_frame_count(&"move") == 4 and frames.get_frame_count(&"charge") == 4, "action sheet packs move, idle, windup, charge, impact, stun and death")
	var fx: SpriteFrames = load("res://resources/animation/sarkaz/sarkaz_piercer_fx_frames.tres") as SpriteFrames
	check(fx.has_animation(&"air") and fx.has_animation(&"sparks") and not fx.get_animation_loop(&"sparks"), "fx sheet packs the air loop and one-shot sparks")
	var stream: AnimatedSprite2D = currents.find_child("AirStream", true, false) as AnimatedSprite2D
	check(stream != null and stream.animation == &"air", "gaps show the authored air current animation")
	var audio: Node = root.get_node("AudioManager")
	var piercer_bgm: Variant = audio.call("bgm_for_scene", PIERCER_ROOM)
	check(piercer_bgm == audio.call("bgm_for_scene", "res://scene/battle/layer2/layer2_heart.tscn") and piercer_bgm == audio.call("bgm_for_scene", "res://scene/battle/layer2/layer2_sentinel.tscn"), "马拉松大赛 plays the same Boss room music as the other 2-8 rooms")

## 对白：开场W与穿刺手各一句，战后穿刺手开溜。
func _dialogue_case() -> void:
	var dialogue: Script = _script_of(DIALOGUE)
	check(_lines(load("res://resources/dialogue/ch3_piercer_intro.tres")) == ["W：脑袋尖尖那位，我们是来……", "穿刺手：耶！我们是冠军！"], "马拉松大赛 opening lines")
	check(_lines(dialogue.call("story_lines", "ch3_piercer_outro") as Resource) == ["穿刺手：我溜了，你跑不过我不信不……呃啊"], "马拉松大赛 closing line")

## 运行时加载依赖 autoload 的脚本。
func _script_of(path: String) -> Script:
	return load(path) as Script

## 台词资源 -> ["说话人：台词"]。
func _lines(resource: Resource) -> Array:
	var result: Array = []
	if resource == null:
		return result
	for line: Resource in resource.get("lines"):
		result.append("%s：%s" % [str(line.get("speaker")), str(line.get("text"))])
	return result
