## ===== Chapter-four related regressions; each named case retains its fixtures =====
extends SceneTree

## Source case: test_chapter4_platform_watch
## ===== 高台驻留与黑蓑索敌：真实挂载、换台、倒地和死亡回归 =====
var case0_WATCH: Script = null
var case0_failures: int = 0
var case0_checks: int = 0
## 启动后等待自动加载。
## 每项失败给出标签。
func case0_check(value: bool, label: String) -> void:
	case0_checks += 1
	if not value:
		case0_failures += 1
		push_error("PLATFORM_WATCH_FAIL: " + label)
## 使用真实碎骨与平台占位，不以距离伪造上台。
func case0__run() -> void:
	await process_frame
	case0_WATCH = load("res://scene/chapter4/chapter4_platform_watch.gd")
	root.get_node("GameState").reset_run()
	var room: Node2D = Node2D.new()
	root.add_child(room)
	current_scene = room
	var boss: Variant = (load("res://resources/enemies/common/enemy_heisuo.tscn") as PackedScene).instantiate()
	room.add_child(boss)
	boss.set_physics_process(false)
	var actor: Variant = (load("res://scene/player.tscn") as PackedScene).instantiate()
	actor.set_script(load("res://scene/actors/skull_actor.gd"))
	actor.set("role_id", "skullshatterer")
	room.add_child(actor)
	actor.set_physics_process(false)
	var a: Variant = (load("res://scene/world/tactical_platform.gd") as Script).new()
	room.add_child(a)
	var b: Variant = (load("res://scene/world/tactical_platform.gd") as Script).new()
	b.position = Vector2(120, 0)
	room.add_child(b)
	case0_check(a.try_mount(actor), "real mount")
	actor.set("is_elevated", true)
	actor.set("platform", a)
	case0_check(not bool(boss.call("_can_target", actor)), "Heisuo excludes elevated target")
	var watch: RefCounted = case0_WATCH.new()
	case0_check(watch.call("step", boss, 9.9, 10.0, true).is_empty(), "before ten seconds")
	case0_check(watch.call("step", boss, 0.1, 10.0, true).size() == 1, "ten seconds triggers")
	case0_check(watch.call("step", boss, 12.0, 10.0, true).is_empty(), "one trigger per stay")
	a.release(actor)
	case0_check(watch.call("step", boss, 0.0, 10.0, true).is_empty(), "leave resets")
	actor.position = b.position
	case0_check(b.try_mount(actor), "mount different platform")
	actor.set("platform", b)
	case0_check(watch.call("step", boss, 9.0, 10.0, true).is_empty(), "new platform starts fresh")
	case0_check(watch.call("step", boss, 1.0, 10.0, true).size() == 1, "new platform own deadline")
	watch.call("reset")
	watch.call("step", boss, 9.0, 10.0, true)
	watch.call("step", boss, 20.0, 10.0, false)
	case0_check(watch.call("step", boss, 1.0, 10.0, true).is_empty(), "inactive battle resets")
	actor.dev_invincible = true
	case0_check(not case0_WATCH.execute_target(actor) and actor.current_hp > 0.0, "developer immunity")
	actor.dev_invincible = false
	actor.is_invincible = true
	case0_check(case0_WATCH.execute_target(actor) and actor.get("is_downed") == true, "execution uses actual down despite ordinary hit immunity")
	case0_check(watch.call("step", boss, 30.0, 10.0, true).is_empty(), "down resets and excludes")
	boss.is_dead = true
	case0_check(watch.call("step", boss, 30.0, 10.0, true).is_empty(), "dead boss cannot execute")
	room.queue_free()
	await process_frame
	print("PLATFORM_WATCH: %d checks, %d failures" % [case0_checks, case0_failures])

## Source case: test_chapter4_platform_seek
## ===== Natural ranged platform seeking on unchanged chapter-four map geometry =====
var case1_failures: int = 0 ## No forced mount calls are allowed in this regression.

## Start after autoloads have initialized.
## Exercise both ranged roles on ordinary, hard and extreme real rooms.
func case1__run() -> void:
	for id: String in ["normal_1", "hard_3", "extreme_1"]:
		for role: String in ["rhodes_sniper", "rhodes_caster"]:
			await case1__fixture(id, role)
	print("CHAPTER4_PLATFORM_SEEK_RESULT: fixtures=6 failures=%d" % case1_failures)
	for audio: Node in root.get_node("AudioManager").get_children():
		if audio is AudioStreamPlayer:
			(audio as AudioStreamPlayer).stop()
			(audio as AudioStreamPlayer).stream = null
	await process_frame
	OS.delay_msec(100) ## Allow the audio backend to release stopped playback references.

## Fail without aborting other room and role combinations.
func case1__check(value: bool, message: String) -> void:
	if not value:
		case1_failures += 1
		push_error(message)

## Use actual tiles, path routing, collision, automatic mount and teammate covering.
func case1__fixture(id: String, role: String) -> void:
	root.get_node("GameState").reset_run()
	var room: Variant = (load("res://scene/chapter4/chapter4_%s.tscn" % id) as PackedScene).instantiate()
	room.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(room)
	for actor: Node in get_nodes_in_group(&"player"):
		actor.remove_from_group(&"player")
	await physics_frame
	await physics_frame
	var platforms: Array[Node] = get_nodes_in_group(&"tactical_platform")
	var platform: Variant = platforms[0]
	var routes: RefCounted = (load("res://resources/enemies/common/enemy.gd") as Script).GROUND_ROUTES.for_room(room)
	var spawn_path: PackedVector2Array = routes.call("find_path", platform.global_position, platform.global_position + Vector2(-80,0))
	var target_path: PackedVector2Array = routes.call("find_path", platform.global_position, platform.global_position + Vector2(64,0))
	case1__check(not spawn_path.is_empty() and not target_path.is_empty(), id + role + " actual ground approaches are reachable")
	if spawn_path.is_empty() or target_path.is_empty():
		room.queue_free()
		await process_frame
		return
	var unit: Variant = load("res://scene/chapter4/chapter4_unit.gd").new()
	unit.setup("weak_squad_rhodes3", "enemy", 73)
	var roster: Array[String] = [role, "rhodes_melee", "rhodes_defender"]
	unit._roster = roster
	unit.position = spawn_path[spawn_path.size()-1]
	unit.goal_position = unit.position
	unit.process_mode = Node.PROCESS_MODE_ALWAYS
	room.add_child(unit)
	var ranged: Variant = unit.members[0]
	case1__check(ranged.global_position.distance_to(platform.global_position) > platform.interaction_radius, id + role + " starts beyond mount radius")
	var target: Variant = load("res://resources/enemies/common/chapter4_actor.gd").new()
	target.configure((load("res://resources/config/chapter4_unit_catalog.gd") as Script).actor_config("support_placeholder"), "support", null, Vector2.ZERO)
	target.position = target_path[target_path.size()-1]
	room.add_child(target)
	target.current_hp = 100000.0
	target.set_physics_process(false)
	var mounted: bool = false
	for frame: int in range(600):
		await physics_frame
		if ranged.on_platform:
			mounted = true
			break
	case1__check(mounted, id + role + " walks to a platform and mounts without test assistance")
	for frame: int in range(180):
		await physics_frame
	case1__check(unit.cover_position.is_finite(), id + role + " unit enters covering mode")
	for member: Node2D in unit.members:
		if member != ranged:
			case1__check(not member.on_platform and member.global_position.distance_to(ranged.global_position) < 95.0, id + role + " teammates cover below")
	var previous_position: Vector2 = ranged.global_position
	target.queue_free()
	for frame: int in range(30):
		await physics_frame
	case1__check(not ranged.on_platform, id + role + " leaves platform after combat target disappears")
	case1__check(ranged.global_position.distance_to(previous_position) < 80.0, id + role + " dismount is local")
	room.queue_free()
	await process_frame
	await process_frame

## Run all related cases after autoload initialization.
func _initialize() -> void:
	_run_cases.call_deferred()

## Aggregate case failures without discarding individual diagnostics.
func _run_cases() -> void:
	await case0__run()
	await case1__run()
	var total_failures: int = case0_failures + case1_failures
	print("TEST_CHAPTER4_PLATFORMS_RESULT failures=%d" % total_failures)
	quit(0 if total_failures == 0 else 1)
