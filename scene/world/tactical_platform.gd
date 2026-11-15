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
## 【警戒线】像素规则与 _tools/assets/floor3_assets.py 的 RING_BAND / draw_warning_ring /
## draw_occupancy（该文件 850-896 行）同源同值；改带宽或配色必须两处同改，否则预览与实机会漂。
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
const RING_CLEAR: Color = Color(0.0, 0.0, 0.0, 0.0) ## 台体内部不画警戒线
## ===== 台体本体配色（沿用旧 24 台面观感，只把常量换成比例）=====
const BODY_FILL: Color = Color(0.301961, 0.325490, 0.376471, 1.0) ## #4d5360 顶面
const BODY_FACE: Color = Color(0.188235, 0.203922, 0.250980, 1.0) ## #303440 正面立面
const BODY_TOP_LINE: Color = Color(0.572549, 0.592157, 0.627451, 1.0) ## #9297a0 顶面亮线
const FACE_RATIO: float = 1.0 / 3.0 ## 立面高度占台体高度的比例（24 台面 = 8px，与旧常量一致）
const EDGE_STEP: float = 2.0 ## 顶面亮线的内缩与粗细（px）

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
	var origin: Vector2 = -platform_size * 0.5
	var rect: Rect2 = Rect2(origin, platform_size)
	draw_rect(rect, BODY_FILL)
	var face_height: float = roundf(platform_size.y * FACE_RATIO)
	draw_rect(Rect2(origin + Vector2(0.0, platform_size.y - face_height),
			Vector2(platform_size.x, face_height)), BODY_FACE)
	draw_line(origin + Vector2(EDGE_STEP, EDGE_STEP),
			origin + Vector2(platform_size.x - EDGE_STEP, EDGE_STEP), BODY_TOP_LINE, EDGE_STEP)
	_draw_warning_ring(origin)
	_draw_occupancy(origin)

## 台体顶面外沿一圈警戒线：最外 1px 深描边 + 内缩 1px 起 5px 宽 45° 斜纹（黄 4px + 暗 4px）。
## 逐行按单色块合并 draw_rect，结果与 floor3_assets.py 的逐像素写法逐位一致；
## 只画在 platform_size 覆盖范围内，不外扩到地面格（外扩会把占地变成 48x48）。
func _draw_warning_ring(origin: Vector2) -> void:
	var width: int = int(roundf(platform_size.x))
	var height: int = int(roundf(platform_size.y))
	for row: int in range(height):
		var near_edge: int = mini(row, height - 1 - row)
		if near_edge > RING_BAND:
			_draw_ring_span(origin, row, width, height, 0, RING_BAND)
			_draw_ring_span(origin, row, width, height, width - 1 - RING_BAND, width - 1)
		else:
			_draw_ring_span(origin, row, width, height, 0, width - 1)

## 同一行内的一段警戒线：连续同色像素合成一次 draw_rect，内圈（透明）跳过不画。
func _draw_ring_span(origin: Vector2, row: int, width: int, height: int, from_column: int, to_column: int) -> void:
	var run_start: int = -1
	var run_color: Color = RING_CLEAR
	for column: int in range(maxi(from_column, 0), to_column + 1):
		var color: Color = _ring_color(column, row, width, height)
		if run_start >= 0 and (color != run_color or color == RING_CLEAR):
			draw_rect(Rect2(origin + Vector2(run_start, row), Vector2(column - run_start, 1)), run_color)
			run_start = -1
		if run_start < 0 and color != RING_CLEAR:
			run_start = column
			run_color = color
	if run_start >= 0:
		draw_rect(Rect2(origin + Vector2(run_start, row), Vector2(to_column + 1 - run_start, 1)), run_color)

## 单像素警戒线颜色：边距 0 = 深描边，1~5 = 45° 斜纹（周期 8px），其余透明。
func _ring_color(column: int, row: int, width: int, height: int) -> Color:
	var edge: int = mini(mini(column, row), mini(width - 1 - column, height - 1 - row))
	if edge == 0:
		return RING_INK
	if edge <= RING_BAND:
		return RING_YELLOW if (((column + row) >> 2) % 2) == 0 else RING_DARK
	return RING_CLEAR

## 两态标记：空置 = 四角 2x2 青点 + 1px 深描边；被占用 = 四角红橙 + 中央 6x6 实心块。
## 靠形状而非只靠色相区分：白色混凝土墩顶面与青点明度只差 0.05，没有深描边读不出空置。
func _draw_occupancy(origin: Vector2) -> void:
	var width: int = int(roundf(platform_size.x))
	var height: int = int(roundf(platform_size.y))
	var busy: bool = occupant != null and is_instance_valid(occupant.get_ref())
	var color: Color = MARK_BUSY if busy else MARK_FREE
	for corner: Vector2i in [Vector2i(1, 1), Vector2i(width - 3, 1),
			Vector2i(1, height - 3), Vector2i(width - 3, height - 3)]:
		draw_rect(Rect2(origin + Vector2(corner.x - 1, corner.y - 1), Vector2(4, 4)), RING_INK)
		draw_rect(Rect2(origin + Vector2(corner), Vector2(2, 2)), color)
	if busy:
		var center: Vector2 = Vector2(floorf((platform_size.x - 6.0) * 0.5), floorf((platform_size.y - 6.0) * 0.5))
		draw_rect(Rect2(origin + center, Vector2(6, 6)), color)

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
