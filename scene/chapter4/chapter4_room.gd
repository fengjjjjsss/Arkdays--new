## ===== 第四章固定地图：读取已保存场景，管理战场与分支出口 =====
extends "res://scene/world/mainline_level.gd"
class_name Chapter4Room

const REWARD_CHEST: Script = preload("res://scene/world/reward_chest.gd") ## 奖励房中央宝箱，打开后才生成搜刮。
@export var event_floor: int = 4 ## 共享事件控制器读取所属层。
@export var room_id: String = "" ## Every saved scene owns one permanent pool ID.
@export var encounter: Chapter4EncounterConfig = null ## Fixed wave plan and routes for this scene.
@export var boss_camera_zoom: float = 1.6 ## 大型指挥厅镜头倍率，可在房间检查器调整。
@export var boss_encounter: bool = false ## Hidden room owns a pure resident Boss encounter.
@export var map_size: Vector2i = Vector2i(40, 28) ## Saved canvas dimensions in sixteen-pixel cells.
var standalone_preview: bool = false ## F6 opens this exact room and returns to the route after clearance.
var route: Chapter4Route = null ## GameState只保存序列化状态，规则由专属模块拥有。
var descriptor: Dictionary = {} ## 当前地图唯一的运行时描述。
@export var room_title: String = "" ## 共用UI读取的房间标题。
var reward_room: bool = false ## 安全房与开发占位房停战，不使用旧奖励房效果池。
var room_cleared: bool = false ## 开出口的唯一条件。
var transition_started: bool = false ## 两个出口不能同时提交路线。
var door_list: Array[Chapter4Door] = [] ## 蓝门与初始红门，按房间配额建立。
var exits: Array[Node] = [] ## 两个可选出口，最终Boss前只有一个。
var loot_key: String = "" ## 本局同一地图共享结算身份，重试不重复发放。
var event_controller: Node = null ## 事件房交互由独立控制器负责，完成前不开门。
var shop_ui: CanvasLayer = null ## 安全商店交易入口，不产生清房搜刮。
var loot_ui: Chapter4LootUI = null ## 第四章独立搜刮与经济展示。
var _placeholder_panel: PanelContainer = null ## 未设计房间的明确预览入口。
## Restore route identity before party setup; scene geometry is already on disk.
func _enter_tree() -> void:
	route = _new_route()
	standalone_preview = _route_state().is_empty() or not route.restore(_route_state())
	if not standalone_preview:
		standalone_preview = str(route.current_room().get("id", "")) != room_id
	if standalone_preview:
		route.start(0)
	var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(registry_path()))
	for entry: Dictionary in registry["rooms"]:
		if str(entry["id"]) == room_id:
			descriptor = entry.duplicate(true)
			break
	_apply_battle_encounter()
	reward_room = not boss_encounter and str(descriptor.get("tier", "")) in ["reward", "shop", "event", "hidden", "boss"]
	set_meta(&"chapter4_prototype", reward_room)
	## 关内掉落按层微调：敌人死亡时沿祖先读取掉率与道具权重倍率。
	set_meta(&"pickup_drop_scale", Chapter4Rewards.pickup_drop_scale(reward_chapter()))
	set_meta(&"pickup_weight_scales", Chapter4Rewards.pickup_weight_scales(reward_chapter()))
	door_list.clear()
	for child: Node in get_children():
		if child is Chapter4Door:
			door_list.append(child as Chapter4Door)
	super._enter_tree()
	if boss_encounter and str(descriptor.get("tier", "")) == "boss":
		var camera: Camera2D = get_node_or_null("Player/Camera2D") as Camera2D
		if camera != null:
			camera.zoom = Vector2.ONE * maxf(0.1, boss_camera_zoom)

## 战斗模式改读注册表 battle_encounter_path 的加量编制（地图与门不变）；剧情模式沿用场景自带编制。
func _apply_battle_encounter() -> void:
	if not RunMode.is_battle() or not descriptor.has("battle_encounter_path"):
		return
	var battle_encounter: Chapter4EncounterConfig = load(str(descriptor["battle_encounter_path"])) as Chapter4EncounterConfig
	if battle_encounter != null and battle_encounter.room_id == room_id:
		encounter = battle_encounter
	else:
		push_error("战斗模式编制缺失或房间不符: %s" % descriptor["battle_encounter_path"])

## 本房描述所在的地图注册表；第五层房间覆盖为自己的注册表。
func registry_path() -> String:
	return Chapter4Route.REGISTRY_PATH

const DOCTOR_STORY_DEPTH: int = 4 ## 第四层博士传闻最早出现的路线深度。

## 本层路线规则；第五层房间覆盖为十一房路线。
func _new_route() -> Chapter4Route:
	return Chapter4Route.new()

## 本层路线的持久快照（GameState 只存序列化状态）。
func _route_state() -> Dictionary:
	return GameState.chapter4_route_state

## 写回本层路线快照。
func _store_route_state(state: Dictionary) -> void:
	GameState.chapter4_route_state = state

## 本层路线深度换算成全局房间序号的起点。
func _level_index_base() -> int:
	return 27

## 搜刮与关内掉落所属层；第五层房间覆盖为5。
func reward_chapter() -> int:
	return 4

## 永久解锁统计记入的层：第四、五层门战沿用第四层口径，战斗模式第三层覆盖为3。
func _unlock_floor() -> int:
	return 4

## 本房在本层路线中的深度（直达试玩为0），第五层搜刮据此切换后段稀有度。
func _reward_depth() -> int:
	return route.depth if route != null and not standalone_preview else 0

## 接入战场、门组、路线选项，未设计的房间明确显示占位说明。
func _ready() -> void:
	if boss_encounter and room_id == "boss":
		var finale: Node = (load("res://scene/chapter4/chapter4_finale.gd") as Script).new()
		finale.name = "Chapter4Finale"
		add_child(finale)
	AudioManager.play_campaign_bgm(self)
	_play_chapter_intro.call_deferred()
	var battle: Chapter4Battle = get_node("WaveSpawner") as Chapter4Battle
	battle.configure(self, door_list, str(descriptor.get("tier", "normal")), room_id.hash(), str(descriptor.get("id", "")))
	battle.room_completed.connect(_on_room_completed)
	_configure_exits()
	var tier: String = str(descriptor.get("tier", "normal"))
	loot_key = "%d:%s" % [route.seed_value if not standalone_preview else 0, room_id]
	## 第二间同名商店按所在深度另立结算身份，库存重新生成。
	if not standalone_preview and route.visited.count(room_id) > 1:
		loot_key += ":%d" % route.depth
	loot_ui = Chapter4LootUI.new()
	loot_ui.name = "Chapter4LootUI"
	loot_ui._room = self
	loot_ui.room_key = loot_key
	add_child(loot_ui)
	_install_interlude(battle, tier)
	if tier == "event":
		battle.enabled = false
		battle.set_process(false)
		event_controller = (load("res://scene/chapter4/chapter4_event.gd") as Script).new() as Node
		event_controller.name = "Chapter4Event"
		add_child(event_controller)
		event_controller.call("setup", self)
	elif tier == "shop":
		battle.enabled = false
		battle.set_process(false)
		shop_ui = (load("res://scene/chapter4/chapter4_shop_ui.gd") as Script).new() as CanvasLayer
		shop_ui.set("room_key", loot_key)
		shop_ui.set("_room", self)
		add_child(shop_ui)
		Chapter4Shop.ensure_shop(loot_key, Chapter4Rewards.room_seed(loot_key))
		loot_ui.get_node("RunEconomy").hide()
		_on_room_completed("shop")
	elif tier == "reward":
		battle.enabled = false
		battle.set_process(false)
		_on_room_completed("reward")
	elif not boss_encounter and tier in ["hidden", "boss"]:
		_build_placeholder(tier)
		battle.enabled = false
		battle.set_process(false)

## P4分层战斗插曲：自然门战图（难/高难白名单）在开战前冻结计划并写入本房 room_waves 副本；
## Boss、隐藏、事件房、事件挑战（街角争执换入的高难图）与受伤少女伏击战场一律排除。
func _install_interlude(battle: Chapter4Battle, tier: String) -> void:
	if boss_encounter or bool(get_meta(&"event_ambush_battle", false)) or _is_event_challenge():
		return
	if not BattleInterlude.eligible_tier(tier) or BattleInterlude.candidates_for(4, room_id, tier).is_empty():
		return
	var task: BattleInterludeTask = BattleInterludeTask.new()
	task.setup(self, 4, room_id, tier, loot_key)
	add_child(task)
	task.attach_battle(battle)

## 本房是否由事件“替他们挡下”换入（路线 consumed_events 记录了本深度的替换房）。
func _is_event_challenge() -> bool:
	if standalone_preview or route == null:
		return false
	for value: Variant in (route.get("consumed_events") as Dictionary).values():
		var entry: Dictionary = value as Dictionary
		if str(entry.get("replacement_id", "")) == room_id and int(entry.get("depth", -1)) == route.depth:
			return true
	return false

## 独立事件战斗期间锁住原出口，不参与常规波次与清场奖励。
func start_event_combat() -> void:
	room_cleared = false
	for gate: Node in exits:
		gate.call("deactivate")

## 每个物理出口绑定固定选项，重试保留同一组地图候选。
func _configure_exits() -> void:
	exits.clear()
	var options: Array[Dictionary] = route.choices()
	if standalone_preview:
		options = _preview_exit_choices()
	## 第四层关底只从中央蓝门离开，直达试玩也不开路线出口。
	if get_node_or_null("Chapter4Finale") != null:
		options.clear()
	## 第三个出口只在场景提供 LevelGateMid 时参与（第五层选路最多三项）。
	var gate_names: Array[String] = ["LevelGate", "LevelGateRight", "LevelGateMid"]
	for index: int in range(gate_names.size()):
		var gate: Node2D = get_node_or_null(gate_names[index]) as Node2D
		if gate == null:
			continue
		exits.append(gate)
		if index < options.size():
			gate.set("option_id", str(options[index]["id"]))
			gate.set("next_level_path", str(options[index]["scene_path"]))
			gate.call("set_option_title", (load("res://scene/world/room_presentation.gd") as Script).call("area_label", str(options[index].get("tier", "event"))))
			if str(descriptor.get("tier", "")) == "shop":
				var label: Label = gate.get("_title_label") as Label
				if label != null:
					label.position.y = -32

		else:
			gate.set("next_level_path", "")
			gate.set("option_id", "")
			gate.call("deactivate")

## Independent hidden/reward previews retain the same fixed end-of-route destinations.
func _preview_exit_choices() -> Array[Dictionary]:
	var next_id: String = "reward_3" if room_id == "hidden" else "boss" if room_id == "reward_3" else ""
	if not next_id.is_empty():
		var registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Chapter4Route.REGISTRY_PATH))
		for entry: Dictionary in registry["rooms"]:
			if str(entry["id"]) == next_id:
				return [entry.duplicate(true)]
	return [{"id":"return_route", "title":"返回第四章路线", "scene_path":"res://scene/chapter4/chapter4_room.tscn"}]

## 完成战斗后激活所有有候选的出口，由玩家亲自选择路线。
func _on_room_completed(reason: String) -> void:
	if bool(get_meta(&"event_ambush_battle",false)):
		return
	if room_cleared:
		return
	room_cleared = true
	if not standalone_preview:
		route.record_completion(room_id, reason)
		_store_route_state(route.capture())
	_configure_exits()
	var tier: String = str(descriptor.get("tier", "normal"))
	var battle: Chapter4Battle = get_node("WaveSpawner") as Chapter4Battle
	if tier not in ["shop", "event", "reward"]:
		var loot: Dictionary = Chapter4Rewards.ensure_loot(loot_key, tier, battle.captured_count(), battle.blue_count(), Chapter4Rewards.room_seed(loot_key), reward_chapter(), _reward_depth())
		Chapter4Rewards.append_boss_drops(loot_key)
		BattleInterlude.append_loot(loot_key)
		PermanentUnlocks.on_battle_cleared(tier, _unlock_floor(), bool(loot.get("all_captured", false)))
	if tier in ["normal", "hard", "extreme", "hidden", "boss"]:
		_apply_collectible_clear.call_deferred()
	if tier in ["normal", "hard", "extreme", "hidden"]:
		loot_ui.presentation_busy = true
		_show_loot_when_ready.call_deferred()
	elif tier == "reward":
		_place_reward_chest()
	elif tier == "boss" and get_node_or_null("Chapter4Finale") != null:
		## 第四层Boss搜刮由终局在撤退对白后开放。
		loot_ui.presentation_busy = true
	for gate: Node in exits:
		if not str(gate.get("option_id")).is_empty():
			gate.call("activate")
	var finale: Node = get_node_or_null("Chapter4Finale")
	if finale != null:
		finale.call_deferred("battle_finished")

## 奖励房中央放宝箱；已生成清单的房间重进时宝箱保持打开，Tab 仍可重开搜刮。
func _place_reward_chest() -> void:
	var fresh: bool = get_node_or_null("RewardChest") == null
	var chest: Node2D = REWARD_CHEST.place(self, GameState.chapter4_loot.has(loot_key))
	if fresh:
		chest.connect("opened", _open_reward_chest)

## 开箱才生成奖励房清单（一件通用藏品），再展开搜刮。
func _open_reward_chest() -> void:
	var battle: Chapter4Battle = get_node("WaveSpawner") as Chapter4Battle
	var loot: Dictionary = Chapter4Rewards.ensure_loot(loot_key, "reward", battle.captured_count(), battle.blue_count(), Chapter4Rewards.room_seed(loot_key), reward_chapter(), _reward_depth())
	Chapter4Rewards.append_boss_drops(loot_key)
	BattleInterlude.append_loot(loot_key)
	PermanentUnlocks.on_battle_cleared("reward", 4, bool(loot.get("all_captured", false)))
	loot_ui.presentation_busy = true
	_show_loot_when_ready()

## 在清场信号完成队员救援后，按冻结的藏品快照执行一次清房事件。
func _apply_collectible_clear() -> void:
	var loot: Dictionary = GameState.chapter4_loot.get(loot_key, {})
	if loot.is_empty() or bool(loot.get("clear_effects_applied", false)):
		return
	loot["clear_effects_applied"] = true
	var amount: float = float(loot.get("clear_heal", 0.0))
	if amount > 0.0:
		for actor: Node in get_tree().get_nodes_in_group(&"player"):
			if actor is Player:
				(actor as Player).receive_healing(amount, false)
	## 第四层Boss的清房奖励金已计入搜刮源石锭；只有不发搜刮的第五层关底在这里直接发放。
	if str(loot.get("tier", "")) == "boss" and int(loot.get("chapter", 4)) >= 5:
		GameState.add_ingots(int(loot.get("clear_bonus_ingots", 0)), "关底清房奖励金", "", loot_key)
	# lint:ignore node_ref — mainline_level动态安装，实际清房回归覆盖。
	var squad: Node = get_node_or_null("MainlineSquad")
	if squad != null:
		squad.call("save_party")

## 等标题和队伍初始化完成后显示搜刮，不冻结尚未结束的入场流程。
func _show_loot_when_ready() -> void:
	# lint:ignore node_ref — mainline_level安装动态队伍，奖励实跑验证。
	var squad: Node = get_node_or_null("MainlineSquad")
	var ui: Node = get_node_or_null("UI")
	while is_inside_tree() and ((squad != null and bool(squad.get("cinematic"))) or (ui != null and bool(ui.get("level_intro_playing")))):
		await get_tree().process_frame
	if is_inside_tree() and not transition_started and loot_ui != null:
		await loot_ui.present_after_clear("", str(descriptor.get("tier", "")) != "reward")

## 占位房保留通路接口，用户明确操作后才继续，不伪装成已实现奖励或Boss战。
func _build_placeholder(tier: String) -> void:
	var ui: CanvasLayer = get_node("UI") as CanvasLayer
	_placeholder_panel = PanelContainer.new()
	_placeholder_panel.name = "Chapter4Placeholder"
	_placeholder_panel.theme = MenuStyle.paper_theme()
	_placeholder_panel.add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	_placeholder_panel.position = Vector2(296, 150)
	_placeholder_panel.size = Vector2(560, 300)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 12)
	_placeholder_panel.add_child(box)
	var title: Label = Label.new()
	title.text = "%s · 设计占位" % (preload("res://scene/world/room_presentation.gd") as Script).title_without_number(room_title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var detail: Label = Label.new()
	detail.text = _placeholder_detail(tier)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(detail)
	var button: Button = Button.new()
	button.text = _placeholder_finish_label(tier)
	button.pressed.connect(_acknowledge_placeholder.bind(tier))
	box.add_child(button)
	if tier == "boss":
		var inspect_button: Button = Button.new()
		inspect_button.text = "巡览Boss场地"
		inspect_button.pressed.connect(_preview_boss_layout)
		box.add_child(inspect_button)
	ui.add_child(_placeholder_panel)

## 占位说明文字；第五层Boss房覆盖为自己的场地说明。
func _placeholder_detail(tier: String) -> String:
	return "新奖励机制后续讨论；本房只检查路线。" if tier == "reward" else "隐藏房布局与玩法下一轮设计。" if tier == "hidden" else "Boss场地已完成：六组蓝门、中央八门与四片巷战区。Boss和配兵后续设计。"

## 占位确认按钮文字。
func _placeholder_finish_label(tier: String) -> String:
	return "结束框架预览" if tier == "boss" else "继续选择出口"

## Hide the Boss design notice for a walk-through, keeping combat and exits locked.
func _preview_boss_layout() -> void:
	if _placeholder_panel != null:
		_placeholder_panel.hide()

## 奖励和隐藏占位放行路线，Boss占位返回入口而不结算正式胜利。
func _acknowledge_placeholder(tier: String) -> void:
	if tier == "boss":
		GameState.chapter4_route_state.clear()
		preload("res://scene/world/room_transition.gd").go("res://scene/chapter4/chapter4_room.tscn")
		return
	_placeholder_panel.hide()
	_on_room_completed("placeholder")
	# lint:ignore node_ref — mainline_level._enter_tree动态安装，真实换房测试验证其存在。
	var squad: Node = get_node_or_null("MainlineSquad")
	if squad != null:
		squad.call("request_reward_exit")

## 仅主控可提交已开启的候选，跨房保留三人状态和固定路线。
func take_exit(option_id: String, body: Node) -> bool:
	if event_controller != null and bool(event_controller.call("blocks_exit")):
		return false
	if (loot_ui != null and loot_ui.presentation_busy) or not room_cleared or transition_started or body == null or not body.is_in_group(&"player"):
		return false
	# lint:ignore node_ref — mainline_level._enter_tree动态安装，真实换房测试验证其存在。
	var squad: Node = get_node_or_null("MainlineSquad")
	if squad != null and not bool(squad.call("can_exit", body)):
		return false
	if standalone_preview:
		var destination: String = ""
		for option: Dictionary in _preview_exit_choices():
			if str(option["id"]) == option_id:
				destination = str(option["scene_path"])
		if destination.is_empty():
			return false
		if squad != null:
			squad.call("save_party")
		transition_started = true
		Chapter4Rewards.abandon(loot_key)
		loot_ui.close_loot()
		_store_route_state({})
		for gate: Node in exits:
			gate.call("deactivate")
		var error: Error = preload("res://scene/world/room_transition.gd").go(destination)
		if error == OK and shop_ui != null:
			Chapter4Shop.award_empty_receipt(loot_key)
		return error == OK
	var old_state: Dictionary = route.capture()
	if not route.choose(option_id):
		return false
	if squad != null:
		squad.call("save_party")
	_store_route_state(route.capture())
	GameState.current_level_index = _level_index_base() + route.depth
	transition_started = true
	loot_ui.close_loot()
	for gate: Node in exits:
		gate.call("deactivate")
	_perform_transition.call_deferred(str(route.current_room()["scene_path"]), old_state)
	return true

## 场景请求失败时回滚路线与出口锁，避免只保存进度却没换房。
func _perform_transition(path: String, previous: Dictionary) -> void:
	var error: Error = preload("res://scene/world/room_transition.gd").go(path)
	if error == OK:
		if shop_ui != null:
			Chapter4Shop.award_empty_receipt(loot_key)
		Chapter4Rewards.abandon(loot_key)
	else:
		route.restore(previous)
		_store_route_state(previous)
		GameState.current_level_index = _level_index_base() + route.depth
		transition_started = false
		for gate: Node in exits:
			if not str(gate.get("option_id")).is_empty():
				gate.call("activate")
		push_error("第四章换房失败: %s (%d)" % [path, error])

## 商人附近按Enter开启交易；商店HUD也能重新打开。
func _input(event: InputEvent) -> void:
	if shop_ui != null:
		shop_ui.call("try_interact", event)

## 正式路线第一房在标题后介绍龙门局势和门控；直达试玩不误播开场。
func _play_chapter_intro() -> void:
	var dialogue: Script = load("res://scene/systems/campaign_dialogue.gd") as Script
	var pending: Array[String] = []
	for story: String in _entry_stories():
		if not bool(dialogue.call("has_seen", story)):
			pending.append(story)
	if pending.is_empty():
		return
	var ui: Node = get_node_or_null("UI")
	while is_inside_tree() and ui != null and bool(ui.get("level_intro_playing")):
		await get_tree().process_frame
	for story: String in pending:
		if not is_inside_tree():
			return
		await dialogue.call("play_once", self, story)

## 进房标题后依次播放的剧情：首房教学，路线深度4起的首间房接博士传闻；第五层房间覆盖。
func _entry_stories() -> Array[String]:
	var stories: Array[String] = []
	if standalone_preview or route == null:
		return stories
	if route.depth == 0:
		stories.append("chapter4_intro")
	elif route.depth >= DOCTOR_STORY_DEPTH:
		stories.append("chapter4_doctor")
	return stories
