## ===== Last-frame release timing, muzzle transforms and Weilong inheritance =====
extends SceneTree

var failures: int = 0
var records: Array[Dictionary] = []

## Start once all damage autoloads exist.
func _initialize() -> void:
	_run.call_deferred()

## Keep precise assertion labels in engine output.
func _check(value: bool, label: String) -> void:
	if not value:
		failures += 1
		push_error(label)

## Capture the actual visual state at production release.
func _shot(origin: Vector2, direction: Vector2, damage: float, actor: Node2D) -> void:
	var sprite: AnimatedSprite2D = actor.get_node("AnimatedSprite2D") as AnimatedSprite2D
	records.append({"origin":origin,"direction":direction,"damage":damage,"time":Time.get_ticks_usec(),"frame":sprite.frame,"progress":sprite.frame_progress,"playing":sprite.is_playing(),"animation":sprite.animation})

## Count the real Weilong bomb without substituting for shell creation.
func _shell(_point: Vector2, _flight: float, damage: float) -> void:
	records.append({"shell_damage":damage})

## Create stationary actors with normal animation playback and child weapon clocks.
func _actor(room: Node2D, id: String, faction: String, point: Vector2) -> Node2D:
	var actor: Node2D = load("res://resources/enemies/common/chapter4_actor.gd").new() as Node2D
	actor.call("configure", load("res://resources/config/chapter4_unit_catalog.gd").actor_config(id).duplicate(), faction, null, Vector2.ZERO)
	room.add_child(actor)
	actor.position = point
	actor.set_physics_process(false)
	return actor

## Caster may release 0.035 seconds early while every shot remains on the final frame.
func _run() -> void:
	await create_timer(0.25).timeout
	for id: String in ["rhodes_sniper","rhodes_caster","police_ranged","armored_car","helicopter","weilong"]:
		for sign_value: int in [-1,1]:
			var room: Node2D = Node2D.new()
			room.position = Vector2(32, 18)
			root.add_child(room)
			var actor: Node2D = _actor(room,id,"enemy",Vector2(180,180))
			var target: Node2D = _actor(room,"support_placeholder","support",Vector2(180+sign_value*80,180))
			target.set("current_hp",100000.0)
			var weapon: Node = actor.get("weapon") as Node
			weapon.set("_shell_cd",999.0)
			weapon.connect("shot_released",_shot.bind(actor))
			weapon.connect("shell_released",_shell)
			records.clear()
			var sprite: AnimatedSprite2D = actor.get_node("AnimatedSprite2D") as AnimatedSprite2D
			var frames: SpriteFrames = sprite.sprite_frames
			var duration: float = 0.0
			for index: int in range(frames.get_frame_count(&"attack")):
				duration += frames.get_frame_duration(&"attack",index)/frames.get_animation_speed(&"attack")
			await process_frame
			await physics_frame
			var started_at: int = Time.get_ticks_usec()
			actor.call("perform_attack",target)
			await create_timer(duration-0.08).timeout
			_check(records.is_empty(),id+" not released before last-frame completion")
			for tick: int in range(90):
				if not records.is_empty():
					break
				await physics_frame
			_check(not records.is_empty(),id+" releases after full animation")
			if not records.is_empty():
				var item: Dictionary = records[0]
				_check(item.frame == frames.get_frame_count(&"attack")-1 and item.animation == &"attack" and (id=="rhodes_caster" or not bool(item.playing)),id+" final displayed frame at release")
				print("release-clock ",id," authored=",duration," observed=",float(int(item.time)-started_at)/1000000.0," progress=",item.progress)
				var allowed_advance: float = 0.035 if id=="rhodes_caster" else 0.0
				_check(float(int(item.time)-started_at)/1000000.0 >= duration-allowed_advance-0.04,id+" respects authored final-frame release allowance")
				var release_advance: float = float((actor.get("actor_data") as Resource).get("attack_release_advance"))
				_check(is_equal_approx(release_advance,allowed_advance),id+" only caster config advances release")
				var data: Resource = actor.get("actor_data") as Resource
				var texture: Texture2D = frames.get_frame_texture(&"attack",frames.get_frame_count(&"attack")-1)
				var point: Vector2 = data.get("projectile_anchor")-texture.get_size()*0.5
				if sprite.flip_h:
					point.x = -point.x
				var expected: Vector2 = sprite.to_global(point+sprite.offset)
				_check((item.origin as Vector2).distance_to(expected)<0.01,id+" scaled offset and flipped muzzle")
				_check(signf((item.direction as Vector2).x)==sign_value,id+" aims toward opponent")
				if id=="weilong":
					_check(records.size()==3 and float(item.damage)==1.0,"Weilong three original damage1 shots")
					weapon.set("_shell_cd",0)
					records.clear()
					actor.call("perform_attack",target)
					await create_timer(duration+1.2).timeout
					_check(records.size()==1 and float(records[0].get("shell_damage",0))==2.0 and not weapon.call("busy"),"Weilong alternates original damage2 bomb")
			weapon.call("cancel")
			room.queue_free()
			await process_frame
	print("CHAPTER4_ATTACK_RELEASE_RESULT fixtures=12 failures=",failures)
	await process_frame
	await process_frame
	quit(1 if failures>0 else 0)