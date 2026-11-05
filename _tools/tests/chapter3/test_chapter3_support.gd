## ===== Real party support, upgrade checkpoint and timer bomb regression =====
extends SceneTree

## 全队已持有效果的等级总和。
func _effect_levels(gs: Node) -> int:
	var total: int = 0
	var table: Dictionary = gs.call("effect_table") as Dictionary
	for role: Variant in table:
		for series: Variant in (table[role] as Dictionary):
			total += int((table[role] as Dictionary)[series])
	return total

## Minimal real gate contract prevents missing-node warnings in isolated reward tests.
class TestGate extends Node:
	var activated: bool = false
	## Record when the actual room calls its gate.
	func activate() -> void:
		activated = true

var _checks: int = 0
var _failures: int = 0

## Defer until autoload state and imported scenes exist.
func _initialize() -> void:
	_run.call_deferred()

## Preserve every failed assertion in engine output and process status.
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CH3_SUPPORT_FAIL: " + label)

## Use real W, Kingslayer and Skull actors and the actual shared GameState.
func _run() -> void:
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	# This mechanics fixture excludes the audio mixer, which is outside these assertions.
	var audio: Node = root.get_node("AudioManager")
	var audio_pool: Array[AudioStreamPlayer] = audio.get("_sfx_pool")
	var silent_pool: Array[AudioStreamPlayer] = []
	audio.set("_sfx_pool", silent_pool)
	var room: Node2D = (load("res://scene/skull_squad_test.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	await process_frame
	await physics_frame
	room.set_process(false)
	room.set_physics_process(false)
	var members: Array = room.get("members")
	for actor: Node in members:
		actor.set_physics_process(false)
	for ai: Node in room.get("_ais"):
		ai.set_physics_process(false)
	var w: Variant = members[0]
	var a: Variant = members[1]
	var b: Variant = members[2]
	w.global_position = Vector2(96, 104)
	a.global_position = Vector2(120, 104)
	b.global_position = Vector2(250, 104)
	w.shield_cells = 0
	a.shield_cells = 0
	b.shield_cells = 0
	var shield: PickupConfig = load("res://resources/pickups/pickup_ally_shield.tres") as PickupConfig
	_check(w.apply_pickup(shield), "support shield applies")
	_check(w.shield_cells == 0 and a.shield_cells == 1 and b.shield_cells == 1, "collector excluded, both nearby living allies shielded")
	b.global_position = Vector2(300, 104)
	_check(w.apply_pickup(shield) and a.shield_cells == 2 and b.shield_cells == 1, "range excludes distant ally")
	a.shield_cells = 3
	_check(not w.apply_pickup(shield), "ineffective support is not consumed")
	gs.set("shield_capacity_upgrade", true)
	_check(w.apply_pickup(shield) and a.shield_cells == 4, "shared capacity permits fourth shield")
	a.set("is_downed", true)
	a.current_hp = 0
	b.global_position = Vector2(145, 104)
	b.current_hp = 1
	var heal: PickupConfig = load("res://resources/pickups/pickup_ally_heal.tres") as PickupConfig
	_check(w.apply_pickup(heal) and b.current_hp == 2 and a.current_hp == 0, "heal ignores closer downed ally and restores instantly")
	a.set("is_downed", false)
	a.current_hp = 1
	b.current_hp = 1
	_check(w.apply_pickup(heal) and a.current_hp == 2 and b.current_hp == 1, "heal chooses nearest wounded ally")
	a.current_hp = a.get_max_health()
	b.current_hp = b.get_max_health()
	_check(not w.apply_pickup(heal), "full party leaves support heal on ground")
	gs.set("skill_capacity_upgrade", true)
	gs.set("w_bomb_unlocked", true)
	w.bomb_cells = 1
	w.bomb_recharge_left = 2.5
	var typed_members: Array[Node2D] = []
	for actor: Node2D in members:
		typed_members.append(actor)
	gs.call("capture_squad_checkpoint", typed_members, "w")
	gs.set("skill_capacity_upgrade", false)
	gs.set("shield_capacity_upgrade", false)
	gs.set("w_bomb_unlocked", false)
	gs.call("restore_room_checkpoint")
	_check(int(gs.call("get_skill_capacity")) == 3 and int(gs.call("get_max_shield_cells")) == 4 and bool(gs.get("w_bomb_unlocked")), "retry restores both capacity flags and unlock")
	w.bomb_cells = 0
	gs.call("restore_squad_member", w)
	_check(w.bomb_cells == 1 and is_equal_approx(w.bomb_recharge_left, 2.5), "retry restores equipment inventory and partial recharge")
	w._update_time_bombs(2.6)
	_check(w.bomb_cells == 2, "inventory recharges one cell after remaining countdown")
	w.current_hp = 3
	_check(w.try_place_time_bomb() and w.bomb_cells == 1, "bomb placement consumes one equipment cell")
	var bomb: Node = get_first_node_in_group(&"w_time_bomb")
	_check(bomb != null and is_equal_approx(float(bomb.get("fuse")), 3.0), "real stationary bomb has three second fuse")
	var enemy: Variant = (load("res://resources/enemies/common/enemy.tscn") as PackedScene).instantiate()
	enemy.config = load("res://resources/enemies/common/enemy_shelled.tres") as EnemyConfig
	room.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = w.global_position + Vector2(32, 0)
	var hp_before: float = enemy.current_hp
	var ally_hp: float = a.current_hp
	bomb.call("_physics_process", 3.1)
	_check(enemy.current_hp < hp_before and a.current_hp == ally_hp and w.current_hp == 3, "bomb damages real enemy without friendly fire")
	var field_script: Script = load("res://scene/effects/silence_field.gd") as Script
	var field1: Node2D = field_script.new() as Node2D
	var field2: Node2D = field_script.new() as Node2D
	field1.position = enemy.global_position
	field2.position = enemy.global_position
	room.add_child(field1)
	room.add_child(field2)
	field1.set_physics_process(false)
	field2.set_physics_process(false)
	_check(bool(enemy.get_meta(&"attack_suppressed", false)), "field suppresses enemy immediately")
	field1.free()
	_check(bool(enemy.get_meta(&"attack_suppressed", false)), "overlapping field retains suppression when first expires")
	enemy.global_position += Vector2(160, 0)
	field2.call("_refresh_members")
	_check(not bool(enemy.get_meta(&"attack_suppressed", false)), "leaving field releases suppression")
	enemy.global_position = field2.global_position
	field2.call("_refresh_members")
	field2.call("_physics_process", 5.1)
	_check(not bool(enemy.get_meta(&"attack_suppressed", false)), "expiration releases suppression")
	var pickup: Variant = (load("res://scene/pickup.tscn") as PackedScene).instantiate()
	pickup.config = heal
	room.add_child(pickup)
	pickup.global_position = w.global_position
	a.current_hp = a.get_max_health()
	b.current_hp = b.get_max_health()
	pickup.call("_on_body_entered", w)
	_check(not pickup.is_queued_for_deletion() and bool(pickup.get("_support_blocked")), "ineffective real pickup stays in room")
	_check(bool((pickup.get_node("Sprite2D").material as ShaderMaterial).get_shader_parameter("blink_enabled")), "blocked support flashes immediately")
	a.current_hp -= 1
	pickup.call("_on_body_entered", w)
	_check(pickup.is_queued_for_deletion() and a.current_hp == a.get_max_health(), "same pickup consumes once teammate needs healing")
	gs.call("reset_run")
	var reward_script: Script = load("res://scene/floor2/floor2_room.gd") as Script
	var reward: Node2D = reward_script.new() as Node2D
	reward.set("reward_room", true)
	reward.set("reward_id", "reward3a")
	var gate: TestGate = TestGate.new()
	gate.name = "LevelGate"
	reward.add_child(gate)
	room.add_child(reward)
	var ui: CanvasLayer = CanvasLayer.new()
	ui.name = "UI"
	reward.add_child(ui)
	reward.call("_open_next_pool", ui)
	var panel: Control = reward.get("_panel") as Control
	_check(panel != null and panel.find_children("*", "Button", true, false).size() >= 2,
		"chapter three reward shows a real pool panel")
	var owned_before: int = (gs.call("owned_effect_ids") as Array).size()
	_check(not gate.activated, "池子没领完时出口不开")
	for step: int in range(6):
		if bool(reward.get("_reward_done")):
			break
		reward.call("choose_pool_index", 0)
		await process_frame
	_check((gs.call("owned_effect_ids") as Array).size() > owned_before, "pool choices grant effect entries")
	_check(gate.activated, "领完全部池子后开出口")
	reward.free()
	var reward2: Node2D = reward_script.new() as Node2D
	reward2.set("reward_room", true)
	reward2.set("reward_id", "reward3b")
	var gate2: TestGate = TestGate.new()
	gate2.name = "LevelGate"
	reward2.add_child(gate2)
	room.add_child(reward2)
	var ui2: CanvasLayer = CanvasLayer.new()
	ui2.name = "UI"
	reward2.add_child(ui2)
	## 第二间可能抽到升级，条目数不变，改按总等级判断确实领到了。
	var levels_after: int = _effect_levels(gs)
	reward2.call("_open_next_pool", ui2)
	for step: int in range(6):
		if bool(reward2.get("_reward_done")):
			break
		reward2.call("choose_pool_index", 0)
		await process_frame
	_check(_effect_levels(gs) > levels_after and gate2.activated,
		"第二间奖励房同样能领满并开出口")
	_check(gs.get("claimed_rewards") == ["reward3a", "reward3b"], "reward ownership records both rooms once")
	reward2.free()
	room.queue_free()
	await process_frame
	gs.call("reset_run")
	for channel: Node in root.get_node("AudioManager").get_children():
		if channel is AudioStreamPlayer:
			(channel as AudioStreamPlayer).stop()
			(channel as AudioStreamPlayer).stream = null
	await create_timer(0.2).timeout
	audio.set("_sfx_pool", audio_pool)
	print("CH3_SUPPORT_PASS checks=%d failures=%d" % [_checks, _failures])
	quit(1 if _failures else 0)
