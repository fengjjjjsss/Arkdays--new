## ===== 永久解锁：登记表比例、奖励池过滤、计数解锁、档案持久化与结算第二页 =====
## 用独立存档目录 user://test_unlocks，不碰玩家自己的永久档案。
## 运行：godot --headless --path . --script res://_tools/tests/systems/test_permanent_unlocks.gd
extends "res://_tools/tests/support/test_harness.gd"

const TEST_DIR: String = "user://test_unlocks"
const DROPS: Script = preload("res://scene/items/collectible_boss_drops.gd")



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
	check(general.has("C001") and shop.has("C038"), "open collectibles stay in pools")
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
