## ===== 第五层工具战场（测试夹具，非正式地图）：程序化门、堡垒、驻军与遭遇 =====
## 供 test_chapter5_battle / test_chapter5_fortifications 共享；运行时 load()，不静态引用 Enemy。
extends RefCounted

## 60x36 格开阔沙地，四周墙；可选内墙矩形（格坐标 [x,y,w,h]）。
static func build(tree: SceneTree, walls: Array = []) -> Node2D:
	var room: Node2D = (load("res://_tools/data/chapter5_tool_room.gd") as Script).new() as Node2D
	room.name = "Chapter5ToolField"
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "GroundTileMapLayer"
	ground.tile_set = load("res://resources/floor5_tileset.tres") as TileSet
	var solid: Dictionary = {}
	for rect: Variant in walls:
		var area: Array = rect as Array
		for y: int in range(int(area[1]), int(area[1]) + int(area[3])):
			for x: int in range(int(area[0]), int(area[0]) + int(area[2])):
				solid[Vector2i(x, y)] = true
	for y: int in range(36):
		for x: int in range(60):
			var wall: bool = x == 0 or y == 0 or x == 59 or y == 35 or solid.has(Vector2i(x, y))
			ground.set_cell(Vector2i(x, y), 0, Vector2i(0, 4) if wall else Vector2i(0, 0))
	room.add_child(ground)
	var checkpoints: Node2D = Node2D.new()
	checkpoints.name = "Checkpoints"
	room.add_child(checkpoints)
	tree.root.add_child(room)
	tree.current_scene = room
	return room

## 门组：蓝门带 response_role 元数据。
static func door(room: Node2D, gate_id: String, cell: Vector2i, blue: bool, role: String = "front", offset: Vector2 = Vector2(0, 24)) -> Node2D:
	var node: Node2D = (load("res://scene/chapter4/chapter4_door.gd") as Script).new() as Node2D
	node.name = gate_id
	node.set("gate_id", gate_id)
	node.set("initial_blue", blue)
	node.set("spawn_offset", offset)
	node.position = Vector2(cell) * 16.0 + Vector2(8, 8)
	if blue:
		node.set_meta(&"response_role", role)
	room.add_child(node)
	return node

## 固定堡垒：中心落在格线交点，4x3格占地。
static func fortress(room: Node2D, id: String, kind: String, center: Vector2, facing: Vector2 = Vector2.DOWN) -> Node2D:
	var node: CharacterBody2D = (load("res://resources/enemies/common/chapter5_fortress.gd") as Script).new() as CharacterBody2D
	node.name = "Fortress" + id.trim_prefix("F")
	node.set("config", load("res://resources/enemies/common/chapter5_fortress_%s.tres" % kind))
	node.set("fortress_id", id)
	node.set("facing", facing)
	node.set("sortie_offset", facing * 40.0)
	node.position = center
	room.add_child(node)
	return node

## 检查点。
static func checkpoint(room: Node2D, name: String, point: Vector2) -> void:
	var marker: Marker2D = Marker2D.new()
	marker.name = name
	marker.position = point
	room.get_node("Checkpoints").add_child(marker)

## 第五层遭遇资源（波次/驻军）。
static func encounter(waves: Array, garrisons: Array = [], tier: String = "normal") -> Resource:
	var resource: Resource = (load("res://resources/config/chapter5_encounter_config.gd") as Script).new() as Resource
	resource.set("room_id", "c5_tool")
	var typed_waves: Array[Dictionary] = []
	for wave: Variant in waves:
		typed_waves.append(wave as Dictionary)
	resource.set("waves", typed_waves)
	var typed_garrisons: Array[Dictionary] = []
	for garrison: Variant in garrisons:
		typed_garrisons.append(garrison as Dictionary)
	resource.set("garrisons", typed_garrisons)
	resource.set("tier", tier)
	resource.set("post_route_orders", {"group": "hold_key", "phalanx": "protect_blue"})
	return resource

## 一波：gate -> [模板]；roster 由第五层目录展开为精确固定编制。
static func wave(gates: Dictionary, name: String = "wave") -> Dictionary:
	var catalog: Script = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	var rosters: Dictionary = {}
	var seeds: Dictionary = {}
	var count: int = 0
	for gate: Variant in gates:
		var gate_rosters: Array = []
		var gate_seeds: Array = []
		for template: Variant in gates[gate]:
			var roster: Array = catalog.call("roster", str(template), 0)
			gate_rosters.append(roster)
			gate_seeds.append(float(str(gate).hash() % 10000))
			count += roster.size()
		rosters[gate] = gate_rosters
		seeds[gate] = gate_seeds
	return {"name": name, "gates": gates.duplicate(true), "rosters": rosters, "seeds": seeds, "hostile_count": float(count)}

## 战场节点：Chapter5Battle 配置到房间。
static func battle(room: Node2D, seed_value: int = 5005) -> Node:
	var node: Node = (load("res://scene/chapter5/chapter5_battle.gd") as Script).new()
	node.name = "WaveSpawner"
	room.add_child(node)
	var doors: Array[Chapter4Door] = []
	for child: Node in room.get_children():
		if child is Chapter4Door:
			doors.append(child as Chapter4Door)
	node.call("configure", room, doors, "normal", seed_value, "c5_tool")
	## 调度类测试按开战即入场的口径断言；开场等待本身由 test_chapter5_battle 的专项用例覆盖。
	node.set("opening_hostile_delay", 0.0)
	node.set("opening_support_delay", 0.0)
	return node

## 正常战斗死亡：逐个成员受致死伤害（走原死亡/掉落/击杀通知）。
static func kill(unit: Node) -> void:
	if not is_instance_valid(unit):
		return
	for member: Node in unit.call("alive_members"):
		member.call("_take_damage", 9999.0, null, &"direct")

## 让一扇蓝门被我方占领（逐个不同士兵进门计数）。
static func capture(door: Node, base_id: int = 100000) -> void:
	var required: int = int(door.get("capture_required"))
	for index: int in range(required + 2):
		if bool(door.get("captured")):
			return
		door.call("accept_support", base_id + index)
