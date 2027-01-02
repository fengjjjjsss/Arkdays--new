## ===== 第四章门盾与单一波次HUD真实场景回归 =====
extends "res://_tools/tests/support/test_harness.gd"

## 等待autoload完成，避免脚本编译依赖进入未初始化单例。
func _initialize() -> void:
	_run.call_deferred()

## 保留失败标签，所有检查实际执行。
## 装载现行地图，冻结战场避免无关战斗和音频。
func _fixture(path: String) -> Node2D:
	root.get_node("GameState").reset_run()
	var room: Node2D = (load(path) as PackedScene).instantiate() as Node2D
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	current_scene = room
	await process_frame
	await physics_frame
	await process_frame
	await process_frame
	return room

## 普通关与Boss关保持统一位置，逐波核对亮格，不出现波次文字。
func _wave_checks(room: Node2D, total: int) -> void:
	var ui: Node = room.get_node("UI")
	var battle: Node = room.get_node("WaveSpawner")
	var label: Label = ui.get("_wave_label") as Label
	var orders: Control = room.find_child("FormationOrders", true, false) as Control
	for index: int in [0, maxi(total - 1, 0), total]:
		battle.set("_current_wave_index", index)
		ui.call("_refresh_objective")
		_check(label.text.is_empty() and ui.get("_wave_counts") == Vector2i(mini(index + 1, total), total), "wave pips " + str(total) + ":" + str(index))
		_check(orders != null and label.visible and label.position.y >= 110.0 and label.position.y > orders.get_global_rect().end.y
			and is_equal_approx(label.position.x - 3.0, orders.global_position.x), "wave background aligns below formation orders")
	battle.set("completed", true)
	ui.call("_refresh_objective")
	_check(label.text.is_empty() and ui.get("_wave_counts") == Vector2i(total, total), "completion preserves final pip")

## 两种门技能仍各自保留其状态；封锁无计时，夺门警告保留计时。
func _gate_checks(room: Node2D) -> void:
	var battle: Node = room.get_node("WaveSpawner")
	battle.set("completed", false)
	battle.set("_current_wave_index", -1)
	var source: Node = Node2D.new()
	room.add_child(source)
	var door: Node = room.get("door_list")[0] as Node
	door.call("lock_capture", source, 10.0)
	_check(door.find_children("*", "Label", true, false).is_empty(), "gate uses graphic feedback only")
	var state: Dictionary = door.call("gate_fx_state")
	_check((state["locks"] as Array).size() == 1 and (state["warnings"] as Array).is_empty(), "independent lock state remains active")
	var fx: Node2D = door.get("_gate_fx") as Node2D
	_check(fx.visible, "shield visible while locked")
	door.call("advance_capture_locks", 2.0)
	_check(fx.visible and door.find_children("*", "Label", true, false).is_empty(), "elapsed lock never displays seconds")
	door.call("set_boss_warning", source, 3.0)
	_check(is_equal_approx(float(door.call("gate_fx_state")["warnings"][0]["left"]), 3.0) and fx.visible, "recapture warning countdown preserved")
	door.call("cancel_boss_effects", source)
	_check(not fx.visible and not door.call("capture_is_locked"), "source cancellation removes shield")
	if OS.get_cmdline_user_args().has("--gpu"):
		await _render_lock()

## 独立透明画布绘制护盾；同呼吸相位的不同剩余时长必须逐像素相同。
func _render_lock() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(180,80)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var fx: Node2D = (load("res://scene/chapter4/chapter4_gate_fx.gd") as Script).new() as Node2D
	viewport.add_child(fx)
	fx.position = Vector2(90,40)
	var warnings: Array[Dictionary] = []
	var locks: Array[Dictionary] = [{"left":10.0,"duration":10.0}]
	fx.call("set_gate_state", 8, warnings, locks)
	fx.set_process(false)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var first: Image = viewport.get_texture().get_image()
	locks = [{"left":1.0,"duration":10.0}]
	fx.call("set_gate_state",8,warnings,locks)
	fx.set_process(false)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var last: Image = viewport.get_texture().get_image()
	_check(first.get_data() == last.get_data(), "shield pixels do not encode lock countdown")
	_check(first.get_used_rect().size.x >= 128 and first.get_used_rect().size.y >= 30, "shield spans whole eight-leaf gate")
	viewport.queue_free()
	await process_frame

## 普通、隐藏和终战房均实加载，结尾释放音频混音引用。
func _run() -> void:
	var paths: Array[String] = ["res://scene/chapter4/chapter4_boss.tscn", "res://scene/chapter4/chapter4_hidden.tscn", "res://scene/chapter4/chapter4_normal_1.tscn"]
	for path: String in paths:
		var room: Node2D = await _fixture(path)
		var battle: Node = room.get_node("WaveSpawner")
		var total: int = 1 if path.contains("hidden") else (battle.get("room_waves") as Array).size()
		_wave_checks(room,total)
		if path.contains("boss"):
			await _gate_checks(room)
		room.queue_free()
		await process_frame
		await process_frame
	for child: Node in root.get_node("AudioManager").get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	OS.delay_msec(200)
	await create_timer(0.1).timeout
	print("CHAPTER4_GATE_UI checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
