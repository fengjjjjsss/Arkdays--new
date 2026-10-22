## ===== Pickup balance: real Player, SquadActor and SkullActor entry points =====
extends "res://_tools/tests/support/test_harness.gd"

var room: Node
var members: Array = []

## Autoloads must initialize before the real training scene.
func _initialize() -> void:
	_run.call_deferred()

## Collect failures without hiding later regressions.
## Load the actual authored pickup.
func pickup(key: String) -> Resource:
	return load("res://resources/pickups/pickup_" + key + ".tres")

## Verify base-relative speed, attack rate and independent expiry.
func ordinary_cases(actor: Node) -> void:
	var label: String = str(actor.get_script().resource_path)
	var move_before: float = float(actor.call("_get_effective_move_spped"))
	var fire_before: float = float(actor.call("_get_effective_fire_interval"))
	check(bool(actor.call("apply_pickup", pickup("speed"))), label + " speed accepted")
	check(is_equal_approx(float(actor.call("_get_effective_move_spped")), move_before * 1.5), label + " speed x1.5")
	check(is_equal_approx(float(actor.get("speed_buff_time_left")), 6.0), label + " speed lasts six seconds")
	check(bool(actor.call("apply_pickup", pickup("rapid"))), label + " rapid accepted")
	check(is_equal_approx(float(actor.call("_get_effective_fire_interval")), fire_before / 1.35), label + " ordinary attack rate x1.35")
	check(is_equal_approx(float(actor.get("rapid_buff_time_left")), 5.0), label + " rapid lasts five seconds")
	actor.call("_update_pickup_effects", 5.01)
	check(float(actor.get("speed_buff_time_left")) > 0.9, label + " speed survives rapid expiry")
	check(is_zero_approx(float(actor.get("rapid_buff_time_left"))), label + " rapid expires first")
	actor.call("_update_pickup_effects", 1.0)
	check(is_equal_approx(float(actor.call("_get_effective_move_spped")), move_before), label + " speed expires independently")
	check(is_equal_approx(float(actor.call("_get_effective_fire_interval")), fire_before), label + " rapid restores ordinary rate")
	actor.set("base_move_speed_multiplier", 1.2)
	actor.set("currrunt_move_speed_multiplier", 1.2)
	move_before = float(actor.call("_get_effective_move_spped"))
	actor.call("apply_pickup", pickup("speed"))
	check(is_equal_approx(float(actor.call("_get_effective_move_spped")), move_before * 1.5), label + " speed remains relative with changed base")
	actor.call("_update_pickup_effects", 6.01)
	check(is_equal_approx(float(actor.call("_get_effective_move_spped")), move_before), label + " changed base restored")
	actor.set("current_hp", 1.0)
	check(bool(actor.call("apply_pickup", pickup("medkit"))), label + " medical accepted")
	check(is_equal_approx(float(actor.get("_regen_time_left")), 2.0), label + " medical delay two seconds")
	actor.call("_update_pickup_effects", 0.75)
	actor.call("apply_pickup", pickup("medkit"))
	check(is_equal_approx(float(actor.get("_regen_time_left")), 1.25), label + " repeated medical preserves due time")
	actor.call("_update_pickup_effects", 1.26)
	check(is_equal_approx(float(actor.get("current_hp")), 2.0), label + " repeated medical heals exactly once")
	check(is_zero_approx(float(actor.get("_regen_pending"))), label + " pending medical cleared")

## Form overrides retain W precedence while Skull rapid multiplies both attack modes.
func form_cases(w: Node, skull: Node) -> void:
	w.call("apply_pickup", pickup("spiral"))
	var form_interval: float = float(w.call("_get_effective_fire_interval"))
	w.call("apply_pickup", pickup("rapid"))
	check(is_equal_approx(float(w.call("_get_effective_fire_interval")), form_interval), "W spiral retains rate precedence")
	check(is_equal_approx(float(w.get("form_buff_time_left")), 6.0), "W state duration remains six")
	w.call("_update_pickup_effects", 4.01)
	w.call("apply_pickup", pickup("rapid"))
	w.call("_update_pickup_effects", 2.0)
	check(is_equal_approx(float(w.call("_get_effective_fire_rate_mutiplier")), 0.5 * 1.35), "W refreshed rapid resumes after form")
	skull.call("apply_pickup", pickup("spiral"))
	var skull_interval: float = float(skull.call("_get_effective_fire_interval"))
	skull.call("apply_pickup", pickup("rapid"))
	check(is_equal_approx(float(skull.call("_get_effective_fire_interval")), skull_interval / 1.35), "Skull state rate multiplied x1.35")

## Kingslayer duration, rate scaling and restoration use the real override machinery.
func melee_cases(ks: Node) -> void:
	var normal: float = float(ks.call("get_attack_interval"))
	ks.call("apply_pickup", pickup("rapid"))
	check(is_equal_approx(float(ks.get("attack_override_left")), 5.0), "Kingslayer spin five seconds")
	check(is_equal_approx(float(ks.call("get_attack_interval")), normal / 1.35), "Kingslayer spin x1.35 ordinary attack rate")
	ks.call("_update_pickup_effects", 5.01)
	check(int(ks.get("attack_override")) == 0, "Kingslayer spin expires")
	check(is_equal_approx(float(ks.call("get_attack_interval")), normal), "Kingslayer ordinary attack restored")
	ks.call("apply_pickup", pickup("pierce"))
	check(is_equal_approx(float(ks.get("attack_override_left")), 6.0), "Kingslayer thrust six seconds")
	ks.call("_update_pickup_effects", 6.01)
	check(int(ks.get("attack_override")) == 0, "Kingslayer thrust expires")

## Healing prioritizes percentage rather than absolute HP or distance, then nearest ties.
func support_cases(collector: Node2D, near: Node2D, far: Node2D) -> void:
	collector.global_position = Vector2(80, 80)
	near.global_position = Vector2(90, 80)
	far.global_position = Vector2(160, 80)
	near.set("current_hp", float(near.call("get_max_health")) * 0.6)
	far.set("current_hp", float(far.call("get_max_health")) * 0.25)
	var near_hp: float = float(near.get("current_hp"))
	var far_hp: float = float(far.get("current_hp"))
	check(bool(collector.call("apply_pickup", pickup("ally_heal"))), "support medical accepted")
	check(is_equal_approx(float(near.get("current_hp")), near_hp), "higher percentage nearby ally not healed")
	check(float(far.get("current_hp")) > far_hp, "lowest percentage farther ally healed")
	near.set("current_hp", float(near.call("get_max_health")) * 0.5)
	far.set("current_hp", float(far.call("get_max_health")) * 0.5)
	near_hp = float(near.get("current_hp"))
	far_hp = float(far.get("current_hp"))
	collector.call("apply_pickup", pickup("ally_heal"))
	check(float(near.get("current_hp")) > near_hp, "nearest wins equal percentages")
	check(is_equal_approx(float(far.get("current_hp")), far_hp), "distant equal percentage unchanged")
	near.set("current_hp", float(near.call("get_max_health")))
	far.set("current_hp", 0.5)
	far.global_position = collector.global_position + Vector2(161, 0)
	check(not bool(collector.call("apply_pickup", pickup("ally_heal"))), "out of radius ally cannot consume support medical")
	check(is_equal_approx(float(far.get("current_hp")), 0.5), "out of radius ally unchanged")
	far.global_position = collector.global_position + Vector2(80, 0)
	far.set("is_downed", true)
	check(not bool(collector.call("apply_pickup", pickup("ally_heal"))), "downed ally cannot consume support medical")
	far.set("is_downed", false)

## Keep instantaneous and field parameters in the same authored balance contract.
func resource_cases() -> void:
	var shock: Resource = pickup("shockwave")
	check(is_equal_approx(float(shock.get("shockwave_radius")), 80.0), "shock radius eighty")
	check(is_equal_approx(float(shock.get("shockwave_damage")), 3.0), "shock damage three")
	var slow: Resource = pickup("slowfield")
	check(is_equal_approx(float(slow.get("slow_field_duration")), 6.0), "slow six seconds")
	check(is_equal_approx(float(slow.get("slow_field_radius")), 80.0), "slow radius unchanged")
	check(is_equal_approx(float(slow.get("slow_field_multiplier")), 0.4), "slow multiplier unchanged")
	check(is_equal_approx(float(pickup("silence_field").get("duration")), 4.0), "silence four seconds")
	check(is_equal_approx(float(pickup("pierce").get("duration")), 10.0), "ranged pierce ten seconds")

## Run isolated from saves, freeze AI, then free real scene resources.
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	room = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate()
	root.add_child(room)
	current_scene = room
	await process_frame
	await physics_frame
	room.set_process(false)
	room.set_physics_process(false)
	members = room.get("members")
	var w: Node
	var ks: Node
	var skull: Node
	for actor: Node in members:
		actor.set_physics_process(false)
		actor.set_process(false)
		actor.get_node("ShootingTimer").stop()
		if str(actor.get("role_id")) == "w":
			w = actor
		elif str(actor.get("role_id")) == "kingslayer":
			ks = actor
		else:
			skull = actor
	for ai: Node in room.get("_ais"):
		ai.set_physics_process(false)
	var player: Node = (load("res://scene/player.tscn") as PackedScene).instantiate()
	room.add_child(player)
	player.set_process(false)
	player.set_physics_process(false)
	player.get_node("ShootingTimer").stop()
	ordinary_cases(player)
	player.remove_from_group("player")
	ordinary_cases(w)
	ordinary_cases(skull)
	melee_cases(ks)
	form_cases(w, skull)
	support_cases(w as Node2D, ks as Node2D, skull as Node2D)
	resource_cases()
	current_scene = null
	room.queue_free()
	await process_frame
	root.get_node("GameState").call("reset_run")
	members.clear()
	room = null
	player = null
	w = null
	ks = null
	skull = null
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.4, true, false, true).timeout
	print("PICKUP_BALANCE_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
