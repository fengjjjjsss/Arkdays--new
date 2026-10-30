## =============================================================================
## bomb_marker.gd — Boss 追踪爆炸预警标记
## =============================================================================
## 对玩家当前位置生成：橙色四角方框（无边框，只有四个角的 L 形描边）+
## 中心小点。duration 秒后爆炸（对爆炸点附近玩家造成 damage 伤害）。
## 视觉规格：一格大（16px）、橙色、无边框、四角有角线、中间一个小点。
## =============================================================================
extends Node2D
class_name BombMarker

## 预警持续时间（秒），到时爆炸
@export var duration: float = 1.2
## 爆炸伤害
@export var damage: float = 2
## 爆炸半径（px）
@export var blast_radius: float = 14.0

## 颜色（橙色）
const MARK_COLOR: Color = Color(1.0, 0.55, 0.1, 1.0)
## 中心点颜色（亮黄）
const DOT_COLOR: Color = Color(1.0, 0.9, 0.4, 1.0)
## 爆炸动画帧（复用爆炸敌人的爆炸特效）
const EXPLOSION_FRAMES: SpriteFrames = preload("res://resources/animation/fx/explosion_frames.tres")

var source: WeakRef = null ## Optional attacker for cancelling suppressed windups.
var _timer: float = 0.0
var _exploded: bool = false


func _ready() -> void:
	add_to_group(&"bomb_marker")
	_timer = duration
	queue_redraw()


func _process(delta: float) -> void:
	if source != null:
		var attacker: Node = source.get_ref() as Node
		if attacker == null or (attacker is Enemy and ((attacker as Enemy).is_dead or (attacker as Enemy).is_attack_suppressed())):
			queue_free()
			return
	_timer -= delta
	# 快爆炸时闪烁警示
	if _timer <= 0.0:
		_explode()
		return
	queue_redraw()


func _draw() -> void:
	var s: float = 7.0  # 半边长（一格 16px → 半 8，内缩 1px 视觉）
	var corner_len: float = 4.0
	# 四角 L 形描边（橙色，无边框填充）
	# 左上角
	draw_line(Vector2(-s, -s), Vector2(-s + corner_len, -s), MARK_COLOR, 1.5)
	draw_line(Vector2(-s, -s), Vector2(-s, -s + corner_len), MARK_COLOR, 1.5)
	# 右上角
	draw_line(Vector2(s, -s), Vector2(s - corner_len, -s), MARK_COLOR, 1.5)
	draw_line(Vector2(s, -s), Vector2(s, -s + corner_len), MARK_COLOR, 1.5)
	# 左下角
	draw_line(Vector2(-s, s), Vector2(-s + corner_len, s), MARK_COLOR, 1.5)
	draw_line(Vector2(-s, s), Vector2(-s, s - corner_len), MARK_COLOR, 1.5)
	# 右下角
	draw_line(Vector2(s, s), Vector2(s - corner_len, s), MARK_COLOR, 1.5)
	draw_line(Vector2(s, s), Vector2(s, s - corner_len), MARK_COLOR, 1.5)
	# 中心小点（1×1 px 放大为 2×2）
	draw_rect(Rect2(-1.5, -1.5, 3.0, 3.0), DOT_COLOR)


## 爆炸：播放爆炸动画（复用爆炸敌人特效），并对爆炸点附近玩家造成伤害
func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	_play_explosion_effect()
	# 玩家在爆炸半径内则受伤
	for candidate: Node in get_tree().get_nodes_in_group(&"player"):
		var player: Player = candidate as Player
		if player == null or (player is SquadActor and (player as SquadActor).is_downed):
			continue
		var dist: float = global_position.distance_to(player.global_position)
		if dist <= blast_radius:
			var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, player.global_position, 1)
			if get_world_2d().direct_space_state.intersect_ray(query).is_empty():
				player.receive_attack(damage, &"explosion", source.get_ref() as Node if source != null else null)
	queue_free()


## 播放爆炸动画：复用爆炸敌人的爆炸特效帧（爆炸特效.png 5 帧）
func _play_explosion_effect() -> void:
	var spr: AnimatedSprite2D = AnimatedSprite2D.new()
	spr.sprite_frames = EXPLOSION_FRAMES
	spr.scale = Vector2(1.1, 1.1)
	spr.z_index = 5
	var parent: Node = get_parent()
	if parent != null:
		parent.add_child(spr)
		spr.global_position = global_position
		spr.play(&"explode")
		spr.animation_finished.connect(spr.queue_free)
