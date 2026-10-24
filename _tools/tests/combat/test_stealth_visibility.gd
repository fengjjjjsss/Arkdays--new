## ===== 隐匿可见性：敌方完全隐形但可受伤，我方半透明 =====
## 运行: godot --headless --path . --script res://_tools/tests/combat/test_stealth_visibility.gd
extends "res://_tools/tests/support/test_harness.gd"

## autoload 就绪后运行。
func _initialize() -> void:
	call_deferred("_run")

## 真实敌人与队员节点逐帧推进状态，读取实际透明度与生命。
func _run() -> void:
	await process_frame
	root.get_node("GameState").call("reset_run")
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var enemy: Node2D = (load("res://resources/enemies/reunion/enemy_reunion_hound.tscn") as PackedScene).instantiate() as Node2D
	room.add_child(enemy)
	enemy.global_position = Vector2(300, 200)
	enemy.set_physics_process(false)
	var sprite: CanvasItem = enemy.get("animated_sprite") as CanvasItem
	var hp_before: float = float(enemy.get("current_hp"))
	enemy.call("apply_stealth", 3.0)
	enemy.call("_advance_effect_status", 1.0 / 60.0)
	_check(bool(enemy.call("is_stealthed")), "敌人进入隐匿")
	_check(is_zero_approx(sprite.modulate.a), "隐匿敌人完全隐形")
	enemy.call("_take_damage", 1.0, null, &"direct", true)
	_check(float(enemy.get("current_hp")) < hp_before, "隐匿敌人仍会受到伤害")
	_check(not bool(enemy.call("is_stealthed")), "受伤结束隐匿")
	await physics_frame
	enemy.call("_advance_effect_status", 1.0 / 60.0)
	_check(is_equal_approx(sprite.modulate.a, 1.0), "现身后恢复不透明")
	var member: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	member.set_script(load("res://scene/actors/squad_actor.gd"))
	member.set("role_id", "kingslayer")
	room.add_child(member)
	member.set_physics_process(false)
	member.call("apply_stealth", 2.0)
	member.call("_sync_stealth_alpha")
	var body: CanvasItem = member.get_node("BodySprite") as CanvasItem
	_check(is_equal_approx(body.modulate.a, 0.5), "我方隐匿身体半透明")
	member.get("status").call("break_stealth")
	member.call("_sync_stealth_alpha")
	_check(is_equal_approx(body.modulate.a, 1.0), "我方解除隐匿恢复不透明")
	room.queue_free()
	current_scene = null
	await process_frame
	await create_timer(0.1).timeout
	print("STEALTH_VISIBILITY_%s: checks=%d failures=%d" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	call_deferred("quit", 0 if failures == 0 else 1)
