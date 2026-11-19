## ===== Chapter three: warned mortar arc and drone bomb =====
extends Node2D

const BLAST_FX: Script = preload("res://scene/chapter3/chapter3_blast_fx.gd")

var source: Enemy = null ## Attribution and pre-release cancellation.
var start: Vector2 = Vector2.ZERO ## Cannon position.
var landing: Vector2 = Vector2.ZERO ## Locked landing point.
var duration: float = 1.25 ## Flight provides a readable dodge window.
var blast_radius: float = 28.0 ## Warning matches hit radius.
var damage: float = 2.0 ## All live squad units are eligible.
var _elapsed: float = 0.0 ## Flight clock.

## Keep the warning above ground scenery and register it for cleanup.
func _ready() -> void:
	if is_instance_valid(source):
		damage = source.resolve_outgoing_damage(damage)
	global_position = landing
	z_index = 7
	add_to_group(&"chapter3_hazard")

## Released shells continue in flight after silence; dead sources cancel damage.
func _physics_process(delta: float) -> void:
	if not is_instance_valid(source) or source.is_dead:
		queue_free()
		return
	_elapsed += delta
	queue_redraw()
	if _elapsed >= duration:
		_detonate()

## Draw the ground warning and an actual parabolic flight from cannon to target.
func _draw() -> void:
	var progress: float = clampf(_elapsed / duration, 0.0, 1.0)
	draw_circle(Vector2.ZERO, blast_radius, Color(1.0, 0.28, 0.1, 0.12))
	draw_arc(Vector2.ZERO, blast_radius, 0.0, TAU, 40, Color(1.0, 0.43, 0.18, 0.85), 1.0)
	draw_arc(Vector2.ZERO, blast_radius * progress, 0.0, TAU, 32, Color(1.0, 0.85, 0.5, 0.9), 1.0)
	var shell: Vector2 = start.lerp(landing, progress) - landing - Vector2(0.0, sin(progress * PI) * 66.0)
	draw_rect(Rect2(shell.round() - Vector2(2, 3), Vector2(4, 6)), Color(0.19, 0.19, 0.2))
	draw_rect(Rect2(shell.round() - Vector2(1, 2), Vector2(2, 2)), Color(0.96, 0.78, 0.39))

## Blast reaches ground and platform allies; ordinary walls still provide cover.
func _detonate() -> void:
	if is_queued_for_deletion():
		return
	BLAST_FX.spawn(get_parent(), global_position, blast_radius)
	for candidate: Node in get_tree().get_nodes_in_group(&"player"):
		var player: Player = candidate as Player
		if player == null or player.current_hp <= 0.0 or player.get("is_downed") == true or global_position.distance_to(player.global_position) > blast_radius:
			continue
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, player.global_position, 1)
		if get_world_2d().direct_space_state.intersect_ray(query).is_empty():
			player.receive_attack(damage, &"explosion", source)
	queue_free()

## 落点预警：剩余飞行时间内该点是否会被炸到（墙体遮挡按真实射线）。
## 共享风险层每次 _position_risk 都会遍历 chapter3_hazard，所以这里只做一次距离判定、
## 必要时才发一条 World 射线，不遍历玩家组也不建节点。
func ai_danger_at(point: Vector2, motion: Vector2 = Vector2.ZERO, horizon: float = 0.8) -> float:
	## 来源失效后 _physics_process 下一帧就会 queue_free（判定同源：不再产生伤害）。
	if is_queued_for_deletion() or not is_inside_tree() or not is_instance_valid(source) or source.is_dead:
		return 0.0
	var remaining: float = duration - _elapsed
	if remaining > horizon:
		return 0.0
	## 预测点按剩余飞行时间推进，仍用画面已锁定的落点。
	var predicted: Vector2 = point + motion * maxf(remaining, 0.0)
	var distance: float = predicted.distance_to(global_position)
	if distance > blast_radius:
		return 0.0
	## 与 _detonate 同一遮挡口径（World 层 mask 1）：墙后的落点不构成危险。
	var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, predicted, 1)
	if not get_world_2d().direct_space_state.intersect_ray(query).is_empty():
		return 0.0
	## 量级对齐 BombMarker 的 6.0：正对落点 6 分，圈边仍留 0.6 分让绕行有信号。
	return 0.6 + 5.4 * clampf(1.0 - distance / maxf(blast_radius, 1.0), 0.0, 1.0)

## 远离落点的方向（无方向时返回 Vector2.ZERO）。
func ai_escape_direction(point: Vector2) -> Vector2:
	var offset: Vector2 = point - global_position
	if offset.length_squared() < 0.0001:
		return Vector2.ZERO
	return offset.normalized()
