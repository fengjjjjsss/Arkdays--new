## ===== 陈斩杀刀线与星熊反伤闪光：来源拥有的纯视觉 =====
extends Node2D
var source_ref: WeakRef = null ## 施放者死亡立即取消，受击位置不保留目标引用。
var kind: StringName = &"execution" ## 斩杀刀线或荆棘反伤。
const CHEN_FRAMES: SpriteFrames = preload("res://resources/animation/floor4/boss_chen_frames.tres")
var _ghost_scale: Vector2 = Vector2.ONE * (23.4 * 1.25 / 117.0) ## 预览默认值，实战捕获实际陈精灵缩放。
var _ghost_offset: Vector2 = Vector2(0, -58)
var _ghost_position: Vector2 = Vector2.ZERO
var target_facings: Array[Vector2] = [] ## 命中瞬间目标朝向，决定背后位置。
var endpoints: Array[Vector2] = [] ## 技能命中瞬间固定的局部目标位置。
var age: float = 0.0 ## 随房间暂停。
var lifetime: float = 0.32 ## 有限视觉寿命，不结算额外伤害。
var _has_dead: bool = false ## 测试与普通Node2D可用同一预览接口。

## 始终挂在房间，避免继承人物缩放或目标死亡后的释放。
static func spawn(caster: Node2D, effect_kind: StringName, points: Array[Vector2], facings: Array[Vector2] = []) -> Node2D:
	if not is_instance_valid(caster) or caster.get_parent() == null or points.is_empty():
		return null
	var effect: Node2D = (load("res://scene/chapter4/chapter4_skill_flash.gd") as Script).new() as Node2D
	caster.get_parent().add_child(effect)
	effect.call("setup", caster, effect_kind, points, facings)
	return effect

## 锁定施放原点和每个实际受击者，死亡后的刀线仍可完整收尾。
func setup(caster: Node2D, effect_kind: StringName, points: Array[Vector2], facings: Array[Vector2] = []) -> void:
	source_ref = weakref(caster)
	global_position = caster.global_position
	kind = effect_kind
	var source_sprite: AnimatedSprite2D = caster.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if source_sprite != null:
		_ghost_scale = source_sprite.scale
		_ghost_offset = source_sprite.offset
		_ghost_position = source_sprite.position
	lifetime = 0.32 if kind == &"execution" else 0.26
	for index: int in range(points.size()):
		var point: Vector2 = points[index]
		endpoints.append(to_local(point))
		var direction: Vector2 = facings[index] if index < facings.size() else global_position.direction_to(point)
		target_facings.append(direction.normalized() if direction.length_squared() > 0.001 else Vector2.LEFT)
	for property: Dictionary in caster.get_property_list():
		_has_dead = _has_dead or property["name"] == "is_dead"
	add_to_group(&"chapter4_boss_skill_fx")
	z_index = 9
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	queue_redraw()

## 所属来源供房间在阶段转换、死亡或离场时准确取消。
func belongs_to(caster: Node) -> bool:
	return source_ref != null and source_ref.get_ref() == caster

## 真实渲染时间与测试使用相同有限时钟。
func _process(delta: float) -> void:
	step(delta)

## 不追踪已死亡的目标，来源无效或到时只清理自己的节点。
func step(delta: float) -> void:
	var caster: Node = source_ref.get_ref() as Node if source_ref != null else null
	if not is_instance_valid(caster) or caster.is_queued_for_deletion() or not caster.is_inside_tree() or (_has_dead and bool(caster.get("is_dead"))):
		queue_free()
		return
	age += maxf(0.0, delta)
	if age >= lifetime:
		queue_free()
	else:
		queue_redraw()

## 刀尖快速抵达，尾部随后沿线擦除，不用整条瞬闪。
func line_span() -> Vector2:
	return Vector2(clampf((age - 0.09) / maxf(0.01, lifetime - 0.09), 0.0, 1.0), clampf(age / 0.065, 0.0, 1.0))

## 目标背后固定残影位置，来源与目标移动都不影响命中快照。
func afterimage_position(index: int) -> Vector2:
	return endpoints[index] - target_facings[index] * 16.0

## 斩杀只在目标处出小斜蓝痕，反伤为交叉的两道弯曲黑色刀刃。
func _draw() -> void:
	for index: int in range(endpoints.size()):
		var endpoint: Vector2 = endpoints[index] + Vector2(0, -11)
		if kind == &"execution":
			_draw_afterimage(index)
			_draw_cut(endpoint, -PI * 0.25, Color("#2582cc"), Color("#bcecff"), 11.0, 0.0)
		else:
			_draw_cut(endpoint, -PI * 0.23, Color("#080b12"), Color("#4b5365"), 12.0, 0.0)
			_draw_cut(endpoint, PI * 0.27, Color("#10131d"), Color("#596171"), 12.0, 0.025)

## 使用陈真实八帧攻击纹理，双层淡蓝残像在受击者背后短暂掠出。
func _draw_afterimage(index: int) -> void:
	var direction: Vector2 = target_facings[index]
	var suffix: String = "right" if absf(direction.x) > absf(direction.y) and direction.x > 0.0 else "left" if absf(direction.x) > absf(direction.y) else "back" if direction.y < 0.0 else "front"
	var animation: StringName = StringName("attack_" + suffix)
	var frame_index: int = mini(CHEN_FRAMES.get_frame_count(animation) - 1, int(clampf(age / lifetime, 0.0, 1.0) * 8.0))
	var texture: Texture2D = CHEN_FRAMES.get_frame_texture(animation, frame_index)
	var alpha: float = sin(PI * clampf(age / lifetime, 0.0, 1.0)) * 0.68
	var center: Vector2 = afterimage_position(index)
	for layer: int in range(1, -1, -1):
		var trail: Vector2 = -direction * float(layer) * 4.0
		var rect: Rect2 = Rect2(center + trail + _ghost_position + (_ghost_offset - texture.get_size() * 0.5) * _ghost_scale, texture.get_size() * _ghost_scale)
		draw_texture_rect(texture, rect, false, Color(0.48, 0.78, 1.0, alpha * (0.28 if layer == 1 else 1.0)))

## 两端收尖的弧形伤痕逐角展开再擦除，层叠刃缘替代简单交叉直线。
func _draw_cut(center: Vector2, angle: float, tint: Color, rim: Color, length: float, delay: float) -> void:
	var clock: float = maxf(0.0, age - delay)
	var head: float = clampf(clock / 0.06, 0.0, 1.0)
	var tail: float = clampf((clock - 0.10) / maxf(0.01, lifetime - delay - 0.10), 0.0, 1.0)
	if head - tail <= 0.001:
		return
	var edge: PackedVector2Array = PackedVector2Array()
	var inner: PackedVector2Array = PackedVector2Array()
	for index: int in range(13):
		var along: float = lerpf(tail, head, float(index) / 12.0)
		var taper: float = sin(along * PI)
		var point: Vector2 = Vector2(lerpf(-length, length, along), -taper * 3.0)
		edge.append(center + point.rotated(angle))
		inner.append(center + (point + Vector2(0, taper * 3.0)).rotated(angle))
	var blade: PackedVector2Array = edge.duplicate()
	for index: int in range(inner.size() - 1, -1, -1):
		blade.append(inner[index])
	if Geometry2D.triangulate_polygon(blade).size() >= 3:
		draw_colored_polygon(blade, tint)
	draw_polyline(edge, rim, 1.0, false)
