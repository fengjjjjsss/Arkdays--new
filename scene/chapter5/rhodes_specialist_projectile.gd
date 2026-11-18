## ===== 罗德岛特种兵弹体：冲击炮与远程钩索 =====
extends "res://scene/chapter4/chapter4_projectile.gd"

const PUSH_DURATION: float = 0.26
const PULL_DURATION: float = 0.36
const IMPACT_RADIUS: float = 10.0 ## 命中单位附近的微小范围，用真实身体中心判定。
const BURST_SCRIPT: Script = preload("res://scene/effects/w_box_burst_fx.gd")
const ROPE_SCRIPT: Script = preload("res://scene/chapter5/rhodes_grapple_rope.gd")
const PULSE_COLOR: Color = Color("#ffad58")
var is_hook: bool = false
var displacement_distance: float = 0.0 ## 推击总位移，或拉到发射者前的保留间距。
var _rope: Node2D = null ## 反射时断开枪口牵引，钩头改为独立弹体。
var _latched: WeakRef = null ## 命中后只保留连线直到收索结束。
var _latch_offset: Vector2 = Vector2.ZERO ## 钩头留在命中的身体边缘。


## 墙与单位一律走共享扫掠，同一物理帧按首个交点结算。
func _ready() -> void:
	size_multiplier = 1.0
	hit_radius = 3.0 if is_hook else 6.0
	super._ready()
	collision_mask = 0


## 钩索表现独立于飞行实体，弹体被墙体拦截或释放目标后仍可收回。
func start_at(origin: Vector2) -> void:
	global_position = origin
	var source: Node2D = _source()
	if is_hook and source != null:
		_rope = ROPE_SCRIPT.new() as Node2D
		_rope.call("setup", self, source, origin)
		get_parent().add_child(_rope)


## 防反脱开绳索，保留实体弹的反弹与后续回弹。
func reflect_setup(reflector: Player, damage_value: float, chain: bool) -> void:
	super.reflect_setup(reflector, damage_value, chain)
	if is_instance_valid(_rope):
		_rope.call("retract")
	_rope = null


## 钩索取消后立即收起；命中后的连线仅表现收索。
func _physics_process(delta: float) -> void:
	if _latched != null:
		var target: Node2D = _latched.get_ref() as Node2D
		_life -= delta
		if _source() == null or target == null or target.is_queued_for_deletion() or _life <= 0.0:
			queue_free()
			return
		global_position = _body_point(target) + _latch_offset
		return
	if is_hook and not reflected and _source() == null:
		queue_free()
		return
	super._physics_process(delta)


## 取仍可牵引的施术者，发射后死亡的冲击弹仍可飞行。
func _source() -> Node2D:
	var source: Enemy = shooter_ref.get_ref() as Enemy if shooter_ref != null else null
	return source if is_instance_valid(source) and not source.is_dead and not source.is_queued_for_deletion() else null


## 伤害沿用敌方实体弹与反弹规则，成功命中后才施加位移。
func _on_body_entered(body: Node2D) -> void:
	if _has_hit or not _eligible(body):
		return
	if reflected:
		super._on_body_entered(body)
		return
	var amount: float = _enemy_damage_at_hit()
	if _try_hannya_reflection(body, amount):
		return
	_has_hit = true
	var source: Node2D = _source()
	var center: Vector2 = _body_point(body)
	var victims: Array[Node2D] = _impact_targets(body, center)
	if not is_hook:
		_spawn_smoke(center)
	for victim: Node2D in victims:
		if not _eligible(victim) or victim.is_queued_for_deletion():
			continue
		var contact: Vector2 = global_position - _body_point(victim)
		if not _hit_target(victim, source, amount):
			continue
		var displaced: bool = _displace(victim as CharacterBody2D, source)
		if is_hook and displaced and _latched == null:
			_latched = weakref(victim)
			_latch_offset = contact.limit_length(6.0)
	if _latched != null:
		_life = PULL_DURATION
		remove_from_group(&"enemy_bullet")
	else:
		queue_free()


## 命中的碰撞体中心也用作邻近目标筛选与钩头锚点。
func _body_point(body: Node2D) -> Vector2:
	var collider: CollisionShape2D = body.get_node_or_null("CollisionShape2D") as CollisionShape2D
	return collider.global_position if collider != null else body.global_position


## 在施加位移前冻结本次命中名单，紧邻首个目标且同侧无遮挡的单位各结算一次。
func _impact_targets(primary: Node2D, center: Vector2) -> Array[Node2D]:
	var victims: Array[Node2D] = [primary]
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	for entry: Dictionary in _candidates_near(center, center, IMPACT_RADIUS):
		var raw: Variant = entry["node"]
		if not is_instance_valid(raw) or raw == primary or not _eligible(raw):
			continue
		var body: Node2D = raw as Node2D
		var point: Vector2 = _body_point(body)
		if center.distance_squared_to(point) > IMPACT_RADIUS * IMPACT_RADIUS:
			continue
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(center, point, 1)
		query.hit_from_inside = true
		if space.intersect_ray(query).is_empty():
			victims.append(body)
	return victims


## 用 W 小丑盒子的白烟层显示短促小烟团。
func _spawn_smoke(point: Vector2) -> void:
	var burst: Node2D = BURST_SCRIPT.new() as Node2D
	burst.set("small_smoke", true)
	get_parent().add_child(burst)
	burst.global_position = point


## 命中保护与减伤照常生效，存活且吃到攻击的单位才参与推拉。
func _hit_target(body: Node2D, source: Node2D, amount: float) -> bool:
	var landed: bool = true
	if body is Player:
		var player: Player = body as Player
		var already_protected: bool = player.is_invincible
		player.receive_attack(amount, &"projectile", source)
		landed = not already_protected and player.is_invincible and player.current_hp > 0.0
	elif body.has_method(&"take_unit_damage"):
		body.call(&"take_unit_damage", amount, &"projectile", attacker_team)
		landed = body.get("is_dead") != true
	else:
		landed = false
	return landed


## 找到对应侧的安全下台点，再按剩余距离移动；钩索停在施术者前方。
func _displace(body: CharacterBody2D, source: Node2D) -> bool:
	if body == null or not is_instance_valid(body) or body.is_queued_for_deletion() or (is_hook and source == null):
		return false
	var start: Vector2 = body.global_position
	var travel: Vector2 = start.direction_to(source.global_position) if is_hook else direction
	var destination: Vector2 = source.global_position - travel * displacement_distance if is_hook else start + travel * displacement_distance
	if (destination - start).dot(travel) <= 0.0:
		return false
	var platform: TacticalPlatform = null
	if body is SquadActor:
		platform = (body as SquadActor).platform
	elif body is Enemy and (body as Enemy).on_platform:
		var platform_ref: WeakRef = body.get_meta(&"tactical_platform", null) as WeakRef
		platform = platform_ref.get_ref() as TacticalPlatform if platform_ref != null else null
	if is_instance_valid(platform) and not platform.force_dismount(body, travel):
		return false
	var offset: Vector2 = destination - body.global_position
	var remaining: float = maxf(0.0, offset.dot(travel))
	var motion: Vector2 = offset if is_hook and remaining > 0.0 else travel * remaining
	if body is Player:
		(body as Player).receive_forced_displacement(motion, PULL_DURATION if is_hook else PUSH_DURATION, not is_hook)
	elif body is Enemy:
		(body as Enemy).apply_knockback(motion.normalized(), motion.length())
	return true


## 普通钩头随绳索一起画；被反射后只保留独立飞行的钩头。
func _draw() -> void:
	if is_hook:
		if not is_instance_valid(_rope):
			ROPE_SCRIPT.draw_hook(self, global_position, direction)
		return
	draw_set_transform(Vector2.ZERO, direction.angle())
	for trail: int in range(3):
		draw_arc(Vector2(-3.0 - trail * 3.0, 0.0), hit_radius, -0.9, 0.9, 12, Color(PULSE_COLOR, 1.0 - trail * 0.3), 1.5)
