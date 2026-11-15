## =============================================================================
## dev_menu.gd - 开发者调试菜单（autoload: DevMenu）
## =============================================================================
## 按 F1 呼出/关闭。功能：
##   - 关卡跳转：直达教程、全部四章战斗房与奖励房（满血重新开始目标图）
##   - 无敌开关：**全队成员**（W / 弑君者 / 碎骨，训练场同样）免死
##   - 跳过当前波次：快速验证后续波次
## 面板全部代码构建，不依赖场景资源；process_mode=ALWAYS 暂停时也可用。
## =============================================================================
extends CanvasLayer

## 可跳转的关卡列表（测试用）——名称与关卡白字对齐（0-x xxx）
const LEVELS: Array[Dictionary] = [
	{"name": "第二层 · 初始房", "path": "res://scene/floor2/floor2_start.tscn", "index": 7},
	{"name": "第四层 · 初始房", "path": "res://scene/chapter4/chapter4_start.tscn", "index": 27},
	{"name": "0-0 小试牛刀", "path": "res://scene/floor1/floor1_0.tscn", "index": 0},
	{"name": "0-1 虫虫游乐场", "path": "res://scene/floor1/floor1_1.tscn", "index": 1},
	{"name": "0-2 旋转木马（与虫虫游乐场平行）", "path": "res://scene/floor1/floor1_2.tscn", "index": 2},
	{"name": "第一层 · 补给商铺", "path": "res://scene/chapter4/chapter4_shop_floor1.tscn", "index": 2},
	{"name": "0-3 皇后大道", "path": "res://scene/floor1/floor1_3.tscn", "index": 3},
	{"name": "备战补给（庞贝之前）", "path": "res://scene/pompeii_reward.tscn", "index": 4},
	{"name": "0-4 乐此不疲", "path": "res://scene/floor1/floor1_4.tscn", "index": 5},
	{"name": "0-4 卡普阿 · 见利忘义（战斗模式）", "path": RunMode.LAYER1_HOUND_ROOM, "index": 5},
	{"name": "行军补给（奖励房）", "path": "res://scene/floor1/floor1_reward.tscn", "index": 6},
	{"name": "1-1 废城封锁线", "path": "res://scene/floor2/floor2_street.tscn", "index": 7},
	{"name": "1-2 排水暗渠", "path": "res://scene/floor2/floor2_canal.tscn", "index": 8},
	{"name": "1-3 货运堆场", "path": "res://scene/floor2/floor2_yard.tscn", "index": 9},
	{"name": "前线补给（奖励房）", "path": "res://scene/floor2/floor2_reward1.tscn", "index": 10},
	{"name": "1-4 废弃仓库", "path": "res://scene/floor2/floor2_depot.tscn", "index": 11},
	{"name": "1-5 断桥枢纽", "path": "res://scene/floor2/floor2_junction.tscn", "index": 12},
	{"name": "1-6 冶炼车间", "path": "res://scene/floor2/floor2_foundry.tscn", "index": 13},
	{"name": "战前整备（奖励房）", "path": "res://scene/floor2/floor2_reward2.tscn", "index": 14},
	{"name": "1-7 骨肉何在", "path": "res://scene/floor2/floor2_arena.tscn", "index": 15},
	{"name": "行军补给 · 骨肉何在", "path": "res://scene/chapter3/chapter3_reward0.tscn", "index": 16},
	{"name": "2-1 沙脊哨道", "path": "res://scene/chapter3/chapter3_sandridge.tscn", "index": 17},
	{"name": "2-2 碎石矿场", "path": "res://scene/chapter3/chapter3_quarry.tscn", "index": 18},
	{"name": "2-3 风蚀峡谷", "path": "res://scene/chapter3/chapter3_canyon.tscn", "index": 19},
	{"name": "峡谷补给站（奖励房）", "path": "res://scene/chapter3/chapter3_reward3a.tscn", "index": 20},
	{"name": "2-4 坠机残骸", "path": "res://scene/chapter3/chapter3_wreck.tscn", "index": 21},
	{"name": "2-5 白骨哨塔", "path": "res://scene/chapter3/chapter3_watchtower.tscn", "index": 22},
	{"name": "2-6 白石隘口", "path": "res://scene/chapter3/chapter3_pass.tscn", "index": 23},
	{"name": "荒原补给站（奖励房）", "path": "res://scene/chapter3/chapter3_reward3b.tscn", "index": 24},
	{"name": "2-7 空营计", "path": "res://scene/chapter3/chapter3_camp.tscn", "index": 25},
	{"name": "2-8 魔剑所指", "path": "res://scene/chapter3/chapter3_heart.tscn", "index": 26},
	{"name": "2-8 不灭旗帜（战斗模式）", "path": "res://scene/battle/layer2/layer2_sentinel.tscn", "index": 26},
	{"name": "2-8 马拉松大赛（战斗模式）", "path": "res://scene/battle/layer2/layer2_piercer.tscn", "index": 26},
	{"name": "第二层 · 交错封锁", "path": "res://scene/floor2/floor2_hard.tscn", "index": 11},
	{"name": "第二层 · 工业围剿", "path": "res://scene/floor2/floor2_extreme.tscn", "index": 12},
	{"name": "第三层 · 岩隘交火", "path": "res://scene/chapter3/chapter3_hard.tscn", "index": 21},
	{"name": "第三层 · 荒原合围", "path": "res://scene/chapter3/chapter3_extreme.tscn", "index": 22},
	{"name": "第四章 · 龙门框架路线", "path": "res://scene/chapter4/chapter4_room.tscn", "index": 27},
	{"name": "第四章 · 挚彼之手（Boss战）", "path": "res://scene/chapter4/chapter4_boss.tscn", "index": 36},
	{"name": "第四章 · 感染者的归宿（开发直达）", "path": "res://scene/chapter4/chapter4_hidden.tscn", "index": 34},
]

var _panel: Control = null
var _open: bool = false
var _level_list: VBoxContainer = null ## 房间按钮随当前模式刷新。
var _level_list_mode: String = ""
var _invincible: bool = false
var _invincible_button: Button = null
var _ai_controller: Node = null
var _ai_button: Button = null
var _inventory_panel: Control = null ## 当前效果或藏品表格。


## 仅调试构建创建开发面板；Release 不注册 F1 输入或开发节点钩子。
func _ready() -> void:
	if not OS.is_debug_build():
		set_process_unhandled_input(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10  # 盖在所有场景 UI 之上
	_build_panel()
	## 无敌是"全员无敌"（用户要求）：开关是 autoload 上的状态，换房/新招募的队员节点
	## 一进树就补上本地标记（标记存在节点上，重建场景会丢）。
	get_tree().node_added.connect(_on_node_added)


## 新节点进树时补打无敌标记：队员脚本（Player/SquadActor/SkullActor）都带 dev_invincible。
func _on_node_added(node: Node) -> void:
	if _invincible and node.get("dev_invincible") != null:
		node.set("dev_invincible", true)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_F1:
		_toggle()
		get_viewport().set_input_as_handled()


func _toggle() -> void:
	if _inventory_panel != null:
		_inventory_panel.call("close")
	_open = not _open
	_panel.visible = _open
	if _open:
		if _level_list_mode != RunMode.current():
			_refresh_level_list()
		_refresh_player_status()


## 构建面板（居中 VBox + 半透明底）
func _build_panel() -> void:
	_panel = Control.new()
	_panel.name = "DevMenu"
	_panel.visible = false
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_panel)

	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.0, 0.0, 0.0, 0.78)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.add_child(bg)

	var training_button: Button = Button.new()
	training_button.text = "双人训练 · W / 弑君者"
	training_button.set_anchors_preset(Control.PRESET_CENTER)
	training_button.offset_left = 195.0
	training_button.offset_right = 485.0
	training_button.offset_top = -250.0
	training_button.offset_bottom = -210.0
	training_button.pressed.connect(_goto_squad_training)
	_panel.add_child(training_button)

	var skull_button: Button = Button.new()
	skull_button.text = "三人训练 · 碎骨 / 高台"
	skull_button.set_anchors_preset(Control.PRESET_CENTER)
	skull_button.offset_left = 195.0
	skull_button.offset_right = 485.0
	skull_button.offset_top = -100.0
	skull_button.offset_bottom = -60.0
	skull_button.pressed.connect(_goto_skull_training)
	_panel.add_child(skull_button)

	var lab_button: Button = Button.new()
	lab_button.text = "AI实战测试场 · 双AI"
	lab_button.set_anchors_preset(Control.PRESET_CENTER)
	lab_button.offset_left = 195.0
	lab_button.offset_right = 485.0
	lab_button.offset_top = -200.0
	lab_button.offset_bottom = -160.0
	lab_button.pressed.connect(_goto_ai_combat_lab)
	_panel.add_child(lab_button)
	var map4_button: Button = Button.new()
	map4_button.text = "0-4实战 · W / 弑君者双AI"
	map4_button.set_anchors_preset(Control.PRESET_CENTER)
	map4_button.offset_left = 195.0
	map4_button.offset_right = 485.0
	map4_button.offset_top = -150.0
	map4_button.offset_bottom = -110.0
	map4_button.pressed.connect(_goto_map4_dual_ai)
	_panel.add_child(map4_button)

	var chapter3_button: Button = Button.new()
	chapter3_button.text = "2-1 沙脊哨道 · 章三入口"
	chapter3_button.set_anchors_preset(Control.PRESET_CENTER)
	chapter3_button.offset_left = 195.0
	chapter3_button.offset_right = 485.0
	chapter3_button.offset_top = -50.0
	chapter3_button.offset_bottom = -10.0
	chapter3_button.pressed.connect(_goto_chapter3_entry)
	_panel.add_child(chapter3_button)


	var box: VBoxContainer = VBoxContainer.new()
	box.position = Vector2(0.0, 0.0)
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.anchor_top = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = -180.0
	box.offset_right = 180.0
	box.offset_top = -280.0
	box.offset_bottom = 280.0
	box.add_theme_constant_override("separation", 5)
	_panel.add_child(box)

	box.add_child(_make_title("DEV MENU"))

	var hint: Label = Label.new()
	hint.text = "F1 关闭 | 测试用功能"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)

	## 所有房间共用直达入口；第四章名单从现行地图注册表读取。
	box.add_child(_make_title("直达所有房间"))
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.name = "LevelScroll"
	scroll.custom_minimum_size = Vector2(360.0, 320.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_level_list = VBoxContainer.new()
	_level_list.name = "LevelList"
	_level_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_level_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_level_list)
	_refresh_level_list()

	# 无敌开关
	_invincible_button = Button.new()
	_invincible_button.text = "无敌: OFF"
	_invincible_button.custom_minimum_size = Vector2(320.0, 40.0)
	_invincible_button.pressed.connect(_toggle_invincible)
	box.add_child(_invincible_button)

	# 跳过当前波次
	var skip_btn: Button = Button.new()
	skip_btn.text = "跳过当前波次"
	skip_btn.custom_minimum_size = Vector2(320.0, 40.0)
	skip_btn.pressed.connect(_skip_wave)
	box.add_child(skip_btn)

	# 第五层：清空整房（驻军、堡垒、卫队、残骸），不结算正常击杀
	var clear_btn: Button = Button.new()
	clear_btn.text = "清空整房（第五层）"
	clear_btn.custom_minimum_size = Vector2(320.0, 40.0)
	clear_btn.pressed.connect(_clear_room)
	box.add_child(clear_btn)

	# AI 托管开关（自动测试用；未来可复用人机队友）
	_ai_button = Button.new()
	_ai_button.text = "AI 托管: OFF"
	_ai_button.custom_minimum_size = Vector2(320.0, 40.0)
	_ai_button.pressed.connect(_toggle_ai)
	box.add_child(_ai_button)

	for kind: String in ["effect", "collectible"]:
		var inventory_button: Button = Button.new()
		inventory_button.text = "效果 · 获取 / 删除" if kind == "effect" else "藏品 · 获取 / 删除"
		inventory_button.set_anchors_preset(Control.PRESET_CENTER)
		inventory_button.offset_left = 195.0
		inventory_button.offset_right = 485.0
		inventory_button.offset_top = 0.0 if kind == "effect" else 50.0
		inventory_button.offset_bottom = inventory_button.offset_top + 40.0
		_panel.add_child(inventory_button)
		inventory_button.pressed.connect(_open_inventory.bind(kind))
	var operator_button: Button = Button.new()
	operator_button.text = "干员Boss试炼场 · 1-4选Boss"
	operator_button.set_anchors_preset(Control.PRESET_CENTER)
	operator_button.offset_left = 195.0
	operator_button.offset_right = 485.0
	operator_button.offset_top = 100.0
	operator_button.offset_bottom = 140.0
	operator_button.pressed.connect(_goto_operator_boss_arena)
	_panel.add_child(operator_button)
	_inventory_panel = load("res://scene/dev/dev_inventory_panel.gd").new() as Control
	_panel.add_child(_inventory_panel)

## 从两个独立入口打开对应的一张表。
func _open_inventory(kind: String) -> void:
	_inventory_panel.call("open", kind)

func _make_title(text: String) -> Label:
	var title: Label = Label.new()
	title.text = text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	return title


## 模式变更后刷新房间按钮，保证战斗模式入口与当前局一致。
func _refresh_level_list() -> void:
	_level_list_mode = RunMode.current()
	for child: Node in _level_list.get_children():
		_level_list.remove_child(child)
		child.queue_free()
	for lv: Dictionary in room_entries():
		var btn: Button = Button.new()
		btn.text = "进入 %s" % (preload("res://scene/world/room_presentation.gd") as Script).title_without_number(str(lv["name"]))
		btn.custom_minimum_size = Vector2(320.0, 30.0)
		btn.pressed.connect(_goto_level.bind(lv))
		_level_list.add_child(btn)


## 保留旧章节入口，并从唯一地图注册表补齐第四章全部房间。
func room_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = [{"name": "教程 · 初始房", "path": "res://scene/tutorial.tscn", "index": 0}]
	var paths: Dictionary = {"res://scene/tutorial.tscn": true}
	for entry: Dictionary in LEVELS:
		var scene_path: String = str(entry["path"])
		if scene_path == RunMode.LAYER1_HOUND_ROOM and not RunMode.is_battle():
			continue
		if scene_path.contains("/chapter4/") and not scene_path.ends_with("chapter4_room.tscn"):
			continue
		entries.append(entry.duplicate(true))
		paths[scene_path] = true
	var decoded: Variant = JSON.parse_string(FileAccess.get_file_as_string(Chapter4Route.REGISTRY_PATH))
	if not decoded is Dictionary:
		push_error("DevMenu: 第四章房间注册表无法读取")
		return entries
	var rooms: Array = (decoded as Dictionary).get("rooms", [])
	var tier_indices: Dictionary = {"normal": 27, "hard": 29, "event": 29, "extreme": 34, "hidden": 34, "reward": 35, "boss": 36}
	for value: Variant in rooms:
		if not value is Dictionary:
			continue
		var room: Dictionary = value as Dictionary
		if not bool(room.get("dev_visible", true)):
			continue
		var scene_path: String = str(room.get("scene_path", ""))
		if scene_path.is_empty() or paths.has(scene_path):
			continue
		entries.append({"name": str(room.get("title", room.get("id", ""))), "path": scene_path,
			"index": int(tier_indices.get(str(room.get("tier", "normal")), 27))})
		paths[scene_path] = true
	## 第五层固定战斗图（4普通/4难/3高难）：单图试玩，出口走第五层独立选路（只给未走图）。
	var floor5: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://resources/config/chapter5_rooms.json"))
	if floor5 is Dictionary:
		var first5: Array = (floor5 as Dictionary).get("rooms", []) as Array
		if not first5.is_empty():
			## 测试性质的串联入口：显式路径串 普通→难→高难，每档只选未走图，走完回开始界面。
			entries.append({"name": "第五层 · 选路试玩（测试：普通→难→高难）", "path": str((first5[0] as Dictionary).get("scene_path", "")), "index": 38,
				"chapter5_plan": [str((first5[0] as Dictionary).get("id", "")), "hard", "extreme"]})
		for room: Variant in (floor5 as Dictionary).get("rooms", []):
			var path5: String = str((room as Dictionary).get("scene_path", ""))
			if not path5.is_empty() and not paths.has(path5):
				entries.append({"name": "第五层 · " + str((room as Dictionary).get("title", "")), "path": path5, "index": 38})
				paths[path5] = true
	var early_registry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EarlyFloorRoute.REGISTRY))
	for room: Dictionary in early_registry.get("rooms", []):
		var path: String = str(room.get("scene_path", ""))
		if str(room.get("tier", "")) != "event" or paths.has(path):
			continue
		var floor_number: int = int(room["chapter"])
		entries.append({"name": "第%d层 · %s" % [floor_number, str(room["title"])], "path": path, "index": 6 if floor_number == 1 else 11 if floor_number == 2 else 21})
		paths[path] = true
	return entries


## 切换关卡：保留本局积累的成长（用户要求），把目标关当成满血重新进场
func _goto_level(lv: Dictionary) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		## 只重置"这一关"的进场状态；伤害/移速/射速/防爆/容量/已领奖励由 GameState 保留。
		gs.call("jump_to_level", int(lv["index"]))
		if int(lv["index"]) >= 5:
			gs.set("kingslayer_unlocked", true) # 后续关卡调试跳转保留该阶段已招募队友。
		if RunMode.content_scene(str(lv["path"])).contains("chapter3_"):
			gs.set("skullshatterer_unlocked", true)
			gs.set("w_bomb_unlocked", true)
		gs.set("run_timer_active", true) # 从开始界面直达时也计本局时间（结算档案显示）。
	## 第五层选路试玩入口带显式路径串；其余直达第五层图时清掉旧路径串，按默认选路开新路线。
	if lv.has("chapter5_plan"):
		load("res://scene/chapter5/chapter5_preview_route.gd").call("set_plan", lv["chapter5_plan"] as Array)
	elif str(lv["path"]).contains("/chapter5/"):
		load("res://scene/chapter5/chapter5_preview_route.gd").call("clear")
	# 场景切换后旧 AIController 随场景释放，标记失效（下次开启时重建）
	_ai_controller = null
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.paused = false
		var target: String = RunMode.scene_for(str(lv["path"]), false)
		tree.change_scene_to_file(target)
	_close()


## 打开独立双人训练，保持正式关卡跳转列表和当前存档接口。
func _goto_squad_training() -> void:
	_ai_controller = null
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scene/squad_test.tscn")
	_close()


## 无敌开关：给**每一名队员**都打上 dev_invincible（原来只给了 player 组里的第一个人）
func _toggle_invincible() -> void:
	_invincible = not _invincible
	_invincible_button.text = "无敌: %s" % ("ON" if _invincible else "OFF")
	_apply_invincible()


## 把开关状态写到全队：player 组内的每个成员（含训练场的 W/弑君者/碎骨）都覆盖，
## 未进组的队员节点由 `_on_node_added` 兜住。
func _apply_invincible() -> void:
	for member: Node in get_tree().get_nodes_in_group(&"player"):
		member.set("dev_invincible", _invincible)


## 跳过当前波次：调 WaveSpawner.force_complete_current_wave()
func _skip_wave() -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var spawner: Node = scene.get_node_or_null("WaveSpawner")
	if spawner != null and spawner.has_method("force_complete_current_wave"):
		spawner.call("force_complete_current_wave")
		print("[DevMenu] 已跳过当前波次")
	else:
		print("[DevMenu] 当前场景无 WaveSpawner")


## 第五层明确的“清整房”开发动作；其他章节没有该接口时不做任何事。
func _clear_room() -> void:
	var scene: Node = get_tree().current_scene
	var spawner: Node = scene.get_node_or_null("WaveSpawner") if scene != null else null
	if spawner != null and spawner.has_method("debug_clear_room"):
		spawner.call("debug_clear_room")
		print("[DevMenu] 已清空整房")
	else:
		print("[DevMenu] 当前场景不支持清空整房")


func _refresh_player_status() -> void:
	var members: Array[Node] = get_tree().get_nodes_in_group(&"player")
	if not members.is_empty():
		## 全队共用同一个开关：读任意一名队员即可，并顺手把状态补齐到全队。
		_invincible = bool(members[0].get("dev_invincible"))
		_apply_invincible()
		_invincible_button.text = "无敌: %s" % ("ON" if _invincible else "OFF")
	# 场景切换后旧控制器已释放：用 is_instance_valid 防悬垂引用
	var scene: Node = get_tree().current_scene
	var squad: Node = scene.get_node_or_null("MainlineSquad") if scene != null else null
	if squad != null:
		_ai_button.text = "AI 托管: %s" % ("ON" if bool(squad.get("player_autoplay")) else "OFF")
	elif _ai_controller != null and is_instance_valid(_ai_controller):
		_ai_button.text = "AI 托管: ON"
	else:
		_ai_button.text = "AI 托管: OFF"


## AI 托管开关：开启时在当前场景实例化 AIController 并接管玩家；
## 关闭时先停用控制器（清空写回输入并同步 ai_enabled=false）再销毁
func _toggle_ai() -> void:
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var squad: Node = scene.get_node_or_null("MainlineSquad")
	if squad != null:
		var value: bool = not bool(squad.get("player_autoplay"))
		squad.call("set_player_autoplay", value)
		_ai_button.text = "AI 托管: %s" % ("ON" if value else "OFF")
		return
	if _ai_controller == null or not is_instance_valid(_ai_controller):
		var controller: Node = preload("res://scene/squad/ai_controller.gd").new()
		controller.name = "AIController"
		var player: Node = get_tree().get_first_node_in_group("player")
		if player != null:
			controller.set("target_body", player)
		scene.add_child(controller)
		_ai_controller = controller
		_ai_button.text = "AI 托管: ON"
		print("[DevMenu] AI 托管已开启")
	else:
		# 先停用（控制器会清空输入并同步 ai_enabled=false），再销毁
		_ai_controller.set("enabled", false)
		_ai_controller.queue_free()
		_ai_controller = null
		_ai_button.text = "AI 托管: OFF"
		var player: Node = get_tree().get_first_node_in_group("player")
		if player != null:
			player.set("ai_enabled", false)
			player.set("ai_move_input", Vector2.ZERO)
			player.set("ai_shoot_input", Vector2.ZERO)
		print("[DevMenu] AI 托管已关闭")


func _close() -> void:
	_inventory_panel.call("close")
	_open = false
	_panel.visible = false

## 单独进入AI实战测试场，不影响正式关卡进度。
func _goto_ai_combat_lab() -> void:
	_open = false
	_panel.hide()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scene/ai_combat_lab.tscn")

## 独立正式0-4双AI跑测入口，保留本局原始关卡配置。
func _goto_map4_dual_ai() -> void:
	_open = false
	_panel.hide()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scene/map4_squad_test.tscn")

## 三人训练复用正式角色技能，不招募或修改正式队伍存档。
func _goto_skull_training() -> void:
	_ai_controller = null
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scene/skull_squad_test.tscn")
	_close()

## 干员Boss试炼场：三人小队对单名干员Boss，不写正式进度。
func _goto_operator_boss_arena() -> void:
	_ai_controller = null
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scene/operator_boss_arena.tscn")
	_close()

## 章三入口：直接进第三章第一关（P0 空场），用于逐关验收。
func _goto_chapter3_entry() -> void:
	_ai_controller = null
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scene/chapter3/chapter3_sandridge.tscn")
	_close()
