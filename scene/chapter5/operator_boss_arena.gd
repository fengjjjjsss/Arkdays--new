## ===== 干员Boss试炼场：三人小队对战单名干员Boss（F1入口，不写正式进度） =====
## 复用三人训练的队员、AI、救援与HUD，换成第二层竞技场的32×24地形；
## 数字键1–4选择 能天使/德克萨斯/艾雅法拉/安洁莉娜，R重置，P暂停Boss时钟。
extends "res://scene/dev/squad_test.gd"

const MAP_SCENE: String = "res://scene/floor2/floor2_arena.tscn"
const BOSS_KEYS: Array[String] = ["enemy_exusiai", "enemy_texas", "enemy_eyjafjalla", "enemy_angelina"]
const PARTY_ORIGIN: Vector2 = Vector2(232.0, 232.0)
const BOSS_POINT: Vector2 = Vector2(248.0, 88.0)
const MAP_SIZE: Vector2 = Vector2(512.0, 384.0)
const PHASE_NAMES: Dictionary = {&"wait": "整备", &"ready": "就绪", &"windup": "起手", &"active": "技能中", &"cooldown": "冷却"}

var boss: OperatorBoss = null ## 当前Boss；死亡后保留到下一次选择或重置。
var _boss_hud: BossHud = null
var _boss_status: Label = null
var _camera: Camera2D = null
var _last_boss_key: String = ""

## 只提取地图瓦片，不启动原关卡的波次与UI；三人与HUD沿用训练夹具。
func _ready() -> void:
	skull_training = true
	var map: Node = load(MAP_SCENE).instantiate()
	for child_name: String in ["GroundTileMapLayer", "OverLayTileMapLayer"]:
		var geometry: Node = map.get_node_or_null(child_name)
		if geometry == null:
			continue
		map.remove_child(geometry)
		geometry.owner = null
		add_child(geometry)
	map.free()
	_camera = Camera2D.new()
	_camera.zoom = Vector2(2.25, 2.25)
	_camera.limit_left = 0
	_camera.limit_top = 0
	_camera.limit_right = int(MAP_SIZE.x)
	_camera.limit_bottom = int(MAP_SIZE.y)
	add_child(_camera)
	for index: int in range(3):
		_make_member(["w", "kingslayer", "skullshatterer"][index], PARTY_ORIGIN + Vector2(16.0 * float(index), 0.0))
	_build_control_marker()
	_overlay = Node2D.new()
	_overlay.z_index = 10
	_overlay.draw.connect(_draw_markers)
	add_child(_overlay)
	_build_hud()
	_build_boss_status()
	_select_member(0)
	_camera.global_position = (members[0] as Node2D).global_position
	_show_notice("干员Boss试炼场：1能天使 2德克萨斯 3艾雅法拉 4安洁莉娜 · R重置 · P暂停Boss")

## 镜头跟随主控；Boss血条与技能状态每帧刷新。
func _process(_delta: float) -> void:
	if not members.is_empty():
		_camera.global_position = (members[controlled_index] as Node2D).global_position
	if _boss_hud != null and is_instance_valid(boss):
		_boss_hud.refresh()
	_refresh_boss_status()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		var key: Key = (event as InputEventKey).physical_keycode
		if key >= KEY_1 and key <= KEY_4:
			spawn_boss(BOSS_KEYS[int(key - KEY_1)])
			return
		if key == KEY_P and is_instance_valid(boss):
			boss.active = not boss.active
			_show_notice("Boss已暂停" if not boss.active else "Boss继续")
			return
		if key == KEY_T:
			if not _last_boss_key.is_empty():
				spawn_boss(_last_boss_key)
			return
	super._unhandled_input(event)

## 换一名Boss：清掉上一名、弹体、倒地身体与领域残留，队伍满状态重来。
func spawn_boss(key: String) -> void:
	reset_room()
	_last_boss_key = key
	var scene: PackedScene = load(EnemyPaths.scene_path(key)) as PackedScene
	boss = scene.instantiate() as OperatorBoss
	boss.position = BOSS_POINT
	add_child(boss)
	_encounter_active = true
	if _boss_hud != null:
		_boss_hud.queue_free()
	_boss_hud = BossHud.new()
	add_child(_boss_hud)
	_boss_hud.setup(boss, "OperatorBossHUD")
	_show_notice("%s 入场（首次技能约%.0f秒后）" % [boss.config.display_name, boss.data.first_skill_delay])

## 重置：Boss、弹体、领域与倒地身体全部清除，队员回到起点。
func reset_room() -> void:
	for group: StringName in [&"enemy", &"bullet", &"enemy_bullet", &"pickup", &"skull_grenade", &"operator_boss_corpse"]:
		for node: Node in get_tree().get_nodes_in_group(group):
			node.queue_free()
	boss = null
	if _boss_hud != null:
		_boss_hud.queue_free()
		_boss_hud = null
	failed = false
	_encounter_active = false
	rescue_progress = 0.0
	_rescue_states.clear()
	for index: int in range(members.size()):
		members[index].call("reset_member")
		members[index].set_physics_process(true)
		(members[index] as Node2D).position = PARTY_ORIGIN + Vector2(16.0 * float(index), 0.0)
		_ais[index].set("enabled", true)
		if _ais[index].has_method("reset_brain"):
			_ais[index].call("reset_brain")
	_select_member(0)

## 右上角：当前Boss技能阶段与剩余时间（测试读数，不进正式HUD）。
func _build_boss_status() -> void:
	var canvas: CanvasLayer = get_node("SquadHUD") as CanvasLayer
	_boss_status = Label.new()
	_boss_status.position = Vector2(860, 60)
	_boss_status.size = Vector2(280, 60)
	_boss_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_boss_status.add_theme_font_size_override("font_size", 13)
	_boss_status.theme = load("res://resources/ui/floor2_shared_theme.tres") as Theme
	canvas.add_child(_boss_status)

func _refresh_boss_status() -> void:
	if _boss_status == null:
		return
	if not is_instance_valid(boss) or boss.is_dead:
		_boss_status.text = "" if boss == null else "已击败 · 按T再战"
		return
	var phase: String = str(PHASE_NAMES.get(boss.skill_phase, String(boss.skill_phase)))
	var seconds: float = boss.data.skill_duration - boss.skill_elapsed if boss.skill_phase == &"active" else boss.skill_left
	_boss_status.text = "技能：%s %.1fs%s" % [phase, maxf(seconds, 0.0), "" if boss.active else "（暂停）"]
