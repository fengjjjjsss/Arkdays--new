## ===== 本轮优化的新增系统回归：精英/道具/音频/弱引导/Boss =====
## 覆盖：精英倍率与专属音效、穿透弹、即时冲击波、滞缓力场、限时伤害、
##       医疗延迟再生、脚步特殊地板判定、出口信标（z序与特效节点）、
##       庞贝血条与名字、碎骨榴弹天降标记、AudioManager 限流与射击静音。
extends SceneTree

var _world: Node2D
var _player: Node2D
var _checks: int = 0
var _failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_world = Node2D.new()
	root.add_child(_world)
	current_scene = _world
	var poly: NavigationPolygon = NavigationPolygon.new()
	poly.vertices = PackedVector2Array([Vector2.ZERO, Vector2(600, 0), Vector2(600, 600), Vector2(0, 600)])
	poly.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	var region: NavigationRegion2D = NavigationRegion2D.new()
	region.navigation_polygon = poly
	_world.add_child(region)
	_player = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(_player)
	_player.set_physics_process(false)
	_player.set("dev_invincible", true)
	_player.global_position = Vector2(120, 120)
	await physics_frame
	await physics_frame

	_test_config_contract()
	await _test_elite_configs()
	await _test_pierce()
	await _test_shockwave()
	await _test_slow_field()
	_test_timed_damage_and_regen()
	await _test_audio_contract()
	await _test_elite_death_does_not_softlock()
	await _test_exit_guide()
	await _test_boss_hud()
	await _test_boss_hud_parity()
	await _test_boss_drop_deferred()
	await _test_boss_low_hp_glow()
	await _test_grenade_fall()
	await _test_special_floor_footsteps()
	_test_drop_pool_layers()
	_test_speed_budget()
	await _test_chapter1_ui_parity()

	_world.queue_free()
	await process_frame
	## 退出前释放音频播放引用，让无窗口测试的音频线程完成收尾。
	for node: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		var player: AudioStreamPlayer = node as AudioStreamPlayer
		player.stop()
		player.stream = null
	await create_timer(0.1).timeout
	print("REBALANCE_%s: %d checks, %d failures"
		% ["PASS" if _failures == 0 else "FAIL", _checks, _failures])
	quit(0 if _failures == 0 else 1)


func _expect(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)


## 配置契约：enemy.gd 读到的每个字段都必须真实存在于 EnemyConfig。
## 这条断言直接对应过真实事故：`_play_elite_death_sfx` 读了并不存在的
## `elite_death_sfx`，Godot 的非法属性访问中断整个 `_die()` → 精英不释放 →
## 波次永不清空 → 庞贝战里两个精英自爆虫一炸就整局卡死。
func _test_config_contract() -> void:
	var config: Resource = load("res://resources/enemies/reunion/enemy_reunion_rioter_elite.tres") as Resource
	_expect(config != null, "精英配置可加载")
	if config == null:
		return
	var names: Array[String] = []
	for entry: Dictionary in config.get_property_list():
		names.append(str(entry.get("name", "")))
	_expect("elite_death_sfx" in names, "EnemyConfig 声明了 elite_death_sfx（缺失会让 _die 中断→卡死）")
	for field: String in ["is_elite", "elite_hp_multiplier", "elite_damage_multiplier",
			"elite_scale", "elite_tint", "phase_hp_thresholds"]:
		_expect(field in names, "EnemyConfig 声明了 %s" % field)


## 【核心回归】真的杀死一个精英：必须真出树、清波计数必须归零。
## 上一轮只断言了精英数值而没真的杀，所以漏掉了那个卡死 bug。
func _test_elite_death_does_not_softlock() -> void:
	## --script模式下autoload尚未注册，不能在编译期引用依赖GameState的类。
	var spawner: Node = (load("res://scene/combat/wave_spawner.gd") as Script).new() as Node
	_world.add_child(spawner)
	await physics_frame
	for scene_path: String in ["res://resources/enemies/common/enemy_bomber_elite.tscn",
			"res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn",
			"res://resources/enemies/reunion/enemy_reunion_caster_elite.tscn"]:
		var elite: Node2D = (load(scene_path) as PackedScene).instantiate() as Node2D
		_world.add_child(elite)
		elite.global_position = Vector2(420, 420)
		await physics_frame
		spawner.call("register_existing_enemy", elite)
		_expect((spawner.get("_alive_enemies") as Array).size() == 1,
			"%s 登记进清波计数" % scene_path)
		elite.call("_take_damage", int(elite.get("max_hp")) * 10)
		_expect(bool(elite.get("is_dead")), "%s 被击杀" % scene_path)
		var freed: bool = false
		for frame: int in range(150):
			await process_frame
			if not is_instance_valid(elite):
				freed = true
				break
		_expect(freed, "%s 死亡后真正出树（否则波次永不清空→整局卡死）" % scene_path)
		_expect((spawner.get("_alive_enemies") as Array).is_empty(),
			"%s 死亡后清波计数归零" % scene_path)
	spawner.queue_free()
	await process_frame


## 端到端"走进出口真的换场景"放在 _tools/tests/floor2/test_floor2_flow.gd 里验证。
## 原因：本 harness 是 `--script` 启动的 SceneTree，运行时再懒编译 player.gd 会报
## 「Identifier not found: GameState」（项目已知坑：autoload 静态标识符在懒编译时
## 尚未注册）。flow harness 全程只用 change_scene_to_file，没有这个时序问题，
## 所以出口的端到端验证归它；这里负责"形状节点存在 + body_entered 真的触发"。
func _test_exit_guide() -> void:
	var gate: Area2D = (load("res://scene/world/level_gate.gd") as Script).new() as Area2D
	gate.set("next_level_path", "")  # 不真换场景：只验证触发链路
	_world.add_child(gate)
	gate.global_position = Vector2(300, 300)
	await physics_frame
	# 代码里 new() 出来的节点没有显式名字，Godot 会自动叫 "@CollisionShape2D@N"，
	# 所以按类型递归查找而不是按名字。
	var shapes: Array[Node] = gate.find_children("*", "CollisionShape2D", true, false)
	var shape_node: CollisionShape2D = shapes[0] as CollisionShape2D if not shapes.is_empty() else null
	_expect(shape_node != null, "出口 Area2D 带着 CollisionShape2D（缺失则 body_entered 永不触发）")
	_expect(shape_node != null and shape_node.shape != null, "出口碰撞形状有实际的 Shape2D")
	_expect(gate.z_index > 0, "出口 z_index 抬到地面瓦片之上（原来被地面盖住）")
	var polygon_children: int = 0
	for child: Node in gate.get_children():
		if child is Polygon2D:
			polygon_children += 1
	# 荧光信标 + 荧光核 = 2 个绘制节点；大箭头与引导流光已按要求移除
	_expect(polygon_children == 2,
		"出口只有荧光信标与荧光核两个绘制节点（实际 %d，大箭头应已移除）" % polygon_children)
	gate.call("activate")
	await physics_frame
	_expect(bool(gate.get("gate_active")), "出口可激活")
	_expect(shape_node != null and not shape_node.disabled, "激活后碰撞形状启用")
	# 真的把玩家挪进触发区，断言 Area2D 收到物体
	var entered: Array = []
	gate.body_entered.connect(func(body: Node) -> void: entered.append(body))
	_player.global_position = gate.global_position
	for frame: int in range(6):
		await physics_frame
	_expect(not entered.is_empty(), "玩家走进出口时 body_entered 触发（出口真的能用）")
	# 荧光必须真的在闪：采样两个时刻的 alpha
	var first: float = 0.0
	for frame: int in range(6):
		gate.call("_process", 0.03)
	await process_frame
	first = float((gate.get("_beacon") as Polygon2D).modulate.a)
	for frame: int in range(30):
		gate.call("_process", 0.03)
	await process_frame
	var second: float = float((gate.get("_beacon") as Polygon2D).modulate.a)
	_expect(not is_equal_approx(first, second), "荧光透明度随时间变化（真的在闪烁，非静态图标）")
	_player.global_position = Vector2(120, 120)
	gate.queue_free()
	await process_frame


## 【核心回归】Boss 在物理回调里被打死时，掉落必须延迟生成。
## 真实触发链：子弹 Area2D 命中 → hit_enemy → Boss._die → _drop_all_pickups。
## 那一刻物理服务器正在 flushing queries，同步 add_child(Area2D) 会报
## 「Can't change this state while flushing queries」并中断，道具直接丢失。
func _test_boss_drop_deferred() -> void:
	var boss: Node2D = (load("res://resources/enemies/common/enemy_boss.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(boss)
	boss.set_physics_process(false)
	boss.global_position = Vector2(520, 520)
	await physics_frame
	# 一个覆盖玩家的触发区：它的 body_entered 回调就是"物理回调内"的现场
	var trigger: Area2D = Area2D.new()
	trigger.collision_layer = 1
	trigger.collision_mask = 2
	var circle: CircleShape2D = CircleShape2D.new()
	circle.radius = 40.0
	var shape: CollisionShape2D = CollisionShape2D.new()
	shape.shape = circle
	trigger.add_child(shape)
	_world.add_child(trigger)
	trigger.global_position = Vector2(120, 120)
	# 前面的精英测试会留下掉落物，所以这里看"击杀前后的增量"而不是绝对数量
	var baseline: int = get_nodes_in_group(&"pickup").size()
	# 【坑】GDScript 的 lambda 按值捕获局部变量，`killed = true` 改不到外面；
	# 必须用数组/字典这类引用类型的容器来带回结果。
	var state: Array = [false, -1]  # [killed, pickups_counted_during_flush]
	trigger.body_entered.connect(func(body: Node) -> void:
		if body != _player or bool(state[0]):
			return
		state[0] = true
		# 在物理回调内部击杀 Boss，复现报错现场
		boss.call("_take_damage", 9999)
		state[1] = get_nodes_in_group(&"pickup").size() - baseline
	)
	_player.global_position = Vector2(120, 120)
	for frame: int in range(8):
		await physics_frame
	_expect(bool(state[0]), "物理回调内成功击杀 Boss（复现真实触发链）")
	_expect(int(state[1]) == 0, "杀 Boss 的当下不生成道具（同步生成会撞 flushing queries）")
	for frame: int in range(6):
		await process_frame
	var spawned: int = get_nodes_in_group(&"pickup").size() - baseline
	_expect(spawned >= 4, "延迟一帧后 Boss 掉落真的出现（实际 %d 件）" % spawned)
	for node: Node in get_nodes_in_group(&"pickup"):
		node.queue_free()
	boss.queue_free()
	trigger.queue_free()
	await process_frame


## 庞贝全阶段闪烁、转阶段燃烧及闪现燃尽效果必须独立且自动清理。
func _test_boss_low_hp_glow() -> void:
	var boss: Node2D = (load("res://resources/enemies/common/enemy_boss.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(boss)
	boss.global_position = Vector2(560, 560)
	boss.set_physics_process(false)
	await physics_frame
	var sprite: AnimatedSprite2D = boss.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	_expect(boss.get("_glow_tween") != null, "庞贝满血出生即启动红黄闪烁")
	_expect(boss.get_node_or_null("PhaseFlame") == null, "转阶段前没有持续燃烧")
	await create_timer(0.15).timeout
	var initial_color: Color = sprite.modulate
	await create_timer(0.4).timeout
	_expect(not sprite.modulate.is_equal_approx(initial_color), "满血时红黄闪烁颜色持续变化")
	boss.set("current_hp", 20)
	boss.call("_check_glow", 0.2)
	var flame: Node2D = boss.get_node_or_null("PhaseFlame") as Node2D
	_expect(flame != null and flame.is_in_group("pompeii_flame"), "半血转阶段后点燃持续火焰")
	boss.call("_check_glow", 0.2)
	_expect(get_nodes_in_group("pompeii_flame").size() == 1, "火焰重复更新不重复创建")
	var checkpoint: Marker2D = Marker2D.new()
	checkpoint.name = "WFlameTest"
	_world.add_child(checkpoint)
	checkpoint.global_position = Vector2(640, 560)
	var departure: Vector2 = boss.global_position
	boss.call("_do_teleport")
	_expect(boss.global_position == checkpoint.global_position, "庞贝闪现到实际宽路检查点")
	var remnants: Array[Node] = get_nodes_in_group("pompeii_embers")
	_expect(remnants.size() == 1, "闪现离开后生成独立燃尽动画")
	if not remnants.is_empty():
		var residue: Node2D = remnants[0] as Node2D
		_expect(residue.global_position == departure, "燃尽动画固定在闪现出发点")
		boss.global_position += Vector2(20, 0)
		_expect(residue.global_position == departure, "Boss移动不会拖走原地余烬")
	await create_timer(0.8).timeout
	_expect(get_nodes_in_group("pompeii_embers").is_empty(), "短燃尽动画播完自动释放")
	boss.call("_die")
	await process_frame
	_expect(get_nodes_in_group("pompeii_flame").is_empty(), "死亡立即清理持续火焰")
	boss.queue_free()
	checkpoint.queue_free()
	await process_frame


## 精英配置：倍率折算成 max_hp / damage_multiplier，并标记 is_elite。
## 注意：必须真正入树（_ready 才跑 _apply_config），free() 一个游离实例什么都测不到。
func _test_elite_configs() -> void:
	var cases: Dictionary = {
		"res://resources/enemies/common/enemy_bomber_elite.tscn": [2, 5, 1.0],
		"res://resources/enemies/reunion/enemy_reunion_caster_elite.tscn": [8, 20, 1.5],
		"res://resources/enemies/reunion/enemy_reunion_rioter_elite.tscn": [14, 35, 1.5],
	}
	for path: String in cases:
		var packed: PackedScene = load(path) as PackedScene
		_expect(packed != null, path + " 可加载")
		if packed == null:
			continue
		var elite: Node2D = packed.instantiate() as Node2D
		_expect(elite != null, path + " 可实例化")
		if elite == null:
			continue
		_world.add_child(elite)
		elite.set_physics_process(false)
		elite.global_position = Vector2(560, 60)
		await physics_frame
		var expected: Array = cases[path]
		_expect(bool(elite.get("is_elite")), path + " 标记为精英")
		_expect(int(elite.get("max_hp")) == int(expected[1]), path + " 精英血量倍率折算")
		_expect(int(elite.get("current_hp")) == int(expected[1]), path + " 精英满血入场")
		_expect(is_equal_approx(float(elite.get("damage_multiplier")), float(expected[2])),
			path + " 精英伤害倍率")
		var sprite: AnimatedSprite2D = elite.get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
		## 按实际世界画布验证倍率，兼容首层四倍密度图集。
		var world_width: float = 0.0
		if sprite != null and sprite.sprite_frames != null:
			world_width = sprite.sprite_frames.get_frame_texture(&"move", 0).get_width() * sprite.scale.x
		var config: Resource = elite.get("config") as Resource
		var body_width: float = 32.0 * float(config.get("body_sprite_scale"))
		_expect(is_equal_approx(world_width, body_width * float(config.get("elite_scale"))), path + " 精英世界体型倍率")
		_expect(elite.get_node_or_null("EliteOutline") != null, path + " 精英残影节点存在")
		elite.queue_free()
		await process_frame
	# 普通敌人不受影响
	var normal: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_rioter.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(normal)
	normal.set_physics_process(false)
	normal.global_position = Vector2(560, 120)
	await physics_frame
	_expect(not bool(normal.get("is_elite")), "普通暴徒不是精英")
	## 基础血量随平衡调整变化，这里只验证普通敌人不吃精英倍率：等于配置值。
	_expect(int(normal.get("max_hp")) == int((normal.get("config") as Resource).get("max_hp")), "普通暴徒血量不变")
	_expect(normal.get_node_or_null("EliteOutline") == null, "普通敌人没有残影节点")
	normal.queue_free()
	await process_frame


## 穿透弹：一发穿透 N 个敌人，同一敌人不重复扣血。
func _test_pierce() -> void:
	var targets: Array[Node2D] = []
	for index: int in range(4):
		var enemy: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_soldier.tscn") as PackedScene).instantiate() as Node2D
		_world.add_child(enemy)
		enemy.set_physics_process(false)
		enemy.global_position = Vector2(200 + index * 14, 300)
		targets.append(enemy)
	await physics_frame
	await physics_frame
	_player.global_position = Vector2(120, 300)
	var bullet: Node2D = (load("res://scene/bullet.tscn") as PackedScene).instantiate() as Node2D
	bullet.set("damage", 1)
	bullet.set("pierce_remaining", 2)
	bullet.call("setup", Vector2.RIGHT)
	_world.add_child(bullet)
	bullet.call("launch_from", _player.global_position, _player.global_position + Vector2(18, 0))
	for frame: int in range(40):
		await physics_frame
	var hit_count: int = 0
	for enemy: Node2D in targets:
		if float(enemy.get("current_hp")) < float(enemy.get("max_hp")):
			hit_count += 1
	_expect(hit_count == 3, "穿甲弹一发命中三个敌人（实际 %d）" % hit_count)
	for enemy: Node2D in targets:
		enemy.queue_free()
	await process_frame


## 即时冲击波：半径内受伤、半径外不受影响。
func _test_shockwave() -> void:
	var near: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_soldier.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(near)
	near.set_physics_process(false)
	near.global_position = _player.global_position + Vector2(30, 0)
	var far: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_soldier.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(far)
	far.set_physics_process(false)
	far.global_position = _player.global_position + Vector2(200, 0)
	await physics_frame
	var config: Resource = load("res://resources/pickups/pickup_shockwave.tres") as Resource
	var applied: bool = bool(_player.call("apply_pickup", config))
	_expect(applied, "震荡弹在命中范围内敌人时被消耗")
	_expect(float(near.get("current_hp")) < float(near.get("max_hp")), "冲击波伤害半径内敌人")
	_expect(float(far.get("current_hp")) == float(far.get("max_hp")), "冲击波不伤半径外敌人")
	_expect(not get_nodes_in_group(&"shockwave_fx").is_empty(), "冲击波使用独立的 shockwave_fx 节点")
	_expect(get_nodes_in_group(&"floor2_explosion_fx").is_empty(), "冲击波与爆炸特效(floor2_explosion_fx)不混用")
	near.queue_free()
	far.queue_free()
	await process_frame


## 滞缓力场：敌人减速、卡角判定不被误触发、过期后恢复。
func _test_slow_field() -> void:
	var enemy: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_soldier.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(enemy)
	enemy.set_physics_process(false)
	enemy.global_position = _player.global_position + Vector2(20, 0)
	await physics_frame
	var field: Node2D = (load("res://scene/effects/slow_field.gd") as Script).new() as Node2D
	field.set("slow_multiplier", 0.4)
	field.set("radius", 80.0)
	field.set("duration", 1.0)
	_world.add_child(field)
	field.global_position = _player.global_position
	await physics_frame
	await physics_frame
	_expect(is_equal_approx(float(enemy.get("external_slow_multiplier")), 0.4), "力场把敌人减速到 0.4")
	_expect(is_equal_approx(float(enemy.call("_get_speed")), 16.0), "减速后有效速度下降（40×0.4）")
	_expect(is_equal_approx(float(enemy.call("_nominal_speed")), 40.0), "名义速度不受减速影响（卡角阈值用）")
	# 该敌人关闭了 _physics_process，直接推进衰减计时验证恢复
	enemy.call("_update_external_slow", 2.0)
	_expect(is_equal_approx(float(enemy.get("external_slow_multiplier")), 1.0), "力场过期后敌人恢复原速")
	enemy.queue_free()
	await process_frame


## 限时伤害不写本局永久属性；医疗包改为延迟再生。
func _test_timed_damage_and_regen() -> void:
	# 静态引用 GameState 会在 --script 启动时早于 autoload 注册编译失败，
	# 因此这里和其它 harness 一样走动态节点查找。
	var gs: Node = root.get_node_or_null("GameState")
	_expect(gs != null, "GameState autoload 存在")
	var before_bonus: int = int(gs.get("damage_bonus")) if gs != null else 0
	_player.call("apply_pickup", load("res://resources/pickups/pickup_pierce.tres"))
	if gs != null:
		_expect(int(gs.get("damage_bonus")) == before_bonus, "掉落道具不写本局永久伤害")
	_expect(int(_player.get("bullet_pierce")) == 3, "穿甲弹写入穿透层数")
	_player.set("bullet_pierce", 0)
	_player.set("pierce_buff_time_left", 0.0)
	_player.set("current_hp", 1)
	_player.call("apply_pickup", load("res://resources/pickups/pickup_medkit.tres"))
	_expect(int(_player.get("current_hp")) == 1, "医疗包不再即时回血")
	_expect(int(_player.get("_regen_pending")) >= 1, "医疗包排队再生")
	_player.call("_update_pickup_effects", 10.0)
	_expect(int(_player.get("current_hp")) == 2, "再生到期后回一点生命")
	_player.set("current_hp", 3)


## AudioManager：射击静音开关、限流表、脚步专用通道。
func _test_audio_contract() -> void:
	var audio: Node = root.get_node_or_null("AudioManager")
	_expect(audio != null, "AudioManager autoload 存在")
	if audio == null:
		return
	_expect(not bool(audio.get("PLAYER_SHOOT_SFX_ENABLED")), "玩家射击音效默认关闭")
	var intervals: Dictionary = audio.get("SFX_MIN_INTERVAL")
	_expect(intervals.has("res://resources/audio/cowboy_monsterhit.wav"), "受击音效限流已配置")
	_expect(intervals.has("res://resources/audio/cowboy_explosion.wav"), "爆炸音效限流已配置")
	_expect(float(intervals["res://resources/audio/cowboy_explosion.wav"]) >= 0.15, "爆炸限流不低于 0.15s")
	_expect(audio.get("_footstep") != null, "脚步专用通道已创建")
	_expect(audio.get("SFX_ELITE_DEAD") != null, "精英击败音效常量存在")
	# 普通敌人死亡不再播音效，只有精英播
	var normal: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_soldier.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(normal)
	normal.global_position = Vector2(500, 500)
	await physics_frame
	_expect(not bool(normal.get("is_elite")), "普通士兵非精英（死亡静音分支）")
	normal.queue_free()
	await process_frame


## 特殊地板脚步：真实第二层地图上，金属格触发、道路格不触发。
## 第一层没有这些瓦片，所以脚步声天然只出现在第二层工业区。
## 用堆场（yard）：它是唯一同时含金属地面 s1/a(1,3) 与普通道路 s1/a(1,0) 的地图
## （实测：yard 金属 450 格、道路 81 格；street 只有警戒地面，没有金属格）。
func _test_special_floor_footsteps() -> void:
	var packed: PackedScene = load("res://scene/floor2/floor2_yard.tscn") as PackedScene
	_expect(packed != null, "floor2_yard 可加载")
	if packed == null:
		return
	var room: Node = packed.instantiate()
	root.add_child(room)
	current_scene = room
	await physics_frame
	await physics_frame
	var ground: TileMapLayer = room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	_expect(ground != null, "第二层有 GroundTileMapLayer")
	var walker: Node2D = room.get_node_or_null("Player") as Node2D
	_expect(walker != null, "第二层有 Player")
	if ground == null or walker == null:
		room.queue_free()
		await process_frame
		return
	var metal: Vector2i = Vector2i(-1, -1)
	var plain: Vector2i = Vector2i(-1, -1)
	for cell: Vector2i in ground.get_used_cells():
		if ground.get_cell_source_id(cell) != 1:
			continue
		var atlas: Vector2i = ground.get_cell_atlas_coords(cell)
		if atlas == Vector2i(1, 3) and metal.x < 0:
			metal = cell
		elif atlas == Vector2i(1, 0) and plain.x < 0:
			plain = cell
		if metal.x >= 0 and plain.x >= 0:
			break
	_expect(metal.x >= 0, "堆场地图存在金属地面格")
	_expect(plain.x >= 0, "堆场地图存在普通道路格")
	if metal.x >= 0:
		walker.global_position = ground.to_global(ground.map_to_local(metal))
		walker.set("_cell_step_cache", {})
		await physics_frame
		_expect(bool(walker.call("_is_on_special_floor")), "金属地面判定为特殊地板")
	if plain.x >= 0:
		walker.global_position = ground.to_global(ground.map_to_local(plain))
		walker.set("_cell_step_cache", {})
		await physics_frame
		_expect(not bool(walker.call("_is_on_special_floor")), "普通道路不触发脚步音")
	room.queue_free()
	current_scene = _world
	await process_frame


## 庞贝血条与名字。
func _test_boss_hud() -> void:
	var boss: Node2D = (load("res://resources/enemies/common/enemy_boss.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(boss)
	boss.global_position = Vector2(300, 400)
	await physics_frame
	await physics_frame
	var hud: Node = boss.get_node_or_null("BossHUD")
	_expect(hud != null, "庞贝有 BossHUD 层")
	if hud != null:
		# 节点名由引擎自动生成，按类型递归查找而不是硬编码路径
		var labels: Array[Node] = hud.find_children("*", "Label", true, false)
		var bars: Array[Node] = hud.find_children("*", "ProgressBar", true, false)
		_expect(not labels.is_empty(), "BossHUD 含名字 Label")
		if not labels.is_empty():
			var label: Label = labels[0] as Label
			_expect(label.text.begins_with("庞贝"), "血条名字显示庞贝（实际 %s）" % label.text)
		_expect(not bars.is_empty(), "BossHUD 含血条 ProgressBar")
		if not bars.is_empty():
			var bar: ProgressBar = bars[0] as ProgressBar
			_expect(is_equal_approx(float(bar.max_value), 100.0), "血条上限为 100")
			boss.call("_take_damage", 30)
			_expect(is_equal_approx(float(bar.value), 70.0), "受击后血条同步下降")
	_expect(str(boss.get("config").get("display_name")) == "庞贝", "配置名称为庞贝")
	boss.queue_free()
	await process_frame


## 碎骨榴弹：预警标记带天降动画开关；暴徒重击不带。
func _test_grenade_fall() -> void:
	var boss: Node2D = (load("res://resources/enemies/sarkaz/enemy_skullshatterer.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(boss)
	boss.global_position = Vector2(300, 300)
	await physics_frame
	await physics_frame
	boss.call("_spawn_grenade", Vector2(360, 300))
	var grenades: Array[Node] = get_nodes_in_group(&"floor2_hazard")
	var flagged: int = 0
	for hazard: Node in grenades:
		if hazard.get("source") == boss and bool(hazard.get("fall_from_sky")):
			flagged += 1
	_expect(flagged >= 1, "碎骨榴弹预警开启了天降动画标记")
	for hazard: Node in get_nodes_in_group(&"floor2_hazard"):
		hazard.queue_free()
	await process_frame
	var rioter: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_rioter.tscn") as PackedScene).instantiate() as Node2D
	_world.add_child(rioter)
	rioter.set_physics_process(false)
	rioter.global_position = Vector2(420, 420)
	await physics_frame
	rioter.call("_begin_smash")
	var smash_flagged: bool = false
	for hazard: Node in get_nodes_in_group(&"floor2_hazard"):
		if hazard.get("source") == rioter and bool(hazard.get("fall_from_sky")):
			smash_flagged = true
	_expect(not smash_flagged, "暴徒重击预警不使用天降动画")
	for hazard: Node in get_nodes_in_group(&"floor2_hazard"):
		hazard.queue_free()
	boss.queue_free()
	rioter.queue_free()
	await process_frame


## 两个 Boss 的血条必须是同一套实现（用户要求庞贝与碎骨 UI 完全一致）
func _test_boss_hud_parity() -> void:
	var specs: Dictionary = {
		"res://resources/enemies/sarkaz/enemy_skullshatterer.tscn": "碎骨",
		"res://resources/enemies/common/enemy_boss.tscn": "庞贝",
	}
	for scene_path: String in specs:
		var boss: Node2D = (load(scene_path) as PackedScene).instantiate() as Node2D
		_world.add_child(boss)
		boss.global_position = Vector2(480, 480)
		await physics_frame
		await physics_frame
		var hud: Node = boss.get_node_or_null("BossHUD")
		_expect(hud != null, "%s 有 BossHUD（两个 Boss 同名同实现）" % scene_path)
		if hud == null:
			boss.queue_free()
			continue
		_expect(int(hud.get("layer")) == 8, "%s 血条层号为 8" % scene_path)
		_expect(hud.get_script() == load("res://scene/ui/boss_hud.gd"), "%s 使用共享的 boss_hud.gd" % scene_path)
		var labels: Array[Node] = hud.find_children("*", "Label", true, false)
		var bars: Array[Node] = hud.find_children("*", "ProgressBar", true, false)
		_expect(labels.size() == 1, "%s 有一个名字 Label" % scene_path)
		_expect(bars.size() == 1, "%s 有一个血条 ProgressBar" % scene_path)
		if not bars.is_empty():
			var bar: ProgressBar = bars[0] as ProgressBar
			_expect(bar.custom_minimum_size == Vector2(320.0, 8.0), "%s 血条尺寸 320×8" % scene_path)
			_expect(not bar.show_percentage, "%s 血条不显示百分比" % scene_path)
			_expect(is_equal_approx(float(bar.max_value), float(boss.get("max_hp"))), "%s 血条上限=最大生命" % scene_path)
		if not labels.is_empty():
			var title: Label = labels[0] as Label
			_expect(title.text.begins_with(str(specs[scene_path])), "%s 标题以名字开头（实际 %s）" % [scene_path, title.text])
			# 用户要求只显示名字，不显示阶段名
			_expect(not title.text.contains(" · "), "%s 标题不显示阶段名（实际 %s）" % [scene_path, title.text])
		boss.queue_free()
		await process_frame


## 掉落分层：第一层不放对策群怪三件套。
## 件数断言（第一层五件/第二层八件）已于 2026-10-05 删除：掉落改为 rebuild_items.py 的按敌种
## DROP_PROFILES，单敌种实际池收敛到约 3 件，旧的"整章一份池"口径不再成立。
func _test_drop_pool_layers() -> void:
	var ch1: Resource = load("res://resources/enemies/common/enemy_bomber.tres") as Resource
	var ch2: Resource = load("res://resources/enemies/reunion/enemy_reunion_rioter.tres") as Resource
	var pool1: Array = ch1.get("pickup_drop_configs")
	var pool2: Array = ch2.get("pickup_drop_configs")
	_expect(pool1.size() > 0 and pool2.size() > 0, "两个章节的敌人都还有实际掉落池")
	var ch1_names: Array[String] = []
	for item: Resource in pool1:
		ch1_names.append(str(item.get("display_name")))
	for banned: String in ["穿透", "冲击", "滞缓"]:
		var found: bool = false
		for name: String in ch1_names:
			if name.contains(banned):
				found = true
		_expect(not found, "第一层池不含对策群怪道具（%s）" % banned)
	# "第二层池保留穿甲弹"断言已于 2026-10-05 删除：按敌种分池后，暴徒只带震荡/滞缓/医疗，
	# 穿甲弹改由其他第二层敌种携带，单看暴徒一件已不能代表全章。


## 速度预算：第二层速度型敌人必须明显低于玩家 96px/s，玩家有加速空间
func _test_speed_budget() -> void:
	var hound: Resource = load("res://resources/enemies/reunion/enemy_reunion_hound.tres") as Resource
	var fast: Resource = load("res://resources/enemies/reunion/enemy_floor2_fast.tres") as Resource
	var hound_speed: float = float(hound.get("move_speed"))
	var fast_speed: float = float(fast.get("move_speed"))
	_expect(hound_speed <= 72.0, "猎狗 ≤72（实际 %.0f）" % hound_speed)
	_expect(fast_speed <= 84.0, "二层突击虫 ≤84（实际 %.0f）" % fast_speed)
	_expect(hound_speed < 96.0 and fast_speed < 96.0, "两者都低于玩家默认移速 96")


## 第一层 UI 与第二层统一：共享主题 + 属性栏 + 拾取反馈都在 ui.gd 的 HUD 里
func _test_chapter1_ui_parity() -> void:
	var ui: CanvasLayer = (load("res://scene/ui/ui.gd") as Script).new() as CanvasLayer
	_world.add_child(ui)
	await physics_frame
	var hud: Control = ui.get("_hud") as Control
	_expect(hud != null, "ui.gd 建立 HUD")
	if hud != null:
		_expect(hud.theme != null, "HUD 使用共享主题（第一层与第二层同一套字体配色）")
		_expect(hud.get_node_or_null("RunStats") != null, "HUD 含本局属性栏 RunStats")
		_expect(hud.get_node_or_null("PickupNotice") != null, "HUD 含拾取反馈 PickupNotice")
	_expect(ui.has_method("show_pickup_notice"), "ui.gd 暴露 show_pickup_notice 给房间复用")
	# 属性栏文案格式与第二层一致：伤害/移速/射速
	ui.call("show_pickup_notice", "测试反馈")
	var notice: Label = hud.get_node_or_null("PickupNotice") as Label
	_expect(notice != null and notice.text == "测试反馈", "拾取反馈可写入共享标签")
	ui.queue_free()
	await process_frame
