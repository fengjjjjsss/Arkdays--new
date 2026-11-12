## ===== Collectible phases 2-3 (C021-C032): real actors, shared hooks, rewards and doors =====
extends "res://_tools/tests/support/test_harness.gd"
var state: Node = null ## Autoload fetched after initialization.
var rewards: Script = null ## Loaded dynamically after autoloads exist.
const BOSS_TYPE: int = 4 ## EnemyConfig.EnemyType.BOSS (enum order BASIC,SHELLED,FAST_SMALL,BOMBER,BOSS,RANGED).
const HANDOFF: StringName = &"collectible_handoff_damage" ## Mirrors CollectibleCombat.HANDOFF_META without static preload.

## Defer tests until autoloads exist.
func _initialize() -> void:
	_run.call_deferred()

## Collect failures without skipping independent cases.
## Set selected ownership directly to isolate one production effect.
func _own(ids: Array[String]) -> void:
	state.collectibles.clear()
	for id: String in ids:
		state.collectibles[id] = 1

## Own exactly one item when the flag is set, otherwise nothing.
func _own_if(owned: bool, id: String) -> void:
	var ids: Array[String] = []
	if owned:
		ids.append(id)
	_own(ids)

## Frozen real authored scene supplies all three roles; room processing stays paused for determinism.
func _room(id: String) -> Node2D:
	var path: String = "res://scene/chapter4/chapter4_%s.tscn" % id
	var room: Node2D = (load(path) as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	for frame: int in range(8):
		await process_frame
	room.get_node("MainlineSquad").set("cinematic", false)
	room.get_node("UI").set("level_intro_playing", false)
	room.process_mode = Node.PROCESS_MODE_DISABLED
	return room

## Destroy scene and release pause ownership between fixtures.
func _release(room: Node) -> void:
	room.get("loot_ui").call("close_loot")
	room.queue_free()
	await process_frame

## Spawn a real fourth-chapter actor (hostile by default) with a large health pool.
func _actor(room: Node2D, id: String, faction: String = "enemy", point: Vector2 = Vector2(400, 400)) -> Node:
	var actor: Node2D = load("res://resources/enemies/common/chapter4_actor.gd").new() as Node2D
	actor.call("configure", Chapter4UnitCatalog.actor_config(id), faction, null, Vector2.ZERO)
	room.add_child(actor)
	actor.global_position = point
	return actor

## Dummy with a big health pool so several hits never kill it.
func _dummy(room: Node2D, point: Vector2 = Vector2(400, 400)) -> Node:
	var actor: Node = _actor(room, "police_melee", "enemy", point)
	actor.set("max_hp", 1000)
	actor.set("current_hp", 1000.0)
	return actor

## Health lost by one real hit through the enemy damage entry.
func _hit(enemy: Node, amount: float, source: Node, kind: StringName = &"direct") -> float:
	var before: float = float(enemy.get("current_hp"))
	enemy.call("_take_damage", amount, source, kind)
	return before - float(enemy.get("current_hp"))

## Expected resolved damage before collectible hooks.
func _resolved(enemy: Node, amount: float, kind: StringName = &"direct") -> float:
	return float(enemy.call("resolve_received_damage", amount, kind))

## Catalog: 43 enabled formal items, two deferred definitions, and isolated source pools.
func _catalog() -> void:
	var enabled: Array[String] = []
	for row: Dictionary in CollectibleCatalog.config()["collectibles"]:
		var id: String = str(row["collectible_id"])
		if id.begins_with("C") and bool(row["enabled"]):
			enabled.append(id)
			_check(bool(row["unique"]), "formal collectible remains unique: " + id)
	_check(enabled.size() == 67, "67 formal collectibles enabled (含 C067–C070 干员Boss专属)")
	for id: String in ["C019", "C037"]:
		_check(not enabled.has(id), "deferred item stays disabled: " + id)
	for number: int in range(21, 33):
		_check(enabled.has("C%03d" % number), "phase 2/3 item enabled: C%03d" % number)
	_own(["C013", "C016", "C017", "C019"])
	_check(not CollectibleCatalog.has_owned("C019") and CollectibleCatalog.has_owned("C013"), "force-owned disabled items never count as owned")
	## 池规模按最高危机等级计数，危机门槛另见 test_permanent_unlocks。
	state.crisis_level = CrisisLevel.max_level()
	_check(CollectibleCatalog.reward_rows().size() == 45, "owned general item excluded; shop/boss exclusive and deferred items not drawn")
	_check(is_equal_approx(float(CollectibleCatalog.parameter("C022", "radius", 0.0)), 96.0), "C022 radius is configured data")

## C021: real switches cut the new leader's running skill recharge by one second, clamped.
func _switch_cooldown() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	var squad: Node = room.get_node("MainlineSquad")
	var members: Array = squad.get("members")
	var w: Node = members[0]
	var ks: Node = members[1]
	var skull: Node = members[2]
	state.w_bomb_unlocked = true
	squad.call("_select_member", 0)
	var fire: Array[float] = []
	for actor: Node in members:
		fire.append(float(actor.call("_get_effective_fire_interval")))
	_own([])
	ks.set("dodge_charges", 0)
	ks.set("recharge_elapsed", 0.5)
	squad.call("_select_member", 1)
	_check(is_equal_approx(float(ks.get("recharge_elapsed")), 0.5), "unowned C021 changes nothing")
	_own(["C021"])
	squad.call("_select_member", 0)
	ks.set("recharge_elapsed", 0.5)
	squad.call("_select_member", 1)
	_check(is_equal_approx(float(ks.get("recharge_elapsed")), 1.5), "C021 Kingslayer dodge recharge advanced one second")
	skull.set("grenade_charges", 0)
	skull.set("grenade_recharge", 1.0)
	var speed: float = float(skull.call("grenade_recharge_speed"))
	squad.call("_select_member", 2)
	_check(is_equal_approx(float(skull.get("grenade_recharge")), 1.0 + speed), "C021 Skull grenade recharge advanced one second")
	w.set("bomb_cells", 0)
	w.set("bomb_recharge_left", 4.0)
	squad.call("_select_member", 0)
	_check(is_equal_approx(float(w.get("bomb_recharge_left")), 3.0), "C021 W clown-box recharge advanced one second")
	squad.call("_select_member", 0)
	_check(is_equal_approx(float(w.get("bomb_recharge_left")), 3.0), "reselecting the same leader is not a switch")
	w.set("bomb_recharge_left", 0.4)
	squad.call("_select_member", 1)
	squad.call("_select_member", 0)
	_check(float(w.get("bomb_recharge_left")) == 0.0, "C021 clamps remaining recharge at zero")
	ks.set("dodge_charges", int(state.get_skill_capacity("kingslayer")))
	ks.set("recharge_elapsed", 0.0)
	squad.call("_select_member", 1)
	_check(float(ks.get("recharge_elapsed")) == 0.0, "full skill storage has no running cooldown to reduce")
	ks.set("dodge_charges", 0)
	var duration: float = float(ks.call("get_dodge_recharge_duration"))
	ks.set("recharge_elapsed", duration - 0.3)
	squad.call("_select_member", 0)
	squad.call("_select_member", 1)
	_check(is_equal_approx(float(ks.get("recharge_elapsed")), duration), "C021 never overshoots one recharge cell")
	for index: int in range(members.size()):
		_check(is_equal_approx(float(members[index].call("_get_effective_fire_interval")), fire[index]), "C021 does not change normal attack interval")
	squad.call("_select_member", 0)
	ks.set("dodge_charges", 0)
	ks.set("recharge_elapsed", 0.0)
	squad.set("_last_selected_member", null)
	squad.call("_select_member", 1)
	_check(float(ks.get("recharge_elapsed")) == 0.0, "initial room selection is not a switch")
	squad.call("_select_member", 0)
	ks.set("recharge_elapsed", 0.0)
	w.set("is_downed", true)
	squad.call("_on_member_downed", w)
	w.set("is_downed", false)
	_check(int(squad.get("controlled_index")) == 1 and is_equal_approx(float(ks.get("recharge_elapsed")), 1.0), "automatic switch after leader downed also triggers C021")
	await _release(room)

## C023: former leader's next basic attack +1 once; skills, new leader and repeats do not consume it.
func _handoff() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	var squad: Node = room.get_node("MainlineSquad")
	var members: Array = squad.get("members")
	var w: Node = members[0]
	var ks: Node = members[1]
	var skull: Node = members[2]
	var enemy: Node = _dummy(room)
	_own([])
	squad.call("_select_member", 2)
	_own(["C023"])
	squad.call("_select_member", 0)
	_check(skull.has_meta(HANDOFF) and not w.has_meta(HANDOFF), "token goes to former leader only")
	var skill_loss: float = _hit(enemy, 3.0, skull, &"explosion")
	_check(is_equal_approx(skill_loss, _resolved(enemy, 3.0, &"explosion")) and skull.has_meta(HANDOFF), "skill damage does not spend the next-attack token")
	var attack: float = float(skull.call("get_attack_damage"))
	var before: float = float(enemy.get("current_hp"))
	skull.call("_attack_enemy", enemy)
	_check(is_equal_approx(before - float(enemy.get("current_hp")), _resolved(enemy, attack) + 1.0), "real Skull basic attack gains +1 once")
	_check(not skull.has_meta(HANDOFF), "token consumed by that attack")
	before = float(enemy.get("current_hp"))
	skull.call("_attack_enemy", enemy)
	_check(is_equal_approx(before - float(enemy.get("current_hp")), _resolved(enemy, attack)), "following attack has no bonus")
	squad.call("_select_member", 1)
	squad.call("_select_member", 2)
	squad.call("_select_member", 1)
	_check(w.has_meta(HANDOFF) and is_equal_approx(float(w.get_meta(HANDOFF)), 1.0), "repeated switching keeps a single non-stacking token")
	var bullet: Node = (load("res://scene/bullet.tscn") as PackedScene).instantiate()
	bullet.set("damage", 2.0)
	room.add_child(bullet)
	bullet.call("set_damage_source", w)
	before = float(enemy.get("current_hp"))
	bullet.call("hit_enemy", enemy)
	_check(is_equal_approx(before - float(enemy.get("current_hp")), _resolved(enemy, 2.0) + 1.0) and not w.has_meta(HANDOFF), "real W bullet basic attack consumes token once")
	var ks_before: float = float(enemy.get("current_hp"))
	ks.call("_deal_melee_damage", enemy, 2.0, false)
	_check(is_equal_approx(ks_before - float(enemy.get("current_hp")), _resolved(enemy, 2.0) + 1.0), "real Kingslayer melee consumes her own token")
	var second: Node = _dummy(room, Vector2(430, 400))
	ks.call("_deal_melee_damage", second, 2.0, false)
	_check(is_equal_approx(1000.0 - float(second.get("current_hp")), _resolved(second, 2.0)), "multi-target swing does not reapply spent token")
	_own([])
	squad.call("_select_member", 2)
	_check(not ks.has_meta(HANDOFF), "unowned C023 grants no token")
	await _release(room)

## C024: three distinct roles within window add 2 fixed direct damage once per cooldown.
func _resonance() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	var members: Array = room.get_node("MainlineSquad").get("members")
	var w: Node = members[0]
	var ks: Node = members[1]
	var skull: Node = members[2]
	_own(["C024"])
	var enemy: Node = _dummy(room)
	var one: float = _resolved(enemy, 2.0)
	_hit(enemy, 2.0, w)
	_hit(enemy, 2.0, w)
	var loss: float = _hit(enemy, 2.0, ks)
	_check(is_equal_approx(loss, one), "two distinct roles and duplicate hits do not resonate")
	loss = _hit(enemy, 2.0, skull)
	_check(is_equal_approx(loss, one + 2.0), "third distinct role adds two damage ignoring defense")
	_check((enemy.get("_collectible_hits") as Dictionary).is_empty() and is_equal_approx(float(enemy.get("_collectible_resonance_left")), 3.0), "trigger clears roles and starts per-enemy cooldown")
	_hit(enemy, 2.0, w)
	_hit(enemy, 2.0, ks)
	loss = _hit(enemy, 2.0, skull)
	_check(is_equal_approx(loss, one), "cooldown blocks a second resonance")
	enemy.call("_advance_collectible_tracking", 3.05)
	_check((enemy.get("_collectible_hits") as Dictionary).is_empty() and float(enemy.get("_collectible_resonance_left")) == 0.0, "window and cooldown expire")
	_hit(enemy, 2.0, w)
	_hit(enemy, 2.0, ks)
	loss = _hit(enemy, 2.0, skull)
	_check(is_equal_approx(loss, one + 2.0), "resonance available again after cooldown")
	enemy.call("_advance_collectible_tracking", 3.05)
	_hit(enemy, 2.0, w)
	enemy.call("_advance_collectible_tracking", 3.05)
	_hit(enemy, 2.0, ks)
	loss = _hit(enemy, 2.0, skull)
	_check(is_equal_approx(loss, one), "hits outside the three-second window do not combine")
	var other: Node = _dummy(room, Vector2(450, 400))
	_hit(other, 2.0, w)
	_hit(other, 2.0, null)
	_hit(other, 2.0, ks)
	_check((other.get("_collectible_hits") as Dictionary).size() == 2, "sourceless/support damage is not a party role")
	other.call("_take_damage", 5000.0, w)
	_check((other.get("_collectible_hits") as Dictionary).is_empty(), "enemy-local tracking released on death")
	await _release(room)

## C025: controlled hit marks; other two roles +10% after defense; marker role tracked across switches.
func _mark() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	var squad: Node = room.get_node("MainlineSquad")
	var members: Array = squad.get("members")
	var w: Node = members[0]
	var ks: Node = members[1]
	var skull: Node = members[2]
	_own(["C025"])
	squad.call("_select_member", 0)
	var enemy: Node = _dummy(room)
	var one: float = _resolved(enemy, 2.0)
	_check(is_equal_approx(_hit(enemy, 2.0, skull), one), "non-controlled hit neither marks nor gains bonus")
	_check((enemy.get("_collectible_mark") as Dictionary).is_empty(), "only controlled role marks")
	_hit(enemy, 2.0, w)
	_check(str((enemy.get("_collectible_mark") as Dictionary).get("role", "")) == "w", "controlled W hit marks enemy")
	_check(is_equal_approx(_hit(enemy, 2.0, ks), one * 1.1), "other role deals +10%")
	_check(is_equal_approx(_hit(enemy, 2.0, w), one), "marking role gains nothing")
	squad.call("_select_member", 2)
	_check(is_equal_approx(_hit(enemy, 2.0, ks), one * 1.1) and str((enemy.get("_collectible_mark") as Dictionary).get("role", "")) == "w", "switch does not retroactively change marker attribution")
	_check(is_equal_approx(_hit(enemy, 2.0, skull), one * 1.1), "new leader still benefits from W mark, then re-marks")
	_check(str((enemy.get("_collectible_mark") as Dictionary).get("role", "")) == "skull", "new controlled hit refreshes mark owner")
	_check(is_equal_approx(_hit(enemy, 2.0, w), one * 1.1), "former marker now counts as other role")
	enemy.call("_advance_collectible_tracking", 3.05)
	_check((enemy.get("_collectible_mark") as Dictionary).is_empty() and is_equal_approx(_hit(enemy, 2.0, ks), one), "mark expires after three seconds")
	var support: Node = _actor(room, "police_melee", "support", Vector2(600, 600))
	enemy.call("_advance_collectible_tracking", 3.05)
	_check(is_equal_approx(_hit(enemy, 2.0, null), one) and (enemy.get("_collectible_mark") as Dictionary).is_empty(), "sourceless damage is not a party role")
	support.queue_free()
	_own(["C023", "C025"])
	squad.call("_select_member", 0)
	squad.call("_select_member", 1)
	var fresh: Node = _dummy(room, Vector2(460, 400))
	_hit(fresh, 2.0, ks)
	var bullet: Node = (load("res://scene/bullet.tscn") as PackedScene).instantiate()
	bullet.set("damage", 2.0)
	room.add_child(bullet)
	bullet.call("set_damage_source", w)
	var before: float = float(fresh.get("current_hp"))
	bullet.call("hit_enemy", fresh)
	_check(is_equal_approx(before - float(fresh.get("current_hp")), (_resolved(fresh, 2.0) + 1.0) * 1.1), "C023 adds before the single C025 multiplier")
	await _release(room)

## C022: real elite death weakens nearby hostiles only; support, removal and unowned do nothing.
func _bone_flute() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	_own(["C022"])
	var elite: Node = _actor(room, "police_melee_elite", "enemy", Vector2(300, 300))
	var near: Node = _actor(room, "police_melee", "enemy", Vector2(360, 300))
	var far: Node = _actor(room, "police_melee", "enemy", Vector2(500, 300))
	var friend: Node = _actor(room, "police_melee", "support", Vector2(320, 300))
	var w: Node = room.get_node("MainlineSquad").get("members")[0]
	elite.call("_take_damage", 5000.0, w)
	_check(bool(elite.get("is_dead")), "elite actually killed")
	_check(is_equal_approx(float(near.get("status").get("weaken_time_left")), 3.0), "nearby hostile weakened for three seconds")
	_check(float(far.get("status").get("weaken_time_left")) == 0.0, "hostile outside radius untouched")
	_check(float(friend.get("status").get("weaken_time_left")) == 0.0, "support never weakened")
	near.get("status").call("clear")
	elite.call("_die")
	_check(float(near.get("status").get("weaken_time_left")) == 0.0, "repeat death call does not retrigger")
	var support_elite: Node = _actor(room, "police_melee_elite", "support", Vector2(330, 300))
	support_elite.call("_die")
	_check(float(near.get("status").get("weaken_time_left")) == 0.0, "support elite death never triggers")
	var removed: Node = _actor(room, "police_melee_elite", "enemy", Vector2(340, 300))
	removed.queue_free()
	await process_frame
	_check(float(near.get("status").get("weaken_time_left")) == 0.0, "debug removal never triggers")
	var normal: Node = _actor(room, "police_melee", "enemy", Vector2(350, 300))
	normal.call("_take_damage", 5000.0, w)
	_check(float(near.get("status").get("weaken_time_left")) == 0.0, "ordinary kill does not trigger")
	_own([])
	var unowned: Node = _actor(room, "police_melee_elite", "enemy", Vector2(340, 310))
	unowned.call("_take_damage", 5000.0, w)
	_check(float(near.get("status").get("weaken_time_left")) == 0.0, "unowned C022 does not trigger")
	await _release(room)

## C026: party blast radii grow 15% on real gameplay hit checks; enemy blasts stay unchanged.
func _fuse() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	var members: Array = room.get_node("MainlineSquad").get("members")
	var w: Node = members[0]
	var skull: Node = members[2]
	var scale: float = 1.0 + float(CollectibleCatalog.parameter("C026", "radius_bonus"))
	for owned: bool in [false, true]:
		_own_if(owned, "C026")
		var factor: float = scale if owned else 1.0
		var bomb: Node2D = load("res://scene/effects/w_time_bomb.gd").new() as Node2D
		bomb.set("source", w)
		bomb.set("radius", 96.0)
		bomb.position = Vector2(200, 600)
		room.add_child(bomb)
		_check(is_equal_approx(float(bomb.get("radius")), 96.0 * factor), "W bomb gameplay radius scaled once")
		var target: Node = _dummy(room, Vector2(200 + 105, 600))
		bomb.call("_detonate")
		_check((float(target.get("current_hp")) < 1000.0) == owned, "real W blast reaches 105px only with C026")
		target.queue_free()
		bomb.queue_free()
		skull.call("_spawn_grenade", Vector2(700, 700), Vector2.RIGHT, true)
		var grenade: Node = get_nodes_in_group(&"skull_grenade").back()
		_check(is_equal_approx(float(grenade.get("blast_radius")), 32.0 * factor), "Skull grenade radius and marker scaled")
		grenade.queue_free()
		var blast: Node2D = load("res://scene/effects/sneak_blast.gd").new() as Node2D
		blast.set("radius", 40.0)
		room.add_child(blast)
		_check(is_equal_approx(float(blast.get("radius")), 40.0 * factor), "W sneak blast radius scaled")
		var dud: Node2D = load("res://scene/effects/skull_dud.gd").new() as Node2D
		room.add_child(dud)
		_check(is_equal_approx(float(dud.get("radius")), 32.0 * factor), "Skull dud radius scaled")
		dud.queue_free()
		var shock: Resource = load("res://resources/pickups/pickup_shockwave.tres").duplicate()
		var probe: Node = _dummy(room, (w as Node2D).global_position + Vector2(float(shock.get("shockwave_radius")) + 6.0, 0))
		w.call("_apply_shockwave", shock)
		_check((float(probe.get("current_hp")) < 1000.0) == owned, "pickup shockwave hit radius scaled")
		probe.queue_free()
		await process_frame
	var bomber: Node = (load(EnemyPaths.scene_path("enemy_bomber")) as PackedScene).instantiate()
	room.add_child(bomber)
	var area: Area2D = bomber.get("explosion_area") as Area2D
	var radius_owned: float = ((area.get_child(0) as CollisionShape2D).shape as CircleShape2D).radius if area != null and area.get_child_count() > 0 else -1.0
	_own([])
	var radius_plain: float = ((area.get_child(0) as CollisionShape2D).shape as CircleShape2D).radius if area != null and area.get_child_count() > 0 else -1.0
	_check(radius_owned == radius_plain, "enemy explosion area does not grow")
	bomber.queue_free()
	await _release(room)

## C027: controlled +1 attack; non-controlled -0.5 defense allowed negative; follows switches.
func _crown() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	var squad: Node = room.get_node("MainlineSquad")
	var members: Array = squad.get("members")
	var w: Node = members[0]
	var ks: Node = members[1]
	var skull: Node = members[2]
	squad.call("_select_member", 0)
	_own([])
	var base_def: Array[float] = []
	for actor: Node in members:
		base_def.append(float(actor.call("get_defense")))
	var skull_attack: float = float(skull.call("get_attack_damage"))
	_own(["C027"])
	_check(is_equal_approx(state.get_damage_bonus("w"), 1.0) and state.get_damage_bonus("kingslayer") == 0.0 and state.get_damage_bonus("skull") == 0.0, "only controlled role gains +1 attack")
	_check(is_equal_approx(float(w.call("get_defense")), base_def[0]) and is_equal_approx(float(ks.call("get_defense")), base_def[1] - 0.5) and is_equal_approx(float(skull.call("get_defense")), base_def[2] - 0.5), "non-controlled defense -0.5")
	_check(float(ks.call("get_defense")) < 0.0, "penalty may make defense negative instead of being clamped away")
	ks.set("shield_cells", 0.0)
	ks.set("current_hp", 3.0)
	ks.set("is_invincible", false)
	ks.set("dev_invincible", false)
	ks.set("dodge_protection_left", 0.0)
	ks.call("take_damage", 1.0)
	_check(is_equal_approx(float(ks.get("current_hp")), 3.0 - (1.0 - float(ks.call("get_defense")))), "actual incoming damage uses negative defense")
	squad.call("_select_member", 2)
	_check(is_equal_approx(state.get_damage_bonus("skull"), 1.0) and state.get_damage_bonus("w") == 0.0, "attack follows switch")
	_check(is_equal_approx(float(skull.call("get_defense")), base_def[2]) and is_equal_approx(float(w.call("get_defense")), base_def[0] - 0.5), "penalty follows switch")
	_check(is_equal_approx(float(skull.call("get_attack_damage")) - skull_attack, 1.0 * float(skull.call("get_damage_scale"))), "Skull keeps its existing damage multiplier")
	_own(["C002", "C009", "C027"])
	_check(is_equal_approx(state.get_damage_bonus("skull"), 2.0) and is_equal_approx(state.get_damage_bonus("w"), 0.5), "combines with C002/C009")
	await _release(room)

## C028 with C004: all multipliers applied before one floor; only base money changes.
func _contract() -> void:
	state.reset_run()
	_own(["C028"])
	_check(CollectibleCatalog.base_ingots(20, "extreme") == 40 and CollectibleCatalog.base_ingots(8, "normal") == 0 and CollectibleCatalog.base_ingots(12, "hard") == 12, "C028 doubles extreme, zeroes normal, keeps hard")
	_own(["C004", "C028"])
	_check(CollectibleCatalog.base_ingots(20, "extreme") == 40 and CollectibleCatalog.base_ingots(7, "extreme") == 14 and CollectibleCatalog.base_ingots(12, "hard") == 12 and CollectibleCatalog.base_ingots(8, "normal") == 0 and CollectibleCatalog.occupation_bonus(40, "extreme") == 8, "C028 alone scales base; C004 adds its bonus afterwards")
	_own(["C028", "C018", "C015"])
	var rules: Dictionary = rewards.config()["tiers"]["normal"]
	var loot: Dictionary = rewards.ensure_loot("contract:normal", "normal", 2, 2, 17)
	var money: int = -1
	var special_money: int = 0
	for item: Dictionary in rewards.items("contract:normal"):
		if item["kind"] == "currency" and not bool(item["special"]):
			money = int(item["amount"])
		elif item["kind"] == "currency":
			special_money = int(item["amount"])
	_check(int(loot["base_ingots"]) == 0 and money == 2 * (int(rules["point_ingots"]) + 1) + int(loot["clear_bonus_ingots"]), "normal map keeps point, C018 and clear money with zero base")
	if str(loot.get("special_type", "")) == "currency":
		_check(special_money == int(rules["special_ingots"]), "special money unaffected")
	var extreme: Dictionary = rewards.ensure_loot("contract:extreme", "extreme", 0, 3, 5)
	_check(int(extreme["base_ingots"]) == int(rewards.config()["tiers"]["extreme"]["base_ingots"]) * 2, "extreme base doubled in real settlement")

## C029: clear heal 1 out of combat; in-combat heal (base + bonus) halved once; downed excluded.
func _medkit() -> void:
	state.reset_run()
	_own(["C029"])
	_check(is_equal_approx(CollectibleCatalog.clear_heal("normal"), 1.0), "C029 adds clear heal 1")
	_check(is_equal_approx(state.collectible_heal_amount(1.0, true), 0.5) and is_equal_approx(state.collectible_heal_amount(1.0, false), 1.0), "combat heal halved, clear heal not")
	_own(["C006", "C029"])
	_check(is_equal_approx(state.collectible_heal_amount(1.0, true), 0.75), "C006 bonus added before single halving")
	_own(["C001", "C006", "C007", "C029"])
	_check(is_equal_approx(CollectibleCatalog.clear_heal("hard"), 2.0) and is_equal_approx(state.collectible_heal_amount(CollectibleCatalog.clear_heal("hard"), false), 2.5), "C001/C007/C029 merge into one clear event with one C006 bonus")
	var room: Node2D = await _room("normal_1")
	var members: Array = room.get_node("MainlineSquad").get("members")
	var w: Node = members[0]
	_own(["C029"])
	w.set("current_hp", 1.0)
	_check(is_equal_approx(float(w.call("receive_healing", 1.0, true)), 0.5), "real in-combat healing halved")
	_check(float(w.call("receive_healing", 0.0, true)) == 0.0, "zero healing still no event")
	await _release(room)
	state.reset_run()
	_own(["C001", "C029"])
	room = await _room("normal_1")
	members = room.get_node("MainlineSquad").get("members")
	for actor: Node in members:
		actor.set("current_hp", 0.5)
	members[1].set("is_downed", true)
	room.call("_on_room_completed", "clear")
	for frame: int in range(3):
		await process_frame
	_check(is_equal_approx(float(members[0].get("current_hp")), 2.0) and is_equal_approx(float(members[2].get("current_hp")), 2.0), "real clear heals 1.5 out of combat without halving")
	_check(is_equal_approx(float(members[1].get("current_hp")), 0.5), "downed role not healed")
	members[1].set("is_downed", false)
	room.call("_on_room_completed", "clear")
	await process_frame
	_check(is_equal_approx(float(members[0].get("current_hp")), 2.0), "clear heal not repeated")
	await _release(room)

## C030: +1 party attack, shield capacity -1 with live clamp (keeps blood-shield metadata consistent).
func _core() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	var squad: Node = room.get_node("MainlineSquad")
	var members: Array = squad.get("members")
	var ks: Node = members[1]
	for actor: Node in members:
		actor.set("shield_cells", 3.0)
		actor.set("current_hp", 1.0)
	ks.set("temporary_blood_shield", 3.0)
	state.squad_member_states = {"w": {"hp": 1.0, "shield": 3.0, "downed": false}}
	_own([])
	## C030 有3级危机门槛：入账按最高等级校验。
	state.crisis_level = CrisisLevel.max_level()
	var key: String = "core:reward"
	rewards.ensure_loot(key, "reward", 0, 0, 3)
	(state.chapter4_loot[key]["items"][0] as Dictionary)["collectible_id"] = "C030"
	_check(rewards.claim_item(key, "loot_0") and int(state.collectibles.get("C030", 0)) == 1, "C030 claimed through real reward entry")
	for actor: Node in members:
		var role: String = str(actor.call("effect_role"))
		_check(state.get_max_shield_cells(role) == 2, "max shield reduced to 2")
		_check(is_equal_approx(float(actor.get("shield_cells")), 2.0) and is_equal_approx(float(actor.get("current_hp")), 1.0), "live shield clamped, no free HP")
		_check(is_equal_approx(state.get_damage_bonus(role), 1.0), "party attack +1")
	_check(is_equal_approx(float(ks.get("temporary_blood_shield")), 2.0), "temporary blood shield trimmed to remaining shield")
	_check(is_equal_approx(float(state.squad_member_states["w"]["shield"]), 2.0), "carried shield state clamped")
	squad.call("_update_hud")
	_check(squad.get("_shield_rows")[0].size() >= 2, "HUD reads dynamic shield capacity")
	state.collectibles["C008"] = 1
	_check(state.get_max_shield_cells("w") == 3, "C008 and C030 compose")
	state.collectibles["C009"] = 1
	_check(is_equal_approx(state.get_damage_bonus("w"), 1.5), "C030 attack stacks with C009")
	await _release(room)

## C031: fractional capture progress and an extra growth three-choice after full capture only.
func _protocol() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	for owned: bool in [false, true]:
		_own_if(owned, "C031")
		for required: int in [10, 15]:
			var door: Node2D = load("res://scene/chapter4/chapter4_door.gd").new() as Node2D
			door.set("capture_required", required)
			room.add_child(door)
			var needed: int = 0
			while not bool(door.get("captured")) and needed < 40:
				door.call("accept_support", 9000 + needed)
				needed += 1
			var expected: int = required if not owned else int(ceil(float(required) / 0.75 - 0.0001))
			_check(needed == expected, "capture needs %d supports for %d threshold (C031=%s)" % [expected, required, str(owned)])
			door.queue_free()
	_own(["C031"])
	var partial: Node2D = load("res://scene/chapter4/chapter4_door.gd").new() as Node2D
	partial.set("capture_required", 10)
	room.add_child(partial)
	for index: int in range(3):
		partial.call("accept_support", 100 + index)
	_check(is_equal_approx(float(partial.get("support_progress")), 2.25) and str(partial.call("progress_text")) == "2.25/10", "fractional progress shown per arriving support")
	_check(not bool(partial.call("accept_support", 100)) and is_equal_approx(float(partial.get("support_progress")), 2.25), "same soldier never counts twice")
	partial.set("captured", true)
	partial.call("advance_recapture", 10.0, true, false)
	_check(not bool(partial.get("captured")) and float(partial.get("support_progress")) == 0.0, "recapture resets fractional progress")
	partial.queue_free()
	await _release(room)
	_own([])
	var plain: Dictionary = rewards.ensure_loot("protocol:plain", "normal", 2, 2, 41)
	var plain_effects: int = 0
	for item: Dictionary in rewards.items("protocol:plain"):
		plain_effects += 1 if item["kind"] == "effect" else 0
	_own(["C031"])
	var loot: Dictionary = rewards.ensure_loot("protocol:full", "normal", 2, 2, 41)
	var items: Array[Dictionary] = rewards.items("protocol:full")
	var effects: Array[Dictionary] = []
	for item: Dictionary in items:
		if item["kind"] == "effect":
			effects.append(item)
	var last: Dictionary = effects.back()
	_check(effects.size() == plain_effects + 1 and str(last.get("source_collectible", "")) == "C031", "full capture adds exactly one extra effect pool")
	_check(int(last["size"]) == 3 and str(last["pool_type"]) == "build" and not bool(last["lv4_enabled"]), "extra pool is a P5 standard (build) three-choice without Lv4")
	var base_items: Array = items.filter(func(entry: Dictionary) -> bool: return str(entry.get("source", "")) != "crisis")
	_check(str(base_items.back()["id"]) == str(last["id"]), "extra pool ordered after basic and special rewards")
	_check(not rewards.effect_available("protocol:full", str(last["id"])), "extra pool waits for earlier effects")
	for effect: Dictionary in effects:
		var options: Array[String] = rewards.effect_options("protocol:full", str(effect["id"]))
		if effect == last:
			_check(options.size() >= 1 and options.size() <= 3, "extra pool offers up to three options")
			for option: String in options:
				_check(option.begins_with("chapter4_fallback_") or int((load("res://scene/items/effect_catalog.gd").call("effect_row", option) as Dictionary).get("rarity", 0)) < 4, "extra pool never offers Lv4 (rarity 4)")
		_check(rewards.claim_effect("protocol:full", str(effect["id"]), options[0]), "effect pool claimable in order")
	_check(rewards.ensure_loot("protocol:full", "normal", 0, 2, 999) == loot and rewards.items("protocol:full").size() == items.size(), "retry/return cannot add another bonus pool")
	rewards.ensure_loot("protocol:partial", "normal", 1, 2, 41)
	var partial_last: Dictionary = rewards.items("protocol:partial").back()
	_check(str(partial_last.get("source_collectible", "")) != "C031", "partial capture gives no extra pool")
	for tier: String in ["boss", "hidden"]:
		## 第五层博士关底不发搜刮；隐藏房只比较基础清单（危机额外藏品另计）。
		rewards.ensure_loot("protocol:" + tier, tier, 3, 3, 41, 5 if tier == "boss" else 4)
		var special_items: Array[Dictionary] = rewards.items("protocol:" + tier)
		var base_count: int = special_items.filter(func(entry: Dictionary) -> bool: return str(entry.get("source", "")) != "crisis").size()
		_check(base_count == (4 if tier == "hidden" else 0), "%s keeps its exclusive reward rule" % tier)
		for item: Dictionary in special_items:
			_check(str(item.get("source_collectible", "")) != "C031", "hidden has no capture protocol bonus")

## C032: drop chance +8 points composed with C003; enemy elite HP +25% once; support/boss unchanged.
func _relic() -> void:
	state.reset_run()
	_own(["C032"])
	_check(is_equal_approx(CollectibleCatalog.drop_chance(0.1), 0.18) and CollectibleCatalog.drop_chance(0.95) == 1.0, "C032 adds eight points and clamps")
	_own(["C003", "C032"])
	_check(is_equal_approx(CollectibleCatalog.drop_chance(0.1), 0.22), "C003 and C032 add")
	var room: Node2D = await _room("normal_1")
	var hp: Dictionary = {}
	for owned: bool in [false, true]:
		_own_if(owned, "C032")
		var elite: Node = _actor(room, "police_melee_elite", "enemy", Vector2(300, 300))
		var support: Node = _actor(room, "police_melee_elite", "support", Vector2(320, 300))
		var normal: Node = _actor(room, "police_melee", "enemy", Vector2(340, 300))
		var legacy: Node = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
		var cfg: Resource = legacy.get("config").duplicate(true)
		cfg.set("is_elite", true)
		legacy.set("config", cfg)
		room.add_child(legacy)
		var boss: Node = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
		var boss_cfg: Resource = legacy.get("config").duplicate(true)
		boss_cfg.set("enemy_type", BOSS_TYPE)
		boss.set("config", boss_cfg)
		room.add_child(boss)
		hp[owned] = [int(elite.get("max_hp")), float(support.get("current_hp")), int(normal.get("max_hp")), int(legacy.get("max_hp")), int(boss.get("max_hp"))]
		_check(is_equal_approx(float(elite.get("current_hp")), float(elite.get("max_hp"))) and is_equal_approx(float(legacy.get("current_hp")), float(legacy.get("max_hp"))), "initial current HP equals scaled max")
		for node: Node in [elite, support, normal, legacy, boss]:
			node.queue_free()
		await process_frame
	var base: Array = hp[false]
	var scaled: Array = hp[true]
	_check(int(scaled[0]) == roundi(float(base[0]) * 1.25) and int(scaled[0]) > int(base[0]), "Chapter4Actor elite HP +25%")
	_check(int(scaled[3]) == roundi(float(base[3]) * 1.25), "ordinary Enemy elite HP +25%")
	_check(is_equal_approx(float(scaled[1]), float(base[1])) and int(scaled[2]) == int(base[2]) and int(scaled[4]) == int(base[4]), "support, ordinary and boss HP unchanged")
	await _release(room)

## New run clears all ownership; retry keeps collectibles and their effects.
func _reset_retry() -> void:
	state.reset_run()
	_own(["C027", "C030"])
	state.capture_room_checkpoint(3.0, 0.0)
	state.restore_room_checkpoint()
	_check(is_equal_approx(state.get_damage_bonus(state.squad_controlled_role), 2.0), "retry keeps collectible effects")
	state.reset_run()
	_check(state.collectibles.is_empty() and state.get_damage_bonus("w") == 0.0 and CollectibleCatalog.base_ingots(8, "normal") == 8, "new run clears all phase 2/3 effects")

## Run all phase 2/3 coverage and release audio before shutdown.
func _run() -> void:
	Engine.time_scale = 8.0
	state = root.get_node("GameState")
	rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	state.reset_run()
	_catalog()
	await _switch_cooldown()
	await _handoff()
	await _resonance()
	await _mark()
	await _bone_flute()
	await _fuse()
	await _crown()
	_contract()
	await _medkit()
	await _core()
	await _protocol()
	await _relic()
	_reset_retry()
	state.reset_run()
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2, true, false, true).timeout
	print("COLLECTIBLE_LINKS_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 and checks > 0 else 1)
