## ===== 弑君者八向攻击方向、命中时点与移动衔接 =====
extends SceneTree
var _checks: int = 0
var _failures: int = 0
## autoload初始化后加载真实角色和敌人。
func _initialize() -> void:
	_run.call_deferred()
## 每项独立断言，失败不截断测试。
func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("KINGSLAYER_ANIMATION_FAIL: " + label)
## 用真实物理角色推进攻击，并读取实际伤害和刀光方向。
func _run() -> void:
	var world: Node2D = Node2D.new()
	root.add_child(world)
	current_scene = world
	var actor: Node2D = (load("res://scene/player.tscn") as PackedScene).instantiate() as Node2D
	actor.set_script(load("res://scene/actors/squad_actor.gd"))
	actor.set("role_id", "kingslayer")
	world.add_child(actor)
	actor.set_physics_process(false)
	var target: Node2D = (load(EnemyPaths.scene_path("enemy_reunion_soldier")) as PackedScene).instantiate() as Node2D
	world.add_child(target)
	target.set_physics_process(false)
	var body: AnimatedSprite2D = actor.get("body_sprite") as AnimatedSprite2D
	var effect: Node = actor.get("_effects") as Node
	effect.set_process(false)
	var frames: SpriteFrames = body.sprite_frames
	for direction: String in ["down", "up", "left", "right"]:
		var attack: StringName = StringName("attack_" + direction)
		var idle: StringName = StringName("idle_" + direction)
		_check(frames.get_frame_count(attack) == 8, direction + " eight attack frames")
		var neutral: PackedByteArray = frames.get_frame_texture(idle, 0).get_image().get_data()
		_check(frames.get_frame_texture(attack, 0).get_image().get_data() == neutral, direction + " neutral start matches idle")
		_check(frames.get_frame_texture(attack, 7).get_image().get_data() == neutral, direction + " neutral end matches idle")
		for index: int in range(1,7):
			actor.call("_sync_pose", attack, (float(index)+0.1)/8.0)
			_check(body.frame == index and not body.is_playing(), direction + " timed frame " + str(index))
	actor.call("_sync_pose", &"normal_down", -1.0)
	body.set_frame_and_progress(5, 0.25)
	actor.call("_sync_pose", &"attack_right", 0.0)
	_check(body.frame == 0 and is_zero_approx(body.frame_progress), "attack discards old walking cursor")
	actor.call("_sync_pose", &"attack_right", 0.96)
	actor.call("_sync_pose", &"normal_left", -1.0)
	_check(body.frame == 5 and is_equal_approx(body.frame_progress, 0.25), "moving recovery resumes saved walking phase")
	for index: int in range(8):
		var direction: Vector2 = Vector2.from_angle(float(index)*PI/4.0)
		actor.position = Vector2.ZERO
		target.position = direction * 24.0
		target.set("current_hp", 100.0)
		target.set("is_dead", false)
		actor.set("_attack_elapsed", -1.0)
		actor.set("_attack_cooldown", 0.0)
		actor.set("ai_move_input", Vector2.ZERO)
		actor.set("ai_allow_melee", true)
		actor.call("_physics_process", 0.0)
		var locked: Vector2 = actor.get("_attack_dir")
		var suffix: StringName = actor.call("_vector_to_facing_suffix", locked)
		_check(locked.is_equal_approx(actor.call("snap_attack_direction", direction)), "eight-way locked attack " + str(index))
		_check(body.animation == StringName("attack_" + str(suffix)) and body.frame == 0, "first attack frame and direction " + str(index))
		actor.set("facing_suffix", &"down" if suffix != &"down" else &"up")
		effect.call("_process", 0.14)
		var last_contact: float = float(effect.get("_contact_time"))
		actor.call("_physics_process", 0.139)
		_check(is_equal_approx(float(effect.get("_contact_time")), last_contact), "windup has no contact chip " + str(index))
		_check(float(target.get("current_hp")) == 100.0, "no damage before .14 " + str(index))
		_check(body.animation == StringName("attack_" + str(suffix)), "attack facing remains locked " + str(index))
		actor.call("_physics_process", 0.002)
		_check(float(target.get("current_hp")) < 100.0 and body.frame == 3, "impact at original .14 on swing frame4 " + str(index))
		_check(float(effect.get("_contact_time")) > last_contact and (effect.get("_contact_point") as Vector2).is_equal_approx(target.global_position), "contact chip at accepted hit " + str(index))
		var hit_hp: float = float(target.get("current_hp"))
		effect.call("_process", 0.0)
		_check((effect.get("_slash_direction") as Vector2).is_equal_approx(locked), "slash and hit share eight-way direction " + str(index))
		actor.call("_physics_process", 0.16)
		_check(body.frame == 7 and float(target.get("current_hp")) == hit_hp, "last frame and single hit " + str(index))
		actor.call("_physics_process", 0.02)
		_check(body.animation == StringName("idle_" + str(suffix)) and body.frame == 0 and not body.is_playing(), "stationary recovery enters idle " + str(index))
	_check(is_equal_approx(float(actor.get("melee_interval")), 0.55), "attack cooldown unchanged")
	await process_frame
	var tail: Node2D = effect.get("_far_tail") as Node2D
	_check(tail.get_parent() == actor and tail.get_index() < body.get_index() and tail.z_index == body.z_index, "far thrust tail draws between the floor and the body")
	world.queue_free()
	await process_frame
	for voice: Node in root.get_node("AudioManager").get_children():
		if voice is AudioStreamPlayer:
			(voice as AudioStreamPlayer).stop()
			(voice as AudioStreamPlayer).stream = null
	await create_timer(0.6).timeout
	print("KINGSLAYER_ANIMATION_PASS: checks=", _checks, " failures=", _failures)
	quit(0 if _failures == 0 else 1)
