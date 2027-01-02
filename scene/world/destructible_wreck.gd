## ===== 第五层持久残骸：中立、可被双方清理的地面障碍 =====
## 堡垒与精英车机死后留下；阻挡地面单位、直射弹与有限光束视线，飞行单位越过。
## 不在敌我索敌组里，不参与击杀、占门、掉落、插曲或过波／胜利判定。
## 受伤入口只有 receive_wreck_damage()：0防0法抗，不闪避不无敌；清理后散成无碰撞碎屑。
extends StaticBody2D
class_name DestructibleWreck

signal cleared(wreck: DestructibleWreck)

const GROUP: StringName = &"chapter5_wreck"
const BURN_FPS: float = 12.0 ## 火焰与浓烟按此帧率步进，保持像素动画的顿挫。
const BURN_POINTS: Dictionary = { ## 火点相对足迹中心（贴图未镜像时），对应车体破口。
"car": [Vector2(-13, -1), Vector2(5, -4), Vector2(16, 3)],
"helicopter": [Vector2(-11, 3), Vector2(3, 0), Vector2(17, 6)]
}
const SMOKE_PUFFS: int = 8 ## 每个火点的烟团数。
const SMOKE_HEIGHT: float = 48.0 ## 烟柱升到完全消散的高度。
const SMOKE_Z: int = 8 ## 烟柱盖过经过的单位，与坠毁特效同层。
const FLAME_OUTER: Color = Color("dd4b22")
const FLAME_CORE: Color = Color("ffbc57")
const FLAME_HOT: Color = Color("fff0b0")
const SMOKE_DARK: Color = Color(0.08, 0.07, 0.07)
const SMOKE_PALE: Color = Color(0.3, 0.28, 0.27)
var kind: String = "car" ## fortress_steel / fortress_sandstone / car / helicopter。
var max_hp: float = 24.0 ## 初值见设计文档第4.1节。
var current_hp: float = 24.0 ## 鸭子类型兼容 target_is_alive。
var is_dead: bool = false ## 清理后为真；清理不可逆、不触发二次事件。
var footprint: Vector2 = Vector2(48, 32) ## 碰撞矩形（像素），不沿烟尘外缘。
var texture: Texture2D = null ## 残骸外观；源图尺寸不等于碰撞尺寸。
var visual_offset: Vector2 = Vector2.ZERO ## 外观相对碰撞中心的偏移。
var visual_scale: Vector2 = Vector2.ONE
var tint: Color = Color(1, 1, 1, 1)
var burning: bool = false ## 精英车机残骸持续燃烧冒烟，清理后熄灭。
var blocked_cells: Array[Vector2i] = [] ## 实际写入地面路线网格的占格。
var damage_log: Dictionary = {} ## kind -> 累计伤害（测试核对双方/类型来源）。
var _sprite: Sprite2D = null
var _blink_left: float = 0.0
var _routes: RefCounted = null
var _smoke: Node2D = null ## 浓烟绘制层，高于单位。
var _burn_time: float = 0.0
var _burn_tick: int = 0

## 配置后入树：先推开重叠角色，再启用碰撞与占格。
func setup(wreck_kind: String, hp: float, size: Vector2, art: Texture2D, art_offset: Vector2 = Vector2.ZERO) -> void:
	kind = wreck_kind
	max_hp = hp
	current_hp = hp
	footprint = size
	texture = art
	visual_offset = art_offset

## 实体层与World(1)同层：挡地面移动、直射弹与视线；飞行单位碰撞掩码为0不受影响。
func _ready() -> void:
	if overlaps_spawn_protection():
		queue_free()
		return
	add_to_group(GROUP)
	collision_layer = 1
	collision_mask = 0
	z_index = 0
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite = Sprite2D.new()
	_sprite.texture = texture
	_sprite.position = visual_offset ## 纹理中心的世界偏移（不再随缩放二次放大）。
	_sprite.scale = visual_scale
	_sprite.modulate = tint
	## 与角色同层参与房间 Y 排序（不再整层压在角色头上）；贴图画在本节点血条之下。
	_sprite.show_behind_parent = true
	add_child(_sprite)
	if burning:
		_smoke = Node2D.new()
		_smoke.name = "Smoke"
		_smoke.z_index = SMOKE_Z
		_smoke.draw.connect(_draw_smoke)
		add_child(_smoke)
	_push_out_overlaps()
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = footprint
	shape.shape = rectangle
	add_child(shape)
	_routes = load("res://scene/world/ground_route_grid.gd").call("for_room", _room())
	if _routes != null:
		blocked_cells = _routes.call("cells_in_rect", rect())
		_routes.call("set_dynamic_block", blocked_cells, true)
	queue_redraw()

## 所属战斗房根节点（含 GroundTileMapLayer）。
func _room() -> Node:
	var node: Node = get_parent()
	while node != null and node.get_node_or_null("GroundTileMapLayer") == null:
		node = node.get_parent()
	return node

## 拟生成的完整足迹是否侵入固定出兵净空；不依赖房间脚本类型或当前门权。
func overlaps_spawn_protection() -> bool:
	var room: Node = _room()
	if room == null:
		return false
	var zones: Array = []
	var sorties: Dictionary = room.get_meta(&"wreck_sortie_protection", {}) as Dictionary
	for node: Node in room.find_children("*", "", true, false):
		if not node is Node2D:
			continue
		if node.is_in_group(&"chapter4_door"):
			var point: Vector2 = (node as Node2D).global_position + (node.get("spawn_offset") as Vector2)
			zones.append({"point": point, "radius": 20.0}) ## 12px净空与最大8px地面身体。
		elif node.is_in_group(&"chapter5_fortress") and node.has_method(&"door_point"):
			var radius: float = 6.0
			var config: Resource = node.get("fortress_config") as Resource
			if config != null:
				var catalog: Script = load("res://resources/config/chapter5_unit_catalog.gd") as Script
				for id: String in config.get("sortie_roster"):
					var actor: Resource = catalog.call("actor_config", id) as Resource
					if actor != null and actor.get("is_air") != true:
						radius = maxf(radius, float(actor.get("collision_radius")))
			var exit_point: Vector2 = node.call("door_point") as Vector2
			sorties[exit_point] = maxf(float(sorties.get(exit_point, 0.0)), 12.0 + radius)
	## 堡垒本体死亡会被释放；出生点保护留在房间内，不随旧节点消失。
	room.set_meta(&"wreck_sortie_protection", sorties)
	for point: Vector2 in sorties:
		zones.append({"point": point, "radius": float(sorties[point])})
	for zone: Dictionary in zones:
		if _intersects_spawn_circle(zone["point"] as Vector2, float(zone["radius"])):
			return true
	return false
## 12px接兵净空加允许地面体半径；用矩形最近点判圆相交，不能只检查残骸中心。
func _intersects_spawn_circle(point: Vector2, radius: float) -> bool:
	return nearest_point(point).distance_squared_to(point) <= radius * radius

## 世界坐标碰撞矩形。
func rect() -> Rect2:
	return Rect2(global_position - footprint * 0.5, footprint)

## 矩形表面到某点的最近点（近战与射程按表面计算）。
func nearest_point(point: Vector2) -> Vector2:
	var area: Rect2 = rect()
	return Vector2(clampf(point.x, area.position.x, area.end.x), clampf(point.y, area.position.y, area.end.y))

## 到表面的距离：贴边站立的近战单位可以够到大块残骸。
func surface_distance(point: Vector2) -> float:
	return point.distance_to(nearest_point(point))

## 唯一受伤入口：任何阵营、直射/法术/近战/爆炸都按原值扣（0防0法抗）。
func receive_wreck_damage(amount: float, damage_kind: StringName = &"direct", _source_team: String = "") -> void:
	if is_dead or amount <= 0.0:
		return
	current_hp = maxf(0.0, current_hp - amount)
	damage_log[str(damage_kind)] = float(damage_log.get(str(damage_kind), 0.0)) + amount
	_blink_left = 0.1
	preload("res://scene/effects/combat_feedback.gd").hit(self, Vector2.ZERO, false)
	queue_redraw()
	if current_hp <= 0.0:
		clear()

## 清理：散成无碰撞碎屑、撤销占格；只发中立受击反馈，不结算击杀/赏金/敌援。
func clear() -> void:
	if is_dead:
		return
	is_dead = true
	current_hp = 0.0
	remove_from_group(GROUP)
	collision_layer = 0
	for child: Node in get_children():
		if child is CollisionShape2D:
			(child as CollisionShape2D).set_deferred("disabled", true)
	if _routes != null and not blocked_cells.is_empty():
		_routes.call("set_dynamic_block", blocked_cells, false)
		blocked_cells.clear()
	burning = false
	if _smoke != null:
		_smoke.queue_free()
		_smoke = null
	if _sprite != null:
		_sprite.modulate = Color(0.45, 0.4, 0.36, 0.55)
		_sprite.scale = visual_scale * Vector2(1.0, 0.5)
		_sprite.position = visual_offset + Vector2(0, footprint.y * 0.25)
	PixelFx.explosion(get_parent(), global_position, minf(footprint.x, footprint.y) * 0.4)
	cleared.emit(self)
	queue_redraw()

## 生成前把已有角色沿最近合法边推出；不随机挪到别的战线，也不把人夹进碰撞体。
func _push_out_overlaps() -> void:
	var area: Rect2 = rect().grow(7.0)
	var bodies: Array[Node] = get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"enemy") + get_tree().get_nodes_in_group(&"chapter4_support")
	for node: Node in bodies:
		var body: Node2D = node as Node2D
		if body == null or body.get("is_air") == true or not area.has_point(body.global_position):
			continue
		var point: Vector2 = body.global_position
		var exits: Array[Vector2] = [Vector2(area.position.x - 1.0, point.y), Vector2(area.end.x + 1.0, point.y),
			Vector2(point.x, area.position.y - 1.0), Vector2(point.x, area.end.y + 1.0)]
		exits.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(point) < b.distance_squared_to(point))
		for candidate: Vector2 in exits:
			if _standable(candidate, body):
				body.global_position = candidate
				break

## 推出落点必须不在墙体/其他残骸内。
func _standable(point: Vector2, body: Node2D) -> bool:
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 6.0
	query.shape = circle
	query.transform = Transform2D(0.0, point)
	query.collision_mask = 1
	if body is CollisionObject2D:
		query.exclude = [(body as CollisionObject2D).get_rid(), get_rid()]
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()

## 受击闪白；燃烧动画按固定帧率重画，不逐帧重绘。
func _process(delta: float) -> void:
	if _blink_left > 0.0:
		_blink_left -= delta
		if _sprite != null and not is_dead:
			_sprite.modulate = tint.lerp(Color(2.0, 2.0, 2.0, tint.a), clampf(_blink_left / 0.1, 0.0, 1.0))
	if burning:
		_burn_time += delta
		var tick: int = int(_burn_time * BURN_FPS)
		if tick != _burn_tick:
			_burn_tick = tick
			queue_redraw()
			if _smoke != null:
				_smoke.queue_redraw()

## 当前朝向下的火点；贴图镜像时火点同步镜像。
func _burn_points() -> Array[Vector2]:
	var result: Array[Vector2] = []
	var mirror: float = -1.0 if visual_scale.x < 0.0 else 1.0
	for value: Variant in BURN_POINTS.get(kind, []):
		result.append((value as Vector2) * Vector2(mirror, 1.0))
	return result

## 车体破口上的火舌：逐行收窄并左右摆动，外焰包内芯，顶端飘出火星。
func _draw_flames() -> void:
	var points: Array[Vector2] = _burn_points()
	for index: int in range(points.size()):
		var anchor: Vector2 = points[index]
		var height: int = 7 + (_burn_tick + index * 3) % 4
		var phase: float = float(_burn_tick) * 0.9 + float(index) * 2.0
		for row: int in range(height):
			var rise: float = float(row) / float(height)
			var half: float = roundf((2.8 * (1.0 - rise * rise) + 0.25) * 2.0) * 0.5
			var x: float = anchor.x + roundf(sin(rise * 3.0 + phase) * rise * 3.0) * 0.5
			var y: float = anchor.y - float(row)
			draw_rect(Rect2(x - half, y, half * 2.0, 1.0), FLAME_OUTER)
			if rise < 0.72:
				draw_rect(Rect2(x - half * 0.5, y, half, 1.0), FLAME_CORE)
			if rise < 0.3:
				draw_rect(Rect2(x - half * 0.2, y, half * 0.4, 1.0), FLAME_HOT)
		var spark: float = float((_burn_tick + index * 5) % 12)
		draw_rect(Rect2(anchor + Vector2(sin(phase) * 2.0, -float(height) - spark), Vector2.ONE * 0.5), Color(1.0, 0.63, 0.22, 1.0 - spark / 12.0))

## 每个火点一条烟柱：烟团从破口升起，变大、变淡并随风偏移，坐标取整保持像素感。
func _draw_smoke() -> void:
	var clock: float = float(_burn_tick) / BURN_FPS
	var points: Array[Vector2] = _burn_points()
	for index: int in range(points.size()):
		for puff: int in range(SMOKE_PUFFS):
			var life: float = fposmod(clock * 0.3 + float(puff) / float(SMOKE_PUFFS) + float(index) * 0.37, 1.0)
			var sway: float = sin(life * 6.0 + float(index) * 2.1 + float(puff)) * (1.0 + life * 5.0)
			var center: Vector2 = (points[index] + Vector2(sway + life * 9.0, -6.0 - life * SMOKE_HEIGHT)).round()
			var radius: float = roundf(2.0 + life * 6.0)
			var narrow: float = roundf(radius * 0.6)
			var color: Color = SMOKE_DARK.lerp(SMOKE_PALE, life)
			color.a = 0.82 * (1.0 - life * life)
			_smoke.draw_rect(Rect2(center - Vector2(radius, narrow), Vector2(radius, narrow) * 2.0), color)
			_smoke.draw_rect(Rect2(center - Vector2(narrow, radius), Vector2(narrow, radius) * 2.0), color)

## 燃烧画在贴图之上；受损后在上方画中立灰色耐久条（与敌方红条区分）。
func _draw() -> void:
	if burning and not is_dead:
		_draw_flames()
	if is_dead or current_hp >= max_hp:
		return
	var width: float = minf(footprint.x, 40.0)
	var origin: Vector2 = Vector2(-width * 0.5, -footprint.y * 0.5 - 6.0)
	draw_rect(Rect2(origin, Vector2(width, 2)), Color(0.1, 0.1, 0.1, 0.7))
	draw_rect(Rect2(origin, Vector2(width * current_hp / max_hp, 2)), Color(0.78, 0.76, 0.7, 0.95))
