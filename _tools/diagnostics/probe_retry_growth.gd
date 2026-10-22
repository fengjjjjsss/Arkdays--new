## ===== 复现：死亡后按 Enter 重开 / 控制台跳关 是否保留本局积累的增益 =====
## 运行: godot --headless --path . --script res://_tools/diagnostics/probe_retry_growth.gd
## 只读观察：只打印进入时与重开后的成长值，不改任何游戏数值。
extends SceneTree

var _checks: int = 0
var _failures: int = 0

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("RETRY_GROWTH_FAIL " + label)

func _growth(state: Node) -> String:
	return "damage=%d speed=%.2f fire=%.2f explosion=%d skill=%s shield=%s rewards=%d" % [
		int(state.get("damage_bonus")), float(state.get("speed_bonus")), float(state.get("fire_bonus")),
		int(state.get("explosion_resistance")), str(state.get("skill_capacity_upgrade")),
		str(state.get("shield_capacity_upgrade")), (state.get("claimed_rewards") as Array).size()]

## 满成长进场（等价于走过几间奖励房）。
func _apply_growth(state: Node) -> void:
	state.call("reset_run")
	state.set("damage_bonus", 3)
	state.set("speed_bonus", 0.15)
	state.set("fire_bonus", 0.2)
	state.set("explosion_resistance", 1)
	state.set("skill_capacity_upgrade", true)
	state.set("shield_capacity_upgrade", true)
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	state.set("w_bomb_unlocked", true)
	state.set("claimed_rewards", ["reward1", "reward2"] as Array[String])

func _drain_story(room: Node) -> void:
	paused = false
	var manager: Node = room.get_node_or_null("MainlineSquad")
	if manager != null:
		for attempt: int in range(8):
			if not bool(manager.get("cinematic")):
				break
			manager.call("_finish_story")
			await process_frame
	paused = false

## 一次"死亡 → 按 Enter 重开"的真实流程。
func _retry_case(label: String, path: String, squad: bool) -> void:
	var state: Node = root.get_node("GameState")
	_apply_growth(state)
	change_scene_to_file(path)
	await scene_changed
	for index: int in range(12):
		await process_frame
		await physics_frame
	await _drain_story(current_scene)
	print("RETRY_ENTRY %-10s %s" % [label, _growth(state)])
	var expected: String = _growth(state)
	var room: Node = current_scene
	var manager: Node = room.get_node_or_null("MainlineSquad")
	var target: Node = room.get_node_or_null("Player")
	print("RETRY_CHECKPOINT %-10s %s" % [label, str(state.get("room_checkpoint"))])
	## 真实倒地：队伍房让全员倒地，单人房直接让玩家归零。
	if squad and manager != null:
		for member: Node in manager.get("members") as Array:
			member.call("force_down")
		for index: int in range(20):
			await physics_frame
			if bool(manager.get("failed")):
				break
	else:
		target.set("current_hp", 0.0)
		if target.has_signal("died"):
			target.emit_signal("died")
		elif target.has_signal("player_died"):
			target.emit_signal("player_died")
		for index: int in range(6):
			await physics_frame
	var ui: Node = room.get_node_or_null("UI")
	if ui != null and not bool(ui.get("_game_over_screen") == null):
		pass
	## 与真实输入等价：GAME_OVER 下按 Enter 走 _restart_game。
	if ui != null:
		ui.call("_show_game_over")
		await process_frame
		ui.call("_restart_game")
		await scene_changed
		for index: int in range(12):
			await process_frame
			await physics_frame
		await _drain_story(current_scene)
	print("RETRY_AFTER %-10s %s" % [label, _growth(state)])
	_check(_growth(state) == expected, "%s 重开后保留入场成长（%s → %s）" % [label, expected, _growth(state)])
	## 重开后队员必须真的满血上岗（而不是沿用倒地状态）。
	var room_after: Node = current_scene
	var manager_after: Node = room_after.get_node_or_null("MainlineSquad")
	if manager_after != null:
		var alive: int = 0
		for member: Node in manager_after.get("members") as Array:
			if not bool(member.get("is_downed")):
				alive += 1
		_check(alive > 0, "%s 重开后至少一名队员站立（实际 %d）" % [label, alive])
	room_after.queue_free()
	await process_frame

## 低值快照（例如跳关后写进去的 0）也不能抹掉当前已经积累的成长——用户踩到的就是这个。
func _stale_checkpoint_case() -> void:
	var state: Node = root.get_node("GameState")
	_apply_growth(state)
	change_scene_to_file("res://scene/chapter3/chapter3_watchtower.tscn")
	await scene_changed
	for index: int in range(12):
		await process_frame
		await physics_frame
	await _drain_story(current_scene)
	var expected: String = _growth(state)
	var stale: Dictionary = (state.get("room_checkpoint") as Dictionary).duplicate(true)
	stale["damage"] = 0
	stale["speed"] = 0.0
	stale["fire"] = 0.0
	stale["explosion_resistance"] = 0
	stale["skill_capacity_upgrade"] = false
	stale["shield_capacity_upgrade"] = false
	stale["rewards"] = [] as Array[String]
	state.set("room_checkpoint", stale)
	print("RETRY_STALE entry=%s checkpoint=%s" % [expected, _growth(state)])
	var room: Node = current_scene
	var ui: Node = room.get_node("UI")
	ui.call("_show_game_over")
	await process_frame
	ui.call("_restart_game")
	await scene_changed
	for index: int in range(12):
		await process_frame
		await physics_frame
	await _drain_story(current_scene)
	print("RETRY_STALE after=%s" % _growth(state))
	_check(_growth(state) == expected, "低值快照不抹掉已积累的成长（%s → %s）" % [expected, _growth(state)])
	current_scene.queue_free()
	await process_frame

## 控制台跳关（F1 DevMenu → GameState.jump_to_level）必须保留本局成长。
func _jump_case() -> void:
	var state: Node = root.get_node("GameState")
	_apply_growth(state)
	change_scene_to_file("res://scene/chapter3/chapter3_canyon.tscn")
	await scene_changed
	for index: int in range(12):
		await process_frame
		await physics_frame
	await _drain_story(current_scene)
	var before: String = _growth(state)
	state.call("jump_to_level", 13)
	state.set("kingslayer_unlocked", true)
	state.set("skullshatterer_unlocked", true)
	change_scene_to_file("res://scene/chapter3/chapter3_wreck.tscn")
	await scene_changed
	for index: int in range(12):
		await process_frame
		await physics_frame
	await _drain_story(current_scene)
	var after: String = _growth(state)
	print("RETRY_JUMP before=%s after=%s" % [before, after])
	_check(after == before, "控制台跳关保留本局成长（%s → %s）" % [before, after])
	var member: Node = (current_scene.get_node("MainlineSquad").get("members") as Array)[0]
	_check(float(member.get("current_hp")) > 0.0, "跳关后满血进场（实际 %.1f）" % float(member.get("current_hp")))
	current_scene.queue_free()
	await process_frame

func _run() -> void:
	await process_frame
	await _retry_case("solo-0-0", "res://scene/floor1/floor1_0.tscn", false)
	await _retry_case("solo-0-4", "res://scene/floor1/floor1_4.tscn", false)
	await _retry_case("squad-1-7", "res://scene/floor2/floor2_arena.tscn", true)
	await _retry_case("squad-2-8", "res://scene/chapter3/chapter3_heart.tscn", true)
	await _stale_checkpoint_case()
	await _jump_case()
	print("RETRY_GROWTH_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(1 if _failures > 0 else 0)
