## ===== Real body collision and animation-gated melee regression =====
extends SceneTree

var _checks: int = 0 ## Number of executed assertions.
var _failures: int = 0 ## Accumulated failures.

## Start once autoloads and the physics world are ready.
func _initialize() -> void:
	_run.call_deferred()

## Keep all cases running while recording actionable failures.
func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("BODY_COMBAT_FAIL " + label)

## Construct production actors with stationary AI and unmodified child weapons.
func _actor(room: Node2D, kind: String, faction: String, point: Vector2) -> CharacterBody2D:
	var actor: CharacterBody2D = (load("res://resources/enemies/common/chapter4_actor.gd") as Script).new() as CharacterBody2D
	var data: Chapter4ActorConfig = ((load("res://resources/config/chapter4_unit_catalog.gd") as Script).actor_config(kind) as Chapter4ActorConfig).duplicate() as Chapter4ActorConfig
	data.max_hp = 1000
	actor.call("configure",data,faction,null,Vector2.ZERO)
	actor.position = point
	room.add_child(actor)
	actor.set_physics_process(false)
	return actor

## Push both actual circles together every frame without replacing collision logic.
func _crossing(mode: String) -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var left: CharacterBody2D = _actor(room,"helicopter" if mode=="air" else "rhodes_sniper" if mode=="mounted" else "rhodes_melee","enemy",Vector2(100,120))
	var right: CharacterBody2D = _actor(room,"rhodes_melee","enemy" if mode=="same_team" else "support",Vector2(140,120))
	var collider: CollisionShape2D = left.get_node("CollisionShape2D") as CollisionShape2D
	_check(is_equal_approx((collider.shape as CircleShape2D).radius,6.0),mode+" production radius6")
	if mode=="mounted":
		var platform: Node2D = (load("res://scene/world/tactical_platform.gd") as Script).new() as Node2D
		platform.position = left.position
		room.add_child(platform)
		_check(bool(platform.call("try_mount_enemy",left)),"real platform mounts ranged actor")
		platform.set("collision_layer",0)
		left.set("combat_target",right)
		left.call("_physics_process",0.0)
		_check(left.get("on_platform") == true and left.collision_layer==4 and left.collision_mask==0,"mounted body has no faction blocker")
	var left_hp: float = float(left.get("current_hp"))
	var right_hp: float = float(right.get("current_hp"))
	await physics_frame
	await physics_frame
	for frame: int in range(45):
		await physics_frame
		left.velocity = Vector2(60,0)
		right.velocity = Vector2(-60,0)
		left.move_and_slide()
		right.move_and_slide()
	var distance: float = left.global_position.distance_to(right.global_position)
	if mode=="opposing":
		_check(distance>=11.8 and distance<=13.0,"opposing circles stop at actual body contact11.8..13")
		_check(left.global_position.x<right.global_position.x,"opposing bodies cannot pass through")
	else:
		_check(left.global_position.x>right.global_position.x,mode+" bodies pass through")
	_check(float(left.get("current_hp"))==left_hp and float(right.get("current_hp"))==right_hp,mode+" touching and moving never deal damage")
	print("[body_contact] mode=",mode," distance=",distance," left=",left.position," right=",right.position)
	if mode=="opposing":
		var corpse_x: float = left.global_position.x
		left.call("_take_damage",100000.0)
		await physics_frame
		await physics_frame
		if is_instance_valid(left):
			_check(left.collision_layer==4,"death pose immediately releases faction blocker")
		for frame: int in range(24):
			await physics_frame
			right.velocity = Vector2(-60,0)
			right.move_and_slide()
		_check(right.global_position.x<corpse_x,"support passes through the defeated enemy's pose")
	room.queue_free()
	await process_frame

## Wait at most120 real physics frames for an actual melee cycle signal.
func _wait_weapon(actor: Node) -> void:
	var weapon: Node = actor.get("weapon") as Node
	var completed: Array[bool] = [false]
	var observer: Callable = func() -> void: completed[0] = true
	weapon.connect("cycle_finished",observer,CONNECT_ONE_SHOT)
	for frame: int in range(120):
		if completed[0]:
			break
		await physics_frame
	_check(completed[0],"actual melee cycle completes within120 frames")
	if is_instance_valid(weapon) and weapon.is_connected("cycle_finished",observer):
		weapon.disconnect("cycle_finished",observer)

## Let the original final animation frame recheck current reach and wall cover.
func _melee(mode: String) -> void:
	var room: Node2D = Node2D.new()
	root.add_child(room)
	var attacker: CharacterBody2D = _actor(room,"rhodes_melee","enemy",Vector2(100,120))
	var target: CharacterBody2D = _actor(room,"support_placeholder","support",Vector2(113,120))
	await physics_frame
	await physics_frame
	var hp: float = float(target.get("current_hp"))
	attacker.call("perform_attack",target)
	_check(float(target.get("current_hp"))==hp,mode+" melee windup has no immediate damage")
	await create_timer(0.06).timeout
	_check(float(target.get("current_hp"))==hp,mode+" damage stays absent during windup")
	if mode=="out_of_range":
		target.position = Vector2(180,120)
	elif mode=="wall":
		var wall: StaticBody2D = StaticBody2D.new()
		wall.collision_layer = 1
		wall.collision_mask = 0
		wall.position = Vector2(106.5,120)
		var collision: CollisionShape2D = CollisionShape2D.new()
		var shape: RectangleShape2D = RectangleShape2D.new()
		shape.size = Vector2(2,24)
		collision.shape = shape
		wall.add_child(collision)
		room.add_child(wall)
		## 视线结果缓存0.1秒，正式地图的墙不会中途出现；清掉缓存才能测到放手时的复检。
		attacker.set("_line_left", 0.0)
	await _wait_weapon(attacker)
	if mode=="hit":
		_check(is_equal_approx(float(target.get("current_hp")),hp-2.0),"only completed melee windup deals configured2 damage")
	else:
		_check(float(target.get("current_hp"))==hp,mode+" cancels damage at release time")
	room.queue_free()
	await process_frame

## Run physical faction separation and all real melee release cases.
func _run() -> void:
	for mode: String in ["opposing","same_team","air","mounted"]:
		await _crossing(mode)
	for mode: String in ["hit","out_of_range","wall"]:
		await _melee(mode)
	print("CHAPTER4_BODY_COMBAT_%s checks=%d failures=%d" % ["PASS" if _failures==0 else "FAIL",_checks,_failures])
	quit(0 if _failures==0 else 1)
