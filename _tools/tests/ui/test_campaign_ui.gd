## ===== 战役UI：右上货币、无鼠标交易、简洁搜刮与完成条时序 =====
extends "res://_tools/tests/support/test_harness.gd"
var _banner_cancelled: bool = false ## 换房取消必须唤醒等待方。

## 等autoload就绪后运行。
func _initialize() -> void:
	_run.call_deferred()

## 记录所有失败，不用崩溃中断后续检查。
## 原始键盘事件，避免直接调用按钮来冒充键盘验证。
func key(code: Key) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	return event

## 等待容器布局与物理节点就绪。
func settle() -> void:
	for frame: int in range(12):
		await process_frame

## 四种商店场景共用键盘入口，存款测试不操作真实永久文件。
func _run() -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	check(change_scene_to_file("res://scene/chapter4/chapter4_shop_floor1.tscn") == OK, "single shop loads")
	await scene_changed
	await settle()
	var stall: Node = current_scene.get_node("StockShelf/FieldStall")
	for piece: String in ["Awning","SpareRadio","FieldLamp","ShopMat"]:
		check(stall.has_node(piece), "merchant decoration " + piece)
	check(stall.find_children("*","CollisionObject2D",true,false).is_empty(), "stall decorations do not block the shop")
	var flow: Node = current_scene.get_node("EarlyFloorFlow")
	var ui: Node = flow.get("shop_ui")
	var actor: Node2D = current_scene.get_node("Player") as Node2D
	actor.set_physics_process(false)
	for prop_name: String in ["Merchant", "Counter", "StockShelf", "PiggyBank"]:
		var prop: Node2D = current_scene.get_node(prop_name) as Node2D
		actor.global_position = prop.global_position + Vector2(0, 20)
		await process_frame
		check(bool(ui.call("try_interact", key(KEY_E))), "E opens interaction at " + prop_name)
		check(str(ui.get("phase")) == ("bank" if prop_name == "PiggyBank" else "shop"), "correct keyboard page")
		check(paused, "menu owns pause")
		ui.call("_input", key(KEY_ESCAPE))
		if str(ui.get("phase")) != "closed":
			ui.call("_input", key(KEY_ESCAPE))
		check(str(ui.get("phase")) == "closed" and not paused, "Esc returns to room")
	actor.global_position = Vector2(20, 190)
	check(not bool(ui.call("try_interact", key(KEY_ENTER))), "far away cannot open shop")
	actor.global_position = current_scene.get_node("Counter").global_position + Vector2(0, 30)
	Input.parse_input_event(key(KEY_E))
	await process_frame
	check(str(ui.get("phase")) == "shop" and paused, "real E input dispatch opens menu")
	var released: InputEventKey = key(KEY_E)
	released.pressed = false
	Input.parse_input_event(released)
	Input.parse_input_event(key(KEY_ESCAPE))
	await process_frame
	check(str(ui.get("phase")) == "closed" and not paused, "real Esc input closes without pause menu")
	released = key(KEY_ESCAPE)
	released.pressed = false
	Input.parse_input_event(released)
	check(bool(ui.call("try_interact", key(KEY_ENTER))), "Enter opens at counter")
	await settle()
	for step: int in range(18):
		var focus: Control = root.gui_get_focus_owner()
		if focus is Button and focus.text == "存钱罐":
			break
		ui.call("_input", key(KEY_DOWN))
		await process_frame
	ui.call("_input", key(KEY_ENTER))
	check(str(ui.get("phase")) == "bank", "direction keys then Enter reach bank")
	var notes: Array[String] = []
	for child: Node in ui.get("_box").get_children():
		if child is Label:
			notes.append(child.text)
	check(notes == ["存钱可解锁更高商店等级。"], "bank has one concise note")

	ui.call("close_shop")
	var loot: Node = (load("res://scene/chapter4/chapter4_loot_ui.gd") as Script).new()
	loot.set("_room", current_scene)
	loot.set("room_key", "campaign-ui")
	current_scene.add_child(loot)
	var backend: Script = load("res://scene/chapter4/chapter4_rewards.gd")
	backend.call("ensure_loot", "campaign-ui", "extreme", 0, 0, 42)
	check(not loot.has_method("show_collection"), "collection only in B panel")
	# 自动加载可能恢复全屏偏好，仅让这个测试进程回到窗口模式，不写玩家设置。
	if DisplayServer.get_name() != "headless":
		print("UI_WINDOW initial_mode=", root.mode, " initial_size=", DisplayServer.window_get_size())
		root.mode = Window.MODE_WINDOWED
		await settle()
	for dimensions: Vector2i in [Vector2i(1152, 648), Vector2i(960, 540)]:
		if DisplayServer.get_name() != "headless":
			root.size = dimensions
			await create_timer(0.15, true, false, true).timeout
		else:
			root.size = dimensions
		loot.call("show_loot")
		await settle()
		var money: Control = loot.get("_money")
		var plate: PanelContainer = money.get_parent().get_parent() as PanelContainer
		var backing: StyleBoxFlat = plate.get_theme_stylebox("panel") as StyleBoxFlat
		check(backing.bg_color.a >= 0.8 and backing.bg_color.get_luminance() < 0.15, "currency readable on sand")
		check(plate.get_global_rect().encloses(money.get_global_rect()), "currency backing encloses full amount")
		var rect: Rect2 = money.get_global_rect()
		var viewport_size: Vector2 = root.get_visible_rect().size
		if DisplayServer.get_name() != "headless":
			check(DisplayServer.window_get_size() == dimensions, "native window size actually changed")
			check(viewport_size == Vector2(1152, 648), "fixed logical canvas retained")

		print("UI_BOUNDS requested=%s native=%s canvas=%s money=%s" % [dimensions, DisplayServer.window_get_size(), viewport_size, rect])
		check(rect.position.x > viewport_size.x * 0.75 and rect.end.x <= viewport_size.x, "currency at top right")
		check(rect.position.y < 45, "currency at top edge")
		var panel: Control = loot.get("_panel")
		check(panel.size.y < 480, "loot panel shorter")
		check(root.get_visible_rect().encloses(panel.get_global_rect()), "loot fits viewport")
		check(not bool(loot.get("_subtitle").visible), "no verbose loot subtitle")
		loot.call("close_loot")
		loot.call("_input", key(KEY_TAB))
		check(str(loot.get("phase")) == "list", "Tab reopens loot")
		loot.call("close_loot")
	var previous_mode: int = current_scene.process_mode
	(load("res://scene/ui/completion_banner.gd") as Script).call("play_once", current_scene)
	await process_frame
	var banner: Node = current_scene.get_node_or_null("MissionComplete")
	check(banner != null and current_scene.process_mode == previous_mode, "clear feedback keeps the room running")
	check(banner.has_node("ClearSeal") and banner.find_children("*", "Label", true, false).is_empty(), "clear seal is graphical")
	paused = true
	var elapsed: float = float(banner.get("_elapsed"))
	await process_frame
	await process_frame
	check(is_equal_approx(elapsed, float(banner.get("_elapsed"))), "pause menu delays loot presentation")
	paused = false
	var deadline: int = Time.get_ticks_msec() + 2000
	while current_scene.get_node_or_null("MissionComplete") != null and Time.get_ticks_msec() < deadline:
		await process_frame
	check(current_scene.get_node_or_null("MissionComplete") == null and current_scene.process_mode == previous_mode, "banner restores original room mode")
	var character: Node = root.get_node("CharacterPanel")
	## 面板按设计在房间白字标题期间屏蔽，等标题真实播完再验证
	deadline = Time.get_ticks_msec() + 8000
	while bool(character.call("_title_playing")) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not bool(character.call("_title_playing")), "room title finished before B panel check")
	character.set_process(false)
	state.set("collectibles", {"C001": 1})
	character.call("_open")
	await settle()

	check(bool(character.call("is_open")), "B panel remains visible for verification")
	character.call("_close")
	character.set_process(true)
	current_scene.queue_free()
	current_scene = null
	var transient: Node2D = Node2D.new()
	root.add_child(transient)
	cancel_banner(transient)
	await process_frame
	transient.queue_free()
	await settle()
	check(_banner_cancelled and not paused, "changing room cancels banner without a dangling wait or pause")
	await release_test_audio(self)
	print("CAMPAIGN_UI checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 换房时完成条退出信号也能结束原等待协程。
func cancel_banner(room: Node) -> void:
	await (load("res://scene/ui/completion_banner.gd") as Script).call("play_once", room)
	_banner_cancelled = true
