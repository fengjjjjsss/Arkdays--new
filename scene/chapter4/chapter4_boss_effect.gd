## ===== Source-owned chapter-four dragon and spinning shield =====
extends Node2D

@export var lifetime: float = 10.0 ## 技能效果存在时间。
@export var hit_damage: float = 3.0 ## 每次接触的基础伤害。
@export var hit_radius: float = 16.0 ## Actual circular footprint, not the whole central field.
@export var hit_cooldown: float = 0.8 ## Each target has an independent contact interval.
@export var dragon_speed: float = 100.0 ## Cardinal head speed; the body follows its actual trail.
@export var orbit_radius: float = 60.0 ## Shield distance from its live caster.
@export var orbit_speed: float = 3.0 ## Negative angles rotate counterclockwise on screen.
@export var shield_spin: float = 54.0 ## Frames per second; authored angles already rotate the shield.

const SHIELD_FRAMES: SpriteFrames = preload("res://resources/animation/floor4/spinning_shield.tres")
const SWORD_FRAMES: SpriteFrames = preload("res://resources/animation/floor4/sword_energy.tres")

const SWORD_LENGTH: float = 165.0 ## 在132px基础上再放大25%。
const SWORD_HEIGHT: float = 40.0 ## 高度同比例扩大，不修改伤害圆。
const DRAGON_MARGIN: float = SWORD_HEIGHT * 0.5 + 1.0 ## 仅头部半宽约束房间边缘。
const DRAGON_CENTER_ALPHA: float = 0.7 ## 中心亮芯的不透明度。
const DRAGON_EDGE_ALPHA: float = 0.25 ## 两侧边缘的不透明度。

const OPEN_FIELD: Rect2 = Rect2(432, 208, 288, 384)
var source_ref: WeakRef = null ## No retained caster after death or room cleanup.
var controller_ref: WeakRef = null ## Damage bonuses are queried at each actual hit.
var kind: String = "dragon" ## User-authored blue sword energy or dark triangular shield.
var age: float = 0.0 ## Simulation time also drives deterministic cooldowns.
var active: bool = false ## Death cancellation is immediate, before any query.
var _friendly: bool = false ## 妙妙枪版本只命中敌人。
var _launch_direction: Vector2 = Vector2.ZERO ## 妙妙枪由实际开火方向启动。
var _orbit_angle: float = 0.0 ## Initial throw direction is away from the room center.
var _heading: Vector2 = Vector2.DOWN ## 四向蛇头朝向。
var _trail: Array[Vector2] = [] ## 从头至尾的真实世界轨迹，转角不瞬移。
var _roam_bounds: Rect2 = Rect2(0, 0, 1152, 800) ## 默认指挥厅全图，优先读取真实房间尺寸。
var _straight_distance: float = 0.0 ## 无墙长直线也会尝试转弯。
var _turn_side: float = 1.0 ## 无目标时交替选择左右支路。
var _dragon_mesh: Node2D = null ## 单独绘制到合成组，避免过弯网格重复叠加透明度。
var _hit_times: Dictionary = {} ## Target instance ID to earliest next hit time.

## 妙妙枪保留剑气游走和盾牌环绕，沿开火方向初始化。
func configure_friendly(source: Node, effect_kind: String, direction: Vector2, damage_bonus: float) -> void:
	_friendly = true
	_launch_direction = direction
	source_ref = weakref(source) if is_instance_valid(source) else null
	kind = effect_kind
	if kind == "shield":
		hit_damage = Chapter4BossRules.SHIELD_DAMAGE
	hit_damage += damage_bonus

## 妙妙枪的弹体在进入地图后才能查询墙面和路径。
func _ready() -> void:
	if _friendly and _source_alive():
		setup(null, source_ref.get_ref(), kind)

## Register only after attaching to the room; configure both visuals and trajectory.
func setup(controller: Node, source: Node, effect_kind: String) -> void:
	controller_ref = weakref(controller) if is_instance_valid(controller) else null
	source_ref = weakref(source)
	kind = effect_kind
	age = 0.0
	_hit_times.clear()
	active = kind in ["dragon", "shield"] and _source_alive()
	if not _friendly:
		add_to_group("chapter4_boss_effect")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 6
	var caster: Node2D = source as Node2D
	if caster != null:
		global_position = caster.global_position
		_orbit_angle = _launch_direction.angle() if _friendly else (caster.global_position - OPEN_FIELD.get_center()).angle()
	if kind == "dragon":
		_setup_dragon(caster)
		_create_dragon_composite()
	queue_redraw()

## Match controller cleanup without keeping a strong source reference.
func belongs_to(source: Node) -> bool:
	return source_ref != null and source_ref.get_ref() == source

## Automatic gameplay stepping uses the same deterministic implementation as probes.
func _physics_process(delta: float) -> void:
	step(delta)

## Cancel before contact checks, expire on time, and substep fast orbit movement.
func step(delta: float) -> void:
	if not active:
		return
	if not _source_alive():
		_stop()
		return
	var remaining: float = maxf(delta, 0.0)
	if remaining == 0.0:
		_hit_targets()
	while remaining > 0.00001 and active:
		var interval: float = minf(remaining, 1.0 / 60.0)
		remaining -= interval
		age += interval
		if age >= lifetime - 0.00001:
			_stop()
			break
		_move_effect(interval)
		_hit_targets()
	queue_redraw()

## A defeated, downed, queued or released source can never deal one final hit.
func _source_alive() -> bool:
	var source: Node = source_ref.get_ref() as Node if source_ref != null else null
	if not is_instance_valid(source) or source.is_queued_for_deletion():
		return false
	if source.get("is_dead") == true or source.get("is_downed") == true:
		return false
	var hp: Variant = source.get("current_hp")
	return hp == null or float(hp) > 0.0

## Freeze and release all contact state immediately; freeing happens at frame end.
func _stop() -> void:
	active = false
	_hit_times.clear()
	set_physics_process(false)
	queue_free()

## 从陈身前斩出；剑尾位于本体前缘，剑尖按墙体距离缩短初始长度。
func _setup_dragon(caster: Node2D) -> void:
	var facing_value: Variant = caster.get("facing") if caster != null and not _friendly else null
	var facing: Vector2 = facing_value if facing_value is Vector2 else Vector2.DOWN
	_heading = _cardinal(_launch_direction if _friendly else facing)
	var room: Node = get_parent()
	var size_value: Variant = room.get("map_size") if room != null else null
	if size_value is Vector2i or size_value is Vector2:
		_roam_bounds = Rect2(Vector2.ZERO, Vector2(size_value) * 16.0)
	var origin: Vector2 = caster.global_position if caster != null else global_position
	var tail: Vector2 = origin + _heading * 18.0
	## 只沿出剑方向推进，不把陈或剑气传送到中央。
	var length: float = 0.0
	while length < SWORD_LENGTH:
		var advance: float = minf(4.0, SWORD_LENGTH - length)
		if not _path_clear(tail + _heading * length, _heading, advance):
			break
		length += advance
	global_position = tail + _heading * length
	rotation = 0.0
	_trail.assign([global_position, tail])
	_straight_distance = 0.0

## 任意朝向收敛到四个坐标轴方向，零向量默认向下。
func _cardinal(direction: Vector2) -> Vector2:
	if direction.length_squared() < 0.00001:
		return Vector2.DOWN
	if absf(direction.x) > absf(direction.y):
		return Vector2(signf(direction.x), 0.0)
	return Vector2(0.0, signf(direction.y))

## 蛇头仅走一个坐标轴，尾段沿已走过的路径逐段通过拐角。
func _move_effect(delta: float) -> void:
	if kind == "shield":
		var source: Node2D = source_ref.get_ref() as Node2D
		_orbit_angle -= orbit_speed * delta
		global_position = source.global_position + Vector2.from_angle(_orbit_angle) * orbit_radius * minf(age / 0.25, 1.0)
		rotation = 0.0
		return
	var travel: float = maxf(dragon_speed * delta, 0.0)
	if travel <= 0.00001:
		return
	if not _path_clear(global_position, _heading, travel + 4.0) or _straight_distance >= 128.0:
		_choose_heading(travel + 4.0)
	if not _path_clear(global_position, _heading, travel):
		return
	global_position += _heading * travel
	_straight_distance += travel
	rotation = 0.0
	_record_trail()

## 三条并行射线约束可见头部宽度，地图平台与墙均不可穿过。
func _path_clear(point: Vector2, direction: Vector2, distance: float) -> bool:
	var finish: Vector2 = point + direction * distance
	if not _roam_bounds.grow(-DRAGON_MARGIN).has_point(finish):
		return false
	if not is_inside_tree():
		return true
	var clearance_shape: CircleShape2D = CircleShape2D.new()
	clearance_shape.radius = SWORD_HEIGHT * 0.5
	var clearance_query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	clearance_query.shape = clearance_shape
	clearance_query.transform = Transform2D(0.0, finish)
	clearance_query.collision_mask = 1 | 16
	clearance_query.collide_with_areas = false
	if not get_world_2d().direct_space_state.intersect_shape(clearance_query, 1).is_empty():
		return false
	var normal: Vector2 = direction.orthogonal()
	for side: float in [-SWORD_HEIGHT * 0.45, 0.0, SWORD_HEIGHT * 0.45]:
		var start: Vector2 = point + normal * side
		var ray: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(start, finish + normal * side, 1 | 16)
		ray.hit_from_inside = true
		if not get_world_2d().direct_space_state.intersect_ray(ray).is_empty():
			return false
	return true

## 优先朝最近可攻击者所在支路转弯，无目标时按交替顺序游走全图。
func _choose_heading(clearance: float) -> void:
	var side: Vector2 = _heading.orthogonal() * _turn_side
	var nearest: Node2D = null
	var nearest_distance: float = INF
	for group: String in (["enemy"] if _friendly else ["player", "chapter4_support"]):
		for candidate: Node in get_tree().get_nodes_in_group(group):
			if not candidate is Node2D or not _eligible(candidate):
				continue
			var distance: float = global_position.distance_squared_to((candidate as Node2D).global_position)
			if distance < nearest_distance:
				nearest = candidate as Node2D
				nearest_distance = distance
	if nearest != null and side.dot(nearest.global_position - global_position) < 0.0:
		side = -side
	var choices: Array[Vector2] = [side, -side, _heading, -_heading]
	for choice: Vector2 in choices:
		if _path_clear(global_position, choice, maxf(clearance, 24.0)):
			_heading = choice
			_straight_distance = 0.0
			_turn_side = -_turn_side
			return

## 共线采样合并，拐角保留；最多保留165px身长及最后一小段余量。
func _record_trail() -> void:
	if _trail.size() >= 2:
		var first: Vector2 = _trail[0] - _trail[1]
		var next: Vector2 = global_position - _trail[0]
		if absf(first.cross(next)) < 0.00001 and first.dot(next) >= 0.0:
			_trail[0] = global_position
		else:
			_trail.push_front(global_position)
	else:
		_trail.push_front(global_position)
	var distance: float = 0.0
	for index: int in range(1, _trail.size()):
		distance += _trail[index - 1].distance_to(_trail[index])
		if distance > SWORD_LENGTH + 4.0:
			_trail.resize(index + 1)
			break

## 按头后距离采样真实折线，尾部不足时停在出剑前缘。
func _trail_point(distance: float) -> Vector2:
	if _trail.is_empty():
		return global_position - _heading * distance
	var remaining: float = maxf(distance, 0.0)
	for index: int in range(1, _trail.size()):
		var segment: float = _trail[index - 1].distance_to(_trail[index])
		if remaining <= segment and segment > 0.00001:
			return _trail[index - 1].lerp(_trail[index], remaining / segment)
		remaining -= segment
	return _trail.back()

## 转角法线使用相邻轨迹平均方向，使身体过角而非整条瞬间旋转。
func _spine_vertex(fraction: float, edge: float, shard: float) -> Vector2:
	var distance: float = fraction * SWORD_LENGTH
	var center: Vector2 = _trail_point(distance)
	var tangent: Vector2 = _trail_point(maxf(0.0, distance - 2.0)) - _trail_point(distance + 2.0)
	if tangent.length_squared() < 0.00001:
		tangent = _heading
	var normal: Vector2 = tangent.normalized().orthogonal()
	var wave: float = sin(fraction * TAU * 1.25 - age * 8.0) * 5.0 * fraction + shard
	return to_local(center + normal * (wave + edge * SWORD_HEIGHT * 0.5))

## Query actual collision shapes, then filter allegiance and static wall occlusion.
func _hit_targets() -> void:
	if not active or not _source_alive() or not is_inside_tree():
		return
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = hit_radius
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.transform = Transform2D(0.0, global_position)
	query.collision_mask = 2 | 4
	query.collide_with_areas = false
	var contacts: Array[Dictionary] = get_world_2d().direct_space_state.intersect_shape(query, 256)
	for contact: Dictionary in contacts:
		if not _source_alive():
			_stop()
			return
		var target: Node2D = contact.get("collider") as Node2D
		if not _eligible(target):
			continue
		var id: int = target.get_instance_id()
		if age + 0.00001 < float(_hit_times.get(id, -1.0)) or _wall_blocks(target):
			continue
		_hit_times[id] = age + hit_cooldown
		_damage_target(target)

## Only live player and support bodies participate; enemy groups never do.
func _eligible(target: Node) -> bool:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return false
	if _friendly:
		return target.is_in_group(&"enemy") and target.get("is_dead") != true
	if target.is_in_group("enemy") and not target.is_in_group("chapter4_support"):
		return false
	if not target.is_in_group("player") and not target.is_in_group("chapter4_support"):
		return false
	if target.get("is_dead") == true or target.get("is_downed") == true:
		return false
	var hp: Variant = target.get("current_hp")
	return hp == null or float(hp) > 0.0

## A nearby body across a thin static wall cannot receive contact damage.
func _wall_blocks(target: Node2D) -> bool:
	var ray: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, target.global_position, 1 | 16)
	ray.hit_from_inside = true
	return not get_world_2d().direct_space_state.intersect_ray(ray).is_empty()

## Compare final mitigations, then send raw damage through existing health APIs once.
func _damage_target(target: Node) -> void:
	var controller: Node = controller_ref.get_ref() as Node if controller_ref != null else null
	var source: Node = source_ref.get_ref() as Node
	var amount: float = hit_damage
	if is_instance_valid(controller) and controller.has_method("boss_damage_bonus"):
		amount += float(controller.call("boss_damage_bonus", source))
	var damage_kind: StringName = &"direct"
	if kind == "dragon":
		var defense: float = float(target.call("get_defense")) if target.has_method("get_defense") else 0.0
		var resistance: float = float(target.call("get_magic_resistance")) if target.has_method("get_magic_resistance") else 0.0
		if CombatRules.damage_after_magic_resistance(amount + preload("res://scene/chapter5/chapter5_boss_auras.gd").spell_bonus(source), resistance) > CombatRules.damage_after_defense(amount, defense):
			damage_kind = &"spell"
			amount += preload("res://scene/chapter5/chapter5_boss_auras.gd").spell_bonus(source)
	if _friendly:
		(load("res://scene/combat/w_box_effects.gd") as Script).hit_basic(self, target, source, amount, damage_kind)
	elif target.has_method("take_unit_damage"):
		target.call("take_unit_damage", amount, damage_kind, "enemy")
	elif target.has_method("take_damage"):
		target.call("receive_attack", amount, damage_kind, source) if target.has_method("receive_attack") else target.call("take_damage", amount, damage_kind)

## 将全部剑气分段先合成，再统一限制中心及轮廓不透明度。
func _create_dragon_composite() -> void:
	var group: CanvasGroup = CanvasGroup.new()
	group.name = "DragonComposite"
	group.fit_margin = 2.0
	group.clear_margin = 2.0
	var shader_material: ShaderMaterial = ShaderMaterial.new()
	shader_material.shader = preload("res://scene/effects/shaders/chapter4_dragon_composite.gdshader")
	shader_material.set_shader_parameter("center_alpha", DRAGON_CENTER_ALPHA)
	shader_material.set_shader_parameter("edge_alpha", DRAGON_EDGE_ALPHA)
	group.material = shader_material
	add_child(group)
	_dragon_mesh = Node2D.new()
	_dragon_mesh.name = "DragonMesh"
	group.add_child(_dragon_mesh)
	_dragon_mesh.draw.connect(_draw_dragon_mesh)

## 原生六帧旋盾保持直接绘制；剑气子网格跟随同一模拟时钟重绘。
func _draw() -> void:
	if kind == "dragon":
		if is_instance_valid(_dragon_mesh):
			_dragon_mesh.queue_redraw()
		return
	var index: int = int(age * maxf(shield_spin, 0.0)) % SHIELD_FRAMES.get_frame_count(&"loop")
	draw_texture_rect(SHIELD_FRAMES.get_frame_texture(&"loop", index), Rect2(-22, -22, 44, 44), false)

## 真实素材与透明度夹具共用纹理入口，GPU检查可覆盖整条生产绘制路径。
func _sword_texture() -> Texture2D:
	var index: int = int(age * SWORD_FRAMES.get_animation_speed(&"loop")) % SWORD_FRAMES.get_frame_count(&"loop")
	return SWORD_FRAMES.get_frame_texture(&"loop", index)

## 仅在子网格draw回调内提交三角，CanvasGroup随后合成一次。
func _draw_dragon_mesh() -> void:
	_draw_roaming_sword(_sword_texture())

## 纹理保持原六帧；分段弯曲的长尾波沿移动轴传递，剑尖锁定真实移动方向。
func _draw_roaming_sword(texture: Texture2D) -> void:
	var draw_texture: Texture2D = texture
	var uv_rect: Rect2 = Rect2(0, 0, 1, 1)
	if texture is AtlasTexture:
		var atlas_frame: AtlasTexture = texture as AtlasTexture
		draw_texture = atlas_frame.atlas
		var atlas_size: Vector2 = draw_texture.get_size()
		uv_rect = Rect2(atlas_frame.region.position / atlas_size, atlas_frame.region.size / atlas_size)
	var segments: int = 24
	for index: int in range(segments):
		var a: float = float(index) / float(segments)
		var b: float = float(index + 1) / float(segments)
		## 各段首尾连续，共用顶点位置，避免透明背景下出现明显切线。
		var shard: float = sin(age * 9.0 + float(index) * 2.1) * 1.3 * a if index in [10, 17, 21] else 0.0
		## 两个半宽网格共享70%中心行，外沿25%；源图的透明像素仍透明。
		for half: int in range(2):
			var edge0: float = -1.0 if half == 0 else 0.0
			var edge1: float = 0.0 if half == 0 else 1.0
			var alpha0: float = DRAGON_EDGE_ALPHA if half == 0 else DRAGON_CENTER_ALPHA
			var alpha1: float = DRAGON_CENTER_ALPHA if half == 0 else DRAGON_EDGE_ALPHA
			var vertices: PackedVector2Array = PackedVector2Array([
				_spine_vertex(a, edge0, shard), _spine_vertex(b, edge0, shard),
				_spine_vertex(b, edge1, shard), _spine_vertex(a, edge1, shard)])
			var v0: float = float(half) * 0.5
			var v1: float = float(half + 1) * 0.5
			var uvs: PackedVector2Array = PackedVector2Array([
				uv_rect.position + Vector2(a, v0) * uv_rect.size, uv_rect.position + Vector2(b, v0) * uv_rect.size,
				uv_rect.position + Vector2(b, v1) * uv_rect.size, uv_rect.position + Vector2(a, v1) * uv_rect.size])
			var colors: PackedColorArray = PackedColorArray([
				Color(1, 1, 1, alpha0), Color(1, 1, 1, alpha0),
				Color(1, 1, 1, alpha1), Color(1, 1, 1, alpha1)])
			## 小三角直接绘制，短出剑或紧转角不会触发四边形自交三角化错误。
			for corners: Array in [[0, 1, 2], [0, 2, 3]]:
				var triangle: PackedVector2Array = PackedVector2Array([vertices[corners[0]], vertices[corners[1]], vertices[corners[2]]])
				if absf((triangle[1] - triangle[0]).cross(triangle[2] - triangle[0])) < 0.00001:
					continue
				_dragon_mesh.draw_primitive(triangle, PackedColorArray([colors[corners[0]], colors[corners[1]], colors[corners[2]]]), PackedVector2Array([uvs[corners[0]], uvs[corners[1]], uvs[corners[2]]]), draw_texture)
