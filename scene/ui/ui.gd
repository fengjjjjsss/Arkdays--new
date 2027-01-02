extends CanvasLayer

## ===== 战斗仪表、开始、暂停与结算画面 =====
## Inherited maps may ready the UI before Player; defer entry-state capture.

signal level_intro_finished ## 标题完整淡出后开始剧情。
var level_intro_playing: bool = false
var _intro_room_mode: ProcessMode = Node.PROCESS_MODE_INHERIT ## 标题结束恢复原房间模式。

enum GameState { START, PLAYING, PAUSED, GAME_OVER, VICTORY }

const MAX_HP: int = 3
const MAX_SHIELD_CELLS: int = 3
const HEART_SIZE: Vector2 = Vector2(24.0, 24.0)
const HEART_SPACING: int = 6
const HEART_TEXTURE: Texture2D = preload("res://resources/texture/heart.png")
const SHIELD_TEXTURE: Texture2D = preload("res://resources/texture/def.png")
## 第一层与第二层共用同一套 UI 主题（字体/配色/面板），避免两章 HUD 逐次漂移
const SHARED_THEME: Theme = preload("res://resources/ui/floor2_shared_theme.tres")
## 剧情广播、奖励和整备提示保留阅读时间。
const NOTICE_DURATION: float = 3.0
const PORTRAITS: Script = preload("res://scene/ui/squad_portraits.gd")
const HUD_ICONS: Script = preload("res://scene/ui/squad_hud_icons.gd")
const SOLO_HEARTS_X: float = 50.0 ## 单人HUD头像右侧的生命起点。
const SOLO_CELLS_Y: float = 39.0 ## 单人HUD储能格紧贴生命下方。
const SOLO_WAVE_Y: float = 56.0 ## 单人HUD波次排在头像与储能格之下。

var _game_state: int = GameState.START
var _player: Player = null
var _wave_spawner: WaveSpawner = null
var _level_gate: Node = null

var _hud: Control = null
var _hearts: Array[TextureRect] = []
var _shield_blocks: Array[TextureRect] = []
var _shield_half_atlas: AtlasTexture = null ## 半格盾图（护盾池残余可能只有 0.5 点）
var _wave_label: Label = null
var _wave_counts: Vector2i = Vector2i.ZERO ## 当前波、总波数。安全房仍复用原节点放教学说明。
var _wave_pulse: Tween = null
## 掉落回到受益者的信息区，广播独立排队。
var _pickup_icons: Array[TextureRect] = []
const MAX_PICKUP_ICONS: int = 6
var _notice: Label = null
var _notice_left: float = 0.0
var _notice_queue: Array[String] = [] ## 只承载剧情、整备等文字广播。
var _notice_frame: int = -1
var _notice_seen: Array[String] = [] ## 同帧W信号与队伍转发去重。

var _solo_portrait: TextureRect = null ## 单人房W头像；队伍HUD接管的房间不显示。
var _solo_cells: HBoxContainer = null ## 单人房W技能格，惊喜I解锁后显示。
var _solo_cell_on: Texture2D = null
var _solo_cell_off: Texture2D = null

var _pause_screen: CanvasLayer = null ## 暂停菜单（scene/ui/pause_menu.gd）。
var _game_over_screen: Control = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_find_game_nodes()
	_connect_signals()
	_build_hud()
	_build_pause_screen()
	_build_game_over_screen()
	# 开局入口在独立的开始界面（scene/title_screen.tscn），房间内直接进入游戏
	_start_game()
	_install_early_flow.call_deferred()
	_capture_entry_checkpoint.call_deferred()
	_show_level_intro()

	## 角色面板已改为 autoload（`scene/ui/character_panel.gd`）：任何房间（含初始房）都自带，
	## 这里不再按场景挂载，避免和 autoload 出现两份。


## 房间树稳定后安装前三层选路，且先于本房检查点。
func _install_early_flow() -> void:
	var flow_script: Script = load("res://scene/world/early_floor_flow.gd") as Script
	flow_script.call("install", get_parent())


## Capture restored HP/shields after every scene child has completed _ready.
func _capture_entry_checkpoint() -> void:
	if get_parent().get_node_or_null("MainlineSquad") != null:
		return
	if is_instance_valid(_player):
		_update_hearts(_player.current_hp)
		_on_shield_changed(_player.shield_cells)
		get_node("/root/GameState").call("capture_room_checkpoint", _player.current_hp, _player.shield_cells)


## 关卡名全屏白字：仅显示清洗后的地图名称，保持原有淡入淡出。
## 映射：map0→0-0 小试牛刀 / map1→0-1 虫虫游乐场 / map2→0-2 旋转木马 /
##       map3→0-3 皇后大道 / map4→0-4 乐此不疲
func _show_level_intro() -> void:
	## 奖励房（含打庞贝前的备战房）不显示"X-Y 关卡名"白字：那里由 W 的剧情开场。
	var file_name: String = get_parent().scene_file_path.get_file().get_basename()
	if get_parent().get_node_or_null("MainlineSquad") != null \
			and (file_name == "floor1_reward" or file_name == "pompeii_reward"):
		return
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var names: Dictionary = {
		"tutorial": "初始房",
		"floor1_0": "0-0 小试牛刀",
		"floor1_1": "0-1 虫虫游乐场",
		"floor1_2": "0-2 旋转木马",
		"floor1_3": "0-3 皇后大道",
		"floor1_5": "0-3 东南巢穴",
		"floor1_4": "0-4 乐此不疲",
		"floor1_rabid_hound": "0-4 见利忘义",
		"floor1_reward": "行军补给",
		"floor1_tutorial_reward": "初次补给",
		"floor2_street": "1-1 废城封锁线",
		"floor2_canal": "1-2 排水暗渠",
		"floor2_yard": "1-3 货运堆场",
		"floor2_reward1": "前线补给",
		"floor2_depot": "1-4 废弃仓库",
		"floor2_junction": "1-5 断桥枢纽",
		"floor2_foundry": "1-6 冶炼车间",
		"floor2_reward2": "战前整备",
		"floor2_arena": "1-7 骨肉何在",
	}
	var chapter3_names: Dictionary = {
		"sandridge": "2-1 沙脊哨道", "quarry": "2-2 碎石矿场", "canyon": "2-3 风蚀峡谷",
		"reward3a": "峡谷补给站", "wreck": "2-4 坠机残骸", "watchtower": "2-5 白骨哨塔",
		"pass": "2-6 白石隘口", "reward3b": "荒原补给站", "camp": "2-7 空营计", "heart": "2-8 魔剑所指"}
	var scene_key: String = RunMode.content_scene(scene.scene_file_path).get_file().get_basename()
	var intro_text: String = str(names.get(scene_key, names.get(scene.name, "")))
	if scene_key.begins_with("chapter3_"):
		intro_text = str(chapter3_names.get(scene_key.trim_prefix("chapter3_"), ""))
	if intro_text.is_empty() and scene.get("room_title") != null:
		intro_text = str(scene.get("room_title"))
	if intro_text == "":
		return
	level_intro_playing = true
	_intro_room_mode = get_parent().process_mode
	get_parent().process_mode = Node.PROCESS_MODE_DISABLED
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "LevelIntro"
	layer.layer = 100
	add_child(layer)
	var label: Label = Label.new()
	label.text = (preload("res://scene/world/room_presentation.gd") as Script).title_without_number(intro_text)
	label.add_theme_font_size_override("font_size", 46)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color(0.1, 0.1, 0.2, 1))
	label.add_theme_constant_override("outline_size", 8)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(label)
	# 淡入淡出
	label.modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_STOP)
	tw.tween_property(label, "modulate:a", 1.0, 0.4)
	tw.tween_interval(2.0)
	tw.tween_property(label, "modulate:a", 0.0, 0.8)
	tw.tween_callback(_finish_level_intro.bind(layer))


## 标题淡出完成后通知队伍管理器，暂停不会推进时序。
func _finish_level_intro(layer: CanvasLayer) -> void:
	layer.queue_free()
	get_parent().process_mode = _intro_room_mode
	level_intro_playing = false
	level_intro_finished.emit()


func _find_game_nodes() -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	_player = scene.get_node_or_null("Player") as Player
	_wave_spawner = scene.get_node_or_null("WaveSpawner") as WaveSpawner
	_level_gate = scene.get_node_or_null("LevelGate")


func _connect_signals() -> void:
	if _player != null:
		_player.hp_changed.connect(_on_hp_changed)
		_player.player_died.connect(_on_player_died)
		_player.shield_changed.connect(_on_shield_changed)
	if _wave_spawner != null:
		_wave_spawner.wave_started.connect(_on_wave_started)
		_wave_spawner.all_waves_cleared.connect(_on_all_waves_cleared)


# =============================================================================
# HUD
# =============================================================================

func _build_hud() -> void:
	_hud = Control.new()
	_hud.name = "HUD"
	_hud.visible = false
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 先挂主题，后建的子节点才会继承第二层同一套字体/配色
	_hud.theme = SHARED_THEME
	add_child(_hud)

	var hearts_box: HBoxContainer = HBoxContainer.new()
	hearts_box.name = "Hearts"
	hearts_box.position = Vector2(12.0, 12.0)
	hearts_box.add_theme_constant_override("separation", HEART_SPACING)
	_hud.add_child(hearts_box)

	for i in MAX_HP:
		var heart: TextureRect = TextureRect.new()
		heart.name = "Heart%d" % i
		heart.texture = HEART_TEXTURE
		heart.custom_minimum_size = HEART_SIZE
		heart.size = HEART_SIZE
		heart.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		heart.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hearts_box.add_child(heart)
		_hearts.append(heart)

	# Shield blocks shown next to the hearts (one block per shield layer)
	var shield_box: HBoxContainer = HBoxContainer.new()
	shield_box.name = "Shields"
	shield_box.position = Vector2(
		12.0 + (MAX_HP * (HEART_SIZE.x + HEART_SPACING)) + HEART_SPACING,
		12.0
	)
	shield_box.add_theme_constant_override("separation", HEART_SPACING)
	_hud.add_child(shield_box)
	_expand_shield_blocks(4)

	_wave_label = Label.new()
	_wave_label.name = "WaveLabel"
	_wave_label.position = Vector2(12.0, 48.0)
	_wave_label.text = ""
	_wave_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wave_label.draw.connect(_draw_waves)
	_hud.add_child(_wave_label)
	var font: Font = _load_pixel_font()
	if font != null:
		_wave_label.add_theme_font_override("font", font)
	_wave_label.add_theme_font_size_override("font_size", 16)
	# 出口不再用文字强引导：清波后由 LevelGate 的世界特效（荧光闪烁）接手。
	# 见 scene/world/level_gate.gd 的荧光信标。

	_notice = Label.new()
	_notice.name = "PickupNotice"
	_notice.anchor_top = 1.0
	_notice.anchor_bottom = 1.0
	_notice.anchor_right = 1.0
	_notice.offset_left = 12.0
	_notice.offset_right = -12.0
	_notice.offset_top = -100.0
	_notice.offset_bottom = -36.0
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.add_theme_font_size_override("font_size", 16)
	_notice.add_theme_color_override("font_color", Color(0.5, 1.0, 0.8))
	_notice.add_theme_color_override("font_outline_color", Color(0.03, 0.04, 0.04))
	_notice.add_theme_constant_override("outline_size", 3)
	_hud.add_child(_notice)
	_build_solo_status()


## 单人房的W头像与技能格：与队伍HUD同款贴图，入队前也能看到自己的储能。
func _build_solo_status() -> void:
	_solo_cell_on = HUD_ICONS.call("cell", true) as Texture2D
	_solo_cell_off = HUD_ICONS.call("cell", false) as Texture2D
	_solo_portrait = TextureRect.new()
	_solo_portrait.name = "SoloPortrait"
	_solo_portrait.texture = PORTRAITS.call("hud_portrait", "w") as Texture2D
	_solo_portrait.position = Vector2(12.0, 12.0)
	_solo_portrait.size = Vector2(32.0, 32.0)
	_solo_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_solo_portrait.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_solo_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_solo_portrait.visible = false
	_hud.add_child(_solo_portrait)
	_solo_cells = HBoxContainer.new()
	_solo_cells.name = "SoloSkillCharges"
	_solo_cells.position = Vector2(SOLO_HEARTS_X, SOLO_CELLS_Y)
	_solo_cells.add_theme_constant_override("separation", 2)
	_solo_cells.visible = false
	_hud.add_child(_solo_cells)


## 没有队伍节点的房间由这里显示W的头像与技能格；生命、护盾右移让出头像位。
func _sync_solo_status() -> void:
	var hearts: Control = _hud.get_node("Hearts") as Control
	var solo: bool = is_instance_valid(_player) and hearts.visible and get_parent().get_node_or_null("MainlineSquad") == null
	_solo_portrait.visible = solo
	var state: Node = get_node_or_null("/root/GameState")
	_solo_cells.visible = solo and state != null and bool(state.get("w_bomb_unlocked"))
	if not solo:
		return
	hearts.position.x = SOLO_HEARTS_X
	(_hud.get_node("Shields") as Control).position.x = SOLO_HEARTS_X + MAX_HP * (HEART_SIZE.x + HEART_SPACING) + HEART_SPACING
	_wave_label.position.y = SOLO_WAVE_Y
	if not _solo_cells.visible:
		return
	var capacity: int = int(state.call("get_skill_capacity", "w"))
	while _solo_cells.get_child_count() < capacity:
		var cell: TextureRect = TextureRect.new()
		cell.custom_minimum_size = Vector2(HUD_ICONS.get("CELL_SIZE"), HUD_ICONS.get("CELL_SIZE"))
		cell.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		cell.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		cell.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_solo_cells.add_child(cell)
	var charges: int = int(_player.get("bomb_cells"))
	for index: int in range(_solo_cells.get_child_count()):
		var icon: TextureRect = _solo_cells.get_child(index) as TextureRect
		icon.visible = index < capacity
		icon.texture = _solo_cell_on if index < charges else _solo_cell_off


## 刷新单人队伍栏与广播倒计时。
func _process(delta: float) -> void:
	var intro: CanvasLayer = get_node_or_null("LevelIntro") as CanvasLayer
	if intro != null:
		var character: Node = get_node_or_null("/root/CharacterPanel")
		var panel_open: bool = character != null and bool(character.call("is_open"))
		var presentation: bool = get_parent().has_node("MissionComplete") or get_parent().has_node("CampaignDialogue")
		intro.visible = not get_tree().paused and not panel_open and not presentation
	if not is_instance_valid(_hud):
		return
	_sync_solo_status()
	if _notice_left > 0.0:
		_notice_left = maxf(0.0, _notice_left - delta)
		if _notice_left <= 0.0 and is_instance_valid(_notice):
			_notice.text = ""
			if not _notice_queue.is_empty():
				_notice.text = _notice_queue.pop_front()
				_notice_left = NOTICE_DURATION


## 同帧转发去重，已用图标呈现的掉落也会由剧情监听器收到完整信号。
func _first_notice(text: String) -> bool:
	var frame: int = Engine.get_process_frames()
	if frame != _notice_frame:
		_notice_frame = frame
		_notice_seen.clear()
	if text in _notice_seen:
		return false
	_notice_seen.append(text)
	return true


## ===== 限时拾取：按角色实际计时绘制，不创建第二套倒计时 =====
class PickupTimers extends Control:
	const CLOCKS: Dictionary = {
		PickupConfig.PickupType.SPEED: &"speed_buff_time_left",
		PickupConfig.PickupType.RAPID: &"rapid_buff_time_left",
		PickupConfig.PickupType.SPIRAL: &"form_buff_time_left",
		PickupConfig.PickupType.MEDKIT: &"_regen_time_left",
		PickupConfig.PickupType.DAMAGE: &"damage_buff_time_left",
		PickupConfig.PickupType.PIERCE: &"pierce_buff_time_left",
	}
	var actor: Player
	var solo_cells: Control
	var textures: Dictionary[StringName, Texture2D] = {}
	var durations: Dictionary[StringName, float] = {}

	## 弑君者的速射和穿透共用一个攻击槽，冲刺也会覆盖该槽。
	static func clock_for(member: Player, kind: int) -> StringName:
		if member is SquadActor and (member as SquadActor).role_id == "kingslayer":
			if kind in [PickupConfig.PickupType.RAPID, PickupConfig.PickupType.PIERCE]:
				return &"attack_override_left"
			if kind == PickupConfig.PickupType.SPIRAL:
				return &"sprint_time_left"
		return CLOCKS.get(kind, &"")

	## 重复拾取刷新同一个槽位。技能格扩容时图标跟随容器移动。
	func track(clock: StringName, texture: Texture2D, duration: float) -> void:
		if clock == &"sprint_time_left":
			textures.erase(&"attack_override_left")
			durations.erase(&"attack_override_left")
		textures[clock] = texture
		durations[clock] = duration
		set_process(true)
		show()
		_process(0.0)

	## 暂停、倒地和提前结算都直接反映在角色的计时器上。
	func _process(_delta: float) -> void:
		if not is_instance_valid(actor):
			queue_free()
			return
		for clock: StringName in textures.keys():
			if float(actor.get(clock)) <= 0.0:
				textures.erase(clock)
				durations.erase(clock)
		if textures.is_empty():
			hide()
			set_process(false)
			return
		if solo_cells != null:
			position = solo_cells.position + Vector2(solo_cells.get_combined_minimum_size().x + 5.0 if solo_cells.visible else 0.0, 0)
		queue_redraw()

	## 图标下缘从右往左收短，末段转暖，保持世界像素采样。
	func _draw() -> void:
		var x: float = 2.0
		for clock: StringName in textures:
			var left: float = float(actor.get(clock))
			var ratio: float = clampf(left / durations[clock], 0.0, 1.0)
			draw_rect(Rect2(x - 1, -1, 14, 15), Color("#0b1726df"))
			draw_texture_rect(textures[clock], Rect2(x, -1, 12, 12), false)
			draw_rect(Rect2(x, 11, ceilf(12.0 * ratio), 2), Color("#ffaf62") if left < 1.0 else Color("#7fe7d2"))
			x += 16.0


## 单人房跟随储能格，队伍房直接排在该成员的技能行末尾。
func _track_pickup(actor: Player, config: PickupConfig, squad: Node) -> void:
	var clock: StringName = PickupTimers.clock_for(actor, config.pickup_type)
	if clock == &"":
		return
	var remaining: float = float(actor.get(clock))
	if remaining <= 0.0:
		return
	var host: Control = _hud
	if squad != null and squad.has_method("pickup_target"):
		host = squad.call("pickup_target", actor, PickupConfig.PickupType.TACTICAL_BATTERY) as Control
		if host == null:
			return
	var key: String = "PickupTimers_" + str(actor.get_instance_id())
	var strip: PickupTimers = host.get_node_or_null(key) as PickupTimers
	if strip == null:
		strip = PickupTimers.new()
		strip.name = key
		strip.actor = actor
		strip.solo_cells = _solo_cells if host == _hud else null
		strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		strip.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		strip.custom_minimum_size = Vector2(0, 10)
		host.add_child(strip)
	strip.track(clock, config.icon_texture, remaining)


## 使用掉落自身贴图，按实际受益者回到血盾、技能行或头像。
func show_pickup_icons(config: PickupConfig, recipients: Array[Player], message: String) -> void:
	_first_notice(message)
	for actor: Player in recipients:
		var target: Control = _solo_portrait
		var squad: Node = get_parent().get_node_or_null("MainlineSquad")
		_track_pickup(actor, config, squad)
		var kind: int = config.pickup_type
		if squad != null and squad.has_method("pickup_target"):
			target = squad.call("pickup_target", actor, kind) as Control
		elif kind in [PickupConfig.PickupType.MEDKIT, PickupConfig.PickupType.ALLY_HEAL]:
			target = _hud.get_node("Hearts") as Control
		elif kind in [PickupConfig.PickupType.SHIELD, PickupConfig.PickupType.ALLY_SHIELD]:
			target = _hud.get_node("Shields") as Control
		elif kind == PickupConfig.PickupType.TACTICAL_BATTERY:
			target = _solo_cells
		var start: Vector2 = actor.get_global_transform_with_canvas().origin - Vector2(0, 24)
		var end: Vector2 = target.get_global_rect().get_center() if target != null and target.is_visible_in_tree() else start - Vector2(0, 20)
		_fly_pickup(config, start, end)


## 短暂上浮后加速归位，密集拾取最多保留六个图标，无文字积压。
func _fly_pickup(config: PickupConfig, start: Vector2, end: Vector2) -> void:
	if _pickup_icons.size() >= MAX_PICKUP_ICONS:
		var oldest: TextureRect = _pickup_icons.pop_front()
		oldest.hide()
		oldest.queue_free()
	var icon: TextureRect = TextureRect.new()
	icon.texture = config.icon_texture
	icon.accessibility_name = config.display_name
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.size = Vector2(20, 20)
	icon.pivot_offset = icon.size * 0.5
	icon.position = start - icon.pivot_offset
	_hud.add_child(icon)
	_pickup_icons.append(icon)
	var motion: Tween = icon.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_STOP)
	motion.tween_property(icon, "position:y", icon.position.y - 10.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	motion.tween_property(icon, "position", end - icon.pivot_offset, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	motion.parallel().tween_property(icon, "scale", Vector2(0.65, 0.65), 0.32)
	motion.tween_property(icon, "modulate:a", 0.0, 0.12)
	motion.tween_callback(_finish_pickup.bind(icon))


## 房间退出后绑定图标的动画会自行停止。
func _finish_pickup(icon: TextureRect) -> void:
	_pickup_icons.erase(icon)
	icon.queue_free()


## 剧情与整备反馈仍使用共享广播。
func show_pickup_notice(text: String) -> void:
	if not is_instance_valid(_notice) or not _first_notice(text):
		return
	if _notice_left > 0.0:
		_notice_queue.append(text)
		return
	_notice.text = text
	_notice_left = NOTICE_DURATION


func _load_pixel_font() -> Font:
	return load("res://resources/font/IPix.ttf") as Font


# =============================================================================
# Screen helpers
# =============================================================================

func _make_screen() -> Control:
	var screen: Control = Control.new()
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return screen


func _make_background(color: Color) -> ColorRect:
	var bg: ColorRect = ColorRect.new()
	bg.color = color
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bg


func _make_label(text: String, offset_y: float, font_size: int, color: Color) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.anchor_left = 0.5
	label.anchor_right = 0.5
	label.anchor_top = 0.5
	label.anchor_bottom = 0.5
	label.offset_left = -160.0
	label.offset_right = 160.0
	label.offset_top = offset_y - 28.0
	label.offset_bottom = offset_y + 28.0
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font: Font = _load_pixel_font()
	if font != null:
		label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


# =============================================================================
# Flow screens
# =============================================================================

## 暂停菜单（继续 / 设置 / 返回标题）由 scene/ui/pause_menu.gd 提供，初始房共用同一实现。
func _build_pause_screen() -> void:
	_pause_screen = (load("res://scene/ui/pause_menu.gd") as Script).new() as CanvasLayer
	_pause_screen.name = "PauseScreen"
	add_child(_pause_screen)
	_pause_screen.connect("resume_requested", _resume_game)


## 全员倒地：短暂红色定格后进入结算档案（失败从头开始，不再原房重试）。
func _build_game_over_screen() -> void:
	_game_over_screen = _make_screen()
	_game_over_screen.name = "GameOverScreen"
	_game_over_screen.visible = false
	add_child(_game_over_screen)

	_game_over_screen.add_child(_make_background(Color(0.12, 0.01, 0.02, 0.72)))
	var label: Label = MenuStyle.label("全员倒地", 52, Color("ef5a4f"), 10)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_game_over_screen.add_child(label)


# =============================================================================
# State transitions
# =============================================================================

func _start_game() -> void:
	_game_state = GameState.PLAYING
	_pause_screen.visible = false
	_game_over_screen.visible = false
	_hud.visible = true
	get_tree().paused = false
	_update_hearts(_player.current_hp if _player != null else MAX_HP)
	if _player != null:
		_on_shield_changed(_player.shield_cells)
	_show_current_wave()


func _pause_game() -> void:
	var squad: Node = get_parent().get_node_or_null("MainlineSquad")
	if squad != null:
		squad.call("set_pause_presentation", true)
	_game_state = GameState.PAUSED
	_pause_screen.call("open")


func _resume_game() -> void:
	var squad: Node = get_parent().get_node_or_null("MainlineSquad")
	if squad != null:
		squad.call("set_pause_presentation", false)
	_game_state = GameState.PLAYING
	_pause_screen.call("close")


## 全员倒地 = 本局结束：定格 1.6 秒（真实时间）后生成档案、删除存档并进入结算画面。
func _show_game_over() -> void:
	var squad: Node = get_parent().get_node_or_null("MainlineSquad")
	if squad != null:
		squad.call("set_pause_presentation", true)
	_game_state = GameState.GAME_OVER
	_game_over_screen.visible = true
	_game_over_screen.modulate.a = 0.0
	var tween: Tween = create_tween()
	tween.tween_property(_game_over_screen, "modulate:a", 1.0, 0.5)
	get_tree().paused = true
	get_tree().create_timer(1.6, true, false, true).timeout.connect(_end_run.bind(false))


## 整局通关（无后续房间的最终清场）同样进入结算档案。
func _show_victory() -> void:
	var squad: Node = get_parent().get_node_or_null("MainlineSquad")
	if squad != null:
		squad.call("set_pause_presentation", true)
	_game_state = GameState.VICTORY
	get_tree().paused = true
	_end_run(true)


func _end_run(victory: bool) -> void:
	if not is_inside_tree():
		return
	get_node("/root/SaveManager").call("end_run", victory)


## 旧的"原房重试"入口：正式流程不再使用（失败改为整局结算），保留给开发与回归脚本。
func _restart_game() -> void:
	# VICTORY = 整局通关结算：重置流程并从第一张图重新开始
	if _game_state == GameState.VICTORY:
		get_tree().paused = false
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null and gs.has_method("reset_run"):
			gs.reset_run()
		get_tree().change_scene_to_file("res://scene/tutorial.tscn")
		return
	# GAME_OVER = death: restore the room-entry retry checkpoint.
	# 【顺序】先解除暂停并重载，恢复存档放最后：中途任何一步出错都不会把玩家
	# 永久留在暂停的 GAME OVER 界面上（存档恢复失败最坏只是回血不全）。
	get_tree().paused = false
	var gs_node: Node = get_node_or_null("/root/GameState")
	if gs_node != null and gs_node.has_method("restore_room_checkpoint"):
		gs_node.call("restore_room_checkpoint")
	get_tree().reload_current_scene()


# =============================================================================
# Signal callbacks
# =============================================================================

func _on_hp_changed(new_hp: float) -> void:
	_update_hearts(new_hp)


## 半格盾图：把盾图标裁剪左半（护盾是伤害池，残余不足一格时用它）。
func _shield_half_texture() -> Texture2D:
	if _shield_half_atlas != null:
		return _shield_half_atlas
	if SHIELD_TEXTURE == null:
		return null
	var atlas: AtlasTexture = AtlasTexture.new()
	atlas.atlas = SHIELD_TEXTURE
	atlas.region = Rect2(0.0, 0.0, float(SHIELD_TEXTURE.get_width()) * 0.5, float(SHIELD_TEXTURE.get_height()))
	## 右半透明占位保留整盾画布，避免半盾被容器二次放大。
	atlas.margin = Rect2(0, 0, float(SHIELD_TEXTURE.get_width()) * 0.5, 0)
	_shield_half_atlas = atlas
	return atlas


## 按当前角色容量补足图标，厚盾与藏品加成可突破初始四格。
func _expand_shield_blocks(required: int) -> void:
	var shield_box: HBoxContainer = _hud.get_node("Shields") as HBoxContainer
	while _shield_blocks.size() < required:
		var block: TextureRect = TextureRect.new()
		block.name = "Shield%d" % _shield_blocks.size()
		block.texture = SHIELD_TEXTURE
		block.custom_minimum_size = HEART_SIZE
		block.size = HEART_SIZE
		block.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		block.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		block.visible = false
		shield_box.add_child(block)
		_shield_blocks.append(block)


## 显示当前角色实际护盾及半格余量。
func _on_shield_changed(new_shield: float) -> void:
	# 护盾是伤害池：1 格 = 1 点，残余不足一格时画半格
	var role: String = _player.effect_role() if is_instance_valid(_player) else "w"
	var maximum: int = int(get_node("/root/GameState").call("get_max_shield_cells", role))
	_expand_shield_blocks(maximum)
	for i in _shield_blocks.size():
		var remaining: float = new_shield - float(i)
		_shield_blocks[i].visible = remaining > 0.0 and i < maximum
		_shield_blocks[i].texture = SHIELD_TEXTURE if remaining >= 1.0 else _shield_half_texture()


func _on_player_died() -> void:
	if get_parent().get_node_or_null("MainlineSquad") == null:
		_show_game_over()


func _on_wave_started(wave_index: int) -> void:
	_set_wave_label(wave_index)


func _on_all_waves_cleared() -> void:
	if get_parent().get_node_or_null("MainlineSquad") != null:
		return
	# 还有下一张图 → 出口弱引导由 LevelGate 的世界特效自行掌灯，这里不再弹文字
	if _level_gate != null and _level_gate.get("next_level_path") != "":
		return
	# 最后一张图通关 → 显示最终胜利结算
	_show_victory()


func _show_current_wave() -> void:
	if _wave_spawner == null:
		return
	var wave_index: int = _wave_spawner.get_current_wave_index()
	if wave_index < 0:
		return
	_set_wave_label(wave_index)


func _set_wave_label(wave_index: int) -> void:
	var total: int = _wave_spawner.level_config.waves.size() if _wave_spawner != null and _wave_spawner.level_config != null else 0
	_display_waves(wave_index + 1, total)
	_pulse_wave()


## 门战与普通战斗共用波次显示，状态相同的目标刷新不重复播放。
func _display_waves(current: int, total: int) -> void:
	var next: Vector2i = Vector2i(clampi(current, 1, maxi(1, total)), total)
	if next == _wave_counts:
		return
	_wave_counts = next
	_wave_label.queue_redraw()


## 新波开始提亮已有标记，连续跳波也只保留一条动画。
func _pulse_wave() -> void:
	if _wave_pulse != null:
		_wave_pulse.kill()
	_wave_label.modulate = Color(1.65, 1.65, 1.4)
	_wave_pulse = _wave_label.create_tween()
	_wave_pulse.tween_property(_wave_label, "modulate", Color.WHITE, 0.48)


## 已过波次实心，当前波抬高并加亮，后续留空。长波次缩小间距。
func _draw_waves() -> void:
	if _wave_counts.y <= 0 or not _wave_label.text.is_empty():
		return
	var step: float = clampf(floorf(168.0 / _wave_counts.y), 4.0, 13.0)
	_wave_label.draw_rect(Rect2(-3, 0, step * _wave_counts.y + 20, 19), Color("#111b28bf"))
	## 旗帜标识波次，与阵型连线和技能菱形区分。
	_wave_label.draw_line(Vector2(2, 3), Vector2(2, 16), Color("#ecdbac"), 2.0)
	_wave_label.draw_colored_polygon(PackedVector2Array([Vector2(3, 3), Vector2(13, 6), Vector2(3, 10)]), Color("#ffe48a"))
	for i: int in range(_wave_counts.y):
		var current: bool = i + 1 == _wave_counts.x
		var height: float = 13.0 if current else 9.0
		var rect: Rect2 = Rect2(16 + i * step, 16 - height, step - 2, height)
		_wave_label.draw_rect(rect, Color("#152431"))
		var tint: Color = Color("#ffe48a") if current else Color("#87cfd9")
		_wave_label.draw_rect(rect.grow(-1.0), tint, i < _wave_counts.x)


## 按真实生命刷新心形格。
func _update_hearts(hp: float) -> void:
	for i in _hearts.size():
		set_heart_fill(_hearts[i], clampf(hp - float(i), 0.0, 1.0))


# =============================================================================
# Input handling
# =============================================================================

## Esc 打开暂停菜单（菜单内的 Esc 由 pause_menu.gd 处理为继续）；
## 失败/通关由结算画面接管，不再在房间内按 Enter 重开。
func _unhandled_input(event: InputEvent) -> void:
	if _game_state == GameState.PLAYING and event.is_action_pressed("ui_cancel"):
		_pause_game()
		get_viewport().set_input_as_handled()


## 全心底图变暗，裁切的亮色覆盖层显示半颗心；队伍HUD共用。
static func set_heart_fill(heart: TextureRect, fraction: float) -> void:
	heart.self_modulate = Color(0.3, 0.3, 0.3, 0.5)
	heart.modulate = Color.WHITE
	var fill: TextureRect = heart.get_node_or_null("HeartFill") as TextureRect
	if fill == null:
		fill = TextureRect.new()
		fill.name = "HeartFill"
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fill.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fill.stretch_mode = TextureRect.STRETCH_SCALE
		heart.add_child(fill)
	fill.visible = fraction > 0.0
	if fraction <= 0.0 or heart.texture == null:
		return
	var atlas: AtlasTexture = AtlasTexture.new()
	atlas.atlas = heart.texture
	atlas.region = Rect2(Vector2.ZERO, Vector2(heart.texture.get_width() * fraction, heart.texture.get_height()))
	fill.texture = atlas
	fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fill.anchor_right = fraction
