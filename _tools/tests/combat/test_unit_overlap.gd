## ===== Actual overlapping infantry and boss combat regression =====
extends "res://_tools/tests/support/test_harness.gd"

var room: Node2D = null ## Isolated actors retain real hurtboxes and weapons.

## Start after autoload initialization.
func _initialize() -> void:
	_run.call_deferred()

## Place a real support weapon against a stationary boss at identical feet coordinates.
func _run() -> void:
	root.get_node("GameState").call("reset_run")
	room = Node2D.new()
	root.add_child(room)
	current_scene = room
	var catalog: Script = load("res://resources/config/chapter4_unit_catalog.gd") as Script
	var actor_script: Script = load("res://resources/enemies/common/chapter4_actor.gd") as Script
	var friendly: Variant = actor_script.new()
	var data: Resource = catalog.actor_config("rhodes_sniper").duplicate()
	data.set("attack_damage", 10.0)
	friendly.configure(data, "support", null, Vector2.ZERO)
	friendly.position = Vector2(200,200)
	room.add_child(friendly)
	friendly.set_physics_process(false)
	## 直射命中率固定为1：随机源按实例ID播种，不能让分配顺序决定这条接触判定。
	friendly.weapon.support_hit_chance = 1.0
	var boss: Variant = (load(EnemyPaths.scene_path("enemy_exusiai")) as PackedScene).instantiate()
	boss.position = friendly.position
	room.add_child(boss)
	boss.set_physics_process(false)
	await physics_frame
	await physics_frame
	var hp: float = boss.current_hp
	friendly.perform_attack(boss)
	for frame: int in range(150):
		await physics_frame
	check(boss.current_hp < hp, "stationary zero-distance support bullets damage boss hurtbox")
	hp = friendly.current_hp
	boss.facing = Vector2.RIGHT
	boss._queue_round(1, 0.0, 0.0, 0.0, 4.0, &"projectile", friendly)
	for frame: int in range(45):
		await physics_frame
	check(friendly.current_hp < hp, "stationary overlapping ranged boss hits support after changing facing")
	friendly.set_physics_process(true)
	for frame: int in range(90):
		await physics_frame
	check(friendly.global_position.distance_to(boss.global_position) >= 12.0, "opposing feet separate while attacking a stationary boss")
	var hostile: Variant = actor_script.new()
	hostile.configure(catalog.actor_config("rhodes_melee"), "enemy", null, Vector2.ZERO)
	hostile.position = Vector2(400,400)
	room.add_child(hostile)
	hostile.set_physics_process(false)
	var bullet: Variant = load("res://scene/chapter4/chapter4_projectile.gd").new()
	bullet.attacker_team = "support"
	bullet.setup(Vector2.ZERO, 4.0)
	room.add_child(bullet)
	bullet.global_position = hostile.global_position
	bullet.set_physics_process(false)
	hp = hostile.current_hp
	bullet._physics_process(1.0 / 60.0)
	check(hostile.current_hp < hp, "zero-direction bullet already inside an opposing body still hits")
	await _test_other_ranged_bosses(actor_script, catalog)
	await _test_mortar_and_march(actor_script, catalog)
	room.free()
	_stop_audio(root)
	await process_frame
	print("UNIT_OVERLAP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## 最小射程单位与没有编队阵营层的原生敌人同点时，必须能主动拉开射程。
func _test_mortar_and_march(actor_script: Script, catalog: Script) -> void:
	var target: Variant = (load(EnemyPaths.scene_path("enemy_basic")) as PackedScene).instantiate()
	target.position = Vector2(800,800)
	room.add_child(target)
	target.set_physics_process(false)
	target.current_hp = 1000.0
	var mortar: Variant = actor_script.new()
	mortar.configure(load("res://resources/config/chapter5_support_mortar.tres"), "support", null, Vector2.ZERO)
	mortar.position = target.position
	room.add_child(mortar)
	for frame: int in range(120):
		await physics_frame
	check(mortar.global_position.distance_to(target.global_position) >= 50.0, "zero-distance mortar retreats from an ordinary enemy without faction collision layers")
	mortar.queue_free()
	target.queue_free()
	var unit: Variant = load("res://scene/chapter4/chapter4_unit.gd").new()
	unit.setup("support_placeholder", "support", 73)
	unit.position = Vector2(1200,1200)
	room.add_child(unit)
	unit.set_physics_process(false)
	unit.tactical_mode = "hold_key"
	var guard: Variant = unit.members[0]
	var hostile: Variant = actor_script.new()
	hostile.configure(catalog.actor_config("rhodes_melee"), "enemy", null, Vector2.ZERO)
	hostile.position = guard.global_position + Vector2(90,0)
	room.add_child(hostile)
	hostile.set_physics_process(false)
	guard.combat_target = hostile
	guard.set("_scan_left", 100.0)
	guard.set("_combat_approach", hostile.global_position)
	var start: Vector2 = guard.global_position
	for frame: int in range(45):
		await physics_frame
	check(guard.global_position.distance_to(start) < 4.0, "hold-key guard ignores cached distant combat approach and keeps avenue post")

## 已播放的命中音效在测试退出前释放，避免把音频线程残留当战斗失败。
func _stop_audio(node: Node) -> void:
	if node is AudioStreamPlayer:
		(node as AudioStreamPlayer).stop()
		(node as AudioStreamPlayer).stream = null
	for child: Node in node.get_children():
		_stop_audio(child)

## 另外两名远程Boss共用同一发射入口；墙边固定同点也不能靠移开才恢复伤害。
func _test_other_ranged_bosses(actor_script: Script, catalog: Script) -> void:
	for key: String in ["enemy_eyjafjalla", "enemy_angelina"]:
		var support: Variant = actor_script.new()
		support.configure(catalog.actor_config("rhodes_melee"), "support", null, Vector2.ZERO)
		support.position = Vector2(1600,1600)
		room.add_child(support)
		support.set_physics_process(false)
		var boss: Variant = (load(EnemyPaths.scene_path(key)) as PackedScene).instantiate()
		boss.position = support.position
		room.add_child(boss)
		boss.set_physics_process(false)
		var wall: StaticBody2D = StaticBody2D.new()
		wall.position = support.position + Vector2(-20,0)
		wall.collision_layer = 1
		var shape_node: CollisionShape2D = CollisionShape2D.new()
		var rectangle: RectangleShape2D = RectangleShape2D.new()
		rectangle.size = Vector2(8,64)
		shape_node.shape = rectangle
		wall.add_child(shape_node)
		room.add_child(wall)
		await physics_frame
		await physics_frame
		var hp: float = support.current_hp
		boss.facing = Vector2.RIGHT
		boss._queue_round(1,0.0,0.0,0.0,4.0,&"projectile",support)
		for frame: int in range(45):
			await physics_frame
		check(support.current_hp < hp, key + " stationary wall-side overlap still takes projectile damage")
		boss.queue_free()
		support.queue_free()
		wall.queue_free()
		await physics_frame
