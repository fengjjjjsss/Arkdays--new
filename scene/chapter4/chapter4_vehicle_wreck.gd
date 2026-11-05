## ===== Vehicle wreck animation with a single delayed helicopter crash blast =====
extends Node2D

var boss_controller_ref: WeakRef = null ## 坠毁时仍采用实时敌方光环。
var helicopter: bool = false ## Aircraft fall before a large three-damage explosion.
var attacker_team: String = "enemy" ## Wrecks damage only opponents.
var elapsed: float = 0.0 ## Finite scene-owned animation clock.
var sprite: Sprite2D = null ## Frozen authored vehicle body, animated independently of the dead actor.
var exploded: bool = false ## Damage dispatch is exactly once.
var crash_radius: float = 48.0 ## Three times the ordinary cannon blast radius.
var _origin: Vector2 = Vector2.ZERO
var persistent_kind: String = "" ## 第五层精英车机：坠毁阶段结束后登记一次持久残骸；空=第四层原规则。
var persistent_hp: float = 0.0 ## 持久残骸耐久。
var persistent_art: Texture2D = null ## 持久残骸贴图，爆炸后替换车体。
var persistent_spawned: bool = false ## 持久残骸只生成一次，爆炸不随之重复。
var wreck_pose: bool = false ## 爆炸后已换成残骸贴图，进入压扁落定。
const WRECK_FOOTPRINT: Vector2 = Vector2(48, 32) ## 持久残骸碰撞足迹。
const WRECK_ART_SCALE: float = 0.25 ## 残骸贴图4倍纹素密度，缩放后与足迹等大。
const WRECK_PRESS_SECONDS: float = 0.35 ## 残骸从爆炸后的高度压到落定的时长。
const WRECK_PRESS_HEIGHT: float = 1.7 ## 压扁起始的纵向倍率。

## Copy the final body pose; no actor reference survives death or formation cleanup.
func configure(actor: Chapter4Actor) -> void:
	var battle: Node = actor.boss_controller()
	boss_controller_ref = weakref(battle) if is_instance_valid(battle) else null
	helicopter = actor.actor_data.actor_id == "helicopter"
	attacker_team = actor.team
	position = actor.global_position
	var original: AnimatedSprite2D = actor.animated_sprite
	sprite = Sprite2D.new()
	sprite.texture = original.sprite_frames.get_frame_texture(original.animation, original.frame)
	sprite.scale = original.scale
	sprite.offset = original.offset
	sprite.position = original.position
	sprite.flip_h = original.flip_h
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(sprite)
	_origin = sprite.position
	persistent_kind = actor.actor_data.wreck_kind
	persistent_hp = actor.actor_data.wreck_hp
	persistent_art = actor.actor_data.wreck_art

## Register the finite hazard so wave completion waits for the crashing vehicle.
func _ready() -> void:
	z_index = 8
	add_to_group(&"chapter4_vehicle_wreck")

## Roll, descend, explode, then fade the charred body; car explosions are visual only.
func _process(delta: float) -> void:
	elapsed += delta
	var crash_time: float = 0.8 if helicopter else 0.35
	var progress: float = clampf(elapsed / crash_time, 0.0, 1.0)
	if not wreck_pose:
		sprite.position = _origin + Vector2(14.0 * progress, 14.0 * progress * progress) if helicopter else _origin
		sprite.rotation = progress * 0.45 if helicopter else sin(progress * PI * 5.0) * 0.04
	if progress >= 1.0 and not exploded:
		exploded = true
		## 程序化像素爆炸：直升机 48px 走大爆炸预设（冲击波环 + 烟柱），装甲车 22px 走小爆炸。
		PixelFx.explosion(get_parent(), global_position, crash_radius if helicopter else 22.0)
		if helicopter:
			_crash_damage()
		if persistent_art != null:
			_enter_wreck_pose()
	if wreck_pose:
		_press_wreck((elapsed - crash_time) / WRECK_PRESS_SECONDS)
	elif exploded:
		sprite.modulate = Color(0.22, 0.18, 0.16, clampf(1.0 - (elapsed - crash_time) / 0.7, 0.0, 1.0))
	if elapsed >= crash_time + 0.7:
		_spawn_persistent()
		queue_free()
	queue_redraw()

## 残骸相对坠毁起点的落点：机骸随下坠前移，车骸按车身中心上提。
func _landing() -> Vector2:
	return Vector2(14.0, 4.0) if helicopter else Vector2(0.0, -10.0)

## 爆炸遮挡下把车体换成残骸贴图，保持原朝向。
func _enter_wreck_pose() -> void:
	wreck_pose = true
	sprite.texture = persistent_art
	sprite.offset = Vector2.ZERO
	sprite.rotation = 0.0
	sprite.modulate = Color.WHITE

## 残骸底边贴地，高度压回足迹；压完与持久残骸完全重合，生成时没有跳变。
func _press_wreck(progress: float) -> void:
	var height: float = lerpf(WRECK_PRESS_HEIGHT, 1.0, clampf(progress, 0.0, 1.0))
	sprite.scale = Vector2(WRECK_ART_SCALE, WRECK_ART_SCALE * height)
	sprite.position = _landing() - Vector2(0.0, WRECK_FOOTPRINT.y * 0.5 * (height - 1.0))

## 第五层：危险阶段（下坠与一次爆炸）完成后才登记持久残骸，生成时不再爆炸。
func _spawn_persistent() -> void:
	if persistent_kind.is_empty() or persistent_spawned or get_parent() == null:
		return
	persistent_spawned = true
	var wreck: Node2D = (load("res://scene/world/destructible_wreck.gd") as Script).new() as Node2D
	wreck.call("setup", persistent_kind, persistent_hp, WRECK_FOOTPRINT, persistent_art)
	wreck.set("visual_scale", Vector2(-WRECK_ART_SCALE if sprite.flip_h else WRECK_ART_SCALE, WRECK_ART_SCALE))
	wreck.set("burning", true)
	wreck.position = position + _landing()
	get_parent().add_child(wreck)

## Stepped flame tongues follow the falling body, with flickering cores and rising embers.
func _draw() -> void:
	if exploded or sprite == null:
		return
	var tick: int = int(floorf(elapsed * 16.0))
	for index: int in range(3):
		var anchor: Vector2 = sprite.position + Vector2(float(index - 1) * 6.0, -20.0).rotated(sprite.rotation)
		var height: float = 6.0 + float((tick + index * 3) % 4)
		var lean: float = float((tick + index) % 3 - 1)
		var outline: PackedVector2Array = PackedVector2Array([Vector2(-3, 1), Vector2(-3, -3), Vector2(-2, -3), Vector2(-2, -height + 2), Vector2(lean, -height), Vector2(1, -4), Vector2(3, -3), Vector2(3, 1)])
		var core: PackedVector2Array = PackedVector2Array([Vector2(-1, 1), Vector2(-1, -3), Vector2(lean, -height + 3), Vector2(1, -2), Vector2(1, 1)])
		draw_set_transform(anchor, sprite.rotation)
		draw_colored_polygon(outline, Color("dd4b22"))
		draw_colored_polygon(core, Color("ffbc57"))
		draw_rect(Rect2(Vector2(-1, -1), Vector2(2, 2)), Color("fff0b0"))
		var rise: float = float((tick + index * 5) % 12)
		draw_rect(Rect2(Vector2(lean * 2.0, -height - rise), Vector2.ONE), Color(1.0, 0.63, 0.22, 1.0 - rise / 12.0))
	draw_set_transform(Vector2.ZERO)

## The crash is physical explosion damage, obeying cover and existing party defenses.
func _crash_damage() -> void:
	var battle: Node = boss_controller_ref.get_ref() as Node if boss_controller_ref != null else null
	var crash_damage: float = 3.0 + (float(battle.call("boss_damage_bonus", null)) if attacker_team == "enemy" and is_instance_valid(battle) else 0.0)
	if attacker_team == "enemy":
		crash_damage += preload("res://scene/chapter5/chapter5_boss_auras.gd").damage_bonus(self, &"explosion")
	var candidates: Array[Node] = get_tree().get_nodes_in_group(&"player") if attacker_team == "enemy" else []
	candidates.append_array(get_tree().get_nodes_in_group(&"chapter4_support" if attacker_team == "enemy" else &"enemy"))
	for candidate: Node in candidates:
		var actor: Node2D = candidate as Node2D
		if actor == null or actor.get("is_dead") == true or actor.get("is_downed") == true:
			continue
		if global_position.distance_to(actor.global_position) > crash_radius:
			continue
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, actor.global_position, 1)
		if not get_world_2d().direct_space_state.intersect_ray(query).is_empty():
			continue
		if actor is Player:
			actor.take_damage(crash_damage, &"explosion")
		elif actor.has_method("take_unit_damage"):
			actor.take_unit_damage(crash_damage, &"explosion", attacker_team)
		elif actor is Enemy:
			actor._take_damage(crash_damage, null, &"explosion")
	for node: Node in get_tree().get_nodes_in_group(&"chapter5_wreck"):
		if node.has_method(&"surface_distance") and float(node.call("surface_distance", global_position)) <= crash_radius:
			node.call(&"receive_wreck_damage", crash_damage, &"explosion", attacker_team)
