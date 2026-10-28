## ===== 百夫长真实末关时序、技能与余波专项 =====
extends "res://_tools/tests/support/test_harness.gd"

var room: Node2D
var boss: Variant
var spawner: Variant
var cleared: int = 0

## 等待自动加载初始化后进入真实末关。
func _initialize() -> void:
	call_deferred("_run")

## 累计所有失败，非零退出而不是只看引擎退出码。
## 用真实危险节点验证攻击，而强制清波只用于阶段连接专项。
func _run() -> void:
	await process_frame
	root.get_node("GameState").call("reset_run")
	check(change_scene_to_file("res://scene/chapter3/chapter3_heart.tscn") == OK, "load actual heart room")
	await scene_changed
	room = current_scene as Node2D
	for frame: int in range(8):
		await process_frame
	var platform_count: int = get_nodes_in_group(&"tactical_platform").size()
	check(platform_count == 6, "user-authored room contains six platforms (用户在编辑器中新增了第六座高台)")
	var map_routes: RefCounted = load("res://scene/world/ground_route_grid.gd").for_room(room)
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	var grid: AStarGrid2D = map_routes.get("grid") as AStarGrid2D
	var initial_tiles: Dictionary = {}
	for cell: Vector2i in ground.get_used_cells():
		initial_tiles[cell] = ground.get_cell_atlas_coords(cell)
	var fifth: Node2D = room.get_node("TacticalPlatform5") as Node2D
	check(fifth.position == Vector2(320, 400), "fifth platform matches its baked four-cell footprint")
	## 用户在编辑器里新画的第六座高台：节点位置必须落在那块 2x2 台面瓦片中心，否则登台/毁台都会错位。
	var sixth: Node2D = room.get_node_or_null("TacticalPlatform6") as Node2D
	check(sixth != null, "第六座高台节点存在（用户新增）")
	if sixth != null:
		check(sixth.position == Vector2(368, 32), "第六座高台对齐用户画的 2x2 台面（cells 22,1-23,2）")
		check(is_equal_approx((sixth.get("platform_size") as Vector2).x, 32.0), "第六座高台尺寸与其它台一致（32x32）")
		check((room.get_node("GroundTileMapLayer") as TileMapLayer).get_cell_source_id(Vector2i(22, 1)) >= 0, "第六座高台下方瓦片存在")
		check(not (map_routes.call("find_path", room.get_node("Player").position, sixth.position + Vector2(0, 24)) as PackedVector2Array).is_empty(), "第六座高台可从下方地面到达")
		for marker_name: String in ["Outer1", "Outer3", "Outer6"]:
			check(room.get_node_or_null(marker_name) != null, "外围检查点存在: " + marker_name)
	check(not (map_routes.call("find_path", room.get_node("Player").position, room.get("resident_boss_position")) as PackedVector2Array).is_empty(), "resident boss reachable from player outside enclosed center")
	for marker_name: String in ["W5", "W6", "N1", "N2"]:
		check(not (map_routes.call("find_path", room.get_node("Player").position, room.get_node(marker_name).position) as PackedVector2Array).is_empty(), "adapted patrol marker reachable: " + marker_name)

	boss = room.get_node("Centurion")
	spawner = room.get_node("WaveSpawner")
	## 生命数值以真实资源为准；阶段比例独立验证，避免资源调参使行为断言过期。
	var resident_config: Resource = load("res://resources/enemies/sarkaz/enemy_sarkaz_centurion.tres") as Resource
	var summon_config: Resource = load("res://resources/enemies/sarkaz/enemy_sarkaz_caster.tres") as Resource
	var resident_hp: int = int(resident_config.get("max_hp"))
	var summon_hp: int = int(summon_config.get("max_hp"))
	var phase_three_hp: float = float(resident_hp) * 0.35
	check(boss != null and boss.max_hp == resident_hp, "resident HP matches actual centurion resource")
	check(spawner.level_config.waves.size() == 6 and spawner.get_current_wave_index() == -1, "resident exists before first ordinary wave")
	check(boss not in spawner._alive_enemies, "invincible resident does not block ordinary clear")
	check(bool(boss.call("is_centurion_invulnerable")), "first phase invulnerable")
	boss._take_damage(999.0)
	check(is_equal_approx(float(boss.current_hp), float(resident_hp)), "phase one rejects real damage")
	var ui: Node = room.get_node("UI")
	if bool(ui.get("level_intro_playing")):
		await ui.level_intro_finished
	for frame: int in range(6):
		await physics_frame
	var manager: Node = room.get_node("MainlineSquad")
	# 2-8 入场先播 W 与百夫长的对峙：测试直接推进完成，战斗随后才真正开始。
	if str(manager.get("phase")) != "playing":
		manager.call("_finish_story")
		await process_frame
	room.set_process(false)
	spawner.set_process(false)
	manager.set_physics_process(false)
	manager.set_process(false)
	for ai: Node in manager.get("_ais"):
		ai.set_physics_process(false)
	for actor: Node in manager.get("members"):
		actor.set_physics_process(false)
		actor.set("current_hp", 50.0)
		actor.set("shield_cells", 0)
		(actor as Node2D).position = Vector2(420, 300)
	boss.set_physics_process(false)
	spawner.all_waves_cleared.connect(_on_cleared)
	boss.call("_begin_attack")
	check(get_nodes_in_group(&"centurion_hazard").size() == 3, "phase one places warning at all three allies")
	for hazard: Node in get_nodes_in_group(&"centurion_hazard"):
		check(is_equal_approx(float(hazard.get("radius")), 14.4), "phase one pillar radius shrinks20percent")
		check(hazard.get("kind") == "pillar" and is_equal_approx(float(hazard.get("warning_duration")), 0.8), "each pillar warns 0.8s")
		check((hazard as Node2D).global_position.is_equal_approx(Vector2(420, 300)), "pillar locks initial position")
		(hazard as Node2D).set_physics_process(false)
		(hazard as Node2D).queue_free()
	boss.call("_cancel_action")
	await process_frame
	boss.call("_begin_platform_waves")
	check((boss.get("_locked_platforms") as Array).size() == 3, "only three platforms locked")
	boss.call("_step_platform_waves", 0.01, false)
	check(_kind("wave").size() == 3, "three first shockwaves")
	check(_kind("platform_lock").size() == 3, "only three locked platforms show red demon eyes")
	for hazard: Node in _kind("wave"):
		check(float(hazard.get("warning_duration")) == 0.0, "platform shockwaves have no delayed warning")
		check(bool(hazard.get("inspire")), "phase one waves inspire")
		clear_hazard(hazard)
	boss.call("_cancel_action")
	await process_frame
	for index: int in range(6):
		spawner.force_complete_current_wave()
		await process_frame
	check(int(boss.get("phase")) == 2 and not bool(boss.call("is_centurion_invulnerable")), "last ordinary wave and guard unlock second phase")
	check(boss in spawner._alive_enemies, "boss now registered for final clear")
	check(cleared == 0 and int(ui.get("_game_state")) != 4, "no premature victory")
	var targets: Array = manager.get("members")
	var skull: Node2D = targets[2] as Node2D
	skull.position = fifth.position + Vector2(-28, 0)
	check(bool(fifth.call("try_mount", skull)), "fifth platform supports real ally mounting")
	check(bool(fifth.call("force_dismount", skull)), "fifth platform permits collision-safe forced descent")
	check(not bool(skull.get("is_elevated")), "fifth platform descent releases height state")
	var occupied: Variant = room.get_node("TacticalPlatform1")
	skull.position = occupied.position + Vector2(0, 28)
	check(occupied.try_mount(skull as CharacterBody2D), "ally occupies a platform for priority")
	boss.call("_begin_platform_waves")
	check(occupied in (boss.get("_locked_platforms") as Array), "occupied platform chosen with priority")
	boss.call("_step_platform_waves", 3.2, false)
	check(get_nodes_in_group(&"centurion_summon").size() <= 2 and get_nodes_in_group(&"centurion_summon").size() >= 1, "empty locked platforms summon ordinary casters up to the new cap of 2 without replacing occupants")
	for summon: Node in get_nodes_in_group(&"centurion_summon"):
		check((summon).max_hp == summon_hp and bool(summon.get("on_platform")), "ordinary caster matches resource HP and mounts selected platform")
		check(is_equal_approx(float(summon.get("caster_laser_length")), 130.0) and is_equal_approx(float(summon.get("caster_attack_interval")), 5.0), "ordinary caster keeps the 130px / 5s laser")
		check(summon in spawner._alive_enemies, "summon tracked for victory")
		(summon as Node2D).set_physics_process(false)
	for hazard: Node in get_nodes_in_group(&"centurion_hazard"):
		if hazard.get("kind") == "wave":
			check(not bool(hazard.get("inspire")), "phase two waves have no inspiration")
		clear_hazard(hazard)
	boss.call("_cancel_action")
	await process_frame
	boss.call("_begin_attack")
	boss.call("_step_action", 0.41)
	var blades: Array[Node] = _kind("blade")
	check(blades.size() == 1 and float(blades[0].get("reach")) == 180.0, "phase two emits one finite sword wave")
	for hazard: Node in get_nodes_in_group(&"centurion_hazard"):
		clear_hazard(hazard)
	boss.call("_cancel_action")
	await process_frame
	boss._take_damage(999.0)
	check(int(boss.get("phase")) == 3 and is_equal_approx(boss.current_hp, phase_three_hp) and bool(boss.get("transitioning")), "fatal second-phase hit cannot skip 35percent transition")
	boss._take_damage(999.0)
	check(is_equal_approx(float(boss.current_hp), phase_three_hp), "transition is invulnerable")
	boss.call("_step_platform_waves", 4.1, true)
	check(_kind("wave").size() == platform_count * 9, "nine shockwaves emitted for every authored platform")
	for hazard: Node in _kind("wave"):
		check(not bool(hazard.get("inspire")), "transition does not inspire")
	boss.call("_step_platform_waves", 1.5, true)
	check(not bool(boss.get("transitioning")) and bool(room.get("_supply_started")), "final wave finishes before terrain destruction and supplies")
	check(get_nodes_in_group(&"tactical_platform").is_empty(), "all platforms destroyed")
	for cell: Vector2i in [Vector2i(19, 24), Vector2i(20, 24), Vector2i(19, 25), Vector2i(20, 25)]:
		check(ground.get_cell_atlas_coords(cell) == Vector2i(4, 0) and not grid.is_point_solid(cell), "fifth platform rubble has real open navigation: " + str(cell))
	for cell: Vector2i in [Vector2i(18, 23), Vector2i(19, 23), Vector2i(20, 23), Vector2i(18, 24), Vector2i(18, 25)]:
		check(ground.get_cell_atlas_coords(cell) == initial_tiles[cell], "fifth platform destruction preserves surrounding floor: " + str(cell))
	## 新加那台的台面也必须一起变成可走碎石，不能留下悬空碰撞体
	for cell: Vector2i in [Vector2i(22, 1), Vector2i(23, 1), Vector2i(22, 2), Vector2i(23, 2)]:
		check(not grid.is_point_solid(cell), "sixth platform rubble is walkable: " + str(cell))

	for summon: Node in get_nodes_in_group(&"centurion_summon"):
		check(not bool(summon.get("on_platform")), "existing summon survives on ground")
	for hazard: Node in get_nodes_in_group(&"centurion_hazard"):
		clear_hazard(hazard)
	await process_frame
	## 三连斩仍必须是"依次"而不是同帧扇形；推进步长读代码常量，避免挥剑加快后过期。
	var centurion_script: GDScript = load("res://resources/enemies/sarkaz/sarkaz_centurion.gd") as GDScript
	var slash_constants: Dictionary = centurion_script.get_script_constant_map()
	var slash_windup: float = float(slash_constants["SLASH_WINDUP"])
	var slash_gap: float = float(slash_constants["SLASH_GAP"])
	boss.call("_begin_attack")
	boss.call("_step_action", slash_windup + 0.01)
	check(_kind("blade").size() == 1, "third phase first slash only")
	boss.call("_step_action", slash_gap)
	check(_kind("blade").size() == 2, "second slash delayed")
	boss.call("_step_action", slash_gap)
	blades = _kind("blade")
	check(blades.size() == 3, "third slash delayed, not simultaneous fan")
	check(float(blades[0].get("reach")) == 240.0, "third phase longer range")
	var first: Vector2 = blades[0].get("direction") as Vector2
	var last: Vector2 = blades[2].get("direction") as Vector2
	check(is_equal_approx(absf(first.angle_to(last)), PI / 6.0), "sequential fan covers30degrees")
	for hazard: Node in get_nodes_in_group(&"centurion_hazard"):
		clear_hazard(hazard)
	boss.call("_cancel_action")
	await process_frame
	boss.call("_begin_fire")
	check(_kind("roaming_fire").size() == 5, "five roaming pillars on legal ground")
	for hazard: Node in _kind("roaming_fire"):
		check(float(hazard.get("speed")) == 75.0 and float(hazard.get("duration")) == 8.0, "fast roaming parameters")
	## 火柱肆虐期间百夫长剑插地施法：不移动、不出别的招（用户要求）。
	## 这里放开 Boss 自己的 _physics_process 跑真实时间（房间/队伍仍停着），验的不是"调用顺序"。
	var held_position: Vector2 = boss.position
	var channel: float = float(boss.get_script().get_script_constant_map()["FIRE_CHANNEL"])
	boss.set_physics_process(true)
	for frame: int in range(120):
		await physics_frame
	check(str(boss.get("action")) == "fire", "pillar rage keeps the boss channeling")
	check(boss.animated_sprite.animation == &"plant", "pillar rage keeps the planted sword pose")
	check(boss.position.distance_to(held_position) < 0.5, "pillar rage does not move the boss")
	check(channel > 8.0, "channel covers the whole pillar rage (%.2fs)" % channel)
	boss.set("_action_time", channel)
	for frame: int in range(6):
		await physics_frame
	## 收尾后 Boss 恢复自由（可能立刻接普通挥砍），关键是**不再**锁在火柱施法里。
	check(str(boss.get("action")) != "fire", "boss releases the channel once the last pillar collapses")
	boss.set_physics_process(false)
	for hazard: Node in get_nodes_in_group(&"centurion_hazard"):
		clear_hazard(hazard)
	boss.call("_cancel_action")
	await process_frame
	var dash_start: Vector2 = Vector2.INF
	var dash_heading: Vector2 = Vector2.RIGHT
	for cell: Vector2i in ground.get_used_cells():
		if grid.is_point_solid(cell):
			continue
		var candidate: Vector2 = ground.to_global(ground.map_to_local(cell))
		for heading: Vector2 in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
			if not boss.test_move(Transform2D(0.0, candidate), Vector2.ZERO) and not boss.test_move(Transform2D(0.0, candidate), heading * 125.0):
				dash_start = candidate
				dash_heading = heading
				break
		if dash_start.is_finite():
			break
	check(dash_start.is_finite(), "user map has a real unobstructed dash corridor")
	boss.position = dash_start
	for actor: Node2D in manager.get("members"):
		actor.position = dash_start + dash_heading * 200.0
	boss.call("_begin_charge", dash_start + dash_heading * 200.0)
	boss.call("_step_charge", 0.81)
	check((boss.get("velocity") as Vector2).length() > 0.0 and str(boss.get("action")) == "charge", "actual body starts rotating dash")
	boss.call("_step_charge", 0.61)
	check(_kind("blade").size() == 3, "third phase dash adds sword fan")
	boss.call("_cancel_action")
	for hazard: Node in get_nodes_in_group(&"centurion_hazard"):
		clear_hazard(hazard)
	await process_frame
	boss._take_damage(999.0)
	check(boss.is_dead and bool(room.get("_boss_defeated")), "boss death delivered to room")
	room.call("_process", 3.1)
	check(get_nodes_in_group(&"centurion_supply").size() == 4 and int(room.get("_supply_batch")) == 1, "first supply appears after boss death")
	check(cleared == 0, "future batches prevent immediate completion")
	room.call("_process", 15.0)
	check(get_nodes_in_group(&"centurion_supply").size() == 8 and int(room.get("_supply_batch")) == 2, "both authored aftershock waves appear (three blades plus one archer each)")
	room.call("_process", 15.0)
	check(get_nodes_in_group(&"centurion_supply").size() == 8 and int(room.get("_supply_batch")) == 2, "no third wave beyond the two authored batches")
	var guaranteed: int = 0
	for enemy: Node in get_nodes_in_group(&"centurion_supply"):
		if (enemy).config.pickup_drop_chance == 1.0:
			guaranteed += 1
	check(guaranteed == 4, "two guaranteed pickups per batch")
	check(cleared == 0, "live summons and supplies block victory")
	for enemy: Variant in spawner._alive_enemies.duplicate():
		enemy.queue_free()
	for frame: int in range(3):
		await process_frame
	room.call("_process", 0.01)
	check(cleared == 1 and bool(room.get("_completion_sent")), "only full boss plus summon plus aftershock clear completes room")
	paused = false
	room.call("_process", 1.0)
	check(cleared == 1, "completion emitted exactly once")
	check(change_scene_to_file("res://scene/chapter3/chapter3_heart.tscn") == OK, "retry reloads actual room")
	await scene_changed
	room = current_scene as Node2D
	for frame: int in range(4):
		await process_frame
	check(get_nodes_in_group(&"tactical_platform").size() == platform_count, "retry restores all authored platforms")
	boss = room.get_node("Centurion")
	check(is_equal_approx(float(boss.current_hp), float(resident_hp)) and int(boss.get("phase")) == 1, "retry restores invincible fullHP resident")
	check(not bool(room.get("_supply_started")) and int(room.get("_supply_batch")) == 0, "retry removes previous pending supply schedule")
	room.set_process(false)
	spawner = room.get_node("WaveSpawner")
	spawner.set_process(false)
	spawner.call("_start_next_wave")
	for index: int in range(6):
		spawner.call("force_complete_current_wave")
		await process_frame
	check(int(boss.get("phase")) == 2, "developer ordinary clear still unlocks phase two")
	spawner.call("force_complete_current_wave")
	for frame: int in range(3):
		await process_frame
	check(bool(room.get("_boss_defeated")) and bool(room.get("_supply_started")), "F1 direct boss removal cannot leave permanent victory blocker")
	room.call("_process", 34.0)
	check(int(room.get("_supply_batch")) == 2 and get_nodes_in_group(&"centurion_supply").size() == 8, "F1 removal still schedules both aftershock batches")
	print("CENTURION_BOSS_PASS: checks=%d failures=%d" % [checks, failures])
	current_scene = null
	room.queue_free()
	boss = null
	spawner = null
	room = null
	for frame: int in range(8):
		await process_frame
	for node: Node in root.get_node("AudioManager").get_children():
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
			(node as AudioStreamPlayer).stream = null
	OS.delay_msec(80)
	quit(0 if failures == 0 else 1)

## 记录真实最终结算信号。
func _on_cleared() -> void:
	cleared += 1

## 查询每类实际生成的危险节点。
func _kind(kind: String) -> Array[Node]:
	var result: Array[Node] = []
	for node: Node in get_nodes_in_group(&"centurion_hazard"):
		if str(node.get("kind")) == kind:
			result.append(node)
	return result

## 冻结并释放夹具危险，避免时序断言被队员倒地影响。
func clear_hazard(hazard: Node) -> void:
	hazard.set_physics_process(false)
	hazard.queue_free()
