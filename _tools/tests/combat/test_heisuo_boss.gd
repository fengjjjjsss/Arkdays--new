## ===== 黑蓑真实节点和技能状态专项 =====
extends "res://_tools/tests/support/test_harness.gd"
## 延迟进入测试，确保自动加载可用。
func _initialize() -> void:
	call_deferred("_run")
## 每个失败累计，非零退出。
## 检查生命周期、伤害门、半圆、正交扫掠和幻影清理。
func _run() -> void:
	await process_frame
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var boss: Variant = (load("res://resources/enemies/common/enemy_heisuo.tscn") as PackedScene).instantiate()
	room.add_child(boss)
	boss.set_physics_process(false)
	var target_script: GDScript = GDScript.new()
	target_script.source_code = 'extends "res://scene/actors/player.gd"\nvar received: Array[float] = []\nfunc _ready() -> void:\n\tadd_to_group(&"player")\n\tcurrent_hp = 100.0\nfunc _physics_process(_delta: float) -> void:\n\tpass\nfunc take_damage(amount: float, _kind: StringName = &"direct") -> void:\n\treceived.append(amount)\n'
	check(target_script.reload() == OK, "deferred target script compiles")
	var target: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	target.set_script(target_script)
	room.add_child(target)
	target.position = Vector2(0, 40)
	check(boss.current_hp == 300.0 and boss.get_defense() == 2.0 and boss.config.magic_resistance == 1.5, "absolute stats")
	check(boss.is_stealthed() and not bool(boss.get("battle_started")), "dormant untargetable")
	boss._take_damage(50.0)
	check(boss.current_hp == 300.0, "dormant damage blocked")
	boss.call("start_battle")
	check(str(boss.get("action")) == "idle" and boss.get_node_or_null("BossHUD") != null, "start activates HUD")
	boss._take_damage(4.0)
	check(boss.current_hp == 298.0, "physical defense")
	boss._take_damage(4.0, null, &"spell")
	check(boss.current_hp == 295.5, "magic resistance")
	boss.set("facing", Vector2.DOWN)
	boss.call("_slash_hit")
	check(target.received.size() == 1 and target.received[0] == 4.0, "front half circle")
	target.position = Vector2(0, -40)
	boss.call("_slash_hit")
	check(target.received.size() == 1, "rear outside half circle")
	boss.set("_stealth_left", 0.0)
	boss.call("_begin_vanish")
	check(boss.is_stealthed() and boss.collision_layer == 0, "vanish immune and excluded bullet layer")
	for kind: StringName in [&"direct", &"melee", &"spell", &"explosion"]:
		boss._take_damage(100.0, null, kind, true)
	check(boss.current_hp == 295.5, "all damage types immune")
	boss.call("_physics_process", 0.81)
	check(str(boss.get("action")) == "hidden" and not boss.animated_sprite.visible, "full disappear then invisible")
	target.position = Vector2(0, 500)
	boss.call("_physics_process", 4.0)
	check(str(boss.get("action")) == "hidden", "hidden before five seconds")
	boss.call("_physics_process", 1.01)
	check(str(boss.get("action")) == "appear" and boss.animated_sprite.get_playing_speed() < 0.0 and boss.animated_sprite.visible, "five seconds enters reverse appear")
	boss.call("_physics_process", 0.81)
	check(not boss.is_stealthed() and is_equal_approx(float(boss.get("_stealth_left")), 5.0), "cooldown starts after appearance")
	check(boss.call("cardinal_direction", Vector2(0.9, 0.4)) == Vector2.RIGHT and boss.call("cardinal_direction", Vector2(-0.4, -0.9)) == Vector2.UP, "orthogonal thrust")
	boss.set("action", &"thrust")
	boss.set("_stealth_left", 0.0)
	boss.call("_begin_vanish", true)
	check(str(boss.get("action")) == "thrust", "cannot stealth mid attack")
	var hits: Dictionary = {}
	target.position = Vector2(50, 0)
	boss.call("_sweep_targets", Vector2.ZERO, Vector2(100, 0), 64.0, 3.5, hits)
	boss.call("_sweep_targets", Vector2.ZERO, Vector2(100, 0), 64.0, 3.5, hits)
	check(target.received.size() == 2 and target.received[-1] == 3.5, "sweep hit once")
	var edge_hits: Dictionary = {}
	target.position = Vector2(110, 0)
	boss.call("_sweep_targets", Vector2.ZERO, Vector2(100, 0), 64.0, 3.5, edge_hits)
	check(edge_hits.is_empty(), "sweep is rectangle without forward capsule")
	target.position = Vector2(50, 33)
	boss.call("_sweep_targets", Vector2.ZERO, Vector2(100, 0), 64.0, 3.5, edge_hits)
	check(edge_hits.is_empty(), "64px width clips outside side")
	var wall: StaticBody2D = StaticBody2D.new()
	var shape: CollisionShape2D = CollisionShape2D.new()
	var box: RectangleShape2D = RectangleShape2D.new()
	box.size = Vector2(16, 200)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector2(80, 0)
	room.add_child(wall)
	await physics_frame
	await physics_frame
	target.position = Vector2(90, 0)
	boss.set("facing", Vector2.RIGHT)
	boss.call("_slash_hit")
	check(target.received.size() == 2, "slash respects wall")
	boss.set("_dash_remaining", 160.0)
	boss.call("_dash_step", 0.4)
	check(boss.global_position.x < 72.0 and is_zero_approx(float(boss.get("_dash_remaining"))), "dash body blocked by wall")
	check(target.received.size() == 2, "wall prevents dash damage")
	wall.collision_layer = 16
	boss.global_position = Vector2.ZERO
	await physics_frame
	boss.set("_dash_remaining", 160.0)
	boss.call("_dash_step", 0.4)
	check(boss.global_position.x < 72.0 and is_zero_approx(float(boss.get("_dash_remaining"))), "platform layer blocks dash body")
	check(float(boss.call("_clear_distance", Vector2.ZERO, Vector2.RIGHT, 160.0)) < 72.0, "platform layer truncates phantom path")
	wall.queue_free()
	await physics_frame
	boss.global_position = Vector2.ZERO
	boss.set("action", &"idle")
	boss.set("_clock", 0.0)
	boss.set("_stealth_left", 0.0)
	boss.call("_begin_vanish")
	boss.set_physics_process(true)
	paused = true
	var paused_time: float = float(boss.get("_clock"))
	var paused_frame: int = boss.animated_sprite.frame
	await create_timer(0.15, true).timeout
	check(is_equal_approx(float(boss.get("_clock")), paused_time) and boss.animated_sprite.frame == paused_frame, "pause freezes state and sprite")
	paused = false
	boss.set_physics_process(false)
	boss.set("action", &"idle")
	boss.status.break_stealth()
	target.position = Vector2.ZERO
	boss.call("_begin_clones", Vector2.ZERO)
	boss.call("_spawn_clones")
	boss.set("_hit_done", true)
	check((boss.get("_clones") as Array).size() == 4, "four orthogonal clones")
	check(get_nodes_in_group(&"enemy").size() == 1, "clones do not register as enemies")
	for frame: int in range(40):
		await physics_frame
	check(target.received.size() == 6, "four clones hit locked center once each")
	for phantom: Node2D in boss.get("_clones"):
		check(is_instance_valid(phantom) and bool(phantom.get("finished")), "dash finished while phantom remains visible")
		check(str((phantom.get("_sprite") as AnimatedSprite2D).animation).begins_with("down_"), "phantom plays complete dissolution")
	boss.call("_physics_process", 0.01)
	check(str(boss.get("action")) == "clone_wait", "wait begins after clones complete")
	boss.call("_physics_process", 0.99)
	check(str(boss.get("action")) == "clone_wait", "one second wait not truncated")
	boss.call("_physics_process", 0.02)
	check(str(boss.get("action")) == "vanish", "clone forces vanish bypassing cooldown")
	boss.call("_begin_appear", false)
	boss.call("_physics_process", 0.81)
	boss.call("_spawn_clones")
	var clones: Array = (boss.get("_clones") as Array).duplicate()
	boss._take_damage(1000.0, null, &"direct", true)
	check(boss.is_dead and (boss.get("_clones") as Array).is_empty(), "death clears damage actors")
	for clone: Node2D in clones:
		check(bool(clone.get("finished")), "death cancels clone before damage")
	await process_frame
	room.queue_free()
	await process_frame
	await create_timer(1.8).timeout
	print("HEISUO_BOSS_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
