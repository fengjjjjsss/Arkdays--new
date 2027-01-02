## ===== 友军百夫长技能：地火、回旋斩、三道旋风（旋风短暂裹挟敌方） =====
## 审计结论：第三层敌方百夫长的危险体只结算玩家组，且会登记为我方AI躲避的危险源，不能改阵营直接复用；
## 友军版借用同一套像素特效（插地火柱、火焰旋风），判定与伤害全部只作用于敌方，不进 chapter3_hazard 组。
## 地火：射程内至多两名敌人脚下锁点，短暂延时后喷发（不画地面预警圈）；回旋斩：近身敌人时原地旋身一圈；
## 三道旋风：扇形放出三道直行旋风，卷到的普通敌方单位被眩晕并随旋风带走约0.6秒（Boss、堡垒、载具与台上单位只受伤不带走）。
## 节奏随战斗物理帧推进（暂停冻结）；不掉落、不写击败统计。
extends Node

const PILLAR_FX: PixelFxPreset = preload("res://resources/fx/pixel/centurion_pillar.tres")
const TORNADO_FX: PixelFxPreset = preload("res://resources/fx/pixel/centurion_tornado.tres")
const FIRE_FIRST: float = 2.0 ## 入场后首次地火。
const FIRE_INTERVAL: float = 10.0 ## 地火间隔。
const FIRE_RANGE: float = 150.0 ## 地火选点射程。
const FIRE_TARGETS: int = 2 ## 一次地火的火柱数。
const FIRE_WARNING: float = 0.6 ## 地火锁点到喷发的延时（只计时，不显示预警）。
const FIRE_RADIUS: float = 16.0 ## 地火伤害半径。
const FIRE_DAMAGE: float = 2.0 ## 地火法术伤害。
const SPIN_FIRST: float = 1.0 ## 入场后首次回旋斩。
const SPIN_INTERVAL: float = 7.0 ## 回旋斩间隔。
const SPIN_TRIGGER: float = 30.0 ## 有敌人进入此距离才起手。
const SPIN_RADIUS: float = 34.0 ## 回旋斩半径。
const SPIN_SECONDS: float = 0.45 ## 旋身持续。
const SPIN_DAMAGE: float = 2.5 ## 回旋斩物理伤害（每名敌人一次）。
const WIND_FIRST: float = 4.0 ## 入场后首次旋风。
const WIND_INTERVAL: float = 15.0 ## 旋风间隔。
const WIND_RANGE: float = 170.0 ## 旋风索敌距离。
const WIND_COUNT: int = 3 ## 旋风道数。
const WIND_SPREAD: float = 22.0 ## 相邻旋风夹角（度）。
const WIND_SPEED: float = 70.0 ## 旋风直行速度。
const WIND_LIFE: float = 2.6 ## 旋风存续。
const WIND_RADIUS: float = 11.0 ## 旋风判定半径。
const WIND_CARRY: float = 0.6 ## 裹挟时长（秒）。
const WIND_DAMAGE: float = 1.0 ## 卷入时法术伤害。

var _leader: WeakRef = null ## 百夫长本体。
var _fire_left: float = FIRE_FIRST ## 下次地火倒计时。
var _spin_left: float = SPIN_FIRST ## 下次回旋斩倒计时。
var _wind_left: float = WIND_FIRST ## 下次旋风倒计时。
var fires: int = 0 ## 已施放地火次数（测试）。
var spins: int = 0 ## 已施放回旋斩次数（测试）。
var winds: int = 0 ## 已施放旋风次数（测试）。
var carried: int = 0 ## 被旋风带走的敌方单位累计（测试）。

## 绑定编队，记录本体（battle 参数保留给调用方，技能不需要战场接口）。
func setup(unit: Chapter4Unit, _battle: Node) -> void:
	for member: Enemy in unit.members:
		var actor: Chapter4Actor = member as Chapter4Actor
		if actor != null and actor.actor_data.actor_id == "support_sarkaz_centurion":
			_leader = weakref(member)
			break

## 随战斗物理帧推进三项冷却；眩晕或上台时不施法、冷却照走。
func _physics_process(delta: float) -> void:
	var leader: Chapter4Actor = _leader.get_ref() as Chapter4Actor if _leader != null else null
	if leader == null or not is_instance_valid(leader) or leader.is_dead:
		return
	_fire_left = maxf(0.0, _fire_left - delta)
	_spin_left = maxf(0.0, _spin_left - delta)
	_wind_left = maxf(0.0, _wind_left - delta)
	if leader.status.is_stunned() or leader.on_platform:
		return
	## 技能都在冷却时不扫描与排序全场敌人。
	if _spin_left > 0.0 and _wind_left > 0.0 and _fire_left > 0.0:
		return
	var hostiles: Array[Node2D] = _hostiles(leader.global_position, WIND_RANGE)
	if hostiles.is_empty():
		return
	if _spin_left <= 0.0 and leader.global_position.distance_to(hostiles[0].global_position) <= SPIN_TRIGGER:
		_spin_left = SPIN_INTERVAL
		_spin(leader)
	elif _wind_left <= 0.0:
		_wind_left = WIND_INTERVAL
		_winds(leader, hostiles[0])
	elif _fire_left <= 0.0 and leader.global_position.distance_to(hostiles[0].global_position) <= FIRE_RANGE:
		_fire_left = FIRE_INTERVAL
		_fires(leader, hostiles)

## 半径内存活敌方，按距离由近到远。
func _hostiles(origin: Vector2, radius: float) -> Array[Node2D]:
	var found: Array[Node2D] = []
	for node: Node in get_tree().get_nodes_in_group(&"enemy"):
		var actor: Node2D = node as Node2D
		if actor == null or not AllyHazard.hostile_alive(actor) or origin.distance_to(actor.global_position) > radius:
			continue
		found.append(actor)
	found.sort_custom(func(a: Node2D, b: Node2D) -> bool: return origin.distance_squared_to(a.global_position) < origin.distance_squared_to(b.global_position))
	return found

## 地火：最近的至多两名敌人脚下各一根火柱（锁定落点，延时内不追人）。
func _fires(leader: Chapter4Actor, hostiles: Array[Node2D]) -> void:
	fires += 1
	_pose(leader, hostiles[0].global_position)
	for index: int in range(mini(FIRE_TARGETS, hostiles.size())):
		if leader.global_position.distance_to(hostiles[index].global_position) <= FIRE_RANGE:
			_spawn(leader, "fire", hostiles[index].global_position, Vector2.RIGHT)

## 回旋斩：以本体为圆心旋身一圈，跟随本体移动。
func _spin(leader: Chapter4Actor) -> void:
	spins += 1
	_pose(leader, leader.global_position + Vector2.RIGHT)
	_spawn(leader, "spin", leader.global_position, Vector2.RIGHT)

## 三道旋风：朝最近敌人扇形放出。
func _winds(leader: Chapter4Actor, target: Node2D) -> void:
	winds += 1
	_pose(leader, target.global_position)
	var heading: Vector2 = leader.global_position.direction_to(target.global_position)
	if heading.is_zero_approx():
		heading = Vector2.RIGHT
	for index: int in range(WIND_COUNT):
		var angle: float = deg_to_rad(WIND_SPREAD * (float(index) - float(WIND_COUNT - 1) * 0.5))
		_spawn(leader, "wind", leader.global_position + heading.rotated(angle) * 10.0, heading.rotated(angle))

## 施法动作：朝向目标播放一次挥剑。
func _pose(leader: Chapter4Actor, toward: Vector2) -> void:
	var sprite: AnimatedSprite2D = leader.animated_sprite
	if sprite == null or sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(&"attack"):
		return
	var right: bool = toward.x > leader.global_position.x
	sprite.flip_h = right if leader.actor_data.attack_faces_left else not right
	sprite.stop()
	sprite.play(&"attack")

## 危险体挂在房间根（编队的父节点），本体死亡后已放出的技能照常结束。
func _spawn(leader: Chapter4Actor, kind: String, origin: Vector2, heading: Vector2) -> void:
	var room: Node = leader.get_parent().get_parent() if leader.get_parent() != null else null
	if room == null:
		return
	var hazard: AllyHazard = AllyHazard.new()
	hazard.kind = kind
	hazard.leader = weakref(leader)
	hazard.direction = heading.normalized()
	hazard.owner_skill = weakref(self)
	room.add_child(hazard)
	hazard.global_position = origin

## ===== 友军技能危险体 =====
class AllyHazard extends Node2D:
	var kind: String = "fire" ## fire / spin / wind。
	var leader: WeakRef = null ## 施法者（回旋斩跟随、Boss受伤来源）。
	var owner_skill: WeakRef = null ## 统计回写。
	var direction: Vector2 = Vector2.RIGHT ## 旋风行进方向。
	var _elapsed: float = 0.0 ## 存续时钟。
	var _hit: Dictionary = {} ## 实例ID -> true，每个技能对每名敌人只结算一次。
	var _carry: Array[Dictionary] = [] ## {ref, left, phase}：正被裹挟的敌人。
	var _fx: PixelFxEffect = null ## 旋风着色器火柱。
	var _query: PhysicsShapeQueryParameters2D = null ## 旋风撞墙查询（复用）。

	## 层级压在角色之上；旋风挂持续火柱特效。
	func _ready() -> void:
		z_index = PixelFxLayer.STRIKE_Z if kind == "spin" else 9
		if kind == "wind":
			_fx = PixelFx.attach(self, TORNADO_FX, WIND_RADIUS, &"soft")
		queue_redraw()

	## 推进各技能；结束时放下仍被裹挟的敌人。
	func _physics_process(delta: float) -> void:
		_elapsed += delta
		if kind == "fire":
			if _elapsed >= FIRE_WARNING and not _hit.has(0):
				_hit[0] = true
				PixelFx.spawn(self, PILLAR_FX, global_position, FIRE_RADIUS)
				for actor: Node2D in _in_radius(FIRE_RADIUS):
					AllyHazard.hurt(actor, FIRE_DAMAGE, &"spell", leader)
			if _elapsed >= FIRE_WARNING + 0.25:
				queue_free()
		elif kind == "spin":
			var source: Node2D = leader.get_ref() as Node2D if leader != null else null
			if source != null and is_instance_valid(source):
				global_position = source.global_position
			for actor: Node2D in _in_radius(SPIN_RADIUS):
				if not _hit.has(actor.get_instance_id()):
					_hit[actor.get_instance_id()] = true
					AllyHazard.hurt(actor, SPIN_DAMAGE, &"direct", leader)
			if _elapsed >= SPIN_SECONDS:
				queue_free()
		else:
			_step_wind(delta)
		queue_redraw()

	## 旋风直行撞墙即散；卷入可裹挟的敌人，带着走到时长结束。
	func _step_wind(delta: float) -> void:
		var motion: Vector2 = direction * WIND_SPEED * delta
		var fraction: float = _wall_fraction(motion)
		global_position += motion * fraction
		if is_instance_valid(_fx):
			_fx.drive(_elapsed, 0.75)
		for actor: Node2D in _in_radius(WIND_RADIUS + 4.0):
			if _hit.has(actor.get_instance_id()):
				continue
			_hit[actor.get_instance_id()] = true
			AllyHazard.hurt(actor, WIND_DAMAGE, &"spell", leader)
			if AllyHazard.carryable(actor) and AllyHazard.hostile_alive(actor):
				(actor as Enemy).status.apply_stun(WIND_CARRY + 0.15)
				_carry.append({"ref": weakref(actor), "left": WIND_CARRY, "phase": float(_carry.size()) * 2.1})
				var skill: Node = owner_skill.get_ref() as Node if owner_skill != null else null
				if skill != null:
					skill.set("carried", int(skill.get("carried")) + 1)
		_move_carried(delta)
		if fraction < 0.99 or _elapsed >= WIND_LIFE:
			_carry.clear()
			queue_free()

	## 被裹挟者绕旋风中心小圈打转并随之移动；用身体碰撞移动，不穿墙。
	func _move_carried(delta: float) -> void:
		for index: int in range(_carry.size() - 1, -1, -1):
			var entry: Dictionary = _carry[index]
			var body: CharacterBody2D = (entry["ref"] as WeakRef).get_ref() as CharacterBody2D
			entry["left"] = float(entry["left"]) - delta
			if body == null or not is_instance_valid(body) or body.get("is_dead") == true or float(entry["left"]) <= 0.0:
				_carry.remove_at(index)
				continue
			var spot: Vector2 = global_position + Vector2.from_angle(_elapsed * 9.0 + float(entry["phase"])) * 5.0
			body.move_and_collide(spot - body.global_position)

	## 旋风圆形扫过的墙体比例（World 层）。
	func _wall_fraction(motion: Vector2) -> float:
		if _query == null:
			var shape: CircleShape2D = CircleShape2D.new()
			shape.radius = WIND_RADIUS * 0.5
			_query = PhysicsShapeQueryParameters2D.new()
			_query.shape = shape
			_query.collision_mask = 1
			_query.collide_with_areas = false
		_query.transform = Transform2D(0.0, global_position)
		_query.motion = motion
		var fractions: PackedFloat32Array = get_world_2d().direct_space_state.cast_motion(_query)
		return fractions[0] if not fractions.is_empty() else 1.0

	## 半径内存活敌方。
	func _in_radius(radius: float) -> Array[Node2D]:
		var found: Array[Node2D] = []
		for node: Node in get_tree().get_nodes_in_group(&"enemy"):
			var actor: Node2D = node as Node2D
			if actor != null and AllyHazard.hostile_alive(actor) and global_position.distance_to(actor.global_position) <= radius:
				found.append(actor)
		return found

	## 回旋斩剑弧；地火只在喷发时播放火柱特效、不画地面预警；旋风画面由着色器火柱负责。
	func _draw() -> void:
		if kind == "spin":
			var sweep: float = TAU * clampf(_elapsed / SPIN_SECONDS, 0.0, 1.0)
			var pose: int = 5 if sweep < TAU * 0.76 else mini(9, 7 + int((sweep / TAU - 0.76) / 0.08))
			StrikeArt.blade(self, StrikeArt.Blade.ALLY, pose, SPIN_RADIUS, sweep - PI * 0.3,
				Vector2.ZERO, Color(Color.WHITE, 0.85))
		elif kind == "wind" and not is_instance_valid(_fx):
			draw_arc(Vector2.ZERO, WIND_RADIUS, 0.0, TAU, 20, Color(0.95, 0.3, 0.15, 0.8), 2.0)

	## 敌方存活（死亡、排队释放、生命归零都不算）。
	static func hostile_alive(actor: Node2D) -> bool:
		return is_instance_valid(actor) and not actor.is_queued_for_deletion() and actor.get("is_dead") != true and (actor.get("current_hp") == null or float(actor.get("current_hp")) > 0.0)

	## 只带走普通第四/五层敌方演员：Boss、堡垒、载具与台上单位不带走。
	static func carryable(actor: Node2D) -> bool:
		if not actor is Chapter4Actor or actor.has_method("receive_boss_damage"):
			return false
		var unit: Chapter4Actor = actor as Chapter4Actor
		return not unit.on_platform and unit.actor_data != null and not unit.actor_data.actor_id in ["armored_car", "helicopter"]

	## 我方技能伤害：Boss走Boss受伤入口，编队成员走阵营受伤入口，其余敌人走通用受伤。
	static func hurt(actor: Node2D, amount: float, damage_kind: StringName, source_ref: WeakRef) -> void:
		var source: Node = source_ref.get_ref() as Node if source_ref != null else null
		if actor.has_method("receive_boss_damage"):
			actor.call("receive_boss_damage", amount, source if is_instance_valid(source) else null, damage_kind, false, 1.0)
		elif actor.has_method("take_unit_damage"):
			actor.call("take_unit_damage", amount, damage_kind, "support")
		elif actor is Enemy:
			(actor as Enemy)._take_damage(amount, null, damage_kind)
