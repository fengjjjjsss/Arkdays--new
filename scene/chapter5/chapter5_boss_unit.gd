## ===== 第五层完整Boss集团：普通护卫与真实Boss共享编队生命周期 =====
extends Chapter4Unit
class_name Chapter5BossUnit

var boss: Enemy = null ## 真实Boss实体，独立生命不与护卫共享。
var command: Node2D ## 集团技调度，不挂入单人空降编制。
var orbit_angle: float = 0.0 ## 精英猎犬持续环绕德克萨斯的相位。
var _hound_slots: Dictionary = {} ## 稳定猎犬槽位，不因伤亡重排。
var _owned_effects: Array[Node2D] = [] ## 放在房间世界空间的来源技能。
var _guard_base_speeds: Dictionary = {} ## 护卫实例ID -> 原始移速；配置已复制为实例独有，首领阵亡后恢复。
const NEAR_SEARCH: float = 192.0 ## 成员落位先在此半径内的连通格中找最近净空点。
const GUARD_SPEED_MARGIN: float = 1.15 ## 护卫至少比首领当前移速快15%，掉队后能追上收拢。

## 父类目录已透明委托第五层；保留所有固定名册与种子行为。
func setup(id: String, faction: String, rng_seed: int) -> void:
	super.setup(id, faction, rng_seed)

## 普通护卫沿用原生演员工厂；Boss单独走原生场景，避免把EnemyConfig强转演员配置。
func _ready() -> void:
	var full_roster: Array[String] = _roster.duplicate()
	var boss_id: String = ""
	_roster.clear()
	for id: String in full_roster:
		if Chapter5BossCatalog.is_boss_actor(id):
			boss_id = id
		else:
			_roster.append(id)
	super._ready()
	_roster = full_roster
	if boss_id.is_empty():
		return
	var packed: PackedScene = load(EnemyPaths.scene_path(Chapter5BossCatalog.scene_key(boss_id))) as PackedScene
	boss = packed.instantiate() as Enemy
	if boss_id in ["enemy_chen", "enemy_hoshiguma"]:
		boss.set_script(preload("res://resources/enemies/common/chapter5_lungmen_boss.gd"))
		boss.set("boss_role", boss_id.trim_prefix("enemy_"))
	boss.config = Chapter5BossCatalog.boss_config(boss_id)
	boss.name = "Boss_" + boss_id
	boss.set_meta(&"chapter5_boss_id", boss_id)
	boss.add_to_group(&"chapter5_aura_source")
	boss.position = Vector2.ZERO
	boss.set("_ground_routes", _routes)
	boss.set_meta(&"chapter4_unit", true)
	boss.add_to_group(&"chapter4_hostile")
	boss.connect(&"defeated", _member_defeated)
	members.push_front(boss)
	add_child(boss)
	if boss.has_method("configure_boss"):
		boss.call("configure_boss", self, 2, false)
	var hound_index: int = 0
	for member: Enemy in members:
		var actor: Chapter4Actor = member as Chapter4Actor
		if actor != null and actor.actor_data.actor_id == "c5_hound_elite":
			_hound_slots[member.get_instance_id()] = hound_index
			hound_index += 1
		if actor != null:
			## 只改本实例的配置副本，护卫提速不污染共享兵种资源。
			var data: Chapter4ActorConfig = actor.actor_data.duplicate() as Chapter4ActorConfig
			_guard_base_speeds[member.get_instance_id()] = data.move_speed
			actor.config = data
			actor.actor_data = data
	_place_members_clear()
	if RunMode.is_battle() and template_id.begins_with("c5_boss_"):
		command = preload("res://scene/chapter5/group_command.gd").new()
		add_child(command)
		command.call("setup", self, boss_id.trim_prefix("enemy_"))

## 只有真正参与齐射的成员暂缓普通武器。
func attack_gate(actor: Enemy) -> int:
	if actor.has_meta(&"group_cease"):
		return 0
	return super.attack_gate(actor)

## 外部检查阵型也不会解析Boss为Chapter4ActorConfig；Boss槽恒为编队中心。
func formation_offsets() -> Array[Vector2]:
	var full_roster: Array[String] = _roster.duplicate()
	var guard_roster: Array[String] = []
	for id: String in full_roster:
		if not Chapter5BossCatalog.is_boss_actor(id):
			guard_roster.append(id)
	_roster = guard_roster
	var guards: Array[Vector2] = super.formation_offsets()
	_roster = full_roster
	var result: Array[Vector2] = []
	var guard_index: int = 0
	for id: String in full_roster:
		if Chapter5BossCatalog.is_boss_actor(id):
			result.append(Vector2.ZERO)
		else:
			result.append(guards[guard_index])
			guard_index += 1
	return result

## 原调度维护检查点、全灭计数与编队中心；猎犬环绕时钟只在真实战斗帧推进。
## 首领自行索敌走位，编队锚点每帧贴住首领，护卫按各自槽位随首领移动而不是沿原路线走散。
func _physics_process(delta: float) -> void:
	orbit_angle = fposmod(orbit_angle + delta * 0.9, TAU)
	super._physics_process(delta)
	if _boss_alive():
		anchor_position = boss.global_position
		_sync_guard_speed()
	elif not _guard_base_speeds.is_empty():
		_restore_guard_speed()

## 首领仍在场且未阵亡。
func _boss_alive() -> bool:
	return is_instance_valid(boss) and not boss.is_dead and not boss.is_queued_for_deletion()

## 护卫移速不低于首领当前移速的1.15倍，只抬不降。
func _sync_guard_speed() -> void:
	var boss_speed: float = float(boss.call("_get_speed")) if boss.has_method("_get_speed") else boss.config.move_speed
	var wanted: float = boss_speed * GUARD_SPEED_MARGIN
	for member: Enemy in alive_members():
		var key: int = member.get_instance_id()
		if member == boss or not _guard_base_speeds.has(key):
			continue
		member.config.move_speed = maxf(float(_guard_base_speeds[key]), wanted)

## 首领阵亡后护卫恢复原速，回到普通编队战斗。
func _restore_guard_speed() -> void:
	for member: Enemy in alive_members():
		var key: int = member.get_instance_id()
		if _guard_base_speeds.has(key):
			member.config.move_speed = float(_guard_base_speeds[key])
	_guard_base_speeds.clear()

## 活着的德克萨斯身边猎犬使用独立移动目标，攻击仍保留原生近身自卫。
func is_mission_actor(actor: Node) -> bool:
	return actor.has_meta(&"group_slot") or _orbiting_hound(actor) or super.is_mission_actor(actor)

## 按编制实际猎犬数均分的稳定旋转槽持续跟随Boss，靠原生导航与碰撞走过去，不瞬移。
func mission_goal(actor: Node) -> Vector2:
	if actor.has_meta(&"group_slot"):
		return actor.get_meta(&"group_slot")
	if _orbiting_hound(actor):
		var angle: float = orbit_angle + TAU * float(_hound_slots[actor.get_instance_id()]) / (float(_hound_slots.size()) if command != null else 12.0)
		return boss.global_position + Vector2.from_angle(angle) * 64.0
	return super.mission_goal(actor)

## 首领死亡后猎犬立即恢复普通编队战斗，不阻塞最终清场。
func _orbiting_hound(actor: Node) -> bool:
	return _boss_alive() and actor != null and _hound_slots.has(actor.get_instance_id())

## 剑气与旋盾保留第五层减半点，再实时读取同房陈光环。
func boss_damage_bonus(source: Node) -> float:
	return preload("res://scene/chapter5/chapter5_boss_auras.gd").damage_bonus(source if is_instance_valid(source) else boss, &"direct")

## 禁止旋盾重复或与荆棘重叠。
func boss_effect_active(source: Node, kind: String) -> bool:
	for raw_effect: Variant in _owned_effects:
		## 已释放的特效不能赋给带类型变量，先校验再转换。
		if not is_instance_valid(raw_effect):
			continue
		var effect: Node2D = raw_effect as Node2D
		if not effect.is_queued_for_deletion() and effect.get("active") == true and effect.get("kind") == kind and effect.call("belongs_to", source):
			return true
	return false

## 只生成既有剑气/旋盾实体；放在房间以保持世界坐标和地图边界正确。
func boss_spawn_effect(source: Node, kind: String) -> Node2D:
	if not is_instance_valid(source) or source.get("is_dead") == true or kind not in ["dragon", "shield"] or boss_effect_active(source, kind):
		return null
	if kind == "shield" and float(source.get("thorns_left")) > 0.0:
		return null
	var effect: Node2D = preload("res://scene/chapter4/chapter4_boss_effect.gd").new()
	if kind == "shield":
		effect.set("lifetime", Chapter4BossRules.SHIELD_SECONDS)
	effect.set("hit_damage", Chapter4BossRules.SHIELD_DAMAGE if kind == "shield" else 2.5)
	get_parent().add_child(effect)
	_owned_effects.append(effect)
	effect.call("setup", self, source, kind)
	return effect

## 转阶段、死亡与编队释放取消来源技能，不触发任何门或额外护卫。
func boss_cancel_skills(source: Node) -> void:
	for index: int in range(_owned_effects.size() - 1, -1, -1):
		var raw_effect: Variant = _owned_effects[index]
		if not is_instance_valid(raw_effect):
			_owned_effects.remove_at(index)
			continue
		var effect: Node2D = raw_effect as Node2D
		if effect.call("belongs_to", source):
			effect.set("active", false)
			effect.queue_free()
			_owned_effects.remove_at(index)

## 开发跳波/离房同样立即清理放在房间下的技能。
func _exit_tree() -> void:
	for raw_effect: Variant in _owned_effects:
		if is_instance_valid(raw_effect):
			var effect: Node2D = raw_effect as Node2D
			effect.set("active", false)
			effect.queue_free()
	_owned_effects.clear()

## 按入口同一地面连通分量安置完整编制；真实身体和飞行净空分别检查。
func _place_members_clear() -> void:
	var connected: Dictionary = _spawn_component()
	var reserved: Array[Dictionary] = []
	for member: Enemy in members:
		var body: CollisionShape2D = member.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if body == null or body.shape == null:
			continue
		var wanted: Vector2 = member.global_position
		var radius: float = body.shape.get_rect().size.length() * 0.5
		var choices: Array[Vector2] = [wanted]
		for point: Variant in connected.values():
			if (point as Vector2).distance_squared_to(wanted) <= NEAR_SEARCH * NEAR_SEARCH:
				choices.append(point as Vector2)
		if choices.size() < 24:
			for point: Variant in connected.values():
				choices.append(point as Vector2) ## 附近空位不足才退回整片连通区，避免每名成员都对全图排序造成落地尖峰。
		if connected.is_empty():
			for ring: int in range(1, 33):
				for direction: int in range(16):
					choices.append(wanted + Vector2.from_angle(TAU * float(direction) / 16.0) * float(ring * 8))
		choices.sort_custom(func(a: Vector2, b: Vector2) -> bool: return wanted.distance_squared_to(a) < wanted.distance_squared_to(b))
		var placed: bool = false
		for candidate: Vector2 in choices:
			if not member.is_air and not connected.is_empty() and not _spawn_cell_connected(candidate, connected):
				continue
			if not _spawn_body_clear(member, body, candidate):
				continue
			var center: Vector2 = candidate + (body.global_position - member.global_position)
			var separate: bool = true
			for prior: Dictionary in reserved:
				if center.distance_to(prior["center"] as Vector2) < radius + float(prior["radius"]) + 2.0:
					separate = false
					break
			if not separate:
				continue
			member.global_position = candidate
			var actor: Chapter4Actor = member as Chapter4Actor
			if actor != null:
				actor.formation_offset = candidate - anchor_position
			reserved.append({"center":center, "radius":radius})
			placed = true
			break
		if not placed:
			push_error("[Chapter5BossUnit] no reachable clear spawn for " + str(member.name))

## 四向洪泛锁定入口所在连通分量，禁止把宽编队挪到墙另一边孤岛。
func _spawn_component() -> Dictionary:
	var result: Dictionary = {}
	if _routes == null:
		return result
	var grid: AStarGrid2D = _routes.get("grid") as AStarGrid2D
	var ground_ref: WeakRef = _routes.get("_ground") as WeakRef
	var ground: TileMapLayer = ground_ref.get_ref() as TileMapLayer if ground_ref != null else null
	if grid == null or ground == null:
		return result
	var start: Vector2i = _routes.call("nearest_open", global_position) as Vector2i
	if not grid.is_in_boundsv(start) or grid.is_point_solid(start):
		return result
	var pending: Array[Vector2i] = [start]
	result[start] = ground.to_global(ground.map_to_local(start))
	var index: int = 0
	while index < pending.size():
		var cell: Vector2i = pending[index]
		index += 1
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = cell + step
			if result.has(next) or not grid.is_in_boundsv(next) or grid.is_point_solid(next):
				continue
			result[next] = ground.to_global(ground.map_to_local(next))
			pending.append(next)
	return result

## 原始槽位也须属于入口连通区；物理净空由真实形状另行判断。
func _spawn_cell_connected(point: Vector2, connected: Dictionary) -> bool:
	var ground_ref: WeakRef = _routes.get("_ground") as WeakRef
	var ground: TileMapLayer = ground_ref.get_ref() as TileMapLayer
	return connected.has(ground.local_to_map(ground.to_local(point)))

## 用真实身体形状检查静态实体；飞行单位沿用既有枪口/身体净空约束。
func _spawn_body_clear(member: Enemy, body: CollisionShape2D, point: Vector2) -> bool:
	if member.is_air:
		var flight: RefCounted = (member as Chapter4Actor).get("_flight") as RefCounted if member is Chapter4Actor else preload("res://resources/enemies/drone/flight_clearance.gd").new()
		return bool(flight.call("can_hover", member, point))
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = body.shape
	var pose: Transform2D = body.global_transform
	pose.origin += point - member.global_position
	query.transform = pose
	query.collision_mask = 1 | 16
	query.collide_with_areas = false
	query.margin = 0.5
	return get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()
