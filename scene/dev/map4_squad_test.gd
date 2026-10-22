## ===== 正式0-4双AI测试：原地图与完整波次，不接入正式进度 =====
extends "res://scene/dev/ai_combat_lab.gd"

var _spawner: Node = null
var _wave_log: Array[Dictionary] = []
var _cleared: bool = false
var _spawn_ids: Dictionary = {}

## 提取正式关卡完整战斗节点，移除单人UI/出口/玩家，复用双人HUD与救援。
func _ready() -> void:
	var map: Node = load("res://scene/floor1/floor1_4.tscn").instantiate()
	for child: Node in map.get_children():
		if child.name in [&"Player", &"UI", &"LevelGate"]:
			continue
		map.remove_child(child)
		child.owner = null
		if child.name == &"WaveSpawner":
			_spawner = child
			_spawner.set("enabled", false)
		add_child(child)
	map.free()
	var camera: Camera2D = Camera2D.new()
	camera.position = Vector2(200, 176)
	camera.zoom = Vector2(1.8, 1.8)
	add_child(camera)
	_make_member("w", Vector2(200, 168))
	_make_member("kingslayer", Vector2(232, 168))
	_build_control_marker()
	_overlay = Node2D.new()
	_overlay.z_index = 10
	_overlay.draw.connect(_draw_markers)
	add_child(_overlay)
	_build_hud()
	for button: Node in find_children("*", "Button", true, false):
		if (button as Button).text.begins_with("训练操作"):
			(button as Button).hide()
	_build_lab_controls()
	for member: Node in members:
		var role: String = member.get("role_id")
		member.connect("hp_changed", _on_hp_event.bind(role))
		member.connect("pickup_received", _on_pickup_event.bind(role))
		member.connect("member_downed", _on_down_event.bind(role))
		member.connect("member_revived", _on_revive_event.bind(role))
	child_entered_tree.connect(_on_child_spawned)
	_spawner.connect("wave_started", _on_formal_wave)
	_spawner.connect("all_waves_cleared", _on_formal_clear)
	episode_done = true
	if auto_start:
		_start_first_episode.call_deferred()

## 双AI模式永远不把倒地后幸存者切为人工控制。
func _select_member(_index: int) -> void:
	for member: Node in members:
		member.set("is_controlled", false)
		member.set("ai_move_input", Vector2.ZERO)
		member.set("ai_shoot_input", Vector2.ZERO)

## 正式关卡起点只摆放队员，不布置实验敌人或实验Boss导航。
func _setup_case() -> void:
	_place_pair(Vector2(200, 168), Vector2(232, 168))

## 批量驱动与独立试玩共用相同启动方式。
func begin_episode(chosen_case: String, chosen_seed: int, limit_seconds: float, chosen_mode: String = "duet") -> void:
	super.begin_episode(chosen_case, chosen_seed, limit_seconds, chosen_mode)
	_encounter_active = false
	_spawner.set("enabled", true)
	_spawner.call("_start_next_wave")
	_show_notice("0-4正式六波 · W与弑君者双AI · seed %d" % chosen_seed)

## 保留正式掉落，按既定测试池仅允许移速/医疗/护盾/状态强化。
func _on_child_spawned(child: Node) -> void:
	super._on_child_spawned(child)
	if child is Enemy:
		_enemies.append(child)
		_spawn_ids[child.get_instance_id()] = true
		child.tree_exiting.connect(_on_enemy_exit.bind(child))

## 死亡节点离树前采样真实伤害，避免击杀与末次伤害丢失。
func _on_enemy_exit(enemy: Node) -> void:
	_sample_real_damage()
	var key: int = enemy.get_instance_id()
	if enemy.get("is_dead") and not _counted_dead.has(key):
		_counted_dead[key] = true
		_kills += 1

## 记录波次开始时间与队员状态，不跳波或提前清敌。
func _on_formal_wave(index: int) -> void:
	var config: Resource = _spawner.get("level_config")
	var wave: Resource = config.get("waves")[index]
	_wave_log.append({"index": index + 1, "name": wave.get("wave_name"), "seconds": _seconds, "w_hp": members[0].get("current_hp"), "k_hp": members[1].get("current_hp")})
	print("MAP4_WAVE: " + JSON.stringify(_wave_log.back()))

## 全部六波清空才按既定规则复活未救队员。
func _on_formal_clear() -> void:
	_cleared = true
	for member: Node in members:
		if member.get("is_downed"):
			member.call("revive")

## 实战采样保留父实验室指标，但结束只由正式WaveSpawner决定。
func _physics_process(delta: float) -> void:
	if episode_done:
		return
	_seconds += delta
	for member: Node in members:
		member.set("is_rescuing", false)
	if not failed:
		_update_rescue(delta)
	_sample_members(delta)
	_sample_real_damage()
	_update_hud()
	_overlay.queue_redraw()
	if failed:
		finish_reason = "team_downed"
	elif _cleared:
		finish_reason = "cleared"
	elif _seconds >= _limit:
		finish_reason = "time_limit"
	if finish_reason != "":
		episode_done = true
		print("MAP4_EPISODE: " + JSON.stringify(episode_snapshot()))

## 附带完整波次进度和客观出生数量，区别于单独庞贝实验。
func episode_snapshot() -> Dictionary:
	var result: Dictionary = super.episode_snapshot()
	result["waves"] = _wave_log
	result["spawned"] = _spawn_ids.size()
	result["wave_reached"] = _wave_log.size()
	result["full_level_cleared"] = _cleared
	var survivors: Array[Dictionary] = []
	for enemy: Node in _enemies:
		if not is_instance_valid(enemy) or enemy.get("is_dead"):
			continue
		var point: Vector2 = (enemy as Node2D).global_position
		var config: Resource = enemy.get("config")
		survivors.append({"scene": enemy.scene_file_path, "config": config.resource_path, "hp": enemy.get("current_hp"), "position": [point.x, point.y], "nav_mode": enemy.get("nav_mode"), "patrol_index": enemy.get("patrol_index"), "velocity": str(enemy.get("velocity"))})
	result["survivors"] = survivors
	for key: String in ["boss_valid_routes", "boss_walk_distance", "fixture_downed_role", "patrol_completed_enemies", "patrol_valid_points", "expected_match"]:
		result.erase(key)
	return result

## 不提供单项实验切换按键，避免跑测中改变关卡条件。
func _unhandled_input(_event: InputEvent) -> void:
	pass

## 可视入口按正常速度自动开始正式关卡测试。
func _start_first_episode() -> void:
	for index: int in range(4):
		await get_tree().process_frame
		await get_tree().physics_frame
	begin_episode("map4", 10301, 600.0)

## 正式地图测试说明，不显示实验室单项案例菜单。
func _build_lab_controls() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	_lab_caption = Label.new()
	_lab_caption.position = Vector2(12, 570)
	_lab_caption.theme = _notice.theme
	_lab_caption.add_theme_font_size_override("font_size", 14)
	layer.add_child(_lab_caption)
	_update_lab_caption()

## 双AI无主控，提示完整关卡与有限测试道具池。
func _update_lab_caption() -> void:
	if _lab_caption != null:
		_lab_caption.text = "0-4完整六波 · 双AI自动作战 · 测试掉落：移速 / 医疗 / 护盾 / 状态强化"

## 保留头像心盾，状态行显示真实波次和模拟时间。
func _update_hud() -> void:
	super._update_hud()
	_status.text = "0-4双AI · 第%d/6波 · %.1f秒" % [int(_spawner.get("_current_wave_index")) + 1, _seconds]
