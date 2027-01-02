## ===== Ordinary blast feedback, independent of damage =====
extends Node2D

## Spawn the existing orange explosion and its combat sound once.
static func spawn(parent: Node, position: Vector2, radius: float) -> Node2D:
	var effect: AnimatedSprite2D = PixelFx.blast_sprite(parent, position, maxf(0.8, radius / 24.0))
	effect.add_to_group(&"chapter3_blast_fx")
	var audio: Node = parent.get_node_or_null("/root/AudioManager")
	if audio != null and audio.has_method("play_sfx"):
		audio.call("play_sfx", AudioManager.SFX_EXPLOSION, -10.0)
	return effect
