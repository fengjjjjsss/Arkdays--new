## ===== Boss固定出口与开发直达的实际标签回归 =====
extends "res://_tools/tests/support/test_harness.gd"

## 延迟等待单例就绪。
func _initialize() -> void:
	_run.call_deferred()

## 保留实际失败。
## 按真实直达入口加载四层Boss前房，检查实际可见标签。
func _run() -> void:
	for path: String in ["res://scene/pompeii_reward.tscn","res://scene/floor2/floor2_reward2.tscn","res://scene/chapter3/chapter3_camp.tscn","res://scene/chapter4/chapter4_reward_3.tscn"]:
		root.get_node("GameState").call("reset_run")
		check(change_scene_to_file(path) == OK,"load "+path)
		await scene_changed
		for frame: int in range(12):
			await process_frame
		var room: Node = current_scene
		room.process_mode = Node.PROCESS_MODE_DISABLED
		var gate: Node = room.get_node("LevelGate")
		check((preload("res://scene/world/room_presentation.gd") as Script).is_boss_destination(str(gate.get("next_level_path"))),"actual destination is boss "+path)
		gate.call("activate")
		var label: Label = gate.get_node_or_null("RouteTitle") as Label
		if label == null:
			label = gate.get("_title_label") as Label
		check(label != null,"actual label exists "+path)
		if label != null:
			check(label.text == "险路恶敌" and label.visible,"actual label visible "+path)
		gate.call("deactivate")
		check(label != null and not label.visible,"inactive gate hides label "+path)
	current_scene.queue_free()
	await process_frame
	for channel: Node in root.get_node("AudioManager").get_children():
		if channel is AudioStreamPlayer:
			(channel as AudioStreamPlayer).stop()
			(channel as AudioStreamPlayer).stream = null
	await process_frame
	print("BOSS_GATE_LABELS checks=%d failures=%d" % [checks,failures])
	quit(1 if failures > 0 else 0)
