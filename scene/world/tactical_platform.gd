## ===== 固定地图高台：实体障碍、单人占位与安全上下台 =====
##
## 【物理层】collision_layer = 16（第 5 物理层；project.godot 里的层标签 "Bullet" 是历史命名）
## 是既有约定：章三 32x32 高台由 GroundTileMapLayer 的 4 格瓦片拼出同一层，节点自建的矩形
## 留给训练场这类没有瓦片的地图。绝不能改挂第 1 层（World），否则子弹会被台体拦住、敌人视线
## 也看不到台上角色 —— 这两条都由 _tools/tests/chapter3/test_chapter3_platform_layer.gd 钉住。
##
## 【尺寸】platform_size 默认 24x24（训练场两座，碎骨专项测试依赖该默认值）；章三烘焙节点
## 显式传 32x32。绘制与找落点的几何全部从 platform_size 推导，不留 24 的硬编码。
##
## 【外观】编辑器预览与实机共用 deck_image。警戒线沿用 floor3_assets.py 的 5px 带宽和 8px 周期。
extends StaticBody2D
class_name TacticalPlatform

## ===== 警戒线配色与几何（十六进制见行尾注释，与 floor3_assets.py:78-80 同值）=====
const RING_INK: Color = Color(0.101961, 0.090196, 0.070588, 1.0) ## #1a1712 最外 1px 描边 / 标记深描边
const RING_YELLOW: Color = Color(0.909804, 0.760784, 0.352941, 1.0) ## #e8c25a 45° 斜纹亮带
const RING_DARK: Color = Color(0.168627, 0.141176, 0.113725, 1.0) ## #2b241d 45° 斜纹暗带
const MARK_FREE: Color = Color(0.439216, 0.850980, 0.811765, 1.0) ## #70d9cf 空置四角青点
const MARK_BUSY: Color = Color(1.0, 0.360784, 0.227451, 1.0) ## #ff5c3a 被占用四角与中央实心块
const RING_BAND: int = 5 ## 斜纹带宽（px），对齐 floor3_assets.RING_BAND
const RING_STRIPE: int = 4 ## 单色斜纹长度（px）；黄 4 + 暗 4 = 周期 8px
const BODY_TOP_LINE: Color = Color("#9297a0")
static var _decks: Dictionary[Vector2i, Texture2D] = {} ## 每种尺寸共享底图，占用灯另画。

@export var platform_size: Vector2 = Vector2(24, 24) ## 地图中的固定障碍尺寸；章三烘焙节点显式传 32x32。
@export var interaction_radius: float = 38.0 ## 靠近平台边缘可按空格；32 台面半宽 16 + 一格站位余量。
var destroyed: bool = false ## Permanent rubble for this room instance.
var occupant: WeakRef = null ## Single allied or hostile ranged occupant.
var _entry_point: Vector2 = Vector2.ZERO ## 下台优先返回实际登台点。

## 创建专用身体障碍层，枪弹从平台上方通过。
func _ready() -> void:
	var editor_preview: CanvasItem = get_node_or_null("EditorPreview") as CanvasItem
	if editor_preview != null:
		editor_preview.hide()
	add_to_group(&"tactical_platform")
	collision_layer = 16
	collision_mask = 0
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = platform_size
	shape.shape = rectangle
	add_child(shape)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for body: Node in get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"enemy"):
		if not (body is Enemy and (body as Enemy).is_air):
			_enable_body_collision(body)
	get_tree().node_added.connect(_on_node_added)
	queue_redraw()

## 新出生角色和敌人同样把高台当实体障碍；自带 is_air 为真的空中单位（无人机）飞越台体。
func _on_node_added(node: Node) -> void:
	if not (node is CharacterBody2D):
		return
	var is_air: Variant = node.get("is_air") ## 没有该属性的节点返回 null，保持原行为。
	if is_air is bool and is_air:
		return
	## 【不要】把节点本身交给 call_deferred：它可能在延迟调用执行前就被 release（测试里大量
	## 临时假人/特效就是这种），而**已释放的对象传不进 `Node` 形参**，会报
	## "Cannot convert argument 1 from Object to Object"。改传实例 id，执行时再回查。
	_enable_body_collision_by_id.call_deferred(node.get_instance_id())


## 延迟版：按实例 id 回查节点（已释放则什么都不做）。
func _enable_body_collision_by_id(instance_id: int) -> void:
	var node: Object = instance_from_id(instance_id)
	if node is CharacterBody2D:
		_enable_body_collision(node as Node)

## 障碍层只增加到身体，不影响子弹和敌人感应区域。
func _enable_body_collision(node: Node) -> void:
	if is_instance_valid(node) and node is CharacterBody2D:
		if node is Enemy and ((node as Enemy).is_air or (node as Enemy).on_platform):
			return
		if node.get("is_elevated") == true:
			return
		(node as CharacterBody2D).collision_mask |= 16

## 训练地图指定两处高台，不随角色移动或临时部署；尺寸沿用 platform_size 默认值。
static func install_training(room: Node) -> void:
	for point: Vector2 in [Vector2(96, 80), Vector2(192, 136)]:
		var platform: TacticalPlatform = TacticalPlatform.new()
		platform.position = point
		room.add_child(platform)

## 空置且靠近才可登台；记录真实落脚位置。
func try_mount(actor: CharacterBody2D) -> bool:
	if destroyed or actor == null or not actor.has_method("can_mount_platform") or not bool(actor.call("can_mount_platform")) or (occupant != null and is_instance_valid(occupant.get_ref())):
		return false
	if global_position.distance_to(actor.global_position) > interaction_radius:
		return false
	_entry_point = actor.global_position
	occupant = weakref(actor)
	actor.set_meta(&"platform_collision_mask", actor.collision_mask)
	actor.collision_mask &= ~16
	actor.add_collision_exception_with(self)
	actor.global_position = global_position
	queue_redraw()
	return true

## Hostile casters and mortar gunners share the same single occupancy slot.
func try_mount_enemy(enemy: CharacterBody2D) -> bool:
	if destroyed or not is_instance_valid(enemy) or not enemy is Enemy:
		return false
	var frames: String = (enemy as Enemy).config.display_name if (enemy as Enemy).config != null else ""
	if not ("术" in frames or "炮" in frames or bool(enemy.get_meta(&"chapter4_can_mount", false))):
		return false
	if occupant != null and is_instance_valid(occupant.get_ref()):
		return false
	_entry_point = enemy.global_position
	occupant = weakref(enemy)
	enemy.set_meta(&"platform_collision_mask", enemy.collision_mask)
	enemy.collision_mask = 0
	enemy.add_collision_exception_with(self)
	enemy.global_position = global_position
	(enemy as Enemy).on_platform = true
	enemy.set_meta(&"on_platform", true)
	enemy.set_meta(&"tactical_platform", weakref(self))
	var exit_callback: Callable = release_enemy.bind(enemy)
	if not enemy.tree_exiting.is_connected(exit_callback):
		enemy.tree_exiting.connect(exit_callback, CONNECT_ONE_SHOT)
	queue_redraw()
	return true

## Release the current occupant and its exit callback, including ordinary dismounts.
func release_enemy(enemy: CharacterBody2D) -> void:
	if not is_instance_valid(enemy):
		return
	var exit_callback: Callable = release_enemy.bind(enemy)
	if enemy.tree_exiting.is_connected(exit_callback):
		enemy.tree_exiting.disconnect(exit_callback)
	if occupant == null or occupant.get_ref() != enemy:
		return
	occupant = null
	(enemy as Enemy).on_platform = false
	enemy.set_meta(&"on_platform", false)
	enemy.remove_meta(&"tactical_platform")
	enemy.collision_mask = int(enemy.get_meta(&"platform_collision_mask", 17))
	enemy.remove_collision_exception_with(self)
	queue_redraw()

## 在平台周边找实际可站立的下台点，封死时拒绝且不消耗CD。
func try_dismount(actor: CharacterBody2D) -> bool:
	if occupant == null or occupant.get_ref() != actor:
		return false
	var point: Vector2 = find_exit(actor)
	if not point.is_finite():
		return false
	actor.global_position = point
	release(actor)
	return true

## 台面外扩余量：24 台面为 0（与旧常量逐位一致），32 台面为 4。
func exit_pad() -> float:
	return maxf(0.0, maxf(platform_size.x, platform_size.y) * 0.5 - 12.0)

## 碰撞体、其他角色和敌人的身体均参与落点检查；查询必须同时排除演员与台体自身 RID，
## 否则 32 台面第一档环距的斜向点会命中自己，落点被迫外推一档。
func find_exit(actor: CharacterBody2D) -> Vector2:
	var pad: float = exit_pad()
	var minimum: float = maxf(20.0, 20.0 + pad)
	var points: Array[Vector2] = [_entry_point]
	for distance: float in [24.0 + pad, 32.0 + pad, 40.0 + pad]:
		for index: int in range(8):
			points.append(global_position + Vector2.from_angle(index * PI / 4.0) * distance)
	var excluded: Array[RID] = [actor.get_rid(), get_rid()]
	for point: Vector2 in points:
		if point.distance_to(global_position) < minimum:
			continue
		var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
		var circle: CircleShape2D = CircleShape2D.new()
		circle.radius = 6.0
		query.shape = circle
		query.transform = Transform2D(0.0, point)
		query.collision_mask = 1 | 2 | 4 | 16
		query.exclude = excluded
		if get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
			return point
	return Vector2(INF, INF)

## 倒地、重置或退出房间时释放占位，恢复身体碰撞。
func release(actor: CharacterBody2D) -> void:
	if occupant != null and occupant.get_ref() == actor:
		occupant = null
	if is_instance_valid(actor):
		actor.collision_mask = int(actor.get_meta(&"platform_collision_mask", actor.collision_mask)) | 16
		actor.remove_collision_exception_with(self)
	queue_redraw()

## 像素平台区分顶面与立面，台体顶面外沿一圈警戒线，四角标示指定架枪点。
func _draw() -> void:
	if destroyed:
		for index: int in range(9):
			var point: Vector2 = Vector2((index % 3 - 1) * 9, (index / 3 - 1) * 8)
			draw_rect(Rect2(point, Vector2(5, 3)), BODY_TOP_LINE.darkened(0.2))
		return
	var size: Vector2i = Vector2i(platform_size.round())
	var origin: Vector2 = -platform_size * 0.5
	if not _decks.has(size):
		_decks[size] = ImageTexture.create_from_image(deck_image(size))
	# 随台体一起消失的两级落影，训练场非整格的 24 像素高台也贴合实际边缘。
	draw_rect(Rect2(origin + Vector2(3, 5), platform_size), Color(0.04, 0.05, 0.08, 0.16))
	draw_rect(Rect2(origin + Vector2(1, 2), platform_size), Color(0.04, 0.05, 0.08, 0.29))
	draw_texture(_decks[size], origin)
	if occupant != null and is_instance_valid(occupant.get_ref()):
		for point: Vector2i in _lamps(size):
			draw_rect(Rect2(origin + Vector2(point), Vector2(2, 2)), MARK_BUSY)
		draw_rect(Rect2(Vector2(-3, -3), Vector2(6, 6)), MARK_BUSY)

## 前后两对灯都装在台面护角内，立面不随占位变色。
static func _lamps(size: Vector2i) -> Array[Vector2i]:
	var front: int = _deck_height(size) - 3
	return [Vector2i(1, 1), Vector2i(size.x - 3, 1), Vector2i(1, front), Vector2i(size.x - 3, front)]

## 24 与 32 像素的台体分别留出 6 与 8 像素的正面。
static func _deck_height(size: Vector2i) -> int:
	return size.y - roundi(size.y * 0.25)

## 按原占地构造顶板、警戒带、折边和支架，编辑器预览也从这里烘焙。
static func deck_image(size: Vector2i) -> Image:
	var image: Image = Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(RING_INK)
	var w: int = size.x
	var h: int = _deck_height(size)
	var band: int = mini(RING_BAND, h / 2 - 5)
	for y: int in range(1, h - 1):
		for x: int in range(1, w - 1):
			var edge: int = mini(mini(x, w - 1 - x), mini(y, h - 1 - y))
			if edge > band:
				continue
			var paint: Color = RING_YELLOW if (x + y) % (RING_STRIPE * 2) < RING_STRIPE else RING_DARK
			if x == 1 or y == 1:
				paint = paint.lightened(0.29)
			elif x == w - 2 or y == h - 2:
				paint = paint.darkened(0.33)
			image.set_pixel(x, y, paint)
	# 压制钢板，板面亮边朝左上，左右两侧有铆钉。
	var plate: Rect2i = Rect2i(0, 0, w, h).grow(-band - 2)
	image.fill_rect(plate, Color("#454c56"))
	image.fill_rect(plate.grow_individual(0, 0, -1, -1), Color("#606975"))
	image.fill_rect(Rect2i(plate.position, Vector2i(plate.size.x - 1, 1)), Color("#939da4"))
	for x: int in [plate.position.x + 1, plate.end.x - 3]:
		for y: int in [plate.position.y + 1, plate.end.y - 3]:
			image.set_pixel(x, y, Color("#343c45"))
			image.set_pixel(x, y + 1, Color("#90979b"))
	for y: int in range(plate.position.y + 3, plate.end.y - 2, 3):
		image.fill_rect(Rect2i(plate.position.x + 3, y, plate.size.x - 6, 1), Color("#505a66"))
	for point: Vector2i in _lamps(size):
		image.fill_rect(Rect2i(point - Vector2i.ONE, Vector2i(4, 4)), RING_INK)
		image.fill_rect(Rect2i(point, Vector2i(2, 2)), MARK_FREE)
	# 上梁下方压暗一阶，凹入的百叶窗与外侧两根柱脚保持分离。
	var face: int = size.y - h
	image.fill_rect(Rect2i(1, h, w - 2, face - 1), Color("#292c35"))
	image.fill_rect(Rect2i(1, h, w - 2, 1), Color("#686b6c"))
	for y: int in range(h + 2, size.y - 1, 2):
		image.fill_rect(Rect2i(8, y, w - 16, 1), Color("#464f59"))
	for x: int in [2, w - 7]:
		image.fill_rect(Rect2i(x, h, 5, face - 1), Color("#171b23"))
		image.fill_rect(Rect2i(x, h, 4, face - 2), Color("#535963"))
		image.fill_rect(Rect2i(x, h, 1, face - 2), Color("#868c91"))
		image.fill_rect(Rect2i(x, h, 4, 1), Color("#a5a694"))
		image.fill_rect(Rect2i(x + 1, h + 2, 2, 1), Color("#292e34"))
	return image

## Force an occupied ally or enemy down without checking the actor's mount cooldown.
func force_dismount(actor: CharacterBody2D, direction: Vector2 = Vector2.ZERO) -> bool:
	if not is_instance_valid(actor) or occupant == null or occupant.get_ref() != actor:
		return false
	var point: Vector2 = find_exit(actor) if direction.is_zero_approx() else _find_directional_exit(actor, direction.normalized())
	if not point.is_finite() and direction.is_zero_approx():
		point = _find_emergency_exit(actor)
	if not point.is_finite():
		return false
	actor.global_position = point
	if actor is Enemy:
		release_enemy(actor)
	else:
		release(actor)
		if actor.has_method("note_platform_left"):
			actor.call("note_platform_left", self) ## 碎骨转进：记录离开的高台、作废换台机会
		if actor.get("is_elevated") != null:
			actor.set("is_elevated", false)
			actor.set("platform", null)
			actor.set("_transition_left", 0.0)
			actor.set("_grenade_cast_left", 0.0)
			actor.call("_sync_grenade_mode")
	actor.set_meta(&"on_platform", false)
	return true

## 推拉按受力侧搜索落点，用实际身体形状验证落点与到岸路段。
func _find_directional_exit(actor: CharacterBody2D, direction: Vector2) -> Vector2:
	var collider: CollisionShape2D = actor.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collider == null or collider.shape == null:
		return Vector2.INF
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = collider.shape
	query.exclude = [actor.get_rid(), get_rid()]
	var start: Transform2D = collider.global_transform
	var ground: TileMapLayer = get_parent().get_node_or_null("GroundTileMapLayer") as TileMapLayer
	var pad: float = exit_pad()
	for distance: float in [24.0 + pad, 32.0 + pad, 40.0 + pad]:
		for angle: float in [0.0, PI / 8.0, -PI / 8.0, PI / 4.0, -PI / 4.0]:
			var point: Vector2 = global_position + direction.rotated(angle) * distance
			if ground != null and ground.get_cell_tile_data(ground.local_to_map(ground.to_local(point))) == null:
				continue
			var offset: Vector2 = point - actor.global_position
			query.transform = start.translated(offset)
			query.motion = Vector2.ZERO
			query.collision_mask = 1 | 2 | 4 | 16
			if not space.intersect_shape(query, 1).is_empty():
				continue
			query.transform = start
			query.motion = offset
			query.collision_mask = 1
			var path: PackedFloat32Array = space.cast_motion(query)
			if not path.is_empty() and path[0] >= 1.0:
				return point
	return Vector2.INF

## A blocked ordinary exit may use a wider collision-tested ring, never a wall teleport.
func _find_emergency_exit(actor: CharacterBody2D) -> Vector2:
	for distance: float in [56.0, 72.0, 96.0, 128.0]:
		for index: int in range(16):
			var point: Vector2 = global_position + Vector2.from_angle(index * TAU / 16.0) * distance
			var ground: TileMapLayer = get_parent().get_node_or_null("GroundTileMapLayer") as TileMapLayer
			if ground != null and ground.get_cell_tile_data(ground.local_to_map(ground.to_local(point))) == null:
				continue
			var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
			var circle: CircleShape2D = CircleShape2D.new()
			circle.radius = 6.0
			query.shape = circle
			query.transform = Transform2D(0.0, point)
			query.collision_mask = 1 | 2 | 4 | 16
			query.exclude = [actor.get_rid(), get_rid()]
			if get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
				return point
	return Vector2(INF, INF)

## Replace actual baked platform tiles, remove body collision and reopen the shared route grid.
func destroy_platform() -> void:
	if destroyed:
		return
	var room: Node = get_parent()
	var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").for_room(room)
	var ground: TileMapLayer = room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	var occupant_body: CharacterBody2D = occupant.get_ref() as CharacterBody2D if occupant != null else null
	if is_instance_valid(occupant_body):
		force_dismount(occupant_body)
	destroyed = true
	remove_from_group(&"tactical_platform")
	collision_layer = 0
	for child: Node in get_children():
		if child is CollisionShape2D:
			(child as CollisionShape2D).set_deferred("disabled", true)
	if ground != null:
		var corner: Vector2 = global_position - platform_size * 0.5
		var begin: Vector2i = ground.local_to_map(ground.to_local(corner + Vector2.ONE * 0.01))
		var end: Vector2i = ground.local_to_map(ground.to_local(corner + platform_size - Vector2.ONE * 0.01))
		for y: int in range(begin.y, end.y + 1):
			for x: int in range(begin.x, end.x + 1):
				var cell: Vector2i = Vector2i(x, y)
				ground.set_cell(cell, 0, Vector2i(4, 0))
				if routes != null:
					var grid: AStarGrid2D = routes.get("grid") as AStarGrid2D
					if grid.is_in_boundsv(cell):
						grid.set_point_solid(cell, false)
						var open_cells: Array[Vector2i] = routes.get("_open_cells")
						if not open_cells.has(cell):
							open_cells.append(cell)
		ground.update_internals()
		## 高台格重新可走：依赖网格的缓存（远程站位开阔度、清障判断等）随 revision 失效。
		if routes != null:
			routes.set("revision", int(routes.get("revision")) + 1)
	if is_instance_valid(occupant_body) and occupant != null:
		# With rubble walkable even a fully surrounded occupant may remain safely at its old center.
		if occupant_body is Enemy:
			release_enemy(occupant_body)
		else:
			release(occupant_body)
			if occupant_body.has_method("note_platform_left"):
				occupant_body.call("note_platform_left", self) ## 碎骨转进：被毁高台同样作废换台机会
			occupant_body.set("is_elevated", false)
			occupant_body.set("platform", null)
			occupant_body.set("_transition_left", 0.0)
			occupant_body.call("_sync_grenade_mode")
	queue_redraw()
