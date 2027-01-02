## ===== Enemy-compatible chapter-four infantry, vehicles and temporary support =====
extends Enemy
class_name Chapter4Actor

signal actor_defeated(actor: Enemy)
var team: String = "enemy" ## Support never belongs to the party or enemy groups.
var actor_data: Chapter4ActorConfig = null ## Editable per-kind combat resource.
var formation_unit: Node2D = null ## Weak scene-tree ownership, no room API requirement.
var formation_offset: Vector2 = Vector2.ZERO ## Stable slot measured from unit anchor.
var combat_target: Node2D = null ## Live player or temporary opposing actor.
var _attack_left: float = 0.0 ## Weapon cooldown.
var _scan_left: float = 0.0 ## Bound target scans to five per second.
var _platform_seek_left: float = 0.0 ## Bound route searches to combat scanning frequency.
var _platform_destination: Vector2 = Vector2(INF, INF) ## Cached ground approach, never the elevated body.
var weapon: Node = null ## Animation-gated, finite and independently reloaded weapons.
var _flight: RefCounted = preload("res://resources/enemies/drone/flight_clearance.gd").new() ## Shared flight clearance, independent of ground routing.
const AIR_FACING_DEADZONE: float = 8.0 ## 飞行单位横向分量低于此值不转身（速度px/秒，目标横距px）。
const AIR_FACING_HOLD: float = 0.3 ## 飞行单位转身后保持朝向的秒数；载具素材不对称，频繁翻转观感像瞬移。
var _air_facing_left: float = 0.0 ## 飞行单位转身保持的剩余时间。
var _small_machine: bool = false ## 妖怪和第三层小车启用高亮反馈。
var _blasted: bool = false ## 第五层自爆虫：主动自爆与死亡爆炸只结算一次。
var _clear_check_left: float = 0.0 ## 清障判断节流（秒）。
var _cached_blocker: Node2D = null ## 上次判定的堵路残骸。
var _clear_revision: int = -1 ## 障碍变化立即使清障缓存失效。
var _clear_target_id: int = 0 ## 战斗目标改变时重新选择堵路口。
var _clear_goal: Vector2 = Vector2(INF, INF) ## 缓存对应的实际任务／战斗目标。
var _clear_approach: Vector2 = Vector2(INF, INF) ## 当前侧可达的清障接近点。
var _combat_approach: Vector2 = Vector2(INF, INF) ## 目标中心不可达但可在同侧接敌的合法站位。
var support_hp_bonus: float = 0.0 ## 佣兵/感召II：当前已计入的生命上限加值；变化时按差量调整，保留已损失生命。
var support_speed_bonus: float = 0.0 ## 佣兵/感召II：移速加成比例，在基础速度上读取一次，不逐帧累乘。
var _drew_dynamic: bool = false ## 上一次重画是否画过射击轨迹/炮击预警/引信圈（结束后还要再擦一次）。
var _line_target_id: int = 0 ## 起手视线缓存对应的目标实例。
var _line_ok: bool = false ## 起手视线缓存结果。
var _line_left: float = 0.0 ## 起手视线缓存剩余秒数。
var _line_from: Vector2 = Vector2(INF, INF) ## 缓存时自身位置；移动超过阈值即重测。
var _line_to: Vector2 = Vector2(INF, INF) ## 缓存时目标位置；移动超过阈值即重测。
const LINE_CACHE_SECONDS: float = 0.1 ## 起手视线最长复用时间。
const LINE_CACHE_SLACK: float = 6.0 ## 双方位移不超过此距离（px）才复用视线结果。
const IDLE_POSE_DELAY: float = 0.25 ## 站定这么久才换待机动画，队形微调不闪动作。
const IDLE_MAX_SPEED: float = 4.0 ## 实际位移速度低于此值算站定（被挡住原地蹬腿也算）。
var _still_seconds: float = 0.0 ## 已连续站定的秒数。
const ALLY_RING_COLOR: Color = Color(0.35, 1.0, 0.45, 0.85) ## 第五层我方脚下绿环（与主控蓝环同形同线宽）。
const MELEE_LEASH: float = 128.0 ## 敌方地面近战离开阵位截击的最大距离（以自身槽位为圆心）。
const ROAD_HALF_WIDTH: float = 24.0 ## 路线走廊中线到边缘的距离（三格走廊）。
var _ally_ring: Vector2 = Vector2(INF, INF) ## 绿环中心（本地坐标）；INF=不画。
var _ally_ring_half: Vector2 = Vector2.ZERO ## 绿环椭圆半轴。
var network_steer: bool = false ## 关底路线网络成员：路内直接朝槽位/目标移动、由走廊约束，不逐个跑网格寻路。
var route_engaged: bool = false ## 本帧目标已在射程且视线通畅；路线编队据此停步交战。
var _road_routes: RefCounted = null ## 路线成员的走廊导航；下路追击期间 _ground_routes 暂换成全图导航。
var _steer_stuck: float = 0.0 ## 路内直走几乎没有位移的累计秒数。
var _steer_grid_left: float = 0.0 ## 直走被墙角卡住后改用走廊网格寻路的剩余秒数。
const STEER_STUCK_SECONDS: float = 0.5 ## 路内直走卡住多久后临时改走网格路线。
const STEER_GRID_SECONDS: float = 1.5 ## 临时网格路线持续时间，之后恢复直走。
const STEER_STUCK_DISTANCE: float = 16.0 ## 离目标超过此距离仍不动才算卡住；在槽位附近等队不算。
static var _feet_cache: Dictionary = {} ## "帧资源ID:动画" -> 首帧不透明像素底边（纹理居中坐标，未缩放）。
static var _candidate_frame: int = -1 ## 索敌候选名单所在的物理帧。
static var _hostile_candidates: Array[Node] = [] ## 本帧 enemy 组（友方单位索敌用）。
static var _friendly_candidates: Array[Node] = [] ## 本帧 player + chapter4_support 组（敌方单位索敌用）。

## Construct the exact child names required by Enemy without a parallel scene copy.
func _init() -> void:
	var sprite: AnimatedSprite2D = AnimatedSprite2D.new()
	sprite.name = "AnimatedSprite2D"
	var blink: ShaderMaterial = ShaderMaterial.new()
	blink.shader = preload("res://resources/enemies/common/chapter4_actor.gdshader")
	sprite.material = blink
	add_child(sprite)
	var body_shape: CollisionShape2D = CollisionShape2D.new()
	body_shape.name = "CollisionShape2D"
	body_shape.shape = CircleShape2D.new()
	add_child(body_shape)
	var hit_area: Area2D = Area2D.new()
	hit_area.name = "ToachDamageArea"
	hit_area.collision_layer = 8
	hit_area.collision_mask = 0
	add_child(hit_area)
	var hit_shape: CollisionShape2D = CollisionShape2D.new()
	hit_shape.name = "CollisionShape2D"
	hit_shape.shape = CircleShape2D.new()
	hit_area.add_child(hit_shape)
	collision_layer = 4
	collision_mask = 1 | 16
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

## Configure before entering the tree; air collision and faction are correct from first frame.
func configure(data: Chapter4ActorConfig, faction: String, unit: Node2D, slot: Vector2) -> void:
	## 友军独立复制配置后削减基础生命与输出，避免污染敌军及共享资源。
	if faction != "enemy":
		data = data.duplicate() as Chapter4ActorConfig
		data.support_health_multiplier *= 0.8
		data.attack_damage *= 0.8
		data.shell_damage *= 0.8
	actor_data = data
	config = data
	team = faction
	formation_unit = unit
	formation_offset = slot
	is_air = data.flying
	set_meta(&"chapter4_can_mount", data.can_mount)
	set_meta(&"chapter4_actor", true)
	collision_layer = 4 | (0 if is_air else 256 if team == "enemy" else 128)
	collision_mask = 0 if is_air else 1 | 16 | (128 if team == "enemy" else 256)
	var area: Area2D = get_node("ToachDamageArea") as Area2D
	area.collision_layer = 8 if team == "enemy" else 0
	if team == "enemy" and data.weapon_mode == "contact":
		area.collision_mask = 2 | 128 ## 队员和地面援军。

## Reuse health, shader and damage compatibility; remove inherited hostile registration for support.
func _ready() -> void:
	super._ready()
	if team != "enemy":
		remove_from_group(&"enemy")
		add_to_group(&"chapter4_support")
	else:
		add_to_group(&"chapter4_hostile")
	animated_sprite.scale = Vector2(actor_data.visual_width, 1.0) * actor_data.visual_scale * (actor_data.elite_scale if is_elite else 1.0)
	if team != "enemy":
		## 友方统一生命加值在倍率之后结算，每名入场成员实际多1点生命。
		current_hp = current_hp * actor_data.support_health_multiplier + 1.0
		_refresh_support_bonus()
		var stealth_seconds: float = ReinforcementCatalog.entry_stealth_seconds(_unit_template())
		if stealth_seconds > 0.0:
			apply_stealth(stealth_seconds) ## 奇兵：从实际入场开始计时，排队不消耗
	_small_machine = actor_data.actor_id == "yaoguai" or actor_data.actor_id.begins_with("l3_") and actor_data.actor_id.ends_with("_cart")
	if _small_machine:
		_enable_bright_hit()
	animated_sprite.offset = actor_data.visual_offset
	if is_air:
		animated_sprite.position.y = -7.0
		animated_sprite.z_index = 4
	if team != "enemy":
		animated_sprite.modulate = Color(0.7, 1.0, 0.8)
	if actor_data.actor_id == "helicopter":
		configure_damage_volume(Vector2(52.25, 25.25), Vector2(9.625, -19.625))
	elif actor_data.actor_id == "armored_car":
		configure_damage_volume(Vector2(54.0, 45.0), Vector2(0.0, -22.5))
	if actor_data.weapon_mode == "contact":
		var touch_shape: CollisionShape2D = touch_damage_area.get_node("CollisionShape2D") as CollisionShape2D
		(touch_shape.shape as CircleShape2D).radius += 1.0 ## 实体先滑动碰撞时，接触区仍能碰到援军。
	weapon = preload("res://scene/chapter4/chapter4_weapon.gd").new()
	weapon.setup(self, actor_data)
	weapon.connect(&"shot_released", _show_shot)
	weapon.connect(&"shell_released", _show_shell)
	add_child(weapon)
	_attack_left = 0.0 if actor_data.weapon_mode == "proximity_blast" else 0.4
	throttle_partial_routes = true ## 每帧经 _repath_if_needed 推进计时，到不了目标点的路线走完后按间隔重算。
	_setup_ally_ring()
	queue_redraw() ## 空中阴影与绿环只需画一次；之后仅动态绘制时逐帧重画。

## 第五层我方单位脚下绿环：地面单位取首帧素材脚底，空中单位套在阴影上；其他楼层与敌方不画。
func _setup_ally_ring() -> void:
	var scene: Node = get_tree().current_scene if is_inside_tree() else null
	if team == "enemy" or scene == null or not scene.has_meta(&"chapter5_boss_aura_room"):
		return
	var size: float = actor_data.collision_radius + 1.5
	_ally_ring_half = Vector2(size, size * 0.41)
	if is_air:
		_ally_ring = Vector2(0.0, 3.5)
		return
	_ally_ring = Vector2(0.0, roundf(_feet_y()))

## 当前素材首帧最下方不透明像素在本地坐标中的高度（同一帧资源只量一次）。
func _feet_y() -> float:
	var frames: SpriteFrames = animated_sprite.sprite_frames
	if frames == null:
		return actor_data.collision_radius
	var animation: StringName = &"move" if frames.has_animation(&"move") else animated_sprite.animation
	var key: String = "%d:%s" % [frames.get_instance_id(), animation]
	if not _feet_cache.has(key):
		var bottom: float = 0.0
		var texture: Texture2D = frames.get_frame_texture(animation, 0) if frames.get_frame_count(animation) > 0 else null
		var image: Image = texture.get_image() if texture != null else null
		if image != null and not image.is_empty():
			if image.is_compressed():
				image.decompress()
			var used: Rect2i = image.get_used_rect()
			bottom = float(used.end.y) - float(image.get_height()) * 0.5
		_feet_cache[key] = bottom
	return (float(_feet_cache[key]) + animated_sprite.offset.y) * animated_sprite.scale.y + animated_sprite.position.y

## 所属编队模板；脱离编队时为空。
func _unit_template() -> String:
	return str(formation_unit.get("template_id")) if is_instance_valid(formation_unit) else ""

## 佣兵/感召II：重算我方支援成员加成；生命按差量增减（不复活、不回满、不因增减循环刷血），移速只存比例。
func _refresh_support_bonus() -> void:
	if is_dead or actor_data == null:
		return
	var bonus: Dictionary = ReinforcementCatalog.member_bonus(_unit_template(), str(actor_data.actor_id))
	support_speed_bonus = maxf(0.0, float(bonus["speed"]))
	var hp_bonus: float = maxf(0.0, float(bonus["hp"]))
	if is_equal_approx(hp_bonus, support_hp_bonus):
		return
	var change: float = hp_bonus - support_hp_bonus
	support_hp_bonus = hp_bonus
	current_hp = current_hp + change if change > 0.0 else maxf(current_hp + change, minf(current_hp, 0.5))

## 我方支援成员的移速加成在基础速度链之后乘一次。
func _get_speed() -> float:
	return super._get_speed() * (1.0 + support_speed_bonus) * (0.65 if has_meta(&"signal_jammed") else 1.0)

## Keep formation and march goals active between combat bursts; never teleport around obstacles.
func _physics_process(delta: float) -> void:
	if is_dead:
		_update_hit_blink(delta)
		return
	var layer: int = 4 | (0 if is_air or on_platform else 256 if team == "enemy" else 128)
	if collision_layer != layer:
		collision_layer = layer ## 写物理层会通知物理服务器，只在真正变化时写。
	_line_left = maxf(0.0, _line_left - delta)
	if team != "enemy":
		_refresh_support_bonus()
	_sync_elite_outline()
	_advance_effect_status(delta)
	_update_external_slow(delta)
	## 诱饵计时：本类不走Enemy._update_targeting，需在此递减。
	if _lure_left > 0.0:
		_lure_left = maxf(0.0, _lure_left - delta)
	status.update(delta)
	_update_hit_blink(delta)
	_attack_left = maxf(0.0, _attack_left - delta * (0.8 if has_meta(&"signal_jammed") else 1.0) * status.weaken_attack_multiplier() * preload("res://scene/chapter5/chapter5_boss_auras.gd").attack_rate_scale(self))
	_platform_seek_left = maxf(0.0, _platform_seek_left - delta)
	_air_facing_left = maxf(0.0, _air_facing_left - delta)
	var dynamic_draw: bool = _needs_dynamic_draw()
	if dynamic_draw or _drew_dynamic:
		queue_redraw() ## 空中阴影是静态的；只有预警/引信在画或刚结束时才逐帧重画。
	_drew_dynamic = dynamic_draw
	_scan_left -= delta
	if typeof(combat_target) != TYPE_NIL and not target_is_alive(combat_target):
		combat_target = null
		_scan_left = 0.0
	if _scan_left <= 0.0:
		combat_target = choose_target()
		_scan_left = 0.2
	if status.is_stunned():
		velocity = Vector2.ZERO
		return
	if on_platform and (not target_is_alive(combat_target) or global_position.distance_to(combat_target.global_position) > actor_data.attack_range or not _line_clear(combat_target.global_position)):
		var platform_ref: WeakRef = get_meta(&"tactical_platform", null) as WeakRef
		var platform: TacticalPlatform = platform_ref.get_ref() as TacticalPlatform if platform_ref != null else null
		if is_instance_valid(platform):
			platform.force_dismount(self)
	var destination: Vector2 = formation_goal()
	var combat: bool = target_is_alive(combat_target)
	route_engaged = false
	var strict_formation: bool = _entering_blue_gate() or _on_mission() or is_instance_valid(formation_unit) and (formation_unit.holds_march_order() or formation_unit.get("_formation") != "loose" or (formation_unit.get("cover_position") as Vector2).is_finite())
	## 敌方近战：目标走进阵位附近就脱队迎击，不站在槽位上看着我方单位走过。
	if strict_formation and combat and _melee_intercepts(destination):
		strict_formation = false
	## 路线成员：近战目标站在路线上就脱队迎击（仍受走廊约束）；路外目标离阵位不超过牵引半径才下路追击（改走全图导航），否则只在阵位上开火。
	## 远程成员不因路上目标脱队：脱队后的站位按直线射程取点，隔墙时会停在墙后永远没有射界，随编队推进才能绕过墙角。
	if network_steer:
		var road_target: bool = combat and bool(_road_router().call("contains", combat_target.global_position))
		if strict_formation and road_target and not actor_data.ranged:
			strict_formation = false
		elif combat and not strict_formation and not road_target and destination.distance_to(combat_target.global_position) > MELEE_LEASH:
			strict_formation = true
		_leave_road(combat and not strict_formation and not road_target)
		route_engaged = _ground_routes != _road_router() ## 下路追击同样算被阻挡：全队等追击成员打完再走。
	if is_air and not _flight.can_hover(self, global_position) and weapon != null:
		weapon.cancel()
	var clearing: bool = combat and combat_target.has_method(&"receive_wreck_damage")
	var contact: bool = actor_data.weapon_mode == "contact"
	var direct_approach: bool = false
	if combat and (contact or _uses_weapon()):
		var distance: float = _target_reach(combat_target)
		if actor_data.min_attack_range > 0.0 and distance < actor_data.min_attack_range:
			## 第五层迫击炮：迫近后转移到最小射程外，不起手也不凭空换步枪。
			destination = combat_target.global_position + _away_from_target(combat_target) * (actor_data.min_attack_range + 4.0)
		elif distance <= actor_data.attack_range and _attack_line_ok(combat_target):
			route_engaged = true
			var gate: int = _attack_gate()
			if not contact and ((gate < 0 and _attack_left <= 0.0) or gate > 0):
				perform_attack(combat_target)
			if not strict_formation or global_position.distance_to(destination) < 8.0:
				destination = global_position
		elif not clearing and not strict_formation and _combat_approach.is_finite():
			destination = _combat_approach
		elif clearing:
			destination = _clear_approach if _clear_approach.is_finite() else combat_target.call(&"nearest_point", global_position) as Vector2 ## 清障走到当前侧可达的边缘。
		elif actor_data.ranged and not strict_formation:
			destination = combat_target.global_position + combat_target.global_position.direction_to(global_position) * actor_data.attack_range * 0.75
			if actor_data.weapon_mode == "repulsor":
				var firing_point: Vector2 = _repulsor_platform_approach(combat_target)
				if firing_point.is_finite():
					destination = firing_point
					direct_approach = _ground_segment_clear(global_position, firing_point)
		elif not strict_formation:
			destination = combat_target.global_position
	if combat and team == "enemy" and actor_data.can_mount and not on_platform and not network_steer and not OPERATOR_FIELDS.airborne(self):
		if _platform_seek_left <= 0.0:
			_platform_destination = _platform_approach()
			_platform_seek_left = 0.2
		var approach: Vector2 = _platform_destination
		if approach.is_finite():
			destination = approach
	## 诱饵：W的小丑盒子吸引期间改走向盒子；运输任务成员不离开路线。
	if team == "enemy" and not _on_mission() and _lure_active():
		destination = _lure_target.global_position
		direct_approach = false
	if combat and not contact and not is_air and not on_platform:
		destination = _combat_spacing_goal(destination, combat_target)
	if is_air:
		destination = _flight.movement_goal(self, destination)
	if has_meta(&"group_slot") and not on_platform:
		destination = get_meta(&"group_slot")
		direct_approach = has_meta(&"group_dash")
	if OPERATOR_FIELDS.airborne(self) or on_platform or (weapon != null and weapon.kind in ["mortar", "fuse"]):
		velocity = Vector2.ZERO ## 迫击炮架炮与自爆引信期间原地预警。
	else:
		var direction: Vector2 = Vector2.ZERO
		if direct_approach or global_position.distance_to(destination) > 3.0:
			if is_air or direct_approach or _steers_directly(delta, destination):
				direction = global_position.direction_to(destination)
			else:
				_repath_if_needed(delta, destination)
				direction = _compute_move_direction(delta, destination)
		_knockback_velocity = _knockback_velocity.move_toward(Vector2.ZERO, delta * 720.0)
		var move_speed: float = _get_speed()
		if has_meta(&"group_slot"):
			move_speed = minf(global_position.distance_to(destination) / maxf(0.0001, delta), 230.0 if has_meta(&"group_dash") else maxf(80.0, move_speed))
		if is_air:
			move_speed = minf(move_speed, global_position.distance_to(destination) / maxf(delta, 0.0001))
		velocity = direction * move_speed + _knockback_velocity
		if _ground_routes != null and _ground_routes.has_method(&"constrain_motion"):
			velocity = _ground_routes.call("constrain_motion", global_position, velocity * delta) / maxf(delta, 0.0001)
		move_and_slide()
	_sync_animation()

## 冲击炮射程仅略大于台体半宽加碰撞半径，沿台角接近够不到目标。
## 从四边中点选开火位置，优先走可直达的短路线，隔墙时由正常地面导航接近。
func _repulsor_platform_approach(target: Node2D) -> Vector2:
	var platform: TacticalPlatform = null
	if target.get("is_elevated") == true:
		platform = target.get("platform") as TacticalPlatform
	elif target.get("on_platform") == true:
		var platform_ref: WeakRef = target.get_meta(&"tactical_platform", null) as WeakRef
		platform = platform_ref.get_ref() as TacticalPlatform if platform_ref != null else null
	if not is_instance_valid(platform):
		return Vector2.INF
	var best: Vector2 = Vector2.INF
	var best_score: float = INF
	var clearance: Vector2 = platform.platform_size * 0.5 + Vector2.ONE * (_collision_radius() + 0.5)
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	for side: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var point: Vector2 = platform.global_position + side * clearance
		var distance: float = global_position.distance_to(point)
		if distance >= best_score or point.distance_to(target.global_position) > actor_data.attack_range:
			continue
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(point, target.global_position, 1)
		query.hit_from_inside = true
		if not space.intersect_ray(query).is_empty():
			continue
		var score: float = distance if _ground_segment_clear(global_position, point) else distance + actor_data.acquisition_range
		if score < best_score:
			best = point
			best_score = score
	return best


## 敌方地面近战的目标距自身阵位不超过牵引半径时脱队截击；远程、空中、台上与运输任务成员不受影响。
func _melee_intercepts(slot: Vector2) -> bool:
	if team != "enemy" or actor_data.ranged or is_air or on_platform or _on_mission():
		return false
	return slot.distance_to(combat_target.global_position) <= MELEE_LEASH

## 重合时用稳定的相反方向退开，避免零向量让最小射程兵种永远原地停留。
func _away_from_target(target: Node2D) -> Vector2:
	var offset: Vector2 = global_position - target.global_position
	if not offset.is_zero_approx():
		return offset.normalized()
	return Vector2.RIGHT if get_instance_id() > target.get_instance_id() else Vector2.LEFT

## 对方可能没有编队阵营层；保留近身间距，由真实移动处理墙体，不能瞬移。
func _combat_spacing_goal(destination: Vector2, target: Node2D) -> Vector2:
	if target.get("is_air") == true or target.get("on_platform") == true or target.get("is_elevated") == true:
		return destination
	var collider: CollisionShape2D = target.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if collider == null or collider.disabled or not collider.shape is CircleShape2D:
		return destination
	var radius: float = (collider.shape as CircleShape2D).radius * maxf(absf(collider.global_scale.x), absf(collider.global_scale.y))
	var clearance: float = actor_data.collision_radius + radius + 2.0
	if global_position.distance_to(target.global_position) >= clearance:
		return destination
	return target.global_position + _away_from_target(target) * maxf(clearance, actor_data.min_attack_range + 4.0)

## Return the unit's moving slot; close combat may temporarily break rank.
## P4运输车优先走编队给出的独立任务目标（路线检查点→撤离点）。
func formation_goal() -> Vector2:
	if _entering_blue_gate():
		return formation_unit.get("objective_position") as Vector2
	if _on_mission():
		var mission: Vector2 = formation_unit.call(&"mission_goal", self) as Vector2
		if mission.is_finite():
			return mission
	if is_instance_valid(formation_unit):
		if network_steer:
			var slot: Vector2 = formation_unit.get("anchor_position") + _road_slot(formation_offset)
			return slot if bool(_road_router().call("contains", slot)) else _road_router().call("nearest_road", slot) as Vector2
		return formation_unit.get("anchor_position") + formation_offset
	return global_position

## 路线成员在走廊内直接朝目标移动；连续卡住（墙角）时临时改走网格路线，脱困后恢复直走。
func _steers_directly(delta: float, destination: Vector2) -> bool:
	if not network_steer or _ground_routes != _road_router() or not bool(_road_router().call("contains", global_position)):
		return false
	if _steer_grid_left > 0.0:
		_steer_grid_left -= delta
		return false
	var expected: float = _get_speed() * delta
	if global_position.distance_to(destination) > STEER_STUCK_DISTANCE and get_real_velocity().length() * delta < expected * 0.2:
		_steer_stuck += delta
	else:
		_steer_stuck = 0.0
	if _steer_stuck >= STEER_STUCK_SECONDS:
		_steer_stuck = 0.0
		_steer_grid_left = STEER_GRID_SECONDS
		_reset_navigation_route()
		return false
	return true

## 路线成员的走廊导航（接入时写入 _ground_routes 的那一份）。
func _road_router() -> RefCounted:
	if _road_routes == null:
		_road_routes = _ground_routes
	return _road_routes

## 下路追击改用全图导航、不受走廊约束；追击结束换回走廊，路外起点由走廊寻路先接回最近路格。
func _leave_road(off_road: bool) -> void:
	var wanted: RefCounted = _road_router().call("shared_routes") as RefCounted if off_road else _road_router()
	if wanted != null and wanted != _ground_routes:
		_ground_routes = wanted
		_reset_navigation_route()

## 路线成员槽位：沿路方向保留原间距，横向压进走廊中线两侧，身体不贴墙、不挤出走廊。
func _road_slot(offset: Vector2) -> Vector2:
	var axis: Vector2 = formation_unit.get("road_axis") as Vector2
	if axis == Vector2.ZERO:
		return offset
	var side: Vector2 = axis.orthogonal()
	var limit: float = maxf(0.0, ROAD_HALF_WIDTH - actor_data.collision_radius - 2.0)
	return axis * offset.dot(axis) + side * clampf(offset.dot(side), -limit, limit)

## 是否为所属编队的独立运输成员（不追击、不离开运输路线，仍按射程自卫）。
func _on_mission() -> bool:
	return is_instance_valid(formation_unit) and formation_unit.has_method(&"is_mission_actor") and bool(formation_unit.call(&"is_mission_actor", self))

## 编队攻击日程：-1 不受管理，0 暂缓，1 放行。
func _attack_gate() -> int:
	if is_instance_valid(formation_unit) and formation_unit.has_method(&"attack_gate"):
		return int(formation_unit.call(&"attack_gate", self))
	return -1

## Near the blue entrance, release formation offsets and finish the last metres on foot.
func _entering_blue_gate() -> bool:
	if team != "support" or not is_instance_valid(formation_unit) or formation_unit.get("tactical_mode") != "enter_blue":
		return false
	var entrance: Vector2 = formation_unit.get("objective_position") as Vector2
	return entrance.is_finite() and global_position.distance_to(entrance) <= 64.0

## Search only opposing factions; temporary support remains targetable by all new hostiles.
func choose_target() -> Node2D:
	if actor_data.weapon_mode == "heal":
		return _choose_heal_target()
	var candidates: Array[Node] = _scan_candidates(team != "enemy")
	var preferred: Node2D = null
	if is_instance_valid(formation_unit):
		var preference: WeakRef = formation_unit.get("priority_target") as WeakRef
		preferred = preference.get_ref() as Node2D if preference != null else null
	var nearest: Node2D = null
	var best: float = INF
	var acquisition_squared: float = actor_data.acquisition_range * actor_data.acquisition_range
	for candidate: Node in candidates:
		var actor: Node2D = candidate as Node2D
		if not target_is_alive(actor):
			continue
		if team == "enemy" and actor.is_in_group(&"chapter4_support") and actor.has_method("is_stealthed") and bool(actor.call("is_stealthed")):
			continue ## 奇兵：隐匿中的我方支援兵不被敌方编队主动锁定
		if not actor_data.ranged and (actor.get("is_air") == true or actor.get("on_platform") == true or actor.get("is_elevated") == true or OPERATOR_FIELDS.airborne(actor)):
			continue
		if actor_data.weapon_mode == "mortar" and actor.get("is_air") == true:
			continue ## 曲射炮弹只落地，不对空。
		var distance: float = global_position.distance_squared_to(actor.global_position)
		if distance > acquisition_squared:
			continue
		var elevated: bool = team == "enemy" and _target_is_elevated(actor)
		if actor == preferred and not elevated:
			nearest = actor
			break
		var effective_distance: float = sqrt(distance)
		if elevated:
			if actor_data.weapon_mode in ["repulsor", "grapple"] and effective_distance <= actor_data.attack_range and _attack_line_ok(actor):
				effective_distance *= 0.55 ## 射程内优先处理高台威胁。
			else:
				effective_distance += ELEVATED_TARGET_DISTANCE_PENALTY
		var score: float = effective_distance * effective_distance
		if actor == preferred:
			score *= 0.6 ## 高台优先目标保留软偏好，不能绕过高台降权。
		if score < best:
			best = score
			nearest = actor
	var blocker: Node2D = _blocking_wreck(nearest)
	return blocker if blocker != null else nearest

## 治疗小车只瞄准射程内能直射的缺血敌兵，避免隔墙追逐友军或停止原有行军。
func _choose_heal_target() -> Enemy:
	var nearest: Enemy = null
	var best: float = actor_data.attack_range
	for candidate: Node in _scan_candidates(true):
		var patient: Enemy = candidate as Enemy
		if patient == self or not target_is_alive(patient) or patient.current_hp >= patient.max_hp or patient.is_stealthed():
			continue
		var distance: float = _target_reach(patient)
		if distance <= best and _attack_line_ok(patient):
			nearest = patient
			best = distance
	return nearest

## 接受固定生命回复，援军上限沿用入场倍率、固定加值及构筑加值。
func receive_unit_healing(amount: float) -> void:
	if is_dead or current_hp <= 0.0:
		return
	var limit: float = float(max_hp)
	if team != "enemy":
		limit = limit * actor_data.support_health_multiplier + 1.0 + support_hp_bonus
	if current_hp < limit:
		current_hp = minf(current_hp + amount, limit)
		if amount > 0.0:
			COMBAT_FEEDBACK.restore(self)

## 治疗与近距自爆走武器时序，普攻由兵种配置单独控制。
func _uses_weapon() -> bool:
	return actor_data.attacks_enabled or actor_data.weapon_mode in ["heal", "proximity_blast"]

## 索敌候选名单每个物理帧只向场景树取一次，同帧所有单位共用（名单里已死/已释放的由 target_is_alive 过滤）；
## 同帧内有单位入组或离组（组人数变化）就重取，脚本测试里刚生成的单位当帧即可被选中。
func _scan_candidates(hostiles: bool) -> Array[Node]:
	var tree: SceneTree = get_tree()
	var frame: int = Engine.get_physics_frames()
	var stale: bool = tree.get_node_count_in_group(&"enemy") != _hostile_candidates.size() \
		or tree.get_node_count_in_group(&"player") + tree.get_node_count_in_group(&"chapter4_support") != _friendly_candidates.size()
	if frame != _candidate_frame or stale:
		_candidate_frame = frame
		_hostile_candidates = get_tree().get_nodes_in_group(&"enemy")
		_friendly_candidates = get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"chapter4_support")
	return _hostile_candidates if hostiles else _friendly_candidates

## 是否有需要逐帧重画的动态绘制：迫击炮落点预警或自爆引信。
func _needs_dynamic_draw() -> bool:
	if weapon == null or actor_data == null or actor_data.weapon_mode.is_empty():
		return false
	return (weapon.call("telegraph_point") as Vector2).is_finite() or float(weapon.call("fuse_progress")) >= 0.0

## Accept stale references before Node2D type checks, then reject removed or dead targets.
func target_is_alive(actor: Variant) -> bool:
	if not is_instance_valid(actor) or not actor is Node2D:
		return false
	if actor.is_queued_for_deletion():
		return false
	if actor.get("is_dead") == true or actor.get("is_downed") == true:
		return false
	return actor.get("current_hp") == null or float(actor.get("current_hp")) > 0.0

## 按射程、视线和武器状态开始一次攻击、治疗或自爆蓄力。
func perform_attack(target: Variant) -> void:
	if not _uses_weapon() or not target_is_alive(target) or weapon == null or weapon.busy():
		return
	var reach: float = _target_reach(target)
	if reach > actor_data.attack_range or reach < actor_data.min_attack_range or not _attack_line_ok(target):
		return
	if weapon.begin(target):
		_attack_left = actor_data.attack_interval
		if is_instance_valid(formation_unit) and formation_unit.has_method(&"note_attack_begun"):
			formation_unit.call(&"note_attack_begun", self)

## 截击：敌方单位的武器本轮尚未首次释放时取消（步兵近战/远程、载具炮击同一入口）；临时支援不受影响。
func try_interrupt_basic_attack() -> bool:
	return team == "enemy" and not is_dead and weapon != null and bool(weapon.call("try_interrupt"))

## 信号在弹体真正生成时发出，取消蓄力不会留下枪火。
func _show_shot(origin: Vector2, heading: Vector2, _damage: float) -> void:
	var style: int = COMBAT_FEEDBACK.Weapon.CASTER if actor_data.actor_id == "rhodes_caster" else COMBAT_FEEDBACK.Weapon.STANDARD
	_show_release(heading, false, origin, 0.0, style)

## 炮击读取本发的实际炮口与落点，单独保留原落地预警。
func _show_shell(point: Vector2, _flight: float, _damage: float) -> void:
	var origin: Vector2 = weapon.call("projectile_origin")
	_show_release(origin.direction_to(point), false, origin, 0.0, COMBAT_FEEDBACK.Weapon.CANNON)

## Apply melee only after windup, rechecking reach, wall cover and target lifetime.
func _release_melee(target: Variant) -> void:
	if not target_is_alive(target) or _target_reach(target) > actor_data.attack_range or not _attack_line_ok(target):
		return
	if OPERATOR_FIELDS.airborne(target):
		return ## 安洁莉娜浮空中的目标视为空中单位，地面近战落空。
	var point: Vector2 = target.global_position
	_show_release(global_position.direction_to(point), true, Vector2.INF, actor_data.attack_range)
	if target.has_method(&"receive_wreck_damage"):
		target.call(&"receive_wreck_damage", actor_data.attack_damage + outgoing_damage_bonus(), &"direct", team)
	elif target is Player:
		target.receive_attack(actor_data.attack_damage + outgoing_damage_bonus(), &"direct", self)
	elif target.has_method("receive_boss_damage") and team != "enemy":
		target.call("receive_boss_damage", actor_data.attack_damage, self, &"direct", false, 1.0)
	elif target.has_method("take_unit_damage"):
		target.call("take_unit_damage", actor_data.attack_damage + outgoing_damage_bonus(), &"direct", team)
	elif team != "enemy" and target is Enemy:
		target._take_damage(actor_data.attack_damage, null, &"direct")

## 我方支援直射命中后直接结算：复查目标存活、直射视线与原子弹最远飞行距离（射程+半秒弹速）；
## 伤害沿用原友方子弹口径（攻击力原值、不叠光环），不生成子弹或飞行轨迹，扣血时由目标统一反馈。
func _release_direct_shot(target: Variant, kind: StringName, reach: float) -> void:
	if not target_is_alive(target) or _target_reach(target) > reach or not _attack_line_ok(target):
		return
	var amount: float = actor_data.attack_damage
	if target.has_method(&"receive_wreck_damage"):
		target.call(&"receive_wreck_damage", amount, kind, team)
	elif target.has_method("receive_boss_damage"):
		target.call("receive_boss_damage", amount, self, kind, false, 1.0)
	elif target.has_method("take_unit_damage"):
		target.call("take_unit_damage", amount, kind, team)
	elif target is Enemy:
		target._take_damage(amount, null, kind)

## Unit attacks preserve Enemy defense while preventing same-team damage.
func take_unit_damage(amount: float, kind: StringName, attacker_team: String) -> void:
	if attacker_team == team:
		return
	## 支援兵在安洁莉娜领域内：防御/法抗结算后固定+0.5，零伤害不触发。
	var field_bonus: float = OPERATOR_FIELDS.damage_bonus(self)
	if field_bonus > 0.0 and not is_dead:
		var reduced: float = resolve_received_damage(amount, kind)
		if reduced > 0.0:
			_apply_resolved_damage(reduced + field_bonus, null, kind)
		return
	if team == "enemy":
		set_meta(&"ally_hit", true)
	super._take_damage(amount, null, kind)
	if team == "enemy":
		remove_meta(&"ally_hit")

## Player weapons cannot hurt friendly support, including area effects that iterate Enemy nodes.
func _take_damage(amount: float, source: Player = null, kind: StringName = &"direct", ignore_defense: bool = false, defense_scale: float = 1.0) -> void:
	if team != "enemy" and is_instance_valid(source):
		return
	super._take_damage(amount, source, kind, ignore_defense, defense_scale)

## Death releases platform and formation membership; support bypasses enemy kill listeners and drops.
func _die() -> void:
	if is_dead:
		return
	if team == "enemy":
		_grant_collectible_kill_reward() ## actor_defeated 可能触发房间释放，先入账；父类共用幂等标记。
		_trigger_collectible_elite_death() ## C022 同理先结算，父类幂等标记防重复。
	if weapon != null:
		weapon.cancel()
	set_deferred("collision_layer", 4) ## Death pose must not block opposing soldiers.
	if actor_data.weapon_mode == "self_destruct":
		_release_blast() ## 被击杀沿原型死亡爆炸；主动自爆已结算时幂等跳过。
	if actor_data.actor_id in ["helicopter", "armored_car"]:
		var wreck: Node2D = preload("res://scene/chapter4/chapter4_vehicle_wreck.gd").new()
		wreck.configure(self)
		var effect_parent: Node = self
		while effect_parent.get_parent() != null and effect_parent.get_parent() != get_tree().root:
			effect_parent = effect_parent.get_parent()
		effect_parent.add_child(wreck)
		wreck.global_position = global_position
		animated_sprite.hide()
	actor_defeated.emit(self)
	if team == "enemy":
		super._die()
	else:
		is_dead = true
		remove_from_group(&"chapter4_support")
		velocity = Vector2.ZERO
		queue_redraw() ## 倒下即收起绿环。
		touch_damage_area.set_deferred("monitoring", false)
		_play_death_animation()
		get_tree().create_timer(DEATH_RELEASE_FALLBACK).timeout.connect(queue_free)

## 小车逐帧倒塌后淡出，妖怪用现有受损姿势下坠。
func _play_death_animation() -> void:
	super._play_death_animation()
	if not _small_machine or is_queued_for_deletion():
		return
	if is_air:
		_animate_drone_crash()
	else:
		create_tween().tween_property(animated_sprite, "modulate:a", 0.0, 0.10).set_delay(0.275)

## Support never drops pickups, even on death animation callbacks.
## 敌军委托父类统一概率：原掉落与W赏金之后只施加一次藏品加成，保留大奖特例。
func _try_drop_pickup(point: Vector2 = Vector2(INF, INF)) -> void:
	if team == "enemy":
		super._try_drop_pickup(point)

## 近卫小车接触地面目标时结算一次碰撞伤害。
func _on_touch_body_entered(body: Node2D) -> void:
	if actor_data.weapon_mode != "contact" or team != "enemy" or is_dead or is_attack_suppressed():
		return
	if not target_is_alive(body) or _target_is_elevated(body):
		return
	if body is Player:
		super._on_touch_body_entered(body)
	elif body.is_in_group(&"chapter4_support") and body.has_method(&"take_unit_damage"):
		_show_release(global_position.direction_to(body.global_position), true, Vector2.INF, 0.0, _contact_weapon())
		body.call(&"take_unit_damage", resolve_outgoing_damage(actor_data.touch_damage), &"melee", team)

## Actively approach a free firing platform; stop seeking once the combat target is gone.
func _platform_approach() -> Vector2:
	if not target_is_alive(combat_target):
		return Vector2(INF, INF)
	var best: float = INF
	var destination: Vector2 = Vector2(INF, INF)
	for node: Node in get_tree().get_nodes_in_group(&"tactical_platform"):
		var platform: TacticalPlatform = node as TacticalPlatform
		if platform == null or platform.destroyed or (platform.occupant != null and is_instance_valid(platform.occupant.get_ref())):
			continue
		if is_instance_valid(formation_unit) and not formation_unit.allows_platform(platform.global_position):
			continue
		if platform.global_position.distance_to(combat_target.global_position) > actor_data.attack_range:
			continue
		var firing_query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(platform.global_position, combat_target.global_position, 1)
		firing_query.exclude = [get_rid()]
		if not get_world_2d().direct_space_state.intersect_ray(firing_query).is_empty():
			continue
		var distance: float = global_position.distance_to(platform.global_position)
		if distance > actor_data.acquisition_range:
			continue
		if distance <= platform.interaction_radius and _line_clear(platform.global_position):
			if platform.try_mount_enemy(self):
				return global_position
		var approach: Vector2 = platform.global_position
		var cost: float = distance
		if _uses_ground_routes():
			var path: PackedVector2Array = _ground_routes.call("find_path", global_position, platform.global_position)
			if path.is_empty() or path[path.size()-1].distance_to(platform.global_position) > platform.interaction_radius:
				continue
			approach = path[path.size()-1]
			cost = global_position.distance_to(path[0])
			for index: int in range(1, path.size()):
				cost += path[index-1].distance_to(path[index])
		if cost < best:
			best = cost
			destination = approach
	return destination

## 射程/刀距：大块目标（残骸、堡垒）按表面距离，其余按中心距离（第四层原口径）。
func _target_reach(target: Node2D) -> float:
	if target.has_method(&"surface_distance"):
		return float(target.call(&"surface_distance", global_position))
	return global_position.distance_to(target.global_position)

## 清障：有敌但没有可达接敌路时也开路；正常可交战或有绕路时保持战斗优先。
func _blocking_wreck(target: Node2D = null) -> Node2D:
	if is_air or on_platform or not actor_data.attacks_enabled or not is_instance_valid(formation_unit):
		return null
	var wrecks: Array[Node] = get_tree().get_nodes_in_group(&"chapter5_wreck")
	if wrecks.is_empty() or not _uses_ground_routes():
		_cached_blocker = null
		_clear_approach = Vector2(INF, INF)
		_combat_approach = Vector2(INF, INF)
		return null
	if target != null and _target_reach(target) <= actor_data.attack_range and _target_reach(target) >= actor_data.min_attack_range and _attack_line_ok(target):
		_cached_blocker = null
		_combat_approach = Vector2(INF, INF)
		return null
	var goal: Vector2 = target.global_position if target != null else formation_unit.get("goal_position") as Vector2
	if target == null and bool(formation_unit.call(&"checkpoints_pending")):
		var route: PackedVector2Array = formation_unit.get("checkpoint_route") as PackedVector2Array
		goal = route[int(formation_unit.get("checkpoint_index"))]
	var target_id: int = target.get_instance_id() if target != null else 0
	var version: int = int(_ground_routes.get("revision"))
	_clear_check_left -= 0.2
	if _clear_check_left > 0.0 and _clear_revision == version and _clear_target_id == target_id and _clear_goal.distance_to(goal) < 8.0:
		return _cached_blocker if is_instance_valid(_cached_blocker) and not bool(_cached_blocker.get("is_dead")) else null
	_clear_check_left = 1.0
	_clear_revision = version
	_clear_target_id = target_id
	_clear_goal = goal
	_cached_blocker = null
	_clear_approach = Vector2(INF, INF)
	_combat_approach = Vector2(INF, INF)
	if global_position.distance_to(goal) < 3.0 or not (_ground_routes.call("find_path", global_position, goal) as PackedVector2Array).is_empty():
		return null
	var ground_ref: WeakRef = _ground_routes.get("_ground") as WeakRef
	var ground: TileMapLayer = ground_ref.get_ref() as TileMapLayer if ground_ref != null else null
	if ground == null:
		return null
	var clear_grid: AStarGrid2D = _wreckless_grid(wrecks)
	var from_cell: Vector2i = _ground_routes.call("nearest_open", global_position) as Vector2i
	if target != null:
		_combat_approach = _reachable_attack_position(target, ground, from_cell)
		if _combat_approach.is_finite():
			return null
	var to_cell: Vector2i = _ground_routes.call("nearest_open", goal) as Vector2i
	var path: Array[Vector2i] = clear_grid.get_id_path(from_cell, to_cell)
	for cell: Vector2i in path:
		for node: Node in wrecks:
			if not is_instance_valid(node) or node.get("is_dead") == true or not (node.get("blocked_cells") as Array).has(cell):
				continue
			var approach: Vector2 = _reachable_wreck_edge(node as Node2D, ground, from_cell)
			if approach.is_finite():
				_cached_blocker = node as Node2D
				_clear_approach = approach
				return _cached_blocker
	return null

## 在当前可达连通区寻找合法攻击站位，不能因为走不到目标中心就误拆掩体。
func _reachable_attack_position(target: Node2D, ground: TileMapLayer, start: Vector2i) -> Vector2:
	var actual: AStarGrid2D = _ground_routes.get("grid") as AStarGrid2D
	var pending: Array[Vector2i] = [start]
	var seen: Dictionary = {start: true}
	var index: int = 0
	while index < pending.size():
		var cell: Vector2i = pending[index]
		index += 1
		var point: Vector2 = ground.to_global(ground.map_to_local(cell))
		var aim: Vector2 = target.call("nearest_point", point) as Vector2 if target.has_method(&"nearest_point") else target.global_position
		var distance: float = point.distance_to(aim)
		if distance <= actor_data.attack_range - 4.0 and distance >= actor_data.min_attack_range + 4.0:
			if actor_data.weapon_mode == "mortar":
				return point
			var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(point, aim, 1)
			query.exclude = [get_rid()]
			var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(query)
			if hit.is_empty() or hit.get("collider") == target:
				return point
		for offset: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = cell + offset
			if actual.is_in_boundsv(next) and not actual.is_point_solid(next) and not seen.has(next):
				seen[next] = true
				pending.append(next)
	return Vector2(INF, INF)

## 按动态版本共享只移除残骸的查询网格；静态墙、高台与活堡垒保持阻挡，不临时改真实网格。
func _wreckless_grid(wrecks: Array[Node]) -> AStarGrid2D:
	var version: int = int(_ground_routes.get("revision"))
	var cached: AStarGrid2D = _ground_routes.get_meta(&"wreckless_grid") as AStarGrid2D if _ground_routes.has_meta(&"wreckless_grid") else null
	if cached != null and int(_ground_routes.get_meta(&"wreckless_revision", -1)) == version:
		return cached
	var actual: AStarGrid2D = _ground_routes.get("grid") as AStarGrid2D
	var dynamic: Dictionary = _ground_routes.get("_dynamic_blocks") as Dictionary
	var walls: Dictionary = _ground_routes.get("_static_solid") as Dictionary
	var wreck_counts: Dictionary = {}
	for node: Node in wrecks:
		if not is_instance_valid(node) or node.get("is_dead") == true:
			continue
		for cell: Vector2i in node.get("blocked_cells") as Array:
			wreck_counts[cell] = int(wreck_counts.get(cell, 0)) + 1
	cached = AStarGrid2D.new()
	cached.region = actual.region
	cached.cell_size = actual.cell_size
	cached.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	cached.update()
	for y: int in range(actual.region.position.y, actual.region.end.y):
		for x: int in range(actual.region.position.x, actual.region.end.x):
			var cell: Vector2i = Vector2i(x, y)
			cached.set_point_solid(cell, walls.has(cell) or int(dynamic.get(cell, 0)) > int(wreck_counts.get(cell, 0)))
	_ground_routes.set_meta(&"wreckless_grid", cached)
	_ground_routes.set_meta(&"wreckless_revision", version)
	return cached

## 找到当前侧可走且对残骸表面无遮挡的邻格，避免选另一区无关残骸或隔墙接近点。
func _reachable_wreck_edge(wreck: Node2D, ground: TileMapLayer, from_cell: Vector2i) -> Vector2:
	var actual: AStarGrid2D = _ground_routes.get("grid") as AStarGrid2D
	var best: float = INF
	var answer: Vector2 = Vector2(INF, INF)
	for blocked: Vector2i in wreck.get("blocked_cells") as Array:
		for offset: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var cell: Vector2i = blocked + offset
			if not actual.is_in_boundsv(cell) or actual.is_point_solid(cell):
				continue
			var point: Vector2 = ground.to_global(ground.map_to_local(cell))
			var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(point, wreck.call("nearest_point", point) as Vector2, 1)
			query.exclude = [get_rid(), (wreck as CollisionObject2D).get_rid()]
			if not get_world_2d().direct_space_state.intersect_ray(query).is_empty():
				continue
			var route: Array[Vector2i] = actual.get_id_path(from_cell, cell)
			if not route.is_empty() and float(route.size()) < best:
				best = float(route.size())
				answer = point
	return answer

## 起手视线：迫击炮曲射越过掩体；其余沿直射/近战视线（打残骸时排除残骸自身）。
## 同一目标在 0.1 秒内、双方都没走开 6px 时复用上次射线结果（大批单位同屏时每帧射线是主要开销）。
func _attack_line_ok(target: Node2D) -> bool:
	if actor_data.weapon_mode == "mortar":
		return true ## 迫击炮只配地面炮手，曲射越过掩体，不需要直射视线。
	var id: int = target.get_instance_id()
	if _line_left > 0.0 and id == _line_target_id and global_position.distance_to(_line_from) <= LINE_CACHE_SLACK and target.global_position.distance_to(_line_to) <= LINE_CACHE_SLACK:
		return _line_ok
	var ok: bool = false
	if target.has_method(&"surface_distance"):
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, target.call(&"nearest_point", global_position) as Vector2, 1)
		query.exclude = [get_rid(), (target as CollisionObject2D).get_rid()]
		ok = get_world_2d().direct_space_state.intersect_ray(query).is_empty()
	else:
		ok = _line_clear(target.global_position)
	_line_target_id = id
	_line_ok = ok
	_line_left = LINE_CACHE_SECONDS
	_line_from = global_position
	_line_to = target.global_position
	return ok

## 引信走完后主动引爆并以正常战斗死亡退场（击杀归属保留最后伤害来源）。
func self_destruct() -> void:
	if is_dead:
		return
	_release_blast()
	current_hp = 0.0
	_die()

## 一次性爆炸受墙体遮挡。自爆小车只伤及对方地面单位，自爆源石虫沿用原有友伤。
func _release_blast() -> void:
	if _blasted:
		return
	_blasted = true
	var radius: float = actor_data.explode_radius
	var blast: float = boss_aura_damage(resolve_outgoing_damage(actor_data.explode_damage), &"explosion")
	if radius <= 0.0 or blast <= 0.0 or not is_inside_tree():
		return
	var origin: Vector2 = global_position
	var effect_parent: Node = get_tree().current_scene if get_tree().current_scene != null else get_parent()
	PixelFx.explosion(effect_parent, origin, radius)
	_play_sfx(AudioManager.SFX_EXPLOSION, -4.0)
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var candidates: Array[Node] = get_tree().get_nodes_in_group(&"player") + get_tree().get_nodes_in_group(&"chapter4_support") + get_tree().get_nodes_in_group(&"enemy") + get_tree().get_nodes_in_group(&"chapter5_wreck")
	var opposing_ground_only: bool = actor_data.weapon_mode == "proximity_blast"
	if opposing_ground_only:
		candidates = _scan_candidates(false)
	for candidate: Node in candidates:
		var body: Node2D = candidate as Node2D
		if body == null or body == self or not is_instance_valid(body) or body.get("is_dead") == true or body.get("is_downed") == true:
			continue
		if opposing_ground_only and (body.get("is_air") == true or _target_is_elevated(body)):
			continue
		var aim: Vector2 = body.call(&"nearest_point", origin) as Vector2 if body.has_method(&"nearest_point") else body.global_position
		if origin.distance_to(aim) > radius:
			continue
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(origin, aim, 1)
		if body is CollisionObject2D:
			query.exclude = [(body as CollisionObject2D).get_rid()]
		if not space.intersect_ray(query).is_empty():
			continue
		if body.has_method(&"receive_wreck_damage"):
			body.call(&"receive_wreck_damage", blast, &"explosion", team)
		elif body is Player:
			if team == "enemy":
				(body as Player).receive_attack(blast, &"explosion", self)
		elif body.has_method(&"take_unit_damage") and body.get("team") != team:
			body.call(&"take_unit_damage", blast, &"explosion", team)
		elif body is Enemy:
			CollectibleCombat.begin_suppressed()
			(body as Enemy)._take_damage(blast, null, &"explosion")
			CollectibleCombat.end_suppressed()

## Walls intercept melee and firing traces; platform bodies occupy their separate layer.
func _line_clear(destination: Vector2) -> bool:
	if is_air and not _flight.can_hover(self, global_position):
		return false
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, destination, 1)
	query.exclude = [get_rid()]
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## Preserve non-looping attack feedback, then resume existing move frames.
func _sync_animation() -> void:
	if weapon != null and weapon.busy():
		return
	if animated_sprite.animation == &"attack" and animated_sprite.is_playing():
		return
	if _holds_idle_pose():
		animated_sprite.play(actor_data.idle_animation)
		return
	if animated_sprite.sprite_frames.has_animation(&"move"):
		var walking: bool = velocity.length_squared() >= 1.0
		if animated_sprite.animation != &"move" or (walking and not animated_sprite.is_playing()):
			animated_sprite.play(&"move")
		if not walking and animated_sprite.is_playing():
			animated_sprite.pause()
	if is_air:
		_sync_air_facing()
	elif absf(velocity.x) > 1.0:
		animated_sprite.flip_h = (velocity.x > 0.0) if actor_data.attack_faces_left else (velocity.x < 0.0)

## 配了待机动画的单位站定片刻后切过去；一迈步立即回到行走。
func _holds_idle_pose() -> bool:
	if actor_data.idle_animation == &"" or not animated_sprite.sprite_frames.has_animation(actor_data.idle_animation):
		return false
	if velocity.length() >= 1.0 and get_real_velocity().length() >= IDLE_MAX_SPEED:
		_still_seconds = 0.0
		return false
	_still_seconds += get_physics_process_delta_time()
	return _still_seconds >= IDLE_POSE_DELAY

## 飞行单位交战时朝向目标、否则朝向航向；分量过小不转身，转身后短暂保持。
func _sync_air_facing() -> void:
	if _air_facing_left > 0.0:
		return
	var heading: float = velocity.x
	if route_engaged and target_is_alive(combat_target):
		heading = combat_target.global_position.x - global_position.x
	if absf(heading) <= AIR_FACING_DEADZONE:
		return
	var flip: bool = (heading > 0.0) if actor_data.attack_faces_left else (heading < 0.0)
	if flip != animated_sprite.flip_h:
		animated_sprite.flip_h = flip
		_air_facing_left = AIR_FACING_HOLD

## 我方支援（如奇兵入场）隐匿时半透明；敌方阵营沿用父类完全隐形。
func stealth_alpha() -> float:
	return 0.45 if team != "enemy" else super.stealth_alpha()

## 空中阴影与炮击、自爆预警；实挥和出膛交给房间像素层。
## 第五层我方绿环先画，压在自身素材（子节点）之下。
func _draw() -> void:
	if _ally_ring.is_finite() and not is_dead:
		var points: PackedVector2Array = PackedVector2Array()
		for step: int in range(25):
			points.append(_ally_ring + Vector2.from_angle(TAU * float(step) / 24.0) * _ally_ring_half)
		draw_polyline(points, ALLY_RING_COLOR, 1.0, false)
	if actor_data != null and is_air and (team != "enemy" or not status.is_stealthed()):
		draw_rect(Rect2(-6, 2, 12, 3), Color(0, 0, 0, 0.3))
	if weapon != null and actor_data != null and not actor_data.weapon_mode.is_empty():
		var mark: Vector2 = weapon.call("telegraph_point") as Vector2
		if mark.is_finite():
			## 迫击炮架炮预警：落点十字与淡色圈，飞行阶段再由炮弹本体画完整预警圈。
			var local: Vector2 = to_local(mark)
			draw_arc(local, actor_data.shell_radius, 0.0, TAU, 24, Color(1.0, 0.55, 0.2, 0.45), 1.0)
			draw_line(local + Vector2(-4, 0), local + Vector2(4, 0), Color(1.0, 0.7, 0.3, 0.9), 1.0)
			draw_line(local + Vector2(0, -4), local + Vector2(0, 4), Color(1.0, 0.7, 0.3, 0.9), 1.0)
		var fuse: float = float(weapon.call("fuse_progress"))
		if fuse >= 0.0:
			## 自爆引信：红色收缩圈按真实爆炸半径预警，闪烁加快。
			var blink: bool = int(fuse * 10.0 + fuse * fuse * 12.0) % 2 == 0
			draw_arc(Vector2.ZERO, actor_data.explode_radius, 0.0, TAU, 32, Color(1.0, 0.25, 0.15, 0.85 if blink else 0.35), 1.0)
			draw_circle(Vector2.ZERO, actor_data.explode_radius * fuse, Color(1.0, 0.3, 0.1, 0.12))

## Chapter-four elites retain their base role armor, unlike older fixed-armor elites.
func get_defense_before_theft() -> float:
	return maxf(0.0, actor_data.defense + _room_enemy_stat_bonus(&"enemy_defense_bonus") + incoming_defense_bonus() - status.defense_reduction()) if actor_data != null else super.get_defense_before_theft()

## Use the existing red elite appearance without an oversized duplicate body.
func _apply_elite_visual() -> void:
	if is_elite:
		animated_sprite.modulate = config.elite_tint
		var material: ShaderMaterial = animated_sprite.material as ShaderMaterial
		material.set_shader_parameter(&"outline_enabled", true)
		material.set_shader_parameter(&"outline_color", Color(1.0, 0.2, 0.12))

## Boss光环弱引用仅本房有效，普通房仍返回零加成。
func boss_controller() -> Node:
	if not has_meta(&"chapter4_boss_controller"):
		return null
	var reference: WeakRef = get_meta(&"chapter4_boss_controller") as WeakRef
	return reference.get_ref() as Node if reference != null else null

## 临时我方小兵不享受敌方伤害光环。
func outgoing_damage_bonus(kind: StringName = &"direct") -> float:
	var battle: Node = boss_controller()
	return (float(battle.call("boss_damage_bonus", self)) if team == "enemy" and is_instance_valid(battle) else 0.0) + preload("res://scene/chapter5/chapter5_boss_auras.gd").damage_bonus(self, kind)

## 物防光环只增强敌方成员，法术抗性保持自身数值。
func incoming_defense_bonus() -> float:
	var battle: Node = boss_controller()
	return (float(battle.call("boss_defense_bonus", self)) if team == "enemy" and is_instance_valid(battle) else 0.0) + preload("res://scene/chapter5/chapter5_boss_auras.gd").defense_bonus(self)
