## ===== 第二层战斗回归：实际场景、预警、墙体、阶段、掉落 =====
## 运行：python _tools/testing/validation_runner.py floor2-combat
extends SceneTree

var _world: Node2D ## 隔离测试空间
var _player: Node2D ## 动态加载避免 --script 预编译 autoload 依赖
var _failures: int = 0 ## 汇总失败，保证测试自行退出
var _checks: int = 0 ## 实际运行的断言数
var _enemies: Dictionary = {} ## 实际六场景实例

## autoload 初始化完毕后再动态加载项目脚本。
func _initialize() -> void:
	call_deferred("_run")

## 完整测试入口，保存每项检查结果并返回进程状态。
func _run() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	current_scene = _world
	var player_scene: PackedScene = load("res://scene/player.tscn") as PackedScene
	if player_scene == null:
		_expect(false, "玩家场景可加载")
		_finish()
		return
	_player = player_scene.instantiate() as Node2D
	_world.add_child(_player)
	_player.set_physics_process(false)
	_player.global_position = Vector2(700, 700)
	_reset_player()
	var names: Array[String] = ["hound", "soldier", "scavenger", "rioter", "caster", "skullshatterer"]
	for enemy_name: String in names:
		var path: String = EnemyPaths.scene_path("enemy_reunion_" + enemy_name)
		if enemy_name == "skullshatterer":
			path = "res://resources/enemies/sarkaz/enemy_skullshatterer.tscn"
		var enemy: Node2D = _spawn_enemy(path, Vector2(60 + _enemies.size() * 60, 300))
		if enemy == null:
			_finish()
			return
		_enemies[enemy_name] = enemy
		var cfg: Resource = enemy.get("config") as Resource
		if cfg == null:
			_expect(false, enemy_name + " 配置可加载")
			_finish()
			return
		var frames: SpriteFrames = cfg.get("enemy_frames") as SpriteFrames
		_expect(frames != null and frames.has_animation(&"move") and frames.has_animation(&"death"), enemy_name + " 移动与死亡帧")
		_test_native_sprite_frames(enemy_name, frames)
	await physics_frame
	_test_stats_and_roles()
	var boss: Node2D = _enemies["skullshatterer"] as Node2D
	_test_phases(boss)
	await _test_boss_revision(boss)
	_test_radius(boss)
	await _test_wall_occlusion(boss)
	await _test_melee(boss)
	_test_caster()
	_test_rioter()
	await _test_death_cancellation(boss)
	await _test_scavenger_drop()
	_test_pickup_visual_sizes()
	_world.queue_free()
	_enemies.clear()
	await process_frame
	var audio: Node = root.get_node_or_null("AudioManager")
	if audio != null:
		for voice: Node in audio.get_children():
			if voice is AudioStreamPlayer:
				(voice as AudioStreamPlayer).stop()
				(voice as AudioStreamPlayer).stream = null
	await create_timer(0.1).timeout
	_finish()

## 从真实 tscn 加载敌人，关闭自动寻路保证断言独立。
func _spawn_enemy(path: String, location: Vector2) -> Node2D:
	var scene: PackedScene = load(path) as PackedScene
	_expect(scene != null, path + " 资源加载")
	if scene == null:
		return null
	var enemy: Node2D = scene.instantiate() as Node2D
	_world.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = location
	return enemy

## 清除开发无敌、普通无敌和护盾，明确记录基准生命。
func _reset_player() -> void:
	_player.set("current_hp", 3)
	_player.set("shield_cells", 0)
	_player.set("is_invincible", false)
	_player.set("dev_invincible", false)

## 断言累积失败；不用 assert 中断协程，以免 Godot 无法退出。
func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("PASS: ", label)
	else:
		_failures += 1
		push_error("FAIL: " + label)

## Verify imported native sprite sizes and gutters, including all animation poses.
func _test_native_sprite_frames(enemy_name: String, frames: SpriteFrames) -> void:
	var dimensions_ok: bool = true
	var gutters_ok: bool = true
	var height_ok: bool = true
	var frame_size: int = 384 if enemy_name == "skullshatterer" else 32
	var max_height: int = 14 if enemy_name == "hound" else (296 if enemy_name == "skullshatterer" else 22)
	for animation: StringName in [&"move", &"death"]:
		for index: int in range(frames.get_frame_count(animation)):
			var texture: Texture2D = frames.get_frame_texture(animation, index)
			var image: Image = texture.get_image()
			dimensions_ok = dimensions_ok and image.get_size() == Vector2i(frame_size, frame_size)
			var bounds: Rect2i = image.get_used_rect()
			gutters_ok = gutters_ok and bounds.position.x > 0 and bounds.position.y > 0 and bounds.end.x < frame_size and bounds.end.y < frame_size
			if animation == &"move":
				height_ok = height_ok and bounds.size.y <= max_height
	_expect(dimensions_ok, enemy_name + " imported frame dimensions match native atlas")
	_expect(gutters_ok, enemy_name + " transparent gutters without clipping or adjacent-row bleed")
	_expect(height_ok, enemy_name + " visible height stays within the native sprite bounds")

## 检查数据差异，并实际调用士兵触碰伤害。
func _test_stats_and_roles() -> void:
	var expected: Dictionary = {"hound": [4, 72.0, 0], "soldier": [9, 40.0, 1], "scavenger": [11, 32.0, 2], "rioter": [12, 28.0, 3], "caster": [8, 30.0, 4]}
	for enemy_name: String in expected:
		var enemy: Node2D = _enemies[enemy_name] as Node2D
		var cfg: Resource = enemy.get("config") as Resource
		var stats: Array = expected[enemy_name]
		_expect(int(cfg.get("max_hp")) == int(stats[0]), enemy_name + " HP")
		_expect(is_equal_approx(float(enemy.call("_get_speed")), float(stats[1])), enemy_name + " 速度")
		_expect(int(enemy.get("role")) == int(stats[2]), enemy_name + " 行为角色")
	var fast: Node2D = _spawn_enemy("res://resources/enemies/reunion/enemy_floor2_fast.tscn", Vector2(450, 300))
	_expect(fast != null and is_equal_approx(float(fast.call("_get_speed")), 84.0), "二层突击源石虫二次削速后为84")
	var original_fast: Resource = load("res://resources/enemies/common/enemy_fast.tres") as Resource
	_expect(is_equal_approx(float(original_fast.get("move_speed")), 30.0), "第一层源石虫原速度保留")
	var soldier: Node2D = _enemies["soldier"] as Node2D
	_reset_player()
	soldier.call("_on_touch_body_entered", _player)
	_expect(int(_player.get("current_hp")) == 2, "士兵近战触碰造成一伤")
	_reset_player()

## 验证阈值前后及精确边界，同时确认名称和血条更新。
func _test_phases(boss: Node2D) -> void:
	var cfg: Resource = boss.get("config") as Resource
	_expect(int(cfg.get("max_hp")) == 164, "碎骨 HP164")
	for sample: Array in [[107, 0], [106, 1], [58, 1], [57, 2]]:
		boss.set("current_hp", sample[0])
		boss.call("_try_switch_boss_phase")
		_expect(int(boss.get("_boss_phase")) == int(sample[1]), "碎骨 %dHP 阶段%d" % [int(sample[0]), int(sample[1]) + 1])
	## 共用血条以长度表示生命，标题仅保留专名。
	var hud: Node = boss.get_node_or_null("BossHUD")
	var labels: Array[Node] = hud.find_children("*", "Label", true, false) if hud != null else []
	var bars: Array[Node] = hud.find_children("*", "ProgressBar", true, false) if hud != null else []
	var title: Label = labels[0] as Label if not labels.is_empty() else null
	var bar: ProgressBar = bars[0] as ProgressBar if not bars.is_empty() else null
	_expect(title != null and title.text == "碎骨",
		"Boss HUD 只显示名字，不显示阶段名")
	_expect(bar != null and is_equal_approx(bar.value, 57.0), "Boss HUD 血条更新")

## 生成固定半径标记，返回实际脚本实例以便独立结算。
func _make_marker(source: Node2D, position: Vector2) -> Node2D:
	var script: Script = load("res://scene/floor2/floor2_telegraph.gd") as Script
	var marker: Node2D = Node2D.new()
	marker.set_script(script)
	marker.set("source", source)
	marker.set("duration", 1.2)
	marker.set("blast_radius", 28.0)
	marker.set("damage", 2)
	_world.add_child(marker)
	marker.global_position = position
	marker.set_physics_process(false)
	return marker

## 真实半径内外测试，并验证绘制直接使用同一个 blast_radius。
func _test_radius(boss: Node2D) -> void:
	var script_source: String = FileAccess.get_file_as_string("res://scene/floor2/floor2_telegraph.gd")
	_expect(script_source.contains("draw_circle(Vector2.ZERO, blast_radius") and script_source.contains("offset.length() > blast_radius"), "预警绘制和命中共用 blast_radius")
	for distance: float in [27.9, 28.1]:
		_reset_player()
		_player.global_position = Vector2(800 + distance, 400)
		var marker: Node2D = _make_marker(boss, Vector2(800, 400))
		_expect(is_equal_approx(float(marker.get("duration")), 1.2), "榴弹预警时间1.2秒")
		marker.call("_detonate")
		var expected_hp: int = 1 if distance < 28.0 else 3
		_expect(int(_player.get("current_hp")) == expected_hp, "榴弹距离%.1f 命中边界" % distance)
	_player.global_position = Vector2(700, 700)

## 真实 World 静态碰撞体阻止榴弹伤害和术士视线。
func _test_wall_occlusion(boss: Node2D) -> void:
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var shape: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(4, 80)
	shape.shape = rectangle
	wall.add_child(shape)
	_world.add_child(wall)
	wall.global_position = Vector2(812, 400)
	_player.global_position = Vector2(824, 400)
	_reset_player()
	await physics_frame
	var marker: Node2D = _make_marker(boss, Vector2(800, 400))
	marker.call("_detonate")
	_expect(int(_player.get("current_hp")) == 3, "墙体遮挡榴弹伤害")
	var caster: Node2D = _enemies["caster"] as Node2D
	caster.global_position = Vector2(790, 400)
	_expect(not bool(caster.call("_has_sight", _player.global_position)), "术士隔墙不可见")
	boss.global_position = Vector2(760, 400)
	boss.call("_begin_charge", Vector2(850, 400))
	_expect(float(boss.get("_charge_distance")) < 52.0, "冲锋预警截断到墙前身体半径")
	wall.queue_free()
	await physics_frame
	_player.global_position = Vector2(700, 700)
	caster.global_position = Vector2(300, 300)

## 实际扇形标记：前后、半径/角度边界、起手锁方向、计时与墙遮挡。
func _test_melee(boss: Node2D) -> void:
	## 一阶段（_boss_phase = 0）按设计不挥砍，_begin_melee 会直接返回；
	## 本段测的是二阶段扇形预警的几何边界（半径 38 = phase 1，phase 2 是 48），所以必须用 phase 1。
	boss.set("_boss_phase", 1)
	boss.set("_combo_count", 0)
	boss.set("_combo_pause", 0.0)
	boss.set("_charge_warning", 0.0)
	boss.set("_charge_left", 0.0)
	boss.global_position = Vector2(1200, 400)
	for hazard: Variant in boss.get("_hazards") as Array:
		if is_instance_valid(hazard):
			hazard.queue_free()
	await process_frame
	(boss.get("_hazards") as Array).clear()
	var samples: Array = [[20.0, 0.0, true], [20.0, 180.0, false], [37.9, 0.0, true], [38.1, 0.0, false], [30.0, 59.9, true], [30.0, 60.1, false], [38.0, 0.0, true], [30.0, 60.0, true]]
	for sample: Array in samples:
		_reset_player()
		boss.call("_begin_melee", boss.global_position + Vector2.RIGHT * 30.0)
		var marker: Node2D = (boss.get("_hazards") as Array).back() as Node2D
		marker.set_physics_process(false)
		_player.global_position = boss.global_position + Vector2.from_angle(deg_to_rad(float(sample[1]))) * float(sample[0])
		marker.call("_detonate")
		_expect(int(_player.get("current_hp")) == (1 if bool(sample[2]) else 3), "近战距离%.1f/角度%.1f边界" % [float(sample[0]), float(sample[1])])
		await process_frame
	_reset_player()
	_player.global_position = boss.global_position + Vector2.RIGHT * 30.0
	boss.set("_attack_index", 4)
	boss.call("_begin_melee", _player.global_position)
	var marker: Node2D = (boss.get("_hazards") as Array).back() as Node2D
	marker.set_physics_process(false)
	_expect(is_equal_approx(float(marker.get("duration")), 0.75) and is_equal_approx(float(marker.get("blast_radius")), 38.0) and is_equal_approx(float(marker.get("sector_angle")), deg_to_rad(120.0)) and is_equal_approx(float(marker.get("damage")), 1.5), "横扫预警0.75秒/38px/120度/伤害1.5")
	_expect(int(boss.get("_attack_index")) == 4, "额外近战不覆盖或推进原技能循环")
	boss.call("_physics_process", 0.3)
	## 现行设计：二阶段起"斩击前摇允许移动，扇形预警随身体移动但保持起手朝向"，
	## 只有最后 0.0875 秒的挥刀与恢复停步（README / skullshatterer.gd）。
	_expect(float(boss.get("_melee_warning")) > 0.0 and not (boss.get("_hazards") as Array).is_empty(), "近战前摇期间预警区挂着且尚未结算")
	var visual: Node2D = boss.get("_visual") as Node2D
	var windup_pivot: Vector2 = visual.call("_launcher_origin")
	var windup_angle: float = float(visual.get("weapon_angle"))
	_expect(visual.get("action_name") == "melee_windup" and windup_angle < 0.0, "实际Boss近战起手抬起刺刀")
	_expect((visual.call("_body_transform_scale") as Vector2).is_equal_approx(Vector2.ONE) and is_zero_approx(float(visual.get("body_lean"))), "近战起手保持原画身形")
	marker.call("_physics_process", 0.74)
	_expect(int(_player.get("current_hp")) == 3, "近战前摇结束前不造成伤害")
	boss.call("_physics_process", 0.4)
	_expect(visual.get("action_name") == "slash" and float(visual.get("action_progress")) > 0.0 and int(_player.get("current_hp")) == 3, "实际伤害结算之前武器已开始挥动")
	_player.global_position = boss.global_position + Vector2.UP * 30.0
	_expect(is_equal_approx(marker.rotation, 0.0) and not bool(marker.call("_contains_target", _player.global_position)), "玩家侧移后预警方向仍锁定，退出扇形")
	marker.call("_physics_process", 0.02)
	_expect(int(_player.get("current_hp")) == 3, "侧移到扇形外躲开真实计时横扫")
	boss.call("_physics_process", 0.5)
	_expect(is_equal_approx(float(boss.get("_melee_recovery")), 0.2625) and float(boss.get("_attack_cd")) >= 1.0, "横扫总挥动0.35秒，命中后余下0.2625秒且原攻击至少间隔1秒")
	_expect(visual.get("action_name") == "slash" and is_equal_approx(float(visual.get("action_progress")), 0.25), "横扫结算时独立武器挥动已达25%进度")
	_expect((visual.call("_body_transform_scale") as Vector2).is_equal_approx(Vector2.ONE) and is_zero_approx(float(visual.get("body_lean"))), "横扫时身体保持直立且没有拉伸")
	_expect((visual.call("_launcher_origin") as Vector2).is_equal_approx(windup_pivot) and float(visual.get("weapon_angle")) > windup_angle, "首领横扫只绕握点转动武器")
	await process_frame
	var wall: StaticBody2D = StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var collision: CollisionShape2D = CollisionShape2D.new()
	var rectangle: RectangleShape2D = RectangleShape2D.new()
	rectangle.size = Vector2(4, 60)
	collision.shape = rectangle
	wall.add_child(collision)
	_world.add_child(wall)
	wall.global_position = boss.global_position + Vector2.RIGHT * 15.0
	_player.global_position = boss.global_position + Vector2.RIGHT * 30.0
	_reset_player()
	await physics_frame
	boss.call("_begin_melee", _player.global_position)
	marker = (boss.get("_hazards") as Array).back() as Node2D
	marker.set_physics_process(false)
	marker.call("_detonate")
	_expect(int(_player.get("current_hp")) == 3, "近战真实世界墙体遮挡伤害")
	boss.set("_melee_warning", 0.0)
	boss.set("_melee_recovery", 0.0)
	boss.set("_melee_cd", 0.0)
	_expect(not bool(boss.call("_try_begin_melee", _player.global_position)), "隔墙不启动近战")
	wall.queue_free()
	await physics_frame
	_expect(not bool(boss.call("_try_begin_melee", boss.global_position + Vector2.RIGHT * 44.1)), "44px触发距离外不启动近战")
	boss.set("_charge_warning", 0.9)
	_expect(not bool(boss.call("_try_begin_melee", _player.global_position)), "冲锋预警期间不插入近战")
	boss.set("_charge_warning", 0.0)
	boss.set("_charge_left", 0.5)
	_expect(not bool(boss.call("_try_begin_melee", _player.global_position)), "冲锋移动期间不插入近战")
	boss.set("_charge_left", 0.0)
	boss.call("_spawn_grenade", _player.global_position)
	_expect(not bool(boss.call("_try_begin_melee", _player.global_position)), "榴弹尚未落下不叠加近战前摇")
	for hazard: Variant in boss.get("_hazards") as Array:
		if is_instance_valid(hazard):
			hazard.queue_free()
	await process_frame
	(boss.get("_hazards") as Array).clear()
	for phase: int in range(3):
		boss.set("_boss_phase", phase)
		boss.set("_combo_count", 0)
		boss.set("_melee_cd", 0.0)
		var triggered: bool = bool(boss.call("_try_begin_melee", _player.global_position))
		## 一阶段（_boss_phase = 0）按设计不挥砍（README：二阶段开始才开放挥砍）
		_expect(triggered == (phase > 0), "阶段%d近战触发=%s" % [phase + 1, str(phase > 0)])
		if triggered:
			_expect(is_equal_approx(float(boss.get("_melee_cd")), [3.6, 3.3, 3.0][phase]), "阶段%d独立近战冷却" % (phase + 1))
		boss.set("_melee_warning", 0.0)
		for hazard: Variant in boss.get("_hazards") as Array:
			if is_instance_valid(hazard):
				hazard.queue_free()
		await process_frame
		(boss.get("_hazards") as Array).clear()
	boss.set("_boss_phase", 2)
	boss.set("_combo_count", 0)
	boss.set("_combo_pause", 0.0)
	boss.call("_fire_fan", boss.global_position + Vector2(200, 0))
	_expect((boss.get("_hazards") as Array).size() == 7, "第三阶段七发扇形弹保留")
	for hazard: Variant in boss.get("_hazards") as Array:
		if is_instance_valid(hazard):
			hazard.queue_free()
	await process_frame
	(boss.get("_hazards") as Array).clear()
	boss.set("_melee_warning", 0.0)
	boss.set("_melee_recovery", 0.0)
	boss.set("_charge_warning", 0.0)
	boss.set("_charge_left", 0.0)
	_player.global_position = Vector2(700, 700)
	_reset_player()

## 新机制在真实节点上验证：散射数、停步、爆炸独立和阶段动作。
func _test_boss_revision(boss: Node2D) -> void:
	boss.global_position = Vector2(600, 450)
	_player.global_position = Vector2(900, 450)
	for phase: int in range(2):
		boss.set("_boss_phase", phase)
		boss.call("_fire_grenades", _player.global_position)
		var hazards: Array = boss.get("_hazards") as Array
		_expect(hazards.size() == (3 if phase == 0 else 2), "阶段%d榴弹同时%d枚" % [phase + 1, 3 if phase == 0 else 2])
		_expect((hazards[0] as Node2D).global_position == _player.global_position, "阶段%d一枚锁玩家当前位置" % (phase + 1))
		var dispersed: bool = true
		for index: int in range(1, hazards.size()):
			dispersed = dispersed and (hazards[index] as Node2D).global_position.distance_to((hazards[0] as Node2D).global_position) >= 32.0
		_expect(dispersed, "阶段%d侧枚分散落点" % (phase + 1))
		for hazard: Variant in hazards:
			hazard.queue_free()
		await process_frame
		hazards.clear()
	boss.set("_boss_phase", 1)
	boss.call("_begin_ranged", _player.global_position, 0)
	var origin: Vector2 = boss.global_position
	var visual: Node2D = boss.get("_visual") as Node2D
	boss.call("_physics_process", 0.2)
	_expect(visual.get("action_name") == "grenade_windup", "实际Boss榴弹起手驱动仰天开炮动作")
	_expect(boss.global_position == origin and boss.get("velocity") == Vector2.ZERO and (boss.get("_hazards") as Array).is_empty(), "榴弹抬炮管前摇停步且未提前生成")
	boss.call("_physics_process", 0.2)
	_expect((boss.get("_hazards") as Array).size() == 2, "抬炮管结束同帧释放两枚榴弹")
	boss.call("_physics_process", 0.1)
	_expect(boss.global_position == origin and boss.get("velocity") == Vector2.ZERO, "榴弹发射恢复期保持停步")
	_expect(visual.get("action_name") == "grenade_fire", "实际Boss榴弹发射驱动仰天后坐动作")
	boss.set("_shoot_warning", 0.0)
	boss.set("_shoot_recovery", 0.0)
	for hazard: Variant in boss.get("_hazards") as Array:
		hazard.queue_free()
	await process_frame
	(boss.get("_hazards") as Array).clear()
	var marker: Node2D = _make_marker(boss, Vector2(950, 600))
	marker.call("_detonate")
	var flashes: Array[Node] = get_nodes_in_group(&"floor2_explosion_fx")
	var flash: Node2D = flashes.back() as Node2D
	var explosion_position: Vector2 = flash.global_position
	boss.global_position += Vector2(50, 40)
	_expect(flash.global_position == explosion_position and flash.get_parent() != boss and flash.top_level, "爆炸动画世界位置不随Boss移动")
	boss.global_position = origin
	boss.set("current_hp", 164)
	boss.call("_try_switch_boss_phase")
	boss.set("current_hp", 106)
	boss.call("_try_switch_boss_phase")
	_expect(is_equal_approx(float(boss.call("_get_speed")), 51.2), "突击战术移速加快至51.2")
	_expect(int(boss.call("get_nav_mode")) == 0, "突击战术转为主动追击玩家")
	boss.set("current_hp", 57)
	boss.call("_try_switch_boss_phase")
	_expect(is_equal_approx(float(boss.call("_get_speed")), 59.2), "背水一战移速59.2")
	_expect(int(visual.get("phase_index")) == 2, "实际阶段切换立即传递给刺刀与黑焰视觉驱动")
	boss.call("_begin_charge", boss.global_position + Vector2.RIGHT * 144)
	_expect((boss.get("_hazards") as Array).is_empty(), "冲刺前完全移除箭头标记")
	boss.call("_physics_process", 0.45)
	_expect(boss.global_position == origin and boss.get("velocity") == Vector2.ZERO, "下蹲蓄力原地停步")
	_expect(visual.get("action_name") == "charge_windup" and float(visual.get("crouch_amount")) > 0.0, "实际Boss冲刺状态驱动下蹲蓄力")
	boss.set("_charge_warning", 0.0)
	boss.set("_charge_left", 0.0)
	boss.set("_melee_warning", 0.0)
	boss.set("_melee_recovery", 0.0)
	boss.set("_melee_cd", 0.0)
	boss.set("_combo_count", 0)
	boss.set("_combo_pause", 0.0)
	boss.set("_attack_cd", 999.0)
	_player.global_position = Vector2(700, 700)
	_reset_player()

## 术士实际三发弹幕参数与固定方向，蓄力期间停止移动。
func _test_caster() -> void:
	var caster: Node2D = _enemies["caster"] as Node2D
	caster.set("_aim", Vector2.RIGHT)
	caster.call("_fire_spell")
	var hazards: Array = caster.get("_hazards") as Array
	_expect(hazards.size() == 3, "术士三发扇形法术")
	if hazards.size() == 3:
		var middle: Node2D = hazards[1] as Node2D
		_expect(is_equal_approx(float(middle.get("speed")), 80.0) and is_equal_approx(float(middle.get("max_lifetime")), 2.6), "术士弹幕速度与寿命")
		_expect(middle.get("direction") == Vector2.RIGHT, "术士弹幕锁定方向")
	caster.set("_windup", 0.5)
	_expect(caster.call("_compute_move_direction", 0.1, Vector2(500, 500)) == Vector2.ZERO, "术士蓄力停止移动")

## 暴徒和士兵区分：可见的重击预警、蓄力停步和较高伤害。
func _test_rioter() -> void:
	var rioter: Node2D = _enemies["rioter"] as Node2D
	rioter.call("_begin_smash")
	var hazards: Array = rioter.get("_hazards") as Array
	_expect(hazards.size() == 1, "暴徒生成重击预警")
	if hazards.size() == 1:
		var marker: Node2D = hazards[0] as Node2D
		_expect(float(marker.get("blast_radius")) == 24.0 and float(marker.get("duration")) == 0.85 and is_equal_approx(float(marker.get("damage")), 1.5), "暴徒重击半径24/预警0.85/伤害1.5")
	_expect(rioter.call("_compute_move_direction", 0.1, Vector2(500, 500)) == Vector2.ZERO, "暴徒重击蓄力停步")

## 实际击杀 boss/caster/rioter，排队弹幕回调也不能继续伤害。
func _test_death_cancellation(boss: Node2D) -> void:
	boss.set("_combo_count", 0)
	boss.set("_combo_pause", 0.0)
	## 这一用例断言的是"第三阶段扇形七弹"：先明确把 Boss 停在第三阶段，
	## 否则会继承上一个用例的阶段（2/4/6 弹），与消息不符也不稳定。
	boss.set("_boss_phase", 2)
	(boss.get("_hazards") as Array).clear()
	_reset_player()
	_player.global_position = Vector2(900, 700)
	boss.call("_begin_melee", _player.global_position)
	var melee_marker: Node2D = (boss.get("_hazards") as Array).back() as Node2D
	boss.call("_spawn_grenade", _player.global_position)
	boss.call("_fire_fan", _player.global_position)
	var boss_hazards: Array = (boss.get("_hazards") as Array).duplicate()
	_expect(boss_hazards.size() >= 8, "第三阶段扇形七弹与预警")
	var caster: Node2D = _enemies["caster"] as Node2D
	var caster_hazards: Array = (caster.get("_hazards") as Array).duplicate()
	boss.set("hit_blink_time_left", 0.1)
	boss.call("_set_blink_enabled", true)
	boss.call("_die")
	_expect(float(boss.get("hit_blink_time_left")) == 0.0, "Boss受击闪烁期间死亡仍恢复死亡帧正常颜色")
	caster.call("_die")
	melee_marker.call("_detonate")
	_expect(float(boss.get("_melee_warning")) == 0.0 and float(boss.get("_melee_recovery")) == 0.0, "Boss死亡取消横扫与恢复，已排队横扫不伤害")
	var rioter: Node2D = _enemies["rioter"] as Node2D
	rioter.call("_die")
	for hazard: Variant in boss_hazards + caster_hazards:
		if is_instance_valid(hazard) and hazard.has_method("_on_body_entered"):
			hazard.call("_on_body_entered", _player)
	_expect(int(_player.get("current_hp")) == 3, "Boss死亡无爆炸，已排队弹幕不再伤害")
	_expect(float(boss.get("_charge_warning")) == 0.0 and float(boss.get("_charge_left")) == 0.0, "Boss死亡取消冲锋")
	await process_frame
	var all_freed: bool = true
	for hazard: Variant in boss_hazards + caster_hazards:
		if is_instance_valid(hazard):
			all_freed = false
	_expect(all_freed, "Boss与术士死亡清除全部弹幕/标记")
	_expect(get_nodes_in_group(&"floor2_hazard").is_empty(), "暴徒与Boss危险标记全部取消")

## 验证拾荒者掉落概率与池；强制成功分支验证真实死亡掉落。
func _test_scavenger_drop() -> void:
	var scavenger: Node2D = _enemies["scavenger"] as Node2D
	var cfg: Resource = scavenger.get("config") as Resource
	_expect(is_equal_approx(float(cfg.get("pickup_drop_chance")), 0.33), "拾荒者33%掉落")
	var pool: Array = cfg.get("pickup_drop_configs")
	# 掉落池全部为临时效果道具（永久强化只由奖励房发放）；每个敌种现在有独立小池，不再断言"全池八件"
	_expect(pool.size() >= 3, "拾荒者掉落池按敌种配置（当前 %d 件临时道具）" % pool.size())
	var forced: Resource = cfg.duplicate()
	forced.set("pickup_drop_chance", 1.0)
	scavenger.set("config", forced)
	var before: int = get_nodes_in_group(&"pickup").size()
	scavenger.call("_die")
	scavenger.call("_on_animation_finished")
	var pickups: Array[Node] = get_nodes_in_group(&"pickup")
	_expect(pickups.size() == before + 1, "拾荒者死亡实际掉一个道具")
	if pickups.size() > before:
		var dropped: Resource = pickups.back().get("config") as Resource
		_expect(dropped in pool, "拾荒者实际掉落属于配置池")
	await process_frame

## 实例化全部新旧道具，验证世界显示尺寸与原有拾取范围。
func _test_pickup_visual_sizes() -> void:
	var packed: PackedScene = load("res://scene/pickup.tscn") as PackedScene
	for item_name: String in ["speed", "rapid", "spiral", "shield", "medkit", "pierce", "shockwave", "slowfield"]:
		var pickup: Node2D = packed.instantiate() as Node2D
		var cfg: Resource = load("res://resources/pickups/pickup_%s.tres" % item_name) as Resource
		pickup.set("config", cfg)
		_world.add_child(pickup)
		pickup.global_position = Vector2(1000, 1000)
		var icon: Sprite2D = pickup.get_node("Sprite2D") as Sprite2D
		var displayed: Vector2 = icon.get_rect().size * icon.global_scale.abs()
		_expect(displayed.x > 0.0 and displayed.y > 0.0 and displayed.x <= 16.01 and displayed.y <= 16.01, item_name + " 实际地面图标不超过16px")
		var original: Vector2 = icon.texture.get_size()
		var legacy_unchanged: bool = original.x > 16.0 or original.y > 16.0 or icon.scale == Vector2.ONE
		_expect(legacy_unchanged and is_equal_approx(icon.scale.x, icon.scale.y), item_name + " 等比缩小且原有小图标保持原尺寸")
		var collision: CollisionShape2D = pickup.get_node("CollisionShape2D") as CollisionShape2D
		var circle: CircleShape2D = collision.shape as CircleShape2D
		_expect(circle != null and is_equal_approx(circle.radius, 6.0) and pickup.scale == Vector2.ONE, item_name + " 原有6px拾取半径不受图标缩放影响")
		pickup.queue_free()
	# 掉落分层契约：池里任何一件都不得提供本局永久强化（池按敌种独立配置，只验契约不验件数）
	var pool: Array = load("res://resources/enemies/reunion/enemy_reunion_scavenger.tres").get("pickup_drop_configs")
	_expect(not pool.is_empty(), "掉落池非空（当前 %d 件临时道具）" % pool.size())
	for item: Resource in pool:
		_expect(int(item.get("permanent_damage")) == 0, str(item.get("display_name")) + " 掉落道具不含永久伤害强化")
	# 群怪对策三件套必须真的带对策参数，而不是堆数值
	var pierce: Resource = load("res://resources/pickups/pickup_pierce.tres") as Resource
	var shock: Resource = load("res://resources/pickups/pickup_shockwave.tres") as Resource
	var slow: Resource = load("res://resources/pickups/pickup_slowfield.tres") as Resource
	_expect(int(pierce.get("pierce_count")) == 3, "穿甲弹提供三层穿透")
	_expect(float(shock.get("shockwave_radius")) > 0.0 and int(shock.get("shockwave_damage")) > 0, "震荡弹提供即时范围伤害")
	_expect(float(slow.get("slow_field_multiplier")) < 1.0 and float(slow.get("slow_field_duration")) > 0.0, "滞缓力场提供限时减速区")

## 打印稳定结果标记；延迟退出让测试局部资源先释放。
func _finish() -> void:
	print("FLOOR2_COMBAT_", "PASS" if _failures == 0 else "FAIL", ": checks=", _checks, " failures=", _failures)
	call_deferred("quit", 0 if _failures == 0 else 1)
