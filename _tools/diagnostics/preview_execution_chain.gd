## ===== 预览：狼牙处决与连锁处决的十字斩动画 =====
## 运行: godot --path . --rendering-method gl_compatibility --script res://_tools/diagnostics/preview_execution_chain.gd
## 说明: 真实弑君者与真实敌人，每轮给一排低血目标各挂 4 级破防，触发一次处决让连锁跑完整条。
##       首跳按 4 级破防结算；连锁每跳 = 首跳伤害×75%ⁿ + 本跳目标破防层数×攻击×暴击伤害。
extends SceneTree

const ENEMY_SCENE: String = "res://resources/enemies/common/enemy_basic.tscn"
const HOP_COUNT: int = 4 ## 每轮的目标数与连锁跳数。
const LINE_SPACING: float = 58.0 ## 目标横向间距，便于观察瞬移跳跃。
const BREAK_LEVEL: int = 4 ## 每个目标的破防层数（处决阈值同为 4）。
const ROUND_SECONDS: float = 3.4 ## 一轮演完到下一轮开始的真实秒数。
const SLOW_MOTION: float = 0.45 ## 慢放倍率，十字斩原本只有 0.26 秒。
const ZOOM: float = 2.2 ## 镜头放大，看清刀光和残影。

var world: Node2D ## 隔离战场。
var actor: Variant ## 真实弑君者。
var hud: Label ## 顶部说明。
var targets: Array[Node] = [] ## 本轮生成的目标。

## 等自动加载就绪后开始。
func _initialize() -> void:
	_run.call_deferred()

## 建场并无限循环演示，关掉窗口即退出。
func _run() -> void:
	await process_frame
	var gs: Node = root.get_node("GameState")
	gs.call("reset_run")
	gs.set("role_effect_levels", {"kingslayer": {"ks_wolf_fang": 4}})
	Engine.time_scale = SLOW_MOTION
	DisplayServer.window_set_title("狼牙连锁处决预览")
	_build_world()
	while true:
		await _play_round()

## 背景、地面、镜头、主角与说明；全部用真实资源。
func _build_world() -> void:
	world = Node2D.new()
	world.name = "PreviewWorld"
	root.add_child(world)
	current_scene = world
	var backdrop: CanvasLayer = CanvasLayer.new()
	backdrop.layer = -1
	world.add_child(backdrop)
	var sky: ColorRect = ColorRect.new()
	sky.color = Color(0.07, 0.08, 0.11)
	sky.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(sky)
	var plot: ColorRect = ColorRect.new()
	plot.color = Color(0.16, 0.15, 0.18)
	plot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	plot.offset_top = -120.0
	backdrop.add_child(plot)
	var camera: Camera2D = Camera2D.new()
	camera.zoom = Vector2(ZOOM, ZOOM)
	camera.position = Vector2(LINE_SPACING * float(HOP_COUNT - 1) * 0.5, 6.0)
	world.add_child(camera)
	camera.make_current()
	actor = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.set_script(load("res://scene/actors/squad_actor.gd"))
	actor.role_id = "kingslayer"
	world.add_child(actor)
	actor.set_physics_process(false)
	actor.collision_layer = 0
	actor.global_position = Vector2(-LINE_SPACING, 0.0)
	_build_hud()
	_show_hud("狼牙IV 连锁处决预览（%.2f× 慢放）\n每轮：%d 个目标各 %d 级破防、1 点生命\n首跳按破防结算；连锁每跳 = 首跳×75%%ⁿ + 本跳破防×攻击×暴击" % [SLOW_MOTION, HOP_COUNT, BREAK_LEVEL])

## 顶部说明面板。
func _build_hud() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 1
	world.add_child(layer)
	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.offset_left = 16.0
	panel.offset_top = 16.0
	layer.add_child(panel)
	hud = Label.new()
	hud.modulate = Color(1.0, 0.96, 0.92)
	panel.add_child(hud)

## 刷新说明文本。
func _show_hud(text: String) -> void:
	if hud != null:
		hud.text = text

## 一轮：摆好目标 → 触发首跳处决 → 等连锁演完 → 清场。
func _play_round() -> void:
	_clear_targets()
	for index: int in range(HOP_COUNT):
		_spawn_target(float(index) * LINE_SPACING)
	await create_timer(0.6, true, false, true).timeout
	var first: Node = _first_target()
	if first != null:
		_show_hud("首跳处决 → 连锁中…（第 1/%d 跳已按 %d 级破防结算）" % [HOP_COUNT, BREAK_LEVEL])
		actor.call("_try_execution", first)
	await create_timer(ROUND_SECONDS, true, false, true).timeout

## 生成一个带破防、只留 1 点生命的真实敌人，只关自主移动与接触伤害。
func _spawn_target(x: float) -> void:
	var enemy: Node = (load(ENEMY_SCENE) as PackedScene).instantiate()
	world.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = Vector2(x, 8.0)
	enemy.config = enemy.config.duplicate()
	enemy.config.pickup_drop_chance = 0.0
	enemy.config.defense = 0
	enemy.current_hp = 1.0
	enemy.max_hp = 1
	for node: Node in enemy.find_children("*", "Area2D", true, false):
		(node as Area2D).set_deferred("monitoring", false)
	enemy.call("apply_defense_break", BREAK_LEVEL)
	targets.append(enemy)

## 最靠左的目标作为首跳对象。
func _first_target() -> Node:
	var best: Node = null
	for enemy: Node in targets:
		if enemy == null or not is_instance_valid(enemy) or bool(enemy.get("is_dead")):
			continue
		if best == null or enemy.global_position.x < best.global_position.x:
			best = enemy
	return best

## 清掉上一轮残余。
func _clear_targets() -> void:
	for enemy: Node in targets:
		if is_instance_valid(enemy):
			enemy.queue_free()
	targets.clear()
