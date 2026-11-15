## ===== Second-floor rooms reuse HUD, gates, player and wave controller =====
extends "res://scene/world/mainline_level.gd"

@export var reward_room: bool = false ## Safe room blocks its exit until a choice.
@export var reward_id: String = "" ## Persistent one-choice key.
@export var room_title: String = "" ## Chapter label independent of scene name.
@export var single_surprise_pool: bool = false ## 打庞贝前的专属备战房：只开一个普通三选一（P5起不再强塞「小丑盒子」）。
@export var pool_after_story: bool = false ## 先播 W 的进场剧情，剧情结束后再开池子（引导玩家选）。
@export var initial_guards: Array[Dictionary] = [] ## Saved checkpoint garrisons present on room entry.
@export_range(0.0, 10.0, 0.1) var guard_activation_delay: float = 4.5 ## Intro ends before stationed casters start their first windup.
@export var ordinary_enemy_hp_multiplier: float = 1.25 ## Combat-room ordinary health scale.
@export var boss_hp_multiplier: float = 1.0 ## Boss placeholder preserves authored health.
const REWARD_CHEST: Script = preload("res://scene/world/reward_chest.gd") ## 奖励房中央宝箱，打开后才展开搜刮。
const TUTORIAL_REWARD_ID: String = "floor1_tutorial_reward" ## 开局奖励房：新号开出必含惊喜I的效果三选一，老档开出开局补给三选一。
var _panel: PanelContainer ## Reward choices are an overlay in the shared HUD.
var _reward_done: bool = false ## Immediate double-input protection.
var _pool_index: int = 0 ## 当前是本房的第几个池（0 基）。
var _current_effects: Array[String] = [] ## 当前池的候选（生成后固定，重试不重摇）。


## 第二层战斗房在子节点ready前标记普通怪生命倍率；奖励房不应用。
func _enter_tree() -> void:
	if not reward_room:
		set_meta(&"ordinary_enemy_hp_multiplier", ordinary_enemy_hp_multiplier)
		set_meta(&"boss_hp_multiplier", boss_hp_multiplier)
		set_meta(&"skull_supply_enabled", true)
	super._enter_tree()


## Run after children and current_scene are available.
func _ready() -> void:
	_setup.call_deferred()


## Initialize a safe room. 【顺序】先做"必然要发生"的事（驻守、入房快照、出口开放），
## 再做可选的视觉组装：属性栏/拾取提示已统一到 ui.gd，任何装饰失败都不会让
## 奖励房变得无法离开（原本 get_node("Player")/get_node("UI") 全是无判空裸取）。
func _setup() -> void:
	_spawn_initial_guards()
	var player: Player = get_node_or_null("Player") as Player
	var squad: Node = get_node_or_null("MainlineSquad")
	if player != null and squad == null:
		GameState.capture_room_checkpoint(player.current_hp, player.shield_cells)
	var ui: CanvasLayer = get_node_or_null("UI") as CanvasLayer
	# 拾取反馈与属性栏都由 ui.gd 统一提供（第一层与第二层同一节点、同一位置）
	if player != null:
		player.pickup_received.connect(_show_notice)
	if not reward_room:
		return
	AudioManager.play_bgm("alt")
	if ui != null:
		var wave_label: Variant = ui.get("_wave_label")
		if wave_label is Label:
			(wave_label as Label).text = ("打开补给箱，挑选一份补给" if _opening_room() else "打开补给箱，挑选一个效果") if reward_id == TUTORIAL_REWARD_ID else "打开补给箱，获得一件遗物"
	if reward_id.is_empty():
		push_warning("Reward room has no reward_id; leaving the exit open so the run can continue")
		_reward_done = true
		_activate_exit()
		return
	if reward_id in GameState.claimed_rewards:
		_reward_done = true
		_activate_exit()
		var restored_ui: Chapter4LootUI = _shared_loot_ui()
		if restored_ui != null:
			_place_chest(restored_ui)
		return
	## 备战房：先让 W 把话说完（`mainline_squad` 的剧情回调会来叫 `open_pool_panel()`），
	## 没有队伍/剧情时立刻开池，绝不把玩家困在房里。
	if pool_after_story and squad != null:
		return
	open_pool_panel()


## 开本房的第一个池（`mainline_squad` 在备战房剧情结束后调用；房间自己也会兜底调用）。
func open_pool_panel() -> void:
	if not reward_room or _reward_done or _panel != null:
		return
	var ui: CanvasLayer = get_node_or_null("UI") as CanvasLayer
	if ui == null:
		push_warning("Reward room has no UI layer; opening the exit so the run can continue")
		_finish_reward_room()
		return
	## 有共用搜刮页时房间中央放宝箱，出口同时开放，开箱后才生成清单；没有搜刮页的旧场景才直接入手。
	var loot_ui: Chapter4LootUI = _shared_loot_ui()
	if loot_ui != null:
		_finish_reward_room()
		_place_chest(loot_ui)
		return
	var room_key: String = _reward_key()
	Chapter4Rewards.ensure_loot(room_key, _loot_tier(), 0, 0, Chapter4Rewards.room_seed(room_key), RunMode.rule_floor(_chapter()))
	for item: Dictionary in Chapter4Rewards.items(room_key):
		if str(item["kind"]) == "collectible" and Chapter4Rewards.claim_item(room_key, str(item["id"])):
			_show_notice("获得遗物：" + Chapter4Rewards.collectible_label(str(item["collectible_id"])))
	_finish_reward_room()


## 本房所在内容章节：按场景目录判断；奖励规则另经 RunMode.rule_floor 换算。
func _chapter() -> int:
	var path: String = RunMode.content_scene(scene_file_path)
	return 3 if path.contains("/chapter3/") else 2 if path.contains("/floor2/") else 1


## 本房奖励身份，与早层流程的搜刮身份一致。
func _reward_key() -> String:
	return "early:%d:%s" % [_chapter(), RunMode.content_scene(scene_file_path).get_file().get_basename()]


## 开局区分补给池；战斗模式直通关底的备战房合并发放两件藏品。
func _loot_tier() -> String:
	if reward_id == "pompeii_reward" and RunMode.is_battle():
		var gate: Node = get_node_or_null("LevelGate")
		if gate != null and str(gate.get("next_level_path")) == RunMode.LAYER1_BOSS_ROOM:
			return "battle_preparation"
	if reward_id != TUTORIAL_REWARD_ID:
		return "reward"
	return "opening" if _opening_room() else "tutorial"


## 本存档已首胜庞贝，这间开局奖励房改发开局补给。
func _opening_room() -> bool:
	return reward_id == TUTORIAL_REWARD_ID and bool(SaveManager.veteran_start())


## 早层流程安装的共用搜刮页；身份不一致（旧场景或直达）时返回空。
func _shared_loot_ui() -> Chapter4LootUI:
	var flow: Node = get_node_or_null("EarlyFloorFlow")
	var loot_ui: Chapter4LootUI = flow.get("loot_ui") as Chapter4LootUI if flow != null else null
	return loot_ui if loot_ui != null and loot_ui.room_key == _reward_key() else null


## 房间中央放宝箱；已生成清单的房间重进时宝箱保持打开，Tab 仍可重开搜刮。
func _place_chest(loot_ui: Chapter4LootUI) -> void:
	var fresh: bool = get_node_or_null("RewardChest") == null
	var chest: Node2D = REWARD_CHEST.place(self, GameState.chapter4_loot.has(loot_ui.room_key))
	if fresh:
		chest.connect("opened", _open_chest.bind(loot_ui))


## 开箱才生成本房清单，再按剧情顺序展开搜刮。
func _open_chest(loot_ui: Chapter4LootUI) -> void:
	Chapter4Rewards.ensure_loot(loot_ui.room_key, _loot_tier(), 0, 0, Chapter4Rewards.room_seed(loot_ui.room_key), RunMode.rule_floor(_chapter()))
	_present_reward_loot(loot_ui)


## 等标题与剧情结束再展开搜刮页：搜刮会暂停场景树，提前打开会冻结标题。
## 新号开局奖励房在搜刮前由 W 引导挑选惊喜I（已有惊喜时不再引导）。
func _present_reward_loot(loot_ui: Chapter4LootUI) -> void:
	var ui: Node = get_node_or_null("UI")
	var squad: Node = get_node_or_null("MainlineSquad")
	while is_inside_tree() and ((ui != null and bool(ui.get("level_intro_playing"))) or (squad != null and bool(squad.get("cinematic")))):
		await get_tree().process_frame
	if is_inside_tree() and is_instance_valid(loot_ui):
		var story_id: String = "first_loot_surprise" if reward_id == TUTORIAL_REWARD_ID and not _opening_room() and not GameState.has_effect("w", "surprise") else ""
		await loot_ui.present_after_clear(story_id, false)

## Open the existing red-door exit; missing node must not strand the player here.
func _activate_exit() -> void:
	var squad: Node = get_node_or_null("MainlineSquad")
	if squad != null:
		squad.call("request_reward_exit")
		return
	var gate: Node = get_node_or_null("LevelGate")
	if gate == null:
		push_warning("Reward room has no LevelGate; cannot open the exit")
		return
	gate.call("activate")


## Instantiate authored garrisons at checkpoints and include them in room-clear tracking.
func _spawn_initial_guards() -> void:
	if reward_room:
		return
	var spawner: WaveSpawner = get_node_or_null("WaveSpawner") as WaveSpawner
	if spawner == null:
		push_warning("Combat room has no WaveSpawner")
		return
	for index: int in range(initial_guards.size()):
		var entry: Dictionary = initial_guards[index]
		var checkpoint: Marker2D = get_node_or_null(str(entry.get("checkpoint", ""))) as Marker2D
		var scene_path: String = str(entry.get("scene", ""))
		var platform: Node2D = get_node_or_null(str(entry.get("platform", ""))) as Node2D if not str(entry.get("platform", "")).is_empty() else null
		if (checkpoint == null and platform == null) or scene_path.is_empty() or not ResourceLoader.exists(scene_path):
			push_warning("Room garrison has an invalid scene or checkpoint: %s" % str(entry))
			continue
		var packed: PackedScene = load(scene_path) as PackedScene
		if packed == null:
			continue
		var guard: Enemy = packed.instantiate() as Enemy
		if guard == null:
			continue
		guard.name = "InitialGuard%d" % (index + 1)
		guard.position = platform.position if platform != null else checkpoint.position
		guard.set_meta("initial_guard", true)
		add_child(guard)
		guard.add_to_group(&"initial_guard")
		if platform != null and platform.has_method("try_mount_enemy"):
			platform.call("try_mount_enemy", guard)
		var attack_cooldown: Variant = guard.get("_cooldown")
		if attack_cooldown is float or attack_cooldown is int:
			guard.set("_cooldown", maxf(float(attack_cooldown), guard_activation_delay))
		var stationed_points: Array[Vector2] = [platform.global_position if platform != null else checkpoint.global_position]
		guard.set_patrol_points(stationed_points, 0, false)
		spawner.register_existing_enemy(guard)


## ===== 奖励房效果池（P2：一间房依次开多个池，前一个选择立刻影响后一个）=====

## 本房的池子计划：pick 数 = 已入队角色数 + 1（2 人房 3 次、3 人房 4 次）。
## 前两个是三选一、其余是四选一；三者都是同一个普通池（POOL_* 仅为兼容别名，实际按尺寸走 standard）。
func _pool_plan() -> Array:
	## 备战房（打庞贝前）：只开一个普通三选一。
	if single_surprise_pool:
		return [{"type": EffectPoolEngine.POOL_BUILD, "size": 3}]
	var picks: int = clampi(_member_count() + 1, 2, 4)
	var plan: Array = []
	plan.append({"type": EffectPoolEngine.POOL_GROWTH, "size": 3})
	plan.append({"type": EffectPoolEngine.POOL_BUILD, "size": 3})
	for index: int in range(picks - 2):
		plan.append({"type": EffectPoolEngine.POOL_HIGH, "size": 4})
	return plan


## 阶段按"层 × 房序"映射（设计文档附录 A7），加新层时只改这张表。
## 注意：reward_id 是场景里导出的键（floor1_reward / reward1 / reward2 / reward0 / reward3a / reward3b），
## 与场景文件名并不一一对应（floor2_reward1.tscn 的 id 是 reward1）。
func _pool_stage() -> String:
	match reward_id:
		"floor1_reward":
			return "chapter1"
		"reward1", "reward2":
			return "chapter2"
		"reward0":
			return "trio_joined"
		"reward3a":
			return "trio_mid"
		"reward3b":
			return "late"
	return "chapter1"


## 已入队角色数（决定本房有几个池）。
func _member_count() -> int:
	var squad: Node = get_node_or_null("MainlineSquad")
	if squad != null:
		return maxi((squad.get("members") as Array).size(), 1)
	return 1


## 打开第 _pool_index 个池。
func _open_next_pool(ui: CanvasLayer) -> void:
	var plan: Array = _pool_plan()
	_pool_index = int(GameState.effect_pool_progress.get(reward_id, 0))
	if _pool_index >= plan.size():
		_finish_reward_room()
		return
	var spec: Dictionary = plan[_pool_index] as Dictionary
	_current_effects = _resolve_pool(spec)
	if _current_effects.is_empty():
		push_warning("Reward pool produced no candidates; opening the exit so the run can continue")
		_finish_reward_room()
		return
	_build_pool_panel(ui, plan, spec)


## 取本池候选：持久化过就直接复用（重试不重摇），否则用"房间+序号"确定性种子生成。
func _resolve_pool(spec: Dictionary) -> Array[String]:
	var stored: Variant = GameState.effect_pool_current
	if stored is Dictionary:
		var record: Dictionary = stored as Dictionary
		if str(record.get("room", "")) == reward_id and int(record.get("index", -1)) == _pool_index:
			var cached: Array[String] = []
			for value: Variant in record.get("effect_ids", []) as Array:
				cached.append(str(value))
			if not cached.is_empty():
				return cached
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash("%s|%d" % [reward_id, _pool_index])
	var state: Dictionary = GameState.effect_pool_state
	var request: Dictionary = {
		"stage": _pool_stage(),
		"pool_type": str(spec.get("type", EffectPoolEngine.POOL_BUILD)),
		"size": int(spec.get("size", 3)),
		"unlocked": GameState.unlocked_roles(),
		"role_effects": GameState.effect_table(),
		"protection": state.get("protection", {}),
		"lv4_protection": state.get("lv4_protection", {}),
		"starvation": state.get("starvation", {}),
		"lv4_enabled": GameState.lv4_pools_enabled,
	}
	var result: Dictionary = EffectPoolEngine.generate(request, rng)
	GameState.effect_pool_state = {
		"protection": result.get("protection", {}),
		"lv4_protection": result.get("lv4_protection", {}),
		"starvation": result.get("starvation", {}),
	}
	var effect_ids: Array[String] = []
	for value: Variant in result.get("effect_ids", []) as Array:
		effect_ids.append(str(value))
	GameState.effect_pool_current = {"room": reward_id, "index": _pool_index, "effect_ids": effect_ids}
	return effect_ids


## 池名（用于标题）：只描述选项数量，不声称纯数值或机制专用。
func _pool_type_name(pool_type: String) -> String:
	match pool_type:
		EffectPoolEngine.POOL_GROWTH, EffectPoolEngine.POOL_BUILD:
			return "三选一"
	return "四选一"


## 用共享 HUD 层与像素字体搭一个可点、可键盘、可手柄导航的池子面板。
func _build_pool_panel(ui: CanvasLayer, plan: Array, spec: Dictionary) -> void:
	_panel = PanelContainer.new()
	_panel.name = "RewardPool"
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -270
	_panel.offset_right = 270
	_panel.offset_top = -200
	_panel.offset_bottom = 200
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_panel.theme = MenuStyle.paper_theme()
	_panel.add_theme_stylebox_override("panel", MenuStyle.paper_panel())
	ui.add_child(_panel)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_panel.add_child(box)
	var title: Label = Label.new()
	## 用户口径：池子标题只说这一句，房间名/第几次/池子类型都不显示。
	title.text = "选择一个效果"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	box.add_child(title)
	## 选项卡是纸面上的墨色便签：说明里的增益绿/代价红是浅色，压在墨底上才可读。
	var card: StyleBoxFlat = StyleBoxFlat.new()
	card.bg_color = MenuStyle.PAPER_INK
	card.border_color = MenuStyle.PAPER_INK_DIM
	card.set_border_width_all(2)
	var card_focus: StyleBoxFlat = card.duplicate() as StyleBoxFlat
	card_focus.border_color = MenuStyle.PAPER_FACE
	card_focus.set_border_width_all(3)
	var focused: bool = false
	for index: int in range(_current_effects.size()):
		var effect_id: String = _current_effects[index]
		var row: Dictionary = EffectCatalog.effect_row(effect_id)
		var button: Button = Button.new()
		button.text = ""
		button.custom_minimum_size = Vector2(420, 96)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.add_theme_font_size_override("font_size", 13)
		button.add_theme_stylebox_override("normal", card)
		for state: String in ["hover", "focus", "pressed"]:
			button.add_theme_stylebox_override(state, card_focus)
		var description: RichTextLabel = RichTextLabel.new()
		description.name = "EffectDescription"
		description.bbcode_enabled = true
		description.scroll_active = false
		description.mouse_filter = Control.MOUSE_FILTER_IGNORE
		description.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		description.offset_left = 10
		description.offset_right = -10
		description.offset_top = 6
		description.offset_bottom = -6
		description.add_theme_font_size_override("normal_font_size", 13)
		description.add_theme_color_override("default_color", MenuStyle.PAPER_FACE)
		description.text = "%d  %s\n%s" % [index + 1, EffectCatalog.effect_label(effect_id), EffectCatalog.description_bbcode(str(row.get("series_id", "")), int(row.get("level", 1)))]
		button.add_child(description)
		button.pressed.connect(choose_pool_effect.bind(effect_id))
		box.add_child(button)
		if not focused:
			button.grab_focus()
			focused = true


## 领取当前池里的一个效果：立即写入每角色成长，然后开下一个池；全部领完才开出口。
func choose_pool_effect(effect_id: String) -> void:
	var squad: Node = get_node_or_null("MainlineSquad")
	if get_tree().paused or (squad != null and bool(squad.get("cinematic"))):
		return
	if _reward_done or not reward_room or not _current_effects.has(effect_id):
		return
	if reward_id.is_empty():
		return
	if not GameState.grant_effect(effect_id):
		return
	GameState.effect_pool_progress[reward_id] = _pool_index + 1
	GameState.effect_pool_current = {}
	## 血量/护盾与射击计时器沿用旧奖励房的做法（领取后立即生效）
	var player: Player = get_node_or_null("Player") as Player
	if player != null:
		GameState.save_player_state(player.current_hp, player.shield_cells)
		player.shooting_timer.wait_time = player._get_effective_fire_interval()
	if squad != null:
		squad.call("save_party")
		for member: Node in squad.get("members"):
			var timer: Timer = member.get("shooting_timer") as Timer
			if timer != null:
				timer.wait_time = float(member.call("_get_effective_fire_interval"))
	if is_instance_valid(_panel):
		_panel.queue_free()
	_pool_index += 1
	var ui: CanvasLayer = get_node_or_null("UI") as CanvasLayer
	if _pool_index >= _pool_plan().size():
		_finish_reward_room()
		_show_notice("整备完成")
		return
	_show_notice("已领取 %s" % EffectCatalog.effect_label(effect_id))
	if ui != null:
		_open_next_pool(ui)
		return
	## 没有 UI 层（旧场景/自建房间）也不能把玩家困在房里：直接开出口
	push_warning("Reward room has no UI layer for the next pool; opening the exit")
	_finish_reward_room()


## 领取当前池的第 index 个候选（数字键与手柄导航用）。
func choose_pool_index(index: int) -> void:
	if index < 0 or index >= _current_effects.size():
		return
	choose_pool_effect(_current_effects[index])


## 本房全部池子领完：记录已领奖励并开出口。
func _finish_reward_room() -> void:
	_reward_done = true
	if not GameState.claimed_rewards.has(reward_id):
		GameState.claimed_rewards.append(reward_id)
	_activate_exit()


## Route feedback through the shared HUD label (ui.gd owns the node).
func _show_notice(text: String) -> void:
	var ui: CanvasLayer = get_node_or_null("UI") as CanvasLayer
	if ui == null:
		return
	if ui.has_method("show_pickup_notice"):
		ui.call("show_pickup_notice", text)
		return
	# 兜底：万一 ui.gd 没有该方法（旧场景），退回到房间自带的波次标签
	var wave_label: Variant = ui.get("_wave_label")
	if wave_label is Label:
		(wave_label as Label).text = text


## 数字键选中当前池的第 N 个候选；鼠标点击直接走按钮回调。
func _unhandled_input(event: InputEvent) -> void:
	if not reward_room or _reward_done or get_tree().paused:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var choice: int = int(event.keycode) - KEY_1
		if choice >= 0 and choice < _current_effects.size():
			choose_pool_index(choice)
			get_viewport().set_input_as_handled()
