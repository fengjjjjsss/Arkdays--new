## ===== Three pickup collectible groups through real role entry points =====
extends "res://_tools/tests/support/test_harness.gd"
var state: Node ## Save-independent run state.
var room: Node2D ## Authored fourth-chapter fixture.
var members: Array = [] ## W, Kingslayer and Skull.
var player: Node ## Standalone Player base entry.
var battle: Node ## Real reinforcement owner.

## Wait for autoload initialization.
func _initialize() -> void:
	_run.call_deferred()

## Keep every failure visible.
## Isolate ownership without altering the runtime catalog.
func own(ids: Array) -> void:
	state.set("collectibles", {})
	for id: String in ids:
		state.get("collectibles")[id] = 1

## Load the cached authored Resource, intentionally reused across actors.
func pickup(key: String) -> PickupConfig:
	return load("res://resources/pickups/pickup_" + key + ".tres") as PickupConfig

## Reset transient effects without ticking room combat.
func clear_actor(actor: Node) -> void:
	actor.call("_update_pickup_effects", 100.0)
	if actor.get("sprint_time_left") != null:
		actor.set("sprint_time_left", 0.0)
	actor.set("current_hp", 1.0)
	actor.set("shield_cells", 0.0)

## Every grouped field changes on an independent copy; other groups remain untouched.
func catalog_cases() -> void:
	var specs: Array = [
		["rapid", "duration", 5.0, 7.5, "C055"],
		["spiral", "duration", 6.0, 9.0, "C055"],
		["pierce", "duration", 10.0, 15.0, "C055"],
		["shockwave", "shockwave_damage", 3.0, 4.5, "C055"],
		["medkit", "heal_amount", 1.0, 1.5, "C056"],
		["shield", "shield_cells", 1.0, 1.5, "C056"],
		["speed", "duration", 6.0, 9.0, "C057"],
		["slowfield", "slow_field_duration", 6.0, 9.0, "C057"],
		["silence_field", "duration", 4.0, 6.0, "C057"],
	]
	for spec: Array in specs:
		var source: PickupConfig = pickup(str(spec[0]))
		var field: String = str(spec[1])
		for id: String in ["", "C055", "C056", "C057"]:
			own([] if id.is_empty() else [id])
			var enhanced: PickupConfig = CollectibleCatalog.enhance_pickup(source)
			var expected: float = float(spec[3] if id == str(spec[4]) else spec[2])
			check(is_equal_approx(float(enhanced.get(field)), expected), str(spec[0]) + " isolated " + id)
			check(is_equal_approx(float(source.get(field)), float(spec[2])), str(spec[0]) + " authored resource unchanged")
			if id == str(spec[4]):
				check(enhanced != source, str(spec[0]) + " independent enhanced copy")
				var second: PickupConfig = CollectibleCatalog.enhance_pickup(enhanced)
				check(is_equal_approx(float(second.get(field)), expected), str(spec[0]) + " repeated enhancement idempotent")

## Subclass forwarding and repeated pickups must apply one duration multiplier only.
func duration_cases() -> void:
	var all: Array = [player] + members
	for actor: Node in all:
		var role: String = str(actor.call("effect_role"))
		for id: String in ["", "C055"]:
			own([] if id.is_empty() else [id])
			clear_actor(actor)
			check(bool(actor.call("apply_pickup", pickup("rapid"))), role + " rapid accepted")
			var field: String = "attack_override_left" if role == "kingslayer" else "rapid_buff_time_left"
			var expected: float = 7.5 if id == "C055" else 5.0
			check(is_equal_approx(float(actor.get(field)), expected), role + " rapid duration " + id)
			actor.call("apply_pickup", pickup("rapid"))
			check(is_equal_approx(float(actor.get(field)), expected), role + " repeat refresh never compounds")
			actor.call("apply_pickup", pickup("spiral"))
			field = "sprint_time_left" if role == "kingslayer" else "form_buff_time_left"
			check(is_equal_approx(float(actor.get(field)), 9.0 if id == "C055" else 6.0), role + " state duration " + id)
			if role == "kingslayer":
				check(is_equal_approx(float(actor.get("attack_override_left")), 9.0 if id == "C055" else 6.0), "kingslayer state spin follows sprint " + id)
				check(not bool(actor.call("apply_pickup", pickup("pierce"))) and not bool(actor.call("apply_pickup", pickup("rapid"))), "kingslayer state blocks rapid and pierce " + id)
				actor.set("sprint_time_left", 0.0)
			actor.call("apply_pickup", pickup("pierce"))
			field = "attack_override_left" if role == "kingslayer" else "pierce_buff_time_left"
			expected = (9.0 if id == "C055" else 6.0) if role == "kingslayer" else (15.0 if id == "C055" else 10.0)
			check(is_equal_approx(float(actor.get(field)), expected), role + " pierce duration " + id)
		clear_actor(actor)
		own(["C057"])
		actor.call("apply_pickup", pickup("speed"))
		check(is_equal_approx(float(actor.get("speed_buff_time_left")), 9.0), role + " speed duration")
		clear_actor(actor)

## Healing bonuses compose once after medical group amplification; shield capacity remains authoritative.
func medical_cases() -> void:
	for actor: Node in [player] + members:
		var role: String = str(actor.call("effect_role"))
		for ids: Array in [[], ["C056"], ["C056", "C006"], ["C056", "C029"], ["C056", "C006", "C029"]]:
			own(ids)
			clear_actor(actor)
			actor.set("current_hp", 0.5)
			actor.call("apply_pickup", pickup("medkit"))
			actor.call("apply_pickup", pickup("medkit"))
			var expected: float = 1.5 if ids.has("C056") else 1.0
			if ids.has("C006"):
				expected += 0.5
			if ids.has("C029"):
				expected *= 0.5
			actor.call("_update_pickup_effects", 2.01)
			check(is_equal_approx(float(actor.get("current_hp")), minf(float(actor.call("get_max_health")), 0.5 + expected)), role + " medical once " + str(ids))
		own(["C056"])
		actor.set("shield_cells", 0.0)
		actor.call("apply_pickup", pickup("shield"))
		check(is_equal_approx(float(actor.get("shield_cells")), 1.5), role + " shield plus half")
		var cap: float = float(state.call("get_max_shield_cells", role))
		actor.set("shield_cells", cap - 0.5)
		actor.call("apply_pickup", pickup("shield"))
		check(is_equal_approx(float(actor.get("shield_cells")), cap), role + " shield capped")

## Shockwave damage reaches an actual enemy through each role's inherited pickup path.
func shockwave_cases() -> void:
	var enemy: Node2D = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate() as Node2D
	room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.set_process(false)
	for actor: Node in [player] + members:
		(actor as Node2D).global_position = Vector2(80, 80)
		enemy.global_position = Vector2(88, 80)
		for id: String in ["", "C055", "C056", "C057"]:
			own([] if id.is_empty() else [id])
			enemy.set("current_hp", 100.0)
			var raw: float = 4.5 if id == "C055" else 3.0
			var expected: float = float(enemy.call("resolve_received_damage", raw, &"explosion"))
			actor.call("apply_pickup", pickup("shockwave"))
			check(is_equal_approx(100.0 - float(enemy.get("current_hp")), expected), str(actor.call("effect_role")) + " real shockwave " + id)
	enemy.queue_free()


## Support items apply enhanced configured amounts to the actual selected teammate.
func support_cases() -> void:
	own(["C056"])
	var collector: Node2D = members[0] as Node2D
	var target: Node2D = members[1] as Node2D
	var third: Node2D = members[2] as Node2D
	collector.global_position = Vector2(80, 80)
	target.global_position = Vector2(100, 80)
	third.global_position = Vector2(600, 600)
	target.set("current_hp", 0.5)
	check(bool(collector.call("apply_pickup", pickup("ally_heal"))), "support medical accepted")
	check(is_equal_approx(float(target.get("current_hp")), 2.0), "support medical adds 1.5 once")
	target.set("shield_cells", 0.0)
	check(bool(collector.call("apply_pickup", pickup("ally_shield"))), "support shield accepted")
	check(is_equal_approx(float(target.get("shield_cells")), 1.5), "support shield adds 1.5")
	var cap: float = float(state.call("get_max_shield_cells", "kingslayer"))
	target.set("shield_cells", cap - 0.5)
	collector.call("apply_pickup", pickup("ally_shield"))
	check(is_equal_approx(float(target.get("shield_cells")), cap), "support shield respects capacity")

## Skull wide sharing scales an already enhanced copy without enhancing again in its recipients.
func wide_cases() -> void:
	state.set("role_effect_levels", {"skull": {"sk_wide": 2}})
	own(["C055", "C056", "C057"])
	var skull: Node2D = members[2] as Node2D
	skull.global_position = Vector2(80, 80)
	for index: int in range(2):
		(members[index] as Node2D).global_position = skull.global_position + Vector2(16.0 * float(index + 1), 0)
	for actor: Node in members:
		clear_actor(actor)
	skull.call("apply_pickup", pickup("rapid"))
	check(is_equal_approx(float(skull.get("rapid_buff_time_left")), 7.5), "wide source rapid enhanced once")
	check(is_equal_approx(float(members[0].get("rapid_buff_time_left")), 7.5), "wide W rapid not enhanced twice")
	check(is_equal_approx(float(members[1].get("attack_override_left")), 3.75), "wide Kingslayer rapid half enhanced duration")
	for actor: Node in members:
		clear_actor(actor)
	skull.call("apply_pickup", pickup("medkit"))
	check(is_equal_approx(float(skull.get("_regen_pending")), 1.5), "wide source medical 1.5")
	check(is_equal_approx(float(members[0].get("_regen_pending")), 0.75), "wide medical half without second bonus")
	skull.call("apply_pickup", pickup("speed"))
	check(is_equal_approx(float(members[0].get("speed_buff_time_left")), 9.0), "wide speed duration not multiplied twice")
	state.set("role_effect_levels", {})

## A real cached pickup never accumulates duration across recipients.
func fields_cases() -> void:
	own(["C057"])
	for key: String in ["slowfield", "silence_field"]:
		var actor: Node = members[0]
		var before: Array[Node] = room.get_children()
		actor.call("apply_pickup", pickup(key))
		var found: bool = false
		for node: Node in room.get_children():
			if before.has(node) or node.get("duration") == null:
				continue
			if node.get_script() != null and str(node.get_script().resource_path) in ["res://scene/effects/slow_field.gd", "res://scene/effects/silence_field.gd"]:
				found = true
				check(is_equal_approx(float(node.get("duration")), 9.0 if key == "slowfield" else 6.0), key + " real field lifetime")
		check(found, key + " creates real field")

## Count a frozen queued round independently of how many squads proc.
func roster_count(queue: Array) -> int:
	var result: int = 0
	for entry: Dictionary in queue:
		result += (entry["roster"] as Array).size()
	return result

## Beacon adds one soldier per round, natural rounds keep their base roster; battery clamps to capacity.
func logistics_cases() -> void:
	var rules: Resource = battle.get("rules").duplicate()
	rules.set("max_support_units", 0)
	battle.set("rules", rules)
	battle.set("enabled", true)
	battle.set("completed", false)
	state.set("_w_bomb_override", true)
	state.set("role_effect_levels", {"w": {"w_compatriots": 3}, "kingslayer": {"ks_usurp": 3}, "skull": {"sk_reunion": 3}})
	var rng: RandomNumberGenerator = battle.get("_rng")
	var round_seed: int = 0
	for candidate: int in range(1000):
		rng.seed = candidate
		if str(ReinforcementCatalog.roll_round(rng)[0]["template"]) != "support_placeholder":
			round_seed = candidate
			break
	var baseline: Array = []
	for id: String in ["", "C057"]:
		own([] if id.is_empty() else [id])
		(battle.get("_support_queue") as Array).clear()
		rng.seed = round_seed
		battle.call("_queue_support_round", Vector2(80, 80), true)
		var natural: Array = (battle.get("_support_queue") as Array).duplicate(true)
		if id.is_empty():
			baseline = natural
		else:
			check(roster_count(natural) == roster_count(baseline), "natural reinforcements unaffected by C057")
		(battle.get("_support_queue") as Array).clear()
		rng.seed = round_seed
		check(bool(members[0].call("apply_pickup", pickup("reinforcement_beacon"))), "beacon actual actor accepted " + id)
		var emergency: Array = battle.get("_support_queue")
		check(emergency.size() == 1, "beacon same single squad round " + id)
		check(roster_count(emergency) == roster_count(baseline) + (1 if id == "C057" else 0), "beacon exactly one extra across full round " + id)
	state.set("role_effect_levels", {})
	var fields: Array[String] = ["bomb_cells", "dodge_charges", "grenade_charges"]
	for index: int in range(members.size()):
		var actor: Node = members[index]
		var role: String = str(actor.call("effect_role"))
		var cap: int = int(state.call("get_skill_capacity", role))
		for id: String in ["", "C057"]:
			own([] if id.is_empty() else [id])
			actor.set(fields[index], 0)
			check(bool(actor.call("apply_pickup", pickup("tactical_battery"))), role + " battery accepted " + id)
			check(int(actor.get(fields[index])) == mini(cap, 2 if id == "C057" else 1), role + " battery configured cells " + id)
			actor.set(fields[index], cap - 1)
			actor.call("apply_pickup", pickup("tactical_battery"))
			check(int(actor.get(fields[index])) == cap, role + " battery no capacity overflow")
			check(not bool(actor.call("apply_pickup", pickup("tactical_battery"))), role + " full skill rejects battery")

## All three authored items are unique rare rewards in the general acquisition pool.
func eligibility_cases() -> void:
	own([])
	var eligible: Array[String] = []
	## C057 有3级危机门槛：投放资格按最高等级校验。
	root.get_node("GameState").set("crisis_level", CrisisLevel.max_level())
	for entry: Dictionary in CollectibleCatalog.reward_rows("general", 4):
		eligible.append(str(entry["collectible_id"]))
	root.get_node("GameState").set("crisis_level", CrisisLevel.default_level())
	for id: String in ["C055", "C056", "C057"]:
		var entry: Dictionary = CollectibleCatalog.row(id)
		check(bool(entry.get("enabled", false)), id + " enabled")
		check(bool(entry.get("unique", false)), id + " unique")
		check(str(entry.get("rarity", "")) == "稀有", id + " rare")
		check(str(entry.get("acquisition_pool", "")) == "general", id + " general acquisition")
		check(eligible.has(id), id + " present in unowned reward pool")
		own([id])
		var offered: bool = false
		for candidate: Dictionary in CollectibleCatalog.reward_rows("general", 4):
			offered = offered or str(candidate["collectible_id"]) == id
		check(not offered, id + " excluded after ownership")
		own([])

## The fifth-layer override owns a separate queue and default roster picker.
func fifth_layer_cases() -> void:
	var fifth: Node = load("res://scene/chapter5/chapter5_battle.gd").new() as Node
	var rng: RandomNumberGenerator = fifth.get("support_rng")
	for series: bool in [false, true]:
		state.set("role_effect_levels", {"w": {"w_compatriots": 3}, "kingslayer": {"ks_usurp": 3}, "skull": {"sk_reunion": 3}} if series else {})
		for round_seed: int in range(12):
			var baseline: Array = []
			for id: String in ["", "C057"]:
				own([] if id.is_empty() else [id])
				(fifth.get("_support_queue") as Array).clear()
				rng.seed = round_seed
				fifth.call("_queue_support_round", Vector2(80, 80), true)
				var natural: Array = (fifth.get("_support_queue") as Array).duplicate(true)
				if id.is_empty():
					baseline = natural
				check(roster_count(natural) == roster_count(baseline), "fifth natural unaffected " + id)
				check(natural.size() == baseline.size(), "fifth natural squad count unchanged")
				(fifth.get("_support_queue") as Array).clear()
				rng.seed = round_seed
				fifth.call("_queue_support_round", Vector2(80, 80), false)
				var emergency: Array = fifth.get("_support_queue")
				check(emergency.size() == baseline.size(), "fifth beacon keeps squad count " + id)
				check(roster_count(emergency) == roster_count(baseline) + (1 if id == "C057" else 0), "fifth beacon exactly one round extra " + id)
				for entry: Dictionary in emergency:
					check(str(entry.get("source", "")) == "beacon", "fifth beacon queue source")
	fifth.free()
	state.set("role_effect_levels", {})


## Initialize a genuine authored party and dispose every scene before quitting.
func _run() -> void:
	state = root.get_node("GameState")
	state.call("reset_run")
	room = (load("res://scene/chapter4/chapter4_normal_1.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	for frame: int in range(8):
		await process_frame
	room.process_mode = Node.PROCESS_MODE_DISABLED
	room.get_node("MainlineSquad").set("cinematic", false)
	room.get_node("UI").set("level_intro_playing", false)
	members = room.get_node("MainlineSquad").get("members")
	battle = room.get_node("WaveSpawner")
	player = (load("res://scene/player.tscn") as PackedScene).instantiate()
	room.add_child(player)
	player.remove_from_group("player")
	eligibility_cases()
	catalog_cases()
	duration_cases()
	medical_cases()
	shockwave_cases()
	support_cases()
	wide_cases()
	fields_cases()
	logistics_cases()
	fifth_layer_cases()
	current_scene = null
	room.queue_free()
	await process_frame
	state.call("reset_run")
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.3, true, false, true).timeout
	print("PICKUP_COLLECTIBLES_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
