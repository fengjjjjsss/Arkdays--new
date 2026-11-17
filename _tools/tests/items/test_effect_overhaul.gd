## ===== 新效果真实节点回归：技艺灌注、支援、大奖、隐匿、穿透 =====
extends "res://_tools/tests/support/test_harness.gd"
var gs: Node
var room: Node2D
var w: Variant
var ally: Variant

## 自动加载初始化完成后开始。
func _initialize() -> void:
	call_deferred("_run")

## 报告具体失约。
## 实例化敌人但冻结移动，使用独立配置避免污染资源。
func _enemy(key: String, pos: Vector2) -> Variant:
	var unit: Variant = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate()
	unit.position = pos
	room.add_child(unit)
	unit.set_physics_process(false)
	unit.current_hp = 100.0
	unit.config = unit.config.duplicate()
	return unit

## 真实队员保留状态和伤害入口，关闭AI动作。
func _actor(role: String, pos: Vector2) -> Variant:
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.set_script(load("res://scene/actors/squad_actor.gd"))
	actor.role_id = role
	actor.position = pos
	room.add_child(actor)
	actor.set_physics_process(false)
	return actor

## 授予真实系列并检验核心链条。
func _run() -> void:
	gs = root.get_node("GameState")
	gs.call("reset_run")
	room = Node2D.new()
	root.add_child(room)
	current_scene = room
	w = _actor("w", Vector2.ZERO)
	ally = _actor("kingslayer", Vector2(10.0, 0.0))
	gs.call("grant_effect", "w_surprise_1")
	gs.call("grant_effect", "w_arts_infusion_1")
	w.bomb_cells = 5
	_check(w.try_place_time_bomb(), "arts box places")
	var box: Variant = get_nodes_in_group(&"w_time_bomb")[0]
	box.set_physics_process(false)
	_check(box.fuse == 4.0 and box.arts_level == 1, "spell box adds one second fuse")
	var target: Variant = _enemy("enemy_reunion_caster", Vector2(20.0, 0.0))
	target.config.defense = 9
	box._detonate()
	_check(target.current_hp == 98.0, "spell explosion bypasses armor and subtracts MR")
	box.free()
	gs.call("grant_effect", "w_arts_infusion_2")
	gs.call("grant_effect", "w_arts_infusion_3")
	target.config.magic_resistance = 2.0
	target.current_hp = 100.0
	target.apply_defense_break(2)
	target.apply_arts_infusion(w, true, 1.0)
	target._update_effect_states(0.99)
	_check(target.get_magic_resistance() == 2.0, "shred starts at full second")
	target._update_effect_states(0.01)
	_check(target.get_magic_resistance() == 1.5, "one second minus half")
	target._update_effect_states(3.0)
	_check(target.get_magic_resistance() == 0.0, "resistance never negative")
	target._update_effect_states(1.0)
	_check(target.current_hp == 98.0 and target.defense_break_level() == 0, "III consumes two break layers for two spell hits")
	_check(target.get_magic_resistance() == 2.0, "burst before restoring resistance")
	target.apply_arts_infusion(w, false, 1.0)
	target._update_effect_states(2.0)
	target.apply_arts_infusion(w, false, 1.0)
	_check(target.get_magic_resistance() == 2.0, "repeat resets rather than stacks shred")
	target._update_effect_states(5.0)
	target.take_spell_damage(1.0, w, 1.5)
	_check(target.current_hp == 97.5, "penetration resolves fractional spell")
	target.apply_stealth(2.0)
	_check(target.is_stealthed(), "enemy stealth exposed to target selection")
	target._take_damage(3.0, w, &"spell")
	_check(not target.is_stealthed(), "positive damage breaks stealth")
	target.set_prey_enrage(true)
	_check(target.resolve_outgoing_damage(0.5) == 1.5 and target.get_attack_rate_scale() == 1.25, "prey enrage boosts damage and attack rate")
	target.suppress_prey_enrage(2.0)
	_check(target.resolve_outgoing_damage(0.5) == 0.5 and target.get_attack_rate_scale() == 1.0, "prey roll suppression")
	target._update_effect_states(2.0)
	_check(target.get_attack_rate_scale() == 1.25, "enrage resumes after suppression")
	target.set_prey_enrage(false)
	_check(target.get_attack_rate_scale() == 1.0, "old prey enrage removed")
	## 该等级有危机门槛：临时按最高等级授予，随后恢复默认等级。
	gs.set("crisis_level", CrisisLevel.max_level())
	gs.call("grant_effect", "w_support_alpha")
	gs.set("crisis_level", CrisisLevel.default_level())
	w.on_clown_box_detonated(0, Vector2.ZERO, 96.0)
	_check(w.is_stealthed() and ally.is_stealthed() and ally.status.stun_time_left == 0.5, "support range and center teammate stun")
	ally.status.clear()
	ally.position = Vector2(200.0, 0.0)
	w.on_clown_box_detonated(0, Vector2.ZERO, 96.0)
	_check(not ally.is_stealthed(), "support excludes outside radius")
	gs.call("grant_effect", "w_surprise_2")
	gs.call("grant_effect", "w_surprise_3")
	gs.call("grant_effect", "w_surprise_4")
	w.bomb_cells = 5
	w.try_place_time_bomb()
	box = get_nodes_in_group(&"w_time_bomb")[0]
	box.set_physics_process(false)
	_check(not w._fire_bullets(Vector2.RIGHT), "surprise IV blocks bullets while box exists")
	_check(w._bomb_recharge_duration() == 7.0, "surprise II adds one recharge second")
	box.free()
	gs.call("grant_effect", "w_jackpot")
	var saw_elite: bool = false
	var saw_drop: bool = false
	for index: int in range(30):
		var before: int = get_nodes_in_group(&"pickup").size()
		w._spawn_jackpot(Vector2(500.0, 0.0))
		if get_nodes_in_group(&"pickup").size() > before:
			saw_drop = true
		for enemy: Node in get_nodes_in_group(&"enemy"):
			if enemy.has_meta(&"jackpot_elite"):
				saw_elite = true
				_check(bool(enemy.get("is_elite")) and str(enemy.scene_file_path) == EnemyPaths.scene_path("enemy_bomber_elite"), "jackpot initializes the opening floor’s explosive elite")
				var drops_before: int = get_nodes_in_group(&"pickup").size()
				enemy.call("_try_drop_pickup")
				_check(get_nodes_in_group(&"pickup").size() == drops_before + 2, "jackpot elite guaranteed two drops")
				enemy.free()
	_check(saw_elite and saw_drop, "jackpot exercises both outcomes")
	var boxes: Script = load("res://scene/combat/w_box_effects.gd")
	for entry: Array in [[2, 3], [3, 2], [4, 4], [5, 5]]:
		var elite: Variant = boxes.jackpot_enemy(entry[0], entry[1])
		_check(elite.config.is_elite and (elite.has_meta(&"chapter4_actor") if int(entry[0]) >= 3 else elite.scene_file_path.contains("/sarkaz/")), "jackpot picks the active floor’s elites")
		elite.free()
	gs.call("grant_effect", "w_attack_3")
	var panel: Node = root.get_node("CharacterPanel")
	panel.call("_refresh")
	_check((panel.call("effect_texts", "w") as Array).has("攻击III"), "panel highest tier visible")
	_check(not (panel.call("effect_texts", "w") as Array).has("攻击I"), "panel no redundant lower tiers")
	panel.call("show_effect_detail", "w_attack", 3)
	_check(str(panel.call("detail_text")) == EffectCatalog.description_of("w_attack", 3), "clicked detail equals choice text")
	panel.call("_close")
	room.queue_free()
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.4).timeout
	print("OVERHAUL_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
