## ===== Chapter-four artwork projectiles; retain Kingslayer reflection interfaces =====
extends RangedBullet

var boss_controller_ref: WeakRef = null ## 光环在命中时读取，Boss死亡即时失效。
var shooter_ref: WeakRef = null ## 保留支援子弹对Boss反伤的真实来源。
var attacker_team: String = "enemy" ## Released shots retain faction after the shooter dies.
var size_multiplier: float = 0.5 ## Hostile bullets use half the previous visual and collision size.
var art_scale: float = 2.0 ## Visible projectile size and swept damage footprint.
var artwork: Texture2D = null ## Native pixel texture; null retains chapter-three Weilong visual.
var _impact_shown: bool = false ## 术士法术命中特效只播一次。
const HEAVY_ART_SCALE: float = 4.0 ## 载具与堡垒机炮弹的美术倍率：比步枪弹大一倍，远处也看得清。
const HEAVY_HIT_RADIUS: float = 6.0 ## 载具与堡垒机炮弹的判定半径，与放大后的弹体对齐。
const HIT_GROUPS: Array[StringName] = [&"player", &"chapter4_support", &"enemy"] ## 可被弹体命中的单位组，顺序即同距离时的判定先后。
const MAX_RAY_PASSES: int = 12 ## 射线逐个跳过不该挡弹的身体；超过次数退回整表排除。
const BUCKET_SIZE: float = 32.0 ## 候选单位空间分桶边长（世界像素）。
const BUCKET_SLACK: float = 24.0 ## 分桶后同帧单位仍会移动、突进或被击退，按此余量多覆盖几格。
## 同一物理帧所有弹体共用的候选单位表：{frame, counts, units: [{node, reach}]}；组人数变化即重建。
static var _candidate_cache: Dictionary = {}

## Construct the collision body required by the shared bullet implementation.
func _init() -> void:
	collision_layer = 0
	collision_mask = PLAYER_MASK
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var collider: CollisionShape2D = CollisionShape2D.new()
	collider.name = "CollisionShape2D"
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = hit_radius
	collider.shape = circle
	add_child(collider)

## Orient source artwork along flight; spell stars retain their natural orientation.
func _draw() -> void:
	if artwork == null:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * 1.5 * size_multiplier)
		super._draw()
		return
	var angle: float = 0.0 if damage_kind == &"spell" else direction.angle()
	draw_set_transform(Vector2.ZERO, angle, Vector2.ONE * art_scale * size_multiplier)
	draw_texture(artwork, (-artwork.get_size() * 0.5).round())

## Sweep the flight segment so thin bodies cannot be skipped at speed; allies are transparent.
func _physics_process(delta: float) -> void:
	if _has_hit:
		return
	_ensure_flight_baseline()
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, global_position + direction * speed * delta, 1 | 2 | 4)
	query.hit_from_inside = true ## Muzzles embedded in wall tiles cannot fire through them.
	var hit: Dictionary = _cast_flight_ray(query)
	var segment: Vector2 = query.to - query.from
	var best_fraction: float = 1.0
	var victim: Node2D = null
	if not hit.is_empty():
		best_fraction = query.from.distance_to(hit.position) / maxf(segment.length(), 0.0001)
		var body: Node2D = hit.get("collider") as Node2D
		if _eligible(body):
			victim = body
	## 先按缓存的身体外接半径粗筛离本帧航段太远的单位，再做原有的精确扫掠。
	var pad: float = hit_radius * size_multiplier + 1.0
	for entry: Dictionary in _candidates_near(query.from, query.to, pad):
		var raw_actor: Variant = entry["node"]
		if not is_instance_valid(raw_actor):
			continue
		var actor: Node2D = raw_actor as Node2D
		var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(actor.global_position, query.from, query.to)
		if nearest.distance_to(actor.global_position) > float(entry["reach"]) + pad:
			continue
		if not _eligible(actor):
			continue
		if actor.has_meta(&"damage_volume_center"):
			var fitted_fraction: float = float(actor.call("damage_segment_fraction", query.from, query.to, hit_radius * size_multiplier))
			if fitted_fraction <= best_fraction:
				best_fraction = fitted_fraction
				victim = actor
			continue
		var collider: CollisionShape2D = actor.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if collider == null or collider.disabled:
			continue
		var radius: float = 6.0
		if collider.shape is CircleShape2D:
			radius = (collider.shape as CircleShape2D).radius * maxf(absf(collider.global_scale.x), absf(collider.global_scale.y))
		var offset: Vector2 = query.from - collider.global_position
		var combined: float = radius + hit_radius * size_multiplier
		var a: float = segment.length_squared()
		var b: float = offset.dot(segment)
		var c: float = offset.length_squared() - combined * combined
		var discriminant: float = b * b - a * c
		if a <= 0.0001 or discriminant < 0.0:
			continue
		var fraction: float = 0.0 if c <= 0.0 else (-b - sqrt(discriminant)) / a
		if fraction >= 0.0 and fraction <= best_fraction:
			best_fraction = fraction
			victim = actor
	if victim != null:
		global_position = query.from + segment * best_fraction
		_on_body_entered(victim)
		return
	if not hit.is_empty():
		var blocker: Object = hit.get("collider") as Object
		if blocker != null and blocker.has_method(&"receive_wreck_damage"):
			blocker.call(&"receive_wreck_damage", _enemy_damage_at_hit(), damage_kind, attacker_team) ## 第五层残骸：双方实体弹同规则受阻并扣耐久。
		_show_impact(Vector2(hit.position))
		queue_free()
		return
	super._physics_process(delta)
	queue_redraw()

## 墙体与可命中身体的最近交点；不该挡弹的单位身体（不可命中、或改用拟合受击体积）逐个排除后重投，
## 结果与预先整表排除相同，但只为真正挡在航段上的身体付出代价。
func _cast_flight_ray(query: PhysicsRayQueryParameters2D) -> Dictionary:
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var excluded: Array[RID] = []
	for pass_index: int in range(MAX_RAY_PASSES):
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty() or not _ray_skips(hit.get("collider") as Object):
			return hit
		excluded.append((hit.get("collider") as CollisionObject2D).get_rid())
		query.exclude = excluded
	query.exclude = _full_exclusion()
	return space.intersect_ray(query)

## 射线是否应穿过该身体：与原整表排除同一条件。
func _ray_skips(body: Object) -> bool:
	if not body is CollisionObject2D:
		return false
	var node: Node = body as Node
	var grouped: bool = false
	for group: StringName in HIT_GROUPS:
		if node.is_in_group(group):
			grouped = true
			break
	return grouped and (not _eligible(node) or node.has_meta(&"damage_volume_center"))

## 兜底：一次排除所有不该挡弹的单位身体（原实现）。
func _full_exclusion() -> Array[RID]:
	var excluded: Array[RID] = []
	for group: StringName in HIT_GROUPS:
		for candidate: Node in get_tree().get_nodes_in_group(group):
			if candidate is CollisionObject2D and (not _eligible(candidate) or candidate.has_meta(&"damage_volume_center")):
				excluded.append((candidate as CollisionObject2D).get_rid())
	return excluded

## 本物理帧共用的候选单位；帧号或任一组人数变化时重建，位置与可命中状态仍逐弹实时读取。
func _frame_candidates() -> Array:
	var tree: SceneTree = get_tree()
	var counts: Array[int] = []
	for group: StringName in HIT_GROUPS:
		counts.append(tree.get_node_count_in_group(group))
	var frame: int = Engine.get_physics_frames()
	if int(_candidate_cache.get("frame", -1)) == frame and _candidate_cache.get("counts", []) == counts:
		return _candidate_cache["units"] as Array
	var units: Array = []
	for group: StringName in HIT_GROUPS:
		for candidate: Node in tree.get_nodes_in_group(group):
			if candidate is Node2D:
				units.append({"node": candidate, "reach": _body_reach(candidate as Node2D)})
	## 每名单位按 原点±(外接半径+余量) 登记进覆盖到的空间桶，桶里存它在 units 中的序号。
	var buckets: Dictionary = {}
	for index: int in range(units.size()):
		var actor: Node2D = units[index]["node"] as Node2D
		var span: float = float(units[index]["reach"]) + BUCKET_SLACK
		var low: Vector2i = Vector2i(((actor.global_position - Vector2(span, span)) / BUCKET_SIZE).floor())
		var high: Vector2i = Vector2i(((actor.global_position + Vector2(span, span)) / BUCKET_SIZE).floor())
		for x: int in range(low.x, high.x + 1):
			for y: int in range(low.y, high.y + 1):
				var cell: Vector2i = Vector2i(x, y)
				if not buckets.has(cell):
					buckets[cell] = []
				(buckets[cell] as Array).append(index)
	_candidate_cache = {"frame": frame, "counts": counts, "units": units, "buckets": buckets}
	return units

## 本帧航段附近的候选：只取航段外包框（再外扩 pad）覆盖到的桶，按原组顺序返回，同距离时判定先后不变。
func _candidates_near(from: Vector2, to: Vector2, pad: float) -> Array:
	var units: Array = _frame_candidates()
	var buckets: Dictionary = _candidate_cache["buckets"] as Dictionary
	var low: Vector2i = Vector2i(((Vector2(minf(from.x, to.x), minf(from.y, to.y)) - Vector2(pad, pad)) / BUCKET_SIZE).floor())
	var high: Vector2i = Vector2i(((Vector2(maxf(from.x, to.x), maxf(from.y, to.y)) + Vector2(pad, pad)) / BUCKET_SIZE).floor())
	var picked: Dictionary = {}
	for x: int in range(low.x, high.x + 1):
		for y: int in range(low.y, high.y + 1):
			for index: Variant in buckets.get(Vector2i(x, y), []) as Array:
				picked[index] = true
	var order: Array = picked.keys()
	order.sort()
	var result: Array = []
	for index: Variant in order:
		result.append(units[int(index)])
	return result

## 单位原点到其受击形状最远点的保守距离，用于粗筛；拟合受击体积另计左右镜像。
static func _body_reach(actor: Node2D) -> float:
	var shape_node: CollisionShape2D = null
	var mirror: float = 0.0
	if actor.has_meta(&"damage_volume_center"):
		var area: Node = actor.get("touch_damage_area") as Node
		shape_node = area.get_node_or_null("CollisionShape2D") as CollisionShape2D if area != null else null
		mirror = absf((actor.get_meta(&"damage_volume_center") as Vector2).x) * 2.0
	else:
		shape_node = actor.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if shape_node == null or shape_node.shape == null:
		return 64.0
	var scale_factor: float = maxf(absf(shape_node.global_scale.x), absf(shape_node.global_scale.y))
	var extent: float = shape_node.shape.get_rect().size.length() * 0.5 * scale_factor
	return shape_node.global_position.distance_to(actor.global_position) + mirror + maxf(extent, 6.0) + 2.0

## C048：第四章弹按显式发射阵营判定敌对；友方援军弹与反射弹不减速。
func _is_hostile_flight() -> bool:
	return not reflected and attacker_team == "enemy"

## Faction filtering covers players, supports, corpses and reflected bullets.
func _eligible(body: Node) -> bool:
	if not is_instance_valid(body):
		return false
	if body.has_method("receive_boss_damage"):
		return not body.is_dead and (reflected or attacker_team != "enemy")
	if body.has_method("take_unit_damage"):
		return not body.is_dead and body.get("team") != ("support" if reflected else attacker_team)
	if body is Player:
		return not reflected and attacker_team == "enemy" and body.current_hp > 0.0 and body.get("is_downed") != true
	return body is Enemy and not body.is_dead and (reflected or attacker_team != "enemy")

## 命中时读取光环，来源已释放时按弹体所在房间查询；反射弹不吃敌方强化。
func _enemy_damage_at_hit() -> float:
	if reflected or attacker_team != "enemy" or damage <= 0.0:
		return damage
	var battle: Node = boss_controller_ref.get_ref() as Node if boss_controller_ref != null else null
	var legacy: float = float(battle.call("boss_damage_bonus", null)) if is_instance_valid(battle) else 0.0
	var shooter: Node = shooter_ref.get_ref() as Node if shooter_ref != null else null
	return damage + legacy + preload("res://scene/chapter5/chapter5_boss_auras.gd").damage_bonus(shooter if is_instance_valid(shooter) else self, damage_kind)

## Shared reflection keeps its kill attribution; support damage uses the unit health API.
func _on_body_entered(body: Node2D) -> void:
	if _has_hit or not _eligible(body):
		return
	if body.has_meta(&"damage_volume_center") and is_inf(float(body.call("damage_segment_fraction", global_position, global_position, hit_radius * size_multiplier + 0.0001))):
		return ## Reflected body signals must not turn the navigation feet into a second hurtbox.
	damage = _enemy_damage_at_hit()
	if body is Player:
		## 共享弹体只判定一次般若之角；反弹成功时不播放受击特效。
		super._on_body_entered(body)
		if not reflected:
			_show_impact(global_position)
		return
	_show_impact(global_position)
	if reflected:
		super._on_body_entered(body)
	elif body.has_method("receive_boss_damage") and attacker_team != "enemy":
		_has_hit = true
		body.call("receive_boss_damage", damage, shooter_ref.get_ref() as Node if shooter_ref != null else null, damage_kind, false, 1.0)
		queue_free()
	elif body.has_method("take_unit_damage"):
		_has_hit = true
		body.take_unit_damage(damage, damage_kind, attacker_team)
		queue_free()
	elif body is Enemy:
		_has_hit = true
		body._take_damage(damage, null, damage_kind)
		queue_free()

## Keep the physical area and swept damage radius aligned with the smaller artwork.
func _ready() -> void:
	super._ready()
	var collider: CollisionShape2D = get_node("CollisionShape2D") as CollisionShape2D
	var circle: CircleShape2D = collider.shape as CircleShape2D
	circle.radius = hit_radius * size_multiplier

## 源石法术命中：在实际命中点播放程序化像素星芒与碎晶，朝来袭反方向迸散。
## 只是画面，不影响命中、反射与伤害结算；非法术弹体保持原样。
func _show_impact(point: Vector2) -> void:
	if _impact_shown or damage_kind != &"spell" or not is_inside_tree():
		return
	_impact_shown = true
	PixelFx.originium_burst(get_parent(), point, direction)
