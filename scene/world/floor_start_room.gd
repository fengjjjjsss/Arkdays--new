## ===== 章首安全房：剧情结束即可离开，操作练习可选 =====
extends "res://scene/floor2/floor2_room.gd"

@export var start_floor: int = 2 ## 章首所属层，第三层沿用原补给和路线身份。
@export var battle_layer: int = 0 ## 战斗模式层号；3 为战斗模式第三层初始房（选路规则同第五层），0 表示章首。
var practice_stage: String = "waiting" ## 仅本房生命周期内记录实际操作。
var _hint: Label = null ## 共用HUD下方显示当前练习目标。
var _initial_control: int = 0 ## 二层实际切人的起点。
var _initial_formation: String = "" ## 二层实际切阵型的起点。
var _switched: bool = false ## 只有练习开始后的真实切换才计入。
var _exit_opened: bool = false ## 本房只初始化一次路线，练习完成不重新摇图。
var _formed: bool = false ## 只有练习开始后的真实阵型变化才计入。
var _transitioning: bool = false ## 第五层出口已提交换房，其余出口不再响应。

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
	if battle_layer == 3:
		await _play_stories(["battle_layer3_intro", "battle_layer3_gates"])
		if not is_inside_tree():
			return
		_welcome_scout()
		_finish_practice()
		return
	if start_floor == 5:
		await _play_stories(["chapter5_start", "guide_floor5_route"])
		if not is_inside_tree():
			return
		_welcome_scout()
		_finish_practice()
		return
	if start_floor == 3:
		await _play_stories(["ch3_intro", "chapter3_doctor"])
		if not is_inside_tree():
			return
		super._setup()
		return
	var story: String = "floor2_intro" if start_floor == 2 else "chapter4_intro"
	await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", self, story)
	if not is_inside_tree():
		return
	if start_floor == 4:
		await _play_stories(["guide_floor4_orders"])
		if not is_inside_tree():
			return
		_welcome_scout()
	if start_floor == 2 and squad != null and (squad.get("members") as Array).size() > 1 and not _guide_seen("floor2_practice"):
		_mark_guide("floor2_practice")
		_initial_control = int(squad.get("controlled_index"))
		_initial_formation = str(squad.get("formation"))
		practice_stage = "squad"
		_show_practice_hint("可直接前往出口 · 可选练习：Q 切换主控，F 切换阵型")
		_open_exit()
	elif start_floor == 2 and _guide_seen("floor2_practice"):
		## 战斗模式不出练习：不显示练习提示，直接开放出口。
		practice_stage = "done"
		_open_exit()
	else:
		_finish_practice()

## 依次播放本房剧情；换房时停在当前段。
func _play_stories(stories: Array[String]) -> void:
	for story: String in stories:
		if not is_inside_tree():
			return
		await (load("res://scene/systems/campaign_dialogue.gd") as Script).call("play_once", self, story)

## 原碎骨对白结束后开放出口，同时保留可选高台实操（剧情模式每局出现，战斗模式跳过）。
func begin_platform_practice() -> void:
	if _guide_seen("platform_practice"):
		practice_stage = "done"
		_open_exit()
		return
	_mark_guide("platform_practice")
	practice_stage = "mount"
	_open_exit()
	_show_practice_hint("可直接前往出口 · 可选练习：Q 切到碎骨，靠近中央高台，空格登台")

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
	for actor: Node in squad.get("members"):
		if str(actor.get("role_id")) != "skullshatterer" or not bool(actor.get("is_controlled")):
			continue
		if practice_stage == "mount" and bool(actor.get("is_elevated")):
			practice_stage = "dismount"
			_show_practice_hint("可随时前往出口 · 台上：WASD 移准心，方向键架枪，E 榴弹，冷却后空格下台")
		elif practice_stage == "dismount" and not bool(actor.get("is_elevated")) and float(actor.get("_transition_left")) <= 0.0:
			_finish_practice()

## 可选练习完成后更新提示；出口与路线不因反复练习而重置。
func _finish_practice() -> void:
	practice_stage = "done"
	if start_floor == 4:
		_show_practice_hint("红门呼叫援军；援军进入蓝门积累占领进度。前往出口进入龙门")
	elif start_floor == 5:
		_show_practice_hint("黄沙荒原 · 走进任一出口选择前进方向")
	elif battle_layer == 3:
		_show_practice_hint("红门呼叫援军，援军进入蓝门积累占领进度。走进任一出口选择前进方向")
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
	if _route_start():
		_open_floor5_exits()
		return
	var gate: Node = get_node_or_null("LevelGate")
	if gate != null:
		if start_floor == 2:
			var route: EarlyFloorRoute = EarlyFloorRoute.new()
			route.start(2, int(Time.get_unix_time_from_system() * 1000.0))
			GameState.early_floor_route_state = route.capture()
			gate.set("next_level_path", str(route.current_room()["scene_path"]))
		gate.call("activate")

## 第五层初始房：三个物理出口各绑一个路线候选（2—3个），多余出口保持关闭。
func _open_floor5_exits() -> void:
	var options: Array[Dictionary] = _floor5_route().choices()
	var gate_names: Array[String] = ["LevelGate", "LevelGateRight", "LevelGateMid"]
	for index: int in range(gate_names.size()):
		var gate: Node = get_node_or_null(gate_names[index])
		if gate == null:
			continue
		if index < options.size():
			gate.set("option_id", str(options[index]["id"]))
			gate.set("next_level_path", str(options[index]["scene_path"]))
			gate.call("set_option_title", (load("res://scene/world/room_presentation.gd") as Script).call("area_label", str(options[index].get("tier", "event"))))
			gate.call("activate")
		else:
			gate.set("option_id", "")
			gate.set("next_level_path", "")
			gate.call("deactivate")

## 本房是否为按选路规则开出口的初始房（第五层与战斗模式第三层）。
func _route_start() -> bool:
	return start_floor == 5 or battle_layer == 3

## 本房路线的快照。
func _route_state() -> Dictionary:
	return GameState.battle_layer3_route_state if battle_layer == 3 else GameState.floor5_route_state

## 写回本房路线快照。
func _store_route(state: Dictionary) -> void:
	if battle_layer == 3:
		GameState.battle_layer3_route_state = state
	else:
		GameState.floor5_route_state = state

## 本房路线的全局房间序号起点。
func _level_base() -> int:
	return Layer3Route.LAYER3_LEVEL_BASE if battle_layer == 3 else Chapter5Route.LEVEL_BASE

## 读取本局本层路线（第五层或战斗模式第三层）；没有或不在初始房深度时以新种子开局（初始房重试与读档沿用同一种子）。
func _floor5_route() -> Chapter5Route:
	var route: Chapter5Route = Layer3Route.new() if battle_layer == 3 else Chapter5Route.new()
	if _route_state().is_empty() or not route.restore(_route_state()) or route.depth != 0:
		route.start(int(Time.get_unix_time_from_system() * 1000.0))
		if battle_layer != 3:
			route.open_collectible_gates()
		_store_route(route.capture())
	return route

## 第五层出口：只有主控能提交候选，搜刮页展示中不离开；先存队伍与路线再换房。
func take_exit(option_id: String, body: Node) -> bool:
	if not _route_start() or _transitioning or body == null or not body.is_in_group(&"player"):
		return false
	var scout_loot: Chapter4LootUI = get_node_or_null("ScoutLootUI") as Chapter4LootUI
	if scout_loot != null and scout_loot.presentation_busy:
		return false
	# lint:ignore node_ref — mainline_level._enter_tree动态安装，真实换房测试验证其存在。
	var squad: Node = get_node_or_null("MainlineSquad")
	if squad != null and not bool(squad.call("can_exit", body)):
		return false
	var route: Chapter5Route = _floor5_route()
	var previous: Dictionary = route.capture()
	if not route.choose(option_id):
		return false
	if squad != null:
		squad.call("save_party")
	_store_route(route.capture())
	GameState.current_level_index = _level_base() + route.depth
	_transitioning = true
	for gate_name: String in ["LevelGate", "LevelGateRight", "LevelGateMid"]:
		var gate: Node = get_node_or_null(gate_name)
		if gate != null:
			gate.call("deactivate")
	_perform_floor5_transition.call_deferred(str(route.current_room()["scene_path"]), previous)
	return true

## 换房请求失败时回滚路线并重新开门，避免只保存进度却没换房。
func _perform_floor5_transition(path: String, previous: Dictionary) -> void:
	var error: Error = preload("res://scene/world/room_transition.gd").go(path)
	if error == OK:
		return
	_store_route(previous)
	GameState.current_level_index = _level_base()
	_transitioning = false
	_open_floor5_exits()
	push_error("初始房换房失败: %s (%d)" % [path, error])

## 兼容旧中断局已跨层的先行账目：初始房仍可处理原定带回奖励，新账目在本层Boss前展示。
## 战斗模式第三层初始房按层号取归队搜刮。
func _welcome_scout() -> void:
	var record: Dictionary = GameState.chapter4_events.get(GameState.SCOUT_LEDGER, {})
	if bool(record.get("returned_at_boss", false)) or not bool(record.get("returned", false)):
		return
	var loot_key: String = EventTransactions.scout_loot_key(battle_layer if battle_layer > 0 else start_floor)
	if str(record.get("loot_key", "")) != loot_key:
		return
	if not GameState.chapter4_loot.has(loot_key) or not Chapter4Events.has_unclaimed(loot_key):
		return
	var loot_ui: Chapter4LootUI = Chapter4LootUI.new()
	loot_ui.name = "ScoutLootUI"
	loot_ui.room_key = loot_key
	loot_ui._room = self
	add_child(loot_ui)
	_show_notice(EventTransactions.scout_return_notice())
	loot_ui.present_after_clear("", false)

## 操作练习是否视为已做过：剧情模式总是出现，战斗模式一律跳过。
func _guide_seen(guide_id: String) -> bool:
	var saves: Node = get_node_or_null("/root/SaveManager")
	return saves != null and bool(saves.call("guide_seen", guide_id))

## 练习提示一经出现即记入档案（只留记录，是否出现由模式决定）。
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
