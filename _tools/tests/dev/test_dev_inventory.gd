## ===== 开发构筑双列表：目录覆盖、跨级获取、删除与暂停恢复回归 =====
extends "res://_tools/tests/support/test_harness.gd"


## 等待自动加载完成后再加载开发面板。
func _initialize() -> void:
	_run.call_deferred()

## 断言失败同时写入日志与退出码。
## 逐项授予并删除真实目录，覆盖唯一藏品、不可用条目和检查点。
func _run() -> void:
	var state: Node = root.get_node("GameState")
	root.get_node("SaveManager").set("active_slot", -1)
	state.call("reset_run")
	var panel: Control = load("res://scene/dev/dev_inventory_panel.gd").new() as Control
	root.add_child(panel)
	panel.call("open")
	check(paused and panel.visible, "open pauses combat")
	var columns: Dictionary = panel.get("_columns")
	check((columns["effect"] as Control).visible and not (columns["collectible"] as Control).visible, "effect entry shows only effects")
	await process_frame
	await process_frame
	var lists: Dictionary = panel.get("_lists")
	check((lists["effect"] as ItemList).item_count > 150, "all effect levels listed")
	check((lists["collectible"] as ItemList).item_count >= 60, "all collectibles including kettle listed")
	for kind: String in ["effect", "collectible"]:
		for row: Dictionary in panel.call("entries", kind):
			var id: String = str(row["id"])
			var enabled: bool = bool(row["enabled"])
			check(bool(panel.call("change_entry", kind, id, false)) == enabled, "grant " + id)
			if not enabled:
				continue
			if kind == "collectible" and id == "hot_water_kettle":
				check(bool(panel.call("change_entry", kind, id, false)), "stackable kettle granted twice")
				check(bool(panel.call("change_entry", kind, id, true)), "stackable kettle removed once")
			else:
				check(not bool(panel.call("change_entry", kind, id, false)), "no duplicate " + id)
			check(bool(panel.call("change_entry", kind, id, true)), "remove " + id)
			check(not bool(panel.call("change_entry", kind, id, true)), "no absent removal " + id)
	state.set("room_checkpoint", {"role_effects": {"w": {"w_attack": 1}}})
	check(bool(panel.call("change_entry", "effect", "w_attack_3", false)), "direct level III")
	check(int(state.call("get_effect_level", "w", "w_attack")) == 3, "exact selected level")
	check(not bool(panel.call("change_entry", "effect", "w_attack_1", false)), "no accidental downgrade")
	check(bool(panel.call("change_entry", "effect", "w_attack_1", true)), "remove owned series via any level")
	check(not (state.get("room_checkpoint")["role_effects"].get("w", {}) as Dictionary).has("w_attack"), "checkpoint cannot restore deleted series")
	check(not bool(panel.call("change_entry", "effect", "invalid", false)), "invalid effect rejected")
	check(not bool(panel.call("change_entry", "collectible", "invalid", false)), "invalid collectible rejected")
	var searches: Dictionary = panel.get("_searches")
	(searches["effect"] as LineEdit).text = "w_attack_3"
	panel.call("_refresh", "effect")
	check((lists["effect"] as ItemList).item_count == 1, "search filters effects")
	(lists["effect"] as ItemList).select(0)
	panel.call("_select", 0, "effect")
	panel.call("_change", "effect", false)
	check(int(state.call("get_effect_level", "w", "w_attack")) == 3, "UI action grants selection")
	panel.call("_change", "effect", true)
	check(int(state.call("get_effect_level", "w", "w_attack")) == 0, "UI action deletes selection")
	panel.call("close")
	check(not paused and not panel.visible, "close restores running state")
	panel.call("open", "collectible")
	check((columns["collectible"] as Control).visible and not (columns["effect"] as Control).visible, "collectible entry shows only collectibles")
	panel.call("close")
	paused = true
	panel.call("open")
	panel.call("close")
	check(paused, "preserves existing pause")
	paused = false
	panel.queue_free()
	await process_frame
	state.call("reset_run")
	print("DEV_INVENTORY: %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)