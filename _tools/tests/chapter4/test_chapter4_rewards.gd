## ===== Fourth-chapter persistent loot and real scene interaction regression =====
extends "res://_tools/tests/support/test_harness.gd"
var state: Node = null ## Initialized after project autoloads.
var rewards: Script = null ## Load after autoloads to allow GameState identifier resolution.

## Wait for autoload initialization before invoking reward generation.
func _initialize() -> void:
	_run.call_deferred()

## Continue after a failure so the report contains independent regressions.
## Extract a kind without depending on item order or random special subtype.
func _kind(items: Array[Dictionary], kind: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item: Dictionary in items:
		if str(item["kind"]) == kind:
			result.append(item)
	return result

## Matrix covers both pool mixes, finite high-build probability and every special category.
func _matrix() -> void:
	var seen_special: Dictionary = {}
	var hard_high: int = 0
	for tier: String in ["normal", "hard", "extreme"]:
		for seed_value: int in range(80):
			for captured: int in [0, 2, 4]:
				var key: String = "%s:%d:%d" % [tier,seed_value,captured]
				var settlement: Dictionary = rewards.ensure_loot(key,tier,captured,4,seed_value)
				_check(int(settlement["captured"]) == captured and int(settlement["total"]) == 4, "settlement saves blue group snapshot")
				var loot: Array[Dictionary] = rewards.items(key)
				var effects: Array[Dictionary] = _kind(loot,"effect")
				var special_count: int = 0
				var base_sizes: Array[int] = []
				var unique: Dictionary = {}
				for item: Dictionary in loot:
					_check(not unique.has(item["id"]), "each drop has distinct claim identity")
					unique[item["id"]] = true
					_check(not bool(item["claimed"]) and not bool(item["abandoned"]), "fresh drop is pending")
					if bool(item["special"]):
						special_count += 1
						seen_special[tier+":"+str(item["kind"])] = true
					if str(item["kind"]) != "effect":
						continue
					var size: int = int(item["size"])
					var special: bool = bool(item["special"])
					_check(bool(item["lv4_enabled"]) == (special or (tier == "extreme" and size == 5)), "Lv4 allowed only special or extreme base five")
					_check(str(item["pool_type"]) == ({3:"build",4:"build",5:"high_build"}).get(size,"invalid"), "P5: pool follows actual size only (3/4 standard build, 5 legacy high_build); Lv4 permission stays a separate flag")
					if special:
						_check(size == (4 if tier == "normal" else 5), "special effect size matches difficulty")
					else:
						base_sizes.append(size)
						if tier == "normal":
							_check(size in [3,4], "normal base uses growth or build")
						elif tier == "hard":
							_check(size in [4,5], "hard base uses build or rare high build")
							hard_high += 1 if size == 5 else 0
				_check(base_sizes.size() == (3 if tier == "extreme" else 2), "base number of effect drops")
				if tier == "extreme":
					_check(base_sizes[0] == 5 and base_sizes[1] in [3,4] and base_sizes[2] in [3,4], "extreme starts five then two mixed pools")
					_check(effects.size() == (4 if captured == 4 else 3), "extreme max four effects")
				_check(special_count == (3 if tier == "extreme" else 1) if captured == 4 else special_count == 0, "special drops require all blue groups")
				var currency: Array[Dictionary] = _kind(loot,"currency")
				var rules: Dictionary = rewards.config()["tiers"][tier]
				_check(int(currency[0]["amount"]) == int(rules["base_ingots"])+captured*int(rules["point_ingots"]), "currency equals base plus captured blue groups")
	_check(hard_high > 0 and hard_high < 80*3*2, "hard high build appears but is not guaranteed")
	for tier: String in ["normal","hard","extreme"]:
		for kind: String in ["effect","currency","collectible"]:
			_check(seen_special.has(tier+":"+kind), "seed coverage reaches " + tier + " special " + kind)
	rewards.ensure_loot("boss","boss",4,4,4,5)
	_check(rewards.items("boss").is_empty(), "final Boss still grants no ordinary loot")

## Repeated generation, UI returns and retry never reroll or repeat economic grants.
func _persistence() -> void:
	state.reset_run()
	state.capture_room_checkpoint(3.0,0.0)
	var key: String = "persistence"
	rewards.ensure_loot(key,"extreme",4,4,912)
	var initial: Array[Dictionary] = rewards.items(key)
	rewards.ensure_loot(key,"normal",0,9,12345)
	_check(rewards.items(key) == initial, "settlement snapshot immutable on duplicate callback")
	var item: Dictionary = _kind(initial,"effect")[0]
	var options: Array[String] = rewards.effect_options(key,str(item["id"]))
	var counters: Dictionary = state.effect_pool_state.duplicate(true)
	_check(options.size() == 5, "extreme base has five actual choices")
	_check(rewards.effect_options(key,str(item["id"])) == options and state.effect_pool_state == counters, "return to same pool preserves options and protection counters")
	_check(not rewards.claim_effect(key,str(item["id"]),"invalid_effect"), "unoffered effect cannot be claimed")
	_check(rewards.claim_effect(key,str(item["id"]),options[0]), "offered effect applies")
	_check(not rewards.claim_effect(key,str(item["id"]),options[0]), "effect claim idempotent")
	var money: Dictionary = _kind(initial,"currency")[0]
	var amount: int = int(money["amount"])
	_check(rewards.claim_item(key,str(money["id"])), "currency can be claimed")
	_check(state.originium_ingots == amount and not rewards.claim_item(key,str(money["id"])), "currency credited exactly once")
	var after_claim: Array[Dictionary] = rewards.items(key)
	state.restore_room_checkpoint()
	_check(state.originium_ingots == amount and rewards.items(key) == after_claim, "retry retains received rewards and settlement")
	_check(not rewards.claim_item(key,str(money["id"])), "retry cannot farm claimed currency")
	rewards.abandon(key)
	for remaining: Dictionary in rewards.items(key):
		_check(bool(remaining["claimed"]) or bool(remaining["abandoned"]), "leaving discards every pending item")
	_check(not rewards.claim_effect(key,str(_kind(initial,"effect")[1]["id"]),"chapter4_fallback_w"), "abandoned effect cannot be claimed")
	state.restore_room_checkpoint()
	_check(rewards.items(key).all(func(entry: Dictionary) -> bool: return bool(entry["claimed"]) or bool(entry["abandoned"])), "retry does not resurrect abandoned drops")
	state.reset_run()
	_check(state.originium_ingots == 0 and state.collectibles.is_empty() and state.chapter4_loot.is_empty() and state.chapter4_fallback_counts.is_empty(), "new run clears all reward ownership")

## Default effects are role-local, stack and survive retry; kettle has no combat effect.
func _fallback_and_collectibles() -> void:
	for role: String in ["w","kingslayer","skull"]:
		state.reset_run()
		state.kingslayer_unlocked = true
		state.skullshatterer_unlocked = true
		for full_role: String in ["w","kingslayer","skull"]:
			for series_key: Variant in EffectCatalog.series_ids_for(full_role):
				var series: String = str(series_key)
				for level: int in range(1,EffectCatalog.max_level(series)+1):
					state.grant_effect(EffectCatalog.effect_id(full_role,series,level))
		state.capture_room_checkpoint(3.0,0.0)
		var other: String = "w" if role != "w" else "kingslayer"
		var other_speed: float = state.get_speed_bonus(other)
		var other_fire: float = state.get_fire_bonus(other)
		var speed_before: float = state.get_speed_bonus(role)
		var fire_before: float = state.get_fire_bonus(role)
		for index: int in range(2):
			var found: bool = false
			for seed_value: int in range(64):
				var key: String = "fallback:%d:%d" % [index,seed_value]
				rewards.ensure_loot(key,"normal",0,4,seed_value)
				var item: Dictionary = _kind(rewards.items(key),"effect")[0]
				var offered: Array[String] = rewards.effect_options(key,str(item["id"]))
				_check(offered.size() == 1 and offered[0].begins_with("chapter4_fallback_"), "exhausted legal pool generates single default")
				if offered[0] == "chapter4_fallback_"+role:
					_check(rewards.claim_effect(key,str(item["id"]),offered[0]), "offered default effect claim allowed")
					found = true
					break
			_check(found,"seed coverage offers default for each role")
		_check(is_equal_approx(state.get_speed_bonus(role)-speed_before,0.002) and is_equal_approx(state.get_fire_bonus(role)-fire_before,0.002), "default adds two role-local 0.1 percent increments")
		_check(state.get_speed_bonus(other) == other_speed and state.get_fire_bonus(other) == other_fire, "other role receives no default increments")
		state.restore_room_checkpoint()
		_check(is_equal_approx(state.get_speed_bonus(role)-speed_before,0.002), "default counts survive retry")
	state.reset_run()
	## 奖励房按第四层目录抽取（含 C044/C045/C051 等第四层限定），夹具也必须按第四层拥有全部候选。
	for entry: Dictionary in CollectibleCatalog.reward_rows("general", 4):
		state.collectibles[str(entry["collectible_id"])] = 1
	for index: int in range(3):
		var key: String = "kettle:%d" % index
		rewards.ensure_loot(key,"reward",0,0,index)
		var items: Array[Dictionary] = rewards.items(key)
		_check(items.size() == 1 and str(items[0]["collectible_id"]) == "hot_water_kettle", "reward room grants repeatable kettle")
		_check(rewards.claim_item(key,str(items[0]["id"])), "kettle collectible claim succeeds")
	_check(int(state.collectibles.get("hot_water_kettle",0)) == 3 and is_equal_approx(state.get_speed_bonus("w"),0.1) and state.get_fire_bonus("w") == 0.0, "three fallback kettles do not add combat effects")

## Instantiate real scene, allow title to finish, freeze combat and inspect modal workflow.
func _scene(id: String) -> Node2D:
	state.reset_run()
	var scene_path: String = "res://scene/chapter4/chapter4_%s.tscn" % id
	var room: Node2D = (load(scene_path) as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	for frame: int in range(360):
		await process_frame
		await physics_frame
		if frame > 8 and not bool(room.get_node("MainlineSquad").get("cinematic")):
			break
	room.process_mode = Node.PROCESS_MODE_DISABLED
	return room

## Wait for the real visible loot modal after presentation, bounded by wall-clock time.
func _wait_for_loot(room: Node, timeout_ms: int = 6000) -> bool:
	var deadline_ms: int = Time.get_ticks_msec() + timeout_ms
	while is_instance_valid(room) and room.is_inside_tree() and Time.get_ticks_msec() < deadline_ms:
		var ui: Node = room.get("loot_ui")
		if ui != null and not bool(ui.get("presentation_busy")) and str(ui.get("phase")) == "list" and paused:
			var panel: Control = ui.get("_panel") as Control
			if panel != null and panel.is_visible_in_tree():
				return true
		await process_frame
	return false

## Real UI checks pool return, claim refresh, pause ownership and exit abandonment.
func _ui() -> void:
	var room: Node2D = await _scene("normal_1")
	var battle: Node = room.get_node("WaveSpawner")
	var doors: Array = battle.call("active_blue_doors")
	doors[0].set("captured",true)
	room.call("_on_room_completed","clear")
	var presenting: Node = room.get("loot_ui")
	_check(bool(presenting.get("presentation_busy")), "clear gates loot while completion presentation is pending")
	presenting.call("show_loot")
	_check(str(presenting.get("phase")) == "closed" and not paused, "presentation prevents an early loot modal")
	var list_ready: bool = await _wait_for_loot(room)
	_check(list_ready, "clear presentation releases a visible paused loot list within six real seconds")
	if not list_ready:
		room.queue_free()
		await process_frame
		return
	var key: String = str(room.get("loot_key"))
	var saved: Dictionary = state.chapter4_loot[key].duplicate(true)
	_check(int(saved["captured"]) == 1 and int(saved["total"]) == 4, "real clear snapshot counts blue groups")
	doors[0].set("captured",false)
	room.call("_on_room_completed","clear")
	_check(state.chapter4_loot[key] == saved, "duplicate real completion cannot replace capture snapshot")
	var ui: Node = room.get("loot_ui")
	_check(ui != null and str(ui.get("phase")) == "list" and paused, "clear automatically opens paused loot list")
	_check(bool(room.get("room_cleared")) and bool(room.get("exits")[0].get("gate_active")), "exit active while rewards offered")
	_check(ui.get("_panel") is PanelContainer and ui.get("_box") is VBoxContainer, "real loot panel uses container layout")
	var effect: Dictionary = _kind(rewards.items(key),"effect")[0]
	ui.call("open_effect",str(effect["id"]))
	var options: Array[String] = rewards.effect_options(key,str(effect["id"]))
	_check(str(ui.get("phase")) == "effect" and paused, "effect selection is second modal phase")
	ui.call("back_to_loot")
	_check(str(ui.get("phase")) == "list" and rewards.effect_options(key,str(effect["id"])) == options, "return retains pool and does not claim")
	ui.call("open_effect",str(effect["id"]))
	ui.call("choose_effect",options[0])
	_check(str(ui.get("phase")) == "list" and bool(_kind(rewards.items(key),"effect")[0]["claimed"]), "effect choice applies and returns to loot")
	var money: Dictionary = _kind(rewards.items(key),"currency")[0]
	ui.call("claim_item",str(money["id"]))
	_check(state.originium_ingots == int(money["amount"]), "UI currency claim updates run balance")
	ui.call("close_loot")
	_check(not paused and str(ui.get("phase")) == "closed", "closing modal resumes game")
	var pending: Dictionary = _kind(rewards.items(key),"effect")[1]
	_check(not bool(pending["abandoned"]), "closing UI leaves pending rewards intact")
	var party: Node = room.get_node("MainlineSquad")
	party.set("cinematic",false)
	var body: Node2D = party.get("members")[int(party.get("controlled_index"))] as Node2D
	var gate: Area2D = room.get("exits")[0] as Area2D
	gate.process_mode = Node.PROCESS_MODE_ALWAYS
	body.process_mode = Node.PROCESS_MODE_ALWAYS
	body.set_physics_process(false)
	body.global_position = gate.global_position + Vector2(0,-70)
	await physics_frame
	await physics_frame
	body.global_position = gate.global_position
	for frame: int in range(8):
		await process_frame
		await physics_frame
	_check(rewards.items(key).all(func(entry: Dictionary) -> bool: return bool(entry["claimed"]) or bool(entry["abandoned"])), "real physical exit abandons pending drops")
	if current_scene != null:
		if current_scene.get("loot_ui") != null:
			current_scene.get("loot_ui").call("close_loot")
		current_scene.queue_free()
	await process_frame
	room = await _scene("reward_1")
	var chest: Node2D = room.get_node_or_null("RewardChest") as Node2D
	_check(chest != null and not bool(chest.get("is_open")) and not state.chapter4_loot.has(str(room.get("loot_key"))), "reward room waits behind a closed central chest")
	if chest != null:
		var opener: Node2D = room.get_node("MainlineSquad").get("members")[int(room.get_node("MainlineSquad").get("controlled_index"))] as Node2D
		var open_deadline: int = Time.get_ticks_msec() + 6000
		while Time.get_ticks_msec() < open_deadline:
			opener.global_position = chest.global_position + Vector2(0,14)
			if bool(chest.call("try_open")):
				break
			await process_frame
		_check(bool(chest.get("is_open")), "controlled member opens the reward chest")
	list_ready = await _wait_for_loot(room)
	_check(list_ready, "reward-room chest releases a visible paused loot list within six real seconds")
	if not list_ready:
		room.queue_free()
		await process_frame
		return
	ui = room.get("loot_ui")
	key = str(room.get("loot_key"))
	_check(bool(room.get("room_cleared")) and paused and str(ui.get("phase")) == "list", "reward room displays collectible after title")
	ui.call("claim_item",str(rewards.items(key)[0]["id"]))
	_check(state.collectibles.size() == 1, "real reward UI grants one formal unique collectible")
	ui.call("close_loot")
	room.queue_free()
	await process_frame

## Execute isolated logic and real scene suites, then release audio before quit.
func _run() -> void:
	Engine.time_scale = 8.0
	state = root.get_node("GameState")
	rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	state.reset_run()
	_matrix()
	await _pool_legality()
	await _lv4_awards()
	_hidden_rewards()
	_persistence()
	_fallback_and_collectibles()
	_future_collectibles()
	_floor5()
	await _ui()
	for player: Node in root.get_node("AudioManager").get_children():
		if player is AudioStreamPlayer:
			(player as AudioStreamPlayer).stop()
			(player as AudioStreamPlayer).stream = null
	await create_timer(0.2,true,false,true).timeout
	print("CHAPTER4_REWARDS_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)

## Draw and grant actual pools against evolving Build instead of checking only metadata.
func _pool_legality() -> void:
	for tier: String in ["normal","hard","extreme"]:
		for seed_value: int in range(12):
			state.reset_run()
			state.kingslayer_unlocked = true
			state.skullshatterer_unlocked = true
			var key: String = "legal:"+tier+":"+str(seed_value)
			rewards.ensure_loot(key,tier,4,4,seed_value)
			var effects: Array[Dictionary] = _kind(rewards.items(key),"effect")
			_check(not rewards.effect_available(key,str(effects[1]["id"])) and rewards.effect_options(key,str(effects[1]["id"])).is_empty(), "second pool cannot open before first claim")
			for item: Dictionary in effects:
				var offered: Array[String] = rewards.effect_options(key,str(item["id"]))
				_check(not offered.is_empty() and offered.size() <= int(item["size"]), "legal pool offers actual available count")
				for id: String in offered:
					if id.begins_with("chapter4_fallback_"):
						continue
					var row: Dictionary = EffectCatalog.effect_row(id)
					_check(int(row["level"]) > state.get_effect_level(str(row["character"]),str(row["series_id"])) and (int(row["level"]) <= int(row.get("max_direct_drop_level",1)) or int(row["level"]) == state.get_effect_level(str(row["character"]),str(row["series_id"]))+1), "generated effect meets current upgrade prerequisites")
				_check(rewards.claim_effect(key,str(item["id"]),offered[0]), "pool choice advances actual Build")
			await process_frame

## Temporary in-memory configuration exercises future nonrepeatable ownership and pool exhaustion.
func _future_collectibles() -> void:
	state.reset_run()
	var cfg: Dictionary = CollectibleCatalog.config()
	var original: Array = cfg["collectibles"].duplicate(true)
	cfg["collectibles"] = [{"collectible_id":"test_unique","unique":true,"enabled":true,"weight":1.0}]
	rewards.ensure_loot("unique_a","reward",0,0,1)
	rewards.ensure_loot("unique_b","reward",0,0,2)
	_check(str(rewards.items("unique_a")[0]["collectible_id"]) == "test_unique", "unowned future collectible drawn")
	_check(rewards.claim_item("unique_a",str(rewards.items("unique_a")[0]["id"])), "future collectible claim succeeds")
	_check(rewards.claim_item("unique_b",str(rewards.items("unique_b")[0]["id"])), "already generated duplicate falls back at claim")
	rewards.ensure_loot("unique_c","reward",0,0,3)
	_check(str(rewards.items("unique_c")[0]["collectible_id"]) == "hot_water_kettle", "exhausted nonrepeatable pool falls back to kettle")
	rewards.claim_item("unique_c",str(rewards.items("unique_c")[0]["id"]))
	_check(int(state.collectibles.get("test_unique",0)) == 1 and int(state.collectibles.get("hot_water_kettle",0)) == 2, "future collectible never repeats while kettle remains available")
	cfg["collectibles"] = original

## 第五层搜刮：普通／难多一次四选一、高难多一件藏品，全部效果池开放Lv4，后段换用独立稀有度表，币与第四层相同。
func _floor5() -> void:
	state.reset_run()
	var floor5: Dictionary = rewards.config()["floor5"]
	for tier: String in ["normal", "hard", "extreme"]:
		for seed_value: int in range(20):
			var key: String = "floor5:%s:%d" % [tier, seed_value]
			var reference_key: String = "floor5_ref:%s:%d" % [tier, seed_value]
			rewards.ensure_loot(reference_key, tier, 0, 4, seed_value)
			rewards.ensure_loot(key, tier, 0, 4, seed_value, 5, 7)
			var effects: Array[Dictionary] = _kind(rewards.items(key), "effect")
			var reference: Array[Dictionary] = _kind(rewards.items(reference_key), "effect")
			var extra: int = 1 if tier in ["normal", "hard"] else 0
			_check(effects.size() == reference.size() + extra, "fifth floor adds one effect pool only on normal and hard: " + tier)
			for index: int in range(reference.size()):
				_check(int(effects[index]["size"]) == int(reference[index]["size"]), "fifth floor keeps the base pool sizes: " + tier)
			if extra > 0:
				_check(int(effects.back()["size"]) == 4 and str(effects.back()["pool_type"]) == "build", "extra fifth-floor pool is a four-choice build pool")
			for item: Dictionary in effects:
				_check(bool(item["lv4_enabled"]), "fifth floor opens Lv4 in every pool: " + tier)
			var collectibles: int = _kind(_without_crisis(rewards.items(key)), "collectible").size() - _kind(_without_crisis(rewards.items(reference_key)), "collectible").size()
			_check(collectibles == (1 if tier == "extreme" else 0), "extreme alone gains one collectible: " + tier)
			_check(int(_kind(rewards.items(key), "currency")[0]["amount"]) == int(_kind(rewards.items(reference_key), "currency")[0]["amount"]), "fifth floor keeps fourth-floor ingots: " + tier)
	rewards.ensure_loot("floor5:boss", "boss", 0, 7, 1, 5, 11)
	_check(rewards.items("floor5:boss").is_empty(), "doctor finale still grants no ordinary loot")
	rewards.ensure_loot("floor5:reward", "reward", 0, 0, 3, 5, 6)
	_check(rewards.items("floor5:reward").size() == 1 and str(rewards.items("floor5:reward")[0]["kind"]) == "collectible", "fifth-floor reward room keeps one collectible")
	_check(rewards.effect_rarity_override(5, int(floor5["late_depth"]) - 1).is_empty() and rewards.effect_rarity_override(4, 9).is_empty(), "early fifth floor and fourth floor keep the base table")
	_check(rewards.effect_rarity_override(5, int(floor5["late_depth"])) == floor5["late_effect_rarity_rates"], "late fifth floor switches to its own table")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261101
	var available: Array[int] = [1, 2, 3, 4]
	var late: Dictionary = floor5["late_effect_rarity_rates"]
	var counts: Array[int] = [0, 0, 0, 0, 0]
	for index: int in range(10000):
		counts[EffectPoolEngine._roll_rarity("final", 0, false, true, rng, available, 5, late)] += 1
	for rarity: int in range(1, 5):
		_check(absi(counts[rarity] - int(late[str(rarity)]) * 100) < 200, "late fifth-floor rarity sample matches its table")
	var early: Array[int] = [0, 0, 0, 0, 0]
	for index: int in range(10000):
		early[EffectPoolEngine._roll_rarity("final", 0, false, true, rng, available, 5)] += 1
	_check(absi(early[3] - int(rewards.config()["effect_rarity_rates"]["3"]) * 100) < 200, "early fifth floor reuses the fourth-floor table")

## 危机等级额外藏品单独结算，这里只比较基础清单。
func _without_crisis(items: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	result.assign(items.filter(func(entry: Dictionary) -> bool: return str(entry.get("source", "")) != "crisis"))
	return result

## Own all lower rarities while preserving each Lv4 upgrade's real prerequisites.
func _lv4_build() -> void:
	state.reset_run()
	state.kingslayer_unlocked = true
	state.skullshatterer_unlocked = true
	for role: String in ["w","kingslayer","skull"]:
		for series_key: Variant in EffectCatalog.series_ids_for(role):
			var series: String = str(series_key)
			var maximum: int = EffectCatalog.max_level(series)
			var owned: int = maximum-1 if EffectCatalog.rarity(series,maximum) == 4 else maximum
			for level: int in range(1,owned+1):
				state.grant_effect(EffectCatalog.effect_id(role,series,level))
	_check(state.get_effect_level("w","w_surprise") == 3, "real Surprise I through III prerequisites prepared for IV")

## Positive Lv4 delivery plus negative ordinary four/five pools use the same eligible Build.
func _lv4_awards() -> void:
	var seen: Dictionary = {}
	for tier: String in ["normal","hard","extreme"]:
		for seed_value: int in range(64):
			_lv4_build()
			var key: String = "lv4:"+tier+":"+str(seed_value)
			rewards.ensure_loot(key,tier,4,4,seed_value)
			for item: Dictionary in _kind(rewards.items(key),"effect"):
				var label: String = tier+(":special" if bool(item["special"]) else ":base"+str(item["size"]))
				var allowed: bool = bool(item["special"]) or (tier == "extreme" and int(item["size"]) == 5)
				var options: Array[String] = rewards.effect_options(key,str(item["id"]))
				_check(not options.is_empty(), "Lv4 prerequisite fixture never stalls selection")
				var chosen: String = options[0]
				var offered_lv4: bool = false
				for id: String in options:
					if id.begins_with("chapter4_fallback_"):
						continue
					var row: Dictionary = EffectCatalog.effect_row(id)
					if int(row["rarity"]) == 4:
						offered_lv4 = true
						chosen = id
				## Lv4资格奖励必出稀有度4；第四层普通池也可按权重出现，不再断言为零。
				_check(offered_lv4 or not allowed, "eligible Build draws Lv4 for permitted reward: "+label)
				_check(rewards.claim_effect(key,str(item["id"]),chosen), "actual permitted Lv4 or ordinary fallback claim succeeds")
				if allowed and offered_lv4:
					var chosen_row: Dictionary = EffectCatalog.effect_row(chosen)
					_check(state.get_effect_level(str(chosen_row["character"]),str(chosen_row["series_id"])) == int(chosen_row["level"]), "chosen Lv4 applies to real role Build")
				seen[label] = true
			if tier == "normal" and seen.has("normal:special") and seen.has("normal:base3") and seen.has("normal:base4"):
				break
			if tier == "hard" and seen.has("hard:special") and seen.has("hard:base4") and seen.has("hard:base5"):
				break
			if tier == "extreme" and seen.has("extreme:special") and seen.has("extreme:base3") and seen.has("extreme:base4") and seen.has("extreme:base5"):
				break
			await process_frame
	for label: String in ["normal:base3","normal:base4","normal:special","hard:base4","hard:base5","hard:special","extreme:base3","extreme:base4","extreme:base5","extreme:special"]:
		_check(seen.has(label), "bounded seed matrix covered "+label)

## Hidden Boss has an independent four-item package, with legal rarity-four guarantees.
func _hidden_rewards() -> void:
	var hidden_rules: Dictionary = rewards.config()["tiers"]["hidden"]
	var strong_ids: Array = hidden_rules["strong_collectible_ids"]
	_check(int(hidden_rules["base_ingots"]) == 40 and not strong_ids.is_empty(), "hidden test currency and strong pool are configurable")
	for seed_value: int in range(32):
		state.reset_run()
		state.kingslayer_unlocked = true
		state.skullshatterer_unlocked = true
		for level: int in range(1,4):
			state.grant_effect(EffectCatalog.effect_id("w","w_surprise",level))
		var eligible: Array = EffectPoolEngine.candidate_weights({"stage":"final","pool_type":"high_build","role_effects":state.effect_table(),"unlocked":state.unlocked_roles(),"lv4_enabled":true})
		_check(eligible.any(func(row: Dictionary) -> bool: return int(row["rarity"]) == 4), "hidden mixed Build fixture contains a genuinely eligible rarity-four candidate")
		state.capture_room_checkpoint(3.0,0.0)
		var key: String = "hidden:%d" % seed_value
		rewards.ensure_loot(key,"hidden",4,4,seed_value)
		var loot: Array[Dictionary] = rewards.items(key)
		_check(loot.filter(func(entry: Dictionary) -> bool: return str(entry.get("source", "")) != "crisis").size() == 4, "hidden full capture never adds regular point or special reward")
		if loot.size() != 4:
			continue
		_check(str(loot[0]["kind"]) == "collectible" and str(loot[1]["kind"]) == "effect" and str(loot[2]["kind"]) == "effect" and str(loot[3]["kind"]) == "currency", "hidden package order is strong collectible, five, four, money")
		_check(strong_ids.has(str(loot[0]["collectible_id"])), "hidden collectible belongs to configurable strong pool")
		_check(int(loot[1]["size"]) == 5 and bool(loot[1]["lv4_enabled"]) and int(loot[1].get("guaranteed_rarity",0)) == 4, "hidden first effect advertises guaranteed rarity-four five-option pool")
		_check(int(loot[2]["size"]) == 4 and not bool(loot[2]["lv4_enabled"]), "hidden second effect is ordinary four-option pool")
		_check(int(loot[3]["amount"]) == 40, "hidden money excludes occupation currency")
		var unique_items: Dictionary = {}
		for item: Dictionary in loot:
			_check(not unique_items.has(str(item["id"])), "hidden item IDs are unique")
			unique_items[str(item["id"])] = true
		var counters_before: Dictionary = state.effect_pool_state.duplicate(true)
		_check(not rewards.effect_available(key,str(loot[2]["id"])) and rewards.effect_options(key,str(loot[2]["id"])).is_empty(), "hidden second pool cannot draw before first choice")
		_check(state.effect_pool_state == counters_before, "locked hidden second pool leaves dynamic weights untouched")
		var first: Array[String] = rewards.effect_options(key,str(loot[1]["id"]))
		var counters_after: Dictionary = state.effect_pool_state.duplicate(true)
		_check(first.size() == 5, "hidden eligible mixed Build supplies five real choices")
		_check(rewards.effect_options(key,str(loot[1]["id"])) == first and state.effect_pool_state == counters_after, "hidden reopened first pool keeps options and dynamic counters")
		var has_four: bool = false
		var option_ids: Dictionary = {}
		for id: String in first:
			_check(not option_ids.has(id), "hidden guaranteed first pool has no duplicates")
			option_ids[id] = true
			var row: Dictionary = EffectCatalog.effect_row(id)
			_check(not row.is_empty(), "hidden guarantee offers actual effect IDs")
			if row.is_empty():
				continue
			var level: int = int(row["level"])
			var current: int = state.get_effect_level(str(row["character"]),str(row["series_id"]))
			_check(level > current and (level <= int(row.get("max_direct_drop_level",1)) or level == current+1), "hidden forced candidate preserves upgrade prerequisites")
			has_four = has_four or int(row["rarity"]) == 4
		_check(has_four, "hidden mixed lower-rarity Build always contains a legal rarity-four candidate")
		_check(rewards.items(key)[2].get("options",[]).is_empty(), "opening hidden first does not eagerly generate second pool")
		if first.is_empty():
			continue
		_check(rewards.claim_effect(key,str(loot[1]["id"]),first[0]), "hidden first choice applies")
		var second: Array[String] = rewards.effect_options(key,str(loot[2]["id"]))
		_check(second.size() == 4, "hidden second pool supplies four real choices after Build update")
		var second_ids: Dictionary = {}
		for id: String in second:
			_check(not second_ids.has(id) and int(EffectCatalog.effect_row(id).get("rarity",0)) < 4, "hidden ordinary second pool stays unique and excludes rarity-four")
			second_ids[id] = true
		_check(rewards.claim_item(key,str(loot[0]["id"])), "hidden strong collectible can be claimed")
		_check(not rewards.claim_item(key,str(loot[0]["id"])), "hidden strong collectible claim is idempotent")
		_check(rewards.claim_item(key,str(loot[3]["id"])) and state.originium_ingots == 40, "hidden money is credited once")
		var persisted: Array[Dictionary] = rewards.items(key)
		state.restore_room_checkpoint()
		rewards.ensure_loot(key,"normal",0,0,seed_value+1000)
		_check(rewards.items(key) == persisted and state.originium_ingots == 40, "hidden retry retains cache and claims instead of replacing package")
		_check(not rewards.claim_item(key,str(loot[3]["id"])), "hidden retry cannot farm currency")
	state.reset_run()
	## 妙妙枪与疾走III是W可直出的稀有度4；先持有它们，夹具才没有合法稀有度4。
	for effect_id: String in ["w_wacky_gun_1", "w_sprint_1", "w_sprint_2", "w_sprint_3"]:
		state.grant_effect(effect_id)
	rewards.ensure_loot("hidden_no_lv4","hidden",0,0,77)
	var no_four_loot: Array[Dictionary] = rewards.items("hidden_no_lv4")
	var downgraded: Array[String] = rewards.effect_options("hidden_no_lv4",str(no_four_loot[1]["id"]))
	_check(not downgraded.is_empty(), "hidden without legal rarity-four silently supplies ordinary valid options")
	for id: String in downgraded:
		var row: Dictionary = EffectCatalog.effect_row(id)
		_check(int(row.get("rarity",0)) < 4 and str(row.get("character","")) == "w", "hidden degradation never unlocks rarity-four prerequisites or locked roles")
		_check(int(row.get("level",0)) <= int(row.get("max_direct_drop_level",1)), "hidden degraded options obey fresh Build prerequisites")
	_check(not no_four_loot[1].has("warning") and not no_four_loot[1].has("degradation_hint"), "hidden silent degradation adds no UI warning fields")
	state.reset_run()
	for id: Variant in strong_ids:
		state.collectibles[str(id)] = 1
	rewards.ensure_loot("hidden_strong_exhausted","hidden",0,0,42)
	var ordinary: String = str(rewards.items("hidden_strong_exhausted")[0]["collectible_id"])
	_check(ordinary != "hot_water_kettle" and not strong_ids.has(ordinary) and not CollectibleCatalog.has_owned(ordinary), "exhausted strong pool falls back to unowned ordinary collectible")
	for row: Dictionary in CollectibleCatalog.reward_rows("general", 4):
		state.collectibles[str(row["collectible_id"])] = 1
	rewards.ensure_loot("hidden_all_exhausted","hidden",0,0,43)
	_check(str(rewards.items("hidden_all_exhausted")[0]["collectible_id"]) == "hot_water_kettle", "fully exhausted hidden collectible pool falls back to repeatable kettle")
	state.reset_run()
