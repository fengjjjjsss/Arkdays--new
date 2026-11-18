## =============================================================================
## boss_bullet.gd — Boss 普通攻击子弹（三束 × 每束 4 颗弹链）
## =============================================================================
## 直线飞行，碰玩家造成 touch_damage（默认 1）伤害，撞墙/超时/命中后消失。
## 视觉：5px像素红外圈、橙红内圈，与既有命中圆一致。
## =============================================================================
extends Area2D
class_name BossBullet

## 飞行速度（像素/秒）——大幅下调（比玩家子弹 320 慢很多，可读性好）
@export var speed: float = 85.0
## 最长存活时间（秒）
@export var max_lifetime: float = 3.0

## 飞行方向（单位向量）
var direction: Vector2 = Vector2.RIGHT
## 伤害值
var hostile_source_ref: WeakRef = null ## 荆棘保留真实施害者。
var damage: float = 1
## 般若之角将此弹切到友方，反弹伤害归属当时的主控角色。
var _reflected: bool = false
var _reflect_source: WeakRef = null
## 剩余存活时间
var _life: float = 0.0
## 是否已命中（防止重复触发）
var _has_hit: bool = false
var hit_radius: float = 5.0 ## 既有真实碰撞半径，外圈同步显示。
var _base_speed: float = -1.0 ## C048：原始速度，首次飞行前一次性快照（<0 = 尚未快照）。

## C048：Boss 弹恒为敌对；首次飞行前按持有状态快照，速度×倍率、寿命÷倍率，射程不变。
func _ensure_flight_baseline() -> void:
	if _base_speed >= 0.0:
		return
	_base_speed = speed
	var scale_value: float = CollectibleCatalog.hostile_projectile_speed_multiplier()
	if scale_value < 1.0:
		speed = _base_speed * scale_value
		_life /= scale_value

## 像素红外圈包裹橙红内圈，无白色中心。
func _draw() -> void:
	for y: int in range(-5, 5):
		for x: int in range(-5, 5):
			var sample: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5)
			var distance_squared: float = sample.length_squared()
			if distance_squared <= hit_radius * hit_radius:
				var color: Color = Color(1.0, 0.06, 0.04) if distance_squared > 9.0 else Color(1.0, 0.3, 0.06)
				if _reflected:
					color = Color(0.83, 0.64, 0.23) if distance_squared > 9.0 else Color(1.0, 0.94, 0.60)
				draw_rect(Rect2(Vector2(x, y), Vector2.ONE), color)


## 隐藏场景旧纯色图块，使用真实尺寸的双层像素弹。
func _ready() -> void:
	## 队友AI按组收集危险弹体，不再递归整棵场景树。
	add_to_group(&"boss_bullet")
	_life = max_lifetime
	var visual: CanvasItem = get_node_or_null("Visual") as CanvasItem
	if visual != null:
		visual.hide()
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if _has_hit:
		return
	_ensure_flight_baseline()
	# 撞墙检测（World 层射线）
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	if space != null:
		var query: PhysicsRayQueryParameters2D = PhysicsRayQueryParameters2D.create(
			global_position, global_position + direction * (speed * delta + 6.0), 1)
		if not space.intersect_ray(query).is_empty():
			queue_free()
			return
	# 移动
	global_position += direction * speed * delta
	_life -= delta
	if _life <= 0.0:
		queue_free()


## 敌弹触发般若之角时转向并换阵营，避免同帧的旧碰撞再次命中玩家。
func _on_body_entered(body: Node2D) -> void:
	if _has_hit:
		return
	if _reflected:
		var enemy: Enemy = body as Enemy
		if enemy == null or enemy.is_dead or not enemy.is_in_group(&"enemy"):
			return
		_has_hit = true
		enemy._take_damage(damage, _reflect_source.get_ref() as Player, &"projectile")
		queue_free()
	elif body is Player:
		var player: Player = body as Player
		if CollectibleCombat.reflects_weak_bullet(player, damage):
			_reflect_from(player)
			return
		_has_hit = true
		player.receive_attack(damage, &"projectile", hostile_source_ref.get_ref() as Node if hostile_source_ref != null else null)
		queue_free()


## 保留弹丸本身的原始伤害和寿命，恢复友方飞行速度。
func _reflect_from(player: Player) -> void:
	_ensure_flight_baseline()
	_reflected = true
	_reflect_source = weakref(player)
	direction = -direction
	speed = _base_speed
	_life = max_lifetime
	set_deferred("collision_mask", 4)
	remove_from_group(&"boss_bullet")
	queue_redraw()


## 初始化：方向 + 伤害
func setup(shoot_direction: Vector2, bullet_damage: float = 1.0) -> void:
	direction = shoot_direction.normalized()
	damage = bullet_damage
