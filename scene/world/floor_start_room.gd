## ===== 章首安全房：剧情结束即可离开，操作练习可选 =====
## 浓缩试玩局的第二层初始房另发开局搜刮，并依次引导双人基础操作、配合与搜刮。
extends "res://scene/floor2/floor2_room.gd"

const DEMO_BUILD = preload("res://scene/systems/demo_build.gd") ## 试玩开局搜刮与引导配置。
@export var start_floor: int = 2 ## 章首所属层，第三层沿用原补给和路线身份。
var practice_stage: String = "waiting" ## 仅本房生命周期内记录实际操作。
var _hint: Label = null ## 共用HUD下方显示当前练习目标。
var _initial_control: int = 0 ## 二层实际切人的起点。
var _initial_formation: String = "" ## 二层实际切阵型的起点。
var _switched: bool = false ## 只有练习开始后的真实切换才计入。
var _exit_opened: bool = false ## 本房只初始化一次路线，练习完成不重新摇图。
var _formed: bool = false ## 只有练习开始后的真实阵型变化才计入。
var _duo: bool = false ## 浓缩试玩的双人引导进行中。
var _slashed: bool = false ## 双人引导中弑君者已真实挥刀。
var _rolled: bool = false ## 双人引导中弑君者已真实翻滚。
var _opening_loot: Chapter4LootUI = null ## 试玩开局搜刮界面。

## 等标题与队伍初始化结束，章首独立承载剧情，不启动敌人或额外搜刮。
func _setup() -> void:
	var ui: Node = get_node("UI")
	var squad: Node = get_node_or_null("MainlineSquad")
	while is_inside_tree() and (bool(ui.get("level_intro_playing")) or (squad != null and bool(squad.get("cinematic")))):
		await get_tree().process_frame
	if not is_inside_tree():
		return
	var wave: Label = ui.get("_wave_label") as Label
	if wave != null:
		wave.hide()
	AudioManager.play_campaign_bgm(self, "alt")
	if start_floor == 3:
		await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", self, "ch3_intro")
		if not is_inside_tree():
			return
		super._setup()
		return
	var story: String = "floor2_intro" if start_floor == 2 else "chapter4_intro"
	await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", self, story)
	if not is_inside_tree():
		return
	if start_floor == 2 and GameState.demo_run:
		_setup_demo(squad)
		return
	if start_floor == 2 and squad != null and (squad.get("members") as Array).size() > 1 and not _guide_seen("floor2_practice"):
		_mark_guide("floor2_practice")
		_initial_control = int(squad.get("controlled_index"))
		_initial_formation = str(squad.get("formation"))
		practice_stage = "squad"
		_show_practice_hint("可直接前往出口 · 可选练习：Q 切换主控，F 切换阵型")
		_open_exit()
	elif start_floor == 2 and _guide_seen("floor2_practice"):
		## 本存档已做过切人/阵型练习：不再显示练习提示，直接开放出口。
		practice_stage = "done"
		_open_exit()
	else:
		_finish_practice()

## 试玩章首：剧情后直接弹出开局搜刮并开放出口；双人引导每局都出现（现场多人轮流试玩同一存档）。
func _setup_demo(squad: Node) -> void:
	DEMO_BUILD.ensure_opening_loot()
	_opening_loot = Chapter4LootUI.new()
	_opening_loot.name = "DemoOpeningLoot"
	_opening_loot.room_key = DEMO_BUILD.OPENING_LOOT_KEY
	_opening_loot._room = self
	add_child(_opening_loot)
	_open_exit()
	if DEMO_BUILD.opening_loot_pending():
		_opening_loot.present_after_clear("", false)
	if squad != null and (squad.get("members") as Array).size() > 1:
		_begin_duo_practice(squad)
	else:
		practice_stage = "done"

## 双人引导从当前主控开始；搜刮期间暂停，关掉搜刮后再推进。
func _begin_duo_practice(squad: Node) -> void:
	_duo = true
	if _controlled_role(squad) == "kingslayer":
		practice_stage = "ks_attack"
		_show_practice_hint("可直接前往出口 · 弑君者：方向键挥刀，按 E/空格 释放技能")
	else:
		practice_stage = "w_fire"
		_show_practice_hint("可直接前往出口 · W：WASD 移动，方向键射击，按 E 释放技能")

## 每帧只检查真实角色状态；暂停、剧情和标题期间不推进练习。
func _process(_delta: float) -> void:
	if practice_stage in ["waiting", "done"] or get_tree().paused:
		return
	var squad: Node = get_node_or_null("MainlineSquad")
	if squad == null or bool(squad.get("cinematic")):
		return
	if practice_stage == "squad":
		_switched = _switched or int(squad.get("controlled_index")) != _initial_control
		_formed = _formed or str(squad.get("formation")) != _initial_formation
		if _switched and _formed:
			_finish_practice()
		return
	if _duo:
		_process_duo(squad)
		return
	for actor: Node in squad.get("members"):
		if str(actor.get("role_id")) != "skullshatterer" or not bool(actor.get("is_controlled")):
			continue
		if practice_stage == "mount" and bool(actor.get("is_elevated")):
			practice_stage = "dismount"
			_show_practice_hint("可随时前往出口 · 台上：WASD 移准心，方向键架枪，E 榴弹，冷却后空格下台")
		elif practice_stage == "dismount" and not bool(actor.get("is_elevated")) and float(actor.get("_transition_left")) <= 0.0:
			_finish_practice()

## 双人引导：W 射击 → Q 切到弑君者 → 挥刀与翻滚 → F 阵型与救援 → 搜刮说明。
func _process_duo(squad: Node) -> void:
	var actor: Node = _controlled_actor(squad)
	var role: String = _controlled_role(squad)
	if practice_stage == "w_fire":
		if role == "kingslayer" or (role == "w" and actor != null and _attack_input(actor) != Vector2.ZERO):
			practice_stage = "ks_switch"
			_show_practice_hint("可直接前往出口 · 双人作战：按 Q 切换主控到弑君者，另一人会自主战斗和跟随")
	elif practice_stage == "ks_switch":
		if role == "kingslayer":
			practice_stage = "ks_attack"
			_show_practice_hint("可直接前往出口 · 弑君者：方向键挥刀，按 E/空格 释放技能")
	elif practice_stage == "ks_attack":
		if role == "kingslayer" and actor != null:
			_slashed = _slashed or _attack_input(actor) != Vector2.ZERO
			_rolled = _rolled or float(actor.get("dodge_time_left")) > 0.0
		if _slashed and _rolled:
			practice_stage = "formation"
			_initial_formation = str(squad.get("formation"))
			_show_practice_hint("可直接前往出口 · 双人配合：按 F 切换紧密或散开阵型；队友倒地后靠近并停留可救援")
	elif practice_stage == "formation":
		if str(squad.get("formation")) != _initial_formation:
			practice_stage = "done"
			_show_practice_hint("搜刮：清场后领取源石锭、藏品与效果，效果需依次领取，Tab 可重新打开 · 前往出口")

## 当前真人控制的队员；队伍为空时返回 null。
func _controlled_actor(squad: Node) -> Node:
	var members: Array = squad.get("members") as Array
	var index: int = int(squad.get("controlled_index"))
	if index < 0 or index >= members.size():
		return null
	return members[index] as Node

## 当前主控的角色 id（w / kingslayer / skullshatterer）。
func _controlled_role(squad: Node) -> String:
	var actor: Node = _controlled_actor(squad)
	return str(actor.get("role_id")) if actor != null else ""

## 主控本帧的手动攻击方向（射击或挥刀）。
func _attack_input(actor: Node) -> Vector2:
	var value: Variant = actor.get("manual_attack_input")
	return value as Vector2 if value is Vector2 else Vector2.ZERO

## 原碎骨对白结束后开放出口，同时保留可选高台实操（按存档只出现一次）。
func begin_platform_practice() -> void:
	if _guide_seen("platform_practice"):
		practice_stage = "done"
		_open_exit()
		return
	_mark_guide("platform_practice")
	practice_stage = "mount"
	_open_exit()
	_show_practice_hint("可直接前往出口 · 可选练习：Q 切到碎骨，靠近中央高台，空格登台")

## 可选练习完成后更新提示；出口与路线不因反复练习而重置。
func _finish_practice() -> void:
	practice_stage = "done"
	if start_floor == 4:
		_show_practice_hint("红门呼叫援军；援军进入蓝门积累占领进度。前往出口进入龙门")
	else:
		_show_practice_hint("练习完成 · 前往出口")
	_open_exit()

## 剧情与原奖励结算后即可离开；仅首次开门创建路线，初始房不占额外槽位。
func _open_exit() -> void:
	if _exit_opened:
		return
	_exit_opened = true
	if start_floor == 4 and GameState.chapter4_route_state.is_empty():
		var route: Chapter4Route = Chapter4Route.new()
		route.start(int(Time.get_unix_time_from_system() * 1000.0))
		GameState.chapter4_route_state = route.capture()
	var gate: Node = get_node_or_null("LevelGate")
	if gate != null:
		if start_floor == 2:
			var route: EarlyFloorRoute = EarlyFloorRoute.new()
			route.start(2, int(Time.get_unix_time_from_system() * 1000.0))
			GameState.early_floor_route_state = route.capture()
			gate.set("next_level_path", str(route.current_room()["scene_path"]))
		gate.call("activate")

## 本存档是否已出现过该操作练习（没有存档槽位时总是出现）。
func _guide_seen(guide_id: String) -> bool:
	var saves: Node = get_node_or_null("/root/SaveManager")
	return saves != null and bool(saves.call("guide_seen", guide_id))

## 练习提示一经出现即记入存档，以后各局不再出现。
func _mark_guide(guide_id: String) -> void:
	var saves: Node = get_node_or_null("/root/SaveManager")
	if saves != null:
		saves.call("mark_guide_seen", guide_id)

## 在逻辑画布底部显示简短目标，不增加阻挡操作的弹窗。
func _show_practice_hint(text: String) -> void:
	if _hint == null:
		_hint = Label.new()
		_hint.name = "PracticeHint"
		_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		_hint.offset_top = -64
		_hint.offset_bottom = -24
		_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hint.add_theme_font_override("font", preload("res://resources/font/IPix.ttf"))
		_hint.add_theme_font_size_override("font_size", 16)
		_hint.add_theme_color_override("font_outline_color", Color.BLACK)
		_hint.add_theme_constant_override("outline_size", 5)
		get_node("UI").add_child(_hint)
	_hint.text = text
