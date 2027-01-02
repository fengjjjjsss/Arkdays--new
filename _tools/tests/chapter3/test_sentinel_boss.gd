## ===== 战斗模式第二层平行Boss：萨卡兹哨兵（不灭旗帜）与C037断旗 =====
## 覆盖Boss池抽签与身份还原、四名持旗者轮替、强化叠层与上限、波次门槛、跪地后强化、专属掉落与C037，
## 以及持旗者与战旗图集、开场／战后对白、第五层萨卡兹旗帜事件与博士战开场战旗。
## 运行: godot --headless --path . --script res://_tools/tests/chapter3/test_sentinel_boss.gd
## 依赖 autoload 的脚本一律在运行时 load，测试脚本本身不静态引用它们。
extends "res://_tools/tests/support/test_harness.gd"

const RUN_MODE: String = "res://scene/systems/run_mode.gd" ## 模式与场景换算。
const HEART: String = "res://scene/chapter3/chapter3_heart.tscn" ## 第二层Boss房身份路径。
const SENTINEL_ROOM: String = "res://scene/battle/layer2/layer2_sentinel.tscn" ## 不灭旗帜场景。
const LAYER3_START: String = "res://scene/battle/layer3/layer3_start.tscn" ## 第三层初始房。
const BOSS_KEY: String = "route:layer2_boss" ## 本局抽签账本键。
const COMBAT: String = "res://scene/items/collectible_combat.gd" ## 藏品战斗钩子（运行时加载）。
const CATALOG: String = "res://scene/items/collectible_catalog.gd" ## 藏品目录（运行时加载）。
const UNLOCKS: String = "res://scene/systems/permanent_unlocks.gd" ## 永久解锁（运行时加载）。
const EVENTS: String = "res://scene/events/event_transactions.gd" ## 事件交易（运行时加载）。
const DIALOGUE: String = "res://scene/systems/campaign_dialogue.gd" ## 旁支剧情登记（运行时加载）。
const DOCTOR_BATTLE: String = "res://scene/chapter5/chapter5_doctor_battle.gd" ## 博士关底战场（运行时加载）。

var room: Node2D = null ## 当前不灭旗帜房间。
var spawner: Node = null ## 房间刷怪器。

## 等autoload进入树后运行。
func _initialize() -> void:
	_run.call_deferred()

## 依次跑抽签、房间、轮替、强化与藏品用例。
func _run() -> void:
	root.get_node("RoomFade").set("force_fade", true)
	_pool_case()
	await _room_case()
	await _standard_case()
	await _collectible_case()
	await _rotation_case()
	_dialogue_case()
	await _event_case()
	Engine.time_scale = 1.0
	if current_scene != null:
		current_scene.queue_free()
		current_scene = null
	await process_frame
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	print("SENTINEL_BOSS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 运行时加载依赖 autoload 的脚本。
func _script(path: String) -> Script:
	return load(path) as Script

## 战斗模式正式开局状态。
func _begin(boss: String) -> Node:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("crisis_level", 1)
	state.set("run_mode", "battle")
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	if not boss.is_empty():
		(state.get("chapter4_events") as Dictionary)[BOSS_KEY] = {"boss": boss}
	return state

## 换到真实房间并等标题结束。
func _enter(path: String) -> Node:
	var target: String = str((load(RUN_MODE) as Script).call("scene_for", path))
	check(change_scene_to_file(target) == OK, "load " + target)
	await scene_changed
	for frame: int in range(10):
		await physics_frame
	var deadline: int = Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		var hud: Node = current_scene.get_node_or_null("UI")
		if hud == null or not bool(hud.get("level_intro_playing")):
			break
		await create_timer(0.05, true, false, true).timeout
	return current_scene

## 按战斗时间等待（受 Engine.time_scale 加速）。
func _wait_game(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		await physics_frame
		left -= Engine.time_scale / float(Engine.physics_ticks_per_second)

## 等待条件成立，最多等 seconds 战斗秒。
func _wait_until(condition: Callable, seconds: float) -> bool:
	var left: float = seconds
	while left > 0.0:
		if bool(condition.call()):
			return true
		await physics_frame
		left -= Engine.time_scale / float(Engine.physics_ticks_per_second)
	return bool(condition.call())

## 清掉刷怪器登记的普通敌人（不触发掉落）。
func _clear_regular() -> void:
	for enemy: Variant in (spawner.get("_alive_enemies") as Array).duplicate():
		if is_instance_valid(enemy):
			(enemy as Node).queue_free()

## 当前持旗者。
func _sentinel() -> Variant:
	return room.get("sentinel")

## Boss池：战斗模式按局抽三位之一并记账；剧情模式固定百夫长；不灭旗帜的身份还原为2-8。
func _pool_case() -> void:
	var run_mode: Script = load(RUN_MODE) as Script
	var seen: Dictionary = {}
	for attempt: int in range(120):
		var state: Node = _begin("")
		var first: String = str(run_mode.call("layer2_boss"))
		seen[first] = true
		check(str(run_mode.call("layer2_boss")) == first, "layer 2 Boss draw is stable within a run")
		if seen.size() == 3:
			break
	check(seen.has("centurion") and seen.has("sentinel") and seen.has("piercer"), "all three layer 2 Bosses can be drawn: " + str(seen.keys()))
	_begin("sentinel")
	check(str(run_mode.call("scene_for", HEART)) == SENTINEL_ROOM, "battle mode routes the drawn sentinel to 不灭旗帜")
	check(str(run_mode.call("canonical", SENTINEL_ROOM)) == HEART, "不灭旗帜 keeps the 2-8 Boss room identity")
	_begin("centurion")
	check(str(run_mode.call("scene_for", HEART)) == "res://scene/battle/layer2/layer2_heart.tscn", "battle mode keeps the centurion copy when drawn")
	var state: Node = _begin("sentinel")
	state.set("run_mode", "story")
	check(str(run_mode.call("scene_for", HEART)) == HEART, "story mode always fights the centurion")

## 房间：同图独立波次与标题，旗帜立在中央，第一名哨兵随第一波浮现，出口接第三层。
func _room_case() -> void:
	_begin("sentinel")
	room = await _enter(HEART) as Node2D
	spawner = room.get_node("WaveSpawner")
	check(room.scene_file_path == SENTINEL_ROOM, "drawn sentinel loads 不灭旗帜")
	check(int(spawner.get("_max_living")) == 7 and is_equal_approx(float(spawner.get("_spawn_gap")), 1.0), "the real scene configures its escort pacing before the delayed first wave")
	check(str(room.get("room_title")) == "2-8 不灭旗帜", "room title is 不灭旗帜")
	check(room.get_node_or_null("SentinelBanner") != null, "the banner stands in the middle of the map")
	check(room.get_node_or_null("TacticalPlatform6") != null and room.get_node_or_null("SpawnPoint4") != null, "same map as 2-8 (platforms and doors)")
	var level: Resource = spawner.get("level_config") as Resource
	var waves: Array = level.get("waves") as Array
	check(waves.size() == 5, "the original fifth and sixth waves share one stage")
	var original: Resource = load("res://resources/config/battle_chapter3_sentinel.tres") as Resource
	var original_waves: Array = original.get("waves") as Array
	check(original_waves.size() == 6 and (original_waves[4].get("spawn_groups") as Array).size() == 2, "the next room entry still gets the original wave resource")
	var final_groups: Array = waves.back().get("spawn_groups") as Array
	var doors: Array[String] = []
	for group: Resource in final_groups:
		doors.append(str(group.get("spawn_point_name")))
	check(doors == ["SpawnPoint1", "SpawnPoint4", "SpawnPoint2", "SpawnPoint3"], "both original waves keep their four spawn groups")
	var late_groups: Array = original_waves[5].get("spawn_groups") as Array
	for index: int in range(late_groups.size()):
		check(is_equal_approx(float(final_groups[index + 2].get("start_delay")), float(late_groups[index].get("start_delay")) + 6.0), "late groups start six seconds after their original offsets")
	var allowed: Array[String] = ["blade", "archer", "caster", "greatsword", "blade_elite", "archer_elite", "caster_elite", "greatsword_elite"]
	var only_allowed: bool = true
	var elites: int = 0
	for wave: Resource in waves:
		for group: Resource in wave.get("spawn_groups"):
			for entry: Resource in group.get("spawn_entries"):
				var key: String = (entry.get("enemy_scene") as PackedScene).resource_path.get_file().get_basename().trim_prefix("enemy_sarkaz_")
				only_allowed = only_allowed and key in allowed
				elites += int(entry.get("count")) if key.ends_with("_elite") else 0
	check(only_allowed and elites > 0, "waves only use blades, casters, archers, greatswords and their elites")
	var gate: Node = room.get_node("LevelGate")
	check(str(gate.get("next_level_path")) == LAYER3_START, "不灭旗帜 exit leads to layer 3")
	var manager: Node = room.get_node_or_null("MainlineSquad")
	check(manager != null and str(manager.get("phase")) == "ch3_sentinel_intro", "不灭旗帜 opens with the W and sentinel standoff")
	if manager != null and str(manager.get("phase")) != "playing":
		manager.call("_finish_story")
	if manager != null:
		for actor: Node in manager.get("members"):
			actor.set("dev_invincible", true)
			actor.set_physics_process(false)
		for ai: Node in manager.get("_ais"):
			ai.set_physics_process(false)
			ai.set_process(false)
	check(await _wait_until(func() -> bool: return is_instance_valid(_sentinel()), 8.0), "first sentinel emerges with the first wave")
	var first: Variant = _sentinel()
	if first != null:
		var crisis: Script = load("res://scene/systems/crisis_level.gd") as Script
		check(first.config.display_name == "萨卡兹哨兵" and first.max_hp == int(crisis.call("enemy_hp", 100, "enemy")), "first holder is a 萨卡兹哨兵 with 100 health")
		check(is_equal_approx(first.config.defense, 1.0) and is_equal_approx(first.config.magic_resistance, 2.0), "sentinel defense 1 and arts resistance 2")
		check(first not in (spawner.get("_alive_enemies") as Array), "sentinel does not block ordinary wave clears")
		var start: Vector2 = first.global_position
		first.call("knock_back", Vector2.RIGHT, 40.0)
		await _wait_game(0.5)
		check(first.global_position.distance_to(start) < 1.0, "sentinel holds its place beside the flag")
		var hud: CanvasLayer = room.get_node_or_null("SentinelHUD") as CanvasLayer
		check(hud != null and hud.visible, "sentinel health bar is shown")
		var sprite: AnimatedSprite2D = first.animated_sprite as AnimatedSprite2D
		var frames: SpriteFrames = sprite.sprite_frames
		check(frames.has_animation(&"idle") and frames.has_animation(&"pulse") and frames.has_animation(&"death") and sprite.animation == &"idle", "holder plays the authored idle animation")
		check(is_equal_approx(sprite.scale.x, 0.8) and is_equal_approx(float(first.config.collision_radius), 9.0), "holder sheet shown enlarged at 0.8 with a matching body")
		var banner: Node2D = room.get_node("SentinelBanner") as Node2D
		check(banner.get_node_or_null("BannerSprite") != null, "the planted banner uses the authored banner strip")
		check(await _wait_until(func() -> bool: return banner.modulate.a < 0.05, 1.0), "the planted banner fades while a holder carries it")

## 强化：只给在场敌方萨卡兹单位，攻速与移速各+10%并回10%生命；站立时叠满8层后既不加速也不回血。
func _standard_case() -> void:
	var blade: Variant = (load("res://resources/enemies/sarkaz/enemy_sarkaz_blade_elite.tscn") as PackedScene).instantiate()
	room.add_child(blade)
	blade.global_position = Vector2(120, 120)
	await physics_frame
	var base_speed: float = blade._get_speed()
	var base_rate: float = blade.get_attack_rate_scale()
	blade.current_hp = 1.0
	var before: int = int(room.get("pulse_count"))
	room.call("pulse")
	check(int(room.get("pulse_count")) == before + 1, "pulse counted")
	check((blade.get_meta(&"sentinel_standard_stacks", []) as Array).size() == 1, "a pulse stacks once on a present Sarkaz unit")
	check(is_equal_approx(blade.get_attack_rate_scale(), base_rate * 1.1) and is_equal_approx(blade._get_speed(), base_speed * 1.1), "attack speed and move speed +10%")
	check(is_equal_approx(blade.current_hp, 1.0 + float(blade.max_hp) * 0.10), "heals 10% of max health")
	for index: int in range(12):
		room.call("pulse")
	check((blade.get_meta(&"sentinel_standard_stacks", []) as Array).size() == 8, "living holders cap at eight stacks")
	check(is_equal_approx(blade.get_attack_rate_scale(), base_rate * 1.8), "eight stacks give +80% attack speed")
	var capped_hp: float = 1.0
	blade.current_hp = capped_hp
	room.call("pulse")
	check(is_equal_approx(blade.current_hp, capped_hp), "a capped unit is no longer healed")
	var late: Variant = (load("res://resources/enemies/sarkaz/enemy_sarkaz_archer.tscn") as PackedScene).instantiate()
	room.add_child(late)
	late.global_position = Vector2(140, 120)
	await physics_frame
	check((late.get_meta(&"sentinel_standard_stacks", []) as Array).size() == 0, "units arriving later do not inherit stacks")
	var drone: Variant = (load("res://resources/enemies/drone/enemy_drone_yaoguai.tscn") as PackedScene).instantiate() if ResourceLoader.exists("res://resources/enemies/drone/enemy_drone_yaoguai.tscn") else null
	if drone != null:
		room.add_child(drone)
		await physics_frame
		room.call("pulse")
		check((drone.get_meta(&"sentinel_standard_stacks", []) as Array).size() == 0, "non-Sarkaz enemies are not buffed")
		drone.queue_free()
	check((_sentinel().get_meta(&"sentinel_standard_stacks", []) as Array).size() == 0 if is_instance_valid(_sentinel()) else true, "the holder itself is not buffed")
	blade.queue_free()
	late.queue_free()
	await physics_frame

## 轮替、终局并波与结算；跪地后旗帜持续飘动，扶旗状态控制强化且不回血。
func _rotation_case() -> void:
	Engine.time_scale = 8.0
	var state: Node = root.get_node("GameState")
	(state.get("collectible_boss_claims") as Dictionary).clear()
	var gate_callable: Callable = spawner.get("wave_gate") as Callable
	check(gate_callable.is_valid() and not bool(gate_callable.call(2)) and bool(gate_callable.call(1)), "wave 3 is gated by the first sentinel")
	spawner.set("_current_wave_index", 1)
	spawner.set("_state", 3)
	_clear_regular()
	await _wait_game(1.0)
	check(int(spawner.call("get_current_wave_index")) == 1, "wave 3 does not start while the first sentinel lives")
	var pulse_before: int = int(room.get("pulse_count"))
	await _wait_game(5.2)
	check(int(room.get("pulse_count")) > pulse_before, "a living sentinel pulses every 5 seconds")
	var names: Array[String] = []
	for index: int in range(3):
		var holder: Variant = _sentinel()
		check(is_instance_valid(holder), "holder %d present" % (index + 1))
		if not is_instance_valid(holder):
			return
		names.append(holder.config.display_name)
		holder._take_damage(9999.0, null, &"direct", true)
		check(int(room.get("fallen_count")) == index + 1, "holder %d fall counted" % (index + 1))
		_clear_regular()
		if index < 2:
			check(await _wait_until(func() -> bool: return int(spawner.call("get_current_wave_index")) == index + 2, 2.0), "next wave opens after the holder falls")
			spawner.set("_state", 3)
			_clear_regular()
		var during: int = int(room.get("pulse_count"))
		await _wait_game(2.5)
		check(int(room.get("pulse_count")) == during and not is_instance_valid(_sentinel()), "no pulse during the handover")
		check((room.get_node("SentinelBanner") as Node2D).modulate.a > 0.95, "the dropped banner stands during the handover")
		check(await _wait_until(func() -> bool: return is_instance_valid(_sentinel()), 4.0), "next holder emerges after the handover")
	var last: Variant = _sentinel()
	if not is_instance_valid(last):
		return
	names.append(last.config.display_name)
	check(names == ["萨卡兹哨兵", "萨卡兹哨兵", "萨卡兹哨兵", "最后的哨兵"], "three sentinels then the last sentinel: " + str(names))
	check(await _wait_until(func() -> bool: return int(spawner.get("_wave_spawned")) >= 1 and int(spawner.get("_state")) == 2, 3.0), "the first escort spawns while the last sentinel is alive")
	check(int(spawner.get("_wave_spawned")) == 1, "the first escort is not part of a simultaneous spawn burst")
	check(int(spawner.call("get_current_wave_index")) == 4 and int(last.current_hp) > 0, "the last sentinel fights alongside the merged wave")
	spawner.call("force_complete_current_wave")
	check(bool(spawner.get("deferred_final_clear")) and not bool(room.get("_finished")), "ordinary clear waits for the last sentinel")
	spawner.set("_current_wave_index", 4)
	spawner.set("_state", 3)
	var probe: Node2D = (load("res://resources/enemies/sarkaz/enemy_sarkaz_blade.tscn") as PackedScene).instantiate() as Node2D
	probe.position = Vector2(270, 296)
	room.add_child(probe)
	probe.set_physics_process(false)
	probe.set("current_hp", 1.0)
	spawner.call("register_existing_enemy", probe)
	await _living_heal_case(probe, last)
	probe.set_meta(&"sentinel_standard_stacks", [])
	probe.call("apply_effect_speed", &"sentinel_standard", 1.0, 1.0, 0.0)
	probe.set("current_hp", 1.0)
	var stacked: Node2D = (load("res://resources/enemies/sarkaz/enemy_sarkaz_blade.tscn") as PackedScene).instantiate() as Node2D
	stacked.position = Vector2(215, 296)
	room.add_child(stacked)
	stacked.set_physics_process(false)
	for index: int in range(10):
		room.call("apply_standard", stacked, 0.10 if index < 4 else 0.15, 0.0, 1.0)
	check((stacked.get_meta(&"sentinel_standard_stacks") as Array).size() == 8, "can enter the transition with eight mixed stacks")
	last._take_damage(9999.0, null, &"direct", true)
	check((stacked.get_meta(&"sentinel_standard_stacks") as Array).size() == 6, "falling immediately clamps existing stacks to six")
	check(is_equal_approx(float(stacked.call("_effect_speed_scale", false)), 1.7), "the first six stacks keep their original bonuses")
	stacked.queue_free()
	check(bool(room.get("kneeling")) and not bool(room.get("_finished")), "the last sentinel kneels and surviving troops still block victory")
	await _flag_case(probe)
	var claims: Dictionary = state.get("collectible_boss_claims") as Dictionary
	check(claims.has("sarkaz_sentinel"), "the last sentinel settles its exclusive drop")
	if claims.has("sarkaz_sentinel"):
		var claim: Dictionary = claims["sarkaz_sentinel"]
		check(str(claim.get("collectible_id", "")) == ("C037" if bool(claim.get("granted", false)) else ""), "the drop can only be 断旗")
		check(float(claim.get("seconds", 0.0)) > 5.0, "drop timing covers the whole holder rotation: %.1f" % float(claim.get("seconds", 0.0)))
	var unlock_found: bool = false
	for entry: Dictionary in _script(UNLOCKS).call("entries") as Array:
		if str(entry.get("target", "")) == "C037" and str(entry.get("stat", "")) == "boss_sarkaz_sentinel":
			unlock_found = true
	check(unlock_found, "C037 unlocks on the first last-sentinel defeat")
	Engine.time_scale = 1.0

## 短眩晕在读条结束前消失也会取消这一轮回血，下轮恢复。
func _living_heal_case(probe: Node2D, holder: Node) -> void:
	room.set("_pulse_left", 0.9)
	holder.call("apply_stun", 0.8)
	await _wait_game(1.0)
	check(not bool(holder.call("is_stunned")), "the short stun wore off before the pulse")
	check(is_equal_approx(float(probe.get("current_hp")), 1.0), "a stun during the warning cancels healing even if it expires before release")
	check((probe.get_meta(&"sentinel_standard_stacks", []) as Array).size() == 1, "interrupting healing still allows the speed buff")
	room.set("_pulse_left", 0.9)
	await _wait_game(1.0)
	check(is_equal_approx(float(probe.get("current_hp")), 1.0 + float(probe.get("max_hp")) * 0.15), "an uninterrupted last sentinel pulse heals 15% across the room")

## 跪地后核对鼓舞频率、战旗飘动、扶旗速度与清场。
func _flag_case(probe: Node2D) -> void:
	var banner: Node2D = room.get_node("SentinelBanner") as Node2D
	var sprite: AnimatedSprite2D = banner.get_node("BannerSprite") as AnimatedSprite2D
	var kneel_start: int = int(room.get("pulse_count"))
	await _wait_game(2.8)
	check(int(room.get("pulse_count")) == kneel_start + 1, "the kneeling flag pulses every 2.5 seconds")
	check(is_equal_approx(float(probe.get("current_hp")), 1.0), "kneeling pulses never heal")
	var stacks: Array = probe.get_meta(&"sentinel_standard_stacks", []) as Array
	check(stacks.size() == 1 and is_equal_approx(float(stacks[0]), 0.15), "kneeling pulses add 15% before decay")
	check(probe.get("sentinel_flag") == banner and probe.call("_get_nav_target_position") == banner.global_position, "a living ground Sarkaz is routed to the flag")
	var kneel: AnimatedSprite2D = room.get_node_or_null("LastSentinelKneel") as AnimatedSprite2D
	check(kneel != null and kneel.visible and kneel.animation == &"kneel", "the kneeling figure remains visible")
	check(banner.modulate.a > 0.95 and sprite.is_playing() and sprite.sprite_frames.get_frame_count(&"wave") > 1, "the planted flag keeps waving")
	await _wait_game(12.4)
	check(is_zero_approx(float(room.get("_flag_state"))), "the unattended flag reaches zero after fifteen seconds")
	check(is_equal_approx(float(probe.call("_effect_speed_scale", false)), 1.0), "existing stacks have no speed effect at zero flag strength")
	kneel_start = int(room.get("pulse_count"))
	await _wait_game(2.6)
	check(int(room.get("pulse_count")) == kneel_start, "a depleted flag stops pulsing")
	probe.global_position = banner.global_position
	await _wait_game(3.0)
	var recovered: float = float(room.get("_flag_state"))
	check(absf(recovered - 3.0) < 0.3, "a Sarkaz in the flag circle recovers strength at one second per second")
	check(float(probe.call("_effect_speed_scale", false)) > 1.0, "existing speed stacks regain strength")
	probe.global_position = banner.global_position + Vector2(40, 0)
	await _wait_game(1.0)
	check(absf(float(room.get("_flag_state")) - (recovered - 1.0)) < 0.3, "leaving the flag circle reverses recovery at the same rate")
	probe.set_physics_process(true)
	check(await _wait_until(func() -> bool: return probe.global_position.distance_to(banner.global_position) <= 24.0, 6.0), "the assigned Sarkaz actually reaches the flag")
	await _wait_game(5.1)
	check((probe.get_meta(&"sentinel_standard_stacks", []) as Array).size() == 6, "kneeling stacks cap at six")
	check(is_equal_approx(float(probe.get("current_hp")), 1.0), "restoring the flag still never heals")
	probe.queue_free()
	check(await _wait_until(func() -> bool: return bool(room.get("_finished")), 2.0), "the room clears when the last ordinary enemy is gone")

## C037：队伍击杀按概率立旗并吸引附近敌人；只有当前主控命中旗帜范围内的敌人才触发冲击，各旗冷却2秒。
func _collectible_case() -> void:
	var row: Dictionary = _script(CATALOG).call("row", "C037") as Dictionary
	check(bool(row.get("enabled", false)) and str(row.get("boss_id", "")) == "sarkaz_sentinel", "C037 is enabled as the sentinel drop")
	var state: Node = root.get_node("GameState")
	(state.get("collectibles") as Dictionary)["C037"] = 1
	var manager: Node = room.get_node("MainlineSquad")
	var controlled: Variant = null
	var other: Variant = null
	for actor: Node in manager.get("members"):
		if str(state.call("role_of", actor)) == _script(CATALOG).call("controlled_role"):
			controlled = actor
		elif other == null:
			other = actor
	check(controlled != null and other != null, "squad has a controlled operator and a teammate")
	if controlled == null or other == null:
		return
	var victim: Variant = (load("res://resources/enemies/sarkaz/enemy_sarkaz_greatsword.tscn") as PackedScene).instantiate()
	var bystander: Variant = (load("res://resources/enemies/sarkaz/enemy_sarkaz_greatsword.tscn") as PackedScene).instantiate()
	var far: Variant = (load("res://resources/enemies/sarkaz/enemy_sarkaz_greatsword.tscn") as PackedScene).instantiate()
	for unit: Variant in [victim, bystander, far]:
		room.add_child(unit)
		unit.set_physics_process(false)
	victim.global_position = Vector2(200, 232)
	bystander.global_position = Vector2(230, 232)
	far.global_position = Vector2(200 + 100, 232)
	victim.last_damage_source = weakref(controlled)
	for attempt: int in range(80):
		_script(COMBAT).call("_try_drop_standard", victim)
	var dropped: Array[Node] = get_nodes_in_group(&"collectible_standard")
	check(dropped.size() > 0 and dropped.size() < 40, "party kills leave a standard by chance: %d / 80" % dropped.size())
	for node: Node in dropped:
		node.queue_free()
	victim.last_damage_source = null
	_script(COMBAT).call("_try_drop_standard", victim)
	await physics_frame
	var standard: Node2D = _script(COMBAT).call("spawn_standard", victim, controlled) as Node2D
	far.set_physics_process(true)
	await physics_frame
	await physics_frame
	check(far.get("_lure_target") == standard, "nearby enemies are lured to the standard")
	far.set_physics_process(false)
	var hp_before: float = bystander.current_hp
	_script(COMBAT).call("_standard_after_hit", victim, other)
	check(int(standard.get("strikes")) == 0, "a teammate hit does not trigger the standard")
	_script(COMBAT).call("_standard_after_hit", victim, controlled)
	check(int(standard.get("strikes")) == 1 and bystander.current_hp < hp_before, "the controlled operator's hit triggers the shockwave")
	var hp_after: float = bystander.current_hp
	_script(COMBAT).call("_standard_after_hit", victim, controlled)
	check(int(standard.get("strikes")) == 1 and is_equal_approx(bystander.current_hp, hp_after), "each standard has a 2 second cooldown")
	(state.get("collectibles") as Dictionary).erase("C037")
	var loose: Node2D = _script(COMBAT).call("spawn_standard", victim, controlled) as Node2D
	await physics_frame
	_script(COMBAT).call("_standard_after_hit", victim, controlled)
	check(int(loose.get("strikes")) == 1, "a standing standard still answers the controlled operator without owning 断旗")
	await _wait_game(4.2)
	check(not is_instance_valid(standard), "the standard leaves after 4 seconds")
	for unit: Variant in [victim, bystander, far]:
		if is_instance_valid(unit):
			unit.queue_free()
	(state.get("collectibles") as Dictionary).erase("C037")

## 对白：不灭旗帜开场与战后、战斗模式百夫长战后的台词。
func _dialogue_case() -> void:
	var dialogue: Script = _script(DIALOGUE)
	var intro: Resource = load("res://resources/dialogue/ch3_sentinel_intro.tres")
	check(_lines(intro) == ["W：扛旗子的，我们是来谈条件的", "哨兵：我们的旗帜，就是条件"], "不灭旗帜 standoff lines")
	check(_lines(dialogue.call("story_lines", "ch3_sentinel_outro") as Resource) == ["萨卡兹们：别打了，我们认输", "萨卡兹们：到时候我们上就是"], "不灭旗帜 surrender lines")
	var state: Node = root.get_node("GameState")
	state.set("run_mode", "battle")
	check(_lines(dialogue.call("story_lines", "chapter3_outro") as Resource) == ["百夫长：够了，我认输。", "百夫长：到时候我会上的。"], "battle mode centurion surrenders in two lines")
	state.set("run_mode", "story")
	check(str(_lines(dialogue.call("story_lines", "chapter3_outro") as Resource)).contains("龙门"), "story mode keeps the original centurion outro")
	state.set("run_mode", "battle")

## 台词资源 -> ["说话人：台词"]。
func _lines(resource: Resource) -> Array:
	var result: Array = []
	if resource == null:
		return result
	for line: Resource in resource.get("lines"):
		result.append("%s：%s" % [str(line.get("speaker")), str(line.get("text"))])
	return result

## 第五层萨卡兹旗帜：只在开局持有断旗的路线开放；交还断旗失去藏品、W同胞升到III、博士战开场立旗60秒；留下则全队回满。
func _event_case() -> void:
	var events: Script = _script(EVENTS)
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/chapter5_rooms.json")) as Dictionary
	var row: Dictionary = {}
	for entry: Dictionary in registry["rooms"]:
		if str(entry["id"]) == "c5_event_standard":
			row = entry
	check(str(row.get("requires_collectible", "")) == "C037" and str(row.get("tier", "")) == "event" and ResourceLoader.exists(str(row.get("scene_path", ""))), "萨卡兹旗帜 is a floor 5 event gated by 断旗")
	var state: Node = _begin("")
	state.set("collectibles", {"C037": 1})
	check(bool(events.call("standard_held")), "holding 断旗 opens the choice")
	check(not bool(events.call("standard_choose", "test:standard_floor4", true, [], 4)), "only floor 5 offers the flag event")
	check(events.call("standard_choose", "test:standard", true, [], 5), "returning the flag resolves the event")
	check(not (state.get("collectibles") as Dictionary).has("C037") and bool(events.call("standard_returned")), "returning removes 断旗 and is recorded for the doctor battle")
	check(int(state.call("owned_effect_level", "w", "w_compatriots")) == 3, "W gains 同胞III")
	check(not bool(events.call("standard_choose", "test:standard", false, [], 5)), "the event resolves only once")
	state = _begin("")
	state.set("collectibles", {"C037": 1})
	var member: Node = (load("res://scene/player.tscn") as PackedScene).instantiate()
	root.add_child(member)
	await process_frame
	member.set("current_hp", 1.0)
	check(events.call("standard_choose", "test:standard_keep", false, [member], 5), "keeping the flag resolves the event")
	check(is_equal_approx(float(member.get("current_hp")), float(member.call("get_max_health"))) and (state.get("collectibles") as Dictionary).has("C037") and not bool(events.call("standard_returned")), "keeping heals the squad and keeps 断旗")
	member.queue_free()
	state.set("collectibles", {})
	check(not bool(events.call("standard_choose", "test:standard_empty", true, [], 5)), "without 断旗 there is nothing to return")
	var fake: Node2D = Node2D.new()
	var start: Node2D = Node2D.new()
	start.name = "Player"
	start.position = Vector2(168, 408)
	fake.add_child(start)
	root.add_child(fake)
	var battle: Node = _script(DOCTOR_BATTLE).new() as Node
	battle.set("_room", fake)
	battle.call("_plant_returned_standard")
	check(fake.get_node_or_null("ReturnedStandard") == null, "no opening flag unless 断旗 was returned")
	(state.get("chapter4_events") as Dictionary)["run:standard"] = {"returned": true}
	battle.call("_plant_returned_standard")
	var planted: Node2D = fake.get_node_or_null("ReturnedStandard") as Node2D
	check(planted != null and is_equal_approx(float(planted.get("left")), 60.0) and planted.position == Vector2(208, 408), "returning 断旗 plants a 60 second flag ahead of the start")
	battle.free()
	fake.queue_free()
	await process_frame
