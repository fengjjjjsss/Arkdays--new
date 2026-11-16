## ===== 四名干员Boss攻击模组回归（docs/assets.md 验收要点） =====
## 运行：godot --headless --path . --script res://_tools/tests/combat/test_operator_boss_combat.gd
## Boss 物理帧由脚本以固定步长手动推进（不依赖实时），逐轮核对数量、起点间隔、
## 技能持续与CD边界、伤害类型、领域进出与清理。
## 副技能（能天使远距离瞄准、德克萨斯小剑雨、艾雅法拉大火球、安洁莉娜俯冲）默认在旧用例里关闭，
## 由各自专项用例打开，并把瞄准框/小剑雨/大火球/状态节点与Boss同帧手动推进。
extends "res://_tools/tests/support/test_harness.gd"

const DT: float = 1.0 / 60.0
const FIELDS: Script = preload("res://scene/chapter5/operator_field_effects.gd")
const FIELD_SCRIPT: Script = preload("res://scene/chapter5/operator_boss_field.gd")
const AFFLICTIONS: Script = preload("res://scene/chapter5/operator_afflictions.gd")
const BIG_FIREBALL_PATH: String = "res://scene/chapter5/operator_big_fireball.gd" ## 依赖 autoload 链，运行时 load。
const SKILL_NODE_SCRIPTS: Array[String] = ["res://scene/chapter5/operator_aim_marker.gd", "res://scene/chapter5/operator_sword_burst.gd", "res://scene/chapter5/operator_big_fireball.gd", "res://scene/chapter5/operator_afflictions.gd", "res://scene/chapter5/operator_burn_field.gd"]

var room: Node2D = null

## 记录实际弹体与落剑命中入口的原始伤害及类型。
class DamageProbe extends Node2D:
	var is_dead: bool = false
	var hits: Array[Dictionary] = []
	## 与支援相同入口，避免防御/无敌把1与1.5差异抹平。
	func take_unit_damage(amount: float, kind: StringName, _team: String) -> void:
		hits.append({"damage": amount, "kind": kind})

func _initialize() -> void:
	call_deferred("_run")

func _near(value: float, expected: float, tolerance: float) -> bool:
	return absf(value - expected) <= tolerance

## 真实队员节点（W），关闭自身物理；默认无敌，只作为目标。
func _member(point: Vector2, role: String = "w") -> Variant:
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.set_script(load("res://scene/actors/squad_actor.gd"))
	actor.set("role_id", role)
	actor.position = point
	room.add_child(actor)
	actor.set_physics_process(false)
	actor.dev_invincible = true
	return actor

## extra_skills=false 时关闭四个副技能，旧用例的轮数与时序断言不受影响；tweaks 在入树前改配置。
func _boss(key: String, point: Vector2 = Vector2.ZERO, extra_skills: bool = false, tweaks: Dictionary = {}) -> Variant:
	var boss: Variant = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate()
	## 测试只核时序与判定：复制配置并把移速置0，避免无导航测试房里走位改变距离。
	boss.config = boss.config.duplicate()
	boss.config.move_speed = 0.0
	if not extra_skills:
		boss.config.far_mode_distance = 0.0
		boss.config.rain_cooldown = 0.0
		boss.config.big_fireball_every = 0
		boss.config.dive_cooldown = 0.0
	for field_name: String in tweaks:
		boss.config.set(field_name, tweaks[field_name])
	boss.position = point
	room.add_child(boss)
	boss.set_physics_process(false)
	boss.record_events = true
	boss.rng.seed = 7
	return boss

func _advance(boss: Variant, seconds: float) -> void:
	for _frame: int in range(roundi(seconds / DT)):
		boss._physics_process(DT)

## 记录原始伤害的支援组探针（不经过玩家防御、无敌与危机倍率）。
func _probe(point: Vector2) -> DamageProbe:
	var probe: DamageProbe = DamageProbe.new()
	probe.position = point
	probe.add_to_group(&"chapter4_support")
	room.add_child(probe)
	return probe

## 递归收集房间内仍在场的副技能节点（瞄准框、小剑雨、大火球、单位身上的状态节点）。
func _skill_nodes(parent: Node, result: Array[Node]) -> void:
	for child: Node in parent.get_children():
		var script: Script = child.get_script() as Script
		if script != null and SKILL_NODE_SCRIPTS.has(script.resource_path) and not child.is_queued_for_deletion():
			result.append(child)
		if child.get_child_count() > 0:
			_skill_nodes(child, result)

## 指定脚本文件名的副技能节点。
func _named(file_name: String) -> Array[Node]:
	var nodes: Array[Node] = []
	_skill_nodes(room, nodes)
	var result: Array[Node] = []
	for node: Node in nodes:
		if (node.get_script() as Script).resource_path.ends_with(file_name):
			result.append(node)
	return result

## Boss 与房间内副技能节点同帧推进。
func _advance_world(boss: Variant, seconds: float) -> void:
	for _frame: int in range(roundi(seconds / DT)):
		if is_instance_valid(boss) and not boss.is_dead:
			boss._physics_process(DT)
		var nodes: Array[Node] = []
		_skill_nodes(room, nodes)
		for node: Node in nodes:
			if is_instance_valid(node) and not node.is_queued_for_deletion():
				node.call("_physics_process", DT)

func _events(boss: Variant, type: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event: Dictionary in boss.event_log:
		if str(event["type"]) == type:
			result.append(event)
	return result

func _clear_room() -> void:
	for child: Node in room.get_children():
		child.free()

func _run() -> void:
	root.get_node("GameState").call("reset_run")
	room = Node2D.new()
	root.add_child(room)
	current_scene = room
	_test_configs()
	_test_exusiai()
	_clear_room()
	_test_eyjafjalla()
	_clear_room()
	_test_angelina()
	_clear_room()
	_test_texas()
	_clear_room()
	_test_sword_field()
	_clear_room()
	_test_cleanup()
	_clear_room()
	_test_targeting()
	_clear_room()
	_test_exusiai_far()
	_clear_room()
	_test_texas_rain()
	_clear_room()
	_test_eyja_big_fireball()
	_clear_room()
	_test_angelina_dive()
	_clear_room()
	await _test_fireball_obstacle()
	_clear_room()
	await _test_corpse_fade()
	_clear_room()
	await _test_arena_positioning()
	print("OPERATOR_BOSS checks=%d failures=%d" % [checks, failures])
	print("OPERATOR_BOSS_PASS" if failures == 0 else "OPERATOR_BOSS_FAILED")
	quit(1 if failures > 0 else 0)

## 用户确认的生命/防御/法抗与技能时间表。
func _test_configs() -> void:
	var expected: Dictionary = {
		"enemy_exusiai": [250, 1.5, 0.0, 10.0, 25.0], "enemy_texas": [300, 2.0, 0.5, 10.0, 15.0],
		"enemy_eyjafjalla": [250, 1.5, 2.5, 6.0, 30.0], "enemy_angelina": [250, 1.5, 2.0, 15.0, 25.0],
	}
	for key: String in expected:
		var data: Variant = load(EnemyPaths.config_path(key))
		var row: Array = expected[key]
		_check(data != null, key + " config")
		_check(data.max_hp == int(row[0]) and data.defense == float(row[1]) and data.magic_resistance == float(row[2]), key + " hp/def/res")
		_check(data.skill_duration == float(row[3]) and data.skill_cooldown == float(row[4]), key + " duration/cd")
		_check(data.enemy_type == 4, key + " boss type")
	_check(load(EnemyPaths.config_path("enemy_exusiai")).projectile_damage == 1.5, "exusiai bullet 1.5")
	_check(load(EnemyPaths.config_path("enemy_eyjafjalla")).projectile_damage == 1.5, "eyja fireball 1.5")
	var exusiai: Variant = load(EnemyPaths.config_path("enemy_exusiai"))
	_check(exusiai.far_mode_distance == 110.0 and exusiai.far_attack_interval == 1.4 and exusiai.far_lock_seconds == 1.0, "exusiai aimed volley beyond 110px every 1.4s")
	var texas: Variant = load(EnemyPaths.config_path("enemy_texas"))
	_check(texas.rain_cooldown == 12.0 and texas.rain_volleys == 2 and texas.rain_radius == 24.0 and texas.rain_swords == 4 and texas.rain_range == 200.0, "texas small rain 12s CD, 2 volleys, r24, 4 swords, 200px")
	var eyja: Variant = load(EnemyPaths.config_path("enemy_eyjafjalla"))
	_check(eyja.big_fireball_every == 5 and eyja.big_fireball_damage == 2.5 and eyja.burn_seconds == 3.0 and eyja.burn_damage == 0.5 and eyja.resist_down == 0.5 and eyja.resist_down_seconds == 3.0, "eyja big fireball every 5th: 2.5 + 3s burning field 0.5/s + res-0.5 3s")
	var angelina: Variant = load(EnemyPaths.config_path("enemy_angelina"))
	_check(angelina.dive_cooldown == 15.0 and angelina.dive_length == 160.0 and angelina.dive_width == 64.0 and angelina.dive_damage == 1.5 and angelina.dive_kind == &"direct" and angelina.dive_windup == 0.8 and angelina.dive_speed_scale > 1.0 and angelina.dive_airborne == 2.0, "angelina dive 15s CD, 160x64, 0.8s windup, 1.5 physical, airborne 2s")

## 能天使：普通4发/1秒；技能7发集束/0.5秒共20簇140发；持续10秒后才进25秒CD。
func _test_exusiai() -> void:
	var target: Variant = _member(Vector2(120, 0))
	var boss: Variant = _boss("enemy_exusiai")
	_advance(boss, 8.0 - DT * 0.5)
	var normal: Array[Dictionary] = _events(boss, "round")
	_check(normal.size() == 8, "exusiai 8 normal rounds before first skill (got %d)" % normal.size())
	for index: int in range(1, normal.size()):
		_check(_near(float(normal[index]["t"]) - float(normal[index - 1]["t"]), 1.0, DT + 0.001), "exusiai round start interval 1s")
	_check(boss.shots_fired == 32, "exusiai 4 shots per normal round (got %d)" % boss.shots_fired)
	var first_round_shots: Array[float] = []
	for event: Dictionary in _events(boss, "shot"):
		if float(event["t"]) < 0.9:
			first_round_shots.append(float(event["t"]))
	_check(first_round_shots.size() == 4 and _near(first_round_shots[3] - first_round_shots[0], 0.24, DT + 0.001), "normal burst spaced 0.08s, not 1s")
	_advance(boss, 75.0)
	var starts: Array[Dictionary] = _events(boss, "skill_start")
	var ends: Array[Dictionary] = _events(boss, "skill_end")
	_check(starts.size() >= 2 and ends.size() >= 2, "exusiai two skill cycles")
	if starts.size() < 2 or ends.size() < 2:
		return
	var t0: float = float(starts[0]["t"])
	var t1: float = float(ends[0]["t"])
	_check(_near(t0, 8.4, DT * 4.0), "exusiai first skill after 8s wait + 0.4s windup (t=%.3f)" % t0)
	_check(_near(t1 - t0, 10.0, DT + 0.001), "exusiai skill lasts 10s (%.3f)" % (t1 - t0))
	_check(_near(float(starts[1]["t"]) - t1, 25.4, DT * 3.0 + 0.001), "exusiai 25s CD starts at skill end, then windup")
	var clusters: int = 0
	var cluster_shots: int = 0
	var normal_inside: int = 0
	for event: Dictionary in boss.event_log:
		var t: float = float(event["t"])
		if t < t0 - 0.001 or t >= t1 - 0.001:
			continue
		if str(event["type"]) == "round":
			if int(event["count"]) == 7:
				clusters += 1
			else:
				normal_inside += 1
		elif str(event["type"]) == "shot":
			cluster_shots += 1
	_check(clusters == 20, "exusiai 20 clusters in [0,10) (got %d)" % clusters)
	_check(cluster_shots == 140, "exusiai 140 cluster shots (got %d)" % cluster_shots)
	_check(normal_inside == 0, "four-shot replaced during skill")
	var gaps_ok: bool = true
	var first_cluster: Array[float] = []
	for event: Dictionary in _events(boss, "shot"):
		if float(event["t"]) >= t0 - 0.001 and float(event["t"]) < t0 + 0.3:
			first_cluster.append(float(event["t"]))
	gaps_ok = first_cluster.size() == 7 and _near(first_cluster[6] - first_cluster[0], 0.24, DT + 0.001)
	_check(gaps_ok, "cluster shots at 0..0.24s")
	_check(boss.skill_phase == &"active" or boss.skill_phase == &"cooldown" or boss.skill_phase == &"windup", "exusiai clock still running")
	_check(boss.field == null, "exusiai has no field")
	target.queue_free()

## 艾雅法拉：普通双火球/1秒（全法伤）；技能5向/0.2秒共30轮150枚，72°等分并整体旋转。
func _test_eyjafjalla() -> void:
	_member(Vector2(120, 0))
	var boss: Variant = _boss("enemy_eyjafjalla")
	_advance(boss, 1.5)
	var shots: Array[Dictionary] = _events(boss, "shot")
	_check(shots.size() == 4, "eyja two fireballs per round (got %d)" % shots.size())
	if shots.size() >= 2:
		var spread: float = rad_to_deg(absf((shots[0]["dir"] as Vector2).angle_to(shots[1]["dir"] as Vector2)))
		_check(_near(spread, 16.0, 0.01), "eyja pair spread 16 deg (%.2f)" % spread)
		_check(_near(float(shots[1]["t"]) - float(shots[0]["t"]), 0.0, 0.0001), "eyja pair simultaneous")
	_advance(boss, 50.0)
	var starts: Array[Dictionary] = _events(boss, "skill_start")
	var ends: Array[Dictionary] = _events(boss, "skill_end")
	_check(starts.size() >= 2 and ends.size() >= 1, "eyja skill cycles")
	if starts.size() < 2 or ends.size() < 1:
		return
	var t0: float = float(starts[0]["t"])
	var t1: float = float(ends[0]["t"])
	_check(_near(t1 - t0, 6.0, DT + 0.001), "eyja skill 6s")
	_check(_near(float(starts[1]["t"]) - t1, 30.5, DT * 3.0 + 0.001), "eyja 30s CD after end (+0.5 windup)")
	var windmill: Array[Dictionary] = []
	var all_spell: bool = true
	for event: Dictionary in _events(boss, "shot"):
		all_spell = all_spell and event["kind"] == &"spell"
		if float(event["t"]) >= t0 - 0.001 and float(event["t"]) < t1 - 0.001:
			windmill.append(event)
	_check(all_spell, "eyja every fireball is spell")
	_check(windmill.size() == 150, "eyja 150 windmill shots (got %d)" % windmill.size())
	if windmill.size() >= 10:
		for way: int in range(1, 5):
			var gap: float = rad_to_deg(wrapf((windmill[way]["dir"] as Vector2).angle() - (windmill[0]["dir"] as Vector2).angle(), 0.0, TAU))
			_check(_near(gap, 72.0 * float(way), 0.01), "windmill way %d at %d deg" % [way, 72 * way])
		var turn: float = rad_to_deg(wrapf((windmill[5]["dir"] as Vector2).angle() - (windmill[0]["dir"] as Vector2).angle(), 0.0, TAU))
		_check(_near(turn, 18.0, 0.01), "windmill rotates 90deg/s (18 deg per 0.2s round, got %.2f)" % turn)
		_check(_near(float(windmill[5]["t"]) - float(windmill[0]["t"]), 0.2, DT + 0.001), "windmill rounds every 0.2s")

## 读取自然发射的真实风球并经其命中入口核对伤害，而非只读配置或事件日志。
func _assert_wind_hit(kind: StringName, amount: float) -> void:
	var bullet: Variant = null
	for child: Node in room.get_children():
		if child.get_script() == load("res://scene/chapter5/operator_boss_projectile.gd") and child.get("style") == &"wind" and child.get("damage_kind") == kind and not child.is_queued_for_deletion():
			bullet = child
			break
	_check(bullet != null, "actual wind projectile exists " + str(kind))
	if bullet == null:
		return
	var probe: DamageProbe = DamageProbe.new()
	room.add_child(probe)
	bullet.call("_on_body_entered", probe)
	_check(probe.hits.size() == 1 and is_equal_approx(float(probe.hits[0]["damage"]), amount) and probe.hits[0]["kind"] == kind, "actual wind hit " + str(kind) + " damage" + str(amount))
	probe.free()

## 安洁莉娜：普通三风球/1.5秒（物理），技能五风球法伤；领域实时减速×0.45与受伤固定+0.5。
func _test_angelina() -> void:
	var target: Variant = _member(Vector2(120, 0))
	var victim: Variant = _member(Vector2(40, 30), "kingslayer")
	var support: Variant = load("res://resources/enemies/common/chapter4_actor.gd").new()
	support.configure(load("res://resources/config/chapter4_unit_catalog.gd").actor_config("rhodes_melee"), "support", null, Vector2.ZERO)
	support.position = Vector2(-40, 20)
	room.add_child(support)
	support.set_physics_process(false)
	var boss: Variant = _boss("enemy_angelina")
	_advance(boss, 3.2)
	var rounds: Array[Dictionary] = _events(boss, "round")
	_check(rounds.size() == 3 and int(rounds[0]["count"]) == 3, "angelina three balls every 1.5s")
	if rounds.size() >= 2:
		_check(_near(float(rounds[1]["t"]) - float(rounds[0]["t"]), 1.5, DT + 0.001), "angelina normal interval 1.5s")
	var normal_shots: Array[Dictionary] = _events(boss, "shot")
	_check(normal_shots[0]["kind"] == &"projectile", "angelina normal ball physical (confirmed test value)")
	_assert_wind_hit(&"projectile", 1.0)
	_check(_near(rad_to_deg(absf((normal_shots[0]["dir"] as Vector2).angle_to(normal_shots[2]["dir"] as Vector2))), 24.0, 0.01), "three-ball fan 24 deg")
	_check(String(boss.animated_sprite.animation).begins_with("move_"), "angelina idles/attacks in flight pose (%s)" % boss.animated_sprite.animation)
	_check(not FIELDS.affected(victim), "no field before skill")
	var base_speed: float = float(victim.call("_get_effective_move_spped"))
	_advance(boss, 5.0)
	_check(boss.skill_phase == &"active" and boss.field != null, "angelina domain active")
	_assert_wind_hit(&"spell", 1.5)
	_check(FIELDS.affected(victim) and FIELDS.affected(support), "domain covers squad and support inside 96px")
	_check(not FIELDS.affected(target), "unit at 120px outside domain")
	_check(_near(FIELDS.move_multiplier(victim), 0.45, 0.0001), "domain slow x0.45")
	_check(_near(float(victim.call("_get_effective_move_spped")), base_speed * 0.45, 0.01), "player move speed reads domain slow")
	victim.dev_invincible = false
	victim.current_hp = 3.0
	victim.shield_cells = 0.0
	victim.is_invincible = false
	victim.take_damage(1.0, &"projectile")
	var mitigated: float = maxf(0.5, 1.0 - float(victim.get_defense()))
	_check(_near(float(victim.current_hp), 3.0 - mitigated - 0.5, 0.0001), "domain adds flat 0.5 after defense, not x1.5")
	victim.current_hp = 3.0
	victim.take_damage(1.0, &"projectile")
	_check(_near(float(victim.current_hp), 3.0, 0.0001), "zero (invincible) hit gets no bonus")
	var hp_before: float = support.current_hp
	support.take_unit_damage(2.0, &"direct", "enemy")
	_check(_near(hp_before - support.current_hp, maxf(0.5, 2.0 - support.get_defense()) + 0.5, 0.0001), "support takes flat +0.5 too")
	_check(_near(support._get_speed(), support.config.move_speed * 0.45, 0.01), "support slowed x0.45")
	victim.position = Vector2(200, 0)
	_advance(boss, DT)
	_check(not FIELDS.affected(victim), "leaving domain clears effect immediately")
	victim.position = Vector2(40, 30)
	_advance(boss, DT)
	var start_events: Array[Dictionary] = _events(boss, "skill_start")
	var skill_start: float = float(start_events[0]["t"]) if not start_events.is_empty() else 0.0
	_advance(boss, 15.5 - (boss.combat_time - skill_start))
	var end_events: Array[Dictionary] = _events(boss, "skill_end")
	_check(end_events.size() == 1 and _near(float(end_events[0]["t"]) - skill_start, 15.0, DT + 0.001), "domain lasts 15s")
	_check(not FIELDS.affected(victim) and not FIELDS.affected(support), "domain end removes all effects")
	var five: int = 0
	var five_spell: bool = true
	for event: Dictionary in _events(boss, "round"):
		if int(event["count"]) == 5:
			five += 1
	for event: Dictionary in _events(boss, "shot"):
		if float(event["t"]) >= skill_start - 0.001 and float(event["t"]) < skill_start + 15.0 - 0.001:
			five_spell = five_spell and event["kind"] == &"spell"
	_check(five == 22, "angelina 22 five-ball rounds at 0.7s in 15s (got %d)" % five)
	_check(five_spell, "angelina skill balls are spell")

## 德克萨斯：挥砍1.5物理/1.2秒、扇区与距离；剑雨10秒随Boss移动，结束后15秒CD。
func _test_texas() -> void:
	var target: Variant = _member(Vector2(18, 0))
	var boss: Variant = _boss("enemy_texas")
	target.dev_invincible = false
	target.current_hp = 3.0
	target.shield_cells = 0.0
	_advance(boss, 0.35)
	var hits: Array[Dictionary] = _events(boss, "melee_hit")
	_check(hits.size() == 1, "texas swing resolves once at 0.3s")
	_check(_near(float(target.current_hp), 3.0 - maxf(0.5, 1.5 - float(target.get_defense())), 0.0001), "texas swing 1.5 physical")
	target.dev_invincible = true
	_advance(boss, 5.7)
	_check(_events(boss, "melee_hit").size() == 5, "texas swings every 1.2s (got %d)" % _events(boss, "melee_hit").size())
	var behind: Variant = _member(Vector2(-18, 0), "kingslayer")
	behind.dev_invincible = true
	_advance(boss, 2.4)
	_check(boss.skill_phase == &"active" and boss.field != null, "sword rain active at 8s")
	var rain: Node = boss.field
	var probe: DamageProbe = DamageProbe.new()
	room.add_child(probe)
	probe.global_position = boss.global_position
	var units: Array[Node2D] = [probe]
	rain.set("hit_radius", 200.0)
	for sword_frame: int in range(48):
		rain.call("step", DT, boss.global_position, units)
	_check(probe.hits.size() == 1 and is_equal_approx(float(probe.hits[0]["damage"]), 1.0) and probe.hits[0]["kind"] == &"spell", "Texas actual skill sword lands for1 spell")
	probe.free()
	boss.position = Vector2(30, 0)
	_advance(boss, DT)
	_check(rain.get_parent() == boss, "sword rain moves with Texas")
	_advance(boss, 10.2)
	_check(int(rain.get("swords_spawned")) >= 99, "sword rain keeps falling ~10/s (spawned %d)" % int(rain.get("swords_spawned")))
	var ends: Array[Dictionary] = _events(boss, "skill_end")
	var starts: Array[Dictionary] = _events(boss, "skill_start")
	_check(ends.size() == 1 and _near(float(ends[0]["t"]) - float(starts[0]["t"]), 10.0, DT + 0.001), "sword rain 10s")
	_check(boss.field == null and (not is_instance_valid(rain) or rain.is_queued_for_deletion()), "rain field released at end")
	_advance(boss, 15.2)
	starts = _events(boss, "skill_start")
	_check(starts.size() == 2 and _near(float(starts[1]["t"]) - float(ends[0]["t"]), 15.0, DT * 2.0 + 0.001), "texas 15s CD after end")
	behind.position = Vector2(500, 500)
	target.position = Vector2(500, 500)

## 独立剑雨夹具验证持续落剑、法伤与眩晕，以及同一单位的命中锁定间隔。
func _test_sword_field() -> void:
	var field: Node = FIELD_SCRIPT.new()
	field.set("kind", &"sword_rain")
	field.set("radius", 80.0)
	field.rng.seed = 3
	room.add_child(field)
	var empty: Array[Node2D] = []
	for _frame: int in range(600):
		field.call("step", DT, Vector2.ZERO, empty)
	_check(int(field.get("swords_spawned")) >= 99 and int(field.get("swords_spawned")) <= 100, "10 swords/s with nobody inside (got %d)" % int(field.get("swords_spawned")))
	_check(int(field.get("sword_hits")) == 0, "no hits without units")
	for sword: Dictionary in field.get("swords") as Array:
		_check((sword["offset"] as Vector2).length() <= 80.0 + 0.001, "sword inside radius")
	var unit: Variant = _member(Vector2.ZERO, "kingslayer")
	unit.dev_invincible = false
	unit.current_hp = 3.0
	unit.shield_cells = 0.0
	field.set("hit_radius", 200.0)
	var allies: Array[Node2D] = [unit as Node2D]
	for _frame: int in range(60):
		field.call("step", DT, Vector2.ZERO, allies)
		unit.is_invincible = false
	var hits: int = int(field.get("sword_hits"))
	_check(hits >= 1 and hits <= 2, "lockout limits hits to one per 0.6s (got %d in 1s)" % hits)
	_check(unit.status.stun_time_left > 0.0 and unit.status.stun_time_left <= 0.5, "sword hit stuns 0.5s")
	_check(float(unit.current_hp) < 3.0, "sword deals spell damage")
	field.queue_free()

## 死亡/离场：领域效果立即撤去，发射队列清空，不再开火。
func _test_cleanup() -> void:
	var victim: Variant = _member(Vector2(30, 0), "kingslayer")
	var boss: Variant = _boss("enemy_angelina")
	_advance(boss, 8.1)
	_check(FIELDS.affected(victim), "angelina domain applied before death")
	boss._take_damage(9999.0, null, &"direct", true)
	_check(boss.is_dead and not FIELDS.affected(victim), "boss death removes domain effects")
	var eyja: Variant = _boss("enemy_eyjafjalla")
	_member(Vector2(120, 0))
	_advance(eyja, 9.0)
	_check(eyja.skill_phase == &"active", "eyja windmill running")
	var fired: int = eyja.shots_fired
	eyja.apply_stun(2.0)
	_check(_near(eyja.status.stun_time_left, 0.6, 0.0001), "boss stun scaled x0.3")
	_advance(eyja, 0.5)
	_check(eyja.shots_fired == fired, "stunned boss does not fire")
	_check(eyja.skill_phase == &"active", "stun does not interrupt skill clock")
	var exu: Variant = _boss("enemy_exusiai", Vector2(0, 60))
	_advance(exu, DT)
	_check(exu.get("_shots").size() == 3, "exusiai burst queued after first shot")
	exu.apply_stun(1.0)
	_advance(exu, DT)
	_check(exu.get("_shots").size() == 0, "stun drops pending burst")
	_check(eyja.event_log.size() > 0 and boss.field == null, "dead boss released field")

## 能天使远距离：四个方框在目标身边抖动并跟随，1秒锁定后落点冻结，长弹落下；间隔1.4秒，近距离仍是四连发。
func _test_exusiai_far() -> void:
	var target: Variant = _member(Vector2(150, 0))
	var probe: DamageProbe = _probe(Vector2(150, 0))
	var boss: Variant = _boss("enemy_exusiai", Vector2.ZERO, true)
	_advance_world(boss, DT)
	var markers: Array[Node] = _named("operator_aim_marker.gd")
	_check(_events(boss, "far_round").size() == 1 and _events(boss, "round").is_empty(), "exusiai beyond 110px uses aimed volley instead of the burst")
	_check(markers.size() == 4, "four aim boxes (got %d)" % markers.size())
	var close: bool = true
	for marker: Node in markers:
		close = close and (marker as Node2D).global_position.distance_to(Vector2(150, 0)) <= 13.5
	_check(close, "boxes appear close around the target")
	target.position = Vector2(150, 20)
	probe.position = Vector2(150, 20)
	_advance_world(boss, 1.03)
	var spots: Dictionary = {}
	var locked: bool = true
	for marker: Node in markers:
		var point: Vector2 = (marker as Node2D).global_position
		spots[point] = true
		locked = locked and marker.get("phase") == &"fall" and point.distance_to(Vector2(150, 20)) <= 3.6
	_check(locked, "boxes followed the target and locked onto it after 1s")
	_check(spots.size() >= 2, "four boxes do not fully overlap (%d distinct)" % spots.size())
	target.position = Vector2(150, 60)
	probe.position = Vector2(150, 60)
	_advance_world(boss, 0.3)
	_check(probe.hits.is_empty(), "landing point frozen after lock: stepping away dodges the bullets")
	_advance_world(boss, 0.12)
	var volleys: Array[Dictionary] = _events(boss, "far_round")
	_check(volleys.size() == 2 and _near(float(volleys[1]["t"]) - float(volleys[0]["t"]), 1.4, DT + 0.001), "aimed volley every 1.4s")
	_advance_world(boss, 1.3)
	var all_bullets: bool = probe.hits.size() == 4
	for hit: Dictionary in probe.hits:
		all_bullets = all_bullets and is_equal_approx(float(hit["damage"]), 1.5) and hit["kind"] == &"projectile"
	_check(all_bullets, "standing still takes four 1.5 physical bullets (got %d)" % probe.hits.size())
	target.position = Vector2(100, 0)
	probe.position = Vector2(100, 0)
	_advance_world(boss, 1.5)
	var rounds: Array[Dictionary] = _events(boss, "round")
	_check(rounds.size() >= 1 and int(rounds[0]["count"]) == 4 and _events(boss, "far_round").size() == 2, "within 110px keeps the four-shot burst")
	target.position = Vector2(150, 0)
	probe.position = Vector2(150, 0)
	_advance_world(boss, 0.7)
	_check(_events(boss, "far_round").size() == 3 and _named("operator_aim_marker.gd").size() == 4, "aimed volley resumes at long range")
	boss.apply_stun(1.0)
	_advance_world(boss, DT)
	_check(_named("operator_aim_marker.gd").is_empty(), "stun withdraws boxes still locking")

## 德克萨斯小剑雨：200px内队员脚下各落一片，第二批1秒后锁新位置；不与大剑雨同时，进行中大剑雨顺延。
func _test_texas_rain() -> void:
	var near: Variant = _member(Vector2(60, 0), "kingslayer")
	var second: Variant = _member(Vector2(-60, 40))
	var third: Variant = _member(Vector2(0, -90), "kingslayer")
	var far: Variant = _member(Vector2(320, 0))
	near.dev_invincible = false
	near.current_hp = 20.0
	near.shield_cells = 0.0
	var boss: Variant = _boss("enemy_texas", Vector2.ZERO, true, {"dash_distance": 0.0})
	_advance_world(boss, 3.95)
	_check(_events(boss, "rain_start").is_empty(), "no small rain before 4s")
	_advance_world(boss, 0.1)
	var volleys: Array[Dictionary] = _events(boss, "rain_volley")
	_check(volleys.size() == 1 and int(volleys[0]["count"]) == 3, "first volley locks the three members within 200px")
	var bursts: Array[Node] = _named("operator_sword_burst.gd")
	var spots: Array[Vector2] = []
	for burst: Node in bursts:
		spots.append((burst as Node2D).global_position)
	_check(bursts.size() == 3 and spots.has(Vector2(60, 0)) and spots.has(Vector2(-60, 40)) and spots.has(Vector2(0, -90)) and not spots.has(Vector2(320, 0)), "one burst under each member in range")
	near.position = Vector2(60, 80)
	_advance_world(boss, 1.0)
	volleys = _events(boss, "rain_volley")
	_check(volleys.size() == 2 and _near(float(volleys[1]["t"]) - float(volleys[0]["t"]), 1.0, DT + 0.001), "second volley 1s later")
	var relocked: bool = false
	for burst: Node in _named("operator_sword_burst.gd"):
		relocked = relocked or (burst as Node2D).global_position == Vector2(60, 80)
	_check(relocked, "second volley relocks the member's new position")
	boss.skill_phase = &"ready"
	_advance_world(boss, DT)
	_check(boss.skill_phase == &"ready", "big rain waits while small rain is still falling")
	_advance_world(boss, 0.75)
	_check(float(near.current_hp) < 20.0 and near.status.stun_time_left > 0.0, "centre sword lands on the locked spot: spell damage + stun")
	_advance_world(boss, 0.4)
	_check(boss.skill_phase == &"active" and boss.field != null, "big rain starts once the small rain has landed")
	boss.set("_rain_left", 0.0)
	_advance_world(boss, 1.0)
	_check(_events(boss, "rain_start").size() == 1, "no small rain during the big rain")
	_advance_world(boss, 9.0)
	var ends: Array[Dictionary] = _events(boss, "skill_end")
	var starts: Array[Dictionary] = _events(boss, "rain_start")
	_check(ends.size() == 1 and starts.size() == 2 and float(starts[1]["t"]) >= float(ends[0]["t"]) - 0.0001, "small rain resumes after the big rain ends")
	second.position = Vector2(900, 900)
	third.position = Vector2(900, 900)
	far.position = Vector2(900, 900)

## 艾雅法拉：第五次普攻换大火球，近炸2.5法伤 + 3秒法抗-0.5，原地留3秒燃烧领域（每秒0.5法伤）；之后每第五次再来。
func _test_eyja_big_fireball() -> void:
	var w: Variant = _member(Vector2(124, 6))
	w.dev_invincible = false
	w.current_hp = 30.0
	w.shield_cells = 0.0
	var base_resistance: float = float(w.call("get_magic_resistance"))
	var probe: DamageProbe = _probe(Vector2(120, 0))
	var boss: Variant = _boss("enemy_eyjafjalla", Vector2.ZERO, true, {"first_skill_delay": 100.0})
	_advance_world(boss, 3.95)
	_check(_events(boss, "round").size() == 4 and boss.big_fireballs == 0, "four normal rounds first")
	_advance_world(boss, 0.1)
	_check(boss.big_fireballs == 1 and _events(boss, "round").size() == 4, "fifth normal attack replaced by one big fireball")
	_check(_named("operator_big_fireball.gd").size() == 1, "big fireball node in flight")
	_advance_world(boss, 1.6)
	_check(_named("operator_big_fireball.gd").is_empty(), "big fireball exploded near the target")
	_check(probe.hits.size() == 1 and is_equal_approx(float(probe.hits[0]["damage"]), 2.5) and probe.hits[0]["kind"] == &"spell", "blast deals 2.5 spell")
	var fields: Array[Node] = _named("operator_burn_field.gd")
	_check(fields.size() == 1 and _near(float(fields[0].get("radius")), 28.0, 0.001), "blast leaves a burning field as large as the blast")
	_check(_near(FIELDS.resist_penalty(w), 0.5, 0.0001) and _near(float(w.call("get_magic_resistance")), base_resistance - 0.5, 0.0001), "magic resistance -0.5 while debuffed")
	_advance_world(boss, 1.05)
	_check(probe.hits.size() == 2 and is_equal_approx(float(probe.hits[1]["damage"]), 0.5) and probe.hits[1]["kind"] == &"spell", "standing in the field burns 0.5 spell per second")
	probe.position = Vector2(400, 400)
	_advance_world(boss, 2.1)
	_check(probe.hits.size() == 2, "leaving the field stops the burn")
	_check(fields.size() == 1 and is_instance_valid(fields[0]) and int(fields[0].get("ticks")) == 3, "field ticks three times over 3s")
	_check(FIELDS.resist_penalty(w) == 0.0 and not w.has_meta(FIELDS.RESIST_KEY), "resistance debuff expires after 3s")
	_advance_world(boss, 0.4)
	_check(boss.big_fireballs == 2 and _events(boss, "round").size() == 8, "tenth normal attack is the next big fireball")
	AFFLICTIONS.apply_resist_down(probe, 3.0, 0.5, room)
	probe.is_dead = true
	_advance_world(boss, DT)
	_check(probe.get_node_or_null("OperatorAfflictions") == null or probe.get_node("OperatorAfflictions").is_queued_for_deletion(), "dead unit drops its statuses")
	_check(not probe.has_meta(FIELDS.RESIST_KEY), "debuff metadata removed on death")

## 安洁莉娜俯冲：只沿上下左右，占用普攻出手时机，起手0.8秒预警，略快于移速冲160px宽64px，
## 命中1.5物理并浮空2秒；浮空不能移动/翻滚，地面近战不选；领域期间不用；CD15秒。
func _test_angelina_dive() -> void:
	var victim: Variant = _member(Vector2(100, 0), "kingslayer")
	var side: Variant = _member(Vector2(100, 26))
	var outside: Variant = _member(Vector2(100, 60))
	for unit: Variant in [victim, side]:
		unit.dev_invincible = false
		unit.current_hp = 30.0
		unit.shield_cells = 0.0
	var probe: DamageProbe = _probe(Vector2(110, -10))
	var boss: Variant = _boss("enemy_angelina", Vector2.ZERO, true, {"first_skill_delay": 100.0, "move_speed": 34.0})
	var base_speed: float = float(victim.call("_get_effective_move_spped"))
	_advance_world(boss, 5.95)
	_check(_events(boss, "dive").is_empty(), "dive waits for cooldown and the next attack slot (normal attack at 4.5s, dive at 6.0s)")
	_advance_world(boss, 0.15)
	var rounds_before: int = _events(boss, "round").size()
	_check(_events(boss, "dive").size() == 1 and boss.get("_dive_phase") == &"windup" and boss.get("_dive_warning") != null, "dive winds up with a warning band")
	_check(boss.get("_dive_dir") == Vector2.RIGHT, "dive snaps to a cardinal direction")
	_advance_world(boss, 0.6)
	_check(boss.position.length() < 0.01 and boss.get("_dive_phase") == &"windup", "boss holds still during the 0.8s windup")
	_advance_world(boss, 0.25)
	var dash_start: Vector2 = boss.position
	_advance_world(boss, 1.0)
	var dash_speed: float = (boss.position - dash_start).length()
	_check(dash_speed > 34.0 and dash_speed < 34.0 * 1.6, "dive is only slightly faster than walking (%.1f px/s vs 34)" % dash_speed)
	_advance_world(boss, 0.9)
	_check(boss.get("_dive_phase") == &"dash", "still diving across the squad")
	_check(probe.hits.size() == 1 and is_equal_approx(float(probe.hits[0]["damage"]), 1.5) and probe.hits[0]["kind"] == &"direct", "dive deals 1.5 physical")
	_check(FIELDS.airborne(victim) and FIELDS.airborne(side) and FIELDS.airborne(probe) and not FIELDS.airborne(outside), "hit units become airborne, 60px off the line does not")
	var visuals: Node2D = victim.get_node("ActorStatusVisuals") as Node2D
	var sprite: AnimatedSprite2D = victim.get_node("BodySprite") as AnimatedSprite2D
	var ground_position: Vector2 = victim.global_position
	var sprite_base: Vector2 = sprite.position
	visuals.call("_process", 0.2)
	_check(visuals.visible and bool(visuals.get("_airborne")) and sprite.position.y < sprite_base.y, "airborne lifts the sprite and shows wind")
	_check(victim.global_position == ground_position and not bool(visuals.get("_slowed")), "airborne keeps the ground position and does not show slow arcs")
	_check(float(victim.call("_get_effective_move_spped")) == 0.0, "airborne cannot move")
	_check(int(victim.get("dodge_charges")) > 0 and not victim.request_dodge(Vector2.RIGHT), "airborne cannot roll")
	_check(victim.centurion_stun_left <= 0.0 and not victim.status.is_stunned(), "airborne can still attack (not stunned)")
	var enemy: Variant = load("res://resources/enemies/common/chapter4_actor.gd").new()
	enemy.configure(load("res://resources/config/chapter4_unit_catalog.gd").actor_config("rhodes_melee"), "enemy", null, Vector2.ZERO)
	enemy.position = Vector2(100, 12)
	room.add_child(enemy)
	enemy.set_physics_process(false)
	var chosen: Node2D = enemy.choose_target()
	_check(chosen != victim and chosen != side, "ground melee does not pick airborne members")
	_advance_world(boss, 1.9)
	_check(boss.get("_dive_phase") == &"" and boss.position.x > 150.0, "dive travels ~160px (x=%.1f)" % boss.position.x)
	_check(_events(boss, "round").size() == rounds_before, "no normal attacks during the dive")
	_check(_events(boss, "dive_hit").size() == 3, "victim, side member and support in the 64px band are hit (got %d)" % _events(boss, "dive_hit").size())
	_check(not FIELDS.airborne(victim) and _near(float(victim.call("_get_effective_move_spped")), base_speed, 0.01), "airborne ends after 2s and movement returns")
	visuals.call("_process", 0.2)
	_check(sprite.position == sprite_base and not visuals.visible, "landing restores the sprite and clears the wind")
	victim.status.apply_stun(0.5)
	FIELDS.apply(victim, 1, 0.8, 0.0)
	visuals.call("_process", DT)
	_check(visuals.visible and bool(visuals.get("_stunned")) and bool(visuals.get("_slowed")), "direct stun and domain slow show both effects")
	FIELDS.clear(victim, 1)
	victim.status.update(0.5)
	visuals.call("_process", DT)
	_check(not visuals.visible, "stun expiry and domain exit clear both effects")
	_check(victim.request_dodge(Vector2.RIGHT), "rolling allowed again after landing")
	boss.set("_dive_left", 0.0)
	boss.set("_attack_left", 0.0)
	boss.skill_phase = &"active"
	_check(not bool(boss.call("_try_begin_dive", victim)), "no dive while the domain is active")
	boss.skill_phase = &"cooldown"
	boss.skill_left = 100.0
	_check(not bool(boss.call("_try_begin_dive", outside)), "diagonal target outside the cardinal 64px band is not dived")
	boss.call("_end_dive")
	boss.set("_dive_left", 15.0)
	_advance_world(boss, 16.6)
	var dives: Array[Dictionary] = _events(boss, "dive")
	_check(dives.size() >= 2, "dive comes back after its 15s cooldown")
	enemy.queue_free()

## 大火球撞墙即爆、飞满射程也爆（真实物理墙体）。
func _test_fireball_obstacle() -> void:
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rect: RectangleShape2D = RectangleShape2D.new()
	rect.size = Vector2(8, 80)
	shape.shape = rect
	wall.add_child(shape)
	wall.position = Vector2(60, 0)
	room.add_child(wall)
	for _frame: int in range(3):
		await physics_frame
	var ball: Node2D = (load(BIG_FIREBALL_PATH) as Script).new() as Node2D
	ball.set("direction", Vector2.RIGHT)
	room.add_child(ball)
	ball.set_physics_process(false)
	for _frame: int in range(240):
		if bool(ball.get("exploded")):
			break
		ball.call("_physics_process", DT)
	_check(bool(ball.get("exploded")) and ball.global_position.x < 57.0, "big fireball bursts on the wall (x=%.1f)" % ball.global_position.x)
	var free_ball: Node2D = (load(BIG_FIREBALL_PATH) as Script).new() as Node2D
	free_ball.set("direction", Vector2.LEFT)
	free_ball.set("max_distance", 50.0)
	free_ball.position = Vector2(0, -150)
	room.add_child(free_ball)
	free_ball.set_physics_process(false)
	for _frame: int in range(120):
		if bool(free_ball.get("exploded")):
			break
		free_ball.call("_physics_process", DT)
	_check(bool(free_ball.get("exploded")) and _near(float(free_ball.get("traveled")), 50.0, 0.01), "big fireball bursts at the end of its range")
	await process_frame

## 四名干员Boss死亡：倒地身体先出现，播完倒地动作短暂停留后淡出释放，本体同样离场，不留在原地。
func _test_corpse_fade() -> void:
	for key: String in ["enemy_exusiai", "enemy_texas", "enemy_eyjafjalla", "enemy_angelina"]:
		var boss: Variant = _boss(key, Vector2(40, 40))
		boss._take_damage(9999.0, null, &"direct", true)
		_check(boss.is_dead and get_nodes_in_group(&"operator_boss_corpse").size() == 1, key + " leaves a down pose on death")
		var corpse: Node2D = get_nodes_in_group(&"operator_boss_corpse")[0] as Node2D
		var ref: WeakRef = weakref(boss)
		await create_timer(1.0).timeout
		_check(is_instance_valid(corpse) and corpse.modulate.a > 0.5, key + " down pose stays readable briefly")
		await create_timer(3.5).timeout
		_check(get_nodes_in_group(&"operator_boss_corpse").is_empty() and not is_instance_valid(corpse), key + " down pose fades and is freed")
		_check(ref.get_ref() == null, key + " boss actor itself is released")

## 索敌：复用Boss威胁评分（实际伤害者优先于更近者）；打不到当前目标2秒且有人可打时强制换人。
func _test_targeting() -> void:
	var near: Variant = _member(Vector2(100, 0))
	var shooter: Variant = _member(Vector2(-130, 0), "kingslayer")
	var boss: Variant = _boss("enemy_exusiai")
	boss._take_damage(20.0, shooter, &"direct")
	_advance(boss, DT)
	_check(boss.current_target() == shooter, "threat targeting prefers the unit that damaged the boss")
	var far: Variant = _member(Vector2(420, 0), "w")
	boss.set("_combat_target", far)
	boss.set("_target_switch_left", 4.0)
	boss.set("_target_ref", weakref(far))
	boss.set("_forced_left", 0.0)
	_advance(boss, 1.0)
	_check(boss.current_target() == far, "keeps target during switch cooldown")
	_advance(boss, 1.3)
	_check(boss.current_target() != far and _events(boss, "kite_switch").size() == 1, "out-of-range target for 2s -> switch to an engageable unit")
	_check(boss.current_target() == near or boss.current_target() == shooter, "switched target is in range")

## 真实竞技场地形：贴墙时枪口不进墙；站位不选墙角；墙角里的Boss会走到开阔处。
func _test_arena_positioning() -> void:
	var arena: Node2D = (load("res://scene/operator_boss_arena.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(arena)
	current_scene = arena
	for _frame: int in range(3):
		await physics_frame
	arena.call("spawn_boss", "enemy_eyjafjalla")
	var boss: Variant = arena.get("boss")
	boss.set_physics_process(false)
	boss.config = boss.config.duplicate()
	boss.data = boss.config
	for member: Node in arena.get("members"):
		member.set_physics_process(false)
		member.set("dev_invincible", true)
	for ai: Node in arena.get("_ais"):
		ai.set("enabled", false)
	var routes: RefCounted = load("res://scene/world/ground_route_grid.gd").for_room(arena)
	var grid: AStarGrid2D = routes.get("grid") as AStarGrid2D
	var ground: TileMapLayer = arena.get_node("GroundTileMapLayer") as TileMapLayer
	var corner: Vector2i = Vector2i(-999, -999)
	var under_wall: Vector2i = Vector2i(-999, -999)
	for y: int in range(grid.region.position.y, grid.region.end.y):
		for x: int in range(grid.region.position.x, grid.region.end.x):
			var cell: Vector2i = Vector2i(x, y)
			if grid.is_point_solid(cell):
				continue
			var up: bool = grid.is_in_boundsv(cell + Vector2i.UP) and not grid.is_point_solid(cell + Vector2i.UP)
			var left: bool = grid.is_in_boundsv(cell + Vector2i.LEFT) and not grid.is_point_solid(cell + Vector2i.LEFT)
			if not up and under_wall.x == -999:
				under_wall = cell
			if not up and not left and corner.x == -999:
				corner = cell
	_check(under_wall.x != -999 and corner.x != -999, "arena has wall-adjacent and corner cells")
	boss.global_position = ground.to_global(ground.map_to_local(under_wall))
	var base: Vector2 = boss.global_position + Vector2(0, -3)
	var muzzle: Vector2 = boss.call("_muzzle_center")
	_check(boss.call("_line_clear", base, muzzle), "muzzle never inside a wall tile when hugging a wall")
	var members: Array = arena.get("members")
	var target: Node2D = members[0] as Node2D
	var corner_point: Vector2 = ground.to_global(ground.map_to_local(corner))
	_check(float(boss.call("_spot_quality", corner_point, target)) < 0.0, "corner is never a legal station")
	var stations: int = 0
	var bad: int = 0
	for index: int in range(12):
		target.global_position = Vector2(64.0 + 32.0 * float(index), 96.0 + 16.0 * float(index % 5))
		boss.global_position = Vector2(256, 200)
		var station: Vector2 = boss.call("_find_station", target)
		if station.is_finite():
			stations += 1
			var openness: Vector2i = boss.call("_cell_openness", station)
			if openness.x < 7 or openness.y < 1:
				bad += 1
	_check(stations >= 6 and bad == 0, "stations found are open and not under walls (%d found, %d bad)" % [stations, bad])
	boss.global_position = corner_point
	for member: Node in members:
		(member as Node2D).global_position = corner_point + Vector2(40, 40)
	target.global_position = corner_point + Vector2(40, 30)
	for _frame: int in range(240):
		boss._physics_process(DT)
	var after: Vector2i = boss.call("_cell_openness", boss.global_position)
	_check(after.x >= 7 and after.y >= 1, "boss walks out of the corner instead of staying pinned (openness %s)" % str(after))
	arena.queue_free()
	await process_frame
