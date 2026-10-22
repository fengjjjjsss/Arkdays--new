## ===== Joint focus after sustained split kiting =====
extends "res://_tools/tests/support/test_harness.gd"
class Target:
	extends Node2D
	var current_hp: float = 100.0
	var is_downed: bool = false
	var is_elevated: bool = false
## Load runtime actors after autoloads.
func _initialize() -> void:
	_run.call_deferred()
## Preserve failure labels.
## Finite joint order, opposite slots, cooldown and target invalidation.
func _run() -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var chen: Node2D = (load("res://resources/enemies/common/enemy_chen.tscn") as PackedScene).instantiate() as Node2D
	var hoshi: Node2D = (load("res://resources/enemies/common/enemy_hoshiguma.tscn") as PackedScene).instantiate() as Node2D
	for boss: Node2D in [chen,hoshi]:
		room.add_child(boss)
		boss.call("configure_boss",room,2,true)
		boss.call("finish_arrival")
		boss.set_physics_process(false)
	chen.position = Vector2.ZERO
	hoshi.position = Vector2(80,0)
	var a: Target = Target.new()
	var b: Target = Target.new()
	room.add_child(a)
	room.add_child(b)
	a.add_to_group(&"player")
	b.add_to_group(&"player")
	a.position = Vector2(-160,100)
	b.position = Vector2(240,100)
	check(chen.call("_pick_boss_target") != hoshi.call("_pick_boss_target"), "ordinary split targets preserved")
	chen.call("_tick_joint_focus",1.9)
	check(chen.call("_joint_focus_target") == null, "brief chase does not trigger")
	chen.call("_tick_joint_focus",0.1)
	var focused: Node2D = chen.call("_pick_boss_target") as Node2D
	check(focused != null and hoshi.call("_pick_boss_target") == focused, "sustained kiting triggers same target")
	var left: Vector2 = chen.call("_separation_goal",focused.position)
	var right: Vector2 = hoshi.call("_separation_goal",focused.position)
	check(is_equal_approx(left.distance_to(right),72.0), "opposite flanking slots retain four-to-eight tile gap")
	check(left.distance_to(focused.position) < 44.0 and right.distance_to(focused.position) < 44.0, "both slots within slash reach")
	chen.call("_tick_joint_focus",8.9)
	check(chen.call("_joint_focus_target") == focused, "focus target stable during bounded order")
	chen.call("_tick_joint_focus",0.1)
	check(chen.call("_joint_focus_target") == null, "focus ends after nine seconds")
	check(chen.call("_pick_boss_target") != hoshi.call("_pick_boss_target"), "split target behavior resumes")
	chen.call("_tick_joint_focus",2.0)
	check(chen.call("_joint_focus_target") == null, "focus cooldown prevents rapid switch")
	chen.set("_focus_cooldown",0.0)
	chen.call("_tick_joint_focus",2.0)
	focused = chen.call("_joint_focus_target") as Node2D
	check(focused != null, "later split pursuit can trigger again")
	focused.set("is_elevated",true)
	chen.call("_tick_joint_focus",0.1)
	check(chen.call("_joint_focus_target") == null and hoshi.call("_pick_boss_target") != focused, "mounting cancels joint lock immediately")
	focused.set("is_elevated",false)
	chen.set("_focus_cooldown",0.0)
	chen.call("_pick_boss_target")
	hoshi.call("_pick_boss_target")
	chen.call("_tick_joint_focus",2.0)
	focused = chen.call("_joint_focus_target") as Node2D
	check(focused != null, "repeat order available")
	focused.queue_free()
	await process_frame
	chen.call("_tick_joint_focus",0.1)
	check(chen.call("_joint_focus_target") == null, "freed target never retained")
	chen.queue_free()
	await process_frame
	check(hoshi.call("_joint_focus_target") == null, "leader death cancels partner focus")
	room.queue_free()
	await process_frame
	print("BOSS_FOCUS_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
