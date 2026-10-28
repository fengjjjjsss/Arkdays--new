## ===== 四名干员Boss攻击模组回归（docs/assets.md 验收要点） =====
## 运行：godot --headless --path . --script res://_tools/tests/combat/test_operator_boss_combat.gd
## Boss 物理帧由脚本以固定步长手动推进（不依赖实时），逐轮核对数量、起点间隔、
## 技能持续与CD边界、伤害类型、领域进出与清理。
extends "res://_tools/tests/support/test_harness.gd"

const DT: float = 1.0 / 60.0
const FIELDS: Script = preload("res://scene/chapter5/operator_field_effects.gd")
const FIELD_SCRIPT: Script = preload("res://scene/chapter5/operator_boss_field.gd")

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

func _boss(key: String, point: Vector2 = Vector2.ZERO) -> Variant:
	var boss: Variant = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate()
	## 测试只核时序与判定：复制配置并把移速置0，避免无导航测试房里走位改变距离。
	boss.config = boss.config.duplicate()
	boss.config.move_speed = 0.0
	boss.position = point
	room.add_child(boss)
	boss.set_physics_process(false)
	boss.record_events = true
	boss.rng.seed = 7
	return boss

func _advance(boss: Variant, seconds: float) -> void:
	for _frame: int in range(roundi(seconds / DT)):
		boss._physics_process(DT)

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
	await _test_corpse_fade()
	_clear_room()
	await _test_arena_positioning()
	print("OPERATOR_BOSS checks=%d failures=%d" % [checks, failures])
	print("OPERATOR_BOSS_PASS" if failures == 0 else "OPERATOR_BOSS_FAILED")
	quit(1 if failures > 0 else 0)

## 用户确认的生命/防御/法抗与技能时间表。
func _test_configs() -> void:
	var expected: Dictionary = {
		"enemy_exusiai": [250, 0.5, 0.0, 10.0, 25.0], "enemy_texas": [300, 1.5, 0.5, 10.0, 15.0],
		"enemy_eyjafjalla": [250, 0.0, 2.5, 5.0, 30.0], "enemy_angelina": [250, 0.5, 2.5, 15.0, 25.0],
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

## 艾雅法拉：普通双火球/1秒（全法伤）；技能5向/0.2秒共25轮125枚，72°等分并整体旋转。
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
	_check(_near(t1 - t0, 5.0, DT + 0.001), "eyja skill 5s")
	_check(_near(float(starts[1]["t"]) - t1, 30.5, DT * 3.0 + 0.001), "eyja 30s CD after end (+0.5 windup)")
	var windmill: Array[Dictionary] = []
	var all_spell: bool = true
	for event: Dictionary in _events(boss, "shot"):
		all_spell = all_spell and event["kind"] == &"spell"
		if float(event["t"]) >= t0 - 0.001 and float(event["t"]) < t1 - 0.001:
			windmill.append(event)
	_check(all_spell, "eyja every fireball is spell")
	_check(windmill.size() == 125, "eyja 125 windmill shots (got %d)" % windmill.size())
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
