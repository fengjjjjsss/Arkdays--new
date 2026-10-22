extends "res://_tools/tests/support/test_harness.gd"
## ===== 关卡标题冻结期间的入房生命与护盾HUD回归 =====
## 等待autoload初始化后加载真实战斗房。
func _initialize() -> void:
	_run.call_deferred()

## 不手动刷新HUD，验证禁用物理处理期间首帧已经反映入房状态。
func _run() -> void:
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	root.get_node("GameState").set("squad_member_states", {"w": {"hp": 1.5, "shield": 0.0}, "kingslayer": {"hp": 2.0, "shield": 0.5}})
	change_scene_to_file("res://scene/floor1/floor1_4.tscn")
	await scene_changed
	for frame: int in range(8):
		await process_frame
	var ui: Node = current_scene.get_node("UI")
	var manager: Node = current_scene.get_node("MainlineSquad")
	_check(bool(ui.get("level_intro_playing")) and current_scene.process_mode == Node.PROCESS_MODE_DISABLED, "标题播放时房间物理处理禁用")
	var heart_rows: Array = manager.get("_heart_rows")
	var shield_rows: Array = manager.get("_shield_rows")
	_check(heart_rows[0][1].texture == manager.get("_half_heart") and heart_rows[0][2].modulate.a < 1.0, "标题冻结期间W立即显示半血与空心，不显示默认满血")
	_check(not shield_rows[0][0].visible and shield_rows[1][0].visible and not shield_rows[1][1].visible, "标题冻结期间按入房存档显示零盾和半盾")
	_check(shield_rows[1][0].texture is AtlasTexture, "标题期间半格护盾使用裁剪贴图")
	var audio: Node = root.get_node_or_null("AudioManager")
	if audio != null:
		for channel: Node in audio.find_children("*", "AudioStreamPlayer", true, false):
			channel.call("stop")
			channel.set("stream", null)
	current_scene.queue_free()
	await process_frame
	print("INTRO_HUD_%s checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	quit(0 if failures == 0 else 1)
