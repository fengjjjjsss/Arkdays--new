## ===== 1-7 之后「行军补给」奖励房探针 =====
## 真实加载 chapter3_reward0，验证：六选项 → 选完才播碎骨机制教学 → 教学结束才开门。
## 用法：godot --headless --path . --script res://_tools/diagnostics/probe_chapter3_reward0.gd
extends SceneTree

var checks: int = 0
var failures: int = 0

## 延迟到 autoload 就绪后再跑。
func _initialize() -> void:
	call_deferred("_run")

## 记录每条断言，失败同时进输出与退出码。
func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("REWARD0_FAIL: " + message)

## 走一遍真实奖励房流程。
func _run() -> void:
	change_scene_to_file("res://scene/chapter3/chapter3_reward0.tscn")
	await scene_changed
	for _frame: int in range(10):
		await process_frame
	var room: Node = current_scene
	var ui: Node = room.get_node("UI")
	if bool(ui.get("level_intro_playing")):
		await ui.level_intro_finished
	for _frame: int in range(8):
		await physics_frame
	var manager: Node = room.get_node_or_null("MainlineSquad")
	var gate: Node = room.get_node_or_null("LevelGate")
	_check(manager != null, "real mainline squad installed")
	_check(bool(room.get("reward_room")), "reward room flag on")
	_check(str(room.get("reward_id")) == "reward0", "own reward id (no clash with reward3a/3b)")
	_check(gate != null and str(gate.get("next_level_path")) == "res://scene/chapter3/chapter3_sandridge.tscn",
			"gate leads to 2-1 sandridge")
	var panel: Node = ui.get_node_or_null("RewardChoices")
	# 奖励面板由 floor2_room 在延迟初始化里构建，轮询到出现为止（最多 120 帧）。
	for _frame: int in range(120):
		if panel != null and panel.find_children("*", "Button", true, false).size() == 6:
			break
		await process_frame
		panel = ui.get_node_or_null("RewardChoices")
	var buttons: int = panel.find_children("*", "Button", true, false).size() if panel != null else -1
	print("REWARD0_PANEL path=%s buttons=%d" % ["UI/RewardChoices" if panel != null else "missing", buttons])
	_check(panel != null and buttons == 6, "six real choice buttons")
	_check(gate != null and not bool(gate.get("gate_active")), "gate locked before choosing")
	if manager == null or gate == null:
		print("REWARD0_PROBE_FAIL checks=%d failures=%d" % [checks, failures])
		quit(1)
		return
	room.call("choose_reward", 0)
	for _frame: int in range(4):
		await process_frame
	_check(str(manager.get("phase")) == "skull_tutorial", "reward choice starts the skull tutorial")
	_check(not bool(gate.get("gate_active")), "gate stays locked while the tutorial plays")
	manager.call("_finish_story")
	for _frame: int in range(4):
		await process_frame
	_check(str(manager.get("phase")) == "playing", "tutorial finished back to playing")
	_check(bool(gate.get("gate_active")), "tutorial end opens the gate")
	print("REWARD0_PROBE_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)
