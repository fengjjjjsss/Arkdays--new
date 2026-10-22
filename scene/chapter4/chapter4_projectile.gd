## ===== Chapter-four artwork projectiles; retain Kingslayer reflection interfaces =====
extends RangedBullet

var boss_controller_ref: WeakRef = null ## 光环在命中时读取，Boss死亡即时失效。
var shooter_ref: WeakRef = null ## 保留支援子弹对Boss反伤的真实来源。
var attacker_team: String = "enemy" ## Released shots retain faction after the shooter dies.
var size_multiplier: float = 0.5 ## Hostile bullets use half the previous visual and collision size.
var art_scale: float = 2.0 ## Visible projectile size and swept damage footprint.
var artwork: Texture2D = null ## Native pixel texture; null retains chapter-three Weilong visual.
var _impact_shown: bool = false ## 术士法术命中特效只播一次。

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
	var excluded: Array[RID] = []
	for group: StringName in [&"player", &"chapter4_support", &"enemy"]:
		for candidate: Node in get_tree().get_nodes_in_group(group):
			if candidate is CollisionObject2D and (not _eligible(candidate) or candidate.has_meta(&"damage_volume_center")):
				excluded.append((candidate as CollisionObject2D).get_rid())
	query.exclude = excluded
	var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
	var segment: Vector2 = query.to - query.from
	var best_fraction: float = 1.0
	var victim: Node2D = null
	if not hit.is_empty():
		best_fraction = query.from.distance_to(hit.position) / maxf(segment.length(), 0.0001)
		var body: Node2D = hit.get("collider") as Node2D
		if _eligible(body):
			victim = body
	for group: StringName in [&"player", &"chapter4_support", &"enemy"]:
		for candidate: Node in get_tree().get_nodes_in_group(group):
			if not _eligible(candidate):
				continue
			var actor: Node2D = candidate as Node2D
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
	elif body is Player:
		super._on_body_entered(body)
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
