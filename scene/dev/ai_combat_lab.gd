## ===== 双AI真实战斗实验室：保留真实伤害、地图与队友状态 =====
extends "res://scene/dev/squad_test.gd"

## 目录前缀：搬迁 scene/ 时只改这一行（见 AGENTS.md「文件落盘规则」）。
const SCENE_DIR: String = "res://scene/"

## 目录前缀：搬迁 resources/pickups/ 时只改这一行。
const PICKUP_DIR: String = "res://resources/pickups/"

## 动态拼接路径的守卫：目录搬迁后路径失效时大声报错，而不是静默返回 null。
func _load_checked(path: String, where: String) -> Resource:
	if not ResourceLoader.exists(path):
		push_error("%s: 资源不存在 %s（目录可能已搬迁，见 AGENTS.md「文件落盘规则」）" % [where, path])
	return load(path)

@export var auto_start: bool = true ## F1/F6可直接进入第一例，批量驱动关闭此项。
const CASES: Array[String] = ["bullet_storm", "explosions", "corner_cover", "fast_enemies", "high_threat", "crowd", "split_paths", "enemies_and_pickups", "partner_surrounded", "rescue_under_fire", "pompeii", "narrow_gate", "both_downed", "elite_bombers", "mixed_bombers"]
const CASE_TITLES: Array[String] = ["持续弹幕", "持续爆炸", "低血量墙角寻掩体", "快敌", "高威胁敌", "16人群怪", "两路合围", "多敌与道具", "队友被包围", "敌人下救援", "联战庞贝", "窄口", "双倒失败检查", "精英自爆", "自爆混群"]
var episode_done: bool = false
var finish_reason: String = ""
var case_id: String = ""
var episode_seed: int = 0
var mode: String = "duet"
var _seconds: float = 0.0
var _limit: float = 25.0
var _enemies: Array[Node] = []
var _counted_dead: Dictionary = {}
var _kills: int = 0
var _stats: Dictionary = {}
var _burst_left: float = 0.0
var _pressure_events: int = 0
var _damage_events_seen: Dictionary = {}
var _boss_walk_distance: float = 0.0
var _boss_previous_position: Vector2 = Vector2.ZERO
var _boss_valid_routes: int = 0
var _fixture_downed_role: String = ""
var _patrol_valid_points: int = 0
var _patrol_completed_enemies: int = 0
var _rejected_pickups: int = 0
var _boss_navigation_map: RID = RID()
var _boss_region: NavigationRegion2D = null
var _selection: int = 0
var _mode_selection: int = 0
var _lab_caption: Label = null

## 无主控的真实双AI模式仍复用父场景和所有战斗组件。
func _ready() -> void:
	super._ready()
	_build_boss_navigation()
	_build_lab_controls()
	for node: Node in find_children("*", "Button", true, false):
		if (node as Button).text.begins_with("训练操作"):
			(node as Button).hide()
	for node: Node in find_children("*", "Label", true, false):
		if (node as Label).text.begins_with("WASD"):
			(node as Label).hide()
	for index: int in range(4):
		var marker: Marker2D = Marker2D.new()
		marker.name = "W" + str(index)
		marker.position = [Vector2(88, 96), Vector2(136, 96), Vector2(112, 88), Vector2(112, 120)][index]
		add_child(marker)
	for member: Node in members:
		var role: String = member.get("role_id")
		_stats[role] = {"hp": float(member.get("current_hp")), "damage_taken": 0, "healing": 0, "downs": 0, "revives": 0, "pickups": 0, "shots": 0, "slashes": 0, "threat_frames": 0, "dodges": 0, "previous_dodge": false, "damage_dealt": 0, "covered_damage_events": 0, "covered_shots": 0, "los_observed_frames": 0, "los_exposed_frames": 0, "covered_now": false, "max_stalled": 0.0, "stalled": 0.0, "previous_position": (member as Node2D).position, "previous_attack_hit": false, "events": []}
		member.connect("hp_changed", _on_hp_event.bind(role))
		member.connect("pickup_received", _on_pickup_event.bind(role))
		member.connect("member_downed", _on_down_event.bind(role))
		member.connect("member_revived", _on_revive_event.bind(role))
	child_entered_tree.connect(_on_child_spawned)
	episode_done = true
	if auto_start:
		_start_first_episode.call_deferred()

## 独立可玩入口通过键盘逐案选择、重播与单角色对照。
func _build_lab_controls() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	_lab_caption = Label.new()
	_lab_caption.position = Vector2(12, 570)
	_lab_caption.add_theme_font_size_override("font_size", 14)
	_lab_caption.theme = _notice.theme
	layer.add_child(_lab_caption)
	_update_lab_caption()

## 给灰色内室补实验室专用导航，仅庞贝使用，不改变真实墙碰撞。
func _build_boss_navigation() -> void:
	_boss_navigation_map = NavigationServer2D.map_create()
	NavigationServer2D.map_set_active(_boss_navigation_map, true)
	_boss_region = NavigationRegion2D.new()
	var polygon: NavigationPolygon = NavigationPolygon.new()
	polygon.vertices = PackedVector2Array([Vector2(72, 72), Vector2(152, 72), Vector2(152, 136), Vector2(72, 136)])
	polygon.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	_boss_region.navigation_polygon = polygon
	add_child(_boss_region)
	_boss_region.set_navigation_map(_boss_navigation_map)
	NavigationServer2D.map_force_update(_boss_navigation_map)

## 退出时释放独立导航地图。
func _exit_tree() -> void:
	if _boss_navigation_map.is_valid():
		if is_instance_valid(_boss_region):
			_boss_region.set_navigation_map(RID())
		NavigationServer2D.free_rid(_boss_navigation_map)
		_boss_navigation_map = RID()

## 案例选择提示不遮挡地图。
func _update_lab_caption() -> void:
	if _lab_caption != null:
		_lab_caption.text = "待选：%s · %s\nN/P：下一/上一例　M：双人/W/弑君者　Enter：开始　R：同seed重播" % [CASE_TITLES[_selection], ["双人", "W", "弑君者"][_mode_selection]]

## 实战场不接受强制扣血、清敌等训练快捷键。
func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.physical_keycode:
		KEY_N: _selection = (_selection + 1) % CASES.size()
		KEY_P: _selection = (_selection - 1 + CASES.size()) % CASES.size()
		KEY_M: _mode_selection = (_mode_selection + 1) % 3
		KEY_ENTER, KEY_R:
			begin_episode(CASES[_selection], 10301 + _selection * 17, 100.0 if CASES[_selection] == "pompeii" else 25.0, ["duet", "w", "kingslayer"][_mode_selection])
	_update_lab_caption()

## 队伍失败和自动切换不引入真人输入。
func _select_member(index: int) -> void:
	super._select_member(index)
	for member: Node in members:
		member.set("is_controlled", false)

## 单人压力对照不受静默队友跟随影响。
func get_partner(member: Node) -> Node:
	return super.get_partner(member) if mode == "duet" else null

## 单AI对照倒地直接结束，不向静默角色交付主控或要求它救援。
func _on_member_downed(member: Node) -> void:
	if mode == "duet":
		super._on_member_downed(member)
	else:
		failed = true
		member.set_physics_process(false)
		for ai: Node in _ais:
			ai.set("enabled", false)

## 实验重置后只改变场景初始条件，不改变AI或战斗伤害判定。
func begin_episode(chosen_case: String, chosen_seed: int, limit_seconds: float, chosen_mode: String = "duet") -> void:
	mode = chosen_mode
	for member: Node in members:
		member.add_to_group(&"player")
		member.set("collision_layer", 2)
	episode_done = true
	for child: Node in get_children():
		if child is Bullet or child is BossBullet or child is RangedBullet or child is Floor2Telegraph or child is BombMarker:
			child.queue_free()
	reset_room()
	for group: StringName in [&"floor2_hazard", &"bomb_marker", &"floor2_explosion_fx"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			node.queue_free()
	seed(chosen_seed)
	case_id = chosen_case
	_selection = maxi(CASES.find(chosen_case), 0)
	_mode_selection = ["duet", "w", "kingslayer"].find(chosen_mode)
	_update_lab_caption()
	episode_seed = chosen_seed
	_seconds = 0.0
	_limit = limit_seconds
	finish_reason = ""
	_enemies.clear()
	_counted_dead.clear()
	_kills = 0
	_pressure_events = 0
	_damage_events_seen.clear()
	_boss_walk_distance = 0.0
	_boss_previous_position = Vector2.ZERO
	_boss_valid_routes = 0
	_fixture_downed_role = ""
	_patrol_valid_points = 0
	_patrol_completed_enemies = 0
	_rejected_pickups = 0
	_burst_left = 0.7
	for member: Node in members:
		var role: String = member.get("role_id")
		_stats[role] = {"hp": float(member.get("current_hp")), "damage_taken": 0, "healing": 0, "downs": 0, "revives": 0, "pickups": 0, "shots": 0, "slashes": 0, "threat_frames": 0, "dodges": 0, "previous_dodge": false, "damage_dealt": 0, "covered_damage_events": 0, "covered_shots": 0, "los_observed_frames": 0, "los_exposed_frames": 0, "covered_now": false, "max_stalled": 0.0, "stalled": 0.0, "previous_position": (member as Node2D).position, "previous_attack_hit": false, "events": []}
		if mode != "duet" and role != mode:
			member.remove_from_group(&"player")
			member.set("collision_layer", 0)
			member.set_physics_process(false)
			(member as Node2D).position = Vector2(-10000, -10000)
	for index: int in range(_ais.size()):
		_ais[index].set("enabled", mode == "duet" or members[index].get("role_id") == mode)
	_setup_case()
	for member: Node in members:
		_stats[member.get("role_id")]["hp"] = float(member.get("current_hp"))
	_encounter_active = case_id != "both_downed" and case_id != "bullet_storm" and case_id != "explosions"
	episode_done = false
	_show_notice("AI实战：%s / %s / seed %d" % [CASE_TITLES[_selection], ["双人", "W", "弑君者"][_mode_selection], episode_seed])

## 每个案例独立真实敌人、路径与四种道具；沿用原配置伤害和攻击间隔。
func _setup_case() -> void:
	var outer: Array[Vector2] = [Vector2(104, 24), Vector2(200, 88), Vector2(104, 168), Vector2(24, 104)]
	match case_id:
		"bullet_storm":
			_spawn_enemy("enemy_reunion_caster", Vector2(200, 24))
			_spawn_enemy("enemy_ranged", Vector2(24, 168))
		"explosions":
			_spawn_enemy("enemy_bomber", Vector2(104, 24))
			_spawn_enemy("enemy_bomber", Vector2(200, 88))
			_spawn_enemy("enemy_reunion_rioter", Vector2(104, 168))
		"corner_cover":
			_place_pair(Vector2(24, 24), Vector2(40, 24))
			var wounded: Node = members[1] if mode == "kingslayer" else members[0]
			wounded.set("current_hp", 1)
			_spawn_enemy("enemy_reunion_caster", Vector2(200, 24))
			_spawn_enemy("enemy_reunion_caster", Vector2(200, 168))
			_spawn_enemy("enemy_reunion_hound", Vector2(24, 168))
		"fast_enemies":
			for point: Vector2 in outer:
				_spawn_enemy("enemy_reunion_hound", point)
		"high_threat":
			_spawn_enemy("enemy_reunion_rioter_elite", Vector2(136, 120))
			_spawn_enemy("enemy_reunion_caster_elite", Vector2(200, 88))
		"crowd":
			for point: Vector2 in outer:
				var along: Vector2 = Vector2.RIGHT if point.y == 24.0 or point.y == 168.0 else Vector2.DOWN
				for index: int in range(4):
					_spawn_enemy("enemy_reunion_soldier" if index % 2 == 0 else "enemy_basic", point + along * (index - 1.5) * 8.0)
		"split_paths":
			_place_pair(Vector2(96, 104), Vector2(128, 104))
			for index: int in range(4):
				var left: Node2D = _spawn_enemy("enemy_reunion_soldier" if index % 2 == 0 else "enemy_reunion_hound", Vector2(24 + index * 8, 24))
				var right: Node2D = _spawn_enemy("enemy_reunion_soldier" if index % 2 == 0 else "enemy_reunion_hound", Vector2(200 - index * 8, 168))
				_assign_patrol(left, [Vector2(24, 104), Vector2(104, 40)])
				_assign_patrol(right, [Vector2(200, 104), Vector2(104, 152)])
		"enemies_and_pickups":
			for point: Vector2 in outer:
				_spawn_enemy("enemy_basic", point)
			_spawn_four_pickups()
		"partner_surrounded":
			_place_pair(Vector2(80, 104), Vector2(132, 104))
			for point: Vector2 in [Vector2(148, 88), Vector2(148, 120), Vector2(112, 88), Vector2(112, 120)]:
				_spawn_enemy("enemy_reunion_soldier", point)
		"rescue_under_fire":
			_spawn_enemy("enemy_reunion_caster", Vector2(200, 24))
			_spawn_enemy("enemy_reunion_soldier", Vector2(136, 120))
			if mode == "duet":
				var down_index: int = episode_seed % 2
				_fixture_downed_role = members[down_index].get("role_id")
				members[down_index].call("force_down")
		"pompeii":
			_verify_boss_routes()
			_spawn_enemy("enemy_boss", Vector2(112, 104))
			_boss_previous_position = Vector2(112, 104)
			_spawn_four_pickups()
		"narrow_gate":
			_place_pair(Vector2(104, 40), Vector2(120, 40))
			_spawn_enemy("enemy_reunion_hound", Vector2(104, 72))
			_spawn_enemy("enemy_reunion_soldier", Vector2(136, 104))
		"elite_bombers":
			_spawn_enemy("enemy_bomber_elite", Vector2(136, 104))
			_spawn_enemy("enemy_reunion_caster", Vector2(200, 24))
		"mixed_bombers":
			_spawn_enemy("enemy_bomber", Vector2(144, 104))
			_spawn_enemy("enemy_bomber", Vector2(200, 88))
			for point: Vector2 in outer:
				_spawn_enemy("enemy_reunion_soldier", point)
		"both_downed":
			members[0].call("force_down")
			members[1].call("force_down")

## Boss检查点先验证真实地图路径与16px身体碰撞，不能用站桩代替移动验收。
func _verify_boss_routes() -> void:
	var map_rid: RID = _boss_navigation_map
	NavigationServer2D.map_force_update(map_rid)
	var shape: CircleShape2D = CircleShape2D.new()
	shape.radius = float(load("res://resources/enemies/common/enemy_boss.tres").get("collision_radius"))
	var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.collision_mask = 1
	for child: Node in get_children():
		if not child is Marker2D or not str(child.name).begins_with("W"):
			continue
		var marker: Marker2D = child as Marker2D
		query.transform = Transform2D(0, marker.global_position)
		var path: PackedVector2Array = NavigationServer2D.map_get_path(map_rid, Vector2(112, 104), marker.global_position, true)
		if path.is_empty() or not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
			marker.name = "Unavailable" + str(marker.get_instance_id())
		else:
			_boss_valid_routes += 1

## 两路各有两个真实可达外廊检查点，再切回追击合围。
func _assign_patrol(enemy: Node2D, points: Array[Vector2]) -> void:
	var map_rid: RID = enemy.call("_get_nav_map")
	var origin: Vector2 = enemy.global_position
	for point: Vector2 in points:
		var path: PackedVector2Array = NavigationServer2D.map_get_path(map_rid, origin, point, true)
		var shape: CircleShape2D = CircleShape2D.new()
		shape.radius = float(enemy.get("config").get("collision_radius"))
		var query: PhysicsShapeQueryParameters2D = PhysicsShapeQueryParameters2D.new()
		query.shape = shape
		query.collision_mask = 1
		query.transform = Transform2D(0, point)
		if not path.is_empty() and get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty():
			_patrol_valid_points += 1
		origin = point
	enemy.call("set_patrol_points", points, 0, true)
	enemy.set_meta("lab_patrol", true)
	enemy.set_meta("lab_patrol_completed", false)

## 活跃角色摆位；静默角色不参与碰撞与敌人选取。
func _place_pair(w_position: Vector2, k_position: Vector2) -> void:
	if mode == "duet" or mode == "w":
		(members[0] as Node2D).position = w_position
	if mode == "duet" or mode == "kingslayer":
		(members[1] as Node2D).position = k_position

## 保留兵种原脚本、完整技能与真实掉落；仅限制随机掉落到四项授权道具。
func _spawn_enemy(scene_name: String, point: Vector2) -> Node2D:
	var enemy: Node2D = _load_checked(EnemyPaths.scene_path(scene_name), "_spawn_enemy").instantiate() as Node2D
	var config: Resource = enemy.get("config").duplicate()
	config.set("pickup_drop_chance", 0.0)
	enemy.set("config", config)
	enemy.position = point
	if scene_name == "enemy_boss":
		enemy.set("nav_map_override", _boss_navigation_map)
	add_child(enemy)
	_enemies.append(enemy)
	return enemy

## 实验仅使用移速、医疗、护盾、状态强化，不投放其他道具。
func _spawn_four_pickups() -> void:
	var names: Array[String] = ["speed", "medkit", "shield", "spiral"]
	var points: Array[Vector2] = [Vector2(88, 80), Vector2(136, 80), Vector2(88, 128), Vector2(136, 128)]
	for index: int in range(names.size()):
		var pickup: Node2D = load("res://scene/pickup.tscn").instantiate() as Node2D
		pickup.set_script(load("res://scene/dev/squad_test_pickup.gd"))
		pickup.set("config", _load_checked(PICKUP_DIR + "pickup_" + names[index] + ".tres", "_spawn_pickups"))
		pickup.position = points[index]
		add_child(pickup)

## 在正常物理帧采样战斗，不自行调用伤害或覆盖角色生命。
func _physics_process(delta: float) -> void:
	if case_id in ["bullet_storm", "explosions"] and _seconds < 12.0:
		_encounter_active = false
	super._physics_process(delta)
	if episode_done:
		return
	_seconds += delta
	_sample_members(delta)
	_sample_real_damage()
	for enemy: Node in _enemies:
		var key: int = enemy.get_instance_id() if is_instance_valid(enemy) else 0
		if is_instance_valid(enemy) and bool(enemy.get_meta("lab_patrol", false)) and not bool(enemy.get_meta("lab_patrol_completed", false)) and int(enemy.get("nav_mode")) == 0:
			enemy.set_meta("lab_patrol_completed", true)
			_patrol_completed_enemies += 1
		if case_id == "pompeii" and is_instance_valid(enemy):
			var current_position: Vector2 = (enemy as Node2D).position
			var movement: float = current_position.distance_to(_boss_previous_position)
			if movement < 10.0:
				_boss_walk_distance += movement
			_boss_previous_position = current_position
		if key != 0 and bool(enemy.get("is_dead")) and not _counted_dead.has(key):
			_counted_dead[key] = true
			_kills += 1
	_pressure_tick(delta)
	var living: int = 0
	for member: Node in members:
		if (mode == "duet" or member.get("role_id") == mode) and not member.get("is_downed"):
			living += 1
	if failed or living == 0:
		finish_reason = "team_downed" if mode == "duet" else "actor_downed"
	elif _seconds >= (12.0 if case_id in ["bullet_storm", "explosions"] else 3.0) and _living_enemies() == 0:
		finish_reason = "cleared"
	elif _seconds >= _limit:
		finish_reason = "time_limit"
	if finish_reason != "":
		episode_done = true

## 附加弹幕和锁点爆炸仍使用真实子弹/预警节点，伤害未绕开物理系统。
func _pressure_tick(delta: float) -> void:
	if case_id != "bullet_storm" and case_id != "explosions":
		return
	if _seconds < 12.0 and _living_enemies() == 0:
		_spawn_enemy("enemy_reunion_caster" if case_id == "bullet_storm" else "enemy_bomber", Vector2(136, 88))
	elif _seconds >= 12.0:
		_encounter_active = true
	_burst_left -= delta
	if _burst_left > 0.0:
		return
	_burst_left = 0.9 if case_id == "bullet_storm" else 2.0
	var source: Node2D = null
	for enemy: Node in _enemies:
		if is_instance_valid(enemy) and not enemy.get("is_dead"):
			source = enemy as Node2D
			break
	if source == null:
		return
	for member: Node in members:
		if member.get("is_downed") or (mode != "duet" and member.get("role_id") != mode):
			continue
		if case_id == "bullet_storm":
			for angle: float in [-0.16, 0.0, 0.16]:
				var bullet: Node2D = load("res://scene/ranged_bullet.tscn").instantiate() as Node2D
				bullet.position = source.position
				bullet.set("direction", source.position.direction_to((member as Node2D).position).rotated(angle))
				bullet.set("speed", 90.0)
				bullet.set("max_lifetime", 3.0)
				add_child(bullet)
				_pressure_events += 1
		else:
			var hazard: Node2D = load("res://scene/floor2/floor2_telegraph.gd").new() as Node2D
			hazard.set("source", source)
			hazard.set("blast_radius", 20.0)
			hazard.set("duration", 0.9)
			hazard.set("damage", 2)
			hazard.position = (member as Node2D).position
			add_child(hazard)
			_pressure_events += 1

## 移动指令下的无进展独立记录，攻击时停步不算卡住。
func _sample_members(delta: float) -> void:
	for member: Node in members:
		var role: String = member.get("role_id")
		var stats: Dictionary = _stats[role]
		var position: Vector2 = (member as Node2D).position
		var dodging: bool = float(member.get("dodge_time_left")) > 0.0
		if dodging and not bool(stats["previous_dodge"]):
			stats["dodges"] += 1
		stats["previous_dodge"] = dodging
		if _has_actual_threat(position):
			stats["threat_frames"] += 1
		var shooters: int = 0
		var exposed: bool = false
		for enemy: Node in _enemies:
			if not is_instance_valid(enemy) or enemy.get("is_dead"):
				continue
			var config: Resource = enemy.get("config")
			if config == null or int(config.get("enemy_type")) != 5:
				continue
			shooters += 1
			var ray: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create((enemy as Node2D).global_position, position, 1)
			exposed = exposed or get_world_2d().direct_space_state.intersect_ray(ray).is_empty()
		if shooters > 0:
			stats["los_observed_frames"] += 1
			stats["los_exposed_frames"] += 1 if exposed else 0
		stats["covered_now"] = shooters > 0 and not exposed
		var hit: bool = bool(member.get("_attack_hit")) and float(member.get("_attack_elapsed")) >= 0.0
		if hit and not stats["previous_attack_hit"]:
			stats["slashes"] += 1
		var moving: bool = (member.get("ai_move_input") as Vector2).length() > 0.2
		var progress: bool = position.distance_to(stats["previous_position"]) > 0.25 or hit or member.get("is_rescuing")
		stats["stalled"] = float(stats["stalled"]) + delta if moving and not progress and not member.get("is_downed") else 0.0
		stats["max_stalled"] = maxf(stats["max_stalled"], stats["stalled"])
		stats["previous_position"] = position
		stats["previous_attack_hit"] = hit

## 使用Enemy真实伤害威胁事件的source与actual数值，不用距离猜个人输出。
func _sample_real_damage() -> void:
	for enemy: Node in _enemies:
		if not is_instance_valid(enemy):
			continue
		var events: Array = enemy.get("_threat_events")
		for event: Dictionary in events:
			var reference: WeakRef = event["source"] as WeakRef
			var key: int = reference.get_instance_id()
			if _damage_events_seen.has(key):
				continue
			_damage_events_seen[key] = true
			var source: Node = reference.get_ref() as Node
			if source == null or not source in members:
				continue
			var stats: Dictionary = _stats[source.get("role_id")]
			stats["damage_dealt"] += float(event["amount"])
			if stats["covered_now"]:
				stats["covered_damage_events"] += 1

## 只把即将覆盖身体的真实弹体和预警记为压力，不用发射总数冒充避险。
func _has_actual_threat(point: Vector2) -> bool:
	for child: Node in get_children():
		if child is RangedBullet or child is BossBullet:
			var projectile: Node2D = child as Node2D
			var heading: Vector2 = child.get("direction")
			var offset: Vector2 = point - projectile.position
			var along: float = offset.dot(heading)
			if along > 0.0 and along < float(child.get("speed")) * 0.4 and absf(offset.cross(heading)) < 12.0:
				return true
	for hazard: Node in get_tree().get_nodes_in_group(&"floor2_hazard"):
		if int(hazard.get("damage")) > 0 and float(hazard.get("_remaining")) < 0.3 and hazard.call("_contains_target", point):
			return true
	return false

## HP事件记录真实生命损失和治疗。
func _on_hp_event(hp: float, role: String) -> void:
	if episode_done:
		return
	var stats: Dictionary = _stats[role]
	var previous: float = stats["hp"]
	stats["damage_taken"] += maxf(previous - hp, 0.0)
	stats["healing"] += maxf(hp - previous, 0.0)
	stats["hp"] = hp
	stats["events"].append({"seconds": _seconds, "event": "hp", "hp": hp})

## 拾取事件记录实际消费，不把接近图标当作成功。
func _on_pickup_event(display_name: String, role: String) -> void:
	if not episode_done:
		_stats[role]["pickups"] += 1
		_stats[role]["events"].append({"seconds": _seconds, "event": "pickup", "name": display_name})

## 倒地事件保留发生时间。
func _on_down_event(_member: Node, role: String) -> void:
	if not episode_done:
		_stats[role]["downs"] += 1
		_stats[role]["events"].append({"seconds": _seconds, "event": "down"})

## 记录真实复活，不手动补满生命。
func _on_revive_event(_member: Node, role: String) -> void:
	if not episode_done:
		_stats[role]["revives"] += 1
		_stats[role]["events"].append({"seconds": _seconds, "event": "revive"})

## W发射的实际子弹节点计数，不把AI瞄准输入当作开火。
func _on_child_spawned(child: Node) -> void:
	if child is Pickup:
		var config: Resource = child.get("config")
		if config != null and not config.resource_path.get_file() in ["pickup_speed.tres", "pickup_medkit.tres", "pickup_shield.tres", "pickup_spiral.tres"]:
			_rejected_pickups += 1
			child.set_deferred("monitoring", false)
			child.queue_free()
	if not episode_done and child is Bullet:
		_stats["w"]["shots"] += 1
		if _stats["w"]["covered_now"]:
			_stats["w"]["covered_shots"] += 1

## 导出完成或超时案例的角色表现和场景客观结果。
func episode_snapshot() -> Dictionary:
	var exported: Dictionary = {}
	var living: int = 0
	for member: Node in members:
		var role: String = member.get("role_id")
		var record: Dictionary = _stats[role].duplicate(true)
		record["hp"] = float(member.get("current_hp"))
		record["position"] = [(member as Node2D).position.x, (member as Node2D).position.y]
		record["downed"] = bool(member.get("is_downed"))
		record["active"] = mode == "duet" or role == mode
		record.erase("previous_position")
		record.erase("previous_attack_hit")
		record.erase("previous_dodge")
		record.erase("stalled")
		var ai: Node = _ais[members.find(member)]
		record["cover_seeks"] = int(ai.get("cover_seek_count"))
		record["cover_reached"] = int(ai.get("cover_reached_count"))
		record["cover_blocked_frames"] = int(ai.get("cover_los_blocked_frames"))
		record.erase("covered_now")
		exported[role] = record
		if record["active"] and not record["downed"]:
			living += 1
	return {"case": case_id, "mode": mode, "seed": episode_seed, "seconds": _seconds, "reason": finish_reason, "members": exported, "kills": _kills, "spawned": _enemies.size(), "remaining_enemies": _living_enemies(), "alive": living, "pressure_events": _pressure_events, "boss_walk_distance": _boss_walk_distance, "boss_valid_routes": _boss_valid_routes, "fixture_downed_role": _fixture_downed_role, "patrol_valid_points": _patrol_valid_points, "patrol_completed_enemies": _patrol_completed_enemies, "rejected_pickups": _rejected_pickups, "expected_match": finish_reason == "team_downed" if case_id == "both_downed" else null}
## 瓦片导航按渲染帧同步；启动不能在ready中提前过滤尚未生成的路线。
func _start_first_episode() -> void:
	for sync_frame: int in range(3):
		await get_tree().process_frame
	if is_inside_tree():
		begin_episode(CASES[0], 10301, 25.0)
