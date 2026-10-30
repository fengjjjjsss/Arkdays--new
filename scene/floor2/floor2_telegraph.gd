## ===== 第二层：统一半径预警、爆炸和冲锋方向提示 =====
extends Node2D
class_name Floor2Telegraph

@export var duration: float = 1.2 ## 锁点后等待时间
@export var blast_radius: float = 28.0 ## 绘制与命中共享此半径
@export var damage: float = 2 ## 零表示仅提示
## true = 榴弹从上方快速坠落（碎骨的榴弹）；false = 地面预警（暴徒重击 / 横扫扇形 / 冲锋路线）
@export var fall_from_sky: bool = false
## 坠落起点高度（px）：6 格，zoom 1.5 下明显但不出画面
const FALL_START_HEIGHT: float = 96.0
## 坠落占总预警时长的比例：0.75 → 落地后仍留 25% 时间给玩家反应
const FALL_TIME_RATIO: float = 0.75
## 榴弹配色（与 skullshatterer_visual 的炮口弹丸同族）
const GRENADE_SHELL: Color = Color(0.05, 0.04, 0.06, 1.0)
const GRENADE_HILITE: Color = Color(0.61, 0.41, 0.29, 1.0)
const GRENADE_FUSE: Color = Color(0.32, 0.25, 0.31, 1.0)
var source: Enemy ## 发起攻击的敌人，死亡立即取消
var sector_angle: float = 0.0 ## 大于零时为朝局部右方的定向横扫扇形
var lane_length: float = 0.0 ## 大于零时绘制冲锋路线
var _remaining: float = 0.0 ## 预警倒计时

## 初始化独立预警，加入组供测试与清理。
func _ready() -> void:
	_remaining = duration
	add_to_group(&"floor2_hazard")

## 持续检查攻击者存活，计时结束后只结算一次伤害。
func _physics_process(delta: float) -> void:
	if is_instance_valid(source) and source is Enemy and (source as Enemy).is_attack_suppressed():
		queue_free()
		return
	if not is_instance_valid(source) or source.is_dead:
		queue_free()
		return
	_remaining -= delta
	queue_redraw()
	if _remaining <= 0.0:
		_detonate()

## 圆圈使用真实伤害半径；冲锋使用真实墙前终点和身体宽度。
func _draw() -> void:
	var progress: float = clampf(1.0 - _remaining / duration, 0.0, 1.0)
	var color: Color = Color(1.0, 0.35, 0.12, 0.8)
	if lane_length > 0.0:
		draw_rect(Rect2(0.0, -blast_radius, lane_length, blast_radius * 2.0), Color(1.0, 0.35, 0.12, 0.16))
		draw_line(Vector2.ZERO, Vector2(lane_length, 0), color, 2.0)
		draw_line(Vector2(lane_length - 9, -6), Vector2(lane_length, 0), color, 2.0)
		draw_line(Vector2(lane_length - 9, 6), Vector2(lane_length, 0), color, 2.0)
	elif sector_angle > 0.0:
		var half_angle: float = sector_angle * 0.5
		var points: PackedVector2Array = PackedVector2Array([Vector2.ZERO])
		for index: int in range(33):
			var angle: float = -half_angle + sector_angle * index / 32.0
			points.append(Vector2.from_angle(angle) * blast_radius)
		draw_colored_polygon(points, Color(1.0, 0.35, 0.12, 0.18))
		draw_arc(Vector2.ZERO, blast_radius, -half_angle, half_angle, 32, color, 1.5)
		draw_line(Vector2.ZERO, Vector2.from_angle(-half_angle) * blast_radius, color, 1.5)
		draw_line(Vector2.ZERO, Vector2.from_angle(half_angle) * blast_radius, color, 1.5)
		draw_arc(Vector2.ZERO, blast_radius * progress, -half_angle, half_angle, 32, Color(1.0, 0.75, 0.2, 0.9), 1.5)
	else:
		draw_circle(Vector2.ZERO, blast_radius, Color(1.0, 0.25, 0.1, 0.12))
		draw_arc(Vector2.ZERO, blast_radius, 0, TAU, 48, color, 1.5)
		draw_arc(Vector2.ZERO, blast_radius * progress, 0, TAU, 48, Color(1.0, 0.75, 0.2, 0.9), 1.5)
	# 坠落的榴弹画在预警之上（只对圆形榴弹预警开启）
	if fall_from_sky and sector_angle <= 0.0 and lane_length <= 0.0:
		_draw_falling_grenade(progress)


## 从天而降的榴弹：二次曲线加速下坠 + 落点阴影随高度变大变实 + 速度拖尾。
## 用 _draw 而不是新建节点：与预警共享 duration 与生命周期，碎骨一死就一起消失。
func _draw_falling_grenade(progress: float) -> void:
	var fall_t: float = clampf(progress / FALL_TIME_RATIO, 0.0, 1.0)
	var height: float = FALL_START_HEIGHT * (1.0 - fall_t * fall_t)
	# 落点阴影：越接近落地越大越实
	draw_circle(Vector2.ZERO, blast_radius * 0.22 * (0.55 + 0.45 * fall_t),
		Color(0.0, 0.0, 0.0, 0.12 + 0.20 * fall_t))
	# 已落地（预警剩余时间进入最后 25%）：只留阴影
	if height <= 0.5:
		return
	var shell: Vector2 = Vector2(0.0, -height)
	var trail: float = clampf(height / FALL_START_HEIGHT, 0.0, 1.0)
	draw_rect(Rect2(shell + Vector2(-1.0, 4.0), Vector2(2.0, 6.0 * trail)), Color(1.0, 0.6, 0.25, 0.25))
	draw_rect(Rect2(shell - Vector2(2.0, 3.0), Vector2(4.0, 1.0)), GRENADE_SHELL)
	draw_rect(Rect2(shell - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), GRENADE_SHELL)
	draw_rect(Rect2(shell - Vector2(1.0, 1.0), Vector2.ONE), GRENADE_HILITE)
	draw_rect(Rect2(shell + Vector2(0.0, 2.0), Vector2(1.0, 2.0)), GRENADE_FUSE)

## 圆形或扇形共用真实半径；扇形使用锁定的局部朝向和角度边界。
func _contains_target(target: Vector2) -> bool:
	var offset: Vector2 = to_local(target)
	if offset.length() > blast_radius:
		return false
	return sector_angle <= 0.0 or offset.is_zero_approx() or absf(offset.angle()) <= sector_angle * 0.5 + 0.00001

## 命中受墙壁遮挡；攻击者死亡不能产生伤害。
func _detonate() -> void:
	if damage > 0 and is_instance_valid(source) and not source.is_dead:
		for candidate: Node in get_tree().get_nodes_in_group(&"player"):
			var player: Player = candidate as Player
			if player == null or (player is SquadActor and (player as SquadActor).is_downed) or not _contains_target(player.global_position):
				continue
			var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(global_position, player.global_position, 1)
			if get_world_2d().direct_space_state.intersect_ray(query).is_empty():
				var damage_kind: StringName = &"explosion" if fall_from_sky and sector_angle <= 0.0 and lane_length <= 0.0 else &"melee"
				player.receive_attack(damage, damage_kind, source)
		if sector_angle <= 0.0:
			# 【顺序】爆炸特效是可选反馈，必须放在"必然要发生"的 queue_free 之前完成，
			# 但绝不能因为拿不到场景根就中断：本函数一旦中断，_remaining 仍 ≤0，
			# 之后每个物理帧都会重复 _detonate()，对玩家反复结算伤害并刷屏报错。
			_spawn_explosion_flash()
	queue_free()


## 可选反馈：爆炸帧（拿不到场景根就静默跳过，不影响释放）
func _spawn_explosion_flash() -> void:
	var tree: SceneTree = get_tree()
	var scene: Node = tree.current_scene if tree != null else null
	if scene == null:
		return
	var flash: AnimatedSprite2D = AnimatedSprite2D.new()
	flash.sprite_frames = preload("res://resources/animation/fx/explosion_frames.tres")
	flash.z_index = 6
	flash.scale = Vector2.ONE * maxf(1.0, blast_radius / 28.0)
	scene.add_child(flash)
	flash.top_level = true
	flash.add_to_group(&"floor2_explosion_fx")
	flash.global_position = global_position
	flash.play(&"explode")
	flash.animation_finished.connect(flash.queue_free)
