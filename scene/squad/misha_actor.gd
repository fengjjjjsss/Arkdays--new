## ===== 米莎：第五层随队单位，跟随碎骨并按骨肉等级救援、拾取与开炮 =====
## 不进 player／enemy 分组、没有碰撞体，因此任何单位都无法选中、锁定或伤害她；
## 只有夺取插曲的队长按位置接触她（见 misha_seize.gd）。身体沿房间地面格心走，不做物理碰撞，
## 而是自己绕开地面敌人的身体圆；让位距离小于队长的接触半径，避让不会让她躲过夺取。
## 身体用 misha_frames.tres，只有开炮时才显示碎骨那门炮的像素，炮随目标方向旋转。
extends Node2D
class_name MishaActor

signal supply_delivered ## 道具成功交到主控手上。

const MOVE_SPEED: float = 78.0 ## 常规移速。
const CATCH_UP_DISTANCE: float = 96.0 ## 离目标超过此距离时加速追赶。
const CATCH_UP_SCALE: float = 1.5 ## 追赶倍率。
const FOLLOW_DISTANCE: float = 26.0 ## 跟随碎骨时保持的距离。
const RESCUE_RADIUS: float = 24.0 ## 与队员救援同一判定距离。
const RESCUE_STOP: float = 16.0 ## 走到倒地者身边的停步距离。
const RESCUE_RATE: float = 0.5 ## 救援速度是正常的一半。
const PICKUP_RADIUS: float = 160.0 ## 拾取搜索半径。
const PICKUP_REACH: float = 8.0 ## 捡起道具的距离。
const PICKUP_LEADER_RADIUS: float = 48.0 ## 主控这么近时留给主控自己捡。
const PICKUP_SCAN_SECONDS: float = 0.25 ## 道具搜索间隔。
const DELIVER_REACH: float = 16.0 ## 把道具交给主控的距离。
const FIRE_INTERVAL: float = 6.0 ## 榴弹间隔。
const FIRE_RANGE: float = 170.0 ## 榴弹索敌距离。
const REPATH_SECONDS: float = 0.4 ## 重新寻路间隔。
const AIM_SECONDS: float = 0.5 ## 举炮动作总长，期间站定。
const FIRE_AT: float = 0.15 ## 举炮后多久打出榴弹。
const RECOIL_SECONDS: float = 0.12 ## 后坐帧持续时间。
const AIM_HAND: Vector2 = Vector2(6.0, 4.0) ## 举炮时手的位置，朝右。
const LAUNCHER_SIZE_FACTOR: float = 0.85 ## 按米莎的举炮姿势缩放炮图。
const LAUNCHER_RECOIL: float = -1.5
const CARRY_OFFSET: float = 9.0 ## 被拖走时落在队长身后的距离。
const HELD_EDGE: float = 8.0 ## 头顶道具图标的最长边。
const HELD_TOP: float = -18.0 ## 头顶道具图标的上沿。
const SPRITE_SCALE: float = 0.365625 ## 与三人组同显示倍率，身高差在图集里。
const FOOT_Y: float = 12.0 ## 与三人组同脚点。
const FOOT_TEXELS: float = 32.0 ## 图集格中心到脚的距离。
const BREATH_SECONDS: float = 1.0 ## 原地呼吸周期，与三人组一致。
const BREATH_DEPTH: float = 0.035 ## 呼吸的纵向伸缩幅度。
const FOOT_OFFSET: Vector2 = Vector2(0.0, 6.0) ## 身体圆心，与队员碰撞体同位。
const BODY_RADIUS: float = 8.0 ## 身体半径，比队员碰撞圆略宽。
const AVOID_MARGIN: float = 10.0 ## 离敌人身体这么近就开始绕行。
const SCAN_RANGE: float = 48.0 ## 只看这么近的敌人。
const SHOVE_SPEED: float = 180.0 ## 被敌人贴上时让开的速度。
const WALL_PROBE: float = 5.0 ## 让位时与墙保持的余量。
const SHOVE_TURNS: Array[float] = [0.0, 0.25, -0.25, 0.5, -0.5, 0.75, -0.75] ## 正后方被墙挡住时依次改试的方向（半圈倍数）。
const PICKUP_SCENE: PackedScene = preload("res://scene/pickup.tscn")
const FRAMES: SpriteFrames = preload("res://resources/animation/squad/misha_frames.tres")
const COMBAT_FEEDBACK = preload("res://scene/effects/combat_feedback.gd")
const SKULL_VISUAL = preload("res://scene/actors/skullshatterer_visual.gd")

var squad_manager: Node = null ## 所属小队。
var _room: Node2D = null ## 所在房间。
var _routes: RefCounted = null ## 房间地面格心网格；没有时直线移动。
var _path: PackedVector2Array = PackedVector2Array() ## 当前路线。
var _path_goal: Vector2 = Vector2(INF, INF) ## 当前路线的终点。
var _path_left: float = 0.0 ## 距下次寻路的秒数。
var _rescue_target: Node2D = null ## 正在救援的队员；救完前不换人。
var _pickup_target: Pickup = null ## 正要去捡的道具。
var _pickup_scan_left: float = 0.0 ## 距下次搜索道具的秒数。
var carried_config: PickupConfig = null ## 手上的道具，一次一个。
var _fire_left: float = 0.0 ## 距下一发榴弹的秒数。
## 开炮后的炮身复位时间，闪光独立于身体绘制。
var _recoil_left: float = 0.0
var _aim_elapsed: float = -1.0 ## 举炮已过秒数，负数表示没在举炮。
var _aim_direction: Vector2 = Vector2.RIGHT ## 举炮时锁定的方向。
var _carrier: WeakRef = null ## 掳走她的队长。
var _carrier_last: Vector2 = Vector2.ZERO ## 队长上一帧的位置，用来判断拖行方向。
var _sprite: AnimatedSprite2D = null ## 身体动画；画在炮与道具之下。
var _moving: bool = false ## 本帧是否在走。
var _facing: float = 1.0 ## 朝向：1右、-1左。
var _heading: Vector2 = Vector2.DOWN ## 最近一次移动方向，决定四向行走与站姿。
var _idle_clock: float = 0.0 ## 原地呼吸周期，走动和其他动作时归零。
var _bodies: Array[Dictionary] = [] ## 本帧附近地面敌人的身体圆：center 圆心、gap 须保持的距离。
var _detour_side: float = 0.0 ## 绕行方向；离开敌人后清零，绕到一半不换边。

## 入场时绑定房间与地面网格。
func _ready() -> void:
	name = "Misha"
	add_to_group(&"misha")
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_room = get_parent() as Node2D
	_routes = Enemy.GROUND_ROUTES.for_room(_room)
	_sprite = AnimatedSprite2D.new()
	_sprite.sprite_frames = FRAMES
	_sprite.scale = Vector2.ONE * SPRITE_SCALE
	_sprite.position = Vector2(0.0, FOOT_Y - FOOT_TEXELS * SPRITE_SCALE)
	_sprite.show_behind_parent = true
	add_child(_sprite)

## 每帧按优先级行动：被掳＞救援＞交付／拾取＞跟随，举炮时短暂站定。
func _physics_process(delta: float) -> void:
	_recoil_left = maxf(0.0, _recoil_left - delta)
	_moving = false
	if is_carried():
		_follow_carrier()
		_update_pose()
		queue_redraw()
		return
	if not is_instance_valid(squad_manager):
		return
	var duel: bool = squad_manager.has_meta(&"event_duel")
	visible = not duel
	if duel or squad_manager.get("cinematic") == true or squad_manager.get("failed") == true:
		_update_pose()
		return
	var skull: Node2D = _skull()
	if skull == null:
		return
	var growth: int = MishaState.level()
	var goal: Dictionary = _choose_goal(growth, skull, delta)
	_scan_bodies()
	if not _aiming():
		_advance(goal["point"] as Vector2, float(goal["stop"]), delta)
	_shove_clear(delta)
	_resolve_carry(growth)
	_update_fire(growth, skull, delta)
	_update_pose()
	queue_redraw()

## 本帧去哪：救援优先，其次交付或拾取，否则跟在碎骨身边。
func _choose_goal(growth: int, skull: Node2D, delta: float) -> Dictionary:
	if growth >= MishaState.LEVEL_RESCUE:
		_refresh_rescue_target(skull)
		if _rescue_target != null:
			return {"point": _rescue_target.global_position, "stop": RESCUE_STOP}
	if growth >= MishaState.LEVEL_PICKUP:
		var leader: Node2D = _controlled()
		if carried_config != null and leader != null:
			return {"point": leader.global_position, "stop": DELIVER_REACH}
		_pickup_scan_left -= delta
		if not is_instance_valid(_pickup_target) or not _pickup_valid(_pickup_target, leader):
			_pickup_target = null
		if _pickup_target == null and _pickup_scan_left <= 0.0:
			_pickup_scan_left = PICKUP_SCAN_SECONDS
			_pickup_target = _find_pickup(leader)
		if _pickup_target != null:
			return {"point": _pickup_target.global_position, "stop": PICKUP_REACH * 0.5}
	return {"point": skull.global_position, "stop": FOLLOW_DISTANCE}

## 沿地面网格走向目标；远了加速追赶，到位即停。
func _advance(goal: Vector2, stop: float, delta: float) -> void:
	var distance: float = global_position.distance_to(goal)
	if distance <= stop:
		return
	_path_left -= delta
	if _routes != null and (_path_left <= 0.0 or _path_goal.distance_to(goal) > 24.0):
		_path = _routes.call("find_path", global_position, goal) as PackedVector2Array
		if _path.size() > 1:
			_path.remove_at(0)
		_path_goal = goal
		_path_left = REPATH_SECONDS
	while not _path.is_empty() and global_position.distance_to(_path[0]) < 3.0:
		_path.remove_at(0)
	if _routes != null and _path.is_empty():
		return
	var step: Vector2 = _path[0] if not _path.is_empty() else goal
	var speed: float = MOVE_SPEED * (CATCH_UP_SCALE if distance > CATCH_UP_DISTANCE else 1.0)
	var before: Vector2 = global_position
	var straight: Vector2 = global_position.direction_to(step)
	var direction: Vector2 = _steer(straight, goal)
	if direction == Vector2.ZERO:
		return
	if direction == straight or not _walkable(global_position + direction * WALL_PROBE):
		global_position = global_position.move_toward(step, speed * delta)
	else:
		global_position += direction * speed * delta
	_note_motion(global_position - before)

## 记下这一帧的位移，决定走路动作和朝向；举炮时朝向锁定在目标上。
func _note_motion(moved: Vector2) -> void:
	_moving = true
	if _aiming():
		return
	if moved.length_squared() > 0.0001:
		_heading = moved
	if absf(moved.x) > 0.01:
		_facing = signf(moved.x)

## 收集附近地面敌人的身体圆；空中单位不占地面，不用躲。
func _scan_bodies() -> void:
	_bodies.clear()
	var feet: Vector2 = global_position + FOOT_OFFSET
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Enemy = node as Enemy
		if enemy == null or enemy.is_dead or enemy.is_air or not enemy.is_visible_in_tree():
			continue
		var collider: CollisionShape2D = enemy.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if collider == null or collider.disabled or feet.distance_squared_to(collider.global_position) > SCAN_RANGE * SCAN_RANGE:
			continue
		var circle: CircleShape2D = collider.shape as CircleShape2D
		var radius: float = circle.radius * absf(collider.global_scale.x) if circle != null else BODY_RADIUS
		_bodies.append({"center": collider.global_position, "gap": radius + BODY_RADIUS})

## 把行进方向掰到敌人身体圆的切线上绕过去；目标被敌人压着时走到贴边就停，返回零向量。
func _steer(direction: Vector2, goal: Vector2) -> Vector2:
	var feet: Vector2 = global_position + FOOT_OFFSET
	var steered: Vector2 = direction
	var detouring: bool = false
	for body: Dictionary in _bodies:
		var center: Vector2 = body["center"] as Vector2
		var gap: float = float(body["gap"])
		var reach: float = feet.distance_to(center)
		if reach >= gap + AVOID_MARGIN or reach < 0.01:
			continue
		var away: Vector2 = (feet - center) / reach
		var into: float = -steered.dot(away)
		if into <= 0.0:
			continue
		if (goal + FOOT_OFFSET).distance_to(center) < gap:
			if reach <= gap + 1.0:
				return Vector2.ZERO
			continue
		detouring = true
		if _detour_side == 0.0:
			_detour_side = 1.0 if away.orthogonal().dot(goal - global_position) >= 0.0 else -1.0
		steered = (steered + (away + away.orthogonal() * _detour_side) * into).normalized()
	if not detouring:
		_detour_side = 0.0
	return steered

## 敌人贴上来时往外让，举炮和救援时也一样；身后是墙就换方向，四面都堵时留在原地。
func _shove_clear(delta: float) -> void:
	var feet: Vector2 = global_position + FOOT_OFFSET
	var push: Vector2 = Vector2.ZERO
	for body: Dictionary in _bodies:
		var offset: Vector2 = feet - (body["center"] as Vector2)
		var depth: float = float(body["gap"]) - offset.length()
		if depth > 0.0:
			push += (offset.normalized() if offset.length_squared() > 0.01 else Vector2.UP) * depth
	if push == Vector2.ZERO:
		return
	var span: float = minf(push.length(), SHOVE_SPEED * delta)
	for turn: float in SHOVE_TURNS:
		var way: Vector2 = push.normalized().rotated(turn * PI)
		if _walkable(global_position + way * (span + WALL_PROBE)):
			global_position += way * span
			_note_motion(way * span)
			return

## 这一点能不能站；没有地面网格的房间不限制。
func _walkable(point: Vector2) -> bool:
	return _routes == null or bool(_routes.call("is_open", point))

## 碎骨节点；在场才返回。
func _skull() -> Node2D:
	for value: Variant in squad_manager.get("members") as Array:
		var member: Node2D = value as Node2D
		if is_instance_valid(member) and member.get("role_id") == "skullshatterer":
			return member
	return null

## 当前主控。
func _controlled() -> Node2D:
	var members: Array = squad_manager.get("members") as Array
	var index: int = int(squad_manager.get("controlled_index"))
	return members[index] as Node2D if index >= 0 and index < members.size() else null

## 正在救的人继续救，不被后倒地的人打断；有站立队员接手时放手。空闲时优先碎骨，其次最近的倒地队员。
func _refresh_rescue_target(skull: Node2D) -> void:
	if is_instance_valid(_rescue_target) and _rescue_target.get("is_downed") == true and squad_manager.call("rescue_helper", _rescue_target) == null:
		return
	_rescue_target = null
	if skull.get("is_downed") == true and squad_manager.call("rescue_helper", skull) == null:
		_rescue_target = skull
		return
	var best: float = INF
	for value: Variant in squad_manager.get("members") as Array:
		var member: Node2D = value as Node2D
		if not is_instance_valid(member) or member.get("is_downed") != true or squad_manager.call("rescue_helper", member) != null:
			continue
		var distance: float = global_position.distance_squared_to(member.global_position)
		if distance < best:
			best = distance
			_rescue_target = member

## 她是否正守在这名倒地队员身边读条。
func can_rescue(member: Node2D) -> bool:
	return not is_carried() and member == _rescue_target and global_position.distance_to(member.global_position) <= RESCUE_RADIUS

## 道具仍可领取、主控用得上且主控没有近到能自己捡。
func _pickup_valid(pickup: Pickup, leader: Node2D) -> bool:
	if pickup.is_queued_for_deletion() or pickup.config == null or pickup.has_meta(&"misha_returned"):
		return false
	var player: Player = leader as Player
	if player == null or not pickup.available_to_carry() or not pickup.useful_for(player):
		return false
	return leader.global_position.distance_to(pickup.global_position) > PICKUP_LEADER_RADIUS

## 搜索半径内最近的可拾取道具。
func _find_pickup(leader: Node2D) -> Pickup:
	var result: Pickup = null
	var best: float = PICKUP_RADIUS * PICKUP_RADIUS
	for node: Node in get_tree().get_nodes_in_group(&"pickup"):
		var pickup: Pickup = node as Pickup
		if pickup == null or not _pickup_valid(pickup, leader):
			continue
		var distance: float = global_position.distance_squared_to(pickup.global_position)
		if distance < best:
			best = distance
			result = pickup
	return result

## 到手就捡起，走到主控身边就交付。
func _resolve_carry(growth: int) -> void:
	if growth < MishaState.LEVEL_PICKUP:
		return
	if carried_config == null:
		if is_instance_valid(_pickup_target) and global_position.distance_to(_pickup_target.global_position) <= PICKUP_REACH:
			carried_config = _pickup_target.carry_away()
			_pickup_target = null
		return
	var leader: Player = _controlled() as Player
	if leader == null or global_position.distance_to(leader.global_position) > DELIVER_REACH:
		return
	if leader.apply_pickup(carried_config):
		supply_delivered.emit()
	else:
		_drop_carried()
	carried_config = null

## 交不出去的道具放回地上，不再重复去捡。
func _drop_carried() -> void:
	if carried_config == null or not is_instance_valid(_room):
		return
	var pickup: Pickup = PICKUP_SCENE.instantiate() as Pickup
	pickup.config = carried_config
	pickup.set_meta(&"misha_returned", true)
	_room.add_child(pickup)
	pickup.global_position = global_position
	carried_config = null

## 低频榴弹：只在碎骨站立时开火，救援读条时腾不出手；弹体算作碎骨打出。
func _update_fire(growth: int, skull: Node2D, delta: float) -> void:
	_fire_left = maxf(0.0, _fire_left - delta)
	if _aiming():
		_advance_aim(skull, delta)
		return
	if growth < MishaState.LEVEL_GRENADE or _fire_left > 0.0 or skull.get("is_downed") == true or _kneeling():
		return
	var target: Node2D = _fire_target()
	if target == null:
		return
	_aim_direction = global_position.direction_to(target.global_position)
	if absf(_aim_direction.x) > 0.01:
		_facing = signf(_aim_direction.x)
	_aim_elapsed = 0.0
	_fire_left = FIRE_INTERVAL

## 推进举炮动作，到点打出榴弹。
func _advance_aim(skull: Node2D, delta: float) -> void:
	var before: float = _aim_elapsed
	_aim_elapsed += delta
	if before < FIRE_AT and _aim_elapsed >= FIRE_AT and skull.get("is_downed") != true:
		var muzzle: Vector2 = global_position + _gun_point(SKULL_VISUAL.LAUNCHER_MUZZLE, LAUNCHER_RECOIL)
		skull.call("fire_misha_grenade", muzzle, _aim_direction)
		COMBAT_FEEDBACK.release(self, _aim_direction, 0, true, false, muzzle, COMBAT_FEEDBACK.Weapon.SUPPORT)
		_recoil_left = RECOIL_SECONDS
	if _aim_elapsed >= AIM_SECONDS:
		_aim_elapsed = -1.0

## 是否正举着炮。
func _aiming() -> bool:
	return _aim_elapsed >= 0.0

## 是否正跪在倒地队员身边。
func _kneeling() -> bool:
	return is_instance_valid(_rescue_target) and can_rescue(_rescue_target)

## 射程内视线通畅的最近敌人。
func _fire_target() -> Node2D:
	var result: Node2D = null
	var best: float = FIRE_RANGE * FIRE_RANGE
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var enemy: Node2D = node as Node2D
		if enemy == null or enemy.get("is_dead") == true or enemy.is_in_group(&"chapter4_support") or not enemy.is_visible_in_tree():
			continue
		if enemy.has_method(&"is_stealthed") and bool(enemy.call(&"is_stealthed")):
			continue
		var distance: float = global_position.distance_squared_to(enemy.global_position)
		if distance >= best:
			continue
		if space.intersect_ray(PhysicsRayQueryParameters2D.create(global_position, enemy.global_position, 1)).is_empty():
			best = distance
			result = enemy
	return result

## 是否正被队长带走。
func is_carried() -> bool:
	return _carrier != null and is_instance_valid(_carrier.get_ref())

## 被队长掳走：手上的道具掉落，所有行为停止。
func begin_carried(captain: Node2D) -> void:
	_drop_carried()
	_rescue_target = null
	_pickup_target = null
	_aim_elapsed = -1.0
	_path.clear()
	_carrier = weakref(captain)
	_carrier_last = captain.global_position

## 队长被击杀：原地放下，恢复行动。
func end_carried() -> void:
	_carrier = null

## 被拖在队长身后，面朝队长，抬起的手正对着他。
func _follow_carrier() -> void:
	var captain: Node2D = _carrier.get_ref() as Node2D
	var travel: float = captain.global_position.x - _carrier_last.x
	_carrier_last = captain.global_position
	if absf(travel) > 0.01:
		_facing = signf(travel)
	global_position = captain.global_position + Vector2(-_facing * CARRY_OFFSET, -2.0)

## 被带出蓝门，本局离队。
func vanish() -> void:
	if is_instance_valid(squad_manager):
		squad_manager.set("misha", null)
	queue_free()

## 按当前行为选动作：侧向动作只画了朝右，朝左翻转；举炮帧跟随开火时机。
func _update_pose() -> void:
	var action: StringName = &"idle_" + _direction_name()
	var mirrored: bool = _facing < 0.0
	if is_carried():
		action = &"dragged"
	elif _kneeling():
		action = &"rescue"
		mirrored = _rescue_target.global_position.x < global_position.x
	elif _aiming():
		action = &"aim"
	elif _moving:
		action = &"walk_" + _direction_name()
	_sprite.flip_h = mirrored and (action == &"dragged" or action == &"rescue" or action == &"aim")
	if action == &"aim":
		_sprite.animation = action
		_sprite.pause()
		_sprite.frame = 0 if _aim_elapsed < FIRE_AT else (1 if _aim_elapsed < FIRE_AT + RECOIL_SECONDS else 2)
	elif _sprite.animation != action or not _sprite.is_playing():
		## 四向走路均为八帧，转弯时沿用脚步，避免绕行时反复迈同一条腿。
		var keep_step: bool = str(action).begins_with("walk_") and str(_sprite.animation).begins_with("walk_")
		var previous_frame: int = _sprite.frame
		var previous_progress: float = _sprite.frame_progress
		_sprite.play(action)
		if keep_step:
			_sprite.set_frame_and_progress(previous_frame, previous_progress)
	_update_breath(str(action).begins_with("idle"))

## 原地轻微伸缩呼吸，脚底不动；与三人组同周期同幅度。
func _update_breath(idle: bool) -> void:
	_idle_clock = fmod(_idle_clock + get_physics_process_delta_time(), BREATH_SECONDS) if idle else 0.0
	var breath: float = 1.0 + sin(_idle_clock * TAU / BREATH_SECONDS) * BREATH_DEPTH if idle else 1.0
	_sprite.scale.y = SPRITE_SCALE * breath
	_sprite.position.y = FOOT_Y - FOOT_TEXELS * _sprite.scale.y

## 移动方向对应的四向名。
func _direction_name() -> String:
	if absf(_heading.x) >= absf(_heading.y):
		return "right" if _heading.x > 0.0 else "left"
	return "down" if _heading.y > 0.0 else "up"

## 以举炮帧的手为支点，向左时翻转炮身，炮口跟随真实射击角度。
func _gun_hand() -> Vector2:
	return Vector2(AIM_HAND.x * _facing, AIM_HAND.y)

## 发射点和闪光都与贴图的炮口对齐。
func _gun_point(texture_point: Vector2, recoil: float = 0.0) -> Vector2:
	var local: Vector2 = SKULL_VISUAL.launcher_offset(texture_point, LAUNCHER_SIZE_FACTOR)
	local = Vector2(local.x + recoil, local.y * _facing)
	return (_gun_hand() + local.rotated(_aim_direction.angle())).round()

## 头顶道具图标和举炮动作，后坐在收招帧前平滑落回握点。
func _draw() -> void:
	if carried_config != null:
		_draw_held()
	if not _aiming():
		return
	var recoil: float = LAUNCHER_RECOIL * smoothstep(0.0, RECOIL_SECONDS, _recoil_left)
	var angle: float = _aim_direction.angle()
	var origin: Vector2 = _gun_hand() + Vector2(recoil, 0.0).rotated(angle)
	draw_set_transform(origin, angle, Vector2(1.0, _facing))
	draw_texture_rect(SKULL_VISUAL.LAUNCHER, SKULL_VISUAL.launcher_rect(LAUNCHER_SIZE_FACTOR), false)
	draw_set_transform(Vector2.ZERO)
	draw_rect(Rect2(_gun_hand() - Vector2.ONE, Vector2(2.0, 2.0)), Color("4b434d"))

## 手上的道具顶在头上，比画在手边更容易看清。
func _draw_held() -> void:
	var texture: Texture2D = carried_config.icon_texture
	if texture == null:
		draw_rect(Rect2(-HELD_EDGE * 0.5, HELD_TOP, HELD_EDGE, HELD_EDGE), Color("f3ca64"))
		return
	var size: Vector2 = texture.get_size() * (HELD_EDGE / maxf(texture.get_width(), texture.get_height()))
	draw_texture_rect(texture, Rect2(Vector2(-size.x * 0.5, HELD_TOP), size), false)
