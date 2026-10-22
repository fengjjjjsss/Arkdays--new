## ===== 2-8 高台盘点：找出地图上所有"高台瓦片块"并与 TacticalPlatform 节点对照 =====
## 运行: godot --headless --path . --script res://_tools/diagnostics/probe_heart_platforms.gd
## 用途：用户在 Godot 里画了新高台后，用这个确认"瓦片块"和"可登台节点"是否一一对应。
extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

## 该点是否有指定层的碰撞体（1=World普通墙，16=高台身体）。
func _layer_hit(room: Node2D, point: Vector2, mask: int) -> bool:
	var query: PhysicsPointQueryParameters2D = PhysicsPointQueryParameters2D.new()
	query.position = point
	query.collision_mask = mask
	query.collide_with_areas = false
	return not room.get_world_2d().direct_space_state.intersect_point(query, 1).is_empty()

func _run() -> void:
	await process_frame
	root.get_node("GameState").call("reset_run")
	root.get_node("GameState").set("skullshatterer_unlocked", true)
	change_scene_to_file("res://scene/chapter3/chapter3_heart.tscn")
	await scene_changed
	var room: Node2D = current_scene as Node2D
	for index: int in range(10):
		await process_frame
		await physics_frame

	var platforms: Array[Node2D] = []
	for node: Node in get_nodes_in_group(&"tactical_platform"):
		platforms.append(node as Node2D)
	print("PLATFORM_NODES %d" % platforms.size())
	for node: Node2D in platforms:
		var size_value: Vector2 = node.get("platform_size") if node.get("platform_size") != null else Vector2.ZERO
		print("PLATFORM_NODE %-18s pos=%-16s size=%s exit_pad=%s" % [
			node.name, str(node.global_position), str(size_value),
			str(node.call("exit_pad") if node.has_method("exit_pad") else "-")])

	## 用真实 16 层碰撞扫出高台瓦片块
	var ground: TileMapLayer = room.get_node("GroundTileMapLayer") as TileMapLayer
	var used: Rect2i = ground.get_used_rect()
	var cells: Array[Vector2i] = []
	for y: int in range(used.position.y, used.end.y):
		for x: int in range(used.position.x, used.end.x):
			var cell: Vector2i = Vector2i(x, y)
			if _layer_hit(room, ground.to_global(ground.map_to_local(cell)), 16):
				cells.append(cell)
	print("PLATFORM_TILE_CELLS %d" % cells.size())
	## 连通块（4 邻域）聚成块
	var remaining: Dictionary = {}
	for cell: Vector2i in cells:
		remaining[cell] = true
	var patches: Array = []
	while not remaining.is_empty():
		var seed: Vector2i = remaining.keys()[0]
		remaining.erase(seed)
		var stack: Array[Vector2i] = [seed]
		var group: Array[Vector2i] = [seed]
		while not stack.is_empty():
			var current: Vector2i = stack.pop_back()
			for offset: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
				var next: Vector2i = current + offset
				if remaining.has(next):
					remaining.erase(next)
					stack.append(next)
					group.append(next)
		patches.append(group)
	print("PLATFORM_PATCHES %d" % patches.size())
	var unmatched: int = 0
	for group: Array in patches:
		var min_cell: Vector2i = group[0]
		var max_cell: Vector2i = group[0]
		var sum: Vector2 = Vector2.ZERO
		for cell: Vector2i in group:
			min_cell = Vector2i(mini(min_cell.x, cell.x), mini(min_cell.y, cell.y))
			max_cell = Vector2i(maxi(max_cell.x, cell.x), maxi(max_cell.y, cell.y))
			sum += ground.to_global(ground.map_to_local(cell))
		var center: Vector2 = sum / float(group.size())
		var matched: String = ""
		for node: Node2D in platforms:
			if node.global_position.distance_to(center) <= 20.0:
				matched = str(node.name)
		if matched.is_empty():
			unmatched += 1
		print("PLATFORM_PATCH cells=%d rect=[%s..%s] center=%s matched=%s" % [
			group.size(), str(min_cell), str(max_cell), str(center), matched if not matched.is_empty() else "<none>"])
	print("PLATFORM_UNMATCHED_PATCHES %d" % unmatched)

	## 每座高台做一次真实登台/下台：登台必须成功，下台落点必须在自由地面且离台体 ≥24px。
	## 只有碎骨（role_id == "skullshatterer"）能登台，所以这里显式取碎骨。
	var manager: Node = room.get_node_or_null("MainlineSquad")
	var actor: Node2D = null
	if manager != null:
		for member: Node in manager.get("members") as Array:
			if str(member.get("role_id")) == "skullshatterer":
				actor = member as Node2D
	print("PLATFORM_ACTOR %s" % ("skullshatterer" if actor != null else "<missing>"))
	var mount_ok: int = 0
	var dismount_ok: int = 0
	var occupied: int = 0
	for node: Node2D in platforms:
		if actor == null:
			break
		## 房间里本来就有驻台守卫（初始 garrison 用 try_mount_enemy 占台），这类台子跳过登台检查。
		var occupant: WeakRef = node.get("occupant") as WeakRef
		if occupant != null and is_instance_valid(occupant.get_ref()):
			print("PLATFORM_OCCUPIED %s by=%s" % [node.name, str((occupant.get_ref() as Node).name)])
			occupied += 1
			continue
		var size_value: Vector2 = node.get("platform_size") if node.get("platform_size") != null else Vector2(32, 32)
		var approach: Vector2 = node.global_position + Vector2(0.0, size_value.y * 0.5 + 12.0)
		actor.global_position = approach
		await physics_frame
		if not bool(node.call("try_mount", actor)):
			print("PLATFORM_MOUNT_FAIL %s approach=%s" % [node.name, str(approach)])
			continue
		node.set("occupant", weakref(actor))
		await physics_frame
		mount_ok += 1
		var landing: Vector2 = node.call("find_exit", actor) if node.has_method("find_exit") else Vector2.INF
		var clear: bool = landing.is_finite() and not _layer_hit(room, landing, 1) and not _layer_hit(room, landing, 16)
		var far: bool = landing.is_finite() and landing.distance_to(node.global_position) >= 24.0
		if clear and far:
			dismount_ok += 1
		else:
			print("PLATFORM_EXIT_FAIL %s landing=%s clear=%s far=%s" % [node.name, str(landing), str(clear), str(far)])
		node.set("occupant", null)
		await physics_frame
	print("PLATFORM_MOUNT_OK %d / %d  EXIT_OK %d / %d  OCCUPIED %d" % [mount_ok, platforms.size(), dismount_ok, platforms.size(), occupied])

	## 新高台周边局部地图：. 自由 / # 普通墙 / P 高台瓦片 / * 高台节点
	if actor != null and not platforms.is_empty():
		var target: Node2D = platforms[platforms.size() - 1]
		var cell: Vector2i = ground.local_to_map(ground.to_local(target.global_position))
		print("PLATFORM_LOCAL_MAP around %s cell=%s" % [target.name, str(cell)])
		for y: int in range(cell.y - 4, cell.y + 5):
			var row: String = ""
			for x: int in range(cell.x - 6, cell.x + 7):
				var point: Vector2 = ground.to_global(ground.map_to_local(Vector2i(x, y)))
				var glyph: String = "."
				if _layer_hit(room, point, 16):
					glyph = "P"
				elif _layer_hit(room, point, 1):
					glyph = "#"
				if Vector2i(x, y) == cell:
					glyph = "*"
				row += glyph
			print("%3d %s" % [y, row])
	print("HEART_PLATFORM_PROBE_DONE")
	room.queue_free()
	await process_frame
	var passed: bool = unmatched == 0 and (mount_ok + occupied) == platforms.size() and dismount_ok == mount_ok
	print("HEART_PLATFORMS_%s" % ("PASS" if passed else "FAIL"))
	quit(0 if passed else 1)
