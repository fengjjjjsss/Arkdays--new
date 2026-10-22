## ===== Ordinary blast feedback, independent of damage =====
extends Node2D

const FRAMES: SpriteFrames = preload("res://resources/animation/fx/explosion_frames.tres")

## Spawn the existing orange explosion and its combat sound once.
static func spawn(parent: Node, position: Vector2, radius: float) -> Node2D:
	var effect: Node2D = Node2D.new()
	effect.add_to_group(&"chapter3_blast_fx")
	effect.z_index = 8
	parent.add_child(effect)
	effect.global_position = position
	var flash: AnimatedSprite2D = AnimatedSprite2D.new()
	flash.sprite_frames = FRAMES
	flash.scale = Vector2.ONE * maxf(0.8, radius / 24.0)
	effect.add_child(flash)
	flash.animation_finished.connect(effect.queue_free)
	flash.play(&"explode")
	var audio: Node = parent.get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_sfx"):
		audio.call("play_sfx", AudioManager.SFX_EXPLOSION, -10.0)
	return effect
