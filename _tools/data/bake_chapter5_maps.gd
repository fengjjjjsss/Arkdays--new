## ===== 第五层固定地图一次性烘焙：任务书 JSON -> 场景 + 遭遇资源 =====
## 先运行 python _tools/data/chapter5_map_designs.py --export 生成 ../_artifacts/chapter5_maps/bake_input.json，
## 再运行 godot --headless --path . --script res://_tools/data/bake_chapter5_maps.gd
## 已存在的场景/遭遇默认不覆盖（保存后的场景是几何真源，手工修改不会被回写）；
## 确需重建时设置环境变量 CHAPTER5_FORCE_BAKE=<地图id或all>。
extends SceneTree

const WAVE_NAMES: Array[String] = ["接敌展开", "侧翼交错", "火力压制", "主力投入", "战线转折", "纵深反击", "最终压阵"]
const SANDSTONE_FRONT: Array[int] = [0, 1, 2, 5]
const STEEL_FRONT: Array[int] = [0, 1, 2, 3, 7]
const DECK: Array[int] = [0, 1, 2, 5, 6]
const FLOOR_ROW: Dictionary = {"sand": 0, "stone": 2, "steel_floor": 3, "steel": 3, "road": 7}
const SOLID_COLUMN: Dictionary = {"sand": 4, "stone": 5, "steel_floor": 6, "steel": 6, "road": 7}
const GROUND_SPLIT_CELLS: int = 3000 ## 超过此格数的地图把地面瓦片拆成独立子场景（文本文件 < 60 KB）。
const GROUND_TAIL_CELLS: int = 3600 ## 地面子场景再超过此格数时按行拆出尾段子场景（高难图）。
const GATE_SOURCE: int = 3 ## floor5_tileset.tres 的门叶预览图集（替代 0 红门、1 蓝门）。
const PLATFORM_PREVIEW: String = "res://resources/texture/floor5/platform_preview.png" ## 高台编辑器预览贴图（pack_floor5_assets.py 生成）
var _baked: int = 0
var _skipped: int = 0

## 等待 autoload 后执行。
func _initialize() -> void:
	_run.call_deferred()

## 逐图烘焙。
func _run() -> void:
	var path: String = OS.get_environment("CHAPTER5_BAKE_INPUT")
	if path.is_empty():
		path = ProjectSettings.globalize_path("res://").path_join("../_artifacts/chapter5_maps/bake_input.json").simplify_path()
	var designs: Array = JSON.parse_string(FileAccess.get_file_as_string(path)) as Array
	if designs == null:
		push_error("CHAPTER5_BAKE_FAIL: missing bake input " + path)
		quit(1)
		return
	var force: String = OS.get_environment("CHAPTER5_FORCE_BAKE")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://scene/chapter5"))
	for design: Variant in designs:
		var d: Dictionary = design as Dictionary
		var id: String = str(d["id"])
		var forced: bool = force == "all" or force == id
		if (FileAccess.file_exists(str(d["scene_path"])) or FileAccess.file_exists(str(d["encounter_path"]))) and not forced:
			print("CHAPTER5_BAKE_SKIP %s (saved scene is the source; set CHAPTER5_FORCE_BAKE=%s to rebuild)" % [id, id])
			_skipped += 1
			continue
		var encounter: Resource = _encounter(d)
		var error: Error = ResourceSaver.save(encounter, str(d["encounter_path"]))
		if error != OK:
			push_error("CHAPTER5_BAKE_FAIL: encounter %s (%d)" % [id, error])
			continue
		var reloaded: Resource = load(str(d["encounter_path"]))
		var root: Node2D = _scene(d, reloaded)
		var packed: PackedScene = PackedScene.new()
		packed.pack(root)
		error = ResourceSaver.save(packed, str(d["scene_path"]))
		root.free()
		if error != OK:
			push_error("CHAPTER5_BAKE_FAIL: scene %s (%d)" % [id, error])
			continue
		_baked += 1
		print("CHAPTER5_BAKED ", id)
	print("CHAPTER5_BAKE_RESULT: baked=%d skipped=%d" % [_baked, _skipped])
	quit(0)

## 文档代号 -> 第五层模板与精确 roster。
func _slot(d: Dictionary, code: String) -> Dictionary:
	var codes: Dictionary = (d["codes"] as Dictionary).duplicate()
	codes.merge(d.get("boss_codes", {}) as Dictionary)
	var template_id: String = str(codes[code])
	var catalog: Script = load("res://resources/config/chapter5_unit_catalog.gd") as Script
	var roster: Array = catalog.call("roster", template_id, 0)
	return {"template": template_id, "roster": roster}

## 波次真源：每波每门显式模板、roster、种子；未列出的门本波休止。
func _encounter(d: Dictionary) -> Resource:
	var encounter: Resource = (load("res://resources/config/chapter5_encounter_config.gd") as Script).new() as Resource
	var number: int = int(d["number"])
	var gate_count: int = (d["blue"] as Array).size()
	var waves: Array[Dictionary] = []
	for wave_index: int in range((d["waves"] as Array).size()):
		var gates: Dictionary = {}
		var rosters: Dictionary = {}
		var seeds: Dictionary = {}
		var count: int = 0
		for gate_index: int in range(gate_count):
			gates["Blue%d" % gate_index] = []
			rosters["Blue%d" % gate_index] = []
			seeds["Blue%d" % gate_index] = []
		for entry: Variant in d["waves"][wave_index]:
			var gate_key: String = "Blue%d" % int(entry[0])
			var slot: Dictionary = _slot(d, str(entry[1]))
			(gates[gate_key] as Array).append(slot["template"])
			(rosters[gate_key] as Array).append(slot["roster"])
			(seeds[gate_key] as Array).append(float(50000 + number * 1000 + wave_index * 10 + int(entry[0])))
			count += (slot["roster"] as Array).size()
		waves.append({"name": "%02d · %s" % [wave_index + 1, WAVE_NAMES[wave_index]], "gates": gates, "rosters": rosters, "seeds": seeds,
			"hostile_count": float(count)})
	encounter.set("room_id", "c5_" + str(d["id"]))
	encounter.set("tier", str(d.get("tier", "normal")))
	encounter.set("waves", waves)
	var routes: Dictionary = {}
	for key: Variant in (d["routes"] as Dictionary):
		routes["Blue%s" % str(key)] = (d["routes"][key] as Array).duplicate()
	encounter.set("checkpoint_routes", routes)
	encounter.set("post_route_orders", {"group": "hold_key", "phalanx": "protect_blue"})
	encounter.set("peak_budget", int((d["tactics"] as Dictionary)["peak_wave"]))
	encounter.set("theme", str(d["theme"]))
	var garrisons: Array[Dictionary] = []
	for index: int in range((d["garrisons"] as Array).size()):
		var entry: Array = d["garrisons"][index] as Array
		var slot: Dictionary = _slot(d, str(entry[1]))
		var hold: Array = entry[2] as Array
		garrisons.append({"id": "G%d" % index, "code": str(entry[1]), "template": slot["template"], "roster": slot["roster"],
			"seed": 70000 + number * 100 + index, "gate": "Blue%d" % int(entry[0]), "hold": [float(hold[0]) * 16.0 + 8.0, float(hold[1]) * 16.0 + 8.0]})
	encounter.set("garrisons", garrisons)
	var supports: Array[Dictionary] = []
	var cycle: Array = ["c5_support_assault", "c5_support_shield", "c5_support_mortar", "c5_support_antiair"]
	for index: int in range((d["supports"] as Array).size()):
		var point: Array = d["supports"][index] as Array
		supports.append({"template": cycle[index % cycle.size()], "point": [float(point[0]) * 16.0 + 8.0, float(point[1]) * 16.0 + 8.0]})
	encounter.set("initial_supports", supports)
	var interludes: Array[Dictionary] = []
	for entry: Variant in d["interludes"]:
		var code: String = str(entry[2])
		interludes.append({"wave": int(entry[0]), "gate": "Blue%d" % int(entry[1]), "slot": 0, "code": code,
			"replaces": str((d["codes"] as Dictionary)[code]), "interlude": str((d["interlude_names"] as Dictionary)[code]), "status": "P4 whitelisted (battle_interludes.json floor 5)"})
	encounter.set("interlude_candidates", interludes)
	encounter.set("tactics_notes", d["tactics"])
	return encounter

## 地图场景：地面瓦片、动态装饰、道具、高台、门组、堡垒、检查点、玩家、战场、UI与出口。
func _scene(d: Dictionary, encounter: Resource) -> Node2D:
	var size: Vector2i = Vector2i(int(d["size"][0]), int(d["size"][1]))
	var root: Node2D = Node2D.new()
	root.name = "Chapter5_" + str(d["id"])
	root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.set_script(load("res://scene/chapter5/chapter5_room.gd"))
	root.set("room_id", "c5_" + str(d["id"]))
	root.set("encounter", encounter)
	root.set("map_size", size)
	root.set("room_title", str(d["display_title"]))
	var tiles: TileSet = load("res://resources/floor5_tileset.tres") as TileSet
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "GroundTileMapLayer"
	ground.tile_set = tiles
	_add(root, ground)
	var walls: Dictionary = {}
	for cell: Variant in d["wall_cells"]:
		walls[Vector2i(int(cell[0]), int(cell[1]))] = true
	var props: Dictionary = {}
	for cell: Variant in d["prop_cells"]:
		props[Vector2i(int(cell[0]), int(cell[1]))] = true
	var materials: Dictionary = d["wall_materials"] as Dictionary
	var default_wall: String = str(d.get("floor_material", "sandstone"))
	for y: int in range(size.y):
		for x: int in range(size.x):
			var cell: Vector2i = Vector2i(x, y)
			var hash_value: int = absi((x * 73856093) ^ (y * 19349663) ^ (int(d["number"]) * 83492791))
			if walls.has(cell):
				var material: String = str(materials.get("%d,%d" % [x, y], default_wall))
				var south_open: bool = y + 1 < size.y and not walls.has(Vector2i(x, y + 1))
				if material == "deck":
					ground.set_cell(cell, 0, Vector2i(DECK[hash_value % DECK.size()], 6))
				elif material == "steel":
					ground.set_cell(cell, 0, Vector2i(STEEL_FRONT[hash_value % STEEL_FRONT.size()], 5) if south_open else Vector2i(2 + hash_value % 2, 8))
				else:
					ground.set_cell(cell, 0, Vector2i(SANDSTONE_FRONT[hash_value % SANDSTONE_FRONT.size()], 4) if south_open else Vector2i(hash_value % 2, 8))
				continue
			var floor_material: String = _floor_material(d, x, y)
			if props.has(cell):
				ground.set_cell(cell, 0, Vector2i(int(SOLID_COLUMN[floor_material]), 8))
				continue
			ground.set_cell(cell, 0, _floor_tile(floor_material, hash_value))
	if size.x * size.y > GROUND_SPLIT_CELLS:
		ground = _split_ground(root, ground, str(d["scene_path"]).trim_suffix(".tscn") + "_ground.tscn")
	var dynamic: TileMapLayer = TileMapLayer.new()
	dynamic.name = "DynamicMapDetails"
	dynamic.tile_set = tiles
	for entry: Variant in d["decor"]:
		var decor_cell: Vector2i = Vector2i(int(entry[0]), int(entry[1]))
		## 流沙/沙旋是不透明地面动画，只铺在沙地上，不盖住路面、石板或钢板。
		if int(entry[2]) <= 1 and _floor_material(d, decor_cell.x, decor_cell.y) != "sand":
			continue
		dynamic.set_cell(decor_cell, 1, Vector2i(0, int(entry[2])))
	_add(root, dynamic)
	var prop_root: Node2D = Node2D.new()
	prop_root.name = "Props"
	_add(root, prop_root)
	for index: int in range((d["props"] as Array).size()):
		var entry: Array = d["props"][index] as Array
		var name: String = str(entry[0])
		var foot: Vector2i = _prop_foot(name)
		var sprite: Sprite2D = Sprite2D.new()
		sprite.set_script(load("res://scene/chapter5/chapter5_prop.gd"))
		sprite.name = "%s_%d" % [name, index]
		sprite.texture = load("res://resources/texture/floor5/props/%s.png" % name) as Texture2D
		sprite.set("foot_size", Vector2(foot) * 16.0)
		sprite.position = Vector2((float(entry[1]) + float(foot.x) * 0.5) * 16.0, (float(entry[2]) + float(foot.y)) * 16.0)
		_add(prop_root, sprite)
	for index: int in range((d["platforms"] as Array).size()):
		var cell: Array = d["platforms"][index] as Array
		var platform: StaticBody2D = StaticBody2D.new()
		platform.name = "HighPlatform%d" % index
		platform.set_script(load("res://scene/world/tactical_platform.gd"))
		platform.set("platform_size", Vector2(32, 32))
		platform.position = Vector2((float(cell[0]) + 1.0) * 16.0, (float(cell[1]) + 1.0) * 16.0)
		_add(root, platform)
		## 编辑器预览：高台本体只在运行时 _draw，这张同款贴图让场景里能看见台位，运行时由高台隐藏。
		var preview: Sprite2D = Sprite2D.new()
		preview.name = "EditorPreview"
		preview.texture = load(PLATFORM_PREVIEW) as Texture2D
		_add(platform, preview)
	for index: int in range((d["blue"] as Array).size()):
		var gate: Dictionary = d["blue"][index] as Dictionary
		var door: Node2D = _door("Blue%d" % index, gate["cell"] as Array, true, Vector2(float(gate["offset"][0]), float(gate["offset"][1])) * 16.0)
		door.set_meta(&"response_role", str(gate["role"]))
		_widen(door, int(gate.get("columns", 3)))
		_add(root, door)
		_gate_tiles(dynamic, door)
	var red_columns: Dictionary = d.get("red_columns", {}) as Dictionary
	for index: int in range((d["red"] as Array).size()):
		var red: Node2D = _door("Red%d" % index, d["red"][index] as Array, false, Vector2(16, 0))
		_widen(red, int(red_columns.get(str(index), 3)))
		_add(root, red)
		_gate_tiles(dynamic, red)
	var facings: Dictionary = {"W": Vector2.LEFT, "E": Vector2.RIGHT, "N": Vector2.UP, "S": Vector2.DOWN}
	for entry: Variant in d["fortresses"]:
		var fortress: CharacterBody2D = CharacterBody2D.new()
		fortress.set_script(load("res://resources/enemies/common/chapter5_fortress.gd"))
		fortress.name = "Fortress" + str(entry[0]).trim_prefix("F")
		fortress.set("config", load("res://resources/enemies/common/chapter5_fortress_%s.tres" % str(entry[1])))
		fortress.set("fortress_id", str(entry[0]))
		var facing: Vector2 = facings[str(entry[4])] as Vector2
		fortress.set("facing", facing)
		fortress.set("sortie_offset", facing * 56.0)
		fortress.set("guard_point", str(entry[5]))
		fortress.position = Vector2((float(entry[2]) + 2.0) * 16.0, (float(entry[3]) + 1.5) * 16.0)
		_add(root, fortress)
	var checkpoints: Node2D = Node2D.new()
	checkpoints.name = "Checkpoints"
	_add(root, checkpoints)
	for key: Variant in (d["checkpoints"] as Dictionary):
		var marker: Marker2D = Marker2D.new()
		marker.name = str(key)
		var cell: Array = d["checkpoints"][key] as Array
		marker.position = Vector2(float(cell[0]) * 16.0 + 8.0, float(cell[1]) * 16.0 + 8.0)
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
	## 第三个出口（LevelGateMid）只在任务书给出第三个出口点时建立；选路三项时才启用。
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

## 大图地面瓦片单独存为同目录 _ground.tscn 子场景再实例化回来：单个文本文件保持在 60 KB 以内，
## 节点名仍是 GroundTileMapLayer，材质过渡与寻路照常读取。格数再超过 GROUND_TAIL_CELLS 时，
## 下段行另存 _ground_tail.tscn 作为 GroundTail 子节点，运行时由 floor5_ground_layer.gd 入树合并。
func _split_ground(root: Node2D, ground: TileMapLayer, path: String) -> TileMapLayer:
	root.remove_child(ground)
	ground.owner = null
	var used: Rect2i = ground.get_used_rect()
	if used.size.x * used.size.y > GROUND_TAIL_CELLS:
		ground = _split_tail(ground, used, path.trim_suffix(".tscn") + "_tail.tscn")
	var packed: PackedScene = PackedScene.new()
	packed.pack(ground)
	ground.free()
	var error: Error = ResourceSaver.save(packed, path)
	if error != OK:
		push_error("CHAPTER5_BAKE_FAIL: ground %s (%d)" % [path, error])
	var instance: TileMapLayer = (ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as TileMapLayer
	root.add_child(instance)
	root.move_child(instance, 0)
	instance.owner = root
	return instance

## 把地面下半段的行移进独立尾段子场景，并以编辑态实例挂到新的上段地面层下（名为 GroundTail）；返回上段层。
## erase_cell 在不入树时不会从 tile_map_data 里真正删掉格子，所以上段也重新建一层只拷上半行。
func _split_tail(ground: TileMapLayer, used: Rect2i, path: String) -> TileMapLayer:
	var split_row: int = used.position.y + used.size.y / 2
	var tail: TileMapLayer = TileMapLayer.new()
	tail.name = "GroundTail"
	tail.tile_set = ground.tile_set
	var top: TileMapLayer = TileMapLayer.new()
	top.name = ground.name
	top.tile_set = ground.tile_set
	for cell: Vector2i in ground.get_used_cells():
		var target: TileMapLayer = tail if cell.y >= split_row else top
		target.set_cell(cell, ground.get_cell_source_id(cell), ground.get_cell_atlas_coords(cell), ground.get_cell_alternative_tile(cell))
	ground.free()
	var packed: PackedScene = PackedScene.new()
	packed.pack(tail)
	tail.free()
	var error: Error = ResourceSaver.save(packed, path)
	if error != OK:
		push_error("CHAPTER5_BAKE_FAIL: ground tail %s (%d)" % [path, error])
	var instance: Node = (ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	top.set_script(load("res://scene/chapter5/floor5_ground_layer.gd"))
	top.add_child(instance)
	instance.owner = top
	return top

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

## 编辑器预览：门叶画进动态装饰层（红门替代 0、蓝门替代 1），运行时 Chapter4Door 擦掉这些格换成真门。
func _gate_tiles(dynamic: TileMapLayer, door: Node2D) -> void:
	var columns: int = int(door.get("door_columns"))
	var alternative: int = 1 if bool(door.get("initial_blue")) else 0
	for column: int in range(columns):
		var leaf: Vector2 = door.position + Vector2((float(column) - float(columns - 1) * 0.5) * 16.0, -7.0)
		dynamic.set_cell(Vector2i(floori(leaf.x / 16.0), floori(leaf.y / 16.0)), GATE_SOURCE, Vector2i.ZERO, alternative)

## 大门组：门叶数按任务书加宽，占领所需人数按门叶比例放大（普通三叶门 10 人）。
func _widen(door: Node2D, columns: int) -> void:
	if columns == 3:
		return
	door.set("door_columns", columns)
	door.set("capture_required", int(round(10.0 * float(columns) / 3.0)))

## 地面材质：后写的区域覆盖先写的，默认沙地。
func _floor_material(d: Dictionary, x: int, y: int) -> String:
	var material: String = str(d.get("base", "sand"))
	for zone: Variant in d.get("zones", []):
		var z: Array = zone as Array
		if x >= int(z[0]) and x < int(z[0]) + int(z[2]) and y >= int(z[1]) and y < int(z[1]) + int(z[3]):
			material = str(z[4])
	return material

## 同材质多个变体按格哈希选择；沙地少量车辙/裂纹点缀。
func _floor_tile(material: String, hash_value: int) -> Vector2i:
	if material == "sand":
		if hash_value % 17 == 0:
			return Vector2i([1, 2, 3, 5, 6][hash_value % 5], 1)
		return Vector2i(hash_value % 8, 0)
	if material == "road":
		return Vector2i([0, 0, 1, 2, 5, 6, 7, 0][hash_value % 8], 7)
	if material in ["steel", "steel_floor"]:
		return Vector2i([0, 0, 5, 7, 3, 0][hash_value % 6], 3)
	return Vector2i(hash_value % 8, int(FLOOR_ROW.get(material, 0)))

## 道具脚部尺寸（格），与任务书 PROPS 表一致。
func _prop_foot(name: String) -> Vector2i:
	if name == "crystal_tall_2":
		return Vector2i(2, 2)
	if name.begins_with("crystal_low") or name == "wreck_barricade":
		return Vector2i(3, 1)
	return Vector2i(3, 2)
