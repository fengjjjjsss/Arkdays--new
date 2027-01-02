## ===== 角色面板（按住 B）：autoload 挂载 / 开合稳定 / 未入队不留位 / 新布局内容 =====
## 运行: godot --headless --path . --script res://_tools/tests/ui/test_character_panel.gd
##
## 用户口径（2026-10-06 二次修订）：
##   * 面板是 autoload，**初始房（tutorial）就能看**，不依赖 UI 场景挂载；
##   * **按住期间一直显示**（轮询按键状态，不靠松开事件）；
##   * 没入队的角色**不留位置**（不显示"未入队"）；
##   * 每列 = 头像 + 角色名 + 五行两列属性 + 已获得效果（一个效果名一行、不带括号、没有就空白）。
extends "res://_tools/tests/support/test_harness.gd"

var gs: Node
var room: Node
var panel: Node


func _initialize() -> void:
	call_deferred("_run")


## 面板文本里所有 Label 的拼接（用来断言"面板里真的显示了这些内容"）。
func _panel_text() -> String:
	var parts: Array[String] = []
	for label: Node in panel.find_children("*", "Label", true, false):
		parts.append(str((label as Label).text))
	for button: Node in panel.find_children("*", "Button", true, false):
		parts.append(str((button as Button).text))
	return "\n".join(parts)


## 模拟"按住/松开"：面板改成逐帧轮询，所以这里直接驱动它的 _process。
func _hold(pressed: bool) -> void:
	Input.action_release("move_left")
	if pressed:
		Input.parse_input_event(_key(true))
	else:
		Input.parse_input_event(_key(false))
	await process_frame
	panel.call("_process", 0.01)
	await process_frame


func _key(pressed: bool) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = KEY_B
	event.keycode = KEY_B
	event.pressed = pressed
	return event


## 等房间白字标题播完（面板在标题期间按设计屏蔽；最多等 8 秒）。
func _wait_title_end() -> void:
	var deadline: int = Time.get_ticks_msec() + 8000
	while bool(panel.call("_title_playing")) and Time.get_ticks_msec() < deadline:
		await process_frame


## 把队伍/剧情冻结成测试基线（只留面板逻辑）。
func _freeze_room() -> void:
	var squad: Node = room.get_node_or_null("MainlineSquad")
	if squad == null:
		return
	squad.set_process(false)
	squad.set_physics_process(false)
	var dialogue: Node = squad.get("_dialogue")
	if dialogue != null:
		dialogue.set_process(false)
		for index: int in range(12):
			if not bool(dialogue.call("is_playing")):
				break
			dialogue.call("_process", 30.0)
	squad.set("cinematic", false)


func _run() -> void:
	await process_frame
	gs = root.get_node("GameState")
	gs.call("reset_run")

	## 1. autoload：初始房（tutorial）里就已经存在面板
	panel = root.get_node_or_null("CharacterPanel")
	_check(panel != null, "面板注册成 autoload（任何房间都在）")
	if panel == null:
		_finish()
		return
	change_scene_to_file("res://scene/tutorial.tscn")
	await scene_changed
	room = current_scene
	for index: int in range(6):
		await process_frame
	_check(bool(panel.call("is_open")) == false, "默认不显示面板")
	var body: Control = panel.get_node("CharacterPanelBody") as Control
	_check(body != null and not body.visible, "面板骨架默认隐藏")
	_check(panel.get_parent() == root, "面板挂在场景树根（不随房间销毁）")

	## 1b. 标题锁：初始房标题与开场对白期间（tutorial._intro_playing）按住 B 不打开
	_check(bool(room.get("_intro_playing")), "进房时初始房标题仍在播放")
	await _hold(true)
	_check(not bool(panel.call("is_open")) and not body.visible, "标题期间按住 B 不打开面板（标题锁）")
	await _hold(false)
	## 跳过标题与章首对白，回到可操作状态（面板逻辑与对白组件无关）
	room.set("_intro_playing", false)

	## 2. 初始房只有 W 入队：按住 B 打开，且**只有 W 一列**
	var paused_before: bool = paused
	await _hold(true)
	_check(bool(panel.call("is_open")) and body.visible, "按住 B 打开面板")
	_check(paused == paused_before, "面板不改变暂停状态（打开前 %s）" % str(paused_before))
	var roles_early: Array = panel.call("visible_roles")
	_check(roles_early == ["w"], "初始房只显示已入队的 W（实际 %s）" % str(roles_early))
	var text_early: String = _panel_text()
	_check(not text_early.contains("未入队"), "没有入队的角色不留占位、也不写未入队")
	_check(not text_early.contains("碎骨") and not text_early.contains("弑君者"), "未入队角色整列都不显示")
	## 十一个属性标签都在，且是"标签 + 数值"
	for key: String in ["hp", "shield_max", "defense", "capacity", "attack",
			"damage_scale", "fire_rate", "skill_cd", "crit_chance", "crit_damage", "magic_resistance"]:
		var text: String = str(panel.call("stat_text", "w", key))
		_check(text.length() > 0, "W 的 %s 有内容（%s）" % [key, text])
	_check(str(panel.call("stat_text", "w", "shield_max")).begins_with("护盾上限"), "属性行带中文标签")
	_check(str(panel.call("stat_text", "w", "crit_chance")).contains("%"), "暴击率按百分比显示")
	_check((panel.call("effect_texts", "w") as Array).is_empty(), "没有效果时效果区是空白")

	## 3. 按住不放：反复推进帧之后仍然是打开的（这是"按着 B 还会消失"的回归点）
	for index: int in range(30):
		await process_frame
		panel.call("_process", 0.01)
	_check(bool(panel.call("is_open")) and body.visible, "按住不放 30 帧后面板依然可见")
	await _hold(false)
	_check(not bool(panel.call("is_open")) and body.get_mouse_filter_with_override() == Control.MOUSE_FILTER_IGNORE, "松开 B 立即交还输入")
	await create_timer(0.15, true, false, true).timeout
	_check(not body.visible, "淡出后隐藏面板")

	## 4. 换到三人房：三列都显示，效果名一行一个且不带括号
	gs.set("kingslayer_unlocked", true)
	gs.set("skullshatterer_unlocked", true)
	change_scene_to_file("res://scene/floor2/floor2_reward1.tscn")
	await scene_changed
	room = current_scene
	for index: int in range(8):
		await process_frame
	## 战斗/奖励房的 UI 白字标题同样锁面板；等它真实播完再测内容
	await _hold(true)
	_check(not bool(panel.call("is_open")), "房间白字标题期间按住 B 不打开面板")
	await _hold(false)
	await _wait_title_end()
	_check(not bool(panel.call("_title_playing")), "房间标题已播完")
	_freeze_room()
	gs.call("grant_effect", "ks_attack_3")
	gs.call("grant_effect", "w_surprise")
	gs.call("grant_effect", "sk_bone_slash_1")
	await _hold(true)
	var roles: Array = panel.call("visible_roles")
	_check(roles.size() == 3, "三人房显示三列（实际 %s）" % str(roles))
	var text_open: String = _panel_text()
	_check(text_open.contains("W") and text_open.contains("弑君者") and text_open.contains("碎骨"),
		"三列都有角色名")
	_check(text_open.contains("攻击III"), "效果名显示为「攻击III」")
	_check(not text_open.contains("（") and not text_open.contains("）"), "效果名不带括号")
	_check(not text_open.contains("·"), "效果名不带项目符号")
	var ks_effects: Array = panel.call("effect_texts", "kingslayer")
	_check(ks_effects == ["攻击III"], "弑君者只有一个效果时就是一行「攻击III」（实际 %s）" % str(ks_effects))
	var w_effects: Array = panel.call("effect_texts", "w")
	_check(w_effects.has("惊喜I"), "W 的效果列表里有「惊喜I」")
	panel.call("show_effect_detail", "ks_attack", 3)
	_check(str(panel.call("detail_text")) == EffectCatalog.description_of("ks_attack", 3), "点击最高级词条说明与选择时一致")
	## 属性随效果成长：攻击III = +1.5，弑君者攻击力应大于 1
	var ks_attack: String = str(panel.call("stat_text", "kingslayer", "attack"))
	_check(ks_attack != "攻击力 1", "弑君者攻击力跟着效果变化（%s）" % ks_attack)
	_check(str(panel.call("stat_text", "skull", "damage_scale")).begins_with("攻击倍率"), "碎骨有攻击倍率行")

	## 5. 手柄 BACK 同样有效（先把键盘松开，否则 B 还按着会掩盖手柄状态）
	await _hold(false)
	_check(not bool(panel.call("is_open")), "先确认键盘已松开")
	Input.parse_input_event(_joy(true))
	await process_frame
	panel.call("_process", 0.01)
	_check(Input.is_joy_button_pressed(0, JOY_BUTTON_BACK), "headless 下 Input 能记录手柄 BACK 按下")
	_check(bool(panel.call("is_open")), "手柄 BACK 也能打开面板")
	Input.parse_input_event(_joy(false))
	await process_frame
	panel.call("_process", 0.01)
	_check(not bool(panel.call("is_open")), "手柄松手关闭面板")

	_finish()


func _joy(pressed: bool) -> InputEventJoypadButton:
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_BACK
	event.pressed = pressed
	return event


func _finish() -> void:
	gs.call("reset_run")
	if room != null:
		room.queue_free()
	await process_frame
	var audio: Node = root.get_node("AudioManager")
	for child: Node in audio.get_children():
		if child is AudioStreamPlayer:
			(child as AudioStreamPlayer).stop()
			(child as AudioStreamPlayer).stream = null
	await create_timer(0.3).timeout
	print("CHAR_PANEL_CHECKS=%d FAILURES=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)
