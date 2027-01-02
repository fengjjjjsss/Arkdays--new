## ===== 战斗模式干员个人技能：一条施法通道，场上残留物由同一战斗时钟管理 =====
extends Node2D

const RICOCHET: Script = preload("res://scene/chapter5/operator_ricochet.gd")
const GRAVITY: Script = preload("res://scene/chapter5/operator_singularity.gd")
const VENT: Script = preload("res://resources/enemies/common/operator_vent.gd")
const SLASH: Script = preload("res://scene/chapter4/chapter4_slash_fx.gd")
const STATUS: Script = preload("res://scene/chapter5/operator_afflictions.gd")
const GOLD: Color = Color("ffcf66")
const RED: Color = Color("ff7054")
const MINT: Color = Color("71ffdc")
const CDS: Dictionary = {&"bank": 12.0, &"hunt": 12.0, &"survey": 16.0, &"eruption": 24.0, &"pull": 15.0, &"lift": 25.0}

var boss: OperatorBoss
var action: StringName = &"" ## 当前独占动作，空时可普攻。
var timers: Dictionary = {} ## 各自冷却，动作结束后重置。
var left: float = 0.0
var total: float = 0.0
var stage: int = 0
var lock: WeakRef = null
var center: Vector2 = Vector2.ZERO ## 已锁定位置。
var origin: Vector2 = Vector2.ZERO
var rays: Array[Vector2] = [] ## 成对的起点与终点，AI 和显示共用。
var rings: Array[Vector2] = []
var radius: float = 0.0
var width: float = 0.0
var actions_left: int = 0
var loaded: bool = false ## 无伤换弹奖励只消耗一次。
var receipt: int = 0
var swords: Array[Dictionary] = []
var retrieval: bool = false
var vents: Array[Enemy] = []
var gravity: Node2D = null
var gap: float = 0.0 ## 两次新增技能之间的喘息期。

## 世界坐标固定，施法者移动不会拖走预警和落剑。
func _ready() -> void:
	boss = get_parent() as OperatorBoss
	top_level = true
	z_index = 5
	for key: StringName in CDS:
		timers[key] = CDS[key]

## 换弹与收招硬直同样占用攻击窗口。
func occupied() -> bool:
	return action != &""

## 大招结束立即进入过载。
func reload() -> void:
	receipt = boss.damage_receipt_serial
	_begin(&"reload", 2.5, boss.global_position)

## 预警节点兼任点名和危险区接口，不额外创建常驻计时器。
func _begin(kind: StringName, seconds: float, point: Vector2, target: Node2D = null) -> void:
	action = kind
	left = seconds
	total = seconds
	center = point
	global_position = point
	origin = boss.global_position
	boss.set_meta(&"battle_busy", true)
	boss._log(String(kind))
	if kind not in [&"reload", &"recover"]:
		add_to_group(&"chapter3_hazard")
		add_to_group(&"battle_warning")
		if is_instance_valid(target):
			set_meta(&"battle_mark_id", target.get_instance_id())
		boss._play_once(&"skill", 0.4)
	queue_redraw()

## 收走一次预告的全部可见判定，连段中途不重置主冷却。
func _clear_warning() -> void:
	for group: StringName in [&"chapter3_hazard", &"battle_warning"]:
		if is_in_group(group):
			remove_from_group(group)
	if has_meta(&"battle_mark_id"):
		remove_meta(&"battle_mark_id")
	rays.clear()
	rings.clear()
	width = 0.0
	radius = 0.0
	queue_redraw()

## 正常结束或眩晕取消，避免解除控制后立即重发。
func _end(recovery: float = 0.0) -> void:
	_clear_warning()
	if CDS.has(action):
		timers[action] = CDS[action]
	if action == &"eruption":
		for vent: Enemy in vents:
			if boss._alive(vent):
				vent.set("glowing", false)
	action = &""
	lock = null
	gap = 0.9
	if recovery > 0.0:
		_begin(&"recover", recovery, boss.global_position)
	else:
		boss.set_meta(&"battle_busy", boss._personal_busy())

## 冷却随战斗推进；定向技能仅在合法目标、可用攻击窗口才开始。
func advance(delta: float, stunned: bool) -> void:
	gap -= delta
	for key: StringName in timers:
		timers[key] = float(timers[key]) - delta
	if is_instance_valid(gravity) and not gravity.is_queued_for_deletion():
		gravity.call("step", delta)
	if not vents.is_empty():
		_step_vents(delta, stunned)
	if not swords.is_empty():
		for index: int in range(swords.size() - 1, -1, -1):
			swords[index].life -= delta
			if swords[index].life <= 0.0:
				swords.remove_at(index)
		queue_redraw()
	if occupied():
		if stunned and action not in [&"reload", &"recover"]:
			_end()
			return
		left -= delta
		queue_redraw()
		if left <= 0.0001:
			_resolve()
		return
	if stunned or boss.is_attack_suppressed() or boss._reserved() or boss._personal_busy() or not boss._shots.is_empty():
		return
	if boss._dash_left > 0.0 or boss._swing_elapsed >= 0.0:
		return
	var target: Node2D = boss.current_target()
	if not boss._alive(target) or (target is Player and not boss._can_target(target as Player)):
		return
	if retrieval and _retrieve(target):
		return
	if gap > 0.0 or boss.skill_phase == &"ready":
		return
	var distance: float = boss.global_position.distance_to(target.global_position)
	match boss.data.boss_id:
		"exusiai":
			if timers.bank <= 0.0 and distance <= 240.0:
				actions_left = 4 if loaded else 3
				loaded = false
				_bank(target)
		"texas":
			if timers.hunt <= 0.0:
				var prey: Node2D = _isolated()
				if prey != null:
					lock = weakref(prey)
					stage = 0
					_hunt(prey)
		"eyjafjalla":
			if timers.eruption <= 0.0 and boss.current_hp <= boss.max_hp * 0.5:
				_eruption()
			elif timers.survey <= 0.0:
				_survey()
		"angelina":
			if distance > 230.0 or is_instance_valid(gravity):
				return
			if timers.lift <= 0.0:
				_begin(&"lift", 1.5, target.global_position, target)
				rings.append(center)
				radius = 88.0
			elif timers.pull <= 0.0:
				var forward: Vector2 = (target as CharacterBody2D).velocity.normalized() if target is CharacterBody2D else Vector2.ZERO
				if forward.is_zero_approx():
					forward = target.global_position.direction_to(boss.global_position)
				_begin(&"pull", 0.75, target.global_position + forward * 24.0, target)
				rings.append(center)
				radius = GRAVITY.RADIUS

## 仅锁定后的几何参与命中；下一段需要重新预警。
func _resolve() -> void:
	match action:
		&"reload":
			loaded = receipt == boss.damage_receipt_serial
		&"bank":
			for i: int in range(3):
				_shot(origin, origin.direction_to(center).rotated((i - 1) * 0.22), true, 140.0)
			actions_left -= 1
			_clear_warning()
			if actions_left > 0 and boss._alive(boss.current_target()):
				_bank(boss.current_target())
				return
		&"hunt":
			_slash()
			stage += 1
			var prey: Node2D = lock.get_ref() as Node2D
			_clear_warning()
			if stage < 3 and boss._alive(prey) and not boss._elevated(prey):
				_hunt(prey)
				return
			_end(0.75)
			return
		&"retrieve":
			_retrieve_hit()
			_end(0.45)
			return
		&"survey":
			_spawn_vents()
		&"eruption":
			_radial(origin, 8)
			for vent: Enemy in vents:
				if boss._alive(vent):
					_radial(vent.global_position, 4)
			_retire_vents()
		&"pull":
			singularity(center)
		&"lift":
			for actor: CharacterBody2D in GRAVITY.ground_units(get_tree(), center, radius):
				STATUS.apply_airborne(actor, 2.0, boss.get_parent())
				OperatorBossFx.burst(boss, &"muzzle_wind", actor.global_position, Vector2.UP, 0.3)
	_end()

## 发射复用现有狙击弹、火球的体积、伤害归因与防反。
func _shot(start: Vector2, aim: Vector2, bank: bool, speed: float) -> void:
	var bullet: RangedBullet = (RICOCHET.new() if bank else boss.PROJECTILE.new()) as RangedBullet
	bullet.speed = speed
	bullet.call("configure", &"sniper" if bank else &"fire", 1.5 if bank else 4.0, 350.0 if bank else 200.0)
	bullet.set("shooter_ref", weakref(boss))
	bullet.setup(aim, 1.5)
	bullet.damage_kind = &"projectile" if bank else &"spell"
	boss.get_parent().add_child(bullet)
	bullet.global_position = start
	boss.shots_fired += 1
	OperatorBossFx.burst(boss, &"muzzle_sniper" if bank else &"muzzle_fire", start, aim, 0.1)

## 每条弹道含两次反射，按命中法线与减速后的剩余射程绘制。
func _bank(target: Node2D) -> void:
	boss.facing = boss.global_position.direction_to(target.global_position)
	var start: Vector2 = boss._muzzle_center()
	var aim: Vector2 = start.direction_to(target.global_position)
	if aim.is_zero_approx():
		aim = Vector2.RIGHT
	_begin(&"bank", 0.65, start + aim * 20.0, target)
	origin = start
	width = 2.0
	for i: int in range(3):
		var heading: Vector2 = aim.rotated((i - 1) * 0.22)
		var point: Vector2 = start
		var distance: float = 350.0
		for segment: int in range(RICOCHET.MAX_BOUNCES + 1):
			var tip: Vector2 = point + heading * distance
			var hit: Dictionary = RICOCHET.wall(get_world_2d().direct_space_state, point, tip)
			rays.append_array([point, hit.get("position", tip)])
			if hit.is_empty() or (hit.normal as Vector2).is_zero_approx():
				break
			distance = (distance - point.distance_to(hit.position)) * RICOCHET.RETAINED_SPEED
			if distance < 0.1:
				break
			point = hit.position + hit.normal * 0.1
			heading = heading.bounce(hit.normal)

## 优先离其他队员最远的地面角色，等距时挑近的。
func _isolated() -> Node2D:
	var best: Node2D = null
	var score: float = -INF
	var players: Array[Node] = get_tree().get_nodes_in_group(&"player")
	for candidate: Node2D in players:
		if not boss._alive(candidate) or boss._elevated(candidate):
			continue
		var distance: float = boss.global_position.distance_to(candidate.global_position)
		if distance > 176.0 or not boss._line_clear(boss.global_position, candidate.global_position):
			continue
		var isolation: float = 256.0
		for peer: Node2D in players:
			if peer != candidate and boss._alive(peer):
				isolation = minf(isolation, candidate.global_position.distance_to(peer.global_position))
		if isolation - distance * 0.05 > score:
			score = isolation - distance * 0.05
			best = candidate
	return best

## 侧切、穿身、交叉剑气。每段单独锁方向，第三段显示两条相交的剑路。
func _hunt(prey: Node2D) -> void:
	var point: Vector2 = prey.global_position
	_begin(&"hunt", 0.55, point, prey)
	var aim: Vector2 = origin.direction_to(point)
	if aim.is_zero_approx():
		aim = Vector2.RIGHT
	boss.facing = aim
	width = 10.0
	if stage == 2:
		var pivot: Vector2 = origin + aim * minf(origin.distance_to(point), boss._clear_distance(origin, aim, 56.0))
		for sign_value: int in [-1, 1]:
			var line: Vector2 = aim.rotated(PI * 0.25 * sign_value)
			rays.append_array([pivot - line * boss._clear_distance(pivot, -line, 32.0), pivot + line * boss._clear_distance(pivot, line, 32.0)])
	else:
		var goal: Vector2 = point + (aim.orthogonal() * 21.0 if stage == 0 else aim * 24.0)
		var direction: Vector2 = origin.direction_to(goal)
		rays.append_array([origin, origin + direction * boss._clear_distance(origin, direction, minf(origin.distance_to(goal), 135.0))])

## 实体扫掠，穿过队员和支援兵，遇墙和高台立即停下。
func _rush(point: Vector2) -> void:
	boss.collision_mask = boss.DIVE_MASK
	boss.move_and_collide(point - boss.global_position)
	boss.collision_mask = boss.BODY_MASK
	boss._play_once(&"attack", 0.4)
	SLASH.spawn(boss, boss.facing, 30.0, GOLD, 0.23)

## 剑路距离共用于预警与结算，交叉点只命中一次。
func _on_path(point: Vector2, pad: float) -> bool:
	for i: int in range(0, rays.size(), 2):
		var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(point, rays[i], rays[i + 1])
		if point.distance_to(nearest) <= width + pad:
			return true
	return false

## 斩击命中沿真实路径判定，并再次检查墙体。
func _slash() -> void:
	if stage < 2:
		_rush(rays[1])
		rays[1] = boss.global_position
	else:
		boss._play_once(&"attack")
	for i: int in range(0, rays.size(), 2):
		var streak: Line2D = Line2D.new()
		streak.width = 3.0
		streak.default_color = GOLD if stage < 2 else Color.WHITE
		streak.points = PackedVector2Array([rays[i], rays[i + 1]])
		streak.top_level = true
		add_child(streak)
		var fade: Tween = streak.create_tween()
		fade.tween_property(streak, "modulate:a", 0.0, 0.24)
		fade.tween_callback(streak.queue_free)
	for unit: Node2D in boss.ally_units():
		if not boss._elevated(unit) and _on_path(unit.global_position, 3.0) and boss._line_clear(boss.global_position, unit.global_position):
			boss._hit_unit(unit, 2.5 if stage == 2 else 1.5, &"spell" if stage == 2 else &"direct")

## 两批剑雨共享一次拔剑机会。
func new_rain() -> void:
	swords.clear()
	retrieval = true

## 在真实落剑点留剑，近乎重叠的落点只留一把。
func leave_sword(point: Vector2) -> void:
	if swords.size() >= 6 or not _ground(point, 3.0):
		return
	for sword: Dictionary in swords:
		if point.distance_to(sword.point) < 6.0:
			return
	swords.append({"point": point, "life": 5.0})

## 只选择能直达、余时足够、靠近目标的剑。
func _retrieve(target: Node2D) -> bool:
	var best: Dictionary = {}
	var distance: float = 50.0
	for sword: Dictionary in swords:
		var point: Vector2 = sword.point
		if sword.life < 0.8 or point.distance_to(target.global_position) >= distance:
			continue
		var offset: Vector2 = point - boss.global_position
		if offset.length() > 220.0 or boss._clear_distance(boss.global_position, offset.normalized(), offset.length()) + 0.1 < offset.length():
			continue
		distance = point.distance_to(target.global_position)
		best = sword
	if best.is_empty():
		return false
	retrieval = false
	_begin(&"retrieve", 0.8, best.point, target)
	boss.facing = origin.direction_to(center)
	radius = 34.0
	rings.append(center)
	return true

## 路被新障碍挡住时取消拔剑，不隔墙结算。
func _retrieve_hit() -> void:
	_rush(center)
	if boss.global_position.distance_to(center) > 4.0:
		return
	for sword: Dictionary in swords:
		if sword.point == center:
			swords.erase(sword)
			break
	SLASH.spawn(boss, -boss.facing, radius, GOLD, 0.25)
	for unit: Node2D in boss.ally_units():
		if not boss._elevated(unit) and center.distance_to(unit.global_position) <= radius and boss._line_clear(center, unit.global_position):
			boss._hit_unit(unit, 2.0, &"direct")

## 校验地图边界、实心格和动态碰撞，支持没有瓦片层的练习场。
func _ground(point: Vector2, size: float) -> bool:
	if boss._uses_ground_routes():
		var grid: AStarGrid2D = boss._ground_routes.get("grid") as AStarGrid2D
		var ground_ref: WeakRef = boss._ground_routes.get("_ground") as WeakRef
		var ground: TileMapLayer = ground_ref.get_ref() as TileMapLayer if ground_ref != null else null
		if grid != null and ground != null:
			var cell: Vector2i = ground.local_to_map(ground.to_local(point))
			if not grid.is_in_boundsv(cell) or grid.is_point_solid(cell):
				return false
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = size
	query.shape = shape
	query.transform = Transform2D(0.0, point)
	query.collision_mask = 1 | 16
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()

## 三个方位分别向内外探查，不允许墙内生成或装置重叠。
func _survey() -> void:
	_begin(&"survey", 1.0, boss.global_position)
	radius = 10.0
	for i: int in range(3):
		for j: int in range(24):
			var angle: float = i * TAU / 3.0 + ((j % 8) - 3.5) * 0.21
			var point: Vector2 = origin + Vector2.from_angle(angle) * [56.0, 32.0, 80.0][j / 8]
			if not _ground(point, 9.0) or not boss._line_clear(origin, point) or _next_to_vent(point):
				continue
			rings.append(point)
			break

## 狭窄地图各扇区边缘可能相邻，预留装置之间可读的间隔。
func _next_to_vent(point: Vector2) -> bool:
	for other: Vector2 in rings:
		if point.distance_to(other) < 22.0:
			return true
	return false

## 旧火山口被新一轮取代；挂在技能节点下以便换房同步回收。
func _spawn_vents() -> void:
	_retire_vents()
	for point: Vector2 in rings:
		if not _ground(point, 9.0):
			continue
		var vent: Enemy = (load(EnemyPaths.scene_path("enemy")) as PackedScene).instantiate() as Enemy
		vent.set_script(VENT)
		vent.top_level = true
		vent.position = point
		add_child(vent)
		vents.append(vent)
		OperatorBossFx.burst(boss, &"hit_fire", point, Vector2.UP, 0.2)

## 火山口独立缓射；爆发预警阶段停射，摧毁后立即失效。
func _step_vents(delta: float, stunned: bool) -> void:
	for i: int in range(vents.size() - 1, -1, -1):
		var vent: Enemy = vents[i]
		if not boss._alive(vent):
			vents.remove_at(i)
			if action == &"eruption":
				_erupt_lines()
			continue
		if action == &"eruption" or boss._reserved():
			continue
		var delay: float = float(vent.get("shot_left")) - delta
		vent.set("shot_left", delay)
		if delay <= 0.0:
			vent.set("shot_left", 4.0)
			var target: Node2D = boss.current_target()
			if not stunned and boss._alive(target):
				_shot(vent.global_position, vent.global_position.direction_to(target.global_position), false, 68.0)

## 半血解锁，本体和现存火山口同时预警。
func _eruption() -> void:
	_begin(&"eruption", 2.0, boss.global_position)
	width = 4.0
	_erupt_lines()

## 破坏火山口后相应预警立即撤销。
func _erupt_lines() -> void:
	rays.clear()
	_radial(origin, 8, true)
	for vent: Enemy in vents:
		if boss._alive(vent):
			vent.set("glowing", true)
			_radial(vent.global_position, 4, true)

## 预警与齐射共用角度。
func _radial(start: Vector2, count: int, preview: bool = false) -> void:
	for i: int in range(count):
		var aim: Vector2 = Vector2.from_angle(i * TAU / count)
		if preview:
			var end: Vector2 = start + aim * 200.0
			var hit: Dictionary = get_world_2d().direct_space_state.intersect_ray(PhysicsRayQueryParameters2D.create(start, end, 1))
			rays.append_array([start, hit.get("position", end)])
		else:
			_shot(start, aim, false, 92.0)

## 熄灭不触发击杀事件。
func _retire_vents() -> void:
	for vent: Enemy in vents:
		if boss._alive(vent):
			vent._die()
	vents.clear()

## 空中集团与个人共用，一个施法者最多维持一处奇点。
func singularity(point: Vector2) -> bool:
	if is_instance_valid(gravity) and not gravity.is_queued_for_deletion():
		return false
	gravity = GRAVITY.new() as Node2D
	gravity.top_level = true
	gravity.position = point
	add_child(gravity)
	gravity.add_to_group(&"chapter3_hazard")
	return true

## 施法者死亡立即终止装置和预警。
func shutdown() -> void:
	_clear_warning()
	_retire_vents()
	if is_instance_valid(gravity):
		gravity.queue_free()
	swords.clear()
	hide()

## 危险预测只读锁定图形，避免把已撤销的剑气继续当作威胁。
func ai_danger_at(point: Vector2, motion: Vector2, horizon: float) -> float:
	var projected: Vector2 = point + motion * minf(left, horizon)
	if _on_path(projected, 5.0):
		return 1.0
	for at: Vector2 in rings:
		if projected.distance_to(at) <= radius + 4.0:
			return 1.0
	return 0.0

## 世界图形与实际判定共用几何，流动亮点指示方向；点名图标由战斗 HUD 提供。
func _draw() -> void:
	draw_set_transform(-global_position)
	var progress: float = 1.0 - clampf(left / maxf(total, 0.001), 0.0, 1.0)
	var tint: Color = MINT if action in [&"lift", &"pull"] else RED if action in [&"eruption", &"survey", &"bank"] else GOLD
	for sword: Dictionary in swords:
		var p: Vector2 = sword.point
		var chosen: bool = action == &"retrieve" and center == p
		var color: Color = Color.WHITE if chosen else Color(GOLD, minf(0.85, sword.life))
		draw_line(p, p + Vector2(0, -15), color, 2.0)
		draw_line(p + Vector2(-4, -10), p + Vector2(4, -10), color, 2.0)
		if chosen:
			draw_circle(p + Vector2(0, -7), 8 + progress * 6, Color(GOLD, 0.35))
	if action == &"reload":
		var head: Vector2 = boss.global_position + Vector2(0, -34)
		draw_rect(Rect2(head - Vector2(11, 4), Vector2(22, 8)), Color("432733"))
		for i: int in range(5):
			draw_rect(Rect2(head + Vector2(i * 4 - 9, -2), Vector2(2, 4)), GOLD if progress * 5 > i else RED)
		draw_arc(boss.global_position, 15, -PI / 2, TAU * progress - PI / 2, 32, RED, 2)
	if action == &"retrieve":
		draw_dashed_line(origin, center, GOLD, 1, 5)
	for i: int in range(0, rays.size(), 2):
		var start: Vector2 = rays[i]
		var end: Vector2 = rays[i + 1]
		draw_line(start, end, Color(tint, 0.12 + progress * 0.1), width * 2.0)
		draw_dashed_line(start, end, Color(tint, 0.8), 1, 5)
		draw_circle(start.lerp(end, progress), 2, Color.WHITE)
	for point: Vector2 in rings:
		draw_circle(point, radius, Color(tint, 0.12))
		draw_arc(point, radius, 0, TAU, 64, tint, 1.0)
		draw_arc(point, radius * (1.0 - progress), 0, TAU, 64, Color(tint, 0.65), 1.0)
		if action == &"lift":
			for i: int in range(8):
				var tip: Vector2 = point + Vector2.from_angle(TAU * i / 8) * 57.0 - Vector2(0, progress * 14)
				draw_polyline(PackedVector2Array([tip + Vector2(-4, 4), tip, tip + Vector2(4, 4)]), MINT, 2.0)
