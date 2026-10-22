## ===== 章三高台层专项（P0 红线）：子弹穿台 / 敌人看得见台上 / 瓦片只挂第 5 层 =====
##
## 覆盖（每条失败都能定位到具体断言）：
##   ① 子弹能穿过高台覆盖区（射线口径与真实 Bullet 连续扫掠都不被台体拦住），并能在台后命中敌人；
##   ② 台上真实碎骨可被敌人视线看见（reunion_enemy._has_sight 为真、只查 World 的射线为空）；
##   ③ 高台 Atlas 源只写 physics_layer_1 且 collision_layer == 16、零 navigation_layer_0，
##      并读回真实场景的 12 个高台格校验 TileData 碰撞层与 2x2 块心；
##   ④ 高台能挡住身体（真实角色掩码含 16、掩码 16 的行走体被实际拦停）；
##   ⑤ is_air 为真的空中单位不被补掩码（无人机飞越台体）。
##   ①/② 都带"把台体临时改挂 World 层"的反例守卫，证明第 5 层这个选择是承重的。
##
## 角色来源：复用 _tools/tests/actors/test_skull_actor.gd 的既有范式 —— 载入 skull_squad_test.tscn 取真实碎骨，
## 整座训练场整体搬到远处（9000,9000），避免它的地图几何与章三射线互相干扰。
##
## 用法：godot --headless --path . --script res://_tools/tests/chapter3/test_chapter3_platform_layer.gd
extends SceneTree

const ROOM_SCENE: String = "res://scene/chapter3/chapter3_sandridge.tscn"
const TRAINING_SCENE: String = "res://scene/skull_squad_test.tscn"
const TRAINING_ORIGIN: Vector2 = Vector2(9000.0, 9000.0) ## 训练场整体搬走，不参与章三射线。
const TILESET_PATH: String = "res://resources/floor3_tileset.tres"
const BULLET_SCENE: String = "res://scene/bullet.tscn"
const ENEMY_SCENE: String = "res://resources/enemies/common/enemy.tscn"
const ENEMY_CONFIG: String = "res://resources/enemies/common/enemy_basic.tres"
const CASTER_SCENE: String = "res://resources/enemies/reunion/enemy_reunion_caster.tscn"
const CROSS_SPAN: float = 40.0 ## 子弹穿越探针端点距台心距离（台面半宽 16）。
const ENEMY_OFFSETS: Array[float] = [48.0, 56.0, 64.0, 72.0] ## 台后敌人候选距离。
## bullet.gd 的两条常量（World=1 / Enemy=8）。这里写字面量而**不**引用 Bullet 类名：
## 本脚本是 SceneTree 主循环，编译期引用 Bullet 会连带编译 player.gd，而那时 autoload 全局名
## （GameState）还没注册，player.gd:445 会直接编译失败并把整条角色链拖垮。
const BULLET_MASK: int = 1 | 8

## 空中探针：自带 is_air = true（无人机范式），高台不得给它补身体掩码。
class AirProbe extends CharacterBody2D:
	var is_air: bool = true

var _checks: int = 0
var _failures: int = 0
var _world: Node2D = null
var _room: Node = null
var _skull: Node2D = null
var _ground: TileMapLayer = null
var _platforms: Array = []
var _crossing: Dictionary = {}

## autoload 就绪后搭世界并逐项验证。
func _initialize() -> void:
	call_deferred("_run")

## 收集全部失败，保留真实退出码。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CH3_LAYER_FAIL: " + label)

## 只从真实章三场景里搬出地面层与 3 座高台，不启动房间脚本。
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	_world = Node2D.new()
	_world.name = "Chapter3LayerWorld"
	root.add_child(_world)
	current_scene = _world
	var ready: bool = await _load_training_skull()
	_check(ready, "训练场真实碎骨就绪（整体搬到 9000,9000）")
	if not ready:
		await _finish()
		return
	var packed: PackedScene = load(ROOM_SCENE) as PackedScene
	_check(packed != null, "章三 3-1 场景可载入")
	if packed == null:
		await _finish()
		return
	var scene: Node = packed.instantiate()
	_check(_extract(scene), "章三场景可提取地面层与高台")
	scene.free()
	_check(_ground != null and _platforms.size() == 3, "提取到真实地面层与 3 座高台")
	if _ground == null:
		await _finish()
		return
	## TileMapLayer 的物理体在进入场景树后才烘焙；不等两帧，后面的射线查询会查到一个空空间。
	await process_frame
	await physics_frame
	await physics_frame
	_test_tileset_text()
	_test_tile_data()
	await _test_bullet_through_platform()
	await _test_sight_on_platform()
	await _test_body_blocking()
	await _test_air_mask_skip()
	await _finish()

## 搬出 GroundTileMapLayer 与全部 TacticalPlatform，其余节点交给 free 回收。
func _extract(scene: Node) -> bool:
	var ground: TileMapLayer = scene.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null:
		return false
	scene.remove_child(ground)
	ground.owner = null
	_world.add_child(ground)
	_ground = ground
	for child: Node in scene.get_children():
		var platform: Variant = child if child.get_script() == load("res://scene/world/tactical_platform.gd") else null
		if platform == null:
			continue
		scene.remove_child(platform)
		platform.owner = null
		_world.add_child(platform)
		_platforms.append(platform)
	return true

## 载入三人训练场取真实碎骨，并整体搬到远处、冻结全部自动帧。
func _load_training_skull() -> bool:
	var packed: PackedScene = load(TRAINING_SCENE) as PackedScene
	if packed == null:
		return false
	_room = packed.instantiate()
	_room.position = TRAINING_ORIGIN
	root.add_child(_room)
	await process_frame
	await physics_frame
	for actor: Node in _room.get("members"):
		if actor.get("role_id") == "skullshatterer":
			_skull = actor as Node2D
	if _skull == null:
		return false
	_room.set_process(false)
	_room.set_physics_process(false)
	for actor: Node in _room.get("members"):
		actor.set_physics_process(false)
		actor.set("ai_move_input", Vector2.ZERO)
		actor.set("ai_shoot_input", Vector2.ZERO)
	for ai: Node in _room.get("_ais"):
		ai.set_physics_process(false)
	return true

## 读盘上的 TileSet 文本，按字节口径断言高台图集的物理层分工。
func _test_tileset_text() -> void:
	var file: FileAccess = FileAccess.open(TILESET_PATH, FileAccess.READ)
	_check(file != null, "floor3_tileset.tres 可读")
	if file == null:
		return
	var text: String = file.get_as_text()
	file.close()
	var marker: String = '[sub_resource type="TileSetAtlasSource" id="Atlas3"]'
	var head: int = text.find(marker)
	var tail: int = text.find("[resource]", head)
	_check(head >= 0 and tail > head, "高台图集 Atlas3 与 [resource] 段都存在")
	if head < 0 or tail <= head:
		return
	var atlas: String = text.substr(head, tail - head)
	var layer1: int = atlas.count("physics_layer_1/polygon_0/points")
	_check(layer1 == 12, "高台 Atlas 12 格只写第二物理层：" + str(layer1))
	_check(atlas.count("physics_layer_0") == 0, "高台 Atlas 零第一物理层（World 不挡子弹）")
	_check(atlas.count("navigation_layer_0") == 0, "高台 Atlas 零导航多边形（导航空洞）")
	_check(text.count("navigation_layer_0/polygon") == 16, "全表仅地面/过渡 16 格带导航多边形")
	_check(text.contains("physics_layer_0/collision_layer = 1"), "墙体保留 physics_layer_0 = 1")
	_check(text.contains("physics_layer_1/collision_layer = 16"), "高台 physics_layer_1 = 16")
	_check(text.count("physics_layer_1/polygon_0/points") == 12, "全表只有高台 12 格用第二物理层")

## 读回真实地面层的 12 个高台格：TileData 层索引 + 2x2 块心与节点坐标一致。
func _test_tile_data() -> void:
	var tileset: TileSet = _ground.tile_set
	var platform_source: int = -1
	for index: int in range(tileset.get_source_count()):
		var atlas: TileSetAtlasSource = tileset.get_source(tileset.get_source_id(index)) as TileSetAtlasSource
		if atlas != null and String(atlas.resource_name).contains("高台"):
			platform_source = tileset.get_source_id(index)
	_check(platform_source >= 0, "TileSet 内有高台图集源")
	if platform_source < 0:
		return
	var cells: Array[Vector2i] = []
	for cell: Vector2i in _ground.get_used_cells():
		if _ground.get_cell_source_id(cell) == platform_source:
			cells.append(cell)
	_check(cells.size() == 12, "3-1 地面层 3 座 x 4 格 = 12 个高台格：" + str(cells.size()))
	var bad_layer0: int = 0
	var bad_layer1: int = 0
	var bad_nav: int = 0
	for cell: Vector2i in cells:
		var data: TileData = _ground.get_cell_tile_data(cell)
		if data == null:
			bad_layer1 += 1
			continue
		if data.get_collision_polygons_count(0) != 0:
			bad_layer0 += 1
		if data.get_collision_polygons_count(1) == 0:
			bad_layer1 += 1
		elif data.get_collision_polygon_points(1, 0).is_empty():
			bad_layer1 += 1
		if data.get_navigation_polygon(0) != null:
			bad_nav += 1
	_check(bad_layer0 == 0, "高台格第一物理层多边形全为空：" + str(bad_layer0))
	_check(bad_layer1 == 0, "高台格第二物理层多边形全非空：" + str(bad_layer1))
	_check(bad_nav == 0, "高台格零导航多边形：" + str(bad_nav))
	var cell_set: Dictionary = {}
	for cell: Vector2i in cells:
		cell_set[cell] = true
	var block_centers: Array[Vector2] = []
	for cell: Vector2i in cells:
		if cell_set.has(cell + Vector2i(-1, 0)) or cell_set.has(cell + Vector2i(0, -1)):
			continue
		block_centers.append(_ground.to_global(_ground.map_to_local(cell)) + Vector2(8.0, 8.0))
	_check(block_centers.size() == 3, "12 格恰好拼成 3 个 2x2 块：" + str(block_centers.size()))
	var aligned: int = 0
	for center: Vector2 in block_centers:
		for platform: Variant in _platforms:
			if platform.global_position.distance_to(center) <= 0.01:
				aligned += 1
	_check(aligned == block_centers.size(), "每个 2x2 块心都有一座高台节点：" + str(aligned))

## ① 子弹穿过高台覆盖区，并在台后命中真实敌人。
func _test_bullet_through_platform() -> void:
	_crossing = _find_bullet_crossing()
	_check(not _crossing.is_empty(), "3 座高台中有一座存在无墙的水平或垂直穿越线")
	if _crossing.is_empty():
		return
	var from_point: Vector2 = _crossing["from"]
	var to_point: Vector2 = _crossing["to"]
	var axis: Vector2 = _crossing["axis"]
	var center: Vector2 = _crossing["center"]
	var platform: Variant = _crossing["platform"]
	var bullet_mask: int = BULLET_MASK
	_check(_ray_full(from_point, to_point, bullet_mask).is_empty(), "子弹射线（1|8）穿过高台覆盖区无命中")
	_check(_bullet_ray_hit(from_point, to_point).is_empty(), "子弹口径（含 hit_from_inside）穿越线整段无命中")
	var bullet: Node2D = (load(BULLET_SCENE) as PackedScene).instantiate() as Node2D
	_world.add_child(bullet)
	bullet.set("direction", axis)
	bullet.global_position = from_point
	_check(not bool(bullet.call("_sweep_segment", from_point, to_point)), "真实子弹连续扫掠不被台体截断")
	for step: int in range(6):
		bullet.call("_physics_process", 0.05)
	_check(is_instance_valid(bullet) and not bool(bullet.get("_has_hit")), "子弹飞越覆盖区后未销毁")
	if is_instance_valid(bullet):
		var crossed: float = ((bullet.get("global_position") as Vector2) - center).dot(axis)
		_check(crossed > 24.0, "子弹实际越过整个 32px 台体：" + str(crossed))
	var enemy_point: Vector2 = _find_enemy_point(from_point, axis, center)
	_check(enemy_point.is_finite(), "台后找到无墙的敌人落点")
	if not enemy_point.is_finite():
		return
	var enemy: Node2D = (load(ENEMY_SCENE) as PackedScene).instantiate() as Node2D
	enemy.set("config", load(ENEMY_CONFIG))
	_world.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.set("current_hp", 20.0)
	enemy.global_position = enemy_point
	await physics_frame
	var probe: Dictionary = _ray_full(from_point, enemy_point, bullet_mask)
	_check(probe.get("collider") == enemy.get_node("ToachDamageArea"), "路径上唯一命中物是台后敌人的触碰区域")
	var shot: Node2D = (load(BULLET_SCENE) as PackedScene).instantiate() as Node2D
	_world.add_child(shot)
	shot.set("damage", 1.0)
	shot.global_position = from_point
	_check(bool(shot.call("_sweep_segment", from_point, enemy_point)), "子弹越过台体后命中台后敌人")
	_check(is_equal_approx(float(enemy.get("current_hp")), 19.0), "台后敌人实际扣血 1：" + str(enemy.get("current_hp")))
	# 反例守卫：台体若误挂 World 层，同一条射线立刻被拦住。
	platform.collision_layer = 1
	await physics_frame
	_check(not _ray_full(from_point, to_point, bullet_mask).is_empty(), "台体误挂 World 层后被子弹射线命中（反例守卫）")
	platform.collision_layer = 16
	await physics_frame
	_check(_ray_full(from_point, to_point, bullet_mask).is_empty(), "恢复第 5 层后子弹重新穿台")

## ② 台上碎骨可被敌人视线看见；反例守卫证明层选择承重。
func _test_sight_on_platform() -> void:
	var setup: Dictionary = _find_sight_setup()
	_check(not setup.is_empty(), "找到一座可在旁边安置术士的章三高台")
	if setup.is_empty():
		return
	var platform: Variant = setup["platform"]
	_skull.set("global_position", platform.global_position + Vector2(0.0, 20.0))
	_check(bool(platform.call("try_mount", _skull)), "真实碎骨登上章三 32 台面")
	_check((_skull.get("global_position") as Vector2).is_equal_approx(platform.global_position), "上台后身体贴台心")
	var caster: Node2D = (load(CASTER_SCENE) as PackedScene).instantiate() as Node2D
	_world.add_child(caster)
	caster.set_physics_process(false)
	caster.global_position = setup["spot"]
	await physics_frame
	_check(bool(caster.call("_has_sight", _skull.get("global_position"))), "敌人视线能看到台上碎骨")
	_check(_ray_full(setup["spot"], _skull.get("global_position"), 1).is_empty(), "只查 World 的视线射线不被台体挡住")
	platform.collision_layer = 1
	await physics_frame
	_check(not bool(caster.call("_has_sight", _skull.get("global_position"))), "台体误挂 World 层后台上碎骨看不见（反例守卫）")
	platform.collision_layer = 16
	await physics_frame
	_check(bool(caster.call("_has_sight", _skull.get("global_position"))), "恢复第 5 层后台上碎骨重新可见")

## ④ 高台挡住身体：真实角色掩码含 16，掩码 16 的行走体被实际拦停。
func _test_body_blocking() -> void:
	_check((_skull.collision_mask & 16) == 0, "台上真实角色免台体碰撞")
	for occupied: Variant in _platforms:
		occupied.call("release", _skull)
	_check((_skull.collision_mask & 16) != 0, "释放后真实地面角色恢复掩码 16：" + str(_skull.collision_mask))
	var platform: Variant = _platforms[0]
	var from_point: Vector2 = platform.global_position + Vector2(-40.0, 0.0)
	var axis: Vector2 = Vector2.RIGHT
	if not _crossing.is_empty():
		platform = _crossing["platform"]
		from_point = _crossing["from"]
		axis = _crossing["axis"]
	_check(_shape_empty(from_point, 6.0, 16), "行走体起点不在任何高台体内")
	var walker: CharacterBody2D = CharacterBody2D.new()
	walker.collision_mask = 16
	var shape: CollisionShape2D = CollisionShape2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 4.0
	shape.shape = circle
	walker.add_child(shape)
	_world.add_child(walker)
	walker.global_position = from_point
	await physics_frame
	var collision: KinematicCollision2D = walker.move_and_collide(axis * 60.0)
	_check(collision != null, "掩码 16 的行走体被高台挡住")
	if collision != null:
		var collider: Node = collision.get_collider() as Node
		_check(collider == platform or collider is TileMapLayer, "拦停行走体的是高台节点或高台瓦片：" + str(collider))
		var travelled: float = (walker.global_position - from_point).dot(axis)
		_check(travelled < 30.0, "行走体停在台体边缘而不是穿过去：" + str(travelled))

## ⑤ 自带 is_air 的身体跳过补掩码，普通身体保持原行为。
func _test_air_mask_skip() -> void:
	var probe: CharacterBody2D = CharacterBody2D.new()
	probe.collision_mask = 1
	_world.add_child(probe)
	var air: AirProbe = AirProbe.new()
	air.collision_mask = 1
	_world.add_child(air)
	await process_frame
	await process_frame
	_check((probe.collision_mask & 16) != 0, "无 is_air 属性的身体照旧补掩码 16：" + str(probe.collision_mask))
	_check((air.collision_mask & 16) == 0, "is_air 为真的身体掩码保持原值：" + str(air.collision_mask))

## 三座高台里挑一条真实子弹能整段飞过的穿越线（水平优先，必要时沿垂直方向挪开
## 4px 避开 16px 瓦片边界 —— 起点正落在瓦片边上时 hit_from_inside 会误报 tile 本体）。
func _find_bullet_crossing() -> Dictionary:
	for platform: Variant in _platforms:
		var center: Vector2 = platform.global_position
		for axis: Vector2 in [Vector2.RIGHT, Vector2.DOWN]:
			var perpendicular: Vector2 = axis.orthogonal()
			for shift: float in [0.0, 4.0, -4.0]:
				var offset: Vector2 = perpendicular * shift
				var from_point: Vector2 = center - axis * CROSS_SPAN + offset
				var to_point: Vector2 = center + axis * CROSS_SPAN + offset
				if not _shape_empty(from_point, 6.0, 1) or not _shape_empty(to_point, 6.0, 1):
					continue
				if not _bullet_ray_hit(from_point, to_point).is_empty():
					continue
				return {"platform": platform, "center": center, "axis": axis,
						"from": from_point, "to": to_point}
	return {}

## 沿穿越轴找台后空地上（不在墙里、子弹整段可达）的敌人落点。
func _find_enemy_point(from_point: Vector2, axis: Vector2, center: Vector2) -> Vector2:
	for offset: float in ENEMY_OFFSETS:
		var point: Vector2 = center + axis * offset
		if not _shape_empty(point, 6.0, 1):
			continue
		if not _ray_empty(from_point, point, 1):
			continue
		if not _bullet_ray_hit(from_point, point).is_empty():
			continue
		return point
	return Vector2(INF, INF)

## 找一座旁边能站术士且到台心无墙的高台。
func _find_sight_setup() -> Dictionary:
	for platform: Variant in _platforms:
		var target: Vector2 = platform.global_position
		for distance: float in [40.0, 48.0, 56.0, 64.0, 72.0, 80.0]:
			for index: int in range(8):
				var spot: Vector2 = target + Vector2.from_angle(index * PI / 4.0) * distance
				if not _shape_empty(spot, 6.0, 1):
					continue
				if not _ray_empty(spot, target, 1):
					continue
				return {"platform": platform, "spot": spot}
	return {}

## 射线查询：只撞身体（用于"是否有墙"的判定）。
func _ray_empty(from_point: Vector2, to_point: Vector2, mask: int) -> bool:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from_point, to_point, mask)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return _world.get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## 射线查询：身体与区域都撞（子弹口径）。
func _ray_full(from_point: Vector2, to_point: Vector2, mask: int) -> Dictionary:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from_point, to_point, mask)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	return _world.get_world_2d().direct_space_state.intersect_ray(query)

## 与 Bullet._sweep_segment 完全同参的射线（含 hit_from_inside），用来判定"子弹真能飞过这段"。
func _bullet_ray_hit(from_point: Vector2, to_point: Vector2) -> Dictionary:
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(from_point, to_point, BULLET_MASK)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.hit_from_inside = true
	return _world.get_world_2d().direct_space_state.intersect_ray(query)

## 形状查询：给定掩码下该点是否空。
func _shape_empty(point: Vector2, radius: float, mask: int) -> bool:
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = radius
	query.shape = circle
	query.transform = Transform2D(0.0, point)
	query.collision_mask = mask
	return _world.get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()

## 清理节点与音频，输出可信断言数量与退出码。
func _finish() -> void:
	if is_instance_valid(_room):
		_room.queue_free()
	if is_instance_valid(_world):
		_world.queue_free()
	await process_frame
	for channel: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		channel.call("stop")
		channel.set("stream", null)
	await create_timer(0.2).timeout
	print("CH3_LAYER_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)
