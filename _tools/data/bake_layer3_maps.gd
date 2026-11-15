## ===== 战斗模式第三层地图烘焙：任务书 JSON -> 场景 + 遭遇资源 =====
## 先运行 python _tools/data/layer3_map_designs.py --export 生成 ../_artifacts/layer3_maps/bake_input.json，
## 再运行 godot --headless --path . --script res://_tools/data/bake_layer3_maps.gd
## 已存在的场景/遭遇默认不覆盖（保存后的场景是几何真源）；确需重建时设置环境变量 LAYER3_FORCE_BAKE=<地图id或all>。
## 手绘地图（任务书 keep_tiles）强制烘焙时只刷新：保留地面瓦片与高台，重放门组、检查点、出口、玩家起点、动态瓦片与遭遇。
## 用户所有的地图（任务书 waves_only）强制烘焙时只改写遭遇资源的波次，场景、驻军与路线保持原样。
## 路线网络由 build_route_networks.py 生成为 <场景>_route_network.tscn；重建场景时已有的网络照常实例化（门位变了需 --force 重生成）。
## 瓦片集 layer3_tileset.tres：source 0/1 第2章地面与墙体，source 2 动态细节，source 3 红蓝门预览（运行时由 Chapter4Door 擦除换成真门）。
extends SceneTree

const WAVE_NAMES: Array[String] = ["接敌展开", "侧翼交错", "火力压制", "主力投入", "战线转折"] ## 波次名，与第五层同一套措辞。
const TILESET: String = "res://resources/layer3_tileset.tres" ## 第三层瓦片集。
const DETAIL_SOURCE: int = 2 ## 动态细节图集。
const GATE_SOURCE: int = 3 ## 红蓝门预览图集（备选1为蓝门）。
const PLATFORM_PREVIEW: String = "res://resources/texture/floor5/platform_preview.png" ## 高台编辑器预览贴图，运行时由高台隐藏。
const EXIT_NAMES: Array[String] = ["LevelGate", "LevelGateRight", "LevelGateMid"] ## 选路出口节点名。
var _baked: int = 0 ## 本次新建或刷新的地图数。
var _skipped: int = 0 ## 已存在而跳过的地图数。

## 等待 autoload 后执行。
func _initialize() -> void:
	_run.call_deferred()

## 逐图烘焙或刷新。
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
		if bool(d.get("waves_only", false)):
			if forced and _sync_waves(d):
				_baked += 1
				print("LAYER3_BAKED ", id, " (waves only)")
			else:
				_skipped += 1
			continue
		var exists: bool = FileAccess.file_exists(str(d["scene_path"]))
		if (exists or FileAccess.file_exists(str(d["encounter_path"]))) and not forced:
			print("LAYER3_BAKE_SKIP %s" % id)
			_skipped += 1
			continue
		var error: Error = ResourceSaver.save(_encounter(d), str(d["encounter_path"]))
		if error != OK:
			push_error("LAYER3_BAKE_FAIL: encounter %s (%d)" % [id, error])
			continue
		var encounter: Resource = ResourceLoader.load(str(d["encounter_path"]), "", ResourceLoader.CACHE_MODE_REPLACE)
		var root: Node2D = null
		if bool(d.get("keep_tiles", false)) and exists:
			root = _refresh(d, encounter)
		else:
			root = _scene(d, encounter)
		var packed: PackedScene = PackedScene.new()
		packed.pack(root)
		error = ResourceSaver.save(packed, str(d["scene_path"]))
		root.free()
		if error != OK:
			push_error("LAYER3_BAKE_FAIL: scene %s (%d)" % [id, error])
			continue
		_baked += 1
		print("LAYER3_BAKED ", id, " (refreshed)" if bool(d.get("keep_tiles", false)) and exists else "")
	print("LAYER3_BAKE_RESULT: baked=%d skipped=%d" % [_baked, _skipped])
	quit(0)

## 代号 -> 第三层编制模板与精确 roster。
func _slot(d: Dictionary, code: String) -> Dictionary:
	var template_id: String = str((d["codes"] as Dictionary)[code])
	var catalog: Script = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	return {"template": template_id, "roster": catalog.call("roster", template_id, 0)}

## 只改写已有遭遇资源的波次（用户所有的地图），其余字段原样保存。
func _sync_waves(d: Dictionary) -> bool:
	var path: String = str(d["encounter_path"])
	if not FileAccess.file_exists(path):
		push_error("LAYER3_BAKE_FAIL: missing encounter " + path)
		return false
	var encounter: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	encounter.set("waves", _waves(d))
	var error: Error = ResourceSaver.save(encounter, path)
	if error != OK:
		push_error("LAYER3_BAKE_FAIL: waves %s (%d)" % [str(d["id"]), error])
	return error == OK

## 每波每门显式模板、roster、种子与人数。
func _waves(d: Dictionary) -> Array[Dictionary]:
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
			var gate_seeds: Array = seeds[gate_key] as Array
			## 同门追加编制独立播种，原有首槽的种子保持稳定。
			var seed_value: int = 30000 + number * 1000 + wave_index * 10 + int(entry[0]) + 100 * gate_seeds.size()
			gate_seeds.append(float(seed_value))
			count += (slot["roster"] as Array).size()
		waves.append({"name": "%02d %s" % [wave_index + 1, WAVE_NAMES[wave_index % WAVE_NAMES.size()]], "gates": gates, "rosters": rosters, "seeds": seeds, "hostile_count": float(count)})
	return waves

## 遭遇真源：每波每门显式模板、roster、种子；驻军开场一次。
func _encounter(d: Dictionary) -> Resource:
	var encounter: Resource = (load("res://resources/config/chapter5_encounter_config.gd") as Script).new() as Resource
	var number: int = int(d["number"])
	var waves: Array[Dictionary] = _waves(d)
	encounter.set("room_id", str(d["room_id"]))
	encounter.set("tier", str(d["tier"]))
	encounter.set("waves", waves)
	var routes: Dictionary = {}
	for key: Variant in (d["routes"] as Dictionary):
		routes["Blue%s" % str(key)] = (d["routes"][key] as Array).duplicate()
	encounter.set("checkpoint_routes", routes)
	encounter.set("post_route_orders", {"group": "hold_key", "phalanx": "protect_blue"})
	encounter.set("theme", "战斗模式第三层：罗德岛预备干员与无人机")
	var garrisons: Array[Dictionary] = []
	for index: int in range((d["garrisons"] as Array).size()):
		var entry: Array = d["garrisons"][index] as Array
		var slot: Dictionary = _slot(d, str(entry[1]))
		var hold: Array = entry[2] as Array
		garrisons.append({"id": "G%d" % index, "code": str(entry[1]), "template": slot["template"], "roster": slot["roster"],
			"seed": 40000 + number * 100 + index, "gate": "Blue%d" % int(entry[0]), "hold": [float(hold[0]) * 16.0 + 8.0, float(hold[1]) * 16.0 + 8.0]})
	encounter.set("garrisons", garrisons)
	return encounter

## 新建地图场景：地面瓦片、动态瓦片、高台、门组、检查点、玩家、战场、UI与出口。
func _scene(d: Dictionary, encounter: Resource) -> Node2D:
	var size: Vector2i = Vector2i(int(d["size"][0]), int(d["size"][1]))
	var root: Node2D = Node2D.new()
	root.name = "Layer3_" + str(d["id"])
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.set_script(load("res://scene/battle/layer3/layer3_room.gd"))
	root.set("room_id", str(d["room_id"]))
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
	for cell: Variant in d["ground"]:
		var entry: Array = cell as Array
		ground.set_cell(Vector2i(int(entry[0]), int(entry[1])), int(entry[2]), Vector2i(int(entry[3]), int(entry[4])))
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
	_place_markers(root, d, dynamic)
	var network_path: String = str(d["scene_path"]).get_basename() + "_route_network.tscn"
	if ResourceLoader.exists(network_path):
		var network: Node = (load(network_path) as PackedScene).instantiate()
		network.name = "RouteNetwork"
		_add(root, network)
	var player: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	player.name = "Player"
	root.add_child(player)
	player.owner = root
	player.position = _cell_center(d["player"] as Array)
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
	root.set("encounter", encounter)
	return root

## 刷新手绘地图：保留地面瓦片与高台，换瓦片集，重放门组、检查点、出口、玩家起点、动态瓦片与遭遇。
func _refresh(d: Dictionary, encounter: Resource) -> Node2D:
	var packed: PackedScene = ResourceLoader.load(str(d["scene_path"]), "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
	var root: Node2D = packed.instantiate(PackedScene.GEN_EDIT_STATE_MAIN) as Node2D
	var tiles: TileSet = load(TILESET) as TileSet
	var ground: TileMapLayer = root.get_node("GroundTileMapLayer") as TileMapLayer
	ground.tile_set = tiles
	var dynamic: TileMapLayer = root.get_node_or_null("DynamicMapDetails") as TileMapLayer
	if dynamic == null:
		dynamic = TileMapLayer.new()
		dynamic.name = "DynamicMapDetails"
		dynamic.navigation_enabled = false
		_add(root, dynamic)
		root.move_child(dynamic, ground.get_index() + 1)
	dynamic.tile_set = tiles
	dynamic.clear()
	var stale: Array[Node] = []
	for child: Node in root.get_children():
		if child.name.begins_with("Blue") or child.name.begins_with("Red") or str(child.name) in EXIT_NAMES or child.name == "Checkpoints":
			stale.append(child)
	for child: Node in stale:
		root.remove_child(child)
		child.free()
	_place_markers(root, d, dynamic)
	var player: Node2D = root.get_node("Player") as Node2D
	player.position = _cell_center(d["player"] as Array)
	root.set("encounter", encounter)
	return root

## 门组、门叶预览、动态细节、检查点与出口（新建与刷新共用）。
func _place_markers(root: Node2D, d: Dictionary, dynamic: TileMapLayer) -> void:
	for entry: Variant in d["decor"]:
		var decor: Array = entry as Array
		dynamic.set_cell(Vector2i(int(decor[0]), int(decor[1])), DETAIL_SOURCE, Vector2i(0, int(decor[2])))
	for index: int in range((d["blue"] as Array).size()):
		var gate: Dictionary = d["blue"][index] as Dictionary
		var blue: Node2D = _door("Blue%d" % index, gate["cell"] as Array, true, Vector2(float(gate["offset"][0]), float(gate["offset"][1])) * 16.0)
		_add(root, blue)
		_gate_tiles(dynamic, blue)
	for index: int in range((d["red"] as Array).size()):
		var red: Node2D = _door("Red%d" % index, d["red"][index] as Array, false, Vector2(16, 0))
		_add(root, red)
		_gate_tiles(dynamic, red)
	var checkpoints: Node2D = Node2D.new()
	checkpoints.name = "Checkpoints"
	_add(root, checkpoints)
	for key: Variant in (d["checkpoints"] as Dictionary):
		var marker: Marker2D = Marker2D.new()
		marker.name = str(key)
		marker.position = _cell_center(d["checkpoints"][key] as Array)
		_add(checkpoints, marker)
	for index: int in range(mini(EXIT_NAMES.size(), (d["exits"] as Array).size())):
		var exit: Area2D = Area2D.new()
		exit.name = EXIT_NAMES[index]
		exit.set_script(load("res://scene/chapter4/chapter4_route_gate.gd"))
		exit.set("gate_radius", 26.0)
		exit.position = _cell_center(d["exits"][index] as Array)
		_add(root, exit)

## 格坐标 -> 像素中心。
func _cell_center(cell: Array) -> Vector2:
	return Vector2(float(cell[0]) * 16.0 + 8.0, float(cell[1]) * 16.0 + 8.0)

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
	door.position = _cell_center(cell)
	return door

## 编辑器预览：门叶画进动态瓦片层（红门备选0、蓝门备选1），运行时 Chapter4Door 擦掉这些格换成真门。
func _gate_tiles(dynamic: TileMapLayer, door: Node2D) -> void:
	var columns: int = int(door.get("door_columns"))
	var alternative: int = 1 if bool(door.get("initial_blue")) else 0
	for column: int in range(columns):
		var leaf: Vector2 = door.position + Vector2((float(column) - float(columns - 1) * 0.5) * 16.0, -7.0)
		dynamic.set_cell(Vector2i(floori(leaf.x / 16.0), floori(leaf.y / 16.0)), GATE_SOURCE, Vector2i.ZERO, alternative)
