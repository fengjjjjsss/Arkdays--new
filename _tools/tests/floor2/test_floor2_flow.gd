## ===== End-to-end chapter, shared gate, rewards and retry verification =====
extends SceneTree

var checks: int = 0 ## Assertion count.
var failures: int = 0 ## Failure count propagated to exit status.
var gs: Node ## Autoload loaded before dynamic scene resources.

## Defer until autoload scripts and class registration have initialized.
func _initialize() -> void:
	_run.call_deferred()

## Verify every actual room, route marker, and reward boundary in the expanded chapter.
func _run() -> void:
	print("FLOOR2_STAGE: initialize")
	gs = root.get_node("GameState")
	gs.call("reset_run")
	var design: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://docs/floor2_design.json")) as Dictionary
	var rooms: Array = design.get("rooms", [])
	var menu: Node = root.get_node("DevMenu")
	var levels: Array = menu.get("LEVELS")
	var list: Node = menu.get_node("DevMenu").find_child("LevelList", true, false)
	var entries: Array = menu.call("room_entries")
	_expect(list != null and list.get_child_count() == entries.size(), "scroll menu includes every registered room")
	## 现行路线是按种子随机选路（EarlyFloorRoute / Chapter4Route，见 test_early_floor_routes），
	## 出口 next_level_path 由运行时路线写入，F1 列表不再是线性章节顺序；
	## `index` 是跳关进度（jump_to_level），平行房共享同一进度，因此只校验可加载与进度范围。
	for entry: Dictionary in levels:
		_expect(ResourceLoader.exists(str(entry["path"])), "debug entry scene exists " + str(entry["name"]))
		_expect(int(entry["index"]) >= 0 and int(entry["index"]) <= 36, "debug progress index in campaign range " + str(entry["name"]))
	await _test_first_reward()
	var since_reward: int = 0
	for room: Dictionary in rooms:
		if room.get("role") == "safe_room":
			_expect(since_reward >= 2 and since_reward <= 3, "two or three battles between reward stops")
			since_reward = 0
		else:
			since_reward += 1
	gs.call("reset_run")
	for room: Dictionary in rooms:
		var room_id: String = str(room["id"])
		print("FLOOR2_STAGE: room " + room_id)
		var relics_before: int = _collectible_total()
		var claims: int = (gs.get("claimed_rewards") as Array).size()
		## 路线随机：逐房直接载入设计表里的真实场景，不再沿旧线性出口串行走
		await _load_room(str(room["scene"]))
		_expect(current_scene.scene_file_path == str(room["scene"]), "loaded " + room_id)
		var player: Node = current_scene.get_node("Player")
		player.set("dev_invincible", true)
		player.set_physics_process(false)
		var spawner: Node = current_scene.get_node("WaveSpawner")
		spawner.set_process(false)
		if room.get("role") != "safe_room":
			_check_guard_entry(room, spawner)
		## 房间白字标题期间整房冻结（敌人不动、波次不推进），等它真实播完再测走位与波次
		await _wait_title_end()
		print("FLOOR2_STAGE: geometry " + room_id)
		_check_room_geometry(room)
		if room.get("role") != "safe_room":
			print("FLOOR2_STAGE: hound " + room_id)
			await _test_hound_corridor(room)
		_check_room_theme()
		var gate: Node = current_scene.get_node("LevelGate")
		if room.get("role") == "safe_room":
			## 现行口径：前三层奖励房把一件全队遗物列在搜刮页并直接开出口，
			## 不再多轮选效果（见 docs/gameplay.md）。
			_expect(not bool(spawner.get("enabled")), "safe room has no active waves")
			_expect(bool(current_scene.get("_reward_done")), "reward room finishes without an effect choice")
			await _claim_relic()
			_expect(_collectible_total() == relics_before + 1, "reward room offers exactly one relic")
			_expect(bool(gate.get("gate_active")), "relic grant unlocks the existing gate")
			_expect((gs.get("claimed_rewards") as Array).size() == claims + 1, "one reward claim per room")
		else:
			var config: Resource = spawner.get("level_config") as Resource
			var waves: Array = config.get("waves")
			_expect(not waves.is_empty(), "configured battle waves " + room_id)
			_check_wave_markers(waves, room_id)
			var guards: Array[Node] = get_nodes_in_group(&"initial_guard")
			_expect(guards.size() == (room.get("initial_guards", []) as Array).size(), "entry guards exist exactly once " + room_id)
			for guard: Node in guards:
				_expect((spawner.get("_alive_enemies") as Array).count(guard) == 1, "guard registered once " + room_id)
			if room_id == "depot":
				var starting_bonus: int = int(gs.get("damage_bonus"))
				player.set("current_hp", 1)
				player.call("apply_pickup", load("res://resources/pickups/pickup_medkit.tres"))
				_expect(int(player.get("current_hp")) == 1, "medkit is delayed regeneration, not instant healing")
				_expect(int(player.get("_regen_pending")) == 1, "medkit queues one health of regeneration")
				player.call("apply_pickup", load("res://resources/pickups/pickup_pierce.tres"))
				_expect(int(player.get("bullet_pierce")) == 3, "pierce item grants three pierce layers")
				_expect(int(gs.get("damage_bonus")) == starting_bonus, "drops never write run-permanent damage")
				gs.call("restore_room_checkpoint")
				_expect(int(gs.get("damage_bonus")) == starting_bonus, "retry rolls back room pickups")
				player.set("current_hp", 3)
				player.set("shield_cells", 0)
			while int(spawner.call("get_current_wave_index")) < waves.size():
				print("FLOOR2_STAGE: wave %s %d" % [room_id, int(spawner.call("get_current_wave_index"))])
				spawner.call("_begin_spawning")
				spawner.call("_process_spawning", 2.0)
				await physics_frame
				_expect(not get_nodes_in_group(&"enemy").is_empty(), "actual wave enemies spawned " + room_id)
				spawner.call("force_complete_current_wave")
				await physics_frame
			if room == rooms.back():
				# 第三章已接在竞技场之后（floor2_arena.next_level_path -> chapter3_sandridge）：
				# 第二章末关不再弹胜利结算，而是打开出口进入 3-1；"只有终点才结算"这条语义
				# 由章三自己的 test_chapter3_flow.gd 承担（本轮 P0 章三仍是空场，无波次可清）。
				_expect(not paused and bool(gate.get("gate_active")), "chained chapter three opens the shared gate instead of the victory pause")
				paused = false
			else:
				_expect(bool(gate.get("gate_active")), "battle clear opens shared gate")
		if room != rooms.back():
			player.set("current_hp", 3)
			player.set("shield_cells", 1)
			gate.call("_try_transition", player)
			await process_frame
			await process_frame
			await physics_frame
			await physics_frame
			await create_timer(0.12).timeout
			_expect(int(current_scene.get_node("Player").get("shield_cells")) == 1, "gate carries shields")
	print("FLOOR2_STAGE: initial guard retry")
	await _test_initial_guard(rooms)
	print("FLOOR2_STAGE: reward restore")
	await _test_restore_choice()
	print("FLOOR2_STAGE: permanent stats")
	await _test_permanent_layer()
	print("FLOOR2_STAGE: original retry")
	await _test_original_retry()
	gs.call("reset_run")
	_expect(int(gs.get("damage_bonus")) == 0 and (gs.get("claimed_rewards") as Array).is_empty(), "new run clears upgrades and rewards")
	menu.call("_goto_level", levels.back())
	await process_frame
	await process_frame
	await physics_frame
	_expect(int(gs.get("current_level_index")) == int(levels.back()["index"]) and int(gs.get("damage_bonus")) == 0, "actual debug jump starts fresh indexed run")
	current_scene.queue_free()
	current_scene = null
	await process_frame
	await _stop_audio()
	print("FLOOR2_FLOW_PASS: checks=%d failures=%d" % [checks, failures])
	quit.call_deferred(0 if failures == 0 else 1)

## Verify the first-floor supply choice persists through its actual next-room gate.
func _test_first_reward() -> void:
	gs.call("reset_run")
	gs.set("player_hp", 1)
	await _load_room("res://scene/floor1/floor1_reward.tscn")
	await _wait_title_end()
	_check_room_theme()
	_expect(not bool(current_scene.get_node("WaveSpawner").get("enabled")), "first-floor reward is safe")
	await _claim_relic()
	_expect(_collectible_total() == 1, "first-floor reward offers one relic")
	var player: Node = current_scene.get_node("Player")
	var gate: Node = current_scene.get_node("LevelGate")
	# 【必须真的走进去】以前这里直接调 LevelGate._try_transition(player)，绕过了 Area2D，
	# 于是"CollisionShape2D 忘了 add_child 入树 → body_entered 永不触发 → 全游戏出口失效"
	# 这个真实事故完全测不出来。现在把玩家挪到出口上，等 body_entered 自己触发。
	_expect(gate != null and player is Node2D, "first-floor reward has gate and player")
	if gate != null and player is Node2D:
		(player as Node2D).global_position = (gate as Node2D).global_position
	for frame: int in range(30):
		await process_frame
		# change_scene_to_file 期间 current_scene 会短暂为 null（先释放旧场景再实例化新的）
		if current_scene == null:
			continue
		if current_scene.scene_file_path != "res://scene/floor1/floor1_reward.tscn":
			break
	var landed: String = current_scene.scene_file_path if current_scene != null else ""
	# 等到新房间真正初始化完成：floor2_room.gd 的驻守生成是 call_deferred，
	# 场景刚切换时守卫还没进树，这里多等几帧再让后面的驻守断言跑。
	for frame: int in range(4):
		await process_frame
	await physics_frame
	## 第二层现有章首初始房（floor2_start），遗物随本局带过去
	_expect(landed == "res://scene/floor2/floor2_start.tscn", "first-floor reward exit leads to the second-floor start room (landed %s)" % landed)
	_expect(_collectible_total() == 1, "first-floor relic carries into second chapter")

## Inspect actual atlas pixels on every walkable tile; missing/transparent floors fail.
func _check_room_geometry(room: Dictionary) -> void:
	var ground: TileMapLayer = current_scene.get_node("GroundTileMapLayer") as TileMapLayer
	var player: Node2D = current_scene.get_node("Player") as Node2D
	var layout: Array = room.get("layout", [])
	var pixels_checked: Dictionary = {}
	for y: int in range(layout.size()):
		var row: String = str(layout[y])
		for x: int in range(row.length()):
			if row[x] != ".":
				continue
			var cell: Vector2i = Vector2i(x, y)
			var tile: TileData = ground.get_cell_tile_data(cell)
			_expect(tile != null and tile.get_collision_polygons_count(0) == 0, str(room["id"]) + " walkable ground " + str(cell))
			if tile == null:
				continue
			var source_id: int = ground.get_cell_source_id(cell)
			var coords: Vector2i = ground.get_cell_atlas_coords(cell)
			var key: String = str(source_id) + ":" + str(coords)
			if pixels_checked.has(key):
				continue
			pixels_checked[key] = true
			var atlas: TileSetAtlasSource = ground.tile_set.get_source(source_id) as TileSetAtlasSource
			var image: Image = atlas.texture.get_image()
			var region: Rect2i = atlas.get_tile_texture_region(coords)
			var opaque: bool = true
			for py: int in range(region.position.y, region.end.y):
				for px: int in range(region.position.x, region.end.x):
					opaque = opaque and image.get_pixel(px, py).a >= 0.99
			_expect(opaque, str(room["id"]) + " opaque imported floor atlas " + key)
	var map_rid: RID = ground.get_navigation_map()
	for child: Node in current_scene.get_children():
		if not (child is Marker2D or child.name == "LevelGate"):
			continue
		var marker: Node2D = child as Node2D
		var tile: TileData = ground.get_cell_tile_data(ground.local_to_map(marker.position))
		_expect(tile != null and tile.get_collision_polygons_count(0) == 0, str(room["id"]) + " floor marker " + str(child.name))
		var route: PackedVector2Array = NavigationServer2D.map_get_path(map_rid, player.global_position, marker.global_position, true)
		_expect(not route.is_empty(), str(room["id"]) + " actual navigation " + str(child.name))
	for passage: Dictionary in room.get("narrow_passages", []):
		var bounds: Array = passage["rect"]
		_expect(mini(int(bounds[2]) - int(bounds[0]) + 1, int(bounds[3]) - int(bounds[1]) + 1) == 2, str(room["id"]) + " two-tile assault corridor")
		for y: int in range(int(bounds[1]), int(bounds[3]) + 1):
			for x: int in range(int(bounds[0]), int(bounds[2]) + 1):
				var tile: TileData = ground.get_cell_tile_data(Vector2i(x, y))
				_expect(tile != null and tile.get_collision_polygons_count(0) == 0, str(room["id"]) + " actual narrow floor " + str(Vector2i(x, y)))
	if str(room["id"]) in ["canal", "junction", "foundry"]:
		var leading_edges: Dictionary = {}
		for row_value: String in layout:
			var start: int = row_value.find(".")
			if start >= 0:
				leading_edges[start] = true
		_expect(leading_edges.size() > 1, str(room["id"]) + " irregular traversable silhouette")
	var overlay: TileMapLayer = current_scene.get_node("OverLayTileMapLayer") as TileMapLayer
	for spawn: Dictionary in room.get("spawn_cells", []):
		var marker: Node2D = current_scene.get_node(str(spawn["name"])) as Node2D
		var door_positions: Array = marker.get_meta("door_positions", [])
		_expect(door_positions.size() == (spawn.get("gate_cells", []) as Array).size() and door_positions.size() >= 2, str(room["id"]) + " clustered spawn metadata")
		for door_position: Vector2 in door_positions:
			var actual_position: Vector2 = (current_scene as Node2D).to_global(door_position)
			var path: PackedVector2Array = NavigationServer2D.map_get_path(map_rid, player.global_position, actual_position, true)
			_expect(not path.is_empty(), str(room["id"]) + " each door spawn navigable")
		for gate_cell: Array in spawn.get("gate_cells", []):
			var cell: Vector2i = Vector2i(int(gate_cell[0]), int(gate_cell[1]))
			_expect(overlay.get_cell_source_id(cell) == 1, str(room["id"]) + " grouped animated red door " + str(cell))

## Garrison first attacks wait until the intro fades, and authored checkpoints hold still.
func _check_guard_entry(room: Dictionary, spawner: Node) -> void:
	var authored: Array = room.get("initial_guards", [])
	var guards: Array[Node] = get_nodes_in_group(&"initial_guard")
	_expect(guards.size() == authored.size(), str(room["id"]) + " authored garrison count")
	for index: int in range(authored.size()):
		var guard: Node2D = current_scene.get_node_or_null("InitialGuard%d" % (index + 1)) as Node2D
		var checkpoint: Node2D = current_scene.get_node(str(authored[index]["checkpoint"])) as Node2D
		_expect(guard != null, str(room["id"]) + " authored guard node exists")
		if guard == null:
			continue
		var points: Array = guard.get("patrol_points")
		_expect(guard.global_position.is_equal_approx(checkpoint.global_position) and points.size() == 1 and not bool(guard.get("follow_after_patrol")), str(room["id"]) + " fixed checkpoint garrison")
		_expect(float(guard.get("_cooldown")) >= 4.0, str(room["id"]) + " initial guard attack grace after intro")
		_expect((spawner.get("_alive_enemies") as Array).count(guard) == 1, str(room["id"]) + " unique shared garrison tracking")

## Run the real hound body through each map's first two-tile assault passage.
func _test_hound_corridor(room: Dictionary) -> void:
	var passages: Array = room.get("narrow_passages", [])
	_expect(not passages.is_empty(), str(room["id"]) + " has a physical assault corridor")
	if passages.is_empty():
		return
	for enemy: Node in get_nodes_in_group(&"enemy"):
		enemy.set_physics_process(false)
	var route: Array = passages[0]["route"]
	var start_marker: Node2D = current_scene.get_node(str(route[0])) as Node2D
	var exit_marker: Node2D = current_scene.get_node(str(route[1])) as Node2D
	var scene: PackedScene = load("res://resources/enemies/reunion/enemy_reunion_hound.tscn") as PackedScene
	var hound: CharacterBody2D = scene.instantiate() as CharacterBody2D
	hound.name = "CorridorProbeHound"
	current_scene.add_child(hound)
	hound.global_position = start_marker.global_position
	var points: Array[Vector2] = [start_marker.global_position, exit_marker.global_position]
	hound.call("set_patrol_points", points, 1, false)
	await physics_frame
	await physics_frame
	var arrived: bool = false
	var start_position: Vector2 = start_marker.global_position
	var closest: float = hound.global_position.distance_to(exit_marker.global_position)
	for tick: int in range(180):
		await physics_frame
		closest = minf(closest, hound.global_position.distance_to(exit_marker.global_position))
		# The existing Enemy controller declares checkpoint arrival at exactly 16px.
		if int(hound.get("_patrol_lap")) >= 1:
			arrived = true
			break
	_expect(arrived and closest <= float(hound.get("NAV_TARGET_DESIRED_DISTANCE")), str(room["id"]) + " real hound crossed N1 -> N2; start=%s target=%s actual=%s closest=%.2f" % [start_position, exit_marker.global_position, hound.global_position, closest])
	print("FLOOR2_CORRIDOR: %s arrived=%s closest=%.2f position=%s" % [str(room["id"]), arrived, closest, hound.global_position])
	hound.queue_free()
	await process_frame

## Resource routes must resolve to actual markers; count unique enemy types dynamically.
func _check_wave_markers(waves: Array, room_id: String) -> void:
	## 非Boss图各删去第二波后再统一减一波；竞技场（碎骨Boss）同样减一波为5波。
	var expected_counts: Dictionary = {"street": 4, "canal": 4, "yard": 4, "depot": 4, "junction": 5, "foundry": 5, "arena": 5}
	_expect(waves.size() == int(expected_counts[room_id]), room_id + " doubled wave count")
	var boss_total: int = 0
	var insects: bool = false
	for wave: Resource in waves:
		var count: int = 0
		for group: Resource in wave.get("spawn_groups"):
			_expect(current_scene.get_node_or_null(str(group.get("spawn_point_name"))) is Marker2D, room_id + " resource spawn marker")
			for point: String in group.get("patrol_points"):
				_expect(current_scene.get_node_or_null(point) is Marker2D, room_id + " resource checkpoint " + point)
			for entry: Resource in group.get("spawn_entries"):
				count += int(entry.get("count"))
				var enemy_scene: PackedScene = entry.get("enemy_scene") as PackedScene
				if enemy_scene.resource_path.contains("skullshatterer"):
					boss_total += int(entry.get("count"))
					_expect(room_id == "arena" and wave == waves.back(), "sole boss occurs in final arena wave")
				insects = insects or enemy_scene.resource_path.get_file().begins_with("enemy_floor2_")
		_expect(count > 0, room_id + " nonempty wave " + str(wave.get("wave_name")))
	_expect(insects, room_id + " original originium insect mixed into waves")
	_expect(boss_total == (1 if room_id == "arena" else 0), room_id + " correct single boss count")

## Guards survive wave-only cleanup, block progress, and respawn on actual UI retry.
func _test_initial_guard(rooms: Array) -> void:
	for room: Dictionary in rooms:
		if (room.get("initial_guards", []) as Array).is_empty():
			continue
		gs.call("reset_run")
		await _load_room(str(room["scene"]))
		var player: Node = current_scene.get_node("Player")
		player.set("dev_invincible", true)
		player.set_physics_process(false)
		var spawner: Node = current_scene.get_node("WaveSpawner")
		spawner.set_process(false)
		spawner.call("_begin_spawning")
		var groups: Array = spawner.get("_group_states")
		_expect(not groups.is_empty(), "actual clustered spawn groups initialized")
		for state: RefCounted in groups:
			var doors: Array = state.get("door_positions")
			_expect(doors.size() >= 2, "group resolves animated door positions")
			for step: int in range(mini(3, doors.size())):
				var expected_position: Vector2 = doors[(int(state.get("count_in_entry")) + int(state.get("entry_index"))) % doors.size()]
				var before: int = (spawner.get("_alive_enemies") as Array).size()
				spawner.call("_spawn_one", state)
				var alive: Array = spawner.get("_alive_enemies")
				_expect(alive.size() == before + 1, "one actual enemy per door-cycle step")
				if alive.size() == before + 1:
					var spawned: Node2D = alive.back() as Node2D
					_expect(spawned.global_position.is_equal_approx(expected_position), "actual enemy emerges from selected clustered door")
		for tick: int in range(100):
			if int(spawner.get("_state")) != 2:
				break
			spawner.call("_process_spawning", 1.1)
		for enemy: Node in get_nodes_in_group(&"enemy"):
			if not bool(enemy.get_meta("initial_guard", false)):
				enemy.queue_free()
		await physics_frame
		await process_frame
		spawner.call("_process", 0.01)
		_expect(int(spawner.call("get_current_wave_index")) == 0, "living initial guard blocks first-wave completion")
		_expect(not bool(current_scene.get_node("LevelGate").get("gate_active")), "living guard cannot unlock exit")
		current_scene.get_node("UI").call("_show_game_over")
		current_scene.get_node("UI").call("_restart_game")
		await process_frame
		await process_frame
		await physics_frame
		await physics_frame
		await create_timer(0.12).timeout
		var guards: Array[Node] = get_nodes_in_group(&"initial_guard")
		_expect(guards.size() == (room["initial_guards"] as Array).size(), "actual retry respawns original guard count")
		var fresh_spawner: Node = current_scene.get_node("WaveSpawner")
		_check_guard_entry(room, fresh_spawner)
		for guard: Node in guards:
			_expect((fresh_spawner.get("_alive_enemies") as Array).count(guard) == 1, "retry guard is registered once")
		break


## Load a real map and let deferred setup and navigation synchronize.
func _load_room(path: String) -> void:
	print("FLOOR2_STAGE: loading " + path)
	paused = false
	change_scene_to_file(path)
	await process_frame
	await process_frame
	await physics_frame
	await physics_frame

	await create_timer(0.12).timeout
	paused = false

## First-floor retries preserve restored entry HP/shields after inherited ready order.
func _test_original_retry() -> void:
	for original: String in ["floor1_0", "floor1_1", "floor1_2", "floor1_3", "floor1_4"]:
		gs.call("reset_run")
		gs.set("player_hp", 1)
		gs.set("player_shield", 2)
		await _load_room("res://scene/floor1/" + original + ".tscn")
		var checkpoint: Dictionary = gs.get("room_checkpoint")
		_expect(int(checkpoint.get("hp", -1)) == 1 and int(checkpoint.get("shield", -1)) == 2, "first-floor entry checkpoint " + original)
		var player: Node = current_scene.get_node("Player")
		player.set("current_hp", 0)
		player.set("shield_cells", 0)
		current_scene.get_node("UI").call("_show_game_over")
		current_scene.get_node("UI").call("_restart_game")
		await process_frame
		await process_frame
		await create_timer(0.12).timeout
		_expect(int(current_scene.get_node("Player").get("current_hp")) == 1 and int(current_scene.get_node("Player").get("shield_cells")) == 2, "actual UI retry restores entry HP/shield " + original)

## 奖励房遗物只发一次：重访（重试/再进）不重复发放，出口保持开放。
func _test_restore_choice() -> void:
	gs.call("reset_run")
	gs.set("player_hp", 1)
	await _load_room("res://scene/floor2/floor2_reward1.tscn")
	await _wait_title_end()
	await _claim_relic()
	var relics: int = _collectible_total()
	_expect(relics == 1, "first visit grants one relic")
	await _load_room("res://scene/floor2/floor2_reward1.tscn")
	_expect(_collectible_total() == relics, "revisit does not grant a second relic")
	_expect(bool(current_scene.get("_reward_done")), "revisit keeps the reward finished")
	_expect(bool(current_scene.get_node("LevelGate").get("gate_active")), "revisit keeps the exit open")
	_expect((gs.get("claimed_rewards") as Array).count("reward1") == 1, "reward claim recorded once")

## Permanent relics survive room changes and timed-buff expiration.
func _test_permanent_layer() -> void:
	gs.call("reset_run")
	await _load_room("res://scene/floor2/floor2_reward1.tscn")
	await _wait_title_end()
	await _claim_relic()
	var relics: Dictionary = (gs.get("collectibles") as Dictionary).duplicate()
	_expect(not relics.is_empty(), "reward room grants a relic")
	await _load_room("res://scene/floor2/floor2_street.tscn")
	_expect(gs.get("collectibles") == relics, "relics carry across rooms")
	var player: Node = current_scene.get_node("Player")
	player.set_physics_process(false)
	## 旧共享标量与每角色效果是相加关系：这里固定 +2 验证真实弹丸伤害
	gs.set("damage_bonus", 2)
	player.call("_spawn_bullet", Vector2.RIGHT)
	var last_bullet: Node = current_scene.get_child(current_scene.get_child_count()-1)
	_expect(int(last_bullet.get("damage")) >= 3, "permanent damage assigned to actual projectile")

## Check actual inherited fonts, including Button theme propagation.
func _check_room_theme() -> void:
	var ui: Node = current_scene.get_node("UI")
	var hud_font: Font = (ui.get("_wave_label") as Label).get_theme_font("font")
	# 属性栏与拾取反馈已统一到 ui.gd 的 HUD 之下（不再是 UI CanvasLayer 的直挂子节点），
	# 因此按名字递归查找。
	var status: Label = ui.find_child("RunStats", true, false) as Label
	var notice: Label = ui.find_child("PickupNotice", true, false) as Label
	_expect(status != null, "shared HUD has RunStats label")
	_expect(notice != null, "shared HUD has PickupNotice label")
	if status == null or notice == null:
		return
	_expect(status.get_theme_font("font") == hud_font and status.get_theme_font_size("font_size") == 16, "stats uses actual first-floor font and size")
	_expect(notice.get_theme_font("font") == hud_font, "pickup text uses first-floor font")
	_expect(hud_font.has_char("伤".unicode_at(0)) and hud_font.has_char("盾".unicode_at(0)), "pixel font supports displayed Chinese glyphs")
	var panel: Control = ui.get_node_or_null("RewardChoices") as Control
	if panel != null:
		var box: Control = panel.get_child(0) as Control
		for child: Node in box.get_children():
			if child is Button:
				_expect((child as Button).get_theme_font("font") == hud_font, "reward button inherits first-floor font")

## Record each observed assertion without hiding later failures.
## Stop audio before headless teardown so audio-thread playback references flush.
func _stop_audio() -> void:
	var audio: Node = root.get_node("AudioManager")
	for voice: Node in audio.get_children():
		if voice is AudioStreamPlayer:
			(voice as AudioStreamPlayer).stop()
			(voice as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout

## 全队遗物（藏品）总件数。
## 奖励房遗物列在搜刮页：先走到中央宝箱前打开，等搜刮展开后经真实界面领取全部未领藏品并关闭。
func _claim_relic() -> void:
	for index: int in range(20):
		await process_frame
	var chest: Node2D = current_scene.get_node_or_null("RewardChest") as Node2D
	if chest != null and not bool(chest.get("is_open")):
		for attempt: int in range(240):
			for actor: Node in get_nodes_in_group("player"):
				(actor as Node2D).global_position = chest.global_position + Vector2(0, 14)
			if bool(chest.call("try_open")):
				break
			await process_frame
		_expect(bool(chest.get("is_open")), "reward chest opens from its front")
		for index: int in range(20):
			await process_frame
	var flow: Node = current_scene.get_node_or_null("EarlyFloorFlow")
	var loot_ui: Node = flow.get("loot_ui") as Node if flow != null else null
	if loot_ui == null:
		return
	var backend: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	for item: Dictionary in backend.call("items", str(loot_ui.get("room_key"))):
		if str(item["kind"]) == "collectible" and not bool(item["claimed"]) and not bool(item["abandoned"]):
			loot_ui.call("claim_item", str(item["id"]))
	loot_ui.call("close_loot")

func _collectible_total() -> int:
	var total: int = 0
	for count: Variant in (gs.get("collectibles") as Dictionary).values():
		total += int(count)
	return total

## 等房间白字标题播完（标题期间 UI 把整房设为 DISABLED；最多等 8 秒）。
func _wait_title_end() -> void:
	var ui: Node = current_scene.get_node_or_null("UI")
	var deadline: int = Time.get_ticks_msec() + 8000
	while ui != null and bool(ui.get("level_intro_playing")) and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect(ui == null or not bool(ui.get("level_intro_playing")), "room title finished before gameplay checks")

## Record each observed assertion without hiding later failures.
func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FLOW FAIL: " + message)
