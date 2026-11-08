## ===== Phase-one collectible effects and real actor lifecycle regression =====
extends "res://_tools/tests/support/test_harness.gd"
var state: Node = null ## Autoload initialized before dynamic reward script loading.
var rewards: Script = null ## Avoid autoload references at script precompile time.

## Defer tests until autoloads exist.
func _initialize() -> void:
	_run.call_deferred()

## Collect failures without skipping independent cases.
## Set selected ownership directly to isolate one production effect.
func _own(ids: Array[String]) -> void:
	state.collectibles.clear()
	for id: String in ids:
		state.collectibles[id] = 1

## Validate each of 45 definitions, loading the actual icon resources and phase boundaries.
func _catalog() -> void:
	var enabled: int = 0
	var official: int = 0
	var seen: Dictionary = {}
	var icons: Dictionary = {}
	for row: Dictionary in CollectibleCatalog.config()["collectibles"]:
		var id: String = str(row["collectible_id"])
		_check(not seen.has(id), "catalog identity unique")
		seen[id] = true
		_check(not str(row["display_name"]).is_empty() and not str(row["description"]).is_empty(), "name and description authored")
		_check(load(str(row["icon_path"])) is Texture2D, "actual icon loads: "+id)
		if bool(row["enabled"]):
			_check(not icons.has(str(row["icon_path"])), "enabled collectible icon is its own: "+id)
			icons[str(row["icon_path"])] = id
		if id.begins_with("C"):
			official += 1
			enabled += 1 if bool(row["enabled"]) else 0
			_check(bool(row["unique"]), "official collectibles unique")
	_check(official > 0 and enabled > 0 and enabled <= official, "catalog contains enabled unique definitions without a historical count")
	_check(not bool(CollectibleCatalog.row("C019")["enabled"]), "C019 deferred")
	var pickup_icons: Dictionary = {}
	for file: String in DirAccess.get_files_at("res://resources/pickups"):
		if file.ends_with(".tres"):
			var pickup: Resource = load("res://resources/pickups/" + file)
			var texture: Texture2D = pickup.get("icon_texture") as Texture2D
			_check(texture != null and not pickup_icons.has(texture.resource_path), "pickup icon is its own: "+file)
			pickup_icons[texture.resource_path] = file
	_own(["C013","C016","C017","C019"])
	_check(state.get_damage_bonus("w") == 0.0 and CollectibleCatalog.clear_heal("normal") == 0.0 and CollectibleCatalog.drop_chance(0.1) == 0.1 and not CollectibleCatalog.has_owned("C019"), "disabled definitions do not activate even if force-owned")
	_check(not state.grant_effect("w_guardian") and not state.grant_effect("ks_guardian") and not state.grant_effect("sk_guardian"), "all three obsolete guardian effects removed")

## Sequential real reward claims exhaust the unique pool then repeat only fallback kettle.
func _pool() -> void:
	_own([])
	var claimed: Dictionary = {}
	var available: int = CollectibleCatalog.reward_rows("general", 4).size()
	_check(available > 0, "general pool has candidates before ownership")
	for index: int in range(available + 2):
		var key: String = "collection_pool:%d" % index
		rewards.ensure_loot(key,"reward",0,0,index)
		var item: Dictionary = rewards.items(key)[0]
		var id: String = str(item["collectible_id"])
		if index < available:
			_check(id.begins_with("C") and bool(CollectibleCatalog.row(id)["enabled"]) and not claimed.has(id), "unique enabled formal item drawn")
			_check(str(CollectibleCatalog.row(id).get("acquisition_pool", "general")) == "general", "reward room excludes shop and boss exclusives")
		else:
			_check(id == "hot_water_kettle", "exhausted pool falls back to kettle")
		claimed[id] = true
		_check(rewards.claim_item(key,str(item["id"])), "real collectible claim succeeds")
		_check(not rewards.claim_item(key,str(item["id"])), "claim cannot repeat")
	_check(int(state.collectibles.get("hot_water_kettle",0)) == 2 and CollectibleCatalog.reward_rows("general",4).is_empty(), "only kettle repeats after all current fourth-layer general items owned")

## Frozen real authored scene supplies all three roles and the actual loot UI.
func _room(id: String) -> Node2D:
	var path: String = "res://scene/chapter4/chapter4_%s.tscn" % id
	var room: Node2D = (load(path) as PackedScene).instantiate() as Node2D
	root.add_child(room)
	current_scene = room
	for frame: int in range(8):
		await process_frame
	var squad: Node = room.get_node("MainlineSquad")
	squad.set("cinematic",false)
	room.get_node("UI").set("level_intro_playing",false)
	room.process_mode = Node.PROCESS_MODE_DISABLED
	return room

## Destroy scene and release pause ownership between fixtures.
func _release(room: Node) -> void:
	room.get("loot_ui").call("close_loot")
	room.queue_free()
	await process_frame

## Real roles expose max HP, shields, damage, movement and skill recharge independently.
func _actors() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	var squad: Node = room.get_node("MainlineSquad")
	var members: Array = squad.get("members")
	_check(members.size() == 3, "three real role actors ready")
	var damage: Array[float] = []
	var hp: Array[float] = []
	var fire: Array[float] = []
	for actor: Node in members:
		damage.append(float(actor.call("get_attack_damage")) if actor.has_method("get_attack_damage") else 1.0)
		hp.append(float(actor.call("get_max_health")))
		fire.append(float(actor.call("_get_effective_fire_interval")))
		actor.set("current_hp",1.0)
	_own(["C008","C009","C010","C011"])
	for index: int in range(members.size()):
		var actor: Node = members[index]
		var role: String = str(actor.call("effect_role"))
		_check(state.get_max_shield_cells(role) == 4, "C008 increases real role shield limit")
		_check(actor.call("get_max_health") == hp[index]+1 and actor.get("current_hp") == 1.0, "C011 changes cap without free healing")
		_check(is_equal_approx(state.get_damage_bonus(role),0.5), "C009 adds shared attack")
		if actor.has_method("get_attack_damage"):
			_check(is_equal_approx(float(actor.call("get_attack_damage"))-damage[index],0.25 if role == "skull" else 0.5), "C009 actual role attack follows existing Skull damage multiplier")
		_check(is_equal_approx(state.get_speed_bonus(role),0.1), "C010 adds shared movement")
	squad.call("_update_hud")
	for index: int in range(members.size()):
		_check(squad.get("_heart_rows")[index].size() == int(members[index].call("get_max_health")), "C011 actual HUD adds heart to live capacity")
		_check(squad.get("_shield_rows")[index].size() >= state.get_max_shield_cells(str(members[index].call("effect_role"))), "C008 actual HUD contains live shield capacity")
	state.shield_capacity_upgrade = true
	squad.call("_update_hud")
	_check(squad.get("_shield_rows")[0].size() == 5, "legacy shield upgrade plus C008 displays five cells")
	state.shield_capacity_upgrade = false
	_own(["C002"])
	for index: int in range(members.size()):
		squad.call("_select_member",index)
		var selected: String = str(members[index].call("effect_role"))
		_check(str(state.squad_controlled_role) == selected, "actual control switch updates C002 identity")
		var typed: Array[Node2D] = []
		for actor: Node in members:
			typed.append(actor as Node2D)
		state.capture_squad_checkpoint(typed, str(state.squad_controlled_role))
		_check(str(state.squad_controlled_role) == selected, "saving the party keeps the normalised controlled role (Skull is not reset to W)")
		for actor: Node in members:
			_check(is_equal_approx(state.get_damage_bonus(str(actor.call("effect_role"))),0.5 if actor == members[index] else 0.0), "C002 moves attack bonus only to actual selected actor")
	_own([])
	var w: Node = members[0]
	var ks: Node = members[1]
	var skull: Node = members[2]
	var bomb: float = w.call("_bomb_recharge_duration")
	var dodge: float = ks.call("get_dodge_recharge_duration")
	_own(["C012"])
	_check(is_equal_approx(w.call("_bomb_recharge_duration"),bomb*0.9) and is_equal_approx(ks.call("get_dodge_recharge_duration"),dodge*0.9), "C012 modifies real W and Kingslayer skills")
	skull.set("grenade_charges",0)
	skull.set("grenade_recharge",0.0)
	skull.call("_update_grenade_recharge",4.04)
	_check(int(skull.get("grenade_charges")) == 0, "C012 actual Skull recharge is incomplete before 4.05 seconds")
	skull.call("_update_grenade_recharge",0.01)
	_check(int(skull.get("grenade_charges")) == 1, "C012 actual Skull recharge completes at 4.05 seconds")
	var collection_panel: Node = root.get_node("CharacterPanel")
	_check(is_equal_approx(float(collection_panel.call("_recharge_seconds","skull")),4.05), "C012 character panel shows actual Skull 4.05-second skill cooldown")
	for index: int in range(members.size()):
		_check(is_equal_approx(members[index].call("_get_effective_fire_interval"),fire[index]), "C012 does not alter normal attack interval")
	_own(["C005"])
	for actor: Node in members:
		actor.set("current_hp",2.0)
		actor.set("shield_cells",0.5)
		actor.set("dev_invincible",false)
		actor.set("is_invincible",false)
		actor.set("dodge_protection_left",0.0) if actor.get("dodge_protection_left") != null else null
		actor.call("take_damage",5.0)
		_check(actor.get("current_hp") == 2.0 and actor.get("shield_cells") == 0.0, "C005 half shield blocks five-damage overflow on real actor")
	w.set("is_invincible",false)
	w.call("take_damage",0.5)
	_check(w.get("current_hp") == 1.5, "C005 has no protection without shield")
	_own(["C006"])
	w.set("current_hp",1.0)
	_check(is_equal_approx(w.call("receive_healing",0.5,true),1.0) and w.get("current_hp") == 2.0, "C006 actual healing applies once")
	_check(w.call("receive_healing",0.0,true) == 0.0, "zero healing creates no bonus event")
	_own(["C005","C011"])
	collection_panel.call("_open")
	var body: Control = collection_panel.get("_panel") as Control
	var grid: GridContainer = collection_panel.get("_collectibles_grid") as GridContainer
	var labels: int = 0
	for child: Node in grid.get_children():
		if child is Button:
			labels += 1
			var button: Button = child as Button
			var id: String = str(button.get_meta("collectible_id", ""))
			_check(button.icon != null and button.text.is_empty() and id in ["C005", "C011"], "real B panel uses icon-only collectible entries")
			button.pressed.emit()
			var detail: RichTextLabel = body.get_node_or_null("RewardDetailLayer/RewardDetails/Body/Text") as RichTextLabel
			_check(detail != null and detail.get_parsed_text().contains(str(CollectibleCatalog.row(id)["display_name"])) and detail.get_parsed_text().contains(str(CollectibleCatalog.row(id)["description"])), "real collection detail shows authored name and effect")
	_check(labels == 2 and bool(collection_panel.call("is_open")), "real character panel displays two owned collectibles")
	collection_panel.call("_close")
	await _release(room)

## Spawn an actual elite actor; its normal death implementation drives monetary rewards.
func _elite(room: Node2D, faction: String = "enemy") -> Node:
	var actor: Node2D = load("res://resources/enemies/common/chapter4_actor.gd").new() as Node2D
	actor.call("configure",Chapter4UnitCatalog.actor_config("police_melee_elite"),faction,null,Vector2.ZERO)
	room.add_child(actor)
	return actor

## A replayed room grants an elite only once, while unowned deaths never consume ledger IDs.
func _elite_ledger() -> void:
	## 概率固定为必中，单独验证账本；失败判定另在末尾检查。
	var params: Dictionary = CollectibleCatalog.row("C014")["effect_parameters"] as Dictionary
	var saved_chance: float = float(params.get("elite_kill_chance", 1.0))
	params["elite_kill_chance"] = 1.0
	var each: int = roundi(float(params["elite_kill_ingots"]))
	state.reset_run()
	_own(["C014"])
	var birth: String = ""
	for attempt: int in range(2):
		var room: Node2D = await _room("normal_1")
		var support: Node = _elite(room,"support")
		var actor: Node = _elite(room)
		if attempt == 0:
			birth = str(actor.get("_collectible_birth_id"))
		else:
			_check(str(actor.get("_collectible_birth_id")) == birth, "new room replay assigns same elite birth identity")
		actor.call("_take_damage",1000.0)
		_check(int(state.originium_ingots) == each and state.collectible_elite_claims.size() == 1, "C014 death and replay ledger credit exactly once")
		actor.call("_grant_collectible_kill_reward")
		support.call("_die")
		_check(int(state.originium_ingots) == each, "duplicate and support deaths give no additional elite currency")
		state.restore_room_checkpoint()
		await _release(room)
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	_elite(room).call("_die")
	_check(state.collectible_elite_claims.is_empty(), "unowned C014 death does not consume birth claim")
	await _release(room)
	_own(["C014"])
	room = await _room("normal_1")
	_elite(room).call("_die")
	_check(int(state.originium_ingots) == each, "newly owned C014 can credit previously unowned death on retry")
	var removed: Node = _elite(room)
	removed.queue_free()
	await process_frame
	_check(int(state.originium_ingots) == each, "debug removal does not credit elite kill")
	state.jump_to_level(27)
	_check(state.collectible_elite_claims.size() == 1, "jump preserves elite reward ledger")
	await _release(room)
	state.reset_run()
	_check(state.collectible_elite_claims.is_empty(), "new run clears elite claims")
	_own(["C014"])
	for attempt: int in range(2):
		room = await _room("normal_1")
		var legacy: Node = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
		var config: Resource = legacy.get("config").duplicate(true)
		config.set("is_elite",true)
		legacy.set("config",config)
		room.add_child(legacy)
		legacy.call("_take_damage",1000.0)
		_check(int(state.originium_ingots) == each and state.collectible_elite_claims.size() == 1, "ordinary Enemy elite death uses same persistent retry ledger")
		await _release(room)
	state.reset_run()
	_own(["C014"])
	params["elite_kill_chance"] = 0.0
	room = await _room("normal_1")
	_elite(room).call("_die")
	_check(int(state.originium_ingots) == 0 and state.collectible_elite_claims.size() == 1, "C014 failed roll still consumes birth claim")
	params["elite_kill_chance"] = 1.0
	state.restore_room_checkpoint()
	await _release(room)
	room = await _room("normal_1")
	_elite(room).call("_die")
	_check(int(state.originium_ingots) == 0, "retry cannot reroll a failed C014 chance")
	await _release(room)
	params["elite_kill_chance"] = saved_chance

## Combine clear healing once, round only base money, and freeze lottery through retry.
func _settlement() -> void:
	state.reset_run()
	_own(["C001","C004","C006","C007","C015","C018","C020"])
	_check(CollectibleCatalog.base_ingots(20,"hard") == 20 and CollectibleCatalog.occupation_bonus(20,"hard") == 2 and CollectibleCatalog.occupation_bonus(9,"hard") == 0 and CollectibleCatalog.occupation_bonus(7,"extreme") == 1 and CollectibleCatalog.occupation_bonus(30,"normal") == 0, "C004 floors a separate bonus on base plus points")
	_check(CollectibleCatalog.clear_heal("normal") == 0.5 and CollectibleCatalog.clear_heal("hard") == 1.0 and state.collectible_heal_amount(1.0,false) == 1.5, "C001 C007 healing bases merge before single C006 bonus")
	var lottery: Dictionary = {}
	for seed_value: int in range(64):
		var key: String = "money:%d" % seed_value
		var loot: Dictionary = rewards.ensure_loot(key,"hard",2,4,seed_value)
		var rules: Dictionary = rewards.config()["tiers"]["hard"]
		var occupied: int = CollectibleCatalog.base_ingots(int(rules["base_ingots"]),"hard")+2*(int(rules["point_ingots"])+1)
		var expected: int = occupied+CollectibleCatalog.occupation_bonus(occupied,"hard")+int(loot["clear_bonus_ingots"])
		var money: Dictionary = {}
		for item: Dictionary in rewards.items(key):
			if item["kind"] == "currency" and not bool(item["special"]):
				money = item
		_check(int(money["amount"]) == expected, "C004 C018 C015 C020 exact settlement formula")
		_check(int(loot["clear_bonus_ingots"]) in [5,10], "C015 guaranteed five and C020 finite five lottery")
		lottery[int(loot["clear_bonus_ingots"])] = true
		_check(rewards.ensure_loot(key,"hard",0,4,seed_value+999) == loot, "lottery and capture snapshot never reroll")
	_check(lottery.has(5) and lottery.has(10), "bounded lottery coverage includes hit and miss")
	var room: Node2D = await _room("hard_1")
	for actor: Node in room.get_node("MainlineSquad").get("members"):
		actor.set("current_hp",0.5)
	room.call("_on_room_completed","clear")
	for frame: int in range(3):
		await process_frame
	for actor: Node in room.get_node("MainlineSquad").get("members"):
		_check(actor.get("current_hp") == 2.0, "actual hard clear applies combined 1.5 healing once to every role")
	room.call("_on_room_completed","clear")
	for frame: int in range(2):
		await process_frame
	_check(room.get_node("Player").get("current_hp") == 2.0, "duplicate clear cannot heal twice")
	await _release(room)

## Run full phase-one coverage and release audio before process shutdown.
func _run() -> void:
	Engine.time_scale = 8.0
	state = root.get_node("GameState")
	rewards = load("res://scene/chapter4/chapter4_rewards.gd") as Script
	state.reset_run()
	_catalog()
	_pool()
	await _actors()
	await _drops()
	await _elite_ledger()
	await _settlement()
	await _special_clears()
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await create_timer(0.2,true,false,true).timeout
	print("COLLECTIBLES_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)

## Real ordinary and fourth-chapter drops preserve weight selection and add C003 once.
func _drops() -> void:
	state.reset_run()
	var room: Node2D = await _room("normal_1")
	var selected_seed: int = -1
	for value: int in range(256):
		seed(value)
		var roll: float = randf()
		if roll > 0.001 and roll < 0.039:
			selected_seed = value
			break
	_check(selected_seed >= 0, "deterministic roll inside C003 extra four percentage points")
	for chapter4: bool in [false,true]:
		var actor: Node = _elite(room) if chapter4 else (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
		if not chapter4:
			room.add_child(actor)
		var cfg: Resource = actor.get("config").duplicate(true)
		var drop: Resource = load("res://resources/pickups/pickup_medkit.tres")
		cfg.set("pickup_drop_configs",[drop])
		cfg.set("pickup_drop_chance",0.0)
		actor.set("config",cfg)
		var before: int = get_nodes_in_group(&"pickup").size()
		_own([])
		seed(selected_seed)
		actor.call("_try_drop_pickup")
		_check(get_nodes_in_group(&"pickup").size() == before, "zero baseline drops nothing")
		_own(["C003"])
		seed(selected_seed)
		actor.call("_try_drop_pickup")
		_check(get_nodes_in_group(&"pickup").size() == before+1, "C003 produces one actual extra drop on both actor paths")
		state.grant_effect("w_bounty_1")
		actor.set("last_damage_source",weakref(room.get_node("Player")))
		actor.set_meta(&"kill_by_explosion",true)
		var bounty: float = float(actor.call("_bounty_drop_bonus"))
		_check(bounty > 0.0, "W explosive bounty remains eligible")
		var combined_seed: int = -1
		var outside_seed: int = -1
		for value: int in range(256):
			seed(value)
			var roll: float = randf()
			if roll > bounty+0.005 and roll < bounty+0.039:
				combined_seed = value
			if roll > bounty+0.045 and roll < bounty+0.075:
				outside_seed = value
		_check(combined_seed >= 0 and outside_seed >= 0, "controlled rolls straddle combined bounty and C003 threshold")
		before = get_nodes_in_group(&"pickup").size()
		_own([])
		seed(combined_seed)
		actor.call("_try_drop_pickup")
		_check(get_nodes_in_group(&"pickup").size() == before, "bounty alone does not pass selected combined threshold")
		_own(["C003"])
		seed(combined_seed)
		actor.call("_try_drop_pickup")
		_check(get_nodes_in_group(&"pickup").size() == before+1, "C003 adds to existing W bounty without overwriting")
		seed(outside_seed)
		actor.call("_try_drop_pickup")
		_check(get_nodes_in_group(&"pickup").size() == before+1, "C003 does not apply twice to inherited fourth-chapter path")
		actor.queue_free()
	_check(is_equal_approx(CollectibleCatalog.drop_chance(0.2),0.24) and CollectibleCatalog.drop_chance(0.98) == 1.0 and CollectibleCatalog.drop_chance(-1.0) == 0.0, "C003 adds four points and clamps boundary")
	var support: Node = _elite(room,"support")
	var before: int = get_nodes_in_group(&"pickup").size()
	support.call("_try_drop_pickup")
	_check(get_nodes_in_group(&"pickup").size() == before, "support drops nothing even with C003")
	await _release(room)

## Hidden and fourth-floor Boss both pay the clear bonus only through their loot currency, never twice.
func _special_clears() -> void:
	state.reset_run()
	_own(["C001","C006","C015"])
	for id: String in ["hidden","boss"]:
		var room: Node2D = await _room(id)
		var before: int = int(state.originium_ingots)
		for actor: Node in room.get_node("MainlineSquad").get("members"):
			actor.set("current_hp",1.0)
			if actor.get("is_downed") != null:
				actor.set("is_downed", false)
			_check(actor.get("is_downed") != true, "clear-heal fixture is standing")
		room.call("_on_room_completed","clear")
		for frame: int in range(3):
			await process_frame
		var expected: int = before
		if id == "hidden":
			_check(int(state.originium_ingots) == before, "hidden clear currency waits for manual claim")
			var loot_items: Array[Dictionary] = rewards.items(str(room.get("loot_key")))
			var base_items: Array = loot_items.filter(func(entry: Dictionary) -> bool: return str(entry.get("source", "")) != "crisis")
			_check(base_items.size() == 4, "hidden has its exclusive four reward items")
			var money: Dictionary = base_items.back()
			_check(int(money["amount"]) == 45, "hidden merges C015 into base forty")
			_check(rewards.claim_item(str(room.get("loot_key")), str(money["id"])), "hidden currency claim")
			expected = before + 45
		else:
			var boss_items: Array[Dictionary] = rewards.items(str(room.get("loot_key")))
			_check(not boss_items.is_empty(), "fourth-floor Boss lists its loot for the finale")
			_check(int(state.originium_ingots) == before, "fourth-floor Boss clear bonus waits in loot instead of the wallet")
			for entry: Dictionary in boss_items:
				if str(entry["kind"]) == "currency" and str(entry.get("source", "")) != "interlude":
					_check(int(entry["amount"]) == 21, "fourth-floor Boss currency merges C015 into base sixteen")
					_check(rewards.claim_item(str(room.get("loot_key")), str(entry["id"])), "Boss currency claim")
					expected = before + 21
		_check(int(state.originium_ingots) == expected, "clear currency credited once")
		for actor: Node in room.get_node("MainlineSquad").get("members"):
			_check(actor.get("current_hp") == 2.0, "hidden/Boss clear heals with one C006 bonus: %s %s hp=%s down=%s group=%s" % [id, actor.call("effect_role"), actor.get("current_hp"), actor.get("is_downed"), actor.is_in_group("player")])
		room.call("_on_room_completed","clear")
		state.restore_room_checkpoint()
		_check(int(state.originium_ingots) == expected, "retry retains clear currency without double credit")
		await _release(room)
