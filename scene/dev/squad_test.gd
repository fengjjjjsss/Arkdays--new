extends Node2D

## ===== 双人手感测试：复用第一关地图，不接入正式进度 =====
@export var skull_training: bool = false ## 三人测试独立开关，不写正式进度。
var _half_heart: Texture2D = null
const PORTRAITS: Script = preload("res://scene/ui/squad_portraits.gd")
const HUD_ICONS: Script = preload("res://scene/ui/squad_hud_icons.gd")
const RESCUE_DURATION: float = 3.5
const RESCUE_DECAY_DELAY: float = 2.0
const RESCUE_DECAY_RATE: float = 0.2
const RESCUE_SEGMENTS: int = 2 ## 救援条分段数；已完成的段不受离开衰减影响。
var members: Array[Node] = []
var controlled_index: int = 0
var rescue_progress: float = 0.0
var failed: bool = false
var _encounter_active: bool = false
var _member_markers: Array[TextureRect] = [] ## 主控三角（字体没有 ▶ 字形，代码画）。
var _member_overlays: Array[ColorRect] = [] ## 倒地时头像上的半透明红，逐帧闪烁。
var _member_cells: Array = [] ## 每人自己的技能储能格。
var _member_infinity: Array[TextureRect] = [] ## 无限库存的符号，与格子互斥。
var _hud_time: float = 0.0 ## 倒地红闪相位。
var _member_hearts: Array[Array] = []
var _member_shields: Array[Array] = []
var _status: Label
var _notice: Label
var _notice_time: float = 0.0
var _ais: Array[Node] = []
var _rescue_states: Dictionary = {} ## 每名倒地成员独立记录进度秒数与中断时长。
var _downed_bounds: Dictionary = {} ## 静态倒地帧真实透明边界。
var _overlay: Node2D = null ## 地面上方的标记层，避免进度条被瓦片遮挡。

## 仅提取现有地图的瓦片与边界，避免原波次/UI启动。
func _ready() -> void:
	var map: Node = load("res://scene/floor1/floor1_0.tscn").instantiate()
	for child_name: String in ["GroundTileMapLayer", "OverLayTileMapLayer", "WorldBounds"]:
		var geometry: Node = map.get_node(child_name)
		map.remove_child(geometry)
		geometry.owner = null
		add_child(geometry)
	map.free()
	var camera: Camera2D = Camera2D.new()
	camera.position = Vector2(154, 96)
	camera.zoom = Vector2(2.5, 2.5)
	add_child(camera)
	_make_member("w", Vector2(96, 104))
	_make_member("kingslayer", Vector2(128, 104))
	if skull_training:
		_make_member("skullshatterer", Vector2(160, 104))
		load("res://scene/world/tactical_platform.gd").install_training(self)
	_build_control_marker()
	_overlay = Node2D.new()
	_overlay.z_index = 10
	_overlay.draw.connect(_draw_markers)
	add_child(_overlay)
	_build_hud()
	_select_member(0)
	_show_notice("三人训练：Q切碎骨，靠近高台按空格，台上WASD瞄准，普通E榴弹、强化自动炮击。" if skull_training else "双人训练开始：W 远程掩护，弑君者近战突击。")

## 每人独立持有角色与托管实例。
func _make_member(role: String, point: Vector2) -> void:
	var actor: Node2D = load("res://scene/player.tscn").instantiate() as Node2D
	actor.set_script(load("res://scene/actors/skull_actor.gd" if role == "skullshatterer" else "res://scene/actors/squad_actor.gd"))
	actor.set("role_id", role)
	actor.set("squad_manager", self)
	actor.position = point
	actor.name = "W" if role == "w" else "Kingslayer" if role == "kingslayer" else "Skullshatterer"
	add_child(actor)
	members.append(actor)
	actor.connect("member_downed", _on_member_downed)
	var ai_path: String = "res://scene/squad/kingslayer_ai.gd" if role == "kingslayer" else "res://scene/squad/skull_ai.gd" if role == "skullshatterer" else "res://scene/squad/squad_ai.gd"
	var ai: Node = load(ai_path).new()
	ai.set("target_body", actor)
	ai.set("squad_manager", self)
	add_child(ai)
	_ais.append(ai)

## 支援者查询只返回另一名成员。
func get_partner(member: Node) -> Node:
	var best: Node2D = null
	var best_score: float = INF
	for candidate: Node in members:
		if candidate == member:
			continue
		var body: Node2D = candidate as Node2D
		var score: float = (member as Node2D).global_position.distance_to(body.global_position)
		if bool(candidate.get("is_downed")):
			score -= 10000.0
		elif candidate == members[controlled_index]:
			score -= 1000.0
		if score < best_score:
			best = body
			best_score = score
	return best

## 队友序号排除主控，左右槽保持分离；停步后沿用最后行军方向。
func get_follow_goal(member: Node2D) -> Vector2:
	if members.is_empty():
		return member.global_position
	var leader: Node2D = members[controlled_index] as Node2D
	var direction: Vector2 = leader.get("velocity") as Vector2
	if direction.length() >= 1.0:
		direction = direction.normalized()
		set_meta(&"follow_heading", direction)
	else:
		direction = get_meta(&"follow_heading", Vector2.DOWN) as Vector2
	var slot: int = 0
	for candidate: Node in members:
		if candidate == leader:
			continue
		if candidate == member:
			break
		slot += 1
	var back: float = 40.0
	var lateral: float = 24.0 if members.size() > 2 else 0.0
	var side: float = -1.0 if slot % 2 == 0 else 1.0
	return leader.global_position - direction * back + direction.orthogonal() * side * lateral

## 切换时清空旧托管指令，角色资源保持在原节点。
func _select_member(index: int) -> void:
	controlled_index = index
	for i: int in range(members.size()):
		members[i].set("is_controlled", i == index)
		members[i].set("ai_move_input", Vector2.ZERO)
		members[i].set("ai_shoot_input", Vector2.ZERO)
	_overlay.queue_redraw()

## Q仅切换至存活队员。
func switch_control() -> void:
	if failed:
		return
	for step: int in range(1, members.size()):
		var next: int = (controlled_index + step) % members.size()
		if not members[next].get("is_downed"):
			_select_member(next)
			return

## 按键与按钮共用测试操作，不影响主游戏按键表。
func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.is_pressed() or event.is_echo():
		return
	var key: InputEventKey = event as InputEventKey
	match key.physical_keycode:
		KEY_Q: switch_control()
		KEY_T: spawn_encounter()
		KEY_B: spawn_spiral()
		KEY_V: spawn_attack_pickup("res://resources/pickups/pickup_rapid.tres")
		KEY_G: spawn_attack_pickup("res://resources/pickups/pickup_pierce.tres")
		KEY_K: members[controlled_index].call("force_down")
		KEY_R: reset_room()
		KEY_C: clear_encounter()

## 救援读条不限制操作；清房与队伍失败独立判定。
func _physics_process(delta: float) -> void:
	if members.size() < 2:
		return
	_notice_time = maxf(_notice_time - delta, 0.0)
	for member: Node in members:
		member.set("is_rescuing", false)
	if not failed:
		_update_rescue(delta)
		if _encounter_active and _living_enemies() == 0:
			_encounter_active = false
			for member: Node in members:
				if member.get("is_downed"):
					member.call("revive")
			_rescue_states.clear()
			rescue_progress = 0.0
			_show_notice("房间清空！倒地队员已以 1 点生命恢复。")
	_hud_time += delta
	_update_hud()
	_overlay.queue_redraw()

## 倒地者24px内即救援3.5秒，不限制操作；离开保留2秒后按每秒20%最大进度连续衰减，最多退到已完成段的末端。
func _update_rescue(delta: float) -> void:
	rescue_progress = 0.0
	for member: Node in members:
		var key: int = member.get_instance_id()
		if not member.get("is_downed"):
			_rescue_states.erase(key)
			continue
		var down: Node2D = member as Node2D
		var helper: Node2D = null
		for candidate: Node in members:
			if candidate == member or candidate.get("is_downed") or candidate.get("is_elevated") == true:
				continue
			var candidate_body: Node2D = candidate as Node2D
			if candidate_body.global_position.distance_to(down.global_position) <= 24.0:
				helper = candidate_body
				break
		var state: Dictionary = _rescue_states.get(key, {"progress": 0.0, "away": 0.0})
		if helper != null:
			helper.set("is_rescuing", true)
			state["away"] = 0.0
			state["progress"] = minf(RESCUE_DURATION, float(state["progress"]) + delta)
			if float(state["progress"]) >= RESCUE_DURATION:
				down.call("revive")
				_rescue_states.erase(key)
				_show_notice("救援完成：%s 以 1 点生命站起。" % down.get("display_name"))
				continue
		else:
			var previous: float = float(state["away"])
			var away: float = previous + delta
			var decay_time: float = maxf(away - RESCUE_DECAY_DELAY, 0.0) - maxf(previous - RESCUE_DECAY_DELAY, 0.0)
			state["away"] = away
			## 已填满的段锁定，衰减只扣当前未满的一段。
			var kept: float = rescue_segment_floor(float(state["progress"]), RESCUE_DURATION)
			state["progress"] = maxf(kept, float(state["progress"]) - RESCUE_DURATION * RESCUE_DECAY_RATE * decay_time)
		_rescue_states[key] = state
		rescue_progress = maxf(rescue_progress, float(state["progress"]))

## 已完成段对应的进度下限：救援时长等分为RESCUE_SEGMENTS段，满段向下取整（留浮点余量，且不超过当前进度）。
static func rescue_segment_floor(progress: float, duration: float) -> float:
	var segment: float = duration / float(RESCUE_SEGMENTS)
	return minf(progress, floorf(progress / segment + 0.0001) * segment)

## 自动将主控交给幸存者，两人倒地才失败。
func _on_member_downed(member: Node) -> void:
	_rescue_states[member.get_instance_id()] = {"progress": 0.0, "away": 0.0}
	if members.all(func(actor: Node) -> bool: return bool(actor.get("is_downed"))):
		failed = true
		for actor: Node in members:
			actor.set("is_controlled", false)
		for ai: Node in _ais:
			ai.set("enabled", false)
		for enemy: Node in get_tree().get_nodes_in_group(&"enemy"):
			enemy.set_physics_process(false)
		_show_notice("全体队员均倒地，训练失败。按 R 重试。")
	elif members[controlled_index] == member:
		for candidate: Node in members:
			if not candidate.get("is_downed"):
				_select_member(members.find(candidate))
				break
		_show_notice("主控已交给幸存者。靠近并停留即可救援。")

## 生成三名追击虫，配置副本避免改动正式资源。
func spawn_encounter() -> void:
	if failed or _encounter_active:
		return
	_encounter_active = true
	for point: Vector2 in [Vector2(104, 24), Vector2(200, 88), Vector2(104, 168)]:
		var enemy: Node2D = load("res://resources/enemies/common/enemy_basic.tscn").instantiate() as Node2D
		var config_copy: Resource = enemy.get("config").duplicate()
		enemy.set_script(load("res://scene/dev/squad_test_enemy.gd"))
		config_copy.set("move_speed", 38.0)
		config_copy.set("pickup_drop_chance", 0.0)
		enemy.set("config", config_copy)
		enemy.position = point
		add_child(enemy)
	_show_notice("敌人来袭：试试 W 掩护、弑君者贴近挥刀。")

## 在主控附近放置现有状态强化道具，拾取者决定强化效果。
func spawn_spiral() -> void:
	if failed:
		return
	var pickup: Node2D = load("res://scene/pickup.tscn").instantiate() as Node2D
	pickup.set_script(load("res://scene/dev/squad_test_pickup.gd"))
	pickup.set("config", load("res://resources/pickups/pickup_spiral.tres"))
	pickup.position = (members[controlled_index] as Node2D).position + Vector2(0, 18)
	add_child(pickup)
	_show_notice("状态强化道具：W 获得浮游炮，弑君者黑雾冲刺，碎骨榴弹强化。")

## 调试清房只释放训练场敌人，触发下一帧清房救援。
func clear_encounter() -> void:
	for enemy: Node in get_tree().get_nodes_in_group(&"enemy"):
		enemy.queue_free()

## 重试不重载主游戏存档，恢复双人生命与储能。
func reset_room() -> void:
	for group: StringName in [&"enemy", &"bullet", &"pickup", &"skull_grenade"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			node.queue_free()
	failed = false
	_encounter_active = false
	rescue_progress = 0.0
	_rescue_states.clear()
	for i: int in range(members.size()):
		members[i].call("reset_member")
		members[i].set_physics_process(true)
		(members[i] as Node2D).position = Vector2(96 + 32 * i, 104)
		_ais[i].set("enabled", true)
		if _ais[i].has_method("reset_brain"):
			_ais[i].call("reset_brain")
	_select_member(0)
	_show_notice("已重置训练。按 T 开始一轮战斗。")

## 死亡动画中的敌人不阻塞清房。
func _living_enemies() -> int:
	var count: int = 0
	for enemy: Node in get_tree().get_nodes_in_group(&"enemy"):
		if not enemy.get("is_dead"):
			count += 1
	return count

## 紧凑队伍HUD使用现有站立帧作头像，辅助说明可展开。
func _build_hud() -> void:
	_half_heart = _make_half_heart()
	var canvas: CanvasLayer = CanvasLayer.new()
	canvas.name = "SquadHUD"
	add_child(canvas)
	var panel: PanelContainer = PanelContainer.new()
	panel.position = Vector2(12, 12)
	panel.custom_minimum_size = Vector2(220, 0)
	panel.theme = load("res://resources/ui/floor2_shared_theme.tres") as Theme
	canvas.add_child(panel)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)
	for member: Node in members:
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		box.add_child(row)
		var marker: TextureRect = TextureRect.new()
		marker.texture = HUD_ICONS.marker()
		marker.custom_minimum_size = HUD_ICONS.MARKER_SIZE
		marker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		marker.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		marker.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		marker.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		marker.modulate = Color(1, 1, 1, 0) ## 透明占位：隐藏会让容器跳过它、头像错位
		row.add_child(marker)
		_member_markers.append(marker)
		var portrait_box: Control = Control.new()
		portrait_box.custom_minimum_size = Vector2(PORTRAITS.HUD_PORTRAIT_SIZE, PORTRAITS.HUD_PORTRAIT_SIZE)
		portrait_box.clip_contents = true
		portrait_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(portrait_box)
		var portrait: TextureRect = TextureRect.new()
		portrait.texture = PORTRAITS.hud_portrait(str(member.get("role_id")))
		portrait.size = Vector2(PORTRAITS.HUD_PORTRAIT_SIZE, PORTRAITS.HUD_PORTRAIT_SIZE)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED ## 贴图已按框缩好，1:1绘制
		portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		portrait_box.add_child(portrait)
		var overlay: ColorRect = ColorRect.new()
		overlay.color = Color(0.85, 0.1, 0.08, 0.5)
		overlay.size = Vector2(PORTRAITS.HUD_PORTRAIT_SIZE, PORTRAITS.HUD_PORTRAIT_SIZE)
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.visible = false
		portrait_box.add_child(overlay)
		_member_overlays.append(overlay)
		var details: VBoxContainer = VBoxContainer.new()
		details.custom_minimum_size.x = 110 ## 只放宽到心/盾四格所需，不写名字后不需要166
		details.add_theme_constant_override("separation", 0)
		row.add_child(details)
		var icons: HBoxContainer = HBoxContainer.new()
		icons.add_theme_constant_override("separation", 3)
		details.add_child(icons)
		var hearts: Array = []
		var shields: Array = []
		for index: int in range(int(member.get("max_hp"))):
			hearts.append(_health_icon(icons, preload("res://resources/texture/heart.png")))
		for index: int in range(Player.MAX_SHIELD_CELLS):
			shields.append(_health_icon(icons, preload("res://resources/texture/def.png")))
		_member_hearts.append(hearts)
		_member_shields.append(shields)
		_member_cells.append(_build_skill_cells(row))
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 12)
	box.add_child(_status)
	var toggle: Button = Button.new()
	toggle.text = "训练操作 ▾"
	toggle.add_theme_font_size_override("font_size", 12)
	toggle.focus_mode = Control.FOCUS_NONE
	box.add_child(toggle)
	var help: Label = Label.new()
	help.text = "WASD移动 / 方向键攻击 / 空格或E翻滚\nQ切换 · T敌人 · B状态强化\nV刀圈/速射 · G刺击/穿甲\nK倒地 · C清房 · R重试\n靠近倒地队员并停留救援" + ("\n碎骨：空格上下台（8秒CD） · E榴弹（强化自动）\n高台WASD准心 / 方向键八向射击" if skull_training else "")
	help.add_theme_font_size_override("font_size", 12)
	help.hide()
	box.add_child(help)
	toggle.pressed.connect(func() -> void: help.visible = not help.visible)
	_notice = Label.new()
	_notice.position = Vector2(12, 610)
	_notice.size = Vector2(700, 30)
	_notice.add_theme_font_size_override("font_size", 14)
	_notice.theme = panel.theme
	canvas.add_child(_notice)

## 每人一行右侧的储能格与无限符号（与主线队伍HUD同一套图标）。
func _build_skill_cells(parent: Control) -> Array[TextureRect]:
	var cells_box: HBoxContainer = HBoxContainer.new()
	cells_box.add_theme_constant_override("separation", 2)
	parent.add_child(cells_box)
	var cells: Array[TextureRect] = []
	for index: int in range(3):
		var cell: TextureRect = TextureRect.new()
		cell.texture = HUD_ICONS.cell(false)
		cell.custom_minimum_size = Vector2(HUD_ICONS.CELL_SIZE, HUD_ICONS.CELL_SIZE)
		cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cell.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		cell.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		cell.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		cell.visible = false
		cells_box.add_child(cell)
		cells.append(cell)
	var symbol: TextureRect = TextureRect.new()
	symbol.texture = HUD_ICONS.infinity()
	symbol.custom_minimum_size = HUD_ICONS.INFINITY_SIZE
	symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	symbol.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	symbol.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	symbol.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	symbol.visible = false
	cells_box.add_child(symbol)
	_member_infinity.append(symbol)
	return cells

## 储能格：实心=可用、空心=已用；碎骨台上无限库存改显示无限符号。
func _update_skill_cells(index: int, capacity: int) -> void:
	var member: Node = members[index]
	var cells: Array = _member_cells[index]
	var symbol: TextureRect = _member_infinity[index]
	var current: int = 0
	var infinite: bool = false
	match str(member.get("role_id")):
		"kingslayer":
			current = int(member.get("dodge_charges"))
		"skullshatterer":
			current = int(member.get("grenade_charges"))
			infinite = bool(member.get("_infinite_grenades"))
		_:
			current = int(member.get("bomb_cells"))
	symbol.visible = infinite
	for cell: int in range(cells.size()):
		var icon: TextureRect = cells[cell] as TextureRect
		icon.visible = not infinite and cell < capacity
		icon.texture = HUD_ICONS.cell(cell < current)

## 头像、心盾、储能格与倒地红闪；不再写名字与次数文字。
func _update_hud() -> void:
	var blink: float = 0.28 + 0.42 * (0.5 + 0.5 * sin(_hud_time * TAU / 0.7))
	for i: int in range(members.size()):
		var member: Node = members[i]
		## 技能储存是每角色的效果（扩容）
		var capacity: int = GameState.get_skill_capacity(GameState.role_of(member))
		_member_markers[i].modulate = Color.WHITE if bool(member.get("is_controlled")) else Color(1, 1, 1, 0)
		for index: int in range(_member_hearts[i].size()):
			_update_heart(_member_hearts[i][index] as TextureRect, float(member.get("current_hp")) - float(index))
		for index: int in range(_member_shields[i].size()):
			(_member_shields[i][index] as TextureRect).visible = index < int(ceilf(float(member.get("shield_cells"))))
		var downed: bool = bool(member.get("is_downed"))
		var overlay: ColorRect = _member_overlays[i]
		overlay.visible = downed
		overlay.color = Color(0.85, 0.1, 0.08, blink)
		_update_skill_cells(i, capacity)
	var king: Node = members[1]
	_status.text = ""
	if float(king.get("sprint_time_left")) > 0.0:
		_status.text = "强化%.1fs" % float(king.get("sprint_time_left"))
	if float(king.get("attack_override_left")) > 0.0:
		_status.text += " · %s%.1fs" % ["刀圈" if int(king.get("attack_override")) == 1 else "刺击", float(king.get("attack_override_left"))]
	if skull_training:
		var skull: Node = members[2]
		_status.text += "\n碎骨 %s · 上下台 %.1fs" % ["高台" if bool(skull.get("is_elevated")) else "地面", float(skull.get("mount_cooldown"))]
	if _notice_time <= 0.0:
		_notice.text = ""
## 临时提示固定显示6秒。
func _show_notice(message: String) -> void:
	_notice.text = message
	_notice_time = 6.0

## 读条比倒地身体左右各长2px，位于实际可见身体底部下方3px。
func _rescue_bar_rect(member: Node) -> Rect2:
	var sprite: AnimatedSprite2D = member.get("body_sprite") as AnimatedSprite2D
	var key: int = member.get_instance_id()
	if not _downed_bounds.has(key):
		var texture: Texture2D = sprite.sprite_frames.get_frame_texture(&"downed", 0)
		var bounds: Rect2i = texture.get_image().get_used_rect()
		_downed_bounds[key] = Rect2(Vector2(bounds.position) - texture.get_size() * 0.5, Vector2(bounds.size))
	var visible: Rect2 = _downed_bounds[key]
	var origin: Vector2 = (member as Node2D).position + sprite.position + visible.position * sprite.scale
	var size_value: Vector2 = visible.size * sprite.scale
	return Rect2(origin + Vector2(-2.0, size_value.y + 3.0), Vector2(size_value.x + 4.0, 2.0))

## 通过独立标记层绘制，始终盖在地面之上并跟随倒地身体。
func _draw_markers() -> void:
	if members.size() < 2:
		return
	for member: Node in members:
		if member.get("is_downed"):
			var bar: Rect2 = _rescue_bar_rect(member)
			var state: Dictionary = _rescue_states.get(member.get_instance_id(), {"progress": 0.0})
			var fraction: float = clampf(float(state["progress"]) / RESCUE_DURATION, 0.0, 1.0)
			_overlay.draw_rect(bar.grow(1.0), Color(0.04, 0.04, 0.06))
			_overlay.draw_rect(bar, Color(0.19, 0.19, 0.24))
			_overlay.draw_rect(Rect2(bar.position, Vector2(bar.size.x * fraction, bar.size.y)), Color(0.3, 0.9, 0.6))
			## 段间1px深色分隔线，标出已完成后不再衰减的段。
			for cut: int in range(1, RESCUE_SEGMENTS):
				_overlay.draw_rect(Rect2(Vector2(roundf(bar.position.x + bar.size.x * float(cut) / float(RESCUE_SEGMENTS)), bar.position.y), Vector2(1, bar.size.y)), Color(0.04, 0.04, 0.06))

## 复用原HUD心与盾贴图，每格18px并保持像素边缘清晰。
func _health_icon(parent: HBoxContainer, texture: Texture2D) -> TextureRect:
	var icon: TextureRect = TextureRect.new()
	icon.texture = texture
	icon.custom_minimum_size = Vector2(18, 18)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	parent.add_child(icon)
	return icon

## 双人原型手动生成角色特化道具，实战实验室仍保留原四种掉落池。
func spawn_attack_pickup(config_path: String) -> void:
	if failed:
		return
	var pickup: Pickup = load("res://scene/pickup.tscn").instantiate() as Pickup
	pickup.config = load(config_path) as PickupConfig
	pickup.position = (members[controlled_index] as Node2D).position + Vector2(0, 18)
	add_child(pickup)
	_show_notice("扳机过载：弑君者持续刀圈；穿甲弹：弑君者窄长刺击。")

## 训练与实战夹具也复用角色下方的小椭圆，不与救援条共享高层。
func _build_control_marker() -> void:
	var marker: Node2D = load("res://scene/ui/squad_control_marker.gd").new() as Node2D
	marker.name = "ControlFootMarker"
	marker.set("squad_manager", self)
	add_child(marker)
	move_child(marker, members[0].get_index())

## 半颗心保留完整心形轮廓，右半侧显示暗色空槽。
func _make_half_heart() -> Texture2D:
	var image: Image = preload("res://resources/texture/heart.png").get_image()
	for y: int in range(image.get_height()):
		for x: int in range(image.get_width() / 2, image.get_width()):
			var color: Color = image.get_pixel(x, y)
			image.set_pixel(x, y, Color(color.r * 0.3, color.g * 0.3, color.b * 0.3, color.a * 0.5))
	return ImageTexture.create_from_image(image)

## 每格根据浮点生命显示满心、半心或空心。
func _update_heart(icon: TextureRect, amount: float) -> void:
	icon.texture = _half_heart if amount > 0.0 and amount < 1.0 else preload("res://resources/texture/heart.png")
	icon.modulate = Color.WHITE if amount > 0.0 else Color(0.3, 0.3, 0.3, 0.5)
