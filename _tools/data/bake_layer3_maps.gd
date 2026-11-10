## ===== 战斗模式第三层地图一次性烘焙：任务书 JSON -> 场景 + 遭遇资源 =====
## 先运行 python _tools/data/layer3_map_designs.py --export 生成 ../_artifacts/layer3_maps/bake_input.json，
## 再运行 godot --headless --path . --script res://_tools/data/bake_layer3_maps.gd
## 已存在的场景/遭遇默认不覆盖（保存后的场景是几何真源）；确需重建时设置环境变量 LAYER3_FORCE_BAKE=<地图id或all>。
## 地面用第2章瓦片（floor2_tileset.tres）：source 1 废城地面，source 0 墙体；门叶在运行时由 Chapter4Door 绘制。
extends SceneTree

const WAVE_NAMES: Array[String] = ["接敌展开", "侧翼交错", "火力压制", "主力投入", "战线转折"] ## 波次名，与第五层同一套措辞。
const TILESET: String = "res://resources/floor2_tileset.tres" ## 第2章瓦片集。
const FLOOR_TILES: Array[Vector2i] = [Vector2i(0, 0), Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)] ## source 1 可走地面变体。
const BLOCK_TILES: Array[Vector2i] = [Vector2i(2, 0), Vector2i(2, 1), Vector2i(3, 1), Vector2i(3, 2)] ## source 1 废城障碍变体（实体）。
const WALL_TILE: Vector2i = Vector2i(2, 0) ## source 0 外墙。
const PLATFORM_PREVIEW: String = "res://resources/texture/floor5/platform_preview.png" ## 高台编辑器预览贴图，运行时由高台隐藏。
var _baked: int = 0 ## 本次新建的地图数。
var _skipped: int = 0 ## 已存在而跳过的地图数。

## 等待 autoload 后执行。
func _initialize() -> void:
	_run.call_deferred()

## 逐图烘焙。
func _run() -> void:
	var path: String = OS.get_environment("LAYER3_BAKE_INPUT")
	if path.is_empty():
		path = ProjectSettings.globalize_path("res://").path_join("../_artifacts/layer3_maps/bake_input.json").simplify_path()
	var designs: Array = JSON.parse_string(FileAccess.get_file_as_string(path)) as Array
	if designs == null:
		push_error("LAYER3_BAKE_FAIL: missing bake input " + path)
		quit(1)
		return
	var force: String = OS.get_environment("LAYER3_FORCE_BAKE")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://scene/battle/layer3"))
	for design: Variant in designs:
		var d: Dictionary = design as Dictionary
		var id: String = str(d["id"])
		var forced: bool = force == "all" or force == id
		if (FileAccess.file_exists(str(d["scene_path"])) or FileAccess.file_exists(str(d["encounter_path"]))) and not forced:
			print("LAYER3_BAKE_SKIP %s" % id)
			_skipped += 1
			continue
		var error: Error = ResourceSaver.save(_encounter(d), str(d["encounter_path"]))
		if error != OK:
			push_error("LAYER3_BAKE_FAIL: encounter %s (%d)" % [id, error])
			continue
		var root: Node2D = _scene(d, load(str(d["encounter_path"])))
		var packed: PackedScene = PackedScene.new()
		packed.pack(root)
		error = ResourceSaver.save(packed, str(d["scene_path"]))
		root.free()
		if error != OK:
			push_error("LAYER3_BAKE_FAIL: scene %s (%d)" % [id, error])
			continue
		_baked += 1
		print("LAYER3_BAKED ", id)
	print("LAYER3_BAKE_RESULT: baked=%d skipped=%d" % [_baked, _skipped])
	quit(0)

## 代号 -> 第五层模板与精确 roster（敌人编制暂为占位）。
func _slot(d: Dictionary, code: String) -> Dictionary:
	var template_id: String = str((d["codes"] as Dictionary)[code])
	var catalog: Script = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	return {"template": template_id, "roster": catalog.call("roster", template_id, 0)}

## 遭遇真源：每波每门显式模板、roster、种子；驻军开场一次。
func _encounter(d: Dictionary) -> Resource:
	var encounter: Resource = (load("res://resources/config/chapter5_encounter_config.gd") as Script).new() as Resource
	var number: int = int(d["number"])
	var waves: Array[Dictionary] = []
	for wave_index: int in range((d["waves"] as Array).size()):
		var gates: Dictionary = {}
		var rosters: Dictionary = {}
		var seeds: Dictionary = {}
		for gate_index: int in range((d["blue"] as Array).size()):
			gates["Blue%d" % gate_index] = []
			rosters["Blue%d" % gate_index] = []
			seeds["Blue%d" % gate_index] = []
		var count: int = 0
		for entry: Variant in d["waves"][wave_index]:
			var gate_key: String = "Blue%d" % int(entry[0])
			var slot: Dictionary = _slot(d, str(entry[1]))
			(gates[gate_key] as Array).append(slot["template"])
			(rosters[gate_key] as Array).append(slot["roster"])
			(seeds[gate_key] as Array).append(float(30000 + number * 1000 + wave_index * 10 + int(entry[0])))
			count += (slot["roster"] as Array).size()
		waves.append({"name": "%02d %s" % [wave_index + 1, WAVE_NAMES[wave_index % WAVE_NAMES.size()]], "gates": gates, "rosters": rosters, "seeds": seeds, "hostile_count": float(count)})
	encounter.set("room_id", str(d["room_id"]))
	encounter.set("tier", str(d["tier"]))
	encounter.set("waves", waves)
	var routes: Dictionary = {}
	for key: Variant in (d["routes"] as Dictionary):
		routes["Blue%s" % str(key)] = (d["routes"][key] as Array).duplicate()
	encounter.set("checkpoint_routes", routes)
	encounter.set("post_route_orders", {"group": "hold_key", "phalanx": "protect_blue"})
	encounter.set("theme", "战斗模式第三层占位编制")
	var garrisons: Array[Dictionary] = []
	for index: int in range((d["garrisons"] as Array).size()):
		var entry: Array = d["garrisons"][index] as Array
		var slot: Dictionary = _slot(d, str(entry[1]))
		var hold: Array = entry[2] as Array
		garrisons.append({"id": "G%d" % index, "code": str(entry[1]), "template": slot["template"], "roster": slot["roster"],
			"seed": 40000 + number * 100 + index, "gate": "Blue%d" % int(entry[0]), "hold": [float(hold[0]) * 16.0 + 8.0, float(hold[1]) * 16.0 + 8.0]})
	encounter.set("garrisons", garrisons)
	return encounter

## 地图场景：地面瓦片、高台、门组、检查点、玩家、战场、UI与出口。
func _scene(d: Dictionary, encounter: Resource) -> Node2D:
	var size: Vector2i = Vector2i(int(d["size"][0]), int(d["size"][1]))
	var root: Node2D = Node2D.new()
	root.name = "Layer3_" + str(d["id"])
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.set_script(load("res://scene/battle/layer3/layer3_room.gd"))
	root.set("room_id", str(d["room_id"]))
	root.set("encounter", encounter)
	root.set("map_size", size)
	root.set("room_title", str(d["display_title"]))
	root.set("event_floor", 2)
	if str(d["tier"]) == "boss":
		root.set("boss_encounter", true)
		root.set("boss_camera_zoom", 2.25)
	var tiles: TileSet = load(TILESET) as TileSet
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "GroundTileMapLayer"
	ground.tile_set = tiles
	_add(root, ground)
	var walls: Dictionary = {}
	for cell: Variant in d["walls"]:
		walls[Vector2i(int(cell[0]), int(cell[1]))] = true
	for y: int in range(size.y):
		for x: int in range(size.x):
			var cell: Vector2i = Vector2i(x, y)
			var hash_value: int = absi((x * 73856093) ^ (y * 19349663) ^ (int(d["number"]) * 83492791))
			var border: bool = x == 0 or y == 0 or x == size.x - 1 or y == size.y - 1
			if border:
				ground.set_cell(cell, 0, WALL_TILE)
			elif walls.has(cell):
				ground.set_cell(cell, 1, BLOCK_TILES[hash_value % BLOCK_TILES.size()])
			else:
				ground.set_cell(cell, 1, FLOOR_TILES[hash_value % FLOOR_TILES.size()])
	var dynamic: TileMapLayer = TileMapLayer.new()
	dynamic.name = "DynamicMapDetails"
	dynamic.tile_set = tiles
	dynamic.navigation_enabled = false
	_add(root, dynamic)
	for index: int in range((d["platforms"] as Array).size()):
		var cell: Array = d["platforms"][index] as Array
		var platform: StaticBody2D = StaticBody2D.new()
		platform.name = "HighPlatform%d" % index
		platform.set_script(load("res://scene/world/tactical_platform.gd"))
		platform.set("platform_size", Vector2(32, 32))
		platform.position = Vector2((float(cell[0]) + 1.0) * 16.0, (float(cell[1]) + 1.0) * 16.0)
		_add(root, platform)
		var preview: Sprite2D = Sprite2D.new()
		preview.name = "EditorPreview"
		preview.texture = load(PLATFORM_PREVIEW) as Texture2D
		_add(platform, preview)
	for index: int in range((d["blue"] as Array).size()):
		var gate: Dictionary = d["blue"][index] as Dictionary
		_add(root, _door("Blue%d" % index, gate["cell"] as Array, true, Vector2(float(gate["offset"][0]), float(gate["offset"][1])) * 16.0))
	for index: int in range((d["red"] as Array).size()):
		_add(root, _door("Red%d" % index, d["red"][index] as Array, false, Vector2(16, 0)))
	var checkpoints: Node2D = Node2D.new()
	checkpoints.name = "Checkpoints"
	_add(root, checkpoints)
	for key: Variant in (d["checkpoints"] as Dictionary):
		var marker: Marker2D = Marker2D.new()
		marker.name = str(key)
		var point: Array = d["checkpoints"][key] as Array
		marker.position = Vector2(float(point[0]) * 16.0 + 8.0, float(point[1]) * 16.0 + 8.0)
		_add(checkpoints, marker)
	var player: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	player.position = Vector2(float(d["player"][0]) * 16.0 + 8.0, float(d["player"][1]) * 16.0 + 8.0)
	root.add_child(player)
	player.owner = root
	var camera: Camera2D = Camera2D.new()
	camera.name = "Camera2D"
	camera.zoom = Vector2(2.25, 2.25)
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = size.x * 16
	camera.limit_bottom = size.y * 16
	camera.position_smoothing_enabled = true
	player.add_child(camera)
	camera.owner = root
	var battle: Node = Node.new()
	battle.name = "WaveSpawner"
	battle.set_script(load("res://scene/chapter5/chapter5_battle.gd"))
	battle.set("enabled", false)
	_add(root, battle)
	var ui: CanvasLayer = CanvasLayer.new()
	ui.name = "UI"
	ui.set_script(load("res://scene/chapter4/chapter4_ui.gd"))
	_add(root, ui)
	var exit_names: Array[String] = ["LevelGate", "LevelGateRight", "LevelGateMid"]
	for index: int in range(mini(exit_names.size(), (d["exits"] as Array).size())):
		var exit: Area2D = Area2D.new()
		exit.name = exit_names[index]
		exit.set_script(load("res://scene/chapter4/chapter4_route_gate.gd"))
		exit.set("gate_radius", 26.0)
		var cell: Array = d["exits"][index] as Array
		exit.position = Vector2(float(cell[0]) * 16.0 + 8.0, float(cell[1]) * 16.0 + 8.0)
		_add(root, exit)
	return root

## 子节点归属根，才能被打包保存。
func _add(parent: Node, child: Node) -> void:
	parent.add_child(child)
	child.owner = parent if parent.owner == null else parent.owner

## 门组：三扇动态门共用一个占领计数。
func _door(gate_id: String, cell: Array, blue: bool, offset: Vector2) -> Node2D:
	var door: Node2D = Node2D.new()
	door.set_script(load("res://scene/chapter4/chapter4_door.gd"))
	door.name = gate_id
	door.set("gate_id", gate_id)
	door.set("initial_blue", blue)
	door.set("spawn_offset", offset)
	door.position = Vector2(float(cell[0]) * 16.0 + 8.0, float(cell[1]) * 16.0 + 8.0)
	return door
