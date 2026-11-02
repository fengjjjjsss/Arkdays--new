## ===== Reinforcement configuration and real Chapter4Actor integration =====
extends "res://_tools/tests/support/test_harness.gd"
var gs: Node
var battle: Node
var room: Node2D
var actors: Array = []
var all_seed: int = -1

## Initialize after autoloads.
func _initialize() -> void:
	_run.call_deferred()

## Preserve failed evidence and stop with a nonzero result.
## Wait for genuine authored party initialization, then freeze combat inputs.
func enter(path: String) -> void:
	check(change_scene_to_file(path) == OK, "load " + path)
	await scene_changed
	room = current_scene as Node2D
	battle = room.get_node_or_null("WaveSpawner")
	battle.set_process(false)
	for frame: int in range(12):
		await physics_frame
	room.process_mode = Node.PROCESS_MODE_DISABLED
	var manager: Node = room.get_node_or_null("MainlineSquad")
	if manager != null:
		manager.set("cinematic", false)
		actors = manager.get("members")
	battle.set("enabled", true)

## Build cumulative level ownership without bypassing catalog level lookup.
func own(level: int, extra: bool = false) -> void:
	gs.set("role_effect_levels", {"w":{"w_compatriots":level}, "kingslayer":{"ks_usurp":level}, "skull":{"sk_reunion":level}})
	gs.set("collectibles", {"C045":1} if extra else {})

## Seeded draws verify independent procs, at most one series squad per round and exact cumulative rosters.
func roll_cases() -> void:
	var catalog: Script = load("res://scene/combat/reinforcement_catalog.gd") as Script
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	own(0)
	var default: Array = catalog.call("roll_round", rng)
	check(default.size() == 1 and default[0]["roster"].size() == 3, "no effects retains default three")
	own(0, true)
	default = catalog.call("roll_round", rng)
	check(default[0]["roster"].size() == 4, "C045 adds default base soldier")
	own(3)
	var counts: Dictionary = {}
	var stacked: int = 0
	rng.seed = 4811
	for index: int in range(4000):
		var round: Array = catalog.call("roll_round", rng)
		if round.size() != 1:
			stacked += 1
		for squad: Dictionary in round:
			var key: String = str(squad["template"])
			counts[key] = int(counts.get(key, 0)) + 1
	for key: String in ["support_compatriots", "support_usurp", "support_reunion"]:
		check(int(counts.get(key, 0)) > 800 and int(counts.get(key, 0)) < 1070, "series share of replacements " + key)
	check(stacked == 0, "series squads replace the default instead of stacking")
	for seed_value: int in range(1000):
		rng.seed = seed_value
		if str((catalog.call("roll_round", rng) as Array)[0]["template"]) != "support_placeholder":
			all_seed = seed_value
			break
	check(all_seed >= 0, "reproducible series squad seed")
	for level: int in range(1, 4):
		own(level, true)
		rng.seed = all_seed
		var round: Array = catalog.call("roll_round", rng)
		check(round.size() == 1 and str(round[0]["template"]) != "support_placeholder", "one series squad replaces default level %d" % level)
		for squad: Dictionary in round:
			check(squad["roster"].size() == [4,6,7][level - 1], "cumulative tier + one base " + str(squad["template"]))
	own(3, true)
	var definitions: Dictionary = catalog.call("config")
	for series: Dictionary in definitions["series"]:
		for tier: Array in series["tiers"]:
			for key: String in tier:
				# lint:ignore missing_resource — dynamic roster paths are verified by loading every configured key.
				var data: Resource = load("res://resources/config/%s.tres" % key)
				check(data != null and data.get("enemy_frames") != null and float(data.get("pickup_drop_chance")) == 0.0, "configured friendly art and no drops " + key)

## 余烬行军升级的重装位必须实际生成第三层黑甲大盾兵，而非同名暴徒贴图。
func defender_case() -> void:
	var catalog: Script = load("res://scene/combat/reinforcement_catalog.gd") as Script
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var expected_frames: SpriteFrames = load("res://resources/animation/sarkaz/enemy_sarkaz_shieldman_frames.tres") as SpriteFrames
	for level: int in range(1, 4):
		gs.set("role_effect_levels", {"skull":{"sk_reunion":level}})
		gs.set("collectibles", {})
		var selected: Dictionary = {}
		for value: int in range(100):
			rng.seed = value
			var round: Array = catalog.call("roll_round", rng)
			if str(round[0]["template"]) == "support_reunion":
				selected = round[0]
				break
		check(not selected.is_empty(), "余烬行军%d实际抽签可触发" % level)
		if selected.is_empty():
			continue
		var unit: Node2D = battle.call("_spawn_unit", "support_reunion", "support", Vector2(160,96), "", "", selected["roster"]) as Node2D
		var defenders: int = 0
		var rioters: int = 0
		for member: Node in unit.get("members"):
			if str(member.get("actor_data").get("actor_id")) == "support_rioter":
				rioters += 1
				check(member.get("actor_data").get("enemy_frames") == load("res://resources/animation/reunion/reunion_rioter_frames.tres"), "暴徒使用现有暴徒动画")
				check(member.is_in_group(&"chapter4_support") and not member.is_in_group(&"enemy"), "暴徒以友军身份实际生成")
			if str(member.get("actor_data").get("actor_id")) != "support_defender":
				continue
			defenders += 1
			var data: Resource = member.get("actor_data") as Resource
			check(data.get("enemy_frames") == expected_frames, "重装位共用第三层黑甲大盾动画")
			check(str(data.get("display_name")) == "重装防御者" and is_equal_approx(float(data.get("visual_scale")),1.0), "重装名称与烘焙后32px素材1:1显示")
			check(expected_frames.has_animation(&"move") and expected_frames.has_animation(&"attack") and expected_frames.has_animation(&"death"), "重装有完整行走攻击倒地动作")
			check(member.is_in_group(&"chapter4_support") and not member.is_in_group(&"enemy") and float(member.get("current_hp")) > 0.0, "重装以存活友军身份落地")
		check(rioters == 3, "余烬行军各级保留三名暴徒")
		check(defenders == (0 if level == 1 else 1), "余烬行军I无重装，II及III恰有一名")
		for member: Node in (unit.get("members") as Array).duplicate():
			unit.call("consume_member", member)
		battle.call("_prune_units")

## Real formations retain queues under the unit cap and emergency calls leave timers untouched.
func battle_cases() -> void:
	own(3, true)
	var rules: Resource = battle.get("rules").duplicate()
	rules.set("max_support_units", 1)
	battle.set("rules", rules)
	var rng: RandomNumberGenerator = battle.get("_rng")
	rng.seed = all_seed
	var doors: Array = battle.get("doors")
	var timers: Array[float] = []
	var selected_gate: Node2D = doors[doors.size() - 1] as Node2D
	selected_gate.set("captured", true)
	var allied_gates: int = 0
	for door: Node in doors:
		if door.get("initial_blue") != true or door.get("captured") == true:
			allied_gates += 1
	check(allied_gates >= 2, "authored room has multiple friendly entrances for emergency probe")
	var leader: Node2D = actors[0] as Node2D
	var old_position: Vector2 = leader.global_position
	leader.global_position = selected_gate.global_position
	for door: Node in doors:
		door.set("support_left", 11.0)
		timers.append(float(door.get("support_left")))
	check(bool(battle.call("request_emergency_reinforcements")), "emergency accepted during combat")
	check(int(battle.call("_team_count", "support")) == 1, "emergency respects formation cap")
	check((battle.get("_support_queue") as Array).is_empty(), "multi-entrance emergency rolls exactly one single-squad round")
	for index: int in range(doors.size()):
		check(is_equal_approx(float(doors[index].get("support_left")), timers[index]), "emergency leaves normal timer unchanged")
	var units: Array = battle.get("units")
	var support: Node = units[0]
	check((support as Node2D).global_position.is_equal_approx(selected_gate.global_position + (selected_gate.get("spawn_offset") as Vector2)), "emergency uses nearest friendly entrance")
	leader.global_position = old_position
	check((support.get("members") as Array).size() == 7, "C045 applies to actual tier three formation")
	var member: Node = support.get("members")[0]
	check(member.get_script().get_global_name() == "Chapter4Actor", "uses adapted actor rather than hostile script")
	check(member.is_in_group("chapter4_support") and not member.is_in_group("enemy") and str(member.get("team")) == "support", "friendly group and ownership")
	check(float(member.get("current_hp")) > 0.0, "real support initialized with finite health")
	battle.call("_queue_support_round", selected_gate.global_position, false)
	battle.call("_flush_support_queue")
	var before: int = (battle.get("_support_queue") as Array).size()
	check(before == 1, "a second round waits in the queue while the cap is full")
	for actor: Node in (support.get("members") as Array).duplicate():
		support.call("consume_member", actor)
	battle.call("_prune_units")
	battle.call("_flush_support_queue")
	check((battle.get("_support_queue") as Array).size() == before - 1 and int(battle.call("_team_count", "support")) == 1, "queued squad deploys after cap frees")
	gs.set("collectibles", {"C044":1})
	battle.call("_process_support_reinforcements", 0.0)
	for door: Node in doors:
		check(is_equal_approx(float(door.get("support_interval")), 18.0), "C044 changes real interval 20 to 18")

## Exercise actual animation-completion damage and faction-safe projectiles for every new actor.
func combat_cases() -> void:
	var catalog: Script = load("res://scene/combat/reinforcement_catalog.gd") as Script
	var all_keys: Dictionary = {}
	for series: Dictionary in catalog.call("config")["series"]:
		for tier: Array in series["tiers"]:
			for key: String in tier:
				all_keys[key] = true
	var origin: Vector2 = (actors[0] as Node2D).global_position
	for key: String in all_keys:
		var friendly: Node2D = battle.call("_spawn_unit", "support_compatriots", "support", origin, "", "", [key]) as Node2D
		var hostile: Node2D = battle.call("_spawn_unit", "weak_squad_rhodes3", "enemy", origin + Vector2(8, 0), "", "", ["rhodes_melee"]) as Node2D
		var fighter: Node2D = friendly.get("members")[0] as Node2D
		var target: Node2D = hostile.get("members")[0] as Node2D
		fighter.global_position = origin
		target.global_position = origin + Vector2(8, 0)
		target.set("current_hp", 100.0)
		var before: float = float(target.get("current_hp"))
		var weapon: Node = fighter.get("weapon")
		var laser: bool = str(fighter.get("actor_data").get("weapon_mode")) == "laser"
		var mortar: bool = str(fighter.get("actor_data").get("weapon_mode")) == "mortar"
		var shells: Array[float] = []
		if mortar:
			weapon.connect(&"shell_released", func(_point: Vector2, _flight: float, damage: float) -> void: shells.append(damage))
		weapon.set("support_hit_chance", 1.0)
		check(bool(weapon.call("begin", target)), "friendly weapon begins " + key)
		weapon.call("_animation_finished")
		if mortar:
			check(shells.size() == 1 and shells[0] > 0.0, "mortar reinforcement keeps its single friendly shell " + key)
		elif fighter.get("actor_data").get("ranged") == true and not laser:
			var bullet_found: bool = false
			for child: Node in room.get_children():
				if child.get("attacker_team") == "support" and child.has_method("_on_body_entered") and not child.is_queued_for_deletion():
					bullet_found = true
					child.queue_free()
			check(not bullet_found, "ranged reinforcement resolves directly without projectile actor " + key)
		if laser:
			check(is_instance_valid(weapon.get("_beam")), "laser reinforcement keeps its beam " + key)
		elif not mortar:
			check(float(target.get("current_hp")) < before, "reinforcement actually damages opposing actor " + key)
		var hp: float = float(fighter.get("current_hp"))
		fighter.call("_take_damage", 5.0, actors[0])
		check(is_equal_approx(float(fighter.get("current_hp")), hp), "party attacks do not hurt reinforcement " + key)
		friendly.queue_free()
		hostile.queue_free()

## 我方非激光直射：命中率0时不掉血；真实随机下命中比例接近75%，全程不生成子弹演员。
func direct_fire_cases() -> void:
	var origin: Vector2 = (actors[0] as Node2D).global_position
	var friendly: Node2D = battle.call("_spawn_unit", "support_compatriots", "support", origin, "", "", ["support_sarkaz_archer"]) as Node2D
	var hostile: Node2D = battle.call("_spawn_unit", "weak_squad_rhodes3", "enemy", origin + Vector2(8, 0), "", "", ["rhodes_melee"]) as Node2D
	var fighter: Node2D = friendly.get("members")[0] as Node2D
	var target: Node2D = hostile.get("members")[0] as Node2D
	fighter.global_position = origin
	target.global_position = origin + Vector2(8, 0)
	target.set("current_hp", 100000.0)
	var weapon: Node = fighter.get("weapon")
	weapon.set("support_hit_chance", 0.0)
	var before: float = float(target.get("current_hp"))
	weapon.call("begin", target)
	weapon.call("_animation_finished")
	check(is_equal_approx(float(target.get("current_hp")), before), "direct fire miss deals no damage")
	weapon.set("support_hit_chance", 0.75)
	var hits: int = 0
	for index: int in range(400):
		before = float(target.get("current_hp"))
		weapon.call("begin", target)
		weapon.call("_animation_finished")
		if float(target.get("current_hp")) < before:
			hits += 1
	check(hits >= 260 and hits <= 340, "direct fire hit ratio near 75%%: %d/400" % hits)
	var bullets: int = 0
	for child: Node in room.get_children():
		if child.get("attacker_team") == "support" and child.has_method("_on_body_entered"):
			bullets += 1
	check(bullets == 0, "direct fire leaves no projectile actors")
	friendly.queue_free()
	hostile.queue_free()

## Each role gains exactly its own cell; a full role leaves a real ground pickup alive.
func pickup_cases() -> void:
	var battery: Resource = load("res://resources/pickups/pickup_tactical_battery.tres")
	var beacon: Resource = load("res://resources/pickups/pickup_reinforcement_beacon.tres")
	gs.set("_w_bomb_override", true)
	var fields: Array[String] = ["bomb_cells", "dodge_charges", "grenade_charges"]
	for index: int in range(actors.size()):
		var actor: Node = actors[index]
		actor.set(fields[index], 0)
		var before: Array[int] = []
		for other_index: int in range(actors.size()):
			before.append(int(actors[other_index].get(fields[other_index])))
		check(bool(actor.call("apply_pickup", battery)), "battery accepted by role " + str(index))
		check(int(actor.get(fields[index])) == 1, "battery immediately restores one own charge " + str(index))
		for other_index: int in range(actors.size()):
			if other_index != index:
				check(int(actors[other_index].get(fields[other_index])) == before[other_index], "battery never recharges another role")
		actor.set(fields[index], int(gs.call("get_skill_capacity", gs.call("role_of", actor))))
		check(not bool(actor.call("apply_pickup", battery)), "full skill cannot consume battery")
	var pickup: Node2D = (load("res://scene/pickup.tscn") as PackedScene).instantiate() as Node2D
	pickup.set("config", battery)
	room.add_child(pickup)
	pickup.call("_on_body_entered", actors[0])
	check(not pickup.is_queued_for_deletion() and not bool(pickup.get("_pickup_claimed")), "full W leaves actual battery on ground")
	actors[0].set("bomb_cells", 0)
	pickup.call("_on_body_entered", actors[0])
	check(pickup.is_queued_for_deletion() and int(actors[0].get("bomb_cells")) == 1, "real battery consumed only on effective recharge")
	var jackpot: Array = actors[0].call("_jackpot_drop_paths")
	check(jackpot.size() == 7 and jackpot.has("res://resources/pickups/pickup_reinforcement_beacon.tres"), "chapter four W jackpot adds beacon")
	check(not jackpot.has("res://resources/pickups/pickup_tactical_battery.tres"), "battery does not enter W jackpot")
	var pending: int = (battle.get("_support_queue") as Array).size()
	check(bool(actors[0].call("apply_pickup", beacon)), "beacon triggers additional real queued round")
	check((battle.get("_support_queue") as Array).size() > pending, "beacon adds work while capped")

## Weighted new pickups occur only in chapter four; earlier rooms keep their authored pool.
func drop_cases() -> void:
	var source: Node2D = (load("res://resources/enemies/common/enemy_basic.tscn") as PackedScene).instantiate() as Node2D
	room.add_child(source)
	source.set_physics_process(false)
	for index: int in range(300):
		var legacy_drop: Resource = source.call("_roll_drop_config")
		check(int(legacy_drop.get("pickup_type")) not in [12,13],"legacy actor does not inherit a global reinforcement pool")
	var unit: Node = battle.call("_spawn_unit","weak_squad_rhodes3","enemy",Vector2(160,96),"","",["helicopter"])
	var carrier: Node = unit.get("members")[0]
	var seen: Dictionary = {}
	for index: int in range(300):
		var drop: Resource = carrier.call("_roll_drop_config")
		seen[int(drop.get("pickup_type"))] = true
	check(seen.has(12) and seen.has(13), "authored helicopter pool includes both new pickups")
	source.queue_free()

## Run authored room, role, queue, pickup and chapter-boundary coverage.
func _run() -> void:
	gs = root.get_node("GameState")
	gs.call("reset_run")
	roll_cases()
	await enter("res://scene/chapter4/chapter4_normal_1.tscn")
	defender_case()
	battle_cases()
	combat_cases()
	direct_fire_cases()
	pickup_cases()
	drop_cases()
	await enter("res://scene/chapter4/chapter4_boss.tscn")
	check(bool(battle.call("request_emergency_reinforcements")), "final boss accepts extra reinforcement round")
	check(int(battle.call("_team_count", "support")) > 0, "final boss creates real friendly actors")
	await enter("res://scene/chapter4/chapter4_hidden.tscn")
	battle.call("step",21.0)
	check(int(battle.call("_team_count","support")) == 0,"pure boss has no unsolicited natural reinforcement without a beacon")
	for member: Node in actors:
		member.set("is_controlled",false)
	var selected: Node2D = actors[0] as Node2D
	for member: Node in actors:
		if str(gs.call("role_of",member)) == str(gs.get("squad_controlled_role")):
			selected = member as Node2D
	check((battle.call("_support_fallback_point") as Vector2).is_equal_approx(selected.global_position),"autopilot uses controlled role identity instead of spawning at origin")
	check(bool(battle.call("request_emergency_reinforcements")), "pure boss accepts combat reinforcement without gate")
	check(int(battle.call("_team_count", "support")) > 0, "pure boss reinforcement deployed")
	battle.call("step", 0.0)
	check(not bool(battle.get("completed")), "support update does not bypass resident boss victory")
	await enter("res://scene/chapter3/chapter3_quarry.tscn")
	check((actors[0].call("_jackpot_drop_paths") as Array).size() == 6, "earlier chapter W jackpot keeps original six")
	check(not bool(actors[0].call("apply_pickup", load("res://resources/pickups/pickup_tactical_battery.tres"))), "earlier chapter rejects developer battery")
	check((load("res://scene/combat/reinforcement_catalog.gd") as Script).call("extra_drop_paths", room).is_empty(), "earlier chapter has no new drops")
	actors.clear()
	battle = null
	current_scene = null
	room.queue_free()
	await process_frame
	room = null
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("REINFORCEMENTS_RESULT: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)