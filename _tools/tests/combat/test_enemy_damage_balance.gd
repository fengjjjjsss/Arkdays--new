## ===== Enemy damage balance and fractional shield integration =====
extends "res://_tools/tests/support/test_harness.gd"


## Run after autoloads are ready.
func _initialize() -> void:
	call_deferred("_run")

## Report the exact broken contract.
## Verify configs, chapter reuse, real contact damage and shield overflow.
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var player: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	room.add_child(player)
	player.set_physics_process(false)
	var enemy: Variant = load("res://resources/enemies/common/enemy.gd").new()
	for key: String in ["enemy_basic", "enemy_fast", "enemy_shelled", "enemy_ranged", "enemy_bomber", "enemy_bomber_elite", "enemy_boss", "enemy_reward", "enemy_reunion_hound", "enemy_floor2_fast"]:
		var packed: PackedScene = load(EnemyPaths.scene_path(key)) as PackedScene
		var unit: Variant = packed.instantiate()
		_check(is_equal_approx(unit.config.touch_damage, 0.5), key + " contact 0.5")
		if unit.config.explode_on_death:
			var multiplier: float = unit.config.elite_damage_multiplier if unit.config.is_elite else 1.0
			_check(is_equal_approx(unit.config.explode_damage * multiplier, 1.0), key + " explosion 1")
		unit.free()
	enemy.config = load("res://resources/enemies/common/enemy_basic.tres") as EnemyConfig
	player.current_hp = 3.0
	player.shield_cells = 1.0
	player.is_invincible = false
	enemy._on_touch_body_entered(player)
	_check(player.current_hp == 3.0 and player.shield_cells == 0.5, "half hit consumes half shield")
	player.is_invincible = false
	player.shield_cells = 0.25
	enemy._on_touch_body_entered(player)
	_check(player.current_hp == 2.75 and player.shield_cells == 0.0, "fractional overflow reaches HP")
	enemy.config = EnemyConfig.new()
	enemy.config.touch_damage = 0.0
	player.is_invincible = false
	enemy._on_touch_body_entered(player)
	_check(player.current_hp == 2.75 and not player.is_invincible, "zero contact remains harmless")
	enemy.set_meta(&"chapter3_unit", true)
	for amount: float in [0.0, 0.5, 1.0, 1.5, 2.0, 3.0]:
		var expected: float = 0.0 if amount == 0.0 else clampf(amount, 1.0, 2.0)
		_check(enemy.resolve_outgoing_damage(amount) == expected, "chapter3 damage " + str(amount))
	enemy.free()
	var rioter: Variant = (load(EnemyPaths.scene_path("enemy_reunion_rioter")) as PackedScene).instantiate()
	room.add_child(rioter)
	rioter.set_physics_process(false)
	rioter.call("_begin_smash")
	_check(rioter.get_child(rioter.get_child_count() - 1).get("damage") == 1.5, "ordinary smash 1.5")
	rioter.is_elite = true
	rioter.call("_begin_smash")
	_check(rioter.get_child(rioter.get_child_count() - 1).get("damage") == 2.0, "elite smash capped at 2")
	var caster: Variant = (load(EnemyPaths.scene_path("enemy_reunion_caster_elite")) as PackedScene).instantiate()
	room.add_child(caster)
	caster.set_physics_process(false)
	caster.call("_fire_spell")
	_check(caster.get_child(caster.get_child_count() - 1).get("damage") == 1.0, "elite spell damage 1")
	var boss: Variant = (load(EnemyPaths.scene_path("enemy_boss")) as PackedScene).instantiate()
	room.add_child(boss)
	boss.set_physics_process(false)
	boss.call("_emit_bullet_chain_round")
	_check(room.get_child(room.get_child_count() - 1).get("damage") == 0.5, "Pompeii projectile 0.5")
	boss.call("_spawn_bomb_marker", Vector2.ZERO)
	_check(room.get_child(room.get_child_count() - 1).get("damage") == 1.5, "Pompeii bomb 1.5")
	_check(boss.get_script().get_script_constant_map()["DEATH_EXPLOSION_DAMAGE"] == 1.5, "Pompeii death explosion 1.5")
	print("ENEMY_DAMAGE_RESULT: checks=%d failures=%d" % [checks, failures])
	await physics_frame
	await physics_frame
	room.queue_free()
	await process_frame
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.3).timeout
	quit(1 if failures > 0 else 0)
