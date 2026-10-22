## ===== 三人队伍HUD机械核查：主控标记、每行储能格、倒地红闪、状态行 =====
## 运行: godot --headless --path . --script res://_tools/diagnostics/probe_party_hud.gd
## 只验证节点状态与逐帧更新，不声称"看起来好看"（观感由用户目视截图确认）。
extends SceneTree

var _checks: int = 0
var _failures: int = 0
var _room: Node = null
var _manager: Node = null

func _initialize() -> void:
	call_deferred("_run")

func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("PARTY_HUD_FAIL: " + label)

## 三人队章节房里的真实HUD。
func _run() -> void:
	var state: Node = root.get_node("GameState")
	state.call("reset_run")
	state.set("skullshatterer_unlocked", true)
	state.set("w_bomb_unlocked", true)
	_room = (load("res://scene/chapter3/chapter3_sandridge.tscn") as PackedScene).instantiate()
	root.add_child(_room)
	current_scene = _room
	await process_frame
	await physics_frame
	var spawner: Node = _room.get_node_or_null("WaveSpawner")
	if spawner != null:
		spawner.set("enabled", false)
		spawner.set_process(false)
		spawner.set_physics_process(false)
	_manager = _room.get_node("MainlineSquad")
	var members: Array = _manager.get("members")
	for member: Node in members:
		member.set_physics_process(false)
	for ai: Node in _manager.get("_ais"):
		ai.set_physics_process(false)
	for index: int in range(24):
		await physics_frame
	_check(members.size() == 3, "章三房载入三人队（实际 %d）" % members.size())

	var markers: Array = _manager.get("_markers")
	var overlays: Array = _manager.get("_downed_overlays")
	var skill_rows: Array = _manager.get("_skill_cells")
	_check(markers.size() == 3 and overlays.size() == 3 and skill_rows.size() == 3, "三人各有一份标记/红闪/储能格")
	_check((skill_rows[0] as Array).size() == 3, "每行预建到容量上限3格")

	var panel: Control = (_manager.get("_hud") as CanvasLayer).get_child(0) as Control
	## 用户要求去掉黑色底板：背景必须完全透明、无描边，但内边距要保留（否则布局会整体偏移）。
	var style: StyleBox = panel.get_theme_stylebox("panel")
	_check(style != null and style.bg_color.a <= 0.01, "队伍面板没有黑色底板（alpha=%.2f）" % (0.0 if style == null else style.bg_color.a))
	if style != null:
		var borders: float = style.border_width_left + style.border_width_top + style.border_width_right + style.border_width_bottom
		_check(borders <= 0.01, "底板描边也已去掉（合计 %.1f）" % borders)
		_check(is_equal_approx(style.content_margin_left, 16.0) and is_equal_approx(style.content_margin_top, 12.0)
				and is_equal_approx(style.content_margin_right, 16.0) and is_equal_approx(style.content_margin_bottom, 12.0),
				"内边距保持 16/12（HUD 位置不变）")
	_manager.call("_update_hud")
	var controlled: int = int(_manager.get("controlled_index"))
	var marker_ok: bool = true
	for index: int in range(markers.size()):
		var shown: bool = (markers[index] as TextureRect).modulate.a > 0.5
		if shown != (index == controlled):
			marker_ok = false
	_check(marker_ok, "只有主控行显示出三角标记")
	_check((markers[0] as TextureRect).texture != null, "标记用代码绘制的贴图而非 ▶ 字符")

	## 三个头像框左边缘必须一致：标记靠透明占位，不能靠隐藏（容器会跳过隐藏子节点）。
	var portraits_script: Script = load("res://scene/ui/squad_portraits.gd") as Script
	var portrait_size: int = int((portraits_script.get_script_constant_map() as Dictionary)["HUD_PORTRAIT_SIZE"])
	var portrait_boxes: Array = []
	for node: Node in (_manager.get("_hud") as CanvasLayer).get_child(0).find_children("*", "Control", true, false):
		if (node as Control).custom_minimum_size == Vector2(portrait_size, portrait_size):
			portrait_boxes.append(node)
	_check(portrait_boxes.size() == 3, "找到三个头像框（实际 %d）" % portrait_boxes.size())
	if portrait_boxes.size() == 3:
		var base_x: float = (portrait_boxes[0] as Control).position.x
		var aligned: bool = true
		for box: Node in portrait_boxes:
			if absf((box as Control).position.x - base_x) > 0.01:
				aligned = false
		_check(aligned, "三行头像左边缘对齐（x=%.1f）" % base_x)
	## 头像必须是"已在代码里缩到框内"的贴图，否则GPU最近邻采样会把大图糊成一片看不见。
	var portrait_ok: bool = true
	for member: Node in members:
		var texture: Texture2D = portraits_script.call("hud_portrait", str(member.get("role_id"))) as Texture2D
		if texture == null or texture.get_width() > portrait_size or texture.get_height() > portrait_size:
			portrait_ok = false
	_check(portrait_ok, "头像贴图都已缩到 %dpx 框内（1:1绘制）" % portrait_size)

	var capacity: int = int(state.call("get_skill_capacity"))
	var visible_cells: int = 0
	var cell_size: float = -1.0
	for node: Node in (skill_rows[0] as Array):
		if bool((node as TextureRect).visible):
			visible_cells += 1
		cell_size = (node as TextureRect).custom_minimum_size.x
	_check(visible_cells == capacity, "可见格数等于技能容量（%d）" % capacity)
	_check(cell_size >= 10.0, "储能格已加大（边长 %.0fpx）" % cell_size)

	## 归属正确性：分别设三个角色的储能，亮格数必须各随自身变化。
	members[0].set("bomb_cells", 1)
	members[1].set("dodge_charges", 0)
	members[2].set("grenade_charges", 2)
	_manager.call("_update_hud")
	var on_texture: Texture2D = _manager.get("_cell_on_texture")
	_check(_count_on(skill_rows[0] as Array, on_texture) == 1, "W行亮格数跟随 bomb_cells")
	_check(_count_on(skill_rows[1] as Array, on_texture) == 0, "弑君者行亮格数跟随 dodge_charges")
	_check(_count_on(skill_rows[2] as Array, on_texture) == 2, "碎骨行亮格数跟随 grenade_charges")

	## 台上强化：格子整排换成代码画的无限符号（不再依赖字体里不存在的 ∞）。
	var symbols: Array = _manager.get("_skill_infinity")
	_check(symbols.size() == 3, "每行都有一个无限符号节点")
	members[2].set("_infinite_grenades", true)
	_manager.call("_update_hud")
	var cells_hidden: bool = true
	for node: Node in (skill_rows[2] as Array):
		if bool((node as TextureRect).visible):
			cells_hidden = false
	_check(cells_hidden, "无限时隐藏格子")
	_check(bool((symbols[2] as TextureRect).visible), "碎骨无限时显示无限符号")
	_check(not bool((symbols[0] as TextureRect).visible) and not bool((symbols[1] as TextureRect).visible), "其他角色不显示无限符号")
	var infinity_texture: Texture2D = symbols[2].texture as Texture2D
	_check(infinity_texture != null and bool((symbols[2] as TextureRect).custom_minimum_size == Vector2(infinity_texture.get_width(), infinity_texture.get_height())),
			"无限符号贴图与控件框同尺寸（1:1）")
	members[2].set("_infinite_grenades", false)

	## 倒地：头像上覆盖半透明红，且透明度随帧相位闪烁。
	_check(not bool((overlays[1] as ColorRect).visible), "未倒地不显示红色覆盖")
	members[1].set("is_downed", true)
	_manager.set("_hud_time", 0.0)
	_manager.call("_update_hud")
	var first_alpha: float = (overlays[1] as ColorRect).color.a
	_check(bool((overlays[1] as ColorRect).visible), "倒地显示红色覆盖")
	_check((overlays[1] as ColorRect).color.r > 0.5 and first_alpha < 1.0, "覆盖为半透明红")
	_manager.set("_hud_time", 0.175)
	_manager.call("_update_hud")
	var second_alpha: float = (overlays[1] as ColorRect).color.a
	_check(absf(second_alpha - first_alpha) > 0.15, "红闪透明度随时间变化（%.2f→%.2f）" % [first_alpha, second_alpha])
	members[1].set("is_downed", false)
	_manager.set("_hud_time", 0.0)
	_manager.call("_update_hud")

	var state_label: Label = _manager.get("_state_label") as Label
	_check(state_label != null and state_label.text in ["紧密", "散开"], "状态行只留阵型（%s）" % ("" if state_label == null else state_label.text))
	_check(not str(state_label.text).contains("/") and not str(state_label.text).contains("榴弹"), "状态行不再出现次数与技能名")

	_room.queue_free()
	await process_frame
	await create_timer(0.2).timeout
	OS.delay_msec(200)
	await process_frame
	print("PARTY_HUD_%s checks=%d failures=%d" % ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)

## 数一行里使用"可用"贴图的格子。
func _count_on(row: Array, on_texture: Texture2D) -> int:
	var count: int = 0
	for node: Node in row:
		var icon: TextureRect = node as TextureRect
		if icon.visible and icon.texture == on_texture:
			count += 1
	return count
