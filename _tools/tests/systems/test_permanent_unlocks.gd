## ===== 永久解锁：登记表比例、奖励池过滤、计数解锁、档案持久化与结算第二页 =====
## 用独立存档目录 user://test_unlocks，不碰玩家自己的永久档案。
## 运行：godot --headless --path . --script res://_tools/tests/systems/test_permanent_unlocks.gd
extends "res://_tools/tests/support/test_harness.gd"

const TEST_DIR: String = "user://test_unlocks"
const DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd")
## 效果危机门槛样本：[角色, 系列, 等级, 已有效果, 门槛]。震荡与烟尘系列需先有惊喜I才进候选。
const EFFECT_GATES: Array = [
	["w", "w_shock", 3, {"w_shock": 2, "w_surprise": 1}, 2],
	["skull", "sk_hunting_ground", 2, {"sk_hunting_ground": 1}, 3],
	["kingslayer", "ks_raiders", 2, {"ks_raiders": 1, "ks_usurp": 1}, 4],
	["skull", "sk_bayonet", 3, {"sk_bayonet": 2}, 5],
	["skull", "sk_bayonet", 2, {"sk_bayonet": 1}, 3],
	["skull", "sk_landing", 1, {}, 3],
	["kingslayer", "ks_blood_shield", 1, {}, 4],
	["w", "w_smoke", 1, {"w_surprise": 1}, 5],
]



func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var saves: Node = root.get_node("SaveManager")
	var state: Node = root.get_node("GameState")
	saves.set("save_dir", TEST_DIR)
	saves.set("active_slot", -1)
	var unlocks: PermanentUnlocks = PermanentUnlocks.instance()
	check(unlocks != null, "PermanentUnlocks lives under SaveManager")
	unlocks.reset_profile()
	state.call("reset_run")

	_check_registry()

	## 非正式局（无槽位）：全部开放，F1/F6/旧回归看到完整池。
	check(not PermanentUnlocks.enforced(), "no slot -> not enforced")
	check(_reward_ids("general").has("C005"), "no slot: C005 in general pool")
	check(_reward_ids("shop").has("C040"), "no slot: C040 in shop pool")
	check(PermanentUnlocks.effect_available("ks_hunt", 1), "no slot: ks_hunt open")
	unlocks.report("ks_roll_kills", 99.0)
	check(not unlocks.is_unlocked("ks_hunt"), "no slot: counters ignored")

	## 正式局：未解锁内容退出奖励、商店与效果池。
	unlocks.force_tracking = true
	check(PermanentUnlocks.enforced(), "force tracking -> enforced")
	var general: Array[String] = _reward_ids("general", 4)
	var shop: Array[String] = _reward_ids("shop", 4)
	for id: String in ["C005", "C021", "C024", "C033", "C031", "C032", "C045"]:
		check(not general.has(id), "locked collectible absent from general pool: " + id)
	check(not shop.has("C040"), "locked C040 absent from shop pool")
	check(not shop.has("C038"), "locked C038 absent from shop pool")
	check(general.has("C001") and shop.has("C039"), "open collectibles stay in pools")
	check(_has_candidate("kingslayer", "ks_counter", 3, {"ks_counter": 2}) == false, "ks_counter III locked out of high pool")
	check(_has_candidate("kingslayer", "ks_counter", 2, {"ks_counter": 1}), "ks_counter II stays open")
	check(not _has_candidate("kingslayer", "ks_hunt", 1, {}), "ks_hunt series locked")
	check(_has_candidate("kingslayer", "ks_wolf_fang", 1, {}), "core wolf fang always open")
	check(not _has_candidate("skull", "sk_mobility_alpha", 2, {"sk_mobility_alpha": 1}), "mobility alpha II locked")
	check(_has_candidate("skull", "sk_mobility_alpha", 1, {}), "mobility alpha I open")

	## 计数：累计达到目标才解锁，解锁写进本局清单并提示。
	unlocks.report("ks_roll_kills", 11.0)
	check(not unlocks.is_unlocked("ks_hunt"), "11/12 roll kills not yet unlocked")
	var fresh: Array[String] = unlocks.report("ks_roll_kills")
	check(fresh.has("ks_hunt") and unlocks.is_unlocked("ks_hunt"), "12/12 roll kills unlock ks_hunt")
	check(_has_candidate("kingslayer", "ks_hunt", 1, {}), "unlocked ks_hunt returns to pool")
	check((state.get("run_unlocks") as Array).has("ks_hunt"), "run_unlocks records ks_hunt")
	unlocks.report("ks_deflected", 60.0)
	check(_has_candidate("kingslayer", "ks_counter", 3, {"ks_counter": 2}), "60 deflections unlock ks_counter III")

	## 单局最高持有（max）：消费不清进度。
	(state.get("unlock_run_progress") as Dictionary).clear()
	state.set("originium_ingots", 39)
	await process_frame
	await process_frame
	check(not unlocks.is_unlocked("C033"), "39 ingots not enough for C033")
	state.set("originium_ingots", 40)
	await process_frame
	await process_frame
	check(unlocks.is_unlocked("C033"), "holding 40 ingots unlocks C033")
	state.set("originium_ingots", 0)

	## 复写纸：单局持有真实藏品达到8份（热水壶不计）；黑市会员卡：单局商店累计花费100。
	state.set("collectibles", {})
	for id: String in ["C001", "C002", "C003", "C004", "C006", "C007", "C008"]:
		CollectibleCatalog.grant(id)
	CollectibleCatalog.grant("C001")
	check(not unlocks.is_unlocked("C065"), "7 collectibles + kettle not enough for C065")
	CollectibleCatalog.grant("C009")
	check(unlocks.is_unlocked("C065"), "holding 8 collectibles unlocks C065")
	state.set("collectibles", {})
	state.set("collectible_run_state", {})
	PermanentUnlocks.on_shop_spent(99)
	check(not unlocks.is_unlocked("C038"), "99 shop spending not enough for C038")
	PermanentUnlocks.on_shop_spent(1)
	check(unlocks.is_unlocked("C038"), "100 shop spending unlocks C038")
	check(not unlocks.is_unlocked("C064"), "C064 locked before Heisuo")
	PermanentUnlocks.on_heisuo_defeated()
	check(unlocks.is_unlocked("C064") and unlocks.is_unlocked("ks_usurp"), "Heisuo first kill unlocks C064 and ks_usurp")

	## 单场条件：怀表要求切人8次且未掉血，只在清场时判定。
	_reset_room(unlocks)
	for _switch: int in range(8):
		PermanentUnlocks.on_control_switch()
	check(not unlocks.is_unlocked("C040"), "C040 waits for room clear")
	unlocks.set("_room", _room_with(unlocks, {"room_hp_lost": true}))
	PermanentUnlocks.on_battle_cleared("normal", 2, false)
	check(not unlocks.is_unlocked("C040"), "C040 not unlocked when HP was lost")
	_reset_room(unlocks)
	for _switch: int in range(8):
		PermanentUnlocks.on_control_switch()
	PermanentUnlocks.on_battle_cleared("normal", 2, false)
	check(unlocks.is_unlocked("C040"), "8 clean switches + clear unlock C040")
	PermanentUnlocks.on_battle_cleared("normal", 2, false)
	_reset_room(unlocks)
	unlocks.set("_room", _room_with(unlocks, {"room_shield_breaks": 3.0, "room_elite_kills": 12.0}))
	PermanentUnlocks.on_battle_cleared("hard", 3, false)
	check(unlocks.is_unlocked("C005"), "3 shield breaks + clear unlock C005")
	check(unlocks.is_unlocked("C032"), "12 elites in a hard map unlock C032")
	_reset_room(unlocks)
	PermanentUnlocks.on_battle_cleared("extreme", 4, true)
	check(unlocks.is_unlocked("C031") and unlocks.is_unlocked("C045"), "extreme full capture unlocks C031 and C045")

	## 危机门槛：按本局等级判断，与永久解锁无关；低于门槛时统一入账改发热水壶。
	unlocks.force_tracking = false
	var gates: Dictionary = {"C063": 2, "C057": 3, "C058": 4, "C059": 5, "C027": 5, "C028": 5}
	for level: int in range(0, 6):
		state.set("crisis_level", level)
		var pool: Array[String] = _reward_ids("general", 4)
		var store: Array[String] = _reward_ids("shop", 4)
		for id: String in gates:
			check(pool.has(id) == (level >= int(gates[id])), "crisis %d gate for %s" % [level, id])
		check(store.has("C042") == (level >= 3), "crisis %d shop gate for C042" % level)
		check(pool.size() >= 10, "crisis %d general pool not starved: %d" % [level, pool.size()])
		for gate: Array in EFFECT_GATES:
			check(_has_candidate(str(gate[0]), str(gate[1]), int(gate[2]), gate[3] as Dictionary) == (level >= int(gate[4])), "crisis %d effect gate for %s %d" % [level, gate[1], gate[2]])
		check(_has_candidate("w", "w_shock", 2, {"w_shock": 1, "w_surprise": 1}), "crisis %d keeps ungated lower level" % level)
		var floor1: int = _floor1_candidates()
		print("crisis %d floor-1 W candidates: %d" % [level, floor1])
		## 震荡、烟尘等惊喜系列需先有惊喜I，第一层空手W的候选现为5个，仍足够三选一。
		check(floor1 >= 5, "crisis %d floor-1 W pool not starved: %d" % [level, floor1])
	state.set("crisis_level", 4)
	state.set("collectibles", {})
	check(CollectibleCatalog.grant("C059") == "hot_water_kettle", "grant below gate gives kettle")
	check(CollectibleCatalog.grant("C058") == "C058", "grant at gate keeps collectible")
	## 效果：授予与工坊重构同样受门槛约束。
	state.set("crisis_level", 2)
	state.set("role_effect_levels", {"w": {"w_shock": 2, "w_attack": 1}})
	check(not bool(state.call("grant_effect", "w_support_alpha_1")), "grant_effect refuses level below crisis gate")
	state.set("crisis_level", 1)
	check(not _restructure_ups().has("w_shock"), "restructure skips gated next level")
	state.set("crisis_level", 3)
	check(_restructure_ups().has("w_shock"), "restructure allows next level at gate")
	check(bool(state.call("grant_effect", "w_support_alpha_1")), "grant_effect allows level at crisis gate")
	state.set("role_effect_levels", {})
	state.set("collectibles", {})
	state.set("collectible_run_state", {})
	state.set("crisis_level", CrisisLevel.default_level())
	unlocks.force_tracking = true

	## Boss 首杀：解锁专属藏品，并按统一配置当局参与掉落判定。
	check(not unlocks.is_unlocked("C034"), "C034 locked before Pompeii")
	var boss: Node = _fake_boss()
	root.add_child(boss)
	DROPS.call("begin", boss)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var result: Dictionary = DROPS.call("settle", boss, "pompeii", rng) as Dictionary
	check(unlocks.is_unlocked("C034"), "Pompeii first kill unlocks C034")
	check(PermanentUnlocks.boss_drops_same_run() and str(result.get("collectible_id", "")) == "C034", "same-run drop roll includes C034: " + str(result))
	boss.queue_free()
	check(PermanentUnlocks.on_boss_defeated("pompeii").is_empty(), "second Pompeii kill unlocks nothing new")

	## 档案持久化：与槽位分离，重读后仍在；不同目录互不影响。
	unlocks.flush()
	unlocks.set("profile", {})
	unlocks.set("_profile_path", "")
	check(unlocks.is_unlocked("ks_hunt") and unlocks.is_unlocked("C034"), "profile reloads from disk")
	check(FileAccess.file_exists(TEST_DIR + "/profile.save"), "profile file in test dir")
	saves.call("delete_slot", 0)
	check(unlocks.is_unlocked("C034"), "deleting a slot keeps permanent unlocks")

	## 结算：快照包含本局解锁与全部条目；reset_run 清空单局清单但不动档案。
	var summary: Dictionary = saves.call("build_summary", state, null, false) as Dictionary
	var run_list: Array = summary.get("run_unlocks", []) as Array
	check(run_list.size() >= 8, "summary carries run unlocks: " + str(run_list))
	check((summary.get("unlock_status", []) as Array).size() == PermanentUnlocks.entries().size(), "summary carries every unlock row")
	saves.set("pending_summary", summary)
	check(change_scene_to_file("res://scene/run_summary.tscn") == OK, "open run summary")
	await scene_changed
	for frame: int in range(4):
		await process_frame
	var dossier: Node = current_scene
	var toggle: Button = dossier.find_child("Summary_本局解锁", true, false) as Button
	check(toggle != null and toggle.text == "本局解锁 (%d)" % run_list.size(), "page button shows unlock count")
	var record_page: Control = dossier.find_child("RecordPage", true, false) as Control
	var unlock_page: Control = dossier.find_child("UnlockPage", true, false) as Control
	check(record_page.visible and not unlock_page.visible, "summary opens on dossier page")
	toggle.emit_signal("pressed")
	check(unlock_page.visible and not record_page.visible, "button flips to unlock page")
	check(toggle.text == "行动档案", "button offers way back")
	var fresh_list: Node = dossier.find_child("FreshList", true, false)
	check(fresh_list != null and fresh_list.get_child_count() == run_list.size(), "one card per run unlock")
	var pending: Node = dossier.find_child("ProgressList", true, false)
	var locked_left: int = PermanentUnlocks.entries().size() - _unlocked_count(unlocks)
	check(pending != null and pending.get_child_count() == locked_left, "progress list shows remaining locks: %d" % locked_left)
	if pending != null and pending.get_child_count() > 0:
		var first: Control = pending.get_child(0) as Control
		var hidden_name: Label = first.find_children("*", "Label", true, false)[0] as Label
		check(hidden_name.text == "？？？", "locked row hides the name: " + hidden_name.text)
		var shadow: TextureRect = first.find_child("Silhouette", true, false) as TextureRect
		check(shadow != null and shadow.modulate == Color(0.0, 0.0, 0.0, 1.0), "locked row icon is a black silhouette")
		check(first.tooltip_text.is_empty(), "locked row has no spoiler tooltip")
	check(dossier.find_child("Summary_再来一局", true, false) is Button, "restart button kept")
	toggle.emit_signal("pressed")
	check(record_page.visible, "button flips back to dossier")

	state.call("reset_run")
	check((state.get("run_unlocks") as Array).is_empty(), "reset_run clears run unlock list")
	check(unlocks.is_unlocked("ks_hunt"), "reset_run keeps permanent unlocks")

	unlocks.force_tracking = false
	unlocks.reset_profile()
	saves.set("save_dir", "user://saves")
	## 结算页会开 BGM：退出前停掉并释放场景，避免退出时音频资源仍被占用（时序相关的假泄漏）
	var audio: Node = root.get_node_or_null("AudioManager")
	if audio != null:
		audio.call("stop_bgm")
	if current_scene != null:
		current_scene.queue_free()
	await process_frame
	await create_timer(0.1).timeout
	print("PERMANENT_UNLOCKS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


## 登记表：约四分之一、目标存在、核心与纯数值系列不锁、无前置死锁。
func _check_registry() -> void:
	var catalog: Dictionary = CollectibleCatalog.config()
	var enabled: int = 0
	for row: Dictionary in catalog.get("collectibles", []):
		if bool(row.get("enabled", false)) and not bool(row.get("fallback_only", false)):
			enabled += 1
	var locked_collectibles: int = 0
	var locked_levels: int = 0
	var total_levels: int = 0
	var ids: Dictionary = {}
	for series_key: Variant in EffectCatalog.all_series_ids():
		total_levels += EffectCatalog.levels_of(str(series_key)).size()
	for value: Variant in PermanentUnlocks.entries():
		var row: Dictionary = value as Dictionary
		var id: String = str(row.get("id", ""))
		check(not ids.has(id), "unique unlock id " + id)
		ids[id] = true
		check(int(row.get("goal", 0)) >= 1 and not str(row.get("condition", "")).is_empty(), "goal and condition for " + id)
		check(str(row.get("scope", "")) in ["profile", "run", "room", "event"], "valid scope for " + id)
		var target: String = str(row.get("target", ""))
		if str(row.get("type", "")) == "collectible":
			locked_collectibles += 1
			check(bool(CollectibleCatalog.row(target).get("enabled", false)), "locked collectible is released: " + target)
		else:
			var series: Dictionary = EffectCatalog.series_row(target)
			check(not series.is_empty(), "locked series exists: " + target)
			check(str(series.get("kind", "")) not in ["numeric", "core"], "numeric/core series never locked: " + target)
			var levels: Array = row.get("levels", []) as Array
			locked_levels += levels.size() if not levels.is_empty() else EffectCatalog.levels_of(target).size()
	var collectible_ratio: float = float(locked_collectibles) / float(enabled)
	var effect_ratio: float = float(locked_levels) / float(total_levels)
	check(collectible_ratio >= 0.2 and collectible_ratio <= 0.3, "collectible lock ratio ~25%%: %.3f" % collectible_ratio)
	check(effect_ratio >= 0.2 and effect_ratio <= 0.3, "effect lock ratio ~25%%: %.3f" % effect_ratio)


## 第一层（只有W、只投稀有度1）普通池的候选数。
func _floor1_candidates() -> int:
	var request: Dictionary = {
		"stage": "chapter1", "chapter": 1, "pool_type": EffectPoolEngine.POOL_BUILD, "max_rarity": 1,
		"unlocked": {"w": true, "kingslayer": false, "skull": false}, "role_effects": {"w": {}},
	}
	return EffectPoolEngine.candidate_weights(request).size()


## 工坊重构当前可升级的系列；运行时加载，避免测试脚本编译期依赖 GameState 单例。
func _restructure_ups() -> Array[String]:
	var result: Array[String] = []
	var events: Script = load("res://scene/chapter4/chapter4_events.gd") as Script
	for pair: Dictionary in events.call("restructure_pairs"):
		result.append(str((pair["up"] as Dictionary)["series"]))
	return result


func _reward_ids(source: String, chapter: int = 4) -> Array[String]:
	var result: Array[String] = []
	for row: Dictionary in CollectibleCatalog.reward_rows(source, chapter):
		result.append(str(row.get("collectible_id", "")))
	return result


## 最终阶段高阶池（允许 Lv4）里是否出现某系列某等级。
func _has_candidate(role: String, series_id: String, level: int, owned: Dictionary) -> bool:
	var request: Dictionary = {
		"stage": "final", "chapter": 4, "pool_type": EffectPoolEngine.POOL_HIGH, "lv4_enabled": true,
		"unlocked": {"w": true, "kingslayer": true, "skull": true}, "role_effects": {role: owned},
	}
	for value: Variant in EffectPoolEngine.candidate_weights(request):
		var row: Dictionary = EffectCatalog.effect_row(str((value as Dictionary).get("effect_id", "")))
		if str(row.get("series_id", "")) == series_id and int(row.get("level", 0)) == level:
			return true
	return false


func _reset_room(unlocks: PermanentUnlocks) -> void:
	(unlocks.get("_room") as Dictionary).clear()


func _room_with(unlocks: PermanentUnlocks, values: Dictionary) -> Dictionary:
	var room: Dictionary = unlocks.get("_room") as Dictionary
	room.merge(values, true)
	return room


func _unlocked_count(unlocks: PermanentUnlocks) -> int:
	var count: int = 0
	for value: Variant in PermanentUnlocks.entries():
		if unlocks.is_unlocked(str((value as Dictionary).get("id", ""))):
			count += 1
	return count


## 最小 Boss 替身：settle 只读 is_dead / current_hp 与开战标记。
func _fake_boss() -> Node:
	var script: GDScript = GDScript.new()
	script.source_code = "extends Node2D\nvar is_dead: bool = false\nvar current_hp: float = 0.0\n"
	script.reload()
	var boss: Node2D = Node2D.new()
	boss.set_script(script)
	return boss
