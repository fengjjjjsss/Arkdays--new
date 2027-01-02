## ===== Chapter three: visible flying threats with ground shadows =====
extends Enemy

enum Role { BAOLING, WEILONG, YAOGUAI }
@export var role: Role = Role.YAOGUAI ## Three distinct air roles.
const BLAST_FX: Script = preload("res://scene/chapter3/chapter3_blast_fx.gd")
const PROJECTILE: PackedScene = preload("res://scene/ranged_bullet.tscn")
const SHELL: Script = preload("res://scene/chapter3/chapter3_mortar_shell.gd")
var _cooldown: float = 1.8 ## Initial reaction time.
var _windup: float = 0.0 ## Readable self-destruct or weapon preparation.
var _clock: float = 0.0 ## Floating visual phase.
var _aim: Vector2 = Vector2.RIGHT ## Locked shot direction.
var _landing: Vector2 = Vector2.ZERO ## Locked bomb landing point.
var _bomb_next: bool = false ## Weilong alternates gun bursts and bombs.
var _flight: RefCounted = preload("res://resources/enemies/drone/flight_clearance.gd").new() ## Shared cover crossing and clear hover checks.

## Flight ignores world/platform collisions while retaining projectile hit areas.
func _ready() -> void:
	is_air = true
	set_meta(&"is_air", true)
	super._ready()
	if role == Role.YAOGUAI:
		_enable_bright_hit()
	collision_mask = 0
	set_meta(&"chapter3_unit", true)
	animated_sprite.z_index = 4

## Direct free flight, visible bobbing and locked attack windups.
func _physics_process(delta: float) -> void:
	_update_hit_blink(delta)
	if is_dead:
		return
	_advance_effect_status(delta)
	if status.is_stunned():
		velocity = Vector2.ZERO
		return
	_update_centurion_inspiration(delta)
	var attack_delta: float = delta * get_centurion_attack_multiplier() * get_attack_rate_scale()
	_update_targeting(delta)
	_update_external_slow(delta)
	_clock += delta
	animated_sprite.position.y = -7.0 + sin(_clock * 3.5) * 1.5
	_cooldown = maxf(0.0, _cooldown - attack_delta)
	if is_attack_suppressed():
		_windup = 0.0
		animated_sprite.self_modulate = Color.WHITE
		animated_sprite.play(config.move_animation_name)
	var player: Player = _find_player()
	if player == null:
		_fly_toward(global_position, delta)
		return
	if not _flight.can_hover(self, global_position):
		_windup = 0.0
		animated_sprite.self_modulate = Color.WHITE
		animated_sprite.play(config.move_animation_name)
		_fly_toward(player.global_position, delta)
		queue_redraw()
		return
	if role == Role.YAOGUAI:
		_harass(player, delta)
		_clamp_to_map()
		queue_redraw()
		return
	var distance: float = global_position.distance_to(player.global_position)
	if _windup > 0.0:
		velocity = Vector2.ZERO
		_windup = maxf(0.0, _windup - attack_delta)
		animated_sprite.self_modulate = Color(1.3, 0.45 + 0.35 * sin(_clock * 18.0), 0.3) if role == Role.BAOLING else Color(1.2, 0.85, 0.5)
		if _windup <= 0.0:
			_release_attack()
	else:
		var standoff: float = 22.0 if role == Role.BAOLING else 115.0
		var needs_approach: bool = distance > standoff or not _has_sight(player.global_position)
		_fly_toward(player.global_position if needs_approach else global_position, delta)
		animated_sprite.flip_h = player.global_position.x < global_position.x
		if not is_attack_suppressed() and _cooldown <= 0.0 and distance <= (40.0 if role == Role.BAOLING else 230.0):
			if role == Role.BAOLING or _has_sight(player.global_position):
				_aim = global_position.direction_to(player.global_position)
				_landing = player.global_position
				_windup = 1.15 if role == Role.BAOLING else 0.6 + consume_windup_delay()
				_cooldown = 2.8 if role == Role.WEILONG else 2.0
				if animated_sprite.sprite_frames.has_animation(&"attack"):
					animated_sprite.play(&"attack")
					## 威龙第二帧自带枪焰，蓄力和发射分别由武器时钟驱动。
					if role == Role.WEILONG:
						animated_sprite.set_frame_and_progress(0, 0.0)
						animated_sprite.pause()
	queue_redraw()

## Fly through cover without overshooting the clear destination or stopping inside a wall.
func _fly_toward(destination: Vector2, delta: float) -> void:
	var goal: Vector2 = _flight.movement_goal(self, destination)
	velocity = global_position.direction_to(goal) * _get_speed() if global_position.distance_to(goal) > 1.0 else Vector2.ZERO
	global_position = global_position.move_toward(goal, velocity.length() * delta)
	_clamp_to_map()

## Ground walls shield gun attacks; drone movement always passes over them.
func _has_sight(target: Vector2) -> bool:
	if not _flight.can_hover(self, global_position):
		return false
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, target, 1)
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## Silence cancels self-destruction, shots and bomb launch at the release boundary.
func _release_attack() -> void:
	if is_dead:
		return
	animated_sprite.self_modulate = Color.WHITE
	if is_attack_suppressed() or role == Role.YAOGUAI:
		animated_sprite.play(config.move_animation_name)
		return
	if role == Role.WEILONG:
		if animated_sprite.sprite_frames.has_animation(&"attack"):
			animated_sprite.play(&"attack", 1.5)
			animated_sprite.set_frame_and_progress(1, 0.0)
		_show_release(_aim)
	if role == Role.BAOLING:
		BLAST_FX.spawn(get_parent(), global_position, 36.0)
		for candidate: Node in get_tree().get_nodes_in_group(&"player"):
			var player: Player = candidate as Player
			if player != null and player.current_hp > 0.0 and player.get("is_downed") != true and global_position.distance_to(player.global_position) <= 36.0 and _has_sight(player.global_position):
				player.receive_attack(resolve_outgoing_damage(2.0), &"explosion", self)
		_die()
	elif role == Role.WEILONG and _bomb_next:
		var shell: Node2D = SHELL.new() as Node2D
		shell.set("source", self)
		shell.set("start", global_position)
		shell.set("landing", _landing)
		get_parent().add_child(shell)
		_bomb_next = false
	else:
		for angle: float in ([-10.0, 0.0, 10.0] if role == Role.WEILONG else [0.0]):
			var bullet: RangedBullet = PROJECTILE.instantiate() as RangedBullet
			bullet.hostile_source_ref = weakref(self)
			bullet.speed = 115.0 if role == Role.WEILONG else 95.0
			bullet.max_lifetime = 2.8
			bullet.setup(_aim.rotated(deg_to_rad(angle)), resolve_outgoing_damage(1.0))
			## 威龙三连弹改深橙红，与沙地底色拉开；其余飞机保留原色。
			bullet.configure_pixel_visual(Color(0.8, 0.27, 0.08) if role == Role.WEILONG else Color(0.95, 0.69, 0.38), true)
			get_parent().add_child(bullet)
			bullet.global_position = global_position
		_bomb_next = role == Role.WEILONG

## 枪焰和后坐播完后重新接回飞行；自爆和坠毁仍由各自流程收尾。
func _on_animation_finished() -> void:
	if not is_dead and role == Role.WEILONG and animated_sprite.animation == &"attack":
		animated_sprite.play(config.move_animation_name)
		return
	super._on_animation_finished()

## 妖怪被击落时与门战编队使用同一坠毁表现。
func _play_death_animation() -> void:
	super._play_death_animation()
	if role == Role.YAOGUAI and not is_queued_for_deletion():
		_animate_drone_crash()

## Air bodies never cause invisible contact damage.
func _on_touch_body_entered(_body: Node2D) -> void:
	pass

## Shadow remains on ground while the body floats; red ring marks self-destruction.
func _draw() -> void:
	draw_set_transform(Vector2(0, 5), 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, 8.0 if role == Role.WEILONG else 6.0, Color(0.12, 0.12, 0.14, 0.28))
	draw_set_transform(Vector2.ZERO)
	if role == Role.BAOLING and _windup > 0.0:
		draw_circle(Vector2.ZERO, 36.0, Color(1.0, 0.2, 0.1, 0.12))
		draw_arc(Vector2.ZERO, 36.0, 0.0, TAU, 40, Color(1.0, 0.3, 0.18, 0.9), 1.5)

## 截击：只有 WEILONG 的点射/投弹准备可取消；BAOLING 的蓄力是自爆、YAOGUAI 不准备武器，均不适用。
func try_interrupt_basic_attack() -> bool:
	if is_dead or role != Role.WEILONG or _windup <= 0.0:
		return false
	_windup = 0.0
	animated_sprite.self_modulate = Color.WHITE
	animated_sprite.play(config.move_animation_name)
	return true

## Weapon preparation keeps targeting stable.
func _target_action_locked() -> bool:
	return _windup > 0.0 or super._target_action_locked()

## Harmless flying distraction circles the ally and never prepares a weapon.
func _harass(player: Player, delta: float) -> void:
	_windup = 0.0
	var offset: Vector2 = global_position - player.global_position
	var radial: Vector2 = offset.normalized() if not offset.is_zero_approx() else Vector2.RIGHT
	var desired: Vector2 = radial.orthogonal() + radial * clampf((70.0 - offset.length()) / 40.0, -1.0, 1.0)
	velocity = desired.normalized() * _get_speed()
	global_position += velocity * delta
	animated_sprite.flip_h = velocity.x < 0.0
	if animated_sprite.animation != config.move_animation_name:
		animated_sprite.play(config.move_animation_name)

## 空中单位可以越墙越台，但**不能飞出地图**（用户要求）：按真实地面图层把位置夹回边内 8px。
func _clamp_to_map() -> void:
	var ground: TileMapLayer = null
	var room: Node = get_parent()
	if room != null:
		ground = room.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null and get_tree() != null and get_tree().current_scene != null:
		ground = get_tree().current_scene.get_node_or_null("GroundTileMapLayer") as TileMapLayer
	if ground == null:
		return
	var used: Rect2i = ground.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return
	var margin: float = 8.0
	var begin: Vector2 = ground.to_global(ground.map_to_local(used.position))
	var end: Vector2 = ground.to_global(ground.map_to_local(used.end))
	global_position = Vector2(
		clampf(global_position.x, begin.x + margin, end.x - margin),
		clampf(global_position.y, begin.y + margin, end.y - margin))
